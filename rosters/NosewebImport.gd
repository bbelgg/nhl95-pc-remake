extends RefCounted
## Import the noseweb CSV exports of the NHL 94 (Genesis) ROMs into the
## NHL95PC TEAMS/KEY/ATT/CAREER/SEASON databases.  The SM94 export supplies
## the fourteen Finnish league clubs.  The CSV files are external working
## files and are never loaded at match time.
##
## This importer only parses the noseweb CSV dialect; the retained modern club
## and national-team roster datasets are generated independently and are not
## sourced from the discarded Evo project.
##
## NHL 94 team records store 16 home and 16 away Genesis colour words.  A word
## is 0000BBB0GGG0RRR0 (red in bits 1-3, green 5-7, blue 9-11).  The noseweb
## files render the words with the linear VDP levels 0,36,73,109,146,182,219,
## 255, so the conversion back is exact: red #b6ffff -> word 0x0eea, and a PC
## palette component is level * 9 (0..63).  The source sixteen colours are
## applied to an original 64-entry shade palette and its remap table: home
## neutral mid tones follow the primary colour, chromatic accents follow the
## secondary colour, away keeps the template's dark/light shading, and the
## fixed header entries retain faces, black and white.

const RI := preload("res://rosters/RosterImport.gd")

const PALETTE_RECORD := 0x1c0
const COLOR_LEVELS := [0, 36, 73, 109, 146, 182, 219, 255]
const SOURCE_SCORE_MAX := 6
const DEST_SCORE_MAX := 15
const EMPTY := 0x64

## The nine scouting ratings at TEAMS.DB +0x2dc are addressed through the
## executable's label table.  The existing importer writes only the first nine
## bytes; for the new teams use a neutral profile with the two unused bytes
## (home/away modifiers) left at the importer's historical defaults and the
## goaltending/overall bytes filled with the same neutral value.
const NEUTRAL_FACTORS := [7, 7, 7, 3, 7, 7, 7, 7, 7, 7, 7, 7]

const SCALED_FIELDS := [
	"agl", "spd", "ofa", "dfa", "shp", "chk", "sth", "sha", "end", "rgh",
	"pas", "agr", "pkc", "str", "stl", "gvr", "gvl",
]

# ---------------------------------------------------------------------------------------------
# CSV parsing
# ---------------------------------------------------------------------------------------------

## return {team_id: {location, initials, name, home: [16 strings], away: [16], ...}}
static func parse_teams(text: String) -> Dictionary:
	var rows := RI._csv_rows(text)
	var out := {}
	if rows.is_empty():
		return out
	var header: Array = rows[0]
	for i in range(1, rows.size()):
		var f: Array = rows[i]
		var id := _int(_cell(f, header, "Team"), -1)
		if id < 0:
			continue
		var home: Array = []
		var away: Array = []
		for c in 16:
			home.append(_cell(f, header, "Home %d" % (c + 1)))
			away.append(_cell(f, header, "Away %d" % (c + 1)))
		out[id] = {
			"team": id,
			"location": _cell(f, header, "Location").strip_edges(),
			"initials": _cell(f, header, "Initials").strip_edges(),
			"name": _cell(f, header, "Name").strip_edges(),
			"stadium": _cell(f, header, "Stadium").strip_edges(),
			"home": home,
			"away": away,
		}
	return out

