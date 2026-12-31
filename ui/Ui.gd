class_name Ui
extends Node

const MENU_INPUT := preload("res://ui/MenuInput.gd")
## The input side of the EA library's front end: the event queue of the 100 Hz timer
## (ui_timer_callback: ui_poll_mouse, ui_poll_joystick, ui_poll_keyboard every 5 ticks), the mouse
## pointer (POINTER3.QFS "pntr", drawn over the screen at its top left corner) moved by the mouse or by
## the arrow keys / joystick with acceleration (ui_poll_events: 8 << (held / 5) pixels per poll), and
## the menu bar loop shared by frontend_main_menu, pause_menu and run_menu.
##
## Events are dictionaries {type: 1 mouse / 3 keyboard, buttons, x, y, key}; buttons: 1 pressed,
## 2 released (a click, Enter for the keyboard), 4 Esc, 8 Space, 0x20 a typed key (key: its code).

const POLL_TICKS := 5            # ui_timer_callback polls every 5 ticks of the 100 Hz timer
const MAX_X := 0x275             # ui_poll_events: the pointer stays inside (0..0x275, 0..0x1d5)
const MAX_Y := 0x1d5

## the pointer bounds in force (the 640x480 menu coordinates by default; the
## 1920x1080 front menu widens them while it runs and restores them after)
var bound_x := MAX_X
var bound_y := MAX_Y

var scr: Screen8
var pointer_shape: Shpi.Shape
var pointer: Sprite2D
var px := 320
var py := 240
var events: Array = []
var keys: Array = []             # the keyboard buffer getkey reads: ASCII, the scan code << 8 for the others
var active := true
var held := 0                    # arrow_held_polls: polls the arrows have been held (acceleration)
var _tick_acc := 0.0
var _enter_down := false
var _mouse_down := false
var menu_depth := 0              # the menu loops running, nested
var menu_hold := 0               # the loops up to this depth wait (NHL_UI_SCRIPT call: runs a screen outside them)
var key_listener := Callable()   # rebinding capture (controller setup): raw keydown events
                                 # go here first while set; unset (invalid) disables it
var joy_listener := Callable()   # rebinding capture (controller setup): raw gamepad
                                 # button-down events; unset (invalid) disables it
## Menu gamepads: every pad with a known mapping has the fixed layout of ControllerProfiles.PAD_*;
## one without uses the bindings of the first gamepad profile, on that profile's device.
var menu_keyboard_profile: Dictionary = {}
var menu_gamepad_profile: Dictionary = {}
var menu_gamepad_device := -1
var last_pad := false             # the last menu input came from a pad, not the keyboard or the mouse
var pad_device := -1              # which pad that was
var pad_kind := "xbox"            # its button names (MenuInput.hint): "ps", "xbox", "" for a pad without a known mapping
var mouse_moved := false          # the player moved the mouse: only then the menu's selection follows it
var _mouse_at := Vector2(-1, -1)  # the pointer's pixel of the window
var pad_start := false            # START was pressed on a pad: the front menu takes it, whatever else START is bound to
var menu_steps: Array = []        # joystick direction keys for pointer-driven Ui.run_menu
var _pad_steps := MENU_INPUT.Steps.new()
var _pad_swallow := false         # the direction now held is not for the menu
var _pad_confirm := false         # Cross went down here (like _enter_down)

## install the split menu masters: keyboard role from the first profile that
## binds a key, gamepad role (only for a pad without a known mapping) from the
## first that owns a pad or binds a button.
func configure_menu(profiles: Array) -> void:
	menu_keyboard_profile = ControllerProfiles.menu_keyboard_profile(profiles)
	menu_gamepad_profile = ControllerProfiles.menu_gamepad_profile(profiles)
	menu_gamepad_device = ControllerProfiles.resolve_pad_device(menu_gamepad_profile) if not menu_gamepad_profile.is_empty() else -1
	menu_steps.clear()

func setup(screen: Screen8, pointer_bank: Shpi) -> void:
	scr = screen
	if pointer_bank != null:
		pointer_shape = pointer_bank.find("pntr")
		if pointer_shape == null and pointer_bank.shapes.size() > 0:
			pointer_shape = pointer_bank.shapes[0]
	pointer = Sprite2D.new()
	pointer.centered = false
	pointer.z_index = 100
	pointer.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	if pointer_shape != null and pointer_shape.is_image():
		var pix := pointer_shape.pixels.slice(0, pointer_shape.width * pointer_shape.height)
		pointer.texture = ImageTexture.create_from_image(Image.create_from_data(pointer_shape.width, pointer_shape.height, false, Image.FORMAT_R8, pix))
		pointer.material = scr.make_material(0xff)
	scr.add_child(pointer)
	show_pointer(false)

