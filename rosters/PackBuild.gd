class_name PackBuild
extends RefCounted
## Makes the five databases and the classic colours of a roster pack of `format` 2 from its readable files:
## teams.json, players.csv and maybe lines.csv (docs/PACKS.md#format-2). The rules are in data/pack-rules.json.
## It runs each time the pack is read, and only whole numbers go into the databases, so that every computer
## makes the same ones: online play compares them.

const RULES := "res://data/pack-rules.json"
const FILES := ["teams.json", "players.csv", "lines.csv"]
const MOST_TEXT := 4 << 20         # bytes of one of the files
const MOST_MISTAKES := 50          # then it stops looking
const MOST_COLUMNS := 500
const RI := preload("res://rosters/RosterImport.gd")
const GOALIE_RECORD := 0x36        # of CAREER.DB and SEASON.DB (RosterSets.space_goalies)
const PALETTE_RECORD := 0x1c0
const OPEN := 100                  # an empty place of the line table
## What the ratings of the player card are without a field of their own
const SKATER_REST := {8: 8, 16: 8, 17: 8, 18: 8}
const GOALIE_REST := {9: 8, 12: 8, 13: 12, 14: 12, 15: 12}
## The bytes that count for how good a man is, when the game makes the lines
const WORTH := {"F": [1, 2, 4, 6, 7, 9, 10, 11], "D": [1, 2, 4, 5, 6, 9, 10, 11], "G": [1, 2, 3, 4, 7, 10, 11]}
## Which of the 48 jersey colours of a palette record (from 0x90) is what: [entry, brightness in hundredths]
const CLOTH := {
	"helmet": [[0xbe, 93], [0xbf, 100]], "shoulders": [[0xa1, 93], [0xa3, 100]],
	"stripe": [[0x96, 100], [0x98, 100], [0xa8, 100], [0xaa, 100], [0xb3, 100], [0xb8, 100], [0xb9, 100], [0xba, 100]],
	"sleeves": [[0x90, 86], [0x91, 93], [0x92, 100], [0x93, 52], [0x94, 43], [0x95, 35], [0x99, 52], [0x9a, 43], [0x9b, 35],
		[0x9c, 100], [0x9d, 93], [0x9e, 86], [0x9f, 100]],
	"stripe2": [[0x97, 100], [0xa9, 100], [0xbb, 100], [0xbc, 100], [0xbd, 100]],
	"body": [[0xa0, 100], [0xa2, 93], [0xa4, 86], [0xa5, 100], [0xa6, 93], [0xa7, 86], [0xab, 52], [0xac, 43], [0xad, 35],
		[0xae, 100], [0xaf, 93]],
	"pants": [[0xb0, 100], [0xb1, 35], [0xb2, 100], [0xb4, 45]], "socks": [[0xb5, 100], [0xb6, 93], [0xb7, 86]],
}
const CHEST := [93, 100, 100, 100, 93]         # where the original has a club's crest: plain cloth

static var _rules := {}

var mistakes := PackedStringArray() # what keeps the pack from being used, in plain words
var warnings := PackedStringArray() # what works, but may not be meant
var data := {}                      # as RosterPacks.Pack.data
var teams := []                     # as RosterPacks.Pack.teams
var kits := {}                      # as RosterPacks.Pack.kits
var _dir := ""
var _clubs := []                    # {code, skaters, goalies, lines: {unit: [place in the roster]}, and what goes into TEAMS.DB}
var _span := [25, 100, 5]           # of a rating: from, to, in steps of
var _counts := {}                   # is it a goalie's -> the names of the statistics
var _templates := []                # an original palette record for home and away

static func rules() -> Dictionary:
	if _rules.is_empty():
		_rules = JSON.parse_string(FileAccess.get_file_as_string(RULES))
	return _rules

## Look at `mistakes` first: without any the pack can be used.
static func make(dir: String) -> PackBuild:
	var out := PackBuild.new()
	out._dir = dir
	out._read_teams()
	if out.mistakes.is_empty():
		out._read_players()
	if out.mistakes.is_empty():
		out._read_lines()
	if out.mistakes.is_empty():
		out._write()
	return out

## All mistakes as one line for the menu
func wrong() -> String:
	if mistakes.is_empty():
		return ""
	return mistakes[0] + ("" if mistakes.size() == 1 else " (and %d more)" % (mistakes.size() - 1))

func _no(text: String) -> void:
	if mistakes.size() < MOST_MISTAKES:
		mistakes.append(text)

static func whole(v) -> bool:
	return (v is int or v is float) and absf(float(v)) < 1e9 and float(v) == floorf(float(v))

