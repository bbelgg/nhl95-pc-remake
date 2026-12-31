extends "res://tests/TestSuite.gd"
## ControllerTests: split out of the former single-file tests/run_tests.gd.
## The runner (tests/run_tests.gd) calls the entry points in the original order.

const MenuInput := preload("res://ui/MenuInput.gd")

## Phase 2.4 Task 1: menu text renders ~20% larger than the native VFN bitmaps,
## with layout metrics following the scaled textures
func front_type_tests() -> void:
	var GF = load("res://autoload/GameFiles.gd")
	var gf: Node = GF.new()
	gf.use_data = false
	var dir := OS.get_environment("NHL_GAME_DIR")
	if dir == "" or not DirAccess.dir_exists_absolute(dir):
		dir = GF.repository_game_dir()
	if dir != "":
		gf.set_game_dir(dir, false)
	if not gf.available():
		fail("type setup (no game files)")
		gf.free()
		return
	var font: Vfn = Vfn.parse(gf.read("indus030.vfn"))
	gf.free()
	if font == null:
		fail("type setup (no indus030)")
		return
	var mv := MenuView.new(null)
	mv.font = font
	if mv.tw("Penalties: On") != int(font.text_width("Penalties: On") * MenuView.TEXT_SCALE):
		fail("scaled width does not follow TEXT_SCALE")
		return
	if mv.th() != int(font.height * MenuView.TEXT_SCALE):
		fail("scaled height does not follow TEXT_SCALE")
		return
	if MenuView.TEXT_SCALE < 1.15:
		fail("menu text scale %f below target" % MenuView.TEXT_SCALE)
		return
	var tex := mv.text_tex("Penalties: On", Color.WHITE)
	if tex.get_width() != mv.tw("Penalties: On") or tex.get_height() != mv.th():
		fail("text texture size %dx%d vs metrics %dx%d" % [tex.get_width(), tex.get_height(), mv.tw("Penalties: On"), mv.th()])
		return
	# V, W and X of the menus are their own letters (MenuFont), the game file's font stays as it is
	const MenuFont := preload("res://frontend/MenuFont.gd")
	var menu: Vfn = MenuFont.of(font)
	var ink := func(f: Vfn, c: String) -> PackedByteArray: return f.render(c, Color.WHITE).get_data()
	for pair in [["V", "U"], ["v", "u"], ["X", "H"], ["x", "h"], ["W", "U"], ["w", "u"]]:
		if ink.call(menu, pair[0]) == ink.call(font, pair[0]) or ink.call(menu, pair[0]) == ink.call(menu, pair[1]):
			fail("the menu font's %s is not a letter of its own" % pair[0])
	for c in "ABCDEFGHIJKLMNOPQRSTUYZabcdefghijklmnopqrstuyz0123456789.,:-":
		if ink.call(menu, c) != ink.call(font, c):
			fail("the menu font changed %s" % c)
	if menu.text_width("Up") != font.text_width("Up") or MenuFont.of(null) != null:
		fail("the menu font's widths changed")
	print("front type: 1.2x metrics + textures consistent")

## controller profiles: persistence round-trip, validation, player application
func front_profiles_tests() -> void:
	DirAccess.remove_absolute(PROFILES_TMP)
	var saved_actions := _save_actions()
	# missing file -> stock-captured defaults, saved at once
	var profiles := ControllerProfiles.load_all(PROFILES_TMP)
	if profiles.size() < 2 or (profiles[0] as Dictionary)["name"] != "Controller 1" \
			or (profiles[1] as Dictionary)["name"] != "Controller 2":
		fail("profile defaults wrong")
		DirAccess.remove_absolute(PROFILES_TMP)
		return
	if not FileAccess.file_exists(PROFILES_TMP):
		fail("profile defaults not persisted")
		DirAccess.remove_absolute(PROFILES_TMP)
		return
	for p in profiles:
		if str((p as Dictionary).get("name", "")) == "P1":
			fail("profile loader generated P1")
			DirAccess.remove_absolute(PROFILES_TMP)
			return
	# round-trip: rename + rebind one action, reload, compare
	(profiles[0] as Dictionary)["name"] = "Pad A"
	(((profiles[0] as Dictionary)["actions"] as Dictionary)["a"] as Dictionary)["key"] = KEY_Q
	(((profiles[0] as Dictionary)["actions"] as Dictionary)["a"] as Dictionary)["positional"] = false
	if not ControllerProfiles.save_all(profiles, PROFILES_TMP):
		fail("profile save failed")
		DirAccess.remove_absolute(PROFILES_TMP)
		return
	var back := ControllerProfiles.load_all(PROFILES_TMP)
	if ControllerProfiles.index_of(back, "Pad A") != 0 \
			or int((((back[0] as Dictionary)["actions"] as Dictionary)["a"] as Dictionary)["key"]) != KEY_Q:
		fail("profile round-trip lost data")
		DirAccess.remove_absolute(PROFILES_TMP)
		return
	# malformed file -> defaults, never a crash or an empty list
	var f := FileAccess.open(PROFILES_TMP, FileAccess.WRITE)
	f.store_string("not an ini file (((\n[profile:X]\na_key=abc\n")
	f.close()
	var healed := ControllerProfiles.load_all(PROFILES_TMP)
	if healed.size() < 2:
		fail("malformed keys.cfg gave no defaults")
		DirAccess.remove_absolute(PROFILES_TMP)
		return
	# bad names are rejected, never written
	var bad := ControllerProfiles.load_all(PROFILES_TMP)
	(bad[0] as Dictionary)["name"] = "A,B"
	if ControllerProfiles.save_all(bad, PROFILES_TMP):
		fail("comma profile name accepted")
		DirAccess.remove_absolute(PROFILES_TMP)
		return
	# activation writes exactly one player's wires: logical A (dump/hook) rides
	# wire "c", B (pass) rides "a", C (shot) rides "b", X shares the C dispatch
	var p := ControllerProfiles.default_profile("T")
	((p["actions"] as Dictionary)["a"] as Dictionary)["key"] = KEY_Q
	((p["actions"] as Dictionary)["a"] as Dictionary)["positional"] = false
	((p["actions"] as Dictionary)["b"] as Dictionary)["key"] = KEY_W
	((p["actions"] as Dictionary)["b"] as Dictionary)["positional"] = false
	((p["actions"] as Dictionary)["c"] as Dictionary)["key"] = KEY_E
	((p["actions"] as Dictionary)["c"] as Dictionary)["positional"] = false
	var before_2a: Array = InputMap.action_get_events("p2_a")
	var before_2c: Array = InputMap.action_get_events("p2_c")
	var before_menu: Array = InputMap.action_get_events("menu_a")
	var before_menu_c: Array = InputMap.action_get_events("menu_c")
	ControllerProfiles.apply_to_player(p, 0)
	if not InputMap.event_is_action(_key_event(KEY_Q), "p1_c"):
		fail("logical A did not drive the dump wire p1_c")
		return
	if not InputMap.event_is_action(_key_event(KEY_W), "p1_a"):
		fail("logical B did not drive the pass wire p1_a")
		return
	if not InputMap.event_is_action(_key_event(KEY_E), "p1_b"):
		fail("logical C did not drive the shot wire p1_b")
		return
	if InputMap.event_is_action(_key_event(KEY_Q), "p1_a"):
		fail("logical A leaked onto the pass wire p1_a")
		return
	if str(InputMap.action_get_events("p2_a")) != str(before_2a) \
			or str(InputMap.action_get_events("p2_c")) != str(before_2c) \
			or str(InputMap.action_get_events("menu_a")) != str(before_menu) \
			or str(InputMap.action_get_events("menu_c")) != str(before_menu_c):
		fail("profile activation touched the other player's or the menu actions")
		return
	ControllerProfiles.apply_to_player(p, 1)
	if not InputMap.event_is_action(_key_event(KEY_Q), "p2_c"):
		fail("profile did not drive p2_c")
		_restore_actions(saved_actions)
		return
	# gameplay bytes follow the wires: A dumps (0x40), B passes (0x10), C shoots (0x20)
	Input.action_press("p1_c")
	if Controls.read("p1") & 0x70 != 0x40:
		fail("configured A did not raise the dump bit")
		Input.action_release("p1_c")
		_restore_actions(saved_actions)
		return
	Input.action_release("p1_c")
	Input.action_press("p1_a")
	if Controls.read("p1") & 0x70 != 0x10:
		fail("configured B did not raise the pass bit")
		Input.action_release("p1_a")
		_restore_actions(saved_actions)
		return
	Input.action_release("p1_a")
	Input.action_press("p1_b")
	if Controls.read("p1") & 0x70 != 0x20:
		fail("configured C did not raise the shot bit")
		Input.action_release("p1_b")
		_restore_actions(saved_actions)
		return
	Input.action_release("p1_b")
	# a missing profile resolves to the first real one and is remembered; no P1
	# is fabricated and no profile is overwritten
	var first_name := str((ControllerProfiles.load_all()[0] as Dictionary).get("name", ""))
	Session.p1_profile = ""
	FrontMenu.apply_side_profile("No Such Profile", 0)
	if Session.p1_profile != first_name or Session.p1_profile == "P1":
		fail("missing profile did not resolve to the first saved profile (%s)" % Session.p1_profile)
		_restore_actions(saved_actions)
		DirAccess.remove_absolute(PROFILES_TMP)
		return
	# the common match-start guard applies the remembered profile to the human side
	Session.p1_team = 17
	Session.p1_device = 8
	Session.p2_team = -2
	Session.p2_device = 0x10
	Session.p1_profile = first_name
	FrontMenu.apply_session_profiles()
	if Session.p1_profile != first_name:
		fail("match-start profile guard lost the remembered profile")
		_restore_actions(saved_actions)
		DirAccess.remove_absolute(PROFILES_TMP)
		return
	# online: the controller of the player's side of the matchup, whatever was played before
	ControllerProfiles.save_all([ControllerProfiles.default_profile("One"), ControllerProfiles.default_profile("Two")])
	for t in [["Two", "CPU", "Two"], ["CPU", "Two", "Two"], ["Two", "One", "Two"], ["CPU", "CPU", "One"]]:
		Session.p1_team = -1
		Session.p1_device = 0x10
		Session.p1_profile = "One"
		FrontMenu.apply_online_controller(t[0], t[1])
		if Session.p1_profile != t[2] or Session.p1_team < 0 or Session.p1_device == 0x10 or Session.p2_device != 0x10:
			fail("online controller: %s against %s plays with %s" % [t[0], t[1], Session.p1_profile])
	_restore_actions(saved_actions)
	DirAccess.remove_absolute(PROFILES_TMP)
	print("front profiles: defaults, round-trip, validation, activation ok")

