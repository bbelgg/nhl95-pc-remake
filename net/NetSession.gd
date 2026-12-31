class_name NetSession
extends RefCounted
## One online match's connection to the relay (recomp-net-server's /relay, docs/ONLINE.md):
## a binary WebSocket that carries Wire datagrams; the relay puts the sender's wire slot in
## front of every datagram it delivers. As the authority (wire slot 0, the room's server
## process) it runs an Authority, which steps the match itself; as a player it runs a NetClient,
## whose sealed rows the match view (view/Main.gd) steps: through a Rollback (predicted ahead to
## the player's own tick, corrected when the seal differs) unless rollback_on is off, else only
## on the sealed rows (stage 1). DirectSession is the same between two players without the relay.

const HELLO_EVERY_MS := 250.0
const START_WAIT_MS := 20000.0     # the authority starts without a seat that never says hello
# The relay keeps a player's connection open when the match's server is gone, so a player gives up
# after this long without a word from it: before the first SEAL (the server has to start, and
# waits START_WAIT_MS) and after it
const FIRST_SEAL_MS := 45000.0
const SILENT_MS := 10000.0
const SILENT_FRAME_MS := 250.0     # counted per frame at most: a hidden browser tab has no frames
# A player whose connection to the relay ends, or brings nothing for DIAL_AFTER_MS, opens another one
# with the same ticket (the relay lets it take the place of the old one) and catches up. LOST_MS
# without a word: it gives up. The match runs on for the others meanwhile.
const DIAL_AFTER_MS := 4000.0
const DIAL_EVERY_MS := 3000.0
const LOST_MS := 30000.0
const STATUS_EVERY_MS := 1000.0
const GREET_MS := 5000.0           # an authority that seals but never says hello is an older one
const REFUSED_MS := 2000.0         # the refusing server stays this long after its answer

const AWAY_S := 5                  # so long without a word from the other player: worth telling
const WAITER_MS := 10000.0         # how long the line about somebody who waits in the room stays

const RELOAD := "Reload the page for the new version"
const SERVER_OLD := "The match server has an older version of the game. Try again in a while"

var relay := WebSocketPeer.new()
var url := ""
var session := 0
var slot := 0
var config: Dictionary = {}        # OnlineMatch.config of the room
var humans := [true, true]         # seats with a person (the others send nothing)
var authority: Authority = null
var client: NetClient = null
var game: OnlineMatch = null
var rollback_on := true            # a player predicts and rolls back (NHL_ONLINE_ROLLBACK=0 / ?norollback: not)
var rollback: Rollback = null
var state := "connecting"          # connecting, waiting, playing, closed
var close_reason := ""             # for the log
var version := int(LobbyClient.GAME_VERSION)
var refusing := false              # the authority: the room is another version's, it says so and starts nothing
var refused := ""                  # a player: what to do about a match that another version plays
var lobby: LobbyClient = null      # the room, to tell the player who is there (meet)
var names := ["", ""]              # per seat, as they were at the start
var silent := [0, 0]               # per seat: seconds the authority has not heard it, Wire.LEFT
var astray := 0                    # whose digests differed (bit i: seat i), and from which step on
var astray_step := 0
var dials := 0                     # connections opened again
var _hello_at := -1e9
var _opened_at := -1.0
var _heard := [false, false]
var _left := [false, false]
var _silent_ms := 0.0
var _polled_ms := -1.0
var _dialed_ms := -1.0             # when the present connection was asked for (-1: the first one)
var _linked_ms := -1.0             # when it opened
var _greeted := false              # a player: the authority said hello, with our version
var _sealed_ms := -1.0             # a player: when the first SEAL came
var _status_ms := -1e9
var _refused_ms := -1.0
var _waiter_ms := -1.0             # when somebody new sat down in the room

func _init(relay_url: String, session_id: int, wire_slot: int, match_config: Dictionary) -> void:
	url = relay_url
	session = session_id
	slot = wire_slot
	config = match_config
	if slot == 0:
		authority = Authority.new(session)
	else:
		client = NetClient.new(session, slot)
	if url != "":                      # "": no relay (DirectSession)
		_connect()

