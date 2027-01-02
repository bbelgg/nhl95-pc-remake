// The goalie masks of the league maker's core, by the same cases as tests/suites/FaceTests.gd: node --test tests/maker/mask.mjs
// (tests/maker/game.mjs compares the picture with that of tools/masks.sh)
import assert from 'node:assert/strict';
import { test } from 'node:test';
import { find, guessColors, look, make, missing, offBy, place, readRecipe, rowFor, SIDE, way } from '../../maker/core/mask.js';
import { open, save } from '../../maker/core/pack.js';
import { folder, MASK_COLORS, maskPhoto, png, readPng, rules, TOWNS } from './lib.mjs';

const unit = (d) => d.map((v) => v / Math.hypot(...d));
const color = (flat, d) => { const [u, v] = place(unit(d)).map((x) => Math.trunc(x * SIDE)); return [...flat.data.subarray((v * SIDE + u) * 4, (v * SIDE + u) * 4 + 4)]; };

test('a place of the flat picture is where it was', () => {
	for (const d of [[0, 0, 1], [0.6, 0.5, 0.6], [-0.8, 0.1, 0.3], [0, 1, 0]].map(unit)) way(...place(d)).forEach((v, i) => assert.ok(Math.abs(v - d[i]) < 1e-9));
});

test('a mask is found on its photo and laid flat', () => {
	for (const turn of [0, 0.5]) {
		const { img, points } = maskPhoto(turn);
		const s = find(points);
		assert.ok(Math.abs(s.of[0] - turn) < 0.12 && Math.abs(s.of[1] - 0.1) < 0.15, `turned ${s.of}`);
		assert.ok(offBy(s) < 0.05);
		const { image } = make({ shell: '#ffff00', colors: MASK_COLORS, photos: [{ img, points, blur: 1 }] });
		assert.deepEqual(color(image, [-0.3, 0.55, 0.75]), [255, 0, 0, 255]);
		assert.deepEqual(color(image, [0.3, 0.55, 0.75]), [0, 0, 255, 255]);
		assert.deepEqual(color(image, [0, 0.93, 0.36]), [0, 255, 0, 255]);
		assert.deepEqual(color(image, [-0.3, 0.9, -0.6]), [255, 255, 0, 0], 'no photo shows the back');
		assert.deepEqual(color(image, [0, -0.05, 1]), [255, 255, 0, 0], 'the game draws the cage');
	}
});

test('an area is left out, and too few points say which', () => {
	const { img, points } = maskPhoto(0);
	const all = [[0, 0], [img.width, 0], [img.width, img.height], [0, img.height]];
	assert.deepEqual(color(make({ shell: '#ffff00', colors: MASK_COLORS, photos: [{ img, points, skip: [all] }] }).image, [0.3, 0.55, 0.75])[3], 0);
	assert.deepEqual(missing({ brow: [1, 1], low: [1, 9], top: [1, 0] }), ['left', 'west']);
	assert.equal(find({ brow: [1, 1], low: [1, 9], top: [1, 0] }), null);
	assert.equal(make({ shell: '#ffff00', colors: {}, photos: [{ img, points }] }).wrong, 'colors');
	assert.equal(make({ shell: '#ffff00', colors: MASK_COLORS, photos: [{ img, points: {} }] }).wrong, 'points');
});

test('the colors are guessed from the photo', () => {
	const { colors, shell } = guessColors({ photos: [maskPhoto(0)] });
	const like = (c) => Object.keys(colors).some((p) => [1, 3, 5].every((i) => (parseInt(p.slice(i, i + 2), 16) > 128) === c[(i - 1) / 2]));
	assert.ok(like([true, false, false]) && like([false, false, true]) && like([false, true, false]), Object.keys(colors).join(' '));
	assert.ok(colors[shell]);
});

test('it is seen from each side, plain too', () => {
	const front = look(null, '#ff0000', '#ffffff', 'front', 20);
	assert.equal(front.data[3], 0);
	assert.ok(front.data[(8 * 40 + 20) * 4] > 120 && front.data[(8 * 40 + 20) * 4 + 1] < 20);
});

test('recipes come along, wait for their photos, and never get into the pack', async () => {
	const files = folder(TOWNS);
	const { pack: towns } = await open(rules, files);
	const goalie = towns.teams[0].men.find((m) => m.position === 'G');
	const name = `${goalie.first} ${goalie.last}`;
	const recipe = { shape: 'mask', shell: '#112233', cage: 'white', colors: { '#ff0000': ['#c00000', 'red'], blue: ['#000080'] }, from: 'a card', photos: [{ file: 'card.jpg', points: { brow: [1, 2], low: ['x', 1] }, skip: [[[1, 1]]] }] };
	files.set('masks/masks.json', new TextEncoder().encode(JSON.stringify({ version: 1, masks: { [name.toLowerCase()]: { file: 'm.png', shape: 'mask', shell: '#112233' } } })));
	files.set('masks/m.png', png({ width: 2, height: 2, data: new Uint8ClampedArray(16).fill(200) }));
	files.set('masks/recipe.json', new TextEncoder().encode(JSON.stringify({ [name]: recipe, 'Nobody Here': recipe })));
	const { pack, notes } = await open(rules, files);
	assert.deepEqual(notes, []);
	assert.deepEqual(pack.work.masks, { [name.toLowerCase()]: { shape: 'mask', shell: '#112233', from: 'a card', colors: { '#ff0000': ['#c00000'] }, photos: [{ file: 'card.jpg', blur: 2, points: { brow: [1, 2] }, skip: [] }] } });
	assert.ok(![...(await save(rules, pack)).keys()].some((n) => /recipe|work/.test(n)));
	const again = (await open(rules, await save(rules, pack, { work: true }))).pack;
	assert.deepEqual(again.work.masks, pack.work.masks);
	assert.deepEqual(rowFor(readRecipe(recipe), 'a.png'), { file: 'a.png', shape: 'mask', shell: '#112233', from: 'a card' });
});

test('a picture written for a test is read again', () => {
	const { img } = maskPhoto(0);
	assert.deepEqual(readPng(png(img)).data, img.data);
});
