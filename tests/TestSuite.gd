extends RefCounted
## Base class of every test suite in tests/suites/. It holds the helpers and
## fixtures that more than one suite uses, and forwards the runner's state
## (failure counters, the scene tree) so suite code reads like the former
## single-file runner: `fail(...)`, `root`, `await process_frame`.
##
## Add a helper here only when two or more suites need it; otherwise keep it in
## the suite that uses it.

## the SceneTree runner (tests/run_tests.gd); set before any test runs
var runner

func fail(msg: String) -> void:
	runner.fail(msg)

var failures: int:
	get: return runner.failures
	set(v): runner.failures = v
var skips: int:
	get: return runner.skips
	set(v): runner.skips = v
var tier2_ran: int:
	get: return runner.tier2_ran
	set(v): runner.tier2_ran = v
var async_ok: bool:
	get: return runner.async_ok
	set(v): runner.async_ok = v
var async_deadline: int:
	get: return runner.async_deadline
	set(v): runner.async_deadline = v
var root: Window:
	get: return runner.root
var process_frame: Signal:
	get: return runner.process_frame

func quit(code: int = 0) -> void:
	runner.quit(code)

## The numbers of the four roster packs that saved games already use (RosterSets.RESERVED). The tests play
## with invented stand-ins of the same sizes (tests/StandIns.gd), or with the real ones (private/test.sh).
const SM_LIIGA := 1
const SM_LIIGA_2627 := 2
const NHL_26_27 := 3
const INTERNATIONAL_2627 := 4
const LEAGUE_SM_LIIGA := 5
const LEAGUE_SM_LIIGA_2627 := 6
const LEAGUE_NHL2627 := 7
const LEAGUE_INTL2627 := 8

const CRM := preload("res://frontend/CentralRegistryModel.gd")

const CRS := preload("res://frontend/CentralRegistryScreen.gd")

const FM := preload("res://frontend/FrontMenu.gd")

const RSTORE := preload("res://rosters/RosterStore.gd")

const RSTORE_TMP := "user://roster_source_test"

const RSTORE_GAME := RSTORE_TMP + "/game"

const RSTORE_DATA := RSTORE_TMP + "/data"

const GOLDEN_DIR := "res://tests/golden"

## Records a skipped Tier 2 suite. `missing` names the absent dataset(s) so the
## user knows exactly what to generate or provide locally.
func skip_tier2(suite: String, missing: String) -> void:
	skips += 1
	print("SKIP [tier2] %s: missing golden data (%s)." % [suite, missing])
	print("  Tier 2 is optional and skipped, not passed and not failed. To enable it, generate the emulator-derived tests/golden/ data locally from your own original NHL 95 install -- see tests/GOLDEN_TESTING.md.")

## Returns a comma-separated list of the required golden dataset(s) that are
## absent under tests/golden/, or "" when every one of them is present. The
## logical name "ai" means "any ai_*.json[.gz] file".
static func missing_golden(names: Array) -> String:
	var absent := PackedStringArray()
	for n in names:
		var name := str(n)
		var have := false
		if name == "ai":
			for f in DirAccess.get_files_at(GOLDEN_DIR):
				if f.begins_with("ai_") and (f.ends_with(".json") or f.ends_with(".json.gz")):
					have = true
					break
		else:
			have = FileAccess.file_exists("%s/%s.json.gz" % [GOLDEN_DIR, name]) \
				or FileAccess.file_exists("%s/%s.json" % [GOLDEN_DIR, name])
		if not have:
			absent.append(name)
	return ", ".join(absent)

## minimal holder for pure InGameMenu helpers that read `m.sim`
class _MatchHolder:
	var sim: Sim

## the databases the golden worlds take the players' names and the team records from
## (golden.py ai_world: "db_team"), and their teams as loaded
static var names_db: Database = null

static var names_teams := {}

