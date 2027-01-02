class_name OnlineMatch
extends RefCounted
## The steps of an online match, the same on the authority and on every player's machine
## (docs/ONLINE.md): a sealed row per seat goes in, the match takes one step. Everything a
## match step depends on must be here or in the rows: the commands of the keyboard (line
## changes, pulling the goalie) ride in the row's high byte, and the announcer's busy time comes
## from the clip lengths (SpeechClock), not from the sound device.
## Also the match's setup: config() lists every setting explicitly, so a machine's own
## defaults and environment never reach an online match.

const CMD_NONE := 0
const CMD_LINE := 1              # 1..4: line 1..4 (F1-F4)
const CMD_PULL_GOALIE := 5

var sim: Sim
var speech: SpeechClock
var steps := 0
var rng := RandomNumberGenerator.new()   # the dangerous rebounds' (PuckLogic.rng while this match steps)
static var DUMP := OS.get_environment("NHL_ONLINE_DUMP") == "1"
var _prev := PackedInt32Array([0, 0])
var _rng_start := 0

func _init(s: Sim, clip_ticks: Callable) -> void:
	sim = s
	speech = SpeechClock.new(clip_ticks)
	rng.seed = 0x4e4839350001
	_rng_start = rng.state

## what the simulation itself plays with, for the logs of a test (the same on every machine)
func settings_report() -> String:
	return "played with envelope %d/%d, rebounds %d %s (%s), cursor %s, lock %s of %s, lines %s" % [
		sim.goalie_envelope_lateral, sim.goalie_envelope_depth, MatchSettings.goalie_rebounds, str(rebound_pcts()),
		"dangerous ones happened" if rng.state != _rng_start else "no dangerous one", str(sim.opt_cursor),
		str(sim.opt_pos_lock), str(sim.opt_lock_player),
		str(sim.teams.map(func(t): return t.info.line_table.hex_encode().sha256_text().left(8) if t.info != null else "-"))]

## after the match: the offline game's own randomness again
func finish() -> void:
	PuckLogic.rng = null

## a seat's row: its control byte (Controls) and a command
static func row(control: int, command: int = CMD_NONE) -> int:
	return (control & 0xff) | ((command & 0xff) << 8)

## the team a seat plays (0 home, 1 away), or -1
func team_of(seat: int) -> int:
	return (sim.user1_team if seat == 0 else sim.user2_team) - 1

## one step on the sealed rows of the two seats
func step(rows: Array) -> void:
	var c := PackedInt32Array([8, 8])
	var p := PackedInt32Array([0, 0])
	for seat in 2:
		var r: int = rows[seat]
		_command(seat, (r >> 8) & 0xff)
		var control := r & 0xff
		var buttons := control & 0xF0
		p[seat] = buttons & ~_prev[seat]
		_prev[seat] = buttons
		c[seat] = control
	PuckLogic.rng = rng
	sim.step(c[0], c[1], p[0], p[1])
	sim.message_frame()
	speech.step(sim)
	steps += 1
	if DUMP and steps % 60 == 0 and (sim.finished or sim.stars_running or steps % 3600 == 0):
		# NHL_ONLINE_DUMP=1: every variable now and then (desync hunting: diff the two logs)
		for line in SimDigest.dump(sim):
			print("dump %d %s" % [steps, line])

func _command(seat: int, cmd: int) -> void:
	var team := team_of(seat)
	if cmd == CMD_NONE or team < 0:
		return
	if cmd >= CMD_LINE and cmd < CMD_LINE + 4:
		sim.line_hotkey[team] = cmd - CMD_LINE
		sim.line_hotkey_req[team] = 1
	elif cmd == CMD_PULL_GOALIE:
		Lines.toggle_pull_goalie(sim, team)

## setup ----------------------------------------------------------------------------------------

## the keys of a match setup (Main.config) that an online match fixes, with their defaults
const DEFAULTS := {
	"home": 0, "away": 1, "user1": 1, "user2": 2, "set_home": 0, "set_away": 0,
	"option_flags": 0x7bff, "period_length": 300, "anthem": true,
	"goalie_home": true, "goalie_away": true,
	"shot_hesitation_home": false, "shot_hesitation_away": false,
	"pass_hesitation_home": false, "pass_hesitation_away": false,
	"drop_pass_home": false, "drop_pass_away": false,
	"skaters_home": 5, "skaters_away": 5,
	"cursor_home": 1, "cursor_away": 1,
	"lock_home": 0, "lock_away": 0, "lock_player_home": 0, "lock_player_away": 0,
	"jersey_home": 0, "jersey_away": 1,
	"line_auto": false, "goalie_envelope": 0, "goalie_envelope_depth": 0,
	"shot_power": 0, "speed": 0, "pass_speed": 0, "over_glass_shots": 0, "goalie_rebounds": 0,
}

