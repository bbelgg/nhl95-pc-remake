extends "res://tests/TestSuite.gd"
## NetTests: what online play relies on. Two machines run the same match from the same
## inputs (the control byte of each side per step), so the simulation must be a pure function
## of its start and those inputs, and SimDigest must notice when it is not.

const STEPS := 3600          # one minute of play at 60 steps a second
const CHECK_EVERY := DeterminismCheck.CHECK_EVERY

func determinism_tests() -> void:
	var t0 := Time.get_ticks_msec()
	var first := DeterminismCheck.run(STEPS)
	var ms := Time.get_ticks_msec() - t0
	var second := DeterminismCheck.run(STEPS)
	for i in first.size():
		if first[i] != second[i]:
			fail("two runs with the same inputs differ after %d steps" % ((i + 1) * CHECK_EVERY))
			return
	var differ := false
	# one changed input must change the state from then on, and not before (at one of these steps: while
	# the play is stopped nobody listens to the players)
	for at in [600, 1200, 1800]:
		var flipped := DeterminismCheck.run(STEPS, at)
		for i in flipped.size():
			if flipped[i] != first[i]:
				if i < at / CHECK_EVERY:
					fail("a change at step %d shows at step %d" % [at, (i + 1) * CHECK_EVERY])
					return
				differ = true
		if differ:
			break
	if not differ:
		fail("SimDigest did not notice a different input")
		return
	var sim := Sim.new()
	for i in 600:
		sim.step(8, 8, 0, 0)
	var d0 := Time.get_ticks_usec()
	for i in 100:
		SimDigest.of(sim)
	var digest_us := (Time.get_ticks_usec() - d0) / 100
	print("determinism: %d steps twice, same digests; a changed input shows; %d ms per run (%.2f ms a step incl. digests), digest %d us" % [
		STEPS, ms, float(ms) / STEPS, digest_us])

func wire_tests() -> void:
	var d := Wire.pack(Wire.INPUT, 0x1234, Wire.input(2, 77, PackedInt32Array([1, 0x118, 0x508])))
	var m := Wire.unpack(d)
	if m.is_empty() or m.type != Wire.INPUT or m.session != 0x1234 or m.slot != 2:
		fail("wire: input header %s" % str(m))
		return
	var r := Wire.read_input(m.body)
	if r.first_tick != 77 or r.rows != PackedInt32Array([1, 0x118, 0x508]):
		fail("wire: input body %s" % str(r))
		return
	# the relay's rules: 15..1200 bytes, body[0] = slot, FNV-1a trailer over the rest
	if d.size() < 15 or d[10] != 2 or d.decode_u32(d.size() - 4) != Wire.fnv1a(d, d.size() - 4):
		fail("wire: framing")
		return
	var bad := d.duplicate()
	bad[12] ^= 1
	if not Wire.unpack(bad).is_empty():
		fail("wire: a damaged datagram was accepted")
		return
	var s := Wire.read_seal(Wire.unpack(Wire.pack(Wire.SEAL, 1, Wire.seal(99, [2, -3], [[90, PackedInt32Array([1, 2])], [98, PackedInt32Array([3, 0x504])]]))).body)
	if s.through != 99 or s.slack != [2, -3] or s.runs[1][0] != 98 or s.runs[1][1] != PackedInt32Array([3, 0x504]):
		fail("wire: seal %s" % str(s))
		return
	var a := Wire.read_ack(Wire.unpack(Wire.pack(Wire.ACK, 1, Wire.ack(1, 500, 479, 0xdeadbeef))).body)
	if a.held != 500 or a.digest_tick != 479 or a.digest != 0xdeadbeef:
		fail("wire: ack %s" % str(a))
		return
	var h := Wire.read_hello(Wire.unpack(Wire.pack(Wire.HELLO, 1, Wire.hello(1, 2, 6))).body)
	var st := Wire.read_status(Wire.unpack(Wire.pack(Wire.STATUS, 1, Wire.status(0, 70000, 2, [300, 12]))).body)
	var bye := Wire.pack(Wire.BYE, 1, Wire.bye(2))
	if h != {"slot_count": 2, "version": 6} or st.step != 70000 or st.whose != 2 or st.silent.slice(0, 2) != [255, 12] \
			or bye.size() < 15 or Wire.type_of(bye) != Wire.BYE or Wire.type_of(PackedByteArray([1])) != -1:
		fail("wire: hello %s, status %s, bye %d bytes" % [h, st, bye.size()])
		return
	print("wire: input, seal, ack, hello and status round trip; damaged datagrams refused")

## what a DirectLink writes by itself: its message to the other player, and the pings. (The connection
## needs two browsers: tests/web/direct.mjs)
func direct_link_tests() -> void:
	var sdp := "v=0\r\no=- 1 2 IN IP4 127.0.0.1\r\nm=application 9 UDP/DTLS/SCTP webrtc-datachannel\r\na=mid:0\r\n"
	var udp4 := "candidate:1 1 udp 2113937151 192.168.1.20 50000 typ host"
	var tcp4 := "candidate:2 1 tcp 1518280447 192.168.1.20 9 typ host tcptype active"
	var udp6 := "candidate:3 1 udp 2113937150 2001:db8::1 50001 typ host"
	var o := DirectLink.read_text(DirectLink.write_text(sdp, [udp4, tcp4, udp6], 7))
	if o.is_empty() or o.gen != 7 or o.sdp != sdp + "a=%s\r\na=%s\r\na=%s\r\na=end-of-candidates\r\n" % [udp4, tcp4, udp6]:
		fail("direct link: the message does not come back whole: %s" % str(o))
		return
	# too long for the lobby: first the TCP addresses go, then the IPv6 ones
	var many := [udp4]
	for i in 60:
		many.append(tcp4)
	many.append(udp6)
	var fewer := DirectLink.write_text(sdp, many, 1)
	if "tcptype" in fewer or not "2001:db8::1" in fewer or not "192.168.1.20 50000" in fewer:
		fail("direct link: the TCP addresses should go first: %s" % fewer.right(300))
		return
	for i in 60:
		many.append(udp6)
	fewer = DirectLink.write_text(sdp, many, 1)
	if "2001:db8::1" in fewer or not "192.168.1.20 50000" in fewer or fewer.length() > DirectLink.TEXT_MAX:
		fail("direct link: then the IPv6 ones: %s" % fewer.right(300))
		return
	if DirectLink.write_text(sdp, [], 1) != "" or DirectLink.write_text(sdp + "x".repeat(4000), [udp4], 1) != "":
		fail("direct link: a message without an address, or too long, must not go out")
		return
	for bad in ["", "x", "[]", "{", "{\"gen\":1}", "{\"gen\":\"1\",\"sdp\":\"v=0\"}", "{\"gen\":1,\"sdp\":\"hello\"}"]:
		if not DirectLink.read_text(bad).is_empty():
			fail("direct link: accepted %s" % bad)
			return
	if Wire.read_ping(Wire.unpack(Wire.pack(Wire.PING, 0, Wire.ping(0, 70000))).body) != 70000 \
			or Wire.pack(Wire.TRIAL, 0, Wire.trial(3, true)).size() != Wire.MAX_SIZE or Wire.read_ping(PackedByteArray([1])) != -1:
		fail("direct link: ping and trial")
		return
	if DirectLink.median([]) != -1.0 or DirectLink.median([9.0, 1.0, 5.0]) != 5.0:
		fail("direct link: median")
		return
	print("direct link: messages, their limits and pings")

class _ClosingChannel extends WebRTCDataChannelExtension:
	var asked := 0
	func _poll() -> Error:
		return OK
	func _get_ready_state() -> WebRTCDataChannel.ChannelState:
		return WebRTCDataChannel.STATE_CLOSING
	func _get_available_packet_count() -> int:
		asked += 1
		return 1 if asked < 20 else 0      # (the engine's never ends)

