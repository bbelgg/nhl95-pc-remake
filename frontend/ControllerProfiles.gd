class_name ControllerProfiles
extends RefCounted
## Named controller profiles: keyboard + gamepad bindings for the nine gameplay
## actions, persisted in user://keys.cfg. A profile also owns the physical pad
## whose buttons were captured into it; the saved identity (GUID/model metadata)
## is resolved to a runtime device id for the current session, never stored as a
## device id. Gameplay profiles are applied onto the shared p1_*/p2_* InputMap
## actions for matches. The first profile with keyboard bindings supplies menu
## keys. Gamepads need no profile in the menus: every pad with a known mapping has
## the fixed PAD_* layout; only a pad without one uses the bindings of the first
## profile owning a pad or button binding.
##
## Naming: the menu labels follow the Genesis buttons (A dump/hook, B pass/switch,
## C/X shot), but the engine's p1_*/p2_* wires predate the menu and mean pass (a),
## shot (b), dump/hook (c) — see Controls.read and Sim.control_player. wire_suffix
## bridges the two; do not "fix" gameplay by swapping bindings elsewhere.

const MenuInput := preload("res://ui/MenuInput.gd")
const SafeFile := preload("res://loaders/SafeFile.gd")
const PATH := "user://keys.cfg"

## logical actions in configuration-screen order: skate N/S/W/E, then A/B/C/X,
## then the alternative Esc pause/back alias
const ACTIONS := ["north", "south", "west", "east", "a", "b", "c", "x", "alt_esc"]
const DIRECTIONS := ["north", "south", "west", "east"]

## menu transport actions (split keyboard/gamepad masters): a/b/c/x plus alt_esc. FrontMenu
## polls these actions; menu directions are handled by MenuInput.
const MENU_ACTIONS := ["menu_a", "menu_b", "menu_c", "menu_x", "menu_alt_esc"]

## the menus' own gamepad layout, by the place of the button and the same on every pad with a
## known mapping: the gameplay bindings are free to differ, and a pad nobody set up works too.
## Confirm and back are the keyboard's Enter and Esc (Ui._input) and so have no menu action: on
## menu_c/menu_x as well one press would count twice.
const PAD_CONFIRM := JOY_BUTTON_A      # bottom, Cross
const PAD_BACK := JOY_BUTTON_B         # right, Circle
const PAD_MENU_A := JOY_BUTTON_X       # left, Square
const PAD_MENU_B := JOY_BUTTON_Y       # top, Triangle
const PAD_ALT_ESC := JOY_BUTTON_START
## the buttons whose meaning in the menus no profile changes
const PAD_FIXED := [PAD_CONFIRM, PAD_BACK, PAD_MENU_A, PAD_MENU_B,
	JOY_BUTTON_DPAD_UP, JOY_BUTTON_DPAD_DOWN, JOY_BUTTON_DPAD_LEFT, JOY_BUTTON_DPAD_RIGHT]
const ALL_PADS := -1                   # InputMap: the event of any device

## what the player does, then what it is for: the Controllers page and How to play. The letters of
## the original's three buttons are the ids alone, a key is always shown by its own name
const ACTION_LABELS := {
	"north": "Skate up",
	"south": "Skate down",
	"west": "Skate left",
	"east": "Skate right",
	"a": "Dump the puck, hook",
	"b": "Pass, switch player",
	"c": "Shoot, body check",
	"x": "Shoot, get ready for a one-timer",
	"alt_esc": "Pause",
}
const ACTION_HELP := {
	"north": "Also aims a pass or a shot.",
	"south": "Also aims a pass or a shot.",
	"west": "Also aims a pass or a shot.",
	"east": "Also aims a pass or a shot.",
	"a": "With the puck: a tap dumps it, holding it changes the line when Line changes is On. While a shot winds up: a fake. Without the puck: hook or poke at the player who has it.",
	"b": "With the puck: pass the way you steer. Without it: take over the player nearest to the puck.",
	"c": "With the puck: shoot the way you steer, harder the longer you hold it. Without it: a burst of speed into a body check.",
	"x": "With the puck: shoot. Without it: wait two seconds for a pass and shoot it at once.",
	"alt_esc": "Another key for the pause menu. Esc always works too.",
}

## default D-pad movement supplied for a profile's associated pad
const DIR_BUTTONS := {
	"north": JOY_BUTTON_DPAD_UP,
	"south": JOY_BUTTON_DPAD_DOWN,
	"west": JOY_BUTTON_DPAD_LEFT,
	"east": JOY_BUTTON_DPAD_RIGHT,
}
const DIR_AXES := {
	"north": [JOY_AXIS_LEFT_Y, -1.0],
	"south": [JOY_AXIS_LEFT_Y, 1.0],
	"west": [JOY_AXIS_LEFT_X, -1.0],
	"east": [JOY_AXIS_LEFT_X, 1.0],
}