## the Original goalie rebound percentages (MatchSettings' initial values)
const DEFAULT_REBOUND_PCTS := [1, 10, 100, 100, 0, 0, 90, 0]

## the full setup of an online match from the room's choices (missing keys: the defaults, never
## this machine's settings); JSON numbers come back as ints. What belongs to one player (the
## cursor, the position lock, the lines) is not read here: it comes with the picks (from_launch).
static func config(choice: Dictionary) -> Dictionary:
	var out := {}
	for k in DEFAULTS:
		var v = choice.get(k, DEFAULTS[k])
		if k in ["set_home", "set_away"]:
			v = _room_set(choice, k.trim_prefix("set_"))
		if k in PERSONAL or not (v is int or v is float or v is bool) \
				or not absf(float(v)) < 2147483648.0:      # (NAN too)
			v = DEFAULTS[k]                 # it came over the network: anything may be in it
		if DEFAULTS[k] is bool:
			v = bool(v)
		elif DEFAULTS[k] is int:
			v = int(v)
		out[k] = v
	out["period_length"] = clampi(out["period_length"], 1, 1200)
	out["goalie_rebounds"] = MatchSettings.goalie_rebounds_for(out["goalie_rebounds"])
	out["rebound_pcts"] = _valid_pcts(choice.get("rebound_pcts"))
	out["lines"] = {}
	out["scratches"] = {}
	out["online"] = true
	var packs = choice.get("packs")
	if packs is Dictionary:
		out["packs"] = {"home": packs.get("home"), "away": packs.get("away")}
	return out

## the rebound percentages as the menus could have set them (in rebound_pcts' order), the Original
## ones for anything that is not eight numbers
static func _valid_pcts(p) -> Array:
	if not p is Array or p.size() != 8 \
			or not p.all(func(x): return (x is int or x is float) and absf(float(x)) < 2147483648.0):
		return DEFAULT_REBOUND_PCTS.duplicate()
	p = p.map(func(x): return int(x))
	var blue := MatchSettings.goalie_rebound_blue_for(p[0])
	var corner := MatchSettings.goalie_rebound_pct_for(p[6])
	return [blue, maxi(MatchSettings.goalie_rebound_pct_for(p[1]), blue),      # Goal Crease >= Blue Line
		MatchSettings.goalie_rebound_pct_for(p[2]), MatchSettings.goalie_rebound_pct_for(p[3]),
		MatchSettings.goalie_rebound_pct_for(p[4]), MatchSettings.goalie_skill_rebound_bonus_for(p[5]),
		corner, mini(MatchSettings.goalie_rebound_pct_for(p[7]), 100 - corner)]

## the setup of a room's match from the lobby's launch message (the same on the server and the
## players): the room's choices in match_caps.nhl95, the seats with a person from its slots (a
## seat without one is played by the computer), and each side's pick (side_pick), which replaces
## the creator's choice for that side. Returns {config, humans}.
## Two people may have the same team, also the same all star team: the team lists of the menus
## skip that pairing (FrontMenu.step_team), but the match itself treats it like any team
## against itself.
## missing: the sides whose team this machine does not have (missing_team): the match must not start.
static func from_launch(launch: Dictionary) -> Dictionary:
	var caps = launch.get("match_caps", {})
	var choice = caps.get("nhl95", {}) if caps is Dictionary else {}
	if not choice is Dictionary:
		choice = {}
	var cfg := config(choice)
	var humans := [false, false]
	var seats := [{}, {}]
	var slots = launch.get("slots", [])
	for seat in slots if slots is Array else []:
		if seat is Dictionary and str(seat.get("player_id", "")) != "":
			var k := _index(seat.get("slot"), 2)
			if k >= 0:
				humans[k] = true
				seats[k] = seat
	var dbs := {}
	var missing := range(2).filter(func(k): return missing_team(k, cfg, seats[k], dbs))
	for k in 2:
		var pick := side_pick(k, cfg, choice, seats[k], dbs)
		var side: String = SIDES[k]
		cfg["set_" + side] = pick["set"]
		cfg[side] = pick["team"]
		cfg["cursor_" + side] = pick.get("cursor", Sim.CURSOR_NAME)
		cfg["lock_" + side] = pick.get("lock", Sim.LOCK_FREE)
		cfg["lock_player_" + side] = pick.get("player", 0)
		cfg["jersey_" + side] = pick["jersey"]
		if pick.has("lines"):
			var lt: PackedByteArray = pick["lines"].hex_decode()
			cfg["lines"][k] = lt
			cfg["scratches"][k] = scratches_of(lt)
	cfg["user1"] = 1 if humans[0] else 0
	cfg["user2"] = 2 if humans[1] else 0
	return {"config": cfg, "humans": humans, "missing": missing}

