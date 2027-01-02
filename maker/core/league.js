// A new league, ready to play: towns, colors and players are invented.

import { addMan, addTeam } from './edit.js';
import { inventRatings, inventTeam } from './invent.js';

const TOWNS = ('Ashford|Brayburn|Cold Bay|Dunmere|Eastwick|Fernhill|Graypoint|Highmoor|Ironvale|Juniper|Kingsbay|Larkton|Mossgate|Northam|Oakridge|Pinewood|Quarry|Redhaven|Silverton|Thornby'
	+ '|Umberley|Valemont|Westport|Yarrow').split('|');
const NAMES = 'Comets Badgers Mariners Falcons Hammers Lynx Pilots Ravens Smiths Jackals Knights Larks Moose Storm Otters Pines Quakes Rams Stags Thunder Vipers Wolves Yetis Bears'.split(' ');
const COLORS = [['navy', 'gold'], ['red', 'black'], ['1f5d3a', 'f0c038'], ['5b2a86', 'silver'], ['black', 'f26a21'], ['blue', 'red'], ['7a1f2b', 'd9c08c'], ['0f7c86', 'black'], ['5aa9dd', 'navy'],
	['3a3f47', 'dc192f'], ['8a4b1f', 'f8fafc'], ['0b6b4f', '23252c']].map((pair) => pair.map((c) => (c === 'silver' ? 'b9c0c8' : c)));

export const blank = () => ({ info: { id: '', name: '', short: '', author: '', version: 1, license: '' }, teams: [], faces: null, masks: null, small: null, files: new Map(), origin: null });

const names = (pack) => new Set(pack.teams.flatMap((t) => t.men.map((m) => `${m.first} ${m.last}`.toLowerCase())));

// As many invented men as the team lacks: 12 forwards, 6 defenders, 2 goalies, and 2 more forwards in reserve
export const fillTeam = (rules, pack, team, seed) => {
	const spare = { G: 2, D: 6, F: 14 };
	const group = (m) => (m.position === 'G' || m.position === 'D' ? m.position : 'F');
	for (const m of team.men) spare[group(m)]--;
	const skaters = () => team.men.filter((m) => m.position !== 'G').length;
	const taken = names(pack);
	let added = 0;
	for (let round = 0; round < 3; round++) {
		for (const { role, ...man } of inventTeam(seed + round, taken)) {
			const g = group(man);
			if (spare[g] <= 0 || (g !== 'G' && skaters() >= rules.limits.skaters[1])) continue;
			spare[g]--;
			added++;
			const number = team.men.some((m) => m.number === man.number) ? undefined : man.number;
			addMan(rules, team, { ...man, number, ratings: inventRatings({ role, ...man }, seed + man.number) });
		}
	}
	return added;
};

export const newTeam = (rules, pack, seed) => {
	const used = new Set(pack.teams.map((t) => t.name));
	for (let i = 0; i < TOWNS.length * NAMES.length; i++) {
		const at = pack.teams.length + i;
		const name = `${TOWNS[(seed + at * 7) % TOWNS.length]} ${NAMES[(seed + at * 5 + Math.floor(at / TOWNS.length)) % NAMES.length]}`;
		if (used.has(name) || name.length > rules.limits.team_name) continue;
		const team = addTeam(rules, pack, { name, colors: COLORS[(seed + at) % COLORS.length] });
		team.short = name.split(' ').at(-1);
		fillTeam(rules, pack, team, seed * 131 + at);
		return team;
	}
	return null;
};

export const newLeague = (rules, { id, name, teams, seed }) => {
	const pack = blank();
	Object.assign(pack.info, { id, name, short: name.slice(0, 12).trim() });
	for (let i = 0; i < teams; i++) newTeam(rules, pack, seed);
	return pack;
};
