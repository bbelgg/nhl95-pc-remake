class_name CentralRegistryModel
extends RefCounted

const RosterStoreScript := preload("res://rosters/RosterStore.gd")
const FILE_NAMES := ["TEAMS", "KEY", "ATT", "CAREER", "SEASON"]
const KEY_RECORD := 0x34
const TEAM_RECORD := 0x2e8
const FREE_AGENT := 0xff
const TOMBSTONE := 0xfe
const FREE_AGENT_LIMIT := 30
const NO_TEAM := -1
const GOALIE_POSITION := 0x47
const MODE_CURRENT := 0
const MODE_ORIGINAL := 1
const MODE_NAMES := ["Current", "Original"]
const NAME_SIZE := 15
const SKATER_POSITIONS := ["C", "L", "R", "D"]
const GOALIE_POSITIONS := ["G"]
## The player card's ratings (StatsScreens.player_card_screen): the ATT.DB byte
## of each label and the original ratings editor's value bounds.  Hand values
## are 0 = right, 1 = left; every other value is shown as (raw + 5) * 5.
const SKATER_ATTRIBUTE_NAMES := ["Shoots", "Speed", "Agility", "Weight",
	"Shot Power", "Checking", "StickHandling", "Accuracy", "Passing",
	"Offensive Awareness", "Defensive Awareness", "Aggressiveness",
	"Endurance", "Shoot/Pass Bias", "Faceoffs"]
const SKATER_ATTRIBUTE_INDEX := [0, 1, 2, 3, 4, 5, 6, 7, 9, 10, 11, 12, 13, 14, 19]
const SKATER_ATTRIBUTE_MIN := [0, 3, 3, 3, 3, 3, 3, 3, 3, 3, 3, 3, 3, 3, 3]
const SKATER_ATTRIBUTE_MAX := [1, 14, 14, 14, 14, 13, 11, 14, 14, 14, 14, 14, 14, 10, 14]
const GOALIE_ATTRIBUTE_NAMES := ["Glove Hand", "Glove Left", "Glove Right",
	"Stick Left", "Stick Right", "Puck Control", "Speed", "Agility", "Weight",
	"Offensive Awareness", "Defensive Awareness"]
const GOALIE_ATTRIBUTE_INDEX := [0, 1, 2, 3, 4, 5, 6, 7, 8, 10, 11]
const GOALIE_ATTRIBUTE_MIN := [0, 3, 3, 3, 3, 3, 3, 3, 3, 3, 3]
const GOALIE_ATTRIBUTE_MAX := [1, 14, 14, 14, 14, 12, 11, 14, 10, 14, 14]
const SKATER_DEFAULT_RATINGS := [1, 7, 7, 9, 7, 7, 7, 7, 7, 7, 7, 7, 7, 5, 7]
const GOALIE_DEFAULT_RATINGS := [1, 7, 7, 7, 7, 7, 7, 7, 7, 7, 7]

static func attribute_names(goalie: bool) -> Array:
	return GOALIE_ATTRIBUTE_NAMES if goalie else SKATER_ATTRIBUTE_NAMES

static func attribute_indexes(goalie: bool) -> Array:
	return GOALIE_ATTRIBUTE_INDEX if goalie else SKATER_ATTRIBUTE_INDEX

static func attribute_minimums(goalie: bool) -> Array:
	return GOALIE_ATTRIBUTE_MIN if goalie else SKATER_ATTRIBUTE_MIN

static func attribute_maximums(goalie: bool) -> Array:
	return GOALIE_ATTRIBUTE_MAX if goalie else SKATER_ATTRIBUTE_MAX

static func position_options(goalie: bool) -> Array:
	return GOALIE_POSITIONS if goalie else SKATER_POSITIONS

## The player card's display value of a raw ATT.DB rating.
static func rating_display(raw: int) -> int:
	return (raw + 5) * 5

## A display value as the raw ATT.DB rating, or -1 when it is not a value the
## card can show (the original editor only accepted multiples of five).
static func rating_raw(display: int) -> int:
	return (display / 5) - 5 if display % 5 == 0 else -1

static func attribute_label(goalie: bool, att_index: int) -> String:
	var idx := attribute_indexes(goalie)
	var at := idx.find(att_index)
	return str(attribute_names(goalie)[at]) if at >= 0 else ""

static func attribute_min(goalie: bool, att_index: int) -> int:
	var at := attribute_indexes(goalie).find(att_index)
	return int(attribute_minimums(goalie)[at]) if at >= 0 else -1

static func attribute_max(goalie: bool, att_index: int) -> int:
	var at := attribute_indexes(goalie).find(att_index)
	return int(attribute_maximums(goalie)[at]) if at >= 0 else -1

## A printable ASCII character the Central Registry name editor accepts.
## CONTROL characters and all non-ASCII codepoints are refused.
static func name_character_allowed(code: int) -> bool:
	return code >= 0x20 and code <= 0x7e

## A complete name made only of printable ASCII characters.
static func name_text_allowed(text: String) -> bool:
	for i in text.length():
		if not name_character_allowed(text.unicode_at(i)):
			return false
	return true

