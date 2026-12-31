extends "res://tests/TestSuite.gd"
## GoalieControlTests: split out of the former single-file tests/run_tests.gd.
## The runner (tests/run_tests.gd) calls the entry points in the original order.

func manual_goalie_tests() -> void:
	# play on with user 1 skating (not carrying): the B wrestling ground
	var sim := Sim.new()
	sim.opt_manual_goalie = [true, true]
	run_until_play(sim, 1200)
	var ok := false
	for i in 2400:
		if not sim.play_stopped and sim.puck_carrier != sim.user1_slot:
			ok = true
			break
		sim.step(8, 8, 0, 0)
	if not ok:
		fail("manual goalie setup (no free user moment)")
		return
	var gs := sim.teams[0].goalie_slot
	if gs < 0:
		fail("manual goalie setup (no home goalie on the ice)")
		return
	# short B: press 5 steps, release. The user must switch (or lunge if nearest), never goalie.
	var s0 := sim.user1_slot
	var u := sim.entities[s0]
	u.set_pos(-150, -250)
	sim.puck.set_pos(150, 250)
	for i in 5:
		sim.step(0x18, 8, 0, 0)
	if sim.user1_slot == gs:
		fail("short B took the goalie at once")
		return
	sim.step(8, 8, 0, 0)
	u = sim.entities[sim.user1_slot]
	if sim.user1_slot == gs:
		fail("short B release took the goalie")
	elif sim.user1_slot == s0 and ((u.flags & Entity.F_BUSY) == 0 or u.anim != 0x589):
		fail("short B neither switched nor lunged (slot %d)" % sim.user1_slot)
	else:
		print("short B: slot %d -> %d" % [s0, sim.user1_slot])
	# long B: hold until the goalie is taken (stoppages release and re-hold)
	s0 = sim.user1_slot
	ok = false
	for i in 1200:
		if sim.play_stopped or sim.puck_carrier == sim.user1_slot:
			sim.step(8, 8, 0, 0)
			continue
		sim.step(0x18, 8, 0, 0)
		gs = sim.teams[0].goalie_slot
		if sim.user1_slot == gs:
			ok = true
			break
	if not ok:
		fail("long B did not take the goalie (slot %d)" % sim.user1_slot)
		return
	var g: Entity = sim.entities[gs]
	if (g.flags & Entity.F_USER) == 0 or g.line_slot != 0:
		fail("taken entity is no user goalie (slot %d)" % gs)
		return
	print("long B: slot %d -> goalie %d" % [s0, gs])
	# release after the long hold: stays on the goalie (NHL94)
	sim.step(8, 8, 0, 0)
	if sim.user1_slot != gs:
		fail("release after long B left the goalie")
		return
	# short B on the goalie: press, then release returns to a skater
	for i in 3:
		sim.step(0x18, 8, 0, 0)
	if sim.user1_slot != gs:
		fail("B press on the goalie switched at once")
		return
	sim.step(8, 8, 0, 0)
	u = sim.entities[sim.user1_slot]
	if sim.user1_slot == gs or u.line_slot <= 0:
		fail("short B release did not return a skater (slot %d)" % sim.user1_slot)
	else:
		print("goalie release: back to slot %d" % sim.user1_slot)
	# take the goalie again for the save/dive checks
	for i in 1200:
		if sim.play_stopped or sim.puck_carrier == sim.user1_slot:
			sim.step(8, 8, 0, 0)
			continue
		sim.step(0x18, 8, 0, 0)
		gs = sim.teams[0].goalie_slot
		if sim.user1_slot == gs:
			break
	if sim.user1_slot != gs:
		fail("manual goalie re-take failed")
		return
	g = sim.entities[gs]
	for i in 30:   # let any motion settle so the save starts clean
		sim.step(8, 8, 0, 0)
		if sim.play_stopped:
			break
	if sim.play_stopped or (g.flags & Entity.F_BUSY) != 0:
		fail("manual save setup (stopped or busy)")
		return
	# C (0x20) with no puck: an AI-style save animation from goalie_save_anims
	sim.step(0x28, 8, 0, 0)
	var saves := Array(Tables.goalie_save_anims).slice(1)
	if not (g.anim in saves) or (g.flags & Entity.F_BUSY) == 0:
		fail("manual C did not save (anim %d)" % g.anim)
	else:
		print("manual C save: anim %d" % g.anim)
	for i in 60:   # let the save finish
		sim.step(8, 8, 0, 0)
	# A (0x40) with no puck: the dive (0x181)
	if sim.play_stopped or (g.flags & Entity.F_BUSY) != 0:
		fail("manual dive setup (stopped or busy)")
		return
	sim.step(0x48, 8, 0, 0)
	if g.anim != 0x181 or (g.flags & Entity.F_BUSY) == 0:
		fail("manual A did not dive (anim %d)" % g.anim)
	else:
		print("manual A dive: anim %d" % g.anim)
	# manual movement: direction input skates the goalie (goalie_move). Takeover now
	# yields assisted path mode, so select fully manual mode explicitly: these cases pin
	# the legacy free-movement physics (assisted behavior has its own tests below).
	sim.goalie_mode[0] = Sim.GOALIE_MANUAL
	# (direction-only steps ride through stoppages; no buttons, so control never changes)
	for i in 120:
		sim.step(8, 8, 0, 0)
	if sim.user1_slot != gs:
		fail("manual movement setup (lost goalie)")
		return
	for i in 40:
		sim.step(9, 8, 0, 0)   # brake to a stop
	g = sim.entities[gs]
	if (g.flags & Entity.F_BUSY) != 0:
		fail("manual movement setup (busy)")
		return
	var gx0 := g.xi
	var fastest := 0
	var n := 0
	for i in 2000:
		sim.step(2, 8, 0, 0)   # hold right (+x)
		if sim.play_stopped or sim.user1_slot != gs:
			continue
		n += 1
		fastest = maxi(fastest, g.vx)
		if n >= 60:
			break
	if sim.user1_slot != gs or n < 60:
		fail("manual movement setup (switched or stopped out)")
		return
	# he skates right, as far as the original lets a goalie without the puck go in front of his
	# net (clamp_goalie_to_crease: x 0x2b), and stands there
	if g.xi != 0x2b or gx0 >= 0x2b or fastest <= 0:
		fail("manual goalie did not move right (%d -> %d, fastest %d)" % [gx0, g.xi, fastest])
	else:
		print("manual move right: %d -> %d (fastest %d)" % [gx0, g.xi, fastest])
	# tap precision: a 6-step tap barely moves; the fresh-input burst makes an
	# 18-step (~0.3 s) hold responsive without turning it into a sustained run
	var tapped := false
	for attempt in 3:
		if not _goalie_ready(sim, gs):
			break
		# a whistle mid-loop re-takes correctly into assisted mode; these loops pin
		# legacy manual physics, so re-select it (same below)
		sim.goalie_mode[0] = Sim.GOALIE_MANUAL
		for i in 40:
			sim.step(9, 8, 0, 0)
		g = sim.entities[gs]
		if (g.flags & Entity.F_BUSY) != 0:
			continue
		var tx0 := g.xi
		n = 0
		for i in 2000:
			sim.step(2, 8, 0, 0)
			if sim.penalty_shot_phase != 0 or sim.penalty_shot or sim.user1_slot != gs:
				break
			if sim.play_stopped:
				continue
			n += 1
			if n >= 6:
				break
		if sim.penalty_shot_phase != 0 or sim.penalty_shot or sim.user1_slot != gs or n < 6:
			continue
		var tap := g.xi - tx0
		for i in 2000:
			sim.step(2, 8, 0, 0)
			if sim.penalty_shot_phase != 0 or sim.penalty_shot or sim.user1_slot != gs:
				break
			if sim.play_stopped:
				continue
			n += 1
			if n >= 18:
				break
		if sim.penalty_shot_phase != 0 or sim.penalty_shot or sim.user1_slot != gs or n < 18:
			continue
		var hold18 := g.xi - tx0
		if tap < 0 or tap > 4:
			fail("manual tap moved %d (want a nudge)" % tap)
			return
		if hold18 < 8 or hold18 > 20:
			fail("manual 0.3 s hold moved %d (want burst curve ~14)" % hold18)
			return
		tapped = true
		print("manual tap/0.3 s: %d / %d" % [tap, hold18])
		break
	if not _goalie_ready(sim, gs):
		fail("manual tap setup (no goalie)")
		return
	if not tapped:
		fail("manual tap setup (penalty aborted every attempt)")
		return
	# sustained hold accelerates: late speed above early speed
	# (a penalty shot restarts the attempt via _goalie_ready).
	# open ice to the right so nothing interrupts the run
	g.set_pos(-100, 0)
	sim.puck.set_pos(-150, 250)
	var early := -1
	var peak := -1
	var accelerated := false
	for attempt in 3:
		if not _goalie_ready(sim, gs):
			break
		sim.goalie_mode[0] = Sim.GOALIE_MANUAL
		for i in 40:
			sim.step(9, 8, 0, 0)
		g = sim.entities[gs]
		g.set_pos(-100, 0)
		sim.puck.set_pos(-150, 250)
		early = -1
		peak = -1
		n = 0
		var aborted := false
		for i in 2000:
			sim.step(2, 8, 0, 0)
			if sim.penalty_shot_phase != 0 or sim.penalty_shot or sim.user1_slot != gs:
				aborted = true
				break
			if sim.play_stopped:
				continue
			n += 1
			var sp := absi(g.vx) + absi(g.vy)
			if n == 5:
				early = sp
			if n >= 5:
				peak = maxi(peak, sp)
			if n >= 60:
				break
		if aborted:
			continue
		if n < 60:
			fail("manual acceleration setup (stopped out)")
			return
		accelerated = peak > early
		break
	if not _goalie_ready(sim, gs):
		fail("manual acceleration setup (no goalie)")
		return
	if not accelerated:
		fail("manual goalie did not accelerate (early %d, peak %d)" % [early, peak])
		return
	if peak > 9000:
		fail("manual goalie exceeded the speed cap (%d)" % peak)
		return
	print("manual acceleration: early %d peak %d" % [early, peak])
	# release glides down: speed decays without input (open ice, puck far away)
	var released := false
	var rpeak := 0
	var rest := 0
	for attempt in 3:
		if not _goalie_ready(sim, gs):
			break
		sim.goalie_mode[0] = Sim.GOALIE_MANUAL
		g = sim.entities[gs]
		g.set_pos(0, -200)
		sim.puck.set_pos(-150, 250)
		n = 0
		for i in 2000:   # ramp up first
			sim.step(6, 8, 0, 0)
			if sim.penalty_shot_phase != 0 or sim.penalty_shot or sim.user1_slot != gs:
				break
			if sim.play_stopped:
				continue
			n += 1
			if n >= 40:
				break
		if sim.penalty_shot_phase != 0 or sim.penalty_shot or sim.user1_slot != gs or n < 40:
			continue
		rpeak = absi(g.vx) + absi(g.vy)
		# release near the path (velocity kept): far off-path, manual idling now
		# glides home per the return feature instead of decaying in place
		g.set_pos(0, -208)
		n = 0
		for i in 2000:   # then let go
			sim.step(8, 8, 0, 0)
			if sim.penalty_shot_phase != 0 or sim.penalty_shot or sim.user1_slot != gs:
				break
			if sim.play_stopped:
				continue
			n += 1
			if n >= 30:
				break
		if sim.penalty_shot_phase != 0 or sim.penalty_shot or sim.user1_slot != gs or n < 30:
			continue
		rest = absi(g.vx) + absi(g.vy)
		released = rest < rpeak
		break
	if not _goalie_ready(sim, gs):
		fail("manual release setup (no goalie)")
		return
	if not released:
		fail("manual goalie did not slow down (%d -> %d)" % [rpeak, rest])
		return
	print("manual release: %d -> %d" % [rpeak, rest])
	# reversal: hold left until he is moving back left (open ice, puck far away)
	var reversed := false
	for attempt in 3:
		if not _goalie_ready(sim, gs):
			break
		sim.goalie_mode[0] = Sim.GOALIE_MANUAL
		g = sim.entities[gs]
		g.set_pos(0, -200)
		sim.puck.set_pos(-150, 250)
		var rx0 := g.xi
		n = 0
		for i in 2000:
			sim.step(6, 8, 0, 0)   # hold left (-x)
			if sim.penalty_shot_phase != 0 or sim.penalty_shot or sim.user1_slot != gs:
				break
			if sim.play_stopped:
				continue
			n += 1
			if n >= 80:
				break
		if sim.penalty_shot_phase != 0 or sim.penalty_shot or sim.user1_slot != gs or n < 80:
			continue
		reversed = g.vx < 0 and g.xi < rx0 - 10
		break
	if not _goalie_ready(sim, gs):
		fail("manual reversal setup (no goalie)")
		return
	if not reversed:
		fail("manual goalie did not reverse (vx %d, x %d)" % [g.vx, g.xi])
		return
	print("manual reversal: vx %d x %d" % [g.vx, g.xi])
	# bounds: skate into the boards for a while, must stay in the rink
	for i in 400:
		sim.step(3, 8, 0, 0)   # down-right, into the corner
		if sim.penalty_shot_phase != 0 or sim.penalty_shot:
			break
	if absi(g.xi) > 170 or absi(g.yi) > 274:
		fail("manual goalie left the rink (%d, %d)" % [g.xi, g.yi])
		return
	print("manual bounds: (%d, %d) ok" % [g.xi, g.yi])
	if not _goalie_ready(sim, gs):
		fail("manual puck setup (no goalie)")
		return
	# goalie with the puck: hand it over, then C and A must be safe no-ops
	# (no rush and no dump mechanic exist in NHL95)
	for i in 120:
		sim.step(8, 8, 0, 0)
	for i in 600:
		if not sim.play_stopped:
			break
		sim.step(8, 8, 0, 0)
	g.set_pos(0, -200)
	sim.puck.set_pos(0, -200)
	sim.puck_carrier = gs
	# a stoppage on the way here may have opened the prompt itself; close it so the
	# press below is what is tested
	sim.teams[0].line_change_ui = false
	sim.teams[0].flags &= ~Team.FL_LINE_CHANGE_UI
	g.flags2 &= ~Entity.F2_LINE_CHANGE
	if not _goalie_ready(sim, gs):
		fail("manual puck setup (no goalie)")
		return
	g = sim.entities[gs]
	sim.step(0x28, 8, 0, 0)   # C with puck
	if sim.teams[0].line_change_ui:
		fail("manual C with puck opened the line change prompt")
	if sim.user1_slot != gs:
		fail("manual C with puck lost the goalie")
	sim.step(0x48, 8, 0, 0)   # A with puck: press only arms the dump/line hold (no instant effect)
	if sim.user1_slot != gs:
		fail("manual A with puck lost the goalie")
	print("manual goalie with puck: C/A safe (carrier %d)" % sim.puck_carrier)

