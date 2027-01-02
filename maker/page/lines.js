// Who plays with whom. What the game would choose is shown from the start; a place is changed by clicking it and then a man, or by
// dragging.

import { giveBack, GROUPS, groupOf, isOwn, lineUp, place, spot, suits, worth } from '../core/lines.js';
import { overall } from '../core/rules.js';
import { app, change, draw, go, team as current } from './app.js';
import { button, h } from './dom.js';
import { side } from './teams.js';

const TITLES = { forwards: 'Forward lines', pairs: 'Defense pairs', power: 'Power play', kill: 'Penalty killing', goalies: 'Goalies', attackers: 'Extra attackers' };
const ABOUT = { goalies: 'The first one starts.', attackers: 'Who comes on when the goalie is taken out.' };
const UNITS = { line: 'Line', pair: 'Pair', power: 'Unit', kill: 'Unit' };
const SPOTS = { L: 'Left wing', C: 'Center', R: 'Right wing', F: 'Forward', G: 'Goalie' };
const POSITIONS = { C: 'C', L: 'LW', R: 'RW', D: 'D', G: 'G' };

const title = (unit) => { const [, kind, k] = unit.match(/^(\D+)(\d?)$/); return UNITS[kind] ? `${UNITS[kind]} ${k}` : ''; };
const spotName = (unit, at) => {
	if (unit === 'goalies') return ['Starts', 'Backup'][at];
	if (spot(unit, at) === 'D') return (unit.startsWith('pair') ? at : at - (unit.startsWith('power') ? 3 : 2)) ? 'Right defense' : 'Left defense';
	return SPOTS[spot(unit, at)];
};
// In the middle of a sentence: "left wing in line 1"
const where = (unit, at) => {
	const group = groupOf(unit);
	const name = spotName(unit, at).toLowerCase();
	return group === 'goalies' ? ['starting goalie', 'backup goalie'][at] : group === 'attackers' ? 'extra attacker' : `${name} in ${group === 'power' ? 'power play' : group === 'kill' ? 'penalty killing' : ''} ${title(unit).toLowerCase()}`.replace('  ', ' ');
};
const named = (man) => `${man.first} ${man.last}`.trim();

const put = (team, unit, at, man) => {
	const from = document.activeElement;
	app.view.at = null;
	change(`${team.code}: ${named(man)} as ${where(unit, at)}`, () => place(app.rules, team, unit, at, man.id));
	// the keyboard goes on from the place
	if (from?.closest?.('.picker, .lines')) document.querySelector(`[data-place="${unit}:${at}"]`)?.focus();
};

const carry = (e, man) => {
	e.dataTransfer.setData('text/plain', named(man));
	e.dataTransfer.effectAllowed = 'move';
	app.carried = man.id;
};

const tile = (team, lines, unit, at) => {
	const man = team.men.find((m) => m.id === lines[unit][at]);
	const here = `${unit}:${at}`;
	const chosen = app.view.at === here;
	return h('button', { type: 'button', class: `place${man && suits(man, unit, at) === 0 ? ' odd' : ''}`, 'data-place': here, 'aria-pressed': String(chosen), draggable: man ? 'true' : null,
		title: man ? `${named(man)}, ${SPOTS[man.position] ?? 'Defense'}` : '',
		onclick: () => {
			app.view.at = chosen ? null : here;
			draw();
			const now = document.querySelector(`[data-place="${here}"]`);
			now.focus({ preventScroll: true });
			now.scrollIntoView({ block: 'nearest' });          // on a phone the players cover the lower half
		},
		ondragstart: (e) => man && carry(e, man),
		ondragover: (e) => {
			const it = team.men.find((m) => m.id === app.carried);
			if (!it || suits(it, unit, at) < 0) return;
			e.preventDefault();
			e.currentTarget.classList.add('over');
		},
		ondragleave: (e) => e.currentTarget.classList.remove('over'),
		ondrop: (e) => {
			const it = team.men.find((m) => m.id === app.carried);
			app.carried = null;
			if (!it || suits(it, unit, at) < 0) return;
			e.preventDefault();
			e.stopPropagation();
			put(team, unit, at, it);
		} },
	h('small', {}, spotName(unit, at)),
	man ? h('b', {}, h('i', {}, String(man.number)), ` ${man.last}`) : h('b', { class: 'nobody' }, 'Nobody'),
	h('small', {}, man ? `${POSITIONS[man.position] ?? man.position} · ${overall(app.rules, man)}` : ''));
};

