class_name HdDownload
extends RefCounted
## Whether the player has the HD graphics on, and in a browser the pictures for them: they come by themselves
## while the menu is there, and those of a roster pack when somebody picks it (docs/HD.md). The page's script
## (tools/web/hd.js) fetches and keeps them; this says which ones, and brings them in for the menus and before
## a match.
const SETTINGS := "user://hd.cfg"
const SHARED := "core"                         # the sets of hd/index.json (tools/web/pack-hd.py)
const ORIGINAL := "nhl9495"

## What of the shared files the menus show: the player in the chosen jersey (KitPreview)
const MENU := ["live/", "manifest.json", "baked/numbers.", "materials/hockey."]

## A match waits this long for pictures that are still on their way.
const WAIT := 6.0

static var _site = null          # window.nhl95Hd; a stand-in in tests
static var _wanted := -1         # the player's choice, -1 before it is read
static var _picked := []         # the ids of the roster packs that somebody has picked
static var _shown := {}          # the id of one that a menu shows -> [since when, when it was last painted], in ms
static var linger := 600         # a pack shown for so long is picked; the others the player only went past
static var _told := ""           # the sets the page was told to fetch
static var _menu := {}           # the sets whose files for the menus are in memory, or on their way there
static var _coming := ""         # the one on its way

static func site() -> Object:
	if _site == null and OS.has_feature("web"):
		_site = JavaScriptBridge.get_interface("nhl95Hd")
	return _site

## "" where nothing is fetched (the desktop, a site without the pictures, a browser that cannot keep them), else
## checking or ready: the page knows what there is
static func state() -> String:
	var page := site()
	return str(page.state) if page != null and str(page.state) in ["checking", "ready"] else ""

## The colour pages are BC3, which every desktop graphics card reads.
static func supported() -> bool:
	return not OS.has_feature("web") or RenderingServer.has_os_feature("s3tc")

## Could matches be in HD here, now or once the pictures have come?
static func possible() -> bool:
	return supported() and (state() != "" or HdAssets.present())

## How much of the shared files is here, in percent
static func percent() -> int:
	return 100 if state() == "" else (int(site().percent(SHARED)) if state() == "ready" else 0)

## Why nothing comes now: "", network or space
static func problem() -> String:
	return str(site().problem) if state() == "ready" else ""

static func wanted() -> bool:
	if _wanted < 0:
		var file := ConfigFile.new()
		_wanted = int(file.load(SETTINGS) != OK or bool(file.get_value("hd", "on", true)))
	return _wanted == 1

static func choose(on: bool) -> void:
	_wanted = int(on)
	var file := ConfigFile.new()
	file.load(SETTINGS)
	file.set_value("hd", "on", on)
	file.save(SETTINGS)

## A page shows a team of this pack.
static func shown(pack: RosterPacks.Pack) -> void:
	if site() != null and not pack.id in _picked:
		var now := Time.get_ticks_msec()
		_shown[pack.id] = [_shown.get(pack.id, [now])[0], now]

## Somebody has picked a team of this pack: its pictures are to come. A pack of the player's own has them.
static func need(pack: RosterPacks.Pack) -> void:
	for one: RosterPacks.Pack in [pack, preload("res://view/hd/crests.gd").also(pack)]:
		if one != null and one.dir.begins_with("res://") and one.id not in _picked:
			_picked.append(one.id)

## Those that are on the page still, after a moment
static func _pick() -> void:
	if _shown.is_empty():
		return
	var painted: int = _shown.values().map(func(t: Array) -> int: return t[1]).max()
	for id: String in _shown.keys():
		if _shown[id][1] < painted - 100:
			_shown.erase(id)
		elif Time.get_ticks_msec() - _shown[id][0] >= linger:
			_shown.erase(id)
			for pack: RosterPacks.Pack in RosterPacks.all().values():
				if pack.id == id:
					need(pack)

## The sets to fetch, the first first. The menus show logos with either graphics.
static func _wants() -> Array:
	var out := _picked.map(func(id: String) -> String: return id + "/logos")
	if wanted() and supported():
		out.append_array([SHARED, ORIGINAL])
		out.append_array(_picked.map(func(id: String) -> String: return id + "/faces"))
	return out

static func _tell() -> void:
	var words := "\n".join(_wants())
	if words != _told:
		_told = words
		site().want(words)

## The menus' files of the HD graphics are in memory, or there are none to wait for.
static func menu_here() -> bool:
	return state() == "" or (_menu.has(SHARED) and _coming != SHARED)

## Once a frame of the menu: has the page fetch what is wanted now, and brings in what the menus show of it.
## True when something has just come.
static func arrived() -> bool:
	if state() != "ready":
		return false
	_pick()
	_tell()
	if str(site().mounting) == "busy":
		return false
	if _coming != "":
		_coming = ""
		if str(site().mounting) == "done":
			_fresh()
			return true
	for name: String in _wants():
		if _menu.has(name) or not (name in [SHARED, ORIGINAL] or name.ends_with("/logos")) or not site().here(name):
			continue
		_menu[name] = true
		var files := _missing(name, {SHARED: MENU, ORIGINAL: ["logos/"]}.get(name, [""]))
		if not files.is_empty():
			_coming = name
			site().mount(HdAssets.root, "\n".join(files))
			return false
	return false

## Before a match of teams of these roster sets: the files that the game has not got yet. False means classic
## graphics. What is not here in time the match does without. `seconds`: how long to wait at most in all, where
## somebody else waits for this player.
static func mount(tree: SceneTree, sets: Array, seconds := INF) -> bool:
	if state() == "" or not wanted() or not supported():
		return false
	var began := Time.get_ticks_msec()
	var passed := func() -> float: return (Time.get_ticks_msec() - began) / 1000.0
	for number: int in sets:
		var pack := RosterPacks.of(number)
		if pack != null:
			need(pack)
	while state() == "checking" and passed.call() < minf(seconds, WAIT):
		await tree.process_frame
	if state() != "ready":
		return false
	_tell()
	var missing := func(name: String) -> bool: return not site().here(name)
	while _wants().any(missing) and problem() == "" and passed.call() < minf(seconds, WAIT):
		await tree.process_frame
	if not site().here(SHARED):
		return false
	while str(site().mounting) == "busy":       # the menu's files
		await tree.process_frame
		if passed.call() > seconds:
			return false
	var files := []
	for name: String in _wants():
		if site().here(name):
			files.append_array(_missing(name))
	if files.is_empty():
		return true
	site().mount(HdAssets.root, "\n".join(files))
	while str(site().mounting) == "busy":
		await tree.process_frame
		if passed.call() > seconds:
			return false
	if str(site().mounting) != "done":
		push_warning("HD graphics could not be loaded. Using classic graphics.")
		return false
	_fresh()
	return true

## The files of a set, of these beginnings, that the game has not got yet
static func _missing(set_name: String, starts := [""]) -> Array:
	return Array(str(site().files(set_name)).split("\n", false)).filter(func(name: String) -> bool:
		return starts.any(func(s: String) -> bool: return name.begins_with(s)) and not FileAccess.file_exists(HdAssets.root.path_join(name)))

## New files are here: what was not found before is looked for again.
static func _fresh() -> void:
	preload("res://view/hd/faces.gd").refresh()
	preload("res://view/hd/crests.gd").forget()
	ClassicLogos.forget()

## For tests
static func reset(page = null) -> void:
	_site = page
	_wanted = -1
	_picked.clear()
	_shown.clear()
	linger = 600
	_told = ""
	_menu.clear()
	_coming = ""
