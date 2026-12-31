extends "res://tests/TestSuite.gd"
## InjuryTests: split out of the former single-file tests/run_tests.gd.
## The runner (tests/run_tests.gd) calls the entry points in the original order.

## Phase 1: a qualifying knock-down injures a skater whether or not he had the
## puck, and the injury is deferred until the fall/slide ends. The event roll is
## forced with the isolated debug hook (never on in normal play), duplicate
## impacts do not re-roll, and the resolution runs the established record path.
## The 0xa0b injury sequence's first three frames are the knock-down transition
## (272..274 north, 288..290 south); the south bank begins upright. Entry must
## start at the grounded 632/638 movement cycle instead.
func injury_animation_entry_tests() -> void:
	var e := Entity.new()
	for dir in 8:
		e.anim = 0
		e.heading = dir << 16
		e.flags4 = 0
		Anim.set_injury_animation(e)
		var entry := Anim.frame_at(e, e.anim_pos)
		if e.anim != 0xa0b or e.anim_pos < 0 or entry not in [632, 638]:
			fail("injury entry dir %d pos %d frame %d" % [dir, e.anim_pos, entry])
			return
		var seen := {}
		for i in 60:
			Anim.advance(e)
			seen[e.frame] = true
			if e.frame in [272, 273, 274, 288, 289, 290, 336, 338, 342]:
				fail("injury entry dir %d displayed transition frame %d" % [dir, e.frame])
				return
		if seen.size() < 3:
			fail("injury grounded animation is static (dir %d, %d frames)" % [dir, seen.size()])
			return
	print("injury animation: grounded entry 632/638, movement and no transition frames ok")

## Injury feedback stays a consequence of the actual severity flag. A low-speed
## event is period-only by the shipped last_impact gate; the explicit debug hook
## forces the existing game-ending path for observability, not a new probability.
func injury_feedback_tests() -> void:
	var sim := Sim.new()
	sim.last_impact = 5
	sim.no_stats = false
	var e: Entity = sim.entities[2]
	e.roster_idx = 2
	sim.teams[0].index = 0
	PuckLogic.injure_player(sim, e)
	if bool(sim.injury_report[2]):
		fail("low-speed injury became game-ending")
		return
	if int(sim.event_rec[3]) != 0xff or str(sim.panel_text[2]) != "gone for 1 period":
		fail("period injury announcement mismatch: %s / %s" % [str(sim.event_rec[3]), str(sim.panel_text[2])])
		return
	var sim2 := Sim.new()
	sim2.last_impact = 5
	sim2.no_stats = false
	sim2.debug_force_game_injury = true
	var e2: Entity = sim2.entities[2]
	e2.roster_idx = 2
	sim2.teams[0].index = 0
	PuckLogic.injure_player(sim2, e2)
	if not bool(sim2.injury_report[2]):
		fail("debug game-ending injury was not reported")
		return
	if int(sim2.event_rec[3]) != 1 or str(sim2.panel_text[2]) != "gone for the game":
		fail("game injury announcement mismatch: %s / %s" % [str(sim2.event_rec[3]), str(sim2.panel_text[2])])
		return
	# the conditional assessment tables are distinct: a roll that is scoreless
	# for a period injury is still a valid 4-8 game injury
	if Injury.duration_for_roll(false, 600, 0) != 0 or Injury.duration_for_roll(true, 600, 0) <= 0:
		fail("period/game assessment tables are not conditional")
		return
	# the announcement reader uses the signed severity byte, not the raw 0xff
	sim2.event_rec = PackedByteArray([3, 0, 2, 0xff, 1, 0, 0, 0, 0])
	InfoPanel.show_penalty(sim2)
	if str(sim2.panel_text[2]) != "gone for 1 period":
		fail("signed period announcement byte was misread")
		return
	print("injury feedback: severity, announcement and assessment mapping ok")

func injury_event_path_tests() -> void:
	var sim := _dump_sim(false)
	sim.debug_force_injury = true
	sim.injury_proneness = 5
	sim.debug_injury_timing = 0
	sim.play_stopped = false
	sim.penalty_shot_slot = -1
	sim.puck_carrier = -1
	var hitter: Entity = sim.entities[8]
	var victim: Entity = sim.entities[2]
	hitter.set_pos(30, 0)
	victim.set_pos(0, 0)
	hitter.facing = 6
	victim.facing = 2
	victim.speed = 24
	victim.goalie_skill = 0
	victim.flags2 &= ~Entity.F2_PENALIZED
	sim.last_impact = 0x30
	PuckLogic.knock_down(sim, hitter, victim)
	var fall := victim.anim
	if not victim.pending_injury or fall == 0xa0b \
			or not (fall == 0x6d9 or fall == 0x681 or fall == 0x993 \
				or (fall >= 0xf0f and fall <= 0x1055)):
		fail("non-carrier knockdown did not defer an injury (anim %d pending %s)"
			% [fall, str(victim.pending_injury)])
		return
	# the same impact cannot roll again while the fall is playing
	PuckLogic.knock_down(sim, hitter, victim)
	if not victim.pending_injury or victim.anim != fall:
		fail("duplicate knock-down re-entered the injury path")
		return
	# play the fall out; the deferred transition replaces the get-up
	for i in 1200:
		Anim.advance(victim, sim)
		if victim.anim != fall:
			break
	if victim.anim == fall:
		fail("fall animation never ended (anim %d)" % fall)
		return
	PuckLogic.resolve_pending_injury(sim, victim)
	if victim.anim != 0xa0b or victim.pending_injury \
			or (victim.flags2 & Entity.F2_UNSELECTABLE) == 0 \
			or (victim.flags & Entity.F_BUSY) == 0 \
			or sim.injury_report.size() < 2 or int(sim.injury_report[1]) != victim.roster_idx:
		fail("deferred injury did not resolve (anim %d report %s)"
			% [victim.anim, str(sim.injury_report)])
		return
	print("injury paths: non-carrier fall deferred and resolved ok")

	# the automatic per-step resolver handles a fall that a stoppage cut short
	sim = _dump_sim(false)
	sim.debug_force_injury = true
	sim.injury_proneness = 5
	sim.debug_injury_timing = 0
	sim.play_stopped = false
	sim.penalty_shot_slot = -1
	sim.puck_carrier = -1
	hitter = sim.entities[8]
	victim = sim.entities[2]
	hitter.set_pos(30, 0)
	victim.set_pos(0, 0)
	victim.facing = 2
	victim.goalie_skill = 0
	victim.speed = 24
	victim.flags2 &= ~Entity.F2_PENALIZED
	sim.last_impact = 0x30
	PuckLogic.knock_down(sim, hitter, victim)
	if not victim.pending_injury:
		fail("stoppage-cut injury did not arm")
		return
	victim.anim = 0   # the faceoff/reset ended the fall before the next step
	sim.sim_update_players(8, 8)
	if victim.anim != 0xa0b or victim.pending_injury:
		fail("step resolver missed the cut-short fall (anim %d)" % victim.anim)
		return
	print("injury paths: step resolver handles a cut-short fall ok")

	# the 10% branch lets the get-up animation start before the injury pose and
	# resolves exactly once, with no second report or severity roll
	sim = _dump_sim(false)
	sim.debug_force_injury = true
	sim.injury_proneness = 5
	sim.debug_injury_timing = 1
	sim.play_stopped = false
	sim.penalty_shot_slot = -1
	sim.puck_carrier = -1
	hitter = sim.entities[8]
	victim = sim.entities[2]
	hitter.set_pos(30, 0)
	victim.set_pos(0, 0)
	victim.facing = 2
	victim.goalie_skill = 0
	victim.speed = 24
	victim.flags2 &= ~Entity.F2_PENALIZED
	sim.last_impact = 0x30
	PuckLogic.knock_down(sim, hitter, victim)
	if not victim.pending_injury or not victim.pending_injury_late:
		fail("late timing branch did not arm")
		return
	var late_fall := victim.anim
	var late_last := Anim.final_frame_pos(victim)
	var late_frame := Anim.frame_at(victim, late_last - 2)
	var late_final := Anim.frame_at(victim, late_last)
	var saw_get_up := false
	var saw_final := false
	var saw_standing := false
	var late_report := sim.injury_report.size()
	var late_resolved := false
	for i in 600:
		var before := victim.anim
		sim.sim_update_players(8, 8)
		if victim.anim == late_fall and victim.frame == late_frame:
			saw_get_up = true
		if victim.anim == late_fall and victim.frame == late_final:
			saw_final = true
		if victim.anim == 0xa0b:
			late_resolved = true
			break
		if victim.anim == 0 and victim.pending_injury:
			saw_standing = true
			break
		if before == late_fall and victim.anim == late_fall and not victim.pending_injury:
			break
	if not late_resolved or not saw_get_up:
		fail("late branch did not show the partial get-up then resolve (resolved %s getup %s anim %d)" % [str(late_resolved), str(saw_get_up), victim.anim])
		return
	if saw_final:
		fail("late branch reached the final standing get-up frame")
		return
	if saw_standing:
		fail("late branch returned to standing before resolving")
		return
	if sim.injury_report.size() <= late_report:
		fail("late branch wrote no injury report")
		return
	var resolved_report := sim.injury_report.size()
	sim.sim_update_players(8, 8)
	if sim.injury_report.size() != resolved_report:
		fail("late branch re-rolled after resolving")
		return
	print("injury paths: late 10% branch shows a partial get-up then resolves once ok")

	# the early 90% branch resolves at the last lying frame: the final get-up
	# frame is never rendered, and the fall is not cut short before it
	sim = _dump_sim(false)
	sim.debug_force_injury = true
	sim.injury_proneness = 5
	sim.debug_injury_timing = 0
	sim.play_stopped = false
	sim.penalty_shot_slot = -1
	sim.puck_carrier = -1
	hitter = sim.entities[8]
	victim = sim.entities[2]
	hitter.set_pos(30, 0)
	victim.set_pos(0, 0)
	victim.facing = 2
	victim.goalie_skill = 0
	victim.speed = 24
	victim.flags2 &= ~Entity.F2_PENALIZED
	sim.last_impact = 0x30
	PuckLogic.knock_down(sim, hitter, victim)
	if not victim.pending_injury or victim.pending_injury_late:
		fail("early timing branch did not arm")
		return
	var last_pos := Anim.final_frame_pos(victim)
	var last_frame := Anim.frame_at(victim, last_pos)
	var penult_frame := Anim.frame_at(victim, last_pos - 2)
	if last_pos < 0 or last_frame < 0:
		fail("fall animation has no final frame")
		return
	var resolved := false
	for i in 600:
		sim.sim_update_players(8, 8)
		if victim.anim == 0xa0b:
			resolved = true
			break
		if victim.frame == last_frame or victim.frame == penult_frame:
			fail("early branch displayed a get-up frame %x/%x" % [penult_frame, last_frame])
			return
	if not resolved:
		fail("early branch never resolved")
		return
	if victim.pending_injury:
		fail("early branch left the pending injury armed")
		return
	print("injury paths: early branch replaces the get-up frame ok")

