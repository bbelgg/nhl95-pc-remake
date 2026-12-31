class_name JerseyText
extends RefCounted
## The primary jersey-body colour of a team's selected palette record, and the
## outlined text used for the Home/Away jersey values.  The body source index
## 0xa5 is the same in the original and generated records; the record's own
## remap supplies the palette slot, so no team colours are hardcoded here.

const BODY_SOURCE := 0xa5
const HOME_FILL_INDEX := 0xf5
const AWAY_FILL_INDEX := 0xf6
const BLACK := 0x00
const WHITE := 0xff
const OUTLINE_OFFSETS := [
	Vector2i(-1, -1), Vector2i(0, -1), Vector2i(1, -1),
	Vector2i(-1, 0), Vector2i(1, 0),
	Vector2i(-1, 1), Vector2i(0, 1), Vector2i(1, 1),
]

static func fill_index(side: int) -> int:
	return AWAY_FILL_INDEX if side == 1 else HOME_FILL_INDEX

## the 0x1c0-byte record for a source team slot / roster set / jersey choice.
## The generated files are assembled exactly like the match palette's.
static func record_for(source_slot: int, set_index: int, jersey: int) -> PackedByteArray:
	var gf: Node = null
	var loop := Engine.get_main_loop()
	if loop is SceneTree:
		gf = (loop as SceneTree).root.get_node_or_null("GameFiles")
	var files := RosterSets.palette_files(_palette_bytes(gf, "homepals.bin"),
		_palette_bytes(gf, "awaypals.bin"), RosterSets.is_generated_index(set_index))
	var idx := RosterSets.palette_index(source_slot, set_index)
	var recs: PackedByteArray = files[1] if jersey == Sim.JERSEY_AWAY else files[0]
	var at := idx * RosterSets.PALETTE_RECORD
	if idx < 0 or at < 0 or at + RosterSets.PALETTE_RECORD > recs.size():
		return PackedByteArray()
	return recs.slice(at, at + RosterSets.PALETTE_RECORD)

## the installation palettes through GameFiles, or the checkout copy when the
## autoload is not reachable (headless script tests compile before it exists)
static func _palette_bytes(gf: Node, name: String) -> PackedByteArray:
	if gf != null:
		var data: PackedByteArray = gf.read_raw(name)
		if not data.is_empty():
			return data
	var base := "HOMEPALS.BIN" if name.begins_with("home") else "AWAYPALS.BIN"
	return FileAccess.get_file_as_bytes("res://assets/original_gamefiles/" + base)

## the RGB colour in a record's 64-colour block for a source index
static func palette_color(record: PackedByteArray, source: int) -> Color:
	if record.size() < 0x1c0:
		return Color(0.5, 0.5, 0.5)
	var dest := int(record[0xc0 + source])
	var slot := dest - 0x80
	if slot < 0 or slot >= 64:
		return Color(0.5, 0.5, 0.5)
	return Color.from_rgba8(record[slot * 3] * 255 / 63, record[slot * 3 + 1] * 255 / 63,
		record[slot * 3 + 2] * 255 / 63)

## the selected jersey's primary body colour
static func body_color(record: PackedByteArray) -> Color:
	return palette_color(record, BODY_SOURCE)

static func team_color(source_slot: int, set_index: int, jersey: int) -> Color:
	return body_color(record_for(source_slot, set_index, jersey))

## true when a screen already uses one of the scratch palette entries
static func touches_fill(record: PackedByteArray) -> bool:
	if record.size() < 0x1c0:
		return false
	for source in 0x100:
		var dest := int(record[0xc0 + source])
		if dest == HOME_FILL_INDEX or dest == AWAY_FILL_INDEX:
			return true
	return false

## a single 6-bit DAC triple for Screen8.setpalette
static func dac_triple(c: Color) -> PackedByteArray:
	var out := PackedByteArray([0, 0, 0])
	out[0] = clampi(int(round(c.r * 63.0)), 0, 63)
	out[1] = clampi(int(round(c.g * 63.0)), 0, 63)
	out[2] = clampi(int(round(c.b * 63.0)), 0, 63)
	return out

## a 1-pixel outline (the text at its 8 neighbours), then the fill
static func draw_outlined(scr, x: int, y: int, s: String, fill: int, outline: int) -> void:
	scr.settextcolor(outline, 0xff)
	for o in OUTLINE_OFFSETS:
		scr.printstr_at(s, x + int(o.x), y + int(o.y))
	scr.settextcolor(fill, 0xff)
	scr.printstr_at(s, x, y)
