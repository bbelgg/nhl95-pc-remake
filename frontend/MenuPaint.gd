class_name MenuPaint
extends RefCounted
## The look of the menus: dark panels over a picture, the selected row dark on white, the keys along
## the bottom, on MenuView's 1920x1080 layer. LockerView paints the front menu with it, MenuSheet
## every other screen. Text and hit rectangles go through MenuView, so the mouse finds everything
## the same way.

const PANEL := Color(0.02, 0.03, 0.07, 0.86)
const BAR := Color(0.02, 0.03, 0.07, 0.94)
const SOFT := Color(0.74, 0.77, 0.85)      # text beside the rows
const RED := Color(0.72, 0.07, 0.10)       # Face off
const X := 96
const TITLE_Y := 40
const TOP := 150
const BAR_Y := 1004
const BIG := 2.0                           # text scales over the bitmap font
const BODY := 1.45
const SMALL := 1.2
const LOGO := Vector2(300, 210)            # the most a team's logo takes
const Crests := preload("res://view/hd/crests.gd")
const Wardrobe := preload("res://view/hd/wardrobe.gd")

static var _logos: Dictionary = {}         # logo file or index -> Texture2D (null when there is none)

var v: MenuView

func _init(view: MenuView) -> void:
	v = view

func _rect(x: int, y: int, w: int, h: int, c: Color) -> void:
	var r := ColorRect.new()
	r.color = c
	r.position = Vector2(x, y)
	r.size = Vector2(w, h)
	v.rows_root.add_child(r)

func _text(s: String, x: int, y: int, c: Color, sc: float) -> void:
	if s == "":
		return
	var sp := Sprite2D.new()
	sp.texture = v.text_tex(s, c, sc)
	sp.centered = false
	sp.position = Vector2(x, y)
	sp.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	v.rows_root.add_child(sp)

## a small triangle pointing left (-1) or right (1), its middle at x, y
func _arrow(x: int, y: int, dir: int, c: Color) -> void:
	var p := Polygon2D.new()
	p.polygon = PackedVector2Array([Vector2(x + 9 * dir, y), Vector2(x - 8 * dir, y - 11), Vector2(x - 8 * dir, y + 11)])
	p.color = c
	v.rows_root.add_child(p)

func _hit(x: int, y: int, w: int, h: int, what: String, at: Variant) -> void:
	v.hits.append({"rect": Rect2i(x, y, w, h), "kind": "locker", "a": what, "b": at})

func _title(s: String) -> void:
	_rect(0, 0, MenuView.W, 124, PANEL)
	_text(s, X, TITLE_Y, MenuView.WHITE, 2.2)

## text broken into lines of at most w pixels
func _wrapped(s: String, x: int, y: int, w: int, c: Color, sc: float) -> int:
	for part in s.split("\n"):
		var line := ""
		for word in part.split(" "):
			var longer := word if line == "" else line + " " + word
			if line != "" and v.tw(longer, sc) > w:
				_text(line, x, y, c, sc)
				y += v.th(sc) + 8
				line = word
			else:
				line = longer
		_text(line, x, y, c, sc)
		y += v.th(sc) + 8
	return y

## the first row to show so that the selected one is in sight: a window of `cap` rows around it
static func first_row(sel: int, n: int, cap: int) -> int:
	return clampi(sel - cap / 2, 0, maxi(0, n - cap))

## a row of a list: `kind` "go", "value" (arrows beside its value), "start" (red, in the middle), "head"
## (a heading), "text"; the painter of a kind of its own gets it through _own_row
func _row(r: Dictionary, i: int, x: int, y: int, w: int, h: int, sc: float, on: bool, what := "row") -> void:
	var start: bool = r["kind"] == "start"
	if on or start:
		_rect(x, y + 2, w, h - 4, MenuView.PAPER if on else RED)
	var c := MenuView.INK if on else (MenuView.WHITE if r["enabled"] else MenuView.DIM)
	if r["kind"] == "head":
		_text(v.elide_text(r["label"], w - 48, sc), x + 24, y + (h - v.th(sc)) / 2, MenuView.AMBER, sc)
		return
	var ty := y + (h - v.th(sc)) / 2
	if start:
		_text(r["label"], x + (w - v.tw(r["label"], sc)) / 2, ty, MenuView.RED_INK if on else c, sc)
	else:
		_text(v.elide_text(r["label"], w - 48 - (v.tw(r["value"], sc) + 90 if r["value"] != "" else 0), sc), x + 24, ty, c, sc)
	_hit(x, y, w, h, what, i)
	if _own_row(r, i, x, y, w, h, on, sc):
		return
	if r["value"] == "":
		return
	# the arrows stand where they work, so their room is kept on every row that has a value
	var value := v.elide_text(r["value"], w * 2 / 3, sc)
	var right := x + w - 60
	var left := right - v.tw(value, sc)
	_text(value, left, ty, c if on or not r["enabled"] else SOFT, sc)
	if r.has("swatch"):
		_rect(left - 100, y + 12, 44, h - 24, c)
		_rect(left - 97, y + 15, 38, h - 30, r["swatch"])
	if on and r["kind"] == "value":
		_arrow(left - 26, y + h / 2, -1, c)
		_arrow(right + 26, y + h / 2, 1, c)
		_hit(left - 60, y, 56, h, "west", i)
		_hit(right + 4, y, 56, h, "east", i)

func _own_row(_r: Dictionary, _i: int, _x: int, _y: int, _w: int, _h: int, _on: bool, _sc: float) -> bool:
	return false

