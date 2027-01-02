// A player's painted face from the pixels of a photo and the points on it: tools/faces/faces.swift without macOS (docs/FACES-ANYWHERE-PLAN.md).
// It knows nothing of who found the points, of the page or of files. Points are pixels of the photo from its upper left corner.
//
// found: {left, right: the pupils, as seen; mouth: its middle; jaw: from ear to ear below, 23 points; eyes, brows: two lists each;
// turned: degrees to the side; boxWide: the width of the head}

export const SIZE = 128;               // pixels of the face
export const CARD = [260, 286];        // of the photo on the goal card
export const TURNED = 30;              // degrees: more, or less than SMALL pixels between the eyes, is for the goal card only
export const SMALL = 24;
export const BEARDS = { none: [0, 0, 0], stubble: [0.2, 0.2, 0.2], moustache: [0.88, 0, 0], goatee: [0.88, 0.88, 0], full: [0.88, 0.88, 0.88] };
export const LENGTHS = { short: '0.0', neck: '0.2', long: '1.0' };
export const HAIR = { black: '#1f1814', dark: '#33241a', brown: '#4f3825', light: '#735538', blond: '#a5824f', red: '#84482a', gray: '#8b8680' };      // as in tools/face-photos.py

const SIDE = 4.8;                      // the picture in units of the model
const UNIT = SIZE / SIDE;
const MIDDLE = [0, -1.5];
export const EYES = [0.80, -0.62];
export const MOUTH = -2.35;
const LIFT = 2.4;
const TINT = 0.42;
const SKIN = [0.975, 0.745, 0.585];
const USUAL = [0.80, 0.61, 0.52];
// The average face and its spread, measured on 191 photos: width, jaw, chin, width and height of the eyes, height and slope of the brows
const USUALS = [[2.215, 0.079], [0.8836, 0.0492], [1.939, 0.1045], [0.4126, 0.015], [0.133, 0.0202], [0.2103, 0.0275], [0.0861, 0.0639]];
const LEVEL_BROW = -0.074;             // the slope that the game draws as usual

const clamp = (v, a, b) => Math.min(Math.max(v, a), b);
const smooth = (a, b, x) => { const t = clamp((x - a) / (b - a), 0, 1); return t * t * (3 - 2 * t); };
// Where a beard grows: moustache, chin, cheeks
const ZONES = [
	(x, y) => smooth(1.00, 0.55, Math.abs(x)) * smooth(-1.66, -1.80, y + 0.22 * Math.abs(x)) * smooth(-2.28, -2.14, y + 0.10 * Math.abs(x)),
	(x, y) => smooth(1.15, 0.85, Math.abs(x)) * smooth(-2.50, -2.66, y),
	(x, y) => smooth(0.65, 0.95, Math.abs(x)) * smooth(-1.45, -2.30, y)];
const light = (c, i = 0) => c[i] * 0.30 + c[i + 1] * 0.59 + c[i + 2] * 0.11;
const N = SIZE * SIZE;
const PX = Float64Array.from({ length: N }, (_, i) => MIDDLE[0] + ((i % SIZE) + 0.5) / UNIT - SIDE / 2);
const PY = Float64Array.from({ length: N }, (_, i) => MIDDLE[1] + SIDE / 2 - (Math.floor(i / SIZE) + 0.5) / UNIT);

// The mean of the middle fifth, by light
const middle = (list) => {
	if (!list.length) return [0, 0, 0];
	list.sort((a, b) => light(a) - light(b));
	const from = Math.floor((list.length * 2) / 5);
	const part = list.slice(from, Math.max(Math.floor((list.length * 3) / 5), from + 1));
	return [0, 1, 2].map((k) => part.reduce((s, c) => s + c[k], 0) / part.length);
};
const hex = (c) => '#' + c.map((v) => Math.round(clamp(v, 0, 1) * 255).toString(16).padStart(2, '0')).join('');
const fromHex = (t) => [1, 3, 5].map((i) => parseInt(t.slice(i, i + 2), 16) / 255);

