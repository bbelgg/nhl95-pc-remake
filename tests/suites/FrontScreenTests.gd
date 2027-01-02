extends "res://tests/TestSuite.gd"
## FrontScreenTests: split out of the former single-file tests/run_tests.gd.
## The runner (tests/run_tests.gd) calls the entry points in the original order.

## Fake FrontEnd for the Saved Games deletion dialog: message_dialog_buttons
## returns a programmed result instead of running the real event loop, and the
## dialog colour state + palette are observable so restoration can be asserted.
const Paper := preload("res://tests/suites/LockerRoomTests.gd").Paper

class _DelFe extends FrontEnd:
	var dialog_result := -1   # -1 Esc/cancel, 0 No, 1 Yes
	var msg_lines := []
	func message_dialog_buttons(lines: Array, list: Array, x: int = -1, y: int = -1) -> int:
		msg_lines = lines
		return dialog_result

## make a user://leagues/NAME.ext directory carrying the STATS/ and SUMMARY/
## sidecar subdirectories the real saved leagues and play-offs have.
func _sdel_make_dir(name: String, ext: String) -> String:
	var dir := "user://leagues/" + name + ext
	DirAccess.make_dir_recursive_absolute(dir)
	DirAccess.make_dir_recursive_absolute(dir.path_join("STATS"))
	DirAccess.make_dir_recursive_absolute(dir.path_join("SUMMARY"))
	var f := FileAccess.open(dir.path_join("GAME.SET"), FileAccess.WRITE)
	if f != null:
		f.store_buffer("test".to_ascii_buffer())
		f.close()
	return dir

func _sdel_remove(dir: String) -> void:
	League._remove_tree(dir)

## Saved Games deletion: leagues and play-offs with sidecar subdirectories must
## be removable, No/Esc must cancel, unrelated saves stay intact, and the dialog
## palette + colours are restored whether the user confirms or cancels.
func saved_game_delete_tests() -> void:
	var fe := _DelFe.new()
	fe.scr = Screen8.new()
	fe.ui = Ui.new()
	var ls := LeagueScreens.new(fe)
	var lg := _sdel_make_dir("SGDELLG", ".LP")
	var po := _sdel_make_dir("SGDELPO", ".PO")
	var keep := _sdel_make_dir("SGKEEPLG", ".LP")

	# 1: Yes deletes a user-created league
	fe.dialog_result = 1
	var r := await ls._league_name_prompt(2, "SGDELLG")
	if r != true:
		fail("saved delete: league Yes did not confirm")
	if DirAccess.dir_exists_absolute(lg):
		fail("saved delete: league directory was not removed")

	# 2: Yes deletes a user-created play-off
	fe.dialog_result = 1
	r = await ls._league_name_prompt(1, "SGDELPO")
	if r != true:
		fail("saved delete: play-off Yes did not confirm")
	if DirAccess.dir_exists_absolute(po):
		fail("saved delete: play-off directory was not removed")

	# 3: No cancels without deleting
	fe.dialog_result = 0
	r = await ls._league_name_prompt(2, "SGKEEPLG")
	if r != false:
		fail("saved delete: league No did not cancel")
	if not DirAccess.dir_exists_absolute(keep):
		fail("saved delete: league No removed the directory")

	# 4: Esc cancels without deleting
	fe.dialog_result = -1
	r = await ls._league_name_prompt(2, "SGKEEPLG")
	if r != false:
		fail("saved delete: league Esc did not cancel")
	if not DirAccess.dir_exists_absolute(keep):
		fail("saved delete: league Esc removed the directory")

	# 5: a nonexistent entry is not deleted; unrelated saves stay intact
	r = await ls._league_name_prompt(2, "SGNOPE")
	if r != false:
		fail("saved delete: nonexistent league confirmed")
	if not DirAccess.dir_exists_absolute(keep):
		fail("saved delete: unrelated save was removed")

	# 6: palette + dialog colours restored after a confirming dialog
	var pal := PackedByteArray()
	pal.resize(768)
	for i in 256:
		for c in 3:
			pal[i * 3 + c] = (i * 7) % 64
	fe.scr.setpalette(pal)
	var before := []
	var idxs := [0xf9, 0xfa, 0xf8, 0xf7, 0xf6]
	for idx in idxs:
		before.append(fe.scr.getpalette()[idx * 3])
	var keep_dlg := [fe.dlg_face, fe.dlg_light, fe.dlg_dark, fe.dlg_text, fe.dlg_shadow]
	var tmp := _sdel_make_dir("SGPAL", ".LP")
	fe.dialog_result = 1
	await ls._league_name_prompt(2, "SGPAL")
	var after := fe.scr.getpalette()
	var ok := true
	for i in 5:
		if after[idxs[i] * 3] != before[i]:
			ok = false
	if [fe.dlg_face, fe.dlg_light, fe.dlg_dark, fe.dlg_text, fe.dlg_shadow] != keep_dlg:
		ok = false
	if not ok:
		fail("saved delete: palette or dialog colours not restored after confirm")
	League._remove_tree(tmp)

	# 8 (cancel path): palette + colours restored after a cancelling dialog
	fe.scr.setpalette(pal)
	before = []
	for idx in idxs:
		before.append(fe.scr.getpalette()[idx * 3])
	keep_dlg = [fe.dlg_face, fe.dlg_light, fe.dlg_dark, fe.dlg_text, fe.dlg_shadow]
	tmp = _sdel_make_dir("SGPAL2", ".LP")
	fe.dialog_result = 0
	await ls._league_name_prompt(2, "SGPAL2")
	after = fe.scr.getpalette()
	ok = true
	for i in 5:
		if after[idxs[i] * 3] != before[i]:
			ok = false
	if [fe.dlg_face, fe.dlg_light, fe.dlg_dark, fe.dlg_text, fe.dlg_shadow] != keep_dlg:
		ok = false
	if not ok:
		fail("saved delete: palette or dialog colours not restored after cancel")
	if not DirAccess.dir_exists_absolute(tmp):
		fail("saved delete: cancel path deleted the directory")
	League._remove_tree(tmp)

	# cleanup the intentionally-kept test save
	League._remove_tree(keep)

	if DirAccess.dir_exists_absolute(lg) or DirAccess.dir_exists_absolute(po) \
			or DirAccess.dir_exists_absolute(keep):
		fail("saved delete: test save directories remain")
	print("saved games: league/play-off deletion, No/Esc cancel, unrelated saves intact, selection nav and palette restoration ok")

## the top profile masters menu navigation; reordering re-masters; the sole
## remaining profile cannot be deleted
func front_menumaster_tests() -> void:
	var saved := _save_actions()
	var top := ControllerProfiles.default_profile("Top")
	var second := ControllerProfiles.default_profile("Second")
	((top["actions"] as Dictionary)["a"] as Dictionary)["key"] = KEY_F5
	((second["actions"] as Dictionary)["a"] as Dictionary)["key"] = KEY_F6
	ControllerProfiles.apply_menu([top, second])
	if not InputMap.event_is_action(_key_event(KEY_F5), "menu_a"):
		fail("top profile key did not reach the menu transport")
		_restore_actions(saved)
		return
	if InputMap.event_is_action(_key_event(KEY_F6), "menu_a"):
		fail("second profile leaked into the menu transport")
		_restore_actions(saved)
		return
	ControllerProfiles.apply_menu([second, top])
	if not InputMap.event_is_action(_key_event(KEY_F6), "menu_a"):
		fail("reordered top profile did not master the menu transport")
		_restore_actions(saved)
		return
	var fm := FrontMenu.new(null)
	Input.action_press("menu_a")
	if fm.pressed_button() != 0:
		fail("menu did not report the A role for the master key")
		Input.action_release("menu_a")
		_restore_actions(saved)
		return
	Input.action_release("menu_a")
	var cs := ControlSetup.new()
	cs.profiles = [ControllerProfiles.default_profile("Only")]
	if cs.delete_press() != "refused" or cs.notice != "Cannot delete the last profile":
		fail("sole top profile was not protected from deletion")
		_restore_actions(saved)
		return
	_restore_actions(saved)
	print("front menumaster: top profile masters menu, sole top protected ok")

## the sheet's questions answered by the test
class _AskFe extends RefCounted:
	var ui := Ui.new()
	var sheet := self
	var answer := 0
	var asked := []
	func ask(lines: Array, _answers: Array) -> int:
		asked.append(lines)
		return answer

## the Controllers page's actions: deleting asks first and is saved, a new key is captured by one
## press (not by the typematic echo), saved at once and shown on the page
func front_syncpaint_tests() -> void:
	var saved := _save_actions()
	DirAccess.remove_absolute(PROFILES_TMP)
	var fe := _AskFe.new()
	var fm := FrontMenu.new(fe)
	fm.setup = ControlSetup.new()
	fm.setup.path = PROFILES_TMP
	fm.setup.profiles = [ControllerProfiles.default_profile("One"), ControllerProfiles.default_profile("Two")]
	fm.setup_action("special")
	if fe.asked.size() != 1 or not str(fe.asked[0]).contains("One") or fm.setup.profiles.size() != 2 or fm.setup.delete_arm:
		fail("Delete did not ask, or did not take No for an answer: %s" % [fe.asked])
	fe.answer = 1
	fm.setup_action("special")
	if fm.setup.profiles.size() != 1 or not FileAccess.file_exists(PROFILES_TMP):
		fail("the deletion was not done and saved")
	fm.setup_action("special")
	if fe.asked.size() != 2 or fm.setup.notice == "" or fm.setup.profiles.size() != 1:
		fail("the last profile can be deleted")
	fm.setup_action("confirm")
	var shown := fm.setup.page()
	fm.setup_action("confirm")
	if fm.setup.rebinding != "north" or not fm.ui.key_listener.is_valid() or not fm.setup.page().has("ask"):
		fail("confirm on an action did not wait for a key")
	var key := _key_event(KEY_Q)
	key.echo = true
	fm._setup_key_event(key)
	if not fm.ui.key_listener.is_valid() or fm.setup.rebinding == "":
		fail("typematic echo disarmed the pending capture")
	key.echo = false
	fm._setup_key_event(key)
	if fm.setup.rebinding != "" or fm.ui.key_listener.is_valid() or fm.ui.joy_listener.is_valid():
		fail("one keydown did not finish the capture")
	if int(fm.setup.current_profile()["actions"]["north"]["key"]) != KEY_Q:
		fail("capture stored the wrong key")
	if hash(fm.setup.page()) == hash(shown) or fm.setup.page().has("ask"):
		fail("the captured key does not change the page")
	var back := ControllerProfiles.load_all(PROFILES_TMP)
	if back.size() != 1 or int(back[0]["actions"]["north"]["key"]) != KEY_Q:
		fail("captured key did not persist")
	fm.ui.free()
	fe.sheet = null
	DirAccess.remove_absolute(PROFILES_TMP)
	_restore_actions(saved)
	print("front controllers: delete asks, echo-safe capture, saved and shown ok")

