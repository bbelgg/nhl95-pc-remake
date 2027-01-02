class_name PackShare
extends RefCounted
## A roster pack goes from one player's browser straight to the other's (docs/ONLINE-PACKS-PLAN.md), on a channel of their
## DirectLink that loses nothing. One side says with `offered` what the other may have, which the other one reads in `there`; then it
## calls ask().
## Words are JSON text, the pieces of the pack's zip (PackParcel) are bytes. Every word has the number of the ask it
## belongs to, so that what is still on its way after a stop() means nothing.
##
## Only work() moves anything. The room calls it once a frame and a match does not: then all waits, and goes on afterwards.
## Nothing is written before the whole pack is here, and PackInstall checks it like one from a file.

const LABEL := "packs"             # of the channel
const PIECE := 8192
const WINDOW := 45056              # bytes on their way, and one piece more. The engine throws away what does not fit into its 64 KB for
                                   # a channel, also on one that loses nothing. Never raise that (max_channel_in_buffer_kb): the engine
                                   # copies a message to a place of 64 KB without looking, so a longer one would overwrite its memory
const SAY_EVERY := 8192            # the receiver tells how much is here
const BUSY_MS := 8.0               # of a frame, for packing
const WORD_MAX := 1024

var channel = null                 # WebRTCDataChannel; a stand-in in tests
var offered := ""                  # the ID of the player's own pack that the other one may have, "": none
var kept := false                  # this player has one, and does not offer it
var there := {}                    # what the other player offers, as that page says: {id, name, version, digest, bytes (about), kept}. {}: not told
var giving := {}                   # while it goes out: {id, name, n, parcel, left: bytes packed but not sent, sent, here: as the other one told, told}
## what this player asked for
var state := ""                    # "", asked, coming, installing, done, failed
var why := ""                      # of a failure: PackInstall.problem, or gone (no longer offered), big, damaged, connection
var id := ""
var name := ""                     # as the other player's pack says, once it is coming
var version := 0
var through := 0.0                 # 0 to 1
var came := 0                      # bytes
var _told = null                   # what was said of the own one
var _n := 0
var _said := 0
var _bytes := PackedByteArray()
var _get := []                     # [number, ID] of the last ask that was heard in this frame

static func can_give(pack: RosterPacks.Pack) -> bool:
	return pack != null and pack.looks_for == "" and PackInstall.is_own(pack)

## the player's own choice, kept between visits beside the name (PlayerName.PATH): a friend can get the packs this player plays with
static func gives(path := PlayerName.PATH) -> bool:
	var cfg := ConfigFile.new()
	return cfg.load(path) != OK or cfg.get_value("player", "gives_packs", true) != false

static func let(on: bool, path := PlayerName.PATH) -> void:
	var cfg := ConfigFile.new()
	cfg.load(path)
	cfg.set_value("player", "gives_packs", on)
	cfg.save(path)

func is_open() -> bool:
	return channel != null and channel.get_ready_state() == WebRTCDataChannel.STATE_OPEN

func ask(pack_id: String) -> void:
	if state in ["asked", "coming", "installing"] or not is_open():
		return
	_n += 1
	id = pack_id
	name = ""
	version = 0
	_clear()
	why = ""
	state = "asked"
	_say({"op": "get", "id": id})

## the player does not want it any more
func stop() -> void:
	if state in ["asked", "coming"]:
		_say({"op": "stop"})
		_clear()
		state = ""

## the connection is gone
func cut() -> void:
	channel = null
	giving = {}
	_get = []
	there = {}
	_told = null
	if state in ["asked", "coming"]:
		_fail("connection")

## once a frame, not during a match
func work() -> void:
	if not is_open():
		return
	channel.poll()
	while channel != null and channel.get_available_packet_count() > 0:
		var packet: PackedByteArray = channel.get_packet()
		if channel.was_string_packet():
			_hear(packet)
		else:
			_take(packet)
	if not _get.is_empty():            # (once a frame, however often it was said: it reads the pack's folder)
		_begin(_get[0], _get[1])
		_get = []
	_tell()
	if not giving.is_empty():
		_give()

## what is offered here, when it is not what was said last
func _tell() -> void:
	var pack := _offer()
	var now := [kept] if pack == null else [pack.id, pack.version, pack.digest]
	if now == _told:
		return
	_told = now
	var word := {"op": "have", "id": "", "kept": kept}
	if pack != null:
		word = {"op": "have", "id": pack.id, "name": pack.name.left(32), "version": pack.version, "digest": pack.digest, "bytes": PackParcel.guess(pack.dir)}
	_say(word)

func _hear_offer(word: Dictionary) -> void:
	var said := str(word.get("id", ""))
	there = {"id": "", "kept": word.get("kept") == true}
	if RosterPacks.is_id(said):
		there = {"id": said, "name": _plain(word.get("name")), "version": maxi(_whole(word.get("version")), 0), "digest": str(word.get("digest", "")).left(16),
			"bytes": clampi(_whole(word.get("bytes")), 0, PackInstall.MOST_BYTES), "kept": false}

