// A player's face from a photo: found by itself, corrected with points, painted as the game wears it. One in a window of its own, or many at once.

import { BEARDS, CARD, EYES, HAIR, handles, headBox, LENGTHS, likeHair, make, MOUTH, moved, moveHandle, poorWhy, rowFor, SIZE, usualIn } from '../core/face.js';
import { manOfFile, putPictures } from '../core/edit.js';
import { colorsOf } from '../core/jersey.js';
import { picture, rowOf } from '../core/pack.js';
import { addSource, sweep, workOf } from '../core/work.js';
import { app, busy, change, go, say, tell } from './app.js';
import { button, h, many } from './dom.js';
import { faces, ready } from './finder.js';
import { board } from './photo.js';
import { decode, encode, pictureOf, pixels } from './pictures.js';

const LABELS = { left: 'Eye', right: 'Eye', mouth: 'Mouth', chin: 'Chin', jawL: 'Jaw', jawR: 'Jaw', earL: 'Ear', earR: 'Ear', browL1: 'Brow', browL2: 'Brow', browR1: 'Brow', browR2: 'Brow' };
const WHY = { turned: 'His head is turned too far for a face on the ice. The photo is good for the goal card.', small: 'The face is too small on this photo for the ice. The photo is good for the goal card.' };
const KEEP = 640;                      // pixels of the part of a photo that is kept

// What is known of his hair before anybody looked: from the row that he has, else from the photo unless that is a helmet
const firstStyle = (row, photo, found) => {
	const style = { beard: 'none', length: Object.keys(LENGTHS).find((l) => LENGTHS[l] === row?.locks) ?? 'short', ...(row?.hair ? { hair: row.hair } : {}) };
	if (!style.hair && !likeHair(make(photo, found, style).row.hair)) style.hair = HAIR.brown;
	return style;
};

// His head from the front, about as the game shows it
const head = (canvas, face, row, helmet) => {
	const g = canvas.getContext('2d');
	const size = canvas.width;
	const unit = size / 7.2;
	const [x, y] = [(v) => size / 2 + v * unit, (v) => size * 0.43 - v * unit];
	g.clearRect(0, 0, size, size);
	g.save();
	g.fillStyle = row.skin;
	g.beginPath();
	g.ellipse(x(0), y(-1.15), 1.95 * unit, 2.75 * unit, 0, 0, 7);
	g.fill();
	if (row.locks !== '0.0') { g.fillStyle = row.hair; for (const s of [-1, 1]) { g.beginPath(); g.ellipse(x(s * 1.9), y(-1.3), 0.42 * unit, (1 + Number(row.locks)) * unit, 0, 0, 7); g.fill(); } }
	if (face) {
		const own = new OffscreenCanvas(SIZE, SIZE);
		own.getContext('2d').putImageData(new ImageData(face, SIZE, SIZE), 0, 0);
		g.drawImage(own, x(-2.4), y(0.9), 4.8 * unit, 4.8 * unit);
	}
	// Eyes and brows of natural size: features() in view/hd/live.gdshader
	const look = (row.look ?? '').split(' ').map(Number);
	const [open, high, tilt] = [4, 5, 6].map((n) => look[n] || 0);
	const lid = 0.20 + 0.025 * open;
	const clear = (part) => { g.globalAlpha = part; };
	for (const s of [-1, 1]) {
		const at = (u, v) => [x(s * (EYES[0] + u)), y(EYES[1] + v)];
		const eye = () => { g.beginPath(); g.moveTo(...at(-0.43, 0)); g.quadraticCurveTo(...at(0, lid * 2), ...at(0.43, 0)); };
		g.save();
		eye();
		g.quadraticCurveTo(...at(0, -lid * 1.6), ...at(-0.43, 0));
		g.clip();
		clear(face ? 0.85 : 0.95);
		g.fillStyle = '#ece8e4';
		g.fillRect(x(s * EYES[0]) - unit, y(EYES[1]) - unit, 2 * unit, 2 * unit);
		g.fillStyle = '#1c1411';
		g.beginPath();
		g.arc(...at(0, 0.01), 0.16 * unit, 0, 7);
		g.fill();
		g.restore();
		clear(0.8);
		g.strokeStyle = '#1c1411';
		g.lineWidth = 0.07 * unit;
		eye();
		g.stroke();
		clear(face ? 0.78 : 0.9);
		g.strokeStyle = (face && row.brow) || row.hair;
		g.lineWidth = 0.17 * unit;
		const brow = (u) => [x(s * (0.84 + u)), y(0.01 + 0.10 * (0.84 + u) + high + (tilt - 0.05) * u - 0.10 * u * u - (face ? 0 : 0.20))];
		g.beginPath();
		g.moveTo(...brow(-0.45));
		g.quadraticCurveTo(...brow(0), ...brow(0.45));
		g.stroke();
	}
	clear(1);
	if (!face) { g.strokeStyle = '#00000055'; g.lineWidth = 0.14 * unit; g.beginPath(); g.moveTo(x(-0.45), y(MOUTH)); g.lineTo(x(0.45), y(MOUTH)); g.moveTo(x(-0.22), y(-1.8)); g.lineTo(x(0.22), y(-1.8)); g.stroke(); }
	g.fillStyle = helmet;
	g.beginPath();
	g.ellipse(x(0), y(0.1), 2.25 * unit, 2.35 * unit, 0, Math.PI, 0);
	g.fill();
	g.restore();
};

