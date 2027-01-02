// Which picture a team wears where, as view/hd/crests.gd chooses it.

import { colorsOf } from '../core/jersey.js';
import { logosOf } from '../core/pack.js';
import { app } from './app.js';

// How bright a color is, from 0 to 1, as the game counts it
export const bright = (c) => (0.2126 * parseInt(c.slice(0, 2), 16) + 0.7152 * parseInt(c.slice(2, 4), 16) + 0.0722 * parseInt(c.slice(4, 6), 16)) / 255;

// {chest: the picture on the front of this jersey, all: the logos, the best for other uses first}
export const marksOf = (team, side) => {
	const logos = logosOf(app.pack, team);
	const like = bright(colorsOf(app.rules, team, side).body) < 0.35 ? 'dark' : 'light';       // is_dark in view/hd/kit.gd
	const chest = logos[`chest-${like}`] ?? logos.chest ?? logos[like] ?? logos[''] ?? null;
	return { chest, all: [logos[''], logos.light, logos.dark].filter(Boolean) };
};
