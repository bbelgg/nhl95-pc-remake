extends "res://tests/TestSuite.gd"
## LeagueDataTests: what a league and a saved game keep on the disk, and the ways a played game gets
## into the league: safe writing, the goalies' records, replacing, resuming, one record_match.

const SafeFile := preload("res://loaders/SafeFile.gd")
const DIR := "user://safefiletest"

func _text(path: String) -> String:
	return FileAccess.get_file_as_string(path) if FileAccess.file_exists(path) else "-"

func _bytes(s: String) -> PackedByteArray:
	return s.to_utf8_buffer()

## one file and a set of files: whole or as before, also after an interruption at any point
func safe_file_tests() -> void:
	League._remove_tree(DIR)
	DirAccess.make_dir_recursive_absolute(DIR)
	var a := DIR.path_join("A.DB")
	if not SafeFile.write(a, _bytes("one")) or not SafeFile.write(a, _bytes("two")) or _text(a) != "two" \
			or FileAccess.file_exists(a + SafeFile.TMP):
		fail("safe file: write")
	if SafeFile.write(DIR.path_join("missing/A.DB"), _bytes("x")):
		fail("safe file: a write into no directory succeeded")
	# a file that cannot be staged (a directory has its name) leaves the whole set as it was
	DirAccess.make_dir_recursive_absolute(DIR.path_join("B.DB" + SafeFile.TMP))
	if SafeFile.write_set(DIR, {"A.DB": _bytes("three"), "B.DB": _bytes("b")}) or _text(a) != "two" \
			or FileAccess.file_exists(DIR.path_join(SafeFile.JOURNAL)):
		fail("safe file: a set that could not be written changed something")
	DirAccess.remove_absolute(DIR.path_join("B.DB" + SafeFile.TMP))
	if not SafeFile.write_set(DIR, {"A.DB": _bytes("three"), "SUB/C.DB": _bytes("c")}) or _text(a) != "three" \
			or _text(DIR.path_join("SUB/C.DB")) != "c":
		fail("safe file: write_set")
	# interrupted before the journal: the staged files are dropped
	SafeFile._stage(a + SafeFile.TMP, _bytes("four"))
	SafeFile._stage(DIR.path_join("SUB/C.DB") + SafeFile.TMP, _bytes("d"))
	if not SafeFile.recover(DIR) or _text(a) != "three" or _text(DIR.path_join("SUB/C.DB")) != "c" \
			or FileAccess.file_exists(a + SafeFile.TMP) or FileAccess.file_exists(DIR.path_join("SUB/C.DB") + SafeFile.TMP):
		fail("safe file: interrupted before the journal")
	# after it, with one of them renamed already: the change is finished
	SafeFile._stage(DIR.path_join("SUB/C.DB") + SafeFile.TMP, _bytes("d"))
	SafeFile.write(a, _bytes("four"))
	SafeFile.write(DIR.path_join(SafeFile.JOURNAL), _bytes("A.DB\nSUB/C.DB"))
	if not SafeFile.recover(DIR) or _text(a) != "four" or _text(DIR.path_join("SUB/C.DB")) != "d" \
			or FileAccess.file_exists(DIR.path_join(SafeFile.JOURNAL)):
		fail("safe file: interrupted after the journal")
	League._remove_tree(DIR)
	print("safe file: whole or as before, interruptions finished or dropped")

func _league(name: String, src: Dictionary, teams := [0, 1, 2, 3], human := 3) -> League:
	League.delete(name)
	return League.assemble_league(name, src, [human], true, Session.save_block(),
		(0x7bff & ~0xc00 & ~MatchSettings.PERIOD_EXT) | MatchSettings.period_flags(0) | 0x200, false,
		MatchSettings.CAM_CLOSE, true, teams, League.pinfo_create([human]), {"conf": 1, "div": 1, "cgames": 1, "dgames": 1}, {}, 2)

func _original() -> Dictionary:
	return RosterSets.league_sources(RosterSets.LEAGUE_ORIGINAL, false)

