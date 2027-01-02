# Roster packs

The game itself has NHL 94-95, which it reads from the player's own game files. Every other roster set is a
pack: a folder with data and pictures, never scripts. There are two formats: `format` 1 holds finished databases ([Files](#files)), and
`format` 2 holds tables that people can read and write, from which the game makes the databases ([below](#format-2)). A new pack is best made in `format` 2. What
else packs that players make will need is in [PACKS-PLAN.md](PACKS-PLAN.md). Prompts that find logos, team colors and
faces with an AI assistant are in [GET-MORE.md](GET-MORE.md). A whole NHL season: [MAKE-A-SEASON.md](MAKE-A-SEASON.md).

## Where the game finds them

1. `private/packs/<id>/` of the project, which builds carry along.
2. `user://packs/<id>/`: `packs` in the game's own folder (on a Mac `~/Library/Application Support/Godot/app_userdata/<name of the game>/packs`).

A pack that is in both counts once: the one with the higher `version`, or the first one when they are alike. Without packs the menus offer NHL 94-95 only. A league or saved
game made with a pack says which one it needs. A pack that is broken is left out; the log says why
(`RosterPacks.problems`). `rosters/RosterPacks.gd` reads them.

## Files

| File | |
|---|---|
| `pack.json` | What the pack is, its teams and kits |
| `teams.db`, `key.db`, `att.db`, `career.db`, `season.db` | The databases, in the original game's format |
| `homepals.bin`, `awaypals.bin` | Classic colours: a record of 0x1c0 bytes for each team that is not one of the original game's, in the order of the teams |
| `classic.json` | Optional: small logos for the classic graphics ([below](#logos-in-the-classic-graphics)) |
| `logos/` | Optional: `<tag>-<code>.png`, also `-dark` and `-light` ([HD.md](HD.md#teams-kits-and-logos)) |
| `faces/` | Optional: the faces of its skaters, for its teams only. `tools/faces.sh --pack <id>` makes them ([GET-MORE.md](GET-MORE.md#faces)) |
| `masks/` | Optional: the masks of its goalies, for its teams only. `tools/masks.sh` makes them ([GOALIE-MASKS.md](GOALIE-MASKS.md)) |

`pack.json`:

| Key | |
|---|---|
| `format` | 1. A game that does not know the number leaves the pack out. |
| `id` | The folder's name. Never changes. |
| `version` | A whole number, for people. |
| `name` | In the menus |
| `set` | The number of the set in saved games, leagues and online: 1 to 250. 1 to 4 are taken by `smliiga9293`, `smliiga2627`, `nhl2627` and `intl2627`, so that what was made before the packs still works. |
| `tag` | Letters and digits, first in the names of its kits and logos: `SM27` in `SM27:TAP` and `SM27-TAP.png` |
| `short` | After a team's name where teams of several sets are listed |
| `logos_also` | Optional: the tag whose logos its teams wear when they have none |
| `lineup_intro` | true: the starting lineups before a match, in place of the anthem |
| `teams` | `{"code": "TAP"}` in the order of `teams.db`. A club of the original game also has `"original"`, its number there: it wears the colours in the player's own game files, with `"swap": true` the home ones on the road. |
| `kits` | HD kits by code: `stripe`, `pads`, `leather`, eight colours for `home` and `road`, and maybe `gloves` (without it they are like the pants, or black when those are bright) ([HD.md](HD.md#teams-kits-and-logos)) |
| `files` | SHA-256 of each file above |
| `contents` | How much the pack holds, `[so many, of so many]`: `logos` and `jerseys` of its teams, `statistics` of its men, `faces` of its skaters, `masks` of its goalies. The game shows it under Extras > Roster packs. Without it the page has only the version |

```bash
tools/roster-pack.py check private/packs/*
```

`sum` in place of `check` writes the checksums and `contents` after a change, also after new logos, faces or masks (the browser build stops when they do not fit), and `zip <folder> <file>` makes one file of
a pack with the logos in its folder, and what its teams wear on the chest (`-chest`, [HD.md](HD.md#teams-kits-and-logos)). That file is what players
install. `--faces` takes the faces and the goalies' masks along. Without it they stay out, as they are made from other people's photos.

`faces/faces.json` has a row for each man, by his name in small letters: `wayne-gretzky.png` for the head, the photo for the goal card, and his colours.
`greg adams (nj)` is only the man of that team, for two men of one name. A man without a row has the general face of his name, if there is one
(`view/hd/faces.gd`). Faces and logos do not count online: both players see their own. The logos and faces of a pack in `private/packs/` go into the builds beside the game's own file, and a browser fetches them when somebody picks the pack ([HD.md](HD.md#in-the-browser)).

## Format 2

A pack that can be made in a text editor or a spreadsheet, or by an AI assistant. `maker/sample/harbor_league/` is one to copy: an invented league of six teams. The [league maker](PACK-MAKER-PLAN.md#what-the-page-can-do-now) writes this format, and opens packs of both.

| File | |
|---|---|
| `pack.json` | What the pack is |
| `teams.json` | The teams and their jerseys |
| `players.csv` | The players, a row each |
| `lines.csv` | Optional: who plays with whom |
| `classic.json`, `logos/`, `faces/`, `masks/` | As in `format` 1. Logos may also be named after the team only: `TAP.png`, `TAP-dark.png` |

The exact limits, names and defaults are in [data/pack-rules.json](../data/pack-rules.json), which the game and the tools read.

**`pack.json`**: `{"format": 2, "id": "my_league", "version": 1, "name": "My League", "short": "MY", "author": "Me"}`

- `id`: 3 to 40 small letters, digits, `-` and `_`. It never changes. A new `version` with the same ID takes the older one's place, also that of a pack that came with the game.
- `author`, `license`, `lineup_intro`, `logos_also` and `tag` are optional. There are no checksums and no `contents`: the game counts itself.
- `set` is only for packs that had a number before ([Set numbers](#set-numbers)). Leave it out.
- `needs`: names of features without which the pack makes no sense. A game that does not know one says that the pack is made for a newer version. There is one: [`looks`](#looks-for-teams-that-are-there).

**`teams.json`**: `{"teams": [...]}` with 2 to 64 teams. Only `code` and `name` are needed.

| Key | |
|---|---|
| `code` | 1 to 4 capital letters or digits, each once in the pack |
| `name`, `short` | `Northport Owls` (21 letters), and `Northport` (12) where there is less room |
| `division` | `Pacific`, `Central`, `Northeast` or `Atlantic` |
| `ratings` | `penalty_killing`, `power_play`, `home`, `away`: 0 to 15 |
| `jerseys` | `{"id": "home", ...}` and `{"id": "away", ...}` with the colors `body`, `shoulders`, `sleeves`, `stripe`, `stripe2`, `helmet`, `pants`, `socks`: six hex digits, or `white`, `black`, `red`, `blue`, `navy`, `gold`. What is left out follows from the others |
| `pattern`, `pads`, `leather`, `gloves` | For both jerseys: `band`, `split`, `edged`, `double`, `cuff` or `angled`; `rails`, `bars`, `slash`, `chevron`, `panel` or `stack`; two colors |
| `original`, `swap` | A club of 1994-95 whose looks the team has, such as `"BOS"`. With `swap` it wears the home jersey on the road. `jerseys` and a logo of its own, both by its own `code`, come before those of then |

The classic graphics get their colors from the same eight. `classic` in a jersey is for tools: a finished record of the original's colors.

**`players.csv`**: the first row names the columns, in any order. 18 to 25 skaters (at least 9 forwards and 6 defenders) and 2 or 3 goalies in a team.

- Needed: `team`, `first`, `last` (16 letters each), `position` (`C`, `L`, `R`, `D`, `G`), `number` (0 to 99).
- Optional: `hand` (`L` or `R`), `weight`, and the ratings as on the player card, 25 to 100 in steps of 5. Most men have 40 to 95. `overall` stands for all main ratings that have no value of their own.
- Statistics: `games`, `goals`, `assists`, `minutes` and so on; `playoff_goals` and the like for the playoffs. Points and averages are counted by the game.
- Commas, semicolons or tabs, as a spreadsheet saves them, in UTF-8 or the older Western European letters. Rows that begin with `#` are notes.

**`lines.csv`**: `team,unit,players` and then the men, by number or last name: `OWL,line1,20,47,28`. Units are `line1` to `line4` (left, center, right), `pair1` to `pair3`, `power1`, `power2`, `kill1`, `kill2`,
`goalies` (the first one starts) and `attackers`. Every unit that is not there is made by the game from the ratings, of men who are in no unit of that kind yet.

```bash
tools/roster-pack.py check maker/sample/harbor_league
```

lists every mistake by file, row and column, and what may not be meant, such as a number that two men wear. `zip` makes the file to install. Both let the game itself read the pack, so they need Godot.

The databases are made each time the game starts, from whole numbers only, so that they are the same on every computer. That takes about 50 ms for 36 teams on a Mac. `tests/packs/` and the sample keep a pack of each
format whose checksum must never change (`PackFormatTests`): saved games and online play depend on it. Nothing that `format` 1 holds is lost in `format` 2: a test writes each pack there is as readable files and compares.

A man who is to have no face has `"none": true` in `faces.json`. Without a row he would get the general one of his name. With `photo` beside it he has only the photo on his goal card. An update that has a `faces.json` or
`masks.json`, even an empty one, brings no older faces or masks back.

## Looks for teams that are there

A pack can hold only logos, faces and masks for the teams of another set, NHL 94-95 too. It has no teams, players or ratings, so it changes nothing that a match is
played with: both players of an online match may have different ones. The league maker makes them (*Looks for teams you have*).

```json
{"format": 2, "id": "old_time_looks", "name": "Old-time looks", "version": 1, "needs": ["looks"], "for": "nhl9495", "contents": {"logos": [26, 26], "faces": [120, 520], "masks": [3, 52]}}
```

- `for`: the ID of the pack whose teams wear it, `nhl9495` for NHL 94-95. It may be installed before that pack is, and shows when that comes.
- `logos/`, `faces/`, `masks/` and `classic.json` are as in every pack. Logos go by the team's code there, without a tag: `BOS.png`, `BOS-dark.png`, `BOS-chest-light.png`.
- `names.json`: the teams and players of that set, for the league maker alone. The game writes them for it (`rosters/SetNames.gd`): names, numbers and positions, no ratings.
- What it has comes before the pictures of the set itself, and what it has not stays as it was. Of two for the same teams the one installed last comes first (`RosterPacks.looks_of`).

## Set numbers

Saved games, leagues and the menus know a set by a number from 1 to 250. Packs of `format` 1 say theirs in `set`. One of `format` 2 gets a number from 5 to 48 from the computer that it is installed on, and keeps it there, also when it is away for a while
(`user://packs.cfg`). Seasons have 49 to 250. As the same pack has another number elsewhere, that number never leaves the computer: a league notes the IDs of its packs in `SETS.DB`, and online the ID goes in place of the number.

## Tools

All of them take the ID or the folder of a pack, and say what they need when run without anything.

| Command | What it does |
|---|---|
| `tools/roster-pack.py report` | What a pack has and lacks: logos, colors, statistics, faces, masks, the right goalie. Several packs side by side |
| `tools/roster-pack.py check`, `sum`, `zip` | Checksums and counts (`format` 2: all mistakes), and the pack as one file |
| `tools/team-colors.py` | Jerseys: show, change (HD and classic together), and a picture of all teams ([guide](GET-MORE.md#team-colors)) |
| `tools/cut-logo.sh` | A real logo without its background, under its right name ([guide](GET-MORE.md#logos)) |
| `tools/classic-logos.sh` | The small logos of the classic graphics ([below](#logos-in-the-classic-graphics)) |
| `tools/face-photos.py`, `tools/faces.sh` | Photos, and faces from them ([guide](GET-MORE.md#faces)) |
| `tools/masks.sh` | Goalies' masks from photos, and what helps with them: who the best goalies are, photos side by side, pictures from a match ([guide](GOALIE-MASKS.md)) |
| `tools/season-pack.py`, `tools/season-check.py` | A whole season from 1979-80 on ([guide](MAKE-A-SEASON.md)) |
| `tools/recent-season.py` | Statistics, ratings and starting goalies of today's NHL ([guide](MAKE-A-SEASON.md#a-season-of-today)) |

## Logos in the classic graphics

At centre ice, on the line-ups and the pages between the periods, and on the scoreboard the classic graphics show a small logo in the manner of 1994.
`view/ClassicLogos.gd` takes the first of these that there is:

1. the picture in the pack's `classic.json`,
2. the original game's, for a club that is said there to look as it did in 1994-95, or that has `"original"` in `pack.json`,
3. one that the game makes from the team's real logo when it needs it,
4. none.

So a pack with real logos needs nothing more. The small ones are worth making all the same: they can be looked at and retouched, and
they are there without the HD logos.

```bash
tools/classic-logos.sh private/packs/nhl8687
```

A second folder is where the real logos are, if they are not in the pack's `logos/`. It writes `classic/<code>-ice.png`, `-box.png` and `-crest.png` into the
pack where there is none yet, packs them into `classic.json`, and draws all of them in `tmp/classic-logos-<id>.png`. Retouch one in any pixel editor and run it
again. Delete one to have it made anew. They have at most 64 x 60, 110 x 100 and 32 x 24 pixels. On the ice and the scoreboard few and clean colours look best.

`classic/like.json` is for clubs that have the original game's: `{"HFD": {"like": "HFD", "swap": {"21": 103}, "make": ["box", "crest"]}}`. `like` is the
club's code in the original, `swap` changes colours of its logo on the ice (numbers of the rink's palette), and `make` lists the places where the real logo is used all the same.

## Installing

**Extras > Roster packs** installs a zip, puts a newer version of a pack in the place of the older one, and removes a pack. Packs that came with
the game (`private/packs/`) stay, but a higher version of one can be installed over it. Removing that brings the game's own back. When a later build has one as new or newer, that one counts, and the page lets the player choose the other. Unpacking the zip into `user://packs/<id>/` does the same.

`rosters/PackInstall.gd` trusts nothing in the zip:

- It is read by `loaders/ZipFile.gd`, as the browser's engine has no zip reader. At most 64 MB and 2000 files, logos up to 4096 pixels, faces and masks up to 1024. An SVG has to say its size (`width` and `height`, or `viewBox`).
- Only the files above are taken, and only to their places. A pack with the set number of another one is refused.
- In the databases of `format` 1 every player needs all his records, and every team 12 skaters and lines of players who are there (`RosterPacks.read`).
- The pack is unpacked to `user://packs.new/` and read as the game reads it. Only then it goes to its place. An older one waits in
  `user://packs.old/` meanwhile, and comes back when the change was cut off.
- Faces that were made for the older one stay, unless the newer one has its own.
- `user://packs.cfg` remembers whose number a removed pack had, so that its leagues and saved games can name it.
- The player's changes to a pack's teams in the Central Registry are in `user://data/rosters/<id>/`, with the digest of the databases that they were made to (`made_from.txt`, `rosters/RosterStore.gd`). They count in single games and new leagues
  (`RosterSets.current_sources`), never online (`RosterSets.pack_database`), and only with that version of the pack. Removing the pack removes them, except those to the version that came with the game when a newer one goes. A saved game has the changed teams in it.
- A league keeps the players it was made with. A saved game needs the same ones: with another version of the pack it is kept, but does not go on.

In the browser `tools/web/packs.js` opens the file window, which needs a key or a click, not a controller's button. It also draws SVG
logos into PNG files, as the browser's engine cannot. The packs are kept with the saved games.

## Online

Nobody has to install the other player's pack. Beside a set's number goes a digest of the five databases (`RosterPacks.digest`) and the
team itself as text (`rosters/GuestTeam.gd`): names, numbers, positions, ratings, lines, the set's name and the colours of the jerseys, 900 to 1,250 letters for the packs there are. A computer that
has just that team plays with its own. Any other one, and the match server, makes a set of one team from the text, with a number from 1000 up that
means nothing elsewhere. It is in no menu, and it is gone when the game is closed.

- Faces, masks and logos do not come along. Another version of the same pack on the other computer lends its own;
  else the team has the jerseys, and the faces and logos that the game makes.
- The whole pack goes to the other player when they press "Get ..." in the room, straight from browser to browser and through the checks of a file
  (`net/PackShare.gd`, [ONLINE-PACKS-PLAN.md](ONLINE-PACKS-PLAN.md)). Only packs that a player installed can be had, not those that came with the game.
- Nothing in the text is believed (`GuestTeam.take`): every value has its range, every place in the lines a player who is there and may play there. A text that breaks a rule counts as not sent.
- The lobby drops a pick over 2,048 bytes and choices over 4,096 whole. A team whose text is too long for that goes without it. Then, and when the text is broken,
  a set that the other side does not have, or has with other players, is refused, and the room says which pack is needed.

A pack without a fixed number goes by its ID ([Set numbers](#set-numbers)). See also [ONLINE.md](ONLINE.md#team-picks).

## private/

What belongs to one owner of the game and not to this repository. It is a git repository of its own, which this one
ignores, and everything works without it.

| | |
|---|---|
| `packs/` | Roster packs, for the builds |
| `logos/`, `faces/`, `masks/` | For the HD graphics ([HD.md](HD.md)) |
| `site.env` | The address and server of the site ([WEB.md](WEB.md#the-site)) |
| `tools/` | How the packs' colours were made |
| `tests/`, `test.sh` | The game's tests with the real packs, and tests of what is in them |

`version.json` of a build tells the commit of `private/` and the packs inside. `tools/web/release.sh` refuses changes that are not
committed there, too.

## Tests

`tools/test.sh` plays with invented packs, which `tests/StandIns.gd` makes anew for every run: the same numbers, sizes
and team codes as the four above, but made-up players, ratings and colours. `private/test.sh` runs the same tests with the packs
of `private/packs`, and those of `private/tests` after them. Both take the name of a suite or a test.