## image gallery: established sources exist on disk and decode; Mod Credits and the guide
func front_gallery_tests() -> void:
	var src := FrontMenu.gallery_source()
	if src.size() < 8:
		fail("gallery sources too few: %d" % src.size())
		return
	for g in src:
		if (g[0] as String).is_empty() or (g[1] as String).is_empty():
			fail("gallery source without name/path")
			return
	var fm := FrontMenu.new(null)
	# the exported original art is user-supplied and not shipped with the
	# repository, so the gallery discovers only the entries whose image exists
	# on disk (a clean checkout legitimately discovers none of them)
	var present := 0
	for g in src:
		if MenuView.load_image_file(g[1] as String) != null:
			present += 1
	var pictures := FrontMenu.gallery_items()
	if pictures.size() != present:
		fail("gallery discovered %d of %d present" % [pictures.size(), present])
		return
	for s in pictures:
		var img := MenuView.load_image_file((s as Dictionary)["path"])
		if img == null or img.is_empty():
			fail("gallery item does not decode: %s" % (s as Dictionary)["name"])
			return
	# every picture is shown inside its place, beside the names
	var gf := _make_gf()
	var paper := Paper.new(gf)
	for at in pictures.size():
		var bad := paper.wrong(FrontMenu.gallery_page(pictures, at))
		var sp: Array = paper.sheet.v.rows_root.get_children().filter(func(n): return n is Sprite2D and n.centered)
		if bad != "" or sp.size() != 1 or paper.hits("row").size() != pictures.size():
			fail("gallery: %s: %s, %d pictures" % [pictures[at]["name"], bad, sp.size()])
			return
		var size: Vector2 = sp[0].texture.get_size() * sp[0].scale
		if sp[0].scale.x != sp[0].scale.y or not Rect2(FrontMenu.PICTURE).grow(1).encloses(Rect2(sp[0].position - size / 2, size)):
			fail("gallery: %s is stretched or too large" % pictures[at]["name"])
			return
	if paper.wrong(FrontMenu.gallery_page([], 0)) != "":
		fail("gallery without pictures")
		return
	# Mod Credits keeps the README acknowledgements/licensing text in-game
	var mod_text := " ".join(PackedStringArray(FrontMenu.MOD_CREDITS))
	for needle in ["SM94.bin", "swos", "SM-Liiga 92-93",
			"StaticEck", "MIT License", "Electronic Arts", "NHL"]:
		if not mod_text.contains(needle):
			fail("Mod Credits text missing: %s" % needle)
			return
	fm.fe = paper.front
	if not _reads_whole(paper, fm.mod_credits_lines(), ["SM94.bin", "Licensing", "respective rights holders.", "Permission is hereby granted", "godotengine.org/license"]):
		return
	if FrontMenu.GAMEPLAY_GUIDE_TITLE != "A new approach to scoring and goalie rebounds":
		fail("Gameplay Guide section heading wrong")
		return
	var guide_text := ""
	var guide_settings := {}
	var guide_attrs := {}
	var guide_subheads := []
	for entry in FrontMenu.GAMEPLAY_GUIDE:
		var e: Dictionary = entry
		match String(e.get("kind", "text")):
			"setting":
				guide_settings[String(e["name"])] = "%s %s" % [e["range"], e["desc"]]
			"attr":
				guide_attrs[String(e["name"])] = String(e["value"])
			"subheading":
				guide_subheads.append(String(e["text"]))
		guide_text += " " + String(e.get("text", ""))
		guide_text += " " + String(e.get("name", ""))
		guide_text += " " + String(e.get("range", ""))
		guide_text += " " + String(e.get("desc", ""))
		guide_text += " " + String(e.get("value", ""))
	for needle in ["limited save envelope", "cutting towards the crease", "breakaway deke",
			"The mod introduces optional goalie coverage settings",
			"a new rebound system has also been introduced",
			"These calculations consider the time between the shot release",
			"the original game mechanics determine what happens",
			"dangerous-shot path", "linearly interpolated", "exactly within 40 pixels",
			"configured maximum",
			"clamped to 100%", "distribution settings",
			"The three rebound distribution values always total 100%",
			"Retains the original game's goalie save envelope",
			"cover a larger portion of the goal", "practically the entire goal",
			"almost impossible", "goalward rebound can still produce a goal"]:
		if not guide_text.contains(needle):
			fail("Gameplay Guide text missing: %s" % needle)
			return
	if guide_text.contains("**") or guide_text.contains("`"):
		fail("Gameplay Guide kept Markdown syntax")
		return
	if guide_subheads != ["Custom goalie rebounds", "Goalie coverage"]:
		fail("Gameplay Guide subheadings wrong: %s" % str(guide_subheads))
		return
	var expect_settings := {
		"Blue Line": "blue-line area near the boards",
		"Goal Crease": "goal crease",
		"Traffic Bonus Per Plr": "exactly within 40 pixels",
		"Shot Accuracy Bonus": "shot accuracy attribute",
		"Shot Velocity Bonus": "shot or pass-shot velocity",
		"Goalie Skill Rebound Bonus": "maximum deduction",
		"Cornerward Rbd": "nearer corner",
		"Rinkward Rbd": "centre ice",
		"Goalward Rbd": "almost always end up in the net",
	}
	for name in expect_settings:
		if not guide_settings.has(name):
			fail("Gameplay Guide setting missing: %s" % name)
			return
		if not String(guide_settings[name]).contains("0-100%"):
			fail("Gameplay Guide setting range missing: %s" % name)
			return
		if not String(guide_settings[name]).contains(expect_settings[name]):
			fail("Gameplay Guide setting description missing: %s" % name)
			return
	var expect_attrs := {
		"Puck Control": "30%", "Glove High": "15%", "Glove Low": "10%",
		"Glove Right": "10%", "Stick Left": "10%", "Stick Right": "10%",
		"Agility": "10%", "Defensive Ability": "5%",
	}
	if guide_attrs != expect_attrs:
		fail("Gameplay Guide attribute weights wrong: %s" % str(guide_attrs))
		return
	# nothing of it is lost on the page, every setting has its range beside its name
	var guide := fm.gameplay_guide_lines()
	if not _reads_whole(paper, guide, [FrontMenu.GAMEPLAY_GUIDE_TITLE, "Blue Line  0-100%", "Defensive Ability: 5%",
			"- Exaggerated:", "can still produce a goal."]):
		return
	if guide.size() <= paper.sheet.text_cap():
		fail("Gameplay Guide content does not scroll")
		return
	paper.done()
	gf.free()
	# menu-C edge for the credits wait loop: fires once per press only
	Input.action_release("menu_c")
	fm._credits_c_prev = false
	if fm._credits_c_break():
		fail("credits break fired without press")
		return
	Input.action_press("menu_c")
	if not fm._credits_c_break():
		fail("credits break missed press edge")
		Input.action_release("menu_c")
		return
	if fm._credits_c_break():
		fail("credits break refired while held")
		Input.action_release("menu_c")
		return
	Input.action_release("menu_c")
	if fm._credits_c_break():
		fail("credits break fired on release")
		return
	print("front gallery: 9 sources decode, Mod Credits and guide ok")

## the lines fit the page at both ends, and these texts are among them
func _reads_whole(paper: Paper, lines: Array, needles: Array) -> bool:
	var text := " ".join(PackedStringArray(lines.map(func(l): return l[0]))).replace("  ", " ")
	for needle in needles:
		if not needle.replace("  ", " ") in text:
			fail("the page to read has no \"%s\"" % needle)
			return false
	for l in lines:
		if paper.sheet.v.tw(l[0], MenuPaint.BODY) > MenuSheet.FULL - 24:
			fail("the page to read is too wide: %s" % l[0])
			return false
	for at in [0, lines.size()]:
		var bad := paper.wrong({"title": "T", "text": lines, "scroll": at, "hints": MenuSheet.READ})
		if bad != "":
			fail("the page to read: %s" % bad)
			return false
	return true

## Phase 2.3 Task 3: background selection covers without stretching (pure chooser)
func front_bg_tests() -> void:
	var wide := Image.create_empty(1920, 1080, false, Image.FORMAT_RGBA8)
	var src := Image.create_empty(640, 480, false, Image.FORMAT_RGBA8)
	var odd := Image.create_empty(800, 600, false, Image.FORMAT_RGBA8)
	var plan := MenuView.pick_background(func(p: String) -> Image: return wide if p.ends_with("1920x1080.png") else null)
	if plan.is_empty() or (plan["image"] as Image).get_width() != 1920:
		fail("background did not take the exact widescreen file")
		return
	plan = MenuView.pick_background(func(p: String) -> Image: return src if p == MenuView.BG_SOURCE else null)
	if plan.is_empty() or (plan["image"] as Image).get_width() != 1920 \
			or (plan["image"] as Image).get_height() != 1080:
		fail("background source was not cover-cropped to the window")
		return
	plan = MenuView.pick_background(func(p: String) -> Image: return odd if p.ends_with("1920x1080.png") else src)
	if plan.is_empty() or (plan["image"] as Image).get_width() != 1920:
		fail("background took a wrong-sized file instead of covering the source")
		return
	plan = MenuView.pick_background(func(_p: String) -> Image: return null)
	if not plan.is_empty():
		fail("background invented art with no files")
		return
	print("front bg: exact-cover, source-cover, dark fallback ok")

## menu photo backgrounds (PhotoBg): cover geometry, palette reservation,
## indexed Screen8 painting, true-color textures
func photobg_tests() -> void:
	_pbg_cover()
	_pbg_indices()
	await _pbg_build_paint()

## cover geometry: exact output size, uniform scale (aspect kept), centered
func _pbg_cover() -> void:
	var wide := Image.create_empty(701, 382, false, Image.FORMAT_RGB8)
	wide.fill(Color(0.2, 0.1, 0.1))
	# marker bands survive only with a centered crop (they sit well inside
	# the ~11 px each side that covering 1920x1080 trims away)
	for y in 382:
		for x in range(30, 130):
			wide.set_pixel(x, y, Color.RED)
		for x in range(570, 670):
			wide.set_pixel(x, y, Color.BLUE)
	var cut := PhotoBg.cover_crop(wide, 1920, 1080)
	if cut == null or cut.get_width() != 1920 or cut.get_height() != 1080:
		fail("photobg cover size wrong")
		return
	# uniform scale 1080/382 crops ~11 px per side: the inset bands survive,
	# red left of center and blue right of center (centered, not corner-cut)
	var ln := 0
	var rn := 0
	var lx := 0
	var rx := 0
	for x in 1920:
		var c := cut.get_pixel(x, 540)
		if c.r > 0.5 and c.b < 0.5:
			ln += 1
			lx += x
		if c.b > 0.5 and c.r < 0.5:
			rn += 1
			rx += x
	if ln == 0 or rn == 0:
		fail("photobg cover cropped unevenly")
		return
	if lx / ln >= 960 or rx / rn <= 960:
		fail("photobg cover not centered")
		return
	# portrait target keeps aspect too (tall center slice, full height)
	var tall := PhotoBg.cover_crop(wide, 640, 480)
	if tall == null or tall.get_width() != 640 or tall.get_height() != 480:
		fail("photobg cover portrait size wrong")
		return
	if PhotoBg.cover_crop(null, 10, 10) != null or PhotoBg.cover_crop(wide, 0, 10) != null:
		fail("photobg cover accepted empty input")
		return
	print("photobg: cover geometry ok")

## palette reservation: UI indices never take photo pixels, stay grey
func _pbg_indices() -> void:
	var free := PhotoBg.free_indices()
	if free.size() != 256 - PhotoBg.UI_RESERVED.size():
		fail("photobg free count %d" % free.size())
		return
	for i in PhotoBg.UI_RESERVED:
		if free.has(i):
			fail("photobg reserved index mapped %d" % i)
			return
	for i in range(1, free.size()):
		if int(free[i]) <= int(free[i - 1]):
			fail("photobg free list unsorted")
			return
	print("photobg: palette reservation ok")

const PHOTOBG_TMP := "user://photobg_test.png"

