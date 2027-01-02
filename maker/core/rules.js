// The rules of data/pack-rules.json, which the game reads too, in the shapes that the page needs.

export const GOALIE = 'G';

export class Rules {
	constructor(data) {
		Object.assign(this, data);
		// {skater: [[name, its byte in ATT.DB, default, is it a main one]], goalie: ...}
		this.ways = {};
		for (const kind of ['skater', 'goalie']) {
			this.ways[kind] = Object.entries(data.ratings).filter(([, way]) => kind in way).map(([name, way]) => [name, way[kind], way.default, way.core === true]);
		}
	}

	kind(man) {
		return man.position === GOALIE ? 'goalie' : 'skater';
	}

	// [name of the rating...]; main: only those that `overall` stands for
	ratingsOf(kind, main = false) {
		return this.ways[kind].filter((way) => !main || way[3]).map((way) => way[0]);
	}

	defaults(kind) {
		return Object.fromEntries(this.ways[kind].map(([name, , value]) => [name, value]));
	}

	// with those of the playoffs
	countsOf(kind) {
		return ['', this.statistics.playoffs].flatMap((part) => this.statistics[kind].map((name) => part + name));
	}

	isRating(v) {
		return Number.isInteger(v) && v >= this.rating.least && v <= this.rating.most && v % this.rating.step === 0;
	}
}

// How good a man is on the whole: the average of his main ratings
export const overall = (rules, man) => {
	const values = rules.ratingsOf(rules.kind(man), true).map((name) => man.ratings[name]).filter((v) => typeof v === 'number');
	return values.length ? Math.round(values.reduce((a, b) => a + b, 0) / values.length) : 0;
};
