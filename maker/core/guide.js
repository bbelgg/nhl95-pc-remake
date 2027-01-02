// The guide for players, docs/MAKE-A-PACK.md, read into its parts. It knows only what that file uses: headings, paragraphs,
// tables, and lists with one more list inside. Each paragraph and item is one line.

// As GitHub makes them, so that the same links work there
export const anchor = (text) => text.toLowerCase().replace(/[^\p{L}\p{N} -]/gu, '').replaceAll(' ', '-');

const ITEM = /^(\s*)(-|\d+\.) (.*)$/;

export const blocks = (text) => {
	const out = [];
	for (const line of text.split(/\r?\n/)) {
		const last = out.at(-1);
		const item = line.match(ITEM);
		const heading = line.match(/^(#{1,3}) (.*)$/);
		if (!line.trim()) {
			out.push({ kind: 'end' });
		} else if (heading) {
			out.push({ kind: 'heading', level: heading[1].length, text: heading[2] });
		} else if (item) {
			const ordered = item[2] !== '-';
			if (item[1] && last?.kind === 'list') {
				last.items.at(-1).under.push(item[3]);
			} else {
				if (last?.kind !== 'list') out.push({ kind: 'list', ordered, items: [] });
				out.at(-1).items.push({ text: item[3], under: [] });
			}
		} else if (line.startsWith('|')) {
			const cells = line.split('|').slice(1, -1).map((c) => c.trim());
			if (last?.kind !== 'table') out.push({ kind: 'table', head: cells, rows: [] });
			else if (!cells.every((c) => /^-+$/.test(c))) last.rows.push(cells);
		} else {
			out.push({ kind: 'p', text: line });
		}
	}
	return out.filter((b) => b.kind !== 'end');
};

// A line in its pieces: [{text, as: null | 'b' | 'i' | 'a', to}]
export const pieces = (text) => [...text.matchAll(/\*\*(.+?)\*\*|\*(.+?)\*|\[(.+?)\]\((.+?)\)|[^*[]+|[*[]/g)].map(([whole, bold, slanted, label, to]) =>
	(bold ? { as: 'b', text: bold } : slanted ? { as: 'i', text: slanted } : label ? { as: 'a', text: label, to } : { as: null, text: whole }));
