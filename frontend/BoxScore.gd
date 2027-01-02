class_name BoxScore
extends RefCounted
## The game summary, from GSUMMARY.DB like the original reads it back. The presentations around a game
## keep the original's pictures: boxscore_screen (0x2d35a) with the scoring summary (kind 1) and the
## scores around the league (0x20), and the line-ups. What the menus open are pages of MenuSheet:
## scoring and penalty summary, the scratches and the Game Statistics (game_statistics_screen
## 0x2f5ee). Assets: CTBKGD (background and palette), CTLOGO (the logos), CTTITLE1 (def / fowa /
## scra / tlu / top), CTTITLE2 (summ / ot / per1..3 / top), CTTITLE3 (ots / colm), the INDUS030 font;
## GAMESUM.IFF plays meanwhile.

var fe: FrontEnd
var scr: Screen8
var ui: Ui

const PENALTY_NAMES := 0xcd304     # off_cd304: the names of the infractions

func _init(f: FrontEnd = null) -> void:
	fe = f
	scr = f.scr if f != null else null
	ui = f.ui if f != null else null

# ---------------------------------------------------------------------------------------------
# the data: the summary (the running game's or GSUMMARY.DB), the team records, the players
# ---------------------------------------------------------------------------------------------

## the summary bytes: a stored fixture's (the hub game detail), else the game on
## the ice, else the file of the last game
func summary() -> PackedByteArray:
	if not _sum_override.is_empty():
		return _sum_override
	if fe.game != null:
		return fe.game.sim.summary_bytes()
	return _gfiles().read_raw("gsummary.db")

## TEAMS.DB / KEY.DB: the league's during a league or play-off game, else the game directory's
func _teams_db() -> PackedByteArray:
	return _db_file("TEAMS")

func _db_file(n: String) -> PackedByteArray:
	if Session.mode != 0 and Session.league != null:
		var d: PackedByteArray = Session.league.file(n)
		if not d.is_empty():
			return d
	# an exhibition (or a match snapshot) can carry its own database, which is
	# how the imported EVO set reaches the post-game and in-game screens
	if fe != null and fe.game != null and fe.game.db != null:
		match n:
			"TEAMS": return fe.game.db.teams_db
			"KEY": return fe.game.db.key_db
			"ATT": return fe.game.db.att_db
	return _gfiles().read_raw(n.to_lower() + ".db")

## the database of one side of an exhibition, where the two can be of different roster sets; null else
func _side_db(side: int) -> Database:
	if side < 0 or Session.mode != 0 or fe == null or fe.game == null:
		return null
	var config = fe.game.get("config")
	return config.get("db_" + ["home", "away"][side]) if config is Dictionary else null

var _keys := {}                    # a team's record -> the KEY.DB that its players are in, where it is another one

func _team_record(t: int, side := -1) -> PackedByteArray:
	var db := _side_db(side)
	var d := db.teams_db if db != null else _teams_db()
	var rec := d.slice(t * 0x2e8, (t + 1) * 0x2e8)
	if db != null:
		_keys[rec] = db.key_db
	return rec

## the records of the home and the away team
func _both_records(ids: Array) -> Array:
	return [_team_record(ids[0], 0), _team_record(ids[1], 1)]

## the KEY.DB record of a team's roster index (the skater list at +0x4c, the goalies at +0xb0)
func _player_key(team_rec: PackedByteArray, r: int) -> PackedByteArray:
	var at := 0x4c + r * 4 if r < 25 else 0xb0 + (r - 25) * 4
	if r < 0 or r > 27 or at + 4 > team_rec.size():
		return PackedByteArray()
	var k := team_rec.decode_s32(at)
	var key: PackedByteArray = _keys[team_rec] if _keys.has(team_rec) else _db_file("KEY")
	if k < 0 or k + 0x34 > key.size():
		return PackedByteArray()
	return key.slice(k, k + 0x34)

