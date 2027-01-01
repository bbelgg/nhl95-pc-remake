extends RefCounted
# The live 3D skaters. The match still shows its own frames: each names a pose of the
# model (tools/live). Here a man moves from pose to pose, and his arms, hands and a stick
# of one length follow the puck he carries. All of them stand in one picture, painted by
# live.gdshader; a sprite in place of each baked picture shows his part of it.
# Reads the match and the sprites, never writes to them. Without the model the baked
# pictures stay.
const SHADER := preload("res://view/hd/live.gdshader")
const Studio := preload("res://view/hd/studio.gd")
const Scene := preload("res://view/DrawnScene.gd")
const CAST := preload("res://view/hd/cast.gdshader")
const Faces := preload("res://view/hd/faces.gd")
const Masks := preload("res://view/hd/masks.gd")
const FALLS := [Vector2(.62, -.20), Vector2(-.56, .16)]     # where a man's shadow goes for each unit of height
const MODEL := HdAssets.PLAYERS
const PARTS := 18
const COLS := 28                    # poses in a row of the texture, as in the shader
const SPAN := Vector2(40, 36)       # half a man's tile in rink units...
const PIVOT := Vector2(0, -8)      # ...and his place on the ice from its middle
const TILES := Vector2i(5, 3)
const MEN := 13                     # the skaters and goalies, and the referee last
const JUDGE := 12
const ROW := 42                     # texels of a man in the `now` texture
const STICK := 23.0                 # from the top hand to the heel, but for its depth in reach()
const LONGEST := 25.5              # ...and as far as it can be seen to go
const BLADE_LONG := 5.4            # of the blade, from heel to toe
const REACH := 9.2                  # shoulder to palm with a straight arm
const SHRUG := 1.4                  # how far the shoulder of the lower arm goes with it
const HUMERUS := 4.45               # shoulder to elbow...
const RADIUS := 3.75                # ...to the wrist...
const WRIST := 1.45                 # ...to the middle of the palm
const UP := Vector3(0, .854, .52)   # up from the ice for the camera
const AWAY := Vector3(0, .52, -.854)    # along the ice away from it
const FOOT := Vector3(.5, -.5, 0)   # what he turns and leans about
const ICE := -1.65                  # height on the screen of a blade on the ice at his place
const KEPT := 6                     # of the last poses, that many are blended
const EVEN := 5.0                   # steps a pose takes to come: the match changes frames every 5
const SOFT := 3.5                   # ...and to begin and end coming; a shot is sharper
const PUSHED := 2.5                 # the same for a push, which is quicker than the way back
const FIRM := 2.5
const HANDS := 2.6                   # rink units a hand goes in a step, at most; more in a shot...
const SWISH := .62                   # ...and radians the stick turns
const SWEEPS := .8                   # of the clock, from the puck to the end of a pass: four steps
const RAISES := .11                  # how much of a wind up a step has room for
const TILT := .34                   # the farthest he leans, in radians
# The model is as big as the small pictures of 1995. Drawn, the men are bigger, the goalies most of all,
# as the goal is, and nobody is of one size: the game has no heights, but a weight of 0 to 15 for everybody.
const SKATER := 1.134
const KEEPER := 1.22
const TALLER := .06                 # how much a very heavy man is taller, or a light one shorter...
const BROADER := .05                # ...and how much his body and limbs are thicker besides
const SLENDER := 1.0                # the model's body is wide for a man of that height...
const PADDED := .97                 # ...the goalie's too, but most of that is his pads
const MIDDLING := 7.5               # the weight of most
enum {NONE, SLAP, TIMER, PASS}
# The match's lists of frames for them, by the side of the wind up: his left (as he is in the
# pictures, a left-handed man), his right. The fakes begin like the shots.
const SWINGS := {0x3f9: [SLAP, true], 0x491: [SLAP, false], 0xdd3: [TIMER, true], 0xe2b: [TIMER, false],
	0x389: [PASS, true], 0x3c1: [PASS, false], 0x1265: [SLAP, true], 0x12dd: [SLAP, false], 0x1355: [TIMER, true], 0x138d: [TIMER, false]}
const FAKES := [0x1265, 0x12dd, 0x1355, 0x138d]
enum {PELVIS, SPINE, NECK, HEAD, UPPER, UPPER_R, FORE, FORE_R, HAND, HAND_R, THIGH, THIGH_R, SHIN, SHIN_R, SKATE, SKATE_R, SHAFT, BLADE}

class Man:
	var who := PackedInt32Array([0, 0, 0, 0, 0, 0])         # the last poses...
	var share := PackedFloat32Array([1, 0, 0, 0, 0, 0])     # ...how much of each is seen...
	var since := PackedFloat32Array([0, 0, 0, 0, 0, 0])     # ...when each began...
	var ways := PackedFloat32Array([0, 0, 0, 0, 0, 0])      # ...where it faces, counted on through full turns...
	var more := PackedFloat32Array([0, 0, 0, 0, 0, 0])      # ...how far it is turned to face there...
	var spins := [Basis(), Basis(), Basis(), Basis(), Basis(), Basis()]       # ...and how it is turned to where he faces now
	var turns := [Basis(), Basis(), Basis(), Basis(), Basis(), Basis()]     # all of that and his lean, times its share
	var span := EVEN        # steps the newest pose takes to come
	var tilt := Quaternion()    # his lean: towards where he is pushed or pushes himself
	var tilted := Basis()
	var leans := Vector3.ZERO
	var leaning := Vector3.ZERO     # how fast that changes
	var astern := false     # he skates backwards
	var yaw := 0.0          # where he faces...
	var yawing := 0.0       # ...and how fast he turns
	var soft := SOFT
	var pace := Vector2.ZERO    # his speed over the last steps, y up, as if he were not mirrored
	var been := Vector2.ZERO
	var over := 0.0         # how much he leans over a puck between him and the camera
	var veer := 0.0         # his way between two of the eight directions
	var time := -1.0
	var mirror := false
	var follow := 0.0       # how much of the blade's place comes from the puck
	var arms := 0.0         # how much of the arms is worked out here
	var aim := Vector2.ZERO # the puck in his own coordinates, while he plays it
	var grip := .4          # how far down the shaft the lower hand is
	var free := 0.0         # how much that hand has let go
	var act := NONE         # the shot or pass he is in...
	var did := NONE         # ...and the last one, while its end still shows...
	var from_left := true   # ...a forehand, or a backhand from his right, as if he were not mirrored
	var ruled := true       # ...which of them it is in the match
	var low := 1.0          # how much his blade is on the ice
	var hand := Vector3.ZERO    # his top hand, from the shoulder
	var touch := -1             # what happens to him: checks.gd...
	var touched := 0.0          # ...since when...
	var contact := 0            # ...the body for it...
	var holds := 0.0            # ...and how much of his arms goes with it
	var keeps := 0.0            # how much of them stays with the puck he still has
	var gripped := [Vector3.INF, Vector3.INF]   # where his palms are drawn, from the shoulders, as he is turned...
	var shaft := Vector3.INF    # ...and the way of the stick
	var from_hand := Vector3.ZERO   # where a pass began: his top hand...
	var from_shaft := Vector3.DOWN  # ...and the way of the stick, as he is turned
	var level := 1          # how low he skates, from stance.gd...
	var look := 0           # ...what his legs did last...
	var round := -1         # ...the side he turns to, 0 his left...
	var round_since := 0.0  # ...since when...
	var round_seen := -99.0     # ...and until when...
	var round_first := 0    # ...and the beat it began with
	var swivel := [NAN, NAN]    # how far each elbow is turned out...
	var tries := 1.0        # ...and which way it looks for a better place
	var clock := 0.0        # ...how far it is: 3 the stick is up, 7 it meets the puck, 9 the end
	var shot := 0.0         # how much of the hold comes from it
	var fired := -1.0       # when the puck left
	var high := 0.0         # how far up the stick got before it came down: a quick shot has little
	var turned := 5.0       # the clock when it began to come down
	var left_at := Vector2.ZERO     # where on the rink the puck was then
	var lift := .5          # how steeply it rises, 0 along the ice
	var hard := .7          # how fast it goes, 1 a full slapshot
	var near := 99.0        # how far the pass for a one-timer still is
	var had := false        # he had the puck in the last picture
	var spot_hit := Vector2.ZERO    # where the blade meets the puck, from his skates
	var to := Vector2.UP    # where the puck goes
	var tip := Vector2.ZERO # where the middle of his blade is drawn, from his skates, y up
	var turn := 0.0         # of his head
	var nod := 0.0
	var still := 0.0        # steps he has stood
	var spot := Vector2.ZERO
	var badge := -1         # what the paint was last made for
	var flipped := -1
	var named := ""         # who he is...
	var visor := true       # ...and whether he wears one
	var single := .8        # how much of the time he skates with one hand on the stick at full speed...
	var swing := 1.0        # ...how far his free arm goes then...
	var wide := 0.0         # ...and how far to the side he has the stick
	var kit := []
	var heads := PackedInt32Array([0, 0, 0, 0, 0, 0])             # where each of those poses starts in `lib`
	var count := 1          # how many of them still show
	var play := 0           # what he does besides, from habits.gd...
	var part := 0.0         # ...how much of it shows...
	var began := 0.0        # ...since when...
	var mate := -1          # ...to whom...
	var armed := NAN        # ...and how far forward his free arm is
	var palms := [Vector3.INF, Vector3.INF]     # the referee's, from his shoulders
	var facing := NAN       # ...and which way he stands for it
	var slot := 0
	var track := 0.0        # how far a goalie turns on after the puck, from goalie.gd
	var draw := 0.0         # how much of the hold comes from the faceoff, from draw.gd...
	var pulled := -1.0      # ...since when the puck is dropped...
	var dot := Vector2.ZERO     # ...where on the rink...
	var sweep := Vector2.ZERO   # ...where his blade goes from there...
	var won := false            # ...whether the puck goes with it...
	var stroke := 0             # ...what the match does with his stick...
	var blade := Vector3.ZERO   # ...and where his blade is, from the dot
	var size := 1.0         # how big he is drawn, from the ice under him. All above is in his own coordinates

	# A place on the rink, from his sprite and y down, in his own coordinates: y up, not mirrored.
	func own(at: Vector2, flip := mirror) -> Vector2:
		var x := at.x / size
		return Vector2(1.0 - x if flip else x, ICE - (at.y + ICE) / size)

	# And back: where something of him is seen.
	func shown(at: Vector2) -> Vector2:
		return Vector2(1.0 - at.x if mirror else at.x, 0) * size + Vector2(0, (ICE - at.y) * size - ICE)

var names := {}
var table := PackedFloat32Array()       # per pose: grip of the left and right hand, what it has, frame
var lib := PackedFloat32Array()
var port: SubViewport
var mesh := []          # the skater and the goalie
var men := []           # per slot: Sprite2D, MeshInstance3D, Man
var now := PackedFloat32Array()
var now_tex: ImageTexture
var rows := TILES.y                 # of tiles in the picture now...
var roomy := 0.0                    # ...and since when there are more than needed
var tiles := PackedInt32Array()     # man -> his tile, -1 for none
var picks := {}         # slot -> name of the pose, from illustrated.gd
var scale := 0          # pixels a rink unit
var shown := 0
var moment := 0.0       # the step of the last picture
var saved := []         # shadows to put back
var dimmed := []        # shadows of men who lie
var hidden := []        # pictures of the match that the stage had left to be seen
var swings := {}        # frame 96-143 -> pose
# Men who cheer at the bench, and the captain who takes the Cup: the frame they are shown as.
const LIKE := {699: 188, 700: 189, 701: 196, 702: 197, 872: 358, 873: 220, 874: 218, 875: 218}
var cups := {}          # man -> the Cup in his hands, from cup.gd
var cels := {}          # any frame -> a skater's pose of it
var facings := PackedFloat32Array()     # per pose: where the hips face, clockwise from away; NAN lying down
# Skating backwards and falling the poses of most directions were read wrong from the small pictures.
# One direction has them right: that one is turned. First frame, how many a direction, the good one.
const TURNED := [[272, 4, 2], [304, 4, 2], [1072, 2, 0], [1088, 2, 0]]
var laid := {}          # slot -> where a man who lies on the ice is: it does not mirror him
var habits := preload("res://view/hd/habits.gd").new()
var stance := preload("res://view/hd/stance.gd").new()
var shots := preload("res://view/hd/shots.gd").new()
var goalie := preload("res://view/hd/goalie.gd").new()
var draw := preload("res://view/hd/draw.gd").new()
var signals := preload("res://view/hd/signals.gd").new()
const Cup := preload("res://view/hd/cup.gd")
const Hands := preload("res://view/hd/hands.gd")
var fall := preload("res://view/hd/fall.gd").new()
var checks := preload("res://view/hd/checks.gd").new()
var bare: ArrayMesh     # the skaters' model with bare hands
var back_to := Vector3.ZERO     # where the back of an open hand is to face, for arm()
var benched := -1       # the first of the poses for the benches, from bench.gd
var stand := {}         # pose -> [the one to show, how far to turn it]

