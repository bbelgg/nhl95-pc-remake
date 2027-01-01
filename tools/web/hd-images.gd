extends SceneTree
# The pictures that tools/web/pack-hd.py changes for the pack that players download:
#   -- logos <logos> <where they go>
#   -- small <hd_pack> <out>    hd/pack from a new large pack
# The live 3D men (view/hd/live.gd) cover nearly every painted one, so the painted cels keep their
# measures (the poses, feet and shadows come from these) but only the few that are seen keep pixels.
# Logos become PNG, because the web engine reads no SVG.
const Geometry := preload("res://view/hd/geometry.gd")
const Crests := preload("res://view/hd/crests.gd")
const Tiles := preload("res://tools/hd_tiles.gd")
const Pages := preload("res://view/hd/pages.gd")
const Originals := preload("res://tools/web/hd-originals.gd")
# The frames without a live man: the bench doors, which borrow 880-883 (view/hd/official.gd), and the
# penalty box. tests/hd/slim.gd plays matches and looks for a painted man who is seen and has no pixels.
const DOORS := [382, 880, 881, 882, 883]
# The referee has no live body in these (live.gd, judged()).
const REFEREE := [649, 690, 699, 700, 701, 702, 706, 707, 708, 709, 710, 713, 714, 787, 788, 789, 790, 791, 792,
	793, 794, 795, 796, 797, 798, 799, 800, 801, 802, 803, 804, 805, 806, 807, 808, 809, 810]

func _initialize() -> void:
	var a := OS.get_cmdline_user_args()
	var ok := a.size() == 3 and (marks(a[1], a[2] + "/") if a[0] == "logos" else men(a[2] + "/stage5/") and shared(a[2]))
	print("HD IMAGES ", "DONE" if ok else "FAILED")
	quit(0 if ok else 1)

func marks(from: String, to: String) -> bool:
	DirAccess.make_dir_recursive_absolute(to)
	for file in DirAccess.get_files_at(from):
		if "-" not in file or file == "in-use.png" or file.get_extension() not in ["svg", "png"]:
			continue
		# The game prefers the SVG of a pair.
		if file.ends_with(".png") and FileAccess.file_exists(from.path_join(file.get_basename() + ".svg")):
			continue
		if "-chest" in file:     # it keeps its margins and its size (crests.gd)
			var chest := Crests._open(from.path_join(file))
			if chest == null or chest.save_png(to + file.get_basename() + ".png") != OK:
				return false
			continue
		var mark := Crests._read(from.path_join(file))
		# Twice the size that crests.gd draws them at.
		if mark != null:
			var scale := 512.0 / maxi(mark.get_width(), mark.get_height())
			if scale < 1.0:
				mark.fix_alpha_edges()
				mark.resize(roundi(mark.get_width() * scale), roundi(mark.get_height() * scale), Image.INTERPOLATE_LANCZOS)
		if mark == null or mark.save_png(to + file.get_basename() + ".png") != OK:
			return false
	return true

func men(to: String) -> bool:
	var stamp: String = JSON.parse_string(FileAccess.get_file_as_string("res://hd_pack/manifest.json")).stamp
	var geometry: HdPack = Geometry.open()
	if geometry == null:
		return false
	var needed := {}
	for f in DOORS:
		for side in 2:
			var tex: AtlasTexture = geometry.banks[side][f][0]
			needed[tex.atlas.resource_path.get_file() + ":%d,%d" % [tex.region.position.x, tex.region.position.y]] = true
	if is_instance_valid(geometry.bowl.layer):
		geometry.bowl.layer.free()
	HdAssets.stamp = stamp
	var bank = load("res://view/hd/atlas.gd").new()
	if not bank.read(HdAssets.root + "/stage5/kept.bin", true):
		return false
	var found := Tiles.gather(bank, func(key: String) -> bool: return needed.has(key.get_slice("@", 0)))
	if found[2] < needed.size() or not Pages.write(to + "kept.bin", stamp, found[0], found[1]):
		return false
	print("Kept %d painted cels" % found[2])
	# Every pose is on one empty page.
	var none := Image.create_empty(4, 4, false, Image.FORMAT_RGBA8)
	none.compress(Image.COMPRESS_S3TC)
	if none.get_format() != Image.FORMAT_DXT5 or not Pages.write(to + "poses.bin", stamp, [[none, Image.create_empty(4, 4, false, Image.FORMAT_RGB8)]], []):
		return false
	var book: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(to + "book.json"))
	for table in ["poses", "native"]:
		for id in book[table]:
			for n in 3:
				book[table][id][n] = 0
	return write(to + "book.json", book)

# The sheets of the referee and of what both teams share: the official there is never seen, and the
# original game's own pictures come from the player's files (hd-originals.gd).
func shared(to: String) -> bool:
	var old: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(to + "/official.json"))
	return sheet(to + "/official", to + "/official.png", REFEREE.map(str)) \
		and sheet(to + "/stage5/official", to + "/stage5/official.png", REFEREE.map(str)) \
		and sheet(to + "/baked/shared", to + "/baked/shared-0.png",
			JSON.parse_string(FileAccess.get_file_as_string(to + "/baked/shared.json")).keys().filter(func(f): return not old.has(f)), 1, Originals.OWN)

# The cels of these frames on a smaller sheet; `at` is where a row has its x. The others lie beside
# the sheet, on its empty edge.
func sheet(rows_file: String, picture: String, keep: Array, at := 0, painted := []) -> bool:
	var rows: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(rows_file + ".json"))
	var page := Image.load_from_file(picture)
	if page == null:
		return false
	page.convert(Image.FORMAT_RGBA8)
	keep = keep.filter(func(f): return rows.has(f))
	var places := Tiles.arrange(keep.map(func(f): return Vector2i(rows[f][at + 2], rows[f][at + 3])))
	var sizes: Array = places.pop_back()
	if sizes.size() != 1:
		return false
	var small := Image.create_empty(sizes[0].x, sizes[0].y, false, Image.FORMAT_RGBA8)
	for f in rows:
		var r: Array = rows[f]
		var n := keep.find(f)
		if n >= 0:
			if painted.is_empty() or int(f) in painted:     # (else the place stays empty)
				small.blit_rect(page, Rect2i(r[at], r[at + 1], r[at + 2], r[at + 3]), places[n][1])
		r[at] = places[n][1].x if n >= 0 else sizes[0].x
		r[at + 1] = places[n][1].y if n >= 0 else 0
	print("%s: %d of %d" % [picture.get_file(), keep.size(), rows.size()])
	return small.save_png(picture) == OK and write(rows_file + ".json", rows)

func write(path: String, what: Dictionary) -> bool:
	var f := FileAccess.open(path, FileAccess.WRITE)
	return f != null and f.store_string(JSON.stringify(what))
