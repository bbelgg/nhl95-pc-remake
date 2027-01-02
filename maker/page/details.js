// What the pack says of itself.

import { asNew, idFrom } from '../core/edit.js';
import { contents, namesOf } from '../core/pack.js';
import { left } from '../core/left.js';
import { looksFor } from './start.js';
import { isId } from '../core/check.js';
import { app, ask, change, draw, go } from './app.js';
import { button, field, h, labelled, many } from './dom.js';

const text = (name, label, hint, more = {}) => labelled(label, field({ at: `pack:${name}`, read: () => app.pack.info[name], ...more,
	write: (v) => change(`the pack's ${label.toLowerCase()}`, ({ info }) => {
		// until it has been saved once, the ID follows the name
		if (name === 'name' && !app.pack.origin && info.id === idFrom(info.name)) info.id = idFrom(v);
		info[name] = v.trim();
	}, { key: `pack:${name}`, quiet: true }) }), hint);

const rename = async () => {
	const { info } = app.pack;
	const got = await ask('A pack of its own', [
		h('p', {}, `It starts as a copy of ${info.name}. Both can be in the game at the same time.`),
		h('label', { class: 'labelled' }, h('span', {}, 'Name of the new pack'), h('input', { name: 'name', required: true, maxlength: app.rules.limits.pack_name, value: `My ${info.name}`.slice(0, app.rules.limits.pack_name), autocomplete: 'off' })),
	], 'Make it', ({ name }) => (idFrom(name) === info.id ? 'Give it another name than the old one.' : ''));
	if (got) change(`making ${got.name.trim()} of ${info.name}`, (pack) => asNew(pack, idFrom(got.name), got.name.trim()), { told: 'It is a pack of its own now.' });
};

export const WORDS = { logos: ['Teams with a logo'], jerseys: ['Teams with jerseys of their own'], statistics: ['Players with statistics'], faces: ['Skaters with a face'], masks: ['Goalies with a mask of their own'] };

export const holds = () => h('table', { class: 'plain' }, Object.entries(contents(app.pack)).map(([kind, [n, of]]) => h('tr', {}, h('th', {}, WORDS[kind][0]), h('td', {}, `${n} of ${of}`), h('td', {}, h('meter', { min: 0, max: Math.max(1, of), value: n })))));

// What is missing, in words: [one, several, what the game does without it, where it is put right]
const MISSING = {
	numbers: ['player has no jersey number', 'players have no jersey number', 'The game does not take the pack without them.', { page: 'players', tab: 'basics' }],
	mistakes: ['mistake', 'mistakes', 'The game does not take the pack with them.', { page: 'finish' }],
	logos: ['team has no logo', 'teams have no logo', 'The game shows the letters of the team.', { page: 'logos' }],
	jerseys: ['team has no jerseys of its own', 'teams have no jerseys of their own', 'The game gives them plain ones.', { page: 'jerseys' }],
	statistics: ['player has no statistics', 'players have no statistics', 'The game shows zeros.', { page: 'players', tab: 'season' }],
	faces: ['skater has no face', 'skaters have no face', 'They get ordinary ones.', { page: 'people', show: 'without', everybody: false }],
	masks: ['goalie has no mask of his own', 'goalies have no mask of their own', 'They wear one in the team\'s colors.', { page: 'people', show: 'goalies', everybody: false }],
};
const DONE = { numbers: 'Everybody has a jersey number', logos: 'Every team has a logo', jerseys: 'Every team has jerseys of its own', statistics: 'Every player has statistics', faces: 'Every skater has a face', masks: 'Every goalie has a mask of his own' };

const whatIsLeft = () => {
	const { pack, problems } = app;
	const all = left(pack, problems);
	const line = ({ kind, n, of, must, team }) => {
		const [one, more, without, view] = MISSING[kind];
		return h('li', {}, button([h('b', {}, n === of && n > 1 && kind !== 'mistakes' ? `All ${n} ${more}` : many(n, one, more)), h('small', {}, pack.looks ? 'They stay as they are in the game.' : without)],
			() => go({ ...view, ...(team ? { team } : {}) }), { class: must ? '' : 'look', 'data-left': kind }));
	};
	const list = (must) => { const open = all.filter((l) => l.n && l.must === must); return open.length > 0 && [h('h3', {}, must ? 'Before you can play' : 'If you like'), h('ul', { class: 'problems' }, open.map(line))]; };
	const done = all.filter((l) => !l.n);
	return h('section', { class: 'card left', id: 'left' }, h('h2', {}, 'What is left'),
		h('p', {}, `${many(pack.teams.length, 'team')}, ${many(pack.teams.reduce((n, t) => n + t.men.length, 0), 'player')}. ${all.some((l) => l.n && l.must) ? 'Click a line to go there.' : 'The pack can be played as it is.'}`),
		pack.looks && h('p', {}, `Only looks, for the teams of ${pack.looks.name}. Their players, ratings and lines stay as they are, and a friend with other looks can still play against you.`),
		list(true), list(false),
		done.length > 0 && [h('h3', {}, 'Done'), h('ul', { class: 'done' }, done.map((l) => h('li', {}, DONE[l.kind])))]);
};

export default {
	render() {
		const { pack } = app;
		const known = pack.origin;
		return [
			h('h1', {}, 'Pack'),
			app.notes.length > 0 && h('section', { class: 'note' }, h('h2', {}, 'When the pack was opened'), h('ul', {}, app.notes.slice(0, 12).map((n) => h('li', {}, n))),
				app.notes.length > 12 && h('p', {}, `... and ${app.notes.length - 12} more.`), button('OK', () => { app.notes = []; draw(); })),
			h('div', { class: 'two' },
				h('section', { class: 'card' },
					text('name', 'Name', `Up to ${app.rules.limits.pack_name} letters`),
					text('short', 'Short name', 'For narrow places in the menus'),
					text('author', 'Maker', 'You, or your group. May be left empty'),
					text('license', 'Terms of use', 'What others may do with the pack. May be left empty'),
					text('id', 'ID', known ? 'The game knows the pack by it' : 'The game knows the pack by it. It cannot be changed later', { disabled: Boolean(known) && isId(pack.info.id) }),
					!pack.looks && h('label', { class: 'tick' }, h('input', { type: 'checkbox', checked: pack.info.lineup_intro === true,
						onchange: (e) => { const on = e.target.checked; change('the line-ups before a match', ({ info }) => { info.lineup_intro = on; }, { quiet: true }); } }), 'Show the starting line-ups before a match, in place of the anthem')),
				h('div', {},
					whatIsLeft(),
					!pack.looks && h('section', { class: 'card' }, h('h2', {}, 'Only new looks?'), h('p', {}, 'Logos, faces and masks for these teams in a small pack of their own. This pack itself stays as it is.'), button('Make looks for these teams', () => looksFor(namesOf(pack)), { id: 'looks-of' })),
					known && !pack.looks && h('section', { class: 'card' }, h('h2', {}, 'A new version, or a new pack?'),
						h('p', {}, 'Saved as it is, this pack is a new version of the one that you opened: in the game it takes the old one\'s place.'),
						button('Make it a pack of its own', rename, { id: 'as-new' })))),
		];
	},
};