## A match start / profile change re-baselines the sampler: a direction left
## held from the menu is neutral until released; a real later hold works.
func controls_reset_tests() -> void:
	var c := Controls.new()
	for a in ["p1_up", "p1_down", "p1_left", "p1_right"]:
		Input.action_release(a)
	c.reset()
	Input.action_press("p1_right")
	var got: Array = []
	for i in 3:
		got = c.step()
	if int(got[0]) != 8:
		fail("stale right survived the match-start reset (%d)" % int(got[0]))
		Input.action_release("p1_right")
		return
	Input.action_release("p1_right")
	for i in 3:
		c.step()
	# once released, an ordinary held direction is honored again
	Input.action_press("p1_right")
	for i in 3:
		got = c.step()
	if int(got[0]) != 2:
		fail("ordinary right hold lost after the reset (%d)" % int(got[0]))
		Input.action_release("p1_right")
		return
	Input.action_release("p1_right")
	print("controls: stale direction reset, later hold honored ok")

## controller setup screen state machine (pure logic, no tree)
func front_setup_tests() -> void:
	var cs := ControlSetup.new()
	cs.profiles = [
		ControllerProfiles.default_profile("Pad A"),
		ControllerProfiles.default_profile("Pad B"),
	]
	# profile list wraps both ways
	cs.move_profile(1)
	if cs.profile_idx != 1:
		fail("setup profile down failed")
		return
	cs.move_profile(1)
	if cs.profile_idx != 0:
		fail("setup profile wrap failed")
		return
	cs.move_profile(-1)
	if cs.profile_idx != 1:
		fail("setup profile up-wrap failed")
		return
	# select enters the actions at the first row
	cs.select_profile()
	if cs.focus_col != 1 or cs.action_idx != 0:
		fail("setup select did not enter actions")
		return
	# actions wrap first<->last; the last row is the reset
	cs.move_action(-1)
	if cs.action_idx != 9 or not cs.on_reset():
		fail("setup action up-wrap failed")
		return
	cs.move_action(1)
	if cs.action_idx != 0:
		fail("setup action wrap failed")
		return
	# rebind assigns the next key, Escape cancels and is never assigned
	cs.begin_rebind()
	if cs.rebinding != ControllerProfiles.ACTIONS[0]:
		fail("setup rebind did not arm")
		return
	if cs.feed_key(KEY_ESCAPE) != "cancelled" or cs.rebinding != "":
		fail("setup rebind Esc did not cancel")
		return
	cs.begin_rebind()
	if cs.feed_key(KEY_Q) != "assigned":
		fail("setup rebind did not assign")
		return
	if int(((cs.current_profile()["actions"] as Dictionary)["north"] as Dictionary)["key"]) != KEY_Q:
		fail("setup rebind stored the wrong key")
		return
	# name entry: chars, backspace, save, duplicates gain a suffix
	cs.back_to_profiles()
	cs.begin_create()
	if not cs.entering:
		fail("setup create did not enter text mode")
		return
	for k in [65, 66, 8, MenuHub.UP]:    # (the keyboard's Up is no letter)
		if cs.type_key(k, false):
			fail("setup entry ended by %d" % k)
	if not cs.type_key(MenuHub.ENTER, false) or cs.entering:
		fail("setup entry did not end with Enter")
	if (cs.profiles[2] as Dictionary)["name"] != "A":
		fail("setup entry did not save typed text")
		return
	cs.begin_create()
	cs.type_key(MenuHub.UP, true)          # a pad's letter, taken away again
	if cs.entry_text != "A":
		fail("setup entry from a pad gave '%s'" % cs.entry_text)
	cs.type_key(MenuHub.LEFT, true)
	cs.type_key(MenuHub.ENTER, true)       # empty -> suggestion
	if (cs.profiles[3] as Dictionary)["name"] != "Controller 1":
		fail("setup empty name did not suggest, got %s" % (cs.profiles[3] as Dictionary)["name"])
		return
	# deletion arms, confirms, refuses the last usable profile
	if cs.delete_press() != "armed":
		fail("setup delete did not arm")
		return
	cs.move_profile(1)   # any other nav disarms
	if cs.delete_arm:
		fail("setup nav did not disarm delete")
		return
	# one usable profile among blanks: blanks go, the usable one stays
	cs.profiles = [ControllerProfiles.default_profile("U"),
		ControllerProfiles.default_profile("B1"), ControllerProfiles.default_profile("B2")]
	(((cs.profiles[0] as Dictionary)["actions"] as Dictionary)["north"] as Dictionary)["key"] = KEY_W
	cs.profile_idx = 2   # blank "B2"
	if cs.delete_press() != "armed" or cs.delete_press() != "deleted":
		fail("setup blank delete failed")
		return
	if cs.profiles.size() != 2:
		fail("setup delete removed the wrong profile")
		return
	cs.profile_idx = 0   # sole usable profile with others present
	if cs.delete_press() != "refused":
		fail("setup sole usable delete not refused")
		return
	if cs.notice != "Cannot delete the last usable profile":
		fail("setup refusal unexplained")
		return
	cs.profile_idx = 1   # blank "B1"
	if cs.delete_press() != "armed" or cs.delete_press() != "deleted":
		fail("setup second delete failed")
		return
	if cs.delete_press() != "refused" or cs.notice != "Cannot delete the last profile":
		fail("setup deleted the last profile")
		return
	_setup_names_and_keys()
	print("front setup: nav, entry, rebind, delete rules, names, shared keys, reset ok")

## names that cannot be used, a key another action has, the reset and the keys of a new profile
func _setup_names_and_keys() -> void:
	var cs := ControlSetup.new()
	cs.profiles = [ControllerProfiles.default_profile("One")]
	ControllerProfiles.reset_profile(cs.profiles[0])
	for t in ["A,B", "a]b", "CPU", "cpu", " Computer "]:
		cs.begin_create()
		cs.entry_text = t
		if cs.type_key(MenuHub.ENTER, false) or not cs.entering or cs.notice == "" or cs.profiles.size() != 1:
			fail("the name '%s' was taken, or refused without a word" % t)
		cs.type_key(65, false)
		if cs.notice != "":
			fail("the refusal stays while typing on")
		cs.entry_cancel()
	# names with signs of the file format come back as they were
	for t in ["a%b", "x=\"y\"", "[z"]:
		cs.begin_create()
		cs.entry_text = t
		cs.type_key(MenuHub.ENTER, false)
	if not ControllerProfiles.save_all(cs.profiles, PROFILES_TMP):
		fail("profiles with odd names were not saved")
	if ControllerProfiles.load_all(PROFILES_TMP).map(func(p): return p["name"]) != ["One", "a%b", "x=\"y\"", "[z"]:
		fail("odd names came back as %s" % [ControllerProfiles.load_all(PROFILES_TMP).map(func(p): return p["name"])])
	DirAccess.remove_absolute(PROFILES_TMP)
	# a save that fails is told
	cs.path = "user://no/such/folder/keys.cfg"
	cs.notice = ""
	if cs.save() or cs.notice != ControlSetup.SAVE_FAILED:
		fail("a failed save was not told: '%s'" % cs.notice)
	# the starter keys go to a new profile while they are free, not to a second one
	if int(cs.profiles[1]["actions"]["b"]["key"]) != 0:
		fail("a second profile got keys the first plays with")
	cs.profiles = [ControllerProfiles.default_profile("Pad")]
	cs.begin_create()
	cs.type_key(MenuHub.ENTER, false)
	var acts: Dictionary = cs.current_profile()["actions"]
	for a in ControllerProfiles.STARTER_KEYS:
		if int(acts[a]["key"]) != ControllerProfiles.STARTER_KEYS[a]:
			fail("a new profile has no key for %s" % a)
	# a key of another action: nothing changes until the answer
	cs.focus_col = 1
	cs.action_idx = ControllerProfiles.ACTIONS.find("c")
	var old_c: int = acts["c"]["key"]
	var b_key: int = acts["b"]["key"]
	cs.begin_rebind()
	if cs.feed_key(b_key) != "clash" or int(acts["c"]["key"]) != old_c or int(acts["b"]["key"]) != b_key:
		fail("a key in use was taken without asking")
	if not str(cs.clash_question()[0]).contains(ControllerProfiles.ACTION_LABELS["b"]) or cs.clash_question()[1] != "Swap":
		fail("the question does not name the other action: %s" % [cs.clash_question()])
	cs.swap()
	if int(acts["c"]["key"]) != b_key or int(acts["b"]["key"]) != old_c or not cs.clash.is_empty():
		fail("the two keys were not swapped")
	# the same key again is no clash
	cs.begin_rebind()
	if cs.feed_key(b_key) != "assigned":
		fail("a key clashed with itself")
	# another player's key is allowed but told
	ControllerProfiles.reset_profile(cs.profiles[0])
	cs.begin_rebind()
	cs.feed_key(KEY_LEFT)
	if cs.clash.is_empty():
		fail("an arrow in use was taken without asking")
	cs.swap()
	if not cs.notice.contains("Pad"):
		fail("a key two players share was not told: '%s'" % cs.notice)
	cs.reset()
	if int(acts["c"]["key"]) == KEY_LEFT and cs.current_profile()["actions"] == acts:
		fail("the reset changed nothing")
	if int(cs.current_profile()["actions"]["c"]["key"]) != ControllerProfiles.STARTER_KEYS["c"]:
		fail("the reset did not bring the first keys back")
	# a pad's profile gets the pad's buttons back
	var pad := ControllerProfiles.default_profile("P")
	pad["pad"] = _fake_pad("guid")
	ControllerProfiles.reset_profile(pad)
	for a in ControllerProfiles.PAD_PLAY:
		if int(pad["actions"][a]["joy"]) != ControllerProfiles.PAD_PLAY[a] or int(pad["actions"][a]["key"]) != 0:
			fail("the reset of a pad gave %s for %s" % [pad["actions"][a], a])
	# what the page shows for the keys that work without a binding
	if ControllerProfiles.action_text(pad, "north") != "Stick, D-pad" or ControllerProfiles.action_text(pad, "alt_esc") == "-" \
			or ControllerProfiles.action_text(ControllerProfiles.default_profile("E"), "alt_esc") != "Esc":
		fail("the stick, Start or Esc is not shown")
	for a in ControllerProfiles.ACTIONS:
		var label: String = ControllerProfiles.ACTION_LABELS[a]
		if label.length() < 5 or label.substr(1, 1) == ":" or not ControllerProfiles.ACTION_HELP.has(a):
			fail("the action %s is called '%s'" % [a, label])

