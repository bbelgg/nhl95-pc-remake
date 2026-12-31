// The HD graphics download of the browser build: window.nhl95Hd, driven by
// view/hd/HdDownload.gd. The page loads it before the engine starts.
//
// hd/index.json lists the pack's files in parts named by their SHA-256. The parts
// are kept in the browser's cache storage: on disk, apart from the saved games, and
// out of the game's memory. A stopped download goes on with the parts it lacks, and
// a new pack brings only the parts that changed. The list of the last complete pack
// stays until the new one is complete, so an update is told from a stopped download.
'use strict';
(function () {
	const STORE = 'nhl95-hd';
	const WORKERS = 4;
	const TRIES = 4;
	const STALL = 20000; // ms without a byte: the part is asked for again
	const at = (name) => new URL('hd/' + name, document.baseURI.split(/[?#]/)[0]).href;

	let index = null;
	let stop = null; // the AbortController of a running download

	// What the game reads. state: checking, absent (this site has no pack),
	// unsupported, none, partial, loading, ready
	const hd = window.nhl95Hd = {
		state: 'checking',
		problem: '', // why the last download stopped: "", network, space
		have: 0,
		total: 0,
		names: '', // the files of the pack, one on a line
		mounting: '', // busy, done, failed
		update: 0, // the bytes a newer pack adds to the complete one that is here
		zip: 0, // the size of the pack as one file for the desktop game, 0 without it
	};

	// The bytes of a file of the pack. A connection that goes quiet is given up, as one that breaks.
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
			const reader = answer.body.getReader();
			const got = [];
			for (;;) {
				const { done, value } = await reader.read();
				if (done) {
					return new Uint8Array(await new Blob(got).arrayBuffer());
				}
				got.push(value);
				clearTimeout(timer);
				timer = setTimeout(stopped, STALL);
			}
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

	const parts = () => {
		const all = new Map();
		for (const file of index.files) {
			for (const [name, size] of file.parts) {
				all.set(name, size);
			}
		}
		return all;
	};

	// The kept pack was complete: all parts of its own list are here.
	async function complete(store) {
		const list = await store.match(at('index.json'));
		if (!list) {
			return false;
		}
		const kept = new Set((await store.keys()).map((request) => request.url));
		return (await list.json()).files.every((file) => file.parts.every(([name]) => kept.has(at(name))));
	}

	async function missing(store, signal) {
		const kept = new Set((await store.keys()).map((request) => request.url));
		signal?.throwIfAborted();
		const wanted = [...parts()].filter(([name]) => !kept.has(at(name)));
		hd.have = hd.total - wanted.reduce((sum, part) => sum + part[1], 0);
		return wanted;
	}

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
			// The site does not answer, or it has none now: a complete one here stays.
			if (!err.status || await complete(store)) {
				answer = await store.match(at('index.json'));
			}
		}
		if (!answer) {
			hd.state = 'absent';
			return;
		}
		const copy = answer.clone();
		index = await answer.json();
		if (index.format !== 1 && index.format !== 2) {
			hd.state = 'absent';
			return;
		}
		hd.names = index.files.map((file) => file.path).join('\n');
		hd.zip = index.zip ? index.zip[1] : 0;
		hd.total = [...parts().values()].reduce((sum, size) => sum + size, 0);
		const wanted = await missing(store);
		hd.update = wanted.length > 0 && await complete(store) ? hd.total - hd.have : 0;
		if (hd.have > 0 && hd.update === 0) {
			// A full disk refuses it. The parts are here all the same.
			await store.put(at('index.json'), copy).catch((err) => console.warn('HD graphics:', err));
		}
		hd.state = wanted.length === 0 ? 'ready' : (hd.have > 0 ? 'partial' : 'none');
	}

	const hex = (buffer) => [...new Uint8Array(buffer)].map((b) => b.toString(16).padStart(2, '0')).join('');

	async function part(store, name, size, signal) {
		for (let attempt = 1; ; attempt++) {
			try {
				const data = await get(name, signal);
				if (data.byteLength !== size || hex(await crypto.subtle.digest('SHA-256', data)) !== name) {
					throw new Error('damaged part');
				}
				signal.throwIfAborted();
				await store.put(at(name), new Response(data));
				if (!signal.aborted) { // else the next start counts it
					hd.have += size;
				}
				return;
			} catch (err) {
				err.gone = err.status === 404;
				attempt += err.stalled ? 1 : 0; // it took its time already: half as many of these
				if (signal.aborted || err.gone || err.name === 'QuotaExceededError' || attempt >= TRIES) {
					throw err;
				}
				await new Promise((resolve) => setTimeout(resolve, 500 * 2 ** attempt));
			}
		}
	}

	hd.start = async function (again) {
		if (!['none', 'partial'].includes(hd.state)) {
			return;
		}
		hd.state = 'loading';
		hd.problem = '';
		const mine = stop = new AbortController();
		try {
			// Ask the browser not to clear it when the disk fills up. It may say no.
			if (navigator.storage && navigator.storage.persist) {
				navigator.storage.persist().catch(() => {});
			}
			const store = await caches.open(STORE);
			const wanted = await missing(store, mine.signal);
			mine.signal.throwIfAborted();
			const list = () => store.put(at('index.json'), new Response(JSON.stringify(index)));
			if (hd.update === 0) {
				await list();
			}
			const work = async () => {
				while (wanted.length > 0) {
					mine.signal.throwIfAborted();
					const [name, size] = wanted.shift();
					await part(store, name, size, mine.signal);
				}
			};
			const workers = Array.from({ length: WORKERS }, work);
			try {
				await Promise.all(workers);
			} catch (err) {
				mine.abort(); // one gave up: the others stop too
				await Promise.allSettled(workers);
				throw err;
			}
			// Cache writes can't be aborted. A pause or removal while the last
			// part is being saved must still win, even if a new download started.
			mine.signal.throwIfAborted();
			await list();
			mine.signal.throwIfAborted();
			hd.update = 0;
			// The parts of an older pack.
			const kept = new Set([...parts().keys()].map(at).concat(at('index.json')));
			for (const request of await store.keys()) {
				mine.signal.throwIfAborted();
				if (!kept.has(request.url)) {
					await store.delete(request);
				}
			}
			mine.signal.throwIfAborted();
			stop = null;
			hd.state = 'ready';
		} catch (err) {
			if (stop === mine) { // not paused or removed by the player
				console.warn('HD download stopped:', err);
				if (err.gone && again !== 'again') {
					// The site got a new pack while this page was open: go on with its list.
					stop = null;
					hd.state = 'checking';
					await check().catch(() => {
						hd.state = 'partial';
					});
					await hd.start('again');
					return;
				}
				hd.problem = err.name === 'QuotaExceededError' ? 'space' : 'network';
				hd.state = hd.have > 0 ? 'partial' : 'none';
				stop = null;
			}
		}
	};

	hd.pause = function () {
		if (hd.state === 'loading') {
			hd.state = hd.have > 0 ? 'partial' : 'none';
			stop.abort();
			stop = null;
		}
	};

	hd.remove = async function () {
		if (!['partial', 'loading', 'ready'].includes(hd.state)) {
			return;
		}
		hd.state = 'checking';
		if (stop) {
			stop.abort();
			stop = null;
		}
		await caches.delete(STORE);
		hd.have = 0;
		hd.update = 0;
		hd.problem = '';
		hd.state = 'none';
	};

	// The pack as a file of the player's own. The browser downloads it as usual.
	hd.save = function () {
		const link = document.createElement('a');
		link.href = at(index.zip[0]);
		link.download = index.zip[0];
		link.click();
	};

	// Puts files of the pack where the game can open them. They take memory until the
	// game deletes them.
	hd.mount = async function (folder, names) {
		hd.mounting = 'busy';
		try {
			const store = await caches.open(STORE);
			const wanted = new Set(names.split('\n'));
			for (const file of index.files.filter((entry) => wanted.has(entry.path))) {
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
			hd.mounting = 'failed';
			await check(); // the browser may have cleared some of it
		}
	};

	check().catch((err) => {
		console.warn('HD graphics:', err);
		hd.state = 'absent';
	});
}());
