extends SceneTree
## Headless test runner:
##   godot --headless --path . --script tests/run_tests.gd
## or tools/test.sh (finds Godot, accepts a suite or test name).
##
## The tests live in tests/suites/*.gd (one file per topic, all extending
## tests/TestSuite.gd). PLAN below lists every entry point in the order the
## suite has always run: several tests share static state (Session, user://
## files), so the order is part of the contract. Add a new test to its suite
## file and list it here.
##
## Environment:
##   TEST_ONLY=<name>   run one entry point (any suite method) or one whole suite
##                      (e.g. TEST_ONLY=DumpDropPassTests)
##   NHL95_TEST_PACKS=real   the roster packs of private/packs in place of the invented stand-ins
##   AI_STATE=...       run the Tier 2 AI golden comparison only (see GOLDEN_TESTING.md)
##
## Two tiers: Tier 1 is the routine suite. Tier 2 (the *_golden suites) asserts
## parity with the original HOCKEY.EXE using locally generated data under
## tests/golden/ and is skipped, never passed or failed, when that data is absent.

const SUITE_DIR := "res://tests/suites/"
## With NHL95_TEST_PACKS=real (private/test.sh) the tests play with the real roster packs, and these come too.
const PRIVATE_DIR := "res://private/tests/suites/"

