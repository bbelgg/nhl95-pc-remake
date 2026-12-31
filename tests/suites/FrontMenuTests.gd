extends "res://tests/TestSuite.gd"
## FrontMenuTests: split out of the former single-file tests/run_tests.gd.
## The runner (tests/run_tests.gd) calls the entry points in the original order.

## Full-screen keyboard-first menu controller (frontend/MenuHub.gd): pure
## navigation model tests (no tree or assets needed) plus prototype wiring
## checks (menu structure, dispatch-callback resolution, league gating).
func menu_hub_tests() -> void:
	_menu_nav_basic()
	_menu_nav_wrap_skip()
	_menu_activate()
	_menu_stack()
	_menu_empty()
	_menu_wiring()

## a menu with a disabled first entry and a disabled middle entry
func _menu_test_page() -> MenuHub.Menu:
	return MenuHub.Menu.new("Test", [
		MenuHub.Entry.new("Nope", "", false),
		MenuHub.Entry.new("First", "cb_first"),
		MenuHub.Entry.new("Gone", "", false),
		MenuHub.Entry.new("Second", "cb_second"),
	])

## 1: initial selection is the first enabled entry
func _menu_nav_basic() -> void:
	var hub := MenuHub.new(null)
	hub.open(_menu_test_page())
	if hub.current_index() != 1:
		fail("hub initial selection %d, want 1" % hub.current_index())
		return
	hub.move(1)
	if hub.current_index() != 3:
		fail("hub down %d, want 3" % hub.current_index())
		return
	hub.move(-1)
	if hub.current_index() != 1:
		fail("hub up %d, want 1" % hub.current_index())
		return
	print("menu nav: initial + up/down ok")

## 2: wrapping both directions, skipping disabled entries
func _menu_nav_wrap_skip() -> void:
	var hub := MenuHub.new(null)
	hub.open(_menu_test_page())
	hub.move(1)   # 1 -> 3
	hub.move(1)   # 3 -> wrap -> 1
	if hub.current_index() != 1:
		fail("hub wrap down %d, want 1" % hub.current_index())
		return
	hub.move(-1)   # 1 -> wrap -> 3
	if hub.current_index() != 3:
		fail("hub wrap up %d, want 3" % hub.current_index())
		return
	hub.move(-1)   # 3 -> 1 (skips 2)
	if hub.current_index() != 1:
		fail("hub skip up %d, want 1" % hub.current_index())
		return
	print("menu nav: wrap + skip ok")

## 3+4: activating the selection; disabled and missing rows refuse
func _menu_activate() -> void:
	var hub := MenuHub.new(null)
	hub.open(_menu_test_page())
	var e := hub.activate()
	if e == null or e.cb != "cb_first":
		fail("hub activate did not return First")
		return
	if not hub.select(3) or hub.activate().cb != "cb_second":
		fail("hub select/activate Second failed")
		return
	if hub.select(0) or hub.select(2) or hub.select(9) or hub.select(-1):
		fail("hub selected a disabled/missing row")
		return
	if hub.activate() == null or hub.activate().cb != "cb_second":
		fail("hub refused-entry select moved the selection")
		return
	var solo := MenuHub.new(null)
	solo.open(MenuHub.Menu.new("Solo", [MenuHub.Entry.new("Off", "", false)]))
	if solo.current_index() != -1 or solo.activate() != null:
		fail("hub all-disabled page still activates")
		return
	solo.move(1)
	solo.move(-1)
	if solo.current_index() != -1 or solo.activate() != null:
		fail("hub all-disabled page moved")
		return
	print("menu activate: enabled fires, disabled refuses")

## 5+6: submenu push keeps the parent; back restores it; root back refuses
func _menu_stack() -> void:
	var hub := MenuHub.new(null)
	var sub := MenuHub.Menu.new("Sub", [MenuHub.Entry.new("Leaf", "cb_leaf")])
	var root := MenuHub.Menu.new("Root", [
		MenuHub.Entry.new("Branch", "", true, sub),
		MenuHub.Entry.new("Top", "cb_top"),
	])
	hub.open(root)
	if hub.back():
		fail("hub back at root left")
		return
	hub.move(1)   # select Top
	hub.open(sub)   # enter Branch (model-level push)
	if hub.depth() != 2 or hub.current_menu() != sub or hub.current_index() != 0:
		fail("hub submenu did not open cleanly")
		return
	if not hub.back() or hub.depth() != 1 or hub.current_menu() != root:
		fail("hub back did not return to the parent")
		return
	if hub.current_index() != 1:
		fail("hub back lost the parent selection (%d)" % hub.current_index())
		return
	print("menu stack: push/pop keeps the parent")

## 7: empty menus never crash and never activate
func _menu_empty() -> void:
	var hub := MenuHub.new(null)
	hub.open(MenuHub.Menu.new("Empty"))
	if hub.current_menu() == null or hub.current_index() != -1:
		fail("hub empty page state wrong")
		return
	hub.move(1)
	hub.move(-1)
	if hub.activate() != null or hub.current_entry() != null:
		fail("hub empty page activated something")
		return
	if hub.back():
		fail("hub back left an empty root")
		return
	print("menu empty: safe")

## Sports Central wiring: structure, real dispatch callbacks, league gating
func _menu_wiring() -> void:
	var root := MenuHub.sports_central()
	var want := ["Play", "League", "Teams & Players", "Statistics", "Settings", "Exit"]
	if root.entries.size() != want.size():
		fail("hub root has %d entries, want %d" % [root.entries.size(), want.size()])
		return
	for i in want.size():
		if (root.entries[i] as MenuHub.Entry).text != want[i]:
			fail("hub root entry %d is '%s'" % [i, (root.entries[i] as MenuHub.Entry).text])
			return
	# every enabled leaf callback is defined on a FrontEnd.dispatch target.
	# (Text-level check: frontend scripts reference autoload singletons, so they
	# cannot be compiled in --script test mode; dispatch calls target.call(cb)
	# by name, which this mirrors.)
	var cbs := {"menu_exit": "res://frontend/FrontEnd.gd",
		"exhibition_mode": "res://frontend/GameScreens.gd",
		"league_select_screen": "res://frontend/LeagueScreens.gd",
		"new_league_mode": "res://frontend/LeagueScreens.gd",
		"league_calendar_screen": "res://frontend/LeagueScreens.gd",
		"hub_stats": "res://frontend/StatsScreens.gd",
		"menu_exhibition_settings": "res://frontend/SettingsScreens.gd"}
	for cb in cbs:
		if not _menu_cb_defined(cbs[cb], cb):
			fail("hub callback %s missing in %s" % [cb, cbs[cb]])
			return
	var found := {}
	_menu_collect_cbs(root, found)
	for cb in cbs:
		if not found.has(cb):
			fail("hub never wires %s" % cb)
			return
	# Next League Game follows the open league, like the old bar's gating
	var keep_league = Session.league
	Session.league = null
	var off := MenuHub.league_menu()
	Session.league = RefCounted.new()
	var on := MenuHub.league_menu()
	Session.league = keep_league
	if (off.entries[2] as MenuHub.Entry).enabled:
		fail("hub Next League Game enabled with no league")
		return
	if not (on.entries[2] as MenuHub.Entry).enabled:
		fail("hub Next League Game disabled with a league open")
		return
	print("menu wiring: structure, %d callbacks, league gating ok" % cbs.size())

## fake FrontEnd audio/saving surface for the immediate-toggle tests
class FakeFrontAudio extends RefCounted:
	var calls: Array = []
	var loop_playing_r := false
	var loop_name := ""
	var desk_toggle := false
	var ui = null
	func save_game_set() -> void:
		calls.append("save")
	func loop_playing() -> bool:
		return loop_playing_r
	func play_loop(n: String, _v: int = 0x4c) -> void:
		calls.append("play:" + n)
	func stop_loop() -> void:
		calls.append("stop")

