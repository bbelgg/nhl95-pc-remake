extends "res://tests/TestSuite.gd"
## RosterSetTests: what must keep the teams of one roster set apart from those of another: saved lines, the
## announcer, a set that is missing, automatic lines, two men with one number, the team ratings.

const RI := preload("res://rosters/RosterImport.gd")
const TeamRatings := preload("res://sim/TeamRatings.gd")
const DrawnScene := preload("res://view/DrawnScene.gd")
const LINES := "user://line_defaults_sets_test.cfg"

func _team(set_index: int, t: int) -> Database.TeamInfo:
	return RosterSets.exhibition_database(set_index).load_team(t)

func _wipe_lines() -> void:
	if FileAccess.file_exists(LINES):
		DirAccess.remove_absolute(LINES)

## the lines saved for a team stay with that team, and "original" is its own set's formation
func set_lines_tests() -> void:
	LinePresets.path_override = LINES
	_wipe_lines()
	var bos := _team(RosterSets.ORIGINAL, 0)
	var none := PackedByteArray()
	var swapped := func(info: Database.TeamInfo) -> PackedByteArray:
		var lt := info.line_table.duplicate()
		var x := lt[0]
		lt[0] = lt[3]
		lt[3] = x
		return lt
	LinePresets.save_default(0, swapped.call(bos), bos)
	for s in range(1, RosterSets.installed().size()):
		var info := _team(s, 0)
		if LinePresets.has_default(0, info) or not LinePresets.load_default(0, info, info.line_table).is_empty():
			fail("set lines: Boston's saved lines are offered to %s of set %d" % [info.abbrev, s])
		if not LinePresets.save_default(0, swapped.call(info), info) \
				or LinePresets.load_default(0, info, none).slice(0, 0x28) != swapped.call(info).slice(0, 0x28):
			fail("set lines: the lines of %s of set %d do not come back" % [info.abbrev, s])
		if LinePresets.original_of(info, null) != info.line_table:
			fail("set lines: the original lines of %s of set %d are another team's" % [info.abbrev, s])
	if LinePresets.load_default(0, bos, none).slice(0, 0x28) != swapped.call(bos).slice(0, 0x28):
		fail("set lines: another set's lines replaced Boston's")
	# lines of before, kept without the set: only for the team whose players they name
	_wipe_lines()
	var hifk := _team(SM_LIIGA, 0)
	LinePresets.save_default(0, swapped.call(hifk), null)
	var cfg := ConfigFile.new()
	cfg.load(LINES)
	cfg.set_value("team_0", "names", Array(swapped.call(hifk)).map(
		func(r): return LinePresets.ident_of(hifk.player(r)) if r < 28 else ""))
	cfg.save(LINES)
	if not LinePresets.has_default(0, hifk) or LinePresets.has_default(0, bos):
		fail("set lines: old saved lines went to the wrong team")
	_wipe_lines()
	LinePresets.path_override = ""
	print("saved lines: kept apart for every roster set")

## the announcer says a team's name only when he has a recording of that team
func set_announcer_tests() -> void:
	for s in RosterSets.installed().size():
		var db := RosterSets.exhibition_database(s)
		for t in db.team_count():
			var info := db.load_team(t)
			if info == null:
				continue
			var said := Speech.code_of(info)
			var want: String = Tables.team_abbrev[t] if s == RosterSets.ORIGINAL \
				else (info.abbrev if Tables.team_abbrev.has(info.abbrev) else "")
			if said != want or s in [SM_LIIGA, SM_LIIGA_2627] and said != "":
				fail("announcer: %s of set %d is called %s" % [info.abbrev, s, said])
	var sim := Sim.new()
	sim.set_teams(_team(SM_LIIGA, 0), _team(NHL_26_27, 0))
	if Speech.abbrev(sim, 0) != "" or Speech.abbrev(sim, 1) != Speech.code_of(sim.team_info[1]):
		fail("announcer: a match calls its teams %s and %s" % [Speech.abbrev(sim, 0), Speech.abbrev(sim, 1)])
	for clip in Speech.goal("", 9, []) + Speech.star(1, "", 9) + Speech.penalty_shot("", 9, 1, 2):
		if clip.begins_with("."):
			fail("announcer: the clip %s has no name" % clip)
	if not Speech.game_intro("", "BOS").is_empty() or Speech.game_intro("BOS", "MTL").is_empty():
		fail("announcer: the intro of a game with a team he does not know")
	print("announcer: no team is called by another one's name")

