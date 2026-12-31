# Direct matches between two players

Status: live since 24 December 2026 (steps 1 to 4). Not yet tried: a real match between two homes, Firefox and
Safari.

A plan for the same without any server is in [CODE-PLAY-PLAN.md](CODE-PLAY-PLAN.md).

## The idea

For two players who are closer to each other than to the server. The lobby, the room, the teams and
Ready stay as they are. The match runs in the room creator's browser instead of on the server, and
the other player's browser is connected straight to it (WebRTC). What counts is how long a player's
move takes to the other one: half the direct round trip, against half of both round trips to the server.

1. While the room waits, the browsers connect through the lobby's messages and measure the way.
2. At Start the creator's game takes the direct way when it is clearly faster than the way through
   the server. Otherwise, or when there is no direct way, the server hosts as today.
3. The creator's browser runs `Authority` without a match of its own (rows only) next to its own
   `NetClient` and `Rollback`; the other player's packets are the ones of [ONLINE.md](ONLINE.md).

## Steps

| Step | Content | State |
|---|---|---|
| 1 | Engine with WebRTC, `net/DirectLink.gd`, trial of the link | done, one computer only |
| 2 | A match over the link: `net/DirectSession.gd`, the authority at the creator, the two players' digests compared | done, one computer only |
| 3 | The room: the choice at Start, ping shown, "Always use server", the note about IP addresses, new `GAME_VERSION` | done, one computer only |
| 4 | A match between two homes | |

## The link (step 1)

- `net/DirectLink.gd`: the guest offers, the creator answers, one lobby `signal` each way (types 150
  and 151) with all addresses inside. The channel is unordered and never sends again, like UDP.
- The lobby passes these messages on only in a player-hosted room (`match_caps.host = "player"`), so
  a room has to wait as player-hosted and become server-hosted at Start when the direct way is not
  taken. The server needs no change.
- The STUN server on the site's server (coturn, UDP 3478) tells each browser its public address.
- Browsers only. The desktop game needs Godot's WebRTC extension.
- The engine: `module_webrtc_enabled` in `tools/web/engine_profile.py`, 12 KB more with Brotli. A
  build of this code needs that engine (`tools/build-engine.sh`): the two are deployed together.

`node tests/web/direct.mjs` opens two pages (`?linkcheck=create`, `?linkcheck=join:ID`, `&stun=HOST:PORT`)
that send each other 600 datagrams, every tenth of 1200 bytes. The lobby is 40 to 60 ms away each way,
the direct way goes through a UDP proxy. Measured in Chrome on 2026-12-24:

| Direct way | Lost on the way | Came | Out of order | Round trip | To the lobby | Open after |
|---|---|---|---|---|---|---|
| no delay | 0 | 600, 600 | 0 | 17 ms | 116 ms | 0.5 s |
| 8-12 ms each way | 1 % | 594, 593 | 2, 0 | 33 ms | 100-116 ms | 0.6 s |
| 50-70 ms each way | 3 % | 574, 575 | 46, 42 | 133 ms | 116 ms | 1.2 s |
| blocked | all | fails with a message | | | | |

## The match (step 2)

`net/DirectSession.gd` is a `NetSession` on an open `DirectLink`:

- The creator is a player like the other one, with prediction and rollback, and also runs the
  authority, its `referee`. That one only settles the rows; it has no match of its own, so the
  creator's machine does hardly more than a player's. The packets are those of a server match.
- The referee compares the two players' digests with each other (`Authority.digests` without a game).
- The creator's match clock counts at most 250 ms a frame. A page without frames (a hidden tab, a
  stall) stops the match for both, and it goes on where it was. A guest whose page stands still is
  played on substitutes and catches up, as on the server.
- `launch.match_caps.direct = 1` tells both that the match is direct (`LobbyClient.start(true)` sends it
  with the start). The lobby then counts no cost for it.

Without the menus: `?online=create&direct` and `?online=join:ID&direct`, also `&period=`, `&pick=`,
`&stun=`. Tests: `tools/test.sh direct_match_tests` (simulated way, both pages freeze once), and
`node tests/web/direct.mjs match rough` (two pages, a minute each, the creator's page frozen for 3 s
and then gone), `node tests/web/direct.mjs whole` (to the final score, up to ten minutes).

Measured in Chrome after 2400 steps, random keys on both sides (2026-12-24):