func show_pointer(on: bool) -> void:
	if pointer != null:
		pointer.visible = on and pointer.texture != null
		_place_pointer()

## setmousepos
func set_pointer(x: int, y: int) -> void:
	point_at(x, y)
	if active and scr != null and scr.is_inside_tree() and DisplayServer.get_name() != "headless":
		var vp := scr.get_viewport()
		if vp != null:
			vp.warp_mouse(Vector2(px, py))

## the pointer put on something by a menu: the mouse itself stays where it is
func point_at(x: int, y: int) -> void:
	px = clampi(x, 0, bound_x)
	py = clampi(y, 0, bound_y)
	_place_pointer()

func _place_pointer() -> void:
	if pointer != null:
		pointer.position = Vector2(px, py)

## event_queue_reset
func reset_events() -> void:
	events.clear()

func push(type: int, buttons: int, key: int = 0, x: int = -1, y: int = -1) -> void:
	if events.size() < 32:
		events.append({"type": type, "buttons": buttons, "x": px if x < 0 else x, "y": py if y < 0 else y, "key": key})

## a key into the keyboard buffer (15 places, like the BIOS)
func push_key(code: int) -> void:
	if keys.size() < 15:
		keys.append(code)

## getkey (0xb39ed): the next key of the buffer, 0 when it is empty
func getkey() -> int:
	return keys.pop_front() if not keys.is_empty() else 0

const SCAN_KEYS := {KEY_ENTER: 0xd, KEY_KP_ENTER: 0xd, KEY_ESCAPE: 0x1b, KEY_BACKSPACE: 8, KEY_TAB: 9,
	KEY_HOME: 0x4700, KEY_UP: 0x4800, KEY_PAGEUP: 0x4900, KEY_LEFT: 0x4b00, KEY_RIGHT: 0x4d00,
	KEY_END: 0x4f00, KEY_DOWN: 0x5000, KEY_PAGEDOWN: 0x5100, KEY_INSERT: 0x5200, KEY_DELETE: 0x5300}

## event_queue_pop + ui_poll_callback: the next event, or {} when the queue is empty
func poll() -> Dictionary:
	if events.is_empty():
		return {}
	return events.pop_front()

## waits for the next event (a frame at a time)
func wait_event() -> Dictionary:
	while events.is_empty():
		await get_tree().process_frame
	return events.pop_front()

## waits for a click (or Enter / Esc / Space): the event
func wait_click() -> Dictionary:
	while true:
		var e: Dictionary = await wait_event()
		if e["buttons"] & 0x2e:
			return e
	return {}

## wait_ticks_or_input: n ticks of the 100 Hz timer or a button; true when a button ended it
func wait_ticks(ticks: int, interruptible: bool = true) -> bool:
	var t := 0.0
	reset_events()
	while t * 100.0 < ticks:
		await get_tree().process_frame
		t += get_process_delta_time()
		if interruptible:
			var e := poll()
			if not e.is_empty() and e["buttons"] & 0x2e:
				return true
	return false

## wait_ticks_or_input (0x33e6a) with its result: 0 the time ran out, 1 a click, 2 a double click
## (a second click within 0x14 ticks), 3 Esc. extra_break (a Callable returning
## bool, default invalid) is polled every frame and breaks like a click: the
## credits destination uses it for the menu C button, which never reaches the
## event queue. Legacy callers pass nothing and behave exactly as before.
##
## mouse_clicks_only makes the page-turn counter ignore keyboard-synthesized
## button events (type 3: the Enter press/release pair Ui._input pushes). Those
## are not pointer clicks: the release of the very key that opened a screen
## would otherwise read as a click and auto-advance the first page. The
## keyboard/joypad paths reach the caller through _dismiss_key, so only genuine
## pointer clicks (type 1) page here. Esc (buttons & 4) still ends the wait for
## any event type.
func wait_ticks_or_input(ticks: int, extra_break := Callable(), mouse_clicks_only := false) -> int:
	var t := 0.0
	var clicks := 0
	var first := 0.0
	while t * 100.0 < ticks:
		await get_tree().process_frame
		t += get_process_delta_time()
		var e := poll()
		if not e.is_empty():
			if e["buttons"] & 4:
				return 3
			if e["buttons"] & 2 and (not mouse_clicks_only or int(e.get("type", 1)) == 1):
				if clicks == 0:
					first = t
				else:
					return 2
				clicks += 1
		if extra_break.is_valid() and bool(extra_break.call()):
			return 1
		if clicks != 0 and (t - first) * 100.0 > 0x14:
			return clicks
	return clicks

