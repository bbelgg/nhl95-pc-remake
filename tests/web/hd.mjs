// The pictures of the HD graphics in the browser build, in a real headless Chrome with a fresh profile:
//   node tests/web/hd.mjs [out folder]        (needs tools/build-web.sh and Node 22 or newer)
// Serves build/web itself, so that it can damage, refuse and slow down parts.
import { execFileSync } from 'node:child_process';
import { existsSync, mkdirSync, readFileSync } from 'node:fs';
import { join, resolve } from 'node:path';
import { browse, check, faceOff, finish, root, serve, sleep, until, wrong } from './lib.mjs';

const web = join(root, 'build/web');
const out = resolve(process.argv[2] ?? join(root, 'tmp/web/hd-test'));
mkdirSync(out, { recursive: true });

// hang: so many parts stop midway and never go on
const site = { asked: [], damage: 0, hang: 0, refuse: false, delay: 0, stale: false, bare: false };
const list = JSON.parse(readFileSync(join(web, 'hd/index.json')));
const sets = [...new Set(list.files.map((f) => f.set))];
const partsOf = (...names) => new Set(list.files.filter((f) => names.includes(f.set)).flatMap((f) => f.parts.map((p) => p[0])));
const server = await serve({ async answer(path, request, reply, headers) {
	const file = join(web, path);
	const part = /^\/hd\/[0-9a-f]{64}$/.test(path);
	if (part) {
		site.asked.push(path.slice(4));
		if (site.delay) await sleep(site.delay);
	}
	if (path === '/hd/index.json' && (site.bare || site.stale)) {
		// no list any more, or the one of pictures that the site no longer has
		const old = structuredClone(list);
		old.files.find((f) => f.set === 'core').parts[0][0] = '0'.repeat(64);
		reply.writeHead(site.bare ? 404 : 200, headers(path)).end(site.bare ? '' : JSON.stringify(old));
		if (site.stale === 'once') site.stale = false;
	} else if (part && (site.refuse || !existsSync(file))) {
		reply.writeHead(site.refuse ? 503 : 404).end();
	} else if (part && site.damage > 0) {
		site.damage--;
		const data = readFileSync(file);
		data[data.length >> 1] ^= 1;
		reply.writeHead(200, headers(path, data.length)).end(data);
	} else if (part && site.hang > 0) {
		site.hang--;
		const data = readFileSync(file);
		reply.writeHead(200, headers(path, data.length)).write(data.subarray(0, data.length >> 1));
	} else return false;
	return true;
} });
const browser = await browse(out, ['--window-size=1920,1080']);

