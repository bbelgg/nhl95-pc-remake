// Pictures as {data: RGBA in a Uint8ClampedArray, width, height}, without the browser: cut, made smaller or larger.

export const image = (width, height, data = new Uint8ClampedArray(width * height * 4)) => ({ width, height, data });

export const region = (img, x, y, width, height) => {
	const out = image(width, height);
	for (let row = 0; row < height; row++) {
		const from = ((y + row) * img.width + x) * 4;
		out.data.set(img.data.subarray(from, from + width * 4), row * width * 4);
	}
	return out;
};

// The smallest box around what is not clear: [x, y, width, height]
export const usedBox = (img, least = 1) => {
	let [x0, y0, x1, y1] = [img.width, img.height, -1, -1];
	for (let y = 0, i = 3; y < img.height; y++) {
		for (let x = 0; x < img.width; x++, i += 4) {
			if (img.data[i] < least) continue;
			if (x < x0) x0 = x;
			if (x > x1) x1 = x;
			if (y < y0) y0 = y;
			y1 = y;
		}
	}
	return x1 < 0 ? [0, 0, 0, 0] : [x0, y0, x1 - x0 + 1, y1 - y0 + 1];
};

// How much of each pixel of a row goes into each new one: [[first, weights]...]
const shares = (from, to) => {
	const step = from / to;
	const wide = Math.max(1, step);
	return Array.from({ length: to }, (_, i) => {
		const middle = (i + 0.5) * step;
		const first = Math.max(0, Math.ceil(middle - wide - 0.5));
		const last = Math.min(from - 1, Math.floor(middle + wide - 0.5));
		const weights = [];
		for (let k = first; k <= last; k++) weights.push(Math.max(0, 1 - Math.abs(k + 0.5 - middle) / wide));
		const sum = weights.reduce((a, b) => a + b, 0);
		return [first, weights.map((w) => w / sum)];
	});
};

// Clear pixels do not color their neighbors
export const resized = (img, width, height) => {
	const across = shares(img.width, width);
	const down = shares(img.height, height);
	const rows = new Float32Array(width * img.height * 4);
	for (let y = 0; y < img.height; y++) {
		for (let x = 0; x < width; x++) {
			const [first, weights] = across[x];
			const at = (y * width + x) * 4;
			for (let k = 0; k < weights.length; k++) {
				const i = (y * img.width + first + k) * 4;
				const a = img.data[i + 3] * weights[k];
				rows[at] += img.data[i] * a;
				rows[at + 1] += img.data[i + 1] * a;
				rows[at + 2] += img.data[i + 2] * a;
				rows[at + 3] += a;
			}
		}
	}
	const out = image(width, height);
	for (let y = 0; y < height; y++) {
		const [first, weights] = down[y];
		for (let x = 0; x < width; x++) {
			let [r, g, b, a] = [0, 0, 0, 0];
			for (let k = 0; k < weights.length; k++) {
				const i = ((first + k) * width + x) * 4;
				r += rows[i] * weights[k];
				g += rows[i + 1] * weights[k];
				b += rows[i + 2] * weights[k];
				a += rows[i + 3] * weights[k];
			}
			if (a > 0) out.data.set([r / a, g / a, b / a, a], (y * width + x) * 4);
		}
	}
	return out;
};

// Another picture onto this one, at x, y, where that one is not clear
export const put = (onto, img, x, y) => {
	for (let row = 0; row < img.height; row++) {
		for (let col = 0; col < img.width; col++) {
			const [px, py] = [x + col, y + row];
			const i = (row * img.width + col) * 4;
			if (px < 0 || py < 0 || px >= onto.width || py >= onto.height || !img.data[i + 3]) continue;
			onto.data.set(img.data.subarray(i, i + 4), (py * onto.width + px) * 4);
		}
	}
};
