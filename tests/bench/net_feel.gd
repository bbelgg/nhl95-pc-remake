extends SceneTree
## How an online match feels, in numbers, over simulated networks and screens (docs/ONLINE.md):
##   "$(tools/find-godot.sh)" --headless --path . --script tests/bench/net_feel.gd [-- word]
## word: only the cases with it in their name. The real Authority, NetClient, Rollback and Glide
## play a scripted match of two people with real teams; only the network, the screens' frames and
## the clock are simulated, so the numbers but "slowest" are the same on every run. Per player:
##   even     physics ticks that showed exactly one new step, in % (offline: 100)
##   frozen   ticks in standstills of three or more
##   hops     sudden changes (over 3 px in a step) in how a skater or the puck moves on the screen,
##            per minute, beyond those of the same match played offline
##   depth    steps the other one's controller had to be guessed, mean and most
##   lost     own rows the match was played without (of them with a button)
##   again    steps played a second time, per step
##   slowest  the slowest match work of a tick here, ms (a browser: about three times that)

const STEPS := 3600
const HOP := 3.0
## name, ms one way of each player, jitter ms, loss, in order like TCP, direct, screen Hz of each
const CASES := [
	["server near", [12.0, 15.0], 3.0, 0.0, true, false, [60, 60]],
	["server typical", [25.0, 40.0], 8.0, 0.003, true, false, [60, 144]],
	["server uneven", [8.0, 75.0], 8.0, 0.003, true, false, [75, 60]],
	["server far", [60.0, 65.0], 10.0, 0.005, true, false, [60, 60]],
	["server bad wifi", [30.0, 30.0], 25.0, 0.015, true, false, [60, 60]],
	["direct near", [0.0, 10.0], 4.0, 0.01, false, true, [60, 60]],
	["direct far", [0.0, 60.0], 20.0, 0.03, false, true, [60, 60]],
]

class Way:
	var rng := RandomNumberGenerator.new()
	var base := 0.0
	var jitter := 0.0
	var loss := 0.0
	var in_order := false
	var queue: Array = []
	var _last := 0.0
	func send(now: float, d: PackedByteArray) -> void:
		var at := now + base + rng.randf() * jitter
		if rng.randf() < loss:
			if not in_order:
				return
			at += 2.0 * base + 50.0        # sent again after three later packets were answered
		if in_order:
			at = maxf(at, _last)
			_last = at
		queue.append([at, d])
	func due(now: float) -> Array:
		var out := queue.filter(func(q): return q[0] <= now)
		queue = queue.filter(func(q): return q[0] > now)
		if not in_order:
			out.sort_custom(func(a, b): return a[0] < b[0])
		return out

class Player:
	var client: NetClient
	var game: OnlineMatch
	var rb: Rollback
	var glide := Glide.new()
	var pad: DeterminismCheck.Pad
	var up := Way.new()
	var down := Way.new()
	var rng := RandomNumberGenerator.new()
	var hz := 60.0
	var due := 0.0                 # the next drawn frame
	var last := 0.0
	var acc := 0.0
	var sent := {}
	var was: PackedVector3Array = []
	var moved: PackedVector3Array = []
	# numbers
	var ticks := 0
	var even := 0
	var frozen := 0
	var run := 0
	var hops := 0
	var depth_sum := 0
	var depth_max := 0
	var slowest := 0

	func show(ents: Array, count: bool) -> void:
		glide.at(1.0)
		var at := PackedVector3Array()
		for i in ents.size():
			at.append(glide.entity(i))
		if was.size() == at.size():
			var m := PackedVector3Array()
			for i in at.size():
				m.append(at[i] - was[i])
			if moved.size() == m.size() and count:
				for i in range(0, 13):          # the players and the puck
					var d := (m[i] - moved[i]).length()
					if d > HOP and m[i].length() < Glide.JUMP and moved[i].length() < Glide.JUMP:
						hops += 1
			moved = m
		was = at

func _initialize() -> void:
	var word := " ".join(OS.get_cmdline_user_args())
	var offline := -1
	for c in CASES:
		if word != "" and not word in c[0]:
			continue
		if offline < 0:
			offline = _offline_hops()
			print("offline: %d hops a minute" % offline)
		_run(c, offline)
	quit()

func _match() -> OnlineMatch:
	var sim := Sim.new()
	var db := RosterSets.exhibition_database(RosterSets.ORIGINAL)
	if db != null:
		sim.set_teams(db.load_team(0), db.load_team(1))
	sim.user1_team = 1
	sim.user2_team = 2
	sim.assign_users()
	return OnlineMatch.new(sim, func(_n): return 40)

func _offline_hops() -> int:
	var p := Player.new()
	p.game = _match()
	var pads := [DeterminismCheck.Pad.new(11), DeterminismCheck.Pad.new(22)]
	for t in STEPS:
		p.glide.begin_step()
		p.game.step([pads[0].next()[0], pads[1].next()[0]])
		_quiet(p.game)
		p.glide.take(Vector2.ZERO, p.game.sim.entities)
		p.show(p.game.sim.entities, t >= 180)
	return p.hops * 3600 / (STEPS - 180)

