extends "res://tests/TestSuite.gd"
## RosterTests: split out of the former single-file tests/run_tests.gd.
## The runner (tests/run_tests.gd) calls the entry points in the original order.

func _line_names(team: Database.TeamInfo, start: int, count: int) -> Array:
	var out: Array = []
	if team == null:
		return out
	for i in range(start, start + count):
		var r := int(team.line_table[i]) if i >= 0 and i < team.line_table.size() else 0x64
		var p: Database.Player = team.player(r) if r < 0x64 else null
		out.append(p.last if p != null else "")
	return out

func _rs_mark(value: int) -> PackedByteArray:
	return PackedByteArray([value, value, value, value])

func _rs_all(sources: Dictionary, expected: PackedByteArray) -> bool:
	for f in RSTORE.FILE_NAMES:
		if (sources.get(f, PackedByteArray()) as PackedByteArray) != expected:
			return false
	return true

## source resolution against isolated install/user directories: pristine
## Original, compatible partial Current, generated baselines, and the model's
## use of the shared resolver
func roster_source_tests() -> void:
	var before := failures
	_rs_wipe_tree(RSTORE_TMP)
	var GF := load("res://autoload/GameFiles.gd")
	var gf: Node = GF.new()
	gf.use_data = true
	gf.data_dir = RSTORE_DATA
	var setup_ok := true
	for f in League.FILES:
		var base := str(f).to_lower()
		if not _rs_write(RSTORE_GAME.path_join(base + ".org"), _rs_mark(0x11)):
			setup_ok = false
		if not _rs_write(RSTORE_GAME.path_join(base + ".db"), _rs_mark(0x22)):
			setup_ok = false
		if not _rs_write(RSTORE_DATA.path_join(base + ".db"), _rs_mark(0x33)):
			setup_ok = false
		if not _rs_write(RSTORE_DATA.path_join(base + ".org"), _rs_mark(0x44)):
			setup_ok = false
	gf.set_game_dir(RSTORE_GAME, false)
	if not setup_ok:
		fail("roster source: isolated fixture setup")
		_rs_wipe_tree(RSTORE_TMP)
		gf.free()
		return

	var original: Dictionary = RSTORE.original_sources(RosterSets.ORIGINAL, gf)
	if not _rs_all(original, _rs_mark(0x11)):
		fail("roster source: Original did not prefer the installation .org")
	if not _rs_same(original, "TEAMS", _rs_mark(0x11)):
		fail("roster source: user-side .org shadowed the installation baseline")
	var current: Dictionary = RSTORE.current_sources(RosterSets.ORIGINAL, gf)
	if not _rs_all(current, _rs_mark(0x33)):
		fail("roster source: Current did not read the user .db overlay")

	for f in League.FILES:
		DirAccess.remove_absolute(RSTORE_GAME.path_join(str(f).to_lower() + ".org"))
	original = RSTORE.original_sources(RosterSets.ORIGINAL, gf)
	if not _rs_all(original, _rs_mark(0x22)):
		fail("roster source: missing .org did not fall back to installation .db")
	if _rs_all(original, _rs_mark(0x33)) or _rs_all(original, _rs_mark(0x44)):
		fail("roster source: missing .org fell back to user Current data")
	var league_original: Dictionary = RSTORE.installation_sources(League.FILES, true, gf)
	for f in League.FILES:
		if not _rs_same(league_original, f, _rs_mark(0x22)):
			fail("roster source: shared installation fallback failed for %s" % f)

	for f in ["ATT", "CAREER", "SEASON"]:
		DirAccess.remove_absolute(RSTORE_DATA.path_join(str(f).to_lower() + ".db"))
	current = RSTORE.current_sources(RosterSets.ORIGINAL, gf)
	if not _rs_same(current, "TEAMS", _rs_mark(0x33)) \
			or not _rs_same(current, "KEY", _rs_mark(0x33)):
		fail("roster source: partial Current overlay lost its files")
	for f in ["ATT", "CAREER", "SEASON"]:
		if not _rs_same(current, f, _rs_mark(0x22)):
			fail("roster source: partial Current overlay did not fall back to install %s" % f)

	for set_index in [NHL_26_27, INTERNATIONAL_2627,
			SM_LIIGA, SM_LIIGA_2627]:
		var baseline := RosterSets.set_sources(set_index)
		if baseline.is_empty():
			fail("roster source: generated baseline missing for set %d" % set_index)
			continue
		var generated_original: Dictionary = RSTORE.original_sources(set_index, gf)
		var generated := RSTORE.generated_current_sources(set_index, gf)
		if generated["state"] != RSTORE.OVERLAY_NONE:
			fail("roster source: generated Current %d without overlay was not baseline" \
				% set_index)
		for f in RSTORE.FILE_NAMES:
			if not _rs_same(generated_original, f, baseline[f]):
				fail("roster source: generated Original %d %s was not the shipped baseline" \
					% [set_index, f])
			if not _rs_same(generated["sources"], f, baseline[f]):
				fail("roster source: generated Current %d %s was not the shipped baseline" \
					% [set_index, f])

	var model := CRM.new()
	if not model.load_all(CRM.MODE_CURRENT) or not model.load_all(CRM.MODE_ORIGINAL):
		fail("roster source: all five sets did not load through the model")
	for i in model.set_numbers().size():
		for mode in [CRM.MODE_CURRENT, CRM.MODE_ORIGINAL]:
			var got: Dictionary = CRM.sources_for(i, mode)
			var want: Dictionary = RSTORE.sources(i, mode == CRM.MODE_ORIGINAL)
			for f in CRM.FILE_NAMES:
				if not _rs_same(got, f, want.get(f, PackedByteArray())):
					fail("roster source: model bypassed resolver for set %d mode %d %s" \
						% [i, mode, f])
	_rs_wipe_tree(RSTORE_TMP)
	gf.free()
	if failures == before:
		print("roster sources: pristine Original, partial Current, generated baseline ok")

