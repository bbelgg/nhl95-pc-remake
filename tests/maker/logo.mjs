// The logos of the league maker's core, by the same cases as tests/suites/CutLogoTests.gd: node --test tests/maker/logo.mjs
import assert from 'node:assert/strict';
import { test } from 'node:test';
import { open, save } from '../../maker/core/pack.js';
import { region, resized, usedBox } from '../../maker/core/image.js';
import { MOST, ownerOf, PLACES, prepare, roundOnPlain, small } from '../../maker/core/logo.js';
import { setCode } from '../../maker/core/edit.js';
import { addSource, sweep, workOf } from '../../maker/core/work.js';
import { folder, ring, rules, SAMPLE } from './lib.mjs';

const at = (img, x, y) => [...img.data.subarray((y * img.width + x) * 4, (y * img.width + x) * 4 + 4)];
const middle = (img) => at(img, img.width >> 1, img.height >> 1);

test('a plain background goes, the logo stays', () => {
	for (const ground of [[255, 255, 255, 255], [35, 37, 44, 255]]) {
		const { image, background } = prepare(ring(ground));
		assert.ok(background);
		assert.equal(at(image, 0, 0)[3], 0);
		assert.deepEqual(at(image, 2, image.height >> 1), [255, 0, 0, 255]);
		assert.deepEqual(middle(image), ground);
		assert.equal(middle(prepare(ring(ground), { holes: true }).image)[3], 0);
	}
	const open = prepare(ring([0, 0, 0, 0]));
	assert.deepEqual([open.background, open.image.width], [false, 48]);
});

test('what does not work says why', () => {
	const busy = ring();
	for (let i = 0; i < 64 * 30; i++) busy.data.set([0, 0, 255, 255], i * 4);
	assert.match(prepare(busy).wrong, /not one plain color/);
	assert.ok(!roundOnPlain(busy));
	const nothing = ring([255, 255, 255, 255]);
	nothing.data.fill(255);
	assert.match(prepare(nothing).wrong, /Nothing is left/);
	nothing.data.fill(0);
	assert.match(prepare(nothing).wrong, /nothing on this picture/);
	// a round logo that fills its picture
	const full = region(ring(), 8, 8, 48, 48);
	assert.ok(roundOnPlain(full));
	assert.deepEqual(middle(prepare(full, { round: true }).image), [255, 255, 255, 255]);
});

test('the chest has its own frame, and a large logo is made smaller', () => {
	const chest = prepare(ring(), { chest: true }).image;
	assert.deepEqual([chest.width, chest.height], [256, 192]);
	const [x, y, w, h] = usedBox(chest);
	assert.ok(h === 176 && Math.abs(w - 176) <= 1 && y === 8 && Math.abs(x - 40) <= 1, [x, y, w, h].join());
	assert.equal(Math.max(...Object.values(prepare(resized(ring(), 1400, 1400)).image).filter(Number.isInteger)), 640);
	assert.equal(prepare(ring()).small, 48);
});

test('the small ones fit, in few clean colors', () => {
	for (const place of PLACES) {
		const made = small(prepare(ring([0, 0, 0, 0])).image, place);
		assert.ok(made.width <= MOST[place][0] && made.height <= MOST[place][1], place);
		const colors = new Set();
		for (let i = 0; i < made.data.length; i += 4) if (made.data[i + 3]) colors.add([...made.data.subarray(i, i + 3)].join());
		assert.deepEqual([...colors].filter((c) => c !== '255,0,0'), place === 'crest' ? ['194,194,194'] : [], place);      // (a rim round a dark crest)
		if (place !== 'box') assert.ok(made.height < made.width, 'the pixels are wider than high');
	}
});

test('a file finds its team, and sources follow the code and stay out of the pack', async () => {
	const { pack } = await open(rules, folder(SAMPLE));
	const found = (name) => { const o = ownerOf(pack, name); return o && [o.team.code, o.which]; };
	assert.deepEqual(['OWL.png', 'owl-dark.svg', 'Northport Owls.png', 'northport-owls-light.webp', 'OWL-chest.png', 'OWL-chest-dark.png', 'XYZ.png', '-dark.png'].map(found),
		[['OWL', ''], ['OWL', 'dark'], ['OWL', ''], ['OWL', 'light'], ['OWL', 'chest-light'], ['OWL', 'chest-dark'], null, null]);
	pack.info.tag = 'HAR';
	assert.deepEqual(found('HAR-FOX-dark.png'), ['FOX', 'dark']);
	const source = addSource(pack, 'logos', 'My Logo.JPEG', new Uint8Array([1]));
	assert.equal(source, 'work/logos-1.jpg');
	workOf(pack).logos['OWL-dark'] = { source, holes: true };
	setCode(pack, pack.teams[0], 'OWLS');
	assert.deepEqual(Object.keys(pack.work.logos), ['OWLS-dark']);
	assert.ok(![...(await save(rules, pack)).keys()].some((n) => n.startsWith('work')));
	const again = (await open(rules, await save(rules, pack, { work: true }))).pack;
	assert.deepEqual(again.work.logos, { 'OWLS-dark': { source, holes: true } });
	delete again.work.logos['OWLS-dark'];
	sweep(again);
	assert.ok(!again.files.has(source));
});
