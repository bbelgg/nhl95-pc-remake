// The direct link between two browsers (net/DirectLink.gd, docs/P2P.md) without a match, through the
// real lobby server on this computer, over connections of different quality:
//   node tests/web/direct.mjs                     the link: numbered datagrams (LinkCheck)
//   node tests/web/direct.mjs match rough whole   matches on it (DirectSession), the creator's page the host
//   node tests/web/direct.mjs menus server        the online room itself, played with keys: the way chosen at
//                                                 Start, a player who leaves, "Always use the server"
//   node tests/web/direct.mjs rematch             a short match from the room to its end, and another one
// The lobby is always 40 to 60 ms away each way. The direct way passes a UDP proxy of this script,
// which delays, loses and reorders; "plain" goes without it. "stun" runs only when it is
// named: it asks the live server (STUN names another) for the public addresses, through the proxy, because Chrome stops asking as soon
// as a way works, and on one computer that is at once. Needs tools/build-web.sh, Node 22 or newer, and the lobby
// server (docs/ONLINE.md) built; LOBBY names its program. HOST_PACK=file.pck runs the server's matches on
// that pack instead of this source, e.g. the one that is live. MDNS=1 leaves the local addresses hidden
// as in a visitor's Chrome (only for "plain": the proxy needs to read them).
import { execFileSync, spawn } from 'node:child_process';
import { createSocket } from 'node:dgram';
import { createWriteStream, mkdirSync, rmSync } from 'node:fs';
import { join, resolve } from 'node:path';
import { browse, check, finish, freePort, lobbyExe, play, root, serve, setting, sleep, until, wrong } from './lib.mjs';

const web = resolve(process.env.WEB ?? join(root, 'build/web'));
const STUN = process.env.STUN ?? `${setting('NHL95_SITE') ?? 'localhost'}:3478`;
const LOBBY = await freePort();
// ms each way (delay to delay + jitter), the part lost
const SCENARIOS = {
	blocked: { delay: 0, jitter: 0, loss: 1 },
	plain: {},
	near: { delay: 8, jitter: 4, loss: 0.01 },
	far: { delay: 50, jitter: 20, loss: 0.03 },
	stun: { delay: 1, jitter: 0, loss: 0, stun: STUN },
	// a match: the creator's page stands still for 3 s, and leaves at the end
	match: { delay: 8, jitter: 4, loss: 0.01, match: true },
	rough: { delay: 50, jitter: 20, loss: 0.03, match: true },
	// a match with short periods to its end: after a tie five minutes of overtime (10 minutes at most,
	// so nothing is said about its speed: other tests may run beside it)
	whole: { delay: 8, jitter: 4, loss: 0.01, match: true, period: 5 },
	menus: { delay: 8, jitter: 4, loss: 0.01, room: true },
	server: { delay: 100, jitter: 10, loss: 0.01, room: true },
	// (five against none, so that it does not go to overtime)
	rematch: { delay: 8, jitter: 4, loss: 0.01, room: true, caps: { period_length: 10, skaters_away: 0 } },
};
const wanted = process.argv.slice(2).length ? process.argv.slice(2) : Object.keys(SCENARIOS).filter((n) => !SCENARIOS[n].match && !SCENARIOS[n].room && !SCENARIOS[n].stun);
const out = join(root, 'tmp/web/direct-test-' + wanted.join('-'));
rmSync(out, { recursive: true, force: true });
mkdirSync(join(out, 'rooms'), { recursive: true });
const godot = execFileSync(join(root, 'tools/find-godot.sh'), { encoding: 'utf8' }).trim();

const lobby = spawn(lobbyExe, [], { cwd: out, stdio: ['ignore', 'pipe', 'pipe'], env: { PATH: process.env.PATH, HOME: process.env.HOME,
	ADMIN_BIND_ADDR: 'off', LOBBY_MAX_ROOMS_PER_IP: '20', LOBBY_MAX_CONNS_PER_IP: '40', BIND_ADDR: `127.0.0.1:${LOBBY}`, DATABASE_URL: `sqlite:${join(out, 'lobby.db')}?mode=rwc`,
	NHL94_HOST_LOG_DIR: join(out, 'rooms'), GAME_HOST_NAME: 'nhl95', GAME_HOST_EXE: godot,
	GAME_HOST_ARGS: `--headless ${process.env.HOST_PACK ? '--main-pack ' + resolve(process.env.HOST_PACK) : '--path ' + root} --audio-driver Dummy --log-file ${join(out, 'host.log')} -- --host-room` } });
