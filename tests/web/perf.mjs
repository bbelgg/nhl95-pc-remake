// How smoothly a match runs in the browser: a real headless Chrome with a fresh profile.
//   node tests/web/perf.mjs [--web folder] [--size 2560x1440] [--dpr 1] [--throttle 1] [--seconds 40] [--classic] [--query word] [--without uniform] [--free] [--out folder]
// Needs tools/build-web.sh and Node 22 or newer. Prints one JSON line: the milliseconds of the main thread
// and of the graphics card for a picture (--without leaves out what a shader with that uniform draws, to see its cost), the pictures that came late, memory, and how long a match takes to start.
// --free: as many pictures as the machine can make, which tells the headroom. Several at once need folders of their own (--out).
import { execFileSync } from 'node:child_process';
import { join, resolve } from 'node:path';
import { browse, faceOff, root, serve, sleep } from './lib.mjs';

const args = process.argv.slice(2);
const opt = (name, usual) => args.includes('--' + name) ? args[args.indexOf('--' + name) + 1] : usual;
const web = resolve(opt('web', join(root, 'build/web')));
const out = resolve(opt('out', join(root, 'tmp/web/perf')));
const [width, height] = opt('size', '2560x1440').split('x').map(Number);
const dpr = Number(opt('dpr', 1)), throttle = Number(opt('throttle', 1)), seconds = Number(opt('seconds', 40));
const classic = args.includes('--classic');
const server = await serve({ web });
const browser = await browse(out, [...(args.includes('--free') ? ['--disable-frame-rate-limit', '--disable-gpu-vsync'] : []),
	`--window-size=${width},${height}`, `--force-device-scale-factor=${dpr}`]);
