// The last look, and the finished zip.

import { LIMITS, nextVersion, save, settle } from '../core/pack.js';
import { zip } from '../core/zip.js';
import { signs } from '../core/work.js';
import { app, busy, draw, go, goTo, onlyHere, save as keep, say, settled } from './app.js';
import { button, h, many, size } from './dom.js';
import { holds } from './details.js';
import { hand, openGame } from './handover.js';

const hasPeople = (pack) => ['faces', 'masks'].some((kind) => Object.keys(pack[kind] ?? {}).length > 0);

const download = (name, bytes) => {
	const url = URL.createObjectURL(new Blob([bytes], { type: 'application/zip' }));
	const link = h('a', { href: url, download: name });
	document.body.append(link);
	link.click();
	link.remove();
	setTimeout(() => URL.revokeObjectURL(url), 60000);
};

// Faces and masks as WebP, a tenth of the size: for a pack that is too large otherwise, as one opened from a folder of PNG
// files. Their lists may go on saying .png. A browser that cannot write WebP gives PNG, and then nothing is changed.
const lighter = async (files) => {
	const out = new Map();
	const canvas = document.createElement('canvas');
	for (const [name, bytes] of files) {
		let small = null;
		if (/^(faces|masks)\/.*\.png$/.test(name)) {
			const image = await createImageBitmap(new Blob([bytes], { type: 'image/png' })).catch(() => null);
			if (image) {
				canvas.width = image.width;
				canvas.height = image.height;
				canvas.getContext('2d').drawImage(image, 0, 0);
				small = await new Promise((done) => canvas.toBlob(done, 'image/webp', 0.9));
				image.close();
			}
		}
		if (small?.type === 'image/webp' && small.size < bytes.length) out.set(name.replace(/png$/, 'webp'), new Uint8Array(await small.arrayBuffer()));
		else out.set(name, bytes);
	}
	return out;
};
const tooLarge = (files) => files.size > LIMITS.files || [...files.values()].reduce((n, b) => n + b.length, 0) > LIMITS.bytes;

// The zip as the game gets it: {name, bytes, version}, or null when it is too large
const pack = async () => {
	const { pack: it } = app;
	const people = app.view.people !== false;
	const version = nextVersion(it);
	let files = await save(app.rules, { ...it, info: { ...it.info, version } }, { people });
	if (tooLarge(files)) files = await lighter(files);
	const bytes = await zip(new Map([...files].map(([name, data]) => [`${it.info.id}/${name}`, data])));
	if (tooLarge(files) || bytes.length > LIMITS.bytes) {
		app.saved = { wrong: `The pack is ${size(bytes.length)} with ${files.size} files. The game takes ${size(LIMITS.bytes)} and ${LIMITS.files} files. Remove some faces, or leave all of them out.` };
		go({ page: 'finish' });
		return null;
	}
	return { name: `${it.info.id}-${version}.zip`, bytes, version, people };
};

const saveNow = () => busy('Packing ...', async () => {
	const made = await pack();
	if (!made) return;
	download(made.name, made.bytes);
	app.pack.info.version = made.version;
	settle(app.pack);
	settled();
	app.saved = { name: made.name, size: made.bytes.length, people: made.people, of: app.pack.origin };
	draw();
	keep();
});

// Into the game beside this page. It is no saving: the next try has the same version, and the file is still to be saved
const SAID = { seen: 'The game has it: go on in its tab.', opened: 'The game opens in its own tab and installs the pack there.', waits: 'The browser opened no tab for the game. The pack is installed when the game starts the next time.' };
export const tryIt = () => {
	if (app.problems.some((p) => p.level === 'mistake')) {
		go({ page: 'finish' });
		return say('The game does not take the pack before the mistakes are corrected.');
	}
	const tab = openGame();
	return busy('Handing it to the game ...', async () => {
		const made = await pack();
		if (!made) { if (tab?.location.href === 'about:blank') tab.close(); return; }
		say(SAID[await hand(made.bytes, tab)]);
	});
};