class SetData extends RefCounted:
	const FILE_NAMES := ["TEAMS", "KEY", "ATT", "CAREER", "SEASON"]
	const KEY_RECORD := 0x34
	const FREE_AGENT := 0xff
	const GOALIE_POSITION := 0x47

	var index: int
	var mode: int
	var name: String
	var files: Dictionary = {}
	var db: Database = null
	var team_count: int = 0
	var game_files: Node = null
	var _free_agents: Array = []
	var _free_agents_ready := false
	var _dirty := false
	var _clean_files: Dictionary = {}

	func _init(set_index: int, set_name: String, sources: Dictionary, set_mode: int = MODE_CURRENT,
			files_node: Node = null) -> void:
		index = set_index
		mode = set_mode
		name = set_name
		game_files = files_node
		for f in FILE_NAMES:
			files[f] = _bytes(sources, f)
		_rebuild()
		_remember_clean()

	static func _bytes(sources: Dictionary, file_name: String) -> PackedByteArray:
		for key in [file_name, file_name.to_lower(), file_name.to_upper()]:
			if sources.has(key):
				var value = sources[key]
				if value is PackedByteArray:
					return (value as PackedByteArray).duplicate()
		return PackedByteArray()

	func read_only() -> bool:
		return mode == MODE_ORIGINAL

	func database_name() -> String:
		return MODE_NAMES[clampi(mode, MODE_CURRENT, MODE_ORIGINAL)]

	func valid() -> bool:
		if db == null or team_count <= 0:
			return false
		for f in FILE_NAMES:
			if (files.get(f, PackedByteArray()) as PackedByteArray).is_empty():
				return false
		return true

	func editable() -> bool:
		return valid() and not read_only()

	func dirty() -> bool:
		return _dirty

	## A draft editor for one existing player.  The draft never touches the
	## databases until apply_player_edit(); Original and invalid sets return null.
	func player_edit(player: Database.Player) -> PlayerEdit:
		if not editable() or player == null:
			return null
		var edit := PlayerEdit.new(self, player)
		return edit if edit.valid() else null

	func apply_player_edit(edit: PlayerEdit) -> Dictionary:
		if edit == null or edit.data != self:
			return {"ok": false, "error": "That player does not belong to this roster set.",
				"dirty": _dirty}
		if read_only():
			return {"ok": false, "error": "Original roster databases are read-only.",
				"dirty": false}
		if not edit.changed():
			return {"ok": true, "error": "", "dirty": _dirty, "changed": false}
		var result := edit.write_files()
		if result["ok"]:
			_dirty = true
			_rebuild()
		result["dirty"] = _dirty
		result["changed"] = bool(result["ok"])
		return result

	func can_create_free_agent() -> bool:
		return editable() and _free_agent_count() < CentralRegistryModel.FREE_AGENT_LIMIT

	## A new free agent draft.  Original and invalid sets return null; the
	## draft is not in the databases until create_free_agent() saves it.
	func create_player(goalie: bool = false) -> PlayerCreate:
		if not editable():
			return null
		var create := PlayerCreate.new(self, goalie)
		return create if create.valid() else null

	## Append and persist a new free agent in one transaction.  The candidate
	## files are built from the current staged bytes, saved through
	## RosterStore.save_current(), and only installed in memory after success.
	## A failure leaves the current files, dirty flag and unrelated edits intact.
	func create_free_agent(create: PlayerCreate, game_files_override: Node = null,
			hooks: Dictionary = {}) -> Dictionary:
		if create == null or create.data != self:
			var wrong := RosterStoreScript._save_result(false,
				RosterStoreScript.SAVE_VALIDATION,
				"That player does not belong to this roster set.")
			wrong["dirty"] = _dirty
			wrong["changed"] = false
			return wrong
		if read_only():
			var denied := RosterStoreScript._save_result(false,
				RosterStoreScript.SAVE_VALIDATION,
				"Original roster databases are read-only.")
			denied["dirty"] = false
			denied["changed"] = false
			return denied
		if _free_agent_count() >= CentralRegistryModel.FREE_AGENT_LIMIT:
			var full := RosterStoreScript._save_result(false,
				RosterStoreScript.SAVE_VALIDATION,
				"The free agent list is full (30 players).")
			full["dirty"] = _dirty
			full["changed"] = false
			return full
		var built := create.build_files()
		if not built["ok"]:
			var invalid := RosterStoreScript._save_result(false,
				RosterStoreScript.SAVE_VALIDATION, str(built["error"]))
			invalid["dirty"] = _dirty
			invalid["changed"] = false
			return invalid
		var candidate: Dictionary = built["files"]
		var gf: Node = game_files_override if game_files_override != null else game_files
		var result: Dictionary = RosterStoreScript.save_current(index, candidate, gf, hooks)
		result["changed"] = false
		if result["ok"]:
			for f in FILE_NAMES:
				files[f] = (candidate[f] as PackedByteArray).duplicate()
			_dirty = false
			_reload_after_save(gf)
			result["dirty"] = false
			result["changed"] = true
			result["key"] = int(built["key"])
		else:
			result["dirty"] = _dirty
		return result

	## Validate a transfer without changing memory or disk.  A team value of
	## NO_TEAM means the Free Agents list.  The TEAMS slot arrays decide team
	## membership; KEY +0 may be stale and is not used to find the player.
	func transfer_check(source_team: int, player: Database.Player,
			destination_team: int) -> Dictionary:
		if read_only():
			return _transfer_error("Original roster databases are read-only.")
		if not editable():
			return _transfer_error("That roster set is unavailable.")
		if player == null:
			return _transfer_error("No player is selected.")
		var key_bytes: PackedByteArray = files["KEY"]
		if player.key < 0 or player.key % KEY_RECORD != 0 \
				or player.key + KEY_RECORD > key_bytes.size():
			return _transfer_error("The player record is not in this roster database.")
		if key_bytes[player.key] == CentralRegistryModel.TOMBSTONE:
			return _transfer_error("That player has been deleted.")
		var source_slot := -1
		if source_team == CentralRegistryModel.NO_TEAM:
			if key_bytes[player.key] != FREE_AGENT:
				return _transfer_error("The selected player is not in the Free Agents list.")
		else:
			if source_team < 0 or source_team >= team_count:
				return _transfer_error("Select a valid source team.")
			source_slot = _find_team_slot(source_team, player.key)
			if source_slot < 0:
				return _transfer_error("The selected player is not on the source team.")
		if destination_team == source_team:
			if destination_team == CentralRegistryModel.NO_TEAM:
				return _transfer_error("Choose a team destination.")
			return _transfer_error("The source and destination teams are the same.")
		if destination_team < CentralRegistryModel.NO_TEAM or destination_team >= team_count:
			return _transfer_error("Select a valid destination team.")
		var goalie := key_bytes[player.key + 2] == GOALIE_POSITION
		if source_slot >= 25:
			goalie = true
		elif source_slot >= 0:
			goalie = false
		if destination_team == CentralRegistryModel.NO_TEAM:
			if _free_agent_count() >= CentralRegistryModel.FREE_AGENT_LIMIT:
				return _transfer_error("The free agent list is full (30 players).")
			return {"ok": true, "error": "", "goalie": goalie,
				"source_slot": source_slot, "destination_slot": -1,
				"player_key": player.key}
		var destination_slot := _first_free_slot(destination_team, goalie)
		if destination_slot < 0:
			var kind := "goalie" if goalie else "skater"
			return _transfer_error("The destination team has no open %s slot." % kind)
		var number := key_bytes[player.key + 1]
		for slot in 28:
			var other_key := _team_slot(destination_team, slot)
			if other_key < 0 or other_key + 1 >= key_bytes.size():
				continue
			if key_bytes[other_key + 1] != number:
				continue
			var name := Database.cstring(key_bytes, other_key + 0x13, 16)
			if name == "":
				name = Database.cstring(key_bytes, other_key + 3, 16)
			return _transfer_error(
				"Jersey number %d is already used by %s; edit the number before transferring."
				% [number, name])
		return {"ok": true, "error": "", "goalie": goalie,
			"source_slot": source_slot, "destination_slot": destination_slot,
			"player_key": player.key}

	## Move one player between a team and either another team or Free Agents.
	## All mutations happen in candidate copies and are installed only after
	## RosterStore.save_current() succeeds.
	func transfer_player(source_team: int, player: Database.Player,
			destination_team: int, game_files_override: Node = null,
			hooks: Dictionary = {}) -> Dictionary:
		var check := transfer_check(source_team, player, destination_team)
		if not bool(check["ok"]):
			var invalid := RosterStoreScript._save_result(false,
				RosterStoreScript.SAVE_VALIDATION, str(check["error"]))
			invalid["dirty"] = _dirty
			invalid["changed"] = false
			return invalid
		var candidate: Dictionary = {}
		for f in FILE_NAMES:
			candidate[f] = (files[f] as PackedByteArray).duplicate()
		var teams: PackedByteArray = candidate["TEAMS"]
		var key_bytes: PackedByteArray = candidate["KEY"]
		var source_slot := int(check["source_slot"])
		var destination_slot := int(check["destination_slot"])
		var player_key := int(check["player_key"])
		if source_team != CentralRegistryModel.NO_TEAM:
			teams.encode_s32(source_team * TEAM_RECORD + 0x4c + source_slot * 4, -1)
			_clear_source_lines(teams, source_team, source_slot)
		if destination_team != CentralRegistryModel.NO_TEAM:
			teams.encode_s32(destination_team * TEAM_RECORD + 0x4c + destination_slot * 4,
				player_key)
		key_bytes[player_key] = destination_team if destination_team != CentralRegistryModel.NO_TEAM \
			else FREE_AGENT
		candidate["TEAMS"] = teams
		candidate["KEY"] = key_bytes
		var gf: Node = game_files_override if game_files_override != null else game_files
		var result: Dictionary = RosterStoreScript.save_current(index, candidate, gf, hooks)
		result["changed"] = false
		if result["ok"]:
			for f in FILE_NAMES:
				files[f] = (candidate[f] as PackedByteArray).duplicate()
			_dirty = false
			_reload_after_save(gf)
			result["dirty"] = false
			result["changed"] = true
			result["goalie"] = bool(check["goalie"])
			result["source_slot"] = source_slot
			result["destination_slot"] = destination_slot
			result["player_key"] = player_key
		else:
			result["dirty"] = _dirty
		return result

	static func _transfer_error(message: String) -> Dictionary:
		return {"ok": false, "error": message, "goalie": false,
			"source_slot": -1, "destination_slot": -1, "player_key": -1}

	func delete_check(player: Database.Player) -> Dictionary:
		if read_only():
			return _delete_error("Original roster databases are read-only.")
		if not editable():
			return _delete_error("That roster set is unavailable.")
		if player == null:
			return _delete_error("No player is selected.")
		var key_bytes: PackedByteArray = files["KEY"]
		var key := player.key
		if key < 0 or key % KEY_RECORD != 0 or key + KEY_RECORD > key_bytes.size():
			return _delete_error("The player record is not in this roster database.")
		if key_bytes[key] == CentralRegistryModel.TOMBSTONE:
			return _delete_error("That player has already been deleted.")
		if key_bytes[key] != FREE_AGENT:
			return _delete_error("The selected player is not in the Free Agents list.")
		for team_index in team_count:
			for slot in 28:
				if _team_slot(team_index, slot) == key:
					return _delete_error("That player is still on a team roster.")
		if not _player_matches_key(player, key_bytes, key):
			return _delete_error("The selected player is not in the Free Agents list.")
		return {"ok": true, "error": "", "player_key": key}

	func delete_free_agent(player: Database.Player, game_files_override: Node = null,
			hooks: Dictionary = {}) -> Dictionary:
		var check := delete_check(player)
		if not bool(check["ok"]):
			var invalid := RosterStoreScript._save_result(false,
				RosterStoreScript.SAVE_VALIDATION, str(check["error"]))
			invalid["dirty"] = _dirty
			invalid["changed"] = false
			invalid["player_key"] = -1
			invalid["free_agent_count"] = _free_agent_count()
			return invalid
		var candidate: Dictionary = {}
		for f in FILE_NAMES:
			candidate[f] = (files[f] as PackedByteArray).duplicate()
		var key_bytes: PackedByteArray = candidate["KEY"]
		var player_key := int(check["player_key"])
		key_bytes[player_key] = CentralRegistryModel.TOMBSTONE
		candidate["KEY"] = key_bytes
		var gf: Node = game_files_override if game_files_override != null else game_files
		var result: Dictionary = RosterStoreScript.save_current(index, candidate, gf, hooks)
		result["changed"] = false
		if result["ok"]:
			for f in FILE_NAMES:
				files[f] = (candidate[f] as PackedByteArray).duplicate()
			_dirty = false
			_reload_after_save(gf)
			result["dirty"] = false
			result["changed"] = true
			result["player_key"] = player_key
			result["player_name"] = player.full_name()
			result["first"] = player.first
			result["last"] = player.last
			result["number"] = player.number
			result["free_agent_count"] = _free_agent_count()
		else:
			result["dirty"] = _dirty
			result["player_key"] = player_key
			result["free_agent_count"] = _free_agent_count()
		return result

	static func _delete_error(message: String) -> Dictionary:
		return {"ok": false, "error": message, "player_key": -1,
			"free_agent_count": 0}

	static func _player_matches_key(player: Database.Player, key_bytes: PackedByteArray,
			key: int) -> bool:
		return player.number == key_bytes[key + 1] \
			and player.position == char(key_bytes[key + 2]) \
			and player.first == Database.cstring(key_bytes, key + 3, 16) \
			and player.last == Database.cstring(key_bytes, key + 0x13, 16) \
			and player.goalie == (key_bytes[key + 2] == GOALIE_POSITION)

	## The team that has the player, or FREE_AGENT. By the teams' lists: in some packs the players' own records all name team 0
	func team_of(player_key: int) -> int:
		if (files["KEY"] as PackedByteArray)[player_key] != FREE_AGENT:
			for team_index in team_count:
				if _find_team_slot(team_index, player_key) >= 0:
					return team_index
		return (files["KEY"] as PackedByteArray)[player_key]

	func _find_team_slot(team_index: int, player_key: int) -> int:
		for slot in 28:
			if _team_slot(team_index, slot) == player_key:
				return slot
		return -1

	func _team_slot(team_index: int, slot: int) -> int:
		var teams: PackedByteArray = files["TEAMS"]
		var at := team_index * TEAM_RECORD + 0x4c + slot * 4
		if at < 0 or at + 4 > teams.size():
			return -1
		return teams.decode_s32(at)

	func _first_free_slot(team_index: int, goalie: bool) -> int:
		var first := 25 if goalie else 0
		var count := 3 if goalie else 25
		for slot in range(first, first + count):
			if _team_slot(team_index, slot) == -1:
				return slot
		return -1

	static func _clear_source_lines(teams: PackedByteArray, team_index: int,
			source_slot: int) -> void:
		var base := team_index * TEAM_RECORD
		for table in [0xbc, 0xec]:
			for i in 0x30:
				var at: int = base + int(table) + i
				if at < teams.size() and teams[at] == source_slot:
					teams[at] = 0x64

	## Save staged player edits through RosterStore.save_current().  Original
	## is refused here as well as in PlayerEdit, so no UI path can write it.
	## Changes stay in `files` and `dirty` stays set when the save fails.
	func save(game_files_override: Node = null, hooks: Dictionary = {}) -> Dictionary:
		if read_only():
			var denied := RosterStoreScript._save_result(false,
				RosterStoreScript.SAVE_VALIDATION,
				"Original roster databases are read-only.")
			denied["dirty"] = false
			denied["changed"] = false
			return denied
		if not _dirty:
			var unchanged := RosterStoreScript._save_result(true, "", "")
			unchanged["dirty"] = false
			unchanged["changed"] = false
			return unchanged
		var gf: Node = game_files_override if game_files_override != null else game_files
		var result: Dictionary = RosterStoreScript.save_current(index, files, gf, hooks)
		result["changed"] = true
		if result["ok"]:
			_reload_after_save(gf)
			result["dirty"] = false
		else:
			result["dirty"] = _dirty
		return result

	## Throw away every staged edit made since the last successful load/save.
	func discard_edits() -> void:
		if _clean_files.is_empty():
			return
		for f in FILE_NAMES:
			files[f] = (_clean_files.get(f, PackedByteArray()) as PackedByteArray).duplicate()
		_dirty = false
		_rebuild()

	func _rebuild() -> void:
		db = Database.open(files["TEAMS"], files["KEY"], files["ATT"])
		team_count = db.team_count() if db != null else 0
		_free_agents.clear()
		_free_agents_ready = false

	func _remember_clean() -> void:
		_clean_files.clear()
		for f in FILE_NAMES:
			_clean_files[f] = (files.get(f, PackedByteArray()) as PackedByteArray).duplicate()

	func _reload_after_save(gf: Node) -> void:
		var sources := RosterStoreScript.current_sources(index, gf)
		if not sources.is_empty():
			for f in FILE_NAMES:
				var value = sources.get(f, PackedByteArray())
				if value is PackedByteArray:
					files[f] = (value as PackedByteArray).duplicate()
		_dirty = false
		_rebuild()
		_remember_clean()

	func team(team_index: int) -> Database.TeamInfo:
		if db == null or team_index < 0 or team_index >= team_count:
			return null
		return db.load_team(team_index)

	func teams() -> Array:
		var out: Array = []
		for i in team_count:
			var info := team(i)
			if info != null:
				out.append(info)
		return out

	func team_slots(team_index: int, include_empty: bool = true) -> Array:
		var info := team(team_index)
		if info == null:
			return []
		var out: Array = []
		for p in info.skaters:
			if include_empty or p != null:
				out.append(p)
		for p in info.goalies:
			if include_empty or p != null:
				out.append(p)
		return out

	func team_players(team_index: int) -> Array:
		return team_slots(team_index, false)

	func _free_agent_count() -> int:
		var key: PackedByteArray = files["KEY"]
		var count := 0
		for off in range(0, key.size() - KEY_RECORD + 1, KEY_RECORD):
			if key[off] == FREE_AGENT:
				count += 1
		return count

	func free_agents() -> Array:
		if _free_agents_ready:
			return _free_agents.duplicate()
		_free_agents_ready = true
		if db == null:
			return []
		var key: PackedByteArray = files["KEY"]
		var rows: Array = []
		for off in range(0, key.size() - KEY_RECORD + 1, KEY_RECORD):
			if key[off] != FREE_AGENT:
				continue
			var goalie := key[off + 2] == GOALIE_POSITION
			var p := db.read_player(off, goalie, -1)
			if p != null:
				rows.append([p.position, p.number, off, _display_name(p), p.last, p])
		Clib.shellsort(rows, NameSort.cmp_key_names)
		for row in rows:
			_free_agents.append(row[5])
		return _free_agents.duplicate()

	static func _display_name(p: Database.Player) -> String:
		var initial := p.first.substr(0, 1)
		return (initial + ". " + p.last) if initial != "" else p.last

