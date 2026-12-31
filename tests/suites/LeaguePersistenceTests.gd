extends "res://tests/TestSuite.gd"
## LeaguePersistenceTests: split out of the former single-file tests/run_tests.gd.
## The runner (tests/run_tests.gd) calls the entry points in the original order.

## database selection reuses the seven-file loader: current (.DB) always loads;
## original (.ORG or .DB fallback) loads without inventing data. Both choices
## stay distinct paths even when this install ships identical bytes.
func _nl_sources() -> void:
	var cur := LeagueScreens.sources(false)
	var org := LeagueScreens.sources(true)
	for n in League.FILES:
		if (cur.get(n, PackedByteArray()) as PackedByteArray).is_empty():
			fail("league current database %s empty" % n)
			return
		if (org.get(n, PackedByteArray()) as PackedByteArray).is_empty():
			fail("league original database %s empty" % n)
			return
	print("new league: current vs original database sources ok")

## cancel safety + team-grid handoff: the session block round-trips (a cancelled
## setup restores mode/teams/flags), pinfo humans round-trip into team_info,
## and creating a league writes nothing until save() (no stale league appears)
func _nl_session_safety() -> void:
	var mode := Session.mode
	var home := Session.home_team
	var away := Session.away_team
	var flags := Session.option_flags
	var keep := Session.save_block()
	Session.mode = 2
	Session.home_team = 12
	Session.away_team = 21
	Session.apply_block(keep)
	if Session.mode != mode or Session.home_team != home \
			or Session.away_team != away or Session.option_flags != flags:
		fail("league session block did not round-trip")
		return
	var p := League.pinfo_create([5, 9])
	var l := League.new()
	l.pinfo = p
	if l.humans() != [5, 9]:
		fail("league humans round-trip %s" % str(l.humans()))
		return
	var before := League.list_leagues()
	var probe := League.create("NLPROBEX", LeagueScreens.sources(false), [5], false)
	if probe == null:
		fail("league probe create failed")
		return
	if League.list_leagues() != before:
		fail("league create wrote to disk before save")
		return
	if not _menu_cb_defined("res://frontend/LeagueScreens.gd", "team_info_screen"):
		fail("league team grid entry missing")
		return
	print("new league: cancel safety + team handoff ok")

## assemble/create round-trip: settings block carries flags + trailer,
## set/schedule bits, custom sidecar, humans, master bytes; save/open keeps all
func _nl_assemble_roundtrip() -> void:
	var GF = load("res://autoload/GameFiles.gd")
	var gf: Node = GF.new()
	gf.use_data = false
	var dir := OS.get_environment("NHL_GAME_DIR")
	if dir == "" or not DirAccess.dir_exists_absolute(dir):
		dir = GF.repository_game_dir()
	if dir == "":
		fail("assemble round-trip setup (no game dir)")
		return
	gf.set_game_dir(dir, false)
	if not gf.available():
		fail("assemble round-trip setup (game files unavailable)")
		gf.free()
		return
	var src := {}
	for n in League.FILES:
		src[n] = gf.read(n.to_lower() + ".db")
	gf.free()
	var pinfo := League.pinfo_create([3, 7])
	League.password_store(pinfo, 0x20 + 3 * 0x1e + 0xb, 3, "pw3")
	var flags := 0x7bff & ~0x1
	var base := Session.save_block()
	League.delete("NLPROBE2")
	var l := League.assemble_league("NLPROBE2", src,
		[3, 7], true, base, flags, true, MatchSettings.CAM_FAR, true, [7, 3, 25], pinfo)
	if l.game_set.size() != 0x7c or l.game_set.decode_u32(0x59) != flags:
		fail("assemble game_set size/flags %d/%x" % [l.game_set.size(), l.game_set.decode_u32(0x59)])
		return
	if l.setup_trailer() != [true, MatchSettings.CAM_FAR, 3, 0, 0, 0, 0] or not l.is_custom_league() \
			or not l.sched_is_random() or l.custom_teams() != [3, 7, 25]:
		fail("assemble trailer/set/sidecar %s custom=%s random=%s teams=%s" % [str(l.setup_trailer()), str(l.is_custom_league()), str(l.sched_is_random()), str(l.custom_teams())])
		return
	if l.humans() != [3, 7] or League.password_text(l.pinfo, 0x20 + 3 * 0x1e + 0xb, 3) != "pw3":
		fail("assemble humans/passwords %s" % str(l.humans()))
		return
	l.save()
	var back := League.open("NLPROBE2")
	League.delete("NLPROBE2")
	if back == null:
		fail("assemble league did not reopen")
		return
	if not back.is_custom_league() or not back.sched_is_random() \
			or back.custom_teams() != [3, 7, 25] or back.humans() != [3, 7] \
			or back.game_set.decode_u32(0x59) != flags or back.setup_trailer() != [true, MatchSettings.CAM_FAR, 3, 0, 0, 0, 0]:
		fail("round-trip lost set/schedule/teams/settings/humans")
		return
	# legacy-shaped leagues (0x75 block, no sidecar) read as original/historical
	var old := League.new()
	old.game_set = Session.save_block()
	if old.is_custom_league() or old.sched_is_random() or old.custom_teams() != []:
		fail("legacy block misread as custom/random")
		return
	print("new league: assemble/create round-trip ok")

## database choice mapping: button 0 is Current (.db), button 1 is Original
## (.org); anything else (including cancel) is not Original
func _nl_db_choice() -> void:
	if LeagueScreens.use_org_for_choice(0) != false \
			or LeagueScreens.use_org_for_choice(1) != true \
			or LeagueScreens.use_org_for_choice(-1) != false:
		fail("league database choice mapping")
		return
	print("new league: database choice mapping ok")