# ---------------------------------------------------------------------------------------------
# the files
# ---------------------------------------------------------------------------------------------

## The text of a file. Spreadsheets also write the older Western European letters in place of UTF-8.
func _text(name: String) -> String:
	if FileAccess.get_size(_dir + name) > MOST_TEXT:
		_no(name + " is too large")
		return ""
	var bytes := FileAccess.get_file_as_bytes(_dir + name)
	var text := bytes.get_string_from_ascii()
	if text.length() == bytes.size() and text.to_utf8_buffer().size() == bytes.size():
		return text                # no letter beyond ASCII: the same both ways
	return (bytes.get_string_from_utf8() if _is_utf8(bytes) else text).trim_prefix("\ufeff")

static func _is_utf8(bytes: PackedByteArray) -> bool:
	var more := 0
	for b in bytes:
		if b < 0x80 and more == 0:
			continue
		if more > 0:
			if b & 0xc0 != 0x80:
				return false
			more -= 1
		elif b & 0xe0 == 0xc0:
			more = 1
		elif b & 0xf0 == 0xe0:
			more = 2
		elif b & 0xf8 == 0xf0:
			more = 3
		else:
			return false
	return more == 0

## [[row number as a spreadsheet shows it, {column: text}]]. `wide`: the columns that take all cells from there on
func _table(name: String, needed: Array, wide := []) -> Array:
	var lines := _text(name).replace("\r\n", "\n").replace("\r", "\n").split("\n")
	var columns := []
	var from := {}                 # of `wide`: its column
	var cut := ","
	var out := []
	for i in lines.size():
		if lines[i].strip_edges().trim_prefix(cut).strip_edges() == "" or lines[i].begins_with("#"):
			continue
		if columns.is_empty():
			for mark in [";", "\t"]:
				cut = mark if lines[i].count(mark) > lines[i].count(cut) else cut
			columns = RI._split_csv_line(lines[i], cut).map(func(c: String) -> String:
				return c.strip_edges().to_lower().replace(" ", "_").replace("-", "_"))
			if columns.size() > MOST_COLUMNS:
				_no("%s has more than %d columns" % [name, MOST_COLUMNS])
				return []
			for c: String in needed:
				if not c in columns:
					_no("%s has no column \"%s\"" % [name, c])
			if not mistakes.is_empty():
				return []
			for c: String in wide:
				from[c] = columns.find(c)
			continue
		var cells := RI._split_csv_line(lines[i], cut)
		var row := {}              # the cells with something in them
		for c in mini(columns.size(), cells.size()):
			var text: String = cells[c].strip_edges()
			if text != "" and not row.has(columns[c]):
				row[columns[c]] = text
		if row.is_empty():
			continue
		for c: String in wide:
			row[c] = cells.slice(from[c]).map(func(text: String) -> String: return text.strip_edges())
		out.append([i + 1, row])
	if columns.is_empty():
		_no(name + " is empty")
	return out

## A text that the game's fonts and files can take, "" with a mistake otherwise
func _words(v, most: int, where: String) -> String:
	if not v is String or v.strip_edges() == "":
		_no(where + " is missing")
		return ""
	var s: String = v.strip_edges()
	if s.length() > most:
		_no("%s is longer than %d letters: %s" % [where, most, s.left(40)])
		return ""
	for i in s.length():
		var c := s.unicode_at(i)
		if c < 0x20 or c in range(0x7f, 0xa0) or (RI._latin1_byte(c) == 0x3f and c != 0x3f):
			_no("%s has a letter that the game cannot show: %s" % [where, s.strip_escapes()])
			return ""
	return s

func _number(text: String, least: int, most: int, where: String, what: String) -> int:
	if not text.is_valid_int() or text.length() > 9 or text.to_int() < least or text.to_int() > most:
		_no("%s%s must be %d-%d" % [where, what, least, most])
		return least
	return text.to_int()

# ---------------------------------------------------------------------------------------------
# the teams
# ---------------------------------------------------------------------------------------------

