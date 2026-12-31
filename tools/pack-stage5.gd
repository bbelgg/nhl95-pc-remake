extends SceneTree
# Merge the Stage 5D-5G pose sets into hd_pack/stage5, one validated pack with
# no overridden or duplicate cells. tools/pack-players.gd must run first.
#   godot --headless --path . --script tools/pack-stage5.gd -- <folder with 5d, 5d1, 5e, 5e1, 5e2, 5e3, 5f1, 5g>
# The output is local, game-derived artwork. Git and the exports leave it out.
const SETS := ["5d/refined", "5d1/refined", "5e/final", "5e1/final", "5e2/final", "5e3/team0", "5e3/team1", "5f1/final"]
# These replace poses of the sets before them, or a plain Stage 4B cel (~base).
const CORRECTIONS := ["5e1/final", "5f1/final"]
const OFFICIALS := 218  # every cel that shows one
# These Stage 4B cels are also shown outside the players on the ice: the penalty
# box, the bench doors and two goalie dives that reuse a later phase.
const SHARED := [382, 880, 881, 882, 883, 1070, 1071]
const EDGE := 2         # texels round a cell that the outline can sample
const Tiles := preload("res://tools/hd_tiles.gd")
const Pages := preload("res://view/hd/pages.gd")
var cels := {}          # id -> [colour, map, margins, pivot, boots, order of its folder]
var native := {}

func _initialize():
	var args := OS.get_cmdline_user_args()
	if args.size() != 1 or not pack(args[0]):
		push_error("Stage 5 pack failed")
		quit(1)
		return
	quit()

func read(path: String):
	return JSON.parse_string(FileAccess.get_file_as_string(path))

func crop(page: Image, rect: Rect2i) -> Image:
	var tile := Image.create(rect.size.x + EDGE * 2, rect.size.y + EDGE * 2, false, Image.FORMAT_RGBA8)
	var from := rect.grow(EDGE)
	var inside := from.intersection(Rect2i(Vector2i.ZERO, page.get_size()))
	tile.blit_rect(page, inside, inside.position - from.position)
	return tile

func load_set(folder: String, fixes: bool, turn: int) -> bool:
	var book = read(folder + "/skating/book.json")
	var margins = read(folder + "/skating/margins.json")
	var pivots = read(folder + "/pivots.json")
	var boots = read(folder + "/boots.json")
	if not (book is Dictionary and margins is Dictionary and pivots is Dictionary and boots is Dictionary):
		return false
	var pages := {}
	for id: String in book:
		var a: Array = book[id]
		var n := int(a[0])
		if not pages.has(n):
			var pair := [Image.load_from_file(folder + "/skating/color%d.png" % n), Image.load_from_file(folder + "/maps/uv%d.png" % n)]
			if pair[0] == null or pair[1] == null or pair[0].get_size() != pair[1].get_size():
				return false
			for img: Image in pair:
				img.convert(Image.FORMAT_RGBA8)
			pages[n] = pair
		var rect := Rect2i(int(a[1]), int(a[2]), int(a[3]), int(a[4]))
		var cel := [crop(pages[n][0], rect), crop(pages[n][1], rect), margins[id], pivots[id], boots[id], turn]
		var key := id.get_slice("#", 0)
		if fixes and key.ends_with("~base"):
			native[key.trim_suffix("~base")] = cel
		elif fixes and not cels.has(id):
			push_error("Correction without a pose: " + id)
			return false
		else:
			cels[id] = cel
	return true

