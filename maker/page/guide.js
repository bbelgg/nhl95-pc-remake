// The guide for players as a page of its own, in its own tab, so that the pack stays open beside it. The text is
// docs/MAKE-A-PACK.md, which tools/build-maker.sh puts here as guide.md.

import { anchor, blocks, pieces } from '../core/guide.js';
import { h } from './dom.js';

const words = (text) => pieces(text).map(({ as, text: said, to }) => (as === 'a' ? h('a', to.startsWith('#') ? { href: to } : { href: to, target: '_blank', rel: 'noopener noreferrer' }, said) : as ? h(as, {}, said) : said));

const draw = (b) => {
	if (b.kind === 'heading') return h(`h${b.level}`, { id: anchor(b.text) }, words(b.text));
	if (b.kind === 'p') return h('p', {}, words(b.text));
	if (b.kind === 'list') return h(b.ordered ? 'ol' : 'ul', {}, b.items.map((i) => h('li', {}, words(i.text), i.under.length > 0 && h('ul', {}, i.under.map((t) => h('li', {}, words(t)))))));
	return h('div', { class: 'wide', tabindex: 0, role: 'region', 'aria-label': b.head.join(', ') }, h('table', {}, h('thead', {}, h('tr', {}, b.head.map((t) => h('th', {}, words(t))))), h('tbody', {}, b.rows.map((r) => h('tr', {}, r.map((t) => h('td', {}, words(t))))))));
};

try {
	const answer = await fetch('guide.md');
	if (!answer.ok) throw new Error(answer.status);
	const all = blocks(await answer.text());
	document.getElementById('parts').append(h('ul', {}, all.filter((b) => b.kind === 'heading' && b.level > 1).map((b) => h('li', { class: b.level > 2 ? 'under' : null }, h('a', { href: `#${anchor(b.text)}` }, b.text)))));
	document.getElementById('main').replaceChildren(...all.map(draw));
	// the browser looked for the part before it was there
	if (location.hash) document.getElementById(decodeURIComponent(location.hash.slice(1)))?.scrollIntoView();
} catch {
	document.getElementById('main').replaceChildren(h('p', {}, 'The guide could not be loaded. Reload the page, or try again a little later.'));
}