// The same for a face that is in the pack
export const headOf = (team, row, side = 112, more = {}) => {
	const canvas = h('canvas', { width: side, height: side, role: 'img', ...more });
	const helmet = `#${colorsOf(app.rules, team, 'home').helmet}`;
	const file = picture(app.pack, 'faces', row.file);
	const known = { skin: '#f0ba90', hair: '#4f3825', locks: '0.0', ...row };
	if (file) pictureOf(file, app.pack.files.get(file)).then((p) => head(canvas, p && p.width === SIZE && p.height === SIZE ? pixels(p).data : null, known, helmet));
	else head(canvas, null, known, helmet);
	return canvas;
};

// What is kept of the photo: {canvas, found in it}
const cut = (photo, found, box = headBox(found, photo.width, photo.height)) => {
	const by = Math.min(1, KEEP / Math.max(box[2], box[3]));
	const canvas = new OffscreenCanvas(Math.max(1, Math.round(box[2] * by)), Math.max(1, Math.round(box[3] * by)));
	const g = canvas.getContext('2d', { willReadFrequently: true });
	g.imageSmoothingQuality = 'high';
	g.drawImage(photo, box[0], box[1], box[2], box[3], 0, 0, canvas.width, canvas.height);
	return { canvas, found: moved(found, box[0], box[1], by) };
};

// Everything that goes into the pack: made before the change, which itself has to be at once. fresh: the photo is a new one
const baked = async (photo, found, style, card, fresh) => {
	const part = fresh ? cut(photo, found) : { canvas: photo, found: moved(found, 0, 0, 1) };
	const made = make(pixels(part.canvas), part.found, style);
	const one = async (data, [width, height]) => encode({ data, width, height });
	return { made, style, card, found: part.found, file: made.face && !card ? await one(made.face, [SIZE, SIZE]) : null, photo: await one(made.photo, CARD), source: fresh ? await encode(part.canvas, 'image/jpeg', 0.93) : null };
};
const put = (pack, team, man, it) => {
	const { key } = rowOf(pack, 'faces', team, man);
	const names = putPictures(pack, 'faces', key, { file: it.file, photo: it.photo });
	pack.faces[key] = rowFor(`${man.first} ${man.last}`.trim(), it.made.row, names.file, names.photo);
	if (it.card) pack.faces[key].none = true;       // not the face that the game has for a man of this name
	const work = workOf(pack);
	const source = it.source ? addSource(pack, 'faces', 'head.jpg', it.source) : work.faces[key].source;
	work.faces[key] = { source, found: it.found, style: it.style, ...(it.card ? { card: true } : {}) };
};

