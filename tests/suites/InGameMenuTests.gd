extends "res://tests/TestSuite.gd"
## InGameMenuTests: split out of the former single-file tests/run_tests.gd.
## The runner (tests/run_tests.gd) calls the entry points in the original order.

const SettingText := preload("res://frontend/SettingText.gd")
const HowToPlay := preload("res://frontend/HowToPlay.gd")

## Camera setting (MatchSettings.camera) shared by the Exhibition Match Settings
## column and the in-game Game Settings screen: three values in order, Fixed
## Width Close default, settings.cfg persistence, setup transfer, per-mode
## view geometry with the historically reconstructed Original mapping
func camera_tests() -> void:
	_cam_session()
	_cam_settings_rows()
	_cam_transfer()
	_cam_geometry()
	_cam_close_unchanged()
	_cam_far()
	_cam_switch_live()
	_glide_motion()
	_cam_far_stable()
	_cam_overlay_mapping()
	_cam_far_actors()

## model: labels, default, clamp, cycling, disk persistence, env override
func _cam_session() -> void:
	var keep_cam := MatchSettings.camera
	var bak := _cam_cfg_backup()
	MatchSettings.camera = MatchSettings.CAM_CLOSE
	if MatchSettings.CAM_LABELS != ["Fixed Width Far", "Fixed Width Close", "Original"]:
		fail("camera labels %s" % str(MatchSettings.CAM_LABELS))
		MatchSettings.camera = keep_cam
		return
	if MatchSettings.camera_clamped(-1) != MatchSettings.CAM_CLOSE or MatchSettings.camera_clamped(3) != MatchSettings.CAM_CLOSE \
			or MatchSettings.camera_clamped(99) != MatchSettings.CAM_CLOSE \
			or MatchSettings.camera_clamped(0) != MatchSettings.CAM_FAR or MatchSettings.camera_clamped(2) != MatchSettings.CAM_ORIG:
		fail("camera clamp did not fall back to Close")
		MatchSettings.camera = keep_cam
		return
	MatchSettings.camera = MatchSettings.CAM_CLOSE
	MatchSettings.camera_cycle(1)
	if MatchSettings.camera != MatchSettings.CAM_ORIG:
		fail("camera cycle Close -> Original")
		MatchSettings.camera = keep_cam
		return
	MatchSettings.camera_cycle(1)
	if MatchSettings.camera != MatchSettings.CAM_FAR:
		fail("camera cycle did not wrap Original -> Far")
		MatchSettings.camera = keep_cam
		return
	MatchSettings.camera_cycle(-1)
	if MatchSettings.camera != MatchSettings.CAM_ORIG:
		fail("camera cycle did not step back Far -> Original")
		MatchSettings.camera = keep_cam
		return
	MatchSettings.camera_cycle(-1)
	if MatchSettings.camera != MatchSettings.CAM_CLOSE:
		fail("camera cycle did not step back Original -> Close")
		MatchSettings.camera = keep_cam
		return
	# disk round-trip through the real settings file
	MatchSettings.camera = MatchSettings.CAM_FAR
	MatchSettings.save_camera()
	MatchSettings.camera = MatchSettings.CAM_CLOSE
	MatchSettings.load_camera()
	if MatchSettings.camera != MatchSettings.CAM_FAR:
		fail("camera save/load round-trip lost Far")
		MatchSettings.camera = keep_cam
		_cam_cfg_restore(bak)
		return
	# bad stored values fall back to Close
	var cfg := ConfigFile.new()
	cfg.load(_cam_cfg_path())
	cfg.set_value("view", "camera", 7)
	cfg.save(_cam_cfg_path())
	MatchSettings.load_camera()
	if MatchSettings.camera != MatchSettings.CAM_CLOSE:
		fail("camera bad value did not fall back to Close")
		MatchSettings.camera = keep_cam
		_cam_cfg_restore(bak)
		return
	# a missing file means a new installation: Close
	_cam_cfg_restore([false, PackedByteArray()])
	MatchSettings.load_camera()
	if MatchSettings.camera != MatchSettings.CAM_CLOSE:
		fail("camera missing file did not default to Close")
		MatchSettings.camera = keep_cam
		_cam_cfg_restore(bak)
		return
	# NHL_CAMERA overrides file and default alike
	cfg.load(_cam_cfg_path())
	cfg.set_value("view", "camera", MatchSettings.CAM_FAR)
	cfg.save(_cam_cfg_path())
	OS.set_environment("NHL_CAMERA", "2")
	MatchSettings.load_camera()
	OS.set_environment("NHL_CAMERA", "")
	if MatchSettings.camera != MatchSettings.CAM_ORIG:
		fail("camera env override lost")
		MatchSettings.camera = keep_cam
		_cam_cfg_restore(bak)
		return
	MatchSettings.camera = keep_cam
	_cam_cfg_restore(bak)
	print("camera model: labels, default, clamp, cycle, persistence, env ok")

## both settings menus expose the same three values with the same cycling;
## the camera never leaks into option_flags
func _cam_settings_rows() -> void:
	var keep_cam := MatchSettings.camera
	var bak := _cam_cfg_backup()
	MatchSettings.camera = MatchSettings.CAM_FAR
	var rows := FrontMenu.settings_entries(0x7bff, 2, true)
	var at := InGameScreens.setting_index("Camera")
	if rows.size() != 16 or at < 0:
		fail("camera settings row missing")
		MatchSettings.camera = keep_cam
		_cam_cfg_restore(bak)
		return
	var e: MenuHub.Entry = rows[at]
	if e.values != PackedStringArray(MatchSettings.CAM_LABELS) or e.value != MatchSettings.CAM_FAR:
		fail("camera entry values %s at %d" % [str(e.values), e.value])
		MatchSettings.camera = keep_cam
		_cam_cfg_restore(bak)
		return
	MatchSettings.camera = MatchSettings.CAM_CLOSE
	if FrontMenu.toggled_flags(0x7bff, at, true) != 0x7bff or MatchSettings.camera != MatchSettings.CAM_ORIG:
		fail("camera toggle Close -> Original wrong")
		MatchSettings.camera = keep_cam
		_cam_cfg_restore(bak)
		return
	if FrontMenu.toggled_flags(0x7bff, at, true) != 0x7bff or MatchSettings.camera != MatchSettings.CAM_FAR:
		fail("camera toggle did not wrap Original -> Far")
		MatchSettings.camera = keep_cam
		_cam_cfg_restore(bak)
		return
	if FrontMenu.toggled_flags(0x7bff, at, false) != 0x7bff or MatchSettings.camera != MatchSettings.CAM_ORIG:
		fail("camera toggle did not step back Far -> Original")
		MatchSettings.camera = keep_cam
		_cam_cfg_restore(bak)
		return
	# the in-game screen reuses the same rows and toggle
	if InGameMenu.settings_specs().size() != 16:
		fail("camera in-game specs missing the row")
		MatchSettings.camera = keep_cam
		_cam_cfg_restore(bak)
		return
	var grows := InGameMenu.settings_entries(0x7bff, 2, true)
	if grows.size() != 16 or (grows[at] as MenuHub.Entry).values != PackedStringArray(MatchSettings.CAM_LABELS):
		fail("camera in-game entries differ")
		MatchSettings.camera = keep_cam
		_cam_cfg_restore(bak)
		return
	MatchSettings.camera = MatchSettings.CAM_CLOSE
	if InGameMenu.settings_toggle(0x7bff, at, true) != 0x7bff or MatchSettings.camera != MatchSettings.CAM_ORIG:
		fail("camera in-game toggle wrong")
		MatchSettings.camera = keep_cam
		_cam_cfg_restore(bak)
		return
	MatchSettings.camera = keep_cam
	_cam_cfg_restore(bak)
	print("camera settings: both menus share values and cycling ok")

## transfer: the setup carries MatchSettings.camera into Main (FrontEnd.play_game
## packs it); direct launches read the saved preference or the env override
func _cam_transfer() -> void:
	var keep_cam := MatchSettings.camera
	var bak := _cam_cfg_backup()
	var MainScript := load("res://view/Main.gd")
	if MainScript == null:
		fail("camera transfer (no Main script)")
		MatchSettings.camera = keep_cam
		_cam_cfg_restore(bak)
		return
	var m = MainScript.new()
	m.config = {"camera": MatchSettings.CAM_ORIG, "option_flags": 0x7bff}
	m._read_settings()
	if m.camera_mode != MatchSettings.CAM_ORIG:
		fail("camera setup transfer lost Original")
		m.queue_free()
		MatchSettings.camera = keep_cam
		_cam_cfg_restore(bak)
		return
	m.config = {"camera": 7, "option_flags": 0x7bff}
	m._read_settings()
	if m.camera_mode != MatchSettings.CAM_CLOSE:
		fail("camera setup bad value did not fall back")
		m.queue_free()
		MatchSettings.camera = keep_cam
		_cam_cfg_restore(bak)
		return
	MatchSettings.camera = MatchSettings.CAM_FAR
	m.config = {"option_flags": 0x7bff}
	m._read_settings()
	if m.camera_mode != MatchSettings.CAM_FAR:
		fail("camera setup missing value did not keep Session")
		m.queue_free()
		MatchSettings.camera = keep_cam
		_cam_cfg_restore(bak)
		return
	m.queue_free()
	# direct launch: the saved preference, then the env override
	var cfg := ConfigFile.new()
	cfg.load(_cam_cfg_path())
	cfg.set_value("view", "camera", MatchSettings.CAM_ORIG)
	cfg.save(_cam_cfg_path())
	var m2 = MainScript.new()
	m2.config = {}
	m2._read_settings()
	if m2.camera_mode != MatchSettings.CAM_ORIG:
		fail("camera direct launch lost the saved preference")
		m2.queue_free()
		MatchSettings.camera = keep_cam
		_cam_cfg_restore(bak)
		return
	OS.set_environment("NHL_CAMERA", "0")
	m2._read_settings()
	OS.set_environment("NHL_CAMERA", "")
	if m2.camera_mode != MatchSettings.CAM_FAR:
		fail("camera direct launch ignored the env override")
		m2.queue_free()
		MatchSettings.camera = keep_cam
		_cam_cfg_restore(bak)
		return
	m2.queue_free()
	MatchSettings.camera = keep_cam
	_cam_cfg_restore(bak)
	print("camera transfer: setup, saved preference, env ok")

## per-mode view geometry on a bare match node (no tree needed): region,
## origin ranges, marker edges, screen/world round-trip
func _cam_geometry() -> void:
	var MainScript := load("res://view/Main.gd")
	var m = MainScript.new()
	m.sim.camera_x = 100
	m.sim.camera_y = 50
	m.set_camera(MatchSettings.CAM_CLOSE)
	if m._cam_view_w() != 384 or m._cam_view_h() != 184 \
			or m._cam_rx() != 0 or m._cam_ry() != 0 \
			or m._cam_ox() != 32 or m._cam_oy() != 16:
		fail("camera Close geometry %d %d %d %d %d %d" % [m._cam_view_w(), m._cam_view_h(), m._cam_rx(), m._cam_ry(), m._cam_ox(), m._cam_oy()])
		m.queue_free()
		return
	if m._view_origin() != Vector2i(0, 186):
		fail("camera Close origin %s" % str(m._view_origin()))
		m.queue_free()
		return
	m.set_camera(MatchSettings.CAM_ORIG)
	if m._cam_view_w() != 320 or m._cam_view_h() != 168 \
			or m._cam_rx() != 32 or m._cam_ry() != 8 \
			or m._cam_ox() != 32 or m._cam_oy() != 8:
		fail("camera Original geometry wrong")
		m.queue_free()
		return
	# the historical ranges: x pans 0..0x40, y 0..0x1a8
	if m._view_origin() != Vector2i(64, 186):
		fail("camera Original origin %s" % str(m._view_origin()))
		m.queue_free()
		return
	m.sim.camera_x = -500
	m.sim.camera_y = -500
	if m._view_origin() != Vector2i(0, 424):
		fail("camera Original low clamp %s" % str(m._view_origin()))
		m.queue_free()
		return
	m.sim.camera_x = 500
	m.sim.camera_y = 500
	if m._view_origin() != Vector2i(64, 0):
		fail("camera Original high clamp %s" % str(m._view_origin()))
		m.queue_free()
		return
	# marker edges follow the mode's window
	var e: Array = MainScript._marker_edge(500, -300, Vector2i(0, 186), 384, 184)
	if e != [179, -50, 6]:
		fail("camera Close marker edge %s" % str(e))
		m.queue_free()
		return
	var e2: Array = MainScript._marker_edge(-500, -100, Vector2i(64, 186), 320, 168)
	if e2 != [-116, -34, 10]:
		fail("camera Original marker edge %s" % str(e2))
		m.queue_free()
		return
	# screen/world round-trip stays consistent in both modes
	for mode in [MatchSettings.CAM_CLOSE, MatchSettings.CAM_ORIG]:
		m.set_camera(mode)
		m.sim.camera_x = 20
		m.sim.camera_y = -30
		var o: Vector2i = m._view_origin()
		var pos := Vector2(150, 100)
		var w: Vector2i = m._screen_to_world(pos, o)
		var back := Vector2(w.x + 192 + m._cam_rx() - o.x, 320 - w.y + m._cam_ry() - o.y)
		if back != pos:
			fail("camera mode %d screen/world round-trip %s" % [mode, str(back)])
			m.queue_free()
			return
	m.queue_free()
	print("camera geometry: regions, ranges, markers, mapping ok")

## Fixed Width Close keeps the established mapping exactly (the pre-change
## formulas with concrete numbers, not the helpers calling themselves)
func _cam_close_unchanged() -> void:
	var MainScript := load("res://view/Main.gd")
	var m = MainScript.new()
	m.set_camera(MatchSettings.CAM_CLOSE)
	m.sim.camera_x = 5
	m.sim.camera_y = -100
	# historical Close mapping: x pinned 0, y 0xec - cam_y over 0..408
	if m._view_origin() != Vector2i(0, 336):
		fail("camera Close origin moved %s" % str(m._view_origin()))
		m.queue_free()
		return
	# marker edges over the 384x184 window at origin (0, 336)
	var e: Array = MainScript._marker_edge(200, -100, Vector2i(0, 336), 384, 184)
	if e[0] != 191 or e[1] != -100 or e[2] != 4:
		fail("camera Close marker moved %s" % str(e))
		m.queue_free()
		return
	# rink click mapping without offsets: (x + ox - 192, 320 - (y + oy))
	var w: Vector2i = m._screen_to_world(Vector2(100, 50), Vector2i(0, 336))
	if w != Vector2i(100 - 192, 320 - 50 - 336):
		fail("camera Close click mapping moved %s" % str(w))
		m.queue_free()
		return
	m.queue_free()
	print("camera Close: established mapping unchanged ok")

## Fixed Width Far: the ~80/20 rink/column split, the taller window from the
## removed bottom bar, laterally fixed, the five side blocks in order, the
## bottom bar hidden, mapping consistent
func _cam_far() -> void:
	var MainScript := load("res://view/Main.gd")
	var m = MainScript.new()
	m.set_camera(MatchSettings.CAM_FAR)
	if m._cam_scale() != 0.8:
		fail("camera Far scale %f" % m._cam_scale())
		m.queue_free()
		return
	if m._cam_view_w() != 384 or m._cam_view_h() != 270:
		fail("camera Far window %d x %d" % [m._cam_view_w(), m._cam_view_h()])
		m.queue_free()
		return
	if m._cam_rx() != 0 or m._cam_ry() != 0 or m._cam_ox() != 32 or m._cam_oy() != 16:
		fail("camera Far offsets wrong")
		m.queue_free()
		return
	# the rink keeps ~80% of the width for the full-width rink (laterally fixed)
	if MainScript.FAR_COL_X != 307 or abs(MainScript.FAR_COL_X / 384.0 - 0.8) > 0.01:
		fail("camera Far column split at %d" % MainScript.FAR_COL_X)
		m.queue_free()
		return
	m.sim.camera_x = 100
	m.sim.camera_y = 50
	if m._view_origin() != Vector2i(0, 186):
		fail("camera Far origin %s" % str(m._view_origin()))
		m.queue_free()
		return
	m.sim.camera_y = -500
	if m._view_origin() != Vector2i(0, 322):
		fail("camera Far low clamp %s" % str(m._view_origin()))
		m.queue_free()
		return
	m.sim.camera_y = 500
	if m._view_origin() != Vector2i(0, 0):
		fail("camera Far high clamp %s" % str(m._view_origin()))
		m.queue_free()
		return
	# the bottom bar hides in Far only
	if Hud.bottom_bar_visible(MatchSettings.CAM_FAR) or not Hud.bottom_bar_visible(MatchSettings.CAM_CLOSE) \
			or not Hud.bottom_bar_visible(MatchSettings.CAM_ORIG):
		fail("camera bottom bar visibility wrong")
		m.queue_free()
		return
	# the five side blocks in order, inside the column, top to bottom, no overlap
	var kinds := []
	var prev_end := -1
	for b in Hud.side_blocks():
		var d: Dictionary = b
		kinds.append(str(d.get("kind", "")))
		var r: Rect2i = d.get("rect", Rect2i())
		if r.position.x < 307 or r.end.x > 384 or r.position.y < 0 or r.end.y > 216:
			fail("camera Far block %s outside the column %s" % [str(d.get("kind", "")), str(r)])
			m.queue_free()
			return
		if r.position.y < prev_end:
			fail("camera Far blocks overlap at %s" % str(d.get("kind", "")))
			m.queue_free()
			return
		prev_end = r.end.y
	if kinds != ["clock", "home_score", "home_line", "away_score", "away_line"]:
		fail("camera Far block order %s" % str(kinds))
		m.queue_free()
		return
	# mapping stays consistent (the 0.8 scale quantizes: within a pixel)
	m.sim.camera_x = 20
	m.sim.camera_y = -30
	var o: Vector2i = m._view_origin()
	var pos := Vector2(150, 100)
	var w: Vector2i = m._screen_to_world(pos, o)
	var ox := (w.x + 192 - o.x) * 0.8
	var oy := (320 - (w.y + o.y)) * 0.8
	if abs(ox - pos.x) > 1.0 or abs(oy - pos.y) > 1.0:
		fail("camera Far mapping off by more than a pixel (%f, %f)" % [ox, oy])
		m.queue_free()
		return
	m.queue_free()
	print("camera Far: split, window, blocks, mapping ok")

