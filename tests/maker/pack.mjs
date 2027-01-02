// The core of the league maker: packs opened, changed, checked and saved. node --test tests/maker/*.mjs
import test from 'node:test';
import assert from 'node:assert/strict';
import { check } from '../../maker/core/check.js';
import * as edit from '../../maker/core/edit.js';
import { contents, logosOf, namesOf, open, PackError, picture, played, rowOf, save } from '../../maker/core/pack.js';
import { GROUPS, lineUp, place, replace } from '../../maker/core/lines.js';
import { overall } from '../../maker/core/rules.js';
import { decode, encode, shown, table } from '../../maker/core/text.js';
import { workOf } from '../../maker/core/work.js';
import { folder, real, rules, same, SAMPLE, TOWNS } from './lib.mjs';

const opened = async (place, change = () => {}) => {
	const files = folder(place);
	change(files);
	return open(rules, files);
};
const info = (files) => JSON.parse(decode(files.get('pack.json')));
const mistakes = (pack) => check(rules, pack).filter((m) => m.level === 'mistake').map((m) => m.text);

test('the sample opens, has no mistakes, and is the same after saving', async () => {
	const { pack, notes } = await opened(SAMPLE);
	assert.deepEqual(notes, []);
	assert.deepEqual(check(rules, pack), []);
	assert.deepEqual(contents(pack), { logos: [6, 6], jerseys: [6, 6], statistics: [132, 132], faces: [0, 120], masks: [0, 12] });
	const files = await save(rules, pack);
	assert.equal(info(files).format, 2);
	const again = await open(rules, files);
	assert.deepEqual(again.notes, []);
	assert.equal(played(again.pack), played(pack));
	assert.deepEqual([...again.pack.files.keys()], [...pack.files.keys()]);
});

test('finished databases go back byte for byte until something in them changes', async () => {
	for (const place of [TOWNS, ...real()]) {
		const before = folder(place);
		const { pack, notes } = await open(rules, before);
		assert.deepEqual(notes.filter((n) => !n.includes('classic/')), [], place);
		const files = await save(rules, pack);
		assert.equal(info(files).format, 1);
		for (const [name, bytes] of files) if (/\.(db|bin)$/.test(name)) assert.ok(same(bytes, before.get(name)), name);
		const [was, is] = [info(before), info(files)];
		assert.deepEqual({ ...is, files: null, contents: null }, { ...was, files: null, contents: null });
		for (const [name, sum] of Object.entries(was.files)) if (name !== 'classic.json') assert.equal(is.files[name], sum);
		for (const kind of ['logos', 'jerseys', 'statistics', 'faces', 'masks']) assert.deepEqual(is.contents[kind], was.contents[kind], `${place} ${kind}`);
		assert.deepEqual(mistakes(pack), [], place);
		// a changed player: readable files, with the same set number
		const man = pack.teams[0].men[0];
		edit.setMan(rules, pack, pack.teams[0], man, 'speed', man.ratings.speed === 75 ? 80 : 75);
		const changed = await save(rules, pack);
		assert.equal(info(changed).format, 2);
		assert.equal(info(changed).set, was.set);
		assert.ok(!changed.has('teams.db'));
		const again = await open(rules, changed);
		for (const team of pack.teams) assert.equal(Object.keys(logosOf(again.pack, { ...team, original: null })).length, Object.keys(logosOf(pack, team)).length, `${place} ${team.code}`);
		assert.deepEqual(again.notes, [], place);
		assert.equal(played(again.pack), played(pack), place);
	}
});

