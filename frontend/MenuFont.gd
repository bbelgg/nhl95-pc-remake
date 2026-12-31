extends RefCounted
## The menus' font. The game's indus030 draws V like U with one corner cut, W like two of them and X
## like H with a narrow waist, large and small, so "Save" reads as "Saue", "Next" as "Neht" and the
## left wing "LW" as "LLI". The new menus write with a copy of the font in memory whose V, v, W, w, X
## and x are drawn from slanted strokes, as
## its own K and k are: the same height, the same thickness. Every other letter is the font's own,
## and neither the game's file nor the loaded font is changed (the box scores keep the original).
##
##   const MenuFont := preload("res://frontend/MenuFont.gd")

const CAP := [2, 18]                       # the first row and the height of the capitals
const LOW := [6, 14]                       # and of the small letters
## letter: [crossing strokes (X) or meeting ones (V), rows, width without the gap, stroke, how many
## side by side, each sharing a stroke's width with the last (W is two V)]
const SHAPES := {"V": [false, CAP, 14, 4, 1], "v": [false, LOW, 12, 4, 1], "W": [false, CAP, 12, 4, 2], "w": [false, LOW, 11, 3, 2],
	"X": [true, CAP, 14, 5, 1], "x": [true, LOW, 12, 4, 1]}
const GAP := 1                             # to the next letter, as after the font's others
const HEIGHT := 26

static var _made := {}                     # the font's data -> its copy

## the font with readable letters; one that is not indus030 (or null) as it is
static func of(font: Vfn) -> Vfn:
	if font == null or font.height != HEIGHT or font.width_tab == 0 or font.height_tab != 0 or font.adv_tab != 0 \
			or font.xoff_tab != 0 or font.yoff_tab != 0 or font.first > 0x56 or font.last < 0x78:
		return font
	var key := hash(font.data)
	if not _made.has(key):
		var d := font.data.duplicate()     # (packed arrays are shared until one is written)
		for letter in SHAPES:
			var i: int = letter.unicode_at(0) - font.first
			var rows := glyph(letter)
			d.encode_u32(0x20 + i * 4, d.size() - font.glyph_base)
			d[font.width_tab + i] = rows[0].length()
			for r in rows:
				for x in range(0, r.length(), 8):
					var b := 0
					for k in 8:
						b = b << 1 | int(x + k < r.length() and r[x + k] == "#")
					d.append(b)
		_made[key] = Vfn.parse(d)
	return _made[key]

## a letter as its rows of "#" and "."
static func glyph(letter: String) -> PackedStringArray:
	var s: Array = SHAPES[letter]
	var tall: int = s[1][1]
	var wide: int = s[2]
	var stroke: int = s[3]
	var room := (wide - stroke) / 2        # how far each stroke leans
	var next := wide - stroke              # from one to the one beside it
	var out := PackedStringArray()
	for y in HEIGHT:
		var r := ".".repeat(wide + next * (s[4] - 1) + GAP)
		var at: int = y - s[1][0]
		if at >= 0 and at < tall:
			var lean := at * (room + 1) / tall
			if s[0]:
				at = mini(at, tall - 1 - at)
				lean = (at * room * 2 + tall / 2 - 1) / (tall - 2)
			for n in s[4]:
				for x in stroke:
					r[next * n + lean + x] = "#"
					r[next * n + wide - 1 - lean - x] = "#"
		out.append(r)
	return out
