class_name HdArena
extends RefCounted
## Pure presentation. Every pose is reconstructed from recorded effect bytes.
## Each row is painted once, in depth order, even when two neighbours move.

const FAN_COUNT := 135
const BENCH_SIZE := 8
const COUNT := FAN_COUNT + 2 * BENCH_SIZE
const NEAR := Vector2(1920, 384)       # tools/rink-glass.gd
const NEAR_END := 2954.0               # its last row on the rink picture, whatever its height

var arena: Texture2D
var glass: Texture2D
var far_glass: Texture2D
var layer: Node2D
var poses := PackedByteArray()
var _next := PackedByteArray()
var _pages: Array[Texture2D] = []
var _rows: Array[Array] = []


static func _texture(key: String, size: Vector2) -> Texture2D:
	var file := HdAssets.root + "/bowl/" + key + ".png"
	var tex := HdAssets.texture(file)
	return tex if tex != null and tex.get_size() == size else null


static func open(home: int, away: int, hj: int, aj: int) -> HdArena:
	var file := HdAssets.root + "/bowl/" + "manifest.json"
	if not FileAccess.file_exists(file):
		return null
	var manifest = JSON.parse_string(FileAccess.get_file_as_string(file))
	if not manifest is Dictionary:
		return null
	var bowl := HdArena.new()
	bowl.arena = HdAssets.texture(HdAssets.root + "/art/rink.png")
	bowl.glass = _texture("near", NEAR)
	if bowl.glass == null:              # a large pack of before 2027 has the lower one
		bowl.glass = _texture("near", Vector2(1920, 224))
	bowl.far_glass = _texture("far", Vector2(1920, 608))
	if not bowl.arena or not bowl.glass or not bowl.far_glass:
		return null
	if not bowl._page(manifest.get("crowd-%d" % home), "crowd-%d" % home, -1):
		return null
	for team in 2:
		var kit := "bench-%d-%d" % [[home, away][team], [hj, aj][team]]
		if not bowl._page(manifest.get(kit), kit, team):
			return null
	bowl.poses.resize(COUNT)
	bowl._next.resize(COUNT)
	return bowl


## The seats of the original crowd are only counted: crowd.gd and bench.gd draw their own.
static func _nothing(size: Vector2) -> Texture2D:
	var none := PlaceholderTexture2D.new()
	none.size = size
	return none


func _page(data, key: String, team: int) -> bool:
	if not data is Array or data.size() != 2 or not data[1] is Array:
		return false
	if typeof(data[0]) not in [TYPE_FLOAT, TYPE_INT] or data[0] <= 0 or data[0] > 2048:
		return false
	var size := Vector2(2048, data[0])
	var texture := _texture(key, size) if not HdAssets.slim else _nothing(size)
	if texture == null:
		return false
	var rows := []
	var seen := {}
	var count := FAN_COUNT if team < 0 else BENCH_SIZE
	for item in data[1]:
		if not item is Array or item.size() != 2 or not item[1] is Array:
			return false
		if typeof(item[0]) not in [TYPE_FLOAT, TYPE_INT]:
			return false
		var slot := int(item[0])
		if slot < -1 or slot >= count or seen.has(slot):
			return false
		if slot >= 0:
			seen[slot] = true
		if item[1].size() != (1 if slot == -1 else 3):
			return false
		var frames := []
		for box in item[1]:
			if not box is Array or box.size() != 6:
				return false
			for n in box:
				if typeof(n) not in [TYPE_FLOAT, TYPE_INT]:
					return false
			var pos := Vector2(box[0], box[1])
			if team >= 0:
				pos.y += 1600 if team == 0 else 941
			var src := Rect2(box[2], box[3], box[4], box[5])
			var dst := Rect2(pos, src.size)
			if not src.has_area() or not Rect2(Vector2.ZERO, size).encloses(src):
				return false
			if not Rect2(0, 0, 1920, 2960).encloses(dst):
				return false
			frames.append([dst, src])
		if team >= 0:
			slot += FAN_COUNT + team * BENCH_SIZE
		rows.append([slot, frames])
	if seen.size() != count:
		return false
	_pages.append(texture)
	_rows.append(rows)
	return true


func attach(world: Node2D, active: bool) -> void:
	if not is_instance_valid(layer):
		layer = Node2D.new()
		layer.name = "HdBowl"
		layer.scale = Vector2.ONE / 5
		layer.z_index = -998
		layer.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
		layer.draw.connect(_draw)
		world.add_child(layer)
	poses.fill(0)
	layer.visible = active
	layer.queue_redraw()


func detach() -> void:
	if is_instance_valid(layer):
		if layer.draw.is_connected(_draw):
			layer.draw.disconnect(_draw)
		layer.get_parent().remove_child(layer)
		layer.queue_free()
	layer = null


func _draw() -> void:
	for page in _pages.size():
		for row in _rows[page]:
			var index: int = row[0]
			var frame: Array = row[1][poses[index] if index >= 0 else 0]
			layer.draw_texture_rect_region(_pages[page], frame[0], frame[1])
	layer.draw_texture(far_glass, Vector2.ZERO)


func _bench(team: int, id: int, frame: int) -> void:
	var start := FAN_COUNT + team * BENCH_SIZE
	if id == 0x87 + team:
		# Two groups alternate raised arms with leaning into the play.
		for i in BENCH_SIZE:
			_next[start+i] = 0 if frame == 99 else 2 if (frame+i)%3 != 0 else 1
		return
	var spot: Array = Tables.crowd_spots[id]
	var seat := clampi(roundi((spot[1]*5.0 - (1667 if team == 0 else 1008))/70), 0, 7)
	if frame == 99 or frame == 103 or frame == 104:
		seat = (id + team) % BENCH_SIZE
	_next[start+seat] = 2 if frame == 102 or frame == 104 else 1


func update(ids: Array, counters: Array) -> void:
	if not is_instance_valid(layer) or not layer.visible:
		return
	_next.fill(0)
	for i in mini(Crowd.RECORDS, mini(ids.size(), counters.size())):
		var id := int(ids[i])
		var counter := int(counters[i])
		if id < 0 or id >= Tables.crowd_spots.size() or counter <= 0:
			continue
		var seq: int = Tables.crowd_spots[id][2]
		var count := absi(Tables.crowd_sequences[seq])
		if counter > count:
			continue
		var frame := Crowd.frame_of(id, counter)
		if i >= Crowd.HOME_BENCH:
			var team := i - Crowd.HOME_BENCH
			var first := 0x89 + team * 17
			if id == 0x87 + team or (id >= first and id < first + 17):
				_bench(team, id, frame)
		elif id < Crowd.FIGURES or (i == 17 and id < FAN_COUNT):
			var phase: int = frame - Tables.crowd_sequences[seq+1]
			if count == 1:
				_next[id] = 1 if id % 3 else 2
			elif phase != 0:
				_next[id] = 1 if phase % 2 else 2
	if _next != poses:
		var previous := poses
		poses = _next
		_next = previous
		layer.queue_redraw()