## steps the simulation until the puck is dropped (play on) or the limit is reached
func run_until_play(sim: Sim, limit: int) -> int:
	for i in limit:
		sim.step(8, 8, 0, 0)
		if not sim.play_stopped:
			return i
	return -1

## Manual goalie (Sim.opt_manual_goalie, NHL94 style): B is control bit 0x10 (pass/switch),
## C is 0x20 (shoot/check), A is 0x40 (hook). Short B press/release switches, holding B for
## Sim.MANUAL_GOALIE_HOLD steps takes the goalie; C saves and A dives for the manual goalie.
## ride out any penalty-shot flow, then hold B until user 1 has goalie gs again
## (penalty shots legitimately move control to the shooter or nobody)
func _goalie_ready(sim: Sim, gs: int) -> bool:
	for i in 4000:
		if sim.penalty_shot_phase != 0 or sim.penalty_shot:
			sim.step(8, 8, 0, 0)
			continue
		if sim.user1_slot == gs:
			return true
		if sim.play_stopped or sim.puck_carrier == sim.user1_slot:
			sim.step(8, 8, 0, 0)
			continue
		sim.step(0x18, 8, 0, 0)
	return sim.user1_slot == gs

## shared live sim: home human (user 1), manual goalie off
func _lock_live() -> Sim:
	var sim := Sim.new()
	sim.opt_manual_goalie = [false, false]
	run_until_play(sim, 1200)
	return sim

## a free (skating, not carrying, live play) moment for user 1
func _lock_free_moment(sim: Sim, limit: int) -> bool:
	for i in limit:
		var u := sim.user1_slot
		if not sim.play_stopped and sim.penalty_shot_phase == 0 and not sim.penalty_shot \
				and u >= 0 and u < 12 and sim.puck_carrier != u:
			var e: Entity = sim.entities[u]
			if (e.flags & Entity.F_BUSY) == 0 and e.line_slot > 0:
				return true
		sim.step(8, 8, 0, 0)
	return false

## fresh live sim for the dump tests (manual goalie on: goalie paths share the A machine)
func _dump_sim(manual: bool = true) -> Sim:
	var sim := Sim.new()
	sim.opt_manual_goalie = [manual, manual]
	run_until_play(sim, 1200)
	return sim

## hold A for n steps (P1 control bytes, Genesis-logical A = 0x40)
func _dump_hold(sim: Sim, n: int) -> void:
	for i in n:
		sim.step(0x48, 8, 0, 0)

func _dump_release(sim: Sim, n: int = 1) -> void:
	for i in n:
		sim.step(8, 8, 0, 0)

## park every skater except `keep` in the far corner, spaced out; zero their motion
func _dump_park(sim: Sim, keep: int, px: int, py: int) -> void:
	var k := 0
	for i in 12:
		if i == keep:
			continue
		var p := sim.entities[i]
		p.set_pos(px + (k % 4) * 9, py + (k / 4) * 9)
		p.vx = 0
		p.vy = 0
		k += 1

## close any open line prompt and clear in-flight pass/shot state (test setup hygiene)
func _dump_calm(sim: Sim, u: Entity) -> void:
	var t := 1 if u.flags & Entity.F_PLAYER2 else 0
	sim.teams[t].line_change_ui = false
	sim.teams[t].flags &= ~Team.FL_LINE_CHANGE_UI
	u.flags2 &= ~Entity.F2_LINE_CHANGE
	sim.action_pass = false
	sim.action_shot = false
	sim.a_hold[t] = 0
	sim.a_slot[t] = -1

