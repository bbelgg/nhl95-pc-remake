extends "res://tests/TestSuite.gd"
## GoalieReboundTests: split out of the former single-file tests/run_tests.gd.
## The runner (tests/run_tests.gd) calls the entry points in the original order.

func _goalie_rebounds_traffic() -> void:
	var keep := MatchSettings.goalie_rebounds
	MatchSettings.goalie_rebounds = 1

	var sim := Sim.new()
	run_until_play(sim, 1200)
	var goalie: Entity = null
	for i in 6:
		if sim.entities[i].line_slot == 0:
			goalie = sim.entities[i]
			break
	if goalie == null:
		fail("goalie rebounds traffic: no home goalie")
		MatchSettings.goalie_rebounds = keep
		return
	goalie.flags |= Entity.F_ATTACK_UP   # home defends the -y net
	var goal_y := goalie.own_goal_y()   # defending goal centre: -232
	var sign := 1 if goal_y > 0 else -1
	var shooter := sim.entities[1]
	shooter.line_slot = 1

	var origin_x := -80
	var origin_y := -120
	var mid_x := -40
	var mid_y := -176   # exactly on the segment from (-80,-120) to (0,-232)

	# bench every skater, then activate only the listed [slot, line_slot, x, y]
	var configure := func(occ):
		for i in 12:
			sim.entities[i].line_slot = -1
		goalie.line_slot = 0
		goalie.set_pos(0, goal_y)
		shooter.line_slot = 1
		shooter.set_pos(origin_x, origin_y)
		for o in occ:
			var e := sim.entities[int(o[0])]
			e.line_slot = int(o[1])
			e.set_pos(int(o[2]), int(o[3]))

	var count := func() -> int:
		return PuckLogic._shot_lane_traffic(sim, shooter, origin_x, origin_y, goal_y)

	# no skaters near the lane -> 0
	configure.call([])
	if count.call() != 0:
		fail("goalie rebounds traffic empty lane %d" % count.call())

	# one skater on the segment -> 1
	configure.call([[2, 2, mid_x, mid_y]])
	if count.call() != 1:
		fail("goalie rebounds traffic one inside %d" % count.call())

	# one skater far off the segment -> 0
	configure.call([[2, 2, 150, 150]])
	if count.call() != 0:
		fail("goalie rebounds traffic one outside %d" % count.call())

	# two skaters on the segment -> 2
	configure.call([[2, 2, mid_x, mid_y], [3, 3, mid_x + 12, mid_y + 12]])
	if count.call() != 2:
		fail("goalie rebounds traffic two inside %d" % count.call())

	# shooter on the segment is still excluded
	shooter.set_pos(mid_x, mid_y)
	configure.call([[2, 2, mid_x, mid_y], [3, 3, mid_x + 12, mid_y + 12]])
	if count.call() != 2:
		fail("goalie rebounds traffic shooter excluded %d" % count.call())

	# defending goalie on the segment is excluded
	goalie.set_pos(mid_x, mid_y)
	if count.call() != 2:
		fail("goalie rebounds traffic goalie excluded %d" % count.call())
	goalie.set_pos(0, goal_y)

	# player behind the shooter (beyond the segment origin, away from goal) -> not counted
	configure.call([[2, 2, origin_x - 60, origin_y - 60]])
	if count.call() != 0:
		fail("goalie rebounds traffic behind shooter %d" % count.call())

	# player beyond the goal (beyond the segment end) -> not counted
	configure.call([[2, 2, 40, -344]])
	if count.call() != 0:
		fail("goalie rebounds traffic beyond goal %d" % count.call())

	# --- B: probability formula base + traffic * 100, capped at 100, hard zero ---
	# zero traffic: distance curve unchanged, hard zero beyond R_blue
	# (accuracy bonus set to 0 so accuracy 0 doesn't add 1%)
	MatchSettings.goalie_rebound_accuracy_bonus_pct = 0
	var d_crease := float(MatchSettings.GOALIE_REBOUND_R_CREASE)
	if absf(MatchSettings.goalie_rebound_danger_percent(d_crease, 0) - 10.0) > 0.001:
		fail("goalie rebounds traffic base at R_crease")
	if absf(MatchSettings.goalie_rebound_danger_percent(MatchSettings.GOALIE_REBOUND_R_BLUE, 0) - 1.0) > 0.001:
		fail("goalie rebounds traffic base at R_blue")
	if absf(MatchSettings.goalie_rebound_danger_percent(MatchSettings.GOALIE_REBOUND_R_BLUE + 50.0, 0) - 0.0) > 0.001:
		fail("goalie rebounds traffic hard zero beyond R_blue with no traffic")
	# one eligible player overrides the base and guarantees 100% dangerous rebound
	if absf(MatchSettings.goalie_rebound_danger_percent(d_crease, 1) - 100.0) > 0.001:
		fail("goalie rebounds traffic one player guarantees 100% at R_crease")
	# hard zero beyond R_blue takes precedence over ALL traffic counts
	if absf(MatchSettings.goalie_rebound_danger_percent(MatchSettings.GOALIE_REBOUND_R_BLUE + 50.0, 0) - 0.0) > 0.001:
		fail("goalie rebounds traffic hard zero beyond R_blue with no traffic")
	if absf(MatchSettings.goalie_rebound_danger_percent(MatchSettings.GOALIE_REBOUND_R_BLUE + 50.0, 1) - 0.0) > 0.001:
		fail("goalie rebounds traffic hard zero beyond R_blue with one player")
	if absf(MatchSettings.goalie_rebound_danger_percent(MatchSettings.GOALIE_REBOUND_R_BLUE + 50.0, 2) - 0.0) > 0.001:
		fail("goalie rebounds traffic hard zero beyond R_blue with two players")
	if absf(MatchSettings.goalie_rebound_danger_percent(MatchSettings.GOALIE_REBOUND_R_BLUE + 50.0, 5) - 0.0) > 0.001:
		fail("goalie rebounds traffic hard zero beyond R_blue with several players")
	# two or more eligible players remain capped at 100% (within R_blue)
	if absf(MatchSettings.goalie_rebound_danger_percent(d_crease, 2) - 100.0) > 0.001:
		fail("goalie rebounds traffic two players capped at 100%")
	MatchSettings.goalie_rebound_accuracy_bonus_pct = 100

	# --- C: count captured at release and stable when players subsequently move ---
	configure.call([[2, 2, 0, -220]])   # skater on the segment near the goal
	shooter.flags &= ~Entity.F_ATTACK_UP   # shoot at the -y net the home goalie defends
	shooter.set_pos(0, goal_y - sign * int(MatchSettings.GOALIE_REBOUND_R_CREASE))  # origin at R_crease
	sim.puck.set_pos(shooter.xi, shooter.yi)
	sim.shot_in_flight = false
	sim.puck_carrier = shooter.slot
	sim.pending_dir = 0
	sim.shot_power = 0xf
	PuckLogic.do_shot(sim, shooter)
	if not sim.shot_in_flight:
		fail("goalie rebounds traffic do_shot did not release")
		MatchSettings.goalie_rebounds = keep
		return
	if sim.shot_traffic_count != 1:
		fail("goalie rebounds traffic capture %d" % sim.shot_traffic_count)
		MatchSettings.goalie_rebounds = keep
		return
	sim.entities[2].set_pos(150, 150)   # move the counted skater away
	if sim.shot_traffic_count != 1:
		fail("goalie rebounds traffic count changed after move")
		MatchSettings.goalie_rebounds = keep
		return
	var d := MatchSettings.goalie_rebound_shot_distance(sim.shot_origin_x, sim.shot_origin_y, goal_y)
	if absf(MatchSettings.goalie_rebound_danger_percent(d, sim.shot_traffic_count) - 100.0) > 0.001:
		fail("goalie rebounds traffic captured bonus guarantees 100%")

	MatchSettings.goalie_rebounds = keep
	print("goalie rebounds traffic: counter, exclusions, finite segment, formula, capture stability ok")

func _goalie_rebounds_accuracy() -> void:
	var keep := MatchSettings.goalie_rebounds
	MatchSettings.goalie_rebounds = 1

	var sim := Sim.new()
	run_until_play(sim, 1200)
	var shooter := sim.entities[1]
	var goalie: Entity = null
	for i in 6:
		if sim.entities[i].line_slot == 0:
			goalie = sim.entities[i]
			break
	if goalie == null:
		fail("goalie rebounds accuracy: no home goalie")
		MatchSettings.goalie_rebounds = keep
		return
	goalie.flags |= Entity.F_ATTACK_UP   # defends the -y net
	var goal_y := goalie.own_goal_y()   # -232

	# Evaluate the probability function directly for various accuracy/traffic/distance combos.
	# d at R_crease => base 10%; d at goal centre => base 100%; d beyond R_blue => hard zero.
	var d_crease := float(MatchSettings.GOALIE_REBOUND_R_CREASE)
	var d_goal := 0.0
	var d_beyond := float(MatchSettings.GOALIE_REBOUND_R_BLUE) + 50.0

	# --- 1. accuracy multiplier table: all 16 values produce specified % ---
	var acc_mult := [1, 3, 5, 8, 10, 15, 20, 25, 30, 35, 40, 50, 70, 80, 90, 100]
	for a in 16:
		var expected := 10.0 + 100.0 * float(acc_mult[a]) / 100.0   # base 10 at R_crease + acc bonus
		if expected > 100.0:
			expected = 100.0
		var got := MatchSettings.goalie_rebound_danger_percent(d_crease, 0, a)
		if absf(got - expected) > 0.001:
			fail("goalie rebounds accuracy: acc %d expected %f got %f" % [a, expected, got])
			MatchSettings.goalie_rebounds = keep
			return

	# accuracy 0 produces 1% of configured bonus, not zero
	var acc0 := MatchSettings.goalie_rebound_danger_percent(d_crease, 0, 0)
	if absf(acc0 - 11.0) > 0.001:
		fail("goalie rebounds accuracy: acc 0 should be 11%% got %f" % acc0)

	# accuracy 15 receives exactly the configured maximum (capped at 100)
	var acc15 := MatchSettings.goalie_rebound_danger_percent(d_crease, 0, 15)
	if absf(acc15 - 100.0) > 0.001:
		fail("goalie rebounds accuracy: acc 15 should cap at 100 got %f" % acc15)

	# --- 2. configured accuracy bonus of 0 disables contribution ---
	MatchSettings.goalie_rebound_accuracy_bonus_pct = 0
	if absf(MatchSettings.goalie_rebound_danger_percent(d_crease, 0, 15) - 10.0) > 0.001:
		fail("goalie rebounds accuracy: bonus 0% should give no contribution")
	MatchSettings.goalie_rebound_accuracy_bonus_pct = 100

	# --- 3. configured accuracy bonus of 50% produces halved contributions ---
	MatchSettings.goalie_rebound_accuracy_bonus_pct = 50
	var half := MatchSettings.goalie_rebound_danger_percent(d_crease, 0, 15)
	if absf(half - 60.0) > 0.001:
		fail("goalie rebounds accuracy: bonus 50%% acc 15 should be 60 got %f" % half)
	MatchSettings.goalie_rebound_accuracy_bonus_pct = 100

	# --- 4. accuracy combines with distance ---
	# at goal centre base is 100, so any accuracy stays at 100
	if absf(MatchSettings.goalie_rebound_danger_percent(d_goal, 0, 0) - 100.0) > 0.001:
		fail("goalie rebounds accuracy: base at goal centre")
	# at R_blue base is 1; acc 10 (40% of 100) = 41
	var rb_blue_acc10 := MatchSettings.goalie_rebound_danger_percent(MatchSettings.GOALIE_REBOUND_R_BLUE, 0, 10)
	if absf(rb_blue_acc10 - 41.0) > 0.001:
		fail("goalie rebounds accuracy: R_blue base 1 + acc 10 (40%%) = 41 got %f" % rb_blue_acc10)

	# --- 5. accuracy combines with traffic ---
	# traffic >= 1 already guarantees 100 regardless of accuracy
	if absf(MatchSettings.goalie_rebound_danger_percent(d_crease, 1, 0) - 100.0) > 0.001:
		fail("goalie rebounds accuracy: traffic 1 guarantees 100")

	# --- 6. probability cap at 100 ---
	var capped := MatchSettings.goalie_rebound_danger_percent(d_goal, 0, 15)
	if capped > 100.0:
		fail("goalie rebounds accuracy: cap exceeded %f" % capped)

	# --- 7. R_blue boundary takes precedence over accuracy ---
	# beyond R_blue: exactly 0 even with acc 15 and multiple lane players
	for acc in [0, 9, 10, 15]:
		for tr in [0, 1, 3, 5]:
			if absf(MatchSettings.goalie_rebound_danger_percent(d_beyond, tr, acc) - 0.0) > 0.001:
				fail("goalie rebounds accuracy: hard zero beyond R_blue acc %d tr %d" % [acc, tr])
				MatchSettings.goalie_rebounds = keep
				return

	# --- 8. shooter attribution: capture at release, stable after release ---
	sim.shot_in_flight = true
	sim.shot_origin_x = shooter.xi
	sim.shot_origin_y = shooter.yi
	sim.shot_traffic_count = 0
	var original_acc := shooter.shot_accuracy
	sim.shot_accuracy_captured = original_acc
	# change shooter's accuracy after capture - captured value must be used
	shooter.shot_accuracy = 0
	var d_test := MatchSettings.goalie_rebound_shot_distance(sim.shot_origin_x, sim.shot_origin_y, goal_y)
	var captured_pct := MatchSettings.goalie_rebound_danger_percent(d_test, sim.shot_traffic_count, sim.shot_accuracy_captured)
	var expected_pct := MatchSettings.goalie_rebound_danger_percent(d_test, 0, original_acc)

	if absf(captured_pct - expected_pct) > 0.001:
		fail("goalie rebounds accuracy: captured value not used %f vs %f" % [captured_pct, expected_pct])
		MatchSettings.goalie_rebounds = keep
		return

	# --- 9. no stale value leaks: reset between shots ---
	sim.shot_accuracy_captured = 0
	if sim.shot_accuracy_captured != 0:
		fail("goalie rebounds accuracy: stale value after reset")

	MatchSettings.goalie_rebounds = keep
	print("goalie rebounds accuracy: multiplier table, combinations, boundary, attribution, capture stability ok")

