class_name League
extends RefCounted
## A league of the front end: its directory of databases (NAME.LP with KEY, CAREER, ATT, CARTEAMS,
## TEAMS, SEASON and SCHEDULE .DB, PINFO.DB and GAME.SET), the schedule of 1092 regular season and
## 105 play-off games, the statistical simulation of the games nobody plays and the statistics the
## played games write back. Ports of new_league_dialog's file work (league_copy_files,
## pinfo_db_create, league_db_load), league_play_day / schedule_play_games, the game simulator at
## league_sim_game (0x452c5), season_record_result, the play-off series
## routines (schedule_rank_teams, playoff_make_round1..final, playoff_round1..final_done,
## playoff_advance, schedule_screen, schedule_screen2) and playoff_trim_series (the end of a
## decided series).
##
## The original lets several people play one league: every human team plays in its own copies of
## the files (NAME.LP\SCHEDULE.07 ...) that the League Manager merges, and only the merge simulates
## the games of the computer teams (league_merge_check -> league_play_day mode 7). Here all human
## teams play in the .DB files themselves and the merge step runs after every played game.
##
## No autoload is used: the tests build leagues from byte arrays.

const SafeFile := preload("res://loaders/SafeFile.gd")
const RatingStats := preload("res://sim/RatingStats.gd")

const FILES := ["KEY", "CAREER", "ATT", "CARTEAMS", "TEAMS", "SEASON", "SCHEDULE"]   # off_c80d7
const SEASON_GAMES := 0x444          # 1092 regular season games
const ALL_GAMES := 0x4ad             # + 15 series x 7 play-off games
const PLAYOFF_OFFSET := 0x199a       # 2 + 0x444 * 6
const MOST_OVERTIME := 1000         # minutes of a simulated play-off game, far more than it takes when anybody can score
const TEAM := 0x2e8
const KEY := 0x34
const PINFO_SIZE := 0x32c            # of 26 teams
const PINFO_TEAM := 0x1e             # a team's part of it, from 0x20 on

## The original has room for 26 teams and 1092 games. A Custom league has room for as many as it takes, its
## files longer by that much (places, season_games); with no more than the original's they are the original's.
const PLACES := 26
const MAX_TEAMS := 64                # as in a roster pack
const MAX_TEAM_GAMES := 164          # of a team in a season (its games played are one byte)

const DIVISION_TEAMS := 0xc83c3      # unk_c83c3: 4 divisions x 7 teams (99 = none)
const TEAM_DIVISION := 0xc83df       # unk_c83df: team -> division
const TEAM_DIV_SLOT := 0xc83f9       # unk_c83f9: team -> place in the division
const CONFERENCE_BITS := 0xc5519     # unk_c5519: division bit per team (1, 2 one conference, 4, 8 the other)
const CONF_A := 0xc55e9              # unk_c55e9: the 12 teams of the first conference
const CONF_B := 0xc5619              # unk_c5619: the 14 teams of the second
const MONTH_DAYS := 0xc8444          # unk_c8444: days per month (index 1..12)

var name := ""
var dir := ""
var files := {}                      # "TEAMS" -> PackedByteArray ...
var pinfo := PackedByteArray()
var game_set := PackedByteArray()
var season_over := false             # the play-offs are over (awards_screen)
var option_flags := 0x7bff           # the league's settings (period length, play-off series)

# ---------------------------------------------------------------------------------------------
# the random numbers of the Watcom C library (rand: next = next * 1103515245 + 12345, 15 bits)
# ---------------------------------------------------------------------------------------------

static var _seed := 1

static func srand(s: int) -> void:
	_seed = s & 0xffffffff

## main and intro_sequence: srand with the hundredths of the time of day (_dos_gettime)
static func srand_clock() -> void:
	srand(int(Time.get_unix_time_from_system() * 100.0) % 100)

static func rand() -> int:
	_seed = (_seed * 1103515245 + 12345) & 0xffffffff
	return (_seed >> 16) & 0x7fff

## rand_below (0x45282)
static func rand_below(n: int) -> int:
	return rand() % n

# ---------------------------------------------------------------------------------------------
# files
# ---------------------------------------------------------------------------------------------

static func root() -> String:
	return "user://leagues"

## the leagues of the directory (scan_league_dirs: the directories NAME.LP, NAME.PO the play-off
## series)
static func list_leagues(ext := ".LP") -> PackedStringArray:
	_settle_new()
	var out := PackedStringArray()
	var d := DirAccess.open(root())
	if d == null:
		return out
	for n in d.get_directories():
		if n.to_upper().ends_with(ext):
			out.append(n.get_basename())
	out.sort()
	return out

func file(n: String) -> PackedByteArray:
	return files.get(n, PackedByteArray())

## league-setup trailer (GAME.SET 0x75..0x7b, appended at creation; old 0x75
## blocks predate it): [line_auto 0/1, camera 0/1/2, setup bit0 custom set,
## bit1 random schedule, goalie envelope 0/1/2, shot power 0/1/2, speed 0/1/2,
## pass speed 0/1]. Readers must size-guard; absence means legacy data.
func setup_trailer() -> Array:
	if game_set.size() >= 0x7c:
		return [game_set[0x75] != 0, game_set[0x76], game_set[0x77], clampi(int(game_set[0x78]), 0, 2), clampi(int(game_set[0x79]), 0, 2), clampi(int(game_set[0x7a]), 0, 2), clampi(int(game_set[0x7b]), 0, 1)]
	return [false, 1, 0, 0, 0, 0, 0]

## the Custom league set (presence of the setup bit, never inferred)
func is_custom_league() -> bool:
	return game_set.size() >= 0x78 and (game_set[0x77] & 1) != 0

## the schedule was chosen random (Custom always is)
func sched_is_random() -> bool:
	return game_set.size() >= 0x78 and (game_set[0x77] & 2) != 0

## the Over Glass Shots choice (bit 2 of the 0x77 setup byte; 0 Original,
## 1 Off). Absent trailers read Original.
func over_glass_shots() -> int:
	return over_glass_shots_from_setup(game_set[0x77]) if game_set.size() >= 0x78 else 0

## bit 2 of the setup byte: the persisted Over Glass Shots choice
const SETUP_OVER_GLASS_BIT := 4

static func over_glass_shots_from_setup(b: int) -> int:
	return 1 if (b & SETUP_OVER_GLASS_BIT) != 0 else 0

## set the Over Glass Shots bit in a setup byte, preserving the custom/random
## bits and any other flags
static func over_glass_shots_to_setup(b: int, v: int) -> int:
	return (b & ~SETUP_OVER_GLASS_BIT) | (SETUP_OVER_GLASS_BIT if v != 0 else 0)

func goalie_rebounds() -> int:
	return goalie_rebounds_from_setup(game_set[0x77]) if game_set.size() >= 0x78 else 0

const SETUP_GOALIE_REBOUNDS_BIT := 8

static func goalie_rebounds_from_setup(b: int) -> int:
	return 1 if (b & SETUP_GOALIE_REBOUNDS_BIT) != 0 else 0

static func goalie_rebounds_to_setup(b: int, v: int) -> int:
	return (b & ~SETUP_GOALIE_REBOUNDS_BIT) | (SETUP_GOALIE_REBOUNDS_BIT if v != 0 else 0)

## Custom-set included team indices (ascending, validated); [] when absent,
## malformed, or an original-set league. Tolerates the v2 trailer (schedule
## config + fixture count after the team bytes); legacy exact-size v1
## sidecars read the same way.
func custom_teams() -> Array:
	var out: Array = []
	if not is_custom_league() or not files.has("CUSTOM"):
		return out
	var b: PackedByteArray = files["CUSTOM"]
	if b.is_empty() or b[0] > b.size() - 1:
		return out
	for i in b[0]:
		var t := int(b[1 + i])
		if t < 0 or t >= MAX_TEAMS or out.has(t):
			return []
		out.append(t)
	return out

## how many places for teams the league has: up to its last team, and never fewer than the original's 26
func places() -> int:
	if is_custom_league() and files.has("CUSTOM"):
		var b: PackedByteArray = files["CUSTOM"]
		if not b.is_empty() and b[0] > 0 and b[0] < b.size() and b[b[0]] < MAX_TEAMS:
			return maxi(PLACES, b[b[0]] + 1)       # (they are in order)
	return PLACES

## the first play-off game's number: after the 1092 games of the original, or after the season's own when
## they are more
func season_games() -> int:
	if is_custom_league() and files.has("CUSTOM"):
		var b: PackedByteArray = files["CUSTOM"]
		var n := b[0] if not b.is_empty() else 0
		if b.size() >= 1 + n + 6:
			return maxi(SEASON_GAMES, b.decode_u16(5 + n))
	return SEASON_GAMES

## the number after the last play-off game's
func all_games() -> int:
	return season_games() + PLAYOFF_GAME_SLOTS

## a game's number as the original counts: the play-offs from 1092 on
func original_number(index: int) -> int:
	var first := season_games()
	return SEASON_GAMES + index - first if index >= first else mini(index, SEASON_GAMES - 1)

## the Custom schedule configuration from the sidecar trailer ([conf, div,
## cgames, dgames, then cross-conference games on v4 sidecars]); sched_default
## when absent (older sidecars predate it — those leagues keep their table
## and stay on the legacy flow, or run cross-conference games at the legacy
## default of 1)
func custom_sched() -> Dictionary:
	var st := LeagueSchedule.sched_default()
	if not is_custom_league() or not files.has("CUSTOM"):
		return st
	var b: PackedByteArray = files["CUSTOM"]
	var n := int(b[0]) if not b.is_empty() else 0
	if b.size() >= 1 + n + 4:
		st["conf"] = clampi(int(b[1 + n]), 1, 2)
		st["div"] = clampi(int(b[2 + n]), 1, 8)
		st["cgames"] = clampi(int(b[3 + n]), 1, 8)
		st["dgames"] = clampi(int(b[4 + n]), 1, 8)
	if b.size() >= 1 + n + 6 + 2 * n + 1:
		st["xgames"] = clampi(int(b[1 + n + 6 + 2 * n]), 1, 8)
	return st

## the Custom league carries a generated schedule with explicit per-team
## assignments (v3 sidecar: teams + config + fixture count + per-team
## conf/div pairs; v4 appends the cross-conference target). Older sidecars
## (plain 26-team tables) stay on the legacy flow, so opening them never
## rewrites history.
func has_custom_schedule() -> bool:
	if not is_custom_league() or not files.has("CUSTOM"):
		return false
	var b: PackedByteArray = files["CUSTOM"]
	if b.is_empty():
		return false
	var n := int(b[0])
	return b.size() >= 1 + n + 6 + 2 * n and n == custom_teams().size()

## explicit per-team assignments from the v3 sidecar ({idx: {"conf":
## 0-based, "div": 1-based}}); {} when absent or malformed
func custom_assign() -> Dictionary:
	var out := {}
	if not has_custom_schedule():
		return out
	var b: PackedByteArray = files["CUSTOM"]
	var teams := custom_teams()
	var st := custom_sched()
	var dc := LeagueSchedule.division_confs(int(st["conf"]), int(st["div"]))
	for k in teams.size():
		var cf := int(b[7 + teams.size() + 2 * k])
		var dv := int(b[8 + teams.size() + 2 * k])
		if cf < 0 or cf >= int(st["conf"]) or dv < 1 or dv > int(st["div"]) \
				or int(dc.get(dv, -1)) != cf:
			return {}
		out[int(teams[k])] = {"conf": cf, "div": dv}
	return out

## persisted Custom fixture count (the schedule records below it are the
## season; the rest of SCHEDULE.DB is cleared). v1 sidecars predate it: fall
## back to the full historical table length, matching what those leagues
## were built with (build_schedule).
func custom_game_count() -> int:
	if not is_custom_league() or not files.has("CUSTOM"):
		return 0
	var b: PackedByteArray = files["CUSTOM"]
	if b.is_empty():
		# legacy pre-sidecar custom leagues use the shipped table width
		return SEASON_GAMES
	var teams := custom_teams()
	if teams.is_empty():
		# malformed/rejected team list: no trustworthy fixture count.  Falling
		# back to the legacy table here would make the schedule page disagree
		# with next_fixture_for (and could expose unrelated shipped games).
		return 0
	var n := int(b[0])
	if b.size() >= 1 + n + 6:
		return int(b[5 + n]) | (int(b[6 + n]) << 8)
	return SEASON_GAMES

## the valid qualifier counts for a league of `n` teams: every positive even
## number from 2 to n (empty when fewer than two teams). The Playoff Teams
## setting offers exactly these, so a value is always brackettable.
## the engine's play-off table holds 15 series x 7 games (105 slots), the
## original 16-team bracket; a Custom field can therefore reach 16 qualifiers
## (15 series) and no further
const MAX_PLAYOFF_TEAMS := 16
const PLAYOFF_GAME_SLOTS := ALL_GAMES - SEASON_GAMES

static func playoff_counts(n: int) -> Array:
	var out: Array = []
	var hi := mini(n, MAX_PLAYOFF_TEAMS)
	var v := 2
	while v <= hi:
		out.append(v)
		v += 2
	return out

## clamp a qualifier count to the valid set for `n` teams: the largest even
## value not above min(n, 16), never below 2; 0 when the league cannot have
## playoffs
static func clamp_playoff_count(v: int, n: int) -> int:
	var opts := playoff_counts(n)
	if opts.is_empty():
		return 0
	return clampi(v, 2, int(opts[opts.size() - 1]))

## the default qualifier count for `n` teams (the largest even value at most
## min(n, 16), so every team makes it in small leagues); 0 when `n` is below
## two
static func default_playoff_teams(n: int) -> int:
	if n < 2:
		return 0
	var hi := mini(n, MAX_PLAYOFF_TEAMS)
	return hi if hi % 2 == 0 else hi - 1

## the persisted Custom "Teams Advancing to Playoffs" count, clamped to the
## league's team count (see clamp_playoff_count). Older sidecars predate the
## byte: they fall back to the default for their team count without rewriting
## history.
func custom_playoff_teams() -> int:
	var n := custom_teams().size()
	if n < 2:
		return 0
	var d := default_playoff_teams(n)
	if not has_custom_schedule():
		return d
	var b: PackedByteArray = files["CUSTOM"]
	var at := 8 + 3 * n
	if b.size() > at:
		return clamp_playoff_count(int(b[at]), n)
	return d

## persist the qualifier count into the Custom sidecar (growing a v4 sidecar
## that predates the byte) and save; clamped to the league's valid set
func set_custom_playoff_teams(v: int) -> void:
	if not has_custom_schedule():
		return
	var n := custom_teams().size()
	var b: PackedByteArray = files["CUSTOM"]
	var at := 8 + 3 * n
	while b.size() <= at:
		b.append(0)
	b[at] = clamp_playoff_count(v, n)
	files["CUSTOM"] = b
	save()

## first-round seed pairings of a q-qualifier bracket from the ranked
## qualifying teams (best first): highest seed against lowest, second-highest
## against second-lowest, and so on, laid out in the standard bracket position
## order. A q of four gives exactly (1,4) and (2,3); non-power-of-two counts
## give the top seeds a bye, so every position is still a real first-round
## chance. Returns an Array of [high_seed_team, low_seed_team]; a bye is
## [team, -1].
static func playoff_seed_pairs(ranked: Array) -> Array:
	var q := ranked.size()
	if q < 2:
		return []
	var p := 2
	while p < q:
		p *= 2
	var order := [1]
	while order.size() < p:
		var nxt: Array = []
		var top := order.size() * 2 + 1
		for s in order:
			nxt.append(s)
			nxt.append(top - s)
		order = nxt
	var out: Array = []
	var i := 0
	while i < order.size():
		var a: int = order[i]
		var b: int = order[i + 1]
		var high: int = ranked[a - 1] if a <= q else -1
		var low: int = ranked[b - 1] if b <= q else -1
		out.append([high, low])
		i += 2
	return out

## write the Custom schedule (see generate_schedule): the v3 CUSTOM sidecar
## (sorted teams + config + fixture count + explicit per-team conf/div) and
## the fixture records ([month, day, home, away, 0xff, 0xff]) with synthetic
## dates from slot order (October on, normalized), the rest of SCHEDULE.DB
## cleared. A season of more games than the original's table makes the file
## longer, and the play-offs begin after it (season_games). The per-team
## +0x11c lists keep the first 84 fixture offsets each (the original's table
## width; write-only, the records and the hub go by the schedule).
## games_played starts at 0. Deterministic for the same inputs; false when the
## configuration cannot schedule or persist (nothing is written then).
func build_custom_schedule(teams: Array, conf: int, div: int, cgames: int, dgames: int, assign: Dictionary = {}, xgames: int = 1, playoff_teams: int = -1) -> bool:
	# Reject a team that the league has no record of explicitly instead of
	# writing fixtures that custom_teams() will later reject (the old schedule
	# page/next mismatch).
	var seen := {}
	for t in teams:
		if int(t) < 0 or int(t) >= MAX_TEAMS or seen.has(int(t)) or (int(t) + 1) * TEAM > file("TEAMS").size():
			return false
		seen[int(t)] = true
	var gen := LeagueSchedule.generate_schedule(teams, conf, div, cgames, dgames, assign, xgames)
	if not bool(gen.get("ok", false)):
		return false
	var order := teams.duplicate()
	order.sort()
	var fx: Array = gen["fixtures"]
	if int(gen["games"]) > MAX_TEAM_GAMES:
		return false
	var used: Dictionary = gen["assignment"]
	var body := PackedByteArray()
	body.append(order.size())
	for t in order:
		body.append(t)
	body.append(conf)
	body.append(div)
	body.append(cgames)
	body.append(dgames)
	body.append(fx.size() & 0xff)
	body.append((fx.size() >> 8) & 0xff)
	for t in order:
		body.append(int((used[t] as Dictionary)["conf"]))
		body.append(int((used[t] as Dictionary)["div"]))
	body.append(xgames)
	var pt := playoff_teams if playoff_teams >= 2 else default_playoff_teams(order.size())
	body.append(clamp_playoff_count(pt, order.size()))
	files["CUSTOM"] = body
	var all := maxi(SEASON_GAMES, fx.size()) + PLAYOFF_GAME_SLOTS
	if files["SCHEDULE"].size() < 2 + all * 6:
		files["SCHEDULE"].resize(2 + all * 6)
	for i in all:
		set_game(i, PackedByteArray([0xff, 0xff, 0xff, 0xff, 0xff, 0xff]))
	for i in fx.size():
		var f: Dictionary = fx[i]
		var dt := League.normalize_date(10, 1 + int(f["slot"]))
		set_game(i, PackedByteArray([dt.x, dt.y, int(f["home"]), int(f["away"]), 0xff, 0xff]))
	var tbl: PackedByteArray = files["TEAMS"]
	var counts := {}
	var room := maxi(PLACES, int(order[-1]) + 1)
	for t in room:
		counts[t] = 0
		for k in 84:
			tbl.encode_s32(t * TEAM + 0x11c + k * 4, -1)
	for i in fx.size():
		var rec := game(i)
		for k in [2, 3]:
			var t: int = rec[k]
			if t >= 0 and t < room and int(counts[t]) < 84:
				tbl.encode_s32(t * TEAM + 0x11c + int(counts[t]) * 4, i * 6 + 2)
				counts[t] += 1
	# a fresh custom season owns its statistics: clear the included teams'
	# regular-season skater and goalie blocks in SEASON.DB (offset from
	# KEY.DB +0x2c), so no statistics from the source database leak into the
	# leaderboards. Play-off statistics (the same record at +0x12) are left
	# untouched.
	# (leagues built without these databases — synthetic schedules in tests —
	# simply have nothing to clear)
	var season: PackedByteArray = files.get("SEASON", PackedByteArray())
	if files.has("KEY") and files.has("SEASON"):
		for t in order:
			for slot in 28:
				var k := key_of(t, slot)
				if k < 0:
					continue
				var at := key_i32(k, 0x2c)
				if at < 0 or at + 0x12 > season.size():
					continue
				for i in 0x12:
					season[at + i] = 0
	set_games_played(0)
	season_over = false
	return true

## schedule choice for a league set: Custom skips the question (random always),
## the original set asks and honors the answer. Returns [ask, random].
static func sched_for_set(is_custom: bool, choice: int) -> Array:
	if is_custom:
		return [false, true]
	return [true, choice == 1]

## pure creation assembly shared by the legacy grid dialog and the new setup
## screens (no UI, no awaits): game-set block (option flags + line_auto/camera/
## setup trailer), league files, pinfo copy with human count and master bytes,
## Custom included-team sidecar. The caller saves and owns the result.
## base_block is the session block to build on (Session.save_block live).
## Custom leagues additionally get their generated schedule (see
## build_custom_schedule) from `sched` (sched_default when empty) and the
## explicit per-team `assign` map; Original leagues keep the build_schedule
## table from create().
static func assemble_league(league_name: String, sources: Dictionary, humans: Array, sched_random: bool, base_block: PackedByteArray, opt_flags: int, line_auto: bool, camera: int, is_custom: bool, included: Array, pinfo: PackedByteArray, sched: Dictionary = {}, assign: Dictionary = {}, playoff_teams: int = -1, goalie_envelope: int = 0, shot_power: int = 0, speed: int = 0, pass_speed: int = 0, over_glass_shots: int = 0, goalie_rebounds: int = 0) -> League:
	var settings := base_block.duplicate()
	while settings.size() < 0x75:
		settings.append(0)
	settings.encode_u32(0x59, opt_flags)
	settings.append(1 if line_auto else 0)
	settings.append(camera)
	settings.append((1 if is_custom else 0) | (2 if sched_random else 0)
		| (SETUP_OVER_GLASS_BIT if over_glass_shots != 0 else 0)
		| (SETUP_GOALIE_REBOUNDS_BIT if goalie_rebounds != 0 else 0))
	settings.append(clampi(goalie_envelope, 0, 2))
	settings.append(clampi(shot_power, 0, 2))
	settings.append(clampi(speed, 0, 2))
	settings.append(clampi(pass_speed, 0, 1))
	var l := League.create(league_name, sources, humans, sched_random, settings)
	# (the setup has room for every team there can be: the league keeps as much as it needs)
	var room: int = maxi(PLACES, int(included.max()) + 1) if is_custom and not included.is_empty() else PLACES
	l.pinfo.resize(0x20 + room * PINFO_TEAM)
	for t in mini(room, pinfo_places(pinfo)):
		for k in PINFO_TEAM:
			l.pinfo[0x20 + t * PINFO_TEAM + k] = pinfo[0x20 + t * PINFO_TEAM + k]
	l.pinfo.encode_u16(0, humans.size())
	l.pinfo.encode_u16(2, pinfo.decode_u16(2))
	for k in 11:
		l.pinfo[0x15 + k] = pinfo[0x15 + k]
	if is_custom:
		var order := included.duplicate()
		order.sort()
		var st := sched if not sched.is_empty() else LeagueSchedule.sched_default()
		l.build_custom_schedule(order, int(st.get("conf", 1)), int(st.get("div", 1)),
			int(st.get("cgames", 1)), int(st.get("dgames", 1)), assign, int(st.get("xgames", 1)),
			playoff_teams)
	return l

## snapshot a settings block back into the league, keeping the creation-time
## setup trailer (line_auto/camera/set choice live outside option_flags, so a
## plain block would drop them). The result is always the 0x75 block plus the
## trailer (120 bytes); never re-pad an already trailered block, which would
## append the trailer twice and push the real one out of its offsets (this
## corrupted GAME.SET to 123 bytes and zeroed is_custom_league on every hub
## or calendar exit until fixed).
## reattach a setup trailer: out (a settings block) keeps ref's 0x75..0x77
## bytes (line_auto, camera, the custom-set bit). Replacing a league's
## game_set with a raw session block (0x75 bytes, no trailer) would
## otherwise silently unmark a custom league: hub Schedule/Standings read
## empty and the hub route flips to the legacy calendar. A missing trailer
## on the reference is kept missing (never invented here).
static func reattach_trailer(out: PackedByteArray, ref: PackedByteArray) -> PackedByteArray:
	if ref.size() < 0x7c:
		return out
	while out.size() < 0x75:
		out.append(0)
	out.resize(0x75)
	out.append_array(ref.slice(0x75, 0x7c))
	return out

