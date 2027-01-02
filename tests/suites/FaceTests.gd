extends "res://tests/TestSuite.gd"
## The players' own faces from photos (view/hd/faces.gd, tools/faces.sh), and the goalies' masks (view/hd/masks.gd, tools/masks.sh)
const Faces := preload("res://view/hd/faces.gd")
const Masks := preload("res://view/hd/masks.gd")
const Mold := preload("res://tools/masks.gd")

func face_tests() -> void:
	var before = Faces._book
	var ink := ShaderMaterial.new()
	ink.shader = preload("res://view/hd/live.gdshader")
	var page := ImageTexture.create_from_image(Image.create(4, 4, false, Image.FORMAT_RGBA8))
	Faces._book = {"some body": {"file": "test-face", "skin": "#ff8000", "hair": "#000000", "brow": "none", "look": "1 -1 0 0 0.5 0 0 2", "locks": "1.0"}, "no picture": {"file": "test-gone", "skin": "#ff8000"}}
	Faces._pictures["test-face"] = page
	Faces._pictures["test-gone"] = null
	Faces.wear(ink, "Some Body")
	if ink.get_shader_parameter("own_face") != true or ink.get_shader_parameter("face") != page:
		fail("face: a man with a photo does not wear it")
	if not (ink.get_shader_parameter("skin_color") as Vector3).is_equal_approx(Vector3(1, 128 / 255.0, 0)):
		fail("face: wrong skin")
	if ink.get_shader_parameter("brow_color") != null:
		fail("face: a color that is none was used")
	if ink.get_shader_parameter("look") != Vector4(1, -1, 0, 0) or ink.get_shader_parameter("gaze") != Vector4(.5, 0, 0, 2) or ink.get_shader_parameter("locks") != 1.0:
		fail("face: wrong proportions or hair")
	if not Faces.has("Some Body") or Faces.has("Any Other") or Faces.has("No Picture"):
		fail("face: wrong answer to who has one")
	if Faces.photo("Some Body") != null:
		fail("face: a photo for the goal card from nowhere")
	Faces._book["some body"]["photo"] = "test-face"
	if Faces.photo("Some Body") != page or Faces.photo("Any Other") != null:
		fail("face: wrong photo on the goal card")
	# No visor over a face of his own; everybody else as before.
	const Live := preload("res://view/hd/live.gd")
	for n in 20:
		var called := "Test Man %d" % n
		Faces._book[called.to_lower()] = {"file": "test-face"}
		if Live.wears_visor(called):
			fail("face: %s has a visor over it" % called)
		Faces._book.erase(called.to_lower())
		if Live.wears_visor(called) != (called.to_lower().md5_buffer()[0] < 179):
			fail("face: the visor of %s changed" % called)
	# A photo too poor for a face: the goal card, his skin and his hair, and the usual face with its visor.
	Faces._book["poor photo"] = {"photo": "test-face", "skin": "#ff8000", "hair": "#000000", "locks": "1.0"}
	Faces.wear(ink, "Poor Photo")
	if ink.get_shader_parameter("own_face") != false or ink.get_shader_parameter("look") != null or Faces.has("Poor Photo") or Faces.photo("Poor Photo") != page:
		fail("face: a poor photo is used as a face, or not on the goal card")
	if ink.get_shader_parameter("skin_color") == null or ink.get_shader_parameter("locks") != 1.0:
		fail("face: a man with a poor photo lost his skin or hair")
	Faces._book.erase("poor photo")
	# The next man in the same place has nothing of him.
	for called in ["Any Other", "No Picture"]:
		Faces.wear(ink, "Some Body")
		Faces.wear(ink, called)
		if ink.get_shader_parameter("own_face") != false:
			fail("face: %s wears another man's face" % called)
		if ink.get_shader_parameter("locks") != 0.0:
			fail("face: %s has another man's hair" % called)
		for part in ["skin_color", "hair_color", "brow_color", "iris_color", "look", "gaze"]:
			if ink.get_shader_parameter(part) != null:
				fail("face: %s keeps another man's %s" % [called, part])
	Faces._pictures.erase("test-face")
	Faces._pictures.erase("test-gone")
	Faces._book = before
	_pack_faces()

