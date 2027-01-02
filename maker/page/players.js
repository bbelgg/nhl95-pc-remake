// The players of a team, in a table where every value can be changed.

import { addMan, moveMan, removeMan, setMan, setOverall } from '../core/edit.js';
import { fillTeam } from '../core/league.js';
import { readMen } from '../core/pack.js';
import { overall } from '../core/rules.js';
import { number, table } from '../core/text.js';
import { app, ask, change, go, team as current, tell } from './app.js';
import { button, field, h, many } from './dom.js';
import { chooseFiles, freshen, numbersCard, rateAll } from './seasons.js';
import { side } from './teams.js';

const TABS = [['basics', 'Basics'], ['ratings', 'Ratings'], ['season', 'Season'], ['playoffs', 'Playoffs']];
const POSITIONS = [['C', 'Center'], ['L', 'Left wing'], ['R', 'Right wing'], ['D', 'Defense'], ['G', 'Goalie']];
const words = (name) => { const s = name.replaceAll('_', ' '); return s[0].toUpperCase() + s.slice(1); };
const called = (m) => `${m.first} ${m.last}`.trim() || 'the new player';

// One value of a man as a field of the table
const cell = (team, man, name, { label = words(name), ...more } = {}) => {
	const rating = app.rules.ratings[name] || name === 'overall';
	const read = name === 'overall' ? () => overall(app.rules, man)
		: () => (app.rules.ratings[name] ? man.ratings[name] : name in man ? man[name] : man.stats[name]);
	const typed = ['first', 'last', 'position', 'hand'].includes(name);
	const write = (v, el) => {
		// an emptied overall says nothing of his ratings: it is shown again
		if (name === 'overall' && !Number.isFinite(number(v))) { el.value = el.read(); return; }
		change(`${called(man)}: ${label.toLowerCase()}`, (pack) => {
			if (name === 'overall') setOverall(app.rules, man, Number(v));
			else setMan(app.rules, pack, team, man, name, typed ? v.trim() : number(v));
		}, { key: `${man.id}:${name}`, quiet: name !== 'position' });
	};
	const el = field({ at: `${man.id}:${name}`, read, write, 'aria-label': `${called(man)}: ${label}`, ...(typed ? {} : { type: 'number' }),
		...(rating ? { min: app.rules.rating.least, max: app.rules.rating.most, step: name === 'overall' ? 1 : app.rules.rating.step, class: 'rating' } : {}), ...more });
	if (rating) {
		el.refresh = () => el.style.setProperty('--level', `${Math.max(0, Math.min(100, (Number(read()) - 25) / 0.75))}%`);
		el.refresh();
	}
	return h('td', {}, el);
};

const upright = (name) => h('th', { class: 'upright', scope: 'col' }, h('span', {}, words(name)));

const basics = (team, men) => h('table', { class: 'men' },
	h('thead', {}, h('tr', {}, ['No.', 'First name', 'Last name', 'Position', 'Hand', 'Overall', 'Team', ''].map((t) => h('th', { scope: 'col' }, t)))),
	h('tbody', {}, men.map((m) => h('tr', { 'data-row': m.id },
		cell(team, m, 'number', { min: 0, max: 99, class: 'short' }), cell(team, m, 'first', { class: 'name' }), cell(team, m, 'last', { class: 'name' }),
		cell(team, m, 'position', { options: POSITIONS, class: 'position' }), cell(team, m, 'hand', { options: [['L', 'Left'], ['R', 'Right']] }), cell(team, m, 'overall'),
		h('td', {}, h('select', { 'aria-label': `${called(m)}: team`, onchange: (e) => {
			const to = app.pack.teams.find((t) => t.id === Number(e.target.value));
			change(`moving ${called(m)} to ${to.code}`, (pack) => moveMan(app.rules, pack, team, m, to), { told: `${called(m)} plays for ${to.name} now.` });
		} }, app.pack.teams.map((t) => h('option', { value: t.id, selected: t === team }, t.code)))),
		h('td', {}, button('✕', () => change(`removing ${called(m)}`, (pack) => removeMan(app.rules, pack, team, m), { told: `${called(m)} is removed.` }), { class: 'remove', title: `Remove ${called(m)}`, 'aria-label': `Remove ${called(m)}` }))))));

const values = (team, men, names) => h('table', { class: 'men values' },
	h('thead', {}, h('tr', {}, h('th', { scope: 'col' }, 'Player'), names.map(upright))),
	h('tbody', {}, men.map((m) => h('tr', { 'data-row': m.id }, h('th', { scope: 'row' }, h('i', {}, String(m.number)), ` ${called(m)} `, h('small', {}, m.position)),
		names.map((name) => cell(team, m, name, name.startsWith('playoff_') ? { label: words(name) } : {}))))));

