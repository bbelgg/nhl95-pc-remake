// The teams: names, codes, divisions, and how good each is in special situations.

import { ownerOfCode, removeTeam, setCode } from '../core/edit.js';
import { fillTeam, newTeam } from '../core/league.js';
import { logosOf } from '../core/pack.js';
import { overall } from '../core/rules.js';
import { app, change, go, say, team as current } from './app.js';
import { address, button, field, h, labelled, many } from './dom.js';

export const CLUBS = { BOS: 'Boston', BUF: 'Buffalo', CGY: 'Calgary', CHI: 'Chicago', DET: 'Detroit', EDM: 'Edmonton', HFD: 'Hartford', LA: 'Los Angeles', DAL: 'Dallas', MTL: 'Montreal', NJ: 'New Jersey',
	NYI: 'NY Islanders', NYR: 'NY Rangers', OTT: 'Ottawa', PHI: 'Philadelphia', PIT: 'Pittsburgh', QUE: 'Quebec', STL: 'St. Louis', SJ: 'San Jose', TB: 'Tampa Bay', TOR: 'Toronto', VAN: 'Vancouver',
	WSH: 'Washington', WPG: 'Winnipeg', ANA: 'Anaheim', FLA: 'Florida' };
const SITUATIONS = { penalty_killing: 'Penalty killing', power_play: 'Power play', home: 'At home', away: 'Away' };

const color = (v) => { const c = app.rules.colors[String(v).toLowerCase()] ?? String(v).replace('#', ''); return /^[0-9a-f]{6}$/i.test(c) ? `#${c}` : null; };

// The team's logo, or its code on its colors
export const badge = (team) => {
	const logos = logosOf(app.pack, team);
	const name = logos.light ?? logos[''] ?? logos.dark;
	if (name) return h('img', { class: 'badge', src: address(name, app.pack.files.get(name)), alt: '' });
	const jersey = team.looks.jerseys.find((j) => j.id === 'away') ?? team.looks.jerseys[0];
	// (the colors of a team are not known in a pack of only looks)
	return h('span', { class: 'badge code', 'aria-hidden': 'true', style: { '--body': color(jersey?.body) ?? '#35507a', '--stripe': color(jersey?.stripe) ?? '#fff' } }, team.code || '?');
};

// The list of teams at the side of a page
export const side = (note, more, view = {}) => h('nav', { class: 'side', 'aria-label': 'Teams' }, app.pack.teams.map((t) => {
	const bad = app.problems.some((p) => p.team === t.id && p.level === 'mistake');
	return button([badge(t), h('span', { class: 'who' }, h('b', {}, t.name || 'No name'), h('small', {}, bad ? 'has mistakes' : note(t)))], () => go({ ...view, team: t.id }),
		{ class: bad ? 'bad' : '', 'aria-current': current() === t ? 'true' : null, 'data-at': null, 'data-team': t.code });
}), more);

const level = (team) => {
	const men = team.men.length ? team.men.reduce((n, m) => n + overall(app.rules, m), 0) / team.men.length : 0;
	return `${team.code || '?'} · ${Math.round(men)}`;
};

const seed = () => Date.now() % 1000000;

export default {
	render() {
		const team = current();
		const full = app.pack.teams.length >= app.rules.limits.teams[1];
		const add = button('Add a team', () => {
			const made = change('adding a team', (pack) => newTeam(app.rules, pack, seed()));
			if (made) go({ team: made.id });
			if (made) say(`${made.name} is added, with invented players.`);
		}, { class: 'add', id: 'add-team', disabled: full });
		if (!team) return [h('h1', {}, 'Teams'), h('p', {}, 'The pack has no teams yet.'), add];
		const at = (name) => `${team.id}:${name}`;
		const text = (name, label, hint) => labelled(label, field({ at: at(name), read: () => team[name],
			write: (v) => change(`${team.code}: ${label.toLowerCase()}`, () => { team[name] = v.trim(); }, { key: at(name), quiet: name !== 'name' }) }), hint);
		const newCode = (v, el) => {
			const code = v.trim().toUpperCase();
			const owner = ownerOfCode(app.pack, team, code);
			if (!owner) return change(`${team.code}: code`, (pack) => setCode(pack, team, code), { key: at('code') });
			// the old one again, and why, in place of the hint
			el.value = el.read();
			el.parentElement.querySelector('small').replaceWith(h('small', { class: 'wrong', role: 'alert' }, `${code || 'No code'} is the code of ${owner.name || 'another team'}. Each team has a code of its own: give that team another one first.`));
		};
		const { limits } = app.rules;
		const lacks = team.men.length < 22;
		return [
			h('h1', {}, `Teams (${app.pack.teams.length})`),
			h('div', { class: 'with-side' }, side(level, add),
				h('div', {},
					h('section', { class: 'card' }, h('div', { class: 'title' }, badge(team), h('h2', {}, team.name || 'No name')),
						h('div', { class: 'grid' },
							text('name', 'Name', `Up to ${limits.team_name} letters`),
							text('short', 'Short name', `For the scoreboard, up to ${limits.team_short} letters`),
							labelled('Code', field({ at: at('code'), read: () => team.code, write: newCode }), `1-${limits.code} capital letters or digits`),
							labelled('Division', field({ at: at('division'), read: () => team.division, options: app.rules.divisions.map((d) => [d, d]),
								write: (v) => change(`${team.code}: division`, () => { team.division = v; }, { quiet: true }) })))),
					h('section', { class: 'card' }, h('h2', {}, 'In special situations'), h('p', {}, `From 0 to 15. ${app.rules.team_ratings.home} is usual, and ${app.rules.team_ratings.away} away.`),
						h('div', { class: 'grid' }, Object.keys(app.rules.team_ratings).map((name) => labelled(SITUATIONS[name], field({ at: at(name), type: 'number', min: 0, max: 15, read: () => team.ratings[name],
							write: (v) => change(`${team.code}: ${SITUATIONS[name].toLowerCase()}`, () => { team.ratings[name] = v === '' ? '' : Number(v); }, { key: at(name), quiet: true }) }))))),
					h('div', { class: 'row' },
						button(`Its ${many(team.men.length, 'player')}`, () => go({ page: 'players' }), { class: 'main' }),
						button('Its jerseys', () => go({ page: 'jerseys' })),
						lacks && button('Fill up with invented players', () => change(`${team.code}: invented players`, (pack) => fillTeam(app.rules, pack, team, seed()), { told: 'The team has a full line-up now.' })),
						button('Remove the team', () => change(`removing ${team.name}`, (pack) => removeTeam(pack, team), { told: `${team.name} is removed.` }), { class: 'danger', id: 'remove-team' })))),
		];
	},
};
