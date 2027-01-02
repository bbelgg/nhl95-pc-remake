// A goalie's mask from photos of it, laid on the mask of the 3D model and flattened: what tools/masks.gd does, with the same numbers
// (tests/maker/game.mjs compares the two). The flat picture is as view/hd/live.gdshader reads it: its middle looks ahead and a little
// up, and the distance from the middle is the angle from there. docs/GOALIE-MASKS.md tells what the points and colors are.

import { image } from './image.js';

export const SIZE = [2.8, 3.35, 3.2];
const MIDDLE = [0, -0.35, 0];
const AHEAD = 0.5;
const AROUND = 2.0;
export const SIDE = 256;
const SEEN = 0.26;                     // a photo does not tell what is seen flatter than this (the cosine)
export const PLACES = { brow: [0, 1.10, 2.88], low: [0, -2.10, 2.73], left: [-2.25, -0.50, 1.90], right: [2.25, -0.50, 1.90], chin: [0, -3.55, 2.3] };
const CAGE = [2.25, 1.60, -0.50];      // half its size and the height of its middle
export const TALL = Math.log(1.22);           // a real mask is so much higher for its width than the model's, more or less

export const POINTS = ['brow', 'low', 'left', 'right', 'top', 'west', 'east', 'chin'];

// --- three numbers and nine ----------------------------------------------------------------------

const dot = (a, b) => { let sum = 0; for (let i = 0; i < a.length; i++) sum += a[i] * b[i]; return sum; };
const unit = (a) => { const n = Math.hypot(...a); return n ? a.map((v) => v / n) : a; };
const times = (m, n) => m.map((row) => [0, 1, 2].map((k) => row[0] * n[0][k] + row[1] * n[1][k] + row[2] * n[2][k]));
const on = (m, v) => [dot(m[0], v), dot(m[1], v), dot(m[2], v)];
const turnX = (a) => [[1, 0, 0], [0, Math.cos(a), -Math.sin(a)], [0, Math.sin(a), Math.cos(a)]];
const turnY = (a) => [[Math.cos(a), 0, Math.sin(a)], [0, 1, 0], [-Math.sin(a), 0, Math.cos(a)]];
const turnZ = (a) => [[Math.cos(a), -Math.sin(a), 0], [Math.sin(a), Math.cos(a), 0], [0, 0, 1]];

// --- how a photo sees the mask -------------------------------------------------------------------

// of: turned to the side, up and down, and askew, where its middle is, the logarithms of its size and of how tall it is for its width
export const sight = (of) => {
	const ways = times(times(turnZ(of[2]), turnX(of[1])), turnY(of[0]));
	const wide = Math.exp(of[5]);
	const high = Math.exp(of[5] + of[6]);
	const rough = (p) => {
		const q = on(ways, [p[0] - MIDDLE[0], p[1] - MIDDLE[1], p[2] - MIDDLE[2]]);
		return [of[3] + q[0] * wide, of[4] - q[1] * high];
	};
	const it = { of, ways, off: [], rough };
	// with the marked places pulled to where they are on the photo
	it.at = (p) => {
		const q = rough(p);
		let [x, y, all] = [0, 0, 0.15];
		for (const [from, by] of it.off) {
			const w = 1 / (0.05 + ((q[0] - from[0]) ** 2 + (q[1] - from[1]) ** 2) / (wide * wide));
			x += by[0] * w;
			y += by[1] * w;
			all += w;
		}
		return [q[0] + x / all, q[1] + y / all];
	};
	return it;
};

const solve = (m) => {
	const n = m.length;
	for (let i = 0; i < n; i++) {
		let top = i;
		for (let r = i + 1; r < n; r++) if (Math.abs(m[r][i]) > Math.abs(m[top][i])) top = r;
		[m[i], m[top]] = [m[top], m[i]];
		for (let r = 0; r < n; r++) {
			if (r === i || Math.abs(m[i][i]) <= 1e-15) continue;
			const k = m[r][i] / m[i][i];
			for (let c = i; c <= n; c++) m[r][c] -= k * m[i][c];
		}
	}
	return m.map((row, i) => (Math.abs(row[i]) > 1e-15 ? row[n] / row[i] : 0));
};

