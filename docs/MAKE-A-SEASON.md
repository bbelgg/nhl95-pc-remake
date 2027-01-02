# Make a season of your own

How to make a [roster pack](PACKS.md) of a real NHL season, as NHL 86-87 and NHL 95-96 were made: real men, numbers, ratings, jerseys, logos and faces.
For seasons from 1979-80 to 2011-12, and for [the one that is being played](#a-season-of-today); from 1998-99 on there are more clubs than the 26 that a league has room for. What went wrong on the way, and what helped, is in [SEASON-PACKS-LESSONS.md](SEASON-PACKS-LESSONS.md).

**The short way is the [league maker](PACK-MAKER-PLAN.md#what-the-page-can-do-now)**: *Real NHL season* makes the pack from the same files, on any computer and without the game's source. Numbers, logos and faces are added there too.
This page is the long way, with commands. It learns the ratings from your own copy of the game, looks for the photos itself and compares the statistics with a second source.

You need the game from its source with your own game files ([README](../README.md)), Python 3, and a Mac for the faces. An AI assistant that works with files on your
computer, such as Claude Code or Codex, can do most of the work: give it this page and the season. Look at its pictures yourself.

Everything goes into `private/`, which is not part of this repository. Logos and photos are not yours to give away.

The example is 1988-89. Write your own year in its place.

## 1. The statistics

Download the [Hockey Databank](https://www.kaggle.com/datasets/open-source-sports/professional-hockey-database) as a zip (free, with an account there) to `tmp/hockey.zip`. Then:

```bash
tools/season-pack.py start private/seasons/nhl8889 tmp/hockey.zip 1988
```

This makes a folder with:

| File | What is in it | Yours to do |
|---|---|---|
| `season.json` | The season and its teams | Look at `"original"` (step 3); lines, trades and ratings, if you like (step 5) |
| `numbers.csv` | The men of each team, those with the most games | Every jersey number (step 2) |
| `kits.json` | Home and road colors, up to 1993-94 | Colors for later seasons (step 3) |
| `logos/` | Nothing | Logos of the clubs that looked different in 1994-95 (step 4) |

## 2. Jersey numbers

No number is made up: the tool stops if one is missing. Wikipedia's article on a club's season often has them. Give your assistant this, with `numbers.csv`:

```text
Fill in the column number in the attached numbers.csv: the jersey number each man wore for that team in the NHL season 1988-89.

- A number belongs to a man, a team and a season. Do not take one from another season or another club.
- If he had two in that season, take the one of most games and say so in source.
- Write in source where it is from. Look in a second source for everyone you can, and for every two men of a team with the same number.
- Leave it empty if you do not find it. Never guess.
- Respect each site's robots.txt and terms.
Change no other column. Then tell me which are empty, and which have one source only.
```

Check the statistics against a second source, too. It lists each line that differs, the best players first:

```bash
tools/season-check.py private/seasons/nhl8889 tmp/hockey.zip
```

## 3. Jerseys

A club with `"original": true` in `season.json` looks exactly as in 1994-95, home and away, and its logo comes from the game. Take it away where that is not so.

For seasons from 1994-95 on, get the colors with the prompt in [GET-MORE.md](GET-MORE.md#team-colors), into `kits.json`. Its codes are those of `"data"` in
`season.json`. The gloves are as the pants. If they were not, add `"gloves": "164898"` to the kit.

## 4. Logos

With the prompt in [GET-MORE.md](GET-MORE.md#logos), into the folder `logos/`. The names are the `tag` and the `code` of `season.json`: `NHL89-CGY.svg`. Real files only.

The classic graphics have small logos in the manner of 1994. This makes them from the real ones, once the pack is there (step 6):

```bash
tools/classic-logos.sh private/packs/nhl8889
```

Look at `tmp/classic-logos-nhl8889.png`. Small letters and faces often need a retouch in a pixel editor, in the pack's folder `classic/`. A club that looked as in 1994-95 can have the
original game's: [PACKS.md](PACKS.md#logos-in-the-classic-graphics).

## 5. Trades, lines and ratings

You can leave this out. All three go into `season.json`:

```json
"moves": {"Dale Hawerchuk": "PHI"},
"ratings": {"Teemu Selanne": {"speed": 100}},
"lines": {"PHI": {
  "forwards": [["left", "center", "right"], ["", "", ""], ["", "", ""], ["", "", ""]],
  "pairs": [["left", "right"], ["", ""], ["", ""]]}}
```

- `moves` puts a traded man in the club that you want him in, by the code in `"data"`. Without it he is in that of his most games.
- `ratings` are as on his card, from 25 to 100 in steps of 5. Statistics do not tell speed or defense, so correct those of the best known men, each for a reason:
  an award, a skills contest, his rating in the original game.
- `lines` are first and last names. There are also `power` (two rows of five) and `kill` (two rows of four).

## 6. Make it and look at it

After new logos, faces or masks run `tools/roster-pack.py sum <pack>`: the game shows how much of each the pack holds (Extras > Roster packs).

```bash
tools/season-pack.py private/seasons/nhl8889 tmp/hockey.zip private/packs
```

```bash
tools/roster-pack.py check private/packs/nhl8889
```

```bash
tools/roster-pack.py report private/packs/nhl8889
```

```bash
tools/team-colors.py picture nhl8889 tmp/kits.png
```

The report tells what is still missing: logos, colors, statistics, faces, or a goalie who should start and does not. Give it several packs to compare them. To correct a color:
[GET-MORE.md](GET-MORE.md#team-colors). The last one draws every team, home and away, with its logos in one picture. Put it beside real ones: nhluniforms.com has a page for each season, and hockey cards
show the gloves. Add `--report` to the first command to see who is rated best.

The pack is in the game the next time you start it.

## 7. Faces

On a Mac. Two to three hours, nearly all of it waiting:

```bash
tools/face-photos.py find nhl8889
```

```bash
tools/face-photos.py choose nhl8889
```

For a season near 1994-95, if you have faces that are for everybody (`private/faces`), add `--general`: a man who has one keeps it.

Look at the sheets in `private/photos/nhl8889/` and fill in hair and beards in `choice.csv`. [GET-MORE.md](GET-MORE.md#faces) has the prompt for that and what to look for. Then:

```bash
tools/face-photos.py make nhl8889
```

From about 1986-87 to 1993-94 nearly everybody has a portrait. In later seasons the photos are mostly from games, with a helmet. Expect a photo of five men in six, and of nearly all the best ones.
Take more care with the stars and your own team: look at every photo of theirs in the folder and pick the best one yourself ([how](GET-MORE.md#faces)).

The starting goalies can have their own masks too, from one or two photos each: [GOALIE-MASKS.md](GOALIE-MASKS.md). They show only large shapes and colors, so this comes last.

## 8. Play it elsewhere

```bash
tools/roster-pack.py zip private/packs/nhl8889 nhl8889.zip private/packs/nhl8889/logos --faces
```

Install the zip under Extras > Roster packs, also in the browser. For a game that others can download, leave out `--faces` and the logos.

## A season of today

The Hockey Databank ends in 2011-12. For a pack of today's rosters, however it was made, this brings in the numbers:

```bash
tools/recent-season.py nhl2627 2025 tmp/hockey.zip --also intl2627
```

`2025` is the last full season, 2025-26: its statistics go on the cards, with the play-offs, as the original shows those of the season before. The ratings follow three seasons: the one before, that one and the one that
is being played, which counts the most. What a rating means is still learned from the original game and the Databank, so the best of today are as good as the best of 1994, and no better.
Look at what it says, then run it again with `--write`. `--also` gives the same men the same ratings in a second pack.

It tells you:

- who has no game in these seasons, so that he keeps the ratings he has,
- who plays for another club by now. It moves nobody,
- whose plus/minus or wins it could not check on Wikipedia. A goalie's wins you can write into `private/seasons/<id>/recent.json`, and there you can correct a rating:

```json
{
  "ratings": {"Connor McDavid": {"speed": 100}},
  "goalies": {"Spencer Knight": [19, 25, 11, 3]}
}
```

The four numbers are games won, lost and lost in overtime, and shutouts. To bring a pack up to date later in the season, take `skaters-`, `goalies-` and `teams-` of the newest year out of `tmp/recent-season/` and run it again.

The statistics are from [MoneyPuck.com](https://moneypuck.com/data.htm), free for non-commercial use when it is named as the source, and from Wikipedia. NHL.com does not allow collecting its data.

**Faces** work as in step 7, in another order. Today's stickers and cards show whole men with helmets, so the free photos of Wikimedia Commons come first:

```bash
tools/face-photos.py find nhl2627 --commons
```

Then `choose`, and the same `find` once more: for men without a good photo it now looks through all photos of them there. Then `find nhl2627 --stickers`, `choose --better`, and last `find nhl2627 --cards --missing` for those who still have none.
