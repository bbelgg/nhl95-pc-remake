extends Node
## Access to the original game files. The port does not ship any asset of the game; it reads the
## files of an installation of NHL Hockey (the directory with the .PPV banks, the databases and the sound files; HOCKEY.EXE itself is not needed).
## The directory is taken from user://settings.cfg (key files/game_dir), the NHL_GAME_DIR
## environment variable, or assets/original_gamefiles of this project when it runs from a checkout.
## Lookups are case insensitive because DOS file names were upper case and most dumps are not.

const SafeFile := preload("res://loaders/SafeFile.gd")

const SETTINGS_PATH := "user://settings.cfg"
const DATA_DIR := "user://data"
## Files a web build leaves out of its package to start sooner (tools/build-web.sh puts them
## under gamefiles/ beside the page): fetched after start into LATE_DIR, kept there for
## later visits. Until one arrives, has() is false for it (the announcer stays silent).
const LATE_FILES := ["xbruce2.viv"]
const LATE_DIR := "user://gamefiles"
const LATE_TIMEOUT := 45.0    # seconds; then the download counts as failed and can be asked for again

signal file_arrived(name: String)

var game_dir: String = ""
var use_data := true          # read the copies of user://data first (the tests read the installation)
var data_dir := DATA_DIR      # user overlay location; tests may point this at an isolated directory
var _index: Dictionary = {}   # lower case name -> real path
var _late: Dictionary = {}    # the late files being fetched now

func _ready() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(SETTINGS_PATH) == OK:
		game_dir = cfg.get_value("files", "game_dir", "")
	if game_dir == "" or not DirAccess.dir_exists_absolute(game_dir):
		game_dir = OS.get_environment("NHL_GAME_DIR")
	if game_dir == "" or not DirAccess.dir_exists_absolute(game_dir):
		game_dir = repository_game_dir()
	if game_dir != "":
		set_game_dir(game_dir, false)
	if OS.has_feature("web"):
		fetch_late_files()

## web builds: the LATE_FILES the package lacks, from the browser's storage or the site. Called
## again, it asks for those that failed (App._announcer_here), not for those on their way
func fetch_late_files() -> void:
	DirAccess.make_dir_recursive_absolute(LATE_DIR)
	var location = JavaScriptBridge.get_interface("location")
	var href := str(location.href) if location != null else ""
	var base := href.get_slice("?", 0).get_slice("#", 0).get_base_dir()
	for n in LATE_FILES:
		if has(n) or _late.has(n):
			continue
		var local: String = LATE_DIR.path_join(n)
		if FileAccess.file_exists(local):
			_index[n] = local
			continue
		var req := HTTPRequest.new()
		req.timeout = LATE_TIMEOUT
		add_child(req)
		req.request_completed.connect(_late_file_done.bind(n, req))
		_late[n] = true
		if req.request(base.path_join("gamefiles").path_join(n)) != OK:
			_late.erase(n)
			req.queue_free()

func _late_file_done(result: int, code: int, _headers: PackedStringArray, body: PackedByteArray, n: String, req: HTTPRequest) -> void:
	req.queue_free()
	_late.erase(n)
	if result != HTTPRequest.RESULT_SUCCESS or code != 200 or body.is_empty():
		push_warning("could not fetch %s (result %d, HTTP %d)" % [n, result, code])
		return
	var local: String = LATE_DIR.path_join(n)
	if not SafeFile.write(local, body):
		push_warning("could not store %s in %s" % [n, LATE_DIR])
		return
	_index[n] = local
	file_arrived.emit(n)

## assets/original_gamefiles of the project: the real directory when running from a
## checkout, or the copy packed into an exported build (tools/build-macos.sh)
static func repository_game_dir() -> String:
	var p := ProjectSettings.globalize_path("res://assets/original_gamefiles").simplify_path()
	if p.is_absolute_path() and (FileAccess.file_exists(p.path_join("RINK.QFS")) or FileAccess.file_exists(p.path_join("rink.qfs"))):
		return p
	const PACKED := "res://assets/original_gamefiles"
	if FileAccess.file_exists(PACKED.path_join("RINK.QFS")) or FileAccess.file_exists(PACKED.path_join("rink.qfs")):
		return PACKED
	return ""

func set_game_dir(path: String, save: bool = true) -> void:
	game_dir = path
	_index.clear()
	var d := DirAccess.open(path)
	if d == null:
		push_warning("game directory not found: " + path)
		return
	d.list_dir_begin()
	var n := d.get_next()
	while n != "":
		if not d.current_is_dir():
			_index[n.to_lower()] = path.path_join(n)
		n = d.get_next()
	d.list_dir_end()
	if save:
		var cfg := ConfigFile.new()
		cfg.load(SETTINGS_PATH)          # (the other settings are in the same file)
		cfg.set_value("files", "game_dir", path)
		SafeFile.write(SETTINGS_PATH, cfg.encode_to_text().to_utf8_buffer())

func available() -> bool:
	return not _index.is_empty()

func has(name: String) -> bool:
	return _index.has(name.to_lower())

func path_of(name: String) -> String:
	return _index.get(name.to_lower(), "")

## Reads a game file (unpacking it when it is compressed), empty array when missing
func read(name: String) -> PackedByteArray:
	var p := path_of(name)
	if p == "":
		return PackedByteArray()
	var data := FileAccess.get_file_as_bytes(p)
	return RefPack.unpack(data)

## Reads a file without unpacking it (databases, palettes, tiles); a copy the port wrote into
## user://data (the databases the front end changes) comes first
func read_raw(name: String) -> PackedByteArray:
	var u := data_dir.path_join(name.to_lower())
	if use_data and FileAccess.file_exists(u):
		return FileAccess.get_file_as_bytes(u)
	var p := path_of(name)
	if p == "":
		return PackedByteArray()
	return FileAccess.get_file_as_bytes(p)

## the original file, never the copy in user://data
func read_original(name: String) -> PackedByteArray:
	var p := path_of(name)
	return FileAccess.get_file_as_bytes(p) if p != "" else PackedByteArray()

## writes a database of the installation: the port keeps its changes in user://data (the game
## directory stays as installed)
func write_data(name: String, data: PackedByteArray) -> bool:
	DirAccess.make_dir_recursive_absolute(data_dir)
	return SafeFile.write(data_dir.path_join(name.to_lower()), data)

## the copies of user://data are dropped (the databases as installed again)
func reset_data(name: String = "") -> void:
	if name != "":
		DirAccess.remove_absolute(data_dir.path_join(name.to_lower()))
		return
	var d := DirAccess.open(data_dir)
	if d != null:
		for f in d.get_files():
			d.remove(f)

## loadfile_auto(): tries the .fsh/.qfs/.vsh/.qvs variants of a shape bank name
func read_bank(base: String) -> PackedByteArray:
	for ext in ["", ".fsh", ".qfs", ".vsh", ".qvs", ".PPV", ".ppv", ".iff", ".IFF"]:
		if has(base + ext):
			return read(base + ext)
	return PackedByteArray()

## load_sprite_banks(): file name of sprite bank i (0..22); from bank 20 on the DOS 8.3 limit drops
## the underscore ("10001049.PPV")
static func sprite_bank_name(i: int) -> String:
	var half := i / 2
	if i < 20:
		return ("%d00_%d49" if i % 2 == 0 else "%d50_%d99") % [half, half]
	return ("%d00%d49" if i % 2 == 0 else "%d50%d99") % [half, half]