const isPlace = (p) => Array.isArray(p) && p.length === 2 && p.every(Number.isFinite);

// What is still to be marked, in the words of the page's own points: [] when a photo can be used
export const missing = (points) => {
	const has = (name) => isPlace(points?.[name]);
	return [...['brow', 'low', 'top'].filter((name) => !has(name)), ...(has('left') || has('right') ? [] : ['left']), ...(has('west') || has('east') ? [] : ['west'])];
};

// How the photo sees the mask, from the places that are marked on it: least squares, from several first guesses. null: too few
export const find = (points) => {
	if (missing(points).length) return null;
	const names = Object.keys(PLACES).filter((name) => isPlace(points[name]));
	const wrong = (s) => {
		const out = [];
		const scale = Math.exp(-s.of[5]);
		for (const name of names) {
			const q = s.rough(PLACES[name]);
			const by = scale * (name === 'chin' ? 0.6 : 1);
			out.push((q[0] - points[name][0]) * by, (q[1] - points[name][1]) * by);
		}
		const reach = (row) => Math.hypot(row[0] * SIZE[0], row[1] * SIZE[1], row[2] * SIZE[2]);
		const wide = reach(s.ways[0]) * Math.exp(s.of[5]);
		out.push((s.of[4] - reach(s.ways[1]) * Math.exp(s.of[5] + s.of[6]) - points.top[1]) * scale);
		if (isPlace(points.west)) out.push((s.of[3] - wide - points.west[0]) * scale);
		if (isPlace(points.east)) out.push((s.of[3] + wide - points.east[0]) * scale);
		out.push((s.of[6] - TALL) * 2.5, s.of[2] * 0.6, s.of[1] * 0.5);
		return out;
	};
	const { brow, low } = points;
	let found = null;
	let least = Infinity;
	for (const turn of [-0.9, 0, 0.9]) {
		let s = sight([turn, 0, 0, (brow[0] + low[0]) / 2, (brow[1] + low[1]) / 2, Math.log(Math.max(Math.hypot(brow[0] - low[0], brow[1] - low[1]), 4) / 3.2), TALL]);
		let e = wrong(s);
		let damp = 0.01;
		for (let step = 0; step < 120; step++) {
			const slopes = s.of.map((value, k) => {
				const by = k === 3 || k === 4 ? 0.5 : 0.001;
				const f = wrong(sight(s.of.map((v, i) => (i === k ? v + by : v))));
				return e.map((v, i) => (f[i] - v) / by);
			});
			const how = solve(slopes.map((a, i) => [...slopes.map((b, k) => dot(a, b) * (i === k ? 1 + damp : 1) + (i === k ? 1e-9 : 0)), -dot(a, e)]));
			const next = sight(s.of.map((v, i) => v + how[i]));
			const f = wrong(next);
			if (dot(f, f) < dot(e, e)) {
				s = next;
				e = f;
				damp = Math.max(damp * 0.3, 1e-7);
			} else if ((damp *= 8) > 1e8) break;
		}
		if (dot(e, e) < least) {
			least = dot(e, e);
			found = s;
		}
	}
	if (!found || !found.of.every(Number.isFinite)) return null;
	for (const name of names) {
		const q = found.rough(PLACES[name]);
		found.off.push([q, [points[name][0] - q[0], points[name][1] - q[1]]]);
	}
	return found;
};

// How far the worst point is from where the model has it, as a part of the mask's width: over a sixth is a mark in the wrong place
export const offBy = (s) => Math.max(0, ...s.off.map(([, by]) => Math.hypot(...by))) / (Math.exp(s.of[5]) * 2 * SIZE[0]);