## replace a league's game set, keeping its setup trailer (same rule as
## save_league_setup, without saving: the caller saves when ready)
static func set_game_block(l: League, block: PackedByteArray) -> void:
	l.game_set = reattach_trailer(block.duplicate(), l.game_set)

static func save_league_setup(l: League, block: PackedByteArray) -> void:
	set_game_block(l, block)
	l.save()

var unsaved := false                 # the last save() did not get everything onto the disk
var _sidecars := {}                  # the files of the games since the last save: name -> bytes
var _state_changed := false          # LEAGUE.DB belongs to the next save

## The whole league in one piece: its databases with the summaries, the statistics and the injuries of
## the games played since the last time. False (and `unsaved`) when it could not be written: the files
## are as before, and the next save tries everything again. A league without a directory keeps nothing.
func save() -> bool:
	if dir == "":
		return true
	var out := _sidecars.duplicate()
	for n in files:
		out[n + ".DB"] = files[n]
	out["PINFO.DB"] = pinfo
	if not game_set.is_empty():
		out["GAME.SET"] = game_set
	if _state_changed:
		out[STATE_FILE + ".DB"] = _var_file(league_state())
	unsaved = not SafeFile.write_set(dir, out)
	if not unsaved:
		_sidecars.clear()
		_state_changed = false
	return not unsaved

## the bytes FileAccess.store_var writes, and back (null when they are not whole)
static func _var_file(v: Variant) -> PackedByteArray:
	var body := var_to_bytes(v)
	var out := PackedByteArray([0, 0, 0, 0])
	out.encode_u32(0, body.size())
	out.append_array(body)
	return out

static func _var_of(b: PackedByteArray) -> Variant:
	if b.size() < 8 or b.decode_u32(0) != b.size() - 4:
		return null
	return bytes_to_var(b.slice(4))

## a file of one game: from the memory until it is saved
func _sidecar(path: String) -> PackedByteArray:
	var n := path.trim_prefix(dir + "/")
	if _sidecars.has(n):
		return _sidecars[n]
	return FileAccess.get_file_as_bytes(path) if FileAccess.file_exists(path) else PackedByteArray()

const NEW := ".NEW"
const OLD := ".OLD"

## A new league over an old one of the same name: written beside it, then the two change places, so the
## old one is gone only when the new one is whole. False: the old one is there as it was.
func save_new() -> bool:
	var at := dir
	_settle_new()
	dir = at + NEW
	var ok := save()
	dir = at
	if ok and DirAccess.dir_exists_absolute(at):
		ok = DirAccess.rename_absolute(at, at + OLD) == OK
	if ok and DirAccess.rename_absolute(at + NEW, at) != OK:
		ok = false
	unsaved = not ok
	_settle_new()
	return ok

## what a save_new() left when it failed or was interrupted: the old league back when the new one had
## not taken its place, and the rest away
static func _settle_new() -> void:
	if not DirAccess.dir_exists_absolute(root()):
		return
	for n in DirAccess.get_directories_at(root()):
		var at := root().path_join(n)
		if n.ends_with(OLD) and not DirAccess.dir_exists_absolute(at.trim_suffix(OLD)):
			DirAccess.rename_absolute(at, at.trim_suffix(OLD))
		elif n.ends_with(OLD) or n.ends_with(NEW):
			_remove_tree(at)

## A league from the disk, null when its files are not whole. What an older version left wrong is put
## right in the memory: the next save keeps it
static func open(league_name: String, ext := ".LP") -> League:
	var l := League.new()
	l.name = league_name.to_upper()
	l.dir = root().path_join(l.name + ext)
	if not DirAccess.dir_exists_absolute(l.dir) or not SafeFile.recover(l.dir):
		return null
	for n in FILES:
		l.files[n] = FileAccess.get_file_as_bytes(l.dir.path_join(n + ".DB"))
	if FileAccess.file_exists(l.dir.path_join("CUSTOM.DB")):
		l.files["CUSTOM"] = FileAccess.get_file_as_bytes(l.dir.path_join("CUSTOM.DB"))
	if FileAccess.file_exists(l.dir.path_join("TSET.DB")):
		l.files["TSET"] = FileAccess.get_file_as_bytes(l.dir.path_join("TSET.DB"))
	if FileAccess.file_exists(l.dir.path_join("RSET.DB")):
		l.files["RSET"] = FileAccess.get_file_as_bytes(l.dir.path_join("RSET.DB"))
		if FileAccess.file_exists(l.dir.path_join("SETS.DB")):
			l.files["RSET"] = RosterSets.renumber(l.files["RSET"], FileAccess.get_file_as_bytes(l.dir.path_join("SETS.DB")))
			l._note_sets()
	l.pinfo = FileAccess.get_file_as_bytes(l.dir.path_join("PINFO.DB"))
	l.game_set = FileAccess.get_file_as_bytes(l.dir.path_join("GAME.SET"))
	_heal_game_block(l)
	if l.pinfo.size() < 0x20 + l.places() * PINFO_TEAM or l.file("SCHEDULE").size() < 2 + l.all_games() * 6 \
			or l.file("TEAMS").size() < l.places() * TEAM or not l._records_whole():
		return null
	l._space_goalies()
	l._repair_goals()
	if l.game_set.size() >= 0x5d:
		l.option_flags = l.game_set.decode_u32(0x59)
	if (l.option_flags & 0x8000) != 0 and (l.option_flags >> 12) & 7 == 0:
		# dev-era setup screens wrote series-7 as bit 15; the engine reads
		# bits 12-14 (0x7000). Fold it back in memory (next save persists).
		l.option_flags = (l.option_flags & ~0x8000) | 0x7000
		if l.game_set.size() >= 0x5d:
			l.game_set.encode_u32(0x59, l.option_flags)
	l.season_over = l.games_played() >= l.all_games()
	if l.is_custom_league() and l.has_custom_schedule():
		l.season_over = l.custom_season_over()
	return l

## every player of the teams has his whole records in the other databases (a file cut short by an
## interrupted save of an older version has not)
func _records_whole() -> bool:
	const FIELDS := {"ATT": [0x24, 0x10], "CAREER": [0x28, 0x28], "SEASON": [0x2c, RosterSets.RI.SEASON_RECORD]}
	var key := file("KEY")
	for t in places():
		for r in 28:
			var k := key_of(t, r)
			if k < 0:
				continue
			if k + KEY > key.size():
				return false
			for n: String in FIELDS:
				var at := key.decode_s32(k + FIELDS[n][0])
				if at >= 0 and at + FIELDS[n][1] > file(n).size():
					return false
	return true

## Leagues made before 2026-12-31 of other than the original teams: the goalies get room for their whole
## records (RosterSets.space_goalies), and the stars that were counted for the next player go back to
## the goalie. A star went into the high byte of that player's games, goals (a goalie: wins) or assists
## (losses); it is taken back only when the rest of his record agrees that it was one.
func _space_goalies() -> void:
	var tight := RosterSets.space_goalies(files)
	if not is_custom_league():
		return
	var season: PackedByteArray = files["SEASON"]
	for g: Array in tight:
		var a: int = g[0]
		var b: int = g[1]
		var low := [season[b], season[b + 2], season[b + 4], _u16(season, b + 6)]
		var sure: bool = low[1] + low[2] + low[3] <= low[0] if g[2] else low[1] + low[2] == low[3]
		for k in 3:
			# (no team has 256 games in a season)
			if season[b + 1 + 2 * k] != 0 and (sure or k == 0):
				_add16(season, a + 0x30 + 2 * k, season[b + 1 + 2 * k])
				season[b + 1 + 2 * k] = 0
		if g[2]:
			_goalie_averages(season, b)

## Before 2026-12-31 the simulated games of a team with an injured player left out its goals: they are
## counted again from the results, when the team's games in its record are those of the schedule
func _repair_goals() -> void:
	if not has_custom_schedule():
		return
	var sums := {}
	for i in custom_game_count():
		var r := game(i)
		if not played(r) or r[2] >= MAX_TEAMS or r[3] >= MAX_TEAMS:
			continue
		for side in 2:
			var s: Array = sums.get_or_add(int(r[2 + side]), [0, 0, 0])
			s[0] += 1
			s[1] += r[4 + side]
			s[2] += r[5 - side]
	var teams: PackedByteArray = files["TEAMS"]
	for t: int in sums:
		var b := team_rec(t) + 0x28
		if teams[b] == sums[t][0]:
			_set16(teams, b + 4, sums[t][1])
			_set16(teams, b + 6, sums[t][2])

## repair a game set whose setup trailer was stripped by a pre-fix save
## (a raw 0x75 session block persisted over the 0x78 creation block): only
## when the league unambiguously carries a generated custom schedule (the
## v3+ CUSTOM sidecar, written solely by custom creation), the canonical
## trailer is reattached in memory (line changes off, close camera, custom
## set with a random schedule, as creation writes it); the next save
## persists it. Original-set leagues and v1 customs (no usable sidecar)
## are never touched and keep the legacy flow.
static func _heal_game_block(l: League) -> void:
	if l.game_set.size() >= 0x78 or not l.files.has("CUSTOM"):
		return
	var b: PackedByteArray = l.files["CUSTOM"]
	if b.is_empty():
		return
	var n := int(b[0])
	if n <= 0 or b.size() < 1 + n + 6 + 2 * n:
		return
	var seen := {}
	for i in n:
		var t := int(b[1 + i])
		if t < 0 or t >= MAX_TEAMS or seen.has(t):
			return
		seen[t] = true
	while l.game_set.size() < 0x75:
		l.game_set.append(0)
	l.game_set.resize(0x75)
	l.game_set.append_array(PackedByteArray([0, 1, 3]))

static func delete(league_name: String, ext := ".LP") -> void:
	var d := root().path_join(league_name.to_upper() + ext)
	_remove_tree(d)

## remove a league directory and everything in it (the sidecar summary
## subdirectories included)
static func _remove_tree(path: String) -> void:
	var da := DirAccess.open(path)
	if da == null:
		return
	for sub in da.get_directories():
		_remove_tree(path.path_join(sub))
	for f in da.get_files():
		da.remove(f)
	DirAccess.remove_absolute(path)

## new_league_dialog: the copies of the seven databases (the installation's .DB or the original
## .ORG files), PINFO.DB with the human teams, GAME.SET, and the schedule (league_db_load: the
## '93 - '94 schedule or one with the teams shuffled inside their divisions)
static func create(league_name: String, sources: Dictionary, humans: Array, random_schedule: bool, settings: PackedByteArray = PackedByteArray()) -> League:
	var l := League.new()
	l.name = league_name.to_upper()
	l.dir = root().path_join(l.name + ".LP")
	for n in FILES:
		l.files[n] = (sources.get(n, PackedByteArray()) as PackedByteArray).duplicate()
	if sources.has("RSET"):
		l.files["RSET"] = (sources["RSET"] as PackedByteArray).duplicate()
		l._note_sets()
	l.pinfo = pinfo_create(humans)
	l.game_set = settings.duplicate()
	if l.game_set.size() >= 0x5d:
		l.option_flags = l.game_set.decode_u32(0x59)
	l.set_games_played(0)
	l.build_schedule(random_schedule)
	return l

## SETS.DB beside RSET.DB: the IDs of the packs whose numbers are only this computer's own. A pack that is not
## here keeps what was noted of it.
func _note_sets() -> void:
	var noted := RosterSets.note_sets(files["RSET"])
	if not noted.is_empty():
		files["SETS"] = noted

## PINFO.DB (pinfo_db_create): +0 u16, +2 u16 the owner's team, +4 u16 a saved game, +6 13 bytes,
## +0x13 u16 status, +0x15 11 bytes the master password, +0x20 26 teams (`room`: more) of 0x1e bytes: name and
## password (11 bytes each), +0x16 1, +0x17 1 for a human team, +0x18 2, +0x19 0, +0x1a u32 0
static func pinfo_create(humans: Array, room := PLACES) -> PackedByteArray:
	var p := PackedByteArray()
	p.resize(0x20 + room * PINFO_TEAM)
	p.encode_u16(0, humans.size())
	p.encode_u16(2, humans[0] if not humans.is_empty() else 0)
	for t in room:
		var e := 0x20 + t * PINFO_TEAM
		p[e + 0x16] = 1
		p[e + 0x17] = 1 if humans.has(t) else 0
		p[e + 0x18] = 2
	return p

## how many teams a PINFO has room for
static func pinfo_places(p: PackedByteArray) -> int:
	return maxi(0, p.size() - 0x20) / PINFO_TEAM

## password_scramble (0x3a597): the 10 bytes of a password field (`at`) XORed in place with
## "NHLHockey" from the key's place (key % 9) on and with "NHLHockey" backwards from its end; the
## same call undoes it. The teams' passwords take their team as the key, the master password the
## controlling team.
static func password_scramble(b: PackedByteArray, at: int, key: int) -> void:
	var k := "NHLHockey".to_ascii_buffer()
	var n := k.size()
	var d := key % n
	var e := 0
	for i in 10:
		b[at + i] = b[at + i] ^ k[d] ^ k[n - 1 - e]
		d += 1
		if d >= n:
			d = 0
		e += 1
		if e >= n:
			e = 0

## a password typed (strcpy: the text and its 0 over the field, the rest as it was) and scrambled
static func password_store(b: PackedByteArray, at: int, key: int, text: String) -> void:
	var a := text.to_ascii_buffer()
	for i in mini(a.size(), 10):
		b[at + i] = a[i]
	b[at + mini(a.size(), 10)] = 0
	password_scramble(b, at, key)

## the password of a field as typed (unscrambled up to its 0)
static func password_text(b: PackedByteArray, at: int, key: int) -> String:
	var c := b.slice(at, at + 11)
	password_scramble(c, 0, key)
	var s := ""
	for i in 11:
		if c[i] == 0:
			break
		s += char(c[i])
	return s

func human(team: int) -> bool:
	return team >= 0 and team < pinfo_places(pinfo) and pinfo[0x20 + team * PINFO_TEAM + 0x17] == 1

func humans() -> Array:
	var out: Array = []
	for t in pinfo_places(pinfo):
		if human(t):
			out.append(t)
	return out

# ---------------------------------------------------------------------------------------------
# the schedule: u16 the games played, 1197 records (season_games: more) of 6 bytes (month, day, home,
# away, home goals, away goals; 0xff = not played)
# ---------------------------------------------------------------------------------------------

func games_played() -> int:
	var s := file("SCHEDULE")
	return s.decode_u16(0) if s.size() >= 2 else 0

func set_games_played(v: int) -> void:
	files["SCHEDULE"].encode_u16(0, v)

func game(i: int) -> PackedByteArray:
	return file("SCHEDULE").slice(2 + i * 6, 8 + i * 6)

func set_game(i: int, rec: PackedByteArray) -> void:
	var s: PackedByteArray = files["SCHEDULE"]
	for k in 6:
		s[2 + i * 6 + k] = rec[k]

static func played(rec: PackedByteArray) -> bool:
	return rec[4] != 0xff and rec[5] != 0xff

## date_to_day_index (0x41c79): months before September count into the next year
static func day_index(month: int, day: int) -> int:
	return (month + 12 if month < 9 else month) * 0x1f + day

## day_to_month_day (0x41c9b): a day past the month's end moves into the next month; after December comes
## January (no season of the original gets there)
static func normalize_date(month: int, day: int) -> Vector2i:
	while day > Exe.u8(MONTH_DAYS + month):
		day -= Exe.u8(MONTH_DAYS + month)
		month = month + 1 if month < 12 else 1
	return Vector2i(month, day)

## league_db_load (0x42295): a random schedule's teams shuffled inside their divisions (12 swaps
## each) and every team's games listed in its record (+0x11c: 84 offsets into SCHEDULE.DB; the
## schedule as shipped keeps the lists of TEAMS.DB, -1); the play-off games cleared
func build_schedule(random: bool) -> void:
	var map := PackedInt32Array()
	map.resize(28)
	for i in 28:
		map[i] = Exe.u8(DIVISION_TEAMS + i)
	if random:
		for dv in 4:
			var n := 7 if dv > 1 else 6
			for k in 12:
				var a := rand() % n + dv * 7
				var b := rand() % n + dv * 7
				var x := map[a]
				map[a] = map[b]
				map[b] = x
	var teams: PackedByteArray = files["TEAMS"]
	var counts := PackedInt32Array()
	counts.resize(26)
	for i in (SEASON_GAMES if random else 0):
		var rec := game(i)
		for k in [2, 3]:
			var t: int = rec[k]
			if t < 26:
				rec[k] = map[Exe.u8(TEAM_DIVISION + t) * 7 + Exe.u8(TEAM_DIV_SLOT + t)]
		set_game(i, rec)
		for k in [2, 3]:
			var t: int = rec[k]
			if t < 26 and counts[t] < 84:
				teams.encode_s32(t * TEAM + 0x11c + counts[t] * 4, i * 6 + 2)
				counts[t] += 1
	for i in range(SEASON_GAMES, ALL_GAMES):
		set_game(i, PackedByteArray([0xff, 0xff, 0xff, 0xff, 0xff, 0xff]))

## the next game of a team that is not played yet (the calendar's next game), -1 none
func next_game(team: int) -> int:
	for i in all_games():
		var r := game(i)
		if r[0] != 0xff and (r[2] == team or r[3] == team) and not played(r):
			return i
	return -1

# ---------------------------------------------------------------------------------------------
# Custom League hub support: fixtures, results, standings, runtime settings
# ---------------------------------------------------------------------------------------------
##
## The hub works over the persisted v2 schedule in order: Play Next Match
## takes the controller team's earliest unplayed fixture (CPU-only fixtures
## before it are simulated on the spot, human games are never touched), and
## every result is recorded once through custom_game_played. Reopening the
## league restores the same next fixture, because played state lives in the
## schedule records themselves.

## next unplayed custom fixture involving `team` in schedule order, -1 none
func next_fixture_for(team: int) -> int:
	if not has_custom_schedule():
		# Valid legacy (v1/v2) sidecars intentionally stay on the shipped
		# schedule; a malformed current sidecar must not silently borrow that
		# unrelated table while the Custom schedule page is empty.
		if is_custom_league() and custom_teams().is_empty():
			return -1
		return next_game(team)
	for i in custom_game_count():
		var r := game(i)
		if r[0] != 0xff and (r[2] == team or r[3] == team) and not played(r):
			return i
	return -1

## next unplayed custom fixture overall (CPU games included), -1 none
func next_open_fixture() -> int:
	if not has_custom_schedule():
		return -1
	for i in custom_game_count():
		var r := game(i)
		if r[0] != 0xff and r[2] != 0xff and r[3] != 0xff and not played(r):
			return i
	return -1

## a finished match returning to the league counts as played: App result 1
## (played to the end) or 2 (sports desk after a completed match — the
## normal league exit). 0 means quit/abandoned. last_sim carries the final
## state; without it nothing can record. Centralizes the play_game return
## contract for every league flow (hub, calendar, tree, saved-game resume),
## which previously required == 1 and therefore never recorded a normally
## finished match (only the replay detour returned 1).
static func match_completed(played: int, sim) -> bool:
	return (played == 1 or played == 2) and sim != null

## The one way a played game gets into a league, however it was reached (the hub, the calendar, the
## bracket, a saved game continued) and whatever it is (a season or a play-off game): recorded once with
## all that follows from it, and saved. `played` is what play_game returned; an abandoned match and a
## game that already has its result change nothing and return false. `team`: the team of the player at
## the controls, whose own series waits for him.
func record_match(index: int, played: int, sim, team := -1) -> bool:
	if not League.match_completed(played, sim) or index < 0 or index >= all_games() or League.played(game(index)):
		return false
	if not has_custom_schedule():
		game_played(index, sim)
	elif index < season_games():
		custom_game_played(index, sim)
	else:
		custom_playoff_game_played(index, team, sim)
	save()
	return true

## simulate earlier CPU-only fixtures up to (not including) a fixture index,
## like the hub does before an interactive match (chronological stats;
## human games are never touched). Returns the simulated indices.
func sim_cpu_before(upto: int) -> Array:
	var done := []
	if not has_custom_schedule():
		return done
	var career := sim_career()
	for i in mini(upto, custom_game_count()):
		var r := game(i)
		if r[0] != 0xff and not League.played(r) and not human(r[2]) and not human(r[3]):
			sim_game(i, career)
			if games_played() < i + 1:
				set_games_played(i + 1)
			done.append(i)
	if not done.is_empty():
		save()
	return done

## the hub's next action for the controller team, from the persisted schedule
## (pure, headless-testable): "play" - the team's own next fixture is due now;
## "simulate_until" - CPU-only fixtures precede it (the user must simulate
## before their match may start); "simulate_rest" - the team has no fixtures
## left but the season is not over; "complete" - every fixture is played.
## Never inferred from a stale flag: the schedule records are the truth.
func hub_action(team: int) -> String:
	if not has_custom_schedule():
		return "play"
	if custom_complete():
		# the regular season is over: the play-offs begin (or, without a
		# play-off field, the season is already complete)
		if not playoffs_started():
			return "advance" if custom_playoff_teams() >= 2 else "complete"
		if playoffs_over():
			return "complete"
		var open_p := custom_playoff_next_open()
		var mine_p := custom_playoff_next_for(team)
		if open_p < 0 or mine_p < 0:
			return "simulate_rest"
		return "play" if open_p == mine_p else "simulate_until"
	var open := next_open_fixture()
	var mine := next_fixture_for(team)
	if mine < 0:
		return "simulate_rest"
	return "play" if open == mine else "simulate_until"

## simulate every CPU-only fixture before the controller team's next fixture
## (schedule order, human games never touched). Returns the simulated indices;
## a no-op when the team's own game is due already. The season flag follows
## the records (idempotent, never duplicates a result).
func simulate_until(team: int) -> Array:
	if custom_complete():
		if not playoffs_started():
			return []
		var mine_p := custom_playoff_next_for(team)
		if mine_p < 0:
			custom_playoff_advance(team)
			return []
		return custom_playoff_sim_before(team, mine_p)
	var mine := next_fixture_for(team)
	if mine < 0:
		return []
	var done := sim_cpu_before(mine)
	_mark_complete()
	return done

## simulate every remaining CPU-only fixture (the controller team has no
## fixtures left), then the play-offs as far as the controller allows. Human
## games are never touched. Returns the simulated regular-season indices.
func simulate_rest(team := -1) -> Array:
	if custom_complete():
		if playoffs_started():
			custom_playoff_advance(team)
		return []
	var done := sim_cpu_before(custom_game_count())
	_mark_complete()
	return done

## the whole custom season is over: the regular fixtures are played and (with
## a play-off field) the final is decided
func custom_season_over() -> bool:
	if not has_custom_schedule():
		return season_over
	if not custom_complete():
		return false
	if custom_playoff_teams() < 2:
		return true
	return playoffs_over()

## keep season_over in step with the schedule records after a bulk simulation
func _mark_complete() -> void:
	if custom_season_over() and not season_over:
		season_over = true
		save()

## write a Custom result's score bytes and advance the high-water mark.
## Idempotent: re-recording a fixture overwrites its score, never duplicates
## it. Sim-free, so tests drive it directly; statistics go through
## record_result (see custom_game_played).
func custom_record_score(index: int, hg: int, ag: int) -> void:
	var rec := game(index)
	rec[4] = clampi(hg, 0, 99)
	rec[5] = clampi(ag, 0, 99)
	set_game(index, rec)
	if games_played() < index + 1:
		set_games_played(index + 1)

