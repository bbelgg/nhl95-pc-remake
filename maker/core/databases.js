// The teams and players of a pack of `format` 1, out of the databases of the original game (loaders/Database.gd).

const TEAM = 0x2e8;
const MAN = 0x34;
const OPEN = 100; // an empty place of the lines
// where the statistics are in a record of CAREER.DB, in the order of pack-rules.json, and how many words a part has
const WORDS = { skater: [[0, 1, 2, 4, 5, 6, 7, 8], 9], goalie: [[0, 1, 2, 3, 4, 6, 7, 9], 11] };

const text = (bytes, at, most) => {
	let out = '';
	for (let i = at; i < at + most && bytes[i]; i++) out += String.fromCharCode(bytes[i]);
	return out.trim();
};
const view = (bytes) => new DataView(bytes.buffer, bytes.byteOffset, bytes.byteLength);

// Older packs gave a goalie a skater's room for his statistics, so the end of his record is the next man's
// (RosterSets.space_goalies): {start of a record: its bytes}
const rooms = (key, career) => {
	const starts = new Set();
	for (let k = 0; k + MAN <= key.byteLength; k += MAN) starts.add(key.getInt32(k + 0x28, true));
	const order = [...starts].filter((at) => at >= 0 && at < career.byteLength).sort((a, b) => a - b);
	return new Map(order.map((at, i) => [at, (order[i + 1] ?? career.byteLength) - at]));
};

// [{short code, name, short, division, ratings, men: [{place, first, ..., ratings, stats}], lines: {unit: [place]}}]
export const readTeams = (rules, files) => {
	const teams = files.get('teams.db');
	const key = view(files.get('key.db'));
	const names = files.get('key.db');
	const att = files.get('att.db');
	const career = view(files.get('career.db'));
	const room = rooms(key, career);
	const all = view(teams);
	const out = [];
	for (let at = 0; at + TEAM <= teams.length; at += TEAM) {
		const team = { code: text(teams, at, 5), name: text(teams, at + 5, 21), short: text(teams, at + 0x1a, 13), division: rules.divisions[teams[at + 0x27]] ?? rules.divisions[0],
			ratings: Object.fromEntries(Object.keys(rules.team_ratings).map((name, i) => [name, teams[at + 0x2dc + i]])), men: [], lines: {} };
		for (let place = 0; place < 28; place++) {
			const k = all.getInt32(at + 0x4c + place * 4, true);
			if (k < 0 || k + MAN > key.byteLength) continue;
			const kind = place > 24 ? 'goalie' : 'skater';
			const a = key.getInt32(k + 0x24, true);
			const c = key.getInt32(k + 0x28, true);
			const man = { place, first: text(names, k + 3, 16), last: text(names, k + 0x13, 16), number: names[k + 1], position: String.fromCharCode(names[k + 2]),
				hand: att[a] ? 'L' : 'R', ratings: {}, stats: {} };
			for (const [name, byte] of rules.ways[kind]) man.ratings[name] = ((att[a + byte] ?? 8) + 5) * 5;
			const [words, size] = WORDS[kind];
			[...'01'].forEach((part) => rules.statistics[kind].forEach((name, i) => {
				const word = (words[i] + part * size) * 2;
				const value = word + 2 <= (room.get(c) ?? 0) ? career.getInt16(c + word, true) : 0;
				if (value) man.stats[(part === '1' ? rules.statistics.playoffs : '') + name] = value;
			}));
			team.men.push(man);
		}
		for (const [unit, [from, many]] of Object.entries(rules.lines)) {
			const places = [...teams.subarray(at + 0xbc + from, at + 0xbc + from + many)];
			if (places.every((p) => p < OPEN && team.men.some((m) => m.place === p))) team.lines[unit] = places;
		}
		out.push(team);
	}
	return out;
};
