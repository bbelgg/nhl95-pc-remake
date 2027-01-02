extends "res://tests/TestSuite.gd"
## LeagueScheduleTests: split out of the former single-file tests/run_tests.gd.
## The runner (tests/run_tests.gd) calls the entry points in the original order.

## The schedule page and the next-fixture selector must read the same source
## of truth. A malformed current Custom sidecar used to fall back to the shipped
## legacy table for next_fixture_for while the hub page saw no custom games;
## playing and recording must update both teams and advance the preview.
func _nl_schedule_truth() -> void:
	var plain := League.new()
	plain.game_set = Session.save_block()
	while plain.game_set.size() < 0x78:
		plain.game_set.append(0)
	plain.game_set[0x77] = 1
	plain.files["CUSTOM"] = PackedByteArray([2, 3, 3])
	plain.files["SCHEDULE"] = (LeagueScreens.sources(false)["SCHEDULE"] as PackedByteArray).duplicate()
	if plain.custom_teams() != [] or plain.custom_game_count() != 0 \
			or plain.next_fixture_for(0) != -1:
		fail("malformed custom schedule fell back to legacy truth")
		return
	var src := LeagueScreens.sources(false)
	League.delete("NLTRUTH")
	var l := League.assemble_league("NLTRUTH", src, [0], true, Session.save_block(),
		Session.option_flags, false, MatchSettings.CAM_CLOSE, true, [0, 1],
		League.pinfo_create([0]), {"conf": 1, "div": 1, "cgames": 2, "dgames": 2})
	l.save()
	var first := l.next_fixture_for(0)
	var db := Database.open(l.file("TEAMS"), l.file("KEY"), l.file("ATT"))
	var sim := Sim.new()
	if first < 0:
		fail("schedule truth: no first fixture")
		League.delete("NLTRUTH")
		return
	var srec := l.game(first)
	sim.set_period_length(20)
	sim.set_teams(db.load_team(srec[2]), db.load_team(srec[3]))
	sim.assign_users()
	var steps := 0
	while not sim.finished and steps < 20000:
		sim.step(8, 8, 0, 0)
		sim.intermission_pending = false
		steps += 1
	if not sim.finished:
		fail("schedule truth: sim did not finish")
		League.delete("NLTRUTH")
		return
	l.custom_game_played(first, sim)
	var rec := l.game(first)
	var t0 := int(rec[2])
	var t1 := int(rec[3])
	var teams := l.file("TEAMS")
	if not League.played(rec) or l.next_fixture_for(0) == first \
			or teams[t0 * League.TEAM + 0x28] != 1 or teams[t1 * League.TEAM + 0x28] != 1:
		fail("schedule truth: result/GP/next mismatch")
		League.delete("NLTRUTH")
		return
	l.save()
	var back := League.open("NLTRUTH")
	League.delete("NLTRUTH")
	if back == null or not League.played(back.game(first)) \
			or back.next_fixture_for(0) == first \
			or back.custom_game_count() != l.custom_game_count():
		fail("schedule truth: save/reopen progression")
		return
	# Unconfigured league teams inherit the same Manual-goalie default as the
	# Exhibition settings, so every league launch (hub, legacy calendar/tree)
	# propagates an explicit stance instead of depending on the environment.
	var mg := League.match_opts(League.team_setting(back, 0), League.team_setting(back, 1))
	if not bool(mg.get("goalie_home", false)) or not bool(mg.get("goalie_away", false)):
		fail("league manual-goalie defaults did not propagate")
		return
	# the actual league launch helper (shared by the hub and legacy calendar/
	# tree) must carry that stance and select the source appearance slot.
	var keep_p1 := Session.p1_team
	var keep_p1s := Session.p1_side
	var keep_p1d := Session.p1_device
	var keep_p2 := Session.p2_team
	var keep_p2s := Session.p2_side
	var keep_p2d := Session.p2_device
	var popts := LeagueScreens.prepare_league_match(back, 0, 0, 1)
	Session.p1_team = keep_p1
	Session.p1_side = keep_p1s
	Session.p1_device = keep_p1d
	Session.p2_team = keep_p2
	Session.p2_side = keep_p2s
	Session.p2_device = keep_p2d
	if not bool(popts.get("goalie_home", false)) or not bool(popts.get("goalie_away", false)) \
			or int(popts.get("appearance_home", -1)) != 0 \
			or int(popts.get("appearance_away", -1)) != 1:
		fail("league launch helper lost stances/appearance")
		return
	# the launch opts must survive Main's actual setup translation, including
	# the human-away case where goalie_away is the effective setting.
	var MainScript := load("res://view/Main.gd")
	var m = MainScript.new()
	m.config = {"goalie_home": bool(popts["goalie_home"]),
		"goalie_away": bool(popts["goalie_away"]),
		"lock_home": 0, "lock_away": 0, "user1": 2, "user2": 0,
		"option_flags": Session.option_flags}
	m._read_settings()
	if m.sim.opt_manual_goalie != [true, true] or m.sim.opt_pos_lock != [0, 0] \
			or not m.sim.manual_goalie_on(1):
		fail("league goalie options lost in Main setup %s" % str(m.sim.opt_manual_goalie))
		m.queue_free()
		return
	m.queue_free()
	print("new league: schedule page and next fixture agree, goalie options propagate ok")