const lobbyLog = createWriteStream(join(out, 'lobby.log'));
lobby.stdout.pipe(lobbyLog);
lobby.stderr.pipe(lobbyLog);

// The direct way: a socket stands for each player's address. What arrives at A's goes to A from B's.
const ways = {};                  // scenario -> its two ends, {ip, port, socket}
const standIn = (name, ip, port) => new Promise((done) => {
	const w = SCENARIOS[name];
	if (ways[name]?.length === 2) endWay(name);      // another link
	const ends = ways[name] ??= [];
	const end = { ip, port, socket: createSocket('udp4') };
	end.socket.on('message', (data) => {
		const other = ends.find((e) => e !== end);
		if (!other || Math.random() < w.loss) return;
		setTimeout(() => { if (ways[name] === ends) other.socket.send(data, end.port, end.ip); }, w.delay + Math.random() * w.jitter);
	});
	end.socket.bind(0, () => { ends.push(end); done(end.socket.address().port); });
});
const endWay = (name) => {
	for (const e of ways[name] ?? []) e.socket.close();
	delete ways[name];
};
// In the page: the other player's addresses are replaced by the first one's stand-in.
const inPage = `(() => {
	// the lobby's messages, for the test to read; ?caps= goes into the settings of a created room
	const more = JSON.parse(new URLSearchParams(location.search).get('caps') ?? 'null');
	const put = WebSocket.prototype.send;
	window.said = [];
	window.heard = [];
	const seen = new WeakSet();
	WebSocket.prototype.send = function (d) {
		if (!seen.has(this)) {
			seen.add(this);
			this.addEventListener('message', (e) => { if (typeof e.data === 'string') heard.push(JSON.parse(e.data)); });
		}
		if (typeof d === 'string') {
			const m = JSON.parse(d);
			if (more && m.op === 'create') Object.assign(m.match_caps.nhl95, more);
			said.push(m);
			d = JSON.stringify(m);
		}
		return put.call(this, d);
	};
	const set = RTCPeerConnection.prototype.setRemoteDescription;
	window.addressTypes = [];
	window.gathering = [];
	const local = RTCPeerConnection.prototype.setLocalDescription;
	RTCPeerConnection.prototype.setLocalDescription = function (d) {
		const t0 = performance.now(), note = (what) => gathering.push(Math.round(performance.now() - t0) + ' ' + what);
		this.addEventListener('icecandidate', (e) => note(e.candidate ? e.candidate.type : 'no more'));
		this.addEventListener('icecandidateerror', (e) => note('error ' + e.errorCode + ' ' + e.errorText));
		this.addEventListener('icegatheringstatechange', () => note(this.iceGatheringState));
		return local.call(this, d);
	};
	RTCPeerConnection.prototype.setRemoteDescription = async function (d) {
		let lines = d.sdp.split('\\r\\n');
		const all = lines.filter((l) => l.startsWith('a=candidate:')).map((l) => l.split(' '));
		window.addressTypes = all.map((f) => f[7] + '/' + f[2].toLowerCase() + (f[4].includes(':') ? '6' : '4'));
		const way = new URLSearchParams(location.search).get('way');
		if (way) {
			const f = all.find((c) => c[2].toLowerCase() === 'udp' && /^[0-9.]+$/.test(c[4]));
			f[5] = await (await fetch('/udp?way=' + way + '&ip=' + f[4] + '&port=' + f[5])).text();
			lines = lines.filter((l) => !l.startsWith('a=candidate:'));
			lines.splice(lines.indexOf('a=end-of-candidates'), 0, f.join(' '));
		}
		return set.call(this, { type: d.type, sdp: lines.join('\\r\\n') });
	};
})()`;

const server = await serve({ web, lobby: LOBBY, async answer(path, request, reply) {
	if (path !== '/udp') return false;
	const { searchParams: ask } = new URL(request.url, 'http://localhost');
	reply.end(String(await standIn(ask.get('way'), ask.get('ip'), Number(ask.get('port')))));
	return true;
} });

// (addresses as numbers, not as names of the local network: the proxy needs them)
const browser = await browse(out, ['--disable-renderer-backgrounding', '--disable-background-timer-throttling',
	'--disable-backgrounding-occluded-windows', ...(process.env.MDNS ? [] : ['--disable-features=WebRtcHideLocalIpsWithMdns'])]);
