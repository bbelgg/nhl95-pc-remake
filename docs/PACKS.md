# Roster packs

The game itself has NHL 94-95, which it reads from the player's own game files. Every other roster set is a
pack: a folder with data and pictures, never scripts. This page is the format as it is now, `format` 1. What
packs that players make will need is in [PACKS-PLAN.md](PACKS-PLAN.md). Prompts that find logos, team colors and
faces with an AI assistant are in [GET-MORE.md](GET-MORE.md).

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
| `logos/` | Optional: `<tag>-<code>.png`, also `-dark` and `-light` ([HD.md](HD.md#teams-kits-and-logos)) |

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
| `kits` | HD kits by code: `stripe`, `pads`, `leather`, and eight colours for `home` and `road` ([HD.md](HD.md#teams-kits-and-logos)) |
| `files` | SHA-256 of each file above |

```bash
tools/roster-pack.py check private/packs/*
```

`sum` in place of `check` writes the checksums after a change, and `zip <folder> <file> private/logos` makes one file of
a pack with its logos, and what its teams wear on the chest (`-chest`, [HD.md](HD.md#teams-kits-and-logos)). To install that, unpack it into `user://packs/<id>/`. The game has no page for it yet.

## Online

Both players and the server need the same players in a set. Beside a set's number goes a digest of the five databases
(`RosterPacks.digest`). A pick from a different one is refused as if the set were missing. Name, colours, kits and logos may
differ. See [ONLINE.md](ONLINE.md#team-picks).

## private/

What belongs to one owner of the game and not to this repository. It is a git repository of its own, which this one
ignores, and everything works without it.

| | |
|---|---|
| `packs/` | Roster packs, for the builds |
| `logos/`, `faces/` | For the HD graphics ([HD.md](HD.md)) |
| `site.env` | The address and server of the site ([WEB.md](WEB.md#the-site)) |
| `tools/` | How the packs' colours were made |
| `tests/`, `test.sh` | The game's tests with the real packs, and tests of what is in them |

`version.json` of a build tells the commit of `private/` and the packs inside. `tools/web/release.sh` refuses changes that are not
committed there, too.

## Tests

`tools/test.sh` plays with invented packs, which `tests/StandIns.gd` makes anew for every run: the same numbers, sizes
and team codes as the four above, but made-up players, ratings and colours. `private/test.sh` runs the same tests with the packs
of `private/packs`, and those of `private/tests` after them. Both take the name of a suite or a test.
