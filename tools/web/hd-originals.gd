extends SceneTree
# The few pictures of the HD graphics that are the original game's own, five times as large: the men
# with the Cup, the bench doors, broken glass, arrows. They are made from the player's own game files
# and are not in this repository:
#   -- <pack>     fills in <pack>/baked/shared-0 and makes the pages of the two kits as PNG
# tools/web/pack-hd.py runs this.
const S := 5
const EMPTY := 255
const SHADOW := 99
const INK := [14.0, 21.0, 36.0]
# Our own drawings (rings, star, puck, nets), which hd/pack has already.
const OWN := [389, 390, 391, 393, 394, 395, 396, 397, 398, 399, 400, 401, 402, 403, 404, 405]
const KITS := {"3-0": [3, 0], "14-1": [14, 1]}
var frames := {}
var jobs := []

func _initialize() -> void:
	run.call_deferred()     # GameFiles finds the folder of the game first

func run() -> void:
	var a := OS.get_cmdline_user_args()
	var ok := a.size() == 1 and read_frames() and kits(a[0] + "/baked/") and shared(a[0] + "/baked/shared")
	print("HD ORIGINALS ", "DONE" if ok else "FAILED")
	quit(0 if ok else 1)

func files() -> Node:
	return root.get_node("GameFiles")

func read_frames() -> bool:
	for i in 23:
		var bank := Shpi.parse(files().read_bank(files().sprite_bank_name(i)))
		if bank == null:
			push_error("No sprite bank %d in the game files" % i)
			return false
		for shape in bank.shapes:
			if shape.is_image() and shape.name.strip_edges().is_valid_int():
				frames[int(shape.name)] = shape
	return true

func palette(team: int, kit: int) -> GamePalette:
	return GamePalette.build(files().read_raw("rinkpal.qfs"), files().read_raw("homepals.bin"), files().read_raw("awaypals.bin"), team, team, kit, kit)

func rows_of(file: String) -> Dictionary:
	var rows = JSON.parse_string(FileAccess.get_file_as_string(file + ".json"))
	return rows if rows is Dictionary else {}

# The frames in a kit's pages without a player: the pixels as they are.
func kits(folder: String) -> bool:
	for kit in KITS:
		var pal := palette(KITS[kit][0], KITS[kit][1])
		var remap := pal.table(0, false)
		var pages := {}
		var rows := rows_of(folder + kit)
		for key in rows:
			var r: Array = rows[key]
			if not pages.has(int(r[0])):
				pages[int(r[0])] = []
			if r.size() <= 7 or r[7].is_empty():
				pages[int(r[0])].append([int(key), Rect2i(r[1], r[2], r[3], r[4])])
		if pages.is_empty():
			return false
		for page in pages:
			var size := Vector2i.ONE
			for cel in pages[page]:
				size = size.max(cel[1].end)
			var out := Image.create_empty(size.x, size.y, false, Image.FORMAT_RGBA8)
			for cel in pages[page]:
				var shape: Shpi.Shape = frames.get(cel[0])
				if shape == null or Vector2i(shape.width, shape.height) * S != cel[1].size:
					push_error("Frame %d is not as expected" % cel[0])
					return false
				var img := shape.to_image(pal.colors, remap)
				img.resize(cel[1].size.x, cel[1].size.y, Image.INTERPOLATE_NEAREST)
				out.blit_rect(img, Rect2i(Vector2i.ZERO, img.get_size()), cel[1].position)
			if out.save_png("%s%s-%d.png" % [folder, kit, page]) != OK:
				return false
	return true

func shared(file: String) -> bool:
	var sheet := HdAssets.image(file + "-0.png")
	if sheet == null:
		return false
	sheet.convert(Image.FORMAT_RGBA8)
	var pal := palette(KITS["3-0"][0], KITS["3-0"][1])
	var rows := rows_of(file)
	for key in rows:
		var r: Array = rows[key]
		# (a row beside the sheet is never seen)
		if int(key) in OWN or r[1] >= sheet.get_width():
			continue
		var shape: Shpi.Shape = frames.get(int(key))
		if shape == null or Vector2i(shape.width, shape.height) * S != Vector2i(r[3], r[4]):
			push_error("Frame %s is not as expected" % key)
			return false
		jobs.append([shape, Vector2i(r[1], r[2]), null])
	var group := WorkerThreadPool.add_group_task(func(n): jobs[n][2] = smooth(jobs[n][0], pal.colors), jobs.size())
	WorkerThreadPool.wait_for_group_task_completion(group)
	for job in jobs:
		sheet.blit_rect(job[2], Rect2i(Vector2i.ZERO, job[2].get_size()), job[1])
	print("shared-0: %d of the game's pictures" % jobs.size())
	return sheet.save_png(file + "-0.png") == OK

static func bell(sigma: float) -> PackedFloat32Array:
	var reach := int(4.0 * sigma + .5)
	var out := PackedFloat32Array()
	var sum := 0.0
	for x in range(-reach, reach + 1):
		out.append(exp(-.5 * x * x / (sigma * sigma)))
		sum += out[-1]
	for i in out.size():
		out[i] /= sum
	return out

