extends "res://tests/TestSuite.gd"
## Packs of only looks (RosterPacks.looks): logos, faces and masks for the teams of a set that is there, NHL 94-95 too

const SafeFile := preload("res://loaders/SafeFile.gd")
const Faces := preload("res://view/hd/faces.gd")
const Masks := preload("res://view/hd/masks.gd")
const Crests := preload("res://view/hd/crests.gd")
const SAMPLE := "res://maker/sample/harbor_league/"

func _picture(shade: float, side := 64) -> PackedByteArray:
	var img := Image.create_empty(side, side, false, Image.FORMAT_RGBA8)
	img.fill(Color(shade, 0, 0))
	return img.save_png_to_buffer()

func _zip(path: String, files: Dictionary) -> void:
	var zip := ZIPPacker.new()
	zip.open(path)
	for name: String in files:
		zip.start_file(name)
		zip.write_file(files[name])
		zip.close_file()
	zip.close()

func _looks(id: String, of: String, code: String, man: String, goalie: String, shade: float, more := {}) -> Dictionary:
	var info := {"format": 2, "id": id, "name": id, "version": 1, "needs": ["looks"], "for": of, "contents": {"logos": [1, 6], "faces": [1, 120], "masks": [1, 12]}}
	info.merge(more, true)
	return {"pack.json": JSON.stringify(info).to_utf8_buffer(), "names.json": "{}".to_utf8_buffer(), "logos/%s.png" % code: _picture(shade),
		"faces/faces.json": JSON.stringify({"version": 1, "faces": {man: {"file": "a.png", "photo": "a.png"}}}).to_utf8_buffer(), "faces/a.png": _picture(shade),
		"masks/masks.json": JSON.stringify({"version": 1, "masks": {goalie: {"file": "a.png", "shape": "mask"}}}).to_utf8_buffer(), "masks/a.png": _picture(shade)}

