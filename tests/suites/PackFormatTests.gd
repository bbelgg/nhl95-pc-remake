extends "res://tests/TestSuite.gd"
## Roster packs of readable files (`format` 2, rosters/PackBuild.gd): the sample league, its mistakes, the finished
## packs written out and made again, set numbers, newer versions, and how such a pack travels online.

const SafeFile := preload("res://loaders/SafeFile.gd")
const Styles := preload("res://view/hd/styles.gd")
const Crests := preload("res://view/hd/crests.gd")
const SAMPLE := "res://maker/sample/harbor_league/"
const PLACE := "user://format_packs/"
## A pack of each format, as they have to be read for ever: the same databases from the same files. When the sample
## itself changes, its checksum does; when it does not, a new checksum means that saved games and online play break.
const KEPT := "res://tests/packs/"
const DIGESTS := {"two_towns": "e3da059142106a56", "harbor_league": "2b39406fca3c977f"}

func _write(path: String, text: String) -> void:
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string(text)
	f.close()

func _copy(from: String, to: String) -> void:
	DirAccess.make_dir_recursive_absolute(to)
	for file in DirAccess.get_files_at(from):
		DirAccess.copy_absolute(from + file, to + file)
	for folder in DirAccess.get_directories_at(from):
		_copy(from + folder + "/", to + folder + "/")

## The sample as a pack of the player, maybe with another pack.json
func _sample(info := {}, place := PackInstall.home, without := []) -> String:
	var all: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(SAMPLE + "pack.json"))
	all.merge(info, true)
	for key: String in without:
		all.erase(key)
	var to := "%s%s/" % [place, all.id]
	_copy(SAMPLE, to)
	_write(to + "pack.json", JSON.stringify(all))
	return to

## `test` with packs in these places, and nothing remembered of packs before or after
func _with(places: Array, test: Callable) -> void:
	var kept := RosterPacks.places
	RosterPacks.places = places
	_forget()
	test.call()
	RosterPacks.places = kept
	for place: String in [PLACE, PackInstall.home]:
		SafeFile.erase(ProjectSettings.globalize_path(place).trim_suffix("/"))
	_forget()

func _forget() -> void:
	if FileAccess.file_exists(RosterPacks.removed_file):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(RosterPacks.removed_file))
	RosterPacks.refresh()

# ---------------------------------------------------------------------------------------------

func sample_pack_tests() -> void:
	_sample()
	_with([PackInstall.home], func() -> void:
		var pack := RosterPacks.of(5)
		if pack == null or RosterPacks.all().size() != 1:
			fail("sample pack: %s %s" % [RosterPacks.all().keys(), RosterPacks.problems])
			return
		var made := PackBuild.make(pack.dir)
		if not made.warnings.is_empty():
			fail("sample pack: %s" % [made.warnings])
		if pack.contents != {"logos": [6, 6], "jerseys": [6, 6], "statistics": [132, 132], "faces": [0, 120], "masks": [0, 12]} or pack.tag != "P5":
			fail("sample pack: it holds %s, and its kits are %s" % [pack.contents, pack.tag])
		var db := RosterSets.exhibition_database(5)
		var owl := db.load_team(0)
		var number := func(i: int) -> int: return owl.player(i).number
		if owl.abbrev != "OWL" or owl.city != "Northport Owls" or owl.name != "Northport":
			fail("sample pack: the first team is %s, %s, %s" % [owl.abbrev, owl.city, owl.name])
		# what lines.csv says, and the rest from the game
		var told := {}
		for line in FileAccess.get_file_as_string(SAMPLE + "lines.csv").strip_edges().split("\n").slice(1):
			told[line.get_slice(",", 1)] = Array(line.split(",").slice(2)).map(func(n: String) -> int: return n.to_int())
		var lt := owl.line_table
		for unit: String in told:
			var at: Array = PackBuild.rules().lines[unit]
			var got := Array(lt.slice(at[0], at[0] + at[1])).map(number)
			if got != told[unit]:
				fail("sample pack: %s is %s, not %s" % [unit, got, told[unit]])
		for t in db.team_count():
			_sound_lines(db.load_team(t), "sample pack")
			var info := db.load_team(t)
			# lines.csv has some of the lines: the game gives the other places to those who are in none of them
			for span: Array in [[0, 12], [12, 6], [18, 10], [28, 8]]:
				var men := Array(info.line_table.slice(span[0], span[0] + span[1]))
				if men.any(func(i: int) -> bool: return men.count(i) > 1):
					fail("sample pack: one man of %s is in two units of a kind: %s" % [info.abbrev, men])
			if League.goalie_strength(info.player(info.line_table[36]).ratings) < League.goalie_strength(info.player(info.line_table[37]).ratings):
				fail("sample pack: the lesser goalie of %s starts" % info.abbrev)
			for away in 2:
				if preload("res://view/hd/wardrobe.gd").pick(t, 5, away)[0] != "P5:" + info.abbrev:
					fail("sample pack: no HD jersey for %s" % info.abbrev)
			if not Crests.find("P5-" + info.abbrev, true).ends_with("logos/%s.svg" % info.abbrev):
				fail("sample pack: no logo for %s: \"%s\"" % [info.abbrev, Crests.find("P5-" + info.abbrev, true)])
		# the statistics of a goalie: what is counted from the others
		var key: PackedByteArray = pack.data.KEY
		var c := key.decode_s32(pack.data.TEAMS.decode_s32(0xb0) + 0x28)
		var r := range(11).map(func(i: int) -> int: return pack.data.CAREER.decode_s16(c + i * 2))
		if absf(r[8] / 100.0 - r[7] * 60.0 / r[6]) > .006 or absf(r[10] / 1000.0 - float(r[9] - r[7]) / r[9]) > .0006:
			fail("sample pack: a goalie's averages: %s" % [r])
		# a season with them
		var l := League.assemble_league("HARBOR", RosterSets.league_sources(RosterSets.league_set_of(5), false), [], true, Session.save_block(),
			Session.option_flags, false, MatchSettings.CAM_CLOSE, true, range(6), League.pinfo_create([]), {"conf": 1, "div": 1, "cgames": 2, "dgames": 2})
		if l == null or RosterSets.source_team(l, 3) != {"set": 5, "idx": 3} or RosterSets.missing_packs(l) != []:
			fail("sample pack: no league of its teams"))
	print("sample pack: made from its readable files")

## A club with the looks of one of 1994-95 under another code (TBL as TB then) goes by its own in readable files: its
## jerseys, and its logo; without jerseys it wears those of then
func pack_old_club_tests() -> void:
	var to := _sample()
	var text := FileAccess.get_file_as_string(SAMPLE + "teams.json")
	text = text.replace('{"code": "OWL",', '{"code": "OWL", "original": "TB",').replace('{"code": "ANC",', '{"code": "ANC", "original": "SJ", "swap": true,')
	var teams: Dictionary = JSON.parse_string(text)
	teams.teams[1].erase("jerseys")
	_write(to + "teams.json", JSON.stringify(teams))
	_with([PackInstall.home], func() -> void:
		const Wardrobe = preload("res://view/hd/wardrobe.gd")
		for row: Array in [[0, 0, ["P5:OWL", 0, "P5-OWL"]], [0, 1, ["P5:OWL", 1, "P5-OWL"]], [1, 0, ["SJ", 1, "P5-ANC"]], [1, 1, ["SJ", 0, "P5-ANC"]]]:
			if Wardrobe.pick(row[0], 5, row[1]) != row[2]:
				fail("old club: team %d wears %s, not %s" % [row[0], Wardrobe.pick(row[0], 5, row[1]), row[2]])
		if not Crests.find("P5-OWL", true).ends_with("logos/OWL.svg"):
			fail("old club: no logo of its own"))