## database wiring: Current reads the live .db (user://data overlay first,
## the installation's file otherwise); Original reads the installation's
## .org only and falls back only to the installation's .db.  The isolated
## user-side .org shadow test lives in roster_source_tests.
func _nl_db_wiring() -> void:
	var GF = load("res://autoload/GameFiles.gd")
	var gf: Node = GF.new()
	gf.use_data = true
	var dir := OS.get_environment("NHL_GAME_DIR")
	if dir == "" or not DirAccess.dir_exists_absolute(dir):
		dir = GF.repository_game_dir()
	if dir == "":
		fail("league db wiring setup (no game dir)")
		gf.free()
		return
	gf.set_game_dir(dir, false)
	var cur: Dictionary = RosterSets.league_sources(RosterSets.LEAGUE_CUSTOM, false)
	if (cur.get("TEAMS", PackedByteArray()) as PackedByteArray).is_empty():
		fail("league current teams empty")
		gf.free()
		return
	if (cur.get("TEAMS", PackedByteArray()) as PackedByteArray) != gf.read_raw("teams.db"):
		fail("league current did not read the live teams.db")
		gf.free()
		return
	var org: Dictionary = LeagueScreens.sources(true)
	for n in League.FILES:
		var base := str(n).to_lower()
		var expected: PackedByteArray = gf.read_original(base + ".org")
		if expected.is_empty():
			expected = gf.read_original(base + ".db")
		if (org.get(n, PackedByteArray()) as PackedByteArray) != expected:
			fail("league original did not read the installation %s" % n)
			gf.free()
			return
	var roster_org: Dictionary = RosterSets.league_sources(RosterSets.LEAGUE_CUSTOM, true)
	for n in League.FILES:
		var base := str(n).to_lower()
		var expected: PackedByteArray = gf.read_original(base + ".org")
		if expected.is_empty():
			expected = gf.read_original(base + ".db")
		if (roster_org.get(n, PackedByteArray()) as PackedByteArray) != expected:
			fail("roster original did not read the installation %s" % n)
			gf.free()
			return
	gf.free()
	print("new league: current vs original wiring ok")

## database isolation: creation copies the chosen bytes (mutating the league
## never touches the installation sources), and save/reopen keeps the
## league's own copies, so the chosen database stays consistent
func _nl_db_isolation() -> void:
	var cur: Dictionary = RosterSets.league_sources(RosterSets.LEAGUE_CUSTOM, false)
	var before: PackedByteArray = (cur.get("TEAMS", PackedByteArray()) as PackedByteArray).duplicate()
	League.delete("NLDBISOX")
	var l := League.create("NLDBISOX", cur, [5], false)
	var lt: PackedByteArray = l.files["TEAMS"]
	lt[0] = lt[0] ^ 0xff
	l.files["TEAMS"] = lt
	var again: Dictionary = LeagueScreens.sources(false)
	if (again.get("TEAMS", PackedByteArray()) as PackedByteArray) != before:
		fail("league write touched the installation sources")
		League.delete("NLDBISOX")
		return
	l.save()
	var back := League.open("NLDBISOX")
	League.delete("NLDBISOX")
	if back == null:
		fail("league isolation reopen failed")
		return
	if (back.files["TEAMS"] as PackedByteArray) != (l.files["TEAMS"] as PackedByteArray):
		fail("league save/reopen lost the teams")
		return
	var org: Dictionary = LeagueScreens.sources(true)
	League.delete("NLDBORGX")
	var lo := League.create("NLDBORGX", org, [5], false)
	League.delete("NLDBORGX")
	if (lo.files["TEAMS"] as PackedByteArray) != (org.get("TEAMS", PackedByteArray()) as PackedByteArray):
		fail("league did not build from the chosen original database")
		return
	print("new league: database isolation + reopen consistency ok")

