extends RefCounted
# The man in a suit who brings the Stanley Cup to the door of the bench, gives it to the captain and
# applauds. In the match he is six small pictures in the place of the puck's shadow; here he is the model of
# the players (live.gd) in other clothes, with a picture of his own that is painted only while he is seen.
const Live := preload("res://view/hd/live.gd")
const Studio := preload("res://view/hd/studio.gd")
const Cup := preload("res://view/hd/cup.gd")
const UP := Vector3(0, .854, .52)
const SPAN := Vector2(26, 26)
const SOLE := 12.0                  # his place, from the lower edge of the picture
const SHOES := 1.5                  # he has no blades under him
const FIRST := 866                  # he walks with the Cup: 866 and 867 a step each, 868 gives it...
const FREE := 869                   # ...and then stands, 870 and 871 clapping
const RIGHT := PI / 2 + .35         # towards the ice, and a little to the camera
# As in signals.gd: hips, lean, skates, how far his toes turn out.
const STANDS := [
	[.1, 13.8, .02, Vector3(1.9, 2.3, 1.7), Vector3(-1.9, -2.1, 2.0), .12],
	[.1, 13.8, .02, Vector3(1.9, -2.1, 2.0), Vector3(-1.9, 2.3, 1.7), .12],
	[.9, 13.5, .30, Vector3(1.9, -1.4, 1.8), Vector3(-1.9, 3.0, 1.7), .14],
	[0.0, 14.2, .03, Vector3(2.1, .4, 1.7), Vector3(-2.1, -.3, 1.7), .22]]
enum {LEFT_STEP, RIGHT_STEP, GIVES, WAITS}

var game
var stage
var live
var port: SubViewport
var sprite: Sprite2D
var body: MeshInstance3D
var cup
var man := Live.Man.new()
var now := PackedFloat32Array()
var now_tex: ImageTexture
var palms := [Vector3.INF, Vector3.INF]
var at := Vector2.ZERO              # where he is drawn: the match moves him in one jump
var frame := -1
var since := 0.0
var claps := 0.0                    # how much of his hands is applause
var fine := 0
var first := -1

func _init(g, s, l) -> void:
	game = g
	stage = s
	live = l
	first = live.signals.first + live.signals.BODIES
	port = Studio.port("Presenter", false)
	now.resize(Live.ROW * 4)
	now_tex = ImageTexture.create_from_image(picture())
	var pivot := Vector2(Live.FOOT.x, SPAN.y - SOLE)
	body = MeshInstance3D.new()
	body.mesh = live.bare
	var ink := ShaderMaterial.new()
	ink.shader = Live.SHADER
	ink.set_shader_parameter("tile", Vector4(0, 0, 1, 1))
	ink.set_shader_parameter("span", SPAN)
	ink.set_shader_parameter("pivot", pivot)
	ink.set_shader_parameter("slot", 0)
	ink.set_shader_parameter("poses", live.poses_tex)
	ink.set_shader_parameter("now", now_tex)
	ink.set_shader_parameter("official", true)
	ink.set_shader_parameter("suit", true)
	ink.set_shader_parameter("visor", false)
	ink.set_shader_parameter("build", .90)
	body.material_override = ink
	port.add_child(body)
	cup = Cup.new(port, SPAN, pivot)
	sprite = Sprite2D.new()
	sprite.name = "Presenter"
	sprite.centered = false
	sprite.visible = false
	sprite.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	sprite.material = Studio.over()
	sprite.texture = port.get_texture()
	game.sprites[Entity.Slot.SHADOW].add_child(sprite)
	game.add_child(port)

static func extend(l) -> void:
	for key in STANDS:
		l.signals.body(l, key)

func picture() -> Image:
	return Studio.rows(now, 1)

func off() -> void:
	if sprite.visible:
		sprite.visible = false
		game.sprites[Entity.Slot.SHADOW].self_modulate.a = 1.0
	man.time = -1.0