## Penalty-shot goalie ownership: a human defending with Manual goalie takes the
## goalie immediately; Automatic keeps the original "controls nobody" switch and
## the normal slot is restored when the shot ends.
func penalty_shot_goalie_tests() -> void:
	# away human defending a home penalty shot, Manual: user 1 owns the goalie
	var sim := _dump_sim(true)
	sim.user1_team = 2
	sim.user2_team = 0
	sim.user1_slot = 8
	sim.user2_slot = -1
	sim.penalty_shot_team = 0
	sim.penalty_shot_slot = 2
	sim.penalty_shot_phase = 1
	if sim.teams[1].goalie_slot < 0:
		fail("penalty-shot goalie test: no away goalie")
		return
	var gs: int = sim.teams[1].goalie_slot
	Rules.start_penalty_shot(sim)
	if sim.user1_slot != gs or (sim.entities[gs].flags & Entity.F_USER) == 0 \
			or sim.penalty_shot_goalie_user[0] != 2 or not sim.penalty_shot:
		fail("manual away goalie not owned on a penalty shot (%d/%d)" % [sim.user1_slot, gs])
		return
	# a fresh penalty-shot takeover is fully manual, not the assisted AI arc
	# (goalie_mode is the team's: user 1 defends with the away team here)
	if sim.goalie_mode[1] != Sim.GOALIE_MANUAL or sim.goalie_mode[0] != Sim.GOALIE_ASSISTED \
			or not sim.manual_goalie_on(1):
		fail("penalty-shot goalie is not in exclusive manual mode")
		return
	# the AI goalie handler must not steer the user-controlled goalie
	var pg: Entity = sim.entities[gs]
	pg.vx = 123
	pg.vy = 456
	AIGoalie.goalie(sim, pg)
	if pg.vx != 123 or pg.vy != 456 or (pg.flags & Entity.F_USER) == 0 \
			or sim.user1_slot != gs:
		fail("AI disturbed the manual penalty-shot goalie")
		return
	# C maps to the manual save while the shot is live
	sim.play_stopped = false
	pg.flags &= ~Entity.F_BUSY
	var save_before := pg.anim
	sim.step(0x20, 8, 0, 0)
	if pg.anim == save_before or (pg.flags & Entity.F_BUSY) == 0:
		fail("manual save input did not reach the penalty-shot goalie")
		return
	Rules.end_penalty_shot(sim)
	if sim.user1_slot != 8 or sim.penalty_shot_goalie_user[0] != -1:
		fail("manual away goalie not restored after the shot (%d)" % sim.user1_slot)
		return
	print("penalty shot: away manual goalie owned and restored ok")

	# home human defending an away penalty shot, Manual: user 2 owns the goalie
	sim = _dump_sim(true)
	sim.user1_team = 0
	sim.user2_team = 1
	sim.user1_slot = -1
	sim.user2_slot = 2
	sim.penalty_shot_team = 1
	sim.penalty_shot_slot = 8
	sim.penalty_shot_phase = 1
	gs = sim.teams[0].goalie_slot
	Rules.start_penalty_shot(sim)
	if sim.user2_slot != gs or sim.penalty_shot_goalie_user[1] != 1:
		fail("manual home goalie not owned on a penalty shot (%d/%d)" % [sim.user2_slot, gs])
		return
	if sim.goalie_mode[0] != Sim.GOALIE_MANUAL or sim.goalie_mode[1] != Sim.GOALIE_ASSISTED:
		fail("penalty shot: user 2's home goalie is not manual %s" % str(sim.goalie_mode))
		return
	Rules.end_penalty_shot(sim)
	if sim.user2_slot != 2 or sim.penalty_shot_goalie_user[1] != -1:
		fail("manual home goalie not restored after the shot (%d)" % sim.user2_slot)
		return
	print("penalty shot: home manual goalie owned and restored ok")

	# Automatic keeps the shipped behavior: the defending user controls nobody
	sim = _dump_sim(false)
	sim.user1_team = 2
	sim.user2_team = 0
	sim.user1_slot = 8
	sim.user2_slot = -1
	sim.penalty_shot_team = 0
	sim.penalty_shot_slot = 2
	sim.penalty_shot_phase = 1
	Rules.start_penalty_shot(sim)
	if sim.user1_slot != -1 or sim.penalty_shot_goalie_user[0] != -1:
		fail("automatic goalie assignment changed (%d)" % sim.user1_slot)
		return
	Rules.end_penalty_shot(sim)
	if sim.user1_slot != -1:
		fail("automatic goalie assignment was restored unexpectedly (%d)" % sim.user1_slot)
		return
	print("penalty shot: automatic goalie keeps the shipped switch ok")

	# human-vs-human: only the defending user takes the goalie, the shooter keeps
	# his own control
	sim = _dump_sim(true)
	sim.user1_team = 2
	sim.user2_team = 1
	sim.user1_slot = 8
	sim.user2_slot = 2
	sim.penalty_shot_team = 0
	sim.penalty_shot_slot = 3
	sim.penalty_shot_phase = 1
	gs = sim.teams[1].goalie_slot
	Rules.start_penalty_shot(sim)
	if sim.user1_slot != gs or sim.user2_slot != 2:
		fail("human-vs-human penalty shot ownership %d/%d" % [sim.user1_slot, sim.user2_slot])
		return
	Rules.end_penalty_shot(sim)
	if sim.user1_slot != 8 or sim.user2_slot != 2:
		fail("human-vs-human penalty shot restore %d/%d" % [sim.user1_slot, sim.user2_slot])
		return
	print("penalty shot: human-vs-human ownership ok")