## one binding: keyboard keycode (0 = none), whether it matches by labelled key
## (false = positional, like the project.godot defaults), gamepad button (-1 = none)
static func blank_binding() -> Dictionary:
	return {"key": 0, "positional": false, "joy": -1}

## a blank physical-pad association: no saved runtime device id, only identity
## metadata. `assigned` is persisted; the rest is display/resolution metadata.
static func blank_pad() -> Dictionary:
	return {
		"assigned": false,
		"guid": "",
		"name": "",
		"raw_name": "",
		"vendor_id": 0,
		"product_id": 0,
	}

static func default_profile(name: String) -> Dictionary:
	var p := {"name": name, "actions": {}, "pad": blank_pad()}
	for a in ACTIONS:
		(p["actions"] as Dictionary)[a] = blank_binding()
	return p

## the keyboard keys a new player starts with, by place on the keyboard: the project's own keys
## (project.godot p1_*), by the logical action
const STARTER_KEYS := {"north": KEY_UP, "south": KEY_DOWN, "west": KEY_LEFT, "east": KEY_RIGHT,
	"a": KEY_Z, "b": KEY_X, "c": KEY_C, "x": KEY_V}

## nobody has set up any controller yet: without a key or a pad in any profile neither the menus
## nor a match could be played, so the first profile gets the starter keys. True when it did
static func seed_starter(profiles: Array) -> bool:
	if profiles.is_empty() or profiles.any(func(p): return has_key_bindings(p) or has_gamepad_bindings(p)):
		return false
	_give_starter_keys(profiles[0])
	return true

static func _give_starter_keys(p: Dictionary) -> void:
	for a in STARTER_KEYS:
		(p["actions"] as Dictionary)[a] = {"key": STARTER_KEYS[a], "positional": true, "joy": -1}

## no other profile plays with any of the starter keys, so a new one can have them
static func starter_keys_free(profiles: Array) -> bool:
	return not profiles.any(func(p): return unique_actions(p).values().any(
		func(b): return int(b["key"]) in STARTER_KEYS.values()))

## a profile as a new one: a pad's buttons by place (PAD_PLAY), else the starter keys
static func reset_profile(p: Dictionary) -> void:
	p["actions"] = default_profile("")["actions"]
	if not pad_is_assigned(p.get("pad", blank_pad())):
		_give_starter_keys(p)
		return
	for a in PAD_PLAY:
		(p["actions"] as Dictionary)[a]["joy"] = PAD_PLAY[a]

## the keys on the ice of a player who has none of their own: the first profile's with any, else
## the starter keys (every profile is a pad's)
static func keyboard_profile(profiles: Array) -> Dictionary:
	var p := menu_keyboard_profile(profiles)
	if p.is_empty():
		p = default_profile("Keyboard")
		_give_starter_keys(p)
	return p

## of the players' profiles (indexes in `profiles`), which player gets the keyboard because their
## pad is not here: the first such one, unless a player's own profile has keys. -1 nobody
static func stranded_player(profiles: Array, chosen: Array, devices: Dictionary) -> int:
	if chosen.any(func(i): return i >= 0 and has_key_bindings(profiles[i])):
		return -1
	for n in chosen.size():
		if not devices.has(chosen[n]):
			return n
	return -1

## the playing buttons of a pad nobody has set up, by place: pass and shoot under the thumb, the
## rest above them (the Genesis row A B C is Square, Cross, Circle)
const PAD_PLAY := {"a": JOY_BUTTON_X, "b": JOY_BUTTON_A, "c": JOY_BUTTON_B, "x": JOY_BUTTON_Y}
const PAD_NAME_MAX := 16

## a name for the profile of a pad: its model without the words that say nothing. No comma: the
## file lists the names with them.
static func pad_label(info: Dictionary, profiles: Array) -> String:
	var base := str(info.get("name", "")).replace(",", " ").replace("]", " ")
	for word in ["Wireless", "Controller", "Gamepad"]:
		base = base.replacen(word, "")
	base = " ".join(base.split(" ", false)).left(PAD_NAME_MAX).strip_edges()
	if base.is_empty() or base == "CPU":
		base = "Gamepad"
	var out := base
	var n := 2
	while index_of(profiles, out) >= 0:
		out = "%s %d" % [base, n]
		n += 1
	return out

