// What the browser tests share: a server of build/web with the site's own rules, a headless Chrome
// with a fresh profile, and its DevTools. Every port is a free one, so that several tests can run side
// by side. Needs Node 22 or newer; CHROME names another browser.
import { spawn } from 'node:child_process';
import { createServer } from 'node:http';
import { connect, createServer as listener } from 'node:net';
import { createReadStream, existsSync, mkdirSync, readFileSync, rmSync, statSync, writeFileSync } from 'node:fs';
import { join, resolve, extname } from 'node:path';

export const root = resolve(import.meta.dirname, '../..');
// A setting of private/site.env (tools/web/site.env.example); the variable of that name comes first.
export const setting = (name) => {
	const file = process.env.NHL95_SITE_ENV ?? join(root, 'private/site.env');
	const line = existsSync(file) ? readFileSync(file, 'utf8').split(/\r?\n/).find((l) => l.startsWith(name + '=')) : undefined;
	return process.env[name] ?? line?.slice(name.length + 1).replace(/^~\//, process.env.HOME + '/');
};
export const lobbyExe = setting('LOBBY') ?? 'recomp-net-server';
const chrome = process.env.CHROME ?? '/Applications/Google Chrome.app/Contents/MacOS/Google Chrome';

export const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
export const until = async (test, seconds, what) => {
	const end = Date.now() + seconds * 1000;
	while (Date.now() < end) {
		const got = await test();
		if (got) return got;
		await sleep(100);
	}
	throw new Error('timed out: ' + what);
};
export const freePort = () => new Promise((done) => {
	const l = listener().listen(0, '127.0.0.1', () => { const { port } = l.address(); l.close(() => done(port)); });
});

let failures = 0;
export const check = (ok, what, detail = '') => {
	console.log(ok ? 'ok  ' : 'FAIL', what, detail ?? '');
	if (!ok) failures++;
};
// the last line of a test, and its exit status
export const finish = (name) => {
	console.log(failures ? `${name} FAIL (${failures})` : `${name} PASS`);
	process.exit(failures ? 1 : 0);
};
// lines of a page's console that should not be there
export const wrong = (lines, more = /$^/) => lines.filter((l) => (/ERROR|EXCEPTION|WARNING|Refused/.test(l) || more.test(l)) && !/SSL|certificate/i.test(l));

const types = { '.html': 'text/html', '.js': 'text/javascript', '.wasm': 'application/wasm', '.png': 'image/png', '.json': 'application/json' };
export const csp = readFileSync(join(root, 'tools/web/nhl95-web.nginx'), 'utf8').match(/Content-Security-Policy "([^"]+)"/)[1];

const late = (from, to, delay) => {     // in order, like TCP: timers of the same moment may swap
	const queue = [];
	let last = 0;
	from.on('data', (data) => {
		last = Math.max(last, Date.now() + delay());
		queue.push(data);
		setTimeout(() => { const next = queue.shift(); if (to.writable) to.write(next); }, last - Date.now());
	});
	from.on('close', () => setTimeout(() => to.destroy(), 100));
	from.on('error', () => to.destroy());
};

// web: the folder; rules: the Content-Security-Policy.
// answer(path, request, reply): a test's own answer; true when it gave one. `path` is the file asked for.
// lobby: the port of a lobby server, for /ws and /relay as on the site, 40 to 60 ms away each way.
// cut(ms) on what it returns: the match of the player who connected last is cut off for so long.
export const serve = async ({ web = join(root, 'build/web'), rules = csp, answer = () => false, lobby = 0 } = {}) => {
	if (!existsSync(join(web, 'index.html'))) throw new Error(`no build in ${web}: run tools/build-web.sh`);
	const headers = (path, size) => ({ 'Content-Type': types[extname(path)] ?? 'application/octet-stream', ...(size === undefined ? {} : { 'Content-Length': size }),
		'Cache-Control': 'no-store', 'X-Content-Type-Options': 'nosniff', 'Content-Security-Policy': rules });
	const server = createServer(async (request, reply) => {
		const path = decodeURIComponent(request.url.split('?')[0]).replace(/\/$/, '/index.html');
		if (await answer(path, request, reply, headers)) return;
		const file = join(web, path);
		if (!file.startsWith(web + '/') || !existsSync(file)) { reply.writeHead(404).end(); return; }     // as nginx does
		reply.writeHead(200, headers(path, statSync(file).size));
		createReadStream(file).pipe(reply);
	});
	const relays = [];
	let cut = { url: '', until: 0 };
	if (lobby) {
		server.on('upgrade', (request, socket, head) => {
			if (request.url === cut.url && Date.now() < cut.until) { cut.refused++; socket.destroy(); return; }
			if (request.url.startsWith('/relay')) relays.push({ url: request.url, socket });
			const up = connect(lobby, '127.0.0.1', () => {
				up.setNoDelay(true);
				socket.setNoDelay(true);
				const lines = [`GET ${request.url} HTTP/1.1`];
				for (let i = 0; i < request.rawHeaders.length; i += 2) lines.push(`${request.rawHeaders[i]}: ${request.rawHeaders[i + 1]}`);
				up.write(lines.join('\r\n') + '\r\n\r\n');
				up.write(head);
				const delay = () => 40 + Math.random() * 20;
				late(socket, up, delay);
				late(up, socket, delay);
			});
			up.on('error', () => socket.destroy());
		});
	}
	await new Promise((r) => server.listen(0, '127.0.0.1', r));
	const { port } = server.address();
	return { port, url: `http://localhost:${port}/`, stop: () => { server.close(); server.closeAllConnections(); },
		relays, cut: (ms) => {
			const { url, socket } = relays.at(-1);
			cut = { url, until: Date.now() + ms, refused: 0 };
			socket.destroy();
			return cut;
		} };
};

