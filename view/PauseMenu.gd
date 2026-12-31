class_name PauseMenu
extends Node2D
## The pause screen of the match (pause_menu 0x1935d): the EA desk picture (EADESK0.QFS while
## paused, EADESK2.QFS after the game) at 640x480 with the menu bar of unk_ceb8f (after the game
## unk_cec4f) in the S1 font: boxes filled with colour 0xf9, light edge 0xfa, dark edge 0xf8
## (draw_menu_items, draw_box), the open entry highlighted (menu_item_draw_normal). The entries run
## the handlers of the original: Back to Game (menu_back_to_game), Exit (exit_game_dialog), Go To Replay
## (menu_go_to_replay), the goalie choices (menu_home_goalie1..menu_away_no_goalie -> Lines.choose_goalie). The other
## entries open the front end screens of the original (controls, settings, statistics, line
## editor, box scores) and are shown but not active in this port.

signal chosen(action: String)

const BAR_H := 18

# [title, x0, x1, items]; item = [label, action, x1 (width of the list), sub list]
const PAUSE_MENU := [
	["Action", 0, 46, 118, [["Back to Game", "back"], ["Save Game ...", ""], ["Sports Desk", ""], ["Exit", "exit"]]],
	["Game", 47, 90, 169, [["Player 1 Controls ...", ""], ["Player 2 Controls ...", ""], ["-", ""],
		["Home Team Goalie \u0003", "goalie:0"], ["Visiting Team Goalie \u0003", "goalie:1"], ["-", ""], ["Settings ...", ""]]],
	["Statistics", 91, 160, 140, [["Statistics Type \u0003", ""], ["Standings ...", ""], ["Teams Sorted By \u0003", ""],
		["Players Sorted By \u0003", ""], ["Goalies Sorted By \u0003", ""]]],
	["Line Editor", 161, 237, 110, [["Home Team ...", ""], ["Visiting Team ...", ""]]],
	["Instant Replay", 238, 344, 107, [["Go To Replay ...", "replay"]]],
	["Game Summary", 345, 454, 140, [["Game Statistics ...", ""], ["Penalty Summary ...", ""], ["Scoring Summary ...", ""], ["Team Scratches ...", ""]]],
]
const END_MENU := [
	["Action", 0, 46, 118, [["Sports Desk", ""], ["Exit", "exit"]]],
	["Statistics", 47, 116, 140, [["Statistics Type \u0003", ""], ["Standings ...", ""], ["Teams Sorted By \u0003", ""],
		["Players Sorted By \u0003", ""], ["Goalies Sorted By \u0003", ""]]],
	["Game Summary", 117, 225, 140, [["Game Statistics ...", ""], ["Penalty Summary ...", ""], ["Scoring Summary ...", ""], ["Team Scratches ...", ""]]],
]

var sim: Sim
var font: Vfn
var desk: Array = []             # [texture, palette] per EADESK variant
var menu: Array = PAUSE_MENU
var variant := 0                 # 0 paused, 2 after the game
var open_menu := 0
var item := 0
var goalie_team := -1            # the goalie list of this team is open
var goalie_item := 0
var colors: PackedColorArray
var text_cache: Dictionary = {}
var photo_cache := {}            # menu art path -> cover Texture2D (gem15/18)
var db: Database = null          # rosters of the match (set by Main; kept for menus needing it)

# New keyboard-driven in-game menu (the default, paused variant only):
# one column of InGameMenu.ITEMS reusing is_user_team gating, an inline
# goalie list reusing Lines.choose_goalie, and an InGameEdit overlay reusing
# ExLineEdit mappings. Leaves without a standalone implementation (stats,
# settings, save, sports) are shown but stay inert; the FrontEnd path routes
# them to the existing screens.
var use_new := false
var ig := InGameMenu.new()
var n_goalie_team := -1
var n_goalie_item := 0
var edit: InGameEdit = null
const N_SUB_CAP := 6

func setup(s: Sim, f: Vfn, bank_loader: Callable) -> void:
	sim = s
	font = f
	visible = false
	z_index = 200
	for n in 3:
		var bank: Shpi = bank_loader.call("eadesk%d" % n) if bank_loader.is_valid() else null
		var entry: Array = [null, PackedColorArray()]
		if bank != null:
			var pal := bank.palette()
			var shape := bank.find("desk")
			if shape != null and shape.is_image() and pal.size() >= 256:
				entry = [shape.to_texture(pal), pal]
		desk.append(entry)