## Every place of the lines has a man of the right kind, no man twice in a unit, and no one dresses who sits out
func _sound_lines(info: Database.TeamInfo, what: String) -> void:
	var lt := info.line_table
	for unit: String in PackBuild.rules().lines:
		var at: Array = PackBuild.rules().lines[unit]
		var places := Array(lt.slice(at[0], at[0] + at[1]))
		for i in places.size():
			var p := info.player(places[i]) if places[i] < 28 else null
			var behind: bool = unit.begins_with("pair") or (unit.begins_with("power") and i > 2) or (unit.begins_with("kill") and i > 1)
			if p == null or (places[i] > 24) != (unit == "goalies") or (unit != "goalies" and behind != (p.position == "D")):
				fail("%s: %s of %s: %s" % [what, unit, info.abbrev, places])
				break
			if places.count(places[i]) > 1:
				fail("%s: %s of %s has a man twice: %s" % [what, unit, info.abbrev, places])
	for i in range(0x28, 0x30):
		if lt[i] < 28 and lt[i] in lt.slice(0, 0x24):
			fail("%s: %s sits out and plays" % [what, info.player(lt[i]).last])

## The rules file says the same as the game's own tables
func pack_rules_tests() -> void:
	var r := PackBuild.rules()
	var names := func(list: Array) -> Array: return list.map(func(s: String) -> String: return s.to_upper())
	if names.call(r.patterns + r.club_patterns) != Styles.Stripe.keys() or names.call(r.pads) != Styles.Pad.keys():
		fail("pack rules: the patterns are not those of the HD jerseys")
	if r.originals != Styles.KITS.keys().slice(0, 26):
		fail("pack rules: the clubs of the original game: %s" % [r.originals])
	for goalie in [false, true]:
		var bytes := PackBuild._ways("goalie" if goalie else "skater").map(func(w: Array) -> int: return w[1])
		for b: int in CRM.attribute_indexes(goalie):
			if b > 0 and bytes.count(b) != 1:
				fail("pack rules: the rating %d of a %s is there %d times" % [b, "goalie" if goalie else "skater", bytes.count(b)])
	for id: String in DIGESTS:
		var pack := RosterPacks.Pack.new()
		var wrong := RosterPacks.read(SAMPLE if id == "harbor_league" else KEPT + id + "/", pack)
		if wrong != "" or pack.digest != DIGESTS[id]:
			fail("pack rules: the kept pack %s is read as %s, not %s. %s" % [id, pack.digest, DIGESTS[id], wrong])
	print("pack rules: as the game's tables, and a pack of each format is read as ever")

## Each mistake is told with its place, and all of them at once
func pack_mistakes_tests() -> void:
	var teams := FileAccess.get_file_as_string(SAMPLE + "teams.json")
	var men := FileAccess.get_file_as_string(SAMPLE + "players.csv")
	var lines := FileAccess.get_file_as_string(SAMPLE + "lines.csv")
	var second := men.split("\n")[1]
	var cell := func(column: String, text: String) -> String:
		var at := men.split("\n")[0].split(",").find(column)
		var cells := second.split(",")
		cells[at] = text
		return men.replace(second, ",".join(cells))
	var cases := [
		["players.csv", cell.call("speed", "97"), "players.csv row 2: speed must be 25-100 in steps of 5"],
		["players.csv", cell.call("speed", "fast"), "players.csv row 2: speed must be 25-100 in steps of 5"],
		["players.csv", cell.call("number", "100"), "players.csv row 2: number must be 0-99"],
		["players.csv", cell.call("number", ""), "players.csv row 2: number must be 0-99"],
		["players.csv", cell.call("position", "X"), "players.csv row 2: position must be C, L, R, D or G"],
		["players.csv", cell.call("hand", "both"), "players.csv row 2: hand must be L or R"],
		["players.csv", cell.call("team", "NONE"), "players.csv row 2: no team NONE in teams.json"],
		["players.csv", cell.call("last", ""), "players.csv row 2: last is missing"],
		["players.csv", cell.call("last", "Abcdefghijklmnopq"), "players.csv row 2: last is longer than 16 letters: Abcdefghijklmnopq"],
		["players.csv", cell.call("first", "Юрий"), "players.csv row 2: first has a letter that the game cannot show: Юрий"],
		["players.csv", cell.call("goals", "-1"), "players.csv row 2: goals must be 0-32767"],
		["players.csv", men.replace("position", "place"), "players.csv has no column \"position\""],
		["players.csv", men.left(men.find("\nANC")), "players.csv: ANC has 0 skaters. A team has 18-25"],
		["players.csv", "", "players.csv is empty"],
		["players.csv", null, "players.csv is missing"],
		["teams.json", null, "teams.json is missing"],
		["teams.json", teams.replace("]}\n", ""), "teams.json row"],
		["teams.json", "{\"teams\": [{\"code\": \"A\", \"name\": \"A\"}]}", "teams.json has 1 teams. A pack has 2-64"],
		["teams.json", teams.replace("\"ANC\"", "\"OWL\""), "teams.json: two teams have the code OWL"],
		["teams.json", teams.replace("\"ANC\"", "\"anc\""), "teams.json team 2: the code must be 1-4 capital letters or digits"],
		["teams.json", teams.replace("\"ANC\"", "\"../A\""), "teams.json team 2: the code must be 1-4 capital letters or digits"],
		["teams.json", teams.replace("Gullhaven Anchors", "The Anchors of Gullhaven"), "teams.json ANC: name is longer than 21 letters: The Anchors of Gullhaven"],
		["teams.json", teams.replace("\"1f4d3a\"", "\"greenish\""), "teams.json OWL: home jersey, stripe: greenish is no color"],
		["teams.json", teams.replace("\"code\": \"ANC\"", "\"code\": \"ANC\", \"original\": \"XYZ\""), "teams.json ANC: XYZ is no club of the original game"],
		["teams.json", teams.replace("\"code\": \"ANC\"", "\"code\": \"ANC\", \"ratings\": {\"home\": 20}"), "teams.json ANC: the rating home must be 0-15"],
		["teams.json", "[1, 2, \"x\"]", "teams.json team 1: the code must be"],
		["lines.csv", lines + "OWL,line3,1,2,3\n", "lines.csv row 7: 1 is no skater of OWL"],
		["lines.csv", lines + "OWL,line3,20\n", "lines.csv row 7: line3 has %d men, not %d" % [1, 3]],
		["lines.csv", lines + "OWL,line1,20,47,28\n", "lines.csv row 7: line1 of OWL is there twice"],
		["lines.csv", lines + "OWL,pair2,41,41\n", "lines.csv row 7: 41 is there twice"],
		["lines.csv", lines + "OWL,line9,20,47,28\n", "lines.csv row 7: a unit is one of line1"],
		["lines.csv", lines + "XXX,line1,20,47,28\n", "lines.csv row 7: no team XXX in teams.json"],
		["lines.csv", lines.replace("team,unit,", "team,unit" + ",".repeat(1000)), "lines.csv has more than 500 columns"],
	]
	for bad: Array in cases:
		var dir := _sample({}, PLACE)
		if bad[1] == null:
			DirAccess.remove_absolute(ProjectSettings.globalize_path(dir + bad[0]))
		else:
			_write(dir + bad[0], bad[1])
		var made := PackBuild.make(dir)
		if made.mistakes.is_empty() or not made.mistakes[0].begins_with(bad[2]):
			fail("pack mistakes: \"%s\" in place of \"%s\"" % [made.wrong(), bad[2]])
	var many := men.replace(",L,", ",Q,")
	var dir := _sample({}, PLACE)
	_write(dir + "players.csv", many)
	var made := PackBuild.make(dir)
	if made.mistakes.size() < 20 or not made.wrong().contains(" more)"):
		fail("pack mistakes: only %d are told: %s" % [made.mistakes.size(), made.wrong()])
	# what pack.json says
	for bad: Array in [[{"id": "My League"}, "the ID must be"], [{"set": 7}, "\"set\" is only for"], [{"set": 3}, "\"set\" is only for"], [{"needs": ["moon-hockey"]}, "made for a newer version"],
			[{"format": 3}, "made for another version"], [{"author": "N".repeat(40)}, "a name that is too long"]]:
		dir = _sample(bad[0], PLACE)
		var wrong := RosterPacks.read(dir, RosterPacks.Pack.new())
		if not wrong.begins_with(bad[1]):
			fail("pack mistakes: pack.json with %s: \"%s\"" % [bad[0], wrong])
	SafeFile.erase(ProjectSettings.globalize_path(PLACE).trim_suffix("/"))
	print("pack mistakes: %d kinds are told by file, row and column" % cases.size())

