// A real season from files of statistics that the maker has downloaded: the Hockey Databank (1967-68 to 2011-12) or the season
// summaries of MoneyPuck.com (from 2008-09 on). Teams, men, statistics, jerseys where they are known, and ratings.
// Jersey numbers are in neither, so they stay open: none is made up without being asked.

import { addMan, addTeam } from './edit.js';
import { blank } from './league.js';
import { PackError } from './pack.js';
import { csv, decode, number, shown, table } from './text.js';
import { rate } from './rate.js';

const FIRST = 1967;                          // shots and plus-minus are known from then on
const MEN = { F: 14, D: 7, G: 2 };           // of each team, those with the most games
// The codes of the files where the game has others
const CODES = { ATF: 'ATL', CAL: 'CGY', COR: 'CLR', FLO: 'FLA', HAR: 'HFD', LAK: 'LA', NJD: 'NJ', SJS: 'SJ', TBL: 'TB', WAS: 'WSH', WIN: 'WPG', PHO: 'PHX', NAS: 'NSH', CBS: 'CBJ', AND: 'ANA',
	'L.A': 'LA', 'N.J': 'NJ', 'S.J': 'SJ', 'T.B': 'TB' };
// Divisions in the order of data/pack-rules.json: Pacific, Central, Northeast, Atlantic
const DIVISIONS = { SM: 0, NO: 1, AD: 2, PT: 3, PC: 0, CE: 1, NE: 2, AT: 3, NW: 1, SE: 3, WD: 0, ED: 2 };
// MoneyPuck has codes only
const TODAY = { ANA: ['Anaheim Ducks', 0], ARI: ['Arizona Coyotes', 1], ATL: ['Atlanta Thrashers', 3], BOS: ['Boston Bruins', 2], BUF: ['Buffalo Sabres', 2], CGY: ['Calgary Flames', 0], CAR: ['Carolina Hurricanes', 3],
	CHI: ['Chicago Blackhawks', 1], COL: ['Colorado Avalanche', 1], CBJ: ['Columbus Blue Jackets', 3], DAL: ['Dallas Stars', 1], DET: ['Detroit Red Wings', 2], EDM: ['Edmonton Oilers', 0],
	FLA: ['Florida Panthers', 2], LA: ['Los Angeles Kings', 0], MIN: ['Minnesota Wild', 1], MTL: ['Montreal Canadiens', 2], NSH: ['Nashville Predators', 1], NJ: ['New Jersey Devils', 3],
	NYI: ['New York Islanders', 3], NYR: ['New York Rangers', 3], OTT: ['Ottawa Senators', 2], PHI: ['Philadelphia Flyers', 3], PIT: ['Pittsburgh Penguins', 3], SJ: ['San Jose Sharks', 0],
	SEA: ['Seattle Kraken', 0], STL: ['St. Louis Blues', 1], TB: ['Tampa Bay Lightning', 2], TOR: ['Toronto Maple Leafs', 2], UTA: ['Utah Mammoth', 1], VAN: ['Vancouver Canucks', 0],
	VGK: ['Vegas Golden Knights', 0], WSH: ['Washington Capitals', 3], WPG: ['Winnipeg Jets', 1] };
// Where the statistics are from, for the pack's terms of use
const CREDIT = {
	databank: 'Statistics from the Hockey Databank project, a free collection of hockey statistics',
	moneypuck: 'Statistics from MoneyPuck.com, free for non-commercial use when it is named as the source' };

const SKATER = { games: 'gp', goals: 'g', assists: 'a', power_play_goals: 'ppg', short_handed_goals: 'shg', penalty_minutes: 'pim', shots: 'sog', plus_minus: '+/_' };
const GOALIE = { games: 'gp', wins: 'w', losses: 'l', ties: 't/ol', shutouts: 'sho', minutes: 'min', goals_against: 'ga', shots_against: 'sa' };

