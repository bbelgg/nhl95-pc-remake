class_name LinePresets
extends RefCounted
## Shared line-preset model for the Exhibition editor (FrontMenu/ExLineEdit)
## and the in-game editor (FrontEnd/PauseMenu/InGameEdit): the three options
## both editors expose (Use Original Lines, Use Default Lines, Save As
## Default Lines) with one set of rules.
##
## Semantics (both editors):
## - Use Original Lines loads the pristine install formation of the team
##   (TEAMS.DB as installed, never the user copy in user://data). It is
##   independent of any saved default and never overwrites one.
## - Use Default Lines loads the formation previously stored with Save As
##   Default Lines for that team, reconstructed against the current roster.
##   With no saved default the load refuses (empty table); callers leave the
##   working table untouched instead of substituting something else.
## - Save As Default Lines stores the current working table for that team
##   (overwriting any previous default) without touching the original.
##
## Storage: one ConfigFile at user://data/line_defaults.cfg (outside source
## control, next to the user://data database copies), one section per team of
## each roster set (where the team is from, also in a league). Until 2026-12-31
## the section was the team's place alone, the same for every set: such lines
## are used for the team whose players they name.
## Each slot stores the roster index plus a stable player identity
## (last|first|number|position, never a transient sim entity id). Loads
## resolve every slot against the current roster: an index whose player still
## matches keeps it, a moved player is found by identity, an unresolvable
## slot falls back to the original table's value there. Missing, malformed
## or out-of-range data refuses safely (empty table).
##
## Writes happen only on Save As Default Lines (user action); opening a menu
## or starting a game never writes. path_override is a test seam: tests point
## it at a scratch file so the real user data is never touched.

const SafeFile := preload("res://loaders/SafeFile.gd")
const TABLE_SIZE := 0x30
const RECORD_SIZE := 0x2e8
const LINES_OFF := 0xbc
const DEFAULTS_PATH := "user://data/line_defaults.cfg"
const EMPTY_SLOT := 100

static var path_override := ""

static func path() -> String:
	return path_override if path_override != "" else DEFAULTS_PATH

## the section of a team: its roster set and its place there (Database.TeamInfo), of NHL 94-95 the place
static func section(team_id: int, info: Database.TeamInfo = null) -> String:
	if info == null or info.roster_set < 0:
		return "team_%d" % team_id
	if info.roster_set == RosterSets.ORIGINAL:
		return "team_%d" % info.source
	return "set_%s_team_%d" % [RosterSets.set_id(info.roster_set), info.source]

## the game-files handle for pristine reads: the configured singleton when
## reachable from the node, else a fresh handle (user://data only, like
## BoxScore._gfiles, so headless tests still run)
static func game_files(from: Node) -> Node:
	if from != null:
		var t := from.get_tree()
		if t != null and t.root.has_node("GameFiles"):
			return t.root.get_node("GameFiles")
	var GFScript := load("res://autoload/GameFiles.gd")
	return GFScript.new() if GFScript != null else null

## the pristine install TEAMS.DB bytes through a game-files handle (empty
## when unavailable; callers fall back to the synthetic default table)
static func install_bytes(gf: Node) -> PackedByteArray:
	if gf != null and gf.has_method("read_original"):
		return gf.read_original("teams.db")
	return PackedByteArray()

## the original formation of a team from pristine install bytes; the
## synthetic default table when they are missing or short
static func original_table(team_id: int, install_teams: PackedByteArray) -> PackedByteArray:
	var at := team_id * RECORD_SIZE + LINES_OFF
	if team_id >= 0 and install_teams.size() >= at + TABLE_SIZE:
		return install_teams.slice(at, at + TABLE_SIZE)
	return Lines.default_line_table()

## the original formation of a team in a match or a league: its own roster set's
static func original_of(info: Database.TeamInfo, gf: Node) -> PackedByteArray:
	if not RosterSets.is_known(info.roster_set):
		return original_table(info.index, install_bytes(gf))
	if info.roster_set == RosterSets.ORIGINAL:
		return original_table(info.source, install_bytes(gf))
	return original_table(info.source, RosterSets.set_sources(info.roster_set)["TEAMS"])

## stable identity of a roster player for the saved data
static func ident_of(p: Database.Player) -> String:
	if p == null:
		return ""
	return "%s|%s|%d|%s" % [p.last, p.first, p.number, p.position]

## identity -> roster index over the current team info
static func _ident_map(info: Database.TeamInfo) -> Dictionary:
	var out := {}
	if info == null:
		return out
	for r in 28:
		var p := info.player(r)
		if p != null:
			out[ident_of(p)] = r
	return out

## a stored slot is well-formed: a roster index or the empty marker
static func _slot_ok(s: Variant) -> bool:
	return s is int and ((s >= 0 and s < 28) or s == EMPTY_SLOT)