## the columns' Set rows, the New League kind, immediate music/sound toggles and
## input across a workflow (model behavior, run without a tree)
func front_nav_tests() -> void:
	_fn_exhibition_set_row()
	_fn_league_set_row()
	_fn_audio()
	_fn_settle()
	_fn_legacy_gate()
	_fn_env_defaults_gate()

## team columns show Set (not Season/League): Set offers Original and the imported EVO set
func _fn_exhibition_set_row() -> void:
	var fm := _fn_ex_harness()
	for c in [1, 2]:
		var hub: MenuHub = fm.cols[c]
		var labels := PackedStringArray()
		for e in hub.current_menu().entries:
			labels.append((e as MenuHub.Entry).text)
		if labels.has("League") or labels.has("Season"):
			fail("team col %d still shows %s" % [c, str(labels)])
			return
		var at := labels.find("Set")
		if at != 0 or labels.find("Team") != 1:
			fail("team col %d rows start %s" % [c, str(labels)])
			return
		var se: MenuHub.Entry = hub.current_menu().entries[at]
		if se.values != RosterSets.installed_names():
			fail("Set options %s" % str(se.values))
			return
	print("front nav: exhibition Set/Team rows first, League row gone")

## a FrontEnd without a tree: what a workflow's hand-over needs of it
class _ConfirmWin:
	var content_scale_size := Vector2i()

class _ConfirmFe extends RefCounted:
	var ui := Ui.new()
	var fonts := {}
	func get_window() -> _ConfirmWin:
		return _ConfirmWin.new()

## New League Set toggle: Custom <-> NHL 94-95 Original, kept in Session.
## The EVO roster is a Custom-team source, never a separate setup set.
func _fn_league_set_row() -> void:
	var keep := Session.league_set
	if Session.LEAGUE_SETS != ["Custom", "NHL 94-95 Original"]:
		fail("league setup sets %s" % str(Session.LEAGUE_SETS))
		return
	Session.league_set = 0
	var fm := _fn_ex_harness()
	fm.locker = LockerRoom.new(fm)
	fm.locker.page = "season"
	fm.locker.sel = 1
	for want in ["Custom", "NHL 94-95 Original", "Custom"]:
		if fm.locker.current()["act"] != "new_league" or fm.locker.current()["value"] != want:
			fail("New League shows %s, not %s" % [fm.locker.current()["value"], want])
		fm.locker._change(1)
	if Session.league_set != RosterSets.LEAGUE_ORIGINAL:
		fail("RIGHT on Custom did not set the original league")
	fm.locker._change(-1)
	if Session.league_set != RosterSets.LEAGUE_CUSTOM:
		fail("LEFT did not go back to Custom")
	# leaving the page and coming back keeps the chosen set
	Session.league_set = RosterSets.LEAGUE_ORIGINAL
	fm.locker.go("hub")
	fm.locker.back()
	if fm.locker.current()["value"] != "NHL 94-95 Original" or Session.league_set != RosterSets.LEAGUE_ORIGINAL:
		fail("New League Set lost on navigation")
	Session.league_set = keep
	print("front nav: league Set toggle ok")

## 10: music applies at once via the legacy Accept mirror; sfx writes through
func _fn_audio() -> void:
	if not FrontMenu.needs_audio_apply(13) or FrontMenu.needs_audio_apply(14) \
			or FrontMenu.needs_audio_apply(1) or FrontMenu.needs_audio_apply(0):
		fail("audio row mapping wrong")
		return
	var keep_flags := Session.option_flags
	var keep_dev := Session.sound_device
	var keep_en := Session.sound_enabled
	var keep_file := FileAccess.get_file_as_bytes("user://GAME.SET")
	Session.sound_device = 2
	Session.sound_enabled = true
	var fake := FakeFrontAudio.new()
	var fm := FrontMenu.new(fake)
	fm.ex = {"teams": [[0, "A"], [1, "B"]],
		"home": {"controller": "CPU", "goalie": 0, "bc": 0, "team_pos": 0},
		"away": {"controller": "CPU", "goalie": 0, "bc": 0, "team_pos": 1}}
	fm.rebuild_columns()
	fm.active_col = 0
	var hub: MenuHub = fm.cols[0]
	hub.select(13)   # Music row
	Session.option_flags = keep_flags | 0x40
	fake.loop_playing_r = true
	fake.calls.clear()
	fm.cycle_row(1)   # music off: bit clears and the loop stops at once
	if Session.option_flags & 0x40 or fake.calls != ["save", "stop"]:
		fail("music off did not stop at once %s" % str(fake.calls))
		Session.option_flags = keep_flags
		return
	# Off -> On with a cleared loop name (what stop_loop leaves): the desk tune
	# restarts by resolved name instead of staying silent
	fake.loop_playing_r = false
	fake.loop_name = ""
	fake.desk_toggle = true
	fake.calls.clear()
	fm.cycle_row(1)   # music on: bit sets and tonights restarts at once
	if not Session.option_flags & 0x40 or fake.calls != ["save", "play:tonights"]:
		fail("music on did not restart at once %s" % str(fake.calls))
		Session.option_flags = keep_flags
		return
	# On -> Off -> On again: no overlap, exact call sequence each time
	fm.cycle_row(1)
	fake.calls.clear()
	fm.cycle_row(1)
	if not Session.option_flags & 0x40 or fake.calls != ["save", "play:tonights"]:
		fail("music second on did not restart %s" % str(fake.calls))
		Session.option_flags = keep_flags
		return
	fake.loop_playing_r = false
	fake.calls.clear()
	hub.select(14)   # Sound row: no menu-time channel, write-through only
	fm.cycle_row(1)
	if fake.calls != ["save"]:
		fail("sound toggle touched audio %s" % str(fake.calls))
		Session.option_flags = keep_flags
		return
	Session.option_flags = keep_flags
	Session.sound_device = keep_dev
	Session.sound_enabled = keep_en
	if keep_file.is_empty():
		if FileAccess.file_exists("user://GAME.SET"):
			DirAccess.remove_absolute("user://GAME.SET")
	else:
		var f := FileAccess.open("user://GAME.SET", FileAccess.WRITE)
		if f != null:
			f.store_buffer(keep_file)
	print("front nav: immediate audio toggles ok")

## stale input never crosses into a workflow or back out of it: the queues drain
func _fn_settle() -> void:
	var fm := FrontMenu.new(_ConfirmFe.new())
	fm.view = SyncCounterView.new()
	for settle in [fm.settle_input, fm.settle_before_workflow]:
		fm.ui.push(3, 1)
		fm.ui.push(3, 2)
		fm.ui.push_key(0xd)
		fm.ui.pad_start = true
		settle.call()
		if not fm.ui.events.is_empty() or not fm.ui.keys.is_empty() or fm.ui.pad_start:
			fail("%s did not drain input" % settle.get_method())
	fm.ui.free()
	print("front nav: settle drains input ok")

## 11: the legacy path is still branched (runtime behavior pinned visually)
func _fn_legacy_gate() -> void:
	if not _menu_cb_defined("res://frontend/FrontEnd.gd", "frontend_main_menu"):
		fail("legacy entry point missing")
		return
	var f := _frontend_source()
	var text := f.get_as_text() if f != null else ""
	if not text.contains("NHL_OLD_MENU") or not text.contains("ui.run_menu"):
		fail("legacy menu fallback branch missing")
		return
	print("front nav: legacy gate intact")

