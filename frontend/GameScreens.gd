class_name GameScreens
extends RefCounted
## The screens around a game of the front end: the team choice of the locker room
## (locker_room_hub 0x80830, locker_room_screen 0x80aa4, locker_room_menu 0x81c4e, draw_jerseys
## 0x8156f), New Exhibition Game (exhibition_mode 0x32da9) with the scouting report
## (scouting_report_screen 0x29f28) and play_game (0x11d09).

const TeamRatings = preload("res://sim/TeamRatings.gd")

var fe: FrontEnd
var scr: Screen8
var ui: Ui

const TEAM_POS := 0xd20e0          # unk_d20e0: team -> position in the alphabetical list
const POS_TEAM := 0xd2150          # unk_d2150: position -> team
const POS_ABBREV := 0xd21c0        # off_d21c0: position -> abbreviation (ANA BOS BUF ...)
const BOXES := 0xd227c             # unk_d227c: 8 boxes x0, y0, x1, y1 of locker_room_button_at
const CONFERENCE := 0xc5519        # unk_c5519: conference bits per team
const CITY := 0xc54a9              # off_c54a9: BOSTON, BUFFALO ...
const LOGO_NAMES := 0xc57cc        # off_c57cc: the shape names of the logo banks ("BOS ")

func _init(f: FrontEnd) -> void:
	fe = f
	scr = f.scr
	ui = f.ui

static func team_pos(team: int) -> int:
	return Exe.i32(TEAM_POS + team * 4)

static func pos_team(pos: int) -> int:
	return Exe.i32(POS_TEAM + pos * 4)

static func pos_abbrev(pos: int) -> String:
	return Exe.str_ptr(POS_ABBREV + pos * 4)

static func city(team: int) -> String:
	return Exe.str_ptr(CITY + team * 4)

func _box(i: int) -> Rect2i:
	var a := BOXES + i * 16
	return Rect2i(Exe.i32(a), Exe.i32(a + 4), Exe.i32(a + 8) - Exe.i32(a), Exe.i32(a + 12) - Exe.i32(a + 4))

# ---------------------------------------------------------------------------------------------
# the locker room: choosing the two teams
# ---------------------------------------------------------------------------------------------

var _bg_home: Image                # lineup_room_image (dword_ed794) .. dword_ed7a0, dword_ed790: the room behind the jerseys,
var _bg_away: Image                # the team names and the title
var _bg_home_name: Image
var _bg_away_name: Image
var _bg_title: Image
var _pal := PackedByteArray()

## locker_room_hub (0x80830): the room with both jerseys; returns 2 for an exhibition (the desk is
## drawn again), else locker_room_menu's 0 (Done) or 3 (Cancel)
func locker_room_hub() -> int:
	await fe.leave_screen(100)
	await fe.loading_screen()
	await locker_room_screen()
	var r := await locker_room_menu()
	# an exhibition goes back to the desk (2); a play-off series learns of Done (0) or Cancel (3)
	return 2 if Session.mode == 0 else r

## +5 on the 6 bit components below 0x3b, 0x3f above (the lighter palette of the room)
static func _brighten(src: PackedByteArray, from: int, to: int, into: PackedByteArray, at: int) -> void:
	for i in range(from, to):
		var v := src[i] if i < src.size() else 0
		into[at + i - from] = v + 5 if v < 0x3b else 0x3f

func _jersey_bank(pos: int, away: bool) -> Shpi:
	return fe.bank(("JER%sV" if away else "JER%sH") % pos_abbrev(pos))

