class_name RosterStore
extends RefCounted
## Resolution and persistence of the five canonical roster database files.
##
## Original sources are always pristine: NHL 94-95 uses the installation's
## .org files and only falls back to the installation's .db files; generated
## sets use their shipped res:// baselines.  Current sources preserve the
## existing NHL 94-95 user://data overlay and use a complete, validated
## user://data/rosters/<slug>/ overlay for generated sets when present.
## Current saves stage, validate and roll back ordinary runtime failures; they
## are not crash-atomic across the final rename sequence.

const SafeFile := preload("res://loaders/SafeFile.gd")
const FILE_NAMES := ["TEAMS", "KEY", "ATT", "CAREER", "SEASON"]
## beside the files of a generated overlay: the digest of the pack's databases that were changed (RosterPacks.digest).
## The changes are for those players; with another version of the pack they wait, and come back with it.
const MADE_FROM := "made_from.txt"

const OVERLAY_NONE := "none"
const OVERLAY_VALID := "valid"
const OVERLAY_INVALID := "invalid"
const SAVE_VALIDATION := "validation"
const SAVE_STAGING := "staging"
const SAVE_REPLACEMENT := "replacement"
const SAVE_ROLLBACK := "rollback"

## The untouched baseline for a set.
static func original_sources(set_index: int, game_files: Node = null) -> Dictionary:
	if set_index == RosterSets.ORIGINAL:
		return installation_sources(FILE_NAMES, true, game_files)
	return RosterSets.set_sources(set_index)

## The working source files for a set.  For generated sets this returns the
## selected overlay bytes when valid, the shipped baseline when no overlay
## exists, and no files when an overlay exists but is invalid.  Callers that
## need to distinguish those states use resolve().
static func current_sources(set_index: int, game_files: Node = null) -> Dictionary:
	if set_index == RosterSets.ORIGINAL:
		return installation_sources(FILE_NAMES, false, game_files)
	var result := generated_current_sources(set_index, game_files)
	return result["sources"] if result["state"] != OVERLAY_INVALID else {}

## Resolve either mode through one entry point.  The returned dictionary has:
##   state: OVERLAY_NONE, OVERLAY_VALID or OVERLAY_INVALID
##   sources: selected files (empty when invalid)
##   error: a concise user-facing reason when invalid, otherwise ""
##   overlay_path: the generated Current overlay directory, when applicable
static func resolve(set_index: int, original: bool, game_files: Node = null) -> Dictionary:
	if original:
		var original_files := original_sources(set_index, game_files)
		if _has_all_files(original_files):
			return _result(OVERLAY_VALID, original_files)
		return _result(OVERLAY_INVALID, {}, "Original roster files are unavailable.")
	if set_index == RosterSets.ORIGINAL:
		var current_files := installation_sources(FILE_NAMES, false, game_files)
		if _has_all_files(current_files):
			return _result(OVERLAY_VALID, current_files)
		return _result(OVERLAY_INVALID, {}, "Current roster files are unavailable.")
	return generated_current_sources(set_index, game_files)

## Source dictionary compatibility wrapper.  Invalid overlays yield no files;
## use resolve() when the caller needs the explicit state and error message.
static func sources(set_index: int, original: bool, game_files: Node = null) -> Dictionary:
	var result := resolve(set_index, original, game_files)
	return result["sources"]

