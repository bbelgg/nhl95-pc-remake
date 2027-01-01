extends SceneTree
# Takes the plain background off a picture of a real logo (tools/cut-logo.sh). Nothing is drawn: a pixel of the logo stays as it is,
# and only the rim, where it ran into the background, gets its own color back and becomes clear in part.
const LARGEST := 640.0
const CHEST := Vector2i(256, 192)        # as view/hd/crests.gd has it, with a margin
const CHEST_INSIDE := Vector2(236, 176)
const ALIKE := .07                       # how far a background may be from its own color

func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var picture := Image.load_from_file(args[0]) if args.size() > 1 else null
	if picture == null:
		_end("This picture cannot be read: " + (args[0] if args else ""))
		return
	picture.convert(Image.FORMAT_RGBA8)
	var all := picture.get_used_rect()       # a clear frame around a block of color is no logo cut out
	if all.size.x < 8 or all.size.y < 8:
		_end("There is nothing on this picture.")
		return
	picture = picture.get_region(all)
	if _clear(picture) > .03:
		print("It has no background already.")
	else:
		var trim := 0
		# a thin frame around it, or a line along its edge
		while trim < 12 and not (_plain(picture, trim) and far(_ground(picture, trim), _ground(picture, trim + 4)) < .03):
			trim += 1
		if trim == 12:
			_end("Its background is not one plain color, or the logo touches the edge on several sides. With --round a round logo that fills the picture works; else look for another file.", "--round" in args)
			trim = 0
			if "--round" not in args:
				return
		if trim:
			picture = picture.get_region(Rect2i(trim, trim, picture.get_width() - 2 * trim, picture.get_height() - 2 * trim))
		picture = cut(picture, _ground(picture, 0), "--holes" in args, "--round" in args)
	var used := picture.get_used_rect()
	if used.size.x < 8 or used.size.y < 8:
		_end("Nothing is left of it. Is the logo of the same color as its background?")
		return
	picture = picture.get_region(used)
	if maxi(used.size.x, used.size.y) < 200:
		print("It is small, %d x %d. A larger file looks better." % [used.size.x, used.size.y])
	picture.fix_alpha_edges()
	var by := minf(CHEST_INSIDE.x / used.size.x, CHEST_INSIDE.y / used.size.y) if "--chest" in args else minf(1, LARGEST / maxi(used.size.x, used.size.y))
	picture.resize(maxi(1, roundi(used.size.x * by)), maxi(1, roundi(used.size.y * by)), Image.INTERPOLATE_LANCZOS)
	if "--chest" in args:
		var front := Image.create_empty(CHEST.x, CHEST.y, false, Image.FORMAT_RGBA8)
		front.blit_rect(picture, Rect2i(Vector2i.ZERO, picture.get_size()), (CHEST - picture.get_size()) / 2)
		picture = front
	DirAccess.make_dir_recursive_absolute(args[1].get_base_dir())
	if picture.save_png(args[1]) != OK:
		_end("It cannot be written: " + args[1])
		return
	print("LOGO CUT %s, %d x %d" % [args[1], picture.get_width(), picture.get_height()])
	quit()

func _end(why: String, goes_on := false) -> void:
	if not goes_on:
		print(why)
		quit(1)

# How much of it is clear
static func _clear(i: Image) -> float:
	var data := i.get_data()
	var count := 0
	for k in range(3, data.size(), 4):
		count += int(data[k] < 128)
	return count * 4. / data.size()

static func far(a: Color, b: Color) -> float:
	return maxf(absf(a.r - b.r), maxf(absf(a.g - b.g), absf(a.b - b.b)))

# The commonest color along the edge, `inside` pixels from it
static func _ground(i: Image, inside: int) -> Color:
	var count := {}
	for c in _edge(i, inside):
		var key := Color(snappedf(c.r, 1 / 32.), snappedf(c.g, 1 / 32.), snappedf(c.b, 1 / 32.))
		if key not in count:
			count[key] = [0, c]
		count[key][0] += 1
	var best: Array = [0, Color.WHITE]
	for one in count.values():
		best = one if one[0] > best[0] else best
	return best[1]

static func _plain(i: Image, inside: int) -> bool:
	var ground := _ground(i, inside)
	var edge := _edge(i, inside)
	return edge.filter(func(c: Color) -> bool: return c.a > .98 and far(c, ground) <= ALIKE).size() > edge.size() * .9

static func _edge(i: Image, inside: int) -> Array[Color]:
	var out: Array[Color] = []
	var last := i.get_size() - Vector2i.ONE * (1 + inside)
	for x in range(inside, last.x + 1):
		out.append_array([i.get_pixel(x, inside), i.get_pixel(x, last.y)])
	for y in range(inside, last.y + 1):
		out.append_array([i.get_pixel(inside, y), i.get_pixel(last.x, y)])
	return out

# `holes`: also where the background shows inside the logo. `round`: all in the circle that fills the picture is the logo's.
static func cut(i: Image, ground: Color, holes := false, disc := false) -> Image:
	var w := i.get_width()
	var h := i.get_height()
	var n := w * h
	var data := i.get_data()
	var apart := PackedFloat32Array()
	apart.resize(n)
	for k in n:
		apart[k] = far(Color8(data[k * 4], data[k * 4 + 1], data[k * 4 + 2]), ground) if data[k * 4 + 3] > 20 else 0.0
		if disc and Vector2((k % w + .5) * 2 / w - 1, (k / w + .5) * 2 / h - 1).length() < .985:
			apart[k] = 1.0
	var out := PackedByteArray()
	out.resize(n)
	var todo: Array[int] = []
	for x in w:
		todo.append_array([x, (h - 1) * w + x])
	for y in h:
		todo.append_array([y * w, y * w + w - 1])
	if holes:
		for k in n:
			if apart[k] < .05:
				todo.append(k)
	while todo:
		var k: int = todo.pop_back()
		if out[k] or apart[k] > ALIKE:
			continue
		out[k] = 1
		var x := k % w
		if x > 0: todo.append(k - 1)
		if x < w - 1: todo.append(k + 1)
		if k >= w: todo.append(k - w)
		if k < n - w: todo.append(k + w)
	var made: Image = i.duplicate()
	for y in h:
		for x in w:
			var k := y * w + x
			if out[k]:
				made.set_pixel(x, y, Color(0, 0, 0, 0))
				continue
			var rim := false
			var best := k
			for yy in range(maxi(0, y - 2), mini(h, y + 3)):
				for xx in range(maxi(0, x - 2), mini(w, x + 3)):
					rim = rim or out[yy * w + xx] == 1
					best = yy * w + xx if apart[yy * w + xx] > apart[best] else best
			if rim and apart[best] > .1 and apart[k] < apart[best] * .93:
				var c := i.get_pixel(best % w, best / w)
				c.a = clampf(apart[k] / apart[best], 0, 1)
				made.set_pixel(x, y, c)
	return made
