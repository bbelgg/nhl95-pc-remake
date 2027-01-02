extends "res://tests/TestSuite.gd"
## Custom leagues of more than the original's 26 teams and 1092 games (League.places, League.season_games):
## made, saved, opened again in the middle and played to the champion; and the files of the original's size
## for every league that fits them.

const EIGHTY_FOUR := {"conf": 2, "div": 4, "cgames": 3, "dgames": 4, "xgames": 2}   # of 32 teams: 1344 games

static func _make(name: String, src: Dictionary, teams: Array, sched: Dictionary, playoff: int, humans: Array = []) -> League:
	League.delete(name)
	League.srand(4711)
	var pinfo := League.pinfo_create([], League.MAX_TEAMS)
	for t: int in humans:
		LeagueSetup.assign_user(pinfo, t, "P%d" % t, "")
	return League.assemble_league(name, src, humans, true, Session.save_block(),
		(0x7bff & ~0xc00 & ~MatchSettings.PERIOD_EXT) | MatchSettings.period_flags(0), false, MatchSettings.CAM_CLOSE, true, teams,
		pinfo, sched, {}, playoff)

static func _nhl32() -> Dictionary:
	return RosterSets.league_sources(LEAGUE_NHL2627, false)

## the chances of the simulation from the start (the order of the lines goes on from game to game)
static func _dice() -> void:
	League.srand(99)
	League.fwd_order = [[0, 1, 2, 3, 0, 1, 2, 0, 1, 0], [0, 1, 2, 3, 0, 1, 2, 0, 1, 0]]
	League.def_order = [[0, 1, 2], [0, 1, 2]]

static func _print_of(l: League) -> int:
	return hash([l.file("TEAMS"), l.file("SEASON"), l.file("SCHEDULE"), l.file("CAREER")])

## the games, wins, ties and goals of every team's record are those of the schedule
func _records_follow_games(l: League, what: String) -> void:
	var want := {}
	for t: int in l.custom_teams():
		want[t] = [0, 0, 0, 0, 0, 0]
	for i in l.custom_game_count():
		var r := l.game(i)
		if not League.played(r):
			continue
		for side in 2:
			var w: Array = want[r[2 + side]]
			var d: int = (r[4] - r[5]) * (1 if side == 0 else -1)
			w[0] += 1
			w[1 if d > 0 else (2 if d < 0 else 3)] += 1
			w[4] += r[4 + side]
			w[5] += r[5 - side]
	var teams := l.file("TEAMS")
	for t: int in want:
		var b := t * League.TEAM + 0x28
		var have := [teams[b], teams[b + 1], teams[b + 2], teams[b + 3], teams.decode_u16(b + 4), teams.decode_u16(b + 6)]
		if have != want[t]:
			fail("%s: team %d has %s, its games say %s" % [what, t, str(have), str(want[t])])
			return

