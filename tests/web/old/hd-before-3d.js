// tools/web/hd.js as it was before the live players, for hd.mjs. Visitors may still have it. Not to be changed.
// The HD graphics download of the browser build: window.nhl95Hd, driven by
// view/hd/HdDownload.gd. The page loads it before the engine starts.
//
// hd/index.json lists the pack's files in parts named by their SHA-256. The parts
// are kept in the browser's cache storage: on disk, apart from the saved games, and
// out of the game's memory. A stopped download goes on with the parts it lacks, and
// a new pack brings only the parts that changed.
'use strict';
(function () {
	const STORE = 'nhl95-hd';
	const WORKERS = 4;
	const TRIES = 4;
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
		zip: 0, // the size of the pack as one file for the desktop game, 0 without it
	};

	const parts = () => {
		const all = new Map();
		for (const file of index.files) {
			for (const [name, size] of file.parts) {
				all.set(name, size);
			}
		}
		return all;
	};

	async function missing(store) {
		const kept = new Set((await store.keys()).map((request) => request.url));
		const wanted = [...parts()].filter(([name]) => !kept.has(at(name)));
		hd.have = hd.total - wanted.reduce((sum, part) => sum + part[1], 0);
		return wanted;
	}

	async function check() {
		if (!window.caches || !window.crypto || !crypto.subtle) {
			hd.state = 'unsupported';
			return;
		}
		const store = await caches.open(STORE);
		let answer = null;
		try {
			answer = await fetch(at('index.json'), { cache: 'no-store' });
		} catch (err) {
			answer = await store.match(at('index.json'));
		}
		if (!answer || !answer.ok) {
			hd.state = 'absent';
			return;
		}
		const copy = answer.clone();
		index = await answer.json();
		if (index.format !== 1) {
			hd.state = 'absent';
			return;
		}
		hd.names = index.files.map((file) => file.path).join('\n');
		hd.zip = index.zip ? index.zip[1] : 0;
		hd.total = [...parts().values()].reduce((sum, size) => sum + size, 0);
		const wanted = await missing(store);
		if (hd.have > 0) {
			await store.put(at('index.json'), copy);
		}
		hd.state = wanted.length === 0 ? 'ready' : (hd.have > 0 ? 'partial' : 'none');
	}

	const hex = (buffer) => [...new Uint8Array(buffer)].map((b) => b.toString(16).padStart(2, '0')).join('');

	async function part(store, name, size, signal) {
		for (let attempt = 1; ; attempt++) {
			try {
				const answer = await fetch(at(name), { cache: 'no-store', signal });
				if (!answer.ok) {
					throw new Error('HTTP ' + answer.status);
				}
				const data = await answer.arrayBuffer();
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
				if (signal.aborted || err.name === 'QuotaExceededError' || attempt === TRIES) {
					throw err;
				}
				await new Promise((resolve) => setTimeout(resolve, 500 * 2 ** attempt));
			}
		}
	}

	hd.start = async function () {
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
			const wanted = await missing(store);
			await store.put(at('index.json'), new Response(JSON.stringify(index)));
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
			// The parts of an older pack.
			const kept = new Set([...parts().keys()].map(at).concat(at('index.json')));
			for (const request of await store.keys()) {
				if (!kept.has(request.url)) {
					await store.delete(request);
				}
			}
			hd.state = 'ready';
		} catch (err) {
			if (stop === mine) { // not paused or removed by the player
				console.warn('HD download stopped:', err);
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
				const data = new Uint8Array(file.size);
				let end = 0;
				for (const [name, size] of file.parts) {
					const kept = await store.match(at(name));
					if (!kept) {
						throw new Error('missing part of ' + file.path);
					}
					data.set(new Uint8Array(await kept.arrayBuffer()), end);
					end += size;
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
