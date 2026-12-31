extends "res://tests/TestSuite.gd"
## LeagueHubTests: split out of the former single-file tests/run_tests.gd.
## The runner (tests/run_tests.gd) calls the entry points in the original order.

## hub routing: v3 custom leagues (explicit assignments) go to the hub;
## Originals and older sidecars without assignments keep the legacy flow
## (persisted metadata, so reopening agrees)
func _nl_hub_route() -> void:
	if LeagueHub.hub_rows() != ["Play next match", "Next match preview", "Simulate", "Edit lines", "Team settings", "League settings", "Regular season schedule", "Playoff schedule", "Playoff tree", "Standings", "League leaders", "Main menu"]:
		fail("hub rows %s" % str(LeagueHub.hub_rows()))
		return
	if LeagueHub.hub_rows().has("Game detail"):
		fail("hub must not offer Game Detail")
		return
	if LeagueHub.hub_rows().has("Penalty leaders"):
		fail("hub must not offer Penalty Leaders")
		return
	if LeagueHub.hub_row_enabled("play").size() != 12:
		fail("hub row enabled size %d" % LeagueHub.hub_row_enabled("play").size())
		return
	if LeagueHub.hub_sim_label("play") != "Simulate" \
			or LeagueHub.hub_sim_label("simulate_until") != "Simulate until my next game" \
			or LeagueHub.hub_sim_label("simulate_rest") != "Simulate remaining games":
		fail("hub simulate labels %s/%s/%s" % [LeagueHub.hub_sim_label("play"),
			LeagueHub.hub_sim_label("simulate_until"), LeagueHub.hub_sim_label("simulate_rest")])
		return
	if LeagueHub.hub_row_enabled("play") != [true, true, false, true, true, true, true, true, true, true, true, true] \
			or LeagueHub.hub_row_enabled("simulate_until") != [false, true, true, true, true, true, true, true, true, true, true, true] \
			or LeagueHub.hub_row_enabled("simulate_rest") != [false, true, true, true, true, true, true, true, true, true, true, true] \
			or LeagueHub.hub_row_enabled("advance")[0] != true \
			or LeagueHub.hub_row_enabled("advance")[1] != true \
			or LeagueHub.hub_row_enabled("advance")[2] != false:
		fail("hub row enabled %s" % str(LeagueHub.hub_row_enabled("play")))
		return
	if LeagueHub.hub_route(null) != "legacy":
		fail("null routed to hub")
		return
	var o := League.new()
	if LeagueHub.hub_route(o) != "legacy":
		fail("original routed to hub")
		return
	var v1 := League.new()
	v1.game_set = Session.save_block()
	while v1.game_set.size() < 0x78:
		v1.game_set.append(0)
	v1.game_set[0x77] = 1
	v1.files["CUSTOM"] = PackedByteArray([2, 3, 7])
	if LeagueHub.hub_route(v1) != "legacy":
		fail("v1 custom routed to hub")
		return
	var v2 := League.new()
	v2.game_set = v1.game_set.duplicate()
	v2.files["CUSTOM"] = PackedByteArray([2, 3, 7, 1, 1, 1, 1, 3, 0])
	if LeagueHub.hub_route(v2) != "legacy":
		fail("v2 custom without assignments routed to hub")
		return
	if v2.custom_sched().get("xgames", 0) != 1:
		fail("v2 cross-conference default changed")
		return
	var v3 := League.new()
	v3.game_set = v1.game_set.duplicate()
	v3.files["CUSTOM"] = PackedByteArray([2, 3, 7, 1, 1, 1, 1, 3, 0, 0, 1, 0, 1])
	if LeagueHub.hub_route(v3) != "hub":
		fail("v3 custom kept on legacy flow")
		return
	if v3.custom_assign() != {3: {"conf": 0, "div": 1}, 7: {"conf": 0, "div": 1}}:
		fail("v3 assignments misread %s" % str(v3.custom_assign()))
		return
	if v3.custom_sched().get("xgames", 0) != 1:
		fail("v3 cross-conference default changed")
		return
	# direct-launch parameters: persisted fixture teams with the
	# controller's side resolved (home side 0, away side 1)
	var ml := League.new()
	var msch := PackedByteArray()
	msch.resize(2 + 2 * 6)
	ml.files["SCHEDULE"] = msch
	ml.set_game(0, PackedByteArray([10, 1, 3, 7, 0xff, 0xff]))
	if LeagueHub.hub_match_params(ml, 3, 0) != {"home": 3, "away": 7, "side": 0} \
			or LeagueHub.hub_match_params(ml, 7, 0) != {"home": 3, "away": 7, "side": 1}:
		fail("hub match params")
		return
	print("new league: hub routing ok")

## fixture results: scores persist per fixture in order, the next fixture
## advances, re-recording never duplicates, reopening restores everything
func _nl_hub_fixtures() -> void:
	var src := LeagueScreens.sources(false)
	League.delete("NLHUBFIX")
	var l := League.assemble_league("NLHUBFIX", src, [1, 2], true, Session.save_block(),
		0x7bff, false, MatchSettings.CAM_CLOSE, true, [0, 1, 2, 3], League.pinfo_create([1, 2]),
		{"conf": 1, "div": 1, "cgames": 1, "dgames": 1})
	var count := l.custom_game_count()
	if count != 6 or l.next_open_fixture() != 0 or l.custom_complete():
		fail("custom fixture start %d/%d" % [count, l.next_open_fixture()])
		League.delete("NLHUBFIX")
		return
	for i in count:
		if l.next_open_fixture() != i:
			fail("next did not advance to %d" % i)
			League.delete("NLHUBFIX")
			return
		var rec := l.game(i)
		if l.next_fixture_for(rec[2]) != i or l.next_fixture_for(rec[3]) != i:
			fail("team next wrong at %d" % i)
			League.delete("NLHUBFIX")
			return
		l.custom_record_score(i, i + 1, i)
		if League.played(l.game(i)) == false or l.game(i)[4] != i + 1 or l.game(i)[5] != i:
			fail("score not recorded at %d" % i)
			League.delete("NLHUBFIX")
			return
	if l.next_open_fixture() != -1 or not l.custom_complete() or l.games_played() != count:
		fail("custom season did not complete")
		League.delete("NLHUBFIX")
		return
	l.custom_record_score(0, 9, 9)
	if l.game(0)[4] != 9 or l.games_played() != count:
		fail("re-record duplicated or lost")
		League.delete("NLHUBFIX")
		return
	l.save()
	var back := League.open("NLHUBFIX")
	League.delete("NLHUBFIX")
	if back == null:
		fail("fixture league did not reopen")
		return
	# (the season is over only after the playoffs)
	if back.next_open_fixture() != -1 or not back.custom_complete() \
			or back.season_over or back.game(0)[4] != 9 or back.humans() != [1, 2]:
		fail("reopen lost fixture results")
		return
	print("new league: fixture results + next-match state ok")

## hub next-action derivation and AI-vs-AI simulation: CPU-only fixtures
## standing before the controller's next game gate Play Next Match behind
## Simulate Until My Next Game; simulation runs in schedule order, never
## touches human games, advances the standings and persists.
func _nl_hub_simulate() -> void:
	var src := LeagueScreens.sources(false)
	League.delete("NLHUBSIM")
	var l := League.assemble_league("NLHUBSIM", src, [2], true, Session.save_block(),
		0x7bff, false, MatchSettings.CAM_CLOSE, true, [0, 1, 2, 3], League.pinfo_create([2]),
		{"conf": 1, "div": 1, "cgames": 1, "dgames": 1})
	# controlled order: CPU 0v1, then human 2v3, then the rest of the round robin
	var fx := [[0, 1], [2, 3], [0, 2], [1, 3], [0, 3], [1, 2]]
	for i in fx.size():
		l.set_game(i, PackedByteArray([10, 1 + i, fx[i][0], fx[i][1], 0xff, 0xff]))
	l.set_games_played(0)
	if l.hub_action(2) != "simulate_until":
		fail("hub action not simulate_until: %s" % l.hub_action(2))
		League.delete("NLHUBSIM")
		return
	if LeagueHub.hub_row_enabled("simulate_until")[0] \
			or not LeagueHub.hub_row_enabled("simulate_until")[2]:
		fail("simulate gate wrong")
		League.delete("NLHUBSIM")
		return
	var before := l.custom_standings()
	var done := l.simulate_until(2)
	if done != [0] or not League.played(l.game(0)) or League.played(l.game(1)):
		fail("simulate_until wrong %s" % str(done))
		League.delete("NLHUBSIM")
		return
	if l.custom_standings() == before:
		fail("simulated game did not move the standings")
		League.delete("NLHUBSIM")
		return
	if l.hub_action(2) != "play":
		fail("hub action did not flip to play: %s" % l.hub_action(2))
		League.delete("NLHUBSIM")
		return
	if not l.simulate_until(2).is_empty():
		fail("simulate_until not idempotent")
		League.delete("NLHUBSIM")
		return
	for i in [1, 2, 5]:
		l.custom_record_score(i, 2, 1)
	if l.hub_action(2) != "simulate_rest":
		fail("hub action not simulate_rest: %s" % l.hub_action(2))
		League.delete("NLHUBSIM")
		return
	var rest := l.simulate_rest(2)
	# the regular season is complete but the play-offs have not been seeded:
	# the season is not over yet, the hub offers Advance to Playoffs
	if rest != [3, 4] or not l.custom_complete() or l.next_open_fixture() != -1 \
			or l.season_over or l.custom_season_over():
		fail("simulate_rest wrong %s complete=%s over=%s" % [str(rest),
			str(l.custom_complete()), str(l.season_over)])
		League.delete("NLHUBSIM")
		return
	if l.hub_action(2) != "advance":
		fail("hub action not advance: %s" % l.hub_action(2))
		League.delete("NLHUBSIM")
		return
	l.save()
	var back := League.open("NLHUBSIM")
	League.delete("NLHUBSIM")
	if back == null:
		fail("simulate league did not reopen")
		return
	if back.next_open_fixture() != -1 or not back.custom_complete() \
			or back.hub_action(2) != "advance" or not League.played(back.game(0)) \
			or not League.played(back.game(4)):
		fail("simulate results lost on reopen")
		return
	print("new league: hub next action + AI simulation ok")

## play-off bracket from the frozen standings: the configured qualifiers seed
## highest against lowest, byes fall to the top seeds, and advancement runs
## the tree to a champion
func _nl_playoffs() -> void:
	var src := LeagueScreens.sources(false)
	# --- four qualifiers: exactly 1-4 and 2-3, champion by strength ---
	League.delete("NLPOFF4")
	var l := League.assemble_league("NLPOFF4", src, [0], true, Session.save_block(),
		0x7bff, false, MatchSettings.CAM_CLOSE, true, [0, 1, 2, 3], League.pinfo_create([0]),
		{"conf": 1, "div": 1, "cgames": 1, "dgames": 1})
	_force_standings(l)
	if not l.custom_complete() or l.playoffs_started() or l.hub_action(0) != "advance":
		fail("playoff start state")
		League.delete("NLPOFF4")
		return
	var fep := FrontEnd.new()
	var lsp := LeagueScreens.new(fep)
	var empty_tree := lsp.hub.playoff_bracket(l)
	var empty_page := lsp.hub.playoff_tree_page(l)
	fep.free()
	if not empty_tree.is_empty() or empty_page["text"][0] != "The playoffs have not started.":
		fail("empty tree %s %s" % [str(empty_tree), str(empty_page)])
		League.delete("NLPOFF4")
		return
	if not l.advance_to_playoffs() or not l.playoffs_started() or l.custom_playoff_champion() >= 0:
		fail("advance_to_playoffs failed")
		League.delete("NLPOFF4")
		return
	if l.custom_series_length() != 7:
		fail("series length %d" % l.custom_series_length())
		League.delete("NLPOFF4")
		return
	var s0 := l.game(League.SEASON_GAMES)
	var s1 := l.game(League.SEASON_GAMES + 7)
	if s0[2] != 0 or s0[3] != 3 or s1[2] != 1 or s1[3] != 2:
		fail("4-team seeding %s/%s" % [str(s0), str(s1)])
		League.delete("NLPOFF4")
		return
	if l.hub_action(0) != "play":
		fail("hub action in playoffs: %s" % l.hub_action(0))
		League.delete("NLPOFF4")
		return
	# the better seed (home) wins each first-round series, so the higher seeds
	# meet in the final (0 vs 1)
	for s in 2:
		for g in l.custom_series_length():
			var rec := l.game(League.SEASON_GAMES + s * 7 + g)
			if rec[2] < 26 and rec[3] < 26:
				l.custom_record_score(League.SEASON_GAMES + s * 7 + g, 3, 0)
	if l.custom_series_winner(l._playoffs(), 0, 7) != 0 \
			or l.custom_series_winner(l._playoffs(), 1, 7) != 1:
		fail("4-team series winners %d/%d" % [l.custom_series_winner(l._playoffs(), 0, 7),
			l.custom_series_winner(l._playoffs(), 1, 7)])
		League.delete("NLPOFF4")
		return
	# advancing with the controller (0) alive seeds the final from the round-0
	# winners and leaves the controller's series alone; a second advance must
	# not rebuild that round and wipe a recorded result
	l.custom_playoff_advance(0)
	var fin := l.custom_playoff_next_for(0)
	if fin != League.SEASON_GAMES + 14 or l.game(fin)[2] != 0 or l.game(fin)[3] != 1:
		fail("final not seeded for controller %d %s" % [fin, str(l.game(fin))])
		League.delete("NLPOFF4")
		return
	l.custom_record_score(fin, 4, 0)
	l.custom_playoff_advance(0)
	if not League.played(l.game(fin)):
		fail("advance rebuild wiped a recorded play-off game")
		League.delete("NLPOFF4")
		return
	l.custom_playoff_advance(-1)
	var champ := l.custom_playoff_champion()
	if not l.playoffs_over() or champ < 0 or champ > 1 \
			or not l.season_over or not l.custom_season_over() or l.hub_action(0) != "complete":
		fail("4-team champion %d over=%s" % [champ, str(l.season_over)])
		League.delete("NLPOFF4")
		return
	l.save()
	var b4 := League.open("NLPOFF4")
	if b4 == null:
		fail("playoff league did not reopen")
		League.delete("NLPOFF4")
		return
	var fet := FrontEnd.new()
	var lst := LeagueScreens.new(fet)
	var tree := lst.hub.playoff_bracket(b4)
	var over := lst.hub.season_over_lines(b4)
	fet.free()
	League.delete("NLPOFF4")
	if b4.custom_playoff_champion() != champ or not b4.custom_season_over():
		fail("playoff champion lost on reopen")
		return
	# the tree: the semifinals with their seeds and wins, then the final with the champion
	var names: Array = tree["rounds"].map(func(r): return r["name"])
	var semis: Array = tree["rounds"][0]["series"]
	var last: Array = tree["rounds"][1]["series"]
	var full := Database.cstring(b4.file("TEAMS"), champ * League.TEAM + 5, 21)
	if names != ["Semifinals", "Final"] or semis.size() != 2 or last.size() != 1 or tree["champion"] != full \
			or semis[0].map(func(e): return e["seed"]) != ["1", "4"] or semis[1].map(func(e): return e["seed"]) != ["2", "3"] \
			or not semis[0][0]["won"] or semis[0][1]["won"] or semis[0][0]["wins"] != "4" \
			or last[0].filter(func(e): return e["won"]).map(func(e): return e["name"]) != [full]:
		fail("tree %s" % str(tree))
		return
	if over != ["The season is complete.", "Champions: " + full]:
		fail("season over note %s" % str(over))
		return
	# --- six qualifiers: the top two seeds get byes in the first round ---
	League.delete("NLPOFF6")
	var m := League.assemble_league("NLPOFF6", src, [0], true, Session.save_block(),
		0x7bff, false, MatchSettings.CAM_CLOSE, true, [0, 1, 2, 3, 4, 5], League.pinfo_create([0]),
		{"conf": 1, "div": 1, "cgames": 1, "dgames": 1})
	_force_standings(m)
	if m.custom_playoff_teams() != 6 or not m.advance_to_playoffs():
		fail("6-team bracket did not build")
		League.delete("NLPOFF6")
		return
	var po := m._playoffs()
	if League.custom_series_winner(po, 0, 7) != 0 \
			or League.custom_series_winner(po, 2, 7) != 1:
		fail("6-team byes %d/%d" % [League.custom_series_winner(po, 0, 7),
			League.custom_series_winner(po, 2, 7)])
		League.delete("NLPOFF6")
		return
	var by := m.game(League.SEASON_GAMES + 7 * 1)
	var by2 := m.game(League.SEASON_GAMES + 7 * 3)
	if by[2] != 3 or by[3] != 4 or by2[2] != 2 or by2[3] != 5:
		fail("6-team first round %s/%s" % [str(by), str(by2)])
		League.delete("NLPOFF6")
		return
	# a bye stands in the tree beside the team that goes on
	var fe6 := FrontEnd.new()
	var first: Array = LeagueScreens.new(fe6).hub.playoff_bracket(m)["rounds"][0]["series"]
	fe6.free()
	if first[0][0]["seed"] != "1" or not first[0][0]["won"] or first[0][1]["name"] != "Bye" or first[1].any(func(e): return e["name"] == "Bye"):
		fail("6-team tree byes %s" % str(first))
		League.delete("NLPOFF6")
		return
	m.custom_playoff_advance(-1)
	var champ6 := m.custom_playoff_champion()
	if not m.playoffs_over() or champ6 < 0 or champ6 > 5:
		fail("6-team champion %d" % champ6)
		League.delete("NLPOFF6")
		return
	League.delete("NLPOFF6")
	print("new league: seeded playoffs + champion ok")