## custom creation persistence: generated schedule, v2 sidecar, settings and
## users survive save/reopen; legacy v1 sidecars and malformed data stay
## safe; Original assembly is untouched (no sidecar, shipped table kept)
func _nl_custom_persist() -> void:
	var GF = load("res://autoload/GameFiles.gd")
	var gf: Node = GF.new()
	gf.use_data = false
	var dir := OS.get_environment("NHL_GAME_DIR")
	if dir == "" or not DirAccess.dir_exists_absolute(dir):
		dir = GF.repository_game_dir()
	if dir == "":
		fail("custom persist setup (no game dir)")
		return
	gf.set_game_dir(dir, false)
	if not gf.available():
		fail("custom persist setup (game files unavailable)")
		gf.free()
		return
	var src := {}
	for n in League.FILES:
		src[n] = gf.read(n.to_lower() + ".db")
	gf.free()
	var pinfo := League.pinfo_create([3, 7])
	League.password_store(pinfo, 0x20 + 3 * 0x1e + 0xb, 3, "pw3")
	var flags := 0x7bff & ~0x1
	var sched := {"conf": 2, "div": 2, "cgames": 3, "dgames": 2, "xgames": 2}
	var teams := [7, 3, 25, 0, 1, 2]
	var assign := {0: {"conf": 0, "div": 1}, 1: {"conf": 0, "div": 1}, 2: {"conf": 0, "div": 1},
		3: {"conf": 0, "div": 1}, 7: {"conf": 1, "div": 2}, 25: {"conf": 1, "div": 2}}
	League.delete("NLPERSIST")
	var l := League.assemble_league("NLPERSIST", src, [3, 7], true,
		Session.save_block(), flags, true, MatchSettings.CAM_FAR, true, teams, pinfo, sched, assign)
	if not l.has_custom_schedule():
		fail("custom league lacks a generated schedule")
		League.delete("NLPERSIST")
		return
	if l.custom_teams() != [0, 1, 2, 3, 7, 25] or l.custom_sched() != sched \
			or l.custom_assign() != assign:
		fail("custom sidecar teams/config/assign %s %s %s" % [str(l.custom_teams()), str(l.custom_sched()), str(l.custom_assign())])
		League.delete("NLPERSIST")
		return
	var gen := LeagueSchedule.generate_schedule([0, 1, 2, 3, 7, 25], 2, 2, 3, 2, assign, 2)
	if l.custom_game_count() != (gen["fixtures"] as Array).size():
		fail("custom game count %d vs %d" % [l.custom_game_count(), (gen["fixtures"] as Array).size()])
		League.delete("NLPERSIST")
		return
	for i in (gen["fixtures"] as Array).size():
		var rec := l.game(i)
		var f: Dictionary = (gen["fixtures"] as Array)[i]
		if rec[2] != int(f["home"]) or rec[3] != int(f["away"]):
			fail("custom fixture %d not persisted" % i)
			League.delete("NLPERSIST")
			return
		if rec[0] < 1 or rec[0] > 12 or rec[1] < 1 or rec[1] > 31 \
				or rec[4] != 0xff or rec[5] != 0xff:
			fail("custom fixture %d date/score %s" % [i, str(rec)])
			League.delete("NLPERSIST")
			return
	for i in range((gen["fixtures"] as Array).size(), League.ALL_GAMES):
		var rec := l.game(i)
		if rec[2] != 0xff or rec[3] != 0xff:
			fail("custom record %d not cleared" % i)
			League.delete("NLPERSIST")
			return
	if l.games_played() != 0:
		fail("custom games played not zero")
		League.delete("NLPERSIST")
		return
	# the per-team list points at the team's own fixtures (first entry holds
	# the schedule byte offset i*6+2 of a record involving the team)
	var tbl: PackedByteArray = l.files["TEAMS"]
	var off := tbl.decode_s32(3 * League.TEAM + 0x11c)
	var gr := l.game((off - 2) / 6)
	if gr[2] != 3 and gr[3] != 3:
		fail("custom team list does not point at team 3")
		League.delete("NLPERSIST")
		return
	l.save()
	var back := League.open("NLPERSIST")
	League.delete("NLPERSIST")
	if back == null:
		fail("custom league did not reopen")
		return
	if not back.has_custom_schedule() or back.custom_teams() != [0, 1, 2, 3, 7, 25] \
			or back.custom_sched() != sched or back.custom_assign() != assign \
			or back.custom_game_count() != (gen["fixtures"] as Array).size() \
			or back.humans() != [3, 7] or back.game(0) != l.game(0) \
			or League.password_text(back.pinfo, 0x20 + 3 * 0x1e + 0xb, 3) != "pw3":
		fail("custom save/reopen lost schedule/teams/users")
		return
	# legacy v1/v2 sidecars (plain tables, no explicit assignments) open
	# untouched and stay on the legacy flow; malformed sidecars read safe
	League.delete("NLLEGACY")
	var old := League.create("NLLEGACY", src, [5], false)
	old.game_set = Session.save_block()
	while old.game_set.size() < 0x78:
		old.game_set.append(0)
	old.game_set[0x77] = 1
	old.files["CUSTOM"] = PackedByteArray([2, 3, 7])
	old.save()
	var ro := League.open("NLLEGACY")
	League.delete("NLLEGACY")
	if ro == null:
		fail("legacy custom league did not reopen")
		return
	if not ro.is_custom_league() or ro.has_custom_schedule() \
			or ro.custom_teams() != [3, 7] or ro.custom_sched() != LeagueSchedule.sched_default() \
			or ro.custom_game_count() != League.SEASON_GAMES:
		fail("legacy custom sidecar misread %s" % str(ro.custom_teams()))
		return
	var m := League.new()
	m.game_set = Session.save_block()
	while m.game_set.size() < 0x78:
		m.game_set.append(0)
	m.game_set[0x77] = 1
	m.files["CUSTOM"] = PackedByteArray([3, 3])
	if m.custom_teams() != [] or m.has_custom_schedule():
		fail("duplicate sidecar teams read")
		return
	m.files["CUSTOM"] = PackedByteArray()
	if m.custom_teams() != [] or m.custom_sched() != LeagueSchedule.sched_default() \
			or m.custom_game_count() != League.SEASON_GAMES:
		fail("empty sidecar misread")
		return
	# invalid configurations never schedule (and write nothing)
	var bad := League.new()
	bad.files["TEAMS"] = (src["TEAMS"] as PackedByteArray).duplicate()
	bad.files["SCHEDULE"] = (src["SCHEDULE"] as PackedByteArray).duplicate()
	if bad.build_custom_schedule([4], 1, 1, 1, 1) or bad.files.has("CUSTOM"):
		fail("single-team schedule built")
		return
	# Original assembly: no sidecar, shipped table kept
	League.delete("NLORIG")
	var lo := League.assemble_league("NLORIG", src, [5], false,
		Session.save_block(), flags, false, MatchSettings.CAM_CLOSE, false, [], League.pinfo_create([5]))
	if lo.files.has("CUSTOM") or lo.has_custom_schedule() or lo.custom_game_count() != 0:
		fail("original assembly gained custom data")
		League.delete("NLORIG")
		return
	var shipped: PackedByteArray = src["SCHEDULE"]
	if lo.game(0) != shipped.slice(2, 8) or lo.games_played() != 0:
		fail("original schedule not kept")
		League.delete("NLORIG")
		return
	lo.save()
	League.delete("NLORIG")
	print("new league: custom creation persistence ok")

