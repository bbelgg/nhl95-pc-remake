class_name LockerView
extends MenuPaint
## Paints the front menu (LockerRoom): the hub, the matchup, Options, Edit lines.

var room: LockerRoom

func paint(r: LockerRoom) -> void:
	room = r
	match room.page:
		"hub":
			_title("NHL Hockey 95")
			_list(760, 96, BIG)
			_about(940, 700)
		"season", "load", "extras", "hd":
			_title({"hd": "HD graphics", "season": "Season", "load": "Load game", "extras": "Extras"}[room.page])
			_list(1000, 78, 1.7)
			_about(1140, TOP)
		"hd_offer":
			_title("Play in HD?")
			_offer()
		"match":
			_title("Play a game")
			_card(0, X, 846)
			_card(1, 978, 846)
			_match()
		"options":
			_tabs()
			_list(1040, 66, BODY)
			_about(1180, TOP)
			_worn()
		"lines":
			_lines()
	_bar(room.hints(), room.key_name)
	if not room.ask.is_empty():
		_ask(room.ask["lines"], room.ask["answers"], room.ask["sel"])
		_bar(room.hints(), room.key_name)

# ---------------------------------------------------------------------------------------------
# pieces
# ---------------------------------------------------------------------------------------------

func _list(w: int, pitch: int, sc: float) -> void:
	var rows := room.rows()
	var cap := (BAR_Y - 40 - TOP) / pitch
	var first := first_row(room.sel, rows.size(), cap)
	var n := mini(cap, rows.size())
	_rect(X - 16, TOP - 16, w + 32, n * pitch + 32, PANEL)
	for i in range(first, first + n):
		_row(rows[i], i, X, TOP + (i - first) * pitch, w, pitch, sc, i == room.sel and rows[i]["enabled"])
	if first > 0:
		_text("more above", X + w - v.tw("more above", SMALL), TOP - 16 - v.th(SMALL) - 2, SOFT, SMALL)
	if first + n < rows.size():
		_text("more below", X + w - v.tw("more below", SMALL), TOP + n * pitch + 20, SOFT, SMALL)

func _own_row(r: Dictionary, i: int, x: int, y: int, w: int, h: int, on: bool, sc: float) -> bool:
	if r["kind"] == "side":
		_track(r, i, x, y, w, h, on, sc)
	return r["kind"] == "side"

## a controller to slide: home on the left, away on the right, not playing between them
func _track(r: Dictionary, i: int, x: int, y: int, w: int, h: int, on: bool, sc: float) -> void:
	var c := MenuView.INK if on else SOFT
	var place := room.place_of(r["label"])
	var x0 := x + w / 2 - 330
	var labels := ["Home", "Not playing", "Away"]
	for k in 3:
		var cx := x0 + 330 * k
		var tw := v.tw(labels[k], sc)
		if k == place:
			_rect(cx - tw / 2 - 26, y + 8, tw + 52, h - 16, MenuView.INK if on else MenuView.PAPER)
		_text(labels[k], cx - tw / 2, y + (h - v.th(sc)) / 2,
			(MenuView.PAPER if on else MenuView.INK) if k == place else (Color(c, 0.55) if on else MenuView.DIM), sc)
	if on:
		if place > 0:
			_arrow(x0 - 130, y + h / 2, -1, c)
			_hit(x0 - 165, y, 330 * place, h, "west", i)
		if place < 2:
			_arrow(x0 + 790, y + h / 2, 1, c)
			_hit(x0 + 330 * place + 165, y, 330 * (2 - place), h, "east", i)

## what the selected row is about
func _about(x: int, y: int) -> void:
	var r := room.current()
	var text: String = room.note if room.note != "" else r.get("help", "")
	if text == "":
		return
	var w := MenuView.W - X - x
	var at := v.rows_root.get_child_count()
	var end := _wrapped(text, x + 28, y + 76, w - 56, SOFT, BODY)
	var head: String = room.note_head if room.note_head != "" else r["label"]
	_text(v.elide_text(head, w - 56, 1.7), x + 28, y + 14, MenuView.WHITE, 1.7)
	_rect(x, y - 16, w, end - y + 32, PANEL)
	v.rows_root.move_child(v.rows_root.get_child(v.rows_root.get_child_count() - 1), at)

