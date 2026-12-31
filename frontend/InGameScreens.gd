class_name InGameScreens
extends RefCounted
## The in-game menus of the front end, split out of frontend/FrontEnd.gd: the pause / intermission
## menu (pause_menu variant 0) and the menu after the game, with their settings, lines and goalie
## entries, and the match's Player stats and Period stats. FrontEnd creates one on first use
## (`fe.ingame`). The menu models are frontend/InGameMenu.gd and PostGameMenu.gd; the pages are
## painted by frontend/MenuSheet.gd (`fe.sheet`), which also reads the keys, pads and the mouse.

const SettingText := preload("res://frontend/SettingText.gd")

var fe: FrontEnd
var sheet: MenuSheet:
	get:
		return fe.sheet

func _init(owner: FrontEnd) -> void:
	fe = owner

## what an entry of the menu is for, beside the list
const ABOUT := {
	"back": "Play on.",
	"replay": "Watch the last seconds again, from any side.",
	"outoftown": "The scores of the other games.",
	"lines": "Who plays on which line, for either team.",
	"edit_home": "Who plays on which line. For the computer's team you can only look.",
	"edit_away": "Who plays on which line. For the computer's team you can only look.",
	"goalie": "Change the goalie, or pull him for an extra attacker.",
	"goalie_home": "Change the goalie, or pull him for an extra attacker.",
	"goalie_away": "Change the goalie, or pull him for an extra attacker.",
	"statistics": "The players, the periods, goals, penalties and how the teams compare.",
	"stats": "Shots, hits, power plays and time in the attack zone.",
	"player_stats": "Goals, assists, shots and penalties of every player.",
	"period_stats": "Goals and shots of each period.",
	"penalty": "Who went to the box, for what and when.",
	"scoring": "Every goal with its assists.",
	"scouting": "How the teams compare.",
	"scratches": "Who does not dress for this game.",
	"settings": "The rules, the teams, the controllers and how to play.",
	"game_settings": "Rules, camera, speed and sound.",
	"team_settings": "Jersey, controller, position lock and the shot helpers of each team.",
	"controllers": "The keys and buttons for playing.",
	"how_to_play": "What the keys and buttons do on the ice.",
	"save": "Save this game and go on with it later.",
	"sports": "End this game here.",
	"exit": "Close the game.",
}

# ---------------------------------------------------------------------------------------------
# the menu of a paused match (default, pause_menu variant 0)
# ---------------------------------------------------------------------------------------------

## pause_menu replacement: one list, the entries with the old menu's name open the GameScreens
## implementations; goalie choice reuses Lines.choose_goalie.
## Variant 1 (intermission) shows the temporary Out of Town entry while the period-end sequence is
## pending; choosing it runs the existing sequence once and returns without the entry. Unattended
## intermissions (no users) keep the legacy auto-continue timing instead of stalling.
## Returns the legacy codes: 1 back to the game, 2 left, 7 instant replay.
func pause_menu_new(m: Node, variant: int = 0) -> int:
	await _menu_begin(m, 3)
	var ig := InGameMenu.new()
	ig.set_oott(not fe._oott.is_empty())
	# NOTE: _oott keeps its data while the menu runs (the Out of Town handler
	# consumes it); every menu exit below clears it via _pause_menu_leave so a
	# later ordinary pause never shows a stale entry.
	var uh: bool = m.sim.is_user_team(0)
	var ah: bool = m.sim.is_user_team(1)
	var auto := variant == 1 and Session.p1_team < 0 and Session.p2_team < 0
	sheet.begin()
	while true:
		var p := menu_page(ig, m, uh, ah, [["move", "Move"], ["confirm", "Open"], ["escape", "Back to the game" if ig.page == "" else "Back"]])
		p["title"] = match_title(m.sim, variant == 1) if ig.page == "" else ig.page_title()
		sheet.page(p)
		var a: String = await sheet.wait(15000 if auto else 0)
		if sheet.pointed["row"] >= 0:
			ig.select(sheet.pointed["row"], uh, ah)
		match a:
			"north", "south":
				ig.move(-1 if a == "north" else 1, uh, ah)
			"confirm":
				var done := await _pause_new_enter(ig, m, uh, ah)
				if done == "outoftown":
					ig.set_oott(false)
				elif done != "":
					return _pause_menu_leave(int(done))
			"escape", "start", "":
				if a == "escape" and ig.back():
					continue
				await fe.leave_screen(100)
				return _pause_menu_leave(1)
	return _pause_menu_leave(1)   # unreachable (the loop only leaves above)

func _menu_begin(m: Node, hub: int) -> void:
	fe.refresh_menu_input()
	fe.game = m
	fe.set_pause_menu_labels(Session.mode)
	fe.set_hub_title(hub)
	fe.games.set_goalie_menu_labels()
	await fe.scr.fade_out(16)
	fe.scr.clearclip()
	fe.scr.clear(0)
	fe.scr.setfont(fe.font_main)
	sheet.open(PhotoBg.GEM_PAUSE)
	fe.play_loop("pause")

