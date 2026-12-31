class_name HdInstall
extends RefCounted
## The HD graphics on the desktop: the player opens the zip that the browser version offers
## (tools/web/pack-hd.py), or the folder that some browsers unpack it to by themselves. The
## files are checked and kept in user://hd_pack.
const KINDS := ["png", "webp", "json", "bin", "svg"]

static var busy := false
static var done := 0               # percent
static var problem := ""           # why the last one failed: "", file, damaged, version, space
static var _picked := ""           # chosen in the file dialog, not begun

static func folder() -> String:
	return ProjectSettings.globalize_path("user://hd_pack")

## A checkout with a pack of its own always plays that one.
static func possible() -> bool:
	return not OS.has_feature("web") and not HdAssets.of_project()

static func installed() -> bool:
	return HdAssets.root == folder() and present()

static func present() -> bool:
	return FileAccess.file_exists(HdAssets.root.path_join("manifest.json"))

## The pack that is there is of before the players' 3D model: it is not used (HdAssets.available).
static func old() -> bool:
	if not present():
		return false
	var file := HdAssets.root.path_join("live/manifest.json")
	var players = _json(FileAccess.get_file_as_bytes(file)) if FileAccess.file_exists(file) else null
	return not players is Dictionary or players.get("version") != HdAssets.PLAYERS

## The system's own file dialog. It may stay open while the player goes elsewhere.
static func choose() -> void:
	problem = ""
	if not DisplayServer.has_feature(DisplayServer.FEATURE_NATIVE_DIALOG_FILE):
		problem = "dialog"
		return
	DisplayServer.file_dialog_show("HD graphics", OS.get_system_dir(OS.SYSTEM_DIR_DOWNLOADS), "", false,
		DisplayServer.FILE_DIALOG_MODE_OPEN_ANY, ["*.zip;Zip file"],
		func(ok: bool, paths: PackedStringArray, _filter: int) -> void:
			_picked = paths[0] if ok and not paths.is_empty() else "")

## Once a frame of the menu. `here`: the HD page is open, so that nothing starts elsewhere.
static func begin(here: bool) -> void:
	var path := _picked
	_picked = ""
	if path != "" and here and not busy:
		install(path)

## The pack that is there stays until the new one is complete.
static func install(path: String) -> void:
	busy = true
	done = 0
	var fresh := folder() + ".new"
	erase(fresh)
	problem = await _unpack(path, fresh)
	if problem == "":
		var old_one := folder() + ".old"
		erase(old_one)
		var had := DirAccess.dir_exists_absolute(folder())
		if had and DirAccess.rename_absolute(folder(), old_one) != OK:
			problem = "space"
		elif DirAccess.rename_absolute(fresh, folder()) != OK:
			problem = "space"
			if had:
				DirAccess.rename_absolute(old_one, folder())
		else:
			erase(old_one)
	erase(fresh)
	HdAssets.refresh()
	busy = false

static func remove() -> void:
	erase(folder())
	problem = ""
	HdAssets.refresh()

static func _unpack(path: String, to: String) -> String:
	var tree := Engine.get_main_loop() as SceneTree
	await tree.process_frame           # the page shows that it has begun
	var source := _Source.new()
	if not source.open(path):
		return "file"
	var pack = _json(source.read("manifest.json"))
	var stage = _json(source.read("stage5/manifest.json"))
	for info in [pack, stage]:
		if not info is Dictionary or not info.get("files") is Dictionary:
			return "file"
	if pack.get("version") not in HdAssets.VERSIONS or stage.get("version") != 2 or stage.get("base") != pack.get("stamp"):
		return "version"
	var players = _json(source.read("live/manifest.json")) if "live/manifest.json" in source.names else null
	if not players is Dictionary or players.get("version") != HdAssets.PLAYERS or players.get("base") != pack.get("stamp") or not players.get("files") is Dictionary:
		return "version"
	var digests := {}
	for name in pack.files:
		digests[name] = pack.files[name]
	for name in stage.files:
		digests["stage5/" + name] = stage.files[name]
	for name in players.files:
		digests["live/" + name] = players.files[name]
	var names := source.names.filter(wanted)
	if not digests.keys().filter(wanted).all(func(name: String) -> bool: return name in names):
		return "damaged"
	for at in names.size():
		var name: String = names[at]
		var data := source.read(name)
		if data.is_empty() or (digests.has(name) and _digest(data) != digests[name]):
			return "damaged"
		DirAccess.make_dir_recursive_absolute(to.path_join(name).get_base_dir())
		var file := FileAccess.open(to.path_join(name), FileAccess.WRITE)
		if file == null or not file.store_buffer(data):
			return "space"
		file.close()
		if file.get_error() != OK or FileAccess.get_size(to.path_join(name)) != data.size():
			return "space"
		done = 100 * (at + 1) / names.size()
		await tree.process_frame
	return ""

## Only pictures and data, and only inside the pack's own folder. players.bin is for building it.
static func wanted(name: String) -> bool:
	return name.get_extension() in KINDS and name != "players.bin" and name.is_relative_path() \
		and not name.contains("\\") and not name.contains(":") and ".." not in name.split("/")

static func _digest(data: PackedByteArray) -> String:
	var hash := HashingContext.new()
	hash.start(HashingContext.HASH_SHA256)
	hash.update(data)
	return hash.finish().hex_encode()

static func _json(data: PackedByteArray) -> Variant:
	var json := JSON.new()
	return json.data if json.parse(data.get_string_from_utf8()) == OK else null

## Hidden files too: Finder leaves a .DS_Store in a folder that somebody looked at, and the folder would stay.
static func erase(path: String) -> void:
	var dir := DirAccess.open(path) if DirAccess.dir_exists_absolute(path) else null
	if dir == null:
		return
	dir.include_hidden = true
	for name in dir.get_directories():
		if dir.is_link(name):
			dir.remove(name)
		else:
			erase(path.path_join(name))
	for name in dir.get_files():
		dir.remove(name)
	DirAccess.remove_absolute(path)

## A zip or a folder. The pack may be in a folder of its own inside.
class _Source extends RefCounted:
	var names: Array = []          # the files of the pack
	var _zip: RefCounted = null    # ZIPReader, which the web engine does not have
	var _base := ""

	func open(path: String) -> bool:
		var all: Array = []
		if DirAccess.dir_exists_absolute(path):
			_base = path + "/"
			if not FileAccess.file_exists(path.path_join("manifest.json")):
				_base += "hd_pack/"
			_list(_base, "", all)
			names = all
		else:
			_zip = ClassDB.instantiate("ZIPReader")
			if _zip.open(path) != OK:
				return false
			all = Array(_zip.get_files())
			_base = "hd_pack/" if "hd_pack/manifest.json" in all else ""
			names = all.filter(func(name: String) -> bool: return name.begins_with(_base)) \
				.map(func(name: String) -> String: return name.trim_prefix(_base))
		return "manifest.json" in names and "stage5/manifest.json" in names

	func read(name: String) -> PackedByteArray:
		return _zip.read_file(_base + name) if _zip != null else FileAccess.get_file_as_bytes(_base + name)

	func _list(base: String, below: String, into: Array) -> void:
		for name in DirAccess.get_files_at(base + below):
			into.append(below + name)
		for name in DirAccess.get_directories_at(base + below):
			if below.count("/") < 3:
				_list(base, below + name + "/", into)
