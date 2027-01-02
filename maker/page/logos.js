// The logos of a team: real files dropped in, for light and dark cloth and for the chest, and the small ones of the classic graphics.

import { colorsOf } from '../core/jersey.js';
import { MOST, ownerOf, PLACES, prepare, roundOnPlain, small, WHICH } from '../core/logo.js';
import { logosOf } from '../core/pack.js';
import { addSource, sweep, workOf } from '../core/work.js';
import { app, ask, busy, change, say, team as current, tell } from './app.js';
import { address, button, h, many } from './dom.js';
import { base64, decode, encode, pictureOf, pixels } from './pictures.js';
import { copy, logoPrompt } from './prompts.js';
import { CLUBS, side } from './teams.js';

const SLOTS = { '': ['Everywhere', 'The logo, wherever there is no other'], dark: ['On dark', 'On dark jerseys and the scoreboard, if it has a version of its own for that'],
	light: ['On light', 'On light jerseys and the ice, if it has a version of its own for that'],
	'chest-light': ['Chest, light jersey', 'What the team wears there in place of its logo, such as its name'], 'chest-dark': ['Chest, dark jersey', 'The same on the dark jersey'] };
const SMALL = { ice: 'Center ice', box: 'Between the periods', crest: 'Scoreboard' };
const ACCEPT = '.png,.svg,.webp,.jpg,.jpeg,image/*';

const keyOf = (team, which) => team.code + (which && `-${which}`);
const fileOf = (team, which) => {
	const logos = logosOf(app.pack, team);
	return logos[which] ?? (which === 'chest-light' ? logos.chest : undefined) ?? null;
};
// The name of a new one: that of the team's other files, else the letters of the pack and its code
const nameOf = (pack, team, which) => {
	const other = Object.entries(logosOf(pack, team))[0];
	const stem = other ? other[1].slice(6).replace(/\.[^.]+$/, '').slice(0, other[0] ? -other[0].length - 1 : undefined) : (pack.info.tag ? `${pack.info.tag}-` : '') + team.code;
	return `logos/${stem}${which && '-' + which}.png`;
};
const dropFile = (pack, team, which) => {
	const logos = logosOf(pack, team);
	for (const name of [logos[which], which === 'chest-light' ? logos.chest : null]) if (name) pack.files.delete(name);
};
// the small ones were made from the old logo
const outdated = (pack, team) => {
	const row = pack.small?.teams[team.code];
	if (row) for (const place of PLACES) delete row[place];
};

// {name, bytes} read and cut: {image as PNG, set} or {wrong}
const cutOut = async ({ name, bytes }, which, set) => {
	const picture = await decode(name, bytes, { least: 1024, most: 1600 });
	if (!picture) return { wrong: 'This picture cannot be read.' };
	const img = pixels(picture);
	let made = prepare(img, { ...set, chest: which.startsWith('chest') });
	if (made.wrong && roundOnPlain(img)) {
		set = { ...set, round: true };
		made = prepare(img, { ...set, chest: which.startsWith('chest') });
	}
	return made.wrong ? made : { ...made, set, png: await encode(made.image) };
};

const putLogo = (team, which, source, set, made) => change(`${team.code}: ${SLOTS[which][0].toLowerCase()}`, (pack) => {
	const name = nameOf(pack, team, which);
	dropFile(pack, team, which);
	pack.files.set(name, made.png);
	if (!which.startsWith('chest')) outdated(pack, team);
	const work = workOf(pack);
	const old = work.logos[keyOf(team, which)];
	work.logos[keyOf(team, which)] = { ...set, source: typeof source === 'string' ? source : addSource(pack, 'logos', source.name, source.bytes) };
	if (old) sweep(pack);
});

const SMALLER = (n) => ` It is small, ${n} pixels. A larger file looks better.`;

const take = (team, which, file, set = { holes: false, round: false }) => busy('Reading the picture ...', async () => {
	const source = { name: file.name, bytes: new Uint8Array(await file.arrayBuffer()) };
	const made = await cutOut(source, which, set);
	if (made.wrong) return tell('This logo does not work', made.wrong);
	putLogo(team, which, source, made.set, made);
	return say(`${team.code} has the logo.${made.background ? ' A plain background was taken off.' : ''}${made.small ? SMALLER(made.small) : ''}`);
});

const again = (team, which, set) => busy('Cutting it again ...', async () => {
	const { source } = workOf(app.pack).logos[keyOf(team, which)];
	const made = await cutOut({ name: source, bytes: app.pack.files.get(source) }, which, set);
	if (made.wrong) return tell('That does not work', made.wrong);
	return putLogo(team, which, source, made.set, made);
});