## user 1's current skater carries at (x, y) facing `face`, settled, live play on
func _dump_give(sim: Sim, x: int, y: int, face: int) -> Entity:
	for i in 600:
		if not sim.play_stopped and sim.puck_carrier != sim.user1_slot:
			var u0 := sim.entities[sim.user1_slot]
			if u0.line_slot > 0 and (u0.flags & Entity.F_BUSY) == 0 \
					and (u0.flags2 & Entity.F2_LINE_CHANGE) == 0:
				break
		sim.step(8, 8, 0, 0)
	var u := sim.entities[sim.user1_slot]
	if u.line_slot <= 0:
		fail("dump setup (user holds a goalie)")
		return u
	_dump_park(sim, u.slot, -150, -244)
	u.set_pos(x, y)
	u.vx = 0
	u.vy = 0
	u.facing = face
	u.flags &= ~Entity.F_BUSY
	_dump_calm(sim, u)
	sim.puck.set_pos(x, y)
	sim.puck.vx = 0
	sim.puck.vy = 0
	sim.puck.vz = 0
	sim.puck_carrier = u.slot
	sim.pass_target = -1
	return u

## the home goalie, taken with long B, carries at (x, y) facing `face`
func _dump_goalie_give(sim: Sim, x: int, y: int, face: int) -> Entity:
	if not _goalie_ready(sim, sim.teams[0].goalie_slot):
		fail("dump goalie setup (no goalie)")
		return sim.entities[sim.user1_slot]
	var gs := sim.teams[0].goalie_slot
	var ok := false
	for i in 1200:
		if sim.play_stopped or sim.puck_carrier == sim.user1_slot:
			sim.step(8, 8, 0, 0)
			continue
		sim.step(0x18, 8, 0, 0)
		gs = sim.teams[0].goalie_slot
		if sim.user1_slot == gs:
			ok = true
			break
	if not ok:
		fail("dump goalie setup (takeover failed)")
		return sim.entities[sim.user1_slot]
	var g := sim.entities[gs]
	for i in 30:
		sim.step(8, 8, 0, 0)
		if sim.play_stopped:
			break
	_dump_park(sim, gs, -150, -244)
	g.set_pos(x, y)
	g.vx = 0
	g.vy = 0
	g.facing = face
	g.flags &= ~Entity.F_BUSY
	_dump_calm(sim, g)
	sim.puck.set_pos(x, y)
	sim.puck.vx = 0
	sim.puck.vy = 0
	sim.puck.vz = 0
	sim.puck_carrier = gs
	sim.pass_target = -1
	return g

## the callback is defined as a function in the script file (see _menu_wiring)
func _menu_cb_defined(path: String, cb: String) -> bool:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return false
	var text := f.get_as_text()
	return text.contains("\nfunc " + cb + "(") or text.begins_with("func " + cb + "(")

## exhibition harness: two stub teams, all rows enabled
func _fn_ex_harness() -> FrontMenu:
	var fm := FrontMenu.new(null)
	fm.ex = {"teams": [[0, "A"], [1, "B"]],
		"home": {"controller": "CPU", "goalie": 0, "bc": 0, "team_pos": 0},
		"away": {"controller": "CPU", "goalie": 0, "bc": 0, "team_pos": 1}}
	fm.rebuild_columns()
	return fm

const PROFILES_TMP := "user://keys_test_tmp.cfg"

## snapshot all player + menu actions (test isolation: activation tests rewrite them)
func _save_actions() -> Dictionary:
	var out := {}
	for a in ["up", "down", "left", "right", "a", "b", "c", "x", "alt_esc"]:
		for p in ["p1_", "p2_"]:
			out[p + a] = InputMap.action_get_events(p + a)
	for a in ["menu_a", "menu_b", "menu_c", "menu_x", "menu_alt_esc"]:
		out[a] = InputMap.action_get_events(a)
	return out

func _restore_actions(saved: Dictionary) -> void:
	for a in saved:
		if InputMap.has_action(a):
			InputMap.action_erase_events(a)
			for e in saved[a]:
				InputMap.action_add_event(a, e)

static func _key_event(code: Key) -> InputEventKey:
	var e := InputEventKey.new()
	e.keycode = code
	e.pressed = true
	return e

## counts repaints without a tree (MenuView override)
class SyncCounterView extends MenuView:
	var syncs := 0
	func sync(fm: FrontMenu) -> void:
		syncs += 1