const SIDES := ["home", "away"]        # of the seats 0 and 1
const PERSONAL := ["cursor_home", "cursor_away", "lock_home", "lock_away", "lock_player_home", "lock_player_away"]

## the picks -------------------------------------------------------------------------------------

## the pick a side of a room's match plays with: its person's (seat: its slot of the lobby's
## message, {} for the computer); else the creator's team for that side, for the away team with
## the creator's own values for it (choice.cpu, a pick) as long as that is still the team. Its
## jersey is always told: a person's own, the home one at home when none was chosen
static func side_pick(k: int, cfg: Dictionary, choice: Dictionary, seat: Dictionary, dbs: Dictionary) -> Dictionary:
	var side: String = SIDES[k]
	var plain := {"set": cfg["set_" + side], "team": cfg[side], "jersey": clampi(cfg["jersey_" + side], 0, 1)}
	if not seat.is_empty():
		var p := pick_of(seat, dbs)
		if not p.is_empty() and not p.has("jersey"):
			p["jersey"] = own_jersey(k)
		return plain if p.is_empty() else p
	if k == 1:
		var own = choice.get("cpu")
		if own is Dictionary and _as_said(own.get("set"), choice.get("set_away")):       # the room says which version, and its team
			own = own.duplicate()
			own.merge({"pack": _of_side(choice, "packs", "away"), "roster": _of_side(choice, "rosters", "away")}, true)
		var c := pick_from(own, dbs)
		if same_team(c, plain):
			c["jersey"] = plain["jersey"]
			return c
	return plain

## a side whose team (its person's pick, else the creator's choice) names a roster set, or a team of one,
## that this machine does not have: another version, or a set that is not installed here. Another
## team in its place would be another match than the other machines play
static func missing_team(k: int, cfg: Dictionary, seat: Dictionary, dbs: Dictionary) -> bool:
	var offer = seat.get("mod_offer")
	var p = offer.get("nhl95") if offer is Dictionary else null
	if p is Dictionary and _index(_set_of(p.get("set"), p.get("team"), p.get("pack"), p.get("roster")), 1 << 31) >= 0 and _index(p.get("team"), 1 << 31) >= 0:
		return pick_from(p, dbs).is_empty()
	var db := set_database(cfg["set_" + SIDES[k]], dbs)
	return db == null or cfg[SIDES[k]] < 0 or cfg[SIDES[k]] >= db.team_count() \
		or not _same_pack(cfg["set_" + SIDES[k]], cfg.get("packs", {}).get(SIDES[k]))

## The ID of the pack that a side needs and this machine does not have, "" when it has it or the ID is not known
static func missing_pack(k: int, choice: Dictionary, seat: Dictionary) -> String:
	var offer = seat.get("mod_offer")
	var p = offer.get("nhl95") if offer is Dictionary else null
	var id = p.get("set") if p is Dictionary else choice.get("set_" + SIDES[k])
	return id if id is String and RosterSets.from_wire(id) is int and RosterSets.from_wire(id) == RosterSets.MISSING else ""

## Two machines with other versions of a roster pack would play two different matches: what goes out over
## the network says which one it means (with_packs, pick_with_pack), and one that does not fit counts as
## a team that is not here. What does not say it is this machine's own.
static func _same_pack(set_index: int, digest) -> bool:
	return digest == null or (digest is String and digest == RosterPacks.digest(set_index))

## The roster set on this machine that somebody else's words mean: the set, the version of its pack and the
## team itself as text (GuestTeam), which makes a set of its own where this machine does not have just that team
static func _set_of(set_said, team, digest, roster) -> Variant:
	var here = RosterSets.from_wire(set_said)
	if (here is int or here is float) and here >= GuestTeam.FIRST:
		return RosterSets.MISSING          # a number of one computer's own
	var t := _index(team, RosterPacks.MOST_TEAMS)
	if not roster is String or not digest is String or t < 0:
		return here
	var s := _index(here, RosterSets.MISSING)
	if s >= 0 and RosterPacks.digest(s) == digest and GuestTeam.wrap(s, t) == roster:
		return s
	var guest := GuestTeam.take(roster, set_said, digest, t)
	return guest if guest >= 0 else here