const count = (text) => (/^-?\d+(\.\d+)?$/.test(text ?? '') ? Math.trunc(Number(text)) : undefined);
const codeOf = (text) => CODES[text] ?? text;
export const label = (year) => `${year}-${String((year + 1) % 100).padStart(2, '0')}`;
export const plain = (name) => name.replace(/[øØ]/g, 'o').replace(/ß/g, 'ss').replace(/[æÆ]/g, 'ae').replace(/[łŁ]/g, 'l').replace(/[đĐ]/g, 'd').normalize('NFD').toLowerCase().replace(/[^a-z]/g, '');
const words = (text, most) => (shown(text) ?? text.normalize('NFD').replace(/[^ -~]/g, '')).trim().slice(0, most).trim();

// ---- what is in the files ----

const KINDS = [['master', ['playerid', 'shootcatch', 'lastname']], ['teams', ['tmid', 'divid', 'gf', 'ga']], ['goalies', ['playerid', 'tmid', 'sho', 'min']], ['scoring', ['playerid', 'tmid', 'pos', 'g', 'a']],
	['skaters', ['situation', 'name', 'i_f_goals']], ['clubs', ['situation', 'team', 'goalsfor', 'goalsagainst']], ['nets', ['situation', 'name', 'ongoal', 'goals']]];

// Any of the files, told apart by their columns: files [{name, bytes}], already out of a zip
export const readFiles = (files) => {
	const out = {};
	for (const { name, bytes } of files) {
		if (!/\.(csv|txt|tsv)$/i.test(name)) continue;
		const head = decode(bytes.subarray(0, 8192));
		const { columns } = table(head.slice(0, head.search(/[\r\n]/) + 1 || undefined));
		const kind = KINDS.find(([, needs]) => needs.every((c) => columns.includes(c)))?.[0];
		// (a file of each season may be there, so they add up; the columns are the same)
		if (kind) out[kind] = [...out[kind] ?? [], ...table(decode(bytes)).rows.map((r) => r.cells)];
	}
	return out;
};

const isBank = (found) => found.master && found.scoring && found.goalies && found.teams;
const isMoney = (found) => found.skaters && found.nets;

// [{year, from, name}], the newest first
export const seasonsIn = (found) => {
	const out = new Map();
	if (isBank(found)) for (const r of found.teams) if (r.lgid === 'NHL' && r.year >= FIRST) out.set(Number(r.year), 'databank');
	if (isMoney(found)) {
		const nets = new Set(found.nets.map((r) => r.season));
		for (const r of found.skaters) if (nets.has(r.season) && !out.has(Number(r.season))) out.set(Number(r.season), 'moneypuck');
	}
	return [...out].filter(([year]) => year >= FIRST && year < 2100).sort((a, b) => b[0] - a[0]).map(([year, from]) => ({ year, from, name: label(year) }));
};

// What to tell somebody whose files make no season
export const lacking = (found) => {
	const names = { master: 'Master.csv', scoring: 'Scoring.csv', goalies: 'Goalies.csv', teams: 'Teams.csv' };
	const bank = Object.keys(names).filter((k) => !found[k]);
	if (bank.length < 4) return bank.length ? `The Hockey Databank is not complete: ${bank.map((k) => names[k]).join(', ')} is missing. Open its whole zip file.` : 'There is no NHL season from 1967-68 on in these files.';
	if (found.skaters || found.nets) return `MoneyPuck has a file for the skaters and one for the goalies of a season. The one for the ${found.skaters ? 'goalies' : 'skaters'} is missing.`;
	return 'These are no files of statistics that this page knows. It reads the Hockey Databank, and the season summaries of MoneyPuck.com.';
};

// ---- a season, the same from both ----
// {year, from, teams: [{code, name, division, games, scored, against, power, killing}], men: [{first, last, code, codes: Set, position, hand, most, stats, body}]}
// Every man once: his statistics of all his teams together, and his team is that of the most games.