## A draft of one existing player's identity and ratings.  It reads the KEY.DB
## record by key offset and the ATT.DB record through +0x24, never allocates
## records and never changes team membership, slots, line tables or offsets.
class PlayerEdit extends RefCounted:
	var data: SetData
	var key := -1
	var goalie := false
	var team_index := -1
	var free_agent := false
	var first := ""
	var last := ""
	var number := 0
	var position := ""
	var att_offset := -1
	var ratings := PackedByteArray()
	var error := ""
	var _original := {}

	func _init(set_data: SetData, player: Database.Player) -> void:
		data = set_data
		if player == null:
			error = "No player is selected."
			return
		key = player.key
		goalie = player.goalie
		var key_bytes: PackedByteArray = data.files["KEY"]
		if key < 0 or key + KEY_RECORD > key_bytes.size():
			error = "The player record is not in this roster database."
			return
		if key_bytes[key] == CentralRegistryModel.TOMBSTONE:
			error = "That player has been deleted."
			return
		team_index = data.team_of(key)
		free_agent = team_index == FREE_AGENT
		if not free_agent and team_index >= data.team_count:
			error = "The player record refers to an unknown team."
			return
		first = Database.cstring(key_bytes, key + 3, 16)
		last = Database.cstring(key_bytes, key + 0x13, 16)
		number = key_bytes[key + 1]
		position = char(key_bytes[key + 2])
		att_offset = key_bytes.decode_s32(key + 0x24)
		var att_size := 0x10 if goalie else 0x14
		var att: PackedByteArray = data.files["ATT"]
		if att_offset < 0 or att_offset + att_size > att.size():
			error = "The player's ratings are not in this roster database."
			return
		ratings = att.slice(att_offset, att_offset + att_size)
		_original = _snapshot()

	func valid() -> bool:
		return error == ""

	func changed() -> bool:
		if not valid():
			return false
		return _snapshot() != _original

	func positions() -> Array:
		return CentralRegistryModel.position_options(goalie)

	func set_name(first_name: String, last_name: String) -> void:
		first = first_name
		last = last_name

	func set_number(value: int) -> void:
		number = value

	func set_position(value: String) -> bool:
		if not positions().has(value):
			return false
		position = value
		return true

	func rating(att_index: int) -> int:
		return ratings[att_index] if att_index >= 0 and att_index < ratings.size() else -1

	func set_rating(att_index: int, raw: int) -> bool:
		if not CentralRegistryModel.attribute_indexes(goalie).has(att_index):
			return false
		var lo := CentralRegistryModel.attribute_min(goalie, att_index)
		var hi := CentralRegistryModel.attribute_max(goalie, att_index)
		if raw < lo or raw > hi:
			return false
		ratings[att_index] = raw
		return true

	func rating_text(att_index: int) -> String:
		if att_index == 0:
			return "R" if rating(0) == 0 else "L"
		if not CentralRegistryModel.attribute_indexes(goalie).has(att_index):
			return "-"
		return str(CentralRegistryModel.rating_display(rating(att_index)))

	## Rows for the editor popup: identity first, then the same ratings and
	## bounds as the original player card.  Action rows (Save/Cancel) are the
	## screen's, not the draft's.
	func field_rows() -> Array:
		var rows: Array = [
			{"id": "first", "kind": "text", "text": "First Name: " + first},
			{"id": "last", "kind": "text", "text": "Last Name: " + last},
			{"id": "number", "kind": "number", "text": "Jersey Number: %d" % number},
			{"id": "position", "kind": "position", "text": "Position: " + position},
		]
		var names := CentralRegistryModel.attribute_names(goalie)
		var indexes := CentralRegistryModel.attribute_indexes(goalie)
		for i in names.size():
			var att: int = int(indexes[i])
			rows.append({
				"id": "att:%d" % att,
				"kind": "hand" if att == 0 else "rating",
				"att": att,
				"label": str(names[i]),
				"text": "%s: %s" % [str(names[i]), rating_text(att)],
			})
		return rows

	func validate() -> String:
		if not valid():
			return error
		if data == null or not data.editable():
			return "Original roster databases are read-only."
		var key_bytes: PackedByteArray = data.files["KEY"]
		if key < 0 or key + KEY_RECORD > key_bytes.size():
			return "The player record is not in this roster database."
		if key_bytes[key] == CentralRegistryModel.TOMBSTONE:
			return "That player has been deleted."
		if data.team_of(key) != team_index:
			return "The player record's team changed; reopen the player."
		var first_changed: bool = first != str(_original["first"])
		var last_changed: bool = last != str(_original["last"])
		if first_changed:
			if first.length() > CentralRegistryModel.NAME_SIZE:
				return "Player names are limited to %d characters." % CentralRegistryModel.NAME_SIZE
			if not CentralRegistryModel.name_text_allowed(first):
				return "Player names may only use printable ASCII characters."
		if last_changed:
			if last.length() > CentralRegistryModel.NAME_SIZE:
				return "Player names are limited to %d characters." % CentralRegistryModel.NAME_SIZE
			if not CentralRegistryModel.name_text_allowed(last):
				return "Player names may only use printable ASCII characters."
		if last.strip_edges() == "":
			return "Enter a last name."
		if number < 0 or number > 99:
			return "The jersey number must be from 0 to 99."
		if not positions().has(position):
			return "The position must be " + ", ".join(positions()) + "."
		if not free_agent and number != int(_original["number"]):
			var info := data.team(team_index)
			if info != null:
				for p in info.skaters + info.goalies:
					if p != null and p.key != key and p.number == number:
						return "The jersey number %d is already used by %s." \
							% [number, p.last]
		var att: PackedByteArray = data.files["ATT"]
		var att_size := 0x10 if goalie else 0x14
		if att_offset < 0 or att_offset + att_size > att.size():
			return "The player's ratings are not in this roster database."
		if key_bytes.decode_s32(key + 0x24) != att_offset:
			return "The player's ratings changed; reopen the player."
		var indexes := CentralRegistryModel.attribute_indexes(goalie)
		var minimums := CentralRegistryModel.attribute_minimums(goalie)
		var maximums := CentralRegistryModel.attribute_maximums(goalie)
		var original_ratings: PackedByteArray = _original["ratings"]
		for i in indexes.size():
			var at: int = int(indexes[i])
			if ratings[at] == original_ratings[at]:
				continue
			if ratings[at] < int(minimums[i]) or ratings[at] > int(maximums[i]):
				return "%s must be from %d to %d." % [
					CentralRegistryModel.attribute_label(goalie, at), int(minimums[i]), int(maximums[i])]
		return ""

	## Apply the draft to the in-memory databases.  The caller marks the set
	## dirty and rebuilds its Database view.
	func write_files() -> Dictionary:
		var problem := validate()
		if problem != "":
			return {"ok": false, "error": problem}
		var key_bytes: PackedByteArray = data.files["KEY"]
		if first != str(_original["first"]):
			_write_string(key_bytes, key + 3, 16, first)
		if last != str(_original["last"]):
			_write_string(key_bytes, key + 0x13, 16, last)
		if number != int(_original["number"]):
			key_bytes[key + 1] = number
		if position != str(_original["position"]):
			key_bytes[key + 2] = position.unicode_at(0) & 0xff
		var att: PackedByteArray = data.files["ATT"]
		var original_ratings: PackedByteArray = _original["ratings"]
		for i in CentralRegistryModel.attribute_indexes(goalie).size():
			var at: int = int(CentralRegistryModel.attribute_indexes(goalie)[i])
			if ratings[at] != original_ratings[at]:
				att[att_offset + at] = ratings[at]
		return {"ok": true, "error": ""}

	func commit() -> Dictionary:
		return data.apply_player_edit(self)

	func _snapshot() -> Dictionary:
		return {"first": first, "last": last, "number": number,
			"position": position, "ratings": ratings.duplicate()}

	static func _write_string(bytes: PackedByteArray, at: int, size: int, text: String) -> void:
		for i in size:
			bytes[at + i] = 0
		for i in mini(text.length(), size - 1):
			bytes[at + i] = text.unicode_at(i) & 0xff

