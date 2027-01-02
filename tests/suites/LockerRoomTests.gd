extends "res://tests/TestSuite.gd"
## LockerRoomTests: the front menu's hub, matchup, Options, lists and line editor (frontend/LockerRoom.gd)
## and what LockerView paints of them.

const ROOM_PAGES := ["hub", "match", "season", "load", "options", "extras", "packs"]

const SafeFile := preload("res://loaders/SafeFile.gd")

## the page's side of the HD graphics (tools/web/hd.js): nothing is here until a test says so
class _RoomSite extends RefCounted:
	var state := "ready"
	var problem := ""
	var mounting := ""
	var wants := []                # the sets it was told to fetch, each time
	var come := []                 # those that are here
	var done := 0                  # of the shared one, in percent
	var mounted := []
	func want(sets: String) -> void: wants.append(sets.split("\n", false))
	func here(set_name: String) -> bool: return set_name in come
	func percent(_set: String) -> int: return done
	func files(set_name: String) -> String:
		return {"core": "stage5/none.bin\nlive/none.bin", "nhl9495": "faces/none.webp",
			"here/logos": "packs/here/logos/none.webp", "here/faces": "packs/here/faces/none.webp"}.get(set_name, "")
	func mount(_folder: String, names: String) -> void:
		mounted.append(names.split("\n"))
		mounting = "busy"

## a MenuSheet without a tree, to paint a page on and look at it
class Paper extends RefCounted:
	var front := FrontEnd.new()
	var sheet: MenuSheet
	func _init(gf: Node) -> void:
		front.ui = Ui.new()
		sheet = front.sheet
		sheet.opened = true
		sheet._veil = ColorRect.new()
		sheet.v.rows_root = Node2D.new()
		var data: PackedByteArray = gf.read("indus030.vfn")
		sheet.v.font = Vfn.parse(data) if not data.is_empty() else null
	## paints the page; what of it is off the screen or under the keys, "" when it fits
	func wrong(p: Dictionary) -> String:
		for n in sheet.v.rows_root.get_children():
			n.free()
		sheet.page(p)
		for h in sheet.v.hits:
			var r: Rect2i = h["rect"]
			if r.position.x < 0 or r.position.y < 0 or r.end.x > MenuView.W or r.end.y > (MenuView.H if h["a"] == "hint" else MenuPaint.BAR_Y):
				return "%s %s at %s" % [h["a"], h["b"], r]
		for n in sheet.v.rows_root.get_children():
			if n is Sprite2D and not n.centered:
				var end: Vector2 = n.position + n.texture.get_size()
				if n.position.x < 0 or end.x > MenuView.W or end.y > MenuView.H or (n.position.y < MenuPaint.BAR_Y and end.y > MenuPaint.BAR_Y):
					return "a text at %s to %s" % [n.position, end]
		return ""
	func hits(what: String) -> Array:
		return sheet.v.hits.filter(func(h): return h["a"] == what).map(func(h): return h["b"])
	func done() -> void:
		sheet._veil.free()
		sheet.v.rows_root.free()
		front.ui.free()
		front.free()

class _RoomLeagues extends RefCounted:
	var deleted: Array = []
	func delete_save(kind: int, name: String) -> bool:
		deleted.append([kind, name])
		return true

class _RoomFe extends RefCounted:
	var ui := Ui.new()
	var fonts := {}
	var leagues := _RoomLeagues.new()
	var loop_name := ""
	var desk_toggle := false
	var music := true
	func save_game_set() -> void: pass
	func loop_playing() -> bool: return music
	func play_loop(_n: String, _v: int = 0x4c) -> void: music = true
	func stop_loop() -> void: music = false
	func bank(_n: String) -> Shpi: return null

## a FrontMenu whose matches, workflows and screens are only noted down
class _RoomFm extends FM:
	var did: Array = []
	var list: Array = []
	var holds := ""
	func device_profile() -> String:
		return holds
	func start_exhibition() -> int:
		did.append("match")
		return 0
	func launch_panel() -> int:
		did.append({MODE_PLAYOFFS: "New Playoffs", MODE_LEAGUE: "New League"}[mode])
		return 0
	func open_saved() -> int:
		did.append(saved[saved_hub.current_index()]["name"])
		return 0
	func open_screen(name: String) -> void:
		did.append(name)
	func rebuild_saved() -> void:
		saved = list.duplicate()
		saved_hub = MenuHub.new(null)
		saved_hub.open(saved_menu(saved))

func _room(names: Array = ["One", "Two", "Three"]) -> _RoomFm:
	var fm := _RoomFm.new(_RoomFe.new())
	var teams := []
	for i in 28:
		teams.append([i, "Team %02d" % i])
	fm.ex = {"teams": teams}
	for k in 2:
		fm.ex[["home", "away"][k]] = {"controller": "CPU", "goalie": 1, "skaters": 5, "team_pos": 3 + k, "jersey": k,
			"cursor": 1, "lock": 0, "lock_player": 0, "drop_pass": 0, "pass_hesitation": 0, "shot_hesitation": 0}
	fm.profiles_cache = names
	fm.rebuild_columns()
	fm.rebuild_saved()
	fm.locker = LockerRoom.new(fm)
	fm.locker.set_profiles(names.map(func(n):
		var p := ControllerProfiles.default_profile(n)
		p["actions"]["a"]["key"] = KEY_F5
		return p))
	return fm

func _room_done(fm: _RoomFm) -> void:
	fm.ui.free()

func _press(fm: _RoomFm, actions: String) -> int:
	var code := 0
	for a in actions.split(" ", false):
		code = await fm.locker.input(a)
	return code

func locker_room_tests() -> void:
	var flags := Session.option_flags
	var rebounds := MatchSettings.goalie_rebounds
	var sets := [Session.exhibition_set_for(0), Session.exhibition_set_for(1)]
	var league_set := Session.league_set
	var device := Session.sound_device
	Session.option_flags = Session.default_block().decode_u32(0x59) | 0x40
	Session.sound_device = 0
	await _room_routes()
	await _room_sets()
	await _room_jerseys()
	await _room_sides()
	await _room_settings()
	await _room_questions()
	await _room_lists()
	await _room_lines()
	await _room_without_online()
	_room_keys()
	_room_memory()
	_room_texts()
	_room_controllers()
	await _room_hd()
	await _room_hd_sets()
	await _room_packs()
	_room_logos()
	await _room_paint()
	Session.option_flags = flags
	MatchSettings.goalie_rebounds = rebounds
	Session.set_exhibition_set(0, sets[0])
	Session.set_exhibition_set(1, sets[1])
	Session.league_set = league_set
	Session.sound_device = device