const { profile } = browser;
// (a browser that cannot keep the pictures of the HD graphics)
const noHd = classic ? 'delete window.DecompressionStream;' : '';
// (looks more often than the other tests: it measures)
const until = async (test, most, what) => {
	for (const end = Date.now() + most * 1000; Date.now() < end; await sleep(50)) {
		const got = await test();
		if (got) return got;
	}
	throw new Error('timed out: ' + what);
};
// Runs in the page before its own scripts.
const meter = `(() => {
	const m = window.meter = { on: false, cpu: [], gaps: [], gpu: [], last: 0, gl: null, draws: 0, drawn: [], uploads: 0, sent: [] };
	const get = HTMLCanvasElement.prototype.getContext;
	HTMLCanvasElement.prototype.getContext = function (kind, ...more) {
		const gl = get.call(this, kind, ...more);
		if (kind === 'webgl2' && gl && this.isConnected && !m.gl) {   // not the one the page tests the browser with
			m.gl = gl;
			m.ext = gl.getExtension('EXT_disjoint_timer_query_webgl2');
			m.off = new Set();
			const without = '${opt('without', '')}', source = gl.shaderSource, attach = gl.attachShader, use = gl.useProgram, marked = new Set();
			gl.shaderSource = function (shader, text) { if (without && text.includes('m_' + without + ';') || without && text.includes('m_' + without + '[')) marked.add(shader); return source.call(this, shader, text); };
			gl.attachShader = function (program, shader) { if (marked.has(shader)) m.off.add(program); return attach.call(this, program, shader); };
			gl.useProgram = function (program) { m.used = program; return use.call(this, program); };
			for (const name of ['drawArrays', 'drawElements', 'drawArraysInstanced', 'drawElementsInstanced']) {
				const draw = gl[name];
				gl[name] = function (...a) { m.draws++; if (m.off.has(m.used)) return; return draw.apply(this, a); };
			}
		}
		return gl;
	};
	const ask = window.requestAnimationFrame.bind(window), pending = [];
	window.requestAnimationFrame = (work) => ask((t) => {
		const began = performance.now();
		let q = null;
		if (m.on && m.ext && pending.length < 8) { q = m.gl.createQuery(); m.gl.beginQuery(m.ext.TIME_ELAPSED_EXT, q); }
		m.draws = 0;
		work(t);
		if (q) { m.gl.endQuery(m.ext.TIME_ELAPSED_EXT); pending.push(q); }
		if (m.on) {
			m.cpu.push(performance.now() - began);
			if (m.last) m.gaps.push(began - m.last);
			m.drawn.push(m.draws);
		}
		m.last = began;
		while (pending.length && m.gl.getQueryParameter(pending[0], m.gl.QUERY_RESULT_AVAILABLE)) {
			const done = pending.shift();
			if (!m.gl.getParameter(m.ext.GPU_DISJOINT_EXT)) m.gpu.push(m.gl.getQueryParameter(done, m.gl.QUERY_RESULT) / 1e6);
			m.gl.deleteQuery(done);
		}
	});
})()`;
const spread = (all) => {
	const s = [...all].sort((a, b) => a - b), at = (p) => +(s[Math.min(s.length - 1, Math.floor(s.length * p))] ?? 0).toFixed(2);
	return { mean: +(all.reduce((a, b) => a + b, 0) / (all.length || 1)).toFixed(2), p50: at(.5), p95: at(.95), p99: at(.99), max: at(1) };
};
try {
	const page = await browser.visitor({ width, height, before: meter + noHd });
	const { lines, send, run } = page;
	const press = (key, code, wv, text) => page.key(key, wv, { text });
	const memory = () => {
		const got = {};
		for (const line of execFileSync('ps', ['-axo', 'pid=,command='], { encoding: 'utf8' }).split('\n')) {
			const kind = line.includes(profile) && line.match(/--type=(gpu-process|renderer)/)?.[1];
			if (!kind) continue;
			const found = execFileSync('footprint', [line.trim().split(' ')[0]], { encoding: 'utf8' }).match(/Footprint:\s*([\d.]+) (KB|MB|GB)/);
			if (found) got[kind] = Math.max(got[kind] ?? 0, Math.round(found[1] * { KB: .001, MB: 1, GB: 1024 }[found[2]]));
		}
		return got;
	};
	const open = async () => {
		lines.length = 0;
		await send('Page.navigate', { url: `${server.url}?perf${opt('query', '') ? '&' + opt('query') : ''}` });
		await until(() => run('typeof nhl95Hd === "object" && nhl95Hd.state !== "checking"').catch(() => false), 15, 'hd.js');
	};
	await open();
	if (!classic) {
		await until(() => run('nhl95Hd.here("core") && nhl95Hd.here("nhl9495")'), 90, 'the HD graphics');
		await open();
	}
	await until(() => lines.some((l) => l.includes('PERF')), 60, 'the game');
	await sleep(3000);
	const pressed = Date.now();
	await faceOff(page);
	// The match draws its first pictures: many draws a picture, several in a row without a stop.
	await run('meter.on = true; meter.cpu.length = 0; meter.drawn.length = 0; 0');
	const start = await until(() => run('meter.cpu.length > 40 && meter.cpu.slice(-12).every((x) => x < 60) && Math.max(...meter.cpu) > 80 ? 1 : 0'), 60, 'the match').then(() => Date.now() - pressed, () => null);
	await sleep(12000);        // the skate out
	if (throttle > 1) await send('Emulation.setCPUThrottlingRate', { rate: throttle });
	await sleep(500);
	await run('for (const k of ["cpu", "gaps", "gpu", "drawn"]) meter[k].length = 0; 0');
	const shots = [];
	for (let n = 0; n < 4; n++) {
		await sleep(seconds * 250);
		shots.push(await run('meter.on = false; JSON.stringify(meter.gaps.length)'));
		await page.shot(`shot-${n}`);
		await run('meter.last = 0; meter.on = true; 0');
	}
	const m = JSON.parse(await run('JSON.stringify({ cpu: meter.cpu, gaps: meter.gaps, gpu: meter.gpu, drawn: meter.drawn, w: meter.gl.drawingBufferWidth, h: meter.gl.drawingBufferHeight })'));
	console.log(JSON.stringify({ canvas: `${m.w}x${m.h}`, throttle, start_ms: start, pictures: m.cpu.length, fps: +(1000 / spread(m.gaps).mean).toFixed(1),
		late_percent: +(100 * m.gaps.filter((g) => g > 25).length / m.gaps.length).toFixed(2), cpu: spread(m.cpu), gpu: spread(m.gpu), draws: spread(m.drawn).p50, without: opt('without', '') ? await run('meter.off.size') : undefined, memory: memory(), errors: lines.filter((l) => /ERROR|WARNING/.test(l)).slice(0, 5) }));
	const each = [];           // pictures in every second, to see whether a slow run is slow all the time
	let spent = 0, count = 0;
	for (const gap of m.gaps) {
		count++;
		spent += gap;
		if (spent >= 1000) { each.push(Math.round(count * 1000 / spent)); spent = 0; count = 0; }
	}
	console.log('each second: ' + each.join(' '));
	console.log(lines.filter((l) => l.includes('PERF')).slice(-3).join('\n'));
} catch (err) {
	console.log('PERF RUN FAILED', err.stack);
	process.exitCode = 1;
} finally {
	await browser.stop();
	server.stop();
}