## the first visit's page about the HD download: what it is, and the two answers under it
func _offer() -> void:
	const W := 1728
	const PITCH := 78
	var rows := room.rows()
	var top := BAR_Y - 44 - rows.size() * PITCH
	_rect(X - 16, TOP - 16, W + 32, top - 32 - TOP, PANEL)
	var y := TOP + 14
	for part in room.hd_offer_text():
		_text(part[0], X + 24, y, MenuView.AMBER, 1.7)
		y = _wrapped(part[1], X + 24, y + 56, W - 48, MenuView.WHITE, BODY) + 30
	_rect(X - 16, top - 16, W + 32, rows.size() * PITCH + 32, PANEL)
	for i in rows.size():
		_row(rows[i], i, X, top + i * PITCH, W, PITCH, 1.7, i == room.sel)

# ---------------------------------------------------------------------------------------------
# the matchup
# ---------------------------------------------------------------------------------------------

const ALIKE := "The jerseys look alike"

## the darker of the team's two jerseys: one of them is nearly always white
func _team_color(s: int, id: int) -> Color:
	var a := JerseyText.team_color(id, Session.exhibition_set_for(s), Sim.JERSEY_HOME)
	var b := JerseyText.team_color(id, Session.exhibition_set_for(s), Sim.JERSEY_AWAY)
	return (a if a.get_luminance() < b.get_luminance() else b).darkened(0.25)

func _card(s: int, x: int, w: int) -> void:
	const H := 370
	var teams := room.fm._side_teams(s)
	var now := room.current()
	var chosen: bool = now.get("act", "") == ["home", "away"][s] or (now.get("act", "") == "jersey" and now["at"] == s)
	if chosen:
		_rect(x - 8, TOP - 8, w + 16, H + 16, MenuView.PAPER)
	if teams.is_empty():
		_rect(x, TOP, w, H, PANEL)
		return
	var id: int = teams[room._team_pos(s)][0]
	var c := _team_color(s, id)
	var ink := MenuView.INK if c.get_luminance() > 0.45 else MenuView.WHITE
	_rect(x, TOP, w, H, c)
	_hit(x, TOP, w, H, "side", s)
	_text(["Home", "Away"][s], x + 28, TOP + 20, ink, BODY)
	# the player in the team's jersey stands on the right; a click there changes it
	const KIT_W := 300
	_rect(x + w - KIT_W, TOP, KIT_W, H - 52, KitPreview.ICE)
	KitPreview.draw(self, s, room.kit(s), Vector2(x + w - KIT_W / 2 + [14, -22][s], TOP + H - 66), 324)
	_hit(x + w - KIT_W, TOP, KIT_W, H - 52, "kit", s)
	_draw_logo(id, Session.exhibition_set_for(s), ink == MenuView.WHITE, Vector2(x + w - KIT_W - 126, TOP + 112), .75)
	var db := room.fm._side_db(s)
	var info: Database.TeamInfo = db.load_team(id) if db != null else null
	if info != null:
		_text(info.abbrev.strip_edges(), x + 28, TOP + 84, ink, 4.0)
	_text(v.elide_text(room.team_name(s), w - 40 - KIT_W, 1.9), x + 28, TOP + 222, ink, 1.9)
	# the league and season, with the arrows of a value
	var set_name := RosterSets.roster_set_name(Session.exhibition_set_for(s))
	var sw := v.tw(set_name, BODY)
	_rect(x + 28, TOP + 272, sw + 112, 42, Color(0, 0, 0, 0.45))
	_text(set_name, x + 84, TOP + 293 - v.th(BODY) / 2, MenuView.WHITE, BODY)
	_arrow(x + 54, TOP + 293, -1, MenuView.WHITE)
	_arrow(x + 114 + sw, TOP + 293, 1, MenuView.WHITE)
	_hit(x + 28, TOP + 266, 56, 52, "set_west", s)
	_hit(x + 84, TOP + 266, sw + 56, 52, "set_east", s)
	var who := room.player_of(s)
	_rect(x, TOP + H - 52, w, 52, Color(0, 0, 0, 0.55))
	_text(who, x + 28, TOP + H - 26 - v.th(BODY) / 2, MenuView.WHITE if who != "Computer" else SOFT, BODY)
	if room.look_alike():
		_text(ALIKE, x + w - 28 - v.tw(ALIKE, BODY), TOP + H - 26 - v.th(BODY) / 2, MenuView.AMBER, BODY)

func _match() -> void:
	var rows := room.rows()
	const Y := 550
	var pitch := mini(76, (BAR_Y - 28 - Y) / rows.size())
	_rect(X - 16, Y - 12, 1728 + 32, rows.size() * pitch + 24, PANEL)
	for i in rows.size():
		_row(rows[i], i, X, Y + i * pitch, 1728, pitch, BODY, i == room.sel and rows[i]["enabled"])

# ---------------------------------------------------------------------------------------------
# Options, Edit lines
# ---------------------------------------------------------------------------------------------

