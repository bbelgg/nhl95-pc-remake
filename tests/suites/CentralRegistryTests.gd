extends "res://tests/TestSuite.gd"
## CentralRegistryTests: split out of the former single-file tests/run_tests.gd.
## The runner (tests/run_tests.gd) calls the entry points in the original order.

func central_registry_model_tests() -> void:
	var original_before := CRM.sources_for(RosterSets.ORIGINAL)
	var model := CRM.new()
	if not model.load_all():
		fail("central registry: not all sets load")
		return
	var counts := [28, 14, 17, 32, 7]
	for i in counts.size():
		var data := model.get_set(i)
		if data == null:
			fail("central registry: set %d missing" % i)
			return
		if data.team_count != int(counts[i]) or model.team_count(i) != int(counts[i]):
			fail("central registry: set %d has %d teams" % [i, data.team_count])
			return
		for f in CRM.FILE_NAMES:
			if (data.files.get(f, PackedByteArray()) as PackedByteArray).is_empty():
				fail("central registry: set %d missing %s" % [i, f])
				return
	var original := ["BOS", "BUF", "CGY", "CHI", "DET", "EDM", "HFD", "LA", "DAL",
		"MTL", "NJ", "NYI", "NYR", "OTT", "PHI", "PIT", "QUE", "STL", "SJ", "TB",
		"TOR", "VAN", "WSH", "WPG", "ANA", "FLA", "ASW", "ASE"]
	var modern := ["BOS", "BUF", "CGY", "CHI", "DET", "EDM", "CAR", "LA", "DAL", "MTL",
		"NJ", "NYI", "NYR", "OTT", "PHI", "PIT", "COL", "STL", "SJ", "TB", "TOR",
		"UTA", "SEA", "MIN", "ANA", "FLA", "NSH", "CBJ", "VAN", "VGK", "WSH", "WPG"]
	if _crm_abbrevs(model.get_set(0)) != original:
		fail("central registry: original teams")
		return
	if _crm_abbrevs(model.get_set(3)) != modern:
		fail("central registry: nhl 26-27 teams")
		return
	if _crm_abbrevs(model.get_set(4)) != RosterPacks.of(4).teams.map(func(t): return t.code):
		fail("central registry: international teams")
		return
	if _crm_abbrevs(model.get_set(1)) != RosterPacks.of(1).teams.map(func(t): return t.code):
		fail("central registry: sm-liiga teams")
		return
	if _crm_abbrevs(model.get_set(2)) != RosterPacks.of(2).teams.map(func(t): return t.code):
		fail("central registry: sm-liiga 26-27 teams")
		return
	var bourque := _crm_find_player(model.team_players(0, 0), "Bourque")
	var casey := _crm_find_player(model.team_players(0, 0), "Casey")
	var bos_slots := model.team_slots(0, 0)
	if bourque == null or casey == null or bos_slots.size() != 28:
		fail("central registry: Boston roster")
		return
	if bourque.full_name() != "Ray Bourque" or bourque.number != 77 or bourque.position != "D" \
			or bourque.goalie or bourque.roster_idx != 10 or bourque.key < 0 \
			or bos_slots[10] == null or bos_slots[10].key != bourque.key:
		fail("central registry: Bourque fields")
		return
	if casey.last != "Casey" or casey.number != 30 or not casey.goalie \
			or casey.roster_idx != 25 or casey.ratings.size() != 0x10 \
			or bos_slots[25] == null or bos_slots[25].key != casey.key:
		fail("central registry: Casey fields")
		return
	# Switzerland is the seventh International 26-27 side and carries a roster.
	if model.team_players(4, 6).is_empty():
		fail("central registry: switzerland roster")
		return
	var synthetic := CRM.new()
	var set_a := synthetic.open_set(0, _crm_fixture_a(), "Fixture A")
	var set_b := synthetic.open_set(1, _crm_fixture_b(), "Fixture B")
	if set_a == null or set_b == null or set_a.name != "Fixture A" or set_b.name != "Fixture B":
		fail("central registry: synthetic sets")
		return
	if synthetic.team_count(0) != 2 or synthetic.team_count(1) != 1:
		fail("central registry: synthetic team counts")
		return
	var a0 := synthetic.team_players(0, 0)
	var slots := synthetic.team_slots(0, 0)
	var players_only := synthetic.team_slots(0, 0, false)
	if a0.size() != 2 or players_only.size() != 2 or slots.size() != 28:
		fail("central registry: synthetic roster sizes")
		return
	var skater: Database.Player = a0[0]
	var goalie: Database.Player = a0[1]
	if skater.first != "First" or skater.last != "Skater" or skater.number != 10 \
			or skater.position != "C" or skater.goalie or skater.roster_idx != 0 or skater.key != 0:
		fail("central registry: synthetic skater fields")
		return
	if goalie.first != "Goalie" or goalie.last != "One" or goalie.number != 31 \
			or goalie.position != "G" or not goalie.goalie or goalie.roster_idx != 25 \
			or goalie.key != 0x34 or goalie.ratings.size() != 0x10:
		fail("central registry: synthetic goalie fields")
		return
	if slots[0] == null or slots[0].key != 0 or slots[1] != null or slots[24] != null \
			or slots[25] == null or slots[25].key != 0x34 or slots[26] != null or slots[27] != null:
		fail("central registry: empty roster slots")
		return
	var a1 := synthetic.team_players(0, 1)
	var second := _crm_find_player(a1, "Skater")
	if a1.size() != 1 or second == null or second.first != "Second" or second.number != 20 \
			or second.position != "D" or second.goalie or second.key != 0x68:
		fail("central registry: second synthetic team")
		return
	var fa0 := synthetic.free_agents(0)
	var fa1 := synthetic.free_agents(1)
	var fa0_names: Array = []
	var fa1_names: Array = []
	for p in fa0:
		fa0_names.append(p.last)
		if (set_a.files["KEY"] as PackedByteArray)[p.key] != 0xff:
			fail("central registry: free agent marker")
			return
	for p in fa1:
		fa1_names.append(p.last)
		if (set_b.files["KEY"] as PackedByteArray)[p.key] != 0xff:
			fail("central registry: independent free agent marker")
			return
	if fa0_names != ["Adams", "Young", "Zulu", "Goalie"] or fa0.size() != 4:
		fail("central registry: free agent sort %s" % str(fa0_names))
		return
	if not fa0[3].goalie or fa0[3].ratings.size() != 0x10 or fa0[0].ratings.size() != 0x14:
		fail("central registry: free agent goalie")
		return
	if fa1_names != ["Beta", "Alpha"] or fa1.size() != 2:
		fail("central registry: independent free agent list %s" % str(fa1_names))
		return
	var fa_copy := synthetic.free_agents(0)
	fa_copy.pop_back()
	if synthetic.free_agents(0).size() != 4:
		fail("central registry: free agent cache leaked")
		return
	var left := synthetic.new_column(0, 0)
	var right := synthetic.new_column(0, 0, true)
	if left == right or not synthetic.column_select_team(left, 1):
		fail("central registry: column setup")
		return
	if right.team_index != 0 or not right.free_agents:
		fail("central registry: right column changed by left team")
		return
	if not synthetic.column_select_free_agents(right) or left.free_agents:
		fail("central registry: free agent column")
		return
	if synthetic.column_rows(left).size() != 28 or synthetic.column_rows(right).size() != 4:
		fail("central registry: column rows")
		return
	if not synthetic.column_select_row(left, 0) or right.selected_row != 0:
		fail("central registry: row independence")
		return
	if not synthetic.column_select_row(right, 2) or left.selected_row != 0:
		fail("central registry: right row independence")
		return
	if synthetic.column_player(right) == null or synthetic.column_player(right).last != "Zulu":
		fail("central registry: selected free agent")
		return
	synthetic.column_scroll_to(left, 9)
	if right.scroll != 0:
		fail("central registry: scroll independence")
		return
	var right_set := right.set_index
	var right_team := right.team_index
	var right_selected := right.selected_row
	if not synthetic.column_select_set(left, 1):
		fail("central registry: left set selection")
		return
	if right.set_index != right_set or right.team_index != right_team \
			or right.selected_row != right_selected or left.set_index != 1:
		fail("central registry: set independence")
		return
	if synthetic.column_select_set(left, 99) or left.set_index != 1:
		fail("central registry: invalid set changed state")
		return
	if synthetic.column_select_team(left, 99) or synthetic.column_select_team(left, -1):
		fail("central registry: invalid team changed state")
		return
	if synthetic.column_select_row(left, 999):
		fail("central registry: invalid row changed state")
		return
	var bad := synthetic.new_column(99, 99)
	if not synthetic.column_rows(bad).is_empty() or synthetic.column_select_row(bad, 0) \
			or synthetic.column_select_free_agents(bad):
		fail("central registry: invalid column was not safe")
		return
	if synthetic.open_set(2, {}) != null or synthetic.has_set(2):
		fail("central registry: invalid source accepted")
		return
	var sm27_before := RosterSets.set_sources(SM_LIIGA_2627)
	var sm27_saved: Dictionary = {}
	for f in CRM.FILE_NAMES:
		sm27_saved[f] = (sm27_before[f] as PackedByteArray).duplicate()
	var reader := CRM.new()
	var sm27 := reader.open_set(SM_LIIGA_2627, sm27_before)
	if sm27 == null:
		fail("central registry: byte check set")
		return
	for i in sm27.team_count:
		reader.team_players(SM_LIIGA_2627, i)
		reader.team_slots(SM_LIIGA_2627, i)
	reader.free_agents(SM_LIIGA_2627)
	for f in CRM.FILE_NAMES:
		if (sm27.files[f] as PackedByteArray) != sm27_saved[f] \
				or (sm27_before[f] as PackedByteArray) != sm27_saved[f]:
			fail("central registry: generated bytes changed %s" % f)
			return
	var sm27_after := RosterSets.set_sources(SM_LIIGA_2627)
	for f in CRM.FILE_NAMES:
		if (sm27_after[f] as PackedByteArray) != sm27_saved[f]:
			fail("central registry: generated source changed %s" % f)
			return
	var original_after := CRM.sources_for(RosterSets.ORIGINAL)
	for f in CRM.FILE_NAMES:
		if (original_before[f] as PackedByteArray) != (original_after[f] as PackedByteArray):
			fail("central registry: original source changed %s" % f)
			return
	print("central registry: 5 sets, 97 teams, players/free agents/slots/columns ok")