## A pack's own faces: for its teams only, before the general ones, by team where two men share a name
func _pack_faces() -> void:
	const PLACE := "user://face_packs/"
	var from: String = RosterPacks.places[0] + "intl2627/"
	var to := PLACE + "intl2627/"
	DirAccess.make_dir_recursive_absolute(to + "faces")
	for file in DirAccess.get_files_at(from):
		DirAccess.copy_absolute(from + file, to + file)
	var look := func(shade: float, file: String) -> void:
		var img := Image.create_empty(4, 4, false, Image.FORMAT_RGBA8)
		img.fill(Color(shade, 0, 0))
		img.save_png(to + "faces/" + file)
	look.call(1.0, "a.png")
	look.call(0.5, "b.png")
	var f := FileAccess.open(to + "faces/faces.json", FileAccess.WRITE)
	f.store_string(JSON.stringify({"version": 1, "faces": {"some body": {"file": "a.png", "photo": "b.png", "look": "9 nan 0 0 0 0 0 0"},
		"some body (fin)": {"file": "b.png"}, "up there": {"file": "../../../a.png"}, "gone": {"file": "none.png"}, "odd": 5,
		"old man": {"photo": "b.png", "skin": "#ff8000"}, "two men (can)": {"photo": "b.png"},
		"taken out": {"none": true}, "card only": {"none": true, "photo": "b.png", "skin": "#ff8000"}}}))
	f.close()
	var places := RosterPacks.places
	RosterPacks.places = [PLACE, places[0]]
	RosterPacks.refresh()
	var before = Faces._book
	Faces.refresh()
	Faces._book = {"some body": {"file": "general"}, "old man": {"file": "general"}, "two men": {"file": "general"},
		"taken out": {"file": "general", "photo": "general"}, "card only": {"file": "general"}}
	var general := ImageTexture.create_from_image(Image.create_empty(4, 4, false, Image.FORMAT_RGBA8))
	Faces._pictures["general"] = general
	var team := func(set_number: int, t: int) -> Database.TeamInfo: return RosterSets.exhibition_database(set_number).load_team(t)
	var can: Database.TeamInfo = team.call(4, 0)
	var fin: Database.TeamInfo = team.call(4, 2)
	var other: Database.TeamInfo = team.call(0, 0)
	var ink := ShaderMaterial.new()
	ink.shader = preload("res://view/hd/live.gdshader")
	var red := func(called: String, of) -> float:
		Faces.wear(ink, called, of)
		var page = ink.get_shader_parameter("face")
		return -1.0 if page == null else (0.0 if page == general else page.get_image().get_pixel(0, 0).r)
	for row in [["Some Body", can, 1.0], ["Some Body", fin, 0.5], ["Some Body", other, 0.0], ["Some Body", null, 0.0], ["Old Man", can, 0.0], ["Two Men", can, -1.0], ["Taken Out", can, -1.0], ["Card Only", can, -1.0], ["Taken Out", other, 0.0],
			["Gone", can, -1.0], ["Odd", can, -1.0], ["Up There", can, 1.0]]:
		if absf(red.call(row[0], row[1]) - row[2]) > 0.01:
			fail("face: %s of %s wears %s, not %s" % [row[0], row[1].abbrev if row[1] else "nobody", red.call(row[0], row[1]), row[2]])
	Faces.wear(ink, "Some Body", can)
	if ink.get_shader_parameter("look") != Vector4(2, 0, 0, 0):
		fail("face: a pack's proportions are not kept in bounds: %s" % ink.get_shader_parameter("look"))
	if Faces.photo("Some Body", can) == null or Faces.photo("Some Body", fin) != null or Faces.has("Gone", can) or Faces.photo("Old Man", can) == null \
			or Faces.photo("Taken Out", can) != null or Faces.photo("Card Only", can) == null or Faces.has("Card Only", can):
		fail("face: the wrong photo from a pack")
	# in a league of the pack's teams, wherever they are in it
	var l := League.assemble_league("FACES", RosterSets.mixed_league_sources({0: {"set": 0, "src": 0}, 1: {"set": 4, "src": 2}}, false), [0], true, Session.save_block(),
		Session.option_flags, false, MatchSettings.CAM_CLOSE, true, [0, 1], League.pinfo_create([0]), {"conf": 1, "div": 1, "cgames": 1, "dgames": 1})
	var db := RosterSets.league_database(l)
	if absf(red.call("Some Body", db.load_team(1)) - 0.5) > 0.01 or red.call("Some Body", db.load_team(0)) != 0.0:
		fail("face: a league's teams do not have the faces of their packs")
	Faces.refresh()
	Faces._book = before
	RosterPacks.places = places
	RosterPacks.refresh()
	preload("res://loaders/SafeFile.gd").erase(PLACE.trim_suffix("/"))
	print("faces: a pack's own are for its teams only")

