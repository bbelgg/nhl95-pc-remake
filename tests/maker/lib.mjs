// What the tests of the league maker's core share: the rules, and packs from folders.
import { readFileSync, readdirSync, statSync, existsSync } from 'node:fs';
import { join, relative, resolve } from 'node:path';
import { crc32, deflateSync, inflateSync } from 'node:zlib';
import { PLACES, SIZE, sight, TALL } from '../../maker/core/mask.js';
import { Rules } from '../../maker/core/rules.js';

export const root = resolve(import.meta.dirname, '../..');
export const rules = new Rules(JSON.parse(readFileSync(join(root, 'data/pack-rules.json'), 'utf8')));
export const SAMPLE = join(root, 'maker/sample/harbor_league');
export const TOWNS = join(root, 'tests/packs/two_towns');

export const folder = (place) => {
	const out = new Map();
	const walk = (dir) => {
		for (const name of readdirSync(dir).sort()) {
			const path = join(dir, name);
			if (name.startsWith('.')) continue;
			if (statSync(path).isDirectory()) walk(path);
			else out.set(relative(place, path), new Uint8Array(readFileSync(path)));
		}
	};
	walk(place);
	return out;
};

// The real packs of this computer, where there are any
export const real = () => {
	const own = join(root, 'private/packs');
	return existsSync(own) ? readdirSync(own).filter((n) => existsSync(join(own, n, 'pack.json'))).map((n) => join(own, n)) : [];
};
export const same = (a, b) => a.length === b.length && a.every((v, i) => v === b[i]);

// A PNG file of an image of the core, for tests that hand pictures to the page or the game
export const png = ({ width, height, data }) => {
	const rows = Buffer.alloc(height * (width * 4 + 1));
	for (let y = 0; y < height; y++) rows.set(data.subarray(y * width * 4, (y + 1) * width * 4), y * (width * 4 + 1) + 1);
	const chunk = (name, body) => {
		const out = Buffer.alloc(body.length + 12);
		out.writeUInt32BE(body.length);
		out.write(name, 4, 'latin1');
		out.set(body, 8);
		out.writeUInt32BE(crc32(out.subarray(4, body.length + 8)), body.length + 8);
		return out;
	};
	const head = Buffer.alloc(13);
	head.writeUInt32BE(width);
	head.writeUInt32BE(height, 4);
	head.set([8, 6, 0, 0, 0], 8);
	return new Uint8Array(Buffer.concat([Buffer.from([137, 80, 78, 71, 13, 10, 26, 10]), chunk('IHDR', head), chunk('IDAT', deflateSync(rows)), chunk('IEND', Buffer.alloc(0))]));
};

// A red ring on a plain background, as in tests/suites/CutLogoTests.gd
export const ring = (ground = [255, 255, 255, 255], size = 64) => {
	const data = new Uint8ClampedArray(size * size * 4);
	for (let y = 0; y < size; y++) {
		for (let x = 0; x < size; x++) {
			const r = Math.hypot(x - (size - 1) / 2, y - (size - 1) / 2) * 64 / size;
			data.set(r < 24 && r > 12 ? [255, 0, 0, 255] : ground, (y * size + x) * 4);
		}
	}
	return { width: size, height: size, data };
};