const fromBank = (found, year) => {
	const here = (rows) => rows.filter((r) => r.year === String(year) && r.lgid === 'NHL');
	const teams = here(found.teams).map((r) => ({ code: codeOf(r.tmid), name: r.name ?? r.tmid, division: DIVISIONS[r.divid] ?? 0, games: count(r.g) || 80, scored: count(r.gf) ?? 0, against: count(r.ga) ?? 0,
		power: count(r.ppc) ? (count(r.ppg) ?? 0) / count(r.ppc) : undefined, killing: count(r.pkc) ? -(count(r.pkg) ?? 0) / count(r.pkc) : undefined }));
	const master = new Map(found.master.map((r) => [r.playerid, r]));
	const men = new Map();
	for (const [goalie, rows, names] of [[false, here(found.scoring), SKATER], [true, here(found.goalies), GOALIE]]) {
		for (const r of rows) {
			const games = count(r.gp);
			const m = master.get(r.playerid);
			if (!games || !m || (!goalie && r.pos === 'G')) continue;
			const key = `${goalie}${r.playerid}`;
			if (!men.has(key)) {
				const hand = m.shootcatch === 'R' ? 'R' : 'L';
				const at = goalie ? 'G' : (r.pos || m.pos || 'C')[0];
				men.set(key, { first: m.firstname ?? '', last: m.lastname ?? '', position: { W: hand, F: 'C' }[at] ?? at, hand, most: 0, codes: new Set(), stats: {},
					body: { inches: count(m.height), pounds: count(m.weight), age: count(m.birthyear) && year - count(m.birthyear) } });
			}
			const p = men.get(key);
			p.codes.add(codeOf(r.tmid));
			if (games > p.most) Object.assign(p, { most: games, code: codeOf(r.tmid) });
			for (const [name, column] of Object.entries(names)) {
				for (const part of ['', 'post']) {
					const v = count(r[part + (part && column === 't/ol' ? 't' : column)]);
					if (v !== undefined) p.stats[(part && 'playoff_') + name] = (p.stats[(part && 'playoff_') + name] ?? 0) + v;
				}
			}
		}
	}
	return { teams, men: [...men.values()] };
};

const fromMoney = (found, year) => {
	const here = (rows) => (rows ?? []).filter((r) => r.season === String(year));
	const by = (rows) => {
		const out = new Map();
		for (const r of rows) out.set(r.playerid, { ...out.get(r.playerid), [r.situation]: r });
		return [...out.values()].filter((s) => s.all);
	};
	const n = (s, when, key) => count(s[when]?.[key]) ?? 0;
	const named = (a) => ({ first: a.name.split(' ')[0], last: a.name.split(' ').slice(1).join(' ') || a.name, code: codeOf(a.team), codes: new Set([codeOf(a.team)]), most: count(a.games_played) ?? 0 });
	const men = by(here(found.skaters)).map((s) => {
		const a = s.all;
		const at = (a.position ?? 'C')[0];
		const even = ['5on5', 'other'].reduce((sum, w) => sum + n(s, w, 'onice_f_goals') - n(s, w, 'onice_a_goals'), 0);
		return { ...named(a), position: 'CLRD'.includes(at) ? at : 'C', hand: at === 'R' ? 'R' : 'L', body: {},
			stats: { games: n(s, 'all', 'games_played'), goals: n(s, 'all', 'i_f_goals'), assists: n(s, 'all', 'i_f_primaryassists') + n(s, 'all', 'i_f_secondaryassists'), power_play_goals: n(s, '5on4', 'i_f_goals'),
				short_handed_goals: n(s, '4on5', 'i_f_goals'), penalty_minutes: n(s, 'all', 'i_f_penalityminutes'), shots: n(s, 'all', 'i_f_shotsongoal'), plus_minus: even + n(s, '4on5', 'onice_f_goals') - n(s, '5on4', 'onice_a_goals') },
			more: { hits: n(s, 'all', 'i_f_hits'), blocks: n(s, 'all', 'shotsblockedbyplayer'), won: n(s, 'all', 'i_f_faceoffswon'), lost: n(s, 'all', 'faceoffslost'), short: n(s, '4on5', 'icetime') / 60, ice: n(s, 'all', 'icetime') / 60 } };
	});
	for (const s of by(here(found.nets))) {
		men.push({ ...named(s.all), position: 'G', hand: 'L', body: {},
			stats: { games: n(s, 'all', 'games_played'), minutes: Math.round(n(s, 'all', 'icetime') / 60), goals_against: n(s, 'all', 'goals'), shots_against: n(s, 'all', 'ongoal') } });
	}
	const clubs = new Map();
	for (const r of here(found.clubs)) clubs.set(codeOf(r.team), { ...clubs.get(codeOf(r.team)), [r.situation]: r });
	const teams = [...new Set(men.map((m) => m.code))].sort().map((code) => {
		const s = clubs.get(code) ?? {};
		const mine = men.filter((m) => m.code === code);
		const all = (key) => mine.reduce((sum, m) => sum + (m.stats[key] ?? 0), 0);
		const hours = (when) => n(s, when, 'icetime') / 3600;
		return { code, name: TODAY[code]?.[0] ?? code, division: TODAY[code]?.[1] ?? 0, games: n(s, 'all', 'games_played') || 82, scored: s.all ? n(s, 'all', 'goalsfor') : all('goals'), against: s.all ? n(s, 'all', 'goalsagainst') : all('goals_against'),
			power: hours('5on4') ? n(s, '5on4', 'goalsfor') / hours('5on4') : undefined, killing: hours('4on5') ? -n(s, '4on5', 'goalsagainst') / hours('4on5') : undefined };
	});
	return { teams, men };
};