## a profile of its own for each of `pads` (device_info with "device") that no profile owns, so that
## its player can take a side at once. True when any was added
static func adopt_pads(profiles: Array, pads: Array) -> bool:
	var owned := pad_devices(profiles, pads).values()
	var added := false
	for info in pads:
		if int(info["device"]) in owned or not pad_is_assigned(info):
			continue
		var p := default_profile(pad_label(info, profiles))
		for a in PAD_PLAY:
			(p["actions"] as Dictionary)[a]["joy"] = PAD_PLAY[a]
		for k in p["pad"]:
			p["pad"][k] = info.get(k, p["pad"][k])
		profiles.append(p)
		added = true
	return added

## the profiles with those of newly connected pads, which are saved. A pad without a known mapping
## stays out: nobody can tell which of its buttons is where, so its player has to set it up.
static func load_with_pads(path: String = PATH) -> Array:
	var profiles := load_all(path)
	var pads := connected_pads()
	var renamed := refresh_names(profiles, pads)
	if adopt_pads(profiles, pads.filter(func(i): return not pad_is_raw(int(i["device"])))) or renamed:
		save_all(profiles, path)
	return profiles

## capture the running InputMap as a profile. This is an explicit diagnostic
## helper, not the profile loader: new profiles are blank and never import stock
## project.godot mappings.
static func capture(prefix: String, name: String) -> Dictionary:
	var p := default_profile(name)
	for a in ACTIONS:
		var b := blank_binding()
		for e in InputMap.action_get_events(prefix + "_" + action_suffix(a)):
			if e is InputEventKey:
				var k := e as InputEventKey
				if k.physical_keycode != 0:
					b["key"] = k.physical_keycode
					b["positional"] = true
				elif k.keycode != 0:
					b["key"] = k.keycode
					b["positional"] = false
			elif e is InputEventJoypadButton:
				b["joy"] = (e as InputEventJoypadButton).button_index
		(p["actions"] as Dictionary)[a] = b
	return p

## logical action -> gameplay wire suffix. Skate actions drive up/down/left/right;
## the buttons are rotated relative to their letters: wire "a" is pass/switch
## (control byte 0x10), "b" is shot/bodycheck (0x20), "c" is dump/hook (0x40),
## and "x" shares the C dispatch (0x40) on its own wire for future divergence.
## alt_esc has its own per-player action (pause alias, not a gameplay wire).
static func wire_suffix(a: String) -> String:
	match a:
		"north":
			return "up"
		"south":
			return "down"
		"west":
			return "left"
		"east":
			return "right"
		"a":
			return "c"
		"b":
			return "a"
		"c":
			return "b"
	return a

## logical action -> InputMap action suffix (skate actions drive up/down/left/right)
static func action_suffix(a: String) -> String:
	return wire_suffix(a)

## player action name for a logical profile action
static func player_action(player: int, a: String) -> String:
	var prefix := "p1_" if player == 0 else "p2_"
	return prefix + wire_suffix(a)

## whether a pad record names a physical controller (legacy records may only
## carry the old GUID/model fields)
static func pad_is_assigned(pad: Dictionary) -> bool:
	if bool(pad.get("assigned", false)):
		return true
	return not str(pad.get("guid", "")).is_empty() \
		or not str(pad.get("raw_name", "")).is_empty() \
		or not str(pad.get("name", "")).is_empty()

## what Godot knows of every pad in a browser that uses the standard layout: one id and one name
const WEB_GUID := "standard"
const WEB_NAME := "Standard Gamepad Mapping"
static var _web_id: RegEx = null

## the model name of a connected pad; in a browser from the browser itself
static func joy_name(device: int) -> String:
	if OS.has_feature("web"):
		var nav = JavaScriptBridge.get_interface("navigator")   # no eval: the site's CSP forbids it
		var pad = nav.getGamepads().at(device) if nav != null else null
		if pad != null and web_pad_name(str(pad.id)) != "":
			return web_pad_name(str(pad.id))
	return Input.get_joy_name(device)

## the model in a browser's Gamepad.id: "DualSense Wireless Controller (STANDARD GAMEPAD Vendor: 054c
## Product: 0ce6)" in Chrome, "054c-0ce6-DualSense Wireless Controller" in Firefox, "... Extended
## Gamepad" in Safari
static func web_pad_name(id: String) -> String:
	if _web_id == null:
		_web_id = RegEx.create_from_string("^[0-9a-fA-F]{1,4}-[0-9a-fA-F]{1,4}-|\\s*\\(.*$|\\s+Extended Gamepad$")
	return _web_id.sub(id, "", true).strip_edges()