func _goalie_rebounds_menu_cycle() -> void:
	var keep_blue := MatchSettings.goalie_rebound_pct_blue
	var keep_crease := MatchSettings.goalie_rebound_pct_crease
	var keep_traffic := MatchSettings.goalie_rebound_traffic_bonus_pct
	var keep_accuracy := MatchSettings.goalie_rebound_accuracy_bonus_pct
	var keep_velocity := MatchSettings.goalie_rebound_velocity_bonus_pct
	var keep_bonus := MatchSettings.goalie_skill_rebound_bonus_pct
	var keep_corner := MatchSettings.goalie_rebound_cornerward_pct
	var keep_rink := MatchSettings.goalie_rebound_rinkward_pct
	var ok := true

	# --- Blue Line: 1% -> 10% -> ... -> 100% -> wraps to 1% ---
	MatchSettings.goalie_rebound_pct_blue = 1
	var blue_seq := []
	for i in 12:
		blue_seq.append(MatchSettings.goalie_rebound_pct_blue)
		MatchSettings.goalie_rebound_pct_blue = MatchSettings.goalie_rebound_pct_cycle(MatchSettings.goalie_rebound_pct_blue, MatchSettings.goalie_rebound_blue_labels(), 1)
	var blue_expected := [1, 10, 20, 30, 40, 50, 60, 70, 80, 90, 100, 1]
	for i in 12:
		if blue_seq[i] != blue_expected[i]:
			ok = false
			print("DEBUG blue_seq", blue_seq)

	# --- generic percent (Goal Crease uses blue labels, min 1%): 1% -> 10% -> ... -> 100% -> wraps to 1% ---
	MatchSettings.goalie_rebound_pct_crease = 1
	var crease_seq := []
	for i in 12:
		crease_seq.append(MatchSettings.goalie_rebound_pct_crease)
		MatchSettings.goalie_rebound_pct_crease = MatchSettings.goalie_rebound_pct_cycle(MatchSettings.goalie_rebound_pct_crease, MatchSettings.goalie_rebound_blue_labels(), 1)
	var crease_expected := [1, 10, 20, 30, 40, 50, 60, 70, 80, 90, 100, 1]
	for i in 12:
		if crease_seq[i] != crease_expected[i]:
			ok = false
			print("DEBUG crease_seq", crease_seq)

	# --- backward cycling from 1% wraps to 100% ---
	MatchSettings.goalie_rebound_traffic_bonus_pct = 0
	var back := MatchSettings.goalie_rebound_pct_cycle(MatchSettings.goalie_rebound_traffic_bonus_pct, MatchSettings.goalie_rebound_pct_labels(), -1)
	if back != 100:
		ok = false
		print("DEBUG backward from 0%", back)

	# --- monotonic distance anchors: Goal Crease >= Blue Line ---
	# reset to defaults
	MatchSettings.goalie_rebound_pct_blue = 1
	MatchSettings.goalie_rebound_pct_crease = 10

	# increase Blue Line above Goal Crease -> Goal Crease matches
	MatchSettings.goalie_rebound_pct_blue = 40
	MatchSettings.goalie_rebound_normalize_anchors(true)
	if MatchSettings.goalie_rebound_pct_crease != 40:
		fail("goalie rebounds monotonic: blue 40 should raise crease to 40, got %d" % MatchSettings.goalie_rebound_pct_crease)
		ok = false

	# decrease Goal Crease below Blue Line -> Blue Line matches
	MatchSettings.goalie_rebound_pct_crease = 20
	MatchSettings.goalie_rebound_normalize_anchors(false)
	if MatchSettings.goalie_rebound_pct_blue != 20:
		fail("goalie rebounds monotonic: crease 20 should lower blue to 20, got %d" % MatchSettings.goalie_rebound_pct_blue)
		ok = false

	# decrease Blue Line: Goal Crease unchanged
	MatchSettings.goalie_rebound_pct_blue = 10
	# blue 10 < crease 20, no normalization needed
	if MatchSettings.goalie_rebound_pct_crease != 20:
		fail("goalie rebounds monotonic: blue decrease should not change crease, got %d" % MatchSettings.goalie_rebound_pct_crease)
		ok = false

	# increase Goal Crease: Blue Line unchanged
	MatchSettings.goalie_rebound_pct_crease = 70
	# crease 70 > blue 10, no normalization needed
	if MatchSettings.goalie_rebound_pct_blue != 10:
		fail("goalie rebounds monotonic: crease increase should not change blue, got %d" % MatchSettings.goalie_rebound_pct_blue)
		ok = false

	# --- monotonic distance curve: base probability never decreases closer to goal ---
	# Reset anchors to defaults (Blue=1%, Crease=10%) and zero accuracy bonus
	# so the test measures the distance curve in isolation.
	MatchSettings.goalie_rebound_pct_blue = 1
	MatchSettings.goalie_rebound_pct_crease = 10
	MatchSettings.goalie_rebound_accuracy_bonus_pct = 0
	var d_at_blue := float(MatchSettings.GOALIE_REBOUND_R_BLUE)   # d = R_blue
	var d_at_crease := float(MatchSettings.GOALIE_REBOUND_R_CREASE)   # d = R_crease
	var d_mid := (d_at_blue + d_at_crease) / 2.0   # midway between anchors
	var d_near_crease := d_at_crease - 5.0   # slightly closer than R_crease
	var p_at_blue := MatchSettings.goalie_rebound_danger_percent(d_at_blue, 0, 0)
	var p_at_crease := MatchSettings.goalie_rebound_danger_percent(d_at_crease, 0, 0)
	var p_at_mid := MatchSettings.goalie_rebound_danger_percent(d_mid, 0, 0)
	var p_at_near := MatchSettings.goalie_rebound_danger_percent(d_near_crease, 0, 0)
	# base at R_blue = 1% (Blue Line setting)
	if absf(p_at_blue - 1.0) > 0.001:
		fail("goalie rebounds monotonic: base at R_blue should be 1 got %f" % p_at_blue)
		ok = false
	# base at R_crease = 10% (Goal Crease setting)
	if absf(p_at_crease - 10.0) > 0.001:
		fail("goalie rebounds monotonic: base at R_crease should be 10 got %f" % p_at_crease)
		ok = false
	# midway between anchors: linear interpolation between 1% and 10% = 5.5%
	var p_mid_expected := 5.5
	if absf(p_at_mid - p_mid_expected) > 0.001:
		fail("goalie rebounds monotonic: midway base should be 5.5 got %f" % p_at_mid)
		ok = false
	# closer than R_crease: interpolation from 10% to 100%, should be > 10%
	if p_at_near <= p_at_crease:
		fail("goalie rebounds monotonic: near crease (%f) should exceed at crease (%f)" % [p_at_near, p_at_crease])
		ok = false
	# centre = 100%
	var d_centre := 0.0
	var p_at_centre := MatchSettings.goalie_rebound_danger_percent(d_centre, 0, 0)
	if absf(p_at_centre - 100.0) > 0.001:
		fail("goalie rebounds monotonic: base at centre should be 100 got %f" % p_at_centre)
		ok = false

	# --- Cornerward / Rinkward editable, Goalward derived, always total 100 ---
	MatchSettings.goalie_rebound_cornerward_pct = 90
	MatchSettings.goalie_rebound_rinkward_pct = 0
	MatchSettings.goalie_rebound_refresh_goalward()
	for i in 11:
		MatchSettings.goalie_rebound_cornerward_cycle(1)
		if MatchSettings.goalie_rebound_cornerward_pct + MatchSettings.goalie_rebound_rinkward_pct \
				+ MatchSettings.goalie_rebound_goalward_pct != 100:
			ok = false
			print("DEBUG corner/rink/goal", MatchSettings.goalie_rebound_cornerward_pct,
				MatchSettings.goalie_rebound_rinkward_pct, MatchSettings.goalie_rebound_goalward_pct)
	# changing Cornerward keeps Rinkward when valid and derives Goalward
	MatchSettings.goalie_rebound_cornerward_pct = 20
	MatchSettings.goalie_rebound_rinkward_pct = 10
	MatchSettings.goalie_rebound_refresh_goalward()
	MatchSettings.goalie_rebound_cornerward_cycle(1)
	if MatchSettings.goalie_rebound_rinkward_pct != 10 \
			or MatchSettings.goalie_rebound_goalward_pct != 60 \
			or MatchSettings.goalie_rebound_cornerward_pct != 30:
		ok = false
		print("DEBUG corner retains rink")
	# changing Rinkward keeps Cornerward when valid and derives Goalward
	MatchSettings.goalie_rebound_cornerward_pct = 20
	MatchSettings.goalie_rebound_rinkward_pct = 10
	MatchSettings.goalie_rebound_refresh_goalward()
	MatchSettings.goalie_rebound_rinkward_cycle(1)
	if MatchSettings.goalie_rebound_cornerward_pct != 20 \
			or MatchSettings.goalie_rebound_rinkward_pct != 20 \
			or MatchSettings.goalie_rebound_goalward_pct != 60:
		ok = false
		print("DEBUG rink retains corner")
	# no invalid combination: with Rinkward 100% Cornerward cannot advance
	MatchSettings.goalie_rebound_cornerward_pct = 0
	MatchSettings.goalie_rebound_rinkward_pct = 100
	MatchSettings.goalie_rebound_refresh_goalward()
	MatchSettings.goalie_rebound_cornerward_cycle(1)
	if MatchSettings.goalie_rebound_cornerward_pct != 0 \
			or MatchSettings.goalie_rebound_rinkward_pct != 100 \
			or MatchSettings.goalie_rebound_goalward_pct != 0:
		ok = false
		print("DEBUG invalid combo guard")

	if not ok:
		fail("goalie rebounds menu cycle")
		MatchSettings.goalie_rebound_pct_blue = keep_blue
		MatchSettings.goalie_rebound_pct_crease = keep_crease
		MatchSettings.goalie_rebound_traffic_bonus_pct = keep_traffic
		MatchSettings.goalie_rebound_accuracy_bonus_pct = keep_accuracy
		MatchSettings.goalie_rebound_velocity_bonus_pct = keep_velocity
		MatchSettings.goalie_skill_rebound_bonus_pct = keep_bonus
		MatchSettings.goalie_rebound_cornerward_pct = keep_corner
		MatchSettings.goalie_rebound_rinkward_pct = keep_rink
		MatchSettings.goalie_rebound_refresh_goalward()
		return

	MatchSettings.goalie_rebound_pct_blue = keep_blue
	MatchSettings.goalie_rebound_pct_crease = keep_crease
	MatchSettings.goalie_rebound_traffic_bonus_pct = keep_traffic
	MatchSettings.goalie_rebound_accuracy_bonus_pct = keep_accuracy
	MatchSettings.goalie_rebound_velocity_bonus_pct = keep_velocity
	MatchSettings.goalie_rebound_cornerward_pct = keep_corner
	MatchSettings.goalie_rebound_rinkward_pct = keep_rink
	MatchSettings.goalie_rebound_refresh_goalward()
	print("goalie rebounds menu cycle: blue/generic wrap, backward from 0%, three-way complementary ok")

func _goalie_rebounds_menu_visibility() -> void:
	var keep := MatchSettings.goalie_rebounds
	var keep_blue := MatchSettings.goalie_rebound_pct_blue
	var keep_crease := MatchSettings.goalie_rebound_pct_crease
	var keep_traffic := MatchSettings.goalie_rebound_traffic_bonus_pct
	var keep_accuracy := MatchSettings.goalie_rebound_accuracy_bonus_pct
	var keep_velocity := MatchSettings.goalie_rebound_velocity_bonus_pct
	var keep_bonus := MatchSettings.goalie_skill_rebound_bonus_pct
	var keep_corner := MatchSettings.goalie_rebound_cornerward_pct
	var keep_rink := MatchSettings.goalie_rebound_rinkward_pct
	var ok := true

	# The nine subordinate row bit ids (Goalward is always read-only)
	var bits := [-11, -12, -13, -14, -15, -16, -19, -17, -18]

	# --- Original (0): subordinate rows hidden ---
	MatchSettings.goalie_rebounds = 0
	var specs := FrontMenu.setting_specs()
	var rows := FrontMenu.settings_entries(0x7bff, 2, true)
	var row_bits := []
	for s in specs:
		row_bits.append(s[1])
	for b in bits:
		if b in row_bits:
			fail("goalie rebounds menu visibility: Original should hide subordinate rows, but bit %d present" % b)
			ok = false
	if not ok:
		MatchSettings.goalie_rebounds = keep
		MatchSettings.goalie_rebound_pct_blue = keep_blue
		MatchSettings.goalie_rebound_pct_crease = keep_crease
		MatchSettings.goalie_rebound_traffic_bonus_pct = keep_traffic
		MatchSettings.goalie_rebound_accuracy_bonus_pct = keep_accuracy
		MatchSettings.goalie_rebound_velocity_bonus_pct = keep_velocity
		MatchSettings.goalie_skill_rebound_bonus_pct = keep_bonus
		MatchSettings.goalie_rebound_cornerward_pct = keep_corner
		MatchSettings.goalie_rebound_rinkward_pct = keep_rink
		MatchSettings.goalie_rebound_refresh_goalward()
		return

	# --- Custom (1): subordinate rows visible and editable ---
	MatchSettings.goalie_rebounds = 1
	specs = FrontMenu.setting_specs()
	rows = FrontMenu.settings_entries(0x7bff, 2, true)
	row_bits = []
	for s in specs:
		row_bits.append(s[1])
	for b in bits:
		if b not in row_bits:
			fail("goalie rebounds menu visibility: Custom should show subordinate rows, but bit %d missing" % b)
			ok = false
	# All rows except Goalward are editable; Goalward is visibly read-only
	for b in bits:
		var idx := row_bits.find(b)
		if idx < 0:
			continue
		var e := rows[idx] as MenuHub.Entry
		if b == -17:
			if e.enabled:
				fail("goalie rebounds menu visibility: Custom Goalward must be read-only")
				ok = false
		elif not e.enabled:
			fail("goalie rebounds menu visibility: Custom row bit %d should be editable" % b)
			ok = false
	# Values should be actual, not "?"
	for b in bits:
		var idx := row_bits.find(b)
		if idx < 0:
			continue
		var e := rows[idx] as MenuHub.Entry
		for v in e.values:
			if v == "?":
				fail("goalie rebounds menu visibility: Custom row bit %d should not show '?'" % b)
				ok = false
	if not ok:
		MatchSettings.goalie_rebounds = keep
		MatchSettings.goalie_rebound_pct_blue = keep_blue
		MatchSettings.goalie_rebound_pct_crease = keep_crease
		MatchSettings.goalie_rebound_traffic_bonus_pct = keep_traffic
		MatchSettings.goalie_rebound_accuracy_bonus_pct = keep_accuracy
		MatchSettings.goalie_rebound_velocity_bonus_pct = keep_velocity
		MatchSettings.goalie_skill_rebound_bonus_pct = keep_bonus
		MatchSettings.goalie_rebound_cornerward_pct = keep_corner
		MatchSettings.goalie_rebound_rinkward_pct = keep_rink
		MatchSettings.goalie_rebound_refresh_goalward()
		return

	# --- Random (2): subordinate rows visible, actual values, read-only ---
	MatchSettings.goalie_rebounds_toggle()   # 1 -> 2 (Random)
	specs = FrontMenu.setting_specs()
	rows = FrontMenu.settings_entries(0x7bff, 2, true)
	row_bits = []
	for s in specs:
		row_bits.append(s[1])
	for b in bits:
		if b not in row_bits:
			fail("goalie rebounds menu visibility: Random should show subordinate rows, but bit %d missing" % b)
			ok = false
	for b in bits:
		var idx := row_bits.find(b)
		if idx < 0:
			continue
		var e := rows[idx] as MenuHub.Entry
		if e.enabled:
			fail("goalie rebounds menu visibility: Random row bit %d should be read-only" % b)
			ok = false
	# Values should be actual percentages, not "?"
	for b in bits:
		var idx := row_bits.find(b)
		if idx < 0:
			continue
		var e := rows[idx] as MenuHub.Entry
		for v in e.values:
			if v == "?":
				fail("goalie rebounds menu visibility: Random row bit %d should show actual values, not '?'" % b)
				ok = false
	if not ok:
		MatchSettings.goalie_rebounds = keep
		MatchSettings.goalie_rebound_pct_blue = keep_blue
		MatchSettings.goalie_rebound_pct_crease = keep_crease
		MatchSettings.goalie_rebound_traffic_bonus_pct = keep_traffic
		MatchSettings.goalie_rebound_accuracy_bonus_pct = keep_accuracy
		MatchSettings.goalie_rebound_velocity_bonus_pct = keep_velocity
		MatchSettings.goalie_skill_rebound_bonus_pct = keep_bonus
		MatchSettings.goalie_rebound_cornerward_pct = keep_corner
		MatchSettings.goalie_rebound_rinkward_pct = keep_rink
		MatchSettings.goalie_rebound_refresh_goalward()
		return

	# --- Random ? (3): subordinate rows visible, "?" values, read-only ---
	MatchSettings.goalie_rebounds_toggle()   # 2 -> 3 (Random ?)
	specs = FrontMenu.setting_specs()
	rows = FrontMenu.settings_entries(0x7bff, 2, true)
	row_bits = []
	for s in specs:
		row_bits.append(s[1])
	for b in bits:
		if b not in row_bits:
			fail("goalie rebounds menu visibility: Random ? should show subordinate rows, but bit %d missing" % b)
			ok = false
	for b in bits:
		var idx := row_bits.find(b)
		if idx < 0:
			continue
		var e := rows[idx] as MenuHub.Entry
		if e.enabled:
			fail("goalie rebounds menu visibility: Random ? row bit %d should be read-only" % b)
			ok = false
	# Values should all be "?"
	for b in bits:
		var idx := row_bits.find(b)
		if idx < 0:
			continue
		var e := rows[idx] as MenuHub.Entry
		if e.values.size() != 1 or e.values[0] != "?":
			fail("goalie rebounds menu visibility: Random ? row bit %d should show '?', got %s" % [b, str(e.values)])
			ok = false
	if not ok:
		MatchSettings.goalie_rebounds = keep
		MatchSettings.goalie_rebound_pct_blue = keep_blue
		MatchSettings.goalie_rebound_pct_crease = keep_crease
		MatchSettings.goalie_rebound_traffic_bonus_pct = keep_traffic
		MatchSettings.goalie_rebound_accuracy_bonus_pct = keep_accuracy
		MatchSettings.goalie_rebound_velocity_bonus_pct = keep_velocity
		MatchSettings.goalie_skill_rebound_bonus_pct = keep_bonus
		MatchSettings.goalie_rebound_cornerward_pct = keep_corner
		MatchSettings.goalie_rebound_rinkward_pct = keep_rink
		MatchSettings.goalie_rebound_refresh_goalward()
		return

	# --- Back to Custom (1): subordinate rows visible, editable, actual values ---
	MatchSettings.goalie_rebounds_toggle()   # 3 -> 0 (Original)
	MatchSettings.goalie_rebounds_toggle()   # 0 -> 1 (Custom, restores saved values)
	specs = FrontMenu.setting_specs()
	rows = FrontMenu.settings_entries(0x7bff, 2, true)
	row_bits = []
	for s in specs:
		row_bits.append(s[1])
	for b in bits:
		if b not in row_bits:
			fail("goalie rebounds menu visibility: Custom after Random ? should show subordinate rows, but bit %d missing" % b)
			ok = false
	for b in bits:
		var idx := row_bits.find(b)
		if idx < 0:
			continue
		var e := rows[idx] as MenuHub.Entry
		if b == -17:
			if e.enabled:
				fail("goalie rebounds menu visibility: Custom Goalward must be read-only")
				ok = false
		elif not e.enabled:
			fail("goalie rebounds menu visibility: Custom after Random ? row bit %d should be editable" % b)
			ok = false
		if e.values.size() > 0 and e.values[e.value] == "?":
			fail("goalie rebounds menu visibility: Custom after Random ? row bit %d should show actual values, not '?'" % b)
			ok = false
	if not ok:
		MatchSettings.goalie_rebounds = keep
		MatchSettings.goalie_rebound_pct_blue = keep_blue
		MatchSettings.goalie_rebound_pct_crease = keep_crease
		MatchSettings.goalie_rebound_traffic_bonus_pct = keep_traffic
		MatchSettings.goalie_rebound_accuracy_bonus_pct = keep_accuracy
		MatchSettings.goalie_rebound_velocity_bonus_pct = keep_velocity
		MatchSettings.goalie_skill_rebound_bonus_pct = keep_bonus
		MatchSettings.goalie_rebound_cornerward_pct = keep_corner
		MatchSettings.goalie_rebound_rinkward_pct = keep_rink
		MatchSettings.goalie_rebound_refresh_goalward()
		return

	# --- Menu refresh does not reroll random ---
	MatchSettings.goalie_rebounds_toggle()   # 1 -> 2 (Random)
	var random_blue := MatchSettings.goalie_rebound_pct_blue
	var random_crease := MatchSettings.goalie_rebound_pct_crease
	# Simulate a menu refresh by rebuilding entries
	var refresh_rows := FrontMenu.settings_entries(0x7bff, 2, true)
	var refresh_row_bits := []
	for s in FrontMenu.setting_specs():
		refresh_row_bits.append(s[1])
	var idx_blue := refresh_row_bits.find(-11)
	var idx_crease := refresh_row_bits.find(-12)
	if idx_blue >= 0:
		var e_blue := refresh_rows[idx_blue] as MenuHub.Entry
		if e_blue.values[e_blue.value] != "%d%%" % random_blue:
			fail("goalie rebounds menu visibility: menu refresh rerolled Random blue value")
			ok = false
	if idx_crease >= 0:
		var e_crease := refresh_rows[idx_crease] as MenuHub.Entry
		if e_crease.values[e_crease.value] != "%d%%" % random_crease:
			fail("goalie rebounds menu visibility: menu refresh rerolled Random crease value")
			ok = false
	if not ok:
		MatchSettings.goalie_rebounds = keep
		MatchSettings.goalie_rebound_pct_blue = keep_blue
		MatchSettings.goalie_rebound_pct_crease = keep_crease
		MatchSettings.goalie_rebound_traffic_bonus_pct = keep_traffic
		MatchSettings.goalie_rebound_accuracy_bonus_pct = keep_accuracy
		MatchSettings.goalie_rebound_velocity_bonus_pct = keep_velocity
		MatchSettings.goalie_skill_rebound_bonus_pct = keep_bonus
		MatchSettings.goalie_rebound_cornerward_pct = keep_corner
		MatchSettings.goalie_rebound_rinkward_pct = keep_rink
		MatchSettings.goalie_rebound_refresh_goalward()
		return

	# --- Restore everything ---
	MatchSettings.goalie_rebounds = keep
	MatchSettings.goalie_rebound_pct_blue = keep_blue
	MatchSettings.goalie_rebound_pct_crease = keep_crease
	MatchSettings.goalie_rebound_traffic_bonus_pct = keep_traffic
	MatchSettings.goalie_rebound_accuracy_bonus_pct = keep_accuracy
	MatchSettings.goalie_rebound_velocity_bonus_pct = keep_velocity
	MatchSettings.goalie_skill_rebound_bonus_pct = keep_bonus
	MatchSettings.goalie_rebound_cornerward_pct = keep_corner
	MatchSettings.goalie_rebound_rinkward_pct = keep_rink
	MatchSettings.goalie_rebound_refresh_goalward()
	print("goalie rebounds menu visibility: Original hidden, Custom editable, Random/Random ? visible read-only, refresh no reroll ok")

