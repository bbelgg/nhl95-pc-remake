extends "res://tests/TestSuite.gd"
## GameplaySettingsTests: split out of the former single-file tests/run_tests.gd.
## The runner (tests/run_tests.gd) calls the entry points in the original order.

## Over Glass Shots: Original default, Off persistence in the setup trailer,
## menu placement, cycle, and old-league fallback.
func _nl_over_glass() -> void:
	var keep := MatchSettings.over_glass_shots
	if MatchSettings.OVER_GLASS_LABELS != ["Original", "Off"] \
			or MatchSettings.over_glass_for(0) != 0 or MatchSettings.over_glass_for(1) != 1 \
			or MatchSettings.over_glass_for(7) != 0:
		fail("over glass labels/sanitize")
		return
	var specs := FrontMenu.setting_specs()
	var rows := FrontMenu.settings_entries(0x7bff, 2, true)
	var custom := LeagueSetup.setting_keys(true)
	var gr_keep := MatchSettings.goalie_rebounds
	MatchSettings.goalie_rebounds = 1   # Custom mode for this test
	specs = FrontMenu.setting_specs()   # re-get specs with Custom mode
	rows = FrontMenu.settings_entries(0x7bff, 2, true)   # re-get rows with Custom mode
	if str(specs[10][0]) != "Over Glass Shots" \
			or str(specs[11][0]) != "Goalie Envelope" \
			or str(specs[12][0]) != "Goalie Rebounds" \
			or str(specs[13][0]) != "Blue Line" \
			or str(specs[14][0]) != "Goal Crease" \
			or str(specs[15][0]) != "Traffic Bonus Per Plr" \
			or str(specs[16][0]) != "Shot Accuracy Bonus" \
			or str(specs[17][0]) != "Shot Velocity Bonus" \
			or str(specs[18][0]) != "Goalie Skill Rebound Bonus" \
			or str(specs[19][0]) != "Cornerward Rbd" \
			or str(specs[20][0]) != "Rinkward Rbd" \
			or str(specs[21][0]) != "Goalward Rbd" \
			or str(specs[22][0]) != "Music" \
			or str(specs[23][0]) != "Sound" \
			or str(specs[24][0]) != "Digitized Speech" \
			or (rows[10] as MenuHub.Entry).values != PackedStringArray(MatchSettings.OVER_GLASS_LABELS) \
			or str(custom[custom.size() - 1]) != "speech" \
			or str(LeagueSetup.setting_keys(false)[LeagueSetup.setting_keys(false).size() - 1]) != "speech":
		fail("over glass row placement")
		return
	var st := LeagueSetup.default_state(0x7bff, false, MatchSettings.CAM_CLOSE)
	if int(st.get("over_glass", -1)) != 0:
		fail("over glass default not Original")
		return
	LeagueSetup.cycle_setting(st, "over_glass", 1)
	if LeagueSetup.over_glass_for(st) != 1 or int(st.get("over_glass", -1)) != 1:
		fail("over glass cycle Off")
		return
	LeagueSetup.cycle_setting(st, "over_glass", 1)
	if LeagueSetup.over_glass_for(st) != 0:
		fail("over glass cycle wrap")
		return
	# creation: Original leaves bit 2 clear, Off sets it without touching the
	# custom/random setup bits
	var src := LeagueScreens.sources(false)
	League.delete("NLGLASSORIG")
	var l0 := League.assemble_league("NLGLASSORIG", src, [0], true, Session.save_block(),
		0x7bff, false, MatchSettings.CAM_CLOSE, true, [0, 1], League.pinfo_create([0]),
		{"conf": 1, "div": 1, "cgames": 1, "dgames": 1}, {}, -1, 0, 0, 0, 0, 0)
	League.delete("NLGLASSORD")
	var l1 := League.assemble_league("NLGLASSORD", src, [0], true, Session.save_block(),
		0x7bff, false, MatchSettings.CAM_CLOSE, true, [0, 1], League.pinfo_create([0]),
		{"conf": 1, "div": 1, "cgames": 1, "dgames": 1}, {}, -1, 0, 0, 0, 0, 1)
	if l0.over_glass_shots() != 0 or (l0.game_set[0x77] & 4) != 0 \
			or l1.over_glass_shots() != 1 or (l1.game_set[0x77] & 4) == 0 \
			or (l1.game_set[0x77] & 3) != 3:
		League.delete("NLGLASSORIG")
		League.delete("NLGLASSORD")
		fail("over glass trailer bits")
		return
	# hub write-back and reopen persistence
	var fl := LeagueSetup.flags_for(st)
	League.store_runtime(l1, fl, false, MatchSettings.CAM_CLOSE, 0, 0, 0, 0, 1)
	l1.save()
	var back := League.open("NLGLASSORD")
	League.delete("NLGLASSORIG")
	League.delete("NLGLASSORD")
	if back == null or back.over_glass_shots() != 1 \
			or League.over_glass_shots_from_setup(back.game_set[0x77]) != 1:
		fail("over glass hub persistence")
		return
	# old trailerless league reads Original
	League.delete("NLGLASSOLD")
	var old := League.assemble_league("NLGLASSOLD", src, [0], true, Session.save_block(),
		0x7bff, false, MatchSettings.CAM_CLOSE, true, [0, 1], League.pinfo_create([0]),
		{"conf": 1, "div": 1, "cgames": 1, "dgames": 1})
	old.game_set.resize(0x75)
	old.save()
	var oldb := League.open("NLGLASSOLD")
	League.delete("NLGLASSOLD")
	if oldb == null or oldb.over_glass_shots() != 0:
		fail("old league over glass not Original")
		return
	if InGameMenu.settings_specs().size() != specs.size() \
			or InGameScreens.setting_index("Goalie Rebounds") < 0 \
			or InGameScreens.setting_index("Over Glass Shots") < 0:
		fail("over glass in-game row missing")
		MatchSettings.goalie_rebounds = gr_keep      # (else every later test plays with dangerous rebounds)
		return
	MatchSettings.over_glass_shots = 0
	InGameMenu.settings_toggle(0x7bff, InGameScreens.setting_index("Over Glass Shots"), true)
	if MatchSettings.over_glass_shots != 1:
		fail("over glass in-game toggle")
		MatchSettings.over_glass_shots = keep
		return
	var MainScript := load("res://view/Main.gd")
	var m = MainScript.new()
	m.config = {"option_flags": 0x7bff, "over_glass_shots": 1}
	m._read_settings()
	if MatchSettings.over_glass_shots != 1:
		fail("over glass Main setup did not read the option")
		m.queue_free()
		MatchSettings.over_glass_shots = keep
		return
	m.queue_free()
	MatchSettings.over_glass_shots = keep
	MatchSettings.goalie_rebounds = gr_keep
	print("over glass: labels, menus, default, trailer persistence, Main and fallback ok")