func _read_teams() -> void:
	var r := rules()
	if not FileAccess.file_exists(_dir + "teams.json"):
		return _no("teams.json is missing")
	var json := JSON.new()
	if json.parse(_text("teams.json")) != OK:
		return _no("teams.json row %d: %s" % [json.get_error_line() + 1, json.get_error_message()])
	var rows = json.data.get("teams") if json.data is Dictionary else json.data
	if not rows is Array:
		return _no("teams.json has no list of teams")
	if rows.size() < r.limits.teams[0] or rows.size() > r.limits.teams[1]:
		return _no("teams.json has %d teams. A pack has %d-%d" % [rows.size(), r.limits.teams[0], r.limits.teams[1]])
	var codes := []
	for i in rows.size():
		var row = rows[i]
		var code = row.get("code") if row is Dictionary else null
		if not code is String or not is_code(code):
			_no("teams.json team %d: the code must be 1-%d capital letters or digits" % [i + 1, r.limits.code])
			continue
		if code in codes:
			_no("teams.json: two teams have the code %s" % code)
			continue
		codes.append(code)
		_read_team(row, code)

static func is_code(code: String) -> bool:
	return code.length() >= 1 and code.length() <= int(rules().limits.code) and code == code.to_upper() \
		and Array(code.split("")).all(func(c: String) -> bool: return c in "ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789")

func _read_team(row: Dictionary, code: String) -> void:
	var r := rules()
	var where := "teams.json %s: " % code
	var club := {"code": code, "skaters": [], "goalies": [], "lines": {}, "name": _words(row.get("name"), r.limits.team_name, where + "name"), "factors": []}
	club["short"] = _words(row["short"], r.limits.team_short, where + "short") if row.has("short") else club.name.left(r.limits.team_short).strip_edges()
	club["division"] = maxi(0, r.divisions.find(row.get("division")))
	var given = row.get("ratings", {})
	for key: String in r.team_ratings:
		var v = given.get(key, r.team_ratings[key]) if given is Dictionary else null
		if not whole(v) or v < 0 or v > 15:
			_no("%sthe rating %s must be 0-15" % [where, key])
			v = 0
		club.factors.append(int(v))
	var original := -1
	if row.has("original"):
		original = r.originals.find(row.original)
		if original < 0:
			_no("%s%s is no club of the original game" % [where, str(row.original).left(20)])
	teams.append({"code": code, "original": original, "swap": original >= 0 and RosterPacks.is_true(row.get("swap"))})
	var jerseys := {}
	for jersey in row.get("jerseys") if row.get("jerseys") is Array else []:
		if jersey is Dictionary and jersey.get("id") in r.jerseys:       # others are for a newer game
			jerseys[jersey.id] = jersey
	club["classic"] = []
	if not jerseys.is_empty() or original < 0:
		_read_kit(row, jerseys, club, where)
	_clubs.append(club)

## Every color has a default, so that a team needs no more than its body colors.
func _read_kit(row: Dictionary, jerseys: Dictionary, club: Dictionary, where: String) -> void:
	var r := rules()
	var kit := {"stripe": _pattern(row.get("pattern"), r.patterns + r.club_patterns, where + "pattern"),
		"pads": _pattern(row.get("pads"), r.pads, where + "pads"), "leather": _color(row.get("leather", r.leather), where + "leather")}
	if row.has("gloves"):
		kit["gloves"] = _color(row.gloves, where + "gloves")
	for side: String in r.jerseys:
		var j: Dictionary = jerseys.get(side, {})
		var at := "%s%s jersey, " % [where, side]
		var body := _color(j.get("body", "white" if side == "home" else "navy"), at + "body")
		var stripe := _color(j.get("stripe", "navy" if side == "home" else "white"), at + "stripe")
		var rest := {"shoulders": body, "sleeves": body, "stripe2": stripe, "helmet": body, "pants": r.colors.black, "socks": body}
		var colors := {"body": body, "stripe": stripe}
		for part: String in rest:
			colors[part] = _color(j.get(part, rest[part]), at + part)
		kit["home" if side == "home" else "road"] = r.jersey.map(func(part: String) -> String: return colors[part])
		var own := PackedByteArray()
		if j.has("classic"):
			own = Marshalls.base64_to_raw(j.classic) if j.classic is String and j.classic.length() == 600 else own
			if own.size() != PALETTE_RECORD:
				_no(at + "classic: no colors of the classic graphics")
		club.classic.append(own if own.size() == PALETTE_RECORD else colors)
	if not jerseys.is_empty():
		kits[club.code] = kit

func _pattern(v, known: Array, where: String) -> String:
	if v is String and v.to_lower() in known:
		return v.to_upper()
	if v != null:
		warnings.append("%s: %s is not known here. It is drawn as %s" % [where, str(v).left(20), known[0]])
	return known[0].to_upper()

func _color(v, where: String) -> String:
	var s := str(v).to_lower().trim_prefix("#") if v is String else ""
	s = rules().colors.get(s, s)
	if s.length() == 6 and s.is_valid_hex_number():
		return s
	_no("%s: %s is no color. Six hex digits such as 1b3a7a, or %s" % [where, str(v).left(20), ", ".join(rules().colors.keys())])
	return "ffffff"