## A goalie's own mask: for the teams of its set only, nothing of it on the next goalie, and a bad file harms nothing
func mask_tests() -> void:
	const PLACE := "user://mask_packs/"
	var from: String = RosterPacks.places[0] + "intl2627/"
	var to := PLACE + "intl2627/"
	DirAccess.make_dir_recursive_absolute(to + "masks")
	for file in DirAccess.get_files_at(from):
		DirAccess.copy_absolute(from + file, to + file)
	for row in [["a.png", 1.0], ["b.png", 0.5]]:
		var img := Image.create_empty(4, 4, false, Image.FORMAT_RGBA8)
		img.fill(Color(row[1], 0, 0))
		img.save_png(to + "masks/" + row[0])
	var write := func(text: String) -> void:
		var f := FileAccess.open(to + "masks/masks.json", FileAccess.WRITE)
		f.store_string(text)
		f.close()
		Faces.refresh()
	var places := RosterPacks.places
	RosterPacks.places = [PLACE, places[0]]
	RosterPacks.refresh()
	write.call(JSON.stringify({"version": 1, "masks": {"some body": {"file": "a.png", "shell": "#ff8000", "cage": "#00ff00", "shape": "mask"}, "some body (fin)": {"file": "b.png"},
		"up there": {"file": "../../../a.png"}, "gone": {"file": "none.png", "shell": "#0000ff"}, "odd": 5, "bird": {"shape": "helmet", "shell": "blue?"}}}))
	var team := func(set_number: int, t: int) -> Database.TeamInfo: return RosterSets.exhibition_database(set_number).load_team(t)
	var can: Database.TeamInfo = team.call(4, 0)
	var fin: Database.TeamInfo = team.call(4, 2)
	var ink := ShaderMaterial.new()
	ink.shader = preload("res://view/hd/live.gdshader")
	var red := func(called: String, of) -> float:
		Masks.wear(ink, called, of)
		var page = ink.get_shader_parameter("mask_page")
		if ink.get_shader_parameter("own_mask") != (page != null):
			fail("mask: %s is said to wear one, or not, wrongly" % called)
		return -1.0 if page == null else page.get_image().get_pixel(0, 0).r
	for row in [["Some Body", can, 1.0], ["Some Body", fin, 0.5], ["Some Body", team.call(0, 0), -1.0], ["Some Body", null, -1.0], ["Any Other", can, -1.0],
			["Gone", can, -1.0], ["Odd", can, -1.0], ["Up There", can, 1.0], ["Bird", can, -1.0]]:
		if absf(red.call(row[0], row[1]) - row[2]) > 0.01:
			fail("mask: %s of %s wears %s, not %s" % [row[0], row[1].abbrev if row[1] else "nobody", red.call(row[0], row[1]), row[2]])
	Masks.wear(ink, "Some Body", can)
	if ink.get_shader_parameter("shell_color") != Vector4(1, 128 / 255.0, 0, 1) or ink.get_shader_parameter("cage_color") != Vector4(0, 1, 0, 1) or ink.get_shader_parameter("birdcage") != false:
		fail("mask: wrong colors or shape")
	Masks.wear(ink, "Bird", can)
	if ink.get_shader_parameter("birdcage") != true or ink.get_shader_parameter("shell_color") != null or ink.get_shader_parameter("cage_color") != null:
		fail("mask: a helmet with a cage is none, or has the colors of the goalie before him")
	Masks.wear(ink, "Any Other", can)
	if ink.get_shader_parameter("birdcage") != false or ink.get_shader_parameter("own_mask") != false:
		fail("mask: another goalie's helmet stays")
	# in a league of the pack's teams
	var l := League.assemble_league("MASKS", RosterSets.mixed_league_sources({0: {"set": 0, "src": 0}, 1: {"set": 4, "src": 2}}, false), [0], true, Session.save_block(),
		Session.option_flags, false, MatchSettings.CAM_CLOSE, true, [0, 1], League.pinfo_create([0]), {"conf": 1, "div": 1, "cgames": 1, "dgames": 1})
	var db := RosterSets.league_database(l)
	if absf(red.call("Some Body", db.load_team(1)) - 0.5) > 0.01 or red.call("Some Body", db.load_team(0)) != -1.0:
		fail("mask: a league's teams do not have the masks of their packs")
	for bad in ["", "{", "[]", '{"version": 2, "masks": {"some body": {"file": "a.png"}}}', '{"version": 1, "masks": 3}']:
		write.call(bad)
		if red.call("Some Body", can) != -1.0:
			fail("mask: a bad list is used: " + bad)
	RosterPacks.places = places
	RosterPacks.refresh()
	Faces.refresh()
	preload("res://loaders/SafeFile.gd").erase(PLACE.trim_suffix("/"))

