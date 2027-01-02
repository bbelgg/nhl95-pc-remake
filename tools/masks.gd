extends SceneTree
# Lays the photos of a goalie's mask on the mask of the 3D model and flattens it (tools/masks.sh, docs/GOALIE-MASKS.md).
# The flat picture is as live.gdshader reads it: its middle looks ahead and a little up, and the distance from the
# middle is the angle from there. Each place has its color from the photo that sees it best, as one of the mask's few colors.
const SIZE := Vector3(2.8, 3.35, 3.2)     # MASK_SIZE, AHEAD and AROUND of the shader, and the middle of the mask
const MIDDLE := Vector3(0, -.35, 0)
const AHEAD := .5
const AROUND := 2.0
const SIDE := 256                         # of the picture
const FINE := 3                           # colors are chosen for so many places each way in a pixel
const SEEN := .26                         # a photo does not tell what is seen flatter than this (the cosine)
# Places on a photo, and where they are on the model: the middle of the cage's upper and lower edge, its two ends, the chin. left and right
# are as seen on the photo. "top", "west" and "east" are the outline: how far up, left and right the mask reaches.
const PLACES := {"brow": Vector3(0, 1.10, 2.88), "low": Vector3(0, -2.10, 2.73), "left": Vector3(-2.25, -.50, 1.90), "right": Vector3(2.25, -.50, 1.90), "chin": Vector3(0, -3.55, 2.3)}
const CAGE := [Vector2(2.25, 1.60), -.50]  # half its size and the height of its middle, as in the shader for a mask of his own
const TALL := 1.22                        # a real mask is so much higher for its width than the model's, more or less

# How a photo sees the mask: turned to the side, up and down, and askew, where its middle is, its size and how tall it is for its width
class Sight:
	var of := [0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0]
	var off := []               # [place on the photo, how far the model's is from it]
	func ways() -> Basis:
		return Basis(Vector3.BACK, of[2]) * Basis(Vector3.RIGHT, of[1]) * Basis(Vector3.UP, of[0])
	func rough(p: Vector3) -> Vector2:
		var q := ways() * (p - MIDDLE)
		return Vector2(of[3] + q.x * exp(of[5]), of[4] - q.y * exp(of[5] + of[6]))
	func at(p: Vector3) -> Vector2:
		var q := rough(p)
		var sum := Vector2.ZERO
		var all := .15
		for one in off:
			var w: float = 1.0 / (.05 + (q - one[0]).length_squared() * exp(-2.0 * of[5]))
			sum += one[1] * w
			all += w
		return q + sum / all

func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var recipe = JSON.parse_string(FileAccess.get_file_as_string(args[1].path_join("recipe.json")))
	if not recipe is Dictionary:
		print("recipe.json cannot be read")
		quit(1)
		return
	var book := {"version": 1, "masks": {}}
	var list: String = args[1].path_join("masks.json")
	if FileAccess.file_exists(list):
		book = JSON.parse_string(FileAccess.get_file_as_string(list))
	var failed := false
	if args.size() > 2 and not recipe.has(args[2]):
		print("recipe.json has no ", args[2])
		quit(1)
		return
	for called: String in recipe:
		if args.size() > 2 and called != args[2]:
			continue
		var one: Dictionary = recipe[called]
		var row := {}
		for key in ["shape", "shell", "cage", "season", "from", "license"]:
			if one.has(key):
				row[key] = one[key]
		var file := called.to_lower().replace(" ", "-").replace("(", "").replace(")", "").replace("'", "").replace(".", "")
		if one.has("photos"):
			var said := make(one, args[0], args[1].path_join(file + ".png"), args[0].path_join("look-" + file + ".png"))
			if said != "":
				print(called, ": ", said)
				failed = true
				continue
			row["file"] = file + ".png"
		book.masks[called.to_lower()] = row
		print(called, ": ", row.get("file", "no picture, only colors"))
	book.masks.sort()
	var f := FileAccess.open(list, FileAccess.WRITE)
	f.store_string(JSON.stringify(book, "\t") + "\n")
	f.close()
	if not failed:
		print("MASKS DONE")
	quit(1 if failed else 0)