## the matchup: the page keys on a team's row, or the arrows on its card, change the set the team is
## from, for that side only; each side finds the team it had from a set again
func _room_sets() -> void:
	Session.set_exhibition_set(0, 0)
	Session.set_exhibition_set(1, 0)
	var fm := _room()
	fm.ex["teams_home"] = fm._load_side_set(0, 0)
	fm.ex["teams_away"] = fm._load_side_set(1, 0)
	if fm.ex["teams_home"].is_empty():
		_room_done(fm)
		return
	var room := fm.locker
	await _press(fm, "confirm next")
	if Session.exhibition_sets != [0, 0]:
		fail("the page keys change a set away from the teams")
	await _press(fm, "south")
	var home := room.team_name(0)
	var away := room.team_name(1)
	if room.hints()[1] != ["change", "Team"] or room.hints()[2][0] != "page":
		fail("the keys of a team's row: %s" % [room.hints()])
	await _press(fm, "next")
	if Session.exhibition_sets != [1, 0] or room.team_name(1) != away or room.sel != 0:
		fail("another set for the home team: %s %s" % [Session.exhibition_sets, room.team_name(1)])
	await _press(fm, "east")
	var second := room.team_name(0)
	await _press(fm, "prev")
	if Session.exhibition_sets != [0, 0] or room.team_name(0) != home:
		fail("back in the first set the team is %s, not %s" % [room.team_name(0), home])
	await _press(fm, "next")
	if room.team_name(0) != second:
		fail("the second set forgot %s for %s" % [second, room.team_name(0)])
	await room.click({"a": "set_west", "b": 1})
	if Session.exhibition_sets != [1, RosterSets.installed()[-1]] or room.sel != 1:
		fail("the arrow on the away card: %s" % [Session.exhibition_sets])
	Session.set_exhibition_set(0, 0)
	Session.set_exhibition_set(1, 0)
	_room_done(fm)
	print("locker room: a team's set ok")

## the matchup: a row for each team's jersey, or a click on its player, changes what that team wears
func _room_jerseys() -> void:
	var fm := _room()
	var room := fm.locker
	var worn := func() -> Array: return [fm.ex["home"]["jersey"], fm.ex["away"]["jersey"]]
	var first: Array = worn.call()
	await _press(fm, "confirm south south south")
	if first != [0, 1] or room.current()["label"] != "Home team's jersey" or room.current()["value"] != "Home":
		fail("the home team's jersey: %s, %s" % [first, room.current()])
	await _press(fm, "east")
	if worn.call() != [1, 1] or room.current()["value"] != "Away":
		fail("the home team does not change its jersey: %s" % [worn.call()])
	await _press(fm, "south confirm")
	if worn.call() != [1, 0] or room.current()["label"] != "Away team's jersey" or room.current()["value"] != "Home":
		fail("the away team does not change its jersey: %s, %s" % [worn.call(), room.current()])
	await room.click({"a": "kit", "b": 0})
	if worn.call() != [0, 0] or room.sel != 2:
		fail("a click on the home team's player: %s, row %d" % [worn.call(), room.sel])
	if not KitPreview.alike([10, 0, 0], [10, 0, 0]) or KitPreview.alike([10, 0, 0], [10, 0, 1]):
		fail("a team's two jerseys are told apart wrongly")
	_room_done(fm)
	print("locker room: jerseys ok")

## the presses the design promises from the hub
func _room_routes() -> void:
	var fm := _room()
	await _press(fm, "start")
	if fm.did != ["match"]:
		fail("START on the hub does not start the match: %s" % [fm.did])
	fm.did.clear()
	await _press(fm, "confirm confirm")
	if fm.did != ["match"]:
		fail("confirm twice does not start the match: %s" % [fm.did])
	_room_done(fm)
	fm = _room()
	await _press(fm, "confirm south south east start")
	if fm.did != ["match"] or fm.ex["away"]["team_pos"] != 5 or fm.ex["home"]["team_pos"] != 3:
		fail("another away team is not five presses away: %s %s" % [fm.did, fm.ex["away"]["team_pos"]])
	_room_done(fm)
	fm = _room()
	await _press(fm, "south south south south confirm next next next next next south east")
	if Session.option_flags & 0x40 or fm.fe.music:
		fail("the music is not off after twelve presses")
	Session.option_flags |= 0x40
	_room_done(fm)
	fm = _room()
	await _press(fm, "south south confirm")
	if fm.did != ["online"]:
		fail("Online is not three presses away: %s" % [fm.did])
	_room_done(fm)
	print("locker room: the promised routes ok")

## HD graphics: one switch among the settings of the screen, which tells how far a browser's pictures are
func _room_hd() -> void:
	var fm := _room()
	var room := fm.locker
	room.go("extras")
	if room.rows().any(func(r): return str(r["act"]).begins_with("hd")):
		fail("Extras still has the HD graphics: %s" % [room.rows()])
	room.back()
	room.go("options")
	room.tab = LockerRoom.TABS.find_custom(func(t): return t[0] == LockerRoom.SCREEN)
	room.sel = room.rows().size() - 1
	var site := _RoomSite.new()
	DirAccess.remove_absolute(HdDownload.SETTINGS)
	HdDownload.reset(site)
	if room.current()["act"] != "hd_on" or room.current()["value"] != "On" or "0 %" not in room.current()["help"]:
		fail("a new player's HD graphics are not on and on their way: %s" % [room.current()])
	site.done = 50
	if not room.hd_moved() or "50 %" not in room.current()["help"]:
		fail("the switch does not show how far the pictures are: %s" % [room.current()])
	room.rows()
	if room.hd_moved():
		fail("the switch is painted again without a change")
	for why in [["network", "by itself"], ["space", "no room"]]:
		site.problem = why[0]
		if not room.hd_moved() or why[1] not in room.current()["help"]:
			fail("the switch does not tell of %s: %s" % [why[0], room.current()])
	site.problem = ""
	site.done = 100
	if "%" in room.current()["help"]:
		fail("the switch speaks of a download that is done: %s" % [room.current()])
	await _press(fm, "west")
	HdDownload._wanted = -1        # as on the next visit
	if HdDownload.wanted() or room.current()["value"] != "Off":
		fail("the HD graphics cannot be turned off for good")
	await _press(fm, "confirm")
	if not HdDownload.wanted() or room.current()["value"] != "On":
		fail("the HD graphics cannot be turned on again")
	# a copy of the game without the pictures
	site.state = "absent"
	var root := HdAssets.root
	HdAssets.root = ProjectSettings.globalize_path("user://no-hd")
	if room.rows()[-1]["enabled"] or room.rows()[-1]["value"] != "Off" or "without" not in room.rows()[-1]["help"]:
		fail("the switch without any pictures: %s" % [room.rows()[-1]])
	HdAssets.root = root
	HdDownload.reset()
	DirAccess.remove_absolute(HdDownload.SETTINGS)
	_room_done(fm)
	print("locker room: the switch of the HD graphics ok")