// A PNG of 8 bits without interlace read back, as an image of the core
export const readPng = (bytes) => {
	const buffer = Buffer.from(bytes);
	const [width, height, kind] = [buffer.readUInt32BE(16), buffer.readUInt32BE(20), buffer[25]];
	const wide = { 0: 1, 2: 3, 4: 2, 6: 4 }[kind];
	if (buffer[24] !== 8 || !wide || buffer[28]) throw new Error(`a PNG of another kind: ${buffer[24]} bits, ${kind}`);
	const parts = [];
	for (let at = 8; at < buffer.length; at += buffer.readUInt32BE(at) + 12) if (buffer.toString('latin1', at + 4, at + 8) === 'IDAT') parts.push(buffer.subarray(at + 8, at + 8 + buffer.readUInt32BE(at)));
	const raw = inflateSync(Buffer.concat(parts));
	const row = width * wide;
	const data = new Uint8ClampedArray(width * height * 4);
	let before = Buffer.alloc(row);
	for (let y = 0; y < height; y++) {
		const how = raw[y * (row + 1)];
		const line = Buffer.from(raw.subarray(y * (row + 1) + 1, (y + 1) * (row + 1)));
		for (let x = 0; x < row; x++) {
			const [a, b, c] = [x < wide ? 0 : line[x - wide], before[x], x < wide ? 0 : before[x - wide]];
			const [pa, pb, pc] = [Math.abs(b - c), Math.abs(a - c), Math.abs(a + b - 2 * c)];
			line[x] += [0, a, b, (a + b) >> 1, pa <= pb && pa <= pc ? a : pb <= pc ? b : c][how];
		}
		for (let x = 0; x < width; x++) {
			const p = line.subarray(x * wide, (x + 1) * wide);
			data.set(wide < 3 ? [p[0], p[0], p[0], wide === 2 ? p[1] : 255] : [p[0], p[1], p[2], wide === 4 ? p[3] : 255], (y * width + x) * 4);
		}
		before = line;
	}
	return { width, height, data };
};

// An invented mask as a photo shows it, turned to the side: red on the left, blue on the right, a green crown, before a white wall.
// {img, points}
export const maskPhoto = (turn, scale = 18) => {
	const s = sight([turn, 0.1, 0, 4.45 * scale, 5 * scale, Math.log(scale), TALL]);
	const tall = scale * Math.exp(TALL);
	const back = [0, 1, 2].map((i) => s.ways.map((row) => row[i]));
	const on = (v) => back.map((row, i) => (row[0] * v[0] + row[1] * v[1] + row[2] * v[2]) / SIZE[i]);
	const dot = (a, b) => a[0] * b[0] + a[1] * b[1] + a[2] * b[2];
	const d = on([0, 0, -1]);
	const [width, height] = [Math.round(9.4 * scale), Math.round(10.5 * scale)];
	const data = new Uint8ClampedArray(width * height * 4).fill(255);
	for (let y = 0; y < height; y++) {
		for (let x = 0; x < width; x++) {
			const o = on([(x + 0.5 - s.of[3]) / scale, (s.of[4] - y - 0.5) / tall, 20]);
			const b = dot(o, d) / dot(d, d);
			const root = b * b - (dot(o, o) - 1) / dot(d, d);
			if (root <= 0) continue;
			const p = o.map((v, i) => v + d[i] * (-b - Math.sqrt(root)));
			data.set(p[1] > 0.8 ? [0, 160, 0] : p[0] < 0 ? [192, 0, 0] : [0, 0, 192], (y * width + x) * 4);
		}
	}
	const reach = (row) => Math.hypot(...row.map((v, i) => v * SIZE[i]));
	const points = Object.fromEntries(['brow', 'low', 'left', 'right'].map((name) => [name, s.rough(PLACES[name])]));
	points.top = [s.of[3], s.of[4] - reach(s.ways[1]) * tall];
	points.west = [s.of[3] - reach(s.ways[0]) * scale, s.of[4]];
	return { img: { width, height, data }, points };
};
// What it is painted with, and as what
export const MASK_COLORS = { '#ff0000': ['#c00000'], '#0000ff': ['#0000c0'], '#00ff00': ['#00a000'], '#ffffff': ['#ffffff'] };