static func make(one: Dictionary, from: String, to: String, look: String) -> String:
	var paints := []          # [a color as the photo has it, what it is painted as]
	for paint: String in one.colors:
		for seen: String in one.colors[paint]:
			paints.append([tone(Color.html(seen)), Color.html(paint)])
	var photos := []
	for p: Dictionary in one.photos:
		var img := Image.load_from_file(from.path_join(p.file))
		if img == null:
			return p.file + " cannot be read"
		img.convert(Image.FORMAT_RGB8)
		var sight := find(p)
		if sight == null:
			return p.file + ": mark at least brow, low, top, left or right, and west or east"
		print("   %s: turned %d, up %d, askew %d degrees, off by %.1f of %.0f pixels" % [p.file.get_file(), rad_to_deg(sight.of[0]), rad_to_deg(sight.of[1]), rad_to_deg(sight.of[2]),
			sight.off.reduce(func(m: float, o: Array) -> float: return maxf(m, o[1].length()), 0.0), exp(sight.of[5]) * 2 * SIZE.x])
		# The dots of print and the noise are smaller than `blur` pixels.
		var soft: Image = img.duplicate()
		var blur := float(p.get("blur", 2))
		soft.resize(maxi(1, int(img.get_width() / blur)), maxi(1, int(img.get_height() / blur)), Image.INTERPOLATE_LANCZOS)
		var outline := PackedVector2Array(p.outline.map(func(q: Array) -> Vector2: return Vector2(q[0], q[1]))) if p.has("outline") else PackedVector2Array()
		var skip := []
		for hole: Array in p.get("skip", []):
			skip.append(PackedVector2Array(hole.map(func(q: Array) -> Vector2: return Vector2(q[0], q[1]))))
		photos.append({"img": img, "soft": soft, "scale": Vector2(soft.get_size()) / Vector2(img.get_size()), "sight": sight, "outline": outline, "skip": skip})
	var shell := Color.html(one.shell)
	var page := Image.create_empty(SIDE, SIDE, false, Image.FORMAT_RGBA8)
	for y in SIDE:
		for x in SIDE:
			var sum := Color(0, 0, 0, 0)
			for k in FINE * FINE:
				var c := color_at(way(Vector2(x + (k % FINE + .5) / FINE, y + (k / FINE + .5) / FINE) / SIDE), photos, paints)
				if c.a > 0.0:
					sum += Color(c.r, c.g, c.b, 1.0)
			page.set_pixel(x, y, Color(sum.r / sum.a, sum.g / sum.a, sum.b / sum.a, sum.a / (FINE * FINE)) if sum.a > 0.0 else Color(shell, 0.0))
	page.save_png(to)
	show(photos, page, shell, Color.html(one.get("cage", "#ccd9eb")), look)
	return ""

# The way from the middle of the mask to a place of the picture. Its length is not one behind the edge.
static func way(uv: Vector2) -> Vector3:
	var q := (uv - Vector2(.5, .5)) * 2.0
	var far := q.length() * AROUND
	var d := Vector3(q.x, -q.y, 0) / maxf(q.length(), .0001) * sin(far) + Vector3(0, 0, cos(far))
	return Vector3(d.x, d.y * cos(AHEAD) + d.z * sin(AHEAD), d.z * cos(AHEAD) - d.y * sin(AHEAD))

static func place(d: Vector3) -> Vector2:
	var to := Vector3(d.x, d.y * cos(AHEAD) - d.z * sin(AHEAD), d.z * cos(AHEAD) + d.y * sin(AHEAD))
	return Vector2(.5, .5) + .5 * Vector2(to.x, -to.y).normalized() * acos(clampf(to.z, -1, 1)) / AROUND

