// The page of the browser build (shell.html): it loads the engine and starts the game, and says in
// plain words what is wrong when it can't. The game calls
//   nhl95Leave(on)   while on, the browser asks before the tab is closed (a match is being played)
//   nhl95Closed()    the player chose Exit: "The game is closed", with a button to play again
// The words of the page are in #notice; its data-what names the one shown, for tests/web/page.mjs.
'use strict';
(function () {
	const STALL = 20; // seconds without a byte of the download
	const START = 60; // seconds from the last byte to the game's first picture
	const LOCK = 'nhl95'; // the Web Lock and the channel between the tabs

	const game = JSON.parse(document.getElementById('game').textContent);
	const status = document.getElementById('status');
	const progress = document.getElementById('status-progress');
	const notice = document.getElementById('notice');

	let state = 'asking'; // asking, loading, running, failed, closed
	let release = null; // gives the lock back, which is held from before the game starts until its end
	let moved = false; // another tab asked for the game

	// The browser draws no pictures for a tab that is not in front, and the engine stands still with them.
	// It must run to its end there too when another tab takes over (leave).
	const picture = window.requestAnimationFrame.bind(window);
	let hurry = false;
	let next = null;
	let asked = 0;
	window.requestAnimationFrame = function (work) {
		if (hurry) {
			return setTimeout(() => work(performance.now()), 0);
		}
		next = work;
		asked = picture(work);
		return asked;
	};

	function keep(name, value) {
		try {
			if (value !== undefined) {
				localStorage.setItem(name, value);
			}
			return localStorage.getItem(name);
		} catch (err) {
			return null; // storage is off
		}
	}

	// buttons: [what it says, what it does], ...
	function show(what, title, text, buttons, detail) {
		notice.dataset.what = what;
		document.getElementById('notice-title').textContent = title;
		document.getElementById('notice-text').textContent = text;
		document.getElementById('notice-detail').textContent = detail || '';
		document.getElementById('notice-buttons').replaceChildren(...buttons.map(([words, work]) => {
			const button = document.createElement('button');
			button.type = 'button';
			button.textContent = words;
			button.addEventListener('click', work);
			return button;
		}));
		notice.hidden = false;
		const first = notice.querySelector('button');
		if (first) {
			first.focus({ preventScroll: true });
		}
	}

	function hide() {
		notice.hidden = true;
		notice.dataset.what = '';
	}

	function reload() {
		window.nhl95Leave(false);
		location.reload();
	}

	function fail(err) {
		if (state !== 'loading') {
			return;
		}
		console.error(err);
		state = 'failed';
		show('failed', 'The game did not load', 'The download was cut off, or the browser could not start the game. Check your internet connection and reload the page.',
			[['Reload', reload]], String((err && err.message) || err || ''));
	}

	// --- what the game calls -------------------------------------------------------------------

	let leaving = false; // the warning is on
	function warn(event) {
		event.preventDefault();
		event.returnValue = '';
	}
	window.nhl95Leave = function (on) {
		leaving = Boolean(on);
		window.removeEventListener('beforeunload', warn);
		if (leaving) {
			window.addEventListener('beforeunload', warn);
		}
	};

	window.nhl95Closed = function () {
		window.nhl95Leave(false);
		state = 'closed';
		document.documentElement.dataset.running = '';
		status.hidden = true;
		if (document.fullscreenElement) {
			document.exitFullscreen().catch(() => {});
		}
		if (moved) {
			show('moved', 'The game moved to another tab', 'You can close this tab.', [['Use this tab instead', reload]]);
		} else {
			show('closed', 'The game is closed', 'You can close this tab.', [['Play again', reload]]);
		}
	};

	// --- one tab at a time ---------------------------------------------------------------------
	// Every tab has its own copy of the saved games and writes all of it back: with two of them the later
	// one takes away what the other saved. The game runs only in the tab that holds the lock. Another
	// tab may take it over while no match is being played: the engine here then ends as after Exit, which
	// waits for its files to be saved, and only then is the lock given back.

	const tabs = window.BroadcastChannel ? new BroadcastChannel(LOCK) : null;

	function leave() {
		if (state !== 'running') {
			location.reload(); // nothing to save: this tab waits for its turn again
			return;
		}
		moved = true;
		state = 'closed';
		document.documentElement.dataset.running = '';
		hurry = document.hidden;
		window.engine.requestQuit();
		if (hurry && next) {
			cancelAnimationFrame(asked);
			next(performance.now());
		}
	}

	function hold() {
		if (!navigator.locks || !tabs) {
			return Promise.resolve();
		}
		return new Promise((ready) => {
			let mine = null; // the wait for the lock
			let calling = 0;
			let took = false; // this tab asked for the game

			const wait = () => {
				mine = new AbortController();
				navigator.locks.request(LOCK, { signal: mine.signal }, () => {
					clearInterval(calling);
					tabs.onmessage = ({ data }) => {
						const free = state !== 'closed' && !leaving;
						if (data === 'who' && state !== 'closed') { // (the lock comes free by itself then)
							tabs.postMessage(free ? 'free' : 'busy');
						} else if (data === 'leave' && free) {
							leave();
						}
					};
					hide();
					ready();
					return new Promise((done) => {
						release = done;
					});
				}).catch((err) => {
					if (err.name !== 'AbortError') {
						console.warn('No lock:', err);
						ready();
					}
				});
			};

			const say = (free) => {
				const now = took ? 'taking' : free ? 'tab-free' : 'tab';
				if (notice.dataset.what === now) {
					return;
				}
				if (took) {
					show(now, 'One moment', 'The game is closing in the other tab. If this takes long, close that tab.', []);
				} else {
					show(now, 'The game is already open in another tab', free
						? 'Go on there, or play here: the game in the other tab then closes.'
						: 'Go on there. When you close that tab, the game starts here.',
					free ? [['Use this tab instead', () => {
						took = true;
						say();
						tabs.postMessage('leave');
					}]] : []);
				}
			};
			tabs.onmessage = ({ data }) => {
				if (data === 'free' || data === 'busy') {
					took = took && data === 'free'; // a match began there meanwhile
					say(data === 'free');
				} else if (data === 'leave') {
					// a third tab takes it: this one goes behind it in the queue
					mine.abort();
					setTimeout(wait, 1000);
				}
			};
			// A tab that was just closed or reloaded may still have the lock for a moment.
			let calls = 0;
			calling = setInterval(() => {
				tabs.postMessage('who');
				if (++calls === 3 && notice.hidden) {
					say(false); // no answer
				}
			}, 500);
			wait();
		});
	}

	// --- before the download -------------------------------------------------------------------

	function able() {
		const gl = window.WebAssembly && document.createElement('canvas').getContext('webgl2');
		if (gl) {
			gl.getExtension('WEBGL_lose_context')?.loseContext();
			return true;
		}
		show('webgl', 'This browser cannot show the game', 'It needs WebGL 2, which is missing or switched off here. Update the browser, or switch on hardware acceleration (graphics acceleration) in its settings, and reload the page.',
			[['Reload', reload]]);
		return false;
	}

	// A phone or tablet without a keyboard and a controller. A page is not told of a keyboard: a trackpad
	// or a mouse stands for one on an iPad, and a pressed key tells it anywhere.
	function handheld() {
		const pads = navigator.getGamepads ? [...navigator.getGamepads()].filter(Boolean) : [];
		const ipad = /iPad/.test(navigator.userAgent) || (/Macintosh/.test(navigator.userAgent) && navigator.maxTouchPoints > 1);
		if (pads.length > 0 || (ipad && matchMedia('(any-hover: hover)').matches)) {
			return false;
		}
		return ipad || /Android|iPhone|iPod|Mobile/.test(navigator.userAgent);
	}

	function ask() {
		if (!handheld() || keep('nhl95-handheld')) {
			return Promise.resolve();
		}
		return new Promise((go) => {
			const done = () => {
				window.removeEventListener('keydown', done);
				window.removeEventListener('gamepadconnected', done);
				hide();
				go();
			};
			window.addEventListener('keydown', done);
			window.addEventListener('gamepadconnected', done);
			show('handheld', 'This game needs a computer with a keyboard or a controller',
				'It cannot be played by touch. If a keyboard or a controller is connected to this device, press a button on it.',
				[['Continue anyway', () => {
					keep('nhl95-handheld', '1');
					done();
				}]]);
		});
	}

	// Ask the browser not to clear the saved games when the disk fills up. It may say no. Firefox
	// asks the player: once is enough.
	async function persist() {
		const store = navigator.storage;
		if (!store || !store.persist || await store.persisted()) {
			return;
		}
		if (/Firefox/.test(navigator.userAgent)) {
			if (keep('nhl95-persist')) {
				return;
			}
			keep('nhl95-persist', '1');
		}
		await store.persist();
	}

	// --- the download --------------------------------------------------------------------------

	function script(name) {
		return new Promise((done, no) => {
			const tag = document.createElement('script');
			tag.src = name;
			tag.onload = done;
			tag.onerror = () => no(new Error('Failed loading file ' + name));
			document.body.append(tag);
		});
	}

	async function load() {
		state = 'loading';
		let quiet = 0; // seconds since the last byte, while the tab is in front (behind, nothing is told)
		let complete = false;
		const watch = setInterval(() => {
			if (state !== 'loading') {
				clearInterval(watch);
				return;
			}
			quiet = document.hidden ? 0 : quiet + 1;
			// (it may still go on by itself: then the words go away)
			if (!complete && quiet === STALL) {
				show('stalled', 'The download has stopped', 'Nothing has come for 20 seconds. Check your internet connection and reload the page.', [['Reload', reload]]);
			} else if (complete && quiet === START) {
				show('slow', 'The game is not starting', 'It should have started by now. Reload the page to try again.', [['Reload', reload]]);
			}
		}, 1000);
		// The engine's loader does not notice a download that is cut off midway: it is left in a promise
		// that nobody looks at.
		const lost = (event) => fail(event.reason);
		window.addEventListener('unhandledrejection', lost);
		try {
			await script(game.script);
			quiet = 0;
			const missing = Engine.getMissingFeatures({ threads: game.threads });
			if (missing.length > 0) {
				throw new Error(missing.join(', '));
			}
			window.engine = new Engine(game.config); // hd.js uses it too
			await window.engine.startGame({
				onProgress(current, total) {
					quiet = 0;
					complete = total > 0 && current >= total;
					if (total > 0) {
						progress.max = total;
						progress.value = current;
					}
					document.getElementById('status-text').textContent = complete ? 'Starting the game' : 'Loading the game';
					if (state === 'loading') {
						hide();
					}
				},
				onExit() {
					window.nhl95Closed();
					if (release) {
						release();
					}
				},
			});
			if (state !== 'closed') { // (it may have recovered from what looked like the end)
				state = 'running';
				document.documentElement.dataset.running = 'yes'; // packs.js
				status.hidden = true;
				hide();
			}
		} catch (err) {
			fail(err);
		} finally {
			window.removeEventListener('unhandledrejection', lost);
		}
	}

	(async function () {
		if (!able()) {
			return;
		}
		await ask();
		await hold();
		persist().catch(() => {});
		await load();
	}());
}());