## the pads' names as they are known now, into the profiles that have them: one saved in a browser
## before joy_name knew the models says WEB_NAME, and so does the name it was given. True when any changed
static func refresh_names(profiles: Array, pads: Array) -> bool:
	var devices := pad_devices(profiles, pads)
	var changed := false
	for i in devices:
		var pad: Dictionary = profiles[i]["pad"]
		var info: Dictionary = pads.filter(func(p): return int(p["device"]) == devices[i])[0]
		if str(pad["name"]) != WEB_NAME or str(info["name"]) == WEB_NAME:
			continue
		pad["name"] = info["name"]
		if str(profiles[i]["name"]).begins_with("Standard Mapping"):
			profiles[i]["name"] = pad_label(info, profiles)
		changed = true
	return changed

## identity record of a currently connected device: no runtime id is stored
static func device_info(device: int) -> Dictionary:
	var out := blank_pad()
	if device < 0:
		return out
	out["assigned"] = true
	out["guid"] = Input.get_joy_guid(device)
	out["name"] = joy_name(device)
	if Input.has_method("get_joy_info"):
		var info: Dictionary = Input.get_joy_info(device)
		out["raw_name"] = str(info.get("raw_name", ""))
		out["vendor_id"] = int(info.get("vendor_id", 0))
		out["product_id"] = int(info.get("product_id", 0))
	return out

## the model name used when GUIDs are absent (raw driver name first)
static func _pad_model(pad: Dictionary) -> String:
	var raw := str(pad.get("raw_name", ""))
	if not raw.is_empty():
		return raw
	return str(pad.get("name", ""))

## two saved/connected identities describe the same physical pad. Identical
## controllers intentionally compare equal; callers must treat multiple matches
## as ambiguous rather than guessing by connection order.
static func same_pad(a: Dictionary, b: Dictionary) -> bool:
	if not pad_is_assigned(a) or not pad_is_assigned(b):
		return false
	var ga := str(a.get("guid", ""))
	var gb := str(b.get("guid", ""))
	if ga == WEB_GUID and gb == WEB_GUID:
		# (the id says nothing: the models, as far as both are known)
		var names := [str(a.get("name", "")), str(b.get("name", ""))]
		return names[0] == names[1] or WEB_NAME in names
	if not ga.is_empty() and not gb.is_empty():
		return ga == gb
	var ma := _pad_model(a)
	var mb := _pad_model(b)
	if not ma.is_empty() and not mb.is_empty():
		return ma == mb
	var va := int(a.get("vendor_id", 0))
	var vb := int(b.get("vendor_id", 0))
	var pa := int(a.get("product_id", 0))
	var pb := int(b.get("product_id", 0))
	return va != 0 and va == vb and pa == pb

## resolve a profile's saved identity against a list of connected device info
## records ({device, guid, name, ...}). Exactly one match is required; zero or
## multiple (identical pads) return -1, leaving keyboard input usable.
static func resolve_pad_in(p: Dictionary, pads: Array) -> int:
	var pad: Dictionary = p.get("pad", blank_pad())
	if not pad_is_assigned(pad):
		return -1
	var found := -1
	for d in pads:
		var info: Dictionary = d
		if same_pad(pad, info):
			if found >= 0:
				return -1
			found = int(info.get("device", -1))
	return found

static func connected_pads() -> Array:
	var pads: Array = []
	for j in Input.get_connected_joypads():
		var info := device_info(j)
		info["device"] = j
		pads.append(info)
	return pads

## which pad each profile has: index in `profiles` -> device. Two pads of one model cannot be told
## apart, so they go to their profiles in order; the players see on the matchup which one is whose.
static func pad_devices(profiles: Array, pads: Array) -> Dictionary:
	var out := {}
	for i in profiles.size():
		for info in pads:
			if not int(info["device"]) in out.values() and same_pad(profiles[i].get("pad", blank_pad()), info):
				out[i] = int(info["device"])
				break
	return out

## resolve the profile-owned pad to a runtime device for this session: among the saved profiles, or
## for one that is not saved by its identity alone
static func resolve_pad_device(p: Dictionary) -> int:
	var pads := connected_pads()
	if pads.is_empty() or not pad_is_assigned(p.get("pad", blank_pad())):
		return -1
	var profiles := load_all()
	var i := index_of(profiles, str(p.get("name", "")))
	if i >= 0 and same_pad(profiles[i]["pad"], p["pad"]):
		return int(pad_devices(profiles, pads).get(i, -1))
	return resolve_pad_in(p, pads)