## play every custom fixture with the stronger (lower-numbered) team forced
## to win, so the final standings order is strictly by team number
func _force_standings(l: League) -> void:
	var career: PackedByteArray = l.file("CAREER").duplicate()
	for i in l.custom_game_count():
		var rec := l.game(i)
		l.sim_game(i, career, 0 if rec[2] < rec[3] else 1)

## standings derive from persisted results: points order, tie-breaks, zeros
## at creation, never any overtime losses
func _nl_hub_standings() -> void:
	var src := LeagueScreens.sources(false)
	League.delete("NLHUBST")
	var l := League.assemble_league("NLHUBST", src, [0], true, Session.save_block(),
		0x7bff, false, MatchSettings.CAM_CLOSE, true, [0, 1, 2, 3], League.pinfo_create([0]),
		{"conf": 1, "div": 1, "cgames": 1, "dgames": 1})
	for e in l.custom_standings():
		var d := e as Dictionary
		if int(d["gp"]) != 0 or int(d["p"]) != 0 or int(d["otl"]) != 0:
			fail("standings not zeroed at creation")
			League.delete("NLHUBST")
			return
	var tbl: PackedByteArray = l.files["TEAMS"]
	for tc in [[0, 3, 2, 1, 0, 10, 5], [1, 3, 1, 0, 2, 8, 6], [3, 3, 0, 3, 0, 2, 9]]:
		var b: int = int(tc[0]) * League.TEAM + 0x28
		tbl[b] = int(tc[1])
		tbl[b + 1] = int(tc[2])
		tbl[b + 2] = int(tc[3])
		tbl[b + 3] = int(tc[4])
		tbl.encode_u16(b + 4, int(tc[5]))
		tbl.encode_u16(b + 6, int(tc[6]))
	var rows := l.custom_standings()
	League.delete("NLHUBST")
	if (rows as Array).map(func(e: Dictionary) -> int: return int(e["team"])) != [0, 1, 3, 2]:
		fail("standings order %s" % str(rows))
		return
	if (rows as Array).map(func(e: Dictionary) -> int: return int(e["p"])) != [4, 4, 0, 0]:
		fail("standings points %s" % str(rows))
		return
	for e in rows:
		if int((e as Dictionary)["otl"]) != 0:
			fail("standings invented overtime losses")
			return
	var r0: Dictionary = rows[0]
	if int(r0["gf"]) != 10 or int(r0["ga"]) != 5 or int(r0["gp"]) != 3:
		fail("standings row %s" % str(r0))
		return
	print("new league: standings from persisted results ok")

## one team's persisted standings row [gp, w, t, l, gf, ga, p]
func _std_row(l: League, team: int) -> Array:
	for e in l.custom_standings():
		var d := e as Dictionary
		if int(d["team"]) == team:
			return [int(d["gp"]), int(d["w"]), int(d["t"]), int(d["l"]),
				int(d["gf"]), int(d["ga"]), int(d["p"])]
	return []

func _std_gp(l: League, team: int) -> int:
	var r := _std_row(l, team)
	return int(r[0]) if r.size() > 0 else -1

## a completed Sim for one fixture with the score forced (record_result reads
## the team goals and the per-side stats a real game left behind)
func _nl_score_sim(l: League, db: Database, idx: int, hg: int, ag: int) -> Sim:
	var sim := _nl_finished_sim(l, db, idx)
	if sim != null:
		sim.teams[0].goals = hg
		sim.teams[1].goals = ag
	return sim

## every team's standings row, keyed by team, for a before/after comparison
func _std_snapshot(l: League) -> Dictionary:
	var snap := {}
	for e in l.custom_standings():
		var d := e as Dictionary
		snap[int(d["team"])] = _std_row(l, int(d["team"]))
	return snap

## the fixture's result contributed exactly once to BOTH teams: games played,
## win/tie/loss, goals for and against and points must all follow the score
func _nl_result_counted(l: League, idx: int, before: Dictionary) -> String:
	var rec := l.game(idx)
	var h := int(rec[2])
	var a := int(rec[3])
	var hg := int(rec[4])
	var ag := int(rec[5])
	var rh := _std_row(l, h)
	var ra := _std_row(l, a)
	var bh: Array = before[h]
	var ba: Array = before[a]
	var err := ""
	if int(rh[0]) != int(bh[0]) + 1:
		err += "home gp %d->%d " % [int(bh[0]), int(rh[0])]
	if int(ra[0]) != int(ba[0]) + 1:
		err += "away gp %d->%d " % [int(ba[0]), int(ra[0])]
	if int(rh[4]) != int(bh[4]) + hg or int(rh[5]) != int(bh[5]) + ag:
		err += "home goals "
	if int(ra[4]) != int(ba[4]) + ag or int(ra[5]) != int(ba[5]) + hg:
		err += "away goals "
	var hw := 0
	var hl := 0
	var ht := 0
	var aw := 0
	var al := 0
	var at := 0
	if hg > ag:
		hw = 1
		al = 1
	elif ag > hg:
		aw = 1
		hl = 1
	else:
		ht = 1
		at = 1
	if int(rh[1]) != int(bh[1]) + hw or int(rh[2]) != int(bh[2]) + ht or int(rh[3]) != int(bh[3]) + hl:
		err += "home w/t/l "
	if int(ra[1]) != int(ba[1]) + aw or int(ra[2]) != int(ba[2]) + at or int(ra[3]) != int(ba[3]) + al:
		err += "away w/t/l "
	if int(rh[6]) != int(bh[6]) + hw * 2 + ht:
		err += "home points "
	if int(ra[6]) != int(ba[6]) + aw * 2 + at:
		err += "away points "
	return err

## both teams of a completed fixture receive the result: the human opponent
## used to stay at 0 GP because custom_game_played recorded only human sides
## (simulated fixtures already updated both through sim_game). Covers the 0-0
## tie, a decided human game, an AI game, mixed home/away and the final
## regular-season fixture, then save/reopen without duplicate counting.
func _nl_standings_both_sides() -> void:
	var src := LeagueScreens.sources(false)
	var flags := (0x7bff & ~0xc00 & ~MatchSettings.PERIOD_EXT) | MatchSettings.period_flags(0) | 0x200
	League.delete("NLSTDBOTH")
	var l := League.assemble_league("NLSTDBOTH", src, [2], true, Session.save_block(),
		flags, false, MatchSettings.CAM_CLOSE, true, [0, 1, 2, 3], League.pinfo_create([2]),
		{"conf": 1, "div": 1, "cgames": 1, "dgames": 1})
	# controlled order: the last fixture is AI-vs-AI (the reported final game)
	var fx := [[2, 3], [0, 1], [0, 2], [1, 3], [1, 2], [0, 3]]
	for i in fx.size():
		l.set_game(i, PackedByteArray([10, 1 + i, fx[i][0], fx[i][1], 0xff, 0xff]))
	l.set_games_played(0)
	var db := Database.open(l.file("TEAMS"), l.file("KEY"), l.file("ATT"))
	# 1) the human's opening game: a 0-0 tie for BOTH teams
	var s0 := _nl_score_sim(l, db, 0, 0, 0)
	if s0 == null:
		fail("standings-both: opening sim did not finish")
		League.delete("NLSTDBOTH")
		return
	l.custom_game_played(0, s0)
	var r2 := _std_row(l, 2)
	var r3 := _std_row(l, 3)
	if r2 != [1, 0, 1, 0, 0, 0, 1] or r3 != [1, 0, 1, 0, 0, 0, 1]:
		fail("0-0 tie not counted for both teams: %s %s" % [str(r2), str(r3)])
		League.delete("NLSTDBOTH")
		return
	var err := ""
	var snap := _std_snapshot(l)
	# 2) an AI-vs-AI fixture records both sides
	l.sim_game(1, l.file("CAREER").duplicate())
	err += _nl_result_counted(l, 1, snap)
	# 3) a decided human game (team 2 away, 1-3) updates both teams
	snap = _std_snapshot(l)
	var s2 := _nl_score_sim(l, db, 2, 1, 3)
	l.custom_game_played(2, s2)
	err += _nl_result_counted(l, 2, snap)
	if _std_row(l, 2) != [2, 1, 1, 0, 3, 1, 3]:
		fail("decided human game wrong: %s" % str(_std_row(l, 2)))
		League.delete("NLSTDBOTH")
		return
	# 4) another AI fixture, then a human tie on a different fixture
	snap = _std_snapshot(l)
	l.sim_game(3, l.file("CAREER").duplicate())
	err += _nl_result_counted(l, 3, snap)
	snap = _std_snapshot(l)
	var s4 := _nl_score_sim(l, db, 4, 2, 2)
	l.custom_game_played(4, s4)
	err += _nl_result_counted(l, 4, snap)
	# 5) the final regular-season fixture: AI-vs-AI, both teams must receive it
	snap = _std_snapshot(l)
	l.sim_game(5, l.file("CAREER").duplicate())
	err += _nl_result_counted(l, 5, snap)
	if err != "":
		fail("result not counted for both sides: " + err)
		League.delete("NLSTDBOTH")
		return
	if not l.custom_complete():
		fail("standings-both: season incomplete")
		League.delete("NLSTDBOTH")
		return
	# every team played 3, W+L+T == GP, goals for and against balance
	var gp_total := 0
	var gf_total := 0
	var ga_total := 0
	for t in 4:
		var r := _std_row(l, t)
		gp_total += int(r[0])
		gf_total += int(r[4])
		ga_total += int(r[5])
		if int(r[0]) != 3 or int(r[1]) + int(r[2]) + int(r[3]) != 3:
			fail("standings-both: team %d row %s" % [t, str(r)])
			League.delete("NLSTDBOTH")
			return
	if gp_total != 12 or gf_total != ga_total:
		fail("standings-both totals gp %d gf %d ga %d" % [gp_total, gf_total, ga_total])
		League.delete("NLSTDBOTH")
		return
	# 6) save/reopen keeps the rows; replaying a fixture never duplicates
	var before := l.custom_standings()
	l.save()
	var back := League.open("NLSTDBOTH")
	if back == null:
		fail("standings-both: reopen failed")
		League.delete("NLSTDBOTH")
		return
	if back.custom_standings() != before:
		fail("standings-both: standings changed on reopen")
		League.delete("NLSTDBOTH")
		return
	back.custom_game_played(4, s4)
	back.custom_game_played(0, s0)
	if back.custom_standings() != before:
		fail("standings-both: replaying a result duplicated standings")
		League.delete("NLSTDBOTH")
		return
	League.delete("NLSTDBOTH")
	print("new league: both sides of every result counted ok")

## zero every skater's per-game line so a controlled fixture contributes
## exactly the statistics the test chooses
func _nl_zero_skaters(sim: Sim) -> void:
	for t in 2:
		for p in 25:
			sim.teams[t].player_stats[p] = PackedInt32Array([0, 0, 0, 0, 0, 0, 0, 0])

func _nl_set_stat(sim: Sim, side: int, slot: int, g: int, a: int, pim: int) -> void:
	sim.teams[side].player_stats[slot][Team.ST_GOALS] = g
	sim.teams[side].player_stats[slot][Team.ST_ASSISTS] = a
	sim.teams[side].player_stats[slot][Team.ST_PIM] = pim

func _nl_leader_ids(list: Array) -> Array:
	return list.map(func(e: Dictionary) -> int: return int(e["team"]) * 25 + int(e["slot"]))