func _nl_goalie_rebounds() -> void:
	var keep := MatchSettings.goalie_rebounds
	var keep_accuracy := MatchSettings.goalie_rebound_accuracy_bonus_pct
	MatchSettings.goalie_rebounds = 0
	MatchSettings.goalie_rebound_accuracy_bonus_pct = 0
	if MatchSettings.GOALIE_REBOUNDS_LABELS != ["Original", "Custom", "Random", "Random ?"] \
			or MatchSettings.goalie_rebounds_for(0) != 0 or MatchSettings.goalie_rebounds_for(1) != 1 \
			or MatchSettings.goalie_rebounds_for(2) != 2 or MatchSettings.goalie_rebounds_for(3) != 3 \
			or MatchSettings.goalie_rebounds_for(7) != 0 \
			or MatchSettings.goalie_rebounds != 0:
		fail("goalie rebounds labels/sanitize")
		MatchSettings.goalie_rebounds = keep
		return
	var specs := FrontMenu.setting_specs()
	var rows := FrontMenu.settings_entries(0x7bff, 2, true)
	var idx := -1
	for i in specs.size():
		if str(specs[i][0]) == "Goalie Rebounds":
			idx = i
			break
	if idx != 12 or idx >= rows.size() \
			or (rows[idx] as MenuHub.Entry).values != PackedStringArray(MatchSettings.GOALIE_REBOUNDS_LABELS):
		fail("goalie rebounds menu row")
		MatchSettings.goalie_rebounds = keep
		return
	if InGameMenu.settings_specs().size() != specs.size() \
			or str(InGameMenu.settings_specs()[idx][0]) != "Goalie Rebounds":
		fail("goalie rebounds in-game row missing")
		MatchSettings.goalie_rebounds = keep
		return
	if FrontMenu.toggled_flags(0x7bff, idx, true) != 0x7bff or MatchSettings.goalie_rebounds != 1:
		fail("goalie rebounds exhibition toggle")
		MatchSettings.goalie_rebounds = keep
		return
	if FrontMenu.toggled_flags(0x7bff, idx, true) != 0x7bff or MatchSettings.goalie_rebounds != 2:
		fail("goalie rebounds exhibition toggle to random")
		MatchSettings.goalie_rebounds = keep
		return
	var keys := LeagueSetup.setting_keys(true)
	var gi := keys.find("goalie")
	if gi < 0 or keys.size() < gi + 2 or str(keys[gi + 1]) != "goalie_rebounds":
		fail("goalie rebounds league key order %s" % str(keys))
		MatchSettings.goalie_rebounds = keep
		return
	var st := LeagueSetup.default_state(0x7bff, false, MatchSettings.CAM_CLOSE, 0, 0, 0, 0, 0, 0, 1)
	if int(st.get("goalie_rebounds", -1)) != 1 or LeagueSetup.goalie_rebounds_for(st) != 1:
		fail("goalie rebounds default_state")
		MatchSettings.goalie_rebounds = keep
		return
	if LeagueSetup.cycle_setting(st, "goalie_rebounds", 1, 8) != 2 \
			or LeagueSetup.cycle_setting(st, "goalie_rebounds", -1, 8) != 1:
		fail("goalie rebounds cycle")
		MatchSettings.goalie_rebounds = keep
		return

	var src := LeagueScreens.sources(false)
	League.delete("NLGRO")
	var l0 := League.assemble_league("NLGRO", src, [0], true, Session.save_block(),
		0x7bff, false, MatchSettings.CAM_CLOSE, true, [0, 1], League.pinfo_create([0]),
		{"conf": 1, "div": 1, "cgames": 1, "dgames": 1}, {}, -1, 0, 0, 0, 0, 0, 0)
	League.delete("NLGRT")
	var l1 := League.assemble_league("NLGRT", src, [0], true, Session.save_block(),
		0x7bff, false, MatchSettings.CAM_CLOSE, true, [0, 1], League.pinfo_create([0]),
		{"conf": 1, "div": 1, "cgames": 1, "dgames": 1}, {}, -1, 0, 0, 0, 0, 0, 1)
	if l0.goalie_rebounds() != 0 or (l0.game_set[0x77] & 8) != 0 \
			or l1.goalie_rebounds() != 1 or (l1.game_set[0x77] & 8) == 0 \
			or (l1.game_set[0x77] & 3) != 3 or (l1.game_set[0x77] & 4) != 0:
		League.delete("NLGRO")
		League.delete("NLGRT")
		fail("goalie rebounds trailer bit")
		MatchSettings.goalie_rebounds = keep
		return
	League.store_runtime(l1, l1.option_flags, false, MatchSettings.CAM_CLOSE, 0, 0, 0, 0, 0, 1)
	l1.save()
	var back := League.open("NLGRT")
	League.delete("NLGRO")
	League.delete("NLGRT")
	if back == null or back.goalie_rebounds() != 1 \
			or League.goalie_rebounds_from_setup(back.game_set[0x77]) != 1:
		fail("goalie rebounds hub persistence")
		MatchSettings.goalie_rebounds = keep
		return
	League.delete("NLGROLD")
	var old := League.assemble_league("NLGROLD", src, [0], true, Session.save_block(),
		0x7bff, false, MatchSettings.CAM_CLOSE, true, [0, 1], League.pinfo_create([0]),
		{"conf": 1, "div": 1, "cgames": 1, "dgames": 1})
	old.game_set.resize(0x75)
	old.save()
	var oldb := League.open("NLGROLD")
	League.delete("NLGROLD")
	if oldb == null or oldb.goalie_rebounds() != 0:
		fail("old league goalie rebounds not Original")
		MatchSettings.goalie_rebounds = keep
		return
	var hub_rows := LeagueHub.hub_settings_rows(LeagueSetup.default_state(
		0x7bff, false, MatchSettings.CAM_CLOSE, 0, 0, 0, 0, 8, 0, 1), 8)
	var hidx := LeagueSetup.setting_keys(true).find("goalie_rebounds")
	if hidx < 0 or not str(hub_rows[hidx]).begins_with("Goalie Rebounds: "):
		fail("goalie rebounds hub row")
		MatchSettings.goalie_rebounds = keep
		return

	MatchSettings.goalie_rebounds = 0
	InGameMenu.settings_toggle(0x7bff, idx, true)
	if MatchSettings.goalie_rebounds != 1:
		fail("goalie rebounds in-game toggle")
		MatchSettings.goalie_rebounds = keep
		return
	var MainScript := load("res://view/Main.gd")
	var m = MainScript.new()
	m.config = {"option_flags": 0x7bff, "goalie_rebounds": 1}
	m._read_settings()
	if MatchSettings.goalie_rebounds != 1:
		fail("goalie rebounds Main setup did not read the option")
		m.queue_free()
		MatchSettings.goalie_rebounds = keep
		return
	m.queue_free()
	var md := {}
	FrontEnd.apply_match_defaults(md)
	if int(md.get("goalie_rebounds", -1)) != 1:
		fail("goalie rebounds match defaults %s" % str(md))
		MatchSettings.goalie_rebounds = keep
		return

	MatchSettings.goalie_rebounds = 0
	var sim := Sim.new()
	run_until_play(sim, 1200)
	var goalie: Entity = null
	for i in 6:
		if sim.entities[i].line_slot == 0:
			goalie = sim.entities[i]
			break
	if goalie == null:
		fail("goalie rebounds: no home goalie")
		MatchSettings.goalie_rebounds = keep
		return
	sim.save_clip_shown = true
	sim.last_shooter = 6
	goalie.flags |= Entity.F_ATTACK_UP

	if _goalie_rebound_contact(sim, goalie, 0, 0) or sim.puck_carrier != goalie.slot:
		fail("goalie rebounds Original corral changed")
		MatchSettings.goalie_rebounds = keep
		return
	if _goalie_rebound_contact(sim, goalie, 0, 0x7000) or sim.puck_carrier >= 0 \
			or absi(Sim._s16(sim.puck.vy)) > 0x1000 or absi(Sim._s16(sim.puck.vx)) > 0x1000:
		fail("goalie rebounds Original failed catch changed")
		MatchSettings.goalie_rebounds = keep
		return
	var rng_ref := Sim.new()
	rng_ref.seed = 0x12345678
	sim.seed = 0x12345678
	if _goalie_rebound_contact(sim, goalie, 0, 0):
		fail("goalie rebounds Original slow contact became dangerous")
		MatchSettings.goalie_rebounds = keep
		return
	if sim.random(0x1000) != rng_ref.random(0x1000):
		fail("goalie rebounds Original consumed extra randomness")
		MatchSettings.goalie_rebounds = keep
		return

	var shooter: Entity = null
	for i in 6:
		if sim.entities[i].line_slot > 0:
			shooter = sim.entities[i]
			break
	if shooter == null:
		fail("goalie rebounds shot-origin no home shooter")
		MatchSettings.goalie_rebounds = keep
		return
	shooter.shot_skill = 15
	sim.puck_carrier = shooter.slot
	sim.puck.set_pos(-0x28, 0x30)
	sim.pending_dir = 0
	sim.shot_power = 0xf
	PuckLogic.do_shot(sim, shooter)
	if not sim.shot_in_flight or sim.shot_origin_x != -0x28 or sim.shot_origin_y != 0x30:
		fail("goalie rebounds shot origin capture %d/%d" % [sim.shot_origin_x, sim.shot_origin_y])
		MatchSettings.goalie_rebounds = keep
		return
	sim.shot_in_flight = false
	sim.puck_carrier = -1

	MatchSettings.goalie_rebounds = 1
	keep_accuracy = MatchSettings.goalie_rebound_accuracy_bonus_pct
	MatchSettings.goalie_rebound_accuracy_bonus_pct = 0
	if absf(MatchSettings.goalie_rebound_danger_percent(MatchSettings.GOALIE_REBOUND_R_BLUE + 0.01)) > 0.001 \
		or absf(MatchSettings.goalie_rebound_danger_percent(MatchSettings.GOALIE_REBOUND_R_BLUE) - 1.0) > 0.001 \
		or absf(MatchSettings.goalie_rebound_danger_percent(MatchSettings.GOALIE_REBOUND_R_CREASE) - 10.0) > 0.001 \
		or absf(MatchSettings.goalie_rebound_danger_percent(
			(MatchSettings.GOALIE_REBOUND_R_BLUE + MatchSettings.GOALIE_REBOUND_R_CREASE) / 2.0) - 5.5) > 0.001 \
		or absf(MatchSettings.goalie_rebound_danger_percent(MatchSettings.GOALIE_REBOUND_R_CREASE / 2.0) - 55.0) > 0.001 \
		or absf(MatchSettings.goalie_rebound_danger_percent(0.0) - 100.0) > 0.001:
		fail("goalie rebounds probability curve")
		MatchSettings.goalie_rebound_accuracy_bonus_pct = keep_accuracy
		MatchSettings.goalie_rebounds = keep
		return
	for curve_goal_y in [Sim.GOAL_LINE_Y, -Sim.GOAL_LINE_Y]:
		var curve_sign: int = 1 if curve_goal_y > 0 else -1
		var curve_blue_y: int = curve_goal_y - curve_sign * (Sim.GOAL_LINE_Y - Sim.BLUE_LINE_Y)
		var curve_blue_d: float = MatchSettings.goalie_rebound_shot_distance(Sim.RINK_HALF_W, curve_blue_y, curve_goal_y)
		var curve_crease_y: int = curve_goal_y - curve_sign * int(MatchSettings.GOALIE_REBOUND_R_CREASE)
		var curve_crease_d: float = MatchSettings.goalie_rebound_shot_distance(0, curve_crease_y, curve_goal_y)
		if absf(curve_blue_d - MatchSettings.GOALIE_REBOUND_R_BLUE) > 0.001 \
				or absf(MatchSettings.goalie_rebound_danger_percent(curve_blue_d) - 1.0) > 0.001 \
				or absf(curve_crease_d - MatchSettings.GOALIE_REBOUND_R_CREASE) > 0.001 \
				or absf(MatchSettings.goalie_rebound_danger_percent(curve_crease_d) - 10.0) > 0.001:
			fail("goalie rebounds mirrored radius geometry %d" % curve_goal_y)
			MatchSettings.goalie_rebounds = keep
			return

	var prob_goal_y := goalie.own_goal_y()
	var prob_sign := 1 if prob_goal_y > 0 else -1
	# sample the base curve with no traffic so the distance curve alone is measured
	sim.shot_traffic_count = 0
	var beyond_y := prob_goal_y - prob_sign * (int(MatchSettings.GOALIE_REBOUND_R_BLUE) + 20)
	if _goalie_danger_count(sim, goalie, 0, beyond_y, 600) != 0:
		fail("goalie rebounds beyond R_blue produced danger")
		MatchSettings.goalie_rebounds = keep
		return
	var blue_hits := _goalie_danger_count(sim, goalie, Sim.RINK_HALF_W,
		prob_sign * Sim.BLUE_LINE_Y, 2000)
	if absf(float(blue_hits) / 20.0 - 1.0) > 5.0:
		fail("goalie rebounds R_blue share %d/2000" % blue_hits)
		MatchSettings.goalie_rebounds = keep
		return
	var crease_y := prob_goal_y - prob_sign * int(MatchSettings.GOALIE_REBOUND_R_CREASE)
	var crease_hits := _goalie_danger_count(sim, goalie, 0, crease_y, 2000)
	if absf(float(crease_hits) / 20.0 - 10.0) > 5.0:
		fail("goalie rebounds R_crease share %d/2000" % crease_hits)
		MatchSettings.goalie_rebounds = keep
		return
	var mid_dist := (MatchSettings.GOALIE_REBOUND_R_BLUE + MatchSettings.GOALIE_REBOUND_R_CREASE) / 2.0
	var mid_y := prob_goal_y - prob_sign * int(round(mid_dist))
	var mid_pct := MatchSettings.goalie_rebound_danger_percent(
		MatchSettings.goalie_rebound_shot_distance(0, mid_y, prob_goal_y))
	var mid_hits := _goalie_danger_count(sim, goalie, 0, mid_y, 2000)
	if absf(float(mid_hits) / 20.0 - mid_pct) > 5.0:
		fail("goalie rebounds interpolation share %d/2000" % mid_hits)
		MatchSettings.goalie_rebounds = keep
		return
	var inside_y := prob_goal_y - prob_sign * int(MatchSettings.GOALIE_REBOUND_R_CREASE / 2.0)
	var inside_pct := MatchSettings.goalie_rebound_danger_percent(
		MatchSettings.goalie_rebound_shot_distance(0, inside_y, prob_goal_y))
	var inside_hits := _goalie_danger_count(sim, goalie, 0, inside_y, 2000)
	if absf(float(inside_hits) / 20.0 - inside_pct) > 5.0:
		fail("goalie rebounds inside-crease share %d/2000" % inside_hits)
		MatchSettings.goalie_rebounds = keep
		return
	if _goalie_danger_count(sim, goalie, 0, prob_goal_y, 200) != 200:
		fail("goalie rebounds goal-centre chance not 100%")
		MatchSettings.goalie_rebound_accuracy_bonus_pct = keep_accuracy
		MatchSettings.goalie_rebounds = keep
		return

	# (no accuracy bonus from here on either: the shares below are the distance's alone, and
	# who took the last shot must not count)
	sim.seed = 0x24681357
	var total := 2000
	var slow_danger := 0
	var slow_caught := 0
	var slow_goalward := 0
	var slow_corner := 0
	var sgn := 1 if goalie.own_goal_y() > 0 else -1
	# (slow: a goalie holds on to a puck up to 0x32c8. Each contact on its own: for a while after
	# a dangerous rebound he may not take the puck)
	for i in total:
		goalie.rebound_protect_timer = 0
		if _goalie_rebound_contact_from(sim, goalie, 0, sgn * 0x3000, -0x30, sgn * 0x180,
				0, _goalie_crease_origin_y(goalie)):
			slow_danger += 1
			if Sim._s16(sim.puck.vx) > 0:
				slow_goalward += 1
			else:
				slow_corner += 1
		elif sim.puck_carrier == goalie.slot:
			slow_caught += 1
	if absf(float(slow_danger) / float(total) * 100.0 - 10.0) > 5.0:
		fail("goalie rebounds Custom slow-contact share %d/%d" % [slow_danger, total])
		MatchSettings.goalie_rebounds = keep
		return
	if slow_caught == 0:
		fail("goalie rebounds Custom left no corrals")
		MatchSettings.goalie_rebounds = keep
		return

	var fast_danger := 0
	var fast_ordinary := 0
	var fast_goalward := 0
	var fast_corner := 0
	for i in total:
		if _goalie_rebound_contact_from(sim, goalie, 0, sgn * 0x7000, -0x30, sgn * 0x180,
				0, _goalie_crease_origin_y(goalie)):
			fast_danger += 1
			if Sim._s16(sim.puck.vx) > 0:
				fast_goalward += 1
			else:
				fast_corner += 1
		elif sim.puck_carrier < 0:
			fast_ordinary += 1
	if absf(float(fast_danger) / float(total) * 100.0 - 10.0) > 5.0:
		fail("goalie rebounds Custom failed-catch share %d/%d" % [fast_danger, total])
		MatchSettings.goalie_rebounds = keep
		return
	if fast_ordinary == 0:
		fail("goalie rebounds Custom left no ordinary rebounds")
		MatchSettings.goalie_rebounds = keep
		return
	var combined := slow_danger + fast_danger
	if absf(float(combined) / float(total * 2) * 100.0 - 10.0) > 5.0:
		fail("goalie rebounds Custom combined share %d/%d" % [combined, total * 2])
		MatchSettings.goalie_rebounds = keep
		return

	var body_danger := 0
	var body_goalward := 0
	var body_corner := 0
	for i in 1000:
		if _goalie_rebound_contact_from(sim, goalie, 0, sgn * 0x4000, -0x30, sgn * 0x180,
				0, _goalie_crease_origin_y(goalie)):
			body_danger += 1
			if Sim._s16(sim.puck.vx) > 0:
				body_goalward += 1
			else:
				body_corner += 1
	if absf(float(body_danger) / 10.0 - 10.0) > 5.0:
		fail("goalie rebounds Custom body-catch share %d/1000" % body_danger)
		MatchSettings.goalie_rebounds = keep
		return
	var all_goalward := slow_goalward + fast_goalward + body_goalward
	var all_corner := slow_corner + fast_corner + body_corner
	var all_danger := all_goalward + all_corner
	if all_corner < all_danger * 70 / 100 or all_corner > all_danger * 95 / 100:
		fail("goalie rebounds Custom direction split %d/%d" % [all_goalward, all_corner])
		MatchSettings.goalie_rebounds = keep
		return

	var own_y := goalie.own_goal_y()
	var escape_ok := false
	for i in 1000:
		if _goalie_rebound_contact(sim, goalie, 0, 0) and _goalie_rebound_goalward(sim, goalie):
			var pvy := Sim._s16(sim.puck.vy)
			if (own_y < 0 and pvy < -PuckLogic.GOALIE_REBOUND_MIN_GOALWARD) \
					or (own_y > 0 and pvy > PuckLogic.GOALIE_REBOUND_MIN_GOALWARD):
				escape_ok = true
				break
	if not escape_ok:
		fail("goalie rebounds Custom no goalward dangerous rebound")
		MatchSettings.goalie_rebounds = keep
		return
	PuckLogic.predict_goal_line(sim)
	var pi := 0 if own_y > 0 else 1
	var steps := Sim._s16(sim.goal_prediction[pi][1])
	var px := Sim._s16(sim.goal_prediction[pi][0])
	if steps < 0 or steps > 0x20 or absi(px) > 0x18:
		fail("goalie rebounds dangerous goal line prediction %d/%d" % [steps, px])
		MatchSettings.goalie_rebounds = keep
		return
	var p := sim.puck
	p.set_pos(0, 0)
	for i in 8:
		sim.integrate(p)
	if absi(p.xi) + absi(p.yi) < 0x18:
		fail("goalie rebounds dangerous travel %d" % (absi(p.xi) + absi(p.yi)))
		MatchSettings.goalie_rebounds = keep
		return

	var goal_before := sim.teams[0].goals + sim.teams[1].goals
	var goal_danger := false
	for i in 1000:   # (a cornerward rebound of a puck lying still does not move)
		if _goalie_rebound_contact(sim, goalie, 0, 0) and _goalie_rebound_goalward(sim, goalie) \
				and absi(Sim._s16(sim.puck.vy)) >= PuckLogic.GOALIE_REBOUND_MIN_GOALWARD:
			goal_danger = true
			break
	if not goal_danger:
		fail("goalie rebounds no goalward dangerous goal test contact")
		MatchSettings.goalie_rebounds = keep
		return
	var goal_ok := false
	for i in 12:
		sim.step(8, 8, 0, 0)
		if sim.teams[0].goals + sim.teams[1].goals > goal_before:
			goal_ok = true
			break
	if not goal_ok:
		fail("goalie rebounds dangerous rebound did not score")
		MatchSettings.goalie_rebounds = keep
		return

	goalie.flags = 0
	var mirror_ok := false
	var msgn := 1 if goalie.own_goal_y() > 0 else -1
	for i in 500:
		if _goalie_rebound_contact_from(sim, goalie, 0, msgn * 0x4000, goalie.xi, goalie.yi, 0, _goalie_crease_origin_y(goalie)) \
				and _goalie_rebound_goalward(sim, goalie):
			mirror_ok = Sim._s16(sim.puck.vy) > 0
			break
	if not mirror_ok:
		fail("goalie rebounds Custom other-end direction")
		MatchSettings.goalie_rebounds = keep
		return
	var mirror_goal_y := goalie.own_goal_y()
	var mirror_sign := 1 if mirror_goal_y > 0 else -1
	var mirror_crease_y := mirror_goal_y - mirror_sign * int(MatchSettings.GOALIE_REBOUND_R_CREASE)
	var mirror_hits := _goalie_danger_count(sim, goalie, 0, mirror_crease_y, 1000)
	if absf(float(mirror_hits) / 10.0 - 10.0) > 5.0:
		fail("goalie rebounds mirrored R_crease share %d/1000" % mirror_hits)
		MatchSettings.goalie_rebounds = keep
		return
	goalie.flags |= Entity.F_ATTACK_UP

	var corner_sign := 1 if goalie.own_goal_y() > 0 else -1
	var left_corner := false
	var right_corner := false
	var corner_travel_ok := false
	for i in 1000:
		if _goalie_rebound_contact_at(sim, goalie, 0, corner_sign * 0x4000, -0x30, goalie.yi) \
				and not _goalie_rebound_goalward(sim, goalie):
			var lx := _goalie_predicted_x(sim, goalie)
			if lx > -0x18:
				fail("goalie rebounds left corner direction %d" % lx)
				MatchSettings.goalie_rebounds = keep
				return
			var cv := Sim._s16(sim.puck.vy)
			if (goalie.own_goal_y() < 0 and cv >= 0) or (goalie.own_goal_y() > 0 and cv <= 0):
				fail("goalie rebounds left corner goalward component %d" % cv)
				MatchSettings.goalie_rebounds = keep
				return
			var cp := sim.puck
			cp.set_pos(0, 0)
			# (even the slowest is out of the goalie's reach, 8, when he may take the puck again)
			for j in 0x18:
				sim.integrate(cp)
			corner_travel_ok = absi(cp.xi) + absi(cp.yi) >= 0x10
			left_corner = true
			break
	if not left_corner:
		fail("goalie rebounds no left corner rebound")
		MatchSettings.goalie_rebounds = keep
		return
	if not corner_travel_ok:
		fail("goalie rebounds corner rebound travel")
		MatchSettings.goalie_rebounds = keep
		return
	for i in 1000:
		if _goalie_rebound_contact_at(sim, goalie, 0, corner_sign * 0x4000, 0x30, goalie.yi) \
				and not _goalie_rebound_goalward(sim, goalie):
			var rx := _goalie_predicted_x(sim, goalie)
			if rx < 0x18:
				fail("goalie rebounds right corner direction %d" % rx)
				MatchSettings.goalie_rebounds = keep
				return
			right_corner = true
			break
	if not right_corner:
		fail("goalie rebounds no right corner rebound")
		MatchSettings.goalie_rebounds = keep
		return

	MatchSettings.goalie_rebound_accuracy_bonus_pct = keep_accuracy
	MatchSettings.goalie_rebounds = keep
	print("goalie rebounds: selector, menus, trailer, Main, Original corral/rebound, curve R_blue %d/%d R_crease %d/%d, origin, slow %d/%d, fast %d/%d, combined %d/%d, body %d, split %d/%d, corners, escape ok" \
		% [blue_hits, 2000, crease_hits, 2000, slow_danger, total, fast_danger, total, combined, total * 2, body_danger, all_goalward, all_corner])

func _goalie_rebound_contact(sim: Sim, goalie: Entity, vx: int, vy: int) -> bool:
	return _goalie_rebound_contact_at(sim, goalie, vx, vy, goalie.xi, goalie.yi)

func _goalie_rebound_contact_at(sim: Sim, goalie: Entity, vx: int, vy: int, px: int, py: int) -> bool:
	return _goalie_rebound_contact_from(sim, goalie, vx, vy, px, py,
		0, _goalie_crease_origin_y(goalie))

func _goalie_rebound_contact_from(sim: Sim, goalie: Entity, vx: int, vy: int,
		px: int, py: int, ox: int, oy: int) -> bool:
	sim.shot_origin_x = ox
	sim.shot_origin_y = oy
	sim.puck_carrier = -1
	sim.puck.set_pos(px, py)
	sim.puck.vx = vx
	sim.puck.vy = vy
	sim.puck.vz = 0
	sim.puck.z = 0
	sim.puck.timer_c = 0
	sim.shot_in_flight = true
	sim.drop_exclude = -1
	goalie.flags &= ~Entity.F_ARRIVED
	goalie.timer_c = 0
	goalie.timer_d = 0
	goalie.anim = 0
	goalie.rebound_protect_timer = maxi(0, goalie.rebound_protect_timer - 1)
	return PuckLogic.goalie_save(sim, sim.puck, goalie, 0)