## logical->wire suffixes plus a capture/apply round-trip over the wires
func front_wiremap_tests() -> void:
	var expect := {"north": "up", "south": "down", "west": "left", "east": "right",
		"a": "c", "b": "a", "c": "b", "x": "x", "alt_esc": "alt_esc"}
	for k in expect:
		if ControllerProfiles.wire_suffix(k) != expect[k]:
			fail("wire suffix for %s is %s, want %s" % [k, ControllerProfiles.wire_suffix(k), expect[k]])
			return
	var saved := _save_actions()
	var p := ControllerProfiles.default_profile("W")
	var code := KEY_F5
	var wacts: Dictionary = p["actions"]
	for a in ControllerProfiles.ACTIONS:
		(wacts[a] as Dictionary)["key"] = code
		code += 1
	ControllerProfiles.apply_to_player(p, 0)
	var back := ControllerProfiles.capture("p1", "W2")
	for a in ControllerProfiles.ACTIONS:
		var want: int = (((p["actions"] as Dictionary)[a] as Dictionary)["key"])
		var got: int = (((back["actions"] as Dictionary)[a] as Dictionary)["key"])
		if want != got:
			fail("wire round-trip lost %s: %d vs %d" % [a, got, want])
			_restore_actions(saved)
			return
	_restore_actions(saved)
	print("front wiremap: logical buttons ride the correct gameplay wires ok")

## pointer/claim helpers for the profile-owned pad tests
func _has_key(events: Array, code: int) -> bool:
	for e in events:
		if e is InputEventKey and int((e as InputEventKey).keycode) == code:
			return true
	return false

func _has_button(events: Array, button: int, device: int) -> bool:
	for e in events:
		if e is InputEventJoypadButton:
			var j := e as InputEventJoypadButton
			if j.button_index == button and j.device == device:
				return true
	return false

func _has_motion(events: Array, axis: int, device: int) -> bool:
	for e in events:
		if e is InputEventJoypadMotion:
			var m := e as InputEventJoypadMotion
			if m.axis == axis and m.device == device:
				return true
	return false

func _has_foreign_device(events: Array, device: int) -> bool:
	for e in events:
		if e is InputEventJoypadButton and (e as InputEventJoypadButton).device != device:
			return true
		if e is InputEventJoypadMotion and (e as InputEventJoypadMotion).device != device:
			return true
	return false

func _fake_pad(guid: String) -> Dictionary:
	return {"assigned": true, "guid": guid, "name": "Pad " + guid,
		"raw_name": "Raw " + guid, "vendor_id": 1, "product_id": 2}