## return the player rows with the same field names RosterImport's builders
## expect.  With `scale_six`, the NHL 94 0..6 skill fields are expanded to the
## NHL95PC 0..15 range with round(v * 15 / 6); weight, handedness/fighting and
## goalie glove hand are raw values and are never scaled.
##
## `hand_parity` is for exports whose H/F (or GlH) field is not a small
## 0..15 value: the hand is the field's low bit (even left, odd right), so
## outliers such as 60/64/66 keep their handedness instead of all clamping to
## right.  The original integer stays in `hf_raw` for import reports.
static func parse_players(text: String, scale_six: bool,
		hand_parity := false) -> Dictionary:
	var rows := RI._csv_rows(text)
	var out: Array = []
	var errors := 0
	if rows.is_empty():
		return {"records": out, "errors": 1}
	var header: Array = rows[0]
	for i in range(1, rows.size()):
		var f: Array = rows[i]
		var team := _int(_cell(f, header, "Team"), -1)
		var name := _cell(f, header, "Name").strip_edges()
		var pos := _cell(f, header, "Position").strip_edges().to_upper()
		if team < 0 or name == "" or pos == "":
			errors += 1
			continue
		var parts := _split_name(name)
		var goalie := pos == "G"
		var hf_raw := _int(_prefix_cell(f, header, "H/F"), 0)
		var rec := {
			"goalie": goalie,
			"team": team,
			"team_name": _cell(f, header, "Team name").strip_edges(),
			"order": _int(_cell(f, header, "Order"), i),
			"first": String(parts[0]).left(16),
			"last": String(parts[1]).left(16),
			"pos": pos,
			"jno": clampi(_int(_cell(f, header, "Jersey"), 0), 0, 99),
			"wgt": clampi(_int(_cell(f, header, "Wgt"), 8), 0, 15),
			"agl": _field_score(f, header, "Agl", 7, scale_six),
			"spd": _field_score(f, header, "Spd", 7, scale_six),
			"ofa": _field_score(f, header, "OfA", 7, scale_six),
			"dfa": _field_score(f, header, "DfA", 7, scale_six),
			"shp": _field_score(f, header, "ShP", 7, scale_six),
			"chk": _field_score(f, header, "Chk", 7, scale_six),
			"sth": _field_score(f, header, "StH", 7, scale_six),
			"sha": _field_score(f, header, "ShA", 7, scale_six),
			"end": _field_score(f, header, "End", 7, scale_six),
			"rgh": _field_score(f, header, "Rgh", 7, scale_six),
			"pas": _field_score(f, header, "Pas", 7, scale_six),
			"agr": _field_score(f, header, "Agr", 7, scale_six),
			"hf": hf_raw & 1 if hand_parity else clampi(hf_raw, 0, 15),
			"hf_raw": hf_raw,
		}
		if goalie:
			rec["pkc"] = rec["shp"]
			rec["glh"] = hf_raw & 1 if hand_parity else (0 if int(rec["hf"]) == 0 else 1)
			rec["str"] = rec["end"]
			rec["stl"] = rec["rgh"]
			rec["gvr"] = rec["pas"]
			rec["gvl"] = rec["agr"]
		out.append(rec)
	return {"records": out, "errors": errors}

## return {team_id: {line_label: {G, LD, RD, LW, C, RW, EA}}}
static func parse_lines(text: String) -> Dictionary:
	var rows := RI._csv_rows(text)
	var out := {}
	if rows.is_empty():
		return out
	var header: Array = rows[0]
	for i in range(1, rows.size()):
		var f: Array = rows[i]
		var team := _int(_cell(f, header, "Team"), -1)
		var label := _cell(f, header, "Line").strip_edges().to_upper()
		if team < 0 or label == "":
			continue
		if not out.has(team):
			out[team] = {}
		(out[team] as Dictionary)[label] = {
			"G": _cell(f, header, "G").strip_edges(),
			"LD": _cell(f, header, "LD").strip_edges(),
			"RD": _cell(f, header, "RD").strip_edges(),
			"LW": _cell(f, header, "LW").strip_edges(),
			"C": _cell(f, header, "C").strip_edges(),
			"RW": _cell(f, header, "RW").strip_edges(),
			"EA": _cell(f, header, "EA").strip_edges(),
		}
	return out

static func _split_name(full: String) -> Array:
	var s := full.strip_edges()
	var at := s.rfind(" ")
	if at <= 0 or at >= s.length() - 1:
		return [s, ""]
	return [s.left(at).strip_edges(), s.substr(at + 1).strip_edges()]

static func _cell(fields: Array, header: Array, name: String) -> String:
	var at := header.find(name)
	return String(fields[at]) if at >= 0 and at < fields.size() else ""

## source headers qualify the goalie meaning in the field name, e.g.
## "ShP (G: PkC)"; find them by their leading abbreviation.
static func _prefix_cell(fields: Array, header: Array, prefix: String) -> String:
	for i in header.size():
		if String(header[i]).begins_with(prefix):
			return String(fields[i]) if i < fields.size() else ""
	return ""

static func _field_score(fields: Array, header: Array, prefix: String, fallback: int,
		scale_six: bool) -> int:
	var v := _int(_prefix_cell(fields, header, prefix), fallback)
	v = clampi(v, 0, 15)
	if not scale_six:
		return v
	var scaled := roundi(float(clampi(v, 0, SOURCE_SCORE_MAX)) * DEST_SCORE_MAX / SOURCE_SCORE_MAX)
	return clampi(scaled, 0, DEST_SCORE_MAX)