## smooth motion (view/Glide.gd): between two steps things are in between, with the fractions of
## their positions; no step leaves them where they are, and a jump is not glided
func _glide_motion() -> void:
	var g := Glide.new()
	var e := Entity.new()
	e.x = 10 << 16
	e.y = 0x8000
	g.begin_step()
	g.take(Vector2(0, 100), [e])
	g.at(0.0)
	if g.entity(0) != Vector3(10, 0.5, 0) or g.camera != Vector2(0, 100):
		fail("glide first step %s %s" % [g.entity(0), g.camera])
	g.begin_step()
	e.x = 14 << 16
	g.take(Vector2(0, 110), [e])
	g.at(0.25)
	if g.entity(0) != Vector3(11, 0.5, 0) or not g.camera.is_equal_approx(Vector2(0, 101)):
		fail("glide between steps %s %s" % [g.entity(0), g.camera])
	# steps without a new state (a pause, a held back online frame): still, the camera arrives
	for i in 40:
		g.begin_step()
	g.at(0.0)
	var still := g.entity(0)
	g.at(1.0)
	if still != Vector3(14, 0.5, 0) or g.entity(0) != still or g.camera != Vector2(0, 110):
		fail("glide at rest %s %s %s" % [still, g.entity(0), g.camera])
	g.begin_step()
	e.x = 200 << 16
	g.take(Vector2(0, 300), [e])
	g.at(0.1)
	if g.entity(0).x != 200.0 or g.camera != Vector2(0, 300):
		fail("glide jump %s %s" % [g.entity(0), g.camera])
	# an online correction: nothing hops, and everybody is where the match has them soon after
	g.begin_step()
	e.x = 202 << 16
	g.take(Vector2(0, 300), [e])
	g.begin_step()
	e.x = 192 << 16                  # the guess had it at 202 and going to 204; it was at 190
	g.absorb([Vector3(12, 0, 0)])
	g.take(Vector2(0, 300), [e])
	g.at(0.0)
	var start := g.entity(0).x
	g.at(1.0)
	var steps := [start, g.entity(0).x]
	for i in 30:
		g.begin_step()
		g.take(Vector2(0, 300), [e])
		g.at(1.0)
		steps.append(g.entity(0).x)
	for i in range(1, steps.size()):
		if absf(steps[i] - steps[i - 1]) > 2.5 or steps[i] > steps[i - 1] + 2.0:
			fail("glide correction hops: %s" % str(steps))
			break
	if absf(start - 202.0) > 0.01 or steps[-1] != 192.0:
		fail("glide correction from %s to %s" % [start, steps[-1]])
	g.begin_step()
	g.absorb([Vector3(90, 0, 0)])    # another faceoff: no glide across the ice
	g.take(Vector2(0, 300), [e])
	g.at(0.0)
	if g.entity(0).x != 192.0:
		fail("glide correction: a cut glides (%s)" % g.entity(0))
	var pic := ReplayFrame.Sprite.new()
	pic.xi = 30
	pic.yi = -7
	g.take(Vector2(0, 300), [pic])
	g.at(1.0)
	if g.entity(0) != Vector3(30, -7, 0):
		fail("glide replay picture %s" % g.entity(0))

## switching modes without restarting on a stubbed match node: the rink
## rescales/repositions at once, overlays follow, the sim camera is untouched
func _cam_switch_live() -> void:
	var parts := _cam_rig()
	var m = parts[0]
	var ov: Node2D = parts[1]
	m.sim.camera_x = 40
	m.sim.camera_y = -20
	var keep := Vector2i(m.sim.camera_x, m.sim.camera_y)
	# Close -> Far: the rink rescales into its region and the HUD follows
	m.apply_camera(MatchSettings.CAM_FAR)
	if m.camera_mode != MatchSettings.CAM_FAR or m.world.scale != Vector2(0.8, 0.8):
		fail("camera live switch to Far did not rescale")
		_cam_free_rig(m, ov)
		return
	var o: Vector2i = m._view_origin()
	if m.world.position != Vector2(round(-o.x * 0.8), round(-o.y * 0.8)):
		fail("camera live Far position %s" % str(m.world.position))
		_cam_free_rig(m, ov)
		return
	if m.hud.camera_mode != MatchSettings.CAM_FAR or m.hud.view_offset != Vector2(32, 16):
		fail("camera live Far HUD did not follow")
		_cam_free_rig(m, ov)
		return
	# Far -> Original: back to 1:1 units in the centred region
	m.apply_camera(MatchSettings.CAM_ORIG)
	if m.world.scale != Vector2.ONE:
		fail("camera live switch to Original did not restore 1:1")
		_cam_free_rig(m, ov)
		return
	var o2: Vector2i = m._view_origin()
	if m.world.position != Vector2(32 - o2.x, 8 - o2.y):
		fail("camera live Original position %s" % str(m.world.position))
		_cam_free_rig(m, ov)
		return
	# the sim camera state is never touched by switching
	if Vector2i(m.sim.camera_x, m.sim.camera_y) != keep:
		fail("camera live switch moved the sim camera")
		_cam_free_rig(m, ov)
		return
	# unknown modes fall back to Close without breaking the view
	m.apply_camera(7)
	if m.camera_mode != MatchSettings.CAM_CLOSE or m.world.scale != Vector2.ONE:
		fail("camera live unknown did not fall back")
		_cam_free_rig(m, ov)
		return
	_cam_free_rig(m, ov)
	print("camera live switch: rescale, overlays, sim untouched ok")

## Far pixel stability on the stubbed match node: only the shared camera
## offset is quantized (viewport integers); sprite positions stay exact in
## every mode, Close/Original offsets stay unrounded, drawing never moves sim
func _cam_far_stable() -> void:
	var parts := _cam_rig()
	var m = parts[0]
	var ov: Node2D = parts[1]
	m.sim.camera_x = 37
	m.sim.camera_y = -53
	var e = m.sim.entities[1]
	var keep_pos := Vector2i(e.xi, e.yi)
	var keep_cam := Vector2i(m.sim.camera_x, m.sim.camera_y)
	# Far draws with the quantized shared offset...
	m.apply_camera(MatchSettings.CAM_FAR)
	var o: Vector2i = m._view_origin()
	if m.world.position != Vector2(round(-o.x * 0.8), round(-o.y * 0.8)):
		fail("camera Far offset not quantized %s" % str(m.world.position))
		_cam_free_rig(m, ov)
		return
	# ...but sprite positions are never quantized (no per-sprite rounding)
	var want := Vector2(e.xi + 192, 320 - e.yi)
	var ph: Polygon2D = m.placeholders[1]
	if ph.position != want:
		fail("camera Far sprite quantized %s want %s" % [str(ph.position), str(want)])
		_cam_free_rig(m, ov)
		return
	# Close and Original keep exact offsets
	m.apply_camera(MatchSettings.CAM_CLOSE)
	var oc: Vector2i = m._view_origin()
	if m.world.position != Vector2(-oc.x, -oc.y):
		fail("camera Close offset rounded %s" % str(m.world.position))
		_cam_free_rig(m, ov)
		return
	m.apply_camera(MatchSettings.CAM_ORIG)
	var oo: Vector2i = m._view_origin()
	if m.world.position != Vector2(32 - oo.x, 8 - oo.y):
		fail("camera Original offset rounded %s" % str(m.world.position))
		_cam_free_rig(m, ov)
		return
	# drawing in any mode moves neither players nor the camera
	if Vector2i(e.xi, e.yi) != keep_pos or Vector2i(m.sim.camera_x, m.sim.camera_y) != keep_cam:
		fail("camera draw moved sim state")
		_cam_free_rig(m, ov)
		return
	_cam_free_rig(m, ov)
	print("camera Far stability: shared offset quantized, sprites exact ok")

## viewport-resolution overlay mapping: labels anchor through the same camera
## transform the sprites use; Far quantizes glyph origins to viewport pixels
## while Close/Original stay exact; sim state never involved
func _cam_overlay_mapping() -> void:
	var parts := _cam_rig()
	var m = parts[0]
	var ov: Node2D = parts[1]
	m.world.position = Vector2(10.5, -200.25)
	m.set_camera(MatchSettings.CAM_CLOSE)
	var c: Vector2 = m._world_to_screen(Vector2(100, 200))
	if c != Vector2(110.5, -0.25):
		fail("camera overlay Close mapping %s" % str(c))
		_cam_free_rig(m, ov)
		return
	m.set_camera(MatchSettings.CAM_ORIG)
	var g: Vector2 = m._world_to_screen(Vector2(100, 200))
	if g != Vector2(110.5, -0.25):
		fail("camera overlay Original mapping %s" % str(g))
		_cam_free_rig(m, ov)
		return
	m.set_camera(MatchSettings.CAM_FAR)
	var f: Vector2 = m._world_to_screen(Vector2(101, 201))
	if f != Vector2(91, -39):
		fail("camera overlay Far origin not quantized %s" % str(f))
		_cam_free_rig(m, ov)
		return
	# already-integer Far origins pass through untouched
	m.world.position = Vector2(0, -189)
	var h: Vector2 = m._world_to_screen(Vector2(78, 370))
	if h != Vector2(62, 107):
		fail("camera overlay Far integer passthrough %s" % str(h))
		_cam_free_rig(m, ov)
		return
	# deterministic: same input maps identically twice
	m.world.position = Vector2(10.5, -200.25)
	if m._world_to_screen(Vector2(101, 201)) != f:
		fail("camera overlay mapping not deterministic")
		_cam_free_rig(m, ov)
		return
	_cam_free_rig(m, ov)
	print("camera overlay mapping: anchored, quantized in Far, exact elsewhere ok")

## Far actor rendering: uniform 0.8 world proportions everywhere (no scales
## anywhere), with every dynamic texture origin snapped to integer viewport
## pixels. far_snap_origin maps an origin onto the rounded screen position
## deterministically; applying it twice is a no-op.
func _cam_far_actors() -> void:
	var MainScript := load("res://view/Main.gd")
	# hand-computed: origin (196-13, 377-20)*0.8 + (0,-189) = (146.4, 96.6)
	var w := Vector2(0, -189)
	var p: Vector2 = MainScript.far_snap_origin(Vector2(196, 377), Vector2(-13, -20), w)
	if Vector2((p.x - 13.0) * 0.8 + w.x, (p.y - 20.0) * 0.8 + w.y) != Vector2(146, 97):
		fail("camera snap helper does not land on integers, got %s" % str(p))
		return
	var q: Vector2 = MainScript.far_snap_origin(p, Vector2(-13, -20), w)
	if q != p:
		fail("camera snap helper not idempotent")
		return
	var parts := _cam_rig()
	var m = parts[0]
	var ov: Node2D = parts[1]
	m.apply_camera(MatchSettings.CAM_FAR)
	# nothing is ever scaled: uniform proportions in every mode
	for i in m.sim.entities.size():
		if (m.sprites[i] as Sprite2D).scale != Vector2.ONE \
				or (m.placeholders[i] as Polygon2D).scale != Vector2.ONE:
			fail("camera Far scaled actor %d" % i)
			_cam_free_rig(m, ov)
			return
	for k in 3:
		if (m.markers[k] as Sprite2D).scale != Vector2.ONE:
			fail("camera Far scaled marker")
			_cam_free_rig(m, ov)
			return
	# entity texture origins land on integers in Far (placeholders take the
	# placeholder path on the asset-less rig; sprites share the same call).
	# The origin is folded into world.position, so no extra offset applies.
	m.sim.camera_x = 37
	m.sim.camera_y = -53
	m._update_view()
	for i in m.sim.entities.size():
		var ph: Polygon2D = m.placeholders[i]
		var ox: float = ph.position.x * 0.8 + m.world.position.x
		var oy: float = ph.position.y * 0.8 + m.world.position.y
		if abs(ox - round(ox)) > 1e-6 or abs(oy - round(oy)) > 1e-6:
			fail("camera Far origin not integer on entity %d (%f, %f)" % [i, ox, oy])
			_cam_free_rig(m, ov)
			return
	_cam_free_rig(m, ov)
	print("camera Far actors: uniform scale, snapped origins ok")

func _cam_rig() -> Array:
	var MainScript := load("res://view/Main.gd")
	var m = MainScript.new()
	m.world = Node2D.new()
	for i in 17:
		m.sprites.append(Sprite2D.new())
		m.placeholders.append(Polygon2D.new())
	for i in 3:
		m.markers.append(Sprite2D.new())
	for i in 6:
		m.box_sprites.append(Sprite2D.new())
	for i in 24:
		m.crowd_sprites.append(Sprite2D.new())
	m.end_boards = Sprite2D.new()
	var ov := Node2D.new()
	root.add_child(ov)
	m.overlay = ov
	m.hud = Hud.new()
	return [m, ov]

func _cam_free_rig(m, ov: Node2D) -> void:
	root.remove_child(ov)
	ov.free()
	m.world.free()
	for a in [m.sprites, m.placeholders, m.markers, m.box_sprites, m.crowd_sprites]:
		for n in (a as Array):
			(n as Node).free()
		(a as Array).clear()
	m.end_boards.free()
	m.hud.free()
	m.free()

## New in-game menu (InGameMenu): exact order/labels, CPU gating, settings reuse
func ingame_menu_tests() -> void:
	_igm_order_enable()
	_in_game_stats()
	_game_log()
	_igm_settings_reuse()
	_igm_jerseys()
	_igm_lock_rows()
	_igm_rules()
	_igm_dismiss()
	_igm_oott()
	_igm_sports()
	_igm_photo()
	_igm_confirm()
	_igm_menu_pages()

## Post-game menu (PostGameMenu): the seven spec entries in order, shared
## in-game actions/destinations, navigation, and the end-of-game transition
## (three stars and period summaries preserved, legacy menu replaced once).
func postgame_menu_tests() -> void:
	_pgm_order_actions()
	_pgm_navigation()
	_pgm_transition()

## exactly the seven entries in spec order, with the in-game menu's actions
func _pgm_order_actions() -> void:
	var want := ["Continue", "Quit to desktop", "Game statistics", "Penalty summary",
		"Scoring summary", "Scouting report", "Team scratches"]
	if PostGameMenu.ITEMS != want:
		fail("postgame order/labels %s" % str(PostGameMenu.ITEMS))
		return
	var want_a := ["sports", "exit", "stats", "penalty", "scoring", "scouting", "scratches"]
	if PostGameMenu.ACTIONS != want_a:
		fail("postgame actions %s" % str(PostGameMenu.ACTIONS))
		return
	var pg := PostGameMenu.new()
	if pg.n_items() != 7:
		fail("postgame size %d" % pg.n_items())
		return
	for i in 7:
		if pg.label_at(i) != want[i] or pg.action_at(i) != want_a[i] or not pg.enabled_at(i):
			fail("postgame entry %d wrong" % i)
			return
	# shared routing: every action is the in-game menu's own action name, so
	# the FrontEnd opens the existing destinations (no reimplementation)
	for a in PostGameMenu.ACTIONS:
		if not InGameMenu.PAGES.values().any(func(page): return page.any(func(e): return e[0] == a)):
			fail("postgame action '%s' not shared with the in-game menu" % a)
			return
	print("postgame order: seven entries, shared actions ok")

## selection, wrapping navigation, per-row dispatch
func _pgm_navigation() -> void:
	var pg := PostGameMenu.new()
	if pg.sel != 0 or pg.activate() != "sports":
		fail("postgame initial selection not Continue")
		return
	pg.move(-1)
	if pg.sel != 6 or pg.activate() != "scratches":
		fail("postgame wrap upward wrong")
		return
	pg.move(1)
	if pg.sel != 0 or pg.activate() != "sports":
		fail("postgame wrap downward wrong")
		return
	for i in 7:
		if not pg.select(i) or pg.activate() != PostGameMenu.ACTIONS[i]:
			fail("postgame dispatch at %d" % i)
			return
	if pg.select(7) or pg.select(-1):
		fail("postgame selected a missing row")
		return
	pg.sel = 99
	if pg.activate() != "":
		fail("postgame activated off the menu")
		return
	print("postgame navigation: selection, wrap, dispatch ok")

## the end-of-game flow reaches the new menu exactly once: the box score (and
## the three-stars/sim sequence before it) is preserved, pause_menu(2) is gone
## from game_end, and the code maps Continue to match_finished(2).
func _pgm_transition() -> void:
	var f := _frontend_source()
	if f == null:
		fail("postgame transition (no FrontEnd source)")
		return
	var text := f.get_as_text()
	var at := text.find("func game_end(")
	if at < 0:
		fail("postgame transition (no game_end)")
		return
	var body := text.substr(at, 1200)
	if body.count("pause_postgame") != 1 or body.contains("pause_menu(2"):
		fail("postgame transition does not lead into the new menu once")
		return
	if not body.contains("boxscore_screen(1, 1, GameScreens.periods_of(m.sim))"):
		fail("postgame transition dropped the period summaries")
		return
	var g := FileAccess.open("res://view/Main.gd", FileAccess.READ)
	if g == null:
		fail("postgame transition (no Main source)")
		return
	var main := g.get_as_text()
	var m := main.find("await front.game_end(self)")
	if m < 0 or not main.substr(m, 200).contains("match_finished(2 if code == 2 else 1)"):
		fail("postgame transition does not map Continue to left")
		return
	print("postgame transition: summaries kept, new menu once ok")

