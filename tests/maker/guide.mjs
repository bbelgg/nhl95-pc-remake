// The guide for players (docs/MAKE-A-PACK.md): what it names is on the screen, and its links lead somewhere. node --test tests/maker/guide.mjs

import test from 'node:test';
import assert from 'node:assert/strict';
import { readdirSync, readFileSync } from 'node:fs';
import { join } from 'node:path';
import { root } from './lib.mjs';
import { anchor, blocks } from '../../maker/core/guide.js';

const guide = readFileSync(join(root, 'docs/MAKE-A-PACK.md'), 'utf8');
const all = (folder) => readdirSync(join(root, folder)).filter((n) => /\.(js|gd)$/.test(n)).map((n) => readFileSync(join(root, folder, n), 'utf8')).join('\n');

test('every word in slanted letters is on the screen', () => {
	const screen = (all('maker/page') + all('frontend') + readFileSync(join(root, 'maker/index.html'), 'utf8')).replaceAll("\\'", "'");
	const named = [...guide.replaceAll('**', '').matchAll(/\*([^*\n]+)\*/g)].map((m) => m[1]).filter((w) => w !== 'slanted letters');
	assert.ok(named.length > 60);
	assert.deepEqual([...new Set(named)].filter((w) => !['"', "'", '`', '>', '] '].some((q) => screen.includes(q + w))), []);
});

test('its links lead to its own parts, or to another site', () => {
	const parts = blocks(guide).filter((b) => b.level).map((b) => anchor(b.text));
	assert.equal(new Set(parts).size, parts.length);
	for (const [, to] of guide.matchAll(/\]\(([^)]+)\)/g)) assert.ok(to.startsWith('https://') || parts.includes(to.slice(1)), to);
});

test('all of it is understood', () => {
	const found = blocks(guide);
	assert.deepEqual([...new Set(found.map((b) => b.kind))].sort(), ['heading', 'list', 'p', 'table']);
	assert.ok(!found.some((b) => b.kind === 'p' && /^[-|#]|^\d+\. /.test(b.text)));
	assert.ok(found.some((b) => b.kind === 'list' && b.items.some((i) => i.under.length)));
});