## Editing an existing player in a Current set: draft validation, exact KEY/ATT
## byte writes, dirty state across a failed save, reload after a successful
## save, Original refusal and skater/goalie/free-agent coverage.  The shipped
## files are only read as baselines; all stored data is synthetic.
func central_registry_edit_tests() -> void:
	var before := failures
	_rs_wipe_tree(RSTORE_TMP)
	var GF := load("res://autoload/GameFiles.gd")
	var gf: Node = GF.new()
	gf.use_data = true
	gf.data_dir = RSTORE_DATA
	var fixture := _cr_edit_fixture(32)
	var model := CRM.new(gf)
	var data = model.open_set(NHL_26_27, fixture, "Edit Fixture")
	if data == null:
		fail("player edit: fixture did not open")
		_rs_wipe_tree(RSTORE_TMP)
		gf.free()
		return
	var players: Array = model.team_players(NHL_26_27, 0)
	if players.size() != 3:
		fail("player edit: fixture players")
		_rs_wipe_tree(RSTORE_TMP)
		gf.free()
		return
	var skater: Database.Player = players[0]
	var second: Database.Player = players[1]
	var goalie: Database.Player = players[2]
	if skater.last != "Skater" or skater.number != 10 or skater.position != "C" \
			or second.number != 11 or not goalie.goalie or goalie.ratings.size() != 0x10:
		fail("player edit: fixture player fields")
		_rs_wipe_tree(RSTORE_TMP)
		gf.free()
		return
	if CRM.rating_display(7) != 60 or CRM.rating_raw(60) != 7 \
			or CRM.rating_raw(61) != -1 \
			or CRM.attribute_label(false, 19) != "Faceoffs" \
			or CRM.attribute_label(true, 8) != "Weight":
		fail("player edit: attribute mapping")
		return
	var edit = model.player_edit(NHL_26_27, skater)
	if edit == null or not edit.valid() or edit.field_rows().size() != 19 \
			or edit.changed():
		fail("player edit: skater draft")
		return
	var noop: Dictionary = edit.commit()
	if not noop["ok"] or model.is_dirty(NHL_26_27):
		fail("player edit: unchanged draft dirtied the set")
		return
	edit.set_name("James", "Skater")
	edit.set_number(19)
	if not edit.set_position("L") or not edit.set_rating(1, 9) \
			or not edit.set_rating(19, 10):
		fail("player edit: skater setters")
		return
	if edit.validate() != "" or not edit.changed():
		fail("player edit: skater validation")
		return
	var edited: Dictionary = edit.commit()
	if not edited["ok"] or not model.is_dirty(NHL_26_27):
		fail("player edit: skater commit")
		return
	var key_bytes: PackedByteArray = data.files["KEY"]
	if key_bytes[skater.key] != 0 or key_bytes[skater.key + 1] != 19 \
			or key_bytes[skater.key + 2] != "L".unicode_at(0) \
			or Database.cstring(key_bytes, skater.key + 3, 16) != "James" \
			or Database.cstring(key_bytes, skater.key + 0x13, 16) != "Skater" \
			or key_bytes.decode_s32(skater.key + 0x24) != 0:
		fail("player edit: skater KEY bytes")
		return
	var att_bytes: PackedByteArray = data.files["ATT"]
	if att_bytes[1] != 9 or att_bytes[19] != 10:
		fail("player edit: skater ATT bytes")
		return
	for f in ["TEAMS", "CAREER", "SEASON"]:
		if (data.files[f] as PackedByteArray) != (fixture[f] as PackedByteArray):
			fail("player edit: unrelated file changed " + f)
			return
	var reread := model.team_players(NHL_26_27, 0)
	if reread[0].number != 19 or reread[0].position != "L" \
			or reread[0].first != "James" or reread[0].ratings[1] != 9:
		fail("player edit: rebuilt model view")
		return

	var write_fail := func(_path, _data): return false
	var failed: Dictionary = model.save_set(NHL_26_27, CRM.MODE_CURRENT, gf,
		{"write_file": write_fail})
	if failed["ok"] or str(failed["category"]) != RSTORE.SAVE_STAGING \
			or not model.is_dirty(NHL_26_27) \
			or (data.files["KEY"] as PackedByteArray)[skater.key + 1] != 19:
		fail("player edit: failed save lost staged edits")
		return
	model.discard_set_edits(NHL_26_27)
	if model.is_dirty(NHL_26_27) \
			or (data.files["KEY"] as PackedByteArray)[skater.key + 1] != 10 \
			or (data.files["ATT"] as PackedByteArray)[1] != 7:
		fail("player edit: discard did not restore")
		return

	var again = model.player_edit(NHL_26_27, model.team_players(NHL_26_27, 0)[0])
	again.set_name("James", "Skater")
	again.set_number(19)
	again.set_position("L")
	again.set_rating(1, 9)
	again.set_rating(19, 10)
	if not again.commit()["ok"]:
		fail("player edit: reapply")
		return
	var saved: Dictionary = model.save_set(NHL_26_27, CRM.MODE_CURRENT, gf)
	if not saved["ok"] or model.is_dirty(NHL_26_27):
		fail("player edit: save failed: " + str(saved["error"]))
		return
	if RSTORE.generated_current_sources(NHL_26_27, gf)["state"] != RSTORE.OVERLAY_VALID:
		fail("player edit: saved overlay did not resolve")
		return
	var overlay := _go_read_overlay(RSTORE.generated_overlay_path(NHL_26_27, gf))
	if not _go_sources_equal(overlay, data.files) or not _rp_leftovers(RSTORE_DATA).is_empty():
		fail("player edit: saved bytes/leftovers")
		return
	var stored := model.team_players(NHL_26_27, 0)
	if stored[0].number != 19 or stored[0].first != "James" or stored[0].ratings[1] != 9:
		fail("player edit: model did not reload the saved set")
		return

	var original_model := CRM.new(gf)
	var original = original_model.open_set(RosterSets.ORIGINAL, _cr_edit_fixture(28),
		"Original Fixture", CRM.MODE_ORIGINAL)
	if original == null or not original.read_only() \
			or original_model.player_edit(RosterSets.ORIGINAL, original.team(0).skaters[0],
				CRM.MODE_ORIGINAL) != null:
		fail("player edit: Original draft allowed")
		return
	var denied: Dictionary = original.save(gf)
	if denied["ok"] or str(denied["category"]) != RSTORE.SAVE_VALIDATION:
		fail("player edit: Original save not refused")
		return

	var invalid_model := CRM.new(gf)
	var invalid_data = invalid_model.open_set(NHL_26_27, _cr_edit_fixture(32))
	var invalid_player: Database.Player = invalid_model.team_players(NHL_26_27, 0)[0]
	var invalid_key := (invalid_data.files["KEY"] as PackedByteArray).duplicate()
	var invalid_att := (invalid_data.files["ATT"] as PackedByteArray).duplicate()
	var bad_cases := [
		["number", 100], ["position", "G"], ["last", ""],
		["first", "ThisNameIsTooLong"], ["duplicate", 11],
	]
	for case in bad_cases:
		var draft = invalid_model.player_edit(NHL_26_27, invalid_player)
		match case[0]:
			"number":
				draft.number = int(case[1])
			"position":
				draft.position = str(case[1])
			"last":
				draft.last = str(case[1])
			"first":
				draft.first = str(case[1])
			"duplicate":
				draft.number = int(case[1])
		if draft.commit()["ok"]:
			fail("player edit: invalid %s accepted" % case[0])
			return
	var rating_draft = invalid_model.player_edit(NHL_26_27, invalid_player)
	rating_draft.ratings[1] = 15
	if rating_draft.commit()["ok"]:
		fail("player edit: out-of-range rating accepted")
		return
	if invalid_model.is_dirty(NHL_26_27) \
			or (invalid_data.files["KEY"] as PackedByteArray) != invalid_key \
			or (invalid_data.files["ATT"] as PackedByteArray) != invalid_att:
		fail("player edit: invalid edits changed the database")
		return

	var goalie_draft = invalid_model.player_edit(NHL_26_27,
		invalid_model.team_players(NHL_26_27, 0)[2])
	if goalie_draft == null or goalie_draft.field_rows().size() != 15 \
			or goalie_draft.positions() != ["G"]:
		fail("player edit: goalie draft")
		return
	if not goalie_draft.set_rating(0, 0) or not goalie_draft.set_rating(6, 10) \
			or goalie_draft.set_rating(6, 12):
		fail("player edit: goalie rating bounds")
		return
	if not goalie_draft.commit()["ok"]:
		fail("player edit: goalie commit")
		return
	var goalie_att: PackedByteArray = invalid_data.files["ATT"]
	if goalie_att[0x28] != 0 or goalie_att[0x2e] != 10:
		fail("player edit: goalie ATT bytes")
		return

	var free: Database.Player = invalid_model.free_agents(NHL_26_27)[0]
	var free_draft = invalid_model.player_edit(NHL_26_27, free)
	if free_draft == null or not free_draft.free_agent:
		fail("player edit: free agent draft")
		return
	free_draft.last = "Jurgens"
	if not free_draft.commit()["ok"] \
			or (invalid_data.files["KEY"] as PackedByteArray)[free.key] != 0xff \
			or (invalid_data.files["KEY"] as PackedByteArray)[free.key + 0x14] != "u".unicode_at(0) \
			or Database.cstring(invalid_data.files["KEY"], free.key + 0x13, 16) != "Jurgens":
		fail("player edit: free agent commit / ASCII name")
		return

	var fake := Database.Player.new()
	fake.key = 999999
	if invalid_model.player_edit(NHL_26_27, fake) != null:
		fail("player edit: nonexistent record accepted")
		return

	if not _rp_original_installation():
		fail("player edit: UI save Original baseline")
		return
	gf.set_game_dir(RSTORE_GAME, false)
	var ui_model := CRM.new(gf)
	var ui_data = ui_model.open_set(RosterSets.ORIGINAL, _cr_edit_fixture(28), "UI Fixture")
	if ui_data == null:
		fail("player edit: UI fixture")
		return
	var reg = CRS.new(ui_model)
	reg.focus_selector(0, CRS.FOCUS_PLAYERS)
	reg.row_click(0, 0)
	reg.handle_key(MenuHub.ENTER)
	var number_at := _crs_popup_index(reg, "Jersey Number:")
	if reg.popup_kind != "player" or number_at < 0:
		fail("player edit: UI editor open")
		return
	reg.popup_index = number_at
	reg.handle_key(MenuHub.ENTER)
	reg.handle_key(8)
	reg.handle_key(8)
	reg.handle_key(0x34)
	reg.handle_key(0x32)
	reg.handle_key(MenuHub.ENTER)
	if reg.popup_edit == null or int(reg.popup_edit.number) != 42 \
			or ui_model.is_dirty(RosterSets.ORIGINAL):
		fail("player edit: UI number entry")
		return
	reg.popup_index = _crs_popup_index(reg, "Save Changes")
	reg.handle_key(MenuHub.ENTER)
	if reg.popup_kind != "" or ui_model.is_dirty(RosterSets.ORIGINAL):
		fail("player edit: UI save: " + str(reg.popup_notice))
		return
	var root: Dictionary = RSTORE.current_sources(RosterSets.ORIGINAL, gf)
	var root_db := Database.open(root["TEAMS"], root["KEY"], root["ATT"])
	if root_db == null or root_db.load_team(0).skaters[0].number != 42 \
			or root["TEAMS"] != ui_data.files["TEAMS"]:
		fail("player edit: UI saved bytes")
		return

	_rs_wipe_tree(RSTORE_TMP)
	gf.free()
	if failures == before:
		print("player edit: skater/goalie/free agent, validation, failed save, reload, Original ok")

## Successful edits only touch the intended fields.  The fixture fills every
## unmapped KEY/ATT byte and every name field's post-NUL padding with
## distinctive canaries, so any stray write changes the expected arrays.
func central_registry_edit_canary_tests() -> void:
	var before := failures

	var names := _cr_canary_case()
	if names.is_empty():
		fail("player canary: skater names fixture")
		return
	var names_key: PackedByteArray = names["fixture"]["KEY"]
	var names_att: PackedByteArray = names["fixture"]["ATT"]
	var expected_key := names_key.duplicate()
	var expected_att := names_att.duplicate()
	var skater: Database.Player = names["skater"]
	var draft = names["model"].player_edit(NHL_26_27, skater)
	draft.set_name("Aada", "Aho")
	if not draft.commit()["ok"]:
		fail("player canary: skater names edit")
		return
	_cr_put_text(expected_key, skater.key + 3, "Aada")
	if not _cr_canary_assert(names, expected_key, expected_att, "skater names", [0x00]):
		return

	var number := _cr_canary_case()
	if number.is_empty():
		fail("player canary: skater number fixture")
		return
	var number_key: PackedByteArray = number["fixture"]["KEY"]
	var number_att: PackedByteArray = number["fixture"]["ATT"]
	expected_key = number_key.duplicate()
	expected_att = number_att.duplicate()
	skater = number["skater"]
	draft = number["model"].player_edit(NHL_26_27, skater)
	draft.set_number(19)
	if not draft.commit()["ok"]:
		fail("player canary: skater number edit")
		return
	expected_key[skater.key + 1] = 19
	if not _cr_canary_assert(number, expected_key, expected_att, "skater number", [0x00]):
		return

	var position := _cr_canary_case()
	if position.is_empty():
		fail("player canary: skater position fixture")
		return
	var position_key: PackedByteArray = position["fixture"]["KEY"]
	var position_att: PackedByteArray = position["fixture"]["ATT"]
	expected_key = position_key.duplicate()
	expected_att = position_att.duplicate()
	skater = position["skater"]
	draft = position["model"].player_edit(NHL_26_27, skater)
	if not draft.set_position("R"):
		fail("player canary: skater position setter")
		return
	if not draft.commit()["ok"]:
		fail("player canary: skater position edit")
		return
	expected_key[skater.key + 2] = "R".unicode_at(0)
	if not _cr_canary_assert(position, expected_key, expected_att, "skater position", [0x00]):
		return

	var attributes := _cr_canary_case()
	if attributes.is_empty():
		fail("player canary: skater attributes fixture")
		return
	var attributes_key: PackedByteArray = attributes["fixture"]["KEY"]
	var attributes_att: PackedByteArray = attributes["fixture"]["ATT"]
	expected_key = attributes_key.duplicate()
	expected_att = attributes_att.duplicate()
	skater = attributes["skater"]
	draft = attributes["model"].player_edit(NHL_26_27, skater)
	if not draft.set_rating(0, 1) or not draft.set_rating(1, 12) \
			or not draft.set_rating(19, 10):
		fail("player canary: skater attribute setters")
		return
	if not draft.commit()["ok"]:
		fail("player canary: skater attributes edit")
		return
	expected_att[0] = 1
	expected_att[1] = 12
	expected_att[19] = 10
	if not _cr_canary_assert(attributes, expected_key, expected_att,
			"skater attributes", [0x00]):
		return

	var goalie_names := _cr_canary_case()
	if goalie_names.is_empty():
		fail("player canary: goalie names fixture")
		return
	var goalie_names_key: PackedByteArray = goalie_names["fixture"]["KEY"]
	var goalie_names_att: PackedByteArray = goalie_names["fixture"]["ATT"]
	expected_key = goalie_names_key.duplicate()
	expected_att = goalie_names_att.duplicate()
	var goalie: Database.Player = goalie_names["goalie"]
	draft = goalie_names["model"].player_edit(NHL_26_27, goalie)
	draft.set_name("Goalie", "Changed")
	if not draft.commit()["ok"]:
		fail("player canary: goalie names edit")
		return
	_cr_put_text(expected_key, goalie.key + 0x13, "Changed")
	if not _cr_canary_assert(goalie_names, expected_key, expected_att,
			"goalie names", [0x68]):
		return

	var goalie_number := _cr_canary_case()
	if goalie_number.is_empty():
		fail("player canary: goalie number fixture")
		return
	var goalie_number_key: PackedByteArray = goalie_number["fixture"]["KEY"]
	var goalie_number_att: PackedByteArray = goalie_number["fixture"]["ATT"]
	expected_key = goalie_number_key.duplicate()
	expected_att = goalie_number_att.duplicate()
	goalie = goalie_number["goalie"]
	draft = goalie_number["model"].player_edit(NHL_26_27, goalie)
	draft.set_number(35)
	if not draft.commit()["ok"]:
		fail("player canary: goalie number edit")
		return
	expected_key[goalie.key + 1] = 35
	if not _cr_canary_assert(goalie_number, expected_key, expected_att,
			"goalie number", [0x68]):
		return

	var goalie_attributes := _cr_canary_case()
	if goalie_attributes.is_empty():
		fail("player canary: goalie attributes fixture")
		return
	var goalie_attributes_key: PackedByteArray = goalie_attributes["fixture"]["KEY"]
	var goalie_attributes_att: PackedByteArray = goalie_attributes["fixture"]["ATT"]
	expected_key = goalie_attributes_key.duplicate()
	expected_att = goalie_attributes_att.duplicate()
	goalie = goalie_attributes["goalie"]
	draft = goalie_attributes["model"].player_edit(NHL_26_27, goalie)
	if not draft.set_rating(0, 0) or not draft.set_rating(5, 12) \
			or not draft.set_rating(11, 14):
		fail("player canary: goalie attribute setters")
		return
	if not draft.commit()["ok"]:
		fail("player canary: goalie attributes edit")
		return
	expected_att[0x28] = 0
	expected_att[0x2d] = 12
	expected_att[0x33] = 14
	if not _cr_canary_assert(goalie_attributes, expected_key, expected_att,
			"goalie attributes", [0x68]):
		return

	if failures == before:
		print("player edit canaries: skater/goalie names, numbers, positions, attributes ok")

