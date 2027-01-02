// Who plays with whom. lineUp() gives the same lines as the game does (_line_up in rosters/PackBuild.gd), in whole numbers: those
// that the pack gives, and the rest made of the men who are in none of them. So the page can show them before the game has
// seen the pack. tests/maker/game.mjs compares the two.

// Units that are made and changed together: a man has one place in each group
export const GROUPS = { forwards: ['line1', 'line2', 'line3', 'line4'], pairs: ['pair1', 'pair2', 'pair3'], power: ['power1', 'power2'], kill: ['kill1', 'kill2'], goalies: ['goalies'], attackers: ['attackers'] };
export const groupOf = (unit) => Object.keys(GROUPS).find((name) => GROUPS[name].includes(unit));

// Bytes of ATT.DB that count for how good a man is
const WORTH = { F: [1, 2, 4, 6, 7, 9, 10, 11], D: [1, 2, 4, 5, 6, 9, 10, 11], G: [1, 2, 3, 4, 7, 10, 11] };
const whole = (a, b) => Math.trunc(a / b);
const n = (v) => (Number.isInteger(v) ? v : 0);

const kindOf = (man) => (man.position === 'G' || man.position === 'D' ? man.position : 'F');

// The bytes of his ratings, as in the database
const bytesOf = (rules, man) => {
	const out = {};
	for (const [name, byte] of rules.ways[rules.kind(man)]) out[byte] = whole(n(man.ratings[name]), 5) - 5;
	return out;
};

const worthOf = (man, bytes) => {
	const which = WORTH[kindOf(man)];
	const sum = which.reduce((all, b) => all + bytes[b], 0);
	const games = n(man.stats.games);
	return whole(sum * 840, which.length) + (man.position === 'G' ? 0 : whole(4200 * (n(man.stats.goals) + n(man.stats.assists)), games + 10)) + games * 21;
};
export const worth = (rules, man) => worthOf(man, bytesOf(rules, man));

