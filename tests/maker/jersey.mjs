// The jerseys of the league maker's core: node --test tests/maker/jersey.mjs
import assert from 'node:assert/strict';
import { test } from 'node:test';
import { open } from '../../maker/core/pack.js';
import { cloth, colorsOf, dyed, guess, mainColors, paint, readColors, swapSides } from '../../maker/core/jersey.js';
import { folder, rules, SAMPLE, TOWNS } from './lib.mjs';

const sample = async (from = SAMPLE) => (await open(rules, folder(from))).pack;

test('a new color takes the parts of the same cloth along, and nothing else', async () => {
	const [team] = (await sample()).teams;
	const before = colorsOf(rules, team, 'home');
	assert.equal(before.body, rules.colors.white);
	paint(rules, team, 'home', 'body', 'aabbcc');
	const now = colorsOf(rules, team, 'home');
	assert.deepEqual([now.body, now.sleeves, now.helmet, now.socks], Array(4).fill('aabbcc'));
	assert.deepEqual([now.shoulders, now.pants, now.stripe], [before.shoulders, before.pants, before.stripe]);
	paint(rules, team, 'home', 'body', '112233', false);
	assert.equal(colorsOf(rules, team, 'home').sleeves, 'aabbcc');
});

test('the classic colors that a pack brought follow, and its crest stays', async () => {
	const pack = await sample(TOWNS);
	const [team] = pack.teams;
	const [jersey] = team.looks.jerseys;
	const bytes = (text) => Uint8Array.from(atob(text), (c) => c.charCodeAt(0));
	const before = bytes(jersey.classic);
	paint(rules, team, jersey.id, 'pants', 'ff0000');
	const after = bytes(jersey.classic);
	const changed = [...after.keys()].filter((i) => after[i] !== before[i]);
	assert.ok(changed.length && changed.every((i) => [0xb0, 0xb1, 0xb2, 0xb4].some((e) => Math.floor(i / 3) === e - 0x90 || i === 0xc0 + e)), String(changed));
	assert.deepEqual([...after.slice((0xb0 - 0x90) * 3, (0xb0 - 0x90) * 3 + 3)], [63, 0, 0]);
	assert.equal(dyed('short', colorsOf(rules, team, 'home'), ['body']), undefined);
});

test('home and away change places', async () => {
	const [team] = (await sample()).teams;
	const [home, away] = ['home', 'away'].map((s) => colorsOf(rules, team, s));
	swapSides(rules, team);
	assert.deepEqual([colorsOf(rules, team, 'home'), colorsOf(rules, team, 'away')], [away, home]);
	assert.deepEqual(team.looks.jerseys.map((j) => j.id), ['home', 'away']);
});

test('the stripes are where the game sews them', async () => {
	const [team] = (await sample()).teams;
	team.looks.pattern = 'band';
	for (const pattern of [...rules.patterns, ...rules.club_patterns]) {
		team.looks.pattern = pattern;
		for (const side of rules.jerseys) {
			const wear = cloth(rules, team, side);
			for (const c of [wear.chest(0.5, 0.5, false), wear.chest(0.2, 1.19, true), wear.arm(0.5, 1.46), wear.sock(0.5, 0.5), wear.pad(0.15, 0.5)]) assert.ok(c.length === 3 && c.every((v) => v >= 0 && v <= 1), pattern);
			const is = (a, b) => assert.ok(a.every((v, i) => Math.abs(v - b[i]) < 1e-9), `${pattern}: ${a} and ${b}`);
			if (pattern === 'band') is(wear.chest(0.5, 1.19, false), wear.kit.stripe);
			if (pattern === 'split') is(wear.chest(0.5, 1.19, false), wear.kit.stripe2);
			if (rules.patterns.includes(pattern)) is(wear.chest(0.5, 0.6, false), wear.kit.body);
		}
	}
});

test('the colors of a picture, and jerseys out of them', async () => {
	const pack = await sample();
	const data = new Uint8ClampedArray(4 * 1000);
	for (let i = 0; i < 1000; i++) data.set(i < 500 ? [20, 60, 140, 255] : i < 800 ? [255, 190, 40, 255] : i < 810 ? [200, 0, 0, 255] : [0, 0, 0, 0], i * 4);
	const colors = mainColors(data);
	assert.deepEqual(colors, ['143c8c', 'ffbe28']);
	assert.ok(guess(rules, pack.teams[0], colors));
	assert.deepEqual([colorsOf(rules, pack.teams[0], 'away').body, colorsOf(rules, pack.teams[0], 'away').stripe, colorsOf(rules, pack.teams[0], 'home').body], ['143c8c', 'ffbe28', rules.colors.white]);
	assert.equal(guess(rules, pack.teams[0], ['ffffff']), false);
});

test('an assistant\'s answer is read as it is, or changes nothing', async () => {
	const pack = await sample();
	const eight = (c) => JSON.stringify(Array(8).fill(c));
	const answer = `| table |\n\n\`\`\`json\n"OWL": {"stripe": "EDGED", "pads": "RAILS", "leather": "ece7dc",\n "home": ${eight('f8fafc')},\n "road": ${eight('#123456')}}\n"ANC": {"road": {"second": "gold"}}\n\`\`\`\nNot sure about the socks.`;
	const { done, wrong } = readColors(rules, pack, answer);
	assert.deepEqual([done, wrong], [['OWL', 'ANC'], []]);
	assert.equal(colorsOf(rules, pack.teams[0], 'away').socks, '123456');
	assert.equal(colorsOf(rules, pack.teams[1], 'away').stripe2, rules.colors.gold);
	const kept = JSON.stringify(pack.teams);
	const bad = readColors(rules, pack, `{"OWL": {"home": {"body": "mud", "hat": "red"}}, "XXX": {"stripe": "BAND"}, "ANC": {"stripe": "WAVY", "road": ["red"]}}`);
	assert.equal(bad.wrong.length, 5, bad.wrong.join('; '));
	assert.equal(JSON.stringify(pack.teams), kept);
	assert.equal(readColors(rules, pack, 'I found nothing.').wrong.length, 1);
});