## the smallest room of a goalie's record in the databases of a league
func _goalie_room(files: Dictionary, name: String) -> int:
	var key: PackedByteArray = files["KEY"]
	var starts := {}
	for k in range(0, key.size() - RosterSets.RI.KEY_RECORD + 1, RosterSets.RI.KEY_RECORD):
		var at := key.decode_s32(k + RosterSets.STAT_FIELDS[name])
		if at >= 0:
			starts[at] = starts.get(at, false) or key[k + 2] == 0x47
	var order := starts.keys()
	order.sort()
	order.append((files[name] as PackedByteArray).size())
	var least := 1 << 30
	for i in order.size() - 1:
		if starts[order[i]]:
			least = mini(least, order[i + 1] - order[i])
	return least

## a mixed league takes teams of all five sets, and none without its set; every goalie of every
## league has room for the stars at the end of his record
func league_sources_tests() -> void:
	var sets := [RosterSets.ORIGINAL, SM_LIIGA, SM_LIIGA_2627, NHL_26_27, INTERNATIONAL_2627]
	var league_sets := [RosterSets.LEAGUE_ORIGINAL, LEAGUE_SM_LIIGA, LEAGUE_SM_LIIGA_2627,
		LEAGUE_NHL2627, LEAGUE_INTL2627]
	var listed := RosterSets.mixed_team_entries()
	var map := {}
	for i in sets.size():
		var own := RosterSets.league_sources(league_sets[i], false)
		var want := Database.open(own["TEAMS"], own["KEY"], own["ATT"]).load_team(1)
		var m := RosterSets.mixed_league_sources({0: {"set": sets[i], "src": 1}}, false)
		var got := Database.open(m["TEAMS"], m["KEY"], m["ATT"]).load_team(0) if not m.is_empty() else null
		if got == null or m["RSET"][0] != 1 or got.abbrev != want.abbrev or got.player(0).last != want.player(0).last:
			fail("mixed league: the team of set %d" % sets[i])
		if not listed.any(func(e): return int(e["set"]) == sets[i]):
			fail("mixed league: set %d is not offered" % sets[i])
		for n in ["CAREER", "SEASON"]:
			if _goalie_room(own, n) < RosterSets.GOALIE_RECORD:
				fail("set %d: a goalie's %s record is %x long" % [sets[i], n, _goalie_room(own, n)])
		map[i] = {"set": sets[i], "src": 1}
	var all := RosterSets.mixed_league_sources(map, false)
	for n in ["CAREER", "SEASON"]:
		if _goalie_room(all, n) < RosterSets.GOALIE_RECORD:
			fail("mixed league: a goalie's %s record is %x long" % [n, _goalie_room(all, n)])
	if not RosterSets.mixed_league_sources({0: {"set": NHL_26_27, "src": 99}}, false).is_empty():
		fail("mixed league: a team that is not there was made")
	print("league sources: five sets, goalies with their whole records")