## record a played Custom fixture once: its score plus both teams' statistics.
## Unlike the legacy game_played the whole Custom field is tracked, so BOTH
## participating teams receive the result (the CPU opponent of an interactive
## match used to be left at 0 GP because only the human side went through
## record_result; simulated fixtures already recorded both sides through
## sim_game). No bulk simulation: every other fixture waits its own turn
## through the hub. Already-played fixtures are left untouched, so hub
## re-entries and reopened saves can never duplicate a result. The season ends
## when the last fixture is recorded. The caller saves (record_match).
func custom_game_played(index: int, sim: Sim) -> void:
	if played(game(index)):
		return
	_record_custom(index, sim)
	if custom_season_over():
		season_over = true

## what every played game of a Custom league leaves, in the season and in the play-offs: the score, the
## statistics of both teams, the game's summary, the injuries and the point streaks
func _record_custom(index: int, sim: Sim) -> void:
	custom_record_score(index, sim.teams[0].goals, sim.teams[1].goals)
	var rec := game(index)
	for side in 2:
		record_result(rec[2 + side], side, index, sim)
	store_custom_summary(index, sim.summary_bytes())
	# tag every skater line with its stable KEY.DB identity, so the last-three
	# aggregation never mistakes a later occupant of the same roster slot for
	# the player who actually scored (a trade can move a key between slots)
	var hs := _snapshot_from_team(sim.teams[0])
	var aws := _snapshot_from_team(sim.teams[1])
	_add_skater_keys(hs, int(rec[2]))
	_add_skater_keys(aws, int(rec[3]))
	store_fixture_stats(index, hs, aws)
	_finalize_from_sim(index, sim, rec)

# ---------------------------------------------------------------------------------------------
# the league-owned persistent state (DIR/LEAGUE.DB, a stored Variant): the
# multi-game injury records and the current point streaks. It is a sidecar
# beside SUMMARY/ and STATS/ and never touches the seven saved databases, so
# an existing league simply has none and behaves as before. Every completed
# fixture finalises its injuries, the recovery ticks and its point streaks
# exactly once (the per-fixture `processed` set is the idempotency key), so a
# save/load, a reopened hub or a second look at a game detail can never
# re-apply anything. The injury/streak RNG is the league's own, never the
# match's, so league state is reproducible and the on-ice simulation's
# randomness is untouched.
# ---------------------------------------------------------------------------------------------

const STATE_FILE := "LEAGUE"
## 2 adds the post-game assessment fields to new injury records (`for_game`
## and the initial classification already carried by `initial`). Loading is
## key-driven, so v1 sidecars keep working: records created before this change
## already store `initial`, used for the displayed estimate; a missing
## `for_game` reads as the period announcement (the old code only created
## records for game announcements, so this only affects future wording).
const STATE_VERSION := 2

var state := {}
var _state_loaded := false
var _state_rng: RandomNumberGenerator = null

func state_path() -> String:
	return dir.path_join(STATE_FILE + ".DB")

static func _blank_state() -> Dictionary:
	return {"version": STATE_VERSION, "injuries": [], "streaks": {}, "processed": {}}

## the league's own RNG (seeded from the league name), never the match's
func state_rng() -> RandomNumberGenerator:
	if _state_rng == null:
		_state_rng = RandomNumberGenerator.new()
		_state_rng.seed = hash(name)
	return _state_rng

func league_state() -> Dictionary:
	if not _state_loaded:
		_state_loaded = true
		state = _load_state()
	return state

func _load_state() -> Dictionary:
	var st := _blank_state()
	if dir == "":
		return st
	var p := state_path()
	if not FileAccess.file_exists(p):
		return st
	var v = _var_of(FileAccess.get_file_as_bytes(p))
	if typeof(v) != TYPE_DICTIONARY:
		return st
	if v.has("version"):
		st["version"] = int(v["version"])
	for k in ["injuries", "streaks", "processed"]:
		if v.has(k):
			st[k] = v[k]
	return st

## the state alone (a finished game's goes with its result: save())
func save_league_state() -> bool:
	if dir == "":
		return true
	DirAccess.make_dir_recursive_absolute(dir)
	_state_changed = not SafeFile.write(state_path(), _var_file(league_state()))
	return not _state_changed

## every active multi-game injury record (a game injury that became a
## persistent one), oldest first
func active_injuries() -> Array:
	var out: Array = []
	for r in league_state()["injuries"]:
		if bool((r as Dictionary).get("active", false)):
			out.append(r)
	return out

## the active injury of a player (his stable KEY.DB offset), {} when healthy
func injury_of(player_key: int) -> Dictionary:
	if player_key < 0:
		return {}
	for r: Dictionary in active_injuries():
		if int(r.get("player", -1)) == player_key:
			return r
	return {}

## whether a player key currently carries an active injury
func is_injured(player_key: int) -> bool:
	return not injury_of(player_key).is_empty()

## the keys of every injured player: for who asks about many of them at a time
func injured_keys() -> Dictionary:
	var out := {}
	for r: Dictionary in active_injuries():
		out[int(r.get("player", -1))] = true
	out.erase(-1)
	return out

## the persistent record created by a specific in-game injury event (its
## fixture index and stable player key), or {} when that announcement had no
## multi-game assessment. Unlike injury_of this keeps resolved records, so the
## Game Log can still show the post-game assessment after the player returns.
func injury_for_event(index: int, player_key: int) -> Dictionary:
	if player_key < 0:
		return {}
	for r: Dictionary in league_state()["injuries"]:
		if int(r.get("fixture", -1)) == index and int(r.get("player", -1)) == player_key:
			return r
	return {}

## the injured roster indices of one team's current roster, by stable identity
## (a traded player follows his KEY.DB record, not the slot)
func injured_list(team: int) -> Array:
	var hurt := injured_keys()
	return [] if hurt.is_empty() else range(28).filter(func(r: int) -> bool: return hurt.has(key_of(team, r)))

## the current point streak of a player (his stable KEY.DB offset), 0 none
func player_streak(player_key: int) -> int:
	return int((league_state()["streaks"] as Dictionary).get(player_key, 0))

## the per-team season game number of a fixture: the count of that team's
## fixtures up to and including `index`
func team_game_number(team: int, index: int) -> int:
	var n := 0
	for i in range(maxi(0, index) + 1):
		var r := game(i)
		if r[2] == team or r[3] == team:
			n += 1
	return n

func _opponent_of(team: int, index: int) -> int:
	var r := game(index)
	if r[2] == team:
		return int(r[3])
	if r[3] == team:
		return int(r[2])
	return -1

func _player_name_of(team: int, roster: int) -> String:
	var k := key_of(team, roster)
	if k < 0:
		return ""
	var key_db: PackedByteArray = files.get("KEY", PackedByteArray())
	var first := Database.cstring(key_db, k + 3, 16)
	var last := Database.cstring(key_db, k + 0x13, 16)
	return (first + " " + last).strip_edges()

## the league team whose current roster holds a player's stable KEY.DB offset,
## -1 when no included team does (a traded player follows his key, never a slot)
func _team_of_key(player_key: int) -> int:
	if player_key < 0:
		return -1
	for t in custom_teams():
		for r in 28:
			if key_of(t, r) == player_key:
				return t
	return -1

## a player's full display name ("First Last") from his stable KEY.DB offset,
## "" when unknown
func player_display_name(player_key: int) -> String:
	if player_key < 0:
		return ""
	var key_db: PackedByteArray = files.get("KEY", PackedByteArray())
	if player_key + 0x34 > key_db.size():
		return ""
	var first := Database.cstring(key_db, player_key + 3, 16)
	var last := Database.cstring(key_db, player_key + 0x13, 16)
	return (first + " " + last).strip_edges()

func _new_injury_id() -> int:
	var mx := 0
	for r: Dictionary in league_state()["injuries"]:
		mx = maxi(mx, int(r.get("id", 0)))
	return mx + 1

## create one persistent injury from a real-time game-end injury event, unless
## the player already has an active injury (never a duplicate; his existing
## record and its original incident are kept). `for_game` is the severity that
## was announced on the ice, which selects the conditional assessment table;
## a 0 assessment means no multi-game absence and creates no record. Returns
## the new record, {} when none was created.
func _create_injury(index: int, team: int, roster: int, period: int,
		for_game := false, rng: RandomNumberGenerator = null) -> Dictionary:
	var k := key_of(team, roster)
	if k < 0 or is_injured(k):
		return {}
	var r := rng if rng != null else state_rng()
	var duration := Injury.assess(for_game, r)
	if duration <= 0:
		return {}
	var rec := {
		"id": _new_injury_id(), "player": k, "team": team, "slot": roster,
		"name": _player_name_of(team, roster), "reason": Injury.pick_reason(r),
		"fixture": index, "game_no": team_game_number(team, index),
		"opponent": _opponent_of(team, index), "period": period,
		"for_game": for_game,
		"initial": duration, "remaining": duration, "active": true,
	}
	(league_state()["injuries"] as Array).append(rec)
	return rec

## the type-3 injury events of a stored summary, each
## {side, roster, for_game, period}; `side` is the fixture-relative side.
static func injury_events(summary: PackedByteArray) -> Array:
	var out: Array = []
	for rec: PackedByteArray in Sim.summary_records(summary):
		if rec[0] == 3:
			# InfoPanel.announce_injury writes +1 for "out for the game" and
			# -1 (0xff) for "out for the period"; the signed byte is the
			# authoritative severity (show_penalty reads it the same way).
			# Comparing the raw byte against 0 would call both a game injury.
			out.append({"side": int(rec[1]), "roster": int(rec[2]),
				"for_game": Entity.to_s8(int(rec[3])) > 0, "period": int(rec[4])})
	return out

## the scratched roster indices of one team's line table (the +0x28 tail),
## exactly as record_result reads them
static func _scratched_set(t: Team) -> Dictionary:
	var out := {}
	var lt := Lines.line_table(t)
	for k in 8:
		if lt.size() > 0x28 + k and lt[0x28 + k] < 25:
			out[int(lt[0x28 + k])] = true
	return out

## finalise one completed fixture's league state exactly once: tick every
## active injury's recovery, create the new persistent injuries this fixture
## produced, then update the point streaks. A new injury does not tick on the
## fixture it was created in (recovery runs first), so a fresh injury is not
## immediately a game shorter.
func _finalize_fixture(index: int, injuries: Array, streak_points: Dictionary,
		fixture_teams: Array = [], rng: RandomNumberGenerator = null) -> void:
	var st := league_state()
	if (st["processed"] as Dictionary).has(index):
		return
	var playing := {}
	var men := {}                      # the players of both teams
	for t in fixture_teams:
		playing[int(t)] = true
		for r in 28:
			men[key_of(int(t), r)] = true
	for r: Dictionary in st["injuries"]:
		if not bool(r.get("active", false)):
			continue
		# the estimate is "games the player's team will play", so it only
		# advances on a fixture that team actually plays: an unrelated game
		# between two other teams never shortens an injury
		# (a traded player's team is the one he is in now, and the old one only when he is in none)
		var who := int(r.get("player", -1))
		if (who < 0 or not men.has(who)) and not (playing.has(int(r.get("team", -1))) and _team_of_key(who) < 0):
			continue
		var rem := Injury.recovery_step(int(r.get("remaining", 0)), state_rng())
		r["remaining"] = rem
		if rem <= 0:
			r["active"] = false
			r["remaining"] = 0
	# every announcement is assessed once (the processed guard above); the
	# announced severity picks the conditional table, and _create_injury keeps
	# the no-duplicate rule, so repeated events for a player cannot stack
	for ev: Dictionary in injuries:
		_create_injury(index, int(ev["team"]), int(ev["roster"]),
			int(ev.get("period", 0)), bool(ev.get("for_game", false)), rng)
	var streaks: Dictionary = st["streaks"]
	for k in streak_points:
		var cur := int(streaks.get(k, 0))
		streaks[k] = (cur + 1) if bool(streak_points[k]) else 0
	st["processed"][index] = true
	_state_changed = true

## finalise a human-played fixture: its game-end injuries (from the stored
## summary) and every dressed skater's point streak
func _finalize_from_sim(index: int, sim: Sim, rec: PackedByteArray) -> void:
	var injuries: Array = []
	for ev: Dictionary in injury_events(sim.summary_bytes()):
		injuries.append({"team": int(rec[2 + int(ev["side"])]), "roster": int(ev["roster"]),
			"period": int(ev["period"]), "for_game": bool(ev["for_game"])})
	var points: Dictionary = {}
	for side in 2:
		var team := int(rec[2 + side])
		var t: Team = sim.teams[side]
		# only the players dressed at the start of this match participate in
		# the streak update: a persistently injured or scratched player never
		# took a shift, so a missed game must not reset his streak. game_dressed
		# is the pre-game snapshot, so a player hurt during the game is still
		# here (he did play).
		for p: int in _dressed_skaters(t):
			var k := key_of(team, p)
			if k < 0:
				continue
			var pst: PackedInt32Array = t.player_stats[p]
			points[k] = int(pst[Team.ST_GOALS]) + int(pst[Team.ST_ASSISTS]) > 0
	_finalize_fixture(index, injuries, points, [int(rec[2]), int(rec[3])])

## finalise a simulated fixture: the fast model produces no injuries (there is
## no body check, fall or contact in the interval loop, so none is invented),
## but it still ticks the recovery and records the dressed skaters' streaks
func _finalize_sim_game(index: int, rec: PackedByteArray, dressed_sets: Array,
		goals: Array, assists: Array, generated: Array = []) -> void:
	if (league_state()["processed"] as Dictionary).has(index):
		return
	var injuries: Array = []
	for ev: Dictionary in generated:
		injuries.append({"team": int(rec[2 + int(ev["side"])]), "roster": int(ev["roster"]),
			"period": int(ev["period"]), "for_game": bool(ev["for_game"])})
	var points: Dictionary = {}
	for t in 2:
		var team := int(rec[2 + t])
		for p: int in dressed_sets[t]:
			var k := key_of(team, p)
			if k < 0:
				continue
			points[k] = int(goals[t][p]) + int(assists[t][p]) > 0
	_finalize_fixture(index, injuries, points, [int(rec[2]), int(rec[3])])

## every Custom fixture played (v2 leagues; otherwise the legacy flag stands)
func custom_complete() -> bool:
	if not has_custom_schedule():
		return season_over
	for i in custom_game_count():
		if not played(game(i)):
			return false
	return true

## Custom standings rows over the included teams for the hub standings page:
## [{team, gp, w, t, l, otl, gf, ga, p, adv, ppg, pp_pct, tsh, ppga, sh_pct,
## pim}] from the persisted team blocks (all zero at creation), sorted by
## points, wins, goals for, fewer goals against, then higher team first (the
## rank_teams tie order). OTL is always 0: played results never distinguish
## overtime losses, and none are invented. Ties count as ties; points are 2 per
## win, 1 per tie. The special-teams fields are the genuine accumulated team
## block values: +8 power-play goals, +0xa power-play chances (ADV, the sum of
## both sides' PP goals), +0xc power-play goals against and +0xe short-handed
## chances faced (TSH, the opponent's PP chances). pim is the genuine own total
## summed from the skater records (the block's +0x10 holds the opponents'
## minutes). pp_pct / sh_pct are the original per-mille rates
## (team_stats_screen, decomp_020171.c:1817/1830), -1 when the chance count is
## zero so the display shows "-" rather than a fabricated 0.
func custom_standings() -> Array:
	var teams := custom_teams()
	var list := teams.duplicate()
	_sort_by_points(list)
	var out := []
	var tbl: PackedByteArray = files.get("TEAMS", PackedByteArray())
	# the teams' own penalty minutes: the team block's +0x10 holds the
	# opponents' minutes (record_result:2933), so the genuine own total is the
	# sum of the team's skater records (SEASON.DB +0xc), consistent for both
	# human-played and simulated fixtures
	var own_pim: Dictionary = {}
	for e: Dictionary in custom_skater_stats():
		own_pim[int(e["team"])] = int(own_pim.get(int(e["team"]), 0)) + int(e["pim"])
	for t in list:
		var b: int = t * TEAM + 0x28
		var gp := 0
		var w := 0
		var l_ := 0
		var tt := 0
		var gf := 0
		var ga := 0
		var adv := 0
		var ppg := 0
		var tsh := 0
		var ppga := 0
		var pim := int(own_pim.get(t, 0))
		if b + 7 < tbl.size():
			gp = tbl[b]
			w = tbl[b + 1]
			l_ = tbl[b + 2]
			tt = tbl[b + 3]
			gf = tbl.decode_u16(b + 4)
			ga = tbl.decode_u16(b + 6)
		if b + 0x11 < tbl.size():
			ppg = tbl.decode_u16(b + 8)
			adv = tbl.decode_u16(b + 0xa)
			ppga = tbl.decode_u16(b + 0xc)
			tsh = tbl.decode_u16(b + 0xe)
		var pp_pct := -1
		if adv > 0:
			pp_pct = (ppg * 1000 + adv / 2) / adv
		var sh_pct := -1
		if tsh > 0:
			sh_pct = 1000 - (ppga * 1000 + tsh / 2) / tsh
		out.append({"team": t, "gp": gp, "w": w, "t": tt, "l": l_,
			"otl": 0, "gf": gf, "ga": ga, "p": w * 2 + tt,
			"adv": adv, "ppg": ppg, "pp_pct": pp_pct, "tsh": tsh,
			"ppga": ppga, "sh_pct": sh_pct, "pim": pim})
	return out

## the regular-season skater statistics of the included teams, one entry per
## rostered skater: {team, slot, key, name, gp, g, a, pim, p}. The engine
## already accumulates exactly these in SEASON.DB (regular block at KEY.DB
## +0x2c; play-off statistics live at +0x12 and are never read here), for both
## human-played (record_result) and simulated (sim_game) fixtures. Identity is
## the KEY.DB record behind the roster slot, so two players sharing a name stay
## separate and a traded player follows his own record, not the name.
func custom_skater_stats() -> Array:
	var out: Array = []
	var season: PackedByteArray = files.get("SEASON", PackedByteArray())
	var key_db: PackedByteArray = files.get("KEY", PackedByteArray())
	for t in custom_teams():
		for slot in 25:
			var k := key_of(t, slot)
			if k < 0 or k + 0x34 > key_db.size():
				continue
			var at := key_i32(k, 0x2c)
			if at < 0 or at + 0x12 > season.size():
				continue
			var rec := key_db.slice(k, k + 0x34)
			var first := Database.cstring(rec, 3, 16)
			var last := Database.cstring(rec, 0x13, 16)
			var g := _u16(season, at + 2)
			var a := _u16(season, at + 4)
			out.append({"team": t, "slot": slot, "key": k,
				"name": (first + " " + last).strip_edges(),
				"gp": _u16(season, at), "g": g, "a": a,
				"pim": _u16(season, at + 0xc), "p": g + a,
				"sog": _u16(season, at + 0xe), "pm": _s16(season, at + 0x10)})
	return out

## the regular-season goalie statistics of the included teams (or one team):
## {team, slot, key, name, gp, w, l, t, min, ga, sa, gaa, pct}. The record is
## the goalie block at KEY.DB +0x2c (regular season; the play-off block at
## +0x16 is never read here). Fields match season_record_result's writer.
func custom_goalie_stats(team := -1) -> Array:
	var out: Array = []
	var season: PackedByteArray = files.get("SEASON", PackedByteArray())
	var key_db: PackedByteArray = files.get("KEY", PackedByteArray())
	for t in custom_teams():
		if team >= 0 and t != team:
			continue
		for g in 3:
			var k := key_of(t, 25 + g)
			if k < 0 or k + 0x34 > key_db.size():
				continue
			var at := key_i32(k, 0x2c)
			if at < 0 or at + 0x16 > season.size():
				continue
			if _u16(season, at) == 0:
				continue
			var rec := key_db.slice(k, k + 0x34)
			var first := Database.cstring(rec, 3, 16)
			var last := Database.cstring(rec, 0x13, 16)
			var minutes := _u16(season, at + 0xc)
			var ga := _u16(season, at + 0xe)
			var sa := _u16(season, at + 0x12)
			out.append({"team": t, "slot": 25 + g, "key": k,
				"name": (first + " " + last).strip_edges(),
				"gp": _u16(season, at), "w": _u16(season, at + 2),
				"l": _u16(season, at + 4), "t": _u16(season, at + 6),
				"min": minutes, "ga": ga, "sa": sa,
				"gaa": (float(ga) / _u16(season, at)) if _u16(season, at) > 0 else 0,
				"pct": "%.3f" % ((sa - ga) / float(sa)) if sa > 0 else ".000"})
	return out

## one team's cumulative regular-season statistics, from the persisted TEAMS.DB
## team block and the skaters' SEASON.DB records: {gp, w, t, l, p, gf, ga, gd,
## shots_for, shots_pg, pim, pp_goals, pp_chances, pp_pct}. Shots for and PIM
## are summed from the team's skater records (both human-played and simulated
## fixtures accumulate them); the team block has the record and the power play.
func custom_team_stats(team: int) -> Dictionary:
	var tbl: PackedByteArray = files.get("TEAMS", PackedByteArray())
	var b := team * TEAM + 0x28
	var gp := 0
	var w := 0
	var l_ := 0
	var tt := 0
	var gf := 0
	var ga := 0
	var ppg := 0
	var ppc := 0
	if b + 7 < tbl.size():
		gp = tbl[b]
		w = tbl[b + 1]
		l_ = tbl[b + 2]
		tt = tbl[b + 3]
		gf = tbl.decode_u16(b + 4)
		ga = tbl.decode_u16(b + 6)
	if b + 0xc < tbl.size():
		ppg = tbl.decode_u16(b + 8)
		ppc = tbl.decode_u16(b + 0xa)
	var shots := 0
	var pim := 0
	for e: Dictionary in custom_skater_stats():
		if int(e["team"]) == team:
			shots += int(e["sog"])
			pim += int(e["pim"])
	return {"gp": gp, "w": w, "t": tt, "l": l_, "p": w * 2 + tt,
		"gf": gf, "ga": ga, "gd": gf - ga, "shots_for": shots,
		"shots_pg": (shots * 10 / gp) / 10.0 if gp > 0 else 0.0,
		"pim": pim, "pp_goals": ppg, "pp_chances": ppc,
		"pp_pct": (ppg * 100 / ppc) if ppc > 0 else 0}

## deterministic player order: the more points, then goals, then assists, then
## the lower (team, slot) identity — never the display name, so equal scorers
## keep a stable order across visits and reloads
func _sort_by_leader(a: Dictionary, b: Dictionary, field: String) -> bool:
	if int(a[field]) != int(b[field]):
		return int(a[field]) > int(b[field])
	if field == "p":
		if int(a["g"]) != int(b["g"]):
			return int(a["g"]) > int(b["g"])
		if int(a["a"]) != int(b["a"]):
			return int(a["a"]) > int(b["a"])
	return _player_id(a) < _player_id(b)

func _player_id(e: Dictionary) -> int:
	return int(e["team"]) * 25 + int(e["slot"])

## the top regular-season scorers (goals + assists) with at least one point,
## sorted by points, goals, assists and identity, capped at `limit`
func custom_top_scorers(limit := 50) -> Array:
	var list: Array = []
	for e in custom_skater_stats():
		if int(e["p"]) > 0:
			list.append(e)
	list.sort_custom(func(x: Dictionary, y: Dictionary) -> bool: return _sort_by_leader(x, y, "p"))
	if list.size() > limit:
		list.resize(limit)
	return list

