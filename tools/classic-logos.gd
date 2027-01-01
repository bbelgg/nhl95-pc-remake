extends SceneTree
# Does the work of classic-logos.sh: -- <folder of the pack/> <folder of its logos or "">
const Crests := preload("res://view/hd/crests.gd")
const PLACES := ["ice", "box", "crest"]
const SCALE := 3

func _initialize() -> void:
	await process_frame
	var args := OS.get_cmdline_user_args()
	var dir: String = args[0]
	var files := root.get_node("GameFiles")
	var info = JSON.parse_string(FileAccess.get_file_as_string(dir + "pack.json"))
	var like = JSON.parse_string(FileAccess.get_file_as_string(dir + "classic/like.json")) if FileAccess.file_exists(dir + "classic/like.json") else {}
	if not info is Dictionary or not like is Dictionary:
		return _stop("pack.json or like.json cannot be read")
	var rink_colors: PackedColorArray = GamePalette.build(files.read_raw("rinkpal.qfs"), files.read_raw("homepals.bin"), files.read_raw("awaypals.bin"), 0, 1).colors
	var pages := Shpi.parse(files.read_bank("ctbkgd"))
	var raw := Screen8.shape_palette(pages.find("!pal"))
	var page_colors := PackedColorArray()
	for i in 256:
		page_colors.append(Color8(raw[i * 3] * 255 / 63, raw[i * 3 + 1] * 255 / 63, raw[i * 3 + 2] * 255 / 63))
	var rows := {}
	var made := 0
	for team: Dictionary in info.teams:
		var code: String = team.code
		var row := {}
		if like.has(code):
			var club := Tables.team_abbrev.find(str(like[code].get("like")))
			if club < 0:
				return _stop("like.json: no club %s in the original game" % like[code].get("like"))
			row["like"] = club
			if like[code].has("swap"):
				row["swap"] = like[code].swap
		for place: String in PLACES:
			var file := "%sclassic/%s-%s.png" % [dir, code, place]
			var wished: bool = place in like[code].get("make", []) if like.has(code) else not team.has("original")
			if not FileAccess.file_exists(file) and wished and args[1] != "":
				var logo := _logo(args[1], [info.tag, info.get("logos_also", "")], code)
				if logo != null:
					ClassicLogos.make(logo, place, rink_colors if place != "box" else page_colors).save_png(file)
					made += 1
			if FileAccess.file_exists(file):
				row[place] = Marshalls.raw_to_base64(FileAccess.get_file_as_bytes(file))
				if ClassicLogos.read(row[place], place) == null:
					return _stop("%s is no PNG of at most %d x %d pixels" % [file, ClassicLogos.MOST[place].x, ClassicLogos.MOST[place].y])
		if not row.is_empty():
			rows[code] = row
		elif not team.has("original"):
			print(code, ": no logo")
	var lines := []
	for code: String in rows:
		lines.append("\t\t%s: %s" % [JSON.stringify(code), JSON.stringify(rows[code])])
	FileAccess.open(dir + RosterPacks.CLASSIC, FileAccess.WRITE).store_string("{\n\t\"teams\": {\n%s\n\t}\n}\n" % ",\n".join(lines))
	_sheet(dir, info, rows, files, rink_colors, raw, pages)
	print("%d pictures made, %d teams in classic.json" % [made, rows.size()])
	print("CLASSIC LOGOS DONE")
	quit()

func _stop(why: String) -> void:
	printerr(why)
	quit(1)

static func _logo(folder: String, tags: Array, code: String) -> Image:
	for tag: String in tags:
		for ending: String in ["-light", ""]:
			for kind: String in [".svg", ".png", ".webp"]:
				var path := "%s/%s-%s%s%s" % [folder, tag, code, ending, kind]
				if tag != "" and FileAccess.file_exists(path):
					return Crests._read(path)
	return null

# All of them on the ice, on the page between the periods and on the scoreboard
func _sheet(dir: String, info: Dictionary, rows: Dictionary, files: Node, colors: PackedColorArray, raw: PackedByteArray, pages: Shpi) -> void:
	var number := int(info.set)
	var pack := RosterPacks.Pack.new()
	pack.dir = dir
	pack.tag = info.tag
	for team: Dictionary in info.teams:
		pack.teams.append({"code": team.code, "original": int(team.get("original", -1)), "swap": false})
		pack.palettes.append(0)
	RosterPacks._read_classic(FileAccess.get_file_as_string(dir + RosterPacks.CLASSIC), pack)
	RosterPacks._packs = {number: pack}     # its checksums come last
	var shown := range(pack.teams.size()).filter(func(t: int) -> bool: return rows.has(pack.teams[t].code))
	if shown.is_empty():
		return
	var size := Vector2i(200, 104)
	var out := Image.create_empty(size.x * 3, size.y * ceili(shown.size() / 3.0), false, Image.FORMAT_RGBA8)
	var shape := Shpi.parse(files.read_bank("rink")).find("rink")
	var bank := Shpi.parse(files.read_bank("ctlogo"))
	var back := pages.find("bkgd")
	var page := Shpi.indexed_to_image(back.pixels, back.width, back.height, _colors(raw), -1)
	page.convert(Image.FORMAT_RGBA8)
	var board := Shpi.parse(files.read_bank("crests4"))
	var names := 0
	for t: int in shown:
		var at := Vector2i(names % 3 * size.x, names / 3 * size.y)
		names += 1
		var ice := ClassicLogos.rink(shape, files, t, number, colors)
		ice.convert(Image.FORMAT_RGBA8)
		out.blit_rect(ice, Rect2i(154, 286, 76, 68), at)
		out.blit_rect(page, Rect2i(8, 30, 110, 100), at + Vector2i(80, 2))
		var s := ClassicLogos.box(t, number, bank, raw)
		if s != null:
			var logo := Shpi.indexed_to_image(s.pixels, s.width, s.height, _colors(raw), 255)
			out.blend_rect(logo, Rect2i(Vector2i.ZERO, logo.get_size()), at + Vector2i(135 - s.center_x, 52 - s.center_y))
		out.fill_rect(Rect2i(at + Vector2i(4, 74), Vector2i(36, 28)), Color8(32, 32, 32))
		var team := Database.TeamInfo.new()
		team.roster_set = number
		team.source = t
		var crest := ClassicLogos.crest(team, colors)
		if crest[1] != null:
			out.blend_rect(crest[1], Rect2i(Vector2i.ZERO, crest[1].get_size()), at + Vector2i(6, 76))
		elif crest[0] != "" and board.find(crest[0]) != null:
			out.fill_rect(Rect2i(at + Vector2i(6, 76), Vector2i(32, 24)), Color8(60, 60, 60))      # the original's, in the team's colors
	out.resize(out.get_width() * SCALE, out.get_height() * SCALE, Image.INTERPOLATE_NEAREST)
	out.save_png("res://tmp/classic-logos-%s.png" % info.id)

static func _colors(raw: PackedByteArray) -> PackedColorArray:
	var out := PackedColorArray()
	for i in 256:
		out.append(Color8(raw[i * 3] * 255 / 63, raw[i * 3 + 1] * 255 / 63, raw[i * 3 + 2] * 255 / 63))
	return out
