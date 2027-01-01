extends SceneTree
# Draws the glass at the near end of the HD rink (bowl/near), which the players skate behind: nearly clear, a thin rail and
# thin posts. In the corners it goes up the boards and gets lower, as the far glass (bowl/far) comes down them.
#   godot --headless --path . --script tools/rink-glass.gd -- OUT.png
# Places are pixels of the rink picture, 1920 x 2960. view/hd/HdArena.gd has the size and the place of this picture.
const SIZE := Vector2i(1920, 384)
const TOP := 2570                       # its first row on the rink
const CORNER := Vector2(482, 2580)      # the middle of the left corner's curve...
const ROUND := Vector2(327.5, 328)      # ...and its reach, to the foot of the glass
const HIGH := 158.5
const LOWER := [1.0, .92, .71, .38]     # the height at the seams of the boards, 22.5 degrees apart, as at the far end
const END := Vector2(130.5, 2580)       # where the rail meets the one along the side
const POSTS := [480, 601, 722, 840, 958, 1076, 1194, 1315, 1436]
const CLEAR := Color("c3e4f918")
const RAIL := Color("e0f0fd82")
const SHADE := Color("3a4c646e")        # a thin line under the rail, or it would be lost against the ice
const DARK := Color("2735459e")
const LIGHT := Color("ddf2ffd7")

var rail := PackedVector2Array()


func foot(x: float) -> float:
	var t := clampf((CORNER.x - x) / ROUND.x, 0, 1)
	return CORNER.y + ROUND.y * sqrt(1 - t * t)


func rail_at(x: float) -> float:
	for i in rail.size() - 1:
		if x >= rail[i + 1].x:
			return lerpf(rail[i + 1].y, rail[i].y, (x - rail[i + 1].x) / (rail[i].x - rail[i + 1].x))
	return 1e6


func over(under: Color, c: Color, by: float) -> Color:      # takes the place of what is there, by so much
	var a := lerpf(under.a, c.a, by)
	if a <= 0:
		return Color(0, 0, 0, 0)
	return Color((under * under.a * (1 - by) + c * c.a * by) / a, a)


func _initialize() -> void:
	var out := OS.get_cmdline_user_args()
	if out.is_empty():
		print("Where to? -- OUT.png")
		quit(2)
		return
	rail.append(Vector2(961, CORNER.y + ROUND.y - HIGH))
	var posts := []
	for i in LOWER.size():
		var a := deg_to_rad(22.5 * i)
		var x := CORNER.x - ROUND.x * sin(a)
		rail.append(Vector2(x, foot(x) - HIGH * LOWER[i]))
		if i > 0:
			posts.append(roundi(x) - 2)
	rail.append(END)
	var picture := Image.create(SIZE.x, SIZE.y, false, Image.FORMAT_RGBA8)
	for x in range(0, SIZE.x / 2):
		var at := x + .5
		var low := rail_at(at)
		if low > 1e5 and at < END.x - 3:
			continue
		for y in range(maxi(0, int(minf(low, END.y)) - TOP - 6), SIZE.y):
			var p := Vector2(at, y + TOP + .5)
			var c := over(Color(0, 0, 0, 0), CLEAR, clampf(p.y - low + .5, 0, 1) * clampf(foot(at) - p.y + .5, 0, 1))
			var far := 1e6
			for i in rail.size() - 1:
				far = minf(far, p.distance_to(Geometry2D.get_closest_point_to_segment(p, rail[i], rail[i + 1])))
			var under := 1e6
			for i in rail.size() - 1:
				under = minf(under, p.distance_to(Geometry2D.get_closest_point_to_segment(p, rail[i] + Vector2(0, 2.5), rail[i + 1] + Vector2(0, 2.5))))
			c = over(c, SHADE, clampf(1.5 - under, 0, 1))
			c = over(c, RAIL, clampf(2 - far, 0, 1))
			picture.set_pixel(x, y, c)
			picture.set_pixel(SIZE.x - 1 - x, y, c)
	for x in POSTS + posts + posts.map(func(p): return SIZE.x - 5 - p):
		var at := float(x) + 2.5
		at = minf(at, SIZE.x - at)
		for y in range(roundi(rail_at(at) - 1.5) - TOP, roundi(foot(at) - 2) - TOP):
			for i in 5:
				picture.set_pixel(x + i, y, DARK if i < 3 else LIGHT)
	picture.save_png(out[0])
	print("glass: ", out[0])
	quit()