test('every mistake is found and has a place', async () => {
	const second = decode(folder(SAMPLE).get('players.csv')).split('\n')[1];
	const columns = decode(folder(SAMPLE).get('players.csv')).split('\n')[0].split(',');
	const put = (name, from, to) => (files) => files.set(name, encode(decode(files.get(name)).replace(from, to)));
	const cell = (column, text) => put('players.csv', second, second.split(',').map((c, i) => (i === columns.indexOf(column) ? text : c)).join(','));
	const cases = [
		[cell('speed', '97'), 'speed must be 25-100 in steps of 5', 'players', 'speed'], [cell('speed', 'fast'), 'speed must be', 'players', 'speed'],
		[cell('number', '100'), 'the number must be 0-99', 'players', 'number'], [cell('number', ''), 'the number must be 0-99', 'players', 'number'],
		[cell('position', 'X'), 'the position must be', 'players', 'position'], [cell('hand', 'X'), 'the hand must be', 'players', 'hand'],
		[cell('last', ''), 'the last name is missing', 'players', 'last'], [cell('last', 'Abcdefghijklmnopq'), 'longer than 16 letters', 'players', 'last'],
		[cell('first', 'Юрий'), 'a letter that the game cannot show', 'players', 'first'], [cell('goals', '-1'), 'goals must be', 'players', 'goals'],
		[put('players.csv', /\nANC.*/g, ''), 'ANC has 0 skaters', 'players', undefined],
		[put('teams.json', '"ANC"', '"OWL"'), 'Two teams have the code OWL', 'teams', 'code'], [put('teams.json', '"ANC"', '"anc"'), 'capital letters or digits', 'teams', 'code'],
		[put('teams.json', 'Gullhaven Anchors', 'The Anchors of Gullhaven'), 'longer than 21 letters', 'teams', 'name'],
		[put('teams.json', '"1f4d3a"', '"greenish"'), 'greenish is no color', 'jerseys', 'home.shoulders'],
		[put('teams.json', '"code": "ANC"', '"code": "ANC", "original": "XYZ"'), 'no club of the original game', 'jerseys', 'original'],
		[put('teams.json', '"code": "ANC"', '"code": "ANC", "ratings": {"home": 20}'), 'home must be 0-15', 'teams', 'home'],
		[put('pack.json', 'harbor_league', 'My League'), 'The ID must be', 'pack', 'id'], [put('pack.json', 'Harbor League', 'N'.repeat(40)), 'longer than 32', 'pack', 'name'],
	];
	for (const [change, text, page, field] of cases) {
		const found = check(rules, (await opened(SAMPLE, change)).pack).filter((m) => m.level === 'mistake');
		const it = found.find((m) => m.text.includes(text));
		assert.ok(it, `${text}: ${JSON.stringify(found.slice(0, 3))}`);
		assert.deepEqual([it.page, it.field], [page, field], text);
	}
	// lines that do not fit are left out with a note, and the game makes them
	for (const row of ['OWL,line3,1,2,3', 'OWL,line3,20', 'OWL,line1,20,47,28', 'OWL,pair2,41,41', 'OWL,line9,20,47,28', 'XXX,line1,20,47,28']) {
		const { pack, notes } = await opened(SAMPLE, (files) => files.set('lines.csv', encode(decode(files.get('lines.csv')) + row + '\n')));
		assert.equal(notes.length, 1, row);
		assert.deepEqual(mistakes(pack), []);
	}
	for (const [change, text] of [[(f) => f.delete('pack.json'), 'no pack.json'], [(f) => f.delete('teams.json'), 'no teams.json'], [(f) => f.set('teams.json', encode('{')), 'cannot be read'],
		[put('pack.json', '"format": 2', '"format": 3'), 'another version'], [put('pack.json', '"format": 2', '"format": 2, "needs": ["moon-hockey"]'), 'newer version']]) {
		await assert.rejects(opened(SAMPLE, change), (e) => e instanceof PackError && e.message.includes(text), text);
	}
	const broken = folder(TOWNS);
	broken.set('key.db', broken.get('key.db').slice(0, 40));
	const { pack } = await open(rules, broken);
	assert.ok(mistakes(pack).length);
});

test('tables from spreadsheets, and letters', async () => {
	const { pack: plain } = await opened(SAMPLE);
	const { pack } = await opened(SAMPLE, (files) => files.set('players.csv', encode('\ufeff' + decode(files.get('players.csv')).replaceAll(',', ';').replaceAll('\n', '\r\n').replace('shot_power', 'Shot Power') + ';;;\r\n')));
	assert.equal(played(pack), played(plain));
	assert.deepEqual(table('a,b\n"x, ""y""",2').rows[0].cells, { a: 'x, "y"', b: '2' });
	assert.equal(decode(new Uint8Array([0x4d, 0xe4, 0x6b])), 'Mäk');
	assert.equal(shown('Škoda Mäkelä Łukasz'), 'Skoda Mäkelä Lukasz');
	assert.equal(shown('Юрий'), null);
	edit.setMan(rules, pack, pack.teams[0], pack.teams[0].men[0], 'last', 'Dvořák, "Jr"');
	const again = await open(rules, await save(rules, pack));
	assert.equal(again.pack.teams[0].men[0].last, 'Dvorák, "Jr"');
});