## Manual goalie is per team side, not per controller: a solo user on the
## away team (a league fixture can put the human there) and a second user on
## the home team must both take their own goalie with a long B hold.
func manual_goalie_side_tests() -> void:
	var cases := [[2, 0, 1, 0, 0x18, 8], [0, 1, 0, 1, 8, 0x18]]
	for c in cases:
		var sim := Sim.new()
		sim.user1_team = int(c[0])
		sim.user2_team = int(c[1])
		sim.assign_users()
		run_until_play(sim, 1200)
		var team := int(c[2])
		var user := int(c[3])
		sim.opt_manual_goalie = [false, false]
		sim.opt_manual_goalie[team] = true
		var gs := sim.teams[team].goalie_slot
		var took := false
		for i in 4000:
			var slot: int = sim.user1_slot if user == 0 else sim.user2_slot
			if sim.play_stopped or sim.puck_carrier == slot or sim.penalty_shot:
				sim.step(8, 8, 0, 0)
				continue
			sim.step(int(c[4]), int(c[5]), 0, 0)
			gs = sim.teams[team].goalie_slot
			slot = sim.user1_slot if user == 0 else sim.user2_slot
			if gs >= 0 and slot == gs:
				took = true
				break
		if not took or gs < 0 or (sim.entities[gs].flags & Entity.F_USER) == 0:
			fail("manual goalie takeover failed (user %d team %d)" % [user + 1, team])
			return
	print("manual goalie: away user and home user2 take their goalies ok")

## Fresh-match reset and Auto/Off transitions: the long-B takeover must work in
## consecutive matches without a hub setting toggle. The penalty-shot ownership
## path is covered separately and keeps its exclusive manual mode.
func manual_goalie_repeated_match_tests() -> void:
	for round in 3:
		var sim := Sim.new()
		sim.opt_manual_goalie = [true, true]
		run_until_play(sim, 1200)
		var gs := sim.teams[0].goalie_slot
		var took := false
		for i in 4000:
			if sim.play_stopped or sim.puck_carrier == sim.user1_slot or sim.penalty_shot:
				sim.step(8, 8, 0, 0)
				continue
			sim.step(0x18, 8, 0, 0)
			gs = sim.teams[0].goalie_slot
			if sim.user1_slot == gs:
				took = true
				break
		if not took or gs < 0 or (sim.entities[gs].flags & Entity.F_USER) == 0:
			fail("manual goalie takeover failed in fresh match %d" % round)
			return
		sim.opt_manual_goalie[0] = false
		if sim.manual_goalie_on(0):
			fail("manual goalie still on after Off")
			return
		sim.opt_manual_goalie[0] = true
		if not sim.manual_goalie_on(0):
			fail("manual goalie did not return after On")
			return
		sim.reset_manual_goalie_state()
		if sim.goalie_mode[0] != Sim.GOALIE_ASSISTED or sim.b_hold[0] != 0 \
				or sim.skate_slot[0] != -1:
			fail("fresh-match manual state was not reset")
			return
	print("manual goalie: three fresh-match takeovers and Auto/Off transitions ok")

## Goalie auto-takeover vs the manual-goalie B machine (Genesis-logical B = 0x10).
## take_puck hands the user's carrier to its user; the B hold/release machine must stay
## out while anyone carries: B with the puck is a pass/clear, never a switch, so a hold
## straddling an automatic takeover (or any B tap with the puck) cannot yank control off
## the new carrier. Without the puck the switch/takeover machine is unchanged.
func goalie_takeover_tests() -> void:
	_takeover_b_straddle()
	_takeover_b_tap_pass()
	_takeover_goalie_clear_follows()

## B held across the goalie's automatic takeover, released quickly: control must stay
func _takeover_b_straddle() -> void:
	var sim := _dump_sim()
	var u := _dump_give(sim, 0, -150, 0)
	if u.line_slot <= 0:
		return
	sim.puck_carrier = -1
	sim.puck.set_pos(150, 250)
	_dump_calm(sim, u)
	var gs := sim.teams[0].goalie_slot
	var g := sim.entities[gs]
	for i in 3:
		sim.step(0x18, 8, 0, 0)   # hold B with the skater (no puck: arms, nothing yet)
	PuckLogic.take_puck(sim, g)   # goalie takes mid-hold: auto-takeover
	if sim.user1_slot != gs or (g.flags & Entity.F_USER) == 0:
		fail("takeover did not take the goalie")
		return
	for i in 2:
		sim.step(0x18, 8, 0, 0)   # keep holding through the transfer
	sim.step(8, 8, 0, 0)          # release: must be a no-op, never a switch
	if sim.user1_slot != gs:
		fail("B release stole the goalie (slot %d)" % sim.user1_slot)
		return
	if sim.puck_carrier != gs or sim.action_pass:
		fail("B release disturbed the goalie's puck")
		return
	if sim.b_hold[0] != 0 or sim.b_slot[0] != -1:
		fail("B hold not disarmed on the carrier")
		return
	print("takeover straddle: stayed on goalie %d" % gs)

## B tap with the puck passes cleanly under manual goalie: no lunge, no switch
func _takeover_b_tap_pass() -> void:
	var sim := _dump_sim()
	var u := _dump_give(sim, 0, -100, 0)
	if u.line_slot <= 0:
		return
	var mate := sim.entities[3 if u.slot != 3 else 2]
	mate.set_pos(0, -40)
	mate.vx = 0
	mate.vy = 0
	_dump_calm(sim, u)
	var s0 := sim.user1_slot
	sim.step(0x18, 8, 0, 0)   # B press arms the pass
	if not sim.action_pass:
		fail("B with puck did not arm a pass")
		return
	sim.step(8, 8, 0, 0)      # B release fires it
	if sim.user1_slot != s0:
		fail("B pass switched control (slot %d)" % sim.user1_slot)
		return
	if sim.puck_carrier == u.slot or sim.pass_target != mate.slot:
		fail("B pass did not launch to the mate")
		return
	if u.anim != 0x389 and u.anim != 0x3c1:
		fail("B pass missed the pass art (anim %d, lunge?)" % u.anim)
		return
	print("takeover tap: pass to %d, control kept" % mate.slot)

