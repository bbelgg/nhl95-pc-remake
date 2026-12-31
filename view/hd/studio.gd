extends RefCounted
# Where the 3D men are painted: a picture of its own for the skaters on the ice (live.gd), the benches, the
# penalty boxes and the man with the Cup, all seen by the same camera. What a browser gets less of is here too.
const WEB_FINEST := 7       # pixels per rink pixel; the desktop's pictures go up to 10
const FINEST := 10
const COARSEST := 4

static func web() -> bool:
	return OS.has_feature("web")

# `busy` pictures are painted nearly all the time; smooth edges cost the most of all in them.
static func port(name: String, busy: bool) -> SubViewport:
	var p := SubViewport.new()
	p.name = name
	p.own_world_3d = true
	p.transparent_bg = true
	p.handle_input_locally = false
	p.gui_disable_input = true
	p.msaa_3d = edges(busy, web())
	p.positional_shadow_atlas_size = 0
	p.render_target_update_mode = SubViewport.UPDATE_DISABLED
	p.size = Vector2i(16, 16)
	var eye := Camera3D.new()
	eye.projection = Camera3D.PROJECTION_ORTHOGONAL
	eye.size = 200
	eye.near = 1
	eye.far = 900
	eye.position = Vector3(0, 0, 450)
	p.add_child(eye)
	return p

static func edges(busy: bool, on_web: bool) -> Viewport.MSAA:
	return Viewport.MSAA_2X if busy and on_web else Viewport.MSAA_4X

# How many pixels a rink pixel gets where the screen shows it with `wanted`.
static func fineness(wanted: float, on_web: bool) -> int:
	return mini(clampi(ceili(wanted), COARSEST, FINEST), WEB_FINEST if on_web else FINEST)

# The poses of the men in one picture, a row each: `now` of live.gd as the shader reads it.
static func rows(now: PackedFloat32Array, men: int) -> Image:
	return Image.create_from_data(now.size() / 4 / men, men, false, Image.FORMAT_RGBAF, now.to_byte_array())

# How a painted man lies on the ice: his edges are already mixed with nothing.
static func over() -> CanvasItemMaterial:
	var m := CanvasItemMaterial.new()
	m.blend_mode = CanvasItemMaterial.BLEND_MODE_PREMULT_ALPHA
	return m
