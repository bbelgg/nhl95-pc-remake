class_name HdAssets
extends RefCounted
const BUILT := "res://build/hd-web/pack"      # what tools/web/pack-hd.py makes
const PLAYERS := 3          # of the 3D model of the players: its gloves go with the grip in live.gd
## The pictures of the HD graphics, kept outside the game's own file (docs/HD.md): a folder in the macOS
## app or beside another program, in the browser what HdDownload.gd has brought.
static var root := location()
## What the teams of NHL 1994-95 wear in place of their logos. The project keeps it outside the folder.
static var logos := _logo_folder()
static var stamp := ""
static var verified := {}
## What tools/web/pack-hd.py makes (version 3): without the painted pictures of the
## men that the live 3D players always cover, so it is no use without these.
static var slim := false

static func location() -> String:
	if OS.has_feature("web"):
		return "/hd_pack"   # in memory, apart from the saved games in user://
	if OS.has_feature("editor"):   # a large one, or what tools/web/pack-hd.py makes
		return ProjectSettings.globalize_path("res://hd_pack" if FileAccess.file_exists("res://hd_pack/manifest.json") else BUILT)
	var folder := OS.get_executable_path().get_base_dir()
	if folder.ends_with(".app/Contents/MacOS"):
		folder = folder.get_base_dir().path_join("Resources")
	return folder.path_join("hd_pack")

## Where the pictures of a roster pack may be (`kind`: "logos", "faces" or "masks"), the best first. Those of a pack
## that came with the game are here, as pictures stay out of the game's own file.
## A version that the player put in its place has logos of its own: what it left out is gone.
static func pictures(pack: RosterPacks.Pack, kind: String) -> Array:
	if kind == "logos" and PackInstall.is_own(pack):
		return [pack.dir + kind]
	return [pack.dir + kind, root + "/packs/%s/%s" % [pack.id, kind]]

## The same, and before it those of the packs of only looks for this set. `pack`: null for NHL 94-95
static func looks(pack: RosterPacks.Pack, kind: String) -> Array:
	var number := pack.number if pack != null else RosterSets.ORIGINAL
	return RosterPacks.looks_of(number).map(func(one: RosterPacks.Pack) -> String: return one.dir + kind)

static func present() -> bool:
	return FileAccess.file_exists(root + "/manifest.json")

static func _logo_folder() -> String:
	var own := ProjectSettings.globalize_path("res://private/logos")
	return own if OS.has_feature("editor") and DirAccess.dir_exists_absolute(own) else root + "/logos"

## The files are here and match their hashes. The pack also holds players.bin, which
## only tools/pack-stage5.gd reads.
static func available() -> bool:
	var manifest := root + "/manifest.json"
	if not HdDownload.supported() or not FileAccess.file_exists(manifest):
		return false
	var info = JSON.parse_string(FileAccess.get_file_as_string(manifest))
	if not info is Dictionary or info.get("version") not in VERSIONS or not info.get("files") is Dictionary:
		return false
	if not info.get("stamp") is String:
		return false
	var small: bool = info.version == VERSIONS[1]
	for part in REQUIRED:
		if small and PAINTED.has(part):
			continue
		var name: String = part if info.files.has(part) else part.get_basename() + ".webp"
		var file := root.path_join(name)
		if not info.files.has(name) or not FileAccess.file_exists(file):
			return false
		if not intact(file, info.files[name]):
			return false
	if not has_players(info.stamp):
		return false
	stamp = info.stamp
	slim = small
	return true

## The 3D model of the players (live.gd) that belongs to this pack. Without it the graphics
## are classic.
static func has_players(of: String) -> bool:
	var file := root + "/live/manifest.json"
	if not FileAccess.file_exists(file):
		return false
	var info = JSON.parse_string(FileAccess.get_file_as_string(file))
	return info is Dictionary and info.get("version") == PLAYERS and info.get("base") == of and info.get("files") is Dictionary \
		and intact(root + "/live/live.bin", str(info.files.get("live.bin")))

## The file matches its hash. Hashed once, then again only when it changes.
static func intact(file: String, digest: String) -> bool:
	if not FileAccess.file_exists(file):
		return false
	if OS.has_feature("web"):
		return true   # the page checked every part
	var token = [FileAccess.get_modified_time(file), FileAccess.get_size(file), digest]
	if verified.get(file) != token:
		if FileAccess.get_sha256(file) != digest:
			return false
		verified[file] = token
	return true

## A picture by this name: the PNG, or the WebP that a build has in its place
static func image(file: String) -> Image:
	return Image.load_from_file(file if FileAccess.file_exists(file) else file.get_basename() + ".webp")

static func texture(file: String) -> Texture2D:
	var picture := image(file)
	return ImageTexture.create_from_image(picture) if picture else null

const VERSIONS := [2.0, 3.0]        # (as JSON has them) of the large pack, and of what a build has
## What a build leaves out
const PAINTED := ["art/bench.png", "bowl/bench-14-1.png", "bowl/bench-3-0.png", "bowl/crowd-3.png",
	"shortstick/color0.png", "shortstick/color1.png", "shortstick/uv0.png", "shortstick/uv1.png"]

const REQUIRED = [
	"art/bench.png",
	"art/fans-back.png",
	"art/fans-front.png",
	"art/fans-side.png",
	"art/goals.png",
	"art/knit.png",
	"art/rink.png",
	"baked/14-1-0.png",
	"baked/14-1-1.png",
	"baked/14-1-2.png",
	"baked/14-1.json",
	"baked/3-0-0.png",
	"baked/3-0-1.png",
	"baked/3-0-2.png",
	"baked/3-0.json",
	"baked/celebrate.json",
	"baked/cover.json",
	"baked/dive.json",
	"baked/dive_return.json",
	"baked/dive_side.json",
	"baked/keeper.json",
	"baked/motion.json",
	"baked/numbers.png",
	"baked/release.json",
	"baked/set_turn.json",
	"baked/shared-0.png",
	"baked/shared.json",
	"bowl/bench-14-1.png",
	"bowl/bench-3-0.png",
	"bowl/crowd-3.png",
	"bowl/far.png",
	"bowl/manifest.json",
	"bowl/near.png",
	"materials/hockey.png",
	"official.json",
	"official.png",
	"shortstick/book.json",
	"shortstick/color0.png",
	"shortstick/color1.png",
	"shortstick/margins.json",
	"shortstick/uv0.png",
	"shortstick/uv1.png",
	"src/inventory.json"
]
