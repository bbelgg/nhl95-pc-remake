// Roster packs in the browser build (Extras > Roster packs), in a real headless Chrome with a fresh profile:
//   node tests/web/packs.mjs [out folder]        (needs tools/build-web.sh and Node 22 or newer)
// The zip is a copy of a pack of this computer under another name, with an invented logo. PACK is its folder;
// without it the first one in private/packs.
import { execFileSync } from 'node:child_process';
import { existsSync, mkdirSync, readdirSync, readFileSync, writeFileSync } from 'node:fs';
import { join, resolve } from 'node:path';
import { browse, check, finish, root, serve, sleep, until, wrong } from './lib.mjs';

const out = resolve(process.argv[2] ?? join(root, 'tmp/web/packs-test'));
mkdirSync(out, { recursive: true });
const own = join(root, 'private/packs');
const from = process.env.PACK ?? (existsSync(own) ? join(own, readdirSync(own).find((n) => existsSync(join(own, n, 'pack.json'))) ?? '') : '');
if (!existsSync(join(from, 'pack.json'))) throw new Error('no roster pack to try with: PACK=<folder>');

const MAKE = `
import json, pathlib, sys, zipfile
folder, to, version = pathlib.Path(sys.argv[1]), sys.argv[2], int(sys.argv[3])
info = json.loads((folder / 'pack.json').read_text())
info.update(id='trial', set=40, name='Trial League', tag='TRY', short='TRY', version=version)
logo = '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 40 20"><rect width="40" height="20" fill="#c22"/></svg>'
with zipfile.ZipFile(to, 'w', zipfile.ZIP_DEFLATED) as z:
    z.writestr('trial/pack.json', json.dumps(info))
    for name in info['files']:
        z.write(folder / name, 'trial/' + name)
    for path in sorted((folder / 'logos').glob('[!.]*')):
        z.write(path, 'trial/logos/' + path.name)
    for path in sorted((folder / 'faces').glob('[!.]*')):
        z.write(path, 'trial/faces/' + path.name)
    z.writestr('trial/logos/TRY-%s.svg' % info['teams'][0]['code'], logo)
`;
const make = (name, version) => {
	const to = join(out, name);
	execFileSync('python3', ['-I', '-c', MAKE, from, to, String(version)]);
	return to;
};
const first = make('trial-1.zip', 1);
const second = make('trial-2.zip', 2);
const bad = join(out, 'bad.zip');
writeFileSync(bad, 'this is no zip file');