export const openFace = async (team, man, files = []) => {
	const { pack } = app;
	const name = `${man.first} ${man.last}`.trim();
	const { key, row } = rowOf(pack, 'faces', team, man);
	const work = workOf(pack).faces[key];
	let photo = null;
	let fresh = false;
	let found = null;
	let others = [];                    // all faces that were found on it
	let style = work?.style ? { ...work.style } : null;
	let card = work?.card === true;
	let part = null;                    // the head cut out of the photo, and where
	let by = 1;
	let made = null;
	let unsure = false;

	const note = h('p', { class: 'state', role: 'status' });
	const side = h('div', { class: 'controls' });
	const tools = h('div', { class: 'row' });
	const hint = h('p', { class: 'hint' });
	const big = h('canvas', { width: 260, height: 260, role: 'img', 'aria-label': `The face of ${name} in the game`, class: 'front' });
	const tiny = h('canvas', { width: 26, height: 26, role: 'img', 'aria-label': 'His face in the size of a match', class: 'tiny' });
	const goal = h('canvas', { width: CARD[0], height: CARD[1], role: 'img', 'aria-label': 'The photo on the goal card', class: 'goal' });
	const use = button('Use this face', () => keep(), { class: 'main', id: 'use-face', disabled: true });
	const choose = h('input', { type: 'file', accept: 'image/*', hidden: true, id: 'face-photo', onchange: (e) => { const [file] = e.target.files; e.target.value = ''; if (file) take(file); } });
	const helmet = `#${colorsOf(app.rules, team, 'home').helmet}`;
	let picking = null;
	const stage = board({ labels: LABELS, on: {
		point: (point, place, done) => { moveHandle(found, point, place); stage.points = handles(found); if (done) part = null; compute(); },
		box: async (box) => {
			const near = await faces(photo, box);
			others = [...near, ...others.filter((f) => !near.includes(f))];
			settle(near[0] ?? usualIn(box));
			if (!near.length) say('No face was found in the box. Drag the points to their places.');
		},
		pick: (color) => { style[picking] = color; controls(); compute(); },
	} });

	let waiting = 0;
	const compute = () => {
		cancelAnimationFrame(waiting);
		waiting = requestAnimationFrame(() => {
			use.disabled = !found;
			if (!found) { note.textContent = photo ? 'Draw a box around his face.' : 'Add a photo first.'; return; }
			if (fresh) {
				const box = part?.box ?? headBox(found, photo.width, photo.height);
				by = Math.min(1, KEEP / Math.max(box[2], box[3]));
				part ??= { box, img: pixels(cut(photo, found, box).canvas) };
				made = make(part.img, moved(found, box[0], box[1], by), style);
			} else {
				part ??= { img: pixels(photo) };
				made = make(part.img, found, style);
			}
			head(big, card ? null : made.face, made.row, helmet);
			head(tiny, card ? null : made.face, made.row, helmet);
			goal.getContext('2d').putImageData(new ImageData(made.photo, ...CARD), 0, 0);
			const poor = poorWhy(found);
			note.textContent = poor ? WHY[poor] : card ? 'He has an ordinary face on the ice, in his own colors.' : unsure ? 'Look twice: this may not be a face. Choose another one or draw a box around it.' : 'Eyes, mouth and jaw have to be where they are on the photo. On the ice the face is as small as the one on the right.';
			stage.lines = [[found.jaw, '#ffe14a'], ...found.brows.map((b) => [b.length > 5 ? [...b, b[0]] : b, '#5ce1ff'])];
			stage.draw();
		});
	};
	const settle = (f) => {
		found = { ...f, jaw: f.jaw.map((p) => [...p]), eyes: f.eyes.map((e) => e.map((p) => [...p])), brows: f.brows.map((b) => b.map((p) => [...p])) };
		unsure = f.sure === false;
		part = null;
		if (!style) { const it = cut(photo, found); style = firstStyle(row, pixels(it.canvas), it.found); }
		stage.mode = 'points';
		stage.points = handles(found);
		stage.show(headBox(found, photo.width, photo.height).map((v, i, b) => (i < 2 ? v + b[i + 2] * 0.14 : v * 0.72)));
		controls();
		compute();
	};
	const take = async (file) => {
		hint.textContent = 'Reading the photo ...';
		const pic = await decode(file.name, new Uint8Array(await file.arrayBuffer()), { most: 2400 });
		if (!pic) { controls(); tell('This picture cannot be read', file.name); return; }
		hint.textContent = (await Promise.race([ready(), new Promise((r) => setTimeout(r, 150, 'late'))])) === 'late' ? 'Getting the face finder ready. The first time it takes some seconds ...' : 'Looking for his face ...';
		await new Promise((r) => setTimeout(r, 30));
		const all = await faces(pic);
		if (!dialog.isConnected) return;
		[photo, fresh, others, found, part] = [pic, true, all, null, null];
		stage.picture = photo;
		stage.lines = [];
		if (all.length) settle(all[0]);
		else {
			stage.points = {};
			stage.mode = 'box';
			stage.show();
			controls();
			compute();
		}
	};

	const pressed = (is) => ({ 'aria-pressed': String(is) });
	const choice = (title, list, is, set) => h('div', { class: 'choice' }, h('span', {}, title), h('div', { class: 'row' }, list.map(([value, text, color]) => button([color && h('i', { class: 'dot', style: { '--c': color } }), text], () => { set(value); controls(); compute(); }, { ...pressed(is(value)), 'data-choice': `${title}:${value}` }))));
	const controls = () => {
		stage.el.hidden = !photo;
		tools.hidden = !photo;
		const nth = others.findIndex((f) => found && f.left[0] === found.left[0] && f.left[1] === found.left[1]);
		tools.replaceChildren(...(photo ? [
			button('−', () => stage.zoom(1.3), { 'aria-label': 'Show more' }), button('+', () => stage.zoom(1 / 1.3), { 'aria-label': 'Show it larger' }),
			button('Box around his face', () => { stage.show(); stage.use(stage.mode === 'box' && found ? 'points' : 'box'); controls(); }, pressed(stage.mode === 'box')),
			others.length > 1 && button(`Another face (${others.length} found)`, () => settle(others[(nth + 1) % others.length])),
			button('Another photo', () => choose.click())] : [button('Choose a photo', () => choose.click(), { class: 'main' })]).filter(Boolean));
		tools.hidden = false;
		hint.textContent = !photo ? 'A photo from the front, without a visor if possible, with the face as large as it gets. You can drop it here. It stays on your computer.'
			: stage.mode === 'box' ? 'Draw a box around his face: from ear to ear, and from the brows to the chin.'
				: stage.mode === 'pick' ? `Click on the color of his ${picking} in the photo.` : 'Drag a point that is not in its place. Drag the photo to move it, roll the wheel to come nearer.';
		const own = (what, text) => [button(text, () => { delete style[what]; controls(); compute(); }, pressed(!style[what])), button('Pick from the photo', () => { picking = what; stage.use('pick'); controls(); }, pressed(stage.mode === 'pick' && picking === what))];
		side.replaceChildren(h('div', { class: 'looks' }, big, h('div', {}, h('figure', {}, goal, h('figcaption', {}, 'Goal card')), h('figure', {}, tiny, h('figcaption', {}, 'In a match')))), note,
			...(found ? [
				h('fieldset', {}, h('legend', {}, 'Hair and beard'),
					h('p', { class: 'later' }, 'These are never guessed, as a shadow looks like a beard and a helmet hides the hair.'),
					choice('Beard', Object.keys(BEARDS).map((b) => [b, b[0].toUpperCase() + b.slice(1)]), (v) => style.beard === v, (v) => { style.beard = v; }),
					choice('Hair', Object.entries(HAIR).map(([n, c]) => [c, n[0].toUpperCase() + n.slice(1), c]), (v) => style.hair === v, (v) => { style.hair = v; }),
					h('div', { class: 'row' }, own('hair', 'As on the photo')),
					choice('Below the helmet', Object.keys(LENGTHS).map((l) => [l, l[0].toUpperCase() + l.slice(1)]), (v) => style.length === v, (v) => { style.length = v; })),
				h('details', { open: Boolean(style.skin) }, h('summary', {}, 'Skin color'), h('div', { class: 'row' }, own('skin', 'As on the photo'))),
				h('label', { class: 'tick' }, h('input', { type: 'checkbox', checked: card || Boolean(poorWhy(found)), disabled: Boolean(poorWhy(found)), id: 'card-only', onchange: (e) => { card = e.target.checked; compute(); } }), h('span', {}, 'For the goal card only', h('small', {}, 'On the ice he has an ordinary face')))] : []));
	};
	const keep = () => busy('Painting his face ...', async () => {
		const it = await baked(photo, found, style, card, fresh);
		change(`the face of ${name}`, (now) => { put(now, team, man, it); sweep(now); }, { told: `${name} has the face.` });
		dialog.close();
	});

	const dialog = h('dialog', { class: 'studio', 'data-studio': 'face' }, h('div', { class: 'head' }, h('h2', {}, `Face of ${name}`), h('small', {}, `${team.name} · number ${man.number}`)),
		h('div', { class: 'halves' }, h('div', {}, hint, stage.el, tools), side), choose, h('div', { class: 'row end' }, button('Cancel', () => dialog.close()), use));
	dialog.addEventListener('dragover', (e) => e.preventDefault());
	dialog.addEventListener('drop', (e) => { e.preventDefault(); e.stopPropagation(); const file = [...e.dataTransfer.files].find((f) => f.type.startsWith('image/')); if (file) take(file); });
	dialog.addEventListener('cancel', (e) => { if (stage.mode !== 'points' && found) { e.preventDefault(); stage.use('points'); controls(); } });
	dialog.addEventListener('close', () => dialog.remove());
	document.body.append(dialog);
	dialog.showModal();
	if (!files.length && work) {
		photo = await decode(work.source, pack.files.get(work.source));
		if (photo) { stage.picture = photo; settle(work.found); return; }
	}
	controls();
	compute();
	ready();                             // it loads while he looks for the photo
	if (files.length) take(files[0]);
};