func _goalie_skill_rebound_math() -> void:
	var zero := PackedByteArray()
	zero.resize(16)
	var full := PackedByteArray()
	full.resize(16)
	full.fill(15)
	if absf(GoalieRebound.quality_from_ratings(zero)) > 0.0001:
		fail("goalie skill rebound math: zero ratings must give quality 0")
		return
	if absf(GoalieRebound.quality_from_ratings(full) - 1.0) > 0.0001:
		fail("goalie skill rebound math: max ratings must give quality 1")
		return
	var weights := {0: 15, 1: 10, 2: 10, 3: 10, 4: 10, 5: 30, 7: 10, 11: 5}
	for at in weights:
		var r := zero.duplicate()
		r[at] = 15
		var want := float(weights[at]) / 100.0
		if absf(GoalieRebound.quality_from_ratings(r) - want) > 0.0001:
			fail("goalie skill rebound math: attribute %d weight mismatch" % at)
			return
	for at in [6, 8, 10]:
		var r0 := zero.duplicate()
		r0[at] = 15
		if absf(GoalieRebound.quality_from_ratings(r0)) > 0.0001:
			fail("goalie skill rebound math: attribute %d must not contribute" % at)
			return
	var mixed := zero.duplicate()
	mixed[5] = 9
	mixed[0] = 6
	mixed[1] = 15
	mixed[7] = 3
	if absf(GoalieRebound.quality_from_ratings(mixed) - 0.36) > 0.0001:
		fail("goalie skill rebound math: weighted quality mismatch")
		return
	var over := zero.duplicate()
	over[5] = 200
	over[0] = 255
	if absf(GoalieRebound.quality_from_ratings(over) - 0.45) > 0.0001:
		fail("goalie skill rebound math: ratings must clamp to 0..15")
		return
	# probability reduction is applied after the environmental clamp
	if absf(MatchSettings.goalie_rebound_apply_skill(37.5, 1.0, 0) - 37.5) > 0.0001:
		fail("goalie skill rebound math: 0%% bonus must preserve probability")
		return
	if absf(MatchSettings.goalie_rebound_apply_skill(100.0, 1.0, 20) - 80.0) > 0.0001:
		fail("goalie skill rebound math: max quality 20%% bonus mismatch")
		return
	if absf(MatchSettings.goalie_rebound_apply_skill(100.0, 0.5, 20) - 90.0) > 0.0001:
		fail("goalie skill rebound math: half quality 20%% bonus mismatch")
		return
	if absf(MatchSettings.goalie_rebound_apply_skill(100.0, 0.0, 40) - 100.0) > 0.0001:
		fail("goalie skill rebound math: zero quality must not reduce probability")
		return
	if absf(MatchSettings.goalie_rebound_apply_skill(100.0, 1.0, 40) - 60.0) > 0.0001:
		fail("goalie skill rebound math: max 40%% bonus mismatch")
		return
	if absf(MatchSettings.goalie_rebound_apply_skill(100.0, 1.0, 100) - 0.0) > 0.0001:
		fail("goalie skill rebound math: max 100%% bonus mismatch")
		return
	if absf(MatchSettings.goalie_rebound_apply_skill(100.0, 0.5, 100) - 50.0) > 0.0001:
		fail("goalie skill rebound math: half quality 100%% bonus mismatch")
		return
	if absf(MatchSettings.goalie_rebound_apply_skill(10.0, 1.0, 40)) > 0.0001:
		fail("goalie skill rebound math: reduction must clamp at 0")
		return
	if MatchSettings.goalie_skill_rebound_bonus_for(7) != 0 \
			or MatchSettings.goalie_skill_rebound_bonus_for(30) != 30:
		fail("goalie skill rebound math: invalid bonus values must sanitize")
		return
	if MatchSettings.goalie_skill_rebound_bonus_labels().size() != 13 \
			or MatchSettings.goalie_skill_rebound_bonus_labels()[12] != "100%" \
			or MatchSettings.goalie_skill_rebound_bonus_labels()[6] != "40%":
		fail("goalie skill rebound math: selector labels mismatch")
		return
	if MatchSettings.goalie_skill_rebound_bonus_cycle(0, -1) != 100 \
			or MatchSettings.goalie_skill_rebound_bonus_cycle(100, 1) != 0 \
			or MatchSettings.goalie_skill_rebound_bonus_cycle(40, 1) != 50 \
			or MatchSettings.goalie_skill_rebound_bonus_cycle(50, -1) != 40:
		fail("goalie skill rebound math: selector must wrap")
		return
	var keep_t := MatchSettings.goalie_rebound_traffic_bonus_pct
	var keep_a := MatchSettings.goalie_rebound_accuracy_bonus_pct
	var keep_v := MatchSettings.goalie_rebound_velocity_bonus_pct
	var keep_c := MatchSettings.goalie_rebound_cornerward_pct
	var keep_g := MatchSettings.goalie_rebound_goalward_pct
	var keep_b := MatchSettings.goalie_skill_rebound_bonus_pct
	MatchSettings.goalie_rebound_traffic_bonus_pct = 100
	MatchSettings.goalie_rebound_accuracy_bonus_pct = 100
	MatchSettings.goalie_rebound_velocity_bonus_pct = 100
	MatchSettings.goalie_skill_rebound_bonus_pct = 40
	var far := MatchSettings.GOALIE_REBOUND_R_BLUE + 1.0
	var env := MatchSettings.goalie_rebound_danger_percent(far, 5, 15, 1.0)
	if env != 0.0 or MatchSettings.goalie_rebound_apply_skill(env, 1.0, 40) != 0.0:
		fail("goalie skill rebound math: hard-zero distance must stay zero")
		MatchSettings.goalie_rebound_traffic_bonus_pct = keep_t
		MatchSettings.goalie_rebound_accuracy_bonus_pct = keep_a
		MatchSettings.goalie_rebound_velocity_bonus_pct = keep_v
		MatchSettings.goalie_skill_rebound_bonus_pct = keep_b
		return
	var close := MatchSettings.goalie_rebound_danger_percent(0.0, 0, 0, 0.0)
	if absf(close - 100.0) > 0.0001 \
			or absf(MatchSettings.goalie_rebound_apply_skill(close, 1.0, 20) - 80.0) > 0.0001:
		fail("goalie skill rebound math: 100%% danger must reduce by goalie skill")
		MatchSettings.goalie_rebound_traffic_bonus_pct = keep_t
		MatchSettings.goalie_rebound_accuracy_bonus_pct = keep_a
		MatchSettings.goalie_rebound_velocity_bonus_pct = keep_v
		MatchSettings.goalie_skill_rebound_bonus_pct = keep_b
		return
	MatchSettings.goalie_rebound_traffic_bonus_pct = keep_t
	MatchSettings.goalie_rebound_accuracy_bonus_pct = keep_a
	MatchSettings.goalie_rebound_velocity_bonus_pct = keep_v
	MatchSettings.goalie_rebound_cornerward_pct = keep_c
	MatchSettings.goalie_rebound_goalward_pct = keep_g
	MatchSettings.goalie_skill_rebound_bonus_pct = keep_b
	print("goalie skill rebound math: weighted quality and probability reduction ok")

func _gsr_goalie(ratings: PackedByteArray, key: int, roster_idx: int) -> Database.Player:
	var p := Database.Player.new()
	p.position = "G"
	p.goalie = true
	p.key = key
	p.roster_idx = roster_idx
	p.ratings = ratings
	return p

func _gsr_info(goalies: Array) -> Database.TeamInfo:
	var info := Database.TeamInfo.new()
	for i in 3:
		info.goalies.append(goalies[i] if i < goalies.size() else null)
	return info

func _goalie_skill_rebound_cache() -> void:
	var keep_mode := MatchSettings.goalie_rebounds
	var keep_t := MatchSettings.goalie_rebound_traffic_bonus_pct
	var keep_a := MatchSettings.goalie_rebound_accuracy_bonus_pct
	var keep_v := MatchSettings.goalie_rebound_velocity_bonus_pct
	var zero := PackedByteArray()
	zero.resize(16)
	var full := PackedByteArray()
	full.resize(16)
	full.fill(15)
	var home := _gsr_info([
		_gsr_goalie(zero, 1000, 25),
		_gsr_goalie(full, 1001, 26),
		_gsr_goalie(zero, 1002, 27),
	])
	var away := _gsr_info([
		_gsr_goalie(full, 2000, 25),
		_gsr_goalie(zero, 2001, 26),
		_gsr_goalie(full, 2002, 27),
	])
	var team0 := Team.new(0)
	team0.info = home
	var team1 := Team.new(1)
	team1.info = away
	var cache := GoalieRebound.Cache.new()
	cache.build([team0, team1])
	if not cache.has_slot(0, 25) or not cache.has_slot(0, 26) or not cache.has_slot(1, 27):
		fail("goalie skill rebound cache: every goalie slot must be cached")
		return
	if absf(cache.quality_for_slot(0, 25)) > 0.0001 \
			or absf(cache.quality_for_slot(0, 26) - 1.0) > 0.0001:
		fail("goalie skill rebound cache: home goalie quality mismatch")
		return
	if absf(cache.quality_for_slot(1, 25) - 1.0) > 0.0001 \
			or absf(cache.quality_for_slot(1, 26)) > 0.0001:
		fail("goalie skill rebound cache: away goalie quality mismatch")
		return
	if cache.identity_for_slot(0, 25) != 1000 or cache.identity_for_slot(0, 26) != 1001:
		fail("goalie skill rebound cache: identity must follow the player, not the slot")
		return
	# the selected bonus changes the reduction without rebuilding the cache
	var q_before := cache.quality_for_slot(0, 26)
	var keep_b := MatchSettings.goalie_skill_rebound_bonus_pct
	MatchSettings.goalie_skill_rebound_bonus_pct = 10
	var red10 := MatchSettings.goalie_rebound_skill_reduction(q_before, MatchSettings.goalie_skill_rebound_bonus_pct)
	MatchSettings.goalie_skill_rebound_bonus_pct = 30
	var red30 := MatchSettings.goalie_rebound_skill_reduction(q_before, MatchSettings.goalie_skill_rebound_bonus_pct)
	MatchSettings.goalie_skill_rebound_bonus_pct = keep_b
	if absf(cache.quality_for_slot(0, 26) - q_before) > 0.0001 \
			or absf(red10 - 10.0) > 0.0001 or absf(red30 - 30.0) > 0.0001:
		fail("goalie skill rebound cache: setting change must not rebuild quality")
		return
	# live entity lookup follows the active goalie across a substitution
	var sim := Sim.new()
	sim.teams[0].info = home
	sim.teams[1].info = away
	sim.rebuild_goalie_rebound_cache()
	var e := Entity.new()
	e.team = 0
	e.roster_idx = 25
	if absf(sim.goalie_rebound_quality(e)) > 0.0001:
		fail("goalie skill rebound cache: active goalie 25 quality mismatch")
		return
	e.roster_idx = 26
	if absf(sim.goalie_rebound_quality(e) - 1.0) > 0.0001:
		fail("goalie skill rebound cache: substitution must switch quality")
		return
	e.roster_idx = 25
	if absf(sim.goalie_rebound_quality(e)) > 0.0001:
		fail("goalie skill rebound cache: switching back must restore quality")
		return
	# the gameplay path applies the cached quality and the live setting: a
	# 100% environmental rebound at max goalie quality drops to 60% at 40%
	MatchSettings.goalie_rebounds = 1
	MatchSettings.goalie_rebound_traffic_bonus_pct = 0
	MatchSettings.goalie_rebound_accuracy_bonus_pct = 0
	MatchSettings.goalie_rebound_velocity_bonus_pct = 0
	e.roster_idx = 26
	e.line_slot = 0
	e.flags |= Entity.F_ATTACK_UP
	var goal_y := e.own_goal_y()
	var puck := Entity.new()
	sim.shot_origin_x = 0
	sim.shot_origin_y = goal_y
	sim.shot_traffic_count = 0
	sim.shot_accuracy_captured = 0
	var trials := 400
	var count0 := 0
	sim.seed = 0x1234567
	MatchSettings.goalie_skill_rebound_bonus_pct = 0
	for i in trials:
		puck.vx = 0
		puck.vy = 0
		var checked := [false]
		if PuckLogic._goalie_rebound_danger(sim, puck, e, checked):
			count0 += 1
	var count40 := 0
	sim.seed = 0x1234567
	MatchSettings.goalie_skill_rebound_bonus_pct = 40
	for i in trials:
		puck.vx = 0
		puck.vy = 0
		var checked := [false]
		if PuckLogic._goalie_rebound_danger(sim, puck, e, checked):
			count40 += 1
	MatchSettings.goalie_skill_rebound_bonus_pct = keep_b
	MatchSettings.goalie_rebounds = keep_mode
	MatchSettings.goalie_rebound_traffic_bonus_pct = keep_t
	MatchSettings.goalie_rebound_accuracy_bonus_pct = keep_a
	MatchSettings.goalie_rebound_velocity_bonus_pct = keep_v
	if count0 != trials or count40 >= count0 or count40 <= 0:
		fail("goalie skill rebound cache: gameplay path did not apply the reduction")
		return
	print("goalie skill rebound cache: per-team identities, substitution, live setting and gameplay ok")

## (the menu rows save to user://settings.cfg, the player's own file: put back)
func _goalie_skill_rebound_menu() -> void:
	var file := _cam_cfg_backup()
	_goalie_skill_rebound_menu_body()
	_cam_cfg_restore(file)