static func _int(s: String, fallback: int) -> int:
	var t := s.strip_edges()
	if t == "" or t == "--" or t.begins_with("-"):
		return fallback
	if not t.is_valid_int():
		return fallback
	return t.to_int()

# ---------------------------------------------------------------------------------------------
# database building
# ---------------------------------------------------------------------------------------------

## Build or append teams.  `team_defs` entries are
##   {slot, abbr, city, name, source_team, factors?}
## `players` is the parsed noseweb record list.  `lines` is parse_lines().
## `base` is an optional existing database dictionary; only the defined slots
## are written, so the EVO additions leave the first 28 records untouched.
static func build(team_defs: Array, players: Array, lines: Dictionary,
		base: Dictionary = {}) -> Dictionary:
	var teams := (base.get("TEAMS", PackedByteArray()) as PackedByteArray).duplicate()
	var key := (base.get("KEY", PackedByteArray()) as PackedByteArray).duplicate()
	var att := (base.get("ATT", PackedByteArray()) as PackedByteArray).duplicate()
	var career := (base.get("CAREER", PackedByteArray()) as PackedByteArray).duplicate()
	var season := (base.get("SEASON", PackedByteArray()) as PackedByteArray).duplicate()
	var by_team := {}
	for pv in players:
		var p: Dictionary = pv
		var t := int(p.get("team", -1))
		if t < 0:
			continue
		if not by_team.has(t):
			by_team[t] = []
		(by_team[t] as Array).append(p)
	var max_slot := -1
	for dv in team_defs:
		max_slot = maxi(max_slot, int((dv as Dictionary).get("slot", -1)))
	if max_slot < 0:
		return {"TEAMS": teams, "KEY": key, "ATT": att, "CAREER": career, "SEASON": season,
			"teams": teams.size() / RI.TEAM_RECORD, "players": key.size() / RI.KEY_RECORD, "errors": 0}
	var need := (max_slot + 1) * RI.TEAM_RECORD
	if teams.size() < need:
		teams.resize(need)
	for dv in team_defs:
		var d: Dictionary = dv
		var slot := int(d.get("slot", -1))
		if slot < 0:
			continue
		_build_team(teams, key, att, career, season, slot, d,
			by_team.get(int(d.get("source_team", -1)), []) as Array,
			lines.get(int(d.get("source_team", -1)), {}) as Dictionary)
	return {"TEAMS": teams, "KEY": key, "ATT": att, "CAREER": career, "SEASON": season,
		"teams": teams.size() / RI.TEAM_RECORD, "players": key.size() / RI.KEY_RECORD, "errors": 0}

static func _build_team(teams: PackedByteArray, key: PackedByteArray, att: PackedByteArray,
		career: PackedByteArray, season: PackedByteArray, slot: int, meta: Dictionary,
		source: Array, line_rows: Dictionary) -> void:
	var rec_start := slot * RI.TEAM_RECORD
	RI._put_cstr(teams, rec_start, 5, str(meta.get("abbr", "")))
	RI._put_cstr(teams, rec_start + 5, 21, str(meta.get("city", "")))
	RI._put_cstr(teams, rec_start + 0x1a, 13, str(meta.get("name", "")))
	for i in 25:
		teams.encode_s32(rec_start + 0x4c + i * 4, -1)
	for i in 3:
		teams.encode_s32(rec_start + 0xb0 + i * 4, -1)
	for i in 0x30:
		teams[rec_start + 0xbc + i] = EMPTY
	var factors: Array = meta.get("factors", NEUTRAL_FACTORS)
	for i in mini(12, factors.size()):
		teams[rec_start + 0x2dc + i] = int(factors[i])

	var sorted := source.duplicate()
	sorted.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return int(a.get("order", 0)) < int(b.get("order", 0)))
	var goalies: Array = []
	var forwards: Array = []
	var defense: Array = []
	for pv in sorted:
		var p: Dictionary = pv
		var pos := str(p.get("pos", "F")).to_upper()
		if bool(p.get("goalie", false)) or pos == "G":
			goalies.append(p)
		elif pos == "D":
			defense.append(p)
		else:
			forwards.append(p)

	var line_pos := _line_positions(line_rows)
	var names: Dictionary = {}
	var next_slot := 0
	for i in mini(14, forwards.size()):
		var p: Dictionary = forwards[i]
		var full := (str(p.get("first", "")) + " " + str(p.get("last", ""))).strip_edges()
		var pos := str(line_pos.get(full, line_pos.get(str(p.get("last", "")), "")))
		if pos != "L" and pos != "C" and pos != "R":
			pos = ["L", "C", "R"][i % 3]
		_append_player(teams, key, att, career, season, rec_start, next_slot, pos, p, false)
		_remember(names, p, next_slot)
		next_slot += 1
	for i in mini(8, defense.size()):
		var p: Dictionary = defense[i]
		_append_player(teams, key, att, career, season, rec_start, 14 + i, "D", p, false)
		_remember(names, p, 14 + i)
	for i in mini(3, goalies.size()):
		var p: Dictionary = goalies[i]
		_append_player(teams, key, att, career, season, rec_start, 25 + i, "G", p, true)
		_remember(names, p, 25 + i)

	var lt := _line_table(line_rows, names, goalies, next_slot, mini(8, defense.size()))
	for i in mini(lt.size(), 0x30):
		teams[rec_start + 0xbc + i] = int(lt[i])