// {unit: [id of a man]}, every unit: those that the team has of its own, and the game's for the rest. Fewer men than places: undefined.
export const lineUp = (rules, team) => {
	const men = team.men.filter((m) => m.position !== 'G');
	const goalies = team.men.filter((m) => m.position === 'G');
	const own = (unit, list) => team.lines[unit].map((id) => list.findIndex((m) => m.id === id));
	const bytes = men.map((m) => bytesOf(rules, m));
	const worths = men.map((m, i) => worthOf(m, bytes[i]));
	const points = men.map((m, i) => 1000 * (n(m.stats.goals) + n(m.stats.assists)) + bytes[i][10] + bytes[i][7]);
	const best = (pool, score) => [...pool].sort((a, b) => score[b] - score[a] || a - b);
	const pair = (two) => (two.length === 2 && men[two[0]].hand === 'R' && men[two[1]].hand !== 'R' ? [two[1], two[0]] : two);
	const numbers = [...men.keys()];
	const forwards = best(numbers.filter((i) => men[i].position !== 'D'), worths);
	const defenders = best(numbers.filter((i) => men[i].position === 'D'), worths);

	// those who have no place yet, and after them the others for a team that lacks men
	const told = Object.fromEntries(Object.keys(team.lines).map((unit) => [unit, own(unit, unit === 'goalies' ? goalies : men)]));
	const placed = new Set(Object.entries(told).flatMap(([unit, list]) => (/^(line|pair)/.test(unit) ? list : [])));
	const free = (pool) => pool.filter((i) => !placed.has(i));
	const again = (pool) => pool.filter((i) => placed.has(i));
	const made = forwardLines(men, free(forwards), again(forwards), worths, best, GROUPS.forwards.filter((unit) => !told[unit]).length);
	const lines = GROUPS.forwards.map((unit) => told[unit] ?? made.shift());
	const backs = [...free(defenders), ...again(defenders)];
	const pairs = GROUPS.pairs.map((unit) => told[unit] ?? pair(backs.splice(0, 2)));
	const side = new Map();
	for (const line of lines) line.forEach((i, s) => side.set(i, s));
	const dressed = [...side.keys()].filter((i) => i >= 0);
	const behind = [...new Set(pairs.flat())];

	const attack = men.map((m, i) => whole(3000 * n(m.stats.power_play_goals) + 1000 * (n(m.stats.goals) + n(m.stats.assists)), n(m.stats.games) + 10) * 100
		+ bytes[i][10] * 3 + bytes[i][7] + bytes[i][4] + bytes[i][9]);
	const defend = men.map((m, i) => bytes[i][11] * 1000 + n(m.stats.short_handed_goals) * 500 + n(m.stats.games));
	let used = new Set();
	const take = (pool, score, unit, count) => {
		const order = best(pool, score);
		for (const twice of [false, true]) {
			for (const i of order) {
				if (count <= 0 || unit.includes(i) || (!twice && used.has(i))) continue;
				unit.push(i);
				used.add(i);
				count--;
			}
		}
	};
	const ofSide = (...wanted) => dressed.filter((i) => wanted.includes(side.get(i)));
	const special = (name, score, first, many) => {
		used = new Set([1, 2].flatMap((k) => told[name + k] ?? []));
		return [1, 2].map((k) => {
			if (told[name + k]) return told[name + k];
			const unit = [];
			for (const sides of first) take(ofSide(...sides), score, unit, 1);
			take(dressed, score, unit, many - unit.length);
			const back = [];
			take(behind, score, back, 2);
			return [...unit, ...pair(back)];
		});
	};
	const power = special('power', attack, [[0], [1], [2]], 3);
	const kill = special('kill', defend, [[0, 2], [1]], 2);
	const nets = best(goalies.keys(), goalies.map((m) => n(m.stats.games) * 100000 + worthOf(m, bytesOf(rules, m))));
	let net = told.goalies ?? nets.slice(0, 2);
	if (net.length === 1) net = [...net, ...nets.filter((i) => i !== net[0]).slice(0, 1)];
	const extra = told.attackers ?? ([1, 0].map((k) => best(lines[k], points)[0]));

	const ids = (places, list = men) => places.map((i) => list[i]?.id);
	const out = {};
	lines.forEach((unit, k) => { out[`line${k + 1}`] = ids(unit); });
	pairs.forEach((unit, k) => { out[`pair${k + 1}`] = ids(unit); });
	power.forEach((unit, k) => { out[`power${k + 1}`] = ids(unit); });
	kill.forEach((unit, k) => { out[`kill${k + 1}`] = ids(unit); });
	out.goalies = ids(net, goalies);
	out.attackers = ids(extra);
	// a team that lacks men has open places
	for (const [unit, [, many]] of Object.entries(rules.lines)) while (out[unit].length < many) out[unit].push(undefined);
	return out;
};

// So many lines. The twelve best dress, but at least three centers. `others` play in a line already. Each place goes to its best man, and those left over to the side of their
// hand or to where a place is free.
const forwardLines = (men, forwards, others, worths, best, many) => {
	const dressed = forwards.slice(0, many * 3);
	for (const i of forwards.slice(many * 3)) {
		if (men[i].position !== 'C' || dressed.filter((k) => men[k].position === 'C').length >= Math.min(3, many)) continue;
		const out = dressed.findLastIndex((k) => men[k].position !== 'C');
		if (out >= 0) dressed.splice(out, 1);
		dressed.push(i);
	}
	const places = { L: [], C: [], R: [] };
	const waiting = [];
	for (const i of dressed) (places[men[i].position]?.length < many ? places[men[i].position] : waiting).push(i);
	for (const i of waiting) {
		const free = [...(men[i].position !== 'L' && men[i].hand !== 'R' ? 'LRC' : 'RLC')].find((s) => places[s].length < many);
		if (free) places[free].push(i);
	}
	const sides = Object.values(places).map((list) => best(list, worths));
	const lines = Array.from({ length: many }, (_, k) => sides.map((list) => list[k] ?? -1));
	// a short team: the best of the other lines once more
	const pool = [...dressed, ...others];
	let again = 0;
	for (const line of lines) {
		for (let s = 0; s < 3; s++) {
			for (let tries = 0; line[s] < 0 && tries < 99 && pool.length; tries++) {
				const i = pool[again++ % pool.length];
				if (!line.includes(i)) line[s] = i;
			}
		}
	}
	return lines;
};

