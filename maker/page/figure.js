// The drawing of a jersey, front and back, and of the goalie's pads: flat, but with the game's own stripes (core/jersey.js).

import { cloth } from '../core/jersey.js';

export const SIZE = [430, 330];
const MIDDLE = [112, 318];      // of the front and of the back

const css = (c, by = 1) => `rgb(${c.map((v) => Math.round(Math.min(1, v * by) * 255)).join(' ')})`;

// Fills a shape pixel by pixel: color(u, v) for the place in the box, with the box's own axes
const fill = (g, shape, origin, across, down, color) => {
	const k = g.canvas.width / SIZE[0];
	const corners = [[0, 0], [1, 0], [0, 1], [1, 1]].map(([u, v]) => [origin[0] + across[0] * u + down[0] * v, origin[1] + across[1] * u + down[1] * v]);
	const [x0, y0] = [Math.floor(Math.min(...corners.map((c) => c[0]))), Math.floor(Math.min(...corners.map((c) => c[1])))];
	const [x1, y1] = [Math.ceil(Math.max(...corners.map((c) => c[0]))), Math.ceil(Math.max(...corners.map((c) => c[1])))];
	const [w, h] = [Math.ceil((x1 - x0) * k), Math.ceil((y1 - y0) * k)];
	const art = new ImageData(w, h);
	const det = across[0] * down[1] - across[1] * down[0];
	for (let y = 0; y < h; y++) {
		for (let x = 0; x < w; x++) {
			const px = x0 + (x + 0.5) / k - origin[0];
			const py = y0 + (y + 0.5) / k - origin[1];
			const u = (px * down[1] - py * down[0]) / det;
			const v = (across[0] * py - across[1] * px) / det;
			const c = color(u, v);
			const shade = 1 - 0.16 * Math.abs(u - 0.5) ** 2 * 4;       // rounder
			const i = (y * w + x) * 4;
			for (let n = 0; n < 3; n++) art.data[i + n] = c[n] * shade * 255;
			art.data[i + 3] = 255;
		}
	}
	const sheet = new OffscreenCanvas(w, h);
	sheet.getContext('2d').putImageData(art, 0, 0);
	g.save();
	g.clip(shape);
	g.drawImage(sheet, x0, y0, w / k, h / k);
	g.restore();
	g.stroke(shape);
};

const path = (points, closed = true) => {
	const p = new Path2D();
	points.forEach((q, i) => (q.length === 2 ? (i ? p.lineTo(...q) : p.moveTo(...q)) : p.quadraticCurveTo(...q)));
	if (closed) p.closePath();
	return p;
};

