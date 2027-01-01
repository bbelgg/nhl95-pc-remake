# Roster packs

The game itself has NHL 94-95, which it reads from the player's own game files. Every other roster set is a
pack: a folder with data and pictures, never scripts. This page is the format as it is now, `format` 1. What
packs that players make will need is in [PACKS-PLAN.md](PACKS-PLAN.md). Prompts that find logos, team colors and
faces with an AI assistant are in [GET-MORE.md](GET-MORE.md). A whole NHL season: [MAKE-A-SEASON.md](MAKE-A-SEASON.md).

## Where the game finds them

1. `private/packs/<id>/` of the project, which builds carry along.
2. `user://packs/<id>/`: `packs` in the game's own folder (on a Mac `~/Library/Application Support/Godot/app_userdata/<name of the game>/packs`).

A pack that is in both counts once, the first one. Without packs the menus offer NHL 94-95 only. A league or saved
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

## Tools

All of them take the ID or the folder of a pack, and say what they need when run without anything.

| Command | What it does |
|---|---|
| `tools/roster-pack.py report` | What a pack has and lacks: logos, colors, statistics, faces, masks, the right goalie. Several packs side by side |
| `tools/roster-pack.py check`, `sum`, `zip` | Checksums and counts, and the pack as one file |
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
the game (`private/packs/`) stay. Unpacking the zip into `user://packs/<id>/` does the same.

`rosters/PackInstall.gd` trusts nothing in the zip:

- It is read by `loaders/ZipFile.gd`, as the browser's engine has no zip reader. At most 64 MB and 2000 files, logos up to 4096 pixels, faces and masks up to 1024.
- Only the files above are taken, and only to their places. A pack with the set number of another one is refused.
- The pack is unpacked to `user://packs.new/` and read as the game reads it. Only then it goes to its place. An older one waits in
  `user://packs.old/` meanwhile, and comes back when the change was cut off.
- Faces that were made for the older one stay, unless the newer one has its own.
- `user://packs.cfg` remembers whose number a removed pack had, so that its leagues and saved games can name it.
- A league keeps the players it was made with. A saved game needs the same ones: with another version of the pack it is kept, but does not go on.

In the browser `tools/web/packs.js` opens the file window, which needs a key or a click, not a controller's button. It also draws SVG
logos into PNG files, as the browser's engine cannot. The packs are kept with the saved games.

## Online

Both players and the server need the same players in a set. Beside a set's number goes a digest of the five databases
(`RosterPacks.digest`). A pick from a different one is refused as if the set were missing. Name, colours, kits and logos, also the small ones, may
differ. See [ONLINE.md](ONLINE.md#team-picks).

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