func _connect() -> void:
	relay = WebSocketPeer.new()
	relay.inbound_buffer_size = 1 << 20
	relay.outbound_buffer_size = 1 << 20
	relay.max_queued_packets = 4096
	relay.connect_to_url(url)

func is_authority() -> bool:
	return authority != null

## the room this player's match belongs to: who sits where
func meet(room: LobbyClient) -> void:
	lobby = room
	for seat in 2:
		names[seat] = str(room.seat(seat).get("display_name", ""))

## the match this session plays (Main calls this once its Sim is set up)
func begin(sim: Sim, clip_ticks: Callable) -> void:
	game = OnlineMatch.new(sim, clip_ticks)
	if authority != null:
		authority.game = game
	elif rollback_on:
		rollback = Rollback.new(client, game)

## once a frame: reads the relay, moves the clocks, sends. row: the local player's row now
func poll(now_ms: float, row: int = 8) -> void:
	if state == "closed":
		return
	relay.poll()
	var ready := relay.get_ready_state()
	var open := ready == WebSocketPeer.STATE_OPEN
	if ready >= WebSocketPeer.STATE_CLOSING and (authority != null or _opened_at < 0.0):
		_end("relay closed (%d %s)" % [relay.get_close_code(), relay.get_close_reason()])
		return
	if open and _opened_at < 0.0:
		_opened_at = now_ms
		state = "waiting"
	if open and _linked_ms < 0.0:
		_linked_ms = now_ms
	if authority != null:
		if open:
			_poll_authority(now_ms)
	else:
		_poll_player(now_ms, row, open)

func _poll_authority(now_ms: float) -> void:
	for d in _received():
		_authority_hears(d, now_ms)
	if refusing:
		if _refused_ms < 0.0 and _all_heard(now_ms):
			_refused_ms = now_ms
		elif _refused_ms >= 0.0 and now_ms - _refused_ms > REFUSED_MS:
			_end("another version")
			return
	elif state == "waiting" and game != null and _all_heard(now_ms):
		authority.start(now_ms)
		for seat in 2:
			if _left[seat] or not humans[seat]:
				authority.leave(seat)
		state = "playing"
	if state == "playing":
		authority.advance(now_ms)
		if game != null:
			# no sound on the server: drop what the match queued for it
			game.sim.sfx_queue.clear()
			game.sim.music_queue.clear()
			game.speech.heard.clear()
		_tell_status(now_ms)
	_flush(authority.outbox)
	if not refusing and [0, 1].all(func(seat): return _left[seat] or not humans[seat]):
		_end("everybody left")

func _poll_player(now_ms: float, row: int, open: bool) -> void:
	var sealed := false
	if open:
		for d in _received():
			if Wire.type_of(d) == Wire.SEAL:
				sealed = client.receive(d) or sealed
			else:
				_player_hears(d)
		if sealed and _sealed_ms < 0.0:
			_sealed_ms = now_ms
		if state == "waiting" and client.send_tick >= 0.0:
			state = "playing"
		if refused == "" and not _greeted and _sealed_ms >= 0.0 and now_ms - _sealed_ms > GREET_MS:
			refused = SERVER_OLD
		if refused != "":
			_end("the match's server has another version")
			return
	if _server_gone(now_ms, sealed):
		_end("the relay did not answer" if _opened_at < 0.0 else "nothing heard from the match's server")
		return
	if open and not _greeted and now_ms - _hello_at >= HELLO_EVERY_MS:
		_hello_at = now_ms
		_send(Wire.pack(Wire.HELLO, session, Wire.hello(slot, 2, version)))
	if _opened_at < 0.0:
		return
	if not open and lobby != null and lobby.connected() and lobby.lobby_id == "":
		_end("the room is gone")       # (its tickets with it)
		return
	if _dial_due(now_ms, open):
		dials += 1
		print("online: the connection is gone after %.1f s of silence, another one is tried" % (_silent_ms / 1000.0))
		_dialed_ms = now_ms
		_linked_ms = -1.0
		relay.close()
		_connect()
		open = false
	# (without a connection the picture still goes on as far as a guess may, then it stands)
	client.advance(now_ms, row)
	if open:
		_flush(client.outbox)
	client.outbox.clear()