## in-game settings destinations: Team Settings owns the per-team grid
## (covered by _igm_lock_rows), Game Settings the shared Match Settings
## rules with the Exhibition reference contents; flags apply to the live sim
func _igm_rules() -> void:
	# contents match the Exhibition Match Settings reference exactly
	var keep_gr := MatchSettings.goalie_rebounds
	MatchSettings.goalie_rebounds = 0   # Original mode for this test
	var specs := FrontMenu.setting_specs()
	var names := []
	for s in specs:
		names.append(s[0])
	if names != ["Period Length", "Penalties", "Offsides", "Line Changes", "Two Line Pass",
			"Injuries", "Camera", "Shot Power", "Speed", "Pass Speed", "Over Glass Shots",
			"Goalie Envelope", "Goalie Rebounds", "Music", "Sound", "Digitized Speech"]:
		fail("game settings rows %s" % str(names))
		MatchSettings.goalie_rebounds = keep_gr
		return
	MatchSettings.goalie_rebounds = keep_gr
	var rows := FrontMenu.settings_entries(0x7bff, 2, true)
	if (rows[3] as MenuHub.Entry).values != PackedStringArray(["Off", "On", "Auto"]):
		fail("game settings line modes wrong")
		return
	# state handling: flags write through to the live sim
	var sim := Sim.new()
	sim.teams[0].energy[3] = 100
	InGameMenu.rules_apply(sim, 0x7bff & ~4, false)
	if sim.opt_line_changes or sim.line_mode() != Sim.LINE_OFF:
		fail("rules apply did not turn lines off")
		return
	if sim.teams[0].energy[3] != 0x1000:
		fail("rules apply did not rest the teams")
		return
	InGameMenu.rules_apply(sim, 0x7bff, true)
	if not sim.opt_line_changes or sim.line_mode() != Sim.LINE_AUTO:
		fail("rules apply did not engage Auto")
		return
	InGameMenu.rules_apply(sim, 0x7bff, false)
	if sim.line_mode() != Sim.LINE_ON or sim.opt_line_auto:
		fail("rules apply did not return to On")
		return
	if not sim.opt_penalties or not sim.opt_offsides or not sim.opt_two_line_pass \
			or not sim.opt_injuries:
		fail("rules apply dropped a rule")
		return
	# routing: each menu item opens its own screen (text tripwire; the
	# screens themselves need a tree, covered by screenshots)
	var f := _frontend_source()
	if f == null:
		fail("game settings routing (no FrontEnd source)")
		return
	var text := f.get_as_text()
	if not text.contains("\"team_settings\":") or not text.contains("await pause_team_settings(m)") \
			or not text.contains("\"game_settings\":") or not text.contains("await pause_game_settings(m)"):
		fail("game settings routing wrong")
		return
	_igm_settings_pages()
	print("ingame rules: contents, apply, routing ok")

## Game settings has every setting of the front menu's Options that is no team's, on the same pages
## and under the same names; the length of a period is asked of the sim for the next period only
func _igm_settings_pages() -> void:
	var keep := MatchSettings.snapshot()
	var flags := Session.option_flags
	var song := FrontEnd.new()
	var screens := InGameScreens.new(song)
	for rebounds in [0, 1]:
		MatchSettings.goalie_rebounds = rebounds
		var shown := []
		var tabs: Array = screens.game_settings_page(0, 0)["tabs"]
		for t in tabs.size():
			var p := screens.game_settings_page(t, 0)
			for r in p["rows"]:
				shown.append(r["id"])
				if r["label"] != SettingText.ABOUT[r["id"]][0]:
					fail("ingame settings: %s is called %s" % [r["id"], r["label"]])
			for i in p["rows"].size():
				if screens.game_settings_page(t, i)["help"][1] == "":
					fail("ingame settings: no help for %s" % p["rows"][i]["id"])
		var all := FrontMenu.setting_specs().map(func(e): return e[0])
		shown.sort()
		all.sort()
		if shown != all:
			fail("ingame settings: shown %s of %s" % [shown, all])
	var calls := []
	var fake := _LengthSim.new()
	fake.calls = calls
	var m := _LengthMatch.new()
	m.sim = fake
	var before := MatchSettings.period_index(Session.option_flags)
	screens._pause_rules_change(m, InGameScreens.setting_index("Period Length"), true)
	if calls.size() != 1 or calls[0] == before or calls[0] != MatchSettings.period_index(Session.option_flags):
		fail("ingame settings: the next period's length was not asked for: %s" % [calls])
	if not str(screens.game_settings_page(0, 0)["help"][1]).contains("from the next period"):
		fail("ingame settings: the page does not say when a new length counts")
	m.free()
	Session.option_flags = flags
	MatchSettings.restore(keep)
	song.free()

class _LengthSim extends Sim:
	var calls := []
	func request_period_length(index: int) -> void:
		calls.append(index)

class _LengthMatch extends Node:
	var sim: Sim
	var sfx_on := false
	var music_on := false
	var music = null


func _igm_order_enable() -> void:
	# a short list, and every function of the old one behind it
	var ig := InGameMenu.new()
	if ig.entries().map(func(e): return e[1]) != ["Back to game", "Instant replay", "Edit lines", "Goalie", "Statistics",
			"Settings", "Save game", "Leave match", "Quit to desktop"]:
		fail("ingame menu rows %s" % [ig.entries()])
	var leaves := []
	for p in InGameMenu.PAGES:
		if p != "" and not InGameMenu.PAGES[""].any(func(e): return e[0] == p):
			fail("ingame menu: no row opens the page %s" % p)
		for e in InGameMenu.PAGES[p]:
			if not InGameMenu.PAGES.has(e[0]):
				leaves.append(e[0])
	leaves.sort()
	var want := ["back", "controllers", "edit_away", "edit_home", "exit", "game_settings", "goalie_away", "goalie_home",
		"how_to_play", "penalty", "period_stats", "player_stats", "replay", "save", "scoring", "scouting", "scratches",
		"sports", "stats", "team_settings"]
	if leaves != want:
		fail("ingame menu functions %s" % [leaves])
	# both human: every row works; reveal finds each one, back() leads up to the row that opened the page
	for act in want:
		ig = InGameMenu.new()
		ig.reveal(act)
		if ig.activate(true, true) != act:
			fail("ingame menu action %s" % act)
		var page := ig.page
		if ig.back() != (page != "") or ig.page != "" or (page != "" and ig.action_at(ig.sel) != page):
			fail("ingame menu: back from %s" % act)
	# the computer's team: its lines are open (read-only in the editor), its goalie is not
	for t in [[true, false, 0, "goalie_home"], [false, true, 1, "goalie_away"]]:
		ig = InGameMenu.new()
		ig.reveal("lines")
		if ig.activate(t[0], t[1]) != "" or ig.page != "lines" or ig.sel != t[2]:
			fail("ingame menu: the lines do not start at the player's team %s" % [t])
		for act in ["edit_home", "edit_away"]:
			ig.reveal(act)
			if ig.activate(t[0], t[1]) != act:
				fail("ingame menu %s refused %s" % [act, t])
		ig = InGameMenu.new()
		ig.reveal("goalie")
		if ig.activate(t[0], t[1]) != t[3] or ig.page != "":
			fail("ingame menu: one player's goalie is not opened at once %s" % [t])
		ig.reveal("goalie_away" if t[0] else "goalie_home")
		if ig.activate(t[0], t[1]) != "":
			fail("ingame menu: the computer's goalie can be changed %s" % [t])
	# nobody plays: the selection steps over the goalie row, both ways
	ig = InGameMenu.new()
	ig.reveal("lines")
	ig.move(1, false, false)
	if ig.action_at(ig.sel) != "statistics":
		fail("ingame menu move did not skip the goalie (at %s)" % ig.action_at(ig.sel))
	ig.move(-1, false, false)
	if ig.action_at(ig.sel) != "lines":
		fail("ingame menu move back did not skip the goalie (at %s)" % ig.action_at(ig.sel))
	if ig.select(3, false, false) or ig.select(9, true, true) or not ig.select(8, false, false) or ig.action_at(ig.sel) != "exit":
		fail("ingame menu select")
	ig.move(1, false, false)
	if ig.sel != 0:
		fail("ingame menu does not wrap")
	print("ingame menu: pages, actions, CPU gating, activation guard ok")

## the Player Stats / Period Stats model: sort cycle, deterministic order,
## goalie save percentage (zero-shot safe) and period aggregation
func _in_game_stats() -> void:
	var cyc := []
	var c := InGameStats.COL_GOALS
	for i in InGameStats.COLUMNS.size():
		cyc.append(c)
		c = InGameStats.next_column(c)
	if cyc != [0, 1, 2, 3, 4, 5, 6] or c != InGameStats.COL_GOALS:
		fail("in-game stats sort cycle %s" % str(cyc))
		return
	# the view sequence: the goalie view is the leftmost, then the seven sort
	# columns; LEFT/RIGHT step both ways and wrap at both ends
	var sv := InGameStats.step_view(false, InGameStats.COL_GOALS, -1)
	if not bool(sv["goalie"]):
		fail("in-game stats LEFT from goals did not open the goalie view")
		return
	var rv := InGameStats.step_view(true, InGameStats.COL_GOALS, 1)
	if bool(rv["goalie"]) or int(rv["col"]) != InGameStats.COL_GOALS:
		fail("in-game stats RIGHT from goalies did not return to goals %s" % str(rv))
		return
	# forward through the sort columns keeps the existing order
	var fwd := []
	var g := false
	var fc := InGameStats.COL_GOALS
	for i in InGameStats.COLUMNS.size():
		var s := InGameStats.step_view(g, fc, 1)
		g = bool(s["goalie"])
		fc = int(s["col"])
		fwd.append(-1 if g else fc)
	if fwd != [1, 2, 3, 4, 5, 6, -1]:
		fail("in-game stats RIGHT order %s" % str(fwd))
		return
	if not bool(InGameStats.step_view(false, InGameStats.COL_PCT, 1)["goalie"]):
		fail("in-game stats RIGHT from shooting pct did not wrap to goalies")
		return
	if int(InGameStats.step_view(true, InGameStats.COL_GOALS, -1)["col"]) != InGameStats.COL_PCT \
			or bool(InGameStats.step_view(true, InGameStats.COL_GOALS, -1)["goalie"]):
		fail("in-game stats LEFT from goalies did not wrap to shooting pct")
		return
	if int(InGameStats.step_view(false, InGameStats.COL_ASSISTS, -1)["col"]) != InGameStats.COL_GOALS:
		fail("in-game stats LEFT from assists did not return to goals")
		return
	if InGameStats.column_label(0) != "Goals" or InGameStats.column_label(2) != "Points" \
			or InGameStats.short_label(3) != "SOG" or InGameStats.short_label(4) != "PIM" \
			or InGameStats.short_label(5) != "+/-" or InGameStats.short_label(6) != "Pct":
		fail("in-game stats column labels")
		return
	if InGameStats.column_value(PackedInt32Array([2, 3, 0, 0, 0, 0, 0, 0]),
			InGameStats.COL_POINTS) != 5:
		fail("in-game stats points != goals + assists")
		return
	# a crafted roster with a name order opposite to the roster order
	var t := Team.new()
	t.numbers[0] = 11
	t.numbers[1] = 22
	t.numbers[2] = 33
	t.numbers[3] = 44
	t.first_names[0] = "Z"; t.last_names[0] = "Zed"
	t.first_names[1] = "B"; t.last_names[1] = "Bee"
	t.first_names[2] = "A"; t.last_names[2] = "Aye"
	t.first_names[3] = "C"; t.last_names[3] = "Cee"
	t.player_stats[0] = PackedInt32Array([1, 3, 2, 0, 0, 0, 0, 5])
	t.player_stats[1] = PackedInt32Array([3, 0, 0, 0, 0, 0, 0, 1])
	t.player_stats[2] = PackedInt32Array([1, 3, 9, 0, 0, 0, 0, 2])
	t.player_stats[3] = PackedInt32Array([0, 0, 0, 0, 0, 0, 0, 4])
	# a null team.info treats every slot as rostered, so the four crafted
	# players lead the sorted list (the rest are all zero) and we compare the
	# crafted prefix only
	var by_goals := _igs_roster(InGameStats.player_rows(t, InGameStats.COL_GOALS)).slice(0, 4)
	var by_assists := _igs_roster(InGameStats.player_rows(t, InGameStats.COL_ASSISTS)).slice(0, 4)
	var by_points := _igs_roster(InGameStats.player_rows(t, InGameStats.COL_POINTS)).slice(0, 4)
	var by_shots := _igs_roster(InGameStats.player_rows(t, InGameStats.COL_SHOTS)).slice(0, 4)
	var by_pim := _igs_roster(InGameStats.player_rows(t, InGameStats.COL_PIM)).slice(0, 4)
	if by_goals != [1, 0, 2, 3]:
		fail("in-game stats sort by goals %s" % str(by_goals))
		return
	if by_assists != [0, 2, 1, 3]:
		fail("in-game stats sort by assists %s" % str(by_assists))
		return
	if by_points != [0, 2, 1, 3]:
		fail("in-game stats sort by points %s" % str(by_points))
		return
	if by_shots != [0, 3, 2, 1]:
		fail("in-game stats sort by shots %s" % str(by_shots))
		return
	if by_pim != [2, 0, 1, 3]:
		fail("in-game stats sort by pim %s" % str(by_pim))
		return
	# plus/minus and shooting % (goals x 100 / shots): the crafted signed
	# plus/minus orders descending, and a zero-shot player never sorts as a
	# fabricated 0% (slot3's 0/4 = 0.0 is the only zero-shot-free last place)
	t.player_stats[0][Team.ST_PLUS_MINUS] = 5
	t.player_stats[1][Team.ST_PLUS_MINUS] = -2
	t.player_stats[2][Team.ST_PLUS_MINUS] = 1
	var by_pm := _igs_roster(InGameStats.player_rows(t, InGameStats.COL_PLUSMINUS)).slice(0, 4)
	var by_pct := _igs_roster(InGameStats.player_rows(t, InGameStats.COL_PCT)).slice(0, 4)
	# slot1 (-2) drops below every unset (0) slot; the four crafted players
	# occupy the top four (slot0 5, slot2 1, then the 0 tie by roster order)
	if by_pm != [0, 2, 3, 4]:
		fail("in-game stats sort by plus/minus %s" % str(by_pm))
		return
	if by_pct != [1, 2, 0, 3]:
		fail("in-game stats sort by shooting %% %s" % str(by_pct))
		return
	if InGameStats.shooting_percentage(3, 1) != "300.0" \
			or InGameStats.shooting_percentage(0, 0) != "-" \
			or InGameStats.shooting_percentage(1, 5) != "20.0":
		fail("in-game stats shooting percentage text")
		return
	# swapping the two tied players' names must not reorder them (roster index does)
	t.first_names[0] = "A"; t.last_names[0] = "Aye"
	t.first_names[2] = "Z"; t.last_names[2] = "Zed"
	if _igs_roster(InGameStats.player_rows(t, InGameStats.COL_GOALS)).slice(0, 4) != [1, 0, 2, 3]:
		fail("in-game stats tie order depends on the name")
		return
	var row: Dictionary = InGameStats.player_rows(t, InGameStats.COL_POINTS)[0]
	if int(row["g"]) != 1 or int(row["a"]) != 3 or int(row["p"]) != 4 \
			or int(row["sog"]) != 5 or int(row["pim"]) != 2 or int(row["number"]) != 11 \
			or int(row["pm"]) != 5 or str(row["pct"]) != "20.0" \
			or InGameStats.plus_minus_text(5) != "+5" or InGameStats.plus_minus_text(-2) != "-2" \
			or InGameStats.plus_minus_text(0) != "0":
		fail("in-game stats row fields %s" % str(row))
		return
	# goalies: save % = 1 - GA/SA, safe at zero shots; GAA = GA / GP (original)
	if InGameStats.save_percentage(17, 20) != "0.850" or InGameStats.save_percentage(0, 0) != ".000":
		fail("in-game stats save percentage")
		return
	if InGameStats.goals_against_average(7, 4) != "1.75" \
			or InGameStats.goals_against_average(3, 0) != "-" \
			or InGameStats.goals_against_average(0, 20) != "0.00":
		fail("in-game stats goals against average")
		return
	t.goalie_stats[0] = PackedInt32Array([1200, 20, 3])   # 20 minutes
	t.goalie_stats[1] = PackedInt32Array([0, 0, 0])
	t.goalie_gp = PackedInt32Array([4, 0, 0])
	t.goalie_wlt = [PackedInt32Array([3, 0, 1]), PackedInt32Array([0, 0, 0]), PackedInt32Array([0, 0, 0])]
	var gr := InGameStats.goalie_rows(t)
	if gr.size() != 3:
		fail("in-game stats goalie rows %d" % gr.size())
		return
	if int(gr[0]["gp"]) != 4 or int(gr[0]["min"]) != 20 or str(gr[0]["gaa"]) != "0.75" \
			or int(gr[0]["w"]) != 3 or int(gr[0]["l"]) != 0 or int(gr[0]["t"]) != 1 \
			or int(gr[0]["ga"]) != 3 or int(gr[0]["sa"]) != 20 \
			or str(gr[0]["pct"]) != "0.850" or str(gr[1]["pct"]) != ".000" \
			or int(gr[1]["gp"]) != 0 or str(gr[1]["gaa"]) != "-":
		fail("in-game stats goalie values %s" % str(gr))
		return
	# period labels, aggregation and the no-phantom-row rule
	if InGameStats.period_label(0) != "1" or InGameStats.period_label(3) != "OT" \
			or InGameStats.period_label(4) != "OT2":
		fail("in-game stats period labels")
		return
	var sim := Sim.new()
	sim.gs_records = [PackedByteArray([4, 1, 10, 2, 8]), PackedByteArray([4, 0, 6, 1, 9])]
	sim.gs_trailer = PackedByteArray([4, 2, 5, 1, 4])
	sim.period = 2
	var rows := InGameStats.period_rows(sim)
	if rows.size() != 3 or str(rows[0]["label"]) != "1" or str(rows[1]["label"]) != "2" \
			or str(rows[2]["label"]) != "3":
		fail("in-game stats period rows %d" % rows.size())
		return
	var tot := InGameStats.period_totals(rows)
	if int(tot["home_goals"]) != 3 or int(tot["away_goals"]) != 4 \
			or int(tot["home_shots"]) != 21 or int(tot["away_shots"]) != 21:
		fail("in-game stats period totals %s" % str(tot))
		return
	sim.period = 1
	if InGameStats.period_rows(sim).size() != 2:
		fail("in-game stats phantom period after the whistle")
		return
	print("ingame stats: columns, sorting, goalies, periods ok")