## the page of the menu: `ig` is the in-game menu or the one after the game
func menu_page(ig, m: Node, uh: bool, ah: bool, hints: Array) -> Dictionary:
	var at: int = ig.sel
	var rows := menu_rows(ig, uh, ah)
	for i in rows.size():
		if ig.action_at(i).ends_with("_home") or ig.action_at(i).ends_with("_away"):
			rows[i]["value"] = _stat_team_name(m.sim.teams[0 if ig.action_at(i).ends_with("_home") else 1])
	return {"photo": PhotoBg.GEM_PAUSE, "title": match_title(m.sim), "rows": rows, "sel": at, "w": 760,
		"help": [ig.label_at(at), ABOUT.get(ig.action_at(at), "")], "hints": hints}

static func menu_rows(ig, uh: bool, ah: bool) -> Array:
	return range(ig.n_items()).map(func(i): return MenuSheet.row(ig.label_at(i), "", "go",
		ig.enabled_at(i, uh, ah) if ig is InGameMenu else true))

## the score and the time: "Red Wings 2, Flyers 1    2nd period 4:31". In the break the match already
## counts the next period: "After the 1st period".
func match_title(sim: Sim, in_break := false) -> String:
	var when := "%s %d:%02d" % [period_name(sim.period), sim.clock_seconds / 60, sim.clock_seconds % 60]
	if in_break and sim.period > 0:
		when = break_name(sim.period)
	return "%s %d,  %s %d     %s" % [_stat_team_name(sim.teams[0]), sim.teams[0].goals,
		_stat_team_name(sim.teams[1]), sim.teams[1].goals, when]

static func period_name(i: int) -> String:
	return ["1st period", "2nd period", "3rd period"][i] if i < 3 else ("Overtime" if i == 3 else "Overtime %d" % (i - 2))

## the break before period `i`, by the one that was played
static func break_name(i: int) -> String:
	return "After the " + period_name(i - 1) if i <= 3 else "After " + period_name(i - 1).to_lower()

## leave the menu with a code, forgetting any pending Out of Town (resuming, replaying out, saving
## away or idling out all end its pendency)
func _pause_menu_leave(code: int) -> int:
	fe._oott = {}
	sheet.close()
	return code

## the menu after the game (the box score comes first). There is no game to go back to, so Esc
## stays in the menu. Returns 2 (the main menu) or 0 (quit).
func pause_postgame(m: Node) -> int:
	await _menu_begin(m, 5)
	var pg := PostGameMenu.new()
	sheet.begin()
	while true:
		var p := menu_page(pg, m, true, true, [["move", "Move"], ["confirm", "Open"]])
		p["title"] = "Final score:  %s %d,  %s %d" % [_stat_team_name(m.sim.teams[0]), m.sim.teams[0].goals,
			_stat_team_name(m.sim.teams[1]), m.sim.teams[1].goals]
		if pg.action_at(pg.sel) == "sports":
			p["help"][1] = "Leave the arena."
		sheet.page(p)
		var a: String = await sheet.wait()
		if sheet.pointed["row"] >= 0:
			pg.sel = sheet.pointed["row"]
		match a:
			"north", "south":
				pg.move(-1 if a == "north" else 1)
			"confirm":
				var done := await _pause_new_enter(pg, m, m.sim.is_user_team(0), m.sim.is_user_team(1))
				if done != "":
					return _pause_menu_leave(int(done))
	return _pause_menu_leave(0)   # unreachable (the loop only leaves above)

## Run the selected entry; "" keeps the menu open, "0"/"1"/"2"/"7" leave with that code, "outoftown"
## when the scores were shown. `ig` is the in-game menu or the post-game menu (both expose activate()).
func _pause_new_enter(ig, m: Node, uh: bool, ah: bool) -> String:
	var act: String = ig.activate(uh, ah)
	match act:
		"back":
			await fe.leave_screen(100)
			return "1"
		"replay":
			if m.sim.replay.frame_count() > 0:
				await fe.leave_screen(100)
				return "7"
			await sheet.ask(["There is nothing to replay yet."])
		"outoftown":
			sheet.close()
			await fe._run_pending_oott(m)
			sheet.open(PhotoBg.GEM_PAUSE)
			sheet.begin()
			return "outoftown"
		"edit_home":
			await pause_edit_lines(m, 0)
		"edit_away":
			await pause_edit_lines(m, 1)
		"goalie_home", "goalie_away":
			await _choose_goalie(m, 0 if act == "goalie_home" else 1)
		"stats":
			await fe.games.menu_game_statistics()
		"player_stats":
			await pause_player_stats(m, _stats_start_team(m.sim))
		"period_stats":
			await pause_period_stats(m)
		"penalty":
			await fe.games.menu_penalty_summary()
		"scoring":
			await fe.games.menu_scoring_summary()
		"scouting":
			await fe.games.menu_scouting_report()
		"scratches":
			await fe.games.menu_team_scratches()
		"game_settings":
			await pause_game_settings(m)
		"team_settings":
			await pause_team_settings(m)
		"controllers":
			await pause_controllers(m)
		"how_to_play":
			await FrontMenu.HowToPlay.guide(fe, FrontMenu.new(fe).gameplay_guide_lines(), PhotoBg.GEM_PAUSE)
		"save":
			if await fe.games.broadcast_booth_screen() == 5:
				await fe.leave_screen(100)
				return "2"
		"sports":
			# (a playoff or league game goes back to its own page, and loses as much)
			if await _yes(InGameMenu.sports_lines(Session.mode)):
				await fe.leave_screen(100)
				return "2"
		"exit":
			if await _yes(InGameMenu.exit_lines()):
				await sheet.fade_out()
				await fe.quit_program()
				return "0"
	sheet.open(PhotoBg.GEM_PAUSE)
	sheet.begin()
	return ""