func release() -> void:
	live = null
	stage = null
	game = null

func sync(step: float) -> void:
	var src: Sprite2D = game.sprites[Entity.Slot.SHADOW]
	var f := int(game.picture.entities[Entity.Slot.SHADOW].frame)
	if not src.visible or f < FIRST or f > 871 or live.scale <= 0:
		off()
		return
	var gone := clampf(step - man.time, 0.0, 20.0) if man.time >= 0 and step >= man.time else 20.0
	var starts := gone >= 20.0
	if f != frame or starts:
		frame = f
		since = step
	src.self_modulate.a = 0.0
	sprite.visible = true
	if live.scale != fine:
		fine = live.scale
		port.size = Vector2i(SPAN * 2) * fine
		sprite.offset = -Vector2(SPAN.x, SPAN.y * 2 - SOLE) * fine
		body.material_override.set_shader_parameter("density", float(fine))
	at = src.position if starts or at.distance_to(src.position) > 40 else at.move_toward(src.position, gone * .6)
	sprite.position = (at - src.position + Vector2(0, SHOES)) / src.scale
	sprite.scale = Vector2.ONE * Live.SKATER / fine / src.scale
	man.facing = RIGHT
	live.advance(man, first + (f - FIRST if f < FREE else WAITS), false, step)
	var mine: PackedFloat32Array = live.now
	live.now = now
	pose(step, 20.0 if starts else gone)
	now = live.now
	live.now = mine
	now_tex.update(picture())
	port.render_target_update_mode = SubViewport.UPDATE_ONCE
	man.time = step

func pose(step: float, gone: float) -> void:
	live.poses_row(man, 0)
	live.now[9] = 1.0
	live.now[10] = -.12
	live.now[11] = .06
	var roots := [live.mix_origin(man, Live.UPPER), live.mix_origin(man, Live.UPPER_R)]
	var lat: Vector3 = (roots[0] - roots[1]).slide(UP).normalized()
	var front := UP.cross(lat)
	if front.dot(live.mix_col(man, Live.PELVIS, 2)) < 0:
		front = -front
	var chest: Vector3 = (roots[0] + roots[1]) * .5
	var t := step - since
	var gives := smoothstep(0.0, 14.0, t) if frame == 868 else 0.0
	var middle := chest + front * lerpf(4.9, 8.2, gives) + UP * lerpf(-1.6, -.6, gives)
	var axis := (UP + front * lerpf(-.06, .10, gives)).normalized()
	claps = move_toward(claps, 1.0 if frame > FREE else 0.0, gone / 12.0) if gone < 20.0 else 0.0
	for s in 2:
		var out: Vector3 = lat if s == 0 else -lat
		var palm: Vector3
		if frame < FREE:
			palm = middle - axis * (4.6 if s == 0 else 2.6) + out * 3.0 + front * .3
		else:
			# A clap takes as long as the two pictures of it.
			var apart := .55 + 2.1 * (.5 + .5 * cos((step - since) / 13.0 * PI + (0.0 if frame == 871 else PI)))
			palm = roots[s] - UP * 8.3 + out * .9 + front * .8
			palm = palm.lerp(chest + front * 5.4 - UP * (3.4 + s * .5) + out * apart, smoothstep(0.0, 1.0, claps))
		var hand: Vector3 = palm - roots[s]
		palms[s] = hand if gone >= 20.0 else palms[s] + (hand - palms[s]) * (1.0 - exp(-gone / 2.5))
		palm = roots[s] + palms[s]
		live.back_to = out
		live.arm(16, s, roots[s], (roots[s] + palm) * .5 + (out * .6 - UP * .6 - front * .3) * 3.0, palm, front, false, false, out)
		live.back_to = Vector3.ZERO
		live.now[16 + (4 + s) * 16 + 15] = live.Hands.OPEN
	if frame < FREE:
		cup.place(middle, axis, false)
	else:
		cup.body.visible = false