## a browser fetches the shared pictures by itself, and those of a roster pack when somebody picks it
func _room_hd_sets() -> void:
	async_ok = true                # it waits for real frames
	async_deadline = Time.get_ticks_msec() + 30000
	var packs := RosterPacks.all()
	RosterPacks._packs = packs.duplicate()
	var made := func(id: String, tag: String, number: int, also := "", dir := "res://packs/") -> RosterPacks.Pack:
		var pack := RosterPacks.Pack.new()
		pack.id = id
		pack.tag = tag
		pack.logos_also = also
		pack.dir = dir + id + "/"
		RosterPacks._packs[number] = pack
		return pack
	var here: RosterPacks.Pack = made.call("here", "HERE", 90)
	made.call("lender", "LEND", 91)
	made.call("borrower", "BORR", 92, "LEND")
	made.call("own", "OWN", 93, "", "user://packs/")
	var site := _RoomSite.new()
	HdDownload.reset(site)
	HdDownload._wanted = 1
	HdDownload.arrived()
	HdDownload.arrived()
	if site.wants != [PackedStringArray(["core", "nhl9495"])]:
		fail("a new visitor's browser is told to fetch %s" % [site.wants])
	# a menu that stays on a team picks its pack; a player's own pack has its pictures
	const Crests := preload("res://view/hd/crests.gd")
	Crests.find("LEND-AAA", true)
	OS.delay_msec(150)
	Crests.find("OWN-AAA", true)
	HdDownload.arrived()
	HdDownload.linger = 0
	HdDownload.arrived()
	if site.wants.size() != 1:
		fail("a pack that the player only went past is fetched: %s" % [site.wants])
	Crests.find("HERE-AAA", true)
	Crests.find("OWN-AAA", true)
	HdDownload.arrived()
	if site.wants[-1] != PackedStringArray(["here/logos", "core", "nhl9495", "here/faces"]):
		fail("a picked pack is not fetched: %s" % [site.wants])
	Crests.find("BORR-AAA", true)
	HdDownload.arrived()
	if site.wants[-1].slice(0, 3) != PackedStringArray(["here/logos", "borrower/logos", "lender/logos"]):
		fail("the pack whose logos another one wears is not fetched: %s" % [site.wants[-1]])
	# with HD off only the logos for the menus
	HdDownload._wanted = 0
	HdDownload.arrived()
	if site.wants[-1] != PackedStringArray(["here/logos", "borrower/logos", "lender/logos"]):
		fail("with the HD graphics off the browser fetches %s" % [site.wants[-1]])
	if await HdDownload.mount(runner, [90]):
		fail("a match is in HD although it is off")
	HdDownload.reset(site)
	HdDownload._wanted = 1
	HdDownload.need(here)
	# the menus get the logos and the man in the jersey, each once, and hear of it
	site.come = ["here/logos", "core"]
	var came := []
	for step in 6:
		came.append(HdDownload.arrived())
		if site.mounting == "busy" and step % 2 == 1:
			site.mounting = "done"
	if came.count(true) != 2 or site.mounted != [PackedStringArray(["packs/here/logos/none.webp"]), PackedStringArray(["live/none.bin"])] or not HdDownload.menu_here():
		fail("the menus' pictures: %s %s" % [came, site.mounted])
	# a match waits a moment for what is missing, then goes without it
	site.mounted.clear()
	site.come = ["core"]
	var began := Time.get_ticks_msec()
	var slow := [null]
	var run := func() -> void: slow[0] = await HdDownload.mount(runner, [90], 5.0)
	run.call()
	while site.mounted.is_empty() and Time.get_ticks_msec() - began < 1000:
		await runner.process_frame
		if Time.get_ticks_msec() - began > 200:
			site.problem = "network"
	site.mounting = "done"
	while slow[0] == null:
		await runner.process_frame
	if slow[0] != true or site.mounted != [PackedStringArray(["stage5/none.bin", "live/none.bin"])] or Time.get_ticks_msec() - began > 3000:
		fail("a match without a pack's faces: %s %s" % [slow, site.mounted])
	site.problem = ""
	site.come = ["here/logos", "here/faces", "nhl9495"]
	began = Time.get_ticks_msec()
	if await HdDownload.mount(runner, [90], 0.3) or Time.get_ticks_msec() - began > 2000:
		fail("a match without the shared pictures does not start in classic graphics at once")
	HdDownload.reset()
	RosterPacks._packs = packs
	async_ok = false
	print("locker room: the pictures of the HD graphics come by themselves ok")

func _zip(path: String, files: Dictionary) -> void:
	var zip := ZIPPacker.new()
	zip.open(path)
	for name in files:
		zip.start_file(name)
		zip.write_file(files[name])
		zip.close_file()
	zip.close()

func _sha256(data: PackedByteArray) -> String:
	var hash := HashingContext.new()
	hash.start(HashingContext.HASH_SHA256)
	hash.update(data)
	return hash.finish().hex_encode()

## stands in for window.nhl95Packs (tools/web/packs.js)
class _MakerPage extends RefCounted:
	var state := ""
	var handed := true
	var zip := ""
	var opened := 0

	func take(path: String, _most: int) -> void:
		handed = false
		DirAccess.copy_absolute(zip, path)
		state = "here"

	func make(_names: String) -> void:
		opened += 1

