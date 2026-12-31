# Online UX plan (2026-12-23)

Goal: send a friend one link, both press one button, play, and recover when something goes wrong.

Status (2026-12-31): phase 1 is live since 23 December. Of phase 2, Leave match and Reconnect are done
([ONLINE.md](ONLINE.md)), and of Opponent gone the message. The takeover by the computer, the connection
sign, Pause and After the match are not started. "What it is like now" below describes the game before that work.

## What it is like now

Seen in the local web build (two tabs, room screens only, no match played) and read from the code:

1. In a browser everyone is called `web_user`, and every room is `web_user's room`.
2. Teams and match settings are chosen on **Play a game** and **Options** before you open
   **Online**. The room shows the settings but cannot change them. Period length showed 20 min.
3. The creator always plays home and can start at any moment. The other player has nothing to
   press.
4. There is no way to invite someone into a room. They must open Online and find it in the list.
5. Nothing tells you that someone is waiting, or has joined, unless you are on that screen.
6. A match has no pause and no leave. Closing the tab is the only way out.
7. If a player leaves mid-match, their player keeps skating in the last held direction and the
   match runs on. The computer does not take over.
8. A lost connection cannot be resumed. You end up back in the menus.
9. After the match you return to the room with "The match is over." No score, no rematch prompt.
10. Nothing shows ping or connection trouble.

## Features

Size: S = a small change, M = a few files with tests, L = a design of its own.
"Ships": **web** = web build only; **pack** = web build and server pack together, with a new
`GAME_VERSION`; **lobby** = the Rust lobby server (recomp-net-server).

### Phase 1: getting into a game

| Feature | What the player sees | Size | Ships |
|---|---|---|---|
| Real names | The name on your invite, editable and remembered | S | web + nginx |
| Room link | "Copy invite link" in the room; opening it goes straight into that room | M | web + nginx |
| Ready and start | The other player presses Ready; a short countdown; the creator cannot start over their head | S | web |
| Set up in the room | Period length, penalties, offsides, line changes and the other rules change in the room | M | web |
| Pick your side | Swap home and away (the lobby already has seat swapping) | S | web |
| Someone is here | Sound and tab title when someone joins; "1 room open" on the front menu's Online card | M | web |
| Controls at a glance | The room shows which keys or pad you will play with, with a link to change them | S | web |
| Clearer list | Each room shows who, which team, period length, waiting or playing; every refusal has a message | S | web |

Notes:

- A room link needs no lobby change: the room's id from the lobby is enough to join. The link only
  works for someone who already has an invite. `/join` would have to keep the room through its
  redirect (today it goes to `/` and drops everything else).
- A new friend still needs an invite from `tools/web/invite.sh`. Creating invites from inside the
  game is not planned.
- A browser pauses a hidden tab, so "someone joined" may not arrive while you are in another tab,
  and a match can start without you. Test this first; Ready covers the second case.

### Phase 2: during and after the match

| Feature | What the player sees | Size | Ships |
|---|---|---|---|
| Leave match | Esc (or the pad's menu button), confirm, back to the menus. **Done** | S | pack |
| Opponent gone | A message (**done**), then the computer takes their team | L | pack |
| Reconnect | "Reconnecting..." after a short network drop, then the match goes on. **Done** | M | web |
| Connection sign | Each player's ping in the room; a small icon in the match when the link struggles | S | web |
| Pause | A few timed pauses each, both see who paused | M | pack |
| After the match | Final score and main stats, Rematch and Swap sides | M | web |

Notes:

- Opponent gone: the takeover has to be part of the sealed input rows, so that every machine
  switches on the same step.
- Reconnect: from reading the lobby code, a relay ticket can be used again, so the client can
  reopen the connection by itself while the match process lives. Untested. The server ends a match
  60 s after the last player leaves the relay, and a solo practice room dies with its lobby
  connection.

### Phase 3: how it feels

Measure before changing anything: a few matches between two real computers through the VPS,
logging held-back frames, late rows and rollbacks. The one live two-bot run had about 5 % of frames
held back by the rollback cap and 16 late rows in 24052 steps. Possible tuning: a couple of steps of
fixed input delay, or a different rollback cap (`MAX_AHEAD`).

### Later, only if wanted

| Feature | Why not now |
|---|---|
| Rejoin after reloading the page | Needs resume support in the lobby, and the match state sent to the returning player |
| Chat | The lobby has it; a group of friends can talk elsewhere |
| Watching a match | The lobby refuses relay tickets to spectators |
| Private rooms, quick match | The site is invite-only and small |
| More than two players | See `ONLINE.md`, "6 vs 6" |

Capacity stays the same: the VPS runs 2-3 matches at once.

## Proposed choices

Change any of these before the work starts.

- Opponent gone: wait 15 s for a reconnect, then the computer takes over.
- Names: taken from the invite, editable in the game.
- "Practise against the computer" leaves the front list: it uses a server match slot, and a room
  alone can still start against the computer.
- Pause: two per player, at most 60 s each.

## Order of work

1. Real names, Ready, room link.
2. The rest of phase 1.
3. Leave match, connection sign, after the match.
4. Reconnect, then the server-pack changes together (takeover, pause) under one version bump.
5. Measure and tune.

Each step: tests in `tests/suites/NetTests.gd` and the screen tests, then
`node tests/web/online.mjs` before anything is deployed.