// Hair and beard of many, as an assistant told them: those with a photo here are painted again
export const styleMany = (styles) => busy('Painting them again ...', async () => {
	const words = document.getElementById('busy').firstElementChild;
	const done = [];
	let without = 0;
	for (const [n, [team, man, style]] of styles.entries()) {
		const work = workOf(app.pack).faces[rowOf(app.pack, 'faces', team, man).key];
		const photo = work && await decode(work.source, app.pack.files.get(work.source));
		if (!photo) { without++; continue; }
		words.textContent = `Face ${n + 1} of ${styles.length} ...`;
		done.push([team.id, man.id, await baked(photo, work.found, { ...work.style, ...style }, work.card === true, false)]);
	}
	if (done.length) change(`hair and beard of ${many(done.length, 'player')}`, (pack) => { for (const [t, m, it] of done) { const team = pack.teams.find((one) => one.id === t); put(pack, team, team.men.find((one) => one.id === m), it); } });
	say(`${many(done.length, 'face')} painted again.${without ? ` ${many(without, 'player')} ${without === 1 ? 'has' : 'have'} no photo here.` : ''}`);
});

// The heads with their names, as pictures for whoever tells hair and beard
export const sheets = (men) => busy('Drawing the heads ...', async () => {
	const all = men.map(([team, man]) => [team, man, workOf(app.pack).faces[rowOf(app.pack, 'faces', team, man).key]]).filter(([, , work]) => work);
	if (!all.length) { tell('Nobody here', 'This is for players whose face was made from a photo on this page.'); return; }
	const [ACROSS, DOWN, W, H] = [6, 4, 220, 262];
	for (let page = 0; page * ACROSS * DOWN < all.length; page++) {
		const some = all.slice(page * ACROSS * DOWN, (page + 1) * ACROSS * DOWN);
		const sheet = new OffscreenCanvas(ACROSS * W, Math.ceil(some.length / ACROSS) * H);
		const g = sheet.getContext('2d');
		g.fillStyle = '#fff';
		g.fillRect(0, 0, sheet.width, sheet.height);
		g.fillStyle = '#000';
		g.font = '600 15px system-ui, sans-serif';
		g.textAlign = 'center';
		for (const [n, [team, man, work]] of some.entries()) {
			const photo = await decode(work.source, app.pack.files.get(work.source));
			const [x, y] = [(n % ACROSS) * W, Math.floor(n / ACROSS) * H];
			if (photo) { const k = Math.min((W - 12) / photo.width, (H - 38) / photo.height); g.drawImage(photo, x + (W - photo.width * k) / 2, y + 6, photo.width * k, photo.height * k); }
			g.fillText(`${man.first} ${man.last} (${team.code})`, x + W / 2, y + H - 12, W - 8);
		}
		const url = URL.createObjectURL(new Blob([await encode(sheet, 'image/jpeg', 0.9)], { type: 'image/jpeg' }));
		h('a', { href: url, download: `${app.pack.info.id || 'pack'}-heads-${page + 1}.jpg` }).click();
		setTimeout(() => URL.revokeObjectURL(url), 60000);
		await new Promise((r) => setTimeout(r, 250));     // a browser takes several files only one after another
	}
});