## 32 teams of 84 games: a season of more games than the original's table, in parts is the one simulated
## at one go, and half-way the saved league is the one being played; then the play-offs after it
func big_league_season_tests() -> void:
	var all := range(32)
	var l := _make("BIGSEAS", _nhl32(), all, EIGHTY_FOUR, 16)
	if l.custom_game_count() != 1344 or l.season_games() != 1344 or l.places() != 32 or League.pinfo_places(l.pinfo) != 32 \
			or l.file("SCHEDULE").size() != 2 + (1344 + 105) * 6:
		fail("big league: made with %d games, %d places" % [l.custom_game_count(), l.places()])
		League.delete("BIGSEAS")
		return
	for i in 1344:
		var r := l.game(i)
		if r[0] < 1 or r[0] > 12 or r[1] < 1 or r[1] > 31:
			fail("big league: game %d is on %d/%d" % [i, r[0], r[1]])
			break
	l.save()
	l.league_state()                         # (read now: the other league saves its injuries in the same place)
	var whole := League.open("BIGSEAS")
	_dice()
	whole.simulate_rest()
	_records_follow_games(whole, "big league")
	var want := _print_of(whole)
	_dice()
	var hurt_seen := false
	for upto in range(100, 1344, 100):
		l.sim_cpu_before(upto)
		if upto == 700:
			var half := League.open("BIGSEAS")
			if half == null or _print_of(half) != _print_of(l) or half.next_open_fixture() != 700 or half.injured_keys() != l.injured_keys():
				fail("big league: opened half-way it is another league")
		var hurt := l.injured_keys()
		hurt_seen = hurt_seen or not hurt.is_empty()
		for t in 32:
			if l.injured_list(t) != range(28).filter(func(r): return l.is_injured(l.key_of(t, r))):
				fail("big league: the injured of team %d" % t)
				break
	l.simulate_rest()
	if _print_of(l) != want:
		fail("big league: the season in parts is another season")
	if not hurt_seen:
		fail("big league: nobody was hurt in a whole season")
	if not l.custom_complete() or l.playoffs_started() or l.hub_action(-1) != "advance" or l.games_played() != 1344:
		fail("big league: after the season %s" % l.hub_action(-1))
	if l.custom_standings().size() != 32 or l.custom_standings().any(func(e): return int(e["gp"]) != 84):
		fail("big league: the standings")
	# the play-offs stand after the season's last game and leave its records alone
	var season := l.custom_standings().map(func(e): return [e["team"], e["gp"], e["p"]])
	var last := l.game(1343)
	if not l.advance_to_playoffs():
		fail("big league: no play-offs")
	l = League.open("BIGSEAS")
	var first := l.game(1344)
	if first[2] != season[0][0] or first[3] != season[15][0] or l.original_number(1344) != 1092 or l.original_number(1343) != 1091:
		fail("big league: the first series %s" % str(first))
	l.custom_playoff_advance(-1)
	l = League.open("BIGSEAS")
	var champ := l.custom_playoff_champion()
	if champ < 0 or not l.season_over or not l.custom_season_over() or l.games_played() != l.all_games():
		fail("big league: champion %d" % champ)
	if l.game(1343) != last or l.custom_standings().map(func(e): return [e["team"], e["gp"], e["p"]]) != season:
		fail("big league: the play-offs changed the season")
	# what the announcer calls a game: only the final has a name
	if l.round_said(1344, 0, 1) != [0, 0] or l.round_said(1344 + l.final_series() * 7, 0, 1) != [3, 3]:
		fail("big league: the announcer's round")
	League.delete("BIGSEAS")
	print("big league: 32 teams, 1344 games to the champion ok")

## The files are longer only when they have to be, and one that is cut short is not opened
func big_league_size_tests() -> void:
	var one := {"conf": 1, "div": 1, "cgames": 1, "dgames": 1, "xgames": 1}
	# [teams, schedule, places, first play-off game]
	for c: Array in [[range(4), one, 26, 1092], [range(26), one, 26, 1092], [[0, 25], one, 26, 1092], [range(27), one, 27, 1092],
			[[3, 30], one, 31, 1092], [range(26), {"conf": 1, "div": 1, "cgames": 1, "dgames": 4, "xgames": 1}, 26, 1300],
			[range(32), EIGHTY_FOUR, 32, 1344]]:
		var l := _make("BIGSIZE", _nhl32(), c[0], c[1], 2, [c[0][-1]])
		var what := "league of %d teams" % c[0].size()
		if l.custom_teams() != c[0] or l.places() != c[2] or l.season_games() != c[3] or l.pinfo.size() != 0x20 + c[2] * League.PINFO_TEAM \
				or l.file("SCHEDULE").size() != 2 + (c[3] + 105) * 6:
			fail("%s: %d places, %d games before the play-offs" % [what, l.places(), l.season_games()])
		l.save()
		var back := League.open("BIGSIZE")
		if back == null or back.humans() != [c[0][-1]] or LeagueSetup.team_user(back.pinfo, c[0][-1]) != "P%d" % c[0][-1]:
			fail("%s: not opened as it was made" % what)
			continue
		if c[3] > 1092:
			l.files["SCHEDULE"].resize(2 + 1197 * 6)
			l.save()
			if League.open("BIGSIZE") != null:
				fail("%s: opened with half a schedule" % what)
	League.delete("BIGSIZE")
	# the original league keeps its own numbers whatever a CUSTOM file beside it says
	var o := League.new()
	o.files["CUSTOM"] = PackedByteArray([1, 40, 1, 1, 1, 1, 0xff, 0x0f])
	if o.places() != 26 or o.season_games() != 1092 or o.all_games() != 1197 or o.original_number(1092) != 1092:
		fail("original league: places %d, games %d" % [o.places(), o.season_games()])
	print("big league: file sizes ok")

