class_name MenuSheet
extends MenuPaint
## The menus' look for every screen that is not the front menu: the pause menu, a league's pages,
## statistics, the questions. A screen keeps its own loop over the keyboard buffer and gives the
## page as it is now to page() every time round; it is painted only when it changed:
##
##   fe.sheet.page({"title": "Game settings", "rows": rows, "sel": sel, "hints": MenuSheet.VALUES})
##   var m := fe.sheet.mouse()          # instead of ui.reset_events()
##   if m["row"] >= 0: sel = m["row"]
##
## The page's parts, all optional:
##   photo    the picture behind it (PhotoBg.GEM_*); the last one stays
##   title    in the bar at the top; "tabs" (names) with "tab" (the open one) on its right side
##   rows     of row(), the chosen one "sel" (-1 none); "w" the panel's width,
##            "pitch" the least height of a row
##   table    {"headers", "cells", "edges" or none, "active"}: a table instead of the rows; the
##            first column is the name, the others stand right-aligned (a cell is a value or
##            [value, Color]; a row of one cell is a heading); "sel" or "scroll" as below
##   text     lines to read (String, or [String, Color]); "scroll" the first one shown
##   help     [heading, text] in a panel beside the rows
##   side     {"title", "rows", "sel"}: a short list beside the rows that has the keys now
##   ask      {"lines", "answers", "sel"}: a question over the page
##   hints    [[action, text]] for the bar at the bottom; the actions are those of key_name()
## page() with "paint" (a Callable taking this sheet) leaves the middle to the caller.

const SPLIT := 1140                        # where the panel beside the rows starts
const FULL := 1728
const ROW := 58
const TABLE_ROW := 50
const VALUES := [["move", "Move"], ["change", "Change"], ["escape", "Back"]]
const READ := [["escape", "Back"]]
var fe: FrontEnd
var opened := false
var _page := {}                            # the page on the screen
var _painted := 0                          # its hash, 0 for none
var _was: Array = []                       # the scale and the mouse's bounds of the screen under it
var _veil: ColorRect = null                # the fade to black
var _note: Array = []                      # note(): lines over the page while something runs

func _init(front: FrontEnd) -> void:
	super(MenuView.new(front))
	fe = front

static func row(label: String, value := "", kind := "go", enabled := true) -> Dictionary:
	return {"label": label, "value": value, "kind": kind, "enabled": enabled}

# ---------------------------------------------------------------------------------------------
# on and off
# ---------------------------------------------------------------------------------------------

## the sheet over the 640x480 screen; with another picture than before it starts empty
func open(photo := "") -> void:
	if opened and (photo == "" or photo == v.photo):
		return
	if opened:
		v.hide()
	if photo != "":
		v.photo = photo
	v.show()
	_veil = ColorRect.new()
	_veil.size = Vector2(MenuView.W, MenuView.H)
	_veil.color = Color(0, 0, 0, 0)
	_veil.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.layer.add_child(_veil)
	if not opened:
		_was = [fe.get_window().content_scale_size, fe.ui.bound_x, fe.ui.bound_y]
	opened = true
	_painted = 0
	_page = {}
	_note = []
	fe.get_window().content_scale_size = Vector2i(MenuView.W, MenuView.H)
	fe.ui.bound_x = MenuView.W - 1
	fe.ui.bound_y = MenuView.H - 1
	fe.ui.show_pointer(false)
	fe.scr.black()                         # (what the screen under it gets to show comes with its own colours)

## back to the screen under it
func close() -> void:
	if not opened:
		return
	opened = false
	v.hide()
	_veil = null
	fe.get_window().content_scale_size = _was[0]
	fe.ui.bound_x = _was[1]
	fe.ui.bound_y = _was[2]

## to black in 16 frames, as the screen under it (Screen8.fade_out); the next page() is bright again
func fade_out() -> void:
	for k in 16:
		if _veil == null:
			return
		_veil.color.a = (k + 1) / 16.0
		await fe.get_tree().process_frame

# ---------------------------------------------------------------------------------------------
# the page
# ---------------------------------------------------------------------------------------------

func page(p: Dictionary) -> void:
	open(p.get("photo", ""))
	_page = p
	_veil.color.a = 0.0
	_repaint()