test('lines, faces, masks and logos follow their men and teams', async () => {
	const { pack } = await opened(TOWNS);
	const [owl, anc] = pack.teams;
	const man = owl.men.find((m) => m.id === owl.lines.line1[1]);
	const name = () => `${man.first} ${man.last}`.toLowerCase();
	const goalie = owl.men.find((m) => m.position === 'G');
	pack.info.tag = 'TWO';
	pack.files = new Map([['logos/TWO-OWL.png', 1], ['logos/OWL-chest-dark.svg', 2], ['logos/TWO-ANC.png', 3], ['faces/a.webp', 4], ['faces/b.png', 5], ['masks/m.png', 6], ['faces/left.png', 7]].map(([n, b]) => [n, new Uint8Array([b])]));
	pack.faces = { [name()]: { name: 'X', file: 'a.png', photo: 'b.png', skin: '#ffffff', look: '1' }, 'up here (owl)': { file: 'a.png' } };
	pack.masks = { [`${goalie.first} ${goalie.last}`.toLowerCase()]: { file: 'm.png' } };
	assert.deepEqual(contents(pack).faces, [1, 40]);

	edit.setMan(rules, pack, owl, man, 'last', 'Newname');
	assert.ok(pack.faces[name()] && rowOf(pack, 'faces', owl, man).row.file === 'a.png');
	const units = Object.keys(owl.lines).filter((u) => owl.lines[u].includes(man.id));
	assert.ok(units.includes('line1'));
	edit.moveMan(rules, pack, owl, man, anc);
	assert.ok(units.every((u) => !owl.lines[u].includes(man.id)) && anc.men.includes(man) && rowOf(pack, 'faces', anc, man).row);

	edit.setCode(pack, owl, 'HOO');
	assert.deepEqual(logosOf(pack, owl), { '': 'logos/TWO-HOO.png', 'chest-dark': 'logos/HOO-chest-dark.svg' });
	assert.ok(pack.faces['up here (hoo)']);

	edit.dropPicture(pack, 'faces', anc, man, true);
	assert.deepEqual(pack.faces[name()], { name: `${man.first} ${man.last}`, photo: 'b.png', skin: '#ffffff', none: true });
	edit.dropPicture(pack, 'faces', anc, man);
	edit.dropPicture(pack, 'masks', owl, goalie);
	delete pack.faces['up here (hoo)'];
	const files = await save(rules, pack);
	assert.deepEqual(JSON.parse(decode(files.get('faces/faces.json'))).faces, { [name()]: { name: `${man.first} ${man.last}`, none: true } });
	assert.deepEqual(JSON.parse(decode(files.get('masks/masks.json'))), { version: 1, masks: {} });     // empty, but there
	assert.deepEqual([...files.keys()].filter((n) => /^(faces|masks)\/.*(png|webp)$/.test(n)), []);
	assert.ok(![...(await save(rules, pack, { people: false })).keys()].some((n) => /^(faces|masks)/.test(n)));

	edit.asNew(pack, 'my_own', 'My Own');
	assert.ok(pack.files.has('logos/HOO.png') && !('set' in info(await save(rules, pack))));
	edit.removeTeam(pack, owl);
	assert.ok(!pack.files.has('logos/HOO.png') && mistakes(pack).some((t) => t.includes('1 teams')));
});

test('faces and masks go by the letters that the game has', async () => {
	const { pack } = await opened(SAMPLE);
	const [owl, anc] = pack.teams;
	const [man, other] = [owl, anc].map((t) => t.men.find((m) => m.position !== 'G'));
	const goalie = owl.men.find((m) => m.position === 'G');
	for (const [team, m, first, last] of [[owl, man, 'Dane', 'Šimek'], [owl, goalie, 'Łukas', 'Dvořák']]) {
		edit.setMan(rules, pack, team, m, 'first', first);
		edit.setMan(rules, pack, team, m, 'last', last);
	}
	pack.files.set('work/faces-1.png', new Uint8Array(3));
	for (const [kind, m] of [['faces', man], ['masks', goalie]]) {
		const { key } = rowOf(pack, kind, owl, m);
		const { file } = edit.putPictures(pack, kind, key, { file: new Uint8Array(4) });
		pack[kind][key] = { file };
	}
	workOf(pack).masks['łukas dvořák'] = { photos: [] };
	const rows = (files, kind) => JSON.parse(decode(files.get(`${kind}/${kind}.json`)))[kind];
	let files = await save(rules, pack, { work: true });
	assert.deepEqual([rows(files, 'faces'), rows(files, 'masks')], [{ 'dane simek': { file: 'dane-simek.png' } }, { 'lukas dvorák': { file: Object.values(pack.masks)[0].file } }]);
	assert.deepEqual(Object.keys(JSON.parse(decode(files.get('work.json'))).masks), ['lukas dvorák']);
	assert.deepEqual(contents((await open(rules, files)).pack), contents(pack));
	assert.deepEqual(namesOf(pack).teams[0].men.find((m) => m[2] === man.number && m[3] === man.position).slice(0, 2), ['Dane', 'Simek']);
	assert.ok(pack.faces['dane šimek'], 'the open pack keeps his letters');
	// another team has a Dane Simek of its own, who has no face
	edit.setMan(rules, pack, anc, other, 'first', 'Dane');
	edit.setMan(rules, pack, anc, other, 'last', 'Simek');
	files = await save(rules, pack);
	assert.deepEqual(Object.keys(rows(files, 'faces')), ['dane simek (owl)']);
	assert.deepEqual(contents((await open(rules, files)).pack).faces, [1, 120]);
});

