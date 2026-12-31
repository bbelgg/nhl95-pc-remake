class_name PhotoBg
extends RefCounted
## Shared menu-background helper: cover-crops PNG art to a screen size and,
## for the indexed Screen8 front end, maps it into palette indices that leave
## the menu UI colors alone. True-color node layers (MenuView, PauseMenu) use
## texture(); the 640/880-wide Screen8 pause screens use paint().
##
## Screen8 mapping: each photo pixel goes to the nearest color of the 6x6x6
## web-safe cube, placed at palette indices outside UI_RESERVED, so menu text,
## selection bars and dialog frames render exactly as on black. The combined
## palette is the grey ramp everywhere else (identical UI look), with optional
## extra baked entries (the Edit Lines heading blue). Everything is built once
## per (image, width) and cached; per-frame draws only blit the buffer.

## menu background art (copies; the originals stay in extras/images)
const GEM_MAIN := "res://assets/exports/gem14.png"
const GEM_PAUSE := "res://assets/exports/gem15.png"
const GEM_EDIT := "res://assets/exports/gem18.png"
## League Setup backdrop (extras/images/gem16.png) and the Custom League hub
## plus its child pages (extras/images/gem12.png)
const GEM_SETUP := "res://assets/exports/gem16.png"
const GEM_HUB := "res://assets/exports/gem12.png"

## palette indices the pause/edit UI paints with (bars, text, cursor, dialog
## colors, transparency marker): photo pixels never map here, and their DAC
## entries keep grey-ramp values so the UI looks exactly as on black
const UI_RESERVED := [0x00, 0x40, 0x9a, 0xf7, 0xf8, 0xf9, 0xfa, 0xff]

## web-safe cube levels, 8 bit and 6 bit DAC
const CUBE_8 := [0, 51, 102, 153, 204, 255]
const CUBE_6 := [0, 13, 25, 38, 50, 63]

static var _chan := []          # 32-entry 5-bit -> cube-component map, lazy
static var _bufs := {}          # "path|w|extra" -> {img: R8 w x H, pal: 768}
static var _tex := {}           # "path|wxh" -> true-color Texture2D

static func clear_cache() -> void:
	_bufs.clear()
	_tex.clear()

## plain project-relative paths also resolve when the working directory is not
## the project root (headless runs, installed builds)
static func candidate_paths(path: String) -> PackedStringArray:
	var out := PackedStringArray()
	out.append(path)
	if path.begins_with("res://"):
		out.append(ProjectSettings.globalize_path(path))
	else:
		out.append(ProjectSettings.globalize_path("res://" + path))
	return out

static func load_image_file(path: String) -> Image:
	for full in candidate_paths(path):
		if not FileAccess.file_exists(full):
			continue
		var img: Image = Image.load_from_file(full)
		if img != null and not img.is_empty():
			return img
	# exported builds hold only the imported texture (.ctex), never the source
	# PNG: without this fallback every photo menu painted no background there,
	# so old selection bars stayed on the black screen
	if path.begins_with("res://") and ResourceLoader.exists(path):
		var tex := load(path) as Texture2D
		if tex != null:
			var img := tex.get_image()
			if img != null and not img.is_empty():
				if img.is_compressed():
					img.decompress()
				return img
	return null

## uniform scale to cover w x h, then the centered crop (the image edges hold
## no important content). Bilinear: fractional scales would shimmer in
## nearest. Null on empty input.
static func cover_crop(img: Image, w: int, h: int) -> Image:
	if img == null or img.is_empty() or w <= 0 or h <= 0:
		return null
	var s := maxf(float(w) / img.get_width(), float(h) / img.get_height())
	var big := img.duplicate() as Image
	big.resize(maxi(1, int(ceil(img.get_width() * s))), maxi(1, int(ceil(img.get_height() * s))),
		Image.INTERPOLATE_BILINEAR)
	var x := maxi(0, (big.get_width() - w) / 2)
	var y := maxi(0, (big.get_height() - h) / 2)
	return big.get_region(Rect2i(x, y, w, h))

