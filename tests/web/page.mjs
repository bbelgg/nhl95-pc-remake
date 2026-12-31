// The page around the game (tools/web/shell.html, shell.js) in a real headless Chrome, with the site's
// rules but without its leave for inline scripts:
//   node tests/web/page.mjs [part of a check's name]     (needs tools/build-web.sh and Node 22 or newer)
// A download that stops, one that is cut off, a phone, a browser without WebGL 2, two tabs, the
// warning before a match is left, and the page after Exit. The warning and Exit also from the game's own menus. About three minutes.
import { mkdirSync, readFileSync } from 'node:fs';
import { join } from 'node:path';
import { browse, check, csp, faceOff, finish, root, serve, sleep, until, wrong } from './lib.mjs';

const web = join(root, 'build/web');
const out = join(root, 'tmp/web/page-test');
mkdirSync(out, { recursive: true });
const wanted = process.argv[2] ?? '';

const site = { asked: [], half: '', cut: '' };    // half: this file stops midway, until go() is called; cut: it breaks off there
const server = await serve({
	rules: csp.replace(/(script-src[^;]*) 'unsafe-inline'/, '$1'),
	answer(path, request, reply, headers) {
		site.asked.push(path);
		if (path !== site.half && path !== site.cut) return false;
		const data = readFileSync(join(web, path));
		const middle = data.length >> 1;
		reply.writeHead(200, headers(path, data.length)).write(data.subarray(0, middle));
		if (path === site.half) site.go = () => reply.end(data.subarray(middle));
		else setTimeout(() => reply.destroy(), 300);
		return true;
	},
});
const browser = await browse(out);
const what = (page) => page.peek('document.getElementById("notice").dataset.what');
const words = (page) => page.run('document.getElementById("notice").innerText.replace(/\\s*\\n\\s*/g, " | ")');
const shows = async (page, name, seconds = 5) => {
	await until(async () => await what(page) === name, seconds, 'the notice ' + name);
	await page.shot(name);
	return words(page);
};
const click = async (page, words) => {
	const at = await page.run(`(() => { const b = [...document.querySelectorAll('#notice button')].find((b) => b.textContent === ${JSON.stringify(words)}).getBoundingClientRect(); return [b.x + b.width / 2, b.y + b.height / 2]; })()`);
	for (const type of ['mousePressed', 'mouseReleased']) await page.send('Input.dispatchMouseEvent', { type, x: at[0], y: at[1], button: 'left', clickCount: 1 });
};
const plays = (page) => until(() => page.lines.some((l) => l.includes('PERF')), 60, 'the game');
const covered = (page) => page.run('!document.getElementById("notice").hidden || !document.getElementById("status").hidden');
const big = () => site.asked.filter((p) => /index\.(js|wasm|pck)$/.test(p));
const open = (options = {}) => browser.visitor({ url: server.url + '?perf', ...options });

