class_name Controls
## Builds the original control byte from Godot input actions and reproduces the sampling of the
## timer callback: controllers are read every 5 ticks of a 100 Hz timer (20 Hz) and the
## simulation consumes one sample per 3 steps. Control byte: bits 0-3 direction (0 up,
## 1 up-right, 2 right, 3 down-right, 4 down, 5 down-left, 6 left, 7 up-left, 8 none),
## 0x10 pass / switch player, 0x20 shot / bodycheck, 0x40 dump puck / hook
## (the line-change prompt opens on 0x40 with the puck, the dump fires from it).
## The p1_*/p2_* wire names predate the menu: wire "a" is pass, "b" is shot,
## "c" is dump/hook. The menu's Genesis-letter bindings (A dump, B pass, C shot)
## reach these wires through ControllerProfiles.wire_suffix; menus themselves read
## the separate menu_a/b/c/x actions (top profile, logical order).

const ARROW_TO_DIR8 := [8, 0, 4, 8, 2, 1, 3, 2, 6, 7, 5, 6, 8, 0, 4, 8]

## Custom pass/shot/dump keys (NHL_KEY_A/B/C for player 1, NHL_KEY2_A/B/C for player 2):
## each holds one character whose keycode replaces the keyboard key of that WIRE
## (e.g. a Dvorak ö for the pass wire p1_a). Keycode matching follows the labelled key, unlike the
## positional defaults in project.godot. The InputMap actions stay the transport,
## so gameplay (read, below) follows; menus read the separate menu_a/b/c/x actions
## (top controller profile) and are unaffected by these overrides.
## Called once at startup; the key-configuration screen writes profiles instead.
static func apply_env_bindings() -> void:
	for spec in [["p1_a", "NHL_KEY_A"], ["p1_b", "NHL_KEY_B"], ["p1_c", "NHL_KEY_C"],
			["p2_a", "NHL_KEY2_A"], ["p2_b", "NHL_KEY2_B"], ["p2_c", "NHL_KEY2_C"]]:
		var v := OS.get_environment(spec[1])
		if v.is_empty():
			continue
		var code := v.unicode_at(0)
		var ev := InputEventKey.new()
		ev.keycode = code
		var keep: Array = []
		for e in InputMap.action_get_events(spec[0]):
			if e is InputEventKey:
				continue
			keep.append(e)
		InputMap.action_erase_events(spec[0])
		for e in keep:
			InputMap.action_add_event(spec[0], e)
		InputMap.action_add_event(spec[0], ev)

var samples := [8, 8]       # current sample per player
var prev_buttons := [0, 0]
var step_in_sample := 0
## after a match start or a live controller reassignment, a direction held from
## the previous screen must not become a movement command. Directions stay
## neutral until every direction wire is released once; buttons are untouched.
var stale_dirs := [false, false]

## re-baseline one player only: current held buttons become the baseline (a
## button held through a profile/device change must not create an edge), and a
## held direction stays neutral until it is released once.
func reset_player(player: int) -> void:
	if player < 0 or player > 1:
		return
	var prefix := "p1" if player == 0 else "p2"
	var now := read(prefix)
	samples[player] = now
	prev_buttons[player] = now & 0xF0
	stale_dirs[player] = (now & 0x0F) != 8
	if stale_dirs[player]:
		samples[player] = (now & 0xF0) | 8

## re-baseline the sampler: no direction is held, no stale button edge survives
func reset() -> void:
	step_in_sample = 0
	for p in 2:
		reset_player(p)
		# match start: even a direction pressed immediately after the reset
		# stays neutral until it is released once, as it may be a carry-over.
		stale_dirs[p] = true
		samples[p] = (samples[p] & 0xF0) | 8

static func read(prefix: String) -> int:
	var mask := 0
	if Input.is_action_pressed(prefix + "_up"):
		mask |= 1
	if Input.is_action_pressed(prefix + "_down"):
		mask |= 2
	if Input.is_action_pressed(prefix + "_right"):
		mask |= 4
	if Input.is_action_pressed(prefix + "_left"):
		mask |= 8
	var c: int = ARROW_TO_DIR8[mask]
	var a := Input.is_action_pressed(prefix + "_a")
	var b := Input.is_action_pressed(prefix + "_b")
	var cc := Input.is_action_pressed(prefix + "_c")
	# X rides its own wire (0x80): with the puck it folds into the C edge in
	# control_player, without it arms the one-timer-ready state. It never
	# touches the dump/hook wire (0x40) any more.
	var x := Input.is_action_pressed(prefix + "_x")
	if (a and b) or cc:
		c |= 0x40
	elif a:
		c |= 0x10
	elif b:
		c |= 0x20
	if x:
		c |= 0x80
	return c

## Call once per simulation step; returns [control_p1, control_p2, pressed_p1, pressed_p2]
func step() -> Array:
	if step_in_sample == 0:
		samples[0] = read("p1")
		samples[1] = read("p2") if InputMap.has_action("p2_up") else 8
		for p in 2:
			if not stale_dirs[p]:
				continue
			if (samples[p] & 0x0F) == 8:
				stale_dirs[p] = false
			else:
				samples[p] = (samples[p] & 0xF0) | 8
	step_in_sample = (step_in_sample + 1) % 3
	var out := []
	for p in 2:
		var buttons: int = samples[p] & 0xF0
		var pressed: int = buttons & ~prev_buttons[p]
		prev_buttons[p] = buttons
		out.append(samples[p])
		out.append(pressed)
	return [out[0], out[2], out[1], out[3]]
