extends RefCounted
## "How to play": what the keys or buttons of the device in the player's hand do on the ice. It
## comes once by itself, before a new player's first match or first visit to Online (offer()), and is
## always the first page of the guide under Extras and in the pause menu; the guide's other page is
## the text about goalies and rebounds. That it was seen is kept in user://settings.cfg.
##
##   const HowToPlay := preload("res://frontend/HowToPlay.gd")

const SafeFile := preload("res://loaders/SafeFile.gd")

const PATH := "user://settings.cfg"
const SECTION := "guide"
const TABS := ["Playing", "Goalies and rebounds"]
## the rows: the action, "skate" the four directions together
const ROWS := ["skate", "b", "c", "x", "a", "alt_esc"]
const HELP := ["On the ice", "You play the man with the marker under him. Pass and shoot the way you steer.\n\nWithout the puck, take over another man with %s, or skate into the one who has it and check him with %s.\n\nHold the shot for more power.\n\nOther keys are chosen under Controllers, in the main menu and in the pause menu."]

## the first match is about to begin: the page, once. Not for scripted and headless runs, nor with
## ?perf in the address (the measurements and the browser tests)
static func offer(fe: FrontEnd) -> void:
	if seen() or (OS.has_environment("NHL_UI_SCRIPT") and OS.get_environment("NHL_HOW_TO_PLAY") != "1") or DisplayServer.get_name() == "headless" \
			or (fe.app != null and fe.app.has_method("_query_word") and fe.app._query_word("perf")):
		return
	set_seen()
	await first_page(fe)

## the page alone, to go on from
static func first_page(fe: FrontEnd) -> void:
	var was := fe.sheet.opened
	fe.sheet.open(PhotoBg.GEM_MAIN)
	fe.sheet.begin()
	while true:
		fe.sheet.page(page(fe, [["confirm", "Play"]]))
		if await fe.sheet.wait() in ["confirm", "escape", "start"]:
			break
	await fe.sheet.keys_up()
	if not was:
		fe.sheet.close()

static func seen(path := PATH) -> bool:
	var cfg := ConfigFile.new()
	return cfg.load(path) == OK and bool(cfg.get_value(SECTION, "how_to_play_seen", false))

static func set_seen(path := PATH) -> void:
	var cfg := ConfigFile.new()
	cfg.load(path)
	cfg.set_value(SECTION, "how_to_play_seen", true)
	SafeFile.write(path, cfg.encode_to_text().to_utf8_buffer())

## the guide, both pages. `lines` is the text of the second one
static func guide(fe: FrontEnd, lines: Array, photo := PhotoBg.GEM_MAIN) -> void:
	set_seen()
	var tab := 0
	var at := 0
	fe.sheet.begin()
	while true:
		var p := page(fe, [["page", TABS[1]], ["escape", "Back"]])
		if tab == 1:
			p = {"text": lines, "scroll": at, "hints": [["move", "Scroll"], ["page", TABS[0]], ["escape", "Back"]]}
		p.merge({"title": "How to play", "tabs": TABS, "tab": tab, "photo": photo}, true)
		fe.sheet.page(p)
		var a: String = await fe.sheet.wait()
		if fe.sheet.pointed["tab"] >= 0:
			tab = fe.sheet.pointed["tab"]
		match a:
			"north", "south":
				at = clampi(at + (-1 if a == "north" else 1), 0, maxi(0, lines.size() - fe.sheet.text_cap()))
			"prev", "next", "west", "east":
				tab = 1 - tab
			"escape":
				break
	await fe.sheet.keys_up()

static func page(fe: FrontEnd, hints: Array) -> Dictionary:
	var profile := profile_in_hand(fe.ui)
	return {"title": "How to play", "photo": PhotoBg.GEM_MAIN, "rows": rows(profile), "sel": -1, "w": 1010,
		"help": [HELP[0], HELP[1] % [ControllerProfiles.action_text(profile, "b"), ControllerProfiles.action_text(profile, "c")]],
		"hints": hints}

static func rows(profile: Dictionary) -> Array:
	return ROWS.map(func(a): return MenuSheet.row("Skate" if a == "skate" else ControllerProfiles.ACTION_LABELS[a],
		skate_text(profile) if a == "skate" else ControllerProfiles.action_text(profile, a)))

## the four directions in one word where they have one
static func skate_text(profile: Dictionary) -> String:
	var each := ControllerProfiles.DIRECTIONS.map(func(a): return ControllerProfiles.action_text(profile, a))
	if each.all(func(t): return t == each[0]):
		return each[0]
	if each == ["Up", "Down", "Left", "Right"]:
		return "Arrow keys"
	return " ".join(each)

## the profile of the device used last: the pad's own, else the first with keys
static func profile_in_hand(ui: Ui) -> Dictionary:
	var profiles := ControllerProfiles.load_with_pads()
	if ui.last_pad:
		var i = ControllerProfiles.pad_devices(profiles, ControllerProfiles.connected_pads()).find_key(ui.pad_device)
		if i != null:
			return profiles[i]
	return ControllerProfiles.keyboard_profile(profiles)