## setup snapshot idempotence: repeated saves keep GAME.SET at its 124 bytes (0x7c)
## with the trailer intact (a past bug re-padded trailered blocks to 123 and
## zeroed the set bit, silently un-customing leagues on hub/calendar exit)
func _nl_setup_snapshot() -> void:
	var src := LeagueScreens.sources(false)
	League.delete("NLSNAP")
	var l := League.assemble_league("NLSNAP", src, [0], true, Session.save_block(),
		0x7bff, false, MatchSettings.CAM_CLOSE, true, [0, 1], League.pinfo_create([0]),
		{"conf": 1, "div": 1, "cgames": 1, "dgames": 1})
	if l.game_set.size() != 0x7c or not l.is_custom_league():
		fail("snapshot start %d" % l.game_set.size())
		League.delete("NLSNAP")
		return
	for i in 3:
		League.save_league_setup(l, Session.save_block())
		if l.game_set.size() != 0x7c or not l.is_custom_league() \
				or l.custom_teams() != [0, 1] or not l.has_custom_schedule():
			fail("snapshot save %d corrupted %d" % [i, l.game_set.size()])
			League.delete("NLSNAP")
			return
	l.save()
	var back := League.open("NLSNAP")
	League.delete("NLSNAP")
	if back == null or back.game_set.size() != 0x7c or not back.is_custom_league() \
			or LeagueHub.hub_route(back) != "hub":
		fail("snapshot reopen lost the custom route")
		return
	print("new league: setup snapshot idempotence ok")

## dev-era series encoding (bit 15) folds back to the engine 0x7000 form on
## open, so setup-created best-of-7 leagues play 7-game series
func _nl_series_migrate() -> void:
	var src := LeagueScreens.sources(false)
	League.delete("NLSERIES")
	var l := League.create("NLSERIES", src, [5], false)
	while l.game_set.size() < Session.SETTINGS_SIZE:
		l.game_set.append(0)
	var f := (l.game_set.decode_u32(0x59) if l.game_set.size() >= 0x5d else 0x7bff) & ~0x7000
	l.game_set.encode_u32(0x59, f | 0x8000)
	l.save()
	var back := League.open("NLSERIES")
	League.delete("NLSERIES")
	if back == null:
		fail("series league did not reopen")
		return
	if back.series_length() != 7 or (back.option_flags & 0x8000) != 0:
		fail("series encoding not migrated %x" % back.option_flags)
		return
	print("new league: series encoding migration ok")

## post-match persistence through the real path: create, save, reopen, play
## a scheduled fixture to completion with a real Sim, record it, save,
## reopen, and verify roster, fixtures, the single result, standings, and
## next-match advancement (twice-recorded results must not duplicate)
func _nl_postmatch() -> void:
	var src := LeagueScreens.sources(false)
	var flags := (0x7bff & ~0xc00 & ~MatchSettings.PERIOD_EXT) | MatchSettings.period_flags(0) | 0x200
	League.delete("NLPOST")
	var l := League.assemble_league("NLPOST", src, [1, 2], true, Session.save_block(),
		flags, false, MatchSettings.CAM_CLOSE, true, [0, 1, 2, 3], League.pinfo_create([1, 2]),
		{"conf": 1, "div": 1, "cgames": 1, "dgames": 1})
	l.save()
	var back := League.open("NLPOST")
	if back == null:
		fail("postmatch league did not reopen")
		League.delete("NLPOST")
		return
	if LeagueHub.hub_route(back) != "hub":
		fail("postmatch league misrouted")
		League.delete("NLPOST")
		return
	var idx := back.next_fixture_for(1)
	if idx < 0:
		fail("postmatch no fixture for team 1")
		League.delete("NLPOST")
		return
	var db := Database.open(back.file("TEAMS"), back.file("KEY"), back.file("ATT"))
	var sim := Sim.new()
	sim.user1_team = 0
	sim.user2_team = 0
	sim.set_period_length(MatchSettings.PERIOD_SECONDS[MatchSettings.period_index(back.option_flags)])
	var rec0 := back.game(idx)
	sim.set_teams(db.load_team(rec0[2]), db.load_team(rec0[3]))
	sim.assign_users()
	var steps := 0
	while not sim.finished and steps < 60000:
		sim.step(8, 8, 0, 0)
		sim.intermission_pending = false
		steps += 1
	if not sim.finished:
		fail("postmatch sim did not finish (%d steps)" % steps)
		League.delete("NLPOST")
		return
	back.custom_game_played(idx, sim)
	var hg: int = sim.teams[0].goals
	var ag: int = sim.teams[1].goals
	if not League.played(back.game(idx)) or back.game(idx)[4] != hg or back.game(idx)[5] != ag:
		fail("postmatch result not recorded")
		League.delete("NLPOST")
		return
	var gp_before := {}
	for e in back.custom_standings():
		gp_before[int((e as Dictionary)["team"])] = int((e as Dictionary)["gp"])
	back.custom_game_played(idx, sim)
	for e in back.custom_standings():
		if int((e as Dictionary)["gp"]) != int(gp_before[int((e as Dictionary)["team"])]):
			fail("postmatch result duplicated")
			League.delete("NLPOST")
			return
	var nxt := back.next_fixture_for(1)
	if nxt == idx:
		fail("postmatch next did not advance")
		League.delete("NLPOST")
		return
	if nxt != -1 and nxt < idx:
		fail("postmatch next went backwards")
		League.delete("NLPOST")
		return
	if nxt == -1:
		for i in back.custom_game_count():
			var r := back.game(i)
			if not League.played(r) and (r[2] == 1 or r[3] == 1):
				fail("postmatch next lost a fixture")
				League.delete("NLPOST")
				return
	back.save()
	var again := League.open("NLPOST")
	League.delete("NLPOST")
	if again == null:
		fail("postmatch reopen failed")
		return
	if again.custom_teams() != [0, 1, 2, 3] or again.custom_game_count() != back.custom_game_count() \
			or again.game(idx)[4] != hg or again.game(idx)[5] != ag \
			or again.next_fixture_for(1) != back.next_fixture_for(1) \
			or LeagueHub.hub_route(again) != "hub" or again.season_over:
		fail("postmatch reopen lost roster/fixtures/result/state")
		return
	var rows := again.custom_standings()
	if rows.size() != 4:
		fail("postmatch standings teams %d" % rows.size())
		return
	var played_gp := 0
	for e in rows:
		played_gp += int((e as Dictionary)["gp"])
	if played_gp == 0:
		fail("postmatch standings not updated")
		return
	print("postmatch: played %d-%d in %d steps, standings GP total %d" % [hg, ag, steps, played_gp])
	print("new league: post-match persistence ok")