## Resolve a generated Current set from user://data/rosters/<slug>/.  Reading
## never creates directories or copies files.  An overlay must be complete and
## valid: partial or corrupt overlays are reported as invalid instead of being
## mixed with the shipped baseline.
static func generated_current_sources(set_index: int, game_files: Node = null) -> Dictionary:
	var baseline := RosterSets.set_sources(set_index)
	var overlay_path := generated_overlay_path(set_index, game_files)
	var result := _result(OVERLAY_NONE, baseline, "", overlay_path)
	if not RosterSets.is_generated_index(set_index):
		return _result(OVERLAY_INVALID, {}, "Current overlays require a generated roster set.", "")
	var dir := DirAccess.open(overlay_path)
	if dir == null:
		return result
	# (one saved before 2027-01-02 does not say what it was made from)
	var made_from := overlay_path.path_join(MADE_FROM)
	if FileAccess.file_exists(made_from) and FileAccess.get_file_as_string(made_from).strip_edges() != RosterPacks.digest(set_index):
		return result
	var present: Array = []
	var missing: Array = []
	for file_name in FILE_NAMES:
		var path := overlay_path.path_join(str(file_name).to_lower() + ".db")
		if FileAccess.file_exists(path):
			present.append(file_name)
		else:
			missing.append(file_name)
	if present.is_empty():
		return result
	if not missing.is_empty():
		return _result(OVERLAY_INVALID, {},
			"Current overlay is incomplete (missing %s)." % ", ".join(missing),
			overlay_path)
	var overlay := {}
	for file_name in FILE_NAMES:
		var path := overlay_path.path_join(str(file_name).to_lower() + ".db")
		var data := FileAccess.get_file_as_bytes(path)
		if data.is_empty():
			return _result(OVERLAY_INVALID, {},
				"Current overlay is invalid (%s is empty)." % file_name, overlay_path)
		overlay[file_name] = data
	var db := Database.open(overlay["TEAMS"], overlay["KEY"], overlay["ATT"])
	if db == null:
		return _result(OVERLAY_INVALID, {},
			"Current overlay is invalid (TEAMS, KEY or ATT cannot be parsed).",
			overlay_path)
	var expected := _team_count(baseline)
	if expected <= 0:
		return _result(OVERLAY_INVALID, {},
			"Current overlay cannot be validated (shipped baseline is unavailable).",
			overlay_path)
	if db.team_count() != expected:
		return _result(OVERLAY_INVALID, {},
			"Current overlay is invalid (expected %d teams, found %d)." \
				% [expected, db.team_count()], overlay_path)
	return _result(OVERLAY_VALID, overlay, "", overlay_path)

## whether the player's changes to a pack's teams count now
static func is_edited(set_index: int, game_files: Node = null) -> bool:
	return RosterSets.is_generated_index(set_index) and generated_current_sources(set_index, game_files)["state"] == OVERLAY_VALID

## the pack goes, and the changes to its teams with it
static func forget(set_index: int, game_files: Node = null) -> void:
	var path := generated_overlay_path(set_index, game_files)
	if path != "" and RosterSets.is_known(set_index):
		SafeFile.erase(path)

static func generated_overlay_path(set_index: int, game_files: Node = null) -> String:
	if not RosterSets.is_generated_index(set_index):
		return ""
	var slug := RosterSets.set_id(set_index)
	return current_data_dir(game_files).path_join("rosters").path_join(slug)

## The configured Current root.  Production uses GameFiles.data_dir; tests
## point it at an isolated directory.
static func current_data_dir(game_files: Node = null) -> String:
	var gf: Node = game_files if game_files != null else RosterSets._game_files()
	return str(gf.data_dir) if gf != null else "user://data"

## Save a complete set of Current databases.  Original is never a destination:
## index 0 writes the shared user://data root overlay, indices 1..4 write a
## complete user://data/rosters/<slug>/ snapshot.
##
## Optional hooks are test-only fault injection.  A hook returns null to use
## the normal Godot operation or a bool to override it:
##   make_dir(path) -> Variant
##   write_file(path, data) -> Variant
##   rename(from, to, phase) -> Variant
##   remove(path, is_dir, phase) -> Variant
static func save_current(set_index: int, files: Dictionary, game_files: Node = null,
		hooks: Dictionary = {}) -> Dictionary:
	var target := _current_target_path(set_index, game_files)
	if not RosterSets.is_known(set_index):
		return _save_result(false, SAVE_VALIDATION,
			"Roster set %d is not supported." % set_index, target)
	var checked := _validate_current_files(set_index, files, game_files)
	if not checked["ok"]:
		return _save_result(false, SAVE_VALIDATION, str(checked["error"]), target)
	if set_index == RosterSets.ORIGINAL:
		return _save_root_overlay(checked["files"], game_files, hooks)
	return _save_generated_overlay(set_index, checked["files"], game_files, hooks)

static func _current_target_path(set_index: int, game_files: Node = null) -> String:
	if RosterSets.is_generated_index(set_index):
		return generated_overlay_path(set_index, game_files)
	if set_index == RosterSets.ORIGINAL:
		return current_data_dir(game_files)
	return ""

static func _save_result(ok: bool, category: String, error: String,
		target_path: String = "", staging_path: String = "",
		backup_path: String = "") -> Dictionary:
	return {
		"ok": ok,
		"category": category,
		"error": error,
		"target_path": target_path,
		"staging_path": staging_path,
		"staging_paths": [],
		"backup_path": backup_path,
		"backup_paths": [],
		"rollback_attempted": false,
		"rollback_ok": true,
		"rollback_error": "",
		"recovery_path": "",
		"recovery_paths": [],
		"cleanup_warning": "",
		"cleanup_paths": [],
	}