## [suite, [entry, ...]] in run order; "await:" marks coroutine entries
const PLAN := [
	["SimCoreTests", ["_core_tests"]],
	["GoalieControlTests", [
		"manual_goalie_tests", "manual_goalie_side_tests", "manual_goalie_repeated_match_tests",
		"penalty_shot_goalie_tests"
	]],
	["SimCoreTests", ["presentation_skip_tests"]],
	["InjuryTests", [
		"injury_event_path_tests", "injury_animation_entry_tests", "injury_feedback_tests",
		"injury_mode_event_tests"
	]],
	["LineControlTests", ["lock_tests", "line_mode_tests"]],
	["DumpDropPassTests", ["dump_puck_tests", "drop_pass_tests", "drop_bc_tests"]],
	["GoalieControlTests", [
		"goalie_takeover_tests", "goalie_assist_tests", "goalie_movement_tuning_tests"
	]],
	["ShotPassReleaseTests", ["bc_release_tests", "bc_windup_speed_tests", "x_action_tests"]],
	["SimCoreTests", ["skaters_tests"]],
	["FrontMenuTests", [
		"menu_hub_tests", "_fm_modes", "_fm_settings", "_fm_periods", "_fm_columns",
		"_fm_teams", "_fm_controllers"
	]],
	["GameplaySettingsTests", [
		"_goalie_envelope", "_goalie_envelope_save", "_shot_power_mapping",
		"_shot_power_velocity", "_speed_mapping", "_speed_velocity", "_speed_max_velocity",
		"_speed_puck_carrier", "_pass_speed_mapping", "_pass_speed_velocity",
		"_pass_speed_not_shot", "_pass_speed_independent_of_speed"
	]],
	["FrontMenuTests", [
		"_fm_jerseys", "_fm_stances", "_fm_lock", "_fm_cursor", "_fm_skaters", "_fm_saved",
		"_fm_handlers", "_fm_ex_titles", "front_nav_tests"
	]],
	["LineEditorTests", ["front_lineedit_tests", "linepreset_tests"]],
	["RosterTests", ["evo_roster_tests"]],
	["CutLogoTests", ["cut_logo_tests"]],
	["RosterSetTests", [
		"set_lines_tests", "set_announcer_tests", "missing_set_tests", "default_lines_tests", "same_number_tests",
		"team_ratings_tests", "pack_tests", "pack_logo_tests", "registry_counts_tests", "classic_logo_tests", "summary_names_tests", "missing_pack_tests", "pack_version_tests"
	]],
	["PackFormatTests", [
		"sample_pack_tests", "pack_rules_tests", "pack_mistakes_tests", "pack_spreadsheet_tests", "pack_round_trip_tests",
		"pack_number_tests", "await:pack_newer_tests", "pack_online_tests", "guest_team_tests", "pack_old_club_tests",
		"pack_finished_tests", "pack_svg_tests", "pack_note_tests", "pack_edits_tests", "await:pack_offered_tests"
	]],
	["PackShareTests", ["await:pack_share_tests"]],
	["CentralRegistryTests", [
		"central_registry_model_tests", "central_registry_edit_tests",
		"central_registry_edit_canary_tests", "central_registry_edit_retry_tests"
	]],
	["CentralRegistryUiTests", [
		"central_registry_editor_cancel_tests", "central_registry_editor_save_tests"
	]],
	["CentralRegistryTests", [
		"central_registry_ascii_tests", "central_registry_create_tests",
		"central_registry_create_all_sets_tests", "central_registry_create_retry_tests"
	]],
	["CentralRegistryUiTests", ["central_registry_create_ui_tests"]],
	["CentralRegistryTests", ["central_registry_transfer_tests"]],
	["CentralRegistryUiTests", ["central_registry_transfer_ui_tests"]],
	["CentralRegistryTests", [
		"central_registry_transfer_all_sets_tests", "central_registry_delete_tests"
	]],
	["CentralRegistryUiTests", ["central_registry_delete_ui_tests"]],
	["CentralRegistryTests", ["central_registry_mode_tests"]],
	["RosterTests", ["roster_source_tests", "generated_overlay_tests", "roster_persistence_tests"]],
	["CentralRegistryUiTests", ["central_registry_screen_tests"]],
	["InGameMenuTests", [
		"camera_tests", "ingame_menu_tests", "await:summary_nav_tests", "await:menu_sheet_tests",
		"postgame_menu_tests", "ingame_edit_tests",
		"cursor_name_tests", "cursor_label_tests"
	]],
	["ViewTests", [
		"await:click_tests", "await:covered_tests", "await:left_alone_tests", "online_key_tests",
		"await:catch_up_tests", "drawn_scene_tests"
	]],
	["ControllerTests", ["front_input_tests", "front_bindings_tests"]],
	["FrontScreenTests", ["front_bg_tests", "await:photobg_tests"]],
	["ControllerTests", [
		"front_type_tests", "front_profiles_tests", "controls_reset_tests", "front_setup_tests",
		"front_wiremap_tests"
	]],
	["FrontScreenTests", ["front_menumaster_tests", "front_syncpaint_tests"]],
	["ControllerTests", ["front_controller_owner_tests", "front_menu_split_tests", "await:front_pad_menu_tests",
		"pad_player_tests", "pad_restart_tests"]],
	["LockerRoomTests", ["await:locker_room_tests"]],
	["FrontScreenTests", ["front_gallery_tests", "online_room_tests", "friend_page_tests", "code_room_tests", "online_change_tests", "await:saved_game_delete_tests"]],
	["LeagueSetupTests", [
		"_nl_backdrop"
	]],
	["LeagueScheduleTests", ["_nl_schedule"]],
	["LeaguePersistenceTests", ["_nl_sources", "_nl_session_safety"]],
	["LeagueScheduleTests", ["_nl_sched_for_set"]],
	["LeaguePersistenceTests", ["_nl_assemble_roundtrip"]],
	["LeagueSetupTests", [
		"_nl_setup_settings", "_nl_setup_users", "_nl_setup_run", "_nl_submenu",
		"_nl_setup_backdrops", "await:_nl_setup_page", "await:_nl_league_pages"
	]],
	["LeaguePersistenceTests", ["_nl_db_choice", "_nl_db_wiring", "_nl_db_isolation"]],
	["LeagueScheduleTests", [
		"_nl_sched_model", "_nl_sched_assign", "_nl_sched_gen", "_nl_sched_cross"
	]],
	["LeaguePersistenceTests", [
		"_nl_custom_persist", "_nl_setup_snapshot", "_nl_series_migrate", "_nl_postmatch",
		"_nl_postmatch_multi", "_nl_commit_result", "_nl_trailer_strip", "_nl_trailer_heal",
		"_nl_settings_trailer", "await:_nl_saved_backdrop"
	]],
	["LeagueScheduleTests", ["_nl_sched_limits"]],
	["BigLeagueTests", [
		"big_league_season_tests", "big_league_size_tests", "big_league_mixed_tests", "big_league_setup_tests",
		"big_league_match_tests", "big_league_pages_tests"
	]],
	["LeagueHubTests", [
		"_nl_hub_route", "_nl_hub_fixtures", "_nl_hub_simulate", "_nl_playoffs",
		"_nl_hub_standings", "_nl_standings_both_sides", "_nl_player_leaders", "_nl_team_pages",
		"_nl_game_summaries"
	]],
	["LeagueScheduleTests", ["_nl_sim_clock", "_nl_fixture_identity"]],
	["LeagueHubTests", [
		"_nl_extended_totals", "_nl_league_leaders_table", "_nl_standings_sort_nav",
		"_nl_leader_plusminus_views"
	]],
	["LeaguePersistenceTests", ["_nl_snapshot_compat"]],
	["GameplaySettingsTests", [
		"_nl_hub_settings", "_nl_goalie_envelope", "_nl_shot_power", "_nl_speed",
		"_nl_playoff_setting"
	]],
	["LeagueHubTests", ["_nl_hub_pages", "_nl_hub_canvas", "_nl_hub_season_note"]],
	["GameplaySettingsTests", [
		"_nl_lines_settings", "_nl_gameplay_settings", "_nl_over_glass", "_nl_goalie_rebounds"
	]],
	["GoalieReboundTests", [
		"_goalie_rebounds_traffic", "_goalie_rebounds_accuracy", "_goalie_rebounds_menu_cycle",
		"_goalie_rebounds_menu_visibility", "_goalie_skill_rebound_math",
		"_goalie_skill_rebound_cache", "_goalie_skill_rebound_menu", "_goalie_rebounds_random",
		"_goalie_rebounds_no_corral_protection", "_goalie_rebounds_v2",
		"_goalie_rebounds_speed_bands", "_goalie_rebounds_speed_cap_half",
		"_goalie_rebounds_rinkward_ceiling", "_goalie_rebounds_rinkward", "_dir_rate"
	]],
	["LeagueHubTests", ["_nl_edit_ingame", "_nl_edit_routing"]],
	["InjuryTests", ["_nl_injury_proneness", "_injury_distribution", "_nl_injury_lifecycle"]],
	["LeagueHubTests", ["_nl_point_streaks", "_nl_preview_rows", "_nl_ps_stat_column"]],
	["LeagueScheduleTests", ["_nl_sched_interleave", "_nl_schedule_truth"]],
	["LeagueSetupTests", ["_nl_new_league_entry"]],
	["InjuryTests", ["_nl_injury_assessment", "_nl_injury_log_preview"]],
	["LeagueHubTests", ["_nl_gp_column", "_nl_goalie_selection", "_nl_gp_participation"]],
	["InjuryTests", [
		"_nl_ai_injury_recovery", "_nl_recovery_audit", "_nl_hub_injury_lines",
		"_nl_ai_injury_generation", "_nl_injury_severity_odds",
		"injury_period_return_tests"
	]],
	["SettingCombinationTests", [
		"hesitation_drop_tests", "two_user_tests", "old_save_tests", "box_strength_tests", "box_match_tests",
		"highlight_injury_tests", "envelope_carrier_tests", "period_length_tests"
	]],
	["LeagueDataTests", [
		"safe_file_tests", "league_sources_tests", "league_open_tests", "simulated_goals_tests", "simulated_overtime_tests", "simulated_ratings_tests",
		"league_save_tests", "record_match_tests", "await:resume_exhibition_tests",
		"await:resume_league_tests", "plain_letter_tests"
	]],
	["PaletteTests", ["pack_palette_tests", "jersey_palette_tests", "jersey_text_tests"]],
	["AssetAudioTests", ["asset_tests", "opl2_tests"]],
	["FaceTests", ["face_tests", "mask_tests", "mask_tool_tests"]],
	["LooksTests", ["await:looks_tests"]],
	["SimCoreTests", ["layer_boundary_tests", "env_vars_documented"]],
	["GoldenTests", ["golden_tier_tests", "stats_pages_tests"]],
	["NetRelayTests", ["relay_tests"]],
	["NetTests", ["determinism_tests", "wire_tests", "direct_link_tests", "link_code_tests", "pick_tests", "settings_tests", "own_pick_tests", "guest_match_tests",
		"loopback_tests", "authority_tests", "pacing_tests", "catch_up_tests", "direct_match_tests", "rollback_tests", "rebound_tests", "no_pause_tests",
		"await:online_leave_tests", "snapshot_tests"]],
]

