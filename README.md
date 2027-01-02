# NHL 95 PC Mod

**Classic NHL hockey, rebuilt for modern PC gaming.**

This is a fan-made mod of EA SPORTS NHL Hockey 95 for PC/DOS, bringing the classic game to modern PCs with expanded features and updated systems.

The project aims to preserve the character and gameplay of the original while making it more accessible, customizable, and enjoyable to play today.

## Where it stands

khlsvr created the mod. Since 14 December 2026 this copy of it has been developed further: online play,
a browser version, HD graphics with live 3D players and new menus. The [changelog](CHANGELOG.md) tells what
has changed, and keeps changes to the original game apart from added features.

The browser version with online play is on a private, invite-only site. Its HD graphics are for the
same people only, as they contain team logos and faces that are not ours. Setup makes the HD graphics without these.

**Online play needs a server of your own**, and the menu has Online only when there is one. Its lobby program is
[recomp-net-server](https://github.com/RetroPortingToolKit/recomp-net-server) with changes that are not published yet
([docs/ONLINE.md](docs/ONLINE.md#server-side)). Everything else works without a server.

**You can still play a friend.** The browser version you build has Play a friend in the menu: you send each other a
code in any chat, and your browsers connect straight to each other. To make a code, your browser asks a server of Google's
for your public address. Some networks do not allow such a connection.

## Screenshots

The menus in these pictures are from before 23 December 2026, when they were redesigned. The matches show the
classic graphics.

### Gameplay and camera options

The mod includes three camera options and configurable player indicators.

<table>
<tr>
<td width="50%">
<img src="screenshots/a_match1.png" width="100%" alt="Fixed Width Close camera with active player name indicator">
<p><sub>Fixed Width Close – Active player name indicator</sub></p>
</td>
<td width="50%">
<img src="screenshots/a_match6.png" width="100%" alt="Fixed Width Close camera with active player name indicator, alternate gameplay view">
<p><sub>Original camera – Active player number and position indicator</sub></p>
</td>
</tr>
<tr>
<td width="50%">
<img src="screenshots/a_match3.png" width="100%" alt="Original camera with player names displayed for all players">
<p><sub>Original camera – Player names for all players</sub></p>
</td>
<td width="50%">
<img src="screenshots/a_match4.png" width="100%" alt="Fixed Width Far camera">
<p><sub>Fixed Width Far camera</sub></p>
</td>
</tr>
</table>

### Menus and team management

The redesigned interface supports keyboard and gamepad navigation throughout the game.

<table>
<tr>
<td width="50%">
<img src="screenshots/a_exi1.png" width="100%" alt="Exhibition mode menu">
<p><sub>Exhibition menu</sub></p>
</td>
<td width="50%">
<img src="screenshots/a_ingame1.png" width="100%" alt="In-game menu">
<p><sub>In-game menu</sub></p>
</td>
</tr>
<tr>
<td width="50%">
<img src="screenshots/a_editlines.png" width="100%" alt="NHL94 Genesis-inspired Edit Lines screen">
<p><sub>Edit lines – NHL '94 Genesis-inspired interface</sub></p>
</td>
</tr>
</table>

### Custom leagues and statistics

Custom leagues feature their own management hub, standings, league leaders, and next-match previews.

<table>
<tr>
<td width="50%">
<img src="screenshots/a_league1.png" width="100%" alt="Custom League main screen">
<p><sub>Custom League hub</sub></p>
</td>
<td width="50%">
<img src="screenshots/a_league2.png" width="100%" alt="League leaders screen">
<p><sub>League leaders</sub></p>
</td>
</tr>
<tr>
<td width="50%">
<img src="screenshots/a_league3.png" width="100%" alt="League standings">
<p><sub>League standings</sub></p>
</td>
<td width="50%">
<img src="screenshots/a_league4.png" width="100%" alt="Next match preview">
<p><sub>Next Match Preview</sub></p>
</td>
</tr>
</table>

### Central Registry and player editing

The Central Registry provides tools for managing team rosters, free agents, and individual player attributes.

<table>
<tr>
<td width="50%">
<img src="screenshots/a_central_registry2.png" width="100%" alt="Central Registry overview">
<p><sub>Central Registry – Team rosters and free agents</sub></p>
</td>
<td width="50%">
<img src="screenshots/a_central_registry1.png" width="100%" alt="Player attribute editing">
<p><sub>Player editor – Attributes and player information</sub></p>
</td>
</tr>
</table>

## Features

### Modern controls and interface

The original mouse-oriented menus have been replaced with a redesigned interface intended for keyboard and gamepad use.

- Navigate menus, dialogs, team selection, and management screens without a mouse.
- Configure keyboard and gamepad controls through individual controller profiles.
- Assign physical gamepads to profiles, with controller recognition after reconnecting.
- Customize gameplay buttons and directional controls.
- Play with two human-controlled teams.
- Consistent keyboard and gamepad navigation throughout exhibition games, league management, and in-game menus.

### Improved hockey gameplay

A number of gameplay systems have been expanded and refined while retaining the original hockey mechanics.

- **Manual goalie control:** Take direct control of your goalie.
- **Position lock:** Lock control to the goalie, any other skating position, or a particular player instead of automatically switching between skaters.
- **Improved passing:** Optional additional passing mechanics, including adjustable pass speed, directional drop passes, and release-timed puck actions.
- **Improved shooting:** Optional release-timed shots, fake shots, configurable shot power, and one-timer actions for loose pucks.
- **Line changes:** Choose between no line changes, automatic line changes, and manual line changes.
- **Team size:** Configure the number of skaters participating on each side.
- **Injuries:** Configure injury behaviour and probability. With the Varied injury option, any fall can potentially result in an injury.

#### A new approach to scoring and goalie rebounds

In the classic console NHL '92–'94 games, as well as NHL '95 PC (DOS), one of the established scoring metas revolves around exploiting the goalie's limited save envelope. A shot or pass-shot that reaches the goal outside this envelope can result in a goal without the goalie being able to make a save.

Some familiar examples include cutting towards the crease from the corner and releasing a wind-up shot before the goalie can cover the far post; skating to the high slot with a player who has good shot accuracy and power and taking a slapshot towards the far corner; or performing a breakaway deke at the right moment to create an opening. There are several other variations of these techniques.

The mod introduces optional goalie coverage settings that can enlarge the goalie's save envelope, reducing the effectiveness of these established scoring techniques.

To compensate for the increased goalie coverage, a new rebound system has also been introduced. Dangerous shots can produce controlled rebounds in different directions, with varying speeds and trajectories. Some of these rebounds can result in goals, creating new scoring opportunities even against goalies with greatly increased coverage.

**Custom goalie rebounds**

The custom rebound system can be enabled through the Goalie Rebounds setting. When set to `Custom`, `Random`, or `Random ?`, shots and goalbound pass-shots are evaluated using additional calculations.

These calculations consider the time between the shot release and the puck reaching the goalie. The result determines whether the attempt enters the new *dangerous shot* path.

If an attempt is classified as dangerous, the custom rebound calculations determine its outcome. Otherwise, the original game mechanics determine what happens when the puck reaches the goalie.

The following settings control the probability of entering the dangerous-shot path:

| Setting | Range | Description |
|---|---|---|
| **Blue Line** | 0–100% | Sets the base probability at the furthest distance from which a shot can enter the dangerous-shot path. This corresponds to the blue-line area near the boards. |
| **Goal Crease** | 0–100% | Sets the base probability for a shot taken from the goal crease. This value should generally be higher than the Blue Line value. Probabilities between the two distances are linearly interpolated. |
| **Traffic Bonus Per Plr** | 0–100% | Adds to the base probability for each eligible player positioned between the shooter and the goal, measured along a straight line. Players must be sufficiently close to this line (exactly within 40 pixels). |
| **Shot Accuracy Bonus** | 0–100% | Adds a bonus based on the shot accuracy attribute of the shooter. Higher shot accuracy results in a bonus closer to the configured maximum. |
| **Shot Velocity Bonus** | 0–100% | Adds a bonus based on the shot or pass-shot velocity at the moment of release. Higher velocity results in a bonus closer to the configured maximum. |
| **Goalie Skill Rebound Bonus** | 0–100% | Reduces the probability of entering the dangerous-shot path, based on the goalie's attributes. The configured value determines the maximum deduction from the probability after it has been clamped to 100%. |

The goalie skill bonus is calculated using a weighted combination of the following attributes:

- Puck Control: 30%
- Glove High: 15%
- Glove Low: 10%
- Glove Right: 10%
- Stick Left: 10%
- Stick Right: 10%
- Agility: 10%
- Defensive Ability: 5%

Together, these attributes determine how much the goalie's skills can reduce the dangerous-shot probability.

Once an attempt enters the dangerous-shot path, the system determines the rebound outcome using three distribution settings:

| Setting | Range | Description |
|---|---|---|
| **Cornerward Rbd** | 0–100% | Determines the probability of a rebound towards the nearer corner. The puck is deflected at a varying angle, velocity, and height. |
| **Rinkward Rbd** | 0–100% | Determines the probability of a rebound towards centre ice. The puck is deflected at a varying angle, velocity, and height. |
| **Goalward Rbd** | 0–100% | Determines the probability of a rebound towards the goal. The puck travels at a varying velocity and height, and will almost always end up in the net. |

The three rebound distribution values always total 100%.

**Goalie coverage**

Goalie coverage can be configured independently using three options:

- **Original:** Retains the original game's goalie save envelope.
- **Bigger:** Enlarges the goalie's save envelope, allowing it to cover a larger portion of the goal.
- **Exaggerated:** Expands the save envelope to cover practically the entire goal.

With Exaggerated coverage, scoring through conventional shots becomes almost impossible. However, when Custom or Random goalie rebounds are enabled, an outcome resolving to a goalward rebound can still produce a goal.

### Match presentation and camera

- Widescreen-friendly presentation, allowing more of the rink to be visible.
- Multiple camera options, including Original, Fixed Width Close, and Fixed Width Far.
- Full match scoreboard and player information.
- Optional player name indicators, alongside the default number and position indicators.
- When line changes are enabled, choose your starting line during the pre-game show instead of waiting until after it.
- Non-NHL home teams receive a starting lineup presentation instead of the national anthem during the pre-game ceremony.
- Skip goal celebrations and the Three Stars presentation on demand.
- Automatically skip the end-of-period Out of Town presentation, with the option to enable or disable this behaviour through the in-game menu.
- In-game player and period statistics.

### Exhibition games

Exhibition mode provides a flexible way to play individual matches.

- Select teams independently for both sides.
- Use different roster sets for the home and away teams.
- Configure human or computer-controlled teams.
- Customize team sizes, gameplay settings, and player control.
- Edit lines and substitutions before and during matches through an NHL '94 Genesis-inspired line editor.
- Save and load games.

### Custom leagues and seasons

Create and manage your own hockey competitions.

- Select participating teams and configure conferences and divisions.
- Generate balanced league schedules.
- Configure conference, division, and cross-conference games.
- Customize season and period lengths.
- Choose how many teams advance to the playoffs.
- Automatically simulate games between computer-controlled teams.
- Varied-length injury system with different injury reasons.
- Play your own team's fixtures and follow the rest of the league.
- Track standings, schedules, results, and season progress.
- Review match reports from both human- and computer-controlled games.
- View next-match previews for human-controlled games.
- Continue saved seasons.

### Playoffs

Custom leagues include a complete playoff system.

- Automatic playoff qualification and seeding.
- Configurable playoff advancement.
- Best-of-series playoff rounds.
- Playoff brackets and series tracking.
- Automatic simulation of games not played by human-controlled teams.
- Progression through the rounds until a champion is determined.
- Playoff statistics and individual game records.

### Statistics and records

Follow individual and team performance throughout matches and seasons.

- Match and period statistics.
- Individual player statistics.
- Team statistics and standings.
- League leaders and scoring tables.
- Top scorers and penalty leaders.
- Plus/minus and shooting percentages.
- Goalie statistics.
- Individual game summaries and historical results.
- Season awards and championship records.

### Rosters and leagues

The mod supports multiple roster sets, allowing players to experience different hockey eras and competitions.

The game has the original NHL roster data (1994–95), read from your own game files. Other sets are packs that are
installed separately, under Extras > Roster packs ([docs/PACKS.md](docs/PACKS.md)). There are four so far, and none of them is in this repository:

- NHL 26–27.
- International 26–27 (seven national teams).
- SM-Liiga 1992–93.
- SM-Liiga 2026–27.

Roster sets include their corresponding team information and visual team colours. Different roster sets can be used independently in the same exhibition match.

### Central Registry and roster management

The Central Registry provides extensive control over team databases and player rosters.

- Browse team rosters and free agents.
- Search for players.
- Edit player names, positions, jersey numbers, and attributes.
- Create new skaters and goalies.
- Move players between teams and the free-agent pool.
- Delete free agents.
- Transfer players between teams.
- Edit team lines and roster composition.
- Save modified databases for future use.
- Load and manage different roster databases.

The Original database can be viewed without modification, while Current databases support editing and saving.

### Team and player management

Additional management features include:

- Edit team lines and player combinations.
- Save and reuse line presets.
- Manage substitutions and dressed players.

## Controls

The game supports both keyboard and gamepad controls. Controller profiles allow individual bindings to be configured and saved.

The original three-button hockey control scheme is retained, with an additional X action:

| What it does | Button of the original | Starting key |
|---|---|---|
| Skate | | Arrow keys |
| Pass, switch player | B | X |
| Shoot, body check | C | C |
| Dump the puck, hook | A | Z |
| Shoot, get ready for a one-timer | X (added) | V |

The starting keys belong to Controller 1 until any controller profile is set up. The game shows them before the first match, and under Extras > How to play. Controllers changes them: a key that is in use already can be swapped, and Reset to defaults brings the starting keys back.

These keys work during a match and cannot be changed:

| Key | What it does | Online |
|---|---|---|
| Esc | Pause menu; online it asks whether to leave | Yes |
| R | Instant replay | No |
| F1 to F4 | Lines 1 to 4 (F5 to F8 for the second player) | Yes, F1 to F4 |
| F9 | Pulls the goalie or puts him back (F10 for the second player) | Yes, F9 |
| Tab | Shows every player's number | Yes |
| S, M | Sound effects, organ music on and off | Yes |
| G | HD or classic graphics | Yes, if the match began in HD |

A match that is not online pauses by itself when you go to another window or browser tab.

A controller Godot knows plays without any setup: the left stick or the D-pad skates, and on a PlayStation pad Cross is B, Circle is C, Square is A and Triangle is X (on an Xbox pad A, B, X and Y, by the same places). It gets a profile of its own under Controllers (in the main menu and in the pause menu), where the buttons can be changed. The controller that starts a game plays in it. When only one person plays, any connected controller and the keyboard move their player; for two, each controller is slid to its side on Play a game. A player whose controller is not connected plays with the keyboard (their own keys, else the starting keys above), and with the controller as soon as it is plugged in, also in the middle of a match.

In the menus the arrow keys, Enter and Esc always work, and so does any controller Godot knows, without setting it up: the bottom button (Cross, A) selects, the right one (Circle, B) goes back, left and right change a value, the shoulder buttons change the page of Options and Start (Options) starts the match. The bar at the bottom of the screen names the keys of the device you used last.

When X is pressed while carrying the puck, it performs the shooting action. When pressed without the puck, the player assumes a one-timer-ready position for a couple of seconds. If the player receives or encounters the puck during this period, they will attempt a one-timer.

## Original game data

The mod uses data from the original commercial game for its graphics, rosters, team colours, music, speech, and other presentation elements. It also reads two data files that are extracted from the game's own `HOCKEY.EXE`.

Original commercial game files are **not included** with this repository. To set up the mod, you must supply your own legally obtained copy of **NHL Hockey 95 (PC/DOS)**, either as the original CD/ISO image or an installed game directory.

The setup script copies the required files and generates the extracted game data locally. It can also optionally extract the original Image Gallery artwork from your copy. This repository contains no original game files.

See [PROVENANCE.md](PROVENANCE.md) for detailed information about asset origins, attribution, and licensing.

See **[SETUP.md](SETUP.md)** for the full, step-by-step setup guide.

Quick start:

```sh
# Linux and macOS (verified) — python3 3.8+:
./setup.sh --iso /path/to/NHL95.iso        # or --dir /path/to/installed/game

# Windows (PowerShell, python3 3.8+):
.\setup.ps1 -Iso D:\NHL95.iso              # or -Dir C:\Games\NHL95
```

**Platform support status.** The setup and the game have been exercised on **Linux**
and **macOS** (Apple Silicon; the system bash 3.2 is enough). The **Windows** path
(`setup.ps1`) follows the same steps and validation rules but has only been reviewed
statically. If something does not work, please open an issue. See [SETUP.md](SETUP.md)
for per-platform notes, building a macOS app and running the tests.

The setup copies the required original files into `assets/original_gamefiles/` and generates `data/exe_data.bin` and `data/tables.json`. Both locations are local-only and git-ignored. After setup you no longer need the ISO, Python, or the extraction tools to play.

Without the original game data the project still runs, using coloured placeholder graphics and missing presentation assets.

## Running the game

The mod is a [Godot](https://godotengine.org) project. Open the project folder in the Godot editor and run the main scene, or run it from the command line:

```sh
godot --path .
```

Matches use [HD graphics](docs/HD.md) for every team. Setup makes their pictures, with Godot. Options > Screen & sound > HD graphics turns them on or off. Press **G** during a match to switch between HD and classic, or start with `godot --path . -- --classic` to skip loading HD. Missing packs fall back to classic automatically.

By default the intro is skipped and the modern front menu is used. The original
intro and the legacy bar menu remain available as opt-ins:

```sh
# Linux/macOS (bash)
NHL_SHOW_INTRO=1 godot --path .   # play the original intro
NHL_OLD_MENU=1 godot --path .     # use the original bar menu
```

```powershell
# Windows (PowerShell)
$env:NHL_SHOW_INTRO = "1"; godot --path .   # play the original intro
$env:NHL_OLD_MENU = "1"; godot --path .     # use the original bar menu
```

The two opt-ins are independent and can be combined. The original menu bar is kept as it was: new settings and pages are in the new menus only.

**Godot version.** The project declares engine feature version `4.6` in `project.godot` (`config/features`). Use **Godot 4.6.3**, the version of the tests and of every build. Godot 4.3 no longer works, because the HD code uses functions it lacks; 4.4 and 4.5 are untested.

The gameplay data (`data/exe_data.bin`, `data/tables.json`) and the original game files in `assets/original_gamefiles/` must be present (see [SETUP.md](SETUP.md)). Missing executable data produces errors and placeholders rather than a playable game.

## For developers

* [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md): how the code is organised (layers, folders, where things live, tests, builds).
* [docs/ONLINE.md](docs/ONLINE.md) and [docs/P2P.md](docs/P2P.md): online matches through the server and directly.
* [docs/WEB.md](docs/WEB.md): the browser build and its site. [docs/RELEASE.md](docs/RELEASE.md): how a new version goes there.
* [docs/HD.md](docs/HD.md): the HD graphics.
* [docs/MAKE-A-PACK.md](docs/MAKE-A-PACK.md): the guide for players: a league of your own or a real season with the league maker, from start to finish, and how packs are added, updated and removed.
* [docs/MAKE-A-SEASON.md](docs/MAKE-A-SEASON.md): how to make a pack of a real NHL season, step by step.
* [docs/GET-MORE.md](docs/GET-MORE.md): how to add faces, logos and team colors, with prompts for an AI assistant.
* [docs/ENVIRONMENT.md](docs/ENVIRONMENT.md): every environment variable (direct match start, screenshots, debug output).
* Tests: `tools/test.sh` (see [SETUP.md](SETUP.md#running-the-tests)); macOS app: `tools/build-macos.sh`.

## Project status

The mod is an actively developed project. Its gameplay, roster management, league systems, controller support, and user interface have undergone extensive development.

The goal is to create a complete and customizable PC hockey experience that retains the spirit of the original game while offering features that make it suitable for modern systems and players.

## Credits and acknowledgements

This is an independent fan project based on EA SPORTS NHL '95 PC (DOS).

Created by khlsvr. Developed further in this copy by bbelgg since December 2026 (see the [changelog](CHANGELOG.md)).

This mod is not affiliated with or endorsed by Electronic Arts or the NHL.

### Acknowledgements

- **swos** – The SM-Liiga 92–93 roster set was prepared with reference to the NHL 94 Genesis ROM `SM94.bin`, created by swos. The ROM provided player and team roster information and team colour palettes as a starting reference for preparing the corresponding data for this mod.

- **StaticEck** – For providing earlier code, technical material, and assistance that helped inform the development of this project.

- **Godot Engine** – The engine of the game, by Juan Linietsky, Ariel Manzur and the Godot Engine contributors, under the [MIT License](export_templates/custom/GODOT-LICENSE.txt). [godotengine.org/license](https://godotengine.org/license)

### Licensing

Original mod code and other project material that its contributors own and are entitled to license may be released under the **MIT License** — see [`LICENSE`](LICENSE). The exact scope of that grant, and what it does **not** cover, is documented in [`PROVENANCE.md`](PROVENANCE.md).

The MIT License does not extend to EA's original game code, game files, graphics, music, sound effects, or other copyrighted game material. It also does not automatically cover third-party contributions, roster data, palettes, or other material originating from external sources.

The extraction tooling in [`tools/extract/`](tools/extract/) is licensed separately under the **GNU General Public License, version 2 only (GPL-2.0-only)**; see [`tools/extract/COPYING`](tools/extract/COPYING) and its [`README.md`](tools/extract/README.md). That licence covers the extraction scripts only — not the game code, and not EA's original files or any data derived from them, all of which stay local and are not distributed.

Such material remains subject to the copyright and licensing terms of its respective rights holders. Third-party material and licensing exclusions are documented in [`PROVENANCE.md`](PROVENANCE.md) and [`NOTICE`](NOTICE).

EA SPORTS, NHL, and related trademarks and original game material belong to their respective rights holders.