// An invented face, drawn: {img, left, right (the pupils)}. apart: pixels between the eyes
export const drawnFace = (apart = 60, width = 400, height = 440, at = [width / 2, height * 0.45]) => {
	const data = new Uint8ClampedArray(width * height * 4);
	const near = (x, y, cx, cy, rx, ry) => ((x - cx) / rx) ** 2 + ((y - cy) / ry) ** 2;
	const mix = (a, b, t) => a.map((v, i) => v + (b[i] - v) * Math.min(1, Math.max(0, t)));
	for (let py = 0; py < height; py++) {
		for (let px = 0; px < width; px++) {
			const [x, y] = [(px + 0.5 - at[0]) / apart, (py + 0.5 - at[1]) / apart];      // y down
			let c = mix([70, 110, 160], [40, 70, 110], py / height);
			if (near(x, y, 0, 3.4, 2.6, 1.4) < 1) c = [180, 30, 40];                          // the jersey
			if (Math.abs(x) < 0.55 && y > 1 && y < 2.6) c = [190, 140, 112];                  // the neck
			if (near(x, y, 0, -0.35, 1.28, 1.55) < 1) c = [60, 40, 26];                       // hair
			if (near(x, y, 0, 0.35, 1.1, 1.6) < 1 && y > -0.95) {
				c = mix([232, 180, 146], [196, 140, 110], near(x, y, 0, 0.35, 1.1, 1.6) ** 2);   // the face, darker to its edge
				const s = Math.abs(x);
				if (near(s, y, 0.5, -0.26 + (s - 0.5) * 0.05, 0.27, 0.06) < 1) c = [70, 46, 30];  // brows
				const eye = near(s, y, 0.5, 0, 0.21, 0.085);
				if (eye < 1) c = near(s, y, 0.5, 0, 0.085, 0.085) < 1 ? (near(s, y, 0.5, 0, 0.04, 0.04) < 1 ? [10, 10, 10] : [70, 100, 130]) : [240, 238, 232];
				else if (eye < 1.5) c = [120, 80, 60];
				if (Math.abs(s - 0.11) < 0.03 && y > 0.05 && y < 0.5) c = mix(c, [170, 120, 92], 0.5); // the nose
				if (near(s, y, 0.11, 0.6, 0.06, 0.035) < 1) c = [110, 64, 48];
				if (near(x, y, 0, 0.56, 0.22, 0.12) < 1 && near(s, y, 0.11, 0.6, 0.06, 0.035) >= 1) c = mix(c, [246, 200, 168], 0.5);
				if (near(x, y, 0, 1.08, 0.4, 0.12) < 1) c = Math.abs(y - 1.08) < 0.018 ? [110, 40, 40] : [190, 96, 90];
			}
			if (near(Math.abs(x), y, 1.15, 0.2, 0.13, 0.3) < 1 && near(x, y, 0, 0.35, 1.1, 1.6) >= 1) c = [205, 148, 118];   // ears
			data.set([...c.map(Math.round), 255], (py * width + px) * 4);
		}
	}
	return { img: { width, height, data }, left: [at[0] - apart / 2, at[1]], right: [at[0] + apart / 2, at[1]] };
};

