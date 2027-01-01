extends SceneTree
# A picture of a pack's teams: home and away with their logos and codes, to check against photos of the season.
# It needs the HD graphics and a screen.
#   $(tools/find-godot.sh) --path . --script tools/kit-sheet.gd -- <id or folder of the pack> <out.png>
# "original" in place of the pack draws the teams of 1994-95. tools/team-colors.py picture does the same.
const ACROSS := 3
const BACK := Color(.62, .66, .72)

func _initialize() -> void:
	root.set_flag(Window.FLAG_NO_FOCUS, true)
	run.call_deferred()

func run() -> void:
	# loaded here, as the autoloads that they use are not there before
	var Preview = load("res://frontend/KitPreview.gd")
	var Crests = load("res://view/hd/crests.gd")
	var Wardrobe = load("res://view/hd/wardrobe.gd")
	var args := OS.get_cmdline_user_args()
	if args.size() != 2:
		push_error("-- <id or folder of the pack> <out.png>")
		quit(2)
		return
	if DirAccess.dir_exists_absolute(args[0]):
		var dir := ProjectSettings.globalize_path(args[0]) if args[0].is_absolute_path() else ProjectSettings.globalize_path("res://").path_join(args[0])
		RosterPacks.places = [dir.trim_suffix("/").get_base_dir() + "/"]
		RosterPacks.refresh()
		args[0] = dir.trim_suffix("/").get_file()
	var pack: RosterPacks.Pack = null
	for p: RosterPacks.Pack in RosterPacks.all().values():
		pack = p if p.id == args[0] or p.dir.trim_suffix("/").get_file() == args[0] else pack
	if args[0] == "original":
		pack = RosterPacks.Pack.new()
		pack.name = "NHL 94-95"
		for code: String in load("res://view/hd/styles.gd").KITS.keys().slice(0, 26):
			pack.teams.append({"code": code})
			pack.kits[code] = {}
	if pack == null or Preview._model() == null:
		push_error("No pack %s, or no HD graphics: %s" % [args[0], RosterPacks.problems])
		quit(1)
		return
	var men: SubViewport = Preview.new()
	root.add_child(men)
	men._build()
	men._size_for(400, 1.0)
	var size := men.size + Vector2i(150, 0)
	var page := SubViewport.new()
	page.size = Vector2i(size.x * ACROSS, size.y * ceili(pack.teams.size() / float(ACROSS)))
	page.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(page)
	var ground := ColorRect.new()
	ground.size = page.size
	ground.color = BACK
	page.add_child(ground)
	for t in pack.teams.size():
		var at := Vector2(t % ACROSS * size.x, t / ACROSS * size.y)
		for side in 2:
			men.wear(side, [t, pack.number, side], null)
		men.render_target_update_mode = SubViewport.UPDATE_ONCE
		await process_frame
		await process_frame
		await RenderingServer.frame_post_draw
		_picture(page, ImageTexture.create_from_image(men.get_texture().get_image()), Rect2(at, men.size))
		var worn: Array = Wardrobe.pick(t, pack.number, 0)
		for dark in 2:
			var patch := ColorRect.new()
			patch.position = at + Vector2(men.size.x - 10, 40 + dark * 150)
			patch.size = Vector2(150, 140)
			patch.color = Color(.1, .12, .18) if dark else Color.WHITE
			page.add_child(patch)
			_picture(page, Crests.board(worn[2], worn[0], null, null) if dark == 1 else Crests.make(worn[2], worn[0], false, null, null), Rect2(patch.position + Vector2(8, 8), Vector2(134, 124)))
		var text := Label.new()
		text.text = "%s%s" % [pack.teams[t].code, "" if pack.kits.has(pack.teams[t].code) else "  (1994-95 kit)"]
		text.position = at + Vector2(10, 4)
		text.add_theme_font_size_override("font_size", 26)
		text.add_theme_color_override("font_color", Color.BLACK)
		page.add_child(text)
	await process_frame
	await process_frame
	await RenderingServer.frame_post_draw
	var ok := page.get_texture().get_image().save_png(args[1]) == OK
	print("%d teams of %s, %s" % [pack.teams.size(), pack.name, args[1]] if ok else "Not written: " + args[1])
	quit(0 if ok else 1)

func _picture(on: Node, texture: Texture2D, box: Rect2) -> void:
	if texture == null:
		return
	var view := TextureRect.new()
	view.texture = texture
	view.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	view.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	view.position = box.position
	view.size = box.size
	on.add_child(view)
