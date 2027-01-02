// A real logo made ready for the game: a plain background taken off (as tools/cut-logo.gd), and the small pictures for the
// classic graphics (as view/ClassicLogos.gd). Nothing is drawn: a pixel of the logo stays as it is.

import { image, put, region, resized, usedBox } from './image.js';

const LARGEST = 640;
const CHEST = [256, 192];
const CHEST_INSIDE = [236, 176];
const ALIKE = 0.07;                     // how far a background may be from its own color

const far = (d, i, c) => Math.max(Math.abs(d[i] - c[0]), Math.abs(d[i + 1] - c[1]), Math.abs(d[i + 2] - c[2])) / 255;

const edge = (img, inside) => {
	const out = [];
	const [x1, y1] = [img.width - 1 - inside, img.height - 1 - inside];
	for (let x = inside; x <= x1; x++) out.push((inside * img.width + x) * 4, (y1 * img.width + x) * 4);
	for (let y = inside; y <= y1; y++) out.push((y * img.width + inside) * 4, (y * img.width + x1) * 4);
	return out;
};

// The commonest color along the edge, `inside` pixels from it
const ground = (img, inside) => {
	const count = new Map();
	for (const i of edge(img, inside)) {
		const c = [...img.data.subarray(i, i + 3)];
		const key = c.map((v) => Math.round(v / 8)).join();
		const one = count.get(key) ?? [0, c];
		one[0]++;
		count.set(key, one);
	}
	return [...count.values()].reduce((a, b) => (b[0] > a[0] ? b : a), [0, [255, 255, 255]])[1];
};
const plain = (img, inside) => {
	const c = ground(img, inside);
	const all = edge(img, inside);
	return all.filter((i) => img.data[i + 3] > 250 && far(img.data, i, c) <= ALIKE).length > all.length * 0.9;
};
const clear = (img) => {
	let n = 0;
	for (let i = 3; i < img.data.length; i += 4) n += img.data[i] < 128;
	return n * 4 / img.data.length;
};

// holes: also where the background shows inside the logo. round: all in the circle that fills the picture is the logo's
const cut = (img, color, { holes = false, round = false } = {}) => {
	const { width: w, height: h, data } = img;
	const n = w * h;
	const apart = new Float32Array(n);
	for (let k = 0; k < n; k++) {
		apart[k] = data[k * 4 + 3] > 20 ? far(data, k * 4, color) : 0;
		if (round && Math.hypot(((k % w) + 0.5) * 2 / w - 1, (Math.floor(k / w) + 0.5) * 2 / h - 1) < 0.985) apart[k] = 1;
	}
	const out = new Uint8Array(n);
	const todo = [];
	for (let x = 0; x < w; x++) todo.push(x, (h - 1) * w + x);
	for (let y = 0; y < h; y++) todo.push(y * w, y * w + w - 1);
	if (holes) for (let k = 0; k < n; k++) if (apart[k] < 0.05) todo.push(k);
	while (todo.length) {
		const k = todo.pop();
		if (out[k] || apart[k] > ALIKE) continue;
		out[k] = 1;
		const x = k % w;
		if (x > 0) todo.push(k - 1);
		if (x < w - 1) todo.push(k + 1);
		if (k >= w) todo.push(k - w);
		if (k < n - w) todo.push(k + w);
	}
	const made = image(w, h, new Uint8ClampedArray(data));
	for (let y = 0; y < h; y++) {
		for (let x = 0; x < w; x++) {
			const k = y * w + x;
			if (out[k]) { made.data.fill(0, k * 4, k * 4 + 4); continue; }
			// the rim, where the logo ran into the background, gets its own color back and becomes clear in part
			let rim = false;
			let best = k;
			for (let yy = Math.max(0, y - 2); yy < Math.min(h, y + 3); yy++) {
				for (let xx = Math.max(0, x - 2); xx < Math.min(w, x + 3); xx++) {
					rim ||= out[yy * w + xx] === 1;
					if (apart[yy * w + xx] > apart[best]) best = yy * w + xx;
				}
			}
			if (rim && apart[best] > 0.1 && apart[k] < apart[best] * 0.93) {
				made.data.set(data.subarray(best * 4, best * 4 + 3), k * 4);
				made.data[k * 4 + 3] = Math.round(apart[k] / apart[best] * 255);
			}
		}
	}
	return made;
};

// A round logo that touches the edges of its picture, with one plain color in the four corners
export const roundOnPlain = (img) => {
	const { width: w, height: h, data } = img;
	const corners = [0, w - 1, (h - 1) * w, h * w - 1].map((k) => k * 4);
	return Math.abs(w / h - 1) < 0.03 && corners.every((i) => data[i + 3] > 250 && far(data, i, data.subarray(corners[0], corners[0] + 3)) <= ALIKE) && plain(region(img, 0, 0, Math.ceil(w * 0.06), Math.ceil(h * 0.06)), 0);
};