static func open():
	var folder: String = HdAssets.root + "/live/"
	if not FileAccess.file_exists(folder + "manifest.json") or PerfLog.switch_on("NHL_NO_LIVE", "nolive"):
		return null
	var info = JSON.parse_string(FileAccess.get_file_as_string(folder + "manifest.json"))
	if not info is Dictionary or info.get("version") != MODEL or info.get("base") != HdAssets.stamp or not HdAssets.intact(folder + "live.bin", info.files["live.bin"]):
		return null
	# The trimmed web engine of older builds has no 3D.
	if not ClassDB.class_exists("MeshInstance3D"):
		return null
	var live = new()
	return live if live.read(folder + "live.bin") else null

func read(path: String) -> bool:
	var raw := FileAccess.get_file_as_bytes(path)
	# A pack made here, and one to download (tools/web/pack-hd.py).
	var kind := ["NHL95LV1", "NHL95LV2"].find(raw.slice(0, 8).get_string_from_ascii())
	if raw.size() < 16 or kind < 0:
		return false
	var data := raw.slice(12).decompress(raw.decode_u32(8), [FileAccess.COMPRESSION_DEFLATE, FileAccess.COMPRESSION_BROTLI][kind])
	var blobs := []
	var at := 0
	while at < data.size():
		var n := data.decode_u32(at)
		blobs.append(data.slice(at + 4, at + 4 + n))
		at += 4 + n
	if blobs.size() != 13:
		return false
	mesh = [build(blobs, 0), build(blobs, 5)]
	bare = Hands.fitted(mesh[0])
	table = blobs[10].to_float32_array()
	names = JSON.parse_string(blobs[12].get_string_from_utf8())
	for q in table.size() / 4:
		var f := int(table[q * 4 + 3])
		if f >= 96 and f < 144 and int(table[q * 4 + 2]) >> 4 == 0 and not swings.has(f):
			swings[f] = q
	var half: PackedByteArray = blobs[11]
	var rows := ceili(half.size() / 8.0 / (COLS * PARTS * 4))
	half.resize(rows * COLS * PARTS * 4 * 8)
	var img := Image.create_from_data(COLS * PARTS * 4, rows, false, Image.FORMAT_RGBAH, half)
	img.convert(Image.FORMAT_RGBAF)
	lib = img.get_data().to_float32_array()
	for q in table.size() / 4:
		if not cels.has(int(table[q * 4 + 3])) and int(table[q * 4 + 2]) >> 4 == 0:
			cels[int(table[q * 4 + 3])] = q
	habits.extend(self)
	stance.extend(self)
	shots.extend(self)
	goalie.extend(self)
	draw.extend(self)
	fall.extend(self)
	signals.extend(self)
	load("res://view/hd/presenter.gd").extend(self)      # right after the signals
	checks.extend(self)
	benched = table.size() / 4
	load("res://view/hd/bench.gd").extend(self)
	rows = ceili(table.size() / 4.0 / COLS)
	var full := lib.duplicate()
	full.resize(rows * COLS * PARTS * 16)
	img = Image.create_from_data(COLS * PARTS * 4, rows, false, Image.FORMAT_RGBAF, full.to_byte_array())
	img.convert(Image.FORMAT_RGBAH)
	poses_tex = ImageTexture.create_from_image(img)
	facings.resize(table.size() / 4)
	for q in facings.size():
		# From the axis through the hips: bent over, the front of them points at the ice.
		var i := q * PARTS * 16
		var across := Vector3(lib[i], lib[i + 1], lib[i + 2]).normalized()
		var spine := Vector3(lib[i + 3 * 16 + 3], lib[i + 3 * 16 + 7], lib[i + 3 * 16 + 11]) - Vector3(lib[i + 3], lib[i + 7], lib[i + 11])
		var flat := Vector2(-across.x, across.dot(AWAY))
		facings[q] = atan2(flat.y, flat.x) if flat.length() > .55 and (int(table[q * 4 + 3]) < 80 or spine.dot(UP) > 3.0) else NAN
	# Our own bodies face away.
	for q in range(habits.first, facings.size()):
		facings[q] = 0.0
	var good := {}
	for q in facings.size():
		var f := int(table[q * 4 + 3])
		for t in TURNED:
			if f >= t[0] + t[1] * t[2] and f < t[0] + t[1] * (t[2] + 1):
				facings[q] = wrapf(t[2] * PI / 4, -PI, PI)
				for key in [Vector2i(f, int(table[q * 4 + 2])), Vector2i(f, -1)]:
					if not good.has(key):
						good[key] = q
	for q in facings.size():
		var f := int(table[q * 4 + 3])
		for t in TURNED:
			if f >= t[0] and f < t[0] + t[1] * 8:
				var from: int = t[0] + t[1] * t[2] + (f - t[0]) % int(t[1])
				var to = good.get(Vector2i(from, int(table[q * 4 + 2])), good.get(Vector2i(from, -1), -1))
				if to >= 0:
					stand[q] = [to, wrapf(((f - t[0]) / int(t[1]) - t[2]) * PI / 4, -PI, PI)]
	# Backwards: a glide and a push of each leg, for each of the eight headings.
	astern = facings.size()
	for k in 24:
		table.append_array(PackedFloat32Array([0, 0, 3, 160 + k]))
		facings.append(wrapf(k / 3 * PI / 4, -PI, PI))
		stand[astern + k] = [habits.first + (habits.NEAR if absi(k / 3 - 4) < 2 else habits.BACK) + k % 3, facings[-1]]
	stance.map(self)
	fall.map(self)
	return not names.is_empty()

var astern := -1        # the first of the poses for skating backwards
var poses_tex: ImageTexture

func build(blobs: Array, first: int) -> ArrayMesh:
	var v := vectors(blobs[first + 0])
	var n := vectors(blobs[first + 1])
	var uv: PackedFloat32Array = blobs[first + 2].to_float32_array()
	var info: PackedFloat32Array = blobs[first + 3].to_float32_array()
	var tri: PackedInt32Array = blobs[first + 4].to_int32_array()
	var count := v.size()
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	var p := PackedVector2Array()
	var q := PackedVector2Array()
	var role := PackedColorArray()
	# The model twice: painted, and as its own outline.
	for copy in 2:
		for i in count:
			p.append(Vector2(uv[i * 2], uv[i * 2 + 1]))
			q.append(Vector2(info[i * 3], info[i * 3 + 1]))
			var kind := info[i * 3 + 2]
			role.append(Color(kind / 255.0, 0.0 if copy == 0 else (.20 if kind == 13 or kind == 14 or kind == 12 else .42), 0))
	v.append_array(v)
	n.append_array(n)
	var all := tri.duplicate()
	for i in range(0, tri.size(), 3):
		if info[tri[i] * 3 + 2] != 15:      # the visor has none
			all.append_array(PackedInt32Array([tri[i] + count, tri[i + 1] + count, tri[i + 2] + count]))
	arrays[Mesh.ARRAY_VERTEX] = v
	arrays[Mesh.ARRAY_NORMAL] = n
	arrays[Mesh.ARRAY_TEX_UV] = p
	arrays[Mesh.ARRAY_TEX_UV2] = q
	arrays[Mesh.ARRAY_COLOR] = role
	arrays[Mesh.ARRAY_INDEX] = all
	var made := ArrayMesh.new()
	made.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	made.custom_aabb = AABB(Vector3(-500, -500, -500), Vector3(1000, 1000, 1000))
	return made

static func vectors(bytes: PackedByteArray) -> PackedVector3Array:
	var f := bytes.to_float32_array()
	var out := PackedVector3Array()
	out.resize(f.size() / 3)
	for i in out.size():
		out[i] = Vector3(f[i * 3], f[i * 3 + 1], f[i * 3 + 2])
	return out

func attach(game, stage) -> void:
	port = Studio.port("LiveSkaters", true)
	now.resize(ROW * MEN * 4)
	tiles.resize(MEN)
	tiles.fill(-1)
	now_tex = ImageTexture.create_from_image(Studio.rows(now, MEN))
	var over := Studio.over()
	for j in MEN:
		var body := MeshInstance3D.new()
		body.mesh = mesh[0] if j != JUDGE else bare
		var ink := ShaderMaterial.new()
		ink.shader = SHADER
		ink.set_shader_parameter("span", SPAN)
		ink.set_shader_parameter("pivot", -PIVOT)
		ink.set_shader_parameter("slot", j)
		ink.set_shader_parameter("poses", poses_tex)
		ink.set_shader_parameter("now", now_tex)
		body.material_override = ink
		ink.set_shader_parameter("official", j == JUDGE)
		ink.set_shader_parameter("build", girth(0.0))
		body.visible = false
		port.add_child(body)
		var sprite := Sprite2D.new()
		sprite.name = "LivePlayer"
		sprite.centered = false
		sprite.visible = false
		sprite.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
		sprite.material = over
		sprite.texture = AtlasTexture.new()
		(game.sprites[j] if j != JUDGE else stage.baseline.official).add_child(sprite)
		# What the lamps on both sides leave of him on the ice: his own picture, laid down.
		var casts := []
		for k in 2:
			var cast := Sprite2D.new()
			cast.name = "LiveShadow"
			cast.centered = false
			cast.visible = false
			cast.z_index = -404
			cast.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
			cast.material = ShaderMaterial.new()
			cast.material.shader = CAST
			cast.material.set_shader_parameter("strength", .30 if k == 0 else .17)
			cast.texture = sprite.texture
			game.world.add_child(cast)
			casts.append(cast)
		men.append([sprite, body, Man.new(), casts])
		men[j][2].slot = j
	game.add_child(port)

func restore() -> void:
	for pair in saved:
		pair[0].position = pair[1]
	saved.clear()
	for patch in dimmed:
		patch.modulate.a = 1.0
	dimmed.clear()
	for src in hidden:
		src.self_modulate.a = 1.0
	hidden.clear()
	for m in men:
		m[0].visible = false
	for j in cups:
		cups[j].body.visible = false

func forget() -> void:
	for m in men:
		m[2].time = -1.0
		m[0].visible = false
		m[1].visible = false
		veil(m)
	picks.clear()

# The picture is as fine as the screen shows it.
func resize(scene: Scene) -> void:
	var fine := scene.fit * scene.fine
	if scene.close_up > 1.0:
		fine *= 1.8    # the goal camera: one size for all of its way
	var want := Studio.fineness(fine, Studio.web())
	if want == scale:
		return
	scale = want
	tiles.fill(-1)
	port.size = Vector2i(SPAN * 2) * scale * Vector2i(TILES.x, rows)
	for j in MEN:
		men[j][0].texture.atlas = port.get_texture()
		men[j][0].offset = -Vector2(SPAN.x + PIVOT.x, SPAN.y - PIVOT.y) * scale
		for cast in men[j][3]:
			cast.offset = men[j][0].offset
			cast.material.set_shader_parameter("fine", float(scale))
		men[j][1].material_override.set_shader_parameter("density", float(scale))

# The picture has room for the men in view and no more: its smooth edges cost the most of all that
# is drawn. A man keeps his tile while he is seen.
func pack(step: float) -> void:
	var need := clampi(ceili(float(shown) / TILES.x), 2, TILES.y)
	if need >= rows or step < roomy:
		roomy = step
	if need > rows or step - roomy > 90.0:
		rows = need
		roomy = step
		tiles.fill(-1)
		port.size.y = int(SPAN.y * 2) * scale * rows
	var taken := {}
	for j in MEN:
		if not men[j][1].visible:
			tiles[j] = -1
		elif tiles[j] >= 0:
			taken[tiles[j]] = true
	var free := 0
	var half := Vector2(1.0 / TILES.x, 1.0 / rows)
	for j in MEN:
		if not men[j][1].visible or tiles[j] >= 0:
			continue
		while taken.has(free):
			free += 1
		taken[free] = true
		tiles[j] = free
		var cell := Vector2(free % TILES.x, free / TILES.x)
		men[j][1].material_override.set_shader_parameter("tile", Vector4(-1 + half.x * (2 * cell.x + 1), 1 - half.y * (2 * cell.y + 1), half.x, half.y))
		men[j][0].texture.region = Rect2(cell * SPAN * 2 * scale, SPAN * 2 * scale)

func pose_of(name: String) -> int:
	return int(names.get(name, -1))

func mix_col(m: Man, part: int, c: int) -> Vector3:
	var out := Vector3.ZERO
	for k in m.count:
		var i := m.heads[k] + part * 16 + c * 4
		out += m.turns[k] * Vector3(lib[i], lib[i + 1], lib[i + 2])
	return out