## Generated Current overlays against an isolated user data directory.  All
## fixtures are synthetic; the shipped files are only read as baselines.
func generated_overlay_tests() -> void:
	var before := failures
	_rs_wipe_tree(RSTORE_TMP)
	var GF := load("res://autoload/GameFiles.gd")
	var gf: Node = GF.new()
	gf.use_data = true
	gf.data_dir = RSTORE_DATA
	var sets := [NHL_26_27, INTERNATIONAL_2627,
		SM_LIIGA, SM_LIIGA_2627]
	var counts := {}
	var baselines := {}

	for set_index in sets:
		var baseline := RosterSets.set_sources(set_index)
		var baseline_db := Database.open(baseline.get("TEAMS", PackedByteArray()),
			baseline.get("KEY", PackedByteArray()),
			baseline.get("ATT", PackedByteArray()))
		if baseline_db == null or baseline_db.team_count() <= 0:
			fail("generated overlay: baseline %d unavailable" % set_index)
			continue
		counts[set_index] = baseline_db.team_count()
		baselines[set_index] = baseline
		var result: Dictionary = RSTORE.generated_current_sources(set_index, gf)
		if result["state"] != RSTORE.OVERLAY_NONE or str(result["error"]) != "":
			fail("generated overlay: set %d without overlay was not NONE" % set_index)
		for f in RSTORE.FILE_NAMES:
			if not _rs_same(result["sources"], f, baseline[f]):
				fail("generated overlay: set %d no-overlay %s was not baseline" \
					% [set_index, f])
		if DirAccess.open(str(result["overlay_path"])) != null:
			fail("generated overlay: set %d read created its overlay directory" % set_index)

	var rosters_dir := RSTORE_DATA.path_join("rosters")
	if DirAccess.open(rosters_dir) != null:
		fail("generated overlay: directory created without an overlay")
	for set_index in sets:
		var empty_dir := RSTORE.generated_overlay_path(set_index, gf)
		DirAccess.make_dir_recursive_absolute(empty_dir)
		var empty_scan: Dictionary = RSTORE.generated_current_sources(set_index, gf)
		if empty_scan["state"] != RSTORE.OVERLAY_NONE or str(empty_scan["error"]) != "":
			fail("generated overlay: set %d empty directory was not NONE" % set_index)
	_rs_wipe_tree(rosters_dir)
	var before_tree := _rs_tree_paths(RSTORE_DATA)
	for set_index in sets:
		RSTORE.generated_current_sources(set_index, gf)
		RSTORE.current_sources(set_index, gf)
	if _rs_tree_paths(RSTORE_DATA) != before_tree:
		fail("generated overlay: reads changed the user data tree")

	for set_index in sets:
		var count := int(counts.get(set_index, 0))
		if count <= 0:
			continue
		var fixture := _go_fixture(count, "Overlay %d" % set_index)
		var dir := RSTORE.generated_overlay_path(set_index, gf)
		if not _go_write_overlay(dir, _go_fixture(count - 1, "Wrong Count")):
			fail("generated overlay: wrong-count fixture setup %d" % set_index)
			continue
		var wrong_count: Dictionary = RSTORE.generated_current_sources(set_index, gf)
		if wrong_count["state"] != RSTORE.OVERLAY_INVALID \
				or not str(wrong_count["error"]).contains("expected"):
			fail("generated overlay: wrong team count %d was not explicit" % set_index)
		if not _go_write_overlay(dir, fixture):
			fail("generated overlay: valid fixture setup %d" % set_index)
			continue
		var result: Dictionary = RSTORE.generated_current_sources(set_index, gf)
		if result["state"] != RSTORE.OVERLAY_VALID or str(result["error"]) != "":
			fail("generated overlay: complete overlay %d was not valid" % set_index)
		for f in RSTORE.FILE_NAMES:
			if not _rs_same(result["sources"], f, fixture[f]):
				fail("generated overlay: set %d did not use overlay %s" % [set_index, f])
		var original := RSTORE.resolve(set_index, true, gf)
		if original["state"] != RSTORE.OVERLAY_VALID:
			fail("generated overlay: set %d Original did not resolve" % set_index)
		for f in RSTORE.FILE_NAMES:
			if not _rs_same(original["sources"], f, baselines[set_index][f]):
				fail("generated overlay: set %d Original used overlay %s" \
					% [set_index, f])
		if not _go_sources_equal(_go_read_overlay(dir), fixture):
			fail("generated overlay: Original read modified overlay %d" % set_index)

	var valid_model := CRM.new(gf)
	for set_index in sets:
		var data := valid_model.load_set(set_index, CRM.MODE_CURRENT)
		if data == null or data.team_count != int(counts.get(set_index, 0)):
			fail("generated overlay: registry valid overlay %d" % set_index)
		elif not data.team(0).city.contains("Overlay"):
			fail("generated overlay: registry valid overlay data %d" % set_index)
		if str(valid_model.error_for(set_index, CRM.MODE_CURRENT)) != "":
			fail("generated overlay: registry valid overlay error %d" % set_index)

	for set_index in sets:
		var count := int(counts.get(set_index, 0))
		if count <= 0:
			continue
		var fixture := _go_fixture(count, "Overlay %d" % set_index)
		var dir := RSTORE.generated_overlay_path(set_index, gf)
		if not _go_write_overlay(dir, fixture):
			fail("generated overlay: partial fixture setup %d" % set_index)
			continue
		DirAccess.remove_absolute(dir.path_join("season.db"))
		var partial: Dictionary = RSTORE.generated_current_sources(set_index, gf)
		if partial["state"] != RSTORE.OVERLAY_INVALID \
				or not str(partial["error"]).contains("incomplete") \
				or not str(partial["error"]).contains("SEASON"):
			fail("generated overlay: partial overlay %d was not explicit" % set_index)
		if not (partial["sources"] as Dictionary).is_empty() \
				or not RSTORE.current_sources(set_index, gf).is_empty():
			fail("generated overlay: partial overlay %d fell back" % set_index)
		var partial_model := CRM.new(gf)
		if partial_model.load_set(set_index, CRM.MODE_CURRENT) != null \
				or not partial_model.error_for(set_index, CRM.MODE_CURRENT).contains("incomplete"):
			fail("generated overlay: registry did not report partial %d" % set_index)
		if partial_model.load_set(set_index, CRM.MODE_ORIGINAL) == null:
			fail("generated overlay: registry Original failed with partial %d" % set_index)

		if not _go_write_overlay(dir, fixture):
			fail("generated overlay: empty fixture setup %d" % set_index)
			continue
		if not _rs_write(dir.path_join("season.db"), PackedByteArray()):
			fail("generated overlay: empty file fixture setup %d" % set_index)
		var empty: Dictionary = RSTORE.generated_current_sources(set_index, gf)
		if empty["state"] != RSTORE.OVERLAY_INVALID \
				or not str(empty["error"]).contains("empty"):
			fail("generated overlay: empty file %d was not explicit" % set_index)

		if not _go_write_overlay(dir, fixture):
			fail("generated overlay: corrupt fixture setup %d" % set_index)
			continue
		if not _rs_write(dir.path_join("teams.db"), PackedByteArray([1, 2, 3])):
			fail("generated overlay: corrupt file fixture setup %d" % set_index)
		var corrupt: Dictionary = RSTORE.generated_current_sources(set_index, gf)
		if corrupt["state"] != RSTORE.OVERLAY_INVALID or str(corrupt["error"]) == "":
			fail("generated overlay: corrupt file %d was not explicit" % set_index)

		var original := RSTORE.original_sources(set_index, gf)
		for f in RSTORE.FILE_NAMES:
			if not _rs_same(original, f, baselines[set_index][f]):
				fail("generated overlay: invalid overlay changed Original %d %s" \
					% [set_index, f])
		if not _rs_same(_go_read_overlay(dir), "TEAMS", PackedByteArray([1, 2, 3])):
			fail("generated overlay: Original read altered invalid overlay %d" % set_index)

	_rs_wipe_tree(rosters_dir)
	var baseline_model := CRM.new(gf)
	var baseline_screen = CRS.new(baseline_model)
	if not _go_select_set(baseline_screen, 0, NHL_26_27):
		fail("generated overlay: no-overlay set selection")
	if not baseline_screen.team_label(0).contains("Boston") \
			or baseline_screen.column_error(0) != "" \
			or baseline_screen.rows_for_column(0).is_empty():
		fail("generated overlay: registry screen no-overlay data")

	var evo_count := int(counts.get(NHL_26_27, 0))
	var evo_fixture := _go_fixture(evo_count, "Overlay City")
	var evo_dir := RSTORE.generated_overlay_path(NHL_26_27, gf)
	if not _go_write_overlay(evo_dir, evo_fixture):
		fail("generated overlay: screen valid fixture setup")
	var valid_screen = CRS.new(CRM.new(gf))
	if not _go_select_set(valid_screen, 0, NHL_26_27):
		fail("generated overlay: valid overlay set selection")
	if not valid_screen.team_label(0).contains("Overlay City") \
			or valid_screen.column_error(0) != "" \
			or valid_screen.rows_for_column(0).is_empty():
		fail("generated overlay: registry screen valid overlay data")

	DirAccess.remove_absolute(evo_dir.path_join("season.db"))
	var invalid_screen = CRS.new(CRM.new(gf))
	if not _go_select_set(invalid_screen, 1, SM_LIIGA):
		fail("generated overlay: invalid screen right selection")
	if not _go_select_set(invalid_screen, 0, NHL_26_27):
		fail("generated overlay: invalid screen left selection")
	if not invalid_screen.column_error(0).contains("incomplete") \
			or not invalid_screen.team_row_text(0).begins_with("Error:") \
			or not invalid_screen.rows_for_column(0).is_empty() \
			or invalid_screen.set_label(0) != RosterSets.roster_set_name(NHL_26_27) \
			or invalid_screen.database_label(0) != "Current":
		fail("generated overlay: registry screen did not show invalid overlay")
	if int(invalid_screen.columns[1].set_index) != SM_LIIGA \
			or invalid_screen.rows_for_column(1).is_empty() \
			or invalid_screen.column_error(1) != "":
		fail("generated overlay: invalid column affected the other column")
	if not _go_select_database(invalid_screen, 0, CRM.MODE_ORIGINAL):
		fail("generated overlay: invalid screen Original recovery selection")
	if invalid_screen.column_error(0) != "" \
			or not invalid_screen.team_label(0).contains("Boston") \
			or invalid_screen.rows_for_column(0).is_empty():
		fail("generated overlay: Original did not recover the invalid column")

	_rs_wipe_tree(RSTORE_TMP)
	gf.free()
	if failures == before:
		print("generated overlays: four sets no/valid/partial/empty/corrupt, registry errors ok")