## pause_menu(0) while playing, pause_menu(2) after the game
func open(after_game: bool) -> void:
	variant = 2 if after_game else 0
	menu = END_MENU if after_game else PAUSE_MENU
	open_menu = 0
	item = 0
	goalie_team = -1
	use_new = OS.get_environment("NHL_OLD_MENU") != "1" and not after_game
	ig = InGameMenu.new()
	n_goalie_team = -1
	n_goalie_item = 0
	edit = null
	colors = desk[variant][1]
	visible = true
	# the 640x480 screen on the match view (as a VGA monitor shows both modes),
	# centred by Main via position
	scale = Vector2(320.0 / 640.0, 200.0 / 480.0)

func close() -> void:
	visible = false

func _col(i: int, fallback: Color) -> Color:
	return colors[i] if colors.size() > i else fallback

func _text(s: String, color: Color) -> Texture2D:
	if font == null:
		return null
	var key := s + "|" + color.to_html()
	if not text_cache.has(key):
		text_cache[key] = ImageTexture.create_from_image(font.render(s, color))
	return text_cache[key]

## menu photo backdrop in the 640x480 draw box. The gem15 pause art keeps its
## full width here (cover-cropping 640x480 would cut ~27% off the sides, like
## the Screen8 path did before the wide canvas): the art is fitted to the box
## width with its aspect kept and centered vertically over the dark fill, so
## the whole image shows. Other art keeps the exact cover behavior.
func _photo(path: String) -> void:
	if not photo_cache.has(path):
		photo_cache[path] = _fit_photo(path)
	var e: Array = photo_cache[path]
	if e.is_empty():
		draw_rect(Rect2(0, 0, 640, 480), Color(0.015, 0.015, 0.03))
		return
	draw_rect(Rect2(0, 0, 640, 480), Color(0.015, 0.015, 0.03))
	draw_texture(e[0], Vector2(0, e[1]))

## [cover texture, y offset] for the draw box: full-width aspect fit for the
## gem15 pause art, exact 640x480 cover otherwise. [] when the art is missing.
func _fit_photo(path: String) -> Array:
	if path == PhotoBg.GEM_PAUSE:
		var src := PhotoBg.load_image_file(path)
		if src == null or src.is_empty() or src.get_width() <= 0:
			return []
		var h := maxi(1, int(round(640.0 * src.get_height() / src.get_width())))
		var tex := PhotoBg.texture(path, 640, h)
		if tex == null:
			return []
		return [tex, (480 - h) / 2]
	var tex := PhotoBg.texture(path, 640, 480)
	if tex == null:
		return []
	return [tex, 0]

func _draw() -> void:
	var tex: Texture2D = desk[variant][0] if desk.size() > variant else null
	if use_new:
		_photo(PhotoBg.GEM_EDIT if edit != null else PhotoBg.GEM_PAUSE)
		_draw_new()
		return
	if tex != null:
		draw_texture(tex, Vector2.ZERO)
	else:
		draw_rect(Rect2(0, 0, 640, 480), Color(0.1, 0.1, 0.15))
	var light := _col(0xfa, Color(0.9, 0.9, 0.9))
	var face := _col(0xf9, Color(0.5, 0.5, 0.55))
	var dark := _col(0xf8, Color(0.2, 0.2, 0.25))
	# the bar, then the free part of the bar up to the right edge
	for m in menu.size():
		var e: Array = menu[m]
		_box(e[1], 0, e[2], BAR_H, light, face, dark)
		if m == open_menu:
			draw_rect(Rect2(e[1] + 1, 1, e[2] - e[1] - 2, BAR_H - 1), dark)
		_label(e[0], e[1] + 3, 2, light)
	var last: Array = menu[menu.size() - 1]
	_box(last[2] + 1, 0, 0x27f, BAR_H, light, face, dark)
	# the open list
	var cur: Array = menu[open_menu]
	var items: Array = cur[4]
	var x0: int = cur[1]
	var w: int = cur[3]
	for i in items.size():
		var y := BAR_H + 1 + i * 18
		var it: Array = items[i]
		_box(x0, y, x0 + w, y + 17, light, face, dark)
		if it[0] == "-":
			draw_line(Vector2(x0 + 4, y + 9), Vector2(x0 + w - 4, y + 9), dark)
			continue
		var active: bool = it[1] != ""
		if i == item and goalie_team < 0 and active:
			draw_rect(Rect2(x0 + 1, y + 1, w - 2, 16), dark)
		_label(it[0], x0 + 3, y + 2, light if active else dark.lerp(face, 0.5))
	if goalie_team >= 0:
		_draw_goalie_list(x0 + w + 1, BAR_H + 1 + item * 18)

