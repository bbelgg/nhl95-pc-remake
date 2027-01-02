// What is left to do in a pack, and the photos that are in no file yet. node --test tests/maker/left.mjs

import test from 'node:test';
import assert from 'node:assert/strict';
import { check } from '../../maker/core/check.js';
import { left } from '../../maker/core/left.js';
import { contents, open } from '../../maker/core/pack.js';
import { addSource, signs, sweep, unsaved, workOf } from '../../maker/core/work.js';
import { folder, rules, SAMPLE } from './lib.mjs';

const sample = async () => (await open(rules, folder(SAMPLE))).pack;
const short = (pack) => Object.fromEntries(left(pack, check(rules, pack)).filter((l) => l.n).map((l) => [l.kind, [l.n, l.of, l.must]]));

test('the example lacks only faces and masks', async () => {
	const pack = await sample();
	assert.deepEqual(short(pack), { faces: [120, 120, false], masks: [12, 12, false] });
});

test('numbers and mistakes come first, and lead to the team', async () => {
	const pack = await sample();
	const [, second, third] = pack.teams;
	second.men[0].number = second.men[1].number = '';
	third.men[0].ratings.speed = 97;
	pack.files.delete([...pack.files.keys()].find((n) => n.startsWith(`logos/${third.code}`)));
	const all = left(pack, check(rules, pack)).filter((l) => l.n);
	assert.deepEqual(all.slice(0, 3).map((l) => [l.kind, l.n, l.must, l.team]), [['numbers', 2, true, second.id], ['mistakes', 1, true, undefined], ['logos', 1, false, third.id]]);
	assert.deepEqual(contents(pack).logos, [5, 6]);
});

test('photos that faces were made from are in a file only after that was saved', async () => {
	const pack = await sample();
	const { faces, logos } = workOf(pack);
	const face = () => ({ source: addSource(pack, 'faces', 'a.png', new Uint8Array(20)), photos: [] });
	faces.one = face();
	faces.two = face();
	logos.OWL = { source: addSource(pack, 'logos', 'owl.png', new Uint8Array(20)) };
	assert.equal(unsaved(pack, []), 2);
	const kept = signs(pack);
	assert.equal(unsaved(pack, kept), 0);
	// another photo under the same name, and another setting
	pack.files.set(faces.one.source, new Uint8Array(30));
	assert.equal(unsaved(pack, kept), 1);
	faces.two.style = { hair: 'brown' };
	assert.equal(unsaved(pack, kept), 2);
	// one that is taken away is no loss
	delete faces.one;
	sweep(pack);
	assert.equal(unsaved(pack, kept), 1);
	assert.equal([...pack.files.keys()].filter((n) => n.startsWith('work/')).length, 2);
});
