extends RefCounted

## keyboard role: first profile with any key binding (raw_action uses this)
var profile: Dictionary = {}
var _alt_prev := false

static func _special_code(raw: int) -> int:
	if raw == MenuHub.UP:
		return KEY_UP
	if raw == MenuHub.DOWN:
		return KEY_DOWN
	if raw == MenuHub.LEFT:
		return KEY_LEFT
	if raw == MenuHub.RIGHT:
		return KEY_RIGHT
	if raw == MenuHub.ENTER:
		return KEY_ENTER
	if raw == MenuHub.ESC:
		return KEY_ESCAPE
	return 0

static func _raw_char_matches(b: Dictionary, raw: int) -> bool:
	var k := int(b.get("key", 0))
	if k == 0 or raw < 0x20 or raw >= 0x2500:
		return false
	if k == KEY_SPACE:
		return raw == 0x20
	var label := OS.get_keycode_string(k)
	return label.length() == 1 and label.to_lower() == String.chr(raw).to_lower()

static func default_action(code: int) -> String:
	if code == KEY_UP:
		return "north"
	if code == KEY_DOWN:
		return "south"
	if code == KEY_LEFT:
		return "west"
	if code == KEY_RIGHT:
		return "east"
	if code == KEY_ENTER or code == KEY_KP_ENTER:
		return "confirm"
	if code == KEY_ESCAPE:
		return "escape"
	return ""

## the menu's own meaning of a buffered key first: the arrows, Enter and Esc work in every menu
## whatever they do on the ice. Then the letters the player skates with move here too.
static func raw_action(p: Dictionary, raw: int) -> String:
	var code := _special_code(raw)
	if code != 0:
		return default_action(code)
	var uniq := ControllerProfiles.unique_actions(p)
	for a in ControllerProfiles.ACTIONS:
		if _raw_char_matches(uniq[a], raw):
			return a
	return ""

# ---------------------------------------------------------------------------------------------
# the keys of the menus beside those, and what every key is called
# ---------------------------------------------------------------------------------------------

## no profile takes these from the menus (ControllerProfiles._menu_events_for leaves them out)
const FIXED_KEYS := [KEY_UP, KEY_DOWN, KEY_LEFT, KEY_RIGHT, KEY_ENTER, KEY_KP_ENTER, KEY_ESCAPE]
## buffered key, its keycode, the action: only while the player has not bound the key to something
const EXTRA_KEYS := [
	[0x51, KEY_Q, "prev"], [0x71, KEY_Q, "prev"], [0x45, KEY_E, "next"], [0x65, KEY_E, "next"],
	[0x4900, KEY_PAGEUP, "prev"], [0x5100, KEY_PAGEDOWN, "next"], [9, KEY_TAB, "next"],
	[0x5300, KEY_DELETE, "special"], [0x5200, KEY_INSERT, "extra"], [0x20, KEY_SPACE, "start"],
]
## the pads' names of the same actions (ControllerProfiles.PAD_*)
const PAD_KEYS := {
	"ps": {"confirm": "Cross", "escape": "Circle", "special": "Triangle", "extra": "Square", "page": "L1/R1", "start": "Options"},
	"xbox": {"confirm": "A", "escape": "B", "special": "Y", "extra": "X", "page": "LB/RB", "start": "Menu"},
}

## no action of the profile has the key
static func unbound(p: Dictionary, code: int) -> bool:
	for b: Dictionary in ControllerProfiles.unique_actions(p).values():
		if int(b["key"]) == code:
			return false
	return true

## prev, next, special, extra or start for a buffered key that is none of raw_action's, "" none
static func extra_action(p: Dictionary, raw: int) -> String:
	for k in EXTRA_KEYS:
		if k[0] == raw and unbound(p, k[1]):
			return k[2]
	return ""