## locker_room_screen (0x80aa4)
func locker_room_screen() -> void:
	scr.clearclip()
	scr.clear(0)
	var room := fe.bank("lockroom")
	_pal.resize(768)
	_pal.fill(0)
	if room != null:
		var p := room.find("!p01")
		var raw := Screen8.shape_palette(p)
		_brighten(raw, 0, 0x168, _pal, 0)
		for i in range(0x168, 0x180):
			_pal[i] = raw[i]
		_draw_home(room.find("room"))
	fe.set_dialog_colors(0xf9, 0xfa, 0xf8, 0xfa, 0xf7)
	_bevel_c(0, 0x1a7, 0x27f, 0x1e0, true)
	for i in range(2, 8):
		var r := _box(i)
		_bevel_c(r.position.x, r.position.y, r.end.x, r.end.y, false)
	_bg_title = scr.grab(0x2d, 0x11, 0x226, 0x19)
	_bg_home = scr.grab(10, 0x45, 0x140, 0x160)
	_bg_away = scr.grab(0x146, 0x4a, 0x138, 0x15b)
	_bg_home_name = scr.grab(0x85, 0x2c, 0xaa, 0xf)
	_bg_away_name = scr.grab(0x152, 0x2c, 0xaa, 0xf)
	var hp := team_pos(Session.home_team)
	var ap := team_pos(Session.away_team)
	_jersey(hp, false)
	_jersey(ap, true)
	_draw_labels(hp, ap)
	scr.setfont(fe.font_main)
	scr.set_text_colors(0x77, 0x62)
	scr.settextcolor(0x77, 0xff)
	var r6 := _box(6)
	var r7 := _box(7)
	scr.print_text_at(r6.position.x + 0x12, r6.position.y + 3, "Accept")
	scr.print_text_at(r7.position.x + 0x12, r7.position.y + 3, "Cancel")
	var b2 := _box(2)
	var b3 := _box(3)
	var b4 := _box(4)
	var b5 := _box(5)
	scr.print_text_at(((b2.position.x + b3.end.x) >> 1) - (scr.textwidth("Home Team") >> 1) + 2, b2.end.y + 5, "Home Team")
	scr.print_text_at(((b4.position.x + b5.end.x) >> 1) - (scr.textwidth("Visiting Team") >> 1) + 2, b4.end.y + 5, "Visiting Team")
	_draw_title(hp, ap)
	fe.play_loop("jersey")
	await scr.fade_in(_pal, 16)

## draw_bevel_box_c (0x80682): the bevel box of the locker room
func _bevel_c(x0: int, y0: int, x1: int, y1: int, dots: bool) -> void:
	fe.draw_bevel_box(x0, y0, x1, y1, dots)

func _draw_home(s: Shpi.Shape) -> void:
	if s != null:
		scr.drawshape_remap(s, s.x, s.y)

func _jersey(pos: int, away: bool) -> void:
	var b := _jersey_bank(pos, away)
	if b == null:
		return
	var raw := Screen8.shape_palette(b.find("!p01"))
	# the home jersey uses colours 0xc0..0xff (palette bytes 0x240..), the visitors' 0x80..0xbf
	var at := 0x180 if away else 0x240
	var sub := PackedByteArray()
	sub.resize(0xc0)
	_brighten(raw, at, at + 0xc0, sub, 0)
	for i in 0xc0:
		_pal[at + i] = sub[i]
	_draw_home(b.find("0000"))

## the team names in the arrow boxes (the previous / next team of each list) and the two cities
func _draw_labels(hp: int, ap: int) -> void:
	scr.setfont(fe.font_main)
	scr.settextcolor(0x77, 0xff)
	scr.set_text_colors(0x77, 0x62)
	for i in range(2, 6):
		var r := _box(i)
		scr.fillrect(r.position.x + 1, r.position.y + 1, r.size.x - 1, r.size.y - 1, 0x70)
	var n := 0x1a if Session.mode != 0 else 0x1c
	var labels := [_step(hp, ap, -1, n), _step(hp, ap, 1, n), _step(ap, hp, -1, n), _step(ap, hp, 1, n)]
	for k in 4:
		var r := _box(2 + k)
		var t := pos_abbrev(labels[k])
		scr.print_text_at(((r.position.x + r.end.x) >> 1) - (scr.textwidth(t) >> 1) + 2, r.position.y + 3, t)
	var hc := city(pos_team(hp))
	scr.print_outlined(0x12d - scr.textwidth(hc), 0x2c, hc)
	scr.print_outlined(0x13a, 0x2c, "vs")
	scr.print_outlined(0x154, 0x2c, city(pos_team(ap)))

