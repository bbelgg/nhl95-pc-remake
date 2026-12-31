extends "res://tests/TestSuite.gd"
## SimCoreTests: split out of the former single-file tests/run_tests.gd.
## The runner (tests/run_tests.gd) calls the entry points in the original order.

## The original inline smoke checks of run_tests(): RefPack, tables, loaders and a long simulation.
func _core_tests() -> void:
	# RefPack: literal run, back reference, stop code
	var packed := PackedByteArray([0x10, 0xfb, 0, 0, 8, 0xe0, 0x41, 0x42, 0x43, 0x44, 0x00, 0x03, 0xfd, 0x5a])
	var out := RefPack.decompress(packed)
	if out.get_string_from_ascii() != "ABCDABCZ":
		fail("refpack: " + str(out))
	# tables
	if not Tables.loaded or Tables.anim_sequences.size() < 5000:
		print("FAIL tables not loaded")
		quit(2)
		return
	if Tables.direction8(0, 10) != 0 or Tables.direction8(10, 0) != 2 or Tables.direction8(0, -10) != 4 or Tables.direction8(-10, 0) != 6 or Tables.direction8(0, 0) != 8:
		fail("direction8")
	if Tables.position_default_state.size() != 7 or Tables.position_default_state[0] != 14 or Tables.position_default_state[4] != 5:
		fail("position_default_state " + str(Tables.position_default_state))
	# randomrange: the 32 bit LCG of the original from its initial seed 0xabcd4321
	var rsim := Sim.new()
	rsim.seed = 0xabcd4321
	var rolls := []
	for i in 5:
		rolls.append(rsim.random(100))
	if rolls != [64, 55, 7, 45, 74]:
		fail("randomrange sequence " + str(rolls))
	# ai_choose_direction: a skater in front of the top net heading behind it goes to the front of
	# the net first; one beside the net goes down the right side; a path clear of the nets is kept
	var nz := AI.net_zone_flags(0, 150, 0, 240, 0xc5, 0xfc, 0x2c)
	if nz != [true, 4, 0]:
		fail("net_zone_flags " + str(nz))
	var sk := rsim.entities[1]
	sk.line_slot = 1
	sk.set_state(Entity.State.DEF_OFFENSE)
	sk.flags |= Entity.F_ATTACK_UP
	sk.set_pos(0, 150)
	var cd := AI.choose_direction(rsim, sk, 0, 260)
	if cd != Vector2i(0, 0xc4):
		fail("choose_direction in front of the net: " + str(cd))
	sk.set_pos(60, 220)
	cd = AI.choose_direction(rsim, sk, 0, 260)
	if cd != Vector2i(0x36, 260):
		fail("choose_direction beside the net: " + str(cd))
	sk.set_pos(0, 0)
	cd = AI.choose_direction(rsim, sk, 0, 100)
	if cd != Vector2i(0, 100):
		fail("choose_direction clear path: " + str(cd))
	# animation stepping: the 4 frame skating cycle (0x2e9, frames 41..44 facing up) re-triggered
	# every step like apply_skating does; the glide pose (0x289) is a single frame per direction
	var e := Entity.new()
	var frames := {}
	for i in 200:
		Anim.set_animation(e, Anim.SKATE)
		Anim.advance(e)
		frames[e.frame] = true
	if frames.size() != 4 or not frames.has(41) or not frames.has(44):
		fail("anim: frames " + str(frames.keys()))
	e = Entity.new()
	e.facing = 2
	Anim.set_animation(e, Anim.GLIDE)
	Anim.advance(e)
	if e.frame != 10:
		fail("glide frame for facing 2: " + str(e.frame))
	# a new game lines up for the opening faceoff and drops the puck within a few seconds
	var sim := Sim.new()
	if not sim.play_stopped:
		fail("game should start with a stoppage")
	var dropped := run_until_play(sim, 1200)
	if dropped < 0:
		fail("no faceoff within 1200 steps (puck state %d ref state %d)" % [sim.puck.state(), sim.referee.state()])
	else:
		print("faceoff after ", dropped, " steps")
	var centre := sim.entities[sim.user1_slot]
	if sim.user1_slot < 0 or sim.user1_slot > 5 or centre.line_slot != 4:
		fail("user should control the home centre, has slot %d (line slot %d)" % [sim.user1_slot, centre.line_slot if sim.user1_slot >= 0 else -9])
	if absi(sim.puck.xi) > 4 or absi(sim.puck.yi) > 4:
		fail("puck not at centre ice after the drop: %d,%d" % [sim.puck.xi, sim.puck.yi])
	# play on: everybody stays inside the boards, the CPU players move, the clock runs
	var moved := 0
	var clock0 := sim.clock_seconds
	for i in 600:
		sim.step(8, 8, 0, 0)
		for j in 12:
			var p := sim.entities[j]
			var at_door := p.state() in [Entity.State.BENCH, Entity.State.BENCH_WAIT, Entity.State.EXIT_BENCH,
				Entity.State.PENALTY_BOX, Entity.State.DOOR_OPEN, Entity.State.EXIT_PENALTY_BOX]
			if p.line_slot >= 0 and not at_door and (absi(p.xi) > 160 or absi(p.yi) > 264):
				fail("player %d left the rink: %d,%d at step %d" % [j, p.xi, p.yi, i])
				break
		if absi(sim.puck.xi) > 170 or absi(sim.puck.yi) > 270:
			fail("puck left the rink: %d,%d" % [sim.puck.xi, sim.puck.yi])
			break
	for j in 12:
		var p := sim.entities[j]
		var pos := Rules.faceoff_position(sim, p)
		if absi(p.xi - pos.x) + absi(p.yi - pos.y) > 10:
			moved += 1
	if moved < 6 and not sim.play_stopped:
		fail("only %d CPU players moved" % moved)
	if sim.clock_seconds == clock0 and not sim.play_stopped:
		fail("the clock does not run")
	print("after 600 steps: carrier %d puck %d,%d clock %d:%02d stopped %s" % [sim.puck_carrier, sim.puck.xi, sim.puck.yi, sim.clock_seconds / 60, sim.clock_seconds % 60, sim.play_stopped])
	# skating control: the user skates up-right and must stay inside the boards
	sim = Sim.new()
	run_until_play(sim, 1200)
	var p1 := sim.entities[sim.user1_slot]
	var maxx := 0
	var maxy := 0
	for i in 400:
		sim.step(1, 8, 0, 0)
		maxx = maxi(maxx, absi(p1.xi))
		maxy = maxi(maxy, absi(p1.yi))
	if maxx < 40 or maxy < 40:
		fail("user did not skate far enough: %d,%d" % [maxx, maxy])
	# a shot from the slot into the empty net scores: the shot height is random (a high one goes
	# over the net, as in the original), so a few seeds of randomrange are tried
	var scored := false
	var shooter: Entity = null
	var tries := 0
	for seed_try: int in [0xabcd4321, 1, 2, 3, 4, 5, 6, 7]:
		tries += 1
		sim = Sim.new()
		run_until_play(sim, 1200)
		sim.seed = seed_try
		shooter = sim.entities[sim.user1_slot]
		for i in 6:
			var g := sim.entities[6 + i]
			if g.line_slot == 0:
				g.line_slot = -1        # pull the away goalie: off the ice (the puck checks every
				g.set_pos(-0xc0, 0)     # entity near it in the draw order, like the original)
		shooter.set_pos(0, 150)
		shooter.vx = 0
		shooter.vy = 0
		shooter.heading = 0
		sim.puck.set_pos(0, 158)
		sim.puck.vx = 0
		sim.puck.vy = 0
		sim.puck_carrier = shooter.slot
		shooter.set_state(Entity.State.NEAREST)
		var home_goals := sim.teams[0].goals
		sim.step(0x20, 8, 0x20, 0)     # B down: start the shot (aimed up the ice, direction 0)
		for i in 40:
			sim.step(0, 8, 0, 0)       # B up: a quick wrist shot
		if sim.puck_carrier == shooter.slot:
			fail("the shot was not released (anim %x pos %d)" % [shooter.anim, shooter.anim_pos])
			break
		for i in 300:
			sim.step(8, 8, 0, 0)
			if sim.teams[0].goals > home_goals:
				scored = true
				break
		if scored:
			break
	if not scored:
		fail("no goal: puck %d,%d v %d,%d carrier %d stopped %s infractions %s" % [sim.puck.xi, sim.puck.yi, sim.puck.vx, sim.puck.vy, sim.puck_carrier, sim.play_stopped, str(sim.infq.slice(0, 8))])
	else:
		print("goal scored, home %d away %d (seed try %d)" % [sim.teams[0].goals, sim.teams[1].goals, tries])
		# after the goal the play stops and a new faceoff follows at centre ice
		var again := run_until_play(sim, 2400)
		if again < 0:
			fail("no faceoff after the goal (puck state %d ref state %d phase %d)" % [sim.puck.state(), sim.referee.state(), sim.ref_phase])
		elif absi(sim.faceoff_x) > 0 or absi(sim.faceoff_y) > 0:
			fail("faceoff after a goal should be at centre ice, is at %d,%d" % [sim.faceoff_x, sim.faceoff_y])
	# a short period ends, the teams switch ends and the next period starts with a faceoff
	sim = Sim.new()
	sim.set_period_length(5)
	sim.clock_seconds = 5
	var period_steps := -1
	for i in 6000:
		sim.step(8, 8, 0, 0)
		if sim.period == 1 and not sim.play_stopped:
			period_steps = i
			break
	if period_steps < 0:
		fail("the second period did not start (period %d clock %d stopped %s puck %s ref %s)" % [sim.period, sim.clock_seconds, sim.play_stopped, Tables.ai_state_names[sim.puck.state() + 1], Tables.ai_state_names[sim.referee.state() + 1]])
	elif not sim.ends_switched or (sim.entities[0].flags & Entity.F_ATTACK_UP) != 0 or (sim.entities[6].flags & Entity.F_ATTACK_UP) == 0:
		fail("ends not switched in the second period")
	else:
		print("second period after ", period_steps, " steps")
	# a hooking minor: the player serves 2 minutes in the box and his team plays short handed
	sim = Sim.new()
	run_until_play(sim, 1200)
	var culprit := sim.entities[7]
	Rules.maybe_queue_infraction(sim, culprit, Rules.INF_HOOKING)
	var in_box := false
	var back := false
	var short_handed_faceoff := false
	for i in 12000:
		sim.step(8, 8, 0, 0)
		if culprit.state() == Entity.State.DOOR_OPEN and culprit.line_slot < 0:
			in_box = true
		if in_box and sim.faceoff_pending and sim.teams[1].skaters_on_ice == 5:
			short_handed_faceoff = true
		if in_box and culprit.line_slot > 0 and culprit.state() != Entity.State.EXIT_PENALTY_BOX and culprit.state() != Entity.State.DOOR_OPEN:
			back = true
			break
	if not in_box:
		fail("penalized player never reached the box (state %s line %d pos %d,%d penalties %s)" % [Tables.ai_state_names[culprit.state() + 1], culprit.line_slot, culprit.xi, culprit.yi, str(sim.teams[1].box_list())])
	elif not short_handed_faceoff:
		fail("no short handed faceoff (skaters %d)" % sim.teams[1].skaters_on_ice)
	elif not back:
		fail("penalized player did not return (state %s penalties %s clock %d)" % [Tables.ai_state_names[culprit.state() + 1], str(sim.teams[1].penalties), sim.clock_seconds])
	else:
		print("penalty served, player back at %d,%d after %d game seconds" % [culprit.xi, culprit.yi, 300 - sim.clock_seconds])
	# two users: user 2 plays the away team with his own controls; on the same team the second user
	# takes another skater
	sim = Sim.new()
	sim.user2_team = 2
	sim.assign_users()
	if sim.user2_slot < 6 or sim.entities[sim.user2_slot].line_slot != 4:
		fail("user 2 should control the away centre, slot %d" % sim.user2_slot)
	run_until_play(sim, 1200)
	for i in 60:
		sim.step(8, 6, 0, 0)          # user 2 skates left (he follows the puck to other skaters)
	var p2 := sim.entities[sim.user2_slot]
	if p2.vx >= -0x200 or (p2.flags & Entity.F_PLAYER2) == 0:
		fail("user 2 did not skate left: slot %d vx %d" % [p2.slot, p2.vx])
	sim = Sim.new()
	sim.user2_team = 1
	sim.assign_users()
	if sim.user2_slot < 0 or sim.user2_slot == sim.user1_slot or sim.user2_slot >= 6 or (sim.entities[sim.user2_slot].flags & Entity.F_PLAYER2):
		fail("co-op: user 2 slot %d user 1 slot %d" % [sim.user2_slot, sim.user1_slot])
	# a long simulation must not throw and must keep everybody on the rink
	sim = Sim.new()
	var stoppages := 0
	var was_stopped := sim.play_stopped
	for i in 6000:
		var c := 8
		if i % 7 == 0:
			c = (i / 7) & 7
		sim.step(c, 8, 0x20 if i % 97 == 0 else 0, 0)
		if sim.play_stopped and not was_stopped:
			stoppages += 1
		was_stopped = sim.play_stopped
	print("6000 steps: %d stoppages, score %d-%d, clock %d:%02d, period %d" % [stoppages, sim.teams[0].goals, sim.teams[1].goals, sim.clock_seconds / 60, sim.clock_seconds % 60, sim.period])
	# opl2_tests is pure-logic (native-C vs GDScript OPL2) and golden_tier_tests self-gates on
	# its own prerequisites, so both run regardless of whether the original game files are
	# present -- a clean checkout still reaches Tier 2 and reports each suite's skip.

