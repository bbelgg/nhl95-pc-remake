extends "res://tests/TestSuite.gd"
## GoldenTests: split out of the former single-file tests/run_tests.gd.
## The runner (tests/run_tests.gd) calls the entry points in the original order.

## A game-file-dependent Tier 2 suite (golden_tests / league_golden) that cannot run because
## the original game files are absent reports this distinctly from a golden-data skip, without
## becoming a pass or a failure.
func skip_needs_game_files(suite: String) -> void:
	print("SKIP [game files] %s: needs the original game files (assets/original_gamefiles or NHL_GAME_DIR), which are absent here." % suite)
	skips += 1

## Build the shared golden fixtures both golden_tests() and ai_golden() read: the panel's
## name font (SCOR2B) and the team database the golden worlds take players' names and team
## records from. Idempotent, so either suite can set them up (ai_golden needs them even when
## the rng / AdLib / PC-speaker data is absent and golden_tests() skips).
func _ensure_golden_names(gf: Node) -> void:
	if InfoPanel.name_font == null:
		InfoPanel.name_font = Vfn.parse(gf.read("scor2b.vfn"))
	if names_db == null:
		names_db = Database.open(gf.read_raw("teams.db"), gf.read_raw("key.db"), gf.read_raw("att.db"))

## Tier 2: the optional local golden-regression suites. Called from run_tests() directly (not
## from inside asset_tests(), whose game-file gate would otherwise suppress it), so a clean
## checkout still reaches Tier 2 and each suite reports its own skip. Suites that read the
## original game files (golden_tests, ai_golden, league_golden) additionally skip when those
## are absent; the pure-data suites (physics, sorts, awards, trades) run from golden data alone.
func golden_tier_tests() -> void:
	golden_tests()
	physics_golden()
	ai_golden()
	league_golden()
	sorts_golden()
	awards_golden()
	trades_golden()

## a chip that keeps the registers written to it
class RecChip extends Opl2:
	var regs := PackedInt32Array()

	func _init() -> void:
		super(22050.0, false)
		regs.resize(256)

	func write(reg: int, val: int) -> void:
		regs[reg & 0xff] = val & 0xff
		super.write(reg, val)

static func _golden(name: String) -> Dictionary:
	if name == "ai":
		# golden.py write_ai: one file per group
		var merged := {}
		for f in DirAccess.get_files_at("res://tests/golden"):
			if f.begins_with("ai_") and (f.ends_with(".json") or f.ends_with(".json.gz")):
				var part := _golden(f.trim_suffix(".gz").trim_suffix(".json"))
				merged.merge(part)
		return merged
	var text := ""
	var gz := "res://tests/golden/%s.json.gz" % name
	if FileAccess.file_exists(gz):
		var packed := FileAccess.get_file_as_bytes(gz)
		text = packed.decompress_dynamic(-1, FileAccess.COMPRESSION_GZIP).get_string_from_utf8()
	else:
		var f := FileAccess.open("res://tests/golden/%s.json" % name, FileAccess.READ)
		if f == null:
			return {}
		text = f.get_as_text()
	var v = JSON.parse_string(text)
	return v if v is Dictionary else {}

## the port against the original (tools/nhl/golden.py runs HOCKEY.EXE's routines in an emulator on the
## same inputs): randomrange and rand, the AdLib driver's OPL2 registers after every tick, the PC
## speaker driver's PIT divisor and gate
func golden_tests() -> void:
	var gf: Node = _make_gf()
	if not gf.available():
		skip_needs_game_files("golden rng / AdLib driver / PC speaker")
		return
	_ensure_golden_names(gf)
	# Tier 2 gate: rng, the AdLib driver and the PC speaker are generated together
	# by golden.py, so require all three and otherwise report a skip (never a pass
	# and never a failure).
	var need := missing_golden(["rng", "fm_driver", "pc_speaker"])
	if need != "":
		skip_tier2("golden rng / AdLib driver / PC speaker", need)
		return
	tier2_ran += 1
	var rng := _golden("rng")
	var fm := _golden("fm_driver")
	var pc := _golden("pc_speaker")
	# A present-but-empty or structurally malformed dataset must be a genuine failure, not a
	# silent "0 / 0" pass and not a runtime error: the file existing is not enough to run.
	if rng.is_empty() or not (rng.get("randomrange") is Array) or (rng["randomrange"] as Array).is_empty() \
			or not (rng.get("rand") is Array) or (rng["rand"] as Array).is_empty():
		fail("golden rng data malformed or empty (tests/golden/rng.json[.gz] needs non-empty \"randomrange\" and \"rand\")")
		return
	if fm.is_empty():
		fail("golden AdLib driver data malformed or empty (tests/golden/fm_driver.json[.gz] has no cases)")
		return
	if pc.is_empty():
		fail("golden PC speaker data malformed or empty (tests/golden/pc_speaker.json[.gz] has no cases)")
		return
	var sim := Sim.new()
	for c: Dictionary in rng["randomrange"]:
		sim.seed = int(c["seed"])
		for v in c["values"]:
			var got := sim.random(int(c["n"]))
			if got != int(v):
				fail("randomrange(%d) from seed %x: %d, the original %d" % [int(c["n"]), int(c["seed"]), got, int(v)])
				break
		if sim.seed != int(c["final_seed"]):
			fail("randomrange seed %x, the original %x" % [sim.seed, int(c["final_seed"])])
	for c: Dictionary in rng["rand"]:
		League.srand(int(c["seed"]))
		for v in c["values"]:
			if League.rand() != int(v):
				fail("rand from seed %d differs" % int(c["seed"]))
				break
	# the AdLib driver: the registers the original has written by the end of each tick
	var bank := FmBank.load_bank(gf.read_raw("pcff001.pat"), [gf.read_raw("pcff000.tim")])
	var compared := PackedInt32Array()
	for r in range(0x20, 0xf6):
		if (r & 0x1f) < 0x16 or r >= 0xa0:
			compared.append(r)
	compared.append(0xbd)
	var fm_ok := 0
	for case_name in fm:
		var case: Dictionary = fm[case_name]
		var chip := RecChip.new()
		var drv := FmDriver.new(chip, bank)
		var want := PackedInt32Array()
		want.resize(256)
		var ticks: Array = case["ticks"]
		var bad := ""
		for t in ticks.size():
			for msg: Array in ticks[t]:
				drv.midi(int(msg[0]), int(msg[1]), int(msg[2]) if msg.size() > 2 else 0)
			drv.tick()
			var d: Dictionary = case["regs"][t]
			for k in d:
				want[k.hex_to_int()] = int(d[k])
			for r in compared:
				if (r >= 0xa9 and r <= 0xaf) or (r >= 0xb9 and r <= 0xbc) or (r >= 0xc9 and r <= 0xdf):
					continue
				if chip.regs[r] != want[r]:
					bad = "tick %d register %02x: %02x, the original %02x" % [t, r, chip.regs[r], want[r]]
					break
			if bad != "":
				break
		if bad != "":
			fail("AdLib driver '%s' %s" % [case_name, bad])
		else:
			fm_ok += 1
	# the PC speaker driver: the gate and, while it is open, the divisor
	var pbank := FmBank.load_bank(gf.read_raw("pcff003.pat"), [gf.read_raw("pcff003.tim")])
	var pc_ok := 0
	for case_name in pc:
		var case: Dictionary = pc[case_name]
		var spk := PcSpeaker.new(pbank, 22050.0)
		var ticks: Array = case["ticks"]
		var bad := ""
		for t in ticks.size():
			for msg: Array in ticks[t]:
				spk.midi(int(msg[0]), int(msg[1]), int(msg[2]) if msg.size() > 2 else 0)
			spk.tick()
			var st: Array = case["states"][t]
			var gate := 1 if spk.gate else 0
			if gate != int(st[0]) or (gate == 1 and spk.out_div != int(st[1])):
				bad = "tick %d: gate %d divisor %d, the original %d %d" % [t, gate, spk.out_div, int(st[0]), int(st[1])]
				break
		if bad != "":
			fail("PC speaker effect %s %s" % [case_name, bad])
		else:
			pc_ok += 1
	print("golden: randomrange, rand, AdLib driver %d / %d sequences, PC speaker %d / %d effects" % [fm_ok, fm.size(), pc_ok, pc.size()])
	# physics_golden() and ai_golden() are invoked from golden_tier_tests() (not here) so
	# each Tier 2 suite reports its own skip / result independently.

## the AI state handlers (ai_*.json): a random moment of play, one entity in a state, its handler run
func ai_golden() -> void:
	var gf: Node = _make_gf()
	if not gf.available():
		# the worlds reference db_team and names_db is built from the original game files;
		# without them the reconstructed names would not match the capture.
		skip_needs_game_files("ai state handlers")
		return
	_ensure_golden_names(gf)
	var need := missing_golden(["ai"])
	if need != "":
		skip_tier2("ai state handlers", need)
		return
	tier2_ran += 1
	var data := _golden("ai")
	if not data.has("base") or (data["base"] as Array).is_empty():
		# the file(s) exist but lack the shared base world: malformed, not merely absent
		fail("golden AI data malformed (no \"base\" world in tests/golden/ai_*.json[.gz])")
		return
	var base: Array = data["base"]
	var counts := []
	var only_group := OS.get_environment("AI_GROUP")     # only this group (with AI_STATE set)
	if only_group != "" and not data.has(only_group):
		fail("golden AI data malformed (AI_GROUP %s absent from tests/golden/ai_*.json[.gz])" % only_group)
		return
	for group in data:
		if group == "base" or (only_group != "" and group != only_group):
			continue
		if group in ["lines", "controls", "rules", "goals", "faceoffs", "steps", "runs", "periods", "dress", "lineup", "highlight"]:
			counts.append(_lines_golden(data[group], base, group))
			continue
		if group == "hud":
			counts.append(_hud_golden(data[group]))
			continue
		if group == "cup":
			counts.append(_cup_golden(data[group]))
			continue
		var sim := Sim.new()
		sim.stubs = {"snd_play_sfx": true, "kms_play": true, "queue_infraction": true, "maybe_queue_infraction": true, "injury_check": true,
			"injure_player": true, "say": true, "play_speech": true, "load_clip": true,
			"put_player_on_ice": true,
			"pick_player_for_position": true, "draw_line_indicator": true}
		var ok := 0
		var bad := 0
		var shown := 0
		var per_state := {}
		var only := OS.get_environment("AI_STATE")      # show only this state's failures
		var index := -1
		for c: Dictionary in data[group]:
			index += 1
			_ai_world_set(sim, c, base)
			var actor: Entity = sim.entities[int(c["actor"])]
			sim.stub_calls.clear()
			AI.dispatch(sim, actor)
			var diff := _ai_world_diff(sim, c, base)
			var st := int(c["state"])
			if not per_state.has(st):
				per_state[st] = [0, 0]
			if diff.is_empty():
				ok += 1
				per_state[st][0] += 1
			else:
				bad += 1
				per_state[st][1] += 1
				if only != "" and Tables.ai_state_names[st + 1] != only:
					failures += 1
				elif shown < 10:
					shown += 1
					fail("AI %s %s slot %d%s: %s" % [group, Tables.ai_state_names[st + 1], actor.slot,
						" (case %d)" % index if only != "" else "", ", ".join(diff.slice(0, 8))])
		var parts := []
		for st in per_state:
			parts.append("%s %d/%d" % [Tables.ai_state_names[st + 1], per_state[st][0], per_state[st][0] + per_state[st][1]])
		counts.append("%s %d / %d (%s)" % [group, ok, ok + bad, ", ".join(parts)])
	if counts.is_empty():
		# the base world is present but no ai_* group dataset is: incomplete, not a pass
		fail("golden AI data incomplete (base world present but no ai_* group dataset in tests/golden/)")
		return
	print("golden AI: ", "; ".join(counts))

