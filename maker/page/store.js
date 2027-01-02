// The unfinished pack in the browser's own storage, so that a closed tab loses nothing. What is large (pictures, the
// databases that a pack was opened from) is written only when it has changed.

const open = () => new Promise((done, no) => {
	const ask = indexedDB.open('nhl95-pack-maker', 1);
	ask.onupgradeneeded = () => ask.result.createObjectStore('draft');
	ask.onsuccess = () => done(ask.result);
	ask.onerror = () => no(ask.error);
});

const act = async (mode, work) => {
	const db = await open();
	try {
		return await new Promise((done, no) => {
			const t = db.transaction('draft', mode);
			const got = work(t.objectStore('draft'));
			t.oncomplete = () => done(got);
			t.onerror = t.onabort = () => no(t.error);
		});
	} finally {
		db.close();
	}
};

// This tab. What another one wrote is not what this one remembers of it
const me = `${Date.now()}-${Math.random()}`;
const LOCK = 'nhl95-pack-maker';
let letGo = null;
// Whether no other tab has a pack open. True where the browser cannot tell
export const alone = () => new Promise((done) => {
	if (letGo || !navigator.locks) return done(true);
	navigator.locks.request(LOCK, { ifAvailable: true }, (lock) => {
		done(lock !== null);
		return lock && new Promise((end) => { letGo = end; });
	}).catch(() => done(true));
});
export const leave = () => { letGo?.(); letGo = null; };

let written = { files: null, origin: null };
const same = (a, b) => a && b && a.size === b.size && [...a].every(([name, bytes]) => b.get(name) === bytes);

export const keep = async (pack, place, about) => {
	const { files, origin, ...text } = pack;
	const now = { files: new Map(files), origin };
	const old = written;
	await act('readwrite', (store) => {
		store.get('pack').onsuccess = ({ target }) => {
			const mine = target.result?.by === me;
			store.put({ text: JSON.stringify(text), place, about, by: me }, 'pack');
			if (!mine || !same(old.files, now.files)) store.put(now.files, 'files');
			if (!mine || old.origin !== now.origin) store.put(now.origin, 'origin');
		};
	});
	written = now;
};

// {name, when, changed} of what is there, or null
export const peek = async () => {
	const asked = await act('readonly', (store) => store.get('pack'));
	return asked.result?.about ?? null;
};

export const load = async () => {
	const asked = await act('readonly', (store) => ['pack', 'files', 'origin'].map((key) => store.get(key)));
	const [kept, files, origin] = asked.map((a) => a.result);
	written = { files, origin };
	return { pack: { ...JSON.parse(kept.text), files: new Map(files), origin: origin ?? null }, place: kept.place, about: kept.about };
};