## a roster set that is not here is said to be missing: no other set in its place
func missing_set_tests() -> void:
	for s in [-1, RosterSets.installed().size(), 99]:
		if RosterSets.exhibition_database(s) != null or RosterSets.roster_set_name(s) != "Missing roster set" \
				or OnlineMatch.room_database(s) != null or RosterSets.is_known(s):
			fail("missing set: %d became another set" % s)
	if RosterSets.appearance(3, 99) != [-1, RosterSets.GENERIC_PALETTE]:
		fail("missing set: its team looks like %s" % str(RosterSets.appearance(3, 99)))
	var launch := func(home, away, choice := {"home": 3, "away": 7, "set_home": 0, "set_away": 1}) -> Array:
		var slots := []
		for k in 2:
			var offer = [home, away][k]
			slots.append({"slot": k, "player_id": "p%d" % k, "mod_offer": {"nhl95": offer} if offer != null else null})
		return OnlineMatch.from_launch({"match_caps": {"nhl95": choice}, "slots": slots}).missing
	var cases := [
		["nothing missing", launch.call({"set": 3, "team": 1}, {"set": 4, "team": 2}), []],
		["no picks", launch.call(null, null), []],
		["garbage", launch.call({"set": "x", "team": 1}, {"team": 2}), []],
		["a set of a newer game", launch.call({"set": 77, "team": 1}, null), [0]],
		["a team that the set does not have", launch.call(null, {"set": 4, "team": 70}), [1]],
	]
	for c in cases:
		if c[1] != c[2]:
			fail("missing set: %s gives %s" % [c[0], str(c[1])])
	print("missing roster sets: named as missing, offline and online")

## every place of the automatic lines is filled with a man of the right kind, however few there are
func default_lines_tests() -> void:
	for f in range(3, 15):
		for d in range(2, 9):
			var lt := RI.default_lines(f, d, 2, 14)
			for i in 38:
				var r := lt[i]
				var want := "F"
				if i >= 12 and i < 18 or i in [21, 22, 26, 27, 30, 31, 34, 35]:
					want = "D"
				elif i in [36, 37]:
					want = "G"
				var got := "F" if r < f else ("D" if r >= 14 and r < 14 + d else ("G" if r in [25, 26] else "-"))
				if got != want:
					fail("automatic lines: %d forwards and %d defencemen: place %d has %d" % [f, d, i, r])
					return
	if RI.default_lines(0, 0, 0, 14).count(RI.EMPTY) != 0x30:
		fail("automatic lines: a team without players has some in its lines")
	print("automatic lines: filled for 3 to 14 forwards and 2 to 8 defencemen")

## two men of one team with one number: each is found by his place in the match, and on a tape by position
func same_number_tests() -> void:
	var db := RosterSets.exhibition_database(SM_LIIGA)
	var pairs := 0
	for t in db.team_count():
		var info := db.load_team(t)
		if info == null:
			continue
		var sim := Sim.new()
		sim.set_teams(info, _team(RosterSets.ORIGINAL, 0))
		var team: Team = sim.teams[0]
		for a in 28:
			for b in range(a + 1, 28):
				if info.player(a) == null or info.player(b) == null or team.numbers[a] != team.numbers[b]:
					continue
				pairs += 1
				for r in [a, b]:
					var e: Entity = sim.entities[1]
					e.roster_idx = r
					e.number = team.numbers[r]
					if DrawnScene.roster_of(e, team) != r:
						fail("same number: %s #%d is taken for the other man" % [info.abbrev, e.number])
				if info.player(a).position != info.player(b).position:
					for r in [a, b]:
						var place := Team.LINE_SLOT_POSITIONS.find(info.player(r).position)
						team.roster_status[a] = 3
						team.roster_status[b] = 3
						if place > 0 and team.wearing(team.numbers[r], place) != r:
							fail("same number: %s #%d at place %d of a tape" % [info.abbrev, team.numbers[r], place])
	if pairs < 5:
		fail("same number: only %d pairs in SM-Liiga 92-93" % pairs)
	print("same number: %d pairs told apart" % pairs)