## the same for a side of a room's choices
static func _room_set(choice: Dictionary, side: String) -> Variant:
	return _set_of(choice.get("set_" + side), choice.get(side), _of_side(choice, "packs", side), _of_side(choice, "rosters", side))

static func _of_side(choice: Dictionary, what: String, side: String) -> Variant:
	var both = choice.get(what)
	return both.get(side) if both is Dictionary else null

static func _as_said(a, b) -> bool:
	return (a is String) == (b is String) and a == b

## The lobby drops a pick over 2048 letters and choices over 4096 whole: a longer one goes without the team
const PICK_MAX := 2000
const CHOICE_MAX := 3900

## a pick for the network, with the version of its roster pack and the team itself
static func pick_with_pack(pick: Dictionary) -> Dictionary:
	var out := pick.duplicate()
	var digest := RosterPacks.digest(int(pick.get("set", RosterSets.ORIGINAL)))
	if digest != "":
		out["pack"] = digest
		out["set"] = RosterSets.to_wire(int(pick["set"]))
		var roster := GuestTeam.wrap(int(pick["set"]), int(pick.get("team", -1)))
		if roster != "":
			out["roster"] = roster
			if JSON.stringify({"nhl95": out}).length() > PICK_MAX:
				out.erase("roster")
	return out

## the choices of a room for the network, with the versions of the roster packs of its two teams and the teams
## themselves. What a room says already stays as it was said (put_team)
static func with_packs(choice: Dictionary) -> Dictionary:
	var out := choice.duplicate()
	var packs := {}
	var rosters := {}
	for side: String in SIDES:
		if _of_side(choice, "packs", side) != null:
			packs[side] = choice.packs[side]
			if _of_side(choice, "rosters", side) != null:
				rosters[side] = choice.rosters[side]
			continue
		var s = RosterSets.from_wire(choice.get("set_" + side))
		if choice.get("set_" + side) is String and s == RosterSets.MISSING:       # not here: as the other player said it
			continue
		var digest := RosterPacks.digest(int(s)) if s is int or s is float else ""
		if digest != "":
			packs[side] = digest
			out["set_" + side] = RosterSets.to_wire(int(s))
			var roster := GuestTeam.wrap(int(s), int(choice.get(side, -1)))
			if roster != "":
				rosters[side] = roster
	if out.get("cpu") is Dictionary and out.cpu.get("set") is int:
		out["cpu"] = out.cpu.merged({"set": RosterSets.to_wire(out.cpu.set)}, true)
	out.erase("packs")
	out.erase("rosters")
	if not packs.is_empty():
		out["packs"] = packs
	if not rosters.is_empty():
		out["rosters"] = rosters
		if JSON.stringify(out).length() > CHOICE_MAX:
			out.erase("rosters")
	return out

## another team for a side of a room's choices
static func put_team(choice: Dictionary, k: int, pick: Dictionary) -> Dictionary:
	var out := choice.duplicate(true)
	var side: String = SIDES[k]
	out["set_" + side] = pick["set"]
	out[side] = pick["team"]
	out["jersey_" + side] = pick["jersey"]
	for what in ["packs", "rosters"]:
		if out.get(what) is Dictionary:
			out[what].erase(side)
	return out

## the jersey a side wears when nobody chose another (a pick leaves it out)
static func own_jersey(k: int) -> int:
	return DEFAULTS["jersey_" + SIDES[k]]

static func same_team(a: Dictionary, b: Dictionary) -> bool:
	return a.has("team") and b.has("team") and a["set"] == b["set"] and a["team"] == b["team"]

## the pick of a seated player, from its seat of a lobby_update or launch message: mod_offer
## {"nhl95": pick}
static func pick_of(seat: Dictionary, dbs: Dictionary = {}) -> Dictionary:
	var offer = seat.get("mod_offer")
	return pick_from(offer.get("nhl95") if offer is Dictionary else null, dbs)

