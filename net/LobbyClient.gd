class_name LobbyClient
extends RefCounted
## The lobby of recomp-net-server (NHL 94 Online's server, docs/ONLINE.md): a WebSocket of JSON
## text frames, one object with an "op" each. This keeps the connection and the state a room
## screen needs; the screen sends ops and reads `events` (every message, in order) and the
## fields below. match_caps has who runs the match (host "server"; "player" with direct 1 for a
## match between the two players' browsers, MatchRoute) and the room's choices for OnlineMatch in
## match_caps.nhl95.

const GAME_NAME := "nhl95"
## "2": each player picks a team (OnlineMatch.pick_of); "3": Goalie Rebounds, and each player's own
## cursor, position lock and lines in its pick; "4": direct matches (docs/P2P.md); "5": a player hurt
## for one period comes back at the next; "6": the match rules and the packets of 2026-12-31; "7": what
## the announcer says of the newer sets' teams, which the match waits for, and missing sets; "8": picks
## and rooms say the version of their roster pack; "9" and "10": other
## rosters; "11": packs that players made go by their ID, and a team of a pack travels
## with the pick (GuestTeam); "12": a second channel between two browsers, for
## a roster pack (PackShare). It goes up with everything that changes how a match
## runs or what the packets say, also when only the rules changed: the page and the match server's pack
## then go out together. A whole number up to 255, in
## three places: here for the lobby, which keeps rooms of another version shut; in a room's choices
## for the match server's process (App._host_room); in HELLO between that and the players.
const GAME_VERSION := "13"
const CONNECT_MS := 15000.0        # a connection that does not come by then has failed

var url := ""
var ws := WebSocketPeer.new()
var player_id := ""
var display_name := ""
var server_hosting := false        # the server can host this game's rooms
var lobbies: Array = []            # the room list (lobby_list)
var listed := false                # the room list has come at least once
var lobby_id := ""
var room_name := ""
var room: Dictionary = {}          # the last lobby_update / created / joined of our room
var launch: Dictionary = {}        # the last launch of our room
var ticket: Dictionary = {}        # the relay ticket of that launch
var direct_launch := false         # that launch is of a direct match, which needs no ticket
var wait_host := "server"          # the room's host until the start (MatchRoute): "player" lets a link's messages through
var error := ""                    # the last error code
var by_code := false               # no lobby at all: a room between two players (CodeRoom)
var events: Array = []
var trace := false                 # print what the lobby says (App._online_dev)
var ping_every_ms := 20000.0
var _ping_ms := 0.0
var _now_ms := 0.0
var _dialed_ms := -1.0             # when poll() first saw this connection
var _rtts: Array = []                # the last round trips to the lobby (rtt)

func _init(lobby_url: String, name: String) -> void:
	url = lobby_url
	display_name = name
	if url != "":                      # "": no connection (tests)
		ws.connect_to_url(url)

func connected() -> bool:
	return ws.get_ready_state() == WebSocketPeer.STATE_OPEN and player_id != ""

func closed() -> bool:
	return ws.get_ready_state() == WebSocketPeer.STATE_CLOSED

## a new connection after one that failed or ended; the lobby gives this player another id, so the
## room it was in is gone for it
func retry() -> void:
	ws = WebSocketPeer.new()
	player_id = ""
	error = ""
	listed = false
	lobbies = []
	lobby_id = ""
	room = {}
	launch = {}
	ticket = {}
	direct_launch = false
	_ping_ms = 0.0
	_dialed_ms = -1.0
	_rtts.clear()
	ws.connect_to_url(url)

func send(msg: Dictionary) -> void:
	if ws.get_ready_state() == WebSocketPeer.STATE_OPEN:
		ws.send_text(JSON.stringify(msg))

## once a frame: reads what arrived (into `events` and the fields)
func poll(now_ms: float) -> void:
	_now_ms = now_ms
	if _dialed_ms < 0.0:
		_dialed_ms = now_ms
	ws.poll()
	if ws.get_ready_state() == WebSocketPeer.STATE_CONNECTING and now_ms - _dialed_ms > CONNECT_MS:
		ws.close(-1)
	while ws.get_available_packet_count() > 0:
		var msg = JSON.parse_string(ws.get_packet().get_string_from_utf8())
		if msg is Dictionary:
			_hear(msg)
			events.append(msg)
			if trace and msg.get("op") != "lobby_list":
				print("lobby: ", msg.get("op"), " ", JSON.stringify(msg).left(400))
	if ws.get_ready_state() == WebSocketPeer.STATE_OPEN and now_ms - _ping_ms > ping_every_ms:
		_ping_ms = now_ms
		send({"op": "ping"})