## the neighbour of a list position: the other list's team is skipped; in an exhibition the all star
## teams (positions 26, 27) only pair with each other
static func _step(pos: int, other: int, d: int, n: int) -> int:
	var p := (pos + d + n) % n
	if n == 0x1c:
		if p > 0x19 and p == other:
			p = (p + d + n) % n
	elif p == other:
		p = (p + d + n) % n
	return p

func _draw_title(hp: int, ap: int) -> void:
	scr.setfont(fe.font_kaufm)
	scr.set_text_colors(0x77, 0x62)
	var t := "Exhibition Game"
	if Session.mode == 1:
		var conf := Exe.i32(CONFERENCE + pos_team(hp) * 4) | Exe.i32(CONFERENCE + pos_team(ap) * 4)
		t = Exe.str_ptr(0xd2230 + 4 * Exe.i32(0xd223c + conf * 4))
	scr.print_outlined((640 - scr.textwidth(t)) / 2, 0x12, t)
	scr.setfont(fe.font_main)

## draw_jerseys (0x8156f): one side again with a new team
func draw_jerseys(away: bool, hp: int, ap: int) -> void:
	if away:
		scr.put(_bg_away)
		scr.put(_bg_away_name)
	else:
		scr.put(_bg_home)
		scr.put(_bg_home_name)
	_jersey(ap if away else hp, away)
	scr.setpalette(_pal.slice(0x180 if away else 0x240, (0x180 if away else 0x240) + 0xc0), 0x80 if away else 0xc0, 0x40)
	if Session.mode == 1:
		scr.put(_bg_title)
		_draw_title(hp, ap)
	_draw_labels(hp, ap)

## locker_room_menu (0x81c4e): a click on a jersey or its right arrow takes the next team, on the
## left arrow the previous one; Accept sets the teams (and the users' teams), Cancel or Esc leave
func locker_room_menu() -> int:
	var hp := team_pos(Session.home_team)
	var ap := team_pos(Session.away_team)
	var n := 0x1a if Session.mode != 0 else 0x1c
	ui.show_pointer(true)
	ui.reset_events()
	while true:
		var e: Dictionary = await ui.wait_event()
		var bt: int = e["buttons"]
		if bt & 4:
			break
		if bt & 2 == 0:
			continue
		var hit := -1
		for i in 8:
			var r := _box(i)
			if e["x"] + 4 >= r.position.x and e["x"] + 4 <= r.end.x and e["y"] >= r.position.y and e["y"] <= r.end.y:
				hit = i
				break
		match hit:
			0, 3:
				hp = _step(hp, ap, 1, n)
				draw_jerseys(false, hp, ap)
			2:
				hp = _step(hp, ap, -1, n)
				draw_jerseys(false, hp, ap)
			1, 5:
				ap = _step(ap, hp, 1, n)
				draw_jerseys(true, hp, ap)
			4:
				ap = _step(ap, hp, -1, n)
				draw_jerseys(true, hp, ap)
			6:
				if Session.home_team != pos_team(hp) or Session.away_team != pos_team(ap):
					Session.line_override.clear()
					Session.scratches.clear()
				Session.home_team = pos_team(hp)
				Session.away_team = pos_team(ap)
				if Session.p1_team >= 0:
					Session.p1_team = Session.home_team if Session.p1_side == 0 else Session.away_team
				if Session.p2_team >= 0:
					Session.p2_team = Session.home_team if Session.p2_side == 0 else Session.away_team
				fe.save_game_set()
				ui.show_pointer(false)
				await fe.leave_screen(100)
				return 0
			7:
				break
		ui.reset_events()
	ui.show_pointer(false)
	await fe.leave_screen(100)
	return 3

# ---------------------------------------------------------------------------------------------
# New Exhibition Game
# ---------------------------------------------------------------------------------------------

## exhibition_mode (0x32da9): the scouting report, then the game; back to the desk (2)
func exhibition_mode() -> int:
	Session.mode = 0
	Session.saved_game = -1
	var r := await scouting_report_screen(Session.home_team, Session.away_team)
	if r != 4:
		await fe.play_game()
	return 2

