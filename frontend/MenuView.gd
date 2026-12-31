class_name MenuView
extends RefCounted
## The 1920x1080 layer the menus are painted on: the picture behind, VFN text textures (never a
## stretched image) and the places the pointer can hit. LockerView paints the front menu on it,
## MenuSheet and its pages everything else; the state is theirs.

const MenuFont := preload("res://frontend/MenuFont.gd")

const W := 1920
const H := 1080
const LAYER := 30              # above the Screen8 layer (FrontEnd.layer = 20)

const WHITE := Color.WHITE
const DIM := Color(0.45, 0.45, 0.52)
const INK := Color(0.04, 0.04, 0.08)
const PAPER := Color(0.92, 0.92, 0.94)
const BACK := Color(0.015, 0.015, 0.03)
const AMBER := Color(1.0, 0.72, 0.25)
const RED_INK := Color(0.62, 0.04, 0.07)   # red text on PAPER

## menu text scale over the native VFN bitmaps (bilinear): ~20% larger body text
const TEXT_SCALE := 1.2

## background sources, first exact-1920x1080 hit wins (see pick_background)
const BG_WIDE := ["user://menu_bg_1920x1080.png", "res://assets/exports/menu_bg_1920x1080.png"]
const BG_SOURCE := PhotoBg.GEM_MAIN

var fe = null
var layer: CanvasLayer = null
var rows_root: Node2D = null
var hits: Array = []           # {rect, kind, a, b} of the last sync
var cache := {}                # [font, text, color] -> Texture2D
static var _bg_tex: Texture2D = null   # cover background, built once
var photo := ""                # another picture behind the menu (a path of PhotoBg), "" the main menu's
var font: Vfn = null           # indus030 (Tonight's Lineups) with readable V and X, fallback font_main

func _init(f = null) -> void:
	fe = f

## show the layer (builds nodes, hides the legacy pointer sprite)
func show() -> void:
	hide()
	font = MenuFont.of(fe.fonts.get("indus030", fe.font_main)) if fe != null else null
	layer = CanvasLayer.new()
	layer.layer = LAYER
	fe.add_child(layer)
	var back := ColorRect.new()
	back.color = BACK
	back.set_anchors_preset(Control.PRESET_FULL_RECT)
	layer.add_child(back)
	paint_background()
	rows_root = Node2D.new()
	layer.add_child(rows_root)

func hide() -> void:
	cache.clear()
	hits.clear()
	if layer != null and is_instance_valid(layer):
		layer.queue_free()
	layer = null
	rows_root = null

## background loading: an exact 1920x1080 file covers; otherwise the main-menu
## art (gem14) covers the window with a centered crop (aspect kept, never
## stretched); otherwise the dark fill stands alone.
static func pick_background(load_image: Callable) -> Dictionary:
	for p in BG_WIDE:
		var img: Image = load_image.call(p)
		if img != null and img.get_width() == W and img.get_height() == H:
			return {"image": img, "scale": 1.0}
	var src: Image = load_image.call(BG_SOURCE)
	if src != null and src.get_width() > 0 and src.get_height() > 0:
		var cut := PhotoBg.cover_crop(src, W, H)
		if cut != null:
			return {"image": cut, "scale": 1.0}
	return {}

static func load_image_file(path: String) -> Image:
	return PhotoBg.load_image_file(path)

static func _candidate_paths(path: String) -> PackedStringArray:
	return PhotoBg.candidate_paths(path)

func paint_background() -> void:
	var tex: Texture2D = PhotoBg.texture(photo, W, H) if photo != "" else null
	if tex == null:
		if _bg_tex == null:            # one cover texture per session (shows rebuild the layer every visit)
			var plan := pick_background(load_image_file)
			if plan.is_empty():
				return
			_bg_tex = ImageTexture.create_from_image(plan["image"])
		tex = _bg_tex
	var sp := Sprite2D.new()
	sp.texture = tex
	sp.centered = true
	sp.position = Vector2(W / 2, H / 2)
	sp.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	layer.add_child(sp)
	layer.move_child(sp, 1)

## scaled text metrics (keep layout, rects and textures consistent);
## sc selects the scale so headings can render larger
func tw(s: String, sc: float = TEXT_SCALE) -> int:
	return int((font.text_width(s) if font != null else s.length() * 8) * sc)

