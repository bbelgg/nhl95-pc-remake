extends "res://tests/TestSuite.gd"
## ShotPassReleaseTests: split out of the former single-file tests/run_tests.gd.
## The runner (tests/run_tests.gd) calls the entry points in the original order.

## NHL94-style release-ordered B/C puck actions (Sim.opt_shot_hesitation / opt_pass_hesitation, NHL_BC_RELEASE=1).
## Genesis-logical buttons: B = 0x10 (pass), C = 0x20 (shot), A = 0x40 (cancel/dump).
## Nothing fires on press; the final release (neither held) executes the most recently
## released action unless A cancelled (pressed while pending, or held at the release).
## A with no pending keeps the legacy dump/line-change behavior; goalies keep legacy B/C.
func bc_release_tests() -> void:
	_bc_tap_pass()
	_bc_tap_shot()
	_bc_hold_c()
	_bc_hold_b()
	_bc_chord_a()
	_bc_chord_repress()
	_bc_chord_cb_pass()
	_bc_chord_cb_shot()
	_bc_repeated()
	_bc_cancel_shot()
	_bc_cancel_pass()
	_bc_cancel_chord()
	_bc_dump_kept()
	_bc_line_kept()
	_bc_cancel_clean()
	_bc_a_first()
	_bc_skate_cancel()
	_bc_aim_shot()
	_bc_aim_pass()
	_bc_anim_freeze()
	_bc_pose_kinds()
	_bc_chord_pose()
	_bc_release_completes()
	_bc_cancel_frozen()
	_bc_interruptions()
	_bc_disabled()
	_bc_goalie_kept()

## fresh live sim with the B/C release machine on (manual/B + lines variants)
func _bc_sim(manual := false, lines := true) -> Sim:
	var sim := Sim.new()
	sim.opt_manual_goalie = [manual, manual]
	sim.opt_shot_hesitation = [true, true]
	sim.opt_pass_hesitation = [true, true]
	sim.opt_line_changes = lines
	run_until_play(sim, 1200)
	return sim

## the user's skater carries at (x, y) facing up, with B/C state cleared
func _bc_give(sim: Sim, x: int, y: int) -> Entity:
	var u := _dump_give(sim, x, y, 0)
	if u.line_slot <= 0:
		return u
	sim.bc_active = [false, false]
	sim.bc_last = [0, 0]
	sim.bc_cancel = [false, false]
	sim.bc_slot = [-1, -1]
	sim.pending_dir = 8
	sim.shot_power = 0xf
	sim.pass_target = -1
	return u

## a teammate ahead of (x, y) to receive aimed passes
func _bc_mate(sim: Sim, u: Entity, x: int, y: int) -> Entity:
	var mate := sim.entities[3 if u.slot != 3 else 2]
	mate.set_pos(x, y + 60)
	mate.vx = 0
	mate.vy = 0
	return mate

## 1: B tap/release with no C involvement passes on release (exactly once)
func _bc_tap_pass() -> void:
	var sim := _bc_sim()
	var u := _bc_give(sim, 0, -100)
	if u.line_slot <= 0:
		return
	var mate := _bc_mate(sim, u, 0, -100)
	var line0 := sim.teams[0].current_line
	sim.step(0x18, 8, 0, 0)   # B press: arms, nothing fires
	if not sim.bc_active[0] or sim.puck_carrier != u.slot:
		fail("B press did not arm cleanly")
		return
	sim.step(8, 8, 0, 0)      # B release: the pass launches
	if sim.puck_carrier == u.slot or sim.pass_target != mate.slot:
		fail("B tap did not pass to the mate")
		return
	if mate.state() != Entity.State.PASS_RECEIVER:
		fail("B tap left no receiver")
		return
	if u.anim != 0x389 and u.anim != 0x3c1:
		fail("B tap missed the pass art (anim %d)" % u.anim)
		return
	if sim.user1_slot != u.slot or sim.teams[0].current_line != line0 \
			or sim.teams[0].line_change_ui:
		fail("B tap disturbed control/lines")
		return
	for i in 10:   # 19: exactly one action; nothing else fires afterwards
		sim.step(8, 8, 0, 0)
	if sim.last_passer != u.slot or sim.bc_active[0] or sim.teams[0].line_change_ui:
		fail("B tap fired more than once")
		return
	print("bc tap: pass to %d on release, once" % mate.slot)

## 2: C tap/release with no B involvement shoots on release (exactly once)
func _bc_tap_shot() -> void:
	var sim := _bc_sim()
	var u := _bc_give(sim, 0, 100)
	if u.line_slot <= 0:
		return
	sim.step(0x28, 8, 0, 0)   # C press: wind-up, puck kept
	if not sim.bc_active[0] or sim.puck_carrier != u.slot:
		fail("C press did not arm cleanly")
		return
	if u.anim != Anim.SHOT_FOREHAND and u.anim != Anim.SHOT_BACKHAND:
		fail("C press missed the wind-up (anim %d)" % u.anim)
		return
	sim.step(8, 8, 0, 0)      # C release: the shot launches
	if not sim.shot_in_flight or sim.last_shooter != u.slot or sim.puck_carrier == u.slot:
		fail("C tap did not shoot on release")
		return
	for i in 10:   # 19: exactly one action
		sim.step(8, 8, 0, 0)
	if sim.last_shooter != u.slot or sim.bc_active[0]:
		fail("C tap fired more than once")
		return
	print("bc tap: shot on release, once")

## 3: holding C maintains the wind-up pose and retains the puck
func _bc_hold_c() -> void:
	var sim := _bc_sim()
	var u := _bc_give(sim, 0, 100)
	if u.line_slot <= 0:
		return
	sim.step(0x28, 8, 0, 0)
	for i in 20:
		sim.step(0x28, 8, 0, 0)
		if sim.puck_carrier != u.slot or not sim.bc_active[0]:
			fail("C hold lost the puck/pending at step %d" % i)
			return
	if u.anim != Anim.SHOT_FOREHAND and u.anim != Anim.SHOT_BACKHAND:
		fail("C hold lost the wind-up (anim %d)" % u.anim)
		return
	if sim.shot_power != 0x1f:
		fail("C hold power %d, want capped 0x1f" % sim.shot_power)
		return
	sim.step(8, 8, 0, 0)      # release fires the charged shot
	if not sim.shot_in_flight or sim.last_shooter != u.slot:
		fail("charged C hold did not shoot on release")
		return
	print("bc hold C: wind-up kept, power 0x1f, shot on release")

## 4: holding B maintains the pass aim and retains the puck, release passes
func _bc_hold_b() -> void:
	var sim := _bc_sim()
	var u := _bc_give(sim, 0, -100)
	if u.line_slot <= 0:
		return
	var mate := _bc_mate(sim, u, 0, -100)
	sim.step(0x18, 8, 0, 0)
	for i in 20:
		sim.step(0x18, 8, 0, 0)
		if sim.puck_carrier != u.slot or not sim.bc_active[0]:
			fail("B hold lost the puck/pending at step %d" % i)
			return
	sim.step(8, 8, 0, 0)
	if sim.puck_carrier == u.slot or sim.pass_target != mate.slot:
		fail("held B did not pass on release")
		return
	print("bc hold B: aim kept, pass on release")

## 5: B then C, release B (nothing), release C (shot)
func _bc_chord_a() -> void:
	var sim := _bc_sim()
	var u := _bc_give(sim, 0, 100)
	if u.line_slot <= 0:
		return
	sim.step(0x18, 8, 0, 0)   # B held: pass wind-up (aim pose)
	sim.step(0x38, 8, 0, 0)   # C joins: shot wind-up takes over
	if u.anim != Anim.SHOT_FOREHAND and u.anim != Anim.SHOT_BACKHAND:
		fail("chord did not show the shot wind-up (anim %d)" % u.anim)
		return
	sim.step(0x28, 8, 0, 0)   # release B, C held: nothing may fire
	if sim.puck_carrier != u.slot or sim.shot_in_flight or sim.pass_target != -1:
		fail("first release fired early")
		return
	sim.step(8, 8, 0, 0)      # release C: C released last, so a shot
	if not sim.shot_in_flight or sim.last_shooter != u.slot or sim.puck_carrier == u.slot:
		fail("final C release did not shoot")
		return
	for i in 10:   # 19: exactly one action
		sim.step(8, 8, 0, 0)
	if sim.last_shooter != u.slot:
		fail("chord shot fired more than once")
		return
	print("bc chord A: silent B release, shot on final C release")

## 6: B, C, release B, press B, release C, release B: pass only on the final release
func _bc_chord_repress() -> void:
	var sim := _bc_sim()
	var u := _bc_give(sim, 0, -100)
	if u.line_slot <= 0:
		return
	var mate := _bc_mate(sim, u, 0, -100)
	sim.step(0x18, 8, 0, 0)
	sim.step(0x38, 8, 0, 0)
	sim.step(0x28, 8, 0, 0)   # release B (C held): nothing
	sim.step(0x38, 8, 0, 0)   # press B again: nothing
	sim.step(0x18, 8, 0, 0)   # release C (B held): nothing
	for i in 3:   # none of the above may fire or designate
		if sim.puck_carrier != u.slot or sim.shot_in_flight or sim.pass_target != -1:
			fail("chord re-press fired early")
			return
	sim.step(8, 8, 0, 0)      # release B: B released last, so a pass
	if sim.puck_carrier == u.slot or sim.pass_target != mate.slot:
		fail("final B release did not pass")
		return
	print("bc chord repress: pass only on the final release")