## The nine team ratings of TEAMS.DB (+0x2dc) as a page, the better value of each marked, with the
## logos of the two teams. "teams" are the names, the visitors first.
func scouting_page(home: int, away: int) -> Dictionary:
	var gf := RosterSets._game_files()
	var own: Database = null
	if gf != null:
		own = Database.open(gf.read_raw("teams.db"), gf.read_raw("key.db"), gf.read_raw("att.db"))
	var dbs: Array = [own, own]
	var sets := []
	var shown := [home, away]                # whose logo: a league's team can be another set's
	if Session.mode != 0 and Session.league != null:
		dbs.fill(RosterSets.league_database(Session.league))
		for t in 2:
			var src := RosterSets.source_team(Session.league, shown[t])
			sets.append(int(src["set"]))
			shown[t] = int(src["idx"])
	else:
		for t in 2:
			var key: String = ["home", "away"][t]
			if fe.game != null:
				var db: Database = fe.game.db
				if fe.game.get("config") != null:
					db = fe.game.config.get("db_" + key, db)
				if db != null:
					dbs[t] = db
			var explicit = fe.game.get("set_" + key) if fe.game != null else null
			sets.append(int(explicit) if explicit != null else
				RosterSets.set_of_bytes(dbs[t].teams_db if dbs[t] != null else PackedByteArray()))
	var recs := []
	var made := []                           # the ratings made from the players (the newer roster sets)
	for t in 2:
		var at: int = [home, away][t] * 0x2e8
		recs.append(dbs[t].teams_db.slice(at, at + 0x2e8) if dbs[t] != null else PackedByteArray())
		var info: Database.TeamInfo = dbs[t].load_team([home, away][t]) if dbs[t] != null else null
		made.append(TeamRatings.of(info) if info != null and RosterSets.is_generated_index(sets[t]) else {})
	var labels := Exe.str_table(0xc6f48, 9)
	var ratings := []
	for i in 9:
		var b := Exe.u8(0xc6f6c + i)
		var of := func(t: int) -> int: return made[t].get(b, recs[t][0x2dc + b] if recs[t].size() > 0x2dc + b else 0)
		ratings.append([labels[i], of.call(1), of.call(0)])
	var names := [Database.cstring(recs[1], 0x1a, 13), Database.cstring(recs[0], 0x1a, 13)]
	var said := range(2).map(func(t): return Speech.code(Database.cstring(recs[t], 0, 5), sets[t], shown[t]))
	return {"photo": PhotoBg.GEM_PAUSE, "said": said, "title": "%s at %s" % names, "teams": names, "ratings": ratings,
		"logos": [[shown[1], sets[1]], [shown[0], sets[0]]], "paint": _paint_ratings}

## the ratings right of the rows, or in the middle of a page without any
func _paint_ratings(on: MenuSheet) -> void:
	const W := 900
	const PITCH := 52
	var p := on._page
	var x := MenuView.W - MenuPaint.X - W + 16 if p.has("rows") else (MenuView.W - W) / 2
	var top := MenuPaint.TOP - 16
	on._rect(x, top, W, 270 + 9 * PITCH + 20, MenuPaint.PANEL)
	for t in 2:
		var mid: int = [x + 190, x + W - 190][t]
		on._rect(mid - 150, top + 16, 300, 184, MenuView.PAPER)     # (some logos are dark)
		on._draw_logo(p["logos"][t][0], p["logos"][t][1], false, Vector2(mid, top + 108), 0.8)
		var name := on.v.elide_text(p["teams"][t], 360, MenuPaint.BODY)
		on._text(name, mid - on.v.tw(name, MenuPaint.BODY) / 2, top + 214, MenuView.AMBER, MenuPaint.BODY)
	for i in 9:
		var r: Array = p["ratings"][i]
		var y := top + 262 + i * PITCH
		on._text(r[0], x + (W - on.v.tw(r[0], MenuPaint.BODY)) / 2, y, MenuPaint.SOFT, MenuPaint.BODY)
		for t in 2:
			var s := str(r[1 + t])
			var best: bool = r[1 + t] > r[2 - t]
			var w := on.v.tw(s, MenuPaint.BODY)
			var at: int = [x + 190, x + W - 190][t] - w / 2
			if best:
				on._rect(at - 14, y - 6, w + 28, PITCH - 8, MenuView.PAPER)
			on._text(s, at, y, MenuView.INK if best else MenuView.WHITE, MenuPaint.BODY)