## A pack of finished databases is taken only when its teams can play, whoever made its checksums
func pack_finished_tests() -> void:
	var dir := PLACE + "two_towns/"
	var pack := RosterPacks.Pack.new()
	RosterPacks.read(KEPT + "two_towns/", pack)
	var info: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(KEPT + "two_towns/pack.json"))
	var second := RosterPacks.TEAM_RECORD
	var man: int = pack.data.TEAMS.decode_s32(second + 0x4c)
	var keys := func(b: PackedByteArray, to: int) -> void:
		for i in 28:
			b.encode_s32(second + 0x4c + i * 4, to)
	for bad: Array in [["nothing", "TEAMS", func(_b: PackedByteArray) -> void: pass], ["no players", "TEAMS", keys.bind(-1)], ["players below the file", "TEAMS", keys.bind(-2)],
			["players past the file", "TEAMS", keys.bind(pack.data.KEY.size() - 8)], ["empty lines", "TEAMS", func(b: PackedByteArray) -> void: b.fill(100)],
			["no first goalie", "TEAMS", func(b: PackedByteArray) -> void: b[second + 0xbc + 36] = 100], ["a line of men like none", "TEAMS", func(b: PackedByteArray) -> void: b[second + 0xbc] = 200],
			["no ratings", "KEY", func(b: PackedByteArray) -> void: b.encode_s32(man + 0x24, 1 << 30)], ["no statistics", "KEY", func(b: PackedByteArray) -> void: b.encode_s32(man + 0x28, -1)],
			["no season", "KEY", func(b: PackedByteArray) -> void: b.encode_s32(man + 0x2c, pack.data.SEASON.size() - 4)], ["a goalie among the skaters", "KEY", func(b: PackedByteArray) -> void: b[man + 2] = 0x47]]:
		_copy(KEPT + "two_towns/", dir)
		var data: PackedByteArray = pack.data[bad[1]].duplicate()
		bad[2].call(data)
		var file: String = bad[1].to_lower() + ".db"
		var f := FileAccess.open(dir + file, FileAccess.WRITE)
		f.store_buffer(data)
		f.close()
		info.files[file] = FileAccess.get_sha256(dir + file)
		_write(dir + "pack.json", JSON.stringify(info))
		info.files[file] = FileAccess.get_sha256(KEPT + "two_towns/" + file)
		var wrong := RosterPacks.read(dir, RosterPacks.Pack.new())
		if (wrong == "") != (bad[0] == "nothing") or (wrong != "" and not wrong.contains("are damaged")):
			fail("finished packs: with %s: \"%s\"" % [bad[0], wrong])
	# values of another kind in pack.json do not end the reading half-way
	_copy(KEPT + "two_towns/", dir)
	var plain := RosterPacks.Pack.new()
	_write(dir + "pack.json", JSON.stringify(info.merged({"lineup_intro": 1}, true)))
	if RosterPacks.read(dir, plain) != "" or plain.digest != pack.digest or plain.lineup_intro:
		fail("finished packs: a number for true and false")
	_write(dir + "pack.json", JSON.stringify(info.merged({"files": {"teams.db": 5}}, true)))
	if RosterPacks.read(dir, RosterPacks.Pack.new()) != "teams.db is missing or damaged":
		fail("finished packs: a number for a checksum")
	dir = _sample({"lineup_intro": "true"}, PLACE)
	_write(dir + "teams.json", FileAccess.get_file_as_string(SAMPLE + "teams.json").replace('{"code": "OWL",', '{"code": "OWL", "original": "TB", "swap": 1,'))
	plain = RosterPacks.Pack.new()
	if RosterPacks.read(dir, plain) != "" or plain.digest == "" or plain.teams[0].swap or plain.lineup_intro:
		fail("finished packs: readable files with a number for true and false")
	SafeFile.erase(ProjectSettings.globalize_path(PLACE).trim_suffix("/"))
	print("finished packs: only teams that can play")

## The size of an SVG is known before it is drawn, as the engine draws it
func pack_svg_tests() -> void:
	for row: Array in [['width="300" height="200"', 300], ['width="16384" height="10"', 16384], ['viewBox="0 0 700 9000"', 9000], ['viewBox="0,0,700,500"', 700], ['width="300" viewBox="0 0 700 5000"', 5000],
			['width="300" height="200" viewBox="0 0 9000 9000"', 300], ['width="90in" height="1in"', 8640], ['width="900%" height="100%" viewBox="0 0 1000 1000"', 9000], ["width='5e3' height = '2'", 5000],
			['width="5" width="5000" height="5"', 5000], ['id="a"width="5000" height="5"', 5000], ['stroke-width="5000" width="20" height="20"', 20], ['', 0], ['width="300"', 0], ['width="100%" height="100%"', 0]]:
		var text := '<?xml version="1.0"?>\n<svg xmlns="http://www.w3.org/2000/svg" %s><rect width="40" height="40" fill="red"/></svg>' % row[0]
		var side := PackInstall.picture_side(text.to_utf8_buffer(), "svg")
		var img := Image.new()
		if row[1] > 0 and row[1] < 1000 and img.load_svg_from_buffer(text.to_utf8_buffer()) == OK and maxi(img.get_width(), img.get_height()) != row[1]:
			fail("pack SVG: %s is drawn with %s" % [row[0], img.get_size()])
		if side != row[1]:
			fail("pack SVG: %s is %d, not %d" % [row[0], side, row[1]])
	if PackInstall.picture_side('<![CDATA[<svg width="5" height="5">]]><svg width="9000" height="5"></svg>'.to_utf8_buffer(), "svg") != 9000 or PackInstall.picture_side("<html>".to_utf8_buffer(), "svg") != 0 \
			or PackInstall.picture_side('<svg width="5" height="5">'.repeat(200000).to_utf8_buffer(), "svg") != 0 or PackInstall.picture_side(("<svg" + ' width="5" height="5"'.repeat(200000)).to_utf8_buffer(), "svg") != 0:
		fail("pack SVG: another one before it")
	for pack: RosterPacks.Pack in RosterPacks.all().values():
		for file in DirAccess.get_files_at(pack.dir + "logos"):
			if file.ends_with(".svg") and not PackInstall.picture_side(FileAccess.get_file_as_bytes(pack.dir + "logos/" + file), "svg") in range(1, 4097):
				fail("pack SVG: %s of %s would be refused" % [file, pack.id])
	print("pack SVG: too large ones are refused by what they say")

