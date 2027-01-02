// Zip files in memory, with no library: what the page reads from a player is not trusted, and what it writes
// must come out the same every time. Bytes in, bytes out.

const LOCAL = 0x04034b50;
const CENTRAL = 0x02014b50;
const END = 0x06054b50;
const END64 = 0x07064b50; // the locator that stands before the end record of a zip64 file
const UTF8 = 0x0800;
const LOCKED = 0x0041; // encrypted, and strongly encrypted
const DATE = 0x21; // 1980-01-01, so that the same files give the same zip
const NOT_ZIP = 'This is not a zip file.';
const DAMAGED = 'The zip file is damaged.';
const TOO_MUCH = 'The zip file holds too much.';
const PASSWORD = 'The zip file is locked with a password.';
const ZIP64 = 'The zip file is of a very large kind that cannot be read here.';
const METHOD = 'The zip file is packed in a way that cannot be read here. Make it again with ordinary zip.';
const BAD_NAME = 'The zip file holds a file with a name that is not allowed.';
const TWICE = 'The zip file holds two files of the same name.';

export class ZipError extends Error {}

const TABLE = new Uint32Array(256).map((_, n) => {
	for (let k = 0; k < 8; k++) {
		n = n & 1 ? 0xedb88320 ^ (n >>> 1) : n >>> 1;
	}
	return n;
});

export function crc32(bytes) {
	let c = 0xffffffff;
	for (let i = 0; i < bytes.length; i++) {
		c = TABLE[(c ^ bytes[i]) & 0xff] ^ (c >>> 8);
	}
	return (c ^ 0xffffffff) >>> 0;
}

// Where the end record is. Searched from the back, as a comment of any length may follow it.
const findEnd = (view) => {
	const last = view.byteLength - 22;
	for (let at = last; at >= 0 && at >= last - 0xffff; at--) {
		if (view.getUint32(at, true) === END && at + 22 + view.getUint16(at + 20, true) === view.byteLength) {
			return at;
		}
	}
	// something that starts like a zip was most likely cut short
	throw new ZipError(view.byteLength >= 4 && view.getUint32(0, true) === LOCAL ? DAMAGED : NOT_ZIP);
};

const decodeName = (raw, flagged) => {
	try {
		return new TextDecoder('utf-8', { fatal: !flagged, ignoreBOM: true }).decode(raw);
	} catch {
		// old zip programs; TextDecoder's 'latin1' is really windows-1252, so by hand
		return Array.from(raw, (b) => String.fromCharCode(b)).join('');
	}
};

// A name that could lead out of the folder that it is put in
const unsafe = (name) => /[\\\0]/.test(name) || /^[A-Za-z]:/.test(name)
	|| name.replace(/\/$/, '').split('/').some((part) => part === '' || part === '.' || part === '..');

// Folders, and what computers add on their own
const skipped = (name) => name.endsWith('/') || name.startsWith('__MACOSX/') || /(^|\/)(\.DS_Store|Thumbs\.db)$/.test(name);

// Some sites write even small files as very large ones: a number that says "see below", and the real one in an extra field
const large = (view, entry, from, to) => {
	const open = ['size', 'packed', 'local'].filter((name) => entry[name] === 0xffffffff);
	for (let at = from; open.length && at + 4 <= to; at += 4 + view.getUint16(at + 2, true)) {
		if (view.getUint16(at, true) !== 1) {
			continue;
		}
		const end = Math.min(to, at + 4 + view.getUint16(at + 2, true));
		for (let p = at + 4; open.length && p + 8 <= end; p += 8) {
			entry[open.shift()] = Number(view.getBigUint64(p, true));
		}
	}
	if (open.length) {
		throw new ZipError(ZIP64);
	}
};

// What the directory says, all of it checked before anything is unpacked
const directory = (bytes, view, limits) => {
	const end = findEnd(view);
	if (end >= 20 && view.getUint32(end - 20, true) === END64) {
		throw new ZipError(ZIP64);
	}
	const count = view.getUint16(end + 10, true);
	const size = view.getUint32(end + 12, true);
	const start = view.getUint32(end + 16, true);
	if (count === 0xffff || size === 0xffffffff || start === 0xffffffff) {
		throw new ZipError(ZIP64);
	}
	// a zip in several parts is of no use here
	if (view.getUint16(end + 4, true) || view.getUint16(end + 6, true) || view.getUint16(end + 8, true) !== count || start + size > end) {
		throw new ZipError(DAMAGED);
	}

	const entries = [];
	const names = new Set();
	let total = 0;
	let at = start;
	for (let i = 0; i < count; i++) {
		if (at + 46 > start + size || view.getUint32(at, true) !== CENTRAL) {
			throw new ZipError(DAMAGED);
		}
		const flags = view.getUint16(at + 8, true);
		const entry = {
			method: view.getUint16(at + 10, true),
			crc: view.getUint32(at + 16, true),
			packed: view.getUint32(at + 20, true),
			size: view.getUint32(at + 24, true),
			local: view.getUint32(at + 42, true),
		};
		const length = view.getUint16(at + 28, true);
		const next = at + 46 + length + view.getUint16(at + 30, true) + view.getUint16(at + 32, true);
		if (next > start + size) {
			throw new ZipError(DAMAGED);
		}
		if (flags & LOCKED) {
			throw new ZipError(PASSWORD);
		}
		large(view, entry, at + 46 + length, at + 46 + length + view.getUint16(at + 30, true));
		if (view.getUint16(at + 34, true) === 0xffff) {
			throw new ZipError(ZIP64);
		}
		entry.name = decodeName(bytes.subarray(at + 46, at + 46 + length), flags & UTF8);
		at = next;
		if (unsafe(entry.name)) {
			throw new ZipError(BAD_NAME);
		}
		if (skipped(entry.name)) {
			continue;
		}
		if (entry.method !== 0 && entry.method !== 8) {
			throw new ZipError(METHOD);
		}
		if (names.has(entry.name)) {
			throw new ZipError(TWICE);
		}
		names.add(entry.name);
		total += entry.size;
		entries.push(entry);
		if (entries.length > limits.files || total > limits.bytes) {
			throw new ZipError(TOO_MUCH);
		}
	}
	if (at !== start + size) {
		throw new ZipError(DAMAGED);
	}
	return { entries, start };
};