## scouting_report_screen (0x29f28): the scouting report before a game: play, the lines of the teams a
## user plays, or back. Returns 0 to play, 4 cancelled.
func scouting_report_screen(home: int, away: int) -> int:
	await fe.leave_screen(100)
	var p := scouting_page(home, away)
	var acts := ["play"]
	var rows := [MenuSheet.row("Play", "", "start")]
	for t in 2:
		var team: int = [away, home][t]
		if Session.p1_team == team or Session.p2_team == team:
			acts.append(team)
			rows.append(MenuSheet.row("Edit lines: %s" % p["teams"][t]))
	acts.append("back")
	rows.append(MenuSheet.row("Back"))
	p.merge({"rows": rows, "w": 760, "hints": [["move", "Move"], ["confirm", "Choose"], ["escape", "Back"]]})
	fe.play_loop("scouting")
	# the announcer: tonight's game (say_game_intro), in the play-offs the game of the series
	# (say_playoff_game_intro)
	if Session.original_game() < League.SEASON_GAMES:
		var all_stars: bool = p["said"][0] in ["ASE", "ASW"]
		fe.say(Speech.game_intro(p["said"][0], p["said"][1], Tables.team_abbrev[0xc] if all_stars else ""))
	else:
		var said: Array = Session.league.round_said(Session.game_number, home, away)
		fe.say(Speech.playoff_game_intro(p["said"][0], p["said"][1], (Session.original_game() - League.SEASON_GAMES) % 7 + 1,
			said[0], said[1]))
	var sel := 0
	var act = ""
	fe.sheet.open(PhotoBg.GEM_PAUSE)
	fe.sheet.begin()
	while not act is String or act == "":
		p["sel"] = sel
		fe.sheet.page(p)
		var a: String = await fe.sheet.wait()
		if fe.sheet.pointed["row"] >= 0:
			sel = fe.sheet.pointed["row"]
		if a in ["north", "south"]:
			sel = InGameScreens.step_row(rows, sel, -1 if a == "north" else 1)
		elif a == "escape":
			act = "back"
		elif a == "confirm":
			act = acts[sel]
			if act is int:
				await fe.edit_lines_for(act)
	await fe.leave_screen(100)
	fe.sheet.close()
	# tonight's line-ups (lineups_screen); Esc there cancels the game
	if act == "play" and await BoxScore.new(fe).lineups_screen(home, away) != 3:
		return 0
	return 4

# ---------------------------------------------------------------------------------------------
# the callbacks of the pause screen (pause_menu, unk_ceb8f / unk_cec4f)
# ---------------------------------------------------------------------------------------------

## menu_back_to_game (0x1a5a1)
func menu_back_to_game() -> int:
	return 1

## pause_sports_desk (0x1a5b1): after the game, straight back
func pause_sports_desk() -> int:
	return 5

## pause_sports_desk_confirm (0x1a5d4): leaving a game that is not over
func pause_sports_desk_confirm() -> int:
	var first := "Returning to sports central"
	if Session.mode == 1:
		first = "Returning to the playoff tree"
	elif Session.mode == 2:
		first = "Returning out of the game"
	if await fe.yes_no_dialog([first, "may lose this game's data.", "Do you wish to return?"]):
		return 5
	return 0

## exit_game_dialog (0x1a6a7): the program ends (credits_screen, back to DOS)
func exit_game_dialog() -> int:
	await fe.fade_loop(100)
	if await fe.yes_no_dialog(["Exiting the game", "may lose this game's data.", "Do you wish to exit?"]):
		await scr.fade_out(16)
		await fe.quit_program()
	return 0

## menu_go_to_replay (0x1a817): the instant replay of the match, then the pause screen again
func menu_go_to_replay() -> int:
	return 7