## the most there can be: 64 teams out of four roster sets, each with its own players
func big_league_mixed_tests() -> void:
	var map := {}
	for s: Array in [[NHL_26_27, 32], [SM_LIIGA_2627, 17], [SM_LIIGA, 14], [INTERNATIONAL_2627, 1]]:
		for t in s[1]:
			map[map.size()] = {"set": s[0], "src": t}
	var src := RosterSets.mixed_league_sources(map, false)
	if src.is_empty():
		fail("mixed league of 64: sources")
		return
	var l := _make("BIGMIX", src, range(64), {"conf": 2, "div": 8, "cgames": 1, "dgames": 2, "xgames": 1}, 16)
	l.save()
	l = League.open("BIGMIX")
	if l == null or l.places() != 64 or l.custom_teams().size() != 64:
		fail("mixed league of 64: not opened")
		return
	var db := RosterSets.league_database(l)
	for t in 64:
		var info = db.load_team(t)
		var own = RosterSets.pack_database(map[t].set).load_team(map[t].src)
		var men := func(i) -> Array: return (i.skaters + i.goalies).filter(func(p): return p != null).map(func(p): return [p.first, p.last, p.number])
		if info.city + info.name != own.city + own.name or men.call(info) != men.call(own) or men.call(info).size() < 20 or l.key_of(t, 0) < 0:
			fail("mixed league of 64: team %d is not %s %s with its players" % [t, own.city, own.name])
	l.sim_cpu_before(96)
	_records_follow_games(l, "mixed league of 64")
	for i in range(96, l.custom_game_count()):
		l.custom_record_score(i, 1 + i % 4, 2)
	l.advance_to_playoffs()
	l.custom_playoff_advance(-1)
	if l.custom_playoff_champion() < 0:
		fail("mixed league of 64: no champion")
	League.delete("BIGMIX")
	print("big league: 64 teams of four sets ok")

## the setup page: all teams of a set at once, twice changes nothing, and 64 is the most
func big_league_setup_tests() -> void:
	var options: Array = []
	for n in 3:
		options.append({"set": [LEAGUE_NHL2627, LEAGUE_SM_LIIGA, LEAGUE_SM_LIIGA_2627][n], "name": "Set %d" % n, "mixed": false,
			"teams": range([32, 20, 20][n]).map(func(i): return {"idx": i, "name": "S%d T%02d" % [n, i]})})
	var r = LeagueSetup.make_run(LeagueSetup.SETUP_CUSTOM, options[0]["teams"], 0x7bff, false, 1, "Set 0")
	r.set_options = options
	r.active_col = 1
	r.mid_cursor = 1
	r.sel_pos = 5
	r.press_c()                              # one by hand first
	r.mid_cursor = 2
	r.press_c()
	var at: Array = r.included.map(func(it): return int(it["idx"]))
	at.sort()
	if at != range(32) or r.notice != "" or r.needs_source_map():
		fail("setup: all teams gave %s, %s" % [str(at), r.notice])
	r.press_c()
	if r.included.size() != 32 or r.notice == "":
		fail("setup: all teams twice")
	r.assign(31, "AL", "x")
	if LeagueSetup.team_user(r.pinfo, 31) != "AL" or r.count != 1:
		fail("setup: nobody can have team 32")
	r.sched = EIGHTY_FOUR.duplicate()
	if r.validate_schedule() != "":
		fail("setup: 84 games a team: %s" % r.validate_schedule())
	for k in 2:
		r.mid_cursor = 0
		r.left_right(1)
		r.mid_cursor = 2
		r.press_c()
	at = r.included.map(func(it): return int(it["idx"]))
	at.sort()
	if at != range(64) or not "64" in r.notice or not r.needs_source_map():
		fail("setup: %d teams of three sets, %s" % [at.size(), r.notice])
	print("big league: setup of all teams ok")

