class_name RosterPacks
extends RefCounted
## The roster sets besides NHL 94-95. Each is a pack: a folder with a pack.json and, in `format` 1, the five
## databases and the classic colours of its own teams, or in `format` 2 readable files that PackBuild makes them
## from (docs/PACKS.md). A pack holds only data and pictures. One that is broken is left out, and `problems`
## says why. Of two versions of a pack the newer one counts: see _load.

const FORMAT := 1                  # with finished databases
const READABLE := 2                # with teams.json and players.csv
const CONTENTS := ["logos", "jerseys", "statistics", "faces", "masks"]
const LOOKS := "looks"             # among what it `needs`: a pack of only logos, faces and masks for the teams of another set
const NAMES := "names.json"        # of such a pack: the teams and players of that set, for the league maker alone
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
## packs of only looks, the one that was installed last first: see looks_of
static var looks: Array = []:
	get:
		all()                      # they are read with the sets
		return looks
static var unused := []            # packs that are here while another version of them counts
static var removed_file := "user://packs.cfg"      # what this computer remembers of packs
static var _removed = null         # set number -> {id, name, codes} of packs that have no number of their own, and of
                                   # those that the player took away
const WORN := "looks"              # and another: ID -> when such a pack was installed
const CHOICE := "chosen"           # section of it: ID -> true where the player wants his own version, though it is not newer

class Pack extends RefCounted:
	var id := ""                   # its folder; never changes
	var format := FORMAT
	var version := 0
	var author := ""
	var over := -1                 # the version that came with the game, where this one is in its place
	var name := ""
	var number := 0                # of the set, in saved games, leagues and online
	var tag := ""                  # of its kits and logo files: SM27 of SM27-TAP.svg. Of `format` 2 the files go without
	var short := ""                # after a team's name in a list of several sets
	var logos_also := ""           # the tag whose logo a team without its own has
	var lineup_intro := false      # the starting lineup before the match in place of the anthem
	var teams: Array = []          # {code, original, swap}: the last two for a club of the original game
	var kits := {}                 # code -> {stripe, pads, leather, home, road}
	var classic := {}              # code -> {ice, box, crest}: pictures; like, swap: an original club's, with other colours
	var contents := {}             # of CONTENTS -> [so many, of so many], as the pack says: in a browser its pictures come later
	var looks_for := ""            # the ID of the set whose teams wear it, for a pack of only looks. It has no number then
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
	return all().get(number) if number < GuestTeam.FIRST else GuestTeam.of(number)

## Those of all(), which the menus list, and the teams that came from other players online (GuestTeam)
static func with_guests() -> Array:
	return all().values() + GuestTeam.packs.values()

## The packs of only looks that the teams of a set wear, the best first. They come before what the set has itself.
static func looks_of(number: int) -> Array:
	if looks.is_empty():
		return []
	var id := RosterSets.set_id(number) if number != RosterSets.ORIGINAL else RosterSets.ORIGINAL_ID
	return looks.filter(func(pack: Pack) -> bool: return pack.looks_for == id)

## The set of a pack of looks on this computer, -1 when it is not here
static func set_of_looks(pack: Pack) -> int:
	if pack.looks_for == RosterSets.ORIGINAL_ID:
		return RosterSets.ORIGINAL
	for other: Pack in all().values():
		if other.id == pack.looks_for:
			return other.number
	return -1

## Installed now: it comes before the others for the same teams
static func wear(id: String) -> void:
	var file := ConfigFile.new()
	file.load(removed_file)
	file.set_value(WORN, id, Time.get_unix_time_from_system())
	file.save(removed_file)

## The places or what is in them changed.
static func refresh() -> void:
	GuestTeam.forget()
	_packs = null
	_removed = null

## The files of a pack beside its pack.json and its logos
static func file_names() -> Array:
	return DATABASES.map(func(n: String) -> String: return n.to_lower() + ".db") + ["homepals.bin", "awaypals.bin", CLASSIC] + PackBuild.FILES + [NAMES]

## Whose number it was, for the leagues and saved games that are still here when the pack is not
static func remember(pack: Pack) -> void:
	var file := ConfigFile.new()
	file.load(removed_file)
	for key in ["id", "name", "codes"]:
		file.set_value(str(pack.number), key, pack.get(key))
	file.save(removed_file)
	_removed = null