func _yes(lines: Array) -> bool:
	return await sheet.ask(lines, ["No", "Yes"]) == 1

func _choose_goalie(m: Node, t: int) -> void:
	var now := _pause_goalie_sel(m, t)
	var rows := []
	var names := _pause_goalie_names(t)
	for i in names.size():
		rows.append(MenuSheet.row(names[i] if i < 2 else "No goalie, extra attacker", "In goal" if i == now and i < 2 else ("Now" if i == now else "")))
	var pick := await sheet.choose_beside("Goalie: %s" % _stat_team_name(m.sim.teams[t]), rows, now)
	if pick >= 0:
		Lines.choose_goalie(m.sim, t, pick if pick < 2 else -1)
		fe.games.set_goalie_menu_labels()

func _pause_goalie_sel(m: Node, t: int) -> int:
	var w := Entity.to_s16(m.sim.teams[t].goalie_request)
	return 2 if w < 0 else w & 1

## goalie names like set_goalie_menu_labels ("NN X. NAME", NONE third)
func _pause_goalie_names(t: int) -> Array:
	var out: Array = []
	var team: Team = fe.game.sim.teams[t]
	var lt := Lines.line_table(team)
	for g in 2:
		var r: int = lt[0x24 + g] - 25 if lt.size() > 0x25 else -1
		var nm := "NONE"
		if team.info != null and r >= 0 and r < team.info.goalies.size() and team.info.goalies[r] != null:
			var p: Database.Player = team.info.goalies[r]
			nm = "%02d %s. %s" % [p.number, p.first.left(1), p.last]
		out.append(nm)
	out.append("NONE")
	return out

# ---------------------------------------------------------------------------------------------
# Player stats and Period stats
# ---------------------------------------------------------------------------------------------

## The current match's Player stats, from Team.player_stats / Team.goalie_stats (reset every match).
func pause_player_stats(m: Node, start_team: int) -> void:
	var sim: Sim = m.sim
	await pause_player_stats_teams([sim.teams[0], sim.teams[1]], start_team)

## The Player stats page for two explicit teams, so a stored league fixture can use it with its own
## per-game roster. Left and right go through the columns to sort by, the goalies' table left of the
## first; page up / down and the player's A key change the team. With `ps` (roster slot -> point
## streak) and `gp` (games played), one dictionary a team, it is the league's table with those two.
func pause_player_stats_teams(teams: Array, start_team: int, ps: Array = [],
		gp: Array = []) -> void:
	var team := clampi(start_team, 0, 1)
	var league := ps.size() == 2
	var col := InGameStats.COL_GOALS
	var sel := 0
	var goalie := false
	sheet.open(PhotoBg.GEM_PAUSE)
	sheet.begin()
	while true:
		var p := player_stats_page(teams, team, col, goalie, ps[team] if league else null, gp[team] if gp.size() == 2 else null)
		var n: int = p["table"]["cells"].size()
		sel = clampi(sel, 0, maxi(0, n - 1))
		p["sel"] = sel
		sheet.page(p)
		var a: String = await sheet.wait()
		if sheet.pointed["row"] >= 0:
			sel = sheet.pointed["row"]
		if sheet.pointed["tab"] >= 0:
			team = sheet.pointed["tab"]
		if sheet.pointed["column"] > 0 and not goalie:
			col = _sort_column(sheet.pointed["column"], league)
		match a:
			"north", "south":
				sel += -1 if a == "north" else 1
			"west", "east":
				var step := -1 if a == "west" else 1
				var to: Dictionary = InGameStats.league_step_view(goalie, col, step) if league \
					else InGameStats.step_view(goalie, col, step)
				goalie = bool(to["goalie"])
				col = int(to["col"])
				sel = 0
			"prev", "next", "extra":
				team = 1 - team
				sel = 0
			"confirm", "escape":
				break
	await sheet.keys_up()