## The varied modes' event probability boundaries, Off, and the soft/strong
## strength scaling, with the isolated deterministic roll hook.
func injury_mode_event_tests() -> void:
	var one := func(mode: int, strength: int, roll: int) -> bool:
		var sim := _dump_sim(false)
		sim.injury_mode = mode
		sim.injury_proneness = LeagueSetup.injury_prone_level(mode)
		sim.opt_injuries = mode != 0
		sim.debug_injury_timing = 0
		sim.debug_injury_roll = roll
		sim.debug_force_injury = false
		sim.play_stopped = false
		sim.penalty_shot_slot = -1
		sim.puck_carrier = -1
		var hitter: Entity = sim.entities[8]
		var victim: Entity = sim.entities[2]
		hitter.set_pos(30, 0)
		victim.set_pos(0, 0)
		hitter.facing = 6
		victim.facing = 2
		victim.speed = strength
		victim.goalie_skill = 0
		victim.flags2 &= ~Entity.F2_PENALIZED
		sim.last_impact = 0
		PuckLogic.knock_down(sim, hitter, victim)
		return victim.pending_injury
	# strong hits use the base percentage: roll == base is already a miss
	for c in [[3, 5], [4, 10], [5, 20]]:
		var mode := int(c[0])
		var base := int(c[1])
		if not one.call(mode, 0x30, base - 1) or one.call(mode, 0x30, base):
			fail("varied strong boundary mode %d" % mode)
			return
		# soft: about half, still eligible and still a lower chance
		var soft := maxi(1, base / 2)
		if not one.call(mode, 0x10, soft - 1) or one.call(mode, 0x10, soft):
			fail("varied soft boundary mode %d" % mode)
			return
		if not one.call(mode, 0x30, 0) or not one.call(mode, 0x10, 0):
			fail("varied zero roll did not injure mode %d" % mode)
			return
	for strength in [0, 0x10, 0x18, 0x24, 0x30, 0x40]:
		var low := Injury.varied_percent(LeagueSetup.INJURY_VARIED_LOW, strength)
		if LeagueSetup.injury_very_low_per_mille(strength) != low:
			fail("Varied Very Low is not 10%% of Varied Low at strength %d" % strength)
			return
		if not one.call(LeagueSetup.INJURY_VARIED_VERY_LOW, strength, low - 1) \
				or one.call(LeagueSetup.INJURY_VARIED_VERY_LOW, strength, low):
			fail("Varied Very Low boundary strength %d" % strength)
			return
	# Off prevents the event even with a zero roll
	if one.call(0, 0x30, 0):
		fail("Off generated an injury event")
		return
	# Original/Very Low never use the varied hook (their faithful threshold is
	# tested purely in _nl_injury_proneness); a high roll cannot force one
	if one.call(2, 0x30, 0):
		fail("faithful Original used the varied roll path")
		return
	print("injury modes: varied probabilities, soft/strong and Off ok")

# ---------------------------------------------------------------------------------------------
# persistent league injuries, the Injury Proneness setting, point streaks and
# the Next Match Preview (sim/Injury.gd, sim/League.gd, LeagueScreens)
# ---------------------------------------------------------------------------------------------

## the eight-level Injury Proneness setting: options, legacy decoding, level
## round-trip, unrelated bits and the monotone probability scale
func _nl_injury_proneness() -> void:
	var inj := {}
	for d in LeagueSetup.setting_defs():
		if str((d as Dictionary)["key"]) == "inj":
			inj = d
	if str(inj.get("label", "")) != "Injuries" \
			or (inj.get("options") as Array) != Array(LeagueSetup.INJURY_OPTIONS):
		fail("injury proneness options %s" % str(inj))
		return
	# legacy blocks: the enable bit alone (0x7bff) reads as Original; clear is Off
	if LeagueSetup.injury_mode(0x7bff) != LeagueSetup.INJURY_ORIGINAL \
			or LeagueSetup.injury_mode(0x7bef) != 0:
		fail("legacy injury mode decode %d/%d" % [LeagueSetup.injury_mode(0x7bff),
			LeagueSetup.injury_mode(0x7bef)])
		return
	# the old level bits still decode when the new mode bits are clear:
	# 1/2 -> Very Low, 4 -> Varied Normal, 5 -> Varied High, 0/3 -> Original
	var cases := [[1, 1], [2, 1], [3, 2], [4, 4], [5, 5]]
	for c in cases:
		var fl := 0x7bff | (int(c[0]) << LeagueSetup.INJURY_LEVEL_SHIFT)
		if LeagueSetup.injury_mode(fl) != int(c[1]):
			fail("legacy level %d -> mode %d" % [int(c[0]), LeagueSetup.injury_mode(fl)])
			return
	# every new mode round-trips; Original stays the legacy code 0 (the default
	# flags are byte-identical); Off clears the enable bit
	for mode in 8:
		var st := LeagueSetup.default_state(0x7bff, false, MatchSettings.CAM_CLOSE)
		st["inj"] = mode
		var fl := LeagueSetup.flags_for(st)
		if LeagueSetup.injury_mode(fl) != mode \
				or int(LeagueSetup.default_state(fl, false, MatchSettings.CAM_CLOSE)["inj"]) != mode:
			fail("injury mode round-trip %d -> %x -> %d" % [mode, fl, LeagueSetup.injury_mode(fl)])
			return
		if mode == 0 and (fl & LeagueSetup.INJURY_BIT) != 0:
			fail("injury Off kept the enable bit")
			return
		if mode != 0 and (fl & LeagueSetup.INJURY_BIT) == 0:
			fail("injury mode %d dropped the enable bit" % mode)
			return
		if mode == LeagueSetup.INJURY_ORIGINAL \
				and ((fl >> LeagueSetup.INJURY_MODE_SHIFT) & LeagueSetup.INJURY_MODE_MASK) != 0:
			fail("Original no longer uses the legacy code 0")
			return
	if LeagueSetup.flags_for(LeagueSetup.default_state(0x7bff, false, MatchSettings.CAM_CLOSE)) != 0x79df:
		fail("normal flags changed %x" % LeagueSetup.flags_for(LeagueSetup.default_state(0x7bff, false, MatchSettings.CAM_CLOSE)))
		return
	# the faithful roll level: Off 0, Very Low exactly half of Original
	if LeagueSetup.injury_prone_level(0) != 0 or LeagueSetup.injury_prone_level(1) != 2 \
			or LeagueSetup.injury_prone_level(2) != 3 or LeagueSetup.injury_prone_level(3) != 3 \
			or LeagueSetup.injury_prone_level(4) != 3 or LeagueSetup.injury_prone_level(5) != 3 \
			or LeagueSetup.injury_prone_level(6) != 3 or LeagueSetup.injury_prone_level(7) != 3:
		fail("faithful prone levels")
		return
	var n := 160
	var orig := Injury.proneness_threshold(LeagueSetup.injury_prone_level(2), 10, n)
	var half := Injury.proneness_threshold(LeagueSetup.injury_prone_level(1), 10, n)
	if orig != 10 or half != 5 or half * 2 != orig:
		fail("Very Low is not half of Original (%d/%d)" % [half, orig])
		return
	# the varied base percentages and the soft/strong strength scaling
	if LeagueSetup.injury_base_percent(3) != 5 or LeagueSetup.injury_base_percent(4) != 10 \
			or LeagueSetup.injury_base_percent(5) != 20 or LeagueSetup.injury_base_percent(6) != 75 \
			or LeagueSetup.injury_base_percent(2) != 0:
		fail("varied base percentages")
		return
	for mode in [3, 4, 5, 6]:
		var base := LeagueSetup.injury_base_percent(mode)
		if Injury.varied_percent(mode, 0x10) != maxi(1, base / 2) \
				or Injury.varied_percent(mode, 0x30) != base \
				or Injury.varied_percent(mode, 0x40) != base \
				or Injury.varied_percent(mode, 0) != maxi(1, base / 2):
			fail("varied percent mode %d (%d/%d/%d)" % [mode,
				Injury.varied_percent(mode, 0), Injury.varied_percent(mode, 0x18),
				Injury.varied_percent(mode, 0x30)])
			return
		var soft := Injury.varied_percent(mode, 0x10)
		var mid := Injury.varied_percent(mode, 0x24)
		var hard := Injury.varied_percent(mode, 0x30)
		if not (soft <= mid and mid <= hard and soft >= 1 and hard <= 100):
			fail("varied percent not bounded/monotone mode %d" % mode)
			return
	if Injury.varied_percent(2, 0x40) != 0 or Injury.varied_percent(0, 0x40) != 0:
		fail("faithful mode grew a varied probability")
		return
	# the seventh mode is the reproducible-testing 75% base (37 at soft strength,
	# 55 halfway between soft and strong)
	if Injury.varied_percent(6, 0x10) != 37 or Injury.varied_percent(6, 0x18) != 37 \
			or Injury.varied_percent(6, 0x24) != 55 or Injury.varied_percent(6, 0x30) != 75 \
			or Injury.varied_percent(6, 0x40) != 75:
		fail("Varied Extreme scaling %d/%d/%d" % [Injury.varied_percent(6, 0x18),
			Injury.varied_percent(6, 0x24), Injury.varied_percent(6, 0x30)])
		return
	for strength in [0, 0x10, 0x18, 0x24, 0x30, 0x40]:
		var low := Injury.varied_percent(LeagueSetup.INJURY_VARIED_LOW, strength)
		if LeagueSetup.injury_very_low_per_mille(strength) != low:
			fail("Varied Very Low ratio at strength %d (%d vs %d)" % [strength,
				LeagueSetup.injury_very_low_per_mille(strength), low])
			return
	if LeagueSetup.injury_very_low_per_mille(0x30) != 5 \
			or LeagueSetup.injury_very_low_per_mille(0x10) != 2:
		fail("Varied Very Low base scaling")
		return
	# the eighth option cycles both ways and wraps through Off
	var very_low := LeagueSetup.set_injury_mode(0x7bff, 5)
	very_low = FrontMenu.toggled_flags(very_low, 5, true)
	if LeagueSetup.injury_mode(very_low) != LeagueSetup.INJURY_VARIED_EXTREME:
		fail("Injuries did not cycle to Varied Extreme")
		return
	very_low = FrontMenu.toggled_flags(very_low, 5, true)
	if LeagueSetup.injury_mode(very_low) != LeagueSetup.INJURY_VARIED_VERY_LOW:
		fail("Injuries did not cycle to Varied Very Low")
		return
	very_low = FrontMenu.toggled_flags(very_low, 5, true)
	if LeagueSetup.injury_mode(very_low) != 0:
		fail("Varied Very Low did not wrap to Off")
		return
	if LeagueSetup.injury_mode(FrontMenu.toggled_flags(very_low, 5, false)) != LeagueSetup.INJURY_VARIED_VERY_LOW:
		fail("Off did not wrap back to Varied Very Low")
		return
	# the deferred timing split is 10% late / 90% early and never out of range
	for roll in 100:
		if Injury.injury_timing_late(roll) != (roll < 10):
			fail("injury timing boundary %d" % roll)
			return
	if Injury.injury_timing_late(-1) or not Injury.injury_timing_late(0) \
			or not Injury.injury_timing_late(9) or Injury.injury_timing_late(10):
		fail("injury timing edges")
		return
	# the eighth mode survives the shared Session flags used at match start
	var keep_flags := Session.option_flags
	Session.option_flags = LeagueSetup.set_injury_mode(Session.option_flags, LeagueSetup.INJURY_VARIED_VERY_LOW)
	if Session.injury_mode() != LeagueSetup.INJURY_VARIED_VERY_LOW:
		fail("Varied Very Low did not survive Session flags")
		Session.option_flags = keep_flags
		return
	Session.option_flags = keep_flags
	print("new league: injury proneness setting ok")