// Good places for the points when only the box around the mask is known: [x, y, width, height], of a man who looks ahead
export const pointsIn = ([x, y, width, height]) => {
	const at = (u, v) => [Math.round(x + width * u), Math.round(y + height * v)];
	return { brow: at(0.5, 0.33), low: at(0.5, 0.76), left: at(0.13, 0.54), right: at(0.87, 0.54), top: at(0.5, 0), west: at(0, 0.45), east: at(1, 0.45) };
};

// The lines of the model on a photo, to see whether the points are right: {cage, middle, edge}, each [[x, y]...]
export const linesOn = (s) => {
	const front = (p) => on(s.ways, [0, 1, 2].map((i) => (p[i] - MIDDLE[i]) / SIZE[i] ** 2))[2] > 0;
	const ring = (place) => Array.from({ length: 121 }, (_, k) => place((k / 120) * 2 * Math.PI)).map((p) => (front(p) ? s.at(p) : null));
	return {
		cage: ring((a) => {
			const [x, y] = [Math.cos(a) * CAGE[0], Math.sin(a) * CAGE[1] + CAGE[2]];
			return [x, y, SIZE[2] * Math.sqrt(1 - (x / SIZE[0]) ** 2 - ((y + 0.35) / SIZE[1]) ** 2)];
		}),
		middle: ring((a) => [0, MIDDLE[1] + Math.sin(a) * SIZE[1], Math.cos(a) * SIZE[2]]),
	};
};

// --- the flat picture ----------------------------------------------------------------------------

// The way from the middle of the mask to a place of the picture, each from 0 to 1
export const way = (u, v) => {
	const [x, y] = [(u - 0.5) * 2, (v - 0.5) * 2];
	const long = Math.hypot(x, y);
	const far = long * AROUND;
	const k = Math.sin(far) / Math.max(long, 0.0001);
	const d = [x * k, -y * k, Math.cos(far)];
	return [d[0], d[1] * Math.cos(AHEAD) + d[2] * Math.sin(AHEAD), d[2] * Math.cos(AHEAD) - d[1] * Math.sin(AHEAD)];
};

export const place = (d) => {
	const to = [d[0], d[1] * Math.cos(AHEAD) - d[2] * Math.sin(AHEAD), d[2] * Math.cos(AHEAD) + d[1] * Math.sin(AHEAD)];
	const long = Math.hypot(to[0], to[1]) || 1;
	const far = (0.5 * Math.acos(Math.min(1, Math.max(-1, to[2])))) / AROUND;
	return [0.5 + (to[0] / long) * far, 0.5 - (to[1] / long) * far];
};

const inCage = (p) => p[2] > 1.2 && Math.hypot(p[0] / CAGE[0], (p[1] - CAGE[2]) / CAGE[1]) < 1;

export const inside = (q, polygon) => {
	let is = false;
	for (let i = 0, k = polygon.length - 1; i < polygon.length; k = i++) {
		const [a, b] = [polygon[i], polygon[k]];
		if (a[1] > q[1] !== b[1] > q[1] && q[0] < ((b[0] - a[0]) * (q[1] - a[1])) / (b[1] - a[1]) + a[0]) is = !is;
	}
	return is;
};

// Light counts less than color: a mask shines on one side and is dark on the other
const tone = (r, g, b) => {
	const y = 0.30 * r + 0.59 * g + 0.11 * b;
	return [y * 0.7, r - y, (b - y) * 0.8];
};
export const rgb = (color) => [1, 3, 5].map((i) => parseInt(color.slice(i, i + 2), 16));
export const hex = (c) => '#' + c.map((v) => Math.min(255, Math.max(0, Math.round(v))).toString(16).padStart(2, '0')).join('');

