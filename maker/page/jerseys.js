// The jerseys of a team, at home and away: eight colors each, the pattern of the stripes and the goalie's pads.

import { colorsOf, glovesOf, guess, hex, leatherOf, mainColors, own, paint, PARTS, readColors, swapSides } from '../core/jersey.js';
import { overall } from '../core/rules.js';
import { app, ask, change, go, say, team as current, tell } from './app.js';
import { button, field, h, labelled, many } from './dom.js';
import { drawJersey, drawPads, SIZE } from './figure.js';
import { marksOf } from './marks.js';
import { pictureOf, pixels } from './pictures.js';
import { colorPrompt, copy } from './prompts.js';
import { CLUBS, side } from './teams.js';

const PATTERNS = { band: 'One wide band', split: 'Two bands', edged: 'A band with edges', double: 'Two lines', cuff: 'Two colors, one above the other', angled: 'Slanting',
	canadiens: 'Montreal', rangers: 'New York Rangers', skate: 'Vancouver', ducks: 'Anaheim', blues: 'St. Louis' };
const PADS = { rails: 'Rails', bars: 'Bars', slash: 'Slash', chevron: 'Chevron', panel: 'Panel', stack: 'Two slanting bars' };
const SIDES = { home: 'At home', away: 'Away' };
let along = true;

// A color: the browser's own picker, and its digits or name beside it. Dragging in the picker is one step of undo
const swatch = (team, name, label, read, write) => {
	const at = `${team.id}:${name}`;
	const keep = (v) => change(`${team.code}: ${label.toLowerCase()}`, () => write(v), { key: at, quiet: true });
	const pick = h('input', { type: 'color', 'data-at': `${at}:pick`, 'aria-label': label, oninput: (e) => keep(e.target.value.slice(1)) });
	pick.read = () => `#${hex(app.rules, read()) ?? '000000'}`;
	pick.value = pick.read();
	const text = field({ at, read, 'aria-label': `${label}, six hex digits`, write: (v) => keep(hex(app.rules, v) ?? v.trim()) });
	return h('div', { class: 'swatch' }, h('span', {}, label), pick, text);
};

// A drawing that follows every change
const drawing = (at, what, size, draw) => {
	const canvas = h('canvas', { 'data-at': at, role: 'img', 'aria-label': what, style: { 'aspect-ratio': `${size[0]} / ${size[1]}` } });
	canvas.read = () => undefined;
	canvas.refresh = () => draw(canvas);
	draw(canvas);
	return canvas;
};

const figure = (team, which) => {
	const best = team.men.filter((m) => m.position !== 'G').reduce((a, b) => (a && overall(app.rules, a) >= overall(app.rules, b) ? a : b), null);
	let mark = null;
	const draw = (canvas) => drawJersey(canvas, app.rules, team, which, { mark, number: best?.number ?? 9, name: best?.last ?? '' });
	const canvas = drawing(`${team.id}:drawn-${which}`, `${team.name}, ${SIDES[which].toLowerCase()}: front and back`, SIZE, draw);
	const { chest } = marksOf(team, which);
	if (chest) pictureOf(chest, app.pack.files.get(chest)).then((picture) => { mark = picture; draw(canvas); });
	return canvas;
};

const fromLogo = async (team) => {
	const { all } = marksOf(team, 'home');
	const picture = all.length ? await pictureOf(all[0], app.pack.files.get(all[0])) : null;
	const colors = picture ? mainColors(pixels(picture).data) : [];
	const done = colors.length && change(`${team.code}: colors from the logo`, () => guess(app.rules, team, colors), { told: 'Both jerseys have the colors of the logo. Now change what is different.' });
	if (!done) tell('No colors found', 'The logo has no color that could be a jersey\'s.');
};

const fromAssistant = async () => {
	const { pack } = app;
	const lacking = pack.teams.filter((t) => !t.original);
	const answer = await ask('Colors from an AI assistant', [
		h('p', {}, 'Copy the question into an assistant that can search the web. Then paste its answer here. Only the teams in it change.'),
		h('div', { class: 'row' }, button('Copy the question', async (e) => { e.target.textContent = await copy(colorPrompt(pack, lacking.length ? lacking : pack.teams)) ? 'Copied' : 'This browser does not allow copying'; })),
		h('label', { class: 'labelled' }, h('span', {}, 'Its answer'), h('textarea', { name: 'text', rows: 9, spellcheck: 'false', placeholder: '{"OWL": {"stripe": "EDGED", "home": ["f8fafc", ...], "road": [...]}}' })),
	], 'Use these colors', ({ text }) => {
		const { wrong } = readColors(app.rules, structuredClone({ teams: pack.teams }), text);
		return wrong.length ? `${wrong.slice(0, 4).join('. ')}${wrong.length > 4 ? ` and ${wrong.length - 4} more` : ''}. Nothing was changed.` : '';
	});
	if (!answer) return;
	const { done } = change('colors from an assistant', (p) => readColors(app.rules, p, answer.text));
	say(`${many(done.length, 'team')} changed: ${done.join(', ')}`);
};

