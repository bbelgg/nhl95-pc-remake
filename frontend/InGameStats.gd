class_name InGameStats
extends RefCounted
## The in-game Player Stats and Period Stats screens' data model. Every function
## here is static and tree-free so the tests drive the sorting, goalie save
## percentage and period aggregation headlessly; the drawing/input lives in
## FrontEnd (pause_player_stats / pause_period_stats), mirroring how BoxScore
## feeds the existing Game Statistics screen.
##
## Current-match statistics only: Sim.new_game calls Team.reset_stats, so an
## exhibition's numbers vanish with the match and nothing here reads SEASON.DB.
##
## Individual collection already exists in the engine (no new instrumentation):
##   - skater goals, assists, penalty minutes, plus/minus, PP/SH/EN goals and
##     shots: Team.player_stats, written by Rules.goal / Rules.penalty and
##     PuckLogic.shot_landed (the shot is attributed to sim.last_shooter);
##   - goalie time, shots against and goals against: Team.goalie_stats, written
##     by PuckLogic.shot_landed (+1 shot against) and Rules.goal (+1 goal);
##   - per-period goals and shots: the game summary's type-4 records
##     (Sim.gs_records, one per finished period from summary_close_period) plus
##     the running Sim.gs_trailer, both fed by InfoPanel.record_goal (goals) and
##     PuckLogic.shot_landed (shots). Nothing is derived from team totals.

# Player Stats sort columns, in the RIGHT button's cycle order. Plus/Minus and
# Shooting % follow the original skater columns (the original's leader sort
# categories add them after the penalty minutes).
const COL_GOALS := 0
const COL_ASSISTS := 1
const COL_POINTS := 2
const COL_SHOTS := 3
const COL_PIM := 4
const COL_PLUSMINUS := 5
const COL_PCT := 6
const COLUMNS := ["Goals", "Assists", "Points", "Shots on Goal", "Penalty Minutes",
	"Plus/Minus", "Shooting %"]
const SHORT_COLUMNS := ["G", "A", "P", "SOG", "PIM", "+/-", "Pct"]

## league-only skater columns appended at the ends of the in-game set: Games
## Played on the left of the numeric block and the current point streak on the
## right. They are never part of the in-game / exhibition view.
const COL_GP := 7
const COL_PS := 8
const LEAGUE_COLUMNS := [COL_GP, COL_GOALS, COL_ASSISTS, COL_POINTS, COL_SHOTS,
	COL_PIM, COL_PLUSMINUS, COL_PCT, COL_PS]

## the sort cycle Goals -> Assists -> Points -> Shots on Goal -> Penalty Minutes
## -> Plus/Minus -> Shooting % -> Goals
static func next_column(c: int) -> int:
	return (c + 1) % COLUMNS.size()

## The Player Stats view sequence, leftmost first: the goalie view, then the
## seven skater sort columns (Goals, Assists, Points, Shots on Goal, Penalty
## Minutes, Plus/Minus, Shooting %). RIGHT steps forward and LEFT backward,
## both wrapping, so the goalie view is a special view at the leftmost end and
## not a sort category: LEFT from Goals opens it, RIGHT from it returns to
## Goals sorted, and the two ends wrap (right of Shooting % is the goalie view,
## left of the goalie view is Shooting %). Returns {"goalie": bool, "col": int}.
static func step_view(goalie: bool, col: int, dir: int) -> Dictionary:
	var n := COLUMNS.size() + 1
	var idx := 0 if goalie else clampi(col, 0, COLUMNS.size() - 1) + 1
	idx = (idx + dir + n) % n
	if idx == 0:
		return {"goalie": true, "col": COL_GOALS}
	return {"goalie": false, "col": idx - 1}

static func column_label(c: int) -> String:
	return str(COLUMNS[clampi(c, 0, COLUMNS.size() - 1)])

static func short_label(c: int) -> String:
	return str(SHORT_COLUMNS[clampi(c, 0, SHORT_COLUMNS.size() - 1)])

## the league view sequence, leftmost first: the goalie view, then Games
## Played, the seven in-game skater sorts, and the point streak. RIGHT/LEFT
## wrap through all of them, so PS is a normal neighbour of Shooting %/the
## goalie view rather than an unreachable display-only column.
static func league_step_view(goalie: bool, col: int, dir: int) -> Dictionary:
	var n := LEAGUE_COLUMNS.size() + 1
	var idx := 0
	if not goalie:
		var at := LEAGUE_COLUMNS.find(col)
		idx = at + 1 if at >= 0 else 1
	idx = (idx + dir + n) % n
	if idx == 0:
		return {"goalie": true, "col": COL_GOALS}
	return {"goalie": false, "col": int(LEAGUE_COLUMNS[idx - 1])}