## X skips: the goal celebration/bench trip is advanced through the normal
## state machine to the human line prompt (On) or the faceoff (Off), and a
## period-end reaches the real between-period flag; normal play is untouched.
func presentation_skip_tests() -> void:
	# Line Changes On: stop at the home selector with the human choice intact
	var sim := _dump_sim(false)
	sim.opt_line_changes = true
	sim.opt_line_auto = false
	sim.user1_team = 1
	sim.user2_team = 0
	sim.assign_users()
	var home := sim.teams[0]
	home.carrier_history = PackedInt32Array([7, 10, -1])
	sim.last_touch_slot = 4
	Rules.score_goal(sim, sim.entities[Entity.Slot.NET_TOP] if home.attacks_up else sim.entities[Entity.Slot.NET_BOTTOM])
	var line_before := home.current_line
	if sim.skip_presentation() != 1 or not sim.teams[0].line_change_ui:
		fail("X after a goal did not reach the line selector")
		return
	if home.current_line != line_before or sim.user1_slot < 0:
		fail("X chose a line or lost the human vessel")
		return
	if home.goals != 1 or home.stat(7, Team.ST_GOALS) != 1 or home.stat(10, Team.ST_ASSISTS) != 1:
		fail("X changed the goal record")
		return
	print("presentation skip: goal -> line selector ok")

	# the bench-trip states are part of the same presentation (the penalty-shot
	# celebration puts team mates there): X recognises them and leaves an open
	# human selector alone
	sim = _dump_sim(false)
	sim.play_stopped = true
	sim.entities[2].set_state(Entity.State.EXIT_BENCH)
	sim.opt_line_changes = true
	sim.opt_line_auto = false
	sim.user1_team = 1
	sim.teams[0].line_change_ui = true
	if sim.skip_presentation() != 1:
		fail("X during the bench trip was not recognised")
		return
	print("presentation skip: bench trip recognised ok")

	# Line Changes Off: the same skip lands at the next faceoff, with no dummy
	# selector left open
	sim = _dump_sim(false)
	sim.opt_line_changes = false
	sim.user1_team = 1
	sim.assign_users()
	home = sim.teams[0]
	home.carrier_history = PackedInt32Array([7, 10, -1])
	sim.last_touch_slot = 4
	Rules.score_goal(sim, sim.entities[Entity.Slot.NET_TOP] if home.attacks_up else sim.entities[Entity.Slot.NET_BOTTOM])
	if sim.skip_presentation() != 1 or sim.puck.state() != Entity.State.PUCK_FACEOFF2:
		fail("X with line changes off did not reach the faceoff")
		return
	if sim.teams[0].line_change_ui or sim.teams[1].line_change_ui:
		fail("line changes off left a selector open")
		return
	print("presentation skip: line changes off -> faceoff ok")

	# outside a presentation X does nothing
	sim = _dump_sim(false)
	var before := [sim.period, sim.clock_seconds, sim.puck.state(), sim.play_stopped]
	if sim.skip_presentation() != 0 or [sim.period, sim.clock_seconds, sim.puck.state(), sim.play_stopped] != before:
		fail("X outside a presentation changed the game")
		return
	print("presentation skip: live play untouched ok")

	# period end: the normal cleanup sets the between-period flag; a final
	# period must not be mistaken for an intermission
	sim = _dump_sim(false)
	sim.hold_intermission = true
	sim.period = 1
	sim.period_num = 2
	sim.period_over = 1
	sim.intermission_pending = false
	var r := sim.skip_presentation()
	if r != 2 or not sim.intermission_pending or not sim.intermission_held or sim.period != 2:
		fail("X at a period end did not reach the intermission (%d pending %s held %s period %d)" % [r, str(sim.intermission_pending), str(sim.intermission_held), sim.period])
		return
	if sim.stars_running or sim.finished:
		fail("period break started the post-game")
		return
	print("presentation skip: period end -> intermission ok")

	sim = _dump_sim(false)
	sim.hold_intermission = true
	sim.period = 3
	sim.period_num = 4
	sim.period_over = 1
	sim.match_over = false
	sim.teams[0].goals = 2
	sim.teams[1].goals = 1
	sim.intermission_pending = false
	r = sim.skip_presentation()
	if sim.intermission_pending or r == 2 or not (sim.stars_running or sim.finished or sim.match_over):
		fail("X at the final period end entered an intermission")
		return
	print("presentation skip: final period unchanged ok")

