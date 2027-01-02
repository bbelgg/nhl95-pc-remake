class_name DirectLink
extends RefCounted
## A direct connection between the two players of a room (docs/P2P.md): a WebRTC data channel that
## carries Wire datagrams from browser to browser, without the relay. The lobby carries one message
## each way to set it up, the offer and the answer (its `signal` types 150 and 151, as in NHL 94
## Online): each side waits for its own addresses first and sends them inside the message. The lobby
## passes them on only in a player-hosted room (LobbyClient.create), and one end must be its host.
## The guest calls offer_to(host); the host answers any offer from a seated player.
## The channel may lose and reorder datagrams, like UDP; the match's packets allow for both. Beside it is one that
## loses nothing, for a roster pack (PackShare). The engine makes channels only before the connection begins.
## Only in browsers: the desktop game would need Godot's WebRTC extension.

const SIG_OFFER := 150
const SIG_ANSWER := 151
const ADDRESSES_MS := 5000.0       # wait this long for our own addresses, then send those there are
const CONNECT_MS := 25000.0        # from the start to an open channel
const TEXT_MAX := 3800             # the lobby takes 4096 bytes of text
const PING_MS := 250.0
const PINGS := 15                  # round trips kept for the median
const BACKLOG_MAX := 65536         # bytes waiting to go out: past it datagrams are dropped

var lobby: LobbyClient
var stun := ""                     # host:port of the server that tells our public address, "": none
var state := "idle"                # idle, gathering, offered, answered, open, failed
var why := ""                      # of a failure
var peer_id := ""                  # the other player, by the lobby's id
var inbox: Array[PackedByteArray] = []   # datagrams of the match, for its owner to take
var opened_ms := 0.0               # from the start of the exchange to the open channel
var server_ms := -1.0               # our own round trip to the server, told to the other player
var peer_server_ms := -1.0         # the other player's, -1: not told
var farewell := PackedByteArray()    # after leaving a match early: the BYE for whoever still plays it
var left := false                   # the other player has said goodbye for good (CodeRoom)
var shed := 0                      # datagrams not sent because of BACKLOG_MAX
var packs := PackShare.new()
var _pc: WebRTCPeerConnection = null
var _channel: WebRTCDataChannel = null
var _type := ""                    # our own description: "offer" / "answer"
var _sdp := ""
var _addresses: Array = []         # our candidates, as the browser wrote them
var _sent := false                 # our description went out
var _gen := 0                      # which exchange: an answer must be to our last offer
var _started := -1.0
var _now := 0.0
var _pinged := -1e9
var _ping_id := 0
var _pings := {}                   # id -> when it went out
var _rtts: Array = []

func _init(lobby_client: LobbyClient, stun_server: String = "") -> void:
	lobby = lobby_client
	stun = stun_server

static func available() -> bool:
	return OS.has_feature("web")

func is_open() -> bool:
	return state == "open"

## the median round trip of the last pings in ms, -1 when there is none
func rtt() -> float:
	return median(_rtts)

static func median(a: Array) -> float:
	if a.is_empty():
		return -1.0
	var s := a.duplicate()
	s.sort()
	return s[s.size() >> 1]

## the guest: connect to the room's host
func offer_to(host_id: String, now_ms: float) -> void:
	_gen += 1
	_begin(host_id, now_ms)
	_channel = _pc.create_data_channel("nhl95", {"ordered": false, "maxRetransmits": 0})
	if _channel == null or not _pack_channel() or _pc.create_offer() != OK:
		_fail("no offer")

func _pack_channel() -> bool:
	packs.channel = _pc.create_data_channel(PackShare.LABEL, {"ordered": true})
	return packs.channel != null

## a message of the lobby; true when it was one of ours
func hear(m: Dictionary, now_ms: float) -> bool:
	if str(m.get("op", "")) != "signal":
		return false
	var type := int(m.get("type", 0))
	if type != SIG_OFFER and type != SIG_ANSWER:
		return false
	var from := str(m.get("from_player_id", ""))
	var told := read_text(str(m.get("text", "")))
	if told.is_empty():
		return true
	if type == SIG_OFFER:
		if lobby.is_leader() and _seated(from) and (from != peer_id or told.gen > _gen):
			_gen = told.gen
			_begin(from, now_ms)
			if _pc.set_remote_description("offer", told.sdp) != OK:      # (our answer follows by itself)
				_fail("the offer was refused")
	elif state == "offered" and from == peer_id and told.gen == _gen:
		if _pc.set_remote_description("answer", told.sdp) != OK:
			_fail("the answer was refused")
		else:
			state = "answered"
	return true

## once a frame
func poll(now_ms: float) -> void:
	_now = now_ms
	if _pc == null:
		return
	_pc.poll()
	if state == "gathering" and _sdp != "" and not _sent and \
			(_pc.get_gathering_state() == WebRTCPeerConnection.GATHERING_STATE_COMPLETE or now_ms - _started > ADDRESSES_MS):
		_send_description()
	if _channel != null:
		_channel.poll()
		if state != "open" and _channels_open():
			state = "open"
			opened_ms = now_ms - _started
		while _channel.get_ready_state() == WebRTCDataChannel.STATE_OPEN and _channel.get_available_packet_count() > 0:
			_take(_channel.get_packet())
	if state == "open":
		if _channel.get_ready_state() != WebRTCDataChannel.STATE_OPEN:
			_fail("the channel closed")
		elif now_ms - _pinged >= PING_MS:
			_ping()
	elif now_ms - _started > CONNECT_MS and not _waits():
		_fail("no connection in %d s (%s)" % [int(CONNECT_MS / 1000.0), state])
	var now := _pc.get_connection_state() if _pc != null else WebRTCPeerConnection.STATE_NEW
	if now == WebRTCPeerConnection.STATE_CLOSED or (now == WebRTCPeerConnection.STATE_FAILED and not _waits()):
		_fail("the connection failed")

