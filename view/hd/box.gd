extends RefCounted
# The men in the penalty boxes: the live skater (live.gd) sitting on the bench, seen from the side,
# his face to the ice, both skates on the floor and the stick upright before him. The old picture had
# him half turned to the camera with one leg stretched out. Nobody moves here, so the picture is
# painted only when somebody comes, leaves or changes. Without the model the painted seats stay.
const Live := preload("res://view/hd/live.gd")
const Studio := preload("res://view/hd/studio.gd")
const SPAN := Vector2(16, 15)       # half a man's tile in rink units...
const SOLE := 4.0                   # ...and from its lower edge up to his place on the floor
const SEATS := 3
const LEFT := -PI / 2 - .10
# Each seat a little different: how far the stick leans, his head turned and bent, a hand on his knee.
const WAYS := [[-.02, .10, .12, false], [-.10, -.32, -.02, true], [.04, .22, .30, false]]

var game
var stage
var live
var port: SubViewport
var men := []               # per seat, home first: [Sprite2D, MeshInstance3D]
var now := PackedFloat32Array()
var now_tex: ImageTexture
var seen := []              # what the picture was made for
var numbers := [[], []]     # of the men who sit there...
var names := [[], []]       # ...what they are called...
var hefts := [[], []]       # ...and how heavy each is, from live.gd

func _init(g, s, l) -> void:
	game = g
	stage = s
	live = l
	port = Studio.port("PenaltyBoxes", false)
	now.resize(Live.ROW * SEATS * 2 * 4)
	now_tex = ImageTexture.create_from_image(picture())
	var over := Studio.over()
	var digits := HdAssets.texture(HdAssets.root + "/baked/numbers.png")
	for k in SEATS * 2:
		var body := MeshInstance3D.new()
		body.mesh = live.mesh[0]
		body.visible = false
		var ink := ShaderMaterial.new()
		ink.shader = Live.SHADER
		var half := Vector2(1.0 / SEATS, .5)
		ink.set_shader_parameter("tile", Vector4(-1 + half.x * (2 * (k % SEATS) + 1), 1 - half.y * (2 * (k / SEATS) + 1), half.x, half.y))
		ink.set_shader_parameter("span", SPAN)
		ink.set_shader_parameter("pivot", Vector2(Live.FOOT.x, SPAN.y - SOLE))
		ink.set_shader_parameter("slot", k)
		ink.set_shader_parameter("poses", live.poses_tex)
		ink.set_shader_parameter("now", now_tex)
		ink.set_shader_parameter("digits", digits)
		body.material_override = ink
		port.add_child(body)
		var sprite := Sprite2D.new()
		sprite.name = "Seated"
		sprite.centered = false
		sprite.visible = false
		sprite.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
		sprite.material = over
		sprite.texture = AtlasTexture.new()
		game.box_sprites[k].add_child(sprite)
		men.append([sprite, body])
	game.add_child(port)

func picture() -> Image:
	return Studio.rows(now, SEATS * 2)

func off() -> void:
	for k in men.size():
		men[k][0].visible = false
		game.box_sprites[k].self_modulate.a = 1.0

func release() -> void:
	live = null
	stage = null
	game = null