test('a code that another team has is not taken', async () => {
	const { pack } = await opened(SAMPLE);
	const [owl, anc] = pack.teams;
	const before = [...pack.files];
	edit.setCode(pack, owl, 'ANC');
	assert.deepEqual([owl.code, [...pack.files]], ['OWL', before]);
	assert.equal(edit.ownerOfCode(pack, owl, 'ANC'), anc);
	const [was, is] = [logosOf(pack, owl), logosOf(pack, anc)].map((l) => pack.files.get(l['']));
	for (const [team, code] of [[owl, 'TMP'], [anc, 'OWL'], [owl, 'ANC']]) edit.setCode(pack, team, code);
	assert.deepEqual([owl, anc].map((t) => pack.files.get(logosOf(pack, t)[''])), [was, is], 'swapped by way of a third one');
});

test('the file to go on later keeps two teams of one code apart', async () => {
	const { pack } = await opened(SAMPLE);
	pack.teams[1].code = pack.teams[3].code = 'OWL';
	const files = await save(rules, pack, { work: true });
	const again = await open(rules, files);
	assert.equal(played(again.pack), played(pack));
	assert.deepEqual(again.notes, []);
	assert.ok(mistakes(again.pack).includes('Two teams have the code OWL'));
	assert.ok(!decode((await save(rules, pack)).get('players.csv')).includes('~'));
	// without two of one, nothing more is in it, as in the files of before
	assert.ok(!('codes' in JSON.parse(decode((await save(rules, (await opened(SAMPLE)).pack, { work: true })).get('work.json')))));
});

test('a new name in two steps brings nobody else\'s face', async () => {
	const { pack } = await opened(SAMPLE);
	const [owl, anc] = pack.teams;
	const [man, other] = [owl, anc].map((t) => t.men.find((m) => m.position !== 'G'));
	const call = (team, m, first, last) => { edit.setMan(rules, pack, team, m, 'first', first); edit.setMan(rules, pack, team, m, 'last', last); };
	call(owl, man, 'John', 'Smith');
	call(anc, other, 'Mike', 'Smith');
	pack.files.set('faces/m.png', new Uint8Array(3));
	pack.faces = { 'mike smith': { file: 'm.png' } };
	call(owl, man, 'Mike', 'Jones');
	assert.equal(rowOf(pack, 'faces', owl, man).row, null);
	assert.deepEqual(rowOf(pack, 'faces', anc, other).row, { file: 'm.png' });
	// a face that waits for somebody of its name is still his
	pack.faces['max powers'] = { file: 'm.png' };
	call(owl, man, 'Max', 'Powers');
	assert.ok(rowOf(pack, 'faces', owl, man).row);
});

