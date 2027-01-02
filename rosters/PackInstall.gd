class_name PackInstall
extends RefCounted
## Installs, updates and removes the player's own roster packs (RosterPacks, docs/PACKS.md) from a zip file, or
## from the folder that some browsers unpack it to. The menu (LockerRoom) shows what `problem` and `last` say.
## A pack is unpacked beside the others and read as the game reads it; only then it takes the place of an older one.

const SafeFile := preload("res://loaders/SafeFile.gd")
const ZipFile := preload("res://loaders/ZipFile.gd")
const MOST_BYTES := 64 << 20       # of the zip, and of what is in it
const MOST_FILES := 2000           # a face is two
const MOST_SIDE := {"logos": 4096, "faces": 1024, "masks": 1024}      # pixels of a picture
const PICTURES := {"logos": ["png", "webp", "svg"], "faces": ["png", "webp"], "masks": ["png", "webp"]}
const SVG_UNITS := {"pt": 4 / 3.0, "pc": 16.0, "mm": 3.78, "cm": 37.8, "in": 96.0}      # pixels
const BOOKS := ["faces/faces.json", "masks/masks.json"]   # view/hd/faces.gd, masks.gd
const FROM_PAGE := "/tmp/nhl95-pack.zip"      # where the browser's page puts the file (tools/web/packs.js)

static var home := "user://packs/" # one of RosterPacks.places
static var busy := false
## why the last one failed: "", or file, big, damaged, picture, unfit, older, number, space, dialog, key, key_page
static var problem := ""
static var detail := ""            # the file, or the pack, that it is about
static var last := {}              # what was installed: {id, number, name, version, before, other, looks}; before: the version there was,
                                   # -1 for none; other: the players are not those of that version
static var _picked := ""           # chosen in the file dialog, not begun
static var _site = null            # window.nhl95Packs; a stand-in in tests

static func site() -> Object:
	if _site == null and OS.has_feature("web"):
		_site = JavaScriptBridge.get_interface("nhl95Packs")
	return _site

## The system's own file dialog, or the browser's. It may stay open while the player goes elsewhere.
static func choose() -> void:
	problem = ""
	last = {}
	if site() != null:
		site().pick(FROM_PAGE, MOST_BYTES)
		return
	if not DisplayServer.has_feature(DisplayServer.FEATURE_NATIVE_DIALOG_FILE):
		problem = "dialog"
		return
	DisplayServer.file_dialog_show("Roster pack", OS.get_system_dir(OS.SYSTEM_DIR_DOWNLOADS), "", false,
		DisplayServer.FILE_DIALOG_MODE_OPEN_ANY, ["*.zip;Zip file"],
		func(ok: bool, paths: PackedStringArray, _filter: int) -> void:
			_picked = paths[0] if ok and not paths.is_empty() else "")

## A pack that the league maker's page has for the game (tools/web/packs.js). The menu takes it when it can.
static func handed() -> bool:
	return not busy and site() != null and bool(site().handed)

static func take() -> void:
	problem = ""
	last = {}
	site().take(FROM_PAGE, MOST_BYTES)

## The page on which packs are made: beside the game in the browser, else where the project says ("" for nowhere yet)
static func can_make() -> bool:
	return site() != null or _maker() != ""

static func make() -> void:
	problem = ""
	if site() != null:
		site().make(SetNames.text())
	else:
		OS.shell_open(_maker())

static func _maker() -> String:
	var page := str(ProjectSettings.get_setting("nhl95/maker_page", ""))
	return page if page.begins_with("https://") else ""

## Once a frame of the menu. `here`: the Packs page is open, so that nothing starts elsewhere.
static func begin(here: bool) -> void:
	if site() != null and str(site().state) != "":
		var said := str(site().state)
		site().state = ""
		if said == "here":
			_picked = FROM_PAGE
		else:
			problem = said
	var path := _picked
	_picked = ""
	if path != "" and here and not busy:
		install(path)

## `from`: a file, a folder, or the bytes of a zip. `only`: the ID that it must have, when another player sent it
static func install(from: Variant, only := "") -> void:
	busy = true
	problem = ""
	detail = ""
	last = {}
	await (Engine.get_main_loop() as SceneTree).process_frame      # the page shows that it has begun
	SafeFile.erase(_beside(".new"))
	problem = await _install(from, only)
	SafeFile.erase(_beside(".new"))
	if from is String and from == FROM_PAGE:
		DirAccess.remove_absolute(from)
	_changed()
	for pack: RosterPacks.Pack in RosterPacks.looks if not last.is_empty() else []:
		last["number"] = RosterPacks.set_of_looks(pack) if pack.id == last.id else last.number      # whose teams wear it
	for pack: RosterPacks.Pack in RosterPacks.all().values() if not last.is_empty() else []:
		last["number"] = pack.number if pack.id == last.id else last.number      # that it got on this computer
	busy = false

