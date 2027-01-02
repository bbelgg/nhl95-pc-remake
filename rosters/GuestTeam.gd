class_name GuestTeam
extends RefCounted
## One team of a roster pack as text, so that it can be played online against somebody without the pack
## (docs/PACKS.md#online): what a match reads of it, its set's name and its colours. About 1,300 letters.
## Its faces and logos stay at home. On the other computer, and on the match server, it is a set of one
## team with a number of this run only. No menu lists that set, and nothing of it is stored.
##
## The text comes from somebody else's computer, so take() believes nothing: each value has its range, a
## line has players that are there, and a text that breaks one rule is no team at all. It is not packed, so
## it is never longer than it looks. wrap() reads its own text back and gives none that is not the same team.

const FORM := 1                    # of the text; another one is no team here
const FIRST := 1000                # the numbers of these sets: no pack has one as high
const MOST := 100                  # teams at a time: the one that was not asked for the longest goes first
const LETTERS := 1900              # of the text at most
const OPEN := 100                  # an empty place of the line table
const PLACES := 28                 # 25 skaters, 3 goalies
const KEY_RECORD := 0x34
const LEAST_SKATERS := 12
## First places of the units in the line table: lines, pairs, power plays, penalty killing, goalies, the two extra attackers
## (often the same man), scratched
const UNITS := [0, 3, 6, 9, 12, 14, 16, 18, 23, 28, 32, 36, 38, 39, 40, 48]
const NET := 36                    # the two places of the goalies
const MUST := [0, 1, 2, 3, 4, 5, 6, 7, 8, 12, 13, 14, 15, 16, 17, 36]      # never empty
const INTRO := 1                   # bits of the flags
const SWAP := 2
const KIT := 4
const GLOVES := 8

static var packs := {}             # number -> RosterPacks.Pack
static var _taken := {}            # [text, set, digest, team] -> number, -1 for what is no team
static var _wrapped := {}          # Vector2i(number, team) -> text
static var _asked := {}            # number -> when it was last asked for, by _turn
static var _turn := 0
static var _next := FIRST

static func of(number: int) -> RosterPacks.Pack:
	return packs.get(number)

## The packs changed: what was made from them is made again. A number is never used twice.
static func forget() -> void:
	packs = {}
	_taken = {}
	_wrapped = {}
	_asked = {}

# ---------------------------------------------------------------------------------------------
# out
# ---------------------------------------------------------------------------------------------

## The text of a team of a pack that is here, "" when it cannot be told (the other player then needs the pack)
static func wrap(number: int, team: int) -> String:
	var at := Vector2i(number, team)
	if not _wrapped.has(at):
		_wrapped[at] = _wrap(number, team)
	return _wrapped[at]

static func _wrap(number: int, team: int) -> String:
	var pack := RosterPacks.of(number)
	var db := RosterSets.pack_database(number) if pack != null else null
	var info := db.load_team(team) if db != null else null
	if info == null or number >= FIRST:
		return ""
	var row: Dictionary = pack.teams[team]
	var originals: Array = PackBuild.rules().originals
	var kit: Dictionary = pack.kits.get(row.code, {})
	if kit.is_empty() and row.original >= 0 and row.original < originals.size():       # those of `format` 1 go by the old club
		kit = pack.kits.get(originals[row.original], {})
	var out := PackedByteArray([FORM, int(pack.lineup_intro) * INTRO | int(row.swap) * SWAP | int(not kit.is_empty()) * KIT | int(kit.has("gloves")) * GLOVES,
		row.original + 1])
	for words: String in [pack.name, row.code, info.abbrev, info.city, info.name]:
		_put(out, words)
	out.append_array(info.line_table)
	out.append_array(info.factors)
	var here := 0
	for i in PLACES:
		here |= int(info.player(i) != null) << i
	for i in 4:
		out.append((here >> (i * 8)) & 255)
	for i in PLACES:
		var man := info.player(i)
		if man == null:
			continue
		out.append_array([man.number, man.position.unicode_at(0)])
		_put(out, man.first)
		_put(out, man.last)
		for b in range(0, man.ratings.size(), 2):
			if man.ratings[b] > 15 or man.ratings[b + 1] > 15:
				return ""
			out.append(man.ratings[b] << 4 | man.ratings[b + 1])
	if not kit.is_empty():
		out.append_array([maxi(0, _patterns().find(kit.get("stripe"))), maxi(0, _pads().find(kit.get("pads")))])
		for color: String in [kit.leather] + ([kit.gloves] if kit.has("gloves") else []) + kit.home + kit.road:
			var c := Color.html(color)
			out.append_array([c.r8, c.g8, c.b8])
	var text := Marshalls.raw_to_base64(out)
	var back := _read(text, team)
	if text.length() > LETTERS or back == null:
		return ""
	var again := Database.open(back.data["TEAMS"], back.data["KEY"], back.data["ATT"]).load_team(team)
	return text if facts(again) == facts(info) else ""