## the codes of "Play a friend with a code" (LinkCode), and which paste CodeLink refuses with which words. (The
## connection needs two browsers: tests/web/code.mjs)
func link_code_tests() -> void:
	const PRINT := "47:55:1E:DF:1D:4E:C1:5F:9E:30:A8:5E:E5:C6:5D:AD:46:F0:E1:44:62:7C:DD:26:EA:F4:D1:CF:02:B4:46:90"
	var chrome := "v=0\r\no=- 7471635162697991379 2 IN IP4 127.0.0.1\r\ns=-\r\nt=0 0\r\na=group:BUNDLE 0\r\nm=application 9 UDP/DTLS/SCTP webrtc-datachannel\r\nc=IN IP4 0.0.0.0\r\na=ice-ufrag:QwMR\r\na=ice-pwd:/Cm0PbjhwtqivGhWSbwxeELT\r\na=ice-options:trickle\r\na=fingerprint:sha-256 %s\r\na=setup:actpass\r\na=mid:0\r\na=sctp-port:5000\r\na=max-message-size:262144\r\n" % PRINT
	var hidden := "candidate:123292375 1 udp 2113937151 b4dd1f49-167d-4ec2-90c7-7d87200a484d.local 49847 typ host generation 0 network-cost 999"
	var seen := "candidate:842163049 1 udp 1677729535 203.0.113.7 61234 typ srflx raddr 0.0.0.0 rport 0 generation 0"
	var seen6 := "candidate:9 1 UDP 1677729535 2001:db8:0:12::a0f 443 typ srflx raddr :: rport 9"
	var useless := ["candidate:2 1 tcp 1518280447 192.168.1.20 9 typ host tcptype active", "candidate:3 1 udp 1 127.0.0.1 5 typ host",
		"candidate:4 1 udp 1 fe80::1 5 typ host", "candidate:5 1 udp 1 198.51.100.9 70000 typ host", "candidate:6 2 udp 1 198.51.100.9 7 typ host",
		"candidate:7 1 udp 1 198.51.100.9 7 typ relay", "candidate:8 1 udp 1 1.2.3 7 typ host", "candidate", "", "candidate:9 1 udp 1 x.local 7 typ host"]
	var code := LinkCode.write(LinkCode.INVITE, 4123456789, 8, chrome, useless + [hidden, seen, hidden])
	var o := LinkCode.read(code, 8)
	if o.get("kind") != LinkCode.INVITE or o.id != 4123456789 or code.length() > 150:
		fail("link code: %d characters, %s" % [code.length(), str(o)])
		return
	var sdp: String = o.sdp
	for part in ["a=ice-ufrag:QwMR\r\n", "a=ice-pwd:/Cm0PbjhwtqivGhWSbwxeELT\r\n", "a=fingerprint:sha-256 %s\r\n" % PRINT, "a=setup:actpass\r\n",
			" 203.0.113.7 61234 typ srflx raddr 0.0.0.0 rport 0\r\n", " b4dd1f49-167d-4ec2-90c7-7d87200a484d.local 49847 typ host\r\n"]:
		if not part in sdp:
			fail("link code: %s is not in the description:\n%s" % [part.c_escape(), sdp])
			return
	if sdp.count("a=candidate:") != 2:
		fail("link code: addresses of no use went along:\n%s" % sdp)
		return
	# Firefox: longer words, the fingerprint first, "active" in a reply
	var firefox := "v=0\r\na=fingerprint:sha-256 %s\r\nm=application 9 UDP/DTLS/SCTP webrtc-datachannel\r\na=setup:active\r\na=mid:0\r\na=ice-pwd:0123456789abcdef0123456789abcdef\r\na=ice-ufrag:01234567\r\na=sctp-port:5000\r\n" % PRINT
	var reply := LinkCode.write(LinkCode.REPLY, 7, 8, firefox, [seen6])
	o = LinkCode.read(reply, 8)
	if o.get("kind") != LinkCode.REPLY or not "a=setup:active" in o.sdp or not " 2001:db8:0:12:0:0:0:a0f 443 typ srflx" in o.sdp:
		fail("link code: Firefox's reply: %s" % str(o))
		return
	# as it comes out of a chat or a mail
	for text in ["Hi! " + code, code + " see you", "Play me:\n" + code.insert(60, "\r\n> ".left(2)).insert(110, "\n") + "\n\nBen", "\u201c" + code + "\u201d", code + "\u200b"]:
		if LinkCode.read(text, 8).get("sdp") != sdp:
			fail("link code: not found in %s: %s" % [text.c_escape(), str(LinkCode.read(text, 8))])
			return
	for text in ["", "hello", "NHL95", code.substr(3)]:
		if LinkCode.read(text, 8).get("problem") != "none":
			fail("link code: a code in %s?" % text)
			return
	for n in range(LinkCode.PREFIX.length(), code.length()):
		var other := "B" if code[n] == "A" else "A"
		for text in [code.left(n), code.left(n) + other + code.substr(n + 1)]:
			if not LinkCode.read(text, 8).get("problem") in (["cut", "version"] if n < 9 else ["cut"]):
				fail("link code: a damaged code was taken: %s" % text)
				return
	if LinkCode.read(code, 9) != {"problem": "version", "version": 8}:
		fail("link code: another version: %s" % str(LinkCode.read(code, 9)))
		return
	# made by hand to put lines of its own into the description: a right checksum, and still refused
	var b := PackedByteArray([LinkCode.FORMAT << 4, 8, 1, 0, 0, 0, 12])
	b.append_array("ab\r\na=evil:1".to_ascii_buffer())
	b.append(24)
	b.append_array("x".repeat(24).to_ascii_buffer())
	b.resize(b.size() + 32)
	b.append_array([1, LinkCode.V4, 10, 0, 0, 1, 1, 1])
	b.resize(b.size() + 4)
	b.encode_u32(b.size() - 4, Wire.fnv1a(b, b.size() - 4))
	if LinkCode.read(LinkCode.PREFIX + Marshalls.raw_to_base64(b).replace("/", "="), 8).get("problem") != "cut":
		fail("link code: a line of somebody else's got into the description")
		return
	for bad in [chrome.replace("sha-256", "sha-1"), chrome.replace("a=mid:0", "a=mid:1"), chrome.replace("QwMR", "Q-MR"), chrome.replace("ice-pwd", "x")]:
		if LinkCode.write(LinkCode.INVITE, 1, 8, bad, [seen]) != "":
			fail("link code: written from an unusual description")
			return
	if LinkCode.write(LinkCode.INVITE, 1, 8, chrome, useless) != "":
		fail("link code: written without an address")
		return
	var version := int(LobbyClient.GAME_VERSION)
	var link := CodeLink.new()
	link.state = "offered"
	link._id = 5
	var said := []
	for text in ["hi", code.left(80), LinkCode.write(0, 5, version, chrome, [seen]), LinkCode.write(0, 6, version, chrome, [seen]),
			LinkCode.write(1, 6, version, firefox, [seen]), LinkCode.write(1, 5, version + 1, firefox, [seen]), LinkCode.write(1, 5, version - 1, firefox, [seen])]:
		said.append(link.take(text, 0.0))
	link.state = "idle"
	said.append(link.take(LinkCode.write(1, 5, version, firefox, [seen]), 0.0))
	if said != ["none", "cut", "own", "invite", "other", "newer", "older", "reply"] or not said.all(func(w): return CodeLink.WRONG.has(w)):
		fail("code link: wrong pastes are told as %s" % str(said))
		return
	# a room's channel that closes still counts its words, and gives none of them
	var closing := _ClosingChannel.new()
	link._room = closing
	link.state = "answered"
	link.poll(0.0)
	link._room = null
	if not link.heard.is_empty() or closing.asked > 1:
		fail("code link: a closing channel was asked %d times and gave %s" % [closing.asked, link.heard])
		return
	print("link code: %d characters; damage, other versions and foreign lines refused" % code.length())

## the authority and two players over a simulated network (latency, jitter, loss): every
## machine must play the same match, and few rows may need a substitute
class Link:
	var queue: Array = []     # [arrival ms, datagram, to]
	var rng := RandomNumberGenerator.new()
	var base := 0.0
	var jitter := 0.0
	var loss := 0.0
	func send(now: float, d: PackedByteArray, to: int) -> void:
		if rng.randf() < loss:
			return
		queue.append([now + base + rng.randf() * jitter, d, to])
	func due(now: float) -> Array:
		var out := []
		var keep := []
		for q in queue:
			(out if q[0] <= now else keep).append(q)
		queue = keep
		out.sort_custom(func(a, b): return a[0] < b[0])
		return out

## the authority as the server runs it (NetSession drops the sound queues after each poll, which
## seals one step in the usual case): each step starts with empty queues (SimDigest covers them)
class ServerAuthority extends Authority:
	func _step_sim(t: int) -> void:
		if game != null:
			game.sim.sfx_queue.clear()
			game.sim.music_queue.clear()
		super(t)

func _loopback(one_way_ms: Array, jitter_ms: float, loss: float, steps: int, rollback := false,
		predict := Rollback.Predict.REPEAT, snap_every := -1, new_sim := func() -> Sim: return Sim.new()) -> Dictionary:
	var no_clips := func(_n): return 40
	var auth: Authority = (ServerAuthority if rollback else Authority).new(7, 2, OnlineMatch.new(new_sim.call(), no_clips))
	var clients := [NetClient.new(7, 1), NetClient.new(7, 2)]
	var games := [OnlineMatch.new(new_sim.call(), no_clips), OnlineMatch.new(new_sim.call(), no_clips)]
	var rbs := []
	if rollback:
		for i in 2:
			var rb := Rollback.new(clients[i], games[i])
			rb.predict = predict
			if snap_every >= 0:
				rb.snap_every = snap_every
			rbs.append(rb)
	var drain := func(g: OnlineMatch) -> void:      # what Main's sound layer would take
		g.sim.sfx_queue.clear()
		g.sim.music_queue.clear()
		g.speech.heard.clear()
	var ahead_sum := 0.0
	var ahead_n := 0
	var ahead_max := 0
	var frame_sum := 0
	var frame_max := 0
	var frames := 0
	var slow := 0
	var pads := [DeterminismCheck.Pad.new(11), DeterminismCheck.Pad.new(22)]
	var up := []      # player -> authority, one link per player
	var down := []    # authority -> player
	for i in 2:
		var l := Link.new()
		l.rng.seed = 100 + i
		l.base = one_way_ms[i]
		l.jitter = jitter_ms
		l.loss = loss
		up.append(l)
		var k := Link.new()
		k.rng.seed = 200 + i
		k.base = one_way_ms[i]
		k.jitter = jitter_ms
		k.loss = loss
		down.append(k)
	var frame_rng := RandomNumberGenerator.new()
	frame_rng.seed = 5
	var now := 0.0
	auth.start(now)
	var lag_sum := 0.0
	var lag_n := 0
	var subs_at_2s := PackedInt64Array()
	while auth.through < steps:
		if subs_at_2s.is_empty() and auth.through >= 120:
			subs_at_2s = auth.substituted.duplicate()
		now += 16.0 + frame_rng.randf() * 1.4
		auth.advance(now)
		for d in auth.outbox:
			for i in 2:
				down[i].send(now, d, i)
		auth.outbox.clear()
		for i in 2:
			for q in down[i].due(now):
				clients[i].receive(q[1])
			var row: int = pads[i].next()[0]
			if frame_rng.randf() < 0.01:
				row = OnlineMatch.row(row, OnlineMatch.CMD_LINE + frame_rng.randi() % 4)
			clients[i].advance(now, row)
			for d in clients[i].outbox:
				up[i].send(now, d, -1)
			clients[i].outbox.clear()
			if rollback:
				var rb: Rollback = rbs[i]
				rb.advance(drain.bind(games[i]))
				if auth.through >= 120:
					var ahead: int = rb.present() - 1 - clients[i].held()
					ahead_sum += ahead
					ahead_n += 1
					ahead_max = maxi(ahead_max, ahead)
					frame_sum += rb.frame_us
					frame_max = maxi(frame_max, rb.frame_us)
					if rb.frame_us > 4000:
						slow += 1
					frames += 1
				lag_sum += auth.clock(now) - rb.present()
			else:
				while clients[i].ready() > 0:
					games[i].step(clients[i].next_step())
					clients[i].after_step(games[i].sim)
				lag_sum += auth.clock(now) - clients[i].stepped
			lag_n += 1
		for i in 2:
			for q in up[i].due(now):
				auth.receive(q[1], now)
	var same := true
	var n := mini(clients[0].stepped, clients[1].stepped)
	for i in 2:
		for s in 2:
			if clients[i].sealed[s].slice(0, n) != auth.rows[s].slice(0, n):
				same = false
	var settled := PackedInt64Array([auth.substituted[0] - subs_at_2s[0], auth.substituted[1] - subs_at_2s[1]])
	var out := {"same_rows": same, "desyncs": auth.desyncs.size(), "subs": settled, "subs_total": auth.substituted,
		"stepped": [clients[0].stepped, clients[1].stepped], "lag": lag_sum / maxi(lag_n, 1),
		"slack": auth.slack, "digest_checked": mini(clients[0].digest_tick, clients[1].digest_tick)}
	# the steps the authority has played (it may hold a seat's rows of later ones)
	out["rows"] = auth.rows.map(func(r): return r.slice(0, auth.through + 1))
	out["share"] = auth.share
	out["digest"] = SimDigest.of(auth.game.sim)
	if rollback:
		# each player's confirmed state: back to it, then on along the authority's rows to the
		# authority's step; the two matches must be the same
		var end_ok := []
		for i in 2:
			var rb: Rollback = rbs[i]
			var c := rb.confirmed
			if games[i].steps != c:
				var at := -1
				for k in rb.snaps:
					if k <= c and k > at:
						at = k
				if at < 0:
					end_ok.append("no snapshot at or before %d" % c)
					continue
				rb.snaps[at].restore(games[i])
				c = at
			for t in range(c, auth.through + 1):
				games[i].step([auth.rows[0][t], auth.rows[1][t]])
			end_ok.append(SimDigest.of(games[i].sim) == SimDigest.of(auth.game.sim))
		out.merge({"end_same": end_ok, "confirmed": [rbs[0].confirmed, rbs[1].confirmed],
			"rollbacks": [rbs[0].rollbacks, rbs[1].rollbacks], "restepped": [rbs[0].restepped, rbs[1].restepped],
			"mispredicted": [rbs[0].mispredicted, rbs[1].mispredicted], "waited": [rbs[0].waited, rbs[1].waited],
			"ahead": ahead_sum / maxi(ahead_n, 1), "ahead_max": ahead_max,
			"worst": [rbs[0].worst, rbs[1].worst], "slow_frames": slow,
			"split_ms": [rbs[0].snap_us / 1000, rbs[0].restore_us / 1000, rbs[0].digest_us / 1000, rbs[0].total_us / 1000],
			"frame_ms": frame_sum / 1000.0 / maxi(frames, 1), "frame_max_ms": frame_max / 1000.0,
			"last_digest_same": [auth.digests.get(clients[0].digest_tick, -1) == clients[0].digest,
				auth.digests.get(clients[1].digest_tick, -1) == clients[1].digest]})
	return out