export const seasonOf = (found, year) => {
	const it = seasonsIn(found).find((s) => s.year === year);
	if (!it) throw new PackError(`There is no season ${label(year)} in these files.`);
	return { ...it, credit: CREDIT[it.from], ...(it.from === 'databank' ? fromBank : fromMoney)(found, year) };
};

// ---- a pack of it ----

const group = (m) => (m.position === 'G' || m.position === 'D' ? m.position : 'F');
const regulars = (season) => {
	const chosen = new Set();
	const byGames = [...season.men].sort((a, b) => b.most - a.most || b.stats.games - a.stats.games || (a.last < b.last ? -1 : 1));
	for (const { code } of season.teams) for (const [kind, most] of Object.entries(MEN)) byGames.filter((m) => m.code === code && group(m) === kind).slice(0, most).forEach((m) => chosen.add(m));
	// a team whose second goalie played more for another one: whoever was in its net and is in no team yet
	for (const { code } of season.teams) {
		for (let lack = MEN.G - byGames.filter((m) => chosen.has(m) && m.code === code && group(m) === 'G').length; lack > 0; lack--) {
			const spare = byGames.find((m) => group(m) === 'G' && m.codes.has(code) && !chosen.has(m));
			if (spare) chosen.add(Object.assign(spare, { code }));
		}
	}
	return byGames.filter((m) => chosen.has(m));
};

const NICKNAME = / ((Red|Maple|North|Golden|Blue|Black|Mighty) )?\S+$/;
const townOf = (name) => name.replace(NICKNAME, '').replace(/^New York$/, `NY ${name.split(' ').at(-1)}`);

// Jerseys: as in the table of kits (tools/season-kits.json), else as in the original game, else invented
const dress = (rules, team, season, kits) => {
	const kit = kits?.clubs?.[team.code]?.kits.find((k) => k.from <= season.year && season.year <= k.to);
	if (kit?.home) {
		team.looks = { pattern: kit.stripe.toLowerCase(), pads: kit.pads.toLowerCase(), leather: kit.leather, ...(kit.gloves ? { gloves: kit.gloves } : {}),
			jerseys: [['home', kit.home], ['away', kit.road]].map(([id, colors]) => ({ id, ...Object.fromEntries(rules.jersey.map((part, i) => [part, colors[i]])) })) };
		return 'known';
	}
	const original = kit?.same_as ?? (rules.originals.includes(team.code) ? team.code : null);
	if (!original) return 'invented';
	Object.assign(team, { original, looks: { jerseys: [] } });
	return kit || season.year === 1994 ? 'known' : 'later';
};

