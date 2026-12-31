extends "res://tests/TestSuite.gd"
## CentralRegistryUiTests: split out of the former single-file tests/run_tests.gd.
## The runner (tests/run_tests.gd) calls the entry points in the original order.

## Changing two fields in the editor and pressing Cancel leaves both the model
## and previously staged edits untouched; reopening shows the original values.
func central_registry_editor_cancel_tests() -> void:
	var before := failures
	var model := CRM.new()
	var data = model.open_set(NHL_26_27, _cr_edit_fixture(32), "Cancel Fixture")
	if data == null:
		fail("player cancel: fixture")
		return
	var staged = model.player_edit(NHL_26_27,
		model.team_players(NHL_26_27, 0)[1])
	staged.set_number(22)
	if not staged.commit()["ok"] or not model.is_dirty(NHL_26_27):
		fail("player cancel: staged model edit")
		return
	var staged_key: PackedByteArray = (data.files["KEY"] as PackedByteArray).duplicate()
	var staged_att: PackedByteArray = (data.files["ATT"] as PackedByteArray).duplicate()
	var reg = CRS.new(model)
	if not _go_select_set(reg, 0, NHL_26_27):
		fail("player cancel: selecting the fixture set")
		return
	reg.focus_selector(0, CRS.FOCUS_PLAYERS)
	reg.row_click(0, 0)
	reg.handle_key(MenuHub.ENTER)
	if reg.popup_kind != "player":
		fail("player cancel: editor did not open")
		return
	if not _crs_set_popup_text(reg, "First Name:", "Cancelled") \
			or not _crs_set_popup_text(reg, "Jersey Number:", "24"):
		fail("player cancel: changing two fields")
		return
	if reg.popup_edit.first != "Cancelled" or int(reg.popup_edit.number) != 24:
		fail("player cancel: draft values not changed")
		return
	reg.popup_index = _crs_popup_index(reg, "Cancel")
	reg.handle_key(MenuHub.ENTER)
	if reg.popup_kind != "":
		fail("player cancel: popup did not close")
		return
	var after: Array = model.team_players(NHL_26_27, 0)
	if after[0].first != "First" or after[0].number != 10 \
			or after[1].number != 22 or not model.is_dirty(NHL_26_27) \
			or (data.files["KEY"] as PackedByteArray) != staged_key \
			or (data.files["ATT"] as PackedByteArray) != staged_att:
		fail("player cancel: model or staged edit changed")
		return
	reg.handle_key(MenuHub.ENTER)
	if reg.popup_kind != "player" or reg.popup_edit == null \
			or reg.popup_edit.first != "First" or int(reg.popup_edit.number) != 10 \
			or not reg.popup_labels[0].begins_with("First Name: First") \
			or not reg.popup_labels[2].begins_with("Jersey Number: 10"):
		fail("player cancel: reopened values")
		return
	reg.popup_index = _crs_popup_index(reg, "Cancel")
	reg.handle_key(MenuHub.ENTER)
	if failures == before:
		print("player editor cancel: two fields discarded, staged model edit preserved ok")

## The screen's save-failure path is exercised through a model whose first
## save fails and whose second save runs normally.
class _CRSFailingSaveModel extends CentralRegistryModel:
	var failures_left := 0
	func save_set(set_index: int, mode: int = CentralRegistryModel.MODE_CURRENT,
			game_files_override: Node = null, hooks: Dictionary = {}) -> Dictionary:
		if failures_left > 0:
			failures_left -= 1
			return {"ok": false, "category": "staging",
				"error": "Injected save failure", "dirty": is_dirty(set_index, mode),
				"changed": true}
		return super.save_set(set_index, mode, game_files_override, hooks)

func central_registry_editor_save_tests() -> void:
	var before := failures
	_rs_wipe_tree(RSTORE_TMP)
	var GF := load("res://autoload/GameFiles.gd")
	var gf: Node = GF.new()
	gf.use_data = true
	gf.data_dir = RSTORE_DATA
	var model := _CRSFailingSaveModel.new(gf)
	var data = model.open_set(NHL_26_27, _cr_edit_fixture(32), "UI Save Fixture")
	if data == null:
		fail("player save UI: fixture")
		_rs_wipe_tree(RSTORE_TMP)
		gf.free()
		return
	model.failures_left = 1
	var reg = CRS.new(model)
	if not _go_select_set(reg, 0, NHL_26_27):
		fail("player save UI: selecting the fixture set")
		_rs_wipe_tree(RSTORE_TMP)
		gf.free()
		return
	reg.focus_selector(0, CRS.FOCUS_PLAYERS)
	reg.row_click(0, 0)
	reg.handle_key(MenuHub.ENTER)
	if not _crs_set_popup_text(reg, "First Name:", "Retry") \
			or not _crs_set_popup_text(reg, "Jersey Number:", "42"):
		fail("player save UI: field entry")
		_rs_wipe_tree(RSTORE_TMP)
		gf.free()
		return
	reg.popup_index = _crs_popup_index(reg, "Save Changes")
	reg.handle_key(MenuHub.ENTER)
	if reg.popup_kind != "player" or not reg.popup_notice.contains("Save failed") \
			or not model.is_dirty(NHL_26_27) or reg.popup_edit == null \
			or reg.popup_edit.first != "Retry" or int(reg.popup_edit.number) != 42 \
			or not reg.popup_labels[0].contains("Retry") \
			or not reg.popup_labels[2].contains("42"):
		fail("player save UI: failure feedback/values")
		_rs_wipe_tree(RSTORE_TMP)
		gf.free()
		return
	reg.popup_index = _crs_popup_index(reg, "Save Changes")
	reg.handle_key(MenuHub.ENTER)
	if reg.popup_kind != "" or model.is_dirty(NHL_26_27):
		fail("player save UI: retry did not close/refresh")
		_rs_wipe_tree(RSTORE_TMP)
		gf.free()
		return
	var saved: Database.Player = model.team_players(NHL_26_27, 0)[0]
	var overlay := _go_read_overlay(RSTORE.generated_overlay_path(NHL_26_27, gf))
	if saved.first != "Retry" or saved.number != 42 \
			or Database.cstring(overlay["KEY"], saved.key + 3, 16) != "Retry" \
			or (overlay["KEY"] as PackedByteArray)[saved.key + 1] != 42 \
			or not reg.row_text(0, 0).contains("Retry"):
		fail("player save UI: saved/reloaded values")
	if not _rp_leftovers(RSTORE_DATA).is_empty():
		fail("player save UI: temp files left behind")
	_rs_wipe_tree(RSTORE_TMP)
	gf.free()
	if failures == before:
		print("player editor save UI: failure shown, draft kept, retry saved ok")