## schedule selection is real: index 0 keeps the shipped '93-'94 table, index 1
## shuffles teams inside divisions; both keep 1092 season games, valid teams,
## cleared play-offs and per-team game counts
func _nl_schedule() -> void:
	var src := LeagueScreens.sources(false)
	if (src.get("SCHEDULE", PackedByteArray()) as PackedByteArray).size() < 2 + League.SEASON_GAMES * 6:
		fail("league schedule source too small")
		return
	var hist := League.create("NLHISTX", src, [], false)
	var rnd := League.create("NLRANDX", src, [], true)
	if hist == null or rnd == null:
		fail("league create failed")
		return
	for l in [hist, rnd]:
		if l.games_played() != 0:
			fail("league schedule played count not zero")
			return
		var counts := {}
		for i in League.SEASON_GAMES:
			var rec: PackedByteArray = l.game(i)
			for k in [2, 3]:
				if rec[k] < 0 or rec[k] > 25:
					fail("league schedule team %d at game %d" % [rec[k], i])
					return
				counts[rec[k]] = int(counts.get(rec[k], 0)) + 1
		for t in 26:
			if int(counts.get(t, 0)) == 0:
				fail("league schedule team %d has no games" % t)
				return
		for i in range(League.SEASON_GAMES, League.ALL_GAMES):
			var prec: PackedByteArray = l.game(i)
			for k in 6:
				if prec[k] != 0xff:
					fail("league play-off game %d not cleared" % i)
					return
	# the shipped table is kept verbatim for the historical choice
	var shipped: PackedByteArray = src["SCHEDULE"]
	for i in League.SEASON_GAMES:
		if hist.game(i) != shipped.slice(2 + i * 6, 8 + i * 6):
			fail("historical schedule differs from shipped at %d" % i)
			return
	# random keeps the same multiset of fixtures (teams shuffled in divisions)
	var key := func(rec: PackedByteArray) -> Array:
		return [rec[0], rec[1], mini(rec[2], rec[3]), maxi(rec[2], rec[3])]
	var a := []
	var b := []
	for i in League.SEASON_GAMES:
		a.append(key.call(hist.game(i)))
		b.append(key.call(rnd.game(i)))
	a.sort()
	b.sort()
	if a != b:
		# divisions shuffle team identities: the date list stays, the pairings move
		var dates_a := a.map(func(r: Array) -> Array: return [r[0], r[1]])
		var dates_b := b.map(func(r: Array) -> Array: return [r[0], r[1]])
		dates_a.sort()
		dates_b.sort()
		if dates_a != dates_b:
			fail("random schedule changed the fixture dates")
			return
	print("new league: historical vs random schedule ok")

## schedule question branches on the New League set: Custom never asks and
## always plays random; the original set asks and honors the answer
func _nl_sched_for_set() -> void:
	if League.sched_for_set(true, 0) != [false, true] \
			or League.sched_for_set(true, 1) != [false, true]:
		fail("custom set must skip the schedule question (random)")
		return
	if League.sched_for_set(false, 0) != [true, false] \
			or League.sched_for_set(false, 1) != [true, true]:
		fail("original set must ask and honor the schedule choice")
		return
	print("new league: schedule branch per set ok")

## schedule settings model: labels/ranges/defaults, wrap cycling, row text
func _nl_sched_model() -> void:
	var defs := LeagueSchedule.sched_defs()
	var keys := []
	for d in defs:
		keys.append((d as Dictionary)["key"])
	if keys != ["conf", "div", "cgames", "dgames", "xgames"]:
		fail("schedule keys %s" % str(keys))
		return
	for d in defs:
		var dd := d as Dictionary
		if str(dd["label"]).is_empty() or int(dd["min"]) < 1 or int(dd["max"]) < int(dd["min"]):
			fail("schedule def %s" % str(dd))
			return
	if LeagueSchedule.sched_default() != {"conf": 1, "div": 1, "cgames": 1, "dgames": 1, "xgames": 1}:
		fail("schedule defaults %s" % str(LeagueSchedule.sched_default()))
		return
	var s := LeagueSchedule.sched_default()
	if LeagueSchedule.cycle_sched(s, "conf", 1) != 2 or LeagueSchedule.cycle_sched(s, "conf", 1) != 1:
		fail("conferences 1-2 wrap")
		return
	s["div"] = 8
	if LeagueSchedule.cycle_sched(s, "div", 1) != 1 or LeagueSchedule.cycle_sched(s, "div", -1) != 8:
		fail("divisions 1-8 wrap")
		return
	s["cgames"] = 1
	if LeagueSchedule.cycle_sched(s, "cgames", -1) != 8:
		fail("conference games wrap down")
		return
	s["dgames"] = 8
	if LeagueSchedule.cycle_sched(s, "dgames", 1) != 1:
		fail("division games wrap up")
		return
	s["xgames"] = 8
	if LeagueSchedule.cycle_sched(s, "xgames", 1) != 1 or LeagueSchedule.cycle_sched(s, "xgames", -1) != 8:
		fail("cross-conference games 1-8 wrap")
		return
	# the cross-conference target survives unrelated schedule changes,
	# including the config-change reassignment path
	var r = LeagueSetup.make_run(LeagueSetup.SETUP_CUSTOM, [{"idx": 0, "name": "A"}], 0x7bff, false, 1)
	r.sched["xgames"] = 5
	r.active_col = 1
	r.mid_cursor = 3
	r.left_right(1)
	r.mid_cursor = 4
	r.left_right(1)
	if int(r.sched["xgames"]) != 5:
		fail("cross-conference value lost on other changes")
		return
	if LeagueSchedule.custom_row("Boston", "", 1, 1) != "Boston - CPU - 1 - 1" \
			or LeagueSchedule.custom_row("Boston", "AL", 2, 3) != "Boston - AL - 2 - 3":
		fail("custom row text")
		return
	print("new league: schedule settings model ok")