## a loopback's result for a message, without the rows
static func _brief(r: Dictionary) -> String:
	var b := r.duplicate()
	b.erase("rows")
	return str(b)

func loopback_tests() -> void:
	for case in [[[10.0, 10.0], 4.0, 0.0], [[25.0, 60.0], 15.0, 0.02]]:
		var r := _loopback(case[0], case[1], case[2], 1800)
		var subs: PackedInt64Array = r.subs
		print("loopback %s ms, jitter %s, loss %s: %s" % [str(case[0]), case[1], case[2], _brief(r)])
		if not r.same_rows or r.desyncs > 0:
			fail("loopback: the players did not play the authority's match (%s)" % _brief(r))
			return
		if r.digest_checked < 1500:
			fail("loopback: digests were not exchanged (%s)" % _brief(r))
			return
		# after the clocks settle (the first two seconds), a late row should be rare: < 2 %
		if subs[0] > 33 or subs[1] > 33:
			fail("loopback: too many substitute rows %s" % str(subs))
			return

## players that missed rows get them again: after a long stall of the server, after a loss that hit
## one player only, and when a player comes long after the start. Rows only, over a perfect link
## except for what `drop` takes: drop.call(step, player) true loses the SEALs of that frame.
func _catch_up(what: String, frames: int, drop: Callable, stall_at := -1, late_at := 0) -> void:
	var auth := Authority.new(7)
	var clients := [NetClient.new(7, 1), NetClient.new(7, 2)]
	var now := 0.0
	auth.start(now)
	var largest := 0
	for f in frames:
		now += 1500.0 if f == stall_at else NetClient.TICK_MS
		auth.advance(now)
		var box := auth.outbox.duplicate()
		auth.outbox.clear()
		for i in 2:
			if i == 1 and f < late_at:
				continue
			for d in box:
				largest = maxi(largest, d.size())
				if not drop.call(f, i):
					clients[i].receive(d)
			clients[i].advance(now, 8)
			for d in clients[i].outbox:
				auth.receive(d, now)
			clients[i].outbox.clear()
	for i in 2:
		var h: int = clients[i].held()
		if h < auth.through - 3:
			fail("catch up, %s: player %d holds %d of %d steps" % [what, i + 1, h, auth.through])
		for s in 2:
			if clients[i].sealed[s] != auth.rows[s].slice(0, clients[i].sealed[s].size()):
				fail("catch up, %s: player %d has other rows than the server" % [what, i + 1])
	if largest > Wire.MAX_SIZE:
		fail("catch up, %s: a datagram of %d bytes" % [what, largest])

## the authority's rows: one goes out as soon as it is here, a late one is waited for, an empty seat's
## never, and a player far away runs behind by its share of the delay
func authority_tests() -> void:
	var at := func(t: float) -> float: return t * Authority.TICK_MS
	var put := func(a: Authority, seat: int, t: int, row: int, when: float) -> void:
		a.receive(Wire.pack(Wire.INPUT, 7, Wire.input(seat + 1, t, PackedInt32Array([row]))), at.call(when))
	var a := Authority.new(7)
	a.start(0.0)
	for t in 60:
		put.call(a, 0, t, 0x18, t + 1.5)
		if t != 50:
			put.call(a, 1, t, 0x21, t + 1.5)
		a.outbox.clear()
		a.advance(at.call(t + 1.6))
		if t == 50:
			var s := Wire.read_seal(Wire.unpack(a.outbox[-1]).body)
			if a.through != 49 or s.runs[0][0] + s.runs[0][1].size() != 51 or s.runs[1][0] + s.runs[1][1].size() != 50:
				fail("authority: a row did not go out before the other seat's: through %d, %s" % [a.through, str(s)])
				return
		if t == 56:                      # five steps late
			put.call(a, 1, 50, 0x21, t + 1.7)
	if a.through != 59 or a.substituted != PackedInt64Array([0, 0]) or a.rows[1][50] != 0x21:
		fail("authority: a row five steps late was lost: through %d, substitutes %s" % [a.through, str(a.substituted)])
		return
	a.advance(at.call(60 + 3 + Authority.GRACE + 1))
	if a.through != 60 or a.rows[0][60] != 0x08:
		fail("authority: after the grace a substitute, once: through %d" % a.through)
		return
	var alone := Authority.new(7)
	alone.absent = [false, true]
	alone.start(0.0)
	for t in 20:
		put.call(alone, 0, t, 5, t + 0.5)
		alone.advance(at.call(t + 0.6))
	if alone.through != 19:
		fail("authority: an empty seat is waited for (%d)" % alone.through)
		return
	var far := _loopback([10.0, 70.0], 2.0, 0.0, 900, true)
	if far.share[0] > 0.2 or absf(far.share[1] - 60.0 / Authority.TICK_MS) > 0.8:
		fail("authority: the delay is shared as %s" % str(far.share))
		return
	print("authority: rows at once, late ones waited for, empty seats not, the delay shared %s" % str(far.share))

## a player's steps: one per physics tick however uneven the clock is; the pace makes up a drift
func pacing_tests() -> void:
	var c := NetClient.new(7, 1)
	var rng := RandomNumberGenerator.new()
	rng.seed = 3
	c.receive(Wire.pack(Wire.SEAL, 7, Wire.seal(0, [2, 2], [[0, PackedInt32Array([8])], [0, PackedInt32Array([8])]])))
	var now := 0.0
	var uneven := 0
	var paces := {}
	for i in 3000:
		var through := maxi(c.tick - 5, 0)
		var rows := PackedInt32Array()
		rows.resize(mini(through + 1, 40))
		var first := through + 1 - rows.size()
		# the clock is two steps off after a third of the time
		c.receive(Wire.pack(Wire.SEAL, 7, Wire.seal(through, [2, 2], [[first, rows], [first, rows]])))
		if i == 1000:
			c.send_tick += 2.0
		now += 1000.0 / (60.0 + c.pace)
		var before := c.tick
		c.advance(now + rng.randf() * 6.0, 8)
		c.outbox.clear()
		if i > 5 and c.tick - before != 1:
			uneven += 1
		paces[c.pace] = paces.get(c.pace, 0) + 1
	if uneven > 0 or absf(c.send_tick - 0.5 - c.tick) > 1.5 or paces.get(0, 0) < 2500 or not paces.has(1):
		fail("pacing: %d uneven steps, %.2f from the clock, paces %s" % [uneven, c.send_tick - 0.5 - c.tick, str(paces)])
	else:
		print("pacing: even steps, paces %s" % str(paces))

func catch_up_tests() -> void:
	var none := func(_f, _i): return false
	_catch_up("no loss", 200, none)
	_catch_up("a stall of the server", 300, none, 100)
	_catch_up("a short loss for one player", 300, func(f, i): return i == 0 and f >= 100 and f < 105)
	_catch_up("a long loss for one player", 900, func(f, i): return i == 0 and f >= 100 and f < 500)
	_catch_up("a player who comes late", 1600, none, -1, 1300)
	_catch_up("a player who comes late and misses the first SEALs", 1600, func(f, i): return i == 1 and f < 1310, -1, 1300)
	# a player who left does not make the SEALs grow
	var auth := Authority.new(7)
	auth.start(0.0)
	auth.receive(Wire.pack(Wire.HELLO, 7, Wire.hello(2, 2, 0)), 0.0)
	for f in 1000:
		auth.outbox.clear()
		auth.advance(f * Authority.TICK_MS)
	auth.outbox.clear()
	auth.advance(1003 * Authority.TICK_MS)
	if auth.outbox.size() != 1 or auth.outbox[0].size() > 200:
		fail("catch up: %d SEALs to nobody, the first of %d bytes" % [auth.outbox.size(), auth.outbox[0].size()])
	# rows from the far future are not kept
	for k in 50:
		auth.receive(Wire.pack(Wire.INPUT, 7, Wire.input(1, 100000 + k * 8, PackedInt32Array([1, 1, 1, 1, 1, 1, 1, 1]))), 16000.0)
	auth.receive(Wire.pack(Wire.INPUT, 7, Wire.input(1, auth.through + 5, PackedInt32Array([1]))), 16000.0)
	if auth._pending[0].size() != 1:
		fail("catch up: %d rows kept, want the one that is due soon" % auth._pending[0].size())
	# the match's server gone: a player gives up after a while, not because its tab was hidden
	var net := NetSession.new("ws://127.0.0.1:9/none", 7, 1, {})
	net.client.send_tick = 10.0
	net._server_gone(0.0, true)
	if net._server_gone(60000.0, false):
		fail("silent server: one long frame ends the match")
	var t := 60000.0
	net._server_gone(t, true)
	while t < 120000.0 and not net._server_gone(t, false):
		t += 16.0
	if absf(t - 60000.0 - NetSession.SILENT_MS) > 100.0:
		fail("silent server: given up after %.0f ms" % (t - 60000.0))
	net.close()
	print("catch up: stall, loss for one player and late players all reach the newest step")

## one end of a direct link without browsers: what it sends takes the simulated way to `other`
class FakeLink extends DirectLink:
	var way := Link.new()
	var other: FakeLink = null
	var now := 0.0
	func _init(seed_value: int, one_way: float, jitter: float, loss: float) -> void:
		super(null)
		state = "open"
		way.rng.seed = seed_value
		way.base = one_way
		way.jitter = jitter
		way.loss = loss
	func poll(now_ms: float) -> void:
		now = now_ms
		for q in other.way.due(now_ms):
			inbox.append(q[1])
		if other.state != "open" and state == "open":
			state = "failed"
			why = "the channel closed"
	func send(d: PackedByteArray) -> bool:
		way.send(now, d, 0)
		return true
	func close() -> void:
		state = "idle"

## one player of a direct match falls silent: the other one is told, and the match ends soon when the
## lobby says that the silent one has left the room, later when it does not
func _direct_quiet() -> bool:
	for case in [[0, true], [1, true], [0, false]]:       # [who falls silent, whether it left the room]
		var links := [FakeLink.new(301, 10.0, 4.0, 0.0), FakeLink.new(302, 10.0, 4.0, 0.0)]
		links[0].other = links[1]
		links[1].other = links[0]
		var gone: int = case[0]
		var lobby := SeatedLobby.new("", "")
		links[1 - gone].lobby = lobby
		var nets := []
		for i in 2:
			nets.append(DirectSession.new(links[i], 7, i, {}))
			nets[i].begin(Sim.new(), func(_n): return 40)
		var now := 0.0
		var told := {}
		var left: DirectSession = nets[1 - gone]
		var ended := -1.0
		for f in 60 * 14:
			now += NetClient.TICK_MS
			if f == 120 and (left.quiet() != "" or left.state != "playing"):
				fail("direct match: \"%s\" is said of a match that goes well (%s)" % [left.quiet(), left.state])
				return false
			if f == 120 and case[1]:
				lobby.people = 1
			for i in 2:
				if i == gone and f >= 120:
					continue
				nets[i].poll(now, 8)
				nets[i].rollback.advance(func() -> void: nets[i].game.speech.heard.clear())
			told[left.quiet()] = true
			if left.state == "closed":
				ended = now - 120 * NetClient.TICK_MS
				break
		links[0].other = null
		var what := "direct match, player %d silent, left %s: ended after %.0f ms (%s), said %s" % [gone, case[1], ended, left.close_reason, told.keys()]
		if ended < (2000.0 if case[1] else 9900.0) or ended > (2200.0 if case[1] else 10300.0) \
				or not told.has("Nothing heard from the other player for 1 s") \
				or left.quiet() != ("The other player has left the match" if case[1] else "The connection to the other player was lost"):
			fail(what)
			return false
		print(what)
	return true