const visitor = async (query, name = '') => {
	const page = await browser.visitor({ width: 800, height: 600, before: inPage });
	if (name) await page.send('Network.setCookie', { name: 'nhl95_name', value: name, url: server.url });
	await page.go(`${server.url}?${query}`);
	return page;
};
const over = (page) => page.lines.includes('linkcheck: over');
const result = (page) => JSON.parse(page.lines.find((l) => l.startsWith('linkcheck: result'))?.slice(18) ?? 'null');


const steps = (page) => page.lines.filter((l) => l.startsWith('online: step')).map((l) => Number(l.match(/step (\d+)/)[1]));
const ended = (page) => page.lines.find((l) => l.startsWith('online: match over'));
const matchTrial = async (name, say) => {
	const s = SCENARIOS[name];
	const more = `&direct&perf&way=${name}` + (s.period ? `&period=${s.period}` : '');
	const host = await visitor('online=create&pick=0:3' + more);
	const room = await until(() => host.lines.join('\n').match(/"lobby_id":"([^"]+)"/)?.[1], 30, 'the room');
	const guest = await visitor(`online=join:${room}&pick=0:14` + more);
	const both = [['creator', host], ['guest', guest]];
	await until(() => both.every(([, p]) => p.lines.some((l) => l.startsWith('online: direct (true)'))), 30, 'the start');
	let going = true;
	const playing = both.map(([, p]) => play(p, () => going));
	if (s.period) {
		await until(() => ended(host) && ended(guest), 600, 'the end of the match');
		going = false;
		await Promise.all(playing);
	} else {
		await until(() => steps(guest).at(-1) >= 600, 40, 'ten seconds of play');
		const before = steps(guest).length;
		await host.peek('{ const t = Date.now(); while (Date.now() - t < 3000); }');
		await until(() => steps(guest).at(-1) >= 2400 && steps(host).at(-1) >= 2400, 60, 'forty seconds of play');
		going = false;
		await Promise.all(playing);
		await Promise.all(both.map(([who, p]) => p.shot(`${name}-${who}`)));
		pages.delete(host);
		await host.leave();
		const t0 = Date.now();
		await until(() => ended(guest), 30, 'the guest notices that the creator left');
		say(ended(guest).startsWith('online: match over (3)'), 'the guest is told when the creator leaves', `after ${((Date.now() - t0) / 1000).toFixed(1)} s (3 of them the message)`);
	}
	console.log(`--- ${name}`, JSON.stringify(s));
	for (const [who, p] of both) {
		const last = p.lines.filter((l) => l.startsWith('online: step')).at(-1);
		console.log('     ' + who, last ?? '');
		if (s.period) console.log('     ' + who, ended(p));
		const fps = p.lines.filter((l) => l.includes('PERF')).map((l) => Number(l.match(/fps=([\d.]+)/)[1])).slice(2);
		const slow = fps.filter((f) => f < 50).length;
		if (!s.period) say(fps.length > 5 && slow <= (who === 'creator' && !s.period ? 2 : 1), `${who} runs smoothly`, 'fps ' + fps.join(' '));
		const bad = wrong(p.lines);
		say(bad.length === 0, `${who} has no errors or warnings`, bad.slice(0, 5).join('\n     '));
	}
	const told = (s.period ? ended(host) : host.lines.filter((l) => l.startsWith('online: step')).at(-1)) ?? '';
	say(/desyncs \[\]/.test(told), 'the two players agree');
	if (s.period) {
		for (const [who, p] of both) say(ended(p).startsWith('online: match over (1)'), `${who} played to the end`);
		const scores = (p) => Object.fromEntries(p.lines.map((l) => l.match(/^online: step (\d+),.* score (\S+),/)).filter(Boolean).map((m) => [m[1], m[2]]));
		const [a, b] = [scores(host), scores(guest)];
		const last = Object.keys(a).filter((n) => n in b).at(-1);
		say(a[last] === b[last], 'the same score', `${a[last]} after ${last} steps`);
	}
	for (const [, p] of both) if (pages.delete(p)) await p.leave();
	endWay(name);
};