## the line change routines (ai_lines.json): called directly on random teams
func _lines_golden(cases: Array, base: Array, group := "lines") -> String:
	var sim := Sim.new()
	sim.stubs = {"snd_play_sfx": true, "kms_play": true, "queue_infraction": true, "maybe_queue_infraction": true, "injury_check": true,
		"injure_player": true, "say": true, "play_speech": true, "load_clip": true,
		"put_player_on_ice": true,
		"pick_player_for_position": true, "draw_line_indicator": true,
		"update_effects": true,
		"setup_faceoff": true}
	if group == "rules" or group == "goals":
		sim.stubs.erase("queue_infraction")
		sim.stubs.erase("maybe_queue_infraction")
	if group in ["goals", "faceoffs", "steps", "runs", "periods"]:
		for n in ["setup_faceoff", "injury_check", "update_effects"]:
			sim.stubs.erase(n)
		for n in ["draw_score_digits", "game_over_check"]:
			sim.stubs[n] = true
	if group in ["faceoffs", "steps", "runs", "periods"]:
		sim.stubs.erase("queue_infraction")
		sim.stubs.erase("maybe_queue_infraction")
		for n in ["stop_crowd_loop", "center_mouse", "gsummary_flush", "period_cleanup"]:
			sim.stubs[n] = true
	if group == "periods":
		sim.stubs.erase("period_cleanup")
		sim.stubs["leave_match_video"] = true
	if group == "dress":
		sim.stubs.erase("put_player_on_ice")
	if group == "lineup":
		sim.stubs.erase("injure_player")
		sim.stubs.erase("pick_player_for_position")
	if group == "highlight":
		for n in ["setup_faceoff", "injury_check", "update_effects", "queue_infraction", "maybe_queue_infraction"]:
			sim.stubs.erase(n)
		for n in ["load_team_databases", "show_scoreboard", "gsummary_flush"]:
			sim.stubs[n] = true
	var per := {}
	var ok := 0
	var shown := 0
	var only := OS.get_environment("AI_STATE")
	var index := -1
	for c: Dictionary in cases:
		index += 1
		_ai_world_set(sim, c, base)
		sim.panel_text[4] = ""
		var li: Dictionary = c.get("lines", {})
		for t in (2 if not li.is_empty() else 0):
			var team: Team = sim.teams[t]
			var info := Database.TeamInfo.new()
			var pos: String = li["positions"][t]
			for i in 25:
				var p := Database.Player.new()
				p.position = pos.substr(i, 1)
				p.ratings = PackedByteArray(_ints(li["ratings"][t][i]))
				p.roster_idx = i
				info.skaters.append(p)
			for i in 3:
				var p := Database.Player.new()
				p.position = "G"
				p.goalie = true
				p.ratings = PackedByteArray()
				p.ratings.resize(0x10)
				p.roster_idx = 25 + i
				info.goalies.append(p)
			info.line_table = PackedByteArray(_ints(li["line_tables"][t]))
			team.info = info
			for k in 11:
				team.pos_lists[k] = PackedInt32Array(_ints(li["pos_lists"][t][k]))
			for i in 3:
				team.goalie_menu[i] = int(li["menu"][t * 3 + i])
		if c.has("pos_lists"):
			for t in 2:
				for k in 11:
					sim.teams[t].pos_lists[k] = PackedInt32Array(_ints(c["pos_lists"][t][k]))
		if c.has("stats"):
			_goal_stats_set(sim, c["stats"])
		if c.has("crowd"):
			_crowd_set(sim, c["crowd"])
		if c.has("replay"):
			sim.replay.buf.fill(0)
			sim.replay.write = int(c["replay"]["write"])
			sim.replay.half = int(c["replay"]["half"])
			sim.replay.held_sfx = int(c["replay"]["held"])
		if c.has("team_ids"):
			sim.team_ids = _ints(c["team_ids"])
			sim.last_controls = [8, 8]
		if group in ["faceoffs", "steps", "runs"]:
			for t in 2:
				sim.teams[t].info = _ratings_info(c["faceoff_ratings"][t]) if c.has("faceoff_ratings") else null
		if group == "periods":
			for t in 2:
				sim.teams[t].info = _full_ratings_info(c["ratings"][t]) if c.has("ratings") else null
		if c.has("dress"):
			for t in 2:
				sim.teams[t].info = _dress_info(c["dress"], t)
		if li.has("counts"):
			sim.lineup_forwards = int(li["counts"][0])
			sim.lineup_defence = int(li["counts"][1])
			sim.lineup_dressed = int(li["counts"][2])
			sim.lineup_in_table.resize(25)
			sim.lineup_in_table.fill(0)
		if not li.is_empty():
			var req: Array = li["req"]
			for i in 6:
				sim.req_roster[i] = int(req[i])
				sim.req_slot[i] = int(req[6 + i])
		var name: String = c["routine"]
		var args: Array = _ints(c["args"])
		var a0: int = args[0] if args.size() > 0 else 0
		var a1: int = args[1] if args.size() > 1 else 0
		var a2: int = args[2] if args.size() > 2 else 0
		sim.stub_calls.clear()
		var ret = null
		var pre_diff := []
		match name:
			"build_lines": Lines.build_lines(sim)
			"assign_line_positions": Lines.assign_line_positions(sim, sim.teams[a0])
			"apply_line_change": Lines.apply_line_change(sim, sim.teams[a0])
			"choose_line": Lines.choose_line(sim, sim.teams[1 - a0], sim.teams[a0])
			"line_avg_energy": ret = Lines.line_avg_energy(sim, sim.teams[a0], a1)
			"team_avg_energy": Lines.team_avg_energy(sim, sim.teams[a0])
			"pick_next_line": Lines.pick_next_line(sim, sim.entities[a0])
			"cpu_line_change_select": Lines.cpu_line_change_select(sim, sim.entities[a0])
			"request_line_change": ret = 1 if Lines.request_line_change(sim, sim.entities[a0], a1) else 0
			"maybe_pull_goalie": Lines.maybe_pull_goalie(sim, sim.teams[a0], sim.teams[1 - a0], a1)
			"cpu_pull_goalie_check": Lines.cpu_pull_goalie_check(sim)
			"late_game_pull_goalie": ret = 1 if Lines.late_game_pull_goalie(sim, a0) else 0
			"cpu_line_change": Lines.cpu_line_change(sim)
			"dress_line": Lines.dress_line(sim, sim.teams[a0])
			"send_team_to_faceoff": Lines.send_team_to_faceoff(sim, sim.teams[a0])
			"handle_line_change": ret = 1 if Lines.handle_line_change(sim, sim.entities[a0]) else 0
			"adjust_strategy": Lines.adjust_strategy(sim, a0)
			"hotkey_pull_goalie": Lines.toggle_pull_goalie(sim, a0)
			"controls_goalie_pull_request": Lines.user_goalie_back(sim, a0)
			"choose_goalie": Lines.choose_goalie(sim, a0, a1)
			"control_player": sim.control_player(sim.entities[a0], a1)
			"update_stoppage": Rules.update_stoppage(sim)
			"process_infractions": Rules.process_infractions(sim)
			"start_stoppage": Rules.start_stoppage(sim, a0)
			"penalty_box_update": Rules.penalty_box_update(sim)
			"penalty_timers": Rules.penalty_timers(sim, sim.teams[a0])
			"penalty_expired": Rules.penalty_expired(sim, sim.teams[a0], a1)
			"release_from_box": Rules.release_from_box(sim, sim.teams[a0], a1)
			"goal_ends_penalty": Rules.goal_ends_penalty(sim, a0)
			"update_power_play": Rules.update_power_play(sim)
			"count_penalized": Rules.count_penalized(sim)
			"penalty_time_left": ret = Rules.penalty_time_left(sim)
			"queue_infraction": Rules.queue_infraction(sim, sim.entities[a0], a1)
			"maybe_queue_infraction": Rules.maybe_queue_infraction(sim, sim.entities[a0], a1)
			"ref_announce": Rules.ref_announce(sim, a0)
			"update_line_timers": Rules.update_line_timers(sim)
			"sim_game_state": Rules.sim_game_state(sim)
			"game_clock_tick": Rules.game_clock_tick(sim)
			"time_announcements": Lines.time_announcements(sim)
			"period_strategy_init": Lines.period_strategy_init(sim)
			"clear_infractions": Rules.clear_infractions(sim)
			"score_goal": Rules.score_goal(sim, sim.entities[a0])
			"goal_disallowed_check": ret = 1 if Rules.goal_disallowed_check(sim) else 0
			"setup_faceoff": Rules.setup_faceoff(sim)
			"begin_penalty_shot": Rules.begin_penalty_shot(sim)
			"start_penalty_shot": Rules.start_penalty_shot(sim)
			"end_penalty_shot": Rules.end_penalty_shot(sim)
			"breakaway_foul": ret = 1 if Rules.breakaway_foul(sim, sim.entities[a0]) else 0
			"injury_check": ret = 1 if Rules.injury_check(sim, sim.entities[a0]) else 0
			"update_effects": Rules.update_effects(sim)
			"goal_milestone_check": Rules.goal_milestone_check(sim)
			"league_highlight_game":
				# the scene set up (compared at the original's frame loop), the loop ended with the
				# highlight's score, the match back
				var hl := Highlight.begin(sim, [sim.teams[0].info, sim.teams[1].info], [a0, a1], a2)
				var m: Dictionary = c["mid"]
				for d in _ai_world_diff(sim, {"before": c["before"], "after": m["after"], "world_after": m["world_after"],
						"calls": m["calls"]}, base):
					pre_diff.append("at the loop: " + d)
				var mo: Dictionary = m["order"]
				if str(Array(sim.draw_list)) != str(_ints(mo["list"])):
					pre_diff.append("at the loop: draw order %s (original %s)" % [str(Array(sim.draw_list)), str(mo["list"])])
				sim.teams[0].goals = int(m["goals"][0])
				sim.teams[1].goals = int(m["goals"][1])
				var hl_goals := Highlight.end(sim, hl)
				var la_: Dictionary = c["lines_after"]
				if str(hl_goals) != str(_ints(la_["goals"])):
					pre_diff.append("goals %s (original %s)" % [str(hl_goals), str(la_["goals"])])
				if sim.period_num != int(la_["period_num"]):
					pre_diff.append("period_num %d (original %d)" % [sim.period_num, int(la_["period_num"])])
			"ai_puck_faceoff": AIFaceoff.puck_faceoff(sim, sim.puck)
			"ai_puck_faceoff2": AIFaceoff.puck_faceoff2(sim, sim.puck)
			"end_of_period": Rules.end_of_period(sim)
			"put_player_on_ice": sim.put_player_on_ice(sim.entities[a0], a1)
			"record_penalty": Rules.record_penalty(sim, a0, a1, a2, args[3], args[4], args[5], args[6])
			"announce_goal": InfoPanel.announce_goal(sim, a0, a1, a2, args[3])
			"pick_player_for_position": Lines.pick_player_for_position(sim, a0, a1)
			"count_dressed_players": Lines.count_dressed_players(sim, a0)
			"choose_lineup_player": ret = Lines.choose_lineup_player(sim, a0, a1)
			"lineup_player_ok": ret = 1 if Lines.lineup_player_ok(sim, a0, a1, a2) else 0
			"lineup_set_goalies": Lines.lineup_set_goalies(sim, a0, a1, a2)
			"lineup_set_backup": Lines.lineup_set_backup(sim, a0, a1)
			"injure_player": PuckLogic.injure_player(sim, sim.entities[a0])
			"period_cleanup": MatchSetup.period_cleanup(sim)
			"reset_game_state": MatchSetup.reset_game_state(sim)
			"init_match": MatchSetup.init_match(sim)
			"setup_demo_faceoff": MatchSetup.setup_demo_faceoff(sim)
			"three_stars_sequence":
				Ceremonies.begin_three_stars(sim)
				if sim.stars_running:
					Ceremonies.end_three_stars(sim)
			"sim_steps":
				sim.buttons_prev[0] = int(c["globals"].get("buttons_prev0", 0))
				sim.buttons_prev[1] = int(c["globals"].get("buttons_prev1", 0))
				# (tools/nhl/golden_trace.py: the original's record of one entity after every step
				# of some runs, compared step by step to find where a long run departs)
				var trace: Array = []
				var trace_group := OS.get_environment("RUNS_TRACE_GROUP")
				if OS.get_environment("RUNS_TRACE") != "" and group == (trace_group if trace_group != "" else "runs"):
					var tf := FileAccess.open(OS.get_environment("RUNS_TRACE"), FileAccess.READ)
					var tj = JSON.parse_string(tf.get_as_text()) if tf != null else {}
					if tj is Dictionary and tj.has(str(index)):
						trace = tj[str(index)]
				var step_i := 0
				for st: Array in c["controls"]:
					sim.run_sim_step(int(st[0]), int(st[1]))
					sim.replay.record(sim)
					if step_i < trace.size():
						var want: Dictionary = trace[step_i]
						var slot := int(OS.get_environment("RUNS_TRACE_SLOT"))
						var got := _entity_get(sim.entities[slot])
						var bad := []
						for k in want:
							if got.has(k) and int(got[k]) != int(want[k]) and k != "heading" and not (k == "next_line" and slot == Entity.Slot.PUCK):
								bad.append("%s %d/%d" % [k, int(got[k]), int(want[k])])
						if sim.seed != int(want["seed"]):
							bad.append("seed")
						if sim.puck_carrier != int(want["carrier"]):
							bad.append("carrier %d/%d" % [sim.puck_carrier, int(want["carrier"])])
						if want.has("users") and str([sim.user1_slot, sim.user2_slot]) != str(_ints(want["users"])):
							bad.append("users %s/%s" % [str([sim.user1_slot, sim.user2_slot]), str(want["users"])])
						if not bad.is_empty():
							print("TRACE case %d step %d: %s" % [index, step_i, ", ".join(bad)])
							trace = []
					step_i += 1
		var diff := _ai_world_diff(sim, c, base)
		diff.append_array(pre_diff)
		var la: Dictionary = c["lines_after"]
		if la.has("infq"):
			if str(Array(sim.infq)) != str(_ints(la["infq"])):
				diff.append("queue %s (original %s)" % [str(Array(sim.infq.slice(0, 10))), str(la["infq"].slice(0, 10))])
			if str(sim.panel_text[4]) != str(la["panel4"]):
				diff.append("panel line 5 '%s' (original '%s')" % [sim.panel_text[4], la["panel4"]])
		if ret != null:
			var want := int(la["ret"])
			if name == "penalty_time_left" or name == "choose_lineup_player":
				want = Entity.to_s16(want)
				ret = Entity.to_s16(int(ret))
			elif name != "line_avg_energy":
				want = 1 if (want & 0xffff) != 0 else 0
			if int(ret) != want:
				diff.append("returns %d (original %d)" % [int(ret), want])
		for t in (2 if la.has("pos_lists") else 0):
			for k in 11:
				if str(Array(sim.teams[t].pos_lists[k])) != str(_ints(la["pos_lists"][t][k])):
					diff.append("team %d list %d %s (original %s)" % [t, k, str(sim.teams[t].pos_lists[k]), str(la["pos_lists"][t][k])])
			for i in 3:
				if sim.teams[t].goalie_menu[i] != int(la["menu"][t * 3 + i]):
					diff.append("team %d goalie menu %s (original %s)" % [t, str(sim.teams[t].goalie_menu), str(la["menu"])])
					break
		if la.has("req"):
			var got_req := []
			for i in 6:
				got_req.append(Entity.to_s8(sim.req_roster[i]))
			for i in 6:
				got_req.append(Entity.to_s8(sim.req_slot[i]))
			if str(got_req) != str(_ints(la["req"])):
				diff.append("lineup request %s (original %s)" % [str(got_req), str(la["req"])])
		if la.has("stats"):
			var got_stats := _goal_stats_get(sim)
			if str(got_stats) != str(la["stats"]):
				for t in 2:
					for r in 25:
						if str(got_stats[t][r]) != str(la["stats"][t][r]):
							diff.append("team %d player %d stats %s (original %s)" % [t, r, str(got_stats[t][r]), str(la["stats"][t][r])])
					for g in 3:
						if str(got_stats[2 + t][g]) != str(la["stats"][2 + t][g]):
							diff.append("team %d goalie %d stats %s (original %s)" % [t, g, str(got_stats[2 + t][g]), str(la["stats"][2 + t][g])])
		if la.has("crowd"):
			var got_crowd := _crowd_get(sim)
			if str(got_crowd) != str(la["crowd"]):
				for i in 20:
					if str(got_crowd[0][i]) != str(la["crowd"][0][i]):
						diff.append("crowd figure %d %s (original %s)" % [i, str(got_crowd[0][i]), str(la["crowd"][0][i])])
				if str(got_crowd[1]) != str(la["crowd"][1]):
					diff.append("crowd spots %s (original %s)" % [str(got_crowd[1]), str(la["crowd"][1])])
		if la.has("replay"):
			var want_r: Dictionary = la["replay"]
			var got_r := _replay_get(sim)
			for k in got_r:
				if str(got_r[k]) != str(want_r[k]):
					diff.append("replay %s %s (original %s)" % [k, str(got_r[k]), str(want_r[k])])
		if la.has("line_tables"):
			for t in 2:
				var lt := Lines.line_table(sim.teams[t]).slice(0, 0x30)
				if str(Array(lt)) != str(_ints(la["line_tables"][t])):
					diff.append("team %d line table %s (original %s)" % [t, str(Array(lt)), str(la["line_tables"][t])])
		if la.has("counts"):
			var got_counts := [sim.lineup_forwards, sim.lineup_defence, sim.lineup_dressed]
			if str(got_counts) != str(_ints(la["counts"])):
				diff.append("lineup counts %s (original %s)" % [str(got_counts), str(la["counts"])])
			if name == "count_dressed_players" and str(Array(sim.lineup_in_table)) != str(_ints(la["in_table"])):
				diff.append("in the line table %s (original %s)" % [str(sim.lineup_in_table), str(la["in_table"])])
		if la.has("period_num") and sim.period_num != int(la["period_num"]):
			diff.append("period_num %d (original %d)" % [sim.period_num, int(la["period_num"])])
		if la.has("energies"):
			for t in 2:
				if str(Array(sim.teams[t].energy)) != str(_ints(la["energies"][t])):
					diff.append("team %d energies %s (original %s)" % [t, str(sim.teams[t].energy), str(la["energies"][t])])
		if la.has("order"):
			var od: Dictionary = la["order"]
			if str(Array(sim.draw_list)) != str(_ints(od["list"])) or str(Array(sim.draw_pos)) != str(_ints(od["pos"])) \
					or str(Array(sim.draw_keys)) != str(_ints(od["keys"])):
				diff.append("draw order %s (original %s)" % [str(sim.draw_list), str(od["list"])])
		if group == "periods":
			for i in 17:
				var e: Entity = sim.entities[i]
				var pa: Dictionary = c["after"].get(str(i), {})
				var pb: Dictionary = _full(base[i], c["before"].get(str(i), {}))
				var want_prev: Array = pa.get("prev", pb["prev"])
				if [e.prev_x, e.prev_y, e.prev_z] != _ints(want_prev):
					diff.append("%d: prev %s (original %s)" % [i, str([e.prev_x, e.prev_y, e.prev_z]), str(want_prev)])
		if la.has("scratch_ac") and (sim.scratch_ac & 0xffff) != (int(la["scratch_ac"]) & 0xffff):
			diff.append("scratch e03ac %x (original %x)" % [sim.scratch_ac & 0xffff, int(la["scratch_ac"]) & 0xffff])
		if la.has("scratch"):
			var sc: Array = la["scratch"]
			if Sim._s16(sim.scratch_a) != int(sc[0]) or Sim._s16(sim.scratch_b) != int(sc[1]):
				diff.append("scratch %d %d (original %s)" % [Sim._s16(sim.scratch_a), Sim._s16(sim.scratch_b), str(sc)])
		if c.has("scen"):
			name = str(c["scen"])
		if not per.has(name):
			per[name] = [0, 0]
		if diff.is_empty():
			ok += 1
			per[name][0] += 1
		else:
			per[name][1] += 1
			if only != "" and name != only:
				failures += 1
			elif shown < 10:
				shown += 1
				fail("%s %s %s%s: %s" % [group, name, str(args), " (case %d)" % index if only != "" else "", ", ".join(diff.slice(0, 8))])
	var parts := []
	for n in per:
		parts.append("%s %d/%d" % [n, per[n][0], per[n][0] + per[n][1]])
	return "%s %d / %d (%s)" % [group, ok, cases.size(), ", ".join(parts)]

## the player statistics of both teams (team +0xe6: 25 x goals, assists, penalty minutes, plus /
## minus, power play, short handed and empty net goals, shots) and the goalies' (+0xea: 3 x time,
## shots, goals against), as golden.py goals_cases records them: [home, away, home goalies, away goalies]
static func _goal_stats_set(sim: Sim, st: Array) -> void:
	for t in 2:
		for r in 25:
			sim.teams[t].player_stats[r] = PackedInt32Array(_ints(st[t][r]))
		for g in 3:
			sim.teams[t].goalie_stats[g] = PackedInt32Array(_ints(st[2 + t][g]))

static func _goal_stats_get(sim: Sim) -> Array:
	var out := [[], [], [], []]
	for t in 2:
		for r in 25:
			out[t].append(Array(sim.teams[t].player_stats[r]))
		for g in 3:
			out[2 + t].append(Array(sim.teams[t].goalie_stats[g]))
	return out

## a roster of placeholder players with their faceoff ratings (byte 0x13 of `player_ratings`, all
## faceoff_resolve reads) and three goalies
static func _ratings_info(ratings: Array) -> Database.TeamInfo:
	var info := Database.TeamInfo.new()
	for i in 25:
		var p := Database.Player.new()
		p.ratings = PackedByteArray()
		p.ratings.resize(0x14)
		p.ratings[0x13] = int(ratings[i])
		p.roster_idx = i
		info.skaters.append(p)
	for i in 3:
		var p := Database.Player.new()
		p.goalie = true
		p.ratings = PackedByteArray()
		p.ratings.resize(0x10)
		p.roster_idx = 25 + i
		info.goalies.append(p)
	return info

## the players of a team as golden.py dress_cases writes them: numbers (the roster records' byte
## 5), the skaters' 0x14 rating bytes, the goalies' 0x10, the team factors (TEAMS.DB +0x2dc)
static func _dress_info(d: Dictionary, t: int) -> Database.TeamInfo:
	var info := Database.TeamInfo.new()
	for i in 25:
		var p := Database.Player.new()
		p.number = int(d["numbers"][t][i])
		p.ratings = PackedByteArray(_ints(d["ratings"][t][i]))
		p.roster_idx = i
		info.skaters.append(p)
	for i in 3:
		var p := Database.Player.new()
		p.goalie = true
		p.number = int(d["numbers"][t][25 + i])
		p.ratings = PackedByteArray(_ints(d["goalie_ratings"][t][i]))
		p.roster_idx = 25 + i
		info.goalies.append(p)
	info.factors = PackedByteArray(_ints(d["factors"][t]))
	return info

## a roster of placeholder players with all their rating bytes (player_ratings) and three goalies
static func _full_ratings_info(ratings: Array) -> Database.TeamInfo:
	var info := _ratings_info([0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0])
	for i in 25:
		info.skaters[i].ratings = PackedByteArray(_ints(ratings[i]))
	return info

## the crowd figures (crowd_figures: 20 x [spot, timer, counter, frame, x, y, sequence, count]) and
## the spots in use (the bits of crowd_spots_busy, 9 words)
static func _crowd_set(sim: Sim, cr: Array) -> void:
	if sim.crowd.size() != Crowd.RECORDS:
		sim.crowd = []
		for i in Crowd.RECORDS:
			sim.crowd.append(Crowd.Record.new())
		sim.crowd_busy = PackedByteArray()
		sim.crowd_busy.resize(0xab)
	for i in Crowd.RECORDS:
		var f: Array = cr[0][i]
		var r: Crowd.Record = sim.crowd[i]
		r.id = int(f[0])
		r.timer = int(f[1])
		r.counter = int(f[2])
		r.frame = int(f[3])
		r.x = int(f[4])
		r.y = int(f[5])
		r.seq = int(f[6])
		r.count = int(f[7])
	for id in 0xab:
		sim.crowd_busy[id] = (int(cr[1][id >> 4]) >> (id & 15)) & 1

static func _crowd_get(sim: Sim) -> Array:
	var recs := []
	for i in Crowd.RECORDS:
		var r: Crowd.Record = sim.crowd[i]
		recs.append([r.id, r.timer, r.counter, r.frame, r.x, r.y, r.seq, r.count])
	var bits := []
	for w in 11:
		var v := 0
		for b in 16:
			if w * 16 + b < 0xab and sim.crowd_busy[w * 16 + b] != 0:
				v |= 1 << b
		bits.append(v)
	return [recs, bits]

## update_camera against the original (golden.py camera_cases)
func _camera_golden(cases: Array) -> int:
	var ok := 0
	var shown := 0
	var sim := Sim.new()
	for c: Dictionary in cases:
		var cam: Array = c["cam"]
		var g: Dictionary = c["g"]
		sim.camera_x = int(cam[0])
		sim.camera_y = int(cam[1])
		sim.camera_target_x = int(cam[2])
		sim.camera_target_y = int(cam[3])
		sim.camera_offset_y = int(cam[4])
		var gf := int(g["game_flags"])
		sim.play_stopped = (gf & 1) != 0
		sim.stoppage_countdown = (gf & 4) != 0
		sim.intermission_camera = (gf & 0x80) != 0
		sim.stoppage_timer = int(g["stoppage_timer"])
		sim.ref_phase = int(g["ref_phase"])
		sim.clock_seconds = int(g["clock"][0])
		sim.clock_sub = int(g["clock"][1])
		sim.action_hold_camera = (int(g["action_flags"]) & 0x40) != 0
		sim.faceoff_x = int(g["faceoff"][0])
		sim.faceoff_y = int(g["faceoff"][1])
		sim.puck_carrier = int(c["carrier"])
		var sc: Array = c["scratch"]
		sim.scratch_a = Sim._s16(int(sc[0]))
		sim.scratch_b = Sim._s16(int(sc[1]))
		sim.scratch_ac = int(sc[2])
		var ents: Dictionary = c["ents"]
		for k in ents:
			var f: Dictionary = ents[k]
			var e: Entity = sim.entities[int(k)]
			e.x = int(f["x"])
			e.y = int(f["y"])
			e.vy = int(f["vy"])
			e.flags = int(f["flags"])
			e.target_x = int(f["target_x"])
			e.target_y = int(f["target_y"])
			if f.has("state"):
				e.state_sp = 0
				e.state_stack[0] = int(f["state"])
		sim.update_camera()
		var got := [sim.camera_x, sim.camera_y, sim.camera_target_x, sim.camera_target_y, sim.camera_offset_y,
			Sim._s16(sim.scratch_a), Sim._s16(sim.scratch_b), Sim._s16(sim.scratch_ac & 0xffff)]
		if str(got) == str(_ints(c["after"])):
			ok += 1
		elif shown < 5:
			shown += 1
			fail("update_camera %s: %s (original %s)" % [str(g), str(got), str(c["after"])])
	return ok

static func _full(base_rec: Dictionary, part: Dictionary) -> Dictionary:
	var f := base_rec.duplicate()
	f.merge(part, true)
	return f

## the names of a golden world's team: its players' and its record's of a team of the databases
## ("db_team"); the season records (the career's and the season's goals and points before the
## game) and the goals and assists of the game so far
static func _team_names_set(team: Team, f: Dictionary) -> void:
	var info: Database.TeamInfo = null
	if f.has("db_team") and names_db != null:
		var k := int(f["db_team"])
		if not names_teams.has(k):
			names_teams[k] = names_db.load_team(k)
		info = names_teams[k]
	team.title_abbrev = info.abbrev if info != null else ""
	team.title_name = info.name if info != null else ""
	for r in 28:
		var p: Database.Player = info.player(r) if info != null else null
		team.first_names[r] = p.first if p != null else ""
		team.last_names[r] = p.last if p != null else ""
	for k in ["career_goals", "career_points", "season_goals", "season_points"]:
		var src: Array = f.get(k, [])
		var dst: PackedInt32Array = team.get(k)
		for r in 25:
			dst[r] = int(src[r]) if r < src.size() else 0
		team.set(k, dst)
	if f.has("game_goals"):
		for r in 25:
			team.player_stats[r][Team.ST_GOALS] = int(f["game_goals"][r])
			team.player_stats[r][Team.ST_ASSISTS] = int(f["game_assists"][r])

