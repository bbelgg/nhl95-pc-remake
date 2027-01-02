// The faces of the league maker's core, with an invented, drawn face: node --test tests/maker/face.mjs
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { join } from 'node:path';
import { test } from 'node:test';
import { CARD, eyesApart, handles, headBox, likeHair, make, moved, moveHandle, poorWhy, readFound, rowFor, SIZE, usual, usualIn, ways } from '../../maker/core/face.js';
import { manOfFile, putPictures, readHair } from '../../maker/core/edit.js';
import { open, save } from '../../maker/core/pack.js';
import { addSource, workOf } from '../../maker/core/work.js';
import { facePrompt, hairPrompt, logoPrompt } from '../../maker/page/prompts.js';
import { drawnFace, folder, root, rules, SAMPLE } from './lib.mjs';

const at = (data, x, y) => [...data.subarray((y * SIZE + x) * 4, (y * SIZE + x) * 4 + 4)];
const rgb = (c) => [1, 3, 5].map((i) => parseInt(c.slice(i, i + 2), 16));
const { img, left, right } = drawnFace();

test('the usual face has the usual proportions', () => {
	for (const found of [usual(left, right), usual([100, 120], [150, 90])]) {
		const want = [2.215, 0.8836, 1.939, 0.4126, 0.133, 0.2103, 0.0861];
		ways(found).forEach((v, i) => assert.ok(Math.abs(v - want[i]) < 0.02, `${i}: ${v}`));
	}
	const boxed = usualIn([100, 100, 222, 227]);
	assert.ok(Math.abs(eyesApart(boxed) - 100) < 1.5 && Math.abs(Math.max(...boxed.jaw.map((p) => p[1])) - 327) < 1);
});

test('a face is painted with its colors', () => {
	const { face, photo, row } = make(img, usual(left, right), { length: 'neck' });
	assert.equal(face.length, SIZE * SIZE * 4);
	assert.equal(photo.length, CARD[0] * CARD[1] * 4);
	assert.deepEqual([at(face, 64, 60)[3], at(face, 2, 120)[3]], [255, 0], 'inside the jaw and outside');
	const [r, g, b] = rgb(row.skin);
	assert.ok(r > g && g > b && r > 200, row.skin);
	assert.ok(rgb(row.hair)[0] < 90 && rgb(row.brow)[0] < 130, `${row.hair} ${row.brow}`);
	assert.equal(row.locks, '0.2');
	assert.ok(row.look.split(' ').length === 8 && row.look.split(' ').slice(0, 5).every((v) => Math.abs(v) < 0.6), row.look);
	const bearded = make(img, usual(left, right), { beard: 'full', hair: '#201008', skin: '#eeccaa' });
	assert.equal(bearded.row.skin, '#eeccaa');
	assert.ok(at(bearded.face, 64, 100)[0] < at(face, 64, 100)[0] - 60, 'a beard is dark on the chin');
});

test('a face keeps the eyes, the mouth and the smooth skin of the photo', () => {
	const { face } = make(img, usual(left, right));
	const bright = (x, y) => { const [r, g, b] = at(face, x, y); return r * 0.3 + g * 0.59 + b * 0.11; };
	const skin = bright(40, 76);
	for (const x of [42, 85]) assert.ok(bright(x, 40) < skin * 0.5, `the iris at ${x}: ${bright(x, 40)}`);
	assert.ok(bright(64, 86) < skin * 0.7, 'the lips');
	// No flat patches: from one pixel of a cheek to the next there is no step.
	for (let x = 34; x < 46; x++) assert.ok(Math.abs(bright(x, 70) - bright(x + 1, 70)) < 6, `a step at ${x}`);
});

test('a shadow on one cheek and a lock of hair on the forehead are not painted on him', () => {
	const data = new Uint8ClampedArray(img.data);
	const [cx, cy, apart] = [(left[0] + right[0]) / 2, left[1], right[0] - left[0]];
	for (let py = 0; py < img.height; py++) {
		for (let px = 0; px < img.width; px++) {
			const [x, y] = [(px + 0.5 - cx) / apart, (py + 0.5 - cy) / apart];
			const i = (py * img.width + px) * 4;
			if (Math.hypot(x - 0.5, y - 0.45) < 0.22) for (let k = 0; k < 3; k++) data[i + k] *= 0.6;
			if (Math.abs(x - 0.3) < 0.12 && y < -0.52 && y > -1) data.set([50, 36, 26], i);
		}
	}
	const { face } = make({ ...img, data }, usual(left, right), { hair: '#4f3825', helmet: false });
	const bright = (x, y) => { const [r, g, b] = at(face, x, y); return r * 0.3 + g * 0.59 + b * 0.11; };
	const skin = bright(42, 72);
	assert.ok(bright(85, 72) > skin * 0.8, `the cheek: ${bright(85, 72)} beside ${skin}`);
	for (let x = 44; x < 90; x += 3) assert.ok(bright(x, 12) > skin * 0.9, `the forehead at ${x}: ${bright(x, 12)}`);
});