## accumulated regular-season player statistics and the two leaderboards:
## goals/assists/points and real penalty minutes come from SEASON.DB (both
## human and simulated fixtures), a fresh league starts clean, sorting is by
## points then goals then assists then identity, play-off statistics are
## excluded, the 50-cap holds, and everything survives save/reopen.
func _nl_player_leaders() -> void:
	var src := LeagueScreens.sources(false)
	var flags := (0x7bff & ~0xc00 & ~MatchSettings.PERIOD_EXT) | MatchSettings.period_flags(0) | 0x200
	League.delete("NLLEAD")
	var l := League.assemble_league("NLLEAD", src, [2], true, Session.save_block(),
		flags, false, MatchSettings.CAM_CLOSE, true, [0, 1, 2, 3], League.pinfo_create([2]),
		{"conf": 1, "div": 1, "cgames": 1, "dgames": 1})
	var fx := [[2, 3], [0, 1], [0, 2], [1, 3], [1, 2], [0, 3]]
	for i in fx.size():
		l.set_game(i, PackedByteArray([10, 1 + i, fx[i][0], fx[i][1], 0xff, 0xff]))
	l.set_games_played(0)
	# a fresh custom season owns its statistics: no base-database leakage
	for e in l.custom_skater_stats():
		var ed := e as Dictionary
		if int(ed["gp"]) != 0 or int(ed["pim"]) != 0 or int(ed["p"]) != 0:
			fail("fresh league leaked base statistics %s" % str(ed))
			League.delete("NLLEAD")
			return
	if not l.custom_top_scorers().is_empty() or not l.custom_penalty_leaders().is_empty():
		fail("fresh league already has leaders")
		League.delete("NLLEAD")
		return
	var db := Database.open(l.file("TEAMS"), l.file("KEY"), l.file("ATT"))
	# fixture 0 [2,3]: team2 slot4 4+0, team3 slot7 1+1
	var s0 := _nl_finished_sim(l, db, 0)
	_nl_zero_skaters(s0)
	_nl_set_stat(s0, 0, 4, 4, 0, 0)
	_nl_set_stat(s0, 1, 7, 1, 1, 6)
	l.custom_game_played(0, s0)
	# fixture 2 [0,2]: team0 slots 2/8/3 and team2 slot4 accumulates
	var s2 := _nl_finished_sim(l, db, 2)
	_nl_zero_skaters(s2)
	_nl_set_stat(s2, 0, 2, 2, 2, 10)
	_nl_set_stat(s2, 0, 8, 2, 2, 0)
	_nl_set_stat(s2, 0, 3, 2, 1, 0)
	_nl_set_stat(s2, 1, 4, 1, 0, 0)
	l.custom_game_played(2, s2)
	# fixture 4 [1,2]: team1 slot2 1+2 (slot 5 is scratched), 6 PIM
	var s4 := _nl_finished_sim(l, db, 4)
	_nl_zero_skaters(s4)
	_nl_set_stat(s4, 0, 2, 1, 2, 6)
	l.custom_game_played(4, s4)
	var want_scorers := [2 * 25 + 4, 0 * 25 + 2, 0 * 25 + 8, 0 * 25 + 3, 1 * 25 + 2, 3 * 25 + 7]
	if _nl_leader_ids(l.custom_top_scorers()) != want_scorers:
		fail("top scorer order %s" % str(_nl_leader_ids(l.custom_top_scorers())))
		League.delete("NLLEAD")
		return
	if _nl_leader_ids(l.custom_penalty_leaders()) != [0 * 25 + 2, 1 * 25 + 2, 3 * 25 + 7]:
		fail("penalty order %s" % str(_nl_leader_ids(l.custom_penalty_leaders())))
		League.delete("NLLEAD")
		return
	var top0 := l.custom_top_scorers()
	if int((top0[0] as Dictionary)["g"]) != 5 or int((top0[0] as Dictionary)["a"]) != 0 \
			or int((top0[0] as Dictionary)["p"]) != 5:
		fail("accumulated scorer wrong %s" % str(top0[0]))
		League.delete("NLLEAD")
		return
	var pen0: Dictionary = l.custom_penalty_leaders()[0]
	if int(pen0["pim"]) != 10:
		fail("penalty minutes wrong %s" % str(pen0))
		League.delete("NLLEAD")
		return
	# the all-teams Player Stats leaderboard: points and PIM match the two
	# legacy leaderboards, the goals category top is the 5-goal scorer, and the
	# shooting % needs a shot on goal (none here) so it is empty
	if _nl_leader_ids(l.custom_skater_leaders("p")) != want_scorers \
			or _nl_leader_ids(l.custom_skater_leaders("pim")) != [0 * 25 + 2, 1 * 25 + 2, 3 * 25 + 7]:
		fail("skater leaderboard points/pim %s" % str(_nl_leader_ids(l.custom_skater_leaders("p"))))
		League.delete("NLLEAD")
		return
	if _nl_leader_ids(l.custom_skater_leaders("g"))[0] != 2 * 25 + 4:
		fail("skater leaderboard goals top %s" % str(_nl_leader_ids(l.custom_skater_leaders("g"))))
		League.delete("NLLEAD")
		return
	if not l.custom_skater_leaders("pct").is_empty():
		fail("shooting %% leaderboard accepted a zero-shot player")
		League.delete("NLLEAD")
		return
	if l.custom_skater_leaders("pm").is_empty():
		fail("plus/minus leaderboard dropped every qualified skater")
		League.delete("NLLEAD")
		return
	# the leaderboard table wording
	var lhead := LeagueHub.leaderboard_header()
	if lhead.find("Player") < 0 or lhead.find("SOG") < 0 or lhead.find("Pct") < 0 \
			or LeagueHub.leader_field(7) != "pct":
		fail("leaderboard header/field %s" % lhead)
		League.delete("NLLEAD")
		return
	# the per-category cap and the deterministic order
	if _nl_leader_ids(l.custom_skater_leaders("p", 2)) != want_scorers.slice(0, 2):
		fail("leaderboard cap %s" % str(_nl_leader_ids(l.custom_skater_leaders("p", 2))))
		League.delete("NLLEAD")
		return
	var l_one := _nl_leader_ids(l.custom_skater_leaders("p"))
	var l_two := _nl_leader_ids(l.custom_skater_leaders("p"))
	if l_one != l_two:
		fail("leaderboard order is not deterministic")
		League.delete("NLLEAD")
		return
	# the display rows use the required wording and the hub lists them
	if LeagueHub.top_scorer_rows(l)[0] != "1. %s 5+0" % str(top0[0]["name"]) \
			or LeagueHub.penalty_leader_rows(l)[0] != "1. %s 10 minutes" % str(pen0["name"]):
		fail("leader rows wording %s / %s" % [str(LeagueHub.top_scorer_rows(l)[0]),
			str(LeagueHub.penalty_leader_rows(l)[0])])
		League.delete("NLLEAD")
		return
	var empty_rows: Array = []
	if LeagueHub.top_scorer_rows(l, 0) != ["No points have been scored yet."] \
			or LeagueHub.penalty_leader_rows(l, 0) != ["No penalties have been recorded yet."]:
		fail("empty leader wording %s" % str(empty_rows))
		League.delete("NLLEAD")
		return
	# the 50-cap and fewer-than-50 cases
	if l.custom_top_scorers(2).size() != 2 or _nl_leader_ids(l.custom_top_scorers(2)) != want_scorers.slice(0, 2):
		fail("top scorer cap")
		League.delete("NLLEAD")
		return
	if l.custom_top_scorers(999).size() != want_scorers.size():
		fail("top scorer cap above the count")
		League.delete("NLLEAD")
		return
	# play-off statistics live at +0x12 and never reach the regular leaders
	var k0 := l.key_of(0, 2)
	var at0 := l.key_i32(k0, 0x2c)
	var season: PackedByteArray = l.files["SEASON"]
	season.encode_u16(at0 + 0x12 + 2, 99)
	if _nl_leader_ids(l.custom_top_scorers()) != want_scorers:
		fail("play-off goals leaked into regular leaders")
		League.delete("NLLEAD")
		return
	season.encode_u16(at0 + 0x12 + 2, 0)
	# save/reopen keeps the accumulated statistics and their order
	var scorers_before := l.custom_top_scorers()
	var pens_before := l.custom_penalty_leaders()
	l.save()
	var back := League.open("NLLEAD")
	if back == null:
		fail("leaders league did not reopen")
		League.delete("NLLEAD")
		return
	if _nl_leader_ids(back.custom_top_scorers()) != _nl_leader_ids(scorers_before) \
			or _nl_leader_ids(back.custom_penalty_leaders()) != _nl_leader_ids(pens_before) \
			or int((back.custom_top_scorers()[0] as Dictionary)["g"]) != 5:
		fail("leaderboards changed on reopen")
		League.delete("NLLEAD")
		return
	# the AI path contributes too: simulate the three CPU fixtures, every team
	# ends at 3 games and the accumulated statistics grow
	var p_before := 0
	for e in back.custom_skater_stats():
		p_before += int((e as Dictionary)["p"])
	for i in [1, 3, 5]:
		back.sim_game(i, back.file("CAREER").duplicate())
	var p_after := 0
	for e in back.custom_skater_stats():
		p_after += int((e as Dictionary)["p"])
	if p_after < p_before or not back.custom_complete():
		fail("AI fixtures did not accumulate player points")
		League.delete("NLLEAD")
		return
	for t in 4:
		if _std_gp(back, t) != 3:
			fail("leaders league team %d gp %d" % [t, _std_gp(back, t)])
			League.delete("NLLEAD")
			return
	print("new league: player leaders accumulation + sorting ok")
	League.delete("NLLEAD")

## cumulative team and player summary pages: the persisted team block carries
## the record, goals for/against and the power play; the skater records add
## shots-for and PIM; the goalie records carry the goalie line; a fresh season
## starts at zero; the summary rows and the team player rows read it all back
## and the skaters sort like the leaderboards
func _nl_team_pages() -> void:
	var src := LeagueScreens.sources(false)
	var flags := (0x7bff & ~0xc00 & ~MatchSettings.PERIOD_EXT) | MatchSettings.period_flags(0) | 0x200
	League.delete("NLTEAM")
	var l := League.assemble_league("NLTEAM", src, [2], true, Session.save_block(),
		flags, false, MatchSettings.CAM_CLOSE, true, [0, 1, 2, 3], League.pinfo_create([2]),
		{"conf": 1, "div": 1, "cgames": 1, "dgames": 1})
	l.set_games_played(0)
	var zero := l.custom_team_stats(0)
	if int(zero["gp"]) != 0 or int(zero["gf"]) != 0 or int(zero["shots_for"]) != 0 \
			or int(zero["pp_chances"]) != 0 or int(zero["pim"]) != 0:
		fail("fresh team stats leaked %s" % str(zero))
		League.delete("NLTEAM")
		return
	if not l.custom_goalie_stats(0).is_empty():
		fail("fresh team already has goalies")
		League.delete("NLTEAM")
		return
	# a known team block for team 0 (4 GP, 3 W, 1 T, 0 L, 12 GF, 7 GA, PP 3/10,
	# 2 power-play goals against on 8 kills)
	var tbl: PackedByteArray = l.files["TEAMS"]
	var b := 0x28
	tbl[b] = 4
	tbl[b + 1] = 3
	tbl[b + 2] = 0
	tbl[b + 3] = 1
	tbl.encode_u16(b + 4, 12)
	tbl.encode_u16(b + 6, 7)
	tbl.encode_u16(b + 8, 3)
	tbl.encode_u16(b + 0xa, 10)
	tbl.encode_u16(b + 0xc, 2)
	tbl.encode_u16(b + 0xe, 8)
	l.files["TEAMS"] = tbl
	# skater records: team0 slot2 4+3 with 8 PIM and 12 SOG, slot8 1+2 with 2 PIM 5 SOG
	var season: PackedByteArray = l.files["SEASON"]
	for st in [[2, 4, 3, 8, 12], [8, 1, 2, 2, 5]]:
		var at := l.key_i32(l.key_of(0, st[0]), 0x2c)
		season.encode_u16(at, 4)
		season.encode_u16(at + 2, st[1])
		season.encode_u16(at + 4, st[2])
		season.encode_u16(at + 0xc, st[3])
		season.encode_u16(at + 0xe, st[4])
	# the goalie line for team0 slot25: 4 GP, 3 W, 1 L, 240 min, 7 GA, 100 SA
	var gat := l.key_i32(l.key_of(0, 25), 0x2c)
	season.encode_u16(gat, 4)
	season.encode_u16(gat + 2, 3)
	season.encode_u16(gat + 4, 1)
	season.encode_u16(gat + 6, 0)
	season.encode_u16(gat + 0xc, 240)
	season.encode_u16(gat + 0xe, 7)
	season.encode_u16(gat + 0x12, 100)
	l.files["SEASON"] = season
	var ts := l.custom_team_stats(0)
	if int(ts["gp"]) != 4 or int(ts["w"]) != 3 or int(ts["t"]) != 1 or int(ts["l"]) != 0 \
			or int(ts["p"]) != 7 or int(ts["gf"]) != 12 or int(ts["ga"]) != 7 \
			or int(ts["gd"]) != 5 or int(ts["shots_for"]) != 17 or int(ts["pim"]) != 10 \
			or int(ts["pp_goals"]) != 3 or int(ts["pp_chances"]) != 10 or int(ts["pp_pct"]) != 30:
		fail("team stats %s" % str(ts))
		League.delete("NLTEAM")
		return
	var gl := l.custom_goalie_stats(0)
	if gl.size() != 1 or int((gl[0] as Dictionary)["gp"]) != 4 \
			or int((gl[0] as Dictionary)["w"]) != 3 or int((gl[0] as Dictionary)["gaa"]) != 1 \
			or str((gl[0] as Dictionary)["pct"]) != "0.930":
		fail("goalie stats %s" % str(gl))
		League.delete("NLTEAM")
		return
	# the wide Standings row: the power play and penalty kill percentages in the
	# original per-mille form and the team PIM summed from its own skaters
	var st0: Dictionary = {}
	for e: Dictionary in l.custom_standings():
		if int(e["team"]) == 0:
			st0 = e
	if int(st0.get("adv", -1)) != 10 or int(st0.get("ppg", -1)) != 3 \
			or int(st0.get("pp_pct", -1)) != 300 or int(st0.get("tsh", -1)) != 8 \
			or int(st0.get("ppga", -1)) != 2 or int(st0.get("sh_pct", -1)) != 750 \
			or int(st0.get("pim", -1)) != 10:
		fail("standings widgets %s" % str(st0))
		League.delete("NLTEAM")
		return
	# a perfect 1/1 power play and 1/1 penalty kill are 100.0%, never divided by
	# zero and never a fabricated 0 (the display divides the per-mille rate)
	tbl.encode_u16(b + 8, 1)
	tbl.encode_u16(b + 0xa, 1)
	tbl.encode_u16(b + 0xc, 0)
	tbl.encode_u16(b + 0xe, 1)
	l.files["TEAMS"] = tbl
	var perfect := {}
	for e: Dictionary in l.custom_standings():
		if int(e["team"]) == 0:
			perfect = e
	perfect["team"] = 0
	var prow := LeagueHub.standings_row("BOS", perfect)
	if int(perfect.get("pp_pct", -1)) != 1000 or int(perfect.get("sh_pct", -1)) != 1000 \
			or prow.count("100.0") != 2:
		fail("perfect special teams %s / %s" % [str(perfect), prow])
		League.delete("NLTEAM")
		return
	tbl.encode_u16(b + 8, 3)
	tbl.encode_u16(b + 0xa, 10)
	tbl.encode_u16(b + 0xc, 2)
	tbl.encode_u16(b + 0xe, 8)
	l.files["TEAMS"] = tbl
	# the leaderboard minimum-games rule (decomp_020171.c:3145): plus/minus and
	# shooting % need 80% of the team's games. Slot 8 has only 1 of team0's 4
	# games, so it is not a leader there, while the full-season slot 2 is; both
	# stay eligible for goals/points (no games rule there)
	var s8 := l.key_i32(l.key_of(0, 8), 0x2c)
	season.encode_u16(s8, 1)
	l.files["SEASON"] = season
	var pm_ids := _nl_leader_ids(l.custom_skater_leaders("pm"))
	var pct_ids := _nl_leader_ids(l.custom_skater_leaders("pct"))
	if (0 * 25 + 8) in pm_ids or (0 * 25 + 8) in pct_ids:
		fail("min-games rule let a part-season leader through %s / %s" % [str(pm_ids), str(pct_ids)])
		League.delete("NLTEAM")
		return
	if not ((0 * 25 + 2) in pm_ids) or not ((0 * 25 + 2) in pct_ids):
		fail("min-games rule dropped a qualified leader %s / %s" % [str(pm_ids), str(pct_ids)])
		League.delete("NLTEAM")
		return
	if not (0 * 25 + 8) in _nl_leader_ids(l.custom_skater_leaders("g")):
		fail("min-games rule wrongly applied to the goals category")
		League.delete("NLTEAM")
		return
	season.encode_u16(s8, 4)
	l.files["SEASON"] = season
	# the cumulative totals fall back to the team block (no snapshots) and mark
	# the statistics the fast simulation does not model unavailable
	var tot := l.custom_team_totals(0)
	var tf: Dictionary = tot["for"]
	var ta: Dictionary = tot["against"]
	if int(tot["gp"]) != 4 or bool(tot["ext"]) \
			or int(tf["goals"]) != 12 or int(tf["shots"]) != 17 \
			or int(tf["pp_goals"]) != 3 or int(tf["power_plays"]) != 10 \
			or int(tf["penalty_minutes"]) != 10 or int(ta["goals"]) != 7:
		fail("cumulative totals %s" % str(tot))
		League.delete("NLTEAM")
		return
	# the in-game Game Statistics columns read them back; extended rows show "-"
	var feh := FrontEnd.new()
	var lsh := LeagueScreens.new(feh)
	var cols := lsh.hub._league_team_values(l, 0)
	feh.free()
	if str((cols[0] as Array)[0]) != "12" or str((cols[1] as Array)[0]) != "7" \
			or str((cols[0] as Array)[2]) != "-" or str((cols[1] as Array)[9]) != "-":
		fail("league team values %s" % str(cols))
		League.delete("NLTEAM")
		return
	# a stored fixture snapshot round-trips
	l.store_fixture_stats(0, {"goals": 5, "shots": 20, "one_timers": 2, "pp_goals": 1,
		"power_plays": 4, "pp_time": 120, "pp_shots": 6, "penalty_count": 3,
		"penalty_minutes": 6, "faceoffs_won": 9, "offensive_faceoffs": 4, "hits": 11,
		"zone_time": 200, "passes": 40, "passes_completed": 30, "ext": true},
		{"goals": 2, "shots": 14, "one_timers": 1, "pp_goals": 0, "power_plays": 3,
		"pp_time": 90, "pp_shots": 3, "penalty_count": 4, "penalty_minutes": 8,
		"faceoffs_won": 7, "offensive_faceoffs": 2, "hits": 9, "zone_time": 150,
		"passes": 33, "passes_completed": 21, "ext": true})
	var fs := l.custom_fixture_stats(0)
	if fs.is_empty() or int((fs["home"] as Dictionary)["hits"]) != 11 \
			or int((fs["away"] as Dictionary)["goals"]) != 2:
		fail("fixture stats %s" % str(fs))
		League.delete("NLTEAM")
		return
	# the synthetic roster carries the season records into the in-game Player
	# Stats screen (slot2 7 points before slot8 3, the goalie line 100 SA/7 GA)
	var roster := l.custom_team_roster(0)
	var points := {2: -1, 8: -1}
	for e: Dictionary in InGameStats.player_rows(roster, InGameStats.COL_POINTS):
		if int(e["roster"]) == 2 or int(e["roster"]) == 8:
			points[int(e["roster"])] = int(e["p"])
	if int(points[2]) != 7 or int(points[8]) != 3:
		fail("cumulative skater points %s" % str(points))
		League.delete("NLTEAM")
		return
	var g25: Dictionary = {}
	for e: Dictionary in InGameStats.goalie_rows(roster):
		if int(e["roster"]) == 25:
			g25 = e
	if int(g25.get("sa", -1)) != 100 or int(g25.get("ga", -1)) != 7 \
			or str(g25.get("pct", "")) != "0.930":
		fail("cumulative goalie rows %s" % str(InGameStats.goalie_rows(roster)))
		League.delete("NLTEAM")
		return
	# the standings rows carry the team id so C/Enter can open the summary
	var feh3 := FrontEnd.new()
	var lsh3 := LeagueScreens.new(feh3)
	var srows := lsh3.hub._standings_page_cells(l, 0, 0)
	feh3.free()
	var ids: Array = []
	for rr: Dictionary in srows:
		ids.append(int(rr["team"]))
	ids.sort()
	if ids != [0, 1, 2, 3]:
		fail("standings rows ids %s" % str(ids))
		League.delete("NLTEAM")
		return
	# a completed team's rows are stable: reading another team's roster never
	# changes them (the cumulative page rebuilt from the same committed state)
	var rows_a := InGameStats.player_rows(l.custom_team_roster(0), InGameStats.COL_SHOTS)
	var _other := l.custom_team_roster(1)
	var rows_b := InGameStats.player_rows(l.custom_team_roster(0), InGameStats.COL_SHOTS)
	if rows_a != rows_b:
		fail("team page changed after visiting another team")
		League.delete("NLTEAM")
		return
	print("new league: team + player summary pages ok")
	League.delete("NLTEAM")