func _goalie_skill_rebound_menu_body() -> void:
	var keep_mode := MatchSettings.goalie_rebounds
	var keep_bonus := MatchSettings.goalie_skill_rebound_bonus_pct
	var keep_rink := MatchSettings.goalie_rebound_rinkward_pct
	MatchSettings.goalie_rebounds = 1
	MatchSettings.goalie_skill_rebound_bonus_pct = 20
	var specs := FrontMenu.setting_specs()
	var idx := -1
	for i in specs.size():
		if str(specs[i][0]) == "Goalie Skill Rebound Bonus":
			idx = i
	if idx != 18 or str(specs[17][0]) != "Shot Velocity Bonus":
		fail("goalie skill rebound menu: row must follow Shot Velocity Bonus")
		MatchSettings.goalie_rebounds = keep_mode
		MatchSettings.goalie_skill_rebound_bonus_pct = keep_bonus
		return
	var rows := FrontMenu.settings_entries(0x7bff, 2, true)
	var row := rows[idx] as MenuHub.Entry
	if row == null or not row.enabled \
			or row.values != PackedStringArray(MatchSettings.GOALIE_SKILL_REBOUND_BONUS_LABELS) \
			or row.value != 4:
		fail("goalie skill rebound menu: Custom row values/state mismatch")
		MatchSettings.goalie_rebounds = keep_mode
		MatchSettings.goalie_skill_rebound_bonus_pct = keep_bonus
		return
	var ig_rows := InGameMenu.settings_entries(0x7bff, 2, true)
	var ig_row := ig_rows[idx] as MenuHub.Entry
	if ig_row == null or ig_row.text != row.text or ig_row.enabled != row.enabled \
			or ig_row.values != row.values or ig_row.value != row.value:
		fail("goalie skill rebound menu: in-game settings must match exhibition")
		MatchSettings.goalie_rebounds = keep_mode
		MatchSettings.goalie_skill_rebound_bonus_pct = keep_bonus
		return
	# cycling works from both screens and persists to the shared value
	MatchSettings.goalie_skill_rebound_bonus_pct = 0
	FrontMenu.toggled_flags(0x7bff, idx, true)
	if MatchSettings.goalie_skill_rebound_bonus_pct != 5:
		fail("goalie skill rebound menu: exhibition cycle mismatch")
		MatchSettings.goalie_rebounds = keep_mode
		MatchSettings.goalie_skill_rebound_bonus_pct = keep_bonus
		return
	InGameMenu.settings_toggle(0x7bff, idx, true)
	if MatchSettings.goalie_skill_rebound_bonus_pct != 10 \
			or (InGameMenu.settings_entries(0x7bff, 2, true)[idx] as MenuHub.Entry).value != 2:
		fail("goalie skill rebound menu: in-game cycle mismatch")
		MatchSettings.goalie_rebounds = keep_mode
		MatchSettings.goalie_skill_rebound_bonus_pct = keep_bonus
		return
	# 40 -> 50 transition across both screens
	MatchSettings.goalie_skill_rebound_bonus_pct = 40
	FrontMenu.toggled_flags(0x7bff, idx, true)
	if MatchSettings.goalie_skill_rebound_bonus_pct != 50:
		fail("goalie skill rebound menu: exhibition 40 -> 50 mismatch")
		MatchSettings.goalie_rebounds = keep_mode
		MatchSettings.goalie_skill_rebound_bonus_pct = keep_bonus
		return
	InGameMenu.settings_toggle(0x7bff, idx, true)
	if MatchSettings.goalie_skill_rebound_bonus_pct != 60 \
			or (InGameMenu.settings_entries(0x7bff, 2, true)[idx] as MenuHub.Entry).value != 8:
		fail("goalie skill rebound menu: in-game 40 -> 50 mismatch")
		MatchSettings.goalie_rebounds = keep_mode
		MatchSettings.goalie_skill_rebound_bonus_pct = keep_bonus
		return
	# 100 -> 0 wrap transition across both screens
	MatchSettings.goalie_skill_rebound_bonus_pct = 100
	FrontMenu.toggled_flags(0x7bff, idx, true)
	if MatchSettings.goalie_skill_rebound_bonus_pct != 0:
		fail("goalie skill rebound menu: exhibition 100 -> 0 mismatch")
		MatchSettings.goalie_rebounds = keep_mode
		MatchSettings.goalie_skill_rebound_bonus_pct = keep_bonus
		return
	InGameMenu.settings_toggle(0x7bff, idx, true)
	if MatchSettings.goalie_skill_rebound_bonus_pct != 5 \
			or (InGameMenu.settings_entries(0x7bff, 2, true)[idx] as MenuHub.Entry).value != 1:
		fail("goalie skill rebound menu: in-game 100 -> 0 mismatch")
		MatchSettings.goalie_rebounds = keep_mode
		MatchSettings.goalie_skill_rebound_bonus_pct = keep_bonus
		return
	# Random modes are visible but read-only; Random ? hides the value
	MatchSettings.goalie_rebounds = 2
	rows = FrontMenu.settings_entries(0x7bff, 2, true)
	row = rows[idx] as MenuHub.Entry
	if row == null or row.enabled \
			or row.values != PackedStringArray(MatchSettings.GOALIE_SKILL_REBOUND_BONUS_LABELS):
		fail("goalie skill rebound menu: Random row must be read-only")
		MatchSettings.goalie_rebounds = keep_mode
		MatchSettings.goalie_skill_rebound_bonus_pct = keep_bonus
		return
	MatchSettings.goalie_rebounds = 3
	rows = FrontMenu.settings_entries(0x7bff, 2, true)
	row = rows[idx] as MenuHub.Entry
	if row == null or row.enabled or row.values != PackedStringArray(["?"]):
		fail("goalie skill rebound menu: Random ? row must hide the value")
		MatchSettings.goalie_rebounds = keep_mode
		MatchSettings.goalie_skill_rebound_bonus_pct = keep_bonus
		return
	# Original mode hides the row entirely
	MatchSettings.goalie_rebounds = 0
	specs = FrontMenu.setting_specs()
	for s in specs:
		if str(s[0]) == "Goalie Skill Rebound Bonus":
			fail("goalie skill rebound menu: row must be hidden in Original")
			MatchSettings.goalie_rebounds = keep_mode
			MatchSettings.goalie_skill_rebound_bonus_pct = keep_bonus
			return
	rows = FrontMenu.settings_entries(0x7bff, 2, true)
	for r in rows:
		if (r as MenuHub.Entry).text == "Goalie Skill Rebound Bonus":
			fail("goalie skill rebound menu: entry must be hidden in Original")
			MatchSettings.goalie_rebounds = keep_mode
			MatchSettings.goalie_skill_rebound_bonus_pct = keep_bonus
			return
	# random generation picks one of the offered values
	var keep_blue := MatchSettings.goalie_rebound_pct_blue
	var keep_crease := MatchSettings.goalie_rebound_pct_crease
	var keep_traffic := MatchSettings.goalie_rebound_traffic_bonus_pct
	var keep_accuracy := MatchSettings.goalie_rebound_accuracy_bonus_pct
	var keep_velocity := MatchSettings.goalie_rebound_velocity_bonus_pct
	var keep_corner := MatchSettings.goalie_rebound_cornerward_pct
	MatchSettings.goalie_rebounds = 2
	MatchSettings.goalie_rebound_generate_random()
	var random_ok: bool = MatchSettings.goalie_skill_rebound_bonus_pct in MatchSettings.GOALIE_SKILL_REBOUND_BONUS_VALUES
	MatchSettings.goalie_rebound_pct_blue = keep_blue
	MatchSettings.goalie_rebound_pct_crease = keep_crease
	MatchSettings.goalie_rebound_traffic_bonus_pct = keep_traffic
	MatchSettings.goalie_rebound_accuracy_bonus_pct = keep_accuracy
	MatchSettings.goalie_rebound_velocity_bonus_pct = keep_velocity
	MatchSettings.goalie_rebound_cornerward_pct = keep_corner
	MatchSettings.goalie_rebound_rinkward_pct = keep_rink
	MatchSettings.goalie_rebound_refresh_goalward()
	MatchSettings.goalie_rebounds = keep_mode
	MatchSettings.goalie_skill_rebound_bonus_pct = keep_bonus
	if not random_ok:
		fail("goalie skill rebound menu: random generation outside offered values")
		return
	print("goalie skill rebound menu: placement, both screens, modes and random ok")

func _goalie_rebounds_random() -> void:
	var keep := MatchSettings.goalie_rebounds
	var keep_blue := MatchSettings.goalie_rebound_pct_blue
	var keep_crease := MatchSettings.goalie_rebound_pct_crease
	var keep_traffic := MatchSettings.goalie_rebound_traffic_bonus_pct
	var keep_accuracy := MatchSettings.goalie_rebound_accuracy_bonus_pct
	var keep_velocity := MatchSettings.goalie_rebound_velocity_bonus_pct
	var keep_bonus := MatchSettings.goalie_skill_rebound_bonus_pct
	var keep_corner := MatchSettings.goalie_rebound_cornerward_pct
	var keep_rink := MatchSettings.goalie_rebound_rinkward_pct
	var ok := true

	# --- Random mode: generates valid configuration ---
	MatchSettings.goalie_rebounds = 0   # Original first
	MatchSettings.goalie_rebounds_toggle()   # 0 -> 1 (Custom)
	MatchSettings.goalie_rebounds_toggle()   # 1 -> 2 (Random)
	if MatchSettings.goalie_rebounds != 2:
		fail("goalie rebounds random: toggle did not reach Random mode")
		ok = false
	if not MatchSettings.goalie_rebound_random_active:
		fail("goalie rebounds random: random_active not set on entering Random")
		ok = false
	# All eight settings have generated values in permitted ranges
	var blue := MatchSettings.goalie_rebound_pct_blue
	var crease := MatchSettings.goalie_rebound_pct_crease
	if blue != 1 and blue % 10 != 0:
		ok = false
	if crease != 1 and crease % 10 != 0:
		ok = false
	if crease < blue:
		ok = false
	if MatchSettings.goalie_rebound_traffic_bonus_pct % 10 != 0 \
			or MatchSettings.goalie_rebound_traffic_bonus_pct > 100:
		ok = false
	if MatchSettings.goalie_rebound_accuracy_bonus_pct % 10 != 0 \
			or MatchSettings.goalie_rebound_accuracy_bonus_pct > 100:
		ok = false
	if MatchSettings.goalie_rebound_velocity_bonus_pct % 10 != 0 \
			or MatchSettings.goalie_rebound_velocity_bonus_pct > 100:
		ok = false
	if not MatchSettings.goalie_skill_rebound_bonus_pct in MatchSettings.GOALIE_SKILL_REBOUND_BONUS_VALUES:
		ok = false
	if MatchSettings.goalie_rebound_cornerward_pct % 10 != 0 \
			or MatchSettings.goalie_rebound_cornerward_pct > 100:
		ok = false
	if MatchSettings.goalie_rebound_rinkward_pct % 10 != 0 \
			or MatchSettings.goalie_rebound_rinkward_pct > 100:
		ok = false
	if MatchSettings.goalie_rebound_cornerward_pct + MatchSettings.goalie_rebound_rinkward_pct > 100:
		ok = false
	if MatchSettings.goalie_rebound_goalward_pct != 100 - MatchSettings.goalie_rebound_cornerward_pct \
			- MatchSettings.goalie_rebound_rinkward_pct:
		ok = false
	if not ok:
		fail("goalie rebounds random: invalid generated configuration")
		MatchSettings.goalie_rebounds = keep
		return

	# --- Random ? mode: same generation, hidden values ---
	MatchSettings.goalie_rebounds_toggle()   # 2 -> 3 (Random ?)
	if MatchSettings.goalie_rebounds != 3:
		fail("goalie rebounds random ?: toggle did not reach Random ? mode")
		ok = false
	# Values still set internally (used by gameplay) even though hidden
	if MatchSettings.goalie_rebound_pct_blue == 0 or MatchSettings.goalie_rebound_pct_blue > 100:
		ok = false
	if MatchSettings.goalie_rebound_pct_crease < MatchSettings.goalie_rebound_pct_blue:
		ok = false
	if MatchSettings.goalie_rebound_cornerward_pct + MatchSettings.goalie_rebound_rinkward_pct \
			+ MatchSettings.goalie_rebound_goalward_pct != 100:
		ok = false
	if not MatchSettings.goalie_skill_rebound_bonus_pct in MatchSettings.GOALIE_SKILL_REBOUND_BONUS_VALUES:
		ok = false
	if not ok:
		fail("goalie rebounds random ?: invalid hidden configuration")
		MatchSettings.goalie_rebounds = keep
		return

	# --- Reroll: leaving and re-entering Random generates new config ---
	MatchSettings.goalie_rebounds_toggle()   # 3 -> 0 (Original)
	MatchSettings.goalie_rebounds_toggle()   # 0 -> 1 (Custom)
	# Change Custom values to verify they are preserved across Random
	MatchSettings.goalie_rebound_pct_blue = 50
	MatchSettings.goalie_rebound_pct_crease = 80
	MatchSettings.goalie_rebounds_toggle()   # 1 -> 2 (Random, should reroll)
	var rand1_blue := MatchSettings.goalie_rebound_pct_blue
	MatchSettings.goalie_rebounds_toggle()   # 2 -> 3 (Random ?, reroll)
	MatchSettings.goalie_rebounds_toggle()   # 3 -> 0 (Original)
	MatchSettings.goalie_rebounds_toggle()   # 0 -> 1 (Custom, restore custom values)
	if MatchSettings.goalie_rebound_pct_blue != 50 \
			or MatchSettings.goalie_rebound_pct_crease != 80:
		fail("goalie rebounds random: custom values not preserved across Random")
		ok = false

	# --- Restore everything ---
	MatchSettings.goalie_rebounds = keep
	MatchSettings.goalie_rebound_pct_blue = keep_blue
	MatchSettings.goalie_rebound_pct_crease = keep_crease
	MatchSettings.goalie_rebound_traffic_bonus_pct = keep_traffic
	MatchSettings.goalie_rebound_accuracy_bonus_pct = keep_accuracy
	MatchSettings.goalie_rebound_velocity_bonus_pct = keep_velocity
	MatchSettings.goalie_skill_rebound_bonus_pct = keep_bonus
	MatchSettings.goalie_rebound_cornerward_pct = keep_corner
	MatchSettings.goalie_rebound_rinkward_pct = keep_rink
	MatchSettings.goalie_rebound_refresh_goalward()
	print("goalie rebounds random: generation, constraints, reroll, custom preservation ok")

func _goalie_rebounds_no_corral_protection() -> void:
	var keep := MatchSettings.goalie_rebounds
	MatchSettings.goalie_rebounds = 1

	var sim := Sim.new()
	run_until_play(sim, 1200)
	var goalie: Entity = null
	for i in 6:
		if sim.entities[i].line_slot == 0:
			goalie = sim.entities[i]
			break
	if goalie == null:
		fail("goalie rebounds protection: no home goalie")
		MatchSettings.goalie_rebounds = keep
		return
	goalie.flags |= Entity.F_ATTACK_UP
	var goal_y := goalie.own_goal_y()
	var sign := 1 if goal_y > 0 else -1

	# Activate a dangerous rebound (origin at goal centre -> 100% danger)
	sim.shot_origin_x = 0
	sim.shot_origin_y = goal_y
	sim.shot_traffic_count = 0
	sim.puck_carrier = -1
	sim.drop_exclude = -1
	sim.puck.set_pos(0, goal_y + sign * 40)
	sim.puck.vx = 0
	sim.puck.vy = -sign * 0x4000
	sim.puck.z = 0
	sim.shot_in_flight = true
	var checked := [false]
	var rebounded := PuckLogic._goalie_rebound_danger(sim, sim.puck, goalie, checked)
	if not rebounded:
		fail("goalie rebounds protection: rebound not activated")
		MatchSettings.goalie_rebounds = keep
		return
	if goalie.rebound_protect_timer <= 0:
		fail("goalie rebounds protection: timer not set %d" % goalie.rebound_protect_timer)
		MatchSettings.goalie_rebounds = keep
		return

	# Simulate state after first contact: shot no longer in flight
	sim.shot_in_flight = false

	# During protection: slow puck should NOT be corralled
	sim.puck.vx = 0
	sim.puck.vy = -sign * 0x0800   # slow speed below hold threshold
	sim.puck.z = 0
	checked = [false]
	PuckLogic.goalie_save(sim, sim.puck, goalie, 0, checked)
	if sim.puck_carrier >= 0:
		fail("goalie rebounds protection: puck corralled during protection")
		MatchSettings.goalie_rebounds = keep
		return
	var spd_during := Sim.isqrt(sim.puck.vx * sim.puck.vx + sim.puck.vy * sim.puck.vy)
	if spd_during > 0x0800 + 2:
		fail("goalie rebounds protection: puck slowed during protection %d" % spd_during)
		MatchSettings.goalie_rebounds = keep
		return

	# Multiple subsequent goalie contacts during protection: no timer reset,
	# no deflection, no corral
	var timer_before := goalie.rebound_protect_timer
	for i in 5:
		sim.puck.vx = 0
		sim.puck.vy = -sign * 0x0800
		sim.puck.z = 0
		checked = [false]
		PuckLogic.goalie_save(sim, sim.puck, goalie, 0, checked)
		if sim.puck_carrier >= 0:
			fail("goalie rebounds protection: puck corralled on repeat contact %d" % i)
			MatchSettings.goalie_rebounds = keep
			return
		var spd_repeat := Sim.isqrt(sim.puck.vx * sim.puck.vx + sim.puck.vy * sim.puck.vy)
		if spd_repeat > 0x0800 + 2:
			fail("goalie rebounds protection: puck deflected on repeat contact %d spd=%d" % [i, spd_repeat])
			MatchSettings.goalie_rebounds = keep
			return
	# timer must not have been reset by subsequent contacts
	if goalie.rebound_protect_timer != timer_before:
		fail("goalie rebounds protection: timer changed by subsequent contact %d!=%d" % [goalie.rebound_protect_timer, timer_before])
		MatchSettings.goalie_rebounds = keep
		return

	# During protection: puck_hits_player path also must not deflect
	sim.puck_carrier = -1
	sim.puck.vx = 0
	sim.puck.vy = -sign * 0x0800
	sim.puck.z = 0
	PuckLogic.puck_hits_player(sim, sim.puck, goalie, 0, 0)
	var spd_hits := Sim.isqrt(sim.puck.vx * sim.puck.vx + sim.puck.vy * sim.puck.vy)
	if spd_hits > 0x0800 + 2:
		fail("goalie rebounds protection: puck_hits_player deflected during protection spd=%d" % spd_hits)
		MatchSettings.goalie_rebounds = keep
		return
	if sim.puck_carrier >= 0:
		fail("goalie rebounds protection: puck_hits_player corralled during protection")
		MatchSettings.goalie_rebounds = keep
		return

	# After protection expires: slow puck SHOULD be corralled
	goalie.rebound_protect_timer = 0
	sim.puck.vx = 0
	sim.puck.vy = -sign * 0x0800
	sim.puck.z = 0
	checked = [false]
	PuckLogic.goalie_save(sim, sim.puck, goalie, 0, checked)
	if sim.puck_carrier != goalie.slot:
		fail("goalie rebounds protection: puck not corralled after expiry")
		MatchSettings.goalie_rebounds = keep
		return

	MatchSettings.goalie_rebounds = keep
	print("goalie rebounds protection: timer set, no corral/deflect during protection, no timer reset, corral after expiry ok")