// A picture made smaller as Godot does it (Lanczos, three waves): the dots of print and the noise go
const soften = (img, blur) => {
	const wave = (x) => (Math.abs(x) < 1e-6 ? 1 : Math.abs(x) >= 3 ? 0 : (3 * Math.sin(Math.PI * x) * Math.sin((Math.PI * x) / 3)) / (Math.PI * Math.PI * x * x));
	const along = (from, width, height, to) => {          // one direction, and the picture turned over its corner
		const out = new Float32Array(to * height * 3);
		const step = width / to;
		const wide = Math.max(step, 1);
		const half = Math.trunc(3 * wide);
		for (let x = 0; x < to; x++) {
			const middle = (x + 0.5) * step;
			const first = Math.max(0, Math.trunc(middle) - half + 1);
			const last = Math.min(width - 1, Math.trunc(middle) + half);
			const weights = [];
			for (let k = first; k <= last; k++) weights.push(wave((k + 0.5 - middle) / wide));
			const sum = weights.reduce((a, b) => a + b, 0);
			for (let y = 0; y < height; y++) {
				for (let c = 0; c < 3; c++) {
					let value = 0;
					for (let k = 0; k < weights.length; k++) value += from[(y * width + first + k) * 3 + c] * weights[k];
					out[(x * height + y) * 3 + c] = value / sum;
				}
			}
		}
		return out;
	};
	const [w, h] = [Math.max(1, Math.trunc(img.width / blur)), Math.max(1, Math.trunc(img.height / blur))];
	let data = new Float32Array(img.width * img.height * 3);
	for (let i = 0, k = 0; i < img.data.length; i += 4) { data[k++] = img.data[i]; data[k++] = img.data[i + 1]; data[k++] = img.data[i + 2]; }
	if (w !== img.width || h !== img.height) data = along(along(data, img.width, img.height, w), img.height, w, h);
	for (let i = 0; i < data.length; i++) data[i] = Math.min(255, Math.max(0, data[i]));
	return { width: w, height: h, data };
};

const smooth = (img, x, y) => {
	x = Math.min(img.width - 1.01, Math.max(0, x - 0.5));
	y = Math.min(img.height - 1.01, Math.max(0, y - 0.5));
	const [i, j] = [Math.trunc(x), Math.trunc(y)];
	const [s, t] = [x - i, y - j];
	const [right, down] = [Math.min(i + 1, img.width - 1), Math.min(j + 1, img.height - 1)];
	const at = (px, py, c) => img.data[(py * img.width + px) * 3 + c];
	return [0, 1, 2].map((c) => (at(i, j, c) * (1 - s) + at(right, j, c) * s) * (1 - t) + (at(i, down, c) * (1 - s) + at(right, down, c) * s) * t);
};

const softOf = new WeakMap();          // a picture made soft once for each blur
// A photo ready to be used: {img, points, outline, skip, blur}; null without enough points
const ready = ({ img, points, outline, skip, blur = 2 }) => {
	const s = find(points);
	if (!s) return null;
	if (!softOf.has(img)) softOf.set(img, new Map());
	const known = softOf.get(img);
	blur = Math.max(1, Number(blur) || 1);
	if (!known.has(blur)) known.set(blur, soften(img, blur));
	const soft = known.get(blur);
	return { s, soft, width: img.width, height: img.height, outline: outline?.length > 2 ? outline : null, skip: (skip ?? []).filter((hole) => hole.length > 2) };
};

// The color that the photos show in this direction, from the one that sees it straightest. null: none does
const shown = (d, photos) => {
	const p = [0, 1, 2].map((i) => MIDDLE[i] + d[i] * SIZE[i]);
	if (inCage(p)) return null;
	const normal = unit([0, 1, 2].map((i) => d[i] / SIZE[i]));
	let best = SEEN;
	let out = null;
	for (const one of photos) {
		const flat = dot(one.s.ways[2], normal);
		if (flat <= best) continue;
		const q = one.s.at(p);
		if (q[0] < 1 || q[1] < 1 || q[0] >= one.width - 1 || q[1] >= one.height - 1) continue;
		if (one.skip.some((hole) => inside(q, hole)) || (one.outline && !inside(q, one.outline))) continue;
		best = flat;
		out = smooth(one.soft, (q[0] * one.soft.width) / one.width, (q[1] * one.soft.height) / one.height);
	}
	return out;
};