## indexed build + Screen8 paint + true-color texture, on a scratch file
func _pbg_build_paint() -> void:
	async_ok = true
	async_deadline = Time.get_ticks_msec() + 240000
	var src := Image.create_empty(64, 48, false, Image.FORMAT_RGB8)
	for y in 48:
		for x in 64:
			src.set_pixel(x, y, Color(float(x) / 64.0, float(y) / 48.0, 0.5))
	if src.save_png(PHOTOBG_TMP) != OK:
		fail("photobg scratch save failed")
		return
	PhotoBg.clear_cache()
	var e := PhotoBg.build(PHOTOBG_TMP, 640, 480, {})
	if e.is_empty():
		fail("photobg build failed")
		DirAccess.remove_absolute(PHOTOBG_TMP)
		return
	var pal: PackedByteArray = e["pal"]
	if pal.size() != 768:
		fail("photobg palette size %d" % pal.size())
		DirAccess.remove_absolute(PHOTOBG_TMP)
		return
	# reserved UI indices keep grey-ramp values (UI looks as on black)
	for i in PhotoBg.UI_RESERVED:
		if pal[i * 3] != i >> 2 or pal[i * 3 + 1] != i >> 2 or pal[i * 3 + 2] != i >> 2:
			fail("photobg reserved DAC moved at %d" % i)
			DirAccess.remove_absolute(PHOTOBG_TMP)
			return
	# every photo pixel maps into the free set
	var free := {}
	for i in PhotoBg.free_indices():
		free[int(i)] = true
	var buf: PackedByteArray = (e["img"] as Image).get_data()
	for b in buf:
		if not free.has(b):
			fail("photobg pixel escaped to %d" % b)
			DirAccess.remove_absolute(PHOTOBG_TMP)
			return
	# deterministic rebuild
	var e2 := PhotoBg.build(PHOTOBG_TMP, 640, 480, {})
	if (e2["img"] as Image).get_data() != buf or e2["pal"] != pal:
		fail("photobg rebuild not deterministic")
		DirAccess.remove_absolute(PHOTOBG_TMP)
		return
	# extra baked entries land (heading blue) without touching the rest
	var e3 := PhotoBg.build(PHOTOBG_TMP, 640, 480, {0x9a: [36, 44, 63]})
	if (e3["pal"] as PackedByteArray)[0x9a * 3] != 36:
		fail("photobg extra entry missing")
		DirAccess.remove_absolute(PHOTOBG_TMP)
		return
	print("photobg: indexed build ok")
	await process_frame
	await process_frame
	var scr := Screen8.new()
	root.add_child(scr)
	if not PhotoBg.paint(scr, PHOTOBG_TMP):
		fail("photobg paint failed")
		scr.queue_free()
		DirAccess.remove_absolute(PHOTOBG_TMP)
		return
	var data := scr.img.get_data()
	if data.size() != 640 * 480:
		fail("photobg paint size %d" % data.size())
		scr.queue_free()
		DirAccess.remove_absolute(PHOTOBG_TMP)
		return
	for b in data:
		if not free.has(b):
			fail("photobg painted pixel escaped to %d" % b)
			scr.queue_free()
			DirAccess.remove_absolute(PHOTOBG_TMP)
			return
	if PhotoBg.paint(scr, "user://photobg_missing.png"):
		fail("photobg paint invented a missing file")
		scr.queue_free()
		DirAccess.remove_absolute(PHOTOBG_TMP)
		return
	scr.queue_free()
	# true-color cover texture for node layers
	var tex := PhotoBg.texture(PHOTOBG_TMP, 640, 480)
	if tex == null or tex.get_width() != 640 or tex.get_height() != 480:
		fail("photobg texture wrong")
		DirAccess.remove_absolute(PHOTOBG_TMP)
		return
	if PhotoBg.texture(PHOTOBG_TMP, 640, 480) != tex:
		fail("photobg texture not cached")
		DirAccess.remove_absolute(PHOTOBG_TMP)
		return
	DirAccess.remove_absolute(PHOTOBG_TMP)
	PhotoBg.clear_cache()
	print("photobg: paint + texture ok")

## a lobby without a server: what the screen sends is kept, the room is what the test says
class _FakeLobby extends LobbyClient:
	var sent: Array = []
	func _init(id: String, name: String) -> void:
		super("", name)
		player_id = id
		server_hosting = true
	func connected() -> bool:
		return true
	func closed() -> bool:
		return false
	func poll(_now_ms: float) -> void:
		pass
	func send(msg: Dictionary) -> void:
		sent.append(msg)
	## a message as it arrives: through JSON
	func hear(m: Dictionary) -> void:
		_hear(JSON.parse_string(JSON.stringify(m)))
	func update(caps: Dictionary, people: Array, leader := "ann") -> void:
		var slots := []
		for k in people.size():
			if people[k] != null:
				var s := {"slot": k, "player_id": people[k][0], "display_name": people[k][1],
					"ready": people[k].size() > 3 and people[k][3]}
				if people[k].size() > 2:
					s["mod_offer"] = {"nhl95": people[k][2]}
				slots.append(s)
		hear({"op": "lobby_update", "lobby_id": "room", "host_player_id": leader, "slots": slots,
			"match_caps": {"host": "server", "nhl95": caps}})

	## what the lobby server says when things happen in a room (E7), as its code and a local run of it
	## give them: everybody's list of the rooms, once a second
	func list(playing: bool, count: int, leader := "ann", more: Array = []) -> void:
		hear({"op": "lobby_list", "lobbies": [{"lobby_id": "room", "name": "Ann's room", "game_name": GAME_NAME,
			"game_version": GAME_VERSION, "player_count": count, "max_slots": 2, "playing": playing,
			"next_match_join": playing and count < 2, "joinable": count < 2, "host_player_id": leader}] + more})
	## one lobby_update after somebody came, went or changed seats: the present choices and match
	func seats(people: Array, leader: String, playing := false) -> void:
		var caps: Dictionary = room.get("match_caps", {}).get("nhl95", {})
		var host: String = room.get("match_caps", {}).get("host", "server")
		var direct := int(room.get("match_caps", {}).get("direct", 0))
		update(caps, people, leader)
		room["playing"] = playing
		room["match_caps"]["host"] = host
		room["match_caps"]["direct"] = direct

## the page as text: "* " before a row that does something, its value after a colon
func _online_text(o: OnlineScreen) -> String:
	var out := PackedStringArray()
	for r in o.rows():
		out.append(("* " if r.enabled else "  ") + r.label + (": " + r.value if r.value != "" else ""))
	var p := o.page()
	if p.has("shown"):
		for s in p["shown"]["seats"]:
			out.append("%s: %s - %s" % s.slice(0, 3))
			out.append(s[3])
		for s in p["shown"]["settings"]:
			out.append("%s: %s" % [s[0].strip_edges(), s[1]])
		out.append(p["shown"]["note"])
	out.append_array(PackedStringArray(p.get("help", [])))
	return "\n".join(out)

func _online_select(o: OnlineScreen, action: String) -> bool:
	for i in o.rows().size():
		if o.rows()[i].action == action:
			while o.sel != i:
				o.move(1)
			return true
	return false

func _online_has(o: OnlineScreen, what: String, wanted: Array, unwanted: Array = []) -> bool:
	var text := _online_text(o)
	for w in wanted:
		if not w in text:
			fail("online room, %s: no \"%s\" in\n%s" % [what, w, text])
			return false
	for w in unwanted:
		if w in text:
			fail("online room, %s: \"%s\" in\n%s" % [what, w, text])
			return false
	return true

## "Practise against the computer" starts its match every time, and only its own room's
func _online_solo(caps: Dictionary) -> bool:
	var lc := _FakeLobby.new("ann", "Ann")
	var ann := OnlineScreen.new("", "Ann", caps, lc)
	# [the row, what the server says first, whether the match starts by itself]
	for t in [["solo", "", true], ["solo", "", true], ["solo", "game_limit", false], ["create", "", false], ["solo", "", true]]:
		lc.sent.clear()
		_online_select(ann, t[0])
		ann.confirm()
		if t[1] != "":
			lc.events.append({"op": "error", "code": t[1]})
			ann.poll()
		else:
			lc.hear({"op": "created", "lobby_id": "room", "local_slot": 0, "host_player_id": "ann",
				"slots": [{"slot": 0, "player_id": "ann", "display_name": "Ann", "ready": false}],
				"match_caps": {"host": "server", "nhl95": caps}})
			ann.poll()
			ann.poll()
		var starts := lc.sent.filter(func(m): return m.op == "start").size()
		if starts != (1 if t[2] else 0):
			fail("online practice: %s started %d matches" % [str(t), starts])
			return false
		lc.hear({"op": "left"})
		ann.poll()
	return true

class _FakeDirect extends DirectLink:
	var calls: Array = []
	var ms := -1.0
	func rtt() -> float:
		return ms
	func offer_to(host: String, _now: float) -> void:
		calls.append(host)
		peer_id = host
		state = "offered"
	func poll(_now: float) -> void:
		pass
	func close() -> void:
		calls.append("close")
		state = "idle"
		peer_id = ""
		peer_server_ms = -1.0

