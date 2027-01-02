// A roster pack (docs/PACKS.md) as the page works on it, out of its files and back into them. Bytes in, bytes out.
//
// A pack: {info: what pack.json says, teams, faces, masks: the rows of their lists or null, small: classic.json or null,
// files: Map of the pictures, work: what they were made from (work.js), origin: what it was opened from or null}.
// A team: {id, code, name, short, division, ratings, original, swap, looks: {pattern, pads, leather, gloves, jerseys}, men, lines: {unit: [id of a man]}, more}
// A man: {id, first, last, number, position, hand, ratings, stats, more}. `more`: what this page does not know, kept as it is.
// A pack of only looks has `looks: {for: the ID of its set, name}`: pictures for teams that are there. Its teams have names, its men no ratings.
// Values that make no sense are kept too: check.js tells about them.

import { readTeams } from './databases.js';
import { readRecipe } from './mask.js';
import { readWork, workOf } from './work.js';
import { csv, decode, encode, number, shown, table } from './text.js';

const DATABASES = ['teams.db', 'key.db', 'att.db', 'career.db', 'season.db', 'homepals.bin', 'awaypals.bin'];
const TEAM_KEYS = ['code', 'name', 'short', 'division', 'ratings', 'original', 'swap', 'pattern', 'pads', 'leather', 'gloves', 'jerseys'];
const PLACES = { logos: ['png', 'svg', 'webp'], faces: ['png', 'webp', 'json'], masks: ['png', 'webp', 'json'], work: ['png', 'jpg', 'webp', 'svg'] };
export const LIMITS = { files: 2000, bytes: 64 * 1024 * 1024 };     // as rosters/PackInstall.gd

export class PackError extends Error {}

let last = 0;
export const newId = () => ++last;
// ids go on after those of a pack that comes out of the browser's storage
export const knowIds = (pack) => {
	for (const team of pack.teams) for (const thing of [team, ...team.men]) last = Math.max(last, thing.id);
};

const isObject = (v) => v !== null && typeof v === 'object' && !Array.isArray(v);
const json = (files, name) => {
	try {
		return JSON.parse(decode(files.get(name)));
	} catch {
		return undefined;
	}
};

// The files without the folder that they are in
const inside = (files) => {
	const names = [...files.keys()].filter((n) => n === 'pack.json' || /^[^/]+\/pack\.json$/.test(n));
	if (!names.length) throw new PackError('There is no roster pack in this file: it has no pack.json.');
	if (names.includes('pack.json')) return files;
	if (names.length === 1) {
		const base = names[0].slice(0, -'pack.json'.length);
		return new Map([...files].filter(([n]) => n.startsWith(base)).map(([n, b]) => [n.slice(base.length), b]));
	}
	throw new PackError('This file holds more than one pack. Open them one by one.');
};

export const fullRatings = (rules, man, given) => {
	const kind = rules.kind(man);
	const out = {};
	for (const [name, , value, main] of rules.ways[kind]) out[name] = given[name] ?? (main && given.overall !== undefined ? given.overall : value);
	return out;
};