static func _validate_current_files(set_index: int, files: Dictionary,
		game_files: Node = null) -> Dictionary:
	var normalized := {}
	for key in files.keys():
		if typeof(key) != TYPE_STRING and typeof(key) != TYPE_STRING_NAME:
			return {"ok": false, "error": "Roster file names must be strings."}
		var name := str(key).to_upper()
		if not FILE_NAMES.has(name):
			return {"ok": false, "error": "Unexpected roster file: %s." % str(key)}
		if normalized.has(name):
			return {"ok": false, "error": "Duplicate roster file: %s." % name}
		var value = files[key]
		if not (value is PackedByteArray):
			return {"ok": false, "error": "Roster file %s is not a byte array." % name}
		if (value as PackedByteArray).is_empty():
			return {"ok": false, "error": "Roster file %s is empty." % name}
		normalized[name] = (value as PackedByteArray).duplicate()
	for name in FILE_NAMES:
		if not normalized.has(name):
			return {"ok": false, "error": "Missing roster file: %s." % name}
	var error := _validate_database_files(normalized, set_index, game_files)
	if error != "":
		return {"ok": false, "error": error}
	return {"ok": true, "error": "", "files": normalized}

static func _validate_database_files(files: Dictionary, set_index: int,
		game_files: Node = null) -> String:
	for name in FILE_NAMES:
		if (files.get(name, PackedByteArray()) as PackedByteArray).is_empty():
			return "Roster file %s is empty." % name
	var db := Database.open(files["TEAMS"], files["KEY"], files["ATT"])
	if db == null:
		return "TEAMS, KEY or ATT cannot be parsed."
	var baseline := _baseline_sources_for_save(set_index, game_files)
	var expected := _team_count(baseline)
	if expected <= 0:
		return "The shipped baseline for this roster set is unavailable."
	if db.team_count() != expected:
		return "Roster set has %d teams; expected %d." % [db.team_count(), expected]
	return ""

static func _baseline_sources_for_save(set_index: int,
		game_files: Node = null) -> Dictionary:
	if set_index == RosterSets.ORIGINAL:
		return installation_sources(FILE_NAMES, true, game_files)
	return RosterSets.set_sources(set_index)

static func _save_generated_overlay(set_index: int, files: Dictionary,
		game_files: Node = null, hooks: Dictionary = {}) -> Dictionary:
	var target := generated_overlay_path(set_index, game_files)
	var parent := target.get_base_dir()
	var slug := target.get_file()
	var result := _save_result(false, SAVE_STAGING, "", target)
	if not _fs_make_dir(parent, hooks):
		result["error"] = "Could not prepare the roster overlay directory."
		return result
	var staging := _fs_unique(parent, "." + slug + ".staging-", "")
	if staging == "":
		result["error"] = "Could not allocate a staging directory."
		return result
	result["staging_path"] = staging
	result["staging_paths"] = [staging]
	if not _fs_make_dir(staging, hooks):
		result["error"] = "Could not create the staging directory."
		return _cleanup_staging_failure(result, [staging], hooks)
	for name in FILE_NAMES:
		var path := staging.path_join(str(name).to_lower() + ".db")
		if not _fs_write_file(path, files[name], hooks):
			result["error"] = "Could not write %s to staging." % name
			return _cleanup_staging_failure(result, [staging], hooks)
	if not _fs_write_file(staging.path_join(MADE_FROM), RosterPacks.digest(set_index).to_ascii_buffer(), hooks):
		result["error"] = "Could not write to staging."
		return _cleanup_staging_failure(result, [staging], hooks)
	var staged := {}
	for name in FILE_NAMES:
		var path := staging.path_join(str(name).to_lower() + ".db")
		var data := FileAccess.get_file_as_bytes(path)
		if data.is_empty() or data != files[name]:
			result["error"] = "Staged %s did not verify." % name
			return _cleanup_staging_failure(result, [staging], hooks)
		staged[name] = data
	var staged_error := _validate_database_files(staged, set_index, game_files)
	if staged_error != "":
		result["error"] = "Staged roster files are invalid: " + staged_error
		return _cleanup_staging_failure(result, [staging], hooks)

	var existed := _fs_path_exists(target)
	var backup := ""
	if existed:
		backup = _fs_unique(parent, "." + slug + ".backup-", "")
		if backup == "":
			result["category"] = SAVE_REPLACEMENT
			result["error"] = "Could not allocate a backup directory."
			return _cleanup_staging_failure(result, [staging], hooks)
		result["backup_path"] = backup
		if not _fs_rename(target, backup, "backup_target", hooks):
			result["category"] = SAVE_REPLACEMENT
			result["error"] = "Could not preserve the existing overlay."
			return _cleanup_staging_failure(result, [staging], hooks)
		result["backup_paths"] = [backup]
	if not _fs_rename(staging, target, "install_staging", hooks):
		result["category"] = SAVE_REPLACEMENT
		result["error"] = "Could not install the staged overlay."
		if not existed:
			return _cleanup_staging_failure(result, [staging], hooks)
		result["rollback_attempted"] = true
		if _fs_rename(backup, target, "rollback_restore", hooks):
			result["rollback_ok"] = true
			return _cleanup_staging_failure(result, [staging], hooks)
		result["category"] = SAVE_ROLLBACK
		result["rollback_ok"] = false
		result["rollback_error"] = "Could not restore the previous overlay."
		result["error"] += " Rollback failed."
		_set_recovery(result, [backup, staging])
		return result

	if existed:
		result["backup_paths"] = [backup]
		if not _fs_remove(backup, true, "cleanup_backup", hooks):
			result["ok"] = true
			result["category"] = ""
			result["error"] = ""
			result["cleanup_warning"] = \
				"Saved, but the previous overlay backup could not be removed."
			result["cleanup_paths"] = [backup]
			return result
	result["ok"] = true
	result["category"] = ""
	result["error"] = ""
	return result