## Exhibition skater counts: the menu selection dresses N skaters + goalie per
## team, surviving faceoffs and periods; other modes keep 5 + goalie
func skaters_tests() -> void:
	_sk_init_counts()
	_sk_centres()
	_sk_faceoff_period()
	_sk_defaults()

## on-ice counts [home skaters, home goalies, away skaters, away goalies]
func _sk_dressed(sim: Sim) -> Array:
	var out := [0, 0, 0, 0]
	for i in 12:
		var e: Entity = sim.entities[i]
		if e.line_slot < 0:
			continue
		var t := 0 if i < 6 else 1
		if e.line_slot == 0:
			out[1 + t * 2] += 1
		else:
			out[t * 2] += 1
	return out

## fresh live sim with the requested counts (penalties/injuries off: determinism)
func _sk_sim(h: int, a: int) -> Sim:
	var sim := Sim.new()
	sim.team_skaters = [h, a]
	sim.opt_penalties = false
	sim.opt_injuries = false
	sim.new_game()
	run_until_play(sim, 1200)
	return sim

## 0-5 dress that many skaters plus an independent goalie per team
func _sk_init_counts() -> void:
	for tc in [[5, 5], [3, 1], [0, 0], [1, 4], [2, 2], [4, 0]]:
		var sim := _sk_sim(tc[0], tc[1])
		var want := [tc[0], 1, tc[1], 1]
		if _sk_dressed(sim) != want:
			fail("skaters %s dressed %s, want %s" % [tc, _sk_dressed(sim), want])
			return
		if sim.teams[0].skaters_on_ice != tc[0] + 1 \
				or sim.teams[1].skaters_on_ice != tc[1] + 1:
			fail("skaters_on_ice wrong for %s" % [tc])
			return
	# structural guard: only 6 on-ice entity slots exist, so an out-of-range 6
	# still dresses at most 5 skaters + goalie instead of overflowing
	var over := _sk_sim(6, 6)
	if _sk_dressed(over) != [5, 1, 5, 1]:
		fail("over-range guard dressed %s" % [_sk_dressed(over)])
		return
	print("skaters init: 0-5 dress exact, goalie independent, range guard ok")