// A part of the photo in another size. `back` gives the photo's place of a pixel of the new picture. The same in every browser, unlike drawImage
const cubic = (t) => { t = Math.abs(t); return t < 1 ? 1.5 * t ** 3 - 2.5 * t * t + 1 : t < 2 ? -0.5 * t ** 3 + 2.5 * t * t - 4 * t + 2 : 0; };
const sample = (photo, wide, high, back) => {
	const { width: W, height: H, data } = photo;
	const out = new Float64Array(wide * high * 3);
	const [a, b, c] = [back(0, 0), back(1, 0), back(0, 1)];
	const [ux, uy, vx, vy] = [b[0] - a[0], b[1] - a[1], c[0] - a[0], c[1] - a[1]];
	const n = Math.max(1, Math.ceil(Math.max(Math.hypot(ux, uy), Math.hypot(vx, vy))));
	const r = n > 1 ? 1 : 2;             // smaller: the mean of straight samples; larger: a cubic curve
	for (let y = 0; y < high; y++) {
		for (let x = 0; x < wide; x++) {
			let [s0, s1, s2] = [0, 0, 0];
			for (let v = 0; v < n; v++) {
				for (let u = 0; u < n; u++) {
					const px = x + (u + 0.5) / n;
					const py = y + (v + 0.5) / n;
					const sx = a[0] + px * ux + py * vx;
					const sy = a[1] + px * uy + py * vy;
					if (sx < 0 || sy < 0 || sx >= W || sy >= H) continue;
					const fx = sx - 0.5;
					const fy = sy - 0.5;
					const x0 = Math.floor(fx);
					const y0 = Math.floor(fy);
					for (let j = 1 - r; j <= r; j++) {
						for (let i = 1 - r; i <= r; i++) {
							const w = n > 1 ? Math.max(0, 1 - Math.abs(fx - x0 - i)) * Math.max(0, 1 - Math.abs(fy - y0 - j)) : cubic(fx - x0 - i) * cubic(fy - y0 - j);
							const at = (clamp(y0 + j, 0, H - 1) * W + clamp(x0 + i, 0, W - 1)) * 4;
							s0 += data[at] * w;
							s1 += data[at + 1] * w;
							s2 += data[at + 2] * w;
						}
					}
				}
			}
			const i = (y * wide + x) * 3;
			out[i] = clamp(s0 / (n * n * 255), 0, 1);
			out[i + 1] = clamp(s1 / (n * n * 255), 0, 1);
			out[i + 2] = clamp(s2 / (n * n * 255), 0, 1);
		}
	}
	return out;
};

// Level, with the distance between the eyes as the unit, the middle of the eyes at 0 and y up; and back
const leveller = ({ left, right }) => {
	const nose = [(left[0] + right[0]) / 2, (left[1] + right[1]) / 2];
	const wide = Math.max(1, Math.hypot(right[0] - left[0], right[1] - left[1]));
	const [cos, sin] = [(right[0] - left[0]) / wide, (right[1] - left[1]) / wide];
	return { nose, wide, cos, sin, level: ([x, y]) => { x -= nose[0]; y -= nose[1]; return [(x * cos + y * sin) / wide, -(y * cos - x * sin) / wide]; },
		back: ([x, y]) => [nose[0] + (x * cos + y * sin) * wide, nose[1] + (x * sin - y * cos) * wide] };
};
const box = (points) => (points.length ? [Math.min(...points.map((p) => p[0])), Math.min(...points.map((p) => p[1])), Math.max(...points.map((p) => p[0])), Math.max(...points.map((p) => p[1]))] : [0, 0, 0, 0]);

export const eyesApart = ({ left, right }) => Math.hypot(right[0] - left[0], right[1] - left[1]);

// His proportions, in the order of USUALS
export const ways = (found) => {
	const { level } = leveller(found);
	const edge = found.jaw.map(level);
	const open = found.eyes.map((e) => box(e.map(level)));
	const whole = box(edge);
	const deep = level(found.mouth)[1];
	const sides = [edge.filter((p) => p[0] < 0), edge.filter((p) => p[0] > 0)].map((s) => (s.length ? Math.abs(s.reduce((a, b) => (Math.abs(b[1] - deep) < Math.abs(a[1] - deep) ? b : a))[0]) : 0));
	const arches = found.brows.map((b) => box(b.map(level)));
	const tilts = found.brows.map((b) => {
		const p = b.map(level).sort((u, v) => Math.abs(u[0]) - Math.abs(v[0]));
		const run = p.length ? Math.abs(p.at(-1)[0]) - Math.abs(p[0][0]) : 0;
		return run > 0.05 ? (p.at(-1)[1] - p[0][1]) / run : 0;
	});
	const width = whole[2] - whole[0];
	return [width, (sides[0] + sides[1]) / Math.max(width, 0.1), -whole[1], (open[0][2] - open[0][0] + open[1][2] - open[1][0]) / 2, (open[0][3] - open[0][1] + open[1][3] - open[1][1]) / 2,
		(arches[0][1] + arches[0][3] + arches[1][1] + arches[1][3]) / 4, (tilts[0] + tilts[1]) / 2];
};