## 7: C then B, release C (nothing), release B (pass)
func _bc_chord_cb_pass() -> void:
	var sim := _bc_sim()
	var u := _bc_give(sim, 0, -100)
	if u.line_slot <= 0:
		return
	var mate := _bc_mate(sim, u, 0, -100)
	sim.step(0x28, 8, 0, 0)
	sim.step(0x38, 8, 0, 0)
	sim.step(0x18, 8, 0, 0)   # release C (B held): nothing
	if sim.puck_carrier != u.slot or sim.shot_in_flight or sim.pass_target != -1:
		fail("C release fired early")
		return
	sim.step(8, 8, 0, 0)      # release B: B released last, so a pass
	if sim.puck_carrier == u.slot or sim.pass_target != mate.slot:
		fail("final B release did not pass")
		return
	print("bc chord C/B: silent C release, pass on final B release")

## 8: C then B, release B (nothing), release C (shot)
func _bc_chord_cb_shot() -> void:
	var sim := _bc_sim()
	var u := _bc_give(sim, 0, 100)
	if u.line_slot <= 0:
		return
	sim.step(0x28, 8, 0, 0)
	sim.step(0x38, 8, 0, 0)
	sim.step(0x28, 8, 0, 0)   # release B (C held): nothing
	if sim.puck_carrier != u.slot or sim.shot_in_flight or sim.pass_target != -1:
		fail("B release fired early")
		return
	sim.step(8, 8, 0, 0)      # release C: C released last, so a shot
	if not sim.shot_in_flight or sim.last_shooter != u.slot:
		fail("final C release did not shoot")
		return
	print("bc chord C/B: silent B release, shot on final C release")

## 9: longer press/release dance tracks the candidate; exactly one action at the end
func _bc_repeated() -> void:
	var sim := _bc_sim()
	var u := _bc_give(sim, 0, 100)
	if u.line_slot <= 0:
		return
	var seq := [0x18, 0x38, 0x28, 0x38, 0x18, 0x38, 0x28]
	for i in seq.size():
		sim.step(seq[i], 8, 0, 0)
		if sim.puck_carrier != u.slot or sim.shot_in_flight or sim.pass_target != -1:
			fail("repeated step %d fired early" % i)
			return
	sim.step(8, 8, 0, 0)      # final release is C: shot, once
	if not sim.shot_in_flight or sim.last_shooter != u.slot or sim.puck_carrier == u.slot:
		fail("repeated sequence did not end in one shot")
		return
	for i in 10:
		sim.step(8, 8, 0, 0)
	if sim.last_shooter != u.slot or sim.bc_active[0]:
		fail("repeated sequence fired more than once")
		return
	print("bc repeated: 7 edges silent, one shot at the end")

## 10: C, A while held, release C while A held: cancelled; later A release: nothing
func _bc_cancel_shot() -> void:
	var sim := _bc_sim()
	var u := _bc_give(sim, 0, 100)
	if u.line_slot <= 0:
		return
	var line0 := sim.teams[0].current_line
	sim.step(0x28, 8, 0, 0)
	sim.step(0x68, 8, 0, 0)   # A joins: cancellation latched, prompt suppressed
	if sim.teams[0].line_change_ui:
		fail("cancel chord opened the line prompt")
		return
	sim.step(0x48, 8, 0, 0)   # release C, A held: cancelled, wind-up ends
	if sim.puck_carrier != u.slot or sim.shot_in_flight or sim.pass_target != -1:
		fail("cancelled shot executed something")
		return
	if u.anim != Anim.GLIDE:
		fail("cancel left the wind-up pose (anim %d)" % u.anim)
		return
	if sim.teams[0].current_line != line0 or sim.puck.vz != 0:
		fail("cancel touched lines/dump")
		return
	sim.step(8, 8, 0, 0)      # release A: nothing may revive
	if sim.puck_carrier != u.slot or sim.shot_in_flight or sim.pass_target != -1 \
			or sim.teams[0].line_change_ui or sim.teams[0].current_line != line0:
		fail("A release after cancel did something")
		return
	print("bc cancel: shot cancelled, A release inert")

## 11: B, A while held, release B while A held: cancelled; later A release: nothing
func _bc_cancel_pass() -> void:
	var sim := _bc_sim()
	var u := _bc_give(sim, 0, -100)
	if u.line_slot <= 0:
		return
	var line0 := sim.teams[0].current_line
	sim.step(0x18, 8, 0, 0)
	sim.step(0x58, 8, 0, 0)
	if sim.teams[0].line_change_ui:
		fail("cancel chord opened the line prompt")
		return
	sim.step(0x48, 8, 0, 0)
	if sim.puck_carrier != u.slot or sim.shot_in_flight or sim.pass_target != -1:
		fail("cancelled pass executed something")
		return
	if sim.teams[0].current_line != line0 or sim.puck.vz != 0:
		fail("cancel touched lines/dump")
		return
	sim.step(8, 8, 0, 0)
	if sim.puck_carrier != u.slot or sim.shot_in_flight or sim.pass_target != -1:
		fail("A release after cancel did something")
		return
	print("bc cancel: pass cancelled, A release inert")

## 12+13: cancellation with B+C involved, both press orders; never the other action
func _bc_cancel_chord() -> void:
	for seq in [[[0x18, 0x38, 0x78, 0x68, 0x48], "B,C"], [[0x28, 0x38, 0x78, 0x58, 0x48], "C,B"]]:
		var sim := _bc_sim()
		var u := _bc_give(sim, 0, 100)
		if u.line_slot <= 0:
			return
		var line0 := sim.teams[0].current_line
		var steps: Array = seq[0]
		for i in steps.size():
			sim.step(steps[i], 8, 0, 0)
			if sim.puck_carrier != u.slot or sim.shot_in_flight or sim.pass_target != -1:
				fail("chord cancel %s fired at step %d" % [seq[1], i])
				return
			if sim.teams[0].line_change_ui or sim.teams[0].current_line != line0:
				fail("chord cancel %s touched lines at step %d" % [seq[1], i])
				return
		sim.step(8, 8, 0, 0)   # release A last: still nothing
		if sim.puck_carrier != u.slot or sim.shot_in_flight or sim.pass_target != -1:
			fail("chord cancel %s fired on A release" % seq[1])
			return
	print("bc cancel: B+C chords die quietly in both orders")

## 14: A short tap still dumps with the feature on (no B/C involved)
func _bc_dump_kept() -> void:
	var sim := _bc_sim()
	var u := _bc_give(sim, 0, -150)
	if u.line_slot <= 0:
		return
	var line0 := sim.teams[0].current_line
	sim.step(0x48, 8, 0, 0)
	if not sim.teams[0].line_change_ui:
		fail("A press did not open the prompt")
		return
	sim.step(8, 8, 0, 0)
	if sim.puck_carrier != -1 or sim.puck.vz <= 0 or sim.teams[0].current_line != line0:
		fail("A tap did not dump cleanly")
		return
	print("bc A tap: prompt then dump, lines kept")

## 15: an A hold still uses line change with the feature on
func _bc_line_kept() -> void:
	var sim := _bc_sim()
	var u := _bc_give(sim, 0, -150)
	if u.line_slot <= 0:
		return
	var line0 := sim.teams[0].current_line
	_dump_hold(sim, Sim.DUMP_HOLD)
	_dump_release(sim)
	if sim.puck_carrier != u.slot or sim.puck.vz != 0:
		fail("A hold dumped under the feature")
		return
	if sim.teams[0].current_line == line0:
		fail("A hold did not select a line under the feature")
		return
	print("bc A hold: line selected, no dump")

## 16: an A tap during a pending gesture latches cancellation (sticky)
func _bc_cancel_clean() -> void:
	var sim := _bc_sim()
	var u := _bc_give(sim, 0, -100)
	if u.line_slot <= 0:
		return
	sim.step(0x18, 8, 0, 0)   # B pending
	sim.step(0x58, 8, 0, 0)   # A press latches cancel (prompt suppressed)
	sim.step(0x18, 8, 0, 0)   # A release: dead chord, nothing (sticky, not revived)
	if sim.puck_carrier != u.slot or sim.shot_in_flight or sim.pass_target != -1:
		fail("A tap revived the gesture")
		return
	if sim.teams[0].line_change_ui:
		fail("A tap opened the prompt mid-gesture")
		return
	sim.step(8, 8, 0, 0)      # B release: still nothing (cancelled at the A press)
	if sim.puck_carrier != u.slot or sim.shot_in_flight or sim.pass_target != -1 \
			or sim.teams[0].line_change_ui:
		fail("cancelled gesture fired on B release")
		return
	print("bc sticky cancel: A tap kills the gesture outright")