# ---------------------------------------------------------------------------------------------
# the players
# ---------------------------------------------------------------------------------------------

func _read_players() -> void:
	var r := rules()
	if not FileAccess.file_exists(_dir + "players.csv"):
		return _no("players.csv is missing")
	var clubs := {}
	for club: Dictionary in _clubs:
		clubs[club.code] = club
	var ways := {true: _ways("goalie"), false: _ways("skater")}
	_span = [int(r.rating.least), int(r.rating.most), int(r.rating.step)]
	for kind: String in ["goalie", "skater"]:
		_counts[kind == "goalie"] = r.statistics[kind] + r.statistics[kind].map(func(name: String) -> String: return r.statistics.playoffs + name)
	for row: Array in _table("players.csv", r.needed):
		if mistakes.size() >= MOST_MISTAKES:
			return
		var cells: Dictionary = row[1]
		var where := "players.csv row %d: " % row[0]
		var club = clubs.get(cells.get("team", "").to_upper())
		if club == null:
			_no("%sno team %s in teams.json" % [where, cells.get("team", "").left(20)])
			continue
		var pos: String = r.positions.get(cells.get("position", "").to_upper(), "")
		if pos == "":
			_no("%sposition must be C, L, R, D or G" % where)
			continue
		var man := {"row": row[0], "pos": pos, "first": _words(cells.get("first"), r.limits.name, where + "first"),
			"last": _words(cells.get("last"), r.limits.name, where + "last"),
			"number": _number(cells.get("number", ""), r.limits.number[0], r.limits.number[1], where, "number")}
		_rate(man, cells, ways[pos == "G"], where)
		(club.goalies if pos == "G" else club.skaters).append(man)
	for club: Dictionary in _clubs:
		var forwards: Array = club.skaters.filter(func(m: Dictionary) -> bool: return m.pos != "D")
		var defenders: Array = club.skaters.filter(func(m: Dictionary) -> bool: return m.pos == "D")
		for group in [["skaters", club.skaters.size()], ["goalies", club.goalies.size()]]:
			var span: Array = r.limits[group[0]]
			if group[1] < span[0] or group[1] > span[1]:
				_no("players.csv: %s has %d %s. A team has %d-%d" % [club.code, group[1], group[0], span[0], span[1]])
		if forwards.size() < r.limits.forwards or defenders.size() < r.limits.defenders:
			_no("players.csv: %s has %d forwards and %d defenders. It needs %d and %d" % [club.code, forwards.size(), defenders.size(),
				r.limits.forwards, r.limits.defenders])
		elif forwards.size() < 12:
			warnings.append("players.csv: %s has %d forwards for 12 places, so some play in two lines" % [club.code, forwards.size()])
		var seen := {}
		for m: Dictionary in club.skaters + club.goalies:
			if seen.has(m.number):
				warnings.append("players.csv: number %d of %s is worn by %s and %s" % [m.number, club.code, seen[m.number], m.last])
			seen[m.number] = m.last

## The ratings of a skater or a goalie as [[column, byte, default, is it meant by "overall"]]
static func _ways(kind: String) -> Array:
	var out := []
	for name: String in rules().ratings:
		var way: Dictionary = rules().ratings[name]
		if way.has(kind):
			out.append([name, int(way[kind]), int(way.default), way.get("core") == true])
	return out

func _rate(man: Dictionary, cells: Dictionary, ways: Array, where: String) -> void:
	var r := rules()
	var goalie: bool = man.pos == "G"
	var bytes := PackedByteArray()
	bytes.resize(0x10 if goalie else 0x14)
	var rest := GOALIE_REST if goalie else SKATER_REST
	for b: int in rest:
		bytes[b] = rest[b]
	var hand: String = cells.get("hand", "").to_upper().left(1)
	if not hand in ["", "L", "R"]:
		_no(where + "hand must be L or R")
	bytes[0] = int(hand != "R")
	var overall := _rating(cells, "overall", -1, where)
	for way: Array in ways:
		bytes[way[1]] = _rating(cells, way[0], overall if way[3] and overall >= 0 else way[2], where) / 5 - 5
	man["ratings"] = bytes
	var most := int(r.limits.statistic)
	for name: String in _counts[goalie]:
		man[name] = _number(cells[name], -most if name.ends_with("plus_minus") else 0, most, where, name) if cells.has(name) else 0

