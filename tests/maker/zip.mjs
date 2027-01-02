import assert from 'node:assert/strict';
import { spawnSync } from 'node:child_process';
import { randomBytes } from 'node:crypto';
import { mkdirSync, mkdtempSync, readdirSync, readFileSync, rmSync, writeFileSync } from 'node:fs';
import { join } from 'node:path';
import { after, test } from 'node:test';
import { fileURLToPath } from 'node:url';
import { crc32, unzip, zip, ZipError } from '../../maker/core/zip.js';

const root = fileURLToPath(new URL('../../tmp/', import.meta.url));
mkdirSync(root, { recursive: true });
const dir = mkdtempSync(join(root, 'maker-zip-'));
after(() => rmSync(dir, { recursive: true, force: true }));

const has = (command) => !spawnSync(command, ['-v']).error;
const text = (s) => new TextEncoder().encode(s);
const sample = () => new Map([
	['pack.json', text('{"format": 2}\n'.repeat(50))],
	['empty.txt', new Uint8Array(0)],
	['faces/noise.bin', new Uint8Array(randomBytes(100000))],
	['logos/Jäähalli ääni.png', text('not really a picture')],
]);

// one file, and where its records are
const one = async (name = 'a.txt', data = text('hockey '.repeat(100))) => {
	const bytes = await zip([[name, data]]);
	const view = new DataView(bytes.buffer);
	const end = bytes.length - 22;
	return { bytes, view, end, entry: view.getUint32(end + 16, true) };
};
const refuses = (bytes, message, limits) => assert.rejects(unzip(bytes, limits), (e) => e instanceof ZipError && message.test(e.message));
const changed = async (change, message) => {
	const z = await one();
	change(z);
	await refuses(z.bytes, message);
};

test('crc32', () => {
	assert.equal(crc32(text('123456789')), 0xcbf43926);
	assert.equal(crc32(new Uint8Array(0)), 0);
});

test('round trip, in the order given, the same every time', async () => {
	const files = sample();
	const bytes = await zip(files);
	const out = await unzip(bytes);
	assert.deepEqual([...out.keys()], [...files.keys()]);
	for (const [name, data] of files) {
		assert.deepEqual(out.get(name), data);
	}
	assert.deepEqual(await zip([...files]), bytes);
	// a view that does not start at the start of its buffer, and a Node Buffer
	const shifted = new Uint8Array(bytes.length + 7);
	shifted.set(bytes, 7);
	assert.equal((await unzip(shifted.subarray(7))).size, files.size);
	assert.equal((await unzip(Buffer.from(bytes))).size, files.size);
});

test('unzip -t takes what zip() writes', { skip: !has('unzip') }, async () => {
	const path = join(dir, 'ours.zip');
	writeFileSync(path, await zip(sample()));
	const run = spawnSync('unzip', ['-t', path], { encoding: 'utf8' });
	assert.equal(run.status, 0, run.stdout + run.stderr);
	// and letters with accents come out of it as they were
	const out = spawnSync('unzip', ['-qn', path, '-d', join(dir, 'out')], { encoding: 'utf8', input: '', timeout: 10000 });
	assert.equal(out.status, 0, out.stdout + out.stderr);
	assert.deepEqual(readdirSync(join(dir, 'out/logos')).map((n) => n.normalize('NFC')), ['Jäähalli ääni.png']);
});

test('a zip of the zip command, with folders, a comment and what computers add', { skip: !has('zip') }, async () => {
	const from = join(dir, 'in');
	mkdirSync(join(from, 'pack', 'logos'), { recursive: true });
	mkdirSync(join(from, '__MACOSX'));
	const body = 'skate '.repeat(200);
	writeFileSync(join(from, 'pack', 'pack.json'), body);
	writeFileSync(join(from, 'pack', 'logos', 'ää.png'), 'x');
	writeFileSync(join(from, 'pack', '.DS_Store'), 'x');
	writeFileSync(join(from, 'pack', 'Thumbs.db'), 'x');
	writeFileSync(join(from, '__MACOSX', 'junk'), 'x');
	const path = join(dir, 'system.zip');
	const run = spawnSync('zip', ['-r', '-z', path, 'pack', '__MACOSX'], { cwd: from, input: 'a comment of the zip\n.\n' });
	assert.equal(run.status, 0, String(run.stderr));
	const bytes = readFileSync(path);
	assert.ok(bytes.includes('a comment of the zip'));
	const out = await unzip(bytes);
	assert.deepEqual([...out.keys()].sort(), ['pack/logos/ää.png', 'pack/pack.json']);
	assert.equal(new TextDecoder().decode(out.get('pack/pack.json')), body);
});