static func _cleanup_staging_failure(result: Dictionary, paths: Array,
		hooks: Dictionary = {}) -> Dictionary:
	if result["category"] == "":
		result["category"] = SAVE_STAGING
	var failed := _remove_many(paths, true, "cleanup_staging", hooks)
	if not failed.is_empty():
		result["cleanup_warning"] = "Could not remove staging material."
		result["cleanup_paths"] = failed
		_set_recovery(result, failed)
	return result

static func _save_root_overlay(files: Dictionary, game_files: Node = null,
		hooks: Dictionary = {}) -> Dictionary:
	var data_dir := current_data_dir(game_files)
	var result := _save_result(false, SAVE_STAGING, "", data_dir)
	if not _fs_make_dir(data_dir, hooks):
		result["error"] = "Could not prepare the Current data directory."
		return result
	var targets: Array = []
	var temps: Array = []
	var backups: Array = []
	var existed: Array = []
	var backed_up: Array = []
	var installed: Array = []
	for i in FILE_NAMES.size():
		var name := str(FILE_NAMES[i]).to_lower() + ".db"
		targets.append(data_dir.path_join(name))
		backups.append("")
		existed.append(false)
		backed_up.append(false)
		installed.append(false)
	for i in FILE_NAMES.size():
		var name := str(FILE_NAMES[i]).to_lower() + ".db"
		var temp := _fs_unique(data_dir, "." + name + ".tmp-", "")
		if temp == "":
			result["error"] = "Could not allocate a temporary file for %s." % FILE_NAMES[i]
			return _root_staging_failure(result, temps, hooks)
		temps.append(temp)
		if not _fs_write_file(temp, files[FILE_NAMES[i]], hooks):
			result["error"] = "Could not write the temporary file for %s." % FILE_NAMES[i]
			return _root_staging_failure(result, temps, hooks)
	var staged := {}
	for i in FILE_NAMES.size():
		var data := FileAccess.get_file_as_bytes(temps[i])
		if data.is_empty() or data != files[FILE_NAMES[i]]:
			result["error"] = "Temporary file for %s did not verify." % FILE_NAMES[i]
			return _root_staging_failure(result, temps, hooks)
		staged[FILE_NAMES[i]] = data
	var staged_error := _validate_database_files(staged, RosterSets.ORIGINAL, game_files)
	if staged_error != "":
		result["error"] = "Staged roster files are invalid: " + staged_error
		return _root_staging_failure(result, temps, hooks)

	for i in FILE_NAMES.size():
		existed[i] = _fs_path_exists(targets[i])
		if not existed[i]:
			continue
		var name := str(FILE_NAMES[i]).to_lower() + ".db"
		var backup := _fs_unique(data_dir, "." + name + ".bak-", "")
		if backup == "":
			result["category"] = SAVE_REPLACEMENT
			result["error"] = "Could not allocate a backup for %s." % FILE_NAMES[i]
			return _root_fail_and_rollback(result, targets, temps, backups,
				backed_up, installed, hooks)
		backups[i] = backup
		if not _fs_rename(targets[i], backup, "backup_target", hooks):
			result["category"] = SAVE_REPLACEMENT
			result["error"] = "Could not preserve the existing %s." % FILE_NAMES[i]
			return _root_fail_and_rollback(result, targets, temps, backups,
				backed_up, installed, hooks)
		backed_up[i] = true

	for i in FILE_NAMES.size():
		if not _fs_rename(temps[i], targets[i], "install_target", hooks):
			result["category"] = SAVE_REPLACEMENT
			result["error"] = "Could not install %s." % FILE_NAMES[i]
			return _root_fail_and_rollback(result, targets, temps, backups,
				backed_up, installed, hooks)
		installed[i] = true

	var backup_paths: Array = []
	var cleanup_failed: Array = []
	for i in FILE_NAMES.size():
		if backed_up[i]:
			backup_paths.append(backups[i])
			if not _fs_remove(backups[i], false, "cleanup_backup", hooks):
				cleanup_failed.append(backups[i])
	result["ok"] = true
	result["category"] = ""
	result["error"] = ""
	result["staging_paths"] = temps
	result["backup_paths"] = backup_paths
	result["staging_path"] = ", ".join(temps)
	result["backup_path"] = ", ".join(backup_paths)
	if not cleanup_failed.is_empty():
		result["cleanup_warning"] = \
			"Saved, but previous roster backups could not be removed."
		result["cleanup_paths"] = cleanup_failed
	return result

