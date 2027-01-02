// Changes of a pack that reach further than one field: lines, logos, faces and masks follow their men and teams.

import { replace } from './lines.js';
import { logoName, logosOf, newId, picture, rowOf } from './pack.js';
import { overall } from './rules.js';
import { BEARDS, HAIR, LENGTHS } from './face.js';
import { sweep, workOf } from './work.js';

const KINDS = ['faces', 'masks'];          // lists with a row for a man

// [[team, man]...] of his name
const namesakes = (pack, man) => pack.teams.flatMap((t) => t.men.filter((m) => m.id !== man.id && `${m.first} ${m.last}`.toLowerCase() === `${man.first} ${man.last}`.toLowerCase()).map((m) => [t, m]));

// His rows in the lists of faces and masks, to be put back under his new name or team
const takeRows = (pack, team, man) => KINDS.map((kind) => {
	const { key, row } = rowOf(pack, kind, team, man);
	if (!row) return null;
	const own = key.endsWith(')');
	const work = workOf(pack)[kind][key];
	if (own || !namesakes(pack, man).length) {
		delete pack[kind][key];
		delete pack.work[kind][key];
	}
	return { kind, own, row, work };
});
const putRows = (pack, team, man, taken) => {
	for (const it of taken) {
		if (!it) continue;
		const name = `${man.first} ${man.last}`.trim().toLowerCase();
		const key = it.own || pack[it.kind][name] ? `${name} (${team.code.toLowerCase()})` : name;
		pack[it.kind][key] = typeof it.row.name === 'string' ? { ...it.row, name: `${man.first} ${man.last}` } : it.row;
		if (it.work) workOf(pack)[it.kind][key] = it.work;
	}
};
// He has a new name that others have too, maybe only until the other half of it is written. Their picture is not his: it stays with their teams
const leaveTheirs = (pack, team, man, taken) => {
	const others = namesakes(pack, man);
	if (!others.length || others.some(([t]) => t === team)) return;
	const name = `${man.first} ${man.last}`.trim().toLowerCase();
	KINDS.forEach((kind, i) => {
		if (taken[i]) return;
		for (const rows of [pack[kind], workOf(pack)[kind]]) {
			if (!rows?.[name]) continue;
			for (const [t] of others) rows[`${name} (${t.code.toLowerCase()})`] ??= rows[name];
			delete rows[name];
		}
	});
};

export const setMan = (rules, pack, team, man, field, value) => {
	if (field === 'first' || field === 'last') {
		const rows = takeRows(pack, team, man);
		man[field] = value;
		leaveTheirs(pack, team, man, rows);
		putRows(pack, team, man, rows);
	} else if (field === 'position') {
		const before = rules.kind(man);
		if (value !== man.position && [value, man.position].some((p) => p === 'G' || p === 'D')) replace(rules, team, man);
		man.position = value;
		const kind = rules.kind(man);
		if (kind !== before) {
			const level = overall(rules, { ...man, position: before === 'goalie' ? 'G' : 'C' });
			man.ratings = { ...rules.defaults(kind), ...Object.fromEntries(rules.ratingsOf(kind).filter((name) => name in man.ratings).map((name) => [name, man.ratings[name]])) };
			setOverall(rules, man, level);
			man.stats = Object.fromEntries(Object.entries(man.stats).filter(([name]) => rules.countsOf(kind).includes(name)));
		}
	} else if (rules.ratings[field]) {
		man.ratings[field] = value;
	} else if (rules.countsOf(rules.kind(man)).includes(field)) {
		if (value) man.stats[field] = value;
		else delete man.stats[field];
	} else {
		man[field] = value;
	}
};

// Every main rating goes up or down by the same, so that a man stays as he is, only better or worse
export const setOverall = (rules, man, wanted) => {
	if (!Number.isFinite(wanted)) return;
	const { least, most, step } = rules.rating;
	const names = rules.ratingsOf(rules.kind(man), true);
	const at = (v) => Math.min(most, Math.max(least, Math.round(v / step) * step));
	for (let again = 0; again < 20; again++) {
		const off = wanted - overall(rules, man);
		if (Math.abs(off) < step / 2) return;
		const before = JSON.stringify(man.ratings);
		for (const name of names) man.ratings[name] = at(man.ratings[name] + (Math.abs(off) < step ? Math.sign(off) * step : off));
		if (Math.abs(wanted - overall(rules, man)) >= Math.abs(off) || before === JSON.stringify(man.ratings)) {
			man.ratings = JSON.parse(before);
			return;
		}
	}
};

export const addMan = (rules, team, man) => {
	const it = { id: newId(), first: '', last: '', position: 'C', hand: 'L', stats: {}, more: {}, ...man, number: man.number ?? freeNumber(team) };
	it.ratings = { ...rules.defaults(rules.kind(it)), ...man.ratings };
	team.men.push(it);
	return it;
};