## the way of a match of two: the room waits so that the browsers can connect, both see which way
## it would go, the creator's Start says it, and either player can refuse a direct connection
func _online_way(caps: Dictionary) -> bool:
	var path := "user://test_online_way.cfg"
	DirAccess.remove_absolute(path)
	var clients := [_FakeLobby.new("ann", "Ann"), _FakeLobby.new("bob", "Bob")]
	var pages: Array[OnlineScreen] = []
	var links: Array[_FakeDirect] = []
	for lc in clients:
		var o := OnlineScreen.new("", lc.display_name, caps, lc)
		links.append(_FakeDirect.new(lc))
		o.route = MatchRoute.new(lc, links[-1])
		o.name_path = path
		pages.append(o)
	var ann := pages[0]
	var bob := pages[1]
	var room := func(host: String, people := 2, more := {}) -> void:
		var slots := [{"slot": 0, "player_id": "ann", "display_name": "Ann", "ready": false},
			{"slot": 1, "player_id": "bob", "display_name": "Bob", "ready": true}]
		for lc in clients:
			var m := {"op": "lobby_update", "lobby_id": "room", "host_player_id": "ann", "slots": slots.slice(0, people),
				"match_caps": {"host": host, "nhl95": caps}}
			m.merge(more)
			lc.hear(m)
	var hosts := func(lc: _FakeLobby) -> Array:
		return lc.sent.filter(func(m): return m.op in ["set_match_caps", "start"]).map(
			func(m): return [m.op, m.get("match_caps", {}).get("host", ""), m.get("match_caps", {}).get("direct", 0)])
	# outside a room: the choice, and what it means, before there is any connection
	if not _online_has(ann, "way outside", ["* Always use the server: Off", "see each other's IP address"]):
		return false
	# alone: nothing to connect to
	clients[0].hear({"op": "created", "lobby_id": "room"})
	clients[1].hear({"op": "joined", "lobby_id": "room"})
	room.call("server", 1)
	ann.poll()
	if not hosts.call(clients[0]).is_empty() or not _online_has(ann, "way alone", [], ["Always use the server", "Connection:"]):
		fail("online way: a creator alone sent %s" % str(clients[0].sent))
		return false
	# the other one comes: the creator lets the links' messages through, then the other one offers, once
	room.call("server")
	bob.poll()
	ann.poll()
	ann.poll()
	if hosts.call(clients[0]) != [["set_match_caps", "player", 0]] or not links[1].calls.is_empty():
		fail("online way: with two people %s, %s" % [str(clients[0].sent), str(links[1].calls)])
		return false
	room.call("player")
	bob.poll()
	bob.poll()
	if links[1].calls != ["ann"] or not links[0].calls.is_empty() \
			or not _online_has(bob, "way trying", ["Connection: Server (trying direct)", "Delay: measuring"]):
		fail("online way: offers %s, %s" % [str(links[1].calls), str(links[0].calls)])
		return false
	# connected: from player to player, half of both ways to the server against half of the direct one
	for t in [[40.0, 20.0, 90.0, true, "Delay: 20 ms (server 55 ms)"], [60.0, 45.0, 20.0, false, "Delay: 33 ms (direct 30 ms)"],
			[16.0, 15.0, 15.0, true, "Delay: 8 ms (server 15 ms)"],
			[90.0, 20.0, 30.0, false, "Delay: 25 ms (direct 45 ms)"], [6.0, 60.0, -1.0, false, "Delay: 60 ms (direct 3 ms)"],
			[-1.0, 60.0, 60.0, false, "Delay: 60 ms"], [40.0, 20.0, 90.0, true, "Connection: Direct"]]:
		for i in 2:
			links[i].state = "open"
			links[i].ms = t[0]
			clients[i]._rtts = [t[1 + i]] if t[1 + i] >= 0.0 else []
			links[i].peer_server_ms = t[2 - i]
			pages[i].poll()
			if pages[i].route.direct() != t[3] or not _online_has(pages[i], "way %s" % str(t), [t[4], OnlineScreen.DIRECT_NOTE]):
				fail("online way: %s goes direct: %s" % [str(t), pages[i].route.direct()])
				return false
	# Start says the way
	for direct in [true, false]:
		clients[0].sent.clear()
		links[0].ms = 40.0 if direct else 400.0
		ann._starting = true
		ann._count_from = Time.get_ticks_msec() - OnlineScreen.COUNTDOWN_MS
		ann.poll()
		if hosts.call(clients[0])[-1] != (["start", "player", 1] if direct else ["start", "server", 0]) \
				or clients[0].sent[-1].match_caps.nhl95.has("countdown"):
			fail("online way: Start sent %s" % str(clients[0].sent))
			return false
	# a direct launch needs no ticket, and seats the players
	for i in 2:
		clients[i].sent.clear()
		clients[i].hear({"op": "launch", "session_id": 9, "slots": [], "match_caps": {"host": "player", "direct": 1, "nhl95": caps}})
		var m: Array = pages[i].take_match() if pages[i].poll() else []
		if m.is_empty() or m[1] != 9 or m[2] != i or not clients[i].sent.filter(func(x): return x.op == "relay_ticket").is_empty():
			fail("online way: the direct launch gave %s after %s" % [str(m), str(clients[i].sent)])
			return false
		clients[i].direct_launch = false
	# after a match on the server the room waits for a player again, but not while it runs
	room.call("server", 2, {"playing": true})
	clients[0].sent.clear()
	ann._host_ms = -10000
	ann.poll()
	var early: Array = hosts.call(clients[0])
	room.call("server", 2, {"playing": false})
	ann.poll()
	if not early.is_empty() or hosts.call(clients[0]) != [["set_match_caps", "player", 0]]:
		fail("online way: after a match %s, then %s" % [str(early), str(clients[0].sent)])
		return false
	room.call("player")
	# a link that dies is tried again, three times in all
	links[1].calls.clear()
	bob.route.poll(1000.0)
	for i in 100:
		links[1].state = "failed"
		bob.route.poll(1000.0 + i * 1000.0)
	if links[1].calls != ["ann", "ann", "ann"]:
		fail("online way: a dead link was offered again %s" % str(links[1].calls))
		return false
	# refused by the one who joined, then by the creator
	links[1].state = "open"
	for o in [bob, ann]:
		var i := pages.find(o)
		links[i].calls.clear()
		if not _online_select(o, "way"):
			fail("online way: no row")
			return false
		o.change(1)
		o.poll()
		if links[i].calls != ["close"] or not MatchRoute.saved(path) or o.route.direct() \
				or not _online_has(o, "way refused", ["* Always use the server: On", "Connection: Server\n", "no connection between your browsers"]):
			fail("online way: refusing it gave %s" % str(links[i].calls))
			return false
		if o == bob:
			o.confirm()
			if MatchRoute.saved(path):
				fail("online way: it was not turned off again")
				return false
	clients[0].sent.clear()
	ann._host_ms = -10000
	ann.poll()
	if hosts.call(clients[0]) != [["set_match_caps", "server", 0]]:
		fail("online way: the creator who refused sent %s" % str(clients[0].sent))
		return false
	if PlayerName.saved(path) != "":
		fail("online way: the choice wrote a name")
		return false
	DirAccess.remove_absolute(path)
	# it all fits: the longest texts under the rows
	var gf := _make_gf()
	var paper := Paper.new(gf)
	for note in [OnlineScreen.DIRECT_NOTE, "The connection to the other player was lost."]:
		for o in pages:
			for action in ["way", "my_team"]:
				_online_select(o, action)
				o.note = note
				var told := o._told()
				var bad := paper.wrong(o.page())
				if bad != "" or paper.sheet.v.tw(told, MenuPaint.BODY) > 2 * 900:
					fail("online way: does not fit: %s %s" % [told, bad])
					return false
	for t in ["Server (trying direct)", "9999 ms (server 9999 ms)"]:
		if paper.sheet.v.tw("Connection  " + t, MenuPaint.SMALL) > MenuView.W - MenuPaint.X - MenuSheet.SPLIT - 56:
			fail("online way: %s is too wide" % t)
			return false
	clients[0].hear({"op": "left"})
	for on in [false, true]:
		ann.route.server_only = on
		for action in ["create", "way"]:
			_online_select(ann, action)
			var bad := paper.wrong(ann.page())
			if bad != "":
				fail("online way: the first page does not fit: %s" % bad)
				return false
	paper.done()
	gf.free()
	return true

## Ready, the creator's countdown with it, and a rematch that is agreed again
func _online_ready(caps: Dictionary) -> bool:
	var la := _FakeLobby.new("ann", "Ann")
	var lb := _FakeLobby.new("bob", "Bob")
	var ann := OnlineScreen.new("", "Ann", caps, la)
	var bob := OnlineScreen.new("", "Bob", caps, lb)
	var room := func(ready: bool, choice: Dictionary) -> void:
		for l in [la, lb]:
			l.update(choice, [["ann", "Ann"], ["bob", "Bob", {"set": 0, "team": 2}, ready]])
	for l in [la, lb]:
		l.hear({"op": "created" if l == la else "joined", "lobby_id": "room", "local_slot": 0 if l == la else 1,
			"host_player_id": "ann", "match_caps": {"host": "server", "nhl95": caps}})
	room.call(false, caps)
	ann.poll()
	bob.poll()
	# Bob says he is ready, and can take it back
	lb.sent.clear()
	_online_select(bob, "ready")
	bob.confirm()
	if lb.sent != [{"op": "set_ready", "ready": true}] or bob.rows()[bob.sel].action != "ready":
		fail("online ready: pressing Ready sent %s" % str(lb.sent))
		return false
	room.call(true, caps)
	bob.poll()
	if not _online_has(bob, "ready", ["* Wait, not ready yet", "Waiting for Ann to start.", "Bob - ready"]):
		return false
	# a lost Ready is sent again, once in a while
	lb.sent.clear()
	room.call(false, caps)
	bob._send_due(bob._ready_ms + 100)
	bob._send_due(bob._ready_ms + 2500)
	bob._send_due(bob._ready_ms + 100)
	if lb.sent.filter(func(m): return m.op == "set_ready" and m.ready).size() != 1:
		fail("online ready: a lost Ready was sent as %s" % str(lb.sent))
		return false
	room.call(true, caps)
	# the creator starts: the room is told to count, nothing starts yet
	ann.poll()
	la.sent.clear()
	_online_select(ann, "start")
	ann.confirm()
	ann.poll()
	var told: Array = la.sent.filter(func(m): return m.op == "set_match_caps")
	if told.size() != 1 or told[0].match_caps.nhl95.get("countdown") != true \
			or not la.sent.filter(func(m): return m.op == "start").is_empty() \
			or not _online_has(ann, "counting", ["The match starts in 3...", "* Cancel the start"]):
		fail("online ready: Start sent %s" % str(la.sent))
		return false
	var counting := caps.duplicate()
	counting["countdown"] = true
	room.call(true, counting)
	bob.poll()
	if not _online_has(bob, "counting", ["The match starts in 3..."]):
		return false
	# cancelled
	la.sent.clear()
	ann.confirm()
	ann.poll()
	if la.sent.size() != 1 or la.sent[0].op != "set_match_caps" or la.sent[0].match_caps.nhl95.has("countdown"):
		fail("online ready: Cancel sent %s" % str(la.sent))
		return false
	room.call(true, caps)
	bob.poll()
	if not _online_has(bob, "cancelled", ["Waiting for Ann to start."], ["The match starts"]):
		return false
	# Bob takes Ready back while it counts
	ann.confirm()
	room.call(false, counting)
	la.sent.clear()
	ann.poll()
	if ann._starting or not la.sent.filter(func(m): return m.op == "start").is_empty():
		fail("online ready: it counted on without the other: %s" % str(la.sent))
		return false
	# to the end: the room is told to stop counting, then the one start (the lobby takes no
	# choices while a match runs)
	room.call(true, caps)
	ann.poll()
	_online_select(ann, "start")
	ann.confirm()
	room.call(true, counting)
	ann._count(ann._count_from + 2900)
	la.sent.clear()
	ann._count(ann._count_from + 3000)
	if la.sent.size() != 2 or la.sent[0].op != "set_match_caps" or la.sent[0].match_caps.nhl95.has("countdown") \
			or la.sent[1].op != "start" or la.sent[1].match_caps.host != "server" or la.sent[1].match_caps.has("direct") \
			or la.sent[1].match_caps.nhl95 != la.sent[0].match_caps.nhl95:
		fail("online ready: the countdown ended with %s" % str(la.sent))
		return false
	room.call(true, caps)
	la.sent.clear()
	ann.poll()
	if not la.sent.is_empty():
		fail("online ready: after the start %s" % str(la.sent))
		return false
	# a word left by a creator who went is taken out, once
	room.call(true, counting)
	ann._uncount_ms = -10000
	ann.poll()
	ann.poll()
	if la.sent.size() != 1 or la.sent[0].op != "set_match_caps" or la.sent[0].match_caps.nhl95.has("countdown"):
		fail("online ready: a left-over countdown %s" % str(la.sent))
		return false
	# the match is taken: Ready is asked again
	lb.launch = {"slots": [], "match_caps": {"nhl95": caps}}
	lb.ticket = {"session_id": 1, "slot": 2, "ticket": "t"}
	bob.take_match()
	if bob.ready or bob._count_from >= 0:
		fail("online ready: Ready stayed after the match began")
		return false
	return true