## copy of a profile's actions with duplicate key/button claims removed. The
## first action in ACTIONS order wins, which is the menu master's legacy rule.
static func unique_actions(p: Dictionary) -> Dictionary:
	var out := {}
	var keys := {}
	var joys := {}
	for a in ACTIONS:
		var src: Dictionary = (p.get("actions", {}) as Dictionary).get(a, blank_binding())
		var b: Dictionary = blank_binding()
		b["key"] = int(src.get("key", 0))
		b["positional"] = bool(src.get("positional", false))
		b["joy"] = int(src.get("joy", -1))
		if int(b["key"]) != 0:
			var k := int(b["key"])
			if keys.has(k):
				b["key"] = 0
				b["positional"] = false
			else:
				keys[k] = a
		if int(b["joy"]) >= 0:
			var j := int(b["joy"])
			if joys.has(j):
				b["joy"] = -1
			else:
				joys[j] = a
		out[a] = b
	return out

## first action claiming each gamepad button (for D-pad default suppression)
static func button_claims(p: Dictionary) -> Dictionary:
	var out := {}
	for a in ACTIONS:
		var b: Dictionary = (unique_actions(p) as Dictionary).get(a, blank_binding())
		var j := int(b.get("joy", -1))
		if j >= 0 and not out.has(j):
			out[j] = a
	return out

## whether a profile supplies menu keyboard bindings (any bound key)
static func has_key_bindings(p: Dictionary) -> bool:
	for a in ACTIONS:
		var b: Dictionary = (p.get("actions", {}) as Dictionary).get(a, blank_binding())
		if int(b.get("key", 0)) != 0:
			return true
	return false

## whether a profile owns a menu gamepad: an associated pad or any bound button.
## A pad association alone is enough, so an empty button map still supplies the
## profile's D-pad/left-stick navigation.
static func has_gamepad_bindings(p: Dictionary) -> bool:
	if pad_is_assigned((p.get("pad", blank_pad()) as Dictionary)):
		return true
	for a in ACTIONS:
		var b: Dictionary = (p.get("actions", {}) as Dictionary).get(a, blank_binding())
		if int(b.get("joy", -1)) >= 0:
			return true
	return false

## The menu keyboard master is the first (topmost) profile that binds any key;
## the menu gamepad master is the first profile that owns a pad or binds any
## button. They may be the same profile, or keyboard-only and gamepad-only
## profiles can contribute together. Empty when no profile supplies that role.
static func menu_keyboard_profile(profiles: Array) -> Dictionary:
	for p in profiles:
		if has_key_bindings(p):
			return p
	return {}

static func menu_gamepad_profile(profiles: Array) -> Dictionary:
	for p in profiles:
		if has_gamepad_bindings(p):
			return p
	return {}

## the effective menu bindings for the keyboard role (directions, confirm/back
## and the A/B/C/X/alt-Esc transport keys). Kept for callers that only need the
## keyboard half; gamepad menu events are built separately.
static func menu_bindings(profiles: Array) -> Dictionary:
	return unique_actions(menu_keyboard_profile(profiles))

static func _key_event(b: Dictionary) -> InputEventKey:
	var k := InputEventKey.new()
	if bool(b.get("positional", false)):
		k.physical_keycode = int(b.get("key", 0))
	else:
		k.keycode = int(b.get("key", 0))
	k.pressed = true
	return k

static func _joy_button(button: int, device: int) -> InputEventJoypadButton:
	var j := InputEventJoypadButton.new()
	j.device = device
	j.button_index = button
	j.pressed = true
	return j

static func _joy_motion(axis: int, value: float, device: int) -> InputEventJoypadMotion:
	var m := InputEventJoypadMotion.new()
	m.device = device
	m.axis = axis
	m.axis_value = value
	return m

## events for one player, resolved against an explicit runtime device (pure:
## tests can inspect routing without a physical controller). Direction actions
## always get left-stick movement; D-pad defaults are added unless the profile
## claims that D-pad button for another action.
static func player_events(p: Dictionary, player: int, device: int) -> Dictionary:
	var out := {}
	var claims := button_claims(p)
	var actions: Dictionary = p.get("actions", {})
	for a in ACTIONS:
		var b: Dictionary = actions.get(a, blank_binding())
		var evs: Array = []
		if int(b.get("key", 0)) != 0:
			evs.append(_key_event(b))
		if int(b.get("joy", -1)) >= 0 and device >= 0:
			evs.append(_joy_button(int(b["joy"]), device))
		if a in DIRECTIONS and device >= 0:
			var btn: int = DIR_BUTTONS[a]
			var claim := str(claims.get(btn, ""))
			if claim.is_empty():
				evs.append(_joy_button(btn, device))
			# claim == a: the explicit profile binding already added it
			# claim is another action: suppress this direction's D-pad default
			var axis: Array = DIR_AXES[a]
			evs.append(_joy_motion(int(axis[0]), float(axis[1]), device))
		out[player_action(player, a)] = evs
	return out