## 12: the launch-default contract for the intro and the menu (source-level).
## The default launch (`godot --path .`, no flags) must skip the intro and use
## the new menu; NHL_SHOW_INTRO=1 / NHL_OLD_MENU=1 are the explicit opt-ins.
## Checked against the source text because a headless SceneTree script cannot
## exercise the live FrontEnd.run() / frontend_main_menu() branches, and the
## env reads themselves are the whole contract.
func _fn_env_defaults_gate() -> void:
	var intro := _read_source("res://frontend/IntroScreens.gd")
	var fe := _read_source("res://frontend/FrontEnd.gd")
	var pause := _read_source("res://view/PauseMenu.gd")
	var league := _read_source("res://frontend/LeagueScreens.gd")
	if intro == "" or fe == "" or pause == "" or league == "":
		fail("env defaults gate: source unreadable")
		return
	# intro: opt-in only, default skipped (the intro_wanted body's only other
	# branch is the NHL_UI_SCRIPT scripted-screenshot path, gated on NHL_INTRO)
	if not intro.contains('return OS.get_environment("NHL_SHOW_INTRO") == "1"'):
		fail("intro is not a NHL_SHOW_INTRO=1 opt-in (default skipped)")
		return
	if not intro.contains('OS.has_environment("NHL_UI_SCRIPT")') \
			or not intro.contains('OS.get_environment("NHL_INTRO") == "1"'):
		fail("NHL_UI_SCRIPT intro special case missing")
		return
	if intro.contains("NHL_NO_INTRO"):
		fail("stale NHL_NO_INTRO reference in IntroScreens.gd")
		return
	# menu: every read site uses NHL_OLD_MENU, and the new menu is the default
	# (legacy taken only when the flag is exactly "1")
	for site in [["FrontEnd.gd", fe], ["PauseMenu.gd", pause], ["LeagueScreens.gd", league]]:
		if not site[1].contains('OS.get_environment("NHL_OLD_MENU")'):
			fail("%s: no NHL_OLD_MENU read" % site[0])
			return
		if site[1].contains("NHL_NEW_MENU") or site[1].contains("NHL_NO_INTRO"):
			fail("%s: stale intro/menu flag reference" % site[0])
			return
	if not fe.contains('OS.get_environment("NHL_OLD_MENU") != "1"'):
		fail("FrontEnd.gd: new-menu default branch missing")
		return
	if not fe.contains('OS.get_environment("NHL_OLD_MENU") == "1"'):
		fail("FrontEnd.gd: legacy opt-in branch missing")
		return
	if not pause.contains('OS.get_environment("NHL_OLD_MENU") != "1" and not after_game'):
		fail("PauseMenu.gd: use_new is not the NHL_OLD_MENU default")
		return
	if not league.contains('OS.get_environment("NHL_OLD_MENU") == "1"'):
		fail("LeagueScreens.gd: legacy new-league flow not a NHL_OLD_MENU=1 opt-in")
		return
	# the two flags stay independent: no read site names both
	for site in [["IntroScreens.gd", intro], ["FrontEnd.gd", fe], ["PauseMenu.gd", pause], ["LeagueScreens.gd", league]]:
		if site[1].contains("NHL_OLD_MENU") and site[1].contains("NHL_SHOW_INTRO"):
			fail("%s: intro and menu flags are not independent" % site[0])
			return
	print("front nav: intro/menu launch defaults ok")

func _read_source(path: String) -> String:
	var f := FileAccess.open(path, FileAccess.READ)
	return f.get_as_text() if f != null else ""

func _menu_collect_cbs(menu: MenuHub.Menu, found: Dictionary) -> void:
	for e in menu.entries:
		var en: MenuHub.Entry = e
		if en.sub != null:
			_menu_collect_cbs(en.sub, found)
		elif en.cb != "":
			found[en.cb] = true

## a match is what the menu starts unless told otherwise
func _fm_modes() -> void:
	var fm := FrontMenu.new(null)
	if fm.mode != FrontMenu.MODE_EXHIBITION:
		fail("front menu default mode %d" % fm.mode)
		return
	print("front modes: default ok")

## exhibition settings mirror the legacy dialog order/bits and toggle write-back
func _fm_settings() -> void:
	var keep_gr := MatchSettings.goalie_rebounds
	MatchSettings.goalie_rebounds = 0   # Original mode for this test
	var specs := FrontMenu.setting_specs()
	var names := []
	for s in specs:
		names.append(s[0])
	if names != ["Period Length", "Penalties", "Offsides", "Line Changes", "Two Line Pass",
			"Injuries", "Camera", "Shot Power", "Speed", "Pass Speed", "Over Glass Shots",
			"Goalie Envelope", "Goalie Rebounds", "Music", "Sound", "Digitized Speech"]:
		fail("settings order %s" % str(names))
		MatchSettings.goalie_rebounds = keep_gr
		return
	var rows := FrontMenu.settings_entries(0x7bff, 2, true)
	if rows.size() != 16 or (rows[0] as MenuHub.Entry).value != MatchSettings.period_index(0x7bff) \
			or (rows[1] as MenuHub.Entry).value != 1:
		fail("settings init from flags")
		return
	if (rows[11] as MenuHub.Entry).value != MatchSettings.goalie_envelope \
			or (rows[11] as MenuHub.Entry).values != PackedStringArray(MatchSettings.GOALIE_ENVELOPE_LABELS):
		fail("goalie envelope row %s" % str((rows[11] as MenuHub.Entry).values))
		return
	if (rows[12] as MenuHub.Entry).value != MatchSettings.goalie_rebounds \
			or (rows[12] as MenuHub.Entry).values != PackedStringArray(MatchSettings.GOALIE_REBOUNDS_LABELS):
		fail("goalie rebounds row %s" % str((rows[12] as MenuHub.Entry).values))
		return
	if (rows[10] as MenuHub.Entry).value != MatchSettings.over_glass_shots \
			or (rows[10] as MenuHub.Entry).values != PackedStringArray(MatchSettings.OVER_GLASS_LABELS):
		fail("over glass row %s" % str((rows[15] as MenuHub.Entry).values))
		return
	var glass_keep := MatchSettings.over_glass_shots
	FrontMenu.toggled_flags(0x7bff, 10, true)
	if MatchSettings.over_glass_shots == glass_keep:
		fail("over glass row did not cycle")
		MatchSettings.over_glass_shots = glass_keep
		return
	FrontMenu.toggled_flags(0x7bff, 10, true)
	if MatchSettings.over_glass_shots != glass_keep:
		fail("over glass row did not cycle back")
		MatchSettings.over_glass_shots = glass_keep
		return
	# the single Injuries row starts at Original and cycles all eight modes
	if (rows[5] as MenuHub.Entry).value != LeagueSetup.INJURY_ORIGINAL \
			or (rows[5] as MenuHub.Entry).values != PackedStringArray(LeagueSetup.INJURY_OPTIONS):
		fail("exhibition injury row %s" % str((rows[5] as MenuHub.Entry).values))
		return
	var inv := FrontMenu.toggled_flags(0x7bff, 5, true)
	if LeagueSetup.injury_mode(inv) != LeagueSetup.INJURY_VARIED_LOW:
		fail("injury row up did not reach Varied Low (%x)" % inv)
		return
	if LeagueSetup.injury_mode(FrontMenu.toggled_flags(inv, 5, false)) != LeagueSetup.INJURY_ORIGINAL:
		fail("injury row down did not return to Original")
		return
	var inv0 := FrontMenu.toggled_flags(0x7bff, 5, false)
	if LeagueSetup.injury_mode(inv0) != LeagueSetup.INJURY_VERY_LOW:
		fail("injury row down did not reach Very Low")
		return
	inv0 = FrontMenu.toggled_flags(inv0, 5, false)
	if LeagueSetup.injury_mode(inv0) != 0 or (inv0 & LeagueSetup.INJURY_BIT) != 0:
		fail("injury row did not reach Off")
		return
	if LeagueSetup.INJURY_OPTIONS.size() != 8:
		fail("Injuries has %d options" % LeagueSetup.INJURY_OPTIONS.size())
		return
	if LeagueSetup.injury_mode(FrontMenu.toggled_flags(inv0, 5, false)) != LeagueSetup.INJURY_VARIED_VERY_LOW:
		fail("Injuries down from Off did not reach Varied Very Low")
		return
	var ex := LeagueSetup.set_injury_mode(0x7bff, LeagueSetup.INJURY_VARIED_HIGH)
	ex = FrontMenu.toggled_flags(ex, 5, true)
	if LeagueSetup.injury_mode(ex) != LeagueSetup.INJURY_VARIED_EXTREME:
		fail("Injuries up from Varied High did not reach Varied Extreme")
		return
	if FrontMenu.toggled_flags(0x7bff, 1, true) != 0x7bfe:
		fail("penalties toggle did not clear bit 0")
		return
	if FrontMenu.toggled_flags(0x7bfe, 1, false) != 0x7bff:
		fail("penalties toggle did not restore bit 0")
		return
	# period length cycles all seven options (0.5/1/2/5/7/10/20) and wraps
	if FrontMenu.toggled_flags(0x73ff, 0, true) != 0x17fff:
		fail("period did not step 5 -> 7")
		return
	if FrontMenu.toggled_flags(0x77ff, 0, false) != 0x17fff:
		fail("period did not step 10 -> 7")
		return
	if FrontMenu.toggled_flags(0x7bff, 0, true) != 0x173ff:
		fail("period did not wrap 20 -> 0.5")
		return
	if FrontMenu.toggled_flags(0x173ff, 0, false) != 0x7bff:
		fail("period did not wrap 0.5 -> 20")
		return
	if FrontMenu.toggled_flags(0x17bff, 0, true) != 0x73ff:
		fail("period did not step 2 -> 5 back to legacy")
		return
	var pent := FrontMenu.settings_entries(MatchSettings.PERIOD_EXT | 0x400, 2, true)
	if (pent[0] as MenuHub.Entry).value != 1:
		fail("period entry did not show 1 minute")
		return
	# sound-gated pairs show disabled without a card, like the legacy dialog
	var gated := FrontMenu.settings_entries(0x7bff, 0x10, false)
	if (gated[13] as MenuHub.Entry).enabled or (gated[14] as MenuHub.Entry).enabled \
			or (gated[15] as MenuHub.Entry).enabled:
		fail("sound-gated settings enabled without a card")
		return
	print("front settings: order, toggles, period, gating ok")