// How much of each pixel is face: inside the line of the jaw, with a soft edge
const shownOf = (jaw) => {
	const path = [...jaw, [jaw.at(-1)[0], 1.2], [jaw[0][0], 1.2]];
	const hard = new Float64Array(N);
	const soft = new Float64Array(N);
	const r = 5;
	for (let i = 0; i < N; i++) {
		let wind = 0;
		for (let a = path.length - 1, b = 0; b < path.length; a = b++) {
			const [x0, y0] = path[a];
			const [x1, y1] = path[b];
			if (y0 > PY[i] !== y1 > PY[i] && PX[i] < ((x1 - x0) * (PY[i] - y0)) / (y1 - y0) + x0) wind += y1 > y0 ? 1 : -1;
		}
		hard[i] = wind ? 1 : 0;
	}
	for (let y = 0; y < SIZE; y++) {
		for (let x = 0; x < SIZE; x++) {
			let sum = 0;
			for (let v = -r; v <= r; v++) for (let u = -r; u <= r; u++) sum += hard[clamp(y + v, 0, SIZE - 1) * SIZE + clamp(x + u, 0, SIZE - 1)];
			soft[y * SIZE + x] = smooth(0.55, 1, sum / (2 * r + 1) ** 2);
		}
	}
	return soft;
};

const spot = (x, y) => (clamp(y, 0, SIZE - 1) * SIZE + clamp(x, 0, SIZE - 1)) * 3;
// The mean of each pixel's surroundings, r to each side; only where `weight` is
const blur = (from, r, weight) => {
	const once = (list) => {
		const across = new Float64Array(N);
		const out = new Float64Array(N);
		for (let y = 0; y < SIZE; y++) for (let x = 0; x < SIZE; x++) { let sum = 0; for (let u = -r; u <= r; u++) sum += list[y * SIZE + clamp(x + u, 0, SIZE - 1)]; across[y * SIZE + x] = sum / (2 * r + 1); }
		for (let y = 0; y < SIZE; y++) for (let x = 0; x < SIZE; x++) { let sum = 0; for (let v = -r; v <= r; v++) sum += across[clamp(y + v, 0, SIZE - 1) * SIZE + x]; out[y * SIZE + x] = sum / (2 * r + 1); }
		return out;
	};
	if (!weight) return once(from);
	const counts = once(once(weight));
	return once(once(from.map((v, i) => v * weight[i]))).map((v, i) => (counts[i] > 0.001 ? v / counts[i] : 0));
};

// The photo as it is, without its grain and the dots of a printed card, and lit evenly: the game has a light of its own.
// As calm() in tools/faces/faces.swift
const calm = (from, skin, shown, brows) => {
	const lit = Math.max(light(skin), 0.02);
	const seen = Float64Array.from({ length: N }, (_, i) => light(from, i * 3) / lit);
	// How grainy it is: on the cheeks, where a face is smooth
	const near2 = blur(seen, 2);
	const plain = [];
	for (let i = 0; i < N; i++) if (shown[i] > 0.9 && Math.abs(Math.abs(PX[i]) - 1) < 0.5 && PY[i] < -1 && PY[i] > -1.8) plain.push(Math.abs(seen[i] - near2[i]));
	plain.sort((a, b) => a - b);
	const grain = plain.length ? plain[Math.floor(plain.length / 2)] * 1.5 : 0;
	// Smooth where it is smooth, sharp at an edge (a guided filter). The finer it is the less is done.
	const r = grain > 0.03 ? 3 : 2;
	const least = (grain * 2.2) ** 2 + 0.0003;
	const mean = blur(seen, r);
	const a = blur(seen.map((v) => v * v), r).map((v, i) => { const spread = Math.max(v - mean[i] ** 2, 0); return spread / (spread + least); });
	const ma = blur(a, r);
	const mb = blur(a.map((v, i) => (1 - v) * mean[i]), r);
	const soft = seen.map((v, i) => ma[i] * v + mb[i]);
	// The light of the photo, from the skin alone: what is much darker is an eye, a brow or a beard.
	const wide = blur(soft.map((v) => clamp(v, 0.55, 1.6)), 11, soft.map((v, i) => (v > 0.55 && v < 1.6 ? shown[i] : 0)));
	// What is darker or lighter than the skin round it, a little more so: from the stands that is left of a face.
	// Most of all the eyes with the brows, and the mouth.
	const near = blur(soft, 6);
	const tint = [0, 1, 2].map((k) => blur(Float64Array.from({ length: N }, (_, i) => from[i * 3 + k]), grain > 0.03 ? 4 : 1));
	const even = soft.map((v, i) => {
		const [x, y] = [PX[i], PY[i]];
		const parts = Math.max(smooth(1.0, 0.6, Math.hypot((Math.abs(x) - EYES[0]) / 0.75, (y + 0.42) / 0.55)), smooth(1.0, 0.6, Math.hypot(x / 0.95, (y - MOUTH) / 0.42)));
		return Math.max(v + (v - near[i]) * (0.5 + 0.6 * parts), 0.02) / Math.max(wide[i], 0.5) ** 0.65;
	});
	// A shadow, a lock of hair or a shine on one half only: the other half tells how light it should be.
	const halves = (most, least) => {
		const broad = blur(even, 5, shown);
		for (let i = 0; i < N; i++) {
			const x = i % SIZE;
			const j = i - x + SIZE - 1 - x;
			if (shown[i] < 0.05 || shown[j] < 0.5) continue;
			// Not at the nose and the mouth, which are never quite in the middle.
			const own = Math.max(broad[i], 0.05);
			even[i] *= 1 + (Math.min(Math.max(1, (broad[j] * least) / own), 1.9) * Math.min(1, (broad[j] * most) / own) - 1) * smooth(0.05, 0.35, Math.abs(PX[i]));
		}
	};
	halves(9, 0.94);
	halves(1.06, 0);
	const out = new Float64Array(N * 3);
	for (let i = 0; i < N; i++) {
		const c = tint.map((t) => t[i]);
		// Hair hangs over many a forehead. In the game the helmet keeps it back: above the brows and at the temples is only skin.
		const low = brows + 0.18 + (-0.63 - brows) * smooth(1.30, 1.55, Math.abs(PX[i]));
		const above = smooth(low, low + 0.18, PY[i]);
		for (let k = 0; k < 3; k++) {
			const own = (c[k] / Math.max(light(c), 0.02)) * even[i] * lit;
			out[i * 3 + k] = own + (skin[k] * 0.98 - own) * above;
		}
	}
	return out;
};