// {image, background: a plain one was taken off, small: its longer side if that is little} or {wrong: in words}.
// chest: in the frame of what a team wears there in place of its logo
export const prepare = (img, { holes = false, round = false, chest = false } = {}) => {
	let box = usedBox(img);
	if (box[2] < 8 || box[3] < 8) return { wrong: 'There is nothing on this picture.' };
	let it = region(img, ...box);
	let background = false;
	if (clear(it) <= 0.03) {
		// a thin frame around it, or a line along its edge
		let trim = 0;
		const room = Math.min(12, Math.floor(Math.min(it.width, it.height) / 2) - 6);
		const steady = (t) => { const [a, b] = [ground(it, t), ground(it, t + 4)]; return Math.max(...a.map((v, i) => Math.abs(v - b[i]))) / 255 < 0.03; };
		while (trim < room && !(plain(it, trim) && steady(trim))) trim++;
		if (trim >= room) {
			if (!round) return { wrong: 'Its background is not one plain color, or the logo touches the edge on several sides. A round logo that fills the picture works with "Round logo"; else look for another file.' };
			trim = 0;
		}
		if (trim) it = region(it, trim, trim, it.width - 2 * trim, it.height - 2 * trim);
		it = cut(it, ground(it, 0), { holes, round });
		background = true;
	}
	box = usedBox(it);
	if (box[2] < 8 || box[3] < 8) return { wrong: 'Nothing is left of it. Is the logo of the same color as its background?' };
	it = region(it, ...box);
	const long = Math.max(it.width, it.height);
	const by = chest ? Math.min(CHEST_INSIDE[0] / it.width, CHEST_INSIDE[1] / it.height) : Math.min(1, LARGEST / long);
	if (by !== 1) it = resized(it, Math.max(1, Math.round(it.width * by)), Math.max(1, Math.round(it.height * by)));
	if (chest) {
		const front = image(...CHEST);
		put(front, it, Math.floor((CHEST[0] - it.width) / 2), Math.floor((CHEST[1] - it.height) / 2));
		it = front;
	}
	return { image: it, background, small: long < 200 ? long : 0 };
};

// ---- the small ones of the classic graphics ----

export const PLACES = ['ice', 'box', 'crest'];
export const MOST = { ice: [64, 60], box: [110, 100], crest: [32, 24] };
const FIT = { ice: [48, 36], box: [94, 91], crest: [30, 22] };
const SQUASH = { ice: 0.82, box: 1, crest: 0.85 };
const FINE = 5;

const linear = (v) => (v <= 0.04045 ? v / 12.92 : ((v + 0.055) / 1.055) ** 2.4);
const lab = (r, g, b) => {
	const l = [r, g, b].map((v) => linear(v / 255));
	const a = Math.cbrt(0.4122 * l[0] + 0.5363 * l[1] + 0.0515 * l[2]);
	const c = Math.cbrt(0.2119 * l[0] + 0.6807 * l[1] + 0.1074 * l[2]);
	const d = Math.cbrt(0.0883 * l[0] + 0.2817 * l[1] + 0.63 * l[2]);
	return [0.2105 * a + 0.7936 * c - 0.0041 * d, 1.978 * a - 2.4286 * c + 0.4506 * d, 0.0259 * a + 0.7828 * c - 0.8087 * d];
};
const apart = (a, b) => Math.hypot(a[0] - b[0], a[1] - b[1], a[2] - b[2]);

// The logo's own few colors. The game takes the nearest of its rink's; here, without its files, they are the nearest of the VGA's
const few = (img) => {
	const share = new Map();
	let all = 0;
	for (let y = 0; y < img.height; y += 2) {
		for (let x = 0; x < img.width; x += 2) {
			const i = (y * img.width + x) * 4;
			if (img.data[i + 3] < 230) continue;
			all++;
			const key = [0, 1, 2].map((k) => Math.round(img.data[i + k] / 17) * 17).join();
			share.set(key, (share.get(key) ?? 0) + 1);
		}
	}
	const out = [];
	for (const [key, n] of [...share].sort((a, b) => b[1] - a[1])) {
		if (out.length === 8 || n < all * 0.012) break;
		const color = key.split(',').map(Number);
		const at = lab(...color);
		if (!out.some((o) => apart(o.at, at) < 0.1)) out.push({ color, at });
	}
	return out.length ? out : [{ color: [0, 0, 0], at: lab(0, 0, 0) }];
};