## roster packs: installed from a zip, replaced by a newer one, removed again; a bad one harms nothing
func _room_packs() -> void:
	async_ok = true                # it waits for real frames
	async_deadline = Time.get_ticks_msec() + 60000
	var places := RosterPacks.places
	var from: String = places[0] + "intl2627/"
	RosterPacks.places = [places[0], PackInstall.home]
	RosterPacks.refresh()
	var zip := ProjectSettings.globalize_path("user://pack.zip")
	var at := PackInstall.home + "my_league/"
	var picture := Image.create_empty(8, 6, false, Image.FORMAT_RGBA8).save_png_to_buffer()
	var made := func(info := {}, more := {}, folder := "my_league/") -> void:
		var files := {}
		for n: String in RosterPacks.file_names().filter(func(file): return FileAccess.file_exists(from + file)):
			files[folder + n] = FileAccess.get_file_as_bytes(from + n)
		var all: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(from + "pack.json"))
		all.merge({"id": "my_league", "set": 40, "version": 1, "name": "My League", "tag": "MY", "short": "MINE"}, true)
		all.merge(info, true)
		files[folder + "pack.json"] = JSON.stringify(all).to_utf8_buffer()
		files[folder + "logos/MY-CAN.png"] = picture
		files[folder + "faces/faces.json"] = '{"version": 1, "faces": {"a man": {"file": "a-man.png"}}}'.to_utf8_buffer()
		files[folder + "faces/a-man.png"] = picture
		files[folder + "masks/masks.json"] = '{"version": 1, "masks": {"a goalie": {"file": "a-goalie.png"}}}'.to_utf8_buffer()
		files[folder + "masks/a-goalie.png"] = picture
		for n: String in more:
			files.erase(folder + n)
			if more[n] != null:
				files[folder + n] = more[n]
		_zip(zip, files)
	var fm := _room()
	fm.locker.go("extras")
	fm.locker.go("packs")
	# those that came with the game stay
	if fm.locker.rows().size() != 1 + RosterPacks.all().size() or fm.locker.rows().any(func(r): return r["act"] == "pack"):
		fail("roster packs: the page: %s" % [fm.locker.rows()])
	# each tells what it holds; what a pack says wrongly is left out
	for r in fm.locker.rows().slice(1):
		if r["kind"] != "text" or not r["enabled"] or r["facts"] != LockerRoom.pack_facts(RosterPacks.of(r["at"])):
			fail("roster packs: a row does not tell what the pack holds: %s" % r)
	made.call({"contents": {"logos": [6, 7], "faces": [12, 151], "masks": [9, 2], "jerseys": "all", "statistics": [-1, 4], "more": [1, 2]}},
		{"run.gd": picture, "faces/run.svg": picture, "logos/../../outside.png": picture, "logos/.hidden.png": picture})
	PackInstall.install(zip)
	fm.locker.packs_moved()
	await _press(fm, "escape start confirm south escape")
	if not PackInstall.busy or fm.locker.page != "packs" or not fm.did.is_empty() or not fm.locker.hints().is_empty():
		fail("roster packs: the menu can be left meanwhile: %s %s" % [fm.locker.page, fm.did])
	while PackInstall.busy:
		await runner.process_frame
	fm.locker.packs_moved()
	if PackInstall.problem != "" or RosterPacks.of(40) == null or not FileAccess.file_exists(at + "logos/MY-CAN.png") or fm.locker.note_head != "My League":
		fail("roster packs: not installed: %s %s %s" % [PackInstall.problem, PackInstall.detail, fm.locker.note])
	elif LockerRoom.pack_facts(RosterPacks.of(40)) != [["Version", "1"], ["Logos", "6/7"], ["Player faces", "12/151"]]:
		fail("roster packs: what it holds: %s" % [LockerRoom.pack_facts(RosterPacks.of(40))])
	if not FileAccess.file_exists(at + "faces/a-man.png") or not FileAccess.file_exists(at + "faces/faces.json"):
		fail("roster packs: its faces are not installed")
	if not FileAccess.file_exists(at + "masks/a-goalie.png") or not FileAccess.file_exists(at + "masks/masks.json"):
		fail("roster packs: its masks are not installed")
	if FileAccess.file_exists(at + "run.gd") or FileAccess.file_exists(at + "faces/run.svg") or FileAccess.file_exists("user://outside.png") or FileAccess.file_exists(at + "logos/.hidden.png"):
		fail("roster packs: more is written than belongs to a pack")
	# a bad one: the reason, and the one that is there stays as it was
	var huge := picture.duplicate()
	huge[18] = 0x40                # 16392 pixels wide
	var text := func(s: String) -> PackedByteArray: return s.to_utf8_buffer()
	for bad in [["file", {}, {"pack.json": null}], ["unfit", {}, {"pack.json": text.call("{")}], ["unfit", {"format": 9}, {}],
			["unfit", {}, {"key.db": text.call("x")}], ["unfit", {}, {"key.db": null}], ["unfit", {"id": "../up"}, {}], ["unfit", {"set": 3}, {}, "number"],
			["older", {"id": "intl2627", "set": 4}, {}], ["picture", {}, {"logos/MY-CAN.png": text.call("no picture, although it is long enough")}],
			["picture", {}, {"logos/MY-CAN.png": huge}], ["picture", {}, {"faces/a-man.png": huge}], ["unfit", {}, {"faces/faces.json": text.call("[]")}],
			["picture", {}, {"masks/a-goalie.png": huge}], ["unfit", {}, {"masks/masks.json": text.call("{\"faces\": {}}")}], ["unfit", {"name": "N".repeat(40)}, {}]]:
		made.call(bad[1], bad[2])
		await PackInstall.install(zip)
		var want: String = bad[3] if bad.size() > 3 else bad[0]
		if PackInstall.problem != want or RosterPacks.of(40) == null or RosterPacks.of(40).version != 1 or not PackInstall.last.is_empty() \
				or DirAccess.dir_exists_absolute("user://packs.new") or fm.locker._pack_trouble() == "":
			fail("roster packs: a bad one (%s) gives \"%s\" %s" % [bad, PackInstall.problem, PackInstall.detail])
	made.call({"id": "other"})
	await PackInstall.install(zip)
	if PackInstall.problem != "number" or RosterPacks.of(40).id != "my_league":
		fail("roster packs: another one takes the number: %s" % PackInstall.problem)
	# a damaged download: no byte of it may crash or harm anything
	made.call({"contents": {"faces": [12, 151]}})
	var whole := FileAccess.get_file_as_bytes(zip)
	for i in 40:
		var hurt := whole.duplicate()
		if i < 20:
			hurt[hash(i) % hurt.size()] ^= 0x55
		else:
			hurt.resize(hash(i) % hurt.size())
		var f := FileAccess.open(zip, FileAccess.WRITE)
		f.store_buffer(hurt)
		f.close()
		await PackInstall.install(zip)
		if RosterPacks.of(40) == null:
			fail("roster packs: damage %d harms the pack that is there" % i)
			break
	# a newer version with other players; a zip without a folder in it does as well
	var game := SaveGame.saves_dir().path_join("OLDPACK.NHL")
	SaveGame.write(game, {"version": SaveGame.VERSION, "settings": Session.save_block(), "sim": {"x": 1},
		"opts": {"set_home": 40, "set_away": 0, "pack_home": RosterPacks.digest(40), "pack_away": ""}})
	fm.list = [{"kind": 0, "name": "OLDPACK"}]
	fm.rebuild_saved()
	var career := FileAccess.get_file_as_bytes(from + "career.db")
	career[0] ^= 1
	var sums: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(from + "pack.json")).files
	sums["career.db"] = _sha256(career)
	made.call({"version": 2, "files": sums, "contents": {"logos": [7, 7], "faces": [0, 10]}}, {"logos/MY-CAN.png": null, "career.db": career, "faces/faces.json": null, "faces/a-man.png": null, "masks/masks.json": null, "masks/a-goalie.png": null}, "")
	# (with changes to it from the Central Registry, which were to the older one)
	var registry := preload("res://frontend/CentralRegistryModel.gd").new()
	var changed = registry.load_set(40)
	var team = changed.team(0)
	var edit = changed.player_edit(team.player(0))
	edit.set_number(range(99, 0, -1).filter(func(n): return not (team.skaters + team.goalies).any(func(p): return p != null and p.number == n))[0])
	if not edit.commit()["ok"] or not registry.save_set(40)["ok"] or "Your changes to its players in the Central Registry go with it." not in fm.locker._pack_users(40):
		fail("roster packs: the question does not tell of the changes that go with a pack")
	PackInstall.install(zip)
	fm.locker.packs_moved()
	while PackInstall.busy:
		await runner.process_frame
	fm.locker.packs_moved()
	if RosterPacks.of(40).version != 2 or PackInstall.last.get("before") != 1 or FileAccess.file_exists(at + "logos/MY-CAN.png") or "version 1" not in fm.locker.note:
		fail("roster packs: no update: %s %s" % [PackInstall.problem, fm.locker.note])
	if not FileAccess.file_exists(at + "faces/a-man.png") or not FileAccess.file_exists(at + "faces/faces.json"):
		fail("roster packs: a newer version without faces takes away those that were there")
	elif LockerRoom.pack_facts(RosterPacks.of(40)) != [["Version", "2"], ["Logos", "7/7"], ["Player faces", "10/10"]]:
		fail("roster packs: the faces that stay are not counted: %s" % [LockerRoom.pack_facts(RosterPacks.of(40))])
	if not FileAccess.file_exists(at + "masks/a-goalie.png") or not FileAccess.file_exists(at + "masks/masks.json"):
		fail("roster packs: a newer version without masks takes away those that were there")
	if "were to version 1 and no longer count" not in fm.locker.note:
		fail("roster packs: an update does not tell of the changes that were to the older one: %s" % fm.locker.note)
	if "OLDPACK" not in fm.locker.note or fm.locker._pack_users(40) != ["The faces of its players go with it.", "Cannot go on without it: OLDPACK."]:
		fail("roster packs: a saved game with the older version is not told of: %s" % fm.locker.note)
	var told: Array = GameScreens.pack_problem(SaveGame.read(game)["opts"])
	if told.size() != 3 or "another version of My League" not in told[1] or not GameScreens.pack_problem({"set_home": 40, "set_away": 1}).is_empty():
		fail("roster packs: a saved game goes on with other players: %s" % [told])
	DirAccess.remove_absolute(game)
	fm.list = []
	fm.rebuild_saved()
	# one that has taken all faces and masks out says so with empty lists
	made.call({"version": 3}, {"faces/faces.json": text.call('{"version": 1, "faces": {}}'), "faces/a-man.png": null, "masks/masks.json": text.call('{"version": 1, "masks": {}}'), "masks/a-goalie.png": null})
	await PackInstall.install(zip)
	if RosterPacks.of(40).version != 3 or FileAccess.file_exists(at + "faces/a-man.png") or FileAccess.file_exists(at + "masks/a-goalie.png"):
		fail("roster packs: faces and masks that were taken out are still there: %s" % PackInstall.problem)
	# an update that was cut off
	DirAccess.make_dir_recursive_absolute("user://packs.old")
	DirAccess.rename_absolute(at.trim_suffix("/"), "user://packs.old/my_league")
	RosterPacks.refresh()
	if RosterPacks.of(40) == null or DirAccess.dir_exists_absolute("user://packs.old"):
		fail("roster packs: an update that was cut off loses the pack")
	# Safari unpacks it by itself
	var folder := ProjectSettings.globalize_path("user://unpacked/my_league")
	DirAccess.make_dir_recursive_absolute(folder.get_base_dir())
	DirAccess.rename_absolute(at.trim_suffix("/"), folder)
	RosterPacks.refresh()
	await PackInstall.install(folder)
	if PackInstall.problem != "" or RosterPacks.of(40) == null:
		fail("roster packs: the unpacked one is not installed: %s %s" % [PackInstall.problem, PackInstall.detail])
	# removed: a side with a team of it has the original teams, a league knows what it lacks
	var l := League.assemble_league("MYPACK", RosterSets.league_sources(RosterSets.league_set_of(40), false), [0], true, Session.save_block(),
		Session.option_flags, false, MatchSettings.CAM_CLOSE, true, range(7), League.pinfo_create([0]), {"conf": 1, "div": 1, "cgames": 1, "dgames": 1})
	Session.set_exhibition_set(1, 40)
	fm._switch_roster_set(1)
	fm.locker.sel = fm.locker.rows().find_custom(func(r): return r["act"] == "pack")
	await _press(fm, "confirm confirm")
	if RosterPacks.of(40) == null:
		fail("roster packs: removed although the answer was no")
	await _press(fm, "confirm east confirm")
	if RosterPacks.of(40) != null or DirAccess.dir_exists_absolute(at) or Session.exhibition_set_for(1) != 0 or fm._side_teams(1).is_empty():
		fail("roster packs: not removed: set %d" % Session.exhibition_set_for(1))
	if l == null or RosterSets.missing_packs(l) != ["My League"] or not RosterSets.is_missed(40) or RosterSets.set_id(40) != "my_league":
		fail("roster packs: a league does not know what it lacks: %s" % [RosterSets.missing_packs(l)])
	# a newer version in place of one that came with the game, which comes back; then the game brings a newer one
	var page := func() -> Array: return fm.locker.rows().map(func(r): return [r["act"], r["label"], r["value"]])
	var came: Array = page.call()
	var theirs: int = RosterPacks.of(INTERNATIONAL_2627).version
	made.call({"id": "intl2627", "set": 4, "version": theirs + 1, "name": "My Internationals", "tag": "INT"}, {}, "intl2627/")
	await PackInstall.install(zip)
	fm.locker.sel = fm.locker.rows().find_custom(func(r): return r["act"] == "pack")
	if fm.locker.sel < 0 or "version %d, which came with the game" % theirs not in fm.locker.current()["help"] \
			or fm.locker._pack_users(4) != ["Version %d, which came with the game, takes its place." % theirs]:
		fail("roster packs: a newer one of the game's own: %s %s" % [PackInstall.problem, page.call()])
	RosterPacks.of(INTERNATIONAL_2627).version = theirs       # as if the game's were as new
	var waits := RosterPacks.of(INTERNATIONAL_2627)
	RosterPacks._packs[INTERNATIONAL_2627] = RosterPacks.unused[0]
	RosterPacks.unused = [waits]
	fm.locker.sel = fm.locker.rows().find_custom(func(r): return r["act"] == "pack_unused")
	await _press(fm, "confirm east confirm")
	if RosterPacks.of(INTERNATIONAL_2627).name != "My Internationals":
		fail("roster packs: the player's own version is not chosen: %s" % [page.call()])
	fm.locker.sel = fm.locker.rows().find_custom(func(r): return r["act"] == "pack")
	await _press(fm, "confirm east confirm")
	if page.call() != came:
		fail("roster packs: the game's own did not come back: %s" % [page.call()])
	# one from the league maker's page: installed from wherever the menu is, and its teams are chosen
	var home := [Session.exhibition_sets.duplicate(), Session.home_team, Session.away_team]
	made.call({"version": 5})
	var page_of := _MakerPage.new()
	page_of.zip = zip
	PackInstall._site = page_of
	fm.locker.back()
	fm.locker.back()
	fm.locker.go("options")
	fm.locker.packs_moved()
	for i in 600:
		await runner.process_frame
		fm.locker.packs_moved()
		if fm.locker.page == "match":
			break
	if fm.locker.page != "match" or fm.locker.note_head != "My League" or fm.locker.current().get("act") != "start" or Session.exhibition_sets != [40, 40] \
			or fm.locker.team_name(0) == fm.locker.team_name(1) or page_of.handed or fm.locker.stack.size() != 1:
		fail("roster packs: one of the maker's page is not ready to play: %s %s %s" % [fm.locker.page, fm.locker.note_head, PackInstall.problem])
	fm.locker.back()
	fm.locker.go("extras")
	fm.locker.go("packs")
	fm.locker.sel = fm.locker.rows().find_custom(func(r): return r["act"] == "pack_make")
	await _press(fm, "confirm")
	if page_of.opened != 1:
		fail("roster packs: League maker does not open the page")
	PackInstall._site = null
	PackInstall.remove(RosterPacks.of(40))
	fm.packs_changed()
	if fm.locker.rows().any(func(r): return r["act"] == "pack_make"):
		fail("roster packs: League maker is there without a page")
	Session.exhibition_sets = home[0]
	Session.home_team = home[1]
	Session.away_team = home[2]
	# a folder that cannot be used is told and can go
	DirAccess.make_dir_recursive_absolute(at)
	var f := FileAccess.open(at + "pack.json", FileAccess.WRITE)
	f.store_string("{")
	f.close()
	RosterPacks.refresh()
	fm.locker.sel = fm.locker.rows().find_custom(func(r): return r["act"] == "pack_broken")
	await _press(fm, "confirm east confirm")
	if DirAccess.dir_exists_absolute(at):
		fail("roster packs: a broken one cannot be removed")
	_room_done(fm)
	DirAccess.remove_absolute(zip)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(RosterPacks.removed_file))
	SafeFile.erase(folder.get_base_dir())
	PackInstall.problem = ""
	PackInstall.last = {}
	RosterPacks.places = places
	RosterPacks.refresh()
	async_ok = false
	print("locker room: roster packs come, are replaced and go")

