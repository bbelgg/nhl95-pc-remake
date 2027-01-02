class_name RosterSets
extends RefCounted
## The selectable roster sets: NHL 94-95 from the player's own game files, and the packs that are
## installed (RosterPacks). The shipped databases stay untouched. A set's league creation copies its
## bytes into the league directory exactly like the original/current database choice, so switching
## sets can never mutate another set's roster data.

const RI := preload("res://rosters/RosterImport.gd")

const ORIGINAL := 0
const LEAGUE_CUSTOM := 0
const LEAGUE_ORIGINAL := 1
const LEAGUE_MIXED := 3
const LEAGUE_OF_PACK := 4          # and the number of its set: a league of one pack's teams

const ORIGINAL_ID := "nhl9495"     # for packs of looks; no pack has it
const ORIGINAL_NAME := "NHL 94-95 Original"
## The numbers of the sets that saved games, leagues and picks of before the packs already use. Only the
## pack with the ID may have the number. `codes`: the first teams, `any`: one of these, by which a league
## of theirs is known also without the pack.
const RESERVED := {
	1: {"id": "smliiga9293", "name": "SM-Liiga 92-93", "codes": ["HIFK", "HPK"]},
	2: {"id": "smliiga2627", "name": "SM-Liiga 26-27", "codes": ["ASS", "HIFK"]},
	3: {"id": "nhl2627", "name": "NHL 26-27", "any": ["UTA", "SEA"]},
	4: {"id": "intl2627", "name": "International 26-27", "codes": ["CAN", "CZE"]},
}
const EVO_FILES := ["TEAMS", "KEY", "ATT", "CAREER", "SEASON"]
const GENERIC_PALETTE := 28
const PALETTE_RECORD := 0x1c0
const NI := preload("res://rosters/NosewebImport.gd")
const Store := preload("res://rosters/RosterStore.gd")

## The numbers of the sets that this game has, NHL 94-95 first
static func installed() -> Array:
	return [ORIGINAL] + RosterPacks.all().keys()

static func installed_names() -> PackedStringArray:
	return PackedStringArray(installed().map(roster_set_name))

## Object.set_name shadows a static function of the same name when it is
## called through the class, so new code uses the prefixed helper.
static func roster_set_name(index: int) -> String:
	if index == ORIGINAL:
		return ORIGINAL_NAME
	var pack := RosterPacks.of(index)
	if pack != null:
		return pack.name
	return _absent(index).get("name", "Missing roster set")

## what is known of a set that is not installed: one of before the packs, or a pack that the player removed
static func _absent(index: int) -> Dictionary:
	return RESERVED.get(index, RosterPacks.removed().get(index, {}))

## not here, but it is known which pack it is
static func is_missed(index: int) -> bool:
	return not is_known(index) and not _absent(index).is_empty()

## a set this game has; the number of another one can come from a saved game, a league or a newer game
static func is_known(index: int) -> bool:
	return index == ORIGINAL or RosterPacks.of(index) != null

## the ID of the pack that a number belongs to, `otherwise` when it is anybody's
static func reserved_id(index: int, otherwise := "") -> String:
	return RESERVED[index].id if RESERVED.has(index) else otherwise

## the pack's ID, also of one that is known but not installed, else the number
static func set_id(index: int) -> String:
	var pack := RosterPacks.of(index)
	return pack.id if pack != null else str(_absent(index).get("id", index))

## How another computer knows the set: one that got its number only here (RosterPacks.number_for) by the ID of its pack
static func to_wire(index: int) -> Variant:
	var span: Array = PackBuild.rules().set_numbers.own
	var pack := RosterPacks.of(index)
	return pack.id if pack != null and index >= span[0] and index <= span[1] and RosterPacks.is_id(pack.id) else index

## and back: the number here, MISSING for a pack that is not here. What is no ID stays what it is.
const MISSING := 255