func mix_origin(m: Man, part: int) -> Vector3:
	var out := Vector3.ZERO
	for k in m.count:
		var i := m.heads[k] + part * 16 + 3
		out += m.turns[k] * Vector3(lib[i] - FOOT.x, lib[i + 4] - FOOT.y, lib[i + 8])
	return out + FOOT

func apply(game, stage, step: float) -> void:
	var scene: Scene = game.picture
	resize(scene)
	moment = step
	var bounds: Rect2 = game.get_viewport_rect().grow(60)
	shown = 0
	laid.clear()
	habits.watch(game, scene, step)
	draw.watch(game, habits, step)
	for j in 12:
		var painted: Sprite2D = stage.painted[j]
		var sprite: Sprite2D = men[j][0]
		var body: MeshInstance3D = men[j][1]
		var m: Man = men[j][2]
		var p := pose_of(picks.get(j, "")) if painted.visible else -1
		var like := cels.get(LIKE.get(int(scene.entities[j].frame), -1), -1) as int
		if like >= 0 and stage.active and game.sprites[j].visible:
			# The stage has no picture of him in his colors and would show the old one.
			p = like
			if not painted.visible:
				game.sprites[j].self_modulate.a = 0.0
				hidden.append(game.sprites[j])
		if p < 0 and scene.entities[j].line_slot == 0 and goalie.map.has(int(scene.entities[j].frame)) and stage.active and game.sprites[j].visible:
			p = goalie.first        # one frame of a goalie has no picture
			if not painted.visible:
				game.sprites[j].self_modulate.a = 0.0
				hidden.append(game.sprites[j])
		if p < 0:
			sprite.visible = false
			body.visible = false
			veil(men[j])
			if cups.has(j):
				cups[j].body.visible = false
			painted.self_modulate.a = 1.0
			m.time = -1.0
			continue
		var src: Sprite2D = game.sprites[j]
		if not bounds.has_point(game.world.transform * src.position):
			# Nobody sees him: no picture, and he starts afresh when he comes in.
			sprite.visible = false
			body.visible = false
			veil(men[j])
			painted.self_modulate.a = 0.0
			m.time = -1.0
			continue
		shown += 1
		meet(game, scene, j, m, body.material_override)
		p = swing(game, scene, j, m, src, p, step)
		p = backwards(m, scene.entities[j], p)
		p = stance.choose(self, m, p, step)
		if int(table[p * 4 + 2]) >> 4 == 1:
			p = goalie.choose(game, self, scene, j, m, int(scene.entities[j].frame), p, src.flip_h, step)
		else:
			p = habits.choose(game, self, scene, j, m, int(table[p * 4 + 3]), p, src.flip_h, step)
		p = draw.choose(game, self, scene, j, m, p, src.flip_h, step)
		p = checks.choose(self, m, scene.entities[j], p, step)
		if shots.has(p):
			m.facing = shots.facing(m)
		elif m.act == PASS and m.clock > 5.0 and stand.has(p):
			# A pass behind him: he turns some of the way to it.
			var past := wrapf(atan2(m.to.x, m.to.y) - stand[p][1], -PI, PI)
			m.facing = stand[p][1] + (past - clampf(past, -.9, .9)) * .85
		var kind: ArrayMesh = mesh[int(table[p * 4 + 2]) >> 4]
		if body.mesh != kind:
			body.mesh = kind
			body.material_override.set_shader_parameter("keeper", kind == mesh[1])
		carry(m, scene.entities[j], src.position + stage.lead(j), src.flip_h, int(table[p * 4 + 3]), step)
		advance(m, p, src.flip_h, step)
		dress(game, stage, scene, j, m, src.flip_h, body.material_override)
		arrange(game, stage, scene, j, m, src, step)
		sprite.visible = true
		body.visible = true
		painted.self_modulate.a = 0.0
		sprite.scale = Vector2.ONE * m.size / scale / src.scale
		sprite.position = (stage.lead(j) + lifted(m)) / src.scale      # gliding to a draw, too, he is over his shadow
		cup(j, m, int(scene.entities[j].frame), step - m.time)
		m.time = step
	judge(game, stage, scene, step)
	if shown > 0:
		pack(step)
		for j in cups:
			cups[j].body.material_override.set_shader_parameter("tile", men[j][1].material_override.get_shader_parameter("tile"))
		now_tex.update(Studio.rows(now, MEN))
		port.render_target_update_mode = SubViewport.UPDATE_ONCE

func cup(j: int, m: Man, frame: int, gone: float) -> void:
	if Cup.has(frame):
		if not cups.has(j):
			cups[j] = Cup.new(port, SPAN, -PIVOT)
		cups[j].captain(self, m, j * ROW * 4, frame, clampf(gone, 0.0, 20.0))
	elif cups.has(j):
		cups[j].body.visible = false

# The referee's frame as one of a skater's: [frame, whether his arm is up], or nothing for a signal:
# signals.gd and draw.gd have those. Both have eight headings with a glide, four strides, two turns and a stop.
static func judged(f: int) -> Array:
	var up := f >= 715
	if f >= 650 and f < 690 or f >= 715 and f < 755:
		var i := f - (715 if up else 650)
		var k := i % 5
		if f >= 735 and f < 740:
			k = [3, 1, 0, 4, 2][k]
		return [(8 - i / 5) % 8 * 5 + k, up]
	# A turn is a glide: the lean and the way he goes between the headings make it.
	for t in [[755, false], [763, false], [811, true], [819, true]]:
		if f >= t[0] and f < t[0] + 8:
			return [(f - t[0]) * 5, t[1]]
	for t in [[771, false], [827, true]]:
		if f >= t[0] and f < t[0] + 16:
			return [144 + f - t[0], t[1]]
	return []

func judge(game, stage, scene: Scene, step: float) -> void:
	var man: Sprite2D = stage.baseline.official
	var sprite: Sprite2D = men[JUDGE][0]
	var body: MeshInstance3D = men[JUDGE][1]
	var m: Man = men[JUDGE][2]
	var src: Sprite2D = game.sprites[Entity.Slot.REFEREE]
	var cel := int(scene.entities[Entity.Slot.REFEREE].frame)
	var as_skater := judged(cel) if man.visible and src.visible else []
	var at_dot := draw.judge(game, self, m, cel, step) if man.visible and src.visible else -1
	var calls := signals.judge(self, m, scene.entities[Entity.Slot.REFEREE], cel, step) if man.visible and src.visible else -1
	if calls >= 0:
		at_dot = -1
	if at_dot >= 0 or calls >= 0:
		as_skater = [0, false]
	var there: bool = not as_skater.is_empty() and cels.has(as_skater[0]) and game.get_viewport_rect().grow(60).has_point(game.world.transform * src.position)
	sprite.visible = there
	body.visible = there
	# His picture is blended with its alpha multiplied in: no color either.
	man.self_modulate = Color(0, 0, 0, 0) if there else Color.WHITE
	# His signals are still pictures: as tall and slim as he is otherwise.
	man.scale = Vector2.ONE * .93 * (Vector2.ONE if there else Vector2(.97, 1.04))
	if draw.disc != null:
		draw.disc.visible = false
	if not there:
		m.time = -1.0
		veil(men[JUDGE])
		return
	shown += 1
	var gone := clampf(step - m.time, 0.0, 20.0) if m.time >= 0 else 20.0
	var p: int = cels[as_skater[0]]
	m.size = SKATER
	p = calls if calls >= 0 else at_dot if at_dot >= 0 else stance.choose(self, m, p, step, true)
	carry(m, null, src.position + stage.lead(Entity.Slot.REFEREE), false, as_skater[0], step)
	advance(m, p, false, step)
	# He has no stick: his arms swing against his legs, or one is up for a penalty.
	m.high = toward(m.high, 1.0 if as_skater[1] else 0.0, gone, 5.0)
	var base := JUDGE * ROW * 4
	poses_row(m, base)
	now[base + 8] = 0.0
	now[base + 9] = 1.0
	now[base + 10] = 0.0
	now[base + 11] = 0.0
	for k in range(12, 16):
		now[base + k] = 0.0
	var roots := [mix_origin(m, UPPER), mix_origin(m, UPPER_R)]
	var lat: Vector3 = roots[0] - roots[1]
	lat = (lat - UP * lat.dot(UP)).normalized()
	var front := UP.cross(lat)
	var ahead := mix_col(m, PELVIS, 2)
	if front.dot(ahead) < 0:
		front = -front
	var stride := (mix_origin(m, SKATE) - mix_origin(m, SKATE_R)).dot(front)
	# Standing he puts his hands on his hips, or folds his arms.
	var idle: bool = at_dot < 0 and calls < 0 and gone > 0 and not is_nan(m.pace.x) and m.pace.length() < .04 and not as_skater[1]
	m.part = toward(m.part, 1.0 if idle else 0.0, gone, 9.0)
	var folds := smoothstep(-.12, .12, sin(step * .0093 + 1.0))
	var hips := mix_origin(m, PELVIS)
	var held := Vector3.ZERO
	for s in 2:
		var out: Vector3 = lat if s == 0 else -lat
		var swing_by := clampf(stride * (-.42 if s == 0 else .42), -3.2, 3.2)
		var palm: Vector3 = roots[s] - UP * (7.4 - absf(swing_by) * .35) + front * (2.0 + swing_by) + out * 1.3
		if s == 1:
			palm = palm.lerp(roots[s] + UP * 9.8 + out * .8 + front * .6, smoothstep(0.0, 1.0, m.high))
		if m.part > .01:
			var rest: Vector3 = (hips + out * 3.4 + UP * 1.6 + front * .8).lerp(roots[s] - out * 5.2 + front * 3.6 - UP * (4.2 + s * 1.1), folds)
			palm = palm.lerp(rest, smoothstep(0.0, 1.0, m.part))
		if at_dot >= 0:
			palm = draw.palm(m, out.z > 0, roots[s], out, front, mix_origin(m, SHIN + s), step)
		var way := Vector3.ZERO
		if calls >= 0:
			var at: Array = signals.palm(s, roots[s], out, front, hips, mix_origin(m, SHIN_R), mix_origin(m, SKATE_R), step)
			palm = at[0]
			way = at[1]
		# From one thing to the next his hands take a moment.
		var off: Vector3 = palm - roots[s]
		m.palms[s] = off if gone >= 20.0 or m.palms[s] == Vector3.INF else m.palms[s] + (off - m.palms[s]) * (1.0 - exp(-gone / 3.0))
		palm = roots[s] + m.palms[s]
		if at_dot >= 0 and out.z > 0:
			held = palm
		var elbow: Vector3 = (roots[s] + palm) * .5 + (out * (.7 + .8 * m.part) - front * (.9 - 1.6 * (m.high if s == 1 else 0.0)) * (1.0 - .8 * m.part)) * 3.0
		if way != Vector3.ZERO:
			elbow = (roots[s] + palm) * .5 + way * 3.0
		var shape: Array = signals.hand(s, out, front) if calls >= 0 else [Hands.FIST, Vector3.ZERO]
		if calls < 0 and at_dot < 0 and (m.part > .5 or s == 1 and m.high > .5):
			# On his hips or his arms, and up for a penalty.
			shape = [Hands.OPEN, -front if m.high > .5 and s == 1 else out + front * (.6 + folds)]
		back_to = shape[1]
		arm(base + 16, s, roots[s], elbow, palm, front, false, false, out)
		back_to = Vector3.ZERO
		now[base + 16 + (4 + s) * 16 + 15] = shape[0]
	sprite.scale = Vector2.ONE * m.size / scale / src.scale / man.scale
	sprite.position = lifted(m) / src.scale / man.scale
	if at_dot >= 0:
		draw.puck(self, m, man, held, src.scale * man.scale, step)
	shadows(stage, JUDGE, m, src)
	m.time = step

# Backwards the drawn pictures have one pose for a heading, and those for a turn are of a man who
# skates forwards and leans into a curve. The match's own frames tell when each leg pushes; turning
# he stays as he is and only faces the new way.
func backwards(m: Man, actor, p: int) -> int:
	var frame := int(actor.frame)
	var turns: bool = m.astern and m.time >= 0 and frame >= 80 and frame < 96 and (not actor is Entity or actor.flags & Entity.F_BACKWARDS)
	m.astern = int(table[p * 4 + 2]) >> 4 == 0 and (turns or frame >= 160 and frame < 184)
	if not m.astern:
		return p
	return astern + (frame - 160 if frame >= 160 else frame % 8 * 3)

