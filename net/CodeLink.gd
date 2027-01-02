class_name CodeLink
extends DirectLink
## A DirectLink that two people set up themselves, without a lobby (docs/CODE-PLAY-PLAN.md): the one who invites sends
## a code (LinkCode) in any chat and pastes the reply. invite() or take() begins; `code` is what to send, once it is
## there. People take their time: the one who invited waits for the reply, and the other one for the connection, until
## the page is left. Only from the reply on does it have to open within CONNECT_MS.
## Beside the match's channel, which may lose datagrams, there is one for the room that loses nothing: say(), `heard`.

const WRONG := {
	"none": "There is no code in that text. A code begins with NHL95+.",
	"cut": "A part of the code is missing. Copy all of it and paste it again.",
	"own": "That is your own invite. Paste the reply that your friend sends back.",
	"invite": "That is an invite, and a reply belongs here. One of you invites, the other one replies.",
	"reply": "That is a reply, and an invite belongs here. One of you invites, the other one replies.",
	"other": "That is the reply to another invite. Send your friend the code that is shown here.",
	"newer": "Your friend has a newer version of the game. Both need the same one.",
	"older": "Your friend has an older version of the game. Both need the same one.",
	"version": "That code is of another version of the game. Both need the same one.",
	"refused": "The browser could not use that code. Make a new invite.",
}

const GOODBYE := "{\"op\":\"left\"}"   # the room's last word (CodeRoom), read here because the connection may end right after it

var code := ""                     # to send to the other player, "": not ready
var heard: Array[String] = []      # what the other one said on the room's channel, for its owner to take
var _id := 0                       # the invite's number
var _room: WebRTCDataChannel = null

func _init(stun_server: String = "") -> void:
	super(null, stun_server)

## makes an invite
func invite(now_ms: float) -> void:
	var dice := RandomNumberGenerator.new()
	dice.randomize()
	_begin("friend", now_ms)
	_id = dice.randi()
	_channel = _pc.create_data_channel("nhl95", {"ordered": false, "maxRetransmits": 0})
	_room = _pc.create_data_channel("room", {"ordered": true})
	if _channel == null or _room == null or not _pack_channel() or _pc.create_offer() != OK:
		_fail("no offer")

## a pasted text: the reply to our invite, or an invite when we made none. "" when it is right, else one of WRONG
func take(text: String, now_ms: float) -> String:
	var told := LinkCode.read(text, int(LobbyClient.GAME_VERSION))
	if told.has("problem"):
		if told.problem == "version" and told.has("version"):
			return "newer" if told.version > int(LobbyClient.GAME_VERSION) else "older"
		return told.problem
	if state == "offered":
		if told.kind == LinkCode.INVITE:
			return "own" if told.id == _id else "invite"
		if told.id != _id:
			return "other"
		if _pc.set_remote_description("answer", told.sdp) != OK:
			_fail("the reply was refused")
			return "refused"
		state = "answered"
		_started = now_ms
		return ""
	if told.kind == LinkCode.REPLY:
		return "reply"
	_begin("friend", now_ms)
	_id = told.id
	if _pc.set_remote_description("offer", told.sdp) != OK:      # (our reply follows by itself)
		_fail("the invite was refused")
		return "refused"
	return ""

## a word to the other player's room; false when there is no connection
func say(text: String) -> bool:
	return is_open() and _room.put_packet(text.to_utf8_buffer()) == OK

func hear(_m: Dictionary, _now_ms: float) -> bool:
	return false

func poll(now_ms: float) -> void:
	if _room != null:
		_room.poll()
		# (first: a page that closes takes the channels with it. A channel that closes gives no more words, and would count them for ever)
		while _room.get_ready_state() == WebRTCDataChannel.STATE_OPEN and _room.get_available_packet_count() > 0:
			var word := _room.get_packet().get_string_from_utf8()
			left = left or word == GOODBYE
			heard.append(word)
		# the engine forgets a word that came in the same frame as the end. A way that broke is no longer connected by then
		left = left or (state == "open" and _room.get_ready_state() != WebRTCDataChannel.STATE_OPEN \
			and _pc.get_connection_state() == WebRTCPeerConnection.STATE_CONNECTED)
	super(now_ms)
	if state == "open" and _room.get_ready_state() != WebRTCDataChannel.STATE_OPEN:
		_fail("the room's channel closed")

## The browser may call the connection failed meanwhile (Chrome after 15 s without an answer). It opens all the same
## when the reply gets there.
func _waits() -> bool:
	return state == "offered" or (state == "answered" and _type == "answer")

func _channels_open() -> bool:
	return super() and _room != null and _room.get_ready_state() == WebRTCDataChannel.STATE_OPEN

func _on_channel(channel: WebRTCDataChannel) -> void:
	if channel.get_label() == "room":
		_room = channel
	else:
		super(channel)

func _send_description() -> void:
	var kind := LinkCode.INVITE if _type == "offer" else LinkCode.REPLY
	code = LinkCode.write(kind, _id, int(LobbyClient.GAME_VERSION), _sdp, _addresses)
	if code == "":
		_fail("no address, or an unusual description")
		return
	_sent = true
	state = "offered" if _type == "offer" else "answered"

func _drop() -> void:
	if _room != null:
		_room.close()
	_room = null
	code = ""
	heard.clear()
	super()
