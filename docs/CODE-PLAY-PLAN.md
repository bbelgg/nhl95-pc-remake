# Play a friend with a code (plan, 2026-12-31)

Goal: two people who have the game in a browser can play each other without anyone running a server.

Status: a plan. Nothing is built. It comes after the repository is public.

## What the player sees

The menu has **Play a friend** in every browser version, also in one without Online.

1. Anna chooses **Invite a friend**. The game shows a code of about 150 characters and has copied it. It goes to Ben
   in any chat.
2. Ben chooses **I have a code** and pastes it. The game shows a reply code, copied too, to send back.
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
`GAME_VERSION`, a number that ties a reply to its invite, and a checksum, they are about 110 bytes, or 150 characters.

A wrong paste gets its own message: not a code, cut short, your own code, an invite where a reply belongs, a reply
to another invite, another version of the game.

A code comes from a stranger's hands. It is read field by field into our own description, never passed on as it is.

### 2. A link that waits for people (`net/DirectLink.gd`)

- Today it gives up after 25 s. Here Anna's side waits until the page is left.
- Measured in Chrome on 2026-12-31, both ends on one computer, with the inviter's address silent: after 15 s Ben's
  browser calls the connection failed. When the reply came after 25, 35 and 45 s, it opened all the same, in under
  0.1 s. So "failed" must not end the link before the reply is in. `DirectLink.poll` closes it now.
- Not known: Firefox, Safari, and whether a home router keeps its opening for as long as a chat takes. If one of
  them does not wait, Ben's page has to say how long the reply is good for.
- A second channel for the room that keeps order and loses nothing. The match's channel may lose messages.

### 3. A room without a lobby (`net/CodeRoom.gd`)

A `LobbyClient` whose `send()` goes to a small room keeper in Anna's page instead of a server. The keeper answers with
the lobby's own messages (`joined`, `lobby_update`, `launch`), so `OnlineScreen` and the match stay as they are. It
needs these: `set_match_caps`, `set_ready` with the pick, `start`, `match_state`, `leave`. Ben's messages are checked
as the lobby checks them: only a player's own seat, only the creator starts.

`MatchRoute` always answers "direct" here. "Always use the server" and the server's delay are not shown.

A closed page is noticed by the link going silent. With a lobby the lobby tells it at once.

### 4. Pasting in the browser

The game has no paste field, and a browser gives the clipboard only to a real one. `tools/web/shell.html` gets a small
panel with a text field and two buttons, opened from the menu. It works with keys and mouse. With a controller only,
a keyboard is needed for this one step.

### 5. The public address

Behind a router a browser needs a STUN server to learn its public address. The own site has one. For others:

| Choice | For | Against |
|---|---|---|
| A free public one as the default, named in the settings (recommended) | Works between homes at once | A company outside sees the player's IP address, when a code is made |
| None as the default | Nothing leaves the computer | Works in the same home network, and rarely between homes |

Whichever it is: one setting for whoever builds the page, a row in [ENVIRONMENT.md](ENVIRONMENT.md), and a line on
the page itself. Nothing is asked of the STUN server before the player chooses Invite or I have a code.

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
| 1 | The code and the waiting link, with a bare trial page | Two browsers connect by codes 1 and 5 minutes old, in Chrome, Safari and Firefox, and between two homes |
| 2 | `CodeRoom` | The room tests pass on it: `online_room_tests`, a match and a rematch without any server |
| 3 | The menu, the panel for pasting, the messages | `node tests/web/direct.mjs code` plays it with keys and pasted codes |
| 4 | [ONLINE.md](ONLINE.md), README, changelog | |

Step 0 costs an evening of two people and no code. If two ordinary homes do not connect, the rest is not worth building.
Step 1 is the second place to stop: it settles the unknowns above before the larger work.

`GAME_VERSION` stays as it is, because the match and its packets do not change. The live site is not touched before
step 3 is ready, and its rooms work as before.

## To decide

1. The STUN server: a free public one as the default, or none?
2. Does the own site show **Play a friend** too, or only versions without Online? Recommended: only those. The site's
   invite link does the same with one click.
