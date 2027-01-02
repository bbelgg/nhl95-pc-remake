// Packs of only looks: node --test tests/maker/looks.mjs
import assert from 'node:assert/strict';
import { test } from 'node:test';
import { check } from '../../maker/core/check.js';
import { dropPicture, putPictures } from '../../maker/core/edit.js';
import { rowFor } from '../../maker/core/mask.js';
import { contents, isChanged, namesOf, newLooks, nextVersion, open, readNames, save, settle } from '../../maker/core/pack.js';
import { folder, rules, SAMPLE } from './lib.mjs';

const text = (bytes) => new TextDecoder().decode(bytes);
const names = { set: 'nhl9495', name: 'NHL 94-95 Original', teams: [{ code: 'BOS', name: 'Boston Testers', short: 'Boston', men: [['Ann', 'Able', 7, 'C'], ['Bo', 'Baker', 1, 'G']] }] };

test('looks for teams that are there hold pictures and names, no players', async () => {
	const pack = newLooks(names, { id: 'old_looks', name: 'Old looks' });
	assert.deepEqual(check(rules, pack).map((p) => p.level), ['look'], 'nothing in it yet');
	pack.files.set('logos/BOS.png', new Uint8Array(5));
	const [team] = pack.teams;
	const { file } = putPictures(pack, 'masks', 'bo baker', { file: new Uint8Array(6) });
	pack.masks['bo baker'] = rowFor({ shape: 'mask', shell: '#ffffff' }, file);
	assert.deepEqual(check(rules, pack), []);
	assert.deepEqual(contents(pack), { logos: [1, 1], faces: [0, 1], masks: [1, 1] });
	const files = await save(rules, pack);
	assert.deepEqual([...files.keys()].sort(), ['logos/BOS.png', 'masks/bo-baker.png', 'masks/masks.json', 'names.json', 'pack.json']);
	const info = JSON.parse(text(files.get('pack.json')));
	assert.deepEqual([info.format, info.needs, info.for, info.set, info.contents.logos], [2, ['looks'], 'nhl9495', undefined, [1, 1]]);

	const back = (await open(rules, files)).pack;
	assert.deepEqual([back.looks, back.info.needs, back.info.for], [{ for: 'nhl9495', name: 'NHL 94-95 Original' }, undefined, undefined]);
	assert.deepEqual(namesOf(back), names);
	assert.ok(!isChanged(back) && nextVersion(back) === 1);
	dropPicture(back, 'masks', back.teams[0], back.teams[0].men[1]);
	assert.equal(nextVersion(back), 2);
	back.info.version = 2;
	settle(back);
	assert.ok(!isChanged(back));
	assert.equal(team.men[0].last, 'Able');
});

test('looks for the teams of a pack', async () => {
	const { pack } = await open(rules, folder(SAMPLE));
	const looks = newLooks(namesOf(pack), { id: pack.info.id, name: 'The same' });
	assert.equal(looks.teams.length, 6);
	assert.ok(looks.teams.every((t, i) => t.men.length === pack.teams[i].men.length && !Object.keys(t.men[0].ratings).length));
	assert.ok(check(rules, looks).some((p) => p.level === 'mistake' && p.field === 'id'), 'the ID of the pack itself');
});

test('the file of names from the game', () => {
	const bytes = (v) => new TextEncoder().encode(typeof v === 'string' ? v : JSON.stringify(v));
	assert.deepEqual(readNames(bytes({ nhl95_names: 1, sets: [names, { set: 4 }, null] })), [names]);
	for (const bad of ['', '{', '[]', '{}', { nhl95_names: 2, sets: [names] }, { nhl95_names: 1, sets: 5 }]) assert.deepEqual(readNames(bytes(bad)), []);
});