## goalie B tap still clears up-ice with the single designed handoff, nothing extra
func _takeover_goalie_clear_follows() -> void:
	var sim := _dump_sim()
	var g := _dump_goalie_give(sim, 0, -200, 0)
	if g.line_slot != 0:
		return
	var gs: int = g.slot
	sim.step(0x18, 8, 0, 0)   # B press with the goalie: arms the clear
	sim.step(8, 8, 0, 0)      # release: the clear launches, control follows once
	if sim.puck_carrier == gs:
		fail("goalie clear never launched")
		return
	if sim.user1_slot == gs:
		fail("goalie clear left control on the empty net")
		return
	if sim.entities[sim.user1_slot].line_slot <= 0:
		fail("goalie clear did not hand to a skater")
		return
	if g.anim != 0x1b9 or (g.flags & Entity.F_BUSY) == 0:
		fail("goalie clear missed the clear art (anim %d)" % g.anim)
		return
	print("takeover clear: handed to slot %d" % sim.user1_slot)

## Assisted manual goalie (Sim.GOALIE_ASSISTED default, GOALIE_MANUAL override).
## Assisted reuses the AI arc geometry (AIGoalie.goalie_arc_target) with no AI decisions:
## west-east is strictly the user's LEFT/RIGHT along a segment around the AI anchor
## (ASSISTED_HALF each side, motion stops at the ends), north-south follows held
## directions (UP/DOWN move literally, laterals/depth track the arc while held),
## and facing stays puck-driven via the shared turn. With no directional input the
## goalie holds position (no puck tracking, no crease return inside the home box;
## stranded outside it glides back). UP/DOWN or endpoint LEFT/RIGHT holds of
## ASSIST_HOLD steps (~0.5 s at 100 steps/s) release to fully manual movement;
## releasing all directions in manual mode glides back and re-arms assisted.
func goalie_assist_tests() -> void:
	_assist_lateral_front()
	_assist_behind_net()
	_assist_post_orient()
	_assist_up_release()
	_assist_down_release()
	_assist_endpoints()
	_assist_endpoint_exact()
	_assist_endpoint_beyond()
	_assist_timer_reset()
	_assist_release_settles()
	_assist_manual_free()
	_assist_return()
	_assist_return_cross()
	_assist_zone_cross()
	_assist_idle_stationary()
	_assist_idle_puck_swings()
	_assist_taps_no_cross()
	_assist_outside_glides_home()
	_assist_ai_unaffected()

## take the home goalie with long B (no puck): assisted mode armed by the takeover
func _assist_take_goalie(sim: Sim) -> Entity:
	if not _goalie_ready(sim, sim.teams[0].goalie_slot):
		fail("assist setup (no goalie)")
		return sim.entities[sim.user1_slot]
	var gs := sim.teams[0].goalie_slot
	var ok := false
	for i in 1200:
		if sim.play_stopped or sim.puck_carrier == sim.user1_slot:
			sim.step(8, 8, 0, 0)
			continue
		sim.step(0x18, 8, 0, 0)
		gs = sim.teams[0].goalie_slot
		if sim.user1_slot == gs:
			ok = true
			break
	if not ok:
		fail("assist setup (takeover failed)")
		return sim.entities[sim.user1_slot]
	var g := sim.entities[gs]
	for i in 30:
		sim.step(8, 8, 0, 0)
		if sim.play_stopped:
			break
	return g

## place the taken goalie and park everyone else far away (deterministic open ice)
func _assist_place(sim: Sim, g: Entity, gx: int, gy: int, face: int) -> void:
	for k in 12:
		if k == g.slot:
			continue
		sim.entities[k].set_pos(-150 if k % 2 == 0 else 150, 244)
		sim.entities[k].vx = 0
		sim.entities[k].vy = 0
	g.set_pos(gx, gy)
	g.vx = 0
	g.vy = 0
	g.facing = face

## one sim step with the puck pinned (static-puck geometry studies, no stoppages)
func _assist_step(sim: Sim, dir: int, px: int, py: int) -> void:
	sim.puck.set_pos(px, py)
	sim.puck.vx = 0
	sim.puck.vy = 0
	sim.puck.vz = 0
	sim.puck_carrier = -1
	sim.puck_stuck_timer = 0x78
	sim.step(dir, 8, 0, 0)

## 1: assisted lateral movement follows the front-of-goal path in both directions
func _assist_lateral_front() -> void:
	# start on the travel side in each case: R starts at the anchor and moves away,
	# L starts right of the right-side anchor and moves back across it (purely human
	# west-east either way; starting left of the segment would be an endpoint hold)
	for tc in [["R", 2, -140, -19, 1], ["L", 6, 140, 19, -1]]:
		var sim := _dump_sim()
		var g := _assist_take_goalie(sim)
		if g.line_slot != 0:
			return
		if sim.goalie_mode[0] != Sim.GOALIE_ASSISTED:
			fail("takeover did not arm assisted mode")
			return
		_assist_place(sim, g, int(tc[3]), -200, 0)
		var px: int = tc[2]
		var x0 := g.xi
		var y0 := g.yi
		var peak := 0
		for i in 40:
			var bx := g.xi
			_assist_step(sim, int(tc[1]), px, -170)
			peak = maxi(peak, absi(g.xi - bx))
		var dx: int = (g.xi - x0) * int(tc[4])
		if dx < 8:
			fail("assisted %s did not move laterally (%d)" % [tc[0], dx])
			return
		if peak > 10:
			fail("assisted %s teleported (%d/step)" % [tc[0], peak])
			return
		if absi(g.yi - y0) < 3:
			fail("assisted %s never tracked depth" % tc[0])
			return
		if sim.user1_slot != g.slot or sim.goalie_mode[0] != Sim.GOALIE_ASSISTED:
			fail("assisted %s lost control/mode" % tc[0])
			return
		if g.facing == 0:
			fail("assisted %s never turned to the puck" % tc[0])
			return
	print("assist lateral front: both directions on the path")

## 2: assisted movement uses the behind-the-net path on its side
func _assist_behind_net() -> void:
	for tc in [["R", 2, 1], ["L", 6, -1]]:
		var sim := _dump_sim()
		var g := _assist_take_goalie(sim)
		if g.line_slot != 0:
			return
		_assist_place(sim, g, -21, -224, 0)
		var x0 := g.xi
		var peak := 0
		for i in 40:
			var bx := g.xi
			_assist_step(sim, int(tc[1]), -140, -250)
			peak = maxi(peak, absi(g.xi - bx))
		var dx: int = (g.xi - x0) * int(tc[2])
		if dx < 5:
			fail("behind-net %s did not move (%d)" % [tc[0], dx])
			return
		if peak > 10:
			fail("behind-net %s teleported" % tc[0])
			return
		if g.yi > -210 or sim.goalie_mode[0] != Sim.GOALIE_ASSISTED:
			fail("behind-net %s left the path/mode (%d)" % [tc[0], g.yi])
			return
	print("assist behind net: lateral on its side")

## 3: post-side orientation (sideways facing) preserved where the logic supports it
func _assist_post_orient() -> void:
	var sim := _dump_sim()
	var g := _assist_take_goalie(sim)
	if g.line_slot != 0:
		return
	_assist_place(sim, g, 0, -215, 0)
	for i in 80:
		_assist_step(sim, 6, -50, -210)
	if g.xi > -20:
		fail("post approach did not reach the post side (%d)" % g.xi)
		return
	if g.facing != 6 and g.facing != 7:
		fail("post facing not sideways (%d)" % g.facing)
		return
	if g.anim != 1 and g.anim != 0x99:
		fail("post anim not shared (%d)" % g.anim)
		return
	print("assist post: facing %d anim %d at x %d" % [g.facing, g.anim, g.xi])

## 4+5: UP/DOWN holds release to manual exactly at the threshold
func _assist_up_release() -> void:
	var sim := _dump_sim()
	var g := _assist_take_goalie(sim)
	if g.line_slot != 0:
		return
	_assist_place(sim, g, 0, -215, 0)
	var y0 := g.yi
	for i in Sim.ASSIST_HOLD - 1:
		_assist_step(sim, 0, 0, -100)
	if sim.goalie_mode[0] != Sim.GOALIE_ASSISTED:
		fail("UP released early at %d" % (Sim.ASSIST_HOLD - 1))
		return
	_assist_step(sim, 0, 0, -100)
	if sim.goalie_mode[0] != Sim.GOALIE_MANUAL:
		fail("UP hold did not release at %d" % Sim.ASSIST_HOLD)
		return
	if sim.user1_slot != g.slot or g.yi <= y0:
		fail("UP release moved wrongly/stole control")
		return
	print("assist UP: manual at %d, outward %d->%d" % [Sim.ASSIST_HOLD, y0, g.yi])