## one player leaves a direct match: the other one hears it even when the words are lost, the link stays
## for the next match, and a match that is not the same on both machines is told to both
func _direct_leave() -> bool:
	for gone in 2:
		var links := [FakeLink.new(311, 10.0, 4.0, 0.0), FakeLink.new(312, 10.0, 4.0, 0.0)]
		links[0].other = links[1]
		links[1].other = links[0]
		var nets := []
		for i in 2:
			nets.append(DirectSession.new(links[i], 7, i, {}))
			nets[i].begin(Sim.new(), func(_n): return 40)
			nets[i].names = ["Ann", "Bob"]
		var seated := SeatedLobby.new("", "")
		seated.lobby_id = "room"
		seated.player_id = "me"
		seated.room = {"slots": [{"slot": gone, "player_id": "me"}, {"slot": 1 - gone, "player_id": "you"}]}
		var route := MatchRoute.new(seated, links[gone])
		var now := 0.0
		var astray := []
		var heard := -1.0
		for f in 400:
			now += NetClient.TICK_MS
			if f == 100:
				nets[0].referee.desyncs.append([1, 64])
			if f == 130:
				astray = [nets[0].quiet(), nets[1].quiet()]
			if f == 200:
				links[gone].way.loss = 1.0       # (all three of its goodbyes are lost)
				nets[gone].leave()
				links[gone].way.loss = 0.0
			for i in 2:
				if i == gone and f >= 200:
					route.poll(now)
				elif nets[i].state != "closed":
					nets[i].poll(now, 8)
					nets[i].rollback.advance(func() -> void: nets[i].game.speech.heard.clear())
			if heard < 0.0 and nets[1 - gone].state == "closed":
				heard = now - 200 * NetClient.TICK_MS
		var said: String = nets[1 - gone].quiet()
		var fine: bool = links.all(func(l): return l.state == "open")
		links[0].other = null
		if heard < 0.0 or heard > 200.0 or not fine or said != ["Ann", "Bob"][gone] + " has left the match" \
				or astray.any(func(s): return not s.begins_with("The two games no longer")):
			fail("direct match, player %d leaves: heard after %.0f ms, links open %s, said \"%s\", before it %s" % [gone, heard, fine, said, astray])
			return false
	print("direct match: a player who leaves is told, the link stays; a desync is told to both")
	return true

class SeatedLobby extends LobbyClient:
	var people := 2
	func connected() -> bool:
		return true
	func seated() -> int:
		return people

## a match between two players without the server (DirectSession): both play the referee's rows with
## the same digests, over a way that loses and reorders. A creator whose page stands still stops the
## match instead of filling it with substitutes, a guest whose page stands still catches up, both
## steer by their own controls again soon after, and the match ends for the one who is left.
func direct_match_tests() -> void:
	var no_clips := func(_n): return 40
	for case in [[10.0, 4.0, 0.01], [50.0, 20.0, 0.03]]:
		var links := [FakeLink.new(301, case[0], case[1], case[2]), FakeLink.new(302, case[0], case[1], case[2])]
		links[0].other = links[1]
		links[1].other = links[0]
		var nets := []
		for i in 2:
			var net := DirectSession.new(links[i], 7, i, {})
			net.begin(Sim.new(), no_clips)
			nets.append(net)
		if nets[0].is_authority() or nets[1].referee != null:
			fail("direct match: the creator is a player with a referee, the guest has none")
			return
		var pads := [DeterminismCheck.Pad.new(11), DeterminismCheck.Pad.new(22)]
		var referee: Authority = nets[0].referee
		var now := 0.0
		var asleep := [0.0, 0.0]          # until when each page stands still
		var ahead := [0, 0]
		var calm := 0
		var marks := {}
		for f in 1500:
			now += NetClient.TICK_MS
			if f == 500:
				marks["creator sleeps"] = [referee.through, referee.substituted.duplicate()]
				asleep[0] = now + 3000.0
			if f == 760:
				marks["creator is back"] = [referee.through, referee.substituted.duplicate()]
			if f == 900:
				asleep[1] = now + 3000.0
			for i in 2:
				if now < asleep[i]:
					continue
				var net: DirectSession = nets[i]
				net.poll(now, pads[i].next()[0])
				net.rollback.advance(func() -> void: net.game.speech.heard.clear())
				if f > 1300:
					calm += 1 - i
					ahead[i] += net.rollback.present() - 1 - referee.through
		var what := "direct match, %.0f ms each way, loss %.2f" % [case[0], case[2]]
		var c := [nets[0].rollback.confirmed, nets[1].rollback.confirmed]
		print("%s: %s, confirmed %s, substitutes %s, late %s, desyncs %s, digests to %d, ahead of the referee %.1f / %.1f, rollbacks %d / %d, held back %d / %d" % [
			what, nets[0].state, str(c), str(referee.substituted), str(referee.late), str(referee.desyncs), nets[1].client.digest_tick,
			ahead[0] / float(calm), ahead[1] / float(calm), nets[0].rollback.rollbacks, nets[1].rollback.rollbacks,
			nets[0].rollback.waited, nets[1].rollback.waited])
		if not referee.desyncs.is_empty() or nets[0].state != "playing" or nets[1].state != "playing":
			fail("%s: desyncs %s, %s, %s" % [what, str(referee.desyncs), nets[0].state, nets[1].state])
			return
		if nets[1].client.digest_tick < 1140 or nets[0].client.digest_tick < 1140:
			fail("%s: digests were not exchanged" % what)
			return
		for i in 2:
			for s in 2:
				var got: PackedInt32Array = nets[i].client.sealed[s]
				if got.size() < 1200 or got != referee.rows[s].slice(0, got.size()):
					fail("%s: player %d has other rows than the referee" % [what, i])
					return
		var a: Array = marks["creator sleeps"]
		var b: Array = marks["creator is back"]
		# 260 frames, 180 of them asleep (and up to PAUSE_MS of them counted)
		if b[0] - a[0] > 110 or b[1][0] - a[1][0] > 8 or b[1][1] - a[1][1] > 40:
			fail("%s: the creator's pause was played: %s, then %s" % [what, str(a), str(b)])
			return
		# (the delay is shared: neither is further ahead than the way and some frames)
		if maxi(ahead[0], ahead[1]) / float(calm) > (case[0] + case[1]) / NetClient.TICK_MS + 5.0:
			fail("%s: a player's clock did not come back after the pauses" % what)
			return
		links[0].close()
		nets[1].poll(now + 16.0, 8)
		if nets[1].state != "closed":
			fail("%s: the match goes on without its creator" % what)
			return
		links[0].other = null               # (they hold each other)
	if not _direct_quiet() or not _direct_leave():
		return
	# two players who are not in the same state: the referee notices, though it plays no match itself
	var alone := Authority.new(7)
	alone.start(0.0)
	alone.through = 120                    # (the steps they tell of are sealed)
	alone.receive(Wire.pack(Wire.ACK, 7, Wire.ack(1, 60, 59, 1234)), 1000.0)
	alone.receive(Wire.pack(Wire.ACK, 7, Wire.ack(2, 60, 59, 1234)), 1000.0)
	alone.receive(Wire.pack(Wire.ACK, 7, Wire.ack(1, 120, 119, 1234)), 2000.0)
	alone.receive(Wire.pack(Wire.ACK, 7, Wire.ack(2, 120, 119, 99)), 2000.0)
	if alone.desyncs != [[1, 119]]:
		fail("direct match: desyncs %s, want one at step 119" % str(alone.desyncs))

## rollback (stage 2): two players that predict and correct, over 25 ms and 60 ms each way with
## jitter and loss. The authority sees no desync, each player's confirmed state is the
## authority's, and the shown step runs ahead of the sealed one by about the round trip.
const RB_STEPS := 3000

func rollback_tests() -> void:
	# the prediction rule for the other seats: the rule chosen must not mispredict more
	var mis := {}
	for mode in [Rollback.Predict.REPEAT, Rollback.Predict.DIRECTION]:
		var r := _loopback([25.0, 25.0], 15.0, 0.02, 1800, true, mode)
		var m: Array = r.mispredicted
		mis[mode] = m[0][1] + m[1][0]        # the other seat's rows each player got wrong
		print("rollback predict %s: mispredicted %s, rollbacks %s, restepped %s" % [
			Rollback.Predict.keys()[mode], str(m), str(r.rollbacks), str(r.restepped)])
	if mis[Rollback.Predict.REPEAT] > mis[Rollback.Predict.DIRECTION]:
		fail("rollback: repeating the last row mispredicts more than its direction (%s)" % str(mis))
	for one_way in [25.0, 60.0]:
		var r := _loopback([one_way, one_way], 15.0, 0.02, RB_STEPS, true)
		print("rollback %s ms each way, jitter 15, loss 0.02: %s" % [one_way, _brief(r)])
		if not r.same_rows or r.desyncs > 0:
			fail("rollback %s ms: the players did not play the authority's match (%s)" % [one_way, _brief(r)])
			return
		if r.end_same != [true, true] or r.last_digest_same != [true, true]:
			fail("rollback %s ms: a player's confirmed state is not the authority's (%s)" % [one_way, _brief(r)])
			return
		if r.digest_checked < RB_STEPS - 300:
			fail("rollback %s ms: digests were not confirmed (%s)" % [one_way, _brief(r)])
			return
		# the shown step is ahead of the sealed one by the round trip and the frames at both ends
		var expect: float = 2.0 * (one_way + 7.5) / NetClient.TICK_MS + 2.0
		if absf(r.ahead - expect) > 3.0:
			fail("rollback %s ms: %.1f steps ahead of the seal, expected about %.1f" % [one_way, r.ahead, expect])
			return
		if r.rollbacks[0] == 0 or r.restepped[0] == 0:
			fail("rollback %s ms: nothing was mispredicted (no test)" % one_way)
			return
		print("rollback %s ms: %.1f steps ahead of the seal (max %d), rollbacks %s, restepped %s, %.3f ms a frame (worst %.2f), lag behind the authority %.1f steps" % [
			one_way, r.ahead, r.ahead_max, str(r.rollbacks), str(r.restepped), r.frame_ms, r.frame_max_ms, r.lag])
	# one player near, one far: a seat's rows come long before the step is sealed
	var uneven := _loopback([8.0, 75.0], 8.0, 0.02, 1800, true)
	if not uneven.same_rows or uneven.desyncs > 0 or uneven.end_same != [true, true]:
		fail("rollback, one far player: %s" % _brief(uneven))
		return
	# the switch: with rollback off a player's session steps only sealed rows (stage 1, as
	# loopback_tests plays it); on, it gets a Rollback
	for on in [true, false]:
		var net := NetSession.new("ws://127.0.0.1:9/none", 7, 1, {})
		net.rollback_on = on
		net.begin(Sim.new(), func(_n): return 40)
		if (net.rollback != null) != on:
			fail("rollback: the session's switch (%s) is not obeyed" % on)
		net.close()
		net.game.finish()
	var off := _loopback([60.0, 60.0], 15.0, 0.02, 1800)
	print("rollback off, 60 ms each way: lag behind the authority %.1f steps (stage 1), desyncs %d" % [off.lag, off.desyncs])
	if off.desyncs > 0 or not off.same_rows:
		fail("rollback off: the player did not play the authority's match (%s)" % _brief(off))

