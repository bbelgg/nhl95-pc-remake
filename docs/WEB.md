# Browser build

The game runs in desktop browsers as a single-threaded Godot web export (no
COOP/COEP headers needed). The build packs the original game files and the
generated data, so it is served only locally or on the invite-only site.

## Local

```bash
tools/build-web.sh          # build/web, about 2 minutes
tools/get-face-finder.sh    # once, before it: the league maker then finds faces by itself (18 MB, not in git)
python3 tools/serve-web.py  # http://localhost:8060/  (add ?perf for frame timing in the console)
```

The Web preset exports with a trimmed engine of our own,
`export_templates/custom/web_nothreads_release.zip` (in git; to build it anew run
`tools/build-engine.sh`, about 30 minutes, from the Godot 4.6.3 source with
Emscripten 4.0.11 and SCons in the folder `NHL95_ENGINE_DIR`). Its
options are `tools/web/engine_profile.py`: no physics, navigation, XR
or advanced GUI, and only the GDScript, RegEx, WebP, WebSocket, WebRTC, fallback text
server, FreeType and mbedTLS modules. That makes the engine 23.7 MB instead of
37.7 MB (3.9 MB instead of 6.5 MB with Brotli). It is compiled with `-O2`; on an M2 that measured
no faster than the smallest size. It is built without
deprecated APIs, so the scripts use `Image.create_empty` and
`Color.from_rgba8`, and imported images are stored as PNG. Check a new engine with `?selftest` and `?selftest=rebounds`: the
lines must match the desktop's (`NHL_SELFTEST=1`, `NHL_SELFTEST=rebounds`). The music generator plays with
`playback_type = STREAM`: the web's default (Web Audio samples) cannot carry
an AudioStreamGenerator.

## The page

`tools/web/shell.html` and `shell.js` are the page around the game. They tell the player in words when

- the download has stopped for 20 seconds or has failed (Reload),
- the browser has no WebGL 2,
- the device is a phone or tablet without a keyboard or a controller (Continue anyway),
- the game is open in another tab already,
- the game has been closed with Exit (Play again).

**One tab at a time.** Every tab has its own copy of the saved games and writes all of it back, so two tabs would
take away each other's saves. The game runs in the tab that holds a Web Lock; another one may take it over while no
match is being played.

The game calls two functions of the page: `nhl95Leave(on)`, while a match is on, makes the browser ask before the tab
is closed, and `nhl95Closed()` shows the page's last picture. **No `JavaScriptBridge.eval`:** the site's
Content-Security-Policy forbids it, although it works locally. `tools/check.sh` looks for it.

## HD graphics

