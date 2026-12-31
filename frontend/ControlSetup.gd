class_name ControlSetup
extends RefCounted
## The Controllers page: on the left the list of profiles, on the right the nine actions of the
## chosen one with their keys, and "Reset to defaults". Logic over explicit inputs and the page that shows it (page()), no
## tree; FrontMenu.open_controllers runs it. A name being typed and a key being bound take their
## input here, so that the menu never sees it.

const ENTRY_MAX := 20
const REBIND_SECONDS := 6.0
const RESET := "reset"       # the row under the actions
const SAVE_FAILED := "The change could not be saved. Is the disk full?"

var profiles: Array = []   # working copy of ControllerProfiles profile dicts
var path := ControllerProfiles.PATH
var focus_col := 0         # 0 profiles, 1 actions
var profile_idx := 0
var action_idx := 0
var entering := false      # name text-entry mode
var entry_text := ""
var rebinding := ""          # logical action awaiting a key, "" none
var rebind_left := 0.0       # seconds until it gives up: on a pad every button can be the new one, none can cancel
var delete_arm := false      # first A press armed deletion confirm
var notice := ""             # one-line refusal/explanation, cleared by any nav
var clash := {}              # a captured key another action has: {action, other, binding}, until swap() or keep()
var _starter := ""           # a new profile that got the starter keys: a pad's first button takes them away

func open(p: String = ControllerProfiles.PATH) -> void:
	path = p
	profiles = ControllerProfiles.load_all(path)
	profile_idx = clampi(profile_idx, 0, maxi(0, profiles.size() - 1))
	focus_col = 0
	entering = false
	rebinding = ""
	delete_arm = false
	notice = ""
	clash = {}
	_starter = ""

## the profiles to the file; what went wrong is told on the page
func save() -> bool:
	if ControllerProfiles.save_all(profiles, path):
		return true
	notice = SAVE_FAILED
	return false

func current_profile() -> Dictionary:
	if profiles.is_empty():
		return {}
	return profiles[clampi(profile_idx, 0, profiles.size() - 1)]

func _calm() -> void:
	delete_arm = false
	notice = ""

# ---------------------------------------------------------------------------------------------
# the page
# ---------------------------------------------------------------------------------------------

const LIST_W := 380
const KEYS_X := 512
const KEYS_W := 1312

## the page as it is now, for MenuSheet.page(); `pad`: the player holds a pad
func page(pad := false) -> Dictionary:
	var p := {"title": "Controllers", "paint": paint, "hints": hints(pad),
		"shown": [profiles.duplicate(true), focus_col, profile_idx, action_idx, entering, entry_text, notice]}
	if rebinding != "":
		# (every button of a pad can be the new one, so none of them can cancel)
		p["ask"] = {"lines": ["Press a key or a controller button for", ControllerProfiles.ACTION_LABELS.get(rebinding, rebinding),
			notice if notice != "" else "It stays as it is in %d s, or with the Esc key" % ceili(rebind_left)],
			"answers": [], "sel": -1, "hints": []}
	return p

func hints(pad: bool) -> Array:
	if entering:
		return typing_hints(pad)
	if focus_col == 1:
		return [["move", "Move"], ["confirm", "Reset" if on_reset() else "Change"], ["escape", "Controllers"]]
	return [["move", "Move"], ["confirm", "Keys and buttons"], ["extra", "New"], ["special", "Delete"], ["escape", "Back"]]

## the keys while a text is typed on the page itself (type_key)
static func typing_hints(pad: bool) -> Array:
	var out := [["confirm", "Done"], ["escape", "Cancel"]]
	return [["move", "Letter"], ["change", "Erase or next"]] + out if pad else out