# How he moves, from his places alone: his way between the eight directions of the match, and the
# lean of a man who speeds up, turns, brakes or is hit.
func carry(m: Man, actor, at: Vector2, mirror: bool, frame: int, step: float) -> void:
	var gone := step - m.time
	if m.time < 0 or gone < 0 or gone > 20 or mirror != m.mirror or at.distance_to(m.been) > 7.0 * maxf(gone, 1.0):
		m.pace = Vector2.ZERO
		m.leans = Vector3.ZERO
		m.leaning = Vector3.ZERO
		m.veer = 0.0
		m.been = at
		m.still = 0.0
		m.tilt = Quaternion()
		m.tilted = Basis()
		m.pace = Vector2(NAN, 0)
		return
	if gone <= 0:
		return
	var by := (at - m.been) / gone
	m.been = at
	by = Vector2(-by.x if mirror else by.x, -by.y)
	if is_nan(m.pace.x):
		m.pace = by
	var push := m.pace
	m.pace = m.pace.lerp(by, 1.0 - exp(-gone / 6.0))
	push = (m.pace - push) / gone
	var keeper: bool = actor != null and actor.line_slot == 0
	var much := 0.0
	if frame < 96 or (frame >= 144 and frame < 184):
		much = .3 if keeper else 1.0
	elif frame < 272:
		much = .45
	if keeper and frame >= 400:
		much = .3
	if m.astern:
		much = .35      # he keeps his weight over the skates
	var want := Vector3.ZERO
	if push.length() > .002:
		want = (Vector3(1, 0, 0) * push.x + AWAY * push.y * 1.3)
		want = want.normalized() * TILT * tanh(want.length() / .085) * much
	# A weight on a spring, not a needle: the places of the match are whole numbers and shake.
	# On the ice he leans nowhere.
	var pull := .5 if fall.covers(frame) else .16
	var off_by := m.leans - want
	var kick := (m.leaning + off_by * pull) * gone
	var fade := exp(-pull * gone)
	m.leaning = (m.leaning - kick * pull) * fade
	m.leans = want + (off_by + kick) * fade
	var axis := UP.cross(m.leans)
	m.tilt = Quaternion(axis.normalized(), m.leans.length()) if axis.length() > .003 else Quaternion()
	m.tilted = Basis(m.tilt)
	var off := 0.0
	if m.astern:
		off = 0.0
	elif frame < 80 and m.pace.length() > .55 and not keeper:
		off = wrapf(atan2(m.pace.x, m.pace.y) - (frame % 40) / 5 * PI / 4, -PI, PI)
		if absf(off) > 2.3:
			off = wrapf(off + PI, -PI, PI)      # backwards
		off = clampf(off, -.42, .42) * 1.1 if absf(off) < .75 else 0.0
		if frame % 40 / 5 == 4:
			off *= .3       # straight at the camera every bit of it shows
	elif keeper:
		off = m.track
	m.veer = toward(m.veer, off, gone, 5.0)

# How much of a pose has come when it began `age` steps ago: at an even pace, with soft ends.
static func come(age: float, span: float, soft: float) -> float:
	var out := 0.0
	for k in 4:
		var x := maxf(age - (span if k & 1 else 0.0) - (soft if k & 2 else 0.0), 0.0)
		out += x * x * (.5 if k == 0 or k == 3 else -.5)
	return clampf(out / (span * soft), 0.0, 1.0)

# What is seen of the last poses. One comes as evenly as the next, so that he never stops between
# two of them, and he turns through all the angles between the ways they face.
func advance(m: Man, p: int, mirror: bool, step: float) -> void:
	var gone := step - m.time
	var more := 0.0
	if stand.has(p):
		more = stand[p][1]
		p = stand[p][0]
	if p >= habits.first and not is_nan(m.facing):
		more = m.facing
	var faces := facings[p] + more
	if m.time < 0 or gone < 0 or gone > 20 or mirror != m.mirror:
		m.who = PackedInt32Array([p, p, p, p, p, p])
		m.share = PackedFloat32Array([1, 0, 0, 0, 0, 0])
		m.since = PackedFloat32Array([step - 60, step - 90, step - 90, step - 90, step - 90, step - 90])
		m.ways.fill(faces if not is_nan(faces) else 0.0)
		m.more.fill(more)
		m.yaw = m.ways[0]
		m.yawing = 0.0
		m.heads[0] = p * PARTS * 16
		m.count = 1
		if m.time < 0 or gone < 0 or gone > 20:
			m.follow = -1.0
			m.arms = -1.0
			m.shot = 0.0
			m.free = -1.0
			m.still = 0
			m.swivel = [NAN, NAN]
			m.gripped = [Vector3.INF, Vector3.INF]
			m.shaft = Vector3.INF
		m.mirror = mirror
		m.time = step
		settle(m)
		return
	if p != m.who[0] or absf(more - m.more[0]) > .001:      # m.more has half the digits
		# Some moves have a pose for every step: one that hardly shows yet gives its place, so that
		# none is forgotten while it is still seen.
		if step - m.since[0] >= (1.7 if m.act == NONE else .9):
			for k in range(KEPT - 1, 0, -1):
				m.who[k] = m.who[k - 1]
				m.since[k] = m.since[k - 1]
				m.ways[k] = m.ways[k - 1]
				m.more[k] = m.more[k - 1]
			m.since[0] = step
		m.who[0] = p
		m.more[0] = more
		m.ways[0] = m.ways[1] if is_nan(faces) else m.ways[1] + wrapf(faces - m.ways[1], -PI, PI)
	# Skating flows; a shot, a hit or a save is quicker.
	var frame := int(table[p * 4 + 3])
	var span := EVEN if frame < 96 or (frame >= 144 and frame < 184) else 3.5
	var pushed := m.act == NONE and stance.pushes(p)
	if pushed:
		span = PUSHED
	if m.act != NONE and m.act != PASS:
		span = 2.2
	elif goalie.has(p):
		span = goalie.men[m.slot].span
	elif draw.waited >= 0 and (draw.has(p) or stance.at(stance.OVER, stance.EVEN, 0) == p):
		span = 13.0     # going down for the draw he takes his time
	m.span = move_toward(m.span, span, gone * .5)
	m.soft = move_toward(m.soft, (FIRM if pushed else SOFT) if m.act == NONE else 1.5, gone * .5)
	# He turns like a body with weight: quick to begin, no jerk at the end.
	var quick := (.95 if m.astern else .5) if m.act == NONE or m.act == PASS else 1.1
	var past := m.yaw - m.ways[0]
	var kick := (m.yawing + past * quick) * gone
	var fade := exp(-quick * gone)
	m.yawing = (m.yawing - kick * quick) * fade
	m.yaw = m.ways[0] + (past + kick) * fade
	var left := 1.0
	m.count = 1
	for k in KEPT:
		var part := minf(come(step - m.since[k], m.span, m.soft), left) if k < KEPT - 1 else left
		if left - part < .004:
			part = left
		m.share[k] = part
		left -= part
		m.heads[k] = m.who[k] * PARTS * 16
		if part > 0:
			m.count = k + 1
	settle(m)

func settle(m: Man) -> void:
	var way := m.yaw
	var down := 0.0
	for k in m.count:
		if is_nan(facings[m.who[k]]):
			down += m.share[k]
	way += m.veer
	for k in KEPT:
		var by := 0.0
		if k < m.count and not is_nan(facings[m.who[k]]):
			by = wrapf(way - m.ways[k] + m.more[k], -PI, PI) * (1.0 - down)
		m.spins[k] = Basis(UP, -by) if absf(by) > .002 else Basis()
		if k < m.count:
			var all: Basis = m.tilted * m.spins[k]
			m.turns[k] = Basis(all.x * m.share[k], all.y * m.share[k], all.z * m.share[k])

func dress(game, stage, scene: Scene, j: int, m: Man, flip: bool, ink: ShaderMaterial) -> void:
	var side := int(j >= 6)
	var pack = game.hd
	if m.kit.is_empty() or m.kit[0] != stage.palette or m.kit[1] != pack.worn[side] or m.kit[2] != pack.identities[side] or m.kit[3] != pack.jerseys[side]:
		m.kit = [stage.palette, pack.worn[side], pack.identities[side], pack.jerseys[side]]
		stage.binder.colors(ink, stage.palette, side, pack.worn[side], pack.identities[side], pack.jerseys[side] == 1)
	var badge = game.badges[j]
	if m.badge != badge.last_value:
		m.badge = badge.last_value
		ink.set_shader_parameter("shirt_number", scene.entities[j].number)
		if not badge.last_patch.is_empty():
			ink.set_shader_parameter("digits", badge.last_patch[2])
	if m.flipped != int(flip):
		m.flipped = int(flip)
		ink.set_shader_parameter("mirrored", flip)

# Who he is: what he wears and how big he is go by it.
func meet(game, scene: Scene, j: int, m: Man, ink: ShaderMaterial) -> void:
	var called := name_of(game, scene, j)
	var side: int = Scene.team_of(j)
	var team = game.sim.teams[side].info if side >= 0 and side < game.sim.teams.size() else null
	var who: String = "%d %d %s" % [team.roster_set, team.source, called] if team != null else called
	if m.named == who:
		return
	m.named = who
	m.visor = wears_visor(called, team)
	m.single = .8
	m.swing = 1.0
	m.wide = 0.0
	ink.set_shader_parameter("visor", m.visor)
	Faces.wear(ink, called, team)
	if scene.entities[j].line_slot == 0:
		Masks.wear(ink, called, team)
	var player: Database.Player = null
	if team != null:
		var at: int = Scene.roster_of(scene.entities[j], game.sim.teams[side])
		player = team.player(at) if at >= 0 else null
	if player != null and not player.goalie:
		var ways := habits_of(called, player.position == "D", player.ratings[2])
		m.single = ways[0]
		m.swing = ways[1]
		m.wide = ways[2]
	var more := heft(player)
	m.size = (KEEPER if scene.entities[j].line_slot == 0 else SKATER) * (1.0 + TALLER * more)
	ink.set_shader_parameter("build", girth(more, scene.entities[j].line_slot == 0))

static func girth(more: float, keeper := false) -> float:
	return (PADDED if keeper else SLENDER) * (1.0 + BROADER * more)

# From -1 for the lightest to 1 for the heaviest. A 0 is a man whose weight nobody wrote down.
static func heft(player: Database.Player) -> float:
	if player == null:
		return 0.0
	var weight := player.ratings[8 if player.goalie else 3]
	return clampf((weight - MIDDLING) / 6.0, -1.0, 1.0) if weight > 0 else 0.0

# A replay knows only his number and his place: he is the same man there.
static func name_of(game, scene: Scene, j: int) -> String:
	var number: int = scene.entities[j].number
	var side: int = Scene.team_of(j)
	if side >= 0 and side < game.sim.teams.size():
		var team = game.sim.teams[side]
		var at: int = Scene.roster_of(scene.entities[j], team)
		if at >= 0 and at < team.last_names.size() and team.last_names[at] != "":
			return "%s %s" % [team.first_names[at], team.last_names[at]]
	return "%d %d" % [side, number]

# How he carries his stick without the puck. A defender has both hands on it half of the time, a small swing
# and the stick before him; a forward skates with one hand and swings his arm, the faster the more. The name
# makes every man a little different, and always the same.
static func habits_of(called: String, defends: bool, quick: int) -> Array:
	var own := called.to_lower().md5_buffer()
	var fast := clampf((quick - 7) / 6.0, -1.0, 1.0)
	return [clampf((.50 if defends else .82) + .10 * fast + (own[1] / 255.0 - .5) * .30, .3, .97),
		(.78 if defends else 1.0) + .10 * fast + (own[2] / 255.0 - .5) * .24,
		(-.06 if defends else .06) + (own[3] / 255.0 - .5) * .24]

# Seven men of ten do, but nobody whose own face it would cover. It goes by the name, so nobody changes it between shifts, periods or matches.
static func wears_visor(called: String, team = null) -> bool:
	return not Faces.has(called, team) and called.to_lower().md5_buffer()[0] < 179

static func toward(a: float, b: float, gone: float, lag: float) -> float:
	return b + (a - b) * exp(-gone / lag)