## the packs that the player can remove: not those that came with the game
static func is_own(pack: RosterPacks.Pack) -> bool:
	return pack.dir.begins_with(home)

## the folders of packs that cannot be used -> why
static func broken() -> Dictionary:
	var out := {}
	RosterPacks.all()
	for dir: String in RosterPacks.problems:
		if dir.begins_with(home):
			out[dir] = RosterPacks.problems[dir]
	return out

## The game remembers whose number it was: leagues and saved games of the pack stay and say what they need.
## One that was in the place of a version that came with the game makes room for that again.
static func remove(pack: RosterPacks.Pack) -> void:
	var forgets := pack.looks_for == "" and (pack.over < 0 or takes_edits(pack))
	if pack.over >= 0:
		RosterPacks.choose(pack.id, false)
	elif pack.looks_for == "":
		RosterPacks.remember(pack)
	if forgets:
		RosterSets.Store.forget(pack.number)
	remove_folder(pack.dir)

## Do the player's changes in the Central Registry go with the pack? Not those to the version below it, which come back with that
static func takes_edits(pack: RosterPacks.Pack) -> bool:
	return pack.looks_for == "" and RosterSets.Store.is_edited(pack.number) and not RosterPacks.unused.any(func(below: RosterPacks.Pack) -> bool:
		return pack.over >= 0 and below.id.to_lower() == pack.id.to_lower() and not is_own(below) and below.digest == pack.digest)

static func remove_folder(dir: String) -> void:
	if dir.begins_with(home) and dir != home:
		SafeFile.erase(dir)
	_changed()

## An update that was cut off between its two last steps: the older pack is there again.
static func recover() -> void:
	var aside := _beside(".old")
	if not DirAccess.dir_exists_absolute(aside):
		return
	for id in DirAccess.get_directories_at(aside):
		if not DirAccess.dir_exists_absolute(home.path_join(id)):
			DirAccess.rename_absolute(aside.path_join(id), home.path_join(id))
	SafeFile.erase(aside)

static func _beside(ending: String) -> String:
	return home.trim_suffix("/") + ending

static func _changed() -> void:
	RosterPacks.refresh()
	if OS.has_feature("web"):
		JavaScriptBridge.force_fs_sync()

