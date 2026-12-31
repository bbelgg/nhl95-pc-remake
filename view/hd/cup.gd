extends RefCounted
# The Stanley Cup in somebody's hands. The captain takes it upright from the man who brings it, holds it to
# his chest and lifts it over his head, where it lies across his hands. The match's frames say when.
const INK := preload("res://view/hd/cup.gdshader")
const UP := Vector3(0, .854, .52)       # as in live.gd
const LONG := 14.0
const TAKES := [358, 872]               # he has it before him: 357 he reaches for it, 873 it goes up
const LIFTS := 873
const ROUND := 24

static var lathe: ArrayMesh

var hold := 0.0             # how much of it is before him, not over his head
var near := 0.0             # how close he has drawn it
var seen := -1.0            # the step he was last drawn with it
var body: MeshInstance3D

static func radius(t: float) -> float:
	var r := 2.9
	if t > .55:
		r = lerpf(2.9, 1.3, smoothstep(.55, .70, t))
	if t > .76:
		r = lerpf(1.3, 2.4, smoothstep(.76, .94, t))
	return r

static func shape() -> ArrayMesh:
	if lathe != null:
		return lathe
	var v := PackedVector3Array()
	var n := PackedVector3Array()
	var uv := PackedVector2Array()
	var uv2 := PackedVector2Array()
	var order := PackedInt32Array()
	var rings := [[0.0, 0.0, -1.0], [0.0, 1.0, -1.0]]       # how far along, its share of the radius, a flat end
	for k in 21:
		rings.append([k / 20.0, 1.0, 0.0])
	rings.append_array([[1.0, 1.0, 1.0], [1.0, 0.0, 1.0]])
	for out in 2:
		for i in rings.size():
			var ring: Array = rings[i]
			var r := radius(ring[0]) * float(ring[1])
			for k in ROUND + 1:
				var way := Vector3(cos(TAU * k / ROUND), 0, sin(TAU * k / ROUND))
				if i > 0 and k > 0 and rings[i - 1][2] == ring[2]:
					var at := v.size()
					order.append_array(PackedInt32Array([at, at - 1, at - ROUND - 1, at - 1, at - ROUND - 2, at - ROUND - 1]))
				v.append(way * r + Vector3(0, (float(ring[0]) - .5) * LONG, 0))
				n.append(way if ring[2] == 0.0 else Vector3(0, ring[2], 0))
				uv.append(Vector2(ring[0], 0))
				uv2.append(Vector2(1 - out, 0))
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = v
	arrays[Mesh.ARRAY_NORMAL] = n
	arrays[Mesh.ARRAY_TEX_UV] = uv
	arrays[Mesh.ARRAY_TEX_UV2] = uv2
	arrays[Mesh.ARRAY_INDEX] = order
	lathe = ArrayMesh.new()
	lathe.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	lathe.custom_aabb = AABB(Vector3.ONE * -100, Vector3.ONE * 200)
	return lathe

func _init(port: Node, span: Vector2, pivot: Vector2) -> void:
	body = MeshInstance3D.new()
	body.name = "Cup"
	body.mesh = shape()
	body.visible = false
	var ink := ShaderMaterial.new()
	ink.shader = INK
	ink.set_shader_parameter("tile", Vector4(0, 0, 1, 1))
	ink.set_shader_parameter("span", span)
	ink.set_shader_parameter("pivot", pivot)
	body.material_override = ink
	port.add_child(body)

func place(middle: Vector3, axis: Vector3, mirror: bool) -> void:
	body.visible = true
	body.material_override.set_shader_parameter("middle", middle)
	body.material_override.set_shader_parameter("axis", axis)
	body.material_override.set_shader_parameter("turned", mirror)

static func has(f: int) -> bool:
	return f in TAKES or f >= 216 and f < 224 or f >= LIFTS and f < 876

# The captain, after his arms are done. `gone` steps since the last picture. The Cup is hidden before every
# picture (live.gd, restore()), so that tells nothing of whether he just got it.
func captain(live, m, base: int, f: int, gone: float) -> void:
	var before := f in TAKES
	var step: float = live.moment
	if seen < 0.0 or step < seen or step - seen > 20.0:
		hold = 1.0 if before else 0.0
		near = 0.0
	hold = move_toward(hold, 1.0 if before else 0.0, gone / 13.0)
	seen = step
	near = move_toward(near, 1.0 if f != 358 else near, gone / 16.0)
	var sway := Vector3(live.now[base + 12], live.now[base + 13], live.now[base + 14])
	var over := [live.mix_origin(m, live.HAND), live.mix_origin(m, live.HAND_R)]
	var across: Vector3 = (over[0] - over[1]).normalized()
	var middle: Vector3 = (over[0] + over[1]) * .5 + UP * 2.6
	var axis := across
	if hold > 0.0:
		var roots := [live.mix_origin(m, live.UPPER) + sway, live.mix_origin(m, live.UPPER_R) + sway]
		var lat: Vector3 = (roots[0] - roots[1]).slide(UP).normalized()
		var front := UP.cross(lat)
		if front.dot(live.mix_col(m, live.PELVIS, 2)) < 0:
			front = -front
		var h := smoothstep(0.0, 1.0, hold)
		var chest: Vector3 = (roots[0] + roots[1]) * .5
		var held := chest + front * lerpf(7.6, 5.4, smoothstep(0.0, 1.0, near)) - UP * .8
		# Up past his face, not through it.
		middle = middle.lerp(held, h) + front * sin(h * PI) * 3.0
		axis = (across * (1.0 - h) + (UP - front * .12) * h).normalized()
		var base_at := base + 16
		live.now[base + 9] = 1.0
		for k in 32:
			live.now[base_at + 6 * 16 + k] = 0.0        # no stick
		for s in 2:
			var out: Vector3 = lat if s == 0 else -lat
			var palm: Vector3 = middle - axis * 3.4 * h + out * 3.1 + front * .4
			palm = (over[s] as Vector3).lerp(palm, smoothstep(0.0, .5, h))
			live.arm(base_at, s, roots[s], (roots[s] + palm) * .5 + (out * .8 - UP) * 3.0, palm, front, false, false, out)
	place(middle, axis, m.mirror)