## Stage 2: blank profiles, legacy migration, profile-owned pad identity,
## exclusive bindings, device routing, per-player reset, menu precedence and
## the alternative Esc alias.
func front_controller_owner_tests() -> void:
	var saved := _save_actions()
	DirAccess.remove_absolute(PROFILES_TMP)
	var p := ControllerProfiles.default_profile("Blank")
	if p["actions"].size() != 9 or not ControllerProfiles.pad_is_assigned(p["pad"]) == false:
		fail("blank profile is not blank")
	for a in ControllerProfiles.ACTIONS:
		var b: Dictionary = (p["actions"] as Dictionary)[a]
		if int(b["key"]) != 0 or int(b["joy"]) != -1 or bool(b["positional"]):
			fail("blank action %s is not unbound" % a)
	# nothing set up yet (no file, or one with only blank profiles): the first profile has the
	# starter keys, for the menus and the ice; anything set up is left alone
	for case in ["no file", "blank file"]:
		DirAccess.remove_absolute(PROFILES_TMP)
		if case == "blank file":
			ControllerProfiles.save_all([ControllerProfiles.default_profile("One"), ControllerProfiles.default_profile("Two")], PROFILES_TMP)
		ControllerProfiles.load_all(PROFILES_TMP)
		var first := ControllerProfiles.load_all(PROFILES_TMP)   # (as it was saved)
		var menu := ControllerProfiles.menu_events_for(first)
		var ice := ControllerProfiles.player_events(first[0], 0, -1)
		# (menu_a: the key, then the A button every pad has in the menus)
		if first.size() != 2 or menu["menu_a"].size() != 2 or menu["menu_a"][0].physical_keycode != KEY_Z \
				or menu["menu_b"][0].physical_keycode != KEY_X or ice["p1_a"][0].physical_keycode != KEY_X \
				or ice["p1_b"][0].physical_keycode != KEY_C or ice["p1_up"][0].physical_keycode != KEY_UP:
			fail("starter keys, %s: %s %s" % [case, menu, ice])
		if ControllerProfiles.has_key_bindings(first[1]):
			fail("starter keys, %s: the second profile got keys" % case)
	var padded := [ControllerProfiles.default_profile("Pad"), ControllerProfiles.default_profile("Two")]
	padded[0]["actions"]["a"]["joy"] = 0
	if ControllerProfiles.seed_starter(padded) or ControllerProfiles.has_key_bindings(padded[0]):
		fail("starter keys written over a set up pad")
	# legacy keys.cfg: old keys survive; missing alt_esc and pad metadata default
	var cfg := ConfigFile.new()
	cfg.set_value("profiles", "order", "Legacy")
	cfg.set_value("profile:Legacy", "north_key", KEY_Q)
	cfg.set_value("profile:Legacy", "north_pos", false)
	cfg.save(PROFILES_TMP)
	var old := ControllerProfiles.load_all(PROFILES_TMP)
	if old.size() != 1 or str((old[0] as Dictionary)["name"]) != "Legacy":
		fail("legacy profile did not load")
	elif int((((old[0] as Dictionary)["actions"] as Dictionary)["north"] as Dictionary)["key"]) != KEY_Q:
		fail("legacy profile lost its key")
	elif int((((old[0] as Dictionary)["actions"] as Dictionary)["alt_esc"] as Dictionary)["key"]) != 0:
		fail("legacy profile did not default alt_esc unbound")
	elif ControllerProfiles.pad_is_assigned((old[0] as Dictionary)["pad"]):
		fail("legacy profile invented a pad association")
	# capture exclusivity and Escape reservation
	var cs := ControlSetup.new()
	cs.profiles = [ControllerProfiles.default_profile("Owned")]
	cs.focus_col = 1
	cs.action_idx = 0
	cs.begin_rebind()
	if cs.feed_key(KEY_ESCAPE) != "cancelled" or cs.rebinding != "":
		fail("Escape was not reserved")
	cs.begin_rebind()
	if cs.feed_key(KEY_Q) != "assigned":
		fail("keyboard capture failed")
	var acts: Dictionary = cs.current_profile()["actions"]
	if int((acts["north"] as Dictionary)["key"]) != KEY_Q or int((acts["north"] as Dictionary)["joy"]) != -1:
		fail("keyboard capture did not clear gamepad")
	cs.begin_rebind()
	if cs.feed_joy(JOY_BUTTON_A, 3, _fake_pad("g1")) != "assigned":
		fail("gamepad capture failed")
	if int((acts["north"] as Dictionary)["key"]) != 0 or int((acts["north"] as Dictionary)["joy"]) != JOY_BUTTON_A:
		fail("gamepad capture did not clear keyboard")
	if str((cs.current_profile()["pad"] as Dictionary).get("guid", "")) != "g1":
		fail("gamepad capture did not own the pad")
	# a different physical pad refuses and leaves the capture armed
	cs.begin_rebind()
	if cs.feed_joy(JOY_BUTTON_B, 4, _fake_pad("g2")) != "other_pad" or cs.rebinding == "":
		fail("different pad was not refused safely")
	if cs.notice.find("different gamepad") < 0:
		fail("different pad refusal was not explained")
	if cs.feed_joy(JOY_BUTTON_B, 3, _fake_pad("g1")) != "assigned":
		fail("the owning pad could not finish the capture")
	# persist alt_esc + pad identity and never store a runtime device id
	(acts["alt_esc"] as Dictionary)["key"] = KEY_F9
	if not ControllerProfiles.save_all([cs.current_profile()], PROFILES_TMP):
		fail("owned profile did not save")
	var loaded := ControllerProfiles.load_all(PROFILES_TMP)
	var lp: Dictionary = loaded[0]
	if int((((lp["actions"] as Dictionary)["alt_esc"] as Dictionary)["key"])) != KEY_F9:
		fail("alt_esc did not round-trip")
	if str((lp["pad"] as Dictionary).get("guid", "")) != "g1" or (lp["pad"] as Dictionary).has("device"):
		fail("pad identity did not round-trip without a runtime id")
	# identity resolution: one match wins, identical pads stay ambiguous
	var pad_profile := ControllerProfiles.default_profile("Resolve")
	pad_profile["pad"] = _fake_pad("g1")
	if ControllerProfiles.resolve_pad_in(pad_profile, [{"device": 5, "guid": "g1"}]) != 5:
		fail("single pad identity did not resolve")
	if ControllerProfiles.resolve_pad_in(pad_profile, [{"device": 5, "guid": "g1"}, {"device": 7, "guid": "g1"}]) != -1:
		fail("identical pads were guessed by connection order")
	if ControllerProfiles.resolve_pad_in(pad_profile, [{"device": 9, "guid": "g2"}]) != -1:
		fail("unrelated pad resolved")
	if ControllerProfiles.resolve_pad_in(pad_profile, [{"device": 9, "guid": "g1"}]) != 9:
		fail("reconnected pad did not resolve to its new runtime id")
	# device-scoped player events, D-pad suppression and left-stick defaults
	var rp := ControllerProfiles.default_profile("Route")
	var ra: Dictionary = rp["actions"]
	(ra["north"] as Dictionary)["key"] = KEY_F5
	(ra["south"] as Dictionary)["key"] = KEY_F6
	(ra["west"] as Dictionary)["key"] = KEY_F7
	(ra["east"] as Dictionary)["key"] = KEY_F8
	(ra["a"] as Dictionary)["joy"] = JOY_BUTTON_DPAD_UP
	(ra["b"] as Dictionary)["joy"] = JOY_BUTTON_A
	var ev0 := ControllerProfiles.player_events(rp, 0, 3)
	var ev1 := ControllerProfiles.player_events(rp, 1, 3)
	if not _has_key(ev0["p1_up"], KEY_F5) or not _has_key(ev0["p1_down"], KEY_F6) \
			or not _has_key(ev0["p1_left"], KEY_F7) or not _has_key(ev0["p1_right"], KEY_F8):
		fail("profile keyboard bindings did not reach the player wires")
	if _has_button(ev0["p1_up"], JOY_BUTTON_DPAD_UP, 3):
		fail("claimed D-pad default was not suppressed")
	if not _has_button(ev0["p1_c"], JOY_BUTTON_DPAD_UP, 3):
		fail("claimed D-pad button did not reach its action")
	if not _has_button(ev0["p1_a"], JOY_BUTTON_A, 3):
		fail("profile gamepad button did not reach its wire")
	if not _has_motion(ev0["p1_up"], JOY_AXIS_LEFT_Y, 3) \
			or not _has_motion(ev0["p1_right"], JOY_AXIS_LEFT_X, 3):
		fail("left-stick movement was not supplied")
	if _has_foreign_device(ev0["p1_up"], 3) or not _has_key(ev1["p2_up"], KEY_F5):
		fail("player routing leaked devices or the other player")
	if not _has_button(ev0["p1_up"], JOY_BUTTON_DPAD_UP, 4) == false:
		fail("device scoping is not exact")
	var no_pad := ControllerProfiles.player_events(ControllerProfiles.default_profile("None"), 0, -1)
	for a in ControllerProfiles.ACTIONS:
		if _has_foreign_device(no_pad[ControllerProfiles.player_action(0, a)], 0):
			fail("unresolved pad still attached gamepad input")
	# only the affected player is re-baselined; a held button never creates an edge
	var c := Controls.new()
	for a in ["p1_a", "p1_b", "p2_a", "p2_b"]:
		Input.action_release(a)
	Input.action_press("p1_a")
	c.samples = [8, 8]
	c.prev_buttons = [0, 0]
	c.stale_dirs = [false, false]
	c.reset_player(0)
	if int(c.prev_buttons[0]) != 0x10 or int(c.prev_buttons[1]) != 0:
		fail("player reset touched the other player")
	var held := c.step()
	if int(held[2]) != 0:
		fail("held button created a false edge after reset")
	Input.action_release("p1_a")
	# menu master: first claims win, but Enter, Esc and the arrows always mean themselves
	var top := ControllerProfiles.default_profile("Top")
	var ta: Dictionary = top["actions"]
	(ta["north"] as Dictionary)["key"] = KEY_ENTER
	(ta["a"] as Dictionary)["key"] = KEY_ENTER
	(ta["b"] as Dictionary)["key"] = KEY_Q
	(ta["x"] as Dictionary)["joy"] = JOY_BUTTON_X
	(ta["alt_esc"] as Dictionary)["key"] = KEY_F9
	var uniq := ControllerProfiles.unique_actions(top)
	if int((uniq["north"] as Dictionary)["key"]) != KEY_ENTER \
			or int((uniq["a"] as Dictionary)["key"]) != 0:
		fail("duplicate menu key did not keep the first action")
	for k in [[MenuHub.ENTER, "confirm"], [MenuHub.UP, "north"], [MenuHub.DOWN, "south"], [MenuHub.LEFT, "west"], [MenuHub.RIGHT, "east"]]:
		if MenuInput.raw_action(top, k[0]) != k[1]:
			fail("Enter or an arrow lost its menu meaning to a binding: %s" % [k])
	if MenuInput.raw_action(ControllerProfiles.default_profile("Plain"), MenuHub.ENTER) != "confirm":
		fail("unclaimed Enter default stopped working")
	if MenuInput.raw_action(top, 113) != "b":
		fail("claimed character key did not invoke its profile action")
	if MenuInput.raw_action(ControllerProfiles.default_profile("Plain"), MenuHub.ESC) != "escape":
		fail("Escape is not the permanent back key")
	var menu_ev := ControllerProfiles.menu_events(top, 6)
	if not _has_key(menu_ev["menu_alt_esc"], KEY_F9):
		fail("alt_esc did not reach the menu transport")
	if not _has_button(menu_ev["menu_x"], JOY_BUTTON_X, 6):
		fail("menu gamepad button was not scoped to the owned device")
	if _has_button(ControllerProfiles.menu_events(top, -1)["menu_x"], JOY_BUTTON_X, 6):
		fail("unresolved menu pad still attached gamepad input")
	# gamepad menu navigation: claims suppress only the claimed D-pad direction
	var dp := ControllerProfiles.default_profile("Dpad")
	var da: Dictionary = dp["actions"]
	(da["a"] as Dictionary)["joy"] = JOY_BUTTON_DPAD_UP
	var pressed := {JOY_BUTTON_DPAD_UP: true}
	if MenuInput.direction_for(dp, pressed, Vector2.ZERO) != -1:
		fail("claimed D-pad direction was not suppressed")
	if MenuInput.direction_for(ControllerProfiles.default_profile("Free"), pressed, Vector2.ZERO) != 0:
		fail("unclaimed D-pad direction was lost")
	if MenuInput.direction_for(ControllerProfiles.default_profile("Stick"), {}, Vector2(1.0, 0.0)) != 3:
		fail("left stick did not navigate menus")
	# alternative Esc is an alias, not a gameplay wire
	var alias_ev := ControllerProfiles.player_events(top, 0, -1)
	if not _has_key(alias_ev["p1_alt_esc"], KEY_F9):
		fail("alt_esc did not reach the player pause alias")
	for a in ControllerProfiles.ACTIONS:
		if a != "alt_esc" and ControllerProfiles.player_action(0, a).ends_with("alt_esc"):
			fail("alt_esc leaked onto a gameplay wire")
	_restore_actions(saved)
	DirAccess.remove_absolute(PROFILES_TMP)
	print("front controller owner: blank/migrate/own/exclusive/route/menu/alt_esc ok")

