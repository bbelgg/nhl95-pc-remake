// The size of the picture in the browser build: window.nhl95Screen, driven by view/TruePixels.gd.
// The page loads it before the engine, which draws window.devicePixelRatio pixels for each of the
// page's. A screen with very many of them (5K, Retina) is more than most graphics cards can fill 60
// times a second with the HD graphics: the picture then has at most `most` pixels, and the browser
// makes it as large as the screen.
'use strict';
(function () {
	const own = Object.getOwnPropertyDescriptor(window, 'devicePixelRatio');
	const screen = window.nhl95Screen = { most: 0 }; // 0: all that the screen has
	if (!own || !own.get || !own.configurable) {
		return;
	}
	Object.defineProperty(window, 'devicePixelRatio', {
		configurable: true,
		enumerable: true,
		get() {
			const real = own.get.call(window) || 1;
			const area = window.innerWidth * window.innerHeight;
			return screen.most > 0 && area > 0 ? Math.min(real, Math.sqrt(screen.most / area)) : real;
		},
	});
}());