const around = (img, x, y) => {
	const out = [];
	for (let yy = Math.max(0, y - 1); yy <= Math.min(img.height - 1, y + 1); yy++) {
		for (let xx = Math.max(0, x - 1); xx <= Math.min(img.width - 1, x + 1); xx++) if ((xx !== x || yy !== y) && img.data[(yy * img.width + xx) * 4 + 3] > 127) out.push([xx, yy]);
	}
	return out;
};

export const small = (logo, place) => {
	const tall = SQUASH[place] * logo.height / logo.width;
	const wide = Math.min(FIT[place][0], FIT[place][1] / tall);
	const [w, h] = [Math.max(1, Math.round(wide)), Math.min(FIT[place][1], Math.max(1, Math.round(wide * tall)))];
	if (place === 'box') {
		const out = resized(logo, w, h);
		for (let i = 3; i < out.data.length; i += 4) out.data[i] = out.data[i] > 127 ? 255 : 0;
		return out;
	}
	const big = resized(logo, w * FINE, h * FINE);
	const ours = few(big);
	const known = new Map();
	const nearest = (i) => {
		const key = (big.data[i] >> 2) << 12 | (big.data[i + 1] >> 2) << 6 | big.data[i + 2] >> 2;
		if (!known.has(key)) {
			const at = lab(big.data[i], big.data[i + 1], big.data[i + 2]);
			known.set(key, ours.reduce((best, o, k) => (apart(o.at, at) < apart(ours[best].at, at) ? k : best), 0));
		}
		return known.get(key);
	};
	let out = image(w, h);
	for (let y = 0; y < h; y++) {
		for (let x = 0; x < w; x++) {
			const votes = Array(ours.length).fill(0);
			let cover = 0;
			for (let j = 0; j < FINE; j++) {
				for (let i = 0; i < FINE; i++) {
					const at = ((y * FINE + j) * big.width + x * FINE + i) * 4;
					if (big.data[at + 3] < 128) continue;
					cover++;
					votes[nearest(at)]++;
				}
			}
			if (cover * 2 >= FINE * FINE) out.data.set([...ours[votes.indexOf(Math.max(...votes))].color, 255], (y * w + x) * 4);
		}
	}
	// specks of one or two pixels are trade marks and dust
	const wipe = (x, y) => out.data.fill(0, (y * w + x) * 4, (y * w + x) * 4 + 4);
	for (let y = 0; y < h; y++) {
		for (let x = 0; x < w; x++) {
			if (!out.data[(y * w + x) * 4 + 3]) continue;
			const near = around(out, x, y);
			if (!near.length || (near.length === 1 && around(out, ...near[0]).length === 1)) for (const at of [[x, y], ...near]) wipe(...at);
		}
	}
	if (place !== 'crest') return out;
	// a light line round a crest whose edge is dark, as the scoreboard is dark too
	const framed = image(w + 2, h + 2);
	put(framed, out, 1, 1);
	const rim = [];
	let [all, dark] = [0, 0];
	for (let y = 0; y < framed.height; y++) {
		for (let x = 0; x < framed.width; x++) {
			const near = around(framed, x, y);
			const i = (y * framed.width + x) * 4;
			if (!framed.data[i + 3]) {
				if (near.length) rim.push(i);
			} else if (near.length < 8) {
				all++;
				dark += (0.2126 * framed.data[i] + 0.7152 * framed.data[i + 1] + 0.0722 * framed.data[i + 2]) / 255 < 0.3;
			}
		}
	}
	if (dark * 2 > all) for (const i of rim) framed.data.set([194, 194, 194, 255], i);
	return framed;
};

// ---- in the pack ----

export const WHICH = ['', 'dark', 'light', 'chest-light', 'chest-dark'];

// Which team a file is for, by its name: TAP.png, NHL27-TAP-dark.svg or "Northport Owls.png". {team, which} or null
export const ownerOf = (pack, file) => {
	const stem = file.split('/').pop().replace(/\.[^.]+$/, '');
	const bare = pack.info.tag && stem.toUpperCase().startsWith(`${pack.info.tag.toUpperCase()}-`) ? stem.slice(pack.info.tag.length + 1) : stem;
	const [, name, which = ''] = bare.match(/^(.*?)((?:-chest)?(?:-(?:dark|light))?)$/i);
	const letters = (s) => s.normalize('NFD').toLowerCase().replace(/[^a-z0-9]/g, '');
	const team = pack.teams.find((t) => t.code === name.toUpperCase()) ?? pack.teams.find((t) => letters(t.name) === letters(name) || (letters(t.short ?? '') && letters(t.short) === letters(name)));
	const kind = which.slice(1).toLowerCase();
	return team && name ? { team, which: kind === 'chest' ? 'chest-light' : kind } : null;
};
