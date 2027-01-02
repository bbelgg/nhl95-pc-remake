# Architecture

A map of the code for people changing it. The game is a Godot 4 (GDScript)
port of NHL Hockey 95 for DOS, written routine by routine from the
disassembly of HOCKEY.EXE: most functions name the original routine and its
address (`control_player (0x504da)`), and field names follow
`assets/original_gamefiles/STRUCTURES.md` when that file is present.
Gameplay and presentation changes on top of the original (the new menus,
custom leagues, roster sets, camera and gameplay settings) live in the same
files and say so in their comments.

## Layers

```
view/  frontend/  ui/          presentation: Godot nodes, screens, menus, input
  |        |
  v        v
sim/  rosters/                 the match and the league model (no nodes)
  |        |
  v        v
loaders/  audio/  data/  autoload/GameFiles.gd   original files, sound, tables
```

`net/` (online play) stands beside the presentation: it runs `sim/` and is used
by `view/` and `frontend/`.

The arrows are the only allowed direction. `sim/`, `rosters/`, `loaders/`,
`audio/` and `data/` never refer to anything in `frontend/`, `view/` or `ui/`.
`SimCoreTests.layer_boundary_tests` enforces this. That's why match and
gameplay settings live in `sim/MatchSettings.gd`, not in the front end's
`Session`.

## Folders