## consecutive results through the real path: three fixtures in Play Next
## Match order (natural, pinned 0-0, pinned nonzero), each recorded once via
## a real completed Sim, saved and reopened between results, with Schedule
## scores, standings, and next-fixture advancement verified throughout
func _nl_postmatch_multi() -> void:
	var src := LeagueScreens.sources(false)
	var flags := (0x7bff & ~0xc00 & ~MatchSettings.PERIOD_EXT) | MatchSettings.period_flags(0) | 0x200
	League.delete("NLPOSTM")
	var l := League.assemble_league("NLPOSTM", src, [1, 2], true, Session.save_block(),
		flags, false, MatchSettings.CAM_CLOSE, true, [0, 1, 2, 3], League.pinfo_create([1, 2]),
		{"conf": 1, "div": 1, "cgames": 1, "dgames": 1})
	l.save()
	var back := League.open("NLPOSTM")
	if back == null:
		fail("multimatch league did not reopen")
		League.delete("NLPOSTM")
		return
	var db := Database.open(back.file("TEAMS"), back.file("KEY"), back.file("ATT"))
	var scores := []
	for round_ in 3:
		var idx := back.next_fixture_for(1)
		if idx < 0:
			fail("multimatch round %d has no fixture" % round_)
			League.delete("NLPOSTM")
			return
		var rec0 := back.game(idx)
		var sim := Sim.new()
		sim.user1_team = 0
		sim.user2_team = 0
		sim.set_period_length(MatchSettings.PERIOD_SECONDS[MatchSettings.period_index(back.option_flags)])
		sim.set_teams(db.load_team(rec0[2]), db.load_team(rec0[3]))
		sim.assign_users()
		var steps := 0
		while not sim.finished and steps < 60000:
			sim.step(8, 8, 0, 0)
			sim.intermission_pending = false
			steps += 1
		if not sim.finished:
			fail("multimatch sim %d did not finish" % round_)
			League.delete("NLPOSTM")
			return
		if round_ == 1:
			sim.teams[0].goals = 0
			sim.teams[1].goals = 0
		elif round_ == 2 and sim.teams[0].goals == sim.teams[1].goals:
			sim.teams[0].goals = 2
			sim.teams[1].goals = 1
		var hg: int = sim.teams[0].goals
		var ag: int = sim.teams[1].goals
		back.custom_game_played(idx, sim)
		if not League.played(back.game(idx)) or back.game(idx)[4] != hg or back.game(idx)[5] != ag:
			fail("multimatch round %d not recorded" % round_)
			League.delete("NLPOSTM")
			return
		scores.append([idx, hg, ag])
		# re-recording must not duplicate or overwrite
		back.custom_game_played(idx, sim)
		if back.game(idx)[4] != hg or back.game(idx)[5] != ag:
			fail("multimatch round %d changed on re-record" % round_)
			League.delete("NLPOSTM")
			return
		back.save()
		var ro := League.open("NLPOSTM")
		if ro == null:
			fail("multimatch reopen %d failed" % round_)
			League.delete("NLPOSTM")
			return
		back = ro
		db = Database.open(back.file("TEAMS"), back.file("KEY"), back.file("ATT"))
		for s in scores:
			if not League.played(back.game(s[0])) or back.game(s[0])[4] != s[1] or back.game(s[0])[5] != s[2]:
				fail("multimatch round lost prior result %s" % str(s))
				League.delete("NLPOSTM")
				return
		if back.next_fixture_for(1) == idx:
			fail("multimatch next did not advance after round %d" % round_)
			League.delete("NLPOSTM")
			return
	var rows := back.custom_standings()
	if rows.size() != 4:
		fail("multimatch standings teams %d" % rows.size())
		League.delete("NLPOSTM")
		return
	var gp_total := 0
	for e in rows:
		gp_total += int((e as Dictionary)["gp"])
	if gp_total == 0:
		fail("multimatch standings never updated")
		League.delete("NLPOSTM")
		return
	League.delete("NLPOSTM")
	print("multimatch results %s standings GP total %d" % [str(scores), gp_total])
	print("new league: consecutive results persistence ok")

