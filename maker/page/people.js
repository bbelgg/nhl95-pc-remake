// Faces and masks: what each man has, and a bad one away with one click.

import { dropPicture, facesUnder, readHair } from '../core/edit.js';
import { picture, rowOf } from '../core/pack.js';
import { overall } from '../core/rules.js';
import { workOf } from '../core/work.js';
import { app, ask, change, go, team as current, tell } from './app.js';
import { address, button, h, many, size } from './dom.js';
import { headOf, manyFaces, openFace, sheets, styleMany } from './faces.js';
import { openMask, portrait } from './masks.js';
import { copy, facePrompt, hairPrompt } from './prompts.js';
import { side } from './teams.js';

const SHOW = [['all', 'Everybody'], ['goalies', 'Goalies'], ['with', 'With a picture'], ['removed', 'Removed'], ['without', 'Without']];

const show = (kind, name, alt) => {
	const file = picture(app.pack, kind, name);
	return file ? h('img', { src: address(file, app.pack.files.get(file)), alt, loading: 'lazy' }) : null;
};

// {row, state: with, card (only on the goal card), removed or without}
const has = (team, man) => {
	const kind = man.position === 'G' ? 'masks' : 'faces';
	const { row } = rowOf(app.pack, kind, team, man);
	if (!row) return { kind, row, state: 'without' };
	if (row.none) return { kind, row, state: row.photo ? 'card' : 'removed' };
	return { kind, row, state: picture(app.pack, kind, row.file) || row.shape === 'helmet' || (kind === 'masks' && row.shell) ? 'with' : picture(app.pack, kind, row.photo) ? 'card' : 'without' };
};

const says = (kind, state) => (app.pack.looks && state === 'without' ? 'As before' : SAYS[kind][state]);
const SAYS = { faces: { with: 'Face on the ice and on the goal card', card: 'Photo on the goal card only', removed: 'Removed: an ordinary face', without: 'An ordinary face' },
	masks: { with: 'Mask of his own', removed: 'A mask in the team\'s colors', without: 'A mask in the team\'s colors' } };

const make = (team, m, files) => (m.position === 'G' ? openMask : openFace)(team, m, files);

const man = (team, m) => {
	const { kind, row, state } = has(team, m);
	const name = `${m.first} ${m.last}`.trim();
	const pictures = kind === 'faces' ? [show('faces', row?.photo, `Photo of ${name}`), state === 'with' && headOf(team, row, 112, { 'aria-label': `Face of ${name}` })] : [state === 'with' && portrait(team, row, 56, { 'aria-label': `Mask of ${name}` })];
	const shown = state !== 'removed' && state !== 'without';
	const card = h('article', { class: `person ${state}`, 'data-man': name },
		h('div', { class: `pictures ${kind}` }, shown && pictures.some(Boolean) ? pictures : h('span', { class: 'none', 'aria-hidden': 'true' }, String(m.number))),
		h('h3', {}, name), h('p', {}, `${team.code} ${m.position} · ${app.pack.looks ? `number ${m.number}` : overall(app.rules, m)} · ${app.fresh?.doubt.has(m.id) ? 'Look twice, this may be no face · ' : ''}${kind === 'masks' && row?.shape === 'helmet' ? 'A helmet with a cage' : says(kind, state)}`),
		h('div', { class: 'row' },
			button(shown ? 'Change' : kind === 'masks' ? 'Make a mask' : 'Make a face', () => make(team, m), { 'data-make': name, 'aria-label': `${shown ? 'Change' : 'Make'} the ${kind.slice(0, -1)} of ${name}` }),
			shown && button('Remove', () => change(`removing the ${kind.slice(0, -1)} of ${name}`, (pack) => dropPicture(pack, kind, team, m), { told: `The ${kind.slice(0, -1)} of ${name} is removed.` }), { class: 'danger', 'aria-label': `Remove the ${kind.slice(0, -1)} of ${name}` }),
			state === 'with' && kind === 'faces' && row.photo && button('Goal card only', () => change(`${name}: goal card only`, (pack) => dropPicture(pack, kind, team, m, true), { told: `${name} has an ordinary face on the ice now.` }))));
	// photos dropped on him
	card.addEventListener('dragover', (e) => { e.preventDefault(); card.classList.add('over'); });
	card.addEventListener('dragleave', () => card.classList.remove('over'));
	card.addEventListener('drop', (e) => { const list = [...e.dataTransfer.files].filter((f) => f.type.startsWith('image/')); if (!list.length) return; e.preventDefault(); e.stopPropagation(); card.classList.remove('over'); if (list.length > 1 && kind === 'faces') manyFaces(list); else make(team, m, list); });
	return card;
};