func _rating(cells: Dictionary, name: String, otherwise: int, where: String) -> int:
	if not cells.has(name):
		return otherwise
	var text: String = cells[name]
	var card := text.to_int()
	if not text.is_valid_int() or text.length() > 4 or card < _span[0] or card > _span[1] or card % _span[2] != 0:
		_no("%s%s must be %d-%d in steps of %d" % [where, name, _span[0], _span[1], _span[2]])
		return _span[0]
	return card

# ---------------------------------------------------------------------------------------------
# the lines
# ---------------------------------------------------------------------------------------------

## Each row: a team, a unit, and its men by number or name. Units that are not there are made by the game.
func _read_lines() -> void:
	var r := rules()
	for club: Dictionary in _clubs if FileAccess.file_exists(_dir + "lines.csv") else []:
		club.lines = {}
	for row: Array in _table("lines.csv", ["team", "unit", "players"], ["players"]) if FileAccess.file_exists(_dir + "lines.csv") else []:
		var where := "lines.csv row %d: " % row[0]
		var club = null
		for c: Dictionary in _clubs:
			club = c if c.code == row[1].get("team", "").to_upper() else club
		var unit: String = row[1].get("unit", "").to_lower().replace(" ", "")
		if club == null or not r.lines.has(unit):
			_no(where + ("no team %s in teams.json" % row[1].get("team", "").left(20) if club == null else "a unit is one of " + ", ".join(r.lines.keys())))
			continue
		if club.lines.has(unit):
			_no("%s%s of %s is there twice" % [where, unit, club.code])
			continue
		var men: Array = row[1].players
		while not men.is_empty() and men[-1] == "":
			men.pop_back()
		var many := int(r.lines[unit][1])
		if men.size() != many and not (unit == "goalies" and men.size() == 1):
			_no("%s%s has %d men, not %d" % [where, unit, men.size(), many])
			continue
		var places := []
		for called: String in men:
			var place := _find(club, called, unit == "goalies")
			if place < 0:
				_no("%s%s %s %s" % [where, called.left(40), "is more than one man of" if place == -2 else "is no goalie of" if unit == "goalies" else "is no skater of", club.code])
			elif place in places and unit != "attackers":
				_no("%s%s is there twice" % [where, called.left(40)])
			places.append(place)
		club.lines[unit] = places
	for club: Dictionary in _clubs if mistakes.is_empty() else []:
		_line_up(club)

## A man's place in the roster by his number, his last name or his whole name. -1: none, -2: more than one
func _find(club: Dictionary, called: String, goalie: bool) -> int:
	var men: Array = club.goalies if goalie else club.skaters
	var found := []
	for i in men.size():
		var m: Dictionary = men[i]
		if called == str(m.number) or called.to_lower() in [m.last.to_lower(), (m.first + " " + m.last).to_lower(), ("%d %s" % [m.number, m.last]).to_lower()]:
			found.append(i + (25 if goalie else 0))
	return found[0] if found.size() == 1 else -1 if found.is_empty() else -2