static func _install(from: Variant, only: String) -> String:
	var source = _open(from)
	if source is String:
		return source
	var base := _base_of(source.sizes)
	if base == "?":
		return "file"
	if source.sizes[base + "pack.json"] > MOST_BYTES >> 4:
		return "big"
	var text = source.read(base + "pack.json")
	if text == null:
		return _about("damaged", "pack.json")
	var json := JSON.new()
	if json.parse(text.get_string_from_utf8()) != OK or not json.data is Dictionary:
		return _about("unfit", "pack.json cannot be read")
	var id := str(json.data.get("id", ""))
	if not id.is_valid_filename() or id.begins_with("."):
		return _about("unfit", "no proper ID")
	if only != "" and id != only:
		return _about("unfit", "it is another pack")
	# those that are here: a newer version may take the place of one that came with the game, which waits below it
	var before: RosterPacks.Pack = null
	var mine: RosterPacks.Pack = null
	for pack: RosterPacks.Pack in RosterPacks.all().values() + RosterPacks.looks + RosterPacks.unused:
		if pack.id.to_lower() != id.to_lower():
			continue
		before = pack if before == null else before
		if is_own(pack):
			mine = pack
		elif RosterPacks._number(json.data.get("version")) <= pack.version:
			return _about("older", "%s, version %d" % [pack.name, pack.version])
	var number = json.data.get("set")
	var other := RosterPacks.of(int(number)) if number is float else null
	if other != null and other != before:
		return _about("number", other.name)
	# its files
	var names: Array = source.sizes.keys().filter(func(n: String) -> bool: return n.begins_with(base) and wanted(n.trim_prefix(base)))
	if names.size() > MOST_FILES or names.reduce(func(sum: int, n: String) -> int: return sum + source.sizes[n], 0) > MOST_BYTES:
		return "big"
	var edited := before != null and before.looks_for == "" and RosterSets.Store.is_edited(before.number)
	var fresh := _beside(".new").path_join(id) + "/"
	for kind: String in PICTURES:
		DirAccess.make_dir_recursive_absolute(fresh + kind)
	for n: String in names:
		var name := n.trim_prefix(base)
		var data = source.read(n)
		if data == null:
			return _about("damaged", name)
		if name in BOOKS:
			var book = JSON.parse_string(data.get_string_from_utf8())
			if not book is Dictionary or not book.get(name.get_slice("/", 0)) is Dictionary:
				return _about("unfit", name + " cannot be read")
		elif name.contains("/"):
			var side := picture_side(data, name.get_extension())
			if side < 1 or side > MOST_SIDE[name.get_slice("/", 0)]:
				return _about("picture", name)
			if name.ends_with(".svg") and site() != null:
				await _paint(data.get_string_from_utf8(), fresh + name)
				continue
		if not _write(fresh + name, data):
			return "space"
	var pack := RosterPacks.Pack.new()
	var wrong := RosterPacks.read(fresh, pack)
	if wrong != "":
		return _about("unfit", wrong)
	if only != "" and pack.looks_for != "":      # a set was offered, and looks would change the teams of another one
		return _about("unfit", "it is another pack")
	if before != null and (before.looks_for == "") != (pack.looks_for == ""):
		return _about("unfit", "%s has the same ID" % before.name)
	# in the place of the older one of the player. Faces and masks that the player made for it stay, unless the new one has its own
	var place := home.path_join(mine.id if mine != null else id)
	for book: String in BOOKS if before != null else []:
		var kind := book.get_base_dir() + "/"
		if FileAccess.file_exists(fresh + book) or not DirAccess.dir_exists_absolute(before.dir + kind):
			continue
		for file in DirAccess.get_files_at(before.dir + kind):
			if DirAccess.copy_absolute(before.dir + kind + file, fresh + kind + file) != OK:
				return "space"
		var part := kind.trim_suffix("/")
		if pack.format == RosterPacks.FORMAT and before.contents.has(part) and pack.contents.has(part):      # so the new one holds them too
			json.data["contents"][part][0] = mini(before.contents[part][0], pack.contents[part][1])
			if not _write(fresh + "pack.json", JSON.stringify(json.data).to_utf8_buffer()):
				return "space"
	var aside := _beside(".old")
	SafeFile.erase(aside)
	DirAccess.make_dir_recursive_absolute(aside)
	DirAccess.make_dir_recursive_absolute(home)
	if DirAccess.dir_exists_absolute(place) and DirAccess.rename_absolute(place, aside.path_join(place.get_file())) != OK:
		return "space"
	if DirAccess.rename_absolute(fresh.trim_suffix("/"), home.path_join(id)) != OK:
		recover()
		return "space"
	SafeFile.erase(aside)
	if pack.looks_for != "":
		RosterPacks.wear(pack.id)
	last = {"looks": pack.looks_for != "", "id": pack.id, "number": pack.number, "name": pack.name, "version": pack.version, "before": before.version if before != null else -1,
		"other": before != null and before.digest != pack.digest, "edited": edited and before.digest != pack.digest}
	return ""

static func _about(what: String, which: String) -> String:
	detail = which
	return what

## Only the files of a pack, and only where they belong
static func wanted(name: String) -> bool:
	if name == "pack.json" or name in BOOKS or name in RosterPacks.file_names():
		return true
	var kinds: Array = PICTURES.get(name.get_slice("/", 0), [])
	var file := name.substr(name.find("/") + 1)
	return file.is_valid_filename() and not file.begins_with(".") and file.get_extension() in kinds

## Where the pack is inside: "" or "<folder>/", "?" when there is none or more than one
static func _base_of(names: Dictionary) -> String:
	if names.has("pack.json"):
		return ""
	var found := names.keys().filter(func(n: String) -> bool: return n.count("/") == 1 and n.ends_with("/pack.json") and not n.begins_with("__MACOSX/"))
	return found[0].trim_suffix("pack.json") if found.size() == 1 else "?"