static func _ai_world_set(sim: Sim, c: Dictionary, base: Array) -> void:
	sim.panel_text = ["", "", "", "", ""]
	var befores: Dictionary = c["before"]
	for i in 17:
		var f := _full(base[i], befores.get(str(i), {}))
		var e: Entity = sim.entities[i]
		_entity_set(e, f)
		e.prev_x = int(f["prev"][0])
		e.prev_y = int(f["prev"][1])
		e.prev_z = int(f["prev"][2])
	var g: Dictionary = c["globals"]
	var gf := int(g["game_flags"])
	sim.play_stopped = (gf & 1) != 0
	sim.ends_switched = (gf & 2) != 0
	sim.stoppage_countdown = (gf & 4) != 0
	sim.delayed_call = (gf & 8) != 0
	sim.no_stats = (gf & 0x10) != 0
	sim.game_over = (gf & 0x40) != 0
	sim.intermission_camera = (gf & 0x80) != 0
	var sf := int(g["stop_flags"])
	sim.faceoff_pending = (sf & 1) != 0
	sim.whistle_ready = (sf & 4) != 0
	sim.shot_in_flight = (sf & 0x10) != 0
	sim.power_play = (sf & 0x20) != 0
	sim.power_play_team = 1 if (sf & 0x40) else 0
	sim.offside_warning = (sf & 0x80) != 0
	sim.misc_first_touch = (int(g["misc_flags"]) & 0x10) != 0
	sim.half_announce = (int(g["misc_flags"]) & 0x80) != 0
	sim.second_tick = (int(g["misc_flags"]) & 0x40) != 0
	var opt := int(g["option_flags"])
	sim.opt_penalties = (opt & 1) != 0
	sim.opt_offsides = (opt & 2) != 0
	sim.opt_line_changes = (opt & 4) != 0
	sim.opt_two_line_pass = (opt & 8) != 0
	sim.opt_injuries = (opt & 0x10) != 0
	sim.settings2 = int(g["settings2"])
	sim.action_pass = (int(g["action_flags"]) & 4) != 0
	sim.action_shot = (int(g["action_flags"]) & 8) != 0
	sim.action_hold_camera = (int(g["action_flags"]) & 0x40) != 0
	sim.action_replay = (int(g["action_flags"]) & 0x80) != 0
	# a recorded world starts with no drop-pass travel latched (test isolation,
	# like a_hold below: the latch is written by the B-press arm inside a live
	# hold, which a single replayed step never passes through)
	sim.drop_arm_vy = 0
	# likewise no travel evidence: the arm position starts at the carrier, so a
	# facing that happens to oppose can never qualify without live movement
	if sim.puck_carrier >= 0 and sim.puck_carrier < 17:
		sim.drop_arm_yi = sim.entities[sim.puck_carrier].yi
	else:
		sim.drop_arm_yi = sim.puck.yi
	# and no drop flight in progress: a recorded world starts unlaunched, so no
	# slot may be excluded from its pickup (same isolation rationale)
	sim.drop_exclude = -1
	sim.replay.wrapped = (int(g["action_flags"]) & 0x10) != 0
	if g.has("team_ids"):
		sim.team_ids = _ints(g["team_ids"])
	if g.has("hud"):
		_hud_set(sim, g["hud"])
	sim.last_sfx = int(g.get("last_sfx", -1))
	sim.one_minute_said = int(g.get("one_minute_said", 0)) != 0
	sim.user1_slot = int(g["user1_slot"])
	sim.user2_slot = int(g["user2_slot"])
	sim.user1_team = int(g["user1_team"])
	sim.user2_team = int(g["user2_team"])
	sim.last_touch_slot = int(g["last_touch_slot"])
	sim.last_touch_y = int(g["last_touch_y"])
	sim.last_touch_x = int(g["last_touch_x"])
	sim.last_passer = int(g["last_passer"])
	sim.last_shooter = int(g["last_shooter"])
	sim.pending_dir = int(g["pending_dir"])
	sim.shot_power = int(g["shot_power"])
	sim.pass_target = int(g["pass_target"])
	sim.crowd_noise = int(g["crowd"])
	sim.excitement = int(g["excitement"])
	sim.breakaway = int(g["breakaway"]) != 0
	sim.defenders_ahead = int(g["defenders_ahead"])
	sim.one_timer = int(g["one_timer"]) != 0
	sim.penalty_shot_slot = int(g["penalty_shot_slot"])
	sim.penalty_shot = int(g["penalty_shot_active"]) != 0
	sim.penalty_shot_setup = int(g["penalty_shot_setup"]) != 0
	sim.penalty_shot_phase = int(g["penalty_shot_phase"])
	sim.penalty_shot_team = int(g["penalty_shot_team"])
	sim.icing_flags = int(g["icing_flags"])
	sim.icing_shooter = int(g["icing_shooter"])
	sim.goal_prediction[0][0] = int(g["pred0_x"])
	sim.goal_prediction[0][1] = int(g["pred0_steps"])
	sim.goal_prediction[1][0] = int(g["pred1_x"])
	sim.goal_prediction[1][1] = int(g["pred1_steps"])
	sim.period = int(g["period"])
	sim.clock_seconds = int(g["clock_seconds"])
	sim.clock_sub = int(g["clock_sub"])
	sim.whistle_timer = int(g["whistle_timer"])
	sim.camera_target_x = int(g["camera_target_x"])
	sim.camera_target_y = int(g["camera_target_y"])
	sim.last_impact = int(g["last_impact"])
	sim.crowd_toggle = int(g["crowd_hit_toggle"]) != 0
	sim.ref_hits = int(g["ref_hits"])
	sim.box_count = [int(g["box_home"]), int(g["box_away"])]
	sim.goalie_pass_mode = int(g["goalie_pass_mode"])
	sim.breakaway_lane_x = int(g.get("breakaway_lane_x", 0))
	sim.breakaway_target_y = int(g.get("breakaway_target_y", 0))
	sim.breakaway_trigger_y = int(g.get("breakaway_trigger_y", 0))
	sim.breakaway_waypoint = int(g.get("breakaway_waypoint", 0))
	sim.breakaway_lane_side = int(g.get("breakaway_lane_side", 0))
	sim.breakaway_heading = int(g.get("breakaway_heading", 0))
	sim.faceoff_x = int(g.get("faceoff_x", 0))
	sim.faceoff_y = int(g.get("faceoff_y", 0))
	sim.faceoff_ready = [int(g.get("faceoff_ready0", 0)), int(g.get("faceoff_ready1", 0))]
	sim.penalty_shot_away = int(g.get("penalty_shot_timer", 0))
	sim.injury_stoppage = int(g.get("injury_stoppage", 0)) != 0
	sim.clip = int(g.get("clip", -1))
	sim.ref_phase = int(g.get("ref_phase", -1))
	sim.speech_busy = int(g.get("speech_busy", 0)) != 0
	sim.ref_infraction = int(g.get("ref_infraction", 0))
	sim.ref_infraction_slot = int(g.get("ref_infraction_slot", -1))
	sim.panel = int(g.get("panel", -1))
	sim.demo = int(g.get("demo", 0)) != 0
	var mode := int(g.get("session_mode", 0))
	var gate := int(g.get("milestone_gate", 0))
	for i in 4:
		sim.milestone_gate[i] = (gate >> (8 * i)) & 0xff
	sim.league_game = mode != 0
	sim.series_mode = mode == 1
	sim.sound_device = int(g.get("sound_card", 8))
	sim.sound_enabled = int(g.get("sound_enabled", 1)) != 0
	sim.announce_time = int(g.get("announce_time", -1))
	if g.has("period_length"):
		sim.period_length = int(g["period_length"])
	sim.opt_sound = (int(g["option_flags"]) & 0x80) != 0
	sim.deferred = int(g.get("deferred", 0)) != 0
	sim.infraction_events = int(g.get("infraction_events", 0))
	sim.save_clip_shown = int(g.get("save_clip_shown", 0)) != 0
	sim.period_over = Entity.to_s16(int(g.get("period_over", 0)))
	sim.period_num = int(c.get("period_num", sim.period + 1))
	if int(g.get("goal_call", 0xff)) == 1:
		var gc := []
		for k in ["goal_team", "goal_scorer", "goal_a1", "goal_a2"]:
			gc.append(Entity.to_s8(int(g[k])))
		sim.goal_call = gc
	else:
		sim.goal_call = []
	Rules.clear_infractions(sim)
	if int(g.get("infraction0", 0)) != 0:
		Rules.inf_set(sim, 0, int(g["infraction0"]), 0)
	sim.message = int(g.get("message", -1))
	sim.message_timer = int(g.get("message_timer", 0))
	for t in 2:
		sim.lc_show[t] = int(g.get("lc_show%d" % t, 0))
		sim.lc_blink[t] = int(g.get("lc_blink%d" % t, 0))
		sim.lc_place[t] = int(g.get("lc_place%d" % t, 0))
		sim.lc_line[t] = int(g.get("lc_line%d" % t, 0))
		sim.lc_timer[t] = int(g.get("lc_timer%d" % t, 0))
		sim.line_hotkey_req[t] = int(g.get("hotkey%d" % t, 0))
		sim.line_hotkey[t] = int(g.get("hotkey_line%d" % t, 0))
		sim.controller_type[t] = int(g.get("controller%d" % t, 8))
		sim.faceoff_dir[t] = int(g.get("faceoff_dir%d" % t, -1))
	sim.controls_blocked = int(g.get("controls_blocked", 0)) != 0
	sim.skip_wait = int(g.get("skip_wait", 0)) != 0
	if g.has("stoppage_timer"):
		sim.stoppage_timer = int(g["stoppage_timer"])
		sim.announce_timer = int(g["announce_timer"])
		sim.penalty_box_mode = int(g["penalty_box_mode"]) != 0
		sim.second_timer = int(g["second_timer"])
		sim.tick24 = int(g["tick24"])
		sim.tick_toggle = int(g["tick_toggle"])
		sim.excitement_peak = int(g["excitement_peak"])
		sim.excitement_sum = int(g["excitement_sum"])
		sim.excitement_samples = int(g["excitement_samples"])
		sim.lc_bar[0] = int(g["lc_bar0"])
		sim.lc_bar[1] = int(g["lc_bar1"])
		sim.penalty_shot_clock = int(g["penalty_shot_clock"])
	sim.goal_flags = int(g.get("goal_flags", 1))
	sim.puck_in_net = int(g.get("puck_in_net", 0)) != 0
	sim.penalty_shot_roster = int(g.get("penalty_shot_roster", -1))
	sim.penalty_shot_spot = Vector2i(int(g.get("penalty_shot_spot_x", 0)), int(g.get("penalty_shot_spot_y", 0)))
	sim.series_announce = int(g.get("series_announce", 0)) != 0
	sim.cup_final = int(c.get("cup", 0)) != 0
	sim.camera_x = int(g.get("camera_x", 0))
	sim.camera_y = int(g.get("camera_y", 0))
	sim.camera_offset_y = int(g.get("camera_lead", 0))
	sim.faceoff_digit = int(g.get("faceoff_digit", 7))
	sim.faceoff_side = [int(g.get("faceoff_side0", 0x8800)) & 0xffff, int(g.get("faceoff_side1", 0xa000)) & 0xffff]
	sim.fade_in = int(g.get("fade_in", 0))
	sim.clip_frame = int(g.get("clip_frame", -1))
	sim.clip_time = int(g.get("clip_time", 0))
	sim.last_penalty_team = int(g.get("last_penalty_team", -1))
	sim.clip_pos = int(g.get("clip_pos", 0))
	if g.has("events"):
		var ev: Dictionary = g["events"]
		sim.event_rec = PackedByteArray(_ints(ev["rec"]))
		var buf: Array = _ints(ev["buf"])
		for i in 8:
			sim.events[i] = PackedByteArray(buf.slice(i * 11, i * 11 + 11))
		sim.event_count = int(ev["count"])
	sim.scorer_jumps = int(g.get("scorer_jumps", 0))
	sim.sequence_steps = int(g.get("sequence_steps", 0))
	sim.match_over = int(g.get("match_over", 0)) != 0
	if g.has("star0_team"):
		sim.stars = []
		for k in 3:
			sim.stars.append([int(g["star%d_team" % k]), int(g["star%d_roster" % k])])
	if c.has("infq"):
		var q: Array = c["infq"]
		for i in 64:
			sim.infq[i] = int(q[i])
	var teams: Array = c["teams"]
	for t in 2:
		var team: Team = sim.teams[t]
		var f: Dictionary = teams[t]
		team.reset_stats()
		_team_set(team, f)
		team.attacks_up = (t == 0) != sim.ends_switched
		team.hits = int(f["hits"])
		team.goals = int(f.get("goals", 0))
		team.goalie_slot = int(f.get("goalie_slot", -1))
		team.one_timer_tries = int(f.get("one_timer_tries", 0))
		team.one_timers = int(f.get("one_timers", 0))
		team.breakaways = int(f["breakaways"])
		team.passes = int(f["passes"])
		team.current_line = int(f["current_line"])
		team.nearest_dist = int(f["nearest_dist"])
		team.nearest_d2 = int(f["nearest_d2"])
		team.nearest_slot = int(f["nearest_slot"])
		team.strategy = int(f["strategy"])
		team.strategy2 = int(f["strategy2"])
		team.flags2 = int(f["flags2"])
		team.mode = int(f["mode"])
		team.energy_threshold = int(f["energy_threshold"])
		team.dpair_counter = int(f.get("dpair", 0))
		team.pp_goals = int(f.get("pp_goals", 0))
		team.power_plays = int(f.get("power_plays", 0))
		team.pp_time = int(f.get("pp_time", 0))
		team.penalty_count = int(f.get("penalty_count", 0))
		team.penalty_minutes = int(f.get("penalty_minutes", 0))
		team.zone_time = int(f.get("zone_time", 0))
		team.one_timer_goals = int(f.get("one_timer_goals", 0))
		team.breakaway_goals = int(f.get("breakaway_goals", 0))
		team.penalty_shots = int(f.get("penalty_shots", 0))
		team.penalty_shot_goals = int(f.get("penalty_shot_goals", 0))
		var bq: Array = f.get("box_queue", [])
		for i in 28:
			team.box_queue[i] = int(bq[i]) if i < bq.size() else -1
		team.line_change_ui = int(c["globals"].get("lc_prompt%d" % t, 0)) != 0
		team.extra_attacker = int(f.get("extra_attacker", -1))
		for i in 28:
			team.entity_of[i] = int(f["entity_of"][i])
			team.roster_status[i] = int(f["roster_status"][i])
			if f.has("energies"):
				team.energy[i] = int(f["energies"][i])
			team.numbers[i] = int(f["numbers"][i]) if f.has("numbers") else 0
		_team_names_set(team, f)
	for i in 12:
		var e: Entity = sim.entities[i]
		e.team = 0 if i < 6 else 1
		e.energy = sim.teams[e.team].energy[e.roster_idx] if e.roster_idx >= 0 and e.roster_idx < 28 else 0x1000
	var order: Dictionary = c["order"]
	for i in 17:
		sim.draw_list[i] = int(order["list"][i])
		sim.draw_pos[i] = int(order["pos"][i])
		sim.draw_keys[i] = int(order["keys"][i])
	sim.puck_carrier = int(c["carrier"])
	sim.seed = int(c["seed"])
	sim.scratch_ac = int(c.get("scratch_ac", 0xffffffff))
	var scratch: Array = c.get("scratch", [0, 0])
	sim.scratch_a = Sim._s16(int(scratch[0]))
	sim.scratch_b = int(scratch[1])
	# a recorded world starts with no A hold in progress (the original's line-change hold
	# timers are not captured); the replayed presses within the case arm it again
	sim.a_hold = [0, 0]
	sim.a_slot = [-1, -1]
	# likewise no drop-pass travel latched (written by the B-press arm live)
	sim.drop_arm_vy = 0
	if sim.puck_carrier >= 0 and sim.puck_carrier < 17:
		sim.drop_arm_yi = sim.entities[sim.puck_carrier].yi
	else:
		sim.drop_arm_yi = sim.puck.yi
	sim.drop_exclude = -1

static func _ai_globals_get(sim: Sim) -> Dictionary:
	return {"game_flags": (1 if sim.play_stopped else 0) | (2 if sim.ends_switched else 0) | (4 if sim.stoppage_countdown else 0)
			| (8 if sim.delayed_call else 0) | (0x10 if sim.no_stats else 0) | (0x40 if sim.game_over else 0)
			| (0x80 if sim.intermission_camera else 0),
		"stop_flags": (1 if sim.faceoff_pending else 0) | (4 if sim.whistle_ready else 0) | (0x10 if sim.shot_in_flight else 0)
			| (0x20 if sim.power_play else 0) | (0x40 if sim.power_play_team == 1 else 0) | (0x80 if sim.offside_warning else 0),
		"misc_flags": (0x10 if sim.misc_first_touch else 0) | (0x80 if sim.half_announce else 0) | (0x40 if sim.second_tick else 0),
		"action_flags": (4 if sim.action_pass else 0) | (8 if sim.action_shot else 0) | (0x40 if sim.action_hold_camera else 0)
			| (0x80 if sim.action_replay else 0) | (0x10 if sim.replay.wrapped else 0),
		"last_sfx": Entity.to_s16(sim.last_sfx), "one_minute_said": 1 if sim.one_minute_said else 0,
		"user1_slot": sim.user1_slot, "user2_slot": sim.user2_slot, "user1_team": sim.user1_team, "user2_team": sim.user2_team,
		"last_touch_slot": sim.last_touch_slot, "last_touch_y": sim.last_touch_y, "last_touch_x": sim.last_touch_x,
		"last_passer": sim.last_passer, "last_shooter": sim.last_shooter, "pending_dir": sim.pending_dir,
		"shot_power": sim.shot_power, "pass_target": sim.pass_target, "crowd": sim.crowd_noise, "excitement": sim.excitement,
		"breakaway": 1 if sim.breakaway else 0, "defenders_ahead": sim.defenders_ahead, "one_timer": 1 if sim.one_timer else 0,
		"penalty_shot_slot": sim.penalty_shot_slot, "penalty_shot_active": 1 if sim.penalty_shot else 0,
		"penalty_shot_setup": 1 if sim.penalty_shot_setup else 0, "penalty_shot_phase": sim.penalty_shot_phase,
		"penalty_shot_team": sim.penalty_shot_team, "icing_flags": sim.icing_flags, "icing_shooter": sim.icing_shooter & 0xff,
		"pred0_x": sim.goal_prediction[0][0], "pred0_steps": sim.goal_prediction[0][1], "pred1_x": sim.goal_prediction[1][0],
		"pred1_steps": sim.goal_prediction[1][1], "period": sim.period, "clock_seconds": sim.clock_seconds,
		"clock_sub": sim.clock_sub, "whistle_timer": sim.whistle_timer, "camera_target_x": sim.camera_target_x,
		"camera_target_y": sim.camera_target_y, "last_impact": sim.last_impact, "crowd_hit_toggle": 1 if sim.crowd_toggle else 0,
		"ref_hits": sim.ref_hits, "box_home": sim.box_count[0], "box_away": sim.box_count[1],
		"goalie_pass_mode": sim.goalie_pass_mode, "breakaway_lane_x": sim.breakaway_lane_x,
		"breakaway_target_y": sim.breakaway_target_y, "breakaway_trigger_y": sim.breakaway_trigger_y,
		"breakaway_waypoint": sim.breakaway_waypoint, "breakaway_lane_side": sim.breakaway_lane_side,
		"breakaway_heading": sim.breakaway_heading, "faceoff_x": sim.faceoff_x, "faceoff_y": sim.faceoff_y,
		"faceoff_ready0": sim.faceoff_ready[0], "faceoff_ready1": sim.faceoff_ready[1],
		"penalty_shot_timer": sim.penalty_shot_away, "injury_stoppage": 1 if sim.injury_stoppage else 0, "clip": sim.clip,
		"ref_phase": Sim._s16(sim.ref_phase & 0xffff), "ref_infraction": sim.ref_infraction,
		"ref_infraction_slot": sim.ref_infraction_slot, "panel": sim.panel, "demo": 1 if sim.demo else 0,
		"session_mode": (1 if sim.series_mode else 2) if sim.league_game else 0,
		"milestone_gate": sim.milestone_gate.decode_u32(0),
		"sound_card": sim.sound_device, "sound_enabled": 1 if sim.sound_enabled else 0, "announce_time": sim.announce_time,
		"period_length": sim.period_length, "deferred": 1 if sim.deferred else 0, "infraction_events": sim.infraction_events,
		"save_clip_shown": 1 if sim.save_clip_shown else 0, "period_over": sim.period_over,
		"goal_call": 0 if sim.goal_call.is_empty() else 1, "infraction0": 0 if Rules.inf_type(sim, 0) == 0 else 1,
		"message": sim.message, "message_timer": sim.message_timer,
		"lc_show0": sim.lc_show[0], "lc_show1": sim.lc_show[1], "lc_blink0": sim.lc_blink[0], "lc_blink1": sim.lc_blink[1],
		"lc_place0": sim.lc_place[0], "lc_place1": sim.lc_place[1], "lc_line0": sim.lc_line[0], "lc_line1": sim.lc_line[1],
		"lc_timer0": sim.lc_timer[0], "lc_timer1": sim.lc_timer[1],
		"lc_prompt0": 1 if sim.teams[0].line_change_ui else 0, "lc_prompt1": 1 if sim.teams[1].line_change_ui else 0,
		"hotkey0": sim.line_hotkey_req[0], "hotkey1": sim.line_hotkey_req[1],
		"hotkey_line0": sim.line_hotkey[0], "hotkey_line1": sim.line_hotkey[1],
		"controls_blocked": 1 if sim.controls_blocked else 0, "skip_wait": 1 if sim.skip_wait else 0,
		"controller0": sim.controller_type[0], "controller1": sim.controller_type[1],
		"faceoff_dir0": sim.faceoff_dir[0], "faceoff_dir1": sim.faceoff_dir[1],
		"stoppage_timer": sim.stoppage_timer, "announce_timer": sim.announce_timer,
		"penalty_box_mode": 1 if sim.penalty_box_mode else 0, "second_timer": sim.second_timer, "tick24": sim.tick24,
		"tick_toggle": sim.tick_toggle, "excitement_peak": sim.excitement_peak, "excitement_sum": sim.excitement_sum,
		"excitement_samples": sim.excitement_samples, "lc_bar0": sim.lc_bar[0], "lc_bar1": sim.lc_bar[1],
		"penalty_shot_clock": sim.penalty_shot_clock, "goal_flags": sim.goal_flags, "puck_in_net": 1 if sim.puck_in_net else 0,
		"penalty_shot_roster": sim.penalty_shot_roster, "penalty_shot_spot_x": sim.penalty_shot_spot.x,
		"penalty_shot_spot_y": sim.penalty_shot_spot.y, "series_announce": 1 if sim.series_announce else 0,
		"camera_x": sim.camera_x, "camera_y": sim.camera_y, "camera_lead": sim.camera_offset_y,
		"faceoff_digit": sim.faceoff_digit, "faceoff_side0": Entity.to_s16(sim.faceoff_side[0]),
		"faceoff_side1": Entity.to_s16(sim.faceoff_side[1]), "fade_in": sim.fade_in, "clip_frame": sim.clip_frame,
		"clip_time": Entity.to_s16(sim.clip_time), "clip_pos": sim.clip_pos, "last_penalty_team": sim.last_penalty_team,
		"scorer_jumps": sim.scorer_jumps, "sequence_steps": sim.sequence_steps, "match_over": 1 if sim.match_over else 0,
		"star0_team": _star(sim, 0, 0), "star0_roster": _star(sim, 0, 1), "star1_team": _star(sim, 1, 0),
		"star1_roster": _star(sim, 1, 1), "star2_team": _star(sim, 2, 0), "star2_roster": _star(sim, 2, 1),
		"buttons_prev0": sim.buttons_prev[0], "buttons_prev1": sim.buttons_prev[1]}

