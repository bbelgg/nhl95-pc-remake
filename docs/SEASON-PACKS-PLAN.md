# Season packs plan (2026-12-31)

Goal: pick a season, such as NHL 86-87, press one button and play it, with that year's teams, players, ratings,
colours, divisions and schedule. No spreadsheet, no editing. Everything can be changed afterwards.

Status: **NHL 86-87 and NHL 95-96 can be played**, and [MAKE-A-SEASON.md](MAKE-A-SEASON.md) tells how to make another; `tools/season-pack.py` makes it from the command line (step 2 below). Nothing is in the
game's menus for making a season yet. The plan builds on [PACKS-PLAN.md](PACKS-PLAN.md) and makes packs of today's [`format` 1](PACKS.md), so it does not wait for
`format` 2.

## What NOSE4Web does, and what we do better

[NOSE4Web](https://nhl94dotcom.github.io/NOSE4Web/#help-realseason) edits NHL 94 ROMs. Its "Real NHL season" ranks each
player's statistics among that season's players, weighs the ranks with numbers fitted to EA's ratings, and hands the
ratings out in the original game's proportions. The idea is good and is ours to use. Its code is GPL-3.0 and this project is MIT, so **no code,
weights or season files are copied from it.**

| | NOSE4Web | Our season pack |
|---|---|---|
| Start | Open a ROM, pick a season, check where each team goes | Pick a season |
| Seasons | From 1967-68 | From 1909-10 in the data; NHL seasons first |
| Ratings | Steps 0 to 6, fitted to NHL 94 | 0 to 15, fitted to this game's own players |
| Logos, colours | Left to the user | Colours filled in; the 1994 logos where they fit |
| The statistics | Used for the ratings only | Also on the player cards, and they drive simulated games |
| Divisions, schedule | A schedule maker of its own on another page | Filled in: the real divisions and number of games against each opponent |
| Lines | From ratings | From games, points and shooting hand |
| Result | A changed ROM | A pack to share, in the browser too |

## Where the data comes from

This decides how automatic it can be.

| Source | Covers | Terms | Verdict |
|---|---|---|---|
| **Hockey Databank** ([Kaggle copy](https://www.kaggle.com/datasets/open-source-sports/professional-hockey-database)) | 1909-10 to 2011-12, also the WHA | Free use, even commercial, if its notice is shown in full and prominently | **First choice** |
| [MoneyPuck](https://moneypuck.com/data.htm) downloads | From 2008-09 | Free for non-commercial use with credit | For later seasons |
| **[Hockey Summary Project](http://hsp.flyershistory.com)** | Every game of nearly every season from 1965-66: dates, home and away, scores. Numbers in some seasons | Free use if its notice is shown in full and prominently | **For the schedule and numbers** |
| [Hockey-Reference](https://www.hockey-reference.com/leagues/NHL_1987_numbers.html) | The numbers of each season from 1950-51 on one page | Data of single pages may be reused with credit. No competing database, no use with AI | To complete numbers, see below |
| NHL.com's data service | All, with schedule and old logos. Its numbers are not those of the season | Its [terms](https://www.nhl.com/info/terms-of-service) forbid unauthorized scraping and entering its content into a database | Not without permission |
| A CSV file of the player's own | Anything | The maker's responsibility | Always possible |

With the first two we can prepare one small file for each season and put it next to the game. Then nothing is scraped, it
works in the browser and offline, and it takes no waiting for a stranger's server. Reading NHL.com from the browser would not work
anyway: it does not send the headers that let another site read it. A program on the player's own computer could, but the terms
are the same there.

**Checked** (the Kaggle copy, 1.5 MB as a zip, SHA-256 `b8a235cf...`). It is good enough:

| | 1986-87 against the NHL's own figures | 1993-94 |
|---|---|---|
| Teams and their records | 21 of 21 the same | 26 of 26 (one is named differently) |
| Skaters found in both | 613 of 617; the rest differ in birth year or first name | 778 of 788 |
| Goals, assists, games | The same for 99-100 % | All the same |
| Shots, plus-minus | The same for 81 % and 52 %, but off by less than 1 on average | All the same |
| Goalies' shots against | Off by 3 of 800 on average | All the same |

- Height, weight, hand and birth year: there for everyone in both seasons.
- Shots and plus-minus: from 1967-68. Goalies' shots against: from 1982-83. Before that the formula does without.
- Divisions, special teams, play-off series and the games of each team against each other: there.
- **Jersey numbers: none.** They come from elsewhere, see the next section.
- 26 teams at most to 1997-98, so all those seasons fit in a league (up to 64 teams since 1 January 2027).
- One season is about 17 KB compressed, so all of them together are a small download.

### Jersey numbers

They have to be right, so none is made up. A number belongs to **a player, a team and a season**: men change it between seasons,
in a trade and sometimes in the middle of a season. Nothing is carried over from another year.

**1986-87 is done**: all 483 men of the pack have a real number, and so do the other 254 who played.

| | Men of the pack |
|---|---|
| Both sources have the number | 469 |
| Only Hockey-Reference has it | 14 |
| The two disagree | 0 |

- The Hockey Summary Project lists both teams' lineups with numbers in the Flyers' games. The Flyers met every team, so their
  80 games and the 1987 play-offs show 469 of the 483.
- The numbers on 20 jerseys pictured at nhluniforms.com are the same.
- 19 men wore two or more numbers. They get the one seen most, unless a team mate needs it and another real one is free.
- Three pairs of team mates have one number, worn at different times: Duguay and Quinn (Pittsburgh 10), Kumpel and McRae
  (Quebec 17), Derlago and Rooney (Winnipeg 18). Both keep it. The file has all numbers of each man.
- NHL.com and NOSE4Web are no source for this: there nobody who returned for 1986-87 has changed his number, and 63 numbers
  are shared within a team. They have Middleton as 9; he wore 16.

**Other seasons are harder.** Six Flyers games of each of eight seasons were looked at:

| Lineups with numbers | Seasons |
|---|---|
| Both teams | 1983-84, and 1986-87 |
| About 20 men a game, so one team only | 1974-75, 1979-80, 2003-04 |
| None | 1967-68, 1989-90, 1993-94, 1997-98 |

For those, Hockey-Reference has everything on one page a season. One page with credit is within its terms. Taking the pages of
all seasons comes close to the copying they forbid, so ask for permission before that. A season whose numbers are not known is
not offered as finished; its maker can give a CSV file.

## From statistics to a pack

1. **Teams**: all of the season's, with city, name, code, conference and division. 1986-87 has 21.
2. **Players**: for each team 2 goalies, 14 forwards and 7 defenders with the most games. A traded man goes to the team he
   played most for. The rest are left out: the pack format has no free agents.
3. **Ratings**: below.
4. **Lines**: by points and games, wings on the side of their hand. Power play by power-play goals, penalty killing by
   defensive awareness and short-handed goals.
5. **Statistics**: the season's real ones go into `career.db`. Player cards show them, and simulated games run on them
   without `RatingStats`.
6. **Numbers**: the real ones of that season and team, from the season's file. Never made up.
7. **Colours, logos**: below.
8. **Check and save**: the pack is read back with `RosterPacks` before it is offered.

### Ratings: what the test showed

Ratings were learned from the 606 players of NHL 94-95 found in the Databank's 1993-94. Each fifth of them was predicted from
the other four, so these are players the formula had not seen. One step is 5 points on the card.

| | Within 1 step | Within 2 steps |
|---|---|---|
| Offensive awareness | 73-76 % | 93-94 % |
| Stick handling | 74-75 % | 92 % |
| Passing | 59-68 % | 85 % |
| Shot power | 61-64 % | 82-88 % |
| Aggressiveness | 64 % | 85-88 % |
| Goalies' glove and stick | 57-68 % | 79-86 % |
| Skaters' speed | 57-61 % | 78-84 % |
| Skaters' agility, checking, defensive awareness | 49-59 % | 72-82 % |
| Shoot or pass, injury risk | 36-50 % | 58-74 % |

With the NHL's own figures the result was the same within a few points. Learning and rating a season take half a second.

The top of 1986-87 looks right: Gretzky, Dionne, Propp, Savard and Naslund among forwards; Bourque, MacInnis, Coffey and
Mark Howe among defenders; Hextall, Liut and Roy in goal.

**Strength of the teams.** The tool moves a team's players a little by its goal difference (`TABLE`). The ratings of a team then
follow the real points at 0.79; in the original game that is 0.74. Philadelphia has the best ratings (10.4), Edmonton is second (9.9).

- Six simulated seasons: Edmonton first with 98 points on average. The link to the real points is only 0.50, as simulated games
  run on the real statistics and not on the ratings. St. Louis, Chicago and the Rangers do too well, Philadelphia too badly.
- Real matches, computer against computer: four strong teams against four weak ones, 16 matches cut at about 13 minutes of the
  first period: 19-11 in goals, 233-190 in shots. Two whole matches ran to the end.

What has to get better before players make seasons themselves:

- Ranks hide how far ahead the best man is. The leader of a statistic needs a bonus by his lead.
- Speed, checking and agility are never measured by statistics. They stay a good guess, and the pack page says so.
- A few goalies reach 99-100 on the card. So does Roy in the original, so there is no limit.
- Eras without shots or plus-minus need formulas that do without them.
- Weight needs a line of its own: NOSE4Web's rule for NHL 94 is a step off on average here.

In the game the formula is to live in `sim/`, beside `RatingStats.gd`, and gives the same result on every machine. So two players who make
NHL 86-87 on their own have the same pack and can play online without sending it. A test keeps this true for desktop and browser.

## Colours and logos

**Colours** are what makes a season feel right, and no data source has them ready. They are made once, by us: a table
with club, first year, last year and the kit's eight colours, stripes and pads, for home and away. A kit lasts for years, so each
entry serves many seasons. Classic palettes come from the same colours (`NosewebImport.role_record`). A season without an entry
takes the club's nearest one and says so.

**1986-87 is done**: 21 kits, home and away, drawn with the game's own 3D player and compared with the pictures at
[nhluniforms.com](https://nhluniforms.com). Those pictures are only looked at, never copied. Teams wore light at home and dark away.
1983-88 means the seasons from 1983-84 to 1987-88.

| | Home | Away | Pants | The same in |
|---|---|---|---|---|
| Boston | White, gold and black | Black, gold socks | Black | 1983-88 |
| Buffalo | White, blue shoulders | Blue, gold stripes | Blue | 1983-87 |
| Calgary | White, red and yellow | Red, yellow and white | Red | 1984-87 |
| Chicago | White, black and red | Red, black helmet | Black | 1983-88 |
| Detroit | White, red sleeves | Red, white stripe | Red | 1986-87 |
| Edmonton | White, blue shoulders | Blue, orange shoulders | Blue | 1983-88 |
| Hartford | White, green and navy | Green, white and navy | Green | 1985-89 |
| Los Angeles | **Gold**, purple shoulders | Purple, gold shoulders | Purple | 1986-87 |
| Minnesota | White, gold, green and black | Green, white shoulders | Green | 1984-87 |
| Montreal | White, red shoulders | Red, blue chest band | Blue | 1984-90 |
| New Jersey | White, red and green | Red, green shoulders | Green | 1985-87 |
| NY Islanders | White, blue and orange | Blue, white and orange | Blue | 1985-90 |
| NY Rangers | White, blue and red | Blue, white and red | Red | 1980-87 |
| Philadelphia | White, orange shoulders | Orange, white shoulders | Black | 1986-90 |
| Pittsburgh | White, gold sleeves and helmet | Black, gold sleeves | Black | 1986-87 |
| Quebec | White, blue hem | Blue, white hem | Blue | 1986-87 |
| St. Louis | White, gold and blue | Blue, white and gold | Blue | 1985-87 |
| Toronto | White, blue shoulders | Blue, white shoulders | Blue | 1986-87 |
| Vancouver | **Yellow**, red and black | Black, red and yellow | Black | 1986-87 |
| Washington | White, red shoulders | Red, white shoulders | Navy | 1985-87 |
| Winnipeg | White, navy shoulders | Navy, white shoulders | Navy | 1984-87 |

What today's 11 stripe patterns cannot draw: Quebec's lilies, Washington's stars, Vancouver's V on the shoulders, Minnesota's third
(black) stripe at home, and the exact width and order of some stripes. The lilies, stars and V are worth adding, as they are what
people remember. The dark blue of Buffalo, the Islanders and St. Louis is the game's own 1994 blue, lighter than in the pictures.

**The scoreboard's crest** is another thing than the logo: the game finds the 1994 crest by the team's code, also for a pack. The
tool gives it its 1994 colours, or those of `crest` in `season.json` (New Jersey green, Los Angeles purple and gold). So
Los Angeles, Pittsburgh and Winnipeg show a later crest than theirs of 1986. Minnesota has none.

**Logos** are never drawn or shipped:

1. The player's own 1994 game files, where the logo was already the same. By the years in the NHL's file names that is 10 of the 21 teams of 1986-87:
   Boston, Buffalo, Detroit, Edmonton, Montreal, both New York clubs, Philadelphia, Quebec and Washington.
2. A folder of the maker's own pictures: `HFD.png` or `Hartford Whalers.png` is found by itself.
3. Otherwise **a badge of our own**: the team's letters, such as HFD, in its colours on a plain shield or circle. The game makes
   it by itself, so no team is without a mark. It must not look like the real logo.

A maker who wants more can have an image generator draw an **original** emblem. The page offers a prompt filled in for the team:

> Original hockey team emblem for a Hartford team. A sea animal seen from the side, bold flat shapes, thick outline, green, navy and
> white only. No letters or words. Transparent background, square, readable at 32 pixels. Do not copy or resemble the logo of
> any existing or former team.

A redrawn real logo is still the club's trademark, so the prompt never names the club's logo or nickname.

**1986-87 has all its logos**, which are not in this repository: real files of those years for the other 11 teams, in `private/seasons/nhl8687/logos/`, from where
the tool copies them into the pack. Their sources are in `logos.csv` beside them. [SportsLogos.net](https://www.sportslogos.net) lists logos and jersey versions by season
and its robots.txt lets scripts read those pages; Wikimedia stopped a script after some twenty files. Many teams wore another
version on the dark jersey (`-dark`). One on a bright green jersey has to be `-chest-dark`, as the game takes that green for a light one.

**Faces**: none by default. The maker can add them later as an add-on.

## Playing the season

"Play NHL 86-87" makes the league with everything filled in.

| | Now | Needed |
|---|---|---|
| Teams | Up to 26 | Fits all NHL seasons to 1997-98. Since 1 January 2027 a league takes up to 64. |
| Divisions | Set by hand | From the pack, with their names |
| Games | One number for division, conference and others | A number for each pair. 1986-87: 8 in the division (7 in the Patrick), 3 against the rest: 80 for everyone, 840 in all. The Databank has the same numbers. |
| Dates | Run out after 92 days: the custom schedule does not turn from December to January | A small fix, as the league file itself holds spring dates |
| Play-offs | By the overall table | By division, four from each, as in 1986-87 |

The Hockey Summary Project lists all 840 games of 1986-87 with date, home team and score, so the league can follow the **real
schedule**. It has nearly every season from 1965-66.

## For the player

**Extras > Packs > Make a season**

1. A list of seasons with the champion and the number of teams.
2. *Make*. The page shows teams, best players and what is missing, such as "11 teams without a logo".
3. *Play a match*, *Play the season*, *Change* or *Share* (one zip).

Changed players are kept apart from the made ones, so that a better formula can be used later without losing them.

**Other leagues**: the same maker takes a CSV file with statistics in place of ratings. Name, team, position, games, goals
and assists are enough. So an old SM-Liiga season needs a table, not ratings for 400 men.

## IDs

`id` is `nhl8687`. A pack needs a set number from 1 to 250 for saves and online. A season has a fixed one, its first year less 1860:
126 for 1986-87. So it is the same for everyone and never meets the four packs (1 to 4).

## Rights

- The Databank's notice goes to the pack's page, the credits and `PROVENANCE.md`. The address in it is out of date but is
  part of the text. The Hockey Summary Project's notice goes to the same places:
  > The information used herein was obtained free of charge from and is copyrighted by The Hockey Summary Project. For more
  > information about the Hockey Summary Project please visit: http://hsp.flyershistory.com or
  > http://sports.groups.yahoo.com/group/hockey_summary_project/
- Hockey-Reference is credited for the numbers with a link to its page.
- Real clubs and players stay out of the public repository, as with the other packs. The code, the formula and the tests
  with invented statistics can be there. Whether the season files can is to be decided: the licence allows it.
- The formula is fitted to the original's ratings but holds none of them. Since 2027-01-01 the league maker has one of its own
  (`maker/core/rate.js`) with round weights, which needs no file of the game.

## Order

1. Done: the data is checked. The numbers and kits of 1986-87 are in `private/seasons/nhl8687/`, the test scripts in
   `tmp/season-test/` (not in git).
2. Done, a play-test is open: **NHL 86-87 from the command line.** It takes under a second and needs the player's own game
   files and the Databank's zip:
   `python3 tools/season-pack.py private/seasons/nhl8687 <databank zip> "<user folder>/packs"` (`--report` tells about the ratings).
   The pack goes to `user://packs`, not to `private/packs`, which every site build takes along.
3. **The league**: division names, games for each pair, January, play-offs by division.
4. **The colour table**, from 1979-80 to 1993-94 first: all of today's kinds of teams, no more than 26 in a league.
   In progress in `tools/season-kits.json`. It has the club codes of `view/hd/styles.gd`, not those of the Databank.
5. **In the game**: Make a season, on the desktop and in the browser. It needs step 3 of PACKS-PLAN.md (install and remove).
6. **More**: other decades, MoneyPuck's seasons, statistics from a CSV file.

After step 2 it is known whether the result is fun, before any menus are made.

## Open questions

- Numbers of the other seasons: ask Hockey-Reference for permission, or start with the seasons whose lineups are free?
- Which years first? The plan says 1979-80 to 1993-94.
- Can players get finished season packs from the site, or does everyone make their own?
