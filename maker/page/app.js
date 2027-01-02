// The page: which pack is open, what is shown of it, every change with its undo, and the draft in the browser's storage.
// What a pack is, and every rule of it, is in ../core/, which knows nothing of the page.

import { check } from '../core/check.js';
import { isChanged, knowIds, LIMITS, nextVersion, open, PackError } from '../core/pack.js';
import { Rules } from '../core/rules.js';
import { signs, unsaved } from '../core/work.js';
import { unzip, ZipError } from '../core/zip.js';
import { button, h, many } from './dom.js';
import * as store from './store.js';
import start from './start.js';
import details from './details.js';
import teams from './teams.js';
import players from './players.js';
import lines from './lines.js';
import jerseys from './jerseys.js';
import logos from './logos.js';
import people from './people.js';
import finish, { tryIt } from './finish.js';
import { gameBeside } from './handover.js';

const PAGES = [['pack', 'Pack', details], ['teams', 'Teams', teams], ['players', 'Players', players], ['lines', 'Lines', lines], ['jerseys', 'Jerseys', jerseys], ['logos', 'Logos', logos], ['people', 'Faces and masks', people], ['finish', 'Check and save', finish]];
// What a pack of only looks has of them
const LOOKS = ['pack', 'logos', 'people', 'finish'];
const pagesOf = (pack) => (pack?.looks ? PAGES.filter(([id]) => LOOKS.includes(id)) : PAGES);
const STEPS = 60;       // of undo

const $ = (id) => document.getElementById(id);

export const app = {
	rules: null,
	pack: null,
	notes: [],             // what was left out when the pack was opened
	problems: [],
	view: { page: 'start' },       // page, team (its id), and what the pages add
	kept: true,            // whether the browser keeps the draft
	workKept: [],          // the signs (core/work.js) of the photos that are in a file too
};
const undo = [];
const redo = [];

// ---- the pack ----

export const use = async (pack, { notes = [], page = 'teams', place, workKept = [] } = {}) => {
	app.pack = pack;
	app.workKept = workKept;
	app.fresh = null;
	app.saved = null;
	app.notes = notes;
	app.view = place ?? { page: pagesOf(pack).some(([id]) => id === page) ? page : 'logos', team: pack.teams[0]?.id };
	undo.length = redo.length = 0;
	draw();
	save();
	if (!await store.alone()) tell('The league maker is open in another tab too', 'This browser keeps one unfinished pack: that of the tab where something was changed last. Save the pack there as a file, or close that tab, before you go on here.');
};

// Files of a zip, or of a folder: {name: bytes}
export const openFiles = async (files) => {
	const { pack, notes } = await open(app.rules, files);
	await use(pack, { notes, workKept: signs(pack) });
	say(`${pack.info.name} is open.`);
};

// A pack with changes that were never saved is not thrown away without a question
export const mayReplace = async () => {
	// what is kept now, also by another tab since this page was opened
	if (app.pack) await keepNow();
	else app.draft = await store.peek().catch(() => app.draft);
	const { changed, photos: n, name } = app.draft ?? {};
	if (!changed && !n) return true;
	return (await ask(`Leave ${name || 'your unfinished pack'}?`, [h('p', {}, changed ? 'It has changes that you have not saved as a file. Only one unfinished pack is kept here.'
		: `The pack is saved, but ${n === 1 ? 'the photo that you started from is' : `the ${n} photos that you started from are`} only in this browser. To keep them, go back and choose Save to go on later.`)], 'Leave it')) !== null;
};

// So many photos that faces and masks were made from are in no file yet
export const onlyHere = () => (app.pack ? unsaved(app.pack, app.workKept) : 0);

export const openZip = async (file) => await mayReplace() && busy('Opening the pack ...', async () => {
	// more than the game takes: a pack that is too large can be made smaller here
	await openFiles(await unzip(new Uint8Array(await file.arrayBuffer()), { files: LIMITS.files * 4, bytes: LIMITS.bytes * 6 }));
});

export const goOn = () => busy('Opening your unfinished pack ...', async () => {
	const { pack, place, about } = await store.load();
	knowIds(pack);
	await use(pack, { place, workKept: about?.workKept });
});