## automatic conference/division assignment: total, deterministic, even
## conference splits, divisions spread over conferences, every team valid
func _nl_sched_assign() -> void:
	if LeagueSchedule.auto_assign([], 2, 3) != {}:
		fail("empty assign")
		return
	# division map comes first: every division in exactly one conference
	for tc in [[1, 1, {1: 0}], [1, 8, {1: 0, 2: 0, 3: 0, 4: 0, 5: 0, 6: 0, 7: 0, 8: 0}],
			[2, 1, {1: 0}], [2, 2, {1: 0, 2: 1}], [2, 3, {1: 0, 2: 0, 3: 1}],
			[2, 8, {1: 0, 2: 0, 3: 0, 4: 0, 5: 1, 6: 1, 7: 1, 8: 1}]]:
		if LeagueSchedule.division_confs(tc[0], tc[1]) != tc[2]:
			fail("division map %s" % str(tc))
			return
	var a := LeagueSchedule.auto_assign([0, 1, 2, 3], 1, 1)
	for t in [0, 1, 2, 3]:
		if a.get(t, {}) != {"conf": 0, "div": 1}:
			fail("1c1d assign %s" % str(a))
			return
	# one conference, three total divisions over seven teams: 3 + 2 + 2
	a = LeagueSchedule.auto_assign([0, 1, 2, 3, 4, 5, 6], 1, 3)
	var divs := {}
	for t in a:
		divs[int((a[t] as Dictionary)["div"])] = int(divs.get(int((a[t] as Dictionary)["div"]), 0)) + 1
	if divs != {1: 3, 2: 2, 3: 2}:
		fail("1c3d split %s" % str(divs))
		return
	# two conferences, two total divisions over five teams: confs 3 + 2,
	# divisions 1 and 2 owned one per conference
	a = LeagueSchedule.auto_assign([0, 1, 2, 3, 4], 2, 2)
	var confs := {}
	divs = {}
	for t in a:
		confs[int((a[t] as Dictionary)["conf"])] = int(confs.get(int((a[t] as Dictionary)["conf"]), 0)) + 1
		divs[int((a[t] as Dictionary)["div"])] = int(divs.get(int((a[t] as Dictionary)["div"]), 0)) + 1
	if confs != {0: 3, 1: 2} or divs != {1: 3, 2: 2}:
		fail("2c2d split %s/%s" % [str(confs), str(divs)])
		return
	# fewer divisions than conferences leaves later conferences division-less
	# (a placeholder the Done validation rejects, never a silent schedule)
	var thin := LeagueSchedule.auto_assign([0, 1], 2, 1)
	if thin.get(1, {}) == {} or int((thin[1] as Dictionary)["conf"]) != 1:
		fail("thin assign %s" % str(thin))
		return
	# sweep: every roster 2..33 and the largest, every valid configuration — total, even
	# conferences, every team in a division of its own conference
	for n: int in range(2, 34) + [League.MAX_TEAMS]:
		var teams := []
		for t in n:
			teams.append(t)
		for cf in [1, 2]:
			for dv in [1, 2, 3, 4, 8]:
				if dv < cf:
					continue
				a = LeagueSchedule.auto_assign(teams, cf, dv)
				if a.size() != n:
					fail("assign coverage n=%d c=%d d=%d" % [n, cf, dv])
					return
				var dc := LeagueSchedule.division_confs(cf, dv)
				var cs := {}
				for t in a:
					var e: Dictionary = a[t]
					cs[int(e["conf"])] = int(cs.get(int(e["conf"]), 0)) + 1
					if int(e["conf"]) < 0 or int(e["conf"]) >= cf \
							or int(e["div"]) < 1 or int(e["div"]) > dv \
							or int(dc.get(int(e["div"]), -1)) != int(e["conf"]):
						fail("assign out of range n=%d c=%d d=%d" % [n, cf, dv])
						return
				var sizes := cs.values()
				if sizes.max() - sizes.min() > 1:
					fail("conference sizes differ n=%d c=%d" % [n, cf])
					return
	# determinism: input order never matters
	if LeagueSchedule.auto_assign([5, 3, 4, 1, 2, 0], 2, 2) != LeagueSchedule.auto_assign([0, 1, 2, 3, 4, 5], 2, 2):
		fail("assign order-dependent")
		return
	if LeagueSchedule.pair_kind({"conf": 0, "div": 1}, {"conf": 0, "div": 1}) != "div" \
			or LeagueSchedule.pair_kind({"conf": 0, "div": 1}, {"conf": 0, "div": 2}) != "conf" \
			or LeagueSchedule.pair_kind({"conf": 0, "div": 1}, {"conf": 1, "div": 2}) != "cross":
		fail("pair kinds")
		return
	print("new league: conference/division assignment ok")