func _goalie_crease_origin_y(goalie: Entity) -> int:
	var goal_y := goalie.own_goal_y()
	var sign := 1 if goal_y > 0 else -1
	return goal_y - sign * int(MatchSettings.GOALIE_REBOUND_R_CREASE)

func _goalie_danger_count(sim: Sim, goalie: Entity, ox: int, oy: int, n: int) -> int:
	var hits := 0
	for i in n:
		if _goalie_rebound_contact_from(sim, goalie, 0, 0, goalie.xi, goalie.yi, ox, oy):
			hits += 1
	return hits

func _goalie_body_contact(sim: Sim, goalie: Entity) -> bool:
	sim.shot_origin_x = 0
	sim.shot_origin_y = _goalie_crease_origin_y(goalie)
	sim.puck_carrier = -1
	sim.puck.set_pos(goalie.xi, goalie.yi)
	sim.puck.vx = 0
	# nonzero incoming speed toward the goal so cornerward rebounds move at the
	# configured minimum and can escape the goalie
	sim.puck.vy = (0x4000 if goalie.own_goal_y() > 0 else -0x4000)
	sim.puck.vz = 0
	sim.puck.z = 0
	sim.puck.timer_c = 0
	sim.shot_in_flight = true
	sim.drop_exclude = -1
	goalie.flags &= ~Entity.F_ARRIVED
	goalie.timer_c = 0
	goalie.timer_d = 0
	goalie.anim = 0
	goalie.rebound_protect_timer = maxi(0, goalie.rebound_protect_timer - 1)
	PuckLogic.puck_hits_player(sim, sim.puck, goalie, 0, 0)
	return sim.puck_carrier < 0 \
		and (absi(Sim._s16(sim.puck.vx)) >= PuckLogic.GOALIE_REBOUND_MIN_GOALWARD \
			or absi(Sim._s16(sim.puck.vy)) >= PuckLogic.GOALIE_REBOUND_MIN_GOALWARD)

## league settings round-trip: edits persist through the file and reopen
func _nl_hub_settings() -> void:
	var st := LeagueSetup.default_state(0x7bff, false, MatchSettings.CAM_CLOSE, 0, 0, 0, 0, 8)
	st["inj"] = LeagueSetup.INJURY_VARIED_VERY_LOW
	var rows := LeagueHub.hub_settings_rows(st, 8)
	if rows.size() != 18 or not str(rows[0]).begins_with("Penalties: ") \
			or not str(rows[8]).begins_with("Goalie Envelope: ") \
			or not str(rows[9]).begins_with("Goalie Rebounds: ") \
	or not str(rows[10]).begins_with("Shot Power: ") \
			or not str(rows[11]).begins_with("Speed: ") \
			or str(rows[12]) != "Pass Speed: Original" \
			or str(rows[13]) != "Teams Advancing to Playoffs: 8" \
			or not str(rows[14]).begins_with("Over Glass Shots: ") \
			or not str(rows[15]).begins_with("Music: ") \
			or not str(rows[16]).begins_with("Sound: ") \
			or not str(rows[17]).begins_with("Digitized Speech: "):
		fail("settings rows %s" % str(rows))
		return
	for row in rows:
		if str(row).contains("Hesitation"):
			fail("hesitation row leaked into League Settings %s" % str(row))
			return
	var src := LeagueScreens.sources(false)
	League.delete("NLHUBSET")
	var l := League.assemble_league("NLHUBSET", src, [0], true, Session.save_block(),
		0x7bff, false, MatchSettings.CAM_CLOSE, true, [0, 1], League.pinfo_create([0]),
		{"conf": 1, "div": 1, "cgames": 1, "dgames": 1})
	var flags := LeagueSetup.flags_for(st) & ~0x1
	League.store_runtime(l, flags, true, MatchSettings.CAM_FAR)
	l.save()
	var back := League.open("NLHUBSET")
	League.delete("NLHUBSET")
	if back == null:
		fail("settings league did not reopen")
		return
	if back.option_flags != flags or back.setup_trailer() != [true, MatchSettings.CAM_FAR, 3, 0, 0, 0, 0] \
			or not back.is_custom_league() \
			or LeagueSetup.injury_mode(back.option_flags) != LeagueSetup.INJURY_VARIED_VERY_LOW:
		fail("settings did not persist %x/%s" % [back.option_flags, str(back.setup_trailer())])
		return
	print("new league: league settings persistence ok")

## Goalie Envelope league integration: league creation, hub settings display,
## persistence across reopen, invalid-value fallback, per-leaf isolation, and
## propagation into a league match's sim envelope values.
func _nl_goalie_envelope() -> void:
	var src := LeagueScreens.sources(false)
	var base := Session.save_block()

	# --- Original is the default for a new league ---
	League.delete("NLGEORIG")
	var l0 := League.assemble_league("NLGEORIG", src, [0], true, base,
		0x7bff, false, MatchSettings.CAM_CLOSE, true, [0, 1], League.pinfo_create([0]),
		{"conf": 1, "div": 1, "cgames": 1, "dgames": 1}, {}, -1, 0)
	var tr0 := l0.setup_trailer()
	if tr0[3] != 0:
		fail("new league goalie envelope default %d" % tr0[3])
		League.delete("NLGEORIG")
		return
	# default_state reports Original
	var st0 := LeagueSetup.default_state(l0.option_flags, tr0[0], tr0[1], tr0[3], tr0[4], tr0[5], tr0[6], l0.custom_teams().size())
	if st0.get("goalie", -1) != 0:
		fail("default_state goalie %s" % str(st0))
		League.delete("NLGEORIG")
		return
	League.delete("NLGEORIG")

	# --- Bigger can be selected at creation ---
	League.delete("NLGEBIG")
	var l1 := League.assemble_league("NLGEBIG", src, [0], true, base,
		0x7bff, false, MatchSettings.CAM_CLOSE, true, [0, 1], League.pinfo_create([0]),
		{"conf": 1, "div": 1, "cgames": 1, "dgames": 1}, {}, -1, 1)
	var tr1 := l1.setup_trailer()
	if tr1[3] != 1:
		fail("new league bigger %d" % tr1[3])
		League.delete("NLGEBIG")
		return
	League.delete("NLGEBIG")

	# --- Exaggerated can be selected at creation ---
	League.delete("NLGEXAG")
	var l2 := League.assemble_league("NLGEXAG", src, [0], true, base,
		0x7bff, false, MatchSettings.CAM_CLOSE, true, [0, 1], League.pinfo_create([0]),
		{"conf": 1, "div": 1, "cgames": 1, "dgames": 1}, {}, -1, 2)
	var tr2 := l2.setup_trailer()
	if tr2[3] != 2:
		fail("new league exaggerated %d" % tr2[3])
		League.delete("NLGEXAG")
		return
	League.delete("NLGEXAG")

	# --- Persistence: Bigger survives save/reopen ---
	League.delete("NLGEPER")
	var l3 := League.assemble_league("NLGEPER", src, [0], true, base,
		0x7bff, false, MatchSettings.CAM_CLOSE, true, [0, 1], League.pinfo_create([0]),
		{"conf": 1, "div": 1, "cgames": 1, "dgames": 1}, {}, -1, 1)
	l3.save()
	var back := League.open("NLGEPER")
	if back == null:
		fail("goalie envelope league did not reopen")
		League.delete("NLGEPER")
		return
	if back.setup_trailer()[3] != 1:
		fail("goalie envelope did not persist %s" % str(back.setup_trailer()))
		League.delete("NLGEPER")
		return
	League.delete("NLGEPER")

	# --- Hub settings row displays and cycles the saved value ---
	League.delete("NLGEDSP")
	var l4 := League.assemble_league("NLGEDSP", src, [0], true, base,
		0x7bff, false, MatchSettings.CAM_CLOSE, true, [0, 1], League.pinfo_create([0]),
		{"conf": 1, "div": 1, "cgames": 1, "dgames": 1}, {}, -1, 1)
	var tr4 := l4.setup_trailer()
	var st4 := LeagueSetup.default_state(l4.option_flags, tr4[0], tr4[1], tr4[3], tr4[4], tr4[5], tr4[6], l4.custom_teams().size())
	var rows := LeagueHub.hub_settings_rows(st4, l4.custom_teams().size())
	# find the goalie row by key order
	var gidx := -1
	for k in LeagueSetup.setting_keys(true).size():
		if str(LeagueSetup.setting_keys(true)[k]) == "goalie":
			gidx = k
			break
	if gidx < 0 or str(rows[gidx]) != "Goalie Envelope: Bigger":
		fail("hub goalie row %s" % (str(rows[gidx]) if gidx >= 0 else "missing"))
		League.delete("NLGEDSP")
		return
	# cycle to Exaggerated and persist via store_runtime
	LeagueSetup.cycle_setting(st4, "goalie", 1, l4.custom_teams().size())
	var fl4 := LeagueSetup.flags_for(st4)
	League.store_runtime(l4, fl4, LeagueSetup.line_auto_for(st4), LeagueSetup.camera_for(st4), LeagueSetup.goalie_envelope_for(st4))
	l4.save()
	var back4 := League.open("NLGEDSP")
	if back4.setup_trailer()[3] != 2:
		fail("goalie envelope hub change did not persist %s" % str(back4.setup_trailer()))
		League.delete("NLGEDSP")
		return
	League.delete("NLGEDSP")

	# --- Old league (no trailer byte 0x78) loads as Original ---
	League.delete("NLGEOLD")
	var l5 := League.assemble_league("NLGEOLD", src, [0], true, base,
		0x7bff, false, MatchSettings.CAM_CLOSE, true, [0, 1], League.pinfo_create([0]),
		{"conf": 1, "div": 1, "cgames": 1, "dgames": 1})
	# strip the trailer to simulate a pre-feature league file
	l5.game_set.resize(0x75)
	l5.save()
	var back5 := League.open("NLGEOLD")
	if back5.setup_trailer()[3] != 0:
		fail("old league goalie envelope not Original %d" % back5.setup_trailer()[3])
		League.delete("NLGEOLD")
		return
	League.delete("NLGEOLD")

	# --- Invalid trailer byte clamps to the top selector ---
	League.delete("NLGEINV")
	var l6 := League.assemble_league("NLGEINV", src, [0], true, base,
		0x7bff, false, MatchSettings.CAM_CLOSE, true, [0, 1], League.pinfo_create([0]),
		{"conf": 1, "div": 1, "cgames": 1, "dgames": 1}, {}, -1, 0)
	l6.game_set[0x78] = 99  # invalid
	l6.save()
	var back6 := League.open("NLGEINV")
	if back6.setup_trailer()[3] != 2:
		fail("invalid goalie envelope not clamped %d" % back6.setup_trailer()[3])
		League.delete("NLGEINV")
		return
	League.delete("NLGEINV")

	# --- Per-leaf isolation: changing one league does not affect another ---
	League.delete("NLGEISO1")
	League.delete("NLGEISO2")
	var la := League.assemble_league("NLGEISO1", src, [0], true, base,
		0x7bff, false, MatchSettings.CAM_CLOSE, true, [0, 1], League.pinfo_create([0]),
		{"conf": 1, "div": 1, "cgames": 1, "dgames": 1}, {}, -1, 0)
	var lb := League.assemble_league("NLGEISO2", src, [0], true, base,
		0x7bff, false, MatchSettings.CAM_CLOSE, true, [0, 1], League.pinfo_create([0]),
		{"conf": 1, "div": 1, "cgames": 1, "dgames": 1}, {}, -1, 2)
	if la.setup_trailer()[3] != 0 or lb.setup_trailer()[3] != 2:
		fail("isolation initial %d/%d" % [la.setup_trailer()[3], lb.setup_trailer()[3]])
	# change league A to Exaggerated
	League.store_runtime(la, la.option_flags, true, MatchSettings.CAM_CLOSE, 2)
	la.save()
	# league B must be unchanged
	lb.save()
	var bb := League.open("NLGEISO2")
	if bb == null or bb.setup_trailer()[3] != 2:
		fail("isolation: league B changed %s" % ("missing" if bb == null else str(bb.setup_trailer()[3])))
		League.delete("NLGEISO1")
		League.delete("NLGEISO2")
		return
	League.delete("NLGEISO1")
	League.delete("NLGEISO2")

	# --- Propagation into a league match: session goalie_envelope drives sim dimensions ---
	MatchSettings.goalie_envelope = 0
	if MatchSettings.goalie_envelope_lateral() != 0 or MatchSettings.goalie_envelope_depth() != 0:
		fail("session original dims")
		MatchSettings.goalie_envelope = 0
		return
	MatchSettings.goalie_envelope = 1
	if MatchSettings.goalie_envelope_lateral() != 16 or MatchSettings.goalie_envelope_depth() != 6:
		fail("session bigger dims %d,%d" % [MatchSettings.goalie_envelope_lateral(), MatchSettings.goalie_envelope_depth()])
		MatchSettings.goalie_envelope = 0
		return
	MatchSettings.goalie_envelope = 2
	if MatchSettings.goalie_envelope_lateral() != 32 or MatchSettings.goalie_envelope_depth() != 8:
		fail("session exaggerated dims %d,%d" % [MatchSettings.goalie_envelope_lateral(), MatchSettings.goalie_envelope_depth()])
		MatchSettings.goalie_envelope = 0
		return
	MatchSettings.goalie_envelope = 0

	print("goalie envelope: league creation, hub display, persistence, fallback, isolation, propagation ok")