## the injury duration/recovery distribution helpers: bounds, skew, the
## recovery distribution and the reasons' variety
func _injury_distribution() -> void:
	# exact probability boundaries and uniform ranges for both announcement
	# severities: out for the period (90% none / 9% 1-3 / 1% 4-8) and out for
	# the game (30/30/30/5/4/1)
	var cases := [
		[false, 0, 0, 0], [false, 899, 99, 0], [false, 900, 0, 1],
		[false, 989, 2, 3], [false, 990, 0, 4], [false, 999, 4, 8],
		[true, 0, 0, 0], [true, 299, 99, 0], [true, 300, 0, 1],
		[true, 599, 2, 3], [true, 600, 0, 4], [true, 899, 4, 8],
		[true, 900, 0, 9], [true, 949, 6, 15], [true, 950, 0, 16],
		[true, 989, 14, 30], [true, 990, 0, 31], [true, 999, 69, 100],
	]
	for c in cases:
		var d := Injury.duration_for_roll(bool(c[0]), int(c[1]), int(c[2]))
		if d != int(c[3]):
			fail("assessment roll %s -> %d, want %d" % [str(c), d, int(c[3])])
			return
	for i in 3:
		if Injury.duration_for_roll(true, 300, i) != i + 1:
			fail("short bucket not uniform at %d" % i)
			return
	for i in 5:
		if Injury.duration_for_roll(true, 600, i) != i + 4:
			fail("moderate bucket not uniform at %d" % i)
			return
	# the displayed estimate uses the INITIAL classification, not the counter
	var want := {0: [1, 3], 1: [1, 3], 2: [1, 4], 3: [1, 5], 4: [4, 8],
		5: [4, 8], 8: [4, 8], 9: [9, 15], 15: [9, 15], 16: [16, 30],
		30: [16, 30], 31: [31, 100], 100: [31, 100]}
	for n: int in want:
		if Injury.display_range(n) != want[n]:
			fail("display range %d -> %s" % [n, str(Injury.display_range(n))])
			return
	# a seeded sample confirms the conditional rates with a broad tolerance
	var rng := RandomNumberGenerator.new()
	rng.seed = 20240607
	var samples := 20000
	var pzero := 0
	var gzero := 0
	var gshort := 0
	var gsevere := 0
	for i in samples:
		if Injury.assess(false, rng) == 0:
			pzero += 1
		var gd := Injury.assess(true, rng)
		if gd == 0:
			gzero += 1
		elif gd <= 3:
			gshort += 1
		if gd >= 31:
			gsevere += 1
	if absi(pzero * 100 / samples - 90) > 3:
		fail("period no-injury rate %d%%" % (pzero * 100 / samples))
		return
	if absi(gzero * 100 / samples - 30) > 3:
		fail("game no-injury rate %d%%" % (gzero * 100 / samples))
		return
	if absi(gshort * 100 / samples - 30) > 3:
		fail("game short rate %d%%" % (gshort * 100 / samples))
		return
	if gsevere * 100 / samples > 3:
		fail("game severe rate too high %d%%" % (gsevere * 100 / samples))
		return
	if Injury.recovery_step(1) != 0 or Injury.recovery_step(0) != 0 or Injury.recovery_step(-4) != 0:
		fail("recovery resolution")
		return
	for start in [5, 7, 14, 40]:
		for i in 300:
			var r := Injury.recovery_step(start, rng)
			if r < start - 3 or r > start + 1:
				fail("recovery delta out of range %d -> %d" % [start, r])
				return
	if Injury.recovery_range(7) != [5, 9] or Injury.recovery_range(14) != [12, 16] \
			or Injury.recovery_range(1) != [1, 3]:
		fail("recovery range %s/%s/%s" % [str(Injury.recovery_range(7)),
			str(Injury.recovery_range(14)), str(Injury.recovery_range(1))])
		return
	var seen := {}
	for i in 300:
		seen[Injury.pick_reason(rng)] = true
	if seen.size() < 5:
		fail("injury reasons not varied (%d)" % seen.size())
		return
	print("new league: injury distribution ok")