class _CRSCreateFailingModel extends CentralRegistryModel:
	var failures_left := 0
	func create_free_agent(set_index: int, create: CentralRegistryModel.PlayerCreate,
			mode: int = CentralRegistryModel.MODE_CURRENT, game_files_override: Node = null,
			hooks: Dictionary = {}) -> Dictionary:
		if failures_left > 0:
			failures_left -= 1
			return {"ok": false, "category": "staging",
				"error": "Injected create failure", "dirty": is_dirty(set_index, mode),
				"changed": false, "key": -1}
		return super.create_free_agent(set_index, create, mode, game_files_override, hooks)

func central_registry_create_ui_tests() -> void:
	var before := failures
	_rs_wipe_tree(RSTORE_TMP)
	var GF := load("res://autoload/GameFiles.gd")
	var gf: Node = GF.new()
	gf.use_data = true
	gf.data_dir = RSTORE_DATA
	var model := _CRSCreateFailingModel.new(gf)
	var data = model.open_set(NHL_26_27, _cr_create_empty_fixture(32), "Create UI")
	if data == null:
		fail("create UI: fixture")
		_rs_wipe_tree(RSTORE_TMP)
		gf.free()
		return
	var reg = CRS.new(model)
	if not _go_select_set(reg, 0, NHL_26_27):
		fail("create UI: set selection")
		_rs_wipe_tree(RSTORE_TMP)
		gf.free()
		return
	if reg.can_create(0):
		fail("create UI: action shown for a normal team")
		_rs_wipe_tree(RSTORE_TMP)
		gf.free()
		return
	reg.focus_selector(0, CRS.FOCUS_TEAM)
	reg.handle_key(MenuHub.ENTER)
	reg.popup_index = reg.popup_labels.size() - 1
	reg.handle_key(MenuHub.ENTER)
	if not reg.can_create(0) or not reg.rows_for_column(0).is_empty():
		fail("create UI: empty free-agent action")
		_rs_wipe_tree(RSTORE_TMP)
		gf.free()
		return
	var ui_gf := _make_gf()
	var paper: RefCounted = load("res://tests/suites/LockerRoomTests.gd").Paper.new(ui_gf)
	var bad: String = paper.wrong(reg.page())
	if bad != "" or not CRS.FOCUS_CREATE in paper.hits("head0") or CRS.FOCUS_CREATE in paper.hits("head1"):
		fail("create UI: action hit rect " + bad)
		_rs_wipe_tree(RSTORE_TMP)
		gf.free()
		return
	paper.done()
	ui_gf.free()
	reg.point({"row": -1, "answer": -1, "own": {"a": "head0", "b": CRS.FOCUS_CREATE}}, true)
	reg.handle_key(MenuHub.ENTER)
	if int(reg.focus[0]) != CRS.FOCUS_CREATE or reg.popup_kind != "create_kind":
		fail("create UI: action mouse dispatch")
		_rs_wipe_tree(RSTORE_TMP)
		gf.free()
		return
	reg.close_popup()
	reg.focus_selector(0, CRS.FOCUS_TEAM)
	reg.handle_key(MenuHub.DOWN)
	if int(reg.focus[0]) != CRS.FOCUS_CREATE:
		fail("create UI: navigation to the action")
		_rs_wipe_tree(RSTORE_TMP)
		gf.free()
		return
	reg.handle_key(MenuHub.ENTER)
	if reg.popup_kind != "create_kind" \
			or reg.popup_labels != PackedStringArray(["Player", "Goalie"]):
		fail("create UI: kind picker")
		_rs_wipe_tree(RSTORE_TMP)
		gf.free()
		return
	reg.handle_key(MenuHub.ENTER)
	if reg.popup_kind != "create" or reg.popup_title != "Create Player" \
			or reg.popup_edit == null or reg.popup_edit.goalie \
			or reg.popup_labels[reg.popup_labels.size() - 2] != "Create Player" \
			or reg.popup_labels[reg.popup_labels.size() - 1] != "Cancel":
		fail("create UI: skater form")
		_rs_wipe_tree(RSTORE_TMP)
		gf.free()
		return
	if not _crs_set_popup_text(reg, "First Name:", "Uusi") \
			or not _crs_set_popup_text(reg, "Last Name:", "Pelaaja") \
			or not _crs_set_popup_text(reg, "Jersey Number:", "42") \
			or not _crs_set_popup_text(reg, "Speed:", "80"):
		fail("create UI: skater field entry")
		_rs_wipe_tree(RSTORE_TMP)
		gf.free()
		return
	var position_at := _crs_popup_index(reg, "Position:")
	reg.popup_index = position_at
	reg.handle_key(MenuHub.RIGHT)
	if reg.popup_edit.position != "L" or int(reg.popup_edit.rating(1)) != 11:
		fail("create UI: position/rating entry")
		_rs_wipe_tree(RSTORE_TMP)
		gf.free()
		return
	model.failures_left = 1
	reg.popup_index = _crs_popup_index(reg, "Create Player")
	reg.handle_key(MenuHub.ENTER)
	if reg.popup_kind != "create" or not reg.popup_notice.contains("Create failed") \
			or not model.free_agents(NHL_26_27).is_empty() or model.is_dirty(NHL_26_27) \
			or reg.popup_edit.first != "Uusi" or int(reg.popup_edit.number) != 42:
		fail("create UI: failure feedback/draft")
		_rs_wipe_tree(RSTORE_TMP)
		gf.free()
		return
	reg.popup_index = _crs_popup_index(reg, "Create Player")
	reg.handle_key(MenuHub.ENTER)
	if reg.popup_kind != "" or model.is_dirty(NHL_26_27) \
			or model.free_agents(NHL_26_27).size() != 1 \
			or int(reg.focus[0]) != CRS.FOCUS_PLAYERS:
		fail("create UI: retry/selection")
		_rs_wipe_tree(RSTORE_TMP)
		gf.free()
		return
	var saved: Database.Player = model.free_agents(NHL_26_27)[0]
	if saved.first != "Uusi" or saved.last != "Pelaaja" or saved.number != 42 \
			or saved.position != "L" or not reg.row_text(0, 0).contains("Pelaaja"):
		fail("create UI: saved skater")
		_rs_wipe_tree(RSTORE_TMP)
		gf.free()
		return

	reg.focus_selector(0, CRS.FOCUS_TEAM)
	reg.handle_key(MenuHub.DOWN)
	reg.handle_key(MenuHub.ENTER)
	reg.popup_index = 1
	reg.handle_key(MenuHub.ENTER)
	if reg.popup_kind != "create" or reg.popup_title != "Create Goalie" \
			or reg.popup_edit == null or not reg.popup_edit.goalie \
			or reg.popup_edit.position != "G" or reg.popup_labels.size() != 17:
		fail("create UI: goalie form")
		_rs_wipe_tree(RSTORE_TMP)
		gf.free()
		return
	if not _crs_set_popup_text(reg, "First Name:", "Maalivahti") \
			or not _crs_set_popup_text(reg, "Last Name:", "Testi") \
			or not _crs_set_popup_text(reg, "Jersey Number:", "60"):
		fail("create UI: goalie field entry")
		_rs_wipe_tree(RSTORE_TMP)
		gf.free()
		return
	reg.popup_index = _crs_popup_index(reg, "Create Player")
	reg.handle_key(MenuHub.ENTER)
	if reg.popup_kind != "" or model.free_agents(NHL_26_27).size() != 2 \
			or not model.free_agents(NHL_26_27)[1].goalie:
		fail("create UI: goalie create")
		_rs_wipe_tree(RSTORE_TMP)
		gf.free()
		return

	if not _go_select_database(reg, 0, CRM.MODE_ORIGINAL):
		fail("create UI: Original selection")
		_rs_wipe_tree(RSTORE_TMP)
		gf.free()
		return
	reg.focus_selector(0, CRS.FOCUS_TEAM)
	reg.handle_key(MenuHub.ENTER)
	reg.popup_index = reg.popup_labels.size() - 1
	reg.handle_key(MenuHub.ENTER)
	reg.focus_selector(0, CRS.FOCUS_CREATE)
	if reg.can_create(0) or int(reg.focus[0]) != CRS.FOCUS_TEAM:
		fail("create UI: Original action/focus")
		_rs_wipe_tree(RSTORE_TMP)
		gf.free()
		return
	_rs_wipe_tree(RSTORE_TMP)
	gf.free()
	if failures == before:
		print("create free agent UI: action, kind, forms, failure/retry, selection, Original ok")