## Shot Power league integration: defaults to Original, can select Harder,
## persists through save/reopen, old/invalid leagues fall back, per-leaf
## isolation, and propagation into session.
func _nl_shot_power() -> void:
	var src := LeagueScreens.sources(false)
	var base := Session.save_block()

	# --- Original is the default for a new league ---
	League.delete("NLSPORIG")
	var l0 := League.assemble_league("NLSPORIG", src, [0], true, base,
		0x7bff, false, MatchSettings.CAM_CLOSE, true, [0, 1], League.pinfo_create([0]),
		{"conf": 1, "div": 1, "cgames": 1, "dgames": 1}, {}, -1, 0, 0)
	var tr0 := l0.setup_trailer()
	if tr0[4] != 0:
		fail("new league shot power default %d" % tr0[4])
		League.delete("NLSPORIG")
		return
	var st0 := LeagueSetup.default_state(l0.option_flags, tr0[0], tr0[1], tr0[3], tr0[4], tr0[5], tr0[6], l0.custom_teams().size())
	if st0.get("shot_power", -1) != 0:
		fail("default_state shot_power %s" % str(st0))
		League.delete("NLSPORIG")
		return
	League.delete("NLSPORIG")

	# --- Hard can be selected at creation ---
	League.delete("NLSPHARD")
	var l1 := League.assemble_league("NLSPHARD", src, [0], true, base,
		0x7bff, false, MatchSettings.CAM_CLOSE, true, [0, 1], League.pinfo_create([0]),
		{"conf": 1, "div": 1, "cgames": 1, "dgames": 1}, {}, -1, 0, 1)
	var tr1 := l1.setup_trailer()
	if tr1[4] != 1:
		fail("new league hard %d" % tr1[4])
		League.delete("NLSPHARD")
		return
	League.delete("NLSPHARD")

	# --- Harder can be selected at creation ---
	League.delete("NLSPHRDR")
	var l2 := League.assemble_league("NLSPHRDR", src, [0], true, base,
		0x7bff, false, MatchSettings.CAM_CLOSE, true, [0, 1], League.pinfo_create([0]),
		{"conf": 1, "div": 1, "cgames": 1, "dgames": 1}, {}, -1, 0, 2)
	var tr2 := l2.setup_trailer()
	if tr2[4] != 2:
		fail("new league harder %d" % tr2[4])
		League.delete("NLSPHRDR")
		return
	League.delete("NLSPHRDR")

	# --- Persistence: Harder survives save/reopen ---
	League.delete("NLSPPER")
	var l3 := League.assemble_league("NLSPPER", src, [0], true, base,
		0x7bff, false, MatchSettings.CAM_CLOSE, true, [0, 1], League.pinfo_create([0]),
		{"conf": 1, "div": 1, "cgames": 1, "dgames": 1}, {}, -1, 0, 2)
	l3.save()
	var back := League.open("NLSPPER")
	if back == null:
		fail("shot power league did not reopen")
		League.delete("NLSPPER")
		return
	if back.setup_trailer()[4] != 2:
		fail("shot power did not persist %s" % str(back.setup_trailer()))
		League.delete("NLSPPER")
		return
	League.delete("NLSPPER")

	# --- Hub settings row displays and toggles the saved value ---
	League.delete("NLSPDSP")
	var l4 := League.assemble_league("NLSPDSP", src, [0], true, base,
		0x7bff, false, MatchSettings.CAM_CLOSE, true, [0, 1], League.pinfo_create([0]),
		{"conf": 1, "div": 1, "cgames": 1, "dgames": 1}, {}, -1, 0, 0)
	var tr4 := l4.setup_trailer()
	var st4 := LeagueSetup.default_state(l4.option_flags, tr4[0], tr4[1], tr4[3], tr4[4], tr4[5], tr4[6], l4.custom_teams().size())
	var rows := LeagueHub.hub_settings_rows(st4, l4.custom_teams().size())
	# find the shot_power row by key order
	var spidx := -1
	for k in LeagueSetup.setting_keys(true).size():
		if str(LeagueSetup.setting_keys(true)[k]) == "shot_power":
			spidx = k
			break
	if spidx < 0 or str(rows[spidx]) != "Shot Power: Original":
		fail("hub shot power row %s" % (str(rows[spidx]) if spidx >= 0 else "missing"))
		League.delete("NLSPDSP")
		return
	# toggle to Hard and persist
	LeagueSetup.cycle_setting(st4, "shot_power", 1, l4.custom_teams().size())
	var fl4 := LeagueSetup.flags_for(st4)
	League.store_runtime(l4, fl4, LeagueSetup.line_auto_for(st4), LeagueSetup.camera_for(st4), LeagueSetup.goalie_envelope_for(st4), LeagueSetup.shot_power_for(st4))
	l4.save()
	var back4 := League.open("NLSPDSP")
	if back4.setup_trailer()[4] != 1:
		fail("shot power hub change did not persist %s" % str(back4.setup_trailer()))
		League.delete("NLSPDSP")
		return
	League.delete("NLSPDSP")

	# --- Old league without shot_power byte loads as Original ---
	League.delete("NLSPCOLD")
	var l5 := League.assemble_league("NLSPCOLD", src, [0], true, base,
		0x7bff, false, MatchSettings.CAM_CLOSE, true, [0, 1], League.pinfo_create([0]),
		{"conf": 1, "div": 1, "cgames": 1, "dgames": 1}, {}, -1, 0, 0)
	l5.game_set.resize(0x75)
	l5.save()
	var back5 := League.open("NLSPCOLD")
	if back5.setup_trailer()[4] != 0:
		fail("old league shot power not Original %d" % back5.setup_trailer()[4])
		League.delete("NLSPCOLD")
		return
	League.delete("NLSPCOLD")

	# --- Invalid stored value clamps to the top selector ---
	League.delete("NLSPINV")
	var l6 := League.assemble_league("NLSPINV", src, [0], true, base,
		0x7bff, false, MatchSettings.CAM_CLOSE, true, [0, 1], League.pinfo_create([0]),
		{"conf": 1, "div": 1, "cgames": 1, "dgames": 1}, {}, -1, 0, 0)
	l6.game_set[0x79] = 99  # invalid
	l6.save()
	var back6 := League.open("NLSPINV")
	if back6.setup_trailer()[4] != 2:
		fail("invalid shot power not clamped %d" % back6.setup_trailer()[4])
		League.delete("NLSPINV")
		return
	League.delete("NLSPINV")

	# --- Per-leaf isolation: changing one league does not affect another ---
	League.delete("NLSPISO1")
	League.delete("NLSPISO2")
	var la := League.assemble_league("NLSPISO1", src, [0], true, base,
		0x7bff, false, MatchSettings.CAM_CLOSE, true, [0, 1], League.pinfo_create([0]),
		{"conf": 1, "div": 1, "cgames": 1, "dgames": 1}, {}, -1, 0, 0)
	var lb := League.assemble_league("NLSPISO2", src, [0], true, base,
		0x7bff, false, MatchSettings.CAM_CLOSE, true, [0, 1], League.pinfo_create([0]),
		{"conf": 1, "div": 1, "cgames": 1, "dgames": 1}, {}, -1, 0, 2)
	if la.setup_trailer()[4] != 0 or lb.setup_trailer()[4] != 2:
		fail("shot power isolation initial %d/%d" % [la.setup_trailer()[4], lb.setup_trailer()[4]])
	League.store_runtime(la, la.option_flags, true, MatchSettings.CAM_CLOSE, 0, 2)
	la.save()
	lb.save()
	var bb := League.open("NLSPISO2")
	if bb == null or bb.setup_trailer()[4] != 2:
		fail("shot power isolation: league B changed %s" % ("missing" if bb == null else str(bb.setup_trailer()[4])))
		League.delete("NLSPISO1")
		League.delete("NLSPISO2")
		return
	League.delete("NLSPISO1")
	League.delete("NLSPISO2")

	# --- Propagation into session ---
	MatchSettings.shot_power = 0
	if MatchSettings.shot_power != 0:
		fail("session shot power not reset")
		MatchSettings.shot_power = 0
		return
	MatchSettings.shot_power = 1
	if MatchSettings.shot_power_effective(15) != 18:
		fail("session shot power Hard effective(15) = %d, want 18" % MatchSettings.shot_power_effective(15))
		MatchSettings.shot_power = 0
		return
	MatchSettings.shot_power = 2
	if MatchSettings.shot_power_effective(15) != 20:
		fail("session shot power Harder effective(15) = %d, want 20" % MatchSettings.shot_power_effective(15))
		MatchSettings.shot_power = 0
		return
	MatchSettings.shot_power = 0

	print("shot power: league creation, hub display, persistence, fallback, isolation, propagation ok")

## Speed league integration: defaults to Original, can select Faster,
## persists through save/reopen, old/invalid leagues fall back, per-leaf
## isolation, and propagation into session.
func _nl_speed() -> void:
	var src := LeagueScreens.sources(false)
	var base := Session.save_block()

	# --- Original is the default for a new league ---
	League.delete("NLSPEDORIG")
	var l0 := League.assemble_league("NLSPEDORIG", src, [0], true, base,
		0x7bff, false, MatchSettings.CAM_CLOSE, true, [0, 1], League.pinfo_create([0]),
		{"conf": 1, "div": 1, "cgames": 1, "dgames": 1}, {}, -1, 0, 0, 0)
	var tr0 := l0.setup_trailer()
	if tr0[5] != 0:
		fail("new league speed default %d" % tr0[5])
		League.delete("NLSPEDORIG")
		return
	var st0 := LeagueSetup.default_state(l0.option_flags, tr0[0], tr0[1], tr0[3], tr0[4], tr0[5], tr0[6], l0.custom_teams().size())
	if st0.get("speed", -1) != 0:
		fail("default_state speed %s" % str(st0))
		League.delete("NLSPEDORIG")
		return
	League.delete("NLSPEDORIG")

	# --- Fast can be selected at creation ---
	League.delete("NLSPEDFAST")
	var l1 := League.assemble_league("NLSPEDFAST", src, [0], true, base,
		0x7bff, false, MatchSettings.CAM_CLOSE, true, [0, 1], League.pinfo_create([0]),
		{"conf": 1, "div": 1, "cgames": 1, "dgames": 1}, {}, -1, 0, 0, 1)
	var tr1 := l1.setup_trailer()
	if tr1[5] != 1:
		fail("new league fast %d" % tr1[5])
		League.delete("NLSPEDFAST")
		return
	League.delete("NLSPEDFAST")

	# --- Faster can be selected at creation ---
	League.delete("NLSPEDFSTR")
	var l2 := League.assemble_league("NLSPEDFSTR", src, [0], true, base,
		0x7bff, false, MatchSettings.CAM_CLOSE, true, [0, 1], League.pinfo_create([0]),
		{"conf": 1, "div": 1, "cgames": 1, "dgames": 1}, {}, -1, 0, 0, 2)
	var tr2 := l2.setup_trailer()
	if tr2[5] != 2:
		fail("new league faster %d" % tr2[5])
		League.delete("NLSPEDFSTR")
		return
	League.delete("NLSPEDFSTR")

	# --- Persistence: Faster survives save/reopen ---
	League.delete("NLSPEDPER")
	var l3 := League.assemble_league("NLSPEDPER", src, [0], true, base,
		0x7bff, false, MatchSettings.CAM_CLOSE, true, [0, 1], League.pinfo_create([0]),
		{"conf": 1, "div": 1, "cgames": 1, "dgames": 1}, {}, -1, 0, 0, 2)
	l3.save()
	var back := League.open("NLSPEDPER")
	if back == null:
		fail("speed league did not reopen")
		League.delete("NLSPEDPER")
		return
	if back.setup_trailer()[5] != 2:
		fail("speed did not persist %s" % str(back.setup_trailer()))
		League.delete("NLSPEDPER")
		return
	League.delete("NLSPEDPER")

	# --- Hub settings row displays and toggles the saved value ---
	League.delete("NLSPEDDSP")
	var l4 := League.assemble_league("NLSPEDDSP", src, [0], true, base,
		0x7bff, false, MatchSettings.CAM_CLOSE, true, [0, 1], League.pinfo_create([0]),
		{"conf": 1, "div": 1, "cgames": 1, "dgames": 1}, {}, -1, 0, 0, 0)
	var tr4 := l4.setup_trailer()
	var st4 := LeagueSetup.default_state(l4.option_flags, tr4[0], tr4[1], tr4[3], tr4[4], tr4[5], tr4[6], l4.custom_teams().size())
	var rows := LeagueHub.hub_settings_rows(st4, l4.custom_teams().size())
	# find the speed row by key order
	var spidx := -1
	for k in LeagueSetup.setting_keys(true).size():
		if str(LeagueSetup.setting_keys(true)[k]) == "speed":
			spidx = k
			break
	if spidx < 0 or str(rows[spidx]) != "Speed: Original":
		fail("hub speed row %s" % (str(rows[spidx]) if spidx >= 0 else "missing"))
		League.delete("NLSPEDDSP")
		return
	# toggle to Fast and persist
	LeagueSetup.cycle_setting(st4, "speed", 1, l4.custom_teams().size())
	var fl4 := LeagueSetup.flags_for(st4)
	League.store_runtime(l4, fl4, LeagueSetup.line_auto_for(st4), LeagueSetup.camera_for(st4), LeagueSetup.goalie_envelope_for(st4), LeagueSetup.shot_power_for(st4), LeagueSetup.speed_for(st4))
	l4.save()
	var back4 := League.open("NLSPEDDSP")
	if back4.setup_trailer()[5] != 1:
		fail("speed hub change did not persist %s" % str(back4.setup_trailer()))
		League.delete("NLSPEDDSP")
		return
	League.delete("NLSPEDDSP")

	# --- Old league (no trailer byte 0x7a) loads as Original ---
	League.delete("NLSPEDOLD")
	var l5 := League.assemble_league("NLSPEDOLD", src, [0], true, base,
		0x7bff, false, MatchSettings.CAM_CLOSE, true, [0, 1], League.pinfo_create([0]),
		{"conf": 1, "div": 1, "cgames": 1, "dgames": 1}, {}, -1, 0, 0, 0)
	l5.game_set.resize(0x75)
	l5.save()
	var back5 := League.open("NLSPEDOLD")
	if back5.setup_trailer()[5] != 0:
		fail("old league speed not Original %d" % back5.setup_trailer()[5])
		League.delete("NLSPEDOLD")
		return
	League.delete("NLSPEDOLD")

	# --- Invalid trailer byte clamps to the top selector ---
	League.delete("NLSPEDINV")
	var l6 := League.assemble_league("NLSPEDINV", src, [0], true, base,
		0x7bff, false, MatchSettings.CAM_CLOSE, true, [0, 1], League.pinfo_create([0]),
		{"conf": 1, "div": 1, "cgames": 1, "dgames": 1}, {}, -1, 0, 0, 0)
	l6.game_set[0x7a] = 99  # invalid
	l6.save()
	var back6 := League.open("NLSPEDINV")
	if back6.setup_trailer()[5] != 2:
		fail("invalid speed not clamped %d" % back6.setup_trailer()[5])
		League.delete("NLSPEDINV")
		return
	League.delete("NLSPEDINV")

	# --- Per-leaf isolation ---
	League.delete("NLSPEDISO1")
	League.delete("NLSPEDISO2")
	var la := League.assemble_league("NLSPEDISO1", src, [0], true, base,
		0x7bff, false, MatchSettings.CAM_CLOSE, true, [0, 1], League.pinfo_create([0]),
		{"conf": 1, "div": 1, "cgames": 1, "dgames": 1}, {}, -1, 0, 0, 0)
	var lb := League.assemble_league("NLSPEDISO2", src, [0], true, base,
		0x7bff, false, MatchSettings.CAM_CLOSE, true, [0, 1], League.pinfo_create([0]),
		{"conf": 1, "div": 1, "cgames": 1, "dgames": 1}, {}, -1, 0, 0, 2)
	if la.setup_trailer()[5] != 0 or lb.setup_trailer()[5] != 2:
		fail("speed isolation initial %d/%d" % [la.setup_trailer()[5], lb.setup_trailer()[5]])
	League.store_runtime(la, la.option_flags, true, MatchSettings.CAM_CLOSE, 0, 0, 2)
	la.save()
	lb.save()
	var bb := League.open("NLSPEDISO2")
	if bb == null or bb.setup_trailer()[5] != 2:
		fail("speed isolation: league B changed %s" % ("missing" if bb == null else str(bb.setup_trailer()[5])))
		League.delete("NLSPEDISO1")
		League.delete("NLSPEDISO2")
		return
	League.delete("NLSPEDISO1")
	League.delete("NLSPEDISO2")

	# --- Propagation into session ---
	MatchSettings.speed = 0
	if MatchSettings.speed != 0:
		fail("session speed not reset")
		MatchSettings.speed = 0
		return
	MatchSettings.speed = 1
	if MatchSettings.speed_effective(15) != 18:
		fail("session speed Fast effective(15) = %d, want 18" % MatchSettings.speed_effective(15))
		MatchSettings.speed = 0
		return
	MatchSettings.speed = 2
	if MatchSettings.speed_effective(15) != 20:
		fail("session speed Faster effective(15) = %d, want 20" % MatchSettings.speed_effective(15))
		MatchSettings.speed = 0
		return
	MatchSettings.speed = 0

	print("speed: league creation, hub display, persistence, fallback, isolation, propagation ok")

