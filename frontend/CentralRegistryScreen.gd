class_name CentralRegistryScreen
extends RefCounted
## The Central Registry: two rosters side by side, each with its database, set and team, and what is
## opened from them (`popup_kind`): a list to choose from, the editor of a player, a question. A
## model fed by handle_key and point; page() is what MenuSheet shows, FrontMenu.open_registry runs it.

const CRM := preload("res://frontend/CentralRegistryModel.gd")
const FOCUS_DATABASE := 0
const FOCUS_SET := 1
const FOCUS_TEAM := 2
const FOCUS_CREATE := 3
const FOCUS_PLAYERS := 4
const FOCUS_COUNT := 5
const FREE_AGENT_VALUE := -1
const CONFIRMS := ["transfer_confirm", "delete_confirm"]   # labels: the question, Yes, No

var model = null
var columns: Array = []
var active := 0
var focus := [FOCUS_TEAM, FOCUS_TEAM]
var popup_kind := ""
var popup_title := ""
var popup_index := 0
var popup_notice := ""
var popup_values: Array = []
var popup_labels := PackedStringArray()
var popup_edit = null
var popup_editing := false
var popup_text := ""
var wrote := false                 # something was written: the menu has to read its players again
var popup_transfer_player = null
var popup_transfer_source_team := FREE_AGENT_VALUE
var popup_transfer_destination_team := FREE_AGENT_VALUE
var popup_delete_player = null
var popup_delete_index := -1

func _init(registry_model = null) -> void:
	model = registry_model if registry_model != null else CRM.new()
	reset()

func reset() -> void:
	columns.clear()
	for _i in 2:
		var column = model.new_column(0, 0, false, CRM.MODE_CURRENT)
		_load_column(column)
		columns.append(column)
	active = 0
	focus = [FOCUS_TEAM, FOCUS_TEAM]
	close_popup()

func _load_column(column) -> bool:
	if column == null:
		return false
	if model.load_set(column.set_index, column.mode) == null:
		column.load_error = model.error_for(column.set_index, column.mode)
		return false
	column.load_error = ""
	var count: int = model.team_count(column.set_index, column.mode)
	if column.team_index < 0 or column.team_index >= count:
		column.team_index = 0
		column.free_agents = false
		column.selected_row = 0
	_follow(column)
	return true

func _rows(column) -> Array:
	return model.column_rows(column, false)

func _selected(column):
	return model.column_player(column, false)

func can_create(column_index: int) -> bool:
	var column = columns[column_index] if column_index >= 0 and column_index < columns.size() else null
	return column != null and column.free_agents \
		and model.can_create_free_agent(column.set_index, column.mode)

func delete_available() -> bool:
	var column = columns[active] if active >= 0 and active < columns.size() else null
	return column != null and int(column.mode) == CRM.MODE_CURRENT \
		and bool(column.free_agents) and not model.column_read_only(column) \
		and _selected(column) != null

func transfer_available() -> bool:
	return columns.size() == 2 and bool(_transfer_check()["ok"])

func transfer_label() -> String:
	return "Transfer to Roster %d" % ((1 - active) + 1)

func _transfer_check() -> Dictionary:
	if columns.size() != 2:
		return {"ok": false, "error": "Select a source and destination column."}
	var source = columns[active]
	var destination = columns[1 - active]
	var source_team: int = FREE_AGENT_VALUE if source.free_agents else int(source.team_index)
	var destination_team: int = FREE_AGENT_VALUE if destination.free_agents \
		else int(destination.team_index)
	return model.transfer_check(source.set_index, source.mode, source_team,
		_selected(source), destination.set_index, destination.mode, destination_team)

func _focus_order(column) -> Array:
	var order := [FOCUS_DATABASE, FOCUS_SET, FOCUS_TEAM]
	var at := columns.find(column)
	if at >= 0 and can_create(at):
		order.append(FOCUS_CREATE)
	if column != null and not _rows(column).is_empty():
		order.append(FOCUS_PLAYERS)
	return order

func _focus_step(column, from: int, dir: int) -> int:
	var order := _focus_order(column)
	if order.is_empty():
		return FOCUS_TEAM
	var at := order.find(from)
	if at < 0:
		at = 0
	return int(order[(at + dir + order.size()) % order.size()])

func _normalize_focus(column) -> void:
	var at := columns.find(column)
	if at < 0:
		return
	if not _focus_order(column).has(int(focus[at])):
		focus[at] = FOCUS_TEAM