## a real Sim played to completion for one fixture (shared by commit tests)
func _nl_finished_sim(l: League, db: Database, idx: int) -> Sim:
	var rec := l.game(idx)
	var sim := Sim.new()
	sim.user1_team = 0
	sim.user2_team = 0
	sim.set_period_length(MatchSettings.PERIOD_SECONDS[MatchSettings.period_index(l.option_flags)])
	sim.set_teams(db.load_team(rec[2]), db.load_team(rec[3]))
	sim.assign_users()
	var steps := 0
	while not sim.finished and steps < 60000:
		sim.step(8, 8, 0, 0)
		sim.intermission_pending = false
		steps += 1
	if not sim.finished:
		return null
	return sim

func _goalie_predicted_x(sim: Sim, goalie: Entity) -> int:
	PuckLogic.predict_goal_line(sim)
	var pi := 0 if goalie.own_goal_y() > 0 else 1
	return Sim._s16(sim.goal_prediction[pi][0])

func _goalie_rebound_goalward(sim: Sim, goalie: Entity) -> bool:
	return absi(_goalie_predicted_x(sim, goalie)) <= 0x18

## fake roster team: skaters C/L/R/D, two goalies, one scratch, distinct ratings
func _le_fake_info() -> Database.TeamInfo:
	var t := Database.TeamInfo.new()
	var mk := func(pos: String, num: int, first: String, last: String, att: Array, goalie: bool, r: int) -> Database.Player:
		var p := Database.Player.new()
		p.position = pos
		p.number = num
		p.first = first
		p.last = last
		p.goalie = goalie
		p.roster_idx = r
		p.ratings = PackedByteArray(att)
		return p
	# att bytes: 0 hand, 1 speed, 2 agility, 3 weight, 4 shot, 5 checking,
	# 6 stick, 7 accuracy, 9 passing, 10 off.aw, 11 def.aw, 12 aggr, 13 endur,
	# 14 bias, 19 faceoffs
	var base := [0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 0, 0, 0, 0, 15]
	for i in 25:
		t.skaters.append(null)
	t.skaters[0] = mk.call("C", 10, "Al", "Alpha", base, false, 0)
	t.skaters[1] = mk.call("L", 11, "Bo", "Beta", base, false, 1)
	t.skaters[2] = mk.call("R", 12, "Cy", "Gamma", base, false, 2)
	t.skaters[3] = mk.call("D", 13, "Di", "Delta", base, false, 3)
	t.skaters[4] = mk.call("D", 14, "Ed", "Epsilon", base, false, 4)
	t.skaters[5] = mk.call("C", 15, "Fi", "Phi", base, false, 5)
	t.skaters[6] = mk.call("R", 16, "Gi", "Rho", base, false, 6)
	for i in 3:
		t.goalies.append(null)
	t.goalies[0] = mk.call("G", 30, "Go", "One", [1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 0], true, 25)
	t.goalies[1] = mk.call("G", 31, "Go", "Two", [1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 0], true, 26)
	return t

## working table: F1 [1,0,2], D1 [3,4], PP1 [0,1,2,3,4], G [25,26], scratch [6]
func _le_fake_lt() -> PackedByteArray:
	var lt := PackedByteArray()
	lt.resize(0x30)
	lt.fill(100)
	lt[0] = 1
	lt[1] = 0
	lt[2] = 2
	lt[3] = 5
	lt[12] = 3
	lt[13] = 4
	lt[18] = 0
	lt[19] = 1
	lt[20] = 2
	lt[21] = 3
	lt[22] = 4
	lt[36] = 25
	lt[37] = 26
	lt[0x28] = 6
	return lt

func _cam_cfg_path() -> String:
	return "user://settings.cfg"

func _cam_cfg_backup() -> Array:
	var p := _cam_cfg_path()
	return [FileAccess.file_exists(p), FileAccess.get_file_as_bytes(p) if FileAccess.file_exists(p) else PackedByteArray()]