func arrange(game, stage, scene: Scene, j: int, m: Man, src: Sprite2D, step: float) -> void:
	var gone := maxf(step - m.time, 0.0)
	var p := m.who[0]
	var kind := int(table[p * 4 + 2])
	var actor = scene.entities[j]
	var puck: Sprite2D = game.sprites[14]
	var lead: Vector2 = stage.lead(j)
	var at := src.position + lead
	# The puck from his skates, y up, as if he were not mirrored.
	var centre: Vector2 = stage.puck_centre if puck.visible else puck.position
	var disc := m.own(centre - at)
	var frame := int(table[p * 4 + 3])
	var down := frame >= 272 and frame < 344
	var held := kind & 23 == 3
	var want := 1.0 if (held or m.act != NONE) and not down else 0.0
	m.arms = want if m.arms < 0 else toward(m.arms, want, gone, 1.6 if want > 0 else 2.6)

	var sway := Vector3.ZERO
	# A man who stands breathes and shifts his weight.
	var speed := at.distance_to(m.spot) / maxf(gone, .001) if gone > 0 else (0.0 if m.still > 0 else 1.0)
	if gone > 0:
		m.spot = at
		m.still = minf(m.still + gone, 60.0) if speed < .12 else maxf(m.still - gone * 6, 0.0)
	var calm := smoothstep(6.0, 40.0, m.still) if not down else 0.0
	var beat := step * .072 + j * 2.4
	if calm > 0:
		sway = (Vector3(sin(beat * .41) * .34, sin(beat) * .17, 0) + UP * .06 * sin(beat * 1.7)) * calm
	# He looks at the puck, as far as a neck turns.
	var ahead := mix_col(m, HEAD, 2)
	var watch := 0.0
	if puck.visible and not down and kind & 8 == 0 and scene.carrier != j:
		var face := Vector2(ahead.x, -ahead.z * .85)
		var way := Vector2(disc.x, disc.y - 6.0)
		if way.length() > 6 and face.length() > .2:
			var angle := face.angle_to(way)
			watch = clampf(angle, -1.0, 1.0) * .62 * smoothstep(PI, 2.0, absf(angle))
	m.turn = watch if m.follow < 0 else toward(m.turn, watch, gone, 7.0)
	var base := j * ROW * 4
	poses_row(m, base)
	now[base + 8] = 1.0 if m.mirror else 0.0
	now[base + 9] = m.arms
	now[base + 10] = m.turn
	now[base + 11] = .16 if scene.carrier == j else 0.0
	if m.draw > 0:
		sway += draw.sway(m, j, step)
	# The puck straight before him, on his way down the screen.
	var before := 0.0
	if scene.carrier == j and m.act == NONE:
		before = smoothstep(.80, .95, -cos(m.yaw + m.veer)) * smoothstep(8.0, 11.0, -disc.y) * smoothstep(9.0, 6.0, absf(disc.x))
	m.over = toward(m.over, before, gone, 3.0)
	sway -= (AWAY * 1.0 + UP * .4 + Vector3(.7, 0, 0)) * m.over
	if m.part > 0:
		var more: Array = habits.sway(m, step)
		sway += more[0]
		now[base + 10] = clampf(m.turn * (1.0 - .5 * m.part) + more[1], -1.0, 1.0)
		now[base + 11] += more[2]
	now[base + 12] = sway.x
	now[base + 13] = sway.y
	now[base + 14] = sway.z
	now[base + 15] = .012 * sin(beat) * calm
	if kind >> 4 == 1:
		if goalie.has(p):
			var nods: Vector2 = goalie.head(m, j, step)
			now[base + 10] = clampf(m.turn + nods.x, -1.1, 1.1)
			now[base + 11] += nods.y
			now[base + 9] = 1.0
			goalie.draw(self, scene, j, m, base + 16, sway, step)
		m.follow = 0.0
	elif m.arms > .002:
		reach(game, stage, scene, j, m, disc, sway, gone, calm, beat, base + 16, step)
	elif m.follow < 0:
		m.follow = 0.0
	if m.arms <= .002:
		m.gripped = [Vector3.INF, Vector3.INF]
		m.shaft = Vector3.INF
	shadows(stage, j, m, src)

# His poses, their turns and his lean, for the shader.
func poses_row(m: Man, base: int) -> void:
	for k in 4:
		now[base + k] = m.who[k]
		now[base + 4 + k] = m.share[k]
	for k in 4:
		var spin: Basis = m.spins[k]
		# Cosine and sine about UP: what is left of the x axis, and how far it went away.
		now[base + 144 + k * 2] = spin.x.x
		now[base + 145 + k * 2] = -spin.x.dot(AWAY)
	# How much of him stands up straight: his front gets the light the ice throws back.
	var tall := 0.0
	for k in m.count:
		if m.who[k] >= habits.first and not stance.has(m.who[k]) and not shots.has(m.who[k]) and not goalie.has(m.who[k]) and not fall.has(m.who[k]) and not checks.has(m.who[k]):
			tall += m.share[k]
	now[base + 164] = tall
	for k in 2:
		var spin: Basis = m.spins[4 + k]
		now[base + 156 + k] = m.who[4 + k]
		now[base + 158 + k] = m.share[4 + k]
		now[base + 160 + k * 2] = spin.x.x
		now[base + 161 + k * 2] = -spin.x.dot(AWAY)
	now[base + 152] = m.tilt.x
	now[base + 153] = m.tilt.y
	now[base + 154] = m.tilt.z
	now[base + 155] = m.tilt.w

static func veil(man: Array) -> void:
	for cast in man[3]:
		cast.visible = false

# A shot or a pass. The match tells which one and how far it is; here it gets a wind up as long as
# the match's own, one swing that meets the puck in the step it leaves, and an end that goes where
# the puck went. Returns his pose for it.
func swing(game, scene: Scene, j: int, m: Man, src: Sprite2D, p: int, step: float) -> int:
	var actor = scene.entities[j]
	var cel := int(actor.frame)
	var gone := clampf(step - m.time, 0.0, 20.0) if m.time >= 0 else 20.0
	var fresh := m.time < 0 or step < m.time or step - m.time > 20
	var has: bool = scene.carrier == j
	var had := m.had and not fresh
	m.had = has
	if actor is Entity and actor.line_slot != 0 and (cel < 96 or cel >= 144) and SWINGS.has(actor.anim):
		# Begun, though the match shows the frame before for up to five steps more. The puck of a
		# pass is gone by then.
		var way: int = (actor.heading >> 16) & 7
		cel = 99 + ((8 - way) & 7 if src.flip_h else way) * 6
	if cel < 96 or cel >= 144 or actor.line_slot == 0:
		m.act = NONE
		return p
	var told := []
	if actor is Entity:
		if SWINGS.has(actor.anim):
			told = live_clock(actor)
	else:
		told = taped_clock(game.sim.replay, j)
	if told.is_empty():
		# The match has done with it and still shows its last frame.
		if m.act == NONE or fresh:
			m.act = NONE
			return p
		told = [m.act, m.ruled, 9.0]
	var heading := (cel - 96) / 6
	var flip := src.flip_h
	var begins: bool = fresh or m.act == NONE or m.act != told[0] or m.ruled != told[1] or told[2] < m.clock - 5.0
	m.act = told[0]
	m.did = m.act
	m.ruled = told[1]
	if begins:
		m.from_left = m.ruled
	# The puck from his skates, y up, as if he were not mirrored.
	var disc: Vector2 = m.own(game.sprites[14].position - src.position, flip)
	var puck = scene.entities[14]
	var on_rink := Vector2(puck.xi, puck.yi)
	var dot := Vector2(Tables.frame_offset(cel, false))
	if m.act == TIMER:
		dot = Vector2(Tables.onetimer_offsets[heading][0], Tables.onetimer_offsets[heading][1])
	dot = m.own(Vector2(dot.x, -dot.y), false)
	var away := disc.distance_to(dot)
	if begins:
		m.from_hand = m.gripped[1]
		m.from_shaft = m.shaft
		m.clock = told[2]
		m.fired = -1.0
		m.high = 0.0
		m.turned = 5.0
		m.lift = .5
		m.hard = .7
		m.near = 99.0
		m.spot_hit = dot
		m.to = Vector2(sin(heading * PI / 4), cos(heading * PI / 4))
		# The match calls it a backhand by the angle between his way and the net alone, even with
		# the puck in front of him or on his good side. What is seen follows the puck: a backhand
		# when it lies on that side of him, else a forehand. How hard and where it goes stays the
		# match's.
		if m.act != PASS:
			to_net(game, j, m, actor, flip)
		if m.act != PASS and has:
			m.from_left = dot.dot(Vector2(-m.to.y, m.to.x)) > -4.0       # the puck will be there for the shot
	# The puck leaves in the match's own step for it. Poked away before that, the swing misses.
	if has:
		m.spot_hit = disc
		m.fired = -1.0
	elif m.fired < 0 and scene.carrier < 0 and (m.act == PASS or told[2] >= 7.0 and (had or m.act == TIMER and not actor is Entity) \
			or actor is Entity and game.sim.shot_in_flight and game.sim.last_shooter == j):
		m.fired = step
		m.left_at = on_rink
		if actor is Entity:
			var speed := Vector2(puck.vx, puck.vy)
			# It has gone one step already.
			var gone_by := speed / 4096.0 / m.size * Vector2(-1.0 if flip else 1.0, 1.0)
			if (disc - gone_by).length() < 34:
				m.spot_hit = (disc - gone_by).limit_length(25)
			if speed.length() > 1000:
				m.to = speed.normalized() * Vector2(-1.0 if flip else 1.0, 1.0)
				m.hard = clampf(speed.length() / 4096.0 / 4.5, .3, 1.0)
				m.lift = clampf(puck.vz / speed.length() / .22, 0.0, 1.0)
		elif m.act == TIMER and away < 16:
			m.spot_hit = disc
	var goal: float = told[2]
	if m.fired < 0 or step - m.fired > 12 or scene.carrier >= 0:
		if m.act != PASS and m.fired < 0:
			to_net(game, j, m, actor, flip)
	elif not actor is Entity:
		# Where it really goes, how fast and how steeply: the end of the swing follows it. A
		# replay has no speeds, only places.
		var run := on_rink - m.left_at
		if flip:
			run.x = -run.x
		if run.length() > 4:
			m.to = m.to.slerp(run.normalized(), .6).normalized()
			m.hard = clampf(run.length() / (step - m.fired) / 4.5, .3, 1.0)
			m.lift = maxf(m.lift if step - m.fired > 4 else 0.0, clampf(puck.zi / run.length() / .22, 0.0, 1.0))
	if m.act == TIMER and m.fired < 0:
		# The pass comes: the stick starts down in time to meet it, not before.
		var pace := (m.near - away) / maxf(gone, .5)
		if pace > .5 and m.near < 90:
			goal = maxf(minf(goal, 6.6), minf(7.0 - maxf(away - 9.0, 0.0) / pace * .5, 6.6))
			m.spot_hit = m.spot_hit.lerp(disc if away < 14 else dot, .5)
		m.near = away
	# The puck has left: the blade is there now, whatever the frame. Not before it, either.
	if m.fired >= 0:
		goal = 7.0 + (step - m.fired) * .2
		if m.fired == step and m.act != PASS:
			m.shot = maxf(m.shot, .8)
	elif has:
		goal = minf(goal, 7.0)
	if m.act != PASS and m.clock < 4.6 and goal >= 4.6:
		# Let go early, the match goes straight to the end of the shot. So does the stick, from
		# as high as it got.
		m.turned = clampf(goal, 5.0, 6.2)
		m.clock = maxf(m.clock, minf(goal, 6.6 if m.high > .5 else 7.0))
	if m.fired == step:
		m.clock = 7.0
	m.clock = move_toward(m.clock, goal, gone * (1.3 if goal > m.clock else .5))
	if m.act != PASS and m.clock < 4.6:
		# As high as the match's clock says, but no faster than two arms lift it.
		var up := smoothstep(0.0, 3.2, m.clock)
		m.high = up if fresh else move_toward(m.high, up, gone * RAISES)
	# A pass is a skater's own stance: stance.gd.
	return p if m.act == PASS else shots.pose(m)

func to_net(game, j: int, m: Man, actor, flip: bool) -> void:
	var man: Entity = game.sim.entities[j]
	var net := Vector2(-actor.xi, (240 if man.flags & Entity.F_ATTACK_UP else -240) - actor.yi)
	if flip:
		net.x = -net.x
	if net.length() > 8:
		m.to = net.normalized()

static func live_clock(e: Entity) -> Array:
	var kind: Array = SWINGS[e.anim]
	var i := e.anim_pos / 2
	var rest := clampf(e.anim_hold, 0, 24)
	return [kind[0], kind[1], clock_of(kind[0], i, rest, e.anim in FAKES)]

static func clock_of(act: int, i: int, rest: float, fake := false) -> float:
	var part := clampf((4.0 - rest) / 5.0, 0.0, 1.0)
	if act == PASS:
		return 7.0 + i + part
	if act == TIMER:
		if fake and i > 0:
			return 1.5
		return minf(4.2, 2.0 + (24.0 - rest) * .25) if i == 0 else 5.0 + i + part
	if fake and i > 3:
		return 5.5 - i
	return i + part