## A stored league fixture's summary read back as an event log and totals
func _game_log() -> void:
	var recs := [
		PackedByteArray([1, 0, 3, 5, 0xff, GameLog.FLAG_PP, 1, 12, 30, 0, 0]),
		PackedByteArray([2, 1, 7, 4, 2, 1, 10, 0, 0, 0, 0]),
		PackedByteArray([4, 1, 8, 0, 5, 0, 0, 0, 0, 0, 0]),
		PackedByteArray([1, 1, 9, 0xff, 0xff, 0, 2, 5, 0, 0, 0]),
		PackedByteArray([4, 0, 6, 1, 4, 0, 0, 0, 0, 0, 0]),
		PackedByteArray([4, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0])]
	var data := PackedByteArray([0, 10, 5, 0, 1, recs.size() & 0xff, recs.size() >> 8, 0, 0, 0, 0])
	for r: PackedByteArray in recs:
		data.append_array(r)
	var ev := GameLog.events(data)
	if ev.size() != 3 or int(ev[0]["kind"]) != GameLog.KIND_GOAL \
			or int(ev[0]["period"]) != 1 or int(ev[0]["mm"]) != 12 or int(ev[0]["ss"]) != 30 \
			or int(ev[1]["kind"]) != GameLog.KIND_PENALTY or int(ev[1]["side"]) != 1 \
			or int(ev[1]["roster"]) != 7 or int(ev[1]["minutes"]) != 2 \
			or int(ev[2]["kind"]) != GameLog.KIND_GOAL or int(ev[2]["period"]) != 2 \
			or int(ev[2]["side"]) != 1 or int(ev[2]["roster"]) != 9:
		fail("game log events %s" % str(ev))
		return
	# a stored finished summary keeps its final period in the trailer, so all
	# three type-4 records are real periods (nothing is dropped)
	var fp := GameLog.finished_periods(data)
	if fp.size() != 3 or int(fp[0]["home_goals"]) != 1 or int(fp[0]["home_shots"]) != 8 \
			or int(fp[0]["away_shots"]) != 5 or int(fp[1]["away_goals"]) != 1 \
			or int(fp[2]["period"]) != 3:
		fail("game log periods %s" % str(fp))
		return
	var score := GameLog.period_score(data)
	if score != [1, 1]:
		fail("game log period score %s" % str(score))
		return
	if BoxScore.summary_periods(data) != 3:
		fail("game log stored period count %d" % BoxScore.summary_periods(data))
		return
	var tot := GameLog.team_totals(data)
	if int(tot[0]["goals"]) != 1 or int(tot[0]["pp_goals"]) != 1 or int(tot[0]["shots"]) != 14 \
			or int(tot[1]["goals"]) != 1 or int(tot[1]["shots"]) != 9 \
			or int(tot[1]["penalties"]) != 1 or int(tot[1]["pim"]) != 2:
		fail("game log team totals %s" % str(tot))
		return
	var sk := GameLog.skater_totals(data)
	if sk.size() != 4:
		fail("game log skater count %d" % sk.size())
		return
	# points, goals and assists put the power-play scorer first; the penalised
	# away skater is last
	if int(sk[0]["side"]) != 0 or int(sk[0]["roster"]) != 3 or int(sk[0]["g"]) != 1 \
			or int(sk[0]["ppg"]) != 1 or int(sk[0]["p"]) != 1:
		fail("game log scorer %s" % str(sk[0]))
		return
	if int(sk[3]["roster"]) != 7 or int(sk[3]["pim"]) != 2:
		fail("game log penalised skater %s" % str(sk[3]))
		return
	print("game log: events, periods, team and skater totals ok")

func _igs_roster(rows: Array) -> Array:
	var out: Array = []
	for e: Dictionary in rows:
		out.append(int(e["roster"]))
	return out

## Game Settings reuses the Exhibition left-column settings content/behavior
func _igm_settings_reuse() -> void:
	if InGameMenu.settings_specs() != FrontMenu.setting_specs():
		fail("ingame settings specs differ from exhibition")
		return
	var flags := Session.option_flags
	var a := InGameMenu.settings_entries(flags, Session.sound_device, Session.sound_enabled)
	var b := FrontMenu.settings_entries(flags, Session.sound_device, Session.sound_enabled)
	if a.size() != b.size():
		fail("ingame settings row count")
		return
	for i in a.size():
		if (a[i] as MenuHub.Entry).display_text() != (b[i] as MenuHub.Entry).display_text() \
				or (a[i] as MenuHub.Entry).enabled != (b[i] as MenuHub.Entry).enabled:
			fail("ingame settings row %d differs" % i)
			return
	for row in a.size():
		# the Line Changes row carries session state (Auto switch): reset it
		# before each call so both sides toggle from the same state
		MatchSettings.line_auto = false
		var t1 := InGameMenu.settings_toggle(flags, row, true)
		MatchSettings.line_auto = false
		var t2 := FrontMenu.toggled_flags(flags, row, true)
		MatchSettings.line_auto = false
		var t3 := InGameMenu.settings_toggle(flags, row, false)
		MatchSettings.line_auto = false
		var t4 := FrontMenu.toggled_flags(flags, row, false)
		MatchSettings.line_auto = false
		if t1 != t2 or t3 != t4:
			fail("ingame settings toggle %d differs" % row)
			return
	print("ingame settings: exhibition left-column content and toggles reused ok")

## dismissal input: keys drained, C/Enter/Esc detected, buttons edge-detected
## In-game Team Settings Jersey row: first row, live match state, per-team
## independence and survival through other settings changes
func _igm_jerseys() -> void:
	if InGameMenu.SETTING_ROWS[0] != "Jersey":
		fail("jersey is not the first Team Settings row")
		return
	var sim := Sim.new()
	sim.opt_cursor = [Sim.CURSOR_NUMPOS, Sim.CURSOR_NAME_ALL]
	sim.opt_pos_lock = [Sim.LOCK_C, Sim.LOCK_RW]
	sim.opt_manual_goalie = [true, false]
	sim.team_skaters = [4, 3]
	sim.opt_shot_hesitation = [true, false]
	sim.opt_pass_hesitation = [true, false]
	var m := {"sim": sim}
	if InGameMenu.setting_value(m, 0, 0) != "Home" \
			or InGameMenu.setting_value(m, 1, 0) != "Away":
		fail("in-game jersey defaults not home/away")
		return
	InGameMenu.settings_cycle(m, 0, 0)
	if sim.opt_jersey[0] != Sim.JERSEY_AWAY or sim.opt_jersey[1] != Sim.JERSEY_AWAY:
		fail("home in-game jersey cycle leaked or failed")
		return
	InGameMenu.settings_cycle(m, 1, 0)
	if sim.opt_jersey[0] != Sim.JERSEY_AWAY or sim.opt_jersey[1] != Sim.JERSEY_HOME:
		fail("away in-game jersey cycle leaked or failed")
		return
	if InGameMenu.setting_value(m, 0, 0) != "Away" \
			or InGameMenu.setting_value(m, 1, 0) != "Home":
		fail("in-game jersey display not live")
		return
	if sim.opt_cursor != [Sim.CURSOR_NUMPOS, Sim.CURSOR_NAME_ALL] \
			or sim.opt_pos_lock != [Sim.LOCK_C, Sim.LOCK_RW] \
			or sim.opt_manual_goalie != [true, false] \
			or sim.team_skaters != [4, 3] or sim.opt_shot_hesitation != [true, false] or sim.opt_pass_hesitation != [true, false]:
		fail("in-game jersey change reset another Team Settings row")
		return
	# cycling cursor/lock/skaters/bc keeps both selections intact
	InGameMenu.settings_cycle(m, 0, 2)
	InGameMenu.settings_cycle(m, 0, 3)
	InGameMenu.settings_cycle(m, 0, 6)
	InGameMenu.settings_cycle(m, 0, 7)
	if sim.opt_jersey[0] != Sim.JERSEY_AWAY or sim.opt_jersey[1] != Sim.JERSEY_HOME:
		fail("other Team Settings row reset a jersey")
		return
	# navigation alone never mutates the choices
	for sel in [0, 1, 2, 3, 4, 5, 6, 7]:
		InGameMenu.settings_move(m, sel, 1)
		InGameMenu.settings_snap(m, sel)
	if sim.opt_jersey[0] != Sim.JERSEY_AWAY or sim.opt_jersey[1] != Sim.JERSEY_HOME:
		fail("menu navigation lost a jersey selection")
		return
	print("ingame jerseys: first row, live, independent, navigation-safe ok")

## Game Settings lock rows: order, gating, cycling, navigation (static
## helpers: no tree needed, m is any object with .sim)
func _igm_lock_rows() -> void:
	if InGameMenu.SETTING_ROWS != ["Jersey", "Controller", "Cursor", "Position Lock", "Player",
			"Goalie", "Skaters", "Drop Pass", "Pass Hesitation", "Shot Hesitation"]:
		fail("game settings rows %s" % str(InGameMenu.SETTING_ROWS))
		return
	var sim := Sim.new()
	sim.opt_manual_goalie = [true, true]
	sim.teams[0].first_names[3] = "Al"
	sim.teams[0].last_names[3] = "Alpha"
	sim.opt_lock_player = [3, 0]
	var m := {"sim": sim}
	# Free: every row but Player changeable
	for t in 2:
		for r in [0, 1, 2, 3, 5, 6, 7, 8, 9]:
			if not InGameMenu.setting_changeable(m, t, r):
				fail("row %d dimmed while Free" % r)
				return
		if InGameMenu.setting_changeable(m, t, 4):
			fail("Player row live while Free")
			return
	if InGameMenu.setting_value(m, 0, 3) != "Free" or InGameMenu.setting_value(m, 0, 5) != "Manual":
		fail("Free values wrong")
		return
	# home to C: Player stays dimmed, Goalie dims and reads Auto
	InGameMenu.settings_cycle(m, 0, 3)   # Free -> C
	if sim.pos_lock(0) != Sim.LOCK_C or InGameMenu.setting_value(m, 0, 3) != "C":
		fail("home lock did not reach C")
		return
	if InGameMenu.setting_changeable(m, 0, 4) or InGameMenu.setting_changeable(m, 0, 5):
		fail("Player/Goalie live in C mode")
		return
	if InGameMenu.setting_value(m, 0, 5) != "Auto" or InGameMenu.setting_value(m, 1, 5) != "Manual":
		fail("Goalie Auto not forced per-team")
		return
	# home to Player: the row enables with the saved selection, cycling browses
	for i in 5:
		InGameMenu.settings_cycle(m, 0, 3)   # C -> LW -> RW -> LD -> RD -> Player
	if sim.pos_lock(0) != Sim.LOCK_PLAYER:
		fail("home lock did not reach Player")
		return
	if not InGameMenu.setting_changeable(m, 0, 4) \
			or InGameMenu.setting_value(m, 0, 4) != "Al Alpha":
		fail("Player row did not enable with the saved selection")
		return
	var keep := sim.lock_player_roster(0)
	InGameMenu.settings_cycle(m, 0, 4)
	if sim.lock_player_roster(0) == keep:
		fail("Player row did not browse")
		return
	# Goalie lock: the Goalie row dims and reads Manual even with the stored
	# Auto choice (the lock takes the goalie itself); Player stays dimmed
	sim.opt_pos_lock = [Sim.LOCK_GOALIE, Sim.LOCK_FREE]
	sim.opt_manual_goalie[0] = false
	if InGameMenu.setting_value(m, 0, 3) != "G" \
			or InGameMenu.setting_value(m, 0, 5) != "Manual" \
			or InGameMenu.setting_changeable(m, 0, 5) \
			or InGameMenu.setting_changeable(m, 0, 4):
		fail("Goalie lock rows not Manual/dimmed")
		return
	sim.opt_manual_goalie[0] = true
	# navigation skips dimmed cells both ways
	sim.opt_pos_lock = [Sim.LOCK_C, Sim.LOCK_FREE]
	if InGameMenu.settings_move(m, 6, 1) != 12 \
			or InGameMenu.settings_move(m, 12, -1) != 6:
		fail("move did not skip dimmed Player+Goalie")
		return
	sim.opt_pos_lock = [Sim.LOCK_PLAYER, Sim.LOCK_FREE]
	if InGameMenu.settings_move(m, 6, 1) != 8:
		fail("move did not land on the enabled Player row")
		return
	# away independent; back to Free restores the Manual choice
	if sim.pos_lock(1) != 0:
		fail("away lock leaked")
		return
	sim.opt_pos_lock = [Sim.LOCK_FREE, Sim.LOCK_FREE]
	if not InGameMenu.setting_changeable(m, 0, 5) or InGameMenu.setting_value(m, 0, 5) != "Manual":
		fail("Free did not restore Manual")
		return
	print("ingame lock: rows, gating, cycling, navigation ok")

func _igm_dismiss() -> void:
	if InGameMenu.dismiss_keys() != [MenuHub.ENTER, MenuHub.ESC]:
		fail("ingame dismiss keys")
		return
	# only Enter/Esc are keyboard dismissal codes; the C/X buttons are the
	# configured menu_c/menu_x actions, never literal character codes
	if not InGameMenu.is_confirm(MenuHub.ENTER) or InGameMenu.is_confirm(0x43) \
			or InGameMenu.is_confirm(0x63):
		fail("ingame confirm key vocabulary")
		return
	if not InGameMenu.is_back(MenuHub.ESC) or InGameMenu.is_back(0x58) \
			or InGameMenu.is_back(0x78):
		fail("ingame back key vocabulary")
		return
	var buf := [MenuHub.UP, MenuHub.ENTER]
	if not InGameMenu.consume_dismiss(buf) or not buf.is_empty():
		fail("ingame dismiss did not consume Enter")
		return
	buf = [MenuHub.UP, MenuHub.DOWN]
	if InGameMenu.consume_dismiss(buf) or not buf.is_empty():
		fail("ingame dismiss fired on arrows or leaked")
		return
	# a literal C/X character is not a dismissal code (only its configured
	# action edge is), so the buffer drains without reporting a hit
	buf = [0x63]
	if InGameMenu.consume_dismiss(buf) or not buf.is_empty():
		fail("literal C treated as a dismissal code")
		return
	buf = [0x78]
	if InGameMenu.consume_dismiss(buf) or not buf.is_empty():
		fail("literal X treated as a dismissal code")
		return
	buf = []
	if InGameMenu.consume_dismiss(buf):
		fail("ingame dismiss fired on empty buffer")
		return
	if InGameMenu.dismiss_buttons() != [false, false, false, false]:
		fail("ingame dismiss buttons baseline")
		return
	var u := Ui.new()
	root.add_child(u)
	var bs := BoxScore.new()
	bs.ui = u
	bs._dismiss_baseline()
	if bs._dismiss_key() != 0:
		fail("ingame dismiss_key fired with no input")
		u.queue_free()
		return
	u.push_key(MenuHub.ESC)
	if bs._dismiss_key() != 3:
		fail("ingame dismiss_key missed Esc")
		u.queue_free()
		return
	# literal X and C characters do nothing on their own
	u.push_key(0x78)
	if bs._dismiss_key() != 0:
		fail("literal X dismissed the screen")
		u.queue_free()
		return
	u.push_key(0x43)
	if bs._dismiss_key() != 0:
		fail("literal C advanced the screen")
		u.queue_free()
		return
	u.push_key(MenuHub.DOWN)
	if bs._dismiss_key() != 1:
		fail("ingame dismiss_key missed the page turn")
		u.queue_free()
		return
	Input.action_press("menu_c")
	if bs._dismiss_key() != 2:
		fail("ingame dismiss_key missed the C edge")
		Input.action_release("menu_c")
		u.queue_free()
		return
	if bs._dismiss_key() != 0:
		fail("ingame dismiss_key refired the held C edge")
		Input.action_release("menu_c")
		u.queue_free()
		return
	Input.action_release("menu_c")
	Input.action_press("menu_x")
	if bs._dismiss_key() != 3:
		fail("ingame dismiss_key missed the X edge")
		Input.action_release("menu_x")
		u.queue_free()
		return
	Input.action_release("menu_x")
	u.queue_free()
	print("ingame dismiss: keys, drain, C/X action edges ok")

## temporary Out of town entry: below Back to game only while pending
func _igm_oott() -> void:
	var ig := InGameMenu.new()
	ig.sel = 2
	ig.set_oott(true)
	if ig.n_items() != 10 or ig.label_at(1) != "Out of town" or ig.action_at(1) != "outoftown" or ig.action_at(0) != "back" \
			or ig.action_at(2) != "replay" or ig.sel != 3 or ig.action_at(9) != "exit":
		fail("ingame oott entry wrong")
	# always available while pending, even with no human on either side
	ig.sel = 0
	ig.move(1, false, false)
	if ig.sel != 1 or ig.activate(false, false) != "outoftown" or not ig.select(1, false, false):
		fail("ingame oott not selectable")
	# only on the menu itself, and the rows after it still open their pages
	ig.reveal("settings")
	if ig.activate(false, false) != "" or ig.page != "settings" or ig.action_at(1) != "team_settings" or not ig.back() \
			or ig.action_at(ig.sel) != "settings":
		fail("ingame oott shifted the pages")
	ig.set_oott(false)
	if ig.n_items() != 9 or ig.action_at(1) != "replay" or ig.action_at(ig.sel) != "settings":
		fail("ingame oott lingered after clearing")
	print("ingame oott: pending entry, order, availability ok")

## sports confirmation question per mode (keyboard box shares these lines)
func _igm_sports() -> void:
	if InGameMenu.sports_lines(0) != ["Returning to the main menu", "may lose this game's data.", "Do you wish to return?"]:
		fail("ingame sports exhibition lines")
		return
	if (InGameMenu.sports_lines(1) as Array)[0] != "Returning to the playoff tree":
		fail("ingame sports playoff lines")
		return
	if (InGameMenu.sports_lines(2) as Array)[0] != "Returning out of the game":
		fail("ingame sports league lines")
		return
	print("ingame sports: confirmation question per mode ok")

