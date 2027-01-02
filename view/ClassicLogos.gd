class_name ClassicLogos
extends RefCounted
## The logos of the packs' teams for the classic graphics, in the manner of the 1994 art: at centre ice, on the
## pages between the periods (box) and on the scoreboard (crest). The best first:
## 1. the small picture in the pack (classic.json, made by tools/classic-logos.sh and maybe retouched by hand),
## 2. the original game's, for a club that looks as it did then ("like"),
## 3. one made here from the team's real logo, where that is at hand (view/hd/crests.gd).
## They are only looks: both players of an online match may see different ones.

const Crests := preload("res://view/hd/crests.gd")
const Wardrobe := preload("res://view/hd/wardrobe.gd")
const MOST := {"ice": Vector2i(64, 60), "box": Vector2i(110, 100), "crest": Vector2i(32, 24)}   # a picture in a pack
const FIT := {"ice": Vector2i(48, 36), "box": Vector2i(94, 91), "crest": Vector2i(30, 22)}      # one that is made; a crest has room for a rim
## The ice and the scoreboard have pixels that are wider than high: the original's circles are lower than wide.
const SQUASH := {"ice": .82, "box": 1.0, "crest": .85}
const SHARED := 108                # the first colours of RINKPAL are the same for all teams
const MIDDLE := Vector2i(192, 320) # of the rink
const NAMES := 0xc57cc             # off_c57cc: the shape names of the logo banks
const OWN := .1                    # a color that is so far from all of the rink's stays as it is
const HUE := 2.2                   # a wrong hue shows more than a wrong shade: gold is not lemon, wine is not brown
const FINE := 5                    # so many samples each way for one pixel

static var _made := {}             # what was made or read, by team and place; null where there is none

static func forget() -> void:
	_made.clear()

## [the original club whose picture it is or -1, its changed colours, the own picture or null]
static func pick(team: int, roster_set: int, place: String, palette: PackedColorArray) -> Array:
	var own := RosterSets.logo_index(team, roster_set)
	var pack := RosterPacks.of(roster_set)
	for looks: RosterPacks.Pack in RosterPacks.looks_of(roster_set):
		var new := _of_looks(looks, pack, team, roster_set, place, palette)
		if new != null:
			return [-1, {}, new]
	if pack == null or team < 0 or team >= pack.teams.size():
		return [own, {}, null]
	var code: String = pack.teams[team].code
	var row: Dictionary = pack.classic.get(code, {})
	var key := "%s %s %s" % [pack.dir, code, place]
	if row.has(place):
		if not _made.has(key):
			_made[key] = read(row[place], place)
		if _made[key] != null:
			return [-1, {}, _made[key]]
	if row.has("like"):
		return [row.like, row.get("swap", {}), null]
	if own >= 0:
		return [own, {}, null]
	if not _made.has(key):
		var file := Crests.find(Wardrobe.pick(team, roster_set, 0)[2], false)
		var real: Image = Crests._read(file) if file != "" else null
		_made[key] = make(real, place, palette) if real != null else null
	return [-1, {}, _made[key]]

## What a pack of only looks has for the team: its small picture, or one that is made from its logo. null without one
static func _of_looks(looks: RosterPacks.Pack, pack: RosterPacks.Pack, team: int, roster_set: int, place: String, palette: PackedColorArray) -> Image:
	var codes: Array = pack.teams.map(func(t: Dictionary) -> String: return t.code) if pack != null else PackBuild.rules().originals
	if team < 0 or team >= codes.size():
		return null
	var key := "%s %s %s" % [looks.dir, codes[team], place]
	if not _made.has(key):
		_made[key] = read(looks.classic.get(codes[team], {}).get(place), place)
		var file := Crests.find(Wardrobe.pick(team, roster_set, 0)[2] if pack != null else Crests.ORIGINAL + codes[team], false)
		if _made[key] == null and file.begins_with(looks.dir):
			var real := Crests._read(file)
			_made[key] = make(real, place, palette) if real != null else null
	return _made[key]

## A picture of a pack; null for one that is none or too large
static func read(text, place: String) -> Image:
	if not text is String or text.length() > 1 << 16:
		return null
	var data := Marshalls.base64_to_raw(text)
	var side := PackInstall.picture_side(data, "png")
	var img := Image.new()
	if side < 1 or side > 110 or img.load_png_from_buffer(data) != OK:
		return null
	if img.get_width() > MOST[place].x or img.get_height() > MOST[place].y:
		return null
	img.convert(Image.FORMAT_RGBA8)
	return img