func _cam_cfg_restore(b: Array) -> void:
	var p := _cam_cfg_path()
	if bool(b[0]):
		var f := FileAccess.open(p, FileAccess.WRITE)
		if f != null:
			f.store_buffer(b[1])
	else:
		var d := DirAccess.open("user://")
		if d != null and d.file_exists("settings.cfg"):
			d.remove("settings.cfg")

## Tests against the original game files (assets/original_gamefiles of the project or NHL_GAME_DIR)
## Build a GameFiles instance for the tests (the autoload is not a global identifier in
## --script mode). Returns the node whether or not original game files are present; callers
## gate on gf.available() themselves so game-file-dependent tests and Tier 2 stay decoupled.
func _make_gf() -> Node:
	var GF := load("res://autoload/GameFiles.gd")
	var gf: Node = GF.new()
	gf.use_data = false
	var dir := OS.get_environment("NHL_GAME_DIR")
	if dir == "" or not DirAccess.dir_exists_absolute(dir):
		dir = GF.repository_game_dir()
	if dir != "":
		gf.set_game_dir(dir, false)
	return gf

## the fixture skater line for one team's roster slot (the stored snapshot)
func _nl_fixture_skater(l: League, index: int, team: int, slot: int) -> Dictionary:
	var st := l.custom_fixture_stats(index)
	if st.is_empty():
		return {}
	var side := 0 if int(l.game(index)[2]) == team else 1
	var fill: Dictionary = st["home"] if side == 0 else st["away"]
	for e: Dictionary in fill.get("skaters", []):
		if int(e["slot"]) == slot:
			return e
	return {}

## ---------------------------------------------------------------------------------------------
## Generated roster sets: parser, mappings, generated databases, set wiring
## ---------------------------------------------------------------------------------------------

func _palette_rgb(rec: PackedByteArray, i: int) -> Array:
	return [rec[i * 3], rec[i * 3 + 1], rec[i * 3 + 2]]