// {pack, notes: what was left out or could not be read, in plain words}
export const open = async (rules, all) => {
	// (a Mac writes ü in a file's name as two letters, the lists have one)
	const files = inside(new Map([...all].map(([name, bytes]) => [name.normalize('NFC'), bytes])));
	const info = json(files, 'pack.json');
	if (!isObject(info)) throw new PackError('The pack\'s pack.json cannot be read.');
	if (![1, 2].includes(info.format)) throw new PackError('The pack was made for another version of the game.');
	const unknown = (Array.isArray(info.needs) ? info.needs : []).filter((n) => !rules.features.includes(n));
	if (unknown.length) throw new PackError('The pack was made for a newer version of the game.');
	const notes = [];
	const looks = isObject(info) && Array.isArray(info.needs) && info.needs.includes('looks') ? { for: String(info.for ?? ''), name: '' } : null;
	const pack = { info: { ...info }, looks, teams: looks ? fromNames(json(files, 'names.json'), looks) : info.format === 1 ? fromDatabases(rules, info, files) : fromTables(rules, files, notes), faces: null, masks: null, small: null,
		files: new Map(), work: null, origin: null };
	for (const key of ['teams', 'kits', 'files', 'contents', ...(looks ? ['needs', 'for'] : [])]) delete pack.info[key];
	for (const kind of ['faces', 'masks']) {
		const book = files.has(`${kind}/${kind}.json`) ? json(files, `${kind}/${kind}.json`) : null;
		if (isObject(book?.[kind])) pack[kind] = book[kind];
		else if (book !== null) notes.push(`${kind}/${kind}.json cannot be read, so the pack has no ${kind}.`);
	}
	if (files.has('classic.json')) {
		const small = json(files, 'classic.json');
		if (isObject(small?.teams)) pack.small = small;
		else notes.push('classic.json cannot be read, so the small logos are made by the game.');
	}
	const read = new Set(['work.json', 'pack.json', 'classic.json', 'faces/faces.json', 'masks/masks.json', 'teams.json', 'players.csv', 'lines.csv', 'names.json', ...DATABASES]);
	const odd = [];
	for (const [name, bytes] of files) {
		const [place, file, more] = name.split('/');
		if (read.has(name)) continue;
		if (more === undefined && file && !file.startsWith('.') && PLACES[place]?.includes(file.split('.').pop())) pack.files.set(name, bytes);
		else odd.push(name);
	}
	if (odd.length) notes.push(`${odd.length === 1 ? 'A file is' : odd.length + ' files are'} no part of a pack and left out: ${odd.slice(0, 5).join(', ')}${odd.length > 5 ? ' ...' : ''}`);
	pack.work = readWork(files.has('work.json') ? json(files, 'work.json') : null, pack.files);
	// the points and colors of tools/masks.sh; the photos are on the computer where they were fetched
	const recipes = files.has('masks/recipe.json') ? json(files, 'masks/recipe.json') : null;
	for (const [name, row] of Object.entries(isObject(recipes) ? recipes : {})) {
		const key = name.toLowerCase();
		if (pack.masks?.[key] && !pack.work.masks[key] && isObject(row)) pack.work.masks[key] = readRecipe(row);
	}
	pack.files.delete('masks/recipe.json');
	pack.origin = { format: info.format, id: info.id, version: info.version, played: played(pack) };
	if (info.format === 1) {
		// clubs without a logo here that wear one of a pack beside it (logos_also)
		pack.origin.lent = info.logos_also ? Math.max(0, (info.contents?.logos?.[0] ?? 0) - contents(pack).logos[0]) : 0;
		pack.origin.files = new Map(DATABASES.map((name) => [name, files.get(name)]));
		pack.origin.tables = { teams: info.teams, kits: info.kits ?? {} };
	}
	pack.origin.said = said(pack);
	return { pack, notes };
};

// {set, name, teams: [{code, name, short, men: [[first, last, number, position]...]}]}, from rosters/SetNames.gd or a pack of looks
const fromNames = (names, looks) => {
	if (!isObject(names) || !Array.isArray(names.teams)) throw new PackError('The pack does not say for which teams and players it is.');
	looks.name = String(names.name ?? looks.for);
	return names.teams.filter(isObject).map((t) => ({ id: newId(), code: String(t.code ?? ''), name: String(t.name ?? ''), short: String(t.short ?? ''), division: '', ratings: {}, original: null, swap: false, looks: { jerseys: [] }, lines: {}, more: {},
		men: (Array.isArray(t.men) ? t.men : []).filter(Array.isArray).map(([first, last, number, position]) => ({ id: newId(), first: String(first ?? ''), last: String(last ?? ''), number: Number(number) || 0, position: String(position ?? ''), hand: 'L', ratings: {}, stats: {}, more: {} })) }));
};

// A new pack of only looks for a set: names as above
export const newLooks = (names, { id, name }) => {
	const looks = { for: String(names.set ?? ''), name: '' };
	return { info: { id, name, short: '', author: '', version: 1, license: '' }, looks, teams: fromNames(names, looks), faces: null, masks: null, small: null, files: new Map(), work: null, origin: null };
};
// The names of an open pack, for looks of its teams
export const namesOf = (pack) => ({ set: pack.looks?.for ?? pack.info.id, name: pack.looks?.name ?? pack.info.name,
	teams: pack.teams.map((t) => ({ code: t.code, name: t.name, short: t.short, men: t.men.map((m) => [text(m.first), text(m.last), m.number, m.position]) })) });
