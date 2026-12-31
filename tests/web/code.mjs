// Two browsers that connect by codes which people pass on (net/CodeLink.gd, docs/CODE-PLAY-PLAN.md), on the trial
// page (CodeCheck) and with its panel (tools/web/code.js). No lobby and no other server is running:
//   node tests/web/code.mjs            quick: wrong pastes first, then the right ones; late: the reply is pasted
//                                      after 35 s, and until then the one who invited cannot be reached, as behind
//                                      a router
//   node tests/web/code.mjs match      a room without a lobby (CodeRoom): a whole match with short periods, then
//                                      another one that the one who replied leaves by closing the page (two minutes)
//   node tests/web/code.mjs menu       "Play a friend" from the menu of a version without Online, with keys: a name, the
//                                      codes, the room, a match that one of them leaves by closing the page
//   LATE=300 node tests/web/code.mjs late     after five minutes
// Needs tools/build-web.sh and Node 22 or newer.
import { createSocket } from 'node:dgram';
import { mkdirSync, readFileSync, rmSync } from 'node:fs';
import { join, resolve } from 'node:path';
import { browse, check, finish, play, root, serve, sleep, until, wrong } from './lib.mjs';

const wanted = process.argv.slice(2).length ? process.argv.slice(2) : ['quick', 'late', 'match', 'menu'];
const LATE = Number(process.env.LATE ?? 35);
const out = join(root, 'tmp/web/code-test-' + wanted.join('-'));
rmSync(out, { recursive: true, force: true });
mkdirSync(out, { recursive: true });

const web = resolve(process.env.WEB ?? join(root, 'build/web'));
// ?menu: the page as built without Online
const server = await serve({ web, answer: (path, request, reply, headers) => {
	if (path !== '/index.html' || !/[?&]menu/.test(request.url)) return false;
	reply.writeHead(200, headers(path)).end(readFileSync(join(web, 'index.html'), 'utf8').replace('data-online="yes"', 'data-online="no"'));
	return true;
} });
const browser = await browse(out, ['--disable-renderer-backgrounding', '--disable-background-timer-throttling', '--disable-backgrounding-occluded-windows']);
// an address where nobody answers
const silent = createSocket('udp4');
await new Promise((r) => silent.bind(0, r));

// the states of the page's connection; ?silent=PORT: the other side's port is that one. ?menu: which servers it would
// ask for its address (asked), without asking them
const inPage = `(() => {
	window.asked = [];
	const Real = RTCPeerConnection;
	window.RTCPeerConnection = function (config) {
		asked.push((config?.iceServers ?? []).flatMap((s) => s.urls).join(' '));
		return new Real(/[?&]menu/.test(location.search) ? { ...config, iceServers: [] } : config);
	};
	window.RTCPeerConnection.prototype = Real.prototype;
	window.states = [];
	const set = RTCPeerConnection.prototype.setRemoteDescription;
	RTCPeerConnection.prototype.setRemoteDescription = function (d) {
		window.remote = d.sdp;
		this.addEventListener('connectionstatechange', () => states.push(this.connectionState));
		const port = new URLSearchParams(location.search).get('silent');
		return set.call(this, port ? { type: d.type, sdp: d.sdp.replace(/(a=candidate:\\S+ 1 udp \\d+ \\S+) \\d+/g, '$1 ' + port) } : d);
	};
})()`;
const visitor = async (query) => {
	const page = await browser.visitor({ width: 1000, height: 700, before: inPage });
	await page.go(`${server.url}?${query}`);
	return page;
};
const shown = (page, id) => page.peek(`document.getElementById('code').hidden ? '' : (document.getElementById('code-${id}').value || document.getElementById('code-${id}').textContent)`);
const code = (page) => until(async () => (await shown(page, 'own'))?.startsWith('NHL95+') && shown(page, 'own'), 60, 'a code');
// as a paste does it: the text, then the event
const paste = (page, text) => page.run(`(() => { const f = document.getElementById('code-paste'); f.focus(); f.value = ${JSON.stringify(text)};
	f.dispatchEvent(new ClipboardEvent('paste', { bubbles: true })); })()`);
const refused = async (page, name, text, words) => {
	await paste(page, text);
	await until(async () => (await shown(page, 'problem'))?.includes(words), 5, `"${words}"`).catch(() => {});
	const said = await shown(page, 'problem');
	check(said.includes(words), `${name} is refused`, said);
};
const result = (page) => JSON.parse(page.lines.find((l) => l.startsWith('linkcheck: result'))?.slice(18) ?? 'null');