func frame() -> void:
	await get_tree().process_frame

func _process(delta: float) -> void:
	if not active:
		# what is held down in the match is not meant for the menu that opens over it
		_pad_swallow = true
		_pad_confirm = false
		return
	_poll_pads(delta)
	_tick_acc += delta * 100.0
	while _tick_acc >= POLL_TICKS:
		_tick_acc -= POLL_TICKS
		_poll_keyboard()

## ui_poll_keyboard + ui_poll_events: the arrows (and the keypad diagonals) move the pointer
func _poll_keyboard() -> void:
	var dir := 0
	if Input.is_physical_key_pressed(KEY_UP) or Input.is_physical_key_pressed(KEY_KP_8):
		dir |= 1
	if Input.is_physical_key_pressed(KEY_DOWN) or Input.is_physical_key_pressed(KEY_KP_2):
		dir |= 2
	if Input.is_physical_key_pressed(KEY_RIGHT) or Input.is_physical_key_pressed(KEY_KP_6):
		dir |= 4
	if Input.is_physical_key_pressed(KEY_LEFT) or Input.is_physical_key_pressed(KEY_KP_4):
		dir |= 8
	if Input.is_physical_key_pressed(KEY_KP_7):
		dir |= 9
	if Input.is_physical_key_pressed(KEY_KP_9):
		dir |= 5
	if Input.is_physical_key_pressed(KEY_KP_1):
		dir |= 10
	if Input.is_physical_key_pressed(KEY_KP_3):
		dir |= 6
	if dir == 0:
		held = 0
		return
	held = mini(held + 1, 0x1d)
	var step := 8 << (held / 5)
	if dir & 8:
		px -= step
	if dir & 4:
		px += step
	if dir & 1:
		py -= step
	if dir & 2:
		py += step
	set_pointer(px, py)
	push(3, 0)

## the D-pad and the left stick of the pads as the direction keys the keyboard loops already read.
## The pointer is left untouched; Ui.run_menu also gets the step through menu_steps so its
## bars/lists can move the highlight. Read every frame: a short tap is over before the next poll of
## the 100 Hz timer.
func _poll_pads(delta: float) -> void:
	var dir := -1
	var from := -1
	for j in Input.get_connected_joypads():
		var bindings := {}
		if ControllerProfiles.pad_is_raw(j):
			if j != menu_gamepad_device:
				continue
			bindings = menu_gamepad_profile
		dir = MENU_INPUT.held_direction(bindings, j)
		if dir >= 0:
			from = j
			break
	if _pad_swallow or joy_listener.is_valid():
		_pad_swallow = false
		_pad_steps.hold(dir)
		return
	dir = _pad_steps.feed(dir, delta)
	if dir < 0:
		return
	_pad_used(from)
	var code: int = int([MenuHub.UP, MenuHub.DOWN, MenuHub.LEFT, MenuHub.RIGHT][dir])
	push_key(code)
	if menu_steps.size() < 16:
		menu_steps.append(code)
	push(3, 0)                    # as from the arrow keys: wakes the screens in wait_event

func _pad_used(device: int) -> void:
	last_pad = true
	pad_device = device
	pad_kind = "" if ControllerProfiles.pad_is_raw(device) else MENU_INPUT.kind_of(ControllerProfiles.joy_name(device))

