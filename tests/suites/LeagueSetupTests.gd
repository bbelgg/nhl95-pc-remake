extends "res://tests/TestSuite.gd"
## LeagueSetupTests: split out of the former single-file tests/run_tests.gd.
## The runner (tests/run_tests.gd) calls the entry points in the original order.

## the menus' picture as a 640x480 backdrop keeps the dialog palette entries readable
func _nl_backdrop() -> void:
	var e := PhotoBg.build(PhotoBg.GEM_MAIN, 640, 480, {})
	if e.is_empty():
		fail("league backdrop build failed")
		return
	var pal: PackedByteArray = e["pal"]
	for i in PhotoBg.UI_RESERVED:
		if pal[i * 3] != i >> 2 or pal[i * 3 + 1] != i >> 2 or pal[i * 3 + 2] != i >> 2:
			fail("league backdrop moved dialog DAC at %d" % i)
			return
	PhotoBg.clear_cache()
	print("new league: setup backdrop + dialog palette ok")

## shared League Settings definitions, cycling, and runtime mapping
func _nl_setup_settings() -> void:
	var defs = LeagueSetup.setting_defs()
	var keys := []
	for d in defs:
		keys.append((d as Dictionary)["key"])
	if keys != ["pen", "off", "lines", "twoline", "inj",
			"camera", "period", "series", "goalie", "goalie_rebounds",
			"shot_power", "speed", "pass_speed", "over_glass",
			"music", "sound", "speech"]:
		fail("settings keys/order %s" % str(keys))
		return
	if keys.has("shot_hesitation") or keys.has("pass_hesitation"):
		fail("stance rows belong in Team Settings, not League Setup %s" % str(keys))
		return
	for d in defs:
		var dd := d as Dictionary
		if ((dd["options"] as Array).size() < 2 or str(dd["label"]).is_empty()):
			fail("setting def %s" % str(dd))
			return
	# defaults mirror the session triple, every option wraps both ways
	var st = LeagueSetup.default_state(0x7bff, false, MatchSettings.CAM_CLOSE)
	# normalized: the fighting bit (unused) and the per-game season bit are not
	# modeled; period uses the 7-option selector (default 20), series the
	# 0x7000 best-of-7 form
	if LeagueSetup.flags_for(st) != 0x79df or LeagueSetup.line_auto_for(st) \
			or LeagueSetup.camera_for(st) != MatchSettings.CAM_CLOSE:
		fail("settings default mapping %x" % LeagueSetup.flags_for(st))
		return
	var st2 = LeagueSetup.default_state(0x7bff, true, MatchSettings.CAM_FAR)
	if LeagueSetup.flags_for(st2) != 0x79df or not LeagueSetup.line_auto_for(st2) \
			or LeagueSetup.camera_for(st2) != MatchSettings.CAM_FAR:
		fail("Auto line changes lost")
		return
	for tc in [["pen", 1], ["lines", 0], ["lines", 2], ["camera", 2],
			["period", 6], ["series", 3], ["series", 0]]:
		var n: int = {"pen": 2, "lines": 3, "camera": 3, "period": 7, "series": 4}[tc[0]]
		var s := {"pen": 0, "off": 0, "lines": 1, "twoline": 0, "inj": 0,
			"music": 0, "sound": 0, "speech": 0, "camera": 0, "period": 0, "series": 0}
		s[tc[0]] = tc[1]
		if LeagueSetup.cycle_setting(s, tc[0], 1) != (tc[1] + 1) % n \
				or int(s[tc[0]]) != (tc[1] + 1) % n:
			fail("cycle %s forward" % tc[0])
			return
		s[tc[0]] = tc[1]
		if LeagueSetup.cycle_setting(s, tc[0], -1) != (tc[1] - 1 + n) % n \
				or int(s[tc[0]]) != (tc[1] - 1 + n) % n:
			fail("cycle %s backward" % tc[0])
			return
	# every flag bit round-trips through state and back
	var st3 = LeagueSetup.default_state(0, false, 0)
	st3["pen"] = 1
	st3["lines"] = 2
	st3["period"] = 6
	st3["series"] = 3
	st3["camera"] = 2
	if LeagueSetup.flags_for(st3) != (1 | 4 | 0x800 | 0x7000) \
			or not LeagueSetup.line_auto_for(st3) or LeagueSetup.camera_for(st3) != 2:
		fail("settings mapping %x" % LeagueSetup.flags_for(st3))
		return
	var st4 = LeagueSetup.default_state(LeagueSetup.flags_for(st3), LeagueSetup.line_auto_for(st3), LeagueSetup.camera_for(st3))
	for k in LeagueSetup.SETTING_KEYS:
		if int(st4[k]) != int(st3[k]):
			fail("settings round-trip %s" % k)
			return
	print("new league: shared settings defs/cycle/mapping ok")

