// Real seasons from files of statistics, with invented men: node --test tests/maker/season.mjs
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { join } from 'node:path';
import test from 'node:test';
import { check } from '../../maker/core/check.js';
import { open, save } from '../../maker/core/pack.js';
import { overall } from '../../maker/core/rules.js';
import { inventNumbers, label, lacking, matchSeason, newSeason, numberList, putSeason, ratePack, readFiles, readNumbers, seasonOf, seasonsIn, withoutNumber } from '../../maker/core/season.js';
import { numberPrompt } from '../../maker/page/prompts.js';
import { databank, folder, invented, moneypuck, root, rules, SAMPLE } from './lib.mjs';

const kits = JSON.parse(readFileSync(join(root, 'tools/season-kits.json'), 'utf8'));
const files = (texts) => Object.entries(texts).map(([name, text]) => ({ name: `a folder/${name}`, bytes: new TextEncoder().encode(text) }));
const bank = readFiles(files(databank()));
const made = () => newSeason(rules, seasonOf(bank, 1986), kits);
const called = (pack, [first, last]) => pack.teams.flatMap((t) => t.men.map((m) => [t, m])).filter(([, m]) => m.first === first && m.last === last);

test('files are known by their columns, and say which seasons they hold', () => {
	assert.deepEqual(Object.keys(bank).sort(), ['goalies', 'master', 'scoring', 'teams']);
	assert.deepEqual(seasonsIn(bank), [{ year: 1986, from: 'databank', name: '1986-87' }]);
	assert.equal(label(1999), '1999-00');
	const { 'Goalies.csv': _, ...rest } = databank();
	assert.deepEqual(seasonsIn(readFiles(files(rest))), []);
	assert.match(lacking(readFiles(files(rest))), /Goalies\.csv is missing/);
	assert.match(lacking(readFiles(files({ 'skaters.csv': moneypuck()['skaters-2025.csv'] }))), /goalies is missing/);
	assert.match(lacking({}), /no files of statistics/);
	assert.throws(() => seasonOf(bank, 1990), /no season 1990-91/);
});

test('a season of the databank: teams, men of most games, trades, statistics, jerseys', async () => {
	const { pack, notes } = made();
	assert.deepEqual(pack.teams.map((t) => [t.code, t.name, t.short, t.division]), [['CGY', 'Calgary Flames', 'Calgary', 'Pacific'], ['QUE', 'Quebec Nordiques', 'Quebec', 'Northeast'], ['XYZ', 'New York Testers', 'NY Testers', 'Atlantic']]);
	assert.deepEqual(pack.teams.map((t) => ['G', 'D', 'CLR'].map((k) => t.men.filter((m) => k.includes(m.position)).length)), [[2, 7, 14], [2, 7, 14], [2, 7, 14]]);
	const [[team, traded], ...more] = called(pack, invented(3));
	assert.equal(more.length, 0);
	assert.equal(team.code, 'QUE');
	assert.deepEqual([traded.stats.games, traded.stats.goals, traded.stats.shots], [167, 54, 273]);
	const [[, first]] = called(pack, invented(0));
	assert.deepEqual([first.stats.goals, first.stats.plus_minus, first.stats.playoff_games, first.stats.playoff_plus_minus], [50, 20, 5, -2]);
	const [[, other]] = called(pack, invented(5));
	assert.equal(other.stats.goals, 40, 'another league does not count');
	assert.equal(pack.teams[0].looks.jerseys[1].body, 'dc192f');
	assert.ok(pack.teams[0].ratings.power_play > pack.teams[2].ratings.power_play && pack.teams[0].ratings.penalty_killing > pack.teams[2].ratings.penalty_killing);
	assert.match(notes.join(' '), /invented: XYZ/);
	assert.match(pack.info.license, /Hockey Databank/);
	const problems = check(rules, pack);
	assert.deepEqual(problems.filter((p) => p.level !== 'look').map((p) => p.text), pack.teams.map((t) => `${t.code}: 23 players have no jersey number`));
	inventNumbers(pack);
	assert.deepEqual(check(rules, pack).filter((p) => p.level !== 'look'), []);
	for (const t of pack.teams) assert.equal(new Set(t.men.map((m) => m.number)).size, t.men.length);
	const again = (await open(rules, await save(rules, pack))).pack;
	assert.deepEqual(again.teams.map((t) => t.men.map((m) => [m.last, m.number, m.ratings, m.stats])), pack.teams.map((t) => t.men.map((m) => [m.last, m.number, m.ratings, m.stats])));
});