## Menu roles are split: the first profile with keyboard bindings masters menu
## keys, the first profile owning a pad or button binding masters menu gamepad
## input. Keyboard-only and gamepad-only profiles contribute together.
func front_menu_split_tests() -> void:
	var saved := _save_actions()
	var kb := ControllerProfiles.default_profile("Keys")
	((kb["actions"] as Dictionary)["a"] as Dictionary)["key"] = KEY_F5
	var pad := ControllerProfiles.default_profile("Pad")
	pad["pad"] = _fake_pad("menu-guid")
	((pad["actions"] as Dictionary)["a"] as Dictionary)["joy"] = JOY_BUTTON_A
	((pad["actions"] as Dictionary)["x"] as Dictionary)["joy"] = JOY_BUTTON_X
	if str(ControllerProfiles.menu_keyboard_profile([kb, pad]).get("name", "")) != "Keys":
		fail("first keyboard profile was not chosen for menu keys")
	if str(ControllerProfiles.menu_gamepad_profile([kb, pad]).get("name", "")) != "Pad":
		fail("first gamepad profile was not chosen for menu gamepad input")
	if ControllerProfiles.has_gamepad_bindings(kb) or not ControllerProfiles.has_gamepad_bindings(pad):
		fail("menu gamepad role misclassified a profile")
	ControllerProfiles.apply_menu([kb, pad])
	if not InputMap.event_is_action(_key_event(KEY_F5), "menu_a"):
		fail("keyboard profile key did not reach menu_a")
	# no matching physical pad is connected here: its buttons must not be guessed
	if InputMap.event_is_action(_key_event(KEY_F5), "menu_b"):
		fail("keyboard split leaked a key into another transport action")
	var ui := Ui.new()
	ui.configure_menu([kb, pad])
	if ui.menu_keyboard_profile.get("name", "") != "Keys" or ui.menu_gamepad_profile.get("name", "") != "Pad":
		fail("Ui did not install the split menu masters")
	# gamepad events stay scoped to the pad profile's resolved device
	var pev := ControllerProfiles.menu_events(pad, 6)
	if not _has_button(pev["menu_a"], JOY_BUTTON_A, 6) or not _has_button(pev["menu_x"], JOY_BUTTON_X, 6):
		fail("gamepad split did not scope menu buttons to its device")
	var both := ControllerProfiles.menu_events_for([kb, pad])
	if not _has_key(both["menu_a"], KEY_F5):
		fail("combined menu events lost the keyboard half")
	ui.free()
	_restore_actions(saved)
	print("front menu split: keyboard and gamepad masters contribute together ok")

func _pad_press(ui: Ui, button: int, pressed := true) -> void:
	var j := InputEventJoypadButton.new()
	j.device = 15                  # (nothing is connected there, whatever pads the machine has)
	j.button_index = button
	j.pressed = pressed
	ui._input(j)

## Every pad in every menu without any setup: the fixed layout and START, Cross/Circle as Enter/Esc,
## the capture of a new binding, the repeat of a held direction, and the legends with a pad's names.
func front_pad_menu_tests() -> void:
	var saved := _save_actions()
	# -- the layout is there for all pads, whatever the profiles bind, and never on menu_c/menu_x
	var plain := ControllerProfiles.default_profile("Plain")
	var own := ControllerProfiles.default_profile("Own")
	own["pad"] = _fake_pad("own")
	for b in [["a", JOY_BUTTON_A], ["b", JOY_BUTTON_X], ["c", JOY_BUTTON_B], ["x", JOY_BUTTON_Y], ["alt_esc", JOY_BUTTON_BACK]]:
		own["actions"][b[0]]["joy"] = b[1]
	for case in [[[plain], -1], [[plain, own], 6]]:
		var ev := ControllerProfiles.pad_menu_events(case[0], case[1], false)
		if ev["menu_a"].size() != 1 or not _has_button(ev["menu_a"], JOY_BUTTON_X, -1) \
				or ev["menu_b"].size() != 1 or not _has_button(ev["menu_b"], JOY_BUTTON_Y, -1):
			fail("the menu A/B buttons are not the fixed ones of every pad: %s" % ev)
		if not ev["menu_c"].is_empty() or not ev["menu_x"].is_empty():
			fail("a pad button on menu_c/menu_x counts twice: %s" % ev)
		if not _has_button(ev["menu_alt_esc"], JOY_BUTTON_START, -1) \
				or _has_button(ev["menu_alt_esc"], JOY_BUTTON_BACK, 6) != (case[1] == 6):
			fail("START or the profile's own button is not menu_alt_esc: %s" % [ev["menu_alt_esc"]])
	# START stays out when it is somebody's playing button, and a fixed button never is alt_esc
	own["actions"]["alt_esc"]["joy"] = JOY_BUTTON_B
	if ControllerProfiles.pad_menu_events([plain, own], 6, false)["menu_alt_esc"].size() != 1:
		fail("a button of the fixed layout became menu_alt_esc too")
	own["actions"]["alt_esc"]["joy"] = JOY_BUTTON_START
	if not _has_button(ControllerProfiles.pad_menu_events([own], 6, false)["menu_alt_esc"], JOY_BUTTON_START, -1):
		fail("START as alt_esc took START away from the other pads")
	own["actions"]["x"]["joy"] = JOY_BUTTON_START
	if _has_button(ControllerProfiles.pad_menu_events([plain, own], 6, false)["menu_alt_esc"], JOY_BUTTON_START, -1):
		fail("START pauses although a profile plays with it")
	# a pad without a known mapping keeps its profile's bindings on its own device
	var raw := ControllerProfiles.pad_menu_events([own], 6, true)
	if not _has_button(raw["menu_c"], JOY_BUTTON_B, 6) or not _has_button(raw["menu_a"], JOY_BUTTON_A, 6) \
			or _has_button(raw["menu_a"], JOY_BUTTON_X, -1):
		fail("a pad without a mapping lost its own menu buttons: %s" % raw)
	ControllerProfiles.apply_menu([plain])
	var sq := ControllerProfiles._joy_button(JOY_BUTTON_X, 3)
	if not InputMap.event_is_action(sq, "menu_a") or InputMap.event_is_action(sq, "menu_b"):
		fail("a pad plugged in later does not reach menu_a")

	# -- Cross and Circle are one Enter and one Esc
	var ui := Ui.new()
	_pad_press(ui, JOY_BUTTON_A)
	_pad_press(ui, JOY_BUTTON_A, false)
	if ui.keys != [MenuHub.ENTER] or ui.events.map(func(e): return [e["type"], e["buttons"]]) != [[3, 1], [3, 2]]:
		fail("Cross is not one Enter: %s %s" % [ui.keys, ui.events])
	ui.keys.clear()
	ui.reset_events()
	_pad_press(ui, JOY_BUTTON_B)
	_pad_press(ui, JOY_BUTTON_B, false)
	if ui.keys != [MenuHub.ESC] or ui.events.map(func(e): return [e["type"], e["buttons"]]) != [[3, 4]]:
		fail("Circle is not one Esc: %s %s" % [ui.keys, ui.events])
	ui.keys.clear()
	ui.reset_events()
	for b in [JOY_BUTTON_X, JOY_BUTTON_Y, JOY_BUTTON_START, JOY_BUTTON_DPAD_UP]:
		_pad_press(ui, b)
	_pad_press(ui, JOY_BUTTON_A, false)   # (a release whose press went elsewhere, e.g. to the match)
	ui.active = false
	_pad_press(ui, JOY_BUTTON_A)
	ui.active = true
	if not ui.keys.is_empty() or not ui.events.is_empty():
		fail("a pad button other than Cross/Circle, or one outside the menus, was a key: %s %s" % [ui.keys, ui.events])

	# -- the Controllers screen: a captured button is bound and does nothing else
	var fm := FrontMenu.new(load("res://tests/suites/FrontMenuTests.gd")._ConfirmFe.new())
	var sheet := MenuSheet.new(FrontEnd.new())
	sheet.fe.ui = fm.ui
	fm.setup = ControlSetup.new()
	fm.setup.path = PROFILES_TMP
	fm.setup.focus_col = 1
	for b in [["menu_a", JOY_BUTTON_X], ["", JOY_BUTTON_A], ["", JOY_BUTTON_B], ["", JOY_BUTTON_DPAD_DOWN]]:
		fm.setup.profiles = [ControllerProfiles.default_profile("Pad")]
		_pad_press(fm.ui, JOY_BUTTON_A)
		if sheet.action(fm.ui.getkey()) != "confirm":
			fail("Cross is not confirm on the Controllers page")
		fm.setup_action("confirm")
		if fm.setup.rebinding != "north" or not fm.ui.joy_listener.is_valid():
			fail("Cross did not open the rebind, or was captured by it")
		_pad_press(fm.ui, JOY_BUTTON_A, false)
		fm.ui.reset_events()
		if b[0] != "":
			Input.action_press(b[0])
		_pad_press(fm.ui, b[1])
		if int(fm.setup.current_profile()["actions"]["north"]["joy"]) != b[1] or fm.ui.joy_listener.is_valid():
			fail("button %d was not captured" % b[1])
		sheet.begin()                 # as open_controllers does when the wait is over
		if sheet.button() != "" or not fm.ui.keys.is_empty() or not fm.ui.events.is_empty():
			fail("the captured button %d also acted on the screen" % b[1])
		if not fm.ui._pad_swallow:
			fail("the captured button %d may step the menu" % b[1])
		_pad_press(fm.ui, b[1], false)
		if not fm.ui.events.is_empty():
			fail("the release of the captured button %d acted on the screen" % b[1])
		if b[0] != "":
			Input.action_release(b[0])
			sheet.button()
	sheet.fe.free()

	# a pad's Enter and arrows mean themselves even where the keyboard profile plays with those keys
	var enter := ControllerProfiles.default_profile("Enter")
	enter["actions"]["c"]["key"] = KEY_ENTER
	fm.menu_in.profile = enter
	fm.ui.last_pad = false
	var keyboard := fm._key_action(MenuHub.ENTER)
	fm.ui.last_pad = true
	if keyboard != "confirm" or fm._key_action(MenuHub.ENTER) != "confirm":
		fail("Enter or Cross follows a binding of the keyboard profile")

	# -- a held direction: at once, after 0.40 s, then every 0.11 s; a new direction at once
	var steps := MenuInput.Steps.new()
	var at := []
	for i in 80:                   # 0.8 s
		if steps.feed(1, 0.01) == 1:
			at.append(i)
	if at.size() != 5 or at[0] != 0 or absi(at[1] - 40) > 1 or absi(at[2] - 51) > 1 or absi(at[4] - 73) > 1:
		fail("held direction stepped at %s" % [at])
	if steps.feed(3, 0.01) != 3 or steps.feed(-1, 0.01) != -1 or steps.feed(3, 0.01) != 3:
		fail("a new direction did not step at once")
	steps.hold(2)
	for i in 100:
		if steps.feed(2, 0.1) != -1:
			fail("a direction meant for something else stepped")
			break
	if steps.feed(-1, 0.1) != -1 or steps.feed(2, 0.1) != 2:
		fail("the direction did not step again after its release")

	# -- the legends
	for t in [
		["Up/Down: Scroll - C/Enter/X/Esc: Back", "Up/Down: Scroll - Cross/Circle: Back", "Up/Down: Scroll - A/B: Back"],
		["C/Enter/Esc = Return", "Cross/Circle = Return", "A/B = Return"],
		["Up/Down: Scroll - C/X/Esc: Exit", "Up/Down: Scroll - Cross/Circle: Exit", "Up/Down: Scroll - A/B: Exit"],
		["Up/Down: Select - A/Enter: Open - B: Delete", "Up/Down: Select - Cross: Open - Triangle: Delete", "Up/Down: Select - A: Open - Y: Delete"],
		["A: Previous value - B: Next value - C/Enter: Start game - Esc/X: Mode row", "Square: Previous value - Triangle: Next value - Cross: Start game - Circle: Mode row", "X: Previous value - Y: Next value - A: Start game - B: Mode row"],
		["Up/Down: Enter menu - Left/Right: Change mode - Esc: Exit", "Up/Down: Enter menu - Left/Right: Change mode - Circle: Exit", "Up/Down: Enter menu - Left/Right: Change mode - B: Exit"],
		["Enter: Start workflow - X/Esc: Back", "Cross: Start workflow - Circle: Back", "A: Start workflow - B: Back"],
		["Left/Right/A/Tab: Tab", "Left/Right/Square: Tab", "Left/Right/X: Tab"],
		["Arrows/B: Attribute", "Arrows/Triangle: Attribute", "Arrows/Y: Attribute"],
		["LEFT/RIGHT/B: Toggle player attributes", "LEFT/RIGHT/Triangle: Toggle player attributes", "LEFT/RIGHT/Y: Toggle player attributes"],
		["L/R: Sort Name - C: Team - X: Exit", "L/R: Sort Name - Cross: Team - Circle: Exit", "L/R: Sort Name - A: Team - B: Exit"],
	]:
		if MenuInput.hint(t[0], "ps") != t[1] or MenuInput.hint(t[0], "xbox") != t[2]:
			fail("legend '%s': '%s' '%s'" % [t[0], MenuInput.hint(t[0], "ps"), MenuInput.hint(t[0], "xbox")])
		if MenuInput.hint(t[0], "") != t[0]:
			fail("legend '%s' changed for a pad without names" % t[0])
	for t in ["A-Z 0-9", "Enter New League Name", "USA: Escape Entered", "Boxes ABC X"]:
		if MenuInput.hint(t, "ps") != t:
			fail("'%s' became '%s'" % [t, MenuInput.hint(t, "ps")])
	for n in [["Sony DualSense", "ps"], ["PS4 Controller", "ps"], ["Wireless Controller", "ps"],
			["Xbox Wireless Controller", "xbox"], ["Logitech F310", "xbox"], ["", "xbox"]]:
		if MenuInput.kind_of(n[0]) != n[1]:
			fail("pad '%s' has %s names" % n)

	# -- which of them the player holds
	ui.last_pad = false
	if ui.hint("Esc: Back") != "Esc: Back":
		fail("the keyboard's legend names pad buttons")
	var release := _key_event(KEY_F5)
	release.pressed = false
	var move := InputEventMouseMotion.new()
	move.position = Vector2(100, 100)
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_LEFT
	click.pressed = true
	for e in [_key_event(KEY_F5), move, click]:
		_pad_press(ui, JOY_BUTTON_X)
		ui._input(release)
		if not ui.last_pad or ui.hint("Esc: Back") != "B: Back":
			fail("a pad button did not switch the legends to the pad")
		ui._input(e)
		if ui.last_pad:
			fail("%s did not switch the legends back" % e)
	_pad_press(ui, JOY_BUTTON_X)
	ui.px = 200
	ui.py = 150
	move.position = Vector2(200.4, 149.6)
	ui._input(move)
	if not ui.last_pad:
		fail("the mouse warped by a menu counted as the player's")

	# -- a name from a pad: the letters the entry takes
	for t in [[0, 1, 1, "A"], [0x41, 1, 1, "B"], [0x62, -1, 1, "A"], [0x5a, 1, 1, "0"], [0x41, -1, 1, "9"], [0x41, -1, 0, " "],
			[0, 1, 8, "0"], [0x39, 1, 8, "0"], [0x5a, 1, 0x10, " "]]:
		if String.chr(FrontEnd.entry_turn(t[0], t[1], t[2])) != t[3]:
			fail("pad letter after %d (%d, flags %d): '%s'" % [t[0], t[1], t[2], String.chr(FrontEnd.entry_turn(t[0], t[1], t[2]))])
	ui.free()
	_restore_actions(saved)
	DirAccess.remove_absolute(PROFILES_TMP)
	print("front pad menus: layout, START, Cross/Circle, capture, repeat, legends ok")

