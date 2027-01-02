class_name RosterImport
extends RefCounted
## The NHL Hockey Roster Tool legacy CSV dialect, converted into the three
## roster databases the game reads (TEAMS/KEY/ATT) plus empty CAREER/SEASON
## records.  The CSV is an external working file and is never loaded at match
## time.  Supporting this dialect does not establish the provenance of the
## retained roster datasets, which are generated independently.
##
## The dialect uses the original eight-byte player records, whose rating
## nibbles are 0..15.  The CSV exporter splits each record into two CSV fields
## per byte, so the normal NHL 94 records read as 0..15 here; the older tool
## exports of stock ROMs show the same fields as 0..6 because those ROMs use
## the smaller display set.  We preserve the source nibble (clamped to
## 0..15) instead of applying a 0..6 expansion to values that are already
## expanded.
##
## Skater byte layout (Roster Tool / NHL94 ASM):
##   byte 0 jersey, byte 1 Wgt/Agl, byte 2 Spd/OfA, byte 3 DfA/ShP,
##   byte 4 ChK/H/F, byte 5 StH/ShA, byte 6 End/Rgh, byte 7 Pas/Agr.
## Goalie layout: byte 1 Wgt/Agl, byte 2 Spd/OfA, byte 3 DfA/PkC,
##   byte 4 Lv0/GlH, byte 5 Lv0/Lv0, byte 6 StR/StL, byte 7 GvR/GvL.
## The three Lv0 nibbles are labelled by the exporter as unused; some EVO
## records contain data there, but there is no reliable NHL95PC equivalent, so
## they are deliberately ignored (especially the zero-filled stock-ROM case).
##
## NHL95PC ATT.DB skater bytes are the fields shown on the player card:
##   0 hand, 1 speed, 2 agility, 3 weight, 4 shot power, 5 checking,
##   6 stick handling, 7 accuracy, 8 unused (8), 9 passing,
##   10 offensive awareness, 11 defensive awareness, 12 aggressiveness,
##   13 endurance, 14 shoot/pass bias, 15 injury proneness,
##   16..18 unused (0), 19 faceoffs.
## Goalie ATT.DB:
##   0 glove hand (0 R, 1 L), 1..4 glove/stick save sides, 5 puck control,
##   6 speed, 7 agility, 8 weight, 9 unused, 10 offensive awareness,
##   11 defensive awareness, 12..15 unused.
##
## H/F is the low nibble of skater byte 4.  Even values are left-handed and odd
## values right-handed (verified against the original ROM records: Cam Neely
## 0x49 odd/right, Ray Bourque 0x60 even/left).  The upper three bits are the
## 0..7 fighting value; NHL95PC has no separate fighting rating, so only the
## hand parity is retained.
## GlH is the goalie glove-hand bit: 0 left, 1 right in the source ROM; the
## destination uses 0 right, 1 left, so it is inverted.
##
## Weight is the high nibble of byte 1, a 0..15 body-size value, not a 0..6
## skill.  It maps directly into the destination weight byte.  Missing or
## malformed fields use a neutral value (7, weight 8, hand left) and all
## numeric fields are clamped to 0..15.

const GOALIE_HEADER := "Goalie,First,Last,Team,Pos,JNo,Wgt,Agl,Spd,OfA,DfA,PkC,Lv0,GlH,Lv0,Lv0,StR,StL,GvR,GvL"
const SKATER_HEADER := "Player,First,Last,Team,Pos,JNo,Wgt,Agl,Spd,OfA,DfA,ShP,ChK,H/F,StH,ShA,End,Rgh,Pas,Agr"

