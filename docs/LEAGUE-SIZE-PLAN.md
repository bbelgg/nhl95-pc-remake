# Leagues of any size (2027-01-01)

Goal: a league takes as many teams as the players want, such as all 32 of NHL 26-27. Before, it took 26.

Status: all three steps are built. What came of them is under [Built](#built). This replaces the first two rows of the
roadmap in [PACKS-PLAN.md](PACKS-PLAN.md#leagues-of-any-size-roadmap).

## What was found

Only **Custom** leagues grow. An Original league plays the real 1993-94 schedule with the 26 clubs of the original and stays as it is,
with its calendar, awards, trades and statistics pages, which count on 26.

| | Measured or read | So |
|---|---|---|
| Making the schedule | 32 teams: 84 games each, 1344 in all, in 84 rounds, in 0.03 s. 64 teams: 70 each, in 0.1 s. All have the same number of games | Works already. Only its own check says 26 |
| Roster packs | 2 to 64 teams. NHL 26-27 has all 32, and they play single games | Nothing to do |
| Files of a league | `TEAMS.DB` is as long as the pack. `PINFO.DB` is a head and 30 bytes a team. Teams are kept as one byte everywhere | They only have to be longer. **No new file is needed**, unlike the roadmap thought |
| Schedule file | 1092 games of the season, then the play-offs from game 1092 on, a fixed place | The one real change, see below |
| Number 26 in the code of custom leagues | About 40 places, 26 of them in `sim/League.gd`; about 60 more go by the fixed place of the play-offs | One function in place of each number |
| A long season | After 92 rounds the dates run into a month 26. It happens today too, for instance with 16 teams and 8 games against each | The calendar has to turn from December to January |
| Simulating | 884 games with 26 teams: 5.7 s on the development Mac. A game costs more toward the end of a season. Not measured in a browser, which is slower | Find out why before 1344 games |

## How

**Size.** A league says itself how many places it has: the highest team number in it, and at least 26. Everything that says 26 asks the
league instead. The most is 64, as in a pack.

**The play-offs' place.** They begin after 1092 games, or after the season's own games when there are more. The number of games is
in `CUSTOM.DB` already, so a league needs no mark of its version. For every league that exists today the answer is 1092: old
leagues open, play on and are saved with the same bytes.

**No second limit.** The 1092 games and the 84 in a team's record stop being limits of a custom league. Nothing reads that list of 84
in a custom league.

## Steps

1. **The league itself** (`sim/`, `rosters/`): size, files, place of the play-offs, January. Tests: leagues of 27, 32 and 64
   teams from the first game to the champion, saved and opened in between; a league of the old kind has the same bytes as before.
2. **Everything around it** (`frontend/`, `sim/Speech.gd`):
   - Setup: a row *Add all teams*. Adding 32 one by one is slow.
   - The choice of a team when several people play: its list goes by the original's 26 places.
   - A match of a team beyond the 26th. The announcer's conference is read from a table of the original, and would read past its end.
   - The round and the game of a play-off series, which the announcer and the box score take from the game's number.
   - Long lists: standings, schedule and playoff tree with 32 teams. Checked in pictures.
   - Simulating: where the time goes, and a progress line if it stays long.
3. **The real thing**: all 32 of NHL 26-27 from the setup page to the Cup, on the desktop and in a browser. `MAKE-A-PACK.md` ("up to 26" in
   two places) and the changelog. The full tests, as this changes saved games.

Online play has no leagues, so `GAME_VERSION` stays.

## Risks

- **Old leagues.** The most important test. Leagues of each older kind are in the tests already.
- **The other work on `web-build`.** Central Registry changes to packs touch `rosters/RosterSets.gd` too, in the function that puts a
  mixed league together. They go in first; this branch takes them over before step 1 is finished.
- **A large league in an older version of the game** does not open there. It is kept.

## Built

- `League.places()`, `season_games()` and `all_games()` take the place of 26, 1092 and 1197. `original_number()` gives the original's number
  of a game to what still goes by it: the announcer, the box score, the rounds of a series.
- A season may have up to 164 games for a team (games played are one byte). The setup says so when a schedule is larger.
- The setup has *Add all*. The choice between several players' teams goes by the standings.
- In a custom league the announcer names the final only. The names of the other rounds are those of the original's two conferences.
- January follows December. Only the dates of seasons of more than 92 rounds are different from before.
- **Simulating** is about twice as fast: each game looked through all injuries of the season for every player. A season of 1344 games takes
  3.6 s on the development Mac, and gives the same results as before. In the game the computer plays a round or two at a time, so a progress
  line is not needed.
- **Saving** looked through the files of every game played, 77 ms at the end of a season of 1344 games. It takes 4 ms now.
- Tests: `BigLeagueTests`. Leagues of 4, 12 and 26 teams and the original league came out byte for byte as before the change.
- Played with the real NHL 26-27, from the setup page to the champion on the desktop; in a browser from the setup page into a match.

## After this

Each a piece of its own, in this order:

1. **Real divisions.** A pack's teams have a division (Pacific, Central, Northeast, Atlantic), but the setup splits teams by their order. NHL 86-87
   and 95-96 have theirs; NHL 26-27 has none filled in, so that pack needs a new version as well.
2. **Play-offs by conference or division**, 16 of 32 as in the NHL, and a length for each round. Until then the best 2 to 16 of the overall
   table play.
3. Groups and a final; the next season ([PACKS-PLAN.md](PACKS-PLAN.md#leagues-of-any-size-roadmap)).

The NHL's exact 82 games are not possible with one number for each kind of opponent: 4 in the division, 3 in the conference and 2
against the others make 84. That needs real fixtures.