export const close = async () => {
	await keepNow();
	if (app.pack && !app.kept) {
		if ((app.draft.changed || app.draft.photos) && (await ask(`Leave ${app.draft.name || 'your unfinished pack'} without saving it?`, [h('p', {}, 'This browser keeps no unfinished packs, so its changes are lost. To keep them, go back and save it as a file.')], 'Leave it')) === null) return;
		app.draft = await store.peek().catch(() => null);
	}
	store.leave();
	app.pack = null;
	app.view = { page: 'start' };
	draw();
};

// ---- changes ----

const snapshot = (what, key) => {
	const { files, origin, ...text } = app.pack;
	return { what, key, text: JSON.stringify(text), files: new Map(files), origin, view: { ...app.view }, when: Date.now() };
};
const putBack = (step) => {
	app.pack = { ...JSON.parse(step.text), files: step.files, origin: step.origin };
};

// what: in words, for the undo button. key: changes of the same field right after one another are one step.
// quiet: only values have changed, so the page stays and its fields read them again.
export const change = (what, work, { key, quiet = false, told } = {}) => {
	app.saved = null;
	const before = snapshot(what, key);
	const last = undo.at(-1);
	const result = work(app.pack);
	if (!(key && last?.key === key && before.when - last.when < 2000)) undo.push(before);
	else last.when = before.when;
	if (undo.length > STEPS) undo.shift();
	redo.length = 0;
	if (quiet) refresh();
	else draw();
	if (told) say(told, ['Undo', stepBack]);
	save();
	return result;
};

const step = (from, to, word) => {
	const it = from.pop();
	if (!it) return;
	to.push({ ...snapshot(it.what), view: { ...app.view } });
	putBack(it);
	app.saved = null;
	if (app.view.page !== it.view.page || app.view.team !== it.view.team) app.view = { ...it.view };
	draw();
	save();
	say(`${word}: ${it.what}`);
};
// After saving: whoever goes back and saves again gets the next version, not the same number for something else
export const settled = () => {
	for (const it of [...undo, ...redo]) if (JSON.parse(it.text).info.id === app.pack.info.id) it.origin = app.pack.origin;
};
const stepBack = () => step(undo, redo, 'Undone');
const stepOn = () => step(redo, undo, 'Done again');

let timer = 0;
export const save = () => {
	clearTimeout(timer);
	timer = setTimeout(keepNow, 600);
};
const keepNow = async () => {
	clearTimeout(timer);
	timer = 0;
	if (!app.pack) return;
	try {
		const { info } = app.pack;
		app.draft = { name: info.name, when: Date.now(), changed: isChanged(app.pack), photos: onlyHere(), workKept: app.workKept };
		await store.keep(app.pack, app.view, app.draft);
		app.kept = true;
	} catch {
		if (app.kept) say('This browser keeps no unfinished packs. Save the pack before you close the page.');
		app.kept = false;
	}
};
addEventListener('pagehide', () => { if (timer) keepNow(); });
document.addEventListener('visibilitychange', () => { if (document.hidden && timer) keepNow(); });
addEventListener('beforeunload', (e) => { if (app.pack && !app.kept && undo.length) e.preventDefault(); });

// ---- what is on the screen ----

export const go = (view) => {
	Object.assign(app.view, view);
	$('said').hidden = true;
	draw();
	save();
	scrollTo(0, 0);
};

export const team = () => app.pack.teams.find((t) => t.id === app.view.team) ?? app.pack.teams[0] ?? null;

// To the field of a mistake
export const goTo = (problem) => {
	go({ page: problem.page, ...(problem.team ? { team: problem.team } : {}), ...players.tabOf?.(app, problem) });
	const el = document.querySelector(`[data-at="${problem.man ?? problem.team ?? 'pack'}:${problem.field}"]`) ?? document.querySelector(`[data-row="${problem.man}"]`);
	el?.scrollIntoView({ block: 'center', inline: 'nearest' });
	el?.focus();
};