## balanced schedule generator: every team in, equal totals, no self-play or
## bad ids, no team twice a slot, no accidental duplicates, balanced home
## and away, deterministic, deviations reported, invalid inputs refused
func _nl_sched_gen() -> void:
	var cases := [
		[[0, 1, 2, 3, 4, 5], 1, 1, 1, 1],
		[[0, 1, 2, 3, 4, 5], 1, 3, 1, 1],
		[[0, 1, 2, 3, 4, 5, 6, 7], 2, 2, 1, 1],
		[[0, 1, 2, 3, 4, 5, 6], 2, 2, 1, 1],
		[[0, 1, 2, 3, 4], 2, 3, 2, 1],
		[[0, 1, 2, 3, 4], 1, 1, 1, 1],
		[[0, 1, 2], 1, 1, 1, 1],
		[[0, 1], 1, 1, 1, 1],
		[[0, 1, 2, 3], 1, 1, 1, 1],
		[[0, 1, 2, 3, 4], 1, 2, 1, 2],
		[[0, 1], 2, 2, 1, 1],
		[[0, 1, 2, 3, 4, 5, 6, 7], 1, 1, 8, 8],
		[[0, 1, 2, 3, 4, 5], 2, 2, 8, 8],
	]
	for tc in cases:
		var msg := _sched_check(tc[0], tc[1], tc[2], tc[3], tc[4])
		if msg != "":
			fail("schedule %s: %s" % [str(tc), msg])
			return
	# full 26-team league at high frequencies
	var full := []
	for t in 26:
		full.append(t)
	if _sched_check(full, 2, 4, 3, 4) != "":
		fail("schedule full: %s" % _sched_check(full, 2, 4, 3, 4))
		return
	# odd rosters play even totals (handshaking); even rosters any total
	for tc in [[[0, 1, 2, 3, 4], 1, 1, 1, 1], [[0, 1, 2], 2, 2, 2, 2], [[0, 1, 2, 3], 1, 1, 1, 1]]:
		var g := LeagueSchedule.generate_schedule(tc[0], tc[1], tc[2], tc[3], tc[4])
		if not bool(g["ok"]):
			fail("schedule parity gen failed %s" % str(tc))
			return
		if (tc[0].size() % 2 == 1) != (int(g["games"]) % 2 == 0):
			fail("schedule parity %s plays %d" % [str(tc), int(g["games"])])
			return
	# exact targets need no balancing notes; skewed ones report them
	var exact := LeagueSchedule.generate_schedule([0, 1, 2, 3], 1, 1, 1, 1)
	if not bool(exact["ok"]) or not (exact["notes"] as Array).is_empty():
		fail("balanced targets should need no notes %s" % str(exact["notes"]))
		return
	var skewed := LeagueSchedule.generate_schedule([0, 1, 2, 3, 4], 1, 2, 1, 2)
	if not bool(skewed["ok"]) or (skewed["notes"] as Array).is_empty():
		fail("skewed targets should report balancing")
		return
	# Conference/Division Games are per-opponent totals, never additive:
	# same-division pairs take the larger target, never the sum
	if _sched_pair_counts([0, 1, 2, 3], 1, 1, 1, 1) != {"0,1": 1, "0,2": 1, "0,3": 1, "1,2": 1, "1,3": 1, "2,3": 1}:
		fail("1c1d 1/1 not one per opponent")
		return
	if _sched_pair_counts([0, 1, 2, 3, 4, 5], 1, 2, 1, 2) != {"0,1": 2, "0,2": 2, "0,3": 1, "0,4": 1, "0,5": 1,
			"1,2": 2, "1,3": 1, "1,4": 1, "1,5": 1, "2,3": 1, "2,4": 1, "2,5": 1,
			"3,4": 2, "3,5": 2, "4,5": 2}:
		fail("1c2d 1/2 targets wrong")
		return
	if _sched_pair_counts([0, 1, 2, 3, 4, 5], 1, 2, 2, 2) != {"0,1": 2, "0,2": 2, "0,3": 2, "0,4": 2, "0,5": 2,
			"1,2": 2, "1,3": 2, "1,4": 2, "1,5": 2, "2,3": 2, "2,4": 2, "2,5": 2,
			"3,4": 2, "3,5": 2, "4,5": 2}:
		fail("equal games must span the whole conference")
		return
	if _sched_pair_counts([0, 1, 2, 3], 2, 2, 3, 3) != {"0,1": 3, "0,2": 1, "0,3": 1,
			"1,2": 1, "1,3": 1, "2,3": 3}:
		fail("two-conference targets wrong")
		return
	# explicit assignments drive the fixtures, not just the config
	var manual := {0: {"conf": 0, "div": 1}, 1: {"conf": 0, "div": 2},
		2: {"conf": 0, "div": 2}, 3: {"conf": 0, "div": 1}}
	var mg := LeagueSchedule.generate_schedule([0, 1, 2, 3], 1, 2, 1, 3, manual)
	if not bool(mg["ok"]):
		fail("explicit assignment refused")
		return
	if _sched_pair_counts([0, 1, 2, 3], 1, 2, 1, 3, manual) != {"0,1": 1, "0,2": 1, "0,3": 3,
			"1,2": 3, "1,3": 1, "2,3": 1}:
		fail("explicit assignment ignored")
		return
	# invalid configurations and assignments are refused, never scheduled
	var bad := [
		[[0], 1, 1, 1, 1],
		[[], 1, 1, 1, 1],
		[[0, 0], 1, 1, 1, 1],
		[[0, League.MAX_TEAMS], 1, 1, 1, 1],
		[[0, -1], 1, 1, 1, 1],
		[[0, 1], 0, 1, 1, 1],
		[[0, 1], 3, 1, 1, 1],
		[[0, 1], 1, 0, 1, 1],
		[[0, 1], 1, 9, 1, 1],
		[[0, 1], 2, 1, 1, 1],
		[[0, 1], 1, 1, 0, 1],
		[[0, 1], 1, 1, 9, 1],
		[[0, 1], 1, 1, 1, 0],
		[[0, 1], 1, 1, 1, 9],
	]
	for tc in bad:
		var g := LeagueSchedule.generate_schedule(tc[0], tc[1], tc[2], tc[3], tc[4])
		if bool(g["ok"]) or str(g["error"]).is_empty():
			fail("schedule accepted %s" % str(tc))
			return
	var badassign := [
		[{0: {"conf": 5, "div": 1}, 1: {"conf": 0, "div": 1}}],
		[{0: {"conf": 0, "div": 9}, 1: {"conf": 0, "div": 1}}],
		[{0: {"conf": 1, "div": 1}, 1: {"conf": 0, "div": 1}}],
		[{0: {"conf": 0, "div": 1}}],
	]
	for ba in badassign:
		var g := LeagueSchedule.generate_schedule([0, 1], 2, 2, 1, 1, ba[0])
		if bool(g["ok"]):
			fail("schedule accepted bad assignment %s" % str(ba))
			return
	print("new league: balanced schedule generator ok")