// Can hair have this color? What is above the face on a photo is often a helmet
const hairish = ([r, g, b]) => r >= g - 0.02 && g >= b - 0.03 && light([r, g, b]) < 0.72 && r - b < 0.5 && (r - g) < 0.28;
export const likeHair = (color) => hairish(fromHex(color));

// --- a helmet or a cap in the photo: as in tools/faces/faces.swift, which asks macOS too ------------

const COLUMNS = [24, 103];             // of the picture: the width of a face
const vivid = (c) => { const most = Math.max(...c); return most > 0 ? (most - Math.min(...c)) / most : 0; };
const WEIGHT = [0.6, 1, 0.5];
const hue = (a, la, b, lb) => Math.hypot(...WEIGHT.map((w, k) => (a[k] / la - b[k] / lb) * w));
// How far a color is from his skin: in hue, and darker or lighter than shadow and shine make it
const far = (c, skin) => {
	const lit = Math.max(light(skin), 0.02);
	const part = light(c) / lit;
	return Math.hypot(hue(c, Math.max(light(c), 0.04), skin, Math.max(lit, 0.04)) * Math.min(1, part * 1.6) * 1.6, part < 1 ? Math.max(0, 0.72 - part) * 2.2 : Math.max(0, part - 1.25) * 1.5);
};
// How far two colors of one photo are from each other
const apart = (a, b, lit) => {
	const [la, lb] = [light(a), light(b)];
	return Math.hypot(hue(a, Math.max(la, 0.06), b, Math.max(lb, 0.06)) * Math.min(1, (Math.min(la, lb) / lit) * 1.6) * 1.6, ((la - lb) / lit) * 1.6);
};
const colorAt = (from, x, y) => { const i = spot(x, Math.floor((MIDDLE[1] + SIDE / 2 - y) * UNIT)); return [from[i], from[i + 1], from[i + 2]]; };

// How low what is above comes on the forehead, for each of COLUMNS: below is mostly skin, above mostly not. 1 is out of sight.
const edges = (picture, skin, main, hair) => {
	const lit = Math.max(light(skin), 0.02);
	return Array.from({ length: COLUMNS[1] - COLUMNS[0] + 1 }, (_, n) => {
		// Beside the eyes it comes lower, down to the ears. Hair there is his own.
		const x = COLUMNS[0] + n;
		const aside = Math.abs(PX[x]);
		const other = [];
		const ys = [];
		for (let y = -0.30 - (hair ? smooth(1.15, 1.55, aside) : 0); y < 1; y += 1 / UNIT) {
			const c = colorAt(picture, x, y);
			// A black helmet looks the same: above the eyes it is that.
			const own = hair && aside > 1.15 && hairish(c) && Math.abs(light(c) - light(hair)) < 0.22 && (y < -0.45 || apart(c, hair, lit) < 0.5 * apart(c, main, lit));
			other.push(!own && (far(c, skin) > 0.5 || apart(c, main, lit) < 0.8 * apart(c, skin, lit)) ? 1 : 0);
			ys.push(y);
		}
		let cost = ys.length - other.reduce((a, b) => a + b, 0);
		let best = cost;
		let end = ys[0];
		other.forEach((v, k) => { cost += 2 * v - 1; if (cost < best) { best = cost; end = ys[k + 1] ?? 1; } });
		return end;
	});
};