const freeNumber = (team) => {
	for (let n = 2; n < 100; n++) if (!team.men.some((m) => m.number === n)) return n;
	return 99;
};

export const removeMan = (rules, pack, team, man) => {
	takeRows(pack, team, man);
	replace(rules, team, man);
	team.men.splice(team.men.indexOf(man), 1);
};

export const moveMan = (rules, pack, from, man, to) => {
	const rows = takeRows(pack, from, man);
	replace(rules, from, man);
	from.men.splice(from.men.indexOf(man), 1);
	to.men.push(man);
	putRows(pack, to, man, rows);
};

// The team that has a code already, or undefined. Its logos go by it, so nobody else may have it even for a moment
export const ownerOfCode = (pack, team, code) => pack.teams.find((t) => t !== team && t.code === code);

export const setCode = (pack, team, code) => {
	if (ownerOfCode(pack, team, code)) return;
	const before = team.code;
	const logos = logosOf(pack, team);
	const rename = new Map();
	for (const [which, name] of Object.entries(logos)) rename.set(name, logoName(pack, team, which, name, code));
	pack.files = new Map([...pack.files].map(([name, bytes]) => [rename.get(name) ?? name, bytes]));
	const end = ` (${before.toLowerCase()})`;
	const renamed = (rows) => Object.fromEntries(Object.entries(rows).map(([name, row]) => [name.endsWith(end) ? `${name.slice(0, -end.length)} (${code.toLowerCase()})` : name, row]));
	const work = workOf(pack);
	for (const kind of KINDS) {
		if (pack[kind]) pack[kind] = renamed(pack[kind]);
		work[kind] = renamed(work[kind]);
	}
	work.logos = Object.fromEntries(Object.entries(work.logos).map(([name, row]) => [name === before || name.startsWith(`${before}-`) ? code + name.slice(before.length) : name, row]));
	if (pack.small?.teams[before]) {
		pack.small.teams = Object.fromEntries(Object.entries(pack.small.teams).map(([name, row]) => [name === before ? code : name, row]));
	}
	team.code = code;
};

export const removeTeam = (pack, team) => {
	for (const man of team.men) takeRows(pack, team, man);
	for (const name of Object.values(logosOf(pack, team))) pack.files.delete(name);
	if (pack.small) delete pack.small.teams[team.code];
	for (const name of Object.keys(workOf(pack).logos)) if (name === team.code || name.startsWith(`${team.code}-`)) delete pack.work.logos[name];
	sweep(pack);
	pack.teams.splice(pack.teams.indexOf(team), 1);
};

// A code that no team has, from the name: Northport Owls gives NOR
export const freeCode = (pack, name) => {
	const letters = name.normalize('NFD').toUpperCase().replace(/[^A-Z0-9]/g, '') || 'TEAM';
	const taken = new Set(pack.teams.map((t) => t.code));
	for (const code of [letters.slice(0, 3), letters.slice(0, 4), ...Array.from({ length: 99 }, (_, i) => letters.slice(0, 2) + (i + 1))]) if (!taken.has(code)) return code;
	return '';
};

export const addTeam = (rules, pack, { name, colors = ['navy', 'gold'] }) => {
	const team = { id: newId(), code: freeCode(pack, name), name, short: name.slice(0, rules.limits.team_short).trim(), division: rules.divisions[pack.teams.length % rules.divisions.length],
		ratings: { ...rules.team_ratings }, original: null, swap: false, more: {}, men: [], lines: {}, looks: { pattern: rules.patterns[pack.teams.length % rules.patterns.length],
			pads: rules.pads[pack.teams.length % rules.pads.length], jerseys: [
				{ id: 'home', body: 'white', shoulders: colors[0], stripe: colors[0], stripe2: colors[1], helmet: 'white', pants: colors[0] },
				{ id: 'away', body: colors[0], stripe: colors[1], stripe2: 'white', pants: colors[0] }] } };
	pack.teams.push(team);
	return team;
};

// A man's face or mask away for good, or only his face on the ice ("card": the photo on the goal card stays)
export const dropPicture = (pack, kind, team, man, card = false) => {
	const { key, row } = rowOf(pack, kind, team, man);
	if (!row) return;
	if (kind === 'masks') {
		delete pack.masks[key];
		return;
	}
	const { file, look, ...rest } = row;
	pack.faces[key] = card && row.photo ? { ...rest, none: true } : { ...(row.name ? { name: row.name } : {}), none: true };
};