## Save/overwrite the working table as the team's default. Stores the full
## 0x30 table (forward lines, defensive pairs and every other assignment the
## editors represent, including the scratch tail the candidates draw from).
## False when the team or table is unusable or the file cannot be written.
static func save_default(team_id: int, lt: PackedByteArray, info: Database.TeamInfo) -> bool:
	if team_id < 0 or lt.size() < 0x28:
		return false
	var slots: Array = []
	var names: Array = []
	for i in TABLE_SIZE:
		var r := int(lt[i]) if i < lt.size() else EMPTY_SLOT
		if r < 0 or (r >= 28 and r != EMPTY_SLOT):
			r = EMPTY_SLOT
		slots.append(r)
		var nm := ""
		if r >= 0 and r < 28 and info != null:
			nm = ident_of(info.player(r))
		names.append(nm)
	var cfg := ConfigFile.new()
	cfg.load(path())
	var sec := section(team_id, info)
	cfg.set_value(sec, "version", 1)
	cfg.set_value(sec, "slots", slots)
	cfg.set_value(sec, "names", names)
	return SafeFile.write(path(), cfg.encode_to_text().to_utf8_buffer())

## raw stored entry of a team (unvalidated): {} when missing, or when it was
## stored without its set and names another team's players
static func _entry(team_id: int, info: Database.TeamInfo = null) -> Dictionary:
	var cfg := ConfigFile.new()
	if cfg.load(path()) != OK:
		return {}
	for sec: String in [section(team_id, info), section(team_id)]:
		if not cfg.has_section(sec):
			continue
		var e := {
			"slots": cfg.get_value(sec, "slots", []),
			"names": cfg.get_value(sec, "names", []),
		}
		if sec.begins_with("set_") or _names_team(e["names"], info):
			return e
	return {}

## at least half of the players named are in the team
static func _names_team(names: Array, info: Database.TeamInfo) -> bool:
	if info == null:
		return true
	var here := _ident_map(info)
	var there := {}
	for n in names:
		if str(n) != "":
			there[str(n)] = here.has(str(n))
	return there.values().count(true) * 2 >= there.size()

## a saved default exists for the team and is well-formed (availability
## check; the roster itself is resolved only on load)
static func has_default(team_id: int, info: Database.TeamInfo = null) -> bool:
	var e := _entry(team_id, info)
	if e.is_empty():
		return false
	var slots: Array = e["slots"]
	var names: Array = e["names"]
	if slots.size() != TABLE_SIZE or names.size() != TABLE_SIZE:
		return false
	for s in slots:
		if not _slot_ok(s):
			return false
	return true

## resolve one stored slot against the current roster: the stored index when
## its player still matches, the roster holding the stored identity when the
## player moved, else the fallback (the original table's value there)
static func _resolve_slot(info: Database.TeamInfo, by_ident: Dictionary, r: int, nm: String, fallback: int) -> int:
	if r == EMPTY_SLOT:
		return EMPTY_SLOT
	if r >= 0 and r < 28 and nm != "" and info != null:
		var p := info.player(r)
		if p != null and ident_of(p) == nm:
			return r
	if nm != "" and by_ident.has(nm):
		return int(by_ident[nm])
	return fallback if fallback >= 0 and fallback < 28 else EMPTY_SLOT

## the saved default reconstructed against the current roster (full 0x30
## table), or an empty table when the team has no usable saved default.
## `original` is the pristine table used as the backstop for slots whose
## player is gone; pass an empty table to leave those slots empty instead.
static func load_default(team_id: int, info: Database.TeamInfo, original: PackedByteArray) -> PackedByteArray:
	var e := _entry(team_id, info)
	if e.is_empty():
		return PackedByteArray()
	var slots: Array = e["slots"]
	var names: Array = e["names"]
	if slots.size() != TABLE_SIZE or names.size() != TABLE_SIZE:
		return PackedByteArray()
	for s in slots:
		if not _slot_ok(s):
			return PackedByteArray()
	var by_ident := _ident_map(info)
	var out := PackedByteArray()
	out.resize(TABLE_SIZE)
	for i in TABLE_SIZE:
		var fb := int(original[i]) if i < original.size() else EMPTY_SLOT
		out[i] = _resolve_slot(info, by_ident, int(slots[i]), str(names[i]), fb)
	return out

## forget one team's saved default (test/maintenance helper)
static func clear_default(team_id: int) -> void:
	var cfg := ConfigFile.new()
	if cfg.load(path()) != OK:
		return
	if cfg.has_section(section(team_id)):
		cfg.erase_section(section(team_id))
		SafeFile.write(path(), cfg.encode_to_text().to_utf8_buffer())
