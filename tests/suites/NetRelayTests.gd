extends "res://tests/TestSuite.gd"
## NetRelayTests: NetSession over real WebSockets on this machine, with a relay of a few lines that
## routes as the server's does (docs/ONLINE.md): a lost connection is opened again, a player who
## leaves or falls silent is told to the other one, and another version of the game is refused.

const PORT := 47621
const FRAME := NetClient.TICK_MS

## The relay: ws://127.0.0.1:PORT/<slot>. The sender's slot goes in front of each datagram; the
## authority's go to every player, a player's ACK and INPUT to the authority only. A second connection
## of a slot takes the place of the first.
class Relay:
	var server := TCPServer.new()
	var fresh: Array = []
	var ends := {}                 # slot -> WebSocketPeer
	var shut: Array = []           # slots whose connections are refused
	var opened := 0
	func _init() -> void:
		server.listen(PORT, "127.0.0.1")
	func poll() -> void:
		while server.is_connection_available():
			var ws := WebSocketPeer.new()
			ws.inbound_buffer_size = 1 << 20
			ws.outbound_buffer_size = 1 << 20
			ws.max_queued_packets = 4096
			ws.accept_stream(server.take_connection())
			fresh.append(ws)
		for ws in fresh.duplicate():
			ws.poll()
			if ws.get_ready_state() == WebSocketPeer.STATE_OPEN:
				fresh.erase(ws)
				var slot := int(str(ws.get_requested_url()).get_file())
				if slot in shut:
					ws.close()
					continue
				opened += 1
				if ends.has(slot):
					ends[slot].close()
				ends[slot] = ws
		for slot in ends.keys():
			var ws: WebSocketPeer = ends[slot]
			ws.poll()
			while ws.get_available_packet_count() > 0:
				var d := ws.get_packet()
				for to in ends:
					if to == slot or (slot != 0 and to != 0 and Wire.type_of(d) in [Wire.ACK, Wire.INPUT]):
						continue
					if ends[to].get_ready_state() == WebSocketPeer.STATE_OPEN:
						ends[to].send(PackedByteArray([slot]) + d)
			if ws.get_ready_state() == WebSocketPeer.STATE_CLOSED:
				ends.erase(slot)
	func cut(slot: int) -> void:
		if ends.has(slot):
			ends[slot].close()
	func stop() -> void:
		for slot in ends:
			ends[slot].close()
		server.stop()

class Room extends LobbyClient:
	var people: Array = ["Ann", "Bob"]
	func connected() -> bool:
		return true
	func seated() -> int:
		return people.size() - people.count("")
	func seat(k: int) -> Dictionary:
		return {} if people[k] == "" else {"slot": k, "display_name": people[k], "player_id": people[k]}

## the authority and the players of one match on one machine
class Match:
	var relay := Relay.new()
	var nets: Array[NetSession] = []       # authority, home, away
	var room := Room.new("", "")
	var now := 0.0
	var told := [{}, {}, {}]
	func _init(humans := [true, true]) -> void:
		room.lobby_id = "room"
		for slot in 3:
			nets.append(NetSession.new("ws://127.0.0.1:%d/%d" % [PORT, slot], 7, slot, {}))
			nets[slot].humans = humans
			nets[slot].begin(Sim.new(), func(_n): return 40)
	func meet() -> void:
		for slot in [1, 2]:
			nets[slot].meet(room)
	func run(ms: float, until := Callable()) -> void:
		var end := now + ms
		while now < end and not (until.is_valid() and until.call()):
			now += FRAME
			relay.poll()
			for net in nets:
				if net.is_authority() or net.humans[net.slot - 1]:
					net.poll(now, 8)
					if net.rollback != null and net.state == "playing":
						net.rollback.advance(func() -> void: net.game.speech.heard.clear())
					told[net.slot][net.quiet()] = true
			OS.delay_usec(300)
	func stop() -> void:
		for net in nets:
			net.close()
			net.relay.poll()
		relay.stop()

func relay_tests() -> void:
	for t in [_reconnect, _cut_off, _left, _gone, _versions, _astray, _waits]:
		if not t.call():
			return
	print("relay: connections opened again, a player who left, other versions and desyncs are told")

func _bad(m: Match, what: String) -> bool:
	fail("relay: %s (states %s, ends %s, told %s)" % [what, m.nets.map(func(n): return n.state),
		m.nets.map(func(n): return n.close_reason), m.told.map(func(t): return t.keys())])
	m.stop()
	return false

