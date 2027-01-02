// A real season from files that the maker has downloaded: a new pack of it, or its statistics for a pack that is open.

import { copy, numberPrompt } from './prompts.js';
import { decode, encode } from '../core/text.js';
import { PackError } from '../core/pack.js';
import { inventNumbers, lacking, matchSeason, newSeason, numberList, putSeason, readFiles, readNumbers, ratePack, seasonOf, seasonsIn, withoutNumber } from '../core/season.js';
import { unzip } from '../core/zip.js';
import { app, ask, busy, change, mayReplace, say, tell, use } from './app.js';
import { button, h, many } from './dom.js';

const ACCEPT = '.zip,.csv,.txt,application/zip,text/csv';
const link = (text, href) => h('a', { href, target: '_blank', rel: 'noopener' }, text);

export const chooseFiles = (id, act, more = {}) => h('input', { type: 'file', hidden: true, id, multiple: true, accept: ACCEPT, ...more, onchange: (e) => { const files = [...e.target.files]; e.target.value = ''; if (files.length) act(files); } });

// The season of the files that somebody wants, or null
const seasonFrom = async (files, title) => {
	const found = await busy('Reading the statistics ...', async () => {
		const all = [];
		for (const file of files) {
			const bytes = new Uint8Array(await file.arrayBuffer());
			if (/\.zip$/i.test(file.name)) all.push(...[...await unzip(bytes)].map(([name, data]) => ({ name, bytes: data })));
			else all.push({ name: file.name, bytes });
		}
		const got = readFiles(all);
		if (!seasonsIn(got).length) throw new PackError(lacking(got));
		return got;
	});
	if (!found) return null;
	const seasons = seasonsIn(found);
	const got = seasons.length === 1 ? { year: seasons[0].year } : await ask(title, [
		h('label', { class: 'labelled' }, h('span', {}, 'Season'), h('select', { name: 'year' }, seasons.map((s) => h('option', { value: s.year }, s.name)))),
	], 'Go on');
	return got && busy('Reading the season ...', async () => seasonOf(found, Number(got.year)));
};

export const beginSeason = async (files) => {
	if (!await mayReplace()) return;
	const season = await seasonFrom(files, 'Which season?');
	if (!season) return;
	await busy('Making the season ...', async () => {
		const kits = await fetch('season-kits.json').then((r) => (r.ok ? r.json() : null), () => null);
		const { pack, notes } = newSeason(app.rules, season, kits);
		await use(pack, { page: 'pack' });
		tell(`${pack.info.name} is made`, h('ul', {}, notes.map((note) => h('li', {}, note))));
	});
};

export const aboutSeasons = () => h('details', { class: 'hint more' }, h('summary', {}, 'Where the statistics come from'),
	h('ul', {},
		h('li', {}, '1967-68 to 2011-12: the ', link('Hockey Databank', 'https://www.kaggle.com/datasets/open-source-sports/professional-hockey-database'), '. Download it there, free with an account, and open its zip file here.'),
		h('li', {}, 'From 2008-09 to today: ', link('MoneyPuck.com', 'https://moneypuck.com/data.htm'), ', season summaries. Take the files for skaters, goalies and teams of one season and open all three together. Free for non-commercial use.')),
	h('p', {}, 'This page cannot fetch them itself. The files stay on your computer.'));

// Statistics for the men of the open pack
export const freshen = async (files) => {
	const season = await seasonFrom(files, 'Statistics of which season?');
	if (!season) return;
	const matched = matchSeason(app.pack, season);
	if (!matched.found.length) return void tell('Nobody found', `None of the players of this pack played in the NHL in ${season.name}.`);
	const got = await ask(`Statistics of ${season.name}`, [
		h('p', {}, `${matched.found.length} of ${matched.found.length + matched.missing.length} players are in it. The others stay as they are.`),
		matched.missing.length > 0 && h('details', {}, h('summary', {}, 'Who is not'), h('p', { class: 'small' }, matched.missing.join(', '))),
		h('label', { class: 'tick' }, h('input', { type: 'checkbox', name: 'ratings', checked: true }), h('span', {}, 'Make new ratings from them too', h('small', {}, 'For everybody with five games or more. Speed and defense stay a good guess: correct those that you know better.'))),
	], 'Put them in');
	if (!got) return;
	const ids = new Map(matched.found.map(([man, , m]) => [man.id, m]));
	const rated = change(`statistics of ${season.name}`, (pack) => {
		const found = pack.teams.flatMap((team) => team.men.filter((m) => ids.has(m.id)).map((m) => [m, team, ids.get(m.id)]));
		const n = putSeason(app.rules, season, { found }, got.ratings === 'on');
		if (!String(pack.info.license ?? '').includes(season.credit)) pack.info.license = [pack.info.license, season.credit].filter(Boolean).join('\n');
		return n;
	});
	say(`${many(ids.size, 'player')} with statistics of ${season.name}${got.ratings === 'on' ? `, ${rated} with new ratings` : ''}.`);
};