const press = (page, key, code) => page.key(key, code, { hold: 90, after: 160 });
const enter = (page) => press(page, 'Enter', 13);
const down = (page) => press(page, 'ArrowDown', 40);
const roomTrial = async (name, say) => {
	const s = SCENARIOS[name];
	const open = async (room, who) => {
		const p = await visitor(`online=menu&perf&room=${room}&way=${name}` + (s.caps ? `&caps=${encodeURIComponent(JSON.stringify(s.caps))}` : ''), who);
		// (?perf leaves out "How to play", which a new visitor reads first)
		await until(() => p.lines.some((l) => l.startsWith('PERF')), 40, 'the page');
		return p;
	};
	const caps = (p) => p.peek('heard.filter((m) => m.match_caps).at(-1)?.match_caps');
	const launches = (p) => p.peek('heard.filter((m) => m.op === "launch").map((m) => m.match_caps)');
	const linked = (p) => p.peek('said.concat(heard).filter((m) => m.op === "signal").length');
	const meet = async (guest, host) => {
		await until(async () => (await caps(guest))?.host === 'player' && await linked(guest) >= 2, 30, 'the link in the room');
		await sleep(4500);                // the ways are measured
		await Promise.all([host.shot(`${name}-room-creator`), guest.shot(`${name}-room-guest`)]);
	};
	const start = async (guest, host) => {
		const n = (await launches(host)).length;
		await enter(guest);               // I'm ready
		await until(() => guest.peek('said.at(-1)?.ready === true || said.some((m) => m.op === "set_ready" && m.ready)'), 5, 'Ready');
		await sleep(800);
		await enter(host);                // Start: the selection has gone there
		return await until(async () => (await launches(host))[n], 15, 'the launch');
	};
	const playing = async (list, n = 600) => {
		const from = list.map((p) => p.lines.length);
		await until(() => list.every((p, i) => p.lines.slice(from[i]).some((l) => l.startsWith('online: step') && Number(l.match(/step (\d+)/)[1]) >= n)), 60, 'play');
	};
	const overs = (p) => p.lines.filter((l) => l.startsWith('online: match over'));
	const host = await open('none', 'Ann');
	await until(() => host.peek('heard.some((m) => m.op === "error")'), 40, 'the Online page');
	await sleep(500);
	await host.shot(`${name}-first`);
	await enter(host);                    // Create a room
	const room = await until(() => host.peek('heard.find((m) => m.op === "created")?.lobby_id'), 10, 'the room');
	let guest = await open(room, 'Bob');
	await until(() => guest.peek('heard.some((m) => m.op === "joined")'), 40, 'the guest in the room');
	await meet(guest, host);
	console.log(`--- ${name}`, JSON.stringify(s));
	let went = await start(guest, host);
	if (name === 'server') {
		say(went.host === 'server' && !went.direct, 'a slow direct way: the server runs the match', JSON.stringify([went.host, went.direct]));
		await playing([host, guest]);
		say(!host.lines.some((l) => l.includes('referee')), 'no referee in a browser');
	} else {
		say(went.host === 'player' && went.direct === 1, 'a fast direct way: the match goes direct', JSON.stringify([went.host, went.direct]));
		if (name === 'menus') {
			await playing([host, guest]);
			pages.delete(guest);
			const t0 = Date.now();
			await guest.leave();
			await sleep(2600);
			await host.shot(`${name}-silent`);
			await until(() => overs(host).length === 1, 20, 'the creator notices that the guest left');
			say(overs(host)[0].includes('match over (3)') && /desyncs \[\]/.test(overs(host)[0]), 'the creator is told when the guest closes the page', `after ${((Date.now() - t0) / 1000).toFixed(1)} s (3 of them the message)`);
			await sleep(700);
			await host.shot(`${name}-after`);
			// somebody else comes: linked again, and this one refuses it
			guest = await open(room, 'Cee');
			await until(() => guest.peek('heard.some((m) => m.op === "joined")'), 40, 'the second guest in the room');
			await meet(guest, host);
			for (let i = 0; i < 3; i++) await down(guest);
			await enter(guest);              // My jersey: Home
			await sleep(400);
			await host.shot(`${name}-jersey-turning`);
			await down(guest);
			await enter(guest);              // Always use the server: On
			await sleep(1500);
			const wears = await host.peek('heard.filter((m) => m.op === "lobby_update").at(-1).slots.map((s) => s.mod_offer?.nhl95?.jersey ?? null)');
			say(wears[0] === null && wears[1] === 0, "the creator's page is told of the guest's jersey", JSON.stringify(wears));
			await host.shot(`${name}-jersey`);
			await guest.shot(`${name}-refused`);
			for (let i = 0; i < 4; i++) await press(guest, 'ArrowUp', 38);
			went = await start(guest, host);
			say(went.host === 'server' && !went.direct, 'a guest who refuses it gets the server', JSON.stringify([went.host, went.direct]));
			await playing([host, guest]);
		} else {
			const going = { on: true };
			const keys = [play(host, () => going.on), play(guest, () => going.on)];
			await until(() => overs(host).length && overs(guest).length, 420, 'the end of the match');
			going.on = false;
			await Promise.all(keys);
			for (const [who, p] of [['creator', host], ['guest', guest]]) {
				console.log('     ' + who, overs(p)[0]);
				say(overs(p)[0].includes('match over (1)'), `${who} played to the end`);
			}
			say(/desyncs \[\]/.test(overs(host)[0]), 'the two players agree');
			await sleep(4500);
			await host.shot(`${name}-again`);
			say(await linked(guest) === 2, 'the link was kept for the rematch');
			say(await host.peek('heard.filter((m) => m.op === "lobby_update").at(-1).playing') === false, 'the room is told that the match is over');
			went = await start(guest, host);
			say(went.direct === 1, 'the rematch goes direct too');
			await playing([host, guest]);
		}
	}
	for (const [who, p] of [['creator', host], ['guest', guest]]) {
		const bad = wrong(p.lines);
		say(bad.length === 0, `${who} has no errors or warnings`, bad.slice(0, 5).join('\n     '));
		console.log('     ' + who, p.lines.filter((l) => l.startsWith('online: step')).at(-1));
		await p.shot(`${name}-end-${who}`);
		if (pages.delete(p)) await p.leave();
	}
	endWay(name);
};

