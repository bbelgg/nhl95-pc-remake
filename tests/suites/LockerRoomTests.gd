extends "res://tests/TestSuite.gd"
## LockerRoomTests: the front menu's hub, matchup, Options, lists and line editor (frontend/LockerRoom.gd)
## and what LockerView paints of them.

const ROOM_PAGES := ["hub", "match", "season", "load", "options", "extras", "hd", "hd_offer"]

## the page's side of the HD download (tools/web/hd.js)
class _RoomSite extends RefCounted:
	var state := "none"
	var problem := ""
	var have := 0.0
	var total := 137.0e6
	var names := ""
	var mounting := ""
	var asked := []
	var zip := 135.0e6
	var saved := 0
	var update := 0.0
	var starts := 0
	func save() -> void: saved += 1
	func start() -> void:
		state = "loading"
		starts += 1
	func mount(_folder: String, files: String) -> void:
		asked.append(files)
		mounting = "busy"
	func pause() -> void: state = "partial"
	func remove() -> void:
		state = "none"
		have = 0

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
	await _room_hd_offer()
	await _room_hd_renewal()
	await _room_hd_install()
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
	var n := RosterSets.installed().size()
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
	if Session.exhibition_sets != [1, n - 1] or room.sel != 1:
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

## the HD download: only in a browser whose site has it, and each state has its way on
func _room_hd() -> void:
	var fm := _room()
	var room := fm.locker
	var label := func(): return room.current().get("label", "")
	room.go("extras")
	if room.rows()[0]["act"] != "hd":
		fail("the desktop has no HD graphics under Extras")
	room.go("hd")
	if room.rows().any(func(r): return r["act"] in ["hd_start", "hd_zip"]):
		fail("the browser's download is offered on the desktop")
	room.go("extras")
	var site := _RoomSite.new()
	HdDownload._site = site
	HdDownload._wanted = 1
	if room.rows()[0]["act"] != "hd":
		fail("the HD download is not under Extras")
	await _press(fm, "confirm")
	room.hd_moved()
	if room.page != "hd" or label.call() != "Download" or room.current()["value"] != "137 MB":
		fail("the download does not start with its size: %s" % [room.current()])
	await _press(fm, "confirm")
	if site.state != "loading" or not room.hd_moved() or label.call() != "Pause":
		fail("confirm does not start the download: %s" % [room.current()])
	site.have = 68.5e6
	if not room.hd_moved() or room.current()["value"] != "50 %":
		fail("the download does not show how far it is: %s" % [room.current()])
	room.rows()
	if room.hd_moved():
		fail("the HD page is painted again without a change")
	await _press(fm, "confirm")
	if site.state != "partial" or label.call() != "Continue":
		fail("the download does not pause: %s" % [room.current()])
	site.problem = "space"
	if "room" not in room.current()["help"]:
		fail("a full disk is not told: %s" % [room.current()])
	site.problem = ""
	site.state = "ready"
	room.clamp_sel()
	await _press(fm, "west")
	if HdDownload.wanted() or room.current()["value"] != "Off":
		fail("HD graphics cannot be turned off")
	await _press(fm, "confirm south confirm confirm")
	if not HdDownload.wanted() or site.state != "ready":
		fail("the first answer removes the download")
	await _press(fm, "confirm south confirm")
	if site.state != "none" or label.call() != "Download":
		fail("the download is not removed: %s" % [room.current()])
	site.state = "unsupported"
	room.clamp_sel()
	await _press(fm, "confirm")
	if site.saved != 1 or room.current()["value"] != "135 MB":
		fail("a browser that cannot show HD does not hand out the zip: %s" % [room.current()])
	site.zip = 0.0
	room.clamp_sel()
	await _press(fm, "confirm escape")
	if room.page != "extras":
		fail("the way back from an unsupported browser is closed")
	HdDownload._site = null
	HdDownload._wanted = -1
	DirAccess.remove_absolute(HdDownload.SETTINGS)
	_room_done(fm)
	print("locker room: the HD download ok")