## the persistent injury lifecycle: creation from a game-end event, no
## immediate tick on its own fixture, once-per-fixture recovery, idempotency,
## persistence and resolution. The assessment uses an injected seeded RNG so a
## game announcement always produces a record here (the probability buckets are
## covered exactly by _injury_distribution).
func _nl_injury_lifecycle() -> void:
	var src := LeagueScreens.sources(false)
	var flags := (0x7bff & ~0xc00 & ~MatchSettings.PERIOD_EXT) | MatchSettings.period_flags(0) | 0x200
	League.delete("NLINJX")
	var l := League.assemble_league("NLINJX", src, [2], true, Session.save_block(),
		flags, false, MatchSettings.CAM_CLOSE, true, [0, 1, 2, 3], League.pinfo_create([2]),
		{"conf": 1, "div": 1, "cgames": 2, "dgames": 2})
	l.save()
	var team := int(l.game(0)[2])
	var opp0 := int(l.game(0)[3])
	var roster := 2
	var key := l.key_of(team, roster)
	if key < 0:
		fail("injury fixture roster missing")
		League.delete("NLINJX")
		return
	# a game-end injury on fixture 0 becomes a persistent record, not ticked yet
	var seedv := -1
	for s0 in 600:
		var rr := RandomNumberGenerator.new()
		rr.seed = s0
		if Injury.assess(true, rr) > 0:
			seedv = s0
			break
	if seedv < 0:
		fail("no assessment seed creates an injury")
		League.delete("NLINJX")
		return
	var arng := RandomNumberGenerator.new()
	arng.seed = seedv
	l._finalize_fixture(0, [{"team": team, "roster": roster, "period": 2, "for_game": true}], {}, [team, opp0], arng)
	var rec := l.injury_of(key)
	if rec.is_empty():
		fail("injury not created")
		League.delete("NLINJX")
		return
	var initial := int(rec["initial"])
	if initial < 1 or initial > 100 or int(rec["remaining"]) != initial:
		fail("injury duration wrong %d/%d" % [initial, int(rec["remaining"])])
		League.delete("NLINJX")
		return
	if str(rec.get("reason", "")).is_empty() or int(rec["period"]) != 2 \
			or int(rec["fixture"]) != 0 or int(rec.get("game_no", 0)) < 1 \
			or int(rec.get("opponent", -1)) < 0 or int(rec.get("player", -1)) != key:
		fail("injury record fields %s" % str(rec))
		League.delete("NLINJX")
		return
	# a duplicate event for the same player keeps the one record (no history lost),
	# and a fresh injury is never ticked on the fixture that created it
	l._finalize_fixture(0, [{"team": team, "roster": roster, "period": 3, "for_game": true}], {}, [team, opp0])
	if l.active_injuries().size() != 1 or int(l.injury_of(key)["remaining"]) != initial:
		fail("duplicate injury created or new injury ticked")
		League.delete("NLINJX")
		return
	# persists across save/load
	l.save_league_state()
	var l2 := League.open("NLINJX")
	if l2 == null or l2.injury_of(l2.key_of(team, roster)).is_empty():
		fail("injury not persisted")
		League.delete("NLINJX")
		return
	# a fixture between two other teams never advances the estimate
	var others: Array = []
	for t in l2.custom_teams():
		if t != team:
			others.append(t)
	if others.size() >= 2:
		l2._finalize_fixture(1, [], {}, [others[0], others[1]])
		if int(l2.injury_of(key)["remaining"]) != initial:
			fail("unrelated fixture advanced recovery")
			League.delete("NLINJX")
			return
	# his team's fixture advances it once and never twice for the same fixture
	var before := int(l2.injury_of(key)["remaining"])
	l2._finalize_fixture(2, [], {}, [team, opp0])
	var after := int(l2.injury_of(key)["remaining"])
	l2._finalize_fixture(2, [], {}, [team, opp0])
	if int(l2.injury_of(key)["remaining"]) != after:
		fail("recovery not idempotent")
		League.delete("NLINJX")
		return
	if after < before - 3 or after > before + 1:
		fail("recovery out of range %d -> %d" % [before, after])
		League.delete("NLINJX")
		return
	# the injured player is excluded from the match roster and replaced on the ice
	var db := Database.open(l2.file("TEAMS"), l2.file("KEY"), l2.file("ATT"))
	var ti := db.load_team(team)
	ti.line_table[0] = roster
	var other := int(l2.game(0)[3]) if int(l2.game(0)[2]) == team else int(l2.game(0)[2])
	var sim := Sim.new()
	sim.set_teams(ti, db.load_team(other), {}, false, {0: [roster], 1: []})
	if sim.teams[0].roster_status[roster] != 1:
		fail("injured player not marked out")
		League.delete("NLINJX")
		return
	if Entity.to_s8(Lines.line_table(sim.teams[0])[0]) == roster:
		fail("injured player not replaced on the ice")
		League.delete("NLINJX")
		return
	# the hub's Edit Lines candidate path hides him
	var oog := {}
	for r in l2.injured_list(team):
		oog[r] = true
	if not bool(oog.get(roster, false)):
		fail("injured player not excluded from edit lines")
		League.delete("NLINJX")
		return
	# an injury at one remaining game resolves on his team's next fixture: it
	# leaves the active list (injury_of reads only active records) and its
	# stored remaining reaches zero
	l2.league_state()["injuries"][0]["remaining"] = 1
	l2._finalize_fixture(3, [], {}, [team, opp0])
	var stored_rem := -1
	for r2: Dictionary in l2.league_state()["injuries"]:
		if int(r2.get("player", -1)) == key:
			stored_rem = int(r2.get("remaining", -1))
	if not l2.injury_of(key).is_empty() or stored_rem != 0:
		fail("injury did not resolve at one game (%d)" % stored_rem)
		League.delete("NLINJX")
		return
	League.delete("NLINJX")
	print("new league: injury lifecycle ok")

## Part 2: the post-game assessment distinguishes the announced severity,
## handles no-long-injury outcomes, persists the initial classification,
## resolves correctly, and the Game Log and preview agree on the range.
func _injury_summary(recs: Array) -> PackedByteArray:
	var out := PackedByteArray()
	out.resize(11)
	out[5] = recs.size() & 0xff
	out[6] = (recs.size() >> 8) & 0xff
	for r in recs:
		var b := PackedByteArray()
		b.resize(11)
		var a: Array = r
		for i in mini(a.size(), 7):
			b[i] = int(a[i]) & 0xff
		out.append_array(b)
	return out

func _seed_with(mode: bool, want: bool) -> int:
	for s in 800:
		var rr := RandomNumberGenerator.new()
		rr.seed = s
		var d := Injury.assess(mode, rr)
		if (d > 0) == want:
			return s
	return -1

func _nl_injury_assessment() -> void:
	var src := LeagueScreens.sources(false)
	var flags := (0x7bff & ~0xc00 & ~MatchSettings.PERIOD_EXT) | MatchSettings.period_flags(0) | 0x200
	League.delete("NLINJA")
	var l := League.assemble_league("NLINJA", src, [2], true, Session.save_block(),
		flags, false, MatchSettings.CAM_CLOSE, true, [0, 1, 2, 3], League.pinfo_create([2]),
		{"conf": 1, "div": 1, "cgames": 3, "dgames": 3})
	l.save()
	if int(l.league_state().get("version", 0)) != League.STATE_VERSION:
		fail("state version %s" % str(l.league_state().get("version")))
		League.delete("NLINJA")
		return
	var team := int(l.game(0)[2])
	var idxs: Array = []
	for i in l.custom_game_count():
		var r := l.game(i)
		if int(r[2]) == team or int(r[3]) == team:
			idxs.append(i)
	if idxs.size() < 5:
		fail("assessment fixtures %d" % idxs.size())
		League.delete("NLINJA")
		return
	# period announcement with no long-term absence: no record at all
	var p_no := _seed_with(false, false)
	if p_no < 0:
		fail("no period no-injury seed")
		League.delete("NLINJA")
		return
	var r0 := RandomNumberGenerator.new()
	r0.seed = p_no
	l._finalize_fixture(idxs[0], [{"team": team, "roster": 2, "period": 1, "for_game": false}], {}, [], r0)
	if not l.injury_for_event(idxs[0], l.key_of(team, 2)).is_empty() or not l.active_injuries().is_empty():
		fail("period announcement without a long injury created a record")
		League.delete("NLINJA")
		return
	# period announcement that becomes a multi-game injury: 1-8 game buckets
	var p_yes := _seed_with(false, true)
	if p_yes < 0:
		fail("no period injury seed")
		League.delete("NLINJA")
		return
	var r1 := RandomNumberGenerator.new()
	r1.seed = p_yes
	l._finalize_fixture(idxs[1], [{"team": team, "roster": 2, "period": 2, "for_game": false}], {}, [], r1)
	var rec := l.injury_for_event(idxs[1], l.key_of(team, 2))
	if rec.is_empty() or bool(rec.get("for_game", true)) or int(rec["initial"]) < 1 \
			or int(rec["initial"]) > 8 or int(rec["remaining"]) != int(rec["initial"]):
		fail("period assessment record %s" % str(rec))
		League.delete("NLINJA")
		return
	# a duplicate finalisation of the same fixture never creates a second record
	var count := l.active_injuries().size()
	var r1b := RandomNumberGenerator.new()
	r1b.seed = p_yes
	l._finalize_fixture(idxs[1], [{"team": team, "roster": 2, "period": 2, "for_game": false}], {}, [], r1b)
	if l.active_injuries().size() != count:
		fail("duplicate finalisation created another injury")
		League.delete("NLINJA")
		return
	# game announcement with no long-term absence on a different player
	var g_no := _seed_with(true, false)
	var r2 := RandomNumberGenerator.new()
	r2.seed = g_no
	l._finalize_fixture(idxs[2], [{"team": team, "roster": 4, "period": 3, "for_game": true}], {}, [], r2)
	if not l.injury_for_event(idxs[2], l.key_of(team, 4)).is_empty():
		fail("game announcement without a long injury created a record")
		League.delete("NLINJA")
		return
	# game announcement with a long injury keeps the announced severity
	var g_yes := _seed_with(true, true)
	var r3 := RandomNumberGenerator.new()
	r3.seed = g_yes
	l._finalize_fixture(idxs[3], [{"team": team, "roster": 5, "period": 1, "for_game": true}], {}, [], r3)
	var grec := l.injury_for_event(idxs[3], l.key_of(team, 5))
	if grec.is_empty() or not bool(grec.get("for_game", false)) or int(grec["initial"]) < 1 \
			or int(grec["initial"]) > 100:
		fail("game assessment record %s" % str(grec))
		League.delete("NLINJA")
		return
	# persistence keeps the initial classification and the announced severity
	l.save_league_state()
	var l2 := League.open("NLINJA")
	if l2 == null:
		fail("assessment league reopen failed")
		League.delete("NLINJA")
		return
	var back := l2.injury_for_event(idxs[3], l2.key_of(team, 5))
	if back.is_empty() or not bool(back.get("for_game", false)) \
			or int(back["initial"]) != int(grec["initial"]):
		fail("assessment not persisted %s" % str(back))
		League.delete("NLINJA")
		return
	# an injury at one remaining game resolves on the team's next fixture and
	# disappears from the active report, while the source record remains
	var prec := l2.injury_for_event(idxs[1], l2.key_of(team, 2))
	prec["remaining"] = 1
	l2._finalize_fixture(idxs[4], [], {}, [team, int(l2._opponent_of(team, idxs[4]))])
	if not l2.injury_of(int(prec["player"])).is_empty():
		fail("injury did not resolve")
		League.delete("NLINJA")
		return
	if l2.injury_for_event(idxs[1], l2.key_of(team, 2)).is_empty():
		fail("resolved record lost its source event")
		League.delete("NLINJA")
		return
	League.delete("NLINJA")
	print("new league: injury assessment ok")