## A new free agent's identity and ratings.  It never touches the databases;
## SetData.create_free_agent() builds candidate files and saves them atomically.
class PlayerCreate extends RefCounted:
	var data: SetData
	var goalie := false
	var first := ""
	var last := ""
	var number := 0
	var position := ""
	var ratings := PackedByteArray()
	var error := ""

	func _init(set_data: SetData, is_goalie: bool) -> void:
		data = set_data
		goalie = is_goalie
		if data == null or not data.editable():
			error = "The roster set cannot be edited."
			return
		position = "G" if goalie else "C"
		ratings.resize(0x10 if goalie else 0x14)
		var defaults := CentralRegistryModel.GOALIE_DEFAULT_RATINGS if goalie \
			else CentralRegistryModel.SKATER_DEFAULT_RATINGS
		var indexes := CentralRegistryModel.attribute_indexes(goalie)
		for i in indexes.size():
			ratings[int(indexes[i])] = int(defaults[i])

	func valid() -> bool:
		return error == ""

	func positions() -> Array:
		return CentralRegistryModel.position_options(goalie)

	func set_name(first_name: String, last_name: String) -> void:
		first = first_name
		last = last_name

	func set_number(value: int) -> void:
		number = value

	func set_position(value: String) -> bool:
		if not positions().has(value):
			return false
		position = value
		return true

	func rating(att_index: int) -> int:
		return ratings[att_index] if att_index >= 0 and att_index < ratings.size() else -1

	func set_rating(att_index: int, raw: int) -> bool:
		if not CentralRegistryModel.attribute_indexes(goalie).has(att_index):
			return false
		var lo := CentralRegistryModel.attribute_min(goalie, att_index)
		var hi := CentralRegistryModel.attribute_max(goalie, att_index)
		if raw < lo or raw > hi:
			return false
		ratings[att_index] = raw
		return true

	func rating_text(att_index: int) -> String:
		if att_index == 0:
			return "R" if rating(0) == 0 else "L"
		if not CentralRegistryModel.attribute_indexes(goalie).has(att_index):
			return "-"
		return str(CentralRegistryModel.rating_display(rating(att_index)))

	func field_rows() -> Array:
		var rows: Array = [
			{"id": "first", "kind": "text", "text": "First Name: " + first},
			{"id": "last", "kind": "text", "text": "Last Name: " + last},
			{"id": "number", "kind": "number", "text": "Jersey Number: %d" % number},
			{"id": "position", "kind": "position", "text": "Position: " + position},
		]
		var names := CentralRegistryModel.attribute_names(goalie)
		var indexes := CentralRegistryModel.attribute_indexes(goalie)
		for i in names.size():
			var att: int = int(indexes[i])
			rows.append({
				"id": "att:%d" % att,
				"kind": "hand" if att == 0 else "rating",
				"att": att,
				"label": str(names[i]),
				"text": "%s: %s" % [str(names[i]), rating_text(att)],
			})
		return rows

	func validate() -> String:
		if not valid():
			return error
		if data == null or not data.editable():
			return "Original roster databases are read-only."
		if first.length() > CentralRegistryModel.NAME_SIZE \
				or last.length() > CentralRegistryModel.NAME_SIZE:
			return "Player names are limited to %d characters." % CentralRegistryModel.NAME_SIZE
		if not CentralRegistryModel.name_text_allowed(first) \
				or not CentralRegistryModel.name_text_allowed(last):
			return "Player names may only use printable ASCII characters."
		if last.strip_edges() == "":
			return "Enter a last name."
		if number < 0 or number > 99:
			return "The jersey number must be from 0 to 99."
		if not positions().has(position):
			return "The position must be " + ", ".join(positions()) + "."
		if ratings.size() != (0x10 if goalie else 0x14):
			return "The player's ratings are incomplete."
		var indexes := CentralRegistryModel.attribute_indexes(goalie)
		var minimums := CentralRegistryModel.attribute_minimums(goalie)
		var maximums := CentralRegistryModel.attribute_maximums(goalie)
		for i in indexes.size():
			var at: int = int(indexes[i])
			if ratings[at] < int(minimums[i]) or ratings[at] > int(maximums[i]):
				return "%s must be from %d to %d." % [
					CentralRegistryModel.attribute_label(goalie, at),
					int(minimums[i]), int(maximums[i])]
		return ""

	## Candidate copies of all five files with the new records appended.  The
	## old bytes and TEAMS stay untouched; every pointer is the append offset.
	func build_files() -> Dictionary:
		var problem := validate()
		if problem != "":
			return {"ok": false, "error": problem, "files": {}, "key": -1}
		var out := {}
		for f in CentralRegistryModel.FILE_NAMES:
			out[f] = (data.files[f] as PackedByteArray).duplicate()
		var key_bytes: PackedByteArray = out["KEY"]
		var att: PackedByteArray = out["ATT"]
		var career: PackedByteArray = out["CAREER"]
		var season: PackedByteArray = out["SEASON"]
		var att_record := PackedByteArray()
		att_record.resize(0x10 if goalie else 0x14)
		var indexes := CentralRegistryModel.attribute_indexes(goalie)
		for i in indexes.size():
			var at: int = int(indexes[i])
			att_record[at] = ratings[at]
		# CAREER.DB records are 0x28 bytes for skaters and 0x36 for goalies;
		# SEASON.DB records are 0x2f and 0x36.  Zero statistics are valid
		# (GP 0), so new players start with no history.
		var career_record := PackedByteArray()
		career_record.resize(0x36 if goalie else 0x28)
		var season_record := PackedByteArray()
		season_record.resize(0x36 if goalie else 0x2f)
		var key_record := PackedByteArray()
		key_record.resize(CentralRegistryModel.KEY_RECORD)
		key_record[0] = CentralRegistryModel.FREE_AGENT
		key_record[1] = number
		key_record[2] = position.unicode_at(0) & 0xff
		_write_name(key_record, 3, 16, first)
		_write_name(key_record, 0x13, 16, last)
		var key_offset := key_bytes.size()
		var att_offset := att.size()
		var career_offset := career.size()
		var season_offset := season.size()
		if key_offset > 0x7fffffff or att_offset > 0x7fffffff \
				or career_offset > 0x7fffffff or season_offset > 0x7fffffff:
			return {"ok": false, "error": "The roster database is too large.",
				"files": {}, "key": -1}
		key_record.encode_s32(0x24, att_offset)
		key_record.encode_s32(0x28, career_offset)
		key_record.encode_s32(0x2c, season_offset)
		att.append_array(att_record)
		career.append_array(career_record)
		season.append_array(season_record)
		key_bytes.append_array(key_record)
		out["ATT"] = att
		out["CAREER"] = career
		out["SEASON"] = season
		out["KEY"] = key_bytes
		return {"ok": true, "error": "", "files": out, "key": key_offset}

	static func _write_name(bytes: PackedByteArray, at: int, size: int, text: String) -> void:
		for i in size:
			bytes[at + i] = 0
		for i in mini(text.length(), size - 1):
			bytes[at + i] = text.unicode_at(i) & 0xff