## a pad's buttons in the menus: Cross is the Enter key and Circle Esc, since every screen knows
## those. The others arrive through the menu_* actions.
func _pad_button(j: InputEventJoypadButton) -> void:
	if j.pressed:
		_pad_used(j.device)
	if joy_listener.is_valid():
		# the button is being bound: it does nothing else, and a D-pad one no step either
		_pad_confirm = false
		if j.pressed:
			_pad_swallow = true
			joy_listener.call(j)
		return
	if ControllerProfiles.pad_is_raw(j.device):
		return
	if j.button_index == ControllerProfiles.PAD_CONFIRM:
		if j.pressed:
			_pad_confirm = true
			push_key(0xd)
			push(3, 1)
		elif _pad_confirm:
			_pad_confirm = false
			push(3, 2)
	elif j.button_index == ControllerProfiles.PAD_BACK and j.pressed:
		push_key(0x1b)
		push(3, 4)
	elif j.pressed and j.button_index == JOY_BUTTON_START:
		pad_start = true
	elif j.pressed and j.button_index in [JOY_BUTTON_LEFT_SHOULDER, JOY_BUTTON_RIGHT_SHOULDER]:
		push_key(SCAN_KEYS[KEY_PAGEUP if j.button_index == JOY_BUTTON_LEFT_SHOULDER else KEY_PAGEDOWN])

## Enter or Esc, or the pad buttons that stand for them, held down: a dialog waits them out, so
## that neither a repeat nor the release reaches the next screen
static func confirm_held() -> bool:
	if Input.is_physical_key_pressed(KEY_ENTER) or Input.is_physical_key_pressed(KEY_KP_ENTER) \
			or Input.is_physical_key_pressed(KEY_ESCAPE):
		return true
	for j in Input.get_connected_joypads():
		if not ControllerProfiles.pad_is_raw(j) and (Input.is_joy_button_pressed(j, ControllerProfiles.PAD_CONFIRM) \
				or Input.is_joy_button_pressed(j, ControllerProfiles.PAD_BACK)):
			return true
	return false

## a legend as the player reads it: with the button names of the pad in use
func hint(text: String) -> String:
	return MENU_INPUT.hint(text, pad_kind) if last_pad else text

func _input(event: InputEvent) -> void:
	# the mouse has moved only when it is on another pixel of the window: after a match the picture's
	# scale changes under a resting pointer, and that comes as a motion too
	var moved := false
	if event is InputEventMouseMotion:
		var at: Vector2 = get_viewport().get_final_transform() * event.position if is_inside_tree() else event.position
		moved = at.distance_to(_mouse_at) > 0.5
		_mouse_at = at
	if not active:
		return
	if event is InputEventMouseMotion:
		var p: Vector2 = event.position
		mouse_moved = mouse_moved or moved
		# (warping the mouse in set_pointer comes back as a motion to where the pointer is)
		if moved and p.distance_to(Vector2(px, py)) > 2.0:
			last_pad = false
		px = clampi(int(p.x), 0, bound_x)
		py = clampi(int(p.y), 0, bound_y)
		_place_pointer()
		push(1, 1 if _mouse_down else 0)
	elif event is InputEventMouseButton:
		last_pad = false
		var p: Vector2 = event.position
		px = clampi(int(p.x), 0, bound_x)
		py = clampi(int(p.y), 0, bound_y)
		_place_pointer()
		if event.button_index == MOUSE_BUTTON_LEFT:
			if event.pressed:
				_mouse_down = true
				push(1, 1)
			elif _mouse_down:
				_mouse_down = false
				push(1, 2)
		elif event.button_index == MOUSE_BUTTON_RIGHT and event.pressed:
			push(3, 4)
	elif event is InputEventJoypadButton:
		_pad_button(event)
	elif event is InputEventKey:
		var k: InputEventKey = event
		if k.pressed:
			last_pad = false
		# Esc and Enter never repeat into the buffer: a held key's typematic
		# repeats would back out of (or confirm in) the screen that the press
		# itself just opened, e.g. Esc opening the in-game menu and its repeat
		# closing it again at once
		var no_repeat := k.echo and k.keycode in [KEY_ESCAPE, KEY_ENTER, KEY_KP_ENTER]
		if k.pressed and not no_repeat:
			# the keyboard buffer (with the typematic repeats; Latin-1 and beyond
			# for profile names, not just ASCII)
			if SCAN_KEYS.has(k.keycode):
				push_key(SCAN_KEYS[k.keycode])
			elif k.unicode >= 0x20 and k.unicode < 0x2500:
				push_key(k.unicode)
			if key_listener.is_valid():
				key_listener.call(k)
		if k.echo and k.keycode != KEY_BACKSPACE:
			return
		match k.keycode:
			KEY_ENTER, KEY_KP_ENTER:
				if k.pressed:
					_enter_down = true
					push(3, 1)
				elif _enter_down:
					_enter_down = false
					push(3, 2)
			KEY_ESCAPE:
				if k.pressed:
					push(3, 4)
			KEY_SPACE:
				if k.pressed:
					push(3, 8 | 0x20, 0x20)
			_:
				if k.pressed and (k.unicode >= 0x20 and k.unicode < 0x7f or k.keycode == KEY_BACKSPACE):
					push(3, 0x20, KEY_BACKSPACE if k.keycode == KEY_BACKSPACE else k.unicode)