## Source team code -> destination slot, identity and appearance.  Matching
## identities keep their original slot (and therefore logo/palette); the new
## seven identities use the seven unused slots and a generic appearance.
## VAN and WSH are not present in this 28-team EVO export, so their old slots
## are available for the new identities.
const TEAM_MAP := [
	{"code": "ANA", "slot": 24, "abbr": "ANA", "city": "Anaheim Ducks", "name": "Anaheim", "logo": 24, "palette": 24},
	{"code": "BOS", "slot": 0,  "abbr": "BOS", "city": "Boston Bruins", "name": "Boston", "logo": 0, "palette": 0},
	{"code": "BUF", "slot": 1,  "abbr": "BUF", "city": "Buffalo Sabres", "name": "Buffalo", "logo": 1, "palette": 1},
	{"code": "CGY", "slot": 2,  "abbr": "CGY", "city": "Calgary Flames", "name": "Calgary", "logo": 2, "palette": 2},
	{"code": "CAR", "slot": 6,  "abbr": "CAR", "city": "Carolina Hurricanes", "name": "Carolina", "logo": -1, "palette": -1},
	{"code": "CHI", "slot": 3,  "abbr": "CHI", "city": "Chicago Blackhawks", "name": "Chicago", "logo": 3, "palette": 3},
	{"code": "COL", "slot": 16, "abbr": "COL", "city": "Colorado Avalanche", "name": "Colorado", "logo": -1, "palette": -1},
	{"code": "CBJ", "slot": 27, "abbr": "CBJ", "city": "Columbus Blue Jackets", "name": "Columbus", "logo": -1, "palette": -1},
	{"code": "DAL", "slot": 8,  "abbr": "DAL", "city": "Dallas Stars", "name": "Dallas", "logo": 8, "palette": 8},
	{"code": "DET", "slot": 4,  "abbr": "DET", "city": "Detroit Red Wings", "name": "Detroit", "logo": 4, "palette": 4},
	{"code": "EDM", "slot": 5,  "abbr": "EDM", "city": "Edmonton Oilers", "name": "Edmonton", "logo": 5, "palette": 5},
	{"code": "FLA", "slot": 25, "abbr": "FLA", "city": "Florida Panthers", "name": "Florida", "logo": 25, "palette": 25},
	{"code": "LAK", "slot": 7,  "abbr": "LA",  "city": "Los Angeles Kings", "name": "Los Angeles", "logo": 7, "palette": 7},
	{"code": "MIN", "slot": 23, "abbr": "MIN", "city": "Minnesota Wild", "name": "Minnesota", "logo": -1, "palette": -1},
	{"code": "MTL", "slot": 9,  "abbr": "MTL", "city": "Montreal Canadiens", "name": "Montreal", "logo": 9, "palette": 9},
	{"code": "NSH", "slot": 26, "abbr": "NSH", "city": "Nashville Predators", "name": "Nashville", "logo": -1, "palette": -1},
	{"code": "NJD", "slot": 10, "abbr": "NJ",  "city": "New Jersey Devils", "name": "New Jersey", "logo": 10, "palette": 10},
	{"code": "NYI", "slot": 11, "abbr": "NYI", "city": "New York Islanders", "name": "NY Islanders", "logo": 11, "palette": 11},
	{"code": "NYR", "slot": 12, "abbr": "NYR", "city": "New York Rangers", "name": "NY Rangers", "logo": 12, "palette": 12},
	{"code": "OTT", "slot": 13, "abbr": "OTT", "city": "Ottawa Senators", "name": "Ottawa", "logo": 13, "palette": 13},
	{"code": "PHI", "slot": 14, "abbr": "PHI", "city": "Philadelphia Flyers", "name": "Philadelphia", "logo": 14, "palette": 14},
	{"code": "PIT", "slot": 15, "abbr": "PIT", "city": "Pittsburgh Penguins", "name": "Pittsburgh", "logo": 15, "palette": 15},
	{"code": "SJS", "slot": 18, "abbr": "SJ",  "city": "San Jose Sharks", "name": "San Jose", "logo": 18, "palette": 18},
	{"code": "SEA", "slot": 22, "abbr": "SEA", "city": "Seattle Kraken", "name": "Seattle", "logo": -1, "palette": -1},
	{"code": "STL", "slot": 17, "abbr": "STL", "city": "St. Louis Blues", "name": "St. Louis", "logo": 17, "palette": 17},
	{"code": "TBL", "slot": 19, "abbr": "TB",  "city": "Tampa Bay Lightning", "name": "Tampa Bay", "logo": 19, "palette": 19},
	{"code": "TOR", "slot": 20, "abbr": "TOR", "city": "Toronto Maple Leafs", "name": "Toronto", "logo": 20, "palette": 20},
	{"code": "UTA", "slot": 21, "abbr": "UTA", "city": "Utah Mammoth", "name": "Utah", "logo": -1, "palette": -1},
]