class ColumnState extends RefCounted:
	var set_index := 0
	var team_index := 0
	var free_agents := false
	var selected_row := 0
	var scroll := 0
	var load_error := ""

	var mode := MODE_CURRENT

	func _init(set_value: int = 0, team_value: int = 0, free_value: bool = false,
			mode_value: int = MODE_CURRENT) -> void:
		set_index = set_value
		team_index = team_value
		free_agents = free_value
		mode = mode_value

var _sets: Dictionary = {}
var _errors: Dictionary = {}
var game_files: Node = null

func _init(files: Node = null) -> void:
	game_files = files

## the numbers of the sets that are here
func set_numbers() -> Array:
	return RosterSets.installed()

func set_display_name(set_index: int) -> String:
	if not RosterSets.is_known(set_index):
		return ""
	return RosterSets.roster_set_name(set_index)

func _key(set_index: int, mode: int) -> String:
	return "%d:%d" % [mode, set_index]

func has_set(set_index: int, mode: int = MODE_CURRENT) -> bool:
	return _sets.has(_key(set_index, mode))

func get_set(set_index: int, mode: int = MODE_CURRENT) -> SetData:
	return _sets.get(_key(set_index, mode), null)

func error_for(set_index: int, mode: int = MODE_CURRENT) -> String:
	return str(_errors.get(_key(set_index, mode), ""))