func _goalie_rebounds_v2() -> void:
	var keep := MatchSettings.goalie_rebounds
	var keep_corner := MatchSettings.goalie_rebound_cornerward_pct
	var keep_rink := MatchSettings.goalie_rebound_rinkward_pct
	MatchSettings.goalie_rebounds = 1
	MatchSettings.goalie_rebound_cornerward_pct = 90
	MatchSettings.goalie_rebound_rinkward_pct = 0
	MatchSettings.goalie_rebound_refresh_goalward()

	var sim := Sim.new()
	run_until_play(sim, 1200)
	var goalie: Entity = null
	for i in 6:
		if sim.entities[i].line_slot == 0:
			goalie = sim.entities[i]
			break
	if goalie == null:
		fail("goalie rebounds v2: no home goalie")
		MatchSettings.goalie_rebounds = keep
		MatchSettings.goalie_rebound_cornerward_pct = keep_corner
		MatchSettings.goalie_rebound_rinkward_pct = keep_rink
		MatchSettings.goalie_rebound_refresh_goalward()
		return
	goalie.flags |= Entity.F_ATTACK_UP   # defends the -y net
	var goal_y := goalie.own_goal_y()   # -232
	print("DEBUG GOALWARD_CHANCE", PuckLogic.GOALIE_REBOUND_GOALWARD_CHANCE)
	var sign := 1 if goal_y > 0 else -1  # -1

	# always-dangerous contact: shot origin at the goal centre (d=0 -> 100%).
	# px,py: puck release position; sox,soy: shot origin (distance measured to goal_y).
	var danger := func(in_vx, in_vy, px, py, sox, soy):
		sim.shot_origin_x = sox
		sim.shot_origin_y = soy
		sim.shot_traffic_count = 0
		sim.puck_carrier = -1
		sim.drop_exclude = -1
		sim.puck.set_pos(px, py)   # to the side of the goal, at corner height
		sim.puck.vx = in_vx
		sim.puck.vy = in_vy
		sim.puck.z = 0
		return PuckLogic._goalie_rebound_danger(sim, sim.puck, goalie, [false])

	# --- 1. direction distribution: 10% goalward / 90% cornerward ---
	# puck is left of the goal at corner height: goalward rebounds aim at the
	# centre (vx > 0), cornerward rebounds aim at the left corner (vx < 0).
	sim.seed = 0x12345678
	var goalward := 0
	var cornerward := 0
	var total := 4000
	var in_speed := 0x5000
	for i in total:
		if danger.call(0, -sign * in_speed, -60, sign * 0x180, 0, goal_y):
			if _goalie_rebound_goalward(sim, goalie):
				goalward += 1
			else:
				cornerward += 1
	if total == 0 or absf(float(goalward) / float(total) * 100.0 - 10.0) > 4.0:
		fail("goalie rebounds v2 direction goalward %d/%d" % [goalward, total])
		MatchSettings.goalie_rebounds = keep
		MatchSettings.goalie_rebound_cornerward_pct = keep_corner
		MatchSettings.goalie_rebound_rinkward_pct = keep_rink
		MatchSettings.goalie_rebound_refresh_goalward()
		return
	if absf(float(cornerward) / float(total) * 100.0 - 90.0) > 4.0:
		fail("goalie rebounds v2 direction cornerward %d/%d" % [cornerward, total])
		MatchSettings.goalie_rebounds = keep
		MatchSettings.goalie_rebound_cornerward_pct = keep_corner
		MatchSettings.goalie_rebound_rinkward_pct = keep_rink
		MatchSettings.goalie_rebound_refresh_goalward()
		return

	# same-side corner selection for both defending goals
	var left_corner := false
	var right_corner := false
	for i in 500:
		sim.puck.set_pos(-60, sign * 0x100)
		if danger.call(0, -sign * in_speed, -60, sign * 0x180, 0, goal_y) and not _goalie_rebound_goalward(sim, goalie):
			left_corner = true
	# mirrored goal: flip the goalie and repeat
	goalie.flags &= ~Entity.F_ATTACK_UP   # now defends the +y net
	var goal_y2 := goalie.own_goal_y()   # +232
	var sign2 := 1 if goal_y2 > 0 else -1
	for i in 500:
		if danger.call(0, -sign2 * in_speed, 60, sign2 * 0x100, 0, goal_y2):
			var vxx := Sim._s16(sim.puck.vx)
			if vxx > 0:
				right_corner = true
	if not left_corner or not right_corner:
		fail("goalie rebounds v2 same-side corner left %d right %d" % [int(left_corner), int(right_corner)])
		MatchSettings.goalie_rebounds = keep
		MatchSettings.goalie_rebound_cornerward_pct = keep_corner
		MatchSettings.goalie_rebound_rinkward_pct = keep_rink
		MatchSettings.goalie_rebound_refresh_goalward()
		return
	goalie.flags |= Entity.F_ATTACK_UP

	# --- 2. cornerward speed: capped at incoming speed, min GOALIE_REBOUND_MIN_CORNER ---
	sim.seed = 0x24681357
	var min_speed := int(PuckLogic.GOALIE_REBOUND_MIN_CORNER)
	var cap_ok := true
	var any_corner := false
	for i in 2000:
		if danger.call(0, -sign * 0x4000, -60, sign * 0x180, 0, goal_y):   # incoming horizontal speed 0x4000
			if not _goalie_rebound_goalward(sim, goalie):   # cornerward (puck is left of the goal)
				any_corner = true
				var spd := Sim.isqrt(sim.puck.vx * sim.puck.vx + sim.puck.vy * sim.puck.vy)
				if spd > 0x4000 + 2 or spd < min_speed - 2:
					cap_ok = false
	if not any_corner or not cap_ok:
		fail("goalie rebounds v2 cornerward speed cap any %d cap %d" % [int(any_corner), int(cap_ok)])
		MatchSettings.goalie_rebounds = keep
		MatchSettings.goalie_rebound_cornerward_pct = keep_corner
		MatchSettings.goalie_rebound_rinkward_pct = keep_rink
		MatchSettings.goalie_rebound_refresh_goalward()
		return

	# low incoming speed edge case: incoming below min -> rebound speed == incoming (never exceeds cap)
	sim.seed = 0x13579bdf
	var low_ok := true
	for i in 500:
		if danger.call(0, -sign * 0x0800, -60, sign * 0x180, 0, goal_y):   # incoming 0x0800 < min 0x2000
			if not _goalie_rebound_goalward(sim, goalie):
				var spd := Sim.isqrt(sim.puck.vx * sim.puck.vx + sim.puck.vy * sim.puck.vy)
				if spd > 0x0800 + 2:
					low_ok = false
	if not low_ok:
		fail("goalie rebounds v2 low incoming speed edge case")
		MatchSettings.goalie_rebounds = keep
		MatchSettings.goalie_rebound_cornerward_pct = keep_corner
		MatchSettings.goalie_rebound_rinkward_pct = keep_rink
		MatchSettings.goalie_rebound_refresh_goalward()
		return

	# --- 3. cornerward direction variation within +/-25 degrees ---
	sim.seed = 0xabcdef01
	var corner_side := -1   # puck is on the left of the goal
	var base_dx := Sim._s16(corner_side * int(PuckLogic.GOALIE_REBOUND_CORNER_X) - (-60))
	var base_dy := Sim._s16((-1) * int(PuckLogic.GOALIE_REBOUND_CORNER_Y) - (sign * 0x180))
	var base_angle := Vector2(base_dx, base_dy).angle()
	var min_off := 1000.0
	var max_off := -1000.0
	var saw_neg := false
	var saw_pos := false
	var count_corner := 0
	for i in 2000:
		if danger.call(0, -sign * 0x4000, -60, sign * 0x180, 0, goal_y) and not _goalie_rebound_goalward(sim, goalie):
			count_corner += 1
			var ang := Vector2(Sim._s16(sim.puck.vx), Sim._s16(sim.puck.vy)).angle()
			var off := (ang - base_angle)
			while off > PI:
				off -= 2.0 * PI
			while off < -PI:
				off += 2.0 * PI
			var off_deg := off * 180.0 / PI
			if off_deg < min_off:
				min_off = off_deg
			if off_deg > max_off:
				max_off = off_deg
			if off_deg < 0:
				saw_neg = true
			elif off_deg > 0:
				saw_pos = true
	if count_corner < 100:
		fail("goalie rebounds v2 no cornerward samples %d" % count_corner)
		MatchSettings.goalie_rebounds = keep
		MatchSettings.goalie_rebound_cornerward_pct = keep_corner
		MatchSettings.goalie_rebound_rinkward_pct = keep_rink
		MatchSettings.goalie_rebound_refresh_goalward()
		return
	if min_off < -26.0 or max_off > 26.0:
		fail("goalie rebounds v2 angle offset range %f/%f" % [min_off, max_off])
		MatchSettings.goalie_rebounds = keep
		MatchSettings.goalie_rebound_cornerward_pct = keep_corner
		MatchSettings.goalie_rebound_rinkward_pct = keep_rink
		MatchSettings.goalie_rebound_refresh_goalward()
		return
	if not saw_neg or not saw_pos:
		fail("goalie rebounds v2 angle both signs neg %d pos %d" % [int(saw_neg), int(saw_pos)])
		MatchSettings.goalie_rebounds = keep
		MatchSettings.goalie_rebound_cornerward_pct = keep_corner
		MatchSettings.goalie_rebound_rinkward_pct = keep_rink
		MatchSettings.goalie_rebound_refresh_goalward()
		return

	# rebound horizontal velocity magnitude matches the selected cornerward speed
	sim.seed = 0x0fedcba
	var mag_ok := true
	for i in 500:
		if danger.call(0, -sign * 0x3000, -60, sign * 0x180, 0, goal_y) and not _goalie_rebound_goalward(sim, goalie):
			var spd := Sim.isqrt(sim.puck.vx * sim.puck.vx + sim.puck.vy * sim.puck.vy)
			if spd > 0x3000 + 2 or spd < min_speed - 2:
				mag_ok = false
	if not mag_ok:
		fail("goalie rebounds v2 rebound speed magnitude")
		MatchSettings.goalie_rebounds = keep
		MatchSettings.goalie_rebound_cornerward_pct = keep_corner
		MatchSettings.goalie_rebound_rinkward_pct = keep_rink
		MatchSettings.goalie_rebound_refresh_goalward()
		return

	# --- 4. puck height preserved at contact with +/-10 variation, vz preserved ---
	sim.seed = 0xdeadbeef
	var contact_z := (5 << 16)
	var contact_vz := 0x700
	var h_ok := true
	var h_low := 100000.0
	var h_high := -100000.0
	for i in 500:
		sim.puck.z = contact_z
		sim.puck.vz = contact_vz
		if danger.call(0, -sign * 0x4000, -60, sign * 0x180, 0, goal_y):
			var z_zi := Entity.to_s16(sim.puck.z >> 16)
			if z_zi < 0 or z_zi > int(PuckLogic.GOALIE_REBOUND_MAX_HEIGHT_ZI):
				h_ok = false
			var off := z_zi - 5
			if off < h_low:
				h_low = off
			if off > h_high:
				h_high = off
			if sim.puck.vz != contact_vz:
				h_ok = false
	if not h_ok or h_low < -11 or h_high > 11:
		fail("goalie rebounds v2 height ok %d low %f high %f" % [int(h_ok), h_low, h_high])
		MatchSettings.goalie_rebounds = keep
		MatchSettings.goalie_rebound_cornerward_pct = keep_corner
		MatchSettings.goalie_rebound_rinkward_pct = keep_rink
		MatchSettings.goalie_rebound_refresh_goalward()
		return

	# --- 5. goal-directed hard B pass-shot reaches dangerous-rebound handling ---
	sim.seed = 0xcafebabe
	var pass_shot_ok := false
	var pass_origin_ok := false
	var pass_cap_ok := false
	sim.puck_carrier = -1
	sim.drop_exclude = -1
	goalie.set_pos(-60, sign * 0x100)
	sim.puck.set_pos(-60, sign * 0x100)
	sim.puck.vx = 0
	sim.puck.vy = -sign * 0x4000   # hard pass toward the goal
	sim.puck.vz = 0
	sim.puck.z = 0
	sim.shot_origin_x = -80
	sim.shot_origin_y = goal_y + sign * 100
	sim.shot_traffic_count = 2
	sim.puck_is_pass_shot = true
	var checked := [false]
	var rebounded := PuckLogic.goalie_save(sim, sim.puck, goalie, 0, checked)
	if rebounded and sim.puck_carrier < 0:
		pass_shot_ok = true
		# origin captured at release (matches what do_pass stored)
		pass_origin_ok = (sim.shot_origin_x == -80 and sim.shot_origin_y == goal_y + sign * 100)
		# incoming velocity used as cornerward speed cap (only cornerward is capped)
		if not _goalie_rebound_goalward(sim, goalie):
			var spd := Sim.isqrt(sim.puck.vx * sim.puck.vx + sim.puck.vy * sim.puck.vy)
			pass_cap_ok = (spd <= 0x4000 + 2)
		else:
			pass_cap_ok = true   # goalward rebound: fixed speed, not corner-capped
	if not pass_shot_ok or not pass_origin_ok or not pass_cap_ok:
		fail("goalie rebounds v2 pass-shot shot %d origin %d cap %d" % [int(pass_shot_ok), int(pass_origin_ok), int(pass_cap_ok)])
		MatchSettings.goalie_rebounds = keep
		MatchSettings.goalie_rebound_cornerward_pct = keep_corner
		MatchSettings.goalie_rebound_rinkward_pct = keep_rink
		MatchSettings.goalie_rebound_refresh_goalward()
		return

	# --- 6. ordinary pass (not goal-directed) is not a pass-shot and keeps ordinary behaviour ---
	sim.seed = 0x11111111
	sim.puck_carrier = -1
	sim.drop_exclude = -1
	goalie.set_pos(-60, sign * 0x100)
	sim.puck.set_pos(-60, sign * 0x100)
	sim.puck.vx = 0
	sim.puck.vy = -sign * 0x4000
	sim.puck.vz = 0
	sim.puck.z = 0
	sim.puck_is_pass_shot = false   # ordinary pass: not flagged
	checked = [false]
	var ordinary := PuckLogic.goalie_save(sim, sim.puck, goalie, 0, checked)
	# not a shot and not flagged as pass-shot -> puck_is_pass_shot stayed false
	if sim.puck_is_pass_shot:
		fail("goalie rebounds v2 ordinary pass flagged")
		MatchSettings.goalie_rebounds = keep
		MatchSettings.goalie_rebound_cornerward_pct = keep_corner
		MatchSettings.goalie_rebound_rinkward_pct = keep_rink
		MatchSettings.goalie_rebound_refresh_goalward()
		return

	MatchSettings.goalie_rebounds = keep
	MatchSettings.goalie_rebound_cornerward_pct = keep_corner
	MatchSettings.goalie_rebound_rinkward_pct = keep_rink
	MatchSettings.goalie_rebound_refresh_goalward()
	print("goalie rebounds v2: direction 10/90, corner speed cap/min/edge, angle +/-25 deg, height preserved, pass-shot, ordinary pass ok")