func _quiet(g: OnlineMatch) -> void:
	g.sim.sfx_queue.clear()
	g.sim.music_queue.clear()
	g.speech.heard.clear()

func _run(c: Array, offline: int) -> void:
	var direct: bool = c[5]
	var auth := Authority.new(7, 2, null)
	var players: Array[Player] = []
	for i in 2:
		var p := Player.new()
		p.client = NetClient.new(7, i + 1)
		p.game = _match()
		p.rb = Rollback.new(p.client, p.game)
		p.pad = DeterminismCheck.Pad.new([11, 22][i])
		p.hz = c[6][i]
		p.rng.seed = 40 + i
		p.due = p.rng.randf() * 16.0
		p.last = p.due
		for w in [p.up, p.down]:
			w.rng.seed = 100 + i * 2 + int(w == p.down)
			w.base = c[1][i]
			if not (direct and i == 0):
				w.jitter = c[2]
				w.loss = c[3]
				w.in_order = c[4]
		players.append(p)
	# the server reads the relay this often; a direct match's referee at each of the creator's ticks
	var consts: Dictionary = (load("res://net/Authority.gd") as Script).get_script_constant_map()
	var poll_ms: float = 1000.0 / float(consts.get("POLL_HZ", 60))
	var auth_due := 0.0
	var now := 0.0
	auth.start(0.0)
	while auth.through < STEPS:
		now += 0.5
		if not direct and now >= auth_due:
			auth_due += poll_ms
			_auth(auth, players, now)
		for i in 2:
			var p := players[i]
			if now < p.due:
				continue
			# a drawn frame: now and then one is late (a hiccup of the page)
			var period := 1000.0 / p.hz
			p.due += period
			if p.rng.randf() < 0.004:
				p.due += period * p.rng.randi_range(1, 3)
			p.acc += now - p.last
			p.last = now
			var pace = p.client.get("pace")
			var tick: float = 1000.0 / (60.0 + (0.0 if pace == null else float(pace)))
			while p.acc >= tick:
				p.acc -= tick
				if direct and i == 0:
					_auth(auth, players, now)
				_tick(p, now + p.rng.randf(), auth.through >= 180)
	var line := "%-16s" % c[0]
	for i in 2:
		var p := players[i]
		var lost := 0
		var lost_buttons := 0
		for t in p.sent:
			if t >= 180 and t < auth.rows[i].size() and auth.rows[i][t] != p.sent[t]:
				lost += 1
				lost_buttons += int((p.sent[t] & 0xf0) != 0)
		line += "\n  %3d ms %3d Hz: even %5.1f %%  frozen %3d  hops %4d  depth %4.1f (%d)  lost %3d (%d)  again %.2f  slowest %.1f ms  held back %d" % [
			roundi(c[1][i] * 2), c[6][i], 100.0 * p.even / p.ticks, p.frozen, p.hops * 3600 / p.ticks - offline,
			float(p.depth_sum) / p.ticks, p.depth_max, lost, lost_buttons, p.rb.restepped / float(STEPS), p.slowest / 1000.0, p.rb.waited]
	print(line + ("" if auth.desyncs.is_empty() else "\n  DESYNCS %s" % str(auth.desyncs)))

func _auth(auth: Authority, players: Array[Player], now: float) -> void:
	for p in players:
		for q in p.up.due(now):
			auth.receive(q[1], now)
	auth.advance(now)
	for d in auth.outbox:
		for p in players:
			p.down.send(now, d)
	auth.outbox.clear()

func _tick(p: Player, now: float, count: bool) -> void:
	p.glide.begin_step()
	for q in p.down.due(now):
		p.client.receive(q[1])
	p.client.advance(now, p.pad.next()[0])
	for t in p.client.own:
		if not p.sent.has(t):
			p.sent[t] = p.client.own[t]
	for d in p.client.outbox:
		p.up.send(now, d)
	p.client.outbox.clear()
	var before := p.rb.shown
	p.rb.advance(_quiet.bind(p.game))
	var n := p.rb.shown - before
	if n > 0 or p.rb.frame_us == 0:
		if p.glide.has_method("absorb"):
			p.glide.call("absorb", p.rb.get("correction"))
		p.glide.take(Vector2.ZERO, p.game.sim.entities)
	if p.glide.has_sample():
		p.show(p.game.sim.entities, count)
	if not count:
		return
	p.ticks += 1
	p.even += int(n == 1)
	p.run = p.run + 1 if n == 0 else 0
	if p.run >= 3:
		p.frozen += 3 if p.run == 3 else 1
	var guessed: int = p.game.steps - p.client.sealed[1 - p.client.seat].size()
	p.depth_sum += maxi(guessed, 0)
	p.depth_max = maxi(p.depth_max, guessed)
	p.slowest = maxi(p.slowest, p.rb.frame_us)