func _assist_down_release() -> void:
	var sim := _dump_sim()
	var g := _assist_take_goalie(sim)
	if g.line_slot != 0:
		return
	# start high: straight down runs into the net mouth, which blocks legally
	_assist_place(sim, g, 0, -195, 0)
	var y0 := g.yi
	for i in Sim.ASSIST_HOLD - 1:
		_assist_step(sim, 4, 0, -250)
	if sim.goalie_mode[0] != Sim.GOALIE_ASSISTED:
		fail("DOWN released early")
		return
	_assist_step(sim, 4, 0, -250)
	if sim.goalie_mode[0] != Sim.GOALIE_MANUAL:
		fail("DOWN hold did not release at %d" % Sim.ASSIST_HOLD)
		return
	if sim.user1_slot != g.slot or g.yi >= y0:
		fail("DOWN release moved wrongly/stole control")
		return
	print("assist DOWN: manual at %d, inward %d->%d" % [Sim.ASSIST_HOLD, y0, g.yi])

## 6: endpoint holds release only at the relevant endpoint, never mid-travel
func _assist_endpoints() -> void:
	for tc in [[2, "R", 1], [6, "L", -1]]:
		var sim := _dump_sim()
		var g := _assist_take_goalie(sim)
		if g.line_slot != 0:
			return
		_assist_place(sim, g, -19, -219, 0)
		# pin the puck first: the bound must match the puck this loop drives
		var ppx := -140
		sim.puck.set_pos(ppx, -170)
		sim.puck.vx = 0
		sim.puck.vy = 0
		sim.puck.vz = 0
		sim.puck_carrier = -1
		var tgt := AIGoalie.goalie_arc_target(sim, g)
		var bound: int = (tgt.x + Sim.ASSISTED_HALF) if int(tc[0]) == 2 else (tgt.x - Sim.ASSISTED_HALF)
		var arrival := -1
		var flip := -1
		for i in 220:
			_assist_step(sim, int(tc[0]), -140, -170)
			var at_end := (g.xi >= bound - Sim.ASSIST_DEAD) if int(tc[0]) == 2 else (g.xi <= bound + Sim.ASSIST_DEAD)
			if at_end and arrival < 0:
				arrival = i
			if sim.goalie_mode[0] == Sim.GOALIE_MANUAL and flip < 0:
				flip = i
			if flip >= 0:
				break
		if arrival < 0:
			fail("endpoint %s never reached (x %d vs %d)" % [tc[1], g.xi, bound])
			return
		if flip < 0:
			fail("endpoint %s never released" % tc[1])
			return
		if flip - arrival < Sim.ASSIST_HOLD - 2:
			fail("endpoint %s released mid-travel (at %d, flip %d)" % [tc[1], arrival, flip])
			return
	print("assist endpoints: holds release only at the ends")

## endpoint exactness: 49 at-end steps still assisted, the 50th flips (both sides)
func _assist_endpoint_exact() -> void:
	for tc in [[2, "R"], [6, "L"]]:
		var sim := _dump_sim()
		var g := _assist_take_goalie(sim)
		if g.line_slot != 0:
			return
		_assist_place(sim, g, -19, -219, 0)
		var ppx := -140
		sim.puck.set_pos(ppx, -170)
		sim.puck.vx = 0
		sim.puck.vy = 0
		sim.puck.vz = 0
		sim.puck_carrier = -1
		var tgt := AIGoalie.goalie_arc_target(sim, g)
		var bound: int = (tgt.x + Sim.ASSISTED_HALF) if int(tc[0]) == 2 else (tgt.x - Sim.ASSISTED_HALF)
		var arrival := -1
		for i in 300:
			_assist_step(sim, int(tc[0]), -140, -170)
			var at_end := (g.xi >= bound - Sim.ASSIST_DEAD) if int(tc[0]) == 2 else (g.xi <= bound + Sim.ASSIST_DEAD)
			if at_end and arrival < 0:
				arrival = i
				break
		if arrival < 0:
			fail("exact %s never reached the end" % tc[1])
			return
		# the arrival step counted 1; 48 more make 49 (still assisted), then the 50th flips
		for i in Sim.ASSIST_HOLD - 2:
			_assist_step(sim, int(tc[0]), -140, -170)
		if sim.goalie_mode[0] != Sim.GOALIE_ASSISTED:
			fail("exact %s flipped before 50 at-end steps" % tc[1])
			return
		_assist_step(sim, int(tc[0]), -140, -170)
		if sim.goalie_mode[0] != Sim.GOALIE_MANUAL:
			fail("exact %s did not flip on the 50th at-end step" % tc[1])
			return
		if sim.user1_slot != g.slot:
			fail("exact %s lost control on flip" % tc[1])
			return
	print("assist endpoint exact: 49 hold, 50th flips, both sides")

## after an endpoint flip, the still-held direction moves beyond via manual movement
func _assist_endpoint_beyond() -> void:
	var sim := _dump_sim()
	var g := _assist_take_goalie(sim)
	if g.line_slot != 0:
		return
	_assist_place(sim, g, -19, -219, 0)
	sim.puck.set_pos(-140, -170)
	sim.puck.vx = 0
	sim.puck.vy = 0
	sim.puck.vz = 0
	sim.puck_carrier = -1
	var tgt := AIGoalie.goalie_arc_target(sim, g)
	var hi: int = tgt.x + Sim.ASSISTED_HALF
	for i in 300:
		_assist_step(sim, 2, -140, -170)
		if sim.goalie_mode[0] == Sim.GOALIE_MANUAL:
			break
	if sim.goalie_mode[0] != Sim.GOALIE_MANUAL:
		fail("beyond setup never flipped")
		return
	var peak := 0
	for i in 40:
		var bx := g.xi
		_assist_step(sim, 2, -140, -170)
		peak = maxi(peak, absi(g.xi - bx))
		if sim.goalie_mode[0] != Sim.GOALIE_MANUAL or sim.user1_slot != g.slot:
			fail("beyond lost mode/control at step %d" % i)
			return
	if peak > 10:
		fail("beyond teleported (%d/step)" % peak)
		return
	if g.xi <= hi + 5:
		fail("beyond did not pass the end (%d vs %d)" % [g.xi, hi])
		return
	print("assist beyond: manual carries past x %d" % hi)

## 7: releasing or changing direction resets the override timers
func _assist_timer_reset() -> void:
	var sim := _dump_sim()
	var g := _assist_take_goalie(sim)
	if g.line_slot != 0:
		return
	_assist_place(sim, g, 0, -215, 0)
	for i in 20:
		_assist_step(sim, 0, 0, -100)
	_assist_step(sim, 8, 0, -100)   # release: timer must restart from zero
	for i in 40:
		_assist_step(sim, 0, 0, -100)
	if sim.goalie_mode[0] != Sim.GOALIE_ASSISTED:
		fail("release did not reset the UP timer")
		return
	for i in 10:
		_assist_step(sim, 0, 0, -100)
	if sim.goalie_mode[0] != Sim.GOALIE_MANUAL:
		fail("long UP never released after reset")
		return
	# changing direction resets the other timer instead of carrying over
	sim = _dump_sim()
	g = _assist_take_goalie(sim)
	if g.line_slot != 0:
		return
	_assist_place(sim, g, 0, -215, 0)
	for i in 20:
		_assist_step(sim, 0, 0, -100)
	for i in Sim.ASSIST_HOLD - 1:
		_assist_step(sim, 4, 0, -100)
	if sim.goalie_mode[0] != Sim.GOALIE_ASSISTED or sim.gm_up[0] != 0:
		fail("direction change did not reset UP")
		return
	print("assist timers: release/change reset correctly")

## short lateral holds must settle on the path when released: no post-release runoff
## from residual velocity, mode stays assisted, depth stays consistent (LEFT+RIGHT)
func _assist_release_settles() -> void:
	# dir, puck x, sign of travel
	for tc in [[2, -140, 1], [6, 140, -1]]:
		var sim := _dump_sim()
		var g := _assist_take_goalie(sim)
		if g.line_slot != 0:
			return
		var px: int = tc[1]
		sim.puck.set_pos(px, -170)
		sim.puck.vx = 0
		sim.puck.vy = 0
		sim.puck.vz = 0
		sim.puck_carrier = -1
		var tgt := AIGoalie.goalie_arc_target(sim, g)
		g.set_pos(tgt.x, tgt.y)
		g.vx = 0
		g.vy = 0
		g.facing = 0
		for i in 20:
			_assist_step(sim, int(tc[0]), px, -170)
		if sim.goalie_mode[0] != Sim.GOALIE_ASSISTED:
			fail("short hold left assisted mode")
			return
		var rel_x := g.xi
		for i in 40:
			var bx := g.xi
			_assist_step(sim, 8, px, -170)
			if absi(g.xi - bx) > 10:
				fail("release snapped (%d/step)" % absi(g.xi - bx))
				return
		if absi(g.xi - rel_x) > 6:
			fail("short %s drifted after release (%d -> %d)" % [("R" if int(tc[0]) == 2 else "L"), rel_x, g.xi])
			return
		tgt = AIGoalie.goalie_arc_target(sim, g)
		if g.xi < tgt.x - Sim.ASSISTED_HALF - 6 or g.xi > tgt.x + Sim.ASSISTED_HALF + 6:
			fail("short %s left the segment (%d vs [%d, %d])" % [("R" if int(tc[0]) == 2 else "L"), g.xi, tgt.x - Sim.ASSISTED_HALF, tgt.x + Sim.ASSISTED_HALF])
			return
		if absi(g.yi - tgt.y) > 10:
			fail("short %s left path depth (%d vs %d)" % [("R" if int(tc[0]) == 2 else "L"), g.yi, tgt.y])
			return
		if sim.goalie_mode[0] != Sim.GOALIE_ASSISTED or sim.user1_slot != g.slot:
			fail("short %s lost mode/control" % ("R" if int(tc[0]) == 2 else "L"))
			return
	print("assist release: short holds settle on the path")