## the datagrams the relay brought (it puts the sender's slot in front of each)
func _received() -> Array[PackedByteArray]:
	var out: Array[PackedByteArray] = []
	while relay.get_available_packet_count() > 0:
		var p := relay.get_packet()
		if p.size() >= 2:
			out.append(p.slice(1))
	return out

func _dial_due(now_ms: float, open: bool) -> bool:
	if _dialed_ms >= 0.0 and now_ms - _dialed_ms < DIAL_EVERY_MS:
		return false
	return relay.get_ready_state() >= WebSocketPeer.STATE_CLOSING \
		or (_silent_ms > DIAL_AFTER_MS and state == "playing" and (open or _dialed_ms >= 0.0))

## a player, once a frame: true when the match's server has been silent for too long
func _server_gone(now_ms: float, sealed: bool) -> bool:
	if sealed:
		_silent_ms = 0.0
	elif _polled_ms >= 0.0:
		_silent_ms += clampf(now_ms - _polled_ms, 0.0, SILENT_FRAME_MS)
	_polled_ms = now_ms
	return _silent_ms > _patience(now_ms)

func _patience(now_ms: float) -> float:
	if client.send_tick < 0.0:
		return FIRST_SEAL_MS
	# (a new connection that opened reaches the relay: then it is the match that is gone)
	var cut_off := _dialed_ms >= 0.0 and (_linked_ms < 0.0 or now_ms - _linked_ms < DIAL_EVERY_MS - 500.0)
	return LOST_MS if cut_off else SILENT_MS

func _authority_hears(d: PackedByteArray, now_ms: float) -> void:
	var m := Wire.unpack(d)
	if m.is_empty() or m.session != session:
		return
	var seat: int = m.slot - 1
	if seat < 0 or seat >= 2:
		return
	_heard[seat] = true
	match m.type:
		Wire.HELLO:
			_send(Wire.pack(Wire.HELLO, session, Wire.hello(0, 2, version)))
		Wire.BYE:
			if not _left[seat]:
				_left[seat] = true
				_status_ms = -1e9          # (the other one hears of it at once)
				if state == "playing":
					authority.leave(seat)
			return
	authority.receive(d, now_ms)       # (a HELLO too: it tells that the player is here)

func _player_hears(d: PackedByteArray) -> void:
	var m := Wire.unpack(d)
	if m.is_empty() or m.session != session or m.slot != 0:
		return
	match m.type:
		Wire.HELLO:
			var h := Wire.read_hello(m.body)
			if h.is_empty():
				return
			_greeted = h.version == version
			if not _greeted:
				refused = RELOAD if h.version > version else SERVER_OLD
		Wire.STATUS:
			_take_status(Wire.read_status(m.body))

func _take_status(s: Dictionary) -> void:
	if s.is_empty():
		return
	silent = s.silent
	if s.whose != 0 and astray == 0:
		print("online: the machines do not play the same match any more, from step %d on (players %d)" % [s.step, s.whose])
	astray = s.whose
	astray_step = s.step

## the authority: how the match stands, once a second and when it changes
func _tell_status(now_ms: float) -> void:
	_note_desyncs(authority)
	if now_ms - _status_ms < STATUS_EVERY_MS:
		return
	_status_ms = now_ms
	for seat in 2:
		var since := authority.heard_ms[seat] if authority.heard_ms[seat] >= 0.0 else authority.started_ms
		silent[seat] = Wire.LEFT if _left[seat] else (mini(int((now_ms - since) / 1000.0), Wire.LEFT - 1) if humans[seat] else 0)
	_send(Wire.pack(Wire.STATUS, session, Wire.status(0, astray_step, astray, silent)))

## the players' digests that differed so far, each player's first one in the log
func _note_desyncs(judge: Authority) -> void:
	for d in judge.desyncs:
		if astray & (1 << d[0]) == 0:
			print("online: player %d is out of step at step %d" % [d[0], d[1]])
			astray_step = d[1] if astray == 0 else astray_step
			astray |= 1 << d[0]
			_status_ms = -1e9