## matches played by a person, the last of the season and the first of the play-offs
func big_league_match_tests() -> void:
	var l := _make("BIGGAME", _nhl32(), range(32), EIGHTY_FOUR, 2, [30])
	var mine := range(1344).filter(func(i): return 30 in [l.game(i)[2], l.game(i)[3]])
	for i in 1344:
		if i != mine[-1]:
			var home := l.game(i)[2] == 30 or (l.game(i)[3] != 30 and i % 2 == 0)
			l.custom_record_score(i, 5 if home else 1, 1 if home else 5)
	if l.next_fixture_for(30) != mine[-1] or mine[-1] < 1092:
		fail("big league match: the last game is %d" % l.next_fixture_for(30))
	var db := RosterSets.league_database(l)
	var b := 30 * League.TEAM
	for part in 2:
		var index: int = mine[-1] if part == 0 else l.custom_playoff_next_for(30)
		if part == 1 and index != 1344:
			fail("big league match: the final begins with game %d" % index)
			break
		var sim := _nl_finished_sim(l, db, index)
		if sim == null or not l.record_match(index, 1, sim, 30):
			fail("big league match: game %d not recorded" % index)
			break
		l = League.open("BIGGAME")
		var teams := l.file("TEAMS")
		if not League.played(l.game(index)) or [teams[b + 0x28], teams[b + 0x3a]] != [[1, 0], [1, 1]][part] \
				or l.custom_game_summary(index).is_empty():
			fail("big league match: game %d left %d and %d games" % [index, teams[b + 0x28], teams[b + 0x3a]])
		if part == 0:
			if l.hub_action(30) != "advance" or not l.advance_to_playoffs():
				fail("big league match: after the season %s" % l.hub_action(30))
				break
	# the lines and the settings of a team beyond the 26th
	var table := PackedByteArray(range(48).map(func(i): return i % 28))
	if not League.store_lines(l, 31, table) or League.store_lines(l, 32, table):
		fail("big league match: the lines of team 31")
	var st := League.team_setting(l, 31)
	st["cursor"] = 1 - int(st.get("cursor", 0))
	League.store_team_setting(l, 31, st)
	l.save()
	l = League.open("BIGGAME")
	if l.file("TEAMS").slice(31 * League.TEAM + 0xbc, 31 * League.TEAM + 0xbc + 48) != table or League.team_setting(l, 31)["cursor"] != st["cursor"]:
		fail("big league match: the lines or settings of team 31 are lost")
	if Speech.playoff_game_intro("BOS", "MTL", 3, 0, 0) != Speech.game_intro("BOS", "MTL") \
			or Speech.series_result("NYR", 2, 0, 0, false, false)[-1] != "thegame.bar":
		fail("big league match: what the announcer says of a round without a name")
	League.delete("BIGGAME")
	print("big league: matches recorded ok")

## the hub's pages of 32 teams, and the choice between several players' teams
func big_league_pages_tests() -> void:
	var l := _make("BIGPAGE", _nhl32(), range(32), EIGHTY_FOUR, 16, [1, 27, 31])
	for i in 1344:
		l.custom_record_score(i, 1 + i % 5, 2)
	var fe := FrontEnd.new()
	var ls := LeagueScreens.new(fe)
	var hub: LeagueHub = ls.hub
	if hub._standings_page_cells(l, 0, 0).size() != 32 or hub._standings_page_cells(l, 1, 1).size() != 16 or hub._standings_page_cells(l, 2, 3).size() != 8:
		fail("big league pages: the standings")
	var rows := hub._sched_page_rows(l, 31, 1)
	if rows.size() != 1344:
		fail("big league pages: %d games in the schedule" % rows.size())
	l.advance_to_playoffs()
	var tree := hub.playoff_bracket(l)
	if tree["rounds"].map(func(r): return r["series"].size()) != [8, 4, 2, 1] or tree["rounds"][0]["series"].any(func(s): return s.any(func(side): return side["name"] in ["", "Bye"])):
		fail("big league pages: the tree %s" % str(tree).left(300))
	if hub._sched_page_rows(l, 31, 2).is_empty():
		fail("big league pages: the play-off schedule")
	fe.free()
	League.delete("BIGPAGE")
	print("big league: pages ok")