## a new player is told about the HD download once, on a free hub, and where to find it later
func _room_hd_offer() -> void:
	DirAccess.remove_absolute(HdDownload.SETTINGS)
	HdDownload._offered = -1
	HdDownload._wanted = -1
	var fm := _room()
	var room := fm.locker
	if room.offer_hd():
		fail("the desktop is offered the browser's download")
	var site := _RoomSite.new()
	HdDownload._site = site
	for state in ["checking", "absent", "partial", "loading", "ready"]:
		site.state = state
		if room.offer_hd():
			fail("the HD download is offered when it is %s" % state)
	site.state = "none"
	await _press(fm, "south south south south south south confirm")
	if room.offer_hd():
		fail("the HD download is offered over another page")
	await _press(fm, "escape north north north north north north")
	if not room.offer_hd() or room.page != "hd_offer" or room.current()["value"] != "137 MB":
		fail("a new player is not offered the HD download: %s" % [room.current()])
	var told := " ".join(room.hd_offer_text().map(func(t): return t[1]))
	if "137 MB" not in told or LockerRoom.HD_PLACE not in told or "%" in told:
		fail("the offer does not tell the size and the place: %s" % told)
	await _press(fm, "start")
	if not fm.did.is_empty() or room.page != "hd_offer":
		fail("the offer is passed without an answer")
	# not now, by the row and by the way back: nothing is downloaded, the place is told, never again
	for how in ["south confirm", "escape"]:
		if room.page != "hd_offer":
			HdDownload._offered = 0
			room.offer_hd()
		await _press(fm, how)
		if site.state != "none" or room.page != "hub" or LockerRoom.HD_PLACE not in room.note or not room.ask.is_empty():
			fail("not now (%s): %s, %s, %s" % [how, site.state, room.page, room.note])
	HdDownload.choose(false)
	HdDownload._offered = -1       # as on the next visit
	HdDownload._wanted = -1
	if room.offer_hd() or HdDownload.wanted():
		fail("the next visit forgets an answer")
	await _press(fm, "south")
	if room.note != "" or room.note_head != "":
		fail("the note about the HD download stays")
	# yes: it starts, and the hub is there to play
	HdDownload._offered = 0
	room.offer_hd()
	await _press(fm, "confirm")
	if site.state != "loading" or room.page != "hub" or LockerRoom.HD_PLACE not in room.note:
		fail("the offer does not start the download: %s, %s" % [site.state, room.page])
	# who found the page alone, or removes the download, is not asked
	HdDownload._offered = 0
	HdDownload.remove()
	if room.offer_hd():
		fail("a player who removed the download is offered it again")
	HdDownload._site = null
	HdDownload._offered = -1
	HdDownload._wanted = -1
	DirAccess.remove_absolute(HdDownload.SETTINGS)
	_room_done(fm)
	print("locker room: the offer of the HD download ok")

func _hd_zip(path: String, files: Dictionary) -> void:
	var zip := ZIPPacker.new()
	zip.open(path)
	for name in files:
		zip.start_file(name)
		zip.write_file(files[name])
		zip.close_file()
	zip.close()