## a side has one controller, a controller one side
func _room_sides() -> void:
	var fm := _room()
	var room := fm.locker
	var sides := func() -> Array: return [fm.ex["home"]["controller"], fm.ex["away"]["controller"]]
	await _press(fm, "confirm south south south south south")     # Face off -> Home, Away, their jerseys, One
	if room.current().get("label", "") != "One" or room.current()["value"] != "Not playing":
		fail("the first controller does not start in the middle: %s" % room.current())
	await _press(fm, "west west")
	if sides.call() != ["One", "CPU"]:
		fail("a controller slid left is not at home: %s" % [sides.call()])
	await _press(fm, "east east east")
	if sides.call() != ["CPU", "One"]:
		fail("a controller slid across is not away: %s" % [sides.call()])
	await _press(fm, "south east")
	if sides.call() != ["CPU", "Two"] or room.place_of("One") != 1:
		fail("the second controller did not take the side over: %s" % [sides.call()])
	await _press(fm, "north west")
	if sides.call() != ["One", "Two"]:
		fail("two controllers do not get a side each: %s" % [sides.call()])
	await _press(fm, "confirm")
	if sides.call() != ["CPU", "Two"]:
		fail("confirm does not move the controller on: %s" % [sides.call()])
	# alone, the device in hand takes the side of the one human; two humans keep theirs
	fm.holds = "One"
	await _press(fm, "escape confirm")
	if sides.call() != ["CPU", "One"]:
		fail("the device in hand did not take the side: %s" % [sides.call()])
	room.put("Two", 0)
	fm.holds = "Three"
	await _press(fm, "escape start")
	if sides.call() != ["Two", "One"]:
		fail("a third device pushed a player out: %s" % [sides.call()])
	# (as after a restart: GAME.SET knows two played, or nobody) the one who starts the game plays in it
	var wants := func(home: String, away: String, pads: Array, keys: Array, mine: String, want: Array) -> void:
		room.here = {}
		for n in pads:
			room.here[n] = true
		for n in keys:
			room.here[n] = false
		fm.ex["home"]["controller"] = home
		fm.ex["away"]["controller"] = away
		fm.holds = mine
		room.take_side()
		if sides.call() != want:
			fail("%s against %s, started with %s: %s" % [home, away, mine, sides.call()])
	wants.call("CPU", "CPU", ["Two"], ["One"], "Two", ["Two", "CPU"])
	wants.call("One", "Three", ["Two"], ["One"], "Two", ["One", "Two"])       # Three is away
	wants.call("One", "Three", ["Two"], ["One", "Three"], "Two", ["Two", "Three"])
	wants.call("One", "Three", ["Two", "Three"], ["One"], "Two", ["One", "Three"])
	wants.call("Two", "Three", ["Two", "Three"], ["One"], "One", ["Two", "Three"])
	wants.call("One", "Two", ["Two"], ["One"], "Two", ["One", "Two"])
	wants.call("CPU", "CPU", ["Two"], ["One"], "", ["CPU", "CPU"])
	room.put("One", 1)
	room.put("Three", 1)
	room.put("Two", 2)
	# a profile with nothing bound cannot play, unless it already has a side
	var bare := ["One", "Two"].map(func(n): return ControllerProfiles.default_profile(n))
	room.set_profiles(bare)
	if room.tokens != PackedStringArray(["Two"]):
		fail("the controllers to choose from are wrong: %s" % [room.tokens])
	# pads that are away, and nobody has keys: one of them can play, with the keyboard
	var away := ["Four", "Five"].map(func(n):
		var p := ControllerProfiles.default_profile(n)
		p["actions"]["a"]["joy"] = JOY_BUTTON_A
		return p)
	room.set_profiles(away)
	if room.tokens != PackedStringArray(["Four"]):
		fail("the keyboard is not one player's when the pads are away: %s" % [room.tokens])
	_room_done(fm)
	print("locker room: side picking ok")