const KEYS = { ' ': 'Space', Shift: 'ShiftLeft' };
export const keyCode = (key) => KEYS[key] ?? (key.length === 1 ? 'Key' + key.toUpperCase() : key);

// A DevTools connection. `lines` is the page's console; a call on a closed connection fails.
const attach = async (url, out) => {
	const socket = new WebSocket(url);
	await new Promise((r, no) => { socket.onopen = r; socket.onerror = () => no(new Error('no DevTools at ' + url)); });
	let id = 0;
	let closed = '';
	const waiting = new Map();
	const page = { lines: [], dialog: () => true };     // dialog(type): yes or no to the browser's own question, as before a match is left
	socket.onmessage = ({ data }) => {
		const m = JSON.parse(data);
		if (m.id) { waiting.get(m.id)(m); waiting.delete(m.id); return; }
		if (m.method === 'Runtime.consoleAPICalled') page.lines.push(m.params.args.map((a) => a.value ?? a.description).join(' '));
		if (m.method === 'Runtime.exceptionThrown') page.lines.push('EXCEPTION ' + (m.params.exceptionDetails.exception?.description ?? m.params.exceptionDetails.text));
		if (m.method === 'Page.javascriptDialogOpening') page.send('Page.handleJavaScriptDialog', { accept: page.dialog(m.params.type) }).catch(() => {});
	};
	socket.onclose = (e) => {
		closed = `the connection to ${url.split('/').slice(-2)[0]} closed (${e.code} ${e.reason})`;
		if (!page.leaving) console.log(closed);
		for (const answer of waiting.values()) answer({ error: closed });
	};
	page.send = (method, params = {}) => new Promise((r, no) => {
		if (closed) return no(new Error(closed));
		waiting.set(++id, (m) => (m.error === closed && closed ? no(new Error(closed)) : r(m)));
		socket.send(JSON.stringify({ id, method, params }));
	});
	// the value of an expression; one that throws throws here
	page.run = async (expression) => {
		const { result, error } = await page.send('Runtime.evaluate', { expression, awaitPromise: true, returnByValue: true });
		if (!result || result.exceptionDetails) throw new Error(result?.exceptionDetails.exception?.description ?? JSON.stringify(result?.exceptionDetails ?? error));
		return result.result.value;
	};
	// the same, undefined when it throws: for a page that may not have come so far
	page.peek = (expression) => page.run(expression).catch((err) => { if (closed) throw err; });
	page.key = async (key, code, { hold = 120, after = 0, text } = {}) => {
		const k = { key, code: keyCode(key), windowsVirtualKeyCode: code };
		await page.send('Input.dispatchKeyEvent', { type: 'keyDown', ...k, ...(text ? { text } : {}) });
		await sleep(hold);
		await page.send('Input.dispatchKeyEvent', { type: 'keyUp', ...k });
		if (after) await sleep(after);
	};
	page.shot = async (name) => writeFileSync(join(out, name + '.png'), Buffer.from((await page.send('Page.captureScreenshot')).result.data, 'base64'));
	await page.send('Runtime.enable');
	await page.send('Page.enable');
	return page;
};