## What spreadsheets and people write: other marks between the cells, old letters, empty rows, names for numbers, no more than what is needed
func pack_spreadsheet_tests() -> void:
	var dir := _sample({}, PLACE)
	var men := FileAccess.get_file_as_string(SAMPLE + "players.csv")
	var plain := PackBuild.make(dir).data
	_write(dir + "players.csv", "\ufeff" + men.replace(",", ";").replace("\n", "\r\n").replace("shot_power", "Shot Power") + ";;;\r\n\r\n")
	_write(dir + "teams.json", FileAccess.get_file_as_string(SAMPLE + "teams.json").replace("\"code\"", "\"from_later\": {\"x\": 1}, \"code\""))
	var made := PackBuild.make(dir)
	if made.wrong() != "" or made.data != plain:
		fail("pack spreadsheets: with other marks it is another pack: %s" % made.wrong())
	# (the older letters of Western Europe)
	var old := PackedByteArray()
	var name: String = men.split("\n")[1].split(",")[3]
	for c in men.replace(name, "Mäkelä"):
		old.append(c.unicode_at(0))
	var f := FileAccess.open(dir + "players.csv", FileAccess.WRITE)
	f.store_buffer(old)
	f.close()
	var first := func() -> String:
		made = PackBuild.make(dir)
		if made.wrong() != "":
			return made.wrong()
		return Database.open(made.data.TEAMS, made.data.KEY, made.data.ATT).load_team(0).player(0).last
	var from_old: String = first.call()
	_write(dir + "players.csv", men.replace(name, "Mäkelä"))
	if from_old != "Mäkelä" or first.call() != "Mäkelä":
		fail("pack spreadsheets: letters: %s %s" % [from_old, first.call()])
	# a name in the lines, and two teams of which only the needed is told
	var last: String = men.split("\n")[2].split(",")[3]
	_write(dir + "players.csv", men)
	_write(dir + "lines.csv", FileAccess.get_file_as_string(SAMPLE + "lines.csv").replace("line1,20,47,28", "line1,20,%s,28" % last.to_upper()))
	if PackBuild.make(dir).data != plain:
		fail("pack spreadsheets: a man by his name: %s" % PackBuild.make(dir).wrong())
	DirAccess.remove_absolute(ProjectSettings.globalize_path(dir + "lines.csv"))
	_write(dir + "teams.json", "{\"teams\": [{\"code\": \"A\", \"name\": \"Alpha\"}, {\"code\": \"B\", \"name\": \"Beta\"}]}")
	var bare := "team,first,last,position,number\n"
	for team in ["A", "B"]:
		for i in 20:
			bare += "%s,Man,No%d,%s,%d\n" % [team, i, "G" if i > 17 else "D" if i > 11 else "CLR"[i % 3], i]
	_write(dir + "players.csv", bare)
	made = PackBuild.make(dir)
	if made.wrong() != "" or not made.kits.is_empty():
		fail("pack spreadsheets: no more than needed: %s %s" % [made.wrong(), made.kits])
	else:
		_sound_lines(Database.open(made.data.TEAMS, made.data.KEY, made.data.ATT).load_team(1), "pack spreadsheets")
	SafeFile.erase(ProjectSettings.globalize_path(PLACE).trim_suffix("/"))
	print("pack spreadsheets: semicolons, old letters, names and bare teams are read")

# ---------------------------------------------------------------------------------------------

## The databases of a pack as the game plays with them: older ones gave a goalie too little room for his statistics
static func _spaced(pack: RosterPacks.Pack) -> Dictionary:
	var files := pack.data.duplicate()
	files.KEY = files.KEY.duplicate()          # (it is changed in its place)
	RosterSets.space_goalies(files)
	return files

## The readable files of a finished pack: what a tool has to write for a new version of it
static func files_of(pack: RosterPacks.Pack) -> Dictionary:
	var r := PackBuild.rules()
	var data := _spaced(pack)
	var db := Database.open(pack.data.TEAMS, data.KEY, pack.data.ATT)
	var teams := []
	var columns: Array = ["team", "number", "first", "last", "position", "hand"] + r.ratings.keys()
	for part in ["", r.statistics.playoffs]:
		for kind in ["skater", "goalie"]:
			for name: String in r.statistics[kind]:
				if not part + name in columns:
					columns.append(part + name)
	# the places of the statistics in a record of CAREER.DB
	var words := {false: [0, 1, 2, 4, 5, 6, 7, 8], true: [0, 1, 2, 3, 4, 6, 7, 9]}
	var men := [",".join(columns)]
	var lines := ["team,unit,players"]
	var own := 0
	for t in pack.teams.size():
		var at := t * RosterPacks.TEAM_RECORD
		var info := db.load_team(t)
		var row := {"code": pack.teams[t].code, "name": info.city, "short": info.name, "division": r.divisions[pack.data.TEAMS[at + 0x27]], "ratings": {}, "jerseys": []}
		for i in 4:
			row.ratings[r.team_ratings.keys()[i]] = info.factors[i]
		if pack.teams[t].original >= 0:
			row["original"] = r.originals[pack.teams[t].original]
			row["swap"] = pack.teams[t].swap
		var kit: Dictionary = pack.kits.get(row.code, {})
		for side in 2 if not kit.is_empty() or pack.teams[t].original < 0 else 0:
			var jersey := {"id": r.jerseys[side]}
			for i in 8 if not kit.is_empty() else 0:
				jersey[r.jersey[i]] = kit[["home", "road"][side]][i]
			if pack.teams[t].original < 0:
				jersey["classic"] = Marshalls.raw_to_base64(pack.data[["HOME", "AWAY"][side]].slice(own * 0x1c0, (own + 1) * 0x1c0))
			row.jerseys.append(jersey)
		own += int(pack.teams[t].original < 0)
		for key: String in ["leather", "gloves"]:
			if kit.has(key):
				row[key] = kit[key]
		if not kit.is_empty():
			row["pattern"] = str(kit.get("stripe", "band")).to_lower()
			row["pads"] = str(kit.get("pads", "rails")).to_lower()
		teams.append(row)
		for place in 28:
			var p := info.player(place)
			if p == null:
				continue
			var goalie := place > 24
			var cells := {"team": row.code, "number": p.number, "first": p.first, "last": p.last, "position": p.position, "hand": "L" if p.ratings[0] else "R"}
			for way: Array in PackBuild._ways("goalie" if goalie else "skater"):
				cells[way[0]] = (p.ratings[way[1]] + 5) * 5
			var c: int = data.KEY.decode_s32(data.TEAMS.decode_s32(at + (0xb0 + (place - 25) * 4 if goalie else 0x4c + place * 4)) + 0x28)
			for part in 2:
				var names: Array = r.statistics["goalie" if goalie else "skater"]
				for i in names.size():
					var word: int = c + (words[goalie][i] + part * (11 if goalie else 9)) * 2
					cells[["", r.statistics.playoffs][part] + names[i]] = data.CAREER.decode_s16(word) if word + 2 <= data.CAREER.size() else 0
			men.append(",".join(columns.map(func(c_name: String) -> String: return str(cells.get(c_name, "")))))
		for unit: String in r.lines:
			var span: Array = r.lines[unit]
			var called := Array(info.line_table.slice(span[0], span[0] + span[1])).map(func(i: int) -> String:
				return "%d %s" % [info.player(i).number, info.player(i).last] if i < 28 and info.player(i) else "")
			if not "" in called:
				lines.append("%s,%s,%s" % [row.code, unit, ",".join(called)])
	return {"teams.json": JSON.stringify({"teams": teams}), "players.csv": "\n".join(men), "lines.csv": "\n".join(lines)}