static func from_wire(v) -> Variant:
	if not v is String or not RosterPacks.is_id(v):
		return v
	for pack: RosterPacks.Pack in RosterPacks.all().values():
		if pack.id == v:
			return pack.number
	return MISSING

static func set_name(index: int) -> String:
	return roster_set_name(index)

## any other than NHL 94-95, also one this game does not know
static func is_generated_index(index: int) -> bool:
	return index > ORIGINAL

## the sets whose home teams open the match with the animated starting lineup instead of the
## national anthem
static func has_starting_lineup_intro(index: int) -> bool:
	var pack := RosterPacks.of(index)
	return pack != null and pack.lineup_intro

static func league_set_index(league_set: int) -> int:
	return league_set - LEAGUE_OF_PACK if league_set > LEAGUE_OF_PACK else ORIGINAL

## the number for a new league with the teams of one set
static func league_set_of(index: int) -> int:
	return LEAGUE_ORIGINAL if index == ORIGINAL else LEAGUE_OF_PACK + index

static func league_set_name(league_set: int) -> String:
	return roster_set_name(league_set_index(league_set))

## the databases of a pack, for the caller to change (empty for NHL 94-95 and a pack that is not here)
static func set_sources(set_index: int) -> Dictionary:
	var out := {}
	var pack := RosterPacks.of(set_index)
	if pack != null:
		for n in EVO_FILES:
			out[n] = pack.data[n].duplicate()
	return out

## the same with the player's own changes in the Central Registry, where there are any that can be read
static func current_sources(set_index: int) -> Dictionary:
	var gf := _game_files()
	if gf != null and gf.use_data and Store.is_edited(set_index, gf):
		return Store.current_sources(set_index, gf)
	return set_sources(set_index)

## the seven databases a new league of `set_index` is built from, as they came (`use_org`) or with the
## player's changes, as the Current/Original prompt asks. A generated set overlays
## its TEAMS/KEY/ATT/CAREER/SEASON on the installation files (CARTEAMS and
## SCHEDULE stay the game's tables).
static func league_sources(set_index: int, use_org: bool) -> Dictionary:
	var base := _base_sources(use_org)
	var generated := league_set_index(set_index)
	if generated == ORIGINAL:
		return base
	var src := set_sources(generated) if use_org else current_sources(generated)
	var out := {}
	for n in League.FILES:
		var d: PackedByteArray = src.get(n, PackedByteArray())
		if n in EVO_FILES:
			# a missing generated file must not silently turn the set back into
			# the installation database; the setup reports it unavailable
			out[n] = _padded_league_teams(d) if n == "TEAMS" else d.duplicate()
		else:
			out[n] = (base.get(n, PackedByteArray()) as PackedByteArray).duplicate()
	space_goalies(out)
	# whose teams these are: two seasons can have the same clubs (source_team)
	var count: int = out["TEAMS"].size() / RI.TEAM_RECORD
	var rset := PackedByteArray([count])
	for t in count:
		rset.append_array([t, generated, t])
	if count > 0:
		out["RSET"] = rset
	return out

## A goalie's record in CAREER.DB and SEASON.DB is longer than a skater's: the stars of the game are at
## its end (+0x30). The generated sets, and the mixed leagues made before 2026-12-31, keep the goalies at
## a skater's distance, where a goalie's star would be counted for the next player.
const GOALIE_RECORD := 0x36
const STAT_FIELDS := {"CAREER": 0x28, "SEASON": 0x2c}      # where KEY.DB keeps the offset of the record