# After the stage's own seats.
func sync() -> void:
	var there := []
	for b in game.box_sprites:
		there.append(b.visible)
	if not there.has(true):
		off()
		return
	for t in 2:
		var team = game.sim.teams[t]
		var who: Array = team.box_list().map(func(b): return team.info.player(b[0])) if team.info != null else []
		numbers[t] = who.map(func(p): return p.number)
		names[t] = who.map(func(p): return p.full_name())
		hefts[t] = who.map(func(p): return Live.heft(p))
	var fine: int = live.scale
	var pack = stage.pack
	var teams: Array = game.sim.teams.map(func(team): return [team.info.roster_set, team.info.source] if team.info != null else [])
	var wants := [there, fine, stage.palette, teams, pack.worn.duplicate(), pack.identities.duplicate(), pack.jerseys.duplicate(), numbers.duplicate(true), names.duplicate(true), hefts.duplicate(true)]
	if wants != seen and fine > 0:
		seen = wants
		var tile := Vector2i(SPAN * 2) * fine
		port.size = tile * Vector2i(SEATS, 2)
		var mine: PackedFloat32Array = live.now
		live.now = now
		for k in men.size():
			var t: int = k / SEATS
			var ink: ShaderMaterial = men[k][1].material_override
			men[k][1].visible = there[k]
			men[k][0].texture.atlas = port.get_texture()
			men[k][0].texture.region = Rect2(Vector2(Vector2i(k % SEATS, t) * tile), tile)
			men[k][0].offset = -Vector2(SPAN.x, SPAN.y * 2 - SOLE) * fine
			ink.set_shader_parameter("density", float(fine))
			ink.set_shader_parameter("shirt_number", numbers[t][k % SEATS] if k % SEATS < numbers[t].size() else 0)
			ink.set_shader_parameter("build", Live.girth(heft_of(k)))
			var called: String = names[t][k % SEATS] if k % SEATS < names[t].size() else ""
			ink.set_shader_parameter("visor", Live.wears_visor(called, game.sim.teams[t].info))
			Live.Faces.wear(ink, called, game.sim.teams[t].info)
			stage.binder.colors(ink, stage.palette, t, pack.worn[t], pack.identities[t], pack.jerseys[t] == 1)
			sit(k)
		now = live.now
		live.now = mine
		now_tex.update(picture())
		port.render_target_update_mode = SubViewport.UPDATE_ONCE
	for k in men.size():
		men[k][0].visible = there[k]
		if there[k]:
			men[k][0].scale = Vector2.ONE * Live.SKATER * (1.0 + Live.TALLER * heft_of(k)) / fine / game.box_sprites[k].scale
			game.box_sprites[k].self_modulate.a = 0.0

func heft_of(k: int) -> float:
	var side: Array = hefts[k / SEATS]
	return side[k % SEATS] if k % SEATS < side.size() else 0.0

func sit(k: int) -> void:
	var how: Array = WAYS[(k + k / SEATS) % SEATS]
	var m := Live.Man.new()
	var p: int = live.habits.first + live.habits.SIT
	m.who[0] = p
	m.heads[0] = p * Live.PARTS * 16
	m.yaw = LEFT
	live.settle(m)
	var base := k * Live.ROW * 4
	live.poses_row(m, base)
	live.now[base + 9] = 1.0
	live.now[base + 10] = how[1]
	live.now[base + 11] = how[2]
	var up := Live.UP
	var roots := [live.mix_origin(m, Live.UPPER), live.mix_origin(m, Live.UPPER_R)]
	var lat: Vector3 = (roots[1] - roots[0]).slide(up).normalized()
	var front := up.cross(lat)
	if front.dot(live.mix_col(m, Live.HEAD, 2)) < 0:
		front = -front
	# The blade stands on the floor between his toes.
	var heel := Live.FOOT + front * 4.6 + up * 1.0
	var axis: Vector3 = -(up + front * how[0]).normalized()
	var top := heel - axis * Live.STICK
	live.put(base + 16 + 6 * 16, axis.cross(Vector3(.3, .2, 1)).normalized(), axis * Live.STICK / 24.28, Vector3.ZERO, top, Vector3.ZERO, true)
	var toe := (front * .95 - lat * .3).normalized()     # upright, the blade lies as it likes
	var rise := Live.rise_of(toe, axis)
	live.put(base + 16 + 7 * 16, rise, toe, rise.cross(toe), heel, Vector3.ZERO, false)
	for s in 2:
		var out := lat * (1.0 if s == 1 else -1.0)
		var first := s == 1
		var holds: bool = first or not how[3]
		var palm := top + axis * Live.STICK * (.50 if first else .64)
		if not holds:
			palm = live.mix_origin(m, Live.SHIN + s) + up * 1.5 - front * 1.4      # on his knee
		var root: Vector3 = roots[s]
		live.arm(base + 16, s, root, (root + palm) * .5 + (out * .7 - up - front * .3) * 3.0, palm, axis, first, holds, out)