test('a name that is not UTF-8 is latin1', async () => {
	const { bytes, view, entry } = await one('ab');
	view.setUint16(entry + 8, 0, true);
	bytes[entry + 46] = 0xe4;
	assert.deepEqual([...(await unzip(bytes)).keys()], ['äb']);
});

test('not a zip, or cut short', async () => {
	await refuses(new Uint8Array(0), /not a zip/);
	await refuses(text('a plain text file, long enough to hold an end record'), /not a zip/);
	const { bytes } = await one();
	await refuses(bytes.subarray(0, bytes.length - 5), /damaged/);
});

test('damaged', async () => {
	await changed(({ view, end }) => view.setUint32(end + 16, 0xfffff0, true), /damaged/); // directory past the end
	await changed(({ view, end }) => view.setUint32(end + 12, 10, true), /damaged/); // directory too short
	await changed(({ view, entry }) => view.setUint32(entry, 0, true), /damaged/);
	await changed(({ view, entry }) => view.setUint16(entry + 28, 60000, true), /damaged/); // name too long
	await changed(({ view, entry }) => view.setUint32(entry + 42, 100000, true), /damaged/); // file past the end
	await changed(({ view, entry }) => view.setUint32(entry + 20, 100000, true), /damaged/); // data past the end
	await changed(({ view }) => view.setUint32(0, 0, true), /damaged/); // local header
	await changed(({ view, entry }) => view.setUint32(entry + 16, 1, true), /damaged/); // CRC
	await changed(({ bytes }) => bytes.fill(0xff, 35, 40), /damaged/); // the deflate data
	await changed(({ view, entry }) => view.setUint32(entry + 24, 701, true), /damaged/); // less comes out than said
});

test('more comes out than the directory says', async () => {
	await changed(({ view, entry }) => view.setUint32(entry + 24, 10, true), /damaged/);
	// megabytes behind a size of one byte
	const { bytes, view, entry } = await one('big', new Uint8Array(8 * 1024 * 1024));
	view.setUint32(entry + 24, 1, true);
	await refuses(bytes, /damaged/);
});

test('too much', async () => {
	const bytes = await zip(sample());
	await refuses(bytes, /too much/, { files: 3, bytes: 1e9 });
	await refuses(bytes, /too much/, { files: 100, bytes: 1000 });
	await changed(({ view, entry }) => view.setUint32(entry + 24, 0xf0000000, true), /too much/);
});

test('locked, zip64 and other methods', async () => {
	await changed(({ view, entry }) => view.setUint16(entry + 8, 0x0801, true), /password/);
	await changed(({ view, entry }) => view.setUint16(entry + 10, 12, true), /packed in a way/);
	await changed(({ view, entry }) => view.setUint32(entry + 24, 0xffffffff, true), /very large/);
	await changed(({ view, end }) => {
		view.setUint16(end + 8, 0xffff, true);
		view.setUint16(end + 10, 0xffff, true);
	}, /very large/);
});

test('a small zip that is written as a very large one, as some sites do', async () => {
	const name = 'a.txt';
	const plain = await zip(new Map([[name, new TextEncoder().encode('hello '.repeat(50))]]));
	const view = new DataView(plain.buffer);
	const end = plain.length - 22;
	const start = view.getUint32(end + 16, true);
	const extra = new DataView(new ArrayBuffer(20));
	extra.setUint16(0, 1, true);
	extra.setUint16(2, 16, true);
	extra.setBigUint64(4, BigInt(view.getUint32(start + 24, true)), true);
	extra.setBigUint64(12, BigInt(view.getUint32(start + 20, true)), true);
	view.setUint32(start + 20, 0xffffffff, true);
	view.setUint32(start + 24, 0xffffffff, true);
	view.setUint16(start + 30, 20, true);
	view.setUint32(end + 12, view.getUint32(end + 12, true) + 20, true);
	const at = start + 46 + name.length;
	const large = new Uint8Array([...plain.subarray(0, at), ...new Uint8Array(extra.buffer), ...plain.subarray(at)]);
	assert.equal(new TextDecoder().decode((await unzip(large)).get(name)), 'hello '.repeat(50));
});

test('names that are not allowed', async () => {
	for (const name of ['/a', 'a\\b', 'a\0b', 'C:a', 'c:/a', '../a', 'a/../b', 'a/./b', '.', 'a//b', '', '../']) {
		await refuses(await zip([[name, text('x')]]), /not allowed/);
	}
});

test('two files of one name', async () => {
	await refuses(await zip([['a', text('1')], ['a', text('2')]]), /same name/);
});