## per-fixture game summaries: a human-played custom fixture keeps its genuine
## GSUMMARY.DB block in the league's SUMMARY sidecar (and only when it carries
## real events); a simulated fixture keeps none and nothing is invented; the
## played-games list reports the recorded score and the summary flag; the bytes
## survive save/reopen and League.delete clears the sidecar.
func _nl_game_summaries() -> void:
	var src := LeagueScreens.sources(false)
	var flags := (0x7bff & ~0xc00 & ~MatchSettings.PERIOD_EXT) | MatchSettings.period_flags(0) | 0x200
	League.delete("NLSUM")
	var l := League.assemble_league("NLSUM", src, [2], true, Session.save_block(),
		flags, false, MatchSettings.CAM_CLOSE, true, [0, 1, 2, 3], League.pinfo_create([2]),
		{"conf": 1, "div": 1, "cgames": 1, "dgames": 1})
	l.set_games_played(0)
	if l.custom_game_count() < 2 or not l.custom_game_summary(0).is_empty():
		fail("fresh league has a summary")
		League.delete("NLSUM")
		return
	var db := Database.open(l.file("TEAMS"), l.file("KEY"), l.file("ATT"))
	var s0 := _nl_finished_sim(l, db, 0)
	if s0 == null:
		fail("summary fixture did not finish")
		League.delete("NLSUM")
		return
	var want := s0.summary_bytes()
	if want.decode_u16(5) <= 1:
		fail("summary fixture produced no events")
		League.delete("NLSUM")
		return
	l.custom_game_played(0, s0)
	if l.custom_game_summary(0) != want:
		fail("human summary not stored")
		League.delete("NLSUM")
		return
	l.sim_game(1, l.file("CAREER").duplicate())
	var srec := l.game(1)
	# the fast simulation stores a genuine statistics snapshot (goals match the
	# recorded score; the extended statistics are marked unavailable, never 0)
	var ssnap := l.custom_fixture_stats(1)
	if ssnap.is_empty() or int((ssnap["home"] as Dictionary)["goals"]) != int(srec[4]) \
			or int((ssnap["away"] as Dictionary)["goals"]) != int(srec[5]) \
			or bool((ssnap["home"] as Dictionary)["ext"]):
		fail("simulated statistics snapshot %s vs %s" % [str(ssnap), str(srec)])
		League.delete("NLSUM")
		return
	# its event summary, when there is one, is genuine: the goals it carries
	# equal the recorded score (no invented goals)
	var ssum := l.custom_game_summary(1)
	if not ssum.is_empty():
		var sgoals := [0, 0]
		for rr: PackedByteArray in Sim.summary_records(ssum):
			if rr.size() >= 2 and rr[0] == 1:
				sgoals[int(rr[1])] += 1
			if (rr[0] == 1 or rr[0] == 2) and rr[8] != 0:
				# the derived clock is minute resolution (no fabricated seconds)
				fail("simulated summary timestamp has seconds: %d:%d" % [int(rr[7]), int(rr[8])])
				League.delete("NLSUM")
				return
		if sgoals[0] != int(srec[4]) or sgoals[1] != int(srec[5]):
			fail("simulated summary goals %s vs %s" % [str(sgoals), str(srec)])
			League.delete("NLSUM")
			return
	var played_games := l.custom_played_games()
	var rec0 := l.game(0)
	if played_games.size() != 2 or int(played_games[0]["home"]) != rec0[2] \
			or int(played_games[0]["away"]) != rec0[3] \
			or int(played_games[0]["home_goals"]) != rec0[4] \
			or int(played_games[0]["away_goals"]) != rec0[5] \
			or not bool(played_games[0]["summary"]):
		fail("played games %s" % str(played_games))
		League.delete("NLSUM")
		return
	# a simulated fixture's recorded scoring and shots remain in the cumulative
	# season player statistics (item 10)
	var tg := 0
	var tsog := 0
	for e: Dictionary in l.custom_skater_stats():
		tg += int(e["g"])
		tsog += int(e["sog"])
	if tg != int(rec0[4]) + int(rec0[5]) + int(srec[4]) + int(srec[5]) or tsog < tg:
		fail("cumulative season scoring %d/%d" % [tg, tsog])
		League.delete("NLSUM")
		return
	l.save()
	var back := League.open("NLSUM")
	if back == null or back.custom_game_summary(0) != want \
			or back.custom_fixture_stats(1).is_empty():
		fail("summary lost on reopen")
		League.delete("NLSUM")
		return
	# the schedule page marks the recorded fixture openable (game detail) and
	# the box score reads its period count back from the stored summary
	var feh := FrontEnd.new()
	var lsh := LeagueScreens.new(feh)
	var srows := lsh.hub._sched_page_rows(back, rec0[2], 1)
	feh.free()
	var found := false
	for rr: Dictionary in srows:
		if int(rr.get("index", -1)) == 0:
			found = true
			if not bool(rr["played"]) or not bool(rr["summary"]):
				fail("schedule detail flag missing %s" % str(rr))
				League.delete("NLSUM")
				return
	if not found or BoxScore.summary_periods(want) < 1:
		fail("schedule detail not openable")
		League.delete("NLSUM")
		return
	var sdir := l.summary_dir()
	League.delete("NLSUM")
	if DirAccess.open(sdir) != null:
		fail("delete left the summary directory")
		return
	print("new league: genuine game summaries persisted ok")

## extended team statistics aggregate across human and simulated fixtures: a
## row a human fixture recorded still shows through even when another fixture
## was simulated, and only a row no fixture ever recorded reads "-"
func _nl_extended_totals() -> void:
	var src := LeagueScreens.sources(false)
	var flags := (0x7bff & ~0xc00 & ~MatchSettings.PERIOD_EXT) | MatchSettings.period_flags(0) | 0x200
	League.delete("NLXT")
	var l := League.assemble_league("NLXT", src, [2], true, Session.save_block(),
		flags, false, MatchSettings.CAM_CLOSE, true, [0, 1, 2, 3], League.pinfo_create([2]),
		{"conf": 1, "div": 1, "cgames": 1, "dgames": 1})
	var fx := [[0, 1], [0, 2], [0, 3], [1, 3], [1, 2], [2, 3]]
	for i in fx.size():
		l.set_game(i, PackedByteArray([10, 1 + i, fx[i][0], fx[i][1], 0xff, 0xff]))
	l.set_games_played(0)
	# fixture 0: a human game of team0 with every row (hits 11, 12 faceoffs)
	l.store_fixture_stats(0, {"goals": 3, "shots": 20, "one_timers": 2, "pp_goals": 1,
		"power_plays": 4, "pp_time": 120, "pp_shots": 6, "penalty_count": 3,
		"penalty_minutes": 6, "faceoffs_won": 12, "offensive_faceoffs": 4, "hits": 11,
		"zone_time": 200, "passes": 40, "passes_completed": 30, "ext": true},
		{"goals": 1, "shots": 14, "one_timers": 1, "pp_goals": 0, "power_plays": 3,
		"pp_time": 90, "pp_shots": 3, "penalty_count": 4, "penalty_minutes": 8,
		"faceoffs_won": 7, "offensive_faceoffs": 2, "hits": 9, "zone_time": 150,
		"passes": 33, "passes_completed": 21, "ext": true})
	# fixture 1: a simulated game of team0 (goals/shots/power play/penalties only)
	l.store_fixture_stats(1, League._sim_snapshot(2, [1, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
		0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0], 3, 6, 0, 2),
		League._sim_snapshot(0, [0, 20, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
		0, 0, 0, 0, 0, 0, 0], 1, 2, 0, 1))
	var rec := l.game(0)
	rec[4] = 3
	rec[5] = 1
	l.set_game(0, rec)
	rec = l.game(1)
	rec[4] = 2
	rec[5] = 0
	l.set_game(1, rec)
	var tot := l.custom_team_totals(0)
	if int(tot["gp"]) != 2 \
			or int((tot["for"] as Dictionary)["goals"]) != 5 \
			or int((tot["for"] as Dictionary)["hits"]) != 11 \
			or int((tot["for"] as Dictionary)["faceoffs_won"]) != 12 \
			or int((tot["for"] as Dictionary)["pp_shots"]) != 6 \
			or not bool((tot["known_for"] as Dictionary)["hits"]) \
			or not bool((tot["known_for"] as Dictionary)["pp_shots"]) \
			or int((tot["against"] as Dictionary)["goals"]) != 1:
		fail("extended totals %s" % str(tot))
		League.delete("NLXT")
		return
	# team2 only ever played a simulated fixture: the rows it never modelled
	# stay unavailable, while the rows the simulation does record show — which
	# now includes the derived power-play minutes and shots (Task 1)
	var tot2 := l.custom_team_totals(2)
	if int(tot2["gp"]) != 1 or bool(tot2["ext"]) \
			or not bool((tot2["known_for"] as Dictionary)["pp_shots"]) \
			or not bool((tot2["known_for"] as Dictionary)["pp_time"]) \
			or not bool((tot2["known_for"] as Dictionary)["shots"]) \
			or int((tot2["for"] as Dictionary)["shots"]) != 20:
		fail("extended simulated-only totals %s" % str(tot2))
		League.delete("NLXT")
		return
	# every extended statistic the fast simulation does not model stays
	# unavailable for a simulated-only team (one timers, faceoffs won, offensive
	# faceoffs, body checks, attack-zone time and passing): deriving them would
	# require inventing events the statistical model never generates, so they are
	# never fabricated as zero
	for key in ["one_timers", "faceoffs_won", "offensive_faceoffs", "hits", "zone_time", "passes"]:
		if bool((tot2["known_for"] as Dictionary)[key]):
			fail("simulated-only team fabricated %s" % key)
			League.delete("NLXT")
			return
	var feh := FrontEnd.new()
	var lsh := LeagueScreens.new(feh)
	var cols := lsh.hub._league_team_values(l, 0)
	var cols2 := lsh.hub._league_team_values(l, 2)
	feh.free()
	if str((cols[0] as Array)[9]) != "11" or str((cols[0] as Array)[7]) != "12" \
			or str((cols[0] as Array)[5]) != "6" or str((cols[1] as Array)[9]) != "9" \
			or str((cols2[0] as Array)[5]) != "0" or str((cols2[0] as Array)[1]) != "20":
		fail("extended values %s / %s" % [str(cols), str(cols2)])
		League.delete("NLXT")
		return
	print("new league: extended team statistics aggregate ok")
	League.delete("NLXT")