## Fills the units that nobody told, with the men who are in none of those that somebody did. All scores are whole numbers, and equal men keep their order.
func _line_up(club: Dictionary) -> void:
	var men: Array = club.skaters
	var told: Dictionary = club.lines
	var worth := men.map(_worth)
	var points := men.map(func(m: Dictionary) -> int: return 1000 * (m.goals + m.assists) + m.ratings[10] + m.ratings[7])
	var best := func(pool: Array, score: Array) -> Array:
		var out := pool.duplicate()
		out.sort_custom(func(a: int, b: int) -> bool: return score[a] > score[b] or (score[a] == score[b] and a < b))
		return out
	var forwards: Array = best.call(range(men.size()).filter(func(i: int) -> bool: return men[i].pos != "D"), worth)
	var defenders: Array = best.call(range(men.size()).filter(func(i: int) -> bool: return men[i].pos == "D"), worth)
	var placed := {}
	for unit: String in told:
		for i: int in told[unit] if unit.begins_with("line") or unit.begins_with("pair") else []:
			placed[i] = true
	# those who have no place yet, and after them the others for a team that lacks men
	var free := func(pool: Array) -> Array: return pool.filter(func(i: int) -> bool: return not placed.has(i))
	var busy := func(pool: Array) -> Array: return pool.filter(func(i: int) -> bool: return placed.has(i))
	var open := range(1, 5).filter(func(k: int) -> bool: return not told.has("line%d" % k)).size()
	var made: Array = _forward_lines(men, free.call(forwards), busy.call(forwards), worth, best, open)
	var lines := []
	for k in 4:
		lines.append(told["line%d" % (k + 1)] if told.has("line%d" % (k + 1)) else made.pop_front())
	var pairs := []
	var backs: Array = free.call(defenders) + busy.call(defenders)
	for k in 3:
		pairs.append(told["pair%d" % (k + 1)] if told.has("pair%d" % (k + 1)) else _pair(men, [backs.pop_front(), backs.pop_front()]))
	var side := {}
	for line: Array in lines:
		for s in 3:
			side[line[s]] = s
	var dressed := side.keys()
	var behind := {}
	for pair: Array in pairs:
		for i in pair:
			behind[i] = true
	# power play: the scorers, one from each side; penalty killing: the defensive ones
	var attack := men.map(func(m: Dictionary) -> int:
		var scored: int = (3000 * m.power_play_goals + 1000 * (m.goals + m.assists)) / (m.games + 10)
		return scored * 100 + m.ratings[10] * 3 + m.ratings[7] + m.ratings[4] + m.ratings[9])
	var defend := men.map(func(m: Dictionary) -> int: return m.ratings[11] * 1000 + m.short_handed_goals * 500 + m.games)
	var used := {}
	var take := func(pool: Array, score: Array, unit: Array, count: int) -> void:
		var order: Array = best.call(pool, score)
		for again in 2:            # first those who are in no such unit yet
			for i: int in order:
				if count > 0 and not i in unit and (again == 1 or not used.has(i)):
					unit.append(i)
					used[i] = true
					count -= 1
	var mark := func(units: Array) -> void:
		used.clear()
		for unit: String in units:
			for i: int in told.get(unit, []):
				used[i] = true
	var of_side := func(wanted: Array) -> Array: return dressed.filter(func(i: int) -> bool: return side[i] in wanted)
	var power := []
	mark.call(["power1", "power2"])
	for k in 2:
		if told.has("power%d" % (k + 1)):
			power.append(told["power%d" % (k + 1)])
			continue
		var unit := []
		for s in 3:
			take.call(of_side.call([s]), attack, unit, 1)
		take.call(dressed, attack, unit, 3 - unit.size())
		var back := []
		take.call(behind.keys(), attack, back, 2)
		power.append(unit + _pair(men, back))
	mark.call(["kill1", "kill2"])
	var kill := []
	for k in 2:
		if told.has("kill%d" % (k + 1)):
			kill.append(told["kill%d" % (k + 1)])
			continue
		var unit := []
		take.call(of_side.call([0, 2]), defend, unit, 1)
		take.call(of_side.call([1]), defend, unit, 1)
		take.call(dressed, defend, unit, 2 - unit.size())
		var back := []
		take.call(behind.keys(), defend, back, 2)
		kill.append(unit + _pair(men, back))
	var nets := range(club.goalies.size())
	nets = best.call(nets, club.goalies.map(func(m: Dictionary) -> int: return m.games * 100000 + _worth(m))).map(func(i: int) -> int: return i + 25)
	var goalies: Array = told.get("goalies", nets.slice(0, 2))
	if goalies.size() == 1:
		goalies = goalies + nets.filter(func(i: int) -> bool: return i != goalies[0]).slice(0, 1)
	var table := []
	for unit: Array in lines + pairs + power + kill + [goalies, told.get("attackers", [best.call(lines[1], points)[0], best.call(lines[0], points)[0]])]:
		table.append_array(unit)
	var out := range(men.size()).filter(func(i: int) -> bool: return not i in table)
	table.append_array(out.slice(0, 8))
	table.resize(0x30)
	club["table"] = PackedByteArray(table.map(func(v) -> int: return OPEN if v == null else v))

## His ratings, and how much he played and scored
static func _worth(m: Dictionary) -> int:
	var bytes: Array = WORTH["F" if not m.pos in ["D", "G"] else m.pos]
	var sum := 0
	for b: int in bytes:
		sum += m.ratings[b]
	return sum * 840 / bytes.size() + (4200 * (m.goals + m.assists) / (m.games + 10) if m.pos != "G" else 0) + m.games * 21