func _follow(column) -> void:
	if column == null:
		return
	var rows := _rows(column)
	if rows.is_empty():
		column.selected_row = 0
	else:
		column.selected_row = clampi(column.selected_row, 0, rows.size() - 1)
	_normalize_focus(column)

# ---------------------------------------------------------------------------------------------
# the page
# ---------------------------------------------------------------------------------------------

const LIST_X := [96, 990]
const LIST_W := 834
const HEAD_PITCH := 46
const LIST_Y := MenuPaint.TOP + 276          # the players, under the selectors and their own heading
const PLAYER_PITCH := 44
const PLAYER_CAP := 12

const ABOUT := {
	"database": "Current is the roster you play with, and the one you can edit. Original is the roster as it came, only to look at. Online, everyone plays with Original.",
	"set": "Every roster set has its own teams and players.",
	"team": "Free agents are the players without a team. They are at the end of the list.",
	"create_kind": "Goalies and the others have different ratings.",
	"text": "At most 15 plain letters, no accents or umlauts.",
	"number": "From 0 to 99. Step it with left and right, or type it.",
	"position": "C centre, L and R the wings, D defence, G goalie.",
	"hand": "The hand he plays with.",
	"cancel": "Leave him as he was.",
	"create": "He joins the free agents of this roster set.",
	"save": "Write the changes into this roster set.",
	"delete": "Take this free agent out of the roster set for good.",
}

## the page as it is now, for MenuSheet.page(); `pad`: the player holds a pad
func page(pad := false) -> Dictionary:
	if popup_kind == "" or popup_kind in CONFIRMS or popup_values == ["close"]:
		var p := {"title": "Central Registry", "paint": paint,
			"shown": [active, focus.duplicate(), columns.map(_shown)],
			"hints": [["move", "Move"], ["change", "Roster"], ["confirm", "Open"], ["escape", "Back"]]}
		if popup_kind in CONFIRMS:
			p["ask"] = {"lines": [popup_labels[0]], "answers": ["Yes", "No"], "sel": popup_index - 1}
		elif popup_kind != "":
			p["ask"] = {"lines": [popup_title, popup_notice], "answers": ["Close"], "sel": 0, "hints": [["confirm", "Close"]]}
		return p
	if popup_edit == null:
		return {"title": "Roster %d: %s" % [active + 1, popup_title.to_lower()], "sel": popup_index,
			"rows": Array(popup_labels).map(func(l): return MenuSheet.row(l)),
			"help": ["", popup_notice if popup_notice != "" else ABOUT[popup_kind]],
			"hints": [["move", "Move"], ["confirm", "Choose"], ["escape", "Cancel"]]}
	return _editor(pad)

func _editor(pad: bool) -> Dictionary:
	var fields: Array = popup_edit.field_rows()
	var rows := []
	for i in popup_labels.size():
		var s := popup_labels[i]
		if i >= fields.size():
			rows.append(MenuSheet.row(s))
			continue
		var at := s.find(": ")
		var typed: bool = popup_editing and i == popup_index
		rows.append(MenuSheet.row(s.left(at), s.substr(at + 2), "go" if typed or fields[i]["kind"] == "text" else "value"))
	var id := _player_current_id()
	var kind := str(_player_field_row(id).get("kind", id))
	var about := str(ABOUT.get("create" if id == "save" and popup_kind == "create" else kind, ""))
	if kind == "rating":
		var att := int(_player_field_row(id)["att"])
		about = "From %d to %d in steps of 5. Step it with left and right, or type it." % [
			CRM.rating_display(CRM.attribute_min(popup_edit.goalie, att)), CRM.rating_display(CRM.attribute_max(popup_edit.goalie, att))]
	elif kind == "transfer":
		about = "Move him to %s, the team open in the other roster." % team_label(1 - active)
	var p := {"title": popup_title, "rows": rows, "sel": popup_index,
		"help": ["", popup_notice if popup_notice != "" else about]}
	if popup_editing:
		p["hints"] = ControlSetup.typing_hints(pad)
	else:
		p["hints"] = [["move", "Move"], ["confirm", "Type" if kind in ["text", "number", "rating"] else "Select"], ["escape", "Cancel"]]
		if rows[popup_index]["kind"] == "value":
			p["hints"].insert(1, ["change", "Change"])
	return p

