class_name MenuHub
extends RefCounted
## Full-screen keyboard-first list menus (Phase 1 of the menu redesign): a tiny
## navigation model (Menu: a title and entries; Entry: text, an optional submenu
## and an optional FrontEnd.dispatch callback) with a stack, plus a draw + event
## loop on the FrontEnd's Screen8/Ui. Keyboard drives the selection directly, never
## through pointer simulation: up/down move (wrapping, skipping disabled entries),
## Enter activates, Esc backs out. Mouse clicks select a row, or activate the row
## that is already selected. Action dispatch reuses FrontEnd.dispatch, so leaves run
## the same screens as the old menu bar. The model (open/move/activate/back) never
## touches the screen or the input, so it is unit-testable without a tree.

const UP := 0x4800             # Ui.SCAN_KEYS codes of the keyboard buffer
const DOWN := 0x5000
const LEFT := 0x4b00
const RIGHT := 0x4d00
const ENTER := 0xd
const ESC := 0x1b

const PANEL_X0 := 80           # fixed region the pages paint in (restored on redraw)
const PANEL_X1 := 559
const PANEL_Y0 := 60
const PANEL_Y1 := 420
const TITLE_Y := 76
const ROWS_Y := 136
const ROW_PAD := 12

class Menu:
	var title: String
	var entries: Array = []    # of MenuHub.Entry
	func _init(t: String, e: Array = []) -> void:
		title = t
		entries = e

class Entry:
	var text: String
	var cb := ""               # FrontEnd.dispatch callback for leaves, "" none
	var enabled := true
	var sub: Menu = null       # submenu page, null for leaves (wins over cb)
	var build := Callable()    # rebuilds sub for refresh, invalid for static pages
	var values := PackedStringArray()   # lateral options ("On"/"Off", teams...), empty = plain row
	var value := 0             # selected values index
	func _init(t: String, c: String = "", en: bool = true, s: Menu = null, b: Callable = Callable(), v: PackedStringArray = PackedStringArray(), vi: int = 0) -> void:
		text = t
		cb = c
		enabled = en
		sub = s
		build = b
		values = v
		value = vi

	## the row as drawn: "Penalties: On" for valued rows, plain text otherwise
	func display_text() -> String:
		if values.is_empty():
			return text
		return "%s: %s" % [text, values[clampi(value, 0, values.size() - 1)]]

	## cycle the value dir steps (+1/-1, wrapping): false when there is nothing to change
	func cycle(dir: int) -> bool:
		if values.size() < 2:
			return false
		value = (value + (1 if dir >= 0 else -1) + values.size()) % values.size()
		return true

var fe = null                  # FrontEnd (null in unit tests: model only)
var stack: Array = []          # of {menu: Menu, sel: int, build: Callable}
var row_rects: Array = []      # Rect2i per drawn row, for the mouse hit test
var saved_bg = null            # grabbed panel region, restored before each redraw

func _init(f = null) -> void:
	fe = f

# ---------------------------------------------------------------------------------------------
# navigation model (no screen or input access)
# ---------------------------------------------------------------------------------------------

## first selectable entry index, -1 when the menu has none
static func first_selectable(menu: Menu) -> int:
	for i in menu.entries.size():
		if (menu.entries[i] as Entry).enabled:
			return i
	return -1

## open a menu page on the stack (a submenu keeps its parent below it)
func open(menu: Menu, build: Callable = Callable()) -> void:
	stack.append({"menu": menu, "sel": first_selectable(menu), "build": build})

func depth() -> int:
	return stack.size()

func current_menu() -> Menu:
	return stack[stack.size() - 1]["menu"] as Menu if not stack.is_empty() else null

func current_index() -> int:
	return int(stack[stack.size() - 1]["sel"]) if not stack.is_empty() else -1

## the selected entry, null when the page has no selectable entry
func current_entry() -> Entry:
	var m := current_menu()
	var i := current_index()
	if m == null or i < 0 or i >= m.entries.size():
		return null
	var e: Entry = m.entries[i]
	return e if e.enabled else null

## move the selection dir steps (+1 down, -1 up): wraps around, skips disabled
## entries, stays put when fewer than two entries are selectable
func move(dir: int) -> void:
	var m := current_menu()
	if m == null:
		return
	var n := m.entries.size()
	if n == 0:
		return
	var i := current_index()
	if i < 0:
		stack[stack.size() - 1]["sel"] = first_selectable(m)
		return
	var step := 1 if dir >= 0 else -1
	for _k in n:
		i = (i + step + n) % n
		if (m.entries[i] as Entry).enabled:
			stack[stack.size() - 1]["sel"] = i
			return