## Current persistence: staging, replacement, rollback and validation against an
## isolated user data directory.  All saved data is synthetic.
func roster_persistence_tests() -> void:
	var before := failures
	_rs_wipe_tree(RSTORE_TMP)
	var GF := load("res://autoload/GameFiles.gd")
	var gf: Node = GF.new()
	gf.use_data = true
	gf.data_dir = RSTORE_DATA
	if not _rp_original_installation():
		fail("roster persistence: shipped Original installation baseline unavailable")
		_rs_wipe_tree(RSTORE_TMP)
		gf.free()
		return
	gf.set_game_dir(RSTORE_GAME, false)
	var original := RSTORE.original_sources(RosterSets.ORIGINAL, gf)
	var original_db := Database.open(original.get("TEAMS", PackedByteArray()),
		original.get("KEY", PackedByteArray()), original.get("ATT", PackedByteArray()))
	if original_db == null or original_db.team_count() <= 0:
		fail("roster persistence: Original installation baseline invalid")
		_rs_wipe_tree(RSTORE_TMP)
		gf.free()
		return
	var original_fixture := _go_fixture(original_db.team_count(), "Saved Original")

	var evo := NHL_26_27
	var evo_dir := RSTORE.generated_overlay_path(evo, gf)
	var evo_first := _go_fixture(32, "Saved Evo")
	var first: Dictionary = RSTORE.save_current(evo, evo_first, gf)
	if not first["ok"] or str(first["category"]) != "":
		fail("roster persistence: generated first save failed: " + str(first["error"]))
	elif int(first["rollback_attempted"]):
		fail("roster persistence: generated first save attempted rollback")
	elif not _go_sources_equal(_go_read_overlay(evo_dir), evo_first):
		fail("roster persistence: generated first save bytes")
	elif RSTORE.generated_current_sources(evo, gf)["state"] != RSTORE.OVERLAY_VALID:
		fail("roster persistence: generated first save did not resolve")
	if not _rp_leftovers(RSTORE_DATA).is_empty():
		fail("roster persistence: generated first save left staging/backup paths")

	var evo_second := _go_fixture(32, "Saved Evo Two")
	var second: Dictionary = RSTORE.save_current(evo, evo_second, gf)
	if not second["ok"] or not str(second["category"]) == "":
		fail("roster persistence: generated replacement save failed: " + str(second["error"]))
	if str(second["backup_path"]) == "" or _rp_exists(str(second["backup_path"])):
		fail("roster persistence: successful save did not report its cleaned backup")
	if not _go_sources_equal(_go_read_overlay(evo_dir), evo_second):
		fail("roster persistence: generated replacement bytes")
	if not _rp_leftovers(RSTORE_DATA).is_empty():
		fail("roster persistence: generated replacement left staging/backup paths")

	for set_index in [INTERNATIONAL_2627, SM_LIIGA,
			SM_LIIGA_2627]:
		var baseline := RosterSets.set_sources(set_index)
		var db := Database.open(baseline["TEAMS"], baseline["KEY"], baseline["ATT"])
		var fixture := _go_fixture(db.team_count(), "Saved %d" % set_index)
		var saved: Dictionary = RSTORE.save_current(set_index, fixture, gf)
		if not saved["ok"] or not _go_sources_equal(
				_go_read_overlay(RSTORE.generated_overlay_path(set_index, gf)), fixture):
			fail("roster persistence: generated set %d save" % set_index)

	var keep := RSTORE_DATA.path_join("keep.me")
	if not _rs_write(keep, _rs_mark(0x77)):
		fail("roster persistence: unrelated file fixture")
	var root_save: Dictionary = RSTORE.save_current(RosterSets.ORIGINAL,
		original_fixture, gf)
	if not root_save["ok"] or str(root_save["category"]) != "":
		fail("roster persistence: Original root save failed: " + str(root_save["error"]))
	elif not _go_sources_equal(_go_read_overlay(RSTORE_DATA), original_fixture):
		fail("roster persistence: Original root save bytes")
	elif not _rs_same(RSTORE.current_sources(RosterSets.ORIGINAL, gf), "TEAMS",
			original_fixture["TEAMS"]):
		fail("roster persistence: Original Current did not read the saved overlay")
	elif not _go_sources_equal(RSTORE.original_sources(RosterSets.ORIGINAL, gf), original):
		fail("roster persistence: Original save altered the installation baseline")
	elif not FileAccess.get_file_as_bytes(keep) == _rs_mark(0x77):
		fail("roster persistence: Original save removed an unrelated file")
	elif not _rp_leftovers(RSTORE_DATA).is_empty():
		fail("roster persistence: Original save left temp/backup files")

	var original_second := _go_fixture(original_db.team_count(), "Saved Original Two")
	var root_second: Dictionary = RSTORE.save_current(RosterSets.ORIGINAL,
		original_second, gf)
	if not root_second["ok"] or not _go_sources_equal(_go_read_overlay(RSTORE_DATA),
			original_second):
		fail("roster persistence: Original replacement save")
	elif not _go_sources_equal(RSTORE.original_sources(RosterSets.ORIGINAL, gf), original):
		fail("roster persistence: Original replacement altered the installation")
	elif not FileAccess.get_file_as_bytes(keep) == _rs_mark(0x77):
		fail("roster persistence: Original replacement removed an unrelated file")
	elif not _rp_leftovers(RSTORE_DATA).is_empty():
		fail("roster persistence: Original replacement left temp/backup files")

	var evo_before := _go_read_overlay(evo_dir)
	var evo_tree_before := _rs_tree_paths(RSTORE_DATA)
	var wrong_count := _go_fixture(31, "Wrong")
	var invalid_cases := [
		["unsupported", 6, evo_first],
		["missing", evo, {"TEAMS": evo_first["TEAMS"], "KEY": evo_first["KEY"]}],
		["extra", evo, _rp_with(evo_first, "CARTEAMS", PackedByteArray([1]))],
		["duplicate", evo, _rp_with(evo_first, "teams", evo_first["TEAMS"])],
		["empty", evo, _rp_with(evo_first, "ATT", PackedByteArray())],
		["type", evo, _rp_with(evo_first, "ATT", "not bytes")],
		["parse", evo, _rp_with(evo_first, "TEAMS", PackedByteArray([1, 2, 3]))],
		["count", evo, wrong_count],
		["key_type", evo, _rp_with(evo_first, 7, PackedByteArray([1]))],
	]
	for case in invalid_cases:
		var invalid: Dictionary = RSTORE.save_current(int(case[1]), case[2], gf)
		if invalid["ok"] or str(invalid["category"]) != RSTORE.SAVE_VALIDATION:
			fail("roster persistence: %s input was not validation" % case[0])
		elif int(invalid["rollback_attempted"]):
			fail("roster persistence: %s input attempted rollback" % case[0])
	if not _go_sources_equal(_go_read_overlay(evo_dir), evo_before) \
			or _rs_tree_paths(RSTORE_DATA) != evo_tree_before:
		fail("roster persistence: validation failure touched Current storage")

	var write_fail := func(_path, _data): return false
	var staged_fail: Dictionary = RSTORE.save_current(evo, evo_first, gf,
		{"write_file": write_fail})
	if staged_fail["ok"] or str(staged_fail["category"]) != RSTORE.SAVE_STAGING:
		fail("roster persistence: staging write failure category")
	elif not _go_sources_equal(_go_read_overlay(evo_dir), evo_before):
		fail("roster persistence: staging write failure changed the target")
	elif not _rp_leftovers(RSTORE_DATA).is_empty():
		fail("roster persistence: staging write failure left a staging directory")

	var verify_fail := func(path, _data):
		if str(path).get_file() == "teams.db":
			var f := FileAccess.open(path, FileAccess.WRITE)
			f.store_buffer(PackedByteArray([9, 8, 7]))
			f.close()
			return true
		return null
	var mismatched: Dictionary = RSTORE.save_current(evo, evo_first, gf,
		{"write_file": verify_fail})
	if mismatched["ok"] or str(mismatched["category"]) != RSTORE.SAVE_STAGING \
			or not str(mismatched["error"]).contains("verify"):
		fail("roster persistence: staging verification failure")
	elif not _go_sources_equal(_go_read_overlay(evo_dir), evo_before) \
			or not _rp_leftovers(RSTORE_DATA).is_empty():
		fail("roster persistence: staging verification failure cleanup")

	var install_fail := func(_from, _to, phase): \
		return false if phase == "install_staging" else null
	var rolled: Dictionary = RSTORE.save_current(evo, evo_first, gf,
		{"rename": install_fail})
	if rolled["ok"] or str(rolled["category"]) != RSTORE.SAVE_REPLACEMENT \
			or not rolled["rollback_attempted"] or not rolled["rollback_ok"]:
		fail("roster persistence: generated install failure rollback")
	elif not _go_sources_equal(_go_read_overlay(evo_dir), evo_before) \
			or not _rp_leftovers(RSTORE_DATA).is_empty():
		fail("roster persistence: generated rollback did not restore cleanly")

	var backup_fail := func(_from, _to, phase): \
		return false if phase == "backup_target" else null
	var not_backed: Dictionary = RSTORE.save_current(evo, evo_first, gf,
		{"rename": backup_fail})
	if not_backed["ok"] or str(not_backed["category"]) != RSTORE.SAVE_REPLACEMENT \
			or int(not_backed["rollback_attempted"]):
		fail("roster persistence: backup failure result")
	elif not _go_sources_equal(_go_read_overlay(evo_dir), evo_before) \
			or not _rp_leftovers(RSTORE_DATA).is_empty():
		fail("roster persistence: backup failure changed the target")

	var unrecoverable := func(_from, _to, phase): \
		return false if phase == "install_staging" or phase == "rollback_restore" else null
	var failed_rollback: Dictionary = RSTORE.save_current(evo, evo_first, gf,
		{"rename": unrecoverable})
	if failed_rollback["ok"] or str(failed_rollback["category"]) != RSTORE.SAVE_ROLLBACK \
			or not failed_rollback["rollback_attempted"] \
			or failed_rollback["rollback_ok"]:
		fail("roster persistence: rollback failure result")
	elif not _rs_same(_go_read_overlay(str(failed_rollback["backup_path"])), "TEAMS",
			evo_before["TEAMS"]):
		fail("roster persistence: rollback failure did not preserve the backup")
	elif DirAccess.open(str(failed_rollback["staging_path"])) == null:
		fail("roster persistence: rollback failure did not preserve staging")
	elif FileAccess.file_exists(evo_dir.path_join("teams.db")):
		fail("roster persistence: rollback failure left an installed target")
	_rs_wipe_tree(evo_dir)
	_go_write_overlay(evo_dir, evo_before)

	var cleanup_fail := func(_path, _is_dir, phase): \
		return false if phase == "cleanup_backup" else null
	var cleaned: Dictionary = RSTORE.save_current(evo, evo_first, gf,
		{"remove": cleanup_fail})
	if not cleaned["ok"] or str(cleaned["category"]) != "" \
			or str(cleaned["cleanup_warning"]) == "" \
			or not _go_sources_equal(_go_read_overlay(evo_dir), evo_first):
		fail("roster persistence: backup cleanup failure was reported as save failure")
	elif not _rp_exists(str(cleaned["backup_path"])) \
			or not _rs_same(_go_read_overlay(str(cleaned["backup_path"])), "TEAMS",
				evo_before["TEAMS"]):
		fail("roster persistence: cleanup failure did not preserve the backup")
	_rs_wipe_tree(RSTORE_DATA.path_join("rosters"))

	var root_before := _go_read_overlay(RSTORE_DATA)
	var root_backup_fail := func(_from, _to, phase): \
		return false if phase == "backup_target" else null
	var root_preserved: Dictionary = RSTORE.save_current(RosterSets.ORIGINAL,
		original_fixture, gf, {"rename": root_backup_fail})
	if root_preserved["ok"] or str(root_preserved["category"]) != RSTORE.SAVE_REPLACEMENT \
			or int(root_preserved["rollback_attempted"]):
		fail("roster persistence: root backup failure result")
	elif not _go_sources_equal(_go_read_overlay(RSTORE_DATA), root_before) \
			or not _rs_same(_go_read_overlay(RSTORE_DATA), "TEAMS",
				original_second["TEAMS"]):
		fail("roster persistence: root backup failure changed Current")

	var root_install_fail := func(_from, _to, phase): \
		return false if phase == "install_target" else null
	var root_rolled: Dictionary = RSTORE.save_current(RosterSets.ORIGINAL,
		original_fixture, gf, {"rename": root_install_fail})
	if root_rolled["ok"] or str(root_rolled["category"]) != RSTORE.SAVE_REPLACEMENT \
			or not root_rolled["rollback_attempted"] or not root_rolled["rollback_ok"]:
		fail("roster persistence: root install failure rollback")
	elif not _go_sources_equal(_go_read_overlay(RSTORE_DATA), root_before) \
			or not _rp_leftovers(RSTORE_DATA).is_empty():
		fail("roster persistence: root rollback did not restore cleanly")

	var root_unrecoverable := func(_from, _to, phase): \
		return false if phase == "install_target" or phase == "rollback_restore" else null
	var root_failed: Dictionary = RSTORE.save_current(RosterSets.ORIGINAL,
		original_fixture, gf, {"rename": root_unrecoverable})
	if root_failed["ok"] or str(root_failed["category"]) != RSTORE.SAVE_ROLLBACK \
			or not root_failed["rollback_attempted"] or root_failed["rollback_ok"]:
		fail("roster persistence: root rollback failure result")
	else:
		var recovery_found := false
		var old_teams_found := false
		for recovery_path in root_failed["recovery_paths"]:
			if _rp_exists(str(recovery_path)):
				recovery_found = true
			if FileAccess.file_exists(str(recovery_path)) \
					and FileAccess.get_file_as_bytes(str(recovery_path)) \
						== root_before["TEAMS"]:
				old_teams_found = true
		if not recovery_found or not old_teams_found:
			fail("roster persistence: root rollback failure recovery evidence")
	_rs_wipe_tree(RSTORE_DATA)
	_rp_write_root(root_before)

	var root_cleanup_fail := func(_path, _is_dir, phase): \
		return false if phase == "cleanup_backup" else null
	var root_cleaned: Dictionary = RSTORE.save_current(RosterSets.ORIGINAL,
		original_fixture, gf, {"remove": root_cleanup_fail})
	if not root_cleaned["ok"] or str(root_cleaned["category"]) != "" \
			or str(root_cleaned["cleanup_warning"]) == "" \
			or not _go_sources_equal(_go_read_overlay(RSTORE_DATA), original_fixture):
		fail("roster persistence: root cleanup failure was reported as save failure")
	elif (root_cleaned["backup_paths"] as Array).is_empty() \
			or not _rs_same(_go_read_overlay(RSTORE_DATA), "TEAMS",
				original_fixture["TEAMS"]):
		fail("roster persistence: root cleanup failure evidence")

	_rs_wipe_tree(RSTORE_TMP)
	gf.free()
	if failures == before:
		print("roster persistence: validation, staging, replacement, rollback, cleanup ok")