// recipe: {shell, colors: {'#paint': ['#as the photo has it', ...]}, photos: [{img, points, outline, skip, blur}]}.
// fine: how many places each way in a pixel; 1 is enough while a point is being moved.
// {image} or {wrong: 'points' (with photo: which one) or 'colors'}
export const make = (recipe, fine = 3) => {
	const paints = Object.entries(recipe.colors ?? {}).flatMap(([paint, seen]) => seen.map((c) => [tone(...rgb(c)), rgb(paint)]));
	if (!paints.length) return { wrong: 'colors' };
	const photos = recipe.photos.map(ready);
	if (!photos.length || photos.includes(null)) return { wrong: 'points', photo: photos.indexOf(null) };
	const shell = rgb(recipe.shell);
	const out = image(SIDE, SIDE);
	for (let y = 0, i = 0; y < SIDE; y++) {
		for (let x = 0; x < SIDE; x++, i += 4) {
			let [r, g, b, n] = [0, 0, 0, 0];
			for (let k = 0; k < fine * fine; k++) {
				const c = shown(way((x + ((k % fine) + 0.5) / fine) / SIDE, (y + (Math.floor(k / fine) + 0.5) / fine) / SIDE), photos);
				if (!c) continue;
				const t = tone(...c);
				let best = Infinity;
				let paint = null;
				for (const one of paints) {
					const far = (t[0] - one[0][0]) ** 2 + (t[1] - one[0][1]) ** 2 + (t[2] - one[0][2]) ** 2;
					if (far < best) { best = far; paint = one[1]; }
				}
				r += paint[0]; g += paint[1]; b += paint[2]; n++;
			}
			if (n) { out.data[i] = Math.round(r / n); out.data[i + 1] = Math.round(g / n); out.data[i + 2] = Math.round(b / n); out.data[i + 3] = Math.round((n / fine / fine) * 255); }
			else { out.data[i] = shell[0]; out.data[i + 1] = shell[1]; out.data[i + 2] = shell[2]; }
		}
	}
	return { image: out };
};