test('a helmet is no hair', () => {
	assert.ok(['#1f1814', '#33241a', '#4f3825', '#a5824f', '#84482a', '#8b8680'].every(likeHair));
	assert.ok(!['#f4f5f8', '#1c3f8a', '#c8142a', '#0e5a34'].some(likeHair));
});

// The drawn man with a helmet down to just above his brows, and its shadow below
const helmeted = (color, low = -0.5) => {
	const data = new Uint8ClampedArray(img.data);
	const [cx, cy, apart] = [(left[0] + right[0]) / 2, left[1], right[0] - left[0]];
	for (let py = 0; py < img.height; py++) {
		for (let px = 0; px < img.width; px++) {
			const [x, y] = [(px + 0.5 - cx) / apart, (py + 0.5 - cy) / apart];
			const i = (py * img.width + px) * 4;
			if ((x / 1.4) ** 2 + ((y + 0.35) / 1.7) ** 2 < 1 && y < low) data.set(color, i);
			else if (Math.abs(x) < 1.05 && y >= low && y < low + 0.06) for (let k = 0; k < 3; k++) data[i + k] *= 0.6;
		}
	}
	return { ...img, data };
};

test('a helmet in the photo is not left on the forehead', () => {
	const found = usual(left, right);
	const bare = make(img, found, { hair: '#4f3825' });
	assert.deepEqual(make(img, found, { hair: '#4f3825', helmet: false }).face, bare.face, 'a bare head is not taken for a helmet');
	for (const [name, color] of [['white', [240, 242, 246]], ['orange', [225, 75, 25]], ['black', [22, 22, 26]]]) {
		const photo = helmeted(color);
		// A black one is hard to tell from hair: then somebody says so.
		const { face, row } = make(photo, found, { hair: '#4f3825', ...(name === 'black' ? { helmet: true } : {}) });
		const skin = rgb(row.skin);
		for (let y = 2; y < 28; y += 2) {          // down to his brows
			for (let x = 32; x < 96; x += 4) {
				const c = at(face, x, y);
				const like = [[skin, 45], [at(bare.face, x, y), 20]].some(([want, far]) => c.slice(0, 3).every((v, k) => Math.abs(v - want[k]) < far));
				assert.ok(like, `${name} at ${x}, ${y}: ${c} on ${skin}`);
			}
		}
		// Below the eyes he is the same man, and his brows are not of the helmet's color.
		for (const [x, y] of [[64, 70], [44, 75], [84, 75], [64, 100]]) assert.ok(at(face, x, y).every((v, k) => Math.abs(v - at(bare.face, x, y)[k]) < 12), `${name} at ${x}, ${y}`);
		assert.ok(rgb(row.brow)[0] < 130 && likeHair(row.brow), `${name}: ${row.brow}`);
	}
});

test('a small or turned one is for the goal card only', () => {
	assert.equal(poorWhy(usual([10, 10], [30, 10])), 'small');
	assert.equal(poorWhy({ ...usual(left, right), turned: 40 }), 'turned');
	const { face, row } = make(img, { ...usual(left, right), turned: 40 });
	assert.equal(face, null);
	assert.deepEqual(Object.keys(rowFor('A B', row, undefined, 'a-b-photo.png')), ['name', 'photo', 'skin', 'hair', 'locks']);
});

test('points are moved, and what belongs to them goes along', () => {
	const found = usual(left, right);
	const before = structuredClone(found);
	moveHandle(found, 'chin', [before.jaw[11][0], before.jaw[11][1] + 20]);
	assert.equal(Math.round(found.jaw[11][1] - before.jaw[11][1]), 20);
	assert.ok(found.jaw[9][1] - before.jaw[9][1] > 5 && found.jaw[0][1] === before.jaw[0][1]);
	moveHandle(found, 'left', [left[0] - 4, left[1] + 2]);
	assert.deepEqual(found.eyes[0][3].map((v, i) => Math.round(v - before.eyes[0][3][i])), [-4, 2]);
	const brow = handles(found).browR2;
	moveHandle(found, 'browR2', [brow[0], brow[1] - 10]);
	assert.ok(Math.abs(handles(found).browR2[1] - brow[1] + 10) < 1e-9 && Math.abs(handles(found).browR1[1] - handles(before).browR1[1]) < 1e-9);
});