## So many lines. The twelve best dress, but at least three centres.
## `forwards` are the free men and `others` those who play in a line already, the best first. Each place goes to its best man, and those left over to
## the side of their hand or to where a place is free.
func _forward_lines(men: Array, forwards: Array, others: Array, worth: Array, best: Callable, many: int) -> Array:
	var dressed := forwards.slice(0, many * 3)
	for i: int in forwards.slice(many * 3):
		if men[i].pos != "C" or dressed.filter(func(k: int) -> bool: return men[k].pos == "C").size() >= mini(3, many):
			continue
		for k in range(dressed.size() - 1, -1, -1):
			if men[dressed[k]].pos != "C":
				dressed.remove_at(k)
				break
		dressed.append(i)
	var places := {"L": [], "C": [], "R": []}
	var waiting := []
	for i: int in dressed:
		(places[men[i].pos] if places[men[i].pos].size() < many else waiting).append(i)
	for i: int in waiting:
		var sides := "LRC" if men[i].pos != "L" and men[i].ratings[0] == 1 else "RLC"
		for s in sides:
			if places[s].size() < many:
				places[s].append(i)
				break
	var lines := []
	for s: String in places:
		places[s] = best.call(places[s], worth)
	for k in many:
		var line := []
		for s: String in places:
			line.append(places[s][k] if k < places[s].size() else -1)
		lines.append(line)
	# a short team: the best of the other lines once more
	var pool := dressed + others
	var again := 0
	for line: Array in lines:
		for s in 3:
			while line[s] < 0:
				var i: int = pool[again % pool.size()]
				again += 1
				line[s] = i if not i in line else -1
	return lines

## Left and right by their hands
static func _pair(men: Array, two: Array) -> Array:
	return [two[1], two[0]] if two.size() == 2 and men[two[0]].ratings[0] == 0 and men[two[1]].ratings[0] == 1 else two

# ---------------------------------------------------------------------------------------------
# the databases
# ---------------------------------------------------------------------------------------------

func _write() -> void:
	var size := _clubs.size()
	var all := PackedByteArray()
	all.resize(size * RI.TEAM_RECORD)
	var key := PackedByteArray()
	var att := PackedByteArray()
	var career := PackedByteArray()
	var season := PackedByteArray()
	var colors := [PackedByteArray(), PackedByteArray()]
	for t in size:
		var club: Dictionary = _clubs[t]
		var at := t * RI.TEAM_RECORD
		RI._put_cstr(all, at, 5, club.code)
		RI._put_cstr(all, at + 5, 21, club.name)
		RI._put_cstr(all, at + 0x1a, 13, club.short)
		all[at + 0x27] = club.division
		for i in 28:
			all.encode_s32(at + 0x4c + i * 4, -1)
		for i in 0x30:
			all[at + 0xbc + i] = club.table[i]
		for i in 12:
			all[at + 0x2dc + i] = club.factors[i] if i < 4 else 7
		for i in club.skaters.size() + club.goalies.size():
			var goalie: bool = i >= club.skaters.size()
			var place: int = 25 + i - club.skaters.size() if goalie else i
			var m: Dictionary = club.goalies[place - 25] if goalie else club.skaters[i]
			all.encode_s32(at + 0x4c + place * 4, key.size())
			var k := key.size()
			key.resize(k + RI.KEY_RECORD)
			key[k] = t
			key[k + 1] = m.number
			key[k + 2] = m.pos.unicode_at(0)
			RI._put_cstr(key, k + 3, 16, m.first)
			RI._put_cstr(key, k + 0x13, 16, m.last)
			key.encode_s32(k + 0x24, att.size())
			key.encode_s32(k + 0x28, career.size())
			key.encode_s32(k + 0x2c, season.size())
			att.append_array(m.ratings)
			career.append_array(_goalie_record(m) if goalie else _skater_record(m))
			season.resize(season.size() + (GOALIE_RECORD if goalie else RI.SEASON_RECORD))
		for side in 2 if teams[t].original < 0 else 0:
			var wear = club.classic[side]
			colors[side].append_array(wear if wear is PackedByteArray else _palette(wear, side))
	data = {"TEAMS": all, "KEY": key, "ATT": att, "CAREER": career, "SEASON": season, "HOME": colors[0], "AWAY": colors[1]}

static func _record(size: int, words: Array) -> PackedByteArray:
	var out := PackedByteArray()
	out.resize(size)
	for i in words.size():
		out.encode_s16(i * 2, clampi(words[i], -32768, 32767))
	return out

static func _skater_record(m: Dictionary) -> PackedByteArray:
	var words := []
	for p: String in ["", rules().statistics.playoffs]:
		words += [m[p + "games"], m[p + "goals"], m[p + "assists"], m[p + "goals"] + m[p + "assists"], m[p + "power_play_goals"],
			m[p + "short_handed_goals"], m[p + "penalty_minutes"], m[p + "shots"], m[p + "plus_minus"]]
	return _record(RI.CAREER_RECORD, words)

