// What a pack was made from: the pictures as they were dropped in, and the points and switches set on them. It is kept in the
// browser and in the maker's own work file, never in the pack.
//
// pack.work: {logos, faces, masks}, each {key: {source: 'work/<file>', ...what was set}}. The key of a logo is "TAP" or "TAP-dark",
// that of a face or mask the man's row in the list.

import { readFound, readStyle } from './face.js';
import { readRecipe } from './mask.js';

export const KINDS = ['logos', 'faces', 'masks'];
const KNOWN = ['png', 'jpg', 'webp', 'svg'];

export const workOf = (pack) => (pack.work ??= { logos: {}, faces: {}, masks: {} });

const free = (pack, kind, ending) => {
	for (let n = 1; ; n++) if (!KNOWN.some((e) => pack.files.has(`work/${kind}-${n}.${e}`))) return `work/${kind}-${n}.${ending}`;
};

const rows = (pack) => KINDS.flatMap((kind) => Object.entries(workOf(pack)[kind] ?? {}).map(([key, row]) => ({ kind, key, row, files: [row.source, ...(row.photos ?? []).map((p) => p.source)].filter((name) => pack.files.has(name)) })));

// A sign for each face and mask that was made from photos; another one when those or the points on them change. A finished logo is as
// good as the file that it was made from, so logos do not count.
const signOf = (pack, { kind, key, row, files }) => JSON.stringify([kind, key, row, files.map((name) => pack.files.get(name).length)]);
const fromPhotos = (pack) => rows(pack).filter((r) => r.kind !== 'logos' && r.files.length);
export const signs = (pack) => fromPhotos(pack).map((r) => signOf(pack, r));
// So many photos are not in the file that had these signs. They are lost with the browser's data.
export const unsaved = (pack, kept) => new Set(fromPhotos(pack).filter((r) => !kept.includes(signOf(pack, r))).flatMap((r) => r.files)).size;

// The files that nothing uses any more
export const sweep = (pack) => {
	const used = new Set(rows(pack).flatMap((r) => r.files));
	for (const name of [...pack.files.keys()]) if (name.startsWith('work/') && !used.has(name)) pack.files.delete(name);
};

export const addSource = (pack, kind, name, bytes) => {
	const ending = name.split('.').pop().toLowerCase().replace('jpeg', 'jpg');
	const file = free(pack, kind, KNOWN.includes(ending) ? ending : 'jpg');
	pack.files.set(file, bytes);
	return file;
};

// As it stands in work.json; what is not of this shape is left out
export const readWork = (data, files) => {
	const out = { logos: {}, faces: {}, masks: {} };
	const good = (source) => typeof source === 'string' && /^work\/[a-z]+-\d+\.[a-z]+$/.test(source) && files.has(source);
	for (const kind of KINDS) {
		const rows = data?.[kind];
		if (!rows || typeof rows !== 'object' || Array.isArray(rows)) continue;
		for (const [key, row] of Object.entries(rows)) {
			if (!row || typeof row !== 'object' || key === '__proto__') continue;
			if (kind === 'masks') {
				// a photo that is not here leaves its points, which wait for it
				const mask = readRecipe(row);
				for (const p of mask.photos) if (!good(p.source)) delete p.source;
				out.masks[key] = mask;
			} else if (kind === 'faces') {
				const found = readFound(row.found);
				if (found && good(row.source)) out.faces[key] = { source: row.source, found, style: readStyle(row.style), ...(row.card === true ? { card: true } : {}) };
			} else if (good(row.source)) out[kind][key] = row;
		}
	}
	return out;
};