// What is above his brows: its color, and a score that is more than 0 for a helmet or a cap. From 1100 photos that were looked through by eye:
// it is white or pale there, or has white marks on it, comes low and straight, and shows no skin.
const topOf = (picture, above, skin) => {
	const lit = Math.max(light(skin), 0.02);
	const all = [];
	for (let x = 44; x <= 83; x++) {
		for (let y = 0.7; y < 1.6; y += 1 / UNIT) {
			const c = y < 0.88 ? colorAt(picture, x, y) : colorAt(above, x, y - LIFT);
			if (Math.max(...c) > 0.004) all.push(c);      // black: the photo ends below
		}
	}
	if (!all.length) return { main: [0, 0, 0], score: -9 };
	const share = (what) => all.filter(what).length / all.length;
	const main = middle(all);
	const pale = vivid(skin) * 0.55;
	const lights = all.map((c) => light(c)).sort((a, b) => a - b);
	const down = edges(picture, skin, main).slice(20, 60).sort((a, b) => a - b)[20];
	return { main, score: 2.15 * Math.sqrt(share((c) => light(c) > lit * 0.95 && vivid(c) < pale)) + 5.45 * Math.sqrt(share((c) => light(c) > lit * 0.55 && vivid(c) < pale))
		+ 1.91 * Math.sqrt(share((c) => c[0] > 0.25 && c[1] < c[0] * 0.42 && vivid(c) > vivid(skin) * 1.5))
		- 5.31 * share((c) => far(c, skin) < 0.35 && vivid(c) > vivid(skin) * 0.6)
		+ 0.35 * Math.min(vivid(main) / Math.max(vivid(skin), 0.02), 2) + 2.70 * Math.min(light(main) / lit, 2)
		+ (3.99 * (lights[Math.floor((lights.length * 98) / 100)] - lights[Math.floor(lights.length / 2)])) / lit - 4.40 * Math.max(down, 0) - 2.17 };
};

// The edge as one smooth line: a logo or a shine makes no hole in it
const smoothed = (line) => {
	const round = (list, i, r) => list.slice(Math.max(i - r, 0), i + r + 1);
	const calm = line.map((_, i) => { const part = round(line, i, 6).sort((a, b) => a - b); return part[Math.floor(part.length / 2)]; });
	return calm.map((_, i) => { const part = round(calm, i, 3); return part.reduce((a, b) => a + b, 0) / part.length; });
};

// Is the photo good enough for a face on the ice? '' or the reason in a word
export const poorWhy = (found) => (found.turned > TURNED ? 'turned' : eyesApart(found) < SMALL ? 'small' : '');