## what paint shows of a column
func _shown(column) -> Array:
	var c := columns.find(column)
	return [database_row_text(c), set_row_text(c), team_row_text(c), can_create(c), column.selected_row,
		_rows(column).map(player_line)]

func paint(on: MenuPaint) -> void:
	for c in 2:
		_paint_column(on, c)

func _paint_column(on: MenuPaint, c: int) -> void:
	const BODY := MenuPaint.BODY
	var x: int = LIST_X[c]
	var column = columns[c]
	on._rect(x - 16, MenuPaint.TOP - 16, LIST_W + 32, LIST_Y + PLAYER_CAP * PLAYER_PITCH + 32 - MenuPaint.TOP, MenuPaint.PANEL)
	on._text("Roster %d" % (c + 1), x + 24, MenuPaint.TOP + 6, MenuView.AMBER if c == active else MenuPaint.SOFT, BODY)
	var heads := [database_row_text(c), set_row_text(c), team_row_text(c)]
	if column_error(c) != "":
		heads[FOCUS_TEAM] = "Team: Unavailable"
	if can_create(c):
		heads.append("Create a player")
	for i in heads.size():
		var parts: PackedStringArray = str(heads[i]).split(": ", true, 1)
		on._row(MenuSheet.row(parts[0], parts[1] if parts.size() > 1 else ""), i, x, MenuPaint.TOP + (i + 1) * HEAD_PITCH, LIST_W,
			HEAD_PITCH, BODY, c == active and int(focus[c]) == i, "head%d" % c)
	var rows := _rows(column)
	if rows.is_empty():
		on._wrapped(column_error(c) if column_error(c) != "" else ("No free agents" if column.free_agents else "No players"),
			x + 24, LIST_Y, LIST_W - 48, MenuPaint.SOFT, BODY)
		return
	var first := MenuPaint.first_row(column.selected_row, rows.size(), PLAYER_CAP)
	var last := mini(rows.size(), first + PLAYER_CAP)
	var head_y := LIST_Y - on.v.th(MenuPaint.SMALL) - 8
	for t in [["No", x + 24], ["Pos", x + 92], ["Player", x + 170]]:
		on._text(t[0], t[1], head_y, MenuView.AMBER, MenuPaint.SMALL)
	var count := "%d-%d of %d" % [first + 1, last, rows.size()]
	on._text(count, x + LIST_W - 24 - on.v.tw(count, MenuPaint.SMALL), head_y, MenuPaint.SOFT, MenuPaint.SMALL)
	for i in range(first, last):
		var y := LIST_Y + (i - first) * PLAYER_PITCH
		var ty := y + (PLAYER_PITCH - on.v.th(BODY)) / 2
		var here: bool = c == active and int(focus[c]) == FOCUS_PLAYERS and i == column.selected_row
		if here:
			on._rect(x, y + 1, LIST_W, PLAYER_PITCH - 2, MenuView.PAPER)
		var ink := MenuView.INK if here else MenuView.WHITE
		var number := str(rows[i].number)
		on._text(number, x + 62 - on.v.tw(number, BODY), ty, ink, BODY)
		on._text(rows[i].position, x + 92, ty, ink, BODY)
		on._text(on.v.elide_text(rows[i].full_name(), LIST_W - 194, BODY), x + 170, ty, ink, BODY)
		on._hit(x, y, LIST_W, PLAYER_PITCH, "player%d" % c, i)

## what the mouse is over (MenuSheet.mouse) becomes the selection; into the other roster only by a click
func point(at: Dictionary, clicked: bool) -> void:
	if popup_editing or popup_values == ["close"]:
		return
	if popup_kind != "":
		var i := int(at["answer"]) + 1 if int(at["answer"]) >= 0 else int(at["row"])
		if i >= 0 and i != popup_index:
			popup_index = i
			popup_notice = ""
		return
	if not at["own"] is Dictionary:
		return
	var c := int(str(at["own"]["a"]).right(1))
	if c != active and not clicked:
		return
	if str(at["own"]["a"]).begins_with("player"):
		row_click(c, at["own"]["b"])
	else:
		focus_selector(c, at["own"]["b"])

# ---------------------------------------------------------------------------------------------
# keys
# ---------------------------------------------------------------------------------------------

func handle_key(key: int) -> bool:
	if popup_kind != "":
		_popup_key(key)
		return false
	match key:
		MenuHub.UP:
			_move(-1)
		MenuHub.DOWN:
			_move(1)
		MenuHub.LEFT:
			set_active(0)
		MenuHub.RIGHT:
			set_active(1)
		MenuHub.ENTER:
			activate()
		MenuHub.ESC:
			return true
	return false

