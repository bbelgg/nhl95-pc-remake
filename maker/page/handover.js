// The pack straight into the game beside this page (tools/web/packs.js takes it there), without a file. It waits in the browser's
// own storage, apart from the saved games, which this page never touches.

import { readNames } from '../core/pack.js';

const SHELF = 'nhl95-maker';
const HANDED = '../handed-pack.zip';
const GAME = '../index.html';

let beside = null;
// Is the browser game at the same address?
export const gameBeside = () => (beside ??= (async () => {
	if (!window.caches) return false;
	try {
		return (await fetch('../version.json', { cache: 'no-store' })).ok && (await fetch(GAME, { method: 'HEAD' })).ok;
	} catch {
		return false;
	}
})());

// The teams and players of the sets in that game, which it leaves here when it opens this page
export const namesFromGame = async () => {
	try {
		const answer = await (await caches.open(SHELF)).match(new URL('../set-names.json', location.href));
		return answer ? readNames(new Uint8Array(await answer.arrayBuffer())) : [];
	} catch {
		return [];
	}
};

// The tab has to be opened at the click itself, before the pack is ready, or the browser takes it for an advertisement
export const openGame = () => window.open('', 'nhl95-game');

// 'seen': the game is running and takes it now. 'opened': a tab was opened for it. 'waits': it is there at the next start
export const hand = async (bytes, tab) => {
	const shelf = await caches.open(SHELF);
	await shelf.put(new URL(HANDED, location.href), new Response(new Blob([bytes], { type: 'application/zip' })));
	const channel = new BroadcastChannel(SHELF);
	const seen = await new Promise((done) => {
		channel.onmessage = ({ data }) => data === 'seen' && done(true);
		channel.postMessage('handed');
		setTimeout(() => done(false), 700);
	});
	channel.close();
	if (seen) {
		if (tab && tab.location.href === 'about:blank') tab.close();
		else tab?.focus();
		return 'seen';
	}
	if (!tab) return 'waits';
	tab.location.href = new URL(GAME, location.href).href;
	return 'opened';
};
