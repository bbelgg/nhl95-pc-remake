// Ratings from statistics. Each man's place among all who played the season, in every statistic, is weighed by what it says about a
// rating; then the best score gets the best rating, and so on down, in the spread that players of this game have.
// The weights are round numbers, set by hand so that a season looks as in the original game. Speed, agility and checking are in no
// statistic, so they stay a good guess.

// rating: [average, spread, {what it follows: how much}]. *_top: only the very best of it count.
const FORWARD = {
	speed: [67, 11, { shots: 10, goals: 6, assists: 6, games: 4, inches: -6, penalties: -4 }],
	agility: [68, 11, { assists: 6, assists_top: 8, shots: 6, goals: 5, games: 4, age: 3, inches: -5 }],
	shot_power: [65, 10, { shots: 11, goals: 5, goals_top: 8, assists: 6, pounds: 5 }],
	accuracy: [67, 11, { finish: 12, goals: 5, goals_top: 8, assists: 5, power: 4, penalties: -4 }],
	passing: [65, 11, { assists: 12, assists_top: 14, goals: 4, penalties: -4, inches: -3 }],
	stick_handling: [58, 9, { assists: 4, assists_top: 10, goals: 7, penalties: -3, pounds: -3 }],
	checking: [62, 10, { hits: 30, penalties: 12, pounds: 8, games: 7, age: 5, short: 3 }],
	offense: [67, 12, { shots: 10, assists: 8, assists_top: 11, goals: 6, goals_top: 4, finish: 4, power: 3 }],
	defense: [66, 11, { killing: 20, blocks: 10, age: 9, games: 8, assists: 7, short: 6, plus: 6, goals_top: -4, power: -4 }],
	aggressiveness: [63, 14, { penalties: 32, hits: 20, pounds: 10, age: 4, games: 4 }],
	endurance: [71, 10, { ice: 12, assists: 5, assists_top: 7, shots: 7, age: 5, goals: 4 }],
	shoot_pass: [66, 13, { goals: 7, goals_top: 12, shots: 11, assists: -17, assists_top: -14 }],
	injury: [77, 12, { games: 22, goals: 6, inches: -5, age: -5 }],
	faceoffs: [59, 14, { drawn: 60, assists: 12, shots: 8, goals_top: 7, games: 5 }],
};
const CENTER = { faceoffs: [77, 12, { drawn: 60, assists: 5, assists_top: 11, age: 9, finish: 6, goals: 4 }] };
const DEFENDER = {
	speed: [64, 9, { assists: 6, assists_top: 5, goals: 3, goals_top: 5, pounds: -4, age: -3 }],
	agility: [67, 11, { assists: 5, assists_top: 9, power: 6, goals_top: 6, inches: -3 }],
	shot_power: [64, 10, { goals: 6, goals_top: 8, shots: 6, assists: 5, penalties: 4, power: 4, age: 3 }],
	accuracy: [52, 9, { goals_top: 8, finish: 5, assists: 4, shots: 4, games: -4, age: -4 }],
	passing: [64, 10, { goals: 3, goals_top: 12, assists: 4, assists_top: 8, power: 3, age: 4, penalties: -4, inches: -4 }],
	stick_handling: [56, 8, { assists: 7, goals: 4, goals_top: 7, shots: 3, penalties: -4 }],
	checking: [66, 9, { hits: 30, penalties: 14, games: 4, pounds: 5, age: 4, assists_top: -4 }],
	offense: [59, 11, { assists: 9, assists_top: 10, goals: 7, goals_top: 7, shots: 5, games: -3, short: -3, pounds: -3 }],
	defense: [68, 10, { killing: 20, blocks: 12, games: 12, goals_top: 8, plus: 7, age: 5, short: 3, assists: 3 }],
	aggressiveness: [66, 12, { penalties: 26, hits: 20, games: 4, pounds: 4, age: 3, inches: -3 }],
	endurance: [70, 10, { ice: 12, games: 8, assists: 4, assists_top: 8, age: 4, penalties: 3, short: 2 }],
	shoot_pass: [63, 14, { shots: 13, penalties: 9, goals_top: 8, assists: -8, assists_top: -5, power: -6, age: -6 }],
	injury: [76, 10, { games: 10, goals_top: 12, pounds: 4, age: -4, inches: -3 }],
	faceoffs: [46, 8, { goals_top: 10, assists_top: 10, games: -4, assists: -3 }],
};
const GOALIE = {
	glove_left: [68, 13, { games: 13, saves: 5, saves_top: 8, average: 2, average_top: 9, shutouts: 5, age: 4 }],
	glove_right: [68, 13, { games: 11, saves: 3, saves_top: 12, average_top: 10, shutouts: 7, pounds: 3 }],
	stick_left: [67, 13, { games: 14, average: 7, average_top: 8, saves_top: 7, shutouts: 5, pounds: 6 }],
	stick_right: [66, 13, { games: 11, average: 3, average_top: 11, saves_top: 10, shutouts: 7, pounds: 5 }],
	puck_control: [65, 11, { saves: 8, saves_top: 4, shutouts: 8, age: 6, pounds: 5, games: 4 }],
	speed: [67, 9, { games: 11, pounds: 6, shutouts: 5, age: 3 }],
	agility: [70, 11, { games: 12, saves: 3, saves_top: 9, average_top: 4, shutouts: 7, pounds: 3 }],
	offense: [67, 13, { games: 13, shutouts: 9, saves: 4, saves_top: 6, pounds: 5, age: 3 }],
	defense: [69, 14, { games: 14, saves_top: 12, average_top: 4, shutouts: 8, age: 3 }],
};
const TEAM = 0.15;         // how much a team's goals for and against move its men, in spreads: so its level follows its place in the table
const FEW = 20;            // games: a man of fewer is drawn towards the average