## set_goalie_menu_labels (0x1c852): the two goalies of each team's line table (" 00 X. NAME") and
## the mark of the one in the net (glyph 1 selected, 2 not), only for a team a user plays
func set_goalie_menu_labels() -> void:
	var m: Node = fe.game
	for t in 2:
		var base := 0xcee4f if t == 0 else 0xceeaf
		var parent := Menus.at(0xcedcf if t == 0 else 0xcedef)
		if m == null:
			parent.sub = 0
			continue
		var sim: Sim = m.sim
		parent.sub = base if sim.is_user_team(t) else 0
		var team := sim.teams[t]
		var lt := Lines.line_table(team)
		var sel := 2 if Entity.to_s16(team.goalie_request) < 0 else team.goalie_request & 1
		# the attribute bytes of the items, as set_goalie_menu_labels leaves them
		team.goalie_menu = PackedByteArray([2, 2, 2])
		team.goalie_menu[sel] = 1
		for g in 3:
			var it := Menus.at(base + g * 32)
			var name := "NONE"
			if g < 2:
				var r: int = lt[0x24 + g] - 25 if lt.size() > 0x25 else -1
				if team.info != null and r >= 0 and r < team.info.goalies.size() and team.info.goalies[r] != null:
					var p: Database.Player = team.info.goalies[r]
					name = "%02d %s. %s" % [p.number, p.first.left(1), p.last]
			it.text = ("\u0001 " if g == sel else "\u0002 ") + name
			it.x1 = maxi(scr.textwidth(it.text) + 8, 0x50)

func _goalie(team: int, which: int) -> int:
	if fe.game != null:
		Lines.choose_goalie(fe.game.sim, team, which)
		set_goalie_menu_labels()
	return 0

func menu_home_goalie1() -> int:
	return _goalie(0, 0)

func menu_home_goalie2() -> int:
	return _goalie(0, 1)

func menu_home_no_goalie() -> int:
	return _goalie(0, -1)

func menu_away_goalie1() -> int:
	return _goalie(1, 0)

func menu_away_goalie2() -> int:
	return _goalie(1, 1)

func menu_away_no_goalie() -> int:
	return _goalie(1, -1)

## menu_edit_lines_home / menu_edit_lines_away (0x1a8aa / 0x1a922): the line editor of the pause
## screen (unk_cf2ef) for a team of the match
func menu_edit_lines_home() -> int:
	return await _edit_lines(0)

func menu_edit_lines_away() -> int:
	return await _edit_lines(1)

func _edit_lines(side: int) -> int:
	if fe.game == null:
		return 0
	var ed := LineEditor.new(fe)
	await ed.edit(side, 0xcf2ef, 2, fe.game.sim.teams[side])
	return 2

## the box score between the periods and after the game (boxscore_screen 0x2d35a, BoxScore.gd)
func boxscore_screen(kind: int, from_period: int, to_period: int) -> int:
	return await BoxScore.new(fe).boxscore_screen(kind, from_period, to_period)

## the period of the game on the ice (_period_num, 1 based)
func _period_num() -> int:
	return periods_of(fe.game.sim) if fe.game != null else 3

## the periods begun so far. Sim.period 4 only says that the game is over: the count tells then
## whether there was an overtime
static func periods_of(sim: Sim) -> int:
	return sim.period + 1 if sim.period < 4 else maxi(sim.period_num, 1)

## menu_game_statistics (0x1a96d): the statistics of the two teams (game_statistics_screen)
func menu_game_statistics() -> int:
	await BoxScore.new(fe).game_statistics()
	return 2

## menu_player_stats: the current match's per-player statistics (Goals, Assists,
## Points, Shots on Goal, Penalty Minutes) with the goalie view on LEFT
func menu_player_stats() -> int:
	await fe.ingame.pause_player_stats(fe.game, fe.ingame._stats_start_team(fe.game.sim))
	return 2

## menu_period_stats: the current match's goals and shots per period
func menu_period_stats() -> int:
	await fe.ingame.pause_period_stats(fe.game)
	return 2