## cross-conference targets: multiple teams per conference at targets 1 and
## 8, uneven splits, invalid values refused, preview matching creation
func _nl_sched_cross() -> void:
	# six teams over two conferences: cross pairs take exactly the target
	var counts := _sched_pair_counts([0, 1, 2, 3, 4, 5], 2, 2, 2, 2, {}, 1)
	var cross := 0
	for i in 3:
		for j in range(3, 6):
			var key := "%d,%d" % [mini(i, j), maxi(i, j)]
			if int(counts.get(key, -1)) != 1:
				fail("cross target 1 wrong at %s" % key)
				return
			cross += 1
	if cross != 9:
		fail("cross pair coverage %d" % cross)
		return
	counts = _sched_pair_counts([0, 1, 2, 3, 4, 5], 2, 2, 2, 2, {}, 8)
	for i in 3:
		for j in range(3, 6):
			var key := "%d,%d" % [mini(i, j), maxi(i, j)]
			if int(counts.get(key, -1)) != 8:
				fail("cross target 8 wrong at %s" % key)
				return
	# full property sweep at a non-default target, uneven included
	for tc in [[[0, 1, 2, 3, 4, 5], 2, 2, 2, 2, 8], [[0, 1, 2, 3, 4], 2, 3, 1, 2, 3]]:
		var msg := _sched_check(tc[0], tc[1], tc[2], tc[3], tc[4], tc[5])
		if msg != "":
			fail("cross schedule %s: %s" % [str(tc), msg])
			return
	# out-of-range targets are refused, never silently clamped
	for xg in [0, 9]:
		var g := LeagueSchedule.generate_schedule([0, 1, 2, 3], 2, 2, 1, 1, {}, xg)
		if bool(g["ok"]):
			fail("cross target %d accepted" % xg)
			return
	# preview (setup state) and creation (persisted records) agree exactly
	var r = LeagueSetup.make_run(LeagueSetup.SETUP_CUSTOM,
		[{"idx": 0, "name": "A"}, {"idx": 1, "name": "B"}, {"idx": 2, "name": "C"}, {"idx": 3, "name": "D"}],
		0x7bff, false, 1)
	r.sched = {"conf": 2, "div": 2, "cgames": 2, "dgames": 1, "xgames": 3}
	for t in [0, 1, 2, 3]:
		r.included.append({"idx": t})
	var preview := LeagueSchedule.generate_schedule([0, 1, 2, 3], 2, 2, 2, 1, r.resolved_assign(), 3)
	if not bool(preview.get("ok", false)):
		fail("preview did not generate")
		return
	League.delete("NLXPREV")
	var l := League.assemble_league("NLXPREV", LeagueScreens.sources(false), [], true,
		Session.save_block(), 0x7bff, false, MatchSettings.CAM_CLOSE, true, [0, 1, 2, 3],
		League.pinfo_create([]), r.sched, r.resolved_assign())
	var fx: Array = preview["fixtures"]
	if l.custom_game_count() != fx.size() or l.custom_sched().get("xgames", 0) != 3:
		fail("preview/creation count/config %d vs %d" % [l.custom_game_count(), fx.size()])
		League.delete("NLXPREV")
		return
	for i in fx.size():
		var rec := l.game(i)
		var f: Dictionary = fx[i]
		if rec[2] != int(f["home"]) or rec[3] != int(f["away"]):
			fail("preview/creation fixture %d differs" % i)
			League.delete("NLXPREV")
			return
	League.delete("NLXPREV")
	print("new league: cross-conference scheduling ok")

## undirected pair counts of a generated schedule, keyed "i,j" by position
func _sched_pair_counts(teams: Array, conf: int, div: int, cg: int, dg: int, assign: Dictionary = {}, xg: int = 1) -> Dictionary:
	var g := LeagueSchedule.generate_schedule(teams, conf, div, cg, dg, assign, xg)
	var out := {}
	var order := teams.duplicate()
	order.sort()
	for i in order.size():
		for j in range(i + 1, order.size()):
			out["%d,%d" % [i, j]] = 0
	for f in (g["fixtures"] as Array):
		var h := int((f as Dictionary)["home"])
		var a := int((f as Dictionary)["away"])
		var i := order.find(h)
		var j := order.find(a)
		var key := "%d,%d" % [mini(i, j), maxi(i, j)]
		out[key] = int(out[key]) + 1
	return out