## The starts of the messages of failures that are known and cannot be put right yet: reported as
## KNOWN instead of FAIL, so that a new one stands out. tests/KNOWN_FAILURES.md says why each is
## here; remove an entry as soon as its test is fixed.
const KNOWN_FAILURES := []

var finished := false
var async_ok := false          # an async test body is running (frames may interleave)
var async_deadline := 0        # hang guard for async-phase script errors
var failures := 0
var skips := 0                 # Tier 2 suites skipped (prerequisites missing)
var tier2_ran := 0             # Tier 2 suites that actually executed their assertions
var known := 0                 # failures matching KNOWN_FAILURES (not counted in failures)
var _suites := {}
var _plan := PLAN
var _settings := {}             # MatchSettings as the run found them

## Autoloads are added to the tree after _init(), so the tests run from _initialize().
func _initialize() -> void:
	await _run_all()

## with the path of a suite that does not exist when there is none
func _suite_file(name: String) -> String:
	var own := PRIVATE_DIR + name + ".gd"
	return own if _plan != PLAN and FileAccess.file_exists(own) else SUITE_DIR + name + ".gd"

func _choose_packs() -> void:
	if OS.get_environment("NHL95_TEST_PACKS") != "real":
		preload("res://tests/StandIns.gd").install()
		return
	RosterPacks.places = ["res://private/packs/"]
	RosterPacks.refresh()
	_plan = PLAN + load("res://private/tests/plan.gd").PLAN