const levels = (values, mean, spread) => {          // ranks as the 0-15 of a team's rating
	const known = values.filter((v) => v !== undefined).sort((a, b) => a - b);
	return values.map((v) => (v === undefined || known.length < 2 ? undefined : Math.round(mean + spread * (2 * known.indexOf(v) / (known.length - 1) - 1))));
};

// {pack, notes}. kits: the table of tools/season-kits.json, or null
export const newSeason = (rules, season, kits) => {
	const pack = blank();
	const name = `NHL ${label(season.year)}`;
	Object.assign(pack.info, { id: name.toLowerCase().replace(/\W/g, '_'), name, short: name.replace(/\d\d(\d\d-)/, '$1').slice(0, 12), license: season.credit });
	const men = regulars(season);
	const ratings = rate(rules, men, season.teams);
	const looks = { known: [], later: [], invented: [] };
	const killing = levels(season.teams.map((t) => t.killing), 7, 3);
	const power = levels(season.teams.map((t) => t.power), 6, 3);
	season.teams.forEach((club, i) => {
		const full = club.name === 'Mighty Ducks of Anaheim' ? 'Anaheim Mighty Ducks' : words(club.name, rules.limits.team_name);
		const team = addTeam(rules, pack, { name: full });
		Object.assign(team, { code: club.code.slice(0, rules.limits.code), short: words(townOf(full), rules.limits.team_short), division: rules.divisions[club.division] });
		if (killing[i] !== undefined) team.ratings.penalty_killing = killing[i];
		if (power[i] !== undefined) team.ratings.power_play = power[i];
		looks[dress(rules, team, season, kits)].push(team.code);
		for (const m of men) {
			if (m.code !== club.code) continue;
			const man = addMan(rules, team, { first: words(m.first, rules.limits.name), last: words(m.last, rules.limits.name), position: m.position, hand: m.hand, number: '', ratings: ratings.get(m) });
			man.number = '';
			man.stats = Object.fromEntries(Object.entries(m.stats).filter(([, v]) => v));
		}
	});
	const notes = [`${season.teams.length} teams and ${men.length} players with their statistics, and ratings made from these. Nobody has a jersey number yet: see Players.`];
	if (looks.later.length) notes.push(`These wear what they wore in 1994-95, so look whether that is right: ${looks.later.join(', ')}.`);
	if (looks.invented.length) notes.push(`The jerseys of these are invented: ${looks.invented.join(', ')}.`);
	if (season.from === 'moneypuck') notes.push('These files have no weights, goalies\' wins and shutouts, playoffs, or hands of centers and defenders.');
	return { pack, notes };
};

// ---- statistics for men who are in the pack already ----

// {found: [[man of the pack, team, man of the season]], missing: [name]}
export const matchSeason = (pack, season) => {
	const by = new Map();
	const bare = (name) => name.replace(/[^ -~]/g, '').toLowerCase().replace(/[^a-z]/g, '');      // as where a letter with an accent is left out
	for (const m of season.men) for (const key of new Set([plain(`${m.first}${m.last}`), bare(`${m.first}${m.last}`)])) by.set(key, [...by.get(key) ?? [], m]);
	const out = { found: [], missing: [] };
	for (const team of pack.teams) {
		for (const man of team.men) {
			const name = `${man.first}${man.last}`;
			let same = (by.get(plain(name)) ?? by.get(bare(name)) ?? []).filter((m) => (m.position === 'G') === (man.position === 'G'));
			for (const rule of [(m) => (m.position === 'D') === (man.position === 'D'), (m) => m.codes.has(team.code)]) if (same.length > 1 && same.some(rule)) same = same.filter(rule);
			if (same.length === 1) out.found.push([man, team, same[0]]);
			else out.missing.push(`${man.first} ${man.last} (${team.code})`);
		}
	}
	return out;
};