## pinfo user records: rows, duplicates, assign/clear byte layout, controller rules
func _nl_setup_users() -> void:
	if LeagueSetup.team_row("Boston", "") != "Boston - CPU" \
			or LeagueSetup.team_row("Boston", "AL") != "Boston - AL":
		fail("team row text")
		return
	var p := League.pinfo_create([])
	LeagueSetup.assign_user(p, 4, "AL", "pw")
	LeagueSetup.assign_user(p, 6, "BO", "")
	if LeagueSetup.team_user(p, 4) != "AL" or LeagueSetup.team_user(p, 1) != "" \
			or League.password_text(p, 0x20 + 4 * 0x1e + 0xb, 4) != "pw" \
			or League.password_text(p, 0x20 + 6 * 0x1e + 0xb, 6) != "":
		fail("assign_user bytes")
		return
	if p[0x20 + 4 * 0x1e + 0x17] != 1 or LeagueSetup.controller_options(p) != ["AL", "BO"]:
		fail("human flags/options")
		return
	if not LeagueSetup.name_taken(p, "al", 6) or LeagueSetup.name_taken(p, "AL", 4) \
			or LeagueSetup.name_taken(p, "CY", 4):
		fail("duplicate detection")
		return
	LeagueSetup.clear_user(p, 4)
	if LeagueSetup.team_user(p, 4) != "" or p[0x20 + 4 * 0x1e + 0x17] != 0 \
			or LeagueSetup.controller_options(p) != ["BO"]:
		fail("clear_user")
		return
	if LeagueSetup.controller_options(League.pinfo_create([])) != []:
		fail("empty controller options")
		return
	print("new league: user records/duplicates/controller rules ok")