const server = await serve();
const browser = await browse(out, ['--window-size=1920,1080']);
let page;
try {
	page = await browser.visitor({ width: 1920, height: 1080 });
	const { lines, send, run, shot } = page;
	const DOWN = ['ArrowDown', 40], RIGHT = ['ArrowRight', 39], ENTER = ['Enter', 13, '\r'], ESC = ['Escape', 27];
	const press = async (...keys) => { for (const [name, code, text] of keys) await page.key(name, code, { text, after: 250 }); };
	const open = async () => {
		lines.length = 0;
		await send('Page.navigate', { url: server.url + '?perf' });
		await until(() => lines.some((l) => l.includes('PERF')), 60, 'the game');
		await sleep(1500);
	};
	const toPacks = async () => {
		const rows = await run('document.documentElement.dataset.online') === 'yes' ? 6 : 5;
		await press(...Array(rows).fill(DOWN), ENTER, ENTER);
	};
	// the files of the player's packs, as the browser has kept them
	const kept = () => run(`new Promise((done, no) => {
		const ask = indexedDB.open('/userfs');
		ask.onerror = () => no(ask.error);
		ask.onsuccess = () => {
			const keys = ask.result.transaction('FILE_DATA').objectStore('FILE_DATA').getAllKeys();
			keys.onsuccess = () => { ask.result.close(); done(keys.result.filter((k) => k.includes('/packs')).map((k) => k.slice(k.lastIndexOf('/packs') + 1))); };
		};
	})`);
	const choose = async (file) => {
		await press(ENTER);
		const { result } = await until(async () => {
			const got = await send('Runtime.evaluate', { expression: 'document.getElementById("pack-file")' });
			return got.result.result.objectId && got;
		}, 5, 'the file window');
		await send('DOM.setFileInputFiles', { files: [file], objectId: result.result.objectId });
		await run('document.getElementById("pack-file").id = "used"');
	};

	await send('Page.setInterceptFileChooserDialog', { enabled: true });
	await open();
	await toPacks();
	await shot('0-page');
	await choose(bad);
	await sleep(800);
	await shot('1-bad');
	check((await kept()).length === 0, 'what is no pack is not kept');

	let began = Date.now();
	await choose(first);
	const files = await until(async () => { const k = await kept(); return k.includes('packs/trial/pack.json') && k; }, 20, 'the pack in the browser\'s store');
	check(files.some((f) => /^packs\/trial\/logos\/TRY-.*\.png$/.test(f)), 'the pack is kept, its SVG logo as a picture', `${((Date.now() - began) / 1000).toFixed(1)} s, ${files.length} files`);
	check(!files.some((f) => /packs\.(new|old)/.test(f)), 'and nothing is left beside it');
	const men = existsSync(join(from, 'faces')) ? readdirSync(join(from, 'faces')).filter((n) => !n.startsWith('.')) : [];
	check(men.every((n) => files.includes('packs/trial/faces/' + n)), 'and its faces', `${men.length} files`);
	const pictures = existsSync(join(from, 'logos')) ? readdirSync(join(from, 'logos')).filter((n) => !n.startsWith('.')) : [];
	const lost = pictures.filter((n) => !files.includes('packs/trial/logos/' + n.replace(/svg$/, 'png')));
	check(lost.length === 0, 'with all the logos it had', `${pictures.length} ${lost.join(' ')}`);
	await sleep(300);
	await shot('2-installed');

	// the next visit: a home team from it, then the newer version
	await open();
	// (Options, Home team, the last roster set; back on the match-up)
	await press(ENTER, ['ArrowUp', 38], ENTER, ...Array(3).fill(['e', 69, 'e']), ...Array(5).fill(RIGHT), ESC);
	await sleep(400);
	await shot('3-team');
	await press(ESC, ESC);
	await open();
	await toPacks();
	await choose(second);
	await sleep(3000);
	await shot('4-newer');

	// it stands among those that came with the game, by its set number. They only tell what they hold.
	const before = existsSync(own) ? readdirSync(own).map((n) => join(own, n, 'pack.json')).filter((f) => existsSync(f) && JSON.parse(readFileSync(f, 'utf8')).set < 40).length : 0;
	await press(...Array(before + 2).fill(DOWN), ENTER);      // (Install and League maker are above them)
	await shot('5-remove');
	await press(RIGHT, ENTER);
	await until(async () => !(await kept()).some((f) => f.startsWith('packs/trial')), 15, 'the pack to go');
	await shot('6-removed');
	check(true, 'removing it frees the store');

	// the league maker gets to know the teams that are here
	await press(...Array(before + 1).fill(['ArrowUp', 38]), ENTER);
	const names = await until(() => run("caches.open('nhl95-maker').then((c) => c.match(new URL('set-names.json', location.href))).then((a) => a ? a.json() : null)"), 10, 'the names for the league maker').catch(() => null);
	check(names?.sets[0].set === 'nhl9495' && names.sets[0].teams.length === 26 && names.sets[0].teams[0].men.length > 20, 'League maker tells the page which teams are here', names?.sets.map((s) => `${s.name} ${s.teams.length}`).join(', '));

	// a controller's button: the browser opens no file window, and the page says so
	await run('Object.defineProperty(navigator, "userActivation", { value: { isActive: false }, configurable: true }); nhl95Packs.pick("/tmp/x.zip", 1000)');
	await sleep(400);
	await shot('7-key');
	const errors = wrong(lines, /Roster pack/);
	check(errors.length === 0, 'no errors or warnings', errors.slice(0, 5).join('\n     '));
} catch (err) {
	check(false, 'the test ran to its end', err.stack);
	await page?.shot('failed').catch(() => {});
	console.log('     ' + (page?.lines.slice(-12).join('\n     ') ?? ''));
} finally {
	await browser.stop();
	server.stop();
}
finish('ROSTER PACKS');
