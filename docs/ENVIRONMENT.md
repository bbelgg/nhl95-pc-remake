# Environment variables

Every environment variable the game and the tests read, in one place. They
are developer switches for debugging, scripted screenshots and tests; a plain
`godot --path .` (or the exported app) needs none of them.
`SimCoreTests.env_vars_documented` fails when code reads an `NHL_*` variable
that is missing from this file, so add a row here whenever you add one. It looks at GDScript only: the variables
of the scripts are under Scripts and builds and Web site tools, and nothing checks those.

Values marked "1" are switches: set them to `1` to turn them on.

## Game files

| Variable | Read in | Meaning |
|---|---|---|
| `NHL_GAME_DIR` | autoload/GameFiles.gd | Folder with the original game files. Used when user://settings.cfg names no valid folder; the fallback after it is `assets/original_gamefiles` of the checkout (or of the exported app). |

## Starting a match directly (skips the front end)

Setting `NHL_HOME`, `NHL_AWAY` or `NHL_SCREENSHOT` starts view/Main.tscn
straight away instead of the menus (view/App.gd), unless `NHL_FRONTEND` is set.

| Variable | Read in | Meaning |
|---|---|---|
| `NHL_HOME`, `NHL_AWAY` | view/App.gd, view/Main.gd | Team index (0-based, teams.db order) of the home and away team. |
| `NHL_FRONTEND` | view/App.gd | Any value: keep the front end even when the variables above are set. |
| `NHL_USER1`, `NHL_USER2` | view/Main.gd | Which team each user controls: 0 none, 1 home, 2 away. |
| `NHL_MANUAL_GOALIE` | view/Main.gd, frontend/FrontMenu.gd | `0` turns manual goalie control off (on by default). |
| `NHL_BC_RELEASE` | view/Main.gd, frontend/FrontMenu.gd | `1`: B/C act on release (the alternative pass/shot gesture). |
| `NHL_CURSOR_HOME`, `NHL_CURSOR_AWAY` | view/Main.gd | Player cursor label per side, 0..3 (see `Sim.CURSOR_LABELS`); default name. |
| `NHL_CAMERA` | sim/MatchSettings.gd | Camera preset number; overrides the one saved in user://settings.cfg. |
| `NHL_ANTHEM` | view/Main.gd | `1` plays the anthem before the match, `0` skips it. |
| `NHL_SOUND` | view/Main.gd | Sound device without the front end: `adlib`, `mt32`, `speaker`, `gus` or `none`; anything else is the Sound Blaster. |
| `NHL_FAST_STEPS` | view/Main.gd | Simulate this many steps without drawing before the match is shown. |
| `NHL_HL_HOME`, `NHL_HL_AWAY` | view/Main.gd | Team indexes for the highlight screenshot mode (default 9 and 20). |

## Screenshots and scripted runs

| Variable | Read in | Meaning |
|---|---|---|
| `NHL_SCREENSHOT` | view/Main.gd | Write a PNG of the match to this path and quit. |
| `NHL_SCREENSHOT_STEPS` | view/Main.gd | Steps to simulate before that screenshot. |
| `NHL_SCREENSHOT_MODE` | view/Main.gd | What to capture instead of the ice: `replay`, `savedialog`, `pause`, `pauseedit` or `highlight`. |
| `NHL_UI_SCRIPT` | view/App.gd | Scripted input for front-end screenshots: commands separated by `;` (`wait:`, `click:`, `key:`, `press:`, `shot:`, `simgame:`, `call:`, `scores:`, `type:`, `keys:`, `pick:`, `quit`). The full list is the comment above `App._run_script`. |
| `NHL_AWARDS_PAGE` | frontend/FrontEnd.gd | Awards page shown by the `call:` awards preview (0..10, 11 = summary). |

## Front end

| Variable | Read in | Meaning |
|---|---|---|
| `NHL_SHOW_INTRO` | frontend/IntroScreens.gd | `1` plays the intro (skipped by default). |
| `NHL_INTRO` | frontend/IntroScreens.gd | With `NHL_UI_SCRIPT`: `1` plays the intro (scripted runs start at the desk otherwise). |
| `NHL_HOW_TO_PLAY` | frontend/HowToPlay.gd | With `NHL_UI_SCRIPT`: `1` shows "How to play" before the first match, as a new player sees it (scripted runs skip it). |
| `NHL_OLD_MENU` | frontend/FrontEnd.gd | `1` uses the original menu bar and exit sequence instead of the new front menu. |