| Folder | What is in it |
|---|---|
| `autoload/` | `GameFiles`: finds and reads the original game files (user setting, `NHL_GAME_DIR`, then `assets/original_gamefiles`). |
| `net/` | Online play: the lobby, the connection, the authority, prediction and rollback. See below. |
| `loaders/` | Readers for the original formats: SHPI sprite banks, VFN fonts, VIV speech, RefPack, the team/player databases, the HOCKEY.EXE data image, palettes, KMS songs, FM patch banks. `SafeFile` writes everything the player would miss: whole or not at all. `ZipFile` reads zips that come from anywhere. |
| `audio/` | The sound drivers of HOCKEY.EXE: FM (OPL2, in GDScript or the native `native/opl2` GDExtension), Sound Blaster DAC, MT-32, PC speaker, the music sequencer. |
| `data/` | `Tables.gd` over `data/tables.json` and `data/exe_data.bin` (both extracted locally by setup, never committed). |
| `hd/` | The art of the HD graphics and what the 3D players are made of ([hd/README.md](../hd/README.md)). |
| `maker/` | The league maker, a web page of its own ([plan](PACK-MAKER-PLAN.md)): `core/` reads, checks and writes packs and knows nothing of the page, `page/` is what is seen. `sample/`: an invented roster pack to copy ([PACKS.md](PACKS.md#format-2)). Beside the game in the browser build (`tools/build-maker.sh`), not in the game itself. |
| `private/` | Not in this repository: roster packs, logos, faces, goalies' masks ([PACKS.md](PACKS.md)). |
| `sim/` | The match simulation and the league model. See below. |
| `rosters/` | Roster sets: `RosterPacks` reads the packs, `PackBuild` makes the databases of one that has readable files, `PackInstall` brings and removes the player's own, `PackParcel` packs one for another player, `RosterSets` puts them beside NHL 94-95, and `GuestTeam` is one team as text for an online match. Imports (noseweb CSVs, the Roster Tool format), jersey palettes, and `RosterStore` (where the five roster database files are resolved and saved). |
| `ui/` | The EA library's 640x480 frame buffer (`Screen8`), its input queue and menu loop (`Ui`), the original menu records (`Menus`), shared menu input mapping. |
| `frontend/` | Every screen outside the match: the front menu, the original desk menus, leagues, the Central Registry, statistics, line editors, the in-game menus. |
| `view/` | Godot scenes and nodes: `App` (front end or match), `Main` (the match loop and drawing), HUD, pause screen, replay controls. `view/hd/` is the HD look. See below. |
| `native/opl2/` | C++ source of the OPL2 GDExtension; prebuilt libraries in `native/bin/`. |
| `tests/` | The test runner and suites (see Tests). |
| `tools/` | Setup, build and test scripts, extraction tools. |
| `docs/` | This file, [ENVIRONMENT.md](ENVIRONMENT.md) (every environment variable) and plans, such as [PACKS-PLAN.md](PACKS-PLAN.md) (packs made by players). |

## The match (`sim/`)

`Sim` holds the state of one match: 17 `Entity` records (12 players, 2 nets,
the puck, its shadow, the referee), the two `Team` records and the clock.
`Sim.step` runs one 60 Hz step in the order of the original `sim_tick`:
game state, then every entity's AI handler, movement and collisions, then
the camera. What a person holds down (`a_hold`, `bc_active`, `x_ready` ...) is kept per user,
0 or 1 (`Sim.user_of`); how a goalie is played and a side's options are per
team. Two users can be on one team, so never use one index for the other.
`Sim.strength` alone says how many men a team plays with. The routines are split by subject into static classes that take
the `Sim` as their first argument:

| File | Subject |
|---|---|
| `Sim.gd` | State, the step loop, user controls and skating, movement and collisions, camera. |
| `AI.gd` | `AI.dispatch` (one handler per entity state), shared helpers, positional play. |
| `AIPuck.gd` | The puck carrier, chasers, shooting, pass receiving, breakaways. |
| `AIGoalie.gd` | The goalie and the goalie playing the puck. |
| `AIFaceoff.gd` | Faceoffs, the period start, penalty shots. |
| `AIOfficials.gd` | The penalty box and the referee. |
| `PuckLogic.gd` | Everything between puck and players: carrying, pickups, passes, shots, deflections, checks. |
| `GoalieRebound.gd` | The rebound model of the newer goalie (a setting). |
| `Rules.gd` | Clock, stoppages, infractions, faceoff placement, goals, offside, icing. |
| `Lines.gd` | Lines, line changes, fatigue, pulling the goalie. |
| `MatchSetup.gd` | The start of the match and of each period. |
| `MatchSettings.gd` | Gameplay and presentation settings (period length, camera, goalie, shot and pass speed, ...), saved in `user://settings.cfg`. |
| `Ceremonies.gd` | Anthem, goal celebration, three stars, the cup ceremony. |
| `Controls.gd` | Builds the original control byte from Godot input. |
| `Replay*.gd`, `Highlight*.gd` | Instant replay and highlights. |
| `Scoreboard.gd`, `InfoPanel.gd`, `Speech.gd`, `Crowd.gd` | The state behind the HUD, the stoppage panel, the announcer, the crowd. |

`view/Main.gd` owns a `Sim`, feeds it input, steps it and draws it. Nothing
in `sim/` draws. Each step only keeps what the picture needs later
(`_keep_step`); the picture is worked out once for each drawn frame
(`settle_view`), into `view/DrawnScene.gd`. `Main.cover(true)` hides the match
under a front-end screen, and nothing of it is computed then.

## Leagues (`sim/` and `frontend/`)

| File | Subject |
|---|---|
| `sim/League.gd` | A league on disk (its directory of databases), the season, results, statistics, play-offs, saving. |
| `sim/LeagueSetup.gd` | The New League setup model: settings rows, injury modes, `LeagueSetup.SetupRun`. |
| `sim/LeagueSchedule.gd` | The Custom League schedule generator (conferences, divisions, game counts). |
| `sim/Injury.gd`, `sim/Trade.gd`, `sim/Awards.gd` | Injuries, trades, season awards. |
| `frontend/LeagueScreens.gd` | New League, the team grid, Open, the original calendar and League Manager. |
| `frontend/LeagueHub.gd` | The Custom League hub and its pages (settings, schedule, standings, leaders, previews, team page). Reached as `fe.leagues.hub`. |

A match of a league ends in `League.record_match`, whichever screen it was
started from and also when it was a saved one. A league saves all its files
as one set (`SafeFile.write_set`). A saved match (`sim/SaveGame.gd`) keeps
every value of `MatchSettings.snapshot()` and is deleted only when the match
has been played to its end.

## Online play (`net/`)

[ONLINE.md](ONLINE.md) and [P2P.md](P2P.md) tell how it works. The match is
not sent: every machine runs the same `Sim` from the same rows of input, so
nothing on one machine alone may change it. `SimDigest` finds a difference.

| File | Subject |
|---|---|
| `LobbyClient.gd` | Rooms, seats and ready marks; `GAME_VERSION`. |
| `MatchRoute.gd` | Whether a room's match goes through the server or directly. |
| `NetSession.gd`, `DirectSession.gd` over `DirectLink.gd` | A match's connection: the server's relay, or WebRTC between two browsers. `CodeLink.gd` sets the latter up with codes (`LinkCode.gd`) that people pass on, without a lobby, and `CodeRoom.gd` with `CodeRoute.gd` is the room of those two. `CodeExchange.gd` shows the codes on the page's own panel, for `frontend/FriendScreen.gd`, "Play a friend" ([CODE-PLAY-PLAN.md](CODE-PLAY-PLAN.md)). `PackShare.gd` sends a roster pack over the same connection ([ONLINE-PACKS-PLAN.md](ONLINE-PACKS-PLAN.md)). |
| `Wire.gd` | The messages. |
| `Authority.gd` | Seals the rows of input: on the match server, or at the room's creator in a direct match. |
| `NetClient.gd`, `Rollback.gd`, `MatchSnapshot.gd` | A player's side: his own steps at once, corrected when the sealed rows differ. |
| `OnlineMatch.gd` | The setup from the room's settings, and one step of the match, the same everywhere. |
| `DeterminismCheck.gd`, `LinkCheck.gd` | Trials: the same match on two machines, a link without a match. |

A new match setting goes into `MatchSettings.NAMES` (so it is saved and
restored) and into the room's settings if it counts online. A change to the
match or the messages raises `GAME_VERSION`.

## The HD look (`view/hd/`)

[HD.md](HD.md) tells how it is built and installed. It reads the match and
what the classic view chose to show (`game.picture`, a `DrawnScene`), and never
writes to either. A test keeps it off the private members of `Main`.

| File | Subject |
|---|---|
| `HdAssets.gd`, `HdPack.gd`, `HdDownload.gd` | The pictures: where they are, and how a browser gets them. |
| `stage.gd`, `illustrated.gd` | Puts the HD look on `view/Main.gd` once the match-up is known, and updates it for each picture. |
| `live.gd`, `live.gdshader` | The live 3D players. |
| `stance.gd`, `habits.gd`, `hands.gd`, `shots.gd`, `checks.gd`, `fall.gd`, `draw.gd` | How they stand and skate, hold the stick, shoot, check, fall and take a faceoff. |
| `goalie.gd`, `signals.gd` | The goalies, the referee. |
| `bench.gd`, `box.gd`, `presenter.gd`, `cup.gd` | The benches, the penalty boxes, the Cup ceremony. |
| `studio.gd` | The pictures the 3D men are painted in, and what a browser gets less of. |
| `wardrobe.gd`, `styles.gd`, `recipes.gd`, `crests.gd`, `faces.gd`, `masks.gd` | Kits, logos, faces and goalies' masks. |
| `ice.gd`, `goal.gd`, `stands.gd`, `HdArena.gd`, `HdScore.gd` | Ice effects, goals, the crowd, the arena, the scoreboard. |

## The front end (`frontend/`)

`FrontEnd` (a Node created by `view/App.gd`) owns the screen, fonts and
dialogs and creates one object per screen family. Each of those classes
holds `fe`, `scr` (the `Screen8`) and `ui`, and is reached through the
front end:

| Member | Class | Screens |
|---|---|---|
| `fe.games` | `GameScreens` | Team choice, the screens around a game. |
| `fe.stats` | `StatsScreens` | Standings, team and player statistics. |
| `fe.settings` | `SettingsScreens` | The settings dialogs. |
| `fe.leagues` | `LeagueScreens` (+ `.hub`: `LeagueHub`) | League screens. |
| `fe.intro` | `IntroScreens` | Intro and credits. |
| `fe.ingame` | `InGameScreens` | The in-game pause/intermission menu, line editor flow, in-game player and period stats. |

The default menu is `FrontMenu` with `MenuView` (nodes). What the player sees
of it is `LockerRoom` (`menu.locker`, painted by `LockerView`): the hub, the
matchup, the Options pages, the lists and Edit lines, all of them rows made
anew from `FrontMenu`'s settings, teams and saved games. `FrontMenu.run` feeds
it the menu actions; the screens of their own (controllers, the registry,
online ...) are still `FrontMenu.screen`. A new setting goes into `FrontMenu`'s
column and into `LockerRoom.TABS`; its name and help text are in `SettingText`,
which the pause menu uses too. Rows are found by their id, never by their place. The line editor's rules are in
`FrontLineEditor` (`menu.lines_ed`). `FrontMenu`'s three columns (`cols`) are
only that data, changed through `cycle_row`; nothing shows them as columns.
`ControllerProfiles.load_with_pads` gives a newly connected pad its profile.
`NHL_OLD_MENU=1` uses the original desk menu bar instead. It is frozen: new
settings and pages are not added to it.

## Tests

```
tools/test.sh                   # everything (about 6 minutes on an M-series Mac)
tools/test.sh LineEditorTests   # one suite
tools/test.sh _le_nav           # one test method
```

* `tests/run_tests.gd` is the runner. Its `PLAN` lists the suites and their
  entry methods in order. A suite is `tests/suites/<Name>Tests.gd`,
  extending `tests/TestSuite.gd` (shared helpers and fixtures).
* The roster sets besides NHL 94-95 are invented ones here (`tests/StandIns.gd`,
  [PACKS.md](PACKS.md#tests)).
* Every entry starts from the same state: the match settings of a first start and
  a fixed random seed.
* A test reports a problem with `fail("...")`. Known, documented failures
  are listed in `tests/KNOWN_FAILURES.md` and the runner's `KNOWN_FAILURES`.
  They print `KNOWN` and do not fail the run.
* `tools/test.sh` exits non-zero on a failure or on an unexpected script
  error (Godot otherwise reports those without failing). It stops a run
  after 15 minutes or 200 MB of output.
* Every run has an empty `user://` of its own under `tmp/`, removed at the
  end, so the tests never see or change the player's settings and saved
  games. A test that leaves a league or a saved match behind fails the run.
* `tools/check.sh` reads every script with its own language and tests the
  site's invite gate. It needs no game files, so GitHub runs it for each push.
* The browser tests are in `tests/web/` ([WEB.md](WEB.md#tests-in-a-real-browser)).
* Tier 2 golden tests compare against emulator recordings and skip when the
  data is absent. See [tests/GOLDEN_TESTING.md](../tests/GOLDEN_TESTING.md).
* A few tests read source files as text (tripwires that a routing or a
  guard is still there). When you move code, they read both files through
  `_league_screens_source()` / `_frontend_source()` in `TestSuite.gd`.

## Builds

* `tools/build-macos.sh` exports `build/macos/NHL Hockey 95.app` (universal,
  ad-hoc signed) with the preset in `export_presets.cfg`. The app carries
  the local original game files and extracted data, so it is for your own
  use and must not be distributed.
* `tools/build-opl2-macos.sh` rebuilds the native OPL2 library (only needed
  after changing `native/opl2`; it uses at most `JOBS=4` compile jobs).

* `tools/build-web.sh` makes the browser version and `tools/web/build-server.sh`
  the match server's pack. [WEB.md](WEB.md) and [RELEASE.md](RELEASE.md) tell
  how they are tested and published.

## Conventions

* Keep files focused: when a file passes about 2,500 lines, split it by
  subject into a static helper class (for `Sim`-style code) or a helper
  object reached from its owner (for screen code), and keep the original's
  routine names and comments.
* Name the original routine and address in a function's doc comment when
  it ports one.
* Temporary files go in `tmp/` (ignored by git).