`tools/build-web.sh` adds their pictures as `hd/`, and the page fetches them by itself while the menu is there. See [HD graphics](HD.md#in-the-browser). `tools/web/deploy.sh` sends them along; `NHL95_WEB_HD=0` is for a site without them. Before the first deployment with them, run `tools/web/install-site.sh` for the `/hd/` rules, and make room for 20 MB in each of the three kept releases.

A file that did not change keeps its time on the server, and browsers do not fetch it again.

## How smoothly it runs

```bash
node tests/web/perf.mjs                         # a match at 2560x1440 in headless Chrome
node tests/web/perf.mjs --dpr 2                 # a 5K screen
node tests/web/perf.mjs --throttle 3            # a processor three times slower
node tests/web/perf.mjs --free                  # without the limit of 60 pictures a second
```

It prints the pictures a second, how many came late, the milliseconds of the processor and the graphics card, and memory. Close other heavy programs first, and let two builds
take turns a few times (`--web folder`): a busy Mac can halve the numbers. `NHL95_WEB_QUICK=1 tools/build-web.sh` leaves out the compressed copies for the server, for a quick local test.

## The site

The scripts in `tools/web` keep a site on a server of your own: Linux with nginx, certbot (Let's Encrypt), systemd and
`sudo` without a password. It may have other sites, which they leave alone. Which server and
which address is in `private/site.env`. This repository does not have that file:

```bash
git init private && cp tools/web/site.env.example private/site.env
```

Fill it in. Every script here and the browser tests read it, and a variable of the same name comes first
([ENVIRONMENT.md](ENVIRONMENT.md)). `private/` is a git repository of its own ([PACKS.md](PACKS.md#private)); commit the file there, or a release is refused.

A site without online play needs `NHL95_WEB_ONLINE=0` in that file, and no lobby or match server
([ONLINE.md](ONLINE.md#with-or-without)): build with `tools/build-web.sh` and publish with `tools/web/deploy.sh`.
Its menu has **Play a friend** instead, which needs no server of yours ([CODE-PLAY-PLAN.md](CODE-PLAY-PLAN.md)).

`tools/web/nhl95-web.nginx` is the site's configuration, with `@SITE@` where the address goes. Every file is behind
the invite check: an invite link `/join?invite=<token>` sets a year-long
cookie; other visitors get an "invite only" page. Nothing is logged. A second,
readable cookie `nhl95_name` carries the invite's name, the player's first name
online. `/join?invite=<token>&room=<id>` leads on to that online room
([ONLINE.md](ONLINE.md), Invite links).

The invite named `shared` is one link for any number of people (`tools/web/invite.sh add shared`).
It names nobody: it removes a name an earlier link left in the browser, and the game
asks for one the first time Online is opened. Whoever has the link gets
in; `revoke shared` and `add shared` make a new one and shut everybody on the old one out.

```bash
tools/web/install-lobby.sh      # once: NHL 95's own lobby, which the site leads to (RELEASE.md)
tools/web/install-site.sh       # once, or after editing it or nhl95-web.nginx
tools/web/release.sh            # publish a new version: RELEASE.md
tools/web/invite.sh add <name>  # prints the invite link for <name>
tools/web/invite.sh list
tools/web/invite.sh revoke <name>
```

Publishing and going back are in [RELEASE.md](RELEASE.md). The invite's cookie is renewed at each visit.

## Tests in a real browser

They need the local build, Chrome and Node. `online.mjs` and `direct.mjs` also need the lobby server's program
([ONLINE.md](ONLINE.md)).

```bash
node tests/web/page.mjs      # the page's words, closing, one tab at a time
node tests/web/gate.mjs      # who gets in and who does not, by the rules in nhl95-web.nginx
tests/web/site.sh            # the scripts find their settings; nothing is sent
node tests/web/hd.mjs        # the pictures of the HD graphics, also when they get stuck
node tests/web/packs.mjs     # a roster pack: installed, kept, replaced, removed
node tests/web/share.mjs     # a roster pack from one browser straight to another, and one that is cut off. room, codes: with keys in a room, then a match
node tests/web/maker.mjs     # the league maker (maker/); needs no build
node tests/web/handover.mjs  # Try it in the game: from the maker into the game, closed and running
node tests/web/online.mjs    # two pages in one match (desktop: one of them the desktop game)
node tests/web/online.mjs cut  # a connection cut for five seconds, and leaving with Esc
node tests/web/online.mjs pack # a team from the league maker against a player and a match server without the pack
node tests/web/direct.mjs    # direct links and matches
node tests/web/code.mjs      # two browsers that connect by codes, without a lobby (CODE-PLAY-PLAN.md)
```

`direct.mjs stun` asks the live server for addresses, so it runs only when it is named.

## Smooth motion in fullscreen

The match moves 60 times a second in whole pixels of a 384x216 picture. At 2560x1440 one such pixel
is 6.7 screen pixels, and on a 75 Hz screen every fourth step stays up twice as long: the camera
hopped 13, 0, 27, 0, 13 pixels from picture to picture (the drawing itself is cheap at any size,
about 2 ms). `view/Glide.gd` draws the match at the screen's own resolution and shows the moment
between the last two steps. It only reads the match, so online play and the digests do not change;
the picture is about 8 ms older. `?noglide` (or `NHL_NO_GLIDE=1`) shows whole steps as before.