# How much every small pixel counts in each large one, along one side: [first small pixel, weights].
static func spread(count: int, sigma: float) -> Array:
	var weights := bell(sigma)
	var reach := weights.size() / 2
	var out := []
	for x in count * S:
		var first := maxi(0, (x - reach) / S)
		var last := mini(count - 1, (x + reach) / S)
		var part := PackedFloat32Array()
		part.resize(last - first + 1)
		for i in weights.size():
			var at := x + i - reach
			if at >= 0 and at < count * S:
				part[at / S - first] += weights[i]
		out.append([first, part])
	return out

# A small picture made five times as large and blurred.
static func field(small: PackedFloat32Array, w: int, h: int, sigma: float) -> PackedFloat32Array:
	var wide := PackedFloat32Array()
	wide.resize(w * S * h)
	var across := spread(w, sigma)
	for y in h:
		for x in w * S:
			var sum := 0.0
			var part: PackedFloat32Array = across[x][1]
			var at: int = y * w + across[x][0]
			for i in part.size():
				sum += small[at + i] * part[i]
			wide[y * w * S + x] = sum
	var out := PackedFloat32Array()
	out.resize(w * S * h * S)
	var down := spread(h, sigma)
	for y in h * S:
		var part: PackedFloat32Array = down[y][1]
		var from: int = down[y][0] * w * S
		for x in w * S:
			var sum := 0.0
			for i in part.size():
				sum += wide[from + i * w * S + x] * part[i]
			out[y * w * S + x] = sum
	return out

# The same at full size. The edge pixels go on outside.
static func blur(big: PackedFloat32Array, w: int, h: int, sigma: float) -> PackedFloat32Array:
	var weights := bell(sigma)
	var reach := weights.size() / 2
	for step: Array in [[1, w, h, w], [w, h, w, 1]]:
		var out := PackedFloat32Array()
		out.resize(big.size())
		for line in step[2]:
			for x in step[1]:
				var sum := 0.0
				for i in weights.size():
					# scipy's "reflect": d c b a | a b c d | d c b a
					var at: int = x + i - reach
					if at < 0:
						at = -1 - at
					elif at >= step[1]:
						at = 2 * step[1] - 1 - at
					sum += big[line * step[3] + clampi(at, 0, step[1] - 1) * step[0]] * weights[i]
				out[line * step[3] + x * step[0]] = sum
		big = out
	return big

static func slope(of: PackedFloat32Array, at: int, x: int, count: int, step: int) -> float:
	if x == 0:
		return of[at + step] - of[at]
	if x == count - 1:
		return of[at] - of[at - step]
	return (of[at + step] - of[at - step]) * .5

# A picture of the game with soft edges, a dark outline and a little light from the upper left.
static func smooth(shape: Shpi.Shape, colors: PackedColorArray) -> Image:
	var w := shape.width
	var h := shape.height
	var body := PackedFloat32Array()
	var shadow := PackedFloat32Array()
	var tint := [PackedFloat32Array(), PackedFloat32Array(), PackedFloat32Array()]
	for list in [body, shadow, tint[0], tint[1], tint[2]]:
		list.resize(w * h)
	for i in w * h:
		var p := shape.pixels[i]
		if p == SHADOW:
			shadow[i] = 1.0
		elif p != EMPTY:
			body[i] = 1.0
			var c := colors[p]
			tint[0][i] = c.r8
			tint[1][i] = c.g8
			tint[2][i] = c.b8
	var coverage := field(body, w, h, 1.85)
	var shade := field(shadow, w, h, 3.8)
	var v := field(body, w, h, 1.94)
	var seen := v.duplicate()
	for i in seen.size():
		if seen[i] <= .027:
			seen[i] = 0.0
	var fields := tint.map(func(t): return field(t, w, h, 1.94))
	var relief := blur(seen, w * S, h * S, 2.2)
	var out := PackedByteArray()
	out.resize(w * S * h * S * 4)
	for y in h * S:
		for x in w * S:
			var i := y * w * S + x
			var rim := clampf((coverage[i] - .13) * 5.5, 0, 1)
			var fill := clampf((coverage[i] - .44) * 6, 0, 1)
			var light := clampf((slope(relief, i, x, w * S, 1) + slope(relief, i, y, h * S, w * S)) * 1.3, -.17, .17)
			for c in 3:
				var value: float = fields[c][i] / v[i] if v[i] > .027 else INK[c]
				value = value * (1 + light) + maxf(light, 0) * 90
				value = value * fill + INK[c] * (1 - fill)
				if rim < .08:
					value = [59.0, 93.0, 143.0][c]
				out[i * 4 + c] = int(clampf(value, 0, 255))
			out[i * 4 + 3] = int(clampf((rim + (1 - rim) * shade[i] * .46) * 255, 0, 255))
	return Image.create_from_data(w * S, h * S, false, Image.FORMAT_RGBA8, out)