## the scoreboard of a case (tools/nhl/golden.py hud_write): the penalty lists, the "lines" flags,
## the clock
static func _hud_set(sim: Sim, h: Dictionary) -> void:
	for t in 2:
		var l: Array = sim.penalty_lists[t]
		for i in l.size():
			l[i] = int(h["lists"][t][i])
		sim.hud_lines_only[t] = int(h["lines_only"][t]) != 0
	for i in 3:
		sim.hud_clock[i] = int(h["clock"][i])

static func _hud_diff(sim: Sim, h: Dictionary) -> Array:
	var diff := []
	for t in 2:
		if str(sim.penalty_lists[t]) != str(_ints(h["lists"][t])):
			diff.append("team %d penalty list %s (original %s)" % [t, str(sim.penalty_lists[t]), str(h["lists"][t])])
		if (1 if sim.hud_lines_only[t] else 0) != int(h["lines_only"][t]):
			diff.append("team %d scoreboard lines %s (original %d)" % [t, str(sim.hud_lines_only[t]), int(h["lines_only"][t])])
	if str(Array(sim.hud_clock)) != str(_ints(h["clock"])):
		diff.append("scoreboard clock %s (original %s)" % [str(sim.hud_clock), str(h["clock"])])
	return diff

## the scoreboard's routines (ai_hud.json): add_penalty_display, penalty_list_find,
## penalty_lists_reset, draw_clock (its count down and the panels' choice), hud_clock_count_down,
## penalty_clocks_count_down called on random scoreboards
func _hud_golden(cases: Array) -> String:
	var sim := Sim.new()
	var per := {}
	var ok := 0
	var shown := 0
	for c: Dictionary in cases:
		var name: String = c["routine"]
		var a: Array = c["args"]
		_hud_set(sim, c["hud"])
		sim.no_stats = int(c["no_stats"]) != 0
		for t in 2:
			sim.teams[t].line_change_ui = int(c["prompts"][t]) != 0
		sim.hud_hundredths = int(c["frame"])
		sim.hud_frame = 0
		var ret := 0
		match name:
			"add_penalty_display": Scoreboard.add_penalty_display(sim, int(a[0]), int(a[1]), int(a[2]))
			"penalty_list_find": Scoreboard.penalty_list_find(sim, int(a[0]), int(a[1]))
			"penalty_lists_reset": Scoreboard.reset_lists(sim)
			"draw_clock": Scoreboard.draw_clock(sim)
			"hud_clock_count_down": ret = 1 if Scoreboard.clock_count_down(sim, int(a[0])) else 0
			"penalty_clocks_count_down": Scoreboard.penalty_clocks_count_down(sim.penalty_lists[int(a[0])], int(a[1]))
		var want: Dictionary = c["after"]
		var diff := _hud_diff(sim, want)
		if ret != int(want["ret"]):
			diff.append("returns %d (original %d)" % [ret, int(want["ret"])])
		if name == "draw_clock" and (sim.hud_hundredths != int(want["frame"]) or sim.hud_frame != int(want["counted"])):
			diff.append("hundredths %d / %d (original %d / %d)" % [sim.hud_hundredths, sim.hud_frame, int(want["frame"]), int(want["counted"])])
		if not per.has(name):
			per[name] = [0, 0]
		per[name][1] += 1
		if diff.is_empty():
			ok += 1
			per[name][0] += 1
		elif shown < 10:
			shown += 1
			fail("hud %s %s: %s" % [name, str(a), ", ".join(diff.slice(0, 6))])
	var parts := []
	for n in per:
		parts.append("%s %d/%d" % [n, per[n][0], per[n][1]])
	return "hud %d / %d (%s)" % [ok, cases.size(), ", ".join(parts)]

## game_over_check (ai_cup.json): random play-off finals, the score of the game, the session's mode
func _cup_golden(cases: Array) -> String:
	var sim := Sim.new()
	var ok := 0
	var shown := 0
	for c: Dictionary in cases:
		var a: Array = c["args"]
		sim.cup_series = PackedByteArray(_ints(c["series"]))
		sim.series_mode = int(c["mode"]) == 1
		sim.settings2 = int(c["settings2"])
		var ret := 1 if Ceremonies.game_over_check(sim, int(a[0]), int(a[1])) else 0
		var want: Dictionary = c["after"]
		var diff := []
		if ret != int(want["ret"]):
			diff.append("returns %d (original %d)" % [ret, int(want["ret"])])
		if str(Array(sim.cup_series)) != str(_ints(want["series"])):
			diff.append("series %s (original %s)" % [str(sim.cup_series), str(want["series"])])
		if diff.is_empty():
			ok += 1
		elif shown < 10:
			shown += 1
			fail("cup game_over_check %s mode %d series %s: %s" % [str(a), int(c["mode"]), str(c["series"]), ", ".join(diff)])
	return "cup %d / %d" % [ok, cases.size()]

## the replay as tools/nhl/golden.py replay_read records it: the write position, the half step, the
## held sound, a hash of the ring and the frame written last
static func _replay_get(sim: Sim) -> Dictionary:
	var r := sim.replay
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	ctx.update(r.buf)
	var last := (r.write - Replay.FRAME + Replay.SIZE) % Replay.SIZE
	return {"write": r.write, "half": Entity.to_s16(r.half), "held": Entity.to_s16(r.held_sfx),
		"hash": ctx.finish().hex_encode().substr(0, 16), "last": r.buf.slice(last, last + Replay.FRAME).hex_encode()}

static func _star(sim: Sim, k: int, f: int) -> int:
	return int(sim.stars[k][f]) if k < sim.stars.size() else 0

static func _ai_world_diff(sim: Sim, c: Dictionary, base: Array) -> Array:
	var diff := []
	var befores: Dictionary = c["before"]
	var after: Dictionary = c["after"]
	for i in 17:
		var b := _full(base[i], befores.get(str(i), {}))
		for d in _entity_diff(sim.entities[i], after.get(str(i), {}), b):
			diff.append("%d: %s" % [i, d])
	var wa: Dictionary = c["world_after"]
	var got := _ai_globals_get(sim)
	var ga: Dictionary = wa["globals"]
	for k in got:
		var w := int(ga[k])
		match k:
			"game_flags": w &= 0xdf
			"stop_flags": w &= 0xf5
			"misc_flags": w &= 0xd0
			"action_flags": w &= 0xdc
			"goal_call": w = 1 if w == 1 else 0
			"infraction0": w = 1 if w != 0 else 0
			"puck_in_net": w = 1 if w != 0 else 0
		if int(got[k]) != w:
			diff.append("%s %d (original %d)" % [k, int(got[k]), w])
	if wa.has("hud"):
		for d in _hud_diff(sim, wa["hud"]):
			diff.append(d)
	if wa.has("panel"):
		for i in 5:
			if str(sim.panel_text[i]) != str(wa["panel"][i]):
				diff.append("panel line %d '%s' (original '%s')" % [i, sim.panel_text[i], wa["panel"][i]])
	var tas: Array = wa["teams"]
	for t in 2:
		var team: Team = sim.teams[t]
		var want: Dictionary = tas[t]
		var tg := {"hits": team.hits, "breakaways": team.breakaways, "passes": team.passes, "current_line": team.current_line,
			"nearest_dist": team.nearest_dist, "nearest_d2": team.nearest_d2, "nearest_slot": team.nearest_slot, "strategy": team.strategy,
			"strategy2": team.strategy2, "flags2": team.flags2, "mode": team.mode, "energy_threshold": team.energy_threshold,
			"one_timer_tries": team.one_timer_tries, "one_timers": team.one_timers, "goalie_slot": team.goalie_slot,
			"goals": team.goals, "dpair": team.dpair_counter, "extra_attacker": team.extra_attacker,
			"pp_goals": team.pp_goals, "power_plays": team.power_plays, "pp_time": team.pp_time,
			"penalty_count": team.penalty_count, "penalty_minutes": team.penalty_minutes, "zone_time": team.zone_time,
			"one_timer_goals": team.one_timer_goals, "breakaway_goals": team.breakaway_goals, "penalty_shots": team.penalty_shots,
			"penalty_shot_goals": team.penalty_shot_goals}
		for k in tg:
			if int(tg[k]) != int(want[k]):
				diff.append("team %d %s %d (original %d)" % [t, k, int(tg[k]), int(want[k])])
		var w2 := want.duplicate()
		w2["player_shots"] = []
		w2["goalie_shots"] = []
		for d in _team_diff(team, w2, false):
			diff.append("team %d %s" % [t, d])
		for i in 28:
			if team.entity_of[i] != int(want["entity_of"][i]):
				diff.append("team %d entity_of[%d] %d (original %d)" % [t, i, team.entity_of[i], int(want["entity_of"][i])])
				break
		if want.has("box_queue"):
			for i in 28:
				if team.box_queue[i] != int(want["box_queue"][i]):
					diff.append("team %d box queue %s (original %s)" % [t, str(team.box_queue), str(want["box_queue"])])
					break
		for i in 28:
			if team.roster_status[i] != int(want["roster_status"][i]):
				diff.append("team %d roster_status[%d] %d (original %d)" % [t, i, team.roster_status[i], int(want["roster_status"][i])])
				break
	if wa.has("events"):
		var ev: Dictionary = wa["events"]
		var buf := PackedByteArray()
		for i in 8:
			var e8: PackedByteArray = sim.events[i]
			buf.append_array(e8 if e8.size() == 11 else PackedByteArray([0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0]))
		if str(Array(sim.event_rec)) != str(_ints(ev["rec"])) or str(Array(buf)) != str(_ints(ev["buf"])) \
				or sim.event_count != int(ev["count"]):
			diff.append("events %s %s %d (original %s %s %d)" % [str(Array(sim.event_rec)), str(Array(buf).slice(0, 22)),
				sim.event_count, str(ev["rec"]), str(ev["buf"].slice(0, 22)), int(ev["count"])])
	if sim.puck_carrier != int(wa["carrier"]):
		diff.append("carrier %d (original %d)" % [sim.puck_carrier, int(wa["carrier"])])
	if str(sim.stub_calls) != str(_ints(c["calls"])):
		diff.append("calls %s (original %s)" % [str(sim.stub_calls), str(c["calls"])])
	if sim.seed != int(wa["seed"]):
		diff.append("seed")
	return diff

