class_name DirectSession
extends NetSession
## An online match between two players connected straight to each other (docs/P2P.md): the relay's
## place is taken by an open DirectLink. The room's creator (seat 0) also runs the match's authority,
## the `referee`. It settles the rows only and plays no match of its own: the creator plays the
## match like any player, on the rows the referee sealed, and the two players' digests are compared
## with each other. The packets are the ones of a match on the server.
##
## The creator's match clock counts at most PAUSE_MS a frame. A hidden browser tab has no frames:
## the match stands still meanwhile, instead of being sealed all at once on substitute rows.

const PAUSE_MS := 250.0
const LEFT_MS := 2000.0            # silent this long and not in the room any more: gone
const GONE := "the other player left"
const GUEST_SLOT := 2              # the wire slot of the other player (seat 1)

var link: DirectLink
var referee: Authority = null      # at the creator only
var _clock := 0.0                  # the match clock, ms
var _clocked := -1.0               # when it was last moved

func _init(direct_link: DirectLink, session_id: int, seat: int, match_config: Dictionary) -> void:
	super("", session_id, Authority.slot_of(seat), match_config)
	link = direct_link
	link.farewell = PackedByteArray()
	if seat == 0:
		referee = Authority.new(session)

func poll(now_ms: float, row: int = 8) -> void:
	if state == "closed":
		return
	link.poll(now_ms)
	if not link.is_open():
		state = "closed"
		close_reason = GONE if link.left else "the direct link is gone (%s)" % link.why
		return
	if _opened_at < 0.0:
		_opened_at = now_ms
		state = "waiting"
	var came := link.inbox.duplicate()
	link.inbox.clear()
	if _silent_ms > LEFT_MS and _alone_in_room():
		_end(GONE)
		return
	for d in came:
		if not Wire.type_of(d) in [Wire.BYE, Wire.STATUS]:
			continue
		var m := Wire.unpack(d)
		if m.is_empty() or m.session != session:
			continue
		if m.type == Wire.BYE:
			_end(GONE)
			return
		if m.type == Wire.STATUS and referee == null:
			_take_status(Wire.read_status(m.body))
	if referee != null:
		_poll_creator(now_ms, row, came)
	else:
		_poll_guest(now_ms, row, came)
	if state == "waiting" and client.send_tick >= 0.0:
		state = "playing"

func _poll_creator(now_ms: float, row: int, came: Array[PackedByteArray]) -> void:
	if _clocked >= 0.0:
		_clock += clampf(now_ms - _clocked, 0.0, PAUSE_MS)
	_clocked = now_ms
	_silent_ms += clampf(now_ms - _polled_ms, 0.0, SILENT_FRAME_MS) if _polled_ms >= 0.0 else 0.0
	_polled_ms = now_ms
	for d in came:
		var m := Wire.unpack(d)
		if not m.is_empty() and m.session == session and m.slot == GUEST_SLOT:
			_heard[1] = true
			_silent_ms = 0.0
			referee.receive(d, _clock)
	client.advance(_clock, row)
	for d in client.outbox:
		referee.receive(d, _clock)
	client.outbox.clear()
	if referee.started_ms < 0.0 and (_heard[1] or _clock >= START_WAIT_MS):
		referee.start(_clock)
	referee.advance(_clock)
	for d in referee.outbox:
		link.send(d)
		client.receive(d)          # (its ACK goes to the referee in the next frame)
	referee.outbox.clear()
	_note_desyncs(referee)
	if astray != 0:
		astray = 3                     # (which of the two is right, nobody can say)
		if now_ms - _status_ms >= STATUS_EVERY_MS:
			_status_ms = now_ms
			link.send(Wire.pack(Wire.STATUS, session, Wire.status(slot, astray_step, astray, [0, 0])))

func _poll_guest(now_ms: float, row: int, came: Array[PackedByteArray]) -> void:
	var sealed := false
	for d in came:
		sealed = client.receive(d) or sealed
	if _server_gone(now_ms, sealed):
		_end("nothing heard from the other player")
		return
	if client.send_tick < 0.0 and now_ms - _hello_at >= HELLO_EVERY_MS:
		_hello_at = now_ms
		link.send(Wire.pack(Wire.HELLO, session, Wire.hello(slot, 2, version)))
	client.advance(now_ms, row)
	for d in client.outbox:
		link.send(d)
	client.outbox.clear()

func _peer() -> String:
	return names[1 - client.seat] if names[1 - client.seat] != "" else "the other player"

func _closed_text() -> String:
	if close_reason == GONE:
		return "%s has left the match" % other_name()
	return "The connection to %s was lost" % _peer()

func _leave_text(name: String) -> String:
	return "It ends for %s too." % name

## a closed page says nothing on the link, but the lobby notices at once
func _alone_in_room() -> bool:
	return link.lobby != null and link.lobby.connected() and link.lobby.seated() < 2

## The link stays, for the next match. The word may be lost on it, so it goes out several times, and
## again whenever the other one still sends (MatchRoute.poll).
func leave() -> void:
	link.farewell = Wire.pack(Wire.BYE, session, Wire.bye(slot))
	for i in 3:
		link.send(link.farewell)
	state = "closed"
	close_reason = "left"

## the other player said BYE: the link is still good
func _end(reason: String) -> void:
	if reason != GONE or _alone_in_room():
		link.close()
	close_reason = reason
	state = "closed"

## (the link stays, for a rematch: MatchRoute)
func close() -> void:
	state = "closed"

func report() -> String:
	var s := ", direct (%.0f ms)" % link.rtt()
	if referee != null:
		s += ", referee: %d steps, substitutes %s, late %s, desyncs %s" % [referee.through + 1,
			str(referee.substituted), str(referee.late), str(referee.desyncs)]
	return s