## the Standings and League Leaders tables reuse the in-game Player Stats table
## layout: the full-width standings column set, the full team names in the
## standings rows, the League Leaders view order (the goalie table leftmost, then
## the seven skater categories), the goalie sort directions and the goalie
## leaderboard model
func _nl_league_leaders_table() -> void:
	# the full-width standings table: the retained standings columns plus the
	# special-teams columns, right-aligned to the far edge
	var heads := LeagueHub.standings_table_headers()
	if heads.size() != 16 or heads[0] != "Team" or heads[8] != "PTS" \
			or heads[9] != "ADV" or heads[15] != "PIM":
		fail("standings table headers %s" % str(heads))
		return
	# the League Leaders view order: the goalie table is the leftmost view (like
	# the in-game goalie view), the nine skater categories follow, both wrap
	if not LeagueHub.leader_is_goalie(0) \
			or LeagueHub.leader_default_view() != 12 \
			or LeagueHub.leader_step_view(0, -1) != 18 \
			or LeagueHub.leader_step_view(18, 1) != 0 \
			or LeagueHub.leader_step_view(9, -1) != 8:
		fail("leader view stepping")
		return
	var gheads := LeagueHub.leader_headers(0)
	if gheads.size() != 11 or gheads[0] != "Goalie" or gheads[1] != "Team" \
			or gheads[2] != "GP" or gheads[10] != "PCT" \
			or LeagueHub.leader_active(2) != 4:
		fail("goalie table headers %s" % str(gheads))
		return
	var sheads := LeagueHub.leader_headers(LeagueHub.leader_default_view())
	if sheads.size() != 11 or sheads[0] != "Player" or sheads[1] != "Team" or sheads[2] != "GP" \
			or sheads[10] != "PS" \
			or LeagueHub.leader_active(LeagueHub.leader_default_view()) != 5:
		fail("skater table headers %s" % str(sheads))
		return
	# a click on a header takes the view of that column, on the lit plus/minus the other way round
	var gview := LeagueHub.leader_view_at(LeagueHub.leader_default_view(), 3)
	var plus := LeagueHub.leader_view_at(gview, 8)
	var minus := LeagueHub.leader_view_at(plus, 8)
	if LeagueHub.leader_view_label(gview) != "Goals" or LeagueHub.leader_view_label(plus) != "+/- (+)" \
			or LeagueHub.leader_view_label(minus) != "+/- (-)" or LeagueHub.leader_view_at(minus, 8) != plus \
			or LeagueHub.leader_view_at(gview, 3) != gview or LeagueHub.leader_active(LeagueHub.leader_view_at(0, 5)) != 5:
		fail("leader header clicks %d %d %d" % [gview, plus, minus])
		return
	# the goalie leaderboard: wins descending, goals against average ascending,
	# the save percentage descending, all deterministic
	var src := LeagueScreens.sources(false)
	var flags := (0x7bff & ~0xc00 & ~MatchSettings.PERIOD_EXT) | MatchSettings.period_flags(0) | 0x200
	League.delete("NLLDRT")
	var l := League.assemble_league("NLLDRT", src, [2], true, Session.save_block(),
		flags, false, MatchSettings.CAM_CLOSE, true, [0, 1, 2, 3], League.pinfo_create([2]),
		{"conf": 1, "div": 1, "cgames": 1, "dgames": 1})
	var season: PackedByteArray = l.files["SEASON"]
	for line in [[25, 3, 3, 0, 0, 180, 6, 90], [26, 3, 1, 2, 0, 180, 12, 90]]:
		var at := l.key_i32(l.key_of(0, int(line[0])), 0x2c)
		season.encode_u16(at, int(line[1]))
		season.encode_u16(at + 2, int(line[2]))
		season.encode_u16(at + 4, int(line[3]))
		season.encode_u16(at + 6, int(line[4]))
		season.encode_u16(at + 0xc, int(line[5]))
		season.encode_u16(at + 0xe, int(line[6]))
		season.encode_u16(at + 0x12, int(line[7]))
	l.files["SEASON"] = season
	var gw := l.custom_goalie_leaders("w")
	var gaa := l.custom_goalie_leaders("gaa")
	var pct := l.custom_goalie_leaders("pct")
	if gw.size() != 2 or int(gw[0]["slot"]) != 25 or int(gw[1]["slot"]) != 26 \
			or gaa.size() != 2 or int(gaa[0]["slot"]) != 25 or int(gaa[1]["slot"]) != 26 \
			or pct.size() != 2 or int(pct[0]["slot"]) != 25 or int(pct[1]["slot"]) != 26:
		fail("goalie leader order w %s gaa %s pct %s" % [str(gw), str(gaa), str(pct)])
		League.delete("NLLDRT")
		return
	var feh := FrontEnd.new()
	var lsh := LeagueScreens.new(feh)
	var gcells := lsh.hub._league_leader_cells(l, 2)
	var scells := lsh.hub._league_leader_cells(l, LeagueHub.leader_default_view())
	var stand := lsh.hub._standings_page_cells(l, 0, 0)
	var full0 := lsh.hub._lg_team_full_name(l, 0)
	feh.free()
	var g0: Array = (gcells[0] as Dictionary)["cells"]
	if g0.size() != 11 or g0[2] != "3" or str(g0[4]) != "2.00" or str(g0[10]) != "0.933":
		fail("goalie leader row %s" % str(g0))
		League.delete("NLLDRT")
		return
	# no skater has a point (a fresh league), so the skater leaderboard is the
	# explicit unavailable message rather than a fabricated row
	if scells.size() != 1 or str((scells[0] as Dictionary)["cells"][0]).find("No players") < 0:
		fail("empty skater leaderboard %s" % str(scells))
		League.delete("NLLDRT")
		return
	# the GP and PS columns: always present in the skater table, and GP is a
	# normal sort category over the corrected cumulative appearance count
	var sk_at := l.key_i32(l.key_of(0, 2), 0x2c)
	season.encode_u16(sk_at, 3)          # GP
	season.encode_u16(sk_at + 2, 2)      # G
	season.encode_u16(sk_at + 4, 1)      # A
	season.encode_u16(sk_at + 6, 3)      # P
	season.encode_u16(sk_at + 0xc, 4)    # PIM
	season.encode_u16(sk_at + 0xe, 10)   # SOG
	season.encode_u16(sk_at + 0x10, 2)   # +/-
	l.files["SEASON"] = season
	var gpl := l.custom_skater_leaders("gp", 50)
	if gpl.is_empty() or int(gpl[0]["value"]) != 3 or int(gpl[0]["slot"]) != 2:
		fail("gp leaderboard %s" % str(gpl.slice(0, 1)))
		League.delete("NLLDRT")
		return
	var feh2 := FrontEnd.new()
	var lsh2 := LeagueScreens.new(feh2)
	var scells2 := lsh2.hub._league_leader_cells(l, 12)
	feh2.free()
	var s0: Array = (scells2[0] as Dictionary)["cells"]
	if s0.size() != 11 or str(s0[2]) != "3" or str(s0[3]) != "2" or str(s0[4]) != "1" \
			or str(s0[5]) != "3" or str(s0[6]) != "10" or str(s0[7]) != "4" \
			or str(s0[8]) != "+2" or str(s0[9]) != "20.0" or str(s0[10]) != "0":
		fail("gp/ps leader cells %s" % str(s0))
		League.delete("NLLDRT")
		return
	var full5 := Database.cstring(l.file("TEAMS"), 5, 21).strip_edges()
	var sname := ""
	for r: Dictionary in stand:
		if int(r["team"]) == 0:
			sname = str((r["cells"] as Array)[0])
	if stand.size() != 4 or sname != full0 or sname != full5:
		fail("standings full team names %s / %s / %s" % [str(stand), full0, full5])
		League.delete("NLLDRT")
		return
	print("new league: standings + league leaders tables ok")
	League.delete("NLLDRT")

## the standings page's LEFT/RIGHT column navigation: the active column follows
## the table's visual order (standings_columns, team excluded) independently of
## the sort priority, starting on points
func _nl_standings_sort_nav() -> void:
	var cols := LeagueHub.standings_columns()
	var visual: Array = []
	for i in range(1, cols.size()):
		visual.append(str((cols[i] as Dictionary)["key"]))
	if LeagueHub.standings_default_sort_col() != visual.find("p"):
		fail("standings default sort col %d" % LeagueHub.standings_default_sort_col())
		return
	if LeagueHub.standings_sort_key(LeagueHub.standings_default_sort_col()) != "p":
		fail("standings default sort key %s" % LeagueHub.standings_sort_key(LeagueHub.standings_default_sort_col()))
		return
	var pts := visual.find("p")
	if LeagueHub.standings_step_sort_col(pts, 1) != visual.find("adv") \
			or LeagueHub.standings_step_sort_col(pts, -1) != visual.find("ga"):
		fail("standings step from points")
		return
	var pim := visual.find("pim")
	var gp := visual.find("gp")
	if LeagueHub.standings_step_sort_col(pim, 1) != gp \
			or LeagueHub.standings_step_sort_col(gp, -1) != pim:
		fail("standings step wrap")
		return
	var at := pts
	for i in visual.size():
		if LeagueHub.standings_sort_key(at) != visual[(pts + i) % visual.size()]:
			fail("standings nav cycle at %d: %s != %s" % [i, LeagueHub.standings_sort_key(at),
				str(visual[(pts + i) % visual.size()])])
			return
		at = LeagueHub.standings_step_sort_col(at, 1)
	if at != pts:
		fail("standings nav cycle did not wrap")
		return
	for i in visual.size():
		var key: String = visual[i]
		var a := {"team": 0, "p": 4, "pp_pct": 300}
		var b := {"team": 1, "p": 6, "pp_pct": 100}
		if key == "p":
			if not LeagueHub._standings_before(b, a, key, true) \
					or LeagueHub._standings_before(a, b, key, true):
				fail("standings sort %s" % key)
				return
		if key == "pp_pct":
			if not LeagueHub._standings_before(a, b, key, true):
				fail("standings sort %s" % key)
				return
	print("new league: standings sort navigation ok")

## the League Leaders plus/minus categories: "+/- (+)" ranks the best totals
## first and "+/- (-)" the worst first, each with its own independent top 50 over
## the shared in-game Player Stats table (with the player and team columns). Also
## the standings team name: the record's +5 field is the whole "City Nickname", so
## it is shown as-is, never with the +0x1a location appended a second time.
func _nl_leader_plusminus_views() -> void:
	var src := LeagueScreens.sources(false)
	var flags := (0x7bff & ~0xc00 & ~MatchSettings.PERIOD_EXT) | MatchSettings.period_flags(0) | 0x200
	League.delete("NLPMPV")
	var l := League.assemble_league("NLPMPV", src, [2], true, Session.save_block(),
		flags, false, MatchSettings.CAM_CLOSE, true, [0, 1, 2, 3], League.pinfo_create([2]),
		{"conf": 1, "div": 1, "cgames": 1, "dgames": 1})
	# team 0 has played four games (so the minimum-games rule qualifies its
	# skaters) and its players span positive and negative plus/minus
	var teams: PackedByteArray = l.files["TEAMS"]
	teams[0 * League.TEAM + 0x28] = 4
	l.files["TEAMS"] = teams
	var season: PackedByteArray = l.files["SEASON"]
	# slot, gp, g, a, sog, pim, plus/minus
	for sl in [[2, 4, 3, 1, 10, 0, 5], [3, 4, 1, 2, 8, 0, -7], [4, 4, 0, 0, 6, 0, 1],
			[5, 4, 2, 2, 9, 0, -3]]:
		var at := l.key_i32(l.key_of(0, int(sl[0])), 0x2c)
		season.encode_u16(at, int(sl[1]))
		season.encode_u16(at + 2, int(sl[2]))
		season.encode_u16(at + 4, int(sl[3]))
		season.encode_u16(at + 0xe, int(sl[4]))
		season.encode_u16(at + 0xc, int(sl[5]))
		season.encode_s16(at + 0x10, int(sl[6]))
	l.files["SEASON"] = season
	var slots := func(a: Array) -> Array:
		var o: Array = []
		for e: Dictionary in a:
			o.append(int(e["slot"]))
		return o
	var best: Array = slots.call(l.custom_skater_leaders("pm", 50, false))
	var worst: Array = slots.call(l.custom_skater_leaders("pm", 50, true))
	if best != [2, 4, 5, 3]:
		fail("plus/minus (+) order %s" % str(best))
		League.delete("NLPMPV")
		return
	if worst != [3, 5, 4, 2]:
		fail("plus/minus (-) order %s" % str(worst))
		League.delete("NLPMPV")
		return
	if best == worst:
		fail("plus/minus categories are not independent")
		League.delete("NLPMPV")
		return
	# the category label, the pinned header and the highlighted column, both views
	var pv := 9 + 6   # the "+/- (+)" skater view
	var nv := 9 + 7   # the "+/- (-)" skater view
	if LeagueHub.leader_view_label(pv) != "+/- (+)" \
			or LeagueHub.leader_view_label(nv) != "+/- (-)" \
			or LeagueHub.leader_headers(pv)[8] != "+/- (+)" \
			or LeagueHub.leader_headers(nv)[8] != "+/- (-)" \
			or LeagueHub.leader_active(pv) != 8 or LeagueHub.leader_active(nv) != 8:
		fail("plus/minus category labels %s / %s" % [LeagueHub.leader_view_label(pv),
			LeagueHub.leader_view_label(nv)])
		League.delete("NLPMPV")
		return
	var feh := FrontEnd.new()
	var lsh := LeagueScreens.new(feh)
	var pcells := lsh.hub._league_leader_cells(l, pv)
	var ncells := lsh.hub._league_leader_cells(l, nv)
	var full0 := lsh.hub._lg_team_full_name(l, 0)
	feh.free()
	var p0: Array = (pcells[0] as Dictionary)["cells"]
	var n0: Array = (ncells[0] as Dictionary)["cells"]
	# the shared Player Stats columns plus the player and team columns
	if p0.size() != 11 or str(p0[0]).find(".") < 0 or str(p0[1]).is_empty() \
			or p0[8] != "+5" or n0[8] != "-7":
		fail("plus/minus category rows %s / %s" % [str(p0), str(n0)])
		League.delete("NLPMPV")
		return
	# the standings name is the record's +5 field exactly once
	var rec := l.file("TEAMS")
	var full5 := Database.cstring(rec, 5, 21).strip_edges()
	var loc := Database.cstring(rec, 0x1a, 13).strip_edges()
	if full0 != full5 or full0 == "%s %s" % [full5, loc]:
		fail("standings team name duplicates the location %s / %s" % [full0, full5])
		League.delete("NLPMPV")
		return
	print("new league: plus/minus leader categories ok")
	League.delete("NLPMPV")