## the scouting report's ratings from the players: near the original's for NHL 94-95, and none missing
func team_ratings_tests() -> void:
	var off := 0.0
	var n := 0
	for s in RosterSets.installed().size():
		var db := RosterSets.exhibition_database(s)
		var seen := {}
		for t in mini(db.team_count(), 26) if s == RosterSets.ORIGINAL else db.team_count():
			var info := db.load_team(t)
			if info == null or info.city == "":
				continue
			var made := TeamRatings.of(info)
			if made.size() != 7 or made.values().any(func(v): return v < 2 or v > 10):
				fail("team ratings: %s of set %d: %s" % [info.abbrev, s, str(made)])
				continue
			seen[str(made)] = true
			if s == RosterSets.ORIGINAL:
				for b in made:
					off += absf(made[b] - db.teams_db[t * 0x2e8 + 0x2dc + b])
					n += 1
		if seen.size() < 5:
			fail("team ratings: the teams of set %d are all alike" % s)
	if off / n > 2.0:
		fail("team ratings: %.2f from those of NHL 94-95 on average" % (off / n))
	print("team ratings: made for every team, %.2f from the original's on average" % (off / n))

const PACKS := "user://pack_test/"

## a copy of a stand-in pack to break, in a folder of its own; info: what its pack.json says otherwise
func _copy_pack(id: String, info := {}, folder := id) -> String:
	var from: String = RosterPacks.places[0] + id + "/"
	var to := PACKS + folder + "/"
	DirAccess.make_dir_recursive_absolute(to)
	for file in DirAccess.get_files_at(from):
		DirAccess.copy_absolute(from + file, to + file)
	if not info.is_empty():
		var all: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(to + "pack.json"))
		all.merge(info, true)
		_write_text(to + "pack.json", JSON.stringify(all))
	return to

func _write_text(path: String, text: String) -> void:
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string(text)
	f.close()

func _with_packs(places: Array, test: Callable) -> void:
	var kept := RosterPacks.places
	# (a copy is made from the first of the usual places)
	RosterPacks.places = places
	RosterPacks.refresh()
	test.call()
	RosterPacks.places = kept
	RosterPacks.refresh()