## 17: A pressed first keeps deterministic legacy-compatible behavior
func _bc_a_first() -> void:
	# lines off: A press opens nothing, so B arming with A held cancels at release
	var sim := _bc_sim(false, false)
	var u := _bc_give(sim, 0, 100)
	if u.line_slot <= 0:
		return
	sim.step(0x48, 8, 0, 0)
	sim.step(0x48, 8, 0, 0)
	if sim.teams[0].line_change_ui:
		fail("A press should open nothing with lines off")
		return
	sim.step(0x58, 8, 0, 0)   # B joins the held A: pending arms
	sim.step(0x48, 8, 0, 0)   # release B, A held: cancelled, no legacy prompt effects
	if sim.puck_carrier != u.slot or sim.shot_in_flight or sim.pass_target != -1:
		fail("A-first chord executed something")
		return
	if sim.teams[0].line_change_ui or sim.puck.vz != 0:
		fail("A-first chord touched lines/dump")
		return
	sim.step(8, 8, 0, 0)      # release A: nothing (no arm ever happened)
	if sim.puck_carrier != u.slot or sim.teams[0].line_change_ui or sim.puck.vz != 0:
		fail("A release after A-first chord did something")
		return
	# lines on: A press opens the prompt, which captures B/C until A resolves
	sim = _bc_sim(false, true)
	u = _bc_give(sim, 0, 100)
	if u.line_slot <= 0:
		return
	sim.step(0x48, 8, 0, 0)
	if not sim.teams[0].line_change_ui:
		fail("A press did not open the prompt")
		return
	sim.step(0x58, 8, 0, 0)   # B press inside the prompt: ignored
	sim.step(0x48, 8, 0, 0)   # B release inside the prompt: ignored
	if sim.teams[0].line_change_ui == false or sim.puck_carrier != u.slot:
		fail("B disturbed the open prompt")
		return
	if sim.shot_in_flight or sim.pass_target != -1:
		fail("B fired through the open prompt")
		return
	sim.step(8, 8, 0, 0)      # short A release: legacy dump, never a pass/shot
	if sim.puck_carrier != -1 or sim.shot_in_flight or sim.pass_target != -1:
		fail("A-first release did not dump cleanly")
		return
	print("bc A-first: deterministic both with lines off and on")

## 18: no turning or skating during wind-up; direction aims only. Facing UP,
## hold C+RIGHT: facing stays UP, the skater never drifts, pending_dir aims
## RIGHT; cancellation then restores the neutral pose and normal skating.
func _bc_skate_cancel() -> void:
	var sim := _bc_sim()
	var u := _bc_give(sim, 0, 100)
	if u.line_slot <= 0:
		return
	u.facing = 0
	u.vx = 0
	u.vy = 0
	var x0 := u.xi
	var y0 := u.yi
	sim.step(0x28, 8, 0, 0)   # C press arms (no direction)
	for i in 15:
		sim.step(0x22, 8, 0, 0)   # C + RIGHT: aims, must not skate or turn
		if sim.puck_carrier != u.slot or not sim.bc_active[0]:
			fail("wind-up aim lost the puck/pending at step %d" % i)
			return
		if u.facing != 0:
			fail("wind-up turned the carrier (facing %d)" % u.facing)
			return
		if u.xi != x0 or u.yi != y0:
			fail("wind-up moved the carrier (%d,%d)" % [u.xi - x0, u.yi - y0])
			return
	if sim.pending_dir != 2:
		fail("wind-up did not aim RIGHT (pending_dir %d)" % sim.pending_dir)
		return
	if u.anim != Anim.SHOT_FOREHAND and u.anim != Anim.SHOT_BACKHAND:
		fail("wind-up pose lost while aiming (anim %d)" % u.anim)
		return
	sim.step(0x62, 8, 0, 0)        # A joins (cancel latches)
	sim.step(0x42, 8, 0, 0)        # release C (A + RIGHT held): cancelled
	if sim.puck_carrier != u.slot or sim.shot_in_flight:
		fail("aimed cancel executed something")
		return
	if u.anim == Anim.SHOT_FOREHAND or u.anim == Anim.SHOT_BACKHAND \
			or u.anim == Sim.BC_PASS_FOREHAND or u.anim == Sim.BC_PASS_BACKHAND:
		fail("aimed cancel kept a wind-up pose (anim %d)" % u.anim)
		return
	var y1 := u.yi
	for i in 10:                   # skating resumes normally after cancellation
		sim.step(0x00, 8, 0, 0)   # plain UP
	if u.yi <= y1 or sim.puck_carrier != u.slot:
		fail("skating did not resume after cancellation")
		return
	print("bc aim: no turn while winding up, clean after cancel")

## shot aiming: a carrier gliding UP holds C+RIGHT. Facing stays UP and the
## glide matches an ordinary coast exactly, while the release fires RIGHT
## (puck leaves toward +x from x = 0).
func _bc_aim_shot() -> void:
	var sim := _bc_sim()
	var u := _bc_give(sim, 0, 100)
	if u.line_slot <= 0:
		return
	u.facing = 0
	u.vx = 0
	u.vy = 2000   # gliding forward while winding up
	sim.puck.set_pos(0, 100)
	sim.puck_carrier = u.slot
	var sim2 := _bc_sim()   # same glide, never winding up
	var u2 := _bc_give(sim2, 0, 100)
	if u2.line_slot <= 0:
		return
	u2.facing = 0
	u2.vx = 0
	u2.vy = 2000
	sim2.puck.set_pos(0, 100)
	sim2.puck_carrier = u2.slot
	sim.step(0x28, 8, 0, 0)   # arm (no direction)
	sim2.step(8, 8, 0, 0)     # align: ordinary coast step
	var x0 := u.xi
	for i in 20:
		_bc_pin(sim, u.slot)
		_bc_pin(sim2, u2.slot)
		sim.step(0x22, 8, 0, 0)   # C + RIGHT: aim only
		sim2.step(8, 8, 0, 0)     # ordinary coast
		if sim.puck_carrier != u.slot or not sim.bc_active[0]:
			fail("aim glide lost the puck/pending at step %d" % i)
			return
		if u.facing != 0 or u.xi != x0:
			fail("aim glide turned/drifted (facing %d, dx %d)" % [u.facing, u.xi - x0])
			return
	if sim.pending_dir != 2:
		fail("aim glide did not aim RIGHT (pending_dir %d)" % sim.pending_dir)
		return
	if u.yi != u2.yi or u.vy != u2.vy:
		fail("aim glide %d/v%d vs coast %d/v%d" % [u.yi, u.vy, u2.yi, u2.vy])
		return
	sim.step(8, 8, 0, 0)      # release C: the aimed shot fires
	if not sim.shot_in_flight or sim.last_shooter != u.slot:
		fail("aimed shot did not fire on release")
		return
	if sim.puck.vx <= 0:
		fail("aimed shot did not go RIGHT (vx %d)" % sim.puck.vx)
		return
	print("bc aim: C+RIGHT glides like a coast, shoots RIGHT")

## pass aiming: a carrier facing UP holds B+RIGHT with a mate to the right.
## No turn or drift; the release passes to the right-hand mate.
func _bc_aim_pass() -> void:
	var sim := _bc_sim()
	var u := _bc_give(sim, 0, -100)
	if u.line_slot <= 0:
		return
	var mate := sim.entities[3 if u.slot != 3 else 2]
	mate.set_pos(60, -100)
	mate.vx = 0
	mate.vy = 0
	u.facing = 0
	u.vx = 0
	u.vy = 0
	var x0 := u.xi
	var y0 := u.yi
	sim.step(0x18, 8, 0, 0)   # B press arms (no direction)
	for i in 10:
		_bc_pin(sim, u.slot)
		mate.set_pos(60, -100)
		mate.vx = 0
		mate.vy = 0
		sim.step(0x12, 8, 0, 0)   # B + RIGHT: aim only
		if sim.puck_carrier != u.slot or not sim.bc_active[0]:
			fail("pass aim lost the puck/pending at step %d" % i)
			return
		if u.facing != 0 or u.xi != x0 or u.yi != y0:
			fail("pass aim turned/moved (facing %d, d %d,%d)" % [u.facing, u.xi - x0, u.yi - y0])
			return
	if sim.pending_dir != 2:
		fail("pass aim did not aim RIGHT (pending_dir %d)" % sim.pending_dir)
		return
	sim.step(8, 8, 0, 0)      # release B: the pass launches right
	if sim.puck_carrier == u.slot or sim.pass_target != mate.slot:
		fail("aimed pass did not reach the right-hand mate")
		return
	print("bc aim: B+RIGHT holds still, passes RIGHT")

