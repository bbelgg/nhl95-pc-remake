extends RefCounted
# Bare hands for the two men without gloves: the referee and the man who brings the Cup. The model has a closed
# glove at the end of each arm, which makes a fist. Here the same model has an open hand and a pointing one
# beside it, and live.gdshader draws the one asked for (put() leaves it in the last number of the hand's row).
# Of the left hand: the back of it +z, the wrist +y, the thumb -x. The right one is its mirror image in z.
enum {FIST, OPEN, POINT}
const SKIN := 6
const HULL := .30
# Middle, half sizes, how far it is turned about z and about x.
const PALM := [Vector3(0, .15, 0), Vector3(1.72, 1.62, .66), 0.0, 0.0]
const WRIST := [Vector3(0, 1.9, 0), Vector3(1.22, 1.05, .86), 0.0, 0.0]
const OPENED := [PALM, WRIST,
	[Vector3(-1.34, -2.50, -.02), Vector3(.47, 1.72, .46), -.10, .05], [Vector3(-.46, -2.78, .0), Vector3(.48, 1.92, .47), -.03, .06],
	[Vector3(.44, -2.66, .0), Vector3(.47, 1.82, .46), .04, .07], [Vector3(1.30, -2.18, -.04), Vector3(.42, 1.46, .42), .13, .09],
	[Vector3(-1.72, .35, -.22), Vector3(.62, 1.15, .60), -.60, .10], [Vector3(-2.42, -.88, -.42), Vector3(.48, 1.10, .46), -.42, .12]]
const POINTED := [PALM, WRIST,
	[Vector3(-1.30, -2.75, .06), Vector3(.52, 2.10, .50), -.03, .0],
	[Vector3(-.38, -1.42, -.35), Vector3(.52, .74, .86), .0, .2], [Vector3(.48, -1.34, -.35), Vector3(.50, .72, .84), .0, .2],
	[Vector3(1.26, -1.16, -.33), Vector3(.46, .66, .78), .0, .2],
	[Vector3(-1.50, .20, -.45), Vector3(.60, 1.0, .60), -.35, .10], [Vector3(-1.05, -.98, -1.0), Vector3(.48, .92, .46), .40, .10]]

# The skaters' model with those hands added.
static func fitted(mesh: ArrayMesh) -> ArrayMesh:
	var all := mesh.surface_get_arrays(0)
	var v: PackedVector3Array = all[Mesh.ARRAY_VERTEX]
	var n: PackedVector3Array = all[Mesh.ARRAY_NORMAL]
	var uv: PackedVector2Array = all[Mesh.ARRAY_TEX_UV]
	var part: PackedVector2Array = all[Mesh.ARRAY_TEX_UV2]
	var role: PackedColorArray = all[Mesh.ARRAY_COLOR]
	var tri: PackedInt32Array = all[Mesh.ARRAY_INDEX]
	for i in v.size():
		var p := roundi(part[i].x)
		if p == 8 or p == 9:
			role[i].b = (FIST + 1) / 255.0
	for copy in 2:
		for s in 2:
			for which in [OPEN, POINT]:
				for one in (OPENED if which == OPEN else POINTED):
					var from := v.size()
					var turn := Basis(Vector3(0, 0, 1), one[2]) * Basis(Vector3(1, 0, 0), one[3])
					for a in 7:
						for b in 9:
							var up := PI * a / 6.0
							var way := Vector3(sin(up) * cos(TAU * b / 8.0), cos(up), sin(up) * sin(TAU * b / 8.0))
							# Rather a capsule than an egg.
							var at: Vector3 = Vector3(signf(way.x) * pow(absf(way.x), .8), signf(way.y) * pow(absf(way.y), .8), signf(way.z) * pow(absf(way.z), .8)) * one[1]
							at = turn * at + one[0]
							var out: Vector3 = (turn * (way / one[1])).normalized()
							if s == 1:
								at.z = -at.z
								out.z = -out.z
							v.append(at)
							n.append(out)
							uv.append(Vector2.ZERO)
							part.append(Vector2(8 + s, 0))
							role.append(Color(SKIN / 255.0, 0.0 if copy == 0 else HULL, (which + 1) / 255.0))
					for a in 6:
						for b in 8:
							var k := from + a * 9 + b
							tri.append_array(PackedInt32Array([k, k + 1, k + 9, k + 1, k + 10, k + 9]))
	all[Mesh.ARRAY_VERTEX] = v
	all[Mesh.ARRAY_NORMAL] = n
	all[Mesh.ARRAY_TEX_UV] = uv
	all[Mesh.ARRAY_TEX_UV2] = part
	all[Mesh.ARRAY_COLOR] = role
	all[Mesh.ARRAY_INDEX] = tri
	all[Mesh.ARRAY_TANGENT] = null
	var made := ArrayMesh.new()
	made.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, all)
	made.custom_aabb = mesh.custom_aabb
	return made
