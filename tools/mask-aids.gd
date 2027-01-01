extends SceneTree
# Small helps for making goalies' masks (docs/GOALIE-MASKS.md). tools/masks.sh starts them:
#   goalies <pack>                                 the goalies of the pack, the best first, and who has a mask
#   sheet <out.png> <photo>...                     many photos in rows of eight, with their numbers in the order of the list it prints
#   crop <out.png> <photo> <x> <y> <size>          a square of a photo, 500 pixels wide, with a line at each tenth of it
#   match <pack> <home> <away> <out folder> [name] both goalies in a match that the computer plays: the plain mask above, his own below.
#                                                  Teams by their codes. With a name the visitors' goalie wears that man's mask: for a second goalie
# <pack> is its folder, or "original" for NHL 94-95. match needs the HD graphics and a screen.
const CELL := Vector2i(220, 300)
const ROW := 8

func _initialize() -> void:
	var a := OS.get_cmdline_user_args()
	match Array(a.slice(0, 1)):
		["goalies"]: goalies(a[1])
		["sheet"]: sheet(a[1], a.slice(2))
		["crop"]: crop(a[1], a[2], Rect2i(int(a[3]), int(a[4]), int(a[5]), int(a[5])))
		["match"]:
			play.call_deferred(a)
			return
	quit()

static func of(pack: String) -> String:
	return "res://assets/original_gamefiles" if pack == "original" else pack

static func masks_of(pack: String) -> Dictionary:
	var file := ("res://private" if pack == "original" else pack).path_join("masks/masks.json")
	return JSON.parse_string(FileAccess.get_file_as_string(file)).masks if FileAccess.file_exists(file) else {}

func goalies(pack: String) -> void:
	var names := {}
	for f in DirAccess.get_files_at(of(pack)):
		names[f.to_lower()] = of(pack).path_join(f)
	var all: Array = ["teams.db", "key.db", "att.db"].map(func(f: String) -> PackedByteArray: return FileAccess.get_file_as_bytes(names[f]))
	var db = load("res://loaders/Database.gd").open(all[0], all[1], all[2])
	var have := masks_of(pack)
	var rows := []
	for t in db.team_count():
		var team = db.load_team(t)
		for i in team.goalies.size():
			var man = team.goalies[i]
			if man != null:
				var r: Array = Array(man.ratings)
				rows.append([[1, 2, 3, 4, 7, 10, 11].reduce(func(sum: int, k: int) -> int: return sum + int(r[k]), 0), man.full_name(), team.abbrev.strip_edges(), i + 1])
	rows.sort_custom(func(p: Array, q: Array) -> bool: return p[0] > q[0])
	for row: Array in rows:
		print("%4d  %-22s %-4s goalie %d   %s" % [row[0], row[1], row[2], row[3], have.get(row[1].to_lower(), {}).get("shape", "-")])
	for called: String in have:
		if not rows.any(func(row: Array) -> bool: return called.get_slice(" (", 0) == row[1].to_lower()):
			print("NOT IN THE PACK: ", called)

static func picture(file: String) -> Image:
	var b := FileAccess.get_file_as_bytes(file)      # by what it is, as a downloaded .jpg may be something else
	var img := Image.new()
	if b.is_empty() or (img.load_jpg_from_buffer(b) if b[0] == 0xff else img.load_png_from_buffer(b) if b[0] == 0x89 else img.load_webp_from_buffer(b)) != OK:
		return null
	img.convert(Image.FORMAT_RGB8)
	return img

func sheet(to: String, files: PackedStringArray) -> void:
	var out := Image.create_empty(ROW * CELL.x, ceili(files.size() / float(ROW)) * CELL.y, false, Image.FORMAT_RGB8)
	for i in files.size():
		var img := picture(files[i])
		print("%3d  %s  %s" % [i + 1, files[i].get_file(), img.get_size() if img else "cannot be read"])
		if img:
			var k := minf(float(CELL.x) / img.get_width(), float(CELL.y) / img.get_height())
			img.resize(maxi(1, int(img.get_width() * k)), maxi(1, int(img.get_height() * k)), Image.INTERPOLATE_LANCZOS)
			out.blit_rect(img, Rect2i(Vector2i.ZERO, img.get_size()), Vector2i(i % ROW, i / ROW) * CELL)
	out.save_png(to)

func crop(to: String, file: String, place: Rect2i) -> void:
	var img := picture(file)
	var out := Image.create_empty(place.size.x, place.size.y, false, Image.FORMAT_RGB8)
	out.blit_rect(img, place, Vector2i.ZERO)
	out.resize(500, 500, Image.INTERPOLATE_CUBIC)
	for line in range(50, 500, 50):
		for at in range(0, 500, 6):
			out.set_pixel(line, at, Color.LIME if line == 250 else Color(0, .6, 1))
			out.set_pixel(at, line, Color.LIME if line == 250 else Color(0, .6, 1))
	out.save_png(to)
	print("a line is %.1f pixels of the photo from the next: x = %d + %.3f * X, y = %d + %.3f * Y" % [place.size.x / 10.0, place.position.x, place.size.x / 500.0, place.position.y, place.size.x / 500.0])