## What the key of a menu action is called: move, change, arrows, confirm, escape, special, extra,
## page (the two keys that turn it, with a / between them) or start. `kind` is the pad's in the
## player's hand, "" for the keyboard with the profile `p`. "" when the action has no key
static func key_name(a: String, p: Dictionary, kind := "") -> String:
	match a:
		"move":
			return "Up/Down"
		"change":
			return "Left/Right"
		"arrows":
			return "D-pad" if kind != "" else "Arrows"
	if PAD_KEYS.has(kind):
		return PAD_KEYS[kind][a]
	match a:
		"confirm":
			return "Enter"
		"escape":
			return "Esc"
		"page":
			if unbound(p, KEY_Q) and unbound(p, KEY_E):
				return "Q/E"
			return "PgUp/PgDn" if unbound(p, KEY_PAGEUP) and unbound(p, KEY_PAGEDOWN) else ""
		"start":
			return "Space" if unbound(p, KEY_SPACE) else ""
		"special", "extra":
			# the player's own B and A keys, which the menus hear as menu_b and menu_a
			var b: Dictionary = ControllerProfiles.unique_actions(p)["b" if a == "special" else "a"]
			if int(b["key"]) != 0 and not int(b["key"]) in FIXED_KEYS:
				return ControllerProfiles.binding_text({"key": b["key"], "positional": b["positional"]})
			var free := KEY_DELETE if a == "special" else KEY_INSERT
			return ("Del" if a == "special" else "Ins") if unbound(p, free) else ""
	return ""

static func direction_for(p: Dictionary, dpad: Dictionary, axis: Vector2) -> int:
	var actions := ControllerProfiles.unique_actions(p)
	var up := bool(dpad.get(JOY_BUTTON_DPAD_UP, false))
	var down := bool(dpad.get(JOY_BUTTON_DPAD_DOWN, false))
	var left := bool(dpad.get(JOY_BUTTON_DPAD_LEFT, false))
	var right := bool(dpad.get(JOY_BUTTON_DPAD_RIGHT, false))
	var claims := {}
	for a in ControllerProfiles.ACTIONS:
		var j := int((actions[a] as Dictionary).get("joy", -1))
		if j >= 0 and not claims.has(j):
			claims[j] = a
	if up and claims.has(JOY_BUTTON_DPAD_UP) and str(claims[JOY_BUTTON_DPAD_UP]) != "north":
		up = false
	if down and claims.has(JOY_BUTTON_DPAD_DOWN) and str(claims[JOY_BUTTON_DPAD_DOWN]) != "south":
		down = false
	if left and claims.has(JOY_BUTTON_DPAD_LEFT) and str(claims[JOY_BUTTON_DPAD_LEFT]) != "west":
		left = false
	if right and claims.has(JOY_BUTTON_DPAD_RIGHT) and str(claims[JOY_BUTTON_DPAD_RIGHT]) != "east":
		right = false
	if axis.y < -0.5:
		up = true
	if axis.y > 0.5:
		down = true
	if axis.x < -0.5:
		left = true
	if axis.x > 0.5:
		right = true
	if up:
		return 0
	if down:
		return 1
	if left:
		return 2
	if right:
		return 3
	return -1

func configure(profiles: Array) -> void:
	profile = ControllerProfiles.menu_keyboard_profile(profiles)
	_alt_prev = Input.is_action_pressed("menu_alt_esc")

## the direction held on one pad (0 up, 1 down, 2 left, 3 right, -1 none); an empty profile
## claims no D-pad button, which is the fixed menu layout
static func held_direction(p: Dictionary, pad: int) -> int:
	var dpad := {}
	for b in [JOY_BUTTON_DPAD_UP, JOY_BUTTON_DPAD_DOWN, JOY_BUTTON_DPAD_LEFT, JOY_BUTTON_DPAD_RIGHT]:
		dpad[b] = Input.is_joy_button_pressed(pad, b)
	return direction_for(p, dpad, Vector2(Input.get_joy_axis(pad, JOY_AXIS_LEFT_X),
		Input.get_joy_axis(pad, JOY_AXIS_LEFT_Y)))

## the steps of a held direction: the first at once, then after a pause at a steady pace, like a
## keyboard's repeat
class Steps:
	const FIRST := 0.40
	const NEXT := 0.11
	var _dir := -1
	var _left := 0.0

	## a frame with `dir` held (-1 none): the direction to step in now, -1 none
	func feed(dir: int, delta: float) -> int:
		if dir != _dir:
			_dir = dir
			_left = FIRST
			return dir
		if dir < 0:
			return -1
		_left -= delta
		if _left > 0.0:
			return -1
		_left = maxf(_left + NEXT, 0.0)   # (a long frame is not made up for)
		return dir

	## `dir` is held but was meant for something else: no step until it changes
	func hold(dir: int) -> void:
		_dir = dir
		_left = INF