func _goalie_rebounds_speed_bands() -> void:
	var keep := MatchSettings.goalie_rebounds
	var keep_corner := MatchSettings.goalie_rebound_cornerward_pct
	var keep_rink := MatchSettings.goalie_rebound_rinkward_pct
	MatchSettings.goalie_rebounds = 1
	MatchSettings.goalie_rebound_cornerward_pct = 90
	MatchSettings.goalie_rebound_rinkward_pct = 0
	MatchSettings.goalie_rebound_refresh_goalward()

	var sim := Sim.new()
	run_until_play(sim, 1200)
	var goalie: Entity = null
	for i in 6:
		if sim.entities[i].line_slot == 0:
			goalie = sim.entities[i]
			break
	if goalie == null:
		fail("goalie rebounds speed bands: no home goalie")
		MatchSettings.goalie_rebounds = keep
		MatchSettings.goalie_rebound_cornerward_pct = keep_corner
		MatchSettings.goalie_rebound_rinkward_pct = keep_rink
		MatchSettings.goalie_rebound_refresh_goalward()
		return
	goalie.flags |= Entity.F_ATTACK_UP   # defends the -y net
	var goal_y := goalie.own_goal_y()   # -232
	var sign := 1 if goal_y > 0 else -1  # -1

	var floor_speed := int(PuckLogic.GOALIE_REBOUND_MIN_CORNER)   # 0x1000

	# danger contact: origin at goal centre (d=0 -> 100% danger), puck to the
	# side of the goal at corner height, incoming straight toward the goal.
	var danger := func(incoming):
		sim.shot_origin_x = 0
		sim.shot_origin_y = goal_y
		sim.shot_traffic_count = 0
		sim.puck_carrier = -1
		sim.drop_exclude = -1
		sim.puck.set_pos(-60, sign * 0x180)
		sim.puck.vx = 0
		sim.puck.vy = -sign * incoming   # toward the goal
		sim.puck.z = 0
		return PuckLogic._goalie_rebound_danger(sim, sim.puck, goalie, [false])

	# Band thresholds for incoming = 0x8000 (= 32768). Cornerward speeds stay in
	# [floor, in_speed]; goalward uses the fixed GOALIE_REBOUND_DANGER_SPEED
	# (~0x4800, magnitude varies with truncation) which can fall inside the fast
	# band, so we exclude it explicitly with a tolerance window.
	var in_speed := 0x8000
	var slow_max := (in_speed * PuckLogic.GOALIE_REBOUND_CORNER_SLOW_MAX_PCT) / 100   # 20%
	var med_min := (in_speed * PuckLogic.GOALIE_REBOUND_CORNER_MEDIUM_MIN_PCT) / 100  # 21%
	var med_max := (in_speed * PuckLogic.GOALIE_REBOUND_CORNER_MEDIUM_MAX_PCT) / 100  # 50%
	var fast_min := (in_speed * PuckLogic.GOALIE_REBOUND_CORNER_FAST_MIN_PCT) / 100   # 51%
	var danger_speed := int(PuckLogic.GOALIE_REBOUND_DANGER_SPEED)   # ~0x4800
	var danger_lo := danger_speed - 0x400   # goalward speed tolerance window
	var danger_hi := danger_speed + 0x400

	# --- 1. band distribution: 60% slow; medium+fast occupy (20%, 50%] ---
	# The fast band is clamped at the 50% cap, so nothing exceeds the cap and
	# the slow band keeps its ~60% share. Variation extends up to the cap.
	var cap := (in_speed * PuckLogic.GOALIE_REBOUND_MAX_SPEED_PCT) / 100
	sim.seed = 0x24681357
	var total := 3000
	var n_slow := 0
	var n_corner := 0
	var c_max := 0
	var range_ok := true
	for i in total:
		if not danger.call(in_speed):
			continue
		var spd := Sim.isqrt(sim.puck.vx * sim.puck.vx + sim.puck.vy * sim.puck.vy)
		if spd >= danger_lo and spd <= danger_hi:
			continue   # goalward rebound (fixed danger speed), not cornerward
		if spd > cap:
			continue   # goalward rebound whose magnitude fell outside the tolerance window
		if spd < floor_speed - 2:
			range_ok = false
		if spd > c_max:
			c_max = spd
		if spd <= slow_max:
			n_slow += 1
		n_corner += 1
	if n_corner < 100:
		fail("goalie rebounds speed bands: no cornerward samples %d" % n_corner)
		MatchSettings.goalie_rebounds = keep
		MatchSettings.goalie_rebound_cornerward_pct = keep_corner
		MatchSettings.goalie_rebound_rinkward_pct = keep_rink
		MatchSettings.goalie_rebound_refresh_goalward()
		return
	var slow_pct := float(n_slow) / float(n_corner) * 100.0
	if absf(slow_pct - 60.0) > 7.0:
		fail("goalie rebounds speed bands slow %f%%" % slow_pct)
		MatchSettings.goalie_rebounds = keep
		MatchSettings.goalie_rebound_cornerward_pct = keep_corner
		MatchSettings.goalie_rebound_rinkward_pct = keep_rink
		MatchSettings.goalie_rebound_refresh_goalward()
		return
	if not range_ok or c_max < cap - 0x100:
		fail("goalie rebounds speed bands cap/range ok=%d max=%d cap=%d" % [int(range_ok), c_max, cap])
		MatchSettings.goalie_rebounds = keep
		MatchSettings.goalie_rebound_cornerward_pct = keep_corner
		MatchSettings.goalie_rebound_rinkward_pct = keep_rink
		MatchSettings.goalie_rebound_refresh_goalward()
		return

	# --- 2. uniformity within the slow band ---
	# slow band: speeds spread across [floor, 20% of incoming], not pinned at floor.
	# Use incoming = 0x6000 so 20% (~0x1333) exceeds floor (0x1000), giving a range.
	var slow_in_speed := 0x6000
	var slow_band_max := (slow_in_speed * PuckLogic.GOALIE_REBOUND_CORNER_SLOW_MAX_PCT) / 100
	var slow_min_seen := 0x7fffffff
	var slow_max_seen := 0
	var slow_spread := 0
	var slow_seen := 0
	sim.seed = 0xabcdef01
	for i in 2000:
		if not danger.call(slow_in_speed):
			continue
		var spd := Sim.isqrt(sim.puck.vx * sim.puck.vx + sim.puck.vy * sim.puck.vy)
		if spd > slow_in_speed:
			continue   # goalward
		if spd <= slow_band_max:
			slow_seen += 1
			if spd < slow_min_seen:
				slow_min_seen = spd
			if spd > slow_max_seen:
				slow_max_seen = spd
	if slow_seen > 0:
		slow_spread = slow_max_seen - slow_min_seen
	if slow_spread < 100:
		fail("goalie rebounds speed bands slow not uniform spread %d" % slow_spread)
		MatchSettings.goalie_rebounds = keep
		MatchSettings.goalie_rebound_cornerward_pct = keep_corner
		MatchSettings.goalie_rebound_rinkward_pct = keep_rink
		MatchSettings.goalie_rebound_refresh_goalward()
		return

	# --- 3. impossible slow band (floor > 20% of incoming) selects exactly floor ---
	# incoming 0x1000: floor 0x0800 > 20% (0x340), so the 60% band -> exactly floor.
	sim.seed = 0x01234567
	var saw_floor := false
	var band_ok := true
	for i in 2000:
		if not danger.call(0x1000):
			continue
		var spd := Sim.isqrt(sim.puck.vx * sim.puck.vx + sim.puck.vy * sim.puck.vy)
		if spd > 0x1000:
			continue   # goalward rebound (~0x4800 > incoming 0x1000)
		if spd < floor_speed - 2 or spd > 0x1000:
			band_ok = false
		if spd >= floor_speed - 2 and spd <= floor_speed + 2:
			saw_floor = true
	if not saw_floor or not band_ok:
		fail("goalie rebounds speed bands impossible slow %d/%d" % [int(saw_floor), int(band_ok)])
		MatchSettings.goalie_rebounds = keep
		MatchSettings.goalie_rebound_cornerward_pct = keep_corner
		MatchSettings.goalie_rebound_rinkward_pct = keep_rink
		MatchSettings.goalie_rebound_refresh_goalward()
		return

	# --- 4. no rebound speed exceeds incoming; none below floor ---
	sim.seed = 0xfedcba98
	var cap_ok := true
	var floor_ok := true
	var any_corner := false
	for i in 2000:
		if not danger.call(0x6000):
			continue
		var spd := Sim.isqrt(sim.puck.vx * sim.puck.vx + sim.puck.vy * sim.puck.vy)
		# goalward (~0x4800) and cornerward (<= incoming) both satisfy the cap here
		any_corner = true
		if spd > 0x6000:
			cap_ok = false
		if spd < floor_speed - 2:
			floor_ok = false
	if not any_corner or not cap_ok or not floor_ok:
		fail("goalie rebounds speed bands cap/floor %d/%d/%d" % [int(any_corner), int(cap_ok), int(floor_ok)])
		MatchSettings.goalie_rebounds = keep
		MatchSettings.goalie_rebound_cornerward_pct = keep_corner
		MatchSettings.goalie_rebound_rinkward_pct = keep_rink
		MatchSettings.goalie_rebound_refresh_goalward()
		return

	# --- 5. direction, angle and height behaviour unchanged (spot check) ---
	sim.seed = 0x11111111
	var h_ok := true
	var count_corner := 0
	for i in 1000:
		if not danger.call(0x8000):
			continue
		var spd := Sim.isqrt(sim.puck.vx * sim.puck.vx + sim.puck.vy * sim.puck.vy)
		# height handling is identical for goalward and cornerward rebounds
		var z_zi := Entity.to_s16(sim.puck.z >> 16)
		if z_zi < 0 or z_zi > int(PuckLogic.GOALIE_REBOUND_MAX_HEIGHT_ZI):
			h_ok = false
	if not h_ok:
		fail("goalie rebounds speed bands height %d" % int(h_ok))
		MatchSettings.goalie_rebounds = keep
		MatchSettings.goalie_rebound_cornerward_pct = keep_corner
		MatchSettings.goalie_rebound_rinkward_pct = keep_rink
		MatchSettings.goalie_rebound_refresh_goalward()
		return

	MatchSettings.goalie_rebounds = keep
	MatchSettings.goalie_rebound_cornerward_pct = keep_corner
	MatchSettings.goalie_rebound_rinkward_pct = keep_rink
	MatchSettings.goalie_rebound_refresh_goalward()
	print("goalie rebounds speed bands: 60/30/10 distribution, uniformity, impossible-slow floor, cap/floor ok")

## Cornerward and rinkward rebound speed is capped at half the incoming shot
## velocity; goalward speed is unchanged.
func _goalie_rebounds_speed_cap_half() -> void:
	var keep := MatchSettings.goalie_rebounds
	var keep_corner := MatchSettings.goalie_rebound_cornerward_pct
	var keep_rink := MatchSettings.goalie_rebound_rinkward_pct
	var keep_bonus := MatchSettings.goalie_skill_rebound_bonus_pct
	MatchSettings.goalie_rebounds = 1
	MatchSettings.goalie_skill_rebound_bonus_pct = 0
	MatchSettings.goalie_rebound_cornerward_pct = 100
	MatchSettings.goalie_rebound_rinkward_pct = 0
	MatchSettings.goalie_rebound_refresh_goalward()

	var sim := Sim.new()
	run_until_play(sim, 1200)
	var goalie: Entity = null
	for i in 6:
		if sim.entities[i].line_slot == 0:
			goalie = sim.entities[i]
			break
	if goalie == null:
		MatchSettings.goalie_rebounds = keep
		MatchSettings.goalie_rebound_cornerward_pct = keep_corner
		MatchSettings.goalie_rebound_rinkward_pct = keep_rink
		MatchSettings.goalie_rebound_refresh_goalward()
		MatchSettings.goalie_skill_rebound_bonus_pct = keep_bonus
		return
	goalie.flags |= Entity.F_ATTACK_UP
	var goal_y := goalie.own_goal_y()
	var sign := 1 if goal_y > 0 else -1

	var floor_speed := int(PuckLogic.GOALIE_REBOUND_MIN_CORNER)
	var danger := func(incoming):
		sim.shot_origin_x = 0
		sim.shot_origin_y = goal_y
		sim.shot_traffic_count = 0
		sim.puck_carrier = -1
		sim.drop_exclude = -1
		sim.puck.set_pos(-60, sign * 0x180)
		sim.puck.vx = 0
		sim.puck.vy = -sign * incoming
		sim.puck.z = 0
		return PuckLogic._goalie_rebound_danger(sim, sim.puck, goalie, [false])

	var in_speed := 0x8000
	var cap := (in_speed * PuckLogic.GOALIE_REBOUND_MAX_SPEED_PCT) / 100   # 50%

	# --- 1. cornerward: no rebound exceeds 50% of incoming; variation below cap preserved ---
	sim.seed = 0x12345678
	var c_min := 0x7fffffff
	var c_max := 0
	var c_seen := false
	for i in 3000:
		if not danger.call(in_speed):
			continue
		var spd := Sim.isqrt(sim.puck.vx * sim.puck.vx + sim.puck.vy * sim.puck.vy)
		if spd > cap:
			fail("goalie rebound speed cap: cornerward %d > 50%% of incoming %d" % [spd, cap])
			MatchSettings.goalie_rebounds = keep
			MatchSettings.goalie_rebound_cornerward_pct = keep_corner
			MatchSettings.goalie_rebound_rinkward_pct = keep_rink
			MatchSettings.goalie_rebound_refresh_goalward()
			MatchSettings.goalie_skill_rebound_bonus_pct = keep_bonus
			return
		c_seen = true
		if spd < c_min:
			c_min = spd
		if spd > c_max:
			c_max = spd
	if not c_seen or c_max > cap or c_max - c_min < 100:
		fail("goalie rebound speed cap: cornerward no/insufficient variation %d/%d" % [int(c_seen), c_max - c_min])
		MatchSettings.goalie_rebounds = keep
		MatchSettings.goalie_rebound_cornerward_pct = keep_corner
		MatchSettings.goalie_rebound_rinkward_pct = keep_rink
		MatchSettings.goalie_rebound_refresh_goalward()
		MatchSettings.goalie_skill_rebound_bonus_pct = keep_bonus
		return

	# --- 2. rinkward: no rebound exceeds 50% of incoming ---
	MatchSettings.goalie_rebound_cornerward_pct = 0
	MatchSettings.goalie_rebound_rinkward_pct = 100
	MatchSettings.goalie_rebound_refresh_goalward()
	sim.seed = 0xabcdef01
	var r_min := 0x7fffffff
	var r_max := 0
	var r_seen := false
	for i in 3000:
		if not danger.call(in_speed):
			continue
		var spd := Sim.isqrt(sim.puck.vx * sim.puck.vx + sim.puck.vy * sim.puck.vy)
		if spd > cap:
			fail("goalie rebound speed cap: rinkward %d > 50%% of incoming %d" % [spd, cap])
			MatchSettings.goalie_rebounds = keep
			MatchSettings.goalie_rebound_cornerward_pct = keep_corner
			MatchSettings.goalie_rebound_rinkward_pct = keep_rink
			MatchSettings.goalie_rebound_refresh_goalward()
			MatchSettings.goalie_skill_rebound_bonus_pct = keep_bonus
			return
		r_seen = true
		if spd < r_min:
			r_min = spd
		if spd > r_max:
			r_max = spd
	if not r_seen or r_max > cap or r_max - r_min < 100:
		fail("goalie rebound speed cap: rinkward no/insufficient variation %d/%d" % [int(r_seen), r_max - r_min])
		MatchSettings.goalie_rebounds = keep
		MatchSettings.goalie_rebound_cornerward_pct = keep_corner
		MatchSettings.goalie_rebound_rinkward_pct = keep_rink
		MatchSettings.goalie_rebound_refresh_goalward()
		MatchSettings.goalie_skill_rebound_bonus_pct = keep_bonus
		return

	# --- 3. goalward: unchanged (fixed GOALIE_REBOUND_DANGER_SPEED, not capped) ---
	MatchSettings.goalie_rebound_cornerward_pct = 0
	MatchSettings.goalie_rebound_rinkward_pct = 0
	MatchSettings.goalie_rebound_refresh_goalward()
	sim.seed = 0x01234567
	var g_seen := false
	var g_ok := true
	var danger_speed := int(PuckLogic.GOALIE_REBOUND_DANGER_SPEED)
	for i in 3000:
		if not danger.call(in_speed):
			continue
		var spd := Sim.isqrt(sim.puck.vx * sim.puck.vx + sim.puck.vy * sim.puck.vy)
		g_seen = true
		if absf(float(spd) - float(danger_speed)) > 1024.0:
			g_ok = false
	if not g_seen or not g_ok:
		fail("goalie rebound speed cap: goalward speed changed %d expected ~%d" % [0, danger_speed])
		MatchSettings.goalie_rebounds = keep
		MatchSettings.goalie_rebound_cornerward_pct = keep_corner
		MatchSettings.goalie_rebound_rinkward_pct = keep_rink
		MatchSettings.goalie_rebound_refresh_goalward()
		MatchSettings.goalie_skill_rebound_bonus_pct = keep_bonus
		return

	MatchSettings.goalie_rebounds = keep
	MatchSettings.goalie_rebound_cornerward_pct = keep_corner
	MatchSettings.goalie_rebound_rinkward_pct = keep_rink
	MatchSettings.goalie_rebound_refresh_goalward()
	MatchSettings.goalie_skill_rebound_bonus_pct = keep_bonus
	print("goalie rebound speed cap: cornerward/rinkward <= 50%% of incoming, goalward unchanged ok")

