// A photo to mark things on: a box, points to drag, areas to draw around, a color to pick. Masks and faces use it.
// Everything is in pixels of the photo. A point is a button: the arrow keys move it by a pixel, with Shift by ten.

import { h } from './dom.js';

const SIDE = 900;                      // pixels of the canvas

// labels: {name: text} of the points. on: {point(name, [x, y], done), box([x, y, w, h]), area([[x, y]...]), pick('#rrggbb')}
export const board = ({ labels, on }) => {
	const canvas = h('canvas', { width: SIDE, height: SIDE });
	const pins = h('div', { class: 'pins' });
	const el = h('div', { class: 'board' }, canvas, pins);
	const it = { el, picture: null, view: [0, 0, 1], points: {}, areas: [], lines: [], mode: 'points', drawing: [] };

	const toPhoto = (e) => {
		const box = canvas.getBoundingClientRect();
		return [it.view[0] + ((e.clientX - box.left) / box.width) * it.view[2], it.view[1] + ((e.clientY - box.top) / box.height) * it.view[2]];
	};
	const inPhoto = ([x, y]) => [Math.min(it.picture.width - 1, Math.max(0, x)), Math.min(it.picture.height - 1, Math.max(0, y))];
	const toCanvas = ([x, y]) => [((x - it.view[0]) / it.view[2]) * SIDE, ((y - it.view[1]) / it.view[2]) * SIDE];

	const path = (g, list, close) => {
		let pen = false;
		g.beginPath();
		for (const p of list) {
			if (!p) { pen = false; continue; }
			const [x, y] = toCanvas(p);
			if (pen) g.lineTo(x, y);
			else g.moveTo(x, y);
			pen = true;
		}
		if (close) g.closePath();
	};
	it.draw = () => {
		const g = canvas.getContext('2d');
		g.fillStyle = '#22314a';
		g.fillRect(0, 0, SIDE, SIDE);
		if (!it.picture) return;
		const scale = SIDE / it.view[2];
		g.imageSmoothingEnabled = scale < 6;
		g.drawImage(it.picture, -it.view[0] * scale, -it.view[1] * scale, it.picture.width * scale, it.picture.height * scale);
		const stroke = (color, wide) => { g.lineWidth = wide + 3; g.strokeStyle = '#0b1a3499'; g.stroke(); g.lineWidth = wide; g.strokeStyle = color; g.stroke(); };
		for (const [list, color] of it.lines) { path(g, list); stroke(color, 2.5); }
		for (const { points, out } of it.areas) {
			path(g, points, true);
			if (out) { g.fillStyle = '#c8192f66'; g.fill(); }
			stroke(out ? '#ff6b7d' : '#fff', 2.5);
		}
		if (it.drawing.length) {
			path(g, it.drawing, it.mode === 'box');
			stroke('#ffb924', 3);
			if (it.mode === 'area') for (const p of it.drawing) { const [x, y] = toCanvas(p); g.fillStyle = '#ffb924'; g.fillRect(x - 5, y - 5, 10, 10); }
		}
		el.dataset.mode = it.mode;
		for (const pin of pins.children) {
			const p = it.points[pin.dataset.point];
			pin.hidden = !p || it.mode !== 'points';
			if (!p) continue;
			const [x, y] = toCanvas(p);
			pin.style.left = `${(x / SIDE) * 100}%`;
			pin.style.top = `${(y / SIDE) * 100}%`;
			pin.classList.toggle('away', x < 0 || y < 0 || x > SIDE || y > SIDE);
		}
	};

	// the whole photo, or the part around a box
	it.show = (box) => {
		const { width, height } = it.picture;
		const size = box ? Math.max(box[2], box[3], 8) * 1.35 : Math.max(width, height);
		it.view = box ? [box[0] + box[2] / 2 - size / 2, box[1] + box[3] / 2 - size / 2, size] : [(width - size) / 2, (height - size) / 2, size];
		it.draw();
	};
	it.zoom = (by, at = [it.view[0] + it.view[2] / 2, it.view[1] + it.view[2] / 2]) => {
		const size = Math.min(Math.max(it.picture.width, it.picture.height) * 1.5, Math.max(12, it.view[2] * by));
		const k = size / it.view[2];
		it.view = [at[0] - (at[0] - it.view[0]) * k, at[1] - (at[1] - it.view[1]) * k, size];
		it.draw();
	};
	it.use = (mode) => { it.mode = mode; it.drawing = []; it.draw(); };
	// what was drawn so far is an area now
	it.close = () => { const list = it.drawing; it.use('points'); if (list.length > 2) on.area?.(list); };

	// the average of the nine pixels around it: one alone may be a dot of print
	const color = ([x, y]) => {
		const g = it.picture.getContext('2d');
		const { data } = g.getImageData(Math.max(0, Math.round(x) - 1), Math.max(0, Math.round(y) - 1), 3, 3);
		const c = [0, 1, 2].map((k) => { let sum = 0; for (let i = 0; i < 9; i++) sum += data[i * 4 + k]; return Math.round(sum / 9); });
		return '#' + c.map((v) => v.toString(16).padStart(2, '0')).join('');
	};

	const follow = (e, move, up) => {
		e.target.setPointerCapture(e.pointerId);
		const stop = (last) => {
			e.target.removeEventListener('pointermove', move);
			e.target.removeEventListener('pointerup', stop);
			e.target.removeEventListener('pointercancel', stop);
			up?.(last);
		};
		e.target.addEventListener('pointermove', move);
		e.target.addEventListener('pointerup', stop);
		e.target.addEventListener('pointercancel', stop);
	};

	canvas.addEventListener('pointerdown', (e) => {
		if (!it.picture || e.button) return;
		e.preventDefault();
		const from = toPhoto(e);
		if (it.mode === 'box') {
			const start = inPhoto(from);
			let end = start;
			follow(e, (m) => { end = inPhoto(toPhoto(m)); it.drawing = [start, [end[0], start[1]], end, [start[0], end[1]]]; it.draw(); }, () => {
				const box = [Math.min(start[0], end[0]), Math.min(start[1], end[1]), Math.abs(end[0] - start[0]), Math.abs(end[1] - start[1])];
				it.drawing = [];
				if (box[2] < 8 || box[3] < 8) { it.draw(); return; }
				it.use('points');
				on.box?.(box);
			});
		} else if (it.mode === 'area') {
			const p = inPhoto(from);
			const first = it.drawing[0] && toCanvas(it.drawing[0]);
			const here = toCanvas(p);
			if (it.drawing.length > 2 && Math.hypot(here[0] - first[0], here[1] - first[1]) < 22) { it.close(); return; }
			it.drawing.push(p.map(Math.round));
			it.draw();
		} else if (it.mode === 'pick') {
			const c = color(inPhoto(from));
			it.use('points');
			on.pick?.(c);
		} else {
			const [x, y] = it.view;
			const scale = it.view[2] / canvas.getBoundingClientRect().width;
			follow(e, (m) => { it.view = [x - (m.clientX - e.clientX) * scale, y - (m.clientY - e.clientY) * scale, it.view[2]]; it.draw(); });
		}
	});
	canvas.addEventListener('wheel', (e) => {
		if (!it.picture) return;
		e.preventDefault();
		it.zoom(Math.exp(Math.max(-60, Math.min(60, e.deltaY)) / 250), toPhoto(e));
	}, { passive: false });

	for (const [name, text] of Object.entries(labels)) {
		const pin = h('button', { type: 'button', class: 'pin', 'data-point': name, 'aria-label': `${text}. Arrow keys move it.` }, h('span', {}, text));
		pin.addEventListener('pointerdown', (e) => {
			if (e.button) return;
			e.preventDefault();
			pin.focus();
			const at = it.points[name];
			const from = toPhoto(e);
			const put = (m) => { const to = toPhoto(m); return inPhoto([at[0] + to[0] - from[0], at[1] + to[1] - from[1]]); };
			pin.classList.add('held');
			follow(e, (m) => { it.points[name] = put(m); it.draw(); on.point?.(name, it.points[name], false); }, () => { pin.classList.remove('held'); on.point?.(name, it.points[name], true); });
		});
		pin.addEventListener('keydown', (e) => {
			const way = { ArrowLeft: [-1, 0], ArrowRight: [1, 0], ArrowUp: [0, -1], ArrowDown: [0, 1] }[e.key];
			if (!way) return;
			e.preventDefault();
			const by = e.shiftKey ? 10 : 1;
			it.points[name] = inPhoto([it.points[name][0] + way[0] * by, it.points[name][1] + way[1] * by]);
			it.draw();
			on.point?.(name, it.points[name], true);
		});
		pins.append(pin);
	}
	return it;
};