func load_all(mode: int = MODE_CURRENT) -> bool:
	var ok := true
	for i: int in set_numbers():
		if load_set(i, mode) == null:
			ok = false
	return ok

func load_set(set_index: int, mode: int = MODE_CURRENT) -> SetData:
	if not RosterSets.is_known(set_index) \
			or mode < MODE_CURRENT or mode > MODE_ORIGINAL:
		return null
	if has_set(set_index, mode):
		return get_set(set_index, mode)
	var result := resolution_for(set_index, mode, game_files)
	var sources: Dictionary = result["sources"]
	if result["state"] == RosterStoreScript.OVERLAY_INVALID:
		_errors[_key(set_index, mode)] = str(result["error"])
		return null
	var data := open_set(set_index, sources, "", mode)
	if data == null:
		_errors[_key(set_index, mode)] = "Roster data could not be loaded."
		return null
	_errors.erase(_key(set_index, mode))
	return data

func open_set(set_index: int, sources: Dictionary, display_name: String = "",
		mode: int = MODE_CURRENT) -> SetData:
	if not RosterSets.is_known(set_index) \
			or mode < MODE_CURRENT or mode > MODE_ORIGINAL:
		return null
	var label := display_name if display_name != "" else set_display_name(set_index)
	var data := SetData.new(set_index, label, sources, mode, game_files)
	if not data.valid():
		return null
	_sets[_key(set_index, mode)] = data
	return data