## Teams Advancing to Playoffs: only positive even counts up to the team count
## are offered, the value clamps when the roster changes, it persists in the
## Custom sidecar across a save/reopen, and the qualifier seeding pairs the
## highest seed with the lowest (1-4 / 2-3 for four teams).
func _nl_playoff_setting() -> void:
	if League.playoff_counts(8) != [2, 4, 6, 8] or League.playoff_counts(1) != [] \
			or League.playoff_counts(0) != []:
		fail("playoff counts %s" % str(League.playoff_counts(8)))
		return
	# the engine's 15-series play-off table caps the field at 16 qualifiers
	if League.playoff_counts(20) != [2, 4, 6, 8, 10, 12, 14, 16] \
			or League.clamp_playoff_count(20, 22) != 16 \
			or League.default_playoff_teams(26) != 16:
		fail("playoff cap %s/%d/%d" % [str(League.playoff_counts(20)),
			League.clamp_playoff_count(20, 22), League.default_playoff_teams(26)])
		return
	if League.clamp_playoff_count(5, 4) != 4 or League.clamp_playoff_count(9, 6) != 6 \
			or League.clamp_playoff_count(0, 4) != 2 or League.clamp_playoff_count(3, 1) != 0 \
			or League.clamp_playoff_count(4, 3) != 2:
		fail("playoff clamp %d/%d/%d" % [League.clamp_playoff_count(5, 4),
			League.clamp_playoff_count(9, 6), League.clamp_playoff_count(4, 3)])
		return
	if League.default_playoff_teams(9) != 8 or League.default_playoff_teams(4) != 4:
		fail("playoff default")
		return
	# the setting cycles through the valid even values (both ways, wrapping)
	var s := {"playoff": 4}
	if LeagueSetup.cycle_setting(s, "playoff", 1, 8) != 6 or int(s["playoff"]) != 6 \
			or LeagueSetup.cycle_setting(s, "playoff", 1, 8) != 8 \
			or LeagueSetup.cycle_setting(s, "playoff", 1, 8) != 2 \
			or LeagueSetup.cycle_setting(s, "playoff", -1, 8) != 8:
		fail("playoff cycle %s" % str(s))
		return
	if LeagueSetup.setting_row("playoff", {"playoff": 4}, 8) != "Teams Advancing to Playoffs: 4":
		fail("playoff row %s" % LeagueSetup.setting_row("playoff", {"playoff": 4}, 8))
		return
	if LeagueSetup.setting_keys(false).size() != 17 or LeagueSetup.setting_keys(true).size() != 18 \
			or str(LeagueSetup.setting_keys(false)[16]) != "speech" \
			or str(LeagueSetup.setting_keys(true)[13]) != "playoff" \
			or str(LeagueSetup.setting_keys(true)[14]) != "over_glass" \
			or str(LeagueSetup.setting_keys(true)[15]) != "music" \
			or str(LeagueSetup.setting_keys(true)[16]) != "sound":
		fail("playoff keys %s" % str(LeagueSetup.setting_keys(true)))
		return
	# persistence: an 8-team custom league carries the configured count
	var src := LeagueScreens.sources(false)
	var eight := [0, 1, 2, 3, 4, 5, 6, 7]
	League.delete("NLPOFF")
	var l := League.assemble_league("NLPOFF", src, [0], true, Session.save_block(),
		0x7bff, false, MatchSettings.CAM_CLOSE, true, eight, League.pinfo_create([0]),
		{"conf": 1, "div": 1, "cgames": 1, "dgames": 1}, {}, 4)
	if l.custom_playoff_teams() != 4:
		fail("playoff count not stored: %d" % l.custom_playoff_teams())
		League.delete("NLPOFF")
		return
	l.set_custom_playoff_teams(6)
	if l.custom_playoff_teams() != 6:
		fail("playoff count not editable: %d" % l.custom_playoff_teams())
		League.delete("NLPOFF")
		return
	l.save()
	var back := League.open("NLPOFF")
	League.delete("NLPOFF")
	if back == null or back.custom_playoff_teams() != 6 or back.custom_teams().size() != 8:
		fail("playoff count lost on reopen")
		return
	# an out-of-range request clamps to the roster when persisted
	back.set_custom_playoff_teams(99)
	League.delete("NLPOFF")      # (the change wrote it again)
	if back.custom_playoff_teams() != 8:
		fail("playoff count not clamped on persist: %d" % back.custom_playoff_teams())
		return
	# seeding: highest against lowest; four teams give 1-4 and 2-3
	var ranked := [0, 1, 2, 3]
	if League.playoff_seed_pairs(ranked) != [[0, 3], [1, 2]]:
		fail("4-team seeding %s" % str(League.playoff_seed_pairs(ranked)))
		return
	var eight2 := [10, 11, 12, 13, 14, 15, 16, 17]
	var pairs := League.playoff_seed_pairs(eight2)
	if pairs != [[10, 17], [13, 14], [11, 16], [12, 15]]:
		fail("8-team seeding %s" % str(pairs))
		return
	# the regular-season and play-off schedule pages read disjoint SCHEDULE
	# regions: a play-off game never shows among the regular fixtures
	back.set_game(League.SEASON_GAMES, PackedByteArray([3, 15, 0, 1, 0, 0]))
	var fe2 := FrontEnd.new()
	var ls := LeagueScreens.new(fe2)
	var reg := ls.hub._sched_page_rows(back, 0, 1)
	var poff := ls.hub._sched_page_rows(back, 0, 1, true)
	fe2.free()
	var vc := 0
	for i in back.custom_game_count():
		var r := back.game(i)
		if r[0] != 0xff and r[2] != 0xff and r[3] != 0xff:
			vc += 1
	if poff.size() != 1 or reg.size() != vc or str(poff[0]["text"]).contains("No playoff games"):
		fail("playoff schedule separation %d/%d (expected %d)" % [reg.size(), poff.size(), vc])
		return
	print("new league: teams advancing to playoffs setting + seeding ok")

## hub Edit Lines and Team Settings persistence: line tables round-trip
## through the real database load path without touching other teams;
## per-team settings survive save/reload and build the exact match options
func _nl_lines_settings() -> void:
	var src := LeagueScreens.sources(false)
	League.delete("NLLINES")
	var l := League.assemble_league("NLLINES", src, [1], true, Session.save_block(),
		0x7bff, false, MatchSettings.CAM_CLOSE, true, [0, 1], League.pinfo_create([1]),
		{"conf": 1, "div": 1, "cgames": 1, "dgames": 1})
	var before: PackedByteArray = (l.file("TEAMS") as PackedByteArray).slice(1 * League.TEAM + 0xbc, 1 * League.TEAM + 0xbc + 0x30)
	var table := PackedByteArray()
	for i in 0x30:
		table.append(i % 28)
	if not League.store_lines(l, 0, table):
		fail("store lines refused")
		League.delete("NLLINES")
		return
	if (l.file("TEAMS") as PackedByteArray).slice(1 * League.TEAM + 0xbc, 1 * League.TEAM + 0xbc + 0x30) != before:
		fail("store lines touched another team")
		League.delete("NLLINES")
		return
	if League.store_lines(l, 26, table) or League.store_lines(l, 0, PackedByteArray([1, 2])):
		fail("store lines accepted garbage")
		League.delete("NLLINES")
		return
	var db := Database.open(l.file("TEAMS"), l.file("KEY"), l.file("ATT"))
	if db.load_team(0).line_table.slice(0, 0x28) != table.slice(0, 0x28):
		fail("saved lines do not load through the database")
		League.delete("NLLINES")
		return
	# team settings: different teams keep different records
	var a := League.team_setting_default()
	a["ctl"] = "Pad A"
	a["skaters"] = 4
	a["goalie"] = false
	a["lock"] = Sim.LOCK_GOALIE
	a["drop_pass"] = true
	a["pass_hesitation"] = true
	a["shot_hesitation"] = false
	var b := League.team_setting_default()
	b["ctl"] = "Pad B"
	b["cursor"] = 2
	b["drop_pass"] = false
	b["pass_hesitation"] = false
	b["shot_hesitation"] = true
	League.store_team_setting(l, 0, a)
	League.store_team_setting(l, 1, b)
	if League.team_setting_stored(l, 2) != {}:
		fail("unconfigured team reads configured")
		League.delete("NLLINES")
		return
	l.save()
	var back := League.open("NLLINES")
	League.delete("NLLINES")
	if back == null:
		fail("lines league did not reopen")
		return
	var a2 := League.team_setting(back, 0)
	var b2 := League.team_setting(back, 1)
	if a2["ctl"] != "Pad A" or b2["ctl"] != "Pad B" \
			or int(a2["skaters"]) != 4 or int(b2["cursor"]) != 2 \
			or int(a2["lock"]) != Sim.LOCK_GOALIE or bool(a2["goalie"]) != false \
			or not bool(a2["drop_pass"]) or not bool(a2["pass_hesitation"]) \
			or bool(a2["shot_hesitation"]) \
			or bool(b2["drop_pass"]) or bool(b2["pass_hesitation"]) \
			or not bool(b2["shot_hesitation"]):
		fail("team settings did not persist %s" % str(back.team_settings_all(back)))
		return
	if (back.file("TSET") as PackedByteArray).size() != 1 + 2 * League.TSET_ENTRY:
		fail("team settings entry width %d" % (back.file("TSET") as PackedByteArray).size())
		return
	if (back.file("TEAMS") as PackedByteArray).slice(0 * League.TEAM + 0xbc, 0 * League.TEAM + 0xbc + 0x28) != table.slice(0, 0x28):
		fail("lines did not survive reopen")
		return
	# match options carry stored sides only; the rest keeps engine defaults
	var opts := League.match_opts(back.team_setting_stored(back, 0), back.team_setting_stored(back, 2))
	if opts.get("goalie_home", true) != false or opts.get("skaters_home", 0) != 4 \
			or int(opts.get("lock_home", 0)) != Sim.LOCK_GOALIE \
			or opts.has("goalie_away") or opts.has("skaters_away"):
		fail("match opts leak across sides %s" % str(opts))
		return
	var both := League.match_opts(back.team_setting_stored(back, 0), back.team_setting_stored(back, 1))
	if not bool(both.get("drop_pass_home", false)) \
			or not bool(both.get("pass_hesitation_home", false)) \
			or bool(both.get("shot_hesitation_home", true)) \
			or bool(both.get("drop_pass_away", true)) \
			or bool(both.get("pass_hesitation_away", true)) \
			or not bool(both.get("shot_hesitation_away", false)):
		fail("match opts dropped gameplay stances %s" % str(both))
		return
	if League.match_opts({}, {}) != {}:
		fail("empty match opts not empty")
		return
	# malformed sidecars read as unconfigured, never poisoned
	var m := League.new()
	m.files["TSET"] = PackedByteArray([9, 9, 9])
	if m.team_settings_all(m) != {} or m.team_setting_stored(m, 0) != {}:
		fail("malformed team settings poisoned")
		return
	# rows show the same values as the Team Settings UI from real data
	var db2 := Database.open(l.file("TEAMS"), l.file("KEY"), l.file("ATT"))
	var plist := FrontMenu.lock_player_list(db2.load_team(0))
	if plist.is_empty():
		fail("no roster players for team settings")
		return
	var rows := LeagueHub.hub_team_settings_rows(League.team_setting(back, 0), ["Pad A", "Pad B"], plist)
	if rows.size() != 9 or not str(rows[0]).ends_with("Pad A") \
			or not str(rows[2]).ends_with("G") or not str(rows[4]).ends_with("Manual") \
			or not str(rows[5]).ends_with("4") or not str(rows[6]).ends_with("On") \
			or not str(rows[7]).ends_with("On") or not str(rows[8]).ends_with("Off"):
		fail("team settings rows %s" % str(rows))
		return
	print("new league: lines + team settings persistence ok")