static func _last_name(key: PackedByteArray) -> String:
	return Database.cstring(key, 0x13, 16) if key.size() >= 0x34 else ""

## format_team_name with the last name only (EDX 0), cut to `width`
func _fit(s: String, width: int) -> String:
	while s.length() > 0 and scr.textwidth(s) > width:
		s = s.left(s.length() - 1)
	return s

## the goals of the season so far (SEASON.DB of the league, KEY +0x2c): the regular season or the
## play-offs block (option_flags 0x200)
func _season_goals(key: PackedByteArray) -> int:
	if key.size() < 0x34 or Session.league_dir == "":
		return 0
	var off := key.decode_s32(0x2c)
	var season := FileAccess.get_file_as_bytes(Session.league_dir.path_join("SEASON.DB"))
	var at := off + (2 if Session.option_flags & 0x200 else 0x14)
	if off < 0 or at + 2 > season.size():
		return 0
	return season.decode_u16(at)

static func ordinal(n: int) -> String:
	if n % 10 == 1 and n % 100 != 11:
		return "st"
	if n % 10 == 2 and n % 100 != 12:
		return "nd"
	if n % 10 == 3 and n % 100 != 13:
		return "rd"
	return "th"

# ---------------------------------------------------------------------------------------------
# the screen
# ---------------------------------------------------------------------------------------------

var _bkgd: Shpi.Shape
var _pal := PackedByteArray()
var _titles: Shpi                  # CTTITLE1 / 2 / 3
var _logos: Array = [null, null]   # lineup_logos / dword_dd670: the logos of the two teams
var _font: Vfn
var _fh := 0
var _dismiss_prev := [false, false, false, false]   # menu-button edge state for dismissal
var _gf = null                     # GameFiles handle (autoload at runtime, loaded headless)
var _sum_override := PackedByteArray()   # a stored fixture's summary (the hub's game detail)

## the game-files handle without naming the autoload global (which headless
## test scripts cannot resolve): the configured singleton in the game, a fresh
## handle under test scripts (only the wait paths run there, never file reads)
func _gfiles() -> Node:
	if fe != null:
		var t := (fe as Node).get_tree()
		if t != null and t.root.has_node("GameFiles"):
			return t.root.get_node("GameFiles")
	if _gf == null:
		_gf = load("res://autoload/GameFiles.gd").new()
	return _gf

## whose logo: [the team's place in its roster set, the set]
func _whose(tid: int, side: int) -> Array:
	if Session.mode != 0 and Session.league != null:
		var from := RosterSets.source_team(Session.league, tid)
		return [int(from["idx"]), int(from["set"])]
	if fe != null and fe.game != null:
		var explicit = fe.game.get("set_home" if side == 0 else "set_away")
		if explicit != null:
			return [tid, int(explicit)]
		var generated: bool = bool(fe.game.evo_home) if side == 0 else bool(fe.game.evo_away)
		return [-1 if generated else tid, RosterSets.ORIGINAL]
	return [tid, RosterSets.set_of_bytes(_teams_db())]

func _load(kind: int, home: int, away: int) -> void:
	_font = fe.fonts.get("indus030", fe.font_main)
	scr.setfont(_font)
	_fh = scr.font_height()
	var logos := fe.bank("ctlogo")
	var bg := fe.bank("ctbkgd")
	_bkgd = bg.find("bkgd") if bg != null else null
	_pal = Screen8.shape_palette(bg.find("!pal")) if bg != null else FrontEnd._grey_palette()
	for i in 2:
		var whose := _whose(int([home, away][i]), i)
		_logos[i] = ClassicLogos.box(whose[0], whose[1], logos, _pal)
	if kind == 1:
		_titles = fe.bank("cttitle2")
	elif kind & 0x1c:
		_titles = fe.bank("cttitle1")
	else:
		_titles = fe.bank("cttitle3")

func _shape(name: String) -> Shpi.Shape:
	return _titles.find(name) if _titles != null else null