static func _plain(words: Variant) -> String:
	return str(words if words is String else "").strip_escapes().strip_edges().left(32)

func _say(word: Dictionary, n := _n) -> void:
	word["n"] = n
	channel.write_mode = WebRTCDataChannel.WRITE_MODE_TEXT
	channel.put_packet(JSON.stringify(word).to_utf8_buffer())

func _hear(packet: PackedByteArray) -> void:
	var json := JSON.new()
	if packet.size() > WORD_MAX or json.parse(packet.get_string_from_utf8()) != OK or not json.data is Dictionary:
		return
	var word: Dictionary = json.data
	var n := _whole(word.get("n"))
	match str(word.get("op", "")):
		"have":
			_hear_offer(word)
		"get":
			_get = [n, str(word.get("id", ""))]
		"got":
			if giving.get("n") == n:
				giving.here = clampi(_whole(word.get("bytes")), giving.here, giving.sent)
		"stop":
			if giving.get("n") == n:
				giving = {}
			if not _get.is_empty() and _get[0] == n:
				_get = []
		"pack":
			if n == _n and state == "asked":
				name = _plain(word.get("name"))
				version = _whole(word.get("version"))
				state = "coming"
		"at":
			if n == _n and state == "coming":
				through = clampf(_whole(word.get("percent")) / 100.0, through, 1.0)
		"no":
			if n == _n and state in ["asked", "coming"]:
				_fail("big" if str(word.get("why", "")) == "big" else "gone")
		"end":
			if n == _n and state == "coming":
				if _whole(word.get("bytes")) == came:
					_install()
				else:
					_fail("damaged")

static func _whole(value: Variant) -> int:
	return int(value) if value is float and is_finite(value) and absf(value) < 1e12 else -1

func _clear() -> void:
	_bytes = PackedByteArray()
	came = 0
	_said = 0
	through = 0.0

func _fail(reason: String) -> void:
	_clear()
	state = "failed"
	why = reason

# --- the one who asked -----------------------------------------------------------------------------

func _take(piece: PackedByteArray) -> void:
	if state != "coming":
		return
	if came + piece.size() > PackInstall.MOST_BYTES:
		_say({"op": "stop"})
		_fail("big")
		return
	_bytes.append_array(piece)
	came += piece.size()
	if came - _said >= SAY_EVERY:
		_said = came
		_say({"op": "got", "bytes": came})

func _install() -> void:
	var _here := self                  # (the room may be closed before it is over)
	state = "installing"
	through = 1.0
	while PackInstall.busy:            # (one from a file)
		await (Engine.get_main_loop() as SceneTree).process_frame
	await PackInstall.install(_bytes, id)
	_bytes = PackedByteArray()
	why = PackInstall.problem
	state = "done" if why == "" else "failed"

# --- the one who has it ----------------------------------------------------------------------------

func _begin(n: int, wanted: String) -> void:
	giving = {}
	var pack := _offer()
	if pack == null or wanted != pack.id:
		_say({"op": "no"}, n)
		return
	giving = {"id": pack.id, "name": pack.name, "n": n, "parcel": PackParcel.new(pack.dir), "left": PackedByteArray(), "sent": 0, "here": 0, "told": 0}
	_say({"op": "pack", "name": pack.name, "version": pack.version}, n)

func _offer() -> RosterPacks.Pack:
	for pack: RosterPacks.Pack in RosterPacks.all().values() if offered != "" else []:
		if pack.id == offered and can_give(pack):
			return pack
	return null

func _give() -> void:
	var n: int = giving.n
	if giving.id != offered:
		giving = {}
		_say({"op": "no"}, n)
		return
	var parcel: PackParcel = giving.parcel
	var began := Time.get_ticks_usec()
	while giving.sent - giving.here < WINDOW:
		if giving.left.is_empty():
			if parcel.over():
				_say({"op": "end", "bytes": giving.sent}, n)
				giving = {}
				return
			if (Time.get_ticks_usec() - began) / 1000.0 > BUSY_MS:
				return
			giving.left = parcel.more()
			if giving.left.is_empty() or giving.sent + giving.left.size() > PackInstall.MOST_BYTES:
				var large: bool = not giving.left.is_empty()
				giving = {}
				_say({"op": "no", "why": "big" if large else "gone"}, n)
				return
		var piece: PackedByteArray = giving.left.slice(0, PIECE)
		channel.write_mode = WebRTCDataChannel.WRITE_MODE_BINARY
		if channel.put_packet(piece) != OK:
			return                     # (again in the next frame)
		giving.left = giving.left.slice(piece.size())
		giving.sent += piece.size()
		var percent := floori(parcel.through() * 100.0)
		if percent > giving.told and giving.left.is_empty():
			giving.told = percent
			_say({"op": "at", "percent": percent}, n)