## The number of a pack that has none of its own, on this computer: always the same one, also when the pack was
## away for a while. It never goes to another computer (RosterSets.to_wire).
static func number_for(id: String, name := "", codes := []) -> int:
	var known := removed()
	var span: Array = PackBuild.rules().set_numbers.own
	var free := range(int(span[0]), int(span[1]) + 1)
	var number := -1
	var taken := func(n: int) -> bool: return _packs != null and _packs.has(n)
	for n: int in known:           # (one of `format` 1 may have come with the number while this one was away)
		if n in free and known[n].id.to_lower() == id.to_lower() and not (taken.call(n) and _packs[n].id.to_lower() != id.to_lower()):
			number = n
	if number < 0:
		var fresh := free.filter(func(n: int) -> bool: return not known.has(n) and not taken.call(n))
		if fresh.is_empty():       # the leagues of the pack that had it know their packs by ID (League)
			fresh = free.filter(func(n: int) -> bool: return not taken.call(n))
		if fresh.is_empty():
			return -1
		number = fresh[0]
	var row := {"id": id, "name": name if name != "" else id, "codes": codes}
	if known.get(number, {}) != row and (codes != [] or known.get(number, {}).get("id") != id):
		var file := ConfigFile.new()
		file.load(removed_file)
		for key: String in row:
			file.set_value(str(number), key, row[key])
		file.save(removed_file)
		known[number] = row
	return number

## The player's own version counts although the game's is as new or newer, or no longer
static func choose(id: String, own: bool) -> void:
	var file := ConfigFile.new()
	file.load(removed_file)
	file.set_value(CHOICE, id, true if own else null)
	file.save(removed_file)
	refresh()

static func removed() -> Dictionary:
	if _removed == null:
		_removed = {}
		var file := ConfigFile.new()
		if file.load(removed_file) == OK:
			for n in Array(file.get_sections()).filter(func(section: String) -> bool: return section.is_valid_int()):
				var codes = file.get_value(n, "codes", [])
				_removed[int(n)] = {"id": str(file.get_value(n, "id", "")), "name": str(file.get_value(n, "name", "")), "codes": codes if codes is Array else []}
	return _removed

static func _load() -> void:
	_packs = {}
	problems = {}
	unused = []
	looks = []
	PackInstall.recover()
	# of each pack the newest version, of two equal ones that of the first place. So a newer one that the player has
	# installed comes before the game's own.
	var choice := ConfigFile.new()
	choice.load(removed_file)
	var best := {}                 # ID in small letters -> Pack
	for place: String in places:
		if not DirAccess.dir_exists_absolute(place):
			continue
		for folder in DirAccess.get_directories_at(place):
			var dir := place.path_join(folder) + "/"
			if folder.begins_with(".") or not FileAccess.file_exists(dir + "pack.json"):
				continue
			var pack := Pack.new()
			var wrong := read(dir, pack)
			if wrong != "":
				_broken(dir, wrong)
				continue
			var key := pack.id.to_lower()
			var other: Pack = best.get(key)
			if other == null:
				best[key] = pack
				continue
			if other.dir == pack.dir:
				continue           # the same place is there twice
			var wanted: bool = PackInstall.is_own(pack) and choice.get_value(CHOICE, pack.id, false) == true
			if pack.version > other.version or wanted:
				pack.over = other.version
				best[key] = pack
				unused.append(other)
			else:
				unused.append(pack)
	for key: String in best.keys():
		if best[key].looks_for != "":
			looks.append(best[key])
			best.erase(key)
	var since := func(pack: Pack) -> float: return float(choice.get_value(WORN, pack.id, 0))
	looks.sort_custom(func(a: Pack, b: Pack) -> bool: return since.call(a) > since.call(b) if since.call(a) != since.call(b) else a.id < b.id)
	var found := {}
	for pack: Pack in best.values():
		for other: Pack in unused if pack.number == 0 else []:       # a version without the number that the pack has
			pack.number = other.number if other.id.to_lower() == pack.id.to_lower() and pack.number == 0 else pack.number
		if pack.number > 0 and found.has(pack.number):
			_broken(pack.dir, "the set number of another pack")
		elif pack.number > 0:
			found[pack.number] = pack
	_packs = found                 # so that number_for leaves their numbers alone
	for pack: Pack in best.values():
		if pack.number == 0:
			pack.number = number_for(pack.id, pack.name, pack.codes)
			if pack.number < 0:
				_broken(pack.dir, "no set number is free. Remove another pack first")
			else:
				found[pack.number] = pack
	_packs = {}
	var tags := {}
	var numbers := found.keys()
	numbers.sort()
	var at := FIRST_PALETTE
	for n: int in numbers:
		var pack: Pack = found[n]
		if pack.tag == "" or (pack.format == READABLE and tags.has(pack.tag)):       # the kits of two packs stay apart
			pack.tag = "P%d" % n
		tags[pack.tag] = true
		for team: Dictionary in pack.teams:
			if team.original >= 0 and not team.swap:
				pack.palettes.append(team.original)
			else:
				pack.palettes.append(at)
				at += 1
		_packs[n] = pack