func _ctr_transfer_fixture() -> Dictionary:
	var teams := PackedByteArray()
	var t0 := _crm_team_record("T00", "Alpha", "Alpha")
	t0.encode_s32(0x4c, 0x00)
	t0.encode_s32(0x50, 0x34)
	t0.encode_s32(0xb0, 0x68)
	for i in 0x30:
		t0[0xbc + i] = 0x64
		t0[0xec + i] = 0x64
	t0[0xbc + 0] = 0
	t0[0xbc + 1] = 1
	t0[0xbc + 2] = 2
	t0[0xbc + 3] = 25
	t0[0xbc + 4] = 1
	t0[0xbc + 0x28] = 0
	t0[0xbc + 0x2f] = 0
	t0[0xec + 0] = 1
	t0[0xec + 1] = 0
	t0[0xec + 2] = 25
	t0[0xec + 0x28] = 1
	t0[0xec + 0x2f] = 0
	teams.append_array(t0)
	var t1 := _crm_team_record("T01", "Beta", "Beta")
	t1.encode_s32(0x4c, 0x9c)
	t1.encode_s32(0x4c + 2 * 4, 0xd0)
	for i in 0x30:
		t1[0xbc + i] = 0x64
		t1[0xec + i] = 0x64
	t1[0xbc + 0] = 0
	t1[0xbc + 2] = 2
	t1[0xec + 0] = 2
	t1[0xec + 2] = 0
	teams.append_array(t1)
	var t2 := _crm_team_record("T02", "Full", "Full")
	for slot in 25:
		t2.encode_s32(0x4c + slot * 4, 0x10000 + slot * 4)
	for slot in 3:
		t2.encode_s32(0xb0 + slot * 4, 0x10000 + 0x100 + slot * 4)
	for i in 0x30:
		t2[0xec + i] = 0x64
	teams.append_array(t2)
	var t3 := _crm_team_record("T03", "Conflict", "Conflict")
	t3.encode_s32(0x4c, 0x104)
	t3.encode_s32(0x4c + 2 * 4, 0x138)
	t3.encode_s32(0x4c + 3 * 4, 0x16c)
	for i in 0x30:
		t3[0xec + i] = 0x64
	teams.append_array(t3)
	var t4 := _crm_team_record("T04", "Cross", "Cross")
	t4.encode_s32(0xb0, 0x1d4)
	for i in 0x30:
		t4[0xec + i] = 0x64
	teams.append_array(t4)
	for t in range(5, 32):
		teams.append_array(_crm_team_record("T%02d" % t, "Team %d" % t, "Team %d" % t))
	var key := PackedByteArray()
	key.append_array(_ctr_key(0, 10, "C", "Mikko", "Move", 0x00))
	key.append_array(_ctr_key(0, 11, "D", "Sami", "Stay", 0x14))
	key.append_array(_ctr_key(0, 31, "G", "Gus", "Goalie", 0x28))
	key.append_array(_ctr_key(1, 20, "D", "Dest", "One", 0x38))
	key.append_array(_ctr_key(1, 12, "C", "Dest", "Two", 0x4c))
	key.append_array(_ctr_key(3, 10, "C", "Con", "Conflict", 0x60))
	key.append_array(_ctr_key(3, 99, "L", "Dup", "Dup", 0x74))
	key.append_array(_ctr_key(3, 99, "R", "Dup", "Dup", 0x88))
	key.append_array(_ctr_key(0xff, 44, "L", "Free", "Agent", 0x9c))
	key.append_array(_ctr_key(4, 10, "G", "Cross", "Class", 0xa4))
	var att := PackedByteArray()
	att.resize(0xc0)
	att.fill(0x77)
	var career := PackedByteArray()
	career.resize(0x28)
	var season := PackedByteArray()
	season.resize(0x2f)
	return {"TEAMS": teams, "KEY": key, "ATT": att, "CAREER": career, "SEASON": season}

func _ctr_key(team: int, number: int, position: String, first: String,
		last: String, att_offset: int) -> PackedByteArray:
	var rec := _crm_key_record(team, number, position, first, last)
	rec.encode_s32(0x24, att_offset)
	return rec

func _ctr_fa_fixture(count: int) -> Dictionary:
	var fixture := _crm_fixture_a()
	var key: PackedByteArray = fixture["KEY"]
	for i in range(4, count):
		key.append_array(_ctr_key(0xff, (20 + i) % 100, "C", "Limit",
			"Agent%d" % i, 0))
	fixture["KEY"] = key
	var teams: PackedByteArray = fixture["TEAMS"]
	for t in range(int(teams.size() / CRM.TEAM_RECORD), 32):
		teams.append_array(_crm_team_record("T%02d" % t, "Team %d" % t, "Team %d" % t))
	fixture["TEAMS"] = teams
	return fixture

func _cr_create_empty_fixture(team_count: int) -> Dictionary:
	var fixture := _cr_edit_fixture(team_count)
	fixture["KEY"] = (fixture["KEY"] as PackedByteArray).slice(0, 0x9c)
	return fixture

func _rs_wipe_tree(path: String) -> void:
	var d := DirAccess.open(path)
	if d == null:
		return
	d.include_hidden = true
	for f in d.get_files():
		DirAccess.remove_absolute(path.path_join(f))
	for sub in d.get_directories():
		_rs_wipe_tree(path.path_join(sub))
	DirAccess.remove_absolute(path)

func _rs_write(path: String, data: PackedByteArray) -> bool:
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return false
	f.store_buffer(data)
	f.close()
	return true

func _rs_same(sources: Dictionary, file_name: String, expected: PackedByteArray) -> bool:
	return (sources.get(file_name, PackedByteArray()) as PackedByteArray) == expected