static func resolution_for(set_index: int, mode: int = MODE_CURRENT,
		game_files: Node = null) -> Dictionary:
	if not RosterSets.is_known(set_index) \
			or mode < MODE_CURRENT or mode > MODE_ORIGINAL:
		return {"state": RosterStoreScript.OVERLAY_INVALID, "sources": {},
			"error": "Roster set is unavailable.", "overlay_path": ""}
	return RosterStoreScript.resolve(set_index, mode == MODE_ORIGINAL, game_files)

static func sources_for(set_index: int, mode: int = MODE_CURRENT) -> Dictionary:
	var out: Dictionary = {}
	if not RosterSets.is_known(set_index) \
			or mode < MODE_CURRENT or mode > MODE_ORIGINAL:
		return out
	var result := resolution_for(set_index, mode)
	var src: Dictionary = result["sources"]
	for f in FILE_NAMES:
		out[f] = src.get(f, PackedByteArray())
	return out

func is_read_only(set_index: int, mode: int = MODE_CURRENT) -> bool:
	if mode == MODE_ORIGINAL:
		return true
	var data := get_set(set_index, mode)
	return data != null and data.read_only()

func team_count(set_index: int, mode: int = MODE_CURRENT) -> int:
	var data := get_set(set_index, mode)
	return data.team_count if data != null else 0

func teams(set_index: int, mode: int = MODE_CURRENT) -> Array:
	var data := get_set(set_index, mode)
	return data.teams() if data != null else []

func team(set_index: int, team_index: int, mode: int = MODE_CURRENT) -> Database.TeamInfo:
	var data := get_set(set_index, mode)
	return data.team(team_index) if data != null else null

func team_slots(set_index: int, team_index: int, include_empty: bool = true,
		mode: int = MODE_CURRENT) -> Array:
	var data := get_set(set_index, mode)
	return data.team_slots(team_index, include_empty) if data != null else []

func team_players(set_index: int, team_index: int, mode: int = MODE_CURRENT) -> Array:
	return team_slots(set_index, team_index, false, mode)

func free_agents(set_index: int, mode: int = MODE_CURRENT) -> Array:
	var data := get_set(set_index, mode)
	return data.free_agents() if data != null else []

func new_column(set_index: int = 0, team_index: int = 0, free_value: bool = false,
		mode: int = MODE_CURRENT) -> ColumnState:
	return ColumnState.new(set_index, team_index, free_value, mode)

func column_read_only(column: ColumnState) -> bool:
	return column != null and is_read_only(column.set_index, column.mode)

func column_select_database(column: ColumnState, mode: int) -> bool:
	if column == null or mode < MODE_CURRENT or mode > MODE_ORIGINAL:
		return false
	if load_set(column.set_index, mode) == null:
		return false
	column.mode = mode
	column.team_index = 0
	column.free_agents = false
	column.selected_row = 0
	column.scroll = 0
	return true

func column_select_set(column: ColumnState, set_index: int) -> bool:
	if column == null or load_set(set_index, column.mode) == null:
		return false
	column.set_index = set_index
	column.team_index = 0
	column.free_agents = false
	column.selected_row = 0
	column.scroll = 0
	return true

func column_select_team(column: ColumnState, team_index: int) -> bool:
	if column == null:
		return false
	var data := get_set(column.set_index, column.mode)
	if data == null or team_index < 0 or team_index >= data.team_count:
		return false
	column.team_index = team_index
	column.free_agents = false
	column.selected_row = 0
	column.scroll = 0
	return true

func column_select_free_agents(column: ColumnState) -> bool:
	if column == null or get_set(column.set_index, column.mode) == null:
		return false
	column.team_index = -1
	column.free_agents = true
	column.selected_row = 0
	column.scroll = 0
	return true