## Phase 2.3 Task 1: A/B/C follow the configured p1_a/b/c gameplay actions
## (Controls.read), not physical letters — custom bindings (e.g. Dvorak ö/q/j)
## arrive as actions with no menu change
func front_input_tests() -> void:
	_fi_actions()
	_fi_rebinding()
	_fi_cx_rebinding()

func _fi_release_all() -> void:
	for a in ["menu_a", "menu_b", "menu_c", "menu_x", "p1_a", "p1_b", "p1_c", "p1_x"]:
		Input.action_release(a)

## menu transport edges: menu_a/b/c/x report 0/1/2/3 once, then quiet until
## re-pressed; gameplay wires never drive the menu (stale-wire isolation)
func _fi_actions() -> void:
	for a in ["menu_a", "menu_b", "menu_c"]:
		if not InputMap.has_action(a):
			fail("menu button action %s missing" % a)
			return
	_fi_release_all()
	var fm := FrontMenu.new(null)
	if fm.pressed_button() != -1:
		fail("menu button phantom press")
		return
	for tc in [["menu_a", 0], ["menu_b", 1], ["menu_c", 2]]:
		Input.action_press(tc[0])
		if fm.pressed_button() != tc[1]:
			fail("menu button %s did not report %d" % [tc[0], tc[1]])
			_fi_release_all()
			return
		if fm.pressed_button() != -1:
			fail("menu button %s repeated while held" % tc[0])
			_fi_release_all()
			return
		Input.action_release(tc[0])
		if fm.pressed_button() != -1:
			fail("menu button %s stuck after release" % tc[0])
			_fi_release_all()
			return
	Input.action_press("menu_a")
	Input.action_press("menu_b")
	if fm.pressed_button() != 0:
		fail("menu simultaneous buttons did not prefer A")
	_fi_release_all()
	# gameplay wires must not leak into menu navigation, even when held
	Input.action_press("p1_a")
	Input.action_press("p1_b")
	Input.action_press("p1_c")
	Input.action_press("p1_x")
	if fm.pressed_button() != -1:
		fail("gameplay wires drove the menu")
	_fi_release_all()
	for a in ["menu_x", "p2_x"]:
		if not InputMap.has_action(a):
			fail("menu button action %s missing" % a)
			return
	Input.action_press("menu_x")
	if fm.pressed_button() != 3:
		fail("menu X did not report back-navigation")
		Input.action_release("menu_x")
		return
	if fm.pressed_button() != -1:
		fail("menu X repeated while held")
		Input.action_release("menu_x")
		return
	Input.action_release("menu_x")
	# X rides its own gameplay wire (0x80): never the dump bit alone, and with
	# the puck control_player folds it into the C edge (see x_action_tests)
	Input.action_press("p1_x")
	if Controls.read("p1") != (8 | 0x80):
		fail("gameplay X byte wrong: %x" % Controls.read("p1"))
		Input.action_release("p1_x")
		return
	Input.action_release("p1_x")
	_fi_release_all()
	print("front input: A/B/C action edges ok")