## a connection that ends in the middle of a match: the player opens another one and plays the same match
func _reconnect() -> bool:
	var m := Match.new()
	m.meet()
	m.run(2000.0)
	if m.nets.any(func(n): return n.state != "playing") or m.told[1].size() > 2:
		return _bad(m, "no match to begin with")
	m.relay.cut(2)
	m.run(3000.0)
	var bob := m.nets[2]
	if bob.state != "playing" or bob.dials != 1 or m.relay.opened != 4:
		return _bad(m, "the lost connection was opened again %d times" % bob.dials)
	if bob.client.stepped < m.nets[0].authority.through - 30:
		return _bad(m, "after a new connection %d of %d steps" % [bob.client.stepped, m.nets[0].authority.through])
	if not m.nets[0].authority.desyncs.is_empty() or bob.quiet() != "" or m.nets[1].quiet() != "":
		return _bad(m, "not the same match after a new connection: %s" % str(m.nets[0].authority.desyncs))
	# the way is dead but nobody closes it: the same after a few seconds
	m.relay.ends.erase(2)
	m.run(9000.0)
	if bob.dials < 2 or bob.state != "playing" or bob.quiet() != "" or not m.nets[0].authority.desyncs.is_empty():
		return _bad(m, "a dead way: %d connections opened again" % bob.dials)
	m.stop()
	return true

## no way back: the player reads that it is tried, the other one whom nothing is heard from, both for
## as long as it takes; then it ends. A room that is gone ends it at once.
func _cut_off() -> bool:
	var m := Match.new()
	m.meet()
	m.run(1500.0)
	m.relay.shut = [2]
	m.relay.cut(2)
	var from := m.now
	m.run(12000.0)
	if m.nets[2].state != "playing" or not m.told[2].has("The connection is gone. Reconnecting for 6 s") \
			or not m.told[1].has("Nothing heard from Bob for 7 s") or m.nets[1].state != "playing":
		return _bad(m, "a player without a connection")
	m.relay.shut = []
	m.run(6000.0)
	if m.nets[2].quiet() != "" or m.nets[1].quiet() != "" or not m.nets[0].authority.desyncs.is_empty():
		return _bad(m, "a player back after 12 s")
	m.relay.shut = [2]
	m.relay.cut(2)
	from = m.now
	m.run(40000.0, func(): return m.nets[2].state == "closed")
	if absf(m.now - from - NetSession.LOST_MS) > 1500.0 or m.nets[2].quiet() != "The connection to the match was lost":
		return _bad(m, "given up after %.0f ms" % (m.now - from))
	m.room.lobby_id = ""
	m.relay.cut(1)
	m.run(1000.0, func(): return m.nets[1].state == "closed")
	if m.nets[1].state != "closed":
		return _bad(m, "a player without a room tries on")
	m.stop()
	return true

## Bob leaves: Ann reads it at once and plays on; when she leaves too, the server's match is over
func _left() -> bool:
	var m := Match.new()
	m.meet()
	m.run(1500.0)
	if m.nets[1].leave_text() != "Bob is told, and can go on alone.":
		return _bad(m, "the question says \"%s\"" % m.nets[1].leave_text())
	# (this relay does not read what came together with the end of a connection: the word first)
	m.nets[2]._send(Wire.pack(Wire.BYE, 7, Wire.bye(2)))
	m.run(50.0)
	m.nets[2].leave()
	m.run(500.0)
	if m.nets[2].state != "closed" or m.nets[1].quiet() != "Bob has left the match. Press Esc to leave it too" \
			or m.nets[1].leave_text() != "":
		return _bad(m, "Bob left, and Ann reads \"%s\"" % m.nets[1].quiet())
	var at := m.nets[1].client.stepped
	m.run(3000.0)
	if m.nets[1].client.stepped < at + 150 or m.nets[0].state != "playing" or not m.nets[0].authority.desyncs.is_empty():
		return _bad(m, "Ann does not play on: %d steps" % (m.nets[1].client.stepped - at))
	m.nets[1]._send(Wire.pack(Wire.BYE, 7, Wire.bye(1)))
	m.run(50.0)
	m.nets[1].leave()
	m.run(500.0)
	if m.nets[0].state != "closed" or m.nets[0].stay_ms(false) != 0.0:
		return _bad(m, "a match with nobody in it goes on")
	m.stop()
	return true