func is_click(e: Dictionary) -> bool:
	return not e.is_empty() and (e["buttons"] & 2) != 0

# ---------------------------------------------------------------------------------------------
# the menu bar (frontend_main_menu, pause_menu, run_menu)
# ---------------------------------------------------------------------------------------------

## draw_menu_items (0x6b5e4): the bar, every entry boxed, the text with its shadow, then the free part
## of the bar up to the right edge
func draw_menu_items(items: Array, light: int, face: int, dark: int) -> void:
	scr.settextcolor(light, 0xff)
	scr.set_text_colors(light, 0)
	for it: Menus.Item in items:
		scr.draw_box(it.x0, 0, it.x1, it.y1, light, face, dark)
		scr.print_text_at(it.x0 + 3, 2, it.text)
	var last: Menus.Item = items[items.size() - 1]
	scr.draw_box(last.x1 + 1, 0, 0x27f, last.y1, light, face, dark)

## draw_menu (0x6b684): a pull-down list in one box; entries without callback or sub list dimmed
func draw_menu(items: Array, ox: int, oy: int, light: int, face: int, dark: int) -> void:
	var first: Menus.Item = items[0]
	var last: Menus.Item = items[items.size() - 1]
	scr.draw_box(first.x0 + ox, first.y0 + oy, last.x1 + ox, last.y1 + oy, light, face, dark)
	for i in items.size():
		var it: Menus.Item = items[i]
		var y := it.y0 + (2 if i == 0 else 1) + oy
		if it.enabled():
			scr.settextcolor(light, 0xff)
			scr.set_text_colors(light, 0)
			scr.print_text_at(it.x0 + 3 + ox, y, it.text)
		else:
			scr.settextcolor(dark, 0xff)
			scr.printstr_at(it.text, it.x0 + 3 + ox, y)

## menu_item_draw_normal (0x6b94e) with fill = face draws an entry in its normal state,
## menu_item_draw_selected (0x6b9eb) with fill = dark selected
func draw_menu_entry(it: Menus.Item, ox: int, oy: int, text_color: int, fill: int) -> void:
	if not it.enabled():
		return
	var x := ox + it.x0 + 1
	var y := oy + it.y0 + (1 if it.y0 == 0 else 0)
	scr.fillrect(x, y, it.x1 - it.x0 - 2, it.y1 - it.y0 - (1 if it.y0 == 0 else 0), fill)
	scr.settextcolor(text_color, 0xff)
	scr.set_text_colors(text_color, 0)
	scr.print_text_at(x + 2, y + 1, it.text)

var menu_item: Menus.Item = null      # the entry whose callback runs (the callbacks of the original get its record)
var menu_root_index := 0             # and the bar entry it is under

## run_menu (0x1d6e8): the bar `root` (records of Menus) with pull-down lists. A click on a bar entry
## or on an entry with a sub list opens it (below the bar, to the right of a list), the first click on
## an entry with a callback selects it, a second click runs it: handler.call(name) -> code. Code 1
## (or a code in `exit_codes`) leaves the loop and is returned; after code 2 `redraw` draws the screen
## again. A click outside closes the lists and goes to `outside` (the event). `idle` runs every frame
## (a code in exit_codes from it leaves too).
func run_menu(root: Array, light: int, face: int, dark: int, handler: Callable, redraw: Callable = Callable(), exit_codes: Array = [1], idle: Callable = Callable(), outside: Callable = Callable(), each: Callable = Callable()) -> int:
	menu_depth += 1
	var r: int = await _run_menu(menu_depth, root, light, face, dark, handler, redraw, exit_codes, idle, outside, each)
	menu_depth -= 1
	return r

