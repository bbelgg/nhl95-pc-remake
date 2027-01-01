class_name RosterPacks
extends RefCounted
## The roster sets besides NHL 94-95. Each is a pack: a folder with a pack.json, the five databases and
## the classic colours of its own teams (docs/PACKS.md, tools/roster-pack.py). A pack holds only data and
## pictures. One that is broken is left out, and `problems` says why.

const FORMAT := 1
const CONTENTS := ["logos", "jerseys", "statistics", "faces", "masks"]
const CLASSIC := "classic.json"     # optional: small logos for the classic graphics (view/ClassicLogos.gd)
const DATABASES := ["TEAMS", "KEY", "ATT", "CAREER", "SEASON"]
const TEAM_RECORD := 0x2e8
const PALETTE_RECORD := 0x1c0
const FIRST_PALETTE := 29          # after the 28 of the original game and the grey one
const MOST_TEAMS := 64

## The packs that a build has inside or the project beside it, then those of the player
static var places := ["res://private/packs/", "user://packs/"]
static var problems := {}          # folder -> what is wrong with it
static var _packs = null           # set number -> Pack, in the order of the numbers
static var removed_file := "user://packs.cfg"
static var _removed = null         # set number -> {id, name, codes} of packs that the player took away

class Pack extends RefCounted:
	var id := ""                   # its folder; never changes
	var version := 0
	var name := ""
	var number := 0                # of the set, in saved games, leagues and online
	var tag := ""                  # of its kits and logo files: SM27 of SM27-TAP.svg
	var short := ""                # after a team's name in a list of several sets
	var logos_also := ""           # the tag whose logo a team without its own has
	var lineup_intro := false      # the starting lineup before the match in place of the anthem
	var teams: Array = []          # {code, original, swap}: the last two for a club of the original game
	var kits := {}                 # code -> {stripe, pads, leather, home, road}
	var classic := {}              # code -> {ice, box, crest}: pictures; like, swap: an original club's, with other colours
	var contents := {}             # of CONTENTS -> [so many, of so many], as the pack says: in a browser its pictures come later
	var dir := ""
	var codes: Array = []          # as in TEAMS.DB
	var palettes: Array = []       # the place of each team in RosterSets.palette_files
	var data := {}                 # the databases, "HOME" and "AWAY"
	var digest := ""               # of the databases: a match is the same only with the same ones

static func all() -> Dictionary:
	if _packs == null:
		_load()
	return _packs

static func of(number: int) -> Pack:
	return all().get(number)

## The places or what is in them changed.
static func refresh() -> void:
	_packs = null
	_removed = null

## The files of a pack beside its pack.json and its logos
static func file_names() -> Array:
	return DATABASES.map(func(n: String) -> String: return n.to_lower() + ".db") + ["homepals.bin", "awaypals.bin", CLASSIC]

## Whose number it was, for the leagues and saved games that are still here when the pack is not
static func remember(pack: Pack) -> void:
	var file := ConfigFile.new()
	file.load(removed_file)
	for key in ["id", "name", "codes"]:
		file.set_value(str(pack.number), key, pack.get(key))
	file.save(removed_file)
	_removed = null

static func removed() -> Dictionary:
	if _removed == null:
		_removed = {}
		var file := ConfigFile.new()
		if file.load(removed_file) == OK:
			for n in file.get_sections():
				var codes = file.get_value(n, "codes", [])
				_removed[int(n)] = {"id": str(file.get_value(n, "id", "")), "name": str(file.get_value(n, "name", "")), "codes": codes if codes is Array else []}
	return _removed

static func _load() -> void:
	_packs = {}
	problems = {}
	PackInstall.recover()
	var found := {}
	for place: String in places:
		if not DirAccess.dir_exists_absolute(place):
			continue
		for folder in DirAccess.get_directories_at(place):
			var dir := place.path_join(folder) + "/"
			if folder.begins_with(".") or not FileAccess.file_exists(dir + "pack.json"):
				continue
			var pack := Pack.new()
			var wrong := read(dir, pack)
			if wrong == "" and found.has(pack.number):
				wrong = "" if found[pack.number].id == pack.id else "the set number of another pack"
			elif wrong == "":
				found[pack.number] = pack
			if wrong != "":
				problems[dir] = wrong
				push_warning("Roster pack %s: %s" % [dir, wrong])
	var numbers := found.keys()
	numbers.sort()
	var at := FIRST_PALETTE
	for n: int in numbers:
		var pack: Pack = found[n]
		for team: Dictionary in pack.teams:
			if team.original >= 0 and not team.swap:
				pack.palettes.append(team.original)
			else:
				pack.palettes.append(at)
				at += 1
		_packs[n] = pack