func _repaint() -> void:
	var now := hash([_page, _note, fe.ui.last_pad, fe.ui.pad_kind])
	if now == _painted:
		return
	_painted = now
	for c in v.rows_root.get_children():
		c.queue_free()
	v.hits.clear()
	var p := _page
	if p.has("title"):
		_head(p)
	if p.has("table"):
		_table(p)
	elif p.has("text"):
		_reading(p)
	elif p.has("rows"):
		_rows(p)
	if p.has("paint"):
		(p["paint"] as Callable).call(self)
	if p.has("side"):
		_side(p["side"])
	elif p.has("help"):
		_help(p["help"])
	if not _note.is_empty():
		_ask(_note, [], -1)
		return
	var hints: Array = p.get("hints", [])
	if p.has("ask"):
		_ask(p["ask"]["lines"], p["ask"]["answers"], int(p["ask"]["sel"]))
		hints = p["ask"].get("hints", [["change", "Choose"], ["confirm", "Select"], ["escape", "Cancel"]])
	if not hints.is_empty():
		_bar(hints, key_name)

func _head(p: Dictionary) -> void:
	var tabs: Array = p.get("tabs", [])
	if tabs.is_empty():
		_title(v.elide_text(p["title"], FULL, 2.2))
		return
	var widths := tabs.map(func(t): return v.tw(str(t), BODY) + 40)
	var total: int = widths.reduce(func(a, b): return a + b)
	var keys := key_name("page").split("/")
	var kw := v.tw(keys[0], SMALL) + 40
	var x := MenuView.W - X - total - kw
	_title(v.elide_text(p["title"], x - kw - X - 20, 2.2))
	_key(keys[0], x - kw, 46)
	for i in tabs.size():
		var on: bool = i == int(p.get("tab", 0))
		if on:
			_rect(x, 34, widths[i], 58, MenuView.PAPER)
		_text(str(tabs[i]), x + 20, 63 - v.th(BODY) / 2, MenuView.INK if on else SOFT, BODY)
		_hit(x, 20, widths[i], 84, "tab", i)
		x += widths[i]
	_key(keys[1], x + 16, 46)

func _rows(p: Dictionary) -> void:
	var rows: Array = p["rows"]
	var sel := int(p.get("sel", -1))
	var w := int(p.get("w", 1000 if p.has("help") or p.has("side") else FULL))
	var room := BAR_Y - 40 - TOP
	var pitch := clampi(room / maxi(1, rows.size()), int(p.get("pitch", 46)), ROW)
	var cap := room / pitch
	var first := first_row(maxi(sel, 0), rows.size(), cap) if sel >= 0 else clampi(int(p.get("scroll", 0)), 0, maxi(0, rows.size() - cap))
	var n := mini(cap, rows.size())
	_rect(X - 16, TOP - 16, w + 32, n * pitch + 32, PANEL)
	for i in range(first, first + n):
		_row(rows[i], i, X, TOP + (i - first) * pitch, w, pitch, BODY, i == sel and rows[i]["enabled"])
	_more(first, n, rows.size(), X + w, TOP - 16, TOP + n * pitch + 16)

## what is out of sight above and below a list
func _more(first: int, shown: int, n: int, right: int, _top: int, bottom: int) -> void:
	if n <= shown:
		return
	var s := "%d-%d of %d" % [first + 1, first + shown, n]
	_text(s, right - v.tw(s, SMALL), bottom - 2, SOFT, SMALL)

func _help(h: Array) -> void:
	if h.size() < 2 or str(h[1]) == "":
		return
	var w := MenuView.W - X - SPLIT
	var at := v.rows_root.get_child_count()
	var y := TOP
	if str(h[0]) != "":
		_text(v.elide_text(str(h[0]), w - 56, 1.7), SPLIT + 28, TOP + 14, MenuView.WHITE, 1.7)
		y += 62
	var end := _wrapped(str(h[1]), SPLIT + 28, y + 14, w - 56, SOFT, BODY)
	_rect(SPLIT, TOP - 16, w, end - TOP + 32, PANEL)
	v.rows_root.move_child(v.rows_root.get_child(v.rows_root.get_child_count() - 1), at)