// Many at once, each for the team that its name tells
export const takeMany = (files) => busy('Reading the pictures ...', async () => {
	const done = [];
	const not = [];
	const ready = [];
	for (const file of files) {
		const owner = ownerOf(app.pack, file.name);
		if (!owner) { not.push(`${file.name}: no team has this name or code`); continue; }
		let source;
		let made;
		try {
			source = { name: file.name, bytes: new Uint8Array(await file.arrayBuffer()) };
			made = await cutOut(source, owner.which, {});
		} catch (e) {
			console.info(file.name, e);       // one bad file does not take the others with it
			made = { wrong: 'This picture cannot be read.' };
		}
		if (made.wrong) not.push(`${file.name}: ${made.wrong}`);
		else ready.push([owner, source, made]);
	}
	if (ready.length) {
		change(many(ready.length, 'logo'), (pack) => {
			for (const [{ team, which }, source, made] of ready) {
				const mine = pack.teams.find((t) => t.id === team.id);
				const name = nameOf(pack, mine, which);
				dropFile(pack, mine, which);
				pack.files.set(name, made.png);
				if (!which.startsWith('chest')) outdated(pack, mine);
				workOf(pack).logos[keyOf(mine, which)] = { ...made.set, source: addSource(pack, 'logos', source.name, source.bytes) };
				done.push(mine.code);
			}
			sweep(pack);
		});
	}
	if (not.length) tell(`${many(done.length, 'logo')} added, ${not.length} not`, not.slice(0, 8).join('\n'));
	else say(`${many(done.length, 'logo')} added: ${[...new Set(done)].join(', ')}`);
});

const chooser = (act, more = {}) => h('input', { type: 'file', accept: ACCEPT, hidden: true, ...more, onchange: (e) => { const files = [...e.target.files]; e.target.value = ''; if (files.length) act(files); } });

// Somewhere to drop files
const landing = (el, act) => {
	el.addEventListener('dragover', (e) => { e.preventDefault(); el.classList.add('over'); });
	el.addEventListener('dragleave', () => el.classList.remove('over'));
	el.addEventListener('drop', (e) => {
		e.preventDefault();
		e.stopPropagation();
		el.classList.remove('over');
		if (e.dataTransfer.files.length) act([...e.dataTransfer.files]);
	});
	return el;
};

const slot = (team, which) => {
	const file = fileOf(team, which);
	const work = workOf(app.pack).logos[keyOf(team, which)];
	const input = chooser(([f]) => take(team, which, f), { 'data-slot': which || 'main' });
	const dark = which.endsWith('dark');
	const cloth = `#${dark ? colorsOf(app.rules, team, 'away').body : colorsOf(app.rules, team, 'home').body}`;
	const [title, about] = SLOTS[which];
	const tick = (name, text, hint) => h('label', { class: 'tick' }, h('input', { type: 'checkbox', checked: work[name] === true, 'data-set': name, onchange: (e) => again(team, which, { holes: work.holes, round: work.round, [name]: e.target.checked }) }), h('span', {}, text, h('small', {}, hint)));
	return landing(h('section', { class: 'card logo', 'data-which': which || 'main' },
		h('h2', {}, title),
		h('div', { class: `stage${file ? '' : ' empty'}`, style: { '--cloth': which ? cloth : '#fff' } }, file ? h('img', { src: address(file, app.pack.files.get(file)), alt: `Logo of ${team.name}, ${title.toLowerCase()}` }) : h('span', {}, 'Drop a picture here')),
		h('p', {}, about),
		h('div', { class: 'row' }, button(file ? 'Replace' : 'Choose a file', () => input.click()), file && button('Remove', () => change(`${team.code}: logo removed`, (pack) => {
			dropFile(pack, team, which);
			if (!which) outdated(pack, team);
		}, { told: 'The logo is removed.' }), { class: 'danger' }), input),
		file && work && /^work/.test(work.source ?? '') && h('details', { open: Boolean(work.holes || work.round) }, h('summary', {}, 'Background'),
			tick('holes', 'Clear inside too', 'Where the background shows through, as in an O. Not for a logo with that color in it'), tick('round', 'Round logo', 'It fills the picture and touches the edges'))),
	([f]) => take(team, which, f));
};

// The team's logo where it is seen, as the game chooses it
const seen = (team) => {
	const logos = logosOf(app.pack, team);
	const places = [['Home jersey', colorsOf(app.rules, team, 'home').body, 'light'], ['Away jersey', colorsOf(app.rules, team, 'away').body, 'dark'], ['Ice', 'eef4fa', 'light'], ['Scoreboard', '14181f', 'dark']];
	return h('section', { class: 'card' }, h('h2', {}, 'Where it is seen'), h('div', { class: 'seen' }, places.map(([name, cloth, which]) => {
		const file = logos[which] ?? logos[''];
		return h('figure', {}, h('div', { class: 'stage', style: { '--cloth': `#${cloth}` } }, file ? h('img', { src: address(file, app.pack.files.get(file)), alt: '' }) : h('span', {}, 'None')), h('figcaption', {}, name));
	})));
};