## league setup screen state machine: columns, wrap, scroll, add/remove/tokens
func _nl_setup_run() -> void:
	var teams := [{"idx": 0, "name": "Aaa"}, {"idx": 1, "name": "Bbb"}, {"idx": 2, "name": "Ccc"}]
	# original: A cycles 0<->1, Done validates humans, claim/cpu tokens
	var r = LeagueSetup.make_run(LeagueSetup.SETUP_ORIGINAL, teams, 0x7bff, false, 1)
	if r.active_col != 0 or r.right_rows() != ["Aaa - CPU", "Bbb - CPU", "Ccc - CPU", "Done"]:
		fail("original rows %s" % str(r.right_rows()))
		return
	if r.press_a() != "" or r.active_col != 1:
		fail("A did not enter teams col")
		return
	if r.press_a() != "" or r.active_col != 0:
		fail("A did not cycle back")
		return
	r.active_col = 1
	r.team_cursor = 3
	if r.press_c() != "" or r.notice == "":
		fail("empty original Done should validate humans")
		return
	r.assign(1, "AL", "")
	if r.right_rows()[1] != "Bbb - AL" or r.count != 1:
		fail("claim suffix/count")
		return
	r.team_cursor = 3
	if r.press_c() != "done":
		fail("Done with a human should proceed")
		return
	r.team_cursor = 0
	if r.press_b() != "":
		fail("B on the last human must stay silent")
		return
	r.assign(0, "BO", "")
	r.team_cursor = 0
	if r.press_b() != "cpu 0":
		fail("B with two humans should offer CPU")
		return
	r.set_cpu(0)
	if r.right_rows()[0] != "Aaa - CPU" or r.count != 1:
		fail("set_cpu")
		return
	r.team_cursor = 2
	if r.press_c() != "claim 2":
		fail("C should claim team 2")
		return
	r.up_down(1)
	if r.team_cursor != 3:
		fail("cursor wrap to Done")
		return
	# custom: selector wraps, dupes refused, remove works, 3-col A cycle
	var c = LeagueSetup.make_run(LeagueSetup.SETUP_CUSTOM, teams, 0x7bff, false, 1)
	if c.sched != {"conf": 1, "div": 1, "cgames": 1, "dgames": 1, "xgames": 1}:
		fail("schedule defaults %s" % str(c.sched))
		return
	if c.middle_rows() != ["Set: NHL 94-95 Original", "Team: Aaa", "Add all: 3 teams", "", "Schedule",
			"Conferences: 1", "Divisions: 1", "Conference Games: 1", "Division Games: 1",
			"Cross-Conference Games: 1"]:
		fail("middle schedule rows %s" % str(c.middle_rows()))
		return
	c.active_col = 1
	c.mid_cursor = 1
	c.sel_pos = 2
	c.left_right(1)
	if c.sel_pos != 0 or c.middle_rows()[1] != "Team: Aaa":
		fail("selector wrap %s" % str(c.middle_rows()))
		return
	c.left_right(-1)
	if c.sel_pos != 2:
		fail("selector wrap back")
		return
	# The middle Set row is selectable and chooses the list Team browses.
	# Switching keeps already-added teams with their source set; adding the
	# same source slot from the other set is allowed and gets a unique dest.
	c.set_options = [
		{"set": RosterSets.LEAGUE_ORIGINAL, "name": "NHL 94-95 Original", "mixed": false,
			"teams": [{"idx": 0, "name": "Aaa"}]},
		{"set": LEAGUE_NHL2627, "name": "NHL 26-27", "mixed": false,
			"teams": [{"idx": 0, "name": "Aaa (NHL 26-27)"}]},
	]
	c.set_pos = 0
	c.mid_cursor = 1
	c.sel_pos = 0
	c.press_c()
	if c.included != [{"idx": 0, "name": "Aaa", "mixed": true,
			"set": RosterSets.LEAGUE_ORIGINAL, "roster_set": RosterSets.ORIGINAL, "src": 0}]:
		fail("same-set source-aware add %s" % str(c.included))
		return
	# A single, still-source-aligned set needs no merged copy; the current
	# browse set must not decide the finished league's source.
	if c.primary_source_set() != RosterSets.LEAGUE_ORIGINAL \
			or c.needs_source_map() or not c.source_map().is_empty():
		fail("single-set source identity changed")
		return
	c.mid_cursor = 0
	c.left_right(1)
	if c.set_pos != 1 or c.set_name != "NHL 26-27" \
			or (c.teams[0] as Dictionary)["name"] != "Aaa (NHL 26-27)" \
			or c.selected_set_index() != LEAGUE_NHL2627 \
			or c.included.size() != 1 or c.uses_mixed_sources():
		fail("Set row reload lost the added team")
		return
	if c.primary_source_set() != RosterSets.LEAGUE_ORIGINAL \
			or c.needs_source_map():
		fail("browse set leaked into the added teams")
		return
	c.mid_cursor = 1
	c.sel_pos = 0
	c.press_c()
	if c.included.size() != 2 or not c.uses_mixed_sources() \
			or c.primary_source_set() != -1 or not c.needs_source_map() \
			or c.included[1]["idx"] != 1 or c.included[1]["set"] != LEAGUE_NHL2627:
		fail("cross-set add did not remap dest %s" % str(c.included))
		return
	var sm := c.source_map()
	if sm.size() != 2 or int((sm[0] as Dictionary)["set"]) != RosterSets.LEAGUE_ORIGINAL \
			or int((sm[1] as Dictionary)["set"]) != LEAGUE_NHL2627:
		fail("dynamic mixed source map %s" % str(sm))
		return
	# Removing teams switches the result back to the remaining source; a
	# remapped destination still needs the merged copy to keep its identity.
	c.remove_team(1)
	if c.primary_source_set() != RosterSets.LEAGUE_ORIGINAL \
			or c.needs_source_map() or not c.source_map().is_empty():
		fail("removal did not restore the single-source identity")
		return
	c.sel_pos = 0
	c.press_c()
	c.remove_team(0)
	if c.included.size() != 1 or c.included[0]["idx"] != 1 \
			or c.primary_source_set() != LEAGUE_NHL2627 \
			or not c.needs_source_map():
		fail("remapped single source lost its identity %s" % str(c.included))
		return
	sm = c.source_map()
	if sm.size() != 1 or int((sm[1] as Dictionary)["set"]) != LEAGUE_NHL2627 \
			or int((sm[1] as Dictionary)["src"]) != 0:
		fail("remapped single source map %s" % str(sm))
		return
	c.set_options = []
	c.teams = teams
	c.included.clear()
	c.sel_pos = 2
	# schedule rows cycle their own setting and never move team selection;
	# Divisions never drops below Conferences
	c.mid_cursor = 3
	c.left_right(1)
	if int(c.sched["conf"]) != 2 or int(c.sched["div"]) != 2 or c.sel_pos != 2:
		fail("conferences cycle leaked %s" % str(c.sched))
		return
	c.left_right(-1)
	if int(c.sched["conf"]) != 1 or int(c.sched["div"]) != 2:
		fail("conferences cycle back %s" % str(c.sched))
		return
	c.sched = LeagueSchedule.sched_default()
	c.mid_cursor = 4
	c.sched["div"] = 8
	c.left_right(1)
	if int(c.sched["div"]) != 1 or c.sel_pos != 2:
		fail("divisions wrap leaked")
		return
	c.sched = LeagueSchedule.sched_default()
	# C adds from the Team row only; schedule rows never touch the roster
	c.mid_cursor = 3
	if c.press_c() != "" or not c.included.is_empty():
		fail("C on a schedule row touched the roster")
		return
	c.mid_cursor = 1
	if c.press_c() != "" or c.included != [{"idx": 2}] or c.notice != "":
		fail("add team")
		return
	if c.press_c() != "" or c.notice == "" or c.included.size() != 1:
		fail("duplicate add needs feedback without dupes")
		return
	c.sel_pos = 0
	c.press_c()
	if c.included != [{"idx": 2}, {"idx": 0}]:
		fail("second add order %s" % str(c.included))
		return
	if c.right_rows() != ["Ccc - CPU - 1 - 1", "Aaa - CPU - 1 - 1", "Done"]:
		fail("right control/conf/div rows %s" % str(c.right_rows()))
		return
	if c.press_a() != "" or c.active_col != 2:
		fail("A should reach included col")
		return
	if c.press_a() != "" or c.active_col != 0:
		fail("A should wrap to settings")
		return
	# C on a team row opens its submenu instead of claiming
	c.active_col = 2
	c.inc_cursor = 0
	if c.press_c() != "" or c.sub_team != 2:
		fail("C on included should open the submenu")
		return
	if c.right_rows() != ["Control: CPU", "Conference: 1", "Division: 1"]:
		fail("submenu rows %s" % str(c.right_rows()))
		return
	# submenu Control claims, then shows the username
	if c.sub_press_c() != "subclaim 2":
		fail("submenu control should offer claim")
		return
	c.assign(2, "AL", "pw")
	if c.right_rows()[0] != "Control: AL":
		fail("submenu did not show the new user")
		return
	if c.sub_press_c() != "subcpu 2":
		fail("submenu control should offer CPU reset")
		return
	# X is ignored inside the submenu; Esc leaves it with state kept
	if c.press_x() != "":
		fail("X inside the submenu touched the roster")
		return
	c.up_down(1)
	if c.sub_cursor != 1:
		fail("submenu cursor did not move")
		return
	c.exit_sub()
	if c.sub_team != -1 or c.right_rows()[0] != "Ccc - AL - 1 - 1":
		fail("submenu exit lost state %s" % str(c.right_rows()))
		return
	c.set_cpu(2)
	c.inc_cursor = c._right_count() - 1
	if c.press_c() != "" or c.notice == "":
		fail("Done with no humans must validate")
		return
	c.assign(2, "AL", "pw")
	c.inc_cursor = 0
	c.remove_team(0)
	if c.included != [{"idx": 2}] or c.count != 1 or not c.overrides.is_empty():
		fail("remove cpu team %s" % str(c.included))
		return
	c.remove_team(2)
	if not c.included.is_empty() or c.count != 0 or LeagueSetup.team_user(c.pinfo, 2) != "" \
			or not c.overrides.is_empty():
		fail("remove human team orphans")
		return
	# LEFT/RIGHT in team columns must not touch settings or selector
	var v0: int = c.settings["pen"]
	c.active_col = 2
	c.left_right(1)
	if int(c.settings["pen"]) != v0 or c.sel_pos != 0:
		fail("team column LEFT/RIGHT leaked")
		return
	# middle cursor wraps over Set + Team + all teams + 5 schedule rows; Done validates them
	c.active_col = 1
	c.mid_cursor = 0
	c.up_down(-1)
	if c.mid_cursor != 7:
		fail("middle cursor wrap up")
		return
	c.up_down(1)
	if c.mid_cursor != 0:
		fail("middle cursor wrap down")
		return
	c.sched["conf"] = 3
	if c.validate_schedule() == "":
		fail("out-of-range conferences validated")
		return
	c.sched["conf"] = 1
	if c.validate_schedule() == "":
		fail("empty roster should not validate")
		return
	var d = LeagueSetup.make_run(LeagueSetup.SETUP_CUSTOM, teams, 0x7bff, false, 1)
	d.active_col = 1
	d.mid_cursor = 1
	d.press_c()
	d.sel_pos = 1
	d.press_c()
	d.assign(0, "AL", "")
	d.assign(1, "BO", "")
	d.active_col = 2
	d.inc_cursor = d._right_count() - 1
	if d.press_c() != "done":
		fail("valid custom Done blocked: %s" % d.notice)
		return
	print("new league: setup columns/add/remove/tokens ok")

