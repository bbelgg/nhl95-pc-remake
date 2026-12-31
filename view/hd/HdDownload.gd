class_name HdDownload
extends RefCounted
## The HD graphics in a browser: an optional download that the player starts from the
## menu. The page's script (tools/web/hd.js) fetches and keeps it, this reads its state
## and brings the files in before a match. The desktop game installs a zip (HdInstall.gd).
const SETTINGS := "user://hd.cfg"

## What the menus show: the team logos and the player in the chosen jersey (KitPreview).
const MENU := ["logos/", "live/", "manifest.json", "baked/numbers.", "materials/hockey."]

## A newer pack that adds at most this much comes by itself, a larger one when the player asks.
const SMALL := 20e6
## A match waits this long for it.
const RENEW_WAIT := 10.0

static var _site = null          # window.nhl95Hd; a stand-in in tests
static var _logos := 0           # 0 not asked for, 1 on their way, 2 here or not to be had
static var _wanted := -1         # the player's choice, -1 before it is read
static var _renewed := false     # a newer pack was fetched on this visit, or tried
static var _offered := -1        # the menu has suggested it, -1 before it is read

static func site() -> Object:
	if _site == null and OS.has_feature("web"):
		_site = JavaScriptBridge.get_interface("nhl95Hd")
	return _site

## "" where there is no download (the desktop, a site without the pack), else checking,
## unsupported, none, partial, loading or ready
static func state() -> String:
	var page := site()
	if page == null or str(page.state) == "absent":
		return ""
	return str(page.state) if supported() else "unsupported"

## The colour pages are BC3, which every desktop graphics card reads.
static func supported() -> bool:
	return not OS.has_feature("web") or RenderingServer.has_os_feature("s3tc")

## Why the last download stopped: "", network or space
static func problem() -> String:
	return str(site().problem)

static func megabytes() -> int:
	return ceili(float(site().total) / 1e6)

static func percent() -> int:
	return floori(100.0 * float(site().have) / maxf(1.0, float(site().total)))

static func start() -> void:
	set_offered()
	site().start()

## Once a frame of the menu: who has the graphics complete and in use gets the few files that a
## newer version of the page adds. A stopped one is tried again on the next visit.
static func renew() -> void:
	if _renewed or state() != "partial" or not wanted():
		return
	var more := float(site().update)
	if more > 0.0 and more <= SMALL:
		_renewed = true
		site().start()

static func renewing() -> bool:
	return _renewed and state() == "loading"

static func pause() -> void:
	site().pause()

static func remove() -> void:
	set_offered()
	forget(str(site().names).split("\n", false))
	site().remove()

## The size of the zip for the desktop game, 0 where the site has none
static func zip_megabytes() -> int:
	return ceili(float(site().zip) / 1e6)

static func save_zip() -> void:
	site().save()

static func wanted() -> bool:
	if _wanted < 0:
		var file := ConfigFile.new()
		_wanted = int(file.load(SETTINGS) != OK or bool(file.get_value("hd", "on", true)))
	return _wanted == 1

static func choose(on: bool) -> void:
	_wanted = int(on)
	_keep("on", on)

## The menu suggests the download once: to a player who has none of it and has not answered.
static func offer_due() -> bool:
	if _offered < 0:
		var file := ConfigFile.new()
		_offered = int(file.load(SETTINGS) == OK and bool(file.get_value("hd", "offered", false)))
	return _offered == 0 and state() == "none"

## Answered, or found without the suggestion
static func set_offered() -> void:
	if _offered != 1:
		_offered = 1
		_keep("offered", true)

static func _keep(key: String, value: Variant) -> void:
	var file := ConfigFile.new()
	file.load(SETTINGS)
	file.set_value("hd", key, value)
	file.save(SETTINGS)

## Before a match: the files the game has not got yet. False means classic graphics.
## `seconds`: how long to wait at most, where somebody else waits for this player.
static func mount(tree: SceneTree, seconds := INF) -> bool:
	var began := Time.get_ticks_msec()
	while renewing() and Time.get_ticks_msec() - began < minf(seconds, RENEW_WAIT) * 1000.0:
		await tree.process_frame
	if state() != "ready" or not wanted():
		return false
	while str(site().mounting) == "busy":       # the menu's logos
		await tree.process_frame
		if Time.get_ticks_msec() - began > seconds * 1000.0:
			return false
	var files := _missing([""])
	if files.is_empty():
		return true
	site().mount(HdAssets.root, "\n".join(files))
	while str(site().mounting) == "busy":
		await tree.process_frame
		if Time.get_ticks_msec() - began > seconds * 1000.0:
			return false
	if str(site().mounting) != "done":
		push_warning("HD graphics could not be loaded. Using classic graphics.")
		return false
	return true

## The files of the pack in these folders that the game has not got yet.
static func _missing(folders: Array) -> Array:
	return Array(str(site().names).split("\n", false)).filter(func(name: String) -> bool:
		return folders.any(func(f: String) -> bool: return name.begins_with(f)) and not FileAccess.file_exists(HdAssets.root.path_join(name)))

## The menus' files are not on their way any more: here, or not to be had
static func menu_here() -> bool:
	return state() == "" or _logos == 2

## Once a frame of the menu: brings the menus' files of a finished download in. True when they
## have just come.
static func logos_came() -> bool:
	renew()
	if site() == null or state() != "ready":
		_logos = 0
	elif str(site().mounting) != "busy":
		if _logos == 1:
			_logos = 2
			return str(site().mounting) == "done"
		if _logos == 0:
			var files := _missing(MENU)
			_logos = 2 if files.is_empty() else 1
			if _logos == 1:
				site().mount(HdAssets.root, "\n".join(files))
	return false

static func forget(names: Array) -> void:
	if OS.has_feature("web"):
		for name in names:
			DirAccess.remove_absolute(HdAssets.root.path_join(name))