const bytesOf = (kind, rows) => [...new Set(rows.flatMap((row) => [row?.file, row?.photo].map((name) => picture(app.pack, kind, name))))].filter(Boolean).reduce((n, name) => n + app.pack.files.get(name).length, 0);

// A pack made smaller: the faces of the lesser players go
const thin = () => {
	const level = app.view.level ?? 65;
	const found = facesUnder(app.rules, app.pack, level);
	const bytes = bytesOf('faces', found.map(([team, m]) => rowOf(app.pack, 'faces', team, m).row));
	return h('section', { class: 'card' }, h('h2', {}, 'Make the pack smaller'), h('div', { class: 'row' }, 'Remove the faces of players whose overall is under',
		h('input', { type: 'number', min: 25, max: 100, value: level, 'aria-label': 'Overall', class: 'short', onchange: (e) => go({ level: Number(e.target.value) }) }),
		button(found.length ? `Remove ${many(found.length, 'face')}, ${size(bytes)}` : 'Nobody with a face is under it', () => change(`removing ${many(found.length, 'face')}`, (pack) => {
			for (const [team, m] of found) dropPicture(pack, 'faces', team, m);
		}, { told: `${many(found.length, 'face')} removed.` }), { disabled: !found.length, class: 'danger', id: 'thin' })));
};

const copier = (text) => button('Copy the question', async (e) => { e.target.textContent = await copy(text()) ? 'Copied' : 'This browser does not allow copying'; });
const SAMPLE = 'Sten Thornfield,brown,short,full';
const linesField = (value = '') => h('textarea', { name: 'text', rows: 4, id: 'hair-answer', placeholder: SAMPLE, 'aria-label': 'The lines of hair and beard', value });
const noLine = (text) => (text.trim() && !readHair(app.pack, text).styles.length ? `There is no line like "${SAMPLE}" with a player of this pack.` : '');
const skatersHere = () => (app.view.everybody ? app.pack.teams : [current()]).flatMap((t) => t.men.map((m) => [t, m])).filter(([, m]) => m.position !== 'G');

// What an assistant told of hair and beard, for the photos that come next
let told = { id: '', text: '' };
const toldHere = () => (told.id === app.pack.info.id ? told.text : '');
const takePhotos = (files) => manyFaces(files, readHair(app.pack, toldHere()).styles);

// Photos with an assistant's help, from the question to the faces
const findPhotos = async (choose) => {
	const all = skatersHere().filter(([t, m]) => has(t, m).state === 'without');
	const lack = all.slice(0, 20);
	const got = await ask(`Find photos for ${many(lack.length, 'player')}`, [
		all.length > lack.length && h('p', {}, `${all.length} are without a face. These are the first 20: come back here for the others.`),
		h('ol', { class: 'steps' },
			h('li', {}, 'Copy the question. It has the names of the players in it.', h('div', { class: 'row' }, copier(() => facePrompt(app.pack, lack)))),
			h('li', {}, 'Paste it into an AI assistant that can search the web, such as ChatGPT or Claude. It answers with links to photos.'),
			h('li', {}, 'Save each photo under the name of its player, such as Sten Thornfield.jpg.'),
			h('li', {}, 'The answer ends with a line for each player about his hair and beard. Copy those lines here. Without them everybody gets short hair and no beard.', linesField(toldHere())),
			h('li', {}, 'Choose all the photos at once. The page makes the faces.')),
	], 'Choose the photos', ({ text }) => noLine(text));
	if (!got) return;
	told = { id: app.pack.info.id, text: got.text };
	choose();
};