class _CRSTransferFailingModel extends CentralRegistryModel:
	var failures_left := 0
	func transfer_player(source_set_index: int, source_mode: int, source_team: int,
			player: Database.Player, destination_set_index: int, destination_mode: int,
			destination_team: int, game_files_override: Node = null,
			hooks: Dictionary = {}) -> Dictionary:
		if failures_left > 0:
			failures_left -= 1
			return {"ok": false, "category": "staging",
				"error": "Injected transfer failure", "dirty": true,
				"changed": false}
		return super.transfer_player(source_set_index, source_mode, source_team, player,
			destination_set_index, destination_mode, destination_team,
			game_files_override, hooks)

func central_registry_transfer_ui_tests() -> void:
	var before := failures
	_rs_wipe_tree(RSTORE_TMP)
	var GF := load("res://autoload/GameFiles.gd")
	var gf: Node = GF.new()
	gf.use_data = true
	gf.data_dir = RSTORE_DATA
	var fixture := _ctr_transfer_fixture()
	var model := CRM.new(gf)
	var data = model.open_set(NHL_26_27, fixture, "Transfer UI")
	model.open_set(INTERNATIONAL_2627, _ctr_transfer_fixture(), "Other UI")
	if data == null:
		fail("transfer UI: fixture")
		_rs_wipe_tree(RSTORE_TMP)
		gf.free()
		return
	var reg = CRS.new(model)
	if not _go_select_set(reg, 0, NHL_26_27) \
			or not _go_select_set(reg, 1, NHL_26_27):
		fail("transfer UI: set selection")
		_rs_wipe_tree(RSTORE_TMP)
		gf.free()
		return
	_ctr_screen_team(reg, 0, 0)
	_ctr_screen_team(reg, 1, 1)
	if _ctr_screen_player(reg, 0, "Move") < 0 \
			or not reg.transfer_available() \
			or reg.transfer_label() != "Transfer to Roster 2":
		fail("transfer UI: transfer availability")
		_rs_wipe_tree(RSTORE_TMP)
		gf.free()
		return
	_ctr_screen_team(reg, 1, 0)
	if reg.transfer_available():
		fail("transfer UI: same team action shown")
		_rs_wipe_tree(RSTORE_TMP)
		gf.free()
		return
	_ctr_screen_team(reg, 1, 1)
	if not _go_select_set(reg, 1, INTERNATIONAL_2627):
		fail("transfer UI: cross-set selection")
		_rs_wipe_tree(RSTORE_TMP)
		gf.free()
		return
	_ctr_screen_team(reg, 1, 1)
	if reg.transfer_available():
		fail("transfer UI: cross-set action shown")
		_rs_wipe_tree(RSTORE_TMP)
		gf.free()
		return
	if not _go_select_set(reg, 1, NHL_26_27):
		fail("transfer UI: set restore")
		_rs_wipe_tree(RSTORE_TMP)
		gf.free()
		return
	_ctr_screen_free_agents(reg, 0)
	_ctr_screen_free_agents(reg, 1)
	if reg.transfer_available():
		fail("transfer UI: free-agent no-op shown")
		_rs_wipe_tree(RSTORE_TMP)
		gf.free()
		return
	_ctr_screen_team(reg, 0, 0)
	_ctr_screen_team(reg, 1, 1)
	_ctr_screen_player(reg, 0, "Move")
	reg.handle_key(MenuHub.ENTER)
	if reg.popup_kind != "player" or reg.popup_labels.size() < 3 \
			or reg.popup_labels[reg.popup_labels.size() - 3] != "Save Changes" \
			or reg.popup_labels[reg.popup_labels.size() - 2] != "Transfer to Roster 2" \
			or reg.popup_labels[reg.popup_labels.size() - 1] != "Cancel":
		fail("transfer UI: action order")
		_rs_wipe_tree(RSTORE_TMP)
		gf.free()
		return
	if not _crs_set_popup_text(reg, "Jersey Number:", "15"):
		fail("transfer UI: draft entry")
		_rs_wipe_tree(RSTORE_TMP)
		gf.free()
		return
	reg.popup_index = _crs_popup_index(reg, "Transfer to Roster 2")
	reg.handle_key(MenuHub.ENTER)
	if reg.popup_kind != "player" \
			or reg.popup_notice != "Save Changes or Cancel before transferring." \
			or reg.popup_edit.number != 15 \
			or model.team_players(NHL_26_27, 0)[0].number != 10:
		fail("transfer UI: unsaved draft not blocked")
		_rs_wipe_tree(RSTORE_TMP)
		gf.free()
		return
	reg.close_popup()
	reg.handle_key(MenuHub.ENTER)
	reg.popup_index = _crs_popup_index(reg, "Transfer to Roster 2")
	reg.handle_key(MenuHub.ENTER)
	if reg.popup_kind != "transfer_confirm" or reg.popup_title != "Transfer Player" \
			or not reg.popup_labels[0].contains("Mikko Move") \
			or not reg.popup_labels[0].contains("Alpha") \
			or not reg.popup_labels[0].contains("Beta"):
		fail("transfer UI: confirmation")
		_rs_wipe_tree(RSTORE_TMP)
		gf.free()
		return
	reg.popup_index = _crs_popup_index(reg, "No")
	reg.handle_key(MenuHub.ENTER)
	if reg.popup_kind != "player" \
			or _crm_find_player(model.team_players(NHL_26_27, 0), "Move") == null:
		fail("transfer UI: No changed the model")
		_rs_wipe_tree(RSTORE_TMP)
		gf.free()
		return
	var move_key := int(_crm_find_player(model.team_players(NHL_26_27, 0), "Move").key)
	reg.popup_index = _crs_popup_index(reg, "Transfer to Roster 2")
	reg.handle_key(MenuHub.ENTER)
	reg.popup_index = _crs_popup_index(reg, "Yes")
	reg.handle_key(MenuHub.ENTER)
	if reg.popup_kind != "" or reg.active != 1 \
			or int(reg.focus[1]) != CRS.FOCUS_PLAYERS \
			or reg.columns[1].selected_row < 0 \
			or reg.rows_for_column(1).is_empty() \
			or reg.rows_for_column(1)[reg.columns[1].selected_row].key != move_key \
			or not reg.row_text(1, reg.columns[1].selected_row).contains("Move") \
			or _crm_find_player(reg.rows_for_column(0), "Move") != null \
			or model.is_dirty(NHL_26_27):
		fail("transfer UI: success selection/refresh")
		_rs_wipe_tree(RSTORE_TMP)
		gf.free()
		return

	var fail_model := _CRSTransferFailingModel.new(gf)
	fail_model.open_set(NHL_26_27, fixture, "Transfer UI Fail")
	var fail_reg = CRS.new(fail_model)
	if not _go_select_set(fail_reg, 0, NHL_26_27) \
			or not _go_select_set(fail_reg, 1, NHL_26_27):
		fail("transfer UI failure: set selection")
		_rs_wipe_tree(RSTORE_TMP)
		gf.free()
		return
	_ctr_screen_team(fail_reg, 0, 0)
	_ctr_screen_team(fail_reg, 1, 1)
	_ctr_screen_player(fail_reg, 0, "Move")
	fail_reg.handle_key(MenuHub.ENTER)
	fail_reg.popup_index = _crs_popup_index(fail_reg, "Transfer to Roster 2")
	fail_reg.handle_key(MenuHub.ENTER)
	fail_model.failures_left = 1
	fail_reg.popup_index = _crs_popup_index(fail_reg, "Yes")
	fail_reg.handle_key(MenuHub.ENTER)
	if fail_reg.popup_kind != "player" \
			or not fail_reg.popup_notice.contains("Transfer failed") \
			or fail_reg.active != 0 \
			or fail_reg.rows_for_column(0).is_empty() \
			or fail_reg.rows_for_column(0)[fail_reg.columns[0].selected_row].last != "Move" \
			or _crm_find_player(fail_model.team_players(NHL_26_27, 0), "Move") == null \
			or _crs_popup_index(fail_reg, "Transfer to Roster 2") < 0:
		fail("transfer UI failure: popup/state")
		_rs_wipe_tree(RSTORE_TMP)
		gf.free()
		return

	var org_model := CRM.new(gf)
	org_model.open_set(NHL_26_27, fixture, "Transfer UI Original", CRM.MODE_ORIGINAL)
	var org_reg = CRS.new(org_model)
	for i in 2:
		org_reg.columns[i].set_index = NHL_26_27
		org_reg.columns[i].mode = CRM.MODE_ORIGINAL
		org_reg._load_column(org_reg.columns[i])
	_ctr_screen_team(org_reg, 0, 0)
	_ctr_screen_team(org_reg, 1, 1)
	_ctr_screen_player(org_reg, 0, "Move")
	if org_reg.transfer_available():
		fail("transfer UI: Original action shown")
		_rs_wipe_tree(RSTORE_TMP)
		gf.free()
		return
	org_reg.handle_key(MenuHub.ENTER)
	if org_reg.popup_kind != "player" \
			or _crs_popup_index(org_reg, "Transfer to Roster") >= 0:
		fail("transfer UI: Original popup action")
		_rs_wipe_tree(RSTORE_TMP)
		gf.free()
		return

	var cap_model := CRM.new()
	cap_model.open_set(NHL_26_27, _ctr_fa_fixture(30), "Transfer UI Cap")
	var cap_reg = CRS.new(cap_model)
	if not _go_select_set(cap_reg, 0, NHL_26_27):
		fail("transfer UI cap: set selection")
		_rs_wipe_tree(RSTORE_TMP)
		gf.free()
		return
	_ctr_screen_free_agents(cap_reg, 0)
	if cap_reg.can_create(0):
		fail("transfer UI cap: create action shown at 30")
		_rs_wipe_tree(RSTORE_TMP)
		gf.free()
		return

	_rs_wipe_tree(RSTORE_TMP)
	gf.free()
	if failures == before:
		print("transfer UI: action order, draft block, confirm, success/failure, Original, cap ok")