## events for one side of the menu transport; no system gamepad A/B/C/X defaults
## and no gamepad directions here (Ui/MenuInput handle those). A negative device
## suppresses the gamepad half, leaving only keyboard events.
static func _menu_events_for(p: Dictionary, device: int, with_keys: bool = true) -> Dictionary:
	var out := {}
	var uniq := unique_actions(p)
	for a in ["a", "b", "c", "x", "alt_esc"]:
		var b: Dictionary = uniq.get(a, blank_binding())
		var evs: Array = []
		# (an arrow, Enter or Esc keeps its own meaning in the menus: both would be one press too many)
		if with_keys and int(b.get("key", 0)) != 0 and not int(b["key"]) in MenuInput.FIXED_KEYS:
			evs.append(_key_event(b))
		if int(b.get("joy", -1)) >= 0 and device >= 0:
			evs.append(_joy_button(int(b["joy"]), device))
		out["menu_" + a] = evs
	return out

## a connected pad Godot has no mapping for: its button numbers say nothing about their places, so
## the fixed layout cannot be used. (An event of a device that is not connected is a made one.)
static func pad_is_raw(device: int) -> bool:
	return Input.get_connected_joypads().has(device) and not Input.is_joy_known(device)

## the gamepad half of the menu transport: the fixed layout on every pad, so one plugged in later
## works at once. `device` is the pad of the first gamepad profile (-1 none), `raw` whether it has
## no known mapping: such a pad keeps the profile's own bindings.
static func pad_menu_events(profiles: Array, device: int, raw: bool) -> Dictionary:
	var pad := menu_gamepad_profile(profiles)
	var own := _menu_events_for(pad, device, false)
	var out := own
	var pads: Array = [ALL_PADS]
	if raw:
		# an event for all devices would also be the raw pad's, whose button of that number may
		# mean something else: the known pads one by one
		pads = Array(Input.get_connected_joypads()).filter(func(j): return not pad_is_raw(j))
	else:
		out = {"menu_a": [], "menu_b": [], "menu_c": [], "menu_x": [], "menu_alt_esc": []}
		if not int((unique_actions(pad)["alt_esc"] as Dictionary)["joy"]) in PAD_FIXED:
			out["menu_alt_esc"] = own["menu_alt_esc"]
	# START pauses the match too: not when somebody plays with it
	var start_free := not profiles.any(func(p): return ACTIONS.any(func(a): return a != "alt_esc" \
		and int(((p.get("actions", {}) as Dictionary).get(a, {}) as Dictionary).get("joy", -1)) == PAD_ALT_ESC))
	for j in pads:
		out["menu_a"].append(_joy_button(PAD_MENU_A, j))
		out["menu_b"].append(_joy_button(PAD_MENU_B, j))
		if start_free:
			out["menu_alt_esc"].append(_joy_button(PAD_ALT_ESC, j))
	return out

## combined menu event map: keyboard events come from the first keyboard profile,
## gamepad events from the fixed layout (pad_menu_events).
static func menu_events_for(profiles: Array) -> Dictionary:
	var kb := menu_keyboard_profile(profiles)
	var pad := menu_gamepad_profile(profiles)
	var device := resolve_pad_device(pad) if not pad.is_empty() else -1
	var kb_ev := _menu_events_for(kb, -1)
	var pad_ev := pad_menu_events(profiles, device, pad_is_raw(device))
	var out := {}
	for key in kb_ev:
		out[key] = (kb_ev[key] as Array) + (pad_ev.get(key, []) as Array)
	# a keyboard-only or gamepad-only map still has every transport action
	for key in pad_ev:
		if not out.has(key):
			out[key] = pad_ev[key]
	return out

## single-profile helper retained for tests/diagnostics.
static func menu_events(p: Dictionary, device: int) -> Dictionary:
	return _menu_events_for(p, device)

static func _replace_events(act: String, events: Array) -> void:
	if not InputMap.has_action(act):
		return
	InputMap.action_erase_events(act)
	for e in events:
		InputMap.action_add_event(act, e)