## team submenu: conference/division cycling with wraparound and validity,
## manual picks surviving config changes, invalid-only reassignment
func _nl_submenu() -> void:
	var teams := []
	for i in 6:
		teams.append({"idx": i, "name": "T%02d" % i})
	var r = LeagueSetup.make_run(LeagueSetup.SETUP_CUSTOM, teams, 0x7bff, false, 1)
	r.active_col = 1
	r.mid_cursor = 1
	for k in 4:
		r.press_c()
		r.sel_pos += 1
	if r.included.size() != 4:
		fail("submenu setup adds")
		return
	r.sched = {"conf": 2, "div": 3, "cgames": 1, "dgames": 1, "xgames": 1}
	r.active_col = 2
	r.inc_cursor = 0
	r.press_c()
	if not r.in_submenu() or r.sub_team != 0:
		fail("submenu did not open")
		return
	# division map: 3 divisions over 2 conferences -> {1:0, 2:0, 3:1}
	if LeagueSchedule.division_confs(2, 3) != {1: 0, 2: 0, 3: 1} \
			or LeagueSchedule.division_confs(1, 8) != {1: 0, 2: 0, 3: 0, 4: 0, 5: 0, 6: 0, 7: 0, 8: 0} \
			or LeagueSchedule.division_confs(2, 1) != {1: 0}:
		fail("division map %s" % str(LeagueSchedule.division_confs(2, 3)))
		return
	if LeagueSchedule.conf_divisions(2, 3, 0) != [1, 2] or LeagueSchedule.conf_divisions(2, 3, 1) != [3]:
		fail("conference divisions")
		return
	# defaults follow the automatic split: 4 teams over 2 confs -> 2 + 2,
	# divisions 1,2 of conf 0 and division 3 of conf 1
	var a := r.resolved_assign()
	if a[0] != {"conf": 0, "div": 1} or a[1] != {"conf": 0, "div": 2} \
			or a[2] != {"conf": 1, "div": 3} or a[3] != {"conf": 1, "div": 3}:
		fail("default split %s" % str(a))
		return
	# Conference row cycles with wrap and drags the division along
	r.sub_cursor = 1
	r.left_right(1)
	if r.overrides.get(0, {}) != {"conf": 1, "div": 3}:
		fail("conference cycle %s" % str(r.overrides))
		return
	r.left_right(1)
	if r.overrides.get(0, {}) != {"conf": 0, "div": 1}:
		fail("conference wrap %s" % str(r.overrides))
		return
	# Division row cycles within the total and takes its conference along
	r.sub_cursor = 2
	r.left_right(-1)
	if r.overrides.get(0, {}) != {"conf": 1, "div": 3}:
		fail("division wrap down %s" % str(r.overrides))
		return
	r.left_right(1)
	if r.overrides.get(0, {}) != {"conf": 0, "div": 1}:
		fail("division wrap up %s" % str(r.overrides))
		return
	r.left_right(1)
	if r.overrides.get(0, {}) != {"conf": 0, "div": 2}:
		fail("division cycle %s" % str(r.overrides))
		return
	if r.right_rows() != ["Control: CPU", "Conference: 1", "Division: 2"]:
		fail("submenu rows after edits %s" % str(r.right_rows()))
		return
	# shrinking divisions drops only the invalidated picks (deterministic
	# fallback to the automatic defaults); valid picks survive everything
	r.sched["div"] = 2
	r.after_sched_change()
	if r.overrides.has(0):
		fail("reassign kept invalid %s" % str(r.overrides))
		return
	if r.resolved_assign()[0] != {"conf": 0, "div": 1}:
		fail("reassign fallback %s" % str(r.resolved_assign()))
		return
	# divisions below conferences are clamped, never left invalid
	r.sched["conf"] = 2
	r.sched["div"] = 1
	r.after_sched_change()
	if int(r.sched["div"]) != 2:
		fail("divisions not clamped to conferences")
		return
	# Done validation: ranges, divs >= confs, per-team validity
	r.sched = LeagueSchedule.sched_default()
	r.sched["conf"] = 3
	if r.validate_schedule() == "" or not str(r.validate_schedule()).contains("Invalid"):
		fail("out-of-range conferences validated")
		return
	r.sched = LeagueSchedule.sched_default()
	r.sched["div"] = 0
	if r.validate_schedule() == "":
		fail("out-of-range divisions validated")
		return
	r.sched = LeagueSchedule.sched_default()
	r.sched["conf"] = 2
	r.sched["div"] = 1
	if r.validate_schedule() == "" or not str(r.validate_schedule()).contains("fewer"):
		fail("divisions below conferences validated")
		return
	r.sched = {"conf": 2, "div": 2, "cgames": 1, "dgames": 1, "xgames": 1}
	r.overrides = {0: {"conf": 1, "div": 1}}
	if r.validate_schedule() == "" or not str(r.validate_schedule()).contains("invalid conference"):
		fail("cross-conference division validated")
		return
	r.overrides = {}
	if r.validate_schedule() != "":
		fail("valid config blocked: %s" % r.validate_schedule())
		return
	print("new league: team submenu assignments ok")

