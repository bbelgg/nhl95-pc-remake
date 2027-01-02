// "Try it in the game" of the league maker and "League maker" of the game (docs/PACK-MAKER-PLAN.md), in a real headless Chrome:
//   node tests/web/handover.mjs [out folder]        (needs tools/build-web.sh and Node 22 or newer)
// The example goes into a game that is not open yet, then once more, changed, into the one that runs.
import { mkdirSync } from 'node:fs';
import { join, resolve } from 'node:path';
import { browse, check, finish, root, serve, sleep, until, wrong } from './lib.mjs';

const out = resolve(process.argv[2] ?? join(root, 'tmp/web/handover-test'));
mkdirSync(out, { recursive: true });
const server = await serve();
const browser = await browse(out, ['--window-size=1400,950']);
let game;
try {
	const maker = await browser.visitor({ width: 1400, height: 950 });
	// a click as the player's own: a page may open a tab only then
	const click = async (page, id) => {
		await until(() => page.peek(`!!document.getElementById('${id}') && !document.getElementById('${id}').hidden`), 10, id);
		const { result } = await page.send('Runtime.evaluate', { expression: `document.getElementById('${id}').click()`, userGesture: true });
		if (result.exceptionDetails) throw new Error(JSON.stringify(result.exceptionDetails));
	};
	const said = (page, words) => until(() => page.peek(`document.body.textContent.includes(${JSON.stringify(words)})`), 15, words);
	const kept = (page) => page.run(`new Promise((done, no) => {
		const ask = indexedDB.open('/userfs');
		ask.onerror = () => no(ask.error);
		ask.onsuccess = () => {
			if (![...ask.result.objectStoreNames].includes('FILE_DATA')) { ask.result.close(); return done(''); }
			const store = ask.result.transaction('FILE_DATA').objectStore('FILE_DATA');
			const keys = store.getAllKeys();
			keys.onsuccess = () => {
				const key = keys.result.find((k) => k.endsWith('/packs/harbor_league/pack.json'));
				if (!key) { ask.result.close(); return done(''); }
				const got = store.get(key);
				got.onsuccess = () => { ask.result.close(); done(new TextDecoder().decode(got.result.contents)); };
			};
		};
	})`);

	await maker.go(server.url + 'maker/index.html');
	await until(() => maker.peek('document.documentElement.dataset.ready'), 10, 'the maker');
	await click(maker, 'example');
	await until(() => maker.peek("!!document.querySelector('[data-page=finish]')"), 10, 'the pages');
	await until(() => maker.peek("!document.getElementById('try').hidden"), 10, 'the button');
	await maker.shot('0-maker');
	await maker.send('Emulation.setDeviceMetricsOverride', { width: 390, height: 800, deviceScaleFactor: 2, mobile: true });
	await maker.shot('0-maker-phone');
	check(await maker.run('document.documentElement.scrollWidth <= innerWidth'), 'the button fits a phone');
	await maker.send('Emulation.clearDeviceMetricsOverride');
	await click(maker, 'try');
	await said(maker, 'The game opens in its own tab');
	game = await browser.opened('/index.html');
	// (/maker/index.html has it in its address too)
	if ((await game.run('location.pathname')).includes('maker')) throw new Error('the wrong tab');
	const first = await until(() => kept(game), 60, 'the pack in the game');
	check(JSON.parse(first).id === 'harbor_league', 'a game that was closed opens and installs the pack');
	await sleep(1500);
	await game.shot('1-first');
	check(await game.run("caches.open('nhl95-maker').then((c) => c.keys()).then((k) => k.length)") === 0, 'nothing of it is left in the browser\'s storage');

	// changed, into the game that runs
	await maker.run("document.querySelector('[data-page=pack]').click()");
	await maker.run(`(() => { const el = document.querySelector('[data-at$=":name"]'); el.focus(); el.select(); })()`);
	await maker.send('Input.insertText', { text: 'Harbor Trial' });
	await maker.key('Tab', 9);
	await click(maker, 'try');
	await said(maker, 'The game has it');
	await until(async () => (await kept(game)).includes('Harbor Trial'), 30, 'the changed pack in the game');
	check(true, 'a game that runs takes the changed one, the same version again');
	await sleep(1500);
	await game.shot('2-second');
	const tabs = (await browser.all.send('Target.getTargets')).result.targetInfos.filter((t) => t.type === 'page' && t.url !== 'about:blank');
	check(tabs.length === 2, 'no more tabs than the two', tabs.map((t) => t.url).join(' '));
	check(await maker.run("indexedDB.databases().then((all) => all.map((d) => d.name).join())") !== '', 'the saves are where they were');
	for (const [name, page] of [['the maker', maker], ['the game', game]]) {
		const errors = wrong(page.lines, /Roster pack/);
		check(errors.length === 0, `no errors or warnings in ${name}`, errors.slice(0, 5).join('\n     '));
	}
} catch (err) {
	check(false, 'the test ran to its end', err.stack);
	for (const page of browser.pages) await page.shot('failed-' + [...browser.pages].indexOf(page)).catch(() => {});
	console.log('     ' + (game?.lines.slice(-12).join('\n     ') ?? ''));
} finally {
	await browser.stop();
	server.stop();
}
finish('HAND-OVER');