## A failed model save leaves the staged values and dirty flag intact; the very
## next save, with no discard or reapply, persists and clears dirty.
func central_registry_edit_retry_tests() -> void:
	var before := failures
	_rs_wipe_tree(RSTORE_TMP)
	var GF := load("res://autoload/GameFiles.gd")
	var gf: Node = GF.new()
	gf.use_data = true
	gf.data_dir = RSTORE_DATA
	var model := CRM.new(gf)
	var data = model.open_set(NHL_26_27, _cr_edit_fixture(32), "Retry Fixture")
	if data == null:
		fail("player retry: fixture")
		_rs_wipe_tree(RSTORE_TMP)
		gf.free()
		return
	var player: Database.Player = model.team_players(NHL_26_27, 0)[0]
	var draft = model.player_edit(NHL_26_27, player)
	draft.set_name("Retry", "Save")
	draft.set_number(44)
	if not draft.set_rating(1, 11) or not draft.commit()["ok"]:
		fail("player retry: staged edit")
		_rs_wipe_tree(RSTORE_TMP)
		gf.free()
		return
	var write_fail := func(_path, _data): return false
	var failed: Dictionary = model.save_set(NHL_26_27, CRM.MODE_CURRENT, gf,
		{"write_file": write_fail})
	if failed["ok"] or str(failed["category"]) != RSTORE.SAVE_STAGING \
			or not model.is_dirty(NHL_26_27):
		fail("player retry: injected save failure")
		_rs_wipe_tree(RSTORE_TMP)
		gf.free()
		return
	var staged_key: PackedByteArray = data.files["KEY"]
	if Database.cstring(staged_key, player.key + 3, 16) != "Retry" \
			or staged_key[player.key + 1] != 44 \
			or (data.files["ATT"] as PackedByteArray)[1] != 11:
		fail("player retry: failure lost staged values")
		_rs_wipe_tree(RSTORE_TMP)
		gf.free()
		return
	if not _rp_leftovers(RSTORE_DATA).is_empty():
		fail("player retry: failed save left temp files")
		_rs_wipe_tree(RSTORE_TMP)
		gf.free()
		return

	var retried: Dictionary = model.save_set(NHL_26_27, CRM.MODE_CURRENT, gf)
	if not retried["ok"] or model.is_dirty(NHL_26_27):
		fail("player retry: second save failed: " + str(retried["error"]))
		_rs_wipe_tree(RSTORE_TMP)
		gf.free()
		return
	if RSTORE.generated_current_sources(NHL_26_27, gf)["state"] != RSTORE.OVERLAY_VALID:
		fail("player retry: saved overlay did not resolve")
	var saved: Database.Player = model.team_players(NHL_26_27, 0)[0]
	var disk: Dictionary = RSTORE.current_sources(NHL_26_27, gf)
	var disk_db := Database.open(disk["TEAMS"], disk["KEY"], disk["ATT"])
	if disk_db == null:
		fail("player retry: saved database unreadable")
	elif saved.first != "Retry" or saved.number != 44 or saved.ratings[1] != 11 \
			or disk_db.load_team(0).skaters[0].first != "Retry" \
			or disk_db.load_team(0).skaters[0].number != 44 \
			or disk_db.load_team(0).skaters[0].ratings[1] != 11:
		fail("player retry: reloaded values")
	if not _rp_leftovers(RSTORE_DATA).is_empty():
		fail("player retry: second save left temp files")

	_rs_wipe_tree(RSTORE_TMP)
	gf.free()
	if failures == before:
		print("player edit retry: failure retains dirty/staged, next save persists ok")

## The Central Registry accepts printable ASCII names in editing and creation.
## Non-ASCII and control input is rejected, and existing non-ASCII name bytes
## survive edits to other fields byte for byte.
func central_registry_ascii_tests() -> void:
	var before := failures
	_rs_wipe_tree(RSTORE_TMP)
	if not CRM.name_character_allowed(0x20) or not CRM.name_character_allowed(0x7e) \
			or CRM.name_character_allowed(0x1f) or CRM.name_character_allowed(0x7f) \
			or CRM.name_character_allowed(0x80) or CRM.name_character_allowed(0xe4) \
			or CRM.name_character_allowed(0x100) \
			or not CRM.name_text_allowed("Aada Aho") or CRM.name_text_allowed("Ääriö"):
		fail("player ASCII: character policy")
		return
	var GF := load("res://autoload/GameFiles.gd")
	var gf: Node = GF.new()
	gf.use_data = true
	gf.data_dir = RSTORE_DATA

	var edit_model := CRM.new(gf)
	var edit_data = edit_model.open_set(NHL_26_27, _cr_edit_fixture(32), "ASCII Edit")
	if edit_data == null:
		fail("player ASCII: edit fixture")
		_rs_wipe_tree(RSTORE_TMP)
		gf.free()
		return
	var edit_key := (edit_data.files["KEY"] as PackedByteArray).duplicate()
	var edit_att := (edit_data.files["ATT"] as PackedByteArray).duplicate()
	for bad_text in ["Jürgens", "Jur\tgens", "Jur\ngens", "Jur" + String.chr(0x7f) + "gens"]:
		var draft = edit_model.player_edit(NHL_26_27,
			edit_model.team_players(NHL_26_27, 0)[0])
		draft.first = str(bad_text)
		if draft.commit()["ok"] or edit_model.is_dirty(NHL_26_27) \
				or (edit_data.files["KEY"] as PackedByteArray) != edit_key \
				or (edit_data.files["ATT"] as PackedByteArray) != edit_att:
			fail("player ASCII: edit accepted " + str(bad_text))
			_rs_wipe_tree(RSTORE_TMP)
			gf.free()
			return
	for bad_text in ["Möller", "Mol\ter", "Mol" + String.chr(0x7f) + "ler"]:
		var draft = edit_model.player_edit(NHL_26_27,
			edit_model.team_players(NHL_26_27, 0)[0])
		draft.last = str(bad_text)
		if draft.commit()["ok"] or edit_model.is_dirty(NHL_26_27) \
				or (edit_data.files["KEY"] as PackedByteArray) != edit_key \
				or (edit_data.files["ATT"] as PackedByteArray) != edit_att:
			fail("player ASCII: edit accepted last name " + str(bad_text))
			_rs_wipe_tree(RSTORE_TMP)
			gf.free()
			return
	var edit = edit_model.player_edit(NHL_26_27,
		edit_model.team_players(NHL_26_27, 0)[0])
	edit.set_name("Jurgens", "Smith")
	if edit.validate() != "" or not edit.commit()["ok"] \
			or Database.cstring(edit_data.files["KEY"], edit.key + 3, 16) != "Jurgens" \
			or Database.cstring(edit_data.files["KEY"], edit.key + 0x13, 16) != "Smith":
		fail("player ASCII: edit rejected a valid name")
		_rs_wipe_tree(RSTORE_TMP)
		gf.free()
		return

	var create_model := CRM.new(gf)
	var create_data = create_model.open_set(NHL_26_27, _cr_edit_fixture(32), "ASCII Create")
	if create_data == null:
		fail("player ASCII: create fixture")
		_rs_wipe_tree(RSTORE_TMP)
		gf.free()
		return
	var create_snapshot := {}
	for f in CRM.FILE_NAMES:
		create_snapshot[f] = (create_data.files[f] as PackedByteArray).duplicate()
	for bad_text in ["Jürgens", "Jur\tgens", "Jur\ngens", "Jur" + String.chr(0x7f) + "gens"]:
		var rejected = create_model.create_player(NHL_26_27, false)
		rejected.set_name("Ascii", str(bad_text))
		var result: Dictionary = create_model.create_free_agent(NHL_26_27, rejected,
			CRM.MODE_CURRENT, gf)
		if result["ok"] or create_model.is_dirty(NHL_26_27) \
				or not _go_sources_equal(create_data.files, create_snapshot):
			fail("player ASCII: create accepted " + str(bad_text))
			_rs_wipe_tree(RSTORE_TMP)
			gf.free()
			return
	var created = create_model.create_player(NHL_26_27, false)
	created.set_name("Ascii", "Player")
	var made: Dictionary = create_model.create_free_agent(NHL_26_27, created,
		CRM.MODE_CURRENT, gf)
	var made_player: Database.Player = _crm_find_player(
		create_model.free_agents(NHL_26_27), "Player")
	if not made["ok"] or made_player == null or made_player.first != "Ascii" \
			or create_model.is_dirty(NHL_26_27):
		fail("player ASCII: create rejected a valid name")
		_rs_wipe_tree(RSTORE_TMP)
		gf.free()
		return

	var ui_model := CRM.new()
	ui_model.open_set(NHL_26_27, _cr_edit_fixture(32), "ASCII UI")
	var reg = CRS.new(ui_model)
	if not _go_select_set(reg, 0, NHL_26_27):
		fail("player ASCII: selecting the UI fixture set")
		_rs_wipe_tree(RSTORE_TMP)
		gf.free()
		return
	reg.focus_selector(0, CRS.FOCUS_PLAYERS)
	reg.row_click(0, 0)
	reg.handle_key(MenuHub.ENTER)
	var first_at := _crs_popup_index(reg, "First Name:")
	reg.popup_index = first_at
	reg.handle_key(MenuHub.ENTER)
	for _i in reg.popup_text.length():
		reg.handle_key(8)
	var before_bad: String = str(reg.popup_text)
	reg.handle_key(0xe4)
	reg.handle_key(0x100)
	reg.handle_key(0x7f)
	reg.handle_key(0x1f)
	if reg.popup_text != before_bad:
		fail("player ASCII: UI accepted non-ASCII/control input")
		_rs_wipe_tree(RSTORE_TMP)
		gf.free()
		return
	reg.popup_text = "Ääriö"
	reg.handle_key(MenuHub.ENTER)
	if not reg.popup_editing or not reg.popup_notice.contains("ASCII"):
		fail("player ASCII: UI did not reject a non-ASCII replacement")
		_rs_wipe_tree(RSTORE_TMP)
		gf.free()
		return
	for _i in reg.popup_text.length():
		reg.handle_key(8)
	for i in "Ascii".length():
		reg.handle_key("Ascii".unicode_at(i))
	reg.handle_key(MenuHub.ENTER)
	if reg.popup_edit == null or reg.popup_edit.first != "Ascii":
		fail("player ASCII: UI rejected a valid name")
		_rs_wipe_tree(RSTORE_TMP)
		gf.free()
		return

	var keep_fixture := _cr_edit_fixture(32)
	var keep_key: PackedByteArray = keep_fixture["KEY"]
	_cr_put_text(keep_key, 3, "Jürgens")
	_cr_put_text(keep_key, 0x13, "Möller")
	var keep_model := CRM.new(gf)
	var keep_data = keep_model.open_set(NHL_26_27, keep_fixture, "Preserve Names")
	if keep_data == null:
		fail("player ASCII: preserve-names fixture")
		_rs_wipe_tree(RSTORE_TMP)
		gf.free()
		return
	var keep_player: Database.Player = keep_model.team_players(NHL_26_27, 0)[0]
	var before_names: PackedByteArray = (keep_data.files["KEY"] as PackedByteArray).duplicate()
	var before_att: PackedByteArray = (keep_data.files["ATT"] as PackedByteArray).duplicate()
	var expected_key := before_names.duplicate()
	var keep_edit = keep_model.player_edit(NHL_26_27, keep_player)
	keep_edit.set_number(19)
	expected_key[keep_player.key + 1] = 19
	if not keep_edit.commit()["ok"] \
			or (keep_data.files["KEY"] as PackedByteArray) != expected_key \
			or (keep_data.files["ATT"] as PackedByteArray) != before_att \
			or (keep_data.files["TEAMS"] as PackedByteArray) != keep_fixture["TEAMS"] \
			or (keep_data.files["CAREER"] as PackedByteArray) != keep_fixture["CAREER"] \
			or (keep_data.files["SEASON"] as PackedByteArray) != keep_fixture["SEASON"] \
			or before_names.slice(keep_player.key + 3, keep_player.key + 0x13) \
				!= PackedByteArray([0x4a, 0xfc, 0x72, 0x67, 0x65, 0x6e, 0x73, 0, 0, 0, 0, 0, 0, 0, 0, 0]) \
			or before_names.slice(keep_player.key + 0x13, keep_player.key + 0x23) \
				!= PackedByteArray([0x4d, 0xf6, 0x6c, 0x6c, 0x65, 0x72, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0]):
		fail("player ASCII: unchanged non-ASCII names were not preserved")
		_rs_wipe_tree(RSTORE_TMP)
		gf.free()
		return
	var keep_saved: Dictionary = keep_model.save_set(NHL_26_27, CRM.MODE_CURRENT, gf)
	var keep_disk: Dictionary = RSTORE.current_sources(NHL_26_27, gf)
	if not keep_saved["ok"] or keep_model.is_dirty(NHL_26_27) \
			or (keep_disk["KEY"] as PackedByteArray) != expected_key \
			or (keep_disk["ATT"] as PackedByteArray) != before_att:
		fail("player ASCII: save rewrote unchanged non-ASCII names")
		_rs_wipe_tree(RSTORE_TMP)
		gf.free()
		return

	_rs_wipe_tree(RSTORE_TMP)
	gf.free()
	if failures == before:
		print("player ASCII: edit/create accepted ASCII; non-ASCII/control rejected; old name bytes preserved ok")