## apply a profile's bindings onto a player's actions (prefix "p1_"/"p2_"): all
## keyboard/button/motion events are replaced, then profile keys and the
## profile-owned pad are added. Only that player's actions change.
static func apply_to_player(p: Dictionary, player: int) -> void:
	var device := resolve_pad_device(p)
	var events := player_events(p, player, device)
	for act in events:
		_replace_events(str(act), events[act])

## the profile of the second player when only the first one's is known (GAME.SET keeps how many play,
## not with what): a pad's, one connected (`devices`: pad_devices) before one that is not, else one
## with keys. "" when there is none: two players cannot share a controller
static func other_profile(profiles: Array, taken: String, devices: Dictionary) -> String:
	var best := ""
	var most := 0
	for i in profiles.size():
		var p: Dictionary = profiles[i]
		if str(p["name"]) == taken:
			continue
		var worth := 3 if devices.has(i) else (2 if pad_is_assigned(p.get("pad", blank_pad())) else (1 if has_key_bindings(p) else 0))
		if worth > most:
			most = worth
			best = str(p["name"])
	return best

## what else moves the only human of a match: every other pad with its own profile's buttons, and the
## keyboard when their profile has no keys. Nobody else is there to want them, and a player who
## picks up another controller should not have to look for a setting first.
static func spare_events(profiles: Array, chosen: int, player: int, devices: Dictionary) -> Dictionary:
	var out := {}
	var add := func(p: Dictionary, device: int, keys: bool) -> void:
		var events := player_events(p, player, device)
		for act in events:
			out[act] = out.get(act, []) + events[act].filter(func(e): return (e is InputEventKey) == keys)
	for i in devices:
		if i != chosen:
			add.call(profiles[i], devices[i], false)
	if chosen < 0 or not has_key_bindings(profiles[chosen]):
		add.call(keyboard_profile(profiles), -1, true)
	return out

static func apply_spare(profiles: Array, chosen: int, player: int) -> void:
	_add_events(spare_events(profiles, chosen, player, pad_devices(profiles, connected_pads())))

static func _add_events(events: Dictionary) -> void:
	for act in events:
		if InputMap.has_action(act):
			for e in events[act]:
				InputMap.action_add_event(act, e)

## two players: the keyboard to the one whose pad is not here, if it is free
static func apply_stranded(profiles: Array, chosen: Array) -> void:
	var n := stranded_player(profiles, chosen, pad_devices(profiles, connected_pads()))
	if n >= 0:
		_add_events(player_events(keyboard_profile(profiles), n, -1))

## apply the combined menu transport (menu_a/b/c/x and menu_alt_esc): keyboard
## events from the first keyboard profile, gamepad events from the fixed layout.
## Other players' wires and the gameplay wires are untouched.
static func apply_menu(profiles: Array) -> void:
	if profiles.is_empty():
		return
	var events := menu_events_for(profiles)
	for act in events:
		_replace_events(str(act), events[act])

## human-readable binding for display ("Up", "ö", "Cross", "-"); `kind` is the pad's
## (MenuInput.kind_of), "" for one whose buttons only have numbers
static func binding_text(b: Dictionary, kind := "") -> String:
	var joy := MenuInput.button_name(int(b.get("joy", -1)), kind)
	if int(b.get("joy", -1)) >= 0 and int(b.get("key", 0)) == 0:
		return joy
	if int(b.get("key", 0)) != 0:
		var s := key_text(int(b["key"]), bool(b.get("positional", false)))
		if int(b.get("joy", -1)) >= 0:
			return "%s/%s" % [s, joy]
		return s
	return "-"

## a key by what is printed on it: one bound by its place (the starter keys) is another letter on
## another country's keyboard
static func key_text(key: int, positional := false) -> String:
	if positional and OS.get_name() in ["macOS", "Windows", "Linux"] and DisplayServer.get_name() != "headless":
		var printed := DisplayServer.keyboard_get_label_from_physical(key)
		if printed != KEY_NONE:
			key = printed
	var s := OS.get_keycode_string(key)
	return s if s != "" else "?%d" % key

## the key or button of an action as this player has it on the ice, also of those that work without
## a binding: a pad's stick, and its START and the Esc key as the pause
static func action_text(p: Dictionary, a: String) -> String:
	var pad: Dictionary = p.get("pad", blank_pad())
	var has_pad := pad_is_assigned(pad)
	var kind := MenuInput.kind_of(str(pad["name"])) if has_pad else ""
	var own := binding_text((p.get("actions", {}) as Dictionary).get(a, {}), kind)
	if own != "-":
		return own
	if a in DIRECTIONS and has_pad:
		return "Stick, D-pad"     # (player_events)
	if a == "alt_esc" and not (has_pad and button_claims(p).has(PAD_ALT_ESC)):
		return MenuInput.button_name(PAD_ALT_ESC, kind) if has_pad else "Esc"
	return own