static func _broken(dir: String, why: String) -> void:
	problems[dir] = why
	push_warning("Roster pack %s: %s" % [dir, why])

## Fills `pack`; returns what is wrong, "" when nothing is.
static func read(dir: String, pack: Pack) -> String:
	var json := JSON.new()
	if json.parse(FileAccess.get_file_as_string(dir + "pack.json")) != OK or not json.data is Dictionary:
		return "pack.json cannot be read"
	var info: Dictionary = json.data
	pack.format = _number(info.get("format"))
	if not pack.format in [FORMAT, READABLE]:
		return "made for another version of the game"
	for feature in info.get("needs") if info.get("needs") is Array else []:
		if not feature in PackBuild.rules().features:
			return "made for a newer version of the game"
	pack.dir = dir
	pack.id = str(info.get("id", ""))
	pack.version = _number(info.get("version"))
	pack.name = str(info.get("name", ""))
	pack.number = _number(info.get("set"))
	pack.tag = str(info.get("tag", ""))
	pack.short = str(info.get("short", pack.name))
	pack.logos_also = str(info.get("logos_also", ""))
	pack.lineup_intro = is_true(info.get("lineup_intro"))
	pack.author = str(info.get("author", ""))
	if not pack.id.is_valid_filename() or pack.id != dir.trim_suffix("/").get_file() or pack.name == "" \
			or not (pack.tag.is_valid_identifier() or (pack.tag == "" and pack.format == READABLE)):
		return "no proper ID, name or tag"
	for words: String in [pack.name, pack.short, pack.author]:
		if words.length() > 32 or words != words.strip_escapes():
			return "a name that is too long"
	if info.get("needs") is Array and LOOKS in info.needs:
		return _read_looks(info, pack)
	if pack.format == READABLE:
		return _read_files(info, pack)
	if pack.number < 1 or pack.number > 250 or RosterSets.reserved_id(pack.number, pack.id) != pack.id:
		return "not its own set number"
	var sums = info.get("files")
	if not sums is Dictionary:
		return "no checksums"
	for n: String in DATABASES + ["HOME", "AWAY"]:
		var file := n.to_lower() + (".db" if n in DATABASES else "pals.bin")
		if not FileAccess.file_exists(dir + file) or str(sums.get(file)) != FileAccess.get_sha256(dir + file):
			return file + " is missing or damaged"
		pack.data[n] = FileAccess.get_file_as_bytes(dir + file)
	_read_contents(info, pack)
	var own := 0
	for row in info.get("teams") if info.get("teams") is Array else []:
		if not row is Dictionary or not row.get("code") is String:
			return "a team without a code"
		var original := _number(row.get("original")) if row.has("original") else -1
		if original < -1 or original > 27:
			return "no club %d in the original game" % original
		pack.teams.append({"code": row.code, "original": original, "swap": original >= 0 and is_true(row.get("swap"))})
		own += int(original < 0)
	var count := pack.teams.size()
	if count < 1 or count > MOST_TEAMS or pack.data["TEAMS"].size() != count * TEAM_RECORD:
		return "TEAMS.DB is of another number of teams"
	if pack.data["HOME"].size() != own * PALETTE_RECORD or pack.data["AWAY"].size() != own * PALETTE_RECORD:
		return "the colours are of another number of teams"
	if Database.open(pack.data["TEAMS"], pack.data["KEY"], pack.data["ATT"]) == null:
		return "the databases cannot be read"
	for t in count:
		if not _can_play(pack.data, t):
			return "the players or lines of %s are damaged" % pack.teams[t].code.left(20)
	var kits = info.get("kits")
	for code in kits if kits is Dictionary else {}:
		if not _is_kit(kits[code]):
			return "the kit of %s" % code
		pack.kits[code] = kits[code]
	if FileAccess.file_exists(dir + CLASSIC):
		if str(sums.get(CLASSIC)) != FileAccess.get_sha256(dir + CLASSIC):
			return CLASSIC + " is damaged"
		if not _read_classic(FileAccess.get_file_as_string(dir + CLASSIC), pack):
			return CLASSIC + " cannot be read"
	_know(pack)
	return ""