## validate one generated schedule; "" means every required property holds
func _sched_check(teams: Array, conf: int, div: int, cg: int, dg: int, xg: int = 1) -> String:
	var g := LeagueSchedule.generate_schedule(teams, conf, div, cg, dg, {}, xg)
	if not bool(g["ok"]):
		return "not ok: %s" % str(g["error"])
	var fx: Array = g["fixtures"]
	var want: int = g["games"]
	if fx.is_empty() or want <= 0:
		return "empty schedule"
	var assign: Dictionary = g["assignment"]
	for t in teams:
		if not assign.has(t):
			return "team %d unassigned" % t
	# determinism: identical inputs give identical fixtures
	var g2 := LeagueSchedule.generate_schedule(teams, conf, div, cg, dg, {}, xg)
	if str((g2["fixtures"] as Array)) != str(fx):
		return "nondeterministic output"
	var counts := {}
	var homes := {}
	var aways := {}
	var slots := {}
	for f in fx:
		var h := int((f as Dictionary)["home"])
		var a := int((f as Dictionary)["away"])
		var s := int((f as Dictionary)["slot"])
		if h == a:
			return "self-play %d" % h
		if not teams.has(h) or not teams.has(a):
			return "bad id %d-%d" % [h, a]
		counts[h] = int(counts.get(h, 0)) + 1
		counts[a] = int(counts.get(a, 0)) + 1
		homes[h] = int(homes.get(h, 0)) + 1
		aways[a] = int(aways.get(a, 0)) + 1
		var occ: Array = slots.get(s, [])
		if occ.has(h) or occ.has(a):
			return "team twice in slot %d" % s
		occ.append(h)
		occ.append(a)
		slots[s] = occ
	for t in teams:
		if int(counts.get(t, 0)) != want:
			return "team %d plays %d, want %d" % [t, int(counts.get(t, 0)), want]
		if absi(int(homes.get(t, 0)) - int(aways.get(t, 0))) > 2:
			return "team %d home/away %d-%d" % [t, int(homes.get(t, 0)), int(aways.get(t, 0))]
	# pair frequencies follow the targets (balancing only ever adds games):
	# same division uses the larger of Division/Conference Games, same
	# conference another division uses Conference Games, cross pairs use
	# the Cross-Conference Games target
	var over := false
	for i in teams.size():
		for j in range(i + 1, teams.size()):
			var aa: Dictionary = assign[teams[i]]
			var bb: Dictionary = assign[teams[j]]
			var tgt := xg
			var k := "cross"
			if int(aa["conf"]) == int(bb["conf"]):
				tgt = cg
				k = "conf"
				if int(aa["div"]) == int(bb["div"]):
					tgt = maxi(dg, cg)
					k = "div"
			var got := 0
			for f in fx:
				var h := int((f as Dictionary)["home"])
				var a := int((f as Dictionary)["away"])
				if (h == teams[i] and a == teams[j]) or (h == teams[j] and a == teams[i]):
					got += 1
			if got < tgt:
				return "pair %d-%d under target (%d < %d %s)" % [teams[i], teams[j], got, tgt, k]
			if got > tgt:
				over = true
	if over and not _sched_notes_mention(g["notes"]):
		return "balancing deviated without notes"
	return ""

## balancing notes exist exactly when pair counts exceed their targets
## (an odd-roster parity note alone never counts as a deviation)
func _sched_notes_mention(notes: Array) -> bool:
	for n in notes:
		if str(n).begins_with("added"):
			return true
	return false

## a season of more than MAX_TEAM_GAMES games for a team cannot persist (the
## team's games are counted in a byte); validation reports it. One of more games
## than the original's table can
func _nl_sched_limits() -> void:
	var full := []
	for t in 26:
		full.append(t)
	var gen := LeagueSchedule.generate_schedule(full, 2, 8, 8, 8, {}, 8)
	if not bool(gen.get("ok", false)):
		fail("oversized config did not generate")
		return
	if int(gen["games"]) <= League.MAX_TEAM_GAMES:
		fail("oversized config is not oversized (%d)" % int(gen["games"]))
		return
	var l := League.new()
	var teams := PackedByteArray()
	teams.resize(26 * League.TEAM)
	l.files["TEAMS"] = teams
	var sch := PackedByteArray()
	sch.resize(2 + League.ALL_GAMES * 6)
	l.files["SCHEDULE"] = sch
	if l.build_custom_schedule(full, 2, 8, 8, 8, {}, 8) or l.files.has("CUSTOM"):
		fail("oversized schedule persisted")
		return
	var r = LeagueSetup.make_run(LeagueSetup.SETUP_CUSTOM, full.map(func(t: int) -> Dictionary: return {"idx": t, "name": "T"}), 0x7bff, false, 1)
	for t in full:
		r.included.append({"idx": t})
	r.sched = {"conf": 2, "div": 8, "cgames": 8, "dgames": 8, "xgames": 8}
	if not str(r.validate_schedule()).contains("too large"):
		fail("oversized schedule validated: %s" % r.validate_schedule())
		return
	# a full 26-team season at moderate frequencies persists fine
	var ok := LeagueSchedule.generate_schedule(full, 2, 4, 3, 4)
	if (ok["fixtures"] as Array).size() > League.SEASON_GAMES:
		fail("moderate full season oversized")
		return
	var m := League.new()
	var teams2 := PackedByteArray()
	teams2.resize(26 * League.TEAM)
	m.files["TEAMS"] = teams2
	var sch2 := PackedByteArray()
	sch2.resize(2 + League.ALL_GAMES * 6)
	m.files["SCHEDULE"] = sch2
	if not m.build_custom_schedule(full, 2, 4, 3, 4):
		fail("moderate full season refused")
		return
	# a team without a record in this TEAMS.DB of 26 must be refused explicitly,
	# never written to a sidecar.
	var badids := League.new()
	badids.files["TEAMS"] = teams2.duplicate()
	badids.files["SCHEDULE"] = sch2.duplicate()
	if badids.build_custom_schedule([0, 26], 1, 1, 1, 1) or badids.files.has("CUSTOM"):
		fail("out-of-range custom team accepted")
		return
	print("new league: oversized schedule limits ok")