// For the maker alone: everything, with the pictures that logos, faces and masks were made from
const saveWork = () => busy('Packing ...', async () => {
	const { pack } = app;
	const bytes = await zip(await save(app.rules, { ...pack, info: { ...pack.info, version: nextVersion(pack) } }, { work: true }));
	const name = `${pack.info.id || 'pack'}-work.zip`;
	download(name, bytes);
	app.workKept = signs(pack);
	draw();
	keep();
	say(`${name} is in your downloads. Open it here when you want to go on.`);
});

const list = (title, problems, text) => problems.length > 0 && h('section', { class: 'card' }, h('h2', {}, `${title} (${problems.length})`), h('p', {}, text),
	h('ul', { class: 'problems' }, problems.slice(0, 200).map((p) => h('li', {}, button(p.text, () => goTo(p), { class: p.level })))),
	problems.length > 200 && h('p', {}, `... and ${problems.length - 200} more.`));

export default {
	render() {
		const { pack, problems } = app;
		const mistakes = problems.filter((p) => p.level === 'mistake');
		const looks = problems.filter((p) => p.level === 'look');
		const saved = app.saved && (app.saved.wrong || app.saved.of === pack.origin) ? app.saved : null;
		const people = app.view.people !== false;
		const here = onlyHere();
		return [
			h('h1', {}, 'Check and save'),
			h('div', { class: 'two' },
				h('div', {},
					list('Mistakes', mistakes, 'The game does not take the pack with these. Click one to go to it.'),
					list('Have a look', looks, 'These are allowed, but may not be what you meant.'),
					!problems.length && h('section', { class: 'card good' }, h('h2', {}, 'Nothing wrong'), h('p', {}, pack.looks ? 'The pictures are as the game wants them.' : 'Every team has its players and every value is as the game wants it.'))),
				h('div', {},
					h('section', { class: 'card' }, h('h2', {}, `${pack.info.name}, version ${nextVersion(pack)}`), h('p', {}, `${many(pack.teams.length, 'team')}, ${many(pack.teams.reduce((n, t) => n + t.men.length, 0), 'player')}`), holds(),
						hasPeople(pack) && h('label', { class: 'tick' }, h('input', { type: 'checkbox', checked: people, id: 'people', onchange: (e) => { app.view.people = e.target.checked; keep(); } }),
							h('span', {}, 'With faces and masks', h('small', {}, 'They come from other people\'s photos. Leave them out of a pack that you put on the internet for everybody.'))),
						h('div', { class: 'row' }, button('Save for the game', saveNow, { class: 'main', id: 'save', disabled: mistakes.length > 0 })),
						h('p', { class: 'later after' }, 'The file that you install in the game and send to your friends.'),
						mistakes.length > 0 && h('p', {}, `First correct ${mistakes.length === 1 ? 'the mistake' : 'the mistakes'}. Your work is kept in this browser meanwhile.`),
						saved?.wrong && h('p', { class: 'wrong', role: 'alert' }, saved.wrong),
						saved?.name && h('div', { class: 'saved', role: 'status' }, h('p', {}, h('b', {}, `${saved.name} is in your downloads (${size(saved.size)}).`)),
							h('p', {}, 'In the game choose Extras, then Roster packs, and install this file. A friend who meets you in an online room can get it there with one key. You can also send the file.'))),
					h('section', { class: here ? 'card open' : 'card' }, h('h2', {}, 'Go on another time'),
						here > 0 && h('p', { id: 'only-here' }, h('b', {}, `${here === 1 ? 'The photo that you started from is' : `The ${here} photos that you started from are`} only in this browser.`), ` The file for the game is without ${here === 1 ? 'it' : 'them'}.`),
						h('p', {}, 'A file for you alone, with the pictures that logos, faces and masks were made from, so that they can be changed later. It can also be saved with mistakes in it. Open it here like a pack.'),
						button('Save to go on later', saveWork, { id: 'save-work' })))),
		];
	},
};