static func _remember(names: Dictionary, p: Dictionary, roster: int) -> void:
	for k in ["last", "first"]:
		var nm := str(p.get(k, "")).strip_edges()
		if nm != "" and not names.has(nm):
			names[nm] = roster
	var full := (str(p.get("first", "")) + " " + str(p.get("last", ""))).strip_edges()
	if full != "" and not names.has(full):
		names[full] = roster

static func _append_player(teams: PackedByteArray, key: PackedByteArray, att: PackedByteArray,
		career: PackedByteArray, season: PackedByteArray, team_at: int, roster: int,
		pos: String, rec: Dictionary, goalie: bool) -> void:
	RI._add_player(teams, key, att, career, season, team_at, roster, pos, rec, goalie)

## first position each player appears in, read from the source line rows
static func _line_positions(line_rows: Dictionary) -> Dictionary:
	var out := {}
	var order := ["SC1", "SC2", "CHK", "NLC", "PP1", "PP2", "PK1", "PK2"]
	for label in order:
		if not line_rows.has(label):
			continue
		var row: Dictionary = line_rows[label]
		for pair in [["G", "G"], ["LD", "D"], ["RD", "D"], ["LW", "L"], ["C", "C"], ["RW", "R"]]:
			var nm := str(row.get(pair[0], "")).strip_edges()
			if nm != "" and not nm.begins_with("#") and not out.has(nm):
				out[nm] = pair[1]
	return out

static func _line_table(line_rows: Dictionary, names: Dictionary, goalies: Array,
		forwards: int, defence: int) -> PackedByteArray:
	if line_rows.is_empty():
		return RI.default_lines(forwards, defence, goalies.size(), 14)
	var forward_labels := ["SC1", "SC2", "CHK", "NLC"]
	var defense_labels := ["SC1", "SC2", "CHK"]
	var lt: Array = []
	for label in forward_labels:
		var row: Dictionary = line_rows.get(label, {})
		lt.append_array([_line_slot(row, "LW", names), _line_slot(row, "C", names),
			_line_slot(row, "RW", names)])
	for label in defense_labels:
		var row: Dictionary = line_rows.get(label, {})
		lt.append_array([_line_slot(row, "LD", names), _line_slot(row, "RD", names)])
	for label in ["PP1", "PP2"]:
		var row: Dictionary = line_rows.get(label, {})
		lt.append_array([_line_slot(row, "LW", names), _line_slot(row, "C", names),
			_line_slot(row, "RW", names), _line_slot(row, "LD", names),
			_line_slot(row, "RD", names)])
	for label in ["PK1", "PK2"]:
		var row: Dictionary = line_rows.get(label, {})
		lt.append_array([_line_slot(row, "LW", names), _line_slot(row, "C", names),
			_line_slot(row, "LD", names), _line_slot(row, "RD", names)])
	var starter := _line_goalie(line_rows.get("NLC", {}) as Dictionary, names, goalies, 0)
	var backup := _line_goalie(line_rows.get("SC1", {}) as Dictionary, names, goalies, starter)
	lt.append_array([starter, backup])
	var nlc: Dictionary = line_rows.get("NLC", {})
	var sc1: Dictionary = line_rows.get("SC1", {})
	lt.append_array([_line_slot(nlc, "EA", names), _line_slot(sc1, "EA", names)])
	for i in 8:
		lt.append(EMPTY)
	var out := PackedByteArray()
	out.resize(0x30)
	out.fill(EMPTY)
	for i in mini(lt.size(), 0x30):
		out[i] = int(lt[i])
	return out