## New free agents: verified record sizes, defaults, append offsets, zero-filled
## history records, per-set independence, and no TEAMS changes.  All saves go
## to an isolated user data directory.
func central_registry_create_tests() -> void:
	var before := failures
	_rs_wipe_tree(RSTORE_TMP)
	var GF := load("res://autoload/GameFiles.gd")
	var gf: Node = GF.new()
	gf.use_data = true
	gf.data_dir = RSTORE_DATA
	var model := CRM.new(gf)
	var data = model.open_set(NHL_26_27, _cr_create_empty_fixture(32), "Create Fixture")
	var other = model.open_set(INTERNATIONAL_2627, _cr_create_empty_fixture(6),
		"Other Create Fixture")
	if data == null or other == null:
		fail("create: fixtures")
		_rs_wipe_tree(RSTORE_TMP)
		gf.free()
		return
	var original_model := CRM.new(gf)
	var original = original_model.open_set(RosterSets.ORIGINAL,
		_cr_create_empty_fixture(28), "Original Create", CRM.MODE_ORIGINAL)
	if original == null or original_model.can_create_free_agent(RosterSets.ORIGINAL,
			CRM.MODE_ORIGINAL) or original_model.create_player(RosterSets.ORIGINAL, false,
			CRM.MODE_ORIGINAL) != null:
		fail("create: Original was not read-only")
		_rs_wipe_tree(RSTORE_TMP)
		gf.free()
		return
	if not model.can_create_free_agent(NHL_26_27) or model.free_agents(NHL_26_27) != []:
		fail("create: Current free-agent availability")
		_rs_wipe_tree(RSTORE_TMP)
		gf.free()
		return
	var base := {}
	for f in CRM.FILE_NAMES:
		base[f] = (data.files[f] as PackedByteArray).duplicate()
	var other_base := {}
	for f in CRM.FILE_NAMES:
		other_base[f] = (other.files[f] as PackedByteArray).duplicate()

	var create = model.create_player(NHL_26_27, false)
	if create == null or not create.valid() or create.first != "" or create.last != "" \
			or create.number != 0 or create.position != "C" or create.goalie \
			or create.ratings.size() != 0x14 or create.rating(0) != 1 \
			or create.rating(1) != 7 or create.rating(3) != 9 or create.rating(14) != 5 \
			or create.field_rows().size() != 19:
		fail("create: skater defaults")
		_rs_wipe_tree(RSTORE_TMP)
		gf.free()
		return
	var bad_cases := []
	var bad := model.create_player(NHL_26_27, false)
	bad.last = ""
	bad_cases.append(bad)
	bad = model.create_player(NHL_26_27, false)
	bad.first = "ThisNameIsTooLong"
	bad_cases.append(bad)
	bad = model.create_player(NHL_26_27, false)
	bad.number = 100
	bad_cases.append(bad)
	bad = model.create_player(NHL_26_27, false)
	bad.position = "G"
	bad_cases.append(bad)
	bad = model.create_player(NHL_26_27, false)
	bad.ratings[1] = 99
	bad_cases.append(bad)
	for invalid in bad_cases:
		var rejected: Dictionary = model.create_free_agent(NHL_26_27, invalid,
			CRM.MODE_CURRENT, gf)
		if rejected["ok"] or str(rejected["category"]) != RSTORE.SAVE_VALIDATION \
				or model.is_dirty(NHL_26_27) or not _go_sources_equal(data.files, base):
			fail("create: invalid draft accepted/changed files")
			_rs_wipe_tree(RSTORE_TMP)
			gf.free()
			return
	var other_draft = model.create_player(INTERNATIONAL_2627, false)
	other_draft.set_name("Wrong", "Set")
	if model.create_free_agent(NHL_26_27, other_draft,
			CRM.MODE_CURRENT, gf)["ok"] or not _go_sources_equal(data.files, base):
		fail("create: draft from another set accepted")
		_rs_wipe_tree(RSTORE_TMP)
		gf.free()
		return

	create.set_name("Uusi", "Pelaaja")
	create.set_number(42)
	if not create.set_position("L") or not create.set_rating(1, 12) \
			or not create.set_rating(19, 10):
		fail("create: skater setters")
		_rs_wipe_tree(RSTORE_TMP)
		gf.free()
		return
	var old_key := (base["KEY"] as PackedByteArray).size()
	var old_att := (base["ATT"] as PackedByteArray).size()
	var old_career := (base["CAREER"] as PackedByteArray).size()
	var old_season := (base["SEASON"] as PackedByteArray).size()
	var expected_att := _cr_create_att(false, {1: 12, 19: 10})
	var created: Dictionary = model.create_free_agent(NHL_26_27, create,
		CRM.MODE_CURRENT, gf)
	if not created["ok"] or not created["changed"] or model.is_dirty(NHL_26_27) \
			or int(created.get("key", -1)) != old_key:
		fail("create: skater save: " + str(created.get("error", "")))
		_rs_wipe_tree(RSTORE_TMP)
		gf.free()
		return
	var key: PackedByteArray = data.files["KEY"]
	var att: PackedByteArray = data.files["ATT"]
	var career: PackedByteArray = data.files["CAREER"]
	var season: PackedByteArray = data.files["SEASON"]
	if key.size() != old_key + CRM.KEY_RECORD or att.size() != old_att + 0x14 \
			or career.size() != old_career + 0x28 or season.size() != old_season + 0x2f:
		fail("create: skater record sizes")
		_rs_wipe_tree(RSTORE_TMP)
		gf.free()
		return
	if key.slice(0, old_key) != (base["KEY"] as PackedByteArray) \
			or att.slice(0, old_att) != (base["ATT"] as PackedByteArray) \
			or career.slice(0, old_career) != (base["CAREER"] as PackedByteArray) \
			or season.slice(0, old_season) != (base["SEASON"] as PackedByteArray) \
			or (data.files["TEAMS"] as PackedByteArray) != (base["TEAMS"] as PackedByteArray):
		fail("create: existing bytes or TEAMS changed")
		_rs_wipe_tree(RSTORE_TMP)
		gf.free()
		return
	if key[old_key] != 0xff or key[old_key + 1] != 42 or key[old_key + 2] != "L".unicode_at(0) \
			or Database.cstring(key, old_key + 3, 16) != "Uusi" \
			or Database.cstring(key, old_key + 0x13, 16) != "Pelaaja" \
			or key.decode_s32(old_key + 0x24) != old_att \
			or key.decode_s32(old_key + 0x28) != old_career \
			or key.decode_s32(old_key + 0x2c) != old_season \
			or key[old_key + 0x30] != 0:
		fail("create: skater KEY record")
		_rs_wipe_tree(RSTORE_TMP)
		gf.free()
		return
	if att.slice(old_att, old_att + 0x14) != expected_att \
			or career.slice(old_career, old_career + 0x28) != _cr_zeroes(0x28) \
			or season.slice(old_season, old_season + 0x2f) != _cr_zeroes(0x2f):
		fail("create: skater ATT/CAREER/SEASON records")
		_rs_wipe_tree(RSTORE_TMP)
		gf.free()
		return
	var fresh: Database.Player = _crm_find_player(model.free_agents(NHL_26_27), "Pelaaja")
	if fresh == null or fresh.key != old_key or fresh.number != 42 or fresh.position != "L" \
			or fresh.goalie or fresh.ratings[1] != 12 or fresh.ratings[19] != 10:
		fail("create: skater reload")
		_rs_wipe_tree(RSTORE_TMP)
		gf.free()
		return
	if not _go_sources_equal(other.files, other_base):
		fail("create: another set changed")
		_rs_wipe_tree(RSTORE_TMP)
		gf.free()
		return

	var old_key_g := key.size()
	var old_att_g := att.size()
	var old_career_g := career.size()
	var old_season_g := season.size()
	var goalie = model.create_player(NHL_26_27, true)
	if goalie == null or goalie.position != "G" or goalie.ratings.size() != 0x10 \
			or goalie.rating(0) != 1 or goalie.rating(1) != 7 or goalie.field_rows().size() != 15:
		fail("create: goalie defaults")
		_rs_wipe_tree(RSTORE_TMP)
		gf.free()
		return
	goalie.set_name("Maalivahti", "Testi")
	goalie.set_number(60)
	if not goalie.set_rating(0, 0) or not goalie.set_rating(5, 12) \
			or not goalie.set_rating(11, 14):
		fail("create: goalie setters")
		_rs_wipe_tree(RSTORE_TMP)
		gf.free()
		return
	var goalie_att := _cr_create_att(true, {0: 0, 5: 12, 11: 14})
	var goalie_done: Dictionary = model.create_free_agent(NHL_26_27, goalie,
		CRM.MODE_CURRENT, gf)
	if not goalie_done["ok"] or int(goalie_done.get("key", -1)) != old_key_g:
		fail("create: goalie save: " + str(goalie_done.get("error", "")))
		_rs_wipe_tree(RSTORE_TMP)
		gf.free()
		return
	key = data.files["KEY"]
	att = data.files["ATT"]
	career = data.files["CAREER"]
	season = data.files["SEASON"]
	if key.size() != old_key_g + CRM.KEY_RECORD or att.size() != old_att_g + 0x10 \
			or career.size() != old_career_g + 0x36 or season.size() != old_season_g + 0x36:
		fail("create: goalie record sizes")
		_rs_wipe_tree(RSTORE_TMP)
		gf.free()
		return
	if key[old_key_g + 2] != 0x47 or key.decode_s32(old_key_g + 0x24) != old_att_g \
			or key.decode_s32(old_key_g + 0x28) != old_career_g \
			or key.decode_s32(old_key_g + 0x2c) != old_season_g \
			or att.slice(old_att_g, old_att_g + 0x10) != goalie_att \
			or career.slice(old_career_g, old_career_g + 0x36) != _cr_zeroes(0x36) \
			or season.slice(old_season_g, old_season_g + 0x36) != _cr_zeroes(0x36):
		fail("create: goalie records/addresses")
		_rs_wipe_tree(RSTORE_TMP)
		gf.free()
		return
	var fresh_goalie: Database.Player = _crm_find_player(
		model.free_agents(NHL_26_27), "Testi")
	if fresh_goalie == null or not fresh_goalie.goalie or fresh_goalie.number != 60 \
			or fresh_goalie.ratings[5] != 12 or fresh_goalie.ratings[11] != 14:
		fail("create: goalie reload")
		_rs_wipe_tree(RSTORE_TMP)
		gf.free()
		return
	var disk: Dictionary = RSTORE.current_sources(NHL_26_27, gf)
	if not _go_sources_equal(disk, data.files) or not _rp_leftovers(RSTORE_DATA).is_empty() \
			or RSTORE.generated_current_sources(NHL_26_27, gf)["state"] != RSTORE.OVERLAY_VALID:
		fail("create: saved overlay/leftovers")
	_rs_wipe_tree(RSTORE_TMP)
	gf.free()
	if failures == before:
		print("create free agent: skater/goalie sizes, defaults, offsets, zero history, isolation ok")