## an older league is mended when it is opened: goalies apart, a star back from the next player only
## when it is certain, the goals of the team from its results; a broken one is not opened at all
func league_open_tests() -> void:
	var src := RosterSets.mixed_league_sources({0: {"set": SM_LIIGA, "src": 1}, 1: {"set": SM_LIIGA, "src": 2},
		2: {"set": 0, "src": 3}, 3: {"set": 0, "src": 4}}, false)
	var l := _league("LDOPEN", src)
	# as an older version left it: the goalies of team 0 a skater's distance apart
	var key: PackedByteArray = l.files["KEY"]
	var season: PackedByteArray = l.files["SEASON"]
	var goalies := [l.key_of(0, 25), l.key_of(0, 26)]
	var skater := l.key_of(0, 0)
	var at := season.size()
	season.resize(at + 0x2f * 3)
	for i in 3:
		key.encode_s32([goalies[0], skater, goalies[1]][i] + 0x2c, at + i * 0x2f)
	# the skater: 5 games, 2 + 3 points, and two first stars and a third star of the goalie before him
	for f in [[0, 5], [2, 2], [4, 3], [6, 5]]:
		season.encode_u16(at + 0x2f + f[0], f[1])
	season[at + 0x2f + 1] = 2
	season[at + 0x2f + 5] = 1
	season[at] = 9
	l.save()
	var o := League.open("LDOPEN")
	if o == null:
		fail("league repair: not opened")
		return
	var k2: PackedByteArray = o.file("KEY")
	var s2: PackedByteArray = o.file("SEASON")
	var g := k2.decode_s32(goalies[0] + 0x2c)
	var s := k2.decode_s32(skater + 0x2c)
	if _goalie_room(o.files, "SEASON") < 0x36 or s2[g] != 9:
		fail("league repair: the records")
	if [s2.decode_u16(s), s2.decode_u16(s + 2), s2.decode_u16(s + 4), s2.decode_u16(s + 6)] != [5, 2, 3, 5]:
		fail("league repair: the skater %s" % str(s2.slice(s, s + 8)))
	if [s2.decode_u16(g + 0x30), s2.decode_u16(g + 0x32), s2.decode_u16(g + 0x34)] != [2, 0, 1]:
		fail("league repair: the stars %s" % str(s2.slice(g + 0x30, g + 0x36)))
	# points that do not agree: only the games, which cannot be 256, are put right
	season[at + 0x2f + 6] = 77
	l.save()
	o = League.open("LDOPEN")
	s2 = o.file("SEASON")
	s = o.file("KEY").decode_s32(skater + 0x2c)
	if s2.decode_u16(s) != 5 or s2.decode_u16(s + 4) != 3 + 256:
		fail("league repair: an uncertain star was taken back")
	# opened again it is the same
	o.save()
	var again := League.open("LDOPEN")
	if again.files["SEASON"] != o.files["SEASON"] or again.files["KEY"] != o.files["KEY"]:
		fail("league repair: not the same the second time")
	# cut short: not opened, and still there
	for n: String in ["TEAMS", "KEY", "SEASON"]:
		var path := o.dir.path_join(n + ".DB")
		var whole := FileAccess.get_file_as_bytes(path)
		SafeFile.write(path, whole.slice(0, whole.size() / 3))
		if League.open("LDOPEN") != null:
			fail("league with a cut %s.DB was opened" % n)
		SafeFile.write(path, whole)
	if League.open("LDOPEN") == null:
		fail("the league did not open again")
	League.delete("LDOPEN")
	print("league open: goalies apart, certain stars back, broken files refused")

## a simulated game with an injured player counts its goals for both teams, and an older league that
## lacks them is put right
func simulated_goals_tests() -> void:
	var l := _league("LDGOALS", _original())
	l.save()
	var r := l.game(0)
	var man := l.key_of(r[2], 2)
	l.league_state()["injuries"].append({"id": 1, "player": man, "team": int(r[2]), "slot": 2, "name": "x", "reason": "t",
		"fixture": -1, "game_no": 0, "opponent": -1, "period": 0, "for_game": false, "initial": 5, "remaining": 5, "active": true})
	l.save_league_state()
	League.srand(0)          # with periods of 30 seconds nearly half of the games have no goals; this one has
	l.sim_game(0, l.file("CAREER"))
	r = l.game(0)
	var goals := func(of: League) -> Array:
		var t: PackedByteArray = of.file("TEAMS")
		return [t.decode_u16(of.team_rec(r[2]) + 0x2c), t.decode_u16(of.team_rec(r[2]) + 0x2e),
			t.decode_u16(of.team_rec(r[3]) + 0x2c), t.decode_u16(of.team_rec(r[3]) + 0x2e)]
	var want := [int(r[4]), int(r[5]), int(r[5]), int(r[4])]
	if want == [0, 0, 0, 0] or goals.call(l) != want:
		fail("simulated goals %s, the score %s" % [goals.call(l), want])
	for side in 2:
		(l.files["TEAMS"] as PackedByteArray).encode_u16(l.team_rec(r[2 + side]) + 0x2c, 0)
	l.save()
	var o := League.open("LDGOALS")
	if goals.call(o) != want:
		fail("simulated goals of an older league %s" % str(goals.call(o)))
	League.delete("LDGOALS")
	print("simulated games: the goals of a team with an injured player")