// Who fits a place: [kind of man, his own position there or '']
const SPOTS = { line: ['L', 'C', 'R'], pair: ['D', 'D'], power: ['L', 'C', 'R', 'D', 'D'], kill: ['F', 'C', 'D', 'D'], goalies: ['G', 'G'], attackers: ['F', 'F'] };
export const spot = (unit, at) => SPOTS[unit.replace(/\d$/, '')][at];
// 2: it is his own place, 1: he is of the right kind, 0: he can, but is a defender among forwards or the other way round
export const suits = (man, unit, at) => {
	const wanted = spot(unit, at);
	if (wanted === 'G' || man.position === 'G') return wanted === man.position ? 2 : -1;
	if (wanted === man.position || (wanted === 'F' && man.position !== 'D')) return 2;
	return (wanted === 'D') === (man.position === 'D') ? 1 : 0;
};

// The units of a group become the team's own, as they are now: the game would else put men into the rest who play in those
const own = (rules, team, group) => {
	const now = lineUp(rules, team);
	for (const unit of GROUPS[group]) if (!now[unit].includes(undefined)) team.lines[unit] = now[unit];
	return now;
};
export const isOwn = (team, group) => GROUPS[group].some((unit) => team.lines[unit]);
export const giveBack = (team, groups = Object.keys(GROUPS)) => {
	for (const group of groups) for (const unit of GROUPS[group]) delete team.lines[unit];
};

// A man into a place. If he had another one in the group, the one who was here takes that, unless he has a second place himself,
// as in a team that lacks men.
export const place = (rules, team, unit, at, id) => {
	const group = groupOf(unit);
	own(rules, team, group);
	const men = team.lines[unit];
	const before = men?.[at];
	if (!men || before === id) return;
	const here = group === 'attackers' ? -1 : men.indexOf(id);              // (one man may be both extra attackers)
	men[at] = id;
	if (here >= 0) {
		men[here] = before;
		return;
	}
	const others = GROUPS[group].filter((name) => name !== unit).map((name) => team.lines[name]).filter(Boolean);
	const old = others.find((line) => line.includes(id));
	if (old && !others.some((line) => line.includes(before))) old[old.indexOf(id)] = before;
};

// A man is leaving, or is no longer what he was: the best one of his kind who is free takes his places. Where there is none,
// the game makes the group anew.
export const replace = (rules, team, man) => {
	const kind = kindOf(man);
	const others = team.men.filter((m) => m.id !== man.id && kindOf(m) === kind).sort((a, b) => worth(rules, b) - worth(rules, a));
	for (const [group, units] of Object.entries(GROUPS)) {
		const taken = () => units.flatMap((unit) => team.lines[unit] ?? []);
		if (!taken().includes(man.id)) continue;
		if (group === 'attackers') {
			giveBack(team, [group]);
			continue;
		}
		for (const unit of units) {
			const at = team.lines[unit]?.indexOf(man.id) ?? -1;
			if (at < 0) continue;
			// for the special teams somebody who dresses anyway
			const dresses = (m) => ['forwards', 'pairs', 'goalies'].includes(group) || [...GROUPS.forwards, ...GROUPS.pairs].some((u) => team.lines[u]?.includes(m.id));
			const free = others.filter((m) => !taken().includes(m.id));
			const next = free.find((m) => dresses(m) && suits(m, unit, at) === 2) ?? free.find(dresses) ?? free[0];
			if (next) team.lines[unit][at] = next.id;
			else if (group === 'goalies') team.lines[unit].splice(at, 1);
			else giveBack(team, [group]);
			if (group === 'goalies' && !team.lines.goalies.length) delete team.lines.goalies;
		}
	}
};