## setup/hub photo backdrops exist at both canvas widths with the dialog
## palette entries readable (white text/black shadow stay exact)
func _nl_setup_backdrops() -> void:
	for tc in [[PhotoBg.GEM_SETUP, 880], [PhotoBg.GEM_SETUP, 640], [PhotoBg.GEM_HUB, 880]]:
		var e := PhotoBg.build(tc[0], tc[1], 480, {})
		if e.is_empty():
			fail("league backdrop missing %s @ %d" % [str(tc[0]), int(tc[1])])
			return
		var pal: PackedByteArray = e["pal"]
		for i in PhotoBg.UI_RESERVED:
			if pal[i * 3] != i >> 2 or pal[i * 3 + 1] != i >> 2 or pal[i * 3 + 2] != i >> 2:
				fail("league backdrop moved dialog DAC at %d" % i)
				return
	if PhotoBg.GEM_SETUP == PhotoBg.GEM_MAIN or PhotoBg.GEM_HUB == PhotoBg.GEM_MAIN \
			or PhotoBg.GEM_SETUP == PhotoBg.GEM_HUB:
		fail("league backdrops reuse an unrelated screen's art")
		return
	PhotoBg.clear_cache()
	print("new league: setup/hub backdrops ok")

const SheetFront := preload("res://tests/suites/InGameMenuTests.gd").SheetFront

## a front end with only the sheet, the keys and the font; null without the game's files
func _sheet_front() -> FrontEnd:
	var gf: Node = load("res://autoload/GameFiles.gd").new()
	gf.use_data = false
	gf.set_game_dir(OS.get_environment("NHL_GAME_DIR") if OS.get_environment("NHL_GAME_DIR") != "" else gf.repository_game_dir(), false)
	var fe: FrontEnd = null
	if gf.available():
		fe = SheetFront.new()
		fe.font_main = Vfn.parse(gf.read("s1.vfn"))
		root.add_child(fe)
	else:
		fail("league pages setup (no game files)")
	gf.free()
	return fe

## the keys one after the other while `body` runs; what it returned, null when it still runs. Texts
## are typed with Enter after them
func _drive(fe: FrontEnd, keys: Array, body: Callable) -> Variant:
	var out := []
	var run := func(): out.append(await body.call())
	run.call()
	for k in keys:
		for i in 3:
			await process_frame
		if k is String:
			for c in k:
				fe.ui.push_key(c.unicode_at(0))
			k = MenuHub.ENTER
			await process_frame
		fe.ui.push_key(k)
	for i in 10:
		await process_frame
	return out[0] if not out.is_empty() else null

## the rows of paint_lists' list `k` that the mouse finds on the page now
func _list_hits(fe: FrontEnd, k: int) -> Array:
	return fe.sheet.v.hits.filter(func(h): return h["a"] == "list%d" % k).map(func(h): return int(h["b"]))