## Controls

| Variable | Read in | Meaning |
|---|---|---|
| `NHL_KEY_A`, `NHL_KEY_B`, `NHL_KEY_C` | sim/Controls.gd | One character each: the key for player 1's pass, shot and dump buttons. The letters are not the game's: `NHL_KEY_A` is its B (pass), `NHL_KEY_B` its C (shot), `NHL_KEY_C` its A (dump). |
| `NHL_KEY2_A`, `NHL_KEY2_B`, `NHL_KEY2_C` | sim/Controls.gd | The same for player 2. |

## Audio

| Variable | Read in | Meaning |
|---|---|---|
| `NHL_OPL_SCRIPT` | audio/Opl2.gd | `1` uses the GDScript OPL2 emulator even when the native library (native/opl2) is loaded. |

## Debug output

| Variable | Read in | Meaning |
|---|---|---|
| `NHL_DEBUG_LOOP` | view/Main.gd | Any value: print the match loop state once a second. |
| `NHL_PERF_LOG` | view/PerfLog.gd | `1` prints frame timing every 5 s (frames per second, process and physics milliseconds, share of time spent rendering music). The web build does the same when its address has `?perf`. |
| `NHL_SELFTEST` | view/App.gd | `1` plays a scripted minute (net/DeterminismCheck.gd) at start and prints its digests; the line must be the same on every machine. The web build does the same with `?selftest`. `steps:period_seconds[:dump_step]` plays longer with short periods, prints every digest and, after dump_step, every variable of the match (finding a desync between two machines). `rebounds` plays 36000 steps with a dangerous goalie rebound on nearly every save and prints how many there were with the digest, and a digest of 11700 rebound directions; `rebounds=steps` for another length (web: `?selftest=rebounds`, `?selftest=rebounds=steps`). |
| `NHL_ONLINE` | view/App.gd | An online match without the menus (docs/ONLINE.md): `solo` (a room alone against the computer), `create` (a room for two, its id printed), `join:ID`; `menu`: the menus as always, with the log lines of such a match. The web build takes `?online=`. |
| `NHL_LOBBY_URL` | view/App.gd | The lobby. The desktop game has Online in its menu only when this is set. For `NHL_ONLINE` alone it may be left out (default `ws://127.0.0.1:8765/ws`; on the web the page's own server, or `?lobby=`). |
| `NHL_ONLINE_PERIOD` | view/App.gd | Period length in seconds of a room `NHL_ONLINE` creates. The web build takes `?period=`. |
| `NHL_NO_GLIDE` | view/Glide.gd | `1`: the match moves in whole steps and whole pixels, without the smooth motion between steps. The web build takes `?noglide`. Off anyway for `NHL_SCREENSHOT` and headless runs. |
| `NHL_NO_LIVE` | view/hd/live.gd | `1`: HD shows the older player pictures in place of the live 3D players, which is lighter for slow computers. The web build takes `?nolive`. |
| `NHL_ONLINE_PICK` | view/App.gd | `set:team` (roster set index, team index in that set's database): the team this player picks in a room `NHL_ONLINE` creates or joins; or a whole pick as JSON (`OnlineMatch.pick_from`: also cursor, lock, player, lines); without it the creator's choice for the side stands. The web build takes `?pick=`. |
| `NHL_ONLINE_SETTINGS` | view/App.gd | JSON object merged into the settings of a room `NHL_ONLINE` creates (the keys of `OnlineMatch.DEFAULTS` and `rebound_pcts`), e.g. `{"goalie_envelope":32,"goalie_envelope_depth":8,"goalie_rebounds":1}`. The web build takes `?settings=`. |
| `NHL_ONLINE_BOT` | view/Main.gd | In an online match, a seed: the local player's input is scripted (net/DeterminismCheck.gd) instead of the keyboard, for tests. |
| `NHL_ONLINE_ROLLBACK` | view/App.gd | `0`: an online player waits for the sealed rows (stage 1, its own input a round trip late) instead of predicting and rolling back (docs/ONLINE.md). The web build takes `?norollback`. |
| `NHL_ONLINE_DUMP` | net/OnlineMatch.gd | `1` prints every variable of the match every 60 steps after the end and every minute (`dump <step> ...` lines): diff a player's and the server's logs to find a desync. |
| `NHL_DEBUG_PAUSE` | frontend/BoxScore.gd | Any value: print when a box score page wait falls through. |
| `NHL_DEBUG_INJURY_GAME` | view/Main.gd | `1` forces an injury in the match (to test the injury screens). |
| `NHL_DROP_DEBUG` | sim/Sim.gd | `1` traces the drop-pass gesture to stdout and user://drop_debug.log. |

## Tests (tests/run_tests.gd, tools/test.sh)

| Variable | Meaning |
|---|---|
| `TEST_ONLY` | Run one suite (e.g. `LineEditorTests`) or one test method. `tools/test.sh NAME` sets it. |
| `NHL95_TEST_PACKS` | `real`: the tests play with the roster packs of `private/packs` in place of invented ones. `private/test.sh` sets it. |
| `TEST_TIMEOUT` | tools/test.sh only: seconds before a run is stopped (default 900). |
| `TEST_LOG` | tools/test.sh only: the run's log, instead of tmp/test.log, so that several suites can run side by side. |
| `AI_STATE`, `AI_GROUP` | Run only the AI golden comparison, limited to one state and one group. |
| `RUNS_TRACE`, `RUNS_TRACE_GROUP`, `RUNS_TRACE_SLOT` | Golden tests: compare against a per-step trace file, for one group and entity slot. |
| `LEAGUE_DUMP` | Golden tests: write the simulated league to this path. |

## Scripts and builds

| Variable | Meaning |
|---|---|
| `NHL_GODOT` | tools/find-godot.sh, so every script that runs Godot: the Godot program to use, before `godot` on `PATH` and the apps on a Mac. |
| `JOBS` | tools/build-engine.sh, tools/build-opl2-macos.sh: compile jobs at once. Keep it small: too many have run the development Mac out of memory. |

## Web site tools (tools/web, docs/WEB.md)

| Variable | Meaning |
|---|---|
| `NHL95_WEB_ONLINE` | build-web.sh, deploy.sh: `1` offers Online in the menu, `0` does not. Default: `1` with a site of your own (`NHL95_SITE`), else `0`. |
| `NHL95_WEB_STUN` | build-web.sh: the STUN server (host:port) that tells a browser its public address for "Play a friend", in a version without Online; `none` for no server. Default `stun.l.google.com:19302`. |
| `NHL95_WEB_HD` | deploy.sh: `0` leaves the HD graphics, the team logos and the faces off the site. |
| `NHL95_WEB_QUICK` | build-web.sh: `1` leaves out the compressed copies for the server. |
| `NHL95_HD_FACES` | pack-hd.py: `0` leaves the players' faces and the goalies' masks from photos out of the builds. |
| `NHL95_SITE`, `NHL95_WEB_HOST`, `NHL95_WEB_KEY` | The address of the site, its server and the SSH key. From `private/site.env`, like the next one, `NHL95_ENGINE_DIR` and `LOBBY` (tools/web/site.env.example). |
| `NHL95_LOBBY_FROM`, `NHL95_LOBBY_DIR` | install-lobby.sh: folders on the server, the one to take the lobby program from and the one to make. |
| `NHL95_SITE_ENV` | Another file than `private/site.env`. |
| `NHL95_ENGINE_DIR` | tools/build-engine.sh: the folder with the Godot source, Emscripten and SCons. |
| `CHROME` | The browser tests in tests/web: another Chrome than the installed one. |
| `NGINX` | tests/web/gate.mjs: the nginx program that runs the rules for real; without it they are only read. |
| `LOBBY` | tests/web/online.mjs and direct.mjs: the lobby server's program (docs/ONLINE.md). Default `recomp-net-server` on `PATH`. |
| `WEB` | tests/web/online.mjs, direct.mjs and code.mjs: another build of the page than build/web. |
| `PACK` | tests/web/packs.mjs: the folder of the roster pack it tries with. Default: the first in `private/packs`. tests/web/maker.mjs: a pack to look through as well. tests/web/share.mjs: the pack whose faces go along, in place of invented ones. |
| `HOST_PACK` | tests/web/online.mjs and direct.mjs: the pack the match server runs, instead of this source. |
| `STUN` | tests/web/direct.mjs: the STUN server (host:port) of the `stun` scenario, instead of the site's. |
| `LATE` | tests/web/code.mjs: after how many seconds the reply is pasted in its scenario `late`. Default 35. |
| `MDNS` | tests/web/direct.mjs: `1` leaves local addresses hidden, as in a visitor's Chrome (scenario `plain`). |
