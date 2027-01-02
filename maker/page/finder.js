// Finds faces on a photo with MediaPipe (finder/, fetched by tools/get-face-finder.sh). It is loaded when the first photo comes, from
// our own address, and nothing leaves the computer: the page's rules let it reach no other (docs/FACES-ANYWHERE-PLAN.md).

const LIPS = [61, 146, 91, 181, 84, 17, 314, 405, 321, 375, 291, 409, 270, 269, 267, 0, 37, 39, 40, 185];
const JAW = [127, 234, 93, 132, 58, 172, 136, 150, 149, 176, 148, 152, 377, 400, 378, 379, 365, 397, 288, 361, 323, 454, 356];
const EYES = [[33, 7, 163, 144, 145, 153, 154, 155, 133, 173, 157, 158, 159, 160, 161, 246], [362, 382, 381, 380, 374, 373, 390, 249, 263, 466, 388, 387, 386, 385, 384, 398]];
const BROWS = [[70, 63, 105, 66, 107, 55, 65, 52, 53, 46], [300, 293, 334, 296, 336, 285, 295, 282, 283, 276]];
const [LEFT, RIGHT, LIP, CHIN] = [468, 473, 13, 152];
const SIDE = 512;                      // pixels that it looks at

// The finder, or null where its files are not there or the browser cannot run it. Then the points are set by hand
let coming = null;
export const ready = () => (coming ??= (async () => {
	try {
		const { FaceLandmarker, FilesetResolver } = await import('../finder/vision_bundle.js');
		const at = new URL('../finder', import.meta.url).href;
		return await FaceLandmarker.createFromOptions(await FilesetResolver.forVisionTasks(at), { baseOptions: { modelAssetPath: `${at}/face_landmarker.task`, delegate: 'CPU' }, runningMode: 'IMAGE', numFaces: 6, outputFacialTransformationMatrixes: true });
	} catch (e) {
		console.info('No face finder:', e.message);
		return null;
	}
})());

// The faces in a part of the photo, in pixels of the photo
const look = (finder, img, x, y, w, h) => {
	const k = SIDE / Math.max(w, h);
	const paper = new OffscreenCanvas(Math.max(1, Math.round(w * k)), Math.max(1, Math.round(h * k)));
	const g = paper.getContext('2d', { willReadFrequently: true });
	g.imageSmoothingQuality = 'high';
	g.drawImage(img, x, y, w, h, 0, 0, paper.width, paper.height);
	const got = finder.detect(paper);
	return got.faceLandmarks.map((marks, n) => {
		const p = marks.map((m) => [x + m.x * w, y + m.y * h]);
		const turn = got.facialTransformationMatrixes[n].data;
		const all = p.slice(0, LEFT);
		const [xs, ys] = [0, 1].map((i) => all.map((q) => q[i]));
		const [x0, y0] = [Math.min(...xs), Math.min(...ys)];
		return { p, turned: Math.abs((Math.atan2(turn[8], turn[10]) * 180) / Math.PI), box: [x0, y0, Math.max(...xs) - x0, Math.max(...ys) - y0] };
	});
};
const same = (a, b, k) => Math.hypot(a.box[0] + a.box[2] / 2 - b.box[0] - b.box[2] / 2, a.box[1] + a.box[3] / 2 - b.box[1] - b.box[3] / 2) < k * Math.max(a.box[2], b.box[2]);

// Looked at again from near by, twice: a logo or a knee does not look like the same face both times
const closer = (finder, img, f) => {
	const [cx, cy] = [f.box[0] + f.box[2] / 2, f.box[1] + f.box[3] / 2];
	const seen = [];
	for (const more of [1, 1.35]) {
		const r = Math.max(f.box[2], f.box[3]) * more;
		const near = look(finder, img, cx - r, cy - r, 2 * r, 2 * r).filter((g) => same(f, g, 0.4));
		if (!near.length) return { ...(seen[0] ?? f), near: seen.length, sure: false };
		seen.push(near.reduce((a, b) => (b.box[2] > a.box[2] ? b : a)));
	}
	const [a, b] = seen;
	const gap = Math.hypot(a.p[LEFT][0] - a.p[RIGHT][0], a.p[LEFT][1] - a.p[RIGHT][1]);
	const shift = Math.max(...[LEFT, RIGHT, LIP, CHIN].map((i) => Math.hypot(a.p[i][0] - b.p[i][0], a.p[i][1] - b.p[i][1]))) / gap;
	return { ...a, near: 2, sure: shift < 0.35 };
};