class _CRSDeleteFailingModel extends CentralRegistryModel:
	var failures_left := 0
	func delete_free_agent(set_index: int, player: Database.Player,
			mode: int = CentralRegistryModel.MODE_CURRENT,
			game_files_override: Node = null, hooks: Dictionary = {}) -> Dictionary:
		if failures_left > 0:
			failures_left -= 1
			return {"ok": false, "category": "staging",
				"error": "Injected delete failure", "dirty": is_dirty(set_index, mode),
				"changed": false, "player_key": player.key if player != null else -1,
				"free_agent_count": 0}
		return super.delete_free_agent(set_index, player, mode, game_files_override, hooks)

func central_registry_delete_ui_tests() -> void:
	var before := failures
	_rs_wipe_tree(RSTORE_TMP)
	var GF := load("res://autoload/GameFiles.gd")
	var gf: Node = GF.new()
	gf.use_data = true
	gf.data_dir = RSTORE_DATA
	var model := CRM.new(gf)
	var data = model.open_set(NHL_26_27, _ctr_fa_fixture(30), "Delete UI")
	if data == null:
		fail("delete UI: fixture")
		_rs_wipe_tree(RSTORE_TMP)
		gf.free()
		return
	var reg = CRS.new(model)
	if not _go_select_set(reg, 0, NHL_26_27):
		fail("delete UI: set selection")
		_rs_wipe_tree(RSTORE_TMP)
		gf.free()
		return
	_ctr_screen_team(reg, 0, 0)
	_ctr_screen_player(reg, 0, "Skater")
	if reg.delete_available():
		fail("delete UI: team player action shown")
		_rs_wipe_tree(RSTORE_TMP)
		gf.free()
		return
	reg.handle_key(MenuHub.ENTER)
	if reg.popup_kind != "player" or _crs_popup_index(reg, "Delete Free Agent") >= 0:
		fail("delete UI: team player popup action")
		_rs_wipe_tree(RSTORE_TMP)
		gf.free()
		return
	reg.close_popup()
	_ctr_screen_free_agents(reg, 0)
	if not reg.delete_available() or reg.can_create(0):
		fail("delete UI: free-agent availability at 30")
		_rs_wipe_tree(RSTORE_TMP)
		gf.free()
		return
	var rows: Array = reg.rows_for_column(0)
	if rows.size() != 30:
		fail("delete UI: free-agent count")
		_rs_wipe_tree(RSTORE_TMP)
		gf.free()
		return
	var pick := 1
	var picked_key := int(rows[pick].key)
	reg.focus_selector(0, CRS.FOCUS_PLAYERS)
	reg.model.column_select_row(reg.columns[0], pick, false)
	reg._follow(reg.columns[0])
	reg.handle_key(MenuHub.ENTER)
	if reg.popup_kind != "player" or _crs_popup_index(reg, "Delete Free Agent") < 0 \
			or reg.popup_labels[reg.popup_labels.size() - 2] != "Delete Free Agent" \
			or reg.popup_labels[reg.popup_labels.size() - 1] != "Cancel":
		fail("delete UI: action order")
		_rs_wipe_tree(RSTORE_TMP)
		gf.free()
		return
	if not _crs_set_popup_text(reg, "Jersey Number:", "15"):
		fail("delete UI: draft entry")
		_rs_wipe_tree(RSTORE_TMP)
		gf.free()
		return
	reg.popup_index = _crs_popup_index(reg, "Delete Free Agent")
	reg.handle_key(MenuHub.ENTER)
	if reg.popup_kind != "player" \
			or reg.popup_notice != "Save Changes or Cancel before deleting." \
			or reg.popup_edit.number != 15 or _crm_find_player(reg.rows_for_column(0),
				rows[pick].last) == null:
		fail("delete UI: unsaved draft not blocked")
		_rs_wipe_tree(RSTORE_TMP)
		gf.free()
		return
	reg.close_popup()
	reg.handle_key(MenuHub.ENTER)
	reg.popup_index = _crs_popup_index(reg, "Delete Free Agent")
	reg.handle_key(MenuHub.ENTER)
	if reg.popup_kind != "delete_confirm" or reg.popup_title != "Delete Free Agent" \
			or not reg.popup_labels[0].contains(rows[pick].full_name()) \
			or reg.popup_labels[1] != "Yes" or reg.popup_labels[2] != "No":
		fail("delete UI: confirmation")
		_rs_wipe_tree(RSTORE_TMP)
		gf.free()
		return
	reg.popup_index = _crs_popup_index(reg, "No")
	reg.handle_key(MenuHub.ENTER)
	if reg.popup_kind != "player" \
			or _crm_find_player(reg.rows_for_column(0), rows[pick].last) == null:
		fail("delete UI: No changed the model")
		_rs_wipe_tree(RSTORE_TMP)
		gf.free()
		return
	reg.popup_index = _crs_popup_index(reg, "Delete Free Agent")
	reg.handle_key(MenuHub.ENTER)
	reg.popup_index = _crs_popup_index(reg, "Yes")
	reg.handle_key(MenuHub.ENTER)
	if reg.popup_kind != "" or reg.active != 0 or not reg.columns[0].free_agents \
			or int(reg.focus[0]) != CRS.FOCUS_PLAYERS \
			or reg.rows_for_column(0).size() != 29 \
			or reg.columns[0].selected_row != pick \
			or int(reg.rows_for_column(0)[pick].key) == picked_key \
			or not reg.can_create(0) or model.is_dirty(NHL_26_27):
		fail("delete UI: success refresh/selection/capacity")
		_rs_wipe_tree(RSTORE_TMP)
		gf.free()
		return

	var tail_model := CRM.new(gf)
	tail_model.open_set(NHL_26_27, _ctr_fa_fixture(30), "Delete UI Tail")
	var tail_reg = CRS.new(tail_model)
	if not _go_select_set(tail_reg, 0, NHL_26_27):
		fail("delete UI tail: set selection")
		_rs_wipe_tree(RSTORE_TMP)
		gf.free()
		return
	_ctr_screen_free_agents(tail_reg, 0)
	var tail_rows: Array = tail_reg.rows_for_column(0)
	var last_index := tail_rows.size() - 1
	var previous_key := int(tail_rows[last_index - 1].key)
	tail_reg.focus_selector(0, CRS.FOCUS_PLAYERS)
	tail_reg.model.column_select_row(tail_reg.columns[0], last_index, false)
	tail_reg._follow(tail_reg.columns[0])
	tail_reg.handle_key(MenuHub.ENTER)
	tail_reg.popup_index = _crs_popup_index(tail_reg, "Delete Free Agent")
	tail_reg.handle_key(MenuHub.ENTER)
	tail_reg.popup_index = _crs_popup_index(tail_reg, "Yes")
	tail_reg.handle_key(MenuHub.ENTER)
	if tail_reg.popup_kind != "" or tail_reg.columns[0].selected_row != last_index - 1 \
			or int(tail_reg.rows_for_column(0)[last_index - 1].key) != previous_key:
		fail("delete UI tail: previous final selection")
		_rs_wipe_tree(RSTORE_TMP)
		gf.free()
		return

	var empty_model := CRM.new(gf)
	empty_model.open_set(NHL_26_27, _cr_edit_fixture(32), "Delete UI Empty")
	var empty_reg = CRS.new(empty_model)
	if not _go_select_set(empty_reg, 0, NHL_26_27):
		fail("delete UI empty: set selection")
		_rs_wipe_tree(RSTORE_TMP)
		gf.free()
		return
	_ctr_screen_free_agents(empty_reg, 0)
	if empty_reg.rows_for_column(0).size() != 1:
		fail("delete UI empty: fixture")
		_rs_wipe_tree(RSTORE_TMP)
		gf.free()
		return
	empty_reg.focus_selector(0, CRS.FOCUS_PLAYERS)
	empty_reg.model.column_select_row(empty_reg.columns[0], 0, false)
	empty_reg._follow(empty_reg.columns[0])
	empty_reg.handle_key(MenuHub.ENTER)
	empty_reg.popup_index = _crs_popup_index(empty_reg, "Delete Free Agent")
	empty_reg.handle_key(MenuHub.ENTER)
	empty_reg.popup_index = _crs_popup_index(empty_reg, "Yes")
	empty_reg.handle_key(MenuHub.ENTER)
	if empty_reg.popup_kind != "" or not empty_reg.columns[0].free_agents \
			or not empty_reg.rows_for_column(0).is_empty() \
			or empty_reg.columns[0].selected_row != 0 \
			or empty_reg.selected_player(0) != null:
		fail("delete UI empty: empty pool selection")
		_rs_wipe_tree(RSTORE_TMP)
		gf.free()
		return

	_rs_wipe_tree(RSTORE_DATA)
	var fail_model := _CRSDeleteFailingModel.new(gf)
	fail_model.open_set(NHL_26_27, _ctr_fa_fixture(4), "Delete UI Fail")
	var fail_reg = CRS.new(fail_model)
	if not _go_select_set(fail_reg, 0, NHL_26_27):
		fail("delete UI failure: set selection")
		_rs_wipe_tree(RSTORE_TMP)
		gf.free()
		return
	_ctr_screen_free_agents(fail_reg, 0)
	var fail_rows: Array = fail_reg.rows_for_column(0)
	var fail_pick := 1
	var fail_key := int(fail_rows[fail_pick].key)
	fail_reg.focus_selector(0, CRS.FOCUS_PLAYERS)
	fail_reg.model.column_select_row(fail_reg.columns[0], fail_pick, false)
	fail_reg._follow(fail_reg.columns[0])
	fail_reg.handle_key(MenuHub.ENTER)
	fail_reg.popup_index = _crs_popup_index(fail_reg, "Delete Free Agent")
	fail_reg.handle_key(MenuHub.ENTER)
	fail_model.failures_left = 1
	fail_reg.popup_index = _crs_popup_index(fail_reg, "Yes")
	fail_reg.handle_key(MenuHub.ENTER)
	if fail_reg.popup_kind != "player" \
			or not fail_reg.popup_notice.contains("Delete failed") \
			or fail_reg.columns[0].selected_row != fail_pick \
			or _crm_find_player(fail_model.free_agents(NHL_26_27), fail_rows[fail_pick].last) == null \
			or _crs_popup_index(fail_reg, "Delete Free Agent") < 0:
		fail("delete UI failure: popup/state")
		_rs_wipe_tree(RSTORE_TMP)
		gf.free()
		return
	fail_reg.popup_index = _crs_popup_index(fail_reg, "Delete Free Agent")
	fail_reg.handle_key(MenuHub.ENTER)
	fail_reg.popup_index = _crs_popup_index(fail_reg, "Yes")
	fail_reg.handle_key(MenuHub.ENTER)
	var retried := false
	for p in fail_model.free_agents(NHL_26_27):
		if p.key == fail_key:
			retried = true
	if fail_reg.popup_kind != "" or retried \
			or fail_model.free_agents(NHL_26_27).size() != fail_rows.size() - 1:
		fail("delete UI failure: retry")
		_rs_wipe_tree(RSTORE_TMP)
		gf.free()
		return

	var org_model := CRM.new(gf)
	org_model.open_set(NHL_26_27, _ctr_fa_fixture(4), "Delete UI Original",
		CRM.MODE_ORIGINAL)
	var org_reg = CRS.new(org_model)
	for i in 2:
		org_reg.columns[i].set_index = NHL_26_27
		org_reg.columns[i].mode = CRM.MODE_ORIGINAL
		org_reg._load_column(org_reg.columns[i])
	_ctr_screen_free_agents(org_reg, 0)
	var org_rows: Array = org_reg.rows_for_column(0)
	if org_rows.is_empty():
		fail("delete UI: Original fixture")
		_rs_wipe_tree(RSTORE_TMP)
		gf.free()
		return
	org_reg.focus_selector(0, CRS.FOCUS_PLAYERS)
	org_reg.model.column_select_row(org_reg.columns[0], 0, false)
	org_reg._follow(org_reg.columns[0])
	org_reg.handle_key(MenuHub.ENTER)
	if org_reg.delete_available() or org_reg.popup_kind != "player" \
			or _crs_popup_index(org_reg, "Delete Free Agent") >= 0:
		fail("delete UI: Original action shown")
		_rs_wipe_tree(RSTORE_TMP)
		gf.free()
		return

	_rs_wipe_tree(RSTORE_TMP)
	gf.free()
	if failures == before:
		print("delete UI: action order, draft block, confirm, next/previous/failure/Original ok")