## select entry i directly (the mouse path): disabled or missing rows refuse
func select(i: int) -> bool:
	var m := current_menu()
	if m == null or i < 0 or i >= m.entries.size():
		return false
	if not (m.entries[i] as Entry).enabled:
		return false
	stack[stack.size() - 1]["sel"] = i
	return true

## the selected entry for activation, null when nothing may fire
func activate() -> Entry:
	return current_entry()

## leave the current page: false at the root (stays there)
func back() -> bool:
	if stack.size() <= 1:
		return false
	stack.pop_back()
	return true

## rebuild every stacked page (fresh enabled states after an action ran),
## keeping the selection when its entry is still selectable
func refresh() -> void:
	for level in stack:
		var b: Callable = level["build"]
		if b.is_valid():
			level["menu"] = b.call()
		var m: Menu = level["menu"]
		var i := int(level["sel"])
		if i < 0 or i >= m.entries.size() or not (m.entries[i] as Entry).enabled:
			level["sel"] = first_selectable(m)

# ---------------------------------------------------------------------------------------------
# prototype pages (static builders; gating reads Session statics)
# ---------------------------------------------------------------------------------------------

static func play_menu() -> Menu:
	return Menu.new("Play", [
		Entry.new("New Exhibition Game ...", "exhibition_mode"),
		Entry.new("Continue Saved Game ...", "league_select_screen"),
	])

static func league_menu() -> Menu:
	return Menu.new("League", [
		Entry.new("New League ...", "new_league_mode"),
		Entry.new("Open League & Saved Games ...", "league_select_screen"),
		Entry.new("Next League Game ...", "league_calendar_screen", Session.league != null),
	])

static func stats_menu() -> Menu:
	return Menu.new("Statistics", [
		Entry.new("Standings ...", "hub_stats"),
		Entry.new("Not available yet", "", false),
	])

static func settings_menu() -> Menu:
	return Menu.new("Settings", [
		Entry.new("Exhibition Settings ...", "menu_exhibition_settings"),
		Entry.new("Not available yet", "", false),
	])

static func teams_menu() -> Menu:
	return Menu.new("Teams & Players", [
		Entry.new("Not available yet", "", false),
	])

static func sports_central() -> Menu:
	return Menu.new("Sports Central", [
		Entry.new("Play", "", true, play_menu(), play_menu),
		Entry.new("League", "", true, league_menu(), league_menu),
		Entry.new("Teams & Players", "", true, teams_menu(), teams_menu),
		Entry.new("Statistics", "", true, stats_menu(), stats_menu),
		Entry.new("Settings", "", true, settings_menu(), settings_menu),
		Entry.new("Exit", "menu_exit"),
	])

# ---------------------------------------------------------------------------------------------
# drawing (the panel region only; the desk behind it is drawn once per hub run)
# ---------------------------------------------------------------------------------------------

func draw_background() -> void:
	fe.loading_shown = false
	if fe.loop_playing():
		await fe.fade_loop(70)
	fe.desk_toggle = not fe.desk_toggle
	fe.play_loop("tonights" if fe.desk_toggle else "maindesk")
	fe.scr.clearclip()
	var b = fe.bank("easndesk")
	fe.scr.black()
	if b != null:
		fe.scr.drawshape_home(b.find("desk"))
	fe.scr.setfont(fe.font_main)
	await fe.scr.fade_in(Screen8.shape_palette(b.find("!pal")) if b != null else FrontEnd._grey_palette(), 16)
	saved_bg = fe.scr.grab(PANEL_X0, PANEL_Y0, PANEL_X1 - PANEL_X0 + 1, PANEL_Y1 - PANEL_Y0 + 1)

## paint the current page over a solid panel; remembers every row rectangle
## for the mouse hit test
func draw_page() -> void:
	fe.scr.put(saved_bg)
	row_rects.clear()
	var m := current_menu()
	if m == null:
		return
	var scr: Screen8 = fe.scr
	if fe.font_kaufm != null:
		scr.setfont(fe.font_kaufm)
	var fh := scr.font_height()
	var row_h := fh + ROW_PAD
	var w := scr.textwidth(m.title)
	for e in m.entries:
		w = maxi(w, scr.textwidth((e as Entry).display_text()))
	var x0 := (Screen8.W - w) / 2 - 16
	var x1 := (Screen8.W + w) / 2 + 16
	var y1 := ROWS_Y + m.entries.size() * row_h
	row_rects = draw_menu_rect(m, current_index(), true, Rect2i(x0, TITLE_Y - 16, x1 - x0, y1 - TITLE_Y + 16))