## `files` (KEY, CAREER, SEASON) with room for every goalie's whole record, KEY.DB following. Nothing
## changes when the room is there. Returns the goalies of SEASON.DB that had a skater's room, as
## [his record, the next player's, whether that is a goalie too], in the new places
static func space_goalies(files: Dictionary) -> Array:
	var tight: Array = []
	var key: PackedByteArray = files.get("KEY", PackedByteArray())
	for n: String in STAT_FIELDS:
		var data: PackedByteArray = files.get(n, PackedByteArray())
		var goalies := {}                  # the start of each record -> a goalie's
		for k in range(0, key.size() - RI.KEY_RECORD + 1, RI.KEY_RECORD):
			var at := key.decode_s32(k + STAT_FIELDS[n])
			if at >= 0 and at < data.size():
				goalies[at] = bool(goalies.get(at, false)) or key[k + 2] == 0x47
		var starts := goalies.keys()
		starts.sort()
		starts.append(data.size())
		var room := func(i: int) -> int: return starts[i + 1] - starts[i]
		if not range(starts.size() - 1).any(func(i): return goalies[starts[i]] and room.call(i) < GOALIE_RECORD):
			continue
		var out := data.slice(0, starts[0])
		var to := {}
		for i in starts.size() - 1:
			var rec := data.slice(starts[i], starts[i + 1])
			if goalies[starts[i]] and rec.size() < GOALIE_RECORD:
				rec.resize(GOALIE_RECORD)
			to[starts[i]] = out.size()
			out.append_array(rec)
		if n == "SEASON":
			for i in starts.size() - 2:
				if goalies[starts[i]] and room.call(i) == RI.SEASON_RECORD:
					tight.append([to[starts[i]], to[starts[i + 1]], goalies[starts[i + 1]]])
		for k in range(0, key.size() - RI.KEY_RECORD + 1, RI.KEY_RECORD):
			var at := key.decode_s32(k + STAT_FIELDS[n])
			if to.has(at):
				key.encode_s32(k + STAT_FIELDS[n], to[at])
		files[n] = out
	return tight

## leagues always keep the engine's 28-team TEAMS table even when the source
## set is smaller (International has 6 clubs, SM-Liiga 14), and a larger one
## when they need it.  Unused slots are valid empty records so the shared league
## code can touch every entry.
static func _padded_league_teams(teams: PackedByteArray, room := 28) -> PackedByteArray:
	var rec := RI.TEAM_RECORD
	var out := teams.duplicate()
	if out.is_empty() or out.size() >= room * rec:
		return out
	var first := out.size() / rec
	out.resize(room * rec)
	for slot in range(first, room):
		var base := slot * rec
		for i in 25:
			out.encode_s32(base + 0x4c + i * 4, -1)
		for i in 3:
			out.encode_s32(base + 0xb0 + i * 4, -1)
		for i in 0x30:
			out[base + 0xbc + i] = 0x64
		for i in 12:
			out[base + 0x2dc + i] = NI.NEUTRAL_FACTORS[i]
	return out

## the database used by the Exhibition team columns when a set is selected; null when this game does not
## have the set (never another one in its place)
static func exhibition_database(set_index: int) -> Database:
	var db: Database = null
	if is_generated_index(set_index):
		var s := current_sources(set_index)
		db = _open(s)
		if db != null:
			db.edited = ["TEAMS", "KEY", "ATT"].any(func(n: String) -> bool: return s[n] != RosterPacks.of(set_index).data[n])
	elif set_index == ORIGINAL:
		var gf := _game_files()
		if gf != null:
			db = Database.open(gf.read_raw("teams.db"), gf.read_raw("key.db"), gf.read_raw("att.db"))
	if db != null:
		db.roster_set = set_index
	return db

static func _open(s: Dictionary) -> Database:
	return Database.open(s.get("TEAMS", PackedByteArray()), s.get("KEY", PackedByteArray()), s.get("ATT", PackedByteArray()))

## the teams of a pack as they came with it, the same on every computer that has it: for online play
static func pack_database(set_index: int) -> Database:
	var db := _open(set_sources(set_index))
	if db != null:
		db.roster_set = set_index
	return db

## a league's own database, whose teams know the sets they came from
static func league_database(l: League) -> Database:
	var db := Database.open(l.file("TEAMS"), l.file("KEY"), l.file("ATT"))
	if db != null:
		for t in db.team_count():
			db.sources[t] = source_team(l, t)
	return db