## Every finished pack written out as readable files gives the same teams, men, ratings, lines, statistics and colors
func pack_round_trip_tests() -> void:
	var slow := 0
	for pack: RosterPacks.Pack in RosterPacks.all().values():
		if pack.format != RosterPacks.FORMAT:
			continue
		var dir := PLACE + pack.id + "/"
		DirAccess.make_dir_recursive_absolute(dir)
		var files := files_of(pack)
		for name: String in files:
			_write(dir + name, files[name])
		_write(dir + "pack.json", JSON.stringify({"format": 2, "id": pack.id, "set": pack.number, "version": pack.version + 1, "name": pack.name, "tag": pack.tag}))
		var again := RosterPacks.Pack.new()
		var start := Time.get_ticks_usec()
		var wrong := RosterPacks.read(dir, again)
		slow = maxi(slow, Time.get_ticks_usec() - start)
		if wrong != "":
			fail("pack round trip: %s: %s" % [pack.id, wrong])
			continue
		# (the code is also what is shown, where NHL 26-27 had LAK and LA)
		if again.teams != pack.teams or again.codes != pack.teams.map(func(team: Dictionary) -> String: return team.code) or again.data.HOME != pack.data.HOME or again.data.AWAY != pack.data.AWAY:
			fail("pack round trip: %s has other teams or colors" % pack.id)
		for code: String in pack.kits if again.kits.keys() == pack.kits.keys() else ["?"]:
			for part: String in pack.kits.get(code, {"?": 0}):
				if str(again.kits.get(code, {}).get(part)).to_lower() != str(pack.kits.get(code, {}).get(part)).to_lower():
					fail("pack round trip: the %s of %s in %s" % [part, code, pack.id])
		var old := Database.open(pack.data.TEAMS, pack.data.KEY, pack.data.ATT)
		var now := Database.open(again.data.TEAMS, again.data.KEY, again.data.ATT)
		var before := _spaced(pack)
		var after := _spaced(again)
		for t in pack.teams.size():
			var a := old.load_team(t)
			var b := now.load_team(t)
			var found := _told(a, pack, t, before)
			var want := _told(b, again, t, after)
			for key: String in found:
				if found[key] != want[key]:
					var at: int = range(found[key].size()).find_custom(func(i: int) -> bool: return i >= want[key].size() or found[key][i] != want[key][i]) if found[key] is Array else -1
					fail("pack round trip: %s, %s of %s: %s, not %s" % [pack.id, key, a.abbrev, want[key] if at < 0 else want[key].slice(at, at + 1), found[key] if at < 0 else found[key][at]])
					break
	SafeFile.erase(ProjectSettings.globalize_path(PLACE).trim_suffix("/"))
	print("pack round trip: %d packs are the same from readable files; the largest is made in %d ms" % [RosterPacks.all().size(), slow / 1000])

## All that counts of a team, without places in the files
func _told(info: Database.TeamInfo, pack: RosterPacks.Pack, t: int, data: Dictionary) -> Dictionary:
	var at := t * RosterPacks.TEAM_RECORD
	var out := {"names": [pack.teams[t].code, info.city.strip_edges(), info.name], "factors": info.factors, "division": pack.data.TEAMS[at + 0x27], "men": [], "statistics": []}
	var called := func(i: int) -> String: return "%d %s" % [info.player(i).number, info.player(i).last] if i < 28 and info.player(i) else ""
	for place in 28:
		var p := info.player(place)
		if p == null:
			continue
		var ways := PackBuild._ways("goalie" if place > 24 else "skater")
		out.men.append([p.number, p.first, p.last, p.position, p.ratings[0]] + ways.map(func(w: Array) -> int: return p.ratings[w[1]]))
		var c: int = data.KEY.decode_s32(data.TEAMS.decode_s32(at + (0xb0 + (place - 25) * 4 if place > 24 else 0x4c + place * 4)) + 0x28)
		out.statistics.append(range(22 if place > 24 else 18).map(func(i: int) -> int:
			return data.CAREER.decode_s16(c + i * 2) if c + i * 2 + 2 <= data.CAREER.size() else 0))
		for points in [3, 12] if place < 25 else []:
			out.statistics[-1][points] = 0        # (the sum of the two before; one man of the old ones lacks it)
	for unit: String in PackBuild.rules().lines:
		var span: Array = PackBuild.rules().lines[unit]
		var men := Array(info.line_table.slice(span[0], span[0] + span[1])).map(called)
		out[unit] = men if unit != "attackers" else []       # (a few are open in the old ones, and the game fills them)
	return out

# ---------------------------------------------------------------------------------------------