## the header (counted with the names) of the column the players are sorted by, and back
static func _sort_header(col: int, league: bool) -> int:
	if not league:
		return col + 1
	return 1 if col == InGameStats.COL_GP else (9 if col == InGameStats.COL_PS else col + 2)

static func _sort_column(header: int, league: bool) -> int:
	for col in [InGameStats.COL_GP, InGameStats.COL_PS]:
		if league and _sort_header(col, true) == header:
			return col
	return header - (2 if league else 1)

func player_stats_page(teams: Array, team: int, col: int, goalie: bool, ps = null, gp = null) -> Dictionary:
	var t: Team = teams[team]
	var league := ps is Dictionary
	var table := goalie_table(t) if goalie else player_table(t, col, ps, gp)
	return {"photo": PhotoBg.GEM_PAUSE, "title": "Goalie stats" if goalie else "Player stats",
		"tabs": teams.map(_stat_team_name), "tab": team, "table": table,
		"hints": [["move", "Move"], ["change", "Sort by" if not goalie else "Players"], ["page", "Team"], ["escape", "Back"]]}

## The players' table. `ps` and `gp` (roster slot -> value) add the games played on the left and the
## league's point streak on the right; the streak is the persisted counter, so sorting matches it.
func player_table(t: Team, col: int, ps = null, gp = null) -> Dictionary:
	var league := ps is Dictionary
	var extra := {}
	if league and col == InGameStats.COL_GP and gp is Dictionary:
		extra = gp
	elif league and col == InGameStats.COL_PS:
		extra = ps
	var cells: Array = []
	for e: Dictionary in InGameStats.player_rows(t, col, extra):
		var row: Array = ["#%d %s" % [int(e["number"]), str(e["name"])]]
		if league:
			row.append(str(int((gp as Dictionary).get(int(e["roster"]), 0))) if gp is Dictionary else "0")
		row.append_array([str(int(e["g"])), str(int(e["a"])), str(int(e["p"])),
			str(int(e["sog"])), str(int(e["pim"])),
			InGameStats.plus_minus_text(int(e["pm"])), str(e["pct"])])
		if league:
			row.append(str(int((ps as Dictionary).get(int(e["roster"]), 0))))
		cells.append(row)
	return {"headers": InGameStats.player_stat_headers(league, league), "cells": cells,
		"active": _sort_header(col, league), "spread": true}

func goalie_table(t: Team) -> Dictionary:
	var cells: Array = []
	for e: Dictionary in InGameStats.goalie_rows(t):
		cells.append(["#%d %s" % [int(e["number"]), str(e["name"])],
			str(int(e["gp"])), str(int(e["min"])), str(e["gaa"]), str(int(e["w"])),
			str(int(e["l"])), str(int(e["t"])), str(int(e["ga"])), str(int(e["sa"])), str(e["pct"])])
	if cells.is_empty():
		cells.append(["No goalie statistics recorded."])
	return {"headers": ["Goalie", "GP", "MIN", "GAA", "W", "L", "T", "GA", "SA", "PCT"], "cells": cells, "spread": true}

## the current match's Period stats: the two teams' goals and shots for each period played, plus
## the running period while it is being played, and the totals
func pause_period_stats(m: Node) -> void:
	await sheet.read(period_stats_page(m.sim))

func period_stats_page(sim: Sim) -> Dictionary:
	var periods := InGameStats.period_rows(sim)
	var headers := ["Goals / shots on goal"]
	for r: Dictionary in periods:
		headers.append(str(r["label"]))
	headers.append("Total")
	var cells := []
	for t in 2:
		var row := [_stat_team_name(sim.teams[t])]
		for e: Dictionary in periods:
			row.append("%d / %d" % [int(e["home_goals" if t == 0 else "away_goals"]), int(e["home_shots" if t == 0 else "away_shots"])])
		row.append("%d / %d" % [sim.teams[t].goals, sim.teams[t].shots])
		cells.append(row)
	return {"photo": PhotoBg.GEM_PAUSE, "title": "Period stats", "table": {"headers": headers, "cells": cells, "spread": true}}

## the team the Player Stats screen opens on: the home human, else the away
## human, else the home side
func _stats_start_team(sim: Sim) -> int:
	return 0 if sim.is_user_team(0) else (1 if sim.is_user_team(1) else 0)

func _stat_team_name(t: Team) -> String:
	if t.title_name != "":
		return t.title_name
	if t.info != null:
		return t.info.name
	return t.abbrev()

# ---------------------------------------------------------------------------------------------
# settings during a match
# ---------------------------------------------------------------------------------------------