try {
	const page = await browser.visitor({ width: 1920, height: 1080 });
	const { lines, send, run, shot } = page;
	const hd = () => run('(({state,problem,mounting}) => ({state,problem,mounting}))(nhl95Hd)');
	const here = (...names) => run(`${JSON.stringify(names)}.every((n) => nhl95Hd.here(n))`);
	const come = (what, seconds, ...names) => until(() => here(...names), seconds, what);
	const stored = () => run('caches.open("nhl95-hd").then(c=>c.keys()).then(k=>k.map(r=>r.url.slice(r.url.lastIndexOf("/")+1)))');
	// what the page is told to bring into the game, and what to fetch
	const watch = () => run(`window.mounts = []; window.wants = [];
		{ const { mount, want } = nhl95Hd; nhl95Hd.mount = (f, n) => { mounts.push(n); return mount(f, n); }; nhl95Hd.want = (n) => { wants.push(n); return want(n); }; } 0`);
	const key = (name, code, text) => page.key(name, code, { text, after: 250 });
	page.clear = () => send('Storage.clearDataForOrigin', { origin: server.url.slice(0, -1), storageTypes: 'all' });
	const DOWN = ['ArrowDown', 40], RIGHT = ['ArrowRight', 39], ENTER = ['Enter', 13, '\r'], ESC = ['Escape', 27];
	const press = async (...keys) => { for (const k of keys) await key(...k); };
	const open = async () => {
		lines.length = 0;
		await run('window.left = true');
		await send('Page.navigate', { url: server.url + '?perf' });
		await until(() => run('!window.left && typeof nhl95Hd === "object" && nhl95Hd.state !== "checking"').catch(() => false), 15, 'hd.js');
	};
	const menu = async () => {
		await until(() => lines.some((l) => l.includes('PERF')), 60, 'the game');
		await sleep(1500);
	};
	const memory = () => {
		const got = {};
		for (const line of execFileSync('ps', ['-axo', 'pid=,command='], { encoding: 'utf8' }).split('\n')) {
			const kind = line.includes(out) && line.match(/--type=(gpu-process|renderer)/)?.[1];
			if (!kind) continue;
			const found = execFileSync('footprint', [line.trim().split(' ')[0]], { encoding: 'utf8' }).match(/Footprint:\s*([\d.]+) (KB|MB|GB)/);
			if (found) got[kind] = Math.max(got[kind] ?? 0, Math.round(found[1] * { KB: 0.001, MB: 1, GB: 1024 }[found[2]]));
		}
		return JSON.stringify(got);
	};

	// a new visitor is asked nothing: the shared pictures come by themselves, then the faces of NHL 94-95
	site.delay = 1500;
	site.damage = 2;
	await open();
	check(!await here('core'), 'a new visitor has nothing');
	await menu();
	await until(async () => site.asked.length > 4, 20, 'the first parts');
	await shot('0-first-visit');
	// Options is the second last row but one; the last page there has the switch, as its last row
	const online = await run('document.documentElement.dataset.online') === 'yes';
	const options = Array(online ? 4 : 3).fill(DOWN);
	const toSwitch = [...options, ENTER, ...Array(5).fill(['e', 69, 'e']), ['ArrowUp', 38]];
	await press(...toSwitch);
	await shot('1-switch');
	const half = await run('nhl95Hd.percent("core")');
	check(half > 0 && half < 100, 'the switch is there while they come', `${half} %`);

	// off: nothing more comes. On: it goes on with what it lacks
	await press(RIGHT);
	await sleep(1500);
	const before = site.asked.length;
	await sleep(1500);
	check(site.asked.length === before && !await here('core'), 'turned off, the rest does not come', `${before} parts`);
	await shot('2-off');
	site.delay = 0;
	await press(RIGHT);
	await come('the shared pictures', 60, 'core', 'nhl9495');
	await sleep(500);
	const twice = site.asked.length - new Set(site.asked).size;
	check(twice >= 2 && twice <= 2 + 4, 'turned on, it goes on; damaged and stopped parts come again', `${twice} twice`);
	const first = partsOf('core', 'nhl9495');
	check(site.asked.every((p) => first.has(p)), 'nothing of a roster pack comes unasked', `${first.size} parts`);
	check((await stored()).length === first.size + 1, 'nothing else is stored');
	await shot('3-here');

	// a match with it, of two teams of a pack: its logos come first, its faces after
	site.asked.length = 0;
	await open();
	await watch();
	await menu();
	check(await here('core', 'nhl9495') && site.asked.length === 0, 'they are there on the next visit');
	const packs = sets.filter((n) => n.endsWith('/logos')).map((n) => n.split('/')[0]);
	if (packs.length) {
		// Play a game, Options, Home team: its roster set is the first row
		await press(ENTER, ['ArrowUp', 38], ENTER, ['e', 69, 'e'], ['e', 69, 'e'], ['e', 69, 'e']);
		// a pack with faces where there is one
		const aim = sets.some((n) => n.endsWith('/faces')) ? '/faces' : '/logos';
		for (let n = 0; n < 8; n++) {
			await press(RIGHT);
			await sleep(1000);
			if ((await run('wants.at(-1) ?? ""')).split('\n').some((w) => w.endsWith(aim) && sets.includes(w))) break;
		}
		const picked = (await run('wants.at(-1) ?? ""')).split('\n').filter((n) => n.endsWith('/logos'));
		check(picked.length >= 1 && picked.length < packs.length, 'picking a pack asks for its pictures only', picked.join(' '));
		const all = picked.flatMap((n) => [n, n.replace('/logos', '/faces')]).filter((n) => sets.includes(n));
		await come('the pictures of the pack', 30, ...all);
		await until(() => run('mounts.some((m) => m.includes("/logos/"))'), 10, 'the logos in the menu');
		await sleep(800);
		await press(ESC);
		await sleep(500);
		await shot('4-teams');
		check(site.asked.every((p) => partsOf(...all).has(p)), 'and nothing else', `${site.asked.length} parts`);
		await press(ESC);
	}
	await faceOff(page);
	await until(() => run('mounts.some((m) => m.includes("stage5/"))'), 20, 'the match to ask for its files');
	await until(async () => ['done', 'failed'].includes((await hd()).mounting), 20, 'the files');
	check((await hd()).mounting === 'done' && await run('mounts.some((m) => m.includes("faces/") && !m.includes("live/"))'), 'the match gets the other files');
	await sleep(9000);
	await shot('5-match');
	console.log('     memory MB', memory());
	const perf = lines.filter((l) => l.includes('PERF'));
	console.log('     ' + perf.at(-1));
	check(Number(perf.at(-1).match(/fps=([\d.]+)/)[1]) > 50, 'it runs smoothly');
	await key('g', 71, 'g');
	await sleep(400);
	await shot('6-classic');
	await key('g', 71, 'g');
	await sleep(400);
	await shot('7-back');
	const bad = wrong(lines, /HD graphics/);
	check(bad.length === 0, 'no errors or warnings', bad.slice(0, 5).join('\n     '));

	// a part that the browser cleared comes again by itself
	await open();
	await menu();
	await until(async () => (await hd()).mounting === 'done', 20, 'the menu\'s files');
	const lost = await run(`caches.open("nhl95-hd").then(async c=>{const n=${JSON.stringify([...partsOf('core')][0])};const k=(await c.keys()).find(r=>r.url.endsWith(n));await c.delete(k);return n})`);
	site.asked.length = 0;
	await run('nhl95Hd.mount("/tmp-hd", nhl95Hd.files("core"))').catch(() => {});
	await come('the cleared part', 15, 'core');
	check((await hd()).mounting === 'failed' && site.asked.join() === lost, 'a cleared part is noticed and comes again', lost.slice(-8));

	// a site without the list leaves what is here
	site.bare = true;
	await open();
	check((await hd()).state === 'ready' && await here('core'), 'a site without the list leaves the pictures that are here');
	site.bare = false;

	// a site that does not answer: told, and tried again by itself. Then a part that stops midway,
	// given up after 20 seconds without a byte
	await page.clear();
	site.refuse = true;
	await open();
	await menu();
	await until(async () => (await hd()).problem === 'network', 30, 'the reason');
	await press(...toSwitch);
	await shot('8-network');
	check(!await here('core'), 'a silent site is told');
	// a match at once: in classic graphics, without a wait
	await press(ESC);
	const began = Date.now();
	await faceOff(page);
	await sleep(3000);
	await shot('9-classic-match');
	check((await hd()).mounting === '', 'and a match starts in classic graphics', `${((Date.now() - began) / 1000).toFixed(0)} s`);
	site.refuse = false;
	site.hang = 1;
	const went = Date.now();
	await come('the pictures after all', 90, 'core', 'nhl9495');
	check((await hd()).problem === '' && site.hang === 0, 'it goes on by itself, past a stalled part', `${((Date.now() - went) / 1000).toFixed(0)} s`);

	// the site gets new pictures while the page is open: the page reads the new list and goes on
	await page.clear();
	site.stale = 'once';
	await open();
	await menu();
	await come('the pictures of the new list', 60, 'core', 'nhl9495');
	await sleep(500);
	const kept = await stored();
	check(kept.length === first.size + 1 && !kept.includes('0'.repeat(64)), 'a page from before new pictures goes on with those');

	// an older version's parts go when the new ones are here
	await run('caches.open("nhl95-hd").then(c=>c.put(new URL("hd/" + "1".repeat(64), location.href).href, new Response("old")))');
	await open();
	await menu();
	await until(async () => (await stored()).length === first.size + 1, 20, 'the old part to go');
	check(await here('core', 'nhl9495'), 'parts of an older version go, the others stay');
	const late = wrong(lines, /HD graphics|HD download/);
	check(late.length === 0, 'without errors or warnings', late.slice(0, 5).join('\n     '));
} catch (err) {
	check(false, 'the test ran to its end', err.stack);
} finally {
	await browser.stop();
	server.stop();
}
finish('HD DOWNLOAD');