// The sets in a file of names that the game wrote, [] when it is none
export const readNames = (bytes) => {
	try {
		const all = JSON.parse(decode(bytes));
		return all.nhl95_names === 1 ? all.sets.filter((s) => isObject(s) && typeof s.set === 'string' && Array.isArray(s.teams)) : [];
	} catch {
		return [];
	}
};

const fromDatabases = (rules, info, files) => {
	const missing = DATABASES.filter((name) => !files.has(name));
	if (missing.length) throw new PackError(`The pack is damaged: ${missing[0]} is missing.`);
	let rows;
	try {
		rows = readTeams(rules, files);
	} catch {
		throw new PackError('The pack is damaged: its databases cannot be read.');
	}
	if (!Array.isArray(info.teams) || rows.length !== info.teams.length) throw new PackError('The pack is damaged: its databases are of other teams.');
	const colors = { home: files.get('homepals.bin'), away: files.get('awaypals.bin') };
	let own = 0;
	return rows.map((row, t) => {
		const { code, original = -1, swap = false } = info.teams[t];
		const places = new Map(row.men.map((m) => [m.place, newId()]));
		const team = { id: newId(), code, name: row.name, short: row.short, division: row.division, ratings: row.ratings, original: rules.originals[original] ?? null, swap: swap === true, more: {},
			looks: { jerseys: [] }, men: row.men.map(({ place, ...m }) => ({ id: places.get(place), ...m, more: {} })),
			lines: Object.fromEntries(Object.entries(row.lines).map(([unit, men]) => [unit, men.map((p) => places.get(p))])) };
		const kit = info.kits?.[code] ?? (info.teams.some((o) => o.code === team.original) ? undefined : info.kits?.[team.original]);
		if (kit) {
			Object.assign(team.looks, { pattern: String(kit.stripe ?? '').toLowerCase(), pads: String(kit.pads ?? '').toLowerCase(), leather: kit.leather });
			if (kit.gloves) team.looks.gloves = kit.gloves;
		}
		for (const [side, colored] of [['home', kit?.home], ['away', kit?.road]]) {
			const jersey = { id: side };
			rules.jersey.forEach((part, i) => { if (colored) jersey[part] = colored[i]; });
			if (original < 0) jersey.classic = btoa(String.fromCharCode(...colors[side].subarray(own * 0x1c0, (own + 1) * 0x1c0)));
			if (colored || original < 0) team.looks.jerseys.push(jersey);
		}
		own += original < 0;
		return team;
	});
};

const fromTables = (rules, files, notes) => {
	for (const name of ['teams.json', 'players.csv']) if (!files.has(name)) throw new PackError(`The pack has no ${name}.`);
	const list = json(files, 'teams.json');
	const rows = Array.isArray(list) ? list : list?.teams;
	if (!Array.isArray(rows)) throw new PackError('The pack\'s teams.json cannot be read.');
	const teams = rows.filter(isObject).map((row) => {
		const looks = { jerseys: (Array.isArray(row.jerseys) ? row.jerseys : []).filter(isObject).map((j) => ({ ...j })) };
		for (const key of ['pattern', 'pads', 'leather', 'gloves']) if (row[key] !== undefined) looks[key] = row[key];
		const name = typeof row.name === 'string' ? row.name.trim() : '';
		return { id: newId(), code: String(row.code ?? ''), name, short: typeof row.short === 'string' ? row.short.trim() : name.slice(0, rules.limits.team_short).trim(),
			division: rules.divisions.includes(row.division) ? row.division : rules.divisions[0], ratings: { ...rules.team_ratings, ...(isObject(row.ratings) ? row.ratings : {}) },
			original: row.original ?? null, swap: row.swap === true, looks, men: [], lines: {}, more: Object.fromEntries(Object.entries(row).filter(([key]) => !TEAM_KEYS.includes(key))) };
	});
	if (teams.length < rows.length) notes.push(`${rows.length - teams.length} rows of teams.json are no teams and were left out.`);
	const byCode = new Map(teams.map((team) => [team.code, team]).reverse());
	readMen(rules, table(decode(files.get('players.csv'))), (code) => byCode.get(code), notes, 'players.csv ');
	if (files.has('lines.csv')) readLines(rules, table(decode(files.get('lines.csv'))), byCode, notes);
	// two teams of one code, which a work file keeps apart (standIns)
	const codes = files.has('work.json') ? json(files, 'work.json')?.codes : null;
	for (const team of teams) if (typeof codes?.[team.code] === 'string') team.code = codes[team.code];
	return teams;
};