func _run_menu(depth: int, root: Array, light: int, face: int, dark: int, handler: Callable, redraw: Callable, exit_codes: Array, idle: Callable, outside: Callable, each: Callable = Callable()) -> int:
	var lists: Array = [root, [], [], []]
	var origins: Array = [Vector2i.ZERO, Vector2i.ZERO, Vector2i.ZERO, Vector2i.ZERO]
	var current: Array = [0, 0, 0, 0]
	var saved: Array = [null, null, null, null]
	var top := 0
	var first: Menus.Item = root[0]
	set_pointer((first.x0 + first.x1) / 2, (first.y0 + first.y1) / 2)
	show_pointer(true)
	reset_events()
	menu_steps.clear()
	var menu_prev := _menu_buttons()
	while true:
		if depth <= menu_hold:
			await get_tree().process_frame
			continue
		if idle.is_valid():
			var r = await idle.call()
			if r is int and r in exit_codes:
				show_pointer(false)
				return r
		# D-pad/left stick: move the existing bar/list highlight without warping
		# the OS mouse cursor. The pointer sprite is hidden while pad navigation
		# is in use and returns with the next real mouse event.
		while not menu_steps.is_empty():
			var nav: int = menu_steps.pop_front()
			_remove_key(nav)
			show_pointer(false)
			if top == 0:
				if (nav == MenuHub.LEFT or nav == MenuHub.RIGHT) and not (lists[0] as Array).is_empty():
					var d := -1 if nav == MenuHub.LEFT else 1
					current[0] = (int(current[0]) + d + (lists[0] as Array).size()) % (lists[0] as Array).size()
					_menu_select(lists, current, origins, 0, int(current[0]), light, face, dark)
					_menu_point_item(lists[0][current[0]], origins[0])
				elif nav == MenuHub.UP or nav == MenuHub.DOWN:
					var bar: Menus.Item = lists[0][current[0]]
					if bar.cb == "" and bar.sub != 0:
						# open the selected bar list through the same click path
						push(0, 2, px, py)
			else:
				if nav == MenuHub.UP or nav == MenuHub.DOWN:
					var litems: Array = lists[top]
					var idx := int(current[top])
					var hit := _hit_test(lists, top, origins, px, py)
					if hit.x == top:
						idx += -1 if nav == MenuHub.UP else 1
						idx = clampi(idx, 0, litems.size() - 1)
					_menu_select(lists, current, origins, top, idx, light, face, dark)
					_menu_point_item(litems[idx], origins[top])
				elif nav == MenuHub.LEFT:
					top = _menu_close_lists(lists, current, saved, top)
		# A/C act like a click on the highlighted entry; B/X close the open list.
		var mbtn := _menu_buttons()
		for i in 4:
			if mbtn[i] and not menu_prev[i]:
				if i == 0 or i == 2:
					push(0, 2, px, py)
				else:
					top = _menu_close_lists(lists, current, saved, top)
				break
		menu_prev = mbtn
		var e := poll()
		if e.is_empty():
			await get_tree().process_frame
			continue
		if each.is_valid() and e["buttons"] != 0:
			# every event with a button (database_menu: the scroll arrows and bar)
			await each.call(e)
		if int(e.get("type", 1)) == 1:
			show_pointer(true)
		if last_pad and e["buttons"] & 4:
			top = _menu_close_lists(lists, current, saved, top)
		if not is_click(e):
			continue
		var hit := _hit_test(lists, top, origins, e["x"], e["y"])
		if hit.x < 0:
			# outside: close every list (menu_page_a / menu_page_b: then a team or a player there)
			for k in range(top, 0, -1):
				scr.put(saved[k])
				saved[k] = null
				lists[k] = []
				current[k] = 0
			top = 0
			if outside.is_valid():
				var oc = await outside.call(e)
				if oc is int and oc in exit_codes:
					show_pointer(false)
					return oc
			continue
		var level := hit.x
		var it: Menus.Item = lists[level][hit.y]
		if it.cb == "":
			if it.sub == 0:
				# a disabled entry: only the selection moves
				draw_menu_entry(lists[level][current[level]], origins[level].x, origins[level].y, light, face)
				current[level] = hit.y
				draw_menu_entry(it, origins[level].x, origins[level].y, light, dark)
				continue
			# open its list (closing the deeper ones)
			for k in range(top, level, -1):
				scr.put(saved[k])
				saved[k] = null
				lists[k] = []
				current[k] = 0
			top = level
			draw_menu_entry(lists[level][current[level]], origins[level].x, origins[level].y, light, face)
			current[level] = hit.y
			draw_menu_entry(it, origins[level].x, origins[level].y, light, dark)
			var sub := Menus.sub_list(it)
			if sub.is_empty():
				continue
			top = level + 1
			lists[top] = sub
			var o: Vector2i = origins[level]
			origins[top] = Vector2i((it.x0 if top == 1 else it.x1) + o.x, (it.y1 if top == 1 else it.y0) + o.y)
			var s0: Menus.Item = sub[0]
			var s1: Menus.Item = sub[sub.size() - 1]
			saved[top] = scr.grab(origins[top].x + s0.x0, origins[top].y + s0.y0, s1.x1 - s0.x0 + 1, s1.y1 - s0.y0 + 1)
			draw_menu(sub, origins[top].x, origins[top].y, light, face, dark)
			current[top] = 0
			draw_menu_entry(sub[0], origins[top].x, origins[top].y, light, dark)
			if int(e.get("type", 1)) == 0 or last_pad:
				# a gamepad opened this list: put the internal selection on
				# its first row without moving the OS mouse cursor.
				_menu_point_item(sub[0], origins[top])
				show_pointer(false)
			continue
		if hit.y != current[level]:
			draw_menu_entry(lists[level][current[level]], origins[level].x, origins[level].y, light, face)
			current[level] = hit.y
			draw_menu_entry(it, origins[level].x, origins[level].y, light, dark)
			continue
		# the selected entry again: close the lists and run it
		for k in range(top, 0, -1):
			scr.put(saved[k])
			saved[k] = null
			lists[k] = []
			current[k] = 0
		top = 0
		var keep := Vector2i(px, py)
		show_pointer(false)
		menu_item = it
		menu_root_index = current[0]
		var code = await handler.call(it.cb)
		if not (code is int):
			code = 0
		if code in exit_codes:
			return code
		if code == 2 and redraw.is_valid():
			await redraw.call()
		set_pointer(keep.x, keep.y)
		show_pointer(true)
		reset_events()
	return 0