## the photo behind the menu of a match drawn as nodes: fitted full width, the sides not cropped away
func _igm_photo() -> void:
	# the node menu fits gem15 full width (aspect kept, centered vertically)
	var pm := PauseMenu.new()
	var fit: Array = pm._fit_photo(PhotoBg.GEM_PAUSE)
	pm.free()
	if fit.is_empty():
		fail("ingame node photo missing")
		return
	var src := PhotoBg.load_image_file(PhotoBg.GEM_PAUSE)
	if src == null or src.is_empty():
		fail("ingame node photo source missing")
		return
	var h := maxi(1, int(round(640.0 * src.get_height() / src.get_width())))
	var tex: Texture2D = fit[0]
	if tex.get_width() != 640 or tex.get_height() != h or int(fit[1]) != (480 - h) / 2:
		fail("ingame node photo not full-width fit")
		return
	# gem18 (edit lines) keeps its exact cover on the node path
	var pm2 := PauseMenu.new()
	var cov: Array = pm2._fit_photo(PhotoBg.GEM_EDIT)
	pm2.free()
	if cov.is_empty() or (cov[0] as Texture2D).get_width() != 640 \
			or (cov[0] as Texture2D).get_height() != 480 or int(cov[1]) != 0:
		fail("ingame node edit photo changed")
		return
	print("ingame photo: node fit ok")

## the wording of the questions; how they are answered is menu_sheet_tests
func _igm_confirm() -> void:
	if InGameMenu.quit_text("Quit to desktop", true) != "Quit" or InGameMenu.quit_text("Quit to desktop", false) != "Quit to desktop" \
			or InGameMenu.quit_text(InGameMenu.exit_lines()[0], true) != "Quitting the game":
		fail("a browser's quit text is wrong")
	if InGameMenu.exit_lines() != ["Quitting to the desktop", "may lose this game's data.", "Do you wish to quit?"]:
		fail("ingame exit lines")

## the page of the menu, in a match and after it: every entry with a label, and help for each
func _igm_menu_pages() -> void:
	var screens := InGameScreens.new(null)
	var menus := InGameMenu.PAGES.keys().map(func(p):
		var ig := InGameMenu.new()
		ig.page = p
		return ig)
	for ig in menus + [PostGameMenu.new()]:
		for i in ig.n_items():
			if not InGameScreens.ABOUT.has(ig.action_at(i)):
				fail("menu page: no help for %s" % ig.action_at(i))
			if not ig.label_at(i) != "":
				fail("menu page: entry %d without a label" % i)
		var rows: Array = screens.menu_rows(ig, true, false)
		if rows.size() != ig.n_items() or not rows[0]["enabled"]:
			fail("menu page: %d rows" % rows.size())
	for t in [[0, "1st period"], [2, "3rd period"], [3, "Overtime"], [4, "Overtime 2"]]:
		if InGameScreens.period_name(t[0]) != t[1]:
			fail("period name %s" % str(t))
	for t in [[1, "After the 1st period"], [3, "After the 3rd period"], [4, "After overtime"], [5, "After overtime 2"]]:
		if InGameScreens.break_name(t[0]) != t[1]:
			fail("break name %s" % str(t))

## Scoring/penalty summary navigation (shared _summary_pages model): Up, Down,
## C and Enter advance through the periods in order (overtime only when the
## range covers it); Esc and X exit at once; the last page leaves exactly once.
func summary_nav_tests() -> void:
	_sn_dismiss_codes()
	await _sn_open_input_ignored()
	await _sn_summary_waits()
	await _sn_postgame_nowait()
	_sn_period_range()
	await _sn_sequence()
	_sn_pages()

## headless BoxScore harness: real Ui node, image-backed Screen8, no game data
func _sn_box() -> Array:
	await process_frame
	await process_frame
	var u := Ui.new()
	root.add_child(u)
	var scr := Screen8.new()
	root.add_child(scr)
	var bs := BoxScore.new()
	bs.ui = u
	bs.scr = scr
	bs._fh = 8
	bs._dismiss_baseline()
	return [u, scr, bs]

## input codes: Up/Down turn (1), C/Enter advance-or-dismiss (2), Esc/X exit (3)
func _sn_dismiss_codes() -> void:
	var u := Ui.new()
	root.add_child(u)
	var bs := BoxScore.new()
	bs.ui = u
	bs._dismiss_baseline()
	for k in [MenuHub.UP, MenuHub.DOWN]:
		u.push_key(k)
		if bs._dismiss_key() != 1:
			fail("summary dismiss_key %d not advance-turn" % k)
			u.queue_free()
			return
	u.push_key(MenuHub.ENTER)
	if bs._dismiss_key() != 2:
		fail("summary dismiss_key Enter not advance")
		u.queue_free()
		return
	# a literal C/X character is not a dismissal code
	u.push_key(0x63)
	if bs._dismiss_key() != 0:
		fail("summary dismiss_key advanced on literal C")
		u.queue_free()
		return
	u.push_key(0x78)
	if bs._dismiss_key() != 0:
		fail("summary dismiss_key exited on literal X")
		u.queue_free()
		return
	u.push_key(MenuHub.ESC)
	if bs._dismiss_key() != 3:
		fail("summary dismiss_key Esc not exit")
		u.queue_free()
		return
	# exit wins over a queued advance
	u.push_key(MenuHub.ENTER)
	u.push_key(MenuHub.ESC)
	if bs._dismiss_key() != 3:
		fail("summary dismiss_key Esc did not win")
		u.queue_free()
		return
	if bs._dismiss_key() != 0:
		fail("summary dismiss_key fired with no input")
		u.queue_free()
		return
	Input.action_press("menu_c")
	if bs._dismiss_key() != 2:
		fail("summary dismiss_key C button not advance")
		Input.action_release("menu_c")
		u.queue_free()
		return
	Input.action_release("menu_c")
	Input.action_press("menu_x")
	if bs._dismiss_key() != 3:
		fail("summary dismiss_key X button not exit")
		Input.action_release("menu_x")
		u.queue_free()
		return
	Input.action_release("menu_x")
	u.queue_free()
	print("summary nav: dismiss codes ok")

## the input that opened a summary must not advance its first page: a
## keyboard-synthesized Enter release (event type 3) is not a pointer click,
## while a genuine mouse release (type 1) still turns the page, and the legacy
## default keeps counting every button event as before
func _sn_open_input_ignored() -> void:
	async_ok = true
	async_deadline = Time.get_ticks_msec() + 240000
	# frames must tick before nodes join the tree in --script mode
	await process_frame
	await process_frame
	var u := Ui.new()
	root.add_child(u)
	u.push(3, 2)
	if await u.wait_ticks_or_input(20, Callable(), true) != 0:
		fail("keyboard Enter release paged a summary")
		u.queue_free()
		return
	u.push(1, 2)
	if await u.wait_ticks_or_input(20, Callable(), true) != 1:
		fail("pointer click did not page a summary")
		u.queue_free()
		return
	u.push(3, 2)
	if await u.wait_ticks_or_input(20) != 1:
		fail("legacy keyboard release no longer pages")
		u.queue_free()
		return
	u.queue_free()
	print("summary nav: opening input ignored, pointer click pages ok")

## summary waits: Up/Down/C/Enter advance, Esc/X exit
func _sn_summary_waits() -> void:
	async_ok = true
	async_deadline = Time.get_ticks_msec() + 240000
	var parts := await _sn_box()
	var u: Ui = parts[0]
	var scr: Screen8 = parts[1]
	var bs: BoxScore = parts[2]
	for k in [MenuHub.UP, MenuHub.DOWN, MenuHub.ENTER]:
		u.push_key(k)
		if await bs._page_wait() != 1:
			fail("summary wait did not advance on %d" % k)
			u.queue_free()
			scr.queue_free()
			return
	u.push_key(MenuHub.ESC)
	if await bs._page_wait() != 3:
		fail("summary wait did not exit on Esc")
		u.queue_free()
		scr.queue_free()
		return
	Input.action_press("menu_x")
	if await bs._page_wait() != 3:
		fail("summary wait did not exit on X")
		Input.action_release("menu_x")
		u.queue_free()
		scr.queue_free()
		return
	Input.action_release("menu_x")
	Input.action_press("menu_c")
	if await bs._page_wait() != 1:
		fail("summary wait did not advance on C button")
		Input.action_release("menu_c")
		u.queue_free()
		scr.queue_free()
		return
	Input.action_release("menu_c")
	u.queue_free()
	scr.queue_free()
	print("summary nav: waits advance/exit ok")

## post-game scoring without hold: keyboard Enter and the configured C button
## advance (once per press, nothing leaks into the next screen); Esc exits; an
## untouched summary still times out on its own
func _sn_postgame_nowait() -> void:
	async_ok = true
	async_deadline = Time.get_ticks_msec() + 240000
	var parts := await _sn_box()
	var u: Ui = parts[0]
	var scr: Screen8 = parts[1]
	var bs: BoxScore = parts[2]
	bs._dismiss_baseline()
	u.push_key(MenuHub.ENTER)
	if await bs._page_wait() != 1:
		fail("postgame wait did not advance on Enter")
		u.queue_free()
		scr.queue_free()
		return
	if not u.keys.is_empty():
		fail("postgame Enter leaked past one advance")
		u.queue_free()
		scr.queue_free()
		return
	# the configured C button advances exactly like Enter
	Input.action_press("menu_c")
	if await bs._page_wait() != 1:
		fail("postgame wait did not advance on C button")
		Input.action_release("menu_c")
		u.queue_free()
		scr.queue_free()
		return
	Input.action_release("menu_c")
	bs._dismiss_key()   # observe the release so a later press edges again
	u.push_key(MenuHub.ESC)
	if await bs._page_wait() != 3:
		fail("postgame wait did not exit on Esc")
		u.queue_free()
		scr.queue_free()
		return
	u.queue_free()
	scr.queue_free()
	print("summary nav: postgame Enter/C advance ok")

## period order: first, second, third, then overtime only when covered
func _sn_period_range() -> void:
	if BoxScore.summary_period_range(1, 3) != [1, 2, 3]:
		fail("summary range 1..3 wrong")
		return
	if BoxScore.summary_period_range(1, 4) != [1, 2, 3, 4]:
		fail("summary range 1..4 missed overtime")
		return
	if BoxScore.summary_period_range(2, 3) != [2, 3] or BoxScore.summary_period_range(1, 1) != [1]:
		fail("summary range sub wrong")
		return
	print("summary nav: period order and overtime gating ok")

## scripted BoxScore: records shown periods and wait counts, feeds one key
## per page wait through the real wait path
class SeqBoxScore extends BoxScore:
	var periods: Array = []
	var waits := 0
	var feed: Array = []
	func _say_score(_from: int, _to: int, _recs: Array) -> void:
		pass
	func _page(kind: int, period: int, logos: bool) -> void:
		periods.append(period)
		super(kind, period, logos)
	func _page_wait() -> int:
		waits += 1
		var pressed := false
		if not feed.is_empty():
			var k = feed.pop_front()
			if k is String and str(k) == "C":
				Input.action_press("menu_c")
				pressed = true
			else:
				ui.push_key(int(k))
		var r := await super()
		if pressed:
			Input.action_release("menu_c")
			_dismiss_key()   # observe the release so the next press edges again
		return r

## headless sequence harness over the scripted BoxScore
func _sn_seq_box() -> Array:
	await process_frame
	await process_frame
	var u := Ui.new()
	root.add_child(u)
	var scr := Screen8.new()
	root.add_child(scr)
	var bs := SeqBoxScore.new()
	bs.ui = u
	bs.scr = scr
	bs._fh = 8
	bs._dismiss_baseline()
	return [u, scr, bs]

## full penalty-summary drive: ordered pages, overtime only when covered, the
## last page leaves exactly once (one wait per page, no dup, no skip, no loop)
func _sn_sequence() -> void:
	async_ok = true
	async_deadline = Time.get_ticks_msec() + 240000
	var teams := [PackedByteArray(), PackedByteArray()]
	var parts := await _sn_seq_box()
	var u: Ui = parts[0]
	var scr: Screen8 = parts[1]
	var bs: SeqBoxScore = parts[2]
	bs.feed = [MenuHub.DOWN, "C", MenuHub.ENTER, MenuHub.ESC]
	var r: int = await bs._summary_pages(1, 4, [], teams)
	if bs.periods != [1, 2, 3, 4]:
		fail("summary sequence order %s" % str(bs.periods))
		u.queue_free()
		scr.queue_free()
		return
	if bs.waits != 4 or r != 3:
		fail("summary sequence did not leave once (waits %d, r %d)" % [bs.waits, r])
		u.queue_free()
		scr.queue_free()
		return
	# regulation games show no overtime screen
	var parts2 := await _sn_seq_box()
	var u2: Ui = parts2[0]
	var scr2: Screen8 = parts2[1]
	var bs2: SeqBoxScore = parts2[2]
	bs2.feed = [MenuHub.UP, MenuHub.DOWN, MenuHub.ESC]
	var r2: int = await bs2._summary_pages(1, 3, [], teams)
	if bs2.periods != [1, 2, 3]:
		fail("summary regulation order %s" % str(bs2.periods))
		u.queue_free()
		scr.queue_free()
		u2.queue_free()
		scr2.queue_free()
		return
	if bs2.waits != 3 or r2 != 3:
		fail("summary regulation did not leave once (waits %d, r %d)" % [bs2.waits, r2])
		u.queue_free()
		scr.queue_free()
		u2.queue_free()
		scr2.queue_free()
		return
	u.queue_free()
	scr.queue_free()
	u2.queue_free()
	scr2.queue_free()
	print("summary nav: ordered sequences leave once ok")

## The pages the menus open on the same data: every period named, its goals or penalties under it, a
## period without any saying so, the shots; the scratches with the injured marked.
func _sn_pages() -> void:
	var bs := PageBoxScore.new()
	var goal := func(team, who, a1, a2, how, period, mins, secs): return PackedByteArray([1, team, who, a1, a2, how, period, mins, secs])
	var recs := [goal.call(0, 3, 5, 0xff, 4, 1, 2, 7), PackedByteArray([4, 0, 9, 0, 4]),
		goal.call(0, 3, 0xff, 0xff, 2, 3, 11, 0), PackedByteArray([2, 1, 6, 0xff, 2, 3, 4, 5]),
		PackedByteArray([4, 0, 6, 0, 8])]
	var teams := [bs.team("BOS", "Boston"), bs.team("BUF", "Buffalo")]
	var got: Array = bs.summary_page(1, 3, recs, teams)["table"]["cells"]
	var want := [["1st period      Shots on goal: Boston 9, Buffalo 4"], ["BOS   P3 (1st)", "Power play", "P5", "02:07"],
		["2nd period      Shots on goal: Boston 6, Buffalo 8"], ["No goals", ""], ["3rd period"],
		["BOS   P3 (2nd)", "Short-handed", "", "11:00"], ["Shots on goal in the game: Boston 15, Buffalo 12"]]
	if got != want:
		fail("scoring page %s" % str(got))
	got = bs.summary_page(2, 3, recs, teams)["table"]["cells"]
	if got.size() != 6 or got[1] != ["No penalties", ""] or got[5][0] != "BUF   P6" or got[5].slice(2) != ["2", "04:05"]:
		fail("penalty page %s" % str(got))
	got = bs.scratches_page(teams)["table"]["cells"]
	if got != [["Boston"], ["P7", ""], ["P8", "Injured"], ["Buffalo"], ["Nobody", ""]]:
		fail("scratches page %s" % str(got))
	got = BoxScore.statistics_page([range(12), range(12, 24)], ["Boston", "Buffalo"])["table"]["cells"]
	if got.size() != 12 or got[3].slice(1) != ["3", "15"]:
		fail("statistics page %s" % str(got))
	print("summary pages: goals, penalties, scratches, statistics ok")

## the box score without game files: players are called by their roster index
class PageBoxScore extends BoxScore:
	func team(abbrev: String, city: String) -> PackedByteArray:
		var rec := PackedByteArray()
		rec.resize(0x2e8)
		for i in abbrev.length():
			rec[i] = abbrev.unicode_at(i)
		for i in city.length():
			rec[0x1a + i] = city.unicode_at(i)
		return rec
	func _player_key(_team: PackedByteArray, r: int) -> PackedByteArray:
		var key := PackedByteArray()
		key.resize(0x34)
		for i in ("P%d" % r).length():
			key[0x13 + i] = ("P%d" % r).unicode_at(i)
		return key
	func _season_goals(_key: PackedByteArray) -> int:
		return 0
	func _line_table(side: int, _rec: PackedByteArray) -> PackedByteArray:
		var lt := PackedByteArray()
		lt.resize(0x30)
		lt.fill(100)
		if side == 0:
			lt[0x28] = 7
			lt[0x2a] = 8
		return lt
	func _injured_for_game(_side: int, idx: int) -> bool:
		return idx == 8

## the front end without its assets: the pages of MenuSheet with one of the game's fonts
class SheetFront extends FrontEnd:
	func _ready() -> void:
		scr = Screen8.new()
		add_child(scr)
		ui = Ui.new()
		add_child(ui)
		ui.active = true