static func _root_staging_failure(result: Dictionary, temps: Array,
		hooks: Dictionary = {}) -> Dictionary:
	result["category"] = SAVE_STAGING
	result["staging_paths"] = temps.duplicate()
	result["staging_path"] = ", ".join(temps)
	var failed := _remove_many(temps, false, "cleanup_staging", hooks)
	if not failed.is_empty():
		result["cleanup_warning"] = "Could not remove temporary roster files."
		result["cleanup_paths"] = failed
		_set_recovery(result, failed)
	return result

static func _root_fail_and_rollback(result: Dictionary, targets: Array, temps: Array,
		backups: Array, backed_up: Array, installed: Array,
		hooks: Dictionary = {}) -> Dictionary:
	result["staging_paths"] = temps.duplicate()
	result["staging_path"] = ", ".join(temps)
	var created_backups: Array = []
	for i in backups.size():
		if backed_up[i]:
			created_backups.append(backups[i])
	result["backup_paths"] = created_backups
	result["backup_path"] = ", ".join(created_backups)
	var recovery := _root_rollback(targets, backups, backed_up, installed, hooks)
	result["rollback_attempted"] = _has_true(backed_up) or _has_true(installed)
	if recovery["ok"]:
		result["rollback_ok"] = true
		var cleanup_failed := _remove_many(temps, false, "cleanup_staging", hooks)
		if not cleanup_failed.is_empty():
			result["cleanup_warning"] = "Could not remove temporary roster files."
			result["cleanup_paths"] = cleanup_failed
			_set_recovery(result, cleanup_failed)
		return result
	result["category"] = SAVE_ROLLBACK
	result["rollback_ok"] = false
	result["rollback_error"] = str(recovery["error"])
	result["error"] += " Rollback failed."
	var leftovers: Array = recovery["recovery_paths"].duplicate()
	for temp in temps:
		if _fs_path_exists(temp):
			leftovers.append(temp)
	_set_recovery(result, leftovers)
	return result

static func _root_rollback(targets: Array, backups: Array, backed_up: Array,
		installed: Array, hooks: Dictionary = {}) -> Dictionary:
	var ok := true
	var errors: Array = []
	var recovery: Array = []
	for i in range(targets.size() - 1, -1, -1):
		if installed[i]:
			if not _fs_remove(targets[i], false, "rollback_remove_target", hooks):
				ok = false
				errors.append("could not remove newly installed %s" % targets[i].get_file())
				recovery.append(targets[i])
				if backed_up[i]:
					recovery.append(backups[i])
				continue
		if backed_up[i]:
			if not _fs_rename(backups[i], targets[i], "rollback_restore", hooks):
				ok = false
				errors.append("could not restore %s" % targets[i].get_file())
				recovery.append(backups[i])
	return {"ok": ok, "error": "; ".join(errors), "recovery_paths": recovery}

static func _has_true(values: Array) -> bool:
	for value in values:
		if bool(value):
			return true
	return false