## A pack without a set number has the same one always on this computer, and leagues find it also elsewhere
func pack_number_tests() -> void:
	_sample()
	_sample({"id": "another"})
	_with([PackInstall.home], func() -> void:
		var ids := func() -> Dictionary:
			var out := {}
			for n: int in RosterPacks.all():
				out[RosterPacks.of(n).id] = n
			return out
		var first: Dictionary = ids.call()
		if first.values() != [5, 6]:
			fail("pack numbers: %s" % first)
			return
		var l := League.assemble_league("NUMBERS", RosterSets.league_sources(RosterSets.league_set_of(first.harbor_league), false), [], true, Session.save_block(),
			Session.option_flags, false, MatchSettings.CAM_CLOSE, true, range(6), League.pinfo_create([]), {"conf": 1, "div": 1, "cgames": 1, "dgames": 1})
		l.dir = League.root().path_join("NUMBERS.LP")
		DirAccess.make_dir_recursive_absolute(l.dir)
		if not l.save() or not FileAccess.file_exists(l.dir.path_join("SETS.DB")):
			fail("pack numbers: the league does not note its packs")
		# away and back, while another one comes
		PackInstall.remove(RosterPacks.of(first.another))
		PackInstall.remove(RosterPacks.of(first.harbor_league))
		_sample({"id": "third"})
		RosterPacks.refresh()
		if ids.call() != {"third": 7} or RosterSets.missing_packs(League.open("NUMBERS")) != ["Harbor League"]:
			fail("pack numbers: a new one has the number of one that is away: %s" % ids.call())
		_sample()
		RosterPacks.refresh()
		if ids.call().harbor_league != first.harbor_league:
			fail("pack numbers: it came back as another one: %s" % ids.call())
		# all is forgotten, and the others were first
		PackInstall.remove(RosterPacks.of(first.harbor_league))
		_sample({"id": "another"})
		_forget()
		RosterPacks.all()
		_sample()
		RosterPacks.refresh()
		var now: Dictionary = ids.call()
		var back := League.open("NUMBERS")
		if now.harbor_league == first.harbor_league or RosterSets.source_team(back, 2) != {"set": now.harbor_league, "idx": 2} or not RosterSets.missing_packs(back).is_empty():
			fail("pack numbers: a league has the teams of another pack: %s, %s" % [now, RosterSets.source_team(back, 2)])
		PackInstall.remove(RosterPacks.of(now.harbor_league))
		_forget()
		back = League.open("NUMBERS")
		if RosterSets.missing_packs(back) != ["Harbor League"]:
			fail("pack numbers: a league does not know which pack it lacks: %s" % [RosterSets.missing_packs(back)])
		SafeFile.erase(ProjectSettings.globalize_path(l.dir)))
	print("pack numbers: given here, kept, and known by ID elsewhere")

## The notes of a league name its packs also when they are not here, and a number that a finished pack took meanwhile stays its own
func pack_note_tests() -> void:
	_with([PackInstall.home], func() -> void:
		var bar := RosterPacks.number_for("bar_league", "Bar")
		var rset := PackedByteArray([2, 0, 5, 0, 1, 6, 0])
		var noted := JSON.stringify({"5": {"id": "foo_league", "name": "Foo"}, "6": {"id": "bar_league", "name": "Bar"}}).to_utf8_buffer()
		var here := RosterSets.renumber(rset, noted)
		var again := RosterSets.note_sets(here)
		if bar != 5 or Array(here) != [2, 0, 6, 0, 1, 5, 0] or RosterSets.renumber(here, again) != here \
				or JSON.parse_string(again.get_string_from_utf8()) != {"6": {"id": "foo_league", "name": "Foo"}, "5": {"id": "bar_league", "name": "Bar"}} or RosterSets.roster_set_name(here[2]) != "Foo":
			fail("pack notes: two packs that are not here: %s, then %s by %s" % [here, RosterSets.renumber(here, again), again.get_string_from_utf8()])
		_forget()
		_sample()
		RosterPacks.refresh()
		PackInstall.remove(RosterPacks.of(5))
		var to := PackInstall.home + "two_towns/"
		_copy(KEPT + "two_towns/", to)
		var info: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(to + "pack.json"))
		_write(to + "pack.json", JSON.stringify(info.merged({"set": 5}, true)))
		_sample()
		for i in 2:
			RosterPacks.refresh()
			if RosterPacks.all().keys() != [5, 6] or RosterPacks.of(5).id != "two_towns" or RosterPacks.of(6).id != "harbor_league":
				fail("pack notes: one of two packs is gone: %s %s" % [RosterPacks.all().keys(), RosterPacks.problems]))
	print("pack notes: packs that are not here keep their names")

## The player's changes to the version that came with the game wait while a newer one is there, and only those to the newer one go with it
func pack_edits_tests() -> void:
	var store := RosterSets.Store
	_sample({"id": "came_along", "set": 60, "version": 3}, PLACE)
	_with([PLACE, PackInstall.home], func() -> void:
		var path := store.generated_overlay_path(60)
		var edit := func() -> void:
			DirAccess.make_dir_recursive_absolute(path)
			for n: String in store.FILE_NAMES:
				var f := FileAccess.open(path.path_join(n.to_lower() + ".db"), FileAccess.WRITE)
				f.store_buffer(RosterPacks.of(60).data[n])
				f.close()
			_write(path.path_join(store.MADE_FROM), RosterPacks.digest(60))
		for case: Array in [["to the older one", true, false, true], ["to the newer one", false, true, false], ["to both, as the players are the same", true, true, true]]:
			if case[1]:
				edit.call()
			var dir := _sample({"id": "came_along", "version": 4})
			if case[0] != "to both, as the players are the same":
				_write(dir + "players.csv", FileAccess.get_file_as_string(SAMPLE + "players.csv").replace(",90,", ",95,"))
			RosterPacks.refresh()
			if not case[1]:
				edit.call()
			var pack := RosterPacks.of(60)
			if pack.version != 4 or store.is_edited(60) != case[2] or PackInstall.takes_edits(pack) != (case[2] and not case[3]):
				fail("pack edits: %s: version %d, edited %s, they go %s" % [case[0], pack.version, store.is_edited(60), PackInstall.takes_edits(pack)])
			PackInstall.remove(pack)
			if RosterPacks.of(60).version != 3 or store.is_edited(60) != case[3] or DirAccess.dir_exists_absolute(path) != case[3]:
				fail("pack edits: %s: afterwards they are there: %s" % [case[0], store.is_edited(60)])
			store.forget(60))
	print("pack edits: those to the game's own version come back with it")

## From another player comes the set that he offered, and no pack of looks under its ID
func pack_offered_tests() -> void:
	async_ok = true
	async_deadline = Time.get_ticks_msec() + 60000
	var kept := RosterPacks.places
	RosterPacks.places = [PackInstall.home]
	_forget()
	var dir := ProjectSettings.globalize_path(_sample({}, PLACE))
	_write(dir + "pack.json", JSON.stringify({"format": 2, "id": "harbor_league", "name": "Looks", "version": 1, "needs": ["looks"], "for": RosterSets.ORIGINAL_ID}))
	await PackInstall.install(dir, "harbor_league")
	if PackInstall.problem != "unfit" or not RosterPacks.looks.is_empty():
		fail("offered packs: looks came in its place: \"%s\"" % PackInstall.problem)
	await PackInstall.install(dir)
	if PackInstall.problem != "" or RosterPacks.looks.size() != 1:
		fail("offered packs: the player's own looks: \"%s\" %s" % [PackInstall.problem, PackInstall.detail])
	for place: String in [PLACE, PackInstall.home]:
		SafeFile.erase(ProjectSettings.globalize_path(place).trim_suffix("/"))
	RosterPacks.places = kept
	_forget()
	PackInstall.problem = ""
	PackInstall.last = {}
	async_ok = false
	print("offered packs: a set only")