## a play-off game ends also where nobody can score: teams without players, and goalies whom no shot passes
func simulated_overtime_tests() -> void:
	for nobody in [true, false]:
		League.delete("LDOVER")
		League.srand(1)
		var l := League.assemble_league("LDOVER", _original(), [], true, Session.save_block(), Session.option_flags, false, MatchSettings.CAM_CLOSE,
			true, range(4), League.pinfo_create([]), {"conf": 1, "div": 1, "cgames": 1, "dgames": 1}, {}, 4)
		var teams: PackedByteArray = l.file("TEAMS").duplicate()
		var career: PackedByteArray = l.file("CAREER").duplicate()
		for t in 4:
			for r in 28:
				var at := l.key_i32(l.key_of(t, r), 0x28)
				if nobody:
					teams.encode_s32(l.team_rec(t) + 0x4c + r * 4, -1)
				for field: int in ([0xe, 0xc] if r >= 25 else [2, 0xc]) if at >= 0 and not nobody else []:       # goals (against), penalties
					career.encode_u16(at + field, 0)
		l.files["TEAMS"] = teams
		l.files["CAREER"] = career
		l.simulate_rest()
		if not l.playoffs_started():
			l.advance_to_playoffs()
		l.custom_playoff_advance(-1)
		var finished := range(l.season_games(), l.all_games()).filter(func(i: int) -> bool: return League.played(l.game(i)))
		if not l.custom_season_over() or finished.is_empty() or finished.any(func(i: int) -> bool: return l.game(i)[4] == l.game(i)[5]):
			fail("simulated overtime: over %s, %d play-off games" % [l.custom_season_over(), finished.size()])
	League.delete("LDOVER")
	print("simulated play-off games: they end whoever plays")

## the roster sets without last year's statistics: their simulated games have goals, shots and penalties
## like those of NHL 94-95, the better players and goalies do better, and the play-offs end
func simulated_ratings_tests() -> void:
	var sets := {RosterSets.LEAGUE_ORIGINAL: 26, LEAGUE_SM_LIIGA: 12, LEAGUE_SM_LIIGA_2627: 16,
		LEAGUE_NHL2627: 26, LEAGUE_INTL2627: 6}
	var own: Array = []                        # NHL 94-95: goals, shots and penalty minutes in a game
	for which: int in sets:
		var teams := range(sets[which])
		# six teams play only 30 games in two rounds: too few to tell the better players from luck
		var rounds := 8 if teams.size() < 10 else 2
		League.delete("LDRATE")
		League.srand(12345)
		var l := League.assemble_league("LDRATE", RosterSets.league_sources(which, false), [], true, Session.save_block(),
			(0x7bff & ~0xc00 & ~MatchSettings.PERIOD_EXT) | MatchSettings.period_flags(6), false, MatchSettings.CAM_CLOSE,
			true, teams, League.pinfo_create([]), {"conf": 1, "div": 1, "cgames": rounds, "dgames": rounds}, {}, 4)
		var before := l.file("CAREER").duplicate()
		l.simulate_rest()
		var n := l.custom_game_count()
		var sum := [0.0, 0.0, 0.0, 0]          # goals, shots, penalty minutes, games without a goal
		for i in n:
			var r := l.game(i)
			sum[0] += r[4] + r[5]
			sum[3] += 1 if r[4] + r[5] == 0 else 0
		var season := l.file("SEASON")
		var men: Array = []                    # [offensive awareness, points] of the forwards
		for t: int in teams:
			for s in 25:
				var k := l.key_of(t, s)
				var at := l.key_i32(k, 0x2c)
				if k < 0 or season.decode_u16(at) == 0:
					continue
				sum[1] += season.decode_u16(at + 0xe)
				sum[2] += season.decode_u16(at + 0xc)
				if l.file("KEY")[k + 2] != 0x44:
					men.append([l.file("ATT")[l.key_i32(k, 0x24) + 10], season.decode_u16(at + 6)])
		men.sort_custom(func(a, b): return a[0] > b[0])
		var third := men.size() / 3
		var points := func(of: Array) -> int: return of.reduce(func(x, m): return x + m[1], 0)
		var best: int = points.call(men.slice(0, third))
		var worst: int = points.call(men.slice(men.size() - third))
		var each := [sum[0] / n, sum[1] / n, sum[2] / n]
		if which == RosterSets.LEAGUE_ORIGINAL:
			own = each
			if l.sim_career() != before:
				fail("simulated ratings: NHL 94-95 has statistics of its own")
		print("simulated games of league %d: %d, goals %.1f, shots %.1f, penalty minutes %.1f, 0-0 %d; best third %d points, last %d" % [
			which, n, each[0], each[1], each[2], sum[3], best, worst])
		if absf(each[0] / own[0] - 1.0) > 0.3 or absf(each[1] / own[1] - 1.0) > 0.2 or absf(each[2] / own[2] - 1.0) > 0.6 \
				or sum[3] > n / 20 or best < worst * 3 / 2:
			fail("simulated ratings of set %d" % which)
		if not l.playoffs_started():
			l.advance_to_playoffs()
		l.custom_playoff_advance(-1)
		if not l.custom_season_over():
			fail("simulated ratings of set %d: the play-offs did not end" % which)
		if l.file("CAREER") != before:
			fail("simulated ratings of set %d: made-up statistics in the league" % which)
	League.delete("LDRATE")