// The same for faces that are made already, from their heads
const hairAndBeard = async () => {
	const fromPhotos = ([t, m]) => workOf(app.pack).faces[rowOf(app.pack, 'faces', t, m).key];
	const here = (app.fresh ? app.pack.teams.flatMap((t) => t.men.filter((m) => app.fresh.men.has(m.id)).map((m) => [t, m])) : skatersHere()).filter(fromPhotos);
	const values = await ask(`Hair and beard of ${many(here.length, 'player')}`, [
		h('p', {}, 'For one player it is quicker to choose Change at his face. For many, an AI assistant can look at their photos:'),
		h('ol', { class: 'steps' },
			h('li', {}, 'Save the heads: pictures with the faces and their names.', h('div', { class: 'row' }, button('Save the heads', () => sheets(here)))),
			h('li', {}, 'Copy the question.', h('div', { class: 'row' }, copier(hairPrompt))),
			h('li', {}, 'Give both to an assistant that can look at pictures, such as ChatGPT or Claude.'),
			h('li', {}, 'Paste its answer here.', linesField())),
	], 'Use the answer', ({ text }) => (text.trim() ? noLine(text) : 'Paste the answer first.'));
	if (!values) return;
	const { styles, odd } = readHair(app.pack, values.text);
	await styleMany(styles);
	if (odd.length) tell(`${many(odd.length, 'line')} not understood`, odd.slice(0, 10).join('\n'));
};

export default {
	// photos dropped beside a man find theirs by their names
	drop: takePhotos,
	render() {
		const { pack, view } = app;
		const team = current();
		if (!team) return [h('h1', {}, 'Faces and masks'), h('p', {}, 'Add a team first.')];
		const which = view.show === 'fresh' && !app.fresh ? 'all' : view.show ?? 'all';
		const count = (t) => t.men.filter((m) => ['with', 'card'].includes(has(t, m).state)).length;
		const teams = view.everybody ? pack.teams : [team];
		const men = teams.flatMap((t) => t.men.map((m) => [t, m])).filter(([t, m]) => {
			if (which === 'goalies') return m.position === 'G';
			if (which === 'fresh') return app.fresh.men.has(m.id);
			const { state } = has(t, m);
			return which === 'all' || which === state || (which === 'with' && state === 'card');
		});
		const some = Object.keys(pack.faces ?? {}).length + Object.keys(pack.masks ?? {}).length > 0;
		const input = h('input', { type: 'file', accept: 'image/*', multiple: true, hidden: true, id: 'face-files', onchange: (e) => { const files = [...e.target.files]; e.target.value = ''; if (files.length) takePhotos(files); } });
		const bytes = ['faces', 'masks'].reduce((n, kind) => n + bytesOf(kind, Object.values(pack[kind] ?? {})), 0);
		return [
			h('h1', {}, 'Faces and masks'),
			some ? h('p', {}, `A face or mask that you judge bad goes away with one click. Together they take ${size(bytes)}.${pack.looks ? ' Whoever has none here looks as before.' : ''}`)
				: h('p', { class: 'later' }, pack.looks ? `The players of ${pack.looks.name} look as before until they get a face or mask here. Make them from photos: nothing of a photo leaves your computer.` : 'This pack has no faces or masks yet: the players have ordinary ones, the goalies masks in the colors of their team. Make them from photos: nothing of a photo leaves your computer.'),
			h('div', { class: 'row tools' }, button('Many faces at once', () => input.click(), { id: 'many-faces' }), input, button('Find photos with AI', () => findPhotos(() => input.click()), { id: 'find-photos', disabled: !skatersHere().some(([t, m]) => has(t, m).state === 'without'), title: 'For those here who have no face yet' }),
				Object.keys(workOf(pack).faces).length > 0 && button('Hair and beard with AI', hairAndBeard, { id: 'hair-ai' }), h('small', {}, 'Photos named after their players, such as Sten Thornfield.jpg, find them. You can also drop them here, or one onto a player.')),
			h('div', { class: 'with-side' }, side((t) => `${count(t)} of ${t.men.length}`),
				h('div', {},
					h('div', { class: 'row tabs' }, [...SHOW, ...(app.fresh ? [['fresh', 'Just made']] : [])].map(([id, text]) => button(text, () => go({ show: id }), { 'aria-pressed': String(which === id), 'data-show': id })),
						h('label', { class: 'tick' }, h('input', { type: 'checkbox', checked: view.everybody === true, onchange: (e) => go({ everybody: e.target.checked }) }), 'All teams')),
					men.length ? h('div', { class: 'people' }, men.map(([t, m]) => man(t, m))) : h('p', {}, 'Nobody here.'),
					some && !pack.looks && thin())),
		];
	},
};