static func _line_slot(row: Dictionary, key: String, names: Dictionary) -> int:
	if row.is_empty():
		return EMPTY
	var nm := str(row.get(key, "")).strip_edges()
	if nm == "" or nm.begins_with("#"):
		return EMPTY
	return int(names.get(nm, EMPTY))

static func _line_goalie(row: Dictionary, names: Dictionary, goalies: Array, avoid: int) -> int:
	var nm := str(row.get("G", "")).strip_edges() if not row.is_empty() else ""
	if nm != "" and not nm.begins_with("#"):
		var r := int(names.get(nm, EMPTY))
		if r >= 25 and r < 28 and r != avoid:
			return r
	for i in goalies.size():
		var r := 25 + i
		if r != avoid:
			return r
	return EMPTY

# ---------------------------------------------------------------------------------------------
# Genesis palette conversion
# ---------------------------------------------------------------------------------------------

## #rrggbb -> 0BGR Genesis word using the linear source levels
static func genesis_word(hex: String) -> int:
	var h := hex.strip_edges().trim_prefix("#")
	if h.length() != 6 or not h.is_valid_hex_number():
		return 0
	var word := 0
	for c in 3:
		var v := h.substr(c * 2, 2).hex_to_int()
		var level := 0
		for l in COLOR_LEVELS.size():
			if absi(int(COLOR_LEVELS[l]) - v) < absi(int(COLOR_LEVELS[level]) - v):
				level = l
		word |= level << (1 + 4 * c)
	return word

## the PC 0..63 components of a Genesis word
static func genesis_pc(word: int) -> Array:
	var out: Array = []
	for c in 3:
		out.append(((word >> (1 + 4 * c)) & 7) * 9)
	return out

## #rrggbb -> [r, g, b] in the PC 0..63 palette range
static func hex_pc(hex: String) -> Array:
	return genesis_pc(genesis_word(hex))

## a 0x1c0-byte palette record recoloured from an original shade palette and
## remap.  `template` is an original record (0x1c0 bytes).
static func palette_record(colors: Array, template: PackedByteArray = PackedByteArray(),
		away: bool = false) -> PackedByteArray:
	var rec := PackedByteArray()
	rec.resize(PALETTE_RECORD)
	rec.fill(0)
	var palette := _recolor_palette(colors, template, away)
	for i in mini(64, palette.size()):
		var rgb: Array = palette[i]
		rec[i * 3] = int(rgb[0])
		rec[i * 3 + 1] = int(rgb[1])
		rec[i * 3 + 2] = int(rgb[2])
	if template.size() >= PALETTE_RECORD:
		for i in 0x100:
			rec[0xc0 + i] = template[0xc0 + i]
	else:
		_fallback_remap(rec, away)
		for i in range(0x90, 0xc5):
			rec[0xc0 + i] = 0x80 + ((i - 0x90) % 16)
	return rec

const ROLE_GROUPS := {
	"helmet": [[0xbe, 0.93], [0xbf, 1.0]],
	"shoulder": [[0xa3, 1.0]],
	"shoulder_stripe": [[0xa1, 1.0]],
	"sleeve": [[0x90, 0.86], [0x91, 0.93], [0x92, 1.0], [0x93, 0.52],
		[0x94, 0.43], [0x95, 0.35], [0x99, 0.52], [0x9a, 0.43],
		[0x9b, 0.35], [0x9c, 1.0], [0x9d, 0.93], [0x9e, 0.86], [0x9f, 1.0]],
	"elbow1": [[0x96, 1.0]],
	"elbow2": [[0x97, 1.0]],
	"elbow3": [[0x98, 1.0]],
	"body": [[0xa0, 1.0], [0xa2, 0.93], [0xa4, 0.86], [0xa5, 1.0],
		[0xa6, 0.93], [0xa7, 0.86]],
	"body_lower": [[0xab, 0.52], [0xac, 0.43], [0xad, 0.35], [0xae, 1.0],
		[0xaf, 0.93]],
	"bottom1": [[0xa8, 1.0]],
	"bottom2": [[0xa9, 1.0]],
	"bottom3": [[0xaa, 1.0]],
	"pants": [[0xb0, 1.0], [0xb1, 0.35], [0xb2, 1.0], [0xb4, 0.45]],
	"pants_stripe": [[0xb3, 1.0]],
	"socks": [[0xb5, 1.0], [0xb6, 0.93], [0xb7, 0.86]],
	"sock1": [[0xb8, 1.0], [0xb9, 1.0], [0xba, 1.0]],
	"sock2": [[0xbb, 1.0], [0xbc, 1.0], [0xbd, 1.0]],
}