## a typed name, an invite's cookie and an invite link
func _online_name_and_link(caps: Dictionary) -> bool:
	var path := "user://test_online_name.cfg"
	DirAccess.remove_absolute(path)
	if PlayerName.clean("  Zoë Ann-Marie the Great  ") != "Zo Ann-Marie the" or PlayerName.clean(" \t ") != "" \
			or PlayerName.from_cookie("a=1; nhl95_name=ann.b; z=2") != "ann.b" or PlayerName.from_cookie("nhl95=x") != "" \
			or PlayerName.saved(path) != "":
		fail("online name: cleaning or the cookie")
		return false
	var lc := _FakeLobby.new("ann", "web_user")
	var ann := OnlineScreen.new("", "web_user", caps, lc)
	ann.name_path = path
	ann.poll()
	if not _online_has(ann, "name row", ["* My name: web_user"]):
		return false
	_online_select(ann, "name")
	ann.confirm()
	if not ann.ask_name:
		fail("online name: My name does not ask")
		return false
	ann.rename("   ")
	ann.rename("Ann")
	if PlayerName.saved(path) != "Ann" or PlayerName.current(path) != "Ann" or lc.sent.size() != 1 \
			or lc.sent[0].op != "hello" or lc.sent[0].display_name != "Ann":
		fail("online name: renaming saved %s and sent %s" % [PlayerName.saved(path), str(lc.sent)])
		return false
	DirAccess.remove_absolute(path)
	# a name typed before the lobby answered is the one the lobby hears
	var early := LobbyClient.new("", PlayerName.NOBODY)
	early.rename("Cee")
	if early.display_name != "Cee":
		fail("online name: a name typed before the connection is %s" % early.display_name)
		return false
	# the link: offered in a browser while there is room, and the room of one is joined once listed
	if OnlineScreen.invite_link("https://x/", "ab-1") != "https://x/?room=ab-1" or not OnlineScreen.room_id_ok("ab-1") \
			or OnlineScreen.room_id_ok("a b") or OnlineScreen.room_id_ok("") or OnlineScreen.room_id_ok("a".repeat(65)):
		fail("online link: the link or the id check")
		return false
	var lb := _FakeLobby.new("bob", "Bob")
	var bob := OnlineScreen.new("", "Bob", caps, lb)
	bob.join_wanted = "ab-1"
	bob.poll()
	if not lb.sent.is_empty():
		fail("online link: joined before the room list")
		return false
	lb.hear({"op": "lobby_list", "lobbies": [{"game_name": "nhl95", "name": "Ann's room", "lobby_id": "ab-1",
		"player_count": 1, "max_slots": 2}]})
	bob.poll()
	bob.poll()
	if lb.sent.size() != 1 or lb.sent[0].op != "join" or lb.sent[0].lobby_id != "ab-1" or lb.room_name != "Ann's room":
		fail("online link: sent %s" % str(lb.sent))
		return false
	lc.hear({"op": "created", "lobby_id": "room", "local_slot": 0, "host_player_id": "ann",
		"slots": [{"slot": 0, "player_id": "ann", "display_name": "Ann", "ready": false}],
		"match_caps": {"host": "server", "nhl95": caps}})
	ann.poll()
	if not _online_has(ann, "no link outside a browser", [], ["invite link"]):
		return false
	ann.link_base = "https://x/"
	if not _online_has(ann, "link", ["* Copy invite link"]):
		return false
	ann.note = OnlineScreen.LINK_NOTE
	ann.poll()
	if ann.note == "":
		fail("online link: its line went with nobody come")
		return false
	lc.update(caps, [["ann", "Ann"], ["bob", "Bob"]])
	ann.poll()
	return _online_has(ann, "full room", [], ["invite link", "Invite link"])

## each player chooses the own jersey, the creator alone also the computer's: both see it, and the
## match of the launch message has it
func _online_jerseys(caps: Dictionary) -> bool:
	var room := caps.duplicate()
	room["jersey_home"] = Sim.JERSEY_AWAY          # the creator's own choice on the matchup
	var lc := _FakeLobby.new("ann", "Ann")
	var ann := OnlineScreen.new("", "Ann", room, lc)
	ann.poll()
	lc.hear({"op": "created", "lobby_id": "room", "local_slot": 0, "host_player_id": "ann",
		"slots": [{"slot": 0, "player_id": "ann", "display_name": "Ann", "ready": false}],
		"match_caps": {"host": "server", "nhl95": room}})
	ann.poll()
	if not _online_has(ann, "the matchup's jersey", ["* My jersey: Away", "* Computer's jersey: Away"]) \
			or lc.sent[0].mod_offer.nhl95 != {"set": 0, "team": 1, "jersey": 1}:
		fail("online jerseys: entering sent %s" % str(lc.sent))
		return false
	lc.sent.clear()
	lc.update(room, [["ann", "Ann", ann.my_pick()]])
	_online_select(ann, "cpu_jersey")
	ann.change(1)
	ann._send_due(ann._cpu_ms + 5000)
	if lc.sent.size() != 1 or lc.sent[0].match_caps.nhl95.jersey_away != 0 or lc.sent[0].match_caps.nhl95.away != 2:
		fail("online jerseys: the computer's was sent as %s" % str(lc.sent))
		return false
	lc.update(lc.sent[0].match_caps.nhl95, [["ann", "Ann", ann.my_pick()]])
	lc.sent.clear()
	ann._send_due(ann._cpu_ms + 5000)
	if not lc.sent.is_empty() or ann.seats()[1][4] != [2, 0, 0]:
		fail("online jerseys: the computer wears %s, sent again %s" % [ann.seats()[1][4], lc.sent])
		return false
	# the joiner starts with the away jersey whatever the creator chose for the computer
	var now := lc.room_choice()
	var lb := _FakeLobby.new("bob", "Bob")
	var bob := OnlineScreen.new("", "Bob", caps, lb)
	lb.hear({"op": "joined", "lobby_id": "room", "local_slot": 1, "match_caps": {"nhl95": now}})
	bob.poll()
	if bob.my_pick() != {"set": 0, "team": 2}:
		fail("online jerseys: the joiner begins with %s" % str(bob.my_pick()))
		return false
	for wears in [1, 0]:
		if wears == 0:
			_online_select(bob, "my_jersey")
			bob.change(1)
			# another team keeps the jersey
			_online_select(bob, "my_team")
			bob.change(1)
			bob.change(-1)
			if bob.my_pick() != {"set": 0, "team": 2, "jersey": 0}:
				fail("online jerseys: the joiner's home jersey is picked as %s" % str(bob.my_pick()))
				return false
		var people := [["ann", "Ann", ann.my_pick()], ["bob", "Bob", bob.my_pick()]]
		lc.update(now, people)
		lb.update(now, people)
		var cfg: Dictionary = OnlineMatch.from_launch({"match_caps": {"nhl95": now}, "slots": lb.room.slots}).config
		if ann.seats() != bob.seats() or ann.seats()[1][4] != [2, 0, wears] or cfg.jersey_home != 1 or cfg.jersey_away != wears:
			fail("online jerseys: seen %s and %s, played %d/%d" % [ann.seats(), bob.seats(), cfg.jersey_home, cfg.jersey_away])
			return false
	# the same team in the same jersey is told to both
	var same := {"set": 0, "team": 1, "jersey": 1}
	lb.update(now, [["ann", "Ann", same], ["bob", "Bob", {"set": 0, "team": 1}]])
	return _online_has(bob, "two alike", [OnlineScreen.ALIKE, "Press \"I'm ready\""])

## the rebounds' modes, and each player's own cursor, lock and lines: sent with the pick, shown to
## both players, the lines and the locked player only with their team
func _online_own_rows(caps: Dictionary) -> bool:
	var random := caps.duplicate()
	for c in [[0, "Goalie rebounds: Original", false], [1, "Goalie rebounds: Custom, Blue line: 10%, Goal crease: 30%", true],
			[2, "Goalie rebounds: Random, Blue line: 10%, Goal crease: 30%", true], [3, "Goalie rebounds: Random ?", false]]:
		random["goalie_rebounds"] = c[0]
		random["rebound_pcts"] = [10, 30, 10, 20, 30, 40, 50, 20]
		var line := ", ".join(OnlineScreen.rebounds_text(OnlineMatch.config(random)).map(func(s): return "%s: %s" % [s[0].strip_edges(), s[1]]))
		if not line.begins_with(c[1]) or ("%" in line) != c[2]:
			fail("online room: rebounds mode %d is shown as %s" % [c[0], line])
			return false
	var dbs := {}
	var info := OnlineMatch.team_info(0, 1, dbs)
	var lt := FrontLineEditor.tidy_table(info.line_table)
	var first := lt[0]
	lt[0] = lt[3]                    # the left wings of two lines change places
	lt[3] = first
	var own := {"set": 0, "team": 1, "cursor": 3, "lock": Sim.LOCK_PLAYER, "player": 4, "lines": lt.hex_encode()}
	var away := {"set": 0, "team": 2, "cursor": 0, "lock": Sim.LOCK_RD}
	var room := caps.duplicate()
	room["cpu"] = away
	var lc := _FakeLobby.new("ann", "Ann")
	var ann := OnlineScreen.new("", "Ann", room, lc, [own, away])
	ann.poll()
	lc.hear({"op": "created", "lobby_id": "room", "local_slot": 0, "host_player_id": "ann",
		"slots": [{"slot": 0, "player_id": "ann", "display_name": "Ann", "ready": false}],
		"match_caps": {"host": "server", "nhl95": room}})
	ann.poll()
	if lc.sent.size() != 1 or lc.sent[0].mod_offer.nhl95 != own:
		fail("online room: the own settings were sent as %s" % str(lc.sent))
		return false
	lc.sent.clear()
	lc.update(room, [["ann", "Ann", own]])
	ann._send_due(ann._mine_ms + 5000)
	if not lc.sent.is_empty():
		fail("online room: a pick the room has is sent again: %s" % str(lc.sent))
		return false
	var p := info.player(4)
	var mine := "Cursor: %s   Lines: edited\nPosition lock: Player (%s %s)" % [
		Sim.CURSOR_LABELS[Sim.cursor_display_pos(3)], p.first, p.last]
	var theirs := "Cursor: %s   Lines: the team's own\nPosition lock: RD" % Sim.CURSOR_LABELS[Sim.cursor_display_pos(0)]
	var plain := "Cursor: %s   Lines: the team's own\nPosition lock: Free" % Sim.CURSOR_LABELS[Sim.cursor_display_pos(1)]
	if not _online_has(ann, "own settings alone", [mine, theirs]):
		return false
	# the computer's other team: without the values of this player's away column, back again with them
	_online_select(ann, "cpu_team")
	ann.change(1)
	ann._send_due(ann._cpu_ms + 5000)
	if lc.sent.size() != 1 or lc.sent[0].match_caps.nhl95.has("cpu"):
		fail("online room: the computer's other team was sent as %s" % str(lc.sent))
		return false
	ann.change(-1)
	lc.update(lc.sent[0].match_caps.nhl95, [["ann", "Ann", own]])
	lc.sent.clear()
	ann._send_due(ann._cpu_ms + 5000)
	if lc.sent.size() != 1 or lc.sent[0].match_caps.nhl95.get("cpu") != away:
		fail("online room: the computer's first team was sent as %s" % str(lc.sent))
		return false
	# an own other team: the cursor stays, the locked player and the lines do not
	_online_select(ann, "my_team")
	ann.change(1)
	if ann.my_pick() != {"set": 0, "team": ann.mine["team"], "cursor": 3}:
		fail("online room: another team is picked as %s" % str(ann.my_pick()))
		return false
	# the other player sees the same
	var lb := _FakeLobby.new("bob", "Bob")
	var bob := OnlineScreen.new("", "Bob", caps, lb)
	lb.hear({"op": "joined", "lobby_id": "room", "local_slot": 1, "match_caps": {"nhl95": room}})
	lb.update(room, [["ann", "Ann", own], ["bob", "Bob", {"set": 0, "team": 2}]])
	bob.poll()
	return _online_has(bob, "own settings for the joiner", [mine, plain], [theirs])

## Play Online's room: the teams of both players, own pick, the creator's settings
## what changes in a room while people sit in it, with the lobby's messages in the order it sends them
func online_change_tests() -> void:
	var caps := {"home": 1, "away": 2, "set_home": 0, "set_away": 0, "period_length": 120}
	for t in [_change_seats, _change_joiner, _change_direct, _change_versions, _change_connection, _change_back]:
		if not t.call(caps):
			return
	print("online room: seats, joiners, ends of matches, versions and lost connections are followed")

func _change_bob(caps: Dictionary) -> Array:
	var lb := _FakeLobby.new("bob", "Bob")
	var bob := OnlineScreen.new("", "Bob", {"home": 5, "away": 3, "set_home": 0, "set_away": 4}, lb,
		[{"set": 0, "team": 5, "cursor": 1}, {"set": 4, "team": 3, "cursor": 2}])
	lb.hear({"op": "joined", "lobby_id": "room", "local_slot": 1, "match_caps": {"nhl95": caps}})
	lb.update(caps, [["ann", "Ann", {"set": 0, "team": 1}], ["bob", "Bob"]])
	bob.poll()
	return [lb, bob]

