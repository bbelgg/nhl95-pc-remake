// Invented players for a new team, so that a new league can be played at once. The same seed gives the same
// men, and the names are made up so that no real player is meant.

const FIRST = ('Aaron Adrian Alec Anders Arlen Austin Barnaby Beau Bram Brody Caleb Calvin Carter Cedric Clay Colby Corin Dane '
	+ 'Darby Declan Dorian Duncan Easton Elias Emmett Evan Felix Finn Garrett Gideon Grady Hollis Hugo Ivan Jarvis Jonah '
	+ 'Jules Kellan Kieran Lachlan Lars Linus Lowell Magnus Marlon Milo Nash Nolan Oren Otto Perrin Quentin Reid Rhys Rowan '
	+ 'Silas Soren Tate Tobias Warren').split(' ');
const LAST = ('Alderwell Ashcombe Barrowby Bexley Birchall Blackmere Bramwell Brackley Briarton Brookstead Burlock Cadwell '
	+ 'Calderby Carrowick Cattermole Chalcott Clayburn Coldridge Copperton Cragmore Dapplegate Deepford Dunmarrow Eastvale '
	+ 'Elmsworth Fairholt Fallowby Fenwright Fernsby Flintoff Foxcombe Frostwick Gallowind Garthwaite Glenholme Gorseman '
	+ 'Greywater Haddlesey Harrowgate Hawkridge Hazelton Heathcote Hollowell Ingleby Ironmonger Kettleby Kilbracken Larkspur '
	+ 'Ledgerwood Lindmoor Longacre Marrowby Marshbank Mellingham Merriweather Millbrook Mossbury Netherby Nettleship Northolt '
	+ 'Oakhurst Oldacre Pemberly Pikewell Pinnock Quarrington Quillfeather Ravensden Reedton Ridgewell Rookwood Rushmere '
	+ 'Saltonby Sedgewick Silverdale Stanwick Stonebridge Tanfield Thistlewood Thornbury Underwood Varley Wainfleet Wexcombe '
	+ 'Whitlock Wickersham Windlass Wolverton Yarrowby').split(' ');

// mulberry32: small, and the same in every engine
const random = (seed) => {
	let a = seed >>> 0;
	return () => {
		a = (a + 0x6d2b79f5) >>> 0;
		let t = Math.imul(a ^ (a >>> 15), a | 1);
		t ^= t + Math.imul(t ^ (t >>> 7), t | 61);
		return ((t ^ (t >>> 14)) >>> 0) / 4294967296;
	};
};

const pick = (next, list) => list[Math.floor(next() * list.length)];

const name = (next, taken) => {
	const key = (first, last) => `${first} ${last}`.toLowerCase();
	for (let tries = 0; tries < 100; tries++) {
		const first = pick(next, FIRST);
		const last = pick(next, LAST);
		if (!taken.has(key(first, last))) {
			taken.add(key(first, last));
			return { first, last };
		}
	}
	// nearly all are gone: take what is left
	for (const first of FIRST) {
		for (const last of LAST) {
			if (!taken.has(key(first, last))) {
				taken.add(key(first, last));
				return { first, last };
			}
		}
	}
	throw new Error('There are no more names for invented players.');
};

export function inventTeam(seed, taken = new Set()) {
	const next = random(seed);
	// four lines and two extra wings, three pairs, two goalies
	const places = ['L', 'C', 'R', 'L', 'C', 'R', 'L', 'C', 'R', 'L', 'C', 'R', 'L', 'R', 'D', 'D', 'D', 'D', 'D', 'D', 'G', 'G'];
	// two of the first line, and one of the first pair
	const notStar = Math.floor(next() * 3);
	const stars = new Set([...[0, 1, 2].filter((i) => i !== notStar), 14 + Math.floor(next() * 2), 20]);
	// the last third of the forwards and of the defenders, and the second goalie
	const reserve = (i) => (i >= 9 && i < 14) || (i >= 18 && i < 20) || i === 21;

	const numbers = new Set([1, pick(next, [30, 31, 35])]);
	const goalieNumbers = [...numbers];
	const number = () => {
		let n;
		do {
			n = 2 + Math.floor(next() * 98);
		} while (numbers.has(n));
		numbers.add(n);
		return n;
	};

	return places.map((position, i) => {
		let hand;
		if (position === 'L') {
			hand = 'L';
		} else if (position === 'R') {
			hand = next() < 0.8 ? 'R' : 'L';
		} else if (position === 'D') {
			hand = i % 2 ? 'R' : 'L';
		} else {
			hand = next() < (position === 'G' ? 0.85 : 0.65) ? 'L' : 'R';
		}
		return {
			...name(next, taken),
			number: position === 'G' ? goalieNumbers[i - 20] : number(),
			position,
			hand,
			role: stars.has(i) ? 'star' : reserve(i) ? 'reserve' : 'regular',
		};
	});
}

const SKATER = ['weight', 'speed', 'agility', 'shot_power', 'accuracy', 'passing', 'stick_handling', 'checking', 'offense', 'defense',
	'aggressiveness', 'endurance', 'shoot_pass', 'injury', 'faceoffs'];
const GOALIES = ['weight', 'speed', 'agility', 'offense', 'defense', 'glove_left', 'glove_right', 'stick_left', 'stick_right', 'puck_control'];
const LEVEL = { star: 85, regular: 70, reserve: 55 };
// ratings that do not tell how good a man is
const OWN = { weight: 65, aggressiveness: 60, shoot_pass: 55, injury: 60, puck_control: 60 };
// what a position changes
const LEAN = {
	D: { weight: 5, defense: 10, checking: 10, offense: -10, accuracy: -10, faceoffs: -20 },
	C: { passing: 5, faceoffs: 5 },
	L: { faceoffs: -20 },
	R: { faceoffs: -20 },
	G: { weight: 5 },
};

export function inventRatings(player, seed) {
	// each man his own numbers out of one seed
	const who = `${player.first} ${player.last} ${player.number} ${player.position}`;
	let mixed = seed >>> 0;
	for (let i = 0; i < who.length; i++) {
		mixed = Math.imul(mixed ^ who.charCodeAt(i), 0x01000193) >>> 0;
	}
	const next = random(mixed);
	const level = LEVEL[player.role] ?? LEVEL.regular;
	return Object.fromEntries((player.position === 'G' ? GOALIES : SKATER).map((key) => {
		const value = (OWN[key] ?? level) + (LEAN[player.position]?.[key] ?? 0) + 5 * (Math.floor(next() * 5) - 2);
		return [key, Math.min(95, Math.max(40, value))];
	}));
}