func paint(on: MenuPaint) -> void:
	const PITCH := MenuSheet.ROW
	var names := profiles.map(func(p): return str(p.get("name", "")))
	if entering:
		names.append(entry_text + "_")
	var sel := names.size() - 1 if entering else profile_idx
	var cap := 11
	var first := MenuPaint.first_row(sel, names.size(), cap)
	var n := mini(cap, names.size())
	on._rect(MenuPaint.X - 16, MenuPaint.TOP - 16, LIST_W + 32, n * PITCH + 32, MenuPaint.PANEL)
	for i in range(first, first + n):
		var y := MenuPaint.TOP + (i - first) * PITCH
		if i == sel and focus_col == 1:      # whose keys are shown
			on._rect(MenuPaint.X, y + 2, LIST_W, PITCH - 4, Color(1, 1, 1, 0.12))
		on._row(MenuSheet.row(names[i]), i, MenuPaint.X, y, LIST_W, PITCH, MenuPaint.BODY, i == sel and focus_col == 0, "profile")
	var told := "Type a name. Left empty it is %s." % suggest_name() if entering and notice == "" else notice
	if told != "" and rebinding == "":
		var y := MenuPaint.TOP + n * PITCH + 40
		on._rect(MenuPaint.X - 16, y, LIST_W + 32, 170, MenuPaint.PANEL)
		on._wrapped(told, MenuPaint.X + 24, y + 20, LIST_W - 48, MenuView.AMBER, MenuPaint.BODY)
	if profiles.is_empty():
		return
	var pad: Dictionary = current_profile().get("pad", {})
	var has_pad := ControllerProfiles.pad_is_assigned(pad)
	var top := MenuPaint.TOP + PITCH
	on._rect(KEYS_X - 16, MenuPaint.TOP - 16, KEYS_W + 32, (ControllerProfiles.ACTIONS.size() + 2) * PITCH + 32, MenuPaint.PANEL)
	on._row({"kind": "head", "label": names[profile_idx], "value": "", "enabled": true}, -1, KEYS_X, MenuPaint.TOP, KEYS_W, PITCH,
		MenuPaint.BODY, false)
	if has_pad:
		var s := on.v.elide_text(str(pad["name"]), KEYS_W / 2, MenuPaint.BODY)
		on._text(s, KEYS_X + KEYS_W - 60 - on.v.tw(s, MenuPaint.BODY), MenuPaint.TOP + (PITCH - on.v.th(MenuPaint.BODY)) / 2,
			MenuPaint.SOFT, MenuPaint.BODY)
	for i in ControllerProfiles.ACTIONS.size():
		var a: String = ControllerProfiles.ACTIONS[i]
		on._row(MenuSheet.row(ControllerProfiles.ACTION_LABELS[a], ControllerProfiles.action_text(current_profile(), a)), i,
			KEYS_X, top + i * PITCH, KEYS_W, PITCH, MenuPaint.BODY, focus_col == 1 and i == action_idx, "action")
	on._row(MenuSheet.row("Reset to defaults"), ControllerProfiles.ACTIONS.size(), KEYS_X, top + ControllerProfiles.ACTIONS.size() * PITCH,
		KEYS_W, PITCH, MenuPaint.BODY, focus_col == 1 and on_reset(), "action")
	# what the chosen action is for, under the list
	if focus_col == 1 and rebinding == "":
		var y := top + (ControllerProfiles.ACTIONS.size() + 1) * PITCH + 30
		on._rect(KEYS_X - 16, y, KEYS_W + 32, 100, MenuPaint.PANEL)
		on._wrapped(about(), KEYS_X + 24, y + 14, KEYS_W - 48, MenuPaint.SOFT, MenuPaint.SMALL)

## the selection is on "Reset to defaults"
func on_reset() -> bool:
	return action_idx >= ControllerProfiles.ACTIONS.size()

## what the chosen row of the actions is for
func about() -> String:
	if not on_reset():
		return ControllerProfiles.ACTION_HELP[ControllerProfiles.ACTIONS[action_idx]]
	return "The buttons a new controller of this kind starts with." if ControllerProfiles.pad_is_assigned(current_profile().get("pad", {})) \
		else "The keys a new player starts with: the arrows, Z, X, C and V."

## the mouse is over a row (a hit of paint). It goes to the other list only by a click: on its way
## to the keys it would choose another profile
func point(hit: Dictionary, clicked: bool) -> void:
	var col := 0 if hit["a"] == "profile" else 1
	if entering or (col != focus_col and not clicked) or (col == 0 and hit["b"] >= profiles.size()):
		return
	focus_col = col
	if col == 0 and profile_idx != hit["b"]:
		profile_idx = hit["b"]
		_calm()
	elif col == 1 and action_idx != hit["b"]:
		action_idx = hit["b"]
		_calm()

# ---------------------------------------------------------------------------------------------
# left column: profiles
# ---------------------------------------------------------------------------------------------

## UP/DOWN over profiles (wraps); any move disarms a pending delete
func move_profile(dir: int) -> void:
	if profiles.is_empty():
		return
	profile_idx = (profile_idx + (1 if dir >= 0 else -1) + profiles.size()) % profiles.size()
	_calm()

## C/Enter on a profile: focus its first action
func select_profile() -> void:
	if profiles.is_empty():
		return
	focus_col = 1
	action_idx = 0
	_calm()