func pack(source: String) -> bool:
	var base = read("res://hd_pack/manifest.json")
	if not base is Dictionary or not base.get("stamp") is String:
		push_error("Run tools/pack-players.gd first")
		return false
	for name in SETS:
		if not load_set(source.path_join(name), name in CORRECTIONS, SETS.find_custom(func(other): return other.get_slice("/", 0) == name.get_slice("/", 0))):
			push_error("Bad pose set " + name)
			return false
	# A pose always wins over the plain cel it was made from.
	for key in native.keys():
		if cels.has(key + "#0"):
			native.erase(key)
	share()
	var tiles := {}         # pixels -> tile
	var order := []
	var book := {"poses": {}, "native": {}}
	for table in [["poses", cels], ["native", native]]:
		for id in table[1]:
			var cel: Array = table[1][id]
			var hash := HashingContext.new()
			hash.start(HashingContext.HASH_SHA256)
			hash.update(var_to_bytes(cel[0].get_size()))
			hash.update(cel[0].get_data())
			hash.update(cel[1].get_data())
			var digest := hash.finish().hex_encode()
			if not tiles.has(digest):
				tiles[digest] = {"art": cel, "size": cel[0].get_size()}
				order.append(tiles[digest])
			book[table[0]][id] = {"tile": tiles[digest], "m": cel[2], "p": cel[3], "b": cel[4]}
	var made := Tiles.compose(order.map(func(tile): return tile.art.slice(0, 2)))
	if made.is_empty():
		return false
	for n in order.size():
		var tile: Dictionary = order[n]
		var at: Vector2i = made[1][n][1]
		tile.rect = [made[1][n][0], at.x + EDGE, at.y + EDGE, tile.size.x - EDGE * 2, tile.size.y - EDGE * 2]
	for name in book:
		for id in book[name]:
			var r: Dictionary = book[name][id]
			book[name][id] = r.tile.rect + [r.m, r.p, r.b]
	book["reverse"] = read(source.path_join("5d/refined/reverse.json"))
	var out := ProjectSettings.globalize_path("res://hd_pack/stage5")
	DirAccess.make_dir_recursive_absolute(out)
	var files := {}
	if not Pages.write(out + "/poses.bin", base.stamp, made[0], []):
		return false
	files["poses.bin"] = FileAccess.get_sha256(out + "/poses.bin")
	# The officials come ready on a page of their own.
	var men = read(source.path_join("5g/final/official.json"))
	var page := Image.load_from_file(source.path_join("5g/final/official.png"))
	if not men is Dictionary or men.size() != OFFICIALS or page == null:
		push_error("Bad officials in 5g/final")
		return false
	for id in men:
		var r: Array = men[id]
		if r.size() != 7 or r[6].size() != 2 or not Rect2i(Vector2i.ZERO, page.get_size()).encloses(Rect2i(r[0], r[1], r[2], r[3])):
			push_error("Bad official " + id)
			return false
	var ids: Array = men.keys()
	var spots := Tiles.arrange(ids.map(func(id): return Vector2i(men[id][2], men[id][3])))
	var sheets: Array = spots.pop_back()
	if sheets.size() != 1:
		push_error("The officials need more than one page")
		return false
	page.convert(Image.FORMAT_RGBA8)
	var sheet := Image.create(sheets[0].x, sheets[0].y, false, Image.FORMAT_RGBA8)
	for n in ids.size():
		var r: Array = men[ids[n]]
		sheet.blit_rect(page, Rect2i(r[0], r[1], r[2], r[3]), spots[n][1])
		r[0] = spots[n][1].x
		r[1] = spots[n][1].y
	if sheet.save_png(out + "/official.png") != OK or not write(out + "/official.json", JSON.stringify(men)):
		return false
	for name in ["official.png", "official.json"]:
		files[name] = FileAccess.get_sha256(out + "/" + name)
	if not keep(base.stamp, book, out + "/kept.bin"):
		push_error("Could not repack the Stage 4B cels")
		return false
	files["kept.bin"] = FileAccess.get_sha256(out + "/kept.bin")
	if not write(out + "/book.json", JSON.stringify(book)):
		return false
	files["book.json"] = FileAccess.get_sha256(out + "/book.json")
	# The separate pages of the first format.
	for name in DirAccess.get_files_at(out):
		if not files.has(name) and name.ends_with(".png") and (name.begins_with("color") or name.begins_with("uv")):
			DirAccess.remove_absolute(out + "/" + name)
	# The manifest goes last: an interrupted build stays invalid.
	if not write(out + "/manifest.json", JSON.stringify({"version": 2, "base": base.stamp, "files": files}, "  ")):
		return false
	print("Built %s: %d poses, %d native, %d tiles, %d page pairs" % [out, cels.size(), native.size(), order.size(), made[0].size()])
	return true

# The Stage 4B cels that Stage 5 still shows, on fewer pages in the format of
# players.bin. The others keep their row, with page -1 and no pixels.
func keep(stamp: String, book: Dictionary, path: String) -> bool:
	var geometry: HdPack = load("res://view/hd/geometry.gd").open()
	if geometry == null:
		return false
	var needed := {}
	for f in SHARED:
		for side in 2:
			var shown := [geometry.banks[side][f][0]]
			for tick in geometry.motion.samples.get(f, {}):
				shown.append(geometry.motion.samples[f][tick][side][0])
			for tex in shown:
				needed[tex.atlas.resource_path.get_file() + ":%d,%d" % [tex.region.position.x, tex.region.position.y]] = true
	if is_instance_valid(geometry.bowl.layer):
		geometry.bowl.layer.free()
	var drawn := {}
	for id in book.poses:
		drawn[id.get_slice("#", 0)] = true
	for id in book.native:
		drawn[id] = true
	HdAssets.stamp = stamp
	var bank = load("res://view/hd/atlas.gd").new()
	if not bank.read(HdAssets.root + "/players.bin", false):
		return false
	var found := Tiles.gather(bank, func(key: String) -> bool: return not drawn.has(key) or needed.has(key.get_slice("@", 0)))
	var pages: Array = found[0]
	var rows: Array = found[1]
	if not Pages.write(path, stamp, pages, rows):
		return false
	print("Kept %d of %d Stage 4B cels on %d pages instead of %d" % [found[2], rows.size(), pages.size(), bank.pages.size()])
	return true

# Both teams use the light set. A dark pose takes the cel of its light twin. One
# without a twin, or drawn later than it, keeps its own with the dye taken out.
func share() -> void:
	var count := [0, 0, 0]
	for table in [cels, native]:
		for id: String in table:
			var twin := Tiles.twin(id)
			if twin == "":
				continue
			var cel: Array = table[id]
			if table.has(twin) and table[twin][5] >= cel[5]:
				table[id] = table[twin]
				count[0] += 1
			else:
				count[2 if table.has(twin) else 1] += 1
				Tiles.undye(cel, false)
	print("Shared %d dark poses, redyed %d without a twin and %d newer than it" % count)

func write(path: String, text: String) -> bool:
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return false
	f.store_string(text)
	f.close()
	return true