## the all-teams skater leaderboard for one Player Stats column (`field`: g, a,
## p, sog, pim, pm, pct or ps the current point streak), top `limit` across
## every included team. Goals,
## assists, points, shots on goal and penalty minutes require a positive value
## (as the original leader sorts do). Plus/minus and shooting % require the
## original minimum-games rule (the player played at least 80% of his team's
## games; decomp_020171.c:3145/3212) and shooting % also needs a shot on goal —
## so a zero-shot player or a part-season call-up is never shown as a leader.
## The order is deterministic: the value (descending by default, ascending when
## `ascending` is set, e.g. the worst plus/minus first), then more goals, then
## assists, then the lower (team, slot) identity. `value` is the raw sort key
## (the shooting % is the original per-mille `G*1000/SOG`).
func custom_skater_leaders(field := "p", limit := 50, ascending := false) -> Array:
	var team_gp: Dictionary = {}
	for e: Dictionary in custom_standings():
		team_gp[int(e["team"])] = int(e["gp"])
	var list: Array = []
	for e: Dictionary in custom_skater_stats():
		var value := 0
		match field:
			"g":
				value = int(e["g"])
				if value <= 0:
					continue
			"a":
				value = int(e["a"])
				if value <= 0:
					continue
			"p":
				value = int(e["p"])
				if value <= 0:
					continue
			"sog":
				value = int(e["sog"])
				if value <= 0:
					continue
			"pim":
				value = int(e["pim"])
				if value <= 0:
					continue
			"pm":
				if not _leader_min_games(e, team_gp):
					continue
				value = int(e["pm"])
			"gp":
				# the cumulative appearance count (SEASON.DB, written from the
				# pre-game dressed snapshot by both match paths)
				value = int(e["gp"])
				if value <= 0:
					continue
			"pct":
				var sog := int(e["sog"])
				if sog <= 0 or not _leader_min_games(e, team_gp):
					continue
				value = (int(e["g"]) * 1000 + sog / 2) / sog
			"ps":
				# the current consecutive-game point streak (0 never leads)
				value = player_streak(int(e["key"]))
				if value <= 0:
					continue
			_:
				value = int(e["p"])
				if value <= 0:
					continue
		var d: Dictionary = e.duplicate()
		d["value"] = value
		list.append(d)
	list.sort_custom(func(x: Dictionary, y: Dictionary) -> bool: return _sort_leader_value(x, y, ascending))
	if list.size() > limit:
		list.resize(limit)
	return list

## the original minimum-games qualification for the plus/minus and shooting %
## leader sorts: the player must have played at least 80% of his team's games
## (and the team must have played at least one)
static func _leader_min_games(e: Dictionary, team_gp: Dictionary) -> bool:
	var gp := int(e["gp"])
	if gp <= 0:
		return false
	var tgp := int(team_gp.get(int(e["team"]), 0))
	if tgp <= 0:
		return false
	return (gp * 100) / tgp >= 80

## the all-teams leaderboard order: value, then goals, then assists, then id
func _sort_leader_value(a: Dictionary, b: Dictionary, ascending := false) -> bool:
	if int(a["value"]) != int(b["value"]):
		return int(a["value"]) < int(b["value"]) if ascending else int(a["value"]) > int(b["value"])
	if int(a["g"]) != int(b["g"]):
		return int(a["g"]) > int(b["g"])
	if int(a["a"]) != int(b["a"]):
		return int(a["a"]) > int(b["a"])
	return _player_id(a) < _player_id(b)

## the regular-season penalty leaders (accumulated PIM, real minutes, not
## penalty counts) with at least one minute, sorted by minutes then identity,
## capped at `limit`
func custom_penalty_leaders(limit := 50) -> Array:
	var list: Array = []
	for e in custom_skater_stats():
		if int(e["pim"]) > 0:
			list.append(e)
	list.sort_custom(func(x: Dictionary, y: Dictionary) -> bool: return _sort_by_leader(x, y, "pim"))
	if list.size() > limit:
		list.resize(limit)
	return list

## the all-teams goalie leaderboard for one Player Stats goalie column
## (`field`: gp, min, gaa, w, l, t, ga, sa or pct), top `limit` across every
## included team. Goals against average and goals against sort ascending (fewer
## is better); every other column descending. Ties break on more games played,
## then the lower (team, slot) identity, so the order is deterministic and never
## depends on the display name. `value` is the raw sort key (save % is the
## original per-mille (SA-GA)*1000/SA, 0 with no shot against). The goalie
## records already exclude anyone who never played (custom_goalie_stats).
func custom_goalie_leaders(field := "w", limit := 50) -> Array:
	var list: Array = []
	for e: Dictionary in custom_goalie_stats():
		var sa := int(e["sa"])
		var value := 0
		match field:
			"gp":
				value = int(e["gp"])
			"min":
				value = int(e["min"])
			"gaa":
				var gp := int(e["gp"])
				value = (int(e["ga"]) * 100 + gp / 2) / gp if gp > 0 else 0
			"w":
				value = int(e["w"])
			"l":
				value = int(e["l"])
			"t":
				value = int(e["t"])
			"ga":
				value = int(e["ga"])
			"sa":
				value = sa
			"pct":
				value = (sa - int(e["ga"])) * 1000 / sa if sa > 0 else 0
			_:
				value = int(e["w"])
		var d: Dictionary = e.duplicate()
		d["value"] = value
		list.append(d)
	list.sort_custom(func(x: Dictionary, y: Dictionary) -> bool: return _sort_goalie_leader(x, y, field))
	if list.size() > limit:
		list.resize(limit)
	return list

## the goalie leaderboard order: the category value (ascending for the
## goals-against columns, descending otherwise), then more games played, then
## the lower (team, slot) identity
func _sort_goalie_leader(a: Dictionary, b: Dictionary, field: String) -> bool:
	var asc := field == "gaa" or field == "ga"
	if int(a["value"]) != int(b["value"]):
		return int(a["value"]) < int(b["value"]) if asc else int(a["value"]) > int(b["value"])
	if int(a["gp"]) != int(b["gp"]):
		return int(a["gp"]) > int(b["gp"])
	return _player_id(a) < _player_id(b)

# ---------------------------------------------------------------------------------------------
# Custom League per-fixture game summaries: a genuine GSUMMARY.DB block (goals
# with their scorers, assists, times and flags; penalties; per-period shots) is
# kept for every human-played fixture under DIR/SUMMARY/<index>.DB. The fast
# statistical simulation (sim_game) records no events, so its fixtures have no
# summary and none is invented. The sidecar never touches the seven saved
# databases, so the league save format is unchanged; the bytes can later feed a
# game-detail page or richer statistics without a migration.
# ---------------------------------------------------------------------------------------------

## the directory holding the per-fixture summaries
func summary_dir() -> String:
	return dir.path_join("SUMMARY")

## keep a fixture's summary when it carries at least one event (a lone trailer
## is not stored); the next save writes it. Returns whether anything was kept.
func store_custom_summary(index: int, data: PackedByteArray) -> bool:
	if dir == "":
		return false   # a bare (undirectoried) league keeps nothing on disk
	if data.size() <= 22 or data.decode_u16(5) <= 1:
		return false
	_sidecars["SUMMARY/%d.DB" % index] = data
	return true

## the recorded summary of a fixture (an empty array when it has none)
func custom_game_summary(index: int) -> PackedByteArray:
	return _sidecar(summary_dir().path_join("%d.DB" % index))

# ---------------------------------------------------------------------------------------------
# Custom League per-fixture team-statistics snapshots: the twelve team
# statistics of a fixture are kept under DIR/STATS/<index>.STS (a stored
# Variant) so the cumulative Team Statistics page can aggregate them. A
# human-played fixture's snapshot is complete (ext true: its Team carries
# every statistic); the fast simulation records only what it genuinely
# generates (goals, shots, power play and penalties, ext false) and the rest
# stays unavailable rather than invented. The sidecar never touches the seven
# saved databases, so older saves simply have no snapshots and fall back to
# the persisted team blocks.
# ---------------------------------------------------------------------------------------------

const FSTAT_KEYS := ["goals", "shots", "one_timers", "pp_goals", "power_plays",
	"pp_time", "pp_shots", "penalty_count", "penalty_minutes", "faceoffs_won",
	"offensive_faceoffs", "hits", "zone_time", "passes", "passes_completed"]

func stats_dir() -> String:
	return dir.path_join("STATS")

func fixture_stats_path(index: int) -> String:
	return stats_dir().path_join("%d.STS" % index)

func store_fixture_stats(index: int, home: Dictionary, away: Dictionary) -> void:
	if dir == "":
		return   # a bare (undirectoried) league keeps nothing on disk
	_sidecars["STATS/%d.STS" % index] = _var_file({"home": home, "away": away})

func custom_fixture_stats(index: int) -> Dictionary:
	var v = _var_of(_sidecar(fixture_stats_path(index)))
	if typeof(v) != TYPE_DICTIONARY or not v.has("home") or not v.has("away"):
		return {}
	return v

## the statistics the fast simulation genuinely accumulates per fixture. The
## other six rows of the twelve Game Statistics rows — one timers, faceoffs won,
## offensive faceoffs won, body checks, attack-zone time and passing — have no
## event in the interval-driven model (no puck, no pass, no faceoff, no contact,
## no zone clock) and stay unavailable rather than a fabricated zero. Games
## actually played on the ice record all twelve: the same increments in AI,
## PuckLogic and Rules feed record_result and the fixture snapshot.
const SIM_STAT_KEYS := ["goals", "shots", "pp_goals", "power_plays",
	"penalty_count", "penalty_minutes"]

## the simulator's genuine per-fixture statistics from the event loop: the
## legacy six plus the power-play minutes and shots the interval-driven penalty
## overlap now derives (the 0.5-min-per-period mode excepted, where the whole
## game is one interval and the derived time is approximate). Snapshots written
## before this addition keep the legacy list in their "known" array, so an old
## save still reports those two rows unavailable rather than as a fake zero.
const SIM_STAT_KEYS_V2 := ["goals", "shots", "pp_goals", "power_plays",
	"pp_time", "pp_shots", "penalty_count", "penalty_minutes"]

static func _blank_snapshot() -> Dictionary:
	var d := {}
	for k in FSTAT_KEYS:
		d[k] = 0
	d["ext"] = false
	d["known"] = []
	return d

## the keys a snapshot actually carries a genuine value for. An explicit
## "known" list wins; otherwise the legacy ext flag means every row (a
## human-played fixture) and its absence means the simulated subset.
static func _snapshot_known(d: Dictionary) -> Array:
	if d.has("known"):
		return d["known"]
	if bool(d.get("ext", false)):
		return FSTAT_KEYS
	return SIM_STAT_KEYS

## the skaters actually dressed for a match: the pre-game snapshot taken by
## Sim.new_game after count_dressed_players replaced unavailable skaters. The
## live line table is not a valid source: an injury during the game rewrites
## it (pick_player_for_position), which used to erase that appearance. A
## Team built outside a match (tests, legacy saves) has no snapshot and falls
## back to its current line table.
static func _dressed_skaters(t: Team) -> Dictionary:
	if not t.game_dressed.is_empty():
		return t.game_dressed
	return Lines.dressed_skaters(t)

## the per-skater line of a fixture: one entry per roster slot with the game's
## goals, assists, penalty minutes, power-play and short-handed goals and shots
## on goal (the eight-field Team.player_stats record), plus `gp` (1 when the
## skater was dressed for this match, 0 otherwise). This is the appearance
## record cumulative GP counts: a zero-point dressed game still counts.
static func _skaters_from_team(t: Team) -> Array:
	var dressed := _dressed_skaters(t)
	var out: Array = []
	for r in 25:
		var st: PackedInt32Array = t.player_stats[r]
		out.append({"slot": r, "g": int(st[Team.ST_GOALS]), "a": int(st[Team.ST_ASSISTS]),
			"pim": int(st[Team.ST_PIM]), "pm": int(st[Team.ST_PLUS_MINUS]),
			"ppg": int(st[Team.ST_PPG]), "shg": int(st[Team.ST_SHG]),
			"sog": int(st[Team.ST_SHOTS]), "gp": 1 if dressed.has(r) else 0})
	return out

## the per-goalie line of a fixture: one entry per goalie slot with the game's
## ice time in seconds, shots against and goals against (Team.goalie_stats).
## The stored "min" key keeps the seconds the live engine records
## (sim/Sim.gd:1066); the Player Stats screen divides by 60 to show minutes.
static func _goalies_from_team(t: Team) -> Array:
	var out: Array = []
	for g in 3:
		var gs: PackedInt32Array = t.goalie_stats[g]
		out.append({"slot": 25 + g, "min": int(gs[0]) if gs.size() > 0 else 0,
			"sa": int(gs[1]) if gs.size() > 1 else 0,
			"ga": int(gs[2]) if gs.size() > 2 else 0})
	return out

## the snapshot of one team of a human-played fixture: every statistic the
## simulation screen shows was genuinely accumulated during the match (ext),
## plus the per-skater and per-goalie lines the Player Stats screen renders
static func _snapshot_from_team(t: Team) -> Dictionary:
	return {"goals": t.goals, "shots": t.shots, "one_timers": t.one_timers,
		"pp_goals": t.pp_goals, "power_plays": t.power_plays, "pp_time": t.pp_time,
		"pp_shots": t.pp_shots, "penalty_count": t.penalty_count,
		"penalty_minutes": t.penalty_minutes, "faceoffs_won": t.faceoffs_won,
		"offensive_faceoffs": t.offensive_faceoffs, "hits": t.hits,
		"zone_time": t.zone_time, "passes": t.passes,
		"passes_completed": t.passes_completed, "ext": true, "known": FSTAT_KEYS,
		"skaters": _skaters_from_team(t), "goalies": _goalies_from_team(t)}

## stamp every skater line of a snapshot with that slot's stable KEY.DB offset
## (the fixture-team id is required: the snapshot itself is league-agnostic)
func _add_skater_keys(snap: Dictionary, team: int) -> void:
	for e: Dictionary in snap.get("skaters", []):
		var slot := int(e["slot"])
		e["key"] = key_of(team, slot) if slot >= 0 and slot < 25 else -1

## the same stamping for the simulation's own skater lines (built statically,
## so the identity is injected here where the league and fixture team are known)
func _add_sim_skater_keys(skaters: Array, team: int) -> void:
	for e: Dictionary in skaters:
		var slot := int(e["slot"])
		e["key"] = key_of(team, slot) if slot >= 0 and slot < 25 else -1

## cumulative regular-season games played by stable player identity over the
## completed fixtures: {KEY.DB offset -> count}. A line counts only when its
## stored `gp` is nonzero (a dressed skater, whether or not he scored); a line
## from a fixture stored before the appearance flag existed has no `gp` and is
## counted (best effort; those snapshots cannot distinguish scratches, and
## treating them as appearances is the only choice that still credits a
## zero-point game). A legacy line without a stamped key is attributed to the
## current occupant of its slot on that fixture's team (the same documented
## fallback the preview uses). Unplayed fixtures are skipped by `played`.
func gp_by_key() -> Dictionary:
	var out := {}
	for i in custom_game_count():
		var rec := game(i)
		if not played(rec):
			continue
		var st := custom_fixture_stats(i)
		if st.is_empty():
			continue
		for side in 2:
			var team := int(rec[2 + side])
			var fill: Dictionary = st["home"] if side == 0 else st["away"]
			for e: Dictionary in fill.get("skaters", []):
				if not bool(e.get("gp", true)):
					continue
				var k := int(e.get("key", -1))
				if k < 0:
					var slot := int(e.get("slot", -1))
					k = key_of(team, slot) if slot >= 0 and slot < 25 else -1
				if k >= 0:
					out[k] = int(out.get(k, 0)) + 1
	return out

## before a Custom AI-vs-AI fixture, replace persistently injured players in
## this fixture's copy of a team's line table, mirroring the interactive
## match (Sim.set_teams marks them unavailable and Lines.count_dressed_players
## puts an eligible skater in their place). The local buffer is the simulation
## copy, so only this fixture changes; the saved TEAMS.DB is untouched.
## Skaters come from the healthy, non-scratched roster; a goalie may be called
## up from the scratches, as lineup_set_goalies does for the starter. The
## roster is unchanged; only the line table entries move.
## Reconcile one 0x30 line table (regular forward/defence slots, both special
## teams, the extra slots and the goalies) against `team`'s currently injured
## players. Pure: returns a copy, keeps every healthy assignment, replaces only
## an injured player's slots and is idempotent. A short roster repeats an
## already-dressed healthy skater rather than leaving the injured one in place.
func reconcile_line_table(team: int, table: PackedByteArray) -> PackedByteArray:
	var lt := table.duplicate()
	lt.resize(0x30)
	var injured := {}
	for r in injured_list(team):
		injured[int(r)] = true
	if injured.is_empty():
		return lt
	var scratched := {}
	for k in 8:
		var s := int(lt[0x28 + k])
		if s < 25:
			scratched[s] = true
	var used := {}
	for off in range(0, 0x24):
		var p := int(lt[off])
		if p < 25:
			used[p] = true
	for off in [0x26, 0x27]:
		var p := int(lt[off])
		if p < 25:
			used[p] = true
	for r: int in injured:
		if r >= 25 or not used.has(r):
			continue
		var sub := -1
		for cand in 25:
			if injured.has(cand) or scratched.has(cand) or key_of(team, cand) < 0:
				continue
			if not used.has(cand):
				sub = cand
				break
		if sub < 0:
			for cand in 25:
				if not injured.has(cand) and not scratched.has(cand) and key_of(team, cand) >= 0:
					sub = cand
					break
		if sub < 0:
			continue
		for off in range(0, 0x24):
			if int(lt[off]) == r:
				lt[off] = sub
		for off in [0x26, 0x27]:
			if int(lt[off]) == r:
				lt[off] = sub
		used.erase(r)
		used[sub] = true
		# keep the unavailable player in the scratch pool: the editors build
		# their candidate list from the 0x30 line table, so dropping him here
		# would leave him unselectable even after the injury clears. An empty
		# tail slot is preferred; a full tail gives up one healthy scratch.
		var in_tail := false
		for k in 8:
			if int(lt[0x28 + k]) == r:
				in_tail = true
				break
		if not in_tail:
			var tail_slot := 7
			for k in 8:
				if int(lt[0x28 + k]) >= 28:
					tail_slot = k
					break
			lt[0x28 + tail_slot] = r
	# goalies: an injured starter/backup is replaced by the first healthy one
	var goalies: Array = []
	for g in range(25, 28):
		if not injured.has(g) and key_of(team, g) >= 0:
			goalies.append(g)
	if not goalies.is_empty():
		var start := int(lt[0x24])
		if injured.has(start) or start < 25 or start > 27:
			lt[0x24] = int(goalies[0])
		var backup := int(lt[0x25])
		if injured.has(backup) or backup < 25 or backup > 27 or backup == int(lt[0x24]):
			var pick := int(goalies[0])
			for g: int in goalies:
				if g != int(lt[0x24]):
					pick = g
					break
			lt[0x25] = pick
	return lt

func _ai_fixture_lineup(teams: PackedByteArray, team: int) -> PackedByteArray:
	var base := team_rec(team) + 0xbc
	var lt := teams.slice(base, base + 0x30)
	lt = reconcile_line_table(team, lt)
	for k in 0x30:
		teams[base + k] = lt[k]
	return teams

## one team's cumulative regular-season totals over its completed fixtures and
## the aggregate of its opponents: {gp, ext, for, against, known_for,
## known_against}. Every fixture's genuine values are summed; `known_for` /
## `known_against` record, per statistic key, whether any contributing fixture
## actually supplied it, so a simulated-only fixture leaves the rows it never
## modelled unavailable while a human fixture's rows still show through. `ext`
## is true only when every key is known on both sides (the legacy callers).
func custom_team_totals(team: int) -> Dictionary:
	var sfor := _blank_snapshot()
	var sag := _blank_snapshot()
	var kfor: Dictionary = {}
	var kag: Dictionary = {}
	for k in FSTAT_KEYS:
		kfor[k] = false
		kag[k] = false
	var gp := 0
	for i in custom_game_count():
		var rec := game(i)
		if not played(rec) or (rec[2] != team and rec[3] != team):
			continue
		var st := custom_fixture_stats(i)
		if st.is_empty():
			continue
		gp += 1
		var mine: Dictionary = st["home"] if rec[2] == team else st["away"]
		var theirs: Dictionary = st["away"] if rec[2] == team else st["home"]
		var mk := _snapshot_known(mine)
		var tk := _snapshot_known(theirs)
		for k in FSTAT_KEYS:
			if k in mk:
				kfor[k] = true
			if k in tk:
				kag[k] = true
			sfor[k] += int(mine.get(k, 0))
			sag[k] += int(theirs.get(k, 0))
	if gp == 0:
		return _legacy_team_totals(team)
	var ext := true
	for k in FSTAT_KEYS:
		if not bool(kfor[k]) or not bool(kag[k]):
			ext = false
	sfor.erase("ext")
	sfor.erase("known")
	sag.erase("ext")
	sag.erase("known")
	return {"gp": gp, "ext": ext, "for": sfor, "against": sag,
		"known_for": kfor, "known_against": kag}

## the fallback for a league saved before the snapshots: only the persisted
## team-block totals (goals for, shots for, power play, penalty minutes; goals
## against) are available; the rest is left zero and marked unavailable.
func _legacy_team_totals(team: int) -> Dictionary:
	var s := custom_team_stats(team)
	var sfor := _blank_snapshot()
	var sag := _blank_snapshot()
	var kfor: Dictionary = {}
	var kag: Dictionary = {}
	for k in FSTAT_KEYS:
		kfor[k] = false
		kag[k] = false
	sfor["goals"] = int(s["gf"])
	sfor["shots"] = int(s["shots_for"])
	sfor["pp_goals"] = int(s["pp_goals"])
	sfor["power_plays"] = int(s["pp_chances"])
	sfor["penalty_minutes"] = int(s["pim"])
	sag["goals"] = int(s["ga"])
	for k in ["goals", "shots", "pp_goals", "power_plays", "penalty_minutes"]:
		kfor[k] = true
	kag["goals"] = true
	sfor.erase("ext")
	sfor.erase("known")
	sag.erase("ext")
	sag.erase("known")
	return {"gp": int(s["gp"]), "ext": false, "for": sfor, "against": sag,
		"known_for": kfor, "known_against": kag}

## a synthetic Team carrying one league team's cumulative regular-season player
## statistics, built from the persisted SEASON.DB records (identity is the
## KEY.DB record behind each slot) so the in-game Player Stats screen renders
## it unchanged. Never fabricates: a slot without a record stays empty.
func custom_team_roster(team: int) -> Team:
	var t := _roster_shell(team)
	if t.info == null:
		return t
	for e: Dictionary in custom_skater_stats():
		if int(e["team"]) != team:
			continue
		var slot := int(e["slot"])
		if slot < 0 or slot >= 25:
			continue
		var st: PackedInt32Array = t.player_stats[slot]
		st[Team.ST_GOALS] = int(e["g"])
		st[Team.ST_ASSISTS] = int(e["a"])
		st[Team.ST_PIM] = int(e["pim"])
		st[Team.ST_PLUS_MINUS] = int(e["pm"])
		st[Team.ST_SHOTS] = int(e["sog"])
	t.goalie_gp = PackedInt32Array([0, 0, 0])
	t.goalie_wlt = []
	for i in 3:
		t.goalie_wlt.append(PackedInt32Array([0, 0, 0]))
	for e: Dictionary in custom_goalie_stats(team):
		var slot := int(e["slot"])
		if slot < 25 or slot >= 28:
			continue
		t.goalie_stats[slot - 25] = PackedInt32Array([int(e["min"]) * 60, int(e["sa"]), int(e["ga"])])
		t.goalie_gp[slot - 25] = int(e["gp"])
		t.goalie_wlt[slot - 25] = PackedInt32Array([int(e["w"]), int(e["l"]), int(e["t"])])
	return t