const TEAM_RECORD := 0x2e8
const KEY_RECORD := 0x34
const CAREER_RECORD := 0x28
const SEASON_RECORD := 0x2f
const EMPTY := 0x64
const DEFAULT_FACTOR := [7, 7, 7, 3, 7, 7, 7, 7, 7]

# ---------------------------------------------------------------------------------------------
# CSV parsing
# ---------------------------------------------------------------------------------------------

## parse the Roster Tool CSV.  The file has the two header lines first; records
## are then 20 fields with the numeric roster index in field 0.  Rows that
## begin with an explicit "Goalie" or "Player" marker are accepted too, for
## exports written by other versions of the tool.  Returns {records, errors}.
static func parse_csv(text: String) -> Dictionary:
	var rows := _csv_rows(text)
	var records: Array = []
	var errors := 0
	if rows.is_empty():
		return {"records": records, "errors": 1}
	var headers: Array = []
	var start := 0
	for i in mini(2, rows.size()):
		# a header has the record marker followed by "First"; a marked data
		# row starts with the same marker but its next field is the name
		if (String(rows[i][0]) == "Goalie" or String(rows[i][0]) == "Player") \
				and rows[i].size() > 1 and String(rows[i][1]) == "First":
			headers.append(rows[i])
			start = i + 1
	if headers.is_empty():
		# tolerate a data-only fixture by using the canonical layouts
		headers = [_split_csv_line(GOALIE_HEADER), _split_csv_line(SKATER_HEADER)]
		start = 0
	# index the two header layouts by their leading record name
	var by_kind := {}
	for h in headers:
		by_kind[String(h[0])] = h
	var goalie_header: Array = by_kind.get("Goalie", _split_csv_line(GOALIE_HEADER))
	var skater_header: Array = by_kind.get("Player", _split_csv_line(SKATER_HEADER))
	for i in range(start, rows.size()):
		var row: Array = rows[i]
		if row.is_empty():
			continue
		var fields := row.duplicate()
		var raw_size := fields.size()
		var kind := ""
		if String(fields[0]) == "Goalie" or String(fields[0]) == "Player":
			kind = String(fields[0])
			fields.remove_at(0)
		var h: Array = goalie_header if kind == "Goalie" else skater_header
		# Two marked forms exist: marker + the 19 named fields (header slice
		# below), and marker + the numeric roster index + those fields (the
		# header's marker column is the index placeholder, so keep it).
		if kind != "" and raw_size == h.size() and not h.is_empty() and String(h[0]) == kind:
			h = h.slice(1)
		var pos := _field(fields, h, "Pos", "")
		if kind == "":
			kind = "Goalie" if pos.to_upper() == "G" else "Player"
			h = goalie_header if kind == "Goalie" else skater_header
		var rec := _record(fields, h, kind == "Goalie")
		if rec.is_empty():
			errors += 1
			continue
		if not _valid_team(String(rec["team"])):
			errors += 1
			continue
		records.append(rec)
	return {"records": records, "errors": errors}