## the simulated clock is derived from the interval the event was produced in
## (one interval per simulated minute, the three regulation periods split the
## interval count evenly): no fabricated sequence, no premature 00:00, minute
## resolution. A simulated game's summary goals carry these timestamps.
func _nl_sim_clock() -> void:
	if League._sim_clock(0, 60, 1) != [0, 0] or League._sim_clock(19, 60, 1) != [19, 0] \
			or League._sim_clock(20, 60, 2) != [0, 0] or League._sim_clock(25, 60, 2) != [5, 0] \
			or League._sim_clock(40, 60, 3) != [0, 0] or League._sim_clock(59, 60, 3) != [19, 0]:
		fail("sim clock intervals: %s" % str([League._sim_clock(0, 60, 1), League._sim_clock(19, 60, 1),
			League._sim_clock(20, 60, 2), League._sim_clock(25, 60, 2), League._sim_clock(40, 60, 3),
			League._sim_clock(59, 60, 3)]))
		return
	# a 30-interval legacy block (10-minute periods) still maps its own clock
	if League._sim_clock(10, 30, 2) != [0, 0] or League._sim_clock(14, 30, 2) != [4, 0]:
		fail("sim clock 10-minute periods: %s" % str(League._sim_clock(14, 30, 2)))
		return
	print("new league: simulated clock from intervals ok")

## a stored fixture's summary is resolved against the fixture's own teams: the
## goal log and the per-fixture roster name only players who actually played
## that game (a Calgary goal never shows as Boston's, a Boston-Anaheim page
## never lists Buffalo). Also the fast simulation keeps a real summary even for
## a 0-0 game with no penalties.
func _nl_fixture_identity() -> void:
	var src := LeagueScreens.sources(false)
	var flags := (0x7bff & ~0xc00 & ~MatchSettings.PERIOD_EXT) | MatchSettings.period_flags(0) | 0x200
	League.delete("NLID")
	var l := League.assemble_league("NLID", src, [2], true, Session.save_block(),
		flags, false, MatchSettings.CAM_CLOSE, true, [0, 1, 2, 3], League.pinfo_create([2]),
		{"conf": 1, "div": 1, "cgames": 1, "dgames": 1})
	var fx := [[0, 1], [0, 2], [2, 3], [1, 3], [1, 2], [0, 3]]
	for i in fx.size():
		l.set_game(i, PackedByteArray([10, 1 + i, fx[i][0], fx[i][1], 0xff, 0xff]))
	l.set_games_played(0)
	# fixture 2 is team2 (home) vs team3 (away): a home goal (side 0), an away
	# goal (side 1) and an away penalty, each with a genuine participant record
	var recs := [
		PackedByteArray([1, 0, 3, 5, 0xff, 0, 1, 12, 30, 0, 0]),
		PackedByteArray([1, 1, 7, 0xff, 0xff, 0, 2, 5, 0, 0, 0]),
		PackedByteArray([2, 1, 9, 4, 2, 1, 10, 0, 0, 0, 0]),
		PackedByteArray([4, 1, 8, 1, 5, 0, 0, 0, 0, 0, 0]),
		PackedByteArray([4, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0])]
	var data := PackedByteArray([0, 10, 3, 2, 3, 0, 0, 0, 0, 0, 0])
	for r: PackedByteArray in recs:
		data.append_array(r)
	data[5] = (recs.size() + 1) & 0xff
	l.store_custom_summary(2, data)
	# the fixture's per-game statistics snapshot (the same fixture's team lines)
	var hs := League._blank_snapshot()
	hs["goals"] = 1
	hs["shots"] = 8
	hs["ext"] = true
	hs["known"] = League.FSTAT_KEYS
	hs["skaters"] = [{"slot": 3, "g": 1, "a": 0, "pim": 0, "ppg": 0, "shg": 0, "sog": 3},
		{"slot": 5, "g": 0, "a": 1, "pim": 0, "ppg": 0, "shg": 0, "sog": 1}]
	hs["goalies"] = [{"slot": 25, "min": 60, "sa": 6, "ga": 0}]
	var aws := League._blank_snapshot()
	aws["goals"] = 1
	aws["shots"] = 7
	aws["ext"] = true
	aws["known"] = League.FSTAT_KEYS
	aws["skaters"] = [{"slot": 7, "g": 1, "a": 0, "pim": 0, "ppg": 0, "shg": 0, "sog": 4},
		{"slot": 9, "g": 0, "a": 0, "pim": 2, "ppg": 0, "shg": 0, "sog": 0}]
	aws["goalies"] = [{"slot": 25, "min": 60, "sa": 8, "ga": 1}]
	l.store_fixture_stats(2, hs, aws)
	var feh := FrontEnd.new()
	var lsh := LeagueScreens.new(feh)
	var text := "\n".join(lsh.hub._game_detail_rows(l, 2, data))
	var t0 := lsh.hub._lg_team_abbrev(l, 0)
	var t1 := lsh.hub._lg_team_abbrev(l, 1)
	var t2 := lsh.hub._lg_team_abbrev(l, 2)
	var t3 := lsh.hub._lg_team_abbrev(l, 3)
	var n3 := Database.cstring(l.file("KEY"), l.key_of(2, 3) + 0x13, 16)
	var n7 := Database.cstring(l.file("KEY"), l.key_of(3, 7) + 0x13, 16)
	feh.free()
	var goal_lines := 0
	var got_home := false
	var got_away := false
	for row in text.split("\n"):
		var line := str(row)
		if not line.contains("Goal"):
			continue
		goal_lines += 1
		if line.contains(t2) and line.contains(n3):
			got_home = true
		if line.contains(t3) and line.contains(n7):
			got_away = true
		if line.contains(t0) or line.contains(t1):
			fail("fixture identity: log names a team that did not play\n%s" % text)
			League.delete("NLID")
			return
	if goal_lines != 2 or not got_home or not got_away:
		fail("fixture identity: goals not on their own teams\n%s" % text)
		League.delete("NLID")
		return
	# the per-fixture rosters carry the fixture's own players and lines
	var home := l.custom_fixture_team(2, 0)
	var away := l.custom_fixture_team(2, 1)
	if home.info == null or away.info == null \
			or home.info.index != 2 or away.info.index != 3 \
			or int(home.player_stats[3][Team.ST_GOALS]) != 1 \
			or int(away.player_stats[7][Team.ST_GOALS]) != 1 \
			or int(away.player_stats[9][Team.ST_PIM]) != 2 \
			or int(away.player_stats[9][Team.ST_GOALS]) != 0:
		fail("fixture identity: roster lines wrong home=%s away=%s" % [str(home.player_stats), str(away.player_stats)])
		League.delete("NLID")
		return
	# a fixture that never happened reads nothing from another fixture
	var none := l.custom_fixture_team(0, 0)
	if int(none.player_stats[3][Team.ST_GOALS]) != 0:
		fail("fixture identity: unplayed fixture gained another's stats")
		League.delete("NLID")
		return
	# a 0-0 simulated game with no penalties still stores a genuine summary:
	# the per-period shots records are real even though the goal log is empty
	var empt := League._sim_summary(PackedByteArray([10, 3, 2, 3]),
		[2, 3], [], [{1: 4}, {1: 5, 2: 6}], [0, 1])
	if empt.is_empty() or empt.decode_u16(5) <= 1:
		fail("fixture identity: 0-0 summary not stored")
		League.delete("NLID")
		return
	for rr: PackedByteArray in Sim.summary_records(empt):
		if rr.size() >= 1 and rr[0] == 1:
			fail("fixture identity: 0-0 summary invented a goal")
			League.delete("NLID")
			return
	if not l.store_custom_summary(5, empt) or l.custom_game_summary(5).is_empty():
		fail("fixture identity: 0-0 summary not persisted")
		League.delete("NLID")
		return
	print("new league: fixture identity and 0-0 summaries ok")
	League.delete("NLID")