# A replay has the frames alone: the run of them around this one tells which swing it is.
static func taped_clock(tape: Replay, j: int) -> Array:
	var end: int = Replay.SIZE / Replay.FRAME if tape.wrapped else tape.write / Replay.FRAME
	var here: int = tape.read / Replay.FRAME
	var stop: int = tape.write / Replay.FRAME      # the seam between the newest and the oldest
	var parts := []         # [frame, how many records] of the run
	var at := here
	var heading := -1
	for n in 80:
		var f := (tape.buf.decode_u32(at * Replay.FRAME + j * 4) >> 20) & 0x7ff
		if f < 96 or f >= 144 or (heading >= 0 and (f - 96) / 6 != heading):
			break
		if not parts.is_empty() and anew(f, parts[0][0]):
			break
		heading = (f - 96) / 6
		if parts.is_empty() or parts[0][0] != f:
			parts.push_front([f, 0])
		parts[0][1] += 1
		if at == stop or (at == 0 and not tape.wrapped):
			break
		at = posmod(at - 1, end)
	if parts.is_empty():
		return []
	var now_in := parts.size() - 1
	var records: int = parts[now_in][1]
	at = here
	for n in 40:
		at += 1
		if at >= end:
			if not tape.wrapped:
				break
			at = 0
		if at == stop:
			break
		var f := (tape.buf.decode_u32(at * Replay.FRAME + j * 4) >> 20) & 0x7ff
		if f < 96 or f >= 144 or (f - 96) / 6 != heading or anew(parts[-1][0], f):
			break
		if parts[-1][0] != f:
			parts.append([f, 0])
	var run := []
	for part in parts:
		run.append((part[0] - 96) % 6)
	return run_clock(run, now_in, records * 2 - 1)

# From the end of one swing straight to the beginning of the next.
static func anew(from: int, to: int) -> bool:
	return (to - 96) % 6 == 3 and absi(to - from) > 1

static func run_clock(run: Array, i: int, steps: float) -> Array:
	var rest := 4.0 - steps
	if run.size() < 2:
		return []
	var up: bool = run[1] > run[0]
	if run[0] == 1 or run[0] == 0:
		return [TIMER, true, clock_of(TIMER, i, 24.0 - steps if i == 0 else rest)]
	if run[0] == 5:
		return [TIMER, false, clock_of(TIMER, i, 24.0 - steps if i == 0 else rest)]
	if run[0] == 4 or run[0] == 2:
		# Let go at once: only the end of the shot.
		return [SLAP, run[0] == 4, 7.0 + i + clampf(steps / 5.0, 0, 1)]
	var bends := -1
	for k in range(1, run.size()):
		if (run[k] > run[k - 1]) != up:
			bends = k - 1
			break
	if bends < 0 and (run[-1] == 5 or run[-1] == 1 and run.size() == 3):
		return [PASS, up, clock_of(PASS, i, rest)]
	# The wind up goes away from the side the swing ends on.
	if bends < 0 or i < bends:
		return [SLAP, not up, i + clampf(steps / 5.0, 0, 1)]
	if i == bends:
		return [SLAP, not up, minf(bends + steps / 5.0, 4.4 if up else 3.9)]
	# After it, count from the end of the wind up: the middle frame is the puck.
	return [SLAP, not up, 6.0 + (3 - run[i] if up else run[i] - 3) + clampf(steps / 5.0, 0, 1)]

# The end of the stick, its line down to the heel, the toe of the blade for m.clock and how long the
# stick is: on the puck it goes from the hand to the puck, whatever the places of the match make of that.
func swung(m: Man, shoulder: Vector3, other: Vector3, feet: float) -> Array:
	if m.did != PASS:
		return shots.stick(m, shoulder, other, feet, self)
	var chest := (shoulder + other) * .5
	var along := Vector3(m.to.x, m.to.y, -1.642 * m.to.y).normalized()
	# From his chest over the puck. A left-handed man has the target on his right.
	var out := UP.cross(along) * (1.0 if m.from_left else -1.0)
	var side := (shoulder - other).slide(UP).normalized()
	var spot := Vector3(m.spot_hit.x, m.spot_hit.y, (feet - m.spot_hit.y) * 1.642) - along * 1.6
	# The match lets the puck go at once, so nothing can come before it. The blade is by the puck already: from
	# there it sweeps after it, low and long, the hands following, and stays a moment where the puck went.
	var t := maxf(m.clock - 7.0, 0.0)
	var goes := smoothstep(0.0, SWEEPS, t)
	var ends := smoothstep(SWEEPS * .55, SWEEPS * 2.2, t)
	var fist := held_by(shoulder, in_front(shoulder + side * 1.6 + out * 3.4 - UP * 7.0, 1.4))
	var line := spot - (spot - fist).slide(UP).normalized() * BLADE_LONG * .5 - fist
	var long := clampf(line.length(), 18.0, 27.0)
	line = line.normalized()
	if m.from_hand != Vector3.INF and m.from_shaft != Vector3.INF:
		var turned := own_way(m)
		fist = (shoulder + turned * m.from_hand).lerp(fist, goes)
		line = (turned * m.from_shaft).normalized().slerp(line, goes * .7).normalized()
	var chest_way := chest_at.slide(UP).normalized()
	for part in 2:
		# Through the puck along the ice, then up a little after it.
		var after := along * (.62 if part == 0 else .86) + out * (.50 if part == 0 else .16)
		# The stick goes round before him, not through him.
		after += chest_way * maxf(.25 - after.dot(chest_way), 0.0)
		var rise := .60 if part == 0 else lerpf(.50, .26, m.hard) - .24 * m.lift
		var by := goes if part == 0 else ends * lerpf(.6, 1.0, m.hard)
		line = line.slerp(seen(after.normalized() * .8 - UP * rise, .8), by).normalized()
		fist = fist.lerp(held_by(shoulder, in_front(chest + out * (3.6 if part == 0 else 3.9) + along * (.6 if part == 0 else 2.6) - UP * (6.9 if part == 0 else 6.1), 1.4)), by)
	return [fist, line, lerpf(long, STICK, goes), 8.0]

# As he is turned: his right, up, and behind him.
static func own_way(m: Man) -> Basis:
	var way := m.yaw + m.veer
	var right := Vector3(cos(way), 0, 0) - AWAY * sin(way)
	return Basis(right, UP, right.cross(UP))

# A hand moves no faster than an arm does it: from where it was drawn last towards where it should be.
func travel(m: Man, s: int, shoulder: Vector3, palm: Vector3, gone: float, most: float) -> Vector3:
	var turned := own_way(m)
	var to := turned.inverse() * (palm - shoulder)
	if gone > 0 and gone <= 20 and m.gripped[s] != Vector3.INF:
		to = m.gripped[s] + (to - m.gripped[s] as Vector3).limit_length(most * gone)
		palm = shoulder + turned * to
	m.gripped[s] = to
	return palm

# What is left of the wind up on the way down.
static func drop(m: Man) -> float:
	return 1.0 if m.clock < m.turned else 1.0 - pow((m.clock - m.turned) / (7.0 - m.turned), 2)

static func ease_out(t: float) -> float:
	return 1.0 - pow(1.0 - clampf(t, 0, 1), 2)

static func held_by(shoulder: Vector3, fist: Vector3) -> Vector3:
	return shoulder + (fist - shoulder).limit_length(REACH)

# A stick towards the camera or away from it would shrink to a dot.
static func seen(line: Vector3, deep: float) -> Vector3:
	line.z *= deep
	return line.normalized()

# A bigger man stands on the same ice: his picture grows from there.
static func lifted(m: Man) -> Vector2:
	return Vector2(0, ICE * (m.size - 1.0))

# Boot shadows under the boots he is drawn with, and the long soft ones of all of him. A man who lies
# flat covers his own: only a thin edge of it shows beside him.
func shadows(stage, j: int, m: Man, src: Sprite2D) -> void:
	var lead: Vector2 = stage.lead(j if j != JUDGE else Entity.Slot.REFEREE)
	var pools = stage.baseline.pools[j]
	var stand := Vector2.ZERO
	for i in 2:
		var boot := mix_origin(m, SKATE + i)
		stand += m.shown(Vector2(boot.x, boot.y - 2.4)) * .5
	# How far he is up from the ice, by his head, or his skates if he goes over on it.
	var tall := maxf(mix_origin(m, HEAD).dot(UP), (mix_origin(m, SKATE) + mix_origin(m, SKATE_R)).dot(UP) * .5)
	var up := smoothstep(3.0, 13.0, tall)
	for k in 2:
		var cast: Sprite2D = men[j][3][k]
		var lay := Transform2D(Vector2(1, 0), Vector2(0, 1).lerp(-FALLS[k], up), Vector2.ZERO)
		lay.origin = src.position + lead + stand - lay * stand + FALLS[k] * 2.2 * (1.0 - up)
		cast.material.set_shader_parameter("up", up)
		cast.transform = lay * Transform2D(0, Vector2.ONE * m.size / scale, 0, lifted(m))
		cast.visible = true
	# The shadows of the match's own picture of a fall are not where he is.
	var seen := 1.0
	for k in m.count:
		if fall.covers(int(table[m.who[k] * 4 + 3])):
			seen -= m.share[k]
	seen = clampf(minf(seen, up), 0.0, 1.0)
	if seen < 1.0:
		for i in pools.size():
			pools[i].modulate.a = up if i == 1 or i == 2 else seen
			dimmed.append(pools[i])
		if j < 12:
			stage.game.badges[j].modulate.a = seen
			dimmed.append(stage.game.badges[j])
	if pools[0].visible and up < .6:
		# Nor does the ice show him upside down.
		laid[j] = src.position + lead
	elif pools[0].visible and (goalie.has(m.who[0]) or m.holds > 0):
		# A goalie, too, and a man in a check: their moves are not those of the old pictures.
		var under := mix_origin(m, PELVIS) * .5 + (mix_origin(m, SKATE) + mix_origin(m, SKATE_R)) * .25
		under -= UP * (under.dot(UP) - .4)
		saved.append([pools[0], pools[0].position])
		pools[0].position = pools[0].position.lerp(src.position + lead + m.shown(Vector2(under.x, under.y)), 1.0 if goalie.has(m.who[0]) else m.holds)
	for i in 2:
		var patch: Sprite2D = pools[i + 1]
		if not patch.visible:
			continue
		var foot := mix_origin(m, SKATE + i) + mix_col(m, SKATE + i, 1) * -3.1 + mix_col(m, SKATE + i, 2) * .5
		saved.append([patch, patch.position])
		patch.position = src.position + lead + m.shown(Vector2(foot.x, foot.y))