// The same pack under another ID: a pack of its own, with no number and no letters before its logos' names
export const asNew = (pack, id, name) => {
	const { tag } = pack.info;
	if (tag) pack.files = new Map([...pack.files].map(([file, bytes]) => [file.startsWith(`logos/${tag}-`) ? 'logos/' + file.slice(7 + tag.length) : file, bytes]));
	delete pack.info.tag;
	delete pack.info.set;
	Object.assign(pack.info, { id, name, short: name.slice(0, 12).trim(), version: 1 });
	pack.origin = null;
};

export const idFrom = (name) => {
	const id = name.normalize('NFD').toLowerCase().replace(/\p{M}/gu, '').replace(/[^a-z0-9]+/g, '_').replace(/^_+|_+$/g, '').slice(0, 40);
	return id.length < 3 ? `${id || 'my'}_league` : id;
};

// The men with a face whose overall is under this, to make a pack smaller: [[team, man]...]
export const facesUnder = (rules, pack, level) => pack.teams.flatMap((team) => team.men.filter((man) => {
	const { row } = man.position === 'G' ? { row: null } : rowOf(pack, 'faces', team, man);
	return row && (row.file || row.photo) && overall(rules, man) < level;
}).map((man) => [team, man]));

// A man's pictures into the pack, in place of those he had: parts {file: bytes, photo: bytes}. Gives the names for his row.
// A picture that another man has too stays.
export const putPictures = (pack, kind, key, parts) => {
	pack[kind] ??= {};
	const others = new Set(Object.entries(pack[kind]).filter(([name]) => name !== key).flatMap(([, row]) => [picture(pack, kind, row?.file), picture(pack, kind, row?.photo)]));
	for (const part of ['file', 'photo']) {
		const old = picture(pack, kind, pack[kind][key]?.[part]);
		if (old && !others.has(old)) pack.files.delete(old);
	}
	const plain = key.normalize('NFD').replace(/\p{M}/gu, '').replace(/[^a-z0-9]+/g, '-').replace(/^-+|-+$/g, '') || 'player';
	const free = (stem) => ['', '-photo'].every((end) => ['png', 'webp'].every((type) => !pack.files.has(`${kind}/${stem}${end}.${type}`)));
	let stem = plain;
	for (let n = 2; !free(stem); n++) stem = `${plain}-${n}`;
	const names = {};
	for (const [part, bytes] of Object.entries(parts)) {
		if (!bytes) continue;
		names[part] = `${stem}${part === 'photo' ? '-photo' : ''}.png`;
		pack.files.set(`${kind}/${names[part]}`, bytes);
	}
	return names;
};

// An assistant's "player,hair,length,beard" lines: {styles: [[team, man, {hair, length, beard}]...], odd: the lines that were not understood}
export const readHair = (pack, text) => {
	const styles = [];
	const odd = [];
	for (const line of text.split(/\r?\n/)) {
		const parts = line.replace(/^[\s|*-]+|[\s|]+$/g, '').split(/\s*[,|;\t]\s*/);
		if (parts.length < 4) continue;
		const [hair, length, beard] = parts.slice(-3).map((w) => w.toLowerCase());
		if (![hair, length, beard].some((w) => HAIR[w] || LENGTHS[w] || BEARDS[w])) continue;       // a headline or a sentence
		const mine = manOfFile(pack, parts.slice(0, -3).join(' ').replace(/["']/g, '') + '.');
		const color = HAIR[hair === 'grey' ? 'gray' : hair] ?? (/^#[0-9a-f]{6}$/.test(hair) ? hair : null);
		if (!mine || !color || !LENGTHS[length] || !BEARDS[beard]) odd.push(line.trim());
		else styles.push([...mine, { hair: color, length, beard }]);
	}
	return { styles, odd };
};

// Whose photo a file is, by its name: "Sten Thornfield.jpg", "sten-thornfield (OWL).png" or a last name that only one man has. [team, man] or null
export const manOfFile = (pack, file) => {
	const plain = (s) => s.normalize('NFD').replace(/\p{M}/gu, '').toLowerCase().replace(/[^a-z0-9]+/g, ' ').trim();
	const words = plain(file.replace(/\.[^.]+$/, '').replace(/[-_ ]photo$/i, ''));
	const men = pack.teams.flatMap((team) => team.men.map((man) => [team, man]));
	const name = ([, m]) => plain(`${m.first} ${m.last}`);
	const only = (list) => (list.length === 1 ? list[0] : null);
	return only(men.filter((it) => `${name(it)} ${plain(it[0].code)}` === words)) ?? only(men.filter((it) => name(it) === words)) ?? only(men.filter(([, m]) => plain(m.last) === words))
		// "1995 card sten thornfield 12"
		?? only(men.filter((it) => ` ${words} `.includes(` ${name(it)} `)));
};