func _nl_injury_log_preview() -> void:
	# the parser reads the signed severity byte: +1 game, -1 period
	var period_data := _injury_summary([[3, 0, 2, 0xff, 1, 5, 0]])
	var game_data := _injury_summary([[3, 0, 2, 1, 1, 5, 0]])
	var pe := GameLog.events(period_data)
	var ge := GameLog.events(game_data)
	var pi := League.injury_events(period_data)
	var gi := League.injury_events(game_data)
	if pe.size() != 1 or bool(pe[0]["for_game"]) or not bool(ge[0]["for_game"]) \
			or bool(pi[0]["for_game"]) or not bool(gi[0]["for_game"]):
		fail("injury severity parse period/game %s/%s" % [str(pe), str(ge)])
		return
	var src := LeagueScreens.sources(false)
	var flags := (0x7bff & ~0xc00 & ~MatchSettings.PERIOD_EXT) | MatchSettings.period_flags(0) | 0x200
	League.delete("NLGLOG")
	var l := League.assemble_league("NLGLOG", src, [2], true, Session.save_block(),
		flags, false, MatchSettings.CAM_CLOSE, true, [0, 1, 2, 3], League.pinfo_create([2]),
		{"conf": 1, "div": 1, "cgames": 2, "dgames": 2})
	l.save()
	var feh := FrontEnd.new()
	var lsh := LeagueScreens.new(feh)
	var index := 0
	var team := int(l.game(index)[2])
	var roster := 2
	var k := l.key_of(team, roster)
	if k < 0:
		fail("log fixture roster missing")
		League.delete("NLGLOG")
		feh.free()
		return
	var pev := {"kind": GameLog.KIND_INJURY, "period": 1, "mm": 5, "ss": 0,
		"side": 0, "roster": roster, "for_game": false}
	var line := lsh.hub._detail_event_line(l, index, pev)
	if line.find("gone for 1 period") < 0 or line.find("gone for the game") >= 0 \
			or line.find("Post-game") >= 0:
		fail("period-only log line %s" % line)
		League.delete("NLGLOG")
		feh.free()
		return
	var gev: Dictionary = pev.duplicate()
	gev["for_game"] = true
	var gline := lsh.hub._detail_event_line(l, index, gev)
	if gline.find("gone for the game") < 0:
		fail("game log line %s" % gline)
		League.delete("NLGLOG")
		feh.free()
		return
	# a period announcement that becomes a multi-game injury keeps the period
	# clause and adds a distinct post-game assessment with the display range
	l.league_state()["injuries"].append({"id": 1, "player": k, "team": team, "slot": roster,
		"name": l.player_display_name(k), "reason": "right knee sprain", "fixture": index,
		"game_no": 1, "opponent": int(l.game(index)[3]), "period": 1,
		"for_game": false, "initial": 6, "remaining": 5, "active": true})
	var line2 := lsh.hub._detail_event_line(l, index, pev)
	if line2.find("gone for 1 period") < 0 or line2.find("gone for the game") >= 0 \
			or line2.find("Post-game assessment") < 0 \
			or line2.find("right knee sprain") < 0 \
			or line2.find("expected to be out for 4-8 days") < 0 \
			or line2.find("(5)") >= 0:
		fail("period assessment log line %s" % line2)
		League.delete("NLGLOG")
		feh.free()
		return
	# the preview describes the remaining absence while the log keeps the
	# original post-game assessment; after resolution the log still has it and
	# the preview stops listing him
	var inj := lsh.hub._injury_sentences(l, team)
	if inj.find("expected to be out for another 3-7 days") < 0 \
			or lsh.hub._detail_event_line(l, index, pev).find("expected to be out for 4-8 days") < 0:
		fail("preview/log ranges differ: %s" % inj)
		League.delete("NLGLOG")
		feh.free()
		return
	l.league_state()["injuries"][0]["remaining"] = 0
	l.league_state()["injuries"][0]["active"] = false
	if lsh.hub._injury_sentences(l, team) != "":
		fail("resolved injury still in the preview")
		League.delete("NLGLOG")
		feh.free()
		return
	if lsh.hub._detail_event_line(l, index, pev).find("Post-game assessment") < 0:
		fail("resolved injury lost its log assessment")
		League.delete("NLGLOG")
		feh.free()
		return
	League.delete("NLGLOG")
	feh.free()
	print("new league: injury log and preview wording ok")

func _nl_recovery_audit() -> void:
	# the only supported single-step deltas are -3..+1; -4 must never appear.
	# The theoretical distribution is 80% -1, and 5% each of -2/0 (pair A) and
	# -3/+1 (pair B). A large deterministic seed sweep checks both the set and
	# the approximate weights without relying on one lucky seed.
	var counts := {-3: 0, -2: 0, -1: 0, 0: 0, 1: 0}
	var trials := 8000
	for seed in trials:
		var rng := RandomNumberGenerator.new()
		rng.seed = seed
		var n := Injury.recovery_step(8, rng)
		var d := n - 8
		if not counts.has(d):
			fail("recovery produced unsupported delta %d (seed %d)" % [d, seed])
			return
		counts[d] = int(counts[d]) + 1
	# 80/5/5/5/5 with a generous tolerance, but never a -4 or wider jump
	for d in [-3, -2, -1, 0, 1]:
		var want := 0.8 if d == -1 else 0.05
		var got := float(counts[d]) / float(trials)
		if absf(got - want) > 0.03:
			fail("recovery delta %d frequency %.3f (want %.3f)" % [d, got, want])
			return
	# the clamps: 1 resolves, 2..4 never go below 1, 0 stays 0
	for seed in 300:
		var rng := RandomNumberGenerator.new()
		rng.seed = seed
		if Injury.recovery_step(1, rng) != 0:
			fail("recovery at 1 did not resolve")
			return
		rng.seed = seed
		if Injury.recovery_step(2, rng) < 1 or Injury.recovery_step(3, rng) < 1 \
				or Injury.recovery_step(4, rng) < 1:
			fail("recovery below 5 went under 1")
			return
		rng.seed = seed
		if Injury.recovery_step(0, rng) != 0:
			fail("recovery at 0 did not stay 0")
			return
	# the preview is a pure view of the stored remaining counter: repeated
	# visits are byte-identical, never re-roll, and never mutate the record.
	var gretzky := {"name": "Wayne Gretzky", "initial": 2, "remaining": 2,
		"active": true, "for_game": true}
	if LeagueHub._injury_estimate(null, gretzky) != "expected to be out for 1-4 days" \
			or LeagueHub._injury_remaining_estimate(gretzky) != "expected to be out for another 1-4 days":
		fail("Gretzky initial estimate %s" % LeagueHub._injury_remaining_estimate(gretzky))
		return
	var snap := gretzky.duplicate(true)
	for i in 5:
		if LeagueHub._injury_remaining_estimate(gretzky) != "expected to be out for another 1-4 days":
			fail("Gretzky preview changed across visits")
			return
	if gretzky != snap:
		fail("preview mutated the injury record")
		return
	gretzky["remaining"] = 1
	if LeagueHub._injury_remaining_estimate(gretzky) != "expected to be out for another 1-3 days" \
			or LeagueHub._injury_estimate(null, gretzky) != "expected to be out for 1-4 days":
		fail("Gretzky 1-4 -> 1-3 transition / Game Log rewrite")
		return
	# Kurri: the initial Game Log bucket is 4-8; the preview is +/-2 around the
	# sampled remaining (8 -> 6-10, 7 -> 5-9, 6 -> 4-8), which is not a -4
	# counter jump. Each step remains within the supported -3..+1 deltas.
	var kurri := {"name": "Jari Kurri", "initial": 8, "remaining": 8,
		"active": true, "for_game": true}
	if LeagueHub._injury_estimate(null, kurri) != "expected to be out for 4-8 days":
		fail("Kurri Game Log bucket")
		return
	var ksteps := [[8, "expected to be out for another 6-10 days"],
		[7, "expected to be out for another 5-9 days"],
		[6, "expected to be out for another 4-8 days"]]
	for k in ksteps:
		kurri["remaining"] = int(k[0])
		if LeagueHub._injury_remaining_estimate(kurri) != str(k[1]):
			fail("Kurri preview at %d: %s" % [int(k[0]), LeagueHub._injury_remaining_estimate(kurri)])
			return
	# Lang: 4-8 bucket -> remaining falls to 2 (a supported -2 step from 4),
	# so the preview is 1-4; the Game Log still says 4-8.
	var lang := {"name": "Lang", "initial": 4, "remaining": 4,
		"active": true, "for_game": true}
	if LeagueHub._injury_estimate(null, lang) != "expected to be out for 4-8 days" \
			or LeagueHub._injury_remaining_estimate(lang) != "expected to be out for another 2-6 days":
		fail("Lang initial preview %s" % LeagueHub._injury_remaining_estimate(lang))
		return
	lang["remaining"] = 2
	if LeagueHub._injury_remaining_estimate(lang) != "expected to be out for another 1-4 days" \
			or LeagueHub._injury_estimate(null, lang) != "expected to be out for 4-8 days":
		fail("Lang 4-8 -> 1-4 transition / Game Log rewrite")
		return
	print("new league: injury recovery audit ok")

