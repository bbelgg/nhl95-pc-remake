// Texts and tables of a pack: bytes to text, CSV both ways, and the letters that the game can show.

export const decode = (bytes) => {
	try {
		return new TextDecoder('utf-8', { fatal: true }).decode(bytes);      // (it takes the mark at the start away)
	} catch {
		return Array.from(bytes, (b) => String.fromCharCode(b)).join('');     // the older Western European letters
	}
};

export const encode = (text) => new TextEncoder().encode(text);

const split = (line, mark) => {
	if (!line.includes('"')) return line.split(mark);
	const out = [];
	let cell = '';
	let quoted = false;
	for (let i = 0; i < line.length; i++) {
		const c = line[i];
		if (quoted && c === '"' && line[i + 1] === '"') {
			cell += c;
			i++;
		} else if (c === '"') {
			quoted = !quoted;
		} else if (c === mark && !quoted) {
			out.push(cell);
			cell = '';
		} else {
			cell += c;
		}
	}
	out.push(cell);
	return out;
};

// {columns, rows: [{row: as a spreadsheet counts it, cells: {column: text}, all: [text]}]}. Commas, semicolons or tabs.
// header: false for cells that somebody pasted without one; then `columns` is empty.
export const table = (text, header = true) => {
	const lines = text.replace(/\r\n?/g, '\n').split('\n');
	const out = { columns: [], rows: [] };
	let mark = '';
	lines.forEach((line, i) => {
		if (!line.replace(/[\s,;]/g, '') || line.startsWith('#')) return;
		if (!mark) {
			const count = (c) => line.split(c).length;
			mark = [',', ';', '\t'].reduce((best, c) => (count(c) > count(best) ? c : best));
			if (header) {
				out.columns = split(line, mark).map((c) => c.trim().toLowerCase().replace(/[ -]/g, '_'));
				return;
			}
		}
		const all = split(line, mark).map((c) => c.trim());
		const cells = {};
		out.columns.forEach((name, c) => {
			if (all[c] && !(name in cells)) cells[name] = all[c];
		});
		if (all.some(Boolean)) out.rows.push({ row: i + 1, cells, all });
	});
	return out;
};

const cell = (v) => {
	const s = String(v ?? '');
	return /[",;\t\n]/.test(s) ? `"${s.replaceAll('"', '""')}"` : s;
};

export const csv = (rows) => rows.map((row) => row.map(cell).join(',')).join('\n') + '\n';

// The text with the letters of the game's files: š becomes s. null when one of them has no such likeness.
const LIKE = { Ł: 'L', ł: 'l', Đ: 'D', đ: 'd', ı: 'i', Œ: 'OE', œ: 'oe', '‘': "'", '’': "'", '“': '"', '”': '"', '–': '-', '—': '-', '\u00a0': ' ' };
export const shown = (text) => {
	let out = '';
	for (const c of text.normalize('NFC')) {
		const code = c.codePointAt(0);
		const like = code > 0xff || code === 0xa0 ? LIKE[c] ?? c.normalize('NFD').replace(/\p{M}/gu, '') : c;
		if (!like || [...like].some((l) => l < ' ' || (l > '~' && l < '\u00a0') || l > '\u00ff')) return null;
		out += like;
	}
	return out;
};

// A whole number in a cell, or the text as it is, for the check to complain about
export const number = (text) => (/^[+-]?\d{1,9}$/.test(text) ? Number(text) : text);