func _side(s: Dictionary) -> void:
	var rows: Array = s["rows"]
	var w := MenuView.W - X - SPLIT
	_rect(SPLIT, TOP - 16, w, 76 + rows.size() * ROW + 20, PANEL)
	_text(v.elide_text(str(s["title"]), w - 56, 1.7), SPLIT + 28, TOP + 8, MenuView.WHITE, 1.7)
	for i in rows.size():
		_row(rows[i], i, SPLIT + 4, TOP + 60 + i * ROW, w - 8, ROW, BODY, i == int(s["sel"]), "side")

## how many lines of "text" and rows of a table are in sight
func text_cap() -> int:
	return (BAR_Y - 40 - TOP) / (v.th(BODY) + 12)

static func table_cap() -> int:
	return (BAR_Y - 48 - TOP - 56) / TABLE_ROW

## paragraphs as lines that fit the page
func lines_of(paragraphs: Array, w := FULL - 48) -> Array:
	var out: Array = []
	for t in paragraphs:
		out.append_array(Array(v.wrap_text(str(t), w, BODY)))
	return out

func _reading(p: Dictionary) -> void:
	var lines: Array = p["text"]
	var w := int(p.get("w", 1000 if p.has("help") or p.has("side") else FULL))
	var cap := text_cap()
	var pitch := v.th(BODY) + 12
	var first := clampi(int(p.get("scroll", 0)), 0, maxi(0, lines.size() - cap))
	var n := mini(cap, lines.size())
	_rect(X - 16, TOP - 16, w + 32, n * pitch + 32, PANEL)
	for i in n:
		var l = lines[first + i]
		_text(str(l[0]) if l is Array else str(l), X + 24, TOP + i * pitch + 6,
			l[1] if l is Array else MenuView.WHITE, BODY)
	_more(first, n, lines.size(), X + w, TOP, TOP + n * pitch + 16)

## A table: the name column takes what the others leave. "active" is the column it is sorted by.
func _table(p: Dictionary) -> void:
	var t: Dictionary = p["table"]
	var headers: Array = t["headers"]
	var cells: Array = t["cells"]
	var sel := int(p.get("sel", -1))
	var cap := table_cap()
	var first := first_row(sel, cells.size(), cap) if sel >= 0 else clampi(int(p.get("scroll", 0)), 0, maxi(0, cells.size() - cap))
	var n := mini(cap, cells.size())
	var y := TOP + 56
	_rect(X - 16, TOP - 16, FULL + 32, 56 + maxi(n, 1) * TABLE_ROW + 32, PANEL)
	var edges := _edges(t)
	for c in headers.size():
		var h := str(headers[c])
		var on: bool = c == int(t.get("active", -1))
		var x: int = X + 24 if c == 0 else int(edges[c]) - v.tw(h, BODY)
		if on:
			_rect(x - 10, TOP - 4, v.tw(h, BODY) + 20, 46, MenuView.PAPER)
		_text(h, x, TOP + 19 - v.th(BODY) / 2, MenuView.INK if on else MenuView.AMBER, BODY)
		if c > 0:
			_hit(x - 20, TOP - 10, v.tw(h, BODY) + 40, 56, "column", c)
	for i in range(first, first + n):
		var ry := y + (i - first) * TABLE_ROW
		var on := i == sel
		if on:
			_rect(X, ry + 1, FULL, TABLE_ROW - 2, MenuView.PAPER)
		var ty := ry + (TABLE_ROW - v.th(BODY)) / 2
		var r: Array = cells[i]
		var ink := MenuView.INK if on else (MenuView.AMBER if r.size() == 1 else MenuView.WHITE)
		var name_w: int = (int(edges[1]) - X - 24 - _widest(t, 1) - 30) if headers.size() > 1 else FULL - 48
		if r.size() == 1:
			name_w = FULL - 48
		_text(v.elide_text(str(r[0]), name_w, BODY), X + 24, ty, ink, BODY)
		for c in range(1, mini(r.size(), headers.size())):
			var s := _cell(r[c])
			_text(s, int(edges[c]) - v.tw(s, BODY), ty, r[c][1] if r[c] is Array and not on else ink, BODY)
		_hit(X, ry, FULL, TABLE_ROW, "row", i)
	_more(first, n, cells.size(), X + FULL, TOP, y + n * TABLE_ROW + 16)

