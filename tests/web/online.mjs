// An online match on this computer, HD against classic, through the real lobby server:
//   node tests/web/online.mjs            HD in the browser against classic in the browser
//   node tests/web/online.mjs desktop    HD in the desktop game against classic in the browser
//   node tests/web/online.mjs cut        one player's connection is cut for five seconds in the middle, and
//                                        the other one leaves with Esc at the end
//   node tests/web/online.mjs pack       HD plays with a team of a pack from the league maker, which neither the other
//                                        player nor the match server has
// Needs tools/build-web.sh, Node 22 or newer, and the lobby server (docs/ONLINE.md) built;
// PICKS=4:2,1:3 plays with other teams (set:team, sets from roster packs: docs/PACKS.md).
// LOBBY names its program, HOST_PACK a pack for the match server instead of this source. Both players sit behind a delay of 40 to 60 ms each way.
import { execFileSync, spawn } from 'node:child_process';
import { createWriteStream, mkdirSync, readFileSync, readdirSync, rmSync } from 'node:fs';
import { join, resolve } from 'node:path';
import { browse, check, finish, freePort, lobbyExe, play, root, serve, sleep, until, wrong } from './lib.mjs';

const web = resolve(process.env.WEB ?? join(root, 'build/web'));
const desktop = process.argv[2] === 'desktop';
const cutOff = process.argv[2] === 'cut';
const ownPack = process.argv[2] === 'pack';
const out = join(root, 'tmp/web/online-test' + (ownPack ? '-pack' : '') + (desktop ? '-desktop' : cutOff ? '-cut' : ''));
const LOBBY = await freePort(), SECONDS = 70, PICKS = (process.env.PICKS ?? '0:3,0:14').split(',');
rmSync(out, { recursive: true, force: true });
mkdirSync(join(out, 'rooms'), { recursive: true });
const godot = execFileSync(join(root, 'tools/find-godot.sh'), { encoding: 'utf8' }).trim();

const lobby = spawn(lobbyExe, [], { cwd: out, stdio: ['ignore', 'pipe', 'pipe'], env: { PATH: process.env.PATH, HOME: process.env.HOME,
	BIND_ADDR: `127.0.0.1:${LOBBY}`, DATABASE_URL: `sqlite:${join(out, 'lobby.db')}?mode=rwc`, NHL94_HOST_LOG_DIR: join(out, 'rooms'),
	GAME_HOST_NAME: 'nhl95', GAME_HOST_EXE: godot, GAME_HOST_ARGS: `--headless ${process.env.HOST_PACK ? '--main-pack ' + resolve(process.env.HOST_PACK) : '--path ' + root} --audio-driver Dummy --log-file ${join(out, 'host.log')} -- --host-room` } });
process.on('exit', () => lobby.kill());         // (also when a check below throws)
const lobbyLog = createWriteStream(join(out, 'lobby.log'));
lobby.stdout.pipe(lobbyLog);
lobby.stderr.pipe(lobbyLog);

const server = await serve({ web, lobby: LOBBY });
// (a page that is not in front runs on)
const browser = await browse(out, ['--disable-renderer-backgrounding', '--disable-background-timer-throttling', '--disable-backgrounding-occluded-windows']);
// a browser that cannot keep the pictures of the HD graphics
const NO_HD = 'delete window.DecompressionStream;';
const KEYS = [['ArrowUp', 38], ['ArrowRight', 39], ['ArrowDown', 40], ['ArrowLeft', 37], [' ', 32], ['Shift', 16], ['z', 90], ['x', 88]];