func _home(name: String) -> void:
	var s := _shape(name)
	if s != null:
		scr.drawshape_remap(s, s.x, s.y)

## draw_team_logo_parts (0x7df4e): the title shapes of a page: 4 the scratches (top, tlu, scra),
## 8 / 0x10 the forwards / defence (fowa / def), 0x20 the scores around the league (colm, ots), the
## summaries (top, summ and the period: per1..per3, ot)
func draw_title_parts(kind: int, period: int) -> void:
	match kind:
		4:
			_home("top")
			_home("tlu ")
			_home("scra")
		8:
			_home("top")
			_home("tlu ")
			_home("fowa")
		0x10:
			_home("top")
			_home("tlu ")
			_home("def ")
		0x20:
			_home("colm")
			_home("ots ")
		_:
			_home("top")
			_home("summ")
			_home(["ot  ", "per1", "per2", "per3"][period] if period < 4 else "ot  ")

## drawshape_remap_centered (0x913d0): at (x, y) minus the hotspot
func _centered(s: Shpi.Shape, x: int, y: int) -> void:
	if s != null:
		scr.drawshape_remap(s, x - s.center_x, y - s.center_y)

func _page(kind: int, period: int, logos: bool) -> void:
	scr.clearclip()
	if _bkgd != null:
		scr.drawshape_remap(_bkgd, _bkgd.x, _bkgd.y)
	draw_title_parts(kind, period)
	if logos:
		_centered(_logos[0], 0x3d, 0x50)
		_centered(_logos[1], 0x221, 0x50)

func _draw_bkgd() -> void:
	if _bkgd != null:
		scr.drawshape_remap(_bkgd, _bkgd.x, _bkgd.y)

## the rows of a page are cleared by drawing the background into the clip (0x80, 0x8c)..
func _clear_rows() -> void:
	scr.setclip(0x80, 0x8c, 0x280, 0x1e0)
	if _bkgd != null:
		scr.drawshape_remap(_bkgd, _bkgd.x, _bkgd.y)
	scr.clearclip()

## re-baseline dismissal input (a held opening press must never dismiss at once)
func _dismiss_baseline() -> void:
	InGameMenu.consume_dismiss(ui.keys)
	_dismiss_prev = InGameMenu.dismiss_buttons()

## keyboard input since the last call: 3 for Esc/X (exit at once), 2 for
## C/Enter (the caller advances a summary page or dismisses), 1 for an
## UP/DOWN page turn, 0 for nothing. Consumes the buffer so dismissal input
## never leaks back into the menu loop (no reopen, no resume-gameplay).
func _dismiss_key() -> int:
	var res := 0
	while not ui.keys.is_empty():
		var k := ui.getkey()
		if InGameMenu.is_back(k):
			res = 3
		elif InGameMenu.is_confirm(k) and res == 0:
			res = 2
		elif (k == MenuHub.UP or k == MenuHub.DOWN) and res == 0:
			res = 1
	var cur := InGameMenu.dismiss_buttons()
	if cur[3] and not _dismiss_prev[3]:
		res = 3
	elif cur[2] and not _dismiss_prev[2] and res == 0:
		res = 2
	_dismiss_prev = cur
	return res

## A page of the presentation: 50 waits of 20 ticks, or until a click, Enter, C or up / down turns it
## (1) or Esc / X ends them all (3). Each key acts once: the queue drains per check, so one press
## never leaks onward.
func _page_wait() -> int:
	for k in 50:
		var d := _dismiss_key()
		if d != 0:
			return 3 if d == 3 else 1
		# only a genuine click turns the page here: the keyboard's Enter release (type 3) is none
		var r := await ui.wait_ticks_or_input(20, Callable(), true)
		if r != 0:
			return r
	return 0