func _box(x0: int, y0: int, x1: int, y1: int, light: Color, face: Color, dark: Color) -> void:
	draw_rect(Rect2(x0, y0, x1 - x0 + 1, y1 - y0 + 1), face)
	draw_line(Vector2(x0, y0), Vector2(x1 - 1, y0), light)
	draw_line(Vector2(x0, y0), Vector2(x0, y1 - 1), light)
	draw_line(Vector2(x1, y0 + 1), Vector2(x1, y1), dark)
	draw_line(Vector2(x0 + 1, y1), Vector2(x1, y1), dark)

func _label(s: String, x: int, y: int, color: Color) -> void:
	var t := _text(s, color)
	if t != null:
		draw_texture(t, Vector2(x, y))

## the goalie choice (unk_cee4f / unk_ceeaf): the two goalies of the line table and NONE, the
## current one marked (glyph 1 selected, 2 not)
func goalie_choices(t: int) -> Array:
	var team := sim.teams[t]
	var out: Array = []
	var lt := Lines.line_table(team)
	for g in 2:
		var r: int = lt[0x24 + g] - 25 if lt.size() > 0x25 else -1
		var name := "NONE"
		if team.info != null and r >= 0 and team.info.goalies.size() > r:
			var p: Database.Player = team.info.goalies[r]
			name = "%02d %s. %s" % [p.number, p.first.left(1), p.last]
		out.append(name)
	out.append("NONE")
	return out

func _goalie_selected(t: int) -> int:
	var w := Entity.to_s16(sim.teams[t].goalie_request)
	if w < 0:
		return 2
	return w & 1

func _draw_goalie_list(x0: int, y0: int) -> void:
	var light := _col(0xfa, Color(0.9, 0.9, 0.9))
	var face := _col(0xf9, Color(0.5, 0.5, 0.55))
	var dark := _col(0xf8, Color(0.2, 0.2, 0.25))
	var names := goalie_choices(goalie_team)
	var sel := _goalie_selected(goalie_team)
	for i in names.size():
		var y := y0 + i * 18
		_box(x0, y, x0 + 190, y + 17, light, face, dark)
		if i == goalie_item:
			draw_rect(Rect2(x0 + 1, y + 1, 188, 16), dark)
		var mark := "\u0001" if i == sel else "\u0002"
		_label(mark + " " + names[i], x0 + 3, y + 2, light)

## keyboard / joystick: left and right walk the bar, up and down the list, A selects, B / Esc go
## back (the pause key closes the screen)
func input(dir: int, select: bool, back: bool) -> void:
	if use_new:
		# legacy transport carries confirm/back only; expand to the new mapping
		new_input(dir == 0, dir == 4, dir == 6, dir == 2, select, back, false, false)
		return
	if goalie_team >= 0:
		if dir == 0:
			goalie_item = (goalie_item + 2) % 3
		elif dir == 4:
			goalie_item = (goalie_item + 1) % 3
		elif select:
			Lines.choose_goalie(sim, goalie_team, goalie_item if goalie_item < 2 else -1)
			goalie_team = -1
		elif back or dir == 6:
			goalie_team = -1
		queue_redraw()
		return
	var items: Array = menu[open_menu][4]
	if dir == 2:
		open_menu = (open_menu + 1) % menu.size()
		item = 0
	elif dir == 6:
		open_menu = (open_menu + menu.size() - 1) % menu.size()
		item = 0
	elif dir == 4:
		item = (item + 1) % items.size()
	elif dir == 0:
		item = (item + items.size() - 1) % items.size()
	elif select:
		_activate(items[item][1])
	elif back:
		chosen.emit("back" if variant == 0 else "")
	queue_redraw()

func _activate(action: String) -> void:
	if action == "":
		return
	if action.begins_with("goalie:"):
		goalie_team = int(action.substr(7))
		if not sim.is_user_team(goalie_team):
			goalie_team = -1
			return
		goalie_item = _goalie_selected(goalie_team)
		return
	chosen.emit(action)