static func _record(fields: Array, header: Array, goalie: bool) -> Dictionary:
	var first := _field(fields, header, "First", "").strip_edges()
	var last := _field(fields, header, "Last", "").strip_edges()
	var team := _field(fields, header, "Team", "").strip_edges().to_upper()
	var pos := _field(fields, header, "Pos", "").strip_edges().to_upper()
	if first == "" or last == "" or team == "" or pos == "":
		return {}
	var rec := {
		"goalie": goalie,
		"first": first.left(16),
		"last": last.left(16),
		"team": team,
		"pos": pos,
		"jno": clampi(_int_field(fields, header, "JNo", 0), 0, 99),
		"wgt": _rating(fields, header, "Wgt", 8),
		"agl": _rating(fields, header, "Agl", 7),
		"spd": _rating(fields, header, "Spd", 7),
		"ofa": _rating(fields, header, "OfA", 7),
		"dfa": _rating(fields, header, "DfA", 7),
	}
	if goalie:
		rec["pkc"] = _rating(fields, header, "PkC", 7)
		rec["glh"] = clampi(_int_field(fields, header, "GlH", 0), 0, 1)
		rec["str"] = _rating(fields, header, "StR", 7)
		rec["stl"] = _rating(fields, header, "StL", 7)
		rec["gvr"] = _rating(fields, header, "GvR", 7)
		rec["gvl"] = _rating(fields, header, "GvL", 7)
	else:
		rec["shp"] = _rating(fields, header, "ShP", 7)
		rec["chk"] = _rating(fields, header, "ChK", 7)
		rec["hf"] = clampi(_int_field(fields, header, "H/F", 0), 0, 15)
		rec["sth"] = _rating(fields, header, "StH", 7)
		rec["sha"] = _rating(fields, header, "ShA", 7)
		rec["end"] = _rating(fields, header, "End", 7)
		rec["rgh"] = _rating(fields, header, "Rgh", 7)
		rec["pas"] = _rating(fields, header, "Pas", 7)
		rec["agr"] = _rating(fields, header, "Agr", 7)
	return rec

static func _field(fields: Array, header: Array, name: String, fallback: String) -> String:
	var at := header.find(name)
	if at < 0 or at >= fields.size():
		return fallback
	return String(fields[at])

static func _int_field(fields: Array, header: Array, name: String, fallback: int) -> int:
	var s := _field(fields, header, name, "").strip_edges()
	if s == "" or s == "--":
		return fallback
	if s.begins_with("-"):
		return fallback
	if s.begins_with("0x") or s.begins_with("0X"):
		if s.substr(2).is_valid_hex_number():
			return s.substr(2).hex_to_int()
		return fallback
	if not s.is_valid_int():
		return fallback
	return s.to_int()

static func _rating(fields: Array, header: Array, name: String, fallback: int) -> int:
	return clampi(_int_field(fields, header, name, fallback), 0, 15)

static func _csv_rows(text: String) -> Array:
	var out: Array = []
	for line in text.replace("\r\n", "\n").replace("\r", "\n").split("\n"):
		if line.strip_edges() == "":
			continue
		out.append(_split_csv_line(line.trim_prefix("\ufeff")))
	return out

static func _split_csv_line(line: String, mark := ",") -> Array:
	if not "\"" in line:
		return Array(line.split(mark))
	var out: Array = []
	var cur := ""
	var quoted := false
	var i := 0
	while i < line.length():
		var c := line[i]
		if quoted:
			if c == '"':
				if i + 1 < line.length() and line[i + 1] == '"':
					cur += '"'
					i += 1
				else:
					quoted = false
			else:
				cur += c
		else:
			if c == mark:
				out.append(cur)
				cur = ""
			elif c == '"':
				quoted = true
			else:
				cur += c
		i += 1
	out.append(cur)
	return out

static func _valid_team(code: String) -> bool:
	if code.length() != 3:
		return false
	for c in code:
		if c < "A" or c > "Z":
			return false
	return true