// Each value's place among them, 0 to 1. What is not known is in the middle.
const standing = (values) => {
	const known = values.filter((v) => v !== undefined).sort((a, b) => a - b);
	const first = new Map();
	const last = new Map();
	known.forEach((v, i) => { if (!first.has(v)) first.set(v, i); last.set(v, i + 1); });
	return values.map((v) => (v === undefined ? 0.5 : (first.get(v) + last.get(v)) / 2 / known.length));
};

const spread = (values) => {
	const mean = values.reduce((a, b) => a + b, 0) / values.length;
	return Math.sqrt(values.reduce((a, v) => a + (v - mean) ** 2, 0) / values.length);
};

// How far from the average a place from 0 to 1 is, in spreads of a bell curve (Tukey's simple formula, good to 0.01)
const bell = (q) => 4.91 * (q ** 0.14 - (1 - q) ** 0.14);

const placesOf = (men) => {
	const S = (name) => men.map((m) => (Number.isFinite(m.stats[name]) ? m.stats[name] : undefined));
	const more = (name) => men.map((m) => (Number.isFinite(m.more?.[name]) ? m.more[name] : undefined));
	const games = S('games').map((g) => g || 1);
	const most = Math.max(...games);
	const zero = (values) => (values.some((v) => v !== undefined) ? values.map((v) => v ?? 0) : values);      // empty beside others who have it: none
	const rate = (given, per = games, few = FEW) => {
		const values = zero(given);
		const mean = values.reduce((a, v) => a + (v ?? 0), 0) / per.reduce((a, b) => a + b, 0);
		return values.map((v, i) => (v === undefined ? v : (v + mean * few) / (per[i] + few)));
	};
	const body = (name) => men.map((m) => m.body?.[name] || undefined);
	const ice = more('ice').map((v, i) => v ?? games[i]);
	const both = (a, b, how) => a.map((v, i) => (v === undefined || b[i] === undefined ? undefined : how(v, b[i], i)));
	const raw = { games: games.map((g) => Math.min(g, 0.7 * most)), inches: body('inches'), pounds: body('pounds'), age: body('age'),
		goals: rate(S('goals')), assists: rate(S('assists')), shots: rate(S('shots')), penalties: rate(S('penalty_minutes')), plus: rate(S('plus_minus')), power: rate(S('power_play_goals')), short: rate(S('short_handed_goals')),
		finish: both(zero(S('goals')), S('shots'), (g, s) => (g + 3) / (s + 30)), hits: rate(more('hits'), ice, 300), blocks: rate(more('blocks'), ice, 300), killing: rate(more('short')), ice: rate(more('ice')),
		drawn: both(more('won'), more('lost'), (w, l) => (w + 100) / (w + l + 200)),
		saves: both(S('shots_against'), zero(S('goals_against')), (s, g) => (s - g + 528) / (s + 600)), average: zero(S('goals_against')).map((g, i) => (g === undefined ? g : -(g + 70) / ((men[i].stats.minutes || games[i] * 60) / 60 + FEW))), shutouts: rate(S('shutouts'), games, 5) };
	const out = Object.fromEntries(Object.entries(raw).map(([name, values]) => [name, standing(values)]));
	for (const name of ['goals', 'assists', 'saves', 'average']) out[`${name}_top`] = out[name].map((q) => q ** 4);
	return out;
};

// men: [{code: of his team, position, stats, body: {inches, pounds, age}, more}], teams: [{code, games, scored, against}].
// A Map from each of them to {rating: value}, every rating of his kind.
export const rate = (rules, men, teams) => {
	const ahead = new Map(teams.map((t) => [t.code, (t.scored - t.against) / (t.games || 1)]));
	const apart = spread([...ahead.values()]) || 1;
	const { least, most, step, usual } = rules.rating;
	const fit = (v, [low, high] = [least, most]) => Math.max(low, Math.min(high, Math.round(v / step) * step));
	const out = new Map(men.map((m) => [m, { ...rules.defaults(rules.kind(m)), ...(m.body?.pounds ? { weight: fit(0.42 * m.body.pounds - 22) } : {}) }]));
	const groups = [[(m) => 'CLR'.includes(m.position), FORWARD], [(m) => m.position === 'D', DEFENDER], [(m) => m.position === 'G', GOALIE]];
	for (const [belongs, recipes] of groups) {
		const mine = men.filter(belongs);
		if (!mine.length) continue;
		const places = placesOf(mine);
		const main = new Set(rules.ratingsOf(rules.kind(mine[0]), true));
		const give = (name, [mean, wide, weights], which) => {
			const score = which.map((i) => Object.entries(weights).reduce((sum, [what, w]) => sum + w * places[what][i], 0));
			const push = main.has(name) ? (TEAM * spread(score)) / apart : 0;
			const order = which.map((i, k) => [i, score[k] + push * (ahead.get(mine[i].code) ?? 0)]).sort((a, b) => a[1] - b[1] || b[0] - a[0]);
			order.forEach(([i], k) => { out.get(mine[i])[name] = fit(mean + wide * bell((k + 0.5) / order.length), [usual[0], most]); });
		};
		const all = mine.map((_, i) => i);
		for (const [name, recipe] of Object.entries(recipes)) {
			if (name === 'faceoffs' && recipes === FORWARD) {
				give(name, CENTER.faceoffs, all.filter((i) => mine[i].position === 'C'));
				give(name, recipe, all.filter((i) => mine[i].position !== 'C'));
			} else give(name, recipe, all);
		}
	}
	return out;
};