static func in_cage(p: Vector3) -> bool:
	return p.z > 1.2 and ((Vector2(p.x, p.y - CAGE[1])) / CAGE[0]).length() < 1.0

static func color_at(d: Vector3, photos: Array, paints: Array) -> Color:
	var p := MIDDLE + d * SIZE
	if in_cage(p):
		return Color(0, 0, 0, 0)
	var normal := (d / SIZE).normalized()
	var best := SEEN
	var out := Color(0, 0, 0, 0)
	for one in photos:
		var flat: float = (one.sight.ways() * normal).z
		if flat <= best:
			continue
		var q: Vector2 = one.sight.at(p)
		if one.skip.any(func(hole: PackedVector2Array) -> bool: return Geometry2D.is_point_in_polygon(q, hole)):
			continue
		if not one.outline.is_empty() and not Geometry2D.is_point_in_polygon(q, one.outline):
			continue
		if not Rect2(Vector2.ZERO, one.img.get_size()).grow(-1).has_point(q):
			continue
		best = flat
		out = nearest(smooth(one.soft, q * one.scale), paints)
	return out

static func smooth(img: Image, q: Vector2) -> Color:
	q = (q - Vector2(.5, .5)).clamp(Vector2.ZERO, Vector2(img.get_size()) - Vector2(1.01, 1.01))
	var i := Vector2i(q)
	var t := q - Vector2(i)
	var e := Vector2i(mini(i.x + 1, img.get_width() - 1), mini(i.y + 1, img.get_height() - 1))
	return img.get_pixel(i.x, i.y).lerp(img.get_pixel(e.x, i.y), t.x).lerp(img.get_pixel(i.x, e.y).lerp(img.get_pixel(e.x, e.y), t.x), t.y)

# Light counts less than color: a mask shines on one side and is dark on the other.
static func tone(c: Color) -> Vector3:
	var y := .30 * c.r + .59 * c.g + .11 * c.b
	return Vector3(y * .7, c.r - y, (c.b - y) * .8)

static func nearest(c: Color, paints: Array) -> Color:
	var t := tone(c)
	var best := INF
	var out := Color()
	for paint in paints:
		var d := t.distance_squared_to(paint[0])
		if d < best:
			best = d
			out = paint[1]
	return out