# ---------------------------------------------------------------------------------------------
# attribute mapping
# ---------------------------------------------------------------------------------------------

## source hand bit -> destination left_handed (0 right, 1 left)
static func hand_left(hf: int) -> int:
	return 1 if (clampi(hf, 0, 15) & 1) == 0 else 0

## source fighting value (0..7) from the H/F field
static func fighting(hf: int) -> int:
	return clampi(hf, 0, 15) >> 1

## source goalie glove hand -> destination (0 right, 1 left)
static func goalie_glove_left(glh: int) -> int:
	return 0 if clampi(glh, 0, 1) != 0 else 1

static func skater_ratings(rec: Dictionary) -> PackedByteArray:
	var g := PackedByteArray()
	g.resize(0x14)
	g.fill(0)
	g[0] = hand_left(int(rec.get("hf", 0)))
	g[1] = int(rec.get("spd", 7))
	g[2] = int(rec.get("agl", 7))
	g[3] = int(rec.get("wgt", 8))
	g[4] = int(rec.get("shp", 7))
	g[5] = int(rec.get("chk", 7))
	g[6] = int(rec.get("sth", 7))
	g[7] = int(rec.get("sha", 7))
	g[8] = 8
	g[9] = int(rec.get("pas", 7))
	g[10] = int(rec.get("ofa", 7))
	g[11] = int(rec.get("dfa", 7))
	g[12] = int(rec.get("agr", 7))
	g[13] = int(rec.get("end", 7))
	g[14] = int(rec.get("rgh", 7))
	g[15] = 7             # no injury-proneness field in the source: neutral
	g[19] = 8             # no faceoff field in the source: neutral
	return g

static func goalie_ratings(rec: Dictionary) -> PackedByteArray:
	var g := PackedByteArray()
	g.resize(0x10)
	g.fill(0)
	g[0] = goalie_glove_left(int(rec.get("glh", 0)))
	g[1] = int(rec.get("gvl", 7))   # glove left
	g[2] = int(rec.get("gvr", 7))   # glove right
	g[3] = int(rec.get("stl", 7))   # stick left
	g[4] = int(rec.get("str", 7))   # stick right
	g[5] = int(rec.get("pkc", 7))
	g[6] = int(rec.get("spd", 7))
	g[7] = int(rec.get("agl", 7))
	g[8] = int(rec.get("wgt", 8))
	g[10] = int(rec.get("ofa", 7))
	g[11] = int(rec.get("dfa", 7))
	return g

# ---------------------------------------------------------------------------------------------
# database building
# ---------------------------------------------------------------------------------------------