## the match physics against the original: approx_distance and direction8; collide_boards (with
## collide_corner, bounce_off_boards, puck_spin) on puck and skater states at the boards
func physics_golden() -> void:
	var need := missing_golden(["physics"])
	if need != "":
		skip_tier2("match physics", need)
		return
	tier2_ran += 1
	var ph := _golden("physics")
	# A present-but-empty or structurally malformed dataset must be a genuine failure, not a
	# silent "0 / 0" pass and not a runtime error on the indexing below. The base world (the
	# entity records every case's "before" is diffed against) is required and non-empty, and
	# every assertion section the code iterates or sizes must be present as an array.
	if ph.is_empty() or not ph.has("base") or not (ph["base"] is Array) or (ph["base"] as Array).is_empty():
		fail("golden physics data malformed or empty (tests/golden/physics.json[.gz] needs a non-empty \"base\" array)")
		return
	for key in ["distance", "boards", "skating", "nets", "contacts", "animation", "pickup", "checks", "update", "shoot", "camera"]:
		if not (ph.get(key) is Array):
			fail("golden physics data malformed (missing or non-array \"%s\" in tests/golden/physics.json[.gz])" % key)
			return
	# the records before a call keep only the fields that differ from the base records
	var base0: Array = ph["base"]
	for key in ph:
		if not (ph[key] is Array) or key == "base" or key == "distance":
			continue
		for c in ph[key]:
			if not (c is Dictionary) or not c.has("before"):
				continue
			var b: Dictionary = c["before"]
			if c.has("slot") and not b.has("0"):
				var full: Dictionary = base0[int(c["slot"])].duplicate()
				full.merge(b, true)
				c["before"] = full
			else:
				for k in b.keys():
					var full: Dictionary = base0[int(k)].duplicate()
					full.merge(b[k], true)
					b[k] = full
	var dbad := 0
	for c: Array in ph["distance"]:
		var d := Sim.approx_distance(int(c[0]), int(c[1]))
		var r := Tables.direction8(int(c[0]), int(c[1]))
		if d != int(c[2]) or r != int(c[3]):
			dbad += 1
			if dbad <= 3:
				fail("distance %s: %d direction %d" % [str(c), d, r])
	var sim := Sim.new()
	var ok := 0
	var bad := 0
	for c: Dictionary in ph["boards"]:
		var e: Entity = sim.entities[int(c["slot"])]
		var before: Dictionary = c["before"]
		_entity_set(e, before)
		e.half_w = int(c["hw"])
		e.half_h = int(c["hh"])
		e.prev_x = int(c["prev_x"])
		e.prev_y = int(c["prev_y"])
		e.prev_z = e.z
		sim.puck_carrier = int(c["carrier"])
		sim.seed = int(c["seed"])
		sim.sfx_queue.clear()
		sim.play_stopped = false
		sim.collide_boards(e, int(c["px"]), int(c["py"]), e.half_w, e.half_h)
		var diff := _entity_diff(e, c["after"], before)
		var sfx: Array = c["sfx"]
		if sim.sfx_queue.size() != sfx.size() or (sfx.size() > 0 and sim.sfx_queue[0] != int(sfx[0])):
			diff.append("sounds %s (original %s)" % [str(sim.sfx_queue), str(sfx)])
		if sim.seed != int(c["final_seed"]):
			diff.append("seed")
		if diff.is_empty():
			ok += 1
		else:
			bad += 1
			if bad <= 6:
				fail("collide_boards slot %d at %d,%d v %d,%d: %s" % [e.slot, int(c["px"]), int(c["py"]), int(before["vx"]), int(before["vy"]), ", ".join(diff)])
	# apply_skating: turning, accelerating, braking, the goalie's steps, the fatigue
	var sk_ok := 0
	var sk_bad := 0
	for c: Dictionary in ph["skating"]:
		var e: Entity = sim.entities[int(c["slot"])]
		_entity_set(e, c["before"])
		var team: Team = sim.teams[e.team] if e.slot < 12 else null
		if team != null and e.roster_idx >= 0:
			team.energy[e.roster_idx] = int(c["energy"])
		e.energy = int(c["energy"])
		var p: Array = c["puck"]
		sim.puck.x = int(p[0]) << 16
		sim.puck.y = int(p[1]) << 16
		sim.puck.vy = int(p[2])
		sim.puck_carrier = int(c["carrier"])
		var gfl := int(c["game_flags"])
		sim.play_stopped = (gfl & 1) != 0
		sim.delayed_call = (gfl & 8) != 0
		sim.offside_warning = (int(c["stop_flags"]) & 0x80) != 0
		sim.whistle_timer = int(c["whistle"])
		sim.opt_line_changes = (int(c["options"]) & 4) != 0
		sim.seed = int(c["seed"])
		var sc_in: Array = c.get("scratch", [0, 0, 0])
		sim.scratch_a = Sim._s16(int(sc_in[0]))
		sim.scratch_b = Sim._s16(int(sc_in[1]))
		sim.scratch_ac = int(sc_in[2])
		sim.apply_skating(e, int(c["dir"]))
		var diff := _entity_diff(e, c["after"], c["before"])
		if team != null and e.roster_idx >= 0 and e.energy != int(c["energy_after"]):
			diff.append("energy %d (original %d)" % [e.energy, int(c["energy_after"])])
		if c.has("scratch_after"):
			var sca: Array = c["scratch_after"]
			var got_sc := [Sim._s16(sim.scratch_a), Sim._s16(sim.scratch_b), sim.scratch_ac & 0xffffffff]
			if str(got_sc) != str(_ints(sca)):
				diff.append("scratch %s (original %s)" % [str(got_sc), str(sca)])
		if sim.seed != int(c["final_seed"]):
			diff.append("seed")
		if diff.is_empty():
			sk_ok += 1
		else:
			sk_bad += 1
			if sk_bad <= 8:
				fail("apply_skating slot %d line %d dir %d v %d,%d facing %d: %s" % [e.slot, e.line_slot, int(c["dir"]), int(c["before"]["vx"]), int(c["before"]["vy"]), (int(c["before"]["heading"]) >> 16) & 7, ", ".join(diff)])
	sim.play_stopped = false
	sim.delayed_call = false
	sim.offside_warning = false
	sim.whistle_timer = 0
	# at the nets: goals, posts, the roof, the frame, skaters against the frame, nets knocked off
	var n_ok := 0
	var n_bad := 0
	for c: Dictionary in ph["nets"]:
		Rules.reset_nets(sim)
		var e: Entity = sim.entities[int(c["slot"])]
		_entity_set(e, c["before"])
		e.half_w = int(c["hw"])
		e.half_h = int(c["hh"])
		e.prev_x = int(c["prev_x"])
		e.prev_y = int(c["prev_y"])
		e.prev_z = int(c["prev_z"])
		if e.slot != Entity.Slot.PUCK:
			sim.puck.y = int(c["puck_y"]) << 16
		sim.puck_carrier = int(c["carrier"])
		sim.play_stopped = (int(c["game_flags"]) & 1) != 0
		sim.seed = int(c["seed"])
		sim.sfx_queue.clear()
		Rules.clear_infractions(sim)
		sim.penalty_box_mode = false
		sim.puck_in_net = false
		sim.bounced = false
		sim.scored_net = -1
		sim.collide_boards(e, int(c["px"]), int(c["py"]), e.half_w, e.half_h)
		var diff := []
		var goal: Array = c["goal"]
		if not goal.is_empty():
			if sim.scored_net != int(goal[0]):
				diff.append("no goal (the original scores in net %d)" % int(goal[0]))
		else:
			if sim.scored_net >= 0:
				diff.append("a goal in net %d (the original has none)" % sim.scored_net)
			diff.append_array(_entity_diff(e, c["after"], c["before"]))
			var sfx: Array = c["sfx"]
			if sim.sfx_queue.size() != sfx.size() or (sfx.size() > 0 and sim.sfx_queue[0] != int(sfx[0])):
				diff.append("sounds %s (original %s)" % [str(sim.sfx_queue), str(sfx)])
			var infs: Array = c["infractions"]
			var got_infs := []
			for i in Rules.inf_count(sim):
				got_infs.append([Rules.inf_slot(sim, i), Rules.inf_type(sim, i)])
			if str(got_infs) != str(infs.map(func(a): return [int(a[0]), int(a[1])])):
				diff.append("infractions %s (original %s)" % [str(got_infs), str(infs)])
			var nv: Array = c["net_v"]
			var net := sim.entities[Entity.Slot.NET_TOP if int(c["py"]) > 0 else Entity.Slot.NET_BOTTOM]
			if net.vx != int(nv[0]) or net.vy != int(nv[1]):
				diff.append("net velocity %d,%d (original %s)" % [net.vx, net.vy, str(nv)])
			if sim.puck_in_net != (int(c["puck_in_net"]) != 0):
				diff.append("puck_in_net %s" % sim.puck_in_net)
			if sim.puck_carrier != int(c["carrier_after"]):
				diff.append("carrier %d (original %d)" % [sim.puck_carrier, int(c["carrier_after"])])
			if sim.seed != int(c["final_seed"]):
				diff.append("seed")
		if diff.is_empty():
			n_ok += 1
		else:
			n_bad += 1
			if n_bad <= 8:
				fail("at the net: slot %d at %d,%d z %d v %d,%d prev %d,%d: %s" % [e.slot, int(c["px"]), int(c["py"]), int(c["before"]["z"]) >> 16, int(c["before"]["vx"]), int(c["before"]["vy"]), int(c["prev_x"]) >> 16, int(c["prev_y"]) >> 16, ", ".join(diff)])
	Rules.reset_nets(sim)
	sim.play_stopped = false
	Rules.clear_infractions(sim)
	# move_entity among team mates: the draw order, collide_pair, stepping around each other
	var c_ok := 0
	var c_bad := 0
	var base: Array = ph["base"]
	for c: Dictionary in ph["contacts"]:
		for i in 17:
			var b: Entity = sim.entities[i]
			_entity_set(b, base[i])
			b.prev_x = int(base[i]["prev"][0])
			b.prev_y = int(base[i]["prev"][1])
			b.prev_z = int(base[i]["prev"][2])
		var befores: Dictionary = c["before"]
		for k in befores:
			var e: Entity = sim.entities[int(k)]
			_entity_set(e, befores[k])
			e.prev_x = int(befores[k]["prev"][0])
			e.prev_y = int(befores[k]["prev"][1])
			e.prev_z = e.z
			e.energy = 0x1000
			if e.slot < 12 and e.roster_idx >= 0:
				sim.teams[e.team].energy[e.roster_idx] = 0x1000
		var order: Dictionary = c["order"]
		for i in 17:
			sim.draw_list[i] = int(order["list"][i])
			sim.draw_pos[i] = int(order["pos"][i])
			sim.draw_keys[i] = int(order["keys"][i])
		sim.puck_carrier = int(c["carrier"])
		sim.play_stopped = (int(c["game_flags"]) & 1) != 0
		sim.opt_line_changes = (int(c["options"]) & 4) != 0
		sim.seed = int(c["seed"])
		sim.sfx_queue.clear()
		var mover: Entity = sim.entities[int(c["mover"])]
		sim.move_entity(mover)
		var diff := []
		var after: Dictionary = c["after"]
		for k in after:
			for d in _entity_diff(sim.entities[int(k)], after[k], befores[k]):
				diff.append("%s: %s" % [k, d])
		var oa: Dictionary = c["order_after"]
		for i in 17:
			if sim.draw_list[i] != int(oa["list"][i]) or sim.draw_pos[i] != int(oa["pos"][i]) or sim.draw_keys[i] != int(oa["keys"][i]):
				diff.append("draw order %s %s (original %s %s)" % [str(sim.draw_list), str(sim.draw_keys), str(oa["list"]), str(oa["keys"])])
				break
		var sfx: Array = c["sfx"]
		if sim.sfx_queue.size() != sfx.size():
			diff.append("sounds %s (original %s)" % [str(sim.sfx_queue), str(sfx)])
		if sim.puck_in_net != (int(c["puck_in_net"]) != 0):
			diff.append("puck_in_net %s" % sim.puck_in_net)
		if sim.seed != int(c["final_seed"]):
			diff.append("seed")
		if diff.is_empty():
			c_ok += 1
		else:
			c_bad += 1
			if c_bad <= 6:
				fail("move_entity slot %d: %s" % [mover.slot, ", ".join(diff.slice(0, 6))])
	sim.play_stopped = false
	sim.sort_draw_order()
	# advance_animation: frames, durations, the end of an animation, the frame countdown, strides
	var a_ok := 0
	var a_bad := 0
	for c: Dictionary in ph["animation"]:
		var e: Entity = sim.entities[int(c["slot"])]
		_entity_set(e, c["before"])
		sim.sfx_queue.clear()
		sim.speech_busy = false
		Anim.advance(e, sim)
		var diff := _entity_diff(e, c["after"], c["before"])
		var sfx: Array = c["sfx"]
		if sim.sfx_queue.size() != sfx.size():
			diff.append("sounds %s (original %s)" % [str(sim.sfx_queue), str(sfx)])
		if diff.is_empty():
			a_ok += 1
		else:
			a_bad += 1
			if a_bad <= 6:
				fail("advance_animation anim %x pos %d hold %d wait %d: %s" % [int(c["before"]["anim"]), int(c["before"]["anim_pos"]), int(c["before"]["anim_hold"]), int(c["before"]["frame_wait"]), ", ".join(diff)])
	# puck_check_players: the puck against the players next to it in the draw order (goalie_save,
	# puck_hits_player, attach_puck_to_stick, take_puck, update_carrier, shot_landed); the routines
	# the emulator stubs are recorded here too (Sim.stubbed)
	var p_ok := 0
	var p_bad := 0
	sim.stubs = {"play_sfx": true, "queue_infraction": true, "maybe_queue_infraction": true, "knock_down": true,
		"follow_puck_user_switch": true}
	for c: Dictionary in ph["pickup"]:
		for i in 17:
			_entity_set(sim.entities[i], base[i])
		var befores: Dictionary = c["before"]
		for k in befores:
			_entity_set(sim.entities[int(k)], befores[k])
		var teams: Array = c["teams"]
		for t in 2:
			var team: Team = sim.teams[t]
			team.reset_stats()
			_team_set(team, teams[t])
		var order: Dictionary = c["order"]
		for i in 17:
			sim.draw_list[i] = int(order["list"][i])
			sim.draw_pos[i] = int(order["pos"][i])
			sim.draw_keys[i] = int(order["keys"][i])
		var g: Dictionary = c["globals"]
		sim.puck_carrier = int(c["carrier"])
		sim.play_stopped = (int(g["game_flags"]) & 1) != 0
		sim.no_stats = (int(g["game_flags"]) & 0x10) != 0
		sim.shot_in_flight = (int(g["stop_flags"]) & 0x10) != 0
		sim.power_play = (int(g["stop_flags"]) & 0x20) != 0
		sim.last_shooter = int(g["last_shooter"])
		sim.pass_target = int(g["pass_target"])
		sim.misc_first_touch = (int(g["misc_flags"]) & 0x10) != 0
		sim.last_passer = int(g["last_passer"])
		sim.last_touch_slot = int(g["last_touch"][0])
		sim.last_touch_y = int(g["last_touch"][1])
		sim.last_touch_x = int(g["last_touch"][2])
		sim.crowd_noise = int(g["crowd"])
		sim.excitement = int(g["excitement"])
		sim.opt_offsides = (int(g["options"]) & 2) != 0
		sim.opt_two_line_pass = (int(g["options"]) & 8) != 0
		sim.action_pass = (int(g["action_flags"]) & 4) != 0
		sim.action_shot = (int(g["action_flags"]) & 8) != 0
		sim.icing_flags = int(g["icing"][0])
		sim.icing_shooter = int(g["icing"][1])
		sim.goal_prediction[0][0] = int(g["prediction"][0])
		sim.goal_prediction[1][0] = int(g["prediction"][1])
		sim.save_clip_shown = int(g["save_clip_shown"]) != 0
		sim.gs_trailer[2] = int(g["summary_shots"][0])
		sim.gs_trailer[4] = int(g["summary_shots"][1])
		sim.penalty_shot = false
		sim.penalty_shot_setup = false
		sim.seed = int(c["seed"])
		sim.stub_calls.clear()
		PuckLogic.puck_check_players(sim)
		var diff := []
		var after: Dictionary = c["after"]
		for k in after:
			for d in _entity_diff(sim.entities[int(k)], after[k], befores[k]):
				diff.append("%s: %s" % [k, d])
		if sim.puck_carrier != int(c["carrier_after"]):
			diff.append("carrier %d (original %d)" % [sim.puck_carrier, int(c["carrier_after"])])
		var want_calls: Array = c["calls"]
		if str(sim.stub_calls) != str(_ints(want_calls)):
			diff.append("calls %s (original %s)" % [str(sim.stub_calls), str(want_calls)])
		var ga: Dictionary = c["globals_after"]
		var got := {"stop_flags": (0x10 if sim.shot_in_flight else 0) | (0x20 if sim.power_play else 0),
			"last_passer": sim.last_passer, "last_touch": [sim.last_touch_slot, sim.last_touch_y, sim.last_touch_x],
			"pass_target": sim.pass_target, "misc_flags": 0x10 if sim.misc_first_touch else 0,
			"action_flags": (4 if sim.action_pass else 0) | (8 if sim.action_shot else 0), "crowd": sim.crowd_noise,
			"excitement": sim.excitement, "icing": [sim.icing_flags, sim.icing_shooter],
			"summary_shots": [sim.gs_trailer[2], sim.gs_trailer[4]]}
		for k in got:
			var w = _ints(ga[k])
			if k == "action_flags":
				w &= 0xc
			if str(got[k]) != str(w):
				diff.append("%s %s (original %s)" % [k, str(got[k]), str(w)])
		var tas: Array = c["teams_after"]
		for t in 2:
			for d in _team_diff(sim.teams[t], tas[t]):
				diff.append("team %d %s" % [t, d])
		if sim.seed != int(c["final_seed"]):
			diff.append("seed")
		if diff.is_empty():
			p_ok += 1
		else:
			p_bad += 1
			if p_bad <= 8:
				fail("puck_check_players carrier %d puck %d,%d z %d v %d,%d slots %s: %s" % [int(c["carrier"]), int(befores["14"]["x"]) >> 16, int(befores["14"]["y"]) >> 16, int(befores["14"]["z"]) >> 16, int(befores["14"]["vx"]), int(befores["14"]["vy"]), str(befores.keys()), ", ".join(diff.slice(0, 8))])
	sim.stubs = {}
	# body contacts: move_entity among opponents (collide_pair, goalie_collision), resolve_body_check
	# and knock_down called directly
	var b_ok := 0
	var b_bad := 0
	sim.stubs = {"play_sfx": true, "queue_infraction": true, "maybe_queue_infraction": true, "injury_check": true,
		"injure_player": true, "bench_cheer": true, "start_stoppage": true}
	Rules.clear_infractions(sim)
	for c: Dictionary in ph["checks"]:
		for i in 17:
			_entity_set(sim.entities[i], base[i])
			sim.entities[i].prev_x = int(base[i]["prev"][0])
			sim.entities[i].prev_y = int(base[i]["prev"][1])
			sim.entities[i].prev_z = int(base[i]["prev"][2])
		var befores: Dictionary = c["before"]
		for k in befores:
			var e: Entity = sim.entities[int(k)]
			_entity_set(e, befores[k])
			e.prev_x = int(befores[k]["prev"][0])
			e.prev_y = int(befores[k]["prev"][1])
			e.prev_z = e.z
		var teams: Array = c["teams"]
		for t in 2:
			var team: Team = sim.teams[t]
			for i in 28:
				team.energy[i] = int(teams[t]["energy"])
				team.entity_of[i] = int(teams[t]["entity_of"][i])
			team.hits = int(teams[t]["hits"])
			team.skaters_on_ice = int(teams[t]["skaters"])
			team.goalie_request = int(teams[t]["goalie_request"]) & 0xffff
		for i in 12:
			var e: Entity = sim.entities[i]
			e.energy = sim.teams[e.team].energy[e.roster_idx] if e.roster_idx >= 0 and e.roster_idx < 28 else 0x1000
		var order: Dictionary = c["order"]
		for i in 17:
			sim.draw_list[i] = int(order["list"][i])
			sim.draw_pos[i] = int(order["pos"][i])
			sim.draw_keys[i] = int(order["keys"][i])
		var g: Dictionary = c["globals"]
		var gf := int(g["game_flags"])
		sim.play_stopped = (gf & 1) != 0
		sim.delayed_call = (gf & 8) != 0
		sim.no_stats = (gf & 0x10) != 0
		var opt := int(g["options"])
		sim.opt_penalties = (opt & 1) != 0
		sim.opt_offsides = (opt & 2) != 0
		sim.opt_line_changes = (opt & 4) != 0
		sim.opt_two_line_pass = (opt & 8) != 0
		sim.opt_injuries = (opt & 0x10) != 0
		sim.period = int(g["period"])
		sim.settings2 = int(g["settings2"])
		sim.breakaway = int(g["breakaway"]) != 0
		sim.defenders_ahead = int(g["defenders_ahead"])
		sim.penalty_shot_slot = int(g["penalty_shot_slot"])
		sim.penalty_shot_user = int(g["penalty_shot_user"])
		sim.crowd_toggle = int(g["crowd_hit_toggle"]) != 0
		sim.ref_hits = int(g["ref_hits"])
		sim.box_count = [int(g["box_home"]), int(g["box_away"])]
		sim.user1_slot = int(g["user1_slot"])
		sim.crowd_noise = int(g["crowd"])
		sim.excitement = int(g["excitement"])
		sim.last_impact = int(g["last_impact"])
		sim.action_pass = (int(g["action_flags"]) & 4) != 0
		sim.action_shot = (int(g["action_flags"]) & 8) != 0
		sim.puck_in_net = false
		if not befores.has("14"):
			sim.puck.x = int(g["puck"][0]) << 16
			sim.puck.y = int(g["puck"][1]) << 16
		sim.puck_carrier = int(c["carrier"])
		sim.seed = int(c["seed"])
		sim.stub_calls.clear()
		var mover: Entity = sim.entities[int(c["mover"])]
		var other: Entity = sim.entities[int(c["other"])]
		match String(c["mode"]):
			"move":
				sim.move_entity(mover)
			"body":
				PuckLogic.resolve_body_check(sim, mover, other, int(c["strength"]))
			"knock":
				PuckLogic.knock_down(sim, other, mover)
		var diff := []
		# The reference golden captured the old 0xa0b entry at position 0. The
		# intentional fix now starts the injury pose at its grounded movement
		# cycle; keep the golden file untouched and accept only that entry field
		# for the injury animation.
		var after: Dictionary = (c["after"] as Dictionary).duplicate(true)
		for k in after:
			if int((after[k] as Dictionary).get("anim", 0)) == 0xa0b:
				(after[k] as Dictionary)["anim_pos"] = Anim.injury_grounded_pos(sim.entities[int(k)])
		for k in after:
			for d in _entity_diff(sim.entities[int(k)], after[k], befores[k]):
				diff.append("%s: %s" % [k, d])
		if sim.puck_carrier != int(c["carrier_after"]):
			diff.append("carrier %d (original %d)" % [sim.puck_carrier, int(c["carrier_after"])])
		if str(sim.stub_calls) != str(_ints(c["calls"])):
			diff.append("calls %s (original %s)" % [str(sim.stub_calls), str(c["calls"])])
		var gfa := int(c["game_flags_after"])
		if sim.play_stopped != ((gfa & 1) != 0):
			diff.append("play_stopped %s" % sim.play_stopped)
		var ga: Dictionary = c["globals_after"]
		var got := {"period": sim.period, "settings2": sim.settings2, "breakaway": 1 if sim.breakaway else 0,
			"defenders_ahead": sim.defenders_ahead, "penalty_shot_slot": sim.penalty_shot_slot,
			"penalty_shot_user": sim.penalty_shot_user, "crowd_hit_toggle": 1 if sim.crowd_toggle else 0,
			"ref_hits": sim.ref_hits, "box_home": sim.box_count[0], "box_away": sim.box_count[1],
			"user1_slot": sim.user1_slot, "crowd": sim.crowd_noise, "excitement": sim.excitement,
			"last_impact": sim.last_impact, "action_flags": (4 if sim.action_pass else 0) | (8 if sim.action_shot else 0),
			"puck_in_net": 1 if sim.puck_in_net else 0}
		for k in got:
			var w: int = int(ga[k])
			if k == "action_flags":
				w &= 0xc
			if k == "puck_in_net":
				w = 1 if w != 0 else 0
			if got[k] != w:
				diff.append("%s %d (original %d)" % [k, got[k], w])
		for t in 2:
			if sim.teams[t].hits != int(c["hits_after"][t]):
				diff.append("team %d hits %d (original %d)" % [t, sim.teams[t].hits, int(c["hits_after"][t])])
		if sim.seed != int(c["final_seed"]):
			diff.append("seed")
		if diff.is_empty():
			b_ok += 1
		else:
			b_bad += 1
			if b_bad <= 10:
				fail("body contact %s %d/%d anims %x/%x: %s" % [String(c["mode"]), mover.slot, other.slot, int(befores[str(mover.slot)]["anim"]), int(befores[str(other.slot)]["anim"]) if befores.has(str(other.slot)) else 0, ", ".join(diff.slice(0, 8))])
	sim.stubs = {}
	sim.play_stopped = false
	sim.no_stats = false
	sim.delayed_call = false
	sim.penalty_shot_slot = -1
	# puck_update: the goal line prediction, the puck on the carrier's stick, icing, offside, the
	# two line pass flags, the penalty shot timer, the frozen puck, the flat disc, the pickups
	var u_ok := 0
	var u_bad := 0
	sim.stubs = {"play_sfx": true, "queue_infraction": true, "maybe_queue_infraction": true, "injury_check": true,
		"injure_player": true, "bench_cheer": true, "start_stoppage": true}
	for c: Dictionary in ph["update"]:
		var befores: Dictionary = c["before"]
		for k in befores:
			var e: Entity = sim.entities[int(k)]
			_entity_set(e, befores[k])
			e.prev_x = int(befores[k]["prev"][0])
			e.prev_y = int(befores[k]["prev"][1])
			e.prev_z = int(befores[k]["prev"][2])
		var g: Dictionary = c["globals"]
		var gf := int(g["game_flags"])
		sim.play_stopped = (gf & 1) != 0
		sim.ends_switched = (gf & 2) != 0
		sim.no_stats = (gf & 0x10) != 0
		var opt := int(g["options"])
		sim.opt_penalties = (opt & 1) != 0
		sim.opt_offsides = (opt & 2) != 0
		sim.opt_line_changes = (opt & 4) != 0
		sim.opt_two_line_pass = (opt & 8) != 0
		sim.opt_injuries = (opt & 0x10) != 0
		var teams: Array = c["teams"]
		for t in 2:
			var team: Team = sim.teams[t]
			team.reset_stats()
			_team_set(team, teams[t])
			team.breakaways = int(teams[t]["breakaways"])
			team.nearest_dist = int(teams[t]["nearest"])
			team.attacks_up = (t == 0) != sim.ends_switched
			for i in 28:
				team.entity_of[i] = -1
		var order: Dictionary = c["order"]
		for i in 17:
			sim.draw_list[i] = int(order["list"][i])
			sim.draw_pos[i] = int(order["pos"][i])
			sim.draw_keys[i] = int(order["keys"][i])
		sim.crowd_noise = int(g["crowd"])
		sim.excitement = int(g["excitement"])
		sim.breakaway = int(g["breakaway"]) != 0
		sim.defenders_ahead = int(g["defenders_ahead"])
		sim.penalty_shot_slot = int(g["penalty_shot_slot"])
		sim.penalty_shot_away = int(g["penalty_shot_timer"])
		sim.penalty_shot_team = int(g["penalty_shot_team"])
		sim.penalty_shot_phase = int(g["penalty_shot_phase"])
		sim.penalty_shot = int(g["penalty_shot_active"]) != 0
		sim.penalty_shot_setup = int(g["penalty_shot_setup"]) != 0
		sim.penalty_shot_spot = Vector2i(int(g["spot_x"]), int(g["spot_y"]))
		sim.user1_slot = int(g["user1_slot"])
		sim.user2_slot = int(g["user2_slot"])
		sim.user1_team = int(g["user1_team"])
		sim.user2_team = int(g["user2_team"])
		sim.last_touch_slot = int(g["last_touch_slot"])
		sim.last_touch_y = int(g["last_touch_y"])
		sim.last_touch_x = int(g["last_touch_x"])
		sim.icing_flags = int(g["icing_flags"])
		sim.icing_shooter = int(g["icing_shooter"])
		sim.goal_prediction[0][0] = int(g["pred0_x"])
		sim.goal_prediction[0][1] = int(g["pred0_steps"])
		sim.goal_prediction[1][0] = int(g["pred1_x"])
		sim.goal_prediction[1][1] = int(g["pred1_steps"])
		sim.puck_goal_timer = int(g["goal_timer"])
		sim.puck_stuck_timer = int(g["stuck_timer"])
		sim.last_passer = int(g["last_passer"])
		sim.pass_target = int(g["pass_target"])
		sim.last_shooter = int(g["last_shooter"])
		sim.shot_in_flight = (int(g["stop_flags"]) & 0x10) != 0
		sim.power_play = (int(g["stop_flags"]) & 0x20) != 0
		sim.misc_first_touch = (int(g["misc_flags"]) & 0x10) != 0
		sim.action_pass = (int(g["action_flags"]) & 4) != 0
		sim.action_shot = (int(g["action_flags"]) & 8) != 0
		sim.save_clip_shown = false
		sim.puck_carrier = int(c["carrier"])
		sim.seed = int(c["seed"])
		sim.stub_calls.clear()
		PuckLogic.puck_update(sim)
		sim.puck.want_dir = sim.puck_stuck_timer & 0xff     # the puck's +0x28 word is the stuck timer
		sim.puck.dir_timer = Entity.to_s8(sim.puck_stuck_timer >> 8)
		sim.puck.timer_a = sim.puck_goal_timer              # and its +0x26 the prediction timer
		var diff := []
		var after: Dictionary = c["after"]
		for k in after:
			for d in _entity_diff(sim.entities[int(k)], after[k], befores[k]):
				diff.append("%s: %s" % [k, d])
		if sim.puck_carrier != int(c["carrier_after"]):
			diff.append("carrier %d (original %d)" % [sim.puck_carrier, int(c["carrier_after"])])
		if str(sim.stub_calls) != str(_ints(c["calls"])):
			diff.append("calls %s (original %s)" % [str(sim.stub_calls), str(c["calls"])])
		var ga: Dictionary = c["globals_after"]
		var got := {"crowd": sim.crowd_noise, "excitement": sim.excitement, "breakaway": 1 if sim.breakaway else 0,
			"defenders_ahead": sim.defenders_ahead, "penalty_shot_slot": sim.penalty_shot_slot,
			"penalty_shot_timer": sim.penalty_shot_away, "penalty_shot_team": sim.penalty_shot_team,
			"penalty_shot_phase": sim.penalty_shot_phase, "penalty_shot_active": 1 if sim.penalty_shot else 0,
			"penalty_shot_setup": 1 if sim.penalty_shot_setup else 0, "spot_x": sim.penalty_shot_spot.x,
			"spot_y": sim.penalty_shot_spot.y, "user1_slot": sim.user1_slot, "user2_slot": sim.user2_slot,
			"user1_team": sim.user1_team, "user2_team": sim.user2_team, "last_touch_slot": sim.last_touch_slot,
			"last_touch_y": sim.last_touch_y, "last_touch_x": sim.last_touch_x, "icing_flags": sim.icing_flags,
			"icing_shooter": sim.icing_shooter & 0xff, "pred0_x": sim.goal_prediction[0][0],
			"pred0_steps": sim.goal_prediction[0][1], "pred1_x": sim.goal_prediction[1][0],
			"pred1_steps": sim.goal_prediction[1][1], "goal_timer": sim.puck_goal_timer, "stuck_timer": sim.puck_stuck_timer,
			"last_passer": sim.last_passer, "pass_target": sim.pass_target, "last_shooter": sim.last_shooter,
			"stop_flags": (0x10 if sim.shot_in_flight else 0) | (0x20 if sim.power_play else 0),
			"misc_flags": 0x10 if sim.misc_first_touch else 0,
			"action_flags": (4 if sim.action_pass else 0) | (8 if sim.action_shot else 0)}
		for k in got:
			var w: int = int(ga[k])
			if k == "action_flags":
				w &= 0xc
			elif k == "misc_flags":
				w &= 0x10
			elif k == "stop_flags":
				w &= 0x30
			if int(got[k]) != w:
				diff.append("%s %d (original %d)" % [k, int(got[k]), w])
		var tas: Array = c["teams_after"]
		for t in 2:
			var want: Dictionary = tas[t].duplicate()
			want["player_shots"] = []
			want["goalie_shots"] = []
			for d in _team_diff(sim.teams[t], want, false):
				diff.append("team %d %s" % [t, d])
			if sim.teams[t].breakaways != int(tas[t]["breakaways"]):
				diff.append("team %d breakaways %d (original %d)" % [t, sim.teams[t].breakaways, int(tas[t]["breakaways"])])
		if sim.seed != int(c["final_seed"]):
			diff.append("seed")
		if diff.is_empty():
			u_ok += 1
		else:
			u_bad += 1
			if u_bad <= 10:
				fail("puck_update carrier %d puck %d,%d prev %d,%d: %s" % [int(c["carrier"]), int(befores["14"]["x"]) >> 16, int(befores["14"]["y"]) >> 16, int(befores["14"]["prev"][0]) >> 16, int(befores["14"]["prev"][1]) >> 16, ", ".join(diff.slice(0, 8))])
	sim.stubs = {}
	sim.play_stopped = false
	sim.no_stats = false
	sim.ends_switched = false
	sim.penalty_shot = false
	sim.penalty_shot_setup = false
	sim.penalty_shot_slot = -1
	sim.teams[0].attacks_up = true
	sim.teams[1].attacks_up = false
	# passing and shooting: do_pass, pass_lane_ok, pass_lead, start_shot, shot_control, do_shot,
	# shot_setup
	var s_ok := 0
	var s_bad := 0
	sim.stubs = {"play_sfx": true, "queue_infraction": true, "maybe_queue_infraction": true}
	for c: Dictionary in ph["shoot"]:
		var befores: Dictionary = c["before"]
		for k in befores:
			_entity_set(sim.entities[int(k)], befores[k])
		var extra: Dictionary = c["extra"]
		for k in extra:
			var e: Entity = sim.entities[int(k)]
			e.pass_ok = int(extra[k][0])
			e.shot_accuracy = int(extra[k][1])
			e.pass_target = int(extra[k][2])
			e.react_timer = int(extra[k][3])
		var g: Dictionary = c["globals"]
		var gf := int(g["game_flags"])
		sim.play_stopped = (gf & 1) != 0
		sim.ends_switched = (gf & 2) != 0
		sim.no_stats = (gf & 0x10) != 0
		var teams: Array = c["teams"]
		for t in 2:
			var team: Team = sim.teams[t]
			team.attacks_up = (t == 0) != sim.ends_switched
			team.passes = int(teams[t]["passes"])
			for i in 28:
				team.energy[i] = int(teams[t]["energy"])
				team.entity_of[i] = -1
		sim.pending_dir = int(g["pending_dir"])
		sim.shot_power = int(g["shot_power"])
		sim.pass_target = int(g["pass_target"])
		sim.last_passer = int(g["last_passer"])
		sim.last_shooter = int(g["last_shooter"])
		sim.action_pass = (int(g["action_flags"]) & 4) != 0
		sim.action_shot = (int(g["action_flags"]) & 8) != 0
		sim.shot_in_flight = (int(g["stop_flags"]) & 0x10) != 0
		sim.power_play = false
		sim.one_timer = int(g["one_timer"]) != 0
		sim.breakaway = int(g["breakaway"]) != 0
		sim.defenders_ahead = int(g["defenders_ahead"])
		sim.user1_slot = int(g["user1_slot"])
		sim.user2_slot = int(g["user2_slot"])
		sim.user1_team = int(g["user1_team"])
		sim.user2_team = int(g["user2_team"])
		sim.penalty_shot = int(g["penalty_shot_active"]) != 0
		sim.puck_carrier = int(c["carrier"])
		sim.seed = int(c["seed"])
		sim.stub_calls.clear()
		var e: Entity = sim.entities[int(c["shooter"])]
		var r: Entity = sim.entities[int(c["receiver"])]
		var result := 0
		var sc: Array = g["scratch"]
		match String(c["mode"]):
			"pass": PuckLogic.do_pass(sim, e)
			"lane": result = 1 if PuckLogic.pass_lane_ok(sim, e, r) else 0
			"lead": PuckLogic.pass_lead(sim, r)
			"start": PuckLogic.start_shot(sim, e)
			"control": PuckLogic.shot_control(sim, e, int(sc[0]), int(sc[1]) & 0xff, int(sc[2]) & 0xff)
			"shot": PuckLogic.do_shot(sim, e)
			"setup": PuckLogic.shot_setup(sim, e)
		var diff := []
		var after: Dictionary = c["after"]
		for k in after:
			for d in _entity_diff(sim.entities[int(k)], after[k], befores[k]):
				diff.append("%s: %s" % [k, d])
		var xa: Dictionary = c["extra_after"]
		for k in xa:
			var x: Entity = sim.entities[int(k)]
			if x.pass_ok != int(xa[k][0]) or Entity.to_s8(x.react_timer) != int(xa[k][1]):
				diff.append("%s: pass_ok %d react %d (original %s)" % [k, x.pass_ok, x.react_timer, str(xa[k])])
		if result != int(c["result"]):
			diff.append("result %d (original %d)" % [result, int(c["result"])])
		if sim.puck_carrier != int(c["carrier_after"]):
			diff.append("carrier %d (original %d)" % [sim.puck_carrier, int(c["carrier_after"])])
		if str(sim.stub_calls) != str(_ints(c["calls"])):
			diff.append("calls %s (original %s)" % [str(sim.stub_calls), str(c["calls"])])
		var ga: Dictionary = c["globals_after"]
		var got := {"pending_dir": sim.pending_dir, "shot_power": sim.shot_power, "pass_target": sim.pass_target,
			"last_passer": sim.last_passer, "last_shooter": sim.last_shooter,
			"action_flags": (4 if sim.action_pass else 0) | (8 if sim.action_shot else 0),
			"stop_flags": 0x10 if sim.shot_in_flight else 0, "one_timer": 1 if sim.one_timer else 0,
			"breakaway": 1 if sim.breakaway else 0, "defenders_ahead": sim.defenders_ahead,
			"user1_slot": sim.user1_slot, "user2_slot": sim.user2_slot, "user1_team": sim.user1_team,
			"user2_team": sim.user2_team, "penalty_shot_active": 1 if sim.penalty_shot else 0}
		for k in got:
			var w: int = int(ga[k])
			if k == "action_flags":
				w &= 0xc
			elif k == "stop_flags":
				w &= 0x10
			if int(got[k]) != w:
				diff.append("%s %d (original %d)" % [k, int(got[k]), w])
		for t in 2:
			if sim.teams[t].passes != int(c["passes_after"][t]):
				diff.append("team %d passes %d (original %d)" % [t, sim.teams[t].passes, int(c["passes_after"][t])])
		if sim.seed != int(c["final_seed"]):
			diff.append("seed")
		if diff.is_empty():
			s_ok += 1
		else:
			s_bad += 1
			if s_bad <= 12:
				fail("%s by %d (to %d) aim %d power %d: %s" % [String(c["mode"]), e.slot, r.slot, int(g["pending_dir"]), int(g["shot_power"]), ", ".join(diff.slice(0, 8))])
	sim.stubs = {}
	sim.no_stats = false
	sim.ends_switched = false
	sim.penalty_shot = false
	sim.teams[0].attacks_up = true
	sim.teams[1].attacks_up = false
	sim.sort_draw_order()
	var cam_ok := _camera_golden(ph.get("camera", []))
	print("golden physics: %d / %d distances, collide_boards %d / %d, apply_skating %d / %d, at the nets %d / %d, move_entity %d / %d, advance_animation %d / %d, puck_check_players %d / %d, body contacts %d / %d, puck_update %d / %d, passes and shots %d / %d, update_camera %d / %d" % [ph["distance"].size() - dbad, ph["distance"].size(), ok, ph["boards"].size(), sk_ok, ph["skating"].size(), n_ok, ph["nets"].size(), c_ok, ph["contacts"].size(), a_ok, ph["animation"].size(), p_ok, ph["pickup"].size(), b_ok, ph["checks"].size(), u_ok, ph["update"].size(), s_ok, ph["shoot"].size(), cam_ok, ph.get("camera", []).size()])

