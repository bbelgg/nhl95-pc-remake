extends "res://tests/TestSuite.gd"
## The match scene around the simulation (view/Main.gd): what the front end's screens cover, the pause
## when the player goes elsewhere, the keys that work online too, and that a picture is worked out
## once however many steps came. The HD graphics' own look has tools in tests/hd (docs/HD.md).

const MAIN := preload("res://view/Main.gd")
const DrawnScene := preload("res://view/DrawnScene.gd")
const Studio := preload("res://view/hd/studio.gd")

## the program around a match
class Around extends Node:
	var glide := false
	var covers := []
	var warnings := []
	var results := []
	func front_over_match(on: bool) -> void:
		covers.append(on)
	func warn_before_leaving(on: bool) -> void:
		warnings.append(on)
	func match_finished(result: int) -> void:
		results.append(result)

## the front end: its pause screen stays until the test answers it
class Screens extends FrontEnd:
	signal answered(code: int)
	var opened := 0
	func pause_menu(_variant: int, _m: Node) -> int:
		opened += 1
		return await answered

## writes down which steps it was asked to keep
class Strides extends HdPack:
	var asked := {}
	var picture := ImageTexture.new()
	func texture(_frame: int, _team: int, _shape: Shpi.Shape) -> Texture2D:
		return picture
	func stride(e: Entity, _team: int, step: int, _carrying := false) -> Array:
		asked.get_or_add(e.slot, []).append(step)
		return []

## the tree is running: a match added to it now is ready at once
func _frame() -> void:
	async_ok = true
	async_deadline = Time.get_ticks_msec() + 30000
	await process_frame
	async_ok = false

var _around: Around
var _front: Screens

## a match on the tree that moves only when the test says so
func _match(with_front: bool, extra := {}) -> Node:
	seed(95)
	var m = load("res://view/Main.tscn").instantiate()
	m.config = {"home": 3, "away": 14, "user1": 1, "user2": 0, "anthem": false}
	m.config.merge(extra, true)
	_around = Around.new()
	m.app = _around
	_front = Screens.new() if with_front else null
	m.front = _front
	root.add_child(m)
	m.set_physics_process(false)
	m.set_process(false)
	for i in 5:
		m._physics_process(1.0 / 60)
	m._process(1.0 / 60)
	return m

func _end(m: Node) -> void:
	root.remove_child(m)
	m.free()
	if _front != null:
		_front.free()
	_around.free()

func _click(at: Vector2) -> void:
	for down in [true, false]:
		var e := InputEventMouseButton.new()
		e.button_index = MOUSE_BUTTON_LEFT
		e.pressed = down
		e.position = at
		e.global_position = at
		root.push_input(e, true)

## every spot of the screen, closer together than the old menu's entries, its first list (with Exit)
## opened last
func _click_all() -> void:
	var size := root.get_visible_rect().size
	for y in range(2, int(size.y), 6):
		for x in range(int(size.x) - 4, 0, -16):
			_click(Vector2(x, y))

## a click on a screen of the front end is not for the match below it, and the match has no pause
## screen of its own there
func click_tests() -> void:
	await _frame()
	OS.set_environment("NHL_OLD_MENU", "1")       # (the one the mouse works in)
	var m = _match(true)
	if m.pause_menu != null:
		fail("clicks: a match of the front end has a second pause screen")
	m._front_pause(0)
	_click_all()
	if not _around.results.is_empty() or not m.front_busy or _front.opened != 1:
		fail("clicks: a click on the pause screen went to the match below (%s)" % str(_around.results))
	_end(m)
	# a match started without the menus has it, and there the mouse works, while it is open
	m = _match(false)
	if m.pause_menu == null:
		fail("clicks: a match without the front end has no pause screen")
	else:
		var chosen := []
		m.pause_menu.chosen.disconnect(m._on_menu)
		m.pause_menu.chosen.connect(func(what): chosen.append(what))
		m._open_pause(false)
		m.pause_menu.visible = false
		_click_all()
		if not chosen.is_empty():
			fail("clicks: the hidden pause screen took a click (%s)" % str(chosen))
		m.pause_menu.visible = true
		_click_all()
		if chosen.is_empty():
			fail("clicks: the open pause screen took none (no test)")
	_end(m)
	OS.unset_environment("NHL_OLD_MENU")
	print("clicks: the front end's screens keep them, the match's own pause screen only takes them while it shows")