// Files of statistics in the forms of the Hockey Databank and of MoneyPuck, with invented men: {name: text}. Season 1986-87 with three clubs, two
// of the names that the game knows. Man 0 of each team is its best, and so on down.
const LETTERS = 'abcdefghijklmnopqrstuvwxyz';
export const invented = (n) => { const a = LETTERS[n % 26].toUpperCase() + LETTERS[(n * 7 + 3) % 26] + LETTERS[Math.floor(n / 26) % 26]; return [`${a}o`, `${LETTERS[(n * 5) % 26].toUpperCase()}${LETTERS[n % 26]}${LETTERS[Math.floor(n / 26)]}sson`]; };
export const databank = (year = 1986) => {
	const master = [['playerID', 'firstName', 'lastName', 'height', 'weight', 'shootCatch', 'pos', 'birthYear']];
	const scoring = [['playerID', 'year', 'stint', 'tmID', 'lgID', 'pos', 'GP', 'G', 'A', 'Pts', 'PIM', '+/-', 'PPG', 'SHG', 'SOG', 'PostGP', 'PostG', 'PostA', 'PostPIM', 'Post+/-']];
	const goalies = [['playerID', 'year', 'stint', 'tmID', 'lgID', 'GP', 'Min', 'W', 'L', 'T/OL', 'SHO', 'GA', 'SA', 'PostGP', 'PostMin', 'PostW', 'PostL', 'PostT', 'PostSHO', 'PostGA', 'PostSA']];
	const teams = [['year', 'lgID', 'tmID', 'confID', 'divID', 'G', 'W', 'L', 'T', 'Pts', 'GF', 'GA', 'name', 'PPG', 'PPC', 'PKG', 'PKC']];
	['CAL', 'QUE', 'XYZ'].forEach((tm, t) => {
		teams.push([year, 'NHL', tm, 'CC', ['SM', 'AD', 'PT'][t], 80, 40 - t * 9, 30, 10, 90 - t * 18, 320 - t * 40, 260 + t * 30, ['Calgary Flames', 'Quebec Nordiques', 'New York Testers'][t], 80 - t * 10, 300, 60 + t * 9, 300]);
		for (let i = 0; i < 28; i++) {
			const id = `p${t}x${i}`;
			const [first, last] = invented(t * 28 + i);
			const pos = i < 16 ? 'CLR'[i % 3] : i < 25 ? 'D' : 'G';
			master.push([id, first, last, 70 + (i % 6), 175 + ((i * 7) % 50), i % 2 ? 'R' : 'L', pos, year - 20 - (i % 14)]);
			if (pos === 'G') goalies.push([id, year, 1, tm, 'NHL', 50 - (i - 25) * 20, 2900 - (i - 25) * 1200, 25, 18, 7, 28 - i, 150, 1400 - (i - 25) * 620, ...(i === 25 ? [5, 300, 3, 2, '', 1, 12, 140] : Array(8).fill(''))]);
			else scoring.push([id, year, 1, tm, 'NHL', pos, 80 - i, 50 - i * 2, 60 - i * 2, 110 - i * 4, 20 + ((i * 31) % 150), 20 - i, Math.max(0, 15 - i), i % 3, 250 - i * 9, ...(i < 5 ? [5, 2, 1, 4, -2] : Array(5).fill(''))]);
		}
	});
	// traded: most games for the second club, and a man of another league and another year
	scoring.push(['p0x3', year, 2, 'QUE', 'NHL', 'C', 90, 10, 10, 20, 4, 1, 2, 0, 50, '', '', '', '', ''], ['p0x4', year - 1, 1, 'CAL', 'NHL', 'C', 80, 99, 99, 198, 0, 0, 0, 0, 300, '', '', '', '', ''], ['p0x5', year, 1, 'WIN', 'WHA', 'C', 80, 99, 99, 198, 0, 0, 0, 0, 300, '', '', '', '', '']);
	const text = (rows) => `${rows.map((r) => r.map((v) => `"${v}"`).join(',')).join('\n')}\n`;
	return { 'Master.csv': text(master), 'Scoring.csv': text(scoring), 'Goalies.csv': text(goalies), 'Teams.csv': text(teams), 'Coaches.csv': 'coachID,year\nx,1986\n' };
};
export const moneypuck = (year = 2025) => {
	const skaters = [['playerId', 'season', 'name', 'team', 'position', 'situation', 'games_played', 'icetime', 'I_F_goals', 'I_F_primaryAssists', 'I_F_secondaryAssists', 'I_F_shotsOnGoal', 'I_F_penalityMinutes', 'I_F_faceOffsWon', 'faceoffsLost', 'I_F_hits', 'shotsBlockedByPlayer', 'OnIce_F_goals', 'OnIce_A_goals']];
	const nets = [['playerId', 'season', 'name', 'team', 'position', 'situation', 'games_played', 'icetime', 'xGoals', 'goals', 'ongoal']];
	['CGY', 'UTA'].forEach((tm, t) => {
		for (let i = 0; i < 24; i++) {
			const [first, last] = invented(t * 28 + i);
			const row = (when, goals, ice, f, a) => [`${t}0${i}`, year, `${first} ${last}`, tm, i < 15 ? 'CLR'[i % 3] : 'D', when, 82 - i, ice, goals, 20 - Math.min(20, i), 10, 200 - i * 7, i * 3, i % 3 ? 5 : 500 - i * 20, i % 3 ? 20 : 400, (i * 37) % 200, (i * 23) % 150, f, a];
			skaters.push(row('all', 40 - i, 80000, 90, 80), row('5on5', 30 - i, 60000, 50 - i, 40), row('5on4', 5, 9000, 20, 3), row('4on5', 1, 5000, 2, 15), row('other', 4, 3000, 1, 1));
		}
		for (let i = 24; i < 27; i++) nets.push(...['all', '5on5'].map((when) => [`${t}0${i}`, year, invented(t * 28 + i).join(' '), tm, 'G', when, 50 - (i - 24) * 15, 180000, 120, 120 + i, 1400]));
	});
	const text = (rows) => `${rows.map((r) => r.join(',')).join('\n')}\n`;
	return { [`skaters-${year}.csv`]: text(skaters), [`goalies-${year}.csv`]: text(nets) };
};