## the setup page: what its lists hold, the chosen row of 27 always on the page and inside it, what
## the keys do named for each list, and the whole way by the keys to a league with one player
func _nl_setup_page() -> void:
	async_ok = true
	async_deadline = Time.get_ticks_msec() + 60000
	var fe := _sheet_front()
	if fe == null:
		return
	await process_frame
	var ls := LeagueScreens.new(fe)
	var teams := []
	for i in 26:
		teams.append({"idx": i, "name": "T%02d" % i})
	var r = LeagueSetup.make_run(LeagueSetup.SETUP_ORIGINAL, teams, 0x7bff, false, 1)
	r.active_col = 1
	for i in 27:
		fe.sheet.page(ls.setup_page(r))
		if not i in _list_hits(fe, 1):
			fail("league setup: row %d is not on the page" % i)
		for h in fe.sheet.v.hits:
			if not Rect2i(0, 0, 1920, 1080).encloses(h["rect"]):
				fail("league setup: %s outside the page" % str(h))
		r.up_down(1)
	if r.team_cursor != 0:
		fail("league setup: the rows do not go round")
	var p := ls.setup_page(r)
	if p["lists"].size() != 2 or p["lists"][0]["rows"].size() != r.setting_keys().size() or p["lists"][1]["rows"][-1]["kind"] != "start":
		fail("league setup: lists of the original league")
	var c = LeagueSetup.make_run(LeagueSetup.SETUP_CUSTOM, teams, 0x7bff, false, 1)
	c.active_col = 1
	c.mid_cursor = 1
	c.press_c()
	c.mid_cursor = 3
	p = ls.setup_page(c)
	# the heading of the schedule is no row of the cursor
	if p["lists"][1]["sel"] != 4 or p["lists"][1]["rows"][4]["label"] != "Conferences" or p["lists"][2]["rows"].size() != 2:
		fail("league setup: lists of the custom league %s" % str(p["lists"][1]))
	ls._setup_point(c, [1, 5])
	if c.active_col != 1 or c.mid_cursor != 4:
		fail("league setup: the mouse chose row %d" % c.mid_cursor)
	var named := func(run) -> Array: return ls.setup_hints(run).map(func(h): return h[0])
	if not "extra" in named.call(c):
		fail("league setup: the schedule's key is not named")
	c.active_col = 2
	c.inc_cursor = 0
	if not "special" in named.call(c) or not "extra" in named.call(c):
		fail("league setup: the keys of the teams are not named")
	c.press_c()
	p = ls.setup_page(c)
	if p["lists"][2]["rows"].size() != 3 or p["lists"][0]["rows"][0]["enabled"]:
		fail("league setup: the open team")
	# by the keys: the second team claimed, its name taken for the third, then to the end
	var E := MenuHub.ENTER
	var D := MenuHub.DOWN
	var X := MenuHub.ESC
	var three := teams.slice(0, 3)
	var go := func(): return await ls.run_league_setup(LeagueSetup.SETUP_ORIGINAL, three, 0x7bff, false, 1, 0, 0, 0)
	var res = await _drive(fe, [0x5100, D, E, "AL", "one", D, E, "AL", E, X, D, E, ""], go)
	if not res is Dictionary or res.is_empty():
		fail("league setup by the keys gave %s" % str(res))
	elif LeagueSetup.team_user(res["pinfo"], 1) != "AL" or League.password_text(res["pinfo"], 0x20 + 0x1e + 0xb, 1) != "one" \
			or LeagueSetup.team_user(res["pinfo"], 2) != "":
		fail("league setup by the keys: the players")
	# Esc goes one step back: from the password to the name, from the league's password to the page
	res = await _drive(fe, [0x5100, E, "BO", X, E, "", MenuHub.UP, E, X, E, "boss"], go)
	if not res is Dictionary or LeagueSetup.team_user(res.get("pinfo", League.pinfo_create([])), 0) != "BO":
		fail("league setup: one step back %s" % str(res).left(200))
	elif League.password_text(res["pinfo"], 0x20 + 0xb, 0) != "" or League.password_text(res["pinfo"], 0x15, 0) != "boss":
		fail("league setup: the passwords")
	# Esc leaves an untouched page at once, and asks when a team has been given to somebody
	if await _drive(fe, [D, X], go) != {}:
		fail("league setup: Esc did not leave")
	res = await _drive(fe, [0x5100, E, "BO", "", X, E, MenuHub.UP, E, ""], go)
	if not res is Dictionary or res.is_empty():
		fail("league setup: Esc threw the choices away")
	if await _drive(fe, [0x5100, E, "BO", "", X, MenuHub.RIGHT, E], go) != {}:
		fail("league setup: Esc and Yes did not leave")
	fe.sheet.close()
	fe.free()
	print("new league: setup page ok")

## the pages of an open league and of a play-off series: the calendar's games and months, the bracket,
## the settings with their lock, the people, the trade
func _nl_league_pages() -> void:
	async_ok = true
	async_deadline = Time.get_ticks_msec() + 60000
	var fe := _sheet_front()
	if fe == null:
		return
	await process_frame
	var ls := LeagueScreens.new(fe)
	fe.settings = SettingsScreens.new(fe)
	fe.loop_player = AudioStreamPlayer.new()
	fe.add_child(fe.loop_player)
	var keep := Session.save_block()
	var keep_auto := MatchSettings.line_auto
	var keep_dir := Session.league_dir
	League.delete("NLPAGES")
	var pinfo := League.pinfo_create([1, 7])
	LeagueSetup.assign_user(pinfo, 1, "BO", "one")
	LeagueSetup.assign_user(pinfo, 7, "AL", "two")
	var l := League.assemble_league("NLPAGES", LeagueScreens.sources(false), [1, 7], false, Session.save_block(),
		0x7bff, false, MatchSettings.CAM_CLOSE, true, [], pinfo)
	Session.league = l
	Session.league_dir = "NLPAGES.LP"
	Session.mode = 2
	_calendar_page(fe, ls, l)
	await _people_pages(fe, ls, l)
	await _settings_pages(fe, l)
	await _trade_page(fe, l)
	League.delete("NLPAGES")
	League.delete("NLPAGES", ".PO")
	var s := League.create_series("NLPAGES", LeagueScreens.sources(false), Session.save_block(), 12, 21)
	_bracket_page(fe, ls, s)
	League.delete("NLPAGES", ".PO")
	Session.league = null
	Session.mode = 0
	Session.league_dir = keep_dir
	Session.apply_block(keep)
	MatchSettings.line_auto = keep_auto
	fe.sheet.close()
	fe.free()
	print("league pages: calendar, people, settings, trade, bracket ok")