// style: {hair, skin: '#rrggbb' or left out for the photo's own, beard, length; helmet: whether he wears one or a cap in the photo, left out to find out}
// {face: RGBA, 128 x 128, null for a poor photo; photo: RGBA for the goal card; row: his colors and proportions for faces.json}
export const make = (photo, found, { hair: dyed, beard = 'none', length = 'short', skin: given, helmet } = {}) => {
	const { nose, wide, cos, sin } = leveller(found);
	const long = Math.max(1, Math.hypot(found.mouth[0] - nose[0], found.mouth[1] - nose[1]));
	const kx = (2 * EYES[0]) / wide;
	const ky = (EYES[1] - MOUTH) / long;
	const onHead = ([x, y]) => { x -= nose[0]; y -= nose[1]; return [(x * cos + y * sin) * kx, EYES[1] - (y * cos - x * sin) * ky]; };
	const view = (lift) => sample(photo, SIZE, SIZE, (x, y) => {
		const u = (MIDDLE[0] + x / UNIT - SIDE / 2) / kx;
		const v = (EYES[1] - (MIDDLE[1] + SIDE / 2 - y / UNIT + lift)) / ky;
		return [nose[0] + u * cos - v * sin, nose[1] + u * sin + v * cos];
	});
	const picture = view(0);
	const above = view(LIFT);
	const shown = shownOf(found.jaw.map(onHead));
	// Where the finder lost the jaw nothing of the face is left.
	const poor = Boolean(poorWhy(found)) || shown[Math.round((MIDDLE[1] + SIDE / 2 + 1.4) * UNIT) * SIZE + SIZE / 2] < 0.9;
	const his = ways(found);
	const grown = BEARDS[beard] ?? BEARDS.none;
	let brows = EYES[1] + (his[5] * wide * (EYES[1] - MOUTH)) / long;
	const pick = (from, here) => { const list = []; for (let i = 0; i < N; i++) if (here(PX[i], PY[i], i)) list.push([from[i * 3], from[i * 3 + 1], from[i * 3 + 2]]); return list; };
	const cheek = (x, y) => Math.abs(Math.abs(x) - 0.95) < 0.35 && Math.abs(y + 1.35) < 0.30;
	const over = topOf(picture, above, middle(pick(picture, cheek)));
	const covered = helmet ?? over.score > 0;
	// light from one side is taken off
	const cheeks = [-1, 1].map((s) => light(middle(pick(picture, (x, y) => Math.abs(x - s * 0.95) < 0.35 && Math.abs(y + 1.35) < 0.30))));
	const slope = clamp((cheeks[1] - cheeks[0]) / (cheeks[1] + cheeks[0]) / 0.95 || 0, -0.4, 0.4);
	for (let i = 0; i < N * 3; i++) picture[i] /= 1 + slope * clamp(PX[Math.floor(i / 3)], -1.6, 1.6);
	const skin = middle(pick(picture, cheek));
	const lit = Math.max(light(skin), 0.02);
	const hair = dyed ? fromHex(dyed) : covered ? fromHex(HAIR.brown) : middle(pick(above, (x, y) => Math.abs(x) < 0.9 && y + LIFT > 1.35 && y + LIFT < 1.75));
	// What a helmet covers of the forehead is painted as skin: the game puts its own helmet on him, which ends higher.
	let line = new Array(SIZE).fill(9);
	let tilt = his[6];
	if (covered) {
		const found = smoothed(edges(picture, skin, over.main, hair));
		line = line.map((_, x) => found[clamp(x, ...COLUMNS) - COLUMNS[0]]);
		const end = line.slice(43, 85).sort((a, b) => a - b)[21];
		if (brows > end - 0.08) {          // the finder took the helmet for his brows
			brows = EYES[1] + ((brows - EYES[1]) * USUALS[5][0]) / Math.max(his[5], 0.05);
			tilt = USUALS[6][0];
		}
		// Nothing of the photo is needed above the brows, which the game draws, nor beside them: there is only shadow and the rim of a slanted helmet.
		line = line.map((y, x) => Math.min(y, brows + 0.24 + (-0.60 - brows - 0.24) * smooth(1.10, 1.40, Math.abs(PX[x]))));
		// His forehead as light as it is below the edge, without the helmet's shadow.
		const bare = pick(picture, (x, y, i) => Math.abs(x) < 1 && y > -0.25 && y < line[i % SIZE] - 0.1 && far([picture[i * 3], picture[i * 3 + 1], picture[i * 3 + 2]], skin) < 0.4);
		const tone = bare.length < 30 ? 0.97 : clamp(light(middle(bare)) / lit, 0.92, 1.02);
		for (let i = 0; i < N; i++) {
			const much = smooth(line[i % SIZE] - 0.14, line[i % SIZE] - 0.04, PY[i]);
			for (let k = 0; k < 3; k++) picture[i * 3 + k] += (skin[k] * tone - picture[i * 3 + k]) * much;
		}
	}
	const shade = (lit / light(USUAL)) ** 0.55;
	const dye = given ? fromHex(given) : [0, 1, 2].map((i) => Math.min(SKIN[i] * shade * Math.max(skin[i] / lit / (USUAL[i] / light(USUAL)), 0.1) ** 0.2, 1));
	const growth = ZONES.map((zone) => middle(pick(picture, (x, y, i) => zone(x, y) > 0.6 && shown[i] > 0.9)));
	const most = grown.lastIndexOf(Math.max(...grown));
	const hairs = [0, 1, 2].map((k) => dye[k] * Math.min(growth[most][k] / Math.max(skin[k], 0.02), 1) ** 1.7 * 0.45 + hair[k] * 0.55);

	let face = null;
	if (!poor) {
		const flat = calm(picture, skin, shown, brows);
		face = new Uint8ClampedArray(N * 4);
		for (let i = 0; i < N; i++) {
			const [x, y] = [PX[i], PY[i]];
			// no shadow along the jaw, which would look like a beard, nor along the edge of a helmet
			const under = smooth(line[i % SIZE] - 0.38, line[i % SIZE] - 0.16, y) * (Math.abs(x) < 1.15 ? 1 : smooth(1.45, 1.15, Math.abs(x)));
			const side = Math.max(smooth(0.90, 1.25, Math.abs(x)) * smooth(-0.75, -1.05, y), smooth(-2.65, -2.85, y), under);
			const seen = light(flat, i * 3) / lit;
			const whole = seen + Math.max(0.88 - seen, 0) * Math.max(side * (1 - Math.min(grown[2] * 1.1, 1)), under) - Math.max(seen - 1.04, 0) * under;
			for (let k = 0; k < 3; k++) {
				const part = whole + TINT * (1 - side) * (flat[i * 3 + k] / Math.max(skin[k], 0.02) - seen);
				let c = whole < 1 ? dye[k] * clamp(part, 0, 1) ** 1.1 : dye[k] + (1 - dye[k]) * Math.min((whole - 1) * 0.9, 0.5);
				// His beard is in the photo; where its light took it away it is made clear.
				ZONES.forEach((zone, n) => { if (grown[n]) c += (hairs[k] * (0.55 + 0.6 * Math.min(seen, 1.2)) - c) * grown[n] * 0.6 * zone(x, y); });
				face[i * 4 + k] = Math.round(clamp(c, 0, 1) * 255);
			}
			face[i * 4 + 3] = Math.round(shown[i] * 255);
		}
	}
	const dark = pick(picture, (x, y, i) => Math.abs(Math.abs(x) - 0.85) < 0.5 && Math.abs(y - brows) < 0.30 && y < line[i % SIZE] - 0.14).sort((a, b) => light(a) - light(b));
	let brow = middle(dark.slice(0, Math.floor(dark.length / 5)));
	if (covered && (dark.length < 100 || !hairish(brow) || light(brow) > light(skin) * 0.8)) brow = hair;
	const look = his.map((v, n) => clamp((v - USUALS[n][0]) / USUALS[n][1], -2, 2));
	look[5] = clamp(brows + 0.015, -0.4, 0.45);
	look[6] = clamp((tilt - USUALS[6][0] + LEVEL_BROW) * 0.7, -0.2, 0.2);
	look.push(smooth(0.80, 0.35, light(brow) / lit) * 2 - 1);
	const iris = middle(pick(picture, (x, y) => { const d = Math.hypot(Math.abs(x) - EYES[0], y - EYES[1]); return d > 0.07 && d < 0.17; }));

	// the photo for the goal card
	const { width: W, height: H } = photo;
	let across = Math.min(Math.max(his[0] * wide * 1.72, poor ? (found.boxWide ?? 0) * 1.6 : 0), W);
	let high = (across / CARD[0]) * CARD[1];
	if (high > H) { high = H; across = (high / CARD[1]) * CARD[0]; }
	const x0 = clamp(nose[0] - across / 2, 0, W - across);
	const y0 = clamp(nose[1] - high * 0.51, 0, H - high);
	const card = sample(photo, CARD[0], CARD[1], (x, y) => [x0 + (x * across) / CARD[0], y0 + (y * high) / CARD[1]]);
	const cardOut = new Uint8ClampedArray(CARD[0] * CARD[1] * 4).fill(255);
	for (let i = 0; i < CARD[0] * CARD[1]; i++) for (let k = 0; k < 3; k++) cardOut[i * 4 + k] = Math.round(card[i * 3 + k] * 255);
	return { face, photo: cardOut, row: { skin: hex(dye), hair: hex(hair), brow: hex(brow), iris: hex(iris), look: look.map((v) => v.toFixed(2)).join(' '), locks: LENGTHS[length] ?? LENGTHS.short } };
};