## hub pages: tab conditions, exact schedule row wording, standings columns
func _nl_hub_pages() -> void:
	if LeagueHub.sched_tabs() != ["My games", "Every game"]:
		fail("schedule tabs")
		return
	if LeagueHub.standings_tabs(1, 1) != ["League"] \
			or LeagueHub.standings_tabs(1, 2) != ["League", "Division"] \
			or LeagueHub.standings_tabs(2, 1) != ["League", "Conference"] \
			or LeagueHub.standings_tabs(2, 3) != ["League", "Conference", "Division"]:
		fail("standings tabs")
		return
	if LeagueHub.fixture_row(1, "Boston Bruins", "Vancouver Canucks", true, 2, 5) != "1. Boston Bruins at Vancouver Canucks 2-5" \
			or LeagueHub.fixture_row(2, "Calgary Flames", "Boston Bruins", true, 1, 3) != "2. Calgary Flames at Boston Bruins 1-3" \
			or LeagueHub.fixture_row(3, "Boston Bruins", "Pittsburgh Penguins", false, 0, 0) != "3. Boston Bruins at Pittsburgh Penguins" \
			or LeagueHub.fixture_row(4, "Boston Bruins", "New York Rangers", false, 0, 0) != "4. Boston Bruins at New York Rangers":
		fail("schedule row wording")
		return
	var head := LeagueHub.standings_header()
	var cols := ["TEAM", "GP", "W", "T", "L", "OTL", "GF", "GA", "PTS", "ADV",
		"PPG", "PPPCT", "TSH", "PPGA", "SHPCT", "PIM"]
	var at := 0
	for c in cols:
		var i := head.find(c, at)
		if i < at:
			fail("standings columns %s" % head)
			return
		at = i + 1
	var st := {"gp": 3, "w": 2, "t": 0, "l": 1, "otl": 0, "gf": 10, "ga": 5, "p": 4,
		"adv": 10, "ppg": 3, "pp_pct": 300, "tsh": 8, "ppga": 2, "sh_pct": 750, "pim": 14}
	var row := LeagueHub.standings_row("BOS", st)
	if row.length() != head.length() or not row.begins_with("BOS") \
			or row.find("30.0") < 0 or row.find("75.0") < 0 or not row.ends_with("14"):
		fail("standings row %s" % row)
		return
	# the special-teams rates read "-" when the team had no chance (value -1)
	var norate := LeagueHub.standings_row("BOS", {"gp": 1, "pp_pct": -1, "sh_pct": -1})
	if norate.count("-") != 2:
		fail("standings no-chance row %s" % norate)
		return
	# the standings sort: points descending by default, special-teams columns too
	var a := {"team": 0, "p": 4, "pp_pct": 300}
	var b := {"team": 1, "p": 6, "pp_pct": 100}
	if not LeagueHub._standings_before(b, a, "p", true) \
			or LeagueHub._standings_before(a, b, "p", true) \
			or not LeagueHub._standings_before(a, b, "pp_pct", true):
		fail("standings sort")
		return
	# disabled hub entries are skipped: the bar starts on and steps over only
	# the selectable rows (the gate action leaves row 0 dimmed)
	var en := LeagueHub.hub_row_enabled("simulate_until")
	if LeagueHub.hub_first_enabled(en) != 1:
		fail("hub first enabled %d" % LeagueHub.hub_first_enabled(en))
		return
	if LeagueHub.hub_next_sel(en, 1, 1) != 2 or LeagueHub.hub_next_sel(en, 2, -1) != 1 \
			or LeagueHub.hub_next_sel(en, 9, 1) != 10 or LeagueHub.hub_next_sel(en, 10, 1) != 11 \
			or LeagueHub.hub_next_sel(en, 11, 1) != 1:
		fail("hub skip disabled rows")
		return
	if LeagueHub.hub_next_sel([false, false], 0, 1) != 0:
		fail("hub all-disabled selection moved")
		return
	print("new league: hub pages tabs/rows ok")

## every page of the hub stands on the hub's picture with a title and the key that leads back, the tables
## show the column they are sorted by, and what cannot be chosen now is dim
func _nl_hub_canvas() -> void:
	League.delete("NLHUBPG")
	var l := League.assemble_league("NLHUBPG", LeagueScreens.sources(false), [2], true, Session.save_block(),
		0x7bff, false, MatchSettings.CAM_CLOSE, true, [0, 1, 2, 3], League.pinfo_create([2]),
		{"conf": 2, "div": 2, "cgames": 1, "dgames": 1})
	var feh := FrontEnd.new()
	var hub: LeagueHub = LeagueScreens.new(feh).hub
	var action := l.hub_action(2)
	var st := LeagueSetup.default_state(l.option_flags, false, 0, 0, 0, 0, 0, 4)
	var mine := hub._sched_page_rows(l, 2, 0)
	var tabs := LeagueHub.standings_tabs(2, 2)
	var pts := LeagueHub.standings_default_sort_col()
	var stand := hub.standings_page(tabs, 1, 1, pts, hub._standings_page_cells(l, 1, 1), 0)
	var view := LeagueHub.leader_default_view()
	var data := {"name": "Team", "roster": l.custom_team_roster(2), "ps": {}, "gp": {}, "team": {"headers": [], "cells": []}}
	var menu := hub.hub_page(l, 2, action, 1)
	var locked := hub.team_settings_page(l, 2, League.team_setting(l, 2), ["Pad"], [], 0)
	var pages := {"hub": menu, "preview": hub.preview_page(l, 2), "settings": hub.settings_page(l, st, 0), "team settings": locked,
		"schedule": hub.schedule_page(mine, 0, 0, false), "game": hub.game_page(l, 0, PackedByteArray()),
		"standings": stand, "leaders": hub.leaders_page(view, hub._league_leader_cells(l, view), 0),
		"players": hub.team_page(data, 1, InGameStats.COL_PS, 0), "goalies": hub.team_page(data, 2, 0, 0)}
	feh.free()
	League.delete("NLHUBPG")
	for n in pages:
		var p: Dictionary = pages[n]
		if p["photo"] != PhotoBg.GEM_HUB or p["title"] == "" or not p["hints"].any(func(h): return h[0] == "escape"):
			fail("hub page %s: %s" % [n, str(p).left(300)])
			return
	if menu["rows"].map(func(r): return r["enabled"]) != LeagueHub.hub_row_enabled(action):
		fail("hub rows dim %s" % str(menu["rows"]))
		return
	if locked["rows"].size() != League.team_setting_defs().size() or locked["rows"][3]["enabled"] or not locked["rows"][4]["enabled"]:
		fail("team settings locked player %s" % str(locked["rows"]))
		return
	if mine.size() != pages["schedule"]["rows"].size() or stand["title"] != "Standings: conference 2" or stand["tabs"] != tabs \
			or stand["table"]["headers"][stand["table"]["active"]] != "PTS" or not stand["hints"].any(func(h): return h[0] == "special"):
		fail("schedule / standings page %s" % str(stand).left(300))
		return
	var pt: Dictionary = pages["players"]["table"]
	if pt["headers"][pt["active"]] != "PS" or pt["headers"].back() != "PS" or pt["cells"].any(func(c): return c.size() != pt["headers"].size()):
		fail("team players page %s" % str(pt).left(300))
		return
	print("new league: hub pages of the sheet ok")

## the championship return shows the hub before the "season is complete" note: after the Stanley Cup
## final the finished match leaves a black screen (what the note says: _nl_playoffs)
func _nl_hub_season_note() -> void:
	var text := _league_screens_source().get_as_text()
	var p := text.find("\nfunc _season_over(")
	var pb := text.substr(p, text.find("\nfunc ", p + 1) - p)
	var ask := pb.find("season_over_lines(")
	if p < 0 or ask < 0 or pb.rfind("sheet.page(hub_page(", ask) < 0:
		fail("season-complete note is not over the hub")
		return
	print("new league: season note over the hub ok")

## the shared newer editor object both the in-game menu and the hub drive:
## team-titled, substitution mutates the working table, swaps stay in-group
func _nl_edit_ingame() -> void:
	var src := LeagueScreens.sources(false)
	var db := Database.open(src["TEAMS"], src["KEY"], src["ATT"])
	var info = db.load_team(1)
	if info == null:
		fail("edit info missing")
		return
	var ed := InGameEdit.new(0)
	ed.load_team(1, info, info.line_table, {}, PackedByteArray())
	if ed.team_id != 1 or ed.lt.size() != 0x30:
		fail("edit load %d/%d" % [ed.team_id, ed.lt.size()])
		return
	if ed.team_title() == "Team" or not ed.title_text().contains(" lines - "):
		fail("edit title %s" % ed.title_text())
		return
	if not ed.begin_sub() or ed.mode != "sub":
		fail("edit begin_sub refused")
		return
	var cands := ed.candidates(ed.sub_slot)
	if cands.is_empty():
		fail("edit has no candidates")
		return
	var grp: Array = ed.group_of(ed.sub_slot)
	var slot := ed.sub_slot
	var cur := int(ed.lt[slot])
	var cand := -1
	var other := -1
	for s in range(int(grp[0]), int(grp[0]) + int(grp[1])):
		if s != slot and cands.has(int(ed.lt[s])) and int(ed.lt[s]) != cur:
			cand = int(ed.lt[s])
			other = s
			break
	if cand < 0 or other < 0:
		fail("edit has no swappable skater")
		return
	if ed.confirm_sub(cand) < 0 or int(ed.lt[slot]) != cand \
			or int(ed.lt[other]) != cur or ed.mode != "normal":
		fail("edit swap did not apply")
		return
	print("new league: shared editor object ok")

## the hub Edit Lines action must drive the shared newer in-game loop, never
## the legacy systems editor (file-level tripwire; behavior is covered by
## the editor-object and persistence tests plus live verification)
func _nl_edit_routing() -> void:
	var f := _league_screens_source()
	if f == null:
		fail("routing source unreadable")
		return
	var text := f.get_as_text()
	var at := text.find("\nfunc custom_edit_lines(")
	if at < 0:
		fail("hub edit action missing")
		return
	var body := text.substr(at, text.find("\nfunc ", at + 1) - at)
	if not body.contains("_run_edit_lines") or body.contains("LineEditor.new"):
		fail("hub edit lines bypasses the in-game loop")
		return
	print("new league: hub edit routing ok")

## point streaks: increments, reset, idempotency, persistence and the PS leader
func _nl_point_streaks() -> void:
	var src := LeagueScreens.sources(false)
	var flags := (0x7bff & ~0xc00 & ~MatchSettings.PERIOD_EXT) | MatchSettings.period_flags(0) | 0x200
	League.delete("NLPSX")
	var l := League.assemble_league("NLPSX", src, [2], true, Session.save_block(),
		flags, false, MatchSettings.CAM_CLOSE, true, [0, 1, 2, 3], League.pinfo_create([2]),
		{"conf": 1, "div": 1, "cgames": 3, "dgames": 3})
	l.save()
	var team := int(l.game(0)[2])
	var key := l.key_of(team, 2)
	if key < 0:
		fail("streak fixture roster missing")
		League.delete("NLPSX")
		return
	l._finalize_fixture(0, [], {key: true})
	if l.player_streak(key) != 1:
		fail("streak first game %d" % l.player_streak(key))
		League.delete("NLPSX")
		return
	l._finalize_fixture(1, [], {key: true})
	if l.player_streak(key) != 2:
		fail("streak second game %d" % l.player_streak(key))
		League.delete("NLPSX")
		return
	# the same fixture never counts twice
	l._finalize_fixture(1, [], {key: true})
	if l.player_streak(key) != 2:
		fail("streak not idempotent %d" % l.player_streak(key))
		League.delete("NLPSX")
		return
	l._finalize_fixture(2, [], {key: false})
	if l.player_streak(key) != 0:
		fail("streak not reset %d" % l.player_streak(key))
		League.delete("NLPSX")
		return
	# a non-participant is not in the update map and is untouched; a fresh streak starts at 1
	l._finalize_fixture(3, [], {key: true})
	if l.player_streak(key) != 1:
		fail("streak restart %d" % l.player_streak(key))
		League.delete("NLPSX")
		return
	l.save_league_state()
	var l2 := League.open("NLPSX")
	if l2 == null or l2.player_streak(l2.key_of(team, 2)) != 1:
		fail("streak not persisted")
		League.delete("NLPSX")
		return
	# the PS leader sorts the active streak first and never shows a zero streak
	var keyB := l2.key_of(team, 4)
	l2.league_state()["streaks"][keyB] = 9
	var leaders := l2.custom_skater_leaders("ps", 50)
	if leaders.is_empty() or int(leaders[0]["key"]) != keyB or int(leaders[0]["value"]) != 9:
		fail("ps leader wrong %s" % str(leaders.slice(0, 1)))
		League.delete("NLPSX")
		return
	for e: Dictionary in leaders:
		if int(e["value"]) <= 0:
			fail("zero streak shown as a leader")
			League.delete("NLPSX")
			return
	# the PS League Leaders view: a dedicated label and an extra PS column
	var psv := 9 + 9
	var heads := LeagueHub.leader_headers(psv)
	if LeagueHub.leader_view_label(psv) != "PS" \
			or heads.size() != 11 \
			or str(heads[10]) != "PS" \
			or LeagueHub.leader_active(psv) != 10:
		fail("ps view table %s" % str(heads))
		League.delete("NLPSX")
		return
	League.delete("NLPSX")
	print("new league: point streaks + ps leader ok")