## below a screen of the front end nothing of the match is worked out or drawn, and it comes back as
## it is then
func covered_tests() -> void:
	await _frame()
	var m = _match(true)
	m._front_pause(0)
	var was: int = m.picture.step
	if m.visible or m.match_ui.visible or _around.covers != [true]:
		fail("covered: the match is still drawn below the pause screen")
	m.sim.step_count += 7
	m._update_view()
	m._process(1.0 / 60)
	if m.picture.step != was:
		fail("covered: the picture was worked out below the pause screen")
	_front.answered.emit(0)
	if m.front_busy or not m.visible or not m.match_ui.visible or _around.covers != [true, false]:
		fail("covered: the match did not come back")
	m._process(1.0 / 60)
	if m.picture.step != was + 7:
		fail("covered: the match came back with its old picture")
	_end(m)
	print("covered: nothing of the match is worked out below the pause screen, and it comes back")

## the window loses the focus: only a match somebody plays here, while it runs, opens its pause screen
func left_alone_tests() -> void:
	await _frame()
	var m = _match(true)
	if m.pause_when_left:
		fail("left alone: a headless run would be paused")
	m.notification(Node.NOTIFICATION_WM_WINDOW_FOCUS_OUT)
	if _front.opened != 0:
		fail("left alone: a headless run was paused")
	m.pause_when_left = true
	for blocked in ["replay", "finished", "stars", "covered"]:
		m.mode = m.Mode.REPLAY if blocked == "replay" else m.Mode.MATCH
		m.sim.finished = blocked == "finished"
		m.sim.stars_running = blocked == "stars"
		m.front_busy = blocked == "covered"
		m.notification(Node.NOTIFICATION_WM_WINDOW_FOCUS_OUT)
		if _front.opened != 0:
			fail("left alone: paused over (%s)" % blocked)
	m.front_busy = false
	m.sim.stars_running = false
	m.notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
	m.notification(Node.NOTIFICATION_WM_WINDOW_FOCUS_OUT)
	if _front.opened != 1 or m.mode != m.Mode.PAUSED or not m.front_busy:
		fail("left alone: the pause screen opened %d times" % _front.opened)
	if _around.warnings != [true]:
		fail("left alone: the page was told %s" % str(_around.warnings))
	root.remove_child(m)
	if _around.warnings != [true, false]:
		fail("left alone: the page still warns after the match")
	root.add_child(m)
	_end(m)
	var bare = MAIN.new()
	bare.demo = true
	var demo: bool = bare._is_own_match()
	bare.demo = false
	bare.online = NetSession.new("ws://127.0.0.1:9/none", 7, 1, OnlineMatch.config({}))
	if demo or bare._is_own_match():
		fail("left alone: a demo or an online match counts as one played here")
	bare.online.close()
	bare.free()
	print("left alone: a match played here opens its pause screen, and the page warns while it runs")

## Tab, S and M in an online match: heard and seen here only, the match does not change
func online_key_tests() -> void:
	var before := OnlineMatch.save_statics()
	var m = MAIN.new()
	m.config = OnlineMatch.config({})
	m.online = NetSession.new("ws://127.0.0.1:9/none", 7, 1, m.config)
	m._read_settings()
	m.online.begin(m.sim, func(_n): return 40)
	var digest := SimDigest.of(m.sim)
	m.sim.sfx_queue.append(3)
	m.sim.music_queue.append(2)
	var queued := [m.sim.sfx_queue.duplicate(), m.sim.music_queue.duplicate(), m.sim.announcer_queue.duplicate(), m.sim.speech_busy]
	for row in [["toggle_names", "show_names"], ["toggle_sfx", "sfx_on"], ["toggle_music", "music_on"]]:
		var was: bool = m.get(row[1])
		for n in 2:
			Input.action_press(row[0])
			m._physics_process(1.0 / 60)
			Input.action_release(row[0])
			if m.get(row[1]) != (was if n == 1 else not was):
				fail("online keys: %s did not work" % row[0])
	m._stop_sounds()
	if [m.sim.sfx_queue, m.sim.music_queue, m.sim.announcer_queue, m.sim.speech_busy] != queued or SimDigest.of(m.sim) != digest:
		fail("online keys: a key of this player changed the match")
	m.online.game.finish()
	m.online.close()
	m.free()
	OnlineMatch.restore_statics(before)
	print("online keys: Tab, S and M work in an online match and leave it alone")

