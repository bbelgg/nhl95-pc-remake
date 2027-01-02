// The league maker in a real headless Chrome, with the site's own rules:
//   node tests/web/maker.mjs [out folder]        (needs Node 22 or newer; neither Godot nor the game's files)
// A new league, the example changed and saved as a zip, mistakes, undo, a reload, and a pack of finished databases with faces.
// Pictures of every page go to the out folder. PACK=<folder> looks through a pack of your own as well.
import { execFileSync } from 'node:child_process';
import { existsSync, mkdirSync, readdirSync, readFileSync, rmSync, writeFileSync } from 'node:fs';
import { join, resolve } from 'node:path';
import { open } from '../../maker/core/pack.js';
import { unzip, zip } from '../../maker/core/zip.js';
import { databank, drawnFace, folder, maskPhoto, png, ring, rules, SAMPLE, TOWNS } from '../maker/lib.mjs';
import { browse, check, finish, root, serve, sleep, until, wrong } from './lib.mjs';

const out = resolve(process.argv[2] ?? join(root, 'tmp/web/maker-test'));
rmSync(join(out, 'downloads'), { recursive: true, force: true });
mkdirSync(join(out, 'downloads'), { recursive: true });
execFileSync(join(root, 'tools/build-maker.sh'), [join(out, 'maker')]);

// two towns with a face, a photo and a mask, as a zip
const PNG = new Uint8Array(Buffer.from('iVBORw0KGgoAAAANSUhEUgAAAAoAAAAKCAIAAAACUFjqAAAAEklEQVR4nGP4z8CABzGMSjNgCQBnmGOdrrFQwAAAAABJRU5ErkJggg==', 'base64'));
const towns = folder(TOWNS);
const men = (await open(rules, towns)).pack.teams[0].men;
const [skater, goalie] = ['C', 'G'].map((p) => men.find((m) => m.position === p)).map((m) => `${m.first} ${m.last}`);
towns.set('faces/faces.json', new TextEncoder().encode(JSON.stringify({ version: 1, faces: { [skater.toLowerCase()]: { name: skater, file: 'a.png', photo: 'b.png' } } })));
towns.set('masks/masks.json', new TextEncoder().encode(JSON.stringify({ version: 1, masks: { [goalie.toLowerCase()]: { file: 'm.png' } } })));
for (const name of ['faces/a.png', 'faces/b.png', 'masks/m.png']) towns.set(name, PNG);
const townsZip = join(out, 'two_towns.zip');
writeFileSync(townsZip, await zip(new Map([...towns].map(([name, bytes]) => [`two_towns/${name}`, bytes]))));
mkdirSync(join(out, 'pictures'), { recursive: true });
for (const name of ['OWL.png', 'FOX-dark.png', 'Nobody.png']) writeFileSync(join(out, 'pictures', name), png(ring([255, 255, 255, 255], 300)));
writeFileSync(join(out, 'pictures/tiny.png'), png(ring([0, 0, 0, 0], 24)));
const maskShot = maskPhoto(0, 30);
const face = drawnFace(70, 500, 560);
const players = (await open(rules, towns)).pack.teams[0].men.filter((m) => m.position !== 'G').slice(3, 6).map((m) => `${m.first} ${m.last}`);
writeFileSync(join(out, 'pictures/BOS.png'), png(ring([255, 255, 255, 255], 300)));
for (const name of [...players, 'Nobody Atall']) writeFileSync(join(out, `pictures/${name}.png`), png(face.img));
writeFileSync(join(out, 'pictures/mask.png'), png(maskShot.img));
writeFileSync(join(out, 'statistics.zip'), await zip(new Map(Object.entries(databank()).map(([name, text]) => [name, new TextEncoder().encode(text)]))));
writeFileSync(join(out, 'bad.zip'), 'this is no zip file');