## the other side is people who pass on codes (CodeLink): no hurry
func _waits() -> bool:
	return false

func _channels_open() -> bool:
	return _channel.get_ready_state() == WebRTCDataChannel.STATE_OPEN and packs.is_open()

## sends a datagram of the match; false when it was dropped
func send(d: PackedByteArray) -> bool:
	if state != "open" or _channel.get_ready_state() != WebRTCDataChannel.STATE_OPEN:
		return false
	if _channel.get_buffered_amount() > BACKLOG_MAX:
		shed += 1
		return false
	return _channel.put_packet(d) == OK

func close() -> void:
	_drop()
	farewell = PackedByteArray()
	state = "idle"
	peer_id = ""

func _begin(other: String, now_ms: float) -> void:
	_drop()
	peer_id = other
	state = "gathering"
	why = ""
	left = false
	_started = now_ms
	_pc = WebRTCPeerConnection.new()
	_pc.session_description_created.connect(_on_description)
	_pc.ice_candidate_created.connect(_on_address)
	_pc.data_channel_received.connect(_on_channel)
	_pc.initialize({"iceServers": [{"urls": ["stun:" + stun]}] if stun != "" else []})

func _drop() -> void:
	if packs.channel != null:
		packs.channel.close()
	packs.cut()
	if _channel != null:
		_channel.close()
	if _pc != null:
		_pc.close()
	_channel = null
	_pc = null
	_type = ""
	_sdp = ""
	_sent = false
	_addresses.clear()
	_pings.clear()
	_rtts.clear()
	peer_server_ms = -1.0
	inbox.clear()

func _fail(reason: String) -> void:
	_drop()
	state = "failed"
	why = reason

func _on_description(type: String, sdp: String) -> void:
	_type = type
	_sdp = sdp
	_pc.set_local_description(type, sdp)

func _on_address(_mid: String, _index: int, text: String) -> void:
	_addresses.append(text)

func _on_channel(channel: WebRTCDataChannel) -> void:
	if channel.get_label() == PackShare.LABEL:
		packs.channel = channel
	else:
		_channel = channel

func _seated(id: String) -> bool:
	return id != "" and id != lobby.player_id and (id == str(lobby.seat(0).get("player_id", "")) \
		or id == str(lobby.seat(1).get("player_id", "")))

func _send_description() -> void:
	var text := write_text(_sdp, _addresses, _gen)
	if text == "":
		_fail("no address, or a description too long for the lobby")
		return
	_sent = true
	lobby.signal_to(peer_id, SIG_OFFER if _type == "offer" else SIG_ANSWER, text)
	state = "offered" if _type == "offer" else "answered"

func _take(d: PackedByteArray) -> void:
	var m := Wire.unpack(d)
	if m.is_empty():
		return
	match m.type:
		Wire.PING:
			send(Wire.pack(Wire.PONG, m.session, Wire.ping(0, Wire.read_ping(m.body))))
		Wire.PONG:
			var id := Wire.read_ping(m.body)
			if _pings.has(id):
				_rtts.append(_now - _pings[id])
				_pings.erase(id)
				if _rtts.size() > PINGS:
					_rtts.pop_front()
		Wire.SERVER_WAY:
			peer_server_ms = clampf(Wire.read_ping(m.body), -1.0, 60000.0)
		_:
			inbox.append(d)

func _ping() -> void:
	_pinged = _now
	_ping_id += 1
	_pings[_ping_id] = _now
	_pings.erase(_ping_id - 40)      # (lost)
	send(Wire.pack(Wire.PING, 0, Wire.ping(0, _ping_id)))
	if server_ms >= 0.0:
		send(Wire.pack(Wire.SERVER_WAY, 0, Wire.ping(0, roundi(server_ms))))

## the signal's text: {gen, sdp}, the description with our addresses in it. When it is too long the
## TCP addresses go first, then the IPv6 ones; "" when it still is, or when there is no address
static func write_text(sdp: String, addresses: Array, gen: int) -> String:
	var kept := addresses.duplicate()
	for drop in [func(_f): return false, func(f): return f[2].to_lower() == "tcp", func(f): return ":" in f[4]]:
		kept = kept.filter(func(a: String):
			var f := a.split(" ")
			return f.size() >= 6 and not drop.call(f))
		if kept.is_empty():
			return ""
		var lines := sdp.strip_edges().split("\r\n")
		for a in kept:
			lines.append("a=" + a)
		lines.append("a=end-of-candidates")
		var text := JSON.stringify({"gen": gen, "sdp": "\r\n".join(lines) + "\r\n"})
		if text.to_utf8_buffer().size() <= TEXT_MAX:
			return text
	return ""

## {gen, sdp} of a signal's text, {} when it is not one
static func read_text(text: String) -> Dictionary:
	var o = JSON.parse_string(text) if text.begins_with("{") else null
	if not o is Dictionary or not o.get("sdp") is String or not o.get("gen") is float:
		return {}
	if not o.sdp.begins_with("v=0"):
		return {}
	return {"gen": int(o.gen), "sdp": o.sdp}