## boxscore_screen (0x2d35a): kind 1 the scoring of the periods from..to, 0x20 the scores around the
## league. Returns 4 when Esc ended it (the scores around the league are skipped then).
func boxscore_screen(kind: int, from_period: int, to_period: int) -> int:
	await fe.fade_loop(100)
	fe.speech_stop()
	ui.reset_events()
	_dismiss_baseline()
	var data := summary()
	var ids := _team_ids(data)
	_load(kind, ids[0], ids[1])
	var r := 0
	scr.set_text_colors(0x40, 0)
	if kind == 1:
		fe.play_loop("gamesum")
		r = await _summary_pages(from_period, to_period, Sim.summary_records(data), _both_records(ids))
	else:
		r = await league_scores_pages()
	await fe.leave_screen(100)
	scr.setfont(fe.font_main)
	return 4 if r == 3 else 0

## the two teams of the summary, the home team first
func _team_ids(data: PackedByteArray) -> Array:
	if fe.game != null and _sum_override.is_empty():
		var out := []
		for t in 2:
			var info: Database.TeamInfo = fe.game.sim.teams[t].info
			out.append(info.index if info != null else [Session.home_team, Session.away_team][t])
		return out
	return [data[3], data[4]] if data.size() > 4 else [Session.home_team, Session.away_team]

## the periods a stored (finished) summary covers: every type-4 period record
## is a real period. Unlike a game on the ice, whose last record is the running
## period, a finished match leaves the final period in the trailer, never an
## empty one (MatchSetup.set_game_over skips leave_match_video's close on the
## last period), so nothing is dropped. At least one, so a lone period pages.
static func summary_periods(data: PackedByteArray) -> int:
	var n := 0
	for rec: PackedByteArray in Sim.summary_records(data):
		if rec[0] == 4:
			n += 1
	return maxi(1, n)

## a stored fixture's summary (1 scoring, 2 penalties), read back from a recorded summary_bytes()
func stored_summary(data: PackedByteArray, kind: int) -> void:
	if data.size() < 11:
		return
	_sum_override = data
	await show_summary(kind, summary_periods(data))
	_sum_override = PackedByteArray()

# ---------------------------------------------------------------------------------------------
# the pages of the menus
# ---------------------------------------------------------------------------------------------

func _read(page: Dictionary) -> void:
	await fe._on_sheet(func(): return await fe.sheet.read(page))

## the scoring (1) or the penalties (2) of the game up to a period
func show_summary(kind: int, periods: int) -> void:
	var data := summary()
	await _read(summary_page(kind, periods, Sim.summary_records(data), _both_records(_team_ids(data))))

## one table for the whole game: each period's name with its shots on goal, then its goals (scorer,
## his goals of the season, how, assists, time) or penalties
func summary_page(kind: int, periods: int, recs: Array, teams: Array) -> Dictionary:
	var names := teams.map(func(t): return Database.cstring(t, 0x1a, 13))
	var counts := {}
	var rows := {}
	var shots := []
	for rec: PackedByteArray in recs:
		if rec[0] == 1:
			var k := rec[1] * 0x100 + rec[2]
			counts[k] = counts.get(k, 0) + 1
			if kind == 1:
				rows[rec[6]] = rows.get(rec[6], []) + [_goal_cells(rec, teams, counts[k])]
		elif rec[0] == 2 and kind == 2:
			rows[rec[5]] = rows.get(rec[5], []) + [_penalty_cells(rec, teams)]
		elif rec[0] == 4:
			shots.append([rec[2], rec[4]])
	var cells := []
	for p in range(1, periods + 1):
		var head := InGameScreens.period_name(p - 1)
		if kind == 1 and p <= shots.size():
			head += "      Shots on goal: %s %d, %s %d" % [names[0], shots[p - 1][0], names[1], shots[p - 1][1]]
		cells.append([head])
		cells.append_array(rows.get(p, [["No goals" if kind == 1 else "No penalties", ""]]))
	if kind == 1 and not shots.is_empty():
		var total: Array = shots.slice(0, periods).reduce(func(a, b): return [a[0] + b[0], a[1] + b[1]], [0, 0])
		cells.append(["Shots on goal in the game: %s %d, %s %d" % [names[0], total[0], names[1], total[1]]])
	return {"title": "Scoring summary" if kind == 1 else "Penalty summary", "table": {"cells": cells,
		"headers": ["Goal", "", "Assists", "Time"] if kind == 1 else ["Player", "Penalty", "Minutes", "Time"]}}

