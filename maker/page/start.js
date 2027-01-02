// How a pack begins: a new league, one that is there already, the example, or what was left unfinished.

import { idFrom } from '../core/edit.js';
import { newLeague } from '../core/league.js';
import { namesOf, newLooks, open, readNames } from '../core/pack.js';
import { unzip } from '../core/zip.js';
import { app, ask, busy, goOn, mayReplace, openFiles, openZip, tell, use } from './app.js';
import { button, h, many } from './dom.js';
import { namesFromGame } from './handover.js';
import { aboutSeasons, beginSeason, chooseFiles } from './seasons.js';

const SAMPLE = 'sample/harbor_league/';

const begin = async () => {
	if (!await mayReplace()) return;
	const { limits } = app.rules;
	const got = await ask('A new league', [
		h('label', { class: 'labelled' }, h('span', {}, 'Name of the league'), h('input', { name: 'name', required: true, maxlength: limits.pack_name, autocomplete: 'off', autofocus: true })),
		h('label', { class: 'labelled' }, h('span', {}, 'Teams'), h('input', { name: 'teams', type: 'number', min: limits.teams[0], max: limits.teams[1], value: 6, required: true })),
		h('p', {}, 'The teams and their players are invented, so the league can be played at once. Change as many as you like.'),
	], 'Make it');
	if (!got) return;
	await busy('Making the league ...', async () => {
		const name = got.name.trim();
		const pack = newLeague(app.rules, { id: idFrom(name), name, teams: Number(got.teams), seed: Date.now() % 100000 });
		await use(pack);
	});
};

const example = async () => await mayReplace() && busy('Fetching the example ...', async () => {
	const names = await (await fetch('sample/files.json')).json();
	await openFiles(new Map(await Promise.all(names.map(async (name) => [name, new Uint8Array(await (await fetch(SAMPLE + name)).arrayBuffer())]))));
});

const openFolder = async (files) => await mayReplace() && busy('Opening the pack ...', async () => {
	const named = files.map((file) => [file.webkitRelativePath.split('/').slice(1).join('/'), file]).filter(([name]) => !/(^|\/)\./.test(name));
	await openFiles(new Map(await Promise.all(named.map(async ([name, file]) => [name, new Uint8Array(await file.arrayBuffer())]))));
});

// New logos, faces and masks for teams that are there. names: of their set
export const looksFor = async (names) => {
	if (!await mayReplace()) return;
	const got = await ask(`Looks for ${names.name}`, [
		h('p', {}, `${many(names.teams.length, 'team')}. Their players, ratings and lines stay as they are.`),
		h('label', { class: 'labelled' }, h('span', {}, 'Name of the pack'), h('input', { name: 'name', required: true, maxlength: app.rules.limits.pack_name, value: `${names.name.replace(/ Original$/, '')} looks`.slice(0, app.rules.limits.pack_name), autocomplete: 'off' })),
	], 'Make it', ({ name }) => (idFrom(name) === names.set ? 'Give it another name than the set.' : ''));
	if (got) await use(newLooks(names, { id: idFrom(got.name), name: got.name.trim() }), { page: 'logos' });
};
const pick = async (sets) => {
	if (!sets.length) return tell('No teams in it', 'This is no file of names from the game, and no pack.');
	if (sets.length === 1) return looksFor(sets[0]);
	const got = await ask('Looks for which teams?', [h('div', { class: 'choices' }, sets.map((s, i) => h('label', { class: 'tick' }, h('input', { type: 'radio', name: 'set', value: i, checked: i === 0 }), h('span', {}, s.name, h('small', {}, many(s.teams.length, 'team'))))))], 'Go on');
	return got && looksFor(sets[Number(got.set)]);
};
const fromFile = (file) => busy('Reading the teams ...', async () => {
	const bytes = new Uint8Array(await file.arrayBuffer());
	return file.name.endsWith('.json') ? readNames(bytes) : [namesOf((await open(app.rules, await unzip(bytes))).pack)];
}).then((sets) => sets && pick(sets));

const card = (title, text, ...buttons) => h('section', { class: 'card' }, h('h2', {}, title), h('p', {}, text), h('div', { class: 'row' }, buttons));
const withMore = (el, more) => (el.append(more), el);

export default {
	names: fromFile,
	render() {
		const teams = h('input', { type: 'file', accept: '.zip,.json,application/zip,application/json', hidden: true, id: 'looks-file', onchange: (e) => { const [file] = e.target.files; e.target.value = ''; if (file) fromFile(file); } });
		const mine = button('Choose the teams', async () => pick(await namesFromGame()), { id: 'looks', hidden: true });
		namesFromGame().then((sets) => { mine.hidden = !sets.length; });
		const zip = h('input', { type: 'file', accept: '.zip,application/zip', hidden: true, id: 'zip', onchange: (e) => e.target.files[0] && openZip(e.target.files[0]) });
		const folder = h('input', { type: 'file', webkitdirectory: true, hidden: true, id: 'folder', onchange: (e) => e.target.files.length && openFolder([...e.target.files]) });
		const season = chooseFiles('season-files', beginSeason);
		return [
			h('div', { class: 'hero' }, h('h1', {}, 'Make your own league'), h('p', {}, 'Teams, players and their looks for NHL Hockey 95, in a roster pack that you and your friends can play with. Everything stays on your computer.'),
				h('p', {}, h('a', { href: 'guide.html', target: 'nhl95-guide' }, 'The guide'), ' goes from the first team to the finished pack in the game.')),
			h('div', { class: 'cards' },
				app.draft && card('Go on', `${app.draft.name || 'A pack without a name'}, last changed ${new Date(app.draft.when).toLocaleString([], { dateStyle: 'medium', timeStyle: 'short' })}.`,
					button('Go on with it', goOn, { class: 'main', id: 'go-on' })),
				card('New league', 'Choose a name and the number of teams. You get invented teams with full line-ups to start from.', button('Make a new league', begin, { id: 'new', class: app.draft ? '' : 'main' })),
				withMore(card('Real NHL season', 'The teams, players and statistics of a season from 1967-68 to today, with ratings made from them. First download the files of statistics, then open them here. You add the jersey numbers, and the logos and faces that you want.',
					button('Open the statistics', () => season.click(), { id: 'season', class: app.draft ? '' : 'main' }), season), aboutSeasons()),
				card('Open a pack', 'Change a pack that you have, such as last season\'s league, and save a new version of it. You can also drop its zip file anywhere on this page.',
					button('Open a zip file', () => zip.click(), { id: 'open' }), button('Open a folder', () => folder.click()), zip, folder),
				card('Looks for teams you have', 'New logos, faces and goalie masks for teams that are in your game already, NHL 94-95 too. Players and ratings stay as they are. Without the game beside this page, open a pack here or the file of names that the game saves under Extras, Roster packs.',
					mine, button('Open a file', () => teams.click()), teams),
				card('See an example', 'Harbor League: six invented teams with logos, lines and statistics.', button('Open the example', example, { id: 'example' }))),
		];
	},
};