## every side with 1-5 skaters dresses exactly one centre at a faceoff spot;
## 0 skaters stays goalie-only. Skater slot sets: 1->[4], 2->[2,4], 3->[1,2,4]
func _sk_centres() -> void:
	var want := {1: [4], 2: [2, 4], 3: [1, 2, 4], 4: [1, 2, 3, 4], 5: [1, 2, 3, 4, 5]}
	for tc in [[1, 1], [2, 2], [3, 1], [4, 4], [5, 5], [0, 0]]:
		var sim := Sim.new()
		sim.team_skaters = [tc[0], tc[1]]
		sim.opt_penalties = false
		sim.opt_injuries = false
		sim.new_game()   # start_match dresses + spots; no steps needed
		for t in 2:
			var slots := []
			var centre: Entity = null
			for i in 6:
				var e: Entity = sim.entities[t * 6 + i]
				if e.line_slot > 0:
					slots.append(e.line_slot)
					if e.line_slot == 4:
						centre = e
			slots.sort()
			var w: Array = [] if tc[t] == 0 else want[tc[t]]
			if slots != w:
				fail("skaters %s team %d slots %s, want %s" % [tc, t, slots, w])
				return
			if centre == null:
				continue
			if not _sk_on_spot(centre):
				fail("skaters %s team %d centre off the spots (%d,%d)" % [tc, t, centre.xi, centre.yi])
				return
	print("skaters centres: one centre per side with 1-5, spotted, 0 stays goalie-only ok")

