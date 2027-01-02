// What a pack does not have yet, so that nobody has to look for it page by page.

import { parts } from './pack.js';
import { withoutNumber } from './season.js';

// [{kind, n, of, must, team: the first team that lacks it}], what the game cannot do without first. problems: of check()
export const left = (pack, problems) => {
	const out = [];
	const numbers = pack.looks ? [] : withoutNumber(pack);
	const open = new Set(numbers.map(([, man]) => man.id));
	const mistakes = problems.filter((p) => p.level === 'mistake' && !(p.field === 'number' && open.has(p.man)));
	const men = pack.teams.reduce((n, t) => n + t.men.length, 0);
	if (!pack.looks) out.push({ kind: 'numbers', n: numbers.length, of: men, must: true, team: numbers[0]?.[0].id });
	if (mistakes.length) out.push({ kind: 'mistakes', n: mistakes.length, of: mistakes.length, must: true });
	for (const [kind, { all, has, team }] of Object.entries(parts(pack))) {
		const lack = all.filter((one) => !has(one));
		if (all.length) out.push({ kind, n: lack.length, of: all.length, must: false, team: lack.length ? team(lack[0]).id : undefined });
	}
	return out;
};