## the rows of a settings page, their value to be changed with left and right; "id" is the setting
static func value_rows(entries: Array) -> Array:
	return entries.map(func(e: MenuHub.Entry):
		var r := MenuSheet.row(SettingText.name_of(e.text),
			SettingText.value_of(e.text, e.values[clampi(e.value, 0, e.values.size() - 1)]) if not e.values.is_empty() else "",
			"value" if e.values.size() > 1 else "go", e.enabled)
		r["id"] = e.text
		return r)

## the next row up or down that can be chosen, round the ends
static func step_row(rows: Array, sel: int, dir: int) -> int:
	for i in rows.size():
		sel = posmod(sel + dir, rows.size())
		if rows[sel]["enabled"]:
			break
	return sel

## Game settings: the pages, names, values and help of the front menu's Options that are not a
## team's. A change goes through at once: Session, GAME.SET and the live match (the camera too),
## but a new period length only from the next period on.
func pause_game_settings(m: Node) -> void:
	var tab := 0
	var sel := 0
	sheet.begin()
	while true:
		var p := game_settings_page(tab, sel)
		var rows: Array = p["rows"]
		sel = p["sel"]
		sheet.page(p)
		var a: String = await sheet.wait()
		if sheet.pointed["row"] >= 0:
			sel = sheet.pointed["row"]
		if sheet.pointed["tab"] >= 0:
			tab = sheet.pointed["tab"]
			sel = 0
		match a:
			"north", "south":
				sel = step_row(rows, sel, -1 if a == "north" else 1)
			"west", "east", "confirm":
				_pause_rules_change(m, setting_index(rows[sel]["id"]), a != "west")
			"prev", "next":
				tab = posmod(tab + (1 if a == "next" else -1), p["tabs"].size())
				sel = 0
			"escape":
				break
	await sheet.keys_up()

func game_settings_page(tab: int, sel: int) -> Dictionary:
	var tabs := LockerRoom.TABS.filter(func(t): return t[1] == 0)
	var rows := value_rows(_pause_rules_rows()).filter(func(r): return r["id"] in tabs[tab][2])
	rows.sort_custom(func(a, b): return tabs[tab][2].find(a["id"]) < tabs[tab][2].find(b["id"]))
	sel = clampi(sel, 0, rows.size() - 1)
	var id: String = rows[sel]["id"]
	var help := SettingText.help_of(id)
	if id == "Period Length":
		help += "\nA change counts from the next period."
	return {"photo": PhotoBg.GEM_PAUSE, "title": "Game settings", "tabs": tabs.map(func(t): return t[0]), "tab": tab,
		"rows": rows, "sel": sel, "help": [SettingText.name_of(id), help],
		"hints": [["move", "Move"], ["change", "Change"], ["page", "Page"], ["escape", "Back"]]}

## the place of a setting among the rows of FrontMenu, -1 when it is not there now
static func setting_index(id: String) -> int:
	return FrontMenu.setting_specs().map(func(s): return s[0]).find(id)

## live rows for the rules screen (rebuilt per draw: values follow Session)
func _pause_rules_rows() -> Array:
	return FrontMenu.settings_entries(Session.option_flags, Session.sound_device, Session.sound_enabled)

## a rules row to its next or previous value, written through (Session + GAME.SET + the live match +
## menu audio)
func _pause_rules_change(m: Node, sel: int, forward := true) -> void:
	var rows := _pause_rules_rows()
	if sel < 0 or sel >= rows.size():
		return
	var e: MenuHub.Entry = rows[sel]
	if not e.enabled or e.values.size() < 2:
		return
	# toggled_flags is authoritative (it reads Session.option_flags, so the
	# throwaway entry above only gates enabled/multi-choice rows)
	Session.option_flags = FrontMenu.toggled_flags(Session.option_flags, sel, forward)
	if e.text == "Period Length":
		m.sim.request_period_length(MatchSettings.period_index(Session.option_flags))
	fe.save_game_set()
	if FrontMenu.needs_audio_apply(sel):
		if Session.option_flags & 0x40:
			if not fe.loop_playing() and fe.loop_name != "":
				fe.play_loop(fe.loop_name)
		else:
			fe.stop_loop()
	_apply_rules_to_match(m)

## the toggled flags into the live match + its audio (the legacy Accept mirror).
## The camera row applies to the live view at once (Session + settings.cfg
## are already written by toggled_flags); other rows never touch the camera.
func _apply_rules_to_match(m: Node) -> void:
	var f := Session.option_flags
	InGameMenu.rules_apply(m.sim, f, MatchSettings.line_auto)
	m.sim.goalie_envelope_lateral = MatchSettings.goalie_envelope_lateral()
	m.sim.goalie_envelope_depth = MatchSettings.goalie_envelope_depth()
	m.sfx_on = f & 0x80 != 0
	m.music_on = f & 0x40 != 0
	if m.music != null:
		m.music.set_music_enabled(m.music_on)
	if m.has_method("apply_camera"):
		m.apply_camera(MatchSettings.camera)