// His row in faces.json: as tools/faces.sh writes it
export const rowFor = (name, row, file, photo) => (file ? { name, file, photo, ...row } : { name, photo, skin: row.skin, hair: row.hair, locks: row.locks });

// --- points by hand ------------------------------------------------------------------------------

const JAW = 23;
// A face of the usual shape with its eyes there
export const usual = (left, right) => {
	const { back, wide } = leveller({ left, right });
	const [half, deep, top] = [USUALS[0][0] / 2, USUALS[2][0], 0.15];
	const jaw = Array.from({ length: JAW }, (_, i) => {
		const a = (i / (JAW - 1)) * Math.PI;
		const round = (v) => Math.sign(v) * Math.abs(v) ** (2 / 2.55);
		return [-half * round(Math.cos(a)), top - (deep + top) * round(Math.sin(a))];
	});
	const ring = (x) => Array.from({ length: 12 }, (_, i) => [x + (Math.cos((i / 6) * Math.PI) * USUALS[3][0]) / 2, (Math.sin((i / 6) * Math.PI) * USUALS[4][0]) / 2]);
	const brow = (s) => [0.22, 0.4, 0.58, 0.76].map((x, i) => [s * x, USUALS[5][0] + (i - 1.5) * 0.18 * USUALS[6][0]]);
	return { left: [...left], right: [...right], mouth: back([0, -1.08]), jaw: jaw.map(back), eyes: [ring(-0.5), ring(0.5)].map((e) => e.map(back)), brows: [brow(-1), brow(1)].map((b) => b.map(back)), turned: 0, boxWide: wide * USUALS[0][0] };
};
// The same in a box around the face, from the brows to the chin: [x, y, width, height]
export const usualIn = ([x, y, width, height]) => {
	const unit = Math.min(width / USUALS[0][0], height / (USUALS[2][0] + 0.32));
	const eyes = y + height - unit * USUALS[2][0];
	return usual([x + width / 2 - unit / 2, eyes], [x + width / 2 + unit / 2, eyes]);
};