// The small ones: the pack's own, or what the game makes of the logo
const classic = (team) => {
	const logos = logosOf(app.pack, team);
	const file = logos.light ?? logos[''];
	const row = app.pack.small?.teams[team.code] ?? {};
	return h('section', { class: 'card' }, h('h2', {}, 'In the classic graphics'),
		h('p', {}, 'The game makes these small ones from the logo by itself. Small letters and faces often look better after a retouch: save one, change it in any pixel editor and put it back. Few and clean colors look best.'),
		h('div', { class: 'seen small-ones' }, PLACES.map((place) => {
			const canvas = h('canvas', { width: MOST[place][0], height: MOST[place][1], role: 'img', 'aria-label': `${SMALL[place]}: small logo of ${team.name}` });
			const draw = (picture) => {
				const g = canvas.getContext('2d');
				g.clearRect(0, 0, canvas.width, canvas.height);
				g.drawImage(picture, Math.floor((canvas.width - picture.width) / 2), Math.floor((canvas.height - picture.height) / 2));
			};
			let made = null;
			const own = typeof row[place] === 'string';
			if (own) decode('a.png', Uint8Array.from(atob(row[place]), (c) => c.charCodeAt(0))).then((p) => { if (p) draw(made = p); });
			else if (file && !row.like) {
				pictureOf(file, app.pack.files.get(file)).then((p) => {
					if (!p) return;
					const it = small(pixels(p), place);
					made = new OffscreenCanvas(it.width, it.height);
					made.getContext('2d').putImageData(new ImageData(it.data, it.width, it.height), 0, 0);
					draw(made);
				});
			}
			const input = chooser(async ([f]) => {
				const picture = await decode(f.name, new Uint8Array(await f.arrayBuffer()));
				const [w, hh] = MOST[place];
				if (!picture || picture.width > w || picture.height > hh) return tell('This picture does not fit', picture ? `It is ${picture.width} x ${picture.height} pixels. Here it may have at most ${w} x ${hh}.` : 'It cannot be read.');
				const png = await encode(picture);
				return change(`${team.code}: small logo, ${SMALL[place].toLowerCase()}`, (pack) => { pack.small ??= { teams: {} }; (pack.small.teams[team.code] ??= {})[place] = base64(png); });
			}, { 'data-small': place });
			return h('figure', { 'data-place': place }, h('div', { class: `stage ${place}` }, canvas), h('figcaption', {}, h('b', {}, SMALL[place]), h('small', {}, own ? 'The pack\'s own' : row.like !== undefined ? 'As in 1994-95' : file ? 'About so, made by the game' : 'None')),
				h('div', { class: 'row' }, button('Save', async () => {
					const url = URL.createObjectURL(new Blob([await encode(made)], { type: 'image/png' }));
					h('a', { href: url, download: `${team.code}-${place}.png` }).click();
					setTimeout(() => URL.revokeObjectURL(url), 60000);
				}, { class: 'small', disabled: !file && !own }), button('Put back', () => input.click(), { class: 'small' }),
				own && button('Let the game make it', () => change(`${team.code}: small logo by the game`, (pack) => { delete pack.small.teams[team.code][place]; }), { class: 'small' }), input));
		})));
};

const fromAssistant = () => ask('Logos from an AI assistant', [
	h('p', {}, 'Copy the question into an assistant that can search the web. It gives you links to real files. Save them under the names that it tells, and drop all of them on this page at once.'),
	h('p', {}, 'Logos belong to their clubs. Keep a pack with them among friends.'),
	h('div', { class: 'row' }, button('Copy the question', async (e) => { const lack = app.pack.teams.filter((t) => !t.original && !fileOf(t, '')); e.target.textContent = await copy(logoPrompt(app.pack, lack.length ? lack : app.pack.teams)) ? 'Copied' : 'This browser does not allow copying'; })),
], 'OK');

const note = (team) => { const n = WHICH.filter((which) => fileOf(team, which)).length; return n ? many(n, 'picture') : app.pack.looks ? 'as before' : team.original ? `as in 1994-95` : 'no logo'; };

export default {
	// pictures that are dropped beside a place of their own
	drop: takeMany,
	render() {
		const team = current();
		if (!team) return [h('h1', {}, 'Logos'), h('p', {}, 'The pack has no teams yet.')];
		const input = chooser(takeMany, { multiple: true, id: 'many' });
		return [
			h('h1', {}, 'Logos'),
			h('div', { class: 'with-side' }, side(note, null),
				h('div', {},
					h('div', { class: 'row tools' }, button('Add many at once', () => input.click()), input, button('Ask an AI assistant', fromAssistant), h('small', {}, `Files named like ${team.code}.png or ${team.code}-dark.png find their team. You can also drop them anywhere here.`)),
					team.original && !fileOf(team, '') && h('p', { class: 'note' }, `${CLUBS[team.original] ?? team.original} has the logo of the player's own copy of the game. A file here takes its place.`),
					h('div', { class: 'slots' }, ['', 'dark', 'light'].map((which) => slot(team, which))),
					seen(team),
					h('details', { open: Boolean(fileOf(team, 'chest-light') || fileOf(team, 'chest-dark')) }, h('summary', {}, 'Something else on the chest than the logo'), h('div', { class: 'slots' }, ['chest-light', 'chest-dark'].map((which) => slot(team, which)))),
					classic(team))),
		];
	},
};