## match-completion gating: sports-desk returns (2) and direct finishes (1)
## both record through the real commit path; quits (0), missing sims, and
## replays of played fixtures record nothing. Fails against the old
## `played == 1` check, under which no normally finished match recorded.
func _nl_commit_result() -> void:
	if League.match_completed(0, 1) or League.match_completed(1, null) \
			or League.match_completed(2, null) or League.match_completed(7, 1):
		fail("completion predicate wrong")
		return
	if not League.match_completed(1, 1) or not League.match_completed(2, 1):
		fail("completion predicate rejected a finish")
		return
	var src := LeagueScreens.sources(false)
	var flags := (0x7bff & ~0xc00 & ~MatchSettings.PERIOD_EXT) | MatchSettings.period_flags(0) | 0x200
	League.delete("NLCOMMIT")
	var l := League.assemble_league("NLCOMMIT", src, [2, 3], true, Session.save_block(),
		flags, false, MatchSettings.CAM_CLOSE, true, [0, 1, 2, 3], League.pinfo_create([2, 3]),
		{"conf": 1, "div": 1, "cgames": 1, "dgames": 1})
	l.save()
	var back := League.open("NLCOMMIT")
	if back == null:
		fail("commit league did not reopen")
		League.delete("NLCOMMIT")
		return
	var db := Database.open(back.file("TEAMS"), back.file("KEY"), back.file("ATT"))
	# CPU-only fixtures simulate first, exactly like the hub pre-sim loop
	var simmed := back.sim_cpu_before(99)
	if simmed != [0] or not League.played(back.game(0)):
		fail("cpu pre-sim wrong %s" % str(simmed))
		League.delete("NLCOMMIT")
		return
	for i in back.custom_game_count():
		if i != 0 and League.played(back.game(i)):
			fail("pre-sim touched a human fixture %d" % i)
			League.delete("NLCOMMIT")
			return
	var idx := back.next_fixture_for(2)
	if idx < 0:
		fail("commit has no human fixture")
		League.delete("NLCOMMIT")
		return
	var sim := _nl_finished_sim(back, db, idx)
	if sim == null:
		fail("commit sim did not finish")
		League.delete("NLCOMMIT")
		return
	# quit and missing-sim completions record nothing
	if back.record_match(idx, 0, sim) or League.played(back.game(idx)):
		fail("quit completion recorded")
		League.delete("NLCOMMIT")
		return
	if back.record_match(idx, 2, null) or League.played(back.game(idx)):
		fail("simless completion recorded")
		League.delete("NLCOMMIT")
		return
	# sports-desk completion records exactly once (the old == 1 check lost it)
	if not back.record_match(idx, 2, sim):
		fail("sports-desk completion did not record")
		League.delete("NLCOMMIT")
		return
	var hg: int = sim.teams[0].goals
	var ag: int = sim.teams[1].goals
	if back.game(idx)[4] != hg or back.game(idx)[5] != ag:
		fail("commit wrote the wrong score")
		League.delete("NLCOMMIT")
		return
	if back.record_match(idx, 2, sim) or back.record_match(idx, 1, sim):
		fail("replayed completion duplicated")
		League.delete("NLCOMMIT")
		return
	back.save()
	var again := League.open("NLCOMMIT")
	League.delete("NLCOMMIT")
	if again == null:
		fail("commit reopen failed")
		return
	if not League.played(again.game(0)) or not League.played(again.game(idx)) \
			or again.game(idx)[4] != hg or again.game(idx)[5] != ag:
		fail("commit results lost on reopen")
		return
	if again.next_fixture_for(2) == idx or again.next_open_fixture() == 0:
		fail("commit next did not advance")
		return
	print("new league: completion gating + commit path ok")

## settings saves keep the setup trailer: persisting a league mid-session
## (in-match pause changes, settings dialogs) used to write the raw 0x75
## session block over the trailer game set, silently unmarking custom leagues
## (CUSTOM1 on disk: hub Schedule/Standings went empty and the hub route
## flipped to the legacy calendar). The route, fixtures and standings must
## survive a settings save and a reopen.
func _nl_trailer_strip() -> void:
	var src := LeagueScreens.sources(false)
	var flags := (0x7bff & ~0xc00 & ~MatchSettings.PERIOD_EXT) | MatchSettings.period_flags(0) | 0x200
	League.delete("NLSTRIP")
	var l := League.assemble_league("NLSTRIP", src, [2], true, Session.save_block(),
		flags, false, MatchSettings.CAM_CLOSE, true, [0, 1, 2, 3], League.pinfo_create([2]),
		{"conf": 1, "div": 1, "cgames": 1, "dgames": 1})
	l.save()
	if l.game_set.size() != 0x7c or not l.is_custom_league():
		fail("strip fixture not custom")
		League.delete("NLSTRIP")
		return
	var keep_league = Session.league
	var keep_dir := Session.league_dir
	var keep_name := Session.league_name
	var keep_mode := Session.mode
	Session.league = l
	Session.league_dir = "NLSTRIP.LP"
	Session.league_name = "NLSTRIP"
	Session.mode = 2
	var fe := FrontEnd.new()
	fe.save_game_set()
	fe.free()
	Session.league = keep_league
	Session.league_dir = keep_dir
	Session.league_name = keep_name
	Session.mode = keep_mode
	if l.game_set.size() != 0x7c or not l.is_custom_league() \
			or l.setup_trailer() != [false, MatchSettings.CAM_CLOSE, 3, 0, 0, 0, 0]:
		fail("settings save stripped the trailer %d/%s" % [l.game_set.size(), str(l.setup_trailer())])
		League.delete("NLSTRIP")
		return
	var back := League.open("NLSTRIP")
	League.delete("NLSTRIP")
	if back == null:
		fail("strip league did not reopen")
		return
	if LeagueHub.hub_route(back) != "hub" or back.custom_game_count() != 6 \
			or back.custom_teams() != [0, 1, 2, 3]:
		fail("settings save lost the hub route")
		return
	print("new league: settings saves keep the setup trailer ok")

