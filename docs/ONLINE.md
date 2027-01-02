# Online play (design, stages 1 and 2)

Status: live on the invite-only site since 20 December 2026, direct matches ([P2P.md](P2P.md)) since
24 December. Two people play one match, one per team, in the browser or the
desktop app; one person can practise against the computer. The match runs on the server (a headless
Godot process per room, the "authority"); players send their controller and
see the match as the authority settles it. It reuses NHL 94 Online's lobby
and relay (recomp-net-server) and its authority model
(NHL94Recomp docs/HOST_AUTHORITY_PLAN.md), rewritten in GDScript.

## Why it works

`Sim.step(control_p1, control_p2, pressed_p1, pressed_p2)` is a pure
function of the match start and the two control bytes per step:
`pressed` is derived from consecutive control bytes (Controls.step), so one
byte per player per step (60 a second) is the whole input.
tests/suites/NetTests.gd checks that two runs with the same inputs give the
same `SimDigest` after every second of play, and that one different input
changes it. `?selftest` (web) and `NHL_SELFTEST=1` (desktop) print the digest
of a scripted minute, to compare machines (WebAssembly against arm64/x86-64).
`?selftest=rebounds` and `NHL_SELFTEST=rebounds` do it for ten minutes with a
dangerous goalie rebound on nearly every save (and Exaggerated envelope, Faster,
Harder, 1.3x passes), and for 11700 rebound directions computed on their own,
all 64 bits of each: both lines must be the same everywhere.

## Pieces

| Piece | Where | Notes |
|---|---|---|
| Lobby (rooms, seats, chat, start, launch) | recomp-net-server `/ws`, JSON text frames | game_name `nhl95`; `match_caps.host = "server"`; `match_caps.nhl95` carries the settings and the creator's choice of teams for the authority; each seat's `mod_offer.nhl95` its player's own team, cursor, position lock and lines |
| Relay | recomp-net-server `/relay?t=<ticket>`, binary frames | wire slot 0 is the authority, lobby seat k is slot k + 1; the relay prefixes each delivered frame with the sender's slot |
| Wire | net/Wire.gd | recomp-net framing so the relay routes it: 10-byte header (magic `N95\0`, type u16, session u32), body[0] = sender slot, FNV-1a 32 trailer, 14..1200 bytes, little-endian |
| Authority | net/Authority.gd, run by a headless Linux export | settles each seat's rows as they arrive and passes them on at once; a row still missing 6 steps after its deadline becomes the seat's last row with buttons released |
| Client | net/NetClient.gd + an input source for view/Main.gd | one step per physics tick, its row sent at once; keeps the settled rows |
| Rollback | net/Rollback.gd (stage 2) | shows the match at the player's own tick on predicted rows, goes back and plays again when a seal differs; off: steps only on sealed rows (stage 1) |

## Packets (recomp-net type numbers, so the relay's routing applies)

