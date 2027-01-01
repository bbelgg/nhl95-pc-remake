# Packs plan (2026-12-31)

Goal: rosters, jerseys, logos and faces come in packs that are installed separately, and players can
make their own and share them as one file.

Status (2026-12-31): the first step is done. NHL 26-27, International 26-27, SM-Liiga 26-27 and SM-Liiga 92-93 have
left the game and are packs, in a simple format of today's database files with a `pack.json`:
[PACKS.md](PACKS.md). The game itself keeps NHL 94-95, which it reads from the player's own game files. The rest
of this page is the plan for packs that players make, and nothing of it is built. The limits come from reading the code.

Packs of real seasons that the game makes by itself, such as NHL 86-87: [SEASON-PACKS-PLAN.md](SEASON-PACKS-PLAN.md).

The tool that players make packs with, and the order in which it is built: [PACK-MAKER-PLAN.md](PACK-MAKER-PLAN.md). Where the two
differ, that page is newer.

## The pack

One zip with only data and pictures. Never scripts, scenes, resources or `.pck` files, which can
carry code, so that a pack from a stranger is safe to open.

```
my-league.zip
  pack.json      what the pack is: ID, version, name, author, license, what it needs
  teams.json     the teams, with jerseys, logos and sounds
  players.csv    the players and their ratings
  lines.csv      optional, otherwise the game makes the lines
  league.json    optional: how a season with these teams is suggested to be played
  logos/         TAP.png, TAP-dark.png
  faces/         finished face, photo for the goal card
```

Three kinds. Every part is optional except `pack.json` and what the kind needs:

- **Set**: its own teams and players, listed next to NHL 94-95.
- **Add-on**: only logos, faces or jerseys for a set that is there. It names the set and the
  versions it fits.
- **Collection**: later, if several sets should travel in one file.

The game builds the original's five database files from this when the pack is installed. This will be `format` 2. It
waits until players make packs: our four hold the database files themselves (`format` 1), which stays readable.

## IDs and versions

| In `pack.json` | Example | For |
|---|---|---|
| `id` | `smliiga9293` | Never changes, also when the name does |
| `version` | `3` | Shown to players; tells an update from an older pack |
| `format` | `2` | How to read the pack. Goes up only when an old game would misread it |
| `needs` | `["third-jersey"]` | Features without which the pack makes no sense |

The game calculates two checksums itself, so a maker who forgets to raise the version does no harm:

- **Match data**: teams, players, ratings, lines. Must be the same for both players and the server.
- **Looks**: jerseys, logos, faces. May differ.

**Teams and players have IDs of their own**, unique in the pack and the same from version to version.
Without one the game makes it from the team's code or the player's name. Two players with one name need
different IDs (NHL 26-27 has two Elias Petterssons in one team). Saves, online picks, saved lines and
faces use these instead of a place in the list, so a team added in the middle moves nothing.

When a pack is updated:

| | |
|---|---|
| A league in progress | Plays on with its own copy of the rosters. New looks show. |
| A saved match | Has its own copy of both rosters from now on. Today it reads the set again and would load other players. |
| The player's roster edits | Stay, marked as made from the older version, with the choice to start again from the new one. |
| The old version | Kept until the new one is checked and complete, and for one step back. |

Before a pack is removed, the game lists the leagues and saves that use it.

## Teams

| | |
|---|---|
| In a set | 2 to 64. The file format has no limit; 64 is ours. |
| In a league | 2 to 26, chosen from one or more sets. Fixed by the original's league file and many loops. |

So a set of 32 can be complete, but one league takes 26 of its teams, as today. A league of 32 is a
project of its own.

A team has: ID, code (4 letters), city (20), short name (12), jerseys, logos, conference and division,
and optionally team ratings, anthem, songs and announcer.

The match uses four team ratings: penalty killing, power play, home and away. The other seven are only
shown in the scouting report, so the game can calculate them from the players.

## Players

| In a team | From | To |
|---|---|---|
| Skaters | 18 (12 forwards, 6 defenders) | 25 |
| Goalies | 2 | 3 |