const parts = {
	async start() {
		const page = await open({ before: 'window.persists = 0; { const ask = StorageManager.prototype.persist; StorageManager.prototype.persist = function () { persists++; return ask.call(this); }; }' });
		await plays(page);
		check(!await covered(page), 'the game starts and nothing covers it');
		check((await page.run('navigator.locks.query().then((l) => l.held.map((k) => k.name).join())')) === 'nhl95', 'the tab holds the lock');
		check(await page.run('persists') === 1, 'the browser is asked once to keep the saved games');
		check(await page.run('document.activeElement.id') === 'canvas', 'the keys go to the game');

		// the warning
		let asked = 0;
		page.dialog = (type) => {
			asked += type === 'beforeunload' ? 1 : 0;
			return false;
		};
		await page.key('ArrowDown', 40);      // (a page that nobody touched may not ask)
		await page.run('nhl95Leave(true)');
		await page.run('void setTimeout(() => location.reload())');
		await until(() => asked === 1, 5, 'the question');
		await sleep(500);
		check(await page.run('persists') === 1, 'a match: the browser asks before the page is left, and it stays');
		const from = page.lines.length;
		await page.run('nhl95Leave(false); void setTimeout(() => location.reload())');
		await until(() => page.lines.slice(from).some((l) => l.includes('PERF')), 60, 'the game after a reload');
		check(asked === 1, 'after it: no question, and a reload plays on without another tab in the way');

		// Exit
		await page.run('nhl95Leave(true); nhl95Closed()');
		check(/closed.*Play again/.test(await shows(page, 'closed')), 'Exit: the page says so', await words(page));
		page.lines.length = 0;
		await click(page, 'Play again');
		await plays(page);
		check(asked === 1 && !await covered(page), 'Play again starts it');
		const bad = wrong(page.lines);
		check(bad.length === 0, 'no errors or warnings, no script refused by the rules', bad.slice(0, 5).join('\n     '));
		await page.run('engine.requestQuit()');
		await shows(page, 'closed', 10);
		check((await page.run('navigator.locks.query().then((l) => l.held.length)')) === 0, 'an engine that ended by itself: the same page, and the lock is free');
		await page.leave();
	},
	async game() {
		// what the game itself calls, from its scripts
		const page = await open();
		await plays(page);
		await page.run('window.told = []; { const leave = nhl95Leave; window.nhl95Leave = (on) => { told.push(on); leave(on); }; } 0');
		await sleep(1500);
		await page.key('Escape', 27, { after: 500 });      // the HD offer, if there is one
		await page.shot('menu');
		await faceOff(page);
		await until(() => page.run('told.at(-1) === true'), 30, 'the warning of a match');
		check(true, 'a match turns the warning on');
		await sleep(3000);
		await page.shot('match');
		const bad = wrong(page.lines);
		check(bad.length === 0, 'without errors', bad.slice(0, 5).join('\n     '));
		// Exit from the menu's first page
		await page.run('nhl95Leave(false); void setTimeout(() => location.reload())');
		page.lines.length = 0;
		await plays(page);
		await sleep(1500);
		await page.key('Escape', 27, { after: 700 });
		await page.shot('exit');
		await page.key('ArrowRight', 39, { after: 300 });
		await page.key('Enter', 13, { text: '\r' });
		await shows(page, 'closed', 10);
		check(true, 'Exit in the menu leads to the page that says so');
		await page.leave();
	},
	async tabs() {
		const first = await open();
		await plays(first);
		await first.run('nhl95Leave(true)');
		site.asked.length = 0;
		const second = await browser.open({ url: server.url + '?perf', context: first.context });
		check(/already open in another tab/.test(await shows(second, 'tab')) && !/instead/.test(await words(second)), 'a second tab during a match: only told so', await words(second));
		check(big().length === 0, 'and it has downloaded nothing', big().join(' '));
		await first.run('nhl95Leave(false)');
		check(/instead/.test(await shows(second, 'tab-free')), 'after the match it may take over', await words(second));
		await browser.all.send('Target.activateTarget', { targetId: (await second.send('Target.getTargetInfo')).result.targetInfo.targetId });
		console.log('     the first tab is hidden:', await first.run('document.hidden'));
		// what the first tab's game has written, but not yet to the browser's storage, must be there
		await click(second, 'Use this tab instead');
		check(/another tab/.test(await shows(first, 'moved', 20)), 'the first tab closes its game', await words(first));
		await plays(second);
		check(!await covered(second), 'and the second one starts');
		check(await first.run('engine.rtenv === null'), 'the first engine has ended');
		const third = await browser.open({ url: server.url + '?perf', context: first.context });
		await shows(third, 'tab-free');
		await second.close();
		await plays(third);
		check(!await covered(third), 'a tab that waits starts when the other is closed');
		await first.leave();
	},
	async stall() {
		site.half = '/index.pck';
		const page = await open();
		const began = Date.now();
		const said = await shows(page, 'stalled', 40);
		check(Date.now() - began > 18000 && /stopped.*Reload/.test(said), 'a download that stops: said after 20 seconds', `${((Date.now() - began) / 1000).toFixed(0)} s: ${said}`);
		site.half = '';
		site.go();
		await plays(page);
		check(!await covered(page), 'when it goes on after all, so does the game');
		await page.leave();
	},
	async cut() {
		for (const file of ['/index.pck', '/index.wasm', '/index.js']) {
			site.cut = file;
			const page = await open();
			const said = await shows(page, 'failed', 15);
			check(/did not load.*Reload/.test(said), `${file} is cut off: said at once`, said);
			site.cut = '';
			page.lines.length = 0;
			await click(page, 'Reload');
			await plays(page);
			check(!await covered(page), 'and Reload plays');
			await page.leave();
		}
	},
	async phone() {
		const devices = {
			phone: 'Mozilla/5.0 (Linux; Android 16; Pixel 9) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/143.0.0.0 Mobile Safari/537.36',
			iPad: 'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/26.0 Safari/605.1.15',
		};
		for (const [name, userAgent] of Object.entries(devices)) {
			const page = await open({ url: 'about:blank', width: 800, height: 420 });
			await page.send('Emulation.setUserAgentOverride', { userAgent });
			await page.send('Emulation.setTouchEmulationEnabled', { enabled: true, maxTouchPoints: 5 });
			await page.send('Emulation.setEmulatedMedia', { features: [{ name: 'any-hover', value: 'none' }, { name: 'any-pointer', value: 'coarse' }] });
			site.asked.length = 0;
			await page.go(server.url + '?perf');
			const hover = await page.run('matchMedia("(any-hover: hover)").matches');
			if (name === 'iPad' && hover) { console.log('     (this Chrome cannot pretend to have no mouse: the iPad is left out)'); await page.leave(); continue; }
			const said = await shows(page, 'handheld');
			await sleep(500);
			check(/computer with a keyboard or a controller.*Continue anyway/.test(said) && big().length === 0, `a ${name} is asked before the download`, said);
			await click(page, 'Continue anyway');
			await plays(page);
			check(!await covered(page), 'Continue anyway starts it');
			page.lines.length = 0;
			await page.go(server.url + '?perf');
			await plays(page);
			check(!await covered(page), 'and is remembered');
			await page.run('localStorage.clear()');
			page.lines.length = 0;
			await page.go(server.url + '?perf');
			await shows(page, 'handheld');
			await page.key('a', 65);
			await plays(page);
			check(!await covered(page), 'a key of a real keyboard goes on too');
			await page.leave();
		}
	},
	async webgl() {
		site.asked.length = 0;
		const page = await open({ before: '{ const get = HTMLCanvasElement.prototype.getContext; HTMLCanvasElement.prototype.getContext = function (kind, ...more) { return kind === "webgl2" ? null : get.call(this, kind, ...more); }; }' });
		check(/WebGL 2/.test(await shows(page, 'webgl')) && big().length === 0, 'without WebGL 2: said before the download', await words(page));
		await page.leave();
	},
};
try {
	for (const [name, part] of Object.entries(parts)) if (name.includes(wanted)) {
		console.log('--- ' + name);
		await part();
	}
} catch (err) {
	check(false, 'the test ran to its end', err.stack);
	for (const page of browser.pages) {
		await page.shot('stuck').catch(() => {});
		console.log(await words(page).catch(() => ''), '\n' + page.lines.slice(-15).join('\n'));
	}
} finally {
	await browser.stop();
	server.stop();
}
finish('PAGE');