## an empty Team carrying the league team's real roster (names, numbers and
## which slots exist) so the in-game screens render it unchanged; the caller
## fills the statistics
func _roster_shell(team: int) -> Team:
	var t := Team.new(team)
	var dbo := Database.open(files.get("TEAMS", PackedByteArray()),
		files.get("KEY", PackedByteArray()), PackedByteArray())
	if dbo == null:
		return t
	var info := dbo.load_team(team)
	if info == null:
		return t
	t.info = info
	t.title_name = info.name
	t.title_abbrev = info.abbrev
	for r in 28:
		t.roster_status[r] = 3 if Lines.roster_exists(t, r) else 0
		var p: Database.Player = info.player(r)
		t.numbers[r] = p.number if p != null else 0
		t.first_names[r] = p.first if p != null else ""
		t.last_names[r] = p.last if p != null else ""
	return t

## one side of a completed fixture as a Team, for the in-game Game Statistics
## and Player Stats screens: the fixture's own team-statistics snapshot (the
## twelve rows, with unavailable rows left unset) and its per-skater/per-goalie
## lines. Identity is the fixture's participating team (rec[2] home, rec[3]
## away); nothing from another fixture is ever read.
func custom_fixture_team(index: int, side: int) -> Team:
	var rec := game(index)
	var team := int(rec[2 + (side & 1)])
	var st := custom_fixture_stats(index)
	var fill: Dictionary = {}
	if not st.is_empty():
		fill = st["home"] if side == 0 else st["away"]
	var t := _roster_shell(team)
	if not fill.is_empty():
		_apply_fixture_stats(t, fill)
		for e: Dictionary in fill.get("skaters", []):
			var slot := int(e["slot"])
			if slot < 0 or slot >= 25:
				continue
			var ps: PackedInt32Array = t.player_stats[slot]
			ps[Team.ST_GOALS] = int(e["g"])
			ps[Team.ST_ASSISTS] = int(e["a"])
			ps[Team.ST_PIM] = int(e["pim"])
			ps[Team.ST_PLUS_MINUS] = int(e.get("pm", 0))
			ps[Team.ST_PPG] = int(e["ppg"])
			ps[Team.ST_SHG] = int(e["shg"])
			ps[Team.ST_SHOTS] = int(e["sog"])
		for e: Dictionary in fill.get("goalies", []):
			var slot := int(e["slot"])
			if slot < 25 or slot >= 28:
				continue
			t.goalie_stats[slot - 25] = PackedInt32Array([int(e["min"]), int(e["sa"]), int(e["ga"])])
	return t

## copy a fixture snapshot's twelve team statistics onto a Team for the in-game
## Game Statistics screen (the same field ordering as _apply_team_totals)
static func _apply_fixture_stats(t: Team, d: Dictionary) -> void:
	t.goals = int(d.get("goals", 0))
	t.shots = int(d.get("shots", 0))
	t.one_timers = int(d.get("one_timers", 0))
	t.pp_goals = int(d.get("pp_goals", 0))
	t.power_plays = int(d.get("power_plays", 0))
	t.pp_time = int(d.get("pp_time", 0))
	t.pp_shots = int(d.get("pp_shots", 0))
	t.penalty_count = int(d.get("penalty_count", 0))
	t.penalty_minutes = int(d.get("penalty_minutes", 0))
	t.faceoffs_won = int(d.get("faceoffs_won", 0))
	t.offensive_faceoffs = int(d.get("offensive_faceoffs", 0))
	t.hits = int(d.get("hits", 0))
	t.zone_time = int(d.get("zone_time", 0))
	t.passes = int(d.get("passes", 0))
	t.passes_completed = int(d.get("passes_completed", 0))

## the played custom fixtures with their recorded score and whether a genuine
## event summary is on file (never claimed for simulated fixtures)
func custom_played_games() -> Array:
	var out: Array = []
	for i in custom_game_count():
		var rec := game(i)
		if not played(rec):
			continue
		out.append({"index": i, "home": rec[2], "away": rec[3],
			"home_goals": rec[4], "away_goals": rec[5],
			"summary": not custom_game_summary(i).is_empty()})
	return out

# ---------------------------------------------------------------------------------------------
# Custom League play-offs: the seeded bracket over the configured qualifiers,
# laid out in the engine's fixed 15-series table (see MAX_PLAYOFF_TEAMS). The
# series reuse the original machinery (set_series, series_winner, series_count,
# the SCHEDULE play-off region); only the bracketing is generic, so a field of
# 2..16 advances through the standard highest-vs-lowest tree with byes.
# ---------------------------------------------------------------------------------------------

static func next_pow2(n: int) -> int:
	var p := 1
	while p < n:
		p *= 2
	return p

static func log2_int(n: int) -> int:
	var k := 0
	var p := 1
	while p < n:
		p *= 2
		k += 1
	return k

## the 1-based seed sitting in each bracket leaf, in standard order (the
## doubling layout: 8 -> [1, 8, 4, 5, 2, 7, 3, 6]); adjacent leaves meet, so
## winners pair 1-8 vs 4-5 and 2-7 vs 3-6 in the next round
static func playoff_order(b: int) -> Array:
	var order: Array = [1]
	while order.size() < b:
		var nxt: Array = []
		var top := order.size() * 2 + 1
		for s in order:
			nxt.append(s)
			nxt.append(top - s)
		order = nxt
	return order

## the series index span of bracket round `r`: [first_series, count]
static func round_span(b: int, r: int) -> Array:
	var s := 0
	var cnt := b / 2
	for i in r:
		s += cnt
		cnt /= 2
	return [s, cnt]

## games per play-off series: the configured best-of, reduced as needed so the
## whole bracket fits the engine's fixed table (see MAX_PLAYOFF_TEAMS)
func custom_series_length() -> int:
	var series := maxi(custom_playoff_teams() - 1, 1)
	var n := series_length()
	if n <= 0:
		n = 1
	n = mini(n, maxi(PLAYOFF_GAME_SLOTS / series, 1))
	if n % 2 == 0:
		n -= 1
	return maxi(n, 1)

func playoffs_started() -> bool:
	if not has_custom_schedule():
		return false
	for i in range(season_games(), all_games()):
		var r := game(i)
		if r[2] != 0xff and r[3] != 0xff:
			return true
	return false

## which series of the play-offs is the final: the last of 15, or of a custom league's smaller bracket
func final_series() -> int:
	return next_pow2(custom_playoff_teams()) - 2 if has_custom_schedule() else 14

## what the announcer calls a play-off game: [Speech.playoff_round's conference, its round]. A custom league
## has one table for all, so only its final has a name of the original's: [0, 0] for the rounds before
func round_said(index: int, home: int, away: int) -> Array:
	if has_custom_schedule():
		return [3, 3] if (index - season_games()) / 7 == final_series() else [0, 0]
	return [Speech.playoff_conference(home, away), Speech.playoff_game_round(index)]

## the Cup champion, -1 while the final is undecided
func custom_playoff_champion() -> int:
	if not playoffs_started():
		return -1
	return custom_series_winner(_playoffs(), final_series(), custom_series_length())

func playoffs_over() -> bool:
	return custom_playoff_champion() >= 0

## games won by each side of a series (for the tree): [wins A, wins B]
static func custom_series_wins(po: PackedByteArray, s: int) -> Array:
	var a: int = po[s * 42 + 2]
	var c: int = po[s * 42 + 3]
	var wa := 0
	var wb := 0
	for g in 7:
		var base := (s * 7 + g) * 6
		if po[base] == 0xff or po[base + 4] == 0xff or po[base + 5] == 0xff:
			continue
		var w: int = po[base + 2] if po[base + 4] > po[base + 5] else po[base + 3]
		if w == a:
			wa += 1
		elif w == c:
			wb += 1
	return [wa, wb]

## the winner of a series, resolving byes (a one-team series is already won)
static func custom_series_winner(po: PackedByteArray, s: int, n: int) -> int:
	var a: int = po[s * 42 + 2]
	var b: int = po[s * 42 + 3]
	if a >= MAX_TEAMS:
		return b if b < MAX_TEAMS else -1
	if b >= MAX_TEAMS:
		return a
	return series_winner(po, s, n)

## the qualifying teams in final-standings order (best first), the seeding
## source; standings are frozen once the regular season is complete
func custom_qualifiers() -> Array:
	var out: Array = []
	for e in custom_standings():
		out.append(int((e as Dictionary)["team"]))
	var q := custom_playoff_teams()
	return out.slice(0, mini(q, out.size()))

func _seed_rank(quals: Array, team: int) -> int:
	var at := quals.find(team)
	return at + 1 if at >= 0 else 999

## a round has at least one seeded series (it has been built)
func _round_built(po: PackedByteArray, b: int, r: int, _n: int) -> bool:
	var span := round_span(b, r)
	for k in int(span[1]):
		var s := int(span[0]) + k
		if po[s * 42 + 2] != 0xff or po[s * 42 + 3] != 0xff:
			return true
	return false

## a round is decided when it has been built and every real series in it has a
## winner; a round that is still empty (not built yet) is not decided
func _round_decided(po: PackedByteArray, b: int, r: int, n: int) -> bool:
	var span := round_span(b, r)
	var any := false
	for k in int(span[1]):
		var s := int(span[0]) + k
		var a: int = po[s * 42 + 2]
		var c: int = po[s * 42 + 3]
		if a >= MAX_TEAMS and c >= MAX_TEAMS:
			continue
		any = true
		if custom_series_winner(po, s, n) < 0:
			return false
	return any

## simulate a CPU series to its decision, trimming the games it did not need
func _sim_series(po: PackedByteArray, s: int, a: int, c: int, n: int, career: PackedByteArray) -> void:
	var need := n / 2 + 1
	var wins := {}
	for g in n:
		if wins.get(a, 0) == need or wins.get(c, 0) == need:
			for k in 6:
				po[(s * 7 + g) * 6 + k] = 0xff
			continue
		var base := (s * 7 + g) * 6
		if po[base + 4] == 0xff:
			_store_playoffs(po)
			sim_game(season_games() + s * 7 + g, career)
			var rec := game(season_games() + s * 7 + g)
			po[base + 4] = rec[4]
			po[base + 5] = rec[5]
		var w: int = po[base + 2] if po[base + 4] > po[base + 5] else po[base + 3]
		wins[w] = wins.get(w, 0) + 1

## build bracket round `r` (>= 1) from the winners of round r-1: adjacent
## series' winners meet, the better seed at home
func _build_custom_round(po: PackedByteArray, b: int, r: int, n: int) -> void:
	var prev := round_span(b, r - 1)
	var span := round_span(b, r)
	var quals := custom_qualifiers()
	for k in int(span[1]):
		var w0 := custom_series_winner(po, int(prev[0]) + 2 * k, n)
		var w1 := custom_series_winner(po, int(prev[0]) + 2 * k + 1, n)
		if w0 < 0 or w1 < 0:
			continue
		var hi := w0 if _seed_rank(quals, w0) < _seed_rank(quals, w1) else w1
		var lo := w1 if hi == w0 else w0
		var s := int(span[0]) + k
		set_series(po, s, hi, lo, n)
		for g in n:
			var dt := normalize_date(4, 1 + g * 2 + r * 8)
			po[(s * 7 + g) * 6] = dt.x
			po[(s * 7 + g) * 6 + 1] = dt.y

## is the controller team still in the bracket (no decided series lost)?
func _controller_alive(po: PackedByteArray, b: int, controller: int, n: int) -> bool:
	for s in b - 1:
		var a: int = po[s * 42 + 2]
		var c: int = po[s * 42 + 3]
		if a != controller and c != controller:
			continue
		var w := custom_series_winner(po, s, n)
		if w >= 0 and w != controller:
			return false
	return true

## seed the first round from the final standings: the configured qualifiers,
## highest against lowest with byes for the top seeds, dated in April. False
## when the regular season is not complete or the play-offs already began.
func advance_to_playoffs() -> bool:
	if not has_custom_schedule() or playoffs_started() or not custom_complete():
		return false
	var q := custom_playoff_teams()
	if q < 2:
		return false
	var quals := custom_qualifiers()
	if quals.size() < q:
		return false
	var b := next_pow2(q)
	var order := playoff_order(b)
	var n := custom_series_length()
	var po := _playoffs()
	for k in po.size():
		po[k] = 0xff
	for j in b / 2:
		var s1: int = order[2 * j]
		var s2: int = order[2 * j + 1]
		var a: int = quals[s1 - 1] if s1 <= q else -1
		var c: int = quals[s2 - 1] if s2 <= q else -1
		if a < 0 and c < 0:
			continue
		if a < 0 or c < 0:
			po[j * 42 + 2] = a if a >= 0 else c
			po[j * 42 + 3] = 0xff
			continue
		var hi: int = a if s1 < s2 else c
		var lo: int = c if s1 < s2 else a
		set_series(po, j, hi, lo, n)
		for g in n:
			var dt := normalize_date(4, 1 + g * 2)
			po[(j * 7 + g) * 6] = dt.x
			po[(j * 7 + g) * 6 + 1] = dt.y
	_store_playoffs(po)
	save()
	return true

## advance the play-offs as far as the controller team allows: CPU series are
## simulated, decided rounds roll into the next, and when the controller is
## out (or has no game due) the rest is played out to the champion. The
## controller's own unplayed series is always left for the hub to play.
func custom_playoff_advance(controller: int) -> void:
	if not playoffs_started():
		return
	var b := next_pow2(custom_playoff_teams())
	var n := custom_series_length()
	var rounds := log2_int(b)
	var career := sim_career()
	var po := _playoffs()
	for pass_i in rounds + 1:
		# simulate every undecided CPU series in the rounds built so far,
		# leaving the controller's own series for the hub to play while the
		# controller is still alive
		for i in rounds:
			if not _round_built(po, b, i, n):
				continue
			var span := round_span(b, i)
			for k in int(span[1]):
				var s := int(span[0]) + k
				if custom_series_winner(po, s, n) >= 0:
					continue
				var a: int = po[s * 42 + 2]
				var c: int = po[s * 42 + 3]
				if a >= MAX_TEAMS or c >= MAX_TEAMS:
					continue
				if (a == controller or c == controller) \
						and _controller_alive(po, b, controller, n):
					continue
				_sim_series(po, s, a, c, n, career)
		_store_playoffs(po)
		# seed each next round once its predecessor is decided and it is not
		# built yet (never rebuild a round, which would wipe its results)
		var built := false
		for i in range(rounds - 1):
			if _round_decided(po, b, i, n) and not _round_built(po, b, i + 1, n):
				_build_custom_round(po, b, i + 1, n)
				_store_playoffs(po)
				built = true
		if not built:
			break
	if _round_decided(po, b, rounds - 1, n):
		set_games_played(all_games())
		season_over = true
	save()

## the next unplayed scheduled play-off game overall, -1 none
func custom_playoff_next_open() -> int:
	if not has_custom_schedule():
		return -1
	for i in range(season_games(), all_games()):
		var r := game(i)
		if r[0] != 0xff and r[2] != 0xff and r[3] != 0xff and not played(r):
			return i
	return -1

## the controller team's next unplayed play-off game, -1 none
func custom_playoff_next_for(team: int) -> int:
	if not has_custom_schedule():
		return -1
	for i in range(season_games(), all_games()):
		var r := game(i)
		if r[0] != 0xff and (r[2] == team or r[3] == team) and not played(r):
			return i
	return -1

## simulate the unplayed play-off games before `upto` that do not involve the
## controller (their own game waits); trimming each decided series
func custom_playoff_sim_before(controller: int, upto: int) -> Array:
	var done := []
	if not has_custom_schedule():
		return done
	var career := sim_career()
	for i in range(season_games(), mini(upto, all_games())):
		var r := game(i)
		if r[0] == 0xff or r[2] == 0xff or r[3] == 0xff or played(r):
			continue
		if r[2] == controller or r[3] == controller:
			continue
		sim_game(i, career)
		trim_series(i)
		done.append(i)
	if not done.is_empty():
		save()
	return done

## record a played controller play-off game, trim its series and then advance
## the bracket as far as possible. The caller saves (record_match).
func custom_playoff_game_played(index: int, team: int, sim: Sim) -> void:
	if played(game(index)):
		return
	_record_custom(index, sim)
	trim_series(index)
	custom_playoff_advance(team)

## store live option flags + line_auto/camera back into the league (the hub
## settings page edits): the game-set block, its trailer bytes, the cached
## option_flags, and save. Later matches read them through the hub session.
static func store_runtime(l: League, opt_flags: int, line_auto: bool, camera: int, goalie_envelope: int = 0, shot_power: int = 0, speed: int = 0, pass_speed: int = 0, over_glass_shots: int = 0, goalie_rebounds: int = 0) -> void:
	while l.game_set.size() < 0x7c:
		l.game_set.append(0)
	l.game_set.encode_u32(0x59, opt_flags)
	store_trailer(l, line_auto, camera, goalie_envelope, shot_power, speed, pass_speed, over_glass_shots, goalie_rebounds)
	l.option_flags = l.game_set.decode_u32(0x59)
	l.save()

## write the session-scoped choices into an existing setup trailer. A block
## without the trailer stays trailerless: only creation/hub runtime saves may
## add it. 0x77's low bits (custom/random) are preserved; bit 2 is the
## Over Glass Shots choice and bit 3 the Goalie Rebounds choice.
static func store_trailer(l: League, line_auto: bool, camera: int, goalie_envelope: int, shot_power: int, speed: int, pass_speed: int, over_glass_shots: int = 0, goalie_rebounds: int = 0) -> void:
	if l.game_set.size() < 0x7c:
		return
	l.game_set[0x75] = 1 if line_auto else 0
	l.game_set[0x76] = MatchSettings.camera_clamped(camera)
	l.game_set[0x77] = over_glass_shots_to_setup(l.game_set[0x77], over_glass_shots)
	l.game_set[0x77] = goalie_rebounds_to_setup(l.game_set[0x77], goalie_rebounds)
	l.game_set[0x78] = clampi(goalie_envelope, 0, 2)
	l.game_set[0x79] = clampi(shot_power, 0, 2)
	l.game_set[0x7a] = clampi(speed, 0, 2)
	l.game_set[0x7b] = clampi(pass_speed, 0, 1)

# ---------------------------------------------------------------------------------------------
# Custom League lines and Team Settings: per-team persisted match data
# ---------------------------------------------------------------------------------------------
##
## The hub Edit Lines and Team Settings pages persist per team inside the
## league directory (line tables in TEAMS.DB, stances in TSET.DB), so teams
## never overwrite each other or any global preference. Unconfigured teams
## behave exactly as today (their match options are omitted and the engine
## environment defaults stand).
## Scratch designations persist in the line-table tails like trade/registry
## edits; match-init dressing follows the exhibition default.

## store a 0x30 line table for a league team (hub Edit Lines): only that
## team's block changes; unrelated teams and global line settings are
## untouched. The next match loads it through the database line table when
## no session override shadows it. False when the team or table is invalid
## (nothing is written then).
static func store_lines(l: League, team: int, table: PackedByteArray) -> bool:
	var tbl: PackedByteArray = l.files.get("TEAMS", PackedByteArray())
	var at := team * TEAM + 0xbc
	if team < 0 or team >= l.places() or table.size() < 0x30 or tbl.size() < at + 0x30:
		return false
	for i in 0x30:
		tbl[at + i] = table[i]
	l.files["TEAMS"] = tbl
	l.save()
	return true

## page rows (same labels as the Team Settings UI)
static func team_setting_defs() -> Array:
	return [
		{"key": "ctl", "label": "Controller"},
		{"key": "cursor", "label": "Cursor"},
		{"key": "lock", "label": "Position Lock"},
		{"key": "player", "label": "Player"},
		{"key": "goalie", "label": "Goalie"},
		{"key": "skaters", "label": "Skaters"},
		{"key": "drop_pass", "label": "Drop Pass"},
		{"key": "pass_hesitation", "label": "Pass Hesitation"},
		{"key": "shot_hesitation", "label": "Shot Hesitation"},
	]

## editing defaults for an unconfigured team (Exhibition reset values)
static func team_setting_default() -> Dictionary:
	return {"ctl": "", "cursor": 1, "lock": 0, "lock_player": 0,
		"goalie": true, "skaters": 5, "drop_pass": false,
		"pass_hesitation": false, "shot_hesitation": false}

## TSET.DB entry width: team + 32-byte profile name + 8 stance bytes
## (cursor, lock, lock_player, goalie, skaters, shot, pass, drop). Older
## files used 39 bytes (the single Advanced Shot Logic byte) or 40 bytes
## (shot/pass split before Drop Pass existed); _tset_width detects them so
## a save made by an earlier build keeps its stances instead of reading as
## unconfigured.
const TSET_ENTRY := 41
const TSET_ENTRY_LEGACY := 39
const TSET_ENTRY_PRE_DROP := 40

## entry width of a TSET.DB image, 0 when it is malformed (the declared team
## count must agree exactly with the byte size)
static func _tset_width(b: PackedByteArray) -> int:
	if b.size() < 1:
		return 0
	var n := int(b[0])
	for w in [TSET_ENTRY, TSET_ENTRY_PRE_DROP, TSET_ENTRY_LEGACY]:
		if b.size() == 1 + n * w:
			return w
	return 0

## all stored per-team records ({idx: dict}); {} when absent or malformed
## (a malformed file never poisons the league: it reads as unconfigured)
static func team_settings_all(l: League) -> Dictionary:
	var out := {}
	var b: PackedByteArray = l.files.get("TSET", PackedByteArray())
	var width := _tset_width(b)
	if width == 0:
		return out
	var n := int(b[0])
	for k in n:
		var at := 1 + k * width
		var t := int(b[at])
		if t < 0 or t >= MAX_TEAMS or out.has(t):
			return {}
		var nm := ""
		for i in 32:
			if b[at + 1 + i] == 0:
				break
			nm += char(b[at + 1 + i])
		var rec := {"ctl": nm,
			"cursor": clampi(int(b[at + 33]), 0, 3),
			"lock": clampi(int(b[at + 34]), 0, Sim.LOCK_LABELS.size() - 1),
			"lock_player": clampi(int(b[at + 35]), 0, 27),
			"goalie": b[at + 36] != 0,
			"skaters": clampi(int(b[at + 37]), 0, 5)}
		if width >= TSET_ENTRY_PRE_DROP:
			rec["shot_hesitation"] = b[at + 38] != 0
			rec["pass_hesitation"] = b[at + 39] != 0
			rec["drop_pass"] = width >= TSET_ENTRY and b[at + 40] != 0
		else:
			# the old single Advanced Shot Logic stance drove the whole
			# release-ordered B/C machine, drop pass included
			var advanced := b[at + 38] != 0
			rec["shot_hesitation"] = advanced
			rec["pass_hesitation"] = advanced
			rec["drop_pass"] = advanced
		out[t] = rec
	return out

## stored record of one team, {} when never configured
static func team_setting_stored(l: League, t: int) -> Dictionary:
	return team_settings_all(l).get(t, {})

## editing state of one team: its stored record over the defaults
static func team_setting(l: League, t: int) -> Dictionary:
	var st := team_setting_default()
	var stored := team_setting_stored(l, t)
	for k in stored:
		st[k] = stored[k]
	return st