func column_rows(column: ColumnState, include_empty: bool = true) -> Array:
	if column == null:
		return []
	var data := get_set(column.set_index, column.mode)
	if data == null:
		return []
	if column.free_agents:
		return data.free_agents()
	if column.team_index < 0 or column.team_index >= data.team_count:
		return []
	return data.team_slots(column.team_index, include_empty)

func column_select_row(column: ColumnState, row: int, include_empty: bool = true) -> bool:
	if column == null:
		return false
	var rows := column_rows(column, include_empty)
	if row < 0 or row >= rows.size():
		return false
	column.selected_row = row
	if column.scroll > row:
		column.scroll = row
	return true

func column_scroll_to(column: ColumnState, offset: int, include_empty: bool = true) -> int:
	if column == null:
		return 0
	var rows := column_rows(column, include_empty)
	var top := maxi(0, rows.size() - 1)
	column.scroll = clampi(offset, 0, top)
	return column.scroll

func column_player(column: ColumnState, include_empty: bool = true) -> Database.Player:
	if column == null:
		return null
	var rows := column_rows(column, include_empty)
	if column.selected_row < 0 or column.selected_row >= rows.size():
		return null
	return rows[column.selected_row]

func can_create_free_agent(set_index: int, mode: int = MODE_CURRENT) -> bool:
	var data := get_set(set_index, mode)
	return data != null and data.can_create_free_agent()

func create_player(set_index: int, goalie: bool = false,
		mode: int = MODE_CURRENT) -> PlayerCreate:
	var data := get_set(set_index, mode)
	return data.create_player(goalie) if data != null else null

func create_free_agent(set_index: int, create: PlayerCreate,
		mode: int = MODE_CURRENT, game_files_override: Node = null,
		hooks: Dictionary = {}) -> Dictionary:
	var data := get_set(set_index, mode)
	if data == null:
		return {"ok": false, "category": RosterStoreScript.SAVE_VALIDATION,
			"error": "That roster set is unavailable.", "dirty": false,
			"changed": false}
	return data.create_free_agent(create, game_files_override, hooks)

## Check a transfer between two columns without changing either database.
## Both columns must be the same editable roster set; Original is read-only.
func transfer_check(source_set_index: int, source_mode: int, source_team: int,
		player: Database.Player, destination_set_index: int, destination_mode: int,
		destination_team: int) -> Dictionary:
	if source_mode == MODE_ORIGINAL or destination_mode == MODE_ORIGINAL:
		return _transfer_denied("Original roster databases are read-only.")
	if source_mode != MODE_CURRENT or destination_mode != MODE_CURRENT:
		return _transfer_denied("Transfers require Current databases in both columns.")
	if source_set_index != destination_set_index:
		return _transfer_denied("Transfers require the same roster set in both columns.")
	var data := get_set(source_set_index, source_mode)
	if data == null:
		return _transfer_denied("That roster set is unavailable.")
	return data.transfer_check(source_team, player, destination_team)

## Execute a transfer through this model, loading the destination only when it
## is the same Current roster set as the source.
func transfer_player(source_set_index: int, source_mode: int, source_team: int,
		player: Database.Player, destination_set_index: int, destination_mode: int,
		destination_team: int, game_files_override: Node = null,
		hooks: Dictionary = {}) -> Dictionary:
	var check := transfer_check(source_set_index, source_mode, source_team, player,
		destination_set_index, destination_mode, destination_team)
	if not bool(check["ok"]):
		var source_data := get_set(source_set_index, source_mode)
		return {"ok": false, "category": RosterStoreScript.SAVE_VALIDATION,
			"error": str(check["error"]),
			"dirty": source_data != null and source_data.dirty(), "changed": false}
	var data := get_set(source_set_index, source_mode)
	return data.transfer_player(source_team, player, destination_team,
		game_files_override, hooks)

static func _transfer_denied(message: String) -> Dictionary:
	return {"ok": false, "error": message, "goalie": false,
		"source_slot": -1, "destination_slot": -1, "player_key": -1}

func delete_free_agent(set_index: int, player: Database.Player,
		mode: int = MODE_CURRENT, game_files_override: Node = null,
		hooks: Dictionary = {}) -> Dictionary:
	if mode == MODE_ORIGINAL:
		return _delete_denied("Original roster databases are read-only.")
	if mode != MODE_CURRENT:
		return _delete_denied("Deletion requires a Current database.")
	var data := get_set(set_index, mode)
	if data == null:
		return _delete_denied("That roster set is unavailable.")
	return data.delete_free_agent(player, game_files_override, hooks)

static func _delete_denied(message: String) -> Dictionary:
	return {"ok": false, "category": RosterStoreScript.SAVE_VALIDATION,
		"error": message, "dirty": false, "changed": false,
		"player_key": -1, "free_agent_count": 0}

func player_edit(set_index: int, player: Database.Player,
		mode: int = MODE_CURRENT) -> PlayerEdit:
	var data := get_set(set_index, mode)
	return data.player_edit(player) if data != null else null

## Apply a dictionary of changes in one call (used by tests and scripts):
## first, last, number, position and a ratings dictionary keyed by ATT index.
func update_player(set_index: int, player: Database.Player, changes: Dictionary,
		mode: int = MODE_CURRENT) -> Dictionary:
	var edit := player_edit(set_index, player, mode)
	if edit == null:
		return {"ok": false, "error": "That player cannot be edited."}
	if changes.has("first"):
		edit.first = str(changes["first"])
	if changes.has("last"):
		edit.last = str(changes["last"])
	if changes.has("number"):
		edit.number = int(changes["number"])
	if changes.has("position"):
		edit.position = str(changes["position"])
	if changes.has("ratings"):
		var values: Dictionary = changes["ratings"]
		for key in values.keys():
			var at := int(key)
			if not edit.set_rating(at, int(values[key])):
				return {"ok": false, "error": "Rating %d is out of range." % at}
	return edit.commit()

func save_set(set_index: int, mode: int = MODE_CURRENT,
		game_files_override: Node = null, hooks: Dictionary = {}) -> Dictionary:
	var data := get_set(set_index, mode)
	if data == null:
		return {"ok": false, "category": RosterStoreScript.SAVE_VALIDATION,
			"error": "That roster set is unavailable.", "dirty": false}
	return data.save(game_files_override, hooks)

func is_dirty(set_index: int, mode: int = MODE_CURRENT) -> bool:
	var data := get_set(set_index, mode)
	return data.dirty() if data != null else false

func discard_set_edits(set_index: int, mode: int = MODE_CURRENT) -> void:
	var data := get_set(set_index, mode)
	if data != null:
		data.discard_edits()