static func _open(from: Variant) -> Variant:
	var zip := ZipFile.new()
	if from is PackedByteArray:
		return "big" if from.size() > MOST_BYTES else (zip if zip.open(from) else "file")
	var path: String = from
	if DirAccess.dir_exists_absolute(path):
		var folder := _Folder.new()
		folder.open(path)
		return folder
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return "file"
	if file.get_length() > MOST_BYTES:
		return "big"
	return zip if zip.open(file.get_buffer(file.get_length())) else "file"

static func _write(path: String, data: PackedByteArray) -> bool:
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null or not file.store_buffer(data):
		return false
	file.close()
	return file.get_error() == OK and FileAccess.get_size(path) == data.size()

## The browser's engine cannot draw an SVG, so the page does it. A picture that it cannot draw is left out.
static func _paint(svg: String, path: String) -> void:
	site().paint(svg, ProjectSettings.globalize_path(path.get_basename() + ".png"))
	while str(site().painting) == "busy":
		await (Engine.get_main_loop() as SceneTree).process_frame
	if str(site().painting) != "done":
		push_warning("A logo could not be drawn: " + path.get_file())

## The longer side of a picture, by its head alone: a small file can hold a picture that fills the memory.
## 0 for what is no picture.
static func picture_side(data: PackedByteArray, kind: String) -> int:
	if kind == "svg":
		return _svg_side(data.get_string_from_utf8())
	if data.size() < 30:
		return 0
	if kind == "png":
		if data.slice(1, 4).get_string_from_ascii() != "PNG" or data.slice(12, 16).get_string_from_ascii() != "IHDR":
			return 0
		var wide := data.slice(16, 24)
		wide.reverse()             # the highest byte is first
		return maxi(wide.decode_u32(4), wide.decode_u32(0))
	if data.slice(0, 4).get_string_from_ascii() != "RIFF" or data.slice(8, 12).get_string_from_ascii() != "WEBP":
		return 0
	match data.slice(12, 16).get_string_from_ascii():
		"VP8 ":
			return maxi(data.decode_u16(26) & 0x3fff, data.decode_u16(28) & 0x3fff)
		"VP8L":
			var bits := data.decode_u32(21)
			return maxi((bits & 0x3fff) + 1, ((bits >> 14) & 0x3fff) + 1)
		"VP8X":
			return maxi((data.decode_u32(24) & 0xffffff) + 1, (data.decode_u32(26) >> 8) + 1)
	return 0

## As the engine draws it at first: width and height, or those of the viewBox. 0 when it does not say them, as the
## engine then goes by what is drawn. Every <svg> counts, whichever of them the engine takes.
static func _svg_side(text: String) -> int:
	if text.count("<svg") > 100:       # (a file that is made to take long)
		return 0
	var heads := RegEx.create_from_string("<svg\\b[^>]*").search_all(text)
	var most := 0.0
	for head in heads:
		if head.get_string().length() > 1 << 16:
			return 0
		var box := [0.0, 0.0]
		for found: String in _said(head.get_string(), "viewBox"):
			var four := found.replace(",", " ").split_floats(" ", false)
			for i in 2 if four.size() == 4 else 0:
				box[i] = maxf(box[i], four[2 + i])
		for i in 2:
			var side := 0.0
			for found: String in _said(head.get_string(), ["width", "height"][i]):
				var unit := 1.0
				for name: String in SVG_UNITS:
					unit = SVG_UNITS[name] if found.contains(name) else unit
				side = maxf(side, found.to_float() * (box[i] / 100 if found.contains("%") else unit))
			side = side if side > 0 else box[i]
			if side <= 0:
				return 0
			most = maxf(most, side)
	return ceili(minf(most, 1e6))

static func _said(head: String, name: String) -> Array:
	return RegEx.create_from_string("(?<![\\w:-])%s\\s*=\\s*[\"']([^\"']*)" % name).search_all(head).map(func(m: RegExMatch) -> String: return m.get_string(1))

class _Folder extends RefCounted:
	var sizes := {}
	var _dir := ""

	func open(dir: String) -> void:
		_dir = dir
		_list("", 0)

	func _list(below: String, deep: int) -> void:
		for name in DirAccess.get_files_at(_dir.path_join(below)):
			sizes[below + name] = FileAccess.get_size(_dir.path_join(below + name))
		for name in DirAccess.get_directories_at(_dir.path_join(below)):
			if deep < 2 and sizes.size() <= 2 * MOST_FILES:
				_list(below + name + "/", deep + 1)

	func read(name: String) -> Variant:
		var data := FileAccess.get_file_as_bytes(_dir.path_join(name))
		return data if data.size() == sizes[name] else null