## begin creating a profile: its name is typed next
func begin_create() -> void:
	entering = true
	entry_text = ""
	delete_arm = false
	notice = ""

## suggested fresh name ("Controller N", smallest free N)
func suggest_name() -> String:
	var n := 1
	while ControllerProfiles.index_of(profiles, "Controller %d" % n) >= 0:
		n += 1
	return "Controller %d" % n

## name entry input: printable code appends, returns nothing
func entry_char(code: int) -> void:
	notice = ""
	if code >= 0x20 and code != 0x7f and entry_text.length() < ENTRY_MAX:
		entry_text += String.chr(code)

func entry_backspace() -> void:
	notice = ""
	entry_text = entry_text.substr(0, maxi(0, entry_text.length() - 1))

## C/Enter saves: empty takes the suggestion, duplicates gain a numeric suffix. False, with the
## reason in `notice` and the typing going on, for a name that cannot be used. While no other
## profile has the starter keys the new one can be played with at once
func entry_done() -> bool:
	var base := entry_text.strip_edges()
	if base.is_empty():
		base = suggest_name()
	notice = ControllerProfiles.name_problem(base)
	if notice != "":
		return false
	var pname := base
	var n := 2
	while ControllerProfiles.index_of(profiles, pname) >= 0:
		pname = "%s %d" % [base, n]
		n += 1
	var p := ControllerProfiles.default_profile(pname)
	_starter = ""
	if ControllerProfiles.starter_keys_free(profiles):
		ControllerProfiles.reset_profile(p)
		_starter = pname
	profiles.append(p)
	profile_idx = profiles.size() - 1
	entering = false
	delete_arm = false
	return true

func entry_cancel() -> void:
	entering = false
	entry_text = ""
	notice = ""

## a key of the buffer while the name is typed; true when it is done. A pad's directions turn the
## last letter, add one and take one away
func type_key(key: int, pad: bool) -> bool:
	if pad and key in [MenuHub.UP, MenuHub.DOWN, MenuHub.LEFT, MenuHub.RIGHT]:
		entry_text = FrontMenu.MenuInput.pad_text(entry_text, key, ENTRY_MAX)
	elif key == MenuHub.ENTER:
		return entry_done()
	elif key == MenuHub.ESC:
		entry_cancel()
	elif key == 8:
		entry_backspace()
	elif key < 0x2500:               # (the directions are scan codes above the letters)
		entry_char(key)
	return false

## Delete on a profile: arm ("armed"), confirm ("deleted"); the last profile and the
## last remaining usable profile refuse with an on-screen notice, so setup
## never loses its controller
func delete_press() -> String:
	if profiles.size() <= 1:
		notice = "Cannot delete the last profile"
		return "refused"
	if usable_count() <= 1 and is_usable(current_profile()):
		notice = "Cannot delete the last usable profile"
		return "refused"
	if not delete_arm:
		delete_arm = true
		return "armed"
	profiles.remove_at(profile_idx)
	profile_idx = clampi(profile_idx, 0, profiles.size() - 1)
	delete_arm = false
	notice = ""
	return "deleted"

## profiles with at least one bound input
func usable_count() -> int:
	var n := 0
	for p in profiles:
		if is_usable(p):
			n += 1
	return n

static func is_usable(p: Dictionary) -> bool:
	if p.is_empty():
		return false
	for a in ControllerProfiles.ACTIONS:
		var b: Dictionary = (p["actions"] as Dictionary).get(a, {})
		if int(b.get("key", 0)) != 0 or int(b.get("joy", -1)) >= 0:
			return true
	return false

# ---------------------------------------------------------------------------------------------
# right column: action bindings
# ---------------------------------------------------------------------------------------------

## UP/DOWN over the nine actions and the reset (wraps first<->last)
func move_action(dir: int) -> void:
	action_idx = posmod(action_idx + (1 if dir >= 0 else -1), ControllerProfiles.ACTIONS.size() + 1)
	_calm()

## the chosen profile as a new one of its kind
func reset() -> void:
	ControllerProfiles.reset_profile(current_profile())
	_calm()
	_tell_shared()

## C/Enter on an action name: highlight its key and await the replacement
func begin_rebind() -> void:
	if profiles.is_empty():
		return
	clash = {}
	rebinding = ControllerProfiles.ACTIONS[clampi(action_idx, 0, ControllerProfiles.ACTIONS.size() - 1)]
	rebind_left = REBIND_SECONDS
	delete_arm = false
	notice = ""

## time passes while a key is awaited; true when the wait is over and the old binding stays
func rebind_tick(delta: float) -> bool:
	if rebinding.is_empty():
		return false
	rebind_left -= delta
	if rebind_left > 0.0:
		return false
	rebinding = ""
	notice = ""
	return true