let game;
try {
	const classic = await browser.visitor({ before: NO_HD });
	let hd;
	const desk = [];
	if (desktop) {
		game = spawn(godot, ['--path', root, '--resolution', '1280x720', '--position', '16,40', '--audio-driver', 'Dummy', '--log-file', join(out, 'desktop.log')],
			{ stdio: ['ignore', 'pipe', 'pipe'], env: { ...process.env, NHL_ONLINE: 'create', NHL_ONLINE_BOT: '11', NHL_ONLINE_PICK: '0:3', NHL_LOBBY_URL: `ws://127.0.0.1:${server.port}/ws`, NHL_PERF_LOG: '1' } });
		for (const pipe of [game.stdout, game.stderr]) pipe.on('data', (d) => desk.push(...d.toString().split('\n').filter(Boolean)));
		hd = { lines: desk };
	} else {
		hd = await browser.visitor();
		if (ownPack) {
			await hd.go(server.url + 'maker/index.html');
			await until(() => hd.peek('document.documentElement.dataset.ready'), 10, 'the maker');
			await hd.run("document.getElementById('example').click()");
			await until(() => hd.peek("!!document.querySelector('[data-page=finish]')"), 10, 'the pages');
			await hd.run("document.querySelector('[data-page=finish]').click()");
			await hd.send('Runtime.evaluate', { expression: "document.getElementById('try').click()", userGesture: true });
			hd = await browser.opened(`:${server.port}/index.html`);
			await until(() => hd.run(`new Promise((done) => {
				const ask = indexedDB.open('/userfs');
				ask.onsuccess = () => {
					const all = ask.result;
					const end = (found) => (all.close(), done(found));
					if (![...all.objectStoreNames].includes('FILE_DATA')) return end(false);
					all.transaction('FILE_DATA').objectStore('FILE_DATA').getAllKeys().onsuccess = (e) => end(e.target.result.some((k) => k.endsWith('/packs/harbor_league/pack.json')));
				};
			})`), 60, 'the pack in the game');
			PICKS[0] = '5:3';
		}
		await hd.go(server.url + '?perf');
		await until(() => hd.peek('typeof nhl95Hd === "object" && nhl95Hd.state === "ready" && nhl95Hd.here("core") && nhl95Hd.here("nhl9495")'), 90, 'the HD graphics');
		await hd.go(server.url + '?perf&online=create&pick=' + PICKS[0]);
	}
	const room = await until(() => hd.lines.join('\n').match(/"lobby_id":"([^"]+)"/)?.[1], 60, 'the room');
	await classic.go(`${server.url}?perf&online=join:${room}&pick=${PICKS[1]}`);
	await until(() => hd.lines.some((l) => l.startsWith('online: wire slot')) && classic.lines.some((l) => l.startsWith('online: wire slot')), 60, 'the start');
	const from = [hd.lines.length, classic.lines.length];
	const end = Date.now() + SECONDS * 1000;
	const playing = [classic, ...(desktop ? [] : [hd])].map((page) => play(page, () => Date.now() < end, KEYS));
	await sleep(14000);
	if (cutOff) {
		const before = server.relays.length;
		const cut = server.cut(5000);
		await sleep(3500);
		await classic.shot('cut');
		await until(() => server.relays.length > before, 15, 'a new connection to the match');
		console.log('     refused meanwhile:', cut.refused);
		check(server.relays.at(-1).url === cut.url, 'the player who was cut off comes back into the match by himself');
	}
	for (const n of [1, 2, 3]) {
		await Promise.all([classic.shot(`${n}-classic`), ...(desktop ? [] : [hd.shot(`${n}-hd`)])]);
		await sleep(12000);
	}
	if (!desktop) check(await hd.run('nhl95Hd.mounting') === 'done', 'the match gets the HD files');
	check(await classic.run('nhl95Hd.mounting') === '', 'the other one plays classic');
	await Promise.all(playing);
	const host = await until(() => {
		const log = readdirSync(join(out, 'rooms')).map((f) => readFileSync(join(out, 'rooms', f), 'utf8')).join('\n');
		return [...log.matchAll(/host-room: step (\d+),.*/g)].findLast((m) => Number(m[1]) >= 3600)?.[0];
	}, 20, 'a minute of play');
	console.log('     ' + host);
	check(/desyncs 0,/.test(host), 'the server and both players agree after a minute');
	for (const [who, page, n] of [['HD', hd, from[0]], ['classic', classic, from[1]]]) {
		const own = page.lines.slice(n);
		const fps = own.filter((l) => l.includes('PERF')).slice(2).map((l) => Number(l.match(/fps=([\d.]+)/)[1]));
		console.log('     ' + who, own.filter((l) => l.startsWith('online: step')).at(-1));
		const mean = fps.reduce((sum, f) => sum + f, 0) / fps.length;
		check(fps.length > 5 && mean >= 58 && Math.min(...fps) > 50, `${who} sustains near 60 fps`, `mean ${mean.toFixed(2)}, samples ${fps.join(' ')}`);
		const bad = wrong(own, /HD graphics|HD artwork/);
		// (the browser itself reports the connection that was cut)
		check(bad.filter((l) => !(cutOff && /WebSocket/i.test(l))).length === 0, `${who} has no errors or warnings`, bad.slice(0, 5).join('\n     '));
	}
	if (cutOff) {
		await hd.key('Escape', 27, { after: 600 });
		await hd.shot('leave');
		await hd.key('ArrowRight', 39, { after: 300 });
		await hd.key('Enter', 13, { after: 1500 });
		await sleep(2500);
		await classic.shot('left');
		const over = await until(() => hd.lines.find((l) => l.startsWith('online: match over')), 10, 'the player who leaves is out');
		check(over.startsWith('online: match over (2)'), 'Esc and an answer leave the match', over.slice(0, 40));
	}
} catch (err) {
	check(false, 'the test ran to its end', err.stack);
} finally {
	game?.kill();
	await browser.stop();
	lobby.kill();
	server.stop();
}
finish('ONLINE');