## MatchSnapshot (rollback): a restored match steps into exactly the states it stepped into the
## first time, after replaying the same rows and after a detour on other rows. A short match
## (45 s periods) is played twice from the start; the second run rolls back at several points
## (early, mid-period, before the first stoppage, before the first goal, before a period's end,
## near the end of the match) and must still give the first run's digest after every step.
const SNAP_PERIOD := 45
const SNAP_K := 90                 # steps played ahead of a snapshot (a long rollback)

func snapshot_tests() -> void:
	if not _snapshot_sources_ok():
		return
	var game := _snap_game()
	var rows := _snap_rows(31, 40000)
	var other := _snap_rows(77, 40000)
	# first run: the digest after every step, and where the match events are
	var digests := PackedInt64Array()
	var first_whistle := -1
	var first_goal := -1
	var period_end := -1
	var goals := 0
	var period := game.sim.period_num
	while not game.sim.finished and game.steps < rows.size():
		game.step(rows[game.steps])
		digests.append(SimDigest.of(game.sim))
		var s := game.steps
		if first_whistle < 0 and game.sim.whistle_ready and s > 300:
			first_whistle = s
		var g := game.sim.teams[0].goals + game.sim.teams[1].goals
		if first_goal < 0 and g != goals:
			first_goal = s
		goals = g
		if period_end < 0 and game.sim.period_num != period and s > 300:
			period_end = s
		period = game.sim.period_num
	game.finish()
	var total := game.steps
	if not game.sim.finished:
		fail("snapshot: the short match did not finish in %d steps" % total)
		return
	var points := [200, SNAP_PERIOD * 30, first_whistle - 20, first_goal - 30, period_end - 40, total - SNAP_K - 5]
	points = points.filter(func(p): return p > 0)
	points.sort()
	print("snapshot: %s, match of %d steps, goals %d, first whistle %d, first goal %d, period end %d; rollbacks at %s" % [
		"Original rosters" if game.sim.teams[0].info != null else "placeholder teams", total, goals, first_whistle, first_goal, period_end, str(points)])
	# second run with the rollbacks
	game = _snap_game()
	var take_us := 0
	var timed := [0, 0]            # restore µs, restores (the lambda below shares the array)
	for p in points:
		p = maxi(p, game.steps)     # (this point may lie within the steps played after the last one)
		while game.steps < p:
			game.step(rows[game.steps])
			if SimDigest.of(game.sim) != digests[game.steps - 1]:
				fail("snapshot: after the rollback before step %d the match went elsewhere (step %d)" % [p, game.steps])
				game.finish()
				return
		var k := mini(SNAP_K, total - p)
		var t0 := Time.get_ticks_usec()
		var snap := MatchSnapshot.take(game)
		take_us += Time.get_ticks_usec() - t0
		var dump := SimDigest.dump(game.sim)
		var deep := _snap_deep(game)
		var rng_state := PuckLogic.rng.state
		var again := func(src: Array, label: String) -> bool:
			var t1 := Time.get_ticks_usec()
			snap.restore(game)
			timed[0] += Time.get_ticks_usec() - t1
			timed[1] += 1
			if game.steps != p or PuckLogic.rng.state != rng_state or SimDigest.dump(game.sim) != dump:
				fail("snapshot at %d: the restore (%s) did not bring back the state (%s)" % [p, label,
					_snap_first_diff(dump, SimDigest.dump(game.sim))])
				return false
			if _snap_deep(game) != deep:
				fail("snapshot at %d: the restore (%s) left a difference outside SimDigest" % [p, label])
				return false
			return true
		for i in k:
			game.step(rows[p + i])
		if not again.call(rows, "after the same rows"):
			game.finish()
			return
		for i in k:
			game.step(rows[p + i])
			if SimDigest.of(game.sim) != digests[p + i]:
				fail("snapshot at %d: replaying the same rows differs at step %d" % [p, p + i + 1])
				game.finish()
				return
		if not again.call(rows, "after replaying"):
			game.finish()
			return
		var diverged := false
		for i in 3:
			PuckLogic.rng.randi()     # (as a dangerous rebound does: a restore must undo this)
		for i in k:
			game.step(other[p + i])
			diverged = diverged or SimDigest.of(game.sim) != digests[p + i]
		if not diverged:
			fail("snapshot at %d: the other rows did not change the match (no test)" % p)
		if not again.call(other, "after other rows"):
			game.finish()
			return
		for i in k:
			game.step(rows[p + i])
			if SimDigest.of(game.sim) != digests[p + i]:
				fail("snapshot at %d: after a detour on other rows, the rows differ at step %d" % [p, p + i + 1])
				game.finish()
				return
	# on to the end: the rollbacks left nothing behind
	while game.steps < total:
		game.step(rows[game.steps])
		if SimDigest.of(game.sim) != digests[game.steps - 1]:
			fail("snapshot: after the rollbacks the match went elsewhere at step %d" % game.steps)
			game.finish()
			return
	if not game.sim.finished:
		fail("snapshot: the second run did not finish with the first")
	# the cost, at a busy moment (mid-period)
	var bench := _snap_game()
	for i in SNAP_PERIOD * 30:
		bench.step(rows[i])
	var b0 := Time.get_ticks_usec()
	var s0: MatchSnapshot
	for i in 200:
		s0 = MatchSnapshot.take(bench)
	var b1 := Time.get_ticks_usec()
	for i in 200:
		s0.restore(bench)
	var b2 := Time.get_ticks_usec()
	var s1 := Time.get_ticks_usec()
	for i in 200:
		bench.step(rows[SNAP_PERIOD * 30 + i])
	var s2 := Time.get_ticks_usec()
	bench.finish()
	game.finish()
	print("snapshot: %d rollbacks of up to %d steps, same digests; take %.3f ms, restore %.3f ms (a step %.3f ms)" % [
		points.size(), SNAP_K, (b1 - b0) / 200000.0, (b2 - b1) / 200000.0, (s2 - s1) / 200000.0])
	print("snapshot: in the rollback runs take %.3f ms, restore %.3f ms on average" % [
		take_us / 1000.0 / points.size(), timed[0] / 1000.0 / maxi(timed[1], 1)])

## an online match as Main sets one up, with the Original rosters when the game files are there
## (else the placeholder teams), both seats played by people
func _snap_game() -> OnlineMatch:
	var sim := Sim.new()
	sim.set_period_length(SNAP_PERIOD)
	var db := RosterSets.exhibition_database(RosterSets.ORIGINAL)
	if db != null:
		sim.set_teams(db.load_team(0), db.load_team(1))
	sim.user1_team = 1
	sim.user2_team = 2
	sim.assign_users()
	return OnlineMatch.new(sim, func(_n): return 40)

## scripted rows for both seats: the pads, now and then a line change (F1-F4) or the goalie pulled
func _snap_rows(seed_value: int, n: int) -> Array:
	var pads := [DeterminismCheck.Pad.new(seed_value), DeterminismCheck.Pad.new(seed_value + 1)]
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value * 7 + 3
	var out := []
	out.resize(n)
	for i in n:
		var row := []
		for s in 2:
			var r: int = pads[s].next()[0]
			var x := rng.randf()
			if x < 0.01:
				r = OnlineMatch.row(r, OnlineMatch.CMD_LINE + rng.randi() % 4)
			elif x < 0.0103:
				r = OnlineMatch.row(r, OnlineMatch.CMD_PULL_GOALIE)
			row.append(r)
		out[i] = row
	return out

## everything a snapshot holds, as text (the containers SimDigest leaves out: the replay ring,
## the crowd, dictionaries, the line tables, the speech clock)
func _snap_deep(game: OnlineMatch) -> String:
	var s := MatchSnapshot.take(game)
	return var_to_str([s._sim, s._entities, s._teams, s._line_tables, s._replay, s._crowd,
		s._rng_state, s._steps, s._prev, s._speech_left, s._speech_heard])

func _snap_first_diff(a: PackedStringArray, b: PackedStringArray) -> String:
	for i in mini(a.size(), b.size()):
		if a[i] != b[i]:
			return "%s / %s" % [a[i], b[i]]
	return "sizes %d / %d" % [a.size(), b.size()]

## the snapshot's knowledge of the scripts: every property with an accessor (no storage of its own)
## is in MatchSnapshot.SKIP, and the only objects in the copied variables are the replay's frame
func _snapshot_sources_ok() -> bool:
	var files := {"Sim": "res://sim/Sim.gd", "Entity": "res://sim/Entity.gd", "Team": "res://sim/Team.gd",
		"Replay": "res://sim/Replay.gd", "Record": "res://sim/Crowd.gd"}
	var re := RegEx.create_from_string("(?m)^\\s*var ([a-z_0-9]+)(\\s*:\\s*[A-Za-z0-9_.\\[\\]]+)?\\s*:\\s*(#.*)?$")
	for kind in files:
		var src := FileAccess.get_file_as_string(files[kind])
		if src.is_empty():
			fail("snapshot: cannot read %s" % files[kind])
			return false
		for m in re.search_all(src):
			if not (m.get_string(1) in MatchSnapshot.SKIP[kind]):
				fail("snapshot: %s.%s has an accessor but MatchSnapshot copies it" % [kind, m.get_string(1)])
				return false
	var game := _snap_game()
	for i in 600:
		game.step([8, 8])
	var s := MatchSnapshot.take(game)
	# an injury's line change writes the roster's line table (rare in a scripted match: forced here)
	var info: Database.TeamInfo = game.sim.teams[0].info
	if info != null:
		var before := info.line_table.duplicate()
		info.line_table[0] ^= 0x7f
		s.restore(game)
		if info.line_table != before:
			fail("snapshot: the restore did not bring back the line table")
			game.finish()
			return false
	game.finish()
	var found := []
	_snap_objects([s._sim, s._entities, s._teams, s._replay, s._crowd, s._speech_heard], found)
	for o in found:
		if not (o is ReplayFrame):
			fail("snapshot: an object in the copied variables would be shared: %s" % str(o))
			return false
	return true

func _snap_objects(v, out: Array) -> void:
	if v is Object:
		out.append(v)
	elif v is Array:
		for x in v:
			_snap_objects(x, out)
	elif v is Dictionary:
		for x in v.values():
			_snap_objects(x, out)
		for x in v.keys():
			_snap_objects(x, out)

