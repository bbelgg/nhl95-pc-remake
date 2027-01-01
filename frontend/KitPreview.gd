class_name KitPreview
extends SubViewport
## A player in the jersey a side will wear, for the menus (LockerView, OnlineScreen). With the HD
## graphics it is the live 3D skater of the matches (view/hd/live.gd), who turns once round when the
## jersey changes, so that the back shows too; otherwise the classic picture in the team's colours.
## It lives on the menu's layer and goes with it; what took long to read stays for the next menu.

const Live := preload("res://view/hd/live.gd")
const Kit := preload("res://view/hd/kit.gd")
const Recipes := preload("res://view/hd/recipes.gd")
const Styles := preload("res://view/hd/styles.gd")
const SPAN := Vector2(16, 15)            # half a figure's picture in rink units
const SOLE := 3.6                          # from its lower edge up to his place on the ice
const CLASSIC := 172                       # the classic frame: he stands and faces the camera
const CLASSIC_ROWS := 39                   # of it: below them is only its shade on the ice...
const CLASSIC_SHADE := 88                  # ...in this colour, which has no place on a menu
const NEAR := 2.8                          # ...of which the nearer skate takes this much
const ICE := Color(0.80, 0.86, 0.93)       # a floor and wall on which every jersey stands out
const STANDS := -2.86                      # which way he stands: towards us, a little to the side
const TURN_SECONDS := 0.75
const ALIKE := 0.30                        # jersey colours closer than this are hard to tell apart

static var _live = null                    # the model, null without the HD graphics
static var _live_root := "-"               # the pack it was read from
static var _digits: Texture2D
static var _shape: Shpi.Shape              # the classic picture before its colours
static var _drawn := {}                    # [team, set, jersey] -> classic texture
static var _colors := {}                   # [team, set, jersey, part, HD] -> its colour
static var _palettes := {}                 # [team, set, jersey] -> GamePalette

var worn := [[], []]                       # [team, set, jersey] of each figure
var _next := [[], []]                      # the one he puts on while his side is to us
var _logos: Array = [null, null]
var _clock := [1.0, 1.0]                   # how far each turn is, 1 done
var _bodies: Array = []
var _now := PackedFloat32Array()
var _now_tex: ImageTexture
var _fine := 0                             # pixels a rink unit

# ---------------------------------------------------------------------------------------------
# colours
# ---------------------------------------------------------------------------------------------

## the matches will be in HD
static func hd() -> bool:
	return HdDownload.wanted() and HdDownload.supported() and HdDownload.menu_here() \
		and FileAccess.file_exists(HdAssets.root + "/live/manifest.json")

## the main colour of a jersey as the matches show it, or that of its shoulders (HD only)
static func color(team: int, set_index: int, jersey: int, part := 0) -> Color:
	var key := [team, set_index, jersey, part, hd()]
	if not _colors.has(key):
		_colors[key] = _color(team, set_index, jersey, part)      # (from files, and the room's page asks every frame)
	return _colors[key]

static func _color(team: int, set_index: int, jersey: int, part: int) -> Color:
	if hd():
		var kit := MenuPaint.Wardrobe.pick(team, set_index, jersey)
		var row := Recipes.find(kit[0], kit[1] == 1)
		if not row.is_empty():
			return Color(row[3][part])
		if Styles.KITS.has(kit[0]):
			return Color(Styles.KITS[kit[0]][int(kit[1])][part])
	return JerseyText.team_color(team, set_index, jersey)

## two jerseys, each [team, set, jersey], that players would mix up
static func alike(a: Array, b: Array) -> bool:
	for part in 2:
		var x := color(a[0], a[1], a[2], part)
		var y := color(b[0], b[1], b[2], part)
		if Vector3(x.r - y.r, x.g - y.g, x.b - y.b).length() >= ALIKE:
			return false
	return true

# ---------------------------------------------------------------------------------------------
# on a page
# ---------------------------------------------------------------------------------------------

## the figure of a side (0 home, 1 away) with his skates at `feet`, `h` pixels high
static func draw(on: MenuPaint, side: int, kit: Array, feet: Vector2, h: int) -> void:
	if on.v.layer == null or DisplayServer.get_name() == "headless":
		return
	var sp := Sprite2D.new()
	if _model() != null:
		var port: KitPreview = on.v.layer.get_node_or_null("KitPreview")
		if port == null:
			port = KitPreview.new()
			port.name = "KitPreview"
			on.v.layer.add_child(port)
			port._build()
		port._size_for(h, on.v.layer.get_viewport().get_screen_transform().get_scale().x)
		port.wear(side, kit, on._logo(kit[0], kit[1], false))
		var tex := AtlasTexture.new()
		tex.atlas = port.get_texture()
		var tile := Vector2(port.size.x / 2, port.size.y)
		tex.region = Rect2(Vector2(tile.x * side, 0), tile)
		sp.texture = tex
		sp.material = CanvasItemMaterial.new()
		sp.material.blend_mode = CanvasItemMaterial.BLEND_MODE_PREMULT_ALPHA
		sp.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
		var k := h / tile.y
		sp.scale = Vector2(k, k)
		sp.position = feet - Vector2(0, h * (.5 - (SOLE - NEAR) / (2 * SPAN.y)))
	else:
		sp.texture = _classic(kit)
		if sp.texture == null:
			sp.free()
			return
		var k := maxf(1.0, floorf(h * .92 / sp.texture.get_height()))
		sp.scale = Vector2(k, k)
		sp.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		sp.position = feet + Vector2(0, h * .03 - sp.texture.get_height() * .5 * k)
	on.v.rows_root.add_child(sp)