// The few colors of the mask, guessed from the photos: {colors, shell}. Light and shadow of one color go together
export const guessColors = (recipe) => {
	const photos = recipe.photos.map(ready).filter(Boolean);
	const samples = [];
	for (let y = 0; y < 64; y++) for (let x = 0; x < 64; x++) { const c = shown(way((x + 0.5) / 64, (y + 0.5) / 64), photos); if (c) samples.push({ c, t: tone(...c) }); }
	if (!samples.length) return null;
	const far = (a, b) => (a[0] - b[0]) ** 2 + (a[1] - b[1]) ** 2 + (a[2] - b[2]) ** 2;
	// the first one in the middle of all, then always the one farthest from those that are there
	const heart = [0, 1, 2].map((i) => samples.reduce((sum, s) => sum + s.t[i], 0) / samples.length);
	const middles = [samples.reduce((a, b) => (far(a.t, heart) <= far(b.t, heart) ? a : b)).t];
	while (middles.length < 7) {
		const order = samples.map((s) => [Math.min(...middles.map((m) => far(s.t, m))), s]).sort((a, b) => b[0] - a[0]);
		const [away, one] = order[Math.floor(samples.length * 0.015)];     // not a single spot of print
		if (away < 24 ** 2) break;
		middles.push(one.t);
	}
	let groups = [];
	for (let round = 0; round < 12; round++) {
		groups = middles.map(() => []);
		for (const s of samples) groups[middles.reduce((best, m, i) => (far(s.t, m) < far(s.t, middles[best]) ? i : best), 0)].push(s);
		groups.forEach((g, i) => { if (g.length) middles[i] = [0, 1, 2].map((k) => g.reduce((sum, s) => sum + s.t[k], 0) / g.length); });
	}
	groups = groups.filter((g) => g.length >= samples.length * 0.015).map((g) => {
		const mean = (list) => [0, 1, 2].map((k) => list.reduce((sum, s) => sum + s.c[k], 0) / list.length);
		const strength = (s) => Math.max(...s.c) - Math.min(...s.c);
		const strong = [...g].sort((a, b) => strength(b) - strength(a)).slice(0, Math.ceil(g.length / 5));
		return { n: g.length, c: mean(g), strong: mean(strong) };     // edges and shine make a color pale
	});
	groups.sort((a, b) => b.n - a.n);
	// the same hue, lighter or darker, is one color
	const hue = ([r, g, b]) => { const most = Math.max(r, g, b); const low = Math.min(r, g, b); return most - low < 0.22 * most + 8 ? null : (Math.atan2(Math.sqrt(3) * (g - b), 2 * r - g - b) + 2 * Math.PI) % (2 * Math.PI); };
	const light = (c) => 0.30 * c[0] + 0.59 * c[1] + 0.11 * c[2];
	const strengthOf = (c) => Math.max(...c) - Math.min(...c);
	const families = [];
	for (const g of groups) {
		const mine = hue(g.c);
		const like = families.find((f) => (mine === null ? f.hue === null && light(f.c) > 105 === light(g.c) > 105 : f.hue !== null && Math.min(Math.abs(f.hue - mine), 2 * Math.PI - Math.abs(f.hue - mine)) < 0.35));
		if (like) { like.seen.push(g.c); like.n += g.n; if (mine !== null && strengthOf(g.strong) > strengthOf(like.c)) like.c = g.strong; }
		else families.push({ hue: mine, c: mine === null ? g.c : g.strong, n: g.n, seen: [g.c] });
	}
	families.sort((a, b) => b.n - a.n);
	// white is not as gray as on the photo, and black not as pale
	const clean = (f) => (f.hue === null ? (light(f.c) > 105 ? [245, 247, 250] : [23, 24, 29]) : (() => { const k = Math.min(1.2, 235 / Math.max(...f.c)); const gray = Math.min(...f.c) * 0.5; return f.c.map((v) => (v - gray) * Math.max(1, k)); })());
	const colors = {};
	for (const f of families.slice(0, 6)) {
		const paint = hex(clean(f));
		(colors[paint] ??= []).push(...f.seen.map(hex));
	}
	return { colors, shell: Object.keys(colors)[0] };
};

// --- how it looks --------------------------------------------------------------------------------

export const VIEWS = { front: [0, 0.2], above: [0, 0.9], left: [-0.9, 0.6], right: [0.9, 0.6], behind: [Math.PI, 0.5] };