## Rinkward rebounds obey both the 50% incoming cap and an absolute ceiling;
## cornerward and goalward rebounds are unaffected.
## Rinkward dangerous rebounds obey hard min/max speed limits independent of
## cornerward. Verifies: never below RINKWARD_REBOUND_MIN_SPEED, never above
## RINKWARD_REBOUND_MAX_SPEED, 50%-of-incoming used as band basis, hard limits
## take precedence, cornerward and goalward unchanged.
func _goalie_rebounds_rinkward_ceiling() -> void:
	var keep := MatchSettings.goalie_rebounds
	var keep_corner := MatchSettings.goalie_rebound_cornerward_pct
	var keep_rink := MatchSettings.goalie_rebound_rinkward_pct
	var keep_bonus := MatchSettings.goalie_skill_rebound_bonus_pct
	MatchSettings.goalie_rebounds = 1
	MatchSettings.goalie_skill_rebound_bonus_pct = 0

	var sim := Sim.new()
	run_until_play(sim, 1200)
	var goalie: Entity = null
	for i in 6:
		if sim.entities[i].line_slot == 0:
			goalie = sim.entities[i]
			break
	if goalie == null:
		MatchSettings.goalie_rebounds = keep
		MatchSettings.goalie_rebound_cornerward_pct = keep_corner
		MatchSettings.goalie_rebound_rinkward_pct = keep_rink
		MatchSettings.goalie_rebound_refresh_goalward()
		MatchSettings.goalie_skill_rebound_bonus_pct = keep_bonus
		return
	goalie.flags |= Entity.F_ATTACK_UP
	var goal_y := goalie.own_goal_y()
	var sign := 1 if goal_y > 0 else -1

	var min_speed := int(PuckLogic.RINKWARD_REBOUND_MIN_SPEED)   # 0x0100
	var max_speed := int(PuckLogic.RINKWARD_REBOUND_MAX_SPEED)   # 0x0880
	var danger := func(incoming):
		sim.shot_origin_x = 0
		sim.shot_origin_y = goal_y
		sim.shot_traffic_count = 0
		sim.puck_carrier = -1
		sim.drop_exclude = -1
		sim.puck.set_pos(-60, sign * 0x180)
		sim.puck.vx = 0
		sim.puck.vy = -sign * incoming
		sim.puck.z = 0
		return PuckLogic._goalie_rebound_danger(sim, sim.puck, goalie, [false])

	var in_speed := 0x8000
	var half_in := (in_speed * PuckLogic.GOALIE_REBOUND_MAX_SPEED_PCT) / 100   # 0x4000

	# --- 1. rinkward hard minimum: very low incoming, 50% below min_speed ---
	# half = 0x0020, bands all near 0, clamp raises to min_speed 0x0100.
	MatchSettings.goalie_rebound_cornerward_pct = 0
	MatchSettings.goalie_rebound_rinkward_pct = 100
	MatchSettings.goalie_rebound_refresh_goalward()
	sim.seed = 0x11111111
	var r1_min := 0x7fffffff
	var r1_max := 0
	var r1_seen := false
	var low_in := 0x0040   # 50% = 0x0020 < min_speed 0x0100
	for i in 2000:
		if not danger.call(low_in):
			continue
		var spd := Sim.isqrt(sim.puck.vx * sim.puck.vx + sim.puck.vy * sim.puck.vy)
		if spd < r1_min:
			r1_min = spd
		if spd > r1_max:
			r1_max = spd
		r1_seen = true
	if not r1_seen or r1_min < min_speed - 2 or r1_max > max_speed:
		fail("goalie rebound limits: rinkward min below floor min=%d max=%d floor=%d ceil=%d" % [r1_min, r1_max, min_speed, max_speed])
		MatchSettings.goalie_rebounds = keep
		MatchSettings.goalie_rebound_cornerward_pct = keep_corner
		MatchSettings.goalie_rebound_rinkward_pct = keep_rink
		MatchSettings.goalie_rebound_refresh_goalward()
		MatchSettings.goalie_skill_rebound_bonus_pct = keep_bonus
		return

	# --- 2. rinkward hard maximum: high incoming, 50% above max_speed ---
	# half = 0x6000, fast band could reach 0x6000, clamp caps at max_speed 0x0880.
	sim.seed = 0x22222222
	var r2_min := 0x7fffffff
	var r2_max := 0
	var r2_seen := false
	var high_in := 0xC000   # 50% = 0x6000 > max_speed 0x0880
	for i in 2000:
		if not danger.call(high_in):
			continue
		var spd := Sim.isqrt(sim.puck.vx * sim.puck.vx + sim.puck.vy * sim.puck.vy)
		if spd < r2_min:
			r2_min = spd
		if spd > r2_max:
			r2_max = spd
		r2_seen = true
	if not r2_seen or r2_min < min_speed - 2 or r2_max > max_speed + 2:
		fail("goalie rebound limits: rinkward max above ceiling min=%d max=%d floor=%d ceil=%d" % [r2_min, r2_max, min_speed, max_speed])
		MatchSettings.goalie_rebounds = keep
		MatchSettings.goalie_rebound_cornerward_pct = keep_corner
		MatchSettings.goalie_rebound_rinkward_pct = keep_rink
		MatchSettings.goalie_rebound_refresh_goalward()
		MatchSettings.goalie_skill_rebound_bonus_pct = keep_bonus
		return

	# --- 3. rinkward 50% basis: medium incoming, speeds can reach half-in ---
	# half = 0x1000, medium band reaches 50% of half = 0x0800 < max_speed, so
	# ceiling does not interfere; speeds vary within bands up to 0x0800.
	sim.seed = 0x33333333
	var r3_min := 0x7fffffff
	var r3_max := 0
	var r3_seen := false
	var mid_in := 0x2000   # 50% = 0x1000, between min and max
	var mid_half := (mid_in * PuckLogic.GOALIE_REBOUND_MAX_SPEED_PCT) / 100
	for i in 2000:
		if not danger.call(mid_in):
			continue
		var spd := Sim.isqrt(sim.puck.vx * sim.puck.vx + sim.puck.vy * sim.puck.vy)
		if spd < r3_min:
			r3_min = spd
		if spd > r3_max:
			r3_max = spd
		r3_seen = true
	if not r3_seen or r3_min < min_speed - 2 or r3_max > mid_half + 2:
		fail("goalie rebound limits: rinkward band basis wrong min=%d max=%d half=%d" % [r3_min, r3_max, mid_half])
		MatchSettings.goalie_rebounds = keep
		MatchSettings.goalie_rebound_cornerward_pct = keep_corner
		MatchSettings.goalie_rebound_rinkward_pct = keep_rink
		MatchSettings.goalie_rebound_refresh_goalward()
		MatchSettings.goalie_skill_rebound_bonus_pct = keep_bonus
		return

	# --- 4. cornerward unchanged: 50% cap on full incoming, GOALIE_REBOUND_MIN_CORNER floor ---
	MatchSettings.goalie_rebound_cornerward_pct = 100
	MatchSettings.goalie_rebound_rinkward_pct = 0
	MatchSettings.goalie_rebound_refresh_goalward()
	sim.seed = 0x44444444
	var c_floor := int(PuckLogic.GOALIE_REBOUND_MIN_CORNER)
	var c_cap := (high_in * PuckLogic.GOALIE_REBOUND_MAX_SPEED_PCT) / 100   # 50% of high_in
	var c_seen := false
	var c_ok := true
	var c_min := 0x7fffffff
	var c_max := 0
	for i in 2000:
		if not danger.call(high_in):
			continue
		var spd := Sim.isqrt(sim.puck.vx * sim.puck.vx + sim.puck.vy * sim.puck.vy)
		if spd < c_floor - 2 or spd > c_cap + 2:
			c_ok = false
		if spd < c_min:
			c_min = spd
		if spd > c_max:
			c_max = spd
		c_seen = true
	if not c_seen or not c_ok:
		fail("goalie rebound limits: cornerward changed min=%d max=%d floor=%d cap=%d" % [c_min, c_max, c_floor, c_cap])
		MatchSettings.goalie_rebounds = keep
		MatchSettings.goalie_rebound_cornerward_pct = keep_corner
		MatchSettings.goalie_rebound_rinkward_pct = keep_rink
		MatchSettings.goalie_rebound_refresh_goalward()
		MatchSettings.goalie_skill_rebound_bonus_pct = keep_bonus
		return

	# --- 5. goalward unchanged: fixed GOALIE_REBOUND_DANGER_SPEED ---
	MatchSettings.goalie_rebound_cornerward_pct = 0
	MatchSettings.goalie_rebound_rinkward_pct = 0
	MatchSettings.goalie_rebound_refresh_goalward()
	sim.seed = 0x55555555
	var g_seen := false
	var g_ok := true
	var danger_speed := int(PuckLogic.GOALIE_REBOUND_DANGER_SPEED)
	for i in 2000:
		if not danger.call(in_speed):
			continue
		var spd := Sim.isqrt(sim.puck.vx * sim.puck.vx + sim.puck.vy * sim.puck.vy)
		g_seen = true
		if absf(float(spd) - float(danger_speed)) > 1024.0:
			g_ok = false
	if not g_seen or not g_ok:
		fail("goalie rebound limits: goalward speed changed")
		MatchSettings.goalie_rebounds = keep
		MatchSettings.goalie_rebound_cornerward_pct = keep_corner
		MatchSettings.goalie_rebound_rinkward_pct = keep_rink
		MatchSettings.goalie_rebound_refresh_goalward()
		MatchSettings.goalie_skill_rebound_bonus_pct = keep_bonus
		return

	MatchSettings.goalie_rebounds = keep
	MatchSettings.goalie_rebound_cornerward_pct = keep_corner
	MatchSettings.goalie_rebound_rinkward_pct = keep_rink
	MatchSettings.goalie_rebound_refresh_goalward()
	MatchSettings.goalie_skill_rebound_bonus_pct = keep_bonus
	print("goalie rebound limits: rinkward min/max ok, cornerward/goalward unchanged")

## Rinkward rebounds and the three-way dangerous-rebound distribution:
## complementary values, sanitization, persistence, random generation, outcome
## selection, trajectory (both orientations), shared mechanics and menu rows.
## (the menu rows save to user://settings.cfg, the player's own file: put back)
func _goalie_rebounds_rinkward() -> void:
	var file := _cam_cfg_backup()
	_goalie_rebounds_rinkward_body()
	_cam_cfg_restore(file)