## Team settings, a tab a team: the front menu's team rows with their meaning. Every value is read
## live from the match, and every change writes the same live state the front menu configures at
## match start (Session p1/p2 + input profiles + sim user sides for controllers; the sim per-team
## stances otherwise, which take effect through the same stoppage paths).
func pause_team_settings(m: Node) -> void:
	var t := _stats_start_team(m.sim)
	var row := 0
	fe.refresh_menu_input()
	sheet.begin()
	while true:
		var p := team_settings_page(m, t, row)
		sheet.page(p)
		var a: String = await sheet.wait()
		if sheet.pointed["row"] >= 0:
			row = sheet.pointed["row"]
		if sheet.pointed["tab"] >= 0:
			t = sheet.pointed["tab"]
		match a:
			"north", "south":
				row = step_row(p["rows"], row, -1 if a == "north" else 1)
			"west", "east", "confirm":
				_pause_settings_change(m, t, row, a != "west")
			"prev", "next":
				t = 1 - t
			"escape":
				break
		if not InGameMenu.setting_changeable(m, t, row):
			row = InGameMenu.SETTING_ROWS.find("Position Lock")   # (what can be locked differs by team; Position Lock can always change)
	await sheet.keys_up()

func team_settings_page(m: Node, t: int, sel: int) -> Dictionary:
	var rows := []
	for r in InGameMenu.SETTING_ROWS.size():
		var id: String = InGameMenu.SETTING_ROWS[r]
		rows.append(MenuSheet.row(SettingText.name_of(id), SettingText.value_of(id, InGameMenu.setting_value(m, t, r)), "value",
			InGameMenu.setting_changeable(m, t, r)))
	rows[0]["swatch"] = _pause_jersey_color(m, t)
	var about: String = InGameMenu.SETTING_ROWS[sel]
	return {"photo": PhotoBg.GEM_PAUSE, "title": "Team settings",
		"tabs": ["Home: %s" % _stat_team_name(m.sim.teams[0]), "Away: %s" % _stat_team_name(m.sim.teams[1])], "tab": t,
		"rows": rows, "sel": sel, "help": [SettingText.name_of(about), SettingText.help_of(about)],
		"hints": [["move", "Move"], ["change", "Change"], ["page", "Team"], ["escape", "Back"]]}

## a value of a team to the next or previous one, written into the live match
func _pause_settings_change(m: Node, t: int, row: int, forward := true) -> void:
	if not InGameMenu.setting_changeable(m, t, row):
		return
	if InGameMenu.SETTING_ROWS[row] == "Controller":
		var profiles := ControllerProfiles.names(ControllerProfiles.load_all())
		var pair := FrontMenu.cycle_controller(InGameMenu.side_controller(m, 0), InGameMenu.side_controller(m, 1), t, profiles, forward)
		_pause_apply_controllers(m, str(pair[0]), str(pair[1]))
	else:
		InGameMenu.settings_cycle(m, t, row, 1 if forward else -1)
		# a jersey change is a complete palette swap; all other rows only
		# touch live stances, so the uniform rebuild is kept to this row
		if InGameMenu.SETTING_ROWS[row] == "Jersey" and m.has_method("apply_jerseys"):
			m.apply_jerseys()

## the Controllers page of the front menu over the paused match, which goes on with the new keys
func pause_controllers(m: Node) -> void:
	await FrontMenu.new(fe).open_controllers()
	await sheet.keys_up()
	fe.refresh_menu_input()
	FrontMenu.apply_session_profiles()
	if m.get("controls") != null:
		m.controls.reset()

## write a controller pair with the Exhibition match-start semantics: Session
## p1/p2 fields, input profiles on the controlling players, sim user sides
## (re-picked only when the sides change, so a profile swap never snaps the
## cursor), and GAME.SET like the Exhibition toggles.
func _pause_apply_controllers(m: Node, home_ctl: String, away_ctl: String) -> void:
	var sim = m.sim
	var old_home := InGameMenu.side_controller(m, 0)
	var old_away := InGameMenu.side_controller(m, 1)
	var cfg := FrontMenu.controller_session(home_ctl, away_ctl, Session.home_team, Session.away_team)
	Session.p1_team = int(cfg["p1_team"])
	Session.p1_side = int(cfg["p1_side"])
	Session.p1_device = int(cfg["p1_device"])
	Session.p2_team = int(cfg["p2_team"])
	Session.p2_side = int(cfg["p2_side"])
	Session.p2_device = int(cfg["p2_device"])
	FrontMenu.apply_side_profile(home_ctl, 0 if int(cfg["p1_side"]) == 0 else 1)
	FrontMenu.apply_side_profile(away_ctl, 0 if int(cfg["p1_side"]) == 1 else 1)
	FrontMenu.apply_spare_controllers()
	if m.get("controls") != null:
		if home_ctl != old_home:
			m.controls.reset_player(0 if int(cfg["p1_side"]) == 0 else 1)
		if away_ctl != old_away:
			m.controls.reset_player(0 if int(cfg["p1_side"]) == 1 else 1)
	var u1 := Session.user_side(0)
	var u2 := Session.user_side(1)
	if sim.user1_team != u1 or sim.user2_team != u2:
		sim.user1_team = u1
		sim.user2_team = u2
		sim.assign_users()
	fe.save_game_set()