func _rp_original_installation() -> bool:
	for f in RSTORE.FILE_NAMES:
		var data := FileAccess.get_file_as_bytes(
			"res://assets/original_gamefiles/%s.ORG" % f)
		if data.is_empty():
			return false
		if not _rs_write(RSTORE_GAME.path_join(str(f).to_lower() + ".org"), data):
			return false
	return true

func _rp_leftovers(path: String) -> Array:
	var out: Array = []
	for entry in _rs_tree_paths(path):
		var name := str(entry).trim_suffix("/").get_file()
		if name.begins_with(".") and (name.contains(".staging-") \
				or name.contains(".backup-") or name.contains(".tmp-") \
				or name.contains(".bak-")):
			out.append(entry)
	return out

func _go_read_overlay(dir: String) -> Dictionary:
	var out := {}
	for f in RSTORE.FILE_NAMES:
		out[f] = FileAccess.get_file_as_bytes(dir.path_join(str(f).to_lower() + ".db"))
	return out

func _go_sources_equal(a: Dictionary, b: Dictionary) -> bool:
	for f in RSTORE.FILE_NAMES:
		if not _rs_same(a, f, b.get(f, PackedByteArray())):
			return false
	return true

func _go_select_set(reg, column: int, set_index: int) -> bool:
	reg.focus_selector(column, CRS.FOCUS_SET)
	reg.handle_key(MenuHub.ENTER)
	if reg.popup_kind != "set" or set_index < 0 or set_index >= reg.popup_values.size():
		return false
	reg.popup_index = set_index
	reg.handle_key(MenuHub.ENTER)
	return int(reg.columns[column].set_index) == set_index

func _go_select_database(reg, column: int, mode: int) -> bool:
	reg.focus_selector(column, CRS.FOCUS_DATABASE)
	reg.handle_key(MenuHub.ENTER)
	if reg.popup_kind != "database" or mode < 0 or mode >= reg.popup_values.size():
		return false
	reg.popup_index = mode
	reg.handle_key(MenuHub.ENTER)
	return int(reg.columns[column].mode) == mode

func _rs_tree_paths(path: String) -> Array:
	var out: Array = []
	var d := DirAccess.open(path)
	if d == null:
		return out
	d.include_hidden = true
	for f in d.get_files():
		out.append(path.path_join(f))
	for sub in d.get_directories():
		var p := path.path_join(sub)
		out.append(p + "/")
		out.append_array(_rs_tree_paths(p))
	out.sort()
	return out

func _crs_popup_index(reg, needle: String) -> int:
	for i in reg.popup_labels.size():
		if str(reg.popup_labels[i]).begins_with(needle):
			return i
	return -1

func _crm_find_player(players: Array, last: String) -> Database.Player:
	for p in players:
		if p != null and p.last == last:
			return p
	return null

func _crm_write_string(rec: PackedByteArray, pos: int, size: int, text: String) -> void:
	var data := text.to_ascii_buffer()
	for i in mini(data.size(), size - 1):
		rec[pos + i] = data[i]

func _crm_team_record(abbrev: String, city: String, name: String) -> PackedByteArray:
	var rec := PackedByteArray()
	rec.resize(CRM.TEAM_RECORD)
	_crm_write_string(rec, 0, 5, abbrev)
	_crm_write_string(rec, 5, 21, city)
	_crm_write_string(rec, 0x1a, 13, name)
	for i in 25:
		rec.encode_s32(0x4c + i * 4, -1)
	for i in 3:
		rec.encode_s32(0xb0 + i * 4, -1)
	for i in 0x30:
		rec[0xbc + i] = 0x64
	return rec

func _crm_key_record(team: int, number: int, position: String, first: String, last: String) -> PackedByteArray:
	var rec := PackedByteArray()
	rec.resize(CRM.KEY_RECORD)
	rec[0] = team & 0xff
	rec[1] = number & 0xff
	rec[2] = position.unicode_at(0)
	_crm_write_string(rec, 3, 16, first)
	_crm_write_string(rec, 0x13, 16, last)
	return rec