## build TEAMS/KEY/ATT/CAREER/SEASON from parsed records.  `base_teams` is the
## installation's TEAMS.DB (used only to retain a matching team's hidden
## ratings/factors); it may be empty for tests.
static func build_databases(records: Array, base_teams: PackedByteArray = PackedByteArray()) -> Dictionary:
	var by_team := {}
	for r in records:
		var code := String((r as Dictionary).get("team", ""))
		if not by_team.has(code):
			by_team[code] = []
		(by_team[code] as Array).append(r)
	var teams := PackedByteArray()
	teams.resize(28 * TEAM_RECORD)
	var key := PackedByteArray()
	var att := PackedByteArray()
	var career := PackedByteArray()
	var season := PackedByteArray()
	for meta_v in TEAM_MAP:
		var meta: Dictionary = meta_v
		var slot := int(meta["slot"])
		var rec_start := slot * TEAM_RECORD
		if int(meta["logo"]) >= 0 and base_teams.size() >= (slot + 1) * TEAM_RECORD:
			for i in TEAM_RECORD:
				teams[rec_start + i] = base_teams[rec_start + i]
		# identity (the record was zeroed above for a truly new slot)
		_put_cstr(teams, rec_start, 5, str(meta["abbr"]))
		_put_cstr(teams, rec_start + 5, 21, str(meta["city"]))
		_put_cstr(teams, rec_start + 0x1a, 13, str(meta["name"]))
		# clear all roster keys and the line table before filling them
		for i in 25:
			teams.encode_s32(rec_start + 0x4c + i * 4, -1)
		for i in 3:
			teams.encode_s32(rec_start + 0xb0 + i * 4, -1)
		for i in 0x30:
			teams[rec_start + 0xbc + i] = EMPTY
		var source: Array = by_team.get(str(meta["code"]), [])
		var goalies: Array = []
		var forwards: Array = []
		var defense: Array = []
		for pv in source:
			var p: Dictionary = pv
			if bool(p.get("goalie", false)):
				goalies.append(p)
			elif String(p.get("pos", "F")) == "D":
				defense.append(p)
			else:
				forwards.append(p)
		var skaters: Array = []
		for i in 14:
			if i < forwards.size():
				skaters.append({"rec": forwards[i], "pos": ["L", "C", "R"][i % 3]})
		for i in 8:
			if i < defense.size():
				skaters.append({"rec": defense[i], "pos": "D"})
		# the export has 14 forwards and 8 defencemen; keep the source order
		var next_slot := 0
		for item_v in skaters:
			var item: Dictionary = item_v
			if next_slot >= 25:
				break
			_add_player(teams, key, att, career, season, rec_start, next_slot,
				str(item["pos"]), item["rec"] as Dictionary, false)
			next_slot += 1
		for i in mini(3, goalies.size()):
			_add_player(teams, key, att, career, season, rec_start, 25 + i, "G", goalies[i] as Dictionary, true)
		var lt := default_lines(mini(forwards.size(), 14), mini(defense.size(), 8), goalies.size(), mini(forwards.size(), 14))
		for i in lt.size():
			teams[rec_start + 0xbc + i] = lt[i]
		# team ratings/factors: matching teams keep the original nine bytes,
		# generic teams get a neutral profile
		if int(meta["logo"]) >= 0 and base_teams.size() >= rec_start + 0x2e5:
			for i in 9:
				teams[rec_start + 0x2dc + i] = base_teams[rec_start + 0x2dc + i]
		else:
			for i in 9:
				teams[rec_start + 0x2dc + i] = int(DEFAULT_FACTOR[i])
	return {"TEAMS": teams, "KEY": key, "ATT": att, "CAREER": career, "SEASON": season}

## a line table (0x30 bytes) for a team without lines of its own: the forwards from roster place 0 on and
## the defencemen from `defence_at` on, in their order: 4 forward lines, 3 defence pairs, 2 power plays,
## 2 penalty killings, 2 goalies, 2 extra attackers and the scratches (left open). Fewer than 12 and 6
## men begin again from the first; fewer than a line or a pair leave the places open.
static func default_lines(forwards: int, defence: int, goalies: int, defence_at: int) -> PackedByteArray:
	var f := func(i: int) -> int: return i % forwards if forwards >= 3 or i < forwards else EMPTY
	var d := func(i: int) -> int: return defence_at + i % defence if defence >= 2 or i < defence else EMPTY
	var lt := range(12).map(f) + range(6).map(d)
	lt += [0, 1, 2].map(f) + [0, 1].map(d) + [3, 4, 5].map(f) + [2, 3].map(d)
	lt += [6, 7].map(f) + [4, 5].map(d) + [8, 9].map(f) + [6, 7].map(d)
	lt += [25 if goalies > 0 else EMPTY, 26 if goalies > 1 else EMPTY] + [10, 11].map(f)
	lt.resize(0x30)
	return PackedByteArray(lt.map(func(r): return EMPTY if r == null else r))

