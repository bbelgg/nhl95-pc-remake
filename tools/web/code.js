// The panel for the codes of "Play a friend with a code" (docs/CODE-PLAY-PLAN.md): window.nhl95Code, over the game.
// The game cannot read the clipboard, a text field can. The game looks at two values once a frame:
//   given   what the player pasted, '' when nothing; the game empties it
//   left    the player chose Back
'use strict';
(function () {
	const part = (name) => document.getElementById('code' + (name ? '-' + name : ''));
	let ready = false;

	const panel = window.nhl95Code = {
		given: '',
		left: false,
		// code: what to send to the friend, '' for none; ask: the words over the field to paste into, '' for none
		show(title, text, code, ask) {
			prepare();
			part('title').textContent = title;
			part('text').textContent = text;
			part('give').hidden = !code;
			if (part('own').value !== code) {
				part('own').value = code;
				part('copy').textContent = 'Copy the code';
			}
			part('take').hidden = !ask;
			if (part('ask').textContent !== ask) {
				part('ask').textContent = ask;
				part('paste').value = '';
			}
			part('problem').textContent = '';
			const first = code ? part('copy') : ask ? part('paste') : part('back');
			part().hidden = false;
			first.focus({ preventScroll: true });
		},
		// what is wrong with the pasted text
		say(words) {
			part('problem').textContent = words;
			part('paste').select();
		},
		hide() {
			part().hidden = true;
			part('own').value = part('paste').value = panel.given = '';
			panel.left = false;
			document.getElementById('canvas').focus({ preventScroll: true });
		},
	};

	function give() {
		panel.given = part('paste').value.trim();
	}

	async function copy() {
		const own = part('own');
		try {
			await navigator.clipboard.writeText(own.value);
		} catch (err) { // not allowed, or a page without https
			own.select();
			if (!document.execCommand('copy')) {
				part('copy').textContent = 'Select the code and copy it';
				return;
			}
		}
		part('copy').textContent = 'Copied';
	}

	function prepare() {
		if (ready) {
			return;
		}
		ready = true;
		part('copy').addEventListener('click', copy);
		part('own').addEventListener('focus', () => part('own').select());
		part('go').addEventListener('click', give);
		part('paste').addEventListener('paste', () => setTimeout(give)); // (the text is there after the event)
		part('back').addEventListener('click', () => {
			panel.left = true;
		});
		// the keys are the panel's, not the game's
		for (const what of ['keydown', 'keyup', 'keypress', 'paste']) {
			part().addEventListener(what, (event) => {
				event.stopPropagation();
				if (what === 'keydown' && event.key === 'Escape') {
					panel.left = true;
				} else if (what === 'keydown' && event.key === 'Enter' && event.target === part('paste')) {
					event.preventDefault();
					give();
				}
			});
		}
	}
}());
