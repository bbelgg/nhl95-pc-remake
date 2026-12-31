# Play a friend with a code (plan, 2026-12-31)

Goal: two people who have the game in a browser can play each other without anyone running a server.

Status (2026-12-31): steps 1 to 3 are built. A version without Online has **Play a friend** in its menu. Two Chromes went from
the menu to a match with keys and pasted codes, and played a match to its end and began a rematch, with no server running. The codes also
work between Chrome and Safari, whichever of them invites. Not tried: Firefox, two homes.

## What the player sees

The menu of a browser version without Online has **Play a friend** in its place.

1. Anna chooses **Invite a friend**. The game shows a code of about 140 characters, with a button that copies it. It goes to Ben
   in any chat.
2. Ben chooses **I have a code** and pastes it. The game shows a reply code to send back.
3. Anna pastes the reply. Within seconds both are in the same room as online today: own team and jersey, match
   settings, Ready, Start, rematch.

Both pages say what to do next, that the players' browsers will see each other's IP address, and that the page must
stay open. A code is for one connection. After a closed page or a lost connection new codes are needed.

## What works already

- A whole match between two browsers without the server: `DirectSession` on `DirectLink` ([P2P.md](P2P.md)).
- Setting up the link takes one message each way, with all addresses inside. Two codes are enough.
- Everything the room page knows of the lobby goes through `LobbyClient`: `send()` out, `_hear()` in.

## What is missing

### 1. The code (`net/LinkCode.gd`)

The browser's own description is about 590 characters. Only these parts differ from one to the next: the name and
password of the connection, the fingerprint of its key, and the addresses. Packed, with the kind (invite or reply),
`GAME_VERSION`, a number that ties a reply to its invite, and a checksum, they are about 100 bytes, or 140 characters.

A wrong paste gets its own message: not a code, cut short, your own code, an invite where a reply belongs, a reply
to another invite, another version of the game.

A code comes from a stranger's hands. It is read field by field into our own description, never passed on as it is.

### 2. A link that waits for people (`net/CodeLink.gd`)

- `DirectLink` gives up after 25 s. Here Anna's side waits until the page is left.
- Measured in Chrome on 2026-12-31, both ends on one computer, with the inviter's address silent: after 15 s Ben's
  browser calls the connection failed. When the reply came after 25, 35 and 45 s, it opened all the same, in under
  0.1 s. So "failed" does not end the link before the reply is in (`CodeLink._waits`).
- Not known: Firefox, how long Safari waits, and whether a home router keeps its opening for as long as a chat takes. If one of
  them does not wait, Ben's page has to say how long the reply is good for.
- A second channel for the room that keeps order and loses nothing. The match's channel may lose messages.

### 3. A room without a lobby (`net/CodeRoom.gd`, built)

A `LobbyClient` whose `send()` goes to a small room keeper in Anna's page instead of a server. The keeper answers with
the lobby's own messages (`joined`, `lobby_update`, `launch`), so `OnlineScreen` and the match stay as they are. It
needs these: `set_match_caps`, `set_ready` with the pick, `start`, `match_state`, `leave`. Ben's messages are checked
as the lobby checks them: only a player's own seat, only the creator starts.

`CodeRoute`, a `MatchRoute`, always answers "direct". "Always use the server" and the server's delay are not shown. What
Anna's page says of the room is checked too (`CodeRoom.tidied`), as it is another player's page and not a server.

Leaving the room ends the connection for both, and the page says who left. To play again takes new codes.

A page that closes or reloads says so itself (`pagehide`), and the match ended in 0.1 s in the test. When a browser or a
computer dies without a word, the link goes silent: the match shows "Nothing heard from Ben" and ends after 20 s.

### 4. Pasting in the browser

The game has no paste field, and a browser gives the clipboard only to a real one. `tools/web/shell.html` has a small
panel with a text field (`tools/web/code.js`), which `CodeExchange` opens from the menu. It works with keys and mouse. With a controller only,
a keyboard is needed for this one step.