## the Next Match Preview builders: recent form wording, tied leaders, the
## streaks and injuries sections and the empty cases
func _nl_preview_rows() -> void:
	var feh := FrontEnd.new()
	var lsh := LeagueScreens.new(feh)
	# the tied-leader helpers with the positive/negative filter (a board of
	# zeroes must never produce a leader)
	var agg := {
		0: {"g": 3, "a": 1, "pm": 4, "key": 0, "slot": 0},
		1: {"g": 3, "a": 0, "pm": 4, "key": 1, "slot": 1},
		2: {"g": 2, "a": 5, "pm": 2, "key": 2, "slot": 2},
		3: {"g": 1, "a": 0, "pm": -2, "key": 3, "slot": 3},
		4: {"g": 0, "a": 0, "pm": 0, "key": 4, "slot": 4},
	}
	var pts := []
	for id in agg:
		pts.append({"id": id, "value": int(agg[id]["g"]) + int(agg[id]["a"])})
	var top := lsh.hub.tied_leaders_from(pts, 3, false, "positive")
	if top.size() != 3 or int(top[0]["id"]) != 2:
		fail("tied point leaders %s" % str(top))
		feh.free()
		return
	var best := lsh.hub.tied_leaders(agg, "pm", 3, false, "positive")
	if best.size() != 3 or int(best[0]["value"]) != 4:
		fail("plus/minus positive %s" % str(best))
		feh.free()
		return
	var worst := lsh.hub.tied_leaders(agg, "pm", 3, true, "negative")
	if worst.size() != 1 or int(worst[0]["value"]) != -2:
		fail("plus/minus negative %s" % str(worst))
		feh.free()
		return
	var allz := {0: {"pm": 0, "key": 0, "slot": 0}}
	if not lsh.hub.tied_leaders(allz, "pm", 3, false, "positive").is_empty() \
			or not lsh.hub.tied_leaders(allz, "pm", 3, true, "negative").is_empty():
		fail("an all-zero plus/minus board must have no leaders")
		feh.free()
		return

	# a disposable league with fabricated results/stats for the wording checks
	var src := LeagueScreens.sources(false)
	var flags := (0x7bff & ~0xc00 & ~MatchSettings.PERIOD_EXT) | MatchSettings.period_flags(0) | 0x200
	League.delete("NLPVWX")
	var l := League.assemble_league("NLPVWX", src, [2], true, Session.save_block(),
		flags, false, MatchSettings.CAM_CLOSE, true, [0, 1, 2, 3], League.pinfo_create([2]),
		{"conf": 1, "div": 1, "cgames": 4, "dgames": 3})
	l.save()
	var team := int(l.game(0)[2])
	var other := int(l.game(0)[3])
	var idxs: Array = []
	for i in l.custom_game_count():
		var r := l.game(i)
		if r[2] == team or r[3] == team:
			idxs.append(i)
	if idxs.size() < 3:
		fail("preview fixture setup %d" % idxs.size())
		League.delete("NLPVWX")
		feh.free()
		return
	var k2 := l.key_of(team, 2)
	var k4 := l.key_of(team, 4)
	var k5 := l.key_of(team, 5)
	var n2 := l.player_display_name(k2)
	var n4 := l.player_display_name(k4)
	var n5 := l.player_display_name(k5)
	if k2 < 0 or k4 < 0 or k5 < 0 or n2 == "" or n4 == "" or n5 == "" \
			or n2 == n5 or n2 == n4 or n4 == n5:
		fail("preview identity setup %d/%d/%d %s/%s/%s" % [k2, k4, k5, n2, n4, n5])
		League.delete("NLPVWX")
		feh.free()
		return
	# three finished games: a win, a loss and a tie (relative to `team`). The
	# last one tags roster slot 2 with a DIFFERENT stable key (a trade / new
	# occupant), so a stats aggregate keyed by slot would wrongly merge them.
	var scores := [[3, 2], [1, 4], [2, 2]]
	var empty := func() -> Array:
		var sk: Array = []
		for s in 25:
			sk.append({"slot": s, "g": 0, "a": 0, "pm": 0, "pim": 0, "ppg": 0, "shg": 0, "sog": 0, "key": -1})
		return sk
	for k in 3:
		var i: int = idxs[idxs.size() - 3 + k]
		var r := l.game(i)
		var home_is_team := int(r[2]) == team
		var tg: int = scores[k][0]
		var og: int = scores[k][1]
		var hg := tg if home_is_team else og
		var ag := og if home_is_team else tg
		l.custom_record_score(i, hg, ag)
		var mine: Array = empty.call()
		for s in 25:
			mine[s]["key"] = l.key_of(team, s)
		if k < 2:
			mine[2]["g"] = 1
			mine[2]["a"] = 1
		else:
			mine[2]["key"] = k5
			mine[2]["g"] = 1
		mine[2]["pm"] = 1
		mine[4]["pm"] = -2
		var opp_sk: Array = empty.call()
		var snap := {"goals": hg, "ext": true, "known": League.FSTAT_KEYS, "skaters": mine}
		var snap2 := {"goals": ag, "ext": true, "known": League.FSTAT_KEYS, "skaters": opp_sk}
		if home_is_team:
			l.store_fixture_stats(i, snap, snap2)
		else:
			l.store_fixture_stats(i, snap2, snap)
	# the recent-results wording is relative to the summarized team, with the
	# away game naming the opponent city and the home game the visitor nickname
	var form := lsh.hub._recent_results_sentence(l, team, 3)
	if form.find("last three games") < 0 or form.find(" win ") < 0 \
			or form.find(" loss ") < 0 or form.find(" tie ") < 0:
		fail("recent form wording %s" % form)
		League.delete("NLPVWX")
		feh.free()
		return
	var away_phrase := lsh.hub._result_phrase(l, team, {"home": false, "opp": other, "gf": 3, "ga": 2, "verdict": "win"})
	var home_phrase := lsh.hub._result_phrase(l, team, {"home": true, "opp": other, "gf": 1, "ga": 4, "verdict": "loss"})
	var tie_phrase := lsh.hub._result_phrase(l, team, {"home": false, "opp": other, "gf": 2, "ga": 2, "verdict": "tie"})
	if away_phrase.find("win at ") < 0 or home_phrase.find("loss at home against") < 0 \
			or tie_phrase.find("tie at ") < 0 or tie_phrase.find("loss") >= 0:
		fail("result phrases %s / %s / %s" % [away_phrase, home_phrase, tie_phrase])
		League.delete("NLPVWX")
		feh.free()
		return
	# top scorers: goals and assists apart, both stable identities listed with
	# their own totals (a slot-keyed aggregate would have merged them)
	var top_s := lsh.hub._top_scorers_sentence(l, team, 3)
	if top_s.find("top scorers") < 0 or top_s.find(n2) < 0 or top_s.find(n5) < 0 \
			or top_s.find("%s (2 goals, 2 assists)" % n2) < 0 \
			or top_s.find("%s (1 goal, 0 assists)" % n5) < 0:
		fail("top scorers prose %s" % top_s)
		League.delete("NLPVWX")
		feh.free()
		return
	# plus/minus: the positive and the negative performer, never the zeroes
	var pm := lsh.hub._plus_minus_paragraph(l, team, 3)
	if pm.find(n2) < 0 or pm.find(n4) < 0 or pm.find("plus/minus") < 0 \
			or pm.find("cold streak") < 0 or pm.find("+2") < 0 or pm.find("-6") < 0:
		fail("plus/minus prose %s" % pm)
		League.delete("NLPVWX")
		feh.free()
		return
	# point streaks grouped by length, longest first
	l.league_state()["streaks"][k2] = 4
	l.league_state()["streaks"][k4] = 2
	var st := lsh.hub._streak_sentence(l, team)
	if st.find("For the ") < 0 or st.find(n2) < 0 or st.find(n4) < 0 \
			or st.find("four-game point streak") < 0 or st.find("two-game point streak") < 0:
		fail("streak prose %s" % st)
		League.delete("NLPVWX")
		feh.free()
		return
	# the injury report names the reason, the originating fixture and the range
	l.league_state()["injuries"].append({"id": 1, "player": k2, "team": team, "slot": 2,
		"name": n2, "reason": "right knee sprain", "fixture": 0, "game_no": 5,
		"opponent": other, "period": 2, "initial": 7, "remaining": 7, "active": true})
	var inj := lsh.hub._injury_sentences(l, team)
	if inj.find("will be without %s" % n2) < 0 or inj.find("right knee sprain") < 0 \
			or inj.find("game 5 against") < 0 or inj.find("2nd period") < 0 \
			or inj.find("expected to be out for another 5-9 days") < 0 \
			or inj.find("remaining") >= 0 or inj.find("(7)") >= 0:
		fail("injury prose %s" % inj)
		League.delete("NLPVWX")
		feh.free()
		return
	# the preview follows the live counter (the displayed +/-2 recovery range)
	# without exposing an exact countdown; the Game Log keeps the original
	# post-game assessment
	l.league_state()["injuries"][0]["remaining"] = 1
	var inj2 := lsh.hub._injury_sentences(l, team)
	if inj2.find("expected to be out for another 1-3 days") < 0 \
			or inj2.find("expected to be out for 4-8") >= 0:
		fail("injury wording did not follow the counter: %s" % inj2)
		League.delete("NLPVWX")
		feh.free()
		return
	l.league_state()["injuries"][0]["remaining"] = 7
	# a team with no injury/streak sections omits them entirely
	if lsh.hub._injury_sentences(l, other) != "":
		fail("healthy team still reported an injury")
		League.delete("NLPVWX")
		feh.free()
		return
	# the opening line is deterministic per fixture and keeps the home/away roles
	var op_h := int(l.game(idxs[0])[2])
	var op_a := int(l.game(idxs[0])[3])
	var op1 := lsh.hub._opening_line(l, op_h, op_a, idxs[0])
	var op1b := lsh.hub._opening_line(l, op_h, op_a, idxs[0])
	var op2 := lsh.hub._opening_line(l, op_h, op_a, idxs[0] + 1)
	if op1 != op1b or op1 == op2 \
			or op1.find(lsh.hub._lg_team_name(l, op_a)) < 0 or op1.find(lsh.hub._lg_team_name(l, op_h)) < 0:
		fail("opening line %s / %s / %s" % [op1, op1b, op2])
		League.delete("NLPVWX")
		feh.free()
		return
	# the full page is prose (no raw list markers) and carries both team reports
	var rows := lsh.hub.next_match_preview_rows(l, team)
	var joined := "|".join(rows)
	for want in ["Visiting team", "Home team", "will be without", "point streak", "top scorers"]:
		if joined.find(want) < 0:
			fail("preview section missing %s in %s" % [want, joined])
			League.delete("NLPVWX")
			feh.free()
			return
	for raw in ["Top scorers:", "Best +/-:", "Worst +/-:"]:
		if joined.find(raw) >= 0:
			fail("raw list marker survived %s" % raw)
			League.delete("NLPVWX")
			feh.free()
			return
	# wrapping never overflows the width and keeps every word
	var para := "The Calgary Flames' last three games were a 3-2 win at Vancouver, a 1-4 loss at home against the Sabres, and a 4-4 tie at home against the Penguins."
	var lines: Array = feh.sheet.lines_of([para], 400)
	if lines.size() < 2 or lines.any(func(s): return feh.sheet.v.tw(s, MenuSheet.BODY) > 400) or " ".join(lines) != para:
		fail("preview wrapping %s" % str(lines))
		League.delete("NLPVWX")
		feh.free()
		return
	League.delete("NLPVWX")
	feh.free()
	print("new league: next match preview rows ok")

## the PS column in the league player-statistics tables: the shared headers gain
## it only in the league context, the streak map is the same persistent counter
## as the leaders and the preview, and both entry paths pass their own sides.
func _nl_ps_stat_column() -> void:
	# the in-game/exhibition table is unchanged (name + seven columns); the
	# league table adds GP on the left and PS on the right
	if InGameStats.player_stat_headers(false, false).size() != 8 \
			or InGameStats.player_stat_headers(false, false).has("PS") \
			or InGameStats.player_stat_headers(false, false).has("GP"):
		fail("in-game player stat headers %s" % str(InGameStats.player_stat_headers(false, false)))
		return
	var lheads := InGameStats.player_stat_headers(true, true)
	if lheads.size() != 10 or str(lheads[1]) != "GP" or str(lheads[9]) != "PS":
		fail("league player stat headers %s" % str(lheads))
		return
	# every column can be clicked, and is lit when it is the one sorted by
	for c in range(1, lheads.size()):
		if InGameScreens._sort_header(InGameScreens._sort_column(c, true), true) != c:
			fail("league column %s sorts by another" % lheads[c])
			return
	# PS is a normal sortable neighbour: ... Pct -> PS -> goalie -> GP -> G ...
	var seq := [[InGameStats.COL_PCT, 1, InGameStats.COL_PS],
		[InGameStats.COL_PS, -1, InGameStats.COL_PCT],
		[InGameStats.COL_GOALS, 1, InGameStats.COL_ASSISTS],
		[InGameStats.COL_ASSISTS, -1, InGameStats.COL_GOALS]]
	for c in seq:
		var vr := InGameStats.league_step_view(false, int(c[0]), int(c[1]))
		if int(vr["col"]) != int(c[2]) or bool(vr["goalie"]):
			fail("league step %s" % str(c))
			return
	var from_ps := InGameStats.league_step_view(false, InGameStats.COL_PS, 1)
	var back := InGameStats.league_step_view(true, InGameStats.COL_GOALS, -1)
	var from_goalie := InGameStats.league_step_view(true, InGameStats.COL_GOALS, 1)
	if not bool(from_ps["goalie"]) or int(back["col"]) != InGameStats.COL_PS \
			or int(from_goalie["col"]) != InGameStats.COL_GP:
		fail("league step around the goalie view %s/%s/%s" % [str(from_ps), str(back), str(from_goalie)])
		return
	var src := LeagueScreens.sources(false)
	var flags := (0x7bff & ~0xc00 & ~MatchSettings.PERIOD_EXT) | MatchSettings.period_flags(0) | 0x200
	League.delete("NLPSCOL")
	var l := League.assemble_league("NLPSCOL", src, [2], true, Session.save_block(),
		flags, false, MatchSettings.CAM_CLOSE, true, [0, 1, 2, 3], League.pinfo_create([2]),
		{"conf": 1, "div": 1, "cgames": 2, "dgames": 1})
	l.save()
	var feh := FrontEnd.new()
	var lsh := LeagueScreens.new(feh)
	var home := int(l.game(0)[2])
	var away := int(l.game(0)[3])
	var kh := l.key_of(home, 2)
	l.league_state()["streaks"][kh] = 5
	var m := lsh.hub._streak_map(l, home)
	if int(m.get(2, -1)) != 5 or int(m.get(0, -1)) != 0:
		fail("streak map %s" % str(m))
		League.delete("NLPSCOL")
		feh.free()
		return
	# the fixture player page passes both sides' maps (the standings page passes
	# one), and neither changes league state by being read
	var before := str(l.league_state()["streaks"])
	var ps := [lsh.hub._streak_map(l, home), lsh.hub._streak_map(l, away)]
	if ps.size() != 2 or int((ps[0] as Dictionary).get(2, -1)) != 5 \
			or str(l.league_state()["streaks"]) != before:
		fail("fixture ps maps %s" % str(ps))
		League.delete("NLPSCOL")
		feh.free()
		return
	# the PS leader uses the same counter
	var leaders := l.custom_skater_leaders("ps", 50)
	if leaders.is_empty() or int(leaders[0]["value"]) != 5 or int(leaders[0]["key"]) != kh:
		fail("ps leader disagrees %s" % str(leaders.slice(0, 1)))
		League.delete("NLPSCOL")
		feh.free()
		return
	# zero streaks read as 0 and never appear as leaders
	l.league_state()["streaks"][kh] = 0
	if int(lsh.hub._streak_map(l, home).get(2, -1)) != 0 \
			or not l.custom_skater_leaders("ps", 50).is_empty():
		fail("zero streak mishandled")
		League.delete("NLPSCOL")
		feh.free()
		return
	League.delete("NLPSCOL")
	feh.free()
	print("new league: ps player-stat column ok")