const header = () => {
	const { pack, view } = app;
	document.body.dataset.page = view.page;
	$('bar').hidden = !pack;
	if (!pack) return;
	$('name').textContent = pack.info.name || 'No name yet';
	$('version').textContent = `version ${nextVersion(pack)}`;
	const mistakes = app.problems.filter((p) => p.level === 'mistake').length;
	// the buttons stay and only change: a field is left as the mouse goes down on one of them, and a new one in its place would get no click
	const pages = pagesOf(pack);
	if ($('pages').children.length !== pages.length) $('pages').replaceChildren(...pages.map(([id, text]) => button([text, id === 'finish' && h('b', { class: 'count' })], () => go({ page: id }), { 'data-page': id })));
	for (const el of $('pages').children) {
		if (el.dataset.page === view.page) el.setAttribute('aria-current', 'page');
		else el.removeAttribute('aria-current');
	}
	const count = $('pages').querySelector('.count');
	count.hidden = !mistakes;
	count.title = many(mistakes, 'mistake');
	count.textContent = mistakes || '';
	for (const [id, steps, word] of [['undo', undo, 'Undo'], ['redo', redo, 'Redo']]) {
		$(id).disabled = !steps.length;
		$(id).title = steps.length ? `${word}: ${steps.at(-1).what}` : `Nothing to ${word.toLowerCase()}`;
	}
};

// Mistakes at their fields
const marks = () => {
	const at = new Map(app.problems.filter((p) => p.field).map((p) => [`${p.man ?? p.team ?? 'pack'}:${p.field}`, p]));
	for (const el of $('main').querySelectorAll('[data-at]')) {
		const p = at.get(el.dataset.at);
		if (p?.level === 'mistake') el.setAttribute('aria-invalid', 'true');
		else el.removeAttribute('aria-invalid');
		el.toggleAttribute('data-look', p?.level === 'look');
		el.title = p?.text ?? el.dataset.title ?? '';
	}
};

const look = () => { app.problems = app.pack ? check(app.rules, app.pack) : []; };

export const refresh = () => {
	look();
	for (const el of $('main').querySelectorAll('[data-at]')) {
		const value = el.read?.();
		if (value !== undefined && el.value !== value) el.value = value;
		el.refresh?.();
	}
	header();
	marks();
};

// While the mouse is down the page is not drawn anew: the button under it would be gone and get no click. It is made good when the mouse is up
let pressed = false;
let late = false;
const release = () => {
	pressed = false;
	if (late) draw();
};
addEventListener('mousedown', () => { pressed = true; }, true);
addEventListener('mouseup', () => setTimeout(release), true);       // after the click
addEventListener('mousemove', (e) => { if (pressed && !e.buttons) release(); }, true);       // it went up outside the window
addEventListener('click', () => { pressed = false; }, true);        // what the click does is drawn at once
addEventListener('dragstart', () => { pressed = false; }, true);
addEventListener('keydown', release, true);
addEventListener('change', (e) => { if (e.target.matches('select')) pressed = false; }, true);       // its list may swallow the mouse going up

// Where the keyboard is, to find it again in the new page: the thing of that name, else, on the same page, what came into its place
const NAMES = ['id', 'data-at', 'data-team', 'data-tab', 'data-show', 'data-make', 'data-place', 'data-man'];
const USABLE = ':is(button, input, select, textarea):not(:disabled, [hidden]), summary, a[href]';
const RISKY = '.danger, .remove';
const keyboard = () => {
	const el = document.activeElement;
	const main = $('main');
	if (!main.contains(el)) return () => null;
	const name = NAMES.find((n) => el.getAttribute(n));
	if (name) {
		const wanted = `[${name}="${CSS.escape(el.getAttribute(name))}"]`;
		return () => main.querySelector(wanted);
	}
	const page = document.body.dataset.page;
	const at = [...main.querySelectorAll(USABLE)].indexOf(el);
	return () => {
		const it = app.view.page === page ? main.querySelectorAll(USABLE)[at] : null;
		return it?.matches(RISKY) && !el.matches(RISKY) ? null : it;
	};
};

export const draw = () => {
	late = pressed;
	look();
	if (late) return header();
	const again = keyboard();
	const page = app.view.page === 'start' ? start : PAGES.find(([id]) => id === app.view.page)[2];
	$('main').replaceChildren(...[page.render(app)].flat().filter(Boolean));
	header();
	marks();
	again()?.focus({ preventScroll: true });
};