func _all_heard(now_ms: float) -> bool:
	if now_ms - _opened_at >= START_WAIT_MS:
		return true
	for seat in 2:
		if humans[seat] and not _heard[seat]:
			return false
	return true

func _send(d: PackedByteArray) -> void:
	if relay.get_ready_state() == WebSocketPeer.STATE_OPEN:
		relay.send(d, WebSocketPeer.WRITE_MODE_BINARY)

func _flush(box: Array[PackedByteArray]) -> void:
	for d in box:
		_send(d)
	box.clear()

const QUIET_MS := 1500.0           # shorter silences are not worth a word

## what the player should know now, as one line over the ice, "" when all is well
func quiet() -> String:
	if client == null:
		return ""
	if state == "closed":
		return _closed_text()
	var dialing := _dialed_ms >= 0.0 and (_linked_ms < 0.0 or _silent_ms > DIAL_AFTER_MS)
	if _silent_ms >= QUIET_MS or dialing:
		if state != "playing":
			return "Waiting for the match to start"
		if dialing:
			return "The connection is gone. Reconnecting for %d s" % int(_silent_ms / 1000.0)
		return "Nothing heard from %s for %d s" % [_peer(), int(_silent_ms / 1000.0)]
	var other := 1 - client.seat
	if humans[other]:
		if other_gone():
			return "%s has left the match. Press Esc to leave it too" % other_name()
		if silent[other] >= AWAY_S:
			return "Nothing heard from %s for %d s" % [names[other] if names[other] != "" else "the other player", silent[other]]
	if astray != 0:
		return _astray_text()
	return _waiter_text()

## the other player is not in this match any more: said so, or silent and not in the room either
func other_gone() -> bool:
	var other := 1 - client.seat
	return humans[other] and (silent[other] == Wire.LEFT or (silent[other] >= AWAY_S and _alone_in_room()))

func _alone_in_room() -> bool:
	return lobby != null and lobby.connected() and lobby.seated() < 2

func other_name() -> String:
	var other: String = names[1 - client.seat]
	return other if other != "" else "The other player"

func _astray_text() -> String:
	if astray == 3:
		return "The two games no longer show the same match. Leave it and start again"
	if astray == 1 << client.seat:
		return "Your game no longer shows the same match as the server. Leave it and reload the page"
	return "%s's game no longer shows the same match as yours" % other_name()

## a match against the computer: somebody came into the room (told for a while)
func _waiter_text() -> String:
	var name := waiter()
	if name == "":
		_waiter_ms = -1.0
		return ""
	if _waiter_ms < 0.0:
		_waiter_ms = _polled_ms
	return "%s is in your room and waits for the next match" % name if _polled_ms - _waiter_ms < WAITER_MS else ""

## who sits in the room without being in this match, "" nobody
func waiter() -> String:
	if lobby == null or client == null or humans[1 - client.seat]:
		return ""
	return str(lobby.seat(1 - client.seat).get("display_name", ""))

## what leaving now means for others, for the question
func leave_text() -> String:
	var name := waiter()
	if name != "":
		return "%s waits in the room for the next match." % name
	if not humans[1 - client.seat] or other_gone():
		return ""
	return _leave_text(other_name())

func _leave_text(name: String) -> String:
	return "%s is told, and can go on alone." % name

func _peer() -> String:
	return "the server"

func _closed_text() -> String:
	return refused if refused != "" else "The connection to the match was lost"

## how long the last picture stays when the match is over (finished) or closed
func stay_ms(finished: bool) -> float:
	if authority != null:
		return 0.0 if state == "closed" and close_reason in ["everybody left", "another version"] else 8000.0
	return 9000.0 if finished else 3000.0

## for the log line after the match
func report() -> String:
	return ", connected again %d times" % dials if dials > 0 else ""

func _end(reason: String) -> void:
	relay.close(1000, "over")
	state = "closed"
	close_reason = reason

## this player leaves the match before its end: the others are told
func leave() -> void:
	_send(Wire.pack(Wire.BYE, session, Wire.bye(slot)))
	relay.poll()                       # (nobody polls it any more: it goes out now)
	_end("left")
	relay.poll()

func close() -> void:
	relay.close(1000, "match over")
	state = "closed"