## Part 5: cumulative GP counts dressed appearances by stable identity (a
## zero-point game counts, a scratched/injured game does not, a trade follows
## the key, a legacy line falls back to the slot), and fixture GP is 1/0.
func _nl_gp_column() -> void:
	if InGameStats.player_stat_headers(true, true).size() != 10 \
			or InGameStats.league_short_label(InGameStats.COL_GP) != "GP":
		fail("gp header")
		return
	var src := LeagueScreens.sources(false)
	var flags := (0x7bff & ~0xc00 & ~MatchSettings.PERIOD_EXT) | MatchSettings.period_flags(0) | 0x200
	League.delete("NLGPX")
	var l := League.assemble_league("NLGPX", src, [2], true, Session.save_block(),
		flags, false, MatchSettings.CAM_CLOSE, true, [0, 1, 2, 3], League.pinfo_create([2]),
		{"conf": 1, "div": 1, "cgames": 3, "dgames": 3})
	l.save()
	var team := int(l.game(0)[2])
	var idxs: Array = []
	for i in l.custom_game_count():
		var r := l.game(i)
		if int(r[2]) == team or int(r[3]) == team:
			idxs.append(i)
	if idxs.size() < 3:
		fail("gp fixtures %d" % idxs.size())
		League.delete("NLGPX")
		return
	var k2 := l.key_of(team, 2)
	var k3 := l.key_of(team, 3)
	var k4 := l.key_of(team, 4)
	var k5 := l.key_of(team, 6)
	if k2 < 0 or k3 < 0 or k4 < 0 or k5 < 0:
		fail("gp roster keys")
		League.delete("NLGPX")
		return
	var blank := func() -> Array:
		var sk: Array = []
		for s in 25:
			sk.append({"slot": s, "g": 0, "a": 0, "pm": 0, "pim": 0, "ppg": 0,
				"shg": 0, "sog": 0, "gp": 0, "key": l.key_of(team, s)})
		return sk
	# A: slot 2 dresses and records no point; slot 3 dresses; slot 4 scratched
	var a: Array = blank.call()
	a[2]["gp"] = 1
	a[3]["gp"] = 1
	a[3]["g"] = 2
	a[4]["gp"] = 0
	# B: slot 2 dresses again; slot 3 is out (0); slot 4 now holds a different
	# key (a trade) and dresses; slot 5 is a legacy line with gp but no key
	var b: Array = blank.call()
	b[2]["gp"] = 1
	b[3]["gp"] = 0
	b[4]["gp"] = 1
	b[4]["key"] = k5
	b[5]["gp"] = 1
	b[5].erase("key")
	var mk := func(sk: Array, hg: int, ag: int) -> Dictionary:
		var d := {"goals": hg, "ext": true, "known": League.FSTAT_KEYS, "skaters": sk}
		return d
	for n in 2:
		var i: int = idxs[n]
		var r := l.game(i)
		var home := int(r[2]) == team
		l.custom_record_score(i, 2 if home else 1, 1 if home else 2)
		var mine := a if n == 0 else b
		var opp: Array = blank.call()
		for s in 25:
			opp[s]["key"] = -1
			opp[s]["gp"] = 1
		var snap: Dictionary = mk.call(mine, 2 if home else 1, 1 if home else 2)
		var snap2: Dictionary = mk.call(opp, 1 if home else 2, 2 if home else 1)
		if home:
			l.store_fixture_stats(i, snap, snap2)
		else:
			l.store_fixture_stats(i, snap2, snap)
	# fixture C stays unplayed on purpose (a future fixture never counts)
	var gp := l.gp_by_key()
	if int(gp.get(k2, 0)) != 2:
		fail("zero-point appearance not counted: %d" % int(gp.get(k2, 0)))
		League.delete("NLGPX")
		return
	if int(gp.get(k3, 0)) != 1:
		fail("injured/absent fixture counted for slot 3: %d" % int(gp.get(k3, 0)))
		League.delete("NLGPX")
		return
	if int(gp.get(k5, 0)) != 1:
		fail("traded key not followed: %d" % int(gp.get(k5, 0)))
		League.delete("NLGPX")
		return
	if int(gp.get(k4, 0)) != 0:
		fail("legacy no-key line added to the wrong key")
		League.delete("NLGPX")
		return
	# the legacy no-key line is attributed to the current slot occupant (slot 5)
	var kslot5 := l.key_of(team, 5)
	if kslot5 >= 0 and int(gp.get(kslot5, 0)) != 1:
		fail("legacy slot fallback %d" % int(gp.get(kslot5, 0)))
		League.delete("NLGPX")
		return
	var feh := FrontEnd.new()
	var lsh := LeagueScreens.new(feh)
	var maps := lsh.hub._gp_map(l, team)
	if int(maps.get(2, -1)) != 2 or int(maps.get(3, -1)) != 1 or int(maps.get(4, -1)) != 0:
		fail("gp slot map %s" % str(maps))
		League.delete("NLGPX")
		feh.free()
		return
	# fixture-specific GP is 1/0 from the selected fixture's own snapshot
	var fg := lsh.hub._fixture_gp_map(l, idxs[0], 0 if int(l.game(idxs[0])[2]) == team else 1)
	if int(fg.get(2, -1)) != 1 or int(fg.get(4, -1)) != 0:
		fail("fixture gp map %s" % str(fg))
		League.delete("NLGPX")
		feh.free()
		return
	# sorting by GP uses the supplied map, descending, stable on ties
	var roster := l.custom_team_roster(team)
	var rows := InGameStats.player_rows(roster, InGameStats.COL_GP, {2: 2, 3: 1, 4: 0})
	if rows.is_empty() or int(rows[0]["roster"]) != 2 or int(rows[0]["value"]) != 2:
		fail("gp sort %s" % str(rows.slice(0, 2)))
		League.delete("NLGPX")
		feh.free()
		return
	if int(rows[rows.size() - 1]["value"]) != 0:
		fail("gp sort ascending tail %s" % str(rows.slice(rows.size() - 2)))
		League.delete("NLGPX")
		feh.free()
		return
	League.delete("NLGPX")
	feh.free()
	print("new league: cumulative and fixture GP ok")

## Part 4: the derived goalie strength and the 80/20 selection policy.
func _nl_goalie_selection() -> void:
	var mk := func(vals: Array) -> PackedByteArray:
		var b := PackedByteArray()
		b.resize(16)
		for i in mini(vals.size(), 16):
			b[i] = int(vals[i])
		return b
	var strong: PackedByteArray = mk.call([1, 15, 15, 15, 15, 15, 15, 15, 8, 0, 15, 15])
	var weak: PackedByteArray = mk.call([1, 5, 5, 5, 5, 5, 5, 5, 8, 0, 5, 5])
	var ss := League.goalie_strength(strong)
	var ws := League.goalie_strength(weak)
	if ss != 285 or ws != 95 or League.goalie_strength(PackedByteArray()) != -1 \
			or League.goalie_strength(PackedByteArray([1, 2, 3])) != -1:
		fail("goalie strength %d/%d" % [ss, ws])
		return
	# one candidate is always chosen; tied and unusable data are safe
	if League.choose_goalie_index([ss]) != 0:
		fail("single goalie")
		return
	if League.choose_goalie_index([]) != -1:
		fail("no goalie")
		return
	# two distinct ratings: about 80/20, counted with a seeded RNG
	var rng := RandomNumberGenerator.new()
	rng.seed = 424242
	var top := 0
	for i in 10000:
		if League.choose_goalie_index([ss, ws], rng) == 0:
			top += 1
	if absi(top * 100 / 10000 - 80) > 2:
		fail("two-goalie split %d%%" % (top * 100 / 10000))
		return
	# three candidates: the best still ~80%, the two others share ~20%
	var rng2 := RandomNumberGenerator.new()
	rng2.seed = 999
	var counts := [0, 0, 0]
	for i in 10000:
		counts[League.choose_goalie_index([ss, ws, 50], rng2)] += 1
	if absi(counts[0] * 100 / 10000 - 80) > 2 \
			or absi((counts[1] + counts[2]) * 100 / 10000 - 20) > 2 \
			or absi(counts[1] * 100 / 10000 - 10) > 2 or absi(counts[2] * 100 / 10000 - 10) > 2:
		fail("three-goalie split %s" % str(counts))
		return
	# tied best share the favoured probability; an all-tie board is uniform
	var rng3 := RandomNumberGenerator.new()
	rng3.seed = 7
	var tc := [0, 0]
	for i in 10000:
		tc[League.choose_goalie_index([200, 200], rng3)] += 1
	if absi(tc[0] * 100 / 10000 - 50) > 4:
		fail("tied goalies %s" % str(tc))
		return
	var uc := [0, 0, 0]
	for i in 9000:
		uc[League.choose_goalie_index([100, 100, 100], rng3)] += 1
	for c in uc:
		if absi(c * 100 / 9000 - 33) > 4:
			fail("all-tie uniform %s" % str(uc))
			return
	# unusable ratings fall back to a uniform, still-deterministic choice
	var fc := [0, 0]
	for i in 4000:
		fc[League.choose_goalie_index([-1, -1], rng3)] += 1
	if absi(fc[0] * 100 / 4000 - 50) > 5:
		fail("fallback split %s" % str(fc))
		return
	# the same seeded stream repeats exactly
	var ra := RandomNumberGenerator.new()
	ra.seed = 123
	var rb := RandomNumberGenerator.new()
	rb.seed = 123
	for i in 50:
		if League.choose_goalie_index([ss, ws, 50], ra) != League.choose_goalie_index([ss, ws, 50], rb):
			fail("goalie selection not repeatable")
			return
	print("new league: goalie selection ok")

## Task 1: GP counts the players dressed when the match started. An injury on
## the ice (period or game) must not erase that appearance; a scratch or a
## pre-game injury must not create one. Cumulative GP sums appearances by key.
func _nl_gp_participation() -> void:
	var src := LeagueScreens.sources(false)
	var flags := (0x7bff & ~0xc00 & ~MatchSettings.PERIOD_EXT) | MatchSettings.period_flags(0) | 0x200
	League.delete("NLGPP")
	var l := League.assemble_league("NLGPP", src, [1], true, Session.save_block(),
		flags, false, MatchSettings.CAM_CLOSE, true, [0, 1, 2, 3], League.pinfo_create([1]),
		{"conf": 1, "div": 1, "cgames": 2, "dgames": 2})
	l.save()
	var db := Database.open(l.file("TEAMS"), l.file("KEY"), l.file("ATT"))
	if db == null:
		fail("gp participation database")
		League.delete("NLGPP")
		return
	# --- fixture 1: a period injury, no persistent record ---------------------
	var idx := l.next_fixture_for(1)
	if idx < 0:
		fail("gp participation: no first fixture")
		League.delete("NLGPP")
		return
	var rec := l.game(idx)
	var sim := Sim.new()
	sim.set_period_length(MatchSettings.PERIOD_SECONDS[MatchSettings.period_index(l.option_flags)])
	sim.set_teams(db.load_team(rec[2]), db.load_team(rec[3]))
	sim.assign_users()
	if run_until_play(sim, 2400) < 0:
		fail("gp participation: first game did not start")
		League.delete("NLGPP")
		return
	var hurt: Entity = null
	for i in range(1, 6):
		var e: Entity = sim.entities[i]
		if e.roster_idx >= 0 and e.roster_idx < 25:
			hurt = e
			break
	if hurt == null:
		fail("gp participation: no on-ice skater")
		League.delete("NLGPP")
		return
	var roster := hurt.roster_idx
	var team := int(rec[2])
	var key := l.key_of(team, roster)
	var pseed := -1
	for s in 600:
		var ar := RandomNumberGenerator.new()
		ar.seed = s
		if Injury.assess(false, ar) == 0:
			pseed = s
			break
	if pseed < 0 or key < 0:
		fail("gp participation: period seed/key")
		League.delete("NLGPP")
		return
	l.state_rng().seed = pseed
	sim.last_impact = 5
	PuckLogic.injure_player(sim, hurt)
	if bool(sim.injury_report[2]):
		fail("gp participation: light injury was game-ending")
		League.delete("NLGPP")
		return
	sim.summary_flush()
	l.custom_game_played(idx, sim)
	var line := _nl_fixture_skater(l, idx, team, roster)
	if int(line.get("gp", -1)) != 1:
		fail("period-injured player GP=%d" % int(line.get("gp", -1)))
		League.delete("NLGPP")
		return
	if not l.injury_of(key).is_empty():
		fail("period injury unexpectedly persistent")
		League.delete("NLGPP")
		return
	# --- fixture 2: the same player returns and appears; another is injured
	# for the game and assessed unavailable, which still keeps his GP ----------
	var idx2 := l.next_fixture_for(1)
	if idx2 < 0 or idx2 == idx:
		fail("gp participation: no second fixture")
		League.delete("NLGPP")
		return
	var rec2 := l.game(idx2)
	var sim2 := Sim.new()
	sim2.set_period_length(MatchSettings.PERIOD_SECONDS[MatchSettings.period_index(l.option_flags)])
	sim2.set_teams(db.load_team(rec2[2]), db.load_team(rec2[3]))
	sim2.assign_users()
	if run_until_play(sim2, 2400) < 0:
		fail("gp participation: second game did not start")
		League.delete("NLGPP")
		return
	var hurt2: Entity = null
	for i in range(1, 6):
		var e2: Entity = sim2.entities[i]
		if e2.roster_idx >= 0 and e2.roster_idx < 25 and e2.roster_idx != roster:
			hurt2 = e2
			break
	if hurt2 == null:
		fail("gp participation: no second on-ice skater")
		League.delete("NLGPP")
		return
	var roster2 := hurt2.roster_idx
	var key2 := l.key_of(int(rec2[2]), roster2)
	var pron := 8
	var p: Database.Player = sim2.team_info[0].player(roster2) if sim2.team_info[0] != null else null
	if p != null and p.ratings.size() > 15:
		pron = int(p.ratings[15])
	# the shipped severity rule: random(rating + 8) > 6 and a heavy impact
	var rr := Sim.new()
	var dseed := -1
	for s in 4000:
		rr.seed = s
		if rr.random(pron + 8) > 6:
			dseed = s
			break
	var gseed := -1
	for s in 600:
		var ar := RandomNumberGenerator.new()
		ar.seed = s
		if Injury.assess(true, ar) > 0:
			gseed = s
			break
	if dseed < 0 or gseed < 0 or key2 < 0:
		fail("gp participation: game injury seed/key")
		League.delete("NLGPP")
		return
	sim2.last_impact = 0x30
	sim2.seed = dseed
	PuckLogic.injure_player(sim2, hurt2)
	if not bool(sim2.injury_report[2]):
		fail("gp participation: debug game injury did not end the game")
		League.delete("NLGPP")
		return
	l.state_rng().seed = gseed
	sim2.summary_flush()
	l.custom_game_played(idx2, sim2)
	var line2 := _nl_fixture_skater(l, idx2, int(rec2[2]), roster2)
	if int(line2.get("gp", -1)) != 1:
		fail("game-injured player GP=%d" % int(line2.get("gp", -1)))
		League.delete("NLGPP")
		return
	if l.injury_for_event(idx2, key2).is_empty() or l.injury_of(key2).is_empty():
		fail("game injury was not assessed/persisted")
		League.delete("NLGPP")
		return
	# cumulative GP: the period-injured player appeared in both fixtures
	if int(l.gp_by_key().get(key, 0)) != 2:
		fail("cumulative GP after two appearances %d" % int(l.gp_by_key().get(key, 0)))
		League.delete("NLGPP")
		return
	# --- fixture 3: a scratched roster player never appears -------------------
	var idx3 := l.next_fixture_for(1)
	if idx3 < 0:
		fail("gp participation: no third fixture")
		League.delete("NLGPP")
		return
	var rec3 := l.game(idx3)
	var scratch := -1
	for s in range(24, 17, -1):
		if l.key_of(int(rec3[2]), s) >= 0:
			scratch = s
			break
	if scratch < 0:
		fail("gp participation: no scratch candidate")
		League.delete("NLGPP")
		return
	var sim3 := Sim.new()
	sim3.set_period_length(MatchSettings.PERIOD_SECONDS[MatchSettings.period_index(l.option_flags)])
	sim3.set_teams(db.load_team(rec3[2]), db.load_team(rec3[3]), {0: [scratch]})
	sim3.assign_users()
	if sim3.teams[0].game_dressed.has(scratch):
		fail("scratched player is in the pre-game dressed set")
		League.delete("NLGPP")
		return
	if run_until_play(sim3, 2400) < 0:
		fail("gp participation: third game did not start")
		League.delete("NLGPP")
		return
	sim3.summary_flush()
	l.custom_game_played(idx3, sim3)
	var sline := _nl_fixture_skater(l, idx3, int(rec3[2]), scratch)
	if int(sline.get("gp", -1)) != 0:
		fail("scratched player GP=%d" % int(sline.get("gp", -1)))
		League.delete("NLGPP")
		return
	League.delete("NLGPP")
	print("new league: injury keeps the appearance GP ok")