func play(a: PackedStringArray) -> void:
	var Sets = load("res://rosters/RosterSets.gd")
	var Masks = load("res://view/hd/masks.gd")
	root.set_flag(Window.FLAG_NO_FOCUS, true)
	root.size = Vector2i(2560, 1440)
	root.content_scale_size = Vector2i(384, 216)
	root.content_scale_mode = Window.CONTENT_SCALE_MODE_CANVAS_ITEMS
	root.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_KEEP
	seed(95)
	var number: int = 0 if a[1] == "original" else int(JSON.parse_string(FileAccess.get_file_as_string(a[1].path_join("pack.json"))).set)
	var db = Sets.exhibition_database(number)
	var teams := [a[2], a[3]].map(func(code: String) -> int: return range(db.team_count()).filter(func(t: int) -> bool: return db.load_team(t).abbrev.strip_edges() == code).front())
	var game = load("res://view/Main.tscn").instantiate()
	game.config = {"home": teams[0], "away": teams[1], "user1": 0, "user2": 0, "camera": 1, "period_length": 300, "anthem": false,
		"set_home": number, "set_away": number, "db_home": db, "db_away": db}
	game.hd_enabled = true
	root.add_child(game)
	game.glide = load("res://view/Glide.gd").new()
	game.apply_art()
	if game.hd_stage == null or not game.hd_stage.ready:
		push_error("no HD graphics")
		quit(1)
		return
	var live = null
	for holder in [game.hd_stage, game.hd_stage.get("baseline"), game.hd_stage.get("illustrated")]:
		if holder != null:
			for p in holder.get_property_list():
				var v = holder.get(p.name)
				if v is Object and v != null and "men" in v and "tiles" in v:
					live = v
	for n in 30:
		await process_frame
	const KEYS := ["own_mask", "mask_page", "birdcage", "shell_color", "cage_color"]
	const HALF := 116
	var both := range(12).filter(func(j: int) -> bool: return game.picture.entities[j].line_slot == 0)
	var shots := {}
	for j in both:
		shots[j] = []
	var next := 150
	while game.sim.step_count < 4200 and not game.sim.finished and shots[both[1]].size() < 4:
		await process_frame
		if game.sim.step_count < next:
			continue
		var at := func(j: int) -> Vector2: return live.men[j][0].get_global_transform_with_canvas().origin - Vector2(0, 22) * game.picture.close_up
		var here := both.filter(func(j: int) -> bool: return live.men[j][1].visible and Rect2(12, 14, 360, 160).has_point(at.call(j)) and shots[j].size() < 5)
		if here.is_empty():
			continue
		next = game.sim.step_count + 150
		var two := []
		var keep := {}
		for own in [false, true]:
			for j in here:
				var ink: ShaderMaterial = live.men[j][1].material_override
				if not own:
					if a.size() > 5 and j == both[1]:
						Masks.wear(ink, a[5], game.sim.teams[1].info)
					keep[j] = KEYS.map(func(k: String) -> Variant: return ink.get_shader_parameter(k))
				for k in KEYS.size():
					ink.set_shader_parameter(KEYS[k], keep[j][k] if own else null)
			await process_frame
			await RenderingServer.frame_post_draw
			two.append(root.get_texture().get_image())
		for j in here:
			var c := Vector2i(at.call(j) * root.size.x / 384.0) - Vector2i(HALF, HALF)
			shots[j].append(two.map(func(w: Image) -> Image:
				w.convert(Image.FORMAT_RGB8)
				return w.get_region(Rect2i(c.clamp(Vector2i.ZERO, w.get_size() - Vector2i(HALF, HALF) * 2), Vector2i(HALF, HALF) * 2))))
	for j in both:
		var side: int = both.find(j)
		print("%s: %d moments" % [[a[2], a[3]][side], shots[j].size()])
		if not shots[j].is_empty():
			var out := Image.create_empty(shots[j].size() * HALF * 2, HALF * 4, false, Image.FORMAT_RGB8)
			for i in shots[j].size():
				for row in 2:
					out.blit_rect(shots[j][i][row], Rect2i(0, 0, HALF * 2, HALF * 2), Vector2i(i, row) * HALF * 2)
			out.save_png(a[4].path_join("%s-%s.png" % [[a[2], a[3]][side].to_lower(), "home" if side == 0 else "away"]))
	await load("res://tests/hd/shutdown.gd").release(self, game)
	quit()
