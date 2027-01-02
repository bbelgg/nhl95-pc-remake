class_name MatchRoute
extends RefCounted
## Which way a room's match goes (docs/P2P.md): through the server, or between the two players' own
## browsers. While two people sit in a room it keeps a DirectLink between them (the one who joined
## offers it, the creator answers) and compares how long a player's move takes to the other one:
## through the server half of both round trips to it, on the direct link half of its round trip (a
## player's own moves show at once either way, and Authority shares the delay between the two). The
## creator's choice at Start is the one that counts; the other one's page shows the same numbers.
## A player who wants no direct connection (server_only) makes none, whosever room it is.

const MARGIN_MS := 5.0             # the direct way has to be better by this much
const PING_MS := 1000.0            # the lobby's round trip is measured this often in a room of two
const IDLE_PING_MS := 20000.0
const TRIES := 3                   # for a link that does not open or dies
const AGAIN_MS := 5000.0

var lobby: LobbyClient
var link: DirectLink               # null: not in a browser
var server_only := false
var _tries := 0
var _again := -1.0                 # when to try once more

func _init(lobby_client: LobbyClient, direct_link: DirectLink = null) -> void:
	lobby = lobby_client
	link = direct_link

## the player's own choice, kept between visits beside the name (PlayerName.PATH)
static func saved(path := PlayerName.PATH) -> bool:
	var cfg := ConfigFile.new()
	return cfg.load(path) == OK and cfg.get_value("player", "server_only", false) == true

func choose(only_server: bool, path := PlayerName.PATH) -> void:
	server_only = only_server
	_tries = 0
	var cfg := ConfigFile.new()
	cfg.load(path)
	cfg.set_value("player", "server_only", only_server)
	cfg.save(path)

## a link is wanted: two people here, and this one allows it
func wanted() -> bool:
	return link != null and not server_only and lobby.lobby_id != "" and lobby.seated() == 2

func hear(m: Dictionary, now_ms: float) -> void:
	if wanted():
		link.hear(m, now_ms)

## once a frame, not during a match
func poll(now_ms: float) -> void:
	# the lobby passes a link's messages only while the room's host is a player
	lobby.wait_host = "player" if wanted() else "server"
	lobby.ping_every_ms = PING_MS if lobby.seated() == 2 else IDLE_PING_MS
	if link == null:
		return
	if not wanted():
		_forget()
		return
	var other := str(lobby.seat(1 - lobby.my_slot()).get("player_id", ""))
	if link.peer_id != "" and link.peer_id != other:
		_forget()
	if not lobby.is_leader() and lobby.room_host() == "player":
		if link.state == "failed" and _again < 0.0:
			_again = now_ms + AGAIN_MS
		if _tries < TRIES and (link.state == "idle" or (link.state == "failed" and now_ms >= _again)):
			_tries += 1
			_again = -1.0
			link.offer_to(other, now_ms)
	if link.is_open():
		_tries = 0
	link.server_ms = lobby.rtt()
	_run(now_ms)

func _run(now_ms: float) -> void:
	link.poll(now_ms)
	link.packs.work()
	if not link.inbox.is_empty() and not link.farewell.is_empty():
		link.send(link.farewell)       # (the other one has not heard yet that this player left)
	link.inbox.clear()                 # (the last packets of a match that is over)

func _forget() -> void:
	_tries = 0
	_again = -1.0
	if link.state != "idle":
		link.close()

## from one player to the other through the server; with one of the ways not known the other one's
## round trip (as if both were alike), -1: not at all
func server_ms() -> float:
	var own := lobby.rtt()
	var other := link.peer_server_ms if link != null and link.is_open() else -1.0
	return (own + other) / 2.0 if minf(own, other) >= 0.0 else maxf(own, other)

## from one player to the other on the direct link, -1: not known
func direct_ms() -> float:
	return link.rtt() / 2.0 if link != null and link.is_open() and link.rtt() >= 0.0 else -1.0

## The match would go between the players if it started now. The lobby starts one only with the
## room's leader in seat 0: not in a room whose creator left while the server played its match.
func direct() -> bool:
	return wanted() and link.is_open() and lobby.leader_slot() == 0 and minf(lobby.rtt(), link.peer_server_ms) >= 0.0 \
		and direct_ms() >= 0.0 and direct_ms() + MARGIN_MS < server_ms()

## for the room's page, [[name, value]]: which way, and its delay beside the other one's
func text() -> Array:
	var on_server := "%d ms" % roundi(server_ms()) if server_ms() >= 0.0 else "measuring"
	if direct():
		return [["Connection", "Direct"], ["Delay", "%d ms (server %s)" % [roundi(direct_ms()), on_server]]]
	var way := "Server"
	if wanted() and link.state in ["gathering", "offered", "answered"]:
		way = "Server (trying direct)"
	elif wanted() and direct_ms() >= 0.0:
		on_server += " (direct %d ms)" % roundi(direct_ms())
	return [["Connection", way], ["Delay", on_server]]

## this player does not play the direct match that was started: the other one need not wait
func decline(_session: int, _seat: int) -> void:
	if link != null:
		link.close()

func close() -> void:
	if link != null:
		link.close()