## League Settings owns the shared gameplay rows; the per-team release stances
## (Drop Pass, Pass Hesitation, Shot Hesitation, in that order) live only in
## Team Settings, stay reachable through the settings scroll window, persist
## independently per team, and reach the shared match-launch options.
func _nl_gameplay_settings() -> void:
	var custom := LeagueSetup.setting_keys(true)
	if not custom.has("shot_power") or not custom.has("speed") or not custom.has("pass_speed") \
			or not custom.has("goalie_rebounds") or not custom.has("over_glass") \
			or custom.has("shot_hesitation") or custom.has("pass_hesitation") \
			or str(custom[custom.size() - 1]) != "speech" \
			or str(custom[custom.size() - 2]) != "sound":
		fail("gameplay setting keys %s" % str(custom))
		return
	var defs := League.team_setting_defs()
	var keys := []
	for d in defs:
		keys.append(str((d as Dictionary)["key"]))
	if keys.slice(keys.size() - 3) != ["drop_pass", "pass_hesitation", "shot_hesitation"]:
		fail("team gameplay setting order %s" % str(keys))
		return
	var defaults := League.team_setting_default()
	if bool(defaults.get("drop_pass", true)) or bool(defaults.get("pass_hesitation", true)) \
			or bool(defaults.get("shot_hesitation", true)):
		fail("team gameplay stance defaults %s" % str(defaults))
		return
	var plist := [{"roster": 0, "name": "Player"}]
	var rows := LeagueHub.hub_team_settings_rows(defaults, ["Pad"], plist)
	if rows.size() != defs.size() \
			or not str(rows[rows.size() - 3]).begins_with("Drop Pass: ") \
			or not str(rows[rows.size() - 2]).begins_with("Pass Hesitation: ") \
			or not str(rows[rows.size() - 1]).begins_with("Shot Hesitation: "):
		fail("team gameplay setting rows %s" % str(rows))
		return
	# every row (including the final qualifier) fits on the settings page
	var fe := FrontEnd.new()
	var ls := LeagueScreens.new(fe)
	var held := League.new()
	held.name = "NLGAMESET"
	var sheet_page := ls.hub.settings_page(held, LeagueSetup.default_state(0x7bff, false, 1), 0)
	if sheet_page["rows"].size() != custom.size() or MenuPaint.TOP + custom.size() * int(sheet_page["pitch"]) > MenuPaint.BAR_Y:
		fe.free()
		fail("settings page does not hold its %d rows" % custom.size())
		return

	# the full trailer round-trip keeps the three-value selectors and reads
	# Pass Speed from its own byte, never from the Custom team count
	var save_src := LeagueScreens.sources(false)
	League.delete("NLGAMESET")
	var saved := League.assemble_league("NLGAMESET", save_src, [0], true, Session.save_block(),
		0x7bff, false, MatchSettings.CAM_CLOSE, true, [0, 1], League.pinfo_create([0]),
		{"conf": 1, "div": 1, "cgames": 1, "dgames": 1}, {}, -1, 2, 2, 2, 1, 1)
	var saved_tr := saved.setup_trailer()
	var saved_st := LeagueSetup.default_state(saved.option_flags, saved_tr[0], saved_tr[1],
		saved_tr[3], saved_tr[4], saved_tr[5], saved_tr[6], saved.custom_teams().size(),
		saved.over_glass_shots())
	if int(saved_st.get("goalie", -1)) != 2 or int(saved_st.get("shot_power", -1)) != 2 \
			or int(saved_st.get("speed", -1)) != 2 or int(saved_st.get("pass_speed", -1)) != 1 \
			or int(saved_st.get("over_glass", -1)) != 1 or saved.over_glass_shots() != 1 \
			or saved_tr[2] != 7:
		League.delete("NLGAMESET")
		fe.free()
		fail("settings trailer/default_state %s/%s" % [str(saved_tr), str(saved_st)])
		return
	# in-game changes write the Session choices back into the league trailer
	var saved_keep := [Session.mode, Session.league, Session.league_dir, Session.league_name,
		MatchSettings.line_auto, MatchSettings.camera, MatchSettings.goalie_envelope, MatchSettings.shot_power,
		MatchSettings.speed, MatchSettings.pass_speed, MatchSettings.over_glass_shots]
	Session.mode = 2
	Session.league = saved
	Session.league_dir = (saved.dir as String).get_file()
	Session.league_name = saved.name
	MatchSettings.line_auto = true
	MatchSettings.camera = MatchSettings.CAM_FAR
	MatchSettings.goalie_envelope = 1
	MatchSettings.shot_power = 2
	MatchSettings.speed = 2
	MatchSettings.pass_speed = 1
	MatchSettings.over_glass_shots = 0
	fe.save_game_set()
	var live_tr := saved.setup_trailer()
	Session.mode = saved_keep[0]
	Session.league = saved_keep[1]
	Session.league_dir = saved_keep[2]
	Session.league_name = saved_keep[3]
	MatchSettings.line_auto = saved_keep[4]
	MatchSettings.camera = saved_keep[5]
	MatchSettings.goalie_envelope = saved_keep[6]
	MatchSettings.shot_power = saved_keep[7]
	MatchSettings.speed = saved_keep[8]
	MatchSettings.pass_speed = saved_keep[9]
	MatchSettings.over_glass_shots = saved_keep[10]
	League.delete("NLGAMESET")
	if live_tr != [true, MatchSettings.CAM_FAR, 3, 1, 2, 2, 1]:
		fe.free()
		fail("in-game settings did not reach the league trailer %s" % str(live_tr))
		return

	# match setup packs the Goalie Envelope pixels Main accepts, not the
	# selector index; explicit opts still win
	var md_keep := [MatchSettings.line_auto, MatchSettings.goalie_envelope, MatchSettings.shot_power,
		MatchSettings.speed, MatchSettings.pass_speed, MatchSettings.over_glass_shots]
	MatchSettings.line_auto = true
	MatchSettings.goalie_envelope = 2
	MatchSettings.shot_power = 2
	MatchSettings.speed = 2
	MatchSettings.pass_speed = 1
	MatchSettings.over_glass_shots = 1
	var md := {}
	FrontEnd.apply_match_defaults(md)
	if md != {"line_auto": true, "goalie_envelope": 32, "goalie_envelope_depth": 8,
			"shot_power": 2, "speed": 2, "pass_speed": 1, "over_glass_shots": 1,
			"goalie_rebounds": 0}:
		MatchSettings.line_auto = md_keep[0]
		MatchSettings.goalie_envelope = md_keep[1]
		MatchSettings.shot_power = md_keep[2]
		MatchSettings.speed = md_keep[3]
		MatchSettings.pass_speed = md_keep[4]
		MatchSettings.over_glass_shots = md_keep[5]
		fe.free()
		fail("match defaults lost the goalie pixels %s" % str(md))
		return
	var md2 := {"goalie_envelope": 0, "goalie_envelope_depth": 0, "shot_power": 0,
		"over_glass_shots": 0}
	FrontEnd.apply_match_defaults(md2)
	MatchSettings.line_auto = md_keep[0]
	MatchSettings.goalie_envelope = md_keep[1]
	MatchSettings.shot_power = md_keep[2]
	MatchSettings.speed = md_keep[3]
	MatchSettings.pass_speed = md_keep[4]
	MatchSettings.over_glass_shots = md_keep[5]
	if md2 != {"goalie_envelope": 0, "goalie_envelope_depth": 0, "shot_power": 0,
			"line_auto": true, "speed": 2, "pass_speed": 1, "over_glass_shots": 0,
			"goalie_rebounds": 0}:
		fe.free()
		fail("explicit match opts were overwritten %s" % str(md2))
		return

	# per-team stances persist independently and prepare_league_match maps the
	# controller's team to the home side without swapping the opponent's values
	var src := LeagueScreens.sources(false)
	League.delete("NLSTANCE")
	var l := League.assemble_league("NLSTANCE", src, [0], true, Session.save_block(),
		0x7bff, false, MatchSettings.CAM_CLOSE, true, [0, 1], League.pinfo_create([0]),
		{"conf": 1, "div": 1, "cgames": 1, "dgames": 1})
	var home := League.team_setting_default()
	home["drop_pass"] = true
	home["pass_hesitation"] = false
	home["shot_hesitation"] = true
	var away := League.team_setting_default()
	away["drop_pass"] = false
	away["pass_hesitation"] = true
	away["shot_hesitation"] = false
	League.store_team_setting(l, 0, home)
	League.store_team_setting(l, 1, away)
	var keep := [Session.p1_team, Session.p1_side, Session.p1_device, Session.p1_profile,
		Session.p2_team, Session.p2_side, Session.p2_device, Session.p2_profile]
	var opts := LeagueScreens.prepare_league_match(l, 0, 0, 1)
	Session.p1_team = keep[0]
	Session.p1_side = keep[1]
	Session.p1_device = keep[2]
	Session.p1_profile = keep[3]
	Session.p2_team = keep[4]
	Session.p2_side = keep[5]
	Session.p2_device = keep[6]
	Session.p2_profile = keep[7]
	if not bool(opts.get("drop_pass_home", false)) \
			or bool(opts.get("pass_hesitation_home", true)) \
			or not bool(opts.get("shot_hesitation_home", false)) \
			or bool(opts.get("drop_pass_away", true)) \
			or not bool(opts.get("pass_hesitation_away", false)) \
			or bool(opts.get("shot_hesitation_away", true)):
		League.delete("NLSTANCE")
		fe.free()
		fail("league launch gameplay stances %s" % str(opts))
		return
	# the Team Settings rows 6/7/8 toggle their own stance and persist it
	var ui := League.team_setting(l, 2)
	ls.hub._hub_team_settings_change(l, 2, ui, ["Pad"], plist, 6, 1)
	ui = League.team_setting(l, 2)
	if not bool(ui["drop_pass"]) or bool(ui["pass_hesitation"]) or bool(ui["shot_hesitation"]):
		League.delete("NLSTANCE")
		fe.free()
		fail("Drop Pass row changed another stance %s" % str(ui))
		return
	ls.hub._hub_team_settings_change(l, 2, ui, ["Pad"], plist, 7, 1)
	ui = League.team_setting(l, 2)
	if not bool(ui["pass_hesitation"]) or bool(ui["shot_hesitation"]):
		League.delete("NLSTANCE")
		fe.free()
		fail("Pass Hesitation row changed another stance %s" % str(ui))
		return
	ls.hub._hub_team_settings_change(l, 2, ui, ["Pad"], plist, 8, 1)
	ui = League.team_setting(l, 2)
	if not bool(ui["shot_hesitation"]):
		League.delete("NLSTANCE")
		fe.free()
		fail("Shot Hesitation row did not persist %s" % str(ui))
		return
	League.delete("NLSTANCE")
	fe.free()

	# older TSET layouts: 39 bytes (one Advanced Shot Logic byte) and 40 bytes
	# (shot/pass split before Drop Pass) still read without losing stances
	var m := League.new()
	var legacy := PackedByteArray()
	legacy.append(1)
	legacy.resize(1 + League.TSET_ENTRY_LEGACY)
	legacy[1] = 0
	legacy[1 + 38] = 1
	m.files["TSET"] = legacy
	var old := League.team_setting_stored(m, 0)
	if not bool(old.get("shot_hesitation", false)) \
			or not bool(old.get("pass_hesitation", false)) \
			or not bool(old.get("drop_pass", false)):
		fail("legacy Advanced Shot Logic did not map to all stances %s" % str(old))
		return
	var pre := PackedByteArray()
	pre.append(1)
	pre.resize(1 + League.TSET_ENTRY_PRE_DROP)
	pre[1] = 0
	pre[1 + 38] = 1
	pre[1 + 39] = 0
	m.files["TSET"] = pre
	var pd := League.team_setting_stored(m, 0)
	if not bool(pd.get("shot_hesitation", false)) \
			or bool(pd.get("pass_hesitation", true)) \
			or bool(pd.get("drop_pass", true)):
		fail("pre-Drop-Pass TSET lost stances %s" % str(pd))
		return
	print("new league: gameplay settings and team stances ok")

## Goalie save envelope: the Original / Bigger / Exaggerated selector, its
## lateral/depth dimensions, the settings row and the toggle. Session-scoped
## like line_auto. The envelope is rectangular: wide laterally (X axis, across
## the goal mouth) and narrow in depth (Y axis).
func _goalie_envelope() -> void:
	# dimensions for the three selector indices: [lateral half-width, depth half-tolerance]
	MatchSettings.goalie_envelope = 0
	if MatchSettings.goalie_envelope_lateral() != 0 or MatchSettings.goalie_envelope_depth() != 0:
		fail("goalie envelope original dims %d,%d" % [MatchSettings.goalie_envelope_lateral(), MatchSettings.goalie_envelope_depth()])
		return
	MatchSettings.goalie_envelope = 1
	if MatchSettings.goalie_envelope_lateral() != 16 or MatchSettings.goalie_envelope_depth() != 6:
		fail("goalie envelope bigger dims %d,%d" % [MatchSettings.goalie_envelope_lateral(), MatchSettings.goalie_envelope_depth()])
		MatchSettings.goalie_envelope = 0
		return
	MatchSettings.goalie_envelope = 2
	if MatchSettings.goalie_envelope_lateral() != 32 or MatchSettings.goalie_envelope_depth() != 8:
		fail("goalie envelope exaggerated dims %d,%d" % [MatchSettings.goalie_envelope_lateral(), MatchSettings.goalie_envelope_depth()])
		MatchSettings.goalie_envelope = 0
		return
	# sanitize: accepted values pass through, anything else falls back to 0
	if MatchSettings.goalie_envelope_lateral_for(0) != 0 or MatchSettings.goalie_envelope_lateral_for(16) != 16 \
			or MatchSettings.goalie_envelope_lateral_for(32) != 32 or MatchSettings.goalie_envelope_lateral_for(9) != 0 \
			or MatchSettings.goalie_envelope_lateral_for(-1) != 0:
		fail("goalie envelope lateral_for sanitize")
		MatchSettings.goalie_envelope = 0
		return
	if MatchSettings.goalie_envelope_depth_for(0) != 0 or MatchSettings.goalie_envelope_depth_for(6) != 6 \
			or MatchSettings.goalie_envelope_depth_for(8) != 8 or MatchSettings.goalie_envelope_depth_for(9) != 0 \
			or MatchSettings.goalie_envelope_depth_for(-1) != 0:
		fail("goalie envelope depth_for sanitize")
		MatchSettings.goalie_envelope = 0
		return
	# cycle forward wraps 0 -> 1 -> 2 -> 0; backward wraps 0 -> 2 -> 1 -> 0
	MatchSettings.goalie_envelope = 0
	MatchSettings.goalie_envelope_cycle(1)
	if MatchSettings.goalie_envelope != 1:
		fail("goalie envelope cycle forward %d" % MatchSettings.goalie_envelope)
		MatchSettings.goalie_envelope = 0
		return
	MatchSettings.goalie_envelope_cycle(1)
	if MatchSettings.goalie_envelope != 2:
		fail("goalie envelope cycle forward 2 %d" % MatchSettings.goalie_envelope)
		MatchSettings.goalie_envelope = 0
		return
	MatchSettings.goalie_envelope_cycle(1)
	if MatchSettings.goalie_envelope != 0:
		fail("goalie envelope cycle forward wrap %d" % MatchSettings.goalie_envelope)
		MatchSettings.goalie_envelope = 0
		return
	MatchSettings.goalie_envelope_cycle(-1)
	if MatchSettings.goalie_envelope != 2:
		fail("goalie envelope cycle backward %d" % MatchSettings.goalie_envelope)
		MatchSettings.goalie_envelope = 0
		return
	# the settings row: Goalie Envelope with the three labels
	var rows := FrontMenu.settings_entries(0x7bff, 2, true)
	if rows.size() != 16:
		fail("goalie envelope settings rows %d" % rows.size())
		MatchSettings.goalie_envelope = 0
		return
	var at := InGameScreens.setting_index("Goalie Envelope")
	var e := rows[at] as MenuHub.Entry
	if e.values != PackedStringArray(MatchSettings.GOALIE_ENVELOPE_LABELS) or e.value != MatchSettings.goalie_envelope:
		fail("goalie envelope settings entry %s @ %d" % [str(e.values), e.value])
		MatchSettings.goalie_envelope = 0
		return
	# toggled_flags at that row cycles the selector and leaves flags untouched
	var keep_flags := 0x7bff
	MatchSettings.goalie_envelope = 0
	if FrontMenu.toggled_flags(keep_flags, at, true) != keep_flags or MatchSettings.goalie_envelope != 1:
		fail("goalie envelope toggle flags/value")
		MatchSettings.goalie_envelope = 0
		return
	if FrontMenu.toggled_flags(keep_flags, at, true) != keep_flags or MatchSettings.goalie_envelope != 2:
		fail("goalie envelope toggle to exaggerated")
		MatchSettings.goalie_envelope = 0
		return
	MatchSettings.goalie_envelope = 0
	print("goalie envelope: Original/Bigger/Exaggerated dimensions, row and toggle ok")

## helper: place a stationary puck at (px, py) relative to the goalie, run
## puck_player_interaction, and report whether the goalie took the puck.
func _goalie_envelope_try_save(sim: Sim, goalie: Entity, px: int, py: int) -> bool:
	sim.puck_carrier = -1
	sim.puck.set_pos(px, py)
	sim.puck.vx = 0
	sim.puck.vy = 0
	sim.puck.vz = 0
	sim.puck.zi = 0
	PuckLogic.puck_player_interaction(sim, sim.puck, goalie.slot)
	return sim.puck_carrier == goalie.slot

## the expanded save envelope: rectangular lateral coverage. A puck inside the
## wide-lateral / narrow-depth rectangle must be saved; one outside it must not
## be intercepted by the envelope; Original must add no coverage.
func _goalie_envelope_save() -> void:
	var sim := Sim.new()
	run_until_play(sim, 1200)
	# home goalie: line_slot == 0 among the home team
	var goalie: Entity = null
	for i in 6:
		if sim.entities[i].line_slot == 0:
			goalie = sim.entities[i]
			break
	if goalie == null:
		fail("goalie envelope save: no home goalie")
		return
	# clear goalie state so puck_player_interaction processes him
	goalie.flags = goalie.flags & ~Entity.F_ARRIVED
	goalie.timer_c = 0
	goalie.timer_d = 0
	goalie.anim = 0

	var gx := goalie.xi
	var gy := goalie.yi

	# --- Original: no additional envelope coverage ---
	sim.goalie_envelope_lateral = 0
	sim.goalie_envelope_depth = 0
	# a puck beside him, out of his own reach (the original's: some ten pixels), goes past; the
	# same puck is Bigger's below
	if _goalie_envelope_try_save(sim, goalie, gx + 14, gy):
		fail("goalie envelope Original intercepted a puck beside the goalie")
		sim.goalie_envelope_lateral = 0
		sim.goalie_envelope_depth = 0
		return
	# a puck directly on the goalie is still stopped by stock mechanics
	if not _goalie_envelope_try_save(sim, goalie, gx, gy):
		fail("goalie envelope Original did not stop a puck on the goalie")
		sim.goalie_envelope_lateral = 0
		sim.goalie_envelope_depth = 0
		return

	# --- Bigger: lateral half-width 16, depth tolerance 6 ---
	sim.goalie_envelope_lateral = 16
	sim.goalie_envelope_depth = 6
	# inside the rectangle: lateral offset 14 (<16), depth offset 0 -> saved
	if not _goalie_envelope_try_save(sim, goalie, gx + 14, gy):
		fail("goalie envelope Bigger did not save a puck inside the rectangle (+14,0)")
		sim.goalie_envelope_lateral = 0
		sim.goalie_envelope_depth = 0
		return
	# inside the rectangle: lateral offset -10 (<16) -> saved (other side)
	if not _goalie_envelope_try_save(sim, goalie, gx - 10, gy):
		fail("goalie envelope Bigger did not save a puck inside the rectangle (-10,0)")
		sim.goalie_envelope_lateral = 0
		sim.goalie_envelope_depth = 0
		return
	# outside lateral boundary: lateral offset 20 (>16), depth 0 -> NOT envelope-intercepted
	if _goalie_envelope_try_save(sim, goalie, gx + 20, gy):
		fail("goalie envelope Bigger intercepted a puck outside the lateral boundary (+20,0)")
		sim.goalie_envelope_lateral = 0
		sim.goalie_envelope_depth = 0
		return
	# outside depth tolerance: lateral 0, depth offset 11 (>6, and out of his own reach) -> NOT
	# envelope-intercepted
	if _goalie_envelope_try_save(sim, goalie, gx, gy + 11):
		fail("goalie envelope Bigger intercepted a puck outside the depth tolerance (0,+11)")
		sim.goalie_envelope_lateral = 0
		sim.goalie_envelope_depth = 0
		return

	# --- Exaggerated: lateral half-width 32, depth tolerance 8 ---
	sim.goalie_envelope_lateral = 32
	sim.goalie_envelope_depth = 8
	# inside the rectangle: lateral offset 24 (<32), depth 0 -> saved
	if not _goalie_envelope_try_save(sim, goalie, gx + 24, gy):
		fail("goalie envelope Exaggerated did not save a puck inside the rectangle (+24,0)")
		sim.goalie_envelope_lateral = 0
		sim.goalie_envelope_depth = 0
		return
	# inside the rectangle: lateral offset -24 (<32) -> saved (other side)
	if not _goalie_envelope_try_save(sim, goalie, gx - 24, gy):
		fail("goalie envelope Exaggerated did not save a puck inside the rectangle (-24,0)")
		sim.goalie_envelope_lateral = 0
		sim.goalie_envelope_depth = 0
		return
	# outside lateral boundary: lateral offset 36 (>32) -> NOT intercepted
	if _goalie_envelope_try_save(sim, goalie, gx + 36, gy):
		fail("goalie envelope Exaggerated intercepted a puck outside the lateral boundary (+36,0)")
		sim.goalie_envelope_lateral = 0
		sim.goalie_envelope_depth = 0
		return
	# outside depth tolerance: lateral 0, depth offset 12 (>8) -> NOT intercepted
	if _goalie_envelope_try_save(sim, goalie, gx, gy + 12):
		fail("goalie envelope Exaggerated intercepted a puck outside the depth tolerance (0,+12)")
		sim.goalie_envelope_lateral = 0
		sim.goalie_envelope_depth = 0
		return
	# close-range depth-only approach: puck directly in front of the goalie on
	# the rink side within lateral but just beyond depth tolerance should not be
	# envelope-intercepted merely for being near the goalie
	if _goalie_envelope_try_save(sim, goalie, gx + 4, gy + 10):
		fail("goalie envelope intercepted a close-range rink-side puck outside depth tolerance")
		sim.goalie_envelope_lateral = 0
		sim.goalie_envelope_depth = 0
		return

	sim.goalie_envelope_lateral = 0
	sim.goalie_envelope_depth = 0
	print("goalie envelope: rectangular lateral coverage saved/intercepted correctly")

