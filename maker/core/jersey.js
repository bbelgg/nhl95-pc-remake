// Jerseys: their colors, how the game sews the stripes, and a first guess from a logo. The patterns are those of
// view/hd/kit.gdshaderinc (signature_stripe, pad_dye), so the drawing on the page shows what the HD graphics do.

export const PARTS = { body: 'Jersey', shoulders: 'Shoulders', sleeves: 'Sleeves', stripe: 'Stripe', stripe2: 'Second stripe', helmet: 'Helmet', pants: 'Pants', socks: 'Socks' };
// what is usually of the same cloth, and changes together
const ALONG = { body: ['shoulders', 'sleeves', 'helmet', 'socks'], stripe: ['stripe2'] };
const DARK = '23252c';          // gloves

// Six hex digits in small letters, or null for what is no color
export const hex = (rules, v) => {
	const s = String(v ?? '').trim().toLowerCase().replace(/^#/, '');
	const c = rules.colors[s] ?? s;
	return /^[0-9a-f]{6}$/.test(c) ? c : null;
};
const rgb = (c) => [0, 2, 4].map((i) => parseInt(c.slice(i, i + 2), 16) / 255);
const toHex = (c) => c.map((v) => Math.max(0, Math.min(255, Math.round(v * 255))).toString(16).padStart(2, '0')).join('');
const light = ([r, g, b]) => 0.2126 * r + 0.7152 * g + 0.0722 * b;       // as Color.get_luminance
const far = (a, b) => Math.hypot(a[0] - b[0], a[1] - b[1], a[2] - b[2]);

export const jerseyOf = (team, side) => team.looks.jerseys.find((j) => j.id === side) ?? null;

// The eight colors of a jersey; what nobody told is as the game has it (_read_kit in rosters/PackBuild.gd)
export const colorsOf = (rules, team, side) => {
	const j = jerseyOf(team, side) ?? {};
	const body = hex(rules, j.body ?? (side === 'home' ? 'white' : 'navy')) ?? 'ffffff';
	const stripe = hex(rules, j.stripe ?? (side === 'home' ? 'navy' : 'white')) ?? 'ffffff';
	const rest = { body, stripe, shoulders: body, sleeves: body, stripe2: stripe, helmet: body, pants: rules.colors.black, socks: body };
	return Object.fromEntries(rules.jersey.map((part) => [part, (j[part] !== undefined && hex(rules, j[part])) || rest[part]]));
};

export const glovesOf = (rules, team, side) => hex(rules, team.looks.gloves) ?? (light(rgb(colorsOf(rules, team, side).pants)) < 0.3 ? colorsOf(rules, team, side).pants : DARK);
export const leatherOf = (rules, team) => hex(rules, team.looks.leather) ?? rules.leather;

// ---- changes ----

// The colors of the classic graphics that a pack brought along follow, and keep the rest, such as the club's crest
const CLOTH = {
	helmet: [[0xbe, 93], [0xbf, 100]], shoulders: [[0xa1, 93], [0xa3, 100]],
	stripe: [[0x96, 100], [0x98, 100], [0xa8, 100], [0xaa, 100], [0xb3, 100], [0xb8, 100], [0xb9, 100], [0xba, 100]],
	sleeves: [[0x90, 86], [0x91, 93], [0x92, 100], [0x93, 52], [0x94, 43], [0x95, 35], [0x99, 52], [0x9a, 43], [0x9b, 35], [0x9c, 100], [0x9d, 93], [0x9e, 86], [0x9f, 100]],
	stripe2: [[0x97, 100], [0xa9, 100], [0xbb, 100], [0xbc, 100], [0xbd, 100]],
	body: [[0xa0, 100], [0xa2, 93], [0xa4, 86], [0xa5, 100], [0xa6, 93], [0xa7, 86], [0xab, 52], [0xac, 43], [0xad, 35], [0xae, 100], [0xaf, 93]],
	pants: [[0xb0, 100], [0xb1, 35], [0xb2, 100], [0xb4, 45]], socks: [[0xb5, 100], [0xb6, 93], [0xb7, 86]],
};
const CHEST = [93, 100, 100, 100, 93];
const RECORD = 0x1c0;

export const dyed = (classic, colors, parts) => {
	let text = '';
	try { text = atob(classic); } catch { /* no colors */ }
	if (text.length !== RECORD) return undefined;
	const out = Uint8Array.from(text, (c) => c.charCodeAt(0));
	const dye = (at, color, hundredths) => { for (let i = 0; i < 3; i++) out[at * 3 + i] = Math.min(63, Math.round(parseInt(color.slice(i * 2, i * 2 + 2), 16) * hundredths / 405)); };
	for (const part of parts) {
		for (const [entry, hundredths] of CLOTH[part]) {
			dye(entry - 0x90, colors[part], hundredths);
			out[0xc0 + entry] = 0x80 + entry - 0x90;
		}
	}
	if (parts.includes('body')) {
		CHEST.forEach((hundredths, i) => {
			dye(48 + i, colors.body, hundredths);
			for (const group of [0xc0, 0xd0, 0xe0, 0xf0]) out[0xc0 + group + i] = 0x80 + 48 + i;
		});
	}
	return btoa(String.fromCharCode(...out));
};

// Jerseys of its own for a team that has none, both of them
export const own = (rules, team) => {
	for (const side of rules.jerseys) if (!jerseyOf(team, side)) team.looks.jerseys.push({ id: side, ...colorsOf(rules, team, side) });
	team.looks.jerseys.sort((a, b) => rules.jerseys.indexOf(a.id) - rules.jerseys.indexOf(b.id));
	team.looks.pattern ??= rules.patterns[0];
	team.looks.pads ??= rules.pads[0];
};

// Several parts of one jersey. What the game would take from another part is written down, so that it stays as it was
export const wear = (rules, team, side, told) => {
	own(rules, team);
	const jersey = jerseyOf(team, side);
	const before = colorsOf(rules, team, side);
	const now = { ...before, ...told };
	Object.assign(jersey, now);
	if (jersey.classic !== undefined) {
		jersey.classic = dyed(jersey.classic, now, rules.jersey.filter((part) => now[part] !== before[part]));
		if (!jersey.classic) delete jersey.classic;
	}
};

// One part. along: others of the same color and the same cloth go with it
export const paint = (rules, team, side, part, color, along = true) => {
	const before = colorsOf(rules, team, side);
	const parts = [part, ...(along ? ALONG[part] ?? [] : []).filter((other) => before[other] === before[part])];
	wear(rules, team, side, Object.fromEntries(parts.map((p) => [p, color])));
};

export const swapSides = (rules, team) => {
	own(rules, team);
	const [a, b] = rules.jerseys.map((side) => jerseyOf(team, side));
	[a.id, b.id] = [b.id, a.id];
	team.looks.jerseys.reverse();
};

// ---- how it looks: colors are [r, g, b] from 0 to 1 ----

const mix = (a, b, t) => [a[0] + (b[0] - a[0]) * t, a[1] + (b[1] - a[1]) * t, a[2] + (b[2] - a[2]) * t];
const smooth = (from, to, x) => { const t = Math.min(1, Math.max(0, (x - from) / (to - from))); return t * t * (3 - 2 * t); };
const WHITE_GOLD = [1, 0.73, 0.14];

// kit: {body, sleeves, stripe, stripe2, pants ... as [r, g, b]}. Where: 'chest', 'arm' or 'sock', x across from 0 to 1, y as in the shader
const stripe = (kit, pattern, base, where, x, y, { away, back }) => {
	const chest = where === 'chest';
	let at = chest ? (y - 1.19) * 6 : where === 'arm' ? (y - 1.46) * 4 : (y - 0.5) * 5;
	const { stripe: trim, stripe2: accent } = kit;
	if (pattern === 'angled') at -= 0.78 * Math.abs(x - 0.5);
	const d = Math.abs(at);
	switch (pattern) {
	case 'canadiens': {
		if (chest && away) {
			const wide = Math.abs(y - 0.5);
			return mix(mix(mix(trim, accent, smooth(0.238, 0.276, wide)), base, smooth(0.314, 0.354, wide)), accent, 1 - smooth(0.38, 0.57, d));
		}
		return mix(mix(trim, accent, smooth(0.61, 0.79, d)), base, smooth(0.98, 1.18, d));
	}
	case 'rangers': {
		const white = away ? accent : kit.body;
		const band = mix(mix(trim, white, smooth(0.32, 0.49, d)), accent, smooth(0.61, 0.77, d));
		if (chest && !away) {
			const seam = y - 0.02 - 0.19 * Math.abs(x - 0.5);
			base = mix(mix(kit.sleeves, trim, smooth(-0.05, 0.01, seam)), white, smooth(0.045, 0.095, seam));
		}
		return mix(band, base, smooth(1.02, 1.22, d));
	}
	case 'skate': {
		let band = mix(mix(mix(kit.pants, accent, smooth(-0.78, -0.6, at)), trim, smooth(-0.1, 0.1, at)), kit.pants, smooth(0.6, 0.78, at));
		if (!chest) band = mix(band, base, smooth(0.99, 1.19, at));
		return mix(base, band, smooth(-1.19, -0.99, at));
	}
	case 'ducks':
	case 'blues': {
		const across = Math.max(-0.83, Math.min(0.83, x - 0.5));
		at += chest ? (back ? -1 : 1) * across * 1.35 : where === 'arm' ? across * 0.73 : 0;
		if (pattern === 'ducks') {
			const band = mix(mix(mix(base, [0.72, 0.76, 0.81], smooth(-1.17, -0.96, at)), accent, smooth(-0.75, -0.56, at)), trim, smooth(0.08, 0.27, at));
			return chest ? band : mix(band, base, smooth(0.98, 1.18, at));
		}
		const blue = away ? kit.body : trim;
		const gold = away ? trim : WHITE_GOLD;
		const band = mix(mix(mix(mix(base, blue, smooth(-1.2, -1, at)), gold, smooth(-0.75, -0.55, at)), blue, smooth(-0.32, -0.13, at)), accent, smooth(0.02, 0.23, at));
		return chest ? band : mix(band, base, smooth(1.02, 1.22, at));
	}
	default: {
		const inner = pattern === 'split' || (pattern === 'cuff' && at > 0) ? accent : pattern === 'double' ? base : trim;
		const outer = pattern === 'edged' || pattern === 'angled' ? accent : trim;
		return mix(mix(inner, outer, smooth(0.35, 0.52, d)), base, smooth(0.85, 1.05, d));
	}
	}
};

// The color at a place of the cloth, for the page's drawing
export const cloth = (rules, team, side) => {
	const kit = Object.fromEntries(Object.entries(colorsOf(rules, team, side)).map(([part, c]) => [part, rgb(c)]));
	const pattern = team.looks.pattern ?? rules.patterns[0];
	const pads = Math.max(0, rules.pads.indexOf(team.looks.pads));
	const leather = rgb(leatherOf(rules, team));
	const away = side === 'away';
	const gloves = rgb(glovesOf(rules, team, side));
	const rail = far(kit.stripe, leather) < 0.47 ? kit.body : kit.stripe;
	const piping = far(kit.stripe2, leather) < 0.42 ? rail : kit.stripe2;
	return {
		kit, gloves, leather,
		chest: (x, y, back) => stripe(kit, pattern, mix(kit.shoulders, kit.body, smooth(-0.04, 0.08, y)), 'chest', x, y, { away, back }),
		arm: (x, y) => stripe(kit, pattern, mix(kit.shoulders, kit.sleeves, smooth(0.82, 0.93, y)), 'arm', x, y, { away }),
		sock: (x, y) => stripe(kit, pattern, kit.socks, 'sock', x, y, { away }),
		pad: (px, py) => {
			const x = px - 0.5;
			const y = py - 0.5;
			const d = [() => Math.abs(Math.abs(x) - 0.35), () => Math.abs(Math.abs(y) - 0.24), () => Math.abs(y + 0.66 * x), () => Math.abs(y - 0.72 * Math.abs(x) + 0.16),
				() => Math.max(0, x + 0.28), () => Math.abs(Math.abs(y + 0.52 * x) - 0.18)][pads]();
			return mix(mix(rail, piping, smooth(0.045, 0.07, d)), leather, smooth(0.09, 0.115, d));
		},
	};
};

// ---- a first guess from the logo ----

// The colors that cover most of a picture (RGBA), the largest first: hex digits. Edges are mixtures and count little
export const mainColors = (data, most = 5) => {
	const bins = new Map();
	let all = 0;
	for (let i = 0; i < data.length; i += 4) {
		if (data[i + 3] < 200) continue;
		const key = (data[i] >> 4) << 8 | (data[i + 1] >> 4) << 4 | data[i + 2] >> 4;
		const bin = bins.get(key) ?? [0, 0, 0, 0];
		bin[0]++;
		for (let k = 0; k < 3; k++) bin[k + 1] += data[i + k];
		bins.set(key, bin);
		all++;
	}
	const found = [];
	for (const [n, r, g, b] of [...bins.values()].sort((a, b) => b[0] - a[0])) {
		const c = [r, g, b].map((v) => v / n / 255);
		const near = found.find((f) => far(f.c, c) < 0.24);
		if (near) near.n += n;
		else found.push({ c, n });
	}
	return found.filter((f) => f.n > all * 0.03).sort((a, b) => b.n - a.n).slice(0, most).map((f) => toHex(f.c));
};

// Both jerseys in the colors of a logo: the strongest one is the cloth of the dark jersey, the light one is white
export const guess = (rules, team, colors) => {
	const { white, black } = rules.colors;
	const strong = (c) => { const v = rgb(c); return Math.max(...v) - Math.min(...v); };
	const real = colors.filter((c) => light(rgb(c)) < 0.8);
	if (!real.length) return false;
	const order = [...real].sort((a, b) => strong(b) * (1 + real.length - real.indexOf(b)) - strong(a) * (1 + real.length - real.indexOf(a)));
	// gold or a pale blue is no cloth for a dark jersey when there is a darker color
	const main = order.find((c) => light(rgb(c)) < 0.35) ?? order[0];
	const second = order.find((c) => c !== main && far(rgb(c), rgb(main)) > 0.3) ?? white;
	const pants = [main, second, ...real].filter((c) => light(rgb(c)) < 0.2).sort((a, b) => light(rgb(a)) - light(rgb(b)))[0] ?? black;
	const pale = (c) => far(rgb(c), rgb(white)) < 0.2;
	wear(rules, team, 'home', { body: white, shoulders: white, sleeves: white, stripe: main, stripe2: pale(second) ? main : second, helmet: white, pants, socks: white });
	wear(rules, team, 'away', { body: main, shoulders: main, sleeves: main, stripe: pale(second) ? white : second, stripe2: white, helmet: main, pants, socks: main });
	return true;
};

// ---- the answer of an assistant ----

const NAMES = { second: 'stripe2', shoulder: 'shoulders', sleeve: 'sleeves' };
const ORDER = ['body', 'shoulders', 'sleeves', 'stripe', 'stripe2', 'helmet', 'pants', 'socks'];

// The JSON of docs/GET-MORE.md#team-colors, with or without the text around it. {team codes that changed, wrong: [mistakes]};
// nothing is changed unless all of it is right.
export const readColors = (rules, pack, text) => {
	const wrong = [];
	let told = null;
	const from = text.indexOf('"') < 0 ? -1 : text.indexOf('{') < text.indexOf('"') && text.indexOf('{') >= 0 ? text.indexOf('{') : text.indexOf('"');
	const body = from < 0 ? '' : text.slice(from, text.lastIndexOf('}') + 1);
	for (const attempt of !body ? [] : [body, `{${body}}`, `{${body.replace(/}\s*\n\s*"/g, '},\n"')}}`]) {
		try { told ??= JSON.parse(attempt); } catch { /* the next way */ }
	}
	if (!told || typeof told !== 'object') return { done: [], wrong: ['There is no JSON in it. It starts with { and ends with }.'] };
	const work = [];
	for (const [code, row] of Object.entries(told)) {
		const team = pack.teams.find((t) => t.code === code.toUpperCase());
		if (!team) { wrong.push(`${code} is no team of this pack`); continue; }
		if (!row || typeof row !== 'object') { wrong.push(`${code}: nothing is told of it`); continue; }
		for (const [key, value] of Object.entries(row)) {
			const where = `${code} ${key}`;
			const color = (v, at) => { const c = hex(rules, v); if (!c) wrong.push(`${at}: ${v} is no color`); return c; };
			const side = { home: 'home', road: 'away', away: 'away' }[key];
			if (side) {
				const colors = {};
				if (Array.isArray(value)) {
					if (value.length !== 8) wrong.push(`${where}: ${value.length} colors, not 8`);
					else ORDER.forEach((part, i) => { colors[part] = color(value[i], where); });
				} else {
					for (const [name, v] of Object.entries(value ?? {})) {
						const part = NAMES[name] ?? name;
						if (ORDER.includes(part)) colors[part] = color(v, `${where} ${name}`);
						else wrong.push(`${where}: ${name} is no part of a jersey`);
					}
				}
				work.push([code, () => wear(rules, team, side, colors)]);
			} else if (key === 'stripe' || key === 'pattern' || key === 'pads') {
				const v = String(value).toLowerCase();
				if (!(key === 'pads' ? rules.pads : [...rules.patterns, ...rules.club_patterns]).includes(v)) wrong.push(`${where}: ${value} is not known`);
				work.push([code, () => { team.looks[key === 'pads' ? 'pads' : 'pattern'] = v; }]);
			} else if (key === 'leather' || key === 'gloves') {
				const c = color(value, where);
				work.push([code, () => { team.looks[key] = c; }]);
			} else wrong.push(`${where} is not known`);
		}
	}
	if (!wrong.length) for (const [, act] of work) act();
	return { done: wrong.length ? [] : [...new Set(work.map(([code]) => code))], wrong };
};