func _goal_cells(rec: PackedByteArray, teams: Array, game_goals: int) -> Array:
	var team: PackedByteArray = teams[rec[1] & 1]
	var assists := []
	for a in [rec[3], rec[4]]:
		if a == 0xff:
			break
		assists.append(_last_name(_player_key(team, a)))
	return ["%s   %s" % [_team_abbrev(team), _scorer(team, rec, game_goals)],
		"Short-handed" if rec[5] & 2 else ("Power play" if rec[5] & 4 else ""),
		", ".join(assists), "%02d:%02d" % [rec[7], rec[8]]]

## "Neely (12th)": his goals of the season, this one counted
func _scorer(team: PackedByteArray, rec: PackedByteArray, game_goals: int, width := 0) -> String:
	var key := _player_key(team, rec[2])
	var n := game_goals + _season_goals(key)
	var name := _last_name(key)
	return "%s (%d%s)" % [_fit(name, width) if width > 0 else name, n, ordinal(n)]

func _penalty_cells(rec: PackedByteArray, teams: Array) -> Array:
	var team: PackedByteArray = teams[rec[1] & 1]
	return ["%s   %s" % [_team_abbrev(team), _last_name(_player_key(team, rec[2]))],
		Exe.str_ptr(PENALTY_NAMES + rec[3] * 4) if rec[3] < 0x20 else "",
		str(rec[4]) if rec[4] != 0xff else "", "%02d:%02d" % [rec[6], rec[7]]]

## the scratches of the two teams: up to 8 entries of the line table (+0x28), "Injured" for a player
## hurt for the game
func show_scratches() -> void:
	await _read(scratches_page(_both_records(_team_ids(summary()))))

func scratches_page(teams: Array) -> Dictionary:
	var cells := []
	for t in 2:
		cells.append([Database.cstring(teams[t], 0x1a, 13)])
		var lt := _line_table(t, teams[t])
		var out := []
		for idx in lt.slice(0x28, 0x30):
			if idx < 100:
				out.append([_last_name(_player_key(teams[t], idx)), "Injured" if _injured_for_game(t, idx) else ""])
		cells.append_array(out if not out.is_empty() else [["Nobody", ""]])
	return {"title": "Scratches", "table": {"headers": ["Not dressed for this game", ""], "cells": cells}}

## the summary pages: the goals ("BOS  Neely (12th) PP  05:12" and the assists below) of each period,
## a new page when the rows reach y 0x177; the shots on goal of the period and of the game at the
## bottom
func _summary_pages(from_period: int, to_period: int, recs: Array, teams: Array) -> int:
	# the rows of each period in the order of the records; a goal carries the scorer's goals of the
	# game up to it (unk_6d0)
	var counts := {}
	var rows := {}
	var prds: Array = []
	for rec: PackedByteArray in recs:
		match rec[0]:
			1:
				var k := rec[1] * 0x100 + rec[2]
				counts[k] = counts.get(k, 0) + 1
				rows[rec[6]] = rows.get(rec[6], []) + [[rec, counts[k]]]
			4:
				prds.append(rec)
	var r := 0
	var first := true
	for p in summary_period_range(from_period, to_period):
		# the pages of the period: rows of two lines from y 0xa0 until 0x177 - the font height
		var pages: Array = [[]]
		var y := 0xa0
		for row: Array in rows.get(p, []):
			if y >= 0x177 - _fh:
				pages.append([])
				y = 0xa0
			pages[-1].append(row)
			y += _fh * 2
		for pi in pages.size():
			if pi == 0:
				if not first:
					await scr.fade_out(16)
				_page(1, p, true)
			else:
				_clear_rows()
			y = 0xa0
			for row: Array in pages[pi]:
				_goal_row(row[0], teams, y, row[1])
				y += _fh * 2
			_shots_on_goal(prds, p, teams)
			if pages[pi].is_empty():
				scr.print_text_at((500 - scr.textwidth("No Scoring.")) / 2 + 0x8c, 0x10b, "No Scoring.")
			if first:
				_say_score(from_period, to_period, recs)
			if pi == 0:
				await scr.fade_in(_pal, 16)
			first = false
			r = await _page_wait()
			if r >= 2:
				return r
	return r