// The mask from one side, 2r pixels wide. flat: the picture, null for a plain one; shell and cage: '#rrggbb'
export const look = (flat, shell, cage, view, r) => {
	const ways = times(turnX(VIEWS[view][1]), turnY(VIEWS[view][0]));
	const back = [0, 1, 2].map((i) => [ways[0][i], ways[1][i], ways[2][i]]);
	const [body, bars] = [rgb(shell), rgb(cage)];
	const sunny = unit([-0.35, 0.6, 0.72]).map((v) => v * Math.hypot(-0.35, 0.6, 0.72));
	const d = on(back, [0, 0, -1]).map((v, i) => v / SIZE[i]);
	const dd = dot(d, d);
	const out = image(2 * r, 2 * r);
	for (let y = 0, i = 0; y < 2 * r; y++) {
		for (let x = 0; x < 2 * r; x++, i += 4) {
			const sum = [0, 0, 0];
			let n = 0;
			for (let k = 0; k < 4; k++) {
				const o = on(back, [((x + 0.25 + 0.5 * (k & 1) - r) * 3.5) / r, ((r - y - 0.25 - 0.5 * (k >> 1)) * 3.5) / r, 20]).map((v, c) => v / SIZE[c]);
				const b = dot(o, d) / dd;
				const root = b * b - (dot(o, o) - 1) / dd;
				if (root < 0) continue;
				const at = o.map((v, c) => v + d[c] * (-b - Math.sqrt(root)));
				const p = at.map((v, c) => MIDDLE[c] + v * SIZE[c]);
				const light = 0.55 + 0.45 * Math.max(0, dot(on(ways, unit(at.map((v, c) => v / SIZE[c]))), sunny));
				let c = body;
				if (inCage(p)) {
					const part = (v) => Math.abs((((v + 0.5) % 1) + 1) % 1 - 0.5);
					c = Math.min(part(p[0] * 1.15) / 1.15, part((p[1] + 0.1) * 1.05) / 1.05) < 0.12 ? bars : [25, 23, 31];
				} else if (flat) {
					const [u, v] = place(unit(at)).map((w) => Math.min(SIDE - 1, Math.max(0, Math.trunc(w * SIDE))));
					const k4 = (v * SIDE + u) * 4;
					const a = flat.data[k4 + 3] / 255;
					c = [0, 1, 2].map((j) => body[j] * (1 - a) + flat.data[k4 + j] * a);
				}
				for (let j = 0; j < 3; j++) sum[j] += c[j] * light;
				n++;
			}
			if (n) { for (let j = 0; j < 3; j++) out.data[i + j] = sum[j] / n; out.data[i + 3] = (n / 4) * 255; }
		}
	}
	return out;
};

// --- the list of the pack ------------------------------------------------------------------------

const KEPT = ['season', 'from', 'license'];
// His row in masks.json
export const rowFor = (recipe, file) => ({ ...(file ? { file } : {}), shape: recipe.shape === 'helmet' ? 'helmet' : 'mask', ...(recipe.shell ? { shell: recipe.shell } : {}), ...(recipe.cage ? { cage: recipe.cage } : {}),
	...Object.fromEntries(KEPT.filter((name) => recipe[name]).map((name) => [name, recipe[name]])) });

const isColor = (c) => typeof c === 'string' && /^#[0-9a-f]{6}$/i.test(c);
const places = (list) => (Array.isArray(list) ? list.filter(isPlace) : []);
// What recipe.json of tools/masks.sh says of one goalie, as the page works with it; what is not of this shape is left out
export const readRecipe = (row) => {
	if (!row || typeof row !== 'object') return null;
	const out = { shape: row.shape === 'helmet' ? 'helmet' : 'mask', ...(isColor(row.shell) ? { shell: row.shell.toLowerCase() } : {}), ...(isColor(row.cage) ? { cage: row.cage.toLowerCase() } : {}), colors: {}, photos: [] };
	for (const name of KEPT) if (typeof row[name] === 'string') out[name] = row[name].slice(0, 200);
	for (const [paint, seen] of Object.entries(row.colors ?? {})) if (isColor(paint) && Array.isArray(seen)) out.colors[paint.toLowerCase()] = seen.filter(isColor).map((c) => c.toLowerCase());
	for (const p of Array.isArray(row.photos) ? row.photos : []) {
		if (!p || typeof p !== 'object') continue;
		const outline = places(p.outline);
		out.photos.push({ ...(typeof p.source === 'string' ? { source: p.source } : {}), ...(typeof p.file === 'string' ? { file: p.file } : {}), ...(typeof p.page === 'string' ? { page: p.page } : {}), blur: Number(p.blur) > 0 ? Number(p.blur) : 2,
			points: Object.fromEntries(POINTS.filter((name) => isPlace(p.points?.[name])).map((name) => [name, p.points[name]])),
			...(outline.length > 2 ? { outline } : {}), skip: (Array.isArray(p.skip) ? p.skip : []).map(places).filter((hole) => hole.length > 2) });
	}
	return out;
};