func looks_tests() -> void:
	async_ok = true
	async_deadline = Time.get_ticks_msec() + 30000
	var places := RosterPacks.places
	var remembered := ProjectSettings.globalize_path(RosterPacks.removed_file)
	if FileAccess.file_exists(remembered):
		DirAccess.remove_absolute(remembered)
	RosterPacks.places = [SAMPLE.get_base_dir().get_base_dir() + "/", PackInstall.home]
	RosterPacks.refresh()
	Faces.refresh()
	Crests.forget()
	var zip := ProjectSettings.globalize_path("user://looks.zip")
	var install := func(files: Dictionary) -> String:
		_zip(zip, files)
		await PackInstall.install(zip)
		Faces.refresh()
		Crests.forget()
		ClassicLogos.forget()
		return PackInstall.problem
	var harbor: int = RosterPacks.all().keys()[0]
	var team := func(number: int) -> Database.TeamInfo: return RosterSets.exhibition_database(number).load_team(0)
	var owls: Database.TeamInfo = team.call(harbor)
	var bruins: Database.TeamInfo = team.call(RosterSets.ORIGINAL)
	var man := owls.player(0).full_name()
	var goalie := owls.player(25).full_name()
	var digest := RosterPacks.digest(harbor)
	var classic := PackedColorArray()
	for i in 256:
		classic.append(Color8(i, 0, 0))
	var red := func(texture) -> float: return -1.0 if texture == null else snappedf(texture.get_image().get_pixel(0, 0).r, .1)
	var mask := func(called: String, of: Database.TeamInfo) -> float:
		var found := Masks.find(called, of)
		return -1.0 if found[0].is_empty() else red.call(Faces.picture(found[0].file, found[1]))

	# for a pack
	var wrong: String = await install.call(_looks("harbor_looks", "harbor_league", "OWL", man.to_lower(), goalie.to_lower(), 1.0))
	var last := PackInstall.last
	if wrong != "" or RosterPacks.looks.size() != 1 or RosterPacks.all().size() != 1 or last.get("number") != harbor or last.get("looks") != true:
		fail("looks: not installed: %s %s %s" % [wrong, PackInstall.detail, last])
		_done(places, zip)
		return
	if red.call(Faces.photo(man, owls)) != 1.0 or not Faces.has(man, owls) or Faces.has(man, bruins) or mask.call(goalie, owls) != 1.0 or mask.call(goalie, bruins) == 1.0:
		fail("looks: the wrong men have a new face or mask")
	var tag: String = RosterPacks.of(harbor).tag
	if not Crests.find(tag + "-OWL", true).begins_with(PackInstall.home + "harbor_looks/") or Crests.find(tag + "-BRK", true).begins_with(PackInstall.home) or Crests.find("NHL95-BOS", true).begins_with(PackInstall.home):
		fail("looks: the wrong teams have a new logo: %s" % Crests.find(tag + "-OWL", true))
	for place in ["ice", "box", "crest"]:
		var found := ClassicLogos.pick(0, harbor, place, classic)
		if found[2] == null or found[2].get_pixel(found[2].get_width() / 2, found[2].get_height() / 2).r < .9:
			fail("looks: the classic graphics have no new logo: %s" % place)
	if RosterPacks.digest(harbor) != digest or RosterPacks.digest(RosterSets.ORIGINAL) != "":
		fail("looks: they change what a match is played with")
	# another for the same teams comes before it, and what it has not is the older one's
	wrong = await install.call(_looks("a_later", "harbor_league", "BRK", man.to_lower(), "nobody", .5))
	if wrong != "" or RosterPacks.looks.map(func(p): return p.id) != ["a_later", "harbor_looks"] or red.call(Faces.photo(man, owls)) != .5 or mask.call(goalie, owls) != 1.0:
		fail("looks: the later ones do not come first: %s %s" % [wrong, RosterPacks.looks.map(func(p): return p.id)])

	# for NHL 94-95
	var bruin := bruins.player(0).full_name()
	var keeper := bruins.player(25).full_name()
	var files := _looks("old_looks", RosterSets.ORIGINAL_ID, "BOS", bruin.to_lower(), keeper.to_lower(), 1.0)
	files["logos/BOS-chest-dark.png"] = _picture(1.0)
	wrong = await install.call(files)
	if wrong != "" or PackInstall.last.get("number") != RosterSets.ORIGINAL or red.call(Faces.photo(bruin, bruins)) != 1.0 or mask.call(keeper, bruins) != 1.0 or Faces.photo(bruin, owls) != null and red.call(Faces.photo(bruin, owls)) == 1.0:
		fail("looks: NHL 94-95 does not wear its own: %s %s" % [wrong, PackInstall.detail])
	if not Crests.own("", "BOS", false).begins_with(PackInstall.home + "old_looks/") or not Crests.find("BOS-chest", true).ends_with("old_looks/logos/BOS-chest-dark.png") or Crests.own("", "BUF", false).begins_with(PackInstall.home):
		fail("looks: NHL 94-95 has the wrong logos: %s" % Crests.own("", "BOS", false))
	for t in 2:
		var found := ClassicLogos.pick(t, RosterSets.ORIGINAL, "ice", classic)
		if (found[2] != null) != (t == 0) or (t == 1 and found[0] != 1):
			fail("looks: the classic ice of team %d: %s" % [t, found])
		var crest := ClassicLogos.crest(RosterSets.exhibition_database(RosterSets.ORIGINAL).load_team(t), classic)
		if (crest[1] != null) != (t == 0) or (t == 1 and crest[0] == ""):
			fail("looks: the scoreboard of team %d: %s" % [t, crest])

	# an update, one for teams that are not here, and those that are refused
	files = _looks("old_looks", RosterSets.ORIGINAL_ID, "BOS", bruin.to_lower(), keeper.to_lower(), .5, {"version": 2})
	wrong = await install.call(files)
	if wrong != "" or PackInstall.last.get("before") != 1 or red.call(Faces.photo(bruin, bruins)) != .5:
		fail("looks: no update: %s" % wrong)
	wrong = await install.call(_looks("far_looks", "not_here", "OWL", "a", "b", 1.0))
	if wrong != "" or PackInstall.last.get("number") != -1 or RosterPacks.set_of_looks(RosterPacks.looks[0]) != -1:
		fail("looks: for teams that are not here: %s %s" % [wrong, PackInstall.last])
	for bad: Array in [["harbor_league", "nhl9495", {"version": 9}], ["same", "same", {}], ["bad_looks", "../x", {}], ["bad_looks", "nhl9495", {"format": 1}]]:
		wrong = await install.call(_looks(bad[0], bad[1], "OWL", "a", "b", 1.0, bad[2]))
		if wrong != "unfit" or RosterPacks.looks.size() != 4 or RosterPacks.all().size() != 1:
			fail("looks: %s is not refused: %s" % [bad, wrong])
	# gone again, and nothing of it stays
	for pack: RosterPacks.Pack in RosterPacks.looks.duplicate():
		PackInstall.remove(pack)
	Faces.refresh()
	Crests.forget()
	if not RosterPacks.looks.is_empty() or Faces.photo(man, owls) != null or Crests.find(tag + "-OWL", true).begins_with(PackInstall.home) or RosterPacks.removed().values().any(func(r): return r.id.ends_with("looks")):
		fail("looks: something stays")

	# what the league maker gets to know of the sets
	var names = JSON.parse_string(SetNames.text())
	if names.get("nhl95_names") != 1 or names.sets.map(func(s): return s.set) != [RosterSets.ORIGINAL_ID, "harbor_league"]:
		fail("looks: the names of the sets: %s" % names.sets.map(func(s): return s.set))
	else:
		var first: Array = names.sets.map(func(s): return s.teams[0])
		if names.sets[0].teams.size() != 26 or first[0].code != "BOS" or first[0].name != "Boston Bruins" or first[1].name != "Northport Owls" or first[1].men.size() != 22 \
				or first[1].men[0] != [owls.player(0).first, owls.player(0).last, float(owls.player(0).number), owls.player(0).position] or first[1].size() != 4:
			fail("looks: the teams for the page: %s, %s" % [names.sets[0].teams.size(), first.map(func(t): return [t.code, t.name, t.men.size(), t.men[0]])])
	_done(places, zip)
	print("looks: new logos, faces and masks for teams that are there")

func _done(places: Array, zip: String) -> void:
	PackInstall.last = {}
	PackInstall.problem = ""
	DirAccess.remove_absolute(zip)
	SafeFile.erase(ProjectSettings.globalize_path(PackInstall.home).trim_suffix("/"))
	var remembered := ProjectSettings.globalize_path(RosterPacks.removed_file)
	if FileAccess.file_exists(remembered):
		DirAccess.remove_absolute(remembered)
	RosterPacks.places = places
	RosterPacks.refresh()
	Faces.refresh()
	Crests.forget()
	ClassicLogos.forget()
	async_ok = false
