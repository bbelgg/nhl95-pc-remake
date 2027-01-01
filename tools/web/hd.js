// The pictures of the HD graphics in the browser build: window.nhl95Hd, driven by
// view/hd/HdDownload.gd. The page loads it before the engine starts.
//
// hd/index.json lists the files in parts named by their SHA-256, each file with the set it
// belongs to: the shared ones, the faces of NHL 1994-95, the logos and the faces of each roster
// pack (docs/HD.md). The game says which sets it wants, and their parts come in that order and
// by themselves. They are kept in the browser's cache storage: on disk, apart from the saved
// games, and out of the game's memory (shell.js asks the browser not to clear it). A new version brings only the parts that changed.
'use strict';
(function () {
	const STORE = 'nhl95-hd';
	const WORKERS = 4;
	const TRIES = 4;
	const STALL = 20000; // ms without a byte: the part is asked for again
	const AGAIN = [5000, 10000, 20000, 40000, 60000]; // ms until a broken download goes on, longer each time
	const at = (name) => new URL('hd/' + name, document.baseURI.split(/[?#]/)[0]).href;

	let index = null;
	let sets = new Map(); // name -> { files: [path], parts: Map(part -> size), lacks: Set(part) }
	let wanted = []; // the names of the sets that are to come, the first first
	let busy = 0; // workers
	let resting = null; // the timer of the next try, or true until the next visit
	let fails = 0;
	let settled = null; // what was wanted when the list was kept
	const flying = new Map(); // part on its way -> its AbortController

	// What the game reads. state: checking, absent (this site has no pictures), unsupported,
	// ready (the list of them is here)
	const hd = window.nhl95Hd = {
		state: 'checking',
		problem: '', // why nothing comes now: "", network, space
		mounting: '', // busy, done, failed
	};

	// All of a set is kept here. So is one that the site does not have: nothing of it will come.
	hd.here = (set) => !sets.has(set) || sets.get(set).lacks.size === 0;

	// The files of a set, one on a line
	hd.files = (set) => (sets.has(set) ? sets.get(set).files.join('\n') : '');

	// How much of a set is here
	hd.percent = function (set) {
		if (hd.here(set)) {
			return 100;
		}
		const { parts, lacks } = sets.get(set);
		const sum = (names) => [...names].reduce((all, name) => all + parts.get(name), 0);
		return Math.floor(100 * (1 - sum(lacks) / sum(parts.keys())));
	};

	// The sets to fetch, one on a line, the first first. Those that are no longer among them stop.
	hd.want = function (names) {
		wanted = names.split('\n').filter((name) => name !== '');
		for (const [name, mine] of flying) {
			if (!wanted.some((set) => sets.get(set)?.parts.has(name))) {
				mine.abort();
			}
		}
		go();
	};

	// A file of the site. A connection that goes quiet is given up, as one that breaks.
	async function get(name, signal) {
		const mine = new AbortController();
		const stopped = () => mine.abort();
		signal?.addEventListener('abort', stopped);
		let timer = setTimeout(stopped, STALL);
		try {
			signal?.throwIfAborted();
			const answer = await fetch(at(name), { cache: 'no-store', signal: mine.signal });
			if (!answer.ok) {
				const err = new Error('HTTP ' + answer.status);
				err.status = answer.status;
				throw err;
			}
			const chunks = [];
			let size = 0;
			const reader = answer.body.getReader();
			for (;;) {
				const { done, value } = await reader.read();
				if (done) {
					break;
				}
				clearTimeout(timer);
				timer = setTimeout(stopped, STALL);
				chunks.push(value);
				size += value.length;
			}
			const data = new Uint8Array(size);
			let end = 0;
			for (const chunk of chunks) {
				data.set(chunk, end);
				end += chunk.length;
			}
			return data.buffer;
		} catch (err) {
			if (mine.signal.aborted && !signal?.aborted) {
				const late = new Error('no answer for ' + STALL / 1000 + ' s');
				late.stalled = true;
				throw late;
			}
			throw err;
		} finally {
			clearTimeout(timer);
			signal?.removeEventListener('abort', stopped);
		}
	}

	// The list of the site, or the kept one when the site gives none
	async function check() {
		if (!window.caches || !window.crypto || !crypto.subtle || !window.DecompressionStream) {
			hd.state = 'unsupported';
			return;
		}
		const store = await caches.open(STORE);
		let answer = null;
		try {
			answer = new Response(await get('index.json'));
		} catch (err) {
			answer = await store.match(at('index.json'));
		}
		const list = answer ? await answer.json() : null;
		if (!list || list.format !== 3) {
			hd.state = 'absent';
			return;
		}
		index = list;
		await count(store);
		settled = null;
		hd.state = 'ready';
		go();
	}

	// What of each set is here
	async function count(store) {
		const kept = new Set((await store.keys()).map((request) => request.url));
		const found = new Map();
		for (const file of index.files) {
			if (!found.has(file.set)) {
				found.set(file.set, { files: [], parts: new Map(), lacks: new Set() });
			}
			const set = found.get(file.set);
			set.files.push(file.path);
			for (const [name, size] of file.parts) {
				set.parts.set(name, size);
				if (!kept.has(at(name))) {
					set.lacks.add(name);
				}
			}
		}
		sets = found;
	}

	// The next part to fetch: [name, size]
	function next() {
		if (resting !== null || hd.state !== 'ready') {
			return null;
		}
		for (const set of wanted) {
			for (const name of sets.get(set)?.lacks ?? []) {
				if (!flying.has(name)) {
					return [name, sets.get(set).parts.get(name)];
				}
			}
		}
		return null;
	}

	function go() {
		while (busy < WORKERS && next()) {
			work();
		}
		if (busy === 0) {
			settle().catch((err) => console.warn('HD graphics:', err));
		}
	}

	async function work() {
		busy++;
		for (let one = next(); one; one = next()) {
			const [name, size] = one;
			const mine = new AbortController();
			flying.set(name, mine);
			try {
				const store = await caches.open(STORE);
				await part(store, name, size, mine.signal);
				for (const set of sets.values()) {
					set.lacks.delete(name);
				}
				hd.problem = '';
				fails = 0;
			} catch (err) {
				if (!mine.signal.aborted) { // else nobody wants it any more
					rest(err);
				}
			} finally {
				flying.delete(name);
			}
		}
		busy--;
		go();
	}

	async function part(store, name, size, signal) {
		for (let attempt = 1; ; attempt++) {
			try {
				const data = await get(name, signal);
				if (data.byteLength !== size || hex(await crypto.subtle.digest('SHA-256', data)) !== name) {
					throw new Error('damaged part');
				}
				await store.put(at(name), new Response(data));
				return;
			} catch (err) {
				attempt += err.stalled ? 1 : 0; // it took its time already: half as many of these
				if (signal.aborted || err.status === 404 || err.name === 'QuotaExceededError' || attempt >= TRIES) {
					throw err;
				}
				await new Promise((resolve) => setTimeout(resolve, 500 * 2 ** attempt));
			}
		}
	}

	const hex = (buffer) => [...new Uint8Array(buffer)].map((b) => b.toString(16).padStart(2, '0')).join('');

	// Something is in the way: on with it after a while, or on the next visit when the disk is full.
	function rest(err) {
		if (resting !== null) {
			return;
		}
		console.warn('HD download stopped:', err);
		if (err.name === 'QuotaExceededError') {
			hd.problem = 'space';
			resting = true;
			return;
		}
		// A part that is gone: the site has new pictures since this page was opened, so their list is read at once.
		const gone = err.status === 404 && fails === 0;
		hd.problem = gone ? '' : 'network';
		resting = setTimeout(async () => {
			if (err.status === 404) {
				await check().catch((why) => console.warn('HD graphics:', why));
			}
			resting = null;
			go();
		}, gone ? 0 : AGAIN[Math.min(fails, AGAIN.length - 1)]);
		fails++;
	}

	// When all that is wanted is here, this list takes the place of the older one, and the parts that only
	// that one had go. Until then it still counts if the site does not answer.
	async function settle() {
		const now = wanted.join('\n');
		if (now === '' || now === settled || !wanted.every(hd.here)) {
			return;
		}
		settled = now;
		const store = await caches.open(STORE);
		// A full disk refuses it. The parts are here all the same.
		await store.put(at('index.json'), new Response(JSON.stringify(index)));
		const kept = new Set([at('index.json')]);
		for (const set of sets.values()) {
			for (const name of set.parts.keys()) {
				kept.add(at(name));
			}
		}
		for (const request of await store.keys()) {
			if (!kept.has(request.url)) {
				await store.delete(request);
			}
		}
	}

	// Puts files where the game can open them. They take memory until the page is closed.
	hd.mount = async function (folder, names) {
		hd.mounting = 'busy';
		try {
			const store = await caches.open(STORE);
			const these = new Set(names.split('\n'));
			for (const file of index.files.filter((entry) => these.has(entry.path))) {
				let data = new Uint8Array(file.parts.reduce((sum, entry) => sum + entry[1], 0));
				let end = 0;
				for (const [name, size] of file.parts) {
					const kept = await store.match(at(name));
					if (!kept) {
						throw new Error('missing part of ' + file.path);
					}
					data.set(new Uint8Array(await kept.arrayBuffer()), end);
					end += size;
				}
				if (file.gz) {
					const plain = new Blob([data]).stream().pipeThrough(new DecompressionStream('gzip'));
					data = new Uint8Array(await new Response(plain).arrayBuffer());
				}
				engine.copyToFS(folder + '/' + file.path, data.buffer); // of the page's own script
			}
			hd.mounting = 'done';
		} catch (err) {
			console.warn('HD graphics not loaded:', err);
			await count(await caches.open(STORE)).catch(() => {}); // the browser may have cleared some of it
			hd.mounting = 'failed';
			go();
		}
	};

	check().catch((err) => {
		console.warn('HD graphics:', err);
		hd.state = 'absent';
	});
}());