## Held wind-up pause/resume: the shot climbs naturally to its stick-back apex
## (anim_pos 0x6, the turnaround of the 99..96..100 slapshot sequence) and pauses
## there while C is held, however long; the pass climbs to its middle frame (pos 2
## of the 3-frame 99/100/101 motion) and pauses. Release resumes into a clean
## follow-through (shot) or the rest of the pass, exactly once.
func _bc_anim_freeze() -> void:
	# shot: climbs 0 -> 6 over ~20 steps, then holds 6 indefinitely
	var sim := _bc_sim()
	var u := _bc_give(sim, 0, 100)
	if u.line_slot <= 0:
		return
	sim.step(0x28, 8, 0, 0)
	var climbed := false
	for i in 20:
		sim.step(0x28, 8, 0, 0)
		if u.anim_pos >= Sim.BC_SHOT_HOLD:
			climbed = true
		if sim.puck_carrier != u.slot or not sim.bc_active[0]:
			fail("climb lost the puck/pending at step %d" % i)
			return
	if not climbed:
		fail("wind-up never reached the apex (pos %d)" % u.anim_pos)
		return
	for i in 40:   # well past the legacy ~35-step auto-release: still paused
		sim.step(0x28, 8, 0, 0)
		if u.anim_pos != Sim.BC_SHOT_HOLD or sim.puck_carrier != u.slot:
			fail("held wind-up moved/fired at step %d (pos %d)" % [i, u.anim_pos])
			return
		if not sim.bc_active[0] or sim.shot_in_flight:
			fail("held wind-up fired early at step %d" % i)
			return
	# pass: climbs to the middle frame, then holds it just as long
	sim = _bc_sim()
	u = _bc_give(sim, 0, -100)
	if u.line_slot <= 0:
		return
	_bc_mate(sim, u, 0, -100)
	sim.step(0x18, 8, 0, 0)
	for i in 30:
		sim.step(0x18, 8, 0, 0)
		if u.anim_pos != Sim.BC_PASS_HOLD and i >= 10:
			fail("held pass left the middle frame (pos %d at %d)" % [u.anim_pos, i])
			return
		if sim.puck_carrier != u.slot or sim.pass_target != -1:
			fail("held pass fired early at step %d" % i)
			return
	if u.anim != Sim.BC_PASS_FOREHAND and u.anim != Sim.BC_PASS_BACKHAND:
		fail("held pass lost its art (anim %d)" % u.anim)
		return
	print("bc freeze: shot holds 0x6, pass holds middle frame")

## held poses are distinct: pass art is neither skate nor shot art
func _bc_pose_kinds() -> void:
	var sim := _bc_sim()
	var u := _bc_give(sim, 0, -100)
	if u.line_slot <= 0:
		return
	_bc_mate(sim, u, 0, -100)
	sim.step(0x18, 8, 0, 0)
	for i in 12:
		sim.step(0x18, 8, 0, 0)
	var pa := u.anim
	if pa != Sim.BC_PASS_FOREHAND and pa != Sim.BC_PASS_BACKHAND:
		fail("held pass pose wrong (anim %d)" % pa)
		return
	if pa == Anim.SHOT_FOREHAND or pa == Anim.SHOT_BACKHAND or pa == Anim.GLIDE \
			or pa == 0x2a1:
		fail("held pass mimics shot/skate art")
		return
	sim = _bc_sim()
	u = _bc_give(sim, 0, 100)
	if u.line_slot <= 0:
		return
	sim.step(0x28, 8, 0, 0)
	for i in 25:
		sim.step(0x28, 8, 0, 0)
	var sa := u.anim
	if sa != Anim.SHOT_FOREHAND and sa != Anim.SHOT_BACKHAND:
		fail("held shot pose wrong (anim %d)" % sa)
		return
	if sa == pa:
		fail("held pass and shot share an art")
		return
	print("bc poses: pass %d vs shot %d, both distinct" % [pa, sa])

## chord holds keep the C-dominant pose; its release keeps the B (pass) pose
func _bc_chord_pose() -> void:
	var sim := _bc_sim()
	var u := _bc_give(sim, 0, 100)
	if u.line_slot <= 0:
		return
	_bc_mate(sim, u, 0, 100)
	sim.step(0x18, 8, 0, 0)
	sim.step(0x38, 8, 0, 0)
	for i in 20:
		sim.step(0x38, 8, 0, 0)
		if u.anim != Anim.SHOT_FOREHAND and u.anim != Anim.SHOT_BACKHAND:
			fail("chord lost the shot pose at step %d (anim %d)" % [i, u.anim])
			return
		if sim.puck_carrier != u.slot:
			fail("chord fired early at step %d" % i)
			return
	sim.step(0x18, 8, 0, 0)   # release C, B held: pass pose takes over, nothing fires
	if u.anim != Sim.BC_PASS_FOREHAND and u.anim != Sim.BC_PASS_BACKHAND:
		fail("chord handoff missed the pass pose (anim %d)" % u.anim)
		return
	if sim.puck_carrier != u.slot or sim.shot_in_flight or sim.pass_target != -1:
		fail("chord handoff fired early")
		return
	sim.step(8, 8, 0, 0)      # final B release: the pass launches from its pose
	if sim.pass_target < 0 or sim.puck_carrier == u.slot:
		fail("chord pass did not launch")
		return
	print("bc chord pose: shot held, pass handed off, pass fired")

## releases complete their animations exactly once (busy follow-through, receiver take)
func _bc_release_completes() -> void:
	var sim := _bc_sim()
	var u := _bc_give(sim, 0, 100)
	if u.line_slot <= 0:
		return
	sim.step(0x28, 8, 0, 0)
	for i in 20:
		sim.step(0x28, 8, 0, 0)
	sim.step(8, 8, 0, 0)
	if not sim.shot_in_flight or (u.flags & Entity.F_BUSY) == 0:
		fail("shot release missed (busy follow-through)")
		return
	var contact := u.frame
	for i in 6:
		sim.step(8, 8, 0, 0)
		if u.frame != contact:
			break
	if u.frame == contact:
		fail("shot animation stuck at the release frame")
		return
	for i in 30:
		sim.step(8, 8, 0, 0)
		if (u.flags & Entity.F_BUSY) == 0:
			break
	if (u.flags & Entity.F_BUSY) != 0:
		fail("shot follow-through never finished")
		return
	if sim.last_shooter != u.slot:
		fail("shot bookkeeping changed mid-flight")
		return
	sim = _bc_sim()
	u = _bc_give(sim, 0, -100)
	if u.line_slot <= 0:
		return
	var mate := _bc_mate(sim, u, 0, -100)
	sim.step(0x18, 8, 0, 0)
	for i in 10:
		sim.step(0x18, 8, 0, 0)
	sim.step(8, 8, 0, 0)
	if sim.pass_target != mate.slot:
		fail("pass release missed its receiver")
		return
	var took := false
	for i in 300:
		sim.step(8, 8, 0, 0)
		if sim.puck_carrier == mate.slot:
			took = true
			break
	if not took:
		fail("pass never completed to the receiver")
		return
	print("bc releases complete: shot follow-through, pass reception")

## cancelling from a frozen hold ends the pose cleanly with no late fire
func _bc_cancel_frozen() -> void:
	var sim := _bc_sim()
	var u := _bc_give(sim, 0, 100)
	if u.line_slot <= 0:
		return
	sim.step(0x28, 8, 0, 0)
	for i in 25:
		sim.step(0x28, 8, 0, 0)
	if u.anim_pos != Sim.BC_SHOT_HOLD:
		fail("setup did not freeze at the apex (pos %d)" % u.anim_pos)
		return
	sim.step(0x68, 8, 0, 0)   # A joins the frozen hold
	sim.step(0x48, 8, 0, 0)   # release C under A: cancelled
	if u.anim != Anim.GLIDE or u.anim_pos != 0:
		fail("frozen cancel kept pose (anim %d pos %d)" % [u.anim, u.anim_pos])
		return
	if sim.puck_carrier != u.slot or sim.shot_in_flight:
		fail("frozen cancel fired")
		return
	for i in 10:
		sim.step(8, 8, 0, 0)
	if sim.puck_carrier != u.slot or sim.shot_in_flight or sim.bc_active[0]:
		fail("frozen cancel fired late")
		return
	print("bc cancel frozen: pose ends at neutral, stays quiet")

## 20: loss of possession, control change, and stoppages clear pending state safely
func _bc_interruptions() -> void:
	# losing the puck mid-gesture: release fires nothing, state goes quiet
	var sim := _bc_sim()
	var u := _bc_give(sim, 0, -100)
	if u.line_slot <= 0:
		return
	sim.step(0x18, 8, 0, 0)
	sim.puck_carrier = -1
	sim.puck.set_pos(150, 250)
	sim.puck.vx = 0
	sim.puck.vy = 0
	sim.puck.vz = 0
	sim.step(8, 8, 0, 0)
	sim.step(0x18, 8, 0, 0)
	sim.step(8, 8, 0, 0)
	if sim.bc_active[0] or sim.puck.vx != 0 or sim.puck.vy != 0 or sim.puck.vz != 0:
		fail("possession loss left a live gesture")
		return
	if u.anim == Anim.SHOT_FOREHAND or u.anim == Anim.SHOT_BACKHAND:
		fail("possession loss left the wind-up pose")
		return
	if u.anim == Sim.BC_PASS_FOREHAND or u.anim == Sim.BC_PASS_BACKHAND:
		fail("possession loss left the pass pose")
		return
	# control change mid-gesture: no delayed dump/line change from the old gesture
	sim = _bc_sim()
	u = _bc_give(sim, 0, -100)
	if u.line_slot <= 0:
		return
	var line0 := sim.teams[0].current_line
	sim.step(0x18, 8, 0, 0)
	var other := 3 if u.slot != 3 else 2
	sim.entities[u.slot].flags &= ~Entity.F_USER
	sim.entities[other].flags |= Entity.F_USER
	sim.user1_slot = other
	sim.step(8, 8, 0, 0)
	if sim.bc_active[0]:
		fail("control change left a live gesture")
		return
	if sim.teams[0].line_change_ui or sim.teams[0].current_line != line0:
		fail("control change touched lines")
		return
	if sim.puck.vz >= 0x1000:
		fail("control change lobbed the puck")
		return
	# stoppage mid-gesture: release fires nothing; later taps work fresh
	sim = _bc_sim()
	u = _bc_give(sim, 0, -100)
	if u.line_slot <= 0:
		return
	sim.step(0x18, 8, 0, 0)
	sim.play_stopped = true
	sim.step(8, 8, 0, 0)
	sim.step(8, 8, 0, 0)
	if sim.bc_active[0] or sim.puck_carrier != u.slot:
		fail("stoppage left a live gesture or lost the puck")
		return
	if u.anim == Anim.SHOT_FOREHAND or u.anim == Anim.SHOT_BACKHAND:
		fail("stoppage left the wind-up pose")
		return
	sim.play_stopped = false
	sim.step(0x18, 8, 0, 0)
	sim.step(8, 8, 0, 0)
	if sim.puck_carrier == u.slot:
		fail("post-stoppage tap did not pass")
		return
	print("bc interruptions: loss, control change, stoppage all quiet")