## store one team's record (validated, clamped) and save
static func store_team_setting(l: League, t: int, st: Dictionary) -> void:
	if t < 0 or t >= MAX_TEAMS:
		return
	var all := team_settings_all(l)
	var rec := team_setting_default()
	for k in rec:
		rec[k] = st.get(k, rec[k])
	all[t] = rec
	var body := PackedByteArray()
	body.append(all.size())
	var order := all.keys()
	order.sort()
	for k in order:
		var e: Dictionary = all[k]
		body.append(int(k))
		var nb := str(e["ctl"]).to_ascii_buffer()
		for i in 32:
			body.append(nb[i] if i < nb.size() else 0)
		body.append(clampi(int(e["cursor"]), 0, 3))
		body.append(clampi(int(e["lock"]), 0, Sim.LOCK_LABELS.size() - 1))
		body.append(clampi(int(e["lock_player"]), 0, 27))
		body.append(1 if bool(e["goalie"]) else 0)
		body.append(clampi(int(e["skaters"]), 0, 5))
		body.append(1 if bool(e["shot_hesitation"]) else 0)
		body.append(1 if bool(e["pass_hesitation"]) else 0)
		body.append(1 if bool(e["drop_pass"]) else 0)
	l.files["TSET"] = body
	l.save()

## per-side match options from stored team records (home/away dicts, {} when
## that team is unconfigured). Only stored sides contribute keys; absent
## keys keep the engine environment defaults in Main, so unconfigured teams
## launch exactly as before. Stale player selections fall back in Main.
static func match_opts(home_st: Dictionary, away_st: Dictionary) -> Dictionary:
	var out := {}
	var sides := [["home", home_st], ["away", away_st]]
	for pair in sides:
		var st: Dictionary = pair[1]
		if st.is_empty():
			continue
		var tag: String = pair[0]
		out["goalie_" + tag] = bool(st.get("goalie", false))
		out["shot_hesitation_" + tag] = bool(st.get("shot_hesitation", false))
		out["pass_hesitation_" + tag] = bool(st.get("pass_hesitation", false))
		out["drop_pass_" + tag] = bool(st.get("drop_pass", false))
		out["skaters_" + tag] = clampi(int(st.get("skaters", 5)), 0, 5)
		out["cursor_" + tag] = clampi(int(st.get("cursor", 0)), 0, 3)
		out["lock_" + tag] = clampi(int(st.get("lock", 0)), 0, Sim.LOCK_LABELS.size() - 1)
		out["lock_player_" + tag] = clampi(int(st.get("lock_player", 0)), 0, 27)
	return out

# ---------------------------------------------------------------------------------------------
# the record helpers
# ---------------------------------------------------------------------------------------------

func team_rec(t: int) -> int:
	return t * TEAM

## the KEY.DB offset of roster index r (skaters at +0x4c, goalies at +0xb0), -1 none
func key_of(t: int, r: int) -> int:
	var at := team_rec(t) + (0x4c + r * 4 if r < 25 else 0xb0 + (r - 25) * 4)
	var teams: PackedByteArray = files.get("TEAMS", PackedByteArray())
	return teams.decode_s32(at) if at + 4 <= teams.size() else -1

func key_i32(k: int, off: int) -> int:
	var key: PackedByteArray = files.get("KEY", PackedByteArray())
	return key.decode_s32(k + off) if k >= 0 and k + off + 4 <= key.size() else -1

static func _u16(b: PackedByteArray, at: int) -> int:
	return b.decode_u16(at) if at >= 0 and at + 2 <= b.size() else 0

## a signed 16-bit field (plus/minus may be negative)
static func _s16(b: PackedByteArray, at: int) -> int:
	return b.decode_s16(at) if at >= 0 and at + 2 <= b.size() else 0

static func _add16(b: PackedByteArray, at: int, v: int) -> void:
	if at >= 0 and at + 2 <= b.size():
		b.encode_u16(at, (b.decode_u16(at) + v) & 0xffff)

static func _add8(b: PackedByteArray, at: int, v: int) -> void:
	if at >= 0 and at < b.size():
		b[at] = (b[at] + v) & 0xff

static func _set16(b: PackedByteArray, at: int, v: int) -> void:
	if at >= 0 and at + 2 <= b.size():
		b.encode_u16(at, v & 0xffff)

# ---------------------------------------------------------------------------------------------
# the game simulation (0x452c5): one minute after another the lines of both teams take penalties
# and shots at the rates of the players' career statistics (scaled to 84 games); the goals follow
# from the shooter's and the opposing goalie's career percentages, the team ahead in skaters gets
# a bonus; the statistics go into the season (or play-off) blocks of SEASON.DB and TEAMS.DB (the
# team's CARTEAMS.DB record is read as well and not used)
# ---------------------------------------------------------------------------------------------

static var fwd_order := [[0, 1, 2, 3, 0, 1, 2, 0, 1, 0], [0, 1, 2, 3, 0, 1, 2, 0, 1, 0]]   # forward_line_order
static var def_order := [[0, 1, 2], [0, 1, 2]]                                            # defence_pair_order
var best_assist := 0                 # the value of the last assist chosen (kept between the goals)
# the player the last selection chose (a penalty, a shot or an assist, of either team: byte
# [esp+0x200] of league_sim_game) and his SEASON.DB record (register edi): a shot nobody can take
# (the forwards in the box, no defenceman above the best value) goes to them
var chosen := 0
var chosen_rec := -1

## last year's statistics as the game simulation wants them: a copy it may change, in a Custom league with
## those the roster set lacks (an Original league runs on the original's numbers alone)
func sim_career() -> PackedByteArray:
	var career := file("CAREER").duplicate()
	if is_custom_league():
		RatingStats.fill(self, career)
	return career

## the career record of a skater scaled to 84 games (GP, G, A, PTS = G + A, PPG, SHG, PIM, SOG)
static func _normalize_career(c: PackedByteArray, at: int) -> void:
	var gp := _u16(c, at)
	if gp == 0:
		return
	for k in [7, 6, 5, 4, 2, 1]:
		_set16(c, at + k * 2, _u16(c, at + k * 2) * 0x54 / gp)
	_set16(c, at + 6, _u16(c, at + 2) + _u16(c, at + 4))
	_set16(c, at, 0x54)

## a derived goalie strength from the ATT.DB goalie record (0x10 bytes). The
## 11 editable goalie ratings map to bytes 0,1,2,3,4,5,6,7,8,10,11: glove hand
## (0) is handedness, not skill, and weight (8) is physical size, so neither is
## scored. The four save-side ratings (glove left/right, stick left/right) are
## the core, the two awareness ratings read the play (the engine turns them
## into reaction delays, so higher is better), and puck control/speed/agility
## support the save. Range 0..285. -1 means no usable record (< 12 bytes).
static func goalie_strength(ratings: PackedByteArray) -> int:
	if ratings.size() < 12:
		return -1
	return (int(ratings[1]) + int(ratings[2]) + int(ratings[3]) + int(ratings[4])) * 3 \
		+ (int(ratings[10]) + int(ratings[11])) * 2 \
		+ int(ratings[5]) + int(ratings[6]) + int(ratings[7])

## a 0..n-1 draw, from the injected RNG (deterministic tests) or the league's
## global one (the same stream the rest of sim_game uses)
static func _rng_below(rng: RandomNumberGenerator, n: int) -> int:
	if n <= 0:
		return 0
	return rng.randi_range(0, n - 1) if rng != null else rand_below(n)

## pick a starting goalie index from their strengths: the best-rated goalie
## gets 80% of the probability and the rest share 20%. Tied best goalies split
## the 80% equally; if every eligible goalie ties there is no better one, so
## the choice is uniform. Unusable ratings (-1) are treated as the weakest; if
## none is usable the choice is uniform (nothing to rank on). One candidate is
## always chosen. Deterministic given `rng` / the league seed.
static func choose_goalie_index(strengths: Array, rng: RandomNumberGenerator = null) -> int:
	var n := strengths.size()
	if n <= 0:
		return -1
	if n == 1:
		return 0
	var usable := false
	for s in strengths:
		if int(s) >= 0:
			usable = true
			break
	if not usable:
		return _rng_below(rng, n)
	var best := -1
	for s in strengths:
		best = maxi(best, int(s))
	var top: Array = []
	var rest: Array = []
	for i in n:
		if int(strengths[i]) == best:
			top.append(i)
		else:
			rest.append(i)
	if rest.is_empty():
		return int(top[_rng_below(rng, top.size())])
	var roll := _rng_below(rng, 1000)
	if roll < 800:
		return int(top[roll % top.size()])
	return int(rest[(roll - 800) % rest.size()])

## one goalie's ATT.DB ratings from the league's databases, empty when the
## roster slot is empty or the record is out of range
func _goalie_ratings(team: int, roster: int) -> PackedByteArray:
	var k := key_of(team, roster)
	if k < 0:
		return PackedByteArray()
	var at := key_i32(k, 0x24)
	var att: PackedByteArray = files.get("ATT", PackedByteArray())
	if at < 0 or at + 0x10 > att.size():
		return PackedByteArray()
	return att.slice(at, at + 0x10)

## the AI-vs-AI injury-count roll: one mutually exclusive 0..99 draw
## (25% exactly one, 5% exactly two, 70% none). Pure so tests can pin it.
static func ai_injury_count(roll: int) -> int:
	var r := clampi(roll, 0, 99)
	if r < 25:
		return 1
	if r < 30:
		return 2
	return 0

## a dedicated RNG for a fixture's generated injuries. It is derived from the
## stable fixture identity, never the global simulation stream, so the fast
## loop's Original-compatible random consumption is untouched and loading or
## revisiting a fixture cannot re-roll it.
func _ai_injury_rng(index: int, tid: Array) -> RandomNumberGenerator:
	var rng := RandomNumberGenerator.new()
	rng.seed = ("nhl95-ai-injury:%d:%d:%d" % [index, int(tid[0]), int(tid[1])]).hash()
	return rng

## Pick the generated injuries for one completed AI-vs-AI fixture. `dressed_sets`
## is the fast loop's own dressed roster per side; only a genuinely participating
## skater is eligible, and an already injured one is never chosen. A forced
## `roll` (tests) overrides the count but keeps the same fixture RNG for the
## player, period and severity selection.
func _ai_injury_plan(index: int, tid: Array, dressed_sets: Array, intervals: int,
		roll := -1) -> Array:
	if LeagueSetup.injury_mode(option_flags) == 0:
		return []
	var rng := _ai_injury_rng(index, tid)
	var draw := rng.randi_range(0, 99) if roll < 0 else clampi(roll, 0, 99)
	var count := ai_injury_count(draw)
	var pool: Array = []
	var hurt := injured_keys()
	for side in 2:
		for p: int in (dressed_sets[side] as Dictionary):
			var k := key_of(int(tid[side]), p)
			if k < 0 or hurt.has(k):
				continue
			pool.append([side, p, k])
	if pool.is_empty():
		return []
	count = mini(count, pool.size())
	var out: Array = []
	for i in count:
		var at := rng.randi_range(0, pool.size() - 1)
		var who: Array = pool[at]
		pool.remove_at(at)
		var k: int = who[2]
		# the shipped in-game severity roll (PuckLogic.injure_player): a rating
		# byte 15 proneness, game-ending when random(rating + 8) > 6. There is
		# no modelled impact here, so the qualifying contact is this fixture's
		# injury event itself; the post-game assessment still runs unchanged in
		# _create_injury.
		var proneness := 8
		var att_at := key_i32(k, 0x24)
		var att: PackedByteArray = files.get("ATT", PackedByteArray())
		if att_at >= 0 and att_at + 0x14 <= att.size():
			proneness = int(att[att_at + 15])
		var for_game := rng.randi_range(0, proneness + 7) > 6
		var interval := rng.randi_range(0, maxi(0, intervals - 1))
		out.append({"side": int(who[0]), "roster": int(who[1]), "key": k,
			"team": int(tid[int(who[0])]), "for_game": for_game,
			"interval": interval, "period": _sim_period(interval, intervals)})
	return out

func sim_game(index: int, career: PackedByteArray, forced := -1) -> void:
	var sched_rec := game(index)
	var tid := [sched_rec[2], sched_rec[3]]
	var score := [0, 0]
	var playoffs := index >= season_games()
	var teams: PackedByteArray = files["TEAMS"]
	# A Custom fixture with an unavailable player simulates a substituted
	# lineup, but the league's saved line table must not change: work on a copy
	# and restore the original line-table bytes before _finish_game writes the
	# team blocks back. An Original league keeps the old buffer identity.
	var orig_lines: Array = []
	if is_custom_league():
		var any_injured := false
		for t in 2:
			if not injured_list(int(tid[t])).is_empty():
				any_injured = true
		if any_injured:
			for t in 2:
				var base := team_rec(int(tid[t])) + 0xbc
				orig_lines.append(teams.slice(base, base + 0x30))
			teams = teams.duplicate()
			for t in 2:
				teams = _ai_fixture_lineup(teams, int(tid[t]))
	var season: PackedByteArray = files["SEASON"]
	var blk := [team_rec(tid[0]) + (0x3a if playoffs else 0x28), team_rec(tid[1]) + (0x3a if playoffs else 0x28)]
	var pen := [[0, 0, 0, 0, 0], [0, 0, 0, 0, 0]]          # abStack_11c - 0xc: minutes left of the 5 places
	var line_shots := [[0, 0, 0, 0, 0], [0, 0, 0, 0, 0]]   # abStack_11c: shots per forward line
	var pims := [[], []]                                   # abStack_174: penalties of each skater
	var pim_min := [[], []]                                # penalty minutes of each skater (per game)
	var shots := [[], []]                                  # abStack_1dc
	var assists := [[], []]                                # abStack_210
	var goals := [[], []]                                  # abStack_1a8
	var plus_minus := [[], []]                             # this game's plus/minus per skater
	var ps := [[], []]                                     # SEASON.DB record of each skater (-1 none)
	var pset := [[], []]                                   # its block (regular season or play-offs)
	var aps := [[], []]                                    # CAREER.DB record
	var gs := [[], []]                                     # goalies: SEASON.DB record
	var gset := [[], []]
	var ags := [[], []]                                    # CAREER.DB record
	var gkey := [[], []]
	var pkey := [[], []]
	var gbase := [[0, 0, 0], [0, 0, 0]]                    # goalie time/SA/GA before the game
	var pim_rate := [0, 0]                                 # aiStack_88
	for t in 2:
		for p in 25:
			pims[t].append(0)
			pim_min[t].append(0)
			shots[t].append(0)
			assists[t].append(0)
			goals[t].append(0)
			plus_minus[t].append(0)
			var k := key_of(tid[t], p)
			pkey[t].append(k)
			if k == -1:
				ps[t].append(-1)
				pset[t].append(-1)
				aps[t].append(-1)
				continue
			var c := key_i32(k, 0x28)
			_normalize_career(career, c)
			aps[t].append(c)
			pim_rate[t] += _u16(career, c + 0xc)
			var s := key_i32(k, 0x2c)
			ps[t].append(s)
			pset[t].append(s + (0x12 if playoffs else 0))
		for g in 3:
			var k := key_of(tid[t], 25 + g)
			gkey[t].append(k)
			ags[t].append(key_i32(k, 0x28) if k != -1 else -1)
			var s := key_i32(k, 0x2c) if k != -1 else -1
			gs[t].append(s)
			gset[t].append(s + (0x16 if playoffs else 0) if s != -1 else -1)
	var avail := [5, 5]                                    # local_28: places not in the penalty box
	var goalie := [0, 0]                                   # abStack_3c
	var dressed_sets := [{}, {}]                           # the skaters dressed by each team (for the point streaks)
	var hurt := injured_keys()
	for t in 2:
		pim_rate[t] = pim_rate[t] * 1000 / 0x54
		var tr := team_rec(tid[t])
		if is_custom_league():
			# A Custom League's AI-vs-AI fixture favors the stronger dressed
			# goalie. The two goalies of the line table (+0xe0 starter, +0xe1
			# backup) are not strength-ordered, so rank their ATT.DB records;
			# selection happens once per fixture, before the interval loop.
			# An Original league keeps the original 31% rotation byte-for-byte:
			# the shared helper is only changed where the golden reference
			# does not pin the original stream.
			var cand: Array = []
			for off in [0xe0, 0xe1]:
				var r := int(teams[tr + off])
				if r >= 25 and r < 28 and not cand.has(r):
					cand.append(r)
			if cand.is_empty():
				for r in range(25, 28):
					if key_of(tid[t], r) >= 0:
						cand.append(r)
						break
			if cand.is_empty():
				goalie[t] = 0
			else:
				var strengths: Array = []
				for r: int in cand:
					strengths.append(goalie_strength(_goalie_ratings(tid[t], r)))
				var pick := choose_goalie_index(strengths)
				goalie[t] = (int(cand[pick]) - 0x19) if pick >= 0 else 0
		else:
			goalie[t] = (teams[tr + 0xe1] if rand() % 1000 < 0x137 else teams[tr + 0xe0]) - 0x19
		goalie[t] = clampi(goalie[t], 0, 2)
		gbase[t] = [_u16(season, gset[t][goalie[t]] + 0xc),
			_u16(season, gset[t][goalie[t]] + 0x12), _u16(season, gset[t][goalie[t]] + 0xe)]
		_add8(teams, blk[t], 1)
		_add16(season, gset[t][goalie[t]], 1)
		# every skater of the line table played: forwards, defence, power play, penalty killing, extras
		var dressed := {}
		for off in range(0xbc, 0xe4):
			if off == 0xe0 or off == 0xe1:
				continue
			var p: int = teams[tr + off]
			# the substitution above should have replaced every injured skater;
			# keep the guard so a short/corrupt roster can never dress one
			if p < 25 and not hurt.has(key_of(tid[t], p)):
				dressed[p] = true
		dressed_sets[t] = dressed
		for p: int in dressed:
			_add16(season, pset[t][p], 1)
	# sim length in intervals (the legacy minute-per-interval loop): legacy
	# blocks keep their exact behavior, including the raw-11 quirk (15
	# intervals while the selectors display 20); extended values scale.
	var intervals: int
	if option_flags & MatchSettings.PERIOD_EXT == 0:
		intervals = [15, 30, 60, 15][(option_flags >> 10) & 3]
	else:
		intervals = [1, 3, 6, 15, 21, 30, 60][MatchSettings.period_index(option_flags)]
	# genuine event/snapshot capture: power play and penalty deltas plus the
	# goals (scorer, assists, flags, period) and penalties (player, minutes,
	# period) the loop actually produces. Timestamps are not modelled, so they
	# are approximated later; participants are never invented.
	var pp_base := [_u16(teams, blk[0] + 8), _u16(teams, blk[1] + 8)]
	var ppc_base := [_u16(teams, blk[0] + 0xa), _u16(teams, blk[1] + 0xa)]
	var pen_count := [0, 0]
	var pen_minutes := [0, 0]
	var pp_shots := [0, 0]                                 # shots taken while a man up
	var pp_intervals := [0, 0]                             # intervals a team skated a man up
	var events: Array = []
	# a Custom AI-vs-AI fixture generates its own injuries once, from a dedicated
	# fixture-seeded RNG; an Original league keeps the untouched stream and none
	var ai_injuries: Array = []
	if is_custom_league() and not (league_state()["processed"] as Dictionary).has(index):
		ai_injuries = _ai_injury_plan(index, tid, dressed_sets, intervals)
	var psh := [{}, {}]                                    # period -> shots, per team
	var i := 0
	var n := 0
	var ot := 0
	var fl := 0
	var dl := 0
	var bias := [0, 0]
	# values the original keeps between the loops (the value of the last shooter chosen)
	chosen = 0
	chosen_rec = -1
	var best_shot := 0
	while i < intervals:
		# teams without shots or goals never end a play-off game: one of the two then scores
		var due := rand_below(2) if n >= intervals + MOST_OVERTIME else -1
		if fl == 0:
			for t in 2:
				for k in 10:
					var j := rand_below(10)
					if j != k:
						var x: int = fwd_order[t][k]
						fwd_order[t][k] = fwd_order[t][j]
						fwd_order[t][j] = x
		if dl == 0:
			for t in 2:
				for k in 3:
					var j := rand_below(3)
					if j != k:
						var x: int = def_order[t][k]
						def_order[t][k] = def_order[t][j]
						def_order[t][j] = x
		var prev := avail.duplicate()
		for t in 2:
			avail[t] = 0
			for k in 5:
				if pen[t][k] != 0:
					pen[t][k] -= 1
				if pen[t][k] == 0:
					avail[t] += 1
			bias[t] = 0
		if prev[0] != avail[0] or prev[1] != avail[1]:
			if avail[1] < avail[0] and prev[0] <= prev[1]:
				_add16(teams, blk[0] + 0xa, 1)
				_add16(teams, blk[1] + 0xe, 1)
			elif avail[1] > avail[0] and prev[0] >= prev[1]:
				_add16(teams, blk[1] + 0xa, 1)
				_add16(teams, blk[0] + 0xe, 1)
		if avail[1] < avail[0]:
			bias[0] = (avail[0] - avail[1]) * 0x5f
			bias[1] = -(avail[0] - avail[1]) * 0x5f
			pp_intervals[0] += 1
		elif avail[0] < avail[1]:
			bias[1] = (avail[1] - avail[0]) * 0x5f
			bias[0] = -(avail[1] - avail[0]) * 0x5f
			pp_intervals[1] += 1
		for t in 2:
			var tr := team_rec(tid[t])
			var line: int = fwd_order[t][fl]
			var pair: int = def_order[t][dl]
			var places := [teams[tr + 0xbc + line * 3], teams[tr + 0xbc + line * 3 + 1], teams[tr + 0xbc + line * 3 + 2],
				teams[tr + 0xc8 + pair * 2], teams[tr + 0xc8 + pair * 2 + 1]]
			if rand_below(1000) < pim_rate[t] / 0xb4:
				# a penalty: the player of the five most due for one (career minutes per minute
				# played minus his penalties of the game)
				var slot := -1
				var bestv := 0
				for k in 5:
					var p: int = places[k]
					if p >= 25:
						continue
					var v: int = _u16(career, aps[t][p] + 0xc) * 1000 / 0x13b0 - pims[t][p] * 1000
					if (slot == -1 and k < 3) or v > bestv:
						slot = k
						bestv = v
						chosen = p
						chosen_rec = pset[t][p]
				if slot >= 0 and pen[t][slot] == 0:
					var minutes := 5 if rand_below(1000) < 0x3c else 2
					pen[t][slot] = minutes + 1
					_add16(season, chosen_rec + 0xc, minutes)
					pims[t][chosen] += 1
					pim_min[t][chosen] += minutes
					_add16(teams, blk[t] + 0x10, minutes)
					pim_rate[t] -= 1000
					pen_count[t] += 1
					pen_minutes[t] += minutes
					events.append({"kind": 2, "team": t, "slot": chosen, "min": minutes,
						"period": _sim_period(i, intervals), "interval": i})
			else:
				var rate := _u16(career, ags[t][goalie[t]] + 0x12) * 1000 / 0x13b0
				for k in 5:
					var p: int = places[k]
					if p < 25:
						rate += _u16(career, aps[t][p] + 0xe) * 1000 / 0x13b0
				if rate * (n + 1) - line_shots[t][line] * 1000 > 1000 or t == due:
					# a shot by the player of the five most due for one (not in the box)
					var sel := -1
					for k in 5:
						var p: int = places[k]
						if p >= 25:
							continue
						var v: int = _u16(career, aps[t][p] + 0xe) * 1000 / 0x13b0 - shots[t][p] * 1000
						if ((sel == -1 and k < 3) or v > best_shot) and pen[t][k] == 0:
							sel = k
							best_shot = v
							chosen = p
							chosen_rec = pset[t][p]
					var shooter := chosen
					var per := _sim_period(i, intervals)
					line_shots[t][line] += 1
					shots[t][shooter] += 1
					if avail[t] > avail[t ^ 1]:
						pp_shots[t] += 1
					psh[t][per] = int(psh[t].get(per, 0)) + 1
					if chosen_rec >= 0:
						_add16(season, chosen_rec + 0xe, 1)
					# the shot counts for the shooting team's own goalie (as in the original)
					_add16(season, gset[t][goalie[t]] + 0x12, 1)
					var og: int = ags[t ^ 1][goalie[t ^ 1]]
					var gv := _u16(career, og + 0xe) * 1000 / _u16(career, og + 0x12) if _u16(career, og + 0x12) != 0 else rand() % 10 + 1
					var sc: int = aps[t][shooter]
					var sv := _u16(career, sc + 2) * 1000 / _u16(career, sc + 0xe) if _u16(career, sc + 0xe) != 0 else rand() % 10 + 1
					var prob := 1000
					if t != due and (n < intervals or forced != t):
						prob = (sv + (gv - score[t] * 1000 / 0x21)) / 2 + bias[t] + 0xd
					var r := rand_below(1000)
					if (forced == 0 or forced == 1) and t != forced:
						if score[t ^ 1] - 1 <= score[t] or score[t ^ 1] == 0:
							r = prob + 1
					if r <= prob:
						_goal(teams, t, shooter, places, tid, blk, pset, gset, goalie, score, goals, assists, plus_minus, pen, avail, bias, aps, career, fl, dl, events, per, i)
		for t in 2:
			_add16(season, gset[t][goalie[t]] + 0xc, 1)
		fl = (fl + 1) % 10
		dl = (dl + 1) % 3
		if i == intervals - 1:
			if not playoffs:
				if score[0] == score[1] and ot < 5:
					ot += 1
					i -= 1
			elif score[0] == score[1]:
				i -= 1
		i += 1
		n += 1
	for inj: Dictionary in ai_injuries:
		var iev := {"kind": 3, "team": int(inj["side"]), "slot": int(inj["roster"]),
			"for_game": bool(inj["for_game"]), "period": int(inj["period"]),
			"interval": int(inj["interval"])}
		var at := events.size()
		for k in events.size():
			var e: Dictionary = events[k]
			var ep := int(e.get("period", 1))
			var ei := int(e.get("interval", 0))
			if ep > int(iev["period"]) or (ep == int(iev["period"]) and ei > int(iev["interval"])):
				at = k
				break
		events.insert(at, iev)
	if not orig_lines.is_empty():
		# adopt the fixture's updated team blocks, then put the original line
		# table back so the injury substitution never leaks into the save or the
		# next fixture (PackedByteArray is shared by reference)
		files["TEAMS"] = teams
		for t in 2:
			var base := team_rec(int(tid[t])) + 0xbc
			var orig: PackedByteArray = orig_lines[t]
			for k in 0x30:
				teams[base + k] = orig[k]
		files["TEAMS"] = teams
		teams = files["TEAMS"]
	_finish_game(index, tid, score, blk, gs, gset, gkey, pkey, ps, goalie, shots, goals, assists)
	# the fixture's genuine statistics (extended statistics were not modelled),
	# including the per-skater and per-goalie lines the Player Stats screen shows
	var sim_skaters: Array = [_sim_skaters(shots[0], goals[0], assists[0], pim_min[0], plus_minus[0]),
		_sim_skaters(shots[1], goals[1], assists[1], pim_min[1], plus_minus[1])]
	_add_sim_skater_keys(sim_skaters[0], int(sched_rec[2]))
	_add_sim_skater_keys(sim_skaters[1], int(sched_rec[3]))
	# the fast model's dressed set is the TEAMS.DB line table (the interval
	# loop dresses everyone listed); mark the appearance used by cumulative GP
	for t in 2:
		for p in 25:
			sim_skaters[t][p]["gp"] = 1 if dressed_sets[t].has(p) else 0
	var sim_goalies: Array = [[], []]
	for t in 2:
		var gb: int = int(gset[t][goalie[t]])
		sim_goalies[t].append({"slot": 25 + goalie[t],
			"min": maxi(0, _u16(season, gb + 0xc) - gbase[t][0]) * 60,
			"sa": maxi(0, _u16(season, gb + 0x12) - gbase[t][1]),
			"ga": maxi(0, _u16(season, gb + 0xe) - gbase[t][2])})
	# the derived power-play minutes: an interval is a genuine game time, so a
	# team's man-up intervals times the interval length are the seconds it
	# skated a man up (the original models no clock; never a fabricated count)
	var per_interval_secs: int = MatchSettings.PERIOD_SECONDS[MatchSettings.period_index(option_flags)] * 3 / maxi(1, intervals)
	var pp_time := [pp_intervals[0] * per_interval_secs, pp_intervals[1] * per_interval_secs]
	store_fixture_stats(index,
		_sim_snapshot(score[0], shots[0], pen_count[0], pen_minutes[0],
			_u16(teams, blk[0] + 8) - pp_base[0], _u16(teams, blk[0] + 0xa) - ppc_base[0],
			pp_time[0], pp_shots[0], sim_skaters[0], sim_goalies[0]),
		_sim_snapshot(score[1], shots[1], pen_count[1], pen_minutes[1],
			_u16(teams, blk[1] + 8) - pp_base[1], _u16(teams, blk[1] + 0xa) - ppc_base[1],
			pp_time[1], pp_shots[1], sim_skaters[1], sim_goalies[1]))
	# a genuine event summary (goals/penalties with their real participants
	# and per-period shots, and the interval-derived clock) so a simulated
	# fixture has a real game detail. It is stored even for a 0-0 game with no
	# penalties: the per-period shots it carries are still real, and an empty
	# goal log must never be confused with "no detail at all".
	store_custom_summary(index, _sim_summary(sched_rec, tid, events, psh, goalie, intervals))
	_finalize_sim_game(index, sched_rec, dressed_sets, goals, assists, ai_injuries)