The upper limits are in the file format and all through the match code: they stay. The lower ones are what a full
line-up takes. Free agents: up to 30 in a set.

**Needed:** first and last name (15 letters each), position (C, L, R, D, G) and number (0-99, each once in
a team: the match finds a man by his number).

**Optional, with a default:** everything else.

| Skaters | Goalies |
|---|---|
| Hand, weight, speed, agility, shot power, accuracy, passing, stick handling, checking, offensive and defensive awareness, aggressiveness, endurance, shoot or pass, faceoffs, risk of injury | Glove hand, glove left and right, stick left and right, puck control, speed, agility, weight, offensive and defensive awareness |

Ratings are written as on the player card, in steps of 5 from 40 to 95 (some end lower, by the bounds in
`frontend/CentralRegistryModel.gd`). All of these affect the match. Weight also sets the size of the man in HD; there is no height.

Also optional: a rookie mark (the Calder Trophy needs it) and earlier career statistics. Without
statistics the simulated games go by the ratings (see Problems, 1).

Letters: Western European in the files. Which of them every font can draw has to be checked; one importer turns ä and ö
into a and o for that reason.

## Jerseys

A team has a list of jerseys, not a fixed pair, so that a third one can come later. The game uses
`home` and `away` now.

```json
{"id": "TAP", "name": "Tappara", "jerseys": [
  {"id": "home", "body": "#ffffff", "shoulders": "#1b3a7a", "sleeves": "#ffffff",
   "stripe": "#f07818", "stripe2": "#1b3a7a", "helmet": "#ffffff", "pants": "#1b3a7a",
   "socks": "#ffffff", "pattern": "edged", "pads": "stack", "leather": "white"}]}
```

- Eight colors, a stripe pattern, a pad pattern and the pads' leather: what an HD kit is today
  (`view/hd/recipes.gd`).
- Six stripe patterns suit any team: band, split, edged, double, cuff, angled. The other five were
  drawn for one club each. Six pad patterns: rails, bars, slash, chevron, panel, stack.
- Patterns have names, not numbers. An unknown one is drawn as `band`.
- The numbers on the back are white or black by themselves, whichever shows better.
- **Classic graphics** get their palette from the same colors (`NosewebImport.role_record` can
  build one). A pack can give its own classic colors where that does not look right. Our four
  sets do, so that they stay exactly as they are.

## Logos

A file named by the team's ID: `TAP.png`, and `TAP-dark.png` for dark jerseys and the scoreboard if the plain one does
not show there. Transparent PNG, at least 512 pixels. `teams.json` can name another file.

Order: the pack's file, an add-on's file, for NHL 94-95 the logo of the original game, else no logo.