const group = (team, lines, name) => {
	const own = isOwn(team, name);
	return h('section', { class: 'card lines', 'data-group': name },
		h('div', { class: 'head' }, h('h2', {}, TITLES[name]), h('small', { class: own ? 'own' : '' }, own ? 'Set by you or the pack' : 'The game\'s choice'),
			own && button('Let the game choose', () => change(`${team.code}: ${TITLES[name].toLowerCase()} by the game`, () => giveBack(team, [name])), { class: 'small' })),
		ABOUT[name] && h('p', {}, ABOUT[name]),
		GROUPS[name].map((unit) => h('div', { class: 'unit', role: 'group', 'aria-label': `${TITLES[name]} ${title(unit)}` }, title(unit) && h('h3', {}, title(unit)), h('div', { class: 'places' }, lines[unit].map((_, at) => tile(team, lines, unit, at))))));
};

// What a man does in this group already, or whether he plays at all
const does = (lines, man, name) => {
	const find = (groups) => groups.flatMap((g) => GROUPS[g]).find((unit) => lines[unit].includes(man.id));
	const unit = find([name]);
	if (unit) return title(unit) || (unit === 'goalies' ? ['Starts', 'Backup'][lines[unit].indexOf(man.id)] : 'Extra attacker');
	if (name === 'goalies') return 'Sits out';
	const line = find(['forwards', 'pairs']);
	return line ? title(line) : 'Sits out';
};

const picker = (team, lines) => {
	const [unit, place_] = (app.view.at ?? '').split(':');
	const at = Number(place_);
	const name = unit && groupOf(unit);
	const men = team.men.filter((m) => (unit ? suits(m, unit, at) >= 0 : true)).sort((a, b) => (unit ? suits(b, unit, at) - suits(a, unit, at) : (a.position === 'G') - (b.position === 'G')) || worth(app.rules, b) - worth(app.rules, a));
	const now = unit && lines[unit][at];
	return h('aside', { class: `card picker${unit ? ' open' : ''}`, 'aria-label': 'Players' },
		h('div', { class: 'head' }, h('h2', {}, unit ? `Who is the ${where(unit, at)}?` : 'Players'), unit && button('✕', () => { app.view.at = null; draw(); }, { class: 'remove', 'aria-label': 'Nobody else' })),
		!unit && h('p', {}, 'Click a place to choose who plays there, or drag a player to it.'),
		h('ul', {}, men.map((m) => {
			const doing = does(lines, m, name || (m.position === 'G' ? 'goalies' : m.position === 'D' ? 'pairs' : 'forwards'));
			const inside = [h('i', {}, String(m.number)), h('b', {}, named(m)), h('small', {}, `${POSITIONS[m.position] ?? m.position} · ${overall(app.rules, m)}`), h('small', { class: doing === 'Sits out' ? 'out' : '' }, doing)];
			const more = { 'data-man': m.id, draggable: 'true', ondragstart: (e) => carry(e, m) };
			return h('li', {}, unit ? button(inside, () => put(team, unit, at, m), { ...more, 'aria-current': m.id === now ? 'true' : null }) : h('div', more, inside));
		})));
};

export default {
	render() {
		const team = current();
		if (!team) return [h('h1', {}, 'Lines'), h('p', {}, 'Add a team first.')];
		const lines = lineUp(app.rules, team);
		const open = Object.values(lines).some((men) => men.includes(undefined));
		if (app.view.at && !lines[app.view.at.split(':')[0]]) app.view.at = null;
		const some = Object.keys(GROUPS).some((name) => isOwn(team, name));
		const notes = app.problems.filter((p) => p.page === 'lines' && p.team === team.id);
		return [
			h('h1', {}, 'Lines'),
			h('div', { class: 'with-side' }, side((t) => (Object.keys(GROUPS).some((name) => isOwn(t, name)) ? 'lines of its own' : 'the game\'s choice'), null, { at: null }),
				h('div', {},
					open && h('p', { class: 'wrong' }, 'The team has too few players for its lines. ', button('To its players', () => go({ page: 'players' }))),
					notes.length > 0 && h('ul', { class: 'about' }, notes.map((p) => h('li', {}, p.text))),
					h('div', { class: 'rink' },
						h('div', {}, Object.keys(GROUPS).map((name) => group(team, lines, name)),
							some && button('Let the game choose all lines', () => change(`${team.code}: all lines by the game`, () => giveBack(team), { told: 'The game chooses all lines of the team now.' }), { id: 'all-by-game' })),
						picker(team, lines)))),
		];
	},
};