## the live body colour of one side's selected jersey, read through the same
## match palette the players are drawn with; the record is the fallback
func _pause_jersey_color(m: Node, t: int) -> Color:
	if m != null and m.get("palette") != null and m.get("sim") != null:
		var pal = m.palette
		if t >= 0 and t < pal.remap.size():
			var remap: PackedByteArray = pal.remap[t]
			if remap.size() > JerseyText.BODY_SOURCE:
				var idx := int(remap[JerseyText.BODY_SOURCE])
				if idx >= 0 and idx < pal.colors.size():
					return pal.colors[idx]
	if m == null or m.get("sim") == null:
		return Color(0.5, 0.5, 0.5)
	var source := int(m.appearance_home if t == 0 else m.appearance_away)
	if source < 0:
		source = int(m.home_team if t == 0 else m.away_team)
	var set_index := int(m.set_home if t == 0 else m.set_away)
	var jersey := clampi(int(m.sim.jersey_mode(t)), Sim.JERSEY_HOME, Sim.JERSEY_AWAY)
	return JerseyText.team_color(source, set_index, jersey)

# ---------------------------------------------------------------------------------------------
# the line editor (a match's teams, and the league's from its hub)
# ---------------------------------------------------------------------------------------------

func pause_edit_lines(m: Node, side: int) -> void:
	# an AI team's lines open read-only: the roster and current assignment are
	# visible, but the editor refuses every mutation and the exit never writes
	var team: Team = m.sim.teams[side]
	if team == null or team.info == null:
		return
	var oog := {}
	for r in 28:
		if team.entity_of[r] <= -3:
			oog[r] = true
	var ed := InGameEdit.new(side)
	var gf := LinePresets.game_files(fe)
	ed.load_team(team.info.index, team.info, Lines.line_table(team), oog,
		LinePresets.original_of(team.info, gf))
	ed.bench = team.game_dressed.duplicate()
	ed.read_only = not m.sim.is_user_team(side)
	# the exit apply writes back into the live line table (shared loop below);
	# a read-only AI excursion never reaches it
	await _run_edit_lines(ed, func() -> void:
		if ed.read_only:
			return
		var live := Lines.line_table(m.sim.teams[ed.team_side])
		for i in mini(ed.lt.size(), live.size()):
			live[i] = ed.lt[i])

## The editor over `ed`: the four columns, or the players that can take a place. Esc in the columns
## uses the lines and leaves (on_exit_apply); callers build the InGameEdit for their own context
## (live team or league database) and supply the matching exit apply (live table or league file).
func _run_edit_lines(ed: InGameEdit, on_exit_apply: Callable) -> void:
	sheet.open(PhotoBg.GEM_EDIT)
	sheet.begin()
	while true:
		sheet.page(edit_page(ed))
		var a: String = await sheet.wait()
		var on: Dictionary = sheet.pointed
		if ed.mode == "options" and on["answer"] >= 0:
			ed.options = on["answer"]
		elif ed.mode == "sub" and on["row"] >= 0:
			ed.sub_cursor = on["row"]
		elif ed.mode == "normal" and on["own"] is Dictionary:
			ed.col = on["own"]["b"][0]
			ed.row = on["own"]["b"][1]
		var dir := -1 if a in ["north", "west", "prev"] else 1
		if a != "mouse":
			ed.note = ""
		match a:
			"north", "south":
				if ed.mode == "options":
					ed.move_options(dir)
				elif ed.mode == "sub":
					ed.move_candidate(dir, ed.candidates(ed.sub_slot).size())
				else:
					ed.move_up_down(dir)
			"west", "east":
				if ed.mode == "options":
					ed.move_options(dir)
				elif ed.mode == "sub":
					ed.cycle_attr(dir)
				else:
					ed.move_left_right(dir)
			"prev", "next", "special":
				if ed.mode != "options":
					ed.cycle_attr(dir)
			"extra":
				if ed.mode == "normal":
					ed.open_options()
					if ed.read_only:
						ed.note = LOOK_ONLY
			"confirm":
				_pause_edit_confirm(ed)
			"escape":
				if ed.mode == "options":
					ed.cancel_options()
				elif ed.mode == "sub":
					ed.cancel_sub()
				else:
					break
	on_exit_apply.call()
	await sheet.keys_up()

const LOOK_ONLY := "The computer's lines: you can only look at them."