## 21: with the feature disabled, legacy B/C/A behavior is preserved exactly
func _bc_disabled() -> void:
	var sim := Sim.new()
	sim.opt_manual_goalie = [false, false]
	sim.opt_shot_hesitation = [false, false]
	sim.opt_pass_hesitation = [false, false]
	run_until_play(sim, 1200)
	var u := _bc_give(sim, 0, -100)
	if u.line_slot <= 0:
		return
	sim.step(0x18, 8, 0, 0)   # legacy B press arms the pass immediately
	if not sim.action_pass:
		fail("legacy B press did not arm")
		return
	sim.step(8, 8, 0, 0)
	if sim.puck_carrier == u.slot:
		fail("legacy B release did not pass")
		return
	sim = Sim.new()
	sim.opt_manual_goalie = [false, false]
	sim.opt_shot_hesitation = [false, false]
	sim.opt_pass_hesitation = [false, false]
	run_until_play(sim, 1200)
	u = _bc_give(sim, 0, 100)
	if u.line_slot <= 0:
		return
	sim.step(0x28, 8, 0, 0)   # legacy C press winds up
	if not sim.action_shot:
		fail("legacy C press did not start the shot")
		return
	var fired := false         # legacy auto-fires while held at frame 0xe
	for i in 60:
		sim.step(0x28, 8, 0, 0)
		if sim.shot_in_flight:
			fired = true
			break
	if not fired:
		fail("legacy C hold never auto-released")
		return
	sim = Sim.new()
	sim.opt_manual_goalie = [false, false]
	sim.opt_shot_hesitation = [false, false]
	sim.opt_pass_hesitation = [false, false]
	run_until_play(sim, 1200)
	u = _bc_give(sim, 0, -150)
	if u.line_slot <= 0:
		return
	sim.step(0x48, 8, 0, 0)   # legacy A press opens the prompt at once
	if not sim.teams[0].line_change_ui:
		fail("legacy A press did not open the prompt")
		return
	print("bc disabled: legacy B/C/A timing intact")

## 22a: goalie B/C behavior is unchanged with the feature on (legacy paths)
func _bc_goalie_kept() -> void:
	var sim := _dump_sim()
	var g := _dump_goalie_give(sim, 0, -200, 0)
	if g.line_slot != 0:
		return
	sim.opt_shot_hesitation = [true, true]
	sim.opt_pass_hesitation = [true, true]
	_dump_calm(sim, g)
	var gs: int = g.slot
	sim.step(0x18, 8, 0, 0)   # goalie B tap: the clear launches with handoff
	sim.step(8, 8, 0, 0)
	if sim.puck_carrier == gs:
		fail("goalie clear never launched")
		return
	if sim.user1_slot == gs:
		fail("goalie clear left control on the empty net")
		return
	sim = _dump_sim()
	g = _dump_goalie_give(sim, 0, -200, 0)
	if g.line_slot != 0:
		return
	sim.opt_shot_hesitation = [true, true]
	sim.opt_pass_hesitation = [true, true]
	_dump_calm(sim, g)
	sim.step(0x28, 8, 0, 0)   # goalie C: skates, never shoots or prompts
	if sim.action_shot or sim.teams[0].line_change_ui or sim.puck_carrier != g.slot:
		fail("goalie C with puck misbehaved")
		return
	print("bc goalie: clear and C-safe under the feature")

## Held B/C wind-ups never skate: directional input only aims (pending_dir),
## the carrier holds facing and glides on the existing friction. With no input
## a pending gesture coasts exactly like ordinary skating; with input held the
## glide is still identical to the coast. Paired design throughout, comparing
## real position/velocity changes. Restores are compared the same way.
func bc_windup_speed_tests() -> void:
	_bc_speed_hold_c()
	_bc_speed_hold_b()
	_bc_speed_chord()
	_bc_speed_partial()
	_bc_speed_coast()
	_bc_speed_cruise()
	_bc_speed_static()
	_bc_speed_release()
	_bc_speed_cancel()
	_bc_speed_plain()
	_bc_speed_disabled()

## pin every skater except keep in the far corner (deterministic open ice, no AI contact)
func _bc_pin(sim: Sim, keep: int) -> void:
	for k in 12:
		if k == keep:
			continue
		sim.entities[k].set_pos(-150 if k % 2 == 0 else 150, 244)
		sim.entities[k].vx = 0
		sim.entities[k].vy = 0

## skate RIGHT n steps from a stop; returns the signed x distance. Other skaters stay
## pinned so AI contact can never disturb the pure physics measurement
func _bc_skate_dist(sim: Sim, u: Entity, ctl: int, n: int) -> int:
	u.set_pos(0, 0)
	u.vx = 0
	u.vy = 0
	u.facing = 2
	sim.puck.set_pos(0, 0)
	sim.puck.vx = 0
	sim.puck.vy = 0
	sim.puck.vz = 0
	sim.puck_carrier = u.slot
	sim.pass_target = -1
	var x0 := u.xi
	for i in n:
		_bc_pin(sim, u.slot)
		sim.step(ctl, 8, 0, 0)
	return u.xi - x0

## 1: C wind-up with direction held never skates, but still aims and fires
func _bc_speed_hold_c() -> void:
	var sim := _bc_sim()
	var u := _bc_give(sim, 0, 0)
	if u.line_slot <= 0:
		return
	sim.step(0x28, 8, 0, 0)   # C press arms the wind-up
	var slow := _bc_skate_dist(sim, u, 0x22, 30)
	if sim.puck_carrier != u.slot or not sim.bc_active[0]:
		fail("C hold lost the puck/pending")
		return
	if slow != 0:
		fail("C wind-up skated %d" % slow)
		return
	if sim.pending_dir != 2:
		fail("C hold did not aim RIGHT (pending_dir %d)" % sim.pending_dir)
		return
	sim.step(8, 8, 0, 0)      # release fires the aimed shot
	if not sim.shot_in_flight or sim.last_shooter != u.slot:
		fail("held C did not shoot on release")
		return
	print("bc speed C: held still, aimed, then shot")

## 2: B wind-up likewise, and the pending pass still fires on release
func _bc_speed_hold_b() -> void:
	var sim := _bc_sim()
	var u := _bc_give(sim, 0, 0)
	if u.line_slot <= 0:
		return
	sim.step(0x18, 8, 0, 0)
	var slow := _bc_skate_dist(sim, u, 0x12, 30)
	if sim.puck_carrier != u.slot or not sim.bc_active[0]:
		fail("B hold lost the puck/pending")
		return
	if slow != 0:
		fail("B wind-up skated %d" % slow)
		return
	sim.step(8, 8, 0, 0)
	if sim.puck_carrier == u.slot:
		fail("held B did not pass on release")
		return
	print("bc speed B: held still, then fired")

## 3: B+C chord holds still too
func _bc_speed_chord() -> void:
	var sim := _bc_sim()
	var u := _bc_give(sim, 0, 0)
	if u.line_slot <= 0:
		return
	sim.step(0x18, 8, 0, 0)
	sim.step(0x38, 8, 0, 0)
	var slow := _bc_skate_dist(sim, u, 0x32, 30)
	if sim.puck_carrier != u.slot or not sim.bc_active[0]:
		fail("chord hold lost the puck/pending")
		return
	if slow != 0:
		fail("chord skated %d" % slow)
		return
	print("bc speed chord: held still")

## 4: releasing one button while the other stays held stays still
func _bc_speed_partial() -> void:
	var sim := _bc_sim()
	var u := _bc_give(sim, 0, 0)
	if u.line_slot <= 0:
		return
	sim.step(0x18, 8, 0, 0)
	sim.step(0x38, 8, 0, 0)
	for i in 10:   # both held a while (still, covered above)
		sim.step(0x32, 8, 0, 0)
	sim.step(0x22, 8, 0, 0)   # release B, C held: no execution by itself
	if sim.puck_carrier != u.slot or sim.shot_in_flight:
		fail("partial release fired early")
		return
	var slow := _bc_skate_dist(sim, u, 0x22, 20)
	if sim.puck_carrier != u.slot or not sim.bc_active[0]:
		fail("partial hold lost the puck/pending")
		return
	if slow != 0:
		fail("partial hold skated %d" % slow)
		return
	sim.step(8, 8, 0, 0)      # final C release still shoots (candidate tracked)
	if not sim.shot_in_flight:
		fail("partial hold did not shoot on final release")
		return
	print("bc speed partial: held still, then shot")