test('a head cut out of a photo gives the same face', () => {
	const found = usual(left, right);
	const box = headBox(found, img.width, img.height);
	assert.ok(box[0] >= 0 && box[0] + box[2] <= img.width && box[1] + box[3] <= img.height);
	const part = { width: box[2], height: box[3], data: new Uint8ClampedArray(box[2] * box[3] * 4) };
	for (let y = 0; y < box[3]; y++) part.data.set(img.data.subarray(((y + box[1]) * img.width + box[0]) * 4, ((y + box[1]) * img.width + box[0] + box[2]) * 4), y * box[2] * 4);
	const [a, b] = [make(img, found).face, make(part, moved(found, box[0], box[1], 1)).face];
	assert.ok(a.reduce((s, v, i) => s + Math.abs(v - b[i]), 0) / a.length < 0.5);
});

test('faces are kept with what they were made from, and not in the pack', async () => {
	const { pack } = await open(rules, folder(SAMPLE));
	const team = pack.teams[0];
	const man = team.men[0];
	const key = `${man.first} ${man.last}`.toLowerCase();
	const names = putPictures(pack, 'faces', key, { file: new Uint8Array(3), photo: new Uint8Array(4) });
	pack.faces[key] = rowFor('x', make(img, usual(left, right)).row, names.file, names.photo);
	const again = putPictures(pack, 'faces', key, { file: null, photo: new Uint8Array(5) });
	assert.deepEqual(again, { photo: names.photo });
	assert.deepEqual([...pack.files.keys()].filter((n) => n.startsWith('faces/')), [`faces/${names.photo}`], 'the old pictures are gone');
	pack.faces[key] = rowFor('x', { skin: '#ffffff', hair: '#000000', locks: '0.0' }, undefined, again.photo);
	const source = addSource(pack, 'faces', 'head.jpg', new Uint8Array(9));
	workOf(pack).faces[key] = { source, found: moved(usual(left, right), 0, 0, 1), style: { beard: 'full', length: 'neck', hair: 'x' }, card: true };
	workOf(pack).faces.nobody = { source, found: { left: [1, 2] } };
	assert.ok(![...(await save(rules, pack)).keys()].some((n) => n.includes('work')));
	const back = (await open(rules, await save(rules, pack, { work: true }))).pack;
	assert.deepEqual(Object.keys(back.work.faces), [key]);
	assert.deepEqual(back.work.faces[key].style, { beard: 'full', length: 'neck' });
	assert.ok(readFound(back.work.faces[key].found) && back.work.faces[key].card);
});

test('files and answers find their men', async () => {
	const { pack } = await open(rules, folder(SAMPLE));
	const [team, other] = pack.teams;
	const [man] = team.men;
	const is = (found, m = man) => assert.equal(found?.[1].id, m.id);
	is(manOfFile(pack, `${man.first} ${man.last}.jpg`));
	is(manOfFile(pack, `${man.first}-${man.last}-photo.PNG`.toLowerCase()));
	is(manOfFile(pack, `1995 card ${man.first} ${man.last} 12.webp`));
	assert.equal(manOfFile(pack, 'IMG_2044.jpg'), null);
	Object.assign(other.men[0], { first: man.first, last: man.last });
	assert.equal(manOfFile(pack, `${man.first} ${man.last}.jpg`), null, 'two men of one name');
	is(manOfFile(pack, `${man.first} ${man.last} (${other.code}).jpg`), other.men[0]);
	const second = team.men[1];
	const { styles, odd } = readHair(pack, `player,hair,length,beard\nHere they are, as I see them, all of them:\n${second.first} ${second.last},Dark,short,full\n| ${second.first} ${second.last} | grey | long | none |\nNobody Atall,brown,short,none\n${second.first} ${second.last},green,short,none`);
	assert.deepEqual(styles.map(([, m, style]) => [m.id, style]), [[second.id, { hair: '#33241a', length: 'short', beard: 'full' }], [second.id, { hair: '#8b8680', length: 'long', beard: 'none' }]]);
	assert.equal(odd.length, 2);
});

test('the questions to an assistant are those of the guide', () => {
	const guide = readFileSync(join(root, 'docs/GET-MORE.md'), 'utf8').split('\n').map((line) => line.trim());
	const pack = { info: { name: 'A' }, teams: [] };
	for (const text of [facePrompt(pack, []).split('Give me a direct link')[0], hairPrompt(), logoPrompt(pack, []).split('Give me direct links')[0]]) {
		for (const line of text.split('\n').map((l) => l.trim()).filter((l) => l.length > 70)) assert.ok(guide.includes(line), line);
	}
});
