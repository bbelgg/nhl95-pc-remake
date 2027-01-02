// One goalie's mask: from photos, or plain, or a helmet with a cage. Worked on in a window of its own; the pack changes once, at the end.

import { find, guessColors, linesOn, look, make, missing, offBy, pointsIn, readRecipe, rowFor, VIEWS } from '../core/mask.js';
import { colorsOf } from '../core/jersey.js';
import { putPictures } from '../core/edit.js';
import { picture, rowOf } from '../core/pack.js';
import { addSource, sweep, workOf } from '../core/work.js';
import { app, busy, change, tell } from './app.js';
import { button, h } from './dom.js';
import { board } from './photo.js';
import { decode, encode, pictureOf, pixels } from './pictures.js';

const LABELS = { brow: 'Cage, top', low: 'Cage, bottom', left: 'Cage, left end', right: 'Cage, right end', top: 'Top of the mask', west: 'Left edge', east: 'Right edge', chin: 'Chin' };
const MAY_HIDE = ['left', 'right', 'west', 'east', 'chin'];
const KINDS = { photo: 'Mask from photos', plain: 'Plain mask', helmet: 'Helmet with a cage' };

// Onto a canvas that is there, in its own size
export const paint = (canvas, img) => {
	canvas.width = img.width;
	canvas.height = img.height;
	canvas.getContext('2d').putImageData(new ImageData(img.data, img.width, img.height), 0, 0);
};
// What a goalie without a color of his own has: that of the jersey's helmet
const plainShell = (team) => `#${colorsOf(app.rules, team, 'home').helmet}`;
// The mask of a row in the pack from the front, as a canvas that fills itself
export const portrait = (team, row, r = 56, more = {}) => {
	const canvas = h('canvas', { width: 2 * r, height: 2 * r, role: 'img', ...more });
	const draw = (flat) => paint(canvas, look(flat, row.shell ?? plainShell(team), row.cage ?? '#ccd9eb', 'front', r));
	const file = picture(app.pack, 'masks', row.file);
	if (file) pictureOf(file, app.pack.files.get(file)).then((p) => draw(p && p.width === 256 ? pixels(p) : null));
	else draw(null);
	return canvas;
};