## the simulated fixture's statistic snapshot: only what the fast simulation
## genuinely accumulates (goals, shots, power play, penalties); the extended
## statistics stay zero and the snapshot is marked not extended.
static func _sim_snapshot(goals: int, shots_row: Array, pen_count: int, pen_minutes: int,
		pp_goals: int, power_plays: int, pp_time: int = 0, pp_shots: int = 0,
		skaters: Array = [], goalies: Array = []) -> Dictionary:
	var d := _blank_snapshot()
	var sh := 0
	for p in shots_row:
		sh += int(p)
	d["goals"] = goals
	d["shots"] = sh
	d["pp_goals"] = pp_goals
	d["power_plays"] = power_plays
	d["pp_time"] = pp_time
	d["pp_shots"] = pp_shots
	d["penalty_count"] = pen_count
	d["penalty_minutes"] = pen_minutes
	d["known"] = SIM_STAT_KEYS_V2
	d["skaters"] = skaters
	d["goalies"] = goalies
	return d

## the per-skater line of a simulated fixture from the loop's own per-player
## shot, goal, assist and penalty-minute tallies (never invented)
static func _sim_skaters(shots_row: Array, goals_row: Array, assists_row: Array,
		pim_min_row: Array, plus_minus_row: Array = []) -> Array:
	var out: Array = []
	for p in 25:
		out.append({"slot": p, "g": int(goals_row[p]), "a": int(assists_row[p]),
			"pim": int(pim_min_row[p]), "pm": int(plus_minus_row[p]) if p < plus_minus_row.size() else 0,
			"ppg": 0, "shg": 0, "sog": int(shots_row[p]), "gp": 1})
	return out

## the period of an interval of the simulated loop: the three regulation
## periods split the interval count evenly, anything past them is overtime
static func _sim_period(i: int, intervals: int) -> int:
	if i >= intervals:
		return 4
	return clampi(1 + i * 3 / maxi(1, intervals), 1, 3)

## the simulated clock of one event, as [minute into the period, second]. The
## loop advances one interval per simulated minute and the three regulation
## periods split the interval count evenly (overtime follows them), so an
## event's interval index is a genuine game time. The original models no
## clock, so the second is always 0 (minute resolution); a timestamp is never
## invented beyond the interval the event was produced in.
static func _sim_clock(interval: int, intervals: int, period: int) -> Array:
	var per_len := maxi(1, intervals / 3)
	var minute := interval - (period - 1) * per_len if period <= 3 else interval - intervals
	return [clampi(minute, 0, 0x63), 0]

## a genuine GSUMMARY.DB block for a simulated fixture: the goals and penalties
## the loop produced (participants, flags and the interval-derived clock are
## genuine) and the per-period goals/shots records. The header carries the
## fixture's date and teams so the game-detail screen renders it unchanged.
static func _sim_summary(rec: PackedByteArray, tid: Array, events: Array, psh: Array, goalie: Array,
		intervals: int = 60) -> PackedByteArray:
	var periods := 3
	var pg := [{}, {}]
	for e: Dictionary in events:
		var p := int(e["period"])
		periods = maxi(periods, p)
		if int(e["kind"]) == 1:
			pg[int(e["team"])][p] = int(pg[int(e["team"])].get(p, 0)) + 1
	for t in 2:
		for key in psh[t].keys():
			periods = maxi(periods, int(key))
	var recs: Array = []
	for e: Dictionary in events:
		var p := int(e["period"])
		var clock := _sim_clock(int(e.get("interval", 0)), intervals, p)
		var mm := int(clock[0])
		var ss := int(clock[1])
		if int(e["kind"]) == 1:
			recs.append(PackedByteArray([1, int(e["team"]), int(e["slot"]), int(e["a1"]), int(e["a2"]),
				int(e["flags"]), p, mm, ss, goalie[0], goalie[1]]))
		elif int(e["kind"]) == 3:
			recs.append(PackedByteArray([3, int(e["team"]), int(e["slot"]),
				1 if bool(e.get("for_game", false)) else 0xff, p, mm, ss, 0, 0, 0, 0]))
		else:
			recs.append(PackedByteArray([2, int(e["team"]), int(e["slot"]), 0, int(e["min"]),
				p, mm, ss, 0, 0, 0]))
	for p in range(1, periods + 1):
		recs.append(PackedByteArray([4, int(pg[0].get(p, 0)), int(psh[0].get(p, 0)),
			int(pg[1].get(p, 0)), int(psh[1].get(p, 0)), 0, 0, 0, 0, 0, 0]))
	var header := PackedByteArray([0, rec[0], rec[1], tid[0], tid[1], 0, 0, 0, 0, 0, 0])
	var total := recs.size() + 1
	header[5] = total & 0xff
	header[6] = total >> 8
	var out := header
	for r: PackedByteArray in recs:
		out.append_array(r)
	out.append_array(PackedByteArray([4, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0]))
	return out

## (`teams`: the TEAMS.DB the game is simulated in, a copy when somebody is injured: sim_game)
func _goal(teams: PackedByteArray, t: int, scorer: int, places: Array, tid: Array, blk: Array, pset: Array, gset: Array, goalie: Array, score: Array,
		goals: Array, assists: Array, plus_minus: Array, pen: Array, avail: Array, bias: Array, aps: Array, career: PackedByteArray, fl: int, dl: int,
		events: Array = [], period: int = 1, interval: int = 0) -> void:
	var season: PackedByteArray = files["SEASON"]
	var ev := {"kind": 1, "team": t, "slot": scorer, "a1": -1, "a2": -1,
		"flags": 4 if bias[t] > 0 else (2 if bias[t] < 0 else 0), "period": period,
		"interval": interval}
	events.append(ev)
	_add16(season, chosen_rec + 2, 1)
	_add16(season, chosen_rec + 6, 1)
	goals[t][scorer] += 1
	_add16(season, gset[t ^ 1][goalie[t ^ 1]] + 0xe, 1)
	_add16(teams, blk[t] + 4, 1)
	score[t] += 1
	if bias[t] > 0:
		_add16(teams, blk[t] + 8, 1)
		_add16(season, chosen_rec + 8, 1)
		_add16(teams, blk[t ^ 1] + 0xc, 1)
	_add16(teams, blk[t ^ 1] + 6, 1)
	if bias[t] < 0:
		_add16(season, chosen_rec + 0xa, 1)
	# plus / minus of the lines on the ice
	var ot_rec := team_rec(tid[t ^ 1])
	var oline: int = fwd_order[t ^ 1][fl]
	var opair: int = def_order[t ^ 1][dl]
	var others := [teams[ot_rec + 0xbc + oline * 3], teams[ot_rec + 0xbc + oline * 3 + 1], teams[ot_rec + 0xbc + oline * 3 + 2],
		teams[ot_rec + 0xc8 + opair * 2], teams[ot_rec + 0xc8 + opair * 2 + 1]]
	for k in 5:
		if places[k] < 25:
			_add16(season, pset[t][places[k]] + 0x10, 1)
			plus_minus[t][places[k]] += 1
		if others[k] < 25:
			_add16(season, pset[t ^ 1][others[k]] + 0x10, -1)
			plus_minus[t ^ 1][others[k]] -= 1
	# the assists: two of 80 percent, one of 10 when team mates are out of the box
	var r := rand_below(1000)
	var count := 0
	if r < 0x321 and avail[t] > 1:
		count = 2
	elif r < 0x385 and avail[t] != 0:
		count = 1
	var prev := 0xff
	while count > 0:
		var sel := -1
		var who := 0
		for k in 5:
			var p: int = places[k]
			if p >= 25:
				continue
			var v: int = _u16(career, aps[t][p] + 4) * 1000 / 0x13b0 - assists[t][p] * 1000
			if (sel == -1 or v > best_assist) and pen[t][k] == 0 and p != scorer and p != prev:
				sel = k
				best_assist = v
				who = p
				chosen = p
				chosen_rec = pset[t][p]
		if sel == -1:
			count = 0
		else:
			prev = who
			assists[t][who] += 1
			if int(ev["a1"]) < 0:
				ev["a1"] = who
			else:
				ev["a2"] = who
			_add16(season, pset[t][who] + 4, 1)
			_add16(season, pset[t][who] + 6, 1)
			count -= 1

func _finish_game(index: int, tid: Array, score: Array, blk: Array, gs: Array, gset: Array, gkey: Array, pkey: Array, ps: Array,
		goalie: Array, shots: Array, goals: Array, assists: Array) -> void:
	var teams: PackedByteArray = files["TEAMS"]
	var season: PackedByteArray = files["SEASON"]
	if score[0] == score[1]:
		_add8(teams, blk[0] + 3, 1)
		_add8(teams, blk[1] + 3, 1)
		_add16(season, gset[0][goalie[0]] + 6, 1)
		_add16(season, gset[1][goalie[1]] + 6, 1)
	else:
		var w := 0 if score[0] > score[1] else 1
		_add8(teams, blk[w] + 1, 1)
		_add8(teams, blk[w ^ 1] + 2, 1)
		_add16(season, gset[w][goalie[w]] + 2, 1)
		_add16(season, gset[w ^ 1][goalie[w ^ 1]] + 4, 1)
	# the three stars: a shutout's goalie, then (the original keeps the first entries of 0xff,
	# so the shutout star is lost and the later ones move up) the last skater with shots, goals
	# or assists, the last scorer, the last one with an assist
	var stars := [[0xff, 0xff], [0xff, 0xff], [0xff, 0xff], [0xff, 0xff]]
	var count := 0
	if score[0] == 0:
		_add16(season, gset[1][goalie[1]] + 8, 1)
		count = mini(count + 1, 4)
	if score[1] == 0:
		_add16(season, gset[0][goalie[0]] + 8, 1)
		count = mini(count + 1, 4)
	for pass_ in 3:
		var sel := [0, 0]
		for t in 2:
			for p in 25:
				var v: int
				match pass_:
					0:
						v = shots[t][p] + assists[t][p] + goals[t][p] * 2
					1:
						v = goals[t][p]
					_:
						v = assists[t][p]
				if v > 0:
					sel = [t, p]
		if count < 4:
			stars[count] = sel
			count += 1
	for k in 3:
		var st: Array = stars[k]
		if st[0] == 0xff or st[1] == 0xff:
			continue
		var t: int = st[0]
		var p: int = st[1]
		var key: PackedByteArray = files["KEY"]
		var k_off: int = pkey[t][p] if p < 25 else gkey[t][p - 25]
		if k_off < 0:
			continue
		if key[k_off + 2] == 0x47:
			_add16(season, gs[t][p - 25 if p >= 25 else 0] + 0x30 + k * 2, 1)
		elif p < 25:
			_add16(season, ps[t][p] + 0x28 + k * 2, 1)
	for t in 2:
		_goalie_averages(season, gset[t][goalie[t]])
	var rec := game(index)
	rec[4] = score[0]
	rec[5] = score[1]
	set_game(index, rec)

## the goals against average (x100, per game) and the save percentage (x1000) of a goalie block
static func _goalie_averages(season: PackedByteArray, b: int) -> void:
	if b < 0:
		return
	var gp := _u16(season, b)
	_set16(season, b + 0x10, _u16(season, b + 0xe) * 100 / gp if gp != 0 else 0)
	var sa := _u16(season, b + 0x12)
	_set16(season, b + 0x14, ((sa - _u16(season, b + 0xe)) * 1000 + sa / 2) / sa if sa != 0 else 0)

# ---------------------------------------------------------------------------------------------
# a day of the league (league_play_day 0x41cc4, schedule_play_games 0x42631)
# ---------------------------------------------------------------------------------------------

## the games up to the date of game index - 1 that nobody played: mode 1 those of two human
## teams, 2 of one, 4 of none (7 all); team limits it to one team's games. With mode 7 and no
## human game left after the date the rest of the season is simulated and the play-offs begin;
## in the play-offs the rounds move on (schedule_screen2)
func play_day(index: int, team: int, mode: int) -> void:
	if index <= 0:
		return
	var career := sim_career()
	if index < 0x445 and not (index == SEASON_GAMES and game(SEASON_GAMES)[2] != 0xff and game(SEASON_GAMES)[3] != 0xff):
		_schedule_play_games(index, team, mode, career)
	else:
		_playoff_progress(team, mode, career)

func _schedule_play_games(index: int, team: int, mode: int, career: PackedByteArray) -> void:
	var target := game(index - 1)
	var day := day_index(target[0], target[1])
	var stop := false
	var last := 0
	var i := 0
	while i < SEASON_GAMES and not stop:
		var r := game(i)
		if day_index(r[0], r[1]) > day:
			if r[2] != 0xff and r[3] != 0xff and (human(r[2]) or human(r[3])):
				stop = true
		else:
			last = i
			var hc := (1 if human(r[2]) else 0) + (1 if human(r[3]) else 0)
			if not played(r) and (team == -1 or r[2] == team or r[3] == team) \
					and ((mode & 1 and hc == 2) or (mode & 4 and hc == 0) or (mode & 2 and hc == 1)):
				sim_game(i, career)
		i += 1
	if mode == 7 and not stop and last < SEASON_GAMES:
		set_games_played(SEASON_GAMES)
		for k in range(last, SEASON_GAMES):
			if not played(game(k)):
				sim_game(k, career)
		_season_end(career)

# ---------------------------------------------------------------------------------------------
# the play-offs: 16 teams (8 of each conference by points), series 0..7 the first round
# (0x444 + series * 7 + game), 8..11 the second, 12, 13 the conference finals, 14 the final
# ---------------------------------------------------------------------------------------------

func series_length() -> int:
	return (option_flags >> 12) & 7

func _team_points(t: int) -> Array:
	var teams: PackedByteArray = files["TEAMS"]
	var b := team_rec(t) + 0x28
	return [teams[b + 1] * 2 + teams[b + 3], teams[b + 1], _u16(teams, b + 4), _u16(teams, b + 6)]

## sort_teams_by_points (0x42daa): points, wins, goals for, then fewer goals against, then the
## higher team number first; `humans_only`: a computer team's standing counts as nothing
func _sort_by_points(list: Array, humans_only := false) -> void:
	for a in list.size() - 1:
		for b in range(a + 1, list.size()):
			var pa := _team_points(list[a]) if not humans_only or human(list[a]) else [0, 0, 0, 0]
			var pb := _team_points(list[b]) if not humans_only or human(list[b]) else [0, 0, 0, 0]
			var swap := false
			if pa[0] != pb[0]:
				swap = pa[0] < pb[0]
			elif pa[1] != pb[1]:
				swap = pa[1] < pb[1]
			elif pa[2] != pb[2]:
				swap = pa[2] < pb[2]
			elif pa[3] != pb[3]:
				swap = pb[3] < pa[3]
			else:
				swap = list[a] < list[b]
			if swap:
				var x: int = list[a]
				list[a] = list[b]
				list[b] = x

## schedule_rank_teams (0x42bba): each conference sorted, a division winner second if the first
## two are of the same division
func rank_teams() -> Array:
	var out: Array = []
	for c in 2:
		var n := 12 if c == 0 else 14
		var bits := 3 if c == 0 else 0xc
		var list: Array = []
		for i in n:
			list.append(Exe.i32((CONF_A if c == 0 else CONF_B) + i * 4))
		_sort_by_points(list)
		if Exe.i32(CONFERENCE_BITS + list[0] * 4) | Exe.i32(CONFERENCE_BITS + list[1] * 4) != bits:
			var k := 2
			while k < n and Exe.i32(CONFERENCE_BITS + list[0] * 4) | Exe.i32(CONFERENCE_BITS + list[k] * 4) != bits:
				k += 1
			if k < n:
				var x: int = list[k]
				list.remove_at(k)
				list.insert(1, x)
		out.append_array(list)
		if c == 0:
			out.append_array([-1, -1])
	return out

## playoff_set_series (0x42f42): home and away of the games of a series, the better team A
## (best of 7: 2-2-1-1-1, or 2-3-2 for two teams of the two divisions of a conference)
static func set_series(po: PackedByteArray, series: int, a: int, b: int, n: int) -> void:
	var base := series * 7 * 6
	var pattern: Array
	if n == 7:
		var same := Exe.i32(CONFERENCE_BITS + a * 4) | Exe.i32(CONFERENCE_BITS + b * 4) == 3
		pattern = [0, 0, 1, 1, 1, 0, 0] if same else [0, 0, 1, 1, 0, 1, 0]
	elif n == 5:
		pattern = [0, 0, 1, 1, 0]
	elif n == 3:
		pattern = [0, 1, 0]
	else:
		pattern = [0]
	for g in pattern.size():
		po[base + g * 6 + 2] = a if pattern[g] == 0 else b
		po[base + g * 6 + 3] = b if pattern[g] == 0 else a

func _playoffs() -> PackedByteArray:
	return file("SCHEDULE").slice(2 + season_games() * 6, 2 + all_games() * 6)

func _store_playoffs(po: PackedByteArray) -> void:
	var s: PackedByteArray = files["SCHEDULE"]
	var first := 2 + season_games() * 6
	for k in 0x276:
		s[first + k] = po[k]

## series_winner (0x87760): the team that won n / 2 + 1 games, -1 while undecided
static func series_winner(po: PackedByteArray, series: int, n: int) -> int:
	var need := n / 2 + 1
	var base := series * 42
	var a: int = po[base + 2]
	var b: int = po[base + 3]
	var wa := 0
	var wb := 0
	var g := 0
	while wa < need and wb < need:
		if g >= 7 or po[base + g * 6 + 4] == 0xff:
			return -1
		var home: int = po[base + g * 6 + 2]
		var hg: int = po[base + g * 6 + 4]
		var ag: int = po[base + g * 6 + 5]
		if (home == a) == (hg > ag):
			wa += 1
		else:
			wb += 1
		g += 1
	return a if wa > wb else b

## playoff_series_count (0x42221): the length of a series from its scheduled games
static func series_count(po: PackedByteArray, series: int) -> int:
	var k := 0
	while k < 7 and po[series * 42 + k * 6] != 0xff:
		k += 1
	match k:
		1:
			return 1
		2:
			return 3
		3:
			return 5 if series_winner(po, series, 5) >= 0 else 3
		4, 5:
			return 7 if series_winner(po, series, 7) >= 0 else 5
	return 7