## the periods a summary sequence pages through, in order: first, second,
## third, then overtime only when the range covers it (no overtime screen
## without an overtime summary to show).
static func summary_period_range(from_period: int, to_period: int) -> Array:
	var out := []
	for p in range(from_period, to_period + 1):
		out.append(p)
	return out
## the announcer on the first page of a scoring summary (say_period_score):
## the game (dword_c53f7, no game on the ice) or over several periods, else the score after the
## period: an overtime of a play-off game still tied counted 1 to 3, any other overtime as such
func _say_score(from_period: int, to_period: int, recs: Array) -> void:
	if fe.game == null or from_period != to_period:
		fe.say_clip(Speech.period_score(0, false, true))
		return
	var p := from_period
	if p < 4:
		fe.say_clip(Speech.period_score(p, false, false))
		return
	# the goals of the whole game (the summary's goal records by team)
	var goals := [0, 0]
	for rec: PackedByteArray in recs:
		if rec[0] == 1 and rec[1] < 2:
			goals[rec[1]] += 1
	if p < 7 and goals[0] == goals[1] and Session.original_game() >= League.SEASON_GAMES:
		fe.say_clip(Speech.period_score(p - 3, true, false))
	else:
		fe.say_clip(Speech.period_score(0, true, false))

func _team_abbrev(rec: PackedByteArray) -> String:
	return Database.cstring(rec, 0, 5)

func _goal_row(rec: PackedByteArray, teams: Array, y: int, game_goals: int) -> void:
	var team: PackedByteArray = teams[rec[1] & 1]
	scr.print_text_at(0x96, y, _team_abbrev(team))
	var s := _scorer(team, rec, game_goals, 200)
	if rec[5] & 2:
		s += " SH"
	elif rec[5] & 4:
		s += " PP"
	scr.print_text_at(0xe6, y, s)
	scr.print_text_at(0x20d, y, "%02d:%02d" % [rec[7], rec[8]])
	if rec[3] != 0xff:
		var a := "(" + _fit(_last_name(_player_key(team, rec[3])), 200)
		if rec[4] != 0xff:
			a += ", " + _fit(_last_name(_player_key(team, rec[4])), 200)
		scr.print_text_at(0xe6, y + _fh, a + ")")

## "Shots on goal": the period's and the game's shots of each team ("Boston 12/30")
func _shots_on_goal(prds: Array, p: int, teams: Array) -> void:
	var total := [0, 0]
	var last := [0, 0]
	for k in mini(p, prds.size()):
		var pr: PackedByteArray = prds[k]
		total[0] += pr[2]
		total[1] += pr[4]
		last = [pr[2], pr[4]]
	var t := "Shots on goal"
	scr.print_text_at((500 - scr.textwidth(t)) / 2 + 0x86, 400, t)
	var hs := "%s %d/%d" % [Database.cstring(teams[0], 0x1a, 13), last[0], total[0]]
	scr.print_text_at(0x161 - scr.textwidth(hs), 400 + _fh, hs)
	scr.print_text_at(0x1a5, 400 + _fh, "%s %d/%d" % [Database.cstring(teams[1], 0x1a, 13), last[1], total[1]])