func _widest(t: Dictionary, c: int) -> int:
	var w := v.tw(str(t["headers"][c]), BODY)
	for r: Array in t["cells"]:
		if c < r.size():
			w = maxi(w, v.tw(_cell(r[c]), BODY))
	return w

static func _cell(c: Variant) -> String:
	return str(c[0]) if c is Array else str(c)

## the right edges of the columns, by what stands in them; "spread" puts them evenly over the page
func _edges(t: Dictionary) -> Array:
	var n: int = t["headers"].size()
	var out := []
	out.resize(n)
	var x := X + FULL - 24
	if n > 1 and t.get("spread", false):
		var pitch: int = (FULL - 500) / (n - 1)
		for c in range(n - 1, 0, -1):
			out[c] = x - (n - 1 - c) * pitch
		return out
	for c in range(n - 1, 0, -1):
		out[c] = x
		x -= _widest(t, c) + 44
	return out

# ---------------------------------------------------------------------------------------------
# input
# ---------------------------------------------------------------------------------------------

## The mouse since the last time, in place of ui.reset_events(): {"row", "side", "tab", "column",
## "answer"}, what it points at or was clicked (-1 none; tab and column only by a click), and in "own"
## the hit rectangle of another kind (a page that paints itself), else -1. A click on a row, an answer
## or a key's name comes as that key in the buffer, on an arrow as left or right.
func mouse() -> Dictionary:
	var out := {"row": -1, "side": -1, "tab": -1, "column": -1, "answer": -1, "own": -1}
	while true:
		var e: Dictionary = fe.ui.poll()
		if e.is_empty():
			return out
		if e.get("type", 0) != 1 or not opened:
			continue
		var click := fe.ui.is_click(e)
		if not click and not fe.ui.mouse_moved:
			continue
		fe.ui.mouse_moved = false
		var hit := v.hit_at(int(e["x"]), int(e["y"]))
		var at = hit.get("b", -1)
		match hit.get("a", ""):
			"row", "side", "answer":
				var list: Array = _page.get("rows", []) if hit["a"] == "row" else (_page["side"]["rows"] if hit["a"] == "side" else [])
				if at < list.size() and not list[at]["enabled"]:
					continue
				out[hit["a"]] = at
				if click:
					fe.ui.push_key(MenuHub.ENTER)
			"west", "east":
				out["row"] = at
				if click:
					fe.ui.push_key(MenuHub.LEFT if hit["a"] == "west" else MenuHub.RIGHT)
			"tab", "column":
				if click:
					out[hit["a"]] = at
			"hint":
				if click and at == "confirm":
					fe.ui.push_key(MenuHub.ENTER)
				elif click and at == "escape":
					fe.ui.push_key(MenuHub.ESC)
				elif click:
					_clicked = at
			"":
				pass
			_:
				out["own"] = hit
				if click:
					fe.ui.push_key(MenuHub.ENTER)
	return out

## the name of an action's key on the device in use (MenuInput.key_name)
func key_name(a: String) -> String:
	return FrontEnd.MenuInput.key_name(a, fe.ui.menu_keyboard_profile, fe.ui.pad_kind if fe.ui.last_pad else "")

## what was pressed so far is not meant for what opens now
func settle() -> void:
	fe.ui.reset_events()
	fe.ui.keys.clear()

## a key of the buffer as an action: north south west east confirm escape prev next special extra,
## start where the page's hints have it, "" for others
func action(key: int) -> String:
	var profile: Dictionary = {} if fe.ui.last_pad else fe.ui.menu_keyboard_profile
	var a := FrontEnd.MenuInput.raw_action(profile, key)
	if a in ["north", "south", "west", "east", "confirm", "escape"]:
		return a
	a = FrontEnd.MenuInput.extra_action(profile, key) if a == "" else ""
	return a if a != "start" or _page.get("hints", []).any(func(h): return h[0] == "start") else ""

var _held := [true, true, true, true]