const jersey = (team, which) => h('section', { class: 'card jersey', 'data-side': which },
	h('h2', {}, SIDES[which]), figure(team, which),
	h('div', { class: 'swatches' }, app.rules.jersey.map((part) => swatch(team, `${which}.${part}`, PARTS[part], () => colorsOf(app.rules, team, which)[part], (v) => paint(app.rules, team, which, part, v, along)))));

const note = (team) => (team.original && !team.looks.jerseys.length ? `as ${CLUBS[team.original] ?? team.original} in 1994-95` : team.looks.jerseys.length ? 'its own' : 'plain ones');

export default {
	render() {
		const team = current();
		if (!team) return [h('h1', {}, 'Jerseys'), h('p', {}, 'The pack has no teams yet.')];
		const as = team.original && !team.looks.jerseys.length;
		const at = (name) => `${team.id}:${name}`;
		const { all } = marksOf(team, 'home');
		const known = [...app.rules.patterns, ...(app.rules.club_patterns.includes(team.looks.pattern) ? [team.looks.pattern] : [])];
		const pads = h('div', { class: 'row pads' }, ['home', 'away'].map((which) => drawing(at(`pads-${which}`), `The goalie's pads, ${SIDES[which].toLowerCase()}`, [150, 130], (canvas) => drawPads(canvas, app.rules, team, which))));
		return [
			h('h1', {}, 'Jerseys'),
			h('div', { class: 'with-side' }, side(note, null),
				h('div', {},
					h('div', { class: 'row tools' },
						!as && button('Take the colors from the logo', () => fromLogo(team), { id: 'from-logo', disabled: !all.length, title: all.length ? '' : 'The team has no logo yet' }),
						!as && button('Swap home and away', () => change(`${team.code}: home and away swapped`, () => swapSides(app.rules, team)), { id: 'swap-sides' }),
						button('Ask an AI assistant', fromAssistant, { id: 'ask-colors' })),
					as ? h('section', { class: 'card' }, h('h2', {}, `As ${CLUBS[team.original] ?? team.original} in 1994-95`),
						h('p', {}, 'Its jerseys and logo come from the player\'s own copy of the game, so this page cannot show them.'),
						button('Give it jerseys of its own', () => change(`${team.code}: jerseys of its own`, () => own(app.rules, team)), { id: 'own-jerseys' }))
						: [h('div', { class: 'two' }, jersey(team, 'home'), jersey(team, 'away')),
							h('label', { class: 'tick' }, h('input', { type: 'checkbox', id: 'along', checked: along, onchange: (e) => { along = e.target.checked; } }),
								h('span', {}, 'Parts of the same color go along', h('small', {}, 'A new color for the jersey also dyes the shoulders, sleeves, helmet and socks that had the old one.'))),
							h('section', { class: 'card' }, h('h2', {}, 'Stripes and goalie'),
								h('div', { class: 'grid' },
									labelled('Stripes', field({ at: at('pattern'), read: () => team.looks.pattern ?? known[0], options: known.map((p) => [p, PATTERNS[p] ?? p]), write: (v) => change(`${team.code}: stripes`, () => { own(app.rules, team); team.looks.pattern = v; }, { quiet: true }) }), 'At the waist, on the sleeves and socks'),
									labelled('The goalie\'s pads', field({ at: at('pads'), read: () => team.looks.pads ?? app.rules.pads[0], options: app.rules.pads.map((p) => [p, PADS[p] ?? p]), write: (v) => change(`${team.code}: pads`, () => { own(app.rules, team); team.looks.pads = v; }, { quiet: true }) })),
									swatch(team, 'leather', 'Color of the pads', () => leatherOf(app.rules, team), (v) => { own(app.rules, team); team.looks.leather = v; }),
									h('div', {}, swatch(team, 'gloves', 'Gloves', () => hex(app.rules, team.looks.gloves) ?? glovesOf(app.rules, team, 'home'), (v) => { own(app.rules, team); team.looks.gloves = v; }),
										team.looks.gloves !== undefined ? button('As the pants', () => change(`${team.code}: gloves as the pants`, () => { delete team.looks.gloves; }), { class: 'small' }) : h('small', {}, 'As the pants, unless you choose a color'))),
								pads)],
					h('section', { class: 'card' }, h('h2', {}, 'A club of 1994-95'),
						h('div', { class: 'grid' }, labelled('Looks as', field({ at: at('original'), read: () => team.original ?? '', options: [['', 'No such club'], ...app.rules.originals.map((c) => [c, CLUBS[c] ?? c])],
							write: (v) => change(`${team.code}: looks as in 1994-95`, () => {
								team.original = v || null;
								if (!v) team.swap = false;
								else team.looks.jerseys = [];
							}) }), 'For a real club that wore the same then. Jerseys and logo are taken from the player\'s own copy of the game')),
						team.original && h('label', { class: 'tick' }, h('input', { type: 'checkbox', id: 'swap', checked: team.swap, onchange: (e) => change(`${team.code}: home and away swapped`, () => { team.swap = e.target.checked; }) }),
							h('span', {}, 'Dark at home', h('small', {}, 'In 1994-95 the home jersey was the light one.')))),
					h('div', { class: 'row' }, button('Its logos', () => go({ page: 'logos' }), { class: 'main' })))),
		];
	},
};