// The line of the jaw as the photo shows it: on a turned head the cheek hides the far ear
const outline = (p) => {
	const [l, r] = [p[LEFT], p[RIGHT]];
	const w = Math.hypot(r[0] - l[0], r[1] - l[1]) || 1;
	const [cos, sin] = [(r[0] - l[0]) / w, (r[1] - l[1]) / w];
	const all = p.slice(0, LEFT).map(([x, y]) => [(x * cos + y * sin) / w, (y * cos - x * sin) / w]);
	return JAW.map((i, n) => {
		const side = n < 8 ? -1 : n > 14 ? 1 : 0;        // (not the chin itself)
		if (!side) return p[i];
		const y = all[i][1];
		const x = side * Math.max(...all.filter((v) => Math.abs(v[1] - y) < 0.10).map((v) => v[0] * side));
		return [(x * cos - y * sin) * w, (x * sin + y * cos) * w];
	});
};

// As maker/core/face.js wants it. Eyes, brows and mouth lie a little lower than macOS has them, which the painting was made for:
// the median of 197 photos, in distances between the eyes
const foundOf = ({ p, turned, box, sure }) => {
	const down = [-(p[RIGHT][1] - p[LEFT][1]), p[RIGHT][0] - p[LEFT][0]];
	const up = (q, k) => [q[0] - down[0] * k, q[1] - down[1] * k];
	const lips = [0, 1].map((k) => LIPS.reduce((s, i) => s + p[i][k], 0) / LIPS.length);
	return { left: up(p[LEFT], 0.035), right: up(p[RIGHT], 0.035), mouth: up(lips, 0.042), jaw: outline(p), eyes: EYES.map((e) => e.map((i) => up(p[i], 0.035))), brows: BROWS.map((b) => b.map((i) => up(p[i], 0.035))),
		turned, boxWide: box[2], box, sure };
};

// All faces on a picture, the best first: those that are sure before the others, large before small. box: only in this part of it
export const faces = async (img, box) => {
	const finder = await ready();
	if (!finder) return [];
	const { width: W, height: H } = img;
	const seen = [];
	if (box) {
		const [cx, cy, r] = [box[0] + box[2] / 2, box[1] + box[3] / 2, Math.max(box[2], box[3])];
		for (const more of [0.75, 1]) for (const f of look(finder, img, cx - r * more, cy - r * more, 2 * r * more, 2 * r * more)) if (!seen.some((g) => same(f, g, 0.5)) && Math.hypot(f.box[0] + f.box[2] / 2 - cx, f.box[1] + f.box[3] / 2 - cy) < r * 0.5) seen.push(f);
	} else {
		// players are small on many cards: then parts of it from nearer
		for (const parts of [1, 2, 3, 5]) {
			if ((parts === 5 && seen.length) || seen.some((f) => f.box[2] > W * 0.2)) break;
			const s = parts === 1 ? 1 : 1.4 / parts;
			for (let j = 0; j < parts; j++) {
				for (let i = 0; i < parts; i++) {
					const [w, h] = [W * s, H * s];
					const at = (n, all, size) => (parts === 1 ? 0 : ((all - size) * n) / (parts - 1));
					for (const f of look(finder, img, at(i, W, w), at(j, H, h), w, h)) if (!seen.some((g) => same(f, g, 0.5))) seen.push(f);
				}
			}
		}
	}
	return seen.map((f) => closer(finder, img, f)).sort((a, b) => Number(b.sure) - Number(a.sure) || b.near - a.near || b.box[2] - a.box[2]).map(foundOf);
};
