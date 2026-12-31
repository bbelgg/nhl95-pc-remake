extends RefCounted
# What the two HD pack tools share: naming the light twin of a dark cel, redyeing
# a dark cel that has none, and laying cels out on pages.
# On an Apple M2 the driver keeps a second copy of every texture whose upload is
# 16 MiB or more. A full 2048 square of RGBA is exactly that, so stay below it.
const PAGE := Vector2i(2048, 2040)
const GAP := 4
# Parts of the sweater, socks and pants, and the trousers' and boots' edges.
const CLOTH := [0, 1, 20, 41, 65, 82, 127, 128, 129, 130, 131, 254, 255]
const HELMET := 102
const PLAIN := Color8(128, 0, 41)

# The same cel in the light set, or "" for a light one.
static func twin(key: String) -> String:
	return key.replace("14-1", "3-0") if "14-1" in key and not "3-0" in key else ""

# The two sets were rendered alike except for the dye: orange cloth against
# white, and a black helmet against a white one. The brightness is the same, so
# take the dye out of a [colour, print map] tile. The shader puts each team's own in.
# Some of these cels show cloth where their map has no part. It becomes a plain
# piece of sock there, which takes the colour of the sweater.
static func undye(tile: Array, goalie: bool) -> void:
	var color: Image = tile[0]
	var map: Image = tile[1]
	var out := color.duplicate() as Image
	var parts := map.duplicate() as Image
	for y in color.get_height():
		for x in color.get_width():
			var c := color.get_pixel(x, y)
			if c.a == 0.0:
				continue
			var m := map.get_pixel(x, y)
			var part := roundi(m.b * 255)
			var value := maxf(c.r, maxf(c.g, c.b))
			if part in CLOTH:
				var red := smoothstep(.10, .34, c.r - c.g) * smoothstep(.055, .20, c.r - c.g * 1.72)
				out.set_pixel(x, y, c.lerp(Color(value, value, value, c.a), red))
				if part < 2 and red > .5:
					parts.set_pixel(x, y, PLAIN)
			elif part == HELMET and not goalie:
				var neutral := 1.0 - smoothstep(.055, .19, absf(c.r - c.b) + absf(c.g - c.b))
				var shell := smoothstep(.625, .69, m.g + .32 * (m.r - .5) * (m.r - .5))
				# The shader takes the lower part down by .34 under a dark shell.
				var light := minf(1.0, lerpf(value / .34, .554 + .833 * value, shell))
				var k := lerpf(1.0, light / maxf(value, .004), neutral)
				out.set_pixel(x, y, Color(minf(1.0, c.r * k), minf(1.0, c.g * k), minf(1.0, c.b * k), c.a))
	tile[0] = out
	tile[1] = parts

# Every tile starts on a block of 4x4 pixels, so its blocks are its own and can
# move to another page as they are.
static func block(size: Vector2i) -> Vector2i:
	return (size + Vector2i(3, 3)) / 4 * 4

# Lay tiles out in rows of falling height, a gap apart. The end of a row and the
# foot of a page take the tallest tile that still fits. Returns [page, position]
# for each tile, then the list of page sizes.
static func arrange(exact: Array, gap := GAP) -> Array:
	var sizes := exact.map(block)
	var left := range(sizes.size())
	left.sort_custom(func(a, b): return sizes[a].y > sizes[b].y if sizes[a].y != sizes[b].y else (sizes[a].x > sizes[b].x if sizes[a].x != sizes[b].x else a < b))
	var places := []
	places.resize(sizes.size())
	var pages := []
	var at := Vector2i(gap, PAGE.y)
	var row := 0
	while not left.is_empty():
		var pick := -1
		for n in left.size():
			var size: Vector2i = sizes[left[n]]
			if at.x + size.x + gap <= PAGE.x and at.y + size.y + gap <= PAGE.y and (at.x == gap or size.y <= row):
				pick = n
				break
		if pick < 0:
			if at.x > gap:
				at = Vector2i(gap, at.y + row + gap)
			else:
				pages.append(Vector2i(PAGE.x, 0))
				at = Vector2i(gap, gap)
			row = 0
			continue
		var id: int = left.pop_at(pick)
		places[id] = [pages.size() - 1, at]
		at.x += sizes[id].x + gap
		row = maxi(row, sizes[id].y)
		pages[-1].y = maxi(pages[-1].y, at.y + row + gap)
	places.append(pages)
	return places

# Pages for [colour, print map] tiles: [pages, places]. Empty on failure.
static func compose(tiles: Array) -> Array:
	var places := arrange(tiles.map(func(t): return t[0].get_size()))
	var pages := []
	for size in places.pop_back():
		pages.append([Image.create(size.x, size.y, false, Image.FORMAT_RGBA8), Image.create(size.x, size.y, false, Image.FORMAT_RGB8)])
	for n in tiles.size():
		for i in 2:
			var image: Image = tiles[n][i]
			image.convert([Image.FORMAT_RGBA8, Image.FORMAT_RGB8][i])
			pages[places[n][0]][i].blit_rect(image, Rect2i(Vector2i.ZERO, image.get_size()), places[n][1])
	for pair in pages:
		if pair[0].compress(Image.COMPRESS_S3TC) != OK or pair[0].get_format() != Image.FORMAT_DXT5:
			return []
	return [pages, places]

# One pixel of this image is one BC3 block, 16 bytes, so that whole blocks can be copied.
static func blocks(color: Image) -> Image:
	return Image.create_from_data(color.get_width() / 4, color.get_height() / 4, false, Image.FORMAT_RGBAF, color.get_data())

static func from_blocks(image: Image) -> Image:
	return Image.create_from_data(image.get_width() * 4, image.get_height() * 4, false, Image.FORMAT_DXT5, image.get_data())

# The cels of a bank (view/hd/atlas.gd) that `wanted` says yes to, by their keys, on fewer pages:
# [pages, rows, how many]. The others keep their row, with page -1 and no pixels.
static func gather(bank, wanted: Callable) -> Array:
	var sources := []
	for page in bank.pages:
		sources.append([blocks(page.get_image()), bank.page_maps[page].get_image()])
	var rows: Array = bank.rows.duplicate(true)
	var known := {}         # [page, rect] -> number, as the two teams share cels
	var order := []
	var shown := []
	for r in rows:
		if r[1] < 0 or not wanted.call(r[0]):
			r[1] = -1
			r[2] = Rect2(Vector2.ZERO, r[2].size)
			continue
		var id := [r[1], r[2]]
		if not known.has(id):
			known[id] = order.size()
			order.append(id)
		shown.append([r, known[id]])
	# Whole blocks move as they are: a cel looks the same from either file.
	var pages := []
	var places := arrange(order.map(func(id): return Vector2i(id[1].size)))
	for size in places.pop_back():
		# (a page of blocks: a multiple of four each way)
		size = block(size)
		pages.append([Image.create(size.x / 4, size.y / 4, false, Image.FORMAT_RGBAF), Image.create(size.x, size.y, false, Image.FORMAT_RGB8)])
	for n in order.size():
		var from := Rect2i(order[n][1])
		from.size = block(from.size)
		var source: Array = sources[order[n][0]]
		var page: Array = pages[places[n][0]]
		page[0].blit_rect(source[0], Rect2i(from.position / 4, from.size / 4), places[n][1] / 4)
		page[1].blit_rect(source[1], from, places[n][1])
	for pair in pages:
		pair[0] = from_blocks(pair[0])
	for entry in shown:
		entry[0][1] = places[entry[1]][0]
		entry[0][2] = Rect2(places[entry[1]][1], entry[0][2].size)
	return [pages, rows, shown.size()]