## lineups_screen (0x2abdf): tonight's line-ups before the game, for each team the forwards (four
## lines of three in columns of 0x96 from x 0x91, clipped above y 0x154), the defence (three pairs
## in columns of 0xf0) and the scratches ("Injured" for a player hurt for the game), each page
## 1000 ticks or until a click; the first page fades in and the announcer says the line-ups
## (say_lineups: LINEUPS.INT).
## TONIGHTS.IFF plays meanwhile. Returns the last wait: 2 a double click skips the rest, 3 (Esc
## or the right button) cancels the game; the loading screen follows unless cancelled.
func lineups_screen(home: int, away: int) -> int:
	ui.reset_events()
	_load(8, home, away)
	var teams := _both_records([home, away])
	scr.set_text_colors(0x40, 0)
	fe.play_loop("tonights")
	var faded := false
	var r := 0
	for t in 2:
		if r > 1:
			break
		var lt := _line_table(t, teams[t])
		var name := func(idx: int) -> String:
			return _fit(_last_name(_player_key(teams[t], idx)), 200)
		# the forwards: the whole background for the first team, the rows and the logo for the second
		if t == 0:
			scr.clearclip()
			_draw_bkgd()
		else:
			_clear_rows()
			scr.setclip(0, 0, 0x80, 0x8c)
			_draw_bkgd()
			scr.clearclip()
		draw_title_parts(8, 0)
		_centered(_logos[t], 0x3d, 0x50)
		scr.setclip(0, 0, 0x280, 0x154)
		var y := _fh + 0xa6
		for row in 4:
			for pos in 3:
				var s: String = name.call(lt[row * 3 + pos] if lt.size() > row * 3 + pos else 0xff)
				scr.print_text_at(pos * 0x96 + 0x91 + (0x96 - scr.textwidth(s)) / 2, y, s)
			y += _fh + 0xe
		scr.clearclip()
		if not faded:
			faded = true
			await scr.fade_in(_pal, 16)
			fe.say_clip("lineups.int")
		r = await ui.wait_ticks_or_input(1000)
		if r > 1:
			break
		# the defence
		_clear_rows()
		draw_title_parts(0x10, 0)
		_centered(_logos[t], 0x3d, 0x50)
		y = _fh + 0xa6
		for row in 3:
			for pos in 2:
				var s: String = name.call(lt[0xc + row * 2 + pos] if lt.size() > 0xc + row * 2 + pos else 0xff)
				scr.print_text_at(pos * 0xf0 + 0x91 + (0xf0 - scr.textwidth(s)) / 2, y, s)
			y += _fh + 0xe
		r = await ui.wait_ticks_or_input(1000)
		if r > 1:
			break
		# the scratches
		_clear_rows()
		draw_title_parts(4, 0)
		_centered(_logos[t], 0x3d, 0x50)
		y = _fh + 0x7e
		for k in 8:
			var idx: int = lt[0x28 + k] if lt.size() > 0x28 + k else 0xff
			if idx >= 100:
				continue
			scr.print_text_at(0xb4, y, name.call(idx))
			if _injured_for_game(t, idx):
				scr.print_text_at(0x226, y, "Injured")
			y += _fh + 0xe
		r = await ui.wait_ticks_or_input(1000)
	await fe.leave_screen(100)
	scr.setfont(fe.font_main)
	if r < 3:
		await fe.loading_screen()
	return r

func _line_table(side: int, rec: PackedByteArray) -> PackedByteArray:
	if fe.game != null:
		return Lines.line_table(fe.game.sim.teams[side])
	if Session.line_override.has(side):
		return Session.line_override[side]
	return rec.slice(0xbc, 0xec)

func _injured_for_game(side: int, idx: int) -> bool:
	if fe.game == null:
		return false
	var team: Team = fe.game.sim.teams[side]
	return idx >= 0 and idx < team.entity_of.size() and team.entity_of[idx] == -4

# ---------------------------------------------------------------------------------------------
# the scores around the league (league_scores_init 0x2f2b1, league_scores_advance 0x2f3d7,
# simulate_pending_games 0x18f8d, boxscore_screen 0x20)
# ---------------------------------------------------------------------------------------------