Shown in HD on the chest, at centre ice, on the scoreboard and the goal card, and in the menus. The
classic graphics have small ones, which the game can make from the real ones (done, [PACKS.md](PACKS.md#logos-in-the-classic-graphics)).

## Faces

Since 2027-01-01 a pack can have faces by name and team ([PACKS.md](PACKS.md#files)); this is the later form. Without a pack a face belongs to a full name in small letters, in every set at once. In a pack it belongs to the player's ID:
`faces/wayne-gretzky.png` (128x128, what is drawn on the head) and `wayne-gretzky-photo.png` (480x528, the goal card).

- The game looks in the pack of the set first, then in add-ons for that set. A face is not
  borrowed from another set unless the pack says so.
- Skin, hair color and length, eyebrows and the shape of the face are in `faces.json`, as now.
- They should also work without a photo. Today a man without a face always has the same skin and
  hair. A beard is part of the picture, so it needs one.
- The player's ID has to follow him when he is moved to another team or copied into a league. KEY.DB
  has an unused place for it in the new sets (the portrait number, +0x30), to be checked.

## Seasons, schedules and play-offs

Leagues already work with other teams, and a league copies everything it needs when it is made.

| | Now | With `league.json` |
|---|---|---|
| Schedule | Made by the game for the chosen teams | The same, with the pack's suggestion filled in |
| Length | 1 to 8 games against each opponent, by conference and division. At most 1092 games in all; a team's own list holds 84. | Suggested numbers |
| Conferences and divisions | At most 2 and 8, split by the order of the teams | The real ones, by name |
| Points | Win 2, tie 1, loss 0. No shootout. | Later: other points |
| Play-offs | 2 to 16 teams, an even number, by the overall table. Best of 1, 3, 5 or 7, the same in every round. | Suggested numbers. Later: by division, a length for each round. |
| Cup | The Stanley Cup | Later: name and picture |
| Next season | None: a league ends with its champion | A feature of its own, not of packs |

With 17 teams four games against each opponent make 64 games a team. The exact 60 or 82 games of a real season are not
possible for most sizes. That needs real fixtures.

**Real fixtures** (`schedule.csv`: date, home, away) are the natural next part. They work only when a
league has exactly the pack's teams. The dates need care: the original's calendar runs out after 92 game days.

The suggestion is only a starting point: the player can change it when the league is made.

## Sound and presentation

| | Now | In a pack |
|---|---|---|
| Announcer, players | Says numbers, not names | Works for everyone |
| Announcer, teams | Recordings of the 1994 teams, taken by the team's place in the list (Problems, 3) | The team to borrow from, else silent |
| Before the match | Canada's or the USA's anthem, or the line-ups in three fixed sets | `intro`: an anthem or the line-ups |
| Organ songs | By the team's place in the list | A choice of the original songs |
| Own sounds | None | Later, as `sounds/`: goal horn, team name |
| Arena, menu pictures, captain's letters, ads | The same for all | Later, each a feature of the game first |

## Room for later features

1. Everything beyond the needed fields is optional and has a default.
2. A field the game does not know is skipped, and the pack's page says that a newer game shows more.
3. A pack that is no use without a feature lists it in `needs`. An older game then says "Update the
   game" and installs nothing.
4. New things come as new files or fields. A field never changes its meaning.
5. Names and IDs everywhere, never places in a list or numbers.
6. The game reads every older format. The tests keep one small pack of each, which must always open.

## Safety

- Only the known kinds of files, only inside the pack's folder (`PackInstall`).
- Limits on the number of files, their size unpacked and the size of pictures, checked before
  they are read.
- Texts are shown as plain text.
- A broken pack changes nothing. Mistakes are listed plainly: "players.csv row 14: speed must be 40-95".

## Online

Both players and the server need the same match data. A pick is a set number and a team number.

1. Done: a checksum of the players goes with the pick. A set that the other player or the server
   does not have, or has with other players, stops the start, and the room says why.
2. Later: the room sends the team itself, about 3 KB, so that the other player needs no pack. The lobby's size limit
   for a pick (`mod_offer`) has to be checked first.

It needs a new `GAME_VERSION`, with page and server pack together. Other players' logos and faces are not
sent: that would show pictures that nobody has checked.

## Problems to fix first

Found while planning. They concern the game as it is, and packs would make them more common. All seven were
fixed on 31 December (tests: `tests/suites/RosterSetTests.gd`).

1. **Simulated games of the four sets have no goals.** Players without career statistics now
   get them from their ratings for the simulation (`sim/RatingStats.gd`). A pack's players are
   covered the same way.
2. **Saved lines are mixed up between sets.** `LinePresets` kept them by the team's place in the list only.
   Now a team knows its set and its place there (`Database.TeamInfo.roster_set`, `source`), and the set's folder name
   is part of the key. A pack's ID can take its place.
3. **The announcer calls new teams by 1994 names**: the first team of SM-Liiga 92-93 was Boston.
   `Speech.code_of` now goes by the team's own code, and leaves the name out when there is no recording. From the
   code and tests, not heard. The anthem and the organ songs still go by the place in the list.
4. **An unknown set becomes another one.** `_resolve_set` took the nearest number, and online fell back
   to NHL 94-95. Now the set is called missing, the room does not start, and the match server refuses it.
5. **Automatic lines** of `NosewebImport` left the defense empty. Both importers now use
   `RosterImport.default_lines`, which fills every place also from a short roster.
6. **Two men with one number** in five teams of SM-Liiga 92-93: the match took the first. Now the man on the
   ice is known by his place in the roster, on a replay by his number and position. The numbers are unchanged.
7. **Team ratings of seven NHL 26-27 clubs** were 0 for goaltending and overall in the scouting report. For all
   but NHL 94-95 the ratings shown are now made from the players (`sim/TeamRatings.gd`), so a pack needs none.

## Changes in the code

| Change | Why and where |
|---|---|
| Sets by ID | The biggest job for packs that players make: menus, online picks, saves and leagues use numbers 0 to 4. Our four keep theirs, tied to their IDs, so old saves and leagues work. |
| No guessing of the set | `set_of_bytes` and `set_for_info` go by team codes, which a pack may repeat. |
| Jerseys from data | Done for `format` 1: kits and palettes come from the packs. |
| Extras > Packs | Install, update, back, remove, and what each pack holds. |
| Tests with invented teams | Done: `tests/StandIns.gd`. |
| Faces without a Mac | `tools/faces.sh` uses macOS's Vision. The maker page needs its own way. |
| Browser | Its engine reads no zip and no SVG, so the page around the game unpacks them. Its storage is held in memory: packs must stay small. |

## Making a pack

1. Extras > Packs gives a template: a blank one, or a set as a spreadsheet.
2. Fill in teams and players, pick the jerseys, add logos and faces.
3. Open it in the game, which lists the mistakes, and share the zip.

A **pack maker web page** makes this easier later: drop in a photo, adjust the points of the eyes and
the mouth, choose the hair, download the zip. Photos stay on the maker's computer. The pack holds finished
faces, so the game never has to find a face in a photo.

## Rights

Real logos, photos and the original NHL 94-95 ratings belong to others, and the SM-Liiga 92-93
data is used by a separate permission (`PROVENANCE.md`). So:

- `pack.json` has a place for the source and the license of what is inside.
- The template and the sample pack contain none of others' material. The sample is an invented league.
- The game and its repository hold no packs with real teams.

## Order

1. Done: the problems above.
2. Done: a simple format, and the four sets moved into packs. With all of them installed, matches, colors, saves
   and leagues are as before; without them the game offers NHL 94-95.
3. Install, update and remove packs on the desktop. The sample pack.
4. Logos and faces as add-ons.
5. Packs that players make: sets by ID everywhere, the template, the checks.
6. The pack maker page, and packs in the browser.
7. Later: real fixtures, play-offs by division, third jerseys, own sounds.
8. Later: leagues of any size, see below.

### Leagues of any size (roadmap)

Tried on 1 January 2027: every size from 2 to 26 teams gives all teams the same number of games, and a league of each of the six
packs, from 2 teams to all of them (26 at most), is played to a champion. What does not work yet:

| | Now | What it takes |
|---|---|---|
| More than 26 teams, such as all 32 of NHL 26-27 | Refused | The league file has 26 places for teams (`PINFO`), and TEAMS.DB 28. Many loops and the calendar's pages count on it. Needs a file of our own beside the original's, and old leagues must still open. |
| A long season with many teams | 1092 games in all, 84 a team: four games against each opponent fit up to 22 teams | The same file, and the numbers of play-off games, which begin after the season's |
| Play-offs by conference or division, a length for each round | 2 to 16 teams by the overall table, one length for all | A bracket of our own. 32 teams would also need 16 from two conferences. |
| Groups and a final, as in a world championship | Only one table | The same bracket |
| The next season | The league ends with its champion | New rosters, ages and contracts: the largest part |

The order that helps most: 32 teams, then play-offs by conference, then the rest.

## Open questions

- May NHL 94-95 and SM-Liiga 92-93 be exported as a template? It would put others' data into packs that people share.