// The rows of players.csv, or of a table that somebody pasted, into the teams that `find` gives for their codes
export const readMen = (rules, { columns, rows }, find, notes, from = '') => {
	const lacking = rules.needed.filter((name) => name !== 'team' && !columns.includes(name));
	if (lacking.length) {
		notes.push(`${from || 'The table '}has no column "${lacking[0]}".`);
		return [];
	}
	const known = new Set([...rules.needed, 'hand', 'overall', ...Object.keys(rules.ratings), ...rules.countsOf('skater'), ...rules.countsOf('goalie')]);
	const added = [];
	for (const { row, cells } of rows) {
		const team = find((cells.team ?? '').toUpperCase());
		if (!team) {
			notes.push(`${from}row ${row} was left out: there is no team ${(cells.team ?? '').slice(0, 20)}.`);
			continue;
		}
		const position = rules.positions[(cells.position ?? '').toUpperCase()] ?? cells.position ?? '';
		const hand = (cells.hand ?? 'L').toUpperCase().slice(0, 1);
		const man = { id: newId(), first: cells.first ?? '', last: cells.last ?? '', number: number(cells.number ?? ''), position, hand, ratings: {}, stats: {}, more: {} };
		const kind = rules.kind(man);
		man.ratings = fullRatings(rules, man, Object.fromEntries(['overall', ...rules.ratingsOf(kind)].filter((name) => name in cells).map((name) => [name, number(cells[name])])));
		for (const name of rules.countsOf(kind)) if (name in cells && cells[name] !== '0') man.stats[name] = number(cells[name]);
		for (const name of columns) if (!known.has(name) && cells[name]) man.more[name] = cells[name];
		team.men.push(man);
		added.push(man);
	}
	return added;
};

// The man of a line by number, last name, whole name, or number and last name, as the game finds him
const called = (team, goalies, text) => {
	const it = text.toLowerCase();
	return team.men.filter((m) => (m.position === 'G') === goalies
		&& [String(m.number), m.last.toLowerCase(), `${m.first} ${m.last}`.toLowerCase(), `${m.number} ${m.last}`.toLowerCase()].includes(it));
};