## the menu_* buttons (A, B, C, X of the player's keys, and a pad's Square and Triangle) pressed since
## the last call: "extra", "special", "confirm", "escape" or ""
func button() -> String:
	var out := ""
	for i in 4:
		var on := Input.is_action_pressed(["menu_a", "menu_b", "menu_c", "menu_x"][i])
		if on and not _held[i] and out == "":
			out = ["extra", "special", "confirm", "escape"][i]
		_held[i] = on
	return out

## a loop that starts: nothing typed before counts, a button still down is no press
func begin() -> void:
	settle()
	_held = [true, true, true, true]
	button()
	_clicked = ""
	fe.ui.pad_start = false

var _clicked := ""                         # a key's name in the bar that was clicked: special, extra, start
var pointed := {}                          # mouse()'s answer, fresh after every wait()

## The next action on the page, waiting for it: north south west east prev next confirm escape
## special extra start, or "mouse" when only the pointer moved (see `pointed`). "" after `limit`
## milliseconds without any (0: no limit).
func wait(limit := 0) -> String:
	var until := Time.get_ticks_msec() + limit
	while true:
		_repaint()
		await fe.ui.frame()       # (first, so that one press is one action, whatever it is bound to)
		pointed = mouse()
		if pointed.values().any(func(at): return not at is int or at >= 0):
			return "mouse"
		if _clicked != "":
			var c := _clicked
			_clicked = ""
			return c
		while not fe.ui.keys.is_empty():
			var a := action(fe.ui.getkey())
			if a != "":
				button()              # (the same press must not count again as a button)
				return a
		var b := button()
		if b == "" and ["menu_alt_esc", "p1_alt_esc", "p2_alt_esc"].any(func(n): return Input.is_action_just_pressed(n)):
			b = "escape"
		if fe.ui.pad_start:
			fe.ui.pad_start = false
			b = "start"
		if b != "":
			fe.ui.keys.clear()
			return b
		if limit > 0 and Time.get_ticks_msec() > until:
			return ""
	return ""

## Enter, Esc and their buttons up again, and nothing left over for the page that comes back
func keys_up() -> void:
	while Ui.confirm_held():
		await fe.ui.frame()
	begin()

## a page to look at, until it is left. The action
## that ended it: escape, confirm, or one of `ends`
func read(p: Dictionary, ends: Array = []) -> String:
	p = p.duplicate()
	if not p.has("hints"):
		p["hints"] = READ
	var at := int(p.get("scroll", 0))
	begin()
	while true:
		p["scroll"] = at
		page(p)
		var n: int = p["text"].size() - text_cap() if p.has("text") else (p["table"]["cells"].size() - table_cap() if p.has("table") else 0)
		var a: String = await wait()
		if a in ends or a in ["confirm", "escape"]:
			await keys_up()
			return a
		if pointed["tab"] >= 0 and "tab" in ends:
			return "tab"
		if a in ["north", "south", "prev", "next"]:
			at = clampi(at + {"north": -1, "south": 1, "prev": -10, "next": 10}[a], 0, maxi(0, n))
	return ""

# ---------------------------------------------------------------------------------------------
# questions, lists and texts over the page
# ---------------------------------------------------------------------------------------------

## a question; the index of the answer, -1 for Esc
func ask(lines: Array, answers: Array = ["OK"], sel := 0) -> int:
	var under := _page
	var out := -1
	begin()
	while true:
		var p := under.duplicate()
		p["ask"] = {"lines": lines, "answers": answers, "sel": sel}
		if answers.size() == 1:
			p["ask"]["hints"] = [["confirm", str(answers[0])]]
		page(p)
		var a: String = await wait()
		if pointed["answer"] >= 0:
			sel = pointed["answer"]
		if a in ["west", "north"]:
			sel = posmod(sel - 1, answers.size())
		elif a in ["east", "south"]:
			sel = posmod(sel + 1, answers.size())
		elif a == "confirm":
			out = sel
			break
		elif a == "escape":
			break
	await _over(under)
	return out

