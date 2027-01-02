// A roster pack goes from one browser to the other (net/PackShare.gd), on the trial page for codes (CodeCheck):
//   node tests/web/share.mjs            a pack with 60 MB of pictures arrives, is installed and is there at the next visit
//   node tests/web/share.mjs cut        the one who has it closes the page halfway: nothing is left at the other one
//   node tests/web/share.mjs room       with keys in a room, by an invite link: Get, then a match of two teams of that league
//   node tests/web/share.mjs codes      the same by codes, on a page without Online
// The pack is the sample league with invented pictures, or with PACK=<folder> those of that pack. Needs tools/build-web.sh, Node 22 or newer, and for `room` the lobby
// server (docs/ONLINE.md), which LOBBY names.
import { execFileSync, spawn } from 'node:child_process';
import { createWriteStream, existsSync, mkdirSync, readFileSync, readdirSync, rmSync, statSync } from 'node:fs';
import { join, resolve } from 'node:path';
import { browse, check, finish, freePort, lobbyExe, root, serve, sleep, until, wrong } from './lib.mjs';

const wanted = process.argv.slice(2).length ? process.argv.slice(2) : ['whole', 'cut'];
wanted.sort((a, b) => (a === 'cut') - (b === 'cut'));      // (it closes the page of the one who has the pack)
const out = join(root, 'tmp/web/share-test-' + wanted.join('-'));
rmSync(out, { recursive: true, force: true });
mkdirSync(out, { recursive: true });

// Photos with so much grain that they stay large as WebP too: 60 MB here, more than 10 on the way
const MAKE = `
import json, pathlib, random, struct, sys, zipfile, zlib
folder, to, photos = pathlib.Path(sys.argv[1]), sys.argv[2], int(sys.argv[3])
real = pathlib.Path(sys.argv[4]) if sys.argv[4] else None
dice = random.Random(95)
W, H = 260, 286
grain = bytes(90 + b % 48 for b in range(256))
def chunk(kind, data):
    return struct.pack('>I', len(data)) + kind + data + struct.pack('>I', zlib.crc32(kind + data))
def png():
    rows = dice.randbytes(W * 3 * H).translate(grain)
    raw = b''.join(b'\\0' + rows[y * W * 3:(y + 1) * W * 3] for y in range(H))
    return b'\\x89PNG\\r\\n\\x1a\\n' + chunk(b'IHDR', struct.pack('>IIBBBBB', W, H, 8, 2, 0, 0, 0)) + chunk(b'IDAT', zlib.compress(raw, 1)) + chunk(b'IEND', b'')
faces = {}
with zipfile.ZipFile(to, 'w', zipfile.ZIP_STORED) as z:
    for path in sorted(folder.rglob('*')):
        if path.is_file() and not path.name.startswith('.') and path.parent.name != 'faces':
            z.write(path, 'harbor_league/' + path.relative_to(folder).as_posix())
    for i in range(photos):
        faces['man %d' % i] = {'photo': 'man-%d-photo.png' % i}
        z.writestr('harbor_league/faces/man-%d-photo.png' % i, png())
    for path in sorted((real / 'faces').glob('*.png')) if real else []:
        z.write(path, 'harbor_league/faces/' + path.name)
    z.writestr('harbor_league/faces/faces.json', (real / 'faces/faces.json').read_bytes() if real else json.dumps({'version': 1, 'faces': faces}))
`;
const PHOTOS = process.env.PACK ? readdirSync(join(process.env.PACK, 'faces')).filter((n) => n.endsWith('-photo.png')).length : 380;
const zip = join(out, 'league.zip');
execFileSync('python3', ['-I', '-c', MAKE, join(root, 'maker/sample/harbor_league'), zip, process.env.PACK ? '0' : String(PHOTOS), process.env.PACK ?? '']);
console.log(`     the pack has ${(statSync(zip).size / 1e6).toFixed(1)} MB`);