## the creator leaves and Bob leads the room from seat 0, or (a match on the server) from seat 1; the
## seats are swapped: the team and the settings he brought come along
func _change_seats(caps: Dictionary) -> bool:
	for t in [[[["bob", "Bob"], null], "bob", 0], [[null, ["bob", "Bob"]], "bob", 1], [[["bob", "Bob"], ["ann", "Ann"]], "ann", 0]]:
		var b := _change_bob(caps)
		var lb: _FakeLobby = b[0]
		var bob: OnlineScreen = b[1]
		var pick := bob.my_pick()
		if pick.get("cursor") != 2 or pick["team"] != 3 or pick["set"] != 4 or pick.has("jersey"):
			fail("online change: Bob brings %s" % pick)
			return false
		lb.sent.clear()
		lb.seats(t[0], t[1])
		bob.poll()
		if bob.my_pick() != pick or bob.mine["jersey"] != OnlineMatch.own_jersey(t[2]):
			fail("online change: in seat %d Bob's pick %s became %s (%s)" % [t[2], pick, bob.my_pick(), bob.mine])
			return false
		if t[1] == "bob" and not _online_has(bob, "Bob leads", ["* Start against the computer", "* Computer's team"]):
			return false
	# a jersey that was chosen stays what it is
	var b := _change_bob(caps)
	b[1].mine["jersey"] = Sim.JERSEY_HOME
	b[0].seats([["bob", "Bob"], null], "bob")
	b[1].poll()
	if b[1].mine["jersey"] != Sim.JERSEY_HOME or b[1].my_pick().has("jersey"):
		fail("online change: a chosen jersey became %s" % b[1].mine)
		return false
	return true

## Bob comes in while Ann plays the computer; her match ends with the server's process (the list only)
func _change_joiner(caps: Dictionary) -> bool:
	var b := _change_bob(caps)
	var lb: _FakeLobby = b[0]
	var bob: OnlineScreen = b[1]
	lb.seats([["ann", "Ann"], ["bob", "Bob"]], "ann", true)
	lb.list(true, 2)
	bob.poll()
	if not _online_has(bob, "joiner in a match", ["Ann is playing. You are in the next match.", "* I'm ready"], ["Press \"I'm ready\""]):
		return false
	lb.list(false, 2)
	bob.poll()
	if not _online_has(bob, "the match ended", ["Press \"I'm ready\" when you are."], ["is playing"]):
		return false
	# Ann left her match with Bob, who plays on: no start; alone after a match: until it is over
	var la := _FakeLobby.new("ann", "Ann")
	var ann := OnlineScreen.new("", "Ann", caps, la)
	la.hear({"op": "joined", "lobby_id": "room", "local_slot": 0, "match_caps": {"host": "server", "nhl95": caps}})
	la.update(caps, [["ann", "Ann"], ["bob", "Bob", {}, true]])
	la.room["playing"] = true
	ann.poll()
	if not _online_has(ann, "left alone", ["Bob is playing. You are in the next match.", "  Start the match"]):
		return false
	la.seats([["ann", "Ann"], null], "ann", true)
	ann.poll()
	if not _online_has(ann, "still ending", ["Your last match is still ending.", "  Start against the computer"]):
		return false
	la.list(false, 1)
	ann.poll()
	return _online_has(ann, "ended", ["* Start against the computer"], ["ending"])

## a direct match needs the leader in seat 0; one the lobby refuses is started once through the server
func _change_direct(caps: Dictionary) -> bool:
	var la := _FakeLobby.new("ann", "Ann")
	var ann := OnlineScreen.new("", "Ann", caps, la)
	var link := _FakeDirect.new(la)
	link.state = "open"
	link.ms = 10.0
	link.peer_server_ms = 90.0
	la._rtts = [90.0]
	ann.route = MatchRoute.new(la, link)
	la.hear({"op": "created", "lobby_id": "room", "local_slot": 0, "host_player_id": "ann", "match_caps": {"host": "server", "nhl95": caps}})
	la.update(caps, [["ann", "Ann", {}], ["bob", "Bob", {}, true]])
	var in_seat_0 := ann.route.direct()
	la.update(caps, [["bob", "Bob", {}, true], ["ann", "Ann", {}]])
	if not in_seat_0 or ann.route.direct():
		fail("online change: direct %s in seat 0, %s in seat 1" % [in_seat_0, ann.route.direct()])
		return false
	la.sent.clear()
	ann._direct_start = true
	for i in 2:
		la.events.append({"op": "error", "code": "relay_unavailable", "reason": "relay_host_not_seat_0"})
		ann.poll()
	var starts := la.sent.filter(func(m): return m.op == "start").map(func(m): return m.match_caps.host)
	if starts != ["server"] or ann.note != OnlineScreen.ERRORS["relay_unavailable"]:
		fail("online change: after a refused direct start %s, \"%s\"" % [la.sent, ann.note])
		return false
	return true

func _change_versions(caps: Dictionary) -> bool:
	var la := _FakeLobby.new("ann", "Ann")
	var ann := OnlineScreen.new("", "Ann", caps, la)
	var other := func(id: String, version: String) -> Dictionary:
		return {"lobby_id": id, "name": id, "game_name": LobbyClient.GAME_NAME, "game_version": version,
			"player_count": 1, "max_slots": 2}
	var mine := int(LobbyClient.GAME_VERSION)
	la.list(true, 1, "ann", [other.call("New", str(mine + 1)), other.call("Old", str(mine - 1))])
	ann.poll()
	return _online_has(ann, "versions", ["* Join Ann's room: Playing, 1 of 2", "  Join New: Reload the page",
		"  Join Old: Older version", "There is a new version of the game. Reload the page"])

class _LostLobby extends _FakeLobby:
	var up := false
	var down := false
	var retries := 0
	func connected() -> bool:
		return up
	func closed() -> bool:
		return down
	func retry() -> void:
		retries += 1
		down = false

## the server cannot be reached or says why not; the name is asked for once there is a connection
func _change_connection(caps: Dictionary) -> bool:
	var lc := _LostLobby.new("", "Player")
	var o := OnlineScreen.new("", "Player", caps, lc)
	o.wants_name = true
	o.join_wanted = "room"
	o.poll()
	if o.ask_name or not _online_has(o, "connecting", ["Connecting to the online server...", "* Back"], ["Try again"]):
		return false
	lc.down = true
	lc.error = "server_full"
	o.sel = 0
	o.poll()
	if not _online_has(o, "refused", ["* Try again", "* Back", "The server is full. Try again in a while."]) or o.rows()[o.sel].action != "retry":
		return false
	o.confirm()
	lc.error = ""
	if lc.retries != 1 or o.ask_name:
		fail("online change: Try again tried %d times" % lc.retries)
		return false
	lc.up = true
	lc.listed = true
	lc.player_id = "ann"
	lc.sent.clear()
	o.poll()
	var asks := o.ask_name
	var early := lc.sent.size()
	o.ask_name = false
	o.poll()
	if not asks or early != 0 or lc.sent.filter(func(m): return m.op == "join").size() != 1 or o.ask_name:
		fail("online change: the name asked for: %s, sent before it %d, after it %s" % [asks, early, lc.sent])
		return false
	lc.up = false
	lc.down = true
	o.poll()
	return _online_has(o, "lost", ["The connection to the online server was lost.", "* Try again"], ["Reconnect"])

## back in the room after a match: the reason is told, and the lobby hears of an end it cannot see
func _change_back(caps: Dictionary) -> bool:
	# [result, why, direct, alone, the leader, match_over sent, the note]
	for t in [[1, "", false, true, true, false, "The match is over."], [2, "", false, true, true, true, "You left the match."],
			[2, "", false, false, true, false, "You left the match."], [2, "", true, false, true, true, "You left the match."],
			[3, "Bob has left the match", true, false, true, true, "Bob has left the match."],
			[3, NetSession.RELOAD, false, false, false, false, NetSession.RELOAD + "."], [0, "", true, false, false, false, "The match ended."]]:
		var la := _FakeLobby.new("ann", "Ann")
		var ann := OnlineScreen.new("", "Ann", caps, la)
		la.hear({"op": "joined", "lobby_id": "room", "local_slot": 0, "match_caps": {"host": "server", "nhl95": caps}})
		la.update(caps, [["ann", "Ann"], ["bob", "Bob"]], "ann" if t[4] else "bob")
		la.sent.clear()
		ann.came_back(t[0], t[1], t[2], t[3])
		if ann.note != t[6] or (la.sent.size() == 1 and la.sent[0].op == "match_state") != t[5]:
			fail("online change: %s gave \"%s\" and %s" % [t, ann.note, la.sent])
			return false
	return true

## two ends of a connection by codes, without browsers: words and datagrams arrive at the other one's next poll
class _FakeCodes extends CodeLink:
	var other: _FakeCodes = null
	var words: Array[String] = []      # on their way here
	var datagrams: Array[PackedByteArray] = []
	func _init() -> void:
		super("")
		state = "open"
	func say(text: String) -> bool:
		other.words.append(text)
		return true
	func send(d: PackedByteArray) -> bool:
		other.datagrams.append(d)
		return true
	func rtt() -> float:
		return 24.0
	func poll(_now: float) -> void:
		heard.append_array(words)
		words.clear()
		inbox.append_array(datagrams)
		datagrams.clear()
		if other != null and other.state != "open" and is_open():
			state = "failed"
			why = "the connection failed"
	func close() -> void:
		state = "idle"

class _FakePanel extends RefCounted:
	var given := ""
	var left := false
	var shown: Array = []
	var said := ""
	func show(title: String, text: String, code: String, ask: String) -> void:
		shown = [title, text, code, ask]
		said = ""
	func say(words: String) -> void:
		said = words
	func hide() -> void:
		shown = []

## a CodeLink whose state the test sets; take() reads real codes
class _WaitingCodes extends CodeLink:
	var took: Array[String] = []
	func invite(_now_ms: float) -> void:
		state = "gathering"
	func take(text: String, _now_ms: float) -> String:
		took.append(text)
		return "" if text == "right" else "none"
	func poll(_now_ms: float) -> void:
		pass

## Play a friend before the room: its page, and what the panel shows while the codes go back and forth
func friend_page_tests() -> void:
	var page := FriendScreen.new("Ann", "stun.example.org:19302")
	var seen := []
	for i in 3:
		var p := page.page()
		seen.append([str(page.act("confirm")), "stun.example.org " in p["help"][1], FriendScreen.PRIVACY in p["help"][1]])
		page.act("south")
	if seen != [["invite", true, true], ["reply", true, true], ["name", false, false]] or page.sel != 0 or page.act("escape") != "back" \
			or page.rows()[2]["value"] != "Ann" or not "same home network" in FriendScreen.new("Ann", "").page()["help"][1]:
		fail("Play a friend: the page %s" % str(seen))
		return
	for invites in [true, false]:
		var panel := _FakePanel.new()
		var codes := _WaitingCodes.new("")
		var ex := CodeExchange.new(invites, "", codes, panel)
		ex.poll(0.0)
		if panel.shown[0] != ("One moment" if invites else "I have a code") or (panel.shown[3] == "") != invites:
			fail("codes: the beginning shows %s" % str(panel.shown))
			return
		if invites:
			codes.state = "offered"
			codes.code = "CODE"
			ex.poll(0.0)
			if panel.shown[2] != "CODE" or panel.shown[3] == "" or not CodeExchange.SITE_NOTE in panel.shown[1]:
				fail("codes: the invite shows %s" % str(panel.shown))
				return
		panel.given = "wrong"
		ex.poll(0.0)
		if panel.said != CodeLink.WRONG["none"] or panel.given != "":
			fail("codes: a wrong paste says \"%s\"" % panel.said)
			return
		panel.given = "right"
		codes.code = "" if invites else "REPLY"
		codes.state = "answered"
		ex.poll(0.0)
		if codes.took != ["wrong", "right"] or panel.shown[0] != ("Connecting" if invites else "Send the reply") or panel.shown[2] != codes.code:
			fail("codes: after the right paste %s" % str(panel.shown))
			return
		codes.state = "failed"
		ex.poll(0.0)
		if panel.shown[0] != "No connection" or not "another network" in panel.shown[1]:
			fail("codes: a failure shows %s" % str(panel.shown))
			return
		panel.left = true
		ex.poll(0.0)
		if not ex.left:
			fail("codes: Back is not heard")
			return
		# hidden for a question and shown again
		ex.hide()
		ex.poll(0.0)
		if ex.left or panel.shown[0] != "No connection":
			fail("codes: the panel does not come back")
			return
		ex.close()
		if not panel.shown.is_empty() or codes.state != "idle":
			fail("codes: Back leaves %s" % codes.state)
			return
	print("play a friend: the page and the panel ok")