func set_active(index: int) -> void:
	active = clampi(index, 0, 1)
	_normalize_focus(columns[active])

func _move(dir: int) -> void:
	var column = columns[active]
	var f := int(focus[active])
	if f == FOCUS_PLAYERS:
		var next: int = column.selected_row + dir
		if next >= 0 and next < _rows(column).size():
			model.column_select_row(column, next, false)
			_follow(column)
			return
	var next_focus := _focus_step(column, f, dir)
	focus[active] = next_focus
	if next_focus == FOCUS_PLAYERS:
		model.column_select_row(column, column.selected_row, false)
		_follow(column)

func activate() -> void:
	if popup_kind != "":
		_popup_activate()
		return
	var column = columns[active]
	match int(focus[active]):
		FOCUS_DATABASE:
			_open_database_popup()
		FOCUS_SET:
			_open_set_popup()
		FOCUS_TEAM:
			_open_team_popup()
		FOCUS_CREATE:
			_open_create_kind_popup()
		FOCUS_PLAYERS:
			_open_player_popup()

func _open_database_popup() -> void:
	var column = columns[active]
	popup_kind = "database"
	popup_title = "Database"
	popup_values = [CRM.MODE_CURRENT, CRM.MODE_ORIGINAL]
	popup_labels = PackedStringArray(CRM.MODE_NAMES)
	popup_index = clampi(int(column.mode), 0, popup_values.size() - 1)
	popup_notice = ""

func _open_set_popup() -> void:
	var column = columns[active]
	popup_kind = "set"
	popup_title = "Roster Set"
	popup_values.clear()
	var labels := PackedStringArray()
	for i: int in model.set_numbers():
		popup_values.append(i)
		labels.append(model.set_display_name(i))
	popup_labels = labels
	popup_index = maxi(0, popup_values.find(int(column.set_index)))
	popup_notice = ""

func _open_team_popup() -> void:
	var column = columns[active]
	var entries := team_entries(active)
	popup_kind = "team"
	popup_title = "Team"
	popup_values.clear()
	var labels := PackedStringArray()
	for entry in entries:
		popup_values.append(int(entry["value"]))
		labels.append(str(entry["text"]))
	popup_labels = labels
	popup_index = 0
	var want: int = FREE_AGENT_VALUE if column.free_agents else int(column.team_index)
	for i in popup_values.size():
		if int(popup_values[i]) == want:
			popup_index = i
			break
	popup_notice = ""

func _open_create_kind_popup() -> void:
	if not can_create(active):
		return
	popup_kind = "create_kind"
	popup_title = "Create Free Agent"
	popup_values = [false, true]
	popup_labels = PackedStringArray(["Player", "Goalie"])
	popup_index = 0
	popup_notice = ""
	popup_edit = null
	popup_editing = false
	popup_text = ""

func _open_create_form(goalie: bool) -> void:
	var column = columns[active]
	var create = model.create_player(column.set_index, goalie, column.mode)
	if create == null:
		popup_notice = "A free agent cannot be created in this roster set."
		return
	popup_kind = "create"
	popup_title = "Create " + ("Goalie" if goalie else "Player")
	popup_index = 0
	popup_notice = ""
	popup_edit = create
	popup_editing = false
	popup_text = ""
	_refresh_player_popup()

func _open_player_popup() -> void:
	var column = columns[active]
	var player = _selected(column)
	if player == null:
		return
	popup_kind = "player"
	popup_title = player.full_name()
	popup_index = 0
	popup_notice = ""
	popup_edit = null
	popup_editing = false
	popup_text = ""
	popup_transfer_player = null
	popup_transfer_source_team = FREE_AGENT_VALUE
	popup_transfer_destination_team = FREE_AGENT_VALUE
	popup_delete_player = null
	popup_delete_index = -1
	popup_values.clear()
	popup_labels = PackedStringArray()
	if model.column_read_only(column):
		popup_notice = "Original roster databases are read-only."
		popup_values = ["close"]
		popup_labels = PackedStringArray(["Close"])
		return
	popup_edit = model.player_edit(column.set_index, player, column.mode)
	if popup_edit == null:
		popup_notice = "That player cannot be edited."
		popup_values = ["close"]
		popup_labels = PackedStringArray(["Close"])
		return
	_refresh_player_popup()