func _rp_with(fixture: Dictionary, key, value) -> Dictionary:
	var out := fixture.duplicate()
	out[key] = value
	return out

func _rp_exists(path: String) -> bool:
	return FileAccess.file_exists(path) or DirAccess.open(path) != null

func _rp_write_root(fixture: Dictionary) -> bool:
	for f in RSTORE.FILE_NAMES:
		if not _rs_write(RSTORE_DATA.path_join(str(f).to_lower() + ".db"), fixture[f]):
			return false
	return true

func _go_write_overlay(dir: String, fixture: Dictionary) -> bool:
	for f in RSTORE.FILE_NAMES:
		if not _rs_write(dir.path_join(str(f).to_lower() + ".db"), fixture[f]):
			return false
	return true

func _go_fixture(team_count: int, city: String) -> Dictionary:
	var teams := PackedByteArray()
	for _i in team_count:
		var rec := _crm_team_record("OVR", city, "Overlay")
		rec.encode_s32(0x4c, 0)
		teams.append_array(rec)
	var att := PackedByteArray()
	att.resize(0x14)
	var career := PackedByteArray()
	career.resize(0x28)
	var season := PackedByteArray()
	season.resize(0x2f)
	return {"TEAMS": teams, "KEY": _crm_key_record(0, 9, "C", "Overlay", "Player"),
		"ATT": att, "CAREER": career, "SEASON": season}