| Direct way | Player | Steps ahead of the sealed ones | Steps played again | Substitutes | Per frame |
|---|---|---|---|---|---|
| 8-12 ms each way, 1 % lost | creator | 3 | 316 | 10 | 1.0 ms |
| | guest | 5 | 806 | 18 | 1.0 ms |
| 50-70 ms each way, 3 % lost | creator | 3 | 286 | 12 | 1.0 ms |
| | guest | 12 | 1458 | 29 | 1.4 ms |

A whole match with 5 s periods and an overtime (17643 steps, 5 minutes) ended the same for both, with
no desync.

The creator's 3 was the same at any distance: the advantage of running the match. Since the evening of
2026-12-24 both have the same share of the delay (docs/ONLINE.md, "How it is made to feel like offline").

## The room (step 3)

`net/MatchRoute.gd` holds the link while two people sit in a room, and says which way a match would go:

- The one who joined offers, as soon as the room waits as player-hosted. The creator's page sees to
  that (`LobbyClient.wait_host`, `OnlineScreen._keep_host`), also after a match on the server. A link
  that does not open or dies is offered three times, 5 s apart.
- Each page measures its way to the server once a second and tells the other one over the link
  (`Wire.SERVER_WAY`). Direct is chosen when a move is at least 5 ms sooner at the other player that
  way: half its round trip against half of both players' to the server together. (Until the evening of
  2026-12-24 its whole round trip was compared with the slower player's to the server.) A link that is not open yet at Start means the server.
- The room shows it first in the match settings: "Connection" (Direct, Server) and "Delay", with the
  other way's beside it. It shows what a match started now would do; the creator's Start decides.
- "Always use the server" is on the Online page and in the room, for either player, and is kept in
  `user://online.cfg`. With it on, that player's browser makes no direct connection at all. The Online
  page says that a direct match shows the players' IP addresses to each other; the room says so again
  once the link is open. An invite link goes past the Online page, so there it is said only then.
- A direct match needs the room's leader in seat 0; otherwise it goes through the server.
- A player who leaves says so (BYE), which ends the match for both; the link stays. A match that has come
  apart (`SimDigest`) is told over the ice and logged, as on the server.
- The link stays open for a rematch. The creator tells the lobby that a direct match is over.
- After 1.5 s without news a line over the ice says so, in matches on the server too. A player who
  closes the page is out of the room at once, so the other one's match ends after 2 s of silence. A
  page that is only hidden, or offline, still has 10 s.
- `GAME_VERSION` became "4": a page of before cannot join the new rooms, and its player has to reload. The
  match server's pack may stay as it is: nothing of the match itself changed.

`node tests/web/direct.mjs menus server` plays the room with keys in two pairs of pages (a minute):
direct when it is faster, the server when it is not (200 ms of direct way) or when the one who joined
refuses, and a player who leaves. `node tests/web/direct.mjs rematch` plays a short match to its end
and starts another (about three minutes). Without the menus' choice: `tools/test.sh online_room_tests`.

## Putting it on the site (step 4, done 24 December 2026)

This is how it was done then. For a new version follow [RELEASE.md](RELEASE.md): the page and the match server's
pack go together whenever `GAME_VERSION` changes.

Only the page changed. The lobby server, the match server's pack and the site's configuration stayed.
Nobody's running match is cut off, but players who have the page open must reload it.

```bash
tools/build-web.sh                         # with the engine of tools/build-engine.sh (WebRTC)
HOST_PACK=<the live pack> node tests/web/online.mjs
NHL95_WEB_HD=1 tools/web/deploy.sh         # without NHL95_WEB_HD=1 the HD download disappears
```

To undo, point `current` back at the release before ([WEB.md](WEB.md)); the script keeps three.

Then two people in two homes, both reloaded: the room should say "Connection: Direct" within some
seconds. "Server (trying direct)" for 25 s and then "Server" means that their networks let no direct
way through. "Server" beside "(direct N ms)" means that the server is as fast.

## What to remember for the next steps

- Round trips are measured once a frame on both sides, so they read up to about 30 ms too long. The
  lobby answers at once, so its number has only one side's share. The choice at Start must allow for it.
- Datagrams do come out of order at a varying delay. `NetClient` takes only rows it lacks, so an old
  SEAL does no harm to them, but it does overwrite `slack` with an older value.
- A creator whose tab is hidden for more than 10 s has lost the match: the guest has given up
  (`NetSession.SILENT_MS`).
- The choice looks at round trips only, not at how many datagrams the direct way loses.
- Chrome stops asking STUN as soon as a way works, so a message can lack the public address. That is
  only when it is not needed.
- Not tried: two home networks, Firefox, Safari.