## load profiles. A missing/corrupt/empty file starts two profiles, the first with the starter
## keys, the second blank; so does a file in which nothing was ever set up. Other keys.cfg files
## load unchanged, with missing alt_esc/pad fields defaulting safely.
static func load_all(path: String = PATH) -> Array:
	var out: Array = []
	var cfg := ConfigFile.new()
	if cfg.load(path) == OK:
		var order: PackedStringArray = (cfg.get_value("profiles", "order", "") as String).split(",", false)
		for name in order:
			if cfg.has_section("profile:" + name):
				out.append(_read_profile(cfg, name))
	if out.is_empty():
		out = [default_profile("Controller 1"), default_profile("Controller 2")]
	if seed_starter(out):
		save_all(out, path)
	return out

static func _read_profile(cfg: ConfigFile, name: String) -> Dictionary:
	var p := default_profile(name)
	for a in ACTIONS:
		var b := blank_binding()
		b["key"] = int(cfg.get_value("profile:" + name, a + "_key", 0))
		b["positional"] = bool(cfg.get_value("profile:" + name, a + "_pos", false))
		b["joy"] = int(cfg.get_value("profile:" + name, a + "_joy", -1))
		(p["actions"] as Dictionary)[a] = b
	var pad := blank_pad()
	pad["assigned"] = bool(cfg.get_value("profile:" + name, "pad_assigned", false))
	pad["guid"] = str(cfg.get_value("profile:" + name, "pad_guid", ""))
	pad["name"] = str(cfg.get_value("profile:" + name, "pad_name", ""))
	pad["raw_name"] = str(cfg.get_value("profile:" + name, "pad_raw_name", ""))
	pad["vendor_id"] = int(cfg.get_value("profile:" + name, "pad_vendor_id", 0))
	pad["product_id"] = int(cfg.get_value("profile:" + name, "pad_product_id", 0))
	p["pad"] = pad
	return p

const NAME_COMPUTER := ["cpu", "computer"]   # who plays a side without a controller

## why a profile cannot have this name, "" when it can: the file lists the names with commas
## and ends their headings with a bracket, and the computer's own name would take the player off the ice
static func name_problem(pname: String) -> String:
	if pname.contains(",") or pname.contains("]"):
		return "A name cannot have a comma or a ] in it."
	if pname.strip_edges().to_lower() in NAME_COMPUTER:
		return "That is the computer's name. Choose another one."
	return ""

## persist profiles (order + one section each); returns false on write failure
static func save_all(profiles: Array, path: String = PATH) -> bool:
	var cfg := ConfigFile.new()
	var names := PackedStringArray()
	for p in profiles:
		var n := ((p as Dictionary).get("name", "") as String).strip_edges()
		if n.is_empty() or n.contains(",") or n.contains("]"):
			return false
		names.append(n)
		for a in ACTIONS:
			var b: Dictionary = ((p as Dictionary)["actions"] as Dictionary).get(a, blank_binding())
			cfg.set_value("profile:" + n, a + "_key", int(b.get("key", 0)))
			cfg.set_value("profile:" + n, a + "_pos", bool(b.get("positional", false)))
			cfg.set_value("profile:" + n, a + "_joy", int(b.get("joy", -1)))
		var pad: Dictionary = (p as Dictionary).get("pad", blank_pad())
		cfg.set_value("profile:" + n, "pad_assigned", pad_is_assigned(pad))
		cfg.set_value("profile:" + n, "pad_guid", str(pad.get("guid", "")))
		cfg.set_value("profile:" + n, "pad_name", str(pad.get("name", "")))
		cfg.set_value("profile:" + n, "pad_raw_name", str(pad.get("raw_name", "")))
		cfg.set_value("profile:" + n, "pad_vendor_id", int(pad.get("vendor_id", 0)))
		cfg.set_value("profile:" + n, "pad_product_id", int(pad.get("product_id", 0)))
	cfg.set_value("profiles", "order", ",".join(names))
	return SafeFile.write(path, cfg.encode_to_text().to_utf8_buffer())

## index of a profile by name, -1 when missing
static func index_of(profiles: Array, pname: String) -> int:
	for i in profiles.size():
		if ((profiles[i] as Dictionary).get("name", "") as String) == pname:
			return i
	return -1

## just the names, in order (selectors append CPU themselves)
static func names(profiles: Array) -> PackedStringArray:
	var out := PackedStringArray()
	for p in profiles:
		out.append((p as Dictionary).get("name", ""))
	return out