## Fills `pack`; returns what is wrong, "" when nothing is.
static func read(dir: String, pack: Pack) -> String:
	var json := JSON.new()
	if json.parse(FileAccess.get_file_as_string(dir + "pack.json")) != OK or not json.data is Dictionary:
		return "pack.json cannot be read"
	var info: Dictionary = json.data
	if int(_number(info.get("format"))) != FORMAT:
		return "made for another version of the game"
	pack.dir = dir
	pack.id = str(info.get("id", ""))
	pack.version = _number(info.get("version"))
	pack.name = str(info.get("name", ""))
	pack.number = _number(info.get("set"))
	pack.tag = str(info.get("tag", ""))
	pack.short = str(info.get("short", pack.name))
	pack.logos_also = str(info.get("logos_also", ""))
	pack.lineup_intro = info.get("lineup_intro") == true
	if not pack.id.is_valid_filename() or pack.id != dir.trim_suffix("/").get_file() or pack.name == "" \
			or not pack.tag.is_valid_identifier():
		return "no proper ID, name or tag"
	for words: String in [pack.name, pack.short]:
		if words.length() > 32 or words != words.strip_escapes():
			return "a name that is too long"
	if pack.number < 1 or pack.number > 250 or RosterSets.reserved_id(pack.number, pack.id) != pack.id:
		return "not its own set number"
	var sums = info.get("files")
	if not sums is Dictionary:
		return "no checksums"
	for n: String in DATABASES + ["HOME", "AWAY"]:
		var file := n.to_lower() + (".db" if n in DATABASES else "pals.bin")
		if not FileAccess.file_exists(dir + file) or sums.get(file) != FileAccess.get_sha256(dir + file):
			return file + " is missing or damaged"
		pack.data[n] = FileAccess.get_file_as_bytes(dir + file)
	var holds = info.get("contents")
	for kind: String in CONTENTS:
		var count = holds.get(kind) if holds is Dictionary else null
		if count is Array and count.size() == 2:
			var some := [_number(count[0]), _number(count[1])]
			if some[0] >= 0 and some[0] <= some[1] and some[1] < 10000:
				pack.contents[kind] = some
	var own := 0
	for row in info.get("teams") if info.get("teams") is Array else []:
		if not row is Dictionary or not row.get("code") is String:
			return "a team without a code"
		var original := _number(row.get("original")) if row.has("original") else -1
		if original < -1 or original > 27:
			return "no club %d in the original game" % original
		pack.teams.append({"code": row.code, "original": original, "swap": original >= 0 and row.get("swap") == true})
		own += int(original < 0)
	var count := pack.teams.size()
	if count < 1 or count > MOST_TEAMS or pack.data["TEAMS"].size() != count * TEAM_RECORD:
		return "TEAMS.DB is of another number of teams"
	if pack.data["HOME"].size() != own * PALETTE_RECORD or pack.data["AWAY"].size() != own * PALETTE_RECORD:
		return "the colours are of another number of teams"
	if Database.open(pack.data["TEAMS"], pack.data["KEY"], pack.data["ATT"]) == null:
		return "the databases cannot be read"
	for t in count:
		pack.codes.append(Database.cstring(pack.data["TEAMS"], t * TEAM_RECORD, 5))
	var kits = info.get("kits")
	for code in kits if kits is Dictionary else {}:
		if not _is_kit(kits[code]):
			return "the kit of %s" % code
		pack.kits[code] = kits[code]
	if FileAccess.file_exists(dir + CLASSIC):
		if sums.get(CLASSIC) != FileAccess.get_sha256(dir + CLASSIC):
			return CLASSIC + " is damaged"
		if not _read_classic(FileAccess.get_file_as_string(dir + CLASSIC), pack):
			return CLASSIC + " cannot be read"
	var hash := HashingContext.new()
	hash.start(HashingContext.HASH_SHA256)
	for n: String in DATABASES:
		hash.update(str(pack.data[n].size()).to_ascii_buffer())
		hash.update(pack.data[n])
	pack.digest = hash.finish().hex_encode().left(16)
	return ""

## Rows that make no sense are left out: the team has no small logo then, or the one that the game makes.
static func _read_classic(text: String, pack: Pack) -> bool:
	var json := JSON.new()
	if json.parse(text) != OK or not json.data is Dictionary or not json.data.get("teams") is Dictionary:
		return false
	for code in json.data.teams:
		var row = json.data.teams[code]
		if not row is Dictionary:
			continue
		var out := {}
		for place in ["ice", "box", "crest"]:
			if row.get(place) is String:
				out[place] = row[place]
		var like := _number(row.get("like"))
		if like >= 0 and like <= 27:
			out["like"] = like
			if row.get("swap") is Dictionary:
				out["swap"] = {}
				for from in row.swap:
					var to := _number(row.swap[from])
					if to >= 0 and to <= 254:
						out.swap[from] = to
		pack.classic[code] = out
	return true

static func _number(v) -> int:
	return int(v) if (v is int or v is float) and absf(float(v)) < 1e9 else -2

static func _is_kit(kit) -> bool:
	if not kit is Dictionary:
		return false
	var colors: Array = [kit.get("leather"), kit.get("gloves", "000000")]
	for side in ["home", "road"]:
		if not kit.get(side) is Array or kit[side].size() != 8:
			return false
		colors += kit[side]
	return colors.all(func(c) -> bool: return c is String and Color.html_is_valid(c))

## The kit of a team by its name in view/hd: "SM27:TAP". {} when it has none.
static func kit(name: String) -> Dictionary:
	for pack: Pack in all().values():
		if name.begins_with(pack.tag + ":"):
			return pack.kits.get(name.get_slice(":", 1), {})
	return {}

static func kit_names() -> Array:
	var out := []
	for pack: Pack in all().values():
		for code: String in pack.kits:
			out.append(pack.tag + ":" + code)
	return out

## The databases of a set as the other machines of a match must have them, "" for NHL 94-95
static func digest(number: int) -> String:
	var pack := of(number)
	return pack.digest if pack != null else ""