## the setup of a room's match from the launch message: each person's own team over the creator's
## choice, and nothing else of what another machine sent
func pick_tests() -> void:
	var choice := {"home": 3, "away": 7, "set_home": 0, "set_away": 1, "period_length": 120, "speed": 2}
	var launch := func(offers: Array, people := [true, true]) -> Dictionary:
		var slots := []
		for k in 2:
			if people[k]:
				var s := {"slot": k, "player_id": "p%d" % k, "ready": true}
				if offers[k] != null:
					s["mod_offer"] = offers[k]
				slots.append(s)
		# as the lobby sends it: JSON, whose numbers are floats
		return JSON.parse_string(JSON.stringify({"match_caps": {"host": "server", "nhl95": choice}, "slots": slots}))
	var teams := func(l: Dictionary) -> Array:
		var c: Dictionary = OnlineMatch.from_launch(l).config
		return [c.set_home, c.home, c.set_away, c.away]
	var offer := func(s, t) -> Dictionary: return {"nhl95": {"set": s, "team": t}}
	var plain := [0, 3, 1, 7]
	var a: Dictionary = offer.call(3, 31)
	var b: Dictionary = offer.call(4, 6)
	var cases := [
		["no pick", [null, null], [true, true], plain],
		["both picks", [a, b], [true, true], [3, 31, 4, 6]],
		["home pick", [a, null], [true, true], [3, 31, 1, 7]],
		["away pick", [null, b], [true, true], [0, 3, 4, 6]],
		["same all star team", [offer.call(0, 26), offer.call(0, 26)], [true, true], [0, 26, 0, 26]],
		["solo", [a, null], [true, false], [3, 31, 1, 7]],
	]
	var garbage := [[], "x", 5, true, {}, {"nhl95": null}, {"nhl95": 3}, {"nhl95": [0, 1]}, {"nhl95": {}},
		{"nhl95": {"set": 0}}, {"nhl95": {"team": 1}}, offer.call(-1, 0), offer.call(5, 0), offer.call(0, -1),
		offer.call(0, 28), offer.call(4, 7), offer.call(1, 14), offer.call("0", "1"), offer.call(0, "1"),
		offer.call(true, 1), offer.call(0, 1.5), offer.call(1e300, 1), offer.call(0, 1e300), offer.call(0, -1e300),
		offer.call(9223372036854775807, 1), offer.call([], {}), offer.call(0, null)]
	for g in garbage:
		cases.append(["garbage %s" % str(g), [g, g], [true, true], plain])
		cases.append(["garbage %s beside a pick" % str(g), [g, b], [true, true], [0, 3, 4, 6]])
	for c in cases:
		var got: Array = teams.call(launch.call(c[1], c[2]))
		if got != c[3]:
			fail("picks: %s gives %s, not %s" % [c[0], str(got), str(c[3])])
			return
	# numbers that JSON does not have
	if not OnlineMatch.pick_of({"mod_offer": offer.call(NAN, INF)}).is_empty():
		fail("picks: NAN accepted")
		return
	# a pick changes the team and its roster set only
	var greedy := {"nhl95": {"set": 3, "team": 31, "period_length": 30, "speed": 0, "goalie_away": false, "user1": 0}, "home": 1}
	var with: Dictionary = OnlineMatch.from_launch(launch.call([greedy, null])).config
	var without: Dictionary = OnlineMatch.from_launch(launch.call([null, null])).config
	for k in without:
		if with[k] != without[k] and not k in ["home", "set_home"] or typeof(with[k]) != typeof(without[k]):
			fail("picks: a pick changed %s" % k)
			return
	if with.size() != without.size() or with.home != 31:
		fail("picks: the greedy pick gives %s" % str(with))
		return
	# garbage settings of a creator give the defaults
	var bad := OnlineMatch.config({"home": "x", "speed": [], "anthem": {}, "period_length": null, "rebound_pcts": 4})
	if bad != OnlineMatch.config({}):
		fail("picks: garbage settings give %s" % str(bad))
		return
	if not _mirror_all_stars():
		return
	print("picks: from_launch with both, one, none, solo and %d garbage picks" % garbage.size())

## the menus never pair an all star team with itself, two online players can: it must play
func _mirror_all_stars() -> bool:
	var db := RosterSets.exhibition_database(RosterSets.ORIGINAL)
	if db == null:
		fail("picks: no original database")
		return false
	for team in [26, 27]:
		var sim := Sim.new()
		sim.set_teams(db.load_team(team), db.load_team(team), {}, false, {})
		var pads := [DeterminismCheck.Pad.new(11), DeterminismCheck.Pad.new(22)]
		var game := OnlineMatch.new(sim, func(_n): return 40)
		for i in 7200:
			game.step([pads[0].next()[0], pads[1].next()[0]])
			sim.sfx_queue.clear()
			sim.music_queue.clear()
			game.speech.heard.clear()
		game.finish()
		var dressed := [0, 0]
		for e in sim.entities:
			if e.roster_idx >= 0 and e.line_slot >= 0 and e.slot < 12:
				dressed[0 if e.slot < 6 else 1] += 1
		if game.steps != 7200 or sim.clock_seconds >= sim.period_length:
			fail("picks: all star team %d against itself does not play (clock %d)" % [team, sim.clock_seconds])
			return false
		print("picks: all star team %d against itself: clock %d, score %d-%d, on the ice %s" % [team,
			sim.clock_seconds, sim.teams[0].goals, sim.teams[1].goals, str(dressed)])
	return true

## the settings of a room -------------------------------------------------------------------------

## a launch message as the lobby sends it: through JSON; picks: per seat a pick, or null without a person
func _launch(choice: Dictionary, picks: Array) -> Dictionary:
	var slots := []
	for k in 2:
		if picks[k] != null:
			slots.append({"slot": k, "player_id": "p%d" % k, "ready": true, "mod_offer": {"nhl95": picks[k]}})
	return JSON.parse_string(JSON.stringify({"match_caps": {"host": "server", "nhl95": choice}, "slots": slots}))

## one machine's match of a launch message, set up by the match scene's own code (view/Main.gd);
## wire_slot: 0 the server, 1 or 2 a player
func _machine_sim(launch: Dictionary, wire_slot := 0) -> Sim:
	var m = load("res://view/Main.gd").new()
	m.config = OnlineMatch.from_launch(launch).config
	m.online = NetSession.new("ws://127.0.0.1:9/none", 7, wire_slot, m.config)
	m._read_settings()
	OnlineMatch.apply_statics(m.config)
	OnlineMatch.attach_databases(m.config)
	if m.online.client != null:
		m.online.authority = Authority.new(7)      # (no pictures and sounds, like the server)
	# the tests run before the GameFiles autoload is ready: only while this match loads
	var gf := (Engine.get_main_loop() as SceneTree).root.get_node_or_null("GameFiles")
	var ready: bool = gf != null and gf.available()
	if gf != null and not ready:
		gf.set_game_dir(gf.repository_game_dir(), false)
	m._load_assets()
	if gf != null and not ready:
		gf._index.clear()
		gf.game_dir = ""
	m.online.close()
	var sim: Sim = m.sim
	m.free()
	return sim

## A team of a pack that only one of the machines has: it comes with the pick and the room's choices, and the match
## is the same step by step
func guest_match_tests() -> void:
	var kept := RosterPacks.places
	var pack: RosterPacks.Pack = RosterPacks.all().values().back()
	var last := pack.teams.size() - 1
	var choice := OnlineMatch.with_packs({"set_home": 0, "home": 2, "set_away": pack.number, "away": 0, "period_length": 120})
	var launch := _launch(choice, [OnlineMatch.pick_with_pack({"set": pack.number, "team": last}), null])
	var digests := []
	var teams := []
	for places: Array in [kept, []]:
		RosterPacks.places = places
		RosterPacks.refresh()
		var setup := OnlineMatch.from_launch(launch)
		if setup.missing != [] or (setup.config.set_home >= GuestTeam.FIRST) == (places == kept):
			fail("guest match: missing %s, sets %d and %d" % [setup.missing, setup.config.set_home, setup.config.set_away])
		var sim := _machine_sim(launch)
		var game := OnlineMatch.new(sim, func(_n): return 40)
		var pads := [DeterminismCheck.Pad.new(3), DeterminismCheck.Pad.new(4)]
		var seen := []
		for i in 3600:
			game.step([pads[0].next()[0], pads[1].next()[0]])
			sim.sfx_queue.clear()
			sim.music_queue.clear()
			if i % 60 == 59:
				seen.append(SimDigest.of(sim))
		game.finish()
		digests.append(seen)
		teams.append([sim.team_info[0].city, sim.team_info[1].city, sim.clock_seconds])
	RosterPacks.places = kept
	RosterPacks.refresh()              # (which forgets the guests too)
	if digests[0] != digests[1] or teams[0] != teams[1] or teams[0][0] == teams[0][1]:
		fail("guest match: with the pack %s, without it %s, the same %s" % [teams[0], teams[1], digests[0] == digests[1]])
	print("guest match: %s against %s, 3600 steps the same with and without the pack" % [teams[0][0], teams[0][1]])

## every setting of the Exhibition screen's first column reaches the match of the server and of the
## player, from the menu's own rows, and leaves nothing behind in the player's menu
func settings_tests() -> void:
	var before := OnlineMatch.save_statics()
	# save_statics knows every variable of MatchSettings
	var re := RegEx.create_from_string("(?m)^static var ([a-z_]+)")
	var names := re.search_all(FileAccess.get_file_as_string("res://sim/MatchSettings.gd")).map(func(x): return x.get_string(1))
	for n in names:
		if not n in OnlineMatch.STATICS or before.get(n) == null:
			fail("online settings: MatchSettings.%s is not kept over an online match" % n)
			return
	var ok := _settings_reach()
	OnlineMatch.restore_statics(before)
	PuckLogic.rng = null
	if ok and OnlineMatch.save_statics() != before:
		fail("online settings: the statics were not restored")
	elif ok:
		print("online settings: envelope, rebounds, power and speeds reach server and player; %d statics restored" % names.size())