const EQUIPMENT_SHADES := [0.55, 0.75, 1.0, 0.65, 0.45]

static func role_record(roles: Dictionary, template: PackedByteArray) -> PackedByteArray:
	var rec := PackedByteArray()
	rec.resize(PALETTE_RECORD)
	rec.fill(0)
	var flat_pants: bool = roles.get("pants_flat", false) == true
	for role in ROLE_GROUPS:
		var rgb: Array = roles.get(role, [0, 0, 0])
		for pair in ROLE_GROUPS[role]:
			var idx := int(pair[0]) - 0x90
			var factor := 1.0 if role == "pants" and flat_pants else float(pair[1])
			var shaded := _shade(rgb, factor)
			rec[idx * 3] = int(shaded[0])
			rec[idx * 3 + 1] = int(shaded[1])
			rec[idx * 3 + 2] = int(shaded[2])
	var equipment: Array = roles.get("equipment", [0, 0, 0])
	for i in EQUIPMENT_SHADES.size():
		var shaded := _shade(equipment, float(EQUIPMENT_SHADES[i]))
		var idx := 48 + i
		rec[idx * 3] = int(shaded[0])
		rec[idx * 3 + 1] = int(shaded[1])
		rec[idx * 3 + 2] = int(shaded[2])
	for i in range(53, 64):
		if template.size() >= 0xc0:
			rec[i * 3] = template[i * 3]
			rec[i * 3 + 1] = template[i * 3 + 1]
			rec[i * 3 + 2] = template[i * 3 + 2]
	if template.size() >= PALETTE_RECORD:
		for i in 0x100:
			rec[0xc0 + i] = template[0xc0 + i]
	else:
		_fallback_remap(rec, false)
	for source in range(0x90, 0xc0):
		rec[0xc0 + source] = 0x80 + (source - 0x90)
	for group in [0xc0, 0xd0, 0xe0, 0xf0]:
		for i in EQUIPMENT_SHADES.size():
			rec[0xc0 + group + i] = 0x80 + 48 + i
	return rec

static func _shade(c: Array, factor: float) -> Array:
	return [
		clampi(int(round(float(c[0]) * factor)), 0, 63),
		clampi(int(round(float(c[1]) * factor)), 0, 63),
		clampi(int(round(float(c[2]) * factor)), 0, 63),
	]

static func _recolor_palette(colors: Array, template: PackedByteArray, away: bool) -> Array:
	var entries: Array = []
	for i in mini(16, colors.size()):
		var text := str(colors[i]).strip_edges()
		if text.is_empty():
			continue
		var rgb := hex_pc(text)
		var known := false
		for e in entries:
			if (e["rgb"] as Array) == rgb:
				known = true
				break
		if not known:
			entries.append({"idx": i, "rgb": rgb})
	var tpl: Array = []
	for i in 64:
		if template.size() >= 0xc0:
			tpl.append([int(template[i * 3]), int(template[i * 3 + 1]), int(template[i * 3 + 2])])
		else:
			tpl.append([0, 0, 0])
	if entries.is_empty():
		return tpl
	if template.size() < 0xc0:
		var repeated: Array = []
		for i in 64:
			repeated.append((entries[i % entries.size()] as Dictionary)["rgb"])
		return repeated
	var primary: Array = []
	var secondary: Array = []
	var lightest: Array = []
	for e in entries:
		var idx := int(e["idx"])
		var rgb: Array = e["rgb"]
		if _generic_source(idx, rgb):
			continue
		if lightest.is_empty() or _luma(rgb) > _luma(lightest):
			lightest = rgb
		if _chroma(rgb) < 18:
			continue
		if primary.is_empty() or _chroma(rgb) > _chroma(primary) \
				or (_chroma(rgb) == _chroma(primary) and _luma(rgb) > _luma(primary)):
			primary = rgb
	for e in entries:
		if primary.is_empty():
			break
		var idx := int(e["idx"])
		var rgb: Array = e["rgb"]
		if _generic_source(idx, rgb):
			continue
		if rgb == primary or _chroma(rgb) < 18:
			continue
		if _hue_distance(rgb, primary) <= 0.12:
			continue
		if secondary.is_empty() or _chroma(rgb) > _chroma(secondary):
			secondary = rgb
	if primary.is_empty():
		primary = lightest
	if secondary.is_empty():
		secondary = primary
	if primary.is_empty():
		return tpl
	var out: Array = []
	for color in tpl:
		var c: Array = color
		var lum := _luma(c)
		if _chroma(c) >= 12:
			var accent: Array = primary if away else secondary
			out.append(_scale_luma(accent, lum))
		elif away:
			out.append(c)
		elif lum <= 6.0 or lum >= 58.0:
			out.append(c)
		else:
			out.append(_scale_luma(primary, lum))
	return out