func _calendar_page(fe: FrontEnd, ls: LeagueScreens, l: League) -> void:
	var games := LeagueScreens.team_games(l, 7)
	if games.size() != 84 or LeagueScreens.open_games(games).size() != 84:
		fail("calendar: %d games" % games.size())
		return
	var months := [9]
	while LeagueScreens.step_month(months[-1], 1) != months[-1]:
		months.append(LeagueScreens.step_month(months[-1], 1))
	if months != [9, 10, 11, 0, 1, 2, 3, 4, 5] or LeagueScreens.step_month(9, -1) != 9:
		fail("calendar: months %s" % str(months))
	# a played game shows its result and cannot be chosen; the next one can
	var first: int = games[0][0]
	var r := l.game(first)
	r[4] = 2 if r[2] == 7 else 4
	r[5] = 4 if r[2] == 7 else 2
	l.set_game(first, r)
	games = LeagueScreens.team_games(l, 7)
	var next: int = games[1][0]
	var shown := 0
	for m in months:
		var p := ls.calendar_page(l, 7, games, next, m, 0)
		for d in p["days"]:
			if d[3] == "":
				continue
			shown += 1
			if d[0] == r[1] and m == r[0] - 1 and (d[5] != "Lost 2-4" or d[2] != -1):
				fail("calendar: a played day %s" % str(d))
			elif d[6] != (d[2] == next):
				fail("calendar: the chosen day %s" % str(d))
		fe.sheet.page(p)
		if fe.sheet.v.hits.filter(func(h): return h["a"] == "day").size() != p["days"].filter(func(d): return d[2] >= 0).size():
			fail("calendar: the days for the mouse in month %d" % m)
	if shown != 84:
		fail("calendar: %d of 84 games on its months" % shown)
	# of the play-offs only the next game can be chosen
	var late := [[League.SEASON_GAMES + 3, games[1][1]], [League.SEASON_GAMES + 5, games[2][1]]]
	if LeagueScreens.open_games(late) != [late[0]]:
		fail("calendar: play-off games that wait")

func _people_pages(fe: FrontEnd, ls: LeagueScreens, l: League) -> void:
	var D := MenuHub.DOWN
	var E := MenuHub.ENTER
	var X := MenuHub.ESC
	var order := Array(LeagueScreens.grid_by_standings(l.file("TEAMS"))).filter(func(t): return t in [1, 7])
	var got = await _drive(fe, [D, E], func(): return await ls.team_info_screen(8, "Which?", l.pinfo))
	if got != order[1]:
		fail("league people: chose %s of %s" % [str(got), str(order)])
	got = await _drive(fe, [E, E], func(): return await ls.team_info_screen(0x10, "", l.pinfo))
	if got != order:
		fail("league people: two for a trade %s" % str(got))
	if await _drive(fe, [X], func(): return [await ls.team_info_screen(8, "Which?", l.pinfo)]) != [null]:
		fail("league people: Esc chose a team")
	# the password, wrong and right
	if await _drive(fe, ["bad", E, "two"], func(): return await ls.password_prompt(l, 7)) != true \
			or await _drive(fe, ["bad", E, X], func(): return await ls.password_prompt(l, 7)) != false:
		fail("league people: the password")
	# a new player takes a team, then leaves with his password; the leader is not to be chosen
	var before := l.pinfo.duplicate()
	if await _drive(fe, [E, "CY", "abc"], func(): return await ls.team_info_screen(2, "To?", l.pinfo)) != true or l.humans().size() != 3:
		fail("league people: nobody was added")
		return
	var third: int = l.humans().filter(func(t): return LeagueSetup.team_user(l.pinfo, t) == "CY")[0]
	l.pinfo[0x20 + 0x1e + 0x19] = 1
	var teams := Array(LeagueScreens.grid_by_standings(l.file("TEAMS"))).filter(func(t): return t in [7, third])
	var keys := [D] if teams[1] == third else []
	if await _drive(fe, keys + [E, MenuHub.RIGHT, E, "abc"], func(): return await ls.team_info_screen(4, "From?", l.pinfo)) != true \
			or LeagueSetup.team_user(l.pinfo, third) != "" or l.humans() != [1, 7]:
		fail("league people: the new player did not leave")
	l.pinfo = before