# Where the blade goes, a stick of one length to it, and the arms that hold it.
func reach(game, stage, scene: Scene, j: int, m: Man, disc: Vector2, sway: Vector3, gone: float, calm: float, beat: float, base: int, step: float) -> void:
	var p := m.who[0]
	var heel := mix_origin(m, BLADE)
	var along := mix_col(m, BLADE, 1) * BLADE_LONG
	var top := mix_origin(m, SHAFT) + sway
	# Where the ice is for his blade. Our own bodies all stand on it.
	var feet := ICE if p >= habits.first else minf(mix_origin(m, SKATE).y, mix_origin(m, SKATE_R).y) - 2.6
	var ahead := mix_col(m, HEAD, 2)
	var way := Vector2(ahead.x, -ahead.z * .75)
	way = way.normalized() if way.length() > .1 else Vector2.DOWN
	# On the ice, or up for a shot?
	var lift := .854 * (heel.y - feet) + .52 * heel.z
	var frame := int(table[p * 4 + 3])
	var low := 1.0 if frame < 96 or (frame >= 144 and frame < 184) else 1.0 - smoothstep(7.0, 12.0, lift)
	m.low = low if m.follow < 0 else toward(m.low, low, gone, 2.5)
	low = m.low
	var loose: Sprite2D = game.sprites[14]
	var want := 0.0
	var lag := 1.0
	var middle := Vector2(heel.x + along.x * .5, heel.y + along.y * .5)
	if draw.waited < 0 and scene.kind != Scene.REPLAY and (not loose.visible or game.sim.faceoff_pending) and m.still > 2 and scene.entities[j].line_slot == 4:
		# The two centers put their blades on the dot between them.
		var other: int = facing(scene, j)
		if other >= 0:
			var dot: Vector2 = (game.sprites[other].position - game.sprites[j].position) * .5
			if absf(dot.x) < 5 and absf(dot.y) < 13:
				want = 1.0
				lag = 3.0
				m.aim = m.own(dot) - Vector2(way.x * .4, 0)
	elif loose.visible:
		if scene.carrier == j:
			# As far as arms and a stick go: a goal or a correction can take the puck away at once.
			want = low * smoothstep(40.0, 30.0, disc.length())
			if want > 0:
				m.aim = disc
		elif scene.carrier < 0 and scene.entities[14].zi < 12:
			# A loose puck close by: he stretches for it.
			want = low * smoothstep(19.0, 9.0, middle.distance_to(disc)) * smoothstep(27.0, 20.0, disc.length())
			if want > 0:
				m.aim = disc
			lag = 2.2
		if scene.carrier >= 0 and scene.carrier != j:
			lag = 2.5
	m.follow = want if m.follow < 0 else toward(m.follow, want, gone, lag)
	var from := Vector2(heel.x, heel.y)
	# The old pictures have the stick on either side of him. Without the puck he carries it before him
	# or on the side he shoots from, where both hands hold it.
	var left_shoulder := mix_origin(m, UPPER)
	var right_shoulder := mix_origin(m, UPPER_R)
	var his_left := (left_shoulder - right_shoulder).slide(UP).normalized()
	var mid := (left_shoulder + right_shoulder) * .5
	var wrong := -(Vector3(from.x, from.y, (feet - from.y) * 1.642) - mid).dot(his_left) + 1.0
	if wrong > 0 and low > 0:
		var back := his_left * wrong * low
		from += Vector2(back.x, back.y)
	if calm > 0 and m.follow < .05:
		# Now and then a tap on the ice while he waits.
		var knock := fmod(beat * .5 + j * 1.7, 9.0)
		if knock < 1.0:
			from += Vector2(0, absf(sin(knock * TAU)) * 1.3 * calm)
	var lat := -his_left
	var front := UP.cross(lat)
	if front.dot(ahead) < 0:
		front = -front
	body_of(m, sway, left_shoulder, right_shoulder)
	var known := 0.0
	var there_top := Vector3.ZERO
	for k in m.count:
		if stance.has(m.who[k]) or habits.astern(m.who[k]):
			var i := m.heads[k] + SHAFT * 16
			known += m.share[k]
			there_top += m.turns[k] * (Vector3(lib[i + 3], lib[i + 7], lib[i + 11]) - FOOT) + FOOT * m.share[k]
	var below := hips_at - UP * (hips_at.y - feet + hips_at.z * .609) / 1.17         # on the ice under his hips
	if known < .99 and low > 0:
		# The pictures of a turn or a block have the blade between his skates. It lies where it does when he skates.
		var there := below + his_left * 11.7 + front * 10.0
		from = from.lerp(Vector2(there.x, there.y), (1.0 - known) * low)
	var on_ice := Vector3(from.x, from.y, lerpf(heel.z, (feet - from.y) * 1.642, low))
	# On the far side of him it reaches out from behind his body, to be seen.
	var hides := smoothstep(0.0, 4.0, below.z - on_ice.z) * low
	if hides > 0:
		var by := on_ice.x - below.x
		if absf(by) < 11.0:
			# To his left only when he faces straight away, else before him: never behind his back.
			on_ice.x += (11.0 * tanh((by + 6.0) * .5) - by) * hides
	var spot := Vector3(m.aim.x, m.aim.y, (feet - m.aim.y) * 1.642)
	# The hands never change places: the right one is on top for a man who shoots left, as all are
	# here, on his forehand, on his backhand and without the puck.
	var upper := 1
	var lower := 1 - upper
	var root := right_shoulder + sway
	var other_root := left_shoulder + sway
	var left := table[p * 4]
	var right := table[p * 4 + 1]
	# The top hand is before the hip on its own side, the other as far down as in his stance.
	var own: bool = stance.has(p) or habits.astern(p)
	var fist := root + lat * 2.4 + front * 3.6 - UP * 7.1
	if known > .01:
		fist = fist.lerp(there_top / known + sway, known)
	if own and m.act == NONE and m.follow < 1 and scene.carrier != j and calm < 1:
		# With both hands on it the stick goes with his strides: to the side he pushes from, and a little out.
		var stride := clampf((mix_origin(m, SKATE) - mix_origin(m, SKATE_R)).dot(front) * .14, -1.0, 1.0) * (1.0 - m.follow) * (1.0 - calm) * low
		fist += lat * .9 * stride + front * .8 * stride
		on_ice += (lat * 2.6 * stride + front * 1.4 * absf(stride)).slide(UP)
	if low < 1:
		fist += UP * clampf((top - fist).dot(UP), -1.0, 5.0) * (1.0 - low) * .7
	var hold := STICK * (left if stance.has(p) else .36)
	m.grip = hold / STICK if m.free < 0 else toward(m.grip, hold / STICK, gone, 2.5)
	hold = m.grip * STICK
	var found := settle_stick(m, fist, on_ice, spot, root, other_root, hold, low, left <= 0 and right <= 0 and m.follow < .5)
	if m.over > .001:
		var other_way := before_him(spot, root, other_root, lat, front)
		for k in 2:
			found[k] = found[k].lerp(other_way[k], m.over)
		found[2] = lerpf(found[2], other_way[2], m.over)
	if scene.carrier == j and m.follow > .001:
		# Hit or stopped, he may be left with the puck farther away than the stick is long: the top hand goes
		# out after it, as far as the arm does, and the other lets go when it has to.
		for n in 3:
			var gap := Vector2(found[1].x - found[0].x, found[1].y - found[0].y)
			var over := gap.length() - LONGEST
			if over <= 0:
				break
			var to: Vector3 = found[0] + Vector3(gap.x, gap.y, 0) * (over * m.follow / gap.length())
			found[0] = in_front(root + (to - root).limit_length(REACH), 1.6)
	# The puck may hop, a hand does not.
	var a: Vector3 = found[0]
	a = root + (a - root if m.free < 0 else m.hand + (a - root - m.hand) * (1.0 - exp(-gone / 1.7)))
	var near_by := (a - root).length()
	if near_by < 4.6:
		# On its way from one side to the other it goes round before him, not through the shoulder.
		a = root + (a - root + (chest_at - UP) * (4.6 - near_by)).normalized() * 4.6
	m.hand = a - root
	var b: Vector3 = found[1]
	hold = found[2]
	var long := a.distance_to(b)
	var axis := (b - a) / long
	if long > 26.0 or long < 16.0:
		long = clampf(long, 16.0, 26.0)
		var seen_long := Vector2(b.x - a.x, b.y - a.y).length()
		if seen_long < long:
			# The blade stays where it is seen, at the puck. Only its depth gives.
			b.z = a.z + (1.0 if b.z >= a.z else -1.0) * sqrt(long * long - seen_long * seen_long)
			axis = (b - a) / long
		else:
			b = a + axis * long
	var toe := blade_way(axis, low)
	m.shot = toward(m.shot, 1.0 if m.act != NONE else 0.0, gone, 1.8 if m.act != NONE else 3.0)
	if m.shot > .01:
		var w := smoothstep(0.0, 1.0, m.shot)
		var pose := swung(m, root, other_root, feet)
		a = a.lerp(pose[0], w)
		axis = axis.lerp(pose[1], w).normalized()
		long = lerpf(long, pose[2], w)
		hold = lerpf(hold, pose[3], w)
		b = a + axis * long
		toe = blade_way(axis, 1.0 - smoothstep(.4, 2.5, (b - FOOT).dot(UP) + 1.0))
	var grip := maxf(left, right)
	var share := 0.0        # of his gesture
	if m.part > 0 and habits.hands(game, self, scene, j, m, step, root, other_root, lat, front):
		share = smoothstep(0.0, 1.0, m.part)
		var up := habits.rap(m, step)
		if up > 0:
			axis = (axis + UP * up).normalized()
			b = a + axis * long
		if habits.own_stick:
			a = a.lerp(habits.a, share)
			axis = (axis + (Vector3(.03, .02, .05) if axis.dot(habits.axis) < -.95 else Vector3.ZERO)).normalized().slerp(habits.axis, share).normalized()
			if m.play in [habits.ONEHAND, habits.COAST]:
				axis = habits.on_ice(a, axis)       # from side to side it stays on the ice
			long = lerpf(long, STICK, share)
			b = a + axis * long
			toe = blade_way(axis, 1.0 - smoothstep(.4, 2.5, (b - FOOT).dot(UP) + 1.0))
	var met := []
	# Hit, he plays on for as long as the puck is his.
	m.keeps = toward(m.keeps, m.follow if scene.carrier == j else 0.0, gone, 2.5)
	var meets := smoothstep(0.0, 1.0, m.holds) * (1.0 - smoothstep(0.0, 1.0, m.keeps))
	if meets > 0:
		met = checks.hands(self, m, root, other_root, lat, front, step)
		a = a.lerp(met[0], meets)
		axis = axis.slerp(met[1], meets).normalized() if axis.dot(met[1]) > -.98 else (axis + front * .3).normalized()
		long = lerpf(long, STICK, meets)
		hold = lerpf(hold, STICK * float(met[4]), meets)
		b = a + axis * long
		toe = blade_way(axis, 1.0 - smoothstep(.4, 2.5, (b - FOOT).dot(UP) + 1.0))
		if meets > .5:
			grip = .4 if met[3] else 0.0
	var drawn := smoothstep(0.0, 1.0, m.draw)
	if drawn > 0:
		draw.hold(m, game.sprites[j].position + stage.lead(j), feet, root, other_root, lat, front, step, gone)
		a = a.lerp(draw.top, drawn)
		b = b.lerp(draw.heel, drawn)
		long = maxf(a.distance_to(b), 1.0)
		axis = (b - a) / long
		toe = blade_way(axis, 1.0)
	var free_way: bool = m.free < 0 or m.shaft == Vector3.INF
	var a_to := travel(m, upper, root, a, 0.0 if free_way else gone, HANDS + 1.6 * maxf(m.shot, meets * .6))
	if a_to != a:
		# The blade stays where it is, unless it flies.
		var flies := smoothstep(.2, .8, maxf(m.shot, meets))
		b = b.lerp(a_to + axis * long, flies)
		a = a_to
		long = clampf(a.distance_to(b), 12.0, 30.0)
		axis = (b - a).normalized()
		b = a + axis * long
	var turned := own_way(m)
	var pointed := (turned.inverse() * axis).normalized()
	if not free_way and maxf(m.shot, meets) > .1 and drawn <= 0:
		var angle: float = m.shaft.angle_to(pointed)
		if angle > SWISH * gone and angle < 3.1:
			pointed = m.shaft.slerp(pointed, SWISH * gone / angle).normalized()
			axis = (turned * pointed).normalized()
			b = a + axis * long
			toe = blade_way(axis, 1.0 - smoothstep(.4, 2.5, (b - FOOT).dot(UP) + 1.0))
	m.shaft = pointed
	m.tip = Vector2(b.x, b.y) + Vector2(toe.x, toe.y) * BLADE_LONG * .5
	if m.mirror:
		m.tip.x = 1.0 - m.tip.x
	put(base + 6 * 16, axis.cross(Vector3(.3, .2, 1)).normalized(), axis * long / 24.28, Vector3.ZERO, a, Vector3.ZERO, true)
	# The blade stands on its edge and curves to his forehand.
	var rise := rise_of(toe, axis)
	put(base + 7 * 16, rise, toe, rise.cross(toe), b, Vector3.ZERO, false)
	# The lower hand: out of its arm's reach it comes up the shaft, and then lets go.
	while hold > 5.4 and (a + axis * hold).distance_to(other_root) > REACH + SHRUG:
		hold -= .3
	if scene.carrier == j and meets < .5:
		grip = maxf(grip, .4)
	var lost := (grip <= 0 and m.shot < .3) or (a + axis * hold).distance_to(other_root) > REACH + SHRUG + .8
	if not lost:
		var on := a + axis * hold - other_root
		other_root += on.normalized() * clampf(on.length() - REACH + .2, 0.0, SHRUG)
	m.free = (1.0 if lost else 0.0) if m.free < 0 else toward(m.free, 1.0 if lost else 0.0, gone, 2.5)
	for s in 2:
		var shoulder := root if s == upper else other_root
		var out := lat if s == upper else -lat
		var palm := a - axis * .7
		if s == lower:
			var idle := shoulder - UP * 5.4 + front * 3.4 + out * 1.3 if own else mix_origin(m, HAND + s) + sway if grip <= 0 and m.shot < .3 else shoulder - UP * 6.8 + front * 3.4 + out * 1.4
			palm = (a + axis * hold).lerp(idle, smoothstep(.1, .9, m.free))
		var holds: bool = s == upper or m.free < .5
		if share > 0 and habits.grips[s] > -1.5:
			var on: float = habits.grips[s]
			var there: Vector3 = a + axis * STICK * on if on >= 0 and habits.own_stick else habits.palms[s]
			if s == lower or habits.own_stick:
				palm = palm.lerp(shoulder + (there - shoulder).limit_length(REACH + .3), share)
				if share > .5:
					holds = on >= 0
		if meets > 0 and s == lower and not met[3]:
			palm = palm.lerp(shoulder + (met[2] - shoulder).limit_length(REACH + .3), meets)
			holds = holds and meets < .5
		if drawn > 0:
			var on: Vector3 = a + axis * long * draw.grips[int(s == upper)]
			palm = palm.lerp(shoulder + (on - shoulder).limit_length(REACH + .3), drawn)
			holds = holds or drawn > .5
		if s == lower:
			palm = travel(m, s, shoulder, palm, 0.0 if free_way else gone, HANDS + 1.2 + 1.4 * m.shot)
		# Elbows out, down and back.
		var bend := shoulder + (out * .9 - UP * .45 - front * .75 if s == upper else out * .8 - UP * .5 - front * .35)
		if m.shot > .5:
			bend = shoulder + out * .8 - UP * .5 - chest_at * .5
		arm(base, s, shoulder, bend, palm, axis, s == upper, holds, out, m, gone)