static func _generic_source(idx: int, c: Array) -> bool:
	if idx == 0 or idx == 6 or idx == 7 or idx == 15:
		return true
	return idx == 14 and c == [54, 36, 18]

static func _luma(c: Array) -> float:
	return float(c[0]) * 0.299 + float(c[1]) * 0.587 + float(c[2]) * 0.114

static func _chroma(c: Array) -> int:
	return maxi(int(c[0]), maxi(int(c[1]), int(c[2]))) - mini(int(c[0]), mini(int(c[1]), int(c[2])))

static func _hue(c: Array) -> float:
	var r := float(c[0]) / 63.0
	var g := float(c[1]) / 63.0
	var b := float(c[2]) / 63.0
	var hi := maxf(r, maxf(g, b))
	var lo := minf(r, minf(g, b))
	if hi <= lo:
		return 0.0
	var h := 0.0
	if hi == r:
		h = (g - b) / (hi - lo)
	elif hi == g:
		h = 2.0 + (b - r) / (hi - lo)
	else:
		h = 4.0 + (r - g) / (hi - lo)
	return fposmod(h / 6.0, 1.0)

static func _hue_distance(a: Array, b: Array) -> float:
	var d := absf(_hue(a) - _hue(b))
	return minf(d, 1.0 - d)

static func _scale_luma(c: Array, lum: float) -> Array:
	var base := _luma(c)
	if base < 1.0:
		var v := clampi(int(round(lum)), 0, 63)
		return [v, v, v]
	var f := lum / base
	return [
		clampi(int(round(float(c[0]) * f)), 0, 63),
		clampi(int(round(float(c[1]) * f)), 0, 63),
		clampi(int(round(float(c[2]) * f)), 0, 63),
	]

static func _fallback_remap(rec: PackedByteArray, away: bool) -> void:
	rec[0xc0 + 8] = 16
	rec[0xc0 + 0x52] = 99
	rec[0xc0 + 0x58] = 99
	var header := [71, 104, 72, 6, 73, 0, 6, 0, 74]
	for i in header.size():
		rec[0xc0 + 0x84 + i] = int(header[i])
	var tail_home := [
		143, 144, 128, 128, 128, 128, 0, 0, 0, 0, 0, 131, 140, 131, 142, 131,
		137, 128, 128, 128, 128, 128, 0, 0, 0, 0, 0, 131, 142, 133, 140, 131,
		135, 128, 128, 128, 128, 128, 0, 0, 0, 0, 0, 144, 131, 128, 131, 144,
		134, 132, 128, 128, 128, 128, 0, 0, 0, 0, 0]
	var tail_away := [
		142, 144, 128, 128, 128, 128, 0, 0, 0, 0, 0, 137, 141, 142, 130, 137,
		135, 128, 128, 128, 128, 128, 0, 0, 0, 0, 0, 137, 130, 142, 141, 137,
		134, 128, 128, 128, 128, 128, 0, 0, 0, 0, 0, 130, 137, 137, 137, 130,
		133, 132, 128, 128, 128, 128, 0, 0, 0, 0, 0]
	var tail: Array = tail_away if away else tail_home
	for i in mini(tail.size(), 0x3b):
		rec[0xc0 + 0xc5 + i] = int(tail[i])