const server = await serve({ web: join(out, 'maker') });
const browser = await browse(out);
try {
	const page = await browser.visitor({ width: 1400, height: 950 });
	const { run, send, lines, shot } = page;
	await send('DOM.enable');
	await browser.all.send('Browser.setDownloadBehavior', { behavior: 'allow', browserContextId: page.context, downloadPath: join(out, 'downloads') });
	const go = async () => {
		await page.go(server.url);
		await until(() => page.peek('document.documentElement.dataset.ready'), 6, 'the page');
	};
	const click = (what) => run(`(() => { const el = ${what.startsWith('document') ? what : `document.querySelector(${JSON.stringify(what)})`}; if (!el) throw new Error('no ' + ${JSON.stringify(what)}); el.scrollIntoView({ block: 'center' }); el.click(); })()`);
	const named = (text, inside = 'main') => `document.querySelector('${inside}') && [...document.querySelectorAll('${inside} button')].find((b) => b.textContent.trim().startsWith(${JSON.stringify(text)}))`;
	const there = (what, seconds = 5) => until(() => page.peek(`!!(${what})`), seconds, what);       // a dialog may come a moment later
	const press = async (text, inside) => { await there(named(text, inside)); await click(named(text, inside)); };
	const text = (what) => run(`document.querySelector(${JSON.stringify(what)})?.textContent ?? ''`);
	// as a person: into the field, everything in it marked, the new value, and on with Tab
	const write = async (what, value) => {
		await there(what);
		await run(`(() => { const el = ${what}; el.scrollIntoView({ block: 'center' }); el.focus(); el.select(); })()`);
		if (value) await send('Input.insertText', { text: value });
		else await page.key('Backspace', 8, { hold: 10 });
		await page.key('Tab', 9, { hold: 10 });
	};
	const cell = (name, row = 0, field = '') => `[...document.querySelectorAll('[data-at$=":${name}"]')][${row}]${field}`;
	const choose = async (what, ...files) => {
		const { root: dom } = (await send('DOM.getDocument')).result;
		const { nodeId } = (await send('DOM.querySelector', { nodeId: dom.nodeId, selector: what })).result;
		await send('DOM.setFileInputFiles', { nodeId, files });
	};
	const home = async () => { await click('#home'); await until(() => page.peek("!!document.getElementById('example')"), 5, 'the start page'); };
	const shown = (words) => until(() => page.peek(`document.querySelector('main').textContent.includes(${JSON.stringify(words)})`), 15, words);
	const idle = async () => { await sleep(60); await until(() => page.peek("document.getElementById('busy').hidden"), 20, 'the work'); };
	// the example, in place of whatever is unfinished
	const example = async () => {
		await click('#example');
		const open = "document.querySelector('#pages [data-page=teams]')";
		if (await until(() => page.peek(`document.querySelector('dialog') ? 'asks' : ${open} && 'open'`), 10, 'the example') === 'asks') await press('Leave it', 'dialog');
		await there(open, 10);
		await idle();
	};
	const download = async (name) => {
		const file = join(out, 'downloads', name);
		await until(() => existsSync(file) && !readdirSync(join(out, 'downloads')).some((n) => n.endsWith('.crdownload')), 15, name);
		const files = await unzip(new Uint8Array(readFileSync(file)));
		return { files, info: JSON.parse(new TextDecoder().decode([...files].find(([n]) => n.endsWith('pack.json'))[1])) };
	};

	await go();
	await shot('1-start');

	// a new league
	await click('#new');
	await write("document.querySelector('dialog [name=name]')", 'Lake League');
	await write("document.querySelector('dialog [name=teams]')", '4');
	await shot('2-new');
	await press('Make it', 'dialog');
	await shown('Teams (4)');
	check((await text('#name')) === 'Lake League' && (await text('#version')) === 'version 1', 'a new league of four teams');
	await shot('3-teams');
	await click('#add-team');
	await shown('Teams (5)');
	await click('#remove-team');
	await shown('Teams (4)');
	await press('Undo', '#said');
	await shown('Teams (5)');
	await click('[data-page=finish]');
	await click('#save');
	const lake = await download('lake_league-1.zip');
	const { pack: lakePack, notes } = await open(rules, lake.files);
	check(lake.info.format === 2 && lakePack.teams.length === 5 && !notes.length, 'it is saved as a zip with five teams');

	// the example: a player changed, moved and undone
	await home();
	await click('#example');
	await idle();
	await shown('Teams (6)');
	await click('[data-page=players]');
	const was = await run(cell('last', 0, '.value'));
	await write(cell('last'), 'Mäkelä');
	check(await run(cell('last', 0, '.value')) === 'Mäkelä' && await run("document.activeElement.dataset.at?.endsWith(':position')"), 'a name is changed, and Tab goes on to the next field');
	await write(cell('overall'), '90');
	check(Math.abs(Number(await run(cell('overall', 0, '.value'))) - 90) <= 3, 'a player is made better', await run(cell('overall', 0, '.value')));
	await shot('4-players');
	await click('[data-tab=ratings]');
	await shot('5-ratings');
	await write(cell('speed'), '97');
	check(await run(cell('speed', 0, ".getAttribute('aria-invalid')")) === 'true' && await text('.count') === '1', 'a value that the game does not take is marked');
	await click('[data-page=finish]');
	check(await run("document.querySelector('#save').disabled"), 'a pack with a mistake is not saved');
	await shot('6-mistakes');
	await click('.problems button');
	check(await run("document.activeElement.dataset.at.endsWith(':speed')"), 'a click on the mistake leads to its field');
	await write(cell('speed'), '95');
	await click('[data-tab=season]');
	await shot('7-season');
	await click('[data-tab=basics]');
	const count = () => run("document.querySelectorAll('.side [aria-current] small')[0].textContent");
	await click('.men .remove');
	check((await count()) === '21 players', 'a player is removed with one click');
	await click('#undo');
	check((await count()) === '22 players', 'and comes back with Undo');
	await click('#redo');
	await click('#undo');
	// a goalie out of a center
	await run(`(() => { const el = ${cell('position')}; el.value = 'G'; el.dispatchEvent(new Event('change', { bubbles: true })); })()`);
	check((await text('main')).includes('Goalies (3 of 2-3)'), 'a center becomes a goalie');
	await click('#undo');
	await click('#paste');
	await write("document.querySelector('dialog textarea')", 'No\n');
	await run("document.querySelector('dialog textarea').value = 'number\\tfirst\\tlast\\tposition\\toverall\\tgames\\n98\\tPasted\\tPlayer\\tLW\\t85\\t12'");
	await press('Add them', 'dialog');
	await until(() => page.peek("document.querySelector('dialog h2')?.textContent === '1 player added'"), 5, 'the pasted player');
	await press('OK', 'dialog');
	check((await count()) === '23 players', 'a row of a spreadsheet becomes a player');

	// lines: the game's choice, a click and a man, dragging, and back to the game's
	await click('[data-page=lines]');
	const at = (place) => run(`document.querySelector('[data-place="${place}"] b').textContent.replace(/^\\d+ /, '')`);
	const marked = (group) => text(`[data-group=${group}] .head small`);
	check((await marked('kill')) === 'The game\'s choice' && (await marked('forwards')) === 'Set by you or the pack', 'lines of the pack and of the game are told apart');
	const [left, right] = [await at('line1:0'), await at('line2:0')];
	await shot('7-lines');
	await click('[data-place="line1:0"]');
	await shot('7-lines-choose');
	await click(`document.querySelector('.picker') && [...document.querySelectorAll('.picker li button')].find((b) => b.textContent.includes(${JSON.stringify(right)}))`);
	check((await at('line1:0')) === right && (await at('line2:0')) === left, 'two men change places', `${left} and ${right}`);
	check(await run("document.activeElement.dataset.place === 'line1:0'"), 'the keyboard stays at the place');
	const killer = await at('kill1:0');
	await run(`(() => {
		const data = new DataTransfer();
		const fire = (el, type) => el.dispatchEvent(new DragEvent(type, { dataTransfer: data, bubbles: true, cancelable: true }));
		const [from, to] = ['kill2:0', 'kill1:0'].map((p) => document.querySelector('[data-place="' + p + '"]'));
		fire(from, 'dragstart'); fire(to, 'dragover'); fire(to, 'drop');
	})()`);
	check((await at('kill2:0')) === killer && (await marked('kill')) === 'Set by you or the pack', 'a man is dragged to another unit');
	await press('Let the game choose', '[data-group=kill]');
	check((await at('kill1:0')) === killer && (await marked('kill')) === 'The game\'s choice', 'and the game chooses again');

	// jerseys: a color with those of the same cloth, a pattern, the colors of the logo, an assistant's answer
	await click('[data-page=jerseys]');
	await sleep(300);
	await shot('8-jerseys');
	const drawn = (side) => run(`(() => { const c = document.querySelector('[data-side=${side}] canvas'); return [...c.getContext('2d').getImageData(330, 250, 1, 1).data].slice(0, 3).join(); })()`);
	const before = await drawn('away');
	await write(cell('away.body'), '7a1f2b');
	check(await run(cell('away.sleeves', 0, '.value')) === '7a1f2b' && await run(cell('away.pants', 0, '.value')) !== '7a1f2b', 'the sleeves go with the jersey, the pants do not');
	check((await drawn('away')) !== before, 'the drawing follows', `${before} -> ${await drawn('away')}`);
	await run(`(() => { const el = ${cell('pattern')}; el.value = 'double'; el.dispatchEvent(new Event('change', { bubbles: true })); })()`);
	await write(cell('home.stripe'), 'mud');
	check(await run(cell('home.stripe', 0, ".getAttribute('aria-invalid')")) === 'true', 'what is no color is marked');
	await click('#undo');
	await click('#from-logo');
	await idle();
	await sleep(300);
	check(await run(cell('away.body', 0, '.value')) !== '7a1f2b', 'the colors of the logo', await run(cell('away.body', 0, '.value')));
	await shot('8-jerseys-logo');
	await click('#undo');
	await click('#ask-colors');
	await run("document.querySelector('dialog textarea').value = 'Here you are:\\n\"ANC\": {\"stripe\": \"SPLIT\", \"road\": {\"helmet\": \"white\", \"socks\": \"nothing\"}}'");
	await press('Use these colors', 'dialog');
	check((await text('dialog .wrong')).includes('nothing is no color'), 'a wrong color of an assistant changes nothing', await text('dialog .wrong'));
	await run("document.querySelector('dialog textarea').value = document.querySelector('dialog textarea').value.replace('nothing', 'f8fafc')");
	await press('Use these colors', 'dialog');
	await until(() => page.peek("document.getElementById('said').textContent.includes('ANC')"), 5, 'the colors of the assistant');

	// logos: a white background taken off, its switches, many at once, and the small ones
	await click('[data-page=logos]');
	await sleep(200);
	await choose('[data-slot=main]', join(out, 'pictures/OWL.png'));
	await until(() => page.peek("document.getElementById('said').textContent.includes('background was taken off')"), 8, 'the new logo');
	const alpha = (what, place = 'c.width / 2, c.height / 2') => run(`(async () => { const img = document.querySelector('${what}'); await img.decode(); const c = new OffscreenCanvas(img.naturalWidth, img.naturalHeight); const g = c.getContext('2d'); g.drawImage(img, 0, 0); return g.getImageData(${place}, 1, 1).data[3]; })()`);
	check((await alpha('[data-which=main] img')) === 255 && (await alpha('[data-which=main] img', '0, 0')) === 0, 'the white box is gone, and the white inside stays');
	await click('[data-which=main] [data-set=holes]');
	await idle();
	await sleep(100);
	check((await alpha('[data-which=main] img')) === 0, 'and goes too when it is told to');
	await shot('8-logos');
	await choose('#many', ...['FOX-dark.png', 'Nobody.png'].map((n) => join(out, 'pictures', n)));
	await until(() => page.peek("document.querySelector('dialog p')?.textContent.includes('Nobody.png: no team')"), 8, 'the file of no team');
	await press('OK', 'dialog');
	check((await text('.side')).includes('2 pictures'), 'one file found its team by its name, the other is told');
	await choose('[data-small=crest]', join(out, 'pictures/tiny.png'));
	await until(() => page.peek("document.querySelector('[data-place=crest] small').textContent.includes('own')"), 5, 'the retouched one');
	await run("document.querySelector('.small-ones').scrollIntoView({ block: 'center' })");
	await shot('8-logos-small');

	// the page is closed in the middle of it all
	await sleep(900);
	await go();
	await shown('Harbor League, last changed');
	await shot('8-go-on');
	await click('#go-on');
	await idle();
	await click('[data-page=players]');
	check(await run(cell('last', 0, '.value')) === 'Mäkelä' && (await count()) === '23 players', 'after a reload everything is there', `(was ${was})`);
	await click('[data-page=pack]');
	await shot('9-pack');
	check((await text('#version')) === 'version 2', 'it is going to be version 2');
	await click('[data-page=finish]');
	await shot('10-finish');
	await click('#save');
	const second = await download('harbor_league-2.zip');
	const changed = (await open(rules, second.files)).pack;
	const first = changed.teams[0].men.find((m) => m.id === changed.teams[0].lines.line1[0]).last;
	check(first === right || first === 'Mäkelä', 'and its lines', first);
	const look = changed.teams[0].looks;
	check(look.pattern === 'double' && look.jerseys[1].body === '7a1f2b' && look.jerseys[1].helmet === '7a1f2b' && changed.teams[1].looks.pattern === 'split', 'and its jerseys', JSON.stringify(look.jerseys[1]));
	check(second.info.version === 2 && changed.teams[0].men.some((m) => m.last === 'Mäkelä') && changed.teams[0].men.some((m) => m.last === 'Player' && m.position === 'L' && m.stats.games === 12), 'version 2 has the changes');
	const logos = [...changed.files.keys()].sort().join();
	check(logos === 'logos/ANC.svg,logos/BRK.svg,logos/FOX-dark.png,logos/FOX.svg,logos/OWL.png,logos/PIK.svg,logos/STM.svg' && changed.small.teams.OWL.crest, 'and its logos, without what they were made from', logos);
	await click('#save-work');
	const work = (await open(rules, (await download('harbor_league-work.zip')).files)).pack;
	check(work.work.logos.OWL.holes === true && work.files.has(work.work.logos.OWL.source), 'the work file has that');
	await shown('is in your downloads');
	await click('#save');
	await sleep(500);
	check((await text('#version')) === 'version 2', 'saving again without a change is no new version');

	// finished databases with faces and a mask; the old pack is saved, so no question
	await home();
	await choose('#zip', join(out, 'bad.zip'));
	await until(() => page.peek("document.querySelector('dialog p')?.textContent.includes('not a zip file')"), 5, 'the refusal');
	check(true, 'a file that is no zip is refused in words');
	await press('OK', 'dialog');
	await choose('#zip', townsZip);
	await shown('Teams (2)');
	await click('[data-page=people]');
	const state = (name) => run(`document.querySelector('[data-man="${name}"]').className`);
	check((await state(skater)) === 'person with' && (await state(goalie)) === 'person with', 'a face and a mask are shown');
	await shot('11-people');
	const act = (name, word) => click(`document.querySelector('[data-man="${name}"]') && [...document.querySelectorAll('[data-man="${name}"] button')].find((b) => b.textContent === '${word}')`);
	await act(skater, 'Goal card only');
	check((await state(skater)) === 'person card', 'a face is kept for the goal card only');
	await act(skater, 'Remove');
	await act(goalie, 'Remove');
	check((await state(skater)) === 'person removed' && (await state(goalie)) === 'person without', 'a bad face and a bad mask go away with one click');
	await click('#undo');
	check((await state(goalie)) === 'person with', 'the mask comes back with Undo');
	await click('#redo');

	// a mask from a photo: a box around it, the points, the colors
	const mouse = (type, [x, y], more = {}) => send('Input.dispatchMouseEvent', { type, x, y, button: 'left', buttons: type === 'mouseReleased' ? 0 : 1, clickCount: 1, ...more });
	const drag = async (from, to) => { await mouse('mousePressed', from); for (const k of [0.3, 0.7, 1]) await mouse('mouseMoved', from.map((v, i) => v + (to[i] - v) * k)); await mouse('mouseReleased', to); await sleep(60); };
	const tap = async (p) => { await mouse('mousePressed', p); await mouse('mouseReleased', p); await sleep(40); };
	// a place of the photo on the screen; `photo` is its size
	const onBoard = async (photo, [x, y]) => { const b = await run("(() => { const c = document.querySelector('.board canvas'); c.scrollIntoView({ block: 'center' }); const b = c.getBoundingClientRect(); return [b.left, b.top, b.width]; })()"); const size = Math.max(...photo); return [b[0] + (((size - photo[0]) / 2 + x) / size) * b[2], b[1] + (((size - photo[1]) / 2 + y) / size) * b[2]]; };
	const pin = (name) => run(`(() => { const b = document.querySelector('[data-point="${name}"]').getBoundingClientRect(); return [b.left + b.width / 2, b.top + b.height / 2]; })()`);
	const pixel = (sel, x, y) => run(`[...document.querySelector('${sel}').getContext('2d').getImageData(${x}, ${y}, 1, 1).data]`);
	await (async () => {
	await click(`[data-make="${goalie}"]`);
	await choose('#mask-photo', join(out, 'pictures/mask.png'));
	await until(() => page.peek("document.querySelector('.board').dataset.mode === 'box'"), 5, 'the box');
	check(await run("document.getElementById('use-mask').disabled"), 'a photo without points makes no mask yet');
	await shot('13-mask-1-box');
	const { points: where, img: photo } = maskShot;
	const wide = where.brow[0] - where.west[0];
	await drag(await onBoard([photo.width, photo.height], [where.west[0], where.top[1]]), await onBoard([photo.width, photo.height], [where.west[0] + 2 * wide, where.low[1] + 0.3 * (where.low[1] - where.top[1])]));
	await until(() => page.peek("!document.getElementById('use-mask').disabled"), 5, 'the mask');
	await sleep(150);
	await shot('13-mask-2-points');
	const red = await pixel('.looks .front', 70, 60);
	const blue = await pixel('.looks .front', 190, 60);
	check(red[0] > 90 && red[2] < 60 && blue[2] > 90 && blue[0] < 60, 'the box is enough for a first mask, with its colors guessed', `${red} ${blue}`);
	const before = await pin('brow');
	await drag(before, [before[0] + 30, before[1] + 20]);
	const after = await pin('brow');
	check(Math.abs(after[0] - before[0] - 30) < 2 && Math.abs(after[1] - before[1] - 20) < 2, 'a point is dragged', `${before} ${after}`);
	await run("document.querySelector('[data-point=brow]').focus()");
	for (let i = 0; i < 3; i++) await page.key('ArrowLeft', 37, { hold: 10 });
	check((await pin('brow'))[0] < after[0] - 2, 'and moved with the arrow keys');
	const colors = () => run("document.querySelectorAll('.paint[data-paint]').length");
	const had = await colors();
	const [cx, cy] = await pin('west');
	await press('Add a color', '.studio');
	await tap([cx + 20, cy]);
	check(await run("document.querySelector('.board').dataset.mode") === 'points' && await colors() >= had, 'a color is picked from the photo');
	await click('[data-tool=skip]');
	const b = await run("(() => { const b = document.querySelector('.board').getBoundingClientRect(); return [b.left, b.top, b.width]; })()");
	for (const [x, y] of [[0.3, 0.1], [0.7, 0.1], [0.7, 0.3], [0.3, 0.3]]) await tap([b[0] + b[2] * x, b[1] + b[2] * y]);
	await press('Done', '.studio');
	await sleep(100);
	await shot('13-mask-3-areas');
	check((await text('.studio')).includes('Clear the areas'), 'a part is left out');
	await click('[data-hide=left]');
	await until(() => page.peek("document.querySelector('[data-point=left]').hidden"), 5, 'the point to go');
	check(true, 'a point that the photo hides is taken away');
	await click('#use-mask');
	await idle();
	check((await state(goalie)) === 'person with' && await run("!document.querySelector('.studio')"), 'the goalie has the mask');
	await shot('13-mask-4-people');
	await click(`[data-make="${goalie}"]`);
	await until(() => page.peek("document.querySelector('.board')?.dataset.mode === 'points' && !document.getElementById('use-mask').disabled"), 5, 'the mask again');
	check(await run("document.querySelector('[data-point=left]').hidden && document.querySelector('.studio').textContent.includes('Clear the areas')"), 'opened again, everything is as it was left');
	await click('[data-kind=helmet]');
	await click('#use-mask');
	await idle();
	check((await text(`[data-man="${goalie}"]`)).includes('helmet with a cage'), 'or a helmet with a cage');
	await click('#undo');
	check((await text(`[data-man="${goalie}"]`)).includes('Mask of his own'), 'and back with Undo');
	await click('[data-page=finish]');
	check((await text('#only-here')).startsWith('The photo that you started from is only in this browser'), 'the page says that the photo is in no file yet', await text('#only-here'));
	await shot('14-only-here');
	await click('#save-work');
	const kept = await download('two_towns-work.zip');
	check([...kept.files.keys()].filter((n) => /work\/masks-\d\.png$/.test(n)).length === 1, 'the photo is in the file of the work');
	check(!(await run("!!document.getElementById('only-here')")), 'and no longer only in this browser');
	await click('[data-page=people]');
	})();
	await act(goalie, 'Remove');

	// faces from photos: one in its window, then several at once
	await (async () => {
		const finder = existsSync(join(root, 'maker/finder/face_landmarker.task'));
		const [one, two, three] = players;
		await click(`[data-make="${one}"]`);
		await choose('#face-photo', join(out, `pictures/${one}.png`));
		await until(() => page.peek("document.querySelector('.board')?.offsetWidth > 0 && /^(Draw|Drag)/.test(document.querySelector('.hint').textContent)"), 25, 'the photo');
		await sleep(200);
		if (finder) {
			check(await run("document.querySelector('.board').dataset.mode") === 'points', 'the finder sees the face');
		} else {
			console.log('SKIP the face finder is not here: tools/get-face-finder.sh');
			const size = [face.img.width, face.img.height];
			await drag(await onBoard(size, [face.left[0] - 42, face.left[1] - 22]), await onBoard(size, [face.right[0] + 42, face.left[1] + 136]));
		}
		await until(() => page.peek("!document.getElementById('use-face').disabled"), 5, 'the face');
		await sleep(200);
		await shot('14-face-1-found');
		const skin = await pixel('.looks .front', 130, 175);
		check(skin[0] > 170 && skin[0] > skin[2] + 20, 'the face is painted', skin.join());
		const chin = await pin('chin');
		await drag(chin, [chin[0], chin[1] + 15]);
		check(Math.abs((await pin('chin'))[1] - chin[1] - 15) < 2, 'a point of it is dragged');
		await click('[data-choice="Beard:full"]');
		await sleep(150);
		check((await pixel('.looks .front', 130, 205))[0] < skin[0] - 50, 'he gets a beard', (await pixel('.looks .front', 130, 205)).join());
		await shot('14-face-2-beard');
		await click('#use-face');
		await idle();
		check((await state(one)) === 'person with', 'he has the face');
		await click(`[data-make="${one}"]`);
		await until(() => page.peek("!document.getElementById('use-face').disabled && document.querySelector('[data-choice=\"Beard:full\"]').getAttribute('aria-pressed') === 'true'"), 5, 'his face again');
		await click('#card-only');
		await click('#use-face');
		await idle();
		check((await state(one)) === 'person card', 'opened again, and for the goal card only');
		if (!finder) return;
		// with an assistant: the question, its lines of hair and beard, then the photos
		await click('#find-photos');
		await shot('14-face-4-ask');
		await write("document.getElementById('hair-answer')", 'nothing of use');
		await press('Choose the photos', 'dialog');
		check((await text('dialog .wrong')).startsWith('There is no line like'), 'an answer without such lines is told at once');
		await write("document.getElementById('hair-answer')", `Here they are:\n${three},black,long,full`);
		await press('Choose the photos', 'dialog');
		await until(() => page.peek("!document.querySelector('dialog')"), 5, 'the window to close');
		await sleep(50);
		await choose('#face-files', ...[two, three, 'Nobody Atall'].map((n) => join(out, `pictures/${n}.png`)));
		await until(() => page.peek("/faces? made/.test(document.querySelector('dialog')?.textContent)"), 30, 'the faces');
		check((await text('dialog')).includes('2 faces made, 1 not') && (await text('dialog')).includes('Nobody Atall'), 'several at once find their players, and the rest is told');
		await press('OK', 'dialog');
		check(await run("document.querySelectorAll('.person').length") === 2, 'those just made are shown');
		await shot('14-face-3-many');
		await click(`[data-make="${three}"]`);
		await until(() => page.peek("!document.getElementById('use-face').disabled && document.querySelector('[data-choice=\"Beard:full\"]').getAttribute('aria-pressed') === 'true'"), 10, 'his beard');
		check(true, 'the lines of the assistant gave him hair and beard at once');
		await press('Cancel', '.studio');
		await click('#hair-ai');
		await shot('14-face-5-hair');
		await write("document.getElementById('hair-answer')", `player,hair,length,beard\n${two},blond,long,moustache`);
		await press('Use the answer', 'dialog').catch(() => click("document.querySelector('dialog button.main')"));
		await idle();
		await sleep(200);
		await click(`[data-make="${two}"]`);
		await until(() => page.peek("!document.getElementById('use-face').disabled && document.querySelector('[data-choice=\"Beard:moustache\"]').getAttribute('aria-pressed') === 'true'"), 10, 'his moustache');
		check(true, 'hair and beard come from an answer');
		await press('Cancel', '.studio');
		check(await run("fetch('https://example.com/').then(() => 'reached', () => 'refused')") === 'refused', 'the page reaches no other address');
		await click('#undo');
		await click('#undo');
	})();
	await click('[data-show=all]');
	await act(players[0], 'Remove');

	await click('[data-page=finish]');
	await click('#save');
	const bare = await download(`two_towns-${JSON.parse(new TextDecoder().decode(towns.get('pack.json'))).version + 1}.zip`);
	const names = [...bare.files.keys()];
	check(bare.info.format === 1 && !names.some((n) => /(faces|masks)\/.*png/.test(n)) && names.some((n) => n.endsWith('masks/masks.json')), 'the saved pack has neither picture, and its teams are as they were');

	// only looks, for teams that are there: from the game's file of names, then for those of the open pack
	await home();
	const sets = [{ set: 'nhl9495', name: 'NHL 94-95 Original', teams: [{ code: 'BOS', name: 'Boston Testers', short: 'Boston', men: [['Ann', 'Able', 7, 'C'], ['Bo', 'Baker', 1, 'G']] }] }, { set: 'other_set', name: 'Other', teams: [{ code: 'OWL', name: 'Owls', short: 'Owls', men: [['Cy', 'Cole', 9, 'D']] }] }];
	writeFileSync(join(out, 'nhl95-teams.json'), JSON.stringify({ nhl95_names: 1, sets }));
	await shot('15-looks-1-start');
	await choose('#looks-file', join(out, 'nhl95-teams.json'));
	await until(() => page.peek("!!document.querySelector('dialog [type=radio]')"), 5, 'the sets');
	await shot('15-looks-2-sets');
	await press('Go on', 'dialog');
	await until(() => page.peek("/only in this browser/.test(document.querySelector('dialog')?.textContent)"), 5, 'the question about the photos');
	check(true, 'photos that are in no file are not left without a question');
	await press('Leave it', 'dialog');
	await until(() => page.peek("!!document.querySelector('dialog [name=name]')"), 5, 'its name');
	check(await run("document.querySelector('dialog [name=name]').value") === 'NHL 94-95 looks', 'looks for NHL 94-95 have a name');
	await press('Make it', 'dialog');
	await until(() => page.peek("document.querySelectorAll('#pages button').length === 4"), 5, 'the pages of looks');
	await choose('#many', join(out, 'pictures/BOS.png'));
	await idle();
	await shot('15-looks-3-logos');
	await click('[data-page=people]');
	await shot('15-looks-4-people');
	await click('[data-page=pack]');
	check(!(await run("document.body.textContent.includes('undefined') || document.body.textContent.includes('NaN')")), 'its pages know that it has no players of its own');
	await click('[data-page=finish]');
	await shot('15-looks-5-finish');
	await click('#save');
	const looks = await download('nhl_94_95_looks-1.zip');
	check(looks.info.needs[0] === 'looks' && looks.info.for === 'nhl9495' && looks.info.contents.logos.join() === '1,1' && [...looks.files.keys()].map((n) => n.split('/').slice(1).join('/')).sort().join() === 'logos/BOS.png,names.json,pack.json', 'they are saved without players', [...looks.files.keys()].join());
	await home();
	await choose('#zip', join(out, 'downloads/nhl_94_95_looks-1.zip'));
	await until(() => page.peek("document.querySelectorAll('#pages button').length === 4"), 5, 'the looks again');
	await home();
	await click('#example');
	await until(() => page.peek("document.querySelectorAll('#pages button').length > 4"), 10, 'the example in place of the looks');
	await idle();
	await click('[data-page=pack]');
	await click('#looks-of');
	await until(() => page.peek("!!document.querySelector('dialog [name=name]')"), 5, 'the name');
	await press('Make it', 'dialog');
	await until(() => page.peek("document.querySelectorAll('#pages button').length === 4"), 5, 'the pages of looks');
	check((await text('#name')) === 'Harbor League looks', 'looks for the teams of a pack that is open');
	await home();
	await click('#example');
	await press('Leave it', 'dialog');
	await idle();
	await until(() => page.peek("!!document.querySelector('[data-page=teams]')"), 5, 'the example');

	// the guide, in its own tab: the link to a part of it works, and nothing is wider than a telephone
	const guide = await browser.visitor({ width: 1200, height: 900 });
	await guide.go(server.url + 'guide.html#faces');
	await until(() => guide.peek("document.querySelectorAll('main h2').length > 8"), 6, 'the guide');
	check(await guide.peek("Math.abs(document.getElementById('faces').getBoundingClientRect().top - 72) < 60"), 'the guide opens at the part that was asked for');
	check(await guide.peek("[...document.querySelectorAll('#parts a, main a[href^=\"#\"]')].every((a) => document.getElementById(a.hash.slice(1)))"), 'every link in the guide leads to a part of it');
	await guide.shot('15-guide');
	await guide.send('Emulation.setDeviceMetricsOverride', { width: 390, height: 800, deviceScaleFactor: 1, mobile: true });
	check(await guide.peek('document.documentElement.scrollWidth <= 390'), 'the guide fits a telephone');
	await guide.shot('15-guide-narrow');
	check(wrong(guide.lines).length === 0, 'the guide has no errors', wrong(guide.lines).join('\n'));
	check(await page.peek("document.getElementById('guide').getAttribute('href') === 'guide.html'"), 'the guide is a link on every page');

	// a real season from files of statistics, its numbers, and the statistics again for a pack that is open
	await home();
	await choose('#season-files', join(out, 'pictures/tiny.png'));
	await until(() => page.peek("document.querySelector('dialog')?.textContent.includes('no files of statistics')"), 5, 'what is wrong');
	await press('OK', 'dialog');
	await choose('#season-files', join(out, 'statistics.zip'));
	await until(() => page.peek("document.querySelector('dialog')?.textContent.includes('is made')"), 5, 'the season');
	await shot('16-season-1-made');
	await press('OK', 'dialog');
	check((await text('#name')) === 'NHL 1986-87' && (await text('[data-left=numbers] b')) === 'All 69 players have no jersey number', 'a season is made from the statistics, and says what is left', await text('#left'));
	await shot('16-season-1-left');
	await click('[data-left=logos]');
	check(await run("document.body.dataset.page") === 'logos', 'a click leads to what is missing');
	await click('[data-page=pack]');
	await click('[data-left=numbers]');
	check((await text('#numbers h2')).startsWith('69 players'), 'and to the numbers', await text('#numbers h2'));
	await shot('16-season-2-numbers');
	await click('#numbers-save');
	const list = join(out, 'downloads/numbers.csv');
	await until(() => existsSync(list), 5, 'the list');
	const [head, one, two] = readFileSync(list, 'utf8').split('\n');
	writeFileSync(join(out, 'filled.csv'), `${head}\n${one.slice(0, -1)}17,a card\n${two.slice(0, -1)}18,a card\n`);
	await choose('#numbers-file', join(out, 'filled.csv'));
	await until(() => page.peek("document.querySelector('dialog')?.textContent.includes('2 numbers put in')"), 5, 'the numbers');
	await press('OK', 'dialog');
	await click('#numbers-ask');
	await shot('16-season-3-ask');
	await press('Cancel', 'dialog');
	await click('#numbers-invent');
	check(!(await run("!!document.getElementById('numbers')")), 'everybody has a number');
	await click('[data-tab=ratings]');
	await shot('16-season-4-ratings');
	await click('[data-page=teams]');
	await shot('16-season-5-teams');
	await click('[data-page=jerseys]');
	await shot('16-season-6-jerseys');
	await click('[data-page=players]');
	await click('#rate');
	await press('Make them', 'dialog');
	await sleep(100);
	await choose('#statistics', join(out, 'statistics.zip'));
	await until(() => page.peek("document.querySelector('dialog')?.textContent.includes('69 of 69 players')"), 5, 'the men who are found');
	await shot('16-season-7-freshen');
	await press('Put them in', 'dialog');
	await sleep(200);
	await click('[data-page=finish]');
	await click('#save');
	const season = await download('nhl_1986_87-1.zip');
	check(season.info.format === 2 && season.info.license.includes('Hockey Databank'), 'it is saved, and says where the statistics are from');
	await home();
	await example();

	// a field that is left by a click on a button: the button gets the click, whether the page is drawn anew or not
	const middle = (what) => run(`(() => { const el = ${what}; el.scrollIntoView({ block: 'center' }); const b = el.getBoundingClientRect(); return [b.left + b.width / 2, b.top + b.height / 2]; })()`);
	const type = async (what, value) => { await run(`(() => { const el = ${what}; el.focus(); el.select(); })()`); await send('Input.insertText', { text: value }); };
	const where = () => run('document.body.dataset.page');
	await click('[data-page=teams]');
	await type(cell('name'), 'Northport Hooters');
	await tap(await middle(named('Its jerseys')));
	check((await where()) === 'jerseys' && (await text('.side')).includes('Northport Hooters'), 'a click right after a new name counts', await where());
	await click('[data-page=players]');
	await type(cell('number'), '77');
	await tap(await middle("document.querySelector('#pages [data-page=lines]')"));
	check((await where()) === 'lines', 'and one on the next page after a new number', await where());
	await click('[data-page=players]');
	check(await run(cell('number', 0, '.value')) === '77', 'the number is there');
	const overallWas = await run(cell('overall', 0, '.value'));
	await write(cell('overall'), '');
	check(await run(cell('overall', 0, '.value')) === overallWas, 'an emptied overall is shown again');

	// the keyboard stays where it is when the page is drawn anew
	const enter = async (what) => { await run(`${what}.focus()`); await page.key('Enter', 13, { text: '\r', hold: 10 }); await sleep(60); };
	await enter("document.querySelectorAll('.side [data-team]')[2]");
	check(await run("document.activeElement === document.querySelectorAll('.side [data-team]')[2] && document.activeElement.getAttribute('aria-current') === 'true'"), 'the keyboard stays at the team that it chose');
	await enter("document.querySelector('.men .remove')");
	check(await run("document.activeElement === document.querySelector('.men .remove')"), 'and goes on to the next player when one is removed');

	// a code that another team has is not taken, and says why
	await click('[data-page=teams]');
	await click('[data-team=OWL]');
	await write(cell('code'), 'anc');
	check(await run(cell('code', 0, '.value')) === 'OWL' && (await text('.labelled .wrong')).startsWith('ANC is the code of') && !(await run("document.querySelector('.side .bad')")), 'a code that is taken is refused', await text('.labelled .wrong'));
	await shot('17-code-taken');

	// an SVG as Illustrator writes it, and a broken one: neither takes the others with it
	const svg = (inside) => `<svg xmlns="http://www.w3.org/2000/svg" width="300" height="300">${inside}</svg>`;
	writeFileSync(join(out, 'pictures/BRK.svg'), svg('<foreignObject width="1" height="1"/><circle cx="150" cy="150" r="120" fill="#c00"/>'));
	writeFileSync(join(out, 'pictures/PIK.svg'), 'no picture');
	await click('[data-page=logos]');
	await choose('#many', ...['BRK.svg', 'PIK.svg', 'OWL.png'].map((n) => join(out, 'pictures', n)));
	await until(() => page.peek("document.querySelector('dialog h2')?.textContent"), 10, 'the logos');
	check((await text('dialog')).includes('2 logos added, 1 not') && (await text('dialog')).includes('PIK.svg'), 'a bad file does not take the others with it', await text('dialog'));
	await press('OK', 'dialog');

	// changes that were there before a reload are not left without a question either
	await sleep(900);
	await go();
	await click('#go-on');
	await idle();
	await sleep(900);
	await home();
	await click('#new');
	await until(() => page.peek("!!document.querySelector('dialog')"), 5, 'the question');
	check((await text('dialog h2')).startsWith('Leave Harbor League'), 'changes from before a reload are not left without a question', await text('dialog h2'));
	await press('Cancel', 'dialog');

	// two tabs: the second one says so, and the draft is never half of each
	await click('#go-on');
	await idle();
	const tab = await browser.open({ url: server.url, context: page.context });
	await until(() => tab.peek('document.documentElement.dataset.ready'), 6, 'the second tab');
	await tab.run("document.getElementById('new').click()");
	await until(() => tab.peek("document.querySelector('dialog h2')?.textContent.startsWith('Leave Harbor League')"), 5, 'the question in the second tab');
	await tab.run("document.querySelector('dialog .main').click()");
	await until(() => tab.peek("!!document.querySelector('dialog [name=name]')"), 5, 'the name');
	await tab.run("document.querySelector('dialog [name=name]').value = 'Second League'; document.querySelector('dialog .main').click()");
	await until(() => tab.peek("document.querySelector('dialog h2')?.textContent.includes('another tab')"), 5, 'the warning');
	check(true, 'a second tab is told of the first');
	await sleep(900);
	check(wrong(tab.lines).length === 0, 'the second tab has no errors', wrong(tab.lines).join('\n'));
	await tab.close();
	await click('[data-page=pack]');
	await write(cell('author'), 'First tab');
	await sleep(900);
	await go();
	await click('#go-on');
	await idle();
	await click('[data-page=logos]');
	check((await text('#name')) === 'Harbor League' && await run("!!document.querySelector('[data-which=main] img')") && !(await run("!!document.querySelector('dialog')")), 'the draft of the first tab has its own pictures');

	// a browser that keeps nothing
	await run("IDBFactory.prototype.open = () => { throw new Error('nothing is kept here'); }; 0");
	await click('[data-page=pack]');
	await write(cell('author'), 'Nobody');
	await until(() => page.peek("document.getElementById('said').textContent.includes('keeps no unfinished packs')"), 5, 'the warning');
	await click('#home');
	await until(() => page.peek("!!document.querySelector('dialog')"), 5, 'the question');
	check((await text('dialog h2')).includes('without saving'), 'where nothing is kept, the pack is not left without a question', await text('dialog h2'));
	await press('Cancel', 'dialog');
	check((await text('#name')) === 'Harbor League' && await run("!document.getElementById('bar').hidden"), 'and stays open');
	await click('#home');
	await press('Leave it', 'dialog');
	await until(() => page.peek("!!document.getElementById('example')"), 5, 'the start page');
	check(!(await run("!!document.getElementById('go-on')")), 'what was not kept is not offered');
	await go();
	await example();

	// a narrow window
	await send('Emulation.setDeviceMetricsOverride', { width: 390, height: 800, deviceScaleFactor: 2, mobile: true });
	for (const [i, name] of ['teams', 'players', 'lines', 'jerseys', 'logos', 'people', 'finish'].entries()) {
		await click(`[data-page=${name}]`);
		check(await run('document.documentElement.scrollWidth <= innerWidth'), `${name} fits a phone`, await run('document.documentElement.scrollWidth'));
		await shot(`12-phone-${i + 1}-${name}`);
	}
	await click('[data-page=lines]');
	await click('[data-place="pair1:0"]');
	check(await run("document.querySelector('[data-place=\"pair1:0\"]').getBoundingClientRect().bottom <= document.querySelector('.picker').getBoundingClientRect().top"), 'the chosen place stays in sight on a phone');
	await shot('12-phone-6-choose');
	await send('Emulation.clearDeviceMetricsOverride');

	if (process.env.PACK) {
		const own = join(out, 'own.zip');
		writeFileSync(own, await zip(folder(resolve(process.env.PACK))));
		await home();
		await choose('#zip', own);
		await sleep(500);
		await idle();
		const time = async (what) => { const t = Date.now(); await click(what); return Date.now() - t; };
		console.log('teams', await text('#name'), await time('[data-page=teams]'), 'ms');
		await shot('20-own-teams');
		console.log('players', await time('[data-page=players]'), 'ms');
		await shot('21-own-players');
		console.log('people', await time('[data-page=people]'), 'ms');
		await sleep(500);
		await shot('22-own-people');
		console.log('one removed', await time('.person .danger'), 'ms');
		console.log('a name written', await run(`(() => { document.querySelector('[data-page=players]').click(); const el = ${cell('last')}; el.value = 'Abc'; const t = performance.now(); el.dispatchEvent(new Event('change')); return performance.now() - t; })()`), 'ms');
		await click('[data-page=finish]');
		await shot('23-own-finish');
		const t = Date.now();
		await click('#save');
		await sleep(100);
		await until(() => page.peek("document.getElementById('busy').hidden"), 60, 'the saved pack');
		console.log('saved', Date.now() - t, 'ms', await text('.saved'), await text('.card .wrong'));
		const file = (await text('.saved b')).split(' ')[0];
		if (file) console.log('it holds', JSON.stringify((await open(rules, (await download(file)).files)).pack.teams.length), 'teams:', join(out, 'downloads', file));
		rmSync(own);
	}
	check(wrong(lines).length === 0, 'no errors in the console', wrong(lines).join('\n'));
} catch (e) {
	check(false, 'the test ran to its end', [e.stack, ...browser.pages].map((p) => p.lines?.join('\n') ?? p).join('\n'));
} finally {
	await browser.stop();
	server.stop();
}
finish('PACK MAKER');
