extends SceneTree
# Turn the Stage 4B bake, with a light and a dark set of cels, into players.bin:
# one set for both teams, in compressed colours. tools/pack-hd.py runs this after
# it has copied the other files.
#   godot --headless --path . --script tools/pack-players.gd -- <bake's players.bin> <output>
const Tiles := preload("res://tools/hd_tiles.gd")
const Pages := preload("res://view/hd/pages.gd")
var stamp := ""
var pages := []
var rows := []

func _initialize():
	var args := OS.get_cmdline_user_args()
	if args.size() != 2 or not read(args[0]) or not share(args[1]):
		push_error("Player pack failed")
		quit(1)
		return
	quit()

# The bake's own format: RGBA and RGB pages in FastLZ, then the rows.
func read(path: String) -> bool:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return false
	stamp = f.get_line()
	var count := f.get_32()
	if stamp.length() != 64 or count < 1 or count > 128:
		return false
	for n in count:
		var w := f.get_32()
		var h := f.get_32()
		var pair := []
		for channels in [4, 3]:
			var data := f.get_buffer(f.get_32()).decompress(w * h * channels, FileAccess.COMPRESSION_FASTLZ)
			if data.size() != w * h * channels:
				return false
			pair.append(Image.create_from_data(w, h, false, Image.FORMAT_RGBA8 if channels == 4 else Image.FORMAT_RGB8, data))
		pages.append(pair)
	var found = f.get_var()
	f.get_64()
	if not found is Array or f.get_line() != stamp:
		return false
	rows = found
	return true

func name_of(tex: AtlasTexture) -> String:
	return tex.atlas.resource_path.get_file() + ":%d,%d" % [tex.region.position.x, tex.region.position.y]

func share(path: String) -> bool:
	# Twins must be the same frame of the same motion, not just alike in name.
	var geometry: HdPack = load("res://view/hd/geometry.gd").open()
	if geometry == null:
		return false
	var goalies := {}
	var pairs := []
	for f in geometry.patches[1]:
		pairs.append([f, geometry.banks[0][f][0], geometry.banks[1][f][0]])
	for f in geometry.motion.samples:
		for tick in geometry.motion.samples[f]:
			var both = geometry.motion.samples[f][tick]
			pairs.append([f, both[0][0], both[1][0]])
	for p in pairs:
		if Tiles.twin(name_of(p[2])) != name_of(p[1]) or p[1].region.size != p[2].region.size:
			push_error("The two sets differ in frame %d" % p[0])
			return false
		if (p[0] >= 406 and p[0] <= 553) or (p[0] >= 978 and p[0] <= 1071):
			goalies[name_of(p[2])] = true
	if is_instance_valid(geometry.bowl.layer):
		geometry.bowl.layer.free()
	var light := {}
	for r in rows:
		if Tiles.twin(r[0]) == "":
			light[[r[0], r[4]]] = r
	var tiles := []
	var known := {}     # [page, rect] -> tile
	var used := []      # the tile of each row
	var shared := 0
	var redyed := 0
	for r in rows:
		var twin = light.get([Tiles.twin(r[0]), r[4]])
		if twin != null:
			shared += 1
			r[3] = twin[3]
		var from: Array = twin if twin != null else r
		var id := [from[1], from[2]]
		if not known.has(id):
			known[id] = tiles.size()
			var tile := []
			for image in pages[from[1]]:
				tile.append(image.get_region(Rect2i(from[2])))
			if Tiles.twin(from[0]) != "":
				redyed += 1
				Tiles.undye(tile, goalies.has(from[0].get_slice("@", 0)) or from[0].ends_with("@keeper"))
			tiles.append(tile)
		used.append(known[id])
	var before := pages.size()
	pages.clear()
	var made := Tiles.compose(tiles)
	if made.is_empty():
		return false
	for n in rows.size():
		var place: Array = made[1][used[n]]
		rows[n][1] = place[0]
		rows[n][2] = Rect2(place[1], tiles[used[n]][0].get_size())
	if not Pages.write(path, stamp, made[0], rows):
		return false
	print("Built %s: %d cels, %d of them shared and %d redyed, on %d pages instead of %d" % [path, rows.size(), shared, redyed, made[0].size(), before])
	return true