## cruise: a wind-up with no directional input coasts exactly like ordinary
## skating (B and C alike). Paired sims skate the same 60-step RIGHT cruise,
## then one coasts plain and the other coasts winding up; displacement and
## velocity decay must match within integer tolerance.
func _bc_speed_coast() -> void:
	for tc in [[0x28, "C"], [0x18, "B"]]:
		var sim := _bc_sim()
		var u := _bc_give(sim, -100, 0)
		if u.line_slot <= 0:
			return
		u.facing = 2
		for i in 60:
			_bc_pin(sim, u.slot)
			sim.step(0x02, 8, 0, 0)
		if sim.puck_carrier != u.slot:
			fail("coast setup lost the puck (%s)" % tc[1])
			return
		sim.step(int(tc[0]), 8, 0, 0)   # arm the wind-up (no direction: no accel)
		var hold := 0x28 if tc[1] == "C" else 0x18   # button held, no direction
		var x0 := u.xi
		var v0 := u.vx
		for i in 60:
			_bc_pin(sim, u.slot)
			sim.step(hold, 8, 0, 0)   # wind-up, no directional input
			if sim.puck_carrier != u.slot or not sim.bc_active[0]:
				fail("coast %s lost the puck/pending" % tc[1])
				return
		var sim2 := _bc_sim()   # same cruise window, never winding up
		var u2 := _bc_give(sim2, -100, 0)
		if u2.line_slot <= 0:
			return
		u2.facing = 2
		for i in 60:
			_bc_pin(sim2, u2.slot)
			sim2.step(0x02, 8, 0, 0)
		sim2.step(8, 8, 0, 0)   # align with the arming step above (also no input)
		var x1 := u2.xi
		var w0 := u2.vx
		for i in 60:
			_bc_pin(sim2, u2.slot)
			sim2.step(8, 8, 0, 0)
		if absi(v0 - w0) > 2:
			fail("coast %s starts differ (%d vs %d)" % [tc[1], v0, w0])
			return
		if absi((u.xi - x0) - (u2.xi - x1)) > 2 or absi(u.vx - u2.vx) > 2:
			fail("coast %s wind-up dist %d v %d vs plain dist %d v %d" % [tc[1], u.xi - x0, u.vx, u2.xi - x1, u2.vx])
			return
	print("bc speed coast: B and C glide exactly like ordinary coasting")

## cruise + direction: holding RIGHT during a wind-up from full speed moves
## exactly like coasting (B and C alike) — the input aims only — and clearly
## less than plain skating, while momentum bleeds at the ordinary rate.
func _bc_speed_cruise() -> void:
	for tc in [[0x28, 0x22, "C"], [0x18, 0x12, "B"]]:
		var sim := _bc_sim()
		var u := _bc_give(sim, -100, 0)
		if u.line_slot <= 0:
			return
		u.facing = 2
		for i in 60:   # skate up to cruise, plain
			_bc_pin(sim, u.slot)
			sim.step(0x02, 8, 0, 0)
		if sim.puck_carrier != u.slot:
			fail("cruise setup lost the puck (%s)" % tc[2])
			return
		var x0 := u.xi
		var v0 := u.vx
		sim.step(int(tc[0]), 8, 0, 0)
		for i in 60:   # hold the wind-up with direction at speed
			_bc_pin(sim, u.slot)
			sim.step(int(tc[1]), 8, 0, 0)
			if sim.puck_carrier != u.slot or not sim.bc_active[0]:
				fail("cruise %s lost the puck/pending" % tc[2])
				return
		var held := u.xi - x0
		var sim2 := _bc_sim()   # same cruise window, never winding up
		var u2 := _bc_give(sim2, -100, 0)
		if u2.line_slot <= 0:
			return
		u2.facing = 2
		for i in 60:
			_bc_pin(sim2, u2.slot)
			sim2.step(0x02, 8, 0, 0)
		var x1 := u2.xi
		for i in 60:
			_bc_pin(sim2, u2.slot)
			sim2.step(0x02, 8, 0, 0)
		var plain := u2.xi - x1
		var sim3 := _bc_sim()   # same cruise window, ordinary coast
		var u3 := _bc_give(sim3, -100, 0)
		if u3.line_slot <= 0:
			return
		u3.facing = 2
		for i in 60:
			_bc_pin(sim3, u3.slot)
			sim3.step(0x02, 8, 0, 0)
		sim3.step(8, 8, 0, 0)
		var x2 := u3.xi
		for i in 60:
			_bc_pin(sim3, u3.slot)
			sim3.step(8, 8, 0, 0)
		var coast := u3.xi - x2
		if absi(held - coast) > 2:
			fail("cruise %s held %d vs coast %d" % [tc[2], held, coast])
			return
		if held + 10 > plain:
			fail("cruise %s pace %d vs plain %d" % [tc[2], held, plain])
			return
		if u.vx >= v0 / 2:
			fail("cruise %s never bled speed (%d vs %d)" % [tc[2], u.vx, v0])
			return
	print("bc speed cruise: held input coasts, B and C alike")

## static: a sustained directional hold from a stop never moves the carrier,
## and a nearly stationary wind-up with no input stays put (never boosted).
func _bc_speed_static() -> void:
	for tc in [[0x22, "C"], [0x12, "B"]]:
		var sim := _bc_sim()
		var u := _bc_give(sim, 0, 0)
		if u.line_slot <= 0:
			return
		sim.step(0x28 if tc[1] == "C" else 0x18, 8, 0, 0)
		u.set_pos(0, 0)
		u.vx = 0
		u.vy = 0
		u.facing = 2
		sim.puck.set_pos(0, 0)
		sim.puck_carrier = u.slot
		var sx0 := u.xi
		for i in 60:
			_bc_pin(sim, u.slot)
			sim.step(int(tc[0]), 8, 0, 0)
			if sim.puck_carrier != u.slot or not sim.bc_active[0]:
				fail("static %s lost the puck/pending" % tc[1])
				return
		if u.xi != sx0 or u.vx != 0 or u.vy != 0:
			fail("static %s moved (%d, v %d,%d)" % [tc[1], u.xi - sx0, u.vx, u.vy])
			return
	# nearly stationary, no input: the wind-up never lifts the skater
	var sim3 := _bc_sim()
	var u3 := _bc_give(sim3, 0, 0)
	if u3.line_slot <= 0:
		return
	u3.vx = 30
	u3.vy = 0
	sim3.puck.set_pos(0, 0)
	sim3.puck_carrier = u3.slot
	var tx0 := u3.xi
	sim3.step(0x28, 8, 0, 0)
	for i in 10:
		_bc_pin(sim3, u3.slot)
		sim3.step(0x28, 8, 0, 0)   # C held, no direction: pending, no input
	if sim3.puck_carrier != u3.slot or not sim3.bc_active[0]:
		fail("static still-hold lost the puck/pending")
		return
	if absi(u3.vx) > 30 or absi(u3.xi - tx0) > 2:
		fail("static hold lifted a stationary skater (v %d, moved %d)" % [u3.vx, u3.xi - tx0])
		return
	print("bc speed static: holds never move, still skaters stay still")

## 5: final release restores normal movement once play settles
func _bc_speed_release() -> void:
	var sim := _bc_sim()
	var u := _bc_give(sim, 0, 0)
	if u.line_slot <= 0:
		return
	var plain := _bc_skate_dist(sim, u, 0x02, 30)
	sim.step(0x28, 8, 0, 0)
	for i in 15:
		sim.step(0x22, 8, 0, 0)
	sim.step(8, 8, 0, 0)      # shot fires; follow-through keeps him busy
	if not sim.shot_in_flight:
		fail("release did not shoot")
		return
	# freeze the live shot dead: the restore measurement must not depend on
	# where the puck lands (a goal/save/out-of-play stoppage would block it)
	sim.puck.set_pos(150, 250)
	sim.puck.vx = 0
	sim.puck.vy = 0
	sim.puck.vz = 0
	for i in 60:   # let the follow-through finish and the puck go
		_bc_pin(sim, u.slot)
		sim.step(8, 8, 0, 0)
		if (u.flags & Entity.F_BUSY) == 0:
			break
	if sim.puck_carrier == u.slot:
		fail("shooter somehow kept the puck")
		return
	# same skater without the puck skates exactly like a fresh ordinary skater
	var back := _bc_plain_dist(sim, u)
	var sim2 := _bc_sim()
	var u2 := _bc_give(sim2, 0, 0)
	if u2.line_slot <= 0:
		return
	sim2.puck_carrier = -1
	sim2.puck.set_pos(150, 250)
	var ref := _bc_plain_dist(sim2, u2)
	if absi(back - ref) > 2:
		fail("post-shot pace %d vs ordinary %d" % [back, ref])
		return
	print("bc speed release: %d vs ordinary %d" % [back, ref])