## autoload lookup without naming the GameFiles global: scripts that are
## compiled before the autoloads exist (the headless test runner) still parse
static func _game_files() -> Node:
	var tree := Engine.get_main_loop() as SceneTree
	if tree != null:
		var node := tree.root.get_node_or_null("GameFiles")
		if node != null and node.available():
			return node
	# Headless test scripts have no autoload instance yet.  A local handle
	# with the repository game directory is enough for the read-only source
	# lookups; it is never added to the tree and never writes user data.
	var script = load("res://autoload/GameFiles.gd")
	if script == null:
		return null
	var gf = script.new()
	var dir: String = script.repository_game_dir()
	if dir != "":
		gf.set_game_dir(dir, false)
	return gf

## the installation/original seven files without depending on LeagueScreens,
## whose class script can be compiled before the GameFiles autoload exists in
## the headless test runner.  Original falls back only to the installation
## .db, never to a user://data overlay.
static func _base_sources(use_org: bool) -> Dictionary:
	var out := {}
	var gf := _game_files()
	if gf == null:
		return out
	for n in League.FILES:
		var base: String = str(n).to_lower()
		var d: PackedByteArray
		if use_org:
			d = gf.read_original(base + ".org")
			if d.is_empty():
				d = gf.read_original(base + ".db")
		else:
			d = gf.read_raw(base + ".db")
		out[n] = d
	return out

## Teams offered by the mixed-set setup: every team of every set,
## with the set suffix so equal city names are unambiguous. `idx` is only a
## unique selector key; SetupRun allocates the league's destination slots.
static func mixed_team_entries() -> Array:
	var out: Array = []
	for set_index: int in installed():
		var tag := "94-95" if set_index == ORIGINAL else RosterPacks.of(set_index).short
		var db := exhibition_database(set_index)
		if db == null:
			continue
		for t in db.team_count():
			var info := db.load_team(t)
			if info == null:
				continue
			out.append({"idx": set_index * 100 + t, "set": set_index, "src": t,
				"name": "%s (%s)" % [info.city, tag]})
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return str(a["name"]) < str(b["name"]))
	return out

