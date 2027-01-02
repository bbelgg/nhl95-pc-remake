// What is wrong in a pack, all of it at once, by the rules of rosters/PackBuild.gd. The game checks again and trusts nothing of this.

import { overall } from './rules.js';
import { GROUPS, lineUp } from './lines.js';
import { shown } from './text.js';
import { rowOf, picture } from './pack.js';

export const isId = (id) => /^[a-z0-9][a-z0-9_-]{2,39}$/.test(id);
export const isCode = (code) => /^[A-Z0-9]{1,4}$/.test(code);
const isColor = (rules, v) => typeof v === 'string' && /^(#?[0-9a-f]{6})$/i.test(rules.colors[v.toLowerCase()] ?? v);
const whole = (v, from, to) => Number.isInteger(v) && v >= from && v <= to;

// [{level: 'mistake' keeps the pack from being used, 'look' may not be meant; text; page, team, man, field: its place}]
export const check = (rules, pack) => {
	const out = [];
	const { limits } = rules;
	const say = (level, place, text) => out.push({ level, text, ...place });
	const no = (place, text) => say('mistake', place, text);
	const look = (place, text) => say('look', place, text);
	const words = (place, what, v, most, may = false) => {
		const text = typeof v === 'string' ? v.trim() : '';
		if (!text) {
			if (!may) no(place, `${what} is missing`);
			return;
		}
		const like = shown(text);
		if (like === null) no(place, `${what} has a letter that the game cannot show: ${text}`);
		else if (like.length > most) no(place, `${what} is longer than ${most} letters: ${text}`);
	};

	const { info, teams } = pack;
	const about = (field) => ({ page: 'pack', field });
	if (!isId(info.id ?? '')) no(about('id'), 'The ID must be 3-40 small letters, digits, - and _');
	if (!whole(info.version, 0, 1e9)) no(about('version'), 'The version must be a whole number');
	for (const [field, what, may] of [['name', 'The name of the pack', false], ['short', 'The short name of the pack', true], ['author', 'The maker\'s name', true]]) {
		const v = info[field] ?? '';
		if (!may && !String(v).trim()) no(about(field), `${what} is missing`);
		// eslint-disable-next-line no-control-regex
		else if (String(v).length > limits.pack_name || /[\x00-\x1f\\]/.test(v)) no(about(field), `${what} is longer than ${limits.pack_name} letters or has an odd one`);
	}
	if (pack.looks) {
		if (!isId(pack.looks.for)) no(about('id'), 'The pack does not say for which teams it is');
		else if (pack.looks.for === info.id) no(about('id'), `The ID is that of ${pack.looks.name}. These looks need one of their own`);
		if (!pack.files.size && !Object.keys(pack.masks ?? {}).length) look({ page: 'logos' }, 'There are no logos, faces or masks yet');
	} else if (teams.length < limits.teams[0] || teams.length > limits.teams[1]) no({ page: 'teams' }, `The pack has ${teams.length} teams. A pack has ${limits.teams.join('-')}`);

	const codes = new Map();
	for (const team of pack.looks ? [] : teams) {
		const at = (field) => ({ page: 'teams', team: team.id, field });
		const who = team.code || team.name || 'A team';
		if (!isCode(team.code)) no(at('code'), `${who}: the code must be 1-${limits.code} capital letters or digits`);
		else if (codes.has(team.code)) no(at('code'), `Two teams have the code ${team.code}`);
		codes.set(team.code, team);
		words(at('name'), `${who}: the name`, team.name, limits.team_name);
		words(at('short'), `${who}: the short name`, team.short, limits.team_short, true);
		for (const name of Object.keys(rules.team_ratings)) if (!whole(team.ratings[name], 0, 15)) no(at(name), `${who}: the rating ${name.replaceAll('_', ' ')} must be 0-15`);
		const looks = (field) => ({ page: 'jerseys', team: team.id, field });
		if (team.original && !rules.originals.includes(team.original)) no(looks('original'), `${who}: ${team.original} is no club of the original game`);
		for (const jersey of team.looks.jerseys) for (const part of rules.jersey) if (jersey[part] !== undefined && !isColor(rules, jersey[part])) no(looks(`${jersey.id}.${part}`), `${who}: ${jersey.id} jersey, ${part}: ${jersey[part]} is no color`);
		for (const part of ['leather', 'gloves']) if (team.looks[part] !== undefined && !isColor(rules, team.looks[part])) no(looks(part), `${who}: ${part}: ${team.looks[part]} is no color`);
		men(rules, team, who, { no, look, words });
	}
	for (const kind of ['faces', 'masks']) {
		const lost = Object.entries(pack[kind] ?? {}).filter(([, row]) => ['file', 'photo'].some((part) => row?.[part] && !picture(pack, kind, row[part]))).map(([name]) => name);
		if (lost.length) look({ page: 'people' }, `${lost.length} ${kind} have no picture in the pack: ${lost.slice(0, 4).join(', ')}${lost.length > 4 ? ' ...' : ''}`);
	}
	return out;
};

const men = (rules, team, who, { no, look, words }) => {
	const { limits } = rules;
	const list = { page: 'players', team: team.id };
	const goalies = team.men.filter((m) => m.position === 'G');
	const defenders = team.men.filter((m) => m.position === 'D');
	const skaters = team.men.length - goalies.length;
	for (const [what, count] of [['skaters', skaters], ['goalies', goalies.length]]) {
		if (count < limits[what][0] || count > limits[what][1]) no(list, `${who} has ${count} ${what}. A team has ${limits[what].join('-')}`);
	}
	const forwards = skaters - defenders.length;
	if (forwards < limits.forwards || defenders.length < limits.defenders) no(list, `${who} has ${forwards} forwards and ${defenders.length} defenders. It needs ${limits.forwards} and ${limits.defenders}`);
	else if (forwards < 12) look(list, `${who} has ${forwards} forwards for 12 places, so some play in two lines`);
	// one man in two lines while another sits out
	for (const [group, kind] of [['forwards', 'forwards'], ['pairs', 'defenders']]) {
		if (!GROUPS[group].some((unit) => team.lines[unit])) continue;
		const units = lineUp(rules, team);
		const playing = GROUPS[group].flatMap((unit) => units[unit]);
		const twice = team.men.find((m) => playing.filter((id) => id === m.id).length > 1);
		const out = team.men.find((m) => m.position !== 'G' && (m.position === 'D') === (kind === 'defenders') && !playing.includes(m.id));
		if (twice && out) look({ page: 'lines', team: team.id }, `${who}: ${twice.last} plays in two ${group === 'pairs' ? 'pairs' : 'lines'} while ${out.last} sits out`);
	}
	const numbers = new Map();
	const open = team.men.filter((m) => m.number === '' || m.number === null || m.number === undefined);
	if (open.length > 1) no({ ...list, man: open[0].id, field: 'number' }, `${who}: ${open.length} players have no jersey number`);
	for (const m of team.men) {
		const at = (field) => ({ page: 'players', team: team.id, man: m.id, field });
		const name = `${who}, ${`${m.first} ${m.last}`.trim() || `number ${m.number}`}`;
		words(at('first'), `${name}: the first name`, m.first, limits.name);
		words(at('last'), `${name}: the last name`, m.last, limits.name);
		if (open.length > 1 && open.includes(m)) { /* said once for the team */ } else if (!whole(m.number, ...limits.number)) no(at('number'), `${name}: the number must be ${limits.number.join('-')}`);
		else if (numbers.has(m.number)) look(at('number'), `${who}: number ${m.number} is worn by ${numbers.get(m.number).last} and ${m.last}`);
		else numbers.set(m.number, m);
		if (!['C', 'L', 'R', 'D', 'G'].includes(m.position)) no(at('position'), `${name}: the position must be C, L, R, D or G`);
		if (!['L', 'R'].includes(m.hand)) no(at('hand'), `${name}: the hand must be L or R`);
		for (const rating of rules.ratingsOf(rules.kind(m))) {
			if (!rules.isRating(m.ratings[rating])) no(at(rating), `${name}: ${rating.replaceAll('_', ' ')} must be ${rules.rating.least}-${rules.rating.most} in steps of ${rules.rating.step}`);
		}
		for (const [count, v] of Object.entries(m.stats)) {
			if (!whole(v, count.endsWith('plus_minus') ? -limits.statistic : 0, limits.statistic)) no(at(count), `${name}: ${count.replaceAll('_', ' ')} must be 0-${limits.statistic}`);
		}
	}
	const starts = goalies.find((m) => m.id === team.lines.goalies?.[0]);
	const best = goalies.reduce((a, b) => (a && overall(rules, a) >= overall(rules, b) ? a : b), null);
	if (starts && overall(rules, best) > overall(rules, starts) + 5) look({ page: 'lines', team: team.id }, `${who}: ${starts.last} starts in goal, but ${best.last} is rated higher`);
};

// How many men of a team have no face, for the overview
export const faceless = (pack, team) => team.men.filter((m) => m.position !== 'G' && !rowOf(pack, 'faces', team, m).row).length;