## plain skating distance for a puckless skater (no possession involved)
func _bc_plain_dist(sim: Sim, u: Entity) -> int:
	sim.puck_carrier = -1
	sim.puck.set_pos(150, 250)
	sim.puck.vx = 0
	sim.puck.vy = 0
	sim.puck.vz = 0
	u.set_pos(0, 0)
	u.vx = 0
	u.vy = 0
	u.facing = 2
	var x0 := u.xi
	for i in 30:
		_bc_pin(sim, u.slot)
		sim.step(0x02, 8, 0, 0)
	return u.xi - x0

## 6: cancellation restores normal movement immediately, puck kept
func _bc_speed_cancel() -> void:
	var sim := _bc_sim()
	var u := _bc_give(sim, 0, 0)
	if u.line_slot <= 0:
		return
	var plain := _bc_skate_dist(sim, u, 0x02, 30)
	sim.step(0x28, 8, 0, 0)
	for i in 10:
		sim.step(0x22, 8, 0, 0)
	sim.step(0x62, 8, 0, 0)   # A joins: latched cancel
	sim.step(0x42, 8, 0, 0)   # release C under A: cancelled, wind-up ends
	if sim.puck_carrier != u.slot or sim.shot_in_flight:
		fail("cancel executed something")
		return
	sim.step(0x02, 8, 0, 0)   # release A too: plain skating, same input
	var back := _bc_skate_dist(sim, u, 0x02, 30)
	if sim.puck_carrier != u.slot:
		fail("cancel lost the puck")
		return
	if absi(back - plain) > 2:
		fail("post-cancel pace %d vs plain %d" % [back, plain])
		return
	print("bc speed cancel: %d vs plain %d, puck kept" % [back, plain])

## 7: ordinary skating with the feature on but nothing pending is untouched
func _bc_speed_plain() -> void:
	var sim := _bc_sim()
	var u := _bc_give(sim, 0, 0)
	if u.line_slot <= 0:
		return
	var plain := _bc_skate_dist(sim, u, 0x02, 30)
	if sim.bc_active[0]:
		fail("plain skating armed a gesture")
		return
	var sim2 := Sim.new()
	sim2.opt_manual_goalie = [false, false]
	sim2.opt_shot_hesitation = [false, false]
	sim2.opt_pass_hesitation = [false, false]
	run_until_play(sim2, 1200)
	var u2 := _bc_give(sim2, 0, 0)
	if u2.line_slot <= 0:
		return
	var ref := _bc_skate_dist(sim2, u2, 0x02, 30)
	if plain != ref:
		fail("feature-on plain pace %d vs legacy %d" % [plain, ref])
		return
	print("bc speed plain: %d identical with feature on/off" % plain)

## 8: with the feature disabled, legacy movement behavior is preserved
func _bc_speed_disabled() -> void:
	var sim := Sim.new()
	sim.opt_manual_goalie = [false, false]
	sim.opt_shot_hesitation = [false, false]
	sim.opt_pass_hesitation = [false, false]
	run_until_play(sim, 1200)
	var u := _bc_give(sim, 0, 0)
	if u.line_slot <= 0:
		return
	var x0 := u.xi   # legacy C hold winds up standing still, then auto-fires
	sim.step(0x28, 8, 0, 0)
	for i in 20:
		sim.step(0x28, 8, 0, 0)
	if u.xi != x0 or sim.puck_carrier != u.slot or not sim.action_shot:
		fail("legacy C hold moved/armed wrongly")
		return
	var fired := false
	for i in 40:
		sim.step(0x28, 8, 0, 0)
		if sim.shot_in_flight:
			fired = true
			break
	if not fired:
		fail("legacy C hold never auto-released")
		return
	sim = Sim.new()   # legacy B+direction passes promptly, never holds a pose
	sim.opt_manual_goalie = [false, false]
	sim.opt_shot_hesitation = [false, false]
	sim.opt_pass_hesitation = [false, false]
	run_until_play(sim, 1200)
	u = _bc_give(sim, 0, 0)
	if u.line_slot <= 0:
		return
	sim.step(0x18, 8, 0, 0)
	sim.step(0x12, 8, 0, 0)
	sim.step(0x12, 8, 0, 0)
	if sim.puck_carrier == u.slot:
		fail("legacy B hold did not pass promptly")
		return
	print("bc disabled: legacy stand-and-fire C, prompt B")

## X gameplay action: with the puck X folds into the C edge (same shot, never a
## dump); without it X arms a two-second one-timer-ready window that fires exactly
## once on loose-puck contact, skates normally meanwhile, expires cleanly, and
## stays a no-op for goalies.
func x_action_tests() -> void:
	_x_with_puck_matches_c()
	_x_with_puck_bc_mode()
	_x_ready_activate_and_skate()
	_x_ready_boundary()
	_x_ready_contact_fires_once()
	_x_ready_expiry()
	_x_ready_away_user()
	_x_goalie_noop()
	if not ControllerProfiles.ACTION_LABELS["x"].contains("one-timer"):
		fail("X configuration label wrong")
		return
	print("x action: possession C parity, ready window, one-shot, expiry, goalie noop ok")

## user 1's skater carries, settled; like _dump_give but with the manual goalie off
func _x_carrier() -> Array:
	var sim := _dump_sim(false)
	var u := _dump_give(sim, 0, -150, 0)
	return [sim, u]

## fresh twin sims with the same carrier setup (deterministic seeds)
func _x_twins() -> Array:
	var a := _x_carrier()
	var b := _x_carrier()
	return [a[0], a[1], b[0], b[1]]

## X with the puck behaves exactly like C: same wind-up, same release, and no
## dump artifacts (no prompt, no line change, no lob)
func _x_with_puck_matches_c() -> void:
	var t := _x_twins()
	var sc: Sim = t[0]
	var uc: Entity = t[1]
	var sx: Sim = t[2]
	var ux: Entity = t[3]
	if uc.line_slot <= 0 or ux.line_slot <= 0:
		return
	var line0 := sc.teams[0].current_line
	sc.step(0x28, 8, 0, 0)   # C edge
	sx.step(0x88, 8, 0, 0)   # X edge
	if not sc.action_shot or not sx.action_shot:
		fail("X/C with puck did not start the shot")
		return
	if uc.anim != ux.anim or sc.shot_power != sx.shot_power:
		fail("X wind-up differs from C: anim %x/%x power %d/%d" % [ux.anim, uc.anim, sx.shot_power, sc.shot_power])
		return
	for i in 30:
		sc.step(8, 8, 0, 0)
		sx.step(8, 8, 0, 0)
	if sc.puck_carrier != sx.puck_carrier or sc.shot_in_flight != sx.shot_in_flight:
		fail("X release differs from C: carrier %d/%d flight %s/%s" \
			% [sx.puck_carrier, sc.puck_carrier, sx.shot_in_flight, sc.shot_in_flight])
		return
	if sc.puck.vx != sx.puck.vx or sc.puck.vy != sx.puck.vy or sc.puck.vz != sx.puck.vz:
		fail("X shot differs from C: v (%d,%d,%d) vs (%d,%d,%d)" \
			% [sx.puck.vx, sx.puck.vy, sx.puck.vz, sc.puck.vx, sc.puck.vy, sc.puck.vz])
		return
	if (ux.flags2 & Entity.F2_LINE_CHANGE) != 0 or sx.teams[0].line_change_ui:
		fail("X with puck opened the line-change prompt")
		return
	if sx.teams[0].current_line != line0:
		fail("X with puck changed lines")
		return
	print("x with puck: same wind-up, release and trajectory as C, never dumps")

## X with the puck under the release-ordered B/C machine arms and fires like C
func _x_with_puck_bc_mode() -> void:
	var t := _x_twins()
	var sc: Sim = t[0]
	var sx: Sim = t[2]
	for s in [sc, sx]:
		(s as Sim).opt_shot_hesitation = [true, true]
		(s as Sim).opt_pass_hesitation = [true, true]
	sc.step(0x28, 8, 0, 0)
	sx.step(0x88, 8, 0, 0)
	if not sc.bc_active[0] or not sx.bc_active[0]:
		fail("X/C did not arm the B/C gesture")
		return
	for i in 40:
		sc.step(8, 8, 0, 0)
		sx.step(8, 8, 0, 0)
	if sc.puck_carrier != sx.puck_carrier:
		fail("X B/C release differs from C: carrier %d/%d" % [sx.puck_carrier, sc.puck_carrier])
		return
	print("x with puck: B/C machine parity ok")

## park the user skater puckless with the puck far away; returns [sim, u]
func _x_loose_setup() -> Array:
	var sim := _dump_sim(false)
	var u := _dump_give(sim, 0, -150, 0)
	if u.line_slot <= 0:
		return [sim, u]
	_dump_park(sim, u.slot, -150, -244)
	sim.puck_carrier = -1
	sim.puck.set_pos(150, 244)
	sim.puck.vx = 0
	sim.puck.vy = 0
	sim.puck.vz = 0
	sim.pass_target = -1
	u.vx = 0
	u.vy = 0
	u.timer_c = 0   # stale contact cooldown would eat the test contact
	# a yanked-out-of-faceoff user stays in FACEOFF state, whose handler pins
	# timer_c and blocks all contact: back to neutral for contact tests
	u.set_state_reset(Entity.State.NONE)
	return [sim, u]

