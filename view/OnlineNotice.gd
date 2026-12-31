extends CanvasLayer
## What an online match says over the ice (view/Main.gd, docs/ONLINE.md): one line at the top about the
## other player and the connection (NetSession.quiet), and the question before this player leaves. The
## match goes on under both; while the question is open its skater gets no commands.
## The question is answered with the player's own controls (Left/Right and any button), with the arrows
## and Enter, or with the mouse; Esc closes it again.

const PANEL := Color(0.02, 0.03, 0.07, 0.86)       # the menus' colours (MenuPaint)
const PAPER := Color(0.96, 0.96, 0.94)
const INK := Color(0.05, 0.06, 0.10)
const AMBER := Color(1.0, 0.78, 0.30)
const ANSWERS := ["Keep playing", "Leave the match"]
const TEXT := 11
const NEUTRAL := 8                 # a control byte without direction and buttons (Controls)

var asking := false
var leaves := false                # "Leave the match" is the chosen answer
var line: Label
var box: PanelContainer
var about: Label
var answers: Array[Label] = []
var _was := NEUTRAL
var _released := true              # the buttons that answered are up again: they are the match's now
var _clicked := false              # "Leave the match" was clicked

func _init() -> void:
	layer = 20
	line = _label("", AMBER)
	line.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	line.offset_left = 12
	line.offset_right = -12
	line.offset_top = 40
	line.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	line.add_theme_constant_override("line_spacing", -4)
	line.add_theme_constant_override("outline_size", 6)
	line.add_theme_color_override("font_outline_color", Color.BLACK)
	add_child(line)
	box = PanelContainer.new()
	box.add_theme_stylebox_override("panel", _flat(PANEL, 10))
	box.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	box.grow_horizontal = Control.GROW_DIRECTION_BOTH
	box.grow_vertical = Control.GROW_DIRECTION_BOTH
	box.visible = false
	add_child(box)
	var column := VBoxContainer.new()
	box.add_child(column)
	column.add_child(_label("Leave the match?", Color.WHITE))
	about = _label("", Color(0.74, 0.77, 0.85))
	about.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	about.custom_minimum_size.x = 240
	column.add_child(about)
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	column.add_child(row)
	for text in ANSWERS:
		answers.append(_label(text, Color.WHITE))
		row.add_child(answers[-1])

static func _label(text: String, ink: Color) -> Label:
	var l := Label.new()
	l.text = text
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.add_theme_font_size_override("font_size", TEXT)
	l.add_theme_color_override("font_color", ink)
	return l

static func _flat(c: Color, margin: int) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = c
	s.set_content_margin_all(margin)
	return s

func tell(text: String) -> void:
	if line.text != text:
		line.text = text

## the question, with what leaving means for others
func ask(text: String) -> void:
	asking = true
	leaves = false
	_was = 0xFF                        # (what is held now is not an answer)
	_clicked = false
	about.text = text
	about.visible = text != ""
	box.visible = true
	line.visible = false
	_paint()

func close() -> void:
	asking = false
	_released = false
	line.visible = true
	box.visible = false

## once a tick: what there is to tell, and the menu key opens or closes the question; true when this
## player leaves
func tick(online: NetSession, escape: bool, finished: bool) -> bool:
	tell("" if finished else online.quiet())
	var hands := Controls.read("p1")
	if asking and (finished or online.state == "closed"):
		close()
	elif asking:
		return step(hands, escape) or _clicked
	elif escape and not finished and online.state != "closed":
		ask(online.leave_text())
	_released = _released or hands & 0xF0 == 0
	return false

## the controls are the match's, not the question's
func hands_free() -> bool:
	return _released and not asking

## once a tick while it asks: control is the player's control byte now, escape the menu key; true when
## the player leaves
func step(control: int, escape: bool) -> bool:
	var dir := control & 0x0F
	var pressed := (control & ~_was & 0xF0) != 0 or Input.is_action_just_pressed("ui_accept")
	var turned := dir != NEUTRAL and _was != 0xFF and _was & 0x0F == NEUTRAL
	if _was != 0xFF or control == NEUTRAL:
		_was = control
	if escape:
		close()
		return false
	if turned or Input.is_action_just_pressed("ui_left") or Input.is_action_just_pressed("ui_right"):
		leaves = not leaves
		_paint()
	if pressed:
		close()
		return leaves
	return false

func _input(event: InputEvent) -> void:
	if not asking or not event is InputEventMouseButton or not event.pressed or event.button_index != MOUSE_BUTTON_LEFT:
		return
	for i in answers.size():
		if answers[i].get_global_rect().has_point(event.position):
			_clicked = i == 1
			if i == 0:
				close()
	get_viewport().set_input_as_handled()

func _paint() -> void:
	for i in answers.size():
		var on := (i == 1) == leaves
		answers[i].add_theme_stylebox_override("normal", _flat(PAPER if on else Color(0, 0, 0, 0), 5))
		answers[i].add_theme_color_override("font_color", INK if on else Color.WHITE)