## every setting of the columns is on exactly one page, changes there and goes back to its original
func _room_settings() -> void:
	MatchSettings.goalie_rebounds = 1
	var fm := _room()
	var room := fm.locker
	var shown := {}
	for t in LockerRoom.TABS:
		for name in t[2]:
			var k := "%d %s" % [t[1], name]
			if shown.has(k):
				fail("the setting %s is on two pages" % k)
			shown[k] = true
			if not LockerRoom.ABOUT.has(name) or LockerRoom.ABOUT[name][1] == "":
				fail("the setting %s says nothing about itself" % name)
	for col in 3:
		var entries: Array = (fm.cols[col] as MenuHub).current_menu().entries
		for i in entries.size():
			var name: String = entries[i].text if col == 0 or i != FrontLineEditor.LE_ROW else LockerRoom.EDIT_LINES
			if col > 0 and i == LockerRoom.CONTROLLER_ROW:
				if name != "Controller":
					fail("the row the matchup stands for is %s" % name)
			elif not shown.has("%d %s" % [col, name]):
				fail("the setting %d %s is on no page" % [col, name])
	MatchSettings.goalie_rebounds = 0
	fm.rebuild_columns()
	await _press(fm, "south south south south confirm")
	for t in LockerRoom.TABS.size():
		room.tab = t
		for i in room.rows().size():
			room.sel = i
			var r := room.current()
			if r["kind"] != "value" or not r["enabled"]:
				continue
			await _press(fm, "special")
			var original: String = room.current()["value"]
			await _press(fm, "east")
			var changed: String = room.current()["value"]
			if changed == original and r["act"] != "Set":   # (the sets need their databases)
				fail("%s does not change with right" % r["act"])
			if room.current()["act"] != r["act"]:
				fail("the selection left %s when it changed" % r["act"])
			await _press(fm, "special")
			if room.original_of(LockerRoom.TABS[t][1], r["act"]) >= 0 and room.current()["value"] != original:
				fail("%s did not go back to %s but %s" % [r["act"], original, room.current()["value"]])
	# the rows of the custom rebounds come and go with it
	room.tab = 2
	room.sel = 1
	var before := room.rows().size()
	await _press(fm, "east")
	if before != 2 or room.rows().size() != 11 or room.sel != 1:
		fail("Custom does not show its percentages: %d -> %d rows" % [before, room.rows().size()])
	await _press(fm, "special")
	_room_done(fm)
	print("locker room: settings pages ok")

## quitting and deleting ask first, with the harmless answer selected
func _room_questions() -> void:
	var fm := _room()
	if await _press(fm, "escape confirm") != 0 or await _press(fm, "escape escape") != 0 or not fm.locker.ask.is_empty():
		fail("back and confirm on the hub leave the game")
	if await _press(fm, "escape east confirm") != 1:
		fail("the answer Exit does not leave the game")
	fm.list = [{"kind": 0, "name": "GAME"}, {"kind": 2, "name": "LIGA"}]
	fm.locker.ask = {}
	await _press(fm, "south south south confirm south special confirm")
	if not fm.fe.leagues.deleted.is_empty():
		fail("confirm on the question deleted: %s" % [fm.fe.leagues.deleted])
	await _press(fm, "special west confirm")
	if fm.fe.leagues.deleted != [[2, "LIGA"]] or not fm.locker.ask.is_empty():
		fail("the wrong save was deleted: %s" % [fm.fe.leagues.deleted])
	if await _press(fm, "start") != 0 or not fm.did.is_empty():
		fail("START on Load game starts a match")
	_room_done(fm)
	print("locker room: questions ok")

func _room_lists() -> void:
	var fm := _room()
	fm.list = [{"kind": 0, "name": "GAME"}, {"kind": 1, "name": "CUP"}, {"kind": 2, "name": "LIGA"}]
	await _press(fm, "south confirm confirm south confirm south confirm south confirm")
	if fm.did != ["New Playoffs", "New League", "CUP", "LIGA"]:
		fail("Season opens the wrong things: %s" % [fm.did])
	await _press(fm, "north north")
	var was := Session.league_set
	await _press(fm, "east")
	if Session.league_set == was or fm.locker.current()["act"] != "new_league":
		fail("left and right do not choose the kind of league")
	fm.did.clear()
	await _press(fm, "escape south south confirm confirm")
	if fm.did != ["GAME"] or fm.locker.page != "load":
		fail("Load game opens the wrong save: %s" % [fm.did])
	# a list that lost its saves meanwhile still has a page
	fm.list = []
	fm.rebuild_saved()
	fm.locker.clamp_sel()
	if await _press(fm, "confirm special north east escape") != 0 or fm.locker.page != "hub":
		fail("an empty Load game cannot be left")
	fm.did.clear()
	await _press(fm, "south south south confirm south")     # past the roster packs
	for i in LockerRoom.EXTRAS.size():
		await _press(fm, "confirm south")
	if fm.did != LockerRoom.EXTRAS.map(func(e): return e[0]):
		fail("Extras opens the wrong screens: %s" % [fm.did])
	_room_done(fm)
	print("locker room: season, saves and extras ok")