## The same create workflow reaches all five Current sets: Original's shared
## root overlay and each generated set's own overlay.
func central_registry_create_all_sets_tests() -> void:
	var before := failures
	_rs_wipe_tree(RSTORE_TMP)
	var GF := load("res://autoload/GameFiles.gd")
	var gf: Node = GF.new()
	gf.use_data = true
	gf.data_dir = RSTORE_DATA
	if not _rp_original_installation():
		fail("create all sets: installation baseline")
		_rs_wipe_tree(RSTORE_TMP)
		gf.free()
		return
	gf.set_game_dir(RSTORE_GAME, false)
	var counts := [28, 14, 17, 32, 7]
	var model := CRM.new(gf)
	for set_index in counts.size():
		var fixture := _cr_create_empty_fixture(int(counts[set_index]))
		var data = model.open_set(set_index, fixture, "Create Set %d" % set_index)
		if data == null or not model.can_create_free_agent(set_index):
			fail("create all sets: set %d unavailable" % set_index)
			_rs_wipe_tree(RSTORE_TMP)
			gf.free()
			return
		var goalie := set_index % 2 == 1
		var create = model.create_player(set_index, goalie)
		create.set_name("Set", "Player%d" % set_index)
		create.set_number(set_index + 1)
		if goalie:
			create.set_position("G")
		var result: Dictionary = model.create_free_agent(set_index, create,
			CRM.MODE_CURRENT, gf)
		var agents: Array = model.free_agents(set_index)
		if not result["ok"] or model.is_dirty(set_index) or agents.size() != 1 \
				or agents[0].last != "Player%d" % set_index \
				or agents[0].goalie != goalie \
				or (data.files["KEY"] as PackedByteArray)[agents[0].key] != 0xff:
			fail("create all sets: set %d save: %s" % [set_index,
				str(result.get("error", ""))])
			_rs_wipe_tree(RSTORE_TMP)
			gf.free()
			return
		var disk: Dictionary = RSTORE.current_sources(set_index, gf)
		var db := Database.open(disk["TEAMS"], disk["KEY"], disk["ATT"])
		if db == null or db.load_team(0) == null:
			fail("create all sets: set %d saved database" % set_index)
			_rs_wipe_tree(RSTORE_TMP)
			gf.free()
			return
	if not _rp_leftovers(RSTORE_DATA).is_empty():
		fail("create all sets: temp files left behind")
	_rs_wipe_tree(RSTORE_TMP)
	gf.free()
	if failures == before:
		print("create free agent all sets: Original root + four generated overlays ok")

## Failed creation keeps the active set and prior staged edits unchanged; a
## retry appends exactly one record and persists both changes.
func central_registry_create_retry_tests() -> void:
	var before := failures
	_rs_wipe_tree(RSTORE_TMP)
	var GF := load("res://autoload/GameFiles.gd")
	var gf: Node = GF.new()
	gf.use_data = true
	gf.data_dir = RSTORE_DATA
	var model := CRM.new(gf)
	var data = model.open_set(NHL_26_27, _cr_create_empty_fixture(32), "Create Retry")
	if data == null:
		fail("create retry: fixture")
		_rs_wipe_tree(RSTORE_TMP)
		gf.free()
		return
	var staged = model.player_edit(NHL_26_27, model.team_players(NHL_26_27, 0)[0])
	staged.set_number(55)
	if not staged.commit()["ok"] or not model.is_dirty(NHL_26_27):
		fail("create retry: staged edit")
		_rs_wipe_tree(RSTORE_TMP)
		gf.free()
		return
	var snapshot := {}
	for f in CRM.FILE_NAMES:
		snapshot[f] = (data.files[f] as PackedByteArray).duplicate()
	var old_key: int = (snapshot["KEY"] as PackedByteArray).size()
	var old_count: int = model.free_agents(NHL_26_27).size()
	var create = model.create_player(NHL_26_27, false)
	create.set_name("Retry", "Agent")
	create.set_number(63)
	var write_fail := func(_path, _data): return false
	var failed: Dictionary = model.create_free_agent(NHL_26_27, create,
		CRM.MODE_CURRENT, gf, {"write_file": write_fail})
	if failed["ok"] or str(failed["category"]) != RSTORE.SAVE_STAGING \
			or not model.is_dirty(NHL_26_27) or failed["changed"] \
			or model.free_agents(NHL_26_27).size() != old_count \
			or not _go_sources_equal(data.files, snapshot) \
			or not _rp_leftovers(RSTORE_DATA).is_empty():
		fail("create retry: failed save changed active data")
		_rs_wipe_tree(RSTORE_TMP)
		gf.free()
		return
	var retried: Dictionary = model.create_free_agent(NHL_26_27, create,
		CRM.MODE_CURRENT, gf)
	if not retried["ok"] or model.is_dirty(NHL_26_27) \
			or model.free_agents(NHL_26_27).size() != old_count + 1 \
			or (data.files["KEY"] as PackedByteArray).size() != old_key + CRM.KEY_RECORD:
		fail("create retry: retry did not append once")
		_rs_wipe_tree(RSTORE_TMP)
		gf.free()
		return
	var player: Database.Player = model.team_players(NHL_26_27, 0)[0]
	var fresh: Database.Player = _crm_find_player(model.free_agents(NHL_26_27), "Agent")
	var disk: Dictionary = RSTORE.current_sources(NHL_26_27, gf)
	if fresh == null or fresh.number != 63 or player.number != 55 \
			or not _go_sources_equal(disk, data.files) \
			or not _rp_leftovers(RSTORE_DATA).is_empty():
		fail("create retry: staged edit or saved bytes lost")
	_rs_wipe_tree(RSTORE_TMP)
	gf.free()
	if failures == before:
		print("create free agent retry: failure unchanged, retry appended exactly once ok")