## 8: fully manual mode keeps legacy free-directional movement past the segment
func _assist_manual_free() -> void:
	var sim := _dump_sim()
	var g := _assist_take_goalie(sim)
	if g.line_slot != 0:
		return
	_assist_place(sim, g, -19, -219, 0)
	sim.goalie_mode[0] = Sim.GOALIE_MANUAL
	var x0 := g.xi
	for i in 60:
		_assist_step(sim, 2, -140, -170)
	# assisted would park at the segment end (around +1 here); manual sails past it
	if g.xi <= 12:
		fail("manual RIGHT constrained (x %d)" % g.xi)
		return
	var xr := g.xi
	var y0 := g.yi
	for i in 20:
		_assist_step(sim, 0, -140, -170)
	if g.yi <= y0:
		fail("manual UP did not move outward")
		return
	for i in 60:
		_assist_step(sim, 6, -140, -170)
	if g.xi >= xr - 10:
		fail("manual LEFT did not come back (%d vs %d)" % [g.xi, xr])
		return
	if sim.goalie_mode[0] != Sim.GOALIE_MANUAL or sim.user1_slot != g.slot:
		fail("manual mode/control lost")
		return
	print("assist manual: free movement to x %d" % g.xi)

## 9: releasing all directions glides smoothly back and re-arms assisted
func _assist_return() -> void:
	var sim := _dump_sim()
	var g := _assist_take_goalie(sim)
	if g.line_slot != 0:
		return
	_assist_place(sim, g, 60, -150, 0)
	sim.goalie_mode[0] = Sim.GOALIE_MANUAL
	var peak := 0
	var d0 := _assist_seg_dist(sim, g)
	for i in 500:
		var bx := g.xi
		var by := g.yi
		_assist_step(sim, 8, -140, -170)
		# re-pin the skaters: over hundreds of steps the AI would otherwise skate
		# down and take the pinned puck, moving control off the goalie mid-return
		for k in 12:
			if k == g.slot:
				continue
			sim.entities[k].set_pos(-150 if k % 2 == 0 else 150, 244)
			sim.entities[k].vx = 0
			sim.entities[k].vy = 0
		peak = maxi(peak, maxi(absi(g.xi - bx), absi(g.yi - by)))
		if sim.user1_slot != g.slot:
			fail("return lost control at step %d" % i)
			return
		if sim.goalie_mode[0] == Sim.GOALIE_ASSISTED:
			break
	if sim.goalie_mode[0] != Sim.GOALIE_ASSISTED:
		fail("return never re-armed assisted")
		return
	if peak > 10:
		fail("return teleported (%d/step)" % peak)
		return
	if _assist_seg_dist(sim, g) > d0 - 10:
		fail("return did not approach the path")
		return
	if sim.user1_slot != g.slot:
		fail("return lost control")
		return
	# resumed assisted lateral movement works again after the return (the return
	# lands at the segment's right end, so head back LEFT across the path)
	var rx := g.xi
	for i in 20:
		_assist_step(sim, 6, -140, -170)
	if g.xi >= rx - 5 or sim.goalie_mode[0] != Sim.GOALIE_ASSISTED or sim.user1_slot != g.slot:
		fail("assisted did not resume after return")
		return
	# and it does not cycle back to manual on its own: 60 neutral steps stay assisted
	for i in 60:
		_assist_step(sim, 8, -140, -170)
		if sim.goalie_mode[0] != Sim.GOALIE_ASSISTED:
			fail("return cycled back to manual at step %d" % i)
			return
	print("assist return: glided back, no snap, resumed, no cycle")

## return with the puck crossing zones mid-glide: no snap, still arrives and flips
func _assist_return_cross() -> void:
	var sim := _dump_sim()
	var g := _assist_take_goalie(sim)
	if g.line_slot != 0:
		return
	_assist_place(sim, g, 60, -150, 0)
	sim.goalie_mode[0] = Sim.GOALIE_MANUAL
	var peak := 0
	for i in 600:
		var bx := g.xi
		var by := g.yi
		var py := -170 - mini(i * 5, 90)   # slides across the home goal line, then rests
		sim.puck.set_pos(-140, py)
		sim.puck.vx = 0
		sim.puck.vy = 0
		sim.puck.vz = 0
		sim.puck_carrier = -1
		sim.puck_stuck_timer = 0x78
		sim.step(8, 8, 0, 0)
		for k in 12:
			if k == g.slot:
				continue
			sim.entities[k].set_pos(-150 if k % 2 == 0 else 150, 244)
			sim.entities[k].vx = 0
			sim.entities[k].vy = 0
		peak = maxi(peak, maxi(absi(g.xi - bx), absi(g.yi - by)))
		if sim.user1_slot != g.slot:
			fail("cross-return lost control at step %d" % i)
			return
		if sim.goalie_mode[0] == Sim.GOALIE_ASSISTED:
			break
	if sim.goalie_mode[0] != Sim.GOALIE_ASSISTED:
		fail("cross-return never re-armed assisted")
		return
	if peak > 10:
		fail("cross-return teleported (%d/step)" % peak)
		return
	print("assist cross-return: smooth across the zone change")

## distance from the goalie to the current assisted segment
func _assist_seg_dist(sim: Sim, g: Entity) -> int:
	var tgt := AIGoalie.goalie_arc_target(sim, g)
	var tx := clampi(g.xi, tgt.x - Sim.ASSISTED_HALF, tgt.x + Sim.ASSISTED_HALF)
	var dx := tx - g.xi
	var dy := tgt.y - g.yi
	return int(sqrt(float(dx * dx + dy * dy)))

## park every skater except the goalie again (long open-ice idle runs)
func _assist_repin(sim: Sim, g: Entity) -> void:
	for k in 12:
		if k == g.slot:
			continue
		sim.entities[k].set_pos(-150 if k % 2 == 0 else 150, 244)
		sim.entities[k].vx = 0
		sim.entities[k].vy = 0

## no input with a static puck: the assisted goalie holds position exactly
func _assist_idle_stationary() -> void:
	var sim := _dump_sim()
	var g := _assist_take_goalie(sim)
	if g.line_slot != 0:
		return
	_assist_place(sim, g, 0, -215, 0)
	var x0 := g.xi
	var y0 := g.yi
	for i in 120:
		_assist_step(sim, 8, -60, -160)
		_assist_repin(sim, g)
		if sim.user1_slot != g.slot or sim.goalie_mode[0] != Sim.GOALIE_ASSISTED:
			fail("idle lost control/mode at step %d" % i)
			return
	if absi(g.xi - x0) > 1 or absi(g.yi - y0) > 1:
		fail("idle goalie drifted (%d,%d) -> (%d,%d)" % [x0, y0, g.xi, g.yi])
		return
	print("assist idle: stationary with no input")

## idle through puck swings behind, in front of and far from the net: no tracking
func _assist_idle_puck_swings() -> void:
	var sim := _dump_sim()
	var g := _assist_take_goalie(sim)
	if g.line_slot != 0:
		return
	_assist_place(sim, g, 0, -215, 0)
	for i in 20:
		_assist_step(sim, 8, -60, -160)
		_assist_repin(sim, g)
	var x0 := g.xi
	var y0 := g.yi
	for s in [[60, -250], [-60, -150], [-140, 170], [100, -160]]:
		for i in 60:
			_assist_step(sim, 8, int(s[0]), int(s[1]))
			_assist_repin(sim, g)
		if absi(g.xi - x0) > 2 or absi(g.yi - y0) > 2:
			fail("idle goalie tracked the puck to (%d,%d): (%d,%d) -> (%d,%d)" % [s[0], s[1], x0, y0, g.xi, g.yi])
			return
		if sim.goalie_mode[0] != Sim.GOALIE_ASSISTED or sim.user1_slot != g.slot:
			fail("idle goalie lost mode/control at (%d,%d)" % [s[0], s[1]])
			return
	print("assist idle: ignored puck swings behind/front/far")