## a save that fails says so and loses nothing; a new league takes the place of an old one only whole
func league_save_tests() -> void:
	var l := _league("LDSAVE", _original())
	if not l.save_new() or League.open("LDSAVE") == null:
		fail("league save: a new league")
	l.sim_game(0, l.file("CAREER"))
	var summary := l.custom_game_summary(0)
	var block := l.dir.path_join("KEY.DB" + SafeFile.TMP)
	DirAccess.make_dir_recursive_absolute(block)
	if l.save() or not l.unsaved or League.played(League.open("LDSAVE").game(0)):
		fail("league save: a failed one")
	if summary.is_empty() or l.custom_game_summary(0) != summary:
		fail("league save: the summary is lost before it is saved")
	DirAccess.remove_absolute(block)
	if not l.save() or l.unsaved:
		fail("league save: the next one")
	var o := League.open("LDSAVE")
	if not League.played(o.game(0)) or o.custom_game_summary(0) != summary or o.custom_fixture_stats(0).is_empty():
		fail("league save: what the next one wrote")
	# replacing
	var n := _league_again("LDSAVE")
	if not League.played(League.open("LDSAVE").game(0)):
		fail("league replace: the old league went before the new one was saved")
	if not n.save_new() or League.played(League.open("LDSAVE").game(0)) or not League.open("LDSAVE").custom_game_summary(0).is_empty():
		fail("league replace: the new league")
	# the browser closed between the two renames: the old league is back
	DirAccess.rename_absolute(l.dir, l.dir + League.OLD)
	if not "LDSAVE" in League.list_leagues() or DirAccess.dir_exists_absolute(l.dir + League.OLD):
		fail("league replace: interrupted")
	League.delete("LDSAVE")
	print("league save: failures told, nothing lost, replaced when whole")

func _league_again(name: String) -> League:
	return League.assemble_league(name, _original(), [3], true, Session.save_block(), 0x7bff, false, MatchSettings.CAM_CLOSE,
		true, [0, 1, 2, 3], League.pinfo_create([3]), {"conf": 1, "div": 1, "cgames": 1, "dgames": 1}, {}, 2)

## a league in its final, team 3 in it, and a game of it played to the end: [league, index, sim]
func _final(name: String) -> Array:
	var l := _league(name, _original())
	for i in l.custom_game_count():
		var r := l.game(i)
		for side in 2:
			if r[2 + side] == 3:
				r[4 + side] = 5
				r[5 - side] = 0
		if r[4] == 0xff:
			r[4] = 2
			r[5] = 1
		l.set_game(i, r)
		var t: PackedByteArray = l.files["TEAMS"]
		for side in 2:
			t[l.team_rec(r[2 + side]) + 0x28] += 1
			t[l.team_rec(r[2 + side]) + (0x29 if r[4 + side] > r[5 - side] else 0x2a)] += 1
	l.season_over = l.custom_season_over()
	if l.season_over or not l.advance_to_playoffs():
		fail("final: %s" % ("the season was over before it" if l.season_over else "no playoffs"))
		return []
	var idx := l.custom_playoff_next_for(3)
	var db := Database.open(l.file("TEAMS"), l.file("KEY"), l.file("ATT"))
	var sim := _nl_finished_sim(l, db, idx) if idx >= 0 else null
	if sim == null:
		fail("final: no game")
		return []
	sim.teams[0].goals = 4
	sim.teams[1].goals = 1
	return [l, idx, sim]