const paste = async (team) => {
	const got = await ask('Paste players from a spreadsheet', [
		h('p', {}, 'Copy the cells with their header row. These columns are needed: first, last, position, number. Others may be hand, overall, any rating and any statistic. With a column team, the players go to the teams of those codes.'),
		h('textarea', { name: 'text', rows: 10, required: true, placeholder: 'number\tfirst\tlast\tposition\toverall\n9\tMilo\tGorseman\tC\t80' })], 'Add them');
	if (!got) return;
	const notes = [];
	const added = change(`players pasted to ${team.code}`, (pack) => readMen(app.rules, table(got.text), (code) => (code ? pack.teams.find((t) => t.code === code) : team), notes));
	tell(added.length ? `${many(added.length, 'player')} added` : 'No players were added', notes.slice(0, 6).join(' ') || 'Look them over in the table.');
};

export default {
	// the tab where a mistake is
	tabOf(app_, { page, field: name }) {
		if (page !== 'players' || !name) return {};
		return { tab: app_.rules.ratings[name] ? 'ratings' : name.startsWith('playoff_') ? 'playoffs' : app_.rules.countsOf('skater').includes(name) || app_.rules.countsOf('goalie').includes(name) ? 'season' : 'basics' };
	},
	render() {
		const team = current();
		if (!team) return [h('h1', {}, 'Players'), h('p', {}, 'Add a team first.')];
		const tab = app.view.tab ?? 'basics';
		const goalies = team.men.filter((m) => m.position === 'G');
		const skaters = team.men.filter((m) => m.position !== 'G');
		const counts = (kind) => app.rules.countsOf(kind).filter((name) => name.startsWith(app.rules.statistics.playoffs) === (tab === 'playoffs'));
		const show = (kind, men) => (tab === 'basics' ? basics(team, men) : values(team, men, tab === 'ratings' ? ['overall', ...app.rules.ratingsOf(kind)] : counts(kind)));
		const { limits } = app.rules;
		const statistics = chooseFiles('statistics', freshen);
		const add = (position) => () => {
			const man = change('adding a player', () => addMan(app.rules, team, { position }));
			go({ tab: 'basics' });
			document.querySelector(`[data-at="${man.id}:first"]`)?.focus();
		};
		const about = app.problems.filter((p) => p.team === team.id && p.page === 'players' && (!p.field || p.level === 'look'));
		return [
			h('h1', {}, 'Players'),
			h('div', { class: 'with-side' }, side((t) => many(t.men.length, 'player')),
				h('div', { class: 'wide' },
					h('div', { class: 'row tabs', role: 'group', 'aria-label': 'Columns' }, TABS.map(([id, text]) => button(text, () => go({ tab: id }), { 'aria-pressed': String(tab === id), 'data-tab': id }))),
					numbersCard(),
					about.length > 0 && h('ul', { class: 'about' }, about.slice(0, 6).map((p) => h('li', { class: p.level }, p.text))),
					tab === 'ratings' && h('p', {}, 'From 25 to 100 in steps of 5. Overall is the average of the main ones; change it to make a player better or worse in all of them.'),
					h('section', { class: 'card table' }, h('h2', {}, `Skaters (${skaters.length} of ${limits.skaters.join('-')})`), show('skater', skaters),
						h('div', { class: 'row' }, button('Add a skater', add('C'), { disabled: skaters.length >= limits.skaters[1], id: 'add-skater' }))),
					h('section', { class: 'card table' }, h('h2', {}, `Goalies (${goalies.length} of ${limits.goalies.join('-')})`), show('goalie', goalies),
						h('div', { class: 'row' }, button('Add a goalie', add('G'), { disabled: goalies.length >= limits.goalies[1] }))),
					h('div', { class: 'row' }, button('Paste from a spreadsheet', () => paste(team), { id: 'paste' }),
						team.men.length < 20 && button('Fill up with invented players', () => change(`${team.code}: invented players`, (pack) => fillTeam(app.rules, pack, team, Date.now() % 1000000), { told: 'The team has a full line-up now.' })),
						button('Statistics from files', () => statistics.click(), { id: 'freshen', title: 'The real statistics of a season for the players of this pack' }), button('Ratings from the statistics', rateAll, { id: 'rate' }), statistics),
					h('p', { class: 'later' }, 'When a player leaves the team, the best one who is free takes his place in the lines.'))),
		];
	},
};
