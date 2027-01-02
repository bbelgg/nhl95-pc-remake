// Pictures between files and the screen: the browser reads and writes them, the core works on their pixels.


const TYPES = { png: 'image/png', webp: 'image/webp', svg: 'image/svg+xml', jpg: 'image/jpeg', jpeg: 'image/jpeg' };
export const MOST = 4096;              // pixels on a side that the page works on; a larger picture is made smaller
export const typeOf = (name) => TYPES[name.split('.').pop().toLowerCase()];

export const base64 = (bytes) => btoa(Array.from(bytes, (b) => String.fromCharCode(b)).join(''));

// A picture as a canvas, an SVG at least `least` pixels large. null for what is none
export const decode = async (name, bytes, { least = 0, most = MOST } = {}) => {
	const svg = typeOf(name) === TYPES.svg;
	// (as a blob an SVG could not be read back when it has a foreignObject, as Illustrator's files do)
	const url = svg ? `data:${TYPES.svg};base64,${base64(bytes)}` : URL.createObjectURL(new Blob([bytes], { type: typeOf(name) ?? '' }));
	try {
		const img = new Image();
		img.src = url;
		await img.decode();
		let [w, h] = [img.naturalWidth, img.naturalHeight];
		if (!w || !h) return null;
		const long = Math.max(w, h);
		const by = svg ? Math.max(least, Math.min(long, most)) / long : Math.min(1, most / long);
		[w, h] = [Math.max(1, Math.round(w * by)), Math.max(1, Math.round(h * by))];
		const canvas = new OffscreenCanvas(w, h);
		canvas.getContext('2d', { willReadFrequently: true }).drawImage(img, 0, 0, w, h);
		if (svg) canvas.getContext('2d').getImageData(0, 0, 1, 1);       // some browsers let nobody read it even so: then it is none
		return canvas;
	} catch {
		return null;
	} finally {
		if (!svg) URL.revokeObjectURL(url);
	}
};

export const pixels = (canvas) => canvas.getContext('2d').getImageData(0, 0, canvas.width, canvas.height);

// As the bytes of a PNG file; of an image of the core or a canvas
export const encode = async (from, type = 'image/png', quality = 0.9) => {
	let canvas = from;
	if (from.data) {
		canvas = new OffscreenCanvas(from.width, from.height);
		canvas.getContext('2d').putImageData(new ImageData(from.data, from.width, from.height), 0, 0);
	}
	const blob = canvas.convertToBlob ? await canvas.convertToBlob({ type, quality }) : await new Promise((done) => canvas.toBlob(done, type, quality));
	return new Uint8Array(await blob.arrayBuffer());
};

// Pictures of the pack that were decoded already, by their bytes
const seen = new WeakMap();
export const pictureOf = (name, bytes) => {
	if (!seen.has(bytes)) seen.set(bytes, decode(name, bytes, { least: 512, most: 1024 }));
	return seen.get(bytes);
};