## a play-off game leaves what a season game does (a summary, both teams' statistics, the injuries),
## wins its series, and is recorded once, whoever asks
func record_match_tests() -> void:
	var f := _final("LDFINAL")
	if f.is_empty():
		return
	var l: League = f[0]
	var idx: int = f[1]
	var sim: Sim = f[2]
	var gp := l.custom_standings().map(func(e): return [e["team"], e["gp"], e["p"]])
	var hurt := l.key_of(l.game(idx)[2], 4)
	l.league_state()["injuries"].append({"id": 1, "player": hurt, "team": int(l.game(idx)[2]), "slot": 4, "name": "x", "reason": "t",
		"fixture": -1, "game_no": 0, "opponent": -1, "period": 0, "for_game": false, "initial": 2, "remaining": 2, "active": true})
	if l.record_match(idx, 0, sim, 3) or l.record_match(-1, 1, sim, 3) or not l.record_match(idx, 1, sim, 3) or l.record_match(idx, 1, sim, 3):
		fail("record_match: how often")
	if l.custom_game_summary(idx).is_empty() or l.custom_fixture_stats(idx).is_empty():
		fail("record_match: no summary or statistics of a playoff game")
	if int(l.injury_of(hurt).get("remaining", 0)) != 1:
		fail("record_match: the injury was not counted down in the playoffs")
	if l.custom_standings().map(func(e): return [e["team"], e["gp"], e["p"]]) != gp:
		fail("record_match: a playoff game changed the standings")
	# to the end of the series: over then, and not before
	var n := 1
	while not l.season_over and n < 8:
		var i := l.custom_playoff_next_for(3)
		if i < 0:
			break
		var home_wins := l.game(i)[2] == l.game(idx)[2]
		var cup: bool = _wins_cup(l, i, sim, 4 if home_wins else 1, 1 if home_wins else 4)
		if cup != (n == l.custom_series_length() / 2):
			fail("record_match: game %d of the final %s the Cup" % [n + 1, "gives" if cup else "does not give"])
		sim.teams[0].goals = 4 if home_wins else 1
		sim.teams[1].goals = 1 if home_wins else 4
		l.record_match(i, 1, sim, 3)
		n += 1
	if not l.season_over or l.custom_playoff_champion() != l.game(idx)[2] or n != l.custom_series_length() / 2 + 1:
		fail("record_match: the final after %d games, champion %d" % [n, l.custom_playoff_champion()])
	League.delete("LDFINAL")
	print("record_match: a playoff game leaves what a season game does")

## would this score in game `index` win the Stanley Cup (what the match is told, FrontEnd._cup_series)
func _wins_cup(l: League, index: int, sim: Sim, home: int, away: int) -> bool:
	var was := [Session.league, Session.mode, Session.game_number]
	Session.league = l
	Session.mode = 2
	Session.game_number = index
	var fe := QuickFront.new()
	sim.cup_series = fe._cup_series()
	fe.free()
	Session.league = was[0]
	Session.mode = was[1]
	Session.game_number = was[2]
	return Ceremonies.game_over_check(sim, home, away)

## a front end whose matches end at once, as `result` says
class QuickFront extends FrontEnd:
	var result := 0
	var sim: Sim = null
	var played := []           # what play_game was asked for
	func _ready() -> void:
		scr = Screen8.new()
		add_child(scr)
		ui = Ui.new()
		add_child(ui)
		ui.active = true
	func play_game(db_override: Database = null, restore: Dictionary = {}, opts: Dictionary = {}) -> int:
		played.append({"db": db_override, "restore": restore, "opts": opts, "match": MatchSettings.snapshot(),
			"flags": Session.option_flags, "injured": _league_injured()})
		last_sim = sim if League.match_completed(result, sim) else null
		return result

func _front() -> QuickFront:
	var fe := QuickFront.new()
	var gf: Node = load("res://autoload/GameFiles.gd").new()
	gf.use_data = false
	gf.set_game_dir(OS.get_environment("NHL_GAME_DIR") if OS.get_environment("NHL_GAME_DIR") != "" else gf.repository_game_dir(), false)
	fe.font_main = Vfn.parse(gf.read("s1.vfn"))
	gf.free()
	root.add_child(fe)
	fe.games = GameScreens.new(fe)
	fe.stats = StatsScreens.new(fe)
	fe.leagues = LeagueScreens.new(fe)
	fe.loop_player = AudioStreamPlayer.new()
	fe.add_child(fe.loop_player)
	return fe