const run = {
	async quick() {
		const [a, b] = await Promise.all([visitor('linkcheck=invite'), visitor('linkcheck=reply')]);
		const invite = await code(a);
		check(invite.length <= 170, 'the invite is short', `${invite.length} characters`);
		await a.shot('invite');
		await until(async () => (await shown(b, 'title')) === 'I have a code', 60, 'the other page');
		await b.shot('paste');
		await refused(b, 'a text without a code', 'hello', 'no code in that text');
		await refused(b, 'half a code', invite.slice(0, 90), 'part of the code is missing');
		await refused(a, 'the own invite', invite, 'your own invite');
		await b.shot('refused');
		await paste(b, `Play me: ${invite.slice(0, 70)}\n${invite.slice(70)} (Anna)`);
		const reply = await code(b);
		check(reply.length <= 170, 'the reply is short', `${reply.length} characters`);
		await b.shot('reply');
		await a.run('document.getElementById("code-copy").click()');
		await sleep(300);
		check(/Copied|Select/.test(await shown(a, 'copy')), 'the button copies the code', await shown(a, 'copy'));
		await paste(a, reply);
		await ends('quick', a, b);
		await a.shot('works');
	},
	async late() {
		const [a, b] = await Promise.all([visitor('linkcheck=invite'), visitor(`linkcheck=reply&silent=${silent.address().port}`)]);
		const invite = await code(a);
		await until(async () => (await shown(b, 'title')) === 'I have a code', 60, 'the other page');
		await paste(b, invite);
		const reply = await code(b);
		await sleep(LATE * 1000);
		const states = await b.run('states.join(" ")');
		check(states.includes('failed') && !states.includes('connected'), `late: the browser has given up before the reply is in, after ${LATE} s`, states);
		check((await code(b)) === reply && (await code(a)) === invite, 'late: both pages still show their codes');
		await paste(a, reply);
		await ends('late', a, b);
	},
	async match() {
		// (five against none, so that it does not go to overtime)
		const more = `&perf&matches=2&period=10&settings=${encodeURIComponent('{"skaters_away":0}')}`;
		const [a, b] = await Promise.all([visitor('online=invite&pick=0:3' + more), visitor('online=reply&pick=0:14' + more)]);
		const invite = await code(a);
		await until(async () => (await shown(b, 'title')) === 'I have a code', 60, 'the other page');
		await paste(b, invite);
		await paste(a, await code(b));
		const both = [['the one who invited', a], ['the one who replied', b]];
		const lines = (page, start) => page.lines.filter((l) => l.startsWith(start));
		const step = (page) => Number(lines(page, 'online: step').at(-1)?.match(/step (\d+)/)[1] ?? 0);
		await until(() => both.every(([, p]) => lines(p, 'online: direct (true)').length === 1), 40, 'the first match');
		check(await shown(a, 'title') === '' && await shown(b, 'title') === '', 'match: the panel is gone');
		const going = { on: true };
		const keys = both.map(([, p]) => play(p, () => going.on));
		await until(() => both.every(([, p]) => lines(p, 'online: match over').length === 1), 420, 'the end of the match');
		for (const [who, p] of both) {
			const over = lines(p, 'online: match over')[0];
			console.log('     ' + who, over);
			check(over.includes('match over (1)'), `match: ${who} played to the end`);
		}
		check(/desyncs \[\]/.test(lines(a, 'online: match over')[0]), 'match: the two players agree');
		await until(() => both.every(([, p]) => lines(p, 'online: direct (true)').length === 2), 40, 'the rematch');
		await until(() => step(a) >= 600 && step(a) < 3000 && step(b) >= 600, 60, 'ten seconds of the rematch');
		check(true, 'match: another one on the same connection');
		going.on = false;
		await Promise.all(keys);
		for (const [who, p] of both) {
			const fps = p.lines.filter((l) => l.includes('PERF')).map((l) => Number(l.match(/fps=([\d.]+)/)[1])).slice(2);
			console.log('     ' + who, 'fps', fps.join(' '));
			const bad = wrong(p.lines);
			check(bad.length === 0, `match: ${who} has no errors or warnings`, bad.slice(0, 3).join(' | '));
		}
		await a.shot('rematch');
		const t0 = Date.now();
		await b.leave();
		await until(() => lines(a, 'online: match over').length === 2, 40, 'the end of the rematch');
		check(lines(a, 'online: match over')[1].includes('match over (3)'), 'match: the one who invited is told when the other page closes', `after ${((Date.now() - t0) / 1000).toFixed(1)} s`);
	},
	async menu() {
		const [a, b] = await Promise.all([visitor('menu&perf'), visitor('menu&perf')]);
		const both = [a, b];
		const enter = (page, after = 900) => page.key('Enter', 13, { text: '\r', after });
		const down = async (page, n) => { for (let i = 0; i < n; i++) await page.key('ArrowDown', 40, { after: 250 }); };
		await Promise.all(both.map((p) => until(() => p.peek(`document.getElementById('status').hidden`), 60, 'the game')));
		await sleep(3000);
		await Promise.all(both.map((p) => p.key('Escape', 27, { after: 700 })));      // the HD offer
		await a.shot('1-menu');
		await Promise.all(both.map(async (p) => { await down(p, 2); await enter(p, 1500); }));
		await a.shot('2-page');
		check((await a.run('asked.length')) === 0, 'menu: nobody is asked for an address before the choice');
		// a player without a name is asked for one
		const named = async (page, name, below) => {
			await down(page, below);
			await enter(page, 700);
			if (name === 'Ann') await page.shot('3-name');
			for (const c of name) await page.key(c, c.toUpperCase().charCodeAt(0), { text: c, hold: 50, after: 80 });
			await enter(page, 700);
		};
		await Promise.all([named(a, 'Ann', 0), named(b, 'Bob', 1)]);
		const invite = await code(a);
		const stun = readFileSync(join(web, 'index.html'), 'utf8').match(/data-stun="([^"]*)"/)[1];
		const asked = (await a.run('asked')).filter(Boolean).join();
		check(asked === (stun ? `stun:${stun}` : ''), 'menu: the address comes from the STUN server the page was built with', asked);
		await a.shot('4-invite');
		// Back asks when a code is out, and Wait brings the same code back
		await a.key('Escape', 27, { after: 900 });
		await a.shot('5-back');
		check(await shown(a, 'title') === '', 'menu: Back hides the panel for a question');
		await enter(a);
		check(await shown(a, 'own') === invite, 'menu: Wait goes on with the same code');
		check(await shown(b, 'title') === 'I have a code', 'menu: the other page waits for the code', await shown(b, 'title'));
		await paste(b, invite);
		const reply = await code(b);
		await b.shot('6-reply');
		await paste(a, reply);
		await until(async () => (await shown(a, 'title')) === '' && (await shown(b, 'title')) === '', 30, 'the room');
		await sleep(1500);
		await a.shot('7-room-a');
		await enter(b);              // I'm ready
		await sleep(700);
		await b.shot('8-room-b');
		await enter(a);              // Start, which is selected now
		await sleep(9000);
		await a.shot('9-match-a');
		await b.shot('9-match-b');
		check(await a.run('document.getElementById("code").hidden'), 'menu: the panel stays away');
		const bad = both.flatMap((p) => wrong(p.lines));
		check(bad.length === 0, 'menu: no errors or warnings', bad.slice(0, 3).join(' | '));
		const t0 = Date.now();
		const ends = () => a.lines.find((l) => l.startsWith('online: the match ended'));
		b.go('about:blank');         // (as closing the page)
		await until(ends, 30, 'the end of the match').catch(() => {});
		check(ends()?.includes('Bob has left the match') && Date.now() - t0 < 3000, 'menu: a closed page is told at once', `${ends()} after ${((Date.now() - t0) / 1000).toFixed(1)} s`);
		await a.shot('10-left');
		await sleep(5000);
		await a.shot('11-after');
		await enter(a);              // Back
		await a.shot('12-page');
	},
};
const ends = async (name, a, b) => {
	await until(() => result(a) && result(b), 60, `${name}: the results`);
	for (const [who, page, other] of [['the one who invited', a, 'reply'], ['the one who replied', b, 'invite']]) {
		const r = result(page);
		check(r.came === 600 && r.damaged === 0 && r.twice === 0, `${name}: ${who} got everything`, JSON.stringify(r));
		check(page.lines.some((l) => l.includes(`heard hello from the one with ?linkcheck=${other}`)), `${name}: ${who} heard the other one's room`);
		const bad = wrong(page.lines);
		check(bad.length === 0, `${name}: ${who} has no errors or warnings`, bad.slice(0, 3).join(' | '));
	}
};

await Promise.all(wanted.map((name) => run[name]().catch((err) => check(false, `${name} ran to its end`, String(err)))));
silent.close();
await browser.stop();
server.stop();
finish('CODE');