static func _put(out: PackedByteArray, words: String) -> void:
	out.append(words.length())
	for ch in words:
		out.append(ch.unicode_at(0) if ch.unicode_at(0) < 256 else 63)

static func _patterns() -> Array:
	return (PackBuild.rules().patterns + PackBuild.rules().club_patterns).map(func(n: String) -> String: return n.to_upper())

static func _pads() -> Array:
	return PackBuild.rules().pads.map(func(n: String) -> String: return n.to_upper())

## Everything that a match knows of a team, to compare two of them
static func facts(info: Database.TeamInfo) -> Array:
	var out := [info.index, info.abbrev, info.city, info.name, info.line_table, info.factors]
	for i in PLACES:
		var man := info.player(i)
		out.append([man.first, man.last, man.number, man.position, man.ratings] if man != null else [])
	return out

# ---------------------------------------------------------------------------------------------
# in
# ---------------------------------------------------------------------------------------------

## The number of the set of one team that a text makes, -1 when it makes none. `set_said` and `digest`: as the
## other computer names the pack. One that is here too, in another version, lends its faces and logos.
static func take(text: String, set_said, digest: String, team: int) -> int:
	if text.length() > LETTERS:
		return -1
	var key := [text, str(set_said), digest, team]
	if not _taken.has(key):
		var pack: RosterPacks.Pack = _read(text, team) if digest.length() == 16 and digest.is_valid_hex_number() else null
		if pack != null and packs.size() >= MOST:
			_drop(packs.keys().reduce(func(a: int, b: int) -> int: return a if _asked[a] < _asked[b] else b))
		for old: Array in _taken.keys() if _taken.size() > MOST * 3 else []:       # (somebody who sends one wrong text after the other)
			if _taken[old] < 0:
				_taken.erase(old)
		_taken[key] = -1
		if pack != null:
			pack.number = _next
			pack.digest = digest
			pack.tag = "GUEST%d" % _next
			pack.dir = "user://guest/"
			pack.id = set_said if set_said is String and RosterPacks.is_id(set_said) else "guest"
			for other: RosterPacks.Pack in RosterPacks.all().values():
				if other.id == set_said if set_said is String else (set_said is int or set_said is float) and other.number == int(set_said):
					pack.dir = other.dir
					pack.id = other.id
					pack.logos_also = other.tag
			_taken[key] = _next
			packs[_next] = pack
			_next += 1
	_turn += 1
	_asked[_taken[key]] = _turn
	return _taken[key]

static func _drop(number: int) -> void:
	packs.erase(number)
	_asked.erase(number)
	_taken.erase(_taken.find_key(number))

## What is left of a text while it is read. Past its end everything is 0 and `bad`.
class Reader:
	var bytes: PackedByteArray
	var at := 0
	var bad := false
	func _init(text: String) -> void:
		for ch in text:
			bad = bad or not ch in "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/="
		bad = bad or text.length() % 4 != 0 or text.is_empty() or "=" in text.left(-2)
		bytes = PackedByteArray() if bad else Marshalls.base64_to_raw(text)
	func take(n: int) -> PackedByteArray:
		if bad or at + n > bytes.size():
			bad = true
			var none := PackedByteArray()
			none.resize(n)
			return none
		at += n
		return bytes.slice(at - n, at)
	func one(most := 255) -> int:
		var v := take(1)[0]
		bad = bad or v > most
		return v
	## letters that can be seen, or spaces
	func words(most: int, least := 0) -> PackedByteArray:
		var n := one(most)
		var out := take(mini(n, most))
		bad = bad or n < least
		for b in out:
			bad = bad or b < 32 or (b > 126 and b < 160)
		return out
	func color() -> String:
		return take(3).hex_encode()