## Transfer validation and exact byte writes: team-to-team, team-to-free-agents,
## free-agent-to-team, goalie slot selection, jersey conflicts, full teams,
## source ownership, dirty retry and the 30-free-agent cap.
func central_registry_transfer_tests() -> void:
	var before := failures
	_rs_wipe_tree(RSTORE_TMP)
	var GF := load("res://autoload/GameFiles.gd")
	var gf: Node = GF.new()
	gf.use_data = true
	gf.data_dir = RSTORE_DATA
	var fixture := _ctr_transfer_fixture()
	var case := _ctr_transfer_case(fixture, gf)
	var model = case["model"]
	var data = case["data"]
	var other = model.open_set(INTERNATIONAL_2627, _ctr_transfer_fixture(),
		"Other Transfer")
	var original = model.open_set(NHL_26_27, fixture, "Transfer Original",
		CRM.MODE_ORIGINAL)
	if data == null or other == null or original == null:
		fail("transfer: fixture")
		_rs_wipe_tree(RSTORE_TMP)
		gf.free()
		return
	var move := _crm_find_player(model.team_players(NHL_26_27, 0), "Move")
	var stay := _crm_find_player(model.team_players(NHL_26_27, 0), "Stay")
	var goalie := _crm_find_player(model.team_players(NHL_26_27, 0), "Goalie")
	var beta := _crm_find_player(model.team_players(NHL_26_27, 1), "One")
	var dup := _crm_find_player(model.team_players(NHL_26_27, 3), "Dup")
	var agent := _crm_find_player(model.free_agents(NHL_26_27), "Agent")
	if move == null or stay == null or goalie == null or beta == null or dup == null \
			or agent == null:
		fail("transfer: fixture players")
		_rs_wipe_tree(RSTORE_TMP)
		gf.free()
		return
	var check: Dictionary = model.transfer_check(NHL_26_27, CRM.MODE_CURRENT, 0,
		move, NHL_26_27, CRM.MODE_CURRENT, 0)
	if check["ok"]:
		fail("transfer: same team accepted")
		_rs_wipe_tree(RSTORE_TMP)
		gf.free()
		return
	check = model.transfer_check(NHL_26_27, CRM.MODE_CURRENT, CRM.NO_TEAM, agent,
		NHL_26_27, CRM.MODE_CURRENT, CRM.NO_TEAM)
	if check["ok"]:
		fail("transfer: free-agent no-op accepted")
		_rs_wipe_tree(RSTORE_TMP)
		gf.free()
		return
	check = model.transfer_check(NHL_26_27, CRM.MODE_CURRENT, 0, move,
		INTERNATIONAL_2627, CRM.MODE_CURRENT, 0)
	if check["ok"]:
		fail("transfer: cross-set accepted")
		_rs_wipe_tree(RSTORE_TMP)
		gf.free()
		return
	check = model.transfer_check(NHL_26_27, CRM.MODE_ORIGINAL, 0, move,
		NHL_26_27, CRM.MODE_CURRENT, 1)
	if check["ok"]:
		fail("transfer: Original accepted")
		_rs_wipe_tree(RSTORE_TMP)
		gf.free()
		return
	check = model.transfer_check(NHL_26_27, CRM.MODE_CURRENT, 0, beta,
		NHL_26_27, CRM.MODE_CURRENT, 1)
	if check["ok"]:
		fail("transfer: player not on source accepted")
		_rs_wipe_tree(RSTORE_TMP)
		gf.free()
		return
	check = model.transfer_check(NHL_26_27, CRM.MODE_CURRENT, 0, null,
		NHL_26_27, CRM.MODE_CURRENT, 1)
	if check["ok"]:
		fail("transfer: missing player accepted")
		_rs_wipe_tree(RSTORE_TMP)
		gf.free()
		return
	check = model.transfer_check(NHL_26_27, CRM.MODE_CURRENT, 0, move,
		NHL_26_27, CRM.MODE_CURRENT, 3)
	if check["ok"] or not str(check["error"]).contains("Jersey number 10"):
		fail("transfer: jersey conflict")
		_rs_wipe_tree(RSTORE_TMP)
		gf.free()
		return
	check = model.transfer_check(NHL_26_27, CRM.MODE_CURRENT, 0, move,
		NHL_26_27, CRM.MODE_CURRENT, 4)
	if check["ok"] or not str(check["error"]).contains("Jersey number 10") \
			or not str(check["error"]).contains("Class"):
		fail("transfer: cross-class jersey conflict")
		_rs_wipe_tree(RSTORE_TMP)
		gf.free()
		return
	check = model.transfer_check(NHL_26_27, CRM.MODE_CURRENT, 0, move,
		NHL_26_27, CRM.MODE_CURRENT, 2)
	if check["ok"] or not str(check["error"]).contains("no open skater slot"):
		fail("transfer: full skater roster")
		_rs_wipe_tree(RSTORE_TMP)
		gf.free()
		return
	check = model.transfer_check(NHL_26_27, CRM.MODE_CURRENT, 0, goalie,
		NHL_26_27, CRM.MODE_CURRENT, 2)
	if check["ok"] or not str(check["error"]).contains("no open goalie slot"):
		fail("transfer: full goalie roster")
		_rs_wipe_tree(RSTORE_TMP)
		gf.free()
		return

	var team_case := _ctr_transfer_case(fixture, gf)
	var team_model = team_case["model"]
	var team_data = team_case["data"]
	var team_move := _crm_find_player(team_model.team_players(NHL_26_27, 0), "Move")
	var team_base := _ctr_files_copy(team_data)
	var moved: Dictionary = team_model.transfer_player(NHL_26_27, CRM.MODE_CURRENT,
		0, team_move, NHL_26_27, CRM.MODE_CURRENT, 1, gf)
	if not moved["ok"] or not moved["changed"] or team_model.is_dirty(NHL_26_27) \
			or int(moved["source_slot"]) != 0 or int(moved["destination_slot"]) != 1 \
			or int(moved["player_key"]) != team_move.key:
		fail("transfer: team to team save: " + str(moved.get("error", "")))
		_rs_wipe_tree(RSTORE_TMP)
		gf.free()
		return
	if not _ctr_assert_transfer_bytes(team_data, team_base, team_move, 0, 0, 1, 1,
			"transfer team") \
			or team_model.team_slots(NHL_26_27, 0)[0] != null \
			or team_model.team_slots(NHL_26_27, 1)[1] == null \
			or team_model.team_slots(NHL_26_27, 1)[1].key != team_move.key:
		fail("transfer: team to team roster slots")
		_rs_wipe_tree(RSTORE_TMP)
		gf.free()
		return
	var team_disk: Dictionary = RSTORE.current_sources(NHL_26_27, gf)
	if not _go_sources_equal(team_disk, team_data.files) \
			or not _rp_leftovers(RSTORE_DATA).is_empty():
		fail("transfer: team to team disk/leftovers")

	var fa_case := _ctr_transfer_case(fixture, gf)
	var fa_model = fa_case["model"]
	var fa_data = fa_case["data"]
	var fa_move := _crm_find_player(fa_model.team_players(NHL_26_27, 0), "Move")
	var fa_base := _ctr_files_copy(fa_data)
	var to_fa: Dictionary = fa_model.transfer_player(NHL_26_27, CRM.MODE_CURRENT,
		0, fa_move, NHL_26_27, CRM.MODE_CURRENT, CRM.NO_TEAM, gf)
	if not to_fa["ok"] or int(to_fa["source_slot"]) != 0 \
			or int(to_fa["destination_slot"]) != -1 \
			or (fa_data.files["KEY"] as PackedByteArray)[fa_move.key] != CRM.FREE_AGENT \
			or _crm_find_player(fa_model.free_agents(NHL_26_27), "Move") == null \
			or not _ctr_assert_transfer_bytes(fa_data, fa_base, fa_move, 0, 0,
				CRM.NO_TEAM, -1, "transfer to free agents"):
		fail("transfer: team to free agents")
		_rs_wipe_tree(RSTORE_TMP)
		gf.free()
		return

	var from_fa_case := _ctr_transfer_case(fixture, gf)
	var from_fa_model = from_fa_case["model"]
	var from_fa_data = from_fa_case["data"]
	var from_agent := _crm_find_player(from_fa_model.free_agents(NHL_26_27), "Agent")
	var from_fa_base := _ctr_files_copy(from_fa_data)
	var from_fa: Dictionary = from_fa_model.transfer_player(NHL_26_27,
		CRM.MODE_CURRENT, CRM.NO_TEAM, from_agent, NHL_26_27, CRM.MODE_CURRENT, 1, gf)
	if not from_fa["ok"] or int(from_fa["source_slot"]) != -1 \
			or int(from_fa["destination_slot"]) != 1 \
			or _crm_find_player(from_fa_model.free_agents(NHL_26_27), "Agent") != null \
			or not _ctr_assert_transfer_bytes(from_fa_data, from_fa_base, from_agent,
				CRM.NO_TEAM, -1, 1, 1, "transfer from free agents"):
		fail("transfer: free agents to team")
		_rs_wipe_tree(RSTORE_TMP)
		gf.free()
		return

	var goalie_case := _ctr_transfer_case(fixture, gf)
	var goalie_model = goalie_case["model"]
	var goalie_data = goalie_case["data"]
	var goalie_player := _crm_find_player(goalie_model.team_players(NHL_26_27, 0),
		"Goalie")
	var goalie_base := _ctr_files_copy(goalie_data)
	var goalie_move: Dictionary = goalie_model.transfer_player(NHL_26_27,
		CRM.MODE_CURRENT, 0, goalie_player, NHL_26_27, CRM.MODE_CURRENT, 1, gf)
	if not goalie_move["ok"] or not goalie_move["goalie"] \
			or int(goalie_move["source_slot"]) != 25 \
			or int(goalie_move["destination_slot"]) != 25 \
			or not _ctr_assert_transfer_bytes(goalie_data, goalie_base, goalie_player,
				0, 25, 1, 25, "transfer goalie"):
		fail("transfer: goalie slot")
		_rs_wipe_tree(RSTORE_TMP)
		gf.free()
		return

	var dup_case := _ctr_transfer_case(fixture, gf)
	var dup_model = dup_case["model"]
	var dup_data = dup_case["data"]
	var stay_player := _crm_find_player(dup_model.team_players(NHL_26_27, 0), "Stay")
	var dup_base := _ctr_files_copy(dup_data)
	var to_dup: Dictionary = dup_model.transfer_player(NHL_26_27, CRM.MODE_CURRENT,
		0, stay_player, NHL_26_27, CRM.MODE_CURRENT, 3, gf)
	if not to_dup["ok"] or int(to_dup["destination_slot"]) != 1 \
			or not _ctr_assert_transfer_bytes(dup_data, dup_base, stay_player,
				0, 1, 3, 1, "transfer duplicate jerseys"):
		fail("transfer: unrelated duplicate jerseys blocked")
		_rs_wipe_tree(RSTORE_TMP)
		gf.free()
		return

	var retry_case := _ctr_transfer_case(fixture, gf)
	var retry_model = retry_case["model"]
	var retry_data = retry_case["data"]
	var retry_move := _crm_find_player(retry_model.team_players(NHL_26_27, 0), "Move")
	var retry_stay := _crm_find_player(retry_model.team_players(NHL_26_27, 0), "Stay")
	var edit = retry_model.player_edit(NHL_26_27, retry_stay)
	edit.set_number(12)
	if not edit.commit()["ok"] or not retry_model.is_dirty(NHL_26_27):
		fail("transfer retry: staged edit")
		_rs_wipe_tree(RSTORE_TMP)
		gf.free()
		return
	var retry_base := _ctr_files_copy(retry_data)
	var write_fail := func(_path, _data): return false
	var failed: Dictionary = retry_model.transfer_player(NHL_26_27,
		CRM.MODE_CURRENT, 0, retry_move, NHL_26_27, CRM.MODE_CURRENT, 1, gf,
		{"write_file": write_fail})
	if failed["ok"] or str(failed["category"]) != RSTORE.SAVE_STAGING \
			or failed["changed"] or not retry_model.is_dirty(NHL_26_27) \
			or not _go_sources_equal(retry_data.files, retry_base) \
			or not _rp_leftovers(RSTORE_DATA).is_empty():
		fail("transfer retry: failure changed live data/dirty")
		_rs_wipe_tree(RSTORE_TMP)
		gf.free()
		return
	var retried: Dictionary = retry_model.transfer_player(NHL_26_27,
		CRM.MODE_CURRENT, 0, retry_move, NHL_26_27, CRM.MODE_CURRENT, 1, gf)
	if not retried["ok"] or retry_model.is_dirty(NHL_26_27) \
			or not _ctr_assert_transfer_bytes(retry_data, retry_base, retry_move,
				0, 0, 1, 1, "transfer retry") \
			or _crm_find_player(retry_model.team_players(NHL_26_27, 0),
				"Stay").number != 12 \
			or _crm_find_player(retry_model.team_players(NHL_26_27, 1),
				"Move") == null:
		fail("transfer retry: retry lost staged edits or transfer")
		_rs_wipe_tree(RSTORE_TMP)
		gf.free()
		return

	var cap29 = CRM.new()
	var cap29_data = cap29.open_set(NHL_26_27, _ctr_fa_fixture(29), "Cap 29")
	var cap30 = CRM.new()
	var cap30_data = cap30.open_set(NHL_26_27, _ctr_fa_fixture(30), "Cap 30")
	if cap29_data == null or cap30_data == null \
			or cap29_data.free_agents().size() != 29 \
			or cap30_data.free_agents().size() != 30 \
			or not cap29.can_create_free_agent(NHL_26_27) \
			or cap30.can_create_free_agent(NHL_26_27):
		fail("transfer cap: 29/30 availability")
		_rs_wipe_tree(RSTORE_TMP)
		gf.free()
		return
	var cap_snapshot := _ctr_files_copy(cap30_data)
	var cap_create = cap30.create_player(NHL_26_27, false)
	var cap_result: Dictionary = cap30.create_free_agent(NHL_26_27, cap_create)
	if cap_result["ok"] or not str(cap_result["error"]).contains("full") \
			or cap30.is_dirty(NHL_26_27) \
			or not _go_sources_equal(cap30_data.files, cap_snapshot):
		fail("transfer cap: create accepted at 30")
		_rs_wipe_tree(RSTORE_TMP)
		gf.free()
		return
	var cap_move := _crm_find_player(cap30.team_players(NHL_26_27, 0), "Skater")
	var cap_check: Dictionary = cap30.transfer_check(NHL_26_27, CRM.MODE_CURRENT,
		0, cap_move, NHL_26_27, CRM.MODE_CURRENT, CRM.NO_TEAM)
	if cap_check["ok"] or not str(cap_check["error"]).contains("full"):
		fail("transfer cap: team to full free agents accepted")
		_rs_wipe_tree(RSTORE_TMP)
		gf.free()
		return
	_rs_wipe_tree(RSTORE_DATA)
	var cap_agent = cap30.free_agents(NHL_26_27)[0]
	var out_of_fa: Dictionary = cap30.transfer_player(NHL_26_27, CRM.MODE_CURRENT,
		CRM.NO_TEAM, cap_agent, NHL_26_27, CRM.MODE_CURRENT, 1, gf)
	if not out_of_fa["ok"] or cap30.free_agents(NHL_26_27).size() != 29:
		fail("transfer cap: free agents to team refused at 30")
		_rs_wipe_tree(RSTORE_TMP)
		gf.free()
		return

	_rs_wipe_tree(RSTORE_TMP)
	gf.free()
	if failures == before:
		print("transfer: validation, rosters, goalie, jerseys, dirty retry, 30-agent cap ok")

func central_registry_transfer_all_sets_tests() -> void:
	var before := failures
	var GF := load("res://autoload/GameFiles.gd")
	var gf: Node = GF.new()
	gf.use_data = true
	for set_index in RosterSets.installed().size():
		_rs_wipe_tree(RSTORE_TMP)
		if not _ctr_install_original():
			fail("transfer all sets: installation baseline")
			_rs_wipe_tree(RSTORE_TMP)
			gf.free()
			return
		gf.data_dir = RSTORE_DATA
		gf.set_game_dir(RSTORE_GAME, false)
		var sources := _ctr_shipped_sources(set_index)
		var model := CRM.new(gf)
		var data = model.open_set(set_index, sources, "Transfer Set %d" % set_index)
		if data == null:
			fail("transfer all sets: set %d unavailable" % set_index)
			_rs_wipe_tree(RSTORE_TMP)
			gf.free()
			return
		var source_team := -1
		var player = null
		for team_index in data.team_count:
			var players: Array = data.team_players(team_index)
			if not players.is_empty():
				source_team = team_index
				player = players[0]
				break
		if player == null:
			fail("transfer all sets: set %d has no player" % set_index)
			_rs_wipe_tree(RSTORE_TMP)
			gf.free()
			return
		var base := _ctr_files_copy(data)
		var result: Dictionary = model.transfer_player(set_index, CRM.MODE_CURRENT,
			source_team, player, set_index, CRM.MODE_CURRENT, CRM.NO_TEAM, gf)
		if not result["ok"]:
			fail("transfer all sets: set %d save: %s" % [set_index,
				str(result.get("error", ""))])
			_rs_wipe_tree(RSTORE_TMP)
			gf.free()
			return
		var source_slot := int(result.get("source_slot", -1))
		if not _ctr_assert_transfer_bytes(data, base, player, source_team, source_slot,
				CRM.NO_TEAM, -1, "transfer all sets %d" % set_index) \
				or data.free_agents().size() != 1:
			fail("transfer all sets: set %d bytes/free agents" % set_index)
			_rs_wipe_tree(RSTORE_TMP)
			gf.free()
			return
		var disk: Dictionary = RSTORE.current_sources(set_index, gf)
		if not _go_sources_equal(disk, data.files) \
				or not _rp_leftovers(RSTORE_DATA).is_empty():
			fail("transfer all sets: set %d disk/leftovers" % set_index)
			_rs_wipe_tree(RSTORE_TMP)
			gf.free()
			return
	_rs_wipe_tree(RSTORE_TMP)
	gf.free()
	if failures == before:
		print("transfer all sets: each shipped Current set source-to-free-agent bytes ok")

