// Packs that the maker saved, read by the game itself (tests/maker/game.gd): node tests/maker/game.mjs
// Each pack goes through the maker twice: as it is, and as readable files. Teams, players, lines, statistics and colors have
// to be the original's. The lines that the game makes by itself have to be those that the page shows (maker/core/lines.js). Needs Godot and the game's files; takes the real packs too, where there are any.
import { execFileSync, spawnSync } from 'node:child_process';
import { mkdirSync, readFileSync, rmSync, writeFileSync } from 'node:fs';
import { basename, dirname, join } from 'node:path';
import { namesOf, newLooks, open, save } from '../../maker/core/pack.js';
import { inventRatings, inventTeam } from '../../maker/core/invent.js';
import { lineUp } from '../../maker/core/lines.js';
import { addMan, addTeam } from '../../maker/core/edit.js';
import { make } from '../../maker/core/mask.js';
import { unzip, zip } from '../../maker/core/zip.js';
import { folder, MASK_COLORS, maskPhoto, png, readPng, real, root, rules, SAMPLE, TOWNS } from './lib.mjs';

const out = join(root, 'tmp/maker-game');
rmSync(out, { recursive: true, force: true });
const put = async (files, place) => {
	// through a zip, as the player gets it
	for (const [name, bytes] of await unzip(await zip(files))) {
		mkdirSync(dirname(join(place, name)), { recursive: true });
		writeFileSync(join(place, name), bytes);
	}
};
const pairs = [];
// The lines that the page shows for a pack, as the places of the game's table
const expected = {};
const expect = (pack, place) => {
	expected[place] = pack.teams.map((team) => {
		const places = new Map([...team.men.filter((m) => m.position !== 'G').map((m, i) => [m.id, i]), ...team.men.filter((m) => m.position === 'G').map((m, i) => [m.id, 25 + i])]);
		const lines = lineUp(rules, team);
		return Object.keys(rules.lines).flatMap((unit) => lines[unit].map((id) => places.get(id) ?? 100));
	});
};
for (const from of [SAMPLE, TOWNS, ...real()]) {
	const { pack } = await open(rules, folder(from));
	await put(await save(rules, pack), join(out, 'same', pack.info.id));
	pairs.push(from, join(out, 'same', pack.info.id));
	if (pack.origin.format === 2) continue;
	pack.origin.played = '';        // as if a player had been changed
	await put(await save(rules, pack), join(out, 'tables', pack.info.id));
	pairs.push(from, join(out, 'tables', pack.info.id));
}
// without lines of its own, and with only some
for (const from of [SAMPLE, TOWNS, ...real()]) {
	for (const some of [0, 1, 2, 3]) {
		const { pack } = await open(rules, folder(from));
		if (pack.origin.format === 1) pack.origin.played = '';
		const full = pack.teams.map((team) => lineUp(rules, team));
		pack.teams.forEach((team, t) => {
			team.lines = Object.fromEntries(Object.entries(full[t]).filter(([unit], i) => some && (i * 7 + t * 3 + some) % 4 === 0));
			// men without statistics, and a team of few forwards
			if (some === 2) for (const m of team.men) m.stats = {};
			if (some === 3) {
				team.lines = {};
				while (team.men.filter((m) => m.position !== 'D' && m.position !== 'G').length > 9 + (t % 3) && team.men.filter((m) => m.position !== 'G').length > 18) team.men.splice(team.men.findLastIndex((m) => m.position !== 'D' && m.position !== 'G'), 1);
			}
		});
		const place = join(out, `lines${some}`, pack.info.id);
		await put(await save(rules, pack, { people: false }), place);
		expect(pack, place);
		pairs.push('-', place);
	}
}
// a new league of invented teams
const league = { info: { id: 'brand_new', name: 'Brand New', version: 1 }, teams: [], faces: null, masks: null, small: null, files: new Map(), origin: null };
const taken = new Set();
for (let t = 0; t < 32; t++) {
	const team = addTeam(rules, league, { name: `Town ${t}` });
	for (const { role, ...man } of inventTeam(t, taken)) addMan(rules, team, { ...man, ratings: inventRatings({ role, ...man }, t * 100 + man.number) });
}
await put(await save(rules, league), join(out, 'new', 'brand_new'));
expect(league, join(out, 'new', 'brand_new'));
// only looks: for the sample's teams, as the page makes them
const { pack: sample } = await open(rules, folder(SAMPLE));
const looks = newLooks(namesOf(sample), { id: 'harbor_looks', name: 'Harbor looks' });
looks.files.set('logos/OWL.png', png(maskPhoto(0).img));
await put(await save(rules, looks), join(out, 'looks', 'harbor_looks'));
writeFileSync(join(out, 'lines.json'), JSON.stringify(expected));
pairs.push('-', join(out, 'new', 'brand_new'));