## the desktop installs the zip or its folder, and a bad one leaves the pack that is there
func _room_hd_install() -> void:
	async_ok = true                # it waits for real frames
	async_deadline = Time.get_ticks_msec() + 30000
	var picture := "a picture".to_utf8_buffer()
	var digest := "a picture".sha256_text()
	var pack := JSON.stringify({"version": 2, "stamp": "s", "files": {"art/a.png": digest, "players.bin": "x"}}).to_utf8_buffer()
	var stage := JSON.stringify({"version": 2, "base": "s", "files": {"b.bin": digest}}).to_utf8_buffer()
	var players := JSON.stringify({"version": HdAssets.PLAYERS, "base": "s", "files": {"live.bin": digest}}).to_utf8_buffer()
	var good := {"hd_pack/manifest.json": pack, "hd_pack/stage5/manifest.json": stage, "hd_pack/art/a.png": picture,
		"hd_pack/live/manifest.json": players, "hd_pack/live/live.bin": picture,
		"hd_pack/stage5/b.bin": picture, "hd_pack/logos/X-1.png": picture}
	var zip := ProjectSettings.globalize_path("user://try.zip")
	var at := HdInstall.folder()
	var whole := func() -> bool:
		return ["manifest.json", "art/a.png", "stage5/manifest.json", "stage5/b.bin", "live/live.bin", "logos/X-1.png"].all(
			func(name): return FileAccess.file_exists(at.path_join(name)))
	var evil := good.duplicate()
	evil["hd_pack/../outside.png"] = picture
	evil["hd_pack/run.gd"] = picture
	_hd_zip(zip, evil)
	# nothing leaves the page or begins a match meanwhile
	var fm := _room()
	fm.locker.go("extras")
	fm.locker.go("hd")
	HdInstall.install(zip)
	await _press(fm, "escape start confirm south escape")
	await fm.locker.click({"a": "hint", "b": "escape"})
	if not HdInstall.busy or fm.locker.page != "hd" or not fm.did.is_empty() or not fm.locker.hints().is_empty():
		fail("the menu can be left while the HD graphics are installed: %s %s" % [fm.locker.page, fm.did])
	while HdInstall.busy:
		await runner.process_frame
	await _press(fm, "escape")
	if fm.locker.page != "extras":
		fail("the menu does not go on after the HD graphics are installed")
	_room_done(fm)
	if HdInstall.problem != "" or HdInstall.busy or HdInstall.done != 100 or not whole.call():
		fail("the HD zip is not installed: %s" % HdInstall.problem)
	if FileAccess.file_exists("user://outside.png") or FileAccess.file_exists(at.path_join("run.gd")):
		fail("the HD zip writes what does not belong to the pack")
	var other := JSON.stringify({"version": 4, "stamp": "s", "files": {}}).to_utf8_buffer()
	for bad in [["damaged", "hd_pack/art/a.png", "another".to_utf8_buffer()], ["damaged", "hd_pack/stage5/b.bin", null],
			["version", "hd_pack/manifest.json", other], ["version", "hd_pack/live/manifest.json", null], ["damaged", "hd_pack/live/live.bin", null], ["file", "hd_pack/manifest.json", null]]:
		var files := good.duplicate()
		files.erase(bad[1])
		if bad[2] != null:
			files[bad[1]] = bad[2]
		_hd_zip(zip, files)
		await HdInstall.install(zip)
		if HdInstall.problem != bad[0] or not whole.call() or DirAccess.dir_exists_absolute(at + ".new"):
			fail("a bad HD zip (%s) gives \"%s\" or harms the pack that is there" % [bad[0], HdInstall.problem])
	# Safari unpacks it by itself
	var folder := ProjectSettings.globalize_path("user://unpacked")
	DirAccess.rename_absolute(at, folder)
	await HdInstall.install(folder)
	if HdInstall.problem != "" or not whole.call():
		fail("the unpacked HD zip is not installed: %s" % HdInstall.problem)
	# a pack of before the players' 3D model: not used, and the menu asks for the new one
	var root := HdAssets.root
	HdAssets.root = at
	if not HdAssets.has_players("s") or HdAssets.has_players("t") or HdInstall.old():
		fail("the players of the installed HD graphics are not known")
	HdInstall.erase(at.path_join("live"))
	if HdAssets.has_players("s") or not HdInstall.old():
		fail("an old HD pack is taken for a new one")
	fm = _room()
	var rows: Array = fm.locker._hd_desktop_rows()
	if rows.any(func(r): return r["act"] == "hd_on"):
		fail("an old HD pack can be switched on: %s" % [rows])
	_room_done(fm)
	HdAssets.root = root
	HdInstall.remove()
	if DirAccess.dir_exists_absolute(at):
		fail("the installed HD graphics are not removed")
	HdInstall.erase(folder)
	DirAccess.remove_absolute(zip)
	async_ok = false
	print("locker room: the HD zip ok")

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
	await _press(fm, "south south south confirm south")     # past HD graphics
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
	var offer := str(fm.locker.hd_offer_text())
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
	elif fm.locker.page != "load" or "Online" in offer or not "stay the same." in offer:
		fail("without a server the menu opens %s, and offers HD with %s" % [fm.locker.page, offer])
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
## a newer pack: its few new files come by themselves, once, to a player who uses the graphics
func _room_hd_renewal() -> void:
	# [the state, HD on, what it adds, whether it starts]
	for case in [["partial", 1, 2.3e6, true], ["partial", 0, 2.3e6, false], ["partial", 1, 0.0, false],
			["partial", 1, 90e6, false], ["none", 1, 0.0, false], ["ready", 1, 0.0, false]]:
		var site := _RoomSite.new()
		site.state = case[0]
		site.update = case[2]
		HdDownload._site = site
		HdDownload._wanted = case[1]
		HdDownload._renewed = false
		HdDownload.logos_came()
		if (site.starts == 1) != case[3] or HdDownload.renewing() != case[3]:
			fail("a newer HD pack: %s starts %d times" % [case, site.starts])
		if case[3]:
			site.pause()
			HdDownload.logos_came()
			if site.starts != 1:
				fail("a stopped update starts again on the same visit")
	HdDownload._site = null
	HdDownload._wanted = -1
	HdDownload._renewed = false
	HdDownload._logos = 0
	print("locker room: the update of the HD download ok")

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
	# in the browser the menus' files come once, after the download, and without the rest of the pack
	var site := _RoomSite.new()
	site.names = "stage5/none.bin\nlogos/none-1.png\nlogos/none-2.png\nlive/none.bin"
	HdDownload._site = site
	HdDownload._logos = 0
	var came := []
	for step in ["none", "ready", "ready", "done", "done"]:
		if step == "done":
			site.mounting = "done"
		else:
			site.state = step
		came.append(HdDownload.logos_came())
	if came != [false, false, false, true, false] or site.asked != ["logos/none-1.png\nlogos/none-2.png\nlive/none.bin"]:
		fail("the menu's logos do not come once: %s %s" % [came, site.asked])
	HdDownload._site = null
	HdDownload._logos = 0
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