## Rebuild the editor rows from the draft.  While text is being typed the
## focused row shows the entry buffer; Save/Cancel always stay at the end.
func _refresh_player_popup() -> void:
	if popup_edit == null:
		return
	var current := _player_current_id()
	popup_values.clear()
	popup_labels = PackedStringArray()
	for row in popup_edit.field_rows():
		var id := str(row["id"])
		var text := str(row["text"])
		if popup_editing and id == current:
			text = text.left(text.find(":")) + ": " + popup_text + "_"
		popup_values.append(id)
		popup_labels.append(text)
	popup_values.append("save")
	popup_labels.append("Create Player" if popup_kind == "create" else "Save Changes")
	if popup_kind == "player" and transfer_available():
		popup_values.append("transfer")
		popup_labels.append(transfer_label())
	if popup_kind == "player" and delete_available():
		popup_values.append("delete")
		popup_labels.append("Delete Free Agent")
	popup_values.append("cancel")
	popup_labels.append("Cancel")
	popup_index = clampi(popup_index, 0, popup_labels.size() - 1)

func _player_current_id() -> String:
	if popup_index < 0 or popup_index >= popup_values.size():
		return ""
	return str(popup_values[popup_index])

func _player_field_row(id: String) -> Dictionary:
	if popup_edit == null:
		return {}
	for row in popup_edit.field_rows():
		if str(row["id"]) == id:
			return row
	return {}

func _player_adjust(dir: int) -> void:
	var id := _player_current_id()
	var row := _player_field_row(id)
	if row.is_empty():
		return
	popup_notice = ""
	match str(row["kind"]):
		"position":
			var options: Array = popup_edit.positions()
			var at := options.find(popup_edit.position)
			popup_edit.position = str(options[(at + dir + options.size()) % options.size()])
		"number":
			popup_edit.number = wrapi(popup_edit.number + dir, 0, 100)
		"hand":
			popup_edit.set_rating(0, 1 - popup_edit.rating(0))
		"rating":
			var att := int(row["att"])
			var value := clampi(popup_edit.rating(att) + dir,
				CRM.attribute_min(popup_edit.goalie, att),
				CRM.attribute_max(popup_edit.goalie, att))
			popup_edit.set_rating(att, value)
	_refresh_player_popup()

func _player_activate() -> void:
	var id := _player_current_id()
	if id == "":
		return
	if id == "save":
		_player_save()
		return
	if id == "transfer":
		_open_transfer_confirm()
		return
	if id == "delete":
		_open_delete_confirm()
		return
	if id == "cancel" or id == "close":
		close_popup()
		return
	var row := _player_field_row(id)
	if row.is_empty():
		return
	match str(row["kind"]):
		"text", "number":
			popup_editing = true
			popup_text = popup_edit.first if id == "first" else \
				(popup_edit.last if id == "last" else str(popup_edit.number))
			popup_notice = ""
			_refresh_player_popup()
		"position", "hand":
			_player_adjust(1)
		"rating":
			var att := int(row["att"])
			popup_editing = true
			popup_text = str(CRM.rating_display(popup_edit.rating(att)))
			popup_notice = ""
			_refresh_player_popup()

## a direction from a pad while a field is edited (MenuInput.pad_text)
func pad_text_key(key: int) -> void:
	var limit := _text_limit()
	popup_text = preload("res://ui/MenuInput.gd").pad_text(popup_text, key, limit,
		"0123456789" if limit < CRM.NAME_SIZE else preload("res://ui/MenuInput.gd").LETTERS)
	_refresh_player_popup()

func _text_limit() -> int:
	var id := _player_current_id()
	return 2 if id == "number" else (3 if id.begins_with("att:") else CRM.NAME_SIZE)

func _player_text_key(key: int) -> void:
	if key == MenuHub.ESC:
		popup_editing = false
		popup_text = ""
		popup_notice = ""
		_refresh_player_popup()
		return
	if key == 8:
		popup_text = popup_text.substr(0, maxi(0, popup_text.length() - 1))
		_refresh_player_popup()
		return
	if key == MenuHub.ENTER:
		_player_commit_text()
		return
	if CRM.name_character_allowed(key):
		if popup_text.length() < _text_limit():
			popup_text += String.chr(key)
			_refresh_player_popup()