## mouse: a click on a bar entry opens its list, on a list entry runs it
## (pos is in view coordinates; the menu itself is offset to the centre of the view)
func click(pos: Vector2) -> void:
	if not visible or use_new:
		return   # the new in-game menu is keyboard-driven
	var p := Vector2((pos.x - position.x) / scale.x, (pos.y - position.y) / scale.y)
	for m in menu.size():
		var e: Array = menu[m]
		if p.y <= BAR_H and p.x >= e[1] and p.x <= e[2]:
			open_menu = m
			item = 0
			goalie_team = -1
			queue_redraw()
			return
	var cur: Array = menu[open_menu]
	var items: Array = cur[4]
	if p.x >= cur[1] and p.x <= cur[1] + cur[3]:
		var i := int((p.y - BAR_H - 1) / 18)
		if i >= 0 and i < items.size():
			item = i
			_activate(items[i][1])
			queue_redraw()

# ---------------------------------------------------------------------------------------------
# new keyboard-driven in-game menu (the default)
# ---------------------------------------------------------------------------------------------

## human control per side from the live sim (the existing team-control state)
func _n_users() -> Array:
	if sim == null:
		return [false, false]
	return [sim.is_user_team(0), sim.is_user_team(1)]

## full Genesis-button input: arrows navigate, confirm is C/Enter, back is
## X/Esc, btn_a is A (options), btn_b is B (attribute). Main._pause_input
## samples the p1_/menu_ wires into these.
func new_input(up: bool, down: bool, left: bool, right: bool, confirm: bool, back: bool, btn_a: bool, btn_b: bool) -> void:
	if edit != null:
		_n_edit_input(up, down, left, right, confirm, back, btn_a, btn_b)
		return
	if n_goalie_team >= 0:
		if up:
			n_goalie_item = (n_goalie_item + 2) % 3
		elif down:
			n_goalie_item = (n_goalie_item + 1) % 3
		elif confirm:
			Lines.choose_goalie(sim, n_goalie_team, n_goalie_item if n_goalie_item < 2 else -1)
			n_goalie_team = -1
		elif back or left:
			n_goalie_team = -1
		queue_redraw()
		return
	if ig.exit_confirm >= 0:
		if left or right or up or down:
			ig.exit_confirm = 1 - ig.exit_confirm
		elif confirm:
			if ig.exit_confirm == 1:
				ig.exit_confirm = -1
				chosen.emit("exit")
				return
			ig.exit_confirm = -1
		elif back:
			ig.exit_confirm = -1
		queue_redraw()
		return
	var u := _n_users()
	if up:
		ig.move(-1, u[0], u[1])
	elif down:
		ig.move(1, u[0], u[1])
	elif confirm:
		_n_activate()
	elif back and not ig.back():
		chosen.emit("back")
	queue_redraw()

## run the selected entry; disabled entries never activate
func _n_activate() -> void:
	var u := _n_users()
	match ig.activate(u[0], u[1]):
		"back":
			chosen.emit("back")
		"replay":
			chosen.emit("replay")
		"edit_home":
			_n_open_edit(0)
		"edit_away":
			_n_open_edit(1)
		"goalie_home":
			n_goalie_team = 0
			n_goalie_item = _goalie_selected(0)
		"goalie_away":
			n_goalie_team = 1
			n_goalie_item = _goalie_selected(1)
		"exit":
			ig.exit_confirm = 0
		_:   # stats/summaries/settings/save/sports need the front end: inert here
			pass

## open the dedicated line editor for either side; a CPU side opens read-only
func _n_open_edit(side: int) -> void:
	var u := _n_users()
	if sim == null or sim.teams.size() <= side:
		return
	var team: Team = sim.teams[side]
	if team == null or team.info == null:
		return
	var oog := {}
	for r in 28:
		if team.entity_of[r] <= -3:
			oog[r] = true
	var ed := InGameEdit.new(side)
	var gf := LinePresets.game_files(self)
	ed.load_team(team.info.index, team.info, Lines.line_table(team), oog,
		LinePresets.original_of(team.info, gf))
	ed.bench = team.game_dressed.duplicate()
	ed.read_only = not (u[0] if side == 0 else u[1])
	edit = ed

## apply the editor table to the live match (line assignments only; score,
## period, clock, penalties, statistics and player state untouched) and exit
func _n_apply_edit() -> void:
	if edit == null or edit.read_only:
		edit = null
		return
	var team: Team = sim.teams[edit.team_side]
	var live := Lines.line_table(team)
	for i in mini(edit.lt.size(), live.size()):
		live[i] = edit.lt[i]
	edit = null

## default table for Use Default Lines: the saved formation reconstructed
## against the current roster (empty when none is saved yet, so run_option
## refuses instead of substituting something else)
func _n_default_lt(side: int) -> PackedByteArray:
	var team: Team = sim.teams[side]
	if team == null or team.info == null:
		return PackedByteArray()
	var orig := edit.original if edit != null else Lines.default_line_table()
	return LinePresets.load_default(team.info.index, team.info, orig)