func _suite(name: String):
	if not _suites.has(name):
		var s = load(_suite_file(name)).new()
		s.runner = self
		_suites[name] = s
	return _suites[name]

## run the suite, then finish (async bodies are awaited through the chain)
func _run_all() -> void:
	_choose_packs()
	var saved := _saved_games()
	var only := OS.get_environment("TEST_ONLY")
	if only != "":
		await _run_only(only)
	elif OS.get_environment("AI_STATE") != "":
		_suite("GoldenTests").ai_golden()
	else:
		for step in _plan:
			await _run_entries(step[0], step[1])
	var left := _saved_games().filter(func(path: String) -> bool: return path not in saved)
	if not left.is_empty():
		fail("tests left saved games behind: %s" % ", ".join(left))
	finished = true
	# failures = genuine Tier 1 + executed Tier 2 assertion mismatches (drives the
	# exit status). tier2_ran / skips report the optional golden-regression tier:
	# a skip means prerequisites were missing, is counted separately, and never
	# becomes a pass or a failure.
	print("tests finished, failures: %d, known failures: %d, tier2 executed: %d, tier2 skipped: %d" % [failures, known, tier2_ran, skips])
	quit(1 if failures else 0)

## the leagues and saved matches in user://
func _saved_games() -> Array:
	var out := []
	for dir in [League.root(), SaveGame.saves_dir()]:
		if DirAccess.dir_exists_absolute(dir):
			for name in DirAccess.get_directories_at(dir) + DirAccess.get_files_at(dir):
				out.append(dir.path_join(name))
	return out

func _run_entries(suite_name: String, entries: Array) -> void:
	var suite = _suite(suite_name)
	for e in entries:
		var entry := str(e)
		_fresh_state()
		if entry.begins_with("await:"):
			await suite.call(entry.substr(6))
		else:
			suite.call(entry)

## Every entry starts alike, whatever ran before it: the match settings of a first start and the
## same random numbers (the dangerous rebounds use the engine's own generator, see PuckLogic.rng)
func _fresh_state() -> void:
	if _settings.is_empty():
		_settings = MatchSettings.snapshot()
	MatchSettings.restore(_settings)
	seed(1995)

## TEST_ONLY: a suite name runs that suite's entries (in PLAN order); any other
## name is looked up as a method of the suites
func _run_only(name: String) -> void:
	if FileAccess.file_exists(_suite_file(name)):
		for step in _plan:
			if step[0] == name:
				await _run_entries(step[0], step[1])
		return
	for f in DirAccess.get_files_at(SUITE_DIR) + (DirAccess.get_files_at(PRIVATE_DIR) if _plan != PLAN else PackedStringArray()):
		if f.ends_with(".gd"):
			var suite = _suite(f.get_basename())
			if suite.has_method(name):
				_fresh_state()
				await suite.call(name)
				return
	fail("TEST_ONLY: no suite or test named %s" % name)

## Safety net: a script error inside a test would otherwise leave the process running.
## (Async bodies set async_ok first, so interleaved frames don't trip it; a hang
## guard covers script errors inside the async phase itself.)
## NOTE: must return false (continue the loop); true would quit on the first
## interleaved frame now that async bodies yield to it.
func _process(_delta: float) -> bool:
	if not finished and (not async_ok or Time.get_ticks_msec() > async_deadline):
		print("tests aborted by a script error")
		quit(3)
	return false

func fail(msg: String) -> void:
	for k in KNOWN_FAILURES:
		if msg.begins_with(k):
			print("KNOWN ", msg)
			known += 1
			return
	print("FAIL ", msg)
	failures += 1