## generated schedules interleave opponents: every team and pair count is
## unchanged, the four-team/four-games case meets each opponent before any
## repeat, and same-opponent runs are materially reduced (never a grouped list)
func _nl_sched_interleave() -> void:
	var g := LeagueSchedule.generate_schedule([0, 1, 2, 3], 1, 1, 4, 4)
	if not bool(g["ok"]):
		fail("interleave gen failed")
		return
	var fx: Array = g["fixtures"]
	if fx.size() != 24:
		fail("interleave fixture count %d" % fx.size())
		return
	var seq := {"0": [], "1": [], "2": [], "3": []}
	var games := {}
	var pairs := {}
	for f in fx:
		var h := int((f as Dictionary)["home"])
		var a := int((f as Dictionary)["away"])
		(seq[str(h)] as Array).append(a)
		(seq[str(a)] as Array).append(h)
		games[h] = int(games.get(h, 0)) + 1
		games[a] = int(games.get(a, 0)) + 1
		var pk := "%d,%d" % [mini(h, a), maxi(h, a)]
		pairs[pk] = int(pairs.get(pk, 0)) + 1
	for t in 4:
		if int(games.get(t, 0)) != 12:
			fail("interleave team %d plays %d" % [t, int(games.get(t, 0))])
			return
	for pk in pairs:
		if int(pairs[pk]) != 4:
			fail("interleave pair %s count %d" % [pk, int(pairs[pk])])
			return
	var runs := 0
	for t in 4:
		var s: Array = seq[str(t)]
		if s.size() != 12 or s[0] == s[1] or s[1] == s[2] or s[0] == s[2]:
			fail("interleave early repeat for team %d: %s" % [t, str(s)])
			return
		for i in range(1, s.size()):
			if s[i] == s[i - 1]:
				runs += 1
	if runs > 4:
		fail("interleave same-opponent runs too high %d" % runs)
		return
	# a larger uneven configuration keeps exact counts and still interleaves
	if _sched_check([0, 1, 2, 3, 4, 5], 2, 2, 2, 2, 1) != "":
		fail("interleave larger counts: %s" % _sched_check([0, 1, 2, 3, 4, 5], 2, 2, 2, 2, 1))
		return
	var g2 := LeagueSchedule.generate_schedule([0, 1, 2, 3, 4, 5], 2, 2, 2, 2, {}, 1)
	var seq2 := {}
	for f2 in (g2["fixtures"] as Array):
		var h2 := int((f2 as Dictionary)["home"])
		var a2 := int((f2 as Dictionary)["away"])
		seq2[h2] = (seq2.get(h2, []) as Array) + [a2]
		seq2[a2] = (seq2.get(a2, []) as Array) + [h2]
	var total_adj := 0
	for t2 in seq2:
		var s2: Array = seq2[t2]
		for i in range(1, s2.size()):
			if s2[i] == s2[i - 1]:
				total_adj += 1
	if total_adj > seq2.size() * 2:
		fail("uneven interleave still grouped %d adjacents" % total_adj)
		return
	print("new league: schedule opponent interleaving ok")