## Build a league source dictionary for a mixed Custom field. `source_map` maps
## each destination league slot (0 to League.MAX_TEAMS - 1) to {set, src}; every selected team's
## TEAMS/KEY/ATT/CAREER/SEASON records are copied into that slot with new KEY
## offsets, so league edits cannot touch either source database. {} when a team's set or its place in it
## is not there: a league must not begin with another team in its place.
static func mixed_league_sources(source_map: Dictionary, use_org: bool) -> Dictionary:
	var base := _base_sources(use_org)
	var out := {}
	for n in League.FILES:
		out[n] = (base.get(n, PackedByteArray()) as PackedByteArray).duplicate()
	var srcs := {}
	var teams: PackedByteArray = out.get("TEAMS", PackedByteArray())
	var key: PackedByteArray = out.get("KEY", PackedByteArray())
	var att: PackedByteArray = out.get("ATT", PackedByteArray())
	var career: PackedByteArray = out.get("CAREER", PackedByteArray())
	var season: PackedByteArray = out.get("SEASON", PackedByteArray())
	var carteams: PackedByteArray = out.get("CARTEAMS", PackedByteArray())
	var rset := PackedByteArray([0])
	var dests := source_map.keys()
	dests.sort()
	teams = _padded_league_teams(teams, maxi(28, int(dests[-1]) + 1 if not dests.is_empty() else 0))
	for dv in dests:
		var dest := int(dv)
		if dest < 0 or dest >= League.MAX_TEAMS:
			continue
		var sel: Dictionary = source_map[dv]
		var set_index := int(sel.get("roster_set", sel.get("set", ORIGINAL)))
		var src_i := int(sel.get("src", dest))
		if not srcs.has(set_index):
			srcs[set_index] = league_sources(league_set_of(set_index), use_org)
		var sd: Dictionary = srcs[set_index]
		var st: PackedByteArray = sd.get("TEAMS", PackedByteArray())
		var sk: PackedByteArray = sd.get("KEY", PackedByteArray())
		var sa: PackedByteArray = sd.get("ATT", PackedByteArray())
		var sc: PackedByteArray = sd.get("CAREER", PackedByteArray())
		var ss: PackedByteArray = sd.get("SEASON", PackedByteArray())
		var sbase := src_i * RI.TEAM_RECORD
		if src_i < 0 or sbase + RI.TEAM_RECORD > st.size():
			push_warning("mixed league: no team %d in roster set %d" % [src_i, set_index])
			return {}
		var dbase := dest * RI.TEAM_RECORD
		for i in RI.TEAM_RECORD:
			teams[dbase + i] = st[sbase + i]
		for slot in 28:
			var soff := 0x4c + slot * 4 if slot < 25 else 0xb0 + (slot - 25) * 4
			var src_key := st.decode_s32(sbase + soff)
			if src_key < 0 or src_key + RI.KEY_RECORD > sk.size():
				teams.encode_s32(dbase + soff, -1)
				continue
			var new_key := key.size()
			key.append_array(sk.slice(src_key, src_key + RI.KEY_RECORD))
			var src_att := sk.decode_s32(src_key + 0x24)
			var att_len := 0x10 if slot >= 25 else 0x14
			if src_att >= 0 and src_att + att_len <= sa.size():
				var new_att := att.size()
				att.append_array(sa.slice(src_att, src_att + att_len))
				key.encode_s32(new_key + 0x24, new_att)
			else:
				key.encode_s32(new_key + 0x24, -1)
			var src_c := sk.decode_s32(src_key + 0x28)
			var c_len := GOALIE_RECORD if slot >= 25 else RI.CAREER_RECORD
			if src_c >= 0 and src_c + c_len <= sc.size():
				var new_c := career.size()
				career.append_array(sc.slice(src_c, src_c + c_len))
				key.encode_s32(new_key + 0x28, new_c)
			else:
				key.encode_s32(new_key + 0x28, -1)
			var src_s := sk.decode_s32(src_key + 0x2c)
			var s_len := GOALIE_RECORD if slot >= 25 else RI.SEASON_RECORD
			if src_s >= 0 and src_s + s_len <= ss.size():
				var new_s := season.size()
				season.append_array(ss.slice(src_s, src_s + s_len))
				key.encode_s32(new_key + 0x2c, new_s)
			else:
				key.encode_s32(new_key + 0x2c, -1)
			teams.encode_s32(dbase + soff, new_key)
		var cs := src_i * 0x4c
		var cd := dest * 0x4c
		if cs + 0x4c <= ((sd.get("CARTEAMS", PackedByteArray()) as PackedByteArray).size()) \
				and cd + 0x4c <= carteams.size():
			var sca: PackedByteArray = sd.get("CARTEAMS", PackedByteArray())
			for i in 0x4c:
				carteams[cd + i] = sca[cs + i]
		rset.append(dest)
		rset.append(set_index)
		rset.append(src_i)
	rset[0] = (rset.size() - 1) / 3
	out["TEAMS"] = teams
	out["KEY"] = key
	out["ATT"] = att
	out["CAREER"] = career
	out["SEASON"] = season
	out["CARTEAMS"] = carteams
	out["RSET"] = rset
	return out

## the source set/slot of a league team: the explicit RSET sidecar, otherwise (one set, made before
## 2027) the set identity detected from the copied team records.
static func source_team(l, team: int) -> Dictionary:
	if l != null:
		var b: PackedByteArray = (l as League).file("RSET")
		if b.size() >= 1:
			var n := int(b[0])
			if b.size() == 1 + 3 * n:
				for i in n:
					var at := 1 + i * 3
					if int(b[at]) == team:
						return {"set": int(b[at + 1]), "idx": int(b[at + 2])}
	var teams: PackedByteArray = (l as League).file("TEAMS") if l != null else PackedByteArray()
	return {"set": set_of_bytes(teams), "idx": team}