## A pack that is broken is left out and says why; the others stay.
func pack_tests() -> void:
	for bad in [
			["not JSON", func(dir: String) -> void: _write_text(dir + "pack.json", "{"), {}, "read"],
			["a newer format", null, {"format": 2}, "version"],
			["another pack's number", null, {"id": "copy"}, "number"],
			["no name", null, {"name": ""}, "name"],
			["a number like none", null, {"set": "1"}, "number"],
			["a damaged file", func(dir: String) -> void: _write_text(dir + "key.db", "x"), {}, "key.db"],
			["a file that is not there", func(dir: String) -> void: DirAccess.remove_absolute(dir + "awaypals.bin"), {}, "awaypals.bin"],
			["too few teams", null, {"teams": [{"code": "CAN"}]}, "teams"],
			["a colour like none", null, {"kits": {"CAN": {"leather": "red paint"}}}, "kit"],
			["a club the original game does not have", null, {"teams": [{"code": "X", "original": 28}]}, "original"]]:
		HdInstall.erase(ProjectSettings.globalize_path(PACKS))
		var dir := _copy_pack("intl2627", bad[2], str(bad[2].get("id", "intl2627")))
		_copy_pack("smliiga9293")
		if bad[1] != null:
			bad[1].call(dir)
		_with_packs([PACKS], func() -> void:
			if RosterSets.installed() != [0, SM_LIIGA] or not str(RosterPacks.problems.get(dir, "")).contains(bad[3]):
				fail("packs: %s: %s, %s" % [bad[0], RosterSets.installed(), RosterPacks.problems]))
	# a pack of anybody's own has a free number, and the one that a player has twice counts once
	HdInstall.erase(ProjectSettings.globalize_path(PACKS))
	_copy_pack("intl2627", {"id": "my_league", "set": 40, "name": "My League", "tag": "MY", "short": "MINE"}, "my_league")
	_with_packs([RosterPacks.places[0], PACKS, RosterPacks.places[0]], func() -> void:
		if RosterSets.installed() != [0, 1, 2, 3, 4, 40] or not RosterPacks.problems.is_empty() or RosterSets.roster_set_name(40) != "My League":
			fail("packs: a free number: %s %s" % [RosterSets.installed(), RosterPacks.problems])
		var l := League.assemble_league("MYPACK", RosterSets.league_sources(RosterSets.league_set_of(40), false), [0], true, Session.save_block(),
			Session.option_flags, false, MatchSettings.CAM_CLOSE, true, range(7), League.pinfo_create([0]), {"conf": 1, "div": 1, "cgames": 1, "dgames": 1})
		if l == null or Database.open(l.file("TEAMS"), l.file("KEY"), l.file("ATT")).load_team(6).abbrev != "SUI":
			fail("packs: no league of a pack with a free number")
		if RosterSets.mixed_team_entries().filter(func(e): return e.set == 40 and e.name.ends_with("(MINE)")).size() != 7:
			fail("packs: a free number in a mixed league"))
	HdInstall.erase(ProjectSettings.globalize_path(PACKS))
	print("roster packs: broken ones left out, a free number for anybody's own")

## Without packs the game is NHL 94-95, and what was made with them says what it needs.
func missing_pack_tests() -> void:
	var made := League.assemble_league("NOPACK", RosterSets.league_sources(LEAGUE_SM_LIIGA, false), [0], true, Session.save_block(),
		Session.option_flags, false, MatchSettings.CAM_CLOSE, true, range(14), League.pinfo_create([0]), {"conf": 1, "div": 1, "cgames": 1, "dgames": 1})
	var mixed := League.assemble_league("NOPACK", RosterSets.mixed_league_sources({0: {"set": NHL_26_27, "src": 6}, 1: {"set": 0, "src": 3}, 2: {"set": 4, "src": 2}}, false),
		[0], true, Session.save_block(), Session.option_flags, false, MatchSettings.CAM_CLOSE, true, [0, 1, 2], League.pinfo_create([0]), {"conf": 1, "div": 1, "cgames": 1, "dgames": 1})
	var modern := RosterSets.league_sources(LEAGUE_NHL2627, false)
	var old := League.assemble_league("NOPACK", RosterSets.league_sources(RosterSets.LEAGUE_ORIGINAL, false), [0], true, Session.save_block(),
		Session.option_flags, false, MatchSettings.CAM_CLOSE, true, range(4), League.pinfo_create([0]), {"conf": 1, "div": 1, "cgames": 1, "dgames": 1})
	if not RosterSets.missing_packs(made).is_empty() or not RosterSets.missing_packs(mixed).is_empty():
		fail("no packs: missing while they are here")
	var section := LinePresets.section(3, _team(NHL_26_27, 3))
	var info := _team(NHL_26_27, 3)
	_with_packs([], func() -> void:
		if RosterSets.installed() != [0] or Array(RosterSets.installed_names()) != ["NHL 94-95 Original"]:
			fail("no packs: %s" % [RosterSets.installed_names()])
		if RosterSets.missing_packs(made) != ["SM-Liiga 92-93"] or not RosterSets.missing_packs(old).is_empty() \
				or RosterSets.missing_packs(mixed) != ["NHL 26-27", "International 26-27"] or RosterSets.set_of_bytes(modern["TEAMS"]) != NHL_26_27:
			fail("no packs: a league needs %s, a mixed one %s, one of NHL 94-95 %s" % [
				RosterSets.missing_packs(made), RosterSets.missing_packs(mixed), RosterSets.missing_packs(old)])
		if RosterSets.appearance_league(made, 3) != [-1, RosterSets.GENERIC_PALETTE]:
			fail("no packs: a team of a missing pack looks like %s" % [RosterSets.appearance_league(made, 3)])
		if RosterSets.mixed_team_entries().any(func(e): return e.set != 0) or not RosterSets.league_sources(LEAGUE_NHL2627, false)["TEAMS"].is_empty():
			fail("no packs: their teams are offered")
		if LinePresets.section(3, info) != section:
			fail("no packs: saved lines get another name")
		# the menus: one set to choose, a set chosen before is NHL 94-95 again
		Session.set_exhibition_set(0, NHL_26_27)
		var fm := _fn_ex_harness()
		var row: Array = fm.cols[1].current_menu().entries.filter(func(e): return e.text == "Set")
		if Session.exhibition_set_for(0) != 0 or row.size() != 1 or row[0].values != RosterSets.installed_names():
			fail("no packs: the Exhibition screen")
		if not CRM.new().load_all():
			fail("no packs: the registry"))
	Session.set_exhibition_set(0, 0)
	print("without roster packs: NHL 94-95 only, leagues and lines of the others know theirs")