## palette indices available to photos, sorted (216 cube colors fit: 256 - 8)
static func free_indices() -> Array:
	var out := []
	for i in 256:
		if not i in UI_RESERVED:
			out.append(i)
	return out

## 5-bit channel value (0..31) to web-safe cube component (0..5)
static func _chan_map() -> Array:
	if _chan.is_empty():
		for v in 32:
			_chan.append(clampi(int(v * 5.0 / 31.0 + 0.5), 0, 5))
	return _chan

## cover-cropped photo mapped to free palette indices (R8 buffer) + combined
## palette (grey ramp + cube colors at the mapped indices + extra baked
## entries like {0x9a: [36, 44, 63]}). Cached per path/width/extra. {} when
## the file is missing.
static func build(path: String, w: int, h: int, extra := {}) -> Dictionary:
	var ekey := "%s|%d|%s" % [path, w, str(extra)]
	if _bufs.has(ekey):
		return _bufs[ekey]
	var out := {}
	var img := load_image_file(path)
	if img == null:
		return out
	var cut := cover_crop(img, w, h)
	if cut == null:
		return out
	cut.convert(Image.FORMAT_RGBA8)
	var data := cut.get_data()
	var chan := _chan_map()
	var free := free_indices()
	var buf := PackedByteArray()
	buf.resize(w * h)
	var stride := 4
	for i in w * h:
		var r: int = chan[data[i * stride] >> 3]
		var g: int = chan[data[i * stride + 1] >> 3]
		var b: int = chan[data[i * stride + 2] >> 3]
		buf[i] = int(free[r * 36 + g * 6 + b])
	out["img"] = Image.create_from_data(w, h, false, Image.FORMAT_R8, buf)
	# grey ramp base (mirrors FrontEnd._grey_palette, which is private):
	# every non-photo index keeps its exact on-black look
	var pal := PackedByteArray()
	pal.resize(768)
	for i in 256:
		for c in 3:
			pal[i * 3 + c] = i >> 2
	for r in 6:
		for g in 6:
			for b in 6:
				var at := (free[r * 36 + g * 6 + b] as int) * 3
				pal[at] = CUBE_6[r]
				pal[at + 1] = CUBE_6[g]
				pal[at + 2] = CUBE_6[b]
	for k in extra.keys():
		var idx := int(k)
		var rgb: Array = extra[k]
		if idx >= 0 and idx < 256 and rgb.size() >= 3:
			pal[idx * 3] = clampi(int(rgb[0]), 0, 63)
			pal[idx * 3 + 1] = clampi(int(rgb[1]), 0, 63)
			pal[idx * 3 + 2] = clampi(int(rgb[2]), 0, 63)
	out["pal"] = pal
	_bufs[ekey] = out
	return out

## the fade-in target palette for a photo screen (grey ramp when missing)
static func palette(path: String, w: int, h: int, extra := {}) -> PackedByteArray:
	var e := build(path, w, h, extra)
	if e.is_empty():
		var grey := PackedByteArray()
		grey.resize(768)
		for i in 256:
			for c in 3:
				grey[i * 3 + c] = i >> 2
		return grey
	return e["pal"]

## blit a photo background into a Screen8 and set its palette (the per-frame
## draw functions call this instead of clear). False when missing (caller
## keeps its old behavior).
static func paint(scr: Screen8, path: String, extra := {}) -> bool:
	var e := build(path, Screen8.W, Screen8.H, extra)
	if e.is_empty():
		return false
	scr.restore(e["img"])
	scr.setpalette(e["pal"])
	return true

## true-color cover for node layers (MenuView, PauseMenu), cached
static func texture(path: String, w: int, h: int) -> Texture2D:
	var key := "%s|%dx%d" % [path, w, h]
	if _tex.has(key):
		return _tex[key]
	var img := load_image_file(path)
	if img == null:
		return null
	var cut := cover_crop(img, w, h)
	if cut == null:
		return null
	var tex := ImageTexture.create_from_image(cut)
	_tex[key] = tex
	return tex