## canonical period mapping: seven options, legacy-compatible encoding,
## correct durations including overtime, short values never alias legacy
func _fm_periods() -> void:
	if MatchSettings.PERIOD_OPTIONS != ["0.5", "1", "2", "5", "7", "10", "20"] \
			or MatchSettings.PERIOD_SECONDS != [30, 60, 120, 300, 420, 600, 1200]:
		fail("period tables")
		return
	# index <-> flags round-trip for all seven
	for i in 7:
		if MatchSettings.period_index(MatchSettings.period_flags(i)) != i:
			fail("period round-trip %d" % i)
			return
	# legacy saves decode exactly as before (00/01/10 -> 5/10/20, 11 -> 20)
	if MatchSettings.period_index(0x73ff) != 3 or MatchSettings.period_index(0x77ff) != 5 \
			or MatchSettings.period_index(0x7bff) != 6 or MatchSettings.period_index(0x7fff) != 6:
		fail("legacy period decode")
		return
	if MatchSettings.period_flags(3) != 0 or MatchSettings.period_flags(5) != 0x400 \
			or MatchSettings.period_flags(6) != 0x800:
		fail("legacy period encode")
		return
	# short values set only the extended bit plus base bits
	if MatchSettings.period_flags(0) != MatchSettings.PERIOD_EXT \
			or MatchSettings.period_flags(4) != (MatchSettings.PERIOD_EXT | 0xc00):
		fail("extended period encode")
		return
	# durations: a half-minute period lasts 30 seconds; overtime stays legacy
	var keep := Session.option_flags
	for tc in [[0x73ff, 300], [0x77ff, 600], [0x7bff, 1200], [MatchSettings.PERIOD_EXT | 0x73ff, 30],
			[MatchSettings.PERIOD_EXT | 0x77ff, 60], [MatchSettings.PERIOD_EXT | 0x7bff, 120],
			[MatchSettings.PERIOD_EXT | 0x7fff, 420]]:
		Session.option_flags = tc[0]
		if Session.period_seconds(1) != tc[1]:
			fail("period seconds %x" % tc[0])
			Session.option_flags = keep
			return
	Session.option_flags = 0x200 | 0x73ff
	if Session.period_seconds(4) != 300:
		fail("overtime changed")
		Session.option_flags = keep
		return
	Session.option_flags = MatchSettings.PERIOD_EXT | 0x73ff | 0x200
	if Session.period_seconds(4) != 300:
		fail("short-game overtime changed")
		Session.option_flags = keep
		return
	Session.option_flags = keep
	# series still reads bits 12-14 (best-of-7 is 0x7000, never bit 15)
	var l := League.new()
	l.option_flags = 0x7000
	if l.series_length() != 7:
		fail("series length 0x7000")
		return
	l.option_flags = 0x1000
	if l.series_length() != 1:
		fail("series length 0x1000")
		return
	print("front settings: period mapping ok")

## each column keeps its own selection
func _fm_columns() -> void:
	var hubs: Array = []
	for c in 3:
		var hub := MenuHub.new(null)
		hub.open(MenuHub.Menu.new("C%d" % c, [
			MenuHub.Entry.new("One", "a"), MenuHub.Entry.new("Two", "b")]))
		hubs.append(hub)
	(hubs[0] as MenuHub).move(1)
	(hubs[1] as MenuHub).move(1)
	(hubs[1] as MenuHub).move(1)
	if (hubs[0] as MenuHub).current_index() != 1 or (hubs[1] as MenuHub).current_index() != 0:
		fail("column selections not independent")
		return
	print("front columns: independent selections ok")

## team list is alphabetical from the real database; wrap + all-star rule hold
func _fm_teams() -> void:
	var GF = load("res://autoload/GameFiles.gd")
	var gf: Node = GF.new()
	gf.use_data = false
	var dir := OS.get_environment("NHL_GAME_DIR")
	if dir == "" or not DirAccess.dir_exists_absolute(dir):
		dir = GF.repository_game_dir()
	if dir != "":
		gf.set_game_dir(dir, false)
	if not gf.available():
		fail("menu teams setup (no game files)")
		gf.free()
		return
	var db: Database = Database.open(gf.read_raw("teams.db"), gf.read_raw("key.db"), gf.read_raw("att.db"))
	gf.free()
	if db == null:
		fail("menu teams setup (no database)")
		return
	var teams := FrontMenu.team_list(db)
	if teams.size() != 28:
		fail("menu team count %d" % teams.size())
		return
	var prev := ""
	for t in teams:
		if (t[1] as String) < prev:
			fail("menu teams not alphabetical at %s" % t[1])
			return
		prev = t[1]
	if teams[0][1] != "Anaheim Mighty Ducks":
		fail("menu first team %s" % str(teams[0]))
		return
	var n := teams.size()
	if FrontMenu.step_team(n - 1, -1, 1, n) != 0 or FrontMenu.step_team(0, -1, -1, n) != n - 1:
		fail("menu team wrap broke")
		return
	# all-star pairing rule like the locker room: all-star sides skip each other,
	# regular duplicates are allowed
	if FrontMenu.step_team(26, 27, 1, n) != 0:
		fail("menu all-star pair did not skip")
		return
	if FrontMenu.step_team(5, 6, 1, n) != 6:
		fail("menu same-team pair wrongly skipped")
		return
	if FrontMenu.team_pos(teams, 0) != 1 or int(teams[FrontMenu.team_pos(teams, 0)][0]) != 0:
		fail("menu team_pos does not find Boston")
		return
	print("front teams: 28 alphabetical, wrap + pairing ok")

