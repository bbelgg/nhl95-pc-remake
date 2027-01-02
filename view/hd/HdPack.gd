class_name HdPack
extends RefCounted
## Pure view resources. No references to Sim, input, clocks or game random state.
var identities := []
var jerseys := [0, 1]
const SCALE := 5
const UNIT := Vector2.ONE / SCALE
var arena: Texture2D
var glass: Texture2D
var bowl: HdArena
var crests: Array[Texture2D] = []   # on the scoreboard
var codes := ["", ""]              # there in place of a logo, for a team that has none here
var worn: Array[Texture2D] = [null, null]   # on the jersey
var ice: Texture2D                  # at center ice
var dark: Array[bool] = []
var banks: Array[Dictionary] = []
var patches: Array[Dictionary] = []
var motion = preload("res://view/hd/HdMotion.gd").new()

func stride(e: Entity, team: int, step: int, carrying := false) -> Array:
	return motion.choose(e,team,step,carrying)

func shared() -> bool:
	var path := HdAssets.root + "/baked/shared"
	var rows = JSON.parse_string(FileAccess.get_file_as_string(path + ".json"))
	if not rows is Dictionary or rows.is_empty():
		return false
	var page := HdAssets.texture(path + "-0.png")
	if not page:
		return false
	var frames := {}
	for key in rows:
		var r: Array = rows[key]
		var tex := AtlasTexture.new()
		tex.atlas = page
		tex.region = Rect2(r[1], r[2], r[3], r[4])
		tex.filter_clip = true
		frames[int(key)] = [tex, Vector2i(r[5], r[6])]
	banks.append(frames)
	patches.append({})
	return true

func texture(frame: int, team: int, shape: Shpi.Shape) -> Texture2D:
	var record: Array = banks[team].get(frame, [])
	if record.is_empty() or record[1] != Vector2i(shape.center_x, shape.center_y):
		return null
	var tex: Texture2D = record[0]
	return tex if tex.get_size() == Vector2(shape.width, shape.height) * SCALE else null