func _drive(fe: FrontEnd, keys: Array, body: Callable, again := false) -> Variant:
	var out := []
	var run := func(): out.append(await body.call())
	run.call()
	for k in keys:
		for i in 4:
			await process_frame
		fe.ui.push_key(k)
	for i in 600:
		if not out.is_empty():
			break
		if i % 60 == 59 and again:
			fe.ui.push_key(keys.back())
		await process_frame
	return out[0] if not out.is_empty() else null

## a saved exhibition brings back its roster sets and settings and the player's own afterwards; its
## file goes when the game is finished, not before; one that cannot be read stays
func resume_exhibition_tests() -> void:
	async_ok = true
	async_deadline = Time.get_ticks_msec() + 60000
	var fe := _front()
	await process_frame
	var block := Session.save_block()
	var own := MatchSettings.snapshot()
	var E := MenuHub.ENTER
	var path := SaveGame.saves_dir().path_join("LDSAVED.NHL")
	Session.mode = 0
	Session.home_team = 1
	Session.away_team = 2
	MatchSettings.speed = 2
	MatchSettings.shot_power = 1
	var sim := Sim.new()
	var looks := {"set_home": SM_LIIGA, "set_away": RosterSets.ORIGINAL, "evo_home": true, "evo_away": false,
		"appearance_home": 1, "appearance_away": 2, "jersey_home": 1, "jersey_away": 0}
	SaveGame.write(path, GameScreens.saved_data(sim, looks))
	MatchSettings.speed = 0
	MatchSettings.shot_power = 0
	Session.home_team = 5
	var go := func(): return await fe.games.continue_exhibition("LDSAVED")
	await _drive(fe, [], go)
	var p: Dictionary = fe.played.back() if not fe.played.is_empty() else {}
	if p.is_empty() or p["match"]["speed"] != 2 or p["match"]["shot_power"] != 1:
		fail("resume: the settings of the saved game")
	elif not p["opts"].get("db_home") is Database or RosterSets.set_of_bytes(p["opts"]["db_home"].teams_db) != SM_LIIGA \
			or RosterSets.set_of_bytes(p["opts"]["db_away"].teams_db) != RosterSets.ORIGINAL or p["opts"]["jersey_home"] != 1:
		fail("resume: the teams of the saved game")
	if MatchSettings.speed != 0 or MatchSettings.shot_power != 0 or Session.home_team != 5:
		fail("resume: the player's own settings did not come back")
	if not FileAccess.file_exists(path):
		fail("resume: a game that was left lost its file")
	# (an older saved game: without the new entries, with the settings of the menu)
	var old := SaveGame.read(path)
	for n in ["version", "match", "opts"]:
		old.erase(n)
	SaveGame.write(path, old)
	fe.result = 1
	fe.sim = sim
	await _drive(fe, [], go)
	if fe.played.size() != 2 or fe.played[1]["opts"].has("db_home") or FileAccess.file_exists(path):
		fail("resume: an older saved game played to the end")
	for bad in [PackedByteArray([1, 2, 3]), SaveGame.MAGIC.to_ascii_buffer() + var_to_bytes(old.merged({"version": 99}))]:
		SafeFile.write(path, bad)
		await _drive(fe, [E], go)
		if fe.played.size() != 2 or FileAccess.get_file_as_bytes(path) != bad:
			fail("resume: a saved game that cannot be read")
	DirAccess.remove_absolute(path)
	MatchSettings.restore(own)
	Session.apply_block(block)
	fe.sheet.close()
	fe.free()
	print("saved exhibition: its own teams and settings, kept until it is finished")