## A synthetic set for player editing: team 0 has two skaters and a goalie,
## plus one free agent; every other team is empty.  KEY pointers select
## distinct ATT.DB records so edits can be checked byte for byte.
func _cr_edit_fixture(team_count: int) -> Dictionary:
	var teams := PackedByteArray()
	for t in team_count:
		var rec := _crm_team_record("T%02d" % t, "Team %d" % t, "Team %d" % t)
		if t == 0:
			rec.encode_s32(0x4c, 0)
			rec.encode_s32(0x50, 0x34)
			rec.encode_s32(0xb0, 0x68)
		teams.append_array(rec)
	var key := PackedByteArray()
	var a := _crm_key_record(0, 10, "C", "First", "Skater")
	a.encode_s32(0x24, 0x00)
	key.append_array(a)
	var b := _crm_key_record(0, 11, "L", "Second", "Skater")
	b.encode_s32(0x24, 0x14)
	key.append_array(b)
	var g := _crm_key_record(0, 31, "G", "Goalie", "One")
	g.encode_s32(0x24, 0x28)
	key.append_array(g)
	var f := _crm_key_record(0xff, 7, "C", "Free", "Agent")
	f.encode_s32(0x24, 0x38)
	key.append_array(f)
	var att := PackedByteArray()
	att.resize(0x4c)
	att.fill(7)
	att[3] = 9
	att[14] = 5
	att[0x28] = 1
	att[0x30] = 8
	var career := PackedByteArray()
	career.resize(0x28)
	var season := PackedByteArray()
	season.resize(0x2f)
	return {"TEAMS": teams, "KEY": key, "ATT": att,
		"CAREER": career, "SEASON": season}

func _crm_fixture_a() -> Dictionary:
	var teams := PackedByteArray()
	var t0 := _crm_team_record("AAA", "Alpha", "Alpha")
	t0.encode_s32(0x4c, 0)
	t0.encode_s32(0xb0, 0x34)
	teams.append_array(t0)
	var t1 := _crm_team_record("BBB", "Beta", "Beta")
	t1.encode_s32(0x4c, 0x68)
	teams.append_array(t1)
	var key := PackedByteArray()
	key.append_array(_crm_key_record(0, 10, "C", "First", "Skater"))
	key.append_array(_crm_key_record(0, 31, "G", "Goalie", "One"))
	key.append_array(_crm_key_record(1, 20, "D", "Second", "Skater"))
	key.append_array(_crm_key_record(0xff, 7, "C", "Zed", "Young"))
	key.append_array(_crm_key_record(0xff, 11, "L", "Amy", "Adams"))
	key.append_array(_crm_key_record(0xff, 4, "D", "Dana", "Zulu"))
	key.append_array(_crm_key_record(0xff, 30, "G", "Gus", "Goalie"))
	var att := PackedByteArray()
	att.resize(0x14)
	var career := PackedByteArray()
	career.resize(0x28)
	var season := PackedByteArray()
	season.resize(0x2f)
	return {"TEAMS": teams, "KEY": key, "ATT": att, "CAREER": career, "SEASON": season}

## source tripwire tests read the league screens as text; since the hub pages
## moved to frontend/LeagueHub.gd they read both files as one text
class _SourceText:
	var text := ""
	func get_as_text() -> String:
		return text

func _league_screens_source() -> _SourceText:
	var s := _SourceText.new()
	for p in ["res://frontend/LeagueScreens.gd", "res://frontend/LeagueHub.gd"]:
		s.text += FileAccess.get_file_as_string(p) + "\n"
	return s

## FrontEnd as text: the in-game menus moved to frontend/InGameScreens.gd
func _frontend_source() -> _SourceText:
	var s := _SourceText.new()
	for p in ["res://frontend/FrontEnd.gd", "res://frontend/InGameScreens.gd"]:
		s.text += FileAccess.get_file_as_string(p) + "\n"
	return s