func _player_commit_text() -> void:
	var id := _player_current_id()
	var row := _player_field_row(id)
	if row.is_empty():
		popup_editing = false
		return
	var text := popup_text.strip_edges()
	match str(row["kind"]):
		"text":
			if text.length() > CRM.NAME_SIZE or not CRM.name_text_allowed(text) \
					or (id == "last" and text == ""):
				popup_notice = "Enter a printable ASCII name (at most %d characters)." \
					% CRM.NAME_SIZE
				return
			if id == "first":
				popup_edit.first = text
			else:
				popup_edit.last = text
		"number":
			if text == "" or not text.is_valid_int() or int(text) < 0 or int(text) > 99:
				popup_notice = "The jersey number must be from 0 to 99."
				return
			popup_edit.number = int(text)
		"rating":
			var raw := CRM.rating_raw(int(text) if text.is_valid_int() else -1)
			var att := int(row["att"])
			if raw < 0 or not popup_edit.set_rating(att, raw):
				popup_notice = "%s must be from %d to %d in steps of 5." % [
					str(row["label"]),
					CRM.rating_display(CRM.attribute_min(popup_edit.goalie, att)),
					CRM.rating_display(CRM.attribute_max(popup_edit.goalie, att))]
				return
	popup_editing = false
	popup_text = ""
	popup_notice = ""
	_refresh_player_popup()

func _player_save() -> void:
	if popup_edit == null:
		return
	var column = columns[active]
	if popup_kind == "create":
		var created: Dictionary = model.create_free_agent(column.set_index, popup_edit,
			column.mode)
		if not created["ok"]:
			popup_notice = "Create failed: " + str(created["error"])
			_refresh_player_popup()
			return
		wrote = true
		var key := int(created.get("key", -1))
		close_popup()
		_select_created(column, key)
		return
	var applied: Dictionary = popup_edit.commit()
	if not applied["ok"]:
		popup_notice = str(applied["error"])
		_refresh_player_popup()
		return
	var saved: Dictionary = model.save_set(column.set_index, column.mode)
	if not saved["ok"]:
		popup_notice = "Save failed: " + str(saved["error"])
		_refresh_player_popup()
		return
	wrote = true
	close_popup()
	_follow(column)

func _select_created(column, key: int) -> void:
	if key >= 0:
		var rows := _rows(column)
		for i in rows.size():
			if rows[i] != null and rows[i].key == key:
				column.selected_row = i
				focus[active] = FOCUS_PLAYERS
				break
	_follow(column)

func _open_transfer_confirm() -> void:
	if popup_edit == null:
		return
	if popup_editing or popup_edit.changed():
		popup_notice = "Save Changes or Cancel before transferring."
		_refresh_player_popup()
		return
	var check := _transfer_check()
	if not bool(check["ok"]):
		popup_notice = str(check["error"])
		_refresh_player_popup()
		return
	var source = columns[active]
	var destination = columns[1 - active]
	popup_transfer_player = _selected(source)
	popup_transfer_source_team = FREE_AGENT_VALUE if source.free_agents \
		else int(source.team_index)
	popup_transfer_destination_team = FREE_AGENT_VALUE if destination.free_agents \
		else int(destination.team_index)
	popup_kind = "transfer_confirm"
	popup_title = "Transfer Player"
	popup_values = ["message", "yes", "no"]
	popup_labels = PackedStringArray([
		"Move %s from %s to %s?" % [popup_transfer_player.full_name(),
			team_label(active), team_label(1 - active)],
		"Yes", "No"])
	popup_index = 1
	popup_notice = ""

func _execute_transfer() -> void:
	var source_index := active
	var destination_index := 1 - active
	var source = columns[source_index]
	var destination = columns[destination_index]
	var result: Dictionary = model.transfer_player(source.set_index, source.mode,
		popup_transfer_source_team, popup_transfer_player, destination.set_index,
		destination.mode, popup_transfer_destination_team)
	if not result["ok"]:
		_reopen_player_popup("Transfer failed: " + str(result["error"]))
		return
	wrote = true
	var key := int(result.get("player_key", -1))
	close_popup()
	_follow(source)
	_select_player_in(destination_index, key)
	set_active(destination_index)