func _hear(m: Dictionary) -> void:
	match str(m.get("op", "")):
		"welcome":
			player_id = str(m.get("player_id", ""))
			var games = m.get("server_host_games", [])
			server_hosting = games is Array and GAME_NAME in games
			send({"op": "hello", "display_name": display_name, "game_name": GAME_NAME, "game_version": GAME_VERSION})
			send({"op": "list", "game_name": GAME_NAME})     # (every version's: OnlineScreen says which)
		"hello_ok":
			display_name = str(m.get("display_name", display_name))
		"lobby_list":
			listed = true
			var all = m.get("lobbies", [])
			lobbies = []
			if all is Array:
				for l in all:
					if l is Dictionary and str(l.get("game_name", "")) == GAME_NAME:
						lobbies.append(l)
						# The end of a match on the server is told in this list only
						if lobby_id != "" and str(l.get("lobby_id", "")) == lobby_id:
							room["playing"] = bool(l.get("playing", false))
		"created", "joined":
			lobby_id = str(m.get("lobby_id", ""))
			room = m
		"lobby_update":
			if str(m.get("lobby_id", lobby_id)) == lobby_id:
				room = m
		"launch":
			launch = m
			ticket = {}
			# The lobby takes everybody's Ready back now, and sends no update of the room for it.
			for part in ["slots", "match_caps"]:
				if m.has(part) and not m[part].is_empty():
					room[part] = m[part]
			var caps = m.get("match_caps")
			direct_launch = caps is Dictionary and int(caps.get("direct", 0)) == 1
			if not direct_launch:
				send({"op": "relay_ticket"})
		"relay_ticket":
			if m.get("ok", false):
				ticket = m
			else:
				error = str(m.get("error", "relay_ticket"))
		"pong":
			_rtts.append(_now_ms - _ping_ms)
			if _rtts.size() > 15:
				_rtts.pop_front()
		"left", "kicked", "lobby_closed":
			lobby_id = ""
			room = {}
		"error":
			error = str(m.get("code", m.get("error", "error")))

## another name from now on; hello_ok tells the one the lobby kept
func rename(name: String) -> void:
	display_name = name                # (not connected yet: the hello after welcome says it)
	send({"op": "hello", "display_name": name, "game_name": GAME_NAME, "game_version": GAME_VERSION})

## the median of the last round trips to the lobby in ms, -1 when there is none
func rtt() -> float:
	return DirectLink.median(_rtts)

## a room of this game; choice: OnlineMatch's settings for its match; host: who runs the match,
## "server" or "player" (the creator's machine)
func create(name: String, choice: Dictionary, host: String = "server") -> void:
	room_name = name
	send({"op": "create", "name": name, "game_name": GAME_NAME, "game_version": GAME_VERSION,
		"max_slots": 2, "display_name": display_name, "allow_spectators": false,
		"match_caps": _caps(choice, host)})

static func _caps(choice: Dictionary, host: String = "server", direct := false) -> Dictionary:
	var mine := OnlineMatch.with_packs(choice)
	mine["version"] = int(GAME_VERSION)
	var caps := {"host": host, "relay_via": "server", "nhl95": mine}
	if direct:
		caps["direct"] = 1
	return caps

## the room's choices replaced (its leader only)
func set_choice(choice: Dictionary) -> void:
	send({"op": "set_match_caps", "match_caps": _caps(choice, wait_host)})

## who the room says runs its match: "server" or "player"
func room_host() -> String:
	var caps = room.get("match_caps")
	return str(caps.get("host", "")) if caps is Dictionary else ""

## the room's choices for its match (OnlineMatch.config reads them), {} when unknown
func room_choice() -> Dictionary:
	var caps = room.get("match_caps")
	var c = caps.get("nhl95") if caps is Dictionary else null
	return c if c is Dictionary else {}