## the pages of the scores (kind 0x20): "Boston 3" over "Buffalo 2" and the period or "Final"
func league_scores_pages() -> int:
	var r := 0
	var first := true
	for g in LeagueScores.games.size():
		var game: Array = LeagueScores.games[g]
		var ra := _team_record(game[0])
		var rb := _team_record(game[1])
		if first:
			_page(0x20, 0, false)
		else:
			scr.setclip(0x72, 0x8c, 0x280, 0x1e0)
			if _bkgd != null:
				scr.drawshape_remap(_bkgd, _bkgd.x, _bkgd.y)
			draw_title_parts(0x20, 0)
			scr.clearclip()
		scr.print_text_at(0x74, 0xd2, Database.cstring(rb, 0x1a, 13))
		scr.print_text_at(0x118, 0xd2, str(game[4]))
		scr.print_text_at(0x74, 0x114, Database.cstring(ra, 0x1a, 13))
		scr.print_text_at(0x118, 0x114, str(game[3]))
		var st: int = game[2]
		var t: String = ["Final", "1st", "2nd", "3rd", "OT", "Final (OT)", "Final"][clampi(st, 0, 6)]
		if st > 0 and st < 4:
			t += " period"
		scr.print_text_at(400, 0xf3, t)
		if first:
			# "elsewhere in the NHL" (say_elsenhl)
			fe.say_clip("elsenhl.int")
			await scr.fade_in(_pal, 16)
			first = false
		r = await ui.wait_ticks_or_input(1000)
		if r >= 2:
			break
	return r

# ---------------------------------------------------------------------------------------------
# Game Statistics (game_statistics_screen 0x2f5ee)
# ---------------------------------------------------------------------------------------------

const STAT_LABELS := 0xc719c       # off_c719c: Score, Shots, One Timers, ...

## the statistics of the two teams of the game
func game_statistics() -> void:
	var sim: Sim = fe.game.sim if fe.game != null else null
	var ids := _team_ids(summary())
	await show_game_statistics([0, 1].map(func(t): return team_values(sim.teams[t] if sim != null else null)),
		_both_records(ids).map(func(rec): return Database.cstring(rec, 0x1a, 13)))

## the same page with values of its own (a league's played game)
func show_game_statistics(vals: Array, names: Array) -> void:
	await _read(statistics_page(vals, names))

## the twelve values of two teams side by side
static func statistics_page(vals: Array, names: Array) -> Dictionary:
	var labels := Exe.str_table(STAT_LABELS, 12)
	var cells := []
	for i in 12:
		cells.append([labels[i], str(vals[0][i]), str(vals[1][i])])
	return {"title": "Game statistics", "table": {"headers": ["", names[0], names[1]], "cells": cells, "spread": true}}

static func _mmss(s: int) -> String:
	return "%d:%02d" % [s / 60, s % 60]

## the twelve values of a team (the team record +0x10, +0x00, +0x18, +0x02/+0x04, +0x08, +0x06,
## +0x0a/+0x0c, +0x12, +0x14, +0x24, +0x0e, +0x28/+0x26)
static func team_values(t: Team) -> Array:
	if t == null:
		return ["0", "0", "0", "0/0", "0:00", "0", "0/0", "0", "0", "0", "0:00", "0/0 (0%)"]
	var pct := t.passes_completed * 100 / t.passes if t.passes != 0 else 0
	return [str(t.goals), str(t.shots), str(t.one_timers), "%d/%d" % [t.pp_goals, t.power_plays], _mmss(t.pp_time),
		str(t.pp_shots), "%d/%d" % [t.penalty_count, t.penalty_minutes], str(t.faceoffs_won), str(t.offensive_faceoffs),
		str(t.hits), _mmss(t.zone_time), "%d/%d (%d%%)" % [t.passes_completed, t.passes, pct]]