func _open_delete_confirm() -> void:
	if popup_edit == null:
		return
	if popup_editing or popup_edit.changed():
		popup_notice = "Save Changes or Cancel before deleting."
		_refresh_player_popup()
		return
	if not delete_available():
		popup_notice = "Only Current free agents can be deleted."
		_refresh_player_popup()
		return
	var column = columns[active]
	var player = _selected(column)
	if player == null:
		return
	popup_delete_player = player
	popup_delete_index = int(column.selected_row)
	popup_kind = "delete_confirm"
	popup_title = "Delete Free Agent"
	popup_values = ["message", "yes", "no"]
	popup_labels = PackedStringArray([
		"Delete %s?" % player.full_name(), "Yes", "No"])
	popup_index = 2                # (the harmless answer, as everywhere)
	popup_notice = ""

func _execute_delete() -> void:
	var column = columns[active]
	var player = popup_delete_player
	var index := popup_delete_index
	var result: Dictionary = model.delete_free_agent(column.set_index, player,
		column.mode)
	if not result["ok"]:
		_reopen_player_popup("Delete failed: " + str(result["error"]))
		return
	wrote = true
	close_popup()
	_follow(column)
	var rows := _rows(column)
	if rows.is_empty():
		column.selected_row = 0
	else:
		column.selected_row = clampi(index, 0, rows.size() - 1)
		focus[active] = FOCUS_PLAYERS
	_follow(column)

func _select_player_in(column_index: int, key: int) -> void:
	var column = columns[column_index]
	if key >= 0:
		var rows := _rows(column)
		for i in rows.size():
			if rows[i] != null and rows[i].key == key:
				column.selected_row = i
				focus[column_index] = FOCUS_PLAYERS
				break
	_follow(column)

func _reopen_player_popup(message: String) -> void:
	_open_player_popup()
	if popup_kind == "player":
		popup_notice = message

func close_popup() -> void:
	popup_kind = ""
	popup_title = ""
	popup_index = 0
	popup_notice = ""
	popup_values.clear()
	popup_labels = PackedStringArray()
	popup_edit = null
	popup_editing = false
	popup_text = ""
	popup_transfer_player = null
	popup_transfer_source_team = FREE_AGENT_VALUE
	popup_transfer_destination_team = FREE_AGENT_VALUE
	popup_delete_player = null
	popup_delete_index = -1

func _popup_key(key: int) -> void:
	if popup_kind in ["player", "create"]:
		if popup_editing:
			_player_text_key(key)
			return
		match key:
			MenuHub.UP:
				_popup_move(-1)
			MenuHub.DOWN:
				_popup_move(1)
			MenuHub.LEFT:
				_player_adjust(-1)
			MenuHub.RIGHT:
				_player_adjust(1)
			MenuHub.ENTER:
				_player_activate()
			MenuHub.ESC:
				close_popup()
		return
	if popup_kind in CONFIRMS:
		if key == MenuHub.ESC:
			_open_player_popup()
			return
		if key in [MenuHub.LEFT, MenuHub.RIGHT]:
			_popup_move(1)
			return
	match key:
		MenuHub.UP:
			_popup_move(-1)
		MenuHub.DOWN:
			_popup_move(1)
		MenuHub.ENTER:
			_popup_activate()
		MenuHub.ESC:
			close_popup()

func _popup_move(dir: int) -> void:
	if popup_labels.is_empty():
		return
	popup_index = 3 - popup_index if popup_kind in CONFIRMS else posmod(popup_index + dir, popup_labels.size())
	popup_notice = ""

func _popup_activate() -> void:
	if popup_labels.is_empty() or popup_index < 0 or popup_index >= popup_values.size():
		return
	if popup_kind in ["player", "create"]:
		_player_activate()
		return
	if popup_kind == "transfer_confirm":
		match str(popup_values[popup_index]):
			"yes":
				_execute_transfer()
			"no":
				_open_player_popup()
		return
	if popup_kind == "delete_confirm":
		match str(popup_values[popup_index]):
			"yes":
				_execute_delete()
			"no":
				_open_player_popup()
		return
	var column = columns[active]
	var value := int(popup_values[popup_index])
	match popup_kind:
		"create_kind":
			_open_create_form(bool(value))
		"database":
			if model.column_select_database(column, value):
				column.load_error = ""
				_follow(column)
				close_popup()
			elif not _show_load_error(column, column.set_index, value):
				popup_notice = "That database is unavailable."
		"set":
			if model.column_select_set(column, value):
				column.load_error = ""
				_follow(column)
				close_popup()
			elif not _show_load_error(column, value, column.mode):
				popup_notice = "That roster set is unavailable."
		"team":
			var ok := false
			if value == FREE_AGENT_VALUE:
				ok = model.column_select_free_agents(column)
			else:
				ok = model.column_select_team(column, value)
			if ok:
				_follow(column)
				close_popup()
			else:
				popup_notice = "That team is unavailable."