static func _goalie_record(m: Dictionary) -> PackedByteArray:
	var words := []
	for p: String in ["", rules().statistics.playoffs]:
		var minutes: int = m[p + "minutes"]
		var against: int = m[p + "goals_against"]
		var shots: int = m[p + "shots_against"]
		var average := (against * 12000 + minutes) / (2 * minutes) if minutes > 0 else 0
		var saved := (maxi(0, shots - against) * 2000 + shots) / (2 * shots) if shots > 0 else 0
		words += [m[p + "games"], m[p + "wins"], m[p + "losses"], m[p + "ties"], m[p + "shutouts"], 0, minutes, against, average, shots, saved]
	return _record(GOALIE_RECORD, words)

# ---------------------------------------------------------------------------------------------
# the classic colours
# ---------------------------------------------------------------------------------------------

## The palette record of a jersey: its colours, and the rest as in the player's own game files. They are no
## part of the databases, so they may differ from one computer to another.
func _palette(colors: Dictionary, side: int) -> PackedByteArray:
	if _templates.is_empty():
		var files := RosterSets._game_files()
		for name in ["homepals.bin", "awaypals.bin"]:
			var whole_file: PackedByteArray = files.read_raw(name) if files != null else PackedByteArray()
			var record := whole_file.slice(0, PALETTE_RECORD)
			if record.size() < PALETTE_RECORD:
				record = RosterSets.NI.role_record({}, PackedByteArray())
			_templates.append(record)
	var out: PackedByteArray = _templates[side].duplicate()
	for part: String in CLOTH:
		for entry: Array in CLOTH[part]:
			_dye(out, entry[0] - 0x90, colors[part], entry[1])
			out[0xc0 + entry[0]] = 0x80 + entry[0] - 0x90
	for i in CHEST.size():
		_dye(out, 48 + i, colors.body, CHEST[i])
		for group: int in [0xc0, 0xd0, 0xe0, 0xf0]:
			out[0xc0 + group + i] = 0x80 + 48 + i
	return out

## The same from the eight colours of a kit in the order of the rules, for a team that came without files (GuestTeam)
static func classic_colors(kit: Array, side: int) -> PackedByteArray:
	var colors := {}
	for i in kit.size():
		colors[rules().jersey[i]] = kit[i]
	return PackBuild.new()._palette(colors, side)

static func _dye(record: PackedByteArray, at: int, color: String, hundredths: int) -> void:
	for i in 3:
		record[at * 3 + i] = mini(63, roundi(color.substr(i * 2, 2).hex_to_int() * hundredths / 405.0))

# ---------------------------------------------------------------------------------------------
# how much it holds
# ---------------------------------------------------------------------------------------------

## As RosterPacks.Pack.contents. `tag`: its logos may have it before the code of the team
func contents(tag: String) -> Dictionary:
	var logos := {}
	for file in DirAccess.get_files_at(_dir + "logos") if DirAccess.dir_exists_absolute(_dir + "logos") else PackedStringArray():
		var name := file.get_basename().trim_prefix(tag + "-" if tag != "" else "")
		if not name.contains("-chest"):
			logos[name.get_slice("-", 0)] = true
	var drawn := _pictured("faces")
	var masked := _pictured("masks")
	var out := {"logos": [0, teams.size()], "jerseys": [0, teams.size()], "statistics": [0, 0], "faces": [0, 0], "masks": [0, 0]}
	for t in teams.size():
		out.logos[0] += int(logos.has(teams[t].code) or teams[t].original >= 0)
		out.jerseys[0] += int(kits.has(teams[t].code) or teams[t].original >= 0)
		for m: Dictionary in _clubs[t].skaters + _clubs[t].goalies:
			var kind := "masks" if m.pos == "G" else "faces"
			var name: String = (m.first + " " + m.last).to_lower()
			var book := masked if m.pos == "G" else drawn
			out.statistics[0] += int(m.games > 0)
			out.statistics[1] += 1
			out[kind][0] += int(book.has(name) or book.has("%s (%s)" % [name, teams[t].code.to_lower()]))
			out[kind][1] += 1
	return out

## The names that have a picture in faces.json or masks.json. A helmet with a cage needs none.
func _pictured(kind: String) -> Dictionary:
	var out := {}
	var file := "%s%s/%s.json" % [_dir, kind, kind]
	var json := JSON.new()
	if FileAccess.file_exists(file) and json.parse(FileAccess.get_file_as_string(file)) == OK and json.data is Dictionary:
		var rows = json.data.get(kind)
		for name: String in rows if rows is Dictionary else {}:
			var row = rows[name]
			if row is Dictionary and (row.has("file") or row.has("photo") or row.get("shape") == "helmet"):
				out[name.to_lower()] = true
	return out