## Both players and the server need the same players in a pack; its name and colours may differ.
func pack_version_tests() -> void:
	var pick := OnlineMatch.pick_with_pack({"set": INTERNATIONAL_2627, "team": 2})
	var choice := OnlineMatch.with_packs({"home": 3, "away": 7, "set_home": 0, "set_away": SM_LIIGA})
	if OnlineMatch.pick_with_pack({"set": 0, "team": 2}) != {"set": 0, "team": 2} or OnlineMatch.pick_from(pick) != {"set": 4, "team": 2} \
			or choice.get("packs") != {"away": RosterPacks.digest(SM_LIIGA)}:
		fail("pack versions: what goes out: %s %s" % [pick, choice])
	var launch := func() -> Array:
		return OnlineMatch.from_launch({"match_caps": {"nhl95": choice}, "slots": [{"slot": 0, "player_id": "a", "mod_offer": {"nhl95": pick}}]}).missing
	if launch.call() != []:
		fail("pack versions: the same packs do not play: %s" % [launch.call()])
	HdInstall.erase(ProjectSettings.globalize_path(PACKS))
	_copy_pack("smliiga9293", {"name": "Another name", "version": 9})
	var dir := _copy_pack("intl2627")
	var att := FileAccess.get_file_as_bytes(dir + "att.db")
	att[10] ^= 1
	var f := FileAccess.open(dir + "att.db", FileAccess.WRITE)
	f.store_buffer(att)
	f.close()
	var sums: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(dir + "pack.json")).files
	sums["att.db"] = FileAccess.get_sha256(dir + "att.db")
	_copy_pack("intl2627", {"files": sums}, "again")
	DirAccess.copy_absolute(PACKS + "again/pack.json", dir + "pack.json")
	HdInstall.erase(ProjectSettings.globalize_path(PACKS + "again"))
	_with_packs([PACKS], func() -> void:
		if RosterSets.installed() != [0, SM_LIIGA, INTERNATIONAL_2627] or launch.call() != [0]:
			fail("pack versions: another rating of one player: %s, missing %s" % [RosterSets.installed(), launch.call()]))
	HdInstall.erase(ProjectSettings.globalize_path(PACKS))
	print("pack versions: a match only with the same players in both")