## a question over the page; `answers` side by side, the chosen one lit
func _ask(lines: Array, answers: Array, sel: int) -> void:
	v.hits.clear()             # nothing behind the question answers the mouse
	_rect(0, 0, MenuView.W, MenuView.H, Color(0, 0, 0, 0.55))
	var w := 860
	var widest := 0
	for a in answers:
		widest = maxi(widest, v.tw(str(a), BODY) + 60)
	w = maxi(w, (widest + 40) * answers.size() + 40)
	for l in lines:
		w = maxi(w, v.tw(l, 1.7) + 120)
	w = mini(w, MenuView.W - 80)
	var h := 90 + lines.size() * 62 + (110 if not answers.is_empty() else 0)
	var x := (MenuView.W - w) / 2
	var y := (MenuView.H - h) / 2
	_rect(x - 4, y - 4, w + 8, h + 8, MenuView.PAPER)
	_rect(x, y, w, h, MenuView.BACK)
	for i in lines.size():
		var s := v.elide_text(lines[i], w - 80, 1.7)
		_text(s, x + (w - v.tw(s, 1.7)) / 2, y + 48 + i * 62, MenuView.WHITE if i == 0 else SOFT, 1.7)
	var n := answers.size()
	var bw := (w - 40 * (n + 1)) / maxi(1, n)
	for i in n:
		var bx := x + 40 + i * (bw + 40)
		var by := y + h - 110
		var on := i == sel
		_rect(bx, by, bw, 70, MenuView.PAPER if on else Color(1, 1, 1, 0.12))
		var s := v.elide_text(str(answers[i]), bw - 16, BODY)
		_text(s, bx + (bw - v.tw(s, BODY)) / 2, by + 35 - v.th(BODY) / 2, MenuView.INK if on else MenuView.WHITE, BODY)
		_hit(bx, by, bw, 70, "answer", i)

## a key with a border; its width
func _key(s: String, x: int, y: int) -> int:
	var w := v.tw(s, SMALL) + 24
	_rect(x, y, w, 38, SOFT)
	_rect(x + 2, y + 2, w - 4, 34, MenuView.BACK)
	_text(s, x + 12, y + 19 - v.th(SMALL) / 2, MenuView.WHITE, SMALL)
	return w

## the keys along the bottom: [[action, text]]; `name_of` tells what an action's key is called, "" none
func _bar(hints: Array, name_of: Callable) -> void:
	_rect(0, BAR_Y, MenuView.W, MenuView.H - BAR_Y, BAR)
	var x := X
	for h in hints:
		var k: String = name_of.call(h[0])
		if k == "":
			continue
		var x0 := x
		x += _key(k, x, BAR_Y + 19) + 14
		_text(h[1], x, BAR_Y + 38 - v.th(SMALL) / 2, SOFT, SMALL)
		x += v.tw(h[1], SMALL) + 40
		if h[0] in ["confirm", "escape", "special", "start", "extra"]:
			_hit(x0, BAR_Y, x - x0 - 20, MenuView.H - BAR_Y, "hint", h[0])

## a team's logo with its middle at `at`, `k` times the usual size
func _draw_logo(id: int, set_index: int, on_dark: bool, at: Vector2, k := 1.0) -> void:
	var logo := _logo(id, set_index, on_dark)
	if logo == null:
		return
	var sp := Sprite2D.new()
	sp.texture = logo
	sp.scale = Vector2.ONE * k * minf(LOGO.x / logo.get_width(), LOGO.y / logo.get_height())
	sp.position = at
	sp.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	v.rows_root.add_child(sp)

## The logo of a team, as in the matches (view/hd/wardrobe.gd): its own file in its
## roster pack or that of the 1994-95 club, else the original game's. Null when there is neither.
func _logo(id: int, set_index: int, on_dark: bool) -> Texture2D:
	var worn: Array = Wardrobe.pick(id, set_index, 0)
	var path := Crests.own(worn[2], worn[0], on_dark)
	if path != "":
		if not _logos.has(path):
			_logos[path] = _fitted(Crests._read(path))
		if _logos[path] != null:
			return _logos[path]
	var at := RosterSets.logo_index(id, set_index)
	if at < 0 or at > 27 or v.fe == null:
		return null
	if not _logos.has(at):
		var bank: Shpi = v.fe.bank("srlogo")
		var arena: Shpi = v.fe.bank("arena")
		var s: Shpi.Shape = bank.find(Exe.str_ptr(LeagueScreens.LOGO_NAMES + at * 4)) if bank != null else null
		_logos[at] = _cut_out(s, arena.palette()) if s != null and arena != null else null
	return _logos[at]

## a logo file at twice its size on the page, for screens with more pixels than the menu
static func _fitted(img: Image) -> Texture2D:
	if img == null:
		return null
	var k := minf(2.0 * LOGO.x / img.get_width(), 2.0 * LOGO.y / img.get_height())
	img.fix_alpha_edges()
	img.resize(maxi(1, roundi(img.get_width() * k)), maxi(1, roundi(img.get_height() * k)), Image.INTERPOLATE_LANCZOS)
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)

## The logo files changed.
static func forget_logos() -> void:
	_logos.clear()
	Crests.forget()

## The logos stand on colour 255 (magenta), which the original screens leave out. Colour 0 is
## the black of the logos, not a hole.
static func _cut_out(s: Shpi.Shape, pal: PackedColorArray) -> Texture2D:
	var img := Shpi.indexed_to_image(s.pixels, s.width, s.height, pal, 0xff)
	img.fix_alpha_edges()        # (no dark rim where the smooth scaling meets the hole)
	return ImageTexture.create_from_image(img)
