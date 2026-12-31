class_name GameLog
extends RefCounted
## A stored league fixture's game summary (GSUMMARY.DB bytes, as the Custom
## League sidecar keeps them under SUMMARY/<index>.DB) read back as a
## chronological event log and as per-team / per-player game totals. Pure and
## headless-testable: it never names an autoload and resolves no player names
## (callers hold the league's KEY.DB). The record layouts are the ones
## InfoPanel writes: a goal is (1, team, scorer, assist1, assist2, flags,
## period, mm, ss, goalie, goalie), a penalty is (2, team, player, kind,
## minutes, period, mm, ss), an injury is (3, team, player, for_game, period,
## mm, ss) and a period is (4, home goals, home shots, away goals, away shots).

const KIND_GOAL := 1
const KIND_PENALTY := 2
const KIND_INJURY := 3
const KIND_PERIOD := 4

const FLAG_SH := 2      # goal_flags: short handed
const FLAG_PP := 4      # goal_flags: power play
const FLAG_EN := 8      # goal_flags: empty net

## every goal, penalty and injury of a summary in the order the original
## recorded them (chronological within the game), each as
## {kind, period, mm, ss, side, roster, a1, a2, flags, minutes, infract}. `side`
## is the summary's team index (0 = the fixture's home team, 1 = its away team),
## exactly as the in-game summary reads it with teams[rec[1] & 1]; it is NOT a
## league team index and must be resolved against the fixture before a name or
## abbreviation is looked up. The infraction code is meaningful for penalties
## only. Period records (the period separator and its goals/shots) are not events.
static func events(data: PackedByteArray) -> Array:
	var out: Array = []
	for rec: PackedByteArray in Sim.summary_records(data):
		match rec[0]:
			KIND_GOAL:
				out.append({"kind": KIND_GOAL, "period": rec[6], "mm": rec[7],
					"ss": rec[8], "side": rec[1], "roster": rec[2],
					"a1": rec[3], "a2": rec[4], "flags": rec[5], "minutes": 0,
					"infract": 0})
			KIND_PENALTY:
				out.append({"kind": KIND_PENALTY, "period": rec[5], "mm": rec[6],
					"ss": rec[7], "side": rec[1], "roster": rec[2],
					"a1": 0xff, "a2": 0xff, "flags": 0, "minutes": rec[4],
					"infract": rec[3]})
			KIND_INJURY:
				# InfoPanel writes +1 for "out for the game" and -1 (0xff) for
				# "out for the period"; read it as the signed byte it is (the
				# in-game screen does the same). A raw != 0 test calls both a
				# game injury and mislabels a period announcement.
				out.append({"kind": KIND_INJURY, "period": rec[4], "mm": rec[5],
					"ss": rec[6], "side": rec[1], "roster": rec[2],
					"a1": 0xff, "a2": 0xff, "flags": 0, "minutes": 0,
					"infract": 0, "for_game": Entity.to_s8(int(rec[3])) > 0})
	return out

## the per-period goals and shots from the type-4 records, one entry per
## finished period plus the running trailer (which the caller may keep or drop),
## each as {period, home_goals, home_shots, away_goals, away_shots}
static func period_rows(data: PackedByteArray) -> Array:
	var out: Array = []
	for rec: PackedByteArray in Sim.summary_records(data):
		if rec[0] != KIND_PERIOD:
			continue
		out.append({"period": out.size() + 1, "home_goals": rec[1],
			"home_shots": rec[2], "away_goals": rec[3], "away_shots": rec[4]})
	return out

## the game's finished periods. Every type-4 record is a real period: a stored
## finished match leaves the final period in the trailer (MatchSetup.set_game_over
## skips leave_match_video's close on the last period), so none is dropped.
static func finished_periods(data: PackedByteArray) -> Array:
	return period_rows(data)

## the final score derived from the period records, [home, away]
static func period_score(data: PackedByteArray) -> Array:
	var score := [0, 0]
	for r: Dictionary in finished_periods(data):
		score[0] += int(r["home_goals"])
		score[1] += int(r["away_goals"])
	return score

## per-team game totals from a stored summary, [home, away], each
## {goals, shots, pp_goals, sh_goals, pim, penalties}
static func team_totals(data: PackedByteArray) -> Array:
	var t := [{"goals": 0, "shots": 0, "pp_goals": 0, "sh_goals": 0, "pim": 0, "penalties": 0},
		{"goals": 0, "shots": 0, "pp_goals": 0, "sh_goals": 0, "pim": 0, "penalties": 0}]
	for r: Dictionary in finished_periods(data):
		t[0]["shots"] += int(r["home_shots"])
		t[1]["shots"] += int(r["away_shots"])
	for rec: PackedByteArray in Sim.summary_records(data):
		match rec[0]:
			KIND_GOAL:
				var side := 1 if rec[1] != 0 else 0
				t[side]["goals"] += 1
				if rec[5] & FLAG_PP:
					t[side]["pp_goals"] += 1
				if rec[5] & FLAG_SH:
					t[side]["sh_goals"] += 1
			KIND_PENALTY:
				var side := 1 if rec[1] != 0 else 0
				t[side]["penalties"] += 1
				t[side]["pim"] += rec[4]
	return t

## per-player game totals from a stored summary, one entry per (side, roster)
## who scored, assisted or was penalised: {side, roster, g, a, pim, ppg, shg, p}.
## `side` is the summary's team index (0 = the fixture's home team, 1 = away),
## not a league team index; resolve it against the fixture first. Sorted like
## the in-game Player Stats (points, goals, assists, side, roster).
static func skater_totals(data: PackedByteArray) -> Array:
	var by := {}
	var rows: Array = []
	var slot := func(side: int, roster: int) -> Dictionary:
		var k := side * 0x100 + roster
		if not by.has(k):
			var e := {"side": side, "roster": roster, "g": 0, "a": 0, "pim": 0,
				"ppg": 0, "shg": 0, "p": 0}
			by[k] = e
			rows.append(e)
		return by[k]
	for rec: PackedByteArray in Sim.summary_records(data):
		match rec[0]:
			KIND_GOAL:
				var s: Dictionary = slot.call(rec[1], rec[2])
				s["g"] += 1
				if rec[5] & FLAG_PP:
					s["ppg"] += 1
				if rec[5] & FLAG_SH:
					s["shg"] += 1
				for a in [rec[3], rec[4]]:
					if a != 0xff:
						slot.call(rec[1], a)["a"] += 1
			KIND_PENALTY:
				slot.call(rec[1], rec[2])["pim"] += rec[4]
	for e: Dictionary in rows:
		e["p"] = e["g"] + e["a"]
	rows.sort_custom(func(x: Dictionary, y: Dictionary) -> bool:
		if x["p"] != y["p"]:
			return x["p"] > y["p"]
		if x["g"] != y["g"]:
			return x["g"] > y["g"]
		if x["a"] != y["a"]:
			return x["a"] > y["a"]
		if x["side"] != y["side"]:
			return x["side"] < y["side"]
		return x["roster"] < y["roster"])
	return rows