func _nl_hub_injury_lines() -> void:
	var src := LeagueScreens.sources(false)
	var flags := (0x7bff & ~0xc00 & ~MatchSettings.PERIOD_EXT) | MatchSettings.period_flags(0) | 0x200
	League.delete("NLAILINES")
	var l := League.assemble_league("NLAILINES", src, [3], true, Session.save_block(),
		flags, false, MatchSettings.CAM_CLOSE, true, [0, 1, 2, 3], League.pinfo_create([3]),
		{"conf": 1, "div": 1, "cgames": 3, "dgames": 3})
	l.save()
	var team := 2
	var db := Database.open(l.file("TEAMS"), l.file("KEY"), l.file("ATT"))
	var info := db.load_team(team)
	if info == null or info.line_table.size() < 0x30:
		fail("hub lines: no line table")
		League.delete("NLAILINES")
		return
	var lt := info.line_table.duplicate()
	# pick two skaters that are actually dressed, one in the regular lines and
	# one in the special teams, plus the starting goalie
	var reg := int(lt[0])
	var spec := -1
	for off in range(0x0c, 0x24):
		var p := int(lt[off])
		if p < 25 and p != reg:
			spec = p
			break
	var goalie := int(lt[0x24])
	if reg < 0 or spec < 0 or goalie < 25:
		fail("hub lines: roster slots %d/%d/%d" % [reg, spec, goalie])
		League.delete("NLAILINES")
		return
	var inj: Array = l.league_state()["injuries"]
	inj.append({"id": 1, "player": l.key_of(team, reg), "team": team, "slot": reg,
		"name": l.player_display_name(l.key_of(team, reg)), "reason": "test", "fixture": -1,
		"game_no": 0, "opponent": -1, "period": 0, "for_game": true, "initial": 4,
		"remaining": 3, "active": true})
	inj.append({"id": 2, "player": l.key_of(team, spec), "team": team, "slot": spec,
		"name": l.player_display_name(l.key_of(team, spec)), "reason": "test", "fixture": -1,
		"game_no": 0, "opponent": -1, "period": 0, "for_game": true, "initial": 4,
		"remaining": 3, "active": true})
	inj.append({"id": 3, "player": l.key_of(team, goalie), "team": team, "slot": goalie,
		"name": l.player_display_name(l.key_of(team, goalie)), "reason": "test", "fixture": -1,
		"game_no": 0, "opponent": -1, "period": 0, "for_game": true, "initial": 4,
		"remaining": 3, "active": true})
	l.save_league_state()
	var raw := lt.duplicate()
	var rec := l.reconcile_line_table(team, lt)
	if lt != raw:
		fail("reconcile mutated its input")
		League.delete("NLAILINES")
		return
	var bad := [reg, spec]
	# the unavailable player stays in the scratch pool, so recovery can make
	# him selectable again in the table-driven editors
	var kept_tail := false
	for k in 8:
		if int(rec[0x28 + k]) == reg:
			kept_tail = true
			break
	if not kept_tail:
		fail("reconcile dropped the injured player from the editor pool")
		League.delete("NLAILINES")
		return
	for off in range(0, 0x24):
		if bad.has(int(rec[off])):
			fail("injured regular/special slot %x still holds %d" % [off, int(rec[off])])
			League.delete("NLAILINES")
			return
	for off in [0x26, 0x27]:
		if bad.has(int(rec[off])):
			fail("injured extra slot %x still holds %d" % [off, int(rec[off])])
			League.delete("NLAILINES")
			return
	if int(rec[0x24]) == goalie or int(rec[0x24]) < 25:
		fail("injured starting goalie was not replaced (%d)" % int(rec[0x24]))
		League.delete("NLAILINES")
		return
	# a healthy assignment is untouched, and the two skaters get distinct subs
	var kept := false
	for off in range(0, 0x24):
		if int(raw[off]) < 25 and not bad.has(int(raw[off])) and int(raw[off]) != goalie:
			if int(rec[off]) != int(raw[off]):
				fail("healthy assignment at %x changed" % off)
				League.delete("NLAILINES")
				return
			kept = true
	if not kept:
		fail("hub lines: no healthy assignment to preserve")
		League.delete("NLAILINES")
		return
	var subs := {}
	for off in range(0, 0x24):
		var p := int(rec[off])
		if p < 25 and not bad.has(p):
			subs[p] = true
	if subs.is_empty():
		fail("hub lines: no healthy substitutes")
		League.delete("NLAILINES")
		return
	# replacements are not scratched and are eligible
	var scratched := {}
	for k in 8:
		scratched[int(rec[0x28 + k])] = true
	for p: int in subs:
		if scratched.has(p) or l.key_of(team, p) < 0:
			fail("hub lines: replacement %d is scratched/invalid" % p)
			League.delete("NLAILINES")
			return
	# idempotent when reopened
	if l.reconcile_line_table(team, rec) != rec:
		fail("reconcile is not idempotent")
		League.delete("NLAILINES")
		return
	# the editor's Use Original/Default options cannot reintroduce an injured
	# player: the shared reconcile callable runs after the reset
	var ed := InGameEdit.new(0)
	ed.load_team(team, info, rec, {}, raw)
	ed.reconcile = func(t: PackedByteArray) -> PackedByteArray:
		return l.reconcile_line_table(team, t)
	ed.run_option(0, PackedByteArray())
	for off in range(0, 0x24):
		if bad.has(int(ed.lt[off])):
			fail("Use Original Lines restored an injured player")
			League.delete("NLAILINES")
			return
	# store/load keeps the reconciled table and the injury records
	if not League.store_lines(l, team, rec):
		fail("hub lines: store failed")
		League.delete("NLAILINES")
		return
	l.save()
	var l2 := League.open("NLAILINES")
	if l2 == null:
		fail("hub lines: reopen failed")
		League.delete("NLAILINES")
		return
	var db2 := Database.open(l2.file("TEAMS"), l2.file("KEY"), l2.file("ATT"))
	var info2 := db2.load_team(team)
	if info2 == null or info2.line_table != rec:
		fail("hub lines: reconciled table did not survive save/load")
		League.delete("NLAILINES")
		return
	if l2.injured_list(team).size() != 3:
		fail("hub lines: injuries changed by reconcile/save")
		League.delete("NLAILINES")
		return
	# recovery: after the injuries clear, reconciliation leaves the healthy
	# saved table alone (the user can restore the cured player by editing)
	for r: Dictionary in l2.league_state()["injuries"]:
		if bool(r.get("active", false)):
			r["active"] = false
			r["remaining"] = 0
	l2.save_league_state()
	if not l2.injured_list(team).is_empty():
		fail("hub lines: recovered players still injured")
		League.delete("NLAILINES")
		return
	if l2.reconcile_line_table(team, rec) != rec:
		fail("reconcile disturbed a healthy saved table")
		League.delete("NLAILINES")
		return
	# a recovered player is in the table tail and selectable again; the
	# availability flag still excludes him while the injury is active
	var ed2 := InGameEdit.new(0)
	ed2.load_team(team, info2, rec, {}, rec)
	if not ed2.candidates(0).has(reg):
		fail("recovered player is not selectable in the hub editor")
		League.delete("NLAILINES")
		return
	ed2.out_of_game[reg] = true
	if ed2.candidates(0).has(reg):
		fail("active injury did not exclude the player from candidates")
		League.delete("NLAILINES")
		return
	League.delete("NLAILINES")
	print("new league: hub injury-aware regular/special lines ok")

## Task 3: a Custom AI-vs-AI fixture applies persistent injuries exactly like
## the interactive match: the unavailable player is replaced and cannot score
## or collect GP; recovery advances once per eligible team fixture, not on
## unrelated fixtures, and survives save/load.
func _nl_ai_injury_recovery() -> void:
	var src := LeagueScreens.sources(false)
	var flags := (0x7bff & ~0xc00 & ~MatchSettings.PERIOD_EXT) | MatchSettings.period_flags(0) | 0x200
	League.delete("NLAII")
	var l := League.assemble_league("NLAII", src, [3], true, Session.save_block(),
		flags, false, MatchSettings.CAM_CLOSE, true, [0, 1, 2, 3], League.pinfo_create([3]),
		{"conf": 1, "div": 1, "cgames": 3, "dgames": 3})
	l.save()
	var team := 2
	var idxs: Array = []
	for i in l.custom_game_count():
		var r := l.game(i)
		if int(r[2]) == team or int(r[3]) == team:
			idxs.append(i)
	if idxs.size() < 3:
		fail("ai recovery fixtures %d" % idxs.size())
		League.delete("NLAII")
		return
	var key := l.key_of(team, 2)
	if key < 0:
		fail("ai recovery key")
		League.delete("NLAII")
		return
	l.league_state()["injuries"].append({"id": 1, "player": key, "team": team, "slot": 2,
		"name": l.player_display_name(key), "reason": "test injury", "fixture": -1,
		"game_no": 0, "opponent": -1, "period": 0, "for_game": false, "initial": 2,
		"remaining": 2, "active": true})
	l.save_league_state()
	# a recovery seed whose first step is the usual -1 (the +1 step is rare but
	# legal, so assert a known roll rather than assuming every tick decreases)
	var rseed := -1
	for s in 1000:
		var rr0 := RandomNumberGenerator.new()
		rr0.seed = s
		if Injury.recovery_step(5, rr0) == 4:
			rseed = s
			break
	if rseed < 0:
		fail("ai recovery: no recovery seed")
		League.delete("NLAII")
		return
	var career: PackedByteArray = l.file("CAREER")
	# his team's first fixture: excluded, replaced, and recovery ticks once
	l.state_rng().seed = rseed
	l.sim_game(idxs[0], career)
	if int(l.injury_of(key).get("remaining", -1)) != 1:
		fail("ai recovery first tick %s" % str(l.injury_of(key)))
		League.delete("NLAII")
		return
	var line := _nl_fixture_skater(l, idxs[0], team, 2)
	if int(line.get("gp", -1)) != 0 or int(line.get("g", -1)) != 0 \
			or int(line.get("a", -1)) != 0 or int(line.get("sog", -1)) != 0:
		fail("injured AI player appeared: %s" % str(line))
		League.delete("NLAII")
		return
	if int(l.gp_by_key().get(key, 0)) != 0:
		fail("injured AI player collected GP")
		League.delete("NLAII")
		return
	var dressed := 0
	var st := l.custom_fixture_stats(idxs[0])
	var side := 0 if int(l.game(idxs[0])[2]) == team else 1
	var fill: Dictionary = st["home"] if side == 0 else st["away"]
	for e: Dictionary in fill.get("skaters", []):
		if int(e["slot"]) != 2 and int(e["gp"]) == 1:
			dressed += 1
	if dressed == 0:
		fail("no substitute dressed for the injured AI player")
		League.delete("NLAII")
		return
	# an unrelated fixture does not advance the games-out counter
	var other := -1
	for i in l.custom_game_count():
		var r2 := l.game(i)
		if int(r2[2]) != team and int(r2[3]) != team:
			other = i
			break
	if other < 0:
		fail("ai recovery no unrelated fixture")
		League.delete("NLAII")
		return
	l.sim_game(other, career)
	if int(l.injury_of(key).get("remaining", -1)) != 1:
		fail("unrelated AI fixture advanced recovery")
		League.delete("NLAII")
		return
	# save/load keeps the remaining duration and availability
	l.save_league_state()
	var l2 := League.open("NLAII")
	if l2 == null or int(l2.injury_of(l2.key_of(team, 2)).get("remaining", -1)) != 1:
		fail("ai recovery save/load lost the injury")
		League.delete("NLAII")
		return
	var career2: PackedByteArray = l2.file("CAREER")
	# the second team fixture still excludes him; it consumes the last game
	l2.sim_game(idxs[1], career2)
	var line2 := _nl_fixture_skater(l2, idxs[1], team, 2)
	if int(line2.get("gp", -1)) != 0 or not l2.injury_of(l2.key_of(team, 2)).is_empty():
		fail("ai recovery second game: gp=%d injured=%s" % [int(line2.get("gp", -1)), str(not l2.injury_of(l2.key_of(team, 2)).is_empty())])
		League.delete("NLAII")
		return
	if int(l2.league_state()["injuries"][0]["remaining"]) != 0:
		fail("ai recovery did not reach zero")
		League.delete("NLAII")
		return
	# the third team fixture: available again and credited with the appearance
	l2.sim_game(idxs[2], career2)
	var line3 := _nl_fixture_skater(l2, idxs[2], team, 2)
	if int(line3.get("gp", -1)) != 1:
		fail("recovered AI player GP=%d" % int(line3.get("gp", -1)))
		League.delete("NLAII")
		return
	if int(l2.gp_by_key().get(l2.key_of(team, 2), 0)) != 1:
		fail("recovered AI player cumulative GP %d" % int(l2.gp_by_key().get(l2.key_of(team, 2), 0)))
		League.delete("NLAII")
		return
	# the interactive path excludes him at match start too (game_dressed)
	var db := Database.open(l2.file("TEAMS"), l2.file("KEY"), l2.file("ATT"))
	var ti := db.load_team(team)
	var oi := db.load_team(0 if team != 0 else 1)
	if ti != null and oi != null:
		ti.line_table[0] = 2
		var hsim := Sim.new()
		hsim.set_teams(ti, oi, {}, false, {0: [2], 1: []})
		if hsim.teams[0].game_dressed.has(2):
			fail("human match pre-game injury still dressed")
			League.delete("NLAII")
			return
	League.delete("NLAII")
	print("new league: ai-vs-ai injury availability and recovery ok")