## menu_penalty_summary (0x1a9ac): the penalties of the game so far
func menu_penalty_summary() -> int:
	await BoxScore.new(fe).show_summary(2, _period_num())
	return 2

## menu_scoring_summary (0x1aa6d): the goals of the game so far
func menu_scoring_summary() -> int:
	await BoxScore.new(fe).show_summary(1, _period_num())
	return 2

## menu_team_scratches (0x1aac4): the players scratched by both teams
func menu_team_scratches() -> int:
	await BoxScore.new(fe).show_scratches()
	return 2

## menu_scouting_report: the pre-game report to look at during the game
func menu_scouting_report() -> int:
	var ids := BoxScore.new(fe)._team_ids(PackedByteArray())
	await fe._on_sheet(func(): return await fe.sheet.read(scouting_page(ids[0], ids[1])))
	return 0

## Save Game ... of the pause screen (broadcast_booth_screen 0x85924): an exhibition under a name
## (save_game_dialog: NAME.NHL), a league or play-off game as the league's GAME.SAV ("Saving Current
## League Game." / "Playoff Game." shown for at least 2 seconds); the game is left and goes on from
## there later.
func broadcast_booth_screen() -> int:
	if fe.game == null:
		return 0
	var data := saved_data(fe.game.sim, saved_looks(fe.game))
	if Session.mode == 0 or Session.league == null:
		var name := await save_game_dialog()
		if name == "":
			return 0
		if not SaveGame.write(SaveGame.saves_dir().path_join(name.to_upper() + ".NHL"), data):
			await fe.message_dialog(["Error while saving the game!"])
			return 0
		return 5
	var waiting := fe.leagues.saved_index(Session.league)
	if waiting >= 0 and waiting != Session.game_number \
			and await fe.message_dialog(["Another game of this league is saved.", "Save this one over it?"], ["No", "Yes"]) != 1:
		return 0
	var until := Time.get_ticks_msec() + 2000
	fe.message_show(["Saving Current", "League Game." if Session.mode == 2 else "Playoff Game."])
	await ui.frame()
	var ok := SaveGame.write((Session.league as League).dir.path_join("GAME.SAV"), data)
	while Time.get_ticks_msec() < until:
		await ui.frame()
	fe.restore_dialog_background()
	if not ok:
		await fe.message_dialog(["Error while saving the game!"])
		return 0
	return 5

## what a saved game holds: the session, the state of the match, and since version 2 all the settings
## it is played with (MatchSettings) and where the looks of the teams come from (saved_looks)
static func saved_data(sim: Sim, looks: Dictionary) -> Dictionary:
	return {
		"version": SaveGame.VERSION,
		"settings": Session.save_block(),
		"match": MatchSettings.snapshot(),
		"opts": looks,
		"summary": sim.summary_bytes(),
		"scores": LeagueScores.games.duplicate(true),
		"index": Session.game_number,
		"lines": Session.line_override.duplicate(),
		"scratches": Session.scratches.duplicate(),
		"sim": SaveGame.capture_match(sim),
	}

const LOOKS := ["set_home", "set_away", "evo_home", "evo_away", "appearance_home", "appearance_away"]

## the roster sets and the sweaters of the match `m` (view/Main.gd), as play_game's opts have them
static func saved_looks(m: Node) -> Dictionary:
	var out := {"jersey_home": m.sim.opt_jersey[0], "jersey_away": m.sim.opt_jersey[1]}
	for n in LOOKS:
		out[n] = m.get(n)
	for side in ["home", "away"]:
		out["pack_" + side] = RosterPacks.digest(int(out["set_" + side]))
		# players that were changed in the Central Registry go along: the game goes on with them, whatever is changed later
		var db = m.config.get("db_" + side)
		if db is Database and db.edited:
			out["teams_" + side] = [db.teams_db, db.key_db, db.att_db]
	return out