const BUTTON_NAMES := {
	"ps": {JOY_BUTTON_LEFT_SHOULDER: "L1", JOY_BUTTON_RIGHT_SHOULDER: "R1", JOY_BUTTON_START: "Options",
		JOY_BUTTON_BACK: "Create", JOY_BUTTON_LEFT_STICK: "L3", JOY_BUTTON_RIGHT_STICK: "R3"},
	"xbox": {JOY_BUTTON_LEFT_SHOULDER: "LB", JOY_BUTTON_RIGHT_SHOULDER: "RB", JOY_BUTTON_START: "Menu",
		JOY_BUTTON_BACK: "View", JOY_BUTTON_LEFT_STICK: "Left stick", JOY_BUTTON_RIGHT_STICK: "Right stick"},
}
const DPAD_NAMES := {JOY_BUTTON_DPAD_UP: "D-pad up", JOY_BUTTON_DPAD_DOWN: "D-pad down",
	JOY_BUTTON_DPAD_LEFT: "D-pad left", JOY_BUTTON_DPAD_RIGHT: "D-pad right"}
static var _legend_keys: RegEx = null

## a pad button as its player knows it, "Joy 3" when that is not known
static func button_name(button: int, kind: String) -> String:
	if PAD_KEYS.has(kind):
		var at := [JOY_BUTTON_A, JOY_BUTTON_B, JOY_BUTTON_X, JOY_BUTTON_Y].find(button)
		if at >= 0:
			return PAD_KEYS[kind][["confirm", "escape", "extra", "special"][at]]
		if BUTTON_NAMES[kind].has(button):
			return BUTTON_NAMES[kind][button]
		if DPAD_NAMES.has(button):
			return DPAD_NAMES[button]
	return "Joy %d" % button

const LETTERS := "ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789 -.'"
const DIGITS := "0123456789"

## a text typed with a pad's direction keys: up and down turn the last letter, right adds one and
## left takes it away. A letter after another one is a small one, as in a name.
static func pad_text(text: String, key: int, most: int, wheel := LETTERS) -> String:
	if key == MenuHub.LEFT:
		return text.left(-1)
	var turned := ""
	if key == MenuHub.RIGHT or (text.is_empty() and key in [MenuHub.UP, MenuHub.DOWN]):
		if text.length() >= most:
			return text
		turned = wheel[0]
	elif key in [MenuHub.UP, MenuHub.DOWN]:
		var at := wheel.find(text.right(1).to_upper())
		turned = wheel[posmod(at + (1 if key == MenuHub.UP else -1), wheel.length())] if at >= 0 else wheel[0]
		text = text.left(-1)
	else:
		return text
	var before := text.right(1)
	return text + (turned.to_lower() if before.to_upper() != before.to_lower() else turned)

## which names the buttons of a pad have, by its model name
static func kind_of(pad_name: String) -> String:
	var n := pad_name.to_lower()
	if not n.contains("xbox"):
		for s in ["sony", "playstation", "dualsense", "dualshock", "ps3", "ps4", "ps5", "wireless controller"]:
			if n.contains(s):
				return "ps"
	return "xbox"

## a legend with the keys named as the buttons of a pad (Ui.pad_kind); a kind without names leaves
## it alone. One pass: the "A" that is an Xbox pad's confirm must not then be read as the A button.
## "Enter" before a word is the verb ("Enter menu").
static func hint(text: String, kind: String) -> String:
	if not PAD_KEYS.has(kind):
		return text
	if _legend_keys == null:
		_legend_keys = RegEx.create_from_string("\\b(?:C/Enter/X/Esc|C/Enter/Esc|C/X/Esc|C/Enter|A/Enter|X/Esc|Esc/X"
			+ "|A/Tab(?=:)|Enter(?! \\w)|Esc|[ABCX](?=:))\\b")
	var names: Dictionary = PAD_KEYS[kind]
	var out := ""
	var at := 0
	for m in _legend_keys.search_all(text):
		var t := m.get_string()
		var buttons := PackedStringArray()
		if t.contains("Enter") or t.begins_with("C"):
			buttons.append(names["confirm"])
		if t.contains("Esc") or t.ends_with("X"):
			buttons.append(names["escape"])
		if buttons.is_empty():
			buttons.append(names["extra"] if t.begins_with("A") else names["special"])
		out += text.substr(at, m.get_start() - at) + "/".join(buttons)
		at = m.get_end()
	return out + text.substr(at)

func poll_alt_esc() -> bool:
	var cur := Input.is_action_pressed("menu_alt_esc")
	var edge := cur and not _alt_prev
	_alt_prev = cur
	return edge