## The tool: an invented mask, drawn as a photo would show it, is found again and laid where the game reads it
func mask_tool_tests() -> void:
	var code := FileAccess.get_file_as_string("res://view/hd/live.gdshader")
	for same in ["MASK_SIZE=vec3(2.8,3.35,3.2)", "AHEAD=.5;", "AROUND=2.;", "vec2(at.x/2.25,(at.y+.50)/1.60)", "(at-vec3(0.,-.35,0.))/MASK_SIZE"]:
		if same not in code:
			fail("mask: the shader and tools/masks.gd do not agree: " + same)
	if Mold.SIZE != Vector3(2.8, 3.35, 3.2) or Mold.AHEAD != .5 or Mold.AROUND != 2.0 or Mold.CAGE != [Vector2(2.25, 1.60), -.50] or Mold.MIDDLE != Vector3(0, -.35, 0):
		fail("mask: tools/masks.gd and the shader do not agree")
	for d in [Vector3(0, 0, 1), Vector3(.6, .5, .6), Vector3(-.8, .1, .3), Vector3(0, 1, 0)]:
		if not Mold.way(Mold.place(d.normalized())).is_equal_approx(d.normalized()):
			fail("mask: a place of the picture is not where it was: %s" % d)
	var folder := ProjectSettings.globalize_path("user://mask_tool")
	DirAccess.make_dir_recursive_absolute(folder)
	# red on the left of the photo, blue on the right, a green crown, before a white wall
	var paint := func(d: Vector3) -> Color: return Color("#00a000") if d.y > .8 else (Color("#c00000") if d.x < 0 else Color("#0000c0"))
	for turn in [0.0, .5]:
		var s = Mold.Sight.new()
		s.of = [turn, .1, 0.0, 80.0, 90.0, log(18.0), log(Mold.TALL)]
		var ways: Basis = s.ways()
		var img := Image.create_empty(170, 190, false, Image.FORMAT_RGB8)
		img.fill(Color.WHITE)
		for y in 190:
			for x in 170:
				var o: Vector3 = ways.transposed() * Vector3((x + .5 - 80) / 18.0, (90 - y - .5) / 18.0 / Mold.TALL, 20) / Mold.SIZE
				var d: Vector3 = ways.transposed() * Vector3(0, 0, -1) / Mold.SIZE
				var b := o.dot(d) / d.dot(d)
				var root := b * b - (o.dot(o) - 1) / d.dot(d)
				if root > 0:
					img.set_pixel(x, y, paint.call(o + d * (-b - sqrt(root))))
		img.save_png(folder + "/photo.png")
		var points := {}
		for name: String in ["brow", "low", "left", "right"]:
			var q: Vector2 = s.rough(Mold.PLACES[name])
			points[name] = [q.x, q.y]
		points["top"] = [80, 90 - (Vector3(ways.x.y, ways.y.y, ways.z.y) * Mold.SIZE).length() * 18 * Mold.TALL]
		points["west"] = [80 - (Vector3(ways.x.x, ways.y.x, ways.z.x) * Mold.SIZE).length() * 18, 90]
		var found = Mold.find({"points": points})
		if found == null or absf(found.of[0] - turn) > .12 or absf(found.of[1] - .1) > .15:
			fail("mask: a photo from %.1f is taken for one from %s" % [turn, found.of.slice(0, 3) if found else null])
			continue
		var said := Mold.make({"shell": "#ffff00", "colors": {"#ff0000": ["#c00000"], "#0000ff": ["#0000c0"], "#00ff00": ["#00a000"], "#ffffff": ["#ffffff"]}, "photos": [{"file": "photo.png", "points": points, "blur": 1}]},
			folder, folder + "/flat.png", folder + "/look.png")
		if said != "" or not FileAccess.file_exists(folder + "/flat.png") or not FileAccess.file_exists(folder + "/look.png"):
			fail("mask: no picture was made: " + said)
			continue
		var flat := Image.load_from_file(folder + "/flat.png")
		for row in [[Vector3(-.3, .55, .75), Color.RED], [Vector3(.3, .55, .75), Color.BLUE], [Vector3(0, .93, .36), Color(0, 1, 0)], [Vector3(0, .2, -1), Color(1, 1, 0, 0)], [Vector3(0, -.05, 1), Color(1, 1, 0, 0)]]:
			var uv := Mold.place(row[0].normalized()) * Mold.SIDE
			if uv.x < Mold.SIDE and uv.y < Mold.SIDE and uv.x >= 0 and uv.y >= 0 and not flat.get_pixelv(Vector2i(uv)).is_equal_approx(row[1]):
				fail("mask: %s of a photo from %.1f is %s, not %s" % [row[0], turn, flat.get_pixelv(Vector2i(uv)), row[1]])
	if Mold.find({"points": {"brow": [1, 1], "low": [1, 9], "top": [1, 0]}}) != null:
		fail("mask: a photo without its edges is used")
	preload("res://loaders/SafeFile.gd").erase(folder)