## controller mutual exclusion both ways; conflicts bump the other side to CPU
func _fm_controllers() -> void:
	if FrontMenu.ctl_options("CPU", ["Pad A", "Pad B"]) != PackedStringArray(["Pad A", "Pad B", "CPU"]):
		fail("controller full options wrong")
		return
	if FrontMenu.ctl_options("Pad A", ["Pad A", "Pad B"]) != PackedStringArray(["Pad B", "CPU"]):
		fail("controller exclusion missed Pad A")
		return
	if FrontMenu.ctl_options("Pad B", ["Pad A", "Pad B"]) != PackedStringArray(["Pad A", "CPU"]):
		fail("controller exclusion missed Pad B")
		return
	var fm := FrontMenu.new(null)
	fm.profiles_cache = ["Pad A", "Pad B"]
	fm.ex = {"teams": [[0, "A"], [1, "B"]],
		"home": {"controller": "Pad A", "goalie": 0, "bc": 0, "team_pos": 0},
		"away": {"controller": "CPU", "goalie": 0, "bc": 0, "team_pos": 1}}
	fm.rebuild_columns()
	var home: MenuHub = fm.cols[1]
	home.select(3)   # Controller
	fm.active_col = 1
	fm.cycle_row(1)   # Pad A -> Pad B
	if (fm.ex["home"] as Dictionary)["controller"] != "Pad B" \
			or (fm.ex["away"] as Dictionary)["controller"] != "CPU":
		fail("controller did not cycle cleanly")
		return
	# away offers exclude only the home profile: [Pad A, CPU] here
	var away: MenuHub = fm.cols[2]
	away.select(3)   # Controller
	fm.active_col = 2
	fm.cycle_row(1)   # CPU -> Pad A (valid: home is Pad B)
	if (fm.ex["away"] as Dictionary)["controller"] != "Pad A" \
			or (fm.ex["home"] as Dictionary)["controller"] != "Pad B":
		fail("away controller cycle wrong")
		return
	fm.cycle_row(1)   # Pad A -> CPU; Pad B never offered while home is Pad B
	if (fm.ex["away"] as Dictionary)["controller"] != "CPU":
		fail("away controller exclusion failed")
		return
	print("front controllers: exclusion both ways ok")
	# three profiles cycle in order, repeatedly, including after a Team Settings
	# reopen (the next call starts from the applied name)
	var three := PackedStringArray(["Controller 1", "Controller 2", "Controller 3"])
	Session.p1_profile = ""
	var pair := ["Controller 1", "CPU"]
	var expected := ["Controller 2", "Controller 3", "CPU", "Controller 1"]
	for want in expected:
		pair = FrontMenu.cycle_controller(str(pair[0]), str(pair[1]), 0, three)
		if str(pair[0]) != want or str(pair[1]) != "CPU":
			fail("three-profile cycle got %s want %s" % [str(pair), want])
			return
	# an unmatched/default name selects the first real profile, never a second
	# profile or a fabricated P1 entry
	pair = FrontMenu.cycle_controller("P1", "CPU", 0, three)
	if str(pair[0]) != "Controller 1":
		fail("default P1 did not resolve to Controller 1 (%s)" % str(pair))
		return
	# mutual exclusion excludes the other side's profile and still cycles
	pair = ["Controller 2", "Controller 1"]
	pair = FrontMenu.cycle_controller(str(pair[0]), str(pair[1]), 0, three)
	if str(pair[0]) != "Controller 3":
		fail("excluded-profile cycle got %s" % str(pair))
		return
	# CPU is a valid value, not an invalid name: with home Controller 1 and away
	# CPU the away selector cannot steal Controller 1; it goes to Controller 2
	pair = ["Controller 1", "CPU"]
	pair = FrontMenu.cycle_controller(str(pair[0]), str(pair[1]), 1, three)
	if str(pair[0]) != "Controller 1" or str(pair[1]) != "Controller 2":
		fail("away CPU cycle stole home controller or skipped CPU: %s" % str(pair))
		return
	# free home first (Controller 1 -> Controller 2 -> Controller 3 -> CPU), then
	# assign Controller 1 to away: the required two-step transfer
	pair = ["Controller 1", "CPU"]
	for want in ["Controller 2", "Controller 3", "CPU"]:
		pair = FrontMenu.cycle_controller(str(pair[0]), str(pair[1]), 0, three)
		if str(pair[0]) != want:
			fail("home free cycle got %s want %s" % [str(pair), want])
			return
	pair = FrontMenu.cycle_controller(str(pair[0]), str(pair[1]), 1, three)
	if str(pair[0]) != "CPU" or str(pair[1]) != "Controller 1":
		fail("two-step transfer got %s" % str(pair))
		return
	# repeated alternation of both sides never sticks or duplicates a profile
	pair = ["Controller 1", "CPU"]
	for i in 24:
		pair = FrontMenu.cycle_controller(str(pair[0]), str(pair[1]), i % 2, three)
		if str(pair[0]) != "CPU" and str(pair[0]) == str(pair[1]):
			fail("alternating controller cycle duplicated %s" % str(pair))
			return
	print("front controllers: seven-mode-safe three-profile cycling ok")
	# menu C mapping is untouched by a controller change; other Team Settings
	# fields still cycle through their normal state model
	var menu_c_before: Array = InputMap.action_get_events("menu_c")
	var field_sim := Sim.new()
	var field_holder := _MatchHolder.new()
	field_holder.sim = field_sim
	field_sim.opt_cursor[0] = 0
	FrontMenu.cycle_controller("Controller 1", "CPU", 0, three)
	InGameMenu.settings_cycle(field_holder, 0, 2)
	if int(field_sim.opt_cursor[0]) == 0:
		fail("other Team Settings field did not cycle after controller change")
		return
	if str(InputMap.action_get_events("menu_c")) != str(menu_c_before):
		fail("controller change altered the menu C binding")
		return
	# an unmatched live/default profile is shown as Custom/remembered, never P1
	var holder := _MatchHolder.new()
	holder.sim = Sim.new()
	holder.sim.user1_team = 1
	holder.sim.user2_team = 0
	Session.p1_team = 1
	Session.p2_team = -2
	Session.p1_profile = "Controller 1"
	var shown := InGameMenu.side_controller(holder, 0)
	if shown == "P1" or shown == "P2":
		fail("in-game controller label fabricated %s" % shown)
		return
	print("front controllers: no fabricated P1 label ok")
	var m := FrontMenu.controller_session("Pad A", "CPU", 17, 23)
	if m["p1_team"] != 17 or m["p1_side"] != 0 or m["p1_device"] != 8 \
			or m["p2_team"] != -2 or m["p2_device"] != 0x10:
		fail("controller session home-human wrong: %s" % str(m))
		return
	m = FrontMenu.controller_session("CPU", "Pad B", 17, 23)
	if m["p1_team"] != 23 or m["p1_side"] != 1 or m["p1_device"] != 8:
		fail("controller session away-human wrong: %s" % str(m))
		return
	m = FrontMenu.controller_session("Pad B", "Pad A", 17, 23)
	if m["p1_device"] != 8 or m["p2_device"] != 8 or m["p2_team"] != 23:
		fail("controller session both-human wrong: %s" % str(m))
		return
	m = FrontMenu.controller_session("CPU", "CPU", 17, 23)
	if m["p1_team"] != -1 or m["p2_team"] != -2:
		fail("controller session cpu-cpu wrong: %s" % str(m))
		return
	print("front controllers: session mapping ok")