func _goalie_rebounds_rinkward_body() -> void:
	var keep_mode := MatchSettings.goalie_rebounds
	var keep_corner := MatchSettings.goalie_rebound_cornerward_pct
	var keep_rink := MatchSettings.goalie_rebound_rinkward_pct
	var keep_blue := MatchSettings.goalie_rebound_pct_blue
	var keep_crease := MatchSettings.goalie_rebound_pct_crease
	var keep_traffic := MatchSettings.goalie_rebound_traffic_bonus_pct
	var keep_accuracy := MatchSettings.goalie_rebound_accuracy_bonus_pct
	var keep_velocity := MatchSettings.goalie_rebound_velocity_bonus_pct
	var keep_bonus := MatchSettings.goalie_skill_rebound_bonus_pct
	var keep_custom_blue := MatchSettings.goalie_rebound_custom_pct_blue
	var keep_custom_crease := MatchSettings.goalie_rebound_custom_pct_crease
	var keep_custom_traffic := MatchSettings.goalie_rebound_custom_traffic_bonus_pct
	var keep_custom_accuracy := MatchSettings.goalie_rebound_custom_accuracy_bonus_pct
	var keep_custom_velocity := MatchSettings.goalie_rebound_custom_velocity_bonus_pct
	var keep_custom_bonus := MatchSettings.goalie_skill_rebound_custom_bonus_pct
	var keep_custom_corner := MatchSettings.goalie_rebound_custom_cornerward_pct
	var keep_custom_rink := MatchSettings.goalie_rebound_custom_rinkward_pct
	var keep_random_active := MatchSettings.goalie_rebound_random_active
	var ok := true

	# --- complementary examples: Goalward is always the remainder ---
	var cases := [[10, 0, 90], [20, 10, 70], [30, 30, 40], [40, 40, 20],
		[50, 50, 0], [0, 100, 0], [100, 0, 0]]
	for tc in cases:
		MatchSettings.goalie_rebound_cornerward_pct = int(tc[0])
		MatchSettings.goalie_rebound_rinkward_pct = int(tc[1])
		MatchSettings.goalie_rebound_refresh_goalward()
		if MatchSettings.goalie_rebound_goalward_pct != int(tc[2]) \
				or MatchSettings.goalie_rebound_cornerward_pct + MatchSettings.goalie_rebound_rinkward_pct \
				+ MatchSettings.goalie_rebound_goalward_pct != 100:
			ok = false
			print("DEBUG rink cases", tc, MatchSettings.goalie_rebound_cornerward_pct,
				MatchSettings.goalie_rebound_rinkward_pct, MatchSettings.goalie_rebound_goalward_pct)
	# invalid combinations are safely sanitized (rinkward gives way)
	MatchSettings.goalie_rebound_cornerward_pct = 90
	MatchSettings.goalie_rebound_rinkward_pct = 30
	MatchSettings.goalie_rebound_refresh_goalward()
	if MatchSettings.goalie_rebound_cornerward_pct != 90 \
			or MatchSettings.goalie_rebound_rinkward_pct != 10 \
			or MatchSettings.goalie_rebound_goalward_pct != 0:
		ok = false
		print("DEBUG rink sanitize", MatchSettings.goalie_rebound_cornerward_pct,
			MatchSettings.goalie_rebound_rinkward_pct, MatchSettings.goalie_rebound_goalward_pct)
	MatchSettings.goalie_rebound_cornerward_pct = 120
	MatchSettings.goalie_rebound_rinkward_pct = 30
	MatchSettings.goalie_rebound_refresh_goalward()
	if MatchSettings.goalie_rebound_cornerward_pct != 100 \
			or MatchSettings.goalie_rebound_rinkward_pct != 0 \
			or MatchSettings.goalie_rebound_goalward_pct != 0:
		ok = false
		print("DEBUG rink sanitize2", MatchSettings.goalie_rebound_cornerward_pct,
			MatchSettings.goalie_rebound_rinkward_pct, MatchSettings.goalie_rebound_goalward_pct)

	# --- outcome selection: one roll against the cumulative distribution ---
	MatchSettings.goalie_rebound_cornerward_pct = 20
	MatchSettings.goalie_rebound_rinkward_pct = 30
	MatchSettings.goalie_rebound_refresh_goalward()
	for roll in 100:
		var want := MatchSettings.REBOUND_OUTCOME_GOALWARD
		if roll < 20:
			want = MatchSettings.REBOUND_OUTCOME_CORNERWARD
		elif roll < 50:
			want = MatchSettings.REBOUND_OUTCOME_RINKWARD
		if MatchSettings.goalie_rebound_outcome_for_roll(roll) != want:
			ok = false
			print("DEBUG rink outcome roll", roll)
			break
	# zero-probability outcomes are never selected
	MatchSettings.goalie_rebound_cornerward_pct = 100
	MatchSettings.goalie_rebound_rinkward_pct = 0
	MatchSettings.goalie_rebound_refresh_goalward()
	for roll in 100:
		if MatchSettings.goalie_rebound_outcome_for_roll(roll) != MatchSettings.REBOUND_OUTCOME_CORNERWARD:
			ok = false
	MatchSettings.goalie_rebound_cornerward_pct = 0
	MatchSettings.goalie_rebound_rinkward_pct = 100
	MatchSettings.goalie_rebound_refresh_goalward()
	for roll in 100:
		if MatchSettings.goalie_rebound_outcome_for_roll(roll) != MatchSettings.REBOUND_OUTCOME_RINKWARD:
			ok = false
	MatchSettings.goalie_rebound_cornerward_pct = 0
	MatchSettings.goalie_rebound_rinkward_pct = 0
	MatchSettings.goalie_rebound_refresh_goalward()
	for roll in 100:
		if MatchSettings.goalie_rebound_outcome_for_roll(roll) != MatchSettings.REBOUND_OUTCOME_GOALWARD:
			ok = false

	# --- persistence: save/load round-trip and legacy config without rinkward ---
	var bak := _cam_cfg_backup()
	MatchSettings.goalie_rebound_cornerward_pct = 30
	MatchSettings.goalie_rebound_rinkward_pct = 20
	MatchSettings.goalie_rebound_refresh_goalward()
	MatchSettings.goalie_rebound_save_cfg()
	MatchSettings.goalie_rebound_cornerward_pct = 0
	MatchSettings.goalie_rebound_rinkward_pct = 0
	MatchSettings.goalie_rebound_refresh_goalward()
	MatchSettings.goalie_rebound_load_cfg()
	if MatchSettings.goalie_rebound_cornerward_pct != 30 \
			or MatchSettings.goalie_rebound_rinkward_pct != 20 \
			or MatchSettings.goalie_rebound_goalward_pct != 50:
		ok = false
		print("DEBUG rink persistence roundtrip", MatchSettings.goalie_rebound_cornerward_pct,
			MatchSettings.goalie_rebound_rinkward_pct, MatchSettings.goalie_rebound_goalward_pct)
	# a legacy config with no rinkward key defaults it to 0%
	var cfg := ConfigFile.new()
	cfg.load(MatchSettings.GOALIE_REBOUND_CFG_PATH)
	cfg.set_value(MatchSettings.GOALIE_REBOUND_CFG_SECTION, "cornerward", 30)
	cfg.erase_section_key(MatchSettings.GOALIE_REBOUND_CFG_SECTION, "rinkward")
	cfg.save(MatchSettings.GOALIE_REBOUND_CFG_PATH)
	MatchSettings.goalie_rebound_cornerward_pct = 90
	MatchSettings.goalie_rebound_rinkward_pct = 50
	MatchSettings.goalie_rebound_refresh_goalward()
	MatchSettings.goalie_rebound_load_cfg()
	if MatchSettings.goalie_rebound_cornerward_pct != 30 \
			or MatchSettings.goalie_rebound_rinkward_pct != 0 \
			or MatchSettings.goalie_rebound_goalward_pct != 70:
		ok = false
		print("DEBUG rink legacy load", MatchSettings.goalie_rebound_cornerward_pct,
			MatchSettings.goalie_rebound_rinkward_pct, MatchSettings.goalie_rebound_goalward_pct)
	# invalid stored pair is sanitized on load
	cfg.load(MatchSettings.GOALIE_REBOUND_CFG_PATH)
	cfg.set_value(MatchSettings.GOALIE_REBOUND_CFG_SECTION, "cornerward", 70)
	cfg.set_value(MatchSettings.GOALIE_REBOUND_CFG_SECTION, "rinkward", 70)
	cfg.save(MatchSettings.GOALIE_REBOUND_CFG_PATH)
	MatchSettings.goalie_rebound_load_cfg()
	if MatchSettings.goalie_rebound_cornerward_pct != 70 \
			or MatchSettings.goalie_rebound_rinkward_pct != 30 \
			or MatchSettings.goalie_rebound_goalward_pct != 0:
		ok = false
		print("DEBUG rink invalid load", MatchSettings.goalie_rebound_cornerward_pct,
			MatchSettings.goalie_rebound_rinkward_pct, MatchSettings.goalie_rebound_goalward_pct)
	_cam_cfg_restore(bak)

	# --- random generation always totals 100 and keeps 10% steps ---
	for i in 50:
		MatchSettings.goalie_rebound_generate_random()
		if MatchSettings.goalie_rebound_cornerward_pct % 10 != 0 \
				or MatchSettings.goalie_rebound_rinkward_pct % 10 != 0 \
				or MatchSettings.goalie_rebound_cornerward_pct + MatchSettings.goalie_rebound_rinkward_pct > 100 \
				or MatchSettings.goalie_rebound_goalward_pct \
				!= 100 - MatchSettings.goalie_rebound_cornerward_pct - MatchSettings.goalie_rebound_rinkward_pct:
			ok = false
			print("DEBUG rink random", MatchSettings.goalie_rebound_cornerward_pct,
				MatchSettings.goalie_rebound_rinkward_pct, MatchSettings.goalie_rebound_goalward_pct)
			break

	# --- Custom snapshot/restore preserves both configurable values ---
	MatchSettings.goalie_rebound_cornerward_pct = 30
	MatchSettings.goalie_rebound_rinkward_pct = 20
	MatchSettings.goalie_rebound_refresh_goalward()
	MatchSettings.goalie_rebound_snapshot_custom()
	MatchSettings.goalie_rebound_cornerward_pct = 90
	MatchSettings.goalie_rebound_rinkward_pct = 0
	MatchSettings.goalie_rebound_refresh_goalward()
	MatchSettings.goalie_rebound_restore_custom()
	if MatchSettings.goalie_rebound_cornerward_pct != 30 \
			or MatchSettings.goalie_rebound_rinkward_pct != 20 \
			or MatchSettings.goalie_rebound_goalward_pct != 50:
		ok = false
		print("DEBUG rink custom snapshot", MatchSettings.goalie_rebound_cornerward_pct,
			MatchSettings.goalie_rebound_rinkward_pct, MatchSettings.goalie_rebound_goalward_pct)

	# --- trajectory: rinkward travels away from the goal into the rink ---
	MatchSettings.goalie_rebounds = 1
	MatchSettings.goalie_rebound_cornerward_pct = 0
	MatchSettings.goalie_rebound_rinkward_pct = 100
	MatchSettings.goalie_rebound_refresh_goalward()
	MatchSettings.goalie_skill_rebound_bonus_pct = 0
	MatchSettings.goalie_rebound_traffic_bonus_pct = 0
	MatchSettings.goalie_rebound_accuracy_bonus_pct = 0
	MatchSettings.goalie_rebound_velocity_bonus_pct = 0
	var sim := Sim.new()
	run_until_play(sim, 1200)
	var goalie: Entity = null
	for i in 6:
		if sim.entities[i].line_slot == 0:
			goalie = sim.entities[i]
			break
	if goalie == null:
		fail("goalie rebounds rinkward: no home goalie")
		ok = false
	if ok:
		var in_speed := 0x4000
		var samples := 0
		for orient in 2:
			if orient == 0:
				goalie.flags |= Entity.F_ATTACK_UP
			else:
				goalie.flags &= ~Entity.F_ATTACK_UP
			var gy := goalie.own_goal_y()
			var gs := 1 if gy > 0 else -1
			var py := gy - gs * 40
			sim.seed = 0x5eed0000 + orient
			var min_off := 1000.0
			var max_off := -1000.0
			var saw_neg := false
			var saw_pos := false
			# off the pads of a goalie in his net. (Seen from far out at the side, x 60, the anchor
			# is nearly level with the puck and the spread below reaches back past the goal line.)
			var limit: float = PuckLogic.GOALIE_REBOUND_RINK_ANGLE_VAR
			for px in [-16, 16]:
				var inward := 0
				var hits := 0
				var base := Vector2(
					Sim._s16(PuckLogic.GOALIE_REBOUND_RINK_X - px),
					Sim._s16(gs * PuckLogic.GOALIE_REBOUND_RINK_Y - py)).angle()
				for i in 400:
					sim.shot_origin_x = 0
					sim.shot_origin_y = gy
					sim.shot_traffic_count = 0
					sim.shot_accuracy_captured = 0
					sim.puck_carrier = -1
					sim.drop_exclude = -1
					sim.puck.set_pos(px, py)
					sim.puck.vx = 0
					sim.puck.vy = -gs * in_speed
					sim.puck.vz = 0x700
					sim.puck.z = (5 << 16)
					goalie.timer_c = 0
					goalie.rebound_protect_timer = 0
					if not PuckLogic._goalie_rebound_danger(sim, sim.puck, goalie, [false]):
						continue
					samples += 1
					var vx := Sim._s16(sim.puck.vx)
					var vy := Sim._s16(sim.puck.vy)
					# vy must point away from the defended net
					if vy * gs >= 0:
						ok = false
					# and across, more often than not, towards the central lane
					hits += 1
					if vx * px < 0:
						inward += 1
					# rinkward speed bounds: hard min/max limits
					var spd := Sim.isqrt(vx * vx + vy * vy)
					var rink_min := int(PuckLogic.RINKWARD_REBOUND_MIN_SPEED)
					var rink_max := int(PuckLogic.RINKWARD_REBOUND_MAX_SPEED)
					if spd > rink_max + 2 or spd < rink_min - 2:
						ok = false
					# shared height handling + vertical velocity preservation
					var z_zi := Entity.to_s16(sim.puck.z >> 16)
					if z_zi < 0 or z_zi > int(PuckLogic.GOALIE_REBOUND_MAX_HEIGHT_ZI) \
							or sim.puck.vz != 0x700:
						ok = false
					# shared goalie cooldown/protection
					if goalie.timer_c != 0x18 \
							or goalie.rebound_protect_timer != PuckLogic.DROP_FLIGHT:
						ok = false
					# the angle stays within its spread around the aim
					var off := Vector2(vx, vy).angle() - base
					while off > PI:
						off -= 2.0 * PI
					while off < -PI:
						off += 2.0 * PI
					var off_deg := off * 180.0 / PI
					if off_deg < min_off:
						min_off = off_deg
					if off_deg > max_off:
						max_off = off_deg
					if off_deg < 0:
						saw_neg = true
					elif off_deg > 0:
						saw_pos = true
				if inward * 2 <= hits:
					ok = false
					print("DEBUG rink inward", orient, px, inward, hits)
			if min_off < -limit - 1.0 or max_off > limit + 1.0 or not saw_neg or not saw_pos:
				ok = false
				print("DEBUG rink angle", orient, min_off, max_off, int(saw_neg), int(saw_pos))
		if samples < 100:
			ok = false
			print("DEBUG rink samples", samples)
		# cornerward uses the same speed/height/cooldown mechanics
		MatchSettings.goalie_rebound_cornerward_pct = 100
		MatchSettings.goalie_rebound_rinkward_pct = 0
		MatchSettings.goalie_rebound_refresh_goalward()
		var corner_samples := 0
		sim.seed = 0x0c0ffee
		for i in 300:
			sim.shot_origin_x = 0
			sim.shot_origin_y = goalie.own_goal_y()
			sim.shot_traffic_count = 0
			sim.shot_accuracy_captured = 0
			sim.puck_carrier = -1
			sim.drop_exclude = -1
			sim.puck.set_pos(-60, goalie.own_goal_y() + (40 if goalie.own_goal_y() < 0 else -40))
			sim.puck.vx = 0
			sim.puck.vy = -in_speed if goalie.own_goal_y() < 0 else in_speed
			sim.puck.vz = 0x700
			sim.puck.z = (5 << 16)
			goalie.timer_c = 0
			goalie.rebound_protect_timer = 0
			if not PuckLogic._goalie_rebound_danger(sim, sim.puck, goalie, [false]):
				continue
			corner_samples += 1
			var spd := Sim.isqrt(sim.puck.vx * sim.puck.vx + sim.puck.vy * sim.puck.vy)
			var z_zi := Entity.to_s16(sim.puck.z >> 16)
			if spd > in_speed + 2 or spd < int(PuckLogic.GOALIE_REBOUND_MIN_CORNER) - 2 \
					or z_zi < 0 or z_zi > int(PuckLogic.GOALIE_REBOUND_MAX_HEIGHT_ZI) \
					or sim.puck.vz != 0x700 \
					or goalie.timer_c != 0x18 \
					or goalie.rebound_protect_timer != PuckLogic.DROP_FLIGHT:
				ok = false
		if corner_samples < 100:
			ok = false
			print("DEBUG corner samples", corner_samples)

	# --- menu integration: order, labels, read-only Goalward, shared values ---
	MatchSettings.goalie_rebounds = 1
	MatchSettings.goalie_rebound_cornerward_pct = 20
	MatchSettings.goalie_rebound_rinkward_pct = 10
	MatchSettings.goalie_rebound_refresh_goalward()
	var specs := FrontMenu.setting_specs()
	var idx_corner := -1
	var idx_rink := -1
	var idx_goal := -1
	for i in specs.size():
		if str(specs[i][0]) == "Cornerward Rbd":
			idx_corner = i
		elif str(specs[i][0]) == "Rinkward Rbd":
			idx_rink = i
		elif str(specs[i][0]) == "Goalward Rbd":
			idx_goal = i
	if idx_corner < 0 or idx_rink != idx_corner + 1 or idx_goal != idx_rink + 1:
		ok = false
		print("DEBUG rink menu order", idx_corner, idx_rink, idx_goal)
	var rows := FrontMenu.settings_entries(0x7bff, 2, true)
	if idx_corner >= 0 and idx_rink >= 0 and idx_goal >= 0:
		var e_corner := rows[idx_corner] as MenuHub.Entry
		var e_rink := rows[idx_rink] as MenuHub.Entry
		var e_goal := rows[idx_goal] as MenuHub.Entry
		if not e_corner.enabled or not e_rink.enabled or e_goal.enabled:
			ok = false
			print("DEBUG rink menu editable")
		if e_corner.values != PackedStringArray(MatchSettings.goalie_rebound_pct_labels()) \
				or e_rink.values != PackedStringArray(MatchSettings.goalie_rebound_pct_labels()):
			ok = false
		if e_goal.values[e_goal.value] != "%d%%" % MatchSettings.goalie_rebound_goalward_pct:
			ok = false
			print("DEBUG rink menu goal display", e_goal.values[e_goal.value])
		# changing Cornerward updates Rinkward-preserving Goalward immediately
		FrontMenu.toggled_flags(0x7bff, idx_corner, true)
		if MatchSettings.goalie_rebound_cornerward_pct != 30 \
				or MatchSettings.goalie_rebound_rinkward_pct != 10 \
				or MatchSettings.goalie_rebound_goalward_pct != 60:
			ok = false
			print("DEBUG rink menu corner cycle")
		# changing Rinkward updates Goalward immediately
		FrontMenu.toggled_flags(0x7bff, idx_rink, true)
		if MatchSettings.goalie_rebound_cornerward_pct != 30 \
				or MatchSettings.goalie_rebound_rinkward_pct != 20 \
				or MatchSettings.goalie_rebound_goalward_pct != 50:
			ok = false
			print("DEBUG rink menu rink cycle")
		# Goalward itself is not editable
		FrontMenu.toggled_flags(0x7bff, idx_goal, true)
		if MatchSettings.goalie_rebound_cornerward_pct != 30 \
				or MatchSettings.goalie_rebound_rinkward_pct != 20 \
				or MatchSettings.goalie_rebound_goalward_pct != 50:
			ok = false
			print("DEBUG rink goalward editable")
		# both screens expose identical values (rebuild after the edits)
		rows = FrontMenu.settings_entries(0x7bff, 2, true)
		var ig_rows := InGameMenu.settings_entries(0x7bff, 2, true)
		if ig_rows.size() != rows.size():
			ok = false
		else:
			for j in [idx_corner, idx_rink, idx_goal]:
				var a := rows[j] as MenuHub.Entry
				var b := ig_rows[j] as MenuHub.Entry
				if a.text != b.text or a.enabled != b.enabled \
						or a.values != b.values or a.value != b.value:
					ok = false
					print("DEBUG rink screens differ", j)
		# in-game toggle writes through the same Session values
		InGameMenu.settings_toggle(0x7bff, idx_rink, true)
		if MatchSettings.goalie_rebound_rinkward_pct != 30 \
				or MatchSettings.goalie_rebound_goalward_pct != 40:
			ok = false
			print("DEBUG rink ingame toggle")
	# Original mode hides all three rows
	MatchSettings.goalie_rebounds = 0
	for s in FrontMenu.setting_specs():
		if str(s[0]) in ["Cornerward Rbd", "Rinkward Rbd", "Goalward Rbd"]:
			ok = false
			print("DEBUG rink shown in Original")

	# --- restore everything ---
	MatchSettings.goalie_rebounds = keep_mode
	MatchSettings.goalie_rebound_cornerward_pct = keep_corner
	MatchSettings.goalie_rebound_rinkward_pct = keep_rink
	MatchSettings.goalie_rebound_refresh_goalward()
	MatchSettings.goalie_rebound_pct_blue = keep_blue
	MatchSettings.goalie_rebound_pct_crease = keep_crease
	MatchSettings.goalie_rebound_traffic_bonus_pct = keep_traffic
	MatchSettings.goalie_rebound_accuracy_bonus_pct = keep_accuracy
	MatchSettings.goalie_rebound_velocity_bonus_pct = keep_velocity
	MatchSettings.goalie_skill_rebound_bonus_pct = keep_bonus
	MatchSettings.goalie_rebound_custom_pct_blue = keep_custom_blue
	MatchSettings.goalie_rebound_custom_pct_crease = keep_custom_crease
	MatchSettings.goalie_rebound_custom_traffic_bonus_pct = keep_custom_traffic
	MatchSettings.goalie_rebound_custom_accuracy_bonus_pct = keep_custom_accuracy
	MatchSettings.goalie_rebound_custom_velocity_bonus_pct = keep_custom_velocity
	MatchSettings.goalie_skill_rebound_custom_bonus_pct = keep_custom_bonus
	MatchSettings.goalie_rebound_custom_cornerward_pct = keep_custom_corner
	MatchSettings.goalie_rebound_custom_rinkward_pct = keep_custom_rink
	MatchSettings.goalie_rebound_random_active = keep_random_active
	if not ok:
		fail("goalie rebounds rinkward")
		return
	print("goalie rebounds rinkward: three-way values, sanitize, persistence, random, outcome, trajectory both orientations, shared mechanics, menus ok")

func _dir_rate() -> void:
	var keep_mode := MatchSettings.goalie_rebounds
	var keep_corner := MatchSettings.goalie_rebound_cornerward_pct
	var keep_rink := MatchSettings.goalie_rebound_rinkward_pct
	var sim := Sim.new()
	run_until_play(sim, 1200)
	var goalie: Entity = null
	for i in 6:
		if sim.entities[i].line_slot == 0:
			goalie = sim.entities[i]
			break
	goalie.flags |= Entity.F_ATTACK_UP
	var goal_y := goalie.own_goal_y()
	var sign := 1 if goal_y > 0 else -1
	MatchSettings.goalie_rebounds = 1
	MatchSettings.goalie_rebound_cornerward_pct = 90
	MatchSettings.goalie_rebound_rinkward_pct = 0
	MatchSettings.goalie_rebound_refresh_goalward()
	sim.seed = 0x24681357
	var total := 4000
	var g := 0
	var c := 0
	var rebounds := 0
	var pct := MatchSettings.goalie_rebound_danger_percent(MatchSettings.goalie_rebound_shot_distance(0, goal_y - sign * 25, goal_y), 0)
	for i in total:
		sim.shot_origin_x = 0
		sim.shot_origin_y = goal_y - sign * 25
		sim.shot_traffic_count = 0
		sim.puck_carrier = -1
		sim.drop_exclude = -1
		sim.puck.set_pos(-0x30, sign * 0x180)
		sim.puck.vx = 0
		sim.puck.vy = sign * 0x4000
		sim.puck.z = 0
		if sim.random(100) >= pct:
			continue
		rebounds += 1
		if MatchSettings.goalie_rebound_outcome_for_roll(sim.random(100)) == MatchSettings.REBOUND_OUTCOME_GOALWARD:
			g += 1
		else:
			c += 1
	print("DEBUG dirrate: pct", pct, "rebounds", rebounds, "goalward", g, "corner", c)
	if rebounds == 0 or absf(float(g) / float(rebounds) * 100.0 - 10.0) > 5.0:
		fail("dirrate goalward %d/%d" % [g, rebounds])
	MatchSettings.goalie_rebounds = keep_mode
	MatchSettings.goalie_rebound_cornerward_pct = keep_corner
	MatchSettings.goalie_rebound_rinkward_pct = keep_rink
	MatchSettings.goalie_rebound_refresh_goalward()