## For a league's file: which packs the numbers of its RSET mean that only this computer gave, as they may be
## others elsewhere, or once what this computer remembers is lost. Empty without any.
static func note_sets(rset: PackedByteArray) -> PackedByteArray:
	var out := {}
	for at in range(2, rset.size(), 3):
		var number := int(rset[at])
		var span: Array = PackBuild.rules().set_numbers.own      # as to_wire, but a pack that is not here is noted too
		if number >= span[0] and number <= span[1] and RosterPacks.is_id(set_id(number)):
			out[str(number)] = {"id": set_id(number), "name": roster_set_name(number)}
	return JSON.stringify(out).to_utf8_buffer() if not out.is_empty() else PackedByteArray()

## The RSET of a league file with the numbers that its packs have here
static func renumber(rset: PackedByteArray, noted: PackedByteArray) -> PackedByteArray:
	var json := JSON.new()
	if noted.is_empty() or json.parse(noted.get_string_from_utf8()) != OK or not json.data is Dictionary:
		return rset
	var out := rset.duplicate()
	for at in range(2, rset.size(), 3):
		var row = json.data.get(str(int(rset[at])))
		if row is Dictionary and row.get("id") is String and row.get("name") is String and RosterPacks.is_id(row.id) and row.name.length() <= 32:
			var number: int = from_wire(row.id)
			number = number if number != MISSING else RosterPacks.number_for(row.id, row.name)
			out[at] = number if number > 0 else MISSING
	return out

static func appearance_league(l, team: int) -> Array:
	var s := source_team(l, team)
	return appearance(int(s["idx"]), int(s["set"]))

static func logo_index_league(l, team: int) -> int:
	return int(appearance_league(l, team)[0])

static func palette_index_league(l, team: int) -> int:
	return int(appearance_league(l, team)[1])

static func _abbrevs(teams: PackedByteArray, count: int) -> Array:
	var out: Array = []
	for i in mini(count, teams.size() / 0x2e8):
		out.append(Database.cstring(teams, i * 0x2e8, 5))
	return out

## the set whose records these TEAMS.DB bytes carry.  Leagues say it themselves in
## their RSET sidecar; this fallback is for one of a single set from before 2027.
static func set_of_bytes(teams: PackedByteArray) -> int:
	var have := _abbrevs(teams, 28)
	for pack: RosterPacks.Pack in RosterPacks.all().values():
		var codes := pack.codes.slice(0, 28)
		if have.slice(0, codes.size()) == codes:
			return pack.number
	for n: int in RESERVED:
		var codes: Array = RESERVED[n].get("codes", [])
		if not codes.is_empty() and have.slice(0, codes.size()) == codes:
			return n
		if have.size() == 28 and have.any(func(code): return code in RESERVED[n].get("any", [])):
			return n
	for n: int in RosterPacks.removed():
		var codes: Array = RosterPacks.removed()[n].codes.slice(0, 28)
		if not codes.is_empty() and have.slice(0, codes.size()) == codes:
			return n
	return ORIGINAL

static func is_generated_league(l) -> bool:
	return l != null and is_generated_index(set_of_bytes((l as League).file("TEAMS")))

## The set of a team info when no setup/source field is available.  VAN, WSH
## and WPG exist in both the original and the NHL 26-27 set, so callers that
## know the selected set must pass it instead of relying on the abbreviation.
static func set_for_info(info) -> int:
	if info == null:
		return ORIGINAL
	var a := str(info.abbrev)
	for pack: RosterPacks.Pack in RosterPacks.all().values():
		var at := pack.codes.find(a)
		if at >= 0 and pack.teams[at].original < 0:
			return pack.number
	return ORIGINAL