## a room between two pages without any lobby (CodeRoom): the online room's own page, from the first word to a match,
## another one, and the end; and what a changed page of the other player could send
func code_room_tests() -> void:
	var caps := {"home": 1, "away": 2, "set_home": 0, "set_away": 0, "period_length": 60, "goalie_rebounds": 1}
	var links := [_FakeCodes.new(), _FakeCodes.new()]
	links[0].other = links[1]
	links[1].other = links[0]
	var rooms := [CodeRoom.new(links[0], true, "Ann", caps), CodeRoom.new(links[1], false, "Bob", {"period_length": 300})]
	var path := "user://test_code_room.cfg"
	DirAccess.remove_absolute(path)
	var pages: Array[OnlineScreen] = []
	for r in rooms:
		pages.append(OnlineScreen.new("", r.display_name, r._choice, r))
		pages[-1].name_path = path
	var ann := pages[0]
	var bob := pages[1]
	if not _online_has(ann, "code room before", ["* Back", "when your friend is back"], ["Try again", "server"]):
		return
	var both := func(times := 4) -> Array:
		var started := [false, false]
		for i in times:
			for k in 2:
				started[k] = pages[k].poll() or started[k]
		return started
	both.call()
	if not _online_has(ann, "code room, who invited", ["Home: Ann - ", "Away: Bob - ", "Connection: Direct", "Delay: 12 ms", "Waiting for Bob to be ready", "  Start the match", "* Leave the room"],
			["Always use the server", "invite link", "Computer"]) \
			or not _online_has(bob, "code room, who replied", ["Home: Ann - ", "Away: Bob - ", "* I'm ready", "Delay: 12 ms"], ["Start", "Always use the server", "Computer"]):
		return
	if rooms[1].room_choice().get("period_length") != 60.0 or rooms[1].room_name != "Ann's room" or rooms[0].is_leader() == rooms[1].is_leader():
		fail("code room: the settings are those of who invited: %s" % str(rooms[1].room))
		return
	# the other one's team, then Ready, the countdown on both pages and the start
	_online_select(bob, "my_team")
	bob.change(1)
	OS.delay_msec(OnlineScreen.SEND_MS + 10)
	both.call()
	var session := 0
	for match_number in 2:
		_online_select(bob, "ready")
		bob.confirm()
		both.call()
		if not _online_has(ann, "code room, ready", ["* Start the match"]):
			return
		_online_select(ann, "start")
		ann.confirm()
		both.call()
		if not _online_has(bob, "code room, countdown", ["The match starts in 3"]) or not _online_has(ann, "code room, countdown", ["* Cancel the start"]):
			return
		if both.call() != [false, false]:
			fail("code room: a start before the countdown is over")
			return
		ann._count_from -= OnlineScreen.COUNTDOWN_MS
		if both.call(3) != [true, true]:
			fail("code room: match %d did not start for both" % match_number)
			return
		var m := [ann.take_match(), bob.take_match()]
		if m[0].size() != 5 or m[1].size() != 5 or m[0][1] != m[1][1] or m[0][1] == session or [m[0][2], m[1][2]] != [0, 1] \
				or str(m[0][3]) != str(m[1][3]) or m[0][4] != [true, true] or m[0][3]["away"] != bob.mine["team"] or m[0][3]["home"] != 1:
			fail("code room: match %d is not the same for both:\n%s\n%s" % [match_number, str(m[0]).left(600), str(m[1]).left(600)])
			return
		session = m[0][1]
		var nets := []
		for k in 2:
			rooms[k].direct_launch = false
			var net := DirectSession.new(links[k], session, k, m[k][3])
			net.meet(rooms[k])
			net.begin(Sim.new(), func(_n): return 40)
			nets.append(net)
		if nets[0].names != ["Ann", "Bob"]:
			fail("code room: the match knows the players as %s" % str(nets[0].names))
			return
		var now := 1000.0
		for f in 240:
			now += NetClient.TICK_MS
			for k in 2:
				rooms[k].poll(now)
				nets[k].poll(now, 8)
				nets[k].rollback.advance(func() -> void: nets[k].game.speech.heard.clear())
		if nets[0].state != "playing" or nets[1].state != "playing" or nets[0].referee.through < 150 or not nets[0].referee.desyncs.is_empty():
			fail("code room: match %d: %s, %s, %d steps, %s" % [match_number, nets[0].state, nets[1].state, nets[0].referee.through, str(nets[0].referee.desyncs)])
			return
		# one leaves the match: the other one's ends too, and both are in the room again
		nets[1 - match_number].leave()
		nets[match_number].poll(now + 16.0, 8)
		if nets[match_number].close_reason != DirectSession.GONE:
			fail("code room: leaving match %d told the other one \"%s\"" % [match_number, nets[match_number].close_reason])
			return
		ann.came_back(2, "", true, false)
		bob.came_back(3, "Ann has left the match", true, false)
		both.call()
		if not _online_has(bob, "code room, after match %d" % match_number, ["* I'm ready", "Ann has left the match."]) or not rooms[0].connected():
			return
	# who replied can change only the own seat: not the settings, and it can't start
	var before := str(rooms[0]._caps_now)
	for word in [{"op": "set_match_caps", "match_caps": {"nhl95": {}}}, {"op": "start"}, {"op": "start", "match_caps": {}}, {"op": "set_match_caps"},
			{"op": "set_ready", "ready": "yes", "mod_offer": 7}, {"op": "set_ready", "mod_offer": {"nhl95": "x".repeat(5000)}}, {"op": 5}, {}]:
		rooms[1].send(word)
	links[1].say("[1,2]")
	links[1].say("{\"op\":\"hello\",\"display_name\":[1]}".repeat(2))
	if both.call() != [false, false] or str(rooms[0]._caps_now) != before or rooms[0].seat(1).ready or rooms[0].seat(1).mod_offer.get("nhl95") is String:
		fail("code room: who replied changed more than the own seat: %s" % str(rooms[0].room))
		return
	# and what the other one could say of the room
	for word in [{"op": "lobby_update"}, {"op": "lobby_update", "slots": 5, "match_caps": []}, {"op": "lobby_update", "slots": [7, {"slot": {}, "display_name": {}, "ready": 1, "mod_offer": []}, {}, {}],
			"match_caps": {"nhl95": {"countdown": "x"}}, "session_id": "x"}, {"op": "relay_ticket", "ok": true}, {"op": "welcome", "player_id": "1"}]:
		links[0].say(JSON.stringify(word))
		both.call(1)
		_online_text(bob)
	if rooms[1].player_id != "2" or not rooms[1].ticket.is_empty() or rooms[1].seated() != 1:
		fail("code room: a wrong word of the room was taken: %s" % str(rooms[1].room))
		return
	# one leaves: over for both, and the page says why
	rooms[0]._tell("lobby_update")
	both.call()
	_online_select(bob, "leave")
	if not bob.confirm():
		fail("code room: leaving does not close the page")
		return
	both.call()
	if not _online_has(ann, "code room, left", ["* Back", "Bob left the room. Make a new invite to play again."], ["Try again", "server"]) or not rooms[0].closed():
		return
	# (closing the page says the same: a match going on hears that Bob left, not that the connection is bad)
	var going := DirectSession.new(links[0], 5, 0, OnlineMatch.config(caps))
	going.poll(0.0)
	if going.state != "closed" or going.close_reason != DirectSession.GONE:
		fail("code room: the match of who stays ends with %s" % going.close_reason)
		return
	# the connection is lost
	var more := [_FakeCodes.new(), _FakeCodes.new()]
	more[0].other = more[1]
	more[1].other = more[0]
	var lost := CodeRoom.new(more[0], true, "Ann", caps)
	var page := OnlineScreen.new("", "Ann", caps, lost)
	more[1].say("{\"op\":\"hello\",\"display_name\":\"Cee\"}")
	for i in 3:
		page.poll()
	more[1].state = "failed"
	for i in 3:
		page.poll()
	if not _online_has(page, "code room, lost", ["The connection to Cee was lost."], ["Try again"]):
		return
	page.close()
	for l in links + more:
		l.other = null
	DirAccess.remove_absolute(path)
	print("code room: two matches without a lobby, wrong words refused, both ends told")