test('lines: a man has one place in each group, and nobody is lost', async () => {
	for (const from of [SAMPLE, TOWNS]) {
		const { pack } = await opened(from);
		const team = pack.teams[1];
		const sound = (why) => {
			const now = lineUp(rules, team);
			for (const [group, units] of Object.entries(GROUPS)) {
				const men = units.flatMap((unit) => now[unit]);
				if (group !== 'attackers') assert.equal(new Set(men).size, men.length, `${why}: ${group}`);
				assert.ok(men.every((id) => team.men.some((m) => m.id === id)), `${why}: ${group} has strangers`);
			}
			assert.deepEqual(mistakes(pack), []);
			return now;
		};
		const before = lineUp(rules, team);
		place(rules, team, 'line1', 0, before.line3[2]);
		let now = sound('swapped');
		assert.deepEqual([now.line1[0], now.line3[2]], [before.line3[2], before.line1[0]]);
		place(rules, team, 'line1', 0, now.line1[2]);
		now = sound('swapped within');
		assert.deepEqual([now.line1[0], now.line1[2]], [before.line1[2], before.line3[2]]);
		const spare = team.men.find((m) => m.position !== 'D' && m.position !== 'G' && !GROUPS.forwards.some((unit) => now[unit].includes(m.id)));
		place(rules, team, 'line2', 1, spare.id);
		now = sound('from the stands');
		assert.ok(now.line2[1] === spare.id && !GROUPS.forwards.some((unit) => now[unit].includes(before.line2[1])));
		for (const unit of ['pair2', 'power1', 'kill2', 'goalies', 'attackers']) place(rules, team, unit, 1, now[unit === 'goalies' ? unit : unit.replace('2', '1')][0]);
		now = sound('everywhere');
		// saved and opened again they are the same
		const again = await open(rules, await save(rules, pack));
		assert.deepEqual(again.notes, []);
		assert.equal(played(again.pack), played(pack));
		// whoever leaves is followed by one who is free
		for (const id of [now.line1[1], now.pair1[0], now.power2[0]]) {
			const man = team.men.find((m) => m.id === id);
			if (!man) continue;
			edit.addMan(rules, team, { first: 'New', last: `Man${id}`, position: man.position });
			edit.removeMan(rules, pack, team, man);
			sound(`without ${man.last}`);
			assert.ok(GROUPS.forwards.every((unit) => team.lines[unit]));
		}
		// nobody to follow: the game makes the lines
		const only = team.men.filter((m) => m.position === 'G')[0];
		replace(rules, team, only);
		assert.ok(!team.lines.goalies?.includes(only.id));
	}
	// eleven forwards: one plays twice, and it can be another one
	const { pack } = await opened(SAMPLE);
	const [team] = pack.teams;
	team.lines = {};
	while (team.men.filter((m) => m.position !== 'D' && m.position !== 'G').length > 11) team.men.splice(team.men.findLastIndex((m) => m.position !== 'D' && m.position !== 'G'), 1);
	const places = () => GROUPS.forwards.flatMap((unit) => lineUp(rules, team)[unit]);
	const twice = () => places().filter((id, i, all) => all.indexOf(id) !== i);
	const [first] = twice();
	const at = places().lastIndexOf(first);
	const other = places().find((id, i) => id !== first && Math.floor(i / 3) !== Math.floor(at / 3));
	place(rules, team, `line${Math.floor(at / 3) + 1}`, at % 3, other);
	assert.deepEqual(twice(), [other]);
	assert.equal(new Set(places()).size, 11);
});

test('a man is made better or worse, or a goalie', async () => {
	const { pack } = await opened(SAMPLE);
	const team = pack.teams[0];
	for (const man of team.men) {
		for (const wanted of [90, 45, 70]) {
			edit.setOverall(rules, man, wanted);
			assert.ok(Math.abs(overall(rules, man) - wanted) <= 3, `${man.last} ${wanted} ${overall(rules, man)}`);
		}
	}
	const man = team.men.find((m) => m.position === 'C');
	const before = JSON.stringify(man.ratings);
	edit.setOverall(rules, man, NaN);
	assert.equal(JSON.stringify(man.ratings), before, 'no number, no change');
	edit.setMan(rules, pack, team, man, 'position', 'G');
	assert.deepEqual(Object.keys(man.ratings).sort(), rules.ratingsOf('goalie').sort());
	assert.ok(Math.abs(overall(rules, man) - 70) <= 3);
	assert.ok(!Object.values(team.lines).flat().includes(man.id));
	assert.deepEqual(mistakes(pack), []);
});

test('a new team needs only players', async () => {
	const { pack } = await opened(SAMPLE);
	const team = edit.addTeam(rules, pack, { name: 'Ärla Bay' });
	assert.equal(team.code, 'ARL');
	for (let i = 0; i < 20; i++) edit.addMan(rules, team, { first: 'A', last: `M${i}`, position: i > 17 ? 'G' : i > 11 ? 'D' : 'LCR'[i % 3] });
	assert.deepEqual(check(rules, pack), []);
	assert.equal(new Set(team.men.map((m) => m.number)).size, 20);
	assert.equal(edit.idFrom('Ärla Bay & Co!'), 'arla_bay_co');
	assert.equal(edit.idFrom('Ä'), 'a_league');
	assert.equal(picture(pack, 'faces', undefined), null);
});