## Cursor labels are independent per team in the menu and in the sim,
## defaulting to name (active); the mode follows the labeled side. Four modes
## in display order; stored values keep the legacy numbers (0/1 still mean
## number&position/name).
func _fm_cursor() -> void:
	var fm := FrontMenu.new(null)
	fm.ex = {"teams": [[0, "A"], [1, "B"]],
		"home": {"controller": "CPU", "goalie": 0, "bc": 0, "team_pos": 0},
		"away": {"controller": "CPU", "goalie": 0, "bc": 0, "team_pos": 1}}
	fm.rebuild_columns()
	var home: MenuHub = fm.cols[1]
	home.select(4)
	var e := home.current_entry()
	if e == null or e.values != PackedStringArray(Sim.CURSOR_LABELS) or e.value != 0 \
			or e.display_text() != "Cursor: name (active)":
		fail("cursor entry not name (active) by default")
		return
	if Sim.CURSOR_LABELS != ["name (active)", "name (all)", "number&position (active)", "number&position (all)"]:
		fail("cursor labels %s" % str(Sim.CURSOR_LABELS))
		return
	fm.active_col = 1
	fm.cycle_row(1)
	if (fm.ex["home"] as Dictionary).get("cursor", -1) != Sim.CURSOR_NAME_ALL:
		fail("cursor did not cycle to name (all)")
		return
	if home.current_entry().display_text() != "Cursor: name (all)":
		fail("cursor display not name (all) after cycle")
		return
	fm.cycle_row(1)
	if (fm.ex["home"] as Dictionary)["cursor"] != Sim.CURSOR_NUMPOS:
		fail("cursor did not cycle to number&position (active)")
		return
	if home.current_entry().display_text() != "Cursor: number&position (active)":
		fail("cursor display not number&position (active) after cycle")
		return
	fm.cycle_row(1)
	if (fm.ex["home"] as Dictionary)["cursor"] != Sim.CURSOR_NUMPOS_ALL:
		fail("cursor did not cycle to number&position (all)")
		return
	fm.cycle_row(1)
	if (fm.ex["home"] as Dictionary)["cursor"] != Sim.CURSOR_NAME:
		fail("cursor did not cycle back to name (active)")
		return
	var away: MenuHub = fm.cols[2]
	away.select(4)
	fm.active_col = 2
	fm.cycle_row(-1)
	if (fm.ex["away"] as Dictionary).get("cursor", -1) != Sim.CURSOR_NUMPOS_ALL:
		fail("away cursor did not cycle backward to number&position (all)")
		return
	if (fm.ex["home"] as Dictionary).get("cursor", -1) != Sim.CURSOR_NAME:
		fail("home cursor not independent")
		return
	# legacy stored values keep their meanings through the menu
	(fm.ex["home"] as Dictionary)["cursor"] = 0
	(fm.ex["away"] as Dictionary)["cursor"] = 1
	fm.rebuild_columns()
	home = fm.cols[1]
	home.select(4)
	if home.current_entry().display_text() != "Cursor: number&position (active)":
		fail("legacy cursor 0 not number&position (active)")
		return
	away = fm.cols[2]
	away.select(4)
	if away.current_entry().display_text() != "Cursor: name (active)":
		fail("legacy cursor 1 not name (active)")
		return
	# the sim gates each side by team, defaulting to name (active)
	var sim := Sim.new()
	if sim.cursor_mode(0) != 1 or sim.cursor_mode(1) != 1 or sim.opt_cursor != [1, 1]:
		fail("cursor sim default wrong")
		return
	sim.opt_cursor = [0, 1]
	if sim.cursor_mode(0) != 0 or sim.cursor_mode(1) != 1:
		fail("cursor sim not per-team")
		return
	print("front cursor: per-team choices, sim default ok")

## fake FrontEnd roster surface for the lock menu tests (only .db is read)
class FakeLockFe extends RefCounted:
	var db = null

## Position Lock + Player rows: eight modes, roster browsing, independence
func _fm_lock() -> void:
	if Sim.LOCK_LABELS != ["Free", "C", "LW", "RW", "LD", "RD", "Player", "G"]:
		fail("lock labels %s" % str(Sim.LOCK_LABELS))
		return
	# pure list helpers on the fake roster (7 skaters)
	var info := _le_fake_info()
	var lst := FrontMenu.lock_player_list(info)
	if lst.size() != 7 or int((lst[0] as Dictionary)["roster"]) != 0 \
			or str((lst[0] as Dictionary)["name"]) != "Al Alpha":
		fail("lock player list %s" % str(lst))
		return
	if FrontMenu.lock_list_value([0, 1, 2], 1) != 1 or FrontMenu.lock_list_value([0, 1, 2], 9) != 0:
		fail("lock list value mapping wrong")
		return
	if FrontMenu.lock_validate({"lock_player": 5}, lst) != 5:
		fail("lock validate dropped a valid saved selection")
		return
	if FrontMenu.lock_validate({"lock_player": 9}, lst) != 0:
		fail("lock validate did not fall back to the first entry")
		return
	if FrontMenu.lock_validate({}, []) != -1:
		fail("lock validate on empty list wrong")
		return
	# entries: order, defaults, gating without a roster
	var st := {"controller": "CPU", "goalie": 0, "bc": 0, "cursor": 1, "lock": 0,
		"lock_player": 0, "team_pos": 0}
	var entries := FrontMenu.team_entries(st, "CPU", [[0, "A"]], PackedStringArray(["CPU"]), lst)
	var labels := []
	for e in entries:
		labels.append((e as MenuHub.Entry).text)
	if labels != ["Set", "Team", "Jersey", "Controller", "Cursor", "Position Lock",
			"Player", "Goalie", "Skaters", "Drop Pass", "Pass Hesitation", "Shot Hesitation", "edit lines - hidden"] \
			or labels.slice(0, -1) != FrontMenu.TEAM_ROWS:
		fail("team rows not in order: %s" % str(labels))
		return
	if (entries[5] as MenuHub.Entry).values != PackedStringArray(Sim.LOCK_LABELS) \
			or (entries[5] as MenuHub.Entry).display_text() != "Position Lock: Free":
		fail("lock options wrong")
		return
	if (entries[6] as MenuHub.Entry).enabled or not (entries[7] as MenuHub.Entry).enabled:
		fail("Player/Goalie gating wrong while Free")
		return
	# integration against the real database: browse + independence
	var GF = load("res://autoload/GameFiles.gd")
	var gf: Node = GF.new()
	gf.use_data = false
	var dir := OS.get_environment("NHL_GAME_DIR")
	if dir == "" or not DirAccess.dir_exists_absolute(dir):
		dir = GF.repository_game_dir()
	if dir != "":
		gf.set_game_dir(dir, false)
	if not gf.available():
		fail("lock menu setup (no game files)")
		gf.free()
		return
	var db: Database = Database.open(gf.read_raw("teams.db"), gf.read_raw("key.db"), gf.read_raw("att.db"))
	gf.free()
	if db == null:
		fail("lock menu setup (no database)")
		return
	var fe := FakeLockFe.new()
	fe.db = db
	var fm := FrontMenu.new(null)
	fm.fe = fe
	fm.profiles_cache = ["CPU"]
	var teams := FrontMenu.team_list(db)
	fm.ex = {"teams": teams,
		"home": {"controller": "CPU", "goalie": 0, "bc": 0, "cursor": 1, "lock": 0, "lock_player": 0, "team_pos": 0},
		"away": {"controller": "CPU", "goalie": 0, "bc": 0, "cursor": 1, "lock": 0, "lock_player": 0, "team_pos": 1}}
	fm.rebuild_columns()
	if ((fm.ex["home"] as Dictionary)["lock_list"] as Array).is_empty():
		fail("home lock list empty")
		return
	(fm.cols[1] as MenuHub).select(5)
	fm.active_col = 1
	for i in 6:
		fm.cycle_row(1)   # Free -> C -> LW -> RW -> LD -> RD -> Player
	var hst: Dictionary = fm.ex["home"]
	if int(hst["lock"]) != Sim.LOCK_PLAYER:
		fail("home lock did not reach Player (%s)" % str(hst["lock"]))
		return
	# rebuilds replace the hubs: re-fetch before reading rows
	var home: MenuHub = fm.cols[1]
	var hmenu := home.current_menu()
	if not (hmenu.entries[6] as MenuHub.Entry).enabled or (hmenu.entries[7] as MenuHub.Entry).enabled:
		fail("Player/Goalie gating wrong in Player mode")
		return
	# Left/Right browse the roster, home and away independent
	var p0 := int(hst["lock_player"])
	home.select(6)
	fm.cycle_row(1)
	if int(hst["lock_player"]) == p0:
		fail("Player row did not browse forward")
		return
	fm.cycle_row(-1)
	if int(hst["lock_player"]) != p0:
		fail("Player row did not browse back")
		return
	var away: MenuHub = fm.cols[2]
	var ast: Dictionary = fm.ex["away"]
	if int(ast["lock"]) != 0 or (away.current_menu().entries[6] as MenuHub.Entry).enabled:
		fail("away lock not independent")
		return
	# a dimmed Player row refuses selection and keeps its stored value
	var ap0 := int(ast["lock_player"])
	fm.active_col = 2
	if away.select(6):
		fail("dimmed Player row accepted selection")
		return
	fm.cycle_row(1)
	fm.cycle_row(-1)
	if int((fm.ex["away"] as Dictionary)["lock_player"]) != ap0:
		fail("dimmed Player row changed")
		return
	# away to C: Goalie dims too; home untouched
	away = fm.cols[2]
	away.select(5)
	fm.cycle_row(1)
	away = fm.cols[2]   # the lock cycle rebuilt the hubs again
	if int(ast["lock"]) != Sim.LOCK_C:
		fail("away lock did not reach C")
		return
	if (away.current_menu().entries[6] as MenuHub.Entry).enabled \
			or (away.current_menu().entries[7] as MenuHub.Entry).enabled:
		fail("away Player/Goalie gating wrong in C mode")
		return
	if int(hst["lock"]) != Sim.LOCK_PLAYER:
		fail("home lock leaked the away change")
		return
	# home Player -> G: the Goalie row is dimmed and reads Manual (the lock
	# takes the goalie itself)
	home = fm.cols[1]
	home.select(5)
	fm.active_col = 1
	fm.cycle_row(1)
	home = fm.cols[1]   # the lock cycle rebuilt the hubs again
	if int(hst["lock"]) != Sim.LOCK_GOALIE:
		fail("home lock did not reach Goalie (%s)" % str(hst["lock"]))
		return
	var gentry := home.current_menu().entries[7] as MenuHub.Entry
	if gentry.enabled or gentry.value != 1:
		fail("Goalie row under G lock not Manual/dimmed")
		return
	# G -> Free (wrap): Goalie returns, the Player selection is kept
	fm.cycle_row(1)
	home = fm.cols[1]   # the lock cycle rebuilt the hubs again
	if int(hst["lock"]) != 0 or not (home.current_menu().entries[7] as MenuHub.Entry).enabled:
		fail("home Free did not restore Goalie")
		return
	if int(hst["lock_player"]) != p0:
		fail("home Player selection not kept while disabled")
		return
	print("front lock: options, browse, gating, independence ok")