## editor input: normal mode arrows navigate / C substitutes / A options /
## B cycles the attribute / X exits applying; sub mode arrows + B cycle
## candidates/attributes; options mode navigates the three choices.
func _n_edit_input(up: bool, down: bool, left: bool, right: bool, confirm: bool, back: bool, btn_a: bool, btn_b: bool) -> void:
	var ed := edit
	if ed == null:
		return
	if ed.mode == "options":
		if up:
			ed.move_options(-1)
		elif down:
			ed.move_options(1)
		elif confirm:
			_n_edit_option_choose()
		elif back:
			ed.cancel_options()
		queue_redraw()
		return
	if ed.mode == "sub":
		var cands := ed.candidates(ed.sub_slot)
		if up:
			if ed.move_candidate(-1, cands.size()):
				InGameEdit.follow_sub(ed, cands.size(), N_SUB_CAP)
		elif down:
			if ed.move_candidate(1, cands.size()):
				InGameEdit.follow_sub(ed, cands.size(), N_SUB_CAP)
		elif left:
			ed.cycle_attr(-1)
		elif right or btn_b:
			ed.cycle_attr(1)
		elif confirm:
			if ed.sub_cursor >= 0 and ed.sub_cursor < cands.size():
				ed.confirm_sub(int(cands[ed.sub_cursor]))
			else:
				ed.cancel_sub()
		elif back:
			ed.cancel_sub()
		queue_redraw()
		return
	if up:
		ed.move_up_down(-1)
	elif down:
		ed.move_up_down(1)
	elif left:
		ed.move_left_right(-1)
	elif right:
		ed.move_left_right(1)
	elif btn_b:
		ed.cycle_attr(1)
	elif confirm:
		ed.begin_sub()
	elif btn_a:
		ed.open_options()
	elif back:
		_n_apply_edit()   # Use These Lines and Exit (no default files written)
	queue_redraw()

func _n_edit_option_choose() -> void:
	var ed := edit
	if ed == null:
		return
	var msg := ed.run_option(ed.options, _n_default_lt(ed.team_side),
		func(lt: PackedByteArray) -> bool: return LinePresets.save_default(ed.team_id, lt, ed.info))
	ed.cancel_options()
	if msg == "refused":
		return

## text width through the VFN font (fallback 8px per char)
func _n_tw(s: String) -> int:
	if font != null:
		return font.text_width(s)
	return s.length() * 8

func _n_th() -> int:
	if font != null:
		return font.height
	return 12

## clip a string to a pixel width (columns never expand or overlap)
func _n_clip(s: String, max_w: int) -> String:
	var t := s
	while t.length() > 1 and _n_tw(t) > max_w:
		t = t.left(t.length() - 1)
	return t

func _n_row(s: String, x: int, y: int, selected: bool, enabled: bool, w: int) -> void:
	var light := _col(0xfa, Color(0.92, 0.92, 0.94))
	var face := _col(0xf9, Color(0.5, 0.5, 0.55))
	var dark := _col(0xf8, Color(0.2, 0.2, 0.25))
	if selected and enabled:
		draw_rect(Rect2(x, y, w, _n_th() + 6), light)
		_label(s, x + 4, y + 3, Color(0.04, 0.04, 0.08))
	else:
		_label(s, x + 4, y + 3, light if enabled else dark.lerp(face, 0.5))

func _n_red_row(s: String, x: int, y: int, w: int) -> void:
	draw_rect(Rect2(x, y, w, _n_th() + 6), Color(0.82, 0.10, 0.10))
	_label(s, x + 4, y + 3, Color.WHITE)

## candidate row text without touching the working table
func _n_cand_text(ed: InGameEdit, slot: int, roster: int) -> String:
	return ed.cand_text(slot, roster)

