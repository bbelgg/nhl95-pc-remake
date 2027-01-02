import assert from 'node:assert/strict';
import { test } from 'node:test';
import { inventRatings, inventTeam } from '../../maker/core/invent.js';

const count = (team, key) => team.reduce((out, man) => ({ ...out, [man[key]]: (out[man[key]] ?? 0) + 1 }), {});
const SKATER = ['weight', 'speed', 'agility', 'shot_power', 'accuracy', 'passing', 'stick_handling', 'checking', 'offense', 'defense',
	'aggressiveness', 'endurance', 'shoot_pass', 'injury', 'faceoffs'];
const GOALIE = ['weight', 'speed', 'agility', 'offense', 'defense', 'glove_left', 'glove_right', 'stick_left', 'stick_right', 'puck_control'];

test('counts and limits', () => {
	for (let seed = 0; seed < 200; seed++) {
		const team = inventTeam(seed);
		assert.equal(team.length, 22);
		assert.deepEqual(count(team, 'position'), { L: 5, C: 4, R: 5, D: 6, G: 2 });
		assert.equal(new Set(team.map((m) => m.number)).size, 22);
		assert.equal(new Set(team.map((m) => `${m.first} ${m.last}`)).size, 22);
		for (const man of team) {
			assert.ok(Number.isInteger(man.number) && man.number >= 1 && man.number <= 99);
			assert.match(man.first, /^[A-Za-z]{1,15}$/);
			assert.match(man.last, /^[A-Za-z]{1,15}$/);
			assert.ok(man.hand === 'L' || man.hand === 'R');
			assert.ok(['star', 'regular', 'reserve'].includes(man.role));
			if (man.position === 'L') {
				assert.equal(man.hand, 'L');
			}
		}
		const goalies = team.filter((m) => m.position === 'G').map((m) => m.number);
		assert.equal(goalies[0], 1);
		assert.ok([30, 31, 35].includes(goalies[1]));
		assert.deepEqual(count(team.filter((m) => m.position === 'D'), 'hand'), { L: 3, R: 3 });
		const stars = count(team.filter((m) => m.role === 'star'), 'position');
		assert.equal((stars.L ?? 0) + (stars.C ?? 0) + (stars.R ?? 0), 2);
		assert.equal(stars.D, 1);
		assert.equal(stars.G, 1);
		assert.equal(count(team, 'role').reserve, 8);
	}
});

test('the same seed gives the same team', () => {
	for (const seed of [7, 123456789]) {
		const team = inventTeam(seed);
		assert.deepEqual(inventTeam(seed), team);
		assert.deepEqual(team.map((m) => inventRatings(m, seed)), team.map((m) => inventRatings(m, seed)));
	}
	assert.notDeepEqual(inventTeam(7), inventTeam(123456789));
});

test('no name twice in a league', () => {
	const taken = new Set();
	const all = [];
	for (let i = 0; i < 32; i++) {
		// the same seed too
		all.push(...inventTeam(i % 2, taken).map((m) => `${m.first} ${m.last}`.toLowerCase()));
	}
	assert.equal(new Set(all).size, 32 * 22);
	assert.deepEqual(taken, new Set(all));
});

test('ratings', () => {
	const sums = {};
	const add = (key, value) => {
		const s = sums[key] ??= [0, 0];
		s[0] += value;
		s[1]++;
	};
	for (let seed = 0; seed < 100; seed++) {
		for (const man of inventTeam(seed)) {
			const ratings = inventRatings(man, seed);
			assert.deepEqual(Object.keys(ratings), man.position === 'G' ? GOALIE : SKATER);
			for (const v of Object.values(ratings)) {
				assert.ok(Number.isInteger(v) && v % 5 === 0 && v >= 40 && v <= 95);
			}
			add(man.role, ratings.speed);
			const group = man.position === 'D' || man.position === 'C' ? man.position : man.position === 'G' ? 'G' : 'W';
			for (const key of Object.keys(ratings)) {
				add(`${group} ${key}`, ratings[key]);
			}
		}
	}
	const mean = (key) => sums[key][0] / sums[key][1];
	assert.ok(Math.abs(mean('star') - 85) < 3);
	assert.ok(Math.abs(mean('regular') - 70) < 3);
	assert.ok(Math.abs(mean('reserve') - 55) < 3);
	assert.ok(mean('D defense') > mean('W defense'));
	assert.ok(mean('D checking') > mean('W checking'));
	assert.ok(mean('D offense') < mean('W offense'));
	assert.ok(mean('D accuracy') < mean('W accuracy'));
	assert.ok(mean('C faceoffs') > mean('W faceoffs'));
	assert.ok(mean('C passing') > mean('W passing'));
});