// The points that are dragged, and which of the others go along: each stands for a part of the face
const ON_JAW = { earL: 1, jawL: 6, chin: 11, jawR: 16, earR: 21 };
const ends = (brow) => { const list = brow.map((_, i) => i).sort((a, b) => brow[a][0] - brow[b][0]); return [list[0], list.at(-1)]; };
export const handles = (found) => ({
	left: found.left, right: found.right, mouth: found.mouth, ...Object.fromEntries(Object.entries(ON_JAW).map(([name, i]) => [name, found.jaw[i]])),
	browL1: found.brows[0][ends(found.brows[0])[0]], browL2: found.brows[0][ends(found.brows[0])[1]], browR1: found.brows[1][ends(found.brows[1])[0]], browR2: found.brows[1][ends(found.brows[1])[1]],
});
export const moveHandle = (found, name, to) => {
	const from = handles(found)[name];
	const by = [to[0] - from[0], to[1] - from[1]];
	const along = (p, w) => [p[0] + by[0] * w, p[1] + by[1] * w];
	if (name === 'left' || name === 'right') {
		const side = name === 'left' ? 0 : 1;
		found[name] = [...to];
		found.eyes[side] = found.eyes[side].map((p) => along(p, 1));
	} else if (name === 'mouth') {
		found.mouth = [...to];
	} else if (name in ON_JAW) {
		const near = (i) => Math.max(0, 1 - Math.abs(i - ON_JAW[name]) / 5);
		found.jaw = found.jaw.map((p, i) => along(p, near(i) ** 0.8));
	} else {
		const side = name.startsWith('browL') ? 0 : 1;
		const brow = found.brows[side];
		const [a, b] = ends(brow).map((i) => brow[i][0]);
		const share = (x) => { const t = clamp((x - a) / Math.max(1e-6, b - a), 0, 1); return name.endsWith('2') ? t : 1 - t; };
		found.brows[side] = brow.map((p) => along(p, share(p[0])));
	}
	return found;
};

// In another picture: cut at x, y and `by` times as large
export const moved = (found, x, y, by) => {
	const to = (p) => [Math.round((p[0] - x) * by * 100) / 100, Math.round((p[1] - y) * by * 100) / 100];
	return { left: to(found.left), right: to(found.right), mouth: to(found.mouth), jaw: found.jaw.map(to), eyes: found.eyes.map((e) => e.map(to)), brows: found.brows.map((b) => b.map(to)), turned: Math.round(found.turned * 10) / 10, boxWide: Math.round((found.boxWide ?? 0) * by) };
};
// What of a photo is worth keeping: his head with room around it
export const headBox = (found, width, height) => {
	const size = Math.min(Math.max(eyesApart(found) * 6.5, (found.boxWide ?? 0) * 2.6, 64), Math.max(width, height));
	const [cx, cy] = [(found.left[0] + found.right[0]) / 2, (found.left[1] + found.right[1]) / 2 + size * 0.03];
	const [w, h] = [Math.min(size, width), Math.min(size, height)];
	return [Math.round(clamp(cx - w / 2, 0, width - w)), Math.round(clamp(cy - h / 2, 0, height - h)), Math.floor(w), Math.floor(h)];
};

const isPlace = (p) => Array.isArray(p) && p.length === 2 && p.every(Number.isFinite);
const isList = (l, least) => Array.isArray(l) && l.length >= least && l.length < 99 && l.every(isPlace);
// As it was kept in work.json, or null
export const readFound = (f) => (f && isPlace(f.left) && isPlace(f.right) && isPlace(f.mouth) && isList(f.jaw, JAW) && f.jaw.length === JAW && [f.eyes, f.brows].every((two) => Array.isArray(two) && two.length === 2 && two.every((l) => isList(l, 2)))
	? { left: f.left, right: f.right, mouth: f.mouth, jaw: f.jaw, eyes: f.eyes, brows: f.brows, turned: Number(f.turned) || 0, boxWide: Number(f.boxWide) || 0 } : null);

const isColor = (c) => typeof c === 'string' && /^#[0-9a-f]{6}$/i.test(c);
export const readStyle = (s) => ({ ...(isColor(s?.hair) ? { hair: s.hair } : {}), ...(isColor(s?.skin) ? { skin: s.skin } : {}), beard: BEARDS[s?.beard] ? s.beard : 'none', length: LENGTHS[s?.length] ? s.length : 'short' });