func evo_roster_tests() -> void:
	var fixture: String = RosterImport.GOALIE_HEADER + "\n" + RosterImport.SKATER_HEADER + "\n" \
		+ "0,Test,Goalie,UTA,G,1,8,9,10,11,12,13,9,0,2,4,10,11,12,13\n" \
		+ "1,Test,Left,UTA,F,99,7,6,5,4,3,2,1,0,15,14,13,12,11,10\n" \
		+ "2,Test,Right,SEA,D,2,15,14,13,12,11,10,9,15,8,7,6,5,4,3\n" \
		+ "3,Test,Bad,SEA,D,3,xx,16,-1,0,-5,999,,Q,7,,2,0,0,0\n"
	var parsed: Dictionary = RosterImport.parse_csv(fixture)
	var recs: Array = parsed["records"]
	if int(parsed["errors"]) != 0 or recs.size() != 4:
		fail("evo parse fixture records %d errors %d" % [recs.size(), int(parsed["errors"])])
		return
	var goalie_rec: Dictionary = recs[0]
	var left_rec: Dictionary = recs[1]
	var right_rec: Dictionary = recs[2]
	var bad_rec: Dictionary = recs[3]
	if not bool(goalie_rec["goalie"]) or bool(left_rec["goalie"]):
		fail("evo parse record types")
		return
	if String(goalie_rec["first"]) != "Test" or String(goalie_rec["team"]) != "UTA" \
			or int(goalie_rec["jno"]) != 1 or int(goalie_rec["wgt"]) != 8:
		fail("evo parse identity/fields")
		return
	if int(goalie_rec["pkc"]) != 13 or int(goalie_rec["glh"]) != 0 or int(goalie_rec["gvl"]) != 13:
		fail("evo parse goalie fields")
		return
	var gg: PackedByteArray = RosterImport.goalie_ratings(goalie_rec)
	if gg.size() != 0x10 or gg[0] != 1 or gg[1] != 13 or gg[2] != 12 or gg[3] != 11 \
			or gg[4] != 10 or gg[5] != 13 or gg[6] != 10 or gg[7] != 9 or gg[8] != 8 \
			or gg[9] != 0 or gg[10] != 11 or gg[11] != 12 or gg[12] != 0 or gg[15] != 0:
		fail("evo goalie mapping %s" % str(Array(gg)))
		return
	if RosterImport.goalie_glove_left(1) != 0 or RosterImport.goalie_glove_left(0) != 1:
		fail("evo goalie glove mapping")
		return
	var lg: PackedByteArray = RosterImport.skater_ratings(left_rec)
	var rg: PackedByteArray = RosterImport.skater_ratings(right_rec)
	if lg.size() != 0x14 or lg[0] != 1 or rg[0] != 0 or RosterImport.hand_left(15) != 0 \
			or RosterImport.fighting(15) != 7 or RosterImport.fighting(1) != 0:
		fail("evo hand/fighting mapping")
		return
	if lg[1] != 5 or lg[2] != 6 or lg[3] != 7 or lg[4] != 2 or lg[5] != 1 \
			or lg[6] != 15 or lg[7] != 14 or lg[9] != 11 or lg[10] != 4 \
			or lg[11] != 3 or lg[12] != 10 or lg[13] != 13 or lg[14] != 12 \
			or lg[8] != 8 or lg[19] != 8 or lg[15] != 7:
		fail("evo skater mapping %s" % str(Array(lg)))
		return
	if rg[1] != 13 or rg[2] != 14 or rg[3] != 15 or rg[6] != 8 or rg[7] != 7 \
			or rg[12] != 3 or rg[13] != 6 or rg[14] != 5:
		fail("evo skater min/max mapping %s" % str(Array(rg)))
		return
	var bg: PackedByteArray = RosterImport.skater_ratings(bad_rec)
	if bg[1] != 7 or bg[2] != 15 or bg[3] != 8 or bg[4] != 15 or bg[5] != 7 \
			or bg[6] != 7 or bg[7] != 7 or bg[13] != 2 or bg[0] != 1:
		fail("evo invalid field fallbacks %s" % str(Array(bg)))
		return
	var max_rec := {"hf": 15, "spd": 15, "agl": 15, "wgt": 15, "shp": 15, "chk": 15,
		"sth": 15, "sha": 15, "pas": 15, "ofa": 15, "dfa": 15, "agr": 15, "end": 15, "rgh": 15}
	var mg: PackedByteArray = RosterImport.skater_ratings(max_rec)
	if mg[1] != 15 or mg[2] != 15 or mg[3] != 15 or mg[19] != 8 or mg[0] != 0:
		fail("evo max values %s" % str(Array(mg)))
		return
	# missing name/team rows are invalid; malformed documents report an error
	var malformed := RosterImport.SKATER_HEADER + "\n" \
		+ "4,,Missing,UTA,F,1,7,7,7,7,7,7,7,0,7,7,7,7,7,7\n" \
		+ "5,NoTeam,Player,,F,1,7,7,7,7,7,7,7,0,7,7,7,7,7,7\n"
	var bad_parsed: Dictionary = RosterImport.parse_csv(malformed)
	if int(bad_parsed["errors"]) != 2 or (bad_parsed["records"] as Array).size() != 0:
		fail("evo malformed rows %s" % str(bad_parsed["errors"]))
		return
	if int(RosterImport.parse_csv("")["errors"]) != 1:
		fail("evo empty document")
		return
	# marked rows: both marker+index and marker+fields accepted
	var marked := RosterImport.SKATER_HEADER + "\n" \
		+ "Player,0,Test,Marked,UTA,F,1,8,9,10,11,12,13,14,15,0,10,11,12,13,14\n"
	var marked_parsed: Dictionary = RosterImport.parse_csv(marked)
	if int(marked_parsed["errors"]) != 0 or (marked_parsed["records"] as Array).size() != 1:
		fail("evo marked row parse")
		return
	if String((marked_parsed["records"] as Array)[0]["last"]) != "Marked":
		fail("evo marked row fields")
		return
	# team identity mapping: all source codes, including the two known new clubs
	if RosterImport.TEAM_MAP.size() != 28:
		fail("evo team map")
		return
	var map: Dictionary = {}
	for m in RosterImport.TEAM_MAP:
		map[String(m["code"])] = m
	if not map.has("CAR") or not map.has("COL") or not map.has("CBJ") or not map.has("MIN") \
			or not map.has("NSH") or not map.has("UTA") or not map.has("SEA") \
			or int(map["UTA"]["slot"]) != 21 or int(map["SEA"]["slot"]) != 22:
		fail("evo new identities")
		return
	# generated database: the modern NHL 26-27 set shares the 32-team TEAMS
	# structure (its player KEY/ATT/CAREER/SEASON are independent of the removed
	# Evo set, so only the team table is validated here)
	var modern: Dictionary = RosterSets.set_sources(NHL_26_27)
	if (modern["TEAMS"] as PackedByteArray).size() != 32 * RosterImport.TEAM_RECORD:
		fail("nhl2627 generated teams size")
		return
	var db := Database.open(modern["TEAMS"], modern["KEY"], modern["ATT"])
	if db == null or db.team_count() != 32:
		fail("nhl2627 generated database")
		return
	if db.load_team(21).abbrev != "UTA" or db.load_team(22).abbrev != "SEA" \
			or db.load_team(28).abbrev != "VAN" or db.load_team(29).abbrev != "VGK" \
			or db.load_team(30).abbrev != "WSH" or db.load_team(31).abbrev != "WPG":
		fail("nhl2627 generated names")
		return
	# the other generated sets are complete onboard databases
	var intl_src: Dictionary = RosterSets.set_sources(INTERNATIONAL_2627)
	var sm_src: Dictionary = RosterSets.set_sources(SM_LIIGA)
	if (intl_src["TEAMS"] as PackedByteArray).size() != 7 * RosterImport.TEAM_RECORD \
			or (sm_src["TEAMS"] as PackedByteArray).size() != 14 * RosterImport.TEAM_RECORD \
			or (sm_src["KEY"] as PackedByteArray).size() < 14 * 20 * RosterImport.KEY_RECORD:
		fail("additional generated sizes")
		return
	var idb := Database.open(intl_src["TEAMS"], intl_src["KEY"], intl_src["ATT"])
	var sdb := Database.open(sm_src["TEAMS"], sm_src["KEY"], sm_src["ATT"])
	if idb == null or idb.team_count() != 7 or idb.load_team(0).abbrev != "CAN" \
			or idb.load_team(6).abbrev != "SUI" \
			or idb.load_team(0).player(0) == null:
		fail("international generated database")
		return
	if sdb == null or sdb.team_count() != 14 or sdb.load_team(0).abbrev != "HIFK" \
			or sdb.load_team(13).abbrev != "JOKP":
		fail("sm-liiga generated database")
		return
	# every generated team has all four forward lines, three defence pairs,
	# both special units, two distinct goalies and extra attackers.
	var line_teams: Array = []
	for i in 32:
		line_teams.append(db.load_team(i))
	for i in 7:
		line_teams.append(idb.load_team(i))
	for i in 14:
		line_teams.append(sdb.load_team(i))
	for t in line_teams:
		var team: Database.TeamInfo = t
		if team == null or team.line_table.size() != 0x30:
			fail("generated line table missing")
			return
		for slot in 40:
			if _line_names(team, slot, 1)[0] == "":
				fail("generated line slot %d empty for %s" % [slot, team.abbrev])
				return
		for slot in [36, 37]:
			if team.player(int(team.line_table[slot])).position != "G":
				fail("generated goalie slot %d for %s" % [slot, team.abbrev])
				return
		if team.line_table[36] == team.line_table[37]:
			fail("generated duplicate goalies for %s" % team.abbrev)
			return
		for i in 3:
			if _line_names(team, i * 3, 3).size() != 3:
				fail("generated forward line %d for %s" % [i, team.abbrev])
				return
		for i in 3:
			if team.player(int(team.line_table[12 + i * 2])).position != "D" \
					or team.player(int(team.line_table[13 + i * 2])).position != "D":
				fail("generated defence pair %d for %s" % [i, team.abbrev])
				return
	if RosterSets.set_of_bytes(intl_src["TEAMS"]) != INTERNATIONAL_2627 \
			or RosterSets.set_of_bytes(sm_src["TEAMS"]) != SM_LIIGA \
			or RosterSets.set_of_bytes(modern["TEAMS"]) != NHL_26_27:
		fail("generated set detection")
		return
	# conversion: Genesis colour words (linear levels) and the SM-Liiga 0..6
	# skill scale, without touching weight or handedness
	if RosterSets.NI.genesis_word("#b6ffff") != 0x0eea \
			or RosterSets.NI.hex_pc("#b6ffff") != [45, 63, 63] \
			or RosterSets.NI.hex_pc("#6d6d6d") != [27, 27, 27]:
		fail("genesis palette conversion")
		return
	var phead := "Team,Team name,Order,Position,Name,Jersey,Overall,Wgt,Agl,Spd,OfA,DfA,ShP (G: PkC),Chk (G: L@0),H/F (G: GlH),StH (G: L@0),ShA (G: L@0),End (G: StR),Rgh (G: StL),Pas (G: GvR),Agr (G: GvL)\n"
	var prow := RosterSets.NI.parse_players(phead \
		+ "1,Test,1,C,Test Player,9,60,7,6,3,4,5,2,1,1,1,1,1,1,1,1\n", true)
	var pr: Dictionary = (prow["records"] as Array)[0]
	if int(prow["errors"]) != 0 or int(pr["agl"]) != 15 or int(pr["spd"]) != 8 \
			or int(pr["dfa"]) != 13 or int(pr["chk"]) != 3 or int(pr["wgt"]) != 7 \
			or int(pr["hf"]) != 1 or str(pr["last"]) != "Player":
		fail("noseweb rating scale/fields %s" % str(pr))
		return
	# small generated sets still build a complete engine league (28 TEAMS
	# records with empty unused slots) and keep only their own clubs
	var isources: Dictionary = RosterSets.league_sources(LEAGUE_INTL2627, false)
	if (isources["TEAMS"] as PackedByteArray).size() != 28 * RosterImport.TEAM_RECORD:
		fail("international league teams size")
		return
	League.delete("INTLTEST")
	var il := League.assemble_league("INTLTEST", isources, [0], true, Session.save_block(),
		Session.option_flags, false, MatchSettings.CAM_CLOSE, true, [0, 1, 2, 3, 4, 5],
		League.pinfo_create([0]), {"conf": 1, "div": 1, "cgames": 1, "dgames": 1})
	if il == null or il.custom_teams() != [0, 1, 2, 3, 4, 5] or il.custom_game_count() < 1:
		fail("international league create")
		League.delete("INTLTEST")
		return
	il.save()
	var io := League.open("INTLTEST")
	League.delete("INTLTEST")
	if io == null or io.custom_teams() != [0, 1, 2, 3, 4, 5] \
			or RosterSets.set_of_bytes(io.file("TEAMS")) != INTERNATIONAL_2627:
		fail("international league save/reopen")
		return
	var iodb := Database.open(io.file("TEAMS"), io.file("KEY"), io.file("ATT"))
	# the seven International 26-27 sides occupy slots 0..6; the padded league
	# slots beyond them stay empty.
	if iodb == null or iodb.load_team(0).abbrev != "CAN" \
			or iodb.load_team(6).abbrev != "SUI" or iodb.load_team(6).player(0) == null \
			or iodb.load_team(7).player(0) != null:
		fail("international league empty slots")
		return
	# appearance: matching identities reuse the slot logo/palette; the modern
	# NHL 26-27 identities (CAR/COL/CBJ/MIN/NSH/SEA/UTA) use their generated records
	if RosterSets.logo_index(0, NHL_26_27) != 0 \
			or RosterSets.logo_index(24, NHL_26_27) != 24 \
			or RosterSets.logo_index(21, NHL_26_27) != -1 \
			or RosterSets.logo_index(22, NHL_26_27) != -1 \
			or RosterSets.logo_index(21, RosterSets.ORIGINAL) != 21:
		fail("nhl2627 team appearance")
		return
	# set discoverability: every retained set is an Exhibition/Custom team
	# source, listed in the shared Set row order.
	if Array(RosterSets.installed_names()).slice(0, 5) != ["NHL 94-95 Original", "SM-Liiga 92-93",
			"SM-Liiga 26-27", "NHL 26-27", "International 26-27"] \
			or Session.LEAGUE_SETS != ["Custom", "NHL 94-95 Original"]:
		fail("roster set names")
		return
	var cur: Dictionary = RosterSets.league_sources(RosterSets.LEAGUE_CUSTOM, false)
	var orig: Dictionary = RosterSets.league_sources(RosterSets.LEAGUE_ORIGINAL, false)
	var modern_src: Dictionary = RosterSets.league_sources(LEAGUE_NHL2627, false)
	# (a league gives the goalies of a generated set room for their whole records: LeagueDataTests)
	var spaced := {}
	for n in RosterSets.EVO_FILES:
		spaced[n] = (modern[n] as PackedByteArray).duplicate()
	RosterSets.space_goalies(spaced)
	for n in League.FILES:
		if (orig[n] as PackedByteArray) != (cur[n] as PackedByteArray):
			fail("original league source changed: " + str(n))
			return
		if n in RosterSets.EVO_FILES:
			if (modern_src[n] as PackedByteArray) != (spaced[n] as PackedByteArray):
				fail("nhl2627 league source " + str(n))
				return
		elif (modern_src[n] as PackedByteArray) != (cur[n] as PackedByteArray):
			fail("nhl2627 league source leaked " + str(n))
			return
	var before_teams: PackedByteArray = (modern["TEAMS"] as PackedByteArray).duplicate()
	modern_src["TEAMS"][0] = int(modern_src["TEAMS"][0]) ^ 0xff
	if RosterSets.set_sources(NHL_26_27)["TEAMS"] != before_teams:
		fail("nhl2627 source mutated by league copy")
		return
	if RosterSets.exhibition_database(RosterSets.ORIGINAL).load_team(6).abbrev != "HFD":
		fail("original exhibition database changed")
		return
	# the set creates a real league copy with its players and no shared data
	League.delete("NHL2627T")
	var l := League.create("NHL2627T", RosterSets.league_sources(LEAGUE_NHL2627, false), [0], false)
	if l == null:
		fail("nhl2627 league create")
		return
	var ldb := Database.open(l.file("TEAMS"), l.file("KEY"), l.file("ATT"))
	if ldb == null or ldb.load_team(21).abbrev != "UTA" or ldb.load_team(22).abbrev != "SEA":
		fail("nhl2627 league roster")
		League.delete("NHL2627T")
		return
	l.save()
	var back := League.open("NHL2627T")
	if back == null or not RosterSets.is_generated_league(back) \
			or Database.open(back.file("TEAMS"), back.file("KEY"), back.file("ATT")).load_team(22).abbrev != "SEA":
		fail("nhl2627 league save/reopen")
		League.delete("NHL2627T")
		return
	var lteams: PackedByteArray = l.file("TEAMS").duplicate()
	lteams[0] = lteams[0] ^ 0xff
	l.files["TEAMS"] = lteams
	if RosterSets.set_sources(NHL_26_27)["TEAMS"] != before_teams:
		fail("nhl2627 league write leaked into source")
		League.delete("NHL2627T")
		return
	League.delete("NHL2627T")
	# set row and switching are wired into the existing Exhibition/FrontMenu
	var fm := _fn_ex_harness()
	var hub: MenuHub = fm.cols[1]
	var labels := PackedStringArray()
	for e in hub.current_menu().entries:
		labels.append((e as MenuHub.Entry).text)
	var at := labels.find("Set")
	if at < 0 or (hub.current_menu().entries[at] as MenuHub.Entry).values != RosterSets.installed_names():
		fail("evo exhibition Set row")
		return
	var keep_ex := Session.exhibition_set
	var keep_lines := Session.line_override.duplicate()
	var keep_scr := Session.scratches.duplicate()
	Session.set_exhibition_set(0, RosterSets.ORIGINAL)
	Session.set_exhibition_set(1, RosterSets.ORIGINAL)
	var sw := _fn_ex_harness()
	sw.roster_db = RosterSets.exhibition_database(RosterSets.ORIGINAL)
	Session.set_exhibition_set(0, NHL_26_27)
	sw._switch_roster_set(0)
	if sw.roster_db == null or (sw.ex["teams"] as Array).size() != 32 \
			or sw.roster_db.load_team(21).abbrev != "UTA":
		fail("evo set switch")
		Session.exhibition_set = keep_ex
		Session.line_override = keep_lines
		Session.scratches = keep_scr
		return
	Session.exhibition_set = keep_ex
	Session.line_override = keep_lines
	Session.scratches = keep_scr
	var run := LeagueSetup.make_run(LeagueSetup.SETUP_ORIGINAL,
		[{"idx": 21, "name": "Utah"}], 0x7bff, false, 1, "NHL 26-27")
	if run.middle_rows()[0] != "Set: NHL 26-27":
		fail("evo setup set label %s" % str(run.middle_rows()))
		return
	var gf := RosterSets._game_files()
	var hp: PackedByteArray = gf.read_raw("homepals.bin")
	var ap: PackedByteArray = gf.read_raw("awaypals.bin")
	var palettes: Array = RosterSets.palette_files(hp, ap, true)
	if GamePalette.build(gf.read_raw("rinkpal.qfs"), palettes[0], palettes[1],
			RosterSets.GENERIC_PALETTE, RosterSets.GENERIC_PALETTE) == null:
		fail("evo generic palette build")
		return
	# generated jerseys keep the original team remap and shade structure:
	# neutral mid tones take the primary colour, accents take the secondary,
	# away jerseys keep their white/grey block
	var tpl_h := hp.slice(0, 0x1c0)
	var tpl_a := ap.slice(0, 0x1c0)
	var jok_colors := ["#92ffff", "#b600ff", "#000000", "#000000", "#240024",
		"#490049", "#db9292", "#b66d6d", "#006d49", "#00926d", "#b600ff",
		"#dbdbdb", "#ffffff", "#b6b6b6", "#db9249", "#4992b6"]
	var jh := RosterSets.NI.palette_record(jok_colors, tpl_h, false)
	var ja := RosterSets.NI.palette_record(jok_colors, tpl_a, true)
	for i in 0x100:
		if jh[0xc0 + i] != tpl_h[0xc0 + i] or ja[0xc0 + i] != tpl_a[0xc0 + i]:
			fail("generated palette remap")
			return
	var jh5 := _palette_rgb(jh, 5)
	if jh5[0] == jh5[1] and jh5[1] == jh5[2]:
		fail("generated home jersey not tinted")
		return
	var jh8 := _palette_rgb(jh, 8)
	if jh8[1] <= jh8[0] or jh8[2] <= jh8[0]:
		fail("generated accent colour")
		return
	var jh14 := _palette_rgb(jh, 14)
	if jh14[0] < 55 or jh14[1] < 55 or jh14[2] < 50:
		fail("generated white trim")
		return
	if _palette_rgb(ja, 5) != _palette_rgb(tpl_a, 5):
		fail("generated away shading")
		return
	# independent Exhibition sets: switching home must not touch away
	var keep_home := Session.exhibition_set_for(0)
	var keep_away := Session.exhibition_set_for(1)
	Session.set_exhibition_set(0, RosterSets.ORIGINAL)
	Session.set_exhibition_set(1, RosterSets.ORIGINAL)
	var ix := FrontMenu.new(null)
	ix.reset_exhibition()
	Session.set_exhibition_set(0, NHL_26_27)
	ix._switch_roster_set(0)
	if Session.exhibition_set_for(0) != NHL_26_27 \
			or Session.exhibition_set_for(1) != RosterSets.ORIGINAL \
			or (ix.ex["teams_home"] as Array).size() != 32 \
			or (ix.ex["teams_away"] as Array).size() != 28 \
			or (ix.roster_dbs[0] as Database).load_team(21).abbrev != "UTA" \
			or (ix.roster_dbs[1] as Database).load_team(0).abbrev != "BOS":
		fail("independent exhibition sets")
		Session.set_exhibition_set(0, keep_home)
		Session.set_exhibition_set(1, keep_away)
		return
	Session.set_exhibition_set(0, keep_home)
	Session.set_exhibition_set(1, keep_away)
	# the smaller generated sets are selectable in the same Exhibition row
	var small := FrontMenu.new(null)
	small.reset_exhibition()
	Session.set_exhibition_set(0, INTERNATIONAL_2627)
	small._switch_roster_set(0)
	if (small.ex["teams_home"] as Array).size() != 7 \
			or (small.roster_dbs[0] as Database).load_team(0).abbrev != "CAN" \
			or (small.roster_dbs[0] as Database).load_team(6).abbrev != "SUI":
		fail("international exhibition switch")
		Session.set_exhibition_set(0, keep_home)
		Session.set_exhibition_set(1, keep_away)
		return
	Session.set_exhibition_set(0, SM_LIIGA)
	small._switch_roster_set(0)
	if (small.ex["teams_home"] as Array).size() != 14 \
			or (small.roster_dbs[0] as Database).load_team(0).abbrev != "HIFK":
		fail("sm-liiga exhibition switch")
		Session.set_exhibition_set(0, keep_home)
		Session.set_exhibition_set(1, keep_away)
		return
	Session.set_exhibition_set(0, keep_home)
	Session.set_exhibition_set(1, keep_away)
	# mixed setup: original Boston + SM-Liiga HIFK coexist, destination slots
	# remap independently and the source map survives the league copy.
	var mixed_teams := RosterSets.mixed_team_entries()
	var mr := LeagueSetup.make_run(LeagueSetup.SETUP_CUSTOM, mixed_teams, Session.option_flags,
		false, MatchSettings.CAM_CLOSE, "Mixed sets", true)
	var orig_at := -1
	var sm_at := -1
	for i in mixed_teams.size():
		var e: Dictionary = mixed_teams[i]
		if int(e.get("set", -1)) == RosterSets.ORIGINAL and int(e.get("src", -1)) == 0:
			orig_at = i
		elif int(e.get("set", -1)) == SM_LIIGA and int(e.get("src", -1)) == 0:
			sm_at = i
	if orig_at < 0 or sm_at < 0:
		fail("mixed setup source entries")
		return
	mr.sel_pos = orig_at
	mr._add_sel()
	mr.sel_pos = sm_at
	mr._add_sel()
	var sm := mr.source_map()
	var src_sets := []
	var src_slots := []
	for k in sm:
		src_sets.append(int((sm[k] as Dictionary)["set"]))
		src_slots.append(int((sm[k] as Dictionary)["src"]))
	src_sets.sort()
	src_slots.sort()
	if mr.included.size() != 2 or sm.size() != 2 \
			or src_sets != [RosterSets.ORIGINAL, SM_LIIGA] \
			or src_slots != [0, 0]:
		fail("mixed setup source map %s" % str(sm))
		return
	League.delete("MIXTEST")
	var msrc := RosterSets.mixed_league_sources(sm, false)
	var ml := League.assemble_league("MIXTEST", msrc, [0], true, Session.save_block(),
		Session.option_flags, false, MatchSettings.CAM_CLOSE, true, [0, 1],
		League.pinfo_create([0]), {"conf": 1, "div": 1, "cgames": 1, "dgames": 1})
	ml.save()
	var mo := League.open("MIXTEST")
	League.delete("MIXTEST")
	if mo == null or mo.custom_teams() != [0, 1] or not mo.has_custom_schedule() \
			or mo.custom_game_count() != 1 or mo.next_fixture_for(0) != 0:
		fail("mixed league schedule/save")
		return
	var mdb := Database.open(mo.file("TEAMS"), mo.file("KEY"), mo.file("ATT"))
	if mo.file("RSET") != msrc["RSET"] or mdb.load_team(0).abbrev != "BOS" \
			or mdb.load_team(1).abbrev != "HIFK" \
			or mdb.load_team(1).player(0).last != sdb.load_team(0).player(0).last \
			or mdb.load_team(0).player(0).last != "Donato":
		fail("mixed league identities/save")
		return
	# a saved highlight wears the kits of the sets its teams came from
	var rec := PackedByteArray()
	rec.resize(0x40)
	rec[2] = 1
	var shown: Dictionary = load("res://frontend/FrontEnd.gd").saved_highlight_setup(rec, mo)
	if [shown["set_home"], shown["appearance_home"], shown["set_away"], shown["appearance_away"]] \
			!= [SM_LIIGA, 0, RosterSets.ORIGINAL, 0] or shown["db"].load_team(1).abbrev != "HIFK":
		fail("mixed league highlight setup %s" % str(shown))
		return
	print("generated roster sets: parser, mappings, generated data, logos, set wiring, mixed sets and league copy ok")