## enter substitution on a player, confirm a candidate, choose an option; `note` tells what it did
func _pause_edit_confirm(ed: InGameEdit) -> void:
	if ed.mode == "options":
		_pause_edit_option(ed)
	elif ed.mode == "sub":
		var cands := ed.candidates(ed.sub_slot)
		if ed.sub_cursor >= 0 and ed.sub_cursor < cands.size():
			var slot := ed.sub_slot
			var was := ed.slot_roster(slot)
			ed.confirm_sub(int(cands[ed.sub_cursor]))
			if ed.slot_roster(slot) != was:
				ed.note = "%s is on the line." % ed.entry_name(slot)
		else:
			ed.cancel_sub()
	elif not ed.begin_sub():
		ed.note = LOOK_ONLY if ed.read_only else "Nobody can take this place now."

## run one options choice with the shared LinePresets semantics (original
## restores the pristine formation, default loads the saved one and refuses
## when none is saved yet, save stores the working table without touching
## the original). Like the Exhibition editor, immediate and file-free except
## the save itself.
func _pause_edit_option(ed: InGameEdit) -> void:
	match ed.options:
		0:
			ed.lt = ed.original.duplicate()
			ed.note = "The original lines are back."
		1:
			var dlt := LinePresets.load_default(ed.team_id, ed.info, ed.original)
			ed.note = "Your saved lines are in use." if dlt.size() >= 0x28 else "You have not saved lines for this team yet."
			if dlt.size() >= 0x28:
				ed.lt = dlt.duplicate()
				ed.lt.resize(0x30)
		2:
			ed.note = "Saved as the team's lines." if LinePresets.save_default(ed.team_id, ed.lt, ed.info) else "The lines could not be saved."
	ed.reconcile_working()
	ed.cancel_options()

func edit_page(ed: InGameEdit) -> Dictionary:
	var attr := ed.attr_label().capitalize()
	var p := {"photo": PhotoBg.GEM_EDIT, "title": "%s: %s" % [ed.team_title(), attr]}
	if ed.mode == "sub":
		p["rows"] = ed.candidates(ed.sub_slot).map(func(r): return MenuSheet.row(ed.cand_text(ed.sub_slot, int(r))))
		p["sel"] = ed.sub_cursor
		p["help"] = ["Replace", ed.entry_text(ed.sub_slot)]
		p["hints"] = [["move", "Move"], ["confirm", "Put him in"], ["change", "Other rating"], ["escape", "Cancel"]]
		return p
	p["paint"] = _paint_columns.bind(ed)
	p["shown"] = [ed.lt.duplicate(), ed.col, ed.row, ed.attr, ed.note]      # what _paint_columns shows
	p["hints"] = [["arrows", "Move"], ["special", "Other rating"], ["escape", "Back"]] if ed.read_only else \
		[["arrows", "Move"], ["confirm", "Replace"], ["special", "Other rating"], ["extra", "Load or save"], ["escape", "Use these lines"]]
	if ed.mode == "options":
		p["ask"] = {"lines": ["Lines"], "answers": ["Original lines", "My saved lines", "Save these lines"], "sel": ed.options}
	return p

## the four columns: a forward line and a pair over a special team each
func _paint_columns(on: MenuSheet, ed: InGameEdit) -> void:
	const W := 432
	const PITCH := 60
	if ed.note != "":
		on._rect(MenuPaint.X - 8, MenuPaint.BAR_Y - 60, on.v.tw(ed.note, MenuPaint.BODY) + 48, 52, MenuPaint.PANEL)
		on._text(ed.note, MenuPaint.X + 16, MenuPaint.BAR_Y - 34 - on.v.th(MenuPaint.BODY) / 2, MenuView.AMBER, MenuPaint.BODY)
	for c in 4:
		var x := 96 + c * W
		on._rect(x - 8, MenuPaint.TOP - 16, W - 12, 13 * PITCH + 24, MenuPaint.PANEL)
		var items := InGameEdit.upper_items(c)
		items.append({"kind": "head", "text": InGameEdit.LOWER_TITLES[c]})
		for slot in InGameEdit.LOWER[c]:
			items.append({"kind": "row", "slot": slot})
		var row := 0
		for i in items.size():
			var y := MenuPaint.TOP - 4 + i * PITCH
			var head: bool = items[i]["kind"] == "head"
			var text: String = items[i]["text"] if head else ed.entry_text(items[i]["slot"])
			var here := not head and c == ed.col and row == ed.row
			if here:
				on._rect(x, y + 2, W - 28, PITCH - 4, MenuView.PAPER)
			on._text(on.v.elide_text(text, W - 48, MenuPaint.SMALL), x + 10, y + (PITCH - on.v.th(MenuPaint.SMALL)) / 2,
				MenuView.AMBER if head else (MenuView.INK if here else (MenuPaint.SOFT if ed.read_only else MenuView.WHITE)), MenuPaint.SMALL)
			if not head:
				on._hit(x, y, W - 28, PITCH, "slot", [c, row])
				row += 1