## Jersey rows: after Team, Home/Away choices, independent columns, defaults,
## and match-config transfer of both selections
func _fm_jerseys() -> void:
	var fm := FrontMenu.new(null)
	fm.ex = {"teams": [[0, "A"], [1, "B"]],
		"home": {"controller": "CPU", "goalie": 1, "bc": 1, "cursor": 2, "lock": Sim.LOCK_C,
			"lock_player": 0, "jersey": Sim.JERSEY_HOME, "team_pos": 0},
		"away": {"controller": "CPU", "goalie": 0, "bc": 0, "cursor": 0, "lock": Sim.LOCK_RW,
			"lock_player": 0, "jersey": Sim.JERSEY_AWAY, "team_pos": 1}}
	fm.rebuild_columns()
	var home: MenuHub = fm.cols[1]
	var away: MenuHub = fm.cols[2]
	var he := home.current_menu().entries[2] as MenuHub.Entry
	var ae := away.current_menu().entries[2] as MenuHub.Entry
	if he.text != "Jersey" or ae.text != "Jersey" or he.values != PackedStringArray(["Home", "Away"]):
		fail("jersey row missing or not after Team")
		return
	if he.value != Sim.JERSEY_HOME or he.display_text() != "Jersey: Home" \
			or ae.value != Sim.JERSEY_AWAY or ae.display_text() != "Jersey: Away":
		fail("jersey defaults not home/away")
		return
	# home Home -> Away; away selection is untouched
	home.select(2)
	fm.active_col = 1
	fm.cycle_row(1)
	if int((fm.ex["home"] as Dictionary)["jersey"]) != Sim.JERSEY_AWAY \
			or int((fm.ex["away"] as Dictionary)["jersey"]) != Sim.JERSEY_AWAY:
		fail("home jersey cycle leaked into away")
		return
	var hd: Dictionary = fm.ex["home"]
	if int(hd["cursor"]) != 2 or int(hd["lock"]) != Sim.LOCK_C or int(hd["goalie"]) != 1 \
			or int(hd["bc"]) != 1:
		fail("home jersey cycle reset another setting")
		return
	# away Away -> Home; home selection is untouched
	away = fm.cols[2]
	away.select(2)
	fm.active_col = 2
	fm.cycle_row(-1)
	if int((fm.ex["away"] as Dictionary)["jersey"]) != Sim.JERSEY_HOME \
			or int((fm.ex["home"] as Dictionary)["jersey"]) != Sim.JERSEY_AWAY:
		fail("away jersey cycle leaked into home")
		return
	# both sides may select either jersey (all four combinations transfer)
	for pair in [[Sim.JERSEY_HOME, Sim.JERSEY_AWAY], [Sim.JERSEY_HOME, Sim.JERSEY_HOME],
			[Sim.JERSEY_AWAY, Sim.JERSEY_AWAY], [Sim.JERSEY_AWAY, Sim.JERSEY_HOME]]:
		(fm.ex["home"] as Dictionary)["jersey"] = int(pair[0])
		(fm.ex["away"] as Dictionary)["jersey"] = int(pair[1])
		var opts := FrontMenu.jersey_match_opts(fm.ex["home"], fm.ex["away"])
		if int(opts["jersey_home"]) != int(pair[0]) or int(opts["jersey_away"]) != int(pair[1]):
			fail("jersey match opts lost combination %s" % str(pair))
			return
	# other team settings never reset the jersey choice
	fm.profiles_cache = ["Pad A"]
	fm.ex["home"]["controller"] = "Pad A"
	fm.rebuild_columns()
	home = fm.cols[1]
	home.select(4)   # Cursor
	fm.active_col = 1
	fm.cycle_row(1)
	(fm.ex["home"] as Dictionary)["lock"] = Sim.LOCK_C
	fm.rebuild_columns()
	if int((fm.ex["home"] as Dictionary)["jersey"]) != Sim.JERSEY_AWAY \
			or int((fm.ex["away"] as Dictionary)["jersey"]) != Sim.JERSEY_HOME:
		fail("jersey reset by another team setting")
		return
	print("front jerseys: row order, independence, defaults, transfer ok")