## brief taps move along the path but never cross the segment ends or flip modes
func _assist_taps_no_cross() -> void:
	for tc in [[2, 1], [6, -1]]:
		var sim := _dump_sim()
		var g := _assist_take_goalie(sim)
		if g.line_slot != 0:
			return
		_assist_place(sim, g, 0, -215, 0)
		var tgt := AIGoalie.goalie_arc_target(sim, g)
		var lo: int = tgt.x - Sim.ASSISTED_HALF
		var hi: int = tgt.x + Sim.ASSISTED_HALF
		var x0 := g.xi
		for r in 12:
			for i in 3:
				_assist_step(sim, int(tc[0]), -60, -160)
			for i in 10:
				_assist_step(sim, 8, -60, -160)
			if sim.goalie_mode[0] != Sim.GOALIE_ASSISTED:
				fail("tap round %d flipped to manual" % r)
				return
			if g.xi < lo - 8 or g.xi > hi + 8:
				fail("tap round %d left the segment (%d vs [%d,%d])" % [r, g.xi, lo, hi])
				return
		if (g.xi - x0) * int(tc[1]) <= 0:
			fail("taps never moved along the path (%d -> %d)" % [x0, g.xi])
			return
		if sim.user1_slot != g.slot:
			fail("taps lost control")
			return
	print("assist taps: path motion, no crossing, no flip")

## stranded outside the home box with no input, the assisted goalie glides back
func _assist_outside_glides_home() -> void:
	var sim := _dump_sim()
	var g := _assist_take_goalie(sim)
	if g.line_slot != 0:
		return
	_assist_place(sim, g, 100, -150, 0)
	var d0 := _assist_seg_dist(sim, g)
	var peak := 0
	for i in 300:
		var bx := g.xi
		var by := g.yi
		_assist_step(sim, 8, -60, -160)
		_assist_repin(sim, g)
		peak = maxi(peak, maxi(absi(g.xi - bx), absi(g.yi - by)))
		if sim.user1_slot != g.slot or sim.goalie_mode[0] != Sim.GOALIE_ASSISTED:
			fail("outside glide lost control/mode at step %d" % i)
			return
	if peak > 10:
		fail("outside glide teleported (%d/step)" % peak)
		return
	if _assist_seg_dist(sim, g) > d0 - 10:
		fail("outside glide never came home (%d vs %d)" % [_assist_seg_dist(sim, g), d0])
		return
	print("assist outside: stranded goalie glided home")

## 10: puck crossing the goal line mid-hold: no snaps, no control/mode loss
func _assist_zone_cross() -> void:
	var sim := _dump_sim()
	var g := _assist_take_goalie(sim)
	if g.line_slot != 0:
		return
	_assist_place(sim, g, -19, -219, 0)
	var peak := 0
	for i in 32:
		var bx := g.xi
		var by := g.yi
		var py := -170 - i * 5   # slides across the home goal line (-232)
		sim.puck.set_pos(-140, py)
		sim.puck.vx = 0
		sim.puck.vy = 0
		sim.puck.vz = 0
		sim.puck_carrier = -1
		sim.puck_stuck_timer = 0x78
		sim.step(2, 8, 0, 0)     # keep holding RIGHT throughout
		peak = maxi(peak, maxi(absi(g.xi - bx), absi(g.yi - by)))
		if sim.user1_slot != g.slot:
			fail("zone cross lost control at step %d" % i)
			return
		if sim.goalie_mode[0] != Sim.GOALIE_ASSISTED:
			fail("zone cross flipped mode at step %d" % i)
			return
	if peak > 10:
		fail("zone cross teleported (%d/step)" % peak)
		return
	if sim.play_stopped:
		fail("zone cross caused a stoppage")
		return
	print("assist zone cross: smooth, still assisted")

## 11: AI-controlled goalies behave exactly as before (no-user smoke + goldens)
func _assist_ai_unaffected() -> void:
	var sim := Sim.new()
	sim.opt_manual_goalie = [false, false]
	sim.user1_team = 0
	sim.user2_team = 0
	for i in 1200:
		sim.step(8, 8, 0, 0)
		if not sim.play_stopped:
			break
	var gs := sim.teams[0].goalie_slot
	var g: Entity = sim.entities[gs]
	g.set_pos(0, -215)
	g.vx = 0
	g.vy = 0
	for i in 100:
		sim.puck.set_pos(-140, -170)
		sim.puck.vx = 0
		sim.puck.vy = 0
		sim.puck.vz = 0
		sim.puck_carrier = -1
		sim.puck_stuck_timer = 0x78
		for k in 12:
			if k == gs:
				continue
			sim.entities[k].set_pos(-150 if k % 2 == 0 else 150, 244)
			sim.entities[k].vx = 0
			sim.entities[k].vy = 0
		sim.step(8, 8, 0, 0)
	if g.xi >= -5 or g.facing == 0:
		fail("AI goalie did not track the puck side (%d, f%d)" % [g.xi, g.facing])
		return
	print("assist AI: unaffected lateral track to %d" % g.xi)

func goalie_movement_tuning_tests() -> void:
	_tune_burst_from_rest()
	_tune_burst_near_rest()
	_tune_burst_once()
	_tune_burst_repress()
	_tune_burst_reverse()
	_tune_burst_diagonal()
	_tune_behind_posts()
	_tune_behind_boards()
	_tune_behind_end_boards()
	_tune_behind_return()
	_tune_away_mirror()

func _tune_sim(team: int) -> Sim:
	var sim := Sim.new()
	if team == 1:
		sim.user1_team = 2
		sim.user2_team = 0
		sim.assign_users()
	sim.opt_manual_goalie = [false, false]
	sim.opt_manual_goalie[team] = true
	run_until_play(sim, 1200)
	return sim

func _tune_take(sim: Sim, team: int) -> Entity:
	var gs := sim.teams[team].goalie_slot
	if not _goalie_ready(sim, gs):
		fail("goalie tuning setup (no takeover, team %d)" % team)
		return sim.entities[maxi(0, sim.user1_slot)]
	var g := sim.entities[gs]
	for i in 30:
		sim.step(8, 8, 0, 0)
		if sim.play_stopped:
			break
	return g

func _tune_burst_from_rest() -> void:
	var sim := _tune_sim(0)
	var g := _tune_take(sim, 0)
	if g.line_slot != 0:
		return
	sim.goalie_mode[0] = Sim.GOALIE_MANUAL
	for tc in [[6, 6], [2, 2], [0, 0], [4, 4]]:
		var dir := int(tc[0])
		_assist_place(sim, g, 0, 0, int(tc[1]))
		var sx := g.xi
		var sy := g.yi
		for i in Sim.GOALIE_BURST_STEPS:
			_assist_step(sim, dir, 150, -250)
		var dx := g.xi - sx
		var dy := g.yi - sy
		var moved := dx if dir == 2 or dir == 6 else dy
		var sign := -1 if dir == 6 or dir == 4 else 1
		if moved * sign < 3 or moved * sign > 7:
			fail("goalie burst dir %d moved %d,%d (want ~4)" % [dir, dx, dy])
			return
		var cross := dy if dir == 2 or dir == 6 else dx
		if absi(cross) > 2:
			fail("goalie burst dir %d drifted %d,%d" % [dir, dx, dy])
			return
		if sim.goalie_burst[0] != 0:
			fail("goalie burst dir %d still armed" % dir)
			return
	print("goalie tuning: fresh burst ~4 units in all cardinal directions")

func _tune_burst_near_rest() -> void:
	var sim := _tune_sim(0)
	var g := _tune_take(sim, 0)
	if g.line_slot != 0:
		return
	sim.goalie_mode[0] = Sim.GOALIE_MANUAL
	_assist_place(sim, g, 0, 0, 6)
	g.vx = -600
	var sx := g.xi
	for i in Sim.GOALIE_BURST_STEPS:
		_assist_step(sim, 6, 150, -250)
	var dx := g.xi - sx
	if dx > -3 or dx < -7:
		fail("near-rest goalie burst moved %d (want ~4)" % dx)
		return
	_assist_step(sim, 9, 150, -250)
	_assist_place(sim, g, 0, 0, 6)
	g.vx = -3000
	_assist_step(sim, 6, 150, -250)
	if sim.goalie_burst[0] != 0:
		fail("fast goalie movement armed a new burst")
		return
	print("goalie tuning: burst arms near rest, not at speed")