## the numbers of a JSON value as ints (arrays too, strings kept)
static func _ints(v: Variant) -> Variant:
	if v is Array:
		return v.map(func(x): return _ints(x))
	if v is float:
		return int(v)
	return v

## the team record fields of the pickup cases (TEAM_FIELDS of golden.py), the shots of the players
## (+0xe6 records +0xe) and the goalies' shots against (+0xea)
static func _team_set(t: Team, f: Dictionary) -> void:
	for i in 28:
		t.energy[i] = int(f["energy"])
	t.shots = int(f["shots"])
	t.pp_shots = int(f["pp_shots"])
	t.faceoffs_won = int(f["faceoffs_won"])
	t.offensive_faceoffs = int(f["offensive_faceoffs"])
	t.passes_completed = int(f["passes_completed"])
	t.carrier_history = PackedInt32Array([int(f["carrier0"]), int(f["carrier1"]), int(f["carrier2"])])
	t.skaters_on_ice = int(f["skaters"])
	t.goalie_request = int(f["goalie_request"]) & 0xffff
	t.flags = int(f["flags"])

static func _team_diff(t: Team, want: Dictionary, stats := true) -> Array:
	var got := {"shots": t.shots, "pp_shots": t.pp_shots, "faceoffs_won": t.faceoffs_won,
		"offensive_faceoffs": t.offensive_faceoffs, "passes_completed": t.passes_completed,
		"carrier0": t.carrier_history[0], "carrier1": t.carrier_history[1], "carrier2": t.carrier_history[2],
		"skaters": t.skaters_on_ice, "goalie_request": Entity.to_s16(t.goalie_request), "flags": t.flags}
	var diff := []
	for k in got:
		if int(got[k]) != int(want[k]):
			diff.append("%s %d (original %d)" % [k, got[k], int(want[k])])
	if not stats:
		return diff
	var shots := []
	for r in 28:
		shots.append(t.stat(r, Team.ST_SHOTS))
	var want_shots: Array = want["player_shots"]
	if str(shots) != str(_ints(want_shots)):
		diff.append("player shots %s (original %s)" % [str(shots), str(want_shots)])
	var gshots := []
	for g in 3:
		gshots.append(t.goalie_stats[g][1])
	var want_g: Array = want["goalie_shots"]
	if str(gshots) != str(_ints(want_g)):
		diff.append("goalie shots %s (original %s)" % [str(gshots), str(want_g)])
	return diff

## the fields of physics.json (ENTITY_FIELDS of golden.py) to and from an entity of the port (+0x36,
## spin: the puck's spin bits, the others' facing, both in heading)
static func _entity_set(e: Entity, f: Dictionary) -> void:
	e.x = int(f["x"])
	e.y = int(f["y"])
	e.z = int(f["z"])
	e.vx = int(f["vx"])
	e.vy = int(f["vy"])
	e.vz = int(f["vz"])
	e.frame = int(f["frame"])
	e.hit_by = int(f["hit_by"])
	e.speed = int(f["speed"])
	e.line_slot = int(f["line_slot"])
	e.want_dir = int(f["want_dir"])
	e.target_x = int(f["target_x"])
	e.target_y = int(f["target_y"])
	e.push_x = int(f["push_x"])
	e.push_y = int(f["push_y"])
	e.heading = int(f["heading"]) & 0xffffffff
	e.anim = int(f["anim"])
	e.anim_pos = int(f["anim_pos"])
	e.anim_hold = int(f["anim_hold"])
	e.flags = int(f["flags"])
	e.flags2 = int(f["flags2"])
	e.frame_wait = int(f["frame_wait"])
	e.roster_idx = int(f["roster"]) if int(f["roster"]) < 0x80 else -1
	e.flags4 = int(f["flags4"])
	e.weight = int(f["weight"])
	e.speed_skill = int(f["speed_skill"])
	e.stamina = int(f["stamina"])
	e.endurance = int(f["endurance"])
	e.timer_b = int(f["timer_b"])
	e.timer_c = int(f["timer_c"])
	e.shot_skill = int(f["shot_skill"])
	e.pass_skill = int(f["pass_skill"])
	e.offense = int(f["offense"])
	e.goalie_skill = int(f["goalie_skill"])
	e.check_skill = int(f["check_skill"])
	e.save_result = int(f["save_result"])
	e.left_handed = int(f["left_handed"])
	e.aggression = int(f["aggression"])
	e.timer_d = int(f["timer_d"])
	e.state_sp = int(f["state_sp"])
	var st := int(f["stack"]) | (int(f["stack2"]) << 32)
	for i in 8:
		e.state_stack[i] = (st >> (8 * i)) & 0xff
	e.timer_a = int(f["timer_a"])
	e.dir_timer = int(f["dir_timer"])
	e.timer_e = int(f["timer_e"])
	e.timer_f = int(f["timer_f"])
	e.puck_dist = int(f["puck_dist"])
	e.puck_dist_sq = int(f["puck_dist_sq"])
	e.puck_dir = int(f["puck_dir"])
	e.pass_ok = int(f["pass_ok"])
	e.side = int(f["side"])
	e.reaction = int(f["reaction"])
	e.awareness = int(f["awareness"])
	e.shot_accuracy = int(f["accuracy"])
	e.number = int(f["number"])
	e.next_line_slot = int(f["next_line"])
	e.next_roster = int(f["next_roster"])
	e.pass_target = int(f["w48"])          # (flags3 is its low byte)