## A newer version that the player installs comes before the one of the game, and goes again
func pack_newer_tests() -> void:
	async_ok = true
	async_deadline = Time.get_ticks_msec() + 60000
	var kept := RosterPacks.places
	RosterPacks.places = [PLACE, PackInstall.home]
	_sample({"id": "came_along", "set": 60, "version": 3}, PLACE)
	_forget()
	var zip := func(info: Dictionary, without := []) -> String:
		var path := ProjectSettings.globalize_path("user://newer.zip")
		var dir := _sample(info.merged({"id": "came_along"}), "user://zipped/", without)
		var packer := ZIPPacker.new()
		packer.open(path)
		for file in Array(DirAccess.get_files_at(dir)) + Array(DirAccess.get_files_at(dir + "logos")).map(func(n: String) -> String: return "logos/" + n):
			packer.start_file("came_along/" + file)
			packer.write_file(FileAccess.get_file_as_bytes(dir + file))
			packer.close_file()
		packer.close()
		SafeFile.erase(ProjectSettings.globalize_path("user://zipped"))
		return path
	var now := func() -> Array:
		var pack := RosterPacks.of(60)
		return [pack.version, pack.over, PackInstall.is_own(pack)] if pack else []
	for version in [1, 3]:
		await PackInstall.install(zip.call({"version": version}))
		if PackInstall.problem != "older" or now.call() != [3, -1, false] or "version 3" not in PackInstall.detail:
			fail("newer packs: version %d in place of the game's 3: %s %s" % [version, PackInstall.problem, now.call()])
	await PackInstall.install(zip.call({"version": 4}))          # (it does not say its set number)
	if PackInstall.problem != "" or now.call() != [4, 3, true] or PackInstall.last.number != 60 or PackInstall.last.before != 3 or RosterPacks.all().size() != 1:
		fail("newer packs: not in place of the game's: %s %s %s %s" % [PackInstall.problem, PackInstall.detail, now.call(), PackInstall.last])
	await PackInstall.install(zip.call({"version": 5, "set": 60}))
	if now.call() != [5, 3, true]:
		fail("newer packs: no update of the player's own: %s %s" % [PackInstall.problem, now.call()])
	PackInstall.remove(RosterPacks.of(60))
	if now.call() != [3, -1, false] or not RosterPacks.unused.is_empty():
		fail("newer packs: the game's own is not back: %s" % [now.call()])
	# a later build brings one that is newer than the player's
	await PackInstall.install(zip.call({"version": 4}))
	_sample({"id": "came_along", "set": 60, "version": 6}, PLACE)
	RosterPacks.refresh()
	if now.call() != [6, -1, false] or RosterPacks.unused.size() != 1 or RosterPacks.unused[0].version != 4:
		fail("newer packs: a newer one of the game: %s, %d wait" % [now.call(), RosterPacks.unused.size()])
	RosterPacks.choose("came_along", true)
	if now.call() != [4, 6, true]:
		fail("newer packs: the player's choice does not count: %s" % [now.call()])
	PackInstall.remove(RosterPacks.of(60))
	if now.call() != [6, -1, false]:
		fail("newer packs: after the choice: %s" % [now.call()])
	# a pack that a text editor made, and a broken one of it
	await PackInstall.install(zip.call({"id": "came_along", "version": 7, "needs": ["moon-hockey"]}))
	if PackInstall.problem != "unfit" or now.call() != [6, -1, false]:
		fail("newer packs: one for a later game: %s" % PackInstall.problem)
	DirAccess.remove_absolute(ProjectSettings.globalize_path("user://newer.zip"))
	for place: String in [PLACE, PackInstall.home]:
		SafeFile.erase(ProjectSettings.globalize_path(place).trim_suffix("/"))
	RosterPacks.places = kept
	_forget()
	PackInstall.problem = ""
	PackInstall.last = {}
	async_ok = false
	print("newer packs: in place of the game's own, and back")

## Online such a pack goes by its ID: each computer has its own number for it
func pack_online_tests() -> void:
	_sample()
	_with([RosterPacks.places[0], PackInstall.home], func() -> void:
		var here := OnlineMatch.pick_with_pack({"set": 5, "team": 3})
		var bare := func(said: Dictionary) -> Dictionary:       # as from somebody whose team could not be told
			var out := said.duplicate()
			out.erase("roster")
			out.erase("rosters")
			return out
		here = bare.call(here)
		if here != {"set": "harbor_league", "team": 3, "pack": RosterPacks.digest(5)}:
			fail("packs online: the pick says %s" % here)
		var choice := OnlineMatch.with_packs({"set_home": 5, "home": 1, "set_away": INTERNATIONAL_2627, "away": 0})
		choice = bare.call(choice)
		if choice.set_home != "harbor_league" or choice.set_away != INTERNATIONAL_2627 or bare.call(OnlineMatch.with_packs(choice)) != choice:
			fail("packs online: the room says %s" % choice)
		var launch := func(pick: Dictionary) -> Dictionary:
			return OnlineMatch.from_launch({"match_caps": {"nhl95": choice}, "slots": [{"slot": 1, "player_id": "a", "mod_offer": {"nhl95": pick}}]})
		# the other computer had another pack before, so that this one has another number
		_sample({"id": "another"})
		_sample({"id": "changed"})
		_write(PackInstall.home + "changed/players.csv", FileAccess.get_file_as_string(SAMPLE + "players.csv").replace(",90,", ",95,"))
		_forget()
		SafeFile.erase(ProjectSettings.globalize_path(PackInstall.home + "harbor_league"))
		RosterPacks.refresh()
		RosterPacks.all()
		var without: Dictionary = launch.call(here)
		if without.missing != [0, 1] or OnlineMatch.missing_pack(1, choice, {"mod_offer": {"nhl95": here}}) != "harbor_league" or OnlineMatch.missing_pack(0, choice, {}) != "harbor_league" \
				or OnlineMatch.with_packs(choice) != choice:
			fail("packs online: a pack that is not here: %s" % [without.missing])
		_sample()
		RosterPacks.refresh()
		var number: int = RosterSets.from_wire("harbor_league")
		var setup: Dictionary = launch.call(here)
		if number == 5 or setup.missing != [] or setup.config.set_home != number or setup.config.set_away != number or setup.config.away != 3 \
				or OnlineMatch.missing_pack(0, choice, {}) != "":
			fail("packs online: number %d, %s against %s" % [number, setup.config.set_home, setup.config.set_away])
		for wrong: Array in [["changed", [1]], ["../up", []], ["", []]]:
			var bad := here.merged({"set": wrong[0]}, true)
			if launch.call(bad).missing != wrong[1]:
				fail("packs online: a pick of \"%s\" passes: %s" % [wrong[0], launch.call(bad).missing]))
	print("packs online: by ID, whatever the number")