## A failed selection caused by an explicit resolver error (for example an
## incomplete generated Current overlay) is kept in the affected column so the
## user sees why the database is unavailable.  The other column is untouched.
func _show_load_error(column, set_index: int, mode: int) -> bool:
	var message := str(model.error_for(set_index, mode))
	if message == "":
		return false
	column.set_index = set_index
	column.mode = mode
	column.team_index = 0
	column.free_agents = false
	column.selected_row = 0
	column.load_error = message
	close_popup()
	return true

func focus_selector(column_index: int, focus_index: int) -> void:
	set_active(column_index)
	focus[active] = clampi(focus_index, 0, FOCUS_COUNT - 1)
	_normalize_focus(columns[active])

func row_click(column_index: int, row: int) -> void:
	set_active(column_index)
	focus[active] = FOCUS_PLAYERS
	var column = columns[active]
	if model.column_select_row(column, row, false):
		_follow(column)

func team_entries(column_index: int) -> Array:
	var column = columns[column_index] if column_index >= 0 and column_index < columns.size() else null
	if column == null:
		return []
	var data = model.get_set(column.set_index, column.mode)
	if data == null:
		return []
	var out: Array = []
	for i in data.team_count:
		var info = data.team(i)
		if info == null:
			continue
		var label: String = info.city if info.city != "" else info.abbrev
		out.append({"value": i, "text": label})
	out.sort_custom(func(a, b): return str(a["text"]) < str(b["text"]))
	out.append({"value": FREE_AGENT_VALUE, "text": "Free Agents"})
	return out

func rows_for_column(column_index: int) -> Array:
	var column = columns[column_index] if column_index >= 0 and column_index < columns.size() else null
	return _rows(column) if column != null else []

func selected_player(column_index: int):
	var column = columns[column_index] if column_index >= 0 and column_index < columns.size() else null
	return _selected(column) if column != null else null

func database_label(column_index: int) -> String:
	var column = columns[column_index] if column_index >= 0 and column_index < columns.size() else null
	if column == null:
		return ""
	return CRM.MODE_NAMES[clampi(int(column.mode), 0, CRM.MODE_NAMES.size() - 1)]

func set_label(column_index: int) -> String:
	var column = columns[column_index] if column_index >= 0 and column_index < columns.size() else null
	if column == null:
		return ""
	return model.set_display_name(column.set_index)

func team_label(column_index: int) -> String:
	var column = columns[column_index] if column_index >= 0 and column_index < columns.size() else null
	if column == null:
		return ""
	if column.free_agents:
		return "Free Agents"
	var info = model.team(column.set_index, column.team_index, column.mode)
	if info == null:
		return "Unavailable"
	return info.city if info.city != "" else info.abbrev

func database_row_text(column_index: int) -> String:
	var label := "Database: " + database_label(column_index)
	if is_read_only(column_index):
		label += " (read-only)"
	elif is_dirty(column_index):
		label += " (unsaved)"
	return label

func set_row_text(column_index: int) -> String:
	return "Set: " + set_label(column_index)

func team_row_text(column_index: int) -> String:
	var column = columns[column_index] if column_index >= 0 and column_index < columns.size() else null
	if column != null and str(column.load_error) != "":
		return "Error: " + str(column.load_error)
	return "Team: " + team_label(column_index)

func column_error(column_index: int) -> String:
	var column = columns[column_index] if column_index >= 0 and column_index < columns.size() else null
	return str(column.load_error) if column != null else ""

func is_read_only(column_index: int) -> bool:
	var column = columns[column_index] if column_index >= 0 and column_index < columns.size() else null
	return model.column_read_only(column)

func is_dirty(column_index: int) -> bool:
	var column = columns[column_index] if column_index >= 0 and column_index < columns.size() else null
	return model.is_dirty(column.set_index, column.mode) if column != null else false

func player_line(player) -> String:
	if player == null:
		return "(empty)"
	return "%2d  %-3s %s" % [player.number, player.position, player.full_name()]

func row_text(column_index: int, row: int) -> String:
	var column = columns[column_index] if column_index >= 0 and column_index < columns.size() else null
	if column == null:
		return ""
	var rows := _rows(column)
	if row < 0 or row >= rows.size():
		return ""
	return player_line(rows[row])
