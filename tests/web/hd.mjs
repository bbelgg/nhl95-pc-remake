// The HD download of the browser build, in a real headless Chrome with a fresh profile:
//   node tests/web/hd.mjs [out folder]        (needs tools/build-web.sh and Node 22 or newer)
// Serves build/web itself, so that it can damage, refuse and slow down parts.
import { execFileSync } from 'node:child_process';
import { createHash } from 'node:crypto';
import { existsSync, mkdirSync, readFileSync, rmSync, statSync } from 'node:fs';
import { join, resolve } from 'node:path';
import { browse, check, faceOff, finish, root, serve, sleep, until, wrong } from './lib.mjs';

const web = join(root, 'build/web');
const out = resolve(process.argv[2] ?? join(root, 'tmp/web/hd-test'));
mkdirSync(out, { recursive: true });

// hang: so many parts stop midway and never go on
const site = { asked: [], damage: 0, hang: 0, refuse: false, delay: 0, older: false, stale: false, bare: false };
// The page and the pack of before the live players (view/hd/live.gd), as visitors may still have them
const before3d = {
	'/hd.js': () => readFileSync(join(root, 'tests/web/old/hd-before-3d.js')),
	'/hd/index.json': () => {
		const list = JSON.parse(readFileSync(join(web, 'hd/index.json')));
		return Buffer.from(JSON.stringify({ ...list, format: 1, files: list.files.filter((f) => !f.path.startsWith('live/')) }));
	},
};
const server = await serve({ async answer(path, request, reply, headers) {
	const file = join(web, path);
	const part = /^\/hd\/[0-9a-f]{64}$/.test(path);
	if (part) {
		site.asked.push(path.slice(4));
		if (site.delay) await sleep(site.delay);
	}
	if (site.older && before3d[path]) {
		reply.writeHead(200, headers(path)).end(before3d[path]());
	} else if (path === '/hd/index.json' && (site.bare || site.stale)) {
		// no list any more, or the one of a pack that the site no longer has
		const list = JSON.parse(readFileSync(file));
		list.files[0].parts[0][0] = '0'.repeat(64);
		reply.writeHead(site.bare ? 404 : 200, headers(path)).end(site.bare ? '' : JSON.stringify(list));
	} else if (part && site.refuse) {
		reply.writeHead(503).end();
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
	const hd = () => run('(({state,problem,have,total,mounting}) => ({state,problem,have,total,mounting}))(nhl95Hd)');
	const state = (wanted, seconds) => until(async () => { const s = await hd(); return s.state === wanted && s; }, seconds, `state ${wanted}`);
	const stored = () => run('caches.open("nhl95-hd").then(c=>c.keys()).then(k=>k.length)');
	const key = (name, code, text) => page.key(name, code, { text, after: 250 });
	const DOWN = ['ArrowDown', 40], ENTER = ['Enter', 13, '\r'], ESC = ['Escape', 27];
	const press = async (...keys) => { for (const k of keys) await key(...k); };
	const open = async () => {
		lines.length = 0;
		await send('Page.navigate', { url: server.url + '?perf' });
		await until(() => run('typeof nhl95Hd === "object" && nhl95Hd.state !== "checking"').catch(() => false), 15, 'hd.js');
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

	// the menu starts it
	await open();
	check((await hd()).state === 'none', 'a new visitor has nothing');
	await menu();
	await shot('0-first-visit');
	await press(ESC);          // not now
	await shot('0-not-now');
	check((await hd()).state === 'none', 'not now downloads nothing');
	await open();              // the next visit does not ask: the keys below go to the hub
	await menu();
	// Extras is the last row: one further down with Online in the menu
	const rows = await run('document.documentElement.dataset.online') === 'yes' ? 6 : 5;
	await press(...Array(rows).fill(DOWN), ENTER);
	await shot('1-extras');
	await press(ENTER);
	await shot('2-offer');

	// the zip for the desktop game is an ordinary download
	const files = join(out, 'downloads');
	rmSync(files, { recursive: true, force: true });
	mkdirSync(files);
	await browser.all.send('Browser.setDownloadBehavior', { behavior: 'allow', browserContextId: page.context, downloadPath: files });
	await press(DOWN, ENTER);
	await shot('2-zip');
	const zip = join(files, 'nhl95-hd.zip');
	const digest = (file) => createHash('sha256').update(readFileSync(file)).digest('hex');
	await until(() => existsSync(zip), 30, 'the zip');
	check(digest(zip) === digest(join(web, 'hd/nhl95-hd.zip')), 'the menu saves the zip', `${(statSync(zip).size / 1e6).toFixed(0)} MB`);
	check((await hd()).state === 'none', 'and that is not the browser\'s own download');
	await press(['ArrowUp', 38]);

	site.delay = 250;
	await press(ENTER);
	await state('loading', 5);
	await until(async () => (await hd()).have > 2e6, 20, 'the first parts');
	await shot('3-loading');
	await press(ENTER);
	let now = await state('partial', 5);
	check(now.have > 0 && now.have < now.total, 'the menu pauses it', `${(now.have / 1e6).toFixed(0)} of ${(now.total / 1e6).toFixed(0)} MB`);

	// pausing and going on at once leaves one download with a right count
	for (let n = 0; n < 5; n++) {
		await run('void nhl95Hd.start()');
		await sleep(130);
		await run('nhl95Hd.pause()');
	}
	await sleep(600);
	now = await hd();
	check(now.state === 'partial' && now.problem === '' && now.have < now.total, 'quick pauses do no harm');

	// it goes on after a reload, with what it lacks
	site.delay = 0;
	const before = now.have;
	await open();
	now = await state('partial', 10);
	check(now.have >= before, 'a reload keeps the parts');
	site.asked.length = 0;
	site.damage = 2;
	const started = Date.now();
	await run('void nhl95Hd.start()');
	now = await state('ready', 60);
	const parts = await run('fetch("hd/index.json").then(r=>r.json()).then(i=>new Set(i.files.flatMap(f=>f.parts.map(p=>p[0]))).size)');
	check(now.have === now.total, 'it completes', `${((Date.now() - started) / 1000).toFixed(1)} s from this computer`);
	check(site.asked.length < parts && site.asked.length - new Set(site.asked).size === 2, 'only the missing parts, damaged ones again',
		`${site.asked.length} of ${parts}`);
	check(await stored() === parts + 1, 'nothing else is stored');

	// a match with it
	await open();
	await menu();
	check((await hd()).state === 'ready', 'it is there on the next visit');
	const mounted = (what) => until(async () => ['done', 'failed'].includes((await hd()).mounting), 20, what);
	await mounted('the logos');
	check((await hd()).mounting === 'done', 'the menu gets the team logos');
	await run('window.mounts = []; { const mount = nhl95Hd.mount; nhl95Hd.mount = (folder, names) => { mounts.push(names); return mount(folder, names); }; } 0');
	// a home team with a logo file: Options, Home team, the third roster set
	await press(ENTER, ['ArrowUp', 38], ENTER, ['e', 69, 'e'], ['e', 69, 'e'], ['e', 69, 'e'], ['ArrowRight', 39], ['ArrowRight', 39], ESC);
	await sleep(500);
	await shot('4-teams');
	await press(DOWN);
	await faceOff(page);
	await until(() => run('mounts.length > 0'), 20, 'the match to ask for its files');
	await mounted('the files');
	check((await hd()).mounting === 'done' && await run('mounts[0].includes("stage5/") && !mounts[0].includes("logos/")'), 'the match gets the other files');
	await sleep(9000);
	await shot('4-match');
	console.log('     memory MB', memory());
	const perf = lines.filter((l) => l.includes('PERF'));
	console.log('     ' + perf.at(-1));
	check(Number(perf.at(-1).match(/fps=([\d.]+)/)[1]) > 50, 'it runs smoothly');
	await key('g', 71, 'g');
	await sleep(400);
	await shot('5-classic');
	await key('g', 71, 'g');
	await sleep(400);
	await shot('6-back');
	const bad = wrong(lines, /HD graphics/);
	check(bad.length === 0, 'no errors or warnings', bad.slice(0, 5).join('\n     '));

	// a part that the browser cleared, and a site that does not answer
	await open();
	await menu();
	await mounted('the logos');     // the menu's own files, before the test takes one away
	const lost = await run('caches.open("nhl95-hd").then(async c=>{const k=(await c.keys()).find(r=>!r.url.endsWith("json"));await c.delete(k);return k.url})');
	await run('nhl95Hd.mount("/tmp-hd", nhl95Hd.names)').catch(() => {});
	now = await hd();
	check(now.mounting === 'failed' && now.state === 'partial', 'a cleared part is noticed', `${lost.slice(-8)} ${now.mounting} ${now.state}`);
	site.refuse = true;
	await run('nhl95Hd.start()');
	now = await hd();
	check(now.state === 'partial' && now.problem === 'network', 'a silent site stops it with a reason');
	site.refuse = false;
	// Hold the final index write open after the last part arrives. Removing
	// the pack must win even if that write completes afterwards.
	await run(`{
		const put = Cache.prototype.put;
		Cache.prototype.put = async function (url, data) {
			await put.call(this, url, data);
			if (url.endsWith('index.json') && nhl95Hd.have === nhl95Hd.total) {
				Cache.prototype.put = put;
				await new Promise(resolve => window.finishWrite = resolve);
			}
		};
		window.retry = nhl95Hd.start();
	} 0`);
	await until(() => run('typeof finishWrite === "function"'), 20, 'last index write');
	await run('nhl95Hd.remove()');
	await run('finishWrite(); retry');
	check((await hd()).state === 'none' && await stored() === 0, 'a late write cannot restore a removed download');
	await open();
	await run('nhl95Hd.start()');
	check((await hd()).state === 'ready', 'and it can be tried again');
	site.bare = true;
	await open();
	check((await hd()).state === 'ready', 'a site without the pack leaves the one that is here');
	site.bare = false;
	await open();
	await run('nhl95Hd.remove()');
	check((await hd()).state === 'none' && await stored() === 0, 'removing it frees the space');

	// a part that stops midway: given up after 20 seconds without a byte, and asked for again
	site.asked.length = 0;
	site.hang = 1;
	const began = Date.now();
	await run('void nhl95Hd.start()');
	now = await state('ready', 40);
	check(Date.now() - began > 19000 && site.asked.length - new Set(site.asked).size === 1, 'a stalled part is asked for again', `${((Date.now() - began) / 1000).toFixed(0)} s`);
	await run('nhl95Hd.remove()');

	// the site gets a new pack while the page is open
	site.stale = true;
	await open();
	site.stale = false;
	await run('nhl95Hd.start()');
	now = await hd();
	check(now.state === 'ready' && now.have === now.total, 'a page from before a new pack goes on with that one', `${now.state} ${now.problem}`);
	await run('nhl95Hd.remove()');

	// another new visitor says yes at once
	await send('Storage.clearDataForOrigin', { origin: server.url.slice(0, -1), storageTypes: 'all' });
	site.delay = 250;
	await open();
	await menu();
	await press(ENTER);
	await state('loading', 5);
	await shot('7-yes');
	check(true, 'a new visitor starts it from the suggestion');

	// a player whose pack is the one of before the live players
	site.delay = 0;
	site.older = true;
	await open();
	await run('void nhl95Hd.start()');
	const old = await state('ready', 60);
	site.older = false;
	site.refuse = true;
	await open();
	await menu();
	now = await until(async () => { const s = await hd(); return s.problem === 'network' && s; }, 30, 'the refused update');
	check(now.state === 'partial' && now.have === old.total, 'an update that fails loses nothing', `${now.have} of ${now.total}`);
	site.refuse = false;
	site.asked.length = 0;
	site.delay = 11000;
	await open();
	await run('window.mounts = []; { const mount = nhl95Hd.mount; nhl95Hd.mount = (folder, names) => { mounts.push(names); return mount(folder, names); }; } 0');
	await menu();
	await faceOff(page);             // a match at once
	check((await hd()).state === 'loading', 'a match is started with the update still on its way');
	now = await state('ready', 30);
	check(site.asked.length <= 4 && now.have === now.total, 'the next visit brings it by itself',
		`${site.asked.length} parts, ${((now.total - old.total) / 1e6).toFixed(1)} MB`);
	await until(() => run('mounts.some((m) => m.includes("stage5/"))'), 20, 'the match to ask for its files');
	await mounted('the updated files');
	check(await run('mounts.some((m) => m.includes("live/"))'), 'the match waits for it and has the live players');
	await sleep(9000);
	await shot('8-updated');
	check(await stored() === parts + 1, 'and keeps nothing else');
	const late = wrong(lines, /HD graphics/);
	check(late.length === 0, 'without errors or warnings', late.slice(0, 5).join('\n     '));
} catch (err) {
	check(false, 'the test ran to its end', err.stack);
} finally {
	await browser.stop();
	server.stop();
}
finish('HD DOWNLOAD');