## the entity stands on a faceoff spot (mirrored for the downward team)
func _sk_on_spot(e: Entity) -> bool:
	for s in Tables.faceoff_spots:
		if (int(s[0]) == e.xi and int(s[1]) == e.yi) \
				or (int(s[0]) == -e.xi and int(s[1]) == -e.yi):
			return true
	return false

## live play, faceoff resets and period transitions keep the selected counts
## (and each side's centre)
func _sk_faceoff_period() -> void:
	var sim := _sk_sim(3, 1)
	for i in 600:
		sim.step(8, 8, 0, 0)
	if _sk_dressed(sim) != [3, 1, 1, 1]:
		fail("live play lost skaters: %s" % [_sk_dressed(sim)])
		return
	if _sk_centre_count(sim, 0) != 1 or _sk_centre_count(sim, 1) != 1:
		fail("live play lost a centre")
		return
	Rules.reset_players_for_faceoff(sim)
	if _sk_dressed(sim) != [3, 1, 1, 1] or sim.teams[0].skaters_on_ice != 4:
		fail("faceoff reset lost skaters")
		return
	MatchSetup.period_cleanup(sim)
	run_until_play(sim, 2000)   # the stopped setup re-dresses before the drop
	if _sk_dressed(sim) != [3, 1, 1, 1]:
		fail("period transition lost skaters: %s" % [_sk_dressed(sim)])
		return
	if sim.teams[0].skaters_on_ice != 4 or sim.teams[1].skaters_on_ice != 2:
		fail("period counts wrong")
		return
	if _sk_centre_count(sim, 0) != 1 or _sk_centre_count(sim, 1) != 1:
		fail("period transition lost a centre")
		return
	print("skaters: faceoff and period transitions preserve counts ok")