// mark: the picture on the chest, or null. number and name: of the man on the back
export const drawJersey = (canvas, rules, team, side, { mark = null, number = 9, name = '' } = {}) => {
	const scale = 2;
	canvas.width = SIZE[0] * scale;
	canvas.height = SIZE[1] * scale;
	const g = canvas.getContext('2d');
	g.scale(scale, scale);
	g.lineWidth = 1.4;
	g.lineJoin = 'round';
	g.strokeStyle = '#1b2536';
	const wear = cloth(rules, team, side);
	const plain = (shape, c) => { g.fillStyle = css(c); g.fill(shape); g.stroke(shape); };
	MIDDLE.forEach((m, back) => {
		const at = (points) => points.map((q) => q.map((v, i) => (i % 2 ? v : v + m)));
		const mirror = (points) => at(points.map((q) => q.map((v, i) => (i % 2 ? v : -v))));
		// legs: pants above the socks, skates under them
		for (const turn of [at, mirror]) {
			fill(g, path(turn([[7, 240], [33, 240], [37, 268, 31, 304], [10, 304], [5, 270, 7, 240]])), turn([[5, 236]])[0], turn === at ? [32, 0] : [-32, 0], [0, 70], (u, v) => wear.sock(u, v));
			plain(path(turn([[8, 303], [31, 303], [36, 316], [35, 319], [7, 319]])), [0.11, 0.12, 0.15]);
			plain(path(turn([[1, 180], [47, 180], [44, 244], [4, 246], [1, 206]])), wear.kit.pants);
		}
		// arms behind the body; the yoke of the shoulders goes on over them
		for (const turn of [at, mirror]) {
			const left = turn === mirror;
			fill(g, path(turn([[36, 57], [57, 66, 62, 84], [84, 164], [62, 172], [38, 104]])), turn([[26, 62]])[0], turn([[38, -13]])[0].map((v, i) => (i ? v : v - m)), turn([[36, 122]])[0].map((v, i) => (i ? v : v - m)),
				(u, v) => wear.arm(left ? 1 - u : u, 0.68 + v * 1.0));
			plain(path(turn([[60, 169], [86, 161], [95, 186], [90, 200, 78, 201], [68, 200, 66, 190]])), wear.gloves);
		}
		fill(g, path(at([[-20, 50], [0, 60, 20, 50], [38, 57], [45, 70, 45, 104], [47, 204], [0, 210, -47, 204], [-45, 104], [-45, 70, -38, 57]])), [m - 47, 52], [94, 0], [0, 156], (u, v) => wear.chest(back ? 1 - u : u, -0.2 + v * 1.6, back === 1));
		// helmet and neck
		plain(path(at([[-9, 38], [9, 38], [11, 54], [0, 60, -11, 54]])), back ? wear.kit.shoulders : [0.89, 0.73, 0.62]);
		if (!back) plain(path(at([[-14, 20], [14, 20], [14, 46, 0, 48], [-14, 46, -14, 20]])), [0.89, 0.73, 0.62]);
		plain(path(at(back ? [[-19, 30], [-20, 4, 0, 4], [20, 4, 19, 30], [15, 42], [-15, 42]] : [[-18, 28], [-20, 4, 0, 4], [20, 4, 18, 28], [14, 24], [0, 20, -14, 24]])), wear.kit.helmet);
		if (!back && mark) {
			const by = Math.min(62 / mark.width, 54 / mark.height);
			g.imageSmoothingQuality = 'high';
			g.drawImage(mark, m - mark.width * by / 2, 112 - mark.height * by / 2, mark.width * by, mark.height * by);
		}
		if (back) {
			g.textAlign = 'center';
			g.fillStyle = '#f4f1e8';           // as in the game, with a dark edge
			g.strokeStyle = '#1b2536';
			g.lineWidth = 3.5;
			g.font = '700 52px "Avenir Next Condensed", "Roboto Condensed", "Arial Narrow", sans-serif';
			g.strokeText(number, m, 140);
			g.fillText(number, m, 140);
			g.font = '700 11px "Avenir Next Condensed", "Roboto Condensed", "Arial Narrow", sans-serif';
			g.lineWidth = 2;
			g.strokeText(name.toUpperCase(), m, 92, 74);
			g.fillText(name.toUpperCase(), m, 92, 74);
			g.lineWidth = 1.4;
			g.strokeStyle = '#1b2536';
		}
	});
};

// The goalie's pads and gloves with one of the jerseys
export const drawPads = (canvas, rules, team, side) => {
	const scale = 2;
	canvas.width = 150 * scale;
	canvas.height = 130 * scale;
	const g = canvas.getContext('2d');
	g.scale(canvas.width / SIZE[0], canvas.width / SIZE[0]);
	const k = SIZE[0] / 150;
	g.lineWidth = 1.4 * k;
	g.lineJoin = 'round';
	g.strokeStyle = '#1b2536';
	const wear = cloth(rules, team, side);
	for (const x of [22, 80]) {
		const pad = path([[x + 4, 8], [x + 24, 2, x + 44, 8], [x + 48, 60], [x + 46, 118], [x + 24, 128, x + 2, 118], [x, 60]].map((q) => q.map((v) => v * k)));
		fill(g, pad, [x * k, 4 * k], [48 * k, 0], [0, 120 * k], (u, v) => wear.pad(u, v));
	}
};