static func league_column_label(c: int) -> String:
	if c == COL_GP:
		return "Games Played"
	if c == COL_PS:
		return "Point Streak"
	return column_label(c)

static func league_short_label(c: int) -> String:
	if c == COL_GP:
		return "GP"
	if c == COL_PS:
		return "PS"
	return short_label(c)

## evenly spaced right-alignment edges for `n` numeric columns spanning
## `first` .. `last` (used by the front-end tables: the in-game Player Stats
## columns are a hand-tuned constant, the league tables derive theirs so the
## widest set still fits the full 880-wide photo canvas)
static func even_edges(first: int, last: int, n: int) -> Array:
	var out: Array = []
	if n <= 0:
		return out
	for i in n:
		out.append(first + int(round(float(i + 1) * float(last - first) / float(n))))
	return out

## the value a skater's 8-field stat record contributes to a sort column
## (points are goals + assists; a zero-shots player sorts last on Shooting %,
## never as a fabricated 0%)
static func column_value(stats: PackedInt32Array, c: int) -> int:
	if stats.size() < 8:
		return 0
	match c:
		COL_ASSISTS:
			return stats[Team.ST_ASSISTS]
		COL_POINTS:
			return stats[Team.ST_GOALS] + stats[Team.ST_ASSISTS]
		COL_SHOTS:
			return stats[Team.ST_SHOTS]
		COL_PIM:
			return stats[Team.ST_PIM]
		COL_PLUSMINUS:
			return stats[Team.ST_PLUS_MINUS]
		COL_PCT:
			var sog := stats[Team.ST_SHOTS]
			if sog <= 0:
				return -1
			return int(round(float(stats[Team.ST_GOALS]) * 1000.0 / float(sog)))
		_:
			return stats[Team.ST_GOALS]

## a skater's displayed plus/minus: signed ("+3", "-2", "0")
static func plus_minus_text(pm: int) -> String:
	return "+%d" % pm if pm > 0 else str(pm)

## a skater's shooting percentage, one decimal ("12.5"), "-" with no shot on
## goal (never a division by zero)
static func shooting_percentage(goals: int, shots: int) -> String:
	if shots <= 0:
		return "-"
	return "%.1f" % (float(goals) * 100.0 / float(shots))

## a player's display name: "First Last", else "#NN", never empty for a
## rostered slot
static func player_name(team: Team, r: int) -> String:
	var first := team.first_names[r] if r >= 0 and r < team.first_names.size() else ""
	var last := team.last_names[r] if r >= 0 and r < team.last_names.size() else ""
	var nm := ("%s %s" % [first, last]).strip_edges()
	if nm == "":
		nm = "#%d" % player_number(team, r)
	return nm

static func player_number(team: Team, r: int) -> int:
	return int(team.numbers[r]) if r >= 0 and r < team.numbers.size() else 0

## deterministic order: the higher column value first, then more goals, then
## more assists, then the lower roster index (never the display name, so equal
## players keep a stable order across redraws)
static func _before(x: Dictionary, y: Dictionary, _c: int) -> bool:
	if int(x["value"]) != int(y["value"]):
		return int(x["value"]) > int(y["value"])
	if int(x["g"]) != int(y["g"]):
		return int(x["g"]) > int(y["g"])
	if int(x["a"]) != int(y["a"]):
		return int(x["a"]) > int(y["a"])
	return int(x["roster"]) < int(y["roster"])

## the current team's skaters with the seven displayed columns, sorted for the
## active column: [{roster, number, name, g, a, p, sog, pim, pm, pct, value}].
## `extra` supplies the league-only GP / PS value per roster slot when the
## active sort is one of those columns; the sort is still the same descending,
## deterministic tie order as every other column.
static func player_rows(team: Team, col: int, extra: Dictionary = {}) -> Array:
	var out: Array = []
	for r in 25:
		if not Lines.roster_exists(team, r):
			continue
		var st: PackedInt32Array = team.player_stats[r]
		var g := int(st[Team.ST_GOALS])
		var sog := int(st[Team.ST_SHOTS])
		var value := column_value(st, col)
		if col == COL_GP or col == COL_PS:
			value = int(extra.get(r, 0))
		out.append({"roster": r, "number": player_number(team, r),
			"name": player_name(team, r),
			"g": g, "a": int(st[Team.ST_ASSISTS]),
			"p": g + int(st[Team.ST_ASSISTS]),
			"sog": sog, "pim": int(st[Team.ST_PIM]),
			"pm": int(st[Team.ST_PLUS_MINUS]),
			"pct": shooting_percentage(g, sog),
			"value": value})
	out.sort_custom(func(x: Dictionary, y: Dictionary) -> bool: return _before(x, y, col))
	return out