## Phase 2: AI-vs-AI injury generation. The count draw is mutually exclusive
## (25/5/70), a forced plan proves the zero/one/two outcomes and distinct
## players, the full sim path writes the records and the game log exactly once,
## and the post-game assessment uses the existing distribution.
func _nl_ai_injury_generation() -> void:
	for pair in [[0, 1], [24, 1], [25, 2], [29, 2], [30, 0], [99, 0]]:
		if League.ai_injury_count(int(pair[0])) != int(pair[1]):
			fail("ai injury count roll %d" % int(pair[0]))
			return
	var src := LeagueScreens.sources(false)
	var flags := (0x7bff & ~0xc00 & ~MatchSettings.PERIOD_EXT) | MatchSettings.period_flags(0) | 0x200
	League.delete("NLAIGEN")
	var l := League.assemble_league("NLAIGEN", src, [3], true, Session.save_block(),
		flags, false, MatchSettings.CAM_CLOSE, true, [0, 1, 2, 3], League.pinfo_create([3]),
		{"conf": 1, "div": 1, "cgames": 2, "dgames": 3})
	l.save()
	var idx := 0
	var tid := [int(l.game(idx)[2]), int(l.game(idx)[3])]
	var dressed := [{0: true, 1: true, 2: true, 3: true}, {0: true, 1: true, 2: true, 3: true}]
	var one := l._ai_injury_plan(idx, tid, dressed, 60, 0)
	if one.size() != 1 or int(one[0]["period"]) < 1 or int(one[0]["period"]) > 4:
		fail("ai injury plan one %s" % str(one))
		League.delete("NLAIGEN")
		return
	var two := l._ai_injury_plan(idx, tid, dressed, 60, 25)
	if two.size() != 2 or int(two[0]["key"]) == int(two[1]["key"]):
		fail("ai injury plan two %s" % str(two))
		League.delete("NLAIGEN")
		return
	var zero := l._ai_injury_plan(idx, tid, dressed, 60, 30)
	if not zero.is_empty():
		fail("ai injury plan zero %s" % str(zero))
		League.delete("NLAIGEN")
		return
	# an already unavailable player is never selected; with only one healthy
	# candidate the two-injury draw falls back to one
	var k0 := l.key_of(int(tid[0]), 0)
	l.league_state()["injuries"].append({"id": 900, "player": k0, "team": int(tid[0]), "slot": 0,
		"name": "test", "reason": "test", "fixture": idx, "game_no": 1, "opponent": -1,
		"period": 1, "for_game": true, "initial": 3, "remaining": 3, "active": true})
	var healthy := l._ai_injury_plan(idx, tid, [{0: true}, {0: true}], 60, 25)
	if healthy.size() != 1 or int(healthy[0]["key"]) == k0:
		fail("ai injury plan skipped availability %s" % str(healthy))
		League.delete("NLAIGEN")
		return
	l.league_state()["injuries"].clear()
	# the full path: find the first fixture whose deterministic draw produces
	# an injury, simulate it, and verify the records and the summary
	var chosen := -1
	for i in l.custom_game_count():
		var t2 := [int(l.game(i)[2]), int(l.game(i)[3])]
		if not l._ai_injury_plan(i, t2, dressed, 60).is_empty():
			chosen = i
			break
	if chosen < 0:
		fail("ai injury generation: no fixture drew an injury")
		League.delete("NLAIGEN")
		return
	l.sim_game(chosen, l.file("CAREER").duplicate())
	var rows: Array = []
	for r: Dictionary in l.league_state()["injuries"]:
		if int(r.get("fixture", -1)) == chosen:
			rows.append(r)
	if rows.size() > 2:
		fail("ai injury records %d" % rows.size())
		League.delete("NLAIGEN")
		return
	var seen := {}
	for r: Dictionary in rows:
		var pk := int(r["player"])
		if seen.has(pk):
			fail("ai injury duplicated a player")
			League.delete("NLAIGEN")
			return
		seen[pk] = true
		if int(r.get("initial", 0)) <= 0 or int(r.get("remaining", 0)) != int(r["initial"]) \
				or str(r.get("reason", "")) == "" or int(r.get("game_no", 0)) <= 0 \
				or int(r.get("opponent", -1)) < 0 or int(r.get("period", 0)) < 1:
			fail("ai injury record bad %s" % str(r))
			League.delete("NLAIGEN")
			return
	# the game log carries the same injury announcements (an event whose
	# assessment sampled zero can exist without a persistent record, so the
	# log count is at least the record count; each record has a matching event)
	var evs := GameLog.events(l.custom_game_summary(chosen))
	var logged := 0
	for e: Dictionary in evs:
		if int(e["kind"]) == GameLog.KIND_INJURY:
			logged += 1
	if logged < 1 or logged < rows.size() or logged > 2:
		fail("ai injury log %d for %d records" % [logged, rows.size()])
		League.delete("NLAIGEN")
		return
	# exactly once: finalising the same fixture again creates nothing
	var before := rows.size()
	l._finalize_sim_game(chosen, l.game(chosen), [{}, {}], [[], []], [[], []], [])
	var after := 0
	for r: Dictionary in l.league_state()["injuries"]:
		if int(r.get("fixture", -1)) == chosen:
			after += 1
	if after != before:
		fail("ai injuries not idempotent %d -> %d" % [before, after])
		League.delete("NLAIGEN")
		return
	# a forced finalise with a known positive assessment produces the record
	# and post-game assessment (the existing distribution, not an AI scale)
	var gseed := -1
	for s in 1000:
		var ar := RandomNumberGenerator.new()
		ar.seed = s
		if Injury.assess(true, ar) > 0:
			gseed = s
			break
	if gseed < 0:
		fail("ai injury assessment seed")
		League.delete("NLAIGEN")
		return
	(l.league_state()["processed"] as Dictionary).erase(chosen)
	l.league_state()["injuries"].clear()
	l.state_rng().seed = gseed
	l._finalize_sim_game(chosen, l.game(chosen), [{}, {}], [[], []], [[], []],
		[{"side": 0, "roster": 2, "period": 2, "for_game": true}])
	var forced: Array = l.league_state()["injuries"]
	if forced.size() != 1 or int(forced[0].get("initial", 0)) <= 0 \
			or int(forced[0].get("remaining", 0)) != int(forced[0]["initial"]) \
			or int(forced[0].get("fixture", -1)) != chosen \
			or int(forced[0].get("period", 0)) != 2 or not bool(forced[0].get("for_game", false)):
		fail("ai forced injury record %s" % str(forced))
		League.delete("NLAIGEN")
		return
	l.save_league_state()
	var l2 := League.open("NLAIGEN")
	if l2 == null or l2.league_state()["injuries"].size() != 1 \
			or int(l2.league_state()["injuries"][0].get("remaining", -1)) != int(forced[0]["initial"]):
		fail("ai injury save/load")
		League.delete("NLAIGEN")
		return
	League.delete("NLAIGEN")
	print("new league: ai-vs-ai injury generation ok")