## The questions, lists and texts of MenuSheet as the callers use them, by the keys: the way round
## the ends, Enter, Esc, marking rows, typing with a range, and the screen under it as it was.
func menu_sheet_tests() -> void:
	async_ok = true
	async_deadline = Time.get_ticks_msec() + 60000
	var gf: Node = load("res://autoload/GameFiles.gd").new()
	gf.use_data = false
	gf.set_game_dir(OS.get_environment("NHL_GAME_DIR") if OS.get_environment("NHL_GAME_DIR") != "" else gf.repository_game_dir(), false)
	if not gf.available():
		fail("menu sheet setup (no game files)")
		gf.free()
		return
	var fe := SheetFront.new()
	fe.font_main = Vfn.parse(gf.read("s1.vfn"))
	gf.free()
	root.add_child(fe)
	await process_frame
	fe.scr.dac.fill(9)
	var scale := root.content_scale_size
	var L := MenuHub.LEFT
	var R := MenuHub.RIGHT
	var U := MenuHub.UP
	var D := MenuHub.DOWN
	var E := MenuHub.ENTER
	var X := MenuHub.ESC
	for t in [[[E], 0], [[R, E], 1], [[L, E], 2], [[D, D, D, E], 0], [[U, E], 2], [[R, X], -1]]:
		await _sheet_case(fe, "ask", t, func(): return await fe.message_dialog(["Sure?"], ["No", "Yes", "Later"]))
	for t in [[[D, E], 1], [[U, E], 2], [[X], -1]]:
		await _sheet_case(fe, "list", t, func(): return await fe.listbox_dialog(["a", "b", "c"], "Pick"))
	var marks := PackedByteArray([0, 0, 0])
	await _sheet_case(fe, "marks", [[D, E, D, E, D, E], 1], func(): return await fe.listbox_dialog(["a", "b", "c"], "Pick", true, marks))
	if marks != PackedByteArray([0, 0xff, 0xff]):
		fail("menu sheet: marked rows %s" % str(marks))
	for t in [[["A".unicode_at(0), "x".unicode_at(0), E], "Ax"], [["b".unicode_at(0), 8, "7".unicode_at(0), E], "7"], [[E, "q".unicode_at(0), E], "q"]]:
		await _sheet_case(fe, "text", t, func(): return await fe.text_entry_dialog("Name", 8, 5, true))
	await _sheet_case(fe, "text to edit", [["!".unicode_at(0), "2".unicode_at(0), E], "OLD2"], func(): return await fe.text_entry_dialog("Name", 8, 5, true, "OLD"))
	await fe.get_tree().process_frame
	await _sheet_case(fe, "number", [["9".unicode_at(0), "9".unicode_at(0), E, "4".unicode_at(0), "2".unicode_at(0), E], 42],
		func(): return await fe.number_entry_dialog("Number", 2, 1, 50))
	# digits past the end are refused, so the backspace takes the last one that is there
	var many := "123456".to_ascii_buffer()
	await _sheet_case(fe, "too many digits", [Array(many) + [8, "7".unicode_at(0), E], 17],
		func(): return await fe.number_entry_dialog("Number", 2, 1, 50))
	if fe.sheet.opened or root.content_scale_size != scale or fe.scr.dac[5] != 9:
		fail("menu sheet: the screen under a dialog did not come back")
	await _sheet_questions(fe)
	# Q and E turn the pages while the player plays with neither, else only PgUp and PgDn
	var own: Dictionary = fe.ui.menu_keyboard_profile
	fe.ui.menu_keyboard_profile = ControllerProfiles.default_profile("P")
	if fe.sheet.action(0x71) != "prev" or fe.sheet.action(0x45) != "next" or fe.sheet.key_name("page") != "Q/E":
		fail("menu sheet: Q and E do not turn the page")
	fe.ui.menu_keyboard_profile["actions"]["a"]["key"] = KEY_Q
	if fe.sheet.action(0x71) == "prev" or fe.sheet.action(0x4900) != "prev" or fe.sheet.key_name("page") != "PgUp/PgDn":
		fail("menu sheet: a key the player plays with turns the page")
	# Space is the page's "start", where there is one and the player does not play with it
	var page_was: Dictionary = fe.sheet._page
	fe.sheet._page = {"hints": [["start", "Create"]]}
	if fe.sheet.action(0x20) != "start" or fe.sheet.key_name("start") != "Space":
		fail("menu sheet: Space does not start")
	fe.ui.menu_keyboard_profile["actions"]["a"]["key"] = KEY_SPACE
	if fe.sheet.action(0x20) == "start" or fe.sheet.key_name("start") != "":
		fail("menu sheet: Space starts for a player who plays with it")
	fe.ui.menu_keyboard_profile["actions"]["a"]["key"] = KEY_Q
	fe.sheet._page = {"hints": [["move", "Move"]]}
	if fe.sheet.action(0x20) != "":
		fail("menu sheet: Space starts on a page without a start")
	fe.sheet._page = page_was
	fe.ui.menu_keyboard_profile = own
	# a click on an answer takes it
	var out := []
	var run := func(): out.append(await fe.message_dialog(["Sure?"], ["No", "Yes"]))
	run.call()
	for i in 4:
		await process_frame
	var yes: Rect2i = fe.sheet.v.hits.filter(func(h): return h["a"] == "answer" and h["b"] == 1)[0]["rect"]
	fe.ui.mouse_moved = true
	fe.ui.push(1, 1, 0, yes.get_center().x, yes.get_center().y)
	fe.ui.push(1, 2, 0, yes.get_center().x, yes.get_center().y)
	for i in 10:
		await process_frame
	if out != [1]:
		fail("menu sheet: a click on Yes gave %s" % str(out))
	fe.queue_free()
	print("menu sheet: questions, lists, texts and the mouse ok")

## `t`: [keys, the result]; a key every third frame, as a hand would
## Leave match asks in every kind of game (A8), Esc in an online room asks too, and the guide shows
## the keys and can be left
func _sheet_questions(fe: FrontEnd) -> void:
	var R := MenuHub.RIGHT
	var E := MenuHub.ENTER
	var X := MenuHub.ESC
	var mode := Session.mode
	var m := _LengthMatch.new()
	m.sim = Sim.new()
	var screens := InGameScreens.new(fe)
	screens.sheet = fe.sheet
	for k in 3:
		Session.mode = k
		var ig := InGameMenu.new()
		ig.reveal("sports")
		for keys in [[E], [X]]:
			await _sheet_case(fe, "leave a game of kind %d" % k, [keys, ""], func(): return await screens._pause_new_enter(ig, m, true, false))
		var asked := []
		var run := func(): asked.append(await screens._pause_new_enter(ig, m, true, false))
		run.call()
		for i in 3:
			await process_frame
		if fe.sheet._page.get("ask", []).is_empty() or not str(fe.sheet._page["ask"]).contains(InGameMenu.sports_lines(k)[0]):
			fail("leaving a game of kind %d does not say where it leads: %s" % [k, fe.sheet._page.get("ask")])
		fe.ui.push_key(X)
		for i in 4:
			await process_frame
	Session.mode = mode
	m.free()
	fe.sheet.close()

	var fm := FrontMenu.new(fe)
	fm.online = _RoomOnline.new()
	for t in [[[E], false], [[X], false], [[R, E], true]]:
		await _sheet_case(fe, "leave the room", t, func(): return await fm._leave_room())
	if fm.online.polls < 10:
		fail("the room is not read while the question is open")
	# a match that starts, or a room that is gone, takes the question away and nothing more
	for gone in [false, true]:
		var out := []
		var run := func(): out.append(await fm._leave_room())
		run.call()
		for i in 3:
			await process_frame
		if gone:
			fm.online.lobby.lobby_id = ""
		else:
			fm.online.starts = true
		for i in 8:
			await process_frame
		if out != [false] or not fe.ui.keys.is_empty():
			fail("the question stays over a match or a lost room: %s, keys %s" % [out, fe.ui.keys])
		fm.online.starts = false
		fm.online.lobby.lobby_id = "room"
	fe.sheet.close()

	DirAccess.remove_absolute(NOTE_TMP)
	if HowToPlay.seen(NOTE_TMP):
		fail("How to play was seen before")
	HowToPlay.set_seen(NOTE_TMP)
	if not HowToPlay.seen(NOTE_TMP):
		fail("How to play is not remembered")
	DirAccess.remove_absolute(NOTE_TMP)
	for k in [E, X]:
		await _sheet_case(fe, "how to play", [[k], null], func(): return await HowToPlay.first_page(fe))
	if fe.sheet.opened:
		fail("How to play stays open")
	var keys := ControllerProfiles.default_profile("K")
	ControllerProfiles.reset_profile(keys)
	var rows := HowToPlay.rows(keys)
	if rows.size() != HowToPlay.ROWS.size() or rows[0]["value"] != "Arrow keys" or rows.any(func(row): return row["value"] in ["", "-"]):
		fail("How to play lacks keys: %s" % [rows.map(func(row): return row["value"])])
	keys["pad"] = {"guid": "g", "name": "DualSense", "raw_name": "", "vendor_id": 0x54c, "product_id": 0xce6}
	ControllerProfiles.reset_profile(keys)
	if HowToPlay.rows(keys)[0]["value"] != "Stick, D-pad" or HowToPlay.rows(keys).any(func(row): return row["value"] in ["", "-"]):
		fail("How to play lacks the pad's buttons: %s" % [HowToPlay.rows(keys).map(func(row): return row["value"])])
	fe.sheet.open(PhotoBg.GEM_MAIN)
	await _sheet_case(fe, "the guide", [[0x5100, MenuHub.DOWN, X], null], func(): return await HowToPlay.guide(fe, fm.gameplay_guide_lines()))
	fe.sheet.close()

const NOTE_TMP := "user://how_to_play_test.cfg"

## a room to leave, without a lobby server
class _RoomOnline extends OnlineScreen:
	var polls := 0
	var starts := false
	func _init() -> void:
		lobby = LobbyClient.new("", "Ann")
		lobby.lobby_id = "room"
	func poll() -> bool:
		polls += 1
		return starts

func _sheet_case(fe: FrontEnd, what: String, t: Array, body: Callable) -> void:
	var out := []
	var run := func(): out.append(await body.call())
	run.call()
	for k in t[0]:
		for i in 3:
			await process_frame
		fe.ui.push_key(k)
	for i in 8:
		await process_frame
	if out != [t[1]]:
		fail("menu sheet: %s %s gave %s, want %s" % [what, str(t[0]), str(out), str(t[1])])

## In-game line editor (InGameEdit) over the live assignments
func ingame_edit_tests() -> void:
	_ige_layout_entries()
	_ige_uniform_sections()
	_ige_subtitle()
	_ige_nav()
	_ige_attr_modes()
	_ige_sub()
	_ige_groups()
	_ige_eligibility_audit()
	_ige_options()
	_ige_apply_live()
	_ige_pausemenu_flow()
	_ige_notes()

## the pause menu's line editor says what a press did
func _ige_notes() -> void:
	var screens := InGameScreens.new(null)
	var ed := _ige_fake_ed()
	ed.team_id = 99
	ed.col = 0
	ed.row = 1
	screens._pause_edit_confirm(ed)
	var cands := ed.candidates(ed.sub_slot)
	ed.sub_cursor = cands.find(5)
	screens._pause_edit_confirm(ed)
	if not ed.note.contains(ed.entry_name(1)) or int(ed.lt[1]) != 5:
		fail("a replacement is not told: '%s'" % ed.note)
	ed.open_options()
	screens._pause_edit_option(ed)
	if ed.note != "The original lines are back.":
		fail("the original lines are not told: '%s'" % ed.note)
	ed.open_options()
	ed.options = 1
	screens._pause_edit_option(ed)
	if not ed.note.contains("not saved lines"):
		fail("missing saved lines are not told: '%s'" % ed.note)
	ed.read_only = true
	ed.note = ""
	screens._pause_edit_confirm(ed)
	if ed.note != InGameScreens.LOOK_ONLY:
		fail("the computer's lines refuse without a word: '%s'" % ed.note)

func _ige_fake_ed() -> InGameEdit:
	var info := _le_fake_info()
	info.city = "Vancouver"
	info.name = "Canucks"
	var ed := InGameEdit.new(0)
	ed.load_team(7, info, _le_fake_lt())
	return ed

## Name cursor glyphs: SCOR2B alone is one stipple half of the dithered score
## font (dotted outlines); overlaying the SCOR3B mate at the same origin must
## add exactly the missing pixels (solid), like PanelView.score_texture.
func cursor_name_tests() -> void:
	var GF = load("res://autoload/GameFiles.gd")
	var gf: Node = GF.new()
	gf.use_data = false
	var dir := OS.get_environment("NHL_GAME_DIR")
	if dir == "" or not DirAccess.dir_exists_absolute(dir):
		dir = GF.repository_game_dir()
	if dir != "":
		gf.set_game_dir(dir, false)
	if not gf.available():
		fail("cursor-name setup (no game files)")
		gf.free()
		return
	var fa: Vfn = Vfn.parse(gf.read("scor3b.vfn"))
	var fb: Vfn = Vfn.parse(gf.read("scor2b.vfn"))
	gf.free()
	if fa == null or fb == null:
		fail("cursor-name setup (no score fonts)")
		return
	var s := "Wesley"
	var w := maxi(maxi(fa.text_width(s), fb.text_width(s)), 1)
	var h := maxi(fa.height, fb.height)
	var only_b := Image.create_empty(w, h, false, Image.FORMAT_RGBA8)
	fb.draw(only_b, s, 0, 0, Color.WHITE)
	var both := Image.create_empty(w, h, false, Image.FORMAT_RGBA8)
	fa.draw(both, s, 0, 0, Color.WHITE)
	fb.draw(both, s, 0, 0, Color.WHITE)
	var cb := 0
	var cab := 0
	for y in h:
		for x in w:
			if only_b.get_pixel(x, y).a > 0.0:
				cb += 1
			if both.get_pixel(x, y).a > 0.0:
				cab += 1
	if cb <= 0 or cab <= cb:
		fail("cursor-name mate adds no pixels (%d -> %d)" % [cb, cab])
		return
	print("cursor name: scor3b+scor2b solid (%d -> %d px) ok" % [cb, cab])

## Cursor label modes: the four options in order, legacy meanings kept, the
## active/all rendering model per team, and the in-game menu cycle.
func cursor_label_tests() -> void:
	_cur_labels_order()
	_cur_legacy_active()
	_cur_active_vs_all()
	_cur_team_filter()
	_cur_menu_cycle()

## exactly the four options in order, with the legacy numbers behind them
func _cur_labels_order() -> void:
	if Sim.CURSOR_LABELS != ["name (active)", "name (all)", "number&position (active)", "number&position (all)"]:
		fail("cursor modes %s" % str(Sim.CURSOR_LABELS))
		return
	if Sim.CURSOR_ORDER != [Sim.CURSOR_NAME, Sim.CURSOR_NAME_ALL, Sim.CURSOR_NUMPOS, Sim.CURSOR_NUMPOS_ALL]:
		fail("cursor order values %s" % str(Sim.CURSOR_ORDER))
		return
	for v in 4:
		if Sim.cursor_value_at(Sim.cursor_display_pos(v)) != v:
			fail("cursor pos round-trip for %d" % v)
			return
	if Sim.cursor_display_pos(99) != 3 or Sim.cursor_value_at(99) != Sim.CURSOR_NUMPOS_ALL:
		fail("cursor out-of-range clamp wrong")
		return
	print("cursor labels: four options in order ok")

## legacy behavior: stored 0/1 still mean number&position/name on the active
## player, and silence elsewhere
func _cur_legacy_active() -> void:
	var N := Sim.CURSOR_LABEL_NONE
	var U := Sim.CURSOR_LABEL_NUMBER
	if Sim.cursor_label_for(Sim.CURSOR_NUMPOS, true, false) != Sim.CURSOR_LABEL_NUMPOS:
		fail("legacy numpos active not number+position")
		return
	if Sim.cursor_label_for(Sim.CURSOR_NAME, true, false) != Sim.CURSOR_LABEL_NAME:
		fail("legacy name active not surname")
		return
	if Sim.cursor_label_for(Sim.CURSOR_NUMPOS, false, false) != N:
		fail("legacy numpos labels an inactive player")
		return
	if Sim.cursor_label_for(Sim.CURSOR_NAME, false, false) != N:
		fail("legacy name labels an inactive player")
		return
	if Sim.cursor_label_for(Sim.CURSOR_NUMPOS, false, true) != U:
		fail("legacy numpos show_names not number-only")
		return
	if Sim.cursor_label_for(Sim.CURSOR_NAME, false, true) != U:
		fail("legacy name show_names not number-only")
		return
	if not Sim.cursor_is_name(Sim.CURSOR_NAME) or Sim.cursor_is_name(Sim.CURSOR_NUMPOS) \
			or Sim.cursor_is_all(Sim.CURSOR_NAME) or Sim.cursor_is_all(Sim.CURSOR_NUMPOS):
		fail("legacy mode predicates wrong")
		return
	print("cursor legacy: active-only number/name kept ok")

## active-only vs all-player rendering across all four modes
func _cur_active_vs_all() -> void:
	var N := Sim.CURSOR_LABEL_NONE
	# the (active) modes preserve the legacy behavior exactly
	if Sim.cursor_label_for(Sim.CURSOR_NAME, true, true) != Sim.CURSOR_LABEL_NAME:
		fail("name (active) + show_names not surname")
		return
	if Sim.cursor_label_for(Sim.CURSOR_NUMPOS, true, true) != Sim.CURSOR_LABEL_NUMPOS:
		fail("number&position (active) + show_names not number+position")
		return
	# the (all) modes label every player of the team, even inactive ones
	if Sim.cursor_label_for(Sim.CURSOR_NAME_ALL, false, false) != Sim.CURSOR_LABEL_NAME:
		fail("name (all) hides an inactive player")
		return
	if Sim.cursor_label_for(Sim.CURSOR_NUMPOS_ALL, false, false) != Sim.CURSOR_LABEL_NUMPOS:
		fail("number&position (all) hides an inactive player")
		return
	if Sim.cursor_label_for(Sim.CURSOR_NAME_ALL, true, false) != Sim.CURSOR_LABEL_NAME:
		fail("name (all) active not surname")
		return
	if Sim.cursor_label_for(Sim.CURSOR_NUMPOS_ALL, true, false) != Sim.CURSOR_LABEL_NUMPOS:
		fail("number&position (all) active not number+position")
		return
	if not Sim.cursor_is_all(Sim.CURSOR_NAME_ALL) or not Sim.cursor_is_all(Sim.CURSOR_NUMPOS_ALL):
		fail("all-mode predicates wrong")
		return
	if N != Sim.CURSOR_LABEL_NONE:
		fail("cursor none constant moved")
		return
	print("cursor modes: active vs all rendering ok")