export const rateAll = async () => {
	const men = app.pack.teams.flatMap((t) => t.men).filter((m) => m.stats.games >= 5).length;
	if (men < 20) return void tell('Too few statistics', 'Ratings are made by comparing the players with each other. For that at least 20 players need their statistics, with five games or more.');
	const got = await ask('Ratings from the statistics', [h('p', {}, `${many(men, 'player')} get new ratings in place of those they have, by their statistics in this pack. Weights stay. Those with fewer than five games keep theirs.`)], 'Make them');
	if (got) change('ratings from the statistics', (pack) => ratePack(app.rules, pack), { told: 'The ratings follow the statistics now.' });
};

// ---- jersey numbers ----

const takeNumbers = async (text) => {
	try {
		let got = null;
		change('jersey numbers', (pack) => { got = readNumbers(app.rules, pack, text); });
		tell(`${many(got.put, 'number')} put in`, got.unknown.length ? `Not found in the pack, or twice: ${got.unknown.slice(0, 12).join(', ')}${got.unknown.length > 12 ? ' ...' : ''}.` : `${withoutNumber(app.pack).length || 'No'} players are without one.`);
	} catch (e) {
		if (!(e instanceof PackError)) throw e;
		tell('That did not work', e.message);
	}
};

const askNumbers = async () => {
	const prompt = numberPrompt(app.pack);
	const got = await ask('Ask an AI assistant for the numbers', [
		h('p', {}, 'Give this to an assistant that can search the web, such as Claude or ChatGPT, together with the list that you save here. A few teams at a time work best.'),
		h('textarea', { rows: 12, readonly: true, id: 'number-prompt' }, prompt),
		h('div', { class: 'row' }, button('Copy it', async (e) => { e.target.textContent = await copy(prompt) ? 'Copied' : 'Mark the text and copy it'; })),
		h('label', { class: 'labelled' }, h('span', {}, 'Its answer, if it comes as text'), h('textarea', { name: 'answer', rows: 5, id: 'number-answer', placeholder: 'team,first,last,position,number,source' })),
	], 'Use the answer');
	if (got?.answer.trim()) await takeNumbers(got.answer);
};

const saveList = () => {
	const url = URL.createObjectURL(new Blob([encode(numberList(app.pack))], { type: 'text/csv' }));
	h('a', { href: url, download: 'numbers.csv' }).click();
	setTimeout(() => URL.revokeObjectURL(url), 60000);
};

export const numbersCard = () => {
	const none = () => many(withoutNumber(app.pack).length, 'player has', 'players have');
	if (!withoutNumber(app.pack).length) return null;
	const file = chooseFiles('numbers-file', async ([f]) => takeNumbers(decode(new Uint8Array(await f.arrayBuffer()))), { multiple: false, accept: '.csv,.txt,text/csv' });
	const title = h('h2', { 'data-at': 'numbers' }, `${none()} no jersey number`);
	title.refresh = () => { title.textContent = `${none()} no jersey number`; };
	return h('section', { class: 'card', id: 'numbers' }, title,
		h('p', {}, 'No file of statistics has them. Type them in, or save the list, have it filled in and open it again. Real numbers belong to a player, a team and a season.'),
		h('div', { class: 'row' }, button('Save the list', saveList, { id: 'numbers-save' }), button('Open the filled list', () => file.click()), button('Ask an AI assistant', askNumbers, { id: 'numbers-ask' }),
			button('Make them up', () => change('made-up numbers', (pack) => inventNumbers(pack), { told: 'Everybody has a number now. They are not the real ones.' }), { id: 'numbers-invent' }), file));
};