func _tabs() -> void:
	_rect(0, 0, MenuView.W, 124, PANEL)
	var widths := LockerRoom.TABS.map(func(t): return v.tw(t[0], BODY) + 48)
	var x: int = (MenuView.W - widths.reduce(func(a, b): return a + b)) / 2
	var keys := room.key_name("page").split("/")
	_key(keys[0], x - v.tw(keys[0], SMALL) - 60, 46)
	for i in LockerRoom.TABS.size():
		var on := i == room.tab
		if on:
			_rect(x, 34, widths[i], 58, MenuView.PAPER)
		_text(LockerRoom.TABS[i][0], x + 24, 63 - v.th(BODY) / 2, MenuView.INK if on else SOFT, BODY)
		_hit(x, 20, widths[i], 84, "tab", i)
		x += widths[i]
	_key(keys[1], x + 36, 46)

## the player in the jersey of the team whose page is open
func _worn() -> void:
	var s: int = LockerRoom.TABS[room.tab][1] - 1
	if s < 0 or room.kit(s).is_empty():
		return
	const H := 470
	var w := MenuView.W - X - 1180
	var top := BAR_Y - 40 - H
	_rect(1180, top, w, H, KitPreview.ICE)
	KitPreview.draw(self, s, room.kit(s), Vector2(1180 + w / 2, top + H - 22), 440)

func _lines() -> void:
	var ed := room.lines()
	if ed == null:
		return
	_title("Edit lines: %s" % room.team_name(room.side))
	const W := 1000
	const PITCH := 52
	var sub := ed.mode == "sub"
	var all := ed.build_rows()
	var attr := ed.attr_label().capitalize()
	var y := TOP + 44
	var cap := (BAR_Y - 40 - y) / PITCH
	_rect(X - 16, TOP - 16, W + 32, cap * PITCH + 76, PANEL)
	_text("Replace with" if sub else "Player", X + 24, TOP - 4, SOFT, SMALL)
	_text(attr, X + W - 24 - v.tw(attr, SMALL), TOP - 4, SOFT, SMALL)
	var rows: Array = all
	var sel := ed.cursor
	if sub:
		var target: Dictionary = all[ed.sub_target]
		rows = ed.sub_candidates().map(func(r): return {"kind": "row", "cat": target["cat"], "slot": target["slot"], "roster": r})
		sel = ed.sub_cursor
	var first := first_row(sel, rows.size(), cap)
	for i in range(first, mini(rows.size(), first + cap)):
		var d: Dictionary = rows[i]
		var ry := y + (i - first) * PITCH
		var ty := ry + (PITCH - v.th(BODY)) / 2
		if d["kind"] != "row":
			_text(v.le_head_text(d["cat"]), X + 24, ty, MenuView.AMBER, BODY)
			continue
		var on := i == sel and ed.options < 0
		if on:
			_rect(X, ry + 1, W, PITCH - 2, MenuView.PAPER)
		var c := MenuView.INK if on else MenuView.WHITE
		var name := v.le_row_text(ed, d, false).strip_edges()
		if sub and ed.is_scratched(d["roster"]):
			name += " (scratched)"
		_text(name, X + 48, ty, c, BODY)
		var value := ExLineEdit.attr_value(ed.info, d["roster"], ed.attr_idx())
		_text(value, X + W - 24 - v.tw(value, BODY), ty, c, BODY)
		_hit(X, ry, W, PITCH, "cand" if sub else "line", i)
	var px := 1140
	var pw := MenuView.W - X - px
	if ed.options >= 0:
		_rect(px, TOP - 16, pw, ExLineEdit.OPTIONS.size() * 66 + 32, PANEL)
		var names := ["Original lines", "My saved lines", "Save these lines"]
		for i in names.size():
			var on := i == ed.options
			if on:
				_rect(px + 12, TOP + i * 66 + 2, pw - 24, 62, MenuView.PAPER)
			_text(names[i], px + 36, TOP + i * 66 + (66 - v.th(BODY)) / 2, MenuView.INK if on else MenuView.WHITE, BODY)
			_hit(px, TOP + i * 66, pw, 66, "option", i)
		return
	var help := room.note
	if help == "":
		help = "Pick the player who takes this place." if sub \
			else "Changes count for the next match. Save the lines to have them back later."
	if sub:
		help = "%s\n%s" % [v.le_row_text(ed, all[ed.sub_target], false).strip_edges(), help]
	_rect(px, TOP - 16, pw, 190, PANEL)
	_wrapped(help, px + 28, TOP + 6, pw - 56, SOFT, BODY)