## team filtering over a live sim: the (all) side labels all its on-ice
## skaters (and only them), the (active) side only its indicated players;
## benching/redressing updates the labeled set.
func _cur_team_filter() -> void:
	var sim := _lock_live()
	if not _lock_free_moment(sim, 2400):
		fail("cursor team setup (no free user moment)")
		return
	sim.opt_cursor = [Sim.CURSOR_NAME_ALL, Sim.CURSOR_NUMPOS]
	var show := false
	var labeled := _cur_labeled(sim, show)
	for i in 12:
		var p: Entity = sim.entities[i]
		if p.line_slot < 0:
			if labeled.has(i):
				fail("cursor team labeled an off-ice player")
				return
			continue
		if i < 6:
			if not labeled.has(i) or labeled[i] != Sim.CURSOR_LABEL_NAME:
				fail("cursor team home not all-surname")
				return
		else:
			var active := i == sim.user1_slot or i == sim.user2_slot or i == sim.puck_carrier
			if active:
				if not labeled.has(i) or labeled[i] != Sim.CURSOR_LABEL_NUMPOS:
					fail("cursor team away active not number+position")
					return
			elif labeled.has(i):
				fail("cursor team away leaks onto an inactive player")
				return
	# show_names numbers the unlabeled rest without touching the (all) side
	show = true
	labeled = _cur_labeled(sim, show)
	for i in 12:
		var p: Entity = sim.entities[i]
		if p.line_slot < 0:
			continue
		if i >= 6:
			var active := i == sim.user1_slot or i == sim.user2_slot or i == sim.puck_carrier
			if not active and (not labeled.has(i) or labeled[i] != Sim.CURSOR_LABEL_NUMBER):
				fail("cursor team show_names missed an away player")
				return
		elif not labeled.has(i) or labeled[i] != Sim.CURSOR_LABEL_NAME:
			fail("cursor team show_names disturbed the home side")
			return
	# benching a skater drops him from the set, redressing brings him back
	var drop := -1
	for i in 6:
		if sim.entities[i].line_slot > 0:
			drop = i
			break
	if drop < 0:
		fail("cursor team setup (no home skater)")
		return
	sim.entities[drop].line_slot = -1
	labeled = _cur_labeled(sim, false)
	if labeled.has(drop):
		fail("cursor team kept a benched player")
		return
	sim.entities[drop].line_slot = 1
	labeled = _cur_labeled(sim, false)
	if not labeled.has(drop) or labeled[drop] != Sim.CURSOR_LABEL_NAME:
		fail("cursor team missed a redressed player")
		return
	print("cursor modes: team filtering and ice updates ok")

## the labeled set the renderer draws, over the sim's real entities (benched
## players skipped like Main._draw_numbers skips them)
func _cur_labeled(sim: Sim, show: bool) -> Dictionary:
	var out := {}
	for i in 12:
		var p: Entity = sim.entities[i]
		if p.line_slot < 0:
			continue
		var active := i == sim.user1_slot or i == sim.user2_slot or i == sim.puck_carrier
		var kind := Sim.cursor_label_for(sim.cursor_mode(p.team), active, show)
		if kind != Sim.CURSOR_LABEL_NONE:
			out[i] = kind
	return out

## the in-game menu cycles the four modes in display order with matching text
func _cur_menu_cycle() -> void:
	var sim := Sim.new()
	var m := {"sim": sim}
	if InGameMenu.setting_value(m, 0, 2) != "name (active)":
		fail("cursor menu default '%s'" % InGameMenu.setting_value(m, 0, 2))
		return
	var want := ["name (all)", "number&position (active)", "number&position (all)", "name (active)"]
	for w in want:
		InGameMenu.settings_cycle(m, 0, 2)
		if InGameMenu.setting_value(m, 0, 2) != w:
			fail("cursor menu cycle not '%s' (got '%s')" % [w, InGameMenu.setting_value(m, 0, 2)])
			return
	if sim.cursor_mode(0) != Sim.CURSOR_NAME:
		fail("cursor menu cycle did not return to name (active)")
		return
	# legacy stored values read back with their old meanings
	sim.opt_cursor = [0, 1]
	if InGameMenu.setting_value(m, 0, 2) != "number&position (active)" \
			or InGameMenu.setting_value(m, 1, 2) != "name (active)":
		fail("cursor menu legacy values misread")
		return
	print("cursor modes: menu cycle and legacy readback ok")

## eight fixed regions in order, assigned positions, name + attribute format
func _ige_layout_entries() -> void:
	var ed := _ige_fake_ed()
	if ed.title_text() != "Vancouver Canucks lines - speed":
		fail("ingame title '%s'" % ed.title_text())
		return
	# database teams carry the full name in city ("Detroit Red Wings" +
	# "Detroit"): the title must name the team once, never twice.
	var info2 := _le_fake_info()
	info2.city = "Detroit Red Wings"
	info2.name = "Detroit"
	var ed2 := InGameEdit.new(0)
	ed2.load_team(4, info2, _le_fake_lt())
	if ed2.title_text() != "Detroit Red Wings lines - speed":
		fail("ingame dup title '%s'" % ed2.title_text())
		return
	info2.city = "New York Islanders"
	info2.name = "NY Islanders"
	var ed3 := InGameEdit.new(0)
	ed3.load_team(11, info2, _le_fake_lt())
	if ed3.title_text() != "New York Islanders lines - speed":
		fail("ingame dup title '%s'" % ed3.title_text())
		return
	var sizes := []
	for c in 4:
		sizes.append(InGameEdit.column_slots(c).size())
	if sizes != [10, 10, 9, 9]:
		fail("ingame column sizes %s" % str(sizes))
		return
	var all := InGameEdit.all_slots()
	if all.size() != 38:
		fail("ingame slot count %d" % all.size())
		return
	for s in 36:
		if not all.has(s):
			fail("ingame slot %d unreachable" % s)
			return
	if all.has(36) or all.has(37):
		fail("ingame goalie slots editable")
		return
	# specified region order: F1+D1 | F2+D2 | F3+D3 | F4+extra over PP1 | PP2 | PK1 | PK2
	if InGameEdit.column_slots(0) != [0, 1, 2, 12, 13, 18, 19, 20, 21, 22] \
			or InGameEdit.column_slots(1) != [3, 4, 5, 14, 15, 23, 24, 25, 26, 27] \
			or InGameEdit.column_slots(2) != [6, 7, 8, 16, 17, 28, 29, 30, 31] \
			or InGameEdit.column_slots(3) != [9, 10, 11, 38, 39, 32, 33, 34, 35]:
		fail("ingame region order")
		return
	if InGameEdit.UPPER_TITLES != ["Forward line 1", "Forward line 2", "Forward line 3", "Forward line 4"] \
			or InGameEdit.LOWER_TITLES != ["Power play 1", "Power play 2", "Penalty kill 1", "Penalty kill 2"] \
			or InGameEdit.UPPER_SECONDS != ["Defensive pair 1", "Defensive pair 2", "Defensive pair 3", "Extra attackers"]:
		fail("ingame headings")
		return
	# current assigned positions (structural, not roster guesses) + name style
	if ed.entry_text(1) != "C A. Alpha 30":
		fail("ingame entry F1 centre '%s'" % ed.entry_text(1))
		return
	if ed.entry_text(0) != "LW B. Beta 30":
		fail("ingame entry F1 LW '%s'" % ed.entry_text(0))
		return
	if ed.entry_text(12) != "LD D. Delta 30":
		fail("ingame entry D1 '%s'" % ed.entry_text(12))
		return
	if ed.entry_text(36) != "G G. One 35":
		fail("ingame entry goalie '%s'" % ed.entry_text(36))
		return
	ed.attr = 1   # shoots: handedness mapping reused
	if ed.entry_text(1) != "C A. Alpha R" or ed.title_text() != "Vancouver Canucks lines - shoots":
		fail("ingame shoots mapping '%s'" % ed.entry_text(1))
		return
	ed.attr = 2
	if ed.cand_text(1, 5) != "C F. Phi 30":
		fail("ingame candidate text '%s'" % ed.cand_text(1, 5))
		return
	print("ingame layout: regions, positions, names, values, title ok")

## uniform upper sections (like the Exhibition editor): every column draws a
## forward-line head with its three rows, then the pair/extra head with its
## two rows; Forward line 4 holds only forwards, the columns keep their exact
## vertical extent (the extra headings take the removed blank pitch)
func _ige_uniform_sections() -> void:
	var want_heads := [
		["Forward line 1", "Defensive pair 1"],
		["Forward line 2", "Defensive pair 2"],
		["Forward line 3", "Defensive pair 3"],
		["Forward line 4", "Extra attackers"],
	]
	var want_rows := [
		[[0, 1, 2], [12, 13]],
		[[3, 4, 5], [14, 15]],
		[[6, 7, 8], [16, 17]],
		[[9, 10, 11], [38, 39]],
	]
	for c in 4:
		var items := InGameEdit.upper_items(c)
		# two heads + five rows in draw order, no gaps
		if items.size() != 7:
			fail("ingame uniform column %d has %d items" % [c, items.size()])
			return
		var heads: Array = []
		var groups: Array = [[], []]
		var gi := -1
		for it in items:
			var d: Dictionary = it
			if str(d.get("kind", "")) == "head":
				heads.append(str(d.get("text", "")))
				gi += 1
			elif str(d.get("kind", "")) == "row" and gi >= 0 and gi < 2:
				(groups[gi] as Array).append(int(d.get("slot", -1)))
			else:
				fail("ingame uniform column %d misordered" % c)
				return
		if heads != (want_heads as Array)[c]:
			fail("ingame uniform column %d heads %s" % [c, str(heads)])
			return
		if groups != (want_rows as Array)[c]:
			fail("ingame uniform column %d rows %s" % [c, str(groups)])
			return
		# the drawn rows are exactly the column slots in cursor order
		var flat: Array = []
		for g in groups:
			flat.append_array(g as Array)
		if flat != (InGameEdit.UPPER as Array)[c]:
			fail("ingame uniform column %d rows not the column slots" % c)
			return
	# Forward line 4 holds only its forwards; the pairs stay pairs
	var ed := _ige_fake_ed()
	for s in [9, 10, 11]:
		if ed.entry_text(s).left(2) != ["LW", "C ", "RW"][s - 9].left(2):
			fail("ingame uniform F4 slot %d not a forward" % s)
			return
	if ed.entry_text(12).left(2) != "LD" or ed.entry_text(13).left(2) != "RD":
		fail("ingame uniform pair slots mislabeled")
		return
	# substitution still resolves within the same groups (uniformity is
	# sections only, never roster semantics)
	ed.col = 0
	ed.row = 3   # slot 12, Defensive pair 1
	if not ed.begin_sub() or ed.sub_slot != 12:
		fail("ingame uniform pair substitution entry")
		return
	if ed.confirm_sub(4) != 12 or int(ed.lt[12]) != 4 or int(ed.lt[13]) != 3:
		fail("ingame uniform pair substitution did not swap in-group")
		return
	print("ingame uniform sections: order, mapping, substitution ok")

## substitution-mode title lines: team stacked over the live attribute, single
## team name, following attribute changes
func _ige_subtitle() -> void:
	var ed := _ige_fake_ed()
	if ed.subtitle_lines() != ["Vancouver Canucks", "speed"]:
		fail("ingame subtitle '%s'" % str(ed.subtitle_lines()))
		return
	ed.cycle_attr(1)
	if ed.subtitle_lines() != ["Vancouver Canucks", "agility"]:
		fail("ingame subtitle after cycle '%s'" % str(ed.subtitle_lines()))
		return
	ed.cycle_attr(-1)
	var info2 := _le_fake_info()
	info2.city = "Detroit Red Wings"
	info2.name = "Detroit"
	var ed2 := InGameEdit.new(0)
	ed2.load_team(4, info2, _le_fake_lt())
	if ed2.subtitle_lines() != ["Detroit Red Wings", "speed"]:
		fail("ingame dup subtitle '%s'" % str(ed2.subtitle_lines()))
		return
	print("ingame subtitle: team over live attribute ok")

## directional rules: columns wrap with sensible rows, UP/DOWN one at a time
func _ige_nav() -> void:
	var ed := _ige_fake_ed()
	if ed.cursor_slot() != 0:
		fail("ingame cursor start")
		return
	ed.move_up_down(1)
	if ed.cursor_slot() != 1:
		fail("ingame DOWN not one step")
		return
	ed.move_up_down(-1)
	if ed.cursor_slot() != 0:
		fail("ingame UP not one step")
		return
	ed.move_up_down(-1)
	if ed.cursor_slot() != 0:
		fail("ingame UP past top moved")
		return
	for i in 30:
		ed.move_up_down(1)
	if ed.cursor_slot() != 22 or ed.row != 9:
		fail("ingame DOWN past bottom moved")
		return
	ed.col = 0
	ed.row = 9
	ed.move_left_right(1)
	if ed.col != 1 or ed.row != 9:
		fail("ingame RIGHT did not keep the row")
		return
	ed.move_left_right(1)
	if ed.col != 2 or ed.row != 8:
		fail("ingame RIGHT did not clamp the row (col %d row %d)" % [ed.col, ed.row])
		return
	ed.col = 0
	ed.row = 0
	ed.move_left_right(-1)
	if ed.col != 3:
		fail("ingame LEFT did not wrap")
		return
	# headings/legend are never cursor positions: every cursor is an assignment
	for c in 4:
		for r in InGameEdit.column_slots(c).size():
			ed.col = c
			ed.row = r
			if ed.cursor_slot() < 0:
				fail("ingame dead cursor col %d row %d" % [c, r])
				return
	# navigation frozen outside normal mode
	ed.col = 0
	ed.row = 0
	ed.mode = "sub"
	ed.move_left_right(1)
	ed.move_up_down(1)
	if ed.col != 0 or ed.row != 0:
		fail("ingame nav moved in sub mode")
		return
	ed.mode = "normal"
	print("ingame nav: columns, one-step rows, clamping, wrap ok")

## attribute cycling: hidden left out, speed default; sub mode cycles only
func _ige_attr_modes() -> void:
	var ed := _ige_fake_ed()
	if ed.attr != 2 or ed.attr_label() != "speed":
		fail("ingame default attribute not speed")
		return
	ed.cycle_attr(1)
	if ed.attr != 3 or ed.title_text() != "Vancouver Canucks lines - agility":
		fail("ingame B forward did not update title")
		return
	ed.attr = 15
	ed.cycle_attr(1)
	if ed.attr != 1 or ed.attr_label() != "shoots":
		fail("ingame B did not wrap past the end")
		return
	ed.cycle_attr(-1)
	if ed.attr != 15 or ed.attr_label() != "faceoffs":
		fail("ingame B did not wrap backward past hidden")
		return
	if ed.attr == 0:
		fail("ingame attribute reached hidden")
		return
	# substitution mode: LEFT/BACKWARD + RIGHT/B cycle, cursor pinned
	ed.attr = 2
	ed.col = 0
	ed.row = 1
	if not ed.begin_sub():
		fail("ingame sub entry")
		return
	var keep_col := ed.col
	var keep_row := ed.row
	ed.cycle_attr(1)
	if ed.attr != 3 or ed.col != keep_col or ed.row != keep_row or ed.sub_slot != 1:
		fail("ingame sub attribute cycle moved the cursor")
		return
	ed.cycle_attr(-1)
	if ed.attr != 2:
		fail("ingame sub attribute cycle back")
		return
	if InGameEdit.legend_normal()[0] != "X/Esc: Use These Lines and Exit":
		fail("ingame normal legend")
		return
	var sub := InGameEdit.legend_sub()
	if sub.size() != 3 or not str(sub[2]).contains("LEFT/RIGHT/B"):
		fail("ingame sub legend %s" % str(sub))
		return
	for l in sub:
		if str(l).contains("navigation"):
			fail("ingame sub legend advertises column navigation")
			return
	print("ingame attributes: cycling, wrap, sub pinning, legends ok")

## substitution: eligibility, pinning, confirm-only-target, cancel clean
func _ige_sub() -> void:
	var ed := _ige_fake_ed()
	ed.col = 0
	ed.row = 1   # slot 1, F1 centre holding r0
	if not ed.begin_sub():
		fail("ingame sub begin")
		return
	if ed.mode != "sub" or ed.sub_slot != 1 or ed.sub_col != 0:
		fail("ingame sub target")
		return
	if ed.candidates(1) != [0, 1, 2, 5, 6]:
		fail("ingame candidates %s" % str(ed.candidates(1)))
		return
	# injured/out players are ineligible without new rules (position fit reused)
	var ed2 := _ige_fake_ed()
	ed2.load_team(7, ed2.info, _le_fake_lt(), {5: true})
	if ed2.candidates(1).has(5):
		fail("ingame injured candidate eligible")
		return
	# the target stays pinned while candidates scroll
	var n := ed.candidates(1).size()
	for i in n:
		ed.move_candidate(1, n)
		InGameEdit.follow_sub(ed, n, 2)
		if ed.sub_slot != 1 or ed.mode != "sub":
			fail("ingame target unpinned while scrolling")
			return
	if ed.move_candidate(1, n):
		fail("ingame candidate cursor past the end")
		return
	# confirmation edits the target without touching other groups: r5 (from F2)
	# accumulates at slot 1 while F2 keeps it, and displaced r0 joins the pool
	var before := ed.lt.duplicate()
	ed.sub_cursor = ed.candidates(1).find(5)
	if ed.confirm_sub(5) < 0 or int(ed.lt[1]) != 5 or int(ed.lt[3]) != 5:
		fail("ingame confirm cross-group wrong")
		return
	if int(ed.lt[0x29]) != 0:
		fail("ingame confirm did not bench the displaced occupant")
		return
	for s in 0x30:
		if s == 1 or s == 0x29:
			continue
		if ed.lt[s] != before[s]:
			fail("ingame confirm touched slot %d" % s)
			return
	if ed.mode != "normal" or ed.cursor_slot() != 1:
		fail("ingame cursor not on the edited assignment")
		return
	# cancellation changes nothing and restores the attribute
	ed.col = 0
	ed.row = 1
	before = ed.lt.duplicate()
	if not ed.begin_sub():
		fail("ingame sub re-entry")
		return
	ed.cycle_attr(1)
	ed.sub_cursor = 2
	ed.cancel_sub()
	if ed.lt != before or ed.mode != "normal" or ed.attr != 2:
		fail("ingame cancel changed state")
		return
	# invalid candidates refused without state change
	ed.begin_sub()
	if ed.confirm_sub(3) >= 0:
		fail("ingame wrong-position candidate accepted")
		return
	ed.cancel_sub()
	if ed.lt != before:
		fail("ingame refused confirm changed state")
		return
	print("ingame substitution: eligibility, pinning, confirm, cancel ok")