## dressed centres (line_slot 4) of a team
func _sk_centre_count(sim: Sim, t: int) -> int:
	var n := 0
	for i in 6:
		if (sim.entities[t * 6 + i] as Entity).line_slot == 4:
			n += 1
	return n

## untouched modes dress the classic 5 + goalie
func _sk_defaults() -> void:
	var sim := Sim.new()
	if sim.team_skaters != [5, 5]:
		fail("default counts not 5/5")
		return
	run_until_play(sim, 1200)
	if _sk_dressed(sim) != [5, 1, 5, 1] or sim.teams[0].skaters_on_ice != 6 \
			or sim.teams[1].skaters_on_ice != 6:
		fail("default dress wrong: %s" % [_sk_dressed(sim)])
		return
	print("skaters: other modes keep 5 + goalie ok")

## layering: the simulation, loaders, audio and roster data never reference the
## menu, view or UI layers (frontend/, view/, ui/). Comments do not count.
const LOWER_LAYERS := ["res://sim", "res://loaders", "res://audio", "res://rosters", "res://data", "res://net"]
const UPPER_LAYERS := ["res://frontend", "res://view", "res://ui"]

func layer_boundary_tests() -> void:
	var upper := {}
	var cls := RegEx.create_from_string("(?m)^class_name\\s+(\\w+)")
	for dir in UPPER_LAYERS:
		for f in DirAccess.get_files_at(dir):
			if f.ends_with(".gd"):
				var m := cls.search(FileAccess.get_file_as_string(dir.path_join(f)))
				if m:
					upper[m.get_string(1)] = dir.path_join(f)
	var bad := []
	for dir in LOWER_LAYERS:
		for f in DirAccess.get_files_at(dir):
			if not f.ends_with(".gd"):
				continue
			var lines := FileAccess.get_file_as_string(dir.path_join(f)).split("\n")
			for i in lines.size():
				var code := lines[i].get_slice("#", 0)
				for up in UPPER_LAYERS:
					if code.contains(up + "/"):
						bad.append("%s/%s:%d preloads %s" % [dir, f, i + 1, up])
				for name in upper:
					if RegEx.create_from_string("\\b%s\\b" % name).search(code):
						bad.append("%s/%s:%d uses %s" % [dir, f, i + 1, name])
	if not bad.is_empty():
		fail("layer boundary: %s" % ", ".join(bad))
		return
	print("layer boundary: lower layers stay independent of frontend/view/ui")

## every NHL_* environment variable read outside tests/ has a row in
## docs/ENVIRONMENT.md (the one list of developer switches)
func env_vars_documented() -> void:
	var doc := FileAccess.get_file_as_string("res://docs/ENVIRONMENT.md")
	if doc == "":
		fail("docs/ENVIRONMENT.md unreadable")
		return
	var re := RegEx.create_from_string("\"(NHL_[A-Z0-9_]+)\"")
	var missing := []
	var dirs := ["res://"]
	while not dirs.is_empty():
		var d: String = dirs.pop_back()
		for sub in DirAccess.get_directories_at(d):
			if not sub.begins_with(".") and sub not in ["tests", "tmp", "build", "addons", "assets"]:
				dirs.append(d.path_join(sub))
		for f in DirAccess.get_files_at(d):
			if not f.ends_with(".gd"):
				continue
			for m in re.search_all(FileAccess.get_file_as_string(d.path_join(f))):
				var v := m.get_string(1)
				if not doc.contains("`%s`" % v) and v not in missing:
					missing.append(v)
	if not missing.is_empty():
		fail("env vars missing from docs/ENVIRONMENT.md: %s" % str(missing))
		return
	print("env vars documented ok")