static func _add_player(teams: PackedByteArray, key: PackedByteArray, att: PackedByteArray,
		career: PackedByteArray, season: PackedByteArray, team_at: int, roster: int,
		pos: String, rec: Dictionary, goalie: bool) -> void:
	var key_at := key.size()
	key.resize(key_at + KEY_RECORD)
	for i in KEY_RECORD:
		key[key_at + i] = 0
	key[key_at + 1] = clampi(int(rec.get("jno", 0)), 0, 99)
	key[key_at + 2] = pos.to_ascii_buffer()[0]
	_put_cstr(key, key_at + 3, 16, str(rec.get("first", "")))
	_put_cstr(key, key_at + 0x13, 16, str(rec.get("last", "")))
	var att_at := att.size()
	var rating := goalie_ratings(rec) if goalie else skater_ratings(rec)
	att.append_array(rating)
	key.encode_s32(key_at + 0x24, att_at)
	var car_at := career.size()
	career.resize(car_at + CAREER_RECORD)
	key.encode_s32(key_at + 0x28, car_at)
	var sea_at := season.size()
	season.resize(sea_at + SEASON_RECORD)
	key.encode_s32(key_at + 0x2c, sea_at)
	var field := 0xb0 + (roster - 25) * 4 if goalie else 0x4c + roster * 4
	teams.encode_s32(team_at + field, key_at)

## The engine's KEY/TEAMS strings are single-byte and Database.cstring reads
## them as Latin-1.  Encode code points 0..255 directly so Finnish/Swedish
## names (ä/ö/å/é) survive; fold the remaining common European letters to a
## plain ASCII letter instead of dropping them with to_ascii_buffer().
const LATIN1_FOLD := {
	0x0104: 0x41, 0x0105: 0x61, 0x0106: 0x43, 0x0107: 0x63, 0x010c: 0x43,
	0x010d: 0x63, 0x0118: 0x45, 0x0119: 0x65, 0x011a: 0x45, 0x011b: 0x65,
	0x0139: 0x4c, 0x013a: 0x6c, 0x013d: 0x4c, 0x013e: 0x6c, 0x0141: 0x4c,
	0x0142: 0x6c, 0x0143: 0x4e, 0x0144: 0x6e, 0x0147: 0x4e, 0x0148: 0x6e,
	0x0150: 0x4f, 0x0151: 0x6f, 0x0154: 0x52, 0x0155: 0x72, 0x0158: 0x52,
	0x0159: 0x72, 0x015a: 0x53, 0x015b: 0x73, 0x015e: 0x53, 0x015f: 0x73,
	0x0160: 0x53, 0x0161: 0x73, 0x0164: 0x54, 0x0165: 0x74, 0x016e: 0x55,
	0x016f: 0x75, 0x0170: 0x55, 0x0171: 0x75, 0x0179: 0x5a, 0x017a: 0x7a,
	0x017b: 0x5a, 0x017c: 0x7a, 0x017d: 0x5a, 0x017e: 0x7a, 0x0218: 0x53,
	0x0219: 0x73, 0x021a: 0x54, 0x021b: 0x74, 0x2018: 0x27, 0x2019: 0x27,
	0x201c: 0x22, 0x201d: 0x22, 0x2013: 0x2d, 0x2014: 0x2d,
}

static func _latin1_byte(cp: int) -> int:
	if cp >= 0 and cp <= 0xff:
		return cp
	return int(LATIN1_FOLD.get(cp, 0x3f))

static func _put_cstr(b: PackedByteArray, at: int, size: int, s: String) -> void:
	for i in size:
		b[at + i] = 0
	var n := mini(size, s.length())
	for i in n:
		b[at + i] = _latin1_byte(s.unicode_at(i))

## convert a complete CSV document.  Returns the same dictionary as
## build_databases plus the parse error count and record count.
static func convert(text: String, base_teams: PackedByteArray = PackedByteArray()) -> Dictionary:
	var parsed := parse_csv(text)
	var out := build_databases(parsed["records"], base_teams)
	out["records"] = (parsed["records"] as Array).size()
	out["errors"] = int(parsed["errors"])
	out["teams"] = 28
	return out