func _settings_reach() -> bool:
	var fm := FrontMenu.new(null)
	fm.reset_exhibition()
	var row_of := func(label: String) -> int:
		for i in FrontMenu.setting_specs().size():
			if FrontMenu.setting_specs()[i][0] == label:
				return i
		return -1
	MatchSettings.goalie_envelope = 2
	for want in [[0, 0, 0], [1, 16, 6], [2, 32, 8]]:
		FrontMenu.toggled_flags(0x7bff, row_of.call("Goalie Envelope"), true)      # Right on the row
		var launch := _launch(fm.online_choice(), [null, null])
		var mine := OnlineMatch.save_statics()
		for wire_slot in 3:
			MatchSettings.goalie_envelope = 1 if want[0] == 0 else 0     # a machine's own menu is no matter
			var sim := _machine_sim(launch, wire_slot)
			if [sim.goalie_envelope_lateral, sim.goalie_envelope_depth] != want.slice(1):
				fail("online settings: Goalie Envelope %d arrives as %d, %d on machine %d" % [want[0],
					sim.goalie_envelope_lateral, sim.goalie_envelope_depth, wire_slot])
				return false
		OnlineMatch.restore_statics(mine)
	# the rebounds: each mode with its percentages, as they are in the creator's menu
	MatchSettings.goalie_rebounds = 0
	MatchSettings.shot_power = 2
	MatchSettings.speed = 1
	MatchSettings.pass_speed = 1
	MatchSettings.over_glass_shots = 1
	for mode in [1, 2, 3, 0]:
		FrontMenu.toggled_flags(0x7bff, row_of.call("Goalie Rebounds"), true)
		var room := OnlineMatch.save_statics()
		var launch := _launch(fm.online_choice(), [null, null])
		for wire_slot in 3:
			# another player's menu
			MatchSettings.goalie_rebounds = 1
			MatchSettings.goalie_rebound_restore_custom()
			MatchSettings.goalie_rebound_pct_crease = 70
			MatchSettings.goalie_rebound_snapshot_custom()
			MatchSettings.shot_power = 0
			MatchSettings.speed = 0
			var own := OnlineMatch.save_statics()
			_machine_sim(launch, wire_slot)
			for n in ["goalie_rebounds", "goalie_rebound_pct_blue", "goalie_rebound_pct_crease",
					"goalie_rebound_traffic_bonus_pct", "goalie_rebound_accuracy_bonus_pct",
					"goalie_rebound_velocity_bonus_pct", "goalie_skill_rebound_bonus_pct",
					"goalie_rebound_cornerward_pct", "goalie_rebound_rinkward_pct", "goalie_rebound_goalward_pct",
					"shot_power", "speed", "pass_speed", "over_glass_shots"]:
				var got = OnlineMatch.save_statics()[n]
				if got != room[n]:
					fail("online settings: rebounds mode %d: %s is %s, not %s on machine %d" % [mode, n, got, room[n], wire_slot])
					return false
			OnlineMatch.restore_statics(own)
			if OnlineMatch.save_statics() != own or MatchSettings.goalie_rebound_custom_pct_crease != 70:
				fail("online settings: the joiner's own settings changed")
				return false
		OnlineMatch.restore_statics(room)
	# what came over the network is made valid
	var cases := [
		[{"goalie_rebounds": 7}, 0, OnlineMatch.DEFAULT_REBOUND_PCTS],
		[{"goalie_rebounds": "1"}, 0, OnlineMatch.DEFAULT_REBOUND_PCTS],
		[{"goalie_rebounds": 1, "rebound_pcts": [50, 20, 15, -30, 900, 7, 80, 60]}, 1, [50, 50, 0, 0, 100, 0, 80, 20]],
		[{"goalie_rebounds": 1, "rebound_pcts": [1, 1, 0, 0, 0, 5, 100, 100]}, 1, [1, 1, 0, 0, 0, 5, 100, 0]],
		[{"goalie_rebounds": 3, "rebound_pcts": [1, 2, 3]}, 3, OnlineMatch.DEFAULT_REBOUND_PCTS],
		[{"goalie_rebounds": 2, "rebound_pcts": [1, 2, 3, 4, 5, 6, 7, "8"]}, 2, OnlineMatch.DEFAULT_REBOUND_PCTS],
		[{"goalie_rebounds": 2, "rebound_pcts": [1e300, 2, 3, 4, 5, 6, 7, 8]}, 2, OnlineMatch.DEFAULT_REBOUND_PCTS],
		[{"goalie_rebounds": 1e300}, 0, OnlineMatch.DEFAULT_REBOUND_PCTS],
		[{}, 0, OnlineMatch.DEFAULT_REBOUND_PCTS],            # a player of version "2"
	]
	for c in cases:
		var got := OnlineMatch.config(JSON.parse_string(JSON.stringify(c[0])))
		if got.goalie_rebounds != c[1] or got.rebound_pcts != c[2]:
			fail("online settings: %s gives mode %s, %s" % [str(c[0]), got.goalie_rebounds, str(got.rebound_pcts)])
			return false
	return OnlineMatch.config({"period_length": -5}).period_length == 1

## each player's own cursor, position lock and lines: they arrive for its side, only with the team
## they were made for, and nothing invalid does
func own_pick_tests() -> void:
	var before := OnlineMatch.save_statics()
	var keep := [Session.line_override.duplicate(true), Session.scratches.duplicate(true),
		Session.home_team, Session.away_team, Session.exhibition_sets.duplicate()]
	_own_picks()
	Session.line_override = keep[0]
	Session.scratches = keep[1]
	Session.home_team = keep[2]
	Session.away_team = keep[3]
	Session.set_exhibition_set(0, keep[4][0])
	Session.set_exhibition_set(1, keep[4][1])
	OnlineMatch.restore_statics(before)

## a valid edited line table of a team as hex: `edits` random substitutions of the line editor
func _edited_lines(info: Database.TeamInfo, seed_value: int, edits := 6) -> String:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var ed := ExLineEdit.new()
	ed.load_team(info.index, info, info.line_table)
	var done := 0
	for i in 400:
		var was := ed.lt.duplicate()
		var slot := rng.randi_range(0, 0x27)
		var c := ed.candidates(slot)
		if c.is_empty() or ed.substitute(slot, c[rng.randi() % c.size()]) < 0 or ed.lt == was:
			continue
		if not OnlineMatch.lines_valid(ed.lt, info):       # the editor allows a player twice in a line
			ed.lt = was
			continue
		done += 1
		if done >= edits and not ed.scratch_list().is_empty():
			break
	# a reserve stays out, when nobody did so far
	for r in 25:
		if ed.scratch_list().is_empty() and info.player(r) != null and not ed.lt.slice(0, 0x28).has(r):
			ed.lt[0x28] = r
	return ed.lt.hex_encode()

func _own_picks() -> void:
	var dbs := {}
	# the rules for a line table are those of the line editor
	var firsts := ExLineEdit.CATS.map(func(c): return c["first"]) + [ExLineEdit.SCRATCH_FIRST]
	if firsts != OnlineMatch.LINE_UNITS or OnlineMatch.LINE_TABLE != LinePresets.TABLE_SIZE \
			or OnlineMatch.LINE_EMPTY != LinePresets.EMPTY_SLOT or OnlineMatch.SCRATCH_FIRST != ExLineEdit.SCRATCH_FIRST:
		fail("own picks: the line table's units are not the line editor's")
		return
	for place in ExLineEdit.SCRATCH_FIRST:
		for pos in ["C", "L", "R", "D", "G"]:
			if OnlineMatch.line_place_fits(pos, place) != ExLineEdit.slot_fits(pos, place):
				fail("own picks: %s in place %d is not judged as in the line editor" % [pos, place])
				return
	# every team's own lines are valid as the editor shows them, and stay so when edited
	var teams := 0
	for s: int in RosterSets.installed():
		for t in OnlineMatch.set_database(s, dbs).team_count():
			var info := OnlineMatch.team_info(s, t, dbs)
			if not OnlineMatch.lines_valid(FrontLineEditor.tidy_table(info.line_table), info):
				fail("own picks: the lines of team %d:%d count as invalid" % [s, t])
				return
			var hex := _edited_lines(info, teams)
			var p := OnlineMatch.pick_from({"set": s, "team": t, "lines": hex}, dbs)
			if p.get("lines") != hex:
				fail("own picks: edited lines of team %d:%d are refused (%s)" % [s, t, hex])
				return
			teams += 1
	# from the Exhibition screen: both columns with an edit, a lock and a cursor
	Session.line_override = {}
	Session.scratches = {}
	Session.set_exhibition_set(0, NHL_26_27)
	Session.set_exhibition_set(1, SM_LIIGA)
	Session.home_team = 4
	Session.away_team = 6
	var fm := FrontMenu.new(null)
	fm.reset_exhibition()
	if fm.online_own() != [{"set": 3, "team": 4}, {"set": 1, "team": 6}]:
		fail("own picks: an untouched screen gives %s" % str(fm.online_own()))
		return
	for side in 2:
		var ed := fm.lines_ed.le_ensure(side)
		ed.lt = _edited_lines(ed.info, 50 + side).hex_decode()
		fm.lines_ed._le_commit(side)
	fm.ex.home.merge({"cursor": 3, "lock": Sim.LOCK_PLAYER, "lock_player": 7}, true)
	fm.ex.away.merge({"cursor": 0, "lock": Sim.LOCK_LD}, true)
	var own := fm.online_own()
	if own[0].get("player") != 7 or own[0].get("cursor") != 3 or not own[0].has("lines") \
			or own[1].get("lock") != Sim.LOCK_LD or own[1].get("cursor") != 0 or not own[1].has("lines") or fm.lines_refused:
		fail("own picks: the edited screen gives %s" % str(own))
		return
	var choice := fm.online_choice()
	var sizes := [JSON.stringify({"host": "server", "relay_via": "server", "nhl95": choice}).length(),
		JSON.stringify({"nhl95": own[0]}).length()]
	if sizes[0] > 2048 or sizes[1] > 512:          # the lobby drops more than 4096 / 2048
		fail("own picks: the messages are %s bytes long" % str(sizes))
		return
	# another team in a column: neither its lock nor its lines are the old team's
	var pos: int = fm.ex.home.team_pos
	fm.ex.home.team_pos = (pos + 1) % fm._side_teams(0).size()
	var other: Dictionary = fm.online_own()[0]
	fm.ex.home.team_pos = pos
	if other.has("lines"):
		fail("own picks: another team has the lines of the last one: %s" % str(other))
		return
	# two players: each side has its own player's
	var values := func(cfg: Dictionary, k: int) -> Array:
		var side: String = OnlineMatch.SIDES[k]
		return [cfg["cursor_" + side], cfg["lock_" + side], cfg["lock_player_" + side], cfg.lines.has(k), cfg.scratches.has(k)]
	var plain := [Sim.CURSOR_NAME, Sim.LOCK_FREE, 0, false, false]
	var two: Dictionary = OnlineMatch.from_launch(_launch(choice, own)).config
	if values.call(two, 0) != [3, Sim.LOCK_PLAYER, 7, true, true] or values.call(two, 1) != [0, Sim.LOCK_LD, 0, true, true] \
			or two.lines[0].hex_encode() != own[0].lines or two.scratches[1] != OnlineMatch.scratches_of(two.lines[1]):
		fail("own picks: two players get %s, %s" % [values.call(two, 0), values.call(two, 1)])
		return
	# they reach the match of every machine
	for wire_slot in 3:
		var sim := _machine_sim(_launch(choice, own), wire_slot)
		if sim.teams[0].info == null or sim.opt_cursor != [3, 0] or sim.opt_pos_lock != [Sim.LOCK_PLAYER, Sim.LOCK_LD] \
				or sim.opt_lock_player[0] != 7:
			fail("own picks: machine %d plays with cursor %s, lock %s" % [wire_slot, sim.opt_cursor, sim.opt_pos_lock])
			return
		for k in 2:
			if sim.teams[k].info.line_table.hex_encode() != own[k].lines \
					or not two.scratches[k].all(func(r): return sim.teams[k].roster_status[r] == 2):
				fail("own picks: machine %d plays side %d without its lines" % [wire_slot, k])
				return
	# alone: the computer plays with the creator's away column, but not with another team
	var solo: Dictionary = OnlineMatch.from_launch(_launch(choice, [own[0], null])).config
	if values.call(solo, 1) != values.call(two, 1):
		fail("own picks: the computer gets %s" % str(values.call(solo, 1)))
		return
	var changed := choice.duplicate()
	changed["away"] = 5
	solo = OnlineMatch.from_launch(_launch(changed, [own[0], null])).config
	if values.call(solo, 1) != plain or solo.away != 5:
		fail("own picks: the computer's other team gets %s" % str(values.call(solo, 1)))
		return
	# a joiner of version "2", or without a pick, does not get the creator's away column
	for pick in [{"set": 1, "team": 6}, {}, null]:
		var l := _launch(choice, [own[0], {} if pick == null else pick])
		if pick == null:
			l.slots[1].erase("mod_offer")
		if values.call(OnlineMatch.from_launch(l).config, 1) != plain:
			fail("own picks: a joiner with %s gets the creator's settings" % str(pick))
			return
	if not _own_garbage(own[0], dbs):
		return
	print("own picks: %d teams' lines, both columns of the screen, two players, alone; messages of %s bytes" % [teams, str(sizes)])