## The rink with the logo of its team. `files`: GameFiles
static func rink(shape: Shpi.Shape, files: Node, team: int, roster_set: int, palette: PackedColorArray) -> Image:
	var found := pick(team, roster_set, "ice", palette)
	var club: int = found[0]
	var til := PackedByteArray()
	var places := PackedByteArray()
	if club >= 0 and club < Tables.rink_tile_names.size():
		var name := Tables.rink_tile_names[club].strip_edges()
		til = files.read_raw(name + ".til").duplicate()
		places = files.read_raw(name + ".map")
		for i in til.size() if not found[1].is_empty() else 0:
			til[i] = int(found[1].get(str(til[i]), til[i]))
	else:
		club = -1
	var img := RinkTiles.compose(shape, til, places, club, palette)
	if found[2] != null:
		var logo: Image = found[2]
		img.convert(Image.FORMAT_RGBA8)
		img.blend_rect(logo, Rect2i(Vector2i.ZERO, logo.get_size()), MIDDLE - logo.get_size() / 2)
	return img

## The logo for the pages between the periods: a shape in their colours, `raw` (CTBKGD). null without one
static func box(team: int, roster_set: int, bank: Shpi, raw: PackedByteArray) -> Shpi.Shape:
	var palette := PackedColorArray()
	for i in 256:
		palette.append(Color.from_rgba8(raw[i * 3] * 255 / 63, raw[i * 3 + 1] * 255 / 63, raw[i * 3 + 2] * 255 / 63))
	var found := pick(team, roster_set, "box", palette)
	if found[0] >= 0:
		return bank.find(Exe.str_ptr(NAMES + int(found[0]) * 4)) if bank != null else null
	if found[2] == null:
		return null
	var img: Image = found[2]
	var s := Shpi.Shape.new()
	s.name = "pack"
	s.width = img.get_width()
	s.height = img.get_height()
	s.center_x = s.width / 2
	s.center_y = s.height / 2
	s.transparent = 0xff
	s.pixels.resize(s.width * s.height)
	var near := Nearest.new(palette, 255)
	for y in s.height:
		for x in s.width:
			var c := img.get_pixel(x, y)
			s.pixels[y * s.width + x] = near.index(c) if c.a > .5 else 0xff
	return s

## The crest for the scoreboard: [the name of the original one or "", the own picture or null]
static func crest(info: Database.TeamInfo, palette: PackedColorArray) -> Array:
	if info == null or info.source < 0 or not RosterSets.is_known(info.roster_set) or (info.roster_set == RosterSets.ORIGINAL and RosterPacks.looks_of(RosterSets.ORIGINAL).is_empty()):
		return [info.abbrev if info != null else "", null]
	var found := pick(info.source, info.roster_set, "crest", palette)
	return [Exe.str_ptr(NAMES + int(found[0]) * 4) if found[0] >= 0 else "", found[2]]

# -------------------------------------------------------------------------------------------------
# from a real logo
# -------------------------------------------------------------------------------------------------

## The size of a small picture of a logo of this size
static func size_of(logo: Vector2i, place: String) -> Vector2i:
	var tall: float = SQUASH[place] * logo.y / logo.x
	var wide := minf(FIT[place].x, FIT[place].y / tall)
	return Vector2i(maxi(1, roundi(wide)), clampi(roundi(wide * tall), 1, FIT[place].y))

## On the ice and the scoreboard a pixel has one of the few colours of the logo: the one that covers most of it. A
## mixture would be mud at this size. The pages between the periods have larger ones, with soft edges like the originals.
static func make(logo: Image, place: String, palette: PackedColorArray) -> Image:
	var size := size_of(logo.get_size(), place)
	var out := Image.create_empty(size.x, size.y, false, Image.FORMAT_RGBA8)
	var big := logo.duplicate() as Image
	big.convert(Image.FORMAT_RGBA8)
	big.clear_mipmaps()
	big.fix_alpha_edges()
	if place == "box":
		big.resize(size.x, size.y, Image.INTERPOLATE_LANCZOS)
		var near := Nearest.new(palette, 255)
		for y in size.y:
			for x in size.x:
				var c := big.get_pixel(x, y)
				if c.a >= .5:
					out.set_pixel(x, y, palette[near.index(c)])
		return out
	big.resize(size.x * FINE, size.y * FINE, Image.INTERPOLATE_LANCZOS)
	var ours := _few(big, palette)
	var which := Nearest.new(ours, ours.size())
	for y in size.y:
		for x in size.x:
			var votes := PackedInt32Array()
			votes.resize(ours.size())
			var cover := 0
			var best := 0
			for j in FINE:
				for i in FINE:
					var c := big.get_pixel(x * FINE + i, y * FINE + j)
					if c.a >= .5:
						var k := which.index(c)
						cover += 1
						votes[k] += 1
						if votes[k] > votes[best]:
							best = k
			if cover * 2 >= FINE * FINE:
				out.set_pixel(x, y, ours[best])
	_tidy(out)
	return _rimmed(out) if place == "crest" else out