## "0.911"; zero shots against can never divide (shows ".000")
static func save_percentage(saves: int, shots_against: int) -> String:
	if shots_against <= 0:
		return ".000"
	return "%.3f" % (float(saves) / float(shots_against))

## a goalie's goals against average, exactly as the original stores it
## (decomp_042295.c:2268: GAA x 100 = GA x 100 / GP — goals per game, two
## decimals). With no game played the value is "-" (never a fabricated 0.00).
static func goals_against_average(ga: int, gp: int) -> String:
	if gp <= 0:
		return "-"
	return "%.2f" % (float(ga) / float(gp))

## the current team's goalies with the nine displayed columns: games played,
## minutes, goals against average, wins, losses, ties, goals against, shots
## against and save percentage. Ice time is kept in seconds (shown as minutes);
## GAA is the original GA / GP.
## [{roster, number, name, gp, min, gaa, w, l, t, ga, sa, pct}]
static func goalie_rows(team: Team) -> Array:
	var out: Array = []
	for g in 3:
		var r := 25 + g
		if not Lines.roster_exists(team, r):
			continue
		var gs: PackedInt32Array = team.goalie_stats[g]
		var secs := int(gs[0]) if gs.size() > 0 else 0
		var shots := int(gs[1]) if gs.size() > 1 else 0
		var ga := int(gs[2]) if gs.size() > 2 else 0
		var saves := maxi(0, shots - ga)
		var minutes := int(round(float(secs) / 60.0))
		# games played: the recorded season total when the roster carries it
		# (the cumulative league page), else one game once he has played (a live
		# or just-finished match) — never invented
		var gp := int(team.goalie_gp[g]) if g < team.goalie_gp.size() else (1 if secs > 0 else 0)
		# wins / losses / ties: the recorded season split when known (the
		# cumulative league page); blank for a live match, whose record is only
		# decided at the final whistle
		var wlt: PackedInt32Array = team.goalie_wlt[g] if g < team.goalie_wlt.size() else PackedInt32Array([0, 0, 0])
		out.append({"roster": r, "number": player_number(team, r),
			"name": player_name(team, r), "gp": gp, "min": minutes,
			"gaa": goals_against_average(ga, gp),
			"w": int(wlt[0]), "l": int(wlt[1]), "t": int(wlt[2]),
			"ga": ga, "sa": shots, "pct": save_percentage(saves, shots)})
	return out

## "1", "2", "3", "OT", "OT2", ... for the 0-based period index
static func period_label(i: int) -> String:
	if i < 3:
		return str(i + 1)
	if i == 3:
		return "OT"
	return "OT%d" % (i - 2)

static func _period_row(i: int, rec: PackedByteArray) -> Dictionary:
	return {"period": i + 1, "label": period_label(i),
		"home_goals": int(rec[1]), "home_shots": int(rec[2]),
		"away_goals": int(rec[3]), "away_shots": int(rec[4])}

## the current match's periods with their goals and shots: one row per finished
## period (the summary's type-4 records) plus the running period while it is
## being played. The running period is included only when sim.period still
## points inside it, so a finished game never shows a phantom empty period.
static func period_rows(sim: Sim) -> Array:
	var completed: Array = []
	for rec: PackedByteArray in sim.gs_records:
		if rec.size() >= 5 and rec[0] == 4:
			completed.append(rec)
	var out: Array = []
	for i in completed.size():
		out.append(_period_row(i, completed[i]))
	if sim.period >= completed.size():
		out.append(_period_row(completed.size(), sim.gs_trailer))
	return out

## the per-period goals/shots summed, for reconciliation with Team.goals and
## Team.shots (the authoritative team totals)
static func period_totals(rows: Array) -> Dictionary:
	var hg := 0
	var ag := 0
	var hs := 0
	var ass := 0
	for e: Dictionary in rows:
		hg += int(e["home_goals"])
		ag += int(e["away_goals"])
		hs += int(e["home_shots"])
		ass += int(e["away_shots"])
	return {"home_goals": hg, "away_goals": ag, "home_shots": hs, "away_shots": ass}

## the Player Stats table headers: the name column, the seven in-game columns
## and, for the league context, Games Played on the left and the current point
## streak on the right. The in-game / exhibition view passes neither.
static func player_stat_headers(with_ps := false, with_gp := false) -> Array:
	var out: Array = ["Player"]
	if with_gp:
		out.append("GP")
	out.append_array(SHORT_COLUMNS)
	if with_ps:
		out.append("PS")
	return out