## a pick as it may be used: {set, team} (roster set index, team index in that set's database) and,
## where they are not the defaults, that player's own settings: cursor (Sim.CURSOR_*), lock
## (Sim.LOCK_*), player (LOCK_PLAYER's roster index), jersey (Sim.JERSEY_*) and lines (the 0x30 bytes of a line table as
## hex; its last 8 are the scratched players). {} when it is not a team of a set. It comes from
## another player's machine, so nothing in it is taken on trust: a value that is not valid counts
## as not there, the same on every machine. dbs: what was already loaded (set_database, team_info).
static func pick_from(p, dbs: Dictionary = {}) -> Dictionary:
	if not p is Dictionary:
		return {}
	var s := _index(_set_of(p.get("set"), p.get("team"), p.get("pack"), p.get("roster")), 1 << 31)
	if s < 0 or not _same_pack(s, p.get("pack")):
		return {}
	var db := set_database(s, dbs)
	var t := _index(p.get("team"), db.team_count() if db != null else 0)
	if t < 0:
		return {}
	var out := {"set": s, "team": t}
	var cursor := _index(p.get("cursor"), Sim.CURSOR_LABELS.size())
	if cursor >= 0 and cursor != Sim.CURSOR_NAME:
		out["cursor"] = cursor
	var lock := _index(p.get("lock"), Sim.LOCK_LABELS.size())
	if lock == Sim.LOCK_PLAYER:
		var r := _index(p.get("player"), 25)
		if r >= 0 and team_info(s, t, dbs).player(r) != null:
			out["lock"] = lock
			out["player"] = r
	elif lock > Sim.LOCK_FREE:
		out["lock"] = lock
	var jersey := _index(p.get("jersey"), Sim.JERSEY_LABELS.size())
	if jersey >= 0:
		out["jersey"] = jersey
	if p.get("lines") is String:
		var info := team_info(s, t, dbs)
		var lt := _table_of(p["lines"])
		if lt != info.line_table and lines_valid(lt, info):
			out["lines"] = p["lines"]
	return out

## a line table's bytes from its hex text, empty when it is not one
static func _table_of(text: String) -> PackedByteArray:
	if text.length() != LINE_TABLE * 2:
		return PackedByteArray()
	for ch in text:
		if not ch in "0123456789abcdef":
			return PackedByteArray()
	return text.hex_decode()

# the line table (0x30 roster indices) as the line editors read it; net/ cannot refer to them, a
# test compares (NetTests.own_pick_tests)
const LINE_TABLE := 0x30
const LINE_EMPTY := 100
const SCRATCH_FIRST := 0x28            # to the end: the scratched players
const LINE_UNITS := [0, 3, 6, 9, 12, 14, 16, 18, 23, 28, 32, 36, 38, SCRATCH_FIRST]   # their first places
const MIN_SKATERS := 12                # dressed at least (or as many as the team's own table dresses)

## may a team play with this line table? By the line editors' rules (ExLineEdit, LineEditor): in
## each line, pair and unit players of the right kind, none twice and no place empty, except what
## the team's own table has there; at the end the scratched players, none of them in a line and none
## twice, with enough skaters left.
static func lines_valid(lt: PackedByteArray, info: Database.TeamInfo) -> bool:
	if info == null or lt.size() != LINE_TABLE:
		return false
	var own := info.line_table
	for u in LINE_UNITS.size() - 1:
		var first: int = LINE_UNITS[u]
		var last: int = LINE_UNITS[u + 1]
		if own.size() == lt.size() and lt.slice(first, last) == own.slice(first, last):
			continue
		for i in range(first, last):
			var p := info.player(lt[i]) if lt[i] < 28 else null
			var as_own: bool = i < own.size() and lt[i] == own[i]
			if not as_own and (p == null or not line_place_fits(p.position, i) \
					or (lt[i] >= 25) != (first == 36)):
				return false
			if lt[i] < 28 and lt.slice(first, i).has(lt[i]):
				return false
	var active := lt.slice(0, SCRATCH_FIRST)
	var seen := {}
	for r in lt.slice(SCRATCH_FIRST):
		if r == LINE_EMPTY:
			continue
		if r >= 28 or info.player(r) == null or active.has(r) or seen.has(r):
			return false
		seen[r] = true
	return _dressed_skaters(lt, info) >= mini(MIN_SKATERS, _dressed_skaters(own, info))

## may a player of this position have this place of the table? (ExLineEdit.slot_fits)
static func line_place_fits(position: String, place: int) -> bool:
	if place >= 12 and place < 18:
		return position == "D"
	if place >= 36 and place < 38:
		return position == "G"
	return position in (["C", "L", "R"] if place < 12 else ["C", "L", "R", "D"])