## three steps between two pictures: one picture is worked out, and what needs every step has it
func catch_up_tests() -> void:
	await _frame()
	var m = _match(false)
	m.glide = Glide.new()
	m._update_view()
	var pack := Strides.new()
	m.hd = pack
	m.hd_enabled = true
	m.assets_ok = true
	for e in m.sim.entities:
		if e.frame >= 0 and not m.frames.has(e.frame):
			m.frames[e.frame] = null
	var drawn: int = m.picture.step
	var first: int = m.sim.step_count
	var places := []
	for n in 3:
		m._physics_process(1.0 / 60)
		places.append(m.sim.entities.map(func(e): return Vector3(e.x, e.y, e.z) / 65536.0))
	if m.picture.step != drawn:
		fail("catch-up: a picture was worked out for a step nobody saw")
	for slot in 12:
		if m.sim.entities[slot].frame >= 0 and pack.asked.get(slot, []) != [first + 1, first + 2, first + 3]:
			fail("catch-up: man %d's motion was kept for the steps %s of %d" % [slot, str(pack.asked.get(slot)), first])
			break
	for slot in 12:
		if m.glide._pos[slot] != places[2][slot] or m.glide._prev[slot] != places[1][slot]:
			fail("catch-up: man %d does not glide from the step before to the last" % slot)
			break
	m.hd = null
	m._process(1.0 / 60)
	if m.picture.step != first + 3:
		fail("catch-up: the picture shows step %d, not %d" % [m.picture.step, first + 3])
	_end(m)
	print("catch-up: one picture for several steps, every step in the glide and the motions")

## the scene the HD graphics read, and the one place of the 3D pictures' settings
func drawn_scene_tests() -> void:
	var m = MAIN.new()
	m.set_camera(MatchSettings.CAM_FAR)
	m.sim.step_count = 120
	m.sim.puck_carrier = 4
	m.sim.user1_slot = 4
	m.steps_done = 33
	m.take_picture()
	var p = m.picture
	if p.kind != DrawnScene.LIVE or p.step != 120 or p.carrier != 4 or p.user1 != 4 or p.entities != m.sim.entities \
			or not p.far or p.scale() != m.FAR_SCALE or p.room != Vector2(m.FAR_VIEW_W, m.FAR_VIEW_H):
		fail("drawn scene: the match")
	m.mode = m.Mode.HIGHLIGHT
	m.take_picture()
	if p.kind != DrawnScene.HIGHLIGHT or p.step != 33:
		fail("drawn scene: a highlight")
	m.mode = m.Mode.REPLAY
	var f := ReplayFrame.new()
	f.puck_carrier = 8
	f.user1_slot = -1
	m.sim.replay.frame = f
	m.sim.replay.wrapped = true
	m.sim.replay.write = Replay.FRAME * 10
	m.sim.replay.read = Replay.FRAME * 7
	m.take_picture()
	if p.kind != DrawnScene.REPLAY or p.carrier != 8 or p.user1 != -1 or p.entities != f.entities \
			or p.step != (Replay.SIZE / Replay.FRAME - 3) * 2:
		fail("drawn scene: the tape (step %d)" % p.step)
	p.fit = 1.0
	p.close_up = 1.25
	p.fine = 4.0
	if p.on_pixel(Vector2(1.29, 0.71)) != Vector2(1.2, 0.8) or m._cam_scale() != m.FAR_SCALE * 1.25:
		fail("drawn scene: whole pixels %s" % str(p.on_pixel(Vector2(1.29, 0.71))))
	if [5, 6, 11, 12].map(DrawnScene.team_of) != [0, 1, 1, -1]:
		fail("drawn scene: teams")
	m.free()
	if [Studio.edges(true, true), Studio.edges(false, true), Studio.edges(true, false)] != [Viewport.MSAA_2X, Viewport.MSAA_4X, Viewport.MSAA_4X] \
			or [Studio.fineness(1.0, true), Studio.fineness(4.2, true), Studio.fineness(40, true), Studio.fineness(40, false)] != [4, 5, 7, 10]:
		fail("drawn scene: the 3D pictures' settings")
	for name in DirAccess.get_files_at("res://view/hd"):
		if not name.ends_with(".gd"):
			continue
		var code := FileAccess.get_file_as_string("res://view/hd/" + name)
		for word in ["game._", "host._", "get_physics_interpolation_fraction", "own_world_3d"]:
			if code.contains(word) and not (name == "studio.gd" and word == "own_world_3d"):
				fail("drawn scene: view/hd/%s has %s" % [name, word])
	print("drawn scene: the match, a highlight and the tape; one place for the 3D pictures' settings")