## without a server to play on the menu has no Online, and nothing speaks of it
func _room_without_online() -> void:
	var fm := _room()
	var with := fm.locker.rows().map(func(r): return r["act"])
	LockerRoom.online = false
	var without := fm.locker.rows().map(func(r): return r["act"])
	# in a browser it has Play a friend in that place instead, and never both
	LockerRoom.friend = true
	var browser := fm.locker.rows().map(func(r): return r["act"])
	LockerRoom.online = true
	var site := fm.locker.rows().map(func(r): return r["act"])
	LockerRoom.friend = false
	LockerRoom.online = false
	fm.did.clear()
	await _press(fm, "south south confirm")
	LockerRoom.online = true
	var friend := with.map(func(a): return "friend" if a == "online" else a)
	if browser != friend or site != with:
		fail("Play a friend in the menu: %s without a server, %s with one" % [browser, site])
	with.erase("online")
	if with != without or without.size() != LockerRoom.HUB.size() - 2:
		fail("the menu without a server: %s" % [without])
	elif fm.locker.page != "load":
		fail("without a server the menu opens %s" % fm.locker.page)
	_room_done(fm)
	print("locker room: the menu without Online ok")

func _room_lines() -> void:
	var fm := _room()
	var room := fm.locker
	var ed := ExLineEdit.new(0)
	ed.load_team(3, _le_fake_info(), _le_fake_lt(), _le_fake_lt())
	fm.le[0] = ed
	await _press(fm, "south south south south confirm next next next north confirm")
	if room.page != "lines" or ed.cursor != 1 or ed.attr == 0:
		fail("Edit lines does not open on the first player: %s %d" % [room.page, ed.cursor])
	for i in ExLineEdit.ATTRS.size() + 1:
		await _press(fm, "west")
		if ed.attr == 0:
			fail("the hidden attribute is shown as one")
	var was := ed.lt.duplicate()
	await _press(fm, "confirm south escape")
	if room.page != "lines" or ed.lt != was or ed.mode != "normal":
		fail("a cancelled replacement changed something")
	await _press(fm, "confirm")
	var new: int = ed.sub_candidates()[0]
	await _press(fm, "confirm")
	if ed.lt == was or int(ed.lt[0]) != new or ed.cursor < 0 or Session.line_override.get(0) != ed.lt:
		fail("the replacement is not on the line: %s" % [ed.lt])
	await _press(fm, "special confirm")
	if ed.lt != was or room.note == "" or ed.options >= 0:
		fail("the original lines did not come back")
	await _press(fm, "escape")
	if room.page != "options" or room.current()["act"] != "lines" or ed.cursor >= 0:
		fail("Edit lines does not go back to its row: %s" % room.page)
	Session.line_override.erase(0)
	Session.scratches.erase(0)
	fm.le[0] = null
	_room_done(fm)
	print("locker room: edit lines ok")

## the bar names the keys of the device in use; a letter the player has bound is not the menu's
func _room_keys() -> void:
	var fm := _room()
	var room := fm.locker
	var p := ControllerProfiles.default_profile("P")
	fm.menu_in.profile = p
	if room.key_name("page") != "Q/E" or room.key_name("start") != "Space" or room.key_name("special") != "Del" \
			or room.extra_action(0x71) != "prev" or room.extra_action(0x45) != "next":
		fail("the free keys are not the menu's")
	p["actions"]["a"]["key"] = KEY_Q
	p["actions"]["b"]["key"] = KEY_X
	if room.key_name("page") != "PgUp/PgDn" or room.extra_action(0x71) != "" or room.key_name("special") != "X" \
			or room.extra_action(0x4900) != "prev":
		fail("a bound key is taken by the menu")
	fm.ui.last_pad = true
	for case in [["ps", "Cross", "Options"], ["xbox", "A", "Menu"], ["", "Enter", "Space"]]:
		fm.ui.pad_kind = case[0]
		if room.key_name("confirm") != case[1] or room.key_name("start") != case[2]:
			fail("the keys of a %s pad are wrong" % case[0])
	# L1, R1 and START reach the menu
	for case in [[JOY_BUTTON_LEFT_SHOULDER, "prev"], [JOY_BUTTON_RIGHT_SHOULDER, "next"]]:
		var e := InputEventJoypadButton.new()
		e.button_index = case[0]
		e.pressed = true
		e.device = 40
		fm.ui._input(e)
		if fm._locker_action(fm.ui.getkey()) != case[1]:
			fail("the shoulder button %d is not %s" % case)
	var st := InputEventJoypadButton.new()
	st.button_index = JOY_BUTTON_START
	st.pressed = true
	st.device = 40
	fm.ui._input(st)
	if not fm.ui.pad_start:
		fail("START does not reach the menu")
	# the pad stays the device in use while the mouse rests, whatever the picture under it does
	var rest := InputEventMouseMotion.new()
	rest.position = Vector2(300, 200)
	fm.ui._input(rest)
	if not fm.ui.mouse_moved or fm.ui.last_pad:
		fail("a moved mouse is not noticed")
	fm.ui._input(st)
	fm.ui.mouse_moved = false
	fm.ui.px = 10
	fm.ui._input(rest)
	if fm.ui.mouse_moved or not fm.ui.last_pad:
		fail("a resting mouse took over from the pad")
	_room_done(fm)
	print("locker room: keys and hints ok")

const CHOICES_TMP := "user://exhibition_test.cfg"

## the exhibition's teams and rows come back at the next start; a damaged file gives what is there
func _room_memory() -> void:
	var fm := _room()
	fm.ex["home"].merge({"team_pos": 7, "jersey": 1, "skaters": 3, "cursor": 2, "drop_pass": 1, "lock": 7}, true)
	fm.ex["away"].merge({"team_pos": 12, "shot_hesitation": 1, "goalie": 0}, true)
	var want := [fm.ex["home"].duplicate(), fm.ex["away"].duplicate()]
	fm.save_exhibition(CHOICES_TMP)
	var again := _room()
	again.load_exhibition(CHOICES_TMP)
	for k in 2:
		var got: Dictionary = again.ex[["home", "away"][k]]
		for key in FrontMenu.KEPT + ["team_pos"]:
			if got[key] != want[k][key] and not (key == "goalie" and OS.has_environment("NHL_MANUAL_GOALIE")):
				fail("the exhibition forgot %s of side %d: %s, not %s" % [key, k, got[key], want[k][key]])
	var cfg := ConfigFile.new()
	cfg.load(CHOICES_TMP)
	cfg.set_value("exhibition", "home_team", 999)
	cfg.set_value("exhibition", "home_skaters", 77)
	cfg.set_value("exhibition", "home_cursor", -4)
	cfg.save(CHOICES_TMP)
	again.load_exhibition(CHOICES_TMP)
	var home: Dictionary = again.ex["home"]
	if home["team_pos"] != 0 or home["skaters"] != 5 or home["cursor"] != 0:
		fail("damaged choices are taken as they are: %s" % [home])
	DirAccess.remove_absolute(CHOICES_TMP)
	_room_done(fm)
	_room_done(again)
	print("locker room: the exhibition's choices are kept ok")