## how many versions a room of the list is ahead of this page (negative: behind)
static func ahead(listed_room: Dictionary) -> int:
	return int(str(listed_room.get("game_version", GAME_VERSION))) - int(GAME_VERSION)

## a room's launch is of this version of the game; a room of before "6" does not say its version
static func plays(launch_message: Dictionary) -> bool:
	var caps = launch_message.get("match_caps")
	var c = caps.get("nhl95") if caps is Dictionary else null
	var v = c.get("version") if c is Dictionary else null
	return (v is int or v is float) and int(v) == int(GAME_VERSION)

func join(id: String) -> void:
	for l in lobbies:
		if str(l.get("lobby_id", "")) == id:
			room_name = str(l.get("name", ""))
	send({"op": "join", "lobby_id": id, "game_name": GAME_NAME, "game_version": GAME_VERSION,
		"display_name": display_name})

func set_ready(ready: bool) -> void:
	send({"op": "set_ready", "ready": ready})

## this player's own team for the room's match, with its cursor, position lock and lines
## (OnlineMatch.pick_from): the lobby keeps it on the seat (mod_offer) and shows it to everyone in
## lobby_update and launch
func send_pick(pick: Dictionary, ready: bool) -> void:
	send({"op": "set_ready", "ready": ready,
		"mod_offer": {"nhl95": OnlineMatch.pick_with_pack(pick)}})

## the team the person on a seat picked, {set, team}, or {} (OnlineMatch.pick_of)
func pick_at(slot: int, dbs: Dictionary = {}) -> Dictionary:
	return OnlineMatch.pick_of(seat(slot), dbs)

## a seat of our room with a person on it, else {}
func seat(slot: int) -> Dictionary:
	for s in room.get("slots", []):
		if s is Dictionary and int(s.get("slot", -1)) == slot and str(s.get("player_id", "")) != "":
			return s
	return {}

## the seat this player has (0 home, 1 away), -1 when the room has not told yet
func my_slot() -> int:
	for k in 2:
		if player_id != "" and str(seat(k).get("player_id", "")) == player_id:
			return k
	return int(room.get("local_slot", -1))

func my_ready() -> bool:
	return bool(seat(my_slot()).get("ready", false))

## a message for one player of our room (DirectLink's offer and answer)
func signal_to(player: String, type: int, text: String) -> void:
	send({"op": "signal", "lobby_id": lobby_id, "to_player_id": player, "type": type, "flag": 0, "text": text})

## the leader: the match on the server, or on the players' direct link (DirectSession). With two
## people the start itself says which, because the room waited with wait_host
func start(direct := false) -> void:
	if seated() < 2 and room_host() != "player":
		send({"op": "start"})
		return
	var choice := room_choice().duplicate()
	choice.erase("countdown")
	send({"op": "start", "match_caps": _caps(choice, "player" if direct else "server", direct)})

## the leader, after a match that nobody else plays on: the server cannot see the end of a direct
## one, and stops its own at once
func match_over() -> void:
	send({"op": "match_state", "running": false})

func leave() -> void:
	send({"op": "leave"})

## the people seated in our room
func seated() -> int:
	var n := 0
	for s in room.get("slots", []):
		if s is Dictionary and str(s.get("player_id", "")) != "":
			n += 1
	return n

## the seat of the room's leader, -1: not known
func leader_slot() -> int:
	for k in 2:
		if str(seat(k).get("player_id", "")) == str(room.get("host_player_id", "-")):
			return k
	return -1

## the room's match runs on the server, and this player is not in it (or not any more)
func others_play() -> bool:
	var caps = room.get("match_caps")
	return bool(room.get("playing", false)) and not (caps is Dictionary and int(caps.get("direct", 0)) == 1)

func is_leader() -> bool:
	return str(room.get("host_player_id", "")) == player_id and player_id != ""

## the relay address of the ticket: /ws of the lobby's address becomes /relay?t=
func relay_url() -> String:
	var base := url
	if base.ends_with("/ws"):
		base = base.substr(0, base.length() - 3)
	elif base.ends_with("/"):
		base = base.substr(0, base.length() - 1)
	return "%s/relay?t=%s" % [base, str(ticket.get("ticket", ""))]

func close() -> void:
	ws.close(1000, "bye")