## a game set stripped by a pre-fix save reopens as the custom league its
## sidecar describes: the hub route, fixtures and standings come back, and a
## recorded 0-0 agrees between the hub Schedule and the legacy calendar's
## team fixture list. Missing sidecars stay on the legacy flow untouched.
func _nl_trailer_heal() -> void:
	var src := LeagueScreens.sources(false)
	var flags := (0x7bff & ~0xc00 & ~MatchSettings.PERIOD_EXT) | MatchSettings.period_flags(0) | 0x200
	League.delete("NLHEAL")
	var l := League.assemble_league("NLHEAL", src, [2], true, Session.save_block(),
		flags, false, MatchSettings.CAM_CLOSE, true, [0, 1, 2, 3], League.pinfo_create([2]),
		{"conf": 1, "div": 1, "cgames": 1, "dgames": 1})
	l.save()
	l.game_set = l.game_set.slice(0, 0x75)
	l.save()
	var back := League.open("NLHEAL")
	if back == null:
		fail("stripped league did not reopen")
		League.delete("NLHEAL")
		return
	if back.game_set.size() != 0x78 or not back.is_custom_league() \
			or LeagueHub.hub_route(back) != "hub":
		fail("stripped league kept the legacy route")
		League.delete("NLHEAL")
		return
	if back.custom_game_count() != 6 or back.custom_teams() != [0, 1, 2, 3]:
		fail("stripped league lost fixtures")
		League.delete("NLHEAL")
		return
	var idx := back.next_fixture_for(2)
	if idx < 0:
		fail("heal league has no fixture for team 2")
		League.delete("NLHEAL")
		return
	var db := Database.open(back.file("TEAMS"), back.file("KEY"), back.file("ATT"))
	var sim := _nl_finished_sim(back, db, idx)
	if sim == null:
		fail("heal sim did not finish")
		League.delete("NLHEAL")
		return
	sim.teams[0].goals = 0
	sim.teams[1].goals = 0
	back.custom_game_played(idx, sim)
	back.save()
	var ro := League.open("NLHEAL")
	League.delete("NLHEAL")
	if ro == null:
		fail("healed league did not reopen after its match")
		return
	if LeagueHub.hub_route(ro) != "hub" or not League.played(ro.game(idx)) \
			or ro.game(idx)[4] != 0 or ro.game(idx)[5] != 0:
		fail("healed league lost its result")
		return
	var fe := FrontEnd.new()
	var ls := LeagueScreens.new(fe)
	var mine := ls.hub._sched_page_rows(ro, 2, 0)
	var all := ls.hub._sched_page_rows(ro, 2, 1)
	fe.free()
	var scored := 0
	for r: Dictionary in mine:
		if str(r["text"]).ends_with(" 0-0"):
			scored += 1
	for r: Dictionary in all:
		if str(r["text"]).ends_with(" 0-0"):
			scored += 1
	var cal := 0
	for i in ro.custom_game_count():
		var r := ro.game(i)
		if r[2] == 2 or r[3] == 2:
			cal += 1
	if mine.size() != 3 or all.size() != 6 or cal != 3 or scored != 2:
		fail("hub/legacy fixture mismatch %d/%d/%d/%d" % [mine.size(), all.size(), cal, scored])
		return
	var found := false
	for e in ro.custom_standings():
		if int((e as Dictionary)["team"]) == 2 and int((e as Dictionary)["gp"]) == 1 \
				and int((e as Dictionary)["t"]) == 1 and int((e as Dictionary)["p"]) == 1:
			found = true
	if not found:
		fail("healed standings wrong after 0-0")
		return
	# leagues without any custom schedule degrade gracefully (empty pages,
	# legacy route) instead of crashing or inventing fixtures
	var plain := League.new()
	if plain.custom_game_count() != 0 or not plain.custom_standings().is_empty() \
			or LeagueHub.hub_route(plain) != "legacy":
		fail("plain league mishandled")
		return
	print("new league: stripped game set heals on open ok")

## settings dialogs round-trip the setup trailer with their blocks: the
## Play-Off Settings return value keeps the input block's trailer, and a
## trailerless input stays trailerless (never invented)
func _nl_settings_trailer() -> void:
	var ref := Session.save_block()
	while ref.size() < 0x75:
		ref.append(0)
	ref.resize(0x75)
	ref.append_array(PackedByteArray([1, 2, 3, 4, 5, 6, 7]))
	var out := Session.save_block()
	out.encode_u32(0x59, 0x1234)
	var kept := League.reattach_trailer(out, ref)
	if kept.size() != 0x7c or kept.decode_u32(0x59) != 0x1234 \
			or kept.slice(0x75, 0x7c) != PackedByteArray([1, 2, 3, 4, 5, 6, 7]):
		fail("settings dialog dropped the trailer")
		return
	var short := League.reattach_trailer(Session.save_block(), Session.save_block())
	if short.size() != 0x75:
		fail("trailer invented on a trailerless block")
		return
	print("new league: settings dialogs keep the trailer ok")