## single-column menu + goalie list + exit confirm + legend
func _draw_new() -> void:
	var u := _n_users()
	if edit != null:
		_draw_new_edit()
		return
	var x := 200
	var w := 240
	var y := 90
	for i in ig.n_items():
		_n_row(ig.label_at(i), x, y + i * 22, i == ig.sel, ig.enabled_at(i, u[0], u[1]), w)
	if n_goalie_team >= 0:
		var names := goalie_choices(n_goalie_team)
		var sel := _goalie_selected(n_goalie_team)
		var gy: int = y + ig.sel * 22
		for i in names.size():
			var mark := ">" if i == sel else " "
			_n_row(("[*] " if i == n_goalie_item else "[ ] ") + mark + " " + names[i],
				x + w + 8, gy + i * 22, i == n_goalie_item, true, 200)
	if ig.exit_confirm >= 0:
		# the goalie-list pattern: the question with No/Yes to the right of
		# the menu, over the same photo background (no popup of its own)
		var qy: int = y + 8 * 22
		_label("Exit the game?", x + w + 8, qy, Color.WHITE)
		for i in 2:
			_n_row("No" if i == 0 else "Yes", x + w + 8, qy + 22 + i * 22,
				i == ig.exit_confirm, true, 100)
		_label("C/Enter: confirm  X/Esc: cancel", x + w + 8, qy + 22 + 2 * 22, Color(0.45, 0.45, 0.52))
		return
	var legend := "UP/DOWN: select  C/Enter: open  X/Esc: " + ("back to game" if ig.page == "" else "back")
	_label(legend, x, y + ig.n_items() * 22 + 8, Color(0.45, 0.45, 0.52))

## eight-region editor: centered title, four 25%-width columns, uniform upper
## sections (a forward line plus its pair/extra section each) over lower
## special teams, legend reserved at the bottom
func _draw_new_edit() -> void:
	var ed := edit
	if ed == null:
		return
	var title := ed.title_text()
	_label(title, int((640 - _n_tw(title)) / 2), 0, Color(0.92, 0.92, 0.94))
	if ed.mode == "sub":
		_draw_new_sub(ed)
		return
	var pitch := 17
	for c in 4:
		var x := c * 160
		var y := 20
		for it in InGameEdit.upper_items(c):
			var d: Dictionary = it
			if str(d.get("kind", "")) == "head":
				_label(str(d.get("text", "")), x + 4, y, Color.WHITE)
			else:
				var t := _n_clip(ed.entry_text(int(d.get("slot", -1))), 152)
				var is_cur := ed.mode == "normal" and ed.col == c and ed.cursor_slot() == int(d.get("slot", -1))
				_n_row(t, x, y, is_cur, not ed.read_only, 156)
			y += pitch
		_label(str((InGameEdit.LOWER_TITLES as Array)[c]), x + 4, y, Color.WHITE)
		y += pitch
		for s in (InGameEdit.LOWER as Array)[c]:
			var t := _n_clip(ed.entry_text(int(s)), 152)
			var is_cur := ed.mode == "normal" and ed.col == c and ed.cursor_slot() == int(s)
			_n_row(t, x, y, is_cur, not ed.read_only, 156)
			y += pitch
	if ed.mode == "options":
		var bx := 170
		var by := 190
		draw_rect(Rect2(bx, by, 300, 3 * 22 + 8), Color(0.04, 0.04, 0.08))
		for i in InGameEdit.OPTIONS.size():
			_n_row(str((InGameEdit.OPTIONS as Array)[i]), bx + 4, by + 4 + i * 22, i == ed.options, true, 292)
		_label("UP/DOWN: choose  C/Enter: select  X/Esc: cancel", 170, by + 3 * 22 + 12, Color(0.45, 0.45, 0.52))
		return
	var ly := 404
	var legend := ["X/Esc: Back", "B: Toggle Player Attribute",
		"UP/DOWN/LEFT/RIGHT: navigation"] if ed.read_only else InGameEdit.legend_normal()
	for l in legend:
		_label(str(l), 8, ly, Color(0.45, 0.45, 0.52))
		ly += 12

## substitution mode: bright-red pinned target at the top of its column,
## scrolling candidates underneath (target never scrolls away)
func _draw_new_sub(ed: InGameEdit) -> void:
	var pitch := 17
	var x := ed.sub_col * 160
	var y := 20
	_n_red_row(_n_clip(ed.entry_text(ed.sub_slot), 152), x, y, 156)
	y += pitch
	var cands := ed.candidates(ed.sub_slot)
	for i in range(ed.sub_scroll, mini(ed.sub_scroll + N_SUB_CAP, cands.size())):
		var t := _n_clip(_n_cand_text(ed, ed.sub_slot, int(cands[i])), 152)
		_n_row(t, x, y + (i - ed.sub_scroll) * pitch, i == ed.sub_cursor, true, 156)
	var ly := 424
	for l in InGameEdit.legend_sub():
		_label(str(l), 8, ly, Color(0.45, 0.45, 0.52))
		ly += 12