const { pages } = browser;       // those still open
try {
	const trial = async (name) => {
		const say = (ok, what, detail) => check(ok, `${name}: ${what}`, detail);
		const s = SCENARIOS[name];
		if (s.match) return matchTrial(name, say);
		if (s.room) return roomTrial(name, say);
		const proxied = s.loss !== undefined;
		const more = (proxied ? `&way=${name}` : '') + (s.stun ? `&stun=${s.stun}` : '');
		const host = await visitor('linkcheck=create' + more);
		const room = await until(() => {
			if (over(host)) throw new Error('no lobby');
			return host.lines.join('\n').match(/linkcheck: room (\S+)/)?.[1];
		}, 30, 'the room');
		const guest = await visitor(`linkcheck=join:${room}${more}`);
		await until(() => over(guest) && (over(host) || name === 'blocked'), 50, name);
		console.log(`--- ${name}`, JSON.stringify(s));
		if (name === 'blocked') {
			say(guest.lines.some((l) => l.startsWith('linkcheck: failed')), 'a blocked way fails and says so', guest.lines.find((l) => l.startsWith('linkcheck: failed')));
		} else {
			for (const [who, page] of [['host', host], ['guest', guest]]) {
				const r = result(page);
				console.log('     ' + who, JSON.stringify(r));
				const lost = r ? 1 - r.came / r.sent : 1;
				say(r && r.damaged === 0 && r.twice === 0 && r.shed === 0 && r.big > 0, `${who}: datagrams whole and once, the largest too`);
				say(lost <= (s.loss ?? 0) * 2.5, `${who}: no more lost than the way loses`, `${(lost * 100).toFixed(1)} %`);
				say(r && r.rtt_ms >= 0 && r.rtt_ms < 2 * ((s.delay ?? 0) + (s.jitter ?? 0)) + 50, `${who}: the round trip is the direct way's`, `${r?.rtt_ms} ms, the lobby's ${r?.lobby_rtt_ms} ms`);
			}
			if (s.stun) console.log('     gathering:', await host.peek('gathering.join(", ")'), '|', await guest.peek('gathering.join(", ")'));
			console.log('     addresses heard:', await host.peek('addressTypes.join(" ")'), '|', await guest.peek('addressTypes.join(" ")'));
			if (s.stun) for (const p of [host, guest]) say((await p.peek('addressTypes')).some((a) => a.startsWith('srflx')), 'the other side sent its public address too');
		}
		const bad = wrong([...host.lines, ...guest.lines]);
		say(bad.length === 0, 'no errors or warnings', bad.slice(0, 5).join('\n     '));
		for (const p of [host, guest]) {
			pages.delete(p);
			await p.leave();
		}
		endWay(name);
	};
	// two at a time: more would slow each other's frames
	const left = [...wanted];
	await Promise.all([0, 1].map(async () => { while (left.length) await trial(left.shift()); }));
} catch (err) {
	check(false, 'the test ran to its end', err.stack);
	for (const p of pages) await p.shot('stuck-' + p.lines.length).catch(() => {});
	for (const p of pages) console.log(p.lines.slice(-25).join('\n') + '\n---');
} finally {
	for (const name of Object.keys(ways)) endWay(name);
	await browser.stop();
	lobby.kill();
	server.stop();
}
finish('DIRECT');
