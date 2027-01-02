# A league played online with friends (plan, 2027-01-02)

Goal: you start a league, send your friends one link, and everyone takes a team. You play your games when it suits you, against each other
online and against the computer alone. Everybody sees the same table, results and statistics.

Status: a plan, nothing of it is built. Decided on 2 January 2027: the league is kept on our server (A below). The rules are still proposals.

## What it is like for the players

1. **Anna makes a Custom league as today**, with any roster set or a league of her own, and chooses *Play it with friends*. She gets a link.
2. **Ben and Carl open the link**, type a name and take a free team. Teams that nobody takes are the computer's.
3. **The league's page says what there is to do:** "Your next games: home to Ben, away to Frostport (computer)". Beside it the table, the
   results and who is on the page now.
4. **A game against the computer** is played at once, alone. Its result goes into the league for everyone.
5. **A game against Ben** begins when both are there: *Play Ben* opens the room that we have today, with the league's teams, lines, injuries and rules
   already set. After the match the result is in the league, without anybody typing it.
6. **The computer teams' games** are worked out by the game itself, as now.
7. After the last round come the play-offs and the Cup.

## What is there already

| | Now | Missing |
|---|---|---|
| Several people in one league | Each has a team, all on **one** computer | Each on their own |
| Order of the games | Strictly the schedule's: an unplayed game of one person holds up all others | Friends play when they can |
| Recording a game | `League.record_match`: once, with statistics, injuries and play-offs | Nothing. It is used as it is |
| A match between two people | The same on both computers, checked every second. Both have the full result at the end | Only teams of roster sets, not a league's own teams with their injuries and lines |
| Getting the looks | *Get Harbor League from Anna* in the room | Nothing |
| A place for the league | A folder on one computer | A place that all can reach |

## Where the league is kept

| | How | For | Against |
|---|---|---|---|
| **A. On our server (chosen)** | The site keeps the newest league. Each page gets it, and sends it back after a game | Always the same for all. Nobody has to be there at the same time. Works for the desktop game too | The lobby program has to learn it. Names of players and results are on the server |
| B. At the one who made it | Others get it from that browser when they meet | No server | If Anna is away, nobody's result arrives. If her browser's data goes, so does the league |
| C. Passed along | Whoever meets exchanges results | No server | Tables differ between friends for days |

**A**, because "the same table for all" is the point of it. The league is small: 8 teams with all 112 games played is 80 KB packed (measured). One of
32 teams and 1,344 games would be about 1 MB by that measure.

Only the league goes there: teams, players' names, ratings, lines, results and statistics. **Logos, faces and photos never do.** They go from friend to
friend, as now. Only people with an invite to the site reach it, and only those with the league's link see that league.

## How two results at once do not harm each other

The league on the server has a number that goes up with each change. A page that has a result gets the newest league, records the game in it, and
sends it back with the number that it started from. If somebody was faster, the server refuses, and the page does it again with the newer one. It still
has the result, so nothing is lost. After a match of two people both pages do this. The first one records it, and the other one finds the game played.

A result that could not be sent (no connection, a closed laptop) waits on that computer and goes at the next visit. The server keeps the last 20 versions of a league, so that a
mistake can be taken back.

## Rules to choose

| Question | Proposal | Why |
|---|---|---|
| In what order are games played? | Three rounds are open at a time. In those, each plays their own games in any order | Nobody waits for one person, and the table stays fair |
| A friend does not play for weeks? | Anna can hand the game to the computer: the other one plays against it, or it is worked out | One absent friend must not stop the league |
| Somebody leaves in the middle, or the connection breaks? | It does not count and is played again. Anna can instead give it to the one who stayed | Simple. Going on from where it broke can come later |
| Are games against the computer trusted? | Yes | It is among friends. The results list says who played what |
| Who can change settings, teams and rules? | Anna alone, and only what a league allows now | One person decides |
| Trades and moving players? | Not at first | They need both sides' yes and rules of their own |
| How does the game know who Ben is? | A secret key in Ben's browser, made when the team is taken. No password. If it is lost, Anna frees the team and Ben takes it again | No accounts to make or look after |

## Steps

| Step | Content | Size | Done when |
|---|---|---|---|
| 0 | The match between two homes, of [ONLINE-PACKS-PLAN.md](ONLINE-PACKS-PLAN.md) step 3 | Small | It works from home to home |
| 1 | **The league itself:** open rounds in place of the strict order, a league as one packed file with its number, a game recorded in a newer one | Medium | A test plays a season with four people's results in mixed order, two at once, and all four have the same league. Old leagues are unchanged |
| 2 | **A match of two league teams:** lines, injuries and rules from the league, both pages with the same result | Medium | Two Chromes play a league game, directly and on the server, and record the same |
| 3 | **The place on the server:** keep, get and send back with the number, keys for teams, the last 20 versions, limits | Medium, in the lobby program | Two pages that send at once lose nothing, also when the server starts again |
| 4 | **The pages:** *Play it with friends*, the link, taking a team, "your next games", who is here, *Play Ben* | Large | Two Chromes go from the link to a played game and the same table, with keys only |
| 5 | **A real league:** four teams, two or three friends, a few rounds | Small | They finish it, and say what annoyed them |
| 6 | The play-offs, and a friend who is away | Medium | A league comes to its Cup |

Steps 1 and 2 need no server and harm nothing if we stop there. Step 5 comes before the play-offs on purpose: if the friends do not like the way of playing,
that should be known early.

## Risks

- **Old leagues.** The order of games is loosened only for leagues with friends. Every league of one computer has to stay as it is.
- **Versions.** A newer game must read an online league that an older one made, or a season would end with an update. So the packed file says its version, and a
  test keeps an old one.
- **The match server has no league.** It gets the two teams as text, as it gets a pack's team now (`GuestTeam`). That text has to learn the teams of NHL 94-95
  and of a league, and it has little room to grow: 2,048 letters a team.
- **Changes to the lobby program** are in a branch that is not published, and putting them on the site restarts the lobby.
- **The server can lose data.** So each page keeps its own copy, and can send the league back.

## Not in it

Telling people by mail or phone that it is their turn, trades, a second season, watching others play, *Play a friend* by codes (it has no server), and public
leagues with strangers, where results could not be trusted.