## drop one queued direction key consumed by a pointer-driven run_menu, so it
## cannot leak into the next keyboard screen.
func _remove_key(code: int) -> void:
	for i in range(keys.size() - 1, -1, -1):
		if int(keys[i]) == code:
			keys.remove_at(i)

## menu A/B/C/X held state (the split profiles' global transport actions).
func _menu_buttons() -> Array:
	return [Input.is_action_pressed("menu_a"), Input.is_action_pressed("menu_b"),
		Input.is_action_pressed("menu_c"), Input.is_action_pressed("menu_x")]

## repaint one list entry as the current selection without activating it.
func _menu_select(lists: Array, current: Array, origins: Array, level: int, idx: int, light: int, face: int, dark: int) -> void:
	var items: Array = lists[level]
	if items.is_empty():
		return
	idx = clampi(idx, 0, items.size() - 1)
	if int(current[level]) != idx and int(current[level]) < items.size():
		draw_menu_entry(items[int(current[level])], origins[level].x, origins[level].y, light, face)
	current[level] = idx
	draw_menu_entry(items[idx], origins[level].x, origins[level].y, light, dark)

## place the internal menu position on an item without warp_mouse.
func _menu_point_item(it: Menus.Item, origin: Vector2i) -> void:
	point_at(origin.x + (it.x0 + it.x1) / 2, origin.y + (it.y0 + it.y1) / 2)

## close every open pull-down and restore what they covered.
func _menu_close_lists(lists: Array, current: Array, saved: Array, top: int) -> int:
	for k in range(top, 0, -1):
		scr.put(saved[k])
		saved[k] = null
		lists[k] = []
		current[k] = 0
	if top > 0:
		# back on the bar entry, for the next press: the pointer was in the closed list
		_menu_point_item(lists[0][current[0]], Vector2i.ZERO)
	return 0

## hit_test_menus (0x6ba4d): the deepest open list first; the pointer's tip is 4 pixels in
func _hit_test(lists: Array, top: int, origins: Array, x: int, y: int) -> Vector2i:
	for level in range(top, -1, -1):
		var l: Array = lists[level]
		var o: Vector2i = origins[level]
		for i in l.size():
			var it: Menus.Item = l[i]
			if o.x + it.x0 <= x + 4 and x + 4 <= o.x + it.x1 and o.y + it.y0 <= y and y <= o.y + it.y1:
				return Vector2i(level, i)
	return Vector2i(-1, -1)