const web = resolve(process.env.WEB ?? join(root, 'build/web'));
const LOBBY = wanted.includes('room') ? await freePort() : 0;
let lobby;
if (LOBBY) {
	mkdirSync(join(out, 'rooms'));
	const godot = execFileSync(join(root, 'tools/find-godot.sh'), { encoding: 'utf8' }).trim();
	lobby = spawn(lobbyExe, [], { cwd: out, stdio: ['ignore', 'pipe', 'pipe'], env: { PATH: process.env.PATH, HOME: process.env.HOME,
		ADMIN_BIND_ADDR: 'off', LOBBY_MAX_ROOMS_PER_IP: '20', LOBBY_MAX_CONNS_PER_IP: '40', BIND_ADDR: `127.0.0.1:${LOBBY}`, DATABASE_URL: `sqlite:${join(out, 'lobby.db')}?mode=rwc`,
		NHL94_HOST_LOG_DIR: join(out, 'rooms'), GAME_HOST_NAME: 'nhl95', GAME_HOST_EXE: godot,
		GAME_HOST_ARGS: `--headless --path ${root} --audio-driver Dummy --log-file ${join(out, 'host.log')} -- --host-room` } });
	process.on('exit', () => lobby.kill());         // (also when a check below throws)
	const log = createWriteStream(join(out, 'lobby.log'));
	lobby.stdout.pipe(log);
	lobby.stderr.pipe(log);
}
// ?menu: the page as built without Online
const server = await serve({ web, lobby: LOBBY, answer: (path, request, reply, headers) => {
	if (path !== '/index.html' || !/[?&]menu/.test(request.url)) return false;
	reply.writeHead(200, headers(path)).end(readFileSync(join(web, 'index.html'), 'utf8').replace('data-online="yes"', 'data-online="no"'));
	return true;
} });
// the lobby's messages, for the test to read
const inPage = `(() => {
	window.said = [];
	window.heard = [];
	const put = WebSocket.prototype.send;
	const seen = new WeakSet();
	WebSocket.prototype.send = function (d) {
		if (!seen.has(this)) {
			seen.add(this);
			this.addEventListener('message', (e) => { if (typeof e.data === 'string') heard.push(JSON.parse(e.data)); });
		}
		if (typeof d === 'string') said.push(JSON.parse(d));
		return put.call(this, d);
	};
})()`;
const browser = await browse(out, ['--disable-renderer-backgrounding', '--disable-background-timer-throttling', '--disable-backgrounding-occluded-windows']);
const ENTER = ['Enter', 13, '\r'], DOWN = ['ArrowDown', 40];
const press = async (page, ...keys) => { for (const [name, code, text] of keys) await page.key(name, code, { text, after: 250 }); };
const shown = (page, id) => page.peek(`document.getElementById('code').hidden ? '' : (document.getElementById('code-${id}').value || document.getElementById('code-${id}').textContent)`);
const code = (page) => until(async () => (await shown(page, 'own'))?.startsWith('NHL95+') && shown(page, 'own'), 60, 'a code');
const paste = (page, text) => page.run(`(() => { const f = document.getElementById('code-paste'); f.focus(); f.value = ${JSON.stringify(text)};
	f.dispatchEvent(new ClipboardEvent('paste', { bubbles: true })); })()`);
// the sizes of the files of the player's packs, as the browser has kept them
const kept = (page) => page.run(`new Promise((done, no) => {
	const ask = indexedDB.open('/userfs');
	ask.onerror = () => no(ask.error);
	ask.onsuccess = () => {
		if (!ask.result.objectStoreNames.contains('FILE_DATA')) { ask.result.close(); done({}); return; }
		const out = {};
		const all = ask.result.transaction('FILE_DATA').objectStore('FILE_DATA').openCursor();
		all.onsuccess = () => {
			const at = all.result;
			if (!at) { ask.result.close(); done(out); return; }
			if (at.key.includes('/packs') && at.value.contents) out[at.key.slice(at.key.lastIndexOf('/packs') + 1)] = at.value.contents.length;
			at.continue();
		};
	};
})`);
const packs = async (page) => {
	page.lines.length = 0;
	await page.go(server.url + '?perf');
	await until(() => page.lines.some((l) => l.includes('PERF')), 60, 'the game');
	await sleep(1500);
	const rows = await page.run('document.documentElement.dataset.online') === 'yes' ? 6 : 5;
	await press(page, ...Array(rows).fill(DOWN), ENTER, ENTER);
};
const said = (page) => page.lines.filter((l) => l.startsWith('linkcheck: pack'));
const connect = async (ann, bob) => {
	for (const page of [ann, bob]) page.lines.length = 0;
	await Promise.all([ann.go(`${server.url}?linkcheck=invite&give=harbor_league`), bob.go(`${server.url}?linkcheck=reply&get=harbor_league`)]);
	const invite = await code(ann);
	await until(async () => (await shown(bob, 'title')) === 'I have a code', 60, 'the other page');
	await paste(bob, invite);
	await paste(ann, await code(bob));
	await until(() => said(bob).length > 0, 40, 'the pack to begin');
};