func _settings_pages(fe: FrontEnd, l: League) -> void:
	var D := MenuHub.DOWN
	var E := MenuHub.ENTER
	var X := MenuHub.ESC
	LeagueScreens.take_settings(l)
	Session.mode = 2
	var pen := Session.option_flags & 1
	# only to look at, then after the lock is opened
	await _drive(fe, [MenuHub.RIGHT, X], func(): await fe.settings.league_page("League settings", false))
	if Session.option_flags & 1 != pen:
		fail("league settings: changed while closed")
	await _drive(fe, [E, MenuHub.RIGHT, X], func(): await fe.settings.league_page("League settings", false, func(): return true))
	if Session.option_flags & 1 == pen or l.game_set.decode_u32(0x59) & 1 == pen:
		fail("league settings: the change was not kept")
	# every value of every setting comes back round, and no other bit moves
	for key in fe.settings.league_keys():
		var was := fe.settings._state()
		var other := Session.option_flags & ~SettingsScreens.FLAG_BITS
		var n := LeagueSetup.setting_options(key, 0).size()
		for k in n:
			fe.settings.change(key, 1)
		if fe.settings._state() != was or Session.option_flags & ~SettingsScreens.FLAG_BITS != other:
			fail("league settings: %s did not come round" % key)
	# a series with five games played has no lengths under 7 left
	Session.mode = 1
	for k in 3:
		fe.settings.change("series", 1, 5)
		if SettingsScreens.SERIES[fe.settings._state()["series"]] != 7:
			fail("league settings: a series shorter than its games")
	Session.mode = 2

func _trade_page(fe: FrontEnd, l: League) -> void:
	var tr := TradeScreen.new(fe)
	if not tr.load_teams(l.file("TEAMS"), l.file("KEY"), 1, 7):
		fail("trade: no rosters")
		return
	var goalie := [0, 0]
	var skater := [[], []]
	for s in 2:
		for i in tr.lists[s].size():
			if tr.lists[s][i][0] == "G":
				goalie[s] = i
			else:
				skater[s].append(i)
	# a goalie does not stand opposite a skater, and takes himself out again
	tr.toggle(0, skater[0][0])
	tr.toggle(1, goalie[1])
	if tr.ready() or tr.shirts[0] == 0xff or tr.shirts[2] != 0xff or tr.shirts[3] == 0xff:
		fail("trade: a goalie for a skater %s" % str(tr.shirts))
	tr.toggle(1, skater[1][0])
	if tr.ready() or tr.shirts[2] == 0xff:
		fail("trade: the pair of skaters %s" % str(tr.shirts))
	tr.toggle(0, goalie[0])
	if not tr.ready() or tr.toggle(0, skater[0][1]):
		fail("trade: two pairs %s" % str(tr.shirts))
	for i in [goalie[0], skater[0][0]]:
		tr.toggle(0, i)
	if tr.shirts[0] != 0xff or tr.shirts[1] != 0xff or tr.ready():
		fail("trade: the players do not come out")
	# by the keys: the first two skaters of both teams
	var D := MenuHub.DOWN
	var R := MenuHub.RIGHT
	var keys := []
	for s in 2:
		for i in skater[s][0]:
			keys.append(D)
		keys.append_array([MenuHub.ENTER, R, R] if s == 0 else [MenuHub.ENTER, MenuHub.LEFT, MenuHub.ENTER])
	var got = await _drive(fe, keys, func(): return await TradeScreen.new(fe).run(l.file("TEAMS"), l.file("KEY"), 1, 7))
	if got != PackedByteArray([tr.lists[0][skater[0][0]][2], 0xff, tr.lists[1][skater[1][0]][2], 0xff]):
		fail("trade: by the keys %s" % str(got))

func _bracket_page(fe: FrontEnd, ls: LeagueScreens, s: League) -> void:
	var b := ls.bracket_teams(s)
	var br := s.bracket()
	if b.size() != 15 or b[0][0][0] != 1 or b[0][1][0] != 8 or b[7][0][0] != 4 or b[7][1][0] != 5:
		fail("bracket: seeds")
		return
	# whoever plays in a later round is through in all the earlier ones
	for k in 14:
		for t in 2:
			if b[k][t].is_empty():
				continue
			var last := 8 if k < 8 else (12 if k < 12 else 14)
			var on := br.slice(last).any(func(n): return br[k][t] in n.slice(0, 2))
			if b[k][t][3] != on:
				fail("bracket: %s in series %d" % [str(b[k][t]), k])
	Session.league = s
	var p := ls.tree_page(s, b, 0)
	fe.sheet.page(p)
	if p["menu"].size() != 7 or fe.sheet.v.hits.filter(func(h): return h["a"] == "row").size() < 7:
		fail("bracket: the menu under it")

## Part 1: a newly created league enters its hub without a password prompt,
## while the saved-league path keeps the prompt. The distinction is the
## explicit `created` argument, never a filename heuristic.
func _nl_new_league_entry() -> void:
	if LeagueHub.hub_password_required(true) or not LeagueHub.hub_password_required(false):
		fail("hub password predicate wrong")
		return
	var f := _league_screens_source()
	if f == null:
		fail("league screens unreadable")
		return
	var text := f.get_as_text()
	var at := text.find("\nfunc new_league_mode(")
	if at < 0:
		fail("new_league_mode missing")
		return
	var body := text.substr(at, text.find("\nfunc ", at + 1) - at)
	if body.find("open_league(l)") < 0 or body.find("custom_hub(true)") < 0:
		fail("creation flow does not open the hub explicitly")
		return
	if body.find("password_prompt") >= 0:
		fail("creation flow asks for a password")
		return
	if text.find("if hub_password_required(created) and not await ls.password_prompt") < 0:
		fail("hub password guard missing")
		return
	var sat := text.find("\nfunc league_select_screen(")
	if sat < 0:
		fail("saved league flow missing")
		return
	var sbody := text.substr(sat, text.find("\nfunc ", sat + 1) - sat)
	if sbody.find("custom_hub()") < 0 or sbody.find("custom_hub(true)") >= 0:
		fail("saved league flow changed its password path")
		return
	print("new league: creation enters the hub without a password ok")