## a list to choose from; the row, -1 for Esc. With `marks` (one byte a row) confirm marks and
## unmarks, and a row "Done" at the end takes the marked ones: it answers with the first of them
func choose(title: String, items: Array, marks := PackedByteArray(), sel := 0) -> int:
	var under := _page
	var multi := not marks.is_empty()
	var out := -1
	begin()
	while true:
		var rows := []
		for i in items.size():
			rows.append(row(str(items[i]).strip_edges(), "Chosen" if multi and marks[i] else ""))
		if multi:
			rows.append(row("Done", "", "start", marks.has(0xff)))
		page({"title": title, "rows": rows, "sel": sel, "w": 1000,
			"hints": [["move", "Move"], ["confirm", "Choose"], ["escape", "Cancel"]]})
		var a: String = await wait()
		if pointed["row"] >= 0:
			sel = pointed["row"]
		if a in ["north", "south"]:
			sel = posmod(sel + (-1 if a == "north" else 1), rows.size())
		elif a == "confirm" and multi and sel < items.size():
			marks[sel] = 0 if marks[sel] else 0xff
		elif a == "confirm" and rows[sel]["enabled"]:
			out = marks.find(0xff) if multi else sel
			break
		elif a == "escape":
			break
	await _over(under)
	return out

## a short list beside the page's rows, which has the keys until one is taken: its row, -1 for Esc
func choose_beside(title: String, rows: Array, sel := 0) -> int:
	var under := _page
	var out := -1
	begin()
	while true:
		var p := under.duplicate()
		p["side"] = {"title": title, "rows": rows, "sel": sel}
		p["hints"] = [["move", "Move"], ["confirm", "Choose"], ["escape", "Cancel"]]
		page(p)
		var a: String = await wait()
		if pointed["side"] >= 0:
			sel = pointed["side"]
		if a in ["north", "south"]:
			sel = posmod(sel + (-1 if a == "north" else 1), rows.size())
		elif a == "confirm":
			out = sel
			break
		elif a in ["escape", "west"]:
			break
	await _over(under)
	return out

## lines over the page while something runs, [] takes them away; a frame has to pass before they show
func note(lines: Array) -> void:
	_note = lines
	_repaint()

func _over(under: Dictionary) -> void:
	page(under)
	await keys_up()

## a text being typed (FrontEnd._entry_loop): the prompt, the text with the cursor at `at` (-1 hidden),
## a '*' for each letter with `dots`; `leave` when Esc ends it
func typing(prompt: String, text: String, at: int, dots: bool, leave: bool) -> void:
	_page["typing"] = [prompt, text, at, dots]
	_veil.color.a = 0.0
	var now := hash([_page, fe.ui.last_pad, fe.ui.pad_kind])
	if now == _painted:
		return
	_painted = 0
	var t := _page.duplicate()
	t.erase("typing")
	t.erase("hints")
	var keep := _page
	_page = t
	_repaint()
	_page = keep
	_painted = now
	var shown := "*".repeat(text.length()) if dots else text
	var w := clampi(maxi(v.tw(prompt, 1.7) + 120, 1000), 0, MenuView.W - 80)
	var x := (MenuView.W - w) / 2
	var y := 380
	_ask([], [], -1)
	_rect(x - 4, y - 4, w + 8, 248, MenuView.PAPER)
	_rect(x, y, w, 240, MenuView.BACK)
	_text(v.elide_text(prompt, w - 80, 1.7), x + (w - v.tw(prompt, 1.7)) / 2, y + 40, MenuView.WHITE, 1.7)
	_rect(x + 40, y + 124, w - 80, 72, Color(1, 1, 1, 0.12))
	_text(shown, x + 60, y + 160 - v.th(1.7) / 2, MenuView.WHITE, 1.7)
	if at >= 0:
		_rect(x + 60 + v.tw(shown.left(at), 1.7), y + 186, maxi(v.tw(shown.substr(at, 1), 1.7), 20), 4, MenuView.AMBER)
	var hints := [["confirm", "Done"]]
	if fe.ui.last_pad:
		hints = [["move", "Letter"], ["change", "Place"], ["extra", "Erase"], ["confirm", "Done"]]
	_bar(hints + ([["escape", "Cancel"]] if leave else []), key_name)

func typing_done() -> void:
	_page.erase("typing")
	_repaint()