## One team as text, for a player without its pack: the same team again, or none at all
func guest_team_tests() -> void:
	_sample()
	_with(RosterPacks.places + [PackInstall.home], func() -> void:
		var longest := 0
		for number: int in RosterPacks.all().keys():
			var pack := RosterPacks.of(number)
			var db := RosterSets.exhibition_database(number)
			for t in pack.teams.size():
				var text := GuestTeam.wrap(number, t)
				longest = maxi(longest, text.length())
				var guest := GuestTeam.take(text, pack.id, pack.digest, t)
				var made := GuestTeam.of(guest)
				if made == null or RosterPacks.of(guest) != made or GuestTeam.facts(RosterSets.exhibition_database(guest).load_team(t)) != GuestTeam.facts(db.load_team(t)):
					fail("guest team: %s of %s is another team (%d letters)" % [pack.codes[t], pack.id, text.length()])
					return
				if RosterSets.logo_index(t, guest) != RosterSets.logo_index(t, number) or RosterSets.roster_set_name(guest) != pack.name \
						or RosterSets.has_starting_lineup_intro(guest) != pack.lineup_intro or made.teams[t].code != pack.teams[t].code:
					fail("guest team: %s of %s looks like another" % [pack.codes[t], pack.id])
				if pack.format == 2 and RosterPacks.kit("%s:%s" % [made.tag, pack.teams[t].code]) != pack.kits.get(pack.teams[t].code, {}):
					fail("guest team: %s has another kit: %s" % [pack.codes[t], RosterPacks.kit("%s:%s" % [made.tag, pack.teams[t].code])])
				if guest in RosterSets.installed() or GuestTeam.take(text, pack.id, pack.digest, t) != guest:
					fail("guest team: in the menus, or made twice")
		# its classic colours are those that the pack has at home
		var tap := GuestTeam.take(GuestTeam.wrap(5, 3), "harbor_league", RosterPacks.digest(5), 3)
		var none := PackedByteArray()
		none.resize(28 * 0x1c0)
		var files := RosterSets.palette_files(none, none, true)
		for side in 2:
			var at: Array = [5, tap].map(func(n: int) -> int: return RosterSets.palette_index(3, n) * 0x1c0)
			if at[0] == at[1] or files[side].slice(at[0], at[0] + 0x1c0) != files[side].slice(at[1], at[1] + 0x1c0):
				fail("guest team: other classic colours, side %d" % side)
		# the pick and the room with it
		var pick := OnlineMatch.pick_with_pack({"set": 5, "team": 3, "cursor": Sim.CURSOR_LABELS.size() - 1, "lines": "0".repeat(96)})
		var choice := OnlineMatch.with_packs({"set_home": 5, "home": 1, "set_away": INTERNATIONAL_2627, "away": 0, "cpu": {"set": INTERNATIONAL_2627, "team": 0, "cursor": 2}})
		if not pick.has("roster") or JSON.stringify({"nhl95": pick}).length() > 2048 or choice.get("rosters", {}).size() != 2 or OnlineMatch.with_packs(choice) != choice:
			fail("guest team: it does not go with the pick and the room")
		if OnlineMatch.pick_from(pick).set != 5 or OnlineMatch.config(choice).set_home != 5:
			fail("guest team: one who has the pack does not play with his own")
		var other := OnlineMatch.with_packs(OnlineMatch.put_team(choice, 0, {"set": 0, "team": 2, "jersey": 0}))
		if other.set_home is String or other.packs.keys() != ["away"] or other.rosters.keys() != ["away"]:
			fail("guest team: the room keeps the team from before: %s" % [other.packs])
		var launch := {"match_caps": {"nhl95": choice}, "slots": [{"slot": 0, "player_id": "a", "mod_offer": {"nhl95": pick}}]}
		var away := RosterSets.exhibition_database(INTERNATIONAL_2627).load_team(0)
		var home := RosterSets.exhibition_database(5).load_team(3)
		# on a computer without any pack
		RosterPacks.places = []
		_forget()
		var setup := OnlineMatch.from_launch(JSON.parse_string(JSON.stringify(launch)))
		OnlineMatch.attach_databases(setup.config)
		if setup.missing != [] or GuestTeam.facts(setup.config.db_home.load_team(3)) != GuestTeam.facts(home) or GuestTeam.facts(setup.config.db_away.load_team(0)) != GuestTeam.facts(away) \
				or setup.config.cursor_away != 2 or RosterSets.installed() != [0]:
			fail("guest team: without the pack: missing %s, %s" % [setup.missing, setup.config])
		if not OnlineMatch.pick_from({"set": setup.config.set_home, "team": 3}).is_empty():
			fail("guest team: a number of this computer means something in a pick")
		_wrong_guests(pick.roster, pick.pack))
	print("guest team: every team of every pack as text and back")

## nothing but the team itself passes, and no text stops the game
func _wrong_guests(text: String, digest: String) -> void:
	var take := func(wrong: String, said := digest, team := 3) -> int: return GuestTeam.take(wrong, "harbor_league", said, team)
	for wrong: Array in [["", digest, 3], ["AAAA", digest, 3], [text.left(-4), digest, 3], [text + "AAAA", digest, 3], [text.replace("A", "*"), digest, 3],
			[text, "", 3], [text, "x".repeat(16), 3], [text, digest, -1], [text, digest, 64], ["A".repeat(100000), digest, 3]]:
		if take.callv(wrong) != -1:
			fail("guest team: %s passes" % [str(wrong).left(60)])
	var bytes := Marshalls.base64_to_raw(text)
	var spot := func(at: int, v: int) -> int:
		var b := bytes.duplicate()
		b[at] = v
		return take.call(Marshalls.raw_to_base64(b))
	# where the line table begins: after three bytes and five names
	var at := 3
	for i in 5:
		at += bytes[at] + 1
	for wrong: Array in [[0, 2, "another form"], [1, 255, "flags"], [2, 40, "no club"], [4, 7, "a letter that is none"], [at, 100, "no first centre"], [at, 25, "a goalie in a line"],
			[at, 200, "a player who is not there"], [at + 1, bytes[at], "one man twice in a line"], [at + 36, 3, "a skater in the net"], [at + 48, 16, "a team rating"],
			[at + 52, 0, "men who are not there"], [at + 55, 255, "29 men"], [at + 56, 100, "number 100"], [at + 57, 71, "a goalie among the skaters"]]:
		if spot.call(wrong[0], wrong[1]) != -1:
			fail("guest team: %s passes" % wrong[2])
	var dice := RandomNumberGenerator.new()
	dice.seed = 95
	var passed := 0
	for i in 250:
		var b := bytes.duplicate()
		for k in dice.randi_range(1, 6):
			b[dice.randi_range(0, b.size() - 1)] = dice.randi_range(0, 255)
		if i % 5 == 0:
			b = b.slice(0, dice.randi_range(0, b.size()))
		var number: int = take.call(Marshalls.raw_to_base64(b))
		if number < 0:
			continue
		passed += 1                        # (another letter in a name, another rating)
		var info := RosterSets.exhibition_database(number).load_team(3)
		if info.skaters.filter(func(m) -> bool: return m != null).size() < 12 or info.player(info.goalie_order[0]) == null or not OnlineMatch.lines_valid(info.line_table, info):
			fail("guest team: a broken one passes")
	# somebody who goes through all the teams there are: the one on the page stays, and there are never many
	var here: int = take.call(text)
	for i in GuestTeam.MOST + 20:
		var b := bytes.duplicate()
		b[-1] = i                          # (a colour)
		if take.call(Marshalls.raw_to_base64(b)) < 0 or take.call(text) != here:
			fail("guest team: number %d is no team any more" % i)
			break
	if GuestTeam.packs.size() > GuestTeam.MOST or GuestTeam.of(here) == null:
		fail("guest team: %d at a time" % GuestTeam.packs.size())
	print("guest team: of 250 damaged ones %d are still a whole team" % passed)