func th(sc: float = TEXT_SCALE) -> int:
	return int((font.height if font != null else 16) * sc)

## cached text texture (white/dim/dark on transparent), upscaled for legibility
func text_tex(s: String, color: Color, sc: float = TEXT_SCALE) -> Texture2D:
	var key := "%s\n%s\n%f" % [s, color.to_html(), sc]
	if cache.has(key):
		return cache[key]
	var img := font.render(s, color) if font != null else Image.create_empty(1, 1, false, Image.FORMAT_RGBA8)
	img.resize(maxi(1, int(img.get_width() * sc)), maxi(1, int(img.get_height() * sc)), Image.INTERPOLATE_BILINEAR)
	var tex := ImageTexture.create_from_image(img)
	cache[key] = tex
	return tex

## the front menu as it is now, with the rectangles the mouse finds
func sync(fm: FrontMenu) -> void:
	for c in rows_root.get_children():
		c.queue_free()
	hits.clear()
	if fm.locker != null:
		LockerView.new(self).paint(fm.locker)

## hit test for the pointer; {} when nothing hit
func hit_at(x: int, y: int) -> Dictionary:
	for i in range(hits.size() - 1, -1, -1):     # (what was painted last lies on top)
		if ((hits[i]["rect"]) as Rect2i).has_point(Vector2i(x, y)):
			return hits[i]
	return {}

# ---------------------------------------------------------------------------------------------
# texts of the line editor (LockerView paints them)
# ---------------------------------------------------------------------------------------------

## one editor row's text: "<pos> <num> <name> <value>" (value omitted when hidden)
func le_row_text(ed: ExLineEdit, d: Dictionary, show_value: bool) -> String:
	var r := int(d.get("roster", -1))
	var pos := "?"
	var num := "--"
	var nm := "(empty)"
	if r >= 0 and r < 28 and ed.info != null:
		var p: Database.Player = ed.info.player(r)
		if p != null:
			num = "%2d" % p.number
			nm = "%s. %s" % [p.first.left(1), p.last]
			pos = ExLineEdit.slot_pos(ed.info, int(d.get("cat", 0)), int(d.get("slot", -1)), r)
		else:
			pos = ExLineEdit.slot_pos(ed.info, int(d.get("cat", 0)), int(d.get("slot", -1)), r)
	elif int(d.get("slot", -2)) >= 0:
		pos = ExLineEdit.slot_pos(ed.info, int(d.get("cat", 0)), int(d.get("slot", -1)), r)
	var t := "%s %s %-16s" % [pos, num, nm.left(16)]
	if show_value:
		t += " %s" % ExLineEdit.attr_value(ed.info, r, ed.attr_idx())
	return t

## category header text
func le_head_text(ci: int) -> String:
	if ci >= 0 and ci < ExLineEdit.CATS.size():
		return str((ExLineEdit.CATS[ci] as Dictionary)["title"])
	return "Scratches"

func elide_text(text: String, max_w: int, sc: float) -> String:
	if tw(text, sc) <= max_w:
		return text
	var shown := text
	while shown.length() > 1 and tw(shown + "..", sc) > max_w:
		shown = shown.substr(0, shown.length() - 1)
	return shown + ".."

## word-wrap one paragraph to max_w at the menu text scale; a long word (a URL)
## is split at the width rather than clipping
func wrap_text(s: String, max_w: int, sc: float = TEXT_SCALE) -> PackedStringArray:
	var out := PackedStringArray()
	if s.is_empty():
		out.append("")
		return out
	var line := ""
	for word in s.split(" ", false):
		var candidate := word if line.is_empty() else line + " " + word
		if tw(candidate, sc) <= max_w:
			line = candidate
			continue
		if not line.is_empty():
			out.append(line)
			line = ""
		if tw(word, sc) <= max_w:
			line = word
			continue
		var part := ""
		for i in word.length():
			var ch := word[i]
			if not part.is_empty() and tw(part + ch, sc) > max_w:
				out.append(part)
				part = ch
			else:
				part += ch
		line = part
	if not line.is_empty():
		out.append(line)
	return out