const readLines = (rules, { columns, rows }, byCode, notes) => {
	const at = columns.indexOf('players');
	if (!columns.includes('team') || !columns.includes('unit') || at < 0) {
		notes.push('lines.csv needs the columns team, unit and players. The game makes the lines.');
		return;
	}
	for (const { row, cells, all } of rows) {
		const team = byCode.get((cells.team ?? '').toUpperCase());
		const unit = (cells.unit ?? '').toLowerCase().replaceAll(' ', '');
		const names = all.slice(at);
		while (names.length && !names.at(-1)) names.pop();
		const found = team && rules.lines[unit] ? names.map((name) => called(team, unit === 'goalies', name)) : [];
		const men = found.map((f) => f[0]?.id);
		const fits = found.length === rules.lines[unit]?.[1] || (unit === 'goalies' && found.length === 1);
		if (!fits || found.some((f) => f.length !== 1) || (new Set(men).size < men.length && unit !== 'attackers') || team.lines[unit]) {
			notes.push(`lines.csv row ${row} does not fit${team ? ` ${team.code}'s players` : ''} and was left out. The game makes that line.`);
			continue;
		}
		team.lines[unit] = men;
	}
};

// What a match is played with, as a text to compare: two packs alike in it have the same databases
export const played = (pack) => JSON.stringify(pack.teams.map((t) => [t.code, t.name, t.short, t.division, t.ratings, t.original, t.swap, t.looks, t.more,
	t.men.map(({ id, ...m }) => m), Object.entries(t.lines).map(([unit, men]) => [unit, men.map((id) => t.men.findIndex((m) => m.id === id))])]));

// ---------------------------------------------------------------------------------------------
// back into files
// ---------------------------------------------------------------------------------------------

const same = (a, b) => JSON.stringify(a) === JSON.stringify(b);
const rows = (list) => '[\n' + list.map((v) => '\t\t' + JSON.stringify(v)).join(',\n') + '\n\t]';
const named = (object) => '{\n' + Object.entries(object).map(([k, v]) => `\t\t${JSON.stringify(k)}: ${JSON.stringify(v)}`).join(',\n') + '\n\t}';
// A line for each team, so that people can read it
const pretty = (object) => encode('{\n' + Object.entries(object).map(([k, v]) => `\t${JSON.stringify(k)}: ${Array.isArray(v) ? rows(v) : isObject(v) && k !== 'contents' ? named(v) : JSON.stringify(v)}`).join(',\n') + '\n}\n');
const sha = async (bytes) => [...new Uint8Array(await crypto.subtle.digest('SHA-256', bytes))].map((b) => b.toString(16).padStart(2, '0')).join('');

const text = (v) => shown(String(v).trim()) ?? String(v).trim();

// The names in the lists of faces and masks with the letters of players.csv, as the game finds a man by what is there: Šimek is Simek.
// Gives a function for the rows of such a list
const lettered = (pack) => {
	const men = pack.teams.flatMap((team) => team.men.map((m) => ({ code: ` (${team.code.toLowerCase()})`, was: `${m.first} ${m.last}`.trim().toLowerCase(), is: `${text(m.first)} ${text(m.last)}`.trim().toLowerCase() })));
	const names = new Map();
	const add = (from, to) => names.set(from, [...names.get(from) ?? [], to]);
	for (const { code, was, is } of men) {
		if (was === is) continue;
		// with his team where somebody else has that name already
		add(was, men.some((o) => o.is === is && o.was !== was) ? is + code : is);
		add(was + code, is + code);
	}
	if (!names.size) return (rows) => rows;
	return (rows) => {
		const all = Object.entries(rows).flatMap(([name, row]) => (names.get(name) ?? [name]).map((to) => [to, row, name.endsWith(')')]));
		return Object.fromEntries([...all.filter((r) => !r[2]), ...all.filter((r) => r[2])].map(([name, row]) => [name, row]));      // the row of a man of one team comes before one for all
	};
};

// Two teams of one code are a mistake, but the maker's own file may have it, and its tables know a team by nothing else: {the code there: the real one}
const standIns = (pack) => Object.fromEntries(pack.teams.flatMap((team, i) => (pack.teams.findIndex((t) => t.code === team.code) < i ? [[`${team.code}~${i}`, team.code]] : [])));

const teamRow = (rules, team) => {
	const row = { code: team.code, name: text(team.name), short: text(team.short), division: team.division };
	if (!same(team.ratings, rules.team_ratings)) row.ratings = team.ratings;
	if (team.original) Object.assign(row, { original: team.original, ...(team.swap ? { swap: true } : {}) });
	const { jerseys, ...looks } = team.looks;
	Object.assign(row, looks, jerseys.length ? { jerseys } : {});
	return { ...row, ...team.more };
};

const playersTable = (rules, pack) => {
	const all = pack.teams.flatMap((team) => team.men.map((m) => [team, m]));
	const counts = [...new Set([...rules.countsOf('skater'), ...rules.countsOf('goalie')])].filter((name) => all.some(([, m]) => m.stats[name]));
	const more = [...new Set(all.flatMap(([, m]) => Object.keys(m.more)))];
	const ratings = Object.keys(rules.ratings);
	return csv([['team', 'number', 'first', 'last', 'position', 'hand', ...ratings, ...counts, ...more],
		...all.map(([team, m]) => [team.code, m.number, text(m.first), text(m.last), m.position, m.hand, ...ratings.map((n) => m.ratings[n]), ...counts.map((n) => m.stats[n]), ...more.map((n) => m.more[n])])]);
};

const linesTable = (rules, pack) => {
	const out = [['team', 'unit', 'players']];
	for (const team of pack.teams) {
		for (const unit of Object.keys(rules.lines)) {
			const men = team.lines[unit]?.map((id) => team.men.find((m) => m.id === id));
			if (!men?.length || men.includes(undefined)) continue;
			// the shortest way to call each that means him alone
			const names = men.map((m) => [String(m.number), `${m.number} ${text(m.last)}`, text(`${m.first} ${m.last}`)].find((name) => called({ men: team.men.map((o) => ({ ...o, first: text(o.first), last: text(o.last) })) }, unit === 'goalies', name).length === 1));
			if (!names.includes(undefined)) out.push([team.code, unit, ...names]);
		}
	}
	return csv(out);
};

// The name of a picture of the pack, which may be there as WebP in place of PNG
export const picture = (pack, kind, name) => {
	if (!name) return null;
	const file = `${kind}/${String(name).normalize('NFC').split('/').pop()}`;
	return [file, file.replace(/\.[^.]+$/, '.webp'), file.replace(/\.[^.]+$/, '.png')].find((n) => pack.files.has(n)) ?? null;
};

// The row of a man in the pack's list, and his name there: of his team first, as in view/hd/faces.gd
export const rowOf = (pack, kind, team, man) => {
	const name = `${man.first} ${man.last}`.trim().toLowerCase();
	const book = pack[kind] ?? {};
	for (const key of [`${name} (${team.code.toLowerCase()})`, name]) if (isObject(book[key])) return { key, row: book[key] };
	return { key: name, row: null };
};

const has = (pack, kind, team, man) => {
	const { row } = rowOf(pack, kind, team, man);
	return Boolean(row && (row.shape === 'helmet' || picture(pack, kind, row.file) || picture(pack, kind, row.photo)));
};

// The files of a team's logo: {'': name, dark: name, light: name, chest...}. In finished databases those of a club of the
// original game go by its code there: TB for a team TBL.
export const logosOf = (pack, team) => {
	const out = {};
	const old = pack.teams.some((t) => t.code === team.original) ? team.code : team.original;
	for (const name of pack.files.keys()) {
		if (!name.startsWith('logos/')) continue;
		const stem = name.slice(6).replace(/\.[^.]+$/, '');
		const plain = pack.info.tag && stem.startsWith(pack.info.tag + '-') ? stem.slice(pack.info.tag.length + 1) : stem;
		const [code, ...which] = plain.split('-');
		if (code === team.code || (code === old && !out[which.join('-')])) out[which.join('-')] = name;
	}
	return out;
};

// What such a file is called for a team, with the letters of the pack where it had them
export const logoName = (pack, team, which, before, code = team.code) => {
	const tag = pack.info.tag && before.slice(6).startsWith(`${pack.info.tag}-`) ? `${pack.info.tag}-` : '';
	return `logos/${tag}${code}${which && '-' + which}${before.slice(before.lastIndexOf('.'))}`;
};

// What is counted in a pack: {kind: {all: [team or [team, man]], has(one), team(one)}}
export const parts = (pack) => {
	const men = pack.teams.flatMap((team) => team.men.map((m) => [team, m]));
	const ofTeams = (test) => ({ all: pack.teams, has: test, team: (t) => t });
	const ofMen = (all, test) => ({ all, has: test, team: ([t]) => t });
	const all = {
		logos: ofTeams((t) => t.original || Object.keys(logosOf(pack, t)).some((which) => !which.startsWith('chest'))),
		jerseys: ofTeams((t) => t.original || t.looks.jerseys.length > 0),
		statistics: ofMen(men, ([, m]) => m.stats.games > 0),
		faces: ofMen(men.filter(([, m]) => m.position !== 'G'), ([t, m]) => has(pack, 'faces', t, m)),
		masks: ofMen(men.filter(([, m]) => m.position === 'G'), ([t, m]) => has(pack, 'masks', t, m)),
	};
	if (pack.looks) delete all.jerseys, delete all.statistics;
	return all;
};

// How much it holds, [so many, of so many], counted as tools/roster-pack.py does
export const contents = (pack) => Object.fromEntries(Object.entries(parts(pack)).map(([kind, { all, has: test }]) => [kind, [all.filter(test).length, all.length]]));

// The files of the pack, pack.json first. people: with faces and masks, which are made from photos of others.
// Finished databases go back as they came, when nothing that they hold has changed.
// work: also what the pictures were made from, for the maker's own file.
export const save = async (rules, pack, { people = true, work = false } = {}) => {
	const files = new Map([['pack.json', null]]);
	const codes = work ? standIns(pack) : {};
	const keeps = pack.origin?.files && pack.origin.id === pack.info.id && pack.origin.played === played(pack);
	const { format, id, ...rest } = pack.info;
	const info = { format: keeps ? 1 : 2, id, ...rest };
	if (pack.looks) {
		Object.assign(info, { needs: ['looks'], for: pack.looks.for, contents: contents(people ? pack : { ...pack, faces: null, masks: null }) });
		delete info.set;
		files.set('names.json', encode(JSON.stringify(namesOf(pack))));
	} else if (keeps) {
		for (const [name, bytes] of pack.origin.files) files.set(name, bytes);
	} else {
		const it = { ...pack, teams: pack.teams.map((team, i) => (codes[`${team.code}~${i}`] === undefined ? team : { ...team, code: `${team.code}~${i}` })) };
		files.set('teams.json', encode('{"teams": [\n  ' + it.teams.map((team) => JSON.stringify(teamRow(rules, team))).join(',\n  ') + '\n]}\n'));
		files.set('players.csv', encode(playersTable(rules, it)));
		const lines = linesTable(rules, it);
		if (lines.includes('\n', lines.indexOf('\n') + 1)) files.set('lines.csv', encode(lines));
		// a number of its own only for packs that had one before
		if (info.set !== undefined && !(pack.origin?.id === id && ((info.set >= 1 && info.set <= 4) || (info.set >= rules.set_numbers.seasons[0] && info.set <= rules.set_numbers.seasons[1])))) delete info.set;
	}
	if (pack.small) files.set('classic.json', encode(JSON.stringify(pack.small)));
	const used = new Set();
	const inLetters = lettered(pack);
	for (const kind of ['faces', 'masks']) {
		if (!pack[kind] || !people) continue;
		// the list is always there, also when it is empty: an update without one would bring the old ones back
		files.set(`${kind}/${kind}.json`, encode(JSON.stringify({ version: 1, [kind]: inLetters(pack[kind]) }, null, '\t')));
		for (const row of Object.values(pack[kind])) for (const part of ['file', 'photo']) used.add(picture(pack, kind, row?.[part]));
	}
	const named = new Map();
	for (const team of keeps ? [] : pack.teams) {
		for (const [which, name] of Object.entries(logosOf(pack, team))) named.set(name, logoName(pack, team, which, name));
	}
	for (const [name, bytes] of pack.files) if (name.startsWith('logos/') || used.has(name) || (work && name.startsWith('work/'))) files.set(named.get(name) ?? name, bytes);
	if (work) {
		const { faces, masks, ...rows } = workOf(pack);
		files.set('work.json', encode(JSON.stringify({ ...rows, faces: inLetters(faces), masks: inLetters(masks), ...(Object.keys(codes).length ? { codes } : {}) })));
	}
	if (keeps) {
		Object.assign(info, pack.origin.tables);
		const sums = {};
		for (const [name, bytes] of files) if (DATABASES.includes(name) || name === 'classic.json') sums[name] = await sha(bytes);
		info.files = sums;
		info.contents = contents(people ? pack : { ...pack, faces: null, masks: null });
		info.contents.logos[0] = Math.min(info.contents.logos[1], info.contents.logos[0] + pack.origin.lent);
	}
	files.set('pack.json', pretty(info));
	return files;
};

// All that a pack says, but for its version: two alike need no new version
const said = (pack) => {
	const { version, ...info } = pack.info;
	return JSON.stringify([info, played(pack), pack.faces, pack.masks, pack.small, [...pack.files].filter(([name]) => !name.startsWith('work/')).map(([name, bytes]) => [name, bytes.length])]);
};

export const isChanged = (pack) => !pack.origin || pack.origin.said !== said(pack);

// The version that the pack gets when it is saved now: the next one after the one that it was opened from, if anything has changed
export const nextVersion = (pack) => {
	const from = pack.origin?.id === pack.info.id ? pack.origin.version : 0;
	return isChanged(pack) && pack.info.version <= from ? from + 1 : Math.max(pack.info.version, from);
};

// After this the pack as it is now is the one that changes are counted from
export const settle = (pack) => {
	pack.origin = { ...(pack.origin ?? { format: 2 }), id: pack.info.id, version: pack.info.version, said: said(pack) };
};