static func is_generated_info(info) -> bool:
	return is_generated_index(set_for_info(info))

## The names of the packs that the league's teams come from and that are not here
static func missing_packs(l: League) -> Array:
	var out := []
	for t in l.file("TEAMS").size() / RI.TEAM_RECORD:
		var s := int(source_team(l, t)["set"])
		if not is_known(s) and not roster_set_name(s) in out:
			out.append(roster_set_name(s))
	return out

## [logo index of the original game or -1, palette index in palette_files] for a team in a set. Safe for
## the original set (identity mapping); a team of a set this game does not have is grey, without a logo.
static func appearance(team: int, set_value) -> Array:
	var set_index := int(set_value)
	if set_index == ORIGINAL:
		return [team, team]
	var pack := RosterPacks.of(set_index)
	if pack == null:
		return [-1, GENERIC_PALETTE]
	var at := clampi(team, 0, pack.teams.size() - 1)
	return [pack.teams[at].original, pack.palettes[at]]

static func logo_index(team: int, set_value) -> int:
	return int(appearance(team, set_value)[0])

static func palette_index(team: int, set_value) -> int:
	return int(appearance(team, set_value)[1])

## The home/away palette files with those of the packs after the 28 original records: the generic grey
## one at 28, then every pack's own (RosterPacks.palettes). A club of the original game reads its record
## from the game files, often from the other side: NHL 94-95 wears white at home and today's clubs dark.
static func palette_files(homepals: PackedByteArray, awaypals: PackedByteArray,
		generated: bool) -> Array:
	if not generated:
		return [homepals, awaypals]
	var h := homepals.duplicate()
	var a := awaypals.duplicate()
	h.append_array(_generic_palette_record(false))
	a.append_array(_generic_palette_record(true))
	for pack: RosterPacks.Pack in RosterPacks.all().values():
		var own := 0
		for team: Dictionary in pack.teams:
			if team.original < 0:
				h.append_array(_palette_record_at(pack.data["HOME"], own, false))
				a.append_array(_palette_record_at(pack.data["AWAY"], own, true))
				own += 1
			elif team.swap:
				h.append_array(_palette_record_at(awaypals, team.original, true))
				a.append_array(_palette_record_at(homepals, team.original, false))
	for pack: RosterPacks.Pack in GuestTeam.packs.values():       # one team each
		var team: Dictionary = pack.teams[-1]
		if team.original >= 0 and not team.swap:
			continue
		pack.palettes[-1] = h.size() / PALETTE_RECORD
		h.append_array(_palette_record_at(awaypals, team.original, true) if team.swap else _palette_record_at(pack.data["HOME"], 0, false))
		a.append_array(_palette_record_at(homepals, team.original, false) if team.swap else _palette_record_at(pack.data["AWAY"], 0, true))
	return [h, a]

## one 0x1c0-byte palette record at `index`, or a neutral grey record when the
## source file is missing or too short for that index.
static func _palette_record_at(data: PackedByteArray, index: int, away: bool) -> PackedByteArray:
	var at := index * PALETTE_RECORD
	if index >= 0 and data.size() >= at + PALETTE_RECORD:
		return data.slice(at, at + PALETTE_RECORD)
	return _generic_palette_record(away)

## a neutral grey jersey palette: the 64 colour entries are a grey ramp and
## the 256 byte remap is the identity table, so sprites keep their shading but
## carry no club colours.
static func _generic_palette_record(away: bool) -> PackedByteArray:
	var rec := PackedByteArray()
	rec.resize(0x1c0)
	for i in 64:
		var v := 8 + (i % 8) * 6
		if away:
			v = 6 + (i % 8) * 5
		rec[i * 3] = v
		rec[i * 3 + 1] = v
		rec[i * 3 + 2] = v
	for i in 0x100:
		rec[0xc0 + i] = i
	return rec