static func _entity_get(e: Entity) -> Dictionary:
	return {"x": e.x, "y": e.y, "z": e.z, "vx": e.vx, "vy": e.vy, "vz": e.vz, "frame": e.frame, "hit_by": e.hit_by,
		"speed": e.speed, "line_slot": e.line_slot, "want_dir": e.want_dir & 0xff, "target_x": e.target_x,
		"target_y": e.target_y, "push_x": e.push_x, "push_y": e.push_y,
		"heading": e.heading, "spin": e.spin,
		"anim": e.anim, "anim_pos": e.anim_pos, "anim_hold": e.anim_hold, "flags": e.flags, "flags2": e.flags2,
		"frame_wait": e.frame_wait, "roster": e.roster_idx & 0xff, "flags4": e.flags4, "weight": e.weight, "speed_skill": e.speed_skill,
		"stamina": e.stamina, "endurance": e.endurance, "timer_b": e.timer_b, "timer_c": e.timer_c,
		"shot_skill": e.shot_skill, "pass_skill": e.pass_skill, "offense": e.offense, "goalie_skill": e.goalie_skill,
		"check_skill": e.check_skill, "save_result": e.save_result, "left_handed": e.left_handed,
		"aggression": e.aggression, "timer_d": e.timer_d, "state_sp": e.state_sp,
		"stack": e.state_stack[0] | (e.state_stack[1] << 8) | (e.state_stack[2] << 16) | (e.state_stack[3] << 24),
		"stack2": e.state_stack[4] | (e.state_stack[5] << 8) | (e.state_stack[6] << 16) | (e.state_stack[7] << 24),
		"timer_a": Entity.to_s16(e.timer_a), "dir_timer": Entity.to_s8(e.dir_timer), "timer_e": e.timer_e, "timer_f": e.timer_f,
		"puck_dist": e.puck_dist, "puck_dist_sq": e.puck_dist_sq, "puck_dir": e.puck_dir & 0xff, "pass_ok": e.pass_ok,
		"side": e.side, "reaction": e.reaction, "awareness": e.awareness, "accuracy": e.shot_accuracy, "number": e.number,
		"next_line": Entity.to_s8(e.next_line_slot), "next_roster": Entity.to_s8(e.next_roster),
		"w48": e.pass_target}

## the fields of an entity that differ from the original's (heading: the 32 bit word); the golden
## data keeps only the fields the routine changed (after), the others are as before the call
static func _entity_diff(e: Entity, after: Dictionary, before: Dictionary) -> Array:
	var want := before.duplicate()
	want.merge(after, true)
	want.erase("prev")
	var got := _entity_get(e)
	var diff := []
	for k in want:
		if k == "next_line" and e.slot == Entity.Slot.PUCK:
			continue         # the puck's +0x42 is the carrier (Sim.puck_carrier, compared on its own)
		var w := int(want[k])
		if k == "heading":
			w &= 0xffffffff
		if int(got[k]) != w:
			diff.append("%s %d (original %d)" % [k, got[k], w])
	return diff

## the runs of bytes of b that differ from a, as tools/nhl/golden.py byte_diff lists them
static func _byte_diff(a: PackedByteArray, b: PackedByteArray) -> Array:
	var out := []
	var i := 0
	while i < b.size():
		if a[i] != b[i]:
			var j := i
			while j < b.size() and (a[j] != b[j] or (j + 1 < b.size() and a[j + 1] != b[j + 1])):
				j += 1
			out.append([i, b.slice(i, j).hex_encode()])
			i = j
		else:
			i += 1
	return out

## the statistics screens' sorts (sorts.json): the library's qsort with the comparators of the team
## tables and the leaders (StatsSort.gd) on random tables full of ties; the sorted order compared
func sorts_golden() -> void:
	var need := missing_golden(["sorts"])
	if need != "":
		skip_tier2("statistics sorts", need)
		return
	tier2_ran += 1
	var cases: Array = _golden("sorts").get("stats", [])
	if cases.is_empty():
		fail("golden sorts data missing (tests/golden/sorts.json[.gz] has no \"stats\")")
		return
	var per := {}
	var ok := 0
	var shown := 0
	for c: Dictionary in cases:
		var st := StatsSort.new()
		st.playoffs = int(c["playoffs"]) != 0
		var table := PackedByteArray(Array(str(c["table"]).hex_decode()))
		var kind := int(c["kind"])
		var team := str(c["family"]) == "team"
		if team:
			st.teams = table
		elif kind >= 8:
			st.goalies = table
		else:
			st.skaters = table
		st.values = PackedInt32Array(_ints(c["values"]))
		var order: Array = _ints(c["order"])
		Clib.qsort(order, st.team_comparator(kind) if team else st.leader_comparator(kind))
		var name := "%s %d" % [c["family"], kind]
		if not per.has(name):
			per[name] = [0, 0]
		if str(order) == str(_ints(c["sorted"])):
			ok += 1
			per[name][0] += 1
		else:
			per[name][1] += 1
			if shown < 8:
				shown += 1
				fail("sort %s (%d elements, play-offs %d): %s (original %s)" % [name, order.size(), int(c["playoffs"]),
					str(order), str(c["sorted"])])
	var parts := []
	for n in per:
		parts.append("%s %d/%d" % [n, per[n][0], per[n][0] + per[n][1]])
	print("golden sorts: %d / %d (%s)" % [ok, cases.size(), ", ".join(parts)])
	_stats_screens_golden(_golden("sorts").get("screens", []))
	_name_sorts_golden(_golden("sorts").get("names", []))

## the roster name sorts (sorts.json "names"): the line editor's entries by Clib.qsort with
## NameSort.cmp_player_names_b, the registry's lists by Clib.shellsort with NameSort.cmp_key_names;
## the entries' order compared
func _name_sorts_golden(cases: Array) -> void:
	if cases.is_empty():
		fail("golden name sorts missing")
		return
	var per := {}
	var ok := 0
	var shown := 0
	for c: Dictionary in cases:
		var list := []
		var i := 0
		for e: Array in c["entries"]:
			var pos := int(e[0])
			list.append([char(pos) if pos != 0 else "", 0, i, "", str(e[1])])
			i += 1
		var family := str(c["family"])
		if family == "line_editor":
			Clib.qsort(list, NameSort.cmp_player_names_b, 0x16)
		else:
			Clib.shellsort(list, NameSort.cmp_key_names)
		var order := list.map(func(e: Array) -> int: return e[2])
		if not per.has(family):
			per[family] = [0, 0]
		if str(order) == str(_ints(c["sorted"])):
			ok += 1
			per[family][0] += 1
		else:
			per[family][1] += 1
			if shown < 6:
				shown += 1
				fail("name sort %s: %s (original %s)" % [family, str(order), str(c["sorted"])])
	var parts := []
	for n in per:
		parts.append("%s %d/%d" % [n, per[n][0], per[n][0] + per[n][1]])
	print("golden name sorts: %d / %d (%s)" % [ok, cases.size(), ", ".join(parts)])

static func _hex(v: Variant) -> PackedByteArray:
	return str(v).hex_decode()

## the season's awards (awards.json): Awards.load case after case from the state the executable
## starts with (the awards stay between the calls); the result, the keys and records of the
## awards, the team records and the team names compared
func awards_golden() -> void:
	var need := missing_golden(["awards"])
	if need != "":
		skip_tier2("awards voting", need)
		return
	tier2_ran += 1
	var g := _golden("awards")
	var cases: Array = g.get("cases", [])
	if cases.is_empty():
		fail("golden awards data missing (tests/golden/awards.json[.gz] has no \"cases\")")
		return
	Awards.reset()
	var diff := _awards_diff(g["initial"])
	if not diff.is_empty():
		fail("awards initial state: %s" % ", ".join(diff))
	var ok := 0
	var shown := 0
	for c: Dictionary in cases:
		var ret := Awards.load(_hex(c["teams"]), _hex(c["key"]), _hex(c["season"]))
		diff = _awards_diff(c)
		if ret != int(c["result"]):
			diff.push_front("result %d (original %d)" % [ret, int(c["result"])])
		if diff.is_empty():
			ok += 1
		elif shown < 6:
			shown += 1
			fail("awards case %d: %s" % [cases.find(c), ", ".join(diff.slice(0, 4))])
	print("golden awards: %d / %d" % [ok, cases.size()])
	Awards.reset()

## the trades (trades.json): Trade.edit (team_edit_screen with jersey_number_dialog's answers as the
## harness gave them) and Trade.roster (line_editor_load_roster); the result, the two teams' records,
## KEY.DB, the dialogs, the line editors after it, the rosters compared
func trades_golden() -> void:
	# the suite reads the trade cases and password scrambles from trades.json and the
	# create-player form from registry.json, so both datasets are required prerequisites.
	var need := missing_golden(["trades", "registry"])
	if need != "":
		skip_tier2("trades", need)
		return
	tier2_ran += 1
	var cases: Array = _golden("trades").get("cases", [])
	if cases.is_empty():
		fail("golden trades data missing (tests/golden/trades.json[.gz] has no \"cases\")")
		return
	var ok := 0
	var shown := 0
	for c: Dictionary in cases:
		var a := int(c["a"])
		var b := int(c["b"])
		var teams := PackedByteArray()
		teams.resize(26 * Trade.TEAM)
		var recs := [_hex(c["records"][0]), _hex(c["records"][1])]
		for s in 2:
			var t := a if s == 0 else b
			for i in Trade.TEAM:
				teams[t * Trade.TEAM + i] = recs[s][i]
		var key := _hex(c["key"])
		var st := {"asked": [], "answers": _ints(c["answers"]), "extra": 0, "messages": 0}
		var answer := func(_side: int, slot: int, keys: Array) -> int:
			var k: PackedByteArray = keys[slot]
			st["messages"] += 1
			st["asked"].append("Enter jersey number for %s %s" % [Trade._cstr(k, 3), Trade._cstr(k, 0x13)])
			if not st["answers"].is_empty():
				return st["answers"].pop_front()
			st["extra"] += 1
			return 99 + st["extra"]
		var nums := PackedByteArray(_ints(c["nums"]))
		var r: Array = await Trade.edit(teams.duplicate(), key.duplicate(), a, b, nums, answer)
		var diff := []
		if r[0] != int(c["result"]):
			diff.append("result %d (original %d)" % [r[0], int(c["result"])])
		var f: Trade.Files = r[2]
		if f != null:
			for s in 2:
				var t := a if s == 0 else b
				var want: PackedByteArray = recs[s].duplicate()
				for run: Array in c["records_after"][s]:
					var bytes := _hex(run[1])
					for i in bytes.size():
						want[int(run[0]) + i] = bytes[i]
				if f.teams.data.slice(t * Trade.TEAM, (t + 1) * Trade.TEAM) != want:
					diff.append("team %d record" % s)
			var wk := key.duplicate()
			for run: Array in c["key_after"]:
				var bytes := _hex(run[1])
				for i in bytes.size():
					wk[int(run[0]) + i] = bytes[i]
			if f.key.data.size() != int(c["key_size"]) or f.key.data.slice(0, key.size()) != wk:
				diff.append("KEY.DB")
		var editors := [0, 1] if r[0] == 0 and r[1] else []
		if str(editors) != str(_ints(c["editors"])):
			diff.append("line editors %s (original %s)" % [str(editors), str(c["editors"])])
		if st["messages"] != int(c["messages"]) or str(st["asked"]) != str(c["asked"]):
			diff.append("dialogs %s (original %s)" % [str(st["asked"]), str(c["asked"])])
		for s in 2:
			var t := a if s == 0 else b
			var want_r: Array = c["rosters"][s]
			var got = Trade.roster(teams, key, t)
			if (got == null) != (int(want_r[0]) != 0):
				diff.append("roster %d result" % s)
			elif got != null:
				var e := _hex(want_r[1])
				for i in 28:
					var g: Array = got[i]
					var pos := e[i * 0x16]
					if (g[0] == "" and pos != 0) or (g[0] != "" and g[0].unicode_at(0) != pos):
						diff.append("roster %d entry %d position" % [s, i])
						break
					if pos != 0 and (g[1] != e[i * 0x16 + 1] or g[2] != e[i * 0x16 + 2]
							or g[3] != Trade._cstr(e, i * 0x16 + 3)):
						diff.append("roster %d entry %d: %s (original %s)" % [s, i, str(g), Trade._cstr(e, i * 0x16 + 3)])
						break
		if diff.is_empty():
			ok += 1
		elif shown < 6:
			shown += 1
			fail("trade case %d: %s" % [cases.find(c), ", ".join(diff.slice(0, 4))])
	print("golden trades: %d / %d" % [ok, cases.size()])
	# password_scramble
	var sc: Array = _golden("trades").get("scrambles", [])
	var sok := 0
	for c: Array in sc:
		var f := _hex(c[0])
		League.password_scramble(f, 0, int(c[1]))
		if f.hex_encode() == str(c[2]):
			sok += 1
		elif sok + 5 > sc.size():
			fail("password_scramble %s key %d: %s (original %s)" % [c[0], int(c[1]), f.hex_encode(), c[2]])
	if sc.is_empty() or sok != sc.size():
		fail("golden password_scramble: %d / %d" % [sok, sc.size()])
	print("golden password_scramble: %d / %d" % [sok, sc.size()])
	# create_player_form (the Central Registry's new skater)
	var cf: Array = _golden("registry").get("create_player_form", [])
	var cok := 0
	var cshown := 0
	for c: Array in cf:
		PlayerForm.seed = int(c[0])
		var car := PlayerForm.create_player_form(str(c[1]).unicode_at(0), _hex(c[2]))
		if car.hex_encode() == str(c[3]) and PlayerForm.seed == int(c[4]):
			cok += 1
		elif cshown < 5:
			cshown += 1
			fail("create_player_form %s %s: %s (original %s)" % [c[1], c[2], car.hex_encode(), c[3]])
	if cf.is_empty() or cok != cf.size():
		fail("golden create_player_form: %d / %d" % [cok, cf.size()])
	print("golden create_player_form: %d / %d" % [cok, cf.size()])

func _awards_diff(c: Dictionary) -> Array:
	var diff := []
	for i in 11:
		if Awards.keys[i].hex_encode() != str(c["keys"][i]):
			diff.append("%s key %s (original %s)" % [Awards.NAMES[i], Awards.keys[i].hex_encode(), c["keys"][i]])
		var want := str(c["records"][i])
		var rec: PackedByteArray = Awards.easn_record() if i == 9 else Awards.stats[i]
		if want != "" and rec.hex_encode() != want:
			diff.append("%s record %s (original %s)" % [Awards.NAMES[i], rec.hex_encode(), want])
	if int(Awards.easn_skater) != int(c["easn_skater"]):
		diff.append("easn skater %d (original %d)" % [int(Awards.easn_skater), int(c["easn_skater"])])
	if Awards.presidents.hex_encode() != str(c["presidents"]):
		diff.append("presidents")
	if Awards.stanley.hex_encode() != str(c["stanley"]):
		diff.append("stanley")
	var names := PackedByteArray()
	for n: PackedByteArray in Awards.team_names:
		names.append_array(n)
	if names.hex_encode() != str(c["names"]):
		diff.append("team names")
	return diff

## the statistics screens up to their drawing (sorts.json "screens"): the leaders (stats_table), a
## team table (team_stats_screen) and a team's roster (player_stats_screen) gathered from the
## case's files by StatsSort; the elements in their order, their records, keys and values compared
func _stats_screens_golden(cases: Array) -> void:
	if cases.is_empty():
		fail("golden statistics screens missing")
		return
	var per := {}
	var ok := 0
	var shown := 0
	for c: Dictionary in cases:
		var league := int(c["league"]) != 0
		var playoffs := int(c["playoffs"]) != 0
		var compact := _hex(c["teams"])
		var stride := 0x2e8 if league else 0x4c
		var team_file := PackedByteArray()
		team_file.resize(28 * stride)
		for t in 28:
			for i in 0x4c:
				team_file[t * stride + i] = compact[t * 0x4c + i]
		var keys := _hex(c["keys"])
		var stats := _hex(c["stats"])
		var screen := str(c["screen"])
		var diff := []
		var name := screen
		match screen:
			"leaders":
				var kind := int(c["kind"])
				name = "leaders %d" % kind
				var r := StatsSort.leaders(kind, playoffs, league, team_file, keys, stats)
				var st: StatsSort = r["sorter"]
				var order: Array = r["order"]
				if str(order) != str(_ints(c["order"])):
					diff.append("order %s (original %s)" % [str(order), str(c["order"])])
				else:
					var size := 0x36 if kind >= 8 else 0x2f
					var table := st.goalies if kind >= 8 else st.skaters
					for i in order.size():
						var e: int = order[i]
						if (r["keys"][e] as PackedByteArray).hex_encode() != str(c["keys_out"][i]):
							diff.append("key of %d" % e)
						if table.slice(e * size, e * size + size).hex_encode() != str(c["records"][i]):
							diff.append("record of %d" % e)
						if kind == 7 and st.values[e] != int(c["values"][i]):
							diff.append("value of %d: %d (original %d)" % [e, st.values[e], int(c["values"][i])])
			"teams":
				var kind := int(c["kind"])
				name = "teams %d" % kind
				var sched := PackedByteArray()
				sched.resize(0x199c)
				sched.append_array(_hex(c["sched"]))
				var r := StatsSort.team_table(kind, playoffs, league, team_file, sched)
				var st: StatsSort = r["sorter"]
				var order: Array = r["order"]
				var want: Array = _ints(c["order"])
				if kind == 5 and not playoffs and not league:
					want = range(want.size())        # (not sorted: the lists are the original's)
				if str(order) != str(want):
					diff.append("order %s (original %s)" % [str(order), str(c["order"])])
				if str(r["teams"]) != str(_ints(c["team_list"])):
					diff.append("teams %s (original %s)" % [str(r["teams"]), str(c["team_list"])])
				if int(r["count"]) != int(c["count"]) and order.size() > 0:
					diff.append("rows %d (original %d)" % [int(r["count"]), int(c["count"])])
				for e in order.size():
					if st.teams.slice(e * 0x4c, e * 0x4c + 0x4c).hex_encode() != str(c["records"][e]):
						diff.append("record of %d" % e)
					if kind >= 2 and st.values[e] != int(c["values"][e]):
						diff.append("value of %d: %d (original %d)" % [e, st.values[e], int(c["values"][e])])
				if kind == 5 and order.size() > 0:
					var n := 8 if playoffs else (12 if league else 14)
					for side in ["west", "east"]:
						var got: Array = r[side]
						var orig: Array = _ints(c[side])
						var m := mini(n, got.size())
						if str(got.slice(0, m)) != str(orig.slice(0, m)):
							diff.append("%s %s (original %s)" % [side, str(got), str(orig.slice(0, n))])
			"roster":
				var team_rec := _hex(c["roster_teams"])
				var r := StatsSort.roster(team_rec, playoffs, league, keys, stats)
				var st: StatsSort = r["sorter"]
				for k in ["skaters", "goalies", "skater_roster", "goalie_roster"]:
					if str(r[k]) != str(_ints(c[k])):
						diff.append("%s %s (original %s)" % [k, str(r[k]), str(c[k])])
				for e in (r["skaters"] as Array).size():
					if st.skaters.slice(e * 0x2f, e * 0x2f + 0x2f).hex_encode() != str(c["skater_records"][e]):
						diff.append("skater record %d %s (original %s)" % [e, st.skaters.slice(e * 0x2f, e * 0x2f + 0x2f).hex_encode(), c["skater_records"][e]])
				for e in (r["goalies"] as Array).size():
					if st.goalies.slice(e * 0x36, e * 0x36 + 0x36).hex_encode() != str(c["goalie_records"][e]):
						diff.append("goalie record %d %s (original %s)" % [e, st.goalies.slice(e * 0x36, e * 0x36 + 0x36).hex_encode(), c["goalie_records"][e]])
				for rr in 28:
					var kk = r["keys"][rr]
					if kk != null and (kk as PackedByteArray).hex_encode() != str(c["keys_out"][rr]):
						diff.append("key of roster %d" % rr)
		if not per.has(name):
			per[name] = [0, 0]
		if diff.is_empty():
			ok += 1
			per[name][0] += 1
		else:
			per[name][1] += 1
			if shown < 8:
				shown += 1
				fail("statistics screen %s (league %d, play-offs %d): %s" % [name, int(league), int(playoffs), ", ".join(diff.slice(0, 6))])
	var parts := []
	for n in per:
		parts.append("%s %d/%d" % [n, per[n][0], per[n][0] + per[n][1]])
	print("golden statistics screens: %d / %d (%s)" % [ok, cases.size(), ", ".join(parts)])