## the graphics were installed, removed or read anew
static func forget() -> void:
	_live = null
	_live_root = "-"
	_colors.clear()
	_drawn.clear()
	_palettes.clear()

static func _model():
	if not hd():
		return null
	if _live_root != HdAssets.root:
		_live_root = HdAssets.root
		_live = null
		var info = JSON.parse_string(FileAccess.get_file_as_string(HdAssets.root + "/manifest.json"))
		if info is Dictionary and info.get("stamp") is String and HdAssets.has_players(info.stamp):
			HdAssets.stamp = info.stamp
			_live = Live.open()
		if _live != null:
			Kit.prepare(HdAssets.root)
			_digits = HdAssets.texture(HdAssets.root + "/baked/numbers.png")
	return _live

# ---------------------------------------------------------------------------------------------
# the classic picture
# ---------------------------------------------------------------------------------------------

static func _palette(kit: Array) -> GamePalette:
	if not _palettes.has(kit):
		var gf := RosterSets._game_files()
		if gf == null:
			return null
		var files := RosterSets.palette_files(gf.read_raw("homepals.bin"), gf.read_raw("awaypals.bin"),
			RosterSets.is_generated_index(kit[1]))
		var at := RosterSets.palette_index(kit[0], kit[1])
		_palettes[kit] = GamePalette.build(gf.read_raw("rinkpal.qfs"), files[0], files[1], at, at, kit[2], kit[2])
	return _palettes[kit]

static func _classic(kit: Array) -> Texture2D:
	if _drawn.has(kit):
		return _drawn[kit]
	var gf := RosterSets._game_files()
	for i in 23:
		if _shape != null or gf == null:
			break
		var data: PackedByteArray = gf.read_bank(gf.sprite_bank_name(i))
		var bank := Shpi.parse(data) if not data.is_empty() else null
		for s in bank.shapes if bank != null else []:
			if s.is_image() and s.name.strip_edges().is_valid_int() and int(s.name) == CLASSIC:
				_shape = s
				for p in s.pixels.size():
					if s.pixels[p] == CLASSIC_SHADE:
						s.pixels[p] = s.transparent
				s.height = CLASSIC_ROWS
				s.pixels.resize(s.width * s.height)
	var pal := _palette(kit)
	_drawn[kit] = _shape.to_texture(pal.colors, pal.table(0, false)) if _shape != null and pal != null else null
	return _drawn[kit]

# ---------------------------------------------------------------------------------------------
# the live figure
# ---------------------------------------------------------------------------------------------

func _build() -> void:
	own_world_3d = true
	transparent_bg = true
	handle_input_locally = false
	gui_disable_input = true
	msaa_3d = Viewport.MSAA_4X
	positional_shadow_atlas_size = 0
	render_target_update_mode = SubViewport.UPDATE_DISABLED
	var eye := Camera3D.new()
	eye.projection = Camera3D.PROJECTION_ORTHOGONAL
	eye.size = 200
	eye.near = 1
	eye.far = 900
	eye.position = Vector3(0, 0, 450)
	add_child(eye)
	_now.resize(Live.ROW * 2 * 4)
	_now_tex = ImageTexture.create_from_image(Image.create_from_data(Live.ROW, 2, false, Image.FORMAT_RGBAF, _now.to_byte_array()))
	for k in 2:
		var body := MeshInstance3D.new()
		body.mesh = _live.mesh[0]
		body.visible = false
		var ink := ShaderMaterial.new()
		ink.shader = Live.SHADER
		ink.set_shader_parameter("tile", Vector4(k - .5, 0, .5, 1))
		ink.set_shader_parameter("span", SPAN)
		ink.set_shader_parameter("pivot", Vector2(Live.FOOT.x, SPAN.y - SOLE))
		ink.set_shader_parameter("slot", k)
		ink.set_shader_parameter("poses", _live.poses_tex)
		ink.set_shader_parameter("now", _now_tex)
		ink.set_shader_parameter("digits", _digits)
		ink.set_shader_parameter("shirt_number", [9, 19][k])
		body.material_override = ink
		add_child(body)
		_bodies.append(body)