let ann;
const visitors = [];
const visitor = async (name) => {
	const page = await browser.visitor({ width: 1280, height: 760, before: inPage });
	await page.send('Network.setCookie', { name: 'nhl95_name', value: name, url: server.url });
	visitors.push(page);
	return page;
};
const LEFT = ['ArrowLeft', 37], RIGHT = ['ArrowRight', 39], UP = ['ArrowUp', 38];
// The league has the first number of a player's own packs, 5. Packs of seasons in the build come after it (docs/PACKS.md)
const own = join(root, 'private/packs');
const after = existsSync(own) ? readdirSync(own).map((n) => join(own, n, 'pack.json')).filter((f) => existsSync(f) && JSON.parse(readFileSync(f, 'utf8')).set > 5).length : 0;
const toLeague = Array(after + 1).fill(LEFT);
// Both are in the room, the one who has the pack on "My roster set"; the other one's first row is "I'm ready"
const inRoom = async (name, guest) => {
	await press(ann, ...toLeague);
	await sleep(1500);
	await guest.shot(`${name}-1-offer`);
	await press(guest, DOWN, DOWN, DOWN, DOWN);
	await guest.shot(`${name}-2-row`);
	await press(guest, ENTER);
	await sleep(1200);
	await Promise.all([guest.shot(`${name}-3-coming`), ann.shot(`${name}-3-giving`)]);
	const began = Date.now();
	await until(async () => (await kept(guest))['packs/harbor_league/pack.json'], 60, 'the pack at the other one');
	check(true, `${name}: Get brings the pack`, `${((Date.now() - began) / 1000 + 1.2).toFixed(1)} s`);
	await sleep(1500);
	await guest.shot(`${name}-4-here`);
	await press(guest, ...toLeague, DOWN, RIGHT);      // (the selection is on "My roster set") another team of the league
	await sleep(1500);
	await Promise.all([guest.shot(`${name}-5-chosen`), ann.shot(`${name}-5-chosen-other`)]);
	await press(guest, UP, UP, ENTER);
	await sleep(1200);
	await press(ann, ENTER);              // Start, which is selected now
	if (name === 'codes') {               // (its log has no steps)
		await sleep(15000);
		await Promise.all([guest.shot('codes-6-match'), ann.shot('codes-6-match-other')]);
		guest.go('about:blank');
		const ended = await until(() => ann.lines.find((l) => l.startsWith('online: the match ended')), 30, 'the end of the match');
		check(ended.includes('Eve has left the match'), 'codes: a match was on', ended);
		return;
	}
	const step = (page) => Number(page.lines.filter((l) => l.startsWith('online: step')).at(-1)?.match(/step (\d+)/)[1] ?? 0);
	await until(() => step(ann) > 0 && step(guest) > 0, 40, 'the match');
	await Promise.all([guest.shot(`${name}-6-match`), ann.shot(`${name}-6-match-other`)]);
	await until(() => step(ann) >= 600 && step(guest) >= 600, 40, 'ten seconds of play');
	await guest.shot(`${name}-7-match`);
	const last = ann.lines.filter((l) => l.startsWith('online: step')).at(-1);
	console.log('     ' + last);
	check(/desyncs \[\]/.test(last), `${name}: a match of two teams of the league, the same for both`);
};
const run = {
	async whole() {
		const bob = await visitor('Bob');
		await connect(ann, bob);
		await until(() => /pack (done|failed)/.test(said(bob).at(-1)), 120, 'the pack');
		console.log('     ' + said(bob).join('\n     '));
		check(said(bob).at(-1).includes('done Harbor League, version'), 'whole: the pack arrives and is installed', said(bob).at(-1));
		const files = await until(async () => { const k = await kept(bob); return k['packs/harbor_league/pack.json'] && k; }, 20, 'the pack in the browser\'s store');
		const photos = Object.keys(files).filter((f) => f.endsWith('-photo.webp'));
		const size = Object.values(files).reduce((n, b) => n + b, 0);
		check(photos.length === PHOTOS, 'whole: with all its pictures, made smaller', `${photos.length} photos, ${(size / 1e6).toFixed(1)} MB`);
		check(!Object.keys(files).some((f) => /packs\.(new|old)/.test(f)), 'whole: nothing is left beside it');
		await packs(bob);
		await bob.shot('whole-installed');
	},
	async cut() {
		const cee = await visitor('Cee');
		await connect(ann, cee);
		await until(() => /coming [3-9]0 %/.test(said(cee).at(-1)), 60, 'a part of the pack');
		await ann.shot('cut-giving');
		await ann.leave();
		visitors.splice(visitors.indexOf(ann), 1);
		await until(() => said(cee).at(-1).includes('failed'), 40, 'the end');
		console.log('     ' + said(cee).join('\n     '));
		check(said(cee).at(-1).includes('failed connection'), 'cut: the other one is told', said(cee).at(-1));
		await sleep(1500);
		const files = Object.keys(await kept(cee));
		check(files.length === 0, 'cut: nothing of it is kept', files.slice(0, 3).join(' '));
	},
	async room() {
		const dan = await visitor('Dan');
		const open = async (page, room) => {
			page.lines.length = 0;
			await page.go(`${server.url}?online=menu&perf&room=${room}`);
			await until(() => page.lines.some((l) => l.startsWith('PERF')), 60, 'the page');
		};
		await open(ann, 'none');
		await until(() => ann.peek('heard.some((m) => m.op === "error")'), 40, 'the Online page');
		await sleep(500);
		await press(ann, ENTER);              // Create a room
		const id = await until(() => ann.peek('heard.find((m) => m.op === "created")?.lobby_id'), 10, 'the room');
		await open(dan, id);
		await until(() => dan.peek('said.concat(heard).filter((m) => m.op === "signal").length >= 2'), 40, 'the link in the room');
		await sleep(4500);                    // the ways are measured
		await inRoom('room', dan);
		const sets = await dan.run('heard.filter((m) => m.op === "launch").at(-1).slots.map((s) => s.mod_offer.nhl95.set)');
		check(sets.join() === 'harbor_league,harbor_league', 'room: both play with the league', sets.join());
		const teams = await dan.run('heard.filter((m) => m.op === "launch").at(-1).slots.map((s) => s.mod_offer.nhl95.team)');
		check(teams[0] !== teams[1], 'room: with two teams of it', teams.join());
		console.log('     ' + await dan.run('said.filter((m) => m.op === "set_ready").map((m) => [m.mod_offer?.nhl95?.set, m.mod_offer?.nhl95?.team, m.ready].join(":")).join(" ")'));
	},
	async codes() {
		const eve = await visitor('Eve');
		const both = [ann, eve];
		for (const page of both) page.lines.length = 0;
		await Promise.all(both.map((p) => p.go(server.url + '?menu&perf')));
		await Promise.all(both.map((p) => until(() => p.lines.some((l) => l.startsWith('PERF')), 60, 'the game')));
		await sleep(3000);
		await Promise.all(both.map((p) => press(p, DOWN, DOWN, ENTER)));      // Play a friend
		await sleep(1200);
		await Promise.all([press(ann, ENTER), press(eve, DOWN, ENTER)]);
		await paste(eve, await code(ann));
		await paste(ann, await code(eve));
		await until(async () => (await shown(ann, 'title')) === '' && (await shown(eve, 'title')) === '', 30, 'the room');
		await sleep(1500);
		await inRoom('codes', eve);
	},
};
try {
	ann = await visitor('Ann');
	await ann.send('Page.setInterceptFileChooserDialog', { enabled: true });
	await packs(ann);
	await press(ann, ENTER);
	const field = await until(async () => {
		const got = await ann.send('Runtime.evaluate', { expression: 'document.getElementById("pack-file")' });
		return got.result.result.objectId && got.result.result.objectId;
	}, 5, 'the file window');
	await ann.send('DOM.setFileInputFiles', { files: [zip], objectId: field });
	await until(async () => (await kept(ann))['packs/harbor_league/pack.json'], 60, 'the pack at the one who has it');
	await ann.shot('has-it');
	for (const name of wanted) await run[name]();
	for (const page of visitors) {
		const bad = wrong(page.lines);
		check(bad.length === 0, 'no errors or warnings', bad.slice(0, 5).join('\n     '));
	}
} catch (err) {
	check(false, 'the test ran to its end', err.stack);
	for (const [i, page] of visitors.entries()) {
		await page.shot(`failed-${i}`).catch(() => {});
		console.log('     ' + page.lines.slice(-12).join('\n     '));
	}
} finally {
	await browser.stop();
	server.stop();
	lobby?.kill();
}
finish('PACK SHARING');
