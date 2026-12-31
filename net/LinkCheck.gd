class_name LinkCheck
extends RefCounted
## A trial of a DirectLink without a match (docs/P2P.md, tests/web/direct.mjs): two pages opened with
## ?linkcheck=create and ?linkcheck=join:ID meet in a player-hosted room, connect directly, and each
## sends the other COUNT numbered datagrams, one a frame at 60 a second, every tenth of the largest
## size. Each prints what came: how many are missing, how many came out of order, the round trips.

const COUNT := 600
const BIG_EVERY := 10
const LINGER_MS := 2000.0          # after the last one: the other side's may still be on their way

var lobby: LobbyClient
var link: DirectLink
var how := ""
var over := false
var result := {}
var _asked := false
var _said := ""                    # the link's state as last printed
var _sent := 0
var _seen := {}                    # number -> true
var _newest := -1
var _late := 0                     # came after a newer one
var _twice := 0
var _big := 0
var _damaged := 0
var _done_ms := -1.0
var _due := 0.0
var _last_ms := -1.0
var _started := -1.0
var _stalls := 0                   # frames over 50 ms on this side

func _init(lobby_client: LobbyClient, what: String, stun: String) -> void:
	lobby = lobby_client
	how = what
	link = DirectLink.new(lobby, stun)

func poll(now_ms: float) -> void:
	lobby.ping_every_ms = 250.0
	lobby.poll(now_ms)
	for e in lobby.events:
		if str(e.get("op", "")) == "error":
			print("linkcheck: lobby error ", JSON.stringify(e))
		link.hear(e, now_ms)
	lobby.events.clear()
	if not lobby.connected():
		return
	if not _asked:
		_asked = true
		_started = now_ms
		if how.begins_with("join:"):
			lobby.join(how.substr(5))
		else:
			lobby.create("link check", {}, "player")
	if lobby.lobby_id == "":
		return
	if _said == "" and lobby.is_leader():
		print("linkcheck: room ", lobby.lobby_id)
		_said = "idle"
	if not lobby.is_leader() and link.state == "idle" and lobby.seated() == 2:
		link.offer_to(str(lobby.room.get("host_player_id", "")), now_ms)
	link.poll(now_ms)
	if link.state != _said:
		_said = link.state
		print("linkcheck: ", link.state, " " + link.why if link.why != "" else "")
	if link.state == "failed":
		over = true
	if link.is_open():
		_exchange(now_ms)

func _exchange(now_ms: float) -> void:
	if _last_ms < 0.0:
		_last_ms = now_ms
	_due = minf(_due + (now_ms - _last_ms) * 0.06, 6.0)
	if now_ms - _last_ms > 50.0:
		_stalls += 1
	_last_ms = now_ms
	while _due >= 1.0 and _sent < COUNT:
		_due -= 1.0
		link.send(Wire.pack(Wire.TRIAL, 0, Wire.trial(_sent, _sent % BIG_EVERY == 0)))
		_sent += 1
	for d in link.inbox:
		var m := Wire.unpack(d)
		var n := Wire.read_ping(m.body)
		if m.type != Wire.TRIAL or n < 0 or n >= COUNT:
			_damaged += 1
			continue
		if _seen.has(n):
			_twice += 1
		elif n < _newest:
			_late += 1
		_seen[n] = true
		_newest = maxi(_newest, n)
		if d.size() == Wire.MAX_SIZE:
			_big += 1
	link.inbox.clear()
	if _sent >= COUNT and _done_ms < 0.0:
		_done_ms = now_ms
	if _done_ms >= 0.0 and now_ms - _done_ms > LINGER_MS:
		over = true
		result = {"sent": _sent, "shed": link.shed, "came": _seen.size(), "big": _big,
			"late": _late, "twice": _twice, "damaged": _damaged, "rtt_ms": snappedf(link.rtt(), 0.1),
			"lobby_rtt_ms": snappedf(lobby.rtt() if lobby != null else -1.0, 0.1), "open_ms": int(link.opened_ms), "stalls": _stalls}
		print("linkcheck: result ", JSON.stringify(result))