## rebinding the menu transport keeps menu behavior identical: the menu reads
## only menu_a/b/c/x (see _fi_actions), and InputMap routes the new key to the
## same role with no menu change
func _fi_rebinding() -> void:
	var f8 := InputEventKey.new()
	f8.physical_keycode = KEY_F8
	f8.pressed = true
	if InputMap.event_is_action(f8, "menu_a"):
		fail("F8 already triggers menu A before rebinding")
		return
	var saved: Array = InputMap.action_get_events("menu_a")
	InputMap.action_erase_events("menu_a")
	InputMap.action_add_event("menu_a", f8)
	if not InputMap.event_is_action(f8, "menu_a"):
		fail("menu did not follow the rebound A key")
		InputMap.action_erase_events("menu_a")
		for e in saved:
			InputMap.action_add_event("menu_a", e)
		return
	Input.action_press("menu_a")
	var fm := FrontMenu.new(null)
	if fm.pressed_button() != 0:
		fail("menu did not report the rebound A role")
		Input.action_release("menu_a")
		InputMap.action_erase_events("menu_a")
		for e in saved:
			InputMap.action_add_event("menu_a", e)
		return
	Input.action_release("menu_a")
	InputMap.action_erase_events("menu_a")
	for e in saved:
		InputMap.action_add_event("menu_a", e)
	if InputMap.event_is_action(f8, "menu_a"):
		fail("rebinding leaked after restore")
		return
	# the binding is byte-identical to before the test
	var back: Array = InputMap.action_get_events("menu_a")
	if str(back) != str(saved):
		fail("menu test did not restore the A binding")
		return
	print("front input: rebinding changes keys, not menu code")

## Task 1: the C/X menu buttons are the configured menu_c/menu_x actions, not the
## literal C/X characters. Binding logical C/X to non-C/X physical keys routes
## those keys to the menu transport, while a literal C/X keystroke is inert
## unless it is itself the configured binding.
func _fi_cx_rebinding() -> void:
	var c_ev := InputEventKey.new()
	c_ev.physical_keycode = KEY_C
	c_ev.pressed = true
	var x_ev := InputEventKey.new()
	x_ev.physical_keycode = KEY_X
	x_ev.pressed = true
	var j_ev := InputEventKey.new()
	j_ev.physical_keycode = KEY_J
	j_ev.pressed = true
	var k_ev := InputEventKey.new()
	k_ev.physical_keycode = KEY_K
	k_ev.pressed = true
	var saved := _save_actions()
	# a stock literal C is not by itself the menu_c action until the top profile
	# (whose default binding is C) is pushed onto the menu transport
	var prof := ControllerProfiles.default_profile("Top")
	((prof["actions"] as Dictionary)["c"] as Dictionary)["key"] = KEY_J
	((prof["actions"] as Dictionary)["c"] as Dictionary)["positional"] = true
	((prof["actions"] as Dictionary)["x"] as Dictionary)["key"] = KEY_K
	((prof["actions"] as Dictionary)["x"] as Dictionary)["positional"] = true
	ControllerProfiles.apply_menu([prof])
	if not InputMap.event_is_action(j_ev, "menu_c"):
		fail("rebound C key (J) did not reach menu_c")
		_restore_actions(saved)
		return
	if InputMap.event_is_action(c_ev, "menu_c"):
		fail("literal C still fires menu_c after rebinding to J")
		_restore_actions(saved)
		return
	if not InputMap.event_is_action(k_ev, "menu_x"):
		fail("rebound X key (K) did not reach menu_x")
		_restore_actions(saved)
		return
	if InputMap.event_is_action(x_ev, "menu_x"):
		fail("literal X still fires menu_x after rebinding to K")
		_restore_actions(saved)
		return
	_restore_actions(saved)
	print("front input: C/X follow the configured bindings, literal C/X inert ok")

const BIND_VARS := ["NHL_KEY_A", "NHL_KEY_B", "NHL_KEY_C", "NHL_KEY2_A", "NHL_KEY2_B", "NHL_KEY2_C"]

const BIND_ACTIONS := ["p1_a", "p1_b", "p1_c", "p2_a", "p2_b", "p2_c"]

## snapshot/restore helper around binding tests (env values + InputMap events)
func _bind_snapshot() -> Dictionary:
	var out := {"env": {}, "events": {}}
	for i in BIND_VARS.size():
		(out["env"] as Dictionary)[BIND_VARS[i]] = OS.get_environment(BIND_VARS[i])
		(out["events"] as Dictionary)[BIND_ACTIONS[i]] = InputMap.action_get_events(BIND_ACTIONS[i])
	return out

func _bind_restore(snap: Dictionary) -> void:
	for i in BIND_VARS.size():
		OS.set_environment(BIND_VARS[i], (snap["env"] as Dictionary)[BIND_VARS[i]])
		InputMap.action_erase_events(BIND_ACTIONS[i])
		for e in (snap["events"] as Dictionary)[BIND_ACTIONS[i]]:
			InputMap.action_add_event(BIND_ACTIONS[i], e)

## shared A/B/C key bindings (Controls.apply_env_bindings): custom letters reach
## the same actions gameplay and the menu read, joypads survive, empty keeps stock
func front_bindings_tests() -> void:
	var snap := _bind_snapshot()
	# stock: physical X fires A, a joypad button is present too
	var xev := InputEventKey.new()
	xev.physical_keycode = KEY_X
	if not InputMap.event_is_action(xev, "p1_a"):
		fail("stock A binding lost")
		_bind_restore(snap)
		return
	var joy := false
	for e in InputMap.action_get_events("p1_a"):
		if e is InputEventJoypadButton:
			joy = true
	if not joy:
		fail("stock A joypad binding lost")
		_bind_restore(snap)
		return
	# custom Dvorak letters take over the actions, joypads preserved
	OS.set_environment("NHL_KEY_A", "ö")
	OS.set_environment("NHL_KEY_B", "q")
	OS.set_environment("NHL_KEY_C", "j")
	OS.set_environment("NHL_KEY2_A", "ö")
	Controls.apply_env_bindings()
	var oe := InputEventKey.new()
	oe.keycode = 246
	oe.pressed = true
	if not InputMap.event_is_action(oe, "p1_a"):
		fail("custom ö does not fire A")
		_bind_restore(snap)
		return
	if InputMap.event_is_action(xev, "p1_a"):
		fail("stock X still fires A after override")
		_bind_restore(snap)
		return
	joy = false
	for e in InputMap.action_get_events("p1_a"):
		if e is InputEventJoypadButton:
			joy = true
	if not joy:
		fail("override dropped the joypad button")
		_bind_restore(snap)
		return
	# menu and gameplay use separate transports: the ö override drives the
	# gameplay pass wire only; the menu keeps following the menu transport
	Input.action_press("p1_a")
	var fm := FrontMenu.new(null)
	if fm.pressed_button() != -1:
		fail("gameplay pass wire leaked into the menu")
		Input.action_release("p1_a")
		_bind_restore(snap)
		return
	if Controls.read("p1") & 0x10 == 0:
		fail("gameplay did not see custom-bound pass wire")
		Input.action_release("p1_a")
		_bind_restore(snap)
		return
	Input.action_release("p1_a")
	# the menu master: the top profile's logical B (pass, same ö key) on the
	# menu transport reports the B role and the gameplay pass bit alike
	var prof := ControllerProfiles.default_profile("Top")
	((prof["actions"] as Dictionary)["b"] as Dictionary)["key"] = 246
	((prof["actions"] as Dictionary)["b"] as Dictionary)["positional"] = false
	var menu_saved := {}
	for ma in ["menu_a", "menu_b", "menu_c", "menu_x"]:
		menu_saved[ma] = InputMap.action_get_events(ma)
	ControllerProfiles.apply_menu([prof])
	if not InputMap.event_is_action(oe, "menu_b"):
		fail("top profile B did not reach the menu transport")
		_restore_actions(menu_saved)
		_bind_restore(snap)
		return
	Input.action_press("menu_b")
	if fm.pressed_button() != 1:
		fail("menu did not report the B role for the top profile key")
		Input.action_release("menu_b")
		_restore_actions(menu_saved)
		_bind_restore(snap)
		return
	Input.action_release("menu_b")
	_restore_actions(menu_saved)
	# empty variables are a no-op (project.godot defaults stand)
	OS.set_environment("NHL_KEY_A", "")
	var before: Array = InputMap.action_get_events("p1_a")
	Controls.apply_env_bindings()
	if str(InputMap.action_get_events("p1_a")) != str(before):
		fail("empty override changed the bindings")
		_bind_restore(snap)
		return
	_bind_restore(snap)
	var back: Array = InputMap.action_get_events("p1_a")
	if str(back) != str((snap["events"] as Dictionary)["p1_a"]):
		fail("bindings not restored after the test")
		return
	print("front bindings: custom keys shared by menu and gameplay ok")