func _tune_burst_once() -> void:
	var sim := _tune_sim(0)
	var g := _tune_take(sim, 0)
	if g.line_slot != 0:
		return
	sim.goalie_mode[0] = Sim.GOALIE_MANUAL
	_assist_place(sim, g, 0, 0, 0)
	var max_delta := 0
	for i in 60:
		var pvx := g.vx
		var pvy := g.vy
		_assist_step(sim, 0, 150, -250)
		if i >= Sim.GOALIE_BURST_STEPS:
			max_delta = maxi(max_delta, absi(g.vx - pvx) + absi(g.vy - pvy))
	if sim.goalie_burst[0] != 0:
		fail("held goalie direction kept the burst armed")
		return
	if absi(g.yi) < 10:
		fail("held goalie direction stopped after the burst (%d)" % g.yi)
		return
	if max_delta > 600:
		fail("held goalie direction got a repeated boost (%d)" % max_delta)
		return
	print("goalie tuning: one burst, then normal sustained acceleration")

func _tune_burst_repress() -> void:
	var sim := _tune_sim(0)
	var g := _tune_take(sim, 0)
	if g.line_slot != 0:
		return
	sim.goalie_mode[0] = Sim.GOALIE_MANUAL
	_assist_place(sim, g, 0, 0, 6)
	for i in 3:
		_assist_step(sim, 6, 150, -250)
	for i in 60:
		_assist_step(sim, 9, 150, -250)
		if absi(g.vx) + absi(g.vy) <= Sim.GOALIE_BURST_SPEED:
			break
	_assist_place(sim, g, 0, 0, 6)
	var sx := g.xi
	for i in Sim.GOALIE_BURST_STEPS:
		_assist_step(sim, 6, 150, -250)
	if sim.goalie_burst[0] != 0:
		fail("re-pressed goalie direction kept the burst armed")
		return
	if g.xi - sx > -3:
		fail("re-pressed goalie burst moved %d (want ~4 left)" % (g.xi - sx))
		return
	print("goalie tuning: release and re-press gets a fresh burst")

func _tune_burst_reverse() -> void:
	var sim := _tune_sim(0)
	var g := _tune_take(sim, 0)
	if g.line_slot != 0:
		return
	sim.goalie_mode[0] = Sim.GOALIE_MANUAL
	_assist_place(sim, g, 0, 0, 6)
	for i in 4:
		_assist_step(sim, 6, 150, -250)
	for i in 60:
		_assist_step(sim, 2, 150, -250)
	if g.vx <= 0 or g.xi < -8 or g.xi > 30:
		fail("goalie reversal ended %d,%d vx %d" % [g.xi, g.yi, g.vx])
		return
	print("goalie tuning: reversal turns and accelerates the other way")

func _tune_burst_diagonal() -> void:
	var sim := _tune_sim(0)
	var g := _tune_take(sim, 0)
	if g.line_slot != 0:
		return
	sim.goalie_mode[0] = Sim.GOALIE_MANUAL
	_assist_place(sim, g, 0, 0, 6)
	var sx := g.xi
	var sy := g.yi
	for i in Sim.GOALIE_BURST_STEPS:
		_assist_step(sim, 6, 150, -250)
	var card := absi(g.xi - sx) + absi(g.yi - sy)
	_assist_place(sim, g, 0, 0, 5)
	sx = g.xi
	sy = g.yi
	for i in Sim.GOALIE_BURST_STEPS:
		_assist_step(sim, 5, 150, -250)
	var dx := g.xi - sx
	var dy := g.yi - sy
	var diag := absi(dx) + absi(dy)
	if absi(dx) < 1 or absi(dy) < 1:
		fail("goalie diagonal burst did not move diagonally (%d,%d)" % [dx, dy])
		return
	if diag < 3 or diag > card + 2:
		fail("goalie diagonal burst %d vs cardinal %d" % [diag, card])
		return
	print("goalie tuning: diagonal burst is not stronger than cardinal")

func _tune_behind_posts() -> void:
	for tc in [[-21, -224, 5, -140, -250, -1], [21, -224, 3, 140, -250, 1]]:
		var sim := _tune_sim(0)
		var g := _tune_take(sim, 0)
		if g.line_slot != 0:
			return
		sim.goalie_mode[0] = Sim.GOALIE_ASSISTED
		_assist_place(sim, g, int(tc[0]), int(tc[1]), 4)
		for i in 45:
			_assist_step(sim, int(tc[2]), int(tc[3]), int(tc[4]))
			_assist_repin(sim, g)
		if g.yi >= -236 or int(tc[5]) * g.xi < 35:
			fail("goalie did not clear the post %s -> %d,%d" % [str(tc), g.xi, g.yi])
			return
		if sim.goalie_mode[0] != Sim.GOALIE_ASSISTED or sim.user1_slot != g.slot:
			fail("goalie lost assisted control clearing a post")
			return
	print("goalie tuning: both posts clear behind the net")

func _tune_behind_boards() -> void:
	for tc in [[-60, 2, 1], [60, 6, -1]]:
		var sim := _tune_sim(0)
		var g := _tune_take(sim, 0)
		if g.line_slot != 0:
			return
		sim.goalie_mode[0] = Sim.GOALIE_ASSISTED
		_assist_place(sim, g, int(tc[0]), -250, 4)
		for i in 120:
			_assist_step(sim, int(tc[1]), 0, -250)
			_assist_repin(sim, g)
		if g.yi >= -232 or int(tc[2]) * g.xi < 20:
			fail("goalie back-board run %s -> %d,%d" % [str(tc), g.xi, g.yi])
			return
	print("goalie tuning: behind-net back boards travel both ways")

func _tune_behind_end_boards() -> void:
	var sim := _tune_sim(0)
	var g := _tune_take(sim, 0)
	if g.line_slot != 0:
		return
	sim.goalie_mode[0] = Sim.GOALIE_ASSISTED
	_assist_place(sim, g, 0, -250, 4)
	for i in 25:
		_assist_step(sim, 4, 0, -250)
		_assist_repin(sim, g)
	if g.yi > -255 or g.yi < -274:
		fail("goalie did not reach the end boards (%d)" % g.yi)
		return
	var back := g.yi
	for i in 30:
		_assist_step(sim, 0, 0, -250)
		_assist_repin(sim, g)
	if g.yi <= back:
		fail("goalie stuck on the end boards (%d -> %d)" % [back, g.yi])
		return
	_assist_place(sim, g, 0, -250, 4)
	for i in 120:
		_assist_step(sim, 0, 0, -250)
		_assist_repin(sim, g)
		if g.yi > -244 and absi(g.xi) < 26:
			fail("goalie body entered the net from behind (%d,%d)" % [g.xi, g.yi])
			return
	if absi(g.xi) > 170 or absi(g.yi) > 274:
		fail("goalie left the rink behind the net (%d,%d)" % [g.xi, g.yi])
		return
	print("goalie tuning: end boards reachable, net body still solid")

func _tune_behind_return() -> void:
	for tc in [[-60, -1, Sim.GOALIE_ASSISTED], [60, 1, Sim.GOALIE_ASSISTED], [-60, -1, Sim.GOALIE_MANUAL]]:
		var sim := _tune_sim(0)
		var g := _tune_take(sim, 0)
		if g.line_slot != 0:
			return
		sim.goalie_mode[0] = int(tc[2])
		_assist_place(sim, g, int(tc[0]), -252, 4)
		var peak := 0
		for i in 240:
			var bx := g.xi
			var by := g.yi
			_assist_step(sim, 8, 0, -250)
			_assist_repin(sim, g)
			peak = maxi(peak, maxi(absi(g.xi - bx), absi(g.yi - by)))
		if g.yi < -232 or absi(g.xi) > 70:
			fail("behind goalie did not return in front %s -> %d,%d" % [str(tc), g.xi, g.yi])
			return
		if peak > 4:
			fail("behind goalie return teleported %d units" % peak)
			return
		if sim.user1_slot != g.slot:
			fail("behind goalie return lost user control")
			return
	print("goalie tuning: behind-net return exits round the post, no teleport")

func _tune_away_mirror() -> void:
	var sim := _tune_sim(1)
	var g := _tune_take(sim, 1)
	if g.line_slot != 0:
		return
	sim.goalie_mode[1] = Sim.GOALIE_ASSISTED
	for tc in [[21, 1, 1], [-21, 7, -1]]:
		_assist_place(sim, g, int(tc[0]), 224, 0)
		for i in 60:
			_assist_step(sim, int(tc[1]), int(tc[2]) * 140, 250)
			_assist_repin(sim, g)
		if g.yi < 236 or int(tc[2]) * g.xi < 35:
			fail("away goalie did not clear the post %s -> %d,%d" % [str(tc), g.xi, g.yi])
			return
		if sim.goalie_mode[1] != Sim.GOALIE_ASSISTED or sim.user1_slot != g.slot:
			fail("away goalie lost assisted control behind the net")
			return
	_assist_place(sim, g, 60, 252, 0)
	for i in 240:
		_assist_step(sim, 8, 0, 250)
		_assist_repin(sim, g)
	if g.yi > 232 or absi(g.xi) > 70:
		fail("away goalie behind-net return ended %d,%d" % [g.xi, g.yi])
		return
	print("goalie tuning: away goal mirrors behind-net access and return")