## the human teams' play-off games in their records (+0x26c: 4 rounds x 7 offsets)
func _list_playoff_games(t: int, round_base: int, first_series_game: int, n: int, reset := false) -> void:
	if not human(t):
		return
	var teams: PackedByteArray = files["TEAMS"]
	var at := team_rec(t) + 0x26c
	if reset:
		for k in 28:
			teams.encode_s32(at + k * 4, -1)
	for g in n:
		teams.encode_s32(at + (round_base + g) * 4, (first_series_game + g) * 6 + 2)

## playoff_make_round1 (0x42fed): 1st - 8th, 2nd - 7th ... of each conference in April
func make_round1(order: Array, po: PackedByteArray, n: int) -> bool:
	for s in 8:
		_list_playoff_games(order[s], 0, 0, 0, true)
		_list_playoff_games(order[s + 14], 0, 0, 0, true)
	for s in 4:
		for t in [order[s], order[7 - s]]:
			_list_playoff_games(t, 0, SEASON_GAMES + s * 7, n)
		for t in [order[s + 14], order[21 - s]]:
			_list_playoff_games(t, 0, SEASON_GAMES + 0x1c + s * 7, n)
	for s in 4:
		set_series(po, s, order[s], order[7 - s], n)
		set_series(po, 4 + s, order[14 + s], order[21 - s], n)
	for g in n:
		for s in 8:
			po[(s * 7 + g) * 6] = 4
			po[(s * 7 + g) * 6 + 1] = 0x11 + g * 2 if s < 4 else 0x10 + g * 2
	# (schedule_screen: a human team among the 16 of the play-offs, the first 8 of each conference)
	for s in 8:
		if human(order[s]) or human(order[14 + s]):
			return true
	return false

## playoff_round1_done .. playoff_final_done: the games of a round nobody plays are simulated, the
## games a decided series did not need are taken out
## (the length of the round's series is that of the first one, taken before any is trimmed)
func round_done(po: PackedByteArray, first_series: int, count: int, career: PackedByteArray) -> void:
	var n := series_count(po, first_series)
	for s in range(first_series, first_series + count):
		var wins := {}
		for g in n:
			var base := (s * 7 + g) * 6
			var a: int = po[s * 42 + 2]
			var b: int = po[s * 42 + 3]
			if wins.get(a, 0) == n / 2 + 1 or wins.get(b, 0) == n / 2 + 1:
				for k in 4:
					po[base + k] = 0xff
				continue
			if po[base + 4] == 0xff:
				_store_playoffs(po)
				sim_game(SEASON_GAMES + s * 7 + g, career)
				var rec := game(SEASON_GAMES + s * 7 + g)
				po[base + 4] = rec[4]
				po[base + 5] = rec[5]
			var w: int = po[base + 2] if po[base + 4] > po[base + 5] else po[base + 3]
			wins[w] = wins.get(w, 0) + 1

## the first day of the next round (playoff_make_round2 / round3 / final): from the last game of
## the round's series length (that of its first series) down, the first game of that number some
## series played, in the series' order: its date, a day later for the series of `later`
## (the original's variables keep whatever they held when no game was played)
func _round_start(po: PackedByteArray, first_series: int, count: int, later: Array) -> Vector2i:
	for g in range(series_count(po, first_series) - 1, -1, -1):
		for k in count:
			var base := ((first_series + k) * 7 + g) * 6
			if po[base + 4] != 0xff:
				return Vector2i(po[base], po[base + 1] + (1 if later.has(k) else 0))
	return Vector2i(4, 1)

## the winners of two series in the seeding order: a better seed that won keeps its place (`length`:
## the series' length, that of the round's first series for all of them)
func _winners(po: PackedByteArray, series: Array, length: int) -> Array:
	var slots := []
	slots.resize(series.size() * 2)
	slots.fill(-1)
	for k in series.size():
		var s: int = series[k]
		var w := series_winner(po, s, length)
		if w == po[s * 42 + 2]:
			slots[k] = w
		else:
			slots[slots.size() - 1 - k] = w
	var out: Array = []
	for w in slots:
		if w >= 0 and w < 26:
			out.append(w)
	return out

## playoff_make_round2 / round3 / final: the next round's series, dates after the last game
func make_next_round(po: PackedByteArray, round_index: int) -> bool:
	var n := series_length()
	var any := false
	match round_index:
		1:
			var d := _round_start(po, 0, 8, [0, 1, 2, 3])
			for g in n:
				for s in [10, 11]:
					var dt := normalize_date(d.x, d.y)
					po[(s * 7 + g) * 6] = dt.x
					po[(s * 7 + g) * 6 + 1] = dt.y
				for s in [8, 9]:
					var dt := normalize_date(d.x, d.y + 1)
					po[(s * 7 + g) * 6] = dt.x
					po[(s * 7 + g) * 6 + 1] = dt.y
				d.y += 2
			for c in 2:
				var w := _winners(po, [c * 4, c * 4 + 1, c * 4 + 2, c * 4 + 3], series_count(po, 0))
				if w.size() < 4:
					continue
				set_series(po, 8 + c * 2, w[0], w[3], n)
				set_series(po, 9 + c * 2, w[1], w[2], n)
				for k in 4:
					var s := 8 + c * 2 + (0 if k == 0 or k == 3 else 1)
					_list_playoff_games(w[k], 7, SEASON_GAMES + s * 7, n)
					any = any or human(w[k])
		2:
			var d := _round_start(po, 8, 4, [0, 1])
			for g in n:
				for s in [12, 13]:
					var dt := normalize_date(d.x, d.y + (0 if s == 13 else 1))
					po[(s * 7 + g) * 6] = dt.x
					po[(s * 7 + g) * 6 + 1] = dt.y
				d.y += 2
			for c in 2:
				var w := _winners(po, [8 + c * 2, 9 + c * 2], series_count(po, 8))
				if w.size() < 2:
					continue
				set_series(po, 12 + c, w[0], w[1], n)
				for t in w:
					_list_playoff_games(t, 14, SEASON_GAMES + (12 + c) * 7, n)
					any = any or human(t)
		3:
			var d := _round_start(po, 12, 2, [1])
			for g in n:
				d.y += 2
				var dt := normalize_date(d.x, d.y)
				d = dt
				po[(14 * 7 + g) * 6] = dt.x
				po[(14 * 7 + g) * 6 + 1] = dt.y
			var length := series_count(po, 12)
			var f: Array = [series_winner(po, 12, length), series_winner(po, 13, length)]
			if f[0] >= 0 and f[1] >= 0:
				# (playoff_make_final reads the finalists' records only for human teams: a computer
				# team's standing is whatever the stack held, taken as nothing here)
				_sort_by_points(f, true)
				set_series(po, 14, f[0], f[1], n)
				for t in f:
					_list_playoff_games(t, 21, SEASON_GAMES + 14 * 7, n)
					any = any or human(t)
	return any

const ROUND_SERIES := [[0, 8], [8, 4], [12, 2], [14, 1]]

## playoff_advance (0x44899): the rounds from `round_index` played to the end; the awards
func _advance(po: PackedByteArray, round_index: int, career: PackedByteArray) -> void:
	for r in range(round_index, 4):
		round_done(po, ROUND_SERIES[r][0], ROUND_SERIES[r][1], career)
		if r < 3:
			make_next_round(po, r + 1)
		_store_playoffs(po)
	set_games_played(ALL_GAMES)
	season_over = true

## schedule_screen (0x428ab): the regular season is over: the first round, all of the play-offs
## when no human team is in them
func _season_end(career: PackedByteArray) -> void:
	var order := rank_teams()
	var po := _playoffs()
	for k in po.size():
		po[k] = 0xff
	var humans_in := make_round1(order, po, series_length())
	_store_playoffs(po)
	if not humans_in:
		_advance(po, 0, career)

## schedule_screen2 (0x44a41): when no human team has a play-off game left in the round, the
## round is finished and the next one made (all the rest when no human team is in it, playoff_advance)
func _playoff_progress(team: int, mode: int, career: PackedByteArray) -> void:
	var po := _playoffs()
	for s in 15:
		for g in 7:
			var base := (s * 7 + g) * 6
			if po[base + 2] != 0xff and po[base + 3] != 0xff and (human(po[base + 2]) or human(po[base + 3])) \
					and po[base] != 0xff and po[base + 1] != 0xff and (po[base + 4] == 0xff or po[base + 5] == 0xff):
				return
	if mode != 7 or team != -1:
		return
	var h := games_played()
	var r := 0
	if h < 0x47c:
		r = 0
	elif h < 0x498:
		r = 1
	elif h < 0x4a6:
		r = 2
	elif h < ALL_GAMES:
		r = 3
	else:
		return
	round_done(po, ROUND_SERIES[r][0], ROUND_SERIES[r][1], career)
	_store_playoffs(po)
	if r == 3:
		set_games_played(ALL_GAMES)
		season_over = true
		return
	var humans_next := make_next_round(po, r + 1)
	_store_playoffs(po)
	if not humans_next:
		_advance(po, r + 1, career)
	# the round's mark, written over playoff_advance's end of the play-offs after the first and the
	# second round (the later days run the rounds after it again, the awards with them)
	set_games_played([0x47c, 0x498, 0x4a6 if humans_next else ALL_GAMES][r])

## playoff_trim_series (0x41f64): a decided series does not need its remaining games
func trim_series(index: int) -> void:
	if index < season_games():
		return
	var series_first := index - (index - season_games()) % 7
	var number := original_number(index)
	var round_base := 0 if number < 0x47c else (7 if number < 0x498 else (14 if number < 0x4a6 else 21))
	var count := 0
	var first := game(series_first)
	for g in 7:
		var r := game(series_first + g)
		if r[2] != 0xff and r[3] != 0xff:
			count += 1
	var need := (count + 1) / 2
	var wins := {}
	var teams: PackedByteArray = files["TEAMS"]
	# (the record read last: the 7th of the series after the count; a game taken out is that record
	# with its date and score cleared, so it takes the teams of the game read before it)
	var buf := game(series_first + 6)
	for g in count:
		if wins.get(first[2], 0) == need or wins.get(first[3], 0) == need:
			buf[0] = 0xff
			buf[1] = 0xff
			buf[4] = 0xff
			buf[5] = 0xff
			set_game(series_first + g, buf)
			# (both teams' play-off game entries, human or not)
			for t in [first[2], first[3]]:
				teams.encode_s32(team_rec(t) + 0x26c + (round_base + g) * 4, -1)
		else:
			buf = game(series_first + g)
			if played(buf):
				var w: int = buf[2] if buf[4] > buf[5] else buf[3]
				wins[w] = wins.get(w, 0) + 1

# ---------------------------------------------------------------------------------------------
# the result of a played game (season_record_result 0x3626d)
# ---------------------------------------------------------------------------------------------

## the team record's season (or play-off) block, the three stars, the skaters who dressed (the
## line table without its 8 scratches) and the goalies who played (the goalie of record is the
## one in the net at the winning goal, from the game summary)
func record_result(team: int, side: int, index: int, sim: Sim) -> void:
	var teams: PackedByteArray = files["TEAMS"]
	var season: PackedByteArray = files["SEASON"]
	var key: PackedByteArray = files["KEY"]
	var playoffs := index >= season_games()
	var b := team_rec(team) + (0x3a if playoffs else 0x28)
	var mine: Team = sim.teams[side]
	var other: Team = sim.teams[side ^ 1]
	var hg: int = sim.teams[0].goals
	var ag: int = sim.teams[1].goals
	_add8(teams, b, 1)
	var winner := -1
	var gwg := 0
	if hg > ag:
		winner = 0
		gwg = ag + 1
		_add8(teams, b + (1 if side == 0 else 2), 1)
	elif ag > hg:
		winner = 1
		gwg = hg + 1
		_add8(teams, b + (2 if side == 0 else 1), 1)
	else:
		_add8(teams, b + 3, 1)
	_add16(teams, b + 4, mine.goals)
	_add16(teams, b + 6, other.goals)
	_add16(teams, b + 0xa, mine.power_plays)
	_add16(teams, b + 8, mine.pp_goals)
	_add16(teams, b + 0xe, other.power_plays)
	_add16(teams, b + 0xc, other.pp_goals)
	# the penalty minutes of the other team's record (+0xc), as the original adds them
	_add16(teams, b + 0x10, other.penalty_minutes)
	# the stars
	for k in mini(sim.stars.size(), 3):
		var st: Array = sim.stars[k]
		if st[0] != side:
			continue
		var kk := key_of(team, st[1])
		if kk < 0:
			continue
		var s := key_i32(kk, 0x2c)
		if key[kk + 2] == 0x47:
			_add16(season, s + 0x30 + k * 2, 1)
		else:
			_add16(season, s + 0x28 + k * 2, 1)
	# the goalies of record: a tie, the goalies in the nets at the end (the line tables, goalie
	# requests); else none until the game summary's goals: whenever the winner's goal count stands at
	# the winning goal, the goal's goalies (its own team's first: a later goal of the loser while it
	# stands takes them again, the loser's goalie for the winner)
	var lt := Lines.line_table(mine)
	var in_net := [0xff, 0xff]
	if winner < 0:
		in_net = [InfoPanel._goalie_byte(sim, 0), InfoPanel._goalie_byte(sim, 1)]
	else:
		var n := [0, 0]
		for r: PackedByteArray in sim.gs_records:
			if r[0] != 1:
				continue
			n[0 if r[1] == 0 else 1] += 1
			if n[winner] == gwg:
				in_net[winner] = r[9]
				in_net[winner ^ 1] = r[10]
	var of_record: int = Entity.to_s8(in_net[side])
	# the skaters: a Custom league credits the pre-game appearance snapshot,
	# so a scratch or a player already unavailable before the match is not
	# credited (the final line table would also have lost an in-game injury,
	# so it is not the source). An Original league keeps the original
	# scratch-tail loop byte-for-byte (the reference golden pins it).
	var skaters: Array = []
	if is_custom_league():
		for p: int in _dressed_skaters(mine):
			skaters.append(p)
	else:
		var scratched := {}
		for k in 8:
			if lt.size() > 0x28 + k and lt[0x28 + k] < 25:
				scratched[lt[0x28 + k]] = true
		for p in 25:
			if not scratched.has(p):
				skaters.append(p)
	for p: int in skaters:
		var kk := key_of(team, p)
		if kk < 0:
			continue
		var s := key_i32(kk, 0x2c) + (0x12 if playoffs else 0)
		var st: PackedInt32Array = mine.player_stats[p]
		_add16(season, s, 1)
		_add16(season, s + 2, st[Team.ST_GOALS])
		_add16(season, s + 4, st[Team.ST_ASSISTS])
		_add16(season, s + 6, st[Team.ST_GOALS] + st[Team.ST_ASSISTS])
		_add16(season, s + 0xc, st[Team.ST_PIM])
		_add16(season, s + 0x10, st[Team.ST_PLUS_MINUS])
		_add16(season, s + 8, st[Team.ST_PPG])
		_add16(season, s + 0xa, st[Team.ST_SHG])
		_add16(season, s + 0xe, st[Team.ST_SHOTS])
	# the goalies dressed (line table +0x24, +0x25) who played
	var dressed := {}
	for k in 2:
		if lt.size() > 0x24 + k and lt[0x24 + k] >= 25 and lt[0x24 + k] < 28:
			dressed[lt[0x24 + k] - 25] = true
	for g in 3:
		var kk := key_of(team, 25 + g)
		if kk < 0 or not dressed.has(g):
			continue
		var gst: PackedInt32Array = mine.goalie_stats[g]
		if gst[0] == 0:
			continue
		var s := key_i32(kk, 0x2c) + (0x16 if playoffs else 0)
		_add16(season, s, 1)
		_add16(season, s + 0xc, gst[0] / 60)
		_add16(season, s + 0x12, gst[1])
		_add16(season, s + 0xe, gst[2])
		if of_record == g + 0x19:
			if winner < 0:
				_add16(season, s + 6, 1)
			elif winner == side:
				_add16(season, s + 2, 1)
			else:
				_add16(season, s + 4, 1)
			if other.goals == 0:
				_add16(season, s + 8, 1)
		_goalie_averages(season, s)

## after a game of a human team (league_calendar_flow): its score in the schedule, the games
## played, the end of a decided series; its statistics, then the games up to its date
## (league_play_day mode 2 for the skipped games of the team, mode 7 for everybody's, the merge)
func game_played(index: int, sim: Sim) -> void:
	var rec := game(index)
	rec[4] = sim.teams[0].goals
	rec[5] = sim.teams[1].goals
	set_game(index, rec)
	if index < SEASON_GAMES:
		if games_played() < index + 1:
			set_games_played(index + 1)
	else:
		trim_series(index)
	for side in 2:
		if human(rec[2 + side]):
			record_result(rec[2 + side], side, index, sim)
	play_day(index if index < SEASON_GAMES else index - 1, rec[2] if human(rec[2]) else rec[3], 2)
	play_day(games_played() if index < SEASON_GAMES else index, -1, 7)

# ---------------------------------------------------------------------------------------------
# a play-off series of its own (New Play-Off Series: stanley_cup_tree_screen 0x86696,
# cup_tree_seed_bracket 0x86e8b, cup_tree_pick_teams 0x870b6, load_schedule_db 0x8721f,
# schedule_build_bracket 0x875a3, playoff_eliminate_round1..3, schedule_advance_round1..final):
# the two teams of the locker room meet; in the same conference in the first round, else in the
# final, the rounds before played out with them winning
# ---------------------------------------------------------------------------------------------

const TEAM_CONFERENCE := 0xc5581     # unk_c5581: 3 western, 12 eastern

static func conference(t: int) -> int:
	return Exe.i32(TEAM_CONFERENCE + t * 4)

## randomrange(n) of the match code (the same generator here)
static func _randomrange(n: int) -> int:
	return rand() % n

## cup_tree_seed_bracket: 16 places, eight of each conference at random; the two teams at the
## ends of their conference (same conference) or at random places of different halves
static func seed_bracket(home: int, away: int) -> Array:
	var slots: Array = []
	slots.resize(16)
	slots.fill(-16)
	for i in 8:
		for marker in [-3, -12]:
			var k := _randomrange(16)
			while slots[k] != -16:
				k = (k + 1) % 16
			slots[k] = marker
	var ch := conference(home)
	var ca := conference(away)
	if ch == ca:
		for i in 16:
			if -slots[i] == ch:
				slots[i] = home
				break
		for i in range(15, -1, -1):
			if -slots[i] == ca:
				slots[i] = away
				break
	else:
		var a := _randomrange(3)
		var ih := -1
		var c := -1
		while c != a:
			ih += 1
			if -slots[ih] == ch:
				c += 1
		slots[ih] = home
		var b := _randomrange(4 - a)
		var ia := -1
		c = -1
		while c != a + b:
			ia += 1
			if -slots[ia] == ca:
				c += 1
		slots[ia] = away
		if ia < ih:
			slots[ih] = away
			slots[ia] = home
			for i in 16:
				if -slots[i] == ch:
					slots[i] = -ca
				elif -slots[i] == ca:
					slots[i] = -ch
	_pick_teams(slots, 3, 0, 12, home, away)
	_pick_teams(slots, 0xc, 12, 14, home, away)
	return slots

## cup_tree_pick_teams: eight other teams of a conference (CONF_A + base, n of them), the first
## two of different divisions, into the places of the conference's marker
static func _pick_teams(slots: Array, mask: int, base: int, n: int, home: int, away: int) -> void:
	var used := 0
	for t in [home, away]:
		if Exe.i32(CONFERENCE_BITS + t * 4) & mask:
			for i in n:
				if Exe.i32(CONF_A + (base + i) * 4) == t:
					used |= 1 << i
	var pick: Array = []
	for k in 8:
		var r := _randomrange(n)
		while used & (1 << r):
			r = _randomrange(n)
		used |= 1 << r
		pick.append(r)
	var div0 := Exe.i32(CONFERENCE_BITS + Exe.i32(CONF_A + (base + pick[0]) * 4) * 4)
	if div0 == Exe.i32(CONFERENCE_BITS + Exe.i32(CONF_A + (base + pick[1]) * 4) * 4):
		var k := 2
		while k < 8 and div0 == Exe.i32(CONFERENCE_BITS + Exe.i32(CONF_A + (base + pick[k]) * 4) * 4):
			k += 1
		if k < 8:
			var x: int = pick[1]
			pick[1] = pick[k]
			pick[k] = x
	var j := 0
	for i in 16:
		if -slots[i] == mask and j < 8:
			slots[i] = Exe.i32(CONF_A + (base + pick[j]) * 4)
			j += 1

## the play-off series as a league of its own (NAME.PO): the season counts as played, the first
## round of the seeded places, the rounds before the two teams meet are played out
static func create_series(series_name: String, sources: Dictionary, settings: PackedByteArray, home: int, away: int) -> League:
	var l := League.create(series_name, sources, [home, away], false, settings)
	l.dir = root().path_join(l.name + ".PO")
	for i in SEASON_GAMES:
		var r := l.game(i)
		r[0] = 0xff
		r[1] = 0xff
		l.set_game(i, r)
	l.set_games_played(SEASON_GAMES)
	var slots := seed_bracket(home, away)
	var po := l._playoffs()
	for k in po.size():
		po[k] = 0xff
	var n := l.series_length()
	for c in 2:
		var conf_teams: Array = []
		for t in slots:
			if conference(t) == (3 if c == 0 else 12):
				conf_teams.append(t)
		for s in 4:
			set_series(po, c * 4 + s, conf_teams[s], conf_teams[7 - s], n)
	for g in n:
		for s in 8:
			var dt := normalize_date(4, (0x11 if s < 4 else 0x10) + g * 2)
			po[(s * 7 + g) * 6] = dt.x
			po[(s * 7 + g) * 6 + 1] = dt.y
	l._store_playoffs(po)
	l.series_slots = slots
	if conference(home) != conference(away):
		var career := l.sim_career()
		for r in 3:
			l._force_round(r, [home, away], career)
			po = l._playoffs()
			l.make_next_round(po, r + 1)
			l._store_playoffs(po)
		l.set_games_played(0x4a6)
	return l

var series_slots: Array = []

## playoff_eliminate_round*: the series of a round played out, the two teams winning theirs
func _force_round(r: int, teams: Array, career: PackedByteArray) -> void:
	var first: int = ROUND_SERIES[r][0]
	for s in range(first, first + ROUND_SERIES[r][1]):
		var base := SEASON_GAMES + s * 7
		var a := game(base)[2]
		var b := game(base)[3]
		var forced_team := a if teams.has(a) else (b if teams.has(b) else -1)
		var n := series_length()
		var wins := {}
		for g in n:
			var rec := game(base + g)
			if rec[0] == 0xff:
				continue
			if wins.get(a, 0) == n / 2 + 1 or wins.get(b, 0) == n / 2 + 1:
				rec[0] = 0xff
				rec[1] = 0xff
				rec[2] = 0xff
				rec[3] = 0xff
				set_game(base + g, rec)
				continue
			if not played(rec):
				var forced := -1
				if forced_team >= 0:
					forced = 0 if rec[2] == forced_team else 1
				sim_game(base + g, career, forced)
				rec = game(base + g)
			var w: int = rec[2] if rec[4] > rec[5] else rec[3]
			wins[w] = wins.get(w, 0) + 1

## the bracket for the screens: per series [team A, team B, wins A, wins B] (-1 when not set)
func bracket() -> Array:
	var po := _playoffs()
	var out: Array = []
	for s in 15:
		var a: int = po[s * 42 + 2]
		var b: int = po[s * 42 + 3]
		var wa := 0
		var wb := 0
		for g in 7:
			var base := (s * 7 + g) * 6
			if po[base] == 0xff or po[base + 4] == 0xff:
				continue
			var w: int = po[base + 2] if po[base + 4] > po[base + 5] else po[base + 3]
			if w == a:
				wa += 1
			elif w == b:
				wb += 1
		out.append([a if a < 26 else -1, b if b < 26 else -1, wa, wb])
	return out