## Bob's page is closed: silent, and not in the room any more
func _gone() -> bool:
	var m := Match.new()
	m.meet()
	m.run(1500.0)
	m.relay.shut = [2]
	m.relay.cut(2)
	m.nets[2].close()
	m.room.people = ["Ann", ""]
	m.run(7000.0)
	var ok := m.nets[1].quiet() == "Bob has left the match. Press Esc to leave it too"
	# the server is gone too, the relay is not: Ann gives up
	m.nets[0].close()
	m.relay.ends.erase(0)
	var from := m.now
	m.run(20000.0, func(): return m.nets[1].state == "closed")
	if not ok or m.now - from < 9000.0 or m.now - from > 14000.0:
		return _bad(m, "a closed page (%s), a dead server given up after %.0f ms" % [ok, m.now - from])
	m.stop()
	return true

func _versions() -> bool:
	# [the server's version, whether it refuses, what the players read]
	for t in [[NetSession.RELOAD, 1], [NetSession.SERVER_OLD, -1]]:
		var m := Match.new()
		m.nets[0].version += t[1]
		m.run(3000.0, func(): return m.nets[1].state == "closed" and m.nets[2].state == "closed")
		if m.nets[1].quiet() != t[0] or m.nets[2].quiet() != t[0]:
			return _bad(m, "a server %d version ahead" % t[1])
		m.stop()
	# a pack whose room is another version's: it says hello, plays nothing and ends
	var m := Match.new()
	m.nets[0].refusing = true
	m.nets[0].version += 1
	m.run(5000.0, func(): return m.nets[0].state == "closed")
	if m.nets[0].state != "closed" or m.nets[0].authority.started_ms >= 0.0 or m.nets[1].quiet() != NetSession.RELOAD:
		return _bad(m, "a refusing server")
	m.stop()
	# (version "5" sealed without a hello)
	var relay := Relay.new()
	var old := NetSession.new("ws://127.0.0.1:%d/1" % PORT, 7, 1, {})
	old.client.send_tick = 1.0
	old.begin(Sim.new(), func(_n): return 40)
	for i in 100:
		relay.poll()
		old.poll(i * FRAME)
		OS.delay_usec(300)
	old._sealed_ms = 100.0
	old.poll(100.0 + NetSession.GREET_MS + 20.0)
	var said := old.quiet()
	old.close()
	relay.stop()
	# what a room must say about itself for a pack to play it
	var mine := LobbyClient._caps({"home": 3})
	var launch: Dictionary = JSON.parse_string(JSON.stringify({"match_caps": mine}))
	if said != NetSession.SERVER_OLD or not LobbyClient.plays(launch) or mine["nhl95"]["home"] != 3 \
			or [{}, {"match_caps": {"nhl95": {"home": 3}}}, {"match_caps": {"nhl95": {"version": 5.0}}},
				{"match_caps": {"nhl95": {"version": "x"}}}].any(LobbyClient.plays):
		fail("relay: a room's version: \"%s\", %s" % [said, launch])
		return false
	return true

## a machine whose state differs is found, logged and told to both
func _astray() -> bool:
	var m := Match.new()
	m.meet()
	m.run(1500.0)
	m.nets[0].authority.desyncs.append([1, 64])
	m.run(300.0)
	if not m.nets[2].quiet().begins_with("Your game no longer shows the same match") \
			or m.nets[1].quiet() != "Bob's game no longer shows the same match as yours" or m.nets[1].astray_step != 64:
		return _bad(m, "Bob out of step: \"%s\" and \"%s\"" % [m.nets[1].quiet(), m.nets[2].quiet()])
	m.stop()
	return true

## a match against the computer while somebody comes into the room: told for a while
func _waits() -> bool:
	var m := Match.new([true, false])
	m.room.people = ["Ann", ""]
	m.meet()
	m.run(1500.0)
	var alone := m.nets[1].quiet() + m.nets[1].leave_text()
	m.room.people = ["Ann", "Bob"]
	m.run(500.0)
	var said := m.nets[1].quiet()
	m.run(NetSession.WAITER_MS)
	if alone != "" or said != "Bob is in your room and waits for the next match" or m.nets[1].quiet() != "" \
			or m.nets[1].leave_text() != "Bob waits in the room for the next match.":
		return _bad(m, "somebody waits: \"%s\"" % said)
	m.stop()
	return true