static func _dressed_skaters(lt: PackedByteArray, info: Database.TeamInfo) -> int:
	var out := scratches_of(lt)
	var n := 0
	for r in 25:
		if info.player(r) != null and not r in out:
			n += 1
	return n

## the roster indices a line table scratches (ExLineEdit.scratch_list)
static func scratches_of(lt: PackedByteArray) -> Array:
	return Array(lt.slice(SCRATCH_FIRST)).filter(func(r): return r < 28)

## a team of a roster set as every machine has it, kept in dbs. Read only: a match loads its own
static func team_info(set_index: int, team: int, dbs: Dictionary) -> Database.TeamInfo:
	var key := Vector2i(set_index, team)
	if not dbs.has(key):
		var db := set_database(set_index, dbs)
		dbs[key] = db.load_team(team) if db != null else null
	return dbs[key]

## a roster set's database, kept in dbs (null: this machine does not have the set)
static func set_database(set_index: int, dbs: Dictionary) -> Database:
	if not dbs.has(set_index):
		dbs[set_index] = room_database(set_index)
	return dbs[set_index]

## a roster set's database from the files every machine has: the installed ones and the pack's, never this
## player's changes to them in user://data (which RosterSets.exhibition_database prefers)
static func room_database(set_index: int) -> Database:
	if set_index != RosterSets.ORIGINAL:
		return RosterSets.pack_database(set_index)
	var gf := RosterSets._game_files()
	if gf == null:
		return null
	var db := Database.open(gf.read_original("teams.db"), gf.read_original("key.db"), gf.read_original("att.db"))
	if db != null:
		db.roster_set = RosterSets.ORIGINAL
	return db

## a whole number 0..n-1 out of JSON (whose numbers are floats), else -1
static func _index(v, n: int) -> int:
	if not (v is int or v is float) or not (v >= 0 and v < n) or v != floorf(v):
		return -1
	return int(v)

## the eight dangerous-rebound percentages the match plays with
static func rebound_pcts() -> Array:
	return [MatchSettings.goalie_rebound_pct_blue, MatchSettings.goalie_rebound_pct_crease,
		MatchSettings.goalie_rebound_traffic_bonus_pct, MatchSettings.goalie_rebound_accuracy_bonus_pct,
		MatchSettings.goalie_rebound_velocity_bonus_pct, MatchSettings.goalie_skill_rebound_bonus_pct,
		MatchSettings.goalie_rebound_cornerward_pct, MatchSettings.goalie_rebound_rinkward_pct]

## each side's rosters from its roster set (RosterSets), the same files on every machine: never a
## player's own edited database. (No match starts without one of them: from_launch's missing)
static func attach_databases(cfg: Dictionary) -> void:
	for side in ["home", "away"]:
		var set_index := int(cfg.get("set_" + side, 0))
		var db := room_database(set_index)
		cfg["evo_" + side] = RosterSets.is_generated_index(set_index)
		if db != null:
			cfg["db_" + side] = db
		else:
			push_error("online: roster set %d is not here" % set_index)

## the settings of the match that live in MatchSettings and are not in Main's setup handling
static func apply_statics(cfg: Dictionary) -> void:
	var p: Array = cfg.get("rebound_pcts", [])
	if p.size() == 8:
		MatchSettings.goalie_rebound_pct_blue = p[0]
		MatchSettings.goalie_rebound_pct_crease = p[1]
		MatchSettings.goalie_rebound_traffic_bonus_pct = p[2]
		MatchSettings.goalie_rebound_accuracy_bonus_pct = p[3]
		MatchSettings.goalie_rebound_velocity_bonus_pct = p[4]
		MatchSettings.goalie_skill_rebound_bonus_pct = p[5]
		MatchSettings.goalie_rebound_cornerward_pct = p[6]
		MatchSettings.goalie_rebound_rinkward_pct = p[7]
		MatchSettings.goalie_rebound_refresh_goalward()

## The settings a match writes into MatchSettings (Main._read_settings, apply_statics) are the
## room's, but MatchSettings holds this player's own menu settings, shared by the whole program:
## save_statics() before an online match, restore_statics() of its result after it.
const STATICS := MatchSettings.NAMES

static func save_statics() -> Dictionary:
	return MatchSettings.snapshot()

static func restore_statics(saved: Dictionary) -> void:
	MatchSettings.restore(saved)