## The logo's own few colours, each as the nearest of the rink's. One that the rink has nothing like (the purple of
## old Los Angeles) stays, in the 64 steps of the VGA.
static func _few(img: Image, palette: PackedColorArray) -> PackedColorArray:
	var shared := palette.slice(0, SHARED)
	shared[95] = Color.BLACK       # magenta, for holes
	var near := Nearest.new(shared, SHARED, HUE)
	var share := {}
	var all := 0
	for y in range(0, img.get_height(), 2):
		for x in range(0, img.get_width(), 2):
			var c := img.get_pixel(x, y)
			if c.a < .9:
				continue
			all += 1
			var i := near.index(c)
			var mine := shared[i]
			if Nearest.lab(c, HUE).distance_to(Nearest.lab(mine, HUE)) > OWN:
				mine = Color.from_rgba8(roundi(c.r * 15) * 17, roundi(c.g * 15) * 17, roundi(c.b * 15) * 17)
			share[mine] = int(share.get(mine, 0)) + 1
	# the most common ones; edges between two colours make many that are rare, or close to one that is there
	var order := share.keys()
	order.sort_custom(func(a: Color, b: Color) -> bool: return share[a] > share[b])
	var out := PackedColorArray()
	for c: Color in order:
		if out.size() == 8 or share[c] < all * .012:
			break
		if not Array(out).any(func(o: Color) -> bool: return Nearest.lab(o).distance_to(Nearest.lab(c)) < .1):
			out.append(c)
	return out if not out.is_empty() else PackedColorArray([Color.BLACK])

## Specks of one or two pixels are trade marks and dust
static func _tidy(img: Image) -> void:
	for y in img.get_height():
		for x in img.get_width():
			if img.get_pixel(x, y).a > .5:
				var near := _around(img, Vector2i(x, y))
				if near.is_empty() or (near.size() == 1 and _around(img, near[0]).size() == 1):
					img.set_pixel(x, y, Color(0, 0, 0, 0))
					for n: Vector2i in near:
						img.set_pixelv(n, Color(0, 0, 0, 0))

## A light line round a crest whose edge is dark, as the scoreboard is dark too
static func _rimmed(img: Image) -> Image:
	var out := Image.create_empty(img.get_width() + 2, img.get_height() + 2, false, Image.FORMAT_RGBA8)
	out.blit_rect(img, Rect2i(Vector2i.ZERO, img.get_size()), Vector2i.ONE)
	var rim := []
	var edge := 0
	var dark := 0
	for y in out.get_height():
		for x in out.get_width():
			var near := _around(out, Vector2i(x, y))
			if out.get_pixel(x, y).a < .5:
				if not near.is_empty():
					rim.append(Vector2i(x, y))
			elif near.size() < 8:
				edge += 1
				dark += int(out.get_pixel(x, y).get_luminance() < .3)
	if dark * 2 > edge:
		for at: Vector2i in rim:
			out.set_pixelv(at, Color.from_rgba8(194, 194, 194))
	return out

static func _around(img: Image, at: Vector2i) -> Array:
	var out := []
	var area := Rect2i(Vector2i.ZERO, img.get_size())
	for dy in [-1, 0, 1]:
		for dx in [-1, 0, 1]:
			var p := at + Vector2i(dx, dy)
			if p != at and area.has_point(p) and img.get_pixelv(p).a > .5:
				out.append(p)
	return out

## The nearest of some colours as the eye sees it (OKLab). Remembers, as a logo has few colours.
class Nearest extends RefCounted:
	var _labs := PackedVector3Array()
	var _known := {}
	var _hue := 1.0

	func _init(colors: PackedColorArray, count: int, hue := 1.0) -> void:
		_hue = hue
		for i in count:
			_labs.append(lab(colors[i], hue))

	func index(c: Color) -> int:
		var key := int(c.r * 63) << 12 | int(c.g * 63) << 6 | int(c.b * 63)
		if not _known.has(key):
			var at := lab(c, _hue)
			var best := 0
			var far := INF
			for i in _labs.size():
				var d := at.distance_squared_to(_labs[i])
				if d < far:
					far = d
					best = i
			_known[key] = best
		return _known[key]

	static func lab(c: Color, hue := 1.0) -> Vector3:
		var l := c.srgb_to_linear()
		var a := pow(maxf(0.0, 0.4122 * l.r + 0.5363 * l.g + 0.0515 * l.b), 1 / 3.0)
		var b := pow(maxf(0.0, 0.2119 * l.r + 0.6807 * l.g + 0.1074 * l.b), 1 / 3.0)
		var d := pow(maxf(0.0, 0.0883 * l.r + 0.2817 * l.g + 0.6300 * l.b), 1 / 3.0)
		return Vector3(0.2105 * a + 0.7936 * b - 0.0041 * d,
			hue * (1.978 * a - 2.4286 * b + 0.4506 * d), hue * (0.0259 * a + 0.7828 * b - 0.8087 * d))