// Many photos, each named after its man. Those to look at are shown afterwards. styles: hair and beard that are known, as of readHair()
export const manyFaces = (files, styles = []) => busy('Getting the face finder ready ...', async () => {
	const words = document.getElementById('busy').firstElementChild;
	if (!(await ready())) return tell('One at a time here', 'This browser or this copy of the page has no face finder. Open a player, choose his photo and set the points by hand.');
	const done = [];
	const not = [];
	const doubt = new Set();
	const known = new Map(styles.map(([, man, style]) => [man.id, style]));
	let open = 0;
	for (const [n, file] of files.entries()) {
		words.textContent = `Face ${n + 1} of ${files.length} ...`;
		await new Promise((r) => setTimeout(r));
		const mine = manOfFile(app.pack, file.name);
		if (!mine) { not.push(`${file.name}: nobody, or more than one, has this name`); continue; }
		const [team, man] = mine;
		if (man.position === 'G') { not.push(`${file.name}: a goalie. He gets a mask in place of a face`); continue; }
		const photo = await decode(file.name, new Uint8Array(await file.arrayBuffer()), { most: 2400 });
		const [best] = photo ? await faces(photo) : [];
		if (!best) { not.push(`${file.name}: ${photo ? 'no face was found. Open him and set the points by hand' : 'it cannot be read'}`); continue; }
		const { key, row } = rowOf(app.pack, 'faces', team, man);
		const it = cut(photo, best);
		const style = { ...(workOf(app.pack).faces[key]?.style ?? firstStyle(row, pixels(it.canvas), it.found)), ...known.get(man.id) };
		if (!known.has(man.id)) open++;
		done.push([team.id, man.id, await baked(photo, best, style, false, true)]);
		if (!best.sure) doubt.add(man.id);
	}
	if (done.length) {
		change(many(done.length, 'face'), (pack) => {
			for (const [t, m, it] of done) { const team = pack.teams.find((one) => one.id === t); put(pack, team, team.men.find((one) => one.id === m), it); }
			sweep(pack);
		});
		app.fresh = { men: new Set(done.map(([, m]) => m)), doubt };
		go({ show: 'fresh', everybody: true });
	}
	if (not.length) tell(`${many(done.length, 'face')} made, ${not.length} not`, not.slice(0, 10).join('\n') + (not.length > 10 ? `\nand ${not.length - 10} more` : ''));
	else say(`${many(done.length, 'face')} made. Look through them${open ? `: hair and beard of ${open === done.length ? 'all' : open} are still to be chosen` : ''}.`);
	return null;
});
