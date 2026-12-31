class_name CodeRoom
extends LobbyClient
## A room for two without a lobby (docs/CODE-PLAY-PLAN.md): the players are connected by codes (CodeLink), and the page
## of the one who invited keeps the room. It answers what both of them send with the lobby server's own messages, so
## that OnlineScreen and the match need not know the difference. Only a match between the two is played here, never one
## on a server or against the computer.
##
## The room begins when the other player has said hello, and ends for both when one of them leaves or the connection
## is gone: `ended` tells why. For another one new codes are needed.

const ID := "code"                 # of the room
const PLAYERS := ["1", "2"]        # the ids: seat 0 invited, seat 1 replied
const OFFER_MAX := 2048            # letters of a player's pick, as in the lobby
const WORD_MAX := 32768            # of any message
const CLOSE_S := 0.5               # from the last word to the end of the connection, so that it gets there

var link: CodeLink
var seat_here := 0
var ended := ""                    # why it is over, "" while it is not
var _met := false                  # the connection opened
var _mail: Array = []              # our own room's answers to this player, for the next poll
# what the one who invited keeps
var _choice: Dictionary
var _names := ["", ""]
var _ready := [false, false]
var _offers := [{}, {}]
var _caps_now := {}
var _session := 0
var _on_leave: JavaScriptObject = null    # of the browser's page (kept: the browser holds no reference)

func _init(code_link: CodeLink, creator: bool, name: String, setup: Dictionary) -> void:
	super("", name)
	by_code = true
	wait_host = "player"
	link = code_link
	link.lobby = self
	seat_here = 0 if creator else 1
	_choice = setup
	_names[0] = name
	if OS.has_feature("web"):
		_on_leave = JavaScriptBridge.create_callback(_page_closes)
		JavaScriptBridge.get_interface("window").addEventListener("pagehide", _on_leave)

## the browser closes or reloads this page: the other player hears it at once, not after a silence
func _page_closes(_event: Array) -> void:
	if ended == "":
		link.say(CodeLink.GOODBYE)

func connected() -> bool:
	return ended == "" and _met and link.is_open()

func closed() -> bool:
	return ended != ""

func retry() -> void:
	pass

## once a frame. The link itself is polled by the room's MatchRoute or the match's session
func poll(_now: float) -> void:
	if ended != "":
		return
	if link.is_open():
		if not _met:
			_met = true
			player_id = PLAYERS[seat_here]
			if seat_here == 1:
				send({"op": "hello", "display_name": display_name})
		var words := link.heard.duplicate()
		link.heard.clear()
		for w in words:
			_listen(w)
	elif _met:
		_end(_left_text() if link.left else "The connection to %s was lost." % _friend())
	var mail := _mail
	_mail = []
	for m in mail:
		_hear(m)
		events.append(m)

func send(m: Dictionary) -> void:
	if ended != "":
		return
	if seat_here == 1:
		link.say(JSON.stringify(m))
	else:
		_keep(0, m)

func rename(name: String) -> void:
	display_name = name
	send({"op": "hello", "display_name": name})

func leave() -> void:
	if ended == "":
		link.say(CodeLink.GOODBYE)
		_end("You left the room.", true)

func close() -> void:
	leave()

func _friend() -> String:
	var name := str(seat(1 - seat_here).get("display_name", ""))
	return name if name != "" else "your friend"

func _left_text() -> String:
	var who := _friend()
	return "%s left the room." % (who if who != "your friend" else "Your friend")

func _end(why: String, said := false) -> void:
	ended = why
	lobby_id = ""
	room = {}
	link.lobby = null
	if _on_leave != null:
		JavaScriptBridge.get_interface("window").removeEventListener("pagehide", _on_leave)
		_on_leave = null
	var over := link
	if said and link.is_open() and Engine.get_main_loop() is SceneTree:
		(Engine.get_main_loop() as SceneTree).create_timer(CLOSE_S).timeout.connect(func(): over.close())
	else:
		over.close()