### 5. The public address

Behind a router a browser needs a STUN server to learn its public address. The own site has one. For others:

| Choice | For | Against |
|---|---|---|
| A free public one as the default (chosen) | Works between homes at once | A company outside sees the player's IP address, when a code is made |
| None as the default | Nothing leaves the computer | Works in the same home network, and rarely between homes |

The default is `stun.l.google.com:19302`. `NHL95_WEB_STUN=HOST:PORT` builds the page with another one, `none` without any
([ENVIRONMENT.md](ENVIRONMENT.md)), and `?stun=` in the address goes before both. The page names the server. Nothing is asked of the STUN server before the player chooses Invite or I have a code.

## Trying step 1

Both people open the page of the same version, one with `?linkcheck=invite` and the other one with `?linkcheck=reply`
(`net/CodeCheck.gd`), and pass on the codes. The page says how many of 600 test messages came. `&stun=HOST:PORT` names
another STUN server than the page's. On one computer it takes two browsers, because the
game runs in one tab at a time.

`node tests/web/code.mjs` does the same with two Chromes, wrong pastes included, and a reply that comes after 35 s
(`LATE=300` for five minutes) while the one who invited can't be reached.

## Trying step 2

With `?online=invite` and `?online=reply` in place of `linkcheck` the same codes lead to a room without a lobby and at once to a
match (`App._online_dev`). `&matches=2` plays a rematch, `&period=` and `&settings=` are those of
[ENVIRONMENT.md](ENVIRONMENT.md). `node tests/web/code.mjs match` plays a short match to its end, then a rematch that Ben leaves by closing
his page. `tools/test.sh code_room_tests` has the room's page, forged messages and a lost connection, without browsers.

## Trying step 3

Build with `NHL95_WEB_ONLINE=0 tools/build-web.sh` and open the page: **Play a friend** is in the menu. `FrontMenu.open_friend` runs
it: `FriendScreen` is the page before the codes, `CodeExchange` the panel, and then comes the room's page of step 2.
`node tests/web/code.mjs menu` plays it with keys in two Chromes, and takes any build. `tools/test.sh friend_page_tests` has
the page and the panel without browsers.

The browser asks before it closes the page while a code is out or the room is open. Back asks too, because the code stops working.

## What it will not do

- **Play when the networks refuse.** Some routers, mobile networks and workplaces let no direct connection through.
  Passing the match on needs a server (TURN), and that is what this avoids. The page says so after 25 s from the
  reply, and suggests another network.
- **Find opponents.** There is no list of rooms.
- **Judge.** As in direct matches today, Anna's browser runs the match. This is for friends.
- **The desktop game,** at first. It needs Godot's WebRTC extension for each system, and could then use the same codes.

## Order of work

| Step | Content | Done when |
|---|---|---|
| 0 | A direct match between two homes, with the site as it is | "Connection: Direct", and a match played to the end |
| 1 | The code and the waiting link, with a bare trial page (built) | Two browsers connect by codes 1 and 5 minutes old, in Chrome, Safari and Firefox, and between two homes |
| 2 | `CodeRoom` (built) | The room tests pass on it (`code_room_tests`), a match and a rematch without any server |
| 3 | The menu, the panel for pasting, the messages (built) | `node tests/web/code.mjs` plays it with keys and pasted codes |
| 4 | [ONLINE.md](ONLINE.md), README, changelog (written with step 3) | |

Step 0 costs an evening of two people and no code. If two ordinary homes do not connect, the rest is not worth building.
Step 1 is the second place to stop: it settles the unknowns above before the larger work.

`GAME_VERSION` stays as it is, because the match and its packets do not change. The live site is not touched before
step 3 is ready, and its rooms work as before.

## Decided (2026-12-31)

1. The STUN server: a free public one as the default.
2. Only versions without Online show **Play a friend**. The own site's invite link does the same with one click.