## one name for each setting, in sentence case, with a help text; every row has one
func _room_texts() -> void:
	var fm := _room()
	const SettingText := preload("res://frontend/SettingText.gd")
	for id in FrontMenu.setting_specs().map(func(e): return e[0]) + FrontMenu.TEAM_ROWS + InGameMenu.SETTING_ROWS:
		if not SettingText.ABOUT.has(id) or SettingText.help_of(id) == "":
			fail("the setting %s has no text" % id)
	var names := SettingText.ABOUT.values().map(func(t): return t[0])
	names.append_array(InGameMenu.PAGES.values().reduce(func(all, p): return all + p, []).map(func(e): return e[1]))
	for n in names:
		for word in str(n).split(" ").slice(1):
			if word.length() > 1 and word != word.to_lower() and word != word.to_upper():
				fail("'%s' is not in sentence case" % n)
	for t in [["Camera", "Fixed Width Far", "Fixed width far"], ["Injuries", "Very Low", "Very low"], ["Position Lock", "LW", "LW"],
			["Controller", "CPU", "Computer"], ["Controller", "Big Mike", "Big Mike"], ["Team", "New York", "New York"],
			["Pass Speed", "1.3x", "1.3x"], ["Cursor", "number&position", "Number and position"]]:
		if SettingText.value_of(t[0], t[1]) != t[2]:
			fail("the value '%s' reads '%s'" % [t[1], SettingText.value_of(t[0], t[1])])
	_room_done(fm)
	print("locker room: setting names ok")

## the black of a team logo (colour 0) is solid on the cards; only colour 255 is a hole
func _room_logos() -> void:
	var shape := Shpi.Shape.new()
	shape.width = 2
	shape.height = 2
	shape.pixels = PackedByteArray([255, 0, 0, 7])
	var pal := PackedColorArray()
	pal.resize(256)
	pal.fill(Color.WHITE)
	pal[0] = Color.BLACK
	pal[255] = Color.MAGENTA
	var img := LockerView._cut_out(shape, pal).get_image()
	if img.get_pixel(0, 0).a != 0.0 or img.get_pixel(1, 0) != Color.BLACK or img.get_pixel(0, 1) != Color.BLACK \
			or img.get_pixel(1, 1) != Color.WHITE:
		fail("a team logo has holes or a background")
	# a logo file fills the card's space at twice its size, whatever its shape
	for size in [Vector2i(1000, 100), Vector2i(20, 80)]:
		var fitted := LockerView._fitted(Image.create_empty(size.x, size.y, false, Image.FORMAT_RGBA8)).get_size() / 2.0
		if fitted.x > LockerView.LOGO.x or fitted.y > LockerView.LOGO.y \
				or (fitted.x < LockerView.LOGO.x and fitted.y < LockerView.LOGO.y):
			fail("a logo file of %s takes %s on a card" % [size, fitted])
	print("locker room: team logos ok")

## the Controllers page in all its states: fits the screen, the keys of the device are named, the
## mouse chooses inside a list by moving and in the other list only by a click
func _room_controllers() -> void:
	var gf := _make_gf()
	var paper := Paper.new(gf)
	var cs := ControlSetup.new()
	for i in 14:
		cs.profiles.append(ControllerProfiles.default_profile("WWWWWWWWWWWWWWWW%d" % i))
	cs.profiles[13]["pad"] = {"assigned": true, "name": "A wireless controller with a very long name of its own"}
	for pad in [false, true]:
		paper.front.ui.last_pad = pad
		for at in cs.profiles.size():
			cs.profile_idx = at
			for col in 2:
				cs.focus_col = col
				var bad := paper.wrong(cs.page(pad))
				if bad != "" or not at in paper.hits("profile") or paper.hits("action").size() != ControllerProfiles.ACTIONS.size() + 1:
					fail("controllers: profile %d, list %d: %s" % [at, col, bad])
		cs.focus_col = 0
		cs.begin_create()
		cs.entry_text = "W".repeat(ControlSetup.ENTRY_MAX)
		if paper.wrong(cs.page(pad)) != "" or (cs.hints(pad)[0][1] == "Letter") != pad:
			fail("controllers: the name entry: %s" % paper.wrong(cs.page(pad)))
		cs.entry_cancel()
		cs.notice = "Cannot delete the last usable profile"
		if paper.wrong(cs.page(pad)) != "":
			fail("controllers: the notice: %s" % paper.wrong(cs.page(pad)))
	cs.focus_col = 1
	cs.action_idx = 4
	cs.begin_rebind()
	var p := cs.page()
	if paper.wrong(p) != "" or not paper.sheet.v.hits.is_empty() \
			or not str(p["ask"]["lines"]).contains(ControllerProfiles.ACTION_LABELS["a"]) or not str(p["ask"]["lines"]).contains("6 s"):
		fail("controllers: the wait for a key: %s %s" % [p["ask"], paper.wrong(p)])
	cs.rebind_tick(1.5)
	if cs.page() == p or not str(cs.page()["ask"]["lines"]).contains("5 s"):
		fail("controllers: the seconds left do not change on the page")
	cs.rebinding = ""
	cs.profile_idx = 13
	cs.point({"a": "profile", "b": 3}, false)
	if cs.focus_col != 1 or cs.profile_idx != 13:
		fail("controllers: the mouse on its way chose another profile")
	cs.point({"a": "action", "b": 2}, false)
	cs.point({"a": "profile", "b": 3}, true)
	if cs.action_idx != 2 or cs.focus_col != 0 or cs.profile_idx != 3:
		fail("controllers: the mouse does not choose")
	paper.done()
	gf.free()
	print("locker room: controllers page ok")

## every page with the longest values fits the screen, and nothing behind a question can be clicked
func _room_paint() -> void:
	MatchSettings.goalie_rebounds = 1
	var fm := _room(["A controller name 16", "Another one here", "Three", "Four", "Five"])
	for i in 30:
		fm.list.append({"kind": i % 3, "name": "WWWWWWWW%d" % i})
	fm.rebuild_saved()
	var gf := _make_gf()
	var data: PackedByteArray = gf.read("indus030.vfn")
	var view := MenuView.new()
	view.fe = fm.fe
	view.font = Vfn.parse(data) if not data.is_empty() else null
	view.rows_root = Node2D.new()
	fm.view = view
	var room := fm.locker
	var pages: Array = ROOM_PAGES.map(func(p): return [p, 0])
	for t in range(1, LockerRoom.TABS.size()):
		pages.append(["options", t])
	for kind in ["keys", "ps", "xbox"]:
		fm.ui.last_pad = kind != "keys"
		fm.ui.pad_kind = kind
		for p in pages:
			room.page = p[0]
			room.tab = p[1]
			for at in room.rows().size():
				room.sel = at
				view.sync(fm)
				var seen := false
				for h in view.hits:
					var r: Rect2i = h["rect"]
					if h["a"] == "row" and h["b"] == at:
						seen = true
					if r.position.x < 0 or r.position.y < 0 or r.end.x > MenuView.W or r.end.y > MenuView.H:
						fail("%s %d row %d: %s is off the screen: %s" % [p[0], p[1], at, h["a"], r])
				if not seen:
					fail("%s: the selected row %d is not shown" % [p[0], at])
				for n in view.rows_root.get_children():
					if n is Sprite2D and not n.centered and n.position.x + n.texture.get_width() > MenuView.W:
						fail("%s %d row %d (%s): text runs off the screen" % [p[0], p[1], at, kind])
					n.free()
	room.page = "hub"
	room.sel = 0
	view.sync(fm)
	var hit := view.hit_at(200, 330)
	if not room.hover(hit) or room.sel != 1 or room.hover(hit):
		fail("the pointer does not select the row under it")
	await room.input("escape")
	view.sync(fm)
	if not view.hit_at(200, 300).is_empty() or view.hits.filter(func(h): return h["a"] == "answer").size() != 2:
		fail("the page behind a question can be clicked")
	view.rows_root.free()
	gf.free()
	_room_done(fm)
	MatchSettings.goalie_rebounds = 0
	print("locker room: every page fits ok")