# How the photo sees the mask, from the places that are marked on it: least squares, from several first guesses
static func find(p: Dictionary) -> Sight:
	var marks: Dictionary = p.points
	if not marks.has_all(["brow", "low", "top"]) or not (marks.has("west") or marks.has("east")) or not (marks.has("left") or marks.has("right")):
		return null
	var v := func(name: String) -> Vector2: return Vector2(marks[name][0], marks[name][1])
	var wrong := func(s: Sight) -> Array:
		var out := []
		var scale := exp(-s.of[5])
		for name: String in PLACES:
			if marks.has(name):
				var d: Vector2 = (s.rough(PLACES[name]) - v.call(name)) * scale * (.6 if name == "chin" else 1.0)
				out.append_array([d.x, d.y])
		var b := s.ways()
		var wide := Vector3(b.x.x, b.y.x, b.z.x) * SIZE
		var high := Vector3(b.x.y, b.y.y, b.z.y) * SIZE
		out.append((s.of[4] - high.length() * exp(s.of[5] + s.of[6]) - marks.top[1]) * scale)
		if marks.has("west"):
			out.append((s.of[3] - wide.length() * exp(s.of[5]) - marks.west[0]) * scale)
		if marks.has("east"):
			out.append((s.of[3] + wide.length() * exp(s.of[5]) - marks.east[0]) * scale)
		out.append_array([(s.of[6] - log(TALL)) * 2.5, s.of[2] * .6, s.of[1] * .5])
		return out
	var found: Sight = null
	var least := INF
	for turn in [-.9, 0.0, .9]:
		var s := Sight.new()
		var middle: Vector2 = (v.call("brow") + v.call("low")) * .5
		s.of = [turn, 0.0, 0.0, middle.x, middle.y, log(maxf(v.call("brow").distance_to(v.call("low")), 4.0) / 3.2), log(TALL)]
		var e: Array = wrong.call(s)
		var damp := .01
		for step in 120:
			var n := s.of.size()
			var slopes := []
			for k in n:
				var t := Sight.new()
				t.of = s.of.duplicate()
				var by := .5 if k in [3, 4] else .001
				t.of[k] += by
				var f: Array = wrong.call(t)
				slopes.append(range(e.size()).map(func(i: int) -> float: return (f[i] - e[i]) / by))
			var rows := []
			for a in n:
				var row := []
				for b in n:
					row.append(dot(slopes[a], slopes[b]) * (1.0 + damp if a == b else 1.0) + (1e-9 if a == b else 0.0))
				row.append(-dot(slopes[a], e))
				rows.append(row)
			var by_how := solve(rows)
			var next := Sight.new()
			next.of = range(n).map(func(i: int) -> float: return s.of[i] + by_how[i])
			var f: Array = wrong.call(next)
			if dot(f, f) < dot(e, e):
				s = next
				e = f
				damp = maxf(damp * .3, 1e-7)
			else:
				damp *= 8.0
				if damp > 1e8:
					break
		if dot(e, e) < least:
			least = dot(e, e)
			found = s
	for name: String in PLACES:
		if marks.has(name):
			var q := found.rough(PLACES[name])
			found.off.append([q, v.call(name) - q])
	return found

static func dot(a: Array, b: Array) -> float:
	var sum := 0.0
	for i in a.size():
		sum += a[i] * b[i]
	return sum

static func solve(m: Array) -> Array:
	var n := m.size()
	for i in n:
		var top := i
		for r in range(i + 1, n):
			if absf(m[r][i]) > absf(m[top][i]):
				top = r
		var row = m[i]
		m[i] = m[top]
		m[top] = row
		for r in n:
			if r != i and absf(m[i][i]) > 1e-15:
				var k: float = m[r][i] / m[i][i]
				for c in range(i, n + 1):
					m[r][c] -= k * m[i][c]
	return range(n).map(func(i: int) -> float: return m[i][n] / m[i][i] if absf(m[i][i]) > 1e-15 else 0.0)