## line-group duplicate rules: one player per group max, accumulation across
## the five special groups, same-group swaps, pool refusal when full
func _ige_groups() -> void:
	if InGameEdit.group_of(0) != [0, 3] or InGameEdit.group_of(2) != [0, 3] \
			or InGameEdit.group_of(12) != [12, 2] or InGameEdit.group_of(15) != [14, 2] \
			or InGameEdit.group_of(18) != [18, 5] or InGameEdit.group_of(27) != [23, 5] \
			or InGameEdit.group_of(28) != [28, 4] or InGameEdit.group_of(35) != [32, 4] \
			or InGameEdit.group_of(36) != [36, 2] or InGameEdit.group_of(39) != [38, 2]:
		fail("ingame group blocks")
		return
	# build a table with r0 on PP1, PP2, PK2 and extra attackers, r2 on PK1
	var ed := _ige_fake_ed()
	for s in [18, 23, 32, 38]:
		ed.lt[s] = 0
	ed.lt[28] = 2
	for s in [19, 24, 29, 33, 39]:
		ed.lt[s] = 1
	# same-group second occurrence swaps within the group (PP1: r1 in, r0 out to pool)
	ed.col = 0
	ed.row = 5   # column 0 rows: [0,1,2,12,13,18,19,20,21,22] -> row 5 is slot 18
	if ed.cursor_slot() != 18:
		fail("ingame group cursor setup")
		return
	if not ed.begin_sub():
		fail("ingame group sub entry")
		return
	if ed.confirm_sub(1) < 0:
		fail("ingame same-group swap refused")
		return
	if int(ed.lt[18]) != 1 or int(ed.lt[19]) != 0:
		fail("ingame same-group swap wrong")
		return
	# other groups untouched by the in-group swap
	if int(ed.lt[23]) != 0 or int(ed.lt[28]) != 2 or int(ed.lt[32]) != 0 or int(ed.lt[38]) != 0:
		fail("ingame same-group swap leaked")
		return
	# cross-group add accumulates: r2 (from PK1) into PP2 keeps PK1 and benches r1
	ed.col = 1
	ed.row = 6   # column 1: [3,4,5,14,15,23,24,25,26,27] -> row 6 is slot 24
	if ed.cursor_slot() != 24 or not ed.begin_sub():
		fail("ingame cross-group entry")
		return
	var pool_before := []
	for k in 8:
		pool_before.append(int(ed.lt[0x28 + k]))
	if ed.confirm_sub(2) < 0 or int(ed.lt[24]) != 2 or int(ed.lt[28]) != 2:
		fail("ingame cross-group add wrong")
		return
	# displaced r1 benched to the pool (first empty tail slot), the rest kept
	if int(ed.lt[29]) != 1 or int(ed.lt[33]) != 1:
		fail("ingame cross-group bookkeeping")
		return
	var moved := false
	for k in 8:
		if int(ed.lt[0x28 + k]) == 1 and pool_before[k] != 1:
			moved = true
	if not moved:
		fail("ingame displaced occupant not benched")
		return
	# pool-sourced candidate swaps with the pool (legacy pool behavior kept)
	ed.lt[0x28] = 6
	ed.col = 0
	ed.row = 5
	if not ed.begin_sub():
		fail("ingame pool entry")
		return
	if ed.confirm_sub(6) < 0 or int(ed.lt[18]) != 6:
		fail("ingame pool swap refused")
		return
	if int(ed.lt[0x28]) != 1:
		fail("ingame pool swap wrong")
		return
	# full pool refuses instead of displacing another group
	for k in 8:
		ed.lt[0x28 + k] = 10 + k   # no empties left, none of them the candidate
	# r5 lives at slot 3 (F2, another group); target slot 20 (PP1) holds r2
	ed.lt[20] = 2
	ed.col = 0
	ed.row = 7   # slot 20
	if not ed.begin_sub():
		fail("ingame refuse entry")
		return
	var snap := ed.lt.duplicate()
	if ed.confirm_sub(5) >= 0:
		fail("ingame full-pool add accepted")
		return
	if ed.lt != snap or ed.mode != "sub":
		fail("ingame refused confirm changed state")
		return
	ed.cancel_sub()
	print("ingame groups: blocks, in-group swap, cross-group accumulate, pool, refuse ok")

## eligibility audit: the assignment operation itself enforces positions, so no
## path (candidates, swaps, loads, live apply) can plant a defender in a
## forward line or vice versa
func _ige_eligibility_audit() -> void:
	var ed := _ige_fake_ed()
	# defender r3 refused for every forward slot, forward r0 refused for pairs
	for s in [0, 3, 6, 9]:
		ed.col = 0
		ed.mode = "normal"
		ed.sub_slot = -1
		# place cursor on the slot via its column/row
		var placed := false
		for c in 4:
			var slots := InGameEdit.column_slots(c)
			if slots.has(s):
				ed.col = c
				ed.row = slots.find(s)
				placed = true
		if not placed or not ed.begin_sub():
			fail("ingame audit entry slot %d" % s)
			return
		if ed.confirm_sub(3) >= 0:
			fail("ingame audit planted a defender in forward slot %d" % s)
			return
		ed.cancel_sub()
	for s in [12, 14, 16]:
		for c in 4:
			var slots := InGameEdit.column_slots(c)
			if slots.has(s):
				ed.col = c
				ed.row = slots.find(s)
		if not ed.begin_sub():
			fail("ingame audit pair entry %d" % s)
			return
		if ed.confirm_sub(0) >= 0:
			fail("ingame audit planted a forward in pair slot %d" % s)
			return
		ed.cancel_sub()
	# goalies refused for skater slots and skaters for the net
	ed.col = 0
	ed.row = 1
	if not ed.begin_sub() or ed.confirm_sub(25) >= 0:
		fail("ingame audit planted a goalie at a forward slot")
		return
	ed.cancel_sub()
	# swaps preserve validity: an in-group forward swap keeps forwards only
	ed.col = 0
	ed.row = 0   # slot 0 holds r1
	if not ed.begin_sub() or ed.confirm_sub(2) < 0:
		fail("ingame audit forward swap refused")
		return
	for s in [0, 1, 2]:
		var p: Database.Player = ed.info.player(int(ed.lt[s]))
		if p == null or not p.position in ["C", "L", "R"]:
			fail("ingame audit forward line holds %s" % (p.position if p != null else "?"))
			return
	# loads and live application preserve whatever valid table they are given
	var snap := ed.lt.duplicate()
	if ed.run_option(0, PackedByteArray()) != "original":
		fail("ingame audit use-original")
		return
	for s in 0x28:
		if int(ed.lt[s]) != int(ed.original[s]):
			fail("ingame audit original mismatch at %d" % s)
			return
	ed.lt = snap.duplicate()
	var live := ed.lt.duplicate()
	for i in live.size():
		live[i] = ed.lt[i]
	for s in 0x28:
		var p2: Database.Player = ed.info.player(int(live[s]))
		if p2 != null and not ExLineEdit.slot_fits(p2.position, s):
			fail("ingame audit live table invalid at %d" % s)
			return
	print("ingame eligibility: forwards/pairs/goalies enforced, loads+apply valid ok")

## A popup: the same three options with the existing semantics
func _ige_options() -> void:
	var ed := _ige_fake_ed()
	if InGameEdit.OPTIONS != ["Use Original Lines", "Use Default Lines", "Save As Default Lines"]:
		fail("ingame options list")
		return
	if not ed.open_options() or ed.mode != "options" or ed.options != 0:
		fail("ingame options did not open on a player entry")
		return
	ed.move_options(1)
	ed.move_options(1)
	if ed.options != 2:
		fail("ingame options move/wrap")
		return
	ed.move_options(1)
	if ed.options != 0:
		fail("ingame options wrap")
		return
	ed.cancel_options()
	if ed.mode != "normal" or ed.options != -1:
		fail("ingame options cancel")
		return
	# Use Original Lines restores the snapshot
	ed.lt[1] = 5
	if ed.run_option(0, PackedByteArray()) != "original" or int(ed.lt[1]) != 0:
		fail("ingame use-original")
		return
	# Use Default Lines loads the given table; short tables refused
	var deflt := PackedByteArray()
	deflt.resize(0x30)
	deflt.fill(100)
	deflt[1] = 6
	if ed.run_option(1, deflt) != "default" or int(ed.lt[1]) != 6:
		fail("ingame use-default")
		return
	if ed.run_option(1, PackedByteArray()) != "refused":
		fail("ingame use-default of junk accepted")
		return
	# Save As Default Lines persists through the caller (spy, no disk here)
	# and leaves the original alone (Use Original Lines stays independent of
	# saved defaults, even immediately after saving a different formation)
	var saved_args := []
	var spy := func(lt: PackedByteArray) -> bool:
		saved_args.append(lt.duplicate())
		return true
	ed.lt[1] = 5
	if ed.run_option(2, PackedByteArray(), spy) != "saved" or saved_args.size() != 1 \
			or int((saved_args[0] as PackedByteArray)[1]) != 5:
		fail("ingame save-as-default did not persist the working table")
		return
	if int(ed.original[1]) != 0:
		fail("ingame save altered the original formation")
		return
	if ed.run_option(0, PackedByteArray()) != "original" or int(ed.lt[1]) != 0:
		fail("ingame use-original after save did not restore the original")
		return
	var nospy := func(_lt: PackedByteArray) -> bool:
		return false
	ed.lt[1] = 0
	if ed.run_option(2, PackedByteArray(), nospy) != "refused" or int(ed.original[1]) != 0:
		fail("ingame failed save changed state")
		return
	print("ingame options: open, move, original/default/save semantics ok")

## live-match behavior: edits reach the consumed line tables, nothing else moves
func _ige_apply_live() -> void:
	var info := _le_fake_info()
	info.city = "Vancouver"
	info.name = "Canucks"
	info.line_table = _le_fake_lt()
	var info2 := _le_fake_info()
	info2.city = "Away"
	info2.name = "Team"
	info2.line_table = _le_fake_lt()
	var sim := Sim.new()
	sim.teams[0].info = info
	sim.teams[1].info = info2
	sim.user1_team = 1
	sim.user2_team = 0
	# menu gating follows the live control state
	if not sim.is_user_team(0) or sim.is_user_team(1):
		fail("ingame live control state")
		return
	if not InGameMenu.action_enabled("goalie_home", sim.is_user_team(0), sim.is_user_team(1)) \
			or InGameMenu.action_enabled("goalie_away", sim.is_user_team(0), sim.is_user_team(1)):
		fail("ingame live gating")
		return
	# edit + apply like the X/Esc exit: copy the table into the live record
	var ed := InGameEdit.new(0)
	var oog := {}
	for r in 28:
		if sim.teams[0].entity_of[r] <= -3:
			oog[r] = true
	ed.load_team(info.index, info, Lines.line_table(sim.teams[0]), oog)
	ed.col = 0
	ed.row = 1
	if not ed.begin_sub():
		fail("ingame live sub entry")
		return
	ed.sub_cursor = ed.candidates(1).find(5)
	if ed.confirm_sub(5) < 0:
		fail("ingame live confirm")
		return
	var goals0 := sim.teams[0].goals
	var goals1 := sim.teams[1].goals
	var period := sim.period
	var clock := sim.clock_seconds
	var live := Lines.line_table(sim.teams[0])
	for i in mini(ed.lt.size(), live.size()):
		live[i] = ed.lt[i]
	if int(Lines.line_table(sim.teams[0])[1]) != 5:
		fail("ingame live lineup not consumed by the match")
		return
	if int(Lines.line_table(sim.teams[1])[1]) != 0:
		fail("ingame live edit leaked to the other team")
		return
	if sim.teams[0].goals != goals0 or sim.teams[1].goals != goals1 \
			or sim.period != period or sim.clock_seconds != clock:
		fail("ingame live apply reset unrelated match state")
		return
	print("ingame live: lineup consumed, other team and match state kept ok")

## PauseMenu wiring: CPU entries inert, edit opens/applies, goalie list, exit box
func _ige_pausemenu_flow() -> void:
	var info := _le_fake_info()
	info.line_table = _le_fake_lt()
	var info2 := _le_fake_info()
	info2.line_table = _le_fake_lt()
	var sim := Sim.new()
	sim.teams[0].info = info
	sim.teams[1].info = info2
	sim.user1_team = 1
	sim.user2_team = 0
	var pm := PauseMenu.new()
	pm.setup(sim, null, Callable())
	pm.open(false)
	pm.use_new = true
	var fired := []
	pm.chosen.connect(func(a: String) -> void: fired.append(a))
	# CPU away edit opens read-only: the roster is visible, C cannot enter
	# substitution, B may cycle attributes, and the exit writes nothing
	pm.ig.reveal("edit_away")
	pm._n_activate()
	if pm.edit == null or not pm.edit.read_only or pm.edit.team_side != 1:
		fail("ingame pausemenu did not open the CPU editor read-only")
		pm.queue_free()
		return
	var cpu_before := Lines.line_table(sim.teams[1]).duplicate()
	pm.edit.col = 0
	pm.edit.row = 1
	pm.new_input(false, false, false, false, true, false, false, false)
	if pm.edit.mode != "normal":
		fail("read-only CPU editor entered substitution")
		pm.queue_free()
		return
	pm._n_apply_edit()
	if pm.edit != null or str(Lines.line_table(sim.teams[1])) != str(cpu_before):
		fail("read-only CPU editor mutated the live table")
		pm.queue_free()
		return
	# CPU away goalie never opens the list either
	pm.ig.reveal("goalie_away")
	pm._n_activate()
	if pm.n_goalie_team >= 0:
		fail("ingame pausemenu opened the CPU goalie list")
		pm.queue_free()
		return
	# home edit opens; substitution through the UI inputs
	pm.ig.reveal("edit_home")
	pm._n_activate()
	if pm.edit == null or pm.edit.team_side != 0:
		fail("ingame pausemenu did not open the home editor")
		pm.queue_free()
		return
	pm.edit.col = 0
	pm.edit.row = 1
	pm.new_input(false, false, false, false, true, false, false, false)
	if pm.edit.mode != "sub" or pm.edit.sub_slot != 1:
		fail("ingame pausemenu C did not enter substitution")
		pm.queue_free()
		return
	# LEFT/RIGHT cycle attributes in sub mode instead of changing columns
	var keep_col := pm.edit.col
	pm.new_input(false, false, true, false, false, false, false, false)
	if pm.edit.attr != 1 or pm.edit.col != keep_col:
		fail("ingame pausemenu sub LEFT did not cycle backward")
		pm.queue_free()
		return
	pm.new_input(false, false, false, true, false, false, false, false)
	if pm.edit.attr != 2:
		fail("ingame pausemenu sub RIGHT did not cycle forward")
		pm.queue_free()
		return
	pm.edit.sub_cursor = pm.edit.candidates(1).find(5)
	pm.new_input(false, false, false, false, true, false, false, false)
	if pm.edit.mode != "normal" or int(pm.edit.lt[1]) != 5:
		fail("ingame pausemenu confirm did not substitute")
		pm.queue_free()
		return
	# A opens the options popup from a player entry
	pm.new_input(false, false, false, false, false, false, true, false)
	if pm.edit.mode != "options":
		fail("ingame pausemenu A did not open options")
		pm.queue_free()
		return
	pm.new_input(false, false, false, false, false, true, false, false)
	if pm.edit.mode != "normal":
		fail("ingame pausemenu X did not cancel options")
		pm.queue_free()
		return
	# X exits applying to the live tables only
	var g0 := sim.teams[0].goals
	pm.new_input(false, false, false, false, false, true, false, false)
	if pm.edit != null:
		fail("ingame pausemenu X did not exit the editor")
		pm.queue_free()
		return
	if int(Lines.line_table(sim.teams[0])[1]) != 5 or sim.teams[0].goals != g0 \
			or int(Lines.line_table(sim.teams[1])[1]) != 0:
		fail("ingame pausemenu exit did not apply cleanly")
		pm.queue_free()
		return
	# goalie list opens for the human team, chooses, and closes
	pm.ig.reveal("goalie_home")
	pm._n_activate()
	if pm.n_goalie_team != 0:
		fail("ingame pausemenu did not open the home goalie list")
		pm.queue_free()
		return
	pm.new_input(false, true, false, false, false, false, false, false)
	if pm.n_goalie_item != 1:
		fail("ingame pausemenu did not move in the goalie list")
		pm.queue_free()
		return
	# back to the current entry so confirming is a no-op on the live sim
	pm.new_input(true, false, false, false, false, false, false, false)
	pm.new_input(false, false, false, false, true, false, false, false)
	if pm.n_goalie_team >= 0:
		fail("ingame pausemenu did not close the goalie list")
		pm.queue_free()
		return
	# X leads from a page of the menu to the menu itself, not to the game
	pm.new_input(false, false, false, false, false, true, false, false)
	if pm.ig.page != "" or not fired.is_empty():
		fail("ingame pausemenu X did not go up a page")
	# exit box: X cancels silently, C on Yes leaves
	pm.ig.reveal("exit")
	pm._n_activate()
	if pm.ig.exit_confirm != 0:
		fail("ingame pausemenu did not open the exit box")
		pm.queue_free()
		return
	pm.new_input(false, false, false, false, false, true, false, false)
	if pm.ig.exit_confirm >= 0 or not fired.is_empty():
		fail("ingame pausemenu exit cancel fired")
		pm.queue_free()
		return
	pm._n_activate()
	pm.new_input(false, false, false, true, false, false, false, false)
	pm.new_input(false, false, false, false, true, false, false, false)
	if fired != ["exit"]:
		fail("ingame pausemenu exit confirm did not leave %s" % str(fired))
		pm.queue_free()
		return
	pm.queue_free()
	print("ingame pausemenu: gating, edit, goalie, exit flows ok")