# What points up of a blade that lies on the ice, away from the shaft's end.
static func rise_of(toe: Vector3, axis: Vector3) -> Vector3:
	var rise := (UP - toe * UP.dot(toe)).normalized()
	return -rise if rise.dot(axis) > 0 else rise

func facing(scene: Scene, j: int) -> int:
	for k in range(6 if j < 6 else 0, 12 if j < 6 else 6):
		if scene.entities[k].line_slot == 4 and scene.entities[k].frame >= 0:
			return k
	return -1

# Where his body is, for hands that must stay in front of it.
var hips_at := Vector3.ZERO
var back_at := Vector3.UP
var wide_at := Vector3.LEFT
var chest_at := Vector3.FORWARD
var thighs := [Vector3.ZERO, Vector3.ZERO, Vector3.ZERO, Vector3.ZERO]      # hip and knee, left and right

func body_of(m: Man, sway: Vector3, left: Vector3, right: Vector3) -> void:
	hips_at = mix_origin(m, PELVIS)
	back_at = ((left + right) * .5 + sway - hips_at).normalized()
	wide_at = (left - right).slide(back_at).normalized()
	chest_at = wide_at.cross(back_at)
	for s in 2:
		thighs[s * 2] = mix_origin(m, THIGH + s)
		thighs[s * 2 + 1] = mix_origin(m, SHIN + s)

# p, moved in front of the body with that much to spare.
func in_front(p: Vector3, room: float) -> Vector3:
	var off := p - hips_at
	var up := off.dot(back_at)
	if up < -2.7 or up > 8.1:
		return p
	var x := off.dot(wide_at) / (4.4 + room)
	if absf(x) >= 1.0:
		return p
	return p + chest_at * maxf((3.2 + room) * sqrt(1.0 - x * x) - off.dot(chest_at), 0.0)

# The top hand and the heel of the blade: a stick of one length, both arms reach it, and hands and shaft
# stay in front of his body and his knees. The blade has the puck on its forehand side.
func settle_stick(m: Man, fist: Vector3, free: Vector3, spot: Vector3, root: Vector3, other: Vector3, hold: float, low: float, one: bool) -> Array:
	var a := fist
	var b := free
	for n in 6:
		if m.follow > .001:
			var lies := (spot - a).slide(UP).normalized()
			b = free.lerp(spot - lies.cross(UP) * 1.9 - lies * BLADE_LONG * .5, m.follow)
		var line := b - a
		var far := line.length()
		line /= far
		# Too close, the hand goes out to its side and hardly up: a stick a little short for the camera is
		# not seen, a hand at the chin is.
		var off := line * clampf(STICK - far, -3.0, 3.0) * (1.0 if n < 4 else .5)
		if far < STICK:
			off = line * clampf(21.0 - far, 0.0, 3.0) * (1.0 if n < 4 else .5)
			off += wide_at * off.length() * .5 - UP * off.dot(UP) * .75
		a -= off
		a -= UP * maxf((a - root).dot(UP) + 5.6, 0.0) * .7
		var grips_at := a + line * hold
		var short := grips_at.distance_to(other) - REACH - SHRUG
		if short > 0 and not one:
			# He grips a little higher first, then the stick comes to him.
			hold = lerpf(hold, clampf((other - a).dot(line), 5.4, hold), .5)
			grips_at = a + line * hold
			a += (other - grips_at).normalized() * maxf(grips_at.distance_to(other) - REACH - SHRUG, 0.0) * .8
		a = in_front(a, 1.6)
		var middle := a + (b - a) * (hold / STICK)
		a += in_front(middle, 1.4) - middle
		if low > .5:
			if n % 2 == 1:
				for s in 2:
					# The shaft passes before a knee, never behind it.
					var knee: Vector3 = thighs[s * 2 + 1]
					var by := Geometry3D.get_closest_point_to_segment(knee, a, b)
					var gap := by - knee
					var ahead := gap.dot(chest_at.slide(UP).normalized())
					if ahead < 3.0 and gap.length() < 4.5:
						a += (chest_at.slide(UP).normalized() + UP * .4) * minf(3.0 - ahead, 2.0) * .7
		var arm_long := a - root
		var reach_far := arm_long.length()
		if reach_far > REACH - .3:
			a = root + arm_long * ((REACH - .3) / reach_far)
		elif reach_far < 4.6:
			a = root + arm_long * (4.6 / maxf(reach_far, .1))
	return [a, b, hold]

# The same for a puck straight before a man who comes down the screen, farther than two arms and a stick
# reach. As the pictures of 1995 have it: he stays square, the top hand high at his side with the elbow
# out, and the stick runs down past his hip. Only where the blade is seen counts, not how deep it is:
# a stick that points at the camera is a dot with two hands on it.
func before_him(spot: Vector3, root: Vector3, other: Vector3, lat: Vector3, front: Vector3) -> Array:
	var a := root + lat * 2.5 + front * 2.4 - UP * 3.9
	var b := spot
	var line := Vector3.ZERO
	var hold := 6.6
	for n in 3:
		var lies := (spot - a).slide(UP).normalized()
		b = spot - lies.cross(UP) * 1.9 - lies * BLADE_LONG * .5
		var across := Vector2(b.x - a.x, b.y - a.y).length()
		b.z = minf(b.z, a.z + sqrt(maxf(STICK * STICK - across * across, 9.0)))
		line = (b - a).normalized()
		while hold > 5.2 and (a + line * hold).distance_to(other) > REACH + SHRUG:
			hold -= .2
		var by := other - a - line * hold
		a += by.normalized() * maxf(by.length() - REACH - SHRUG, 0.0)
	return [a, b, hold]

# The blade goes on in the line of the shaft. On the ice it lies flat, in the air it keeps its angle.
static func blade_way(axis: Vector3, flat: float) -> Vector3:
	var level := axis.slide(UP)
	var up := UP.slide(axis)
	if up.length() < .2:
		up = AWAY.slide(axis)
	var held := axis * .866 + up.normalized() * .5
	if level.length() < .05:
		return held.normalized()
	return held.lerp(level.normalized(), flat).normalized()

# The answer of `bent`: elbow, wrist, the way from the palm to the wrist, the side of the thumb.
var elbow_at := Vector3.ZERO
var wrist_at := Vector3.ZERO
var cuff_way := Vector3.UP
var thumb_way := Vector3.UP

static func elbow_of(shoulder: Vector3, wrist: Vector3, pole: Vector3) -> Vector3:
	var line := wrist - shoulder
	var far := maxf(line.length(), .9)
	line = line.normalized() if line.length() > .01 else -UP      # a hand at the shoulder still has a way
	var more := maxf(1.0, far * 1.01 / (HUMERUS + RADIUS))      # a stretch too far lengthens both bones
	var u := HUMERUS * more
	var along := clampf((u * u + far * far - RADIUS * RADIUS * more * more) / (2.0 * far), -u, u)
	return shoulder + line * along + pole.slide(line).normalized() * sqrt(maxf(0.0, u * u - along * along))

# The arm with its elbow on the side of `pole`, and the closed glove on the shaft. The top hand lies along
# the shaft with its fingers down. The lower one is rolled round it until its palm no longer faces up,
# but never so far that the wrist bends back. Returns how uneasy it is.
func bent(shoulder: Vector3, palm: Vector3, axis: Vector3, pole: Vector3, s: int, first: bool, holds: bool, out: Vector3) -> float:
	elbow_at = elbow_of(shoulder, palm, pole)
	var roll := .35
	var back := 0.0
	for n in 3:
		var wrist := (elbow_at - palm).normalized()
		if holds:
			var along := wrist.dot(axis)
			var across := wrist.slide(axis)
			across = across.normalized() if across.length() > .02 else axis.cross(Vector3(0, 0, 1)).normalized()
			var up := UP.slide(axis)
			if up.length() > .05:
				up = up.normalized()
				var away := across.angle_to(up)
				if away > .01:
					across = across.slerp(up, minf(away, roll) / away) if away < 3.1 else across
			# Where the arm runs down the shaft, the hand must turn with it.
			var tilt := asin(minf(absf(along), 1.0))
			tilt = minf(tilt, (.175 if first else .35) + maxf(tilt - .75, 0.0) * .7)
			cuff_way = (across * cos(tilt) + axis * sin(tilt) * signf(along)).normalized()
			thumb_way = axis.slide(cuff_way).normalized()
		else:
			cuff_way = wrist
			thumb_way = (UP * .5 - pole.normalized()).slide(wrist).normalized()
			if back_to != Vector3.ZERO and absf(back_to.normalized().dot(wrist)) < .97:
				thumb_way = (back_to.cross(wrist) if s == 0 else wrist.cross(back_to)).normalized()
		wrist_at = palm + cuff_way * WRIST
		elbow_at = elbow_of(shoulder, wrist_at, pole)
		if holds and not first:
			var fore := (elbow_at - wrist_at).normalized()
			back = asin(clampf(fore.dot(cuff_way.cross(thumb_way) if s == 0 else thumb_way.cross(cuff_way)), -1.0, 1.0))
			roll = maxf(roll - maxf(back - .08, 0.0), 0.0)
	var fore := (elbow_at - wrist_at).normalized()
	var off := elbow_at - hips_at
	return rad_to_deg(fore.angle_to(cuff_way)) + 25.0 * maxf(5.0 - off.dot(out), 0.0) \
		+ 14.0 * maxf((elbow_at - shoulder).dot(UP) + .8, 0.0) + rad_to_deg(maxf(back - .08, 0.0)) * 3.0

# An arm from the shoulder to the palm and its hand. `bend` is on the side of the elbow, `out` away from the
# body. With m, the elbow moves to where the wrist has it easiest, a little each step.
func arm(base: int, s: int, shoulder: Vector3, bend: Vector3, palm: Vector3, axis: Vector3, first: bool, holds: bool, out := Vector3.ZERO, m: Man = null, gone := 0.0) -> void:
	if out == Vector3.ZERO:
		out = Vector3(-1.0 if s == 0 else 1.0, 0, 0)
	var line := (palm - shoulder).normalized()
	var pole := (bend - shoulder).slide(line)
	pole = pole.normalized() if pole.length() > .05 else (out - UP * .5).slide(line).normalized()
	var turn := 0.0
	var next := 0.0
	var better := INF
	if m != null and holds:
		var most := .9 if m.shot < .5 else 1.4
		turn = m.swivel[s]
		if is_nan(turn):
			var best := 1e9
			turn = 0.0
			for k in 9:
				var by := -most + most * .25 * k
				var cost := bent(shoulder, palm, axis, pole.rotated(line, by), s, first, true, out) + absf(by) * 7.0
				if cost < best:
					best = cost
					turn = by
		elif gone > 0 and (m.tries > 0) == (s == 1):
			# One arm a step tries a place beside its own, on either side in turn.
			next = clampf(turn + .16 * signf(m.tries) * (1.0 if absf(m.tries) < 1.5 else -1.0) * minf(gone, 1.0), -most, most)
			better = bent(shoulder, palm, axis, pole.rotated(line, next), s, first, true, out) + absf(next) * 7.0
	var is_now := bent(shoulder, palm, axis, pole.rotated(line, turn) if turn != 0 else pole, s, first, holds, out) + absf(turn) * 7.0
	if m != null and holds:
		m.swivel[s] = next if better < is_now - .2 else turn
	if m != null and s == 1:
		m.tries = {1.0: -1.0, -1.0: 2.0, 2.0: -2.0}.get(m.tries, 1.0)
	var x := -thumb_way
	put(base + (4 + s) * 16, x, cuff_way, x.cross(cuff_way), palm, Vector3.ZERO, false)
	# Sleeves: the number outside, where it is seen.
	var shows := out + Vector3(0, 0, .55)
	limb(base + s * 16, shoulder, elbow_at, 5.08, shows)
	limb(base + (2 + s) * 16, elbow_at, wrist_at, 5.08, shows)

func limb(i: int, from: Vector3, to: Vector3, rest: float, front: Vector3) -> void:
	var y := (to - from) / rest
	var n := y.normalized()
	var z := front - n * n.dot(front)
	z = z.normalized() if z.length() > .05 else n.cross(Vector3(1, 0, 0)).normalized()
	put(i, n.cross(z), y, z, from, Vector3.ZERO, false)

func put(i: int, x: Vector3, y: Vector3, z: Vector3, t: Vector3, d: Vector3, square: bool) -> void:
	if square:
		z = x.cross(y).normalized()
	now[i] = x.x; now[i + 1] = x.y; now[i + 2] = x.z; now[i + 3] = t.x
	now[i + 4] = y.x; now[i + 5] = y.y; now[i + 6] = y.z; now[i + 7] = t.y
	now[i + 8] = z.x; now[i + 9] = z.y; now[i + 10] = z.z; now[i + 11] = t.z
	now[i + 12] = d.x; now[i + 13] = d.y; now[i + 14] = d.z; now[i + 15] = 0.0