## goalie and BC stances are independent per team, in the menu and in the sim
func _fm_stances() -> void:
	var fm := FrontMenu.new(null)
	fm.ex = {"teams": [[0, "A"], [1, "B"]],
		"home": {"controller": "CPU", "goalie": 0, "team_pos": 0},
		"away": {"controller": "CPU", "goalie": 0, "team_pos": 1}}
	fm.rebuild_columns()
	var home: MenuHub = fm.cols[1]
	home.select(FrontMenu.TEAM_ROWS.find("Goalie"))
	fm.active_col = 1
	fm.cycle_row(1)
	var away: MenuHub = fm.cols[2]
	away.select(FrontMenu.TEAM_ROWS.find("Shot Hesitation"))
	fm.active_col = 2
	fm.cycle_row(1)
	if (fm.ex["home"] as Dictionary)["goalie"] != 1 or (fm.ex["away"] as Dictionary)["goalie"] != 0:
		fail("goalie stance not independent")
		return
	if int(fm.ex["home"].get("shot_hesitation", 0)) != 0 or int(fm.ex["away"].get("shot_hesitation", 0)) != 1 \
			or int(fm.ex["away"].get("pass_hesitation", 0)) != 0:
		fail("BC stance not independent")
		return
	# the sim gates each carrier by team: home BC on, away BC off
	var sim := Sim.new()
	sim.opt_manual_goalie = [false, false]
	sim.opt_shot_hesitation = [true, false]
	sim.opt_pass_hesitation = [true, false]
	if not sim.bc_release_on(0) or sim.bc_release_on(1) or not sim.bc_release_any():
		fail("sim BC per-team gates wrong")
		return
	sim.opt_shot_hesitation = [false, false]
	sim.opt_pass_hesitation = [false, false]
	if sim.bc_release_any():
		fail("sim BC any() wrong when off")
		return
	# behavioral: home carrier release-times, away carrier stays legacy
	var sim2 := Sim.new()
	sim2.opt_manual_goalie = [false, false]
	sim2.opt_shot_hesitation = [true, false]
	sim2.opt_pass_hesitation = [true, false]
	run_until_play(sim2, 1200)
	var hcar: Entity = sim2.entities[sim2.user1_slot]
	_dump_park(sim2, hcar.slot, -150, -244)
	hcar.set_pos(0, -100)
	hcar.vx = 0
	hcar.vy = 0
	hcar.facing = 0
	hcar.flags &= ~Entity.F_BUSY
	sim2.puck.set_pos(0, -100)
	sim2.puck_carrier = hcar.slot
	sim2.step(0x18, 8, 0, 0)   # home B press arms the release-timed gesture
	if not sim2.bc_active[0]:
		fail("home carrier did not arm with BC on")
		return
	var acar: Entity = sim2.entities[9]
	acar.flags |= Entity.F_USER
	sim2.user2_slot = 9
	sim2.user2_team = 2
	_dump_park(sim2, 9, -150, -244)
	acar.set_pos(0, 100)
	acar.vx = 0
	acar.vy = 0
	acar.facing = 0
	acar.flags &= ~Entity.F_BUSY
	sim2.puck.set_pos(0, 100)
	sim2.puck.vx = 0
	sim2.puck.vy = 0
	sim2.puck.vz = 0
	sim2.puck_carrier = 9
	sim2.pass_target = -1
	sim2.step(8, 0x18, 0, 0)   # away B press stays legacy with BC off
	if sim2.bc_active[1] or not sim2.action_pass:
		fail("away carrier did not stay legacy with BC off")
		return
	print("front stances: menu + sim per-team independence ok")

## Skaters rows: one per team after Goalie, 0..5 default 5, cyclic both ways,
## home and away independent
func _fm_skaters() -> void:
	var fm := FrontMenu.new(null)
	fm.ex = {"teams": [[0, "A"], [1, "B"]],
		"home": {"controller": "CPU", "goalie": 0, "bc": 0, "team_pos": 0},
		"away": {"controller": "CPU", "goalie": 0, "bc": 0, "team_pos": 1}}
	fm.rebuild_columns()
	var home: MenuHub = fm.cols[1]
	var away: MenuHub = fm.cols[2]
	if (home.current_menu().entries[8] as MenuHub.Entry).text != "Skaters" \
			or (away.current_menu().entries[8] as MenuHub.Entry).text != "Skaters":
		fail("Skaters row not after Goalie")
		return
	if (home.current_menu().entries[8] as MenuHub.Entry).value != 5 \
			or (away.current_menu().entries[8] as MenuHub.Entry).value != 5 \
			or (home.current_menu().entries[8] as MenuHub.Entry).display_text() != "Skaters: 5":
		fail("Skaters default not 5/5")
		return
	home.select(8)
	fm.active_col = 1
	var skvals := (home.current_menu().entries[8] as MenuHub.Entry).values
	if skvals != PackedStringArray(["0", "1", "2", "3", "4", "5"]):
		fail("Skaters options wrong: %s" % str(skvals))
		return
	fm.cycle_row(1)   # 5 -> 0 (wraps; 6 is not offered)
	if (fm.ex["home"] as Dictionary)["skaters"] != 0:
		fail("Skaters RIGHT did not wrap 5 -> 0")
		return
	fm.cycle_row(1)   # 0 -> 1
	if (fm.ex["home"] as Dictionary)["skaters"] != 1:
		fail("Skaters RIGHT 0 -> 1 failed")
		return
	fm.cycle_row(-1)   # 1 -> 0
	fm.cycle_row(-1)   # 0 -> 5
	if (fm.ex["home"] as Dictionary)["skaters"] != 5:
		fail("Skaters LEFT did not wrap 0 -> 5")
		return
	if (fm.ex["away"] as Dictionary).get("skaters", 5) != 5:
		fail("home Skaters leaked into away")
		return
	away.select(8)
	fm.active_col = 2
	fm.cycle_row(-1)   # away 5 -> 4
	if (fm.ex["away"] as Dictionary)["skaters"] != 4 \
			or (fm.ex["home"] as Dictionary)["skaters"] != 5:
		fail("away Skaters not independent")
		return
	print("front skaters: defaults, wrap, independence ok")

## saved-game entries show name + type; rebuilds keep the selection
func _fm_saved() -> void:
	var entries := FrontMenu.saved_list(PackedStringArray(["B"]), PackedStringArray(["C"]), PackedStringArray(["AOE"]))
	if entries.size() != 3 or entries[0]["kind"] != 0 or entries[1]["kind"] != 1 or entries[2]["kind"] != 2:
		fail("saved list kinds wrong")
		return
	if FrontMenu.saved_title(entries[2]) != "AOE - League":
		fail("saved title '%s'" % FrontMenu.saved_title(entries[2]))
		return
	if FrontMenu.saved_title(entries[0]) != "B - Exhibition Game" \
			or FrontMenu.saved_title(entries[1]) != "C - Playoff":
		fail("saved titles wrong")
		return
	var menu := FrontMenu.saved_menu(entries)
	if menu.entries.size() != 3:
		fail("saved menu rows wrong")
		return
	if FrontMenu.saved_menu([]).entries.size() != 1 \
			or (FrontMenu.saved_menu([]).entries[0] as MenuHub.Entry).enabled:
		fail("saved empty list wrong")
		return
	print("front saved: names, types, empty ok")

## playoffs/league panels wire the existing workflows (defined where dispatched)
func _fm_handlers() -> void:
	for cb in ["stanley_cup_tree_screen", "new_league_mode"]:
		if not _menu_cb_defined("res://frontend/LeagueScreens.gd", cb):
			fail("front panel callback %s missing" % cb)
			return
	print("front handlers: playoffs + league workflows ok")

## the registry's two player lists are headed in the menus' heading colour
func _fm_ex_titles() -> void:
	var gf := _make_gf()
	var paper: RefCounted = load("res://tests/suites/LockerRoomTests.gd").Paper.new(gf)
	if paper.wrong(CentralRegistryScreen.new().page()) != "":
		fail("the registry's page does not fit")
	for head in ["No", "Pos", "Player"]:
		if not paper.sheet.v.cache.has("%s\n%s\n%f" % [head, MenuView.AMBER.to_html(), MenuPaint.SMALL]):
			fail("the player lists have no heading %s" % head)
	paper.done()
	gf.free()
	print("menu titles: registry headings ok")