// Stops as soon as more comes out than was said, so that a small file cannot fill the memory
const inflate = async (data, size) => {
	const out = new Uint8Array(size);
	let got = 0;
	try {
		const reader = new Blob([data]).stream().pipeThrough(new DecompressionStream('deflate-raw')).getReader();
		for (;;) {
			const { done, value } = await reader.read();
			if (done) {
				break;
			}
			if (got + value.length > size) {
				await reader.cancel().catch(() => {});
				throw new ZipError(DAMAGED);
			}
			out.set(value, got);
			got += value.length;
		}
	} catch {
		throw new ZipError(DAMAGED);
	}
	if (got !== size) {
		throw new ZipError(DAMAGED);
	}
	return out;
};

export async function unzip(bytes, limits = { files: 2000, bytes: 256 * 1024 * 1024 }) {
	const view = new DataView(bytes.buffer, bytes.byteOffset, bytes.byteLength);
	const { entries, start } = directory(bytes, view, limits);
	const files = new Map();
	for (const entry of entries) {
		const at = entry.local;
		// every file stands before the directory
		if (at + 30 > start || view.getUint32(at, true) !== LOCAL) {
			throw new ZipError(DAMAGED);
		}
		const from = at + 30 + view.getUint16(at + 26, true) + view.getUint16(at + 28, true);
		if (from + entry.packed > start || (entry.method === 0 && entry.packed !== entry.size)) {
			throw new ZipError(DAMAGED);
		}
		const data = bytes.subarray(from, from + entry.packed);
		// a copy, not a view into the zip (Node's Buffer would give a view with slice)
		const out = entry.method === 8 ? await inflate(data, entry.size) : new Uint8Array(data);
		if (crc32(out) !== entry.crc) {
			throw new ZipError(DAMAGED);
		}
		files.set(entry.name, out);
	}
	return files;
}

const deflate = async (data) => {
	const stream = new Blob([data]).stream().pipeThrough(new CompressionStream('deflate-raw'));
	return new Uint8Array(await new Response(stream).arrayBuffer());
};

// A record of fixed fields: widths of 2 or 4 bytes with their values
const record = (...fields) => {
	const out = new Uint8Array(fields.reduce((sum, [width]) => sum + width, 0));
	const view = new DataView(out.buffer);
	let at = 0;
	for (const [width, value] of fields) {
		if (width === 2) {
			view.setUint16(at, value, true);
		} else {
			view.setUint32(at, value, true);
		}
		at += width;
	}
	return out;
};

export async function zip(files) {
	const parts = [];
	const central = [];
	let offset = 0;
	let count = 0;
	for (const [name, data] of files) {
		const raw = new TextEncoder().encode(name);
		// pictures are packed already
		let packed = /\.(png|webp|jpg)$/i.test(name) ? data : await deflate(data);
		const method = packed.length < data.length ? 8 : 0;
		if (!method) {
			packed = data;
		}
		// what the local header and the directory both say
		const same = [[2, 20], [2, UTF8], [2, method], [2, 0], [2, DATE], [4, crc32(data)], [4, packed.length], [4, data.length], [2, raw.length], [2, 0]];
		const local = record([4, LOCAL], ...same);
		// made on Unix, as an ordinary file: else a Mac's own unzip spoils the letters that English lacks
		central.push(record([4, CENTRAL], [2, 0x0314], ...same, [2, 0], [2, 0], [2, 0], [4, 0x81a40000], [4, offset]), raw);
		parts.push(local, raw, packed);
		offset += local.length + raw.length + packed.length;
		count++;
		// more would need zip64, which is not read either
		if (count >= 0xffff || raw.length > 0xffff || offset >= 0xffffffff) {
			throw new ZipError(TOO_MUCH);
		}
	}
	const size = central.reduce((sum, part) => sum + part.length, 0);
	parts.push(...central, record([4, END], [2, 0], [2, 0], [2, count], [2, count], [4, size], [4, offset], [2, 0]));
	return new Uint8Array(await new Blob(parts).arrayBuffer());
}