## a prompt that opens straight from the menu (a league's password) brings its own page: the 640x480
## screen under it is black there, and a prompt on that would look like a dead game
func _nl_saved_backdrop() -> void:
	async_ok = true
	async_deadline = Time.get_ticks_msec() + 20000
	var fe: FrontEnd = load("res://tests/suites/InGameMenuTests.gd").SheetFront.new()
	root.add_child(fe)
	await process_frame
	var out := []
	var run := func(): out.append(await fe.text_entry_dialog("Password", 8, 6))
	run.call()
	for i in 4:
		await process_frame
	if not fe.sheet.opened or not fe.sheet.v.layer.visible or fe.sheet.v.rows_root.get_child_count() == 0 \
			or root.content_scale_size != Vector2i(MenuView.W, MenuView.H):
		fail("saved flow: the prompt has no page of its own")
	fe.ui.push_key(MenuHub.ESC)
	for i in 8:
		await process_frame
	if out.size() != 1 or fe.sheet.opened:
		fail("saved flow: Esc does not leave the prompt")
	fe.queue_free()
	print("new league: a prompt from the menu has its own page ok")

## backward compatibility: a per-fixture sidecar written before the explicit
## "known" list and the per-skater / per-goalie lines still reads. The legacy
## human snapshot (ext true, no known) reports every row known; the legacy
## simulated snapshot (no ext, no known) reports only the original six rows; a
## per-fixture roster built from such a snapshot carries its team totals but no
## player lines rather than crashing, and a legacy skater entry without a
## plus/minus reads 0.
func _nl_snapshot_compat() -> void:
	var src := LeagueScreens.sources(false)
	var flags := (0x7bff & ~0xc00 & ~MatchSettings.PERIOD_EXT) | MatchSettings.period_flags(0) | 0x200
	League.delete("NLCOMPAT")
	var l := League.assemble_league("NLCOMPAT", src, [2], true, Session.save_block(),
		flags, false, MatchSettings.CAM_CLOSE, true, [0, 1, 2, 3], League.pinfo_create([2]),
		{"conf": 1, "div": 1, "cgames": 1, "dgames": 1})
	var fx := [[0, 3], [2, 1], [0, 1]]
	var sc := [[4, 1], [2, 1], [0xff, 0xff]]
	for i in fx.size():
		l.set_game(i, PackedByteArray([10, 1 + i, fx[i][0], fx[i][1], sc[i][0], sc[i][1]]))
	l.set_games_played(0)
	# fixture 0: a pre-Task-1 human snapshot (ext true, no known/skaters/goalies)
	var hum := {"goals": 4, "shots": 22, "one_timers": 2, "pp_goals": 1,
		"power_plays": 5, "pp_time": 100, "pp_shots": 6, "penalty_count": 3,
		"penalty_minutes": 6, "faceoffs_won": 9, "offensive_faceoffs": 4,
		"hits": 10, "zone_time": 180, "passes": 30, "passes_completed": 20, "ext": true}
	l.store_fixture_stats(0, hum, hum)
	# fixture 1: a pre-Task-1 simulated snapshot (no ext, only the legacy six)
	# with one legacy skater line that predates the plus/minus field
	var simd := {"goals": 2, "shots": 18, "pp_goals": 0, "power_plays": 3,
		"penalty_count": 2, "penalty_minutes": 4,
		"skaters": [{"slot": 4, "g": 1, "a": 0, "pim": 0, "ppg": 0, "shg": 0, "sog": 2}]}
	l.store_fixture_stats(1, simd, {"goals": 1, "shots": 10})
	if League._snapshot_known(hum) != League.FSTAT_KEYS \
			or League._snapshot_known(simd) != League.SIM_STAT_KEYS:
		fail("legacy snapshot key resolution")
		League.delete("NLCOMPAT")
		return
	var t0 := l.custom_team_totals(0)
	if not bool(t0["ext"]) or int((t0["for"] as Dictionary)["pp_time"]) != 100 \
			or not bool((t0["known_for"] as Dictionary)["pp_time"]):
		fail("legacy human totals %s" % str(t0))
		League.delete("NLCOMPAT")
		return
	var t2 := l.custom_team_totals(2)
	if bool(t2["ext"]) or int((t2["for"] as Dictionary)["goals"]) != 2 \
			or not bool((t2["known_for"] as Dictionary)["goals"]) \
			or bool((t2["known_for"] as Dictionary)["pp_time"]) \
			or bool((t2["known_for"] as Dictionary)["hits"]):
		fail("legacy simulated totals %s" % str(t2))
		League.delete("NLCOMPAT")
		return
	var f0 := l.custom_fixture_team(0, 0)
	if f0.info == null or f0.goals != 4 or int(f0.player_stats[4][Team.ST_GOALS]) != 0:
		fail("legacy human fixture roster %s" % str([f0.goals, f0.player_stats[4]]))
		League.delete("NLCOMPAT")
		return
	var f1 := l.custom_fixture_team(1, 0)
	if int(f1.player_stats[4][Team.ST_GOALS]) != 1 \
			or int(f1.player_stats[4][Team.ST_PLUS_MINUS]) != 0:
		fail("legacy skater line without plus/minus %s" % str(f1.player_stats[4]))
		League.delete("NLCOMPAT")
		return
	print("new league: pre-existing snapshot sidecars still read ok")
	League.delete("NLCOMPAT")