func central_registry_delete_tests() -> void:
	var before := failures
	_rs_wipe_tree(RSTORE_TMP)
	var GF := load("res://autoload/GameFiles.gd")
	var gf: Node = GF.new()
	gf.use_data = true
	gf.data_dir = RSTORE_DATA
	var fixture := _ctr_fa_fixture(4)
	var model := CRM.new(gf)
	var data = model.open_set(NHL_26_27, fixture, "Delete Fixture")
	if data == null:
		fail("delete: fixture")
		_rs_wipe_tree(RSTORE_TMP)
		gf.free()
		return
	var agent = _crm_find_player(model.free_agents(NHL_26_27), "Young")
	var team_player: Database.Player = model.team_players(NHL_26_27, 0)[0]
	var snapshot := _ctr_files_copy(data)
	if agent == null or team_player == null:
		fail("delete: fixture players")
		_rs_wipe_tree(RSTORE_TMP)
		gf.free()
		return
	var bad: Dictionary = model.delete_free_agent(NHL_26_27, team_player,
		CRM.MODE_CURRENT, gf)
	if bad["ok"] or not str(bad["error"]).contains("Free Agents") \
			or not _go_sources_equal(data.files, snapshot):
		fail("delete: team player accepted")
		_rs_wipe_tree(RSTORE_TMP)
		gf.free()
		return
	var original = model.open_set(NHL_26_27, _ctr_fa_fixture(4),
		"Delete Original", CRM.MODE_ORIGINAL)
	var org_agent = _crm_find_player(original.free_agents(), "Young") if original != null else null
	var org_bad: Dictionary = model.delete_free_agent(NHL_26_27, org_agent,
		CRM.MODE_ORIGINAL, gf)
	if org_bad["ok"] or not str(org_bad["error"]).contains("read-only"):
		fail("delete: Original accepted")
		_rs_wipe_tree(RSTORE_TMP)
		gf.free()
		return
	var ref_fixture := _ctr_fa_fixture(4)
	var ref_teams: PackedByteArray = ref_fixture["TEAMS"]
	ref_teams.encode_s32(0x4c, 0x9c)
	ref_fixture["TEAMS"] = ref_teams
	var ref_model := CRM.new(gf)
	var ref_data = ref_model.open_set(NHL_26_27, ref_fixture,
		"Delete Referenced")
	var ref_agent = _crm_find_player(ref_model.free_agents(NHL_26_27), "Young")
	var ref_snapshot := _ctr_files_copy(ref_data)
	var ref_bad: Dictionary = ref_model.delete_free_agent(NHL_26_27, ref_agent,
		CRM.MODE_CURRENT, gf)
	if ref_bad["ok"] or not str(ref_bad["error"]).contains("team roster") \
			or not _go_sources_equal(ref_data.files, ref_snapshot):
		fail("delete: TEAMS-referenced free agent accepted")
		_rs_wipe_tree(RSTORE_TMP)
		gf.free()
		return
	var misaligned := Database.Player.new()
	misaligned.key = agent.key + 1
	var offset_bad: Dictionary = model.delete_free_agent(NHL_26_27, misaligned,
		CRM.MODE_CURRENT, gf)
	if offset_bad["ok"] or not str(offset_bad["error"]).contains("record") \
			or not _go_sources_equal(data.files, snapshot):
		fail("delete: invalid KEY offset accepted")
		_rs_wipe_tree(RSTORE_TMP)
		gf.free()
		return
	var deleted: Dictionary = model.delete_free_agent(NHL_26_27, agent,
		CRM.MODE_CURRENT, gf)
	if not deleted["ok"] or not deleted["changed"] or model.is_dirty(NHL_26_27) \
			or int(deleted["player_key"]) != agent.key \
			or int(deleted["free_agent_count"]) != 3 \
			or str(deleted.get("player_name", "")) != "Zed Young":
		fail("delete: save result " + str(deleted.get("error", "")))
		_rs_wipe_tree(RSTORE_TMP)
		gf.free()
		return
	var key: PackedByteArray = data.files["KEY"]
	var old_key: PackedByteArray = snapshot["KEY"]
	var expected_key: PackedByteArray = old_key.duplicate()
	expected_key[agent.key] = CRM.TOMBSTONE
	if key != expected_key or key.size() != old_key.size() or key[agent.key] != 0xfe:
		fail("delete: bytes changed outside KEY +0")
		_rs_wipe_tree(RSTORE_TMP)
		gf.free()
		return
	for f in ["TEAMS", "ATT", "CAREER", "SEASON"]:
		if (data.files[f] as PackedByteArray) != (snapshot[f] as PackedByteArray):
			fail("delete: " + str(f) + " changed")
			_rs_wipe_tree(RSTORE_TMP)
			gf.free()
			return
	var disk: Dictionary = RSTORE.current_sources(NHL_26_27, gf)
	if not _go_sources_equal(disk, data.files) or not _rp_leftovers(RSTORE_DATA).is_empty():
		fail("delete: disk bytes/leftovers")
		_rs_wipe_tree(RSTORE_TMP)
		gf.free()
		return
	var still = false
	for p in model.free_agents(NHL_26_27):
		if p.key == agent.key:
			still = true
	if still or model.free_agents(NHL_26_27).size() != 3 \
			or model.team_players(NHL_26_27, 0).size() != 2:
		fail("delete: in-memory player list")
		_rs_wipe_tree(RSTORE_TMP)
		gf.free()
		return
	var after_delete := _ctr_files_copy(data)
	var again: Dictionary = model.delete_free_agent(NHL_26_27, agent,
		CRM.MODE_CURRENT, gf)
	if again["ok"] or not str(again["error"]).contains("already") \
			or not _go_sources_equal(data.files, after_delete):
		fail("delete: repeated deletion accepted")
		_rs_wipe_tree(RSTORE_TMP)
		gf.free()
		return
	var check: Dictionary = model.transfer_check(NHL_26_27, CRM.MODE_CURRENT,
		CRM.NO_TEAM, agent, NHL_26_27, CRM.MODE_CURRENT, 0)
	var moved: Dictionary = model.transfer_player(NHL_26_27, CRM.MODE_CURRENT,
		CRM.NO_TEAM, agent, NHL_26_27, CRM.MODE_CURRENT, 0, gf)
	if check["ok"] or not str(check["error"]).contains("deleted") or moved["ok"]:
		fail("delete: tombstone transfer accepted")
		_rs_wipe_tree(RSTORE_TMP)
		gf.free()
		return
	if model.player_edit(NHL_26_27, agent) != null:
		fail("delete: tombstone editor opened")
		_rs_wipe_tree(RSTORE_TMP)
		gf.free()
		return
	var sidecar := League.new()
	sidecar.files["KEY"] = key.duplicate()
	sidecar._state_loaded = true
	sidecar.state = {"version": League.STATE_VERSION, "injuries": [{
		"player": agent.key, "active": true, "remaining": 3, "initial": 3,
		"reason": "Test", "period": 1, "fixture": 0, "game_no": 1, "opponent": 0}],
		"streaks": {agent.key: 4}, "processed": {}}
	if sidecar.player_display_name(agent.key) != "Zed Young" \
			or sidecar.injury_of(agent.key).is_empty() \
			or sidecar.player_streak(agent.key) != 4:
		fail("delete: stable sidecar KEY offset")
		_rs_wipe_tree(RSTORE_TMP)
		gf.free()
		return
	var career: PackedByteArray = (data.files["CAREER"] as PackedByteArray).duplicate()
	career.resize(maxi(career.size(), 0x2f))
	career.encode_u16(0, 10)
	var leaders: Dictionary = StatsSort.leaders(0, false, false, data.files["TEAMS"],
		key, career)
	var leader_count := 0
	for k in leaders["keys"]:
		if typeof(k) != TYPE_PACKED_BYTE_ARRAY:
			continue
		leader_count += 1
		if (k as PackedByteArray)[0] == CRM.TOMBSTONE:
			fail("delete: stats included tombstone")
			_rs_wipe_tree(RSTORE_TMP)
			gf.free()
			return
	if leader_count == 0:
		fail("delete: stats fixture produced no leaders")
		_rs_wipe_tree(RSTORE_TMP)
		gf.free()
		return
	var retry_model := CRM.new(gf)
	var retry_data = retry_model.open_set(NHL_26_27, _ctr_fa_fixture(4),
		"Delete Retry")
	var retry_agent = _crm_find_player(retry_model.free_agents(NHL_26_27), "Young")
	var retry_team: Database.Player = retry_model.team_players(NHL_26_27, 0)[0]
	var retry_edit = retry_model.player_edit(NHL_26_27, retry_team)
	retry_edit.set_number(12)
	if retry_data == null or retry_agent == null or not retry_edit.commit()["ok"] \
			or not retry_model.is_dirty(NHL_26_27):
		fail("delete retry: staged edit")
		_rs_wipe_tree(RSTORE_TMP)
		gf.free()
		return
	var retry_base := _ctr_files_copy(retry_data)
	var write_fail := func(_path, _data): return false
	var retry_failed: Dictionary = retry_model.delete_free_agent(NHL_26_27,
		retry_agent, CRM.MODE_CURRENT, gf, {"write_file": write_fail})
	if retry_failed["ok"] or str(retry_failed["category"]) != RSTORE.SAVE_STAGING \
			or retry_failed["changed"] or not retry_model.is_dirty(NHL_26_27) \
			or not _go_sources_equal(retry_data.files, retry_base) \
			or not _rp_leftovers(RSTORE_DATA).is_empty():
		fail("delete retry: failure changed live data/dirty")
		_rs_wipe_tree(RSTORE_TMP)
		gf.free()
		return
	var retried_delete: Dictionary = retry_model.delete_free_agent(NHL_26_27,
		retry_agent, CRM.MODE_CURRENT, gf)
	if not retried_delete["ok"] or retry_model.is_dirty(NHL_26_27) \
			or (retry_data.files["KEY"] as PackedByteArray)[retry_agent.key] != 0xfe \
			or _crm_find_player(retry_model.team_players(NHL_26_27, 0),
				"Skater").number != 12:
		fail("delete retry: retry lost staged edits or deletion")
		_rs_wipe_tree(RSTORE_TMP)
		gf.free()
		return
	var cap_model := CRM.new(gf)
	var cap_data = cap_model.open_set(NHL_26_27, _ctr_fa_fixture(30),
		"Delete Cap")
	var cap_agent = _crm_find_player(cap_model.free_agents(NHL_26_27), "Young")
	if cap_data == null or cap_agent == null or cap_model.can_create_free_agent(NHL_26_27):
		fail("delete cap: fixture")
		_rs_wipe_tree(RSTORE_TMP)
		gf.free()
		return
	var cap_deleted: Dictionary = cap_model.delete_free_agent(NHL_26_27, cap_agent,
		CRM.MODE_CURRENT, gf)
	if not cap_deleted["ok"] or cap_model.free_agents(NHL_26_27).size() != 29 \
			or not cap_model.can_create_free_agent(NHL_26_27):
		fail("delete cap: capacity not released")
		_rs_wipe_tree(RSTORE_TMP)
		gf.free()
		return
	var create = cap_model.create_player(NHL_26_27, false)
	create.set_name("New", "Skater")
	create.set_number(99)
	var created: Dictionary = cap_model.create_free_agent(NHL_26_27, create,
		CRM.MODE_CURRENT, gf)
	var cap_key: PackedByteArray = cap_data.files["KEY"]
	if not created["ok"] or cap_key[int(created["key"])] != CRM.FREE_AGENT \
			or cap_key[cap_agent.key] != CRM.TOMBSTONE \
			or cap_model.free_agents(NHL_26_27).size() != 30:
		fail("delete cap: create reused tombstone")
		_rs_wipe_tree(RSTORE_TMP)
		gf.free()
		return
	_rs_wipe_tree(RSTORE_TMP)
	gf.free()
	if failures == before:
		print("delete free agent: exact KEY byte, offsets, guards, sidecars, stats, cap ok")

func _ctr_transfer_case(fixture: Dictionary, gf: Node) -> Dictionary:
	var model := CRM.new(gf)
	var data = model.open_set(NHL_26_27, fixture, "Transfer Case")
	return {"model": model, "data": data}