## Shot Power mapping: verify the Harder lookup table exactly and that Original
## leaves ratings unmodified.
func _shot_power_mapping() -> void:
	var expected_hard := [4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18, 18]
	var expected_harder := [8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 17, 18, 18, 19, 19, 20]

	# Original: unmodified rating
	MatchSettings.shot_power = 0
	for r in 16:
		if MatchSettings.shot_power_effective(r) != r:
			fail("shot power Original rating %d -> %d" % [r, MatchSettings.shot_power_effective(r)])
			MatchSettings.shot_power = 0
			return

	# Hard: explicit mild mapping
	MatchSettings.shot_power = 1
	for r in 16:
		var got := MatchSettings.shot_power_effective(r)
		if got != expected_hard[r]:
			fail("shot power Hard rating %d -> %d, want %d" % [r, got, expected_hard[r]])
			MatchSettings.shot_power = 0
			return

	# Harder: explicit full mapping
	MatchSettings.shot_power = 2
	for r in 16:
		var got := MatchSettings.shot_power_effective(r)
		if got != expected_harder[r]:
			fail("shot power Harder rating %d -> %d, want %d" % [r, got, expected_harder[r]])
			MatchSettings.shot_power = 0
			return

	# sanitize: invalid -> Original (0)
	if MatchSettings.shot_power_for(99) != 0 or MatchSettings.shot_power_for(-1) != 0:
		fail("shot power_for sanitize")
		MatchSettings.shot_power = 0
		return

	# toggle: 0 -> 1 -> 2 -> 0
	MatchSettings.shot_power = 0
	MatchSettings.shot_power_toggle()
	if MatchSettings.shot_power != 1:
		fail("shot power toggle to Hard %d" % MatchSettings.shot_power)
		MatchSettings.shot_power = 0
		return
	MatchSettings.shot_power_toggle()
	if MatchSettings.shot_power != 2:
		fail("shot power toggle to Harder %d" % MatchSettings.shot_power)
		MatchSettings.shot_power = 0
		return
	MatchSettings.shot_power_toggle()
	if MatchSettings.shot_power != 0:
		fail("shot power toggle to Original %d" % MatchSettings.shot_power)
		MatchSettings.shot_power = 0
		return

	# label order
	var labels := MatchSettings.SHOT_POWER_LABELS
	if labels.size() != 3 or labels[0] != "Original" or labels[1] != "Hard" or labels[2] != "Harder":
		fail("shot power labels %s" % str(labels))
		MatchSettings.shot_power = 0
		return

	MatchSettings.shot_power = 0
	print("shot power: mapping exact for Original, Hard and Harder")

## Shot Power reaches the actual puck-velocity calculation: do_shot uses the
## mapped skill, so Harder produces a measurably larger shot_power and thus
## larger puck launch velocity. Stronger shooters keep their relative edge.
func _shot_power_velocity() -> void:
	# Build a minimal sim with a shooter carrying the puck, then compare
	# do_shot shot_power between Original, Hard and Harder for the same shooter.
	var sim := Sim.new()
	run_until_play(sim, 1200)

	# find a home skater (not goalie) to use as shooter
	var shooter: Entity = null
	for i in 6:
		if sim.entities[i].line_slot > 0:
			shooter = sim.entities[i]
			break
	if shooter == null:
		fail("shot power velocity: no home skater")
		return
	shooter.shot_skill = 15   # max rating, should exceed original max under Harder

	# the same shot with each setting. The wind-up (shot_control) is the same for all; the
	# setting counts when the puck leaves the stick (do_shot)
	var power := [0, 0, 0]
	var speed := [0, 0, 0]
	for setting in 3:
		MatchSettings.shot_power = setting
		shooter.set_pos(0, 0)
		shooter.vx = 0
		shooter.vy = 0
		shooter.anim = Anim.GLIDE
		sim.puck.set_pos(0, 0)
		sim.puck_carrier = shooter.slot
		sim.pending_dir = 0
		sim.seed = 0x24681357
		sim.shot_power = 0xf
		PuckLogic.do_shot(sim, shooter)
		power[setting] = sim.shot_power
		speed[setting] = sim.shot_velocity_captured
	var power_orig: int = power[0]
	var power_hard: int = power[1]
	var power_harder: int = power[2]
	MatchSettings.shot_power = 0

	if speed[1] <= speed[0] or speed[2] <= speed[1]:
		fail("shot power velocity: puck speeds %s do not rise" % str(speed))
		return
	if power_hard <= power_orig:
		fail("shot power velocity: Hard %d not > Original %d for max shooter" % [power_hard, power_orig])
		return
	if power_harder <= power_hard:
		fail("shot power velocity: Harder %d not > Hard %d for max shooter" % [power_harder, power_hard])
		return
	print("shot power: Hard (%d) and Harder (%d) both stronger than Original (%d)" % [power_hard, power_harder, power_orig])

## Speed mapping: verify the Fast and Faster lookup tables exactly and that
## Original leaves ratings unmodified.
func _speed_mapping() -> void:
	var expected_fast := [4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18, 18]
	var expected_faster := [8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 17, 18, 18, 19, 19, 20]

	# Original: unmodified rating
	MatchSettings.speed = 0
	for r in 16:
		if MatchSettings.speed_effective(r) != r:
			fail("speed Original rating %d -> %d" % [r, MatchSettings.speed_effective(r)])
			MatchSettings.speed = 0
			return

	# Fast: explicit mild mapping
	MatchSettings.speed = 1
	for r in 16:
		var got := MatchSettings.speed_effective(r)
		if got != expected_fast[r]:
			fail("speed Fast rating %d -> %d, want %d" % [r, got, expected_fast[r]])
			MatchSettings.speed = 0
			return

	# Faster: explicit full mapping
	MatchSettings.speed = 2
	for r in 16:
		var got := MatchSettings.speed_effective(r)
		if got != expected_faster[r]:
			fail("speed Faster rating %d -> %d, want %d" % [r, got, expected_faster[r]])
			MatchSettings.speed = 0
			return

	# sanitize: invalid -> Original (0)
	if MatchSettings.speed_for(99) != 0 or MatchSettings.speed_for(-1) != 0:
		fail("speed speed_for sanitize")
		MatchSettings.speed = 0
		return

	# toggle: 0 -> 1 -> 2 -> 0
	MatchSettings.speed = 0
	MatchSettings.speed_toggle()
	if MatchSettings.speed != 1:
		fail("speed toggle to Fast %d" % MatchSettings.speed)
		MatchSettings.speed = 0
		return
	MatchSettings.speed_toggle()
	if MatchSettings.speed != 2:
		fail("speed toggle to Faster %d" % MatchSettings.speed)
		MatchSettings.speed = 0
		return
	MatchSettings.speed_toggle()
	if MatchSettings.speed != 0:
		fail("speed toggle to Original %d" % MatchSettings.speed)
		MatchSettings.speed = 0
		return

	# label order
	var labels := MatchSettings.SPEED_LABELS
	if labels.size() != 3 or labels[0] != "Original" or labels[1] != "Fast" or labels[2] != "Faster":
		fail("speed labels %s" % str(labels))
		MatchSettings.speed = 0
		return

	MatchSettings.speed = 0
	print("speed: mapping exact for Original, Fast and Faster")

## Speed reaches the actual movement calculation: skating_accelerate uses the
## mapped speed_skill, so Faster produces measurably larger acceleration per
## step and thus reaches max speed sooner (higher actual skating velocity).
func _speed_velocity() -> void:
	var sim := Sim.new()
	run_until_play(sim, 1200)

	# find a home skater (not goalie)
	var skater: Entity = null
	for i in 6:
		if sim.entities[i].line_slot > 0:
			skater = sim.entities[i]
			break
	if skater == null:
		fail("speed velocity: no home skater")
		return

	# set max speed rating
	skater.speed_skill = 15
	skater.stamina = 0x1000
	skater.energy = 0x1000
	skater.weight = 0x40  # average weight

	# capture initial velocity (should be ~0)
	var vx0 := skater.vx
	var vy0 := skater.vy

	# --- Original: accelerate one step facing right (dir 2) ---
	MatchSettings.speed = 0
	skater.vx = 0
	skater.vy = 0
	sim.skating_accelerate(skater, 2, 1)
	var vx_orig := skater.vx
	var vy_orig := skater.vy

	# --- Fast --- ---
	MatchSettings.speed = 1
	skater.vx = 0
	skater.vy = 0
	sim.skating_accelerate(skater, 2, 1)
	var vx_fast := skater.vx
	var vy_fast := skater.vy

	# --- Faster: accelerate one step facing right (dir 2) ---
	MatchSettings.speed = 2
	skater.vx = 0
	skater.vy = 0
	sim.skating_accelerate(skater, 2, 1)
	var vx_faster := skater.vx
	var vy_faster := skater.vy

	MatchSettings.speed = 0

	if vx_fast <= vx_orig:
		fail("speed velocity: Fast vx %d not > Original vx %d for max skater" % [vx_fast, vx_orig])
		return
	if vx_faster <= vx_fast:
		fail("speed velocity: Faster vx %d not > Fast vx %d for max skater" % [vx_faster, vx_fast])
		return
	print("speed: Fast (%d) and Faster (%d) both higher than Original (%d)" % [vx_fast, vx_faster, vx_orig])

## Speed max velocity: sustained skating reaches a higher top speed under Faster
## because the speed cap scales with the effective rating. Skate for many steps
## until velocity plateaus, then compare Original vs Fast vs Faster.
func _speed_max_velocity() -> void:
	var sim := Sim.new()
	run_until_play(sim, 1200)

	# find a home skater (not goalie)
	var skater: Entity = null
	for i in 6:
		if sim.entities[i].line_slot > 0:
			skater = sim.entities[i]
			break
	if skater == null:
		fail("speed max velocity: no home skater")
		return

	skater.speed_skill = 15
	skater.stamina = 0x1000
	skater.energy = 0x1000
	skater.weight = 0x40

	# helper: skate N steps facing right, return final speed squared
	var skate_steps := func(spd_setting: int) -> int:
		MatchSettings.speed = spd_setting
		skater.vx = 0
		skater.vy = 0
		var best2 := 0
		for _i in 200:
			sim.skating_accelerate(skater, 2, 1)
			var sp2 := skater.vx * skater.vx + skater.vy * skater.vy
			if sp2 > best2:
				best2 = sp2
		return best2

	# --- Original max speed ---
	var orig_max2: int = skate_steps.call(0)

	# --- Fast max speed ---
	var fast_max2: int = skate_steps.call(1)

	# --- Faster max speed ---
	var faster_max2: int = skate_steps.call(2)

	MatchSettings.speed = 0

	if fast_max2 <= orig_max2:
		fail("speed max velocity: Fast %d not > Original %d for sustained skating" % [fast_max2, orig_max2])
		return
	if faster_max2 <= fast_max2:
		fail("speed max velocity: Faster %d not > Fast %d for sustained skating" % [faster_max2, fast_max2])
		return
	print("speed max velocity: Fast (%d) and Faster (%d) both > Original (%d)" % [fast_max2, faster_max2, orig_max2])

## Speed with puck: a puck carrier skates faster under Fast and Faster too.
func _speed_puck_carrier() -> void:
	var sim := Sim.new()
	run_until_play(sim, 1200)

	var skater: Entity = null
	for i in 6:
		if sim.entities[i].line_slot > 0:
			skater = sim.entities[i]
			break
	if skater == null:
		fail("speed puck carrier: no home skater")
		return

	skater.speed_skill = 15
	skater.stamina = 0x1000
	skater.energy = 0x1000
	skater.weight = 0x40

	# make the skater the puck carrier
	sim.puck_carrier = skater.slot

	var skate_steps := func(spd_setting: int) -> int:
		MatchSettings.speed = spd_setting
		skater.vx = 0
		skater.vy = 0
		var best2 := 0
		for _i in 200:
			sim.skating_accelerate(skater, 2, 1)
			var sp2 := skater.vx * skater.vx + skater.vy * skater.vy
			if sp2 > best2:
				best2 = sp2
		return best2

	var orig_max2: int = skate_steps.call(0)
	var fast_max2: int = skate_steps.call(1)
	var faster_max2: int = skate_steps.call(2)

	MatchSettings.speed = 0

	if fast_max2 <= orig_max2:
		fail("speed puck carrier: Fast %d not > Original %d" % [fast_max2, orig_max2])
		return
	if faster_max2 <= fast_max2:
		fail("speed puck carrier: Faster %d not > Fast %d" % [faster_max2, fast_max2])
		return
	print("speed puck carrier: Fast (%d) and Faster (%d) both > Original (%d) with puck" % [fast_max2, faster_max2, orig_max2])

## Pass Speed mapping: verify Original / 1.3x labels and sanitization.
func _pass_speed_mapping() -> void:
	var labels := MatchSettings.PASS_SPEED_LABELS
	if labels.size() != 2 or labels[0] != "Original" or labels[1] != "1.3x":
		fail("pass speed labels %s" % str(labels))
		MatchSettings.pass_speed = 0
		return

	# Original: multiplier num 10 (1x)
	MatchSettings.pass_speed = 0
	if MatchSettings.pass_speed_multiplier_num() != 10:
		fail("pass speed Original multiplier %d" % MatchSettings.pass_speed_multiplier_num())
		MatchSettings.pass_speed = 0
		return

	# 1.3x: multiplier num 13 (1.3x)
	MatchSettings.pass_speed = 1
	if MatchSettings.pass_speed_multiplier_num() != 13:
		fail("pass speed 1.3x multiplier %d" % MatchSettings.pass_speed_multiplier_num())
		MatchSettings.pass_speed = 0
		return

	# sanitize: invalid -> Original (0)
	if MatchSettings.pass_speed_for(99) != 0 or MatchSettings.pass_speed_for(-1) != 0:
		fail("pass speed sanitize")
		MatchSettings.pass_speed = 0
		return

	# toggle: 0 -> 1 -> 0
	MatchSettings.pass_speed = 0
	MatchSettings.pass_speed_toggle()
	if MatchSettings.pass_speed != 1:
		fail("pass speed toggle to 1.3x %d" % MatchSettings.pass_speed)
		MatchSettings.pass_speed = 0
		return
	MatchSettings.pass_speed_toggle()
	if MatchSettings.pass_speed != 0:
		fail("pass speed toggle to Original %d" % MatchSettings.pass_speed)
		MatchSettings.pass_speed = 0
		return

	MatchSettings.pass_speed = 0
	print("pass speed: mapping exact for Original and 1.3x")