static func _read(text: String, team: int) -> RosterPacks.Pack:
	var from := Reader.new(text)
	if team < 0 or team >= RosterPacks.MOST_TEAMS or from.one() != FORM:
		return null
	var flags := from.one(INTRO | SWAP | KIT | GLOVES)
	var original := from.one(28) - 1
	var pack := RosterPacks.Pack.new()
	pack.format = RosterPacks.READABLE
	pack.name = from.words(32, 1).get_string_from_ascii()
	pack.short = pack.name
	pack.lineup_intro = flags & INTRO != 0
	var code := from.words(4, 1).get_string_from_ascii()
	from.bad = from.bad or not PackBuild.is_code(code) or (flags & SWAP != 0 and original < 0)
	var all := PackedByteArray()
	all.resize((team + 1) * RosterPacks.TEAM_RECORD)
	for t in team + 1:                 # those before it are only there so that it has its own place
		for i in PLACES:
			all.encode_s32(t * RosterPacks.TEAM_RECORD + 0x4c + i * 4, -1)
		pack.teams.append({"code": "", "original": -1, "swap": false})
		pack.palettes.append(RosterSets.GENERIC_PALETTE)
		pack.codes.append("")
	var at := team * RosterPacks.TEAM_RECORD
	_set_bytes(all, at, from.words(4, 1))
	_set_bytes(all, at + 5, from.words(21, 1))
	_set_bytes(all, at + 0x1a, from.words(13))
	var table := from.take(0x30)
	_set_bytes(all, at + 0xbc, table)
	_set_bytes(all, at + 0x2dc, from.take(4))
	for i in 4:
		from.bad = from.bad or all[at + 0x2dc + i] > 15
	var here := from.take(4).decode_u32(0)
	from.bad = from.bad or here >= 1 << PLACES
	var key := PackedByteArray()
	var att := PackedByteArray()
	for i in PLACES:
		if from.bad or not here & (1 << i):
			continue
		var goalie := i >= 25
		var k := key.size()
		key.resize(k + KEY_RECORD)
		all.encode_s32(at + 0x4c + i * 4, k)
		key[k] = team
		key[k + 1] = from.one(99)
		key[k + 2] = from.one()
		from.bad = from.bad or not char(key[k + 2]) in (["G"] if goalie else ["C", "L", "R", "D"])
		_set_bytes(key, k + 3, from.words(16))
		_set_bytes(key, k + 0x13, from.words(16))
		key.encode_s32(k + 0x24, att.size())
		for b in from.take(8 if goalie else 10):
			att.append_array([b >> 4, b & 15])
	if from.bad or not sound(table, here):
		return null
	var row := {"code": code, "original": original, "swap": flags & SWAP != 0}
	pack.teams[team] = row
	pack.codes[team] = Database.cstring(all, at, 5)
	pack.data = {"TEAMS": all, "KEY": key, "ATT": att, "CAREER": PackedByteArray(), "SEASON": PackedByteArray(),
		"HOME": PackedByteArray(), "AWAY": PackedByteArray()}
	if flags & KIT:
		var kit := {"stripe": _patterns()[from.one(_patterns().size() - 1) % _patterns().size()], "pads": _pads()[from.one(_pads().size() - 1) % _pads().size()], "leather": from.color()}
		if flags & GLOVES:
			kit["gloves"] = from.color()
		for side in ["home", "road"]:
			kit[side] = range(8).map(func(_i: int) -> String: return from.color())
		pack.kits[code] = kit
		if original < 0:
			pack.data["HOME"] = PackBuild.classic_colors(kit.home, 0)
			pack.data["AWAY"] = PackBuild.classic_colors(kit.road, 1)
	if from.bad or from.at != from.bytes.size():
		return null
	if original >= 0 and not row.swap:
		pack.palettes[team] = original
	return pack

static func _set_bytes(to: PackedByteArray, at: int, bytes: PackedByteArray) -> void:
	for i in bytes.size():
		to[at + i] = bytes[i]

## Can a match be played with these lines? `here`: a bit for each player who is there
static func sound(table: PackedByteArray, here: int) -> bool:
	var skaters := 0
	for i in 25:
		skaters += (here >> i) & 1
	if skaters < LEAST_SKATERS:
		return false
	for u in UNITS.size() - 1:
		var seen := {}
		for i in range(UNITS[u], UNITS[u + 1]):
			var r := table[i]
			if r == OPEN and not i in MUST:
				continue
			if r >= PLACES or not here & (1 << r) or seen.has(r) or (i < UNITS[-2] and (r >= 25) != (UNITS[u] == NET)):
				return false
			seen[r] = true
	# the scratched men are in no line, and enough are left
	var out := Array(table.slice(UNITS[-2])).filter(func(r: int) -> bool: return r != OPEN)
	return skaters - out.filter(func(r: int) -> bool: return r < 25).size() >= LEAST_SKATERS \
		and not out.any(func(r: int) -> bool: return table.slice(0, UNITS[-2]).has(r))