## the captured key or button to `action`. When another action of the profile has it the binding waits
## in `clash` for the player's answer: "clash", else "assigned"
func _bind(action: String, binding: Dictionary) -> String:
	var acts: Dictionary = current_profile()["actions"]
	for other in ControllerProfiles.ACTIONS:
		var b: Dictionary = acts[other]
		if other != action and ((int(binding["key"]) != 0 and int(b.get("key", 0)) == int(binding["key"])) \
				or (int(binding["joy"]) >= 0 and int(b.get("joy", -1)) == int(binding["joy"]))):
			clash = {"action": action, "other": other, "binding": binding}
			return "clash"
	acts[action] = binding
	_tell_shared()
	return "assigned"

## the question about it: [lines, the answer that swaps]
func clash_question() -> Array:
	var acts: Dictionary = current_profile()["actions"]
	var old: Dictionary = acts[clash["action"]]
	var key := ControllerProfiles.binding_text(clash["binding"], _pad_kind())
	var bare := int(old.get("key", 0)) == 0 and int(old.get("joy", -1)) < 0
	return [["%s is already \"%s\"." % [key, ControllerProfiles.ACTION_LABELS[clash["other"]]],
		"That one would be left without a key." if bare else "It would get %s instead." % ControllerProfiles.binding_text(old, _pad_kind())],
		"Take it" if bare else "Swap"]

## yes: the two actions change keys
func swap() -> void:
	var acts: Dictionary = current_profile()["actions"]
	acts[clash["other"]] = (acts[clash["action"]] as Dictionary).duplicate()
	acts[clash["action"]] = clash["binding"]
	clash = {}
	_tell_shared()

func _pad_kind() -> String:
	var pad: Dictionary = current_profile().get("pad", {})
	return FrontMenu.MenuInput.kind_of(str(pad["name"])) if ControllerProfiles.pad_is_assigned(pad) else ""

## two players at one keyboard: a key of this profile that another one has too
func _tell_shared() -> void:
	var mine := ControllerProfiles.unique_actions(current_profile()).values().map(func(b): return int(b["key"]))
	for p in profiles:
		if p == current_profile():
			continue
		for b in ControllerProfiles.unique_actions(p).values():
			if int(b["key"]) != 0 and int(b["key"]) in mine:
				notice = "%s has the key %s too. Two players need keys of their own." % [p["name"], ControllerProfiles.binding_text(b)]
				return

## the next supported keyboard key becomes the binding (keycode = labelled key);
## Escape cancels safely and is never assigned
func feed_key(keycode: int) -> String:
	if rebinding.is_empty():
		return "ignored"
	if keycode == KEY_ESCAPE:
		rebinding = ""
		return "cancelled"
	if keycode == KEY_NONE or keycode == KEY_UNKNOWN:
		return "ignored"
	var b := rebinding
	rebinding = ""
	return _bind(b, {"key": keycode, "positional": false, "joy": -1})

## the next gamepad button becomes the binding and associates a still-blank
## profile with the pad that generated it. A profile already owned by another
## physical pad refuses; the capture stays armed so the right button can be
## pressed, and the existing notice line explains why.
func feed_joy(button: int, device: int, info: Dictionary = {}) -> String:
	if rebinding.is_empty():
		return "ignored"
	if button < 0:
		return "ignored"
	var p := current_profile()
	if p.is_empty():
		return "refused"
	var pad: Dictionary = p.get("pad", ControllerProfiles.blank_pad())
	if not info.is_empty():
		pad = info.duplicate(true)
		pad["assigned"] = true
	if ControllerProfiles.pad_is_assigned(pad):
		var owned: Dictionary = p.get("pad", ControllerProfiles.blank_pad())
		if ControllerProfiles.pad_is_assigned(owned) \
				and not ControllerProfiles.same_pad(owned, pad):
			notice = "Profile belongs to a different gamepad"
			return "other_pad"
	else:
		pad["assigned"] = true
	p["pad"] = pad
	if _starter != "" and _starter == str(p["name"]):
		p["actions"] = ControllerProfiles.default_profile("")["actions"]     # it is a pad's, not the keyboard's
		_starter = ""
	var b := rebinding
	rebinding = ""
	notice = ""
	return _bind(b, {"key": 0, "positional": false, "joy": button})

## X/Escape in the action list returns to the profile list
func back_to_profiles() -> void:
	focus_col = 0
	rebinding = ""
	_calm()