static func _set_recovery(result: Dictionary, paths: Array) -> void:
	var unique: Array = []
	for path in paths:
		if str(path) != "" and not unique.has(path):
			unique.append(path)
	result["recovery_paths"] = unique
	result["recovery_path"] = ", ".join(unique)

static func _remove_many(paths: Array, is_dir: bool, phase: String,
		hooks: Dictionary = {}) -> Array:
	var failed: Array = []
	for path in paths:
		if str(path) == "" or not _fs_path_exists(path):
			continue
		if not _fs_remove(str(path), is_dir, phase, hooks):
			failed.append(path)
	return failed

static func _fs_hook(hooks: Dictionary, name: String, args: Array):
	if not hooks.has(name):
		return null
	if typeof(hooks[name]) != TYPE_CALLABLE:
		return null
	return (hooks[name] as Callable).callv(args)

static func _fs_make_dir(path: String, hooks: Dictionary = {}) -> bool:
	var hooked = _fs_hook(hooks, "make_dir", [path])
	if hooked != null:
		return bool(hooked)
	if DirAccess.dir_exists_absolute(path):
		return true
	return DirAccess.make_dir_recursive_absolute(path) == OK

static func _fs_write_file(path: String, data: PackedByteArray,
		hooks: Dictionary = {}) -> bool:
	var hooked = _fs_hook(hooks, "write_file", [path, data])
	if hooked != null:
		return bool(hooked)
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		return false
	file.store_buffer(data)
	file.close()
	return true

static func _fs_rename(from: String, to: String, phase: String,
		hooks: Dictionary = {}) -> bool:
	var hooked = _fs_hook(hooks, "rename", [from, to, phase])
	if hooked != null:
		return bool(hooked)
	return DirAccess.rename_absolute(from, to) == OK

static func _fs_remove(path: String, is_dir: bool, phase: String,
		hooks: Dictionary = {}) -> bool:
	var hooked = _fs_hook(hooks, "remove", [path, is_dir, phase])
	if hooked != null:
		return bool(hooked)
	if is_dir:
		var dir := DirAccess.open(path)
		if dir == null:
			return not _fs_path_exists(path)
		dir.include_hidden = true
		var files := dir.get_files()
		var dirs := dir.get_directories()
		dir = null
		for file in files:
			if not _fs_remove(path.path_join(file), false, phase, hooks):
				return false
		for sub in dirs:
			if not _fs_remove(path.path_join(sub), true, phase, hooks):
				return false
		return DirAccess.remove_absolute(path) == OK
	if not FileAccess.file_exists(path):
		return true
	return DirAccess.remove_absolute(path) == OK

static func _fs_path_exists(path: String) -> bool:
	return FileAccess.file_exists(path) or DirAccess.open(path) != null

static func _fs_unique(parent: String, prefix: String, suffix: String) -> String:
	for _i in 64:
		var candidate := parent.path_join("%s%d_%d%s" % [prefix,
			Time.get_ticks_usec(), randi(), suffix])
		if not _fs_path_exists(candidate):
			return candidate
	return ""

static func _result(state: String, sources: Dictionary, error: String = "",
		overlay_path: String = "") -> Dictionary:
	return {"state": state, "sources": sources, "error": error,
		"overlay_path": overlay_path}

static func _has_all_files(sources: Dictionary) -> bool:
	for file_name in FILE_NAMES:
		if (sources.get(file_name, PackedByteArray()) as PackedByteArray).is_empty():
			return false
	return true

static func _team_count(sources: Dictionary) -> int:
	var db := Database.open(sources.get("TEAMS", PackedByteArray()),
		sources.get("KEY", PackedByteArray()), sources.get("ATT", PackedByteArray()))
	return db.team_count() if db != null else 0

## Read installation files.  Original prefers .org and may fall back only to
## the installation .db; it never consults GameFiles.read_raw or user://data.
## Current keeps the existing read_raw overlay behaviour.
static func installation_sources(names: Array, original: bool,
		game_files: Node = null) -> Dictionary:
	var out := {}
	var gf: Node = game_files if game_files != null else RosterSets._game_files()
	if gf == null:
		return out
	for n in names:
		var base := str(n).to_lower()
		var data: PackedByteArray
		if original:
			data = gf.read_original(base + ".org")
			if data.is_empty():
				data = gf.read_original(base + ".db")
		else:
			data = gf.read_raw(base + ".db")
		out[n] = data
	return out