func online_room_tests() -> void:
	var caps := {"home": 1, "away": 2, "set_home": 0, "set_away": 0, "period_length": 120,
		"option_flags": 0x7bff & ~2, "line_auto": true, "speed": 2, "shot_power": 1, "pass_speed": 1,
		"over_glass_shots": 1, "goalie_envelope": 32, "goalie_envelope_depth": 8, "goalie_away": false,
		"skaters_away": 3, "goalie_rebounds": 1}
	var name_of := func(s: int, t: int) -> String:
		for x in FrontMenu.team_list(RosterSets.exhibition_database(s)):
			if x[0] == t:
				return x[1]
		return "missing"
	var home1: String = name_of.call(0, 1)
	var away2: String = name_of.call(0, 2)
	# the creator alone
	var lc := _FakeLobby.new("ann", "Ann")
	var ann := OnlineScreen.new("", "Ann", caps, lc)
	ann.poll()
	lc.hear({"op": "created", "lobby_id": "room", "local_slot": 0, "host_player_id": "ann",
		"slots": [{"slot": 0, "player_id": "ann", "display_name": "Ann", "ready": false}],
		"match_caps": {"host": "server", "nhl95": caps}})
	ann.poll()
	var first := {"op": "set_ready", "ready": false, "mod_offer": {"nhl95": {"set": 0, "team": 1}}}
	if lc.sent != [first]:
		fail("online room: entering sent %s" % str(lc.sent))
		return
	if not _online_has(ann, "creator alone", ["Home: Ann - %s (NHL 94-95 Original)" % home1,
			"Away: Waiting for a player - %s (NHL 94-95 Original)" % away2, "* My roster set: NHL 94-95 Original",
			"* My team: " + home1, "* Computer's team: " + away2, "* Start against the computer"]):
		return
	# the computer's team: the room's choices again, the whole of them
	lc.sent.clear()
	lc.update(caps, [["ann", "Ann", {"set": 0, "team": 1}]])
	if not _online_select(ann, "cpu_team"):
		fail("online room: no computer's team row")
		return
	ann.change(1)
	ann.poll()
	var want: Dictionary = caps.duplicate()
	want["away"] = ann.cpu["team"]
	if lc.sent.size() != 1 or lc.sent[0].op != "set_match_caps" or lc.sent[0].match_caps.host != "server" \
			or OnlineMatch.config(lc.sent[0].match_caps.nhl95) != OnlineMatch.config(want) or ann.cpu["team"] == 2:
		fail("online room: the computer's team sent %s" % str(lc.sent))
		return
	# a held key: few messages, the last value sent, at the latest before Start
	lc.sent.clear()
	if not _online_select(ann, "my_team"):
		fail("online room: no team row")
		return
	for i in 10:
		ann.change(1)
		ann.poll()
	if lc.sent.size() > 1:
		fail("online room: a held key sent %d messages at once" % lc.sent.size())
		return
	_online_select(ann, "start")
	ann.confirm()
	if lc.sent.size() < 2 or lc.sent[-1].op != "start" or lc.sent[-2].op != "set_ready" \
			or lc.sent[-2].mod_offer.nhl95 != ann.my_pick():
		fail("online room: Start sent %s, the pick is %s" % [str(lc.sent), str(ann.mine)])
		return
	# wrap both ways, and the timer by itself
	var teams := FrontMenu.team_list(RosterSets.exhibition_database(0))
	ann.mine = {"set": 0, "team": teams[0][0], "jersey": 0}
	_online_select(ann, "my_team")
	ann.change(-1)
	if ann.mine["team"] != teams[-1][0]:
		fail("online room: no wrap to the last team")
		return
	ann.change(1)
	if ann.mine["team"] != teams[0][0]:
		fail("online room: no wrap to the first team")
		return
	ann.change(1)                    # not the team the room shows
	lc.sent.clear()
	ann._send_due(ann._mine_ms + 100)
	var early := lc.sent.size()
	ann._send_due(ann._mine_ms + 300)
	ann._send_due(ann._mine_ms + 300)
	if early != 0 or lc.sent.size() != 1 or lc.sent[0].mod_offer.nhl95 != ann.my_pick():
		fail("online room: the last value was sent as %s" % str(lc.sent))
		return
	ann.cpu = {}                     # the test's room never took it
	ann._send_due(ann._mine_ms + 2500)     # the room never showed it: once more
	if lc.sent.size() != 2:
		fail("online room: a lost pick is not sent again")
		return
	# a roster set with its own teams
	_online_select(ann, "my_set")
	ann.change(-1)
	var last: int = RosterSets.installed().back()
	if ann.mine["set"] != last or not _online_has(ann, "set changed", ["My roster set: " + RosterSets.roster_set_name(last)]):
		fail("online room: the roster set did not change: %s" % str(ann.mine))
		return
	# a second player: no computer, and no start before the other is ready
	_online_select(ann, "start")
	lc.update(caps, [["ann", "Ann", {"set": 3, "team": 31}], ["bob", "Bob", {"set": 4, "team": 2}]])
	ann.poll()
	if not ann.rows()[ann.sel].enabled or not _online_has(ann, "creator, the other not ready",
			["  Start the match", "Waiting for Bob to be ready."], ["Computer's", "Bob - ready"]):
		return
	_online_select(ann, "my_team")
	lc.update(caps, [["ann", "Ann", {"set": 3, "team": 31}], ["bob", "Bob", {"set": 4, "team": 2}, true]])
	ann.poll()
	var offered: String = ann.rows()[ann.sel].action
	_online_select(ann, "my_team")
	ann.poll()                       # (only when it happens: the creator may move away again)
	var stayed: String = ann.rows()[ann.sel].action
	_online_select(ann, "start")
	lc.update(caps, [["ann", "Ann", {"set": 3, "team": 31}], ["bob", "Bob", {"set": 4, "team": 2}, true]])
	ann.poll()
	if offered != "start" or stayed != "my_team" or ann.rows()[ann.sel].action != "start":
		fail("online room: the selection moved to %s when a player joined" % ann.rows()[ann.sel].label)
		return
	var both := ["Home: Ann - %s (NHL 26-27)" % name_of.call(3, 31), "Away: Bob - %s (International 26-27)" % name_of.call(4, 2)]
	var bob_ready := [both[0], both[1].replace("Bob - ", "Bob - ready - ")]
	if not _online_has(ann, "creator of two", bob_ready + ["* Start the match"], ["Computer's", "to be ready"]):
		return
	# the joiner: starts from its own Exhibition away team, sees the creator's settings and not its own
	var lb := _FakeLobby.new("bob", "Bob")
	var bob := OnlineScreen.new("", "Bob", {"home": 5, "away": 3, "set_home": 0, "set_away": 4, "period_length": 1200}, lb)
	lb.hear({"op": "joined", "lobby_id": "room", "local_slot": 1, "match_caps": {"nhl95": caps}})
	bob.poll()
	if lb.sent.size() != 1 or lb.sent[0].mod_offer.nhl95 != {"set": 4, "team": 3, "pack": RosterPacks.digest(4), "roster": GuestTeam.wrap(4, 3)}:
		fail("online room: the joiner sent %s" % str(lb.sent))
		return
	lb.update(caps, [["ann", "Ann", {"set": 3, "team": 31}], ["bob", "Bob", {"set": 4, "team": 2}]])
	bob.poll()
	var settings := ["Period length: 2 ", "Penalties: On", "Offsides: Off", "Line changes: Auto", "Two line pass: On",
		"Injuries: Original", "Shot power: Hard", "Skating speed: Faster", "Pass speed: 1.3x", "Shots over the glass: Off",
		"Goalie coverage: Exaggerated", "Goalie: Manual / Auto", "Skaters: 5 / 3", "Drop pass: ", "Pass hesitation: ",
		"Shot hesitation: ", "Goalie rebounds: Custom", "Blue line: 1%", "Goal crease: 10%", "Traffic: 100%", "Shot accuracy: 100%",
		"Shot velocity: 0%", "Goalie skill: 0%", "To corner / rink / goal: 90% / 0% / 10%"]
	if not _online_has(bob, "joiner", both + settings + ["* My team: " + name_of.call(4, 3), "* I'm ready",
			"Press \"I'm ready\""], ["Computer's", "* Start"]):
		return
	if not _online_has(ann, "creator's settings", settings):
		return
	# garbage from the other side: the creator's choice for the side, as in from_launch
	lb.update({"home": 1, "away": "x", "speed": {}}, [["ann", "Ann", {"set": "x", "team": 99}], ["bob", "Bob"]])
	if not _online_has(bob, "garbage", ["Home: Ann - %s (NHL 94-95 Original)" % home1, "Period length: 5 ", "Skating speed: Original"]):
		return
	# a team of a roster set that this game does not have: said so, and no start
	lc.update(caps, [["ann", "Ann", {"set": 3, "team": 31}], ["bob", "Bob", {"set": 77, "team": 1}, true]])
	if not _online_has(ann, "missing set", ["Away: Bob - ready - A team your game does not have", "Your game does not have the roster set"],
			["* Start the match"]):
		return
	# one whose team came with the pick: shown by its name, and played
	lc.update(caps, [["ann", "Ann", {"set": 3, "team": 31}], ["bob", "Bob", {"set": "harbor_league", "team": 3, "pack": "0123456789abcdef", "roster": GuestTeam.wrap(4, 3)}, true]])
	if not _online_has(ann, "a team that came with the pick", ["Away: Bob - ready - %s (%s)" % [name_of.call(4, 3), RosterSets.roster_set_name(4)], "* Start the match"],
			["does not have"]):
		return
	GuestTeam.forget()
	# the longest room fits above the keys, with the longest names and values
	lc.update(caps, [["ann", "Ann"]])
	ann.link_base = "https://x/"             # the most rows: a creator alone, in a browser
	ann.note = "Your edited lines cannot be used online: the team's own lines are played."
	var gf := _make_gf()
	var paper := Paper.new(gf)
	for o in [ann, bob]:
		var bad := paper.wrong(o.page())
		if bad != "" or paper.hits("row").size() != o.rows().size():
			fail("online room: the page does not fit: %s" % bad)
			return
	for n in range(1, 10):
		var at := OnlineScreen.room_layout(n)
		if at["note"] + OnlineScreen.NOTE_H > MenuPaint.BAR_Y or at["pitch"] < 42:
			fail("online room: %d rows leave no room for the line under them: %s" % [n, at])
			return
	if ann.rows().size() != 9:
		fail("online room: a creator alone in a browser has %d rows" % ann.rows().size())
		return
	var worst := {"period_length": 30, "option_flags": LeagueSetup.set_injury_mode(0x7bff, 7), "line_auto": true,
		"shot_power": 2, "speed": 2, "goalie_envelope": 32, "goalie_rebounds": 1,
		"rebound_pcts": [100, 100, 100, 100, 100, 100, 100, 0]}
	var wide := MenuView.W - MenuPaint.X - MenuSheet.SPLIT - 56
	for s in OnlineScreen.settings_text(OnlineMatch.config(worst)):
		if paper.sheet.v.tw(s[0] + "  " + s[1], MenuPaint.SMALL) > wide:
			fail("online room: the setting %s runs into its value %s" % s)
			return
	# (two lines are kept for what a player has chosen for itself)
	for s: int in RosterSets.installed():
		for t in OnlineMatch.set_database(s, ann._dbs).team_count():
			for n in 25:
				if OnlineMatch.team_info(s, t, ann._dbs).player(n) != null:
					var own: String = ann._own_text({"set": s, "team": t, "cursor": Sim.CURSOR_NUMPOS_ALL,
						"lock": Sim.LOCK_PLAYER, "player": n, "lines": "x"})
					if Array(own.split("\n")).any(func(l): return paper.sheet.v.tw(l, MenuPaint.SMALL) > 1000 - 154 - OnlineScreen.KIT_W):
						fail("online room: too long for its place: %s" % own)
						return
	# outside a room, and without a server
	lc.lobby_id = ""
	lc.server_hosting = true
	ann.note = ""
	lc.lobbies = [{"name": "Bob's room", "lobby_id": "b", "player_count": 1, "max_slots": 2},
		{"name": "Full room", "lobby_id": "c", "player_count": 2, "max_slots": 2, "playing": true}]
	if not _online_has(ann, "lobby", ["* Create a room", "* Practise against the computer", "* Join Bob's room: 1 of 2",
			"  Join Full room: Playing", "Playing as Ann"]) or paper.wrong(ann.page()) != "":
		return
	lc.lobbies = []
	if not _online_has(ann, "empty lobby", ["Nobody has a room open."]):
		return
	lc.server_hosting = false
	if not _online_has(ann, "no hosting", ["  Create a room", "The server does not host matches right now."]):
		return
	var alone := OnlineScreen.new("ws://127.0.0.1:1/ws", "Ann", caps)
	if not _online_has(alone, "no server", ["* Back"]) or not "online server" in alone.page()["help"][1] \
			or paper.wrong(alone.page()) != "":
		fail("online: nothing told without a server: %s" % alone.page())
		return
	alone.close()
	ann.link_base = ""
	paper.done()
	gf.free()
	if not _online_jerseys(caps) or not _online_own_rows(caps) or not _online_solo(caps) or not _online_ready(caps) or not _online_name_and_link(caps) \
			or not _online_way(caps):
		return
	# Left/Right come through the front menu's actions, and the keys are named on the page
	var fm := FrontMenu.new(null)
	fm.online = bob
	_online_select(bob, "my_team")
	var before := bob.mine
	fm.online_action("east")
	var moved := bob.mine
	fm.online_action("west")
	if moved == before or bob.mine != before or not ["change", "Change"] in bob.page()["hints"]:
		fail("online room: Left/Right through the front menu")
		return
	if fm.online_action("north") or not fm.online_action("escape"):
		fail("online room: Esc does not leave the page, or something else does")
		return
	print("online room: creator, joiner and creator alone, lobby and no server fit")
	print(_online_text(ann))
	print(_online_text(bob))