## a pad nobody set up gets a profile, a lone player may use any device, and a pad can type and wait
func pad_player_tests() -> void:
	var pad := func(guid: String, name: String, device: int) -> Dictionary:
		var i := _fake_pad(guid)
		i["name"] = name
		i["raw_name"] = ""
		i["device"] = device
		return i
	var one: Dictionary = pad.call("g1", "DualSense Wireless Controller", 0)
	var two: Dictionary = pad.call("g1", "DualSense Wireless Controller", 3)
	var profiles := [ControllerProfiles.default_profile("Keys")]
	ControllerProfiles.seed_starter(profiles)
	if not ControllerProfiles.adopt_pads(profiles, [one]) or ControllerProfiles.adopt_pads(profiles, [one]) \
			or profiles.size() != 2 or profiles[1]["name"] != "DualSense":
		fail("a new pad does not get exactly one profile: %s" % [profiles.map(func(p): return p["name"])])
	var ev := ControllerProfiles.player_events(profiles[1], 0, 0)
	for wire in [["p1_a", JOY_BUTTON_A], ["p1_b", JOY_BUTTON_B], ["p1_c", JOY_BUTTON_X], ["p1_x", JOY_BUTTON_Y],
			["p1_up", JOY_BUTTON_DPAD_UP]]:
		if not _has_button(ev[wire[0]], wire[1], 0):
			fail("a new pad does not play %s: %s" % [wire[0], ev[wire[0]]])
	# two of one model: a profile and a device each
	ControllerProfiles.adopt_pads(profiles, [one, two])
	if profiles.size() != 3 or profiles[2]["name"] != "DualSense 2" \
			or ControllerProfiles.pad_devices(profiles, [one, two]) != {1: 0, 2: 3}:
		fail("two pads of one model share a profile: %s" % ControllerProfiles.pad_devices(profiles, [one, two]))
	for n in [["Wireless Controller", "Gamepad"], ["Xbox, One Controller", "Xbox One"], ["CPU", "Gamepad"]]:
		if ControllerProfiles.pad_label({"name": n[0]}, []) != n[1]:
			fail("the pad %s is called %s" % [n[0], ControllerProfiles.pad_label({"name": n[0]}, [])])
	if not ControllerProfiles.save_all(profiles, PROFILES_TMP) \
			or ControllerProfiles.pad_devices(ControllerProfiles.load_all(PROFILES_TMP), [one, two]) != {1: 0, 2: 3}:
		fail("the new pads' profiles are not kept")
	DirAccess.remove_absolute(PROFILES_TMP)

	# in a browser every pad has the same id: the model is in the browser's own text
	for n in [["DualSense Wireless Controller (STANDARD GAMEPAD Vendor: 054c Product: 0ce6)", "DualSense Wireless Controller"],
			["054c-0ce6-DualSense Wireless Controller", "DualSense Wireless Controller"],
			["DualSense Wireless Controller Extended Gamepad", "DualSense Wireless Controller"],
			["Xbox 360 Controller (XInput STANDARD GAMEPAD)", "Xbox 360 Controller"], ["", ""]]:
		if ControllerProfiles.web_pad_name(n[0]) != n[1]:
			fail("the browser's pad %s is called %s" % [n[0], ControllerProfiles.web_pad_name(n[0])])
	var web := ControllerProfiles.WEB_GUID
	var ps: Dictionary = pad.call(web, "DualSense Wireless Controller", 0)
	var xb: Dictionary = pad.call(web, "Xbox 360 Controller", 1)
	var old := []
	ControllerProfiles.adopt_pads(old, [pad.call(web, ControllerProfiles.WEB_NAME, 0)])
	if old[0]["name"] != "Standard Mapping" or not ControllerProfiles.refresh_names(old, [ps]) \
			or old[0]["name"] != "DualSense" or old[0]["pad"]["name"] != ps["name"] or ControllerProfiles.refresh_names(old, [ps]):
		fail("a pad saved without its model does not get it: %s" % [old[0]["name"]])
	if not ControllerProfiles.adopt_pads(old, [xb, ps]) or old[1]["name"] != "Xbox 360" \
			or ControllerProfiles.pad_devices(old, [xb, ps]) != {0: 0, 1: 1}:
		fail("two models in a browser are taken for one: %s" % ControllerProfiles.pad_devices(old, [xb, ps]))

	# alone: the keyboard player may take a pad, the pad player the keyboard, nobody gets a thing twice
	var spare := ControllerProfiles.spare_events(profiles, 0, 0, {1: 0})
	if not _has_button(spare["p1_a"], JOY_BUTTON_A, 0) or spare["p1_a"].any(func(e): return e is InputEventKey):
		fail("a lone keyboard player cannot use the pad: %s" % spare)
	spare = ControllerProfiles.spare_events(profiles, 1, 1, {1: 0, 2: 3})
	if _has_button(spare["p2_a"], JOY_BUTTON_A, 0) or not _has_button(spare["p2_a"], JOY_BUTTON_A, 3) \
			or spare["p2_a"].filter(func(e): return e is InputEventKey).size() != 1:
		fail("a lone pad player cannot use the keyboard and the other pad: %s" % spare)

	# only pads have been set up and theirs is not here: the starter keys play until it comes
	var pads_only := [profiles[1], profiles[2]]
	spare = ControllerProfiles.spare_events(pads_only, 0, 0, {})
	if spare["p1_up"].size() != 1 or spare["p1_up"][0].physical_keycode != KEY_UP \
			or spare["p1_a"].size() != 1 or spare["p1_a"][0].physical_keycode != KEY_X:
		fail("a player whose pad is away has no keyboard: %s" % spare)
	for c in [[pads_only, [0, 1], {}, 0], [pads_only, [0, 1], {0: 0}, 1], [pads_only, [0, 1], {0: 0, 1: 3}, -1],
			[profiles, [0, 1], {}, -1], [profiles, [1, 0], {}, -1]]:
		if ControllerProfiles.stranded_player(c[0], c[1], c[2]) != c[3]:
			fail("two players, pads here %s: the keyboard goes to %d" % [c[2], ControllerProfiles.stranded_player(c[0], c[1], c[2])])

	# the second of two players whose controllers are not known: a pad here, a pad, keys, nobody
	for c in [["Keys", {2: 3}, "DualSense 2"], ["Keys", {}, "DualSense"], ["DualSense", {}, "DualSense 2"]]:
		if ControllerProfiles.other_profile(profiles, c[0], c[1]) != c[2]:
			fail("the player against %s has %s" % [c[0], ControllerProfiles.other_profile(profiles, c[0], c[1])])
	if ControllerProfiles.other_profile([profiles[0], ControllerProfiles.default_profile("Blank")], "Keys", {}) != "":
		fail("a player gets a profile without a key or a pad")

	# typing with the direction keys
	var text := ""
	for k in [MenuHub.UP, MenuHub.UP, MenuHub.RIGHT, MenuHub.DOWN, MenuHub.RIGHT, MenuHub.UP]:
		text = MenuInput.pad_text(text, k, 3)
	if text != "B'B" or MenuInput.pad_text(text, MenuHub.RIGHT, 3) != text or MenuInput.pad_text("Te", MenuHub.UP, 9) != "Tf" \
			or MenuInput.pad_text("Te ", MenuHub.RIGHT, 9) != "Te A" or MenuInput.pad_text("Te", MenuHub.LEFT, 9) != "T" \
			or MenuInput.pad_text("9", MenuHub.UP, 2, MenuInput.DIGITS) != "0" or MenuInput.pad_text("", MenuHub.LEFT, 9) != "":
		fail("typing with a pad gives %s" % text)

	# a rebind gives up by itself and changes nothing
	var cs := ControlSetup.new()
	cs.profiles = profiles
	cs.profile_idx = 1
	cs.focus_col = 1
	cs.action_idx = 4
	cs.begin_rebind()
	if cs.rebind_tick(ControlSetup.REBIND_SECONDS - 1.0) or cs.rebinding != "a" or not cs.rebind_tick(1.5) \
			or cs.rebinding != "" or profiles[1]["actions"]["a"]["joy"] != JOY_BUTTON_X or cs.rebind_tick(9.0):
		fail("a rebind does not give up after its seconds")
	if ControllerProfiles.binding_text(profiles[1]["actions"]["b"], "ps") != "Cross" \
			or ControllerProfiles.binding_text({"joy": 10}, "xbox") != "RB" or ControllerProfiles.binding_text({"joy": 3}) != "Joy 3":
		fail("a pad button has the wrong name")
	print("a pad nobody set up plays, types and waits ok")

## after a restart only the number of players is known: two never get the same controller, neither on
## the matchup nor in a saved game
func pad_restart_tests() -> void:
	var kept := FileAccess.get_file_as_bytes(ControllerProfiles.PATH)
	var was := [Session.save_block(), Session.p1_profile, Session.p2_profile]
	var binds := _bind_snapshot()
	var profiles := [ControllerProfiles.default_profile("Keys")]
	ControllerProfiles.seed_starter(profiles)
	var pad := ControllerProfiles.default_profile("Pad")
	pad["pad"] = _fake_pad("g9")
	profiles.append(pad)
	ControllerProfiles.save_all(profiles)
	Session.home_team = 3
	Session.away_team = 4
	Session.p1_team = 3
	Session.p1_side = 0
	Session.p1_device = 8
	Session.p2_team = 4
	Session.p2_side = 1
	Session.p2_device = 8
	var fm := FrontMenu.new()
	fm.profiles_cache = ["Keys", "Pad"]
	if [fm._side_profile(true), fm._side_profile(false)] != ["Keys", "Pad"]:
		fail("two players after a restart: %s, %s" % [fm._side_profile(true), fm._side_profile(false)])
	Session.p1_profile = ""
	Session.p2_profile = ""
	FrontMenu.apply_session_profiles()
	if [Session.p1_profile, Session.p2_profile] != ["Keys", "Pad"]:
		fail("two players of a saved game: %s, %s" % [Session.p1_profile, Session.p2_profile])
	ControllerProfiles.save_all([profiles[0]])
	if [fm._side_profile(true), fm._side_profile(false)] != ["Keys", "CPU"]:
		fail("one controller plays both sides")
	Session.apply_block(was[0])
	Session.p1_profile = was[1]
	Session.p2_profile = was[2]
	_bind_restore(binds)
	if kept.is_empty():
		DirAccess.remove_absolute(ControllerProfiles.PATH)
	else:
		FileAccess.open(ControllerProfiles.PATH, FileAccess.WRITE).store_buffer(kept)
	print("two players keep a controller each after a restart ok")
