// The player's own roster packs in the browser build: window.nhl95Packs, driven by rosters/PackInstall.gd.
// The game asks for a file and reads the zip itself. The page only opens the browser's file window and draws
// SVG logos, which the game's engine cannot.
'use strict';
(function () {
	const SIDE = 512; // pixels of a drawn logo
	let field = null;

	// What the league maker (maker/page/handover.js) leaves for the game, in the browser's own storage
	const SHELF = 'nhl95-maker';
	const HANDED = new URL('handed-pack.zip', location.href);
	const NAMES = new URL('set-names.json', location.href);
	const fetchHanded = async () => {
		const answer = window.caches && await (await caches.open(SHELF)).match(HANDED);
		if (!answer) {
			throw new Error('nothing was handed over');
		}
		return answer;
	};
	const look = () => fetchHanded().then(() => {
		packs.handed = true;
		return true;
	}, () => false);

	const packs = window.nhl95Packs = {
		// What came of the file window; the game reads it once a frame and empties it: '' nothing yet, here (the
		// file is where the game asked for it), key (the browser wants a key or a click first), big, file (unreadable)
		state: '',
		painting: '', // busy, done, failed
		handed: false, // the league maker's page has one for the game: take() gets it

		take(path, most) {
			packs.handed = false;
			packs.state = '';
			fetchHanded().then(async (answer) => {
				const bytes = await answer.arrayBuffer();
				if (bytes.byteLength > most) {
					packs.state = 'big';
					return;
				}
				engine.copyToFS(path, bytes);
				packs.state = 'here';
				await (await caches.open(SHELF)).delete(HANDED);
			}).catch((err) => {
				console.warn('Roster pack:', err);
				packs.state = 'file';
			});
		},

		// the league maker, in a tab of its own. names: the teams and players that are here (rosters/SetNames.gd), for new looks
		make(names) {
			if (navigator.userActivation && !navigator.userActivation.isActive) {
				packs.state = 'key_page';
				return;
			}
			window.caches?.open(SHELF).then((shelf) => shelf.put(NAMES, new Response(names, { headers: { 'Content-Type': 'application/json' } }))).catch(() => {});
			window.open('maker/index.html', 'nhl95-maker');
		},

		// path: where the game wants the file; most: the bytes it may have
		pick(path, most) {
			packs.state = '';
			// a controller's button does not count as one: the browser would open nothing and say nothing
			if (navigator.userActivation && !navigator.userActivation.isActive) {
				packs.state = 'key';
				return;
			}
			field?.remove();
			field = document.createElement('input');
			field.type = 'file';
			field.accept = '.zip,application/zip';
			field.id = 'pack-file';
			field.hidden = true;
			field.onchange = async () => {
				const file = field.files[0];
				if (!file) {
					return;
				}
				if (file.size > most) {
					packs.state = 'big';
					return;
				}
				try {
					engine.copyToFS(path, await file.arrayBuffer()); // of the page's own script
					packs.state = 'here';
				} catch (err) {
					console.warn('Roster pack:', err);
					packs.state = 'file';
				}
			};
			document.body.append(field);
			field.click();
		},

		// Draws an SVG into a PNG file of the game. As a picture it can run no script and fetch nothing.
		async paint(svg, path) {
			packs.painting = 'busy';
			try {
				const picture = new Image();
				// (as a blob it could not be read back when it has a foreignObject, as Illustrator's files do)
				picture.src = 'data:image/svg+xml,' + encodeURIComponent(svg);
				await picture.decode();
				// one without a size of its own is as large as its place would be
				const wide = picture.naturalWidth || SIDE;
				const high = picture.naturalHeight || SIDE;
				const k = SIDE / Math.max(wide, high);
				const paper = document.createElement('canvas');
				paper.width = Math.max(1, Math.round(wide * k));
				paper.height = Math.max(1, Math.round(high * k));
				paper.getContext('2d').drawImage(picture, 0, 0, paper.width, paper.height);
				const png = await new Promise((done) => paper.toBlob(done, 'image/png'));
				engine.copyToFS(path, await png.arrayBuffer());
				packs.painting = 'done';
			} catch (err) {
				console.warn('Roster pack:', err);
				packs.painting = 'failed';
			}
		},
	};

	window.name = 'nhl95-game'; // the league maker finds this tab by it
	// one that waits since before the game started, or that comes while it is open here
	look();
	if (window.BroadcastChannel) {
		const maker = new BroadcastChannel(SHELF);
		maker.onmessage = async ({ data }) => {
			if (data === 'handed' && document.documentElement.dataset.running === 'yes' && await look()) {
				maker.postMessage('seen');
			}
		};
	}
}());