# For looking at: the photos with the cage and the middle line of the model on them, the flat picture, the mask from five sides
static func show(photos: Array, page: Image, shell: Color, cage: Color, to: String) -> void:
	const H := 360
	var sheet := Image.create_empty(H * (photos.size() * 2 + 1), H * 2, false, Image.FORMAT_RGB8)
	sheet = sheet if sheet.get_width() >= H * 5 else Image.create_empty(H * 5, H * 2, false, Image.FORMAT_RGB8)
	sheet.fill(Color(.55, .60, .66))
	for i in photos.size():
		var s: Sight = photos[i].sight
		var half := exp(s.of[5]) * 4.6
		var view := Rect2i(Vector2i(int(s.of[3] - half), int(s.of[4] - half)), Vector2i(int(half * 2), int(half * 2)))
		var part := Image.create_empty(view.size.x, view.size.y, false, Image.FORMAT_RGB8)
		part.blit_rect(photos[i].img, view.intersection(Rect2i(Vector2i.ZERO, photos[i].img.get_size())), (-view.position).max(Vector2i.ZERO))
		part.resize(H, H, Image.INTERPOLATE_CUBIC)
		sheet.blit_rect(part, Rect2i(0, 0, H, H), Vector2i(i * 2 * H, 0))
		var mark := func(p: Vector3, c: Color) -> void:
			if (s.ways() * ((p - MIDDLE) / SIZE / SIZE)).z > 0.0:
				var q := Vector2i((s.at(p) - Vector2(view.position)) * H / view.size.x)
				if Rect2i(1, 1, H - 3, H - 3).has_point(q):
					part.fill_rect(Rect2i(q, Vector2i(2, 2)), c)
		for k in 240:
			var a := TAU * k / 240
			var e: Vector2 = Vector2(cos(a), sin(a)) * CAGE[0] + Vector2(0, CAGE[1])
			mark.call(Vector3(e.x, e.y, SIZE.z * sqrt(1 - pow(e.x / SIZE.x, 2) - pow((e.y + .35) / SIZE.y, 2))), Color.YELLOW)
			mark.call(MIDDLE + Vector3(0, sin(a), cos(a)) * SIZE, Color.CYAN)
			mark.call(MIDDLE + Vector3(cos(a), .0, sin(a)) * SIZE, Color.MAGENTA)
		sheet.blit_rect(part, Rect2i(0, 0, H, H), Vector2i((i * 2 + 1) * H, 0))
	var flat := Image.create_empty(SIDE, SIDE, false, Image.FORMAT_RGBA8)
	flat.fill(Color(.55, .60, .66))
	flat.blend_rect(page, Rect2i(0, 0, SIDE, SIDE), Vector2i.ZERO)
	flat.convert(Image.FORMAT_RGB8)
	flat.resize(H, H, Image.INTERPOLATE_NEAREST)
	if photos.size() * 2 * H + H <= sheet.get_width():
		sheet.blit_rect(flat, Rect2i(0, 0, H, H), Vector2i(photos.size() * 2 * H, 0))
	var turns := [[0, .2], [0, .9], [-.9, .6], [.9, .6], [PI, .5]]
	for i in turns.size():
		var ways := Basis(Vector3.RIGHT, turns[i][1]) * Basis(Vector3.UP, turns[i][0])
		for small in 2:
			var r := 20 if small else 130
			var ball := Image.create_empty(r * 2, r * 2, false, Image.FORMAT_RGB8)
			ball.fill(Color(.55, .60, .66))
			for y in r * 2:
				for x in r * 2:
					var sum := Color(0, 0, 0)
					for k in 4:
						sum += seen_at(Vector2(x + .25 + .5 * (k & 1) - r, r - y - .25 - .5 * (k >> 1)) * 3.5 / r, ways, page, shell, cage)
					ball.set_pixel(x, y, sum / 4.0)
			sheet.blit_rect(ball, Rect2i(0, 0, r * 2, r * 2), Vector2i(i * H + (300 if small else 10), H + (280 if small else 40)))
	sheet.save_png(to)

static func seen_at(q: Vector2, ways: Basis, page: Image, shell: Color, cage: Color) -> Color:
	# Where the ray through q meets the mask
	var back := ways.transposed()
	var o := back * Vector3(q.x, q.y, 20) / SIZE
	var d := back * Vector3(0, 0, -1) / SIZE
	var b := o.dot(d) / d.dot(d)
	var root := b * b - (o.dot(o) - 1) / d.dot(d)
	if root < 0:
		return Color(.55, .60, .66)
	var at := o + d * (-b - sqrt(root))
	var p := MIDDLE + at * SIZE
	var light := .55 + .45 * maxf(0, (ways * (at / SIZE).normalized()).dot(Vector3(-.35, .6, .72)))
	if in_cage(p):
		var bar := minf(absf(fposmod(p.x * 1.15 + .5, 1) - .5) / 1.15, absf(fposmod((p.y + .1) * 1.05 + .5, 1) - .5) / 1.05)
		return cage * light if bar < .12 else Color(.1, .09, .12)
	var uv := place(at.normalized()) * SIDE
	var c := page.get_pixel(clampi(int(uv.x), 0, SIDE - 1), clampi(int(uv.y), 0, SIDE - 1))
	return Color(shell.lerp(Color(c, 1), c.a) * light, 1)