// Space on the menu's first page starts a match. The first one of a visitor is preceded by the page
// "How to play", which goes on with Enter.
export const faceOff = async (page, first = true) => {
	await page.key(' ', 32, { text: ' ' });
	if (!first) return;
	await sleep(1200);
	await page.key('Enter', 13, { text: '\r' });
};

// Keys pressed at random while going() says so
const PLAY = [['ArrowUp', 38], ['ArrowRight', 39], ['ArrowDown', 40], ['ArrowLeft', 37], ['z', 90], ['x', 88], ['c', 67]];
export const play = async (page, going, keys = PLAY) => {
	while (going()) {
		const [key, code] = keys[Math.floor(Math.random() * keys.length)];
		await page.key(key, code, { hold: 80 + Math.random() * 400 });
	}
};

// Chrome with a profile of its own under `out`; flags: more of its switches.
export const browse = async (out, flags = []) => {
	const profile = join(out, 'profile');
	rmSync(profile, { recursive: true, force: true });
	mkdirSync(profile, { recursive: true });
	// The energy saver would hold every page at 30 fps on a low battery.
	writeFileSync(join(profile, 'Local State'), '{"performance_tuning":{"battery_saver_mode":{"state":0}}}');
	const program = spawn(chrome, ['--headless=new', `--user-data-dir=${profile}`, '--no-first-run', '--no-default-browser-check',
		'--autoplay-policy=no-user-gesture-required', '--mute-audio', '--remote-debugging-port=0', ...flags, 'about:blank'], { stdio: 'ignore' });
	let stopping = false;
	program.on('exit', (code, signal) => { if (!stopping) console.log('Chrome ended:', code, signal); });
	const pages = new Set();
	const browser = {
		profile,
		pages,
		async stop() {
			stopping = true;
			for (const page of [...pages, browser.all]) if (page) page.leaving = true;
			const ended = new Promise((r) => program.on('exit', r));
			program.kill();
			await Promise.race([ended, sleep(5000)]);
			await sleep(300);
			rmSync(profile, { recursive: true, force: true, maxRetries: 5, retryDelay: 300 });
		},
	};
	process.on('exit', () => program.kill());
	try {
		// Chrome writes the port it took here
		const port = await until(() => existsSync(join(profile, 'DevToolsActivePort')) && Number(readFileSync(join(profile, 'DevToolsActivePort'), 'utf8').split('\n')[0]), 20, 'Chrome');
		const devtools = `127.0.0.1:${port}`;
		browser.all = await until(async () => {
			try { return await attach((await (await fetch(`http://${devtools}/json/version`)).json()).webSocketDebuggerUrl, out); } catch { return null; }
		}, 20, 'DevTools');
		// a tab in the browser of the visitor whose page.context is given; size: a window of its own
		browser.open = async ({ url = 'about:blank', context, size = {}, before }) => {
			const { result, error } = await browser.all.send('Target.createTarget', { url: 'about:blank', browserContextId: context, ...size });
			if (error) throw new Error('no tab: ' + JSON.stringify(error));
			const { targetId } = result;
			const page = await attach(`ws://${devtools}/devtools/page/${targetId}`, out);
			pages.add(page);
			page.go = (to) => page.send('Page.navigate', { url: to });
			page.close = () => {
				page.leaving = true;
				pages.delete(page);
				return browser.all.send('Target.closeTarget', { targetId });
			};
			if (before) await page.send('Page.addScriptToEvaluateOnNewDocument', { source: before });
			if (url !== 'about:blank') await page.go(url);
			return page;
		};
		// a tab that a page has opened by itself, by a part of its address
		browser.opened = async (part, seconds = 10) => {
			const { targetId } = await until(async () => (await browser.all.send('Target.getTargets')).result.targetInfos.find((t) => t.type === 'page' && t.url.includes(part)), seconds, 'a tab with ' + part);
			const page = await attach(`ws://${devtools}/devtools/page/${targetId}`, out);
			pages.add(page);
			page.go = (to) => page.send('Page.navigate', { url: to });
			return page;
		};
		// the page of another visitor: nothing is shared with the others
		browser.visitor = async ({ width = 1280, height = 760, ...options } = {}) => {
			const { browserContextId } = (await browser.all.send('Target.createBrowserContext')).result;
			const page = await browser.open({ ...options, context: browserContextId, size: { width, height, newWindow: true } });
			page.context = browserContextId;
			page.leave = () => {
				page.leaving = true;
				pages.delete(page);
				return browser.all.send('Target.disposeBrowserContext', { browserContextId });
			};
			return page;
		};
	} catch (err) {
		await browser.stop();
		throw err;
	}
	return browser;
};