## a message from the other player's page
func _listen(text: String) -> void:
	var json := JSON.new()             # (parse_string would write an error to the console)
	if ended != "" or text.length() > WORD_MAX or json.parse(text) != OK or not json.data is Dictionary:
		return
	var m: Dictionary = json.data
	if str(m.get("op", "")) == "left":
		link.left = true
		_end(_left_text())
	elif seat_here == 0:
		_keep(1, m)
	else:
		var tidy := tidied(m)
		if not tidy.is_empty():
			_mail.append(tidy)

## what the one who invited says of the room, with every part of the kind that the rest of the game counts on: it
## comes from another player's page, not from a server
static func tidied(m: Dictionary) -> Dictionary:
	var op := str(m.get("op", ""))
	if not op in ["joined", "lobby_update", "launch"]:
		return {}
	var slots := []
	if m.get("slots") is Array:
		for k in mini(m.slots.size(), 2):
			var s = m.slots[k]
			if s is Dictionary:
				var offer = s.get("mod_offer")
				slots.append({"slot": k, "player_id": PLAYERS[k], "display_name": PlayerName.clean(str(s.get("display_name", ""))),
					"ready": s.get("ready") is bool and s.ready, "mod_offer": offer if offer is Dictionary else {}})
	var caps = m.get("match_caps")
	var choice = caps.get("nhl95") if caps is Dictionary else null
	choice = choice.duplicate() if choice is Dictionary else {}
	if not choice.get("countdown") is bool:
		choice.erase("countdown")
	var session = m.get("session_id")
	return _message(op, slots, {"host": "player", "direct": 1 if op == "launch" else 0, "nhl95": choice},
		int(session) if session is float and session >= 0.0 and session < 4294967296.0 else 0)

static func _message(op: String, slots: Array, caps: Dictionary, session: int) -> Dictionary:
	return {"op": op, "ok": true, "lobby_id": ID, "host_player_id": PLAYERS[0], "player_count": slots.size(), "max_slots": 2,
		"session_id": session, "slots": slots, "match_caps": caps}

func _hear(m: Dictionary) -> void:
	super(m)
	if room_name == "" or m.get("op") in ["created", "joined"]:
		room_name = "%s's room" % str(seat(0).get("display_name", "Player"))

# --- the room, at the one who invited --------------------------------------------------------------

## a message of the player on that seat
func _keep(from: int, m: Dictionary) -> void:
	match str(m.get("op", "")):
		"hello":
			var name := PlayerName.clean(str(m.get("display_name", "")))
			_names[from] = name if name != "" else PlayerName.NOBODY
			if from == 1 and _caps_now.is_empty():
				_caps_now = _caps(_choice, "player")
				_tell("joined")
			elif not _caps_now.is_empty():
				_tell("lobby_update")
		"set_match_caps":
			if from == 0:
				_caps_now = m.match_caps
				_tell("lobby_update")
		"set_ready":
			var before := [_ready[from], _offers[from]]
			_ready[from] = m.get("ready") is bool and m.ready
			var offer = m.get("mod_offer")
			if offer is Dictionary and JSON.stringify(offer).length() <= OFFER_MAX:
				_offers[from] = offer
			if [_ready[from], _offers[from]] != before:
				_tell("lobby_update")
		"start":
			if from == 0 and not _caps_now.is_empty():
				if m.has("match_caps"):
					_caps_now = m.match_caps
				_session = randi()
				_ready = [false, false]      # (a rematch is agreed again)
				_tell("launch")

## the room as it is, to both
func _tell(op: String) -> void:
	var slots := []
	for k in 2:
		slots.append({"slot": k, "player_id": PLAYERS[k], "display_name": _names[k], "ready": _ready[k], "mod_offer": _offers[k]})
	var text := JSON.stringify(_message(op, slots, _caps_now, _session))
	link.say(text)
	var own = JSON.parse_string(text)
	if op == "joined":
		own["op"] = "created"
	_mail.append(own)