## the statistics pages (StatsScreens) on the installation's files: every table has a cell under each
## header and something to open behind each row, the tabs reach every table, the sources go round, and
## the text for the file holds the page
func stats_pages_tests() -> void:
	var gf := _make_gf()
	if not gf.available():
		skip_needs_game_files("statistics pages")
		return
	var keep := [Session.stats_playoffs, Session.stats_league, Session.stats_dir, Session.league, Session.league_name]
	Session.stats_dir = ""
	Session.league = null
	var fe := FrontEnd.new()
	fe.scr = Screen8.new()
	var st := StatsScreens.new(fe)
	var files := {}
	for n in ["carteams.db", "teams.db", "career.db", "season.db", "key.db", "att.db", "lssched.db"]:
		files["/" + n] = gf.read_raw(n)
	for playoffs in [false, true]:
		st.set_source(playoffs, false)
		st._files = files.duplicate()
		for view: String in StatsScreens.VIEWS:
			for tab in StatsScreens.VIEWS[view].size():
				_stats_page(st, view, tab)
	if st.next_source() != [false, false]:
		fail("statistics: the play-offs are not followed by the season without a league")
	Session.league = League.new()
	Session.league_name = "ABC"
	if st.sources().size() != 4 or st.next_source() != [false, true] or st.source_title("", true, true) != '"ABC" Playoffs':
		fail("statistics: a league's season and play-offs are not offered")
	# the season's numbers as the original wrote them
	Session.league = null
	st.set_source(false, false)
	st._files = files.duplicate()
	var want := {"standings": ["Calgary", "84", "42", "29", "13", "302", "256", "97", ".577"],
		"teams": ["Western Conference"], "skaters": ["#99 Wayne Gretzky", "Los Angeles", "C", "81", "38", "92", "130"],
		"goalies": ["#39 Dominik Hasek", "Buffalo", "G", "58", "3358", "109", "1.95"]}
	for view: String in want:
		if st.view_table(view, 0)["cells"][0] != want[view]:
			fail("statistics %s: %s" % [view, str(st.view_table(view, 0)["cells"][0])])
	var card := st.card_page(st.leaders_table(8)["ids"][0])
	if card["title"] != "#39 Dominik Hasek, Goaltender, Buffalo" or card["ratings"].size() != 15 or card["table"]["cells"].size() != 2:
		fail("statistics card: %s, %d ratings" % [card["title"], card["ratings"].size()])
	Session.stats_playoffs = keep[0]
	Session.stats_league = keep[1]
	Session.stats_dir = keep[2]
	Session.league = keep[3]
	Session.league_name = keep[4]
	fe.scr.free()
	fe.free()
	gf.free()
	print("statistics pages: %d views ok" % StatsScreens.VIEWS.size())

func _stats_page(st: StatsScreens, view: String, tab: int) -> void:
	var p := st.view_page(view, tab, 2)
	var t: Dictionary = p["table"]
	var name := "statistics %s, %s" % [view, p["tabs"][tab]]
	var text := st.view_text(view, tab, 2)
	if p["tab"] != tab or t["cells"].size() != t["ids"].size() or StatsScreens.step(t["ids"], -1, 1) < 0:
		fail(name + ": nothing to choose")
		return
	if t["active"] < 1 or t["active"] >= t["headers"].size():
		fail(name + ": no column it is sorted by")
	for i in t["cells"].size():
		var r: Array = t["cells"][i]
		if r.size() != (1 if t["ids"][i] == null else t["headers"].size()):
			fail("%s: %d cells under %d headers" % [name, r.size(), t["headers"].size()])
			return
		if not text.contains(r[0]) or not text.contains(r[-1]):
			fail(name + ": the file lacks " + r[0])
			return

## league_sim_game (league.json): the statistical game of two computer teams on the league files
## the game ships, compared byte by byte (SEASON, CAREER, KEY, TEAMS, CARTEAMS), with the score, the
## rand() state and the line orders
func league_golden() -> void:
	var gf: Node = _make_gf()
	if not gf.available():
		skip_needs_game_files("league season / play-offs")
		return
	var need := missing_golden(["league"])
	if need != "":
		skip_tier2("league season / play-offs", need)
		return
	tier2_ran += 1
	var data := _golden("league")
	var cases: Array = data.get("league", [])
	if cases.is_empty():
		fail("golden league data missing (tests/golden/league.json[.gz] has no \"league\")")
		return
	var base := {}
	for n in ["KEY", "CAREER", "CARTEAMS", "TEAMS", "SEASON"]:
		base[n] = gf.read_raw(n.to_lower() + ".db")
	var ok := 0
	var shown := 0
	for c: Dictionary in cases:
		var lg := League.new()
		for n in base:
			lg.files[n] = (base[n] as PackedByteArray).duplicate()
		var sched := PackedByteArray()
		sched.resize(2 + League.ALL_GAMES * 6)
		lg.files["SCHEDULE"] = sched
		var index := int(c["index"])
		lg.set_game(index, PackedByteArray(_ints(c["record"])))
		lg.option_flags = int(c["option_flags"])
		League.srand(int(c["seed"]))
		for t in 2:
			League.fwd_order[t] = _ints(c["fwd"][t])
			League.def_order[t] = _ints(c["def"][t])
		lg.sim_game(index, lg.files["CAREER"], int(c["forced"]))
		var want: Dictionary = c["after"]
		var diff := []
		for n in base:
			var got := _byte_diff(base[n], lg.files[n])
			if str(got) != str(_ints(want[n])):
				var w: Array = _ints(want[n])
				var at := 0
				while at < mini(got.size(), w.size()) and str(got[at]) == str(w[at]):
					at += 1
				diff.append("%s run %d: %s (original %s)" % [n, at, str(got.slice(at, at + 3)), str(w.slice(at, at + 3))])
				# (LEAGUE_DUMP=file.json: the port's runs of a failing file, to compare in full)
				if OS.get_environment("LEAGUE_DUMP") != "":
					var df := FileAccess.open(OS.get_environment("LEAGUE_DUMP"), FileAccess.WRITE)
					df.store_string(JSON.stringify(got))
		if str(Array(lg.game(index))) != str(_ints(want["record"])):
			diff.append("record %s (original %s)" % [str(lg.game(index)), str(want["record"])])
		if League._seed != int(want["rand"]):
			diff.append("rand state")
		if str(League.fwd_order) != str(_ints(want["fwd"])) or str(League.def_order) != str(_ints(want["dfn"])):
			diff.append("line orders %s %s (original %s %s)" % [str(League.fwd_order), str(League.def_order), str(want["fwd"]), str(want["dfn"])])
		if diff.is_empty():
			ok += 1
		elif shown < 10:
			shown += 1
			fail("league_sim_game %d %s forced %d: %s" % [index, str(c["record"]), int(c["forced"]), ", ".join(diff)])
	# the scores around the league: league_scores_init, then league_scores_advance period by period
	var sc: Array = data.get("scores", [])
	var s_ok := 0
	var s_shown := 0
	for c: Dictionary in sc:
		League.srand(int(c["seed"]))
		var home := int(c["home"])
		LeagueScores.init(home, int(c["away"]))
		var steps: Array = c["steps"]
		var bad := _scores_diff(steps[0])
		var periods: Array = c["periods"]
		for i in periods.size():
			if bad != "":
				break
			LeagueScores.advance(int(periods[i]), home)
			bad = _scores_diff(steps[i + 1])
			if bad != "":
				bad = "after period %d: %s" % [int(periods[i]), bad]
		if bad == "":
			s_ok += 1
		elif s_shown < 10:
			s_shown += 1
			fail("league scores %d-%d seed %d: %s" % [home, int(c["away"]), int(c["seed"]), bad])
	# the play-off seeding: schedule_rank_teams on random standings, playoff_make_round1
	var pc: Array = data.get("playoffs", [])
	var p_ok := 0
	var p_shown := 0
	for c: Dictionary in pc:
		var lg := League.new()
		var teams: PackedByteArray = (base["TEAMS"] as PackedByteArray).duplicate()
		var stand: Array = c["standings"]
		for t in 26:
			var v: Array = _ints(stand[t])
			teams[t * League.TEAM + 0x29] = v[0]
			teams[t * League.TEAM + 0x2b] = v[1]
			teams.encode_u16(t * League.TEAM + 0x2c, v[2])
			teams.encode_u16(t * League.TEAM + 0x2e, v[3])
		var before := teams.duplicate()
		lg.files["TEAMS"] = teams
		lg.pinfo.resize(League.PINFO_SIZE)
		for t: int in _ints(c["humans"]):
			lg.pinfo[0x20 + t * 0x1e + 0x17] = 1
		var order := lg.rank_teams()
		var bad := ""
		if str(order) != str(_ints(c["order"])):
			bad = "order %s (original %s)" % [str(order), str(c["order"])]
		else:
			var po := PackedByteArray()
			po.resize(15 * 42)
			po.fill(0xff)
			lg.make_round1(order, po, int(c["n"]))
			var want: Dictionary = c["after"]
			if po.hex_encode() != str(want["po"]):
				bad = "play-off games %s (original %s)" % [po.hex_encode().left(96), str(want["po"]).left(96)]
			elif str(_byte_diff(before, lg.files["TEAMS"])) != str(_ints(want["TEAMS"])):
				bad = "TEAMS %s (original %s)" % [str(_byte_diff(before, lg.files["TEAMS"])).left(200), str(want["TEAMS"]).left(200)]
		if bad == "":
			p_ok += 1
		elif p_shown < 10:
			p_shown += 1
			fail("league play-offs humans %s n %d: %s" % [str(c["humans"]), int(c["n"]), bad])
	# the first round: seeded, some games played, the rest simulated (playoff_round1_done)
	var rc: Array = data.get("rounds", [])
	var r_ok := 0
	var r_shown := 0
	for c: Dictionary in rc:
		var lg := League.new()
		for n in base:
			lg.files[n] = (base[n] as PackedByteArray).duplicate()
		var teams: PackedByteArray = lg.files["TEAMS"]
		var stand: Array = c["standings"]
		for t in 26:
			var v: Array = _ints(stand[t])
			teams[t * League.TEAM + 0x29] = v[0]
			teams[t * League.TEAM + 0x2b] = v[1]
			teams.encode_u16(t * League.TEAM + 0x2c, v[2])
			teams.encode_u16(t * League.TEAM + 0x2e, v[3])
		var before := teams.duplicate()
		var sched := PackedByteArray()
		sched.resize(2 + League.ALL_GAMES * 6)
		sched.fill(0xff)
		lg.files["SCHEDULE"] = sched
		lg.pinfo.resize(League.PINFO_SIZE)
		lg.option_flags = int(c["option_flags"])
		var n := int(c["n"])
		var po := PackedByteArray()
		po.resize(15 * 42)
		po.fill(0xff)
		lg.make_round1(lg.rank_teams(), po, n)
		for p: Array in _ints(c["played"]):
			po[p[0] * 42 + p[1] * 6 + 4] = p[2]
			po[p[0] * 42 + p[1] * 6 + 5] = p[3]
		League.srand(int(c["seed"]))
		for t in 2:
			League.fwd_order[t] = _ints(c["fwd"][t])
			League.def_order[t] = _ints(c["def"][t])
		lg.round_done(po, 0, 8, lg.files["CAREER"])
		var want: Dictionary = c["after"]
		var bad := []
		# then the later rounds, compared after every step (playoff_make_round2, round2_done ...)
		var steps: Array = want.get("steps", [])
		var names := ["round1_done", "make_round2", "round2_done", "make_round3", "round3_done", "make_final", "final_done"]
		for i in steps.size():
			if i > 0:
				if i % 2 == 1:
					lg.make_next_round(po, (i + 1) / 2)
				else:
					var rs: Array = League.ROUND_SERIES[i / 2]
					lg.round_done(po, rs[0], rs[1], lg.files["CAREER"])
			if po.hex_encode() != str(steps[i]):
				var at := 0
				var got_hex := po.hex_encode()
				var want_hex := str(steps[i])
				while at < got_hex.length() and got_hex[at] == want_hex[at]:
					at += 1
				bad.append("after %s: series %d game %d %s (original %s)" % [names[i], at / 84, (at % 84) / 12,
					got_hex.substr(at / 84 * 84, 84), want_hex.substr(at / 84 * 84, 84)])
				break
		if bad.is_empty() and steps.is_empty() and po.hex_encode() != str(want["po"]):
			bad.append("play-off games %s (original %s)" % [po.hex_encode().left(120), str(want["po"]).left(120)])
		for nm in ["SEASON", "CAREER", "KEY", "CARTEAMS"]:
			if str(_byte_diff(base[nm], lg.files[nm])) != str(_ints(want[nm])):
				bad.append(nm)
		if str(_byte_diff(before, lg.files["TEAMS"])) != str(_ints(want["TEAMS"])):
			bad.append("TEAMS")
		if League._seed != int(want["rand"]):
			bad.append("rand state")
		if bad.is_empty():
			r_ok += 1
		elif r_shown < 10:
			r_shown += 1
			fail("league round 1 n %d: %s" % [n, ", ".join(bad)])
	print("golden league: league_sim_game %d / %d, league_scores %d / %d, play-off seeding %d / %d, round 1 %d / %d" % [ok, cases.size(), s_ok, sc.size(), p_ok, pc.size(), r_ok, rc.size()])
	print("golden league: ", _records_golden(data.get("records", []), base))
	print("golden league: ", _days_golden(data.get("days", []), base, gf))

static func _sha1(b: PackedByteArray) -> String:
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_SHA1)
	ctx.update(b)
	return ctx.finish().hex_encode()

## whole seasons of a league (league.json "days"): League.build_schedule, then the human teams'
## games given their scores (the games played, trim_series in the play-offs) and League.play_day for
## the team (mode 2) and for everybody (mode 7), or for everybody alone when no human game is left;
## after every call TEAMS, SEASON and SCHEDULE (SHA-1), the rand() state, the line orders and
## the awards (season_over) as the original left them
func _days_golden(chains: Array, base: Dictionary, gf: Node) -> String:
	if chains.is_empty():
		fail("golden league days data missing")
		return ""
	var sched: PackedByteArray = gf.read_raw("schedule.db")
	var ok := 0
	var total := 0
	for c: Dictionary in chains:
		var lg := League.new()
		for n in ["TEAMS", "CARTEAMS", "KEY", "CAREER", "SEASON"]:
			lg.files[n] = (base[n] as PackedByteArray).duplicate()
		lg.files["SCHEDULE"] = sched.duplicate()
		lg.pinfo = League.pinfo_create(_ints(c["humans"]))
		lg.option_flags = int(c["option_flags"])
		League.srand(int(c["seed"]))
		lg.build_schedule(int(c["random"]) != 0)
		for t in 2:
			League.fwd_order[t] = _ints(c["fwd"][t])
			League.def_order[t] = _ints(c["def"][t])
		var bad := ""
		var steps: Array = c["steps"]
		for si in steps.size():
			var st: Dictionary = steps[si]
			total += 1
			var pre: Array = st["pre"]
			if not pre.is_empty():
				lg.set_game(int(pre[0]), PackedByteArray(_ints(pre[1])))
			if int(st["gp"]) >= 0:
				lg.set_games_played(int(st["gp"]))
			if int(st["trim"]) >= 0:
				lg.trim_series(int(st["trim"]))
			var awards := 0
			var calls: Array = st["calls"]
			for ci in calls.size():
				var call: Array = calls[ci]
				lg.season_over = false
				lg.play_day(int(call[0]), int(call[1]), int(call[2]))
				if lg.season_over:
					awards += 1
				# (after the team's day: the human teams' standings of the game, season_record_result)
				if ci == 0 and st.has("standings"):
					var tm: PackedByteArray = lg.files["TEAMS"]
					_byte_apply(tm, st["standings"])
					lg.files["TEAMS"] = tm
			var want = st["after"]
			if want == null:
				total -= 1
				continue
			var diff := []
			for n in ["TEAMS", "SEASON", "SCHEDULE"]:
				if _sha1(lg.files[n]) != str(want[n]):
					diff.append(n)
			if League._seed != int(want["rand"]):
				diff.append("rand state")
			if str(League.fwd_order) != str(_ints(want["fwd"])) or str(League.def_order) != str(_ints(want["dfn"])):
				diff.append("line orders")
			var w_awards := 0
			for call: Array in st["calls"]:
				w_awards += int(call[4])
			if awards != w_awards:
				diff.append("awards %d (original %d)" % [awards, w_awards])
			if not diff.is_empty():
				bad = "humans %s step %d (calls %s, games played %d): %s" % [str(c["humans"]), si, str(st["calls"]), lg.games_played(), ", ".join(diff)]
				# (LEAGUE_DUMP=dir: the port's files at the failing step)
				if OS.get_environment("LEAGUE_DUMP") != "" and not FileAccess.file_exists(OS.get_environment("LEAGUE_DUMP").path_join("TEAMS.DB")):
					for n in ["TEAMS", "SEASON", "SCHEDULE"]:
						var df := FileAccess.open(OS.get_environment("LEAGUE_DUMP").path_join(n + ".DB"), FileAccess.WRITE)
						df.store_buffer(lg.files[n])
				break
			ok += 1
		if bad != "":
			fail("league days: " + bad)
	return "league days %d / %d steps of %d seasons" % [ok, total, chains.size()]

## the byte runs of a golden file diff ([offset, hex]) into b
static func _byte_apply(b: PackedByteArray, runs: Array) -> void:
	for run: Array in runs:
		var bytes: PackedByteArray = str(run[1]).hex_decode()
		for i in bytes.size():
			b[int(run[0]) + i] = bytes[i]

## season_record_result (league.json "records", League.record_result): a human team's game into
## TEAMS.DB and SEASON.DB, compared byte by byte
func _records_golden(cases: Array, base: Dictionary) -> String:
	if cases.is_empty():
		fail("golden season_record_result data missing")
		return ""
	var ok := 0
	var shown := 0
	for c: Dictionary in cases:
		var lg := League.new()
		for n in ["TEAMS", "KEY", "SEASON"]:
			lg.files[n] = (base[n] as PackedByteArray).duplicate()
		for n in ["TEAMS", "SEASON"]:
			_byte_apply(lg.files[n], c["before"][n])
		var sim := Sim.new()
		for t in 2:
			var f: Dictionary = c["teams"][t]
			var team: Team = sim.teams[t]
			team.reset_stats()
			team.goals = int(f["goals"])
			team.pp_goals = int(f["pp_goals"])
			team.power_plays = int(f["power_plays"])
			team.penalty_minutes = int(f["penalty_minutes"])
			team.goalie_request = int(f["goalie_request"])
			var info := Database.TeamInfo.new()
			info.line_table = PackedByteArray(_ints(f["line_table"]))
			team.info = info
			for r in 25:
				team.player_stats[r] = PackedInt32Array(_ints(f["stats"][r]))
			for g in 3:
				team.goalie_stats[g] = PackedInt32Array(_ints(f["goalie_stats"][g]))
		sim.stars = []
		for st: Array in c["stars"]:
			sim.stars.append([int(st[0]), int(st[1])])
		sim.gs_records = []
		for e: Array in c["summary"]:
			sim.gs_records.append(PackedByteArray(_ints(e)))
		lg.record_result(int(c["team"]), int(c["side"]), int(c["index"]), sim)
		var want: Dictionary = c["after"]
		var diff := []
		for n in ["TEAMS", "SEASON"]:
			var got := _byte_diff(base[n], lg.files[n])
			var w: Array = _ints(want[n])
			if str(got) != str(w):
				var at := 0
				while at < mini(got.size(), w.size()) and str(got[at]) == str(w[at]):
					at += 1
				diff.append("%s run %d: %s (original %s)" % [n, at, str(got.slice(at, at + 3)), str(w.slice(at, at + 3))])
		if int(want["ret"]) != 0:
			diff.append("the original failed (%d)" % int(want["ret"]))
		if diff.is_empty():
			ok += 1
		elif shown < 10:
			shown += 1
			fail("season_record_result team %d side %d game %d: %s" % [int(c["team"]), int(c["side"]), int(c["index"]), ", ".join(diff)])
	return "season_record_result %d / %d" % [ok, cases.size()]

static func _scores_diff(want: Dictionary) -> String:
	var games := []
	var status := []
	var goals := []
	for g: Array in LeagueScores.games:
		games.append([int(g[0]), int(g[1])])
		status.append(int(g[2]))
		goals.append([int(g[3]), int(g[4])])
	if str(games) != str(_ints(want["games"])):
		return "games %s (original %s)" % [str(games), str(want["games"])]
	if str(status) != str(_ints(want["status"])) or str(goals) != str(_ints(want["goals"])):
		return "status %s goals %s (original %s %s)" % [str(status), str(goals), str(want["status"]), str(want["goals"])]
	if League._seed != int(want["rand"]):
		return "rand state"
	return ""