## re-park everyone but the user and re-loosen the puck (long-window hygiene)
func _x_keep_loose(sim: Sim, u: Entity) -> void:
	_dump_park(sim, u.slot, -150, -244)
	if sim.puck_carrier >= 0:
		sim.puck_carrier = -1
		sim.pass_target = -1
	sim.puck.set_pos(150, 244)
	sim.puck.vx = 0
	sim.puck.vy = 0
	sim.puck.vz = 0

## X without the puck arms the ready window with the one-timer pose, and the
## skater keeps skating and steering while it ticks
func _x_ready_activate_and_skate() -> void:
	var r := _x_loose_setup()
	var sim: Sim = r[0]
	var u: Entity = r[1]
	if u.line_slot <= 0:
		return
	var t := sim.user_of(u)
	sim.step(0x88, 8, 0, 0)   # X edge (the window starts full; it ticks from the next step)
	if sim.x_ready[t] != u.slot or sim.x_timer[t] != Sim.X_READY_STEPS:
		fail("X did not arm the ready window")
		return
	if u.anim != 0xdd3 and u.anim != 0xe2b:
		fail("X ready pose wrong: anim %x" % u.anim)
		return
	var x0 := u.x
	for i in 40:   # turning to face right takes a while from a stop
		sim.step(0x02, 8, 0, 0)   # skate right while ready (plain skate: no X held)
	if u.x <= x0:
		fail("ready skater did not skate")
		return
	if sim.x_ready[t] != u.slot or sim.x_timer[t] != Sim.X_READY_STEPS - 40:
		fail("ready window did not tick while skating")
		return
	print("x ready: pose armed, skater skates, window ticks ok")

## the window ends exactly at Sim.X_READY_STEPS: live at n-1, expired at n
func _x_ready_boundary() -> void:
	var r := _x_loose_setup()
	var sim: Sim = r[0]
	var u: Entity = r[1]
	if u.line_slot <= 0:
		return
	var t := sim.user_of(u)
	sim.step(0x88, 8, 0, 0)   # arm the full window
	for i in Sim.X_READY_STEPS - 1:
		sim.step(8, 8, 0, 0)
		if (i + 1) % 20 == 0:
			_x_keep_loose(sim, u)
	if sim.x_ready[t] != u.slot or sim.x_timer[t] != 1:
		fail("window died before step %d" % Sim.X_READY_STEPS)
		return
	sim.step(8, 8, 0, 0)   # step n: expired
	if sim.x_ready[t] >= 0 or sim.x_timer[t] != 0:
		fail("window lived past step %d" % Sim.X_READY_STEPS)
		return
	print("x ready: %d-step boundary ok" % Sim.X_READY_STEPS)

## loose-puck contact inside the window fires exactly one one-timer
func _x_ready_contact_fires_once() -> void:
	var r := _x_loose_setup()
	var sim: Sim = r[0]
	var u: Entity = r[1]
	if u.line_slot <= 0:
		return
	var t := sim.user_of(u)
	sim.step(0x88, 8, 0, 0)
	sim.puck.set_pos(u.xi, u.yi)
	sim.puck.vx = 0
	sim.puck.vy = 0
	sim.puck.vz = 0
	sim.step(8, 8, 0, 0)
	if sim.teams[0].one_timers != 1:
		fail("ready contact did not fire the one-timer")
		return
	if sim.x_ready[t] >= 0:
		fail("one-timer did not consume the window")
		return
	if sim.puck_carrier == u.slot:
		fail("one-timer caught the puck instead of shooting")
		return
	for i in 25:   # glued overlap must never fire again for this activation
		sim.puck.set_pos(u.xi, u.yi)
		sim.puck.z = 0
		sim.puck.vx = 0
		sim.puck.vy = 0
		sim.puck.vz = 0
		sim.step(8, 8, 0, 0)
	if sim.teams[0].one_timers != 1:
		fail("one-timer fired more than once")
		return
	print("x ready: contact fires exactly one one-timer ok")

## an untouched window expires cleanly; later contact is an ordinary catch
func _x_ready_expiry() -> void:
	var r := _x_loose_setup()
	var sim: Sim = r[0]
	var u: Entity = r[1]
	if u.line_slot <= 0:
		return
	var t := sim.user_of(u)
	sim.step(0x88, 8, 0, 0)
	for i in 13:
		for k in 10:
			sim.step(8, 8, 0, 0)
		_x_keep_loose(sim, u)
	if sim.x_ready[t] >= 0 or sim.x_timer[t] != 0:
		fail("ready window did not expire")
		return
	if sim.teams[0].one_timers != 0:
		fail("expired window shot without contact")
		return
	for i in 200:   # stoppages freeze input; wait for live play first
		if not sim.play_stopped:
			break
		sim.step(8, 8, 0, 0)
	var x0 := u.x   # normal behavior restored: the skater still skates
	for i in 40:
		sim.step(0x02, 8, 0, 0)   # plain skate, X released
	if u.x <= x0:
		fail("expired skater did not skate")
		return
	for i in 5:   # settle the X wire before the late phase: no fresh edge below
		sim.step(8, 8, 0, 0)
	sim.puck.set_pos(u.xi, u.yi)   # late contact must not one-time ...
	sim.puck.z = 0
	sim.puck.vx = 0
	sim.puck.vy = 0
	sim.puck.vz = 0
	var px := sim.puck.x
	var py := sim.puck.y
	for i in 15:   # skate through it to stir contact frames
		sim.step(0x02, 8, 0, 0)
	if sim.teams[0].one_timers != 0:
		fail("late contact fired after expiry")
		return
	if sim.x_ready[t] >= 0:
		fail("late contact re-armed the window")
		return
	# ... but contact itself still registers (stick touch, catch or drag)
	if sim.puck_carrier != u.slot and u.timer_c == 0 \
			and sim.puck.x == px and sim.puck.y == py:
		fail("late contact registered nothing at all")
		return
	print("x ready: expiry, restored skate, late contact inert ok")

## user 1 can control the away side: the ready window follows the user, not the team
func _x_ready_away_user() -> void:
	var sim := Sim.new()
	sim.opt_manual_goalie = [false, false]
	sim.user1_team = 2
	sim.user2_team = 0
	sim.assign_users()
	run_until_play(sim, 1200)
	var u := sim.entities[sim.user1_slot]
	if u.line_slot <= 0 or (u.flags & Entity.F_PLAYER2) == 0:
		fail("away X setup (user 1 is not controlling the away side)")
		return
	_dump_park(sim, u.slot, -150, -244)
	u.set_pos(0, -150)
	u.vx = 0
	u.vy = 0
	u.facing = 0
	u.flags &= ~Entity.F_BUSY
	_dump_calm(sim, u)
	sim.puck_carrier = -1
	sim.puck.set_pos(150, 244)
	sim.puck.vx = 0
	sim.puck.vy = 0
	sim.puck.vz = 0
	sim.pass_target = -1
	u.timer_c = 0
	u.set_state_reset(Entity.State.NONE)
	sim.step(8, 8, 0, 0)   # settle draw order at the new positions
	var t := sim.user_of(u)
	sim.step(0x88, 8, 0, 0)
	if t != 0 or sim.x_ready[t] != u.slot or sim.x_timer[t] != Sim.X_READY_STEPS:
		fail("away user X did not arm its own ready window")
		return
	sim.puck.set_pos(u.xi, u.yi)
	sim.puck.vx = 0
	sim.puck.vy = 0
	sim.puck.vz = 0
	sim.step(8, 8, 0, 0)
	if sim.teams[1].one_timers != 1:
		fail("away user ready contact did not fire the one-timer")
		return
	if sim.x_ready[t] >= 0 or sim.puck_carrier == u.slot:
		fail("away user one-timer did not consume the window")
		return
	print("x ready: away user one-timer ok")

## X is a no-op for goalies: carrying or not, no shot, no dump, no ready state
func _x_goalie_noop() -> void:
	var sim := _dump_sim()   # manual goalie on: the takeover needs it
	var g := _dump_goalie_give(sim, 0, -150, 0)
	if g.line_slot != 0:
		return
	var t := sim.user_of(g)
	sim.step(0x88, 8, 0, 0)
	if sim.puck_carrier != g.slot or sim.action_shot:
		fail("goalie X with puck acted")
		return
	if (g.flags2 & Entity.F2_LINE_CHANGE) != 0:
		fail("goalie X opened the prompt")
		return
	sim.puck_carrier = -1   # ... and without the puck
	sim.puck.set_pos(150, 244)
	sim.puck.vx = 0
	sim.puck.vy = 0
	sim.puck.vz = 0
	for i in 5:
		sim.step(8, 8, 0, 0)
		if sim.user1_slot == g.slot and g.line_slot == 0:
			break
	if sim.user1_slot != g.slot:
		return   # control moved on; nothing to assert
	sim.step(0x88, 8, 0, 0)
	if sim.x_ready[t] >= 0:
		fail("goalie X armed the ready window")
		return
	print("x goalie: carrying and loose no-op ok")