func _own_garbage(good: Dictionary, dbs: Dictionary) -> bool:
	var info := OnlineMatch.team_info(good.set, good.team, dbs)
	var base := {"set": good.set, "team": good.team}
	var n := 0
	for key in ["cursor", "lock", "player", "lines"]:
		for v in [null, "x", "", "0", [], {}, [1], -1, 1.5, 99, 1e300, -1e300, true, "zz".repeat(48), "0".repeat(95), "é".repeat(96)]:
			var p := good.duplicate()
			p[key] = v
			var want := good.duplicate()
			want.erase(key)
			if key in ["lock", "player"]:            # no valid lock or player: Free
				want.erase("lock")
				want.erase("player")
			for pick in [p, JSON.parse_string(JSON.stringify(p))]:
				if OnlineMatch.pick_from(pick, dbs) != want:
					fail("own picks: %s = %s gives %s" % [key, str(v), str(OnlineMatch.pick_from(pick, dbs))])
					return false
			n += 1
	# line tables: one byte wrong
	var lt: PackedByteArray = good.lines.hex_decode()
	var refused := func(what: String, at: int, v: int) -> bool:
		var bad := lt.duplicate()
		bad[at] = v
		if bad == lt or not OnlineMatch.pick_from({"set": good.set, "team": good.team, "lines": bad.hex_encode()}, dbs).has("lines"):
			return true
		fail("own picks: a line table with %s is accepted" % what)
		return false
	var defender := -1
	for r in 25:
		if info.player(r) != null and info.player(r).position == "D":
			defender = r
	for c in [["a player twice in a line", 0, lt[1]], ["a player twice in a power play unit", 18, lt[22]],
			["a defenceman in a forward line", 4, defender], ["a skater in the net", 36, lt[0]],
			["a goalie in a line", 3, 25], ["a goalie as extra attacker", 38, 25], ["an empty place", 5, 100],
			["no such player", 6, 28], ["no such player", 6, 255], ["no goalie", 36, 100],
			["a dressed player scratched", 0x28, lt[0]], ["no such scratch", 0x2f, 60]]:
		if not refused.call(c[0], c[1], c[2]):
			return false
		n += 1
	# an empty roster place
	for r in 28:
		if info.player(r) == null and not refused.call("an empty roster place", 0x2f, r):
			return false
	var twice := lt.duplicate()
	twice[0x2f] = twice[0x28]
	if lt[0x28] < 28 and OnlineMatch.lines_valid(twice, info):
		fail("own picks: a player scratched twice is accepted")
		return false
	# whatever a damaged table is, what is accepted plays
	var rng := RandomNumberGenerator.new()
	rng.seed = 8
	var accepted := 0
	for i in 3000:
		var b := lt.duplicate()
		for j in rng.randi_range(1, 4):
			b[rng.randi() % 48] = rng.randi_range(0, 30)
		if not OnlineMatch.lines_valid(b, info):
			continue
		accepted += 1
		if accepted > 6:
			continue
		var sim := Sim.new()
		var ti := OnlineMatch.set_database(good.set, dbs).load_team(good.team)
		ti.line_table = b
		sim.set_teams(ti, OnlineMatch.set_database(good.set, dbs).load_team(1), {0: OnlineMatch.scratches_of(b)}, false, {})
		var pads := [DeterminismCheck.Pad.new(i), DeterminismCheck.Pad.new(i + 1)]
		var game := OnlineMatch.new(sim, func(_x): return 40)
		for j in 3600:
			game.step([pads[0].next()[0], pads[1].next()[0]])
		game.finish()
		if sim.clock_seconds >= sim.period_length:
			fail("own picks: a match with the lines %s stands still" % b.hex_encode())
			return false
	print("own picks: %d garbage values refused, %d of 3000 damaged line tables still valid" % [n, accepted])
	return true

## the dangerous rebounds: their direction without the math library, and a match of two players
## with them, both with edited lines, locks and cursors, over a network with rollback
func rebound_tests() -> void:
	var worst := 0.0
	for v in [[0, 0], [1, 0], [0, -1], [-352, 511], [300, -20], [-7, -9], [32767, -32768]]:
		for i in range(-450, 451, 5):
			var deg := i / 10.0
			var d := PuckLogic.rotated_direction(v[0], v[1], deg)
			var angle := atan2(v[1], v[0]) + deg * PI / 180.0
			worst = maxf(worst, maxf(absf(d[0] - cos(angle)), absf(d[1] - sin(angle))))
	if worst * 0x8000 >= 0.001:                   # in velocity units at the highest speed there is
		fail("rebounds: a direction is %s from the old formula's" % worst)
		return
	var before := OnlineMatch.save_statics()
	var lines := DeterminismCheck.rebounds(6000)
	if DeterminismCheck.rebounds(6000) != lines or OnlineMatch.save_statics() != before or DeterminismCheck.dangerous < 3:
		fail("rebounds: the selftest is not repeatable or finds too few (%s)" % str(lines))
	var dbs := {}
	var choice := DeterminismCheck.REBOUND_CHOICE.duplicate()
	choice.merge({"period_length": 300})
	var picks := [
		{"set": 0, "team": 1, "cursor": 2, "lock": Sim.LOCK_C, "lines": _edited_lines(OnlineMatch.team_info(0, 1, dbs), 5)},
		{"set": 3, "team": 2, "cursor": 0, "lock": Sim.LOCK_PLAYER, "player": 3, "lines": _edited_lines(OnlineMatch.team_info(3, 2, dbs), 6)}]
	var launch := _launch(choice, picks)
	var sims := []
	var new_sim := func() -> Sim:
		var s := _machine_sim(launch, sims.size())
		sims.append(s)
		return s
	var r := _loopback([40.0, 40.0], 15.0, 0.02, 12000, true, Rollback.Predict.REPEAT, -1, new_sim)
	# the authority's match again on its own rows, to count its rebounds
	var n := 0
	var again := OnlineMatch.new(_machine_sim(launch), func(_x): return 40)
	var was := 0
	for i in r.rows[0].size():
		again.step([r.rows[0][i], r.rows[1][i]])
		var now := 0
		for e in again.sim.entities:
			now = maxi(now, e.rebound_protect_timer)
		if now > was:
			n += 1
		was = now
	var same: bool = SimDigest.of(again.sim) == r.digest
	again.finish()
	OnlineMatch.restore_statics(before)
	print("rebounds: worst direction error %s; %s" % [worst, "; ".join(lines)])
	print("rebounds online: %d dangerous rebounds in %d steps, rollbacks %s, desyncs %d, ends %s, scratches %s" % [n,
		r.rows[0].size(), str(r.rollbacks), r.desyncs, str(r.end_same), str(OnlineMatch.from_launch(launch).config.scratches)])
	if r.desyncs > 0 or not r.same_rows or r.end_same != [true, true] or r.last_digest_same != [true, true] or not same:
		fail("rebounds online: the machines played different matches (%s, again %s)" % [str(r.desyncs), same])
	elif n < 1:
		fail("rebounds online: no dangerous rebound (no test)")
	elif OnlineMatch.from_launch(launch).config.scratches.values().any(func(x): return x.is_empty()):
		fail("rebounds online: a side without scratches (no test)")
	elif sims[0].opt_pos_lock != [Sim.LOCK_C, Sim.LOCK_PLAYER] or sims[0].teams[0].info == null:
		fail("rebounds online: the match did not have the players' settings")

## nothing of the pause menu, the replay or the skipping of an offline match opens online
func no_pause_tests() -> void:
	var before := OnlineMatch.save_statics()
	var m = load("res://view/Main.gd").new()
	m.config = OnlineMatch.config({})
	m.online = NetSession.new("ws://127.0.0.1:9/none", 7, 1, m.config)
	m._read_settings()
	m.online.begin(m.sim, func(_n): return 40)
	var digest := SimDigest.of(m.sim)
	for action in ["pause", "p1_alt_esc", "menu_alt_esc", "replay", "p1_x", "menu_x", "ui_cancel", "toggle_names"]:
		if not InputMap.has_action(action):
			continue
		Input.action_press(action)
		if not Input.is_action_just_pressed(action):
			fail("online pause: %s cannot be pressed here (no test)" % action)
		m._physics_process(1.0 / 60.0)
		Input.action_release(action)
		if m.mode != m.Mode.MATCH or m.front_busy or SimDigest.of(m.sim) != digest:
			fail("online pause: %s did something to an online match" % action)
	m.online.game.finish()
	m.online.close()
	m.free()
	OnlineMatch.restore_statics(before)
	print("online pause: Esc, replay and skip keys do nothing to an online match")

## Esc asks whether to leave, over a match that goes on; only the second answer leaves, and the buttons
## that answered are not the match's until they are up
func online_leave_tests() -> void:
	async_ok = true
	async_deadline = Time.get_ticks_msec() + 60000
	var before := OnlineMatch.save_statics()
	var links := [FakeLink.new(321, 1.0, 0.0, 0.0), FakeLink.new(322, 1.0, 0.0, 0.0)]
	links[0].other = links[1]
	links[1].other = links[0]
	var m = load("res://view/Main.gd").new()
	m.config = OnlineMatch.config({})
	m.online = DirectSession.new(links[0], 7, 0, m.config)
	m._read_settings()
	m.online.begin(m.sim, func(_n): return 40)
	var got := []
	for i in 2:
		await runner.physics_frame     # (the keys of no_pause_tests are not new ones any more)
	for action in ["", "p1_alt_esc", "ui_accept", "p1_alt_esc", "p1_alt_esc", "p1_alt_esc", "ui_right", "ui_accept"]:
		await runner.physics_frame
		if action != "":
			Input.action_press(action)     # (a press counts from the next physics frame on)
			await runner.physics_frame
		m._physics_process(1.0 / 60.0)
		if action != "":
			Input.action_release(action)
		got.append([m.notice.asking, m.online.close_reason == "left"])
	var want := [false, true, false, true, false, true, true, false].map(func(a): return [a, false])
	want[-1] = [false, true]
	var told: bool = links[0].way.queue.any(func(q): return Wire.type_of(q[1]) == Wire.BYE)
	if got != want or not told:
		fail("online leave: Esc, Keep playing, Esc twice, Esc and Leave gave %s, the other one told: %s" % [got, told])
	# the player's own controls answer too
	var n = m.notice
	n.ask("Bob is told, and can go on alone.")
	for i in 2:
		await runner.physics_frame     # (the last key is not a new one any more)
	var steps := [[0x18, false], [8, false], [2, false], [8, false], [0x18, true]]
	for t in steps:
		if n.step(t[0], false) != t[1]:
			fail("online leave: control %x of %s" % [t[0], steps])
	if n.asking or n.hands_free():
		fail("online leave: the button that answered plays in the match")
	links[0].other = null
	m.online.game.finish()
	m.free()
	OnlineMatch.restore_statics(before)
	async_ok = false
	print("online leave: Esc asks, only the second answer leaves, and the other player is told")
