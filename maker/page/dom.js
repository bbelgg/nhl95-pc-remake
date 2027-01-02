// Elements made by hand: no framework, and never HTML out of a pack's texts.

export const h = (tag, props = {}, ...children) => {
	const el = document.createElement(tag);
	for (const [name, value] of Object.entries(props ?? {})) {
		if (value === undefined || value === null || value === false) continue;
		if (name.startsWith('on')) el.addEventListener(name.slice(2), value);
		else if (name === 'style') for (const [k, v] of Object.entries(value)) el.style.setProperty(k, v);
		else if (name === 'value' || name === 'checked') el[name] = value;
		else el.setAttribute(name, value === true ? '' : value);
	}
	el.append(...children.flat(3).filter((c) => c !== null && c !== undefined && c !== false));
	return el;
};

export const button = (text, onclick, more = {}) => h('button', { type: 'button', onclick, ...more }, text);

// A field of the pack. `at` is its place ("<id of the man or team>:<field>"), by which mistakes are shown at it and the
// keyboard finds it again after the page was drawn anew; read() gives its value, and write(text, field) keeps a new one.
export const field = ({ at, read, write, options, ...more }) => {
	const props = { 'data-at': at, onchange: (e) => write(e.target.value, e.target), ...more };
	const el = options
		? h('select', props, options.map(([value, text]) => h('option', { value }, text)))
		: h('input', { type: 'text', autocomplete: 'off', spellcheck: 'false', ...props });
	el.read = () => String(read() ?? '');
	el.value = el.read();
	// a value that the list does not have, such as a position X
	if (options && el.value !== el.read()) {
		el.prepend(h('option', { value: el.read() }, el.read()));
		el.value = el.read();
	}
	return el;
};

export const labelled = (text, control, hint) => h('label', { class: 'labelled' }, h('span', {}, text), control, hint && h('small', {}, hint));

// The address of a picture of the pack, which the browser makes once
const TYPES = { png: 'image/png', webp: 'image/webp', svg: 'image/svg+xml', jpg: 'image/jpeg' };
const urls = new WeakMap();
export const address = (name, bytes) => {
	if (!urls.has(bytes)) urls.set(bytes, URL.createObjectURL(new Blob([bytes], { type: TYPES[name.split('.').pop()] })));
	return urls.get(bytes);
};

export const size = (bytes) => (bytes < 1e6 ? `${Math.max(1, Math.round(bytes / 1024))} kB` : `${(bytes / 1048576).toFixed(1)} MB`);
export const many = (n, one, more = one + 's') => `${n} ${n === 1 ? one : more}`;