func _ctr_files_copy(data) -> Dictionary:
	var out := {}
	for f in CRM.FILE_NAMES:
		out[f] = (data.files[f] as PackedByteArray).duplicate()
	return out

func _ctr_assert_transfer_bytes(data, base: Dictionary, player,
		source_team: int, source_slot: int, destination_team: int,
		destination_slot: int, label: String) -> bool:
	var expected_teams: PackedByteArray = (base["TEAMS"] as PackedByteArray).duplicate()
	if source_team != CRM.NO_TEAM:
		expected_teams.encode_s32(source_team * CRM.TEAM_RECORD + 0x4c + source_slot * 4, -1)
		var table_base: int = source_team * CRM.TEAM_RECORD
		for table in [0xbc, 0xec]:
			for i in 0x30:
				var at: int = table_base + int(table) + i
				if expected_teams[at] == source_slot:
					expected_teams[at] = 0x64
	if destination_team != CRM.NO_TEAM:
		expected_teams.encode_s32(destination_team * CRM.TEAM_RECORD + 0x4c
			+ destination_slot * 4, player.key)
	var expected_key: PackedByteArray = (base["KEY"] as PackedByteArray).duplicate()
	expected_key[player.key] = destination_team if destination_team != CRM.NO_TEAM \
		else CRM.FREE_AGENT
	if (data.files["TEAMS"] as PackedByteArray) != expected_teams:
		fail(label + ": TEAMS bytes changed outside the transfer")
		return false
	if (data.files["KEY"] as PackedByteArray) != expected_key:
		fail(label + ": KEY bytes changed outside team +0")
		return false
	for f in ["ATT", "CAREER", "SEASON"]:
		if (data.files[f] as PackedByteArray) != (base[f] as PackedByteArray):
			fail(label + ": " + str(f) + " changed")
			return false
	return true

func _ctr_install_original() -> bool:
	for f in CRM.FILE_NAMES:
		for ext in ["ORG", "DB"]:
			var data := FileAccess.get_file_as_bytes(
				"res://assets/original_gamefiles/%s.%s" % [f, ext])
			if data.is_empty():
				return false
			if not _rs_write(RSTORE_GAME.path_join(str(f).to_lower() + "."
					+ str(ext).to_lower()), data):
				return false
	return true

func _ctr_shipped_sources(set_index: int) -> Dictionary:
	var out := {}
	if set_index == RosterSets.ORIGINAL:
		for f in CRM.FILE_NAMES:
			out[f] = FileAccess.get_file_as_bytes(
				"res://assets/original_gamefiles/%s.DB" % f)
	else:
		var sources := RosterSets.set_sources(set_index)
		for f in CRM.FILE_NAMES:
			out[f] = (sources[f] as PackedByteArray).duplicate()
	return out

func _cr_create_att(goalie: bool, changes: Dictionary) -> PackedByteArray:
	var out := PackedByteArray()
	out.resize(0x10 if goalie else 0x14)
	var defaults := CRM.GOALIE_DEFAULT_RATINGS if goalie else CRM.SKATER_DEFAULT_RATINGS
	var indexes := CRM.GOALIE_ATTRIBUTE_INDEX if goalie else CRM.SKATER_ATTRIBUTE_INDEX
	for i in indexes.size():
		out[int(indexes[i])] = int(defaults[i])
	for key in changes.keys():
		out[int(key)] = int(changes[key])
	return out

func _cr_zeroes(size: int) -> PackedByteArray:
	var out := PackedByteArray()
	out.resize(size)
	return out

func _cr_canary_case() -> Dictionary:
	var fixture := _cr_canary_fixture()
	var model := CRM.new()
	var data = model.open_set(NHL_26_27, fixture, "Canary Fixture")
	if data == null:
		return {}
	var players: Array = model.team_players(NHL_26_27, 0)
	if players.size() != 3:
		return {}
	return {"fixture": fixture, "model": model, "data": data,
		"skater": players[0], "second": players[1], "goalie": players[2]}

func _cr_canary_assert(case: Dictionary, expected_key: PackedByteArray,
		expected_att: PackedByteArray, label: String, changed_records: Array) -> bool:
	var data = case["data"]
	var fixture: Dictionary = case["fixture"]
	var key: PackedByteArray = data.files["KEY"]
	if key != expected_key:
		fail(label + ": KEY bytes changed outside the intended fields")
		return false
	if (data.files["ATT"] as PackedByteArray) != expected_att:
		fail(label + ": ATT bytes changed outside the intended fields")
		return false
	for file_name in ["TEAMS", "CAREER", "SEASON"]:
		if (data.files[file_name] as PackedByteArray) != (fixture[file_name] as PackedByteArray):
			fail(label + ": " + str(file_name) + " changed")
			return false
	var fixture_key: PackedByteArray = fixture["KEY"]
	for off in [0x00, 0x34, 0x68, 0x9c]:
		if changed_records.has(off):
			continue
		if key.slice(off, off + CRM.KEY_RECORD) \
				!= fixture_key.slice(off, off + CRM.KEY_RECORD):
			fail(label + ": adjacent KEY record %x changed" % off)
			return false
	for off in [0x00, 0x34, 0x68, 0x9c]:
		if key.decode_s32(off + 0x24) != fixture_key.decode_s32(off + 0x24):
			fail(label + ": ATT pointer %x changed" % off)
			return false
	return true

## Four KEY records with canaries in every unmapped byte and in the padding
## after each NUL; ATT records likewise keep unmapped bytes intact.
func _cr_canary_fixture() -> Dictionary:
	var teams := PackedByteArray()
	var team := _crm_team_record("CAN", "Canary", "Canary")
	team.encode_s32(0x4c, 0x00)
	team.encode_s32(0x50, 0x34)
	team.encode_s32(0xb0, 0x68)
	teams.append_array(team)
	var key := PackedByteArray()
	key.append_array(_cr_canary_key_record(0, 10, "C", "Aino", "Aho", 0xa1, 0x00))
	key.append_array(_cr_canary_key_record(0, 11, "L", "Eino", "Ek", 0xb2, 0x14))
	key.append_array(_cr_canary_key_record(0, 31, "G", "Goalie", "Canary", 0xc3, 0x28))
	key.append_array(_cr_canary_key_record(0xff, 7, "C", "Free", "Agent", 0xd4, 0x38))
	var att := PackedByteArray()
	att.resize(0x4c)
	_cr_fill(att, 0x00, 0x14, 0x11)
	_cr_fill(att, 0x14, 0x28, 0x22)
	_cr_fill(att, 0x28, 0x38, 0x33)
	_cr_fill(att, 0x38, 0x4c, 0x44)
	_cr_set_skater_ratings(att, 0x00, 0)
	_cr_set_skater_ratings(att, 0x14, 1)
	_cr_set_goalie_ratings(att, 0x28, 1)
	_cr_set_skater_ratings(att, 0x38, 0)
	var career := PackedByteArray()
	career.resize(0x28)
	career.fill(0x55)
	var season := PackedByteArray()
	season.resize(0x2f)
	season.fill(0x66)
	return {"TEAMS": teams, "KEY": key, "ATT": att, "CAREER": career, "SEASON": season}

func _cr_canary_key_record(team: int, number: int, position: String,
		first: String, last: String, canary: int, att_offset: int) -> PackedByteArray:
	var rec := PackedByteArray()
	rec.resize(CRM.KEY_RECORD)
	rec.fill(canary)
	rec[0] = team & 0xff
	rec[1] = number & 0xff
	rec[2] = position.unicode_at(0)
	_crm_write_string(rec, 3, 16, first)
	rec[3 + first.length()] = 0
	_crm_write_string(rec, 0x13, 16, last)
	rec[0x13 + last.length()] = 0
	rec.encode_s32(0x24, att_offset)
	return rec

func _cr_put_text(bytes: PackedByteArray, at: int, text: String) -> void:
	for i in 16:
		bytes[at + i] = 0
	for i in text.length():
		bytes[at + i] = text.unicode_at(i) & 0xff

func _cr_fill(bytes: PackedByteArray, from: int, to: int, value: int) -> void:
	for i in range(from, to):
		bytes[i] = value

func _cr_set_skater_ratings(att: PackedByteArray, at: int, hand: int) -> void:
	for index in CRM.SKATER_ATTRIBUTE_INDEX:
		var i := int(index)
		att[at + i] = hand if i == 0 else 7

func _cr_set_goalie_ratings(att: PackedByteArray, at: int, hand: int) -> void:
	for index in CRM.GOALIE_ATTRIBUTE_INDEX:
		var i := int(index)
		att[at + i] = hand if i == 0 else 9

func central_registry_mode_tests() -> void:
	var model := CRM.new()
	if not model.load_all(CRM.MODE_CURRENT) or not model.load_all(CRM.MODE_ORIGINAL):
		fail("central registry modes: sets did not load")
		return
	var counts := [28, 14, 17, 32, 7]
	for i in counts.size():
		var cur = model.get_set(i, CRM.MODE_CURRENT)
		var org = model.get_set(i, CRM.MODE_ORIGINAL)
		if cur == null or org == null or cur == org:
			fail("central registry modes: set %d objects" % i)
			return
		if cur.team_count != int(counts[i]) or org.team_count != int(counts[i]):
			fail("central registry modes: set %d counts" % i)
			return
		if cur.read_only() or not org.read_only():
			fail("central registry modes: set %d read-only flags" % i)
			return
	var GF = load("res://autoload/GameFiles.gd")
	var gf: Node = GF.new()
	gf.use_data = true
	var dir := OS.get_environment("NHL_GAME_DIR")
	if dir == "" or not DirAccess.dir_exists_absolute(dir):
		dir = GF.repository_game_dir()
	if dir != "":
		gf.set_game_dir(dir, false)
	if not gf.available():
		fail("central registry modes: no game files")
		gf.free()
		return
	var cur_src := CRM.sources_for(RosterSets.ORIGINAL, CRM.MODE_CURRENT)
	var org_src := CRM.sources_for(RosterSets.ORIGINAL, CRM.MODE_ORIGINAL)
	for f in CRM.FILE_NAMES:
		var live: PackedByteArray = gf.read_raw(str(f).to_lower() + ".db")
		var pristine: PackedByteArray = gf.read_original(str(f).to_lower() + ".org")
		if pristine.is_empty():
			pristine = live
		if (cur_src[f] as PackedByteArray) != live:
			fail("central registry modes: current source %s" % f)
			gf.free()
			return
		if (org_src[f] as PackedByteArray) != pristine:
			fail("central registry modes: original source %s" % f)
			gf.free()
			return
	gf.free()
	var left = model.new_column(0, 0, false, CRM.MODE_CURRENT)
	var right = model.new_column(0, 0, false, CRM.MODE_CURRENT)
	if not model.column_select_set(left, NHL_26_27):
		fail("central registry modes: column set")
		return
	if not model.column_select_database(left, CRM.MODE_ORIGINAL):
		fail("central registry modes: column database")
		return
	if left.mode != CRM.MODE_ORIGINAL or left.set_index != NHL_26_27 \
			or left.team_index != 0 or left.free_agents or left.selected_row != 0:
		fail("central registry modes: column mode state")
		return
	if model.team_count(NHL_26_27, CRM.MODE_ORIGINAL) != 32:
		fail("central registry modes: generated original count")
		return
	if not model.column_read_only(left) or model.column_read_only(right):
		fail("central registry modes: column read-only")
		return
	if right.mode != CRM.MODE_CURRENT or right.set_index != RosterSets.ORIGINAL:
		fail("central registry modes: other column changed")
		return
	if not model.column_select_database(left, CRM.MODE_CURRENT):
		fail("central registry modes: column database back")
		return
	print("central registry modes: Current/Original sources, sets, columns ok")

func _crm_abbrevs(data) -> Array:
	var out: Array = []
	if data == null:
		return out
	for i in data.team_count:
		out.append(data.team(i).abbrev)
	return out

func _crm_fixture_b() -> Dictionary:
	var teams := _crm_team_record("CCC", "Gamma", "Gamma")
	teams.encode_s32(0x4c, 0)
	var key := PackedByteArray()
	key.append_array(_crm_key_record(0, 1, "C", "Other", "Team"))
	key.append_array(_crm_key_record(0xff, 8, "C", "Bob", "Beta"))
	key.append_array(_crm_key_record(0xff, 9, "D", "Ann", "Alpha"))
	var att := PackedByteArray()
	att.resize(0x14)
	var career := PackedByteArray()
	career.resize(0x28)
	var season := PackedByteArray()
	season.resize(0x2f)
	return {"TEAMS": teams, "KEY": key, "ATT": att, "CAREER": career, "SEASON": season}