## paint a menu (header + rows) inside rect; inactive columns skip the selection
## highlight. rows_small draws the rows in the body font (dense columns).
## Returns the absolute row rectangles for the mouse hit test.
func draw_menu_rect(m: Menu, sel: int, active: bool, rect: Rect2i, rows_small := false) -> Array:
	var out: Array = []
	var scr: Screen8 = fe.scr
	if fe.font_kaufm != null:
		scr.setfont(fe.font_kaufm)
	var fh := scr.font_height()
	var row_h := fh + ROW_PAD
	scr.draw_box(rect.position.x, rect.position.y, rect.end.x, rect.end.y,
		FrontEnd.LIGHT, FrontEnd.FACE, FrontEnd.DARK)
	scr.set_text_colors(FrontEnd.LIGHT if active else FrontEnd.DARK, 0)
	scr.print_text_at((rect.position.x + rect.end.x - scr.textwidth(m.title)) / 2,
		rect.position.y + 16, m.title)
	if rows_small and fe.font_main != null:
		scr.setfont(fe.font_main)
		fh = scr.font_height()
		row_h = fh + ROW_PAD
	var tx := rect.position.x + 12
	for i in m.entries.size():
		var e: Entry = m.entries[i]
		var y := rect.position.y + 16 + fh + ROW_PAD + i * row_h
		out.append(Rect2i(rect.position.x, y - 4, rect.size.x, row_h))
		var t := e.display_text()
		if not e.enabled:
			scr.settextcolor(FrontEnd.DARK, 0xff)
			scr.printstr_at(t, tx, y)
		elif active and i == sel:
			scr.fillrect(rect.position.x, y - 4, rect.size.x, row_h, FrontEnd.DARK)
			scr.set_text_colors(FrontEnd.LIGHT, 0)
			scr.print_text_at(tx, y, t)
		else:
			scr.set_text_colors(FrontEnd.LIGHT if active else FrontEnd.DARK, 0)
			scr.print_text_at(tx, y, t)
	return out

func hit_row(x: int, y: int) -> int:
	for i in row_rects.size():
		if (row_rects[i] as Rect2i).has_point(Vector2i(x, y)):
			return i
	return -1

# ---------------------------------------------------------------------------------------------
# event loop
# ---------------------------------------------------------------------------------------------

## run the hub until an action returns 1 (Exit): submenu pushes/pops, code 2
## redraws the desk, anything else repaints the page. Esc at the root stays put.
func run_hub() -> int:
	var ui: Ui = fe.ui
	open(sports_central(), sports_central)
	await draw_background()
	ui.show_pointer(true)
	ui.reset_events()
	while not ui.keys.is_empty():
		ui.getkey()
	await draw_page()
	while true:
		while not ui.keys.is_empty():
			match ui.getkey():
				UP:
					move(-1)
					await draw_page()
				DOWN:
					move(1)
					await draw_page()
				ENTER:
					var code := await fire(current_entry())
					if code == 1:
						ui.show_pointer(false)
						return 1
				ESC:
					if back():
						await draw_page()
		var e: Dictionary = await ui.wait_event()
		if e.get("type", 0) != 1 or not ui.is_click(e):
			continue
		var i := hit_row(int(e["x"]), int(e["y"]))
		if i < 0:
			continue
		if i == current_index():
			var code := await fire(current_entry())
			if code == 1:
				ui.show_pointer(false)
				return 1
		elif select(i):
			await draw_page()
	return 0

## run the entry: a submenu pushes, a leaf dispatches (code 2 redraws the desk)
func fire(e: Entry) -> int:
	if e == null or not e.enabled:
		return 0
	if e.sub != null:
		open(e.sub, e.build)
		await draw_page()
		return 0
	if e.cb == "":
		return 0
	var keep := Vector2i(fe.ui.px, fe.ui.py)
	fe.ui.show_pointer(false)
	var code = await fe.dispatch(e.cb)
	if not (code is int):
		code = 0
	if code == 1:
		return 1
	refresh()
	if code == 2:
		await draw_background()
	await draw_page()
	fe.ui.set_pointer(keep.x, keep.y)
	fe.ui.show_pointer(true)
	fe.ui.reset_events()
	return 0