// The same mask as tools/masks.gd makes of the same photos and points
const photos = join(out, 'photos');
const masks = join(out, 'masks');
mkdirSync(photos, { recursive: true });
mkdirSync(masks, { recursive: true });
const shots = [0, 0.5].map((turn, i) => ({ ...maskPhoto(turn), file: `photo-${i}.png`, blur: 2 - i }));
for (const { file, img } of shots) writeFileSync(join(photos, file), png(img));
shots[0].skip = [[[60, 20], [90, 20], [75, 50]]];
shots[1].outline = [[10, 5], [150, 5], [150, 180], [10, 180]];
const recipe = { shape: 'mask', shell: '#ffff00', cage: '#f5f7fa', colors: MASK_COLORS, photos: shots };
writeFileSync(join(masks, 'recipe.json'), JSON.stringify({ 'Test Goalie': { ...recipe, photos: shots.map(({ img, ...rest }) => rest) } }));
const tool = spawnSync(join(root, 'tools/masks.sh'), [photos, masks], { encoding: 'utf8', timeout: 60000 });
if (tool.status !== 0) throw new Error(tool.stdout + tool.stderr);
const theirs = readPng(readFileSync(join(masks, 'test-goalie.png')));
const ours = make(recipe).image;
let odd = 0;
for (let i = 0; i < ours.data.length; i += 4) if (Math.abs(theirs.data[i + 3] - ours.data[i + 3]) > 40 || (theirs.data[i + 3] > 128 && [0, 1, 2].some((k) => Math.abs(theirs.data[i + k] - ours.data[i + k]) > 40))) odd++;
const sameMask = odd < ours.data.length / 4 / 200;
console.log(`${sameMask ? 'ok  ' : 'FAIL'} a mask of the page is that of tools/masks.sh (${odd} of ${ours.data.length / 4} pixels differ)`);

const godot = execFileSync(join(root, 'tools/find-godot.sh'), { encoding: 'utf8' }).trim();
const done = spawnSync(godot, ['--headless', '--path', root, '--script', 'tests/maker/game.gd', '--', join(out, 'lines.json'), join(out, 'looks', 'harbor_looks'), ...pairs], { encoding: 'utf8', timeout: 120000 });
const said = (done.stdout + done.stderr).split('\n').filter((line) => /^(ok|FAIL)|SCRIPT ERROR|Parse Error|cannot be/.test(line));
console.log(said.map((line) => line.replaceAll(root + '/', '').slice(0, 400)).join('\n'));
const good = sameMask && done.status === 0 && said.filter((line) => line.startsWith('ok')).length === pairs.length / 2 + 1;
console.log(good ? `MAKER AND GAME PASS (${pairs.length / 2} packs)` : 'MAKER AND GAME FAIL');
if (good) rmSync(out, { recursive: true });
console.log(good ? '' : `The packs are in ${basename(out)} of tmp/`);
process.exit(good ? 0 : 1);