// files: photos that were dropped on him already
export const openMask = async (team, man, files = []) => {
	const { pack } = app;
	const name = `${man.first} ${man.last}`.trim();
	const { key, row } = rowOf(pack, 'masks', team, man);
	const made = picture(pack, 'masks', row?.file);
	const it = readRecipe(workOf(pack).masks[key] ?? row ?? {});
	it.shell ??= plainShell(team);
	it.cage ??= '#ccd9eb';
	const wasPlain = Boolean(row) && !made;
	let kind = it.shape === 'helmet' ? 'helmet' : it.photos.length || files.length || !wasPlain ? 'photo' : 'plain';
	let ofJersey = kind === 'helmet' && Boolean(row) && !row.shell;       // the helmet in the color of each jersey's
	let at = 0;
	let adding = null;                  // the color that the next pick is an example of, '' for a new one
	let flat = null;
	let wrong = null;
	for (const p of it.photos) if (p.source) { p.picture = await decode(p.source, pack.files.get(p.source), { most: 1600 }); if (p.picture) p.img = pixels(p.picture); }
	// one whose photo is gone is of no use, but its points are kept until another photo is chosen
	const withPhoto = () => it.photos.filter((p) => p.img);

	const views = Object.fromEntries(Object.keys(VIEWS).map((view) => [view, h('canvas', { role: 'img', 'aria-label': `The mask from ${view === 'above' || view === 'behind' ? view : `the ${view}`}`, class: view })]));
	const tiny = h('canvas', { role: 'img', 'aria-label': 'The mask in the size of a match', class: 'tiny' });
	const note = h('p', { class: 'state', role: 'status' });
	const side = h('div', { class: 'controls' });
	const tabs = h('div', { class: 'row tabs' });
	const tools = h('div', { class: 'row' });
	const hint = h('p', { class: 'hint' });
	const left = h('div', {});
	const use = button('Use this mask', () => keep(), { class: 'main', id: 'use-mask', disabled: true });
	const choose = h('input', { type: 'file', accept: 'image/*', multiple: true, hidden: true, id: 'mask-photo', onchange: (e) => { const list = [...e.target.files]; e.target.value = ''; add(list); } });
	const stage = board({ labels: LABELS, on: {
		point: (point, place, done) => { it.photos[at].points[point] = place.map((v) => Math.round(v * 10) / 10); compute(done ? 2 : 1); },
		box: (box) => {
			const p = it.photos[at];
			p.points = pointsIn(box);
			stage.points = p.points;
			stage.show(box);
			if (!Object.keys(it.colors).length) guess();
			compute(2);
			controls();
		},
		area: (points) => {
			const p = it.photos[at];
			if (stage.around) p.outline = points;
			else (p.skip ??= []).push(points);
			compute(2);
			controls();
		},
		pick: (color) => {
			if (adding && it.colors[adding]) it.colors[adding].push(color);
			else it.colors[color] = [...(it.colors[color] ?? []), color];
			adding = null;
			compute(2);
			controls();
		},
	} });

	const guess = () => {
		const found = guessColors({ photos: withPhoto() });
		if (found) { it.colors = found.colors; it.shell = found.shell; }
	};
	const shellNow = () => (kind === 'helmet' && ofJersey ? plainShell(team) : it.shell);
	const show = () => {
		const of = kind === 'photo' ? flat : null;
		for (const [view, canvas] of Object.entries(views)) paint(canvas, look(of, shellNow(), it.cage, view, view === 'front' ? 130 : 56));
		paint(tiny, look(of, shellNow(), it.cage, 'front', 20));
	};
	let waiting = 0;
	const compute = (fine) => {
		cancelAnimationFrame(waiting);
		waiting = requestAnimationFrame(() => {
			flat = null;
			wrong = null;
			if (kind === 'photo') {
				const p = it.photos[at];
				const found = p?.img && find(p.points);
				if (p?.img) {
					const lines = found && linesOn(found);
					stage.lines = lines ? [[lines.cage, '#ffe14a'], [lines.middle, '#5ce1ff']] : [];
					stage.areas = [...(p.outline ? [{ points: p.outline }] : []), ...(p.skip ?? []).map((points) => ({ points, out: true }))];
					stage.draw();
				}
				const marked = withPhoto().filter((one) => !missing(one.points).length);
				const result = marked.length ? make({ ...it, photos: marked }, fine) : { wrong: 'points' };
				if (result.image) flat = result.image;
				else wrong = result.wrong;
				note.textContent = !withPhoto().length ? 'Add a photo of the mask first.' : wrong === 'points' ? 'Draw the box around the mask first.' : wrong === 'colors' ? 'Pick the colors of the mask.'
					: found && offBy(found) > 1 / 6 ? 'The points do not fit together. The yellow ring has to lie on the cage: move "Cage, top" and "Cage, bottom" first. With a turned head they are on the middle bar of the cage.' : 'The yellow ring has to lie on the cage, the blue line on the middle of the mask.';
			} else {
				note.textContent = kind === 'helmet' ? 'A player\'s helmet with a cage before it, as some goalies wore until the 1990s.' : 'A mask in one color.';
			}
			use.disabled = kind === 'photo' && !flat;
			show();
		});
	};

	const add = async (list) => {
		for (const file of list) {
			if (it.photos.length >= 4 && !it.photos.some((p) => !p.img)) { tell('That is enough', 'One photo from the front and one or two from the sides are enough.'); break; }
			const bytes = new Uint8Array(await file.arrayBuffer());
			const pic = await decode(file.name, bytes, { most: 1600 });
			if (!pic) { tell('This picture cannot be read', file.name); continue; }
			// a photo that the recipe had and that was not here
			const lost = it.photos.findIndex((p) => !p.img && (!p.file || p.file.split('/').pop().toLowerCase() === file.name.toLowerCase()));
			const p = lost >= 0 ? it.photos[lost] : { points: {}, skip: [], blur: Math.max(pic.width, pic.height) < 400 ? 1 : 2 };
			Object.assign(p, { picture: pic, img: pixels(pic), fresh: { name: file.name, bytes } });
			if (lost < 0) it.photos.push(p);
			at = it.photos.indexOf(p);
		}
		turnTo(at);
	};
	const turnTo = (n) => {
		at = Math.min(n, Math.max(0, it.photos.length - 1));
		const p = it.photos[at];
		stage.picture = p?.picture ?? null;
		stage.points = p?.points ?? {};
		stage.lines = [];
		stage.areas = [];
		if (p?.img) {
			const marked = !missing(p.points).length;
			stage.mode = marked ? 'points' : 'box';
			const xs = Object.values(p.points).map((q) => q[0]);
			const ys = Object.values(p.points).map((q) => q[1]);
			stage.show(marked ? [Math.min(...xs), Math.min(...ys), Math.max(...xs) - Math.min(...xs), Math.max(...ys) - Math.min(...ys)] : null);
		}
		controls();
		compute(2);
	};
	const begin = (mode, more = {}) => { Object.assign(stage, more); stage.use(stage.mode === mode ? 'points' : mode); controls(); };

	const colorRow = (paint) => h('div', { class: 'paint', 'data-paint': paint },
		h('input', { type: 'color', value: paint, 'aria-label': 'Color on the mask', onchange: (e) => {
			const entries = Object.entries(it.colors);
			it.colors = {};
			for (const [c, seen] of entries) { const to = c === paint ? e.target.value : c; it.colors[to] = [...(it.colors[to] ?? []), ...seen]; }
			if (it.shell === paint) it.shell = e.target.value;
			controls();
			compute(2);
		} }),
		h('div', { class: 'examples' }, it.colors[paint].map((c, i) => h('button', { type: 'button', style: { '--c': c }, title: 'As the photo shows it. Click to leave it out', 'aria-label': `Example ${c}: leave it out`, disabled: it.colors[paint].length === 1, onclick: () => { it.colors[paint].splice(i, 1); controls(); compute(2); } })),
			button('+', () => { adding = paint; begin('pick'); }, { class: 'small', title: 'Another example from the photo: the same color in light or in shadow', 'aria-label': 'Another example from the photo', 'aria-pressed': String(stage.mode === 'pick' && adding === paint) })),
		button('Remove', () => { delete it.colors[paint]; controls(); compute(2); }, { class: 'small danger', 'aria-label': `Remove the color ${paint}` }));
	const field = (what, text, more = {}) => h('label', { class: 'labelled' }, h('span', {}, text), h('input', { type: 'text', value: it[what] ?? '', maxlength: 200, onchange: (e) => { it[what] = e.target.value.trim(); if (!it[what]) delete it[what]; }, ...more }));
	const plain = (what, text) => h('label', { class: 'paint' }, h('input', { type: 'color', value: it[what], 'data-color': what, onchange: (e) => { it[what] = e.target.value; compute(2); } }), h('span', {}, text));

	const controls = () => {
		const p = it.photos[at];
		const photo = kind === 'photo';
		left.hidden = !photo;
		tabs.replaceChildren(...it.photos.map((one, i) => button(`Photo ${i + 1}${one.img ? '' : ' (not here)'}`, () => turnTo(i), { 'aria-pressed': String(i === at) })), button(it.photos.length ? 'Add another' : 'Choose a photo', () => choose.click(), it.photos.length ? {} : { class: 'main' }));
		stage.el.hidden = !p?.img;
		const marked = p?.img && !missing(p.points).length;
		tools.hidden = !p?.img;
		tools.replaceChildren(...(p?.img ? [
			button('−', () => stage.zoom(1.3), { 'aria-label': 'Show more' }), button('+', () => stage.zoom(1 / 1.3), { 'aria-label': 'Show it larger' }),
			button(marked ? 'Box again' : 'Draw the box', () => { stage.show(); begin('box'); }, { 'aria-pressed': String(stage.mode === 'box') }),
			marked && button('Draw around the mask', () => begin('area', { around: true }), { 'aria-pressed': String(stage.mode === 'area' && stage.around), 'data-tool': 'around' }),
			marked && button('Leave a part out', () => begin('area', { around: false }), { 'aria-pressed': String(stage.mode === 'area' && !stage.around), 'data-tool': 'skip' }),
			stage.mode === 'area' && button('Done', () => { stage.close(); controls(); }, { class: 'main' }),
			(p.outline || p.skip?.length) && stage.mode !== 'area' && button('Clear the areas', () => { delete p.outline; p.skip = []; controls(); compute(2); }),
			button('Remove the photo', () => { it.photos.splice(at, 1); turnTo(0); }, { class: 'danger' })] : []).filter(Boolean));
		hint.textContent = !p ? 'One photo from the front is enough; one from the side helps. The forehead and the top matter most. You can also drop photos here.'
			: !p.img ? `The photo ${p.file ?? ''} is not here. Choose it, and the points are as they were.`
				: stage.mode === 'box' ? 'Draw a box around the mask: from its left edge to its right edge, and from its top to the chin.'
					: stage.mode === 'area' ? (stage.around ? 'Click around the mask, corner by corner, so that nothing behind it gets onto it.' : 'Click around what is not the mask, such as a stick before it.')
						: stage.mode === 'pick' ? 'Click on the color in the photo.' : 'Drag the points to their places. Drag the photo to move it, roll the wheel to come nearer.';
		side.replaceChildren(
			h('div', { class: 'row tabs kinds' }, Object.entries(KINDS).map(([id, text]) => button(text, () => { kind = id; if (stage.mode !== 'box') stage.mode = 'points'; controls(); compute(2); }, { 'aria-pressed': String(kind === id), 'data-kind': id }))),
			h('div', { class: 'looks' }, views.front, h('div', {}, ...['above', 'left', 'right', 'behind'].map((v) => views[v]), h('figure', {}, tiny, h('figcaption', {}, 'In a match')))),
			note,
			...(photo ? [marked && h('fieldset', {}, h('legend', {}, 'Colors of the mask'), ...Object.keys(it.colors).map(colorRow),
				h('div', { class: 'row' }, button('Add a color', () => { adding = ''; begin('pick'); }, { 'aria-pressed': String(stage.mode === 'pick' && adding === '') }), button('Guess again', () => { guess(); controls(); compute(2); })),
				plain('shell', 'Where no photo shows the mask'), plain('cage', 'The cage')),
			marked && h('details', {}, h('summary', {}, 'Hidden on this photo, and noise'),
				MAY_HIDE.map((point) => h('label', { class: 'tick' }, h('input', { type: 'checkbox', checked: !p.points[point], 'data-hide': point, onchange: (e) => hide(p, point, e.target.checked) }), h('span', {}, LABELS[point]))),
				h('label', { class: 'labelled' }, h('span', {}, 'Noise: pixels taken as one'), h('input', { type: 'number', min: 1, max: 12, step: 1, value: p.blur, class: 'short', onchange: (e) => { p.blur = Math.min(12, Math.max(1, Number(e.target.value) || 1)); compute(2); } }))),
			h('details', { open: Boolean(it.season || it.from) }, h('summary', {}, 'Where the photos are from'), field('season', 'Season', { placeholder: '1994-95' }), field('from', 'Photo', { placeholder: 'A card, a page, your own photo' }), field('license', 'License or owner'))]
				: [h('fieldset', {}, h('legend', {}, 'Colors'),
					kind === 'helmet' && h('label', { class: 'tick' }, h('input', { type: 'checkbox', checked: ofJersey, id: 'of-jersey', onchange: (e) => { ofJersey = e.target.checked; controls(); compute(2); } }), h('span', {}, 'The color of each jersey\'s helmet')),
					!(kind === 'helmet' && ofJersey) && plain('shell', kind === 'helmet' ? 'The helmet' : 'The mask'), plain('cage', 'The cage'))]).filter(Boolean));
	};
	const hide = (p, point, hidden) => {
		if (hidden) {
			const less = { ...p.points };
			delete less[point];
			if (missing(less).length) tell('One of the two has to show', 'One end of the cage and one edge of the mask are needed.');
			else p.points = less;
		} else {
			// back to where the model has it, or beside the others
			const box = [Math.min(...Object.values(p.points).map((q) => q[0])), p.points.top[1], 0, 0];
			box[2] = Math.max(...Object.values(p.points).map((q) => q[0])) - box[0];
			box[3] = (p.points.low[1] - p.points.top[1]) / 0.76;
			p.points[point] = point === 'chin' ? [p.points.low[0], box[1] + box[3]] : pointsIn(box)[point];
		}
		stage.points = p.points;
		controls();
		compute(2);
	};

	const keep = () => busy('Making the mask ...', async () => {
		const photos = withPhoto().filter((p) => !missing(p.points).length);
		const recipe = { ...it, shape: kind === 'helmet' ? 'helmet' : 'mask' };
		if (kind === 'helmet' && ofJersey) delete recipe.shell;
		const png = kind === 'photo' ? await encode(make({ ...it, photos }, 3).image) : null;
		change(`the mask of ${name}`, (now) => {
			now.masks ??= {};
			const { file } = putPictures(now, 'masks', key, { file: png });
			now.masks[key] = rowFor(recipe, file);
			const work = workOf(now);
			work.masks[key] = { ...rowFor(recipe), ...(kind === 'photo' ? { colors: it.colors, photos: photos.map(({ picture: _, img, fresh, source, ...rest }) => ({ ...rest, source: fresh ? addSource(now, 'masks', fresh.name, fresh.bytes) : source })) } : {}) };
			sweep(now);
		}, { told: `${name} has the mask.` });
		dialog.close();
	});

	left.append(tabs, hint, stage.el, tools);
	const dialog = h('dialog', { class: 'studio', 'data-studio': 'mask' }, h('div', { class: 'head' }, h('h2', {}, `Mask of ${name}`), h('small', {}, `${team.name} · number ${man.number}`)),
		h('div', { class: 'halves' }, left, side), choose, h('div', { class: 'row end' }, button('Cancel', () => dialog.close()), use));
	dialog.addEventListener('dragover', (e) => e.preventDefault());
	dialog.addEventListener('drop', (e) => { e.preventDefault(); e.stopPropagation(); const list = [...e.dataTransfer.files].filter((f) => f.type.startsWith('image/')); if (list.length) { kind = 'photo'; add(list); } });
	// an area that is being drawn is given up first
	dialog.addEventListener('cancel', (e) => { if (stage.mode !== 'points' && kind === 'photo' && Object.keys(stage.points).length) { e.preventDefault(); adding = null; stage.use('points'); controls(); } });
	dialog.addEventListener('close', () => dialog.remove());
	document.body.append(dialog);
	turnTo(0);
	dialog.showModal();
	if (files.length) await add(files);
};