func _ctr_screen_team(reg, column_index: int, team_index: int) -> void:
	var column = reg.columns[column_index]
	reg.model.column_select_team(column, team_index)
	reg._follow(column)

func _ctr_screen_free_agents(reg, column_index: int) -> void:
	var column = reg.columns[column_index]
	reg.model.column_select_free_agents(column)
	reg._follow(column)

func _ctr_screen_player(reg, column_index: int, last: String) -> int:
	reg.focus_selector(column_index, CRS.FOCUS_PLAYERS)
	var at: int = _crs_find_row(reg, column_index, last)
	if at >= 0:
		reg.model.column_select_row(reg.columns[column_index], at, false)
		reg._follow(reg.columns[column_index])
	return at

func _crs_set_popup_text(reg, needle: String, value: String) -> bool:
	var at := _crs_popup_index(reg, needle)
	if at < 0:
		return false
	reg.popup_index = at
	reg.handle_key(MenuHub.ENTER)
	if not reg.popup_editing:
		return false
	for _i in reg.popup_text.length():
		reg.handle_key(8)
	for i in value.length():
		reg.handle_key(value.unicode_at(i))
	reg.handle_key(MenuHub.ENTER)
	return not reg.popup_editing and reg.popup_notice == ""

func central_registry_screen_tests() -> void:
	var reg = CRS.new()
	if reg.columns.size() != 2 or reg.active != 0:
		fail("central registry screen: initial columns")
		return
	var left = reg.columns[0]
	var right = reg.columns[1]
	if left.mode != CRM.MODE_CURRENT or right.mode != CRM.MODE_CURRENT \
			or left.set_index != RosterSets.ORIGINAL or right.set_index != RosterSets.ORIGINAL \
			or reg.database_label(0) != "Current" or reg.database_label(1) != "Current" \
			or not reg.team_label(0).contains("Boston") or not reg.set_label(0).contains("Original"):
		fail("central registry screen: initial labels")
		return
	var rows0: Array = reg.rows_for_column(0)
	if rows0.is_empty() or reg.database_row_text(0) != "Database: Current":
		fail("central registry screen: roster rows")
		return
	var bourque_row := _crs_find_row(reg, 0, "Bourque")
	var casey_row := _crs_find_row(reg, 0, "Casey")
	if bourque_row < 0 or casey_row < 0:
		fail("central registry screen: actual players missing")
		return
	if not reg.row_text(0, bourque_row).contains("77") \
			or not reg.row_text(0, bourque_row).contains(" D ") \
			or not reg.row_text(0, casey_row).contains("30") \
			or not reg.row_text(0, casey_row).contains(" G "):
		fail("central registry screen: player number/position text")
		return
	var casey = rows0[casey_row]
	if not casey.goalie or casey.position != "G":
		fail("central registry screen: goalie identification")
		return
	if reg.handle_key(MenuHub.RIGHT) or reg.active != 1:
		fail("central registry screen: RIGHT active")
		return
	if reg.handle_key(MenuHub.LEFT) or reg.active != 0:
		fail("central registry screen: LEFT active")
		return
	reg.focus_selector(0, CRS.FOCUS_TEAM)
	if reg.handle_key(MenuHub.DOWN) or int(reg.focus[0]) != CRS.FOCUS_PLAYERS:
		fail("central registry screen: DOWN into players")
		return
	var first := int(left.selected_row)
	reg.handle_key(MenuHub.DOWN)
	if int(left.selected_row) != first + 1:
		fail("central registry screen: DOWN player row")
		return
	reg.handle_key(MenuHub.UP)
	if int(left.selected_row) != first:
		fail("central registry screen: UP player row")
		return
	reg.handle_key(MenuHub.UP)
	if int(reg.focus[0]) != CRS.FOCUS_TEAM:
		fail("central registry screen: UP leaves player list")
		return
	reg.handle_key(MenuHub.UP)
	if int(reg.focus[0]) != CRS.FOCUS_SET:
		fail("central registry screen: UP set selector")
		return
	reg.handle_key(MenuHub.UP)
	if int(reg.focus[0]) != CRS.FOCUS_DATABASE:
		fail("central registry screen: UP database selector")
		return
	reg.handle_key(MenuHub.UP)
	if int(reg.focus[0]) != CRS.FOCUS_PLAYERS:
		fail("central registry screen: selector wrap")
		return
	reg.focus_selector(0, CRS.FOCUS_SET)
	reg.handle_key(MenuHub.ENTER)
	if reg.popup_kind != "set" \
			or reg.popup_labels != RosterSets.installed_names():
		fail("central registry screen: set popup")
		return
	var right_set := int(right.set_index)
	var right_team := int(right.team_index)
	if not reg.handle_key(MenuHub.ESC) and reg.popup_kind != "":
		fail("central registry screen: ESC selector popup")
		return
	reg.focus_selector(0, CRS.FOCUS_SET)
	reg.handle_key(MenuHub.ENTER)
	reg.popup_index = NHL_26_27
	reg.handle_key(MenuHub.ENTER)
	if int(left.set_index) != NHL_26_27 or int(left.team_index) != 0 \
			or int(right.set_index) != right_set or int(right.team_index) != right_team:
		fail("central registry screen: set independence")
		return
	var counts := [28, 14, 17, 32, 7]
	for i in counts.size():
		reg.focus_selector(0, CRS.FOCUS_SET)
		reg.handle_key(MenuHub.ENTER)
		reg.popup_index = i
		reg.handle_key(MenuHub.ENTER)
		if int(left.set_index) != i or int(reg.model.team_count(i, CRM.MODE_CURRENT)) != int(counts[i]):
			fail("central registry screen: set %d selection" % i)
			return
	reg.focus_selector(0, CRS.FOCUS_SET)
	reg.handle_key(MenuHub.ENTER)
	reg.popup_index = 0
	reg.handle_key(MenuHub.ENTER)
	reg.focus_selector(0, CRS.FOCUS_TEAM)
	reg.handle_key(MenuHub.ENTER)
	if reg.popup_kind != "team" or reg.popup_labels.size() != 29 \
			or reg.popup_labels[reg.popup_labels.size() - 1] != "Free Agents" \
			or int(reg.popup_values[reg.popup_values.size() - 1]) != CRS.FREE_AGENT_VALUE:
		fail("central registry screen: team popup")
		return
	var picked_team := int(reg.popup_values[1])
	reg.popup_index = 1
	reg.handle_key(MenuHub.ENTER)
	if int(left.team_index) != picked_team or left.free_agents:
		fail("central registry screen: team selection")
		return
	reg.focus_selector(0, CRS.FOCUS_TEAM)
	reg.handle_key(MenuHub.ENTER)
	reg.popup_index = reg.popup_labels.size() - 1
	reg.handle_key(MenuHub.ENTER)
	if not left.free_agents or int(left.team_index) != -1:
		fail("central registry screen: free agents")
		return
	reg.focus_selector(1, CRS.FOCUS_TEAM)
	reg.handle_key(MenuHub.ENTER)
	reg.popup_index = reg.popup_labels.size() - 1
	reg.handle_key(MenuHub.ENTER)
	if not right.free_agents or int(right.team_index) != -1:
		fail("central registry screen: simultaneous free agents")
		return
	reg.focus_selector(0, CRS.FOCUS_SET)
	reg.handle_key(MenuHub.ENTER)
	reg.popup_index = NHL_26_27
	reg.handle_key(MenuHub.ENTER)
	reg.focus_selector(0, CRS.FOCUS_TEAM)
	reg.handle_key(MenuHub.ENTER)
	reg.popup_index = reg.popup_labels.size() - 1
	reg.handle_key(MenuHub.ENTER)
	if not left.free_agents or not reg.rows_for_column(0).is_empty():
		fail("central registry screen: empty free agents")
		return
	reg.focus_selector(0, CRS.FOCUS_SET)
	reg.handle_key(MenuHub.ENTER)
	reg.popup_index = 0
	reg.handle_key(MenuHub.ENTER)
	reg.focus_selector(0, CRS.FOCUS_TEAM)
	reg.handle_key(MenuHub.ENTER)
	reg.popup_index = 0
	reg.handle_key(MenuHub.ENTER)
	var mode_before_right := int(right.mode)
	reg.focus_selector(0, CRS.FOCUS_DATABASE)
	reg.handle_key(MenuHub.ENTER)
	if reg.popup_kind != "database" \
			or reg.popup_labels != PackedStringArray(["Current", "Original"]):
		fail("central registry screen: database popup")
		return
	reg.popup_index = 1
	reg.handle_key(MenuHub.ENTER)
	if int(left.mode) != CRM.MODE_ORIGINAL or int(right.mode) != mode_before_right \
			or not reg.is_read_only(0) or not reg.database_row_text(0).contains("read-only"):
		fail("central registry screen: Original selection")
		return
	reg.focus_selector(1, CRS.FOCUS_DATABASE)
	reg.handle_key(MenuHub.ENTER)
	reg.popup_index = 1
	reg.handle_key(MenuHub.ENTER)
	if int(right.mode) != CRM.MODE_ORIGINAL or not reg.is_read_only(1):
		fail("central registry screen: simultaneous Original")
		return
	reg.focus_selector(0, CRS.FOCUS_DATABASE)
	reg.handle_key(MenuHub.ENTER)
	reg.popup_index = 0
	reg.handle_key(MenuHub.ENTER)
	if int(left.mode) != CRM.MODE_CURRENT or reg.is_read_only(0):
		fail("central registry screen: Current selection")
		return
	# a long roster scrolls to its chosen player, the other one stays where it is
	var gf := _make_gf()
	var paper: RefCounted = load("res://tests/suites/LockerRoomTests.gd").Paper.new(gf)
	var last_row: int = reg.rows_for_column(0).size() - 1
	if last_row < CRS.PLAYER_CAP:
		fail("central registry screen: scroll fixture")
		return
	reg.row_click(1, 0)
	reg.row_click(0, last_row)
	for at in [[0, last_row], [1, 0]]:
		reg.set_active(at[0])
		var bad: String = paper.wrong(reg.page())
		if bad != "" or not last_row in paper.hits("player0") or 0 in paper.hits("player0") or not 0 in paper.hits("player1"):
			fail("central registry screen: scrolling %s" % bad)
			return
	# the mouse chooses in the active roster by moving, in the other one by a click
	reg.set_active(1)
	reg.point({"row": -1, "answer": -1, "own": {"a": "player0", "b": 4}}, false)
	if reg.active != 1 or int(left.selected_row) != last_row:
		fail("central registry screen: the mouse on its way changed the roster")
		return
	reg.point({"row": -1, "answer": -1, "own": {"a": "player0", "b": 4}}, true)
	if reg.active != 0 or int(left.selected_row) != 4 or int(reg.focus[0]) != CRS.FOCUS_PLAYERS:
		fail("central registry screen: a click did not choose the player")
		return
	reg.row_click(0, 2)
	var held_row := int(left.selected_row)
	var held_active := int(reg.active)
	var held_focus := int(reg.focus[0])
	reg.handle_key(MenuHub.ENTER)
	if reg.popup_kind != "player" or reg.popup_title != reg.selected_player(0).full_name() \
			or reg.popup_edit == null or reg.popup_labels.is_empty() \
			or not reg.popup_labels[0].begins_with("First Name:") \
			or reg.popup_labels[reg.popup_labels.size() - 2] != "Save Changes" \
			or reg.popup_labels[reg.popup_labels.size() - 1] != "Cancel":
		fail("central registry screen: player editor popup")
		return
	reg.handle_key(MenuHub.DOWN)
	if int(left.selected_row) != held_row or int(reg.active) != held_active \
			or int(reg.focus[0]) != held_focus or reg.popup_index != 1:
		fail("central registry screen: popup input leak")
		return
	reg.popup_index = reg.popup_labels.size() - 1
	reg.handle_key(MenuHub.ENTER)
	if reg.popup_kind != "":
		fail("central registry screen: popup Cancel")
		return
	reg.handle_key(MenuHub.ENTER)
	# the editor's page: a field and its value apart, every row reachable
	for i in reg.popup_labels.size():
		reg.popup_index = i
		var bad: String = paper.wrong(reg.page())
		if bad != "" or not i in paper.hits("row"):
			fail("central registry screen: editor row %d: %s" % [i, bad])
			return
	if reg.page()["rows"][2]["label"] != "Jersey Number" or reg.page()["rows"][2]["value"] != str(reg.popup_edit.number):
		fail("central registry screen: editor page %s" % reg.page()["rows"][2])
		return
	paper.done()
	gf.free()
	var speed_at := _crs_popup_index(reg, "Speed:")
	var before_speed := int(reg.popup_edit.rating(1))
	if speed_at < 0:
		fail("central registry screen: speed row")
		return
	reg.popup_index = speed_at
	reg.handle_key(MenuHub.RIGHT)
	if int(reg.popup_edit.rating(1)) != before_speed + 1:
		fail("central registry screen: rating adjustment")
		return
	reg.handle_key(MenuHub.LEFT)
	reg.popup_index = 0
	reg.handle_key(MenuHub.ENTER)
	if not reg.popup_editing or reg.popup_labels[0].find("_") < 0:
		fail("central registry screen: name entry")
		return
	reg.handle_key(0x58)
	reg.handle_key(8)
	if reg.handle_key(MenuHub.ESC) or reg.popup_kind != "player" or reg.popup_editing:
		fail("central registry screen: name entry cancel")
		return
	if reg.handle_key(MenuHub.ESC) or reg.popup_kind != "":
		fail("central registry screen: ESC closes popup only")
		return
	if not _go_select_database(reg, 0, CRM.MODE_ORIGINAL):
		fail("central registry screen: Original editor setup")
		return
	reg.row_click(0, 0)
	reg.handle_key(MenuHub.ENTER)
	if reg.popup_kind != "player" or reg.popup_edit != null \
			or not reg.popup_notice.contains("read-only") \
			or reg.popup_labels != PackedStringArray(["Close"]):
		fail("central registry screen: Original editor refused")
		return
	if reg.handle_key(MenuHub.ENTER) or reg.popup_kind != "":
		fail("central registry screen: Close row closes read-only popup")
		return
	reg.handle_key(MenuHub.ENTER)
	if reg.popup_kind != "player" or reg.handle_key(MenuHub.ESC) or reg.popup_kind != "":
		fail("central registry screen: Esc closes read-only popup")
		return
	if not _go_select_database(reg, 0, CRM.MODE_CURRENT):
		fail("central registry screen: Current editor restore")
		return
	reg.row_click(0, 2)
	reg.handle_key(MenuHub.ENTER)
	if reg.handle_key(MenuHub.ESC) or reg.popup_kind != "":
		fail("central registry screen: Esc closes popup")
		return
	reg.handle_key(MenuHub.ENTER)
	if reg.popup_kind != "player":
		fail("central registry screen: Enter activation")
		return
	reg.handle_key(MenuHub.ESC)
	if not reg.handle_key(MenuHub.ESC):
		fail("central registry screen: ESC exits")
		return
	var before_cur := _crs_sources_copy(CRM.MODE_CURRENT)
	var before_org := _crs_sources_copy(CRM.MODE_ORIGINAL)
	reg.focus_selector(0, CRS.FOCUS_PLAYERS)
	reg.handle_key(MenuHub.DOWN)
	reg.handle_key(MenuHub.ESC)
	var after_cur := _crs_sources_copy(CRM.MODE_CURRENT)
	var after_org := _crs_sources_copy(CRM.MODE_ORIGINAL)
	for f in CRM.FILE_NAMES:
		if (before_cur[f] as PackedByteArray) != (after_cur[f] as PackedByteArray) \
				or (before_org[f] as PackedByteArray) != (after_org[f] as PackedByteArray):
			fail("central registry screen: database bytes changed %s" % f)
			return
	var empty_model := CRM.new()
	if empty_model.open_set(0, _crs_empty_team_fixture()) == null:
		fail("central registry screen: empty fixture")
		return
	var empty_reg = CRS.new(empty_model)
	if not empty_reg.rows_for_column(0).is_empty() or empty_reg.team_label(0) != "Empty":
		fail("central registry screen: empty roster")
		return
	empty_reg.focus_selector(0, CRS.FOCUS_PLAYERS)
	if int(empty_reg.focus[0]) != CRS.FOCUS_TEAM:
		fail("central registry screen: empty list focus")
		return
	empty_reg.handle_key(MenuHub.ENTER)
	if empty_reg.popup_kind != "team":
		fail("central registry screen: empty team selector")
		return
	print("central registry screen: menu, modes, selectors, navigation, popup, scrolling, read-only ok")

func _crs_find_row(reg, column: int, needle: String) -> int:
	for i in reg.rows_for_column(column).size():
		if reg.row_text(column, i).contains(needle):
			return i
	return -1

func _crs_sources_copy(mode: int) -> Dictionary:
	var out := {}
	var src := CRM.sources_for(RosterSets.ORIGINAL, mode)
	for f in CRM.FILE_NAMES:
		out[f] = (src[f] as PackedByteArray).duplicate()
	return out

func _crs_empty_team_fixture() -> Dictionary:
	var teams := _crm_team_record("EMP", "Empty", "Empty")
	var key := PackedByteArray()
	key.append_array(_crm_key_record(0, 1, "C", "Unused", "Player"))
	var att := PackedByteArray()
	att.resize(0x14)
	var career := PackedByteArray()
	career.resize(0x28)
	var season := PackedByteArray()
	season.resize(0x2f)
	return {"TEAMS": teams, "KEY": key, "ATT": att, "CAREER": career, "SEASON": season}