## the hub: a play-off game cannot end tied; a game left half-way stays saved until it has its result;
## the league's settings and injuries are gone when the league is left
func resume_league_tests() -> void:
	async_ok = true
	async_deadline = Time.get_ticks_msec() + 90000
	var f := _final("LDHUB")
	if f.is_empty():
		return
	var l: League = f[0]
	var idx: int = f[1]
	var fe := _front()
	await process_frame
	var block := Session.save_block()
	var own := MatchSettings.snapshot()
	var E := MenuHub.ENTER
	var R := MenuHub.RIGHT
	Session.league = l
	Session.league_team = 3
	Session.mode = 2
	Session.option_flags |= 0x200
	var hub := fe.leagues.hub
	var play := func(): return await hub._hub_play_next(l, 3)
	await _drive(fe, [], play)
	if fe.played.size() != 1 or fe.played[0]["flags"] & 0x200 != 0:
		fail("league: a playoff game with the season's rule for ties")
	# left half-way
	var path := l.dir.path_join("GAME.SAV")
	Session.game_number = idx
	SaveGame.write(path, GameScreens.saved_data(f[2], LeagueScreens.team_looks(l, l.game(idx)[2], l.game(idx)[3])))
	await _drive(fe, [R, R, E], play)                 # Cancel
	if fe.played.size() != 1:
		fail("league: Cancel played the game")
	await _drive(fe, [E], play)                       # Continue it, and leave it again
	if fe.played.size() != 2 or fe.played[1]["flags"] & 0x200 or fe.played[1]["restore"].get("settings2", 2) & 2 or not FileAccess.file_exists(path) or League.played(l.game(idx)):
		fail("league: a continued game that was left")
	await _drive(fe, [R, E], func(): return await fe.leagues._continue_saved(l, 3))       # Not now
	if fe.played.size() != 2 or not FileAccess.file_exists(path):
		fail("league: Not now")
	fe.result = 2
	fe.sim = f[2]
	await _drive(fe, [E], func(): return await fe.leagues._continue_saved(l, 3))
	if not League.played(l.game(idx)) or l.custom_game_summary(idx).is_empty() or FileAccess.file_exists(path):
		fail("league: a continued playoff game played to the end")
	# the settings of the league are the league's
	fe.result = 0
	League.store_runtime(l, Session.option_flags, true, MatchSettings.CAM_CLOSE, 2, 2, 2, 1, 1, 0)
	Session.mode = 0
	MatchSettings.restore(own)
	Session.line_override = {0: PackedByteArray([1])}
	var before := MatchSettings.snapshot()
	Session.league = l
	await _drive(fe, [MenuHub.ESC], func(): return await hub.custom_hub(true), true)
	if MatchSettings.snapshot() != before or Session.mode != 0 or not Session.line_override.has(0):
		fail("league: its settings stayed on after it was left")
	if l.game_set[0x7a] != 2:
		fail("league: its settings are lost")
	Session.line_override = {}
	# an exhibition with the league still open: nothing of the league in it
	l.league_state()["injuries"].append({"id": 9, "player": l.key_of(3, 4), "team": 3, "slot": 4, "name": "x", "reason": "t",
		"fixture": -1, "game_no": 0, "opponent": -1, "period": 0, "for_game": false, "initial": 5, "remaining": 5, "active": true})
	Session.home_team = 3
	if not fe._league_injured().is_empty() or FrontEnd.game_league() != null:
		fail("league: its injuries in an exhibition")
	Session.mode = 2
	if fe._league_injured().get(0) != [4]:
		fail("league: its injuries in its own game")
	Session.league = null
	Session.mode = 0
	League.delete("LDHUB")
	MatchSettings.restore(own)
	Session.apply_block(block)
	fe.sheet.close()
	fe.free()
	print("league: resumed games, playoff rule and settings of its own")

## letters with marks are typed as the letters the fonts and the files have
func plain_letter_tests() -> void:
	var got := ""
	for c in "Pääkkönen Åström Éric Žižka 12":
		got += char(FrontEnd.plain_letter(c.unicode_at(0)))
	if got != "Paakkonen Astrom Eric Zizka 12":
		fail("typed letters: %s" % got)
	if FrontEnd.cstring_of(FrontEnd.entry_buffer(8, "Mörkö")) != "Morko":
		fail("typed letters: a text to edit")
	for k in [MenuHub.UP, MenuHub.ENTER, MenuHub.ESC, 8, 0x4700, 0x5300]:
		if FrontEnd.plain_letter(k) != k:
			fail("typed letters: the key %x" % k)
	print("typed letters: without their marks")
