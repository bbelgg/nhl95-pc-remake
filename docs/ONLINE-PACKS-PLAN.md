# Packs online: one link, one key (plan, 2027-01-01)

Goal: you make a league, send a friend one link, and both of you play with its teams, logos and faces. Nobody sends files or explains
where to install them.

Status: steps 1 and 2 are built, with the choices below, and on the site since 2 January 2027 (version 12). Two homes, Firefox and Safari are
untried (step 3).

## What it was like before

A team of a pack travels with the player who chose it ([PACKS.md](PACKS.md#online)). The friend needs nothing, and the match is the same
on both computers. That part works and is on the site. It has not been played between two homes.

Three things were missing:

1. **The friend does not see the looks.** No logos, faces or masks: the scoreboard says STM where yours shows the storm cloud. The jerseys
   are right.
2. **The friend cannot choose a team of your league.** "My roster set" lists only what is installed on that computer. So two teams of your
   league meet only when both have the pack.
3. **Getting the pack is work outside the game:** save a file, send it in a chat, find it, Extras, Roster packs, install. The same
   again for each new version. The room says at most "Needs the roster pack harbor_league".

## The idea

One new row in the room, for whoever does not have the other player's pack, or has another version of it:

> **Get Harbor League from Anna** (version 3, 7 MB)

One key. It comes straight from Anna's computer, with a bar that shows how far it is, and is installed like a pack from a file. Then all three
gaps are gone at once: the looks are there, its teams are in "My roster set", and it stays for the next time, also offline.

Nobody has to take it. Without it the match is as today.

## How it goes

| | |
|---|---|
| The way | The direct connection that two browsers in a room have already ([P2P.md](P2P.md)), with a second channel that loses nothing. Also in *Play a friend* by codes. No server keeps the pack or sees it |
| Size | Pictures are made smaller before they go, by the game itself. Measured: the faces of NHL 86-87 go from 62 to 8 MB, those of NHL 26-27 from 79 to 9 MB |
| Time | 12 MB take some 10 to 30 s: never more than 52 KB are on their way, so a long way between the two makes it slower. A pack without faces is there at once |
| During a match | Nothing is sent. What was not finished goes on after it |
| What is sent | The pack as it came. Changes in the Central Registry stay at home, as online |
| Checks | Those of a file (`PackInstall`): size, number of files, pictures by their heads, every value. A pack that breaks a rule is not installed, and the room goes on |
| The same pack here in another version | The room says what happens first: "It takes the place of your version 2" |
| Leagues under way | Keep their players, as after any update |

## Choices

| Question | Proposal | Why |
|---|---|---|
| Does Anna have to say yes each time? | No. Her room shows "My pack: my friend can get it", On or Off, and it starts On | She brought the team to this friend. Off is for a pack that she keeps to herself |
| Does it come by itself? | No, the friend presses a key | It is a download, and it changes what is in the game |
| Only the looks of the one team? | No, the whole pack | A team's looks would mend only the first gap, and need nearly the same work |
| Keep packs on our server instead? | No | Other people's photos and logos would lie on a server, and it needs storage, limits and cleaning up |

## What it does not cover at first

- **The desktop game.** It has no direct connection, so its player still needs the file. The room says so.
- **"Always use the server", and networks that let no direct way through.** The same. Passing the pack on through the server without
  keeping it would mend all of these (step 4).

## Steps

| Step | Content | Size | Done when |
|---|---|---|---|
| 0 | What is built now onto the site, page and match server together (done with version 11). A match between two homes with a team from the League maker | Small | Both homes play it, and the room says "Connection: Direct" |
| 1 | Built. Send and receive: the channel, the pack made smaller and packed, the bar, a broken connection | Medium | Two Chromes pass a pack of 60 MB of pictures on, and a cut connection leaves nothing half done |
| 2 | Built. The room: the row, the switch, the words for every case, teams of the new pack at once in "My roster set" | Medium | `tests/web/` plays it with keys: a link, Get, a team of the same league, a match with both logos. By codes too |
| 3 | Two homes again, Firefox and Safari | Small | It works, or the page says why not |
| 4 | Through the server for the desktop game and closed networks | Medium, needs the lobby program | Only if step 3 shows that people need it |

Step 0 comes first, because everything else stands on the direct connection, which has never been tried between two homes. If it seldom
opens there, step 4 has to come before step 2.

## How step 1 works

- `net/PackShare.gd` belongs to each `DirectLink`, with a channel of its own that loses nothing. The engine can only make a channel before the
  connection begins, so every link has it, and GAME_VERSION went to 12: an older page would take it for the match's. (13: less is on its way at once.)
- One side sets `offered` to the ID of a pack of its own, the other one calls `ask(ID)` and reads `state`, `through`, `name`, `version` and `why`.
  A pack that came with the game is never given: whoever has the same game has it too.
- `rosters/PackParcel.gd` makes the zip file by file while the first ones are already on their way: faces as WebP, masks exact, the rest as it is.
- The engine throws away what does not fit into its buffer for a channel (64 KB), even here. So the receiver says how much it
  has, and no more than about 52 KB are ever on their way. The buffer must not be made larger: the engine copies a message to a place of 64 KB
  without looking at its length, so a longer one from a changed page would overwrite the game's memory (it was 256 KB in version 12).
- Only `MatchRoute` moves it, which rests during a match. A tab in the background rests too: the browser stops its game.
- The pack stays in memory until all of it is there, then `PackInstall` checks it like a file, and that it is the one that was asked for. What is
  cut off begins anew.

## How step 2 works

- Each page says over the same channel what it offers: ID, name, version, digest and about how many bytes. It is the pack of the team that its
  player has chosen. What is on its way goes on when that player looks at another team.
- The room (`frontend/OnlineScreen.gd`) shows "Get ..." when that pack is not here, when it is newer, or when its players are others. The line under the rows
  says what it replaces, before the key is pressed. An older one never takes the place of a pack that came with the game.
- The row turns into the bar. The same key stops it.
- Installing reads all packs anew, which forgets the teams that came along with other players (`GuestTeam`): the room then takes the picks again and tells its own anew,
  and `FrontMenu` reads its lists and pictures. A match that starts in that part of a second waits for it.
- Where no direct way is to be had, a grey row says so, for a team that only came along. It also says when the other player keeps the pack.
- The switch is kept beside the player's name (`online.cfg`, `gives_packs`) and counts for all packs.

Tests: `tools/test.sh PackShareTests`, `node tests/web/share.mjs`, `node tests/web/share.mjs room codes`.

## After that

**A league played online with friends**: everyone has a team, matches are played online, and the table and statistics are the same for
all. It needs the same pack on every computer, so it stands on this. It is a plan of its own.