// Those statistics, and with them maybe new ratings. Who played fewer than five games keeps the ratings that he has.
export const putSeason = (rules, season, { found }, ratings) => {
	const enough = found.filter(([, , m]) => m.stats.games >= 5);
	const made = ratings ? rate(rules, enough.map(([man, , m]) => ({ ...m, position: man.position })), season.teams) : null;
	const values = made && [...made.values()];
	found.forEach(([man, , m]) => {
		const known = Object.keys(m.stats);
		man.stats = { ...Object.fromEntries(Object.entries(man.stats).filter(([name]) => name.startsWith('playoff_') && known.some((k) => k.startsWith('playoff_')) === false)),
			...Object.fromEntries(Object.entries(m.stats).filter(([, v]) => v)) };
	});
	if (values) enough.forEach(([man, , m], i) => { man.ratings = { ...man.ratings, ...values[i], weight: m.body.pounds ? values[i].weight : man.ratings.weight }; });
	return enough.length;
};

// Ratings from the statistics that the pack has itself, for everybody with at least five games
export const ratePack = (rules, pack) => {
	const men = pack.teams.flatMap((team) => team.men.filter((m) => m.stats.games >= 5).map((m) => ({ man: m, code: team.code, position: m.position, stats: m.stats, body: {} })));
	const teams = pack.teams.map(({ code, men: all }) => {
		const sum = (kind, name) => all.filter((m) => (m.position === 'G') === (kind === 'G')).reduce((n, m) => n + (Number.isInteger(m.stats[name]) ? m.stats[name] : 0), 0);
		return { code, games: Math.max(1, sum('G', 'games')), scored: sum('F', 'goals'), against: sum('G', 'goals_against') };
	});
	for (const [m, ratings] of rate(rules, men, teams)) m.man.ratings = { ...ratings, weight: m.man.ratings.weight };
	return men.length;
};

// ---- jersey numbers ----

const numberless = (m) => m.number === '' || m.number === null || m.number === undefined;
export const withoutNumber = (pack) => pack.teams.flatMap((team) => team.men.filter(numberless).map((man) => [team, man]));
// A spreadsheet would work out a name that begins like a formula, and the pack may be a stranger's. readNumbers() looks at letters alone
const asText = (v) => (/^[=+\-@\t\r]/.test(v) ? `'${v}` : v);
export const numberList = (pack) => csv([['team', 'first', 'last', 'position', 'number', 'source'], ...pack.teams.flatMap((team) => team.men.map((m) => [...[team.code, m.first, m.last, m.position].map(asText), m.number ?? '', '']))]);

// The list back with its numbers: {put, unknown: [name]}
export const readNumbers = (rules, pack, text) => {
	const { columns, rows } = table(text);
	if (!['last', 'number'].every((c) => columns.includes(c))) throw new PackError('The list needs the columns team, first, last and number, as the one that this page saves.');
	const out = { put: 0, unknown: [] };
	for (const { cells } of rows) {
		const value = number(cells.number ?? '');
		if (!Number.isInteger(value) || value < rules.limits.number[0] || value > rules.limits.number[1]) continue;
		const name = plain(`${cells.first ?? ''}${cells.last ?? ''}`);
		const same = pack.teams.filter((t) => !cells.team || t.code === codeOf(cells.team.toUpperCase())).flatMap((t) => t.men).filter((m) => plain(`${m.first}${m.last}`) === name);
		const men = same.length > 1 && cells.position ? same.filter((m) => m.position === cells.position.toUpperCase()) : same;
		if (men.length === 1) {
			men[0].number = value;
			out.put++;
		} else out.unknown.push(`${cells.first ?? ''} ${cells.last ?? ''}`.trim());
	}
	return out;
};

// Numbers that are not the real ones, for those who have none: free in their team, and as their position likes them
export const inventNumbers = (pack) => {
	const men = withoutNumber(pack);
	for (const [team, man] of men) {
		const used = new Set(team.men.map((m) => m.number));
		const [from, to] = { G: [30, 41], D: [2, 8] }[man.position] ?? [9, 29];
		let v = from;
		while (used.has(v)) v = v === to ? 42 : v + 1;
		man.number = v > 99 ? 1 : v;
	}
	return men.length;
};