func _size_for(h: int, screen: float) -> void:
	var fine := clampi(ceili(h * maxf(screen, 1.0) / (2 * SPAN.y)), 6, 22)
	if fine == _fine:
		return
	_fine = fine
	size = Vector2i(roundi(SPAN.x * 4 * fine), roundi(SPAN.y * 2 * fine))
	for body in _bodies:
		body.material_override.set_shader_parameter("density", float(fine))
	_pose_all()

## what a side wears now. Another jersey of the same team turns him round; another team is there at once
func wear(side: int, kit: Array, logo: Texture2D) -> void:
	if _next[side] == kit:
		return
	var turns: bool = _next[side].size() == 3 and _next[side].slice(0, 2) == kit.slice(0, 2)
	_next[side] = kit.duplicate()
	_logos[side] = logo
	if turns:
		if _clock[side] >= .5:
			_clock[side] = 0.0
	else:
		_clock[side] = 1.0
		_dress(side)
	_pose_all()

func _dress(side: int) -> void:
	var kit: Array = _next[side]
	worn[side] = kit
	var look := MenuPaint.Wardrobe.pick(kit[0], kit[1], kit[2])
	var pal := _palette(kit)
	if pal == null:
		return
	var away: bool = look[1] == 1
	var crest = Kit.logo(look[2], look[0], Kit.is_dark(look[0], away), _logos[side])
	Kit.colors(_bodies[side].material_override, pal, 0, crest, look[0], away)
	_bodies[side].visible = true

func _process(delta: float) -> void:
	var moving := false
	for k in 2:
		if _clock[k] < 1.0:
			_clock[k] = minf(_clock[k] + delta / TURN_SECONDS, 1.0)
			moving = true
			if worn[k] != _next[k] and _angle(k) > PI * .5:
				_dress(k)
	if moving:
		_pose_all()

## how far he has turned, quick at first
func _angle(k: int) -> float:
	return TAU * (1.0 - pow(1.0 - _clock[k], 2.2))

func _pose_all() -> void:
	if _fine == 0:
		return
	var mine: PackedFloat32Array = _live.now
	_live.now = _now
	for k in 2:
		_pose(k)
	_now = _live.now
	_live.now = mine
	_now_tex.update(Image.create_from_data(Live.ROW, 2, false, Image.FORMAT_RGBAF, _now.to_byte_array()))
	render_target_update_mode = SubViewport.UPDATE_ONCE

## upright, the stick beside him in one hand, so that the crest is free
func _pose(k: int) -> void:
	var m := Live.Man.new()
	var p: int = _live.habits.first + _live.habits.TALL
	m.who[0] = p
	m.heads[0] = p * Live.PARTS * 16
	m.yaw = (STANDS if k == 0 else -STANDS) + _angle(k)
	_live.settle(m)
	var base := k * Live.ROW * 4
	_live.poses_row(m, base)
	_live.now[base + 9] = 1.0
	var up := Live.UP
	var left: Vector3 = _live.mix_origin(m, Live.UPPER)
	var right: Vector3 = _live.mix_origin(m, Live.UPPER_R)
	var holds := 1 if k == 0 else 0            # the hand with the stick: on the outer side of the page
	var roots := [left, right]
	var root: Vector3 = roots[holds]
	var other: Vector3 = roots[1 - holds]
	var lat := (root - other).slide(up).normalized()
	var front := up.cross(lat)
	if front.dot(_live.mix_col(m, Live.HEAD, 2)) < 0:
		front = -front
	var axis := (lat * .16 + front * .30 - up).normalized()
	var palm := root + lat * 3.0 + front * 3.4 - up * 4.6
	var heel_up := (palm - Live.FOOT).dot(up)
	var a := palm - axis * (Live.STICK - (heel_up - 1.2) / -axis.dot(up))
	_live.put(base + 16 + 6 * 16, axis.cross(Vector3(.3, .2, 1)).normalized(), axis * Live.STICK / 24.28, Vector3.ZERO, a, Vector3.ZERO, true)
	var toe := Live.blade_way(axis, 1.0)
	var rise := Live.rise_of(toe, axis)
	_live.put(base + 16 + 7 * 16, rise, toe, rise.cross(toe), a + axis * Live.STICK, Vector3.ZERO, false)
	var hang := other - lat * 1.7 + front * 1.2 - up * 8.4
	_live.arm(base + 16, holds, root, (root + palm) * .5 + lat * 2.0 - up * 1.5 - front * 1.5, palm, axis, false, true, lat)
	_live.arm(base + 16, 1 - holds, other, (other + hang) * .5 - lat * 1.6 - front * 1.6, hang, axis, false, false, -lat)