## Pass Speed velocity: 1.3x scales B-button pass velocity while preserving
## direction. do_pass sets sim.shot_power which feeds blind pass and pass_lead;
## pass_to_entity sets vx/vy directly. Verify both paths.
func _pass_speed_velocity() -> void:
	var sim := Sim.new()
	run_until_play(sim, 1200)

	var skater: Entity = null
	for i in 6:
		if sim.entities[i].line_slot > 0:
			skater = sim.entities[i]
			break
	if skater == null:
		fail("pass speed velocity: no home skater")
		return

	skater.pass_skill = 10
	skater.stamina = 0x1000
	skater.energy = 0x1000
	skater.pass_ok = 0

	# the same pass with either setting: the puck's velocity. The passer stands still (his own
	# velocity is added to a blind pass); `mate` is the only one who can receive it, or null
	var launch := func(setting: int, mate: Entity) -> Vector2i:
		for i in 6:
			var p := sim.entities[i]
			p.flags2 |= Entity.F2_UNSELECTABLE
			p.vx = 0
			p.vy = 0
		skater.set_pos(-100, 0)
		sim.puck.set_pos(-100, 0)
		if mate != null:
			mate.flags2 &= ~Entity.F2_UNSELECTABLE
			mate.set_pos(20, 0)
		MatchSettings.pass_speed = setting
		sim.puck_carrier = skater.slot
		sim.puck.vx = 0
		sim.puck.vy = 0
		sim.puck.vz = 0
		sim.pending_dir = 2  # right
		sim.seed = 0x24681357
		PuckLogic.do_pass(sim, skater)
		MatchSettings.pass_speed = 0
		return Vector2i(sim.puck.vx, sim.puck.vy)

	# a pass to a team mate gets there sooner (its flight time is a whole number of ticks, so
	# not exactly 1.3 times)
	var receiver: Entity = null
	for i in 6:
		if sim.entities[i] != skater and sim.entities[i].line_slot > 0:
			receiver = sim.entities[i]
	var led: Vector2i = launch.call(0, receiver)
	var led_fast: Vector2i = launch.call(1, receiver)
	if sim.pass_target != receiver.slot or led.x <= 0 or led_fast.x <= led.x:
		fail("pass speed velocity: to a team mate %s, 1.3x %s" % [str(led), str(led_fast)])
		return

	# --- a blind pass ---
	var orig: Vector2i = launch.call(0, null)
	var fast: Vector2i = launch.call(1, null)
	var orig_vx := orig.x
	var orig_vy := orig.y
	var fast_vx := fast.x
	var fast_vy := fast.y

	if orig_vx == 0 and orig_vy == 0:
		fail("pass speed velocity: Original blind pass produced zero velocity")
		return

	# 1.3x should produce ~1.3x velocity in each component
	var expected_vx := (orig_vx * 13) / 10
	var expected_vy := (orig_vy * 13) / 10
	var tolerance := 2  # integer division rounding tolerance
	if absi(fast_vx - expected_vx) > tolerance or absi(fast_vy - expected_vy) > tolerance:
		fail("pass speed velocity: 1.3x (%d,%d) not ~1.3x Original (%d,%d), expected (~%d,~%d)" %
			[fast_vx, fast_vy, orig_vx, orig_vy, expected_vx, expected_vy])
		return

	# direction preserved: sign of each component should match
	if (orig_vx < 0) != (fast_vx < 0) and orig_vx != 0:
		fail("pass speed velocity: 1.3x vx sign flipped vs Original")
		return
	if (orig_vy < 0) != (fast_vy < 0) and orig_vy != 0:
		fail("pass speed velocity: 1.3x vy sign flipped vs Original")
		return

	print("pass speed: 1.3x blind pass velocity ~1.3x Original, direction preserved")

## Pass Speed does not affect shots: do_shot path is untouched.
func _pass_speed_not_shot() -> void:
	var sim := Sim.new()
	run_until_play(sim, 1200)

	var skater: Entity = null
	for i in 6:
		if sim.entities[i].line_slot > 0:
			skater = sim.entities[i]
			break
	if skater == null:
		fail("pass speed not shot: no home skater")
		return

	skater.shot_skill = 10
	skater.stamina = 0x1000
	skater.energy = 0x1000

	# Verify shot_power_effective (used by do_shot) is independent of pass_speed
	MatchSettings.pass_speed = 0
	var orig_eff := MatchSettings.shot_power_effective(skater.shot_skill)
	MatchSettings.pass_speed = 1
	var fast_eff := MatchSettings.shot_power_effective(skater.shot_skill)
	MatchSettings.pass_speed = 0

	if orig_eff != fast_eff:
		fail("pass speed: shot_power_effective changed with pass_speed %d vs %d" % [orig_eff, fast_eff])
		return
	print("pass speed: shot power unaffected by pass speed setting")

## Pass Speed and Speed are independent: four combinations all valid.
func _pass_speed_independent_of_speed() -> void:
	MatchSettings.speed = 0
	MatchSettings.pass_speed = 0
	if MatchSettings.pass_speed_multiplier_num() != 10:
		fail("pass speed Original when speed Original")
		MatchSettings.speed = 0
		MatchSettings.pass_speed = 0
		return
	MatchSettings.pass_speed = 1
	if MatchSettings.pass_speed_multiplier_num() != 13:
		fail("pass speed 1.3x when speed Original")
		MatchSettings.speed = 0
		MatchSettings.pass_speed = 0
		return
	MatchSettings.speed = 2
	MatchSettings.pass_speed = 0
	if MatchSettings.pass_speed_multiplier_num() != 10:
		fail("pass speed Original when speed Faster")
		MatchSettings.speed = 0
		MatchSettings.pass_speed = 0
		return
	MatchSettings.pass_speed = 1
	if MatchSettings.pass_speed_multiplier_num() != 13:
		fail("pass speed 1.3x when speed Faster")
		MatchSettings.speed = 0
		MatchSettings.pass_speed = 0
		return

	MatchSettings.speed = 0
	MatchSettings.pass_speed = 0
	print("pass speed: independent of speed setting")
	_shot_glass_height()
	_shot_glass_distances()
	_shot_glass_pass_unaffected()
	_shot_glass_both_settings()
	_shot_glass_original()

## Direct shots must stay below the glass behind the goal (zi > 0x12 at corner
## boards = out of play). The vz cap in do_shot() limits peak height so the
## puck cannot exceed ~16 zi, safely under the zi > 18 glass threshold, for
## both Original and Harder shot power, both rink directions. Passes and
## rebounds are unaffected.
func _shot_glass_height() -> void:
	var sim := Sim.new()
	run_until_play(sim, 1200)
	MatchSettings.over_glass_shots = 1

	var shooter: Entity = null
	for i in 6:
		if sim.entities[i].line_slot > 0:
			shooter = sim.entities[i]
			break
	if shooter == null:
		fail("shot glass height: no home skater")
		return

	shooter.shot_skill = 15
	shooter.pass_skill = 15
	shooter.stamina = 0x1000
	shooter.energy = 0x1000
	shooter.flags |= Entity.F_USER

	sim.puck_carrier = shooter.slot

	# Close shot, attacking +y net (goal at y = +232)
	shooter.xi = 0
	shooter.yi = 100
	shooter.facing = 0
	sim.pending_dir = 0
	sim.puck.set_pos(0, 100)
	sim.puck.z = 0

	MatchSettings.shot_power = 0  # Original
	sim.puck_carrier = shooter.slot
	sim.shot_power = 0xf
	PuckLogic.do_shot(sim, shooter)
	if not sim.shot_in_flight:
		fail("shot glass height: Original did not launch")
		MatchSettings.shot_power = 0
		sim.shot_in_flight = false
		return
	var peak_orig := PuckLogic._peak_shot_z(sim.puck.vz, sim.puck.z)
	sim.shot_in_flight = false

	# Close shot, attacking -y net (goal at y = -232)
	shooter.yi = -100
	shooter.facing = 4
	sim.pending_dir = 4
	sim.puck.set_pos(0, -100)
	sim.puck.z = 0

	MatchSettings.shot_power = 2  # Harder
	sim.puck_carrier = shooter.slot
	sim.shot_power = 0xf
	PuckLogic.do_shot(sim, shooter)
	if not sim.shot_in_flight:
		fail("shot glass height: Harder did not launch")
		MatchSettings.shot_power = 0
		sim.shot_in_flight = false
		return
	var peak_harder := PuckLogic._peak_shot_z(sim.puck.vz, sim.puck.z)
	sim.shot_in_flight = false

	MatchSettings.shot_power = 0
	MatchSettings.over_glass_shots = 0

	# Both directions must keep peak zi at or below 16 (target * 65536)
	var target_z := 16 << 16
	if peak_orig > target_z or peak_harder > target_z:
		fail("shot glass height: Original peak_z=%d, Harder peak_z=%d, both must be <= %d" % [peak_orig, peak_harder, target_z])
		return

	print("shot glass height: Original peak_z=%d, Harder peak_z=%d, both <= %d (16 zi)" % [peak_orig, peak_harder, target_z])

## Direct shot from various distances stays below glass height.
## The peak-height cap applies uniformly regardless of distance.
func _shot_glass_distances() -> void:
	var sim := Sim.new()
	run_until_play(sim, 1200)
	MatchSettings.over_glass_shots = 1

	var shooter: Entity = null
	for i in 6:
		if sim.entities[i].line_slot > 0:
			shooter = sim.entities[i]
			break
	if shooter == null:
		fail("shot glass distances: no home skater")
		return

	shooter.shot_skill = 15
	shooter.pass_skill = 15
	shooter.stamina = 0x1000
	shooter.energy = 0x1000
	shooter.flags |= Entity.F_USER
	sim.puck_carrier = shooter.slot

	# Test various distances: 50, 150, 250, 350
	var distances := [50, 150, 250, 350]
	var target_z := 16 << 16
	for d in distances:
		shooter.xi = 0
		shooter.yi = d
		shooter.facing = 0
		sim.pending_dir = 0
		sim.puck.set_pos(0, d)
		sim.puck.z = 0

		MatchSettings.shot_power = 0
		sim.puck_carrier = shooter.slot
		sim.shot_power = 0xf
		PuckLogic.do_shot(sim, shooter)
		if not sim.shot_in_flight:
			fail("shot glass distances: did not launch at dist %d" % d)
			MatchSettings.shot_power = 0
			sim.shot_in_flight = false
			return
		var peak_z := PuckLogic._peak_shot_z(sim.puck.vz, sim.puck.z)
		sim.shot_in_flight = false

		if peak_z > target_z:
			fail("shot glass distances: dist %d peak_z=%d > target %d" % [d, peak_z, target_z])
			MatchSettings.shot_power = 0
			return

	MatchSettings.shot_power = 0
	MatchSettings.over_glass_shots = 0
	print("shot glass distances: all distances keep peak_z <= %d (16 zi)" % target_z)

## Passes are unaffected by the shot height cap.
func _shot_glass_pass_unaffected() -> void:
	var sim := Sim.new()
	run_until_play(sim, 1200)
	MatchSettings.over_glass_shots = 1

	var shooter: Entity = null
	for i in 6:
		if sim.entities[i].line_slot > 0:
			shooter = sim.entities[i]
			break
	if shooter == null:
		fail("shot glass pass: no home skater")
		return

	shooter.pass_skill = 15
	shooter.stamina = 0x1000
	shooter.energy = 0x1000
	sim.puck_carrier = shooter.slot
	sim.puck.set_pos(shooter.xi, shooter.yi)

	# Fire a blind pass (no receiver)
	sim.pending_dir = 2
	PuckLogic.do_pass(sim, shooter)

	# Pass vz should be random(0x1000), not shot-capped
	var vz := sim.puck.vz
	MatchSettings.over_glass_shots = 0
	if vz < 0 or vz > 0xfff:
		fail("shot glass pass: vz %d out of pass range" % vz)
		return

	print("shot glass pass: vz %d unaffected by shot cap" % vz)

## Shot Power Original and Harder both respect the glass restriction.
func _shot_glass_both_settings() -> void:
	var sim := Sim.new()
	run_until_play(sim, 1200)
	MatchSettings.over_glass_shots = 1

	var shooter: Entity = null
	for i in 6:
		if sim.entities[i].line_slot > 0:
			shooter = sim.entities[i]
			break
	if shooter == null:
		fail("shot glass both: no home skater")
		return

	shooter.shot_skill = 15
	shooter.pass_skill = 15
	shooter.stamina = 0x1000
	shooter.energy = 0x1000
	shooter.flags |= Entity.F_USER
	sim.puck_carrier = shooter.slot

	shooter.xi = 0
	shooter.yi = 200
	shooter.facing = 0
	sim.pending_dir = 0
	sim.puck.set_pos(0, 200)
	sim.puck.z = 0

	# Original
	MatchSettings.shot_power = 0
	sim.puck_carrier = shooter.slot
	sim.shot_power = 0xf
	PuckLogic.do_shot(sim, shooter)
	if not sim.shot_in_flight:
		fail("shot glass both: Original did not launch")
		MatchSettings.shot_power = 0
		sim.shot_in_flight = false
		return
	var peak_orig := PuckLogic._peak_shot_z(sim.puck.vz, sim.puck.z)
	sim.shot_in_flight = false

	# Hard
	MatchSettings.shot_power = 1
	sim.puck_carrier = shooter.slot
	sim.shot_power = 0xf
	PuckLogic.do_shot(sim, shooter)
	if not sim.shot_in_flight:
		fail("shot glass both: Hard did not launch")
		MatchSettings.shot_power = 0
		sim.shot_in_flight = false
		return
	var peak_hard := PuckLogic._peak_shot_z(sim.puck.vz, sim.puck.z)
	sim.shot_in_flight = false

	# Harder
	MatchSettings.shot_power = 2
	sim.puck_carrier = shooter.slot
	sim.shot_power = 0xf
	PuckLogic.do_shot(sim, shooter)
	if not sim.shot_in_flight:
		fail("shot glass both: Harder did not launch")
		MatchSettings.shot_power = 0
		sim.shot_in_flight = false
		return
	var peak_harder := PuckLogic._peak_shot_z(sim.puck.vz, sim.puck.z)
	sim.shot_in_flight = false

	MatchSettings.shot_power = 0
	MatchSettings.over_glass_shots = 0

	var target_z := 16 << 16
	# All three should keep peak zi at or below 16
	if peak_orig > target_z or peak_hard > target_z or peak_harder > target_z:
		fail("shot glass both: Original %d / Hard %d / Harder %d > target %d" % [peak_orig, peak_hard, peak_harder, target_z])
		return

	# Monotonic: Original <= Hard <= Harder
	if peak_hard < peak_orig or peak_harder < peak_hard:
		fail("shot glass both: not monotonic: Original=%d Hard=%d Harder=%d" % [peak_orig, peak_hard, peak_harder])
		return

	print("shot glass both: Original=%d Hard=%d Harder=%d, all <= %d (16 zi)" % [peak_orig, peak_hard, peak_harder, target_z])

## Original lets direct shots rise past the glass; Off is the only mode that
## applies the peak-height cap, and the switch takes effect at the next shot.
func _shot_glass_original() -> void:
	var sim := Sim.new()
	run_until_play(sim, 1200)
	var shooter: Entity = null
	for i in 6:
		if sim.entities[i].line_slot > 0:
			shooter = sim.entities[i]
			break
	if shooter == null:
		fail("shot glass original: no home skater")
		return
	shooter.shot_skill = 15
	shooter.stamina = 0x1000
	shooter.energy = 0x1000
	shooter.flags |= Entity.F_USER
	sim.puck_carrier = shooter.slot
	shooter.xi = 0
	shooter.yi = 200
	shooter.facing = 0
	sim.pending_dir = 0
	sim.puck.set_pos(0, 200)
	sim.puck.z = 0
	MatchSettings.over_glass_shots = 0
	MatchSettings.shot_power = 2
	sim.puck_carrier = shooter.slot
	sim.shot_power = 0xf
	PuckLogic.do_shot(sim, shooter)
	if not sim.shot_in_flight:
		fail("shot glass original: did not launch")
		MatchSettings.over_glass_shots = 0
		MatchSettings.shot_power = 0
		return
	var peak := PuckLogic._peak_shot_z(sim.puck.vz, sim.puck.z)
	sim.shot_in_flight = false
	MatchSettings.shot_power = 0
	if peak <= (16 << 16):
		fail("shot glass original: peak_z=%d was capped" % peak)
		MatchSettings.over_glass_shots = 0
		return
	MatchSettings.over_glass_shots = 1
	sim.puck_carrier = shooter.slot
	sim.shot_power = 0xf
	PuckLogic.do_shot(sim, shooter)
	if not sim.shot_in_flight:
		fail("shot glass original: Off did not launch")
		MatchSettings.over_glass_shots = 0
		return
	var capped := PuckLogic._peak_shot_z(sim.puck.vz, sim.puck.z)
	sim.shot_in_flight = false
	MatchSettings.over_glass_shots = 0
	if capped > (16 << 16):
		fail("shot glass original: Off peak_z=%d > 16 zi" % capped)
		return
	print("shot glass original: peak_z=%d, Off peak_z=%d" % [peak, capped])