## Task 2: the temporary Extreme-level game-injury override's pure mapping and
## a controlled gameplay run producing both outcomes from known rolls.
func _nl_injury_severity_odds() -> void:
	if not Injury.DEBUG_GAME_INJURY_EXTREME:
		print("new league: injury severity odds ok (diagnostic override off)")
		return
	if Injury.DEBUG_GAME_INJURY_PERCENT < 50 or Injury.DEBUG_GAME_INJURY_PERCENT > 100:
		fail("diagnostic percentage %d" % Injury.DEBUG_GAME_INJURY_PERCENT)
		return
	for roll in Injury.DEBUG_GAME_INJURY_PERCENT:
		if not Injury.debug_game_injury(5, roll):
			fail("extreme roll %d was not game-ending" % roll)
			return
	for roll in range(Injury.DEBUG_GAME_INJURY_PERCENT, 100):
		if Injury.debug_game_injury(5, roll):
			fail("extreme roll %d was game-ending" % roll)
			return
	if Injury.debug_game_injury(4, 0) or Injury.debug_game_injury(0, 0) \
			or Injury.debug_game_injury(3, 99):
		fail("diagnostic override leaked past Extreme")
		return
	var src := LeagueScreens.sources(false)
	var db := Database.open(src["TEAMS"], src["KEY"], src["ATT"])
	if db == null:
		fail("severity odds: database unavailable")
		return
	var home := db.load_team(0)
	var away := db.load_team(4)
	if home == null or away == null:
		fail("severity odds: teams unavailable")
		return
	var base := Sim.new()
	base.set_teams(home, away)
	if run_until_play(base, 2400) < 0:
		fail("severity odds: game did not start")
		return
	var hurt: Entity = base.entities[2]
	var pron := 8
	var p: Database.Player = base.team_info[0].player(hurt.roster_idx) if base.team_info[0] != null else null
	if p != null and p.ratings.size() > 15:
		pron = int(p.ratings[15])
	var rr := Sim.new()
	var short_seed := -1
	var long_seed := -1
	for s in 4000:
		rr.seed = s
		rr.random(pron + 8)
		var roll := rr.random(100)
		if roll < Injury.DEBUG_GAME_INJURY_PERCENT and short_seed < 0:
			short_seed = s
		elif roll >= Injury.DEBUG_GAME_INJURY_PERCENT and long_seed < 0:
			long_seed = s
		if short_seed >= 0 and long_seed >= 0:
			break
	if short_seed < 0 or long_seed < 0:
		fail("severity odds: no roll seeds")
		return
	for pair in [[short_seed, true], [long_seed, false]]:
		var sim := Sim.new()
		sim.set_teams(home, away)
		if run_until_play(sim, 2400) < 0:
			fail("severity odds: controlled game did not start")
			return
		var e: Entity = sim.entities[2]
		sim.injury_proneness = 5
		sim.last_impact = 0x30
		sim.seed = int(pair[0])
		PuckLogic.injure_player(sim, e)
		if bool(sim.injury_report[2]) != bool(pair[1]):
			fail("severity odds controlled outcome %s" % str(pair))
			return
	print("new league: injury severity odds ok")

## A player hurt for one period gets his places in the lines back at the next (Lines.lose_player,
## Lines.return_hurt_players; the original leaves him out for the rest of the game).
func injury_period_return_tests() -> void:
	if not GameFiles.available():
		var dir := OS.get_environment("NHL_GAME_DIR")
		GameFiles.set_game_dir(dir if dir != "" else GameFiles.repository_game_dir(), false)
	var db := Database.open(GameFiles.read_raw("teams.db"), GameFiles.read_raw("key.db"), GameFiles.read_raw("att.db"))
	if db == null:
		fail("period injury: no databases")
		return
	# every skater of the lines alone: the table and the lineup flags are as before
	var sim := _return_sim(db)
	var team := sim.teams[0]
	var start := Lines.line_table(team).duplicate()
	var start_flags: PackedInt32Array = team.pos_lists[Team.PL_FLAGS].duplicate()
	for r: int in Lines.dressed_skaters(team):
		_return_hurt(sim, r, false)
		if _in_lines(team, r):
			fail("period injury: roster %d still in the lines" % r)
		MatchSetup.period_start_reset(sim)
		if Lines.line_table(team).slice(0, 0x28) != start.slice(0, 0x28) or team.pos_lists[Team.PL_FLAGS] != start_flags \
				or team.roster_status[r] != 3 or not team.lines_before.is_empty():
			fail("period injury: roster %d did not get his places back" % r)
			return
	# the man, and then the one who took his place
	var a := int(start[0])
	_return_hurt(sim, a, false)
	var cover := int(Lines.line_table(team)[0])
	_return_hurt(sim, cover, false)
	if _in_lines(team, a) or _in_lines(team, cover):
		fail("period injury: two hurt players still in the lines")
	MatchSetup.period_start_reset(sim)
	if Lines.line_table(team).slice(0, 0x28) != start.slice(0, 0x28):
		fail("period injury: two hurt players did not both return")
	# the cover lost for the game: the first returns, the cover does not
	_return_hurt(sim, a, false)
	_return_hurt(sim, cover, true)
	MatchSetup.period_start_reset(sim)
	var lt := Lines.line_table(team)
	if int(lt[0]) != a or _in_lines(team, cover) or not team.lines_before.is_empty():
		fail("period injury: the return beside a game injury (%d in the first place)" % lt[0])
	for i in 12:
		if lt.slice(i / 3 * 3, i / 3 * 3 + 3).count(lt[i]) != 1:
			fail("period injury: roster %d twice in forward line %d" % [lt[i], i / 3])
	# a game injury alone stays
	sim = _return_sim(db)
	team = sim.teams[0]
	_return_hurt(sim, a, true)
	var without := Lines.line_table(team).duplicate()
	MatchSetup.period_start_reset(sim)
	if Lines.line_table(team) != without or _in_lines(team, a):
		fail("period injury: a player out for the game came back")
	# lines changed in the pause menu meanwhile stay; he can be picked there again
	sim = _return_sim(db)
	team = sim.teams[0]
	_return_hurt(sim, a, false)
	lt = Lines.line_table(team)
	var first := lt[0]
	lt[0] = lt[3]
	lt[3] = first
	var edited := lt.slice(0, 12)
	MatchSetup.period_start_reset(sim)
	if Lines.line_table(team).slice(0, 12) != edited:
		fail("period injury: the return changed the user's forward lines")
	if Lines.line_table(team).slice(0x12, 0x28) != start.slice(0x12, 0x28):
		fail("period injury: the special teams did not return beside edited forward lines")
	for i in 0x28:
		if lt[i] == a:
			lt[i] = lt[0]           # in no line at all
	var ed := InGameEdit.new(0)
	ed.load_team(team.info.index, team.info, lt, {})
	ed.bench = team.game_dressed.duplicate()
	if not ed.candidates(0).has(a):
		fail("period injury: the line editor does not offer the returned player")
	ed.out_of_game[a] = true
	if ed.candidates(0).has(a):
		fail("period injury: the line editor offers a player who is out")
	# a saved game keeps the changed lines and gives him his places back later
	sim = _return_sim(db)
	team = sim.teams[0]
	_return_hurt(sim, a, false)
	var hurt := Lines.line_table(team).duplicate()
	var data = bytes_to_var(var_to_bytes(SaveGame.capture_match(sim)))
	sim = _return_sim(db)
	team = sim.teams[0]
	SaveGame.restore_match(sim, data)
	if Lines.line_table(team) != hurt:
		fail("period injury: the saved game lost the lines")
	MatchSetup.period_start_reset(sim)
	if Lines.line_table(team).slice(0, 0x28) != start.slice(0, 0x28):
		fail("period injury: no return in a continued game")
	# the lines edited before the game are the match's own copy: an injury leaves the saved ones
	var chosen := {0: start.duplicate()}
	var m = load("res://view/Main.gd").new()
	m.config = {"home": 3, "away": 7, "lines": chosen.duplicate()}
	m.home_team = 3
	m.away_team = 7
	m._load_rosters()
	if Lines.line_table(m.sim.teams[0]).slice(0, 0x24) != start.slice(0, 0x24):
		fail("period injury: the match did not take the edited lines")
	_return_hurt(m.sim, a, true)
	if _in_lines(m.sim.teams[0], a) or chosen[0] != start:
		fail("period injury: an injury changed the lines saved for the next game")
	m.free()
	# played on: he is on the ice in the second period
	sim = _return_sim(db)
	team = sim.teams[0]
	for i in 2000:
		sim.step(8, 8, 0, 0)
	_return_hurt(sim, a, false)
	var seen := false
	for i in 60000:
		sim.step(8, 8, 0, 0)
		if sim.period_num > 1 and not sim.play_stopped:
			for k in 6:
				seen = seen or sim.entities[k].roster_idx == a and sim.entities[k].line_slot > 0
		if seen or sim.period_num > 2:
			break
	if not seen:
		fail("period injury: not on the ice in the second period")
	print("injury: out for one period, then back in his places ok")

func _return_sim(db: Database) -> Sim:
	var sim := Sim.new()
	for i in 4:
		sim.period_lengths[i] = 120
	sim.opt_injuries = false        # only the injuries of the test
	sim.opt_penalties = false
	sim.set_teams(db.load_team(3), db.load_team(7))
	return sim

## roster player r of the home team hurt, for the period or for the game
func _return_hurt(sim: Sim, r: int, for_game: bool) -> void:
	var e: Entity = sim.entities[2]
	for k in 6:
		if sim.entities[k].roster_idx == r:
			e = sim.entities[k]
	e.roster_idx = r
	sim.last_impact = 5
	sim.debug_force_game_injury = for_game
	PuckLogic.injure_player(sim, e)
	sim.debug_force_game_injury = false

func _in_lines(team: Team, r: int) -> bool:
	return Lines.line_table(team).slice(0, 0x28).has(r)