## A finished database can have been made by anybody: are the players of a team there with all their records
## (as League._records_whole wants them), and do its lines name only them?
static func _can_play(data: Dictionary, team: int) -> bool:
	var teams: PackedByteArray = data["TEAMS"]
	var key: PackedByteArray = data["KEY"]
	var at := team * TEAM_RECORD
	var here := 0
	for i in GuestTeam.PLACES:
		var k := teams.decode_s32(at + 0x4c + i * 4)
		if k == -1:
			continue
		if k < 0 or k + GuestTeam.KEY_RECORD > key.size() or (key[k + 2] == 0x47) != (i >= 25):
			return false
		for record: Array in [["ATT", 0x24, 0x10 if i >= 25 else 0x14], ["CAREER", 0x28, 0x28], ["SEASON", 0x2c, RosterSets.RI.SEASON_RECORD]]:
			var from := key.decode_s32(k + record[1])
			if from < 0 or from + record[2] > data[record[0]].size():
				return false
		here |= 1 << i
	return GuestTeam.sound(teams.slice(at + 0xbc, at + 0xec), here)

static func _read_contents(info: Dictionary, pack: Pack) -> void:
	var holds = info.get("contents")
	for kind: String in CONTENTS:
		var count = holds.get(kind) if holds is Dictionary else null
		if count is Array and count.size() == 2:
			var some := [_number(count[0]), _number(count[1])]
			if some[0] >= 0 and some[0] <= some[1] and some[1] < 10000:
				pack.contents[kind] = some

## Only pictures, for the teams of the set that it names. It has no part in a match: both players of one may have other looks.
static func _read_looks(info: Dictionary, pack: Pack) -> String:
	pack.looks_for = str(info.get("for", ""))
	pack.number = 0
	if pack.format != READABLE or not is_id(pack.id) or pack.looks_for == pack.id or not is_id(pack.looks_for):
		return "it does not say for which teams it is"
	_read_contents(info, pack)
	if FileAccess.file_exists(pack.dir + CLASSIC) and not _read_classic(FileAccess.get_file_as_string(pack.dir + CLASSIC), pack):
		return CLASSIC + " cannot be read"
	return ""

## `format` 2: teams.json, players.csv and lines.csv. Without a set number the computer gives it one (number_for).
static func _read_files(info: Dictionary, pack: Pack) -> String:
	if not is_id(pack.id):
		return "the ID must be 3-40 small letters, digits, - and _"
	pack.number = pack.number if info.has("set") else 0
	var seasons: Array = PackBuild.rules().set_numbers.seasons
	if info.has("set") and RosterSets.reserved_id(pack.number) != pack.id \
			and (pack.number < seasons[0] or pack.number > seasons[1]):
		return "\"set\" is only for packs that have a number already. Leave it out"
	for n: int in RosterSets.RESERVED if pack.number == 0 else {}:
		pack.number = n if RosterSets.RESERVED[n].id == pack.id else pack.number
	var made := PackBuild.make(pack.dir)
	if not made.mistakes.is_empty():
		for text in made.mistakes:
			print("%s: %s" % [pack.id, text])
		return made.wrong()
	pack.data = made.data
	pack.teams = made.teams
	pack.kits = made.kits
	pack.contents = made.contents(pack.tag)
	if FileAccess.file_exists(pack.dir + CLASSIC) and not _read_classic(FileAccess.get_file_as_string(pack.dir + CLASSIC), pack):
		return CLASSIC + " cannot be read"
	_know(pack)
	return ""

static func is_id(id: String) -> bool:
	return id.length() >= 3 and id.length() <= 40 and not id[0] in "_-" \
		and Array(id.split("")).all(func(c: String) -> bool: return c in "abcdefghijklmnopqrstuvwxyz0123456789_-")

## What is counted from the databases
static func _know(pack: Pack) -> void:
	for t in pack.teams.size():
		pack.codes.append(Database.cstring(pack.data["TEAMS"], t * TEAM_RECORD, 5))
	var hash := HashingContext.new()
	hash.start(HashingContext.HASH_SHA256)
	for n: String in DATABASES:
		hash.update(str(pack.data[n].size()).to_ascii_buffer())
		hash.update(pack.data[n])
	pack.digest = hash.finish().hex_encode().left(16)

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

## (a number or a text compared with true is a script error, which ends read() as if nothing were wrong)
static func is_true(v) -> bool:
	return v is bool and v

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
	for pack: Pack in with_guests():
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