| Type | Direction | Body after the slot byte |
|---|---|---|
| HELLO 1 | all | slot_count u8, delay u8, version u8 (`GAME_VERSION`) |
| INPUT 4 | player -> authority only | first_tick u32, count u8, count control bytes (the newest rows, unacked ones repeated) |
| AUTH_SEAL 34 | authority -> all | through u32 (sealed through: every seat's row is settled), slack s8 per seat (time sync), then per seat: first_tick u32, count u8, rows (its settled rows, also those beyond `through`) |
| AUTH_ACK 35 | player -> authority only | held u32 (sealed rows it has), digest_tick u32, digest u32 (low bits of SimDigest at that step); none is sent before the player has row 0 |
| STATUS 36 | authority -> all, once a second | the step where a player's digest first differed and who, and per seat the seconds without a word from it (255: it has left) |
| BYE 37 | player -> authority | this player leaves the match |

One SEAL goes to every player, so its rows start at the first one that any player heard in the
last 3 s still misses. When more are missing than fit (a stalled server, a player who came late),
a second SEAL carries the oldest missing ones until that player has caught up. A player that
hears no SEAL for 10 s (45 s before the first one) ends its match: the relay keeps its
connection open when the room's server process is gone.

## Playing

Online on the front menu (frontend/OnlineScreen.gd): create a room (it takes
the rules, teams and stances of Play a game and Options, below called the
Exhibition screen's; its creator plays home), practise
against the computer (at once, with the Exhibition screen's teams), or join a
listed room. In the room each player changes their own roster set and team
with Left/Right (at first: the creator's Exhibition home team, the joiner's
Exhibition away team), and both see who has which team, each player's cursor,
position lock and whether its lines are edited, and the creator's match
settings. A creator alone also picks the computer's team and starts at once.
With two people the one who joined says Ready first; the creator's Start then
runs a 3 s countdown on both screens, which the creator can cancel and the other
can stop by taking Ready back. The server spawns the room's authority, both
players get a relay ticket, and the match runs with no pause or replay. After it
the room is still there for a rematch, which needs Ready again.

Esc, or the menu button of a controller, asks "Leave the match?" over the match, which goes on. The other
player is told at once and can leave too; the man of the one who left stands still. The computer does not
take the team over. In a room Esc asks too.

Somebody who joins while the creator plays sits in the room and is told that the next match is theirs; the
creator sees it over the ice. That a match has ended is told by the lobby only in its room list, so the
screen reads it there.

### When the connection drops

A player whose relay connection is lost or silent for 4 s opens it again with the same ticket, and the match
goes on from the rows that are missing. This takes no change on the server. The player gives up after 30 s
without a connection, or some 10 s after the relay answers when the match is gone. Two limits: with the lobby
connection also lost, the player's place in the room is gone after the match, and a room that is left empty
takes its match with it. When nothing connects at all, the Online page says why and has Try again.

The countdown is the creator's own: it puts `countdown: true` into
`match_caps.nhl95` (OnlineMatch ignores it) and, after the three seconds, takes
the word out and sends `start`, in that order: the lobby changes no choices
while a match runs. Ready is the lobby's own `set_ready`; the
lobby starts a room without it too, so only the creator's screen holds Start
back.

### Names

A player's name is the one typed on the Online page ("My name", kept in
`user://online.cfg`), else in a browser the one of the invite (the `nhl95_name`
cookie the site sets, [WEB.md](WEB.md)), else on the desktop the computer's user
name, else "Player" (net/PlayerName.gd). Somebody who would be "Player" is
asked for a name when the Online page opens (the shared invite names nobody,
[WEB.md](WEB.md)); Esc leaves it for the next time. A new name is told to the lobby with
another `hello`.

### Invite links

In a browser a room with a free seat has "Copy invite link":
`https://<site>/?room=<lobby id>`. Opening it goes straight to Online and joins
that room once the lobby has sent its list; the word then leaves the address, so
a reload does not join again. The link is for players who have an invite to the
site. For somebody new, add `&room=<id>` to their
`/join?invite=<token>` link: the site keeps the room through the redirect.

### Direct matches

Between two browsers a match may run at one of the players instead of on the server, when that is
faster: [P2P.md](P2P.md). What follows about packets and rollback holds for both.

Tests without the menus: `NHL_ONLINE=solo|create|join:ID` (`?online=` on the
web, `?lobby=` for another lobby address), `NHL_ONLINE_BOT=seed` for scripted
input, `NHL_ONLINE_PERIOD` for short periods, `NHL_ONLINE_PICK=set:team`
(`?pick=`) for the player's own team.

### Team picks

The lobby server knows nothing of teams; it passes two free-form objects on:

- A player's pick is `{"nhl95": {"set": s, "team": t, ...}}` (roster set index,
  team index in that set's database, and its own settings, see below; with a set from a pack also `pack`, the
  digest of its players, [PACKS.md](PACKS.md#online); a pack whose number is only this computer's has its ID as `set`, and `roster`, the team itself as text for a machine without the pack), sent as `mod_offer` of the op `set_ready` with
  the seat's present ready value. The lobby keeps it on the seat and shows it in
  every `lobby_update` and in the `launch` as `slots[i].mod_offer`.
- `match_caps.nhl95`, the creator's choices, hold all settings and a team for
  each side, and `packs`: `{"home": digest, "away": digest}` for teams from packs, with their texts in `rosters`. The leader alone in a room changes the computer's team there, with
  the op `set_match_caps`.

`OnlineMatch.from_launch` puts them together from the launch message, which is
the same on the server and on every player's machine: a person's valid pick
(`OnlineMatch.pick_of`) replaces the creator's team for that seat's side (seat
0 home, seat 1 away); a seat without a person or with no valid pick keeps the
creator's. The screen shows the teams by the
same rule from the room's state, so it shows what a match started now would
play. It sends a change at most every 250 ms, the last one always (at once
before Start), and again when the room still shows another value after 2 s.

Two players may have the same team, also the same all star team.

Players and the server's pack must be of the same `LobbyClient.GAME_VERSION`,
so the page and the pack are published together ([RELEASE.md](RELEASE.md)). It is checked in
three places: rooms of another version are shown but cannot be joined ("Reload the page"),
the room's settings carry it (`match_caps.nhl95.version`) and the match server refuses a room of
another one, and both ends say theirs in HELLO. The versions so far ("2" since the picks, "3" since the
settings below, "4" since direct matches, [P2P.md](P2P.md), which a "3" pack plays as well, "5"
since a player hurt for one period gets his places back at the next, which an older pack does not do, "6" since the fixes of the match and the checks above,
"7" since the announcer says other names, for which a match waits, and a missing roster set stops the start, "8" since the
roster sets are packs, whose digest goes with a pick: another one counts as missing, "11" since a pack can go by its ID in place of a number and a team of a pack travels with the pick,
"12" since two browsers have a second channel between them, for a roster pack). A page of "5"
that meets a "6" pack understands no refusal: it waits 45 s and says that the connection was lost.

### Which settings count

The room's creator decides, from its Exhibition screen as it was when Play
Online was opened (`FrontMenu.online_choice`): period length, penalties,
offsides, line changes, two line pass, injuries, shot power, speed, pass speed,
over glass shots, goalie envelope, goalie rebounds with its eight percentages,
and for each side goalie Auto/Manual, skaters, drop pass and the
hesitations. `OnlineMatch.config` makes them valid by the menus' own rules.

Each player has its own, for its side (`FrontMenu.online_own`): the jersey, the
cursor, the position lock with the locked player, and the edited lines with the scratches.
Seat 0 takes them from its Exhibition screen's home column, seat 1 from its
away column. They travel in the pick, only where they are not the defaults:

| Key | Value |
|---|---|
| `jersey` | Sim.JERSEY_*, only when it is not the side's usual one (home at home, away on the road) |
| `cursor` | Sim.CURSOR_* |
| `lock` | Sim.LOCK_* |
| `player` | the roster index of the locked player (LOCK_PLAYER only) |
| `lines` | the 0x30 bytes of the line table as hex; its last 8 are the scratched players |

- The jersey is chosen in the room too ("My jersey") and stays with another team.
  Both seats show a player in it (`KitPreview`), and a line tells when the two look
  alike. The computer's is the creator's choice for that side (`jersey_home`,
  `jersey_away`). It is only drawn: the match and the server do not use it, so
  `GAME_VERSION` stayed "4". A page of before the choice shows the usual jersey.
- The lines and the locked player go only with the roster set and team they were
  made for: with another team in the room the player has that team's own lines,
  and a lock on a player is Free.
- The computer's side plays with the creator's away column in the same way: it
  is in `match_caps.nhl95.cpu` as a pick, and counts only while nobody sits there
  and the computer has that team.
- Nothing received is trusted (`OnlineMatch.pick_from`, `lines_valid`): a line
  table needs the right size, existing players of the right kind in every place
  (a goalie only in the net), none twice in a line, pair or unit, no dressed
  player scratched, and enough skaters. What the team's own table has is always
  right. A value that is not valid counts as not sent, on every machine alike.
- The line editor lets a player stand twice in one line; online such lines count
  as not valid. The screen says so when it opens, and the team's own are played.
- A player's personal roster edits (user://data) stay out of online matches: every
  machine reads the installed files (`OnlineMatch.room_database`). Where the edited
  team has other players, its lines and locked player are left out too.
- Worst case about 170 bytes for a pick and 750 for the choices, and about 1,300 more for each team from a pack; the lobby drops
  a pick over 2048 and choices over 4096 whole (`OnlineMatch.PICK_MAX`, `CHOICE_MAX`).

A match writes the room's settings into MatchSettings, where the player's own menu
settings live, so `App.play_online_async` keeps those and puts them back after it
(`OnlineMatch.save_statics`). The music and sound switches are each player's own.

## What keeps the machines in step

- Only sealed rows decide the match; a seat's late row is replaced by the same
  substitute everywhere. A player may show steps played on predicted rows
  (Rollback), but goes back and plays them again on the sealed rows.
- Commands that are not the control byte (F1-F4 lines, F9 goalie) ride in the
  row (OnlineMatch.CMD_*).
- The announcer holds stoppages while it talks: online that time is counted
  in steps from the clip lengths (SpeechClock), so every machine needs
  XBRUCE2.VIV before the match (a web build waits for it).
- The setup is OnlineMatch.config: every setting is in the room's caps; the
  rosters come from the roster set's files, never a player's edited database.
- The dangerous goalie rebounds aim with an angle. The last bit of sin, cos and
  atan2 may differ between math libraries, so PuckLogic.rotated_direction uses
  only + - * / and sqrt, which are exact on every machine. Their random numbers
  come from the match's own seeded generator (OnlineMatch.rng, in MatchSnapshot).
- Nothing on one machine alone may change the match: the pause menu with its Game
  Settings and Edit Lines, the replay and the hotkeys do not open online
  (view/Main.gd `_physics_process` leaves for `_online_frame` first).
- HD or classic graphics is each player's own choice: the HD code only reads the match
  (docs/HD.md, Online; tests/hd/online.gd and tests/web/online.mjs check it).
- Each player and the server compare SimDigest every second (AUTH_ACK); the
  server logs any difference (`host-room: ... desyncs`). The players are told over the ice, in a direct
  match too.

## With or without

Online is in the menu only when there is a server for it (`App.has_online`):

- The browser version offers it when it was built with a site of your own in `private/site.env`. `NHL95_WEB_ONLINE=0`
  makes a site without online play, which needs no lobby and no match server, and `1` offers it without that file.
- The desktop game offers it when `NHL_LOBBY_URL` names a lobby, such as `ws://127.0.0.1:8765/ws`.
- A page without it offers it all the same when its address names a lobby (`?lobby=ws://...`), for a test.
- A browser version without Online has **Play a friend** in its place: two players connect with codes that they send each other in a
  chat, with no server of ours ([CODE-PLAY-PLAN.md](CODE-PLAY-PLAN.md)).

## Server side

The lobby program is [recomp-net-server](https://github.com/RetroPortingToolKit/recomp-net-server) with changes of our
own, in its branch `nhl95-host`. They are not published yet, and the program without them does not run the matches of
this game. In that branch `GAME_HOST_NAME`,
`GAME_HOST_EXE`, `GAME_HOST_ARGS` name a title whose rooms are run by a native
program. For NHL95:

    GAME_HOST_NAME=nhl95
    GAME_HOST_EXE=/opt/nhl95-server/godot          (Godot 4.6.3 Linux x86_64)
    GAME_HOST_ARGS="--headless --main-pack /opt/nhl95-server/nhl95.pck -- --host-room"

The pack is made by `tools/web/build-server.sh` and published by
`tools/web/release.sh` together with the page ([RELEASE.md](RELEASE.md);
the Server preset: everything the match needs, XBRUCE2.VIV included). The
program gets the launch JSON on stdin, logs to `NHL94_HOST_LOG_DIR`, and is
killed with the room.

NHL 95 has a lobby of its own on the server since 2026-12-31: the service `nhl95-lobby`, in the
folder `NHL95_LOBBY_DIR` of `private/site.env` ([WEB.md](WEB.md#the-site)), made by
`tools/web/install-lobby.sh`. It listens on 127.0.0.1:8768 only. The web site proxies `/ws`
and `/relay` to it, behind the invite cookie, so the page's own
address is the lobby and there is no other way in. Its log: `journalctl -u nhl95-lobby`; those
of the matches: `run/host-logs`.

## How it is made to feel like offline

Measured with `tests/bench/net_feel.sh` (half a minute): the real Authority, NetClient, Rollback and
Glide in a scripted match over simulated networks and screens, before and after 2026-12-24. "Even"
is the share of physics ticks that show exactly one new step (offline: 100 %); "jumps" are sudden
changes in how a skater or the puck moves, per minute, beyond those of the same match offline;
"lost" are rows of a player's controller that the match was played without, in a minute.

| Way (round trip to the server) | Even | Jumps | Lost |
|---|---|---|---|
| server, 24 and 30 ms | 86 % -> 99.8 % | 350, 380 -> 7, 7 | 1, 4 -> 0, 0 |
| server, 50 and 80 ms, a packet in 300 lost | 86, 66 % -> 99.9 % | 354, 867 -> 9, 9 | 31, 81 -> 0, 0 |
| server, 16 and 150 ms | 64, 52 % -> 100, 98.7 % | 725, 1204 -> 18, 30 | 16, 129 -> 0, 2 |
| server, 120 and 130 ms | 86, 84 % -> 99.6 % | 284, 415 -> 43, 38 | 119, 123 -> 1, 3 |
| server, 60 ms on bad wifi | 57, 53 % -> 99.9 % | 892, 868 -> 0, 0 | 50, 30 -> 0, 0 |
| direct, 120 ms apart | 91, 75 % -> 100 % | 232, 944 -> 10, 16 | 5, 2 -> 0, 0 |

- One step per physics tick (NetClient). The match used to follow a clock in real time, read whenever
  a tick ran: ticks come in uneven bunches, so some showed no step and others two. Now a tick is a
  step, as offline; when the player drifts from the clock, `pace` makes it 57 to 63 ticks a second
  until they agree again (view/Main.gd sets `Engine.physics_ticks_per_second`).
- Rows go on at once (Authority). A row used to wait for the seal of its step; now each seat's rows are
  settled and sent as they arrive, and the server's process reads the relay 240 times a second
  (`POLL_HZ`). `held()` counts the steps that all seats have, but Rollback corrects as soon as any
  seat's row differs from the guess.
- Late rows are waited for (`GRACE`, 6 steps, up to 10 for a seat whose rows still come late). That
  costs nobody any delay, because the others already guess and have the rows that are there. An empty
  seat and one that is silent for a second are not waited for.
- The delay is shared (`share`). A player far from the server used to guess much further ahead than
  one near it, in a direct match the guest everything and the creator nothing. The far player's clock
  now runs behind by half of the difference: both show the same step at the same moment and guess
  equally far, half of both round trips together. A player's own controls show at once in any case.
- The clock steers by the median slack, not the lowest one, so one late packet moves nothing.
- Corrections glide (view/Glide.gd `absorb`): what a correction moves stays where the picture has it
  and glides to its place in some 10 steps. The match itself is right at once.
- A player guesses at most `NetClient.MAX_AHEAD` = 24 steps ahead (0.4 s, before 12) and then stands still,
  controls too. A TCP connection stands still for about a round trip and 50 ms when a packet is lost.

The wire format did not change: a page and a server pack of before work with those of after.
Tests: `tools/test.sh authority_tests`, `pacing_tests`, `rollback_tests`, `direct_match_tests`,
`ingame_menu_tests` (the gliding).

Tried and left out: a web engine built for speed (`optimize=speed`) instead of size makes the match
only 7 % faster in Chrome and is 0.65 MB more to download.

## Rollback (stage 2, players only)

(The measurements in this chapter are of 2026-12-20, before the chapter above.)

Stage 1 shows a player's own input a round trip plus about 3 steps late (the
match steps only on sealed rows). With rollback (net/Rollback.gd, on by
default) the player's match runs at the player's own newest tick, the step its
send clock just sampled the controller for, so its own input shows at once.

- Prediction. A step whose rows are not all sealed is played on predicted rows:
  a seat's sealed row when it already has one (a seat's rows may arrive ahead
  of another's); the player's own seat: the row it sent for that step (the
  authority may still substitute it if it arrived late: compared like any
  other); every other seat: its last sealed row's control byte, without the
  command byte (a line change or goalie pull is sent once and never
  predicted). Measured in the loopback test (25 ms each way, 15 ms jitter, 2 %
  loss, 1800 steps, scripted pads): repeating the last control byte
  mispredicted 104 / 126 rows of the other seat, the authority's substitute
  (direction only, buttons released) 399 / 317, so a held button is predicted
  as still held.
- Snapshots (net/MatchSnapshot.gd, ~0.1 ms each since 2026-12-24, before 0.27; a step is 0.33). The
  state is saved before every predicted step whose number is a multiple of 3
  (`snap_every`) and before the first unsealed one (`snaps[t]` = the state
  before step t). Each frame the newly sealed steps are compared with the rows
  they were played on: equal ones are confirmed (the confirmed point moves on
  and snapshots older than the newest one at or before it are dropped; no
  restore); at the first that differs the match goes back to the newest
  snapshot at or before it (~0.28 ms), plays the sealed steps (up to 2 more
  than strictly needed) and then predicted ones again up to the present.
  Measured (loopback, 2000 steps): a snapshot before every predicted step
  0.94 / 1.15 ms a frame at 25 / 60 ms each way, every 2nd 0.77 / 0.94, every
  3rd 0.72 / 0.88, every 4th 0.70 / 0.85 with slower worst frames.
- Cap: at most `MAX_AHEAD` steps beyond the sealed ones; past that the
  match waits as in stage 1 (so at long latency the input shows up to the
  excess late). Behind (start, a stall): catches up as stage 1 does, 2 steps a
  frame, or all but 4 when more than 6 behind.
- Digests: SimDigest of a step that ends a second is taken when that step is
  played (and again whenever it is played again) and goes into the ACK only
  when the step is confirmed: so the authority only ever sees digests of
  sealed states. A digest takes ~0.4 ms (before 2026-12-24: 2.1).
- Sound and speech: a step's effects, songs and sentences play only when the
  step is newer than every step shown before (`advance(on_fresh)`); a step
  played again drops what it queued. A restore keeps the sentences the
  announcer has not taken yet (the snapshot's copy of SpeechClock.heard is
  stale) and the busy time (SpeechClock.left) from the snapshot. A sound of a
  mispredicted step may have played; its correction makes no sound.
- The end: a player sees the final whistle a few steps before the server
  (on predicted rows), so it stays 9 s on the final score, the server 8 s: a
  player leaving the room ends the server's process, which must log its
  `host-room: over` line first.
- Generic over the seat count: rows, predictions and misprediction counts are
  per seat (`client.seats`); only OnlineMatch.step still assumes two seats.
- Switch: `NHL_ONLINE_ROLLBACK=0` (desktop) or `?norollback` (web) plays as
  stage 1, to compare. The match log (`NHL_ONLINE` runs) prints rollbacks,
  steps played again and the time per frame.

Cost (tests/suites/NetTests.gd rollback_tests, this Mac, two players, 3000
steps, 15 ms jitter and 2 % loss each way; a step ~0.33 ms, a snapshot ~0.27
ms, SimDigest ~2.1 ms; stage 1 costs a step a frame, ~0.35 ms):

| One way | Ahead of the seal | Rollbacks / 3000 steps | Steps played again | Per frame | Slowest frame |
|---|---|---|---|---|---|
| 25 ms | 7.2 steps (max 10) | 198, 218 | 1583, 1745 | 0.73 ms | 7.7 ms |
| 60 ms | 11.3 steps (max 12; the cap held 1 % of frames back) | 200, 221 | 2396, 2665 | 0.89 ms | 9.7 ms |

The shown step is 2.7 (25 ms) / 4.7 (60 ms) steps ahead of the authority's
clock; with rollback off (stage 1) at 60 ms it is 6.6 steps behind it. A
correction costs a restore plus one step per step ahead (a few snapshots, and
a digest when a second's last step is among them): those are the slowest
frames, about 4-6 % of frames over 4 ms here with the scripted pads (they
change direction every 4-30 steps, so a correction comes 4 times a second).
The web build is about 3x slower: ~2.5 ms a frame on average and a correction
frame at 60 ms each way up to ~30 ms (a dropped frame). In the desktop app
(headless player, real rosters, `NHL_ONLINE=solo`) the numbers ran about 3x
those of the test process on the same Mac (snapshot ~0.9 ms, step ~1.1 ms):
probably the macOS scheduler (a process idle most of each frame runs on the
efficiency cores); stage 1 slows down the same way.

## Not done yet

Getting the other player's pack in the room: [ONLINE-PACKS-PLAN.md](ONLINE-PACKS-PLAN.md).

Spectators, joining a running match, pausing (an online match does not
pause), replays during the match.

## Future: 6 vs 6, every skater a person (2026-12-20)

A mode for up to 12 people, each controlling one skater or goalie. The network
side carries over: the lobby takes rooms of up to 12 seats, the authority keeps
one row stream per seat and seals each seat's rows on its own, and SEAL/INPUT
already carry a seat number. What would change:

- The match engine: Sim.step reads one controller per team and moves the
  controlled player with the puck (the original's model, the computer skates
  the rest). Each entity needs its own seat's input, no control switching,
  and the computer only for empty seats.
- OnlineMatch.step and the row format assume two seats (a row per team);
  they become a row per seat.
- The authority settles, waits for and shares the delay per seat already, for any number of
  seats: `share` puts everybody on the same step at the same moment.
- Rollback must predict every seat; a late row from any of the 12 forces a
  correction, so prediction quality and the snapshot cost matter more.
  net/Rollback.gd has no fixed seat count (OnlineMatch.step has).
- The relay's bandwidth grows with the seats (each seat's rows go to every
  player in a SEAL), still small: 12 seats x 2 bytes x 60 a second.