let gone = 0;
export const say = (text, act) => {
	clearTimeout(gone);
	$('said').replaceChildren(h('span', {}, text), act ? button(act[0], () => { $('said').hidden = true; act[1](); }) : '');
	$('said').hidden = false;
	gone = setTimeout(() => { $('said').hidden = true; }, 7000);
};

export const busy = async (text, work) => {
	$('busy').hidden = false;
	$('busy').firstElementChild.textContent = text;
	await new Promise((r) => setTimeout(r, 30));     // so that it is seen
	try {
		return await work();
	} catch (e) {
		if (!(e instanceof PackError || e instanceof ZipError)) console.error(e);
		tell('That did not work', e instanceof PackError || e instanceof ZipError ? e.message : 'Something went wrong in this page. Your pack is as it was before.');
	} finally {
		$('busy').hidden = true;
	}
};

// A question of its own: the values of the form, or null
export const ask = (title, parts, yes, check = () => '') => new Promise((done) => {
	const wrong = h('p', { class: 'wrong', role: 'alert' });
	const form = h('form', { method: 'dialog' }, h('h2', {}, title), parts, wrong,
		h('div', { class: 'row end' }, button('Cancel', () => dialog.close()), h('button', { class: 'main' }, yes)));
	const dialog = h('dialog', {}, form);
	let answer = null;
	form.addEventListener('submit', (e) => {
		const values = Object.fromEntries(new FormData(form));
		const bad = check(values);
		if (bad) {
			e.preventDefault();
			wrong.textContent = bad;
			return;
		}
		answer = values;
	});
	dialog.addEventListener('close', () => { dialog.remove(); done(answer); });
	document.body.append(dialog);
	dialog.showModal();
});

export const tell = (title, text) => {
	const dialog = h('dialog', {}, h('form', { method: 'dialog' }, h('h2', {}, title), typeof text === 'string' ? h('p', {}, text) : text, h('div', { class: 'row end' }, h('button', { class: 'main' }, 'OK'))));
	dialog.addEventListener('close', () => dialog.remove());
	document.body.append(dialog);
	dialog.showModal();
};

// ---- the start ----

$('undo').addEventListener('click', stepBack);
$('redo').addEventListener('click', stepOn);
$('home').addEventListener('click', close);
$('try').addEventListener('click', tryIt);
gameBeside().then((there) => { $('try').hidden = !there; });
addEventListener('keydown', (e) => {
	if (!(e.metaKey || e.ctrlKey) || !app.pack || document.querySelector('dialog[open]')) return;
	const key = e.key.toLowerCase();
	// in a field that is being written in, undo is the field's own
	const writing = e.target.matches?.('input, textarea') && e.target.value !== (e.target.read?.() ?? '');
	if ((key === 'z' || key === 'y') && !writing) {
		e.preventDefault();
		(e.shiftKey || key === 'y' ? stepOn : stepBack)();
	} else if (key === 's') {
		e.preventDefault();
		go({ page: 'finish' });
	}
});
// A zip dropped anywhere
addEventListener('dragover', (e) => e.preventDefault());
addEventListener('drop', (e) => {
	e.preventDefault();
	const files = [...e.dataTransfer.files];
	const pictures = files.filter((f) => f.type.startsWith('image/'));
	const page = PAGES.find(([id]) => id === app.view.page)?.[2];
	if (pictures.length) {
		if (page?.drop) page.drop(pictures);
		else if (app.pack) say('Pictures go onto the pages Logos, and Faces and masks.');
	} else if (files[0]?.name.endsWith('.json')) start.names(files[0]);
	else if (files[0]) openZip(files[0]);
});

try {
	app.rules = new Rules(await (await fetch('pack-rules.json')).json());
	app.draft = await store.peek().catch(() => null);
	draw();
	document.documentElement.dataset.ready = 'yes';
} catch (e) {
	console.error(e);
	$('main').replaceChildren(h('p', {}, 'The page could not be loaded. Reload it, or try again a little later.'));
}