test('ratings follow the statistics, in the spread of the game, the same each time', () => {
	const { pack } = made();
	const men = pack.teams.flatMap((t) => t.men);
	for (const m of men) for (const name of rules.ratingsOf(rules.kind(m))) assert.ok(rules.isRating(m.ratings[name]), `${m.last} ${name} ${m.ratings[name]}`);
	const forwards = pack.teams[2].men.filter((m) => 'CLR'.includes(m.position)).sort((a, b) => b.stats.goals - a.stats.goals);
	assert.ok(overall(rules, forwards[0]) > overall(rules, forwards.at(-1)) + 15);
	const rough = [...men].filter((m) => 'CLR'.includes(m.position)).sort((a, b) => b.stats.penalty_minutes - a.stats.penalty_minutes);
	assert.ok(rough[0].ratings.aggressiveness > rough.at(-1).ratings.aggressiveness + 20);
	const all = men.map((m) => overall(rules, m));
	const mean = all.reduce((a, b) => a + b) / all.length;
	assert.ok(mean > 60 && mean < 70, `${mean}`);
	assert.deepEqual(made().pack.teams.map((t) => t.men.map((m) => m.ratings)), pack.teams.map((t) => t.men.map((m) => m.ratings)));
});

test('a season of MoneyPuck: what it has, and what it does not', () => {
	const found = readFiles(files({ ...moneypuck(), ...moneypuck(2024) }));
	assert.deepEqual(seasonsIn(found).map((s) => s.year), [2025, 2024]);
	const { pack, notes } = newSeason(rules, seasonOf(found, 2025), kits);
	assert.deepEqual(pack.teams.map((t) => [t.code, t.name, t.original]), [['CGY', 'Calgary Flames', 'CGY'], ['UTA', 'Utah Mammoth', null]]);
	const [[, m]] = called(pack, invented(1));
	assert.deepEqual(m.stats, { games: 81, goals: 39, assists: 29, power_play_goals: 5, short_handed_goals: 1, penalty_minutes: 3, shots: 193, plus_minus: 9 + 2 - 3 });
	const centers = pack.teams.flatMap((t) => t.men.filter((p) => p.position === 'C'));
	const drawn = (i) => called(pack, invented(i))[0][1].ratings.faceoffs;
	assert.ok(centers.length > 4 && drawn(0) > drawn(12), 'faceoffs follow those that he won');
	assert.match(notes.join(' '), /1994-95.*CGY/);
	assert.match(notes.join(' '), /invented: UTA/);
	assert.match(pack.info.license, /MoneyPuck\.com/);
});

test('statistics for a pack that is there: matched by name, the rest untouched', async () => {
	const { pack } = (await open(rules, folder(SAMPLE)));
	const season = seasonOf(bank, 1986);
	const [team] = pack.teams;
	const [a, b] = team.men.filter((m) => 'CLR'.includes(m.position));
	[a.first, a.last] = invented(0);
	a.first = a.first.replace('o', 'ö');
	const untouched = JSON.stringify(b);
	const matched = matchSeason(pack, season);
	assert.deepEqual(matched.found.map(([man]) => man.id), [a.id]);
	assert.equal(matched.missing.length, pack.teams.flatMap((t) => t.men).length - 1);
	const before = a.ratings;
	putSeason(rules, season, matched, false);
	assert.equal(a.stats.goals, 50);
	assert.equal(a.ratings, before);
	putSeason(rules, season, matched, true);
	assert.ok(rules.ratingsOf('skater').every((name) => rules.isRating(a.ratings[name])));
	assert.equal(JSON.stringify(b), untouched);
	const n = ratePack(rules, pack);
	assert.equal(n, pack.teams.flatMap((t) => t.men).filter((m) => m.stats.games >= 5).length);
	assert.deepEqual(check(rules, pack).filter((p) => p.level !== 'look'), []);
});

test('numbers go out as a list and come back, and none is guessed', () => {
	const { pack } = made();
	const total = withoutNumber(pack).length;
	const rows = numberList(pack).trim().split('\n');
	assert.equal(rows.length, total + 1);
	rows[1] = rows[1].replace(/,,$/, ',17,a card');
	rows[2] = rows[2].replace(/,,$/, ',170,');
	rows.push('CAL,Nobody,Atall,C,5,', 'CGY,Also,Nobody,C,,');
	const got = readNumbers(rules, pack, rows.join('\n'));
	assert.deepEqual(got, { put: 1, unknown: ['Nobody Atall'] });
	assert.equal(pack.teams[0].men[0].number, 17);
	assert.equal(withoutNumber(pack).length, total - 1);
	assert.throws(() => readNumbers(rules, pack, 'a,b\n1,2\n'), /needs the columns/);
	// a name that a spreadsheet would take for a formula goes out as text, and still finds its man
	const man = pack.teams[0].men[1];
	Object.assign(man, { first: '=HYPERLINK("x")', last: '+Cmd' });
	const odd = numberList(pack).split('\n')[2];
	assert.match(odd, /,"'=HYPERLINK\(""x""\)",'\+Cmd,/);
	assert.equal(readNumbers(rules, pack, `team,first,last,position,number,source\n${odd.replace(/,,$/, ',18,')}`).put, 1);
	assert.equal(man.number, 18);
});

test('the question for an assistant is that of the guide', () => {
	const guide = readFileSync(join(root, 'docs/MAKE-A-SEASON.md'), 'utf8');
	for (const line of numberPrompt({ info: { name: 'X' } }).split('\n').filter((l) => l.startsWith('- '))) assert.ok(guide.includes(line), line);
});