## save_game_dialog (0x85d6c): the name of the saved game (8 letters and digits); an empty one is asked
## again. When NAME.NHL exists: save over it, or another name (the old one to edit); the game that is
## being continued goes over its own file without a question. Returns the name, "" for cancel.
func save_game_dialog() -> String:
	var name := _continued
	while true:
		name = await fe.text_entry_dialog("Name of the saved game", 8, 5, true, name)
		if fe.entry_key == 0x1b:
			return ""
		if name.to_upper() == _continued or not FileAccess.file_exists(SaveGame.saves_dir().path_join(name.to_upper() + ".NHL")):
			return name
		match await fe.message_dialog(["There is already a game named %s" % name.to_upper()], ["Another name", "Save over it", "Cancel"]):
			1:
				return name
			2, -1:
				return ""
	return ""

var _continued := ""           # the name of the saved exhibition being played

## why the roster packs that are here do not do for a saved game, as the lines of a message; [] when they do
static func pack_problem(opts: Dictionary) -> Array:
	for side: String in ["home", "away"]:
		var s := int(opts.get("set_" + side, 0))
		if RosterSets.is_missed(s):
			return ["This saved game needs the roster pack %s." % RosterSets.roster_set_name(s), "It has been kept."]
		# (a game saved before 2027 does not say which version it had)
		var had := str(opts.get("pack_" + side, ""))
		if not opts.has("teams_" + side) and had != "" and RosterSets.is_known(s) and had != RosterPacks.digest(s):
			return ["This saved game had other players:", "another version of %s." % RosterSets.roster_set_name(s), "It has been kept."]
	return []

## the teams that a saved game was played with
static func saved_database(opts: Dictionary, side: String) -> Database:
	var s := int(opts.get("set_" + side, 0))
	var own = opts.get("teams_" + side)
	if own is Array and own.size() == 3 and own.all(func(b) -> bool: return b is PackedByteArray):
		var db := Database.open(own[0], own[1], own[2])
		if db != null:
			db.roster_set = s
			db.edited = true
		return db
	return RosterSets.pack_database(s) if RosterSets.is_generated_index(s) else RosterSets.exhibition_database(s)

## A saved exhibition (NAME.NHL) continued. Its file goes only when the game has been played to the
## end: who leaves again, or whose browser closes, has it as it was, and saving it once more replaces
## it. One that cannot be read is left alone, and the player is told.
func continue_exhibition(name: String) -> void:
	var path := SaveGame.saves_dir().path_join(name + ".NHL")
	var data := SaveGame.read(path)
	var why := SaveGame.problem(data)
	var opts := {}
	if why.is_empty() and data.has("opts"):
		why = pack_problem(data["opts"])
	if why.is_empty() and data.has("opts"):
		opts = {"db_home": saved_database(data["opts"], "home"), "db_away": saved_database(data["opts"], "away")}
		if opts["db_home"] == null or opts["db_away"] == null:
			why = ["The teams of this saved game are not here.", "It has been kept."]
	if not why.is_empty():
		await fe.message_dialog(why)
		return
	var keep := Session.save_block()
	_continued = name.to_upper()
	var played := await continue_saved(data, null, opts)
	_continued = ""
	Session.apply_block(keep)
	if League.match_completed(played, fe.last_sim):
		DirAccess.remove_absolute(path)

## A saved game (SaveGame.problem has nothing to say) played on: its settings and its teams' looks,
## then the match from the saved state. `opts`: for play_game, where the saved game has nothing itself.
## The player's own settings and lines are back afterwards (the camera is how he looks at it, now as then
## his own); the session's block is the caller's.
## Returns what play_game does.
func continue_saved(data: Dictionary, db: Database = null, opts := {}) -> int:
	var own := MatchSettings.snapshot()
	var saved: Dictionary = data.get("match", {}).duplicate()
	own.erase("camera")
	saved.erase("camera")
	var lines := Session.line_override
	var scratches := Session.scratches
	Session.apply_block(data["settings"])
	MatchSettings.restore(saved)
	Session.game_number = data.get("index", -1)
	Session.line_override = data.get("lines", {})
	Session.scratches = data.get("scratches", {})
	LeagueScores.games = data.get("scores", [])
	var played: int = await fe.play_game(db, data["sim"], opts.merged(data.get("opts", {}), true))
	MatchSettings.restore(own)
	Session.line_override = lines
	Session.scratches = scratches
	return played

