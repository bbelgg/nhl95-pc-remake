class_name LeagueHub
extends RefCounted
## The Custom League hub (v2 custom leagues: generated schedule plus hub
## pages): hub routing and rows, league and team settings, the schedules and a
## game's detail, the playoff tree, standings, a team's page, leaders and the
## next match preview. A *_page function makes the page that frontend/MenuSheet.gd
## (`fe.sheet`) paints, the function that shows it loops over sheet.wait().
## LeagueScreens creates one (`leagues.hub`) and keeps the legacy calendar, setup
## and League Manager screens.

# LeagueScreens owns this hub. A strong back-reference would keep both alive.
var _screens: WeakRef
var ls: LeagueScreens:
	get:
		return _screens.get_ref()
var fe: FrontEnd
var sheet: MenuSheet:
	get:
		return fe.sheet

func _init(owner: LeagueScreens) -> void:
	_screens = weakref(owner)
	fe = owner.fe

# ---------------------------------------------------------------------------------------------
# Custom League hub (v2 custom leagues: the generated schedule plus hub pages)
# ---------------------------------------------------------------------------------------------
##
## Saved Games routes v2 custom leagues here instead of the legacy calendar
## (see hub_route). Original leagues and v1 customs keep the legacy flow untouched.

## hub routing predicate (headless-testable): v2 custom leagues (generated
## schedule present) go to the hub; everything else keeps the legacy flow —
## also after closing and reopening, since the sidecar persists
static func hub_route(l: League) -> String:
	if l != null and l.is_custom_league() and l.has_custom_schedule():
		return "hub"
	return "legacy"

## the hub entries, exactly these twelve in this order. Row 1 is the simulate
## control: its label and enabled state follow hub_action (hub_sim_label /
## hub_row_enabled), so Play next match is never offered while CPU-only
## fixtures still stand before the controller's next game. The regular-season
## and play-off schedules are separate pages (never mixed); League leaders reads
## the accumulated regular-season player and goalie statistics. Game detail is
## reached from a played fixture on either schedule page, never from the hub.
static func hub_rows() -> Array:
	return ["Play next match", "Next match preview", "Simulate", "Edit lines", "Team settings",
		"League settings", "Regular season schedule", "Playoff schedule", "Playoff tree",
		"Standings", "League leaders", "Main menu"]

## what each entry is for, beside the list; the two empty ones depend on the season (hub_page)
const ABOUT := ["", "How both teams have played lately, and who is hurt.", "",
	"Who plays on which line. The changes are used in your next games.",
	"The controller and the helpers your team plays with in this league.",
	"The rules and the speed of this league's games.",
	"Your games or every game, with the results. Open a played one to see its goals and statistics.",
	"The playoff games and their results. Open a played one to see its goals and statistics.",
	"Who meets whom, and who has won.",
	"The table of the league. Open a team to see its statistics.",
	"The best players and goalies in every statistic.",
	"Leave the league. It is saved."]

## the top row's label for a hub action: it turns into Advance to playoffs
## when the regular season is complete and the bracket is not yet seeded
static func hub_primary_label(action: String) -> String:
	return "Advance to playoffs" if action == "advance" else "Play next match"

## the simulate row's label for a hub action (the row is inert otherwise)
static func hub_sim_label(action: String) -> String:
	match action:
		"simulate_until":
			return "Simulate until my next game"
		"simulate_rest":
			return "Simulate remaining games"
	return "Simulate"

## which hub rows accept a selection for a hub action: Play Next Match only
## when the team's own fixture is due; the simulate row only when simulation
## is the needed step; the menu rows are always available.
static func hub_row_enabled(action: String) -> Array:
	return [action == "play" or action == "advance",
		true,
		action == "simulate_until" or action == "simulate_rest",
		true, true, true, true, true, true, true, true, true]

## the first selectable hub row (the rows whose `enabled` flag is true), so the
## selection bar never opens on a dimmed entry; 0 when none is selectable
static func hub_first_enabled(enabled: Array) -> int:
	for i in enabled.size():
		if bool(enabled[i]):
			return i
	return 0

## the next selectable hub row in direction `dir` (+1 down / -1 up), wrapping
## around and stepping over the disabled rows; stays put when none is
## selectable. UP/DOWN never park the bar on a dimmed entry (the disabled
## Play Next Match / Simulate gates).
static func hub_next_sel(enabled: Array, sel: int, dir: int) -> int:
	var n := enabled.size()
	if n == 0:
		return sel
	var s := sel
	for _i in n:
		s = (s + dir + n) % n
		if bool(enabled[s]):
			return s
	return sel

## match parameters for a hub fixture, pure and headless-testable: the
## persisted home/away teams and which side the controller's team plays
## (home fixture -> side 0, away fixture -> side 1)
static func hub_match_params(l: League, team: int, idx: int) -> Dictionary:
	var rec := l.game(idx)
	return {"home": rec[2], "away": rec[3], "side": 0 if rec[2] == team else 1}

## schedule page tabs
static func sched_tabs() -> Array:
	return ["My games", "Every game"]

## standings tabs for a config: League always; Conference past one
## conference; Division past one total division
static func standings_tabs(conf: int, div: int) -> Array:
	var out := ["League"]
	if conf > 1:
		out.append("Conference")
	if div > 1:
		out.append("Division")
	return out

## one schedule row, numbered from 1: "N. <away> at <home>", plus
## " <away goals>-<home goals>" once played (display-only rows)
static func fixture_row(n: int, away_name: String, home_name: String, played: bool, ag: int, hg: int) -> String:
	var s := "%d. %s at %s" % [n, away_name, home_name]
	if played:
		s += " %d-%d" % [ag, hg]
	return s

## the standings table columns in order: the original standings columns (Team,
## GP, W, T, L, OTL, GF, GA, PTS) plus the special-teams columns the original
## team_stats_screen exposes (ADV, PPG, PPPCT, TSH, PPGA, SHPCT, PIM). Each
## entry is {key, label, w, team?, pct?}: `key` selects the custom_standings
## field (and the sort), `w` the column width, `team` the left-justified name
## column and `pct` a per-mille rate shown with one decimal (or "-" when the
## chance count is zero, value -1).
static func standings_columns() -> Array:
	return [
		{"key": "team", "label": "TEAM", "w": 4, "team": true},
		{"key": "gp", "label": "GP", "w": 2},
		{"key": "w", "label": "W", "w": 2},
		{"key": "t", "label": "T", "w": 2},
		{"key": "l", "label": "L", "w": 2},
		{"key": "otl", "label": "OTL", "w": 3},
		{"key": "gf", "label": "GF", "w": 2},
		{"key": "ga", "label": "GA", "w": 2},
		{"key": "p", "label": "PTS", "w": 3},
		{"key": "adv", "label": "ADV", "w": 3},
		{"key": "ppg", "label": "PPG", "w": 3},
		{"key": "pp_pct", "label": "PPPCT", "short": "PP%", "w": 5, "pct": true},
		{"key": "tsh", "label": "TSH", "w": 3},
		{"key": "ppga", "label": "PPGA", "short": "PPA", "w": 4},
		{"key": "sh_pct", "label": "SHPCT", "short": "SH%", "w": 5, "pct": true},
		{"key": "pim", "label": "PIM", "w": 3},
	]

## standings header: every column label, right-justified (the team column left)
static func standings_header() -> String:
	var parts: PackedStringArray = []
	for c: Dictionary in standings_columns():
		var lab: String = str(c["label"])
		parts.append(lab.lpad(int(c["w"])) if not bool(c.get("team", false)) else lab.rpad(int(c["w"])))
	return " ".join(parts)

## one standings row from a custom_standings entry. The team code is the 3-letter
## abbreviation (never the full city name). The per-mille rate columns show one
## decimal ("18.2") and "-" when the team has no chance (value -1).
static func standings_row(name: String, st: Dictionary) -> String:
	var parts: PackedStringArray = []
	for c: Dictionary in standings_columns():
		var w := int(c["w"])
		if bool(c.get("team", false)):
			parts.append(name.left(w).rpad(w))
			continue
		var key := str(c["key"])
		var s := ""
		if bool(c.get("pct", false)):
			var v := int(st.get(key, -1))
			s = "-" if v < 0 else "%.1f" % (v / 10.0)
		else:
			s = str(int(st.get(key, 0)))
		parts.append(s.lpad(w))
	return " ".join(parts)

## the header labels of the full-width standings table: the team column then
## every numeric standings column in order
static func standings_table_headers() -> Array:
	var out: Array = ["Team"]
	var cols := standings_columns()
	for i in range(1, cols.size()):
		out.append(str((cols[i] as Dictionary).get("short", (cols[i] as Dictionary)["label"])))
	return out

## the header index of the active standings sort column (for the highlighted
## sort indicator), from the column's `key`
static func standings_sort_header(key: String) -> int:
	var cols := standings_columns()
	for i in cols.size():
		if str((cols[i] as Dictionary)["key"]) == key:
			return i
	return 0

## one table cell: the per-mille rate columns show one decimal ("18.2") or "-"
## when the team had no chance (value -1); every other column the plain integer
static func standings_cell(c: Dictionary, st: Dictionary) -> String:
	if bool(c.get("pct", false)):
		var v := int(st.get(str(c["key"]), -1))
		return "-" if v < 0 else "%.1f" % (v / 10.0)
	return str(int(st.get(str(c["key"]), 0)))

## a standings table row: the team name in the left column then one cell per
## numeric column
static func standings_cells(name: String, st: Dictionary) -> Array:
	var out: Array = [name]
	var cols := standings_columns()
	for i in range(1, cols.size()):
		out.append(standings_cell(cols[i], st))
	return out

## settings page rows (the League Setup left column, same values, including
## the Custom-only qualifier row). `teams` is the league's team count for the
## qualifier value.
static func hub_settings_rows(st: Dictionary, teams: int = 0) -> Array:
	var out: Array = []
	for key in LeagueSetup.setting_keys(true):
		out.append(LeagueSetup.setting_row(str(key), st, teams))
	return out

## the hub: the controller team (the only human team, else picked with its
## password, like the calendar), then the five entries until Main Menu.
## League settings apply to the session on entry and are restored on exit,
## so league matches use the league's own settings (never unrelated globals)
## whether the hub still has to ask for the team password: only when opening
## an existing (saved) league. The creation flow passes created = true, so the
## distinction is explicit in the caller, never inferred from a name.
static func hub_password_required(created: bool) -> bool:
	return not created

func custom_hub(created := false) -> int:
	var l: League = Session.league
	if l == null:
		return 0
	var keep := LeagueScreens.take_settings(l)
	Session.mode = 2
	await _hub_pages(l, created)
	LeagueScreens.save_league_setup(l)
	await ls.saved(l)
	LeagueScreens.give_back(keep)
	Session.mode = 0
	fe.set_hub_title(0)
	return 2

func _hub_pages(l: League, created: bool) -> void:
	var humans := l.humans()
	if humans.is_empty():
		await fe.message_transparent(["This league has no human teams."])
		return
	var team: int = humans[0]
	if humans.size() > 1:
		var t = await ls.team_info_screen(8, "Select a team to play", l.pinfo)
		if t == null:
			return
		team = t
	if hub_password_required(created) and not await ls.password_prompt(l, team):
		return
	Session.league_team = team
	fe.set_hub_title(2)
	if await ls._continue_saved(l, team):
		await _season_over(l, team)
	await fe.leave_screen(100)
	var action := l.hub_action(team)
	var sel := hub_first_enabled(hub_row_enabled(action))
	sheet.begin()
	while true:
		sheet.page(hub_page(l, team, action, sel))
		var a: String = await sheet.wait()
		if sheet.pointed["row"] >= 0:
			sel = sheet.pointed["row"]
		match a:
			"north", "south":
				sel = hub_next_sel(hub_row_enabled(action), sel, -1 if a == "north" else 1)
			"confirm":
				if sel == hub_rows().size() - 1:
					break
				await _hub_open(l, team, sel, action)
				await ls.saved(l)
				action = l.hub_action(team)
				if not hub_row_enabled(action)[sel]:
					sel = hub_first_enabled(hub_row_enabled(action))
				sheet.begin()
			"escape":
				break
	await sheet.fade_out()
	sheet.close()

## the hub's page: the entries with the labels of the current action, beside them what the chosen
## one does. The entries that are not the needed step now are dim and are stepped over.
func hub_page(l: League, team: int, action: String, sel: int) -> Dictionary:
	var names := hub_rows()
	names[0] = hub_primary_label(action)
	names[2] = hub_sim_label(action)
	var enabled := hub_row_enabled(action)
	var rows := []
	for i in names.size():
		rows.append(MenuSheet.row(names[i], "", "go", enabled[i]))
	var about: String = ABOUT[sel]
	if sel == 0:
		about = "The regular season is over. The %d best teams go on." % l.custom_playoff_teams() if action == "advance" \
			else _next_game_line(l, team)
	elif sel == 2:
		about = "The computer plays the games that come before your next one.\n" + _next_game_line(l, team) \
			if action == "simulate_until" else "The computer plays the games that are left. You have none."
	return {"photo": PhotoBg.GEM_HUB, "title": '"%s" league%s' % [l.name, ", season over" if action == "complete" else ""],
		"rows": rows, "sel": sel, "help": [names[sel], about],
		"hints": [["move", "Move"], ["confirm", "Open"], ["escape", "Main menu"]]}

## "Boston Bruins at Calgary Flames", the team's next game
func _next_game_line(l: League, team: int) -> String:
	var idx := preview_fixture(l, team)
	if idx < 0:
		return ""
	var rec := l.game(idx)
	return "%s at %s" % [_lg_team_full_name(l, rec[3]), _lg_team_full_name(l, rec[2])]

## an entry of the hub, until it is left
func _hub_open(l: League, team: int, entry: int, action: String) -> void:
	match entry:
		0:
			if action == "advance":
				await _hub_advance_to_playoffs(l)
			else:
				await _hub_play_next(l, team)
		1:
			await custom_next_match_preview(l, team)
		2:
			await _hub_simulate(l, team, action)
		3:
			await custom_edit_lines(l, team)
		4:
			await custom_team_settings_page(l, team)
		5:
			await custom_settings_page(l)
		6, 7:
			await custom_schedule_page(l, team, entry == 7)
		8:
			await custom_playoff_tree_page(l)
		9:
			await custom_standings_page(l)
		10:
			await custom_league_leaders_page(l)

const ABOUT_SETTING := {
	"Goalie Rebounds": ["Goalie rebounds", "Custom uses the percentages set in the match settings of the front menu. Random picks them for each match; Random ? also keeps them secret."],
	"Playoff Games": ["Games in a playoff series", "At most this many. A team that has won more than half of them goes on."],
	"Teams Advancing to Playoffs": ["Teams in the playoffs", "The best teams of the regular season go on."],
	"Controller": ["Controller", "What you play this team with."],
}

## what a setting is called and what it does
static func _about_setting(label: String) -> Array:
	return ABOUT_SETTING.get(label, LockerRoom.ABOUT.get(label, [label, ""]))

## Play next match: the controller team's earliest unplayed fixture. Earlier
## CPU-only fixtures are simulated on the spot (chronological stats; human
## games are never touched), then the team's game starts directly — like the
## Exhibition game screen, the Scouting Report and Tonight's Lineup screens
## are presentation only and skipped (the legacy calendar keeps its scouting
## path untouched). Stale exhibition line edits are cleared first so only
## the league's saved lines load; the result records once on completion.
func _hub_play_next(l: League, team: int) -> void:
	var playoff := l.custom_complete()
	var idx := l.custom_playoff_next_for(team) if playoff else l.next_fixture_for(team)
	if idx < 0:
		# the hub only offers Play next match when hub_action is "play", so
		# this is defensive; there is no misleading "no games" state
		return
	var how := await ls.saved_choice(l, idx)
	if how == LeagueScreens.CANCEL:
		return
	if how == LeagueScreens.CONTINUE:
		if await ls._continue(l, team):
			await _season_over(l, team)
		return
	# hub_action guarantees no CPU fixture stands before this one; keep the
	# call as a safety net for direct callers
	if playoff:
		l.custom_playoff_sim_before(team, idx)
	else:
		l.sim_cpu_before(idx)
	var par := hub_match_params(l, team, idx)
	Session.home_team = par["home"]
	Session.away_team = par["away"]
	Session.game_number = idx
	# (tied after the overtime: only a regular season game ends so)
	Session.option_flags = Session.option_flags & ~0x200 if playoff else Session.option_flags | 0x200
	# the controller identity and every stance (goalie included) come from
	# the league's per-team settings, with Exhibition-like defaults for a
	# team never configured (team_setting), never from a stale environment.
	var opts := LeagueScreens.prepare_league_match(l, team, par["home"], par["away"])
	Session.line_override.clear()
	Session.scratches.clear()
	var db := RosterSets.league_database(l)
	await fe.leave_screen(100)
	sheet.close()
	var played := await fe.play_game(db, {}, opts)
	sheet.page(hub_page(l, team, l.hub_action(team), 0))
	if await ls.record(l, idx, played, team) and l.season_over:
		await _season_over(l, team)

## the end of the season told over the hub: the finished match left a black screen
func _season_over(l: League, team: int) -> void:
	sheet.page(hub_page(l, team, l.hub_action(team), 1))
	await sheet.ask(season_over_lines(l))

func season_over_lines(l: League) -> Array:
	var champ := l.custom_playoff_champion()
	var out := ["The season is complete."]
	if champ >= 0:
		out.append("Champions: %s" % _lg_team_full_name(l, champ))
	return out

## Advance to playoffs: seed the bracket from the frozen final standings and
## schedule the first round from the configured qualifier count
func _hub_advance_to_playoffs(l: League) -> void:
	await sheet.note(["Starting the playoffs."])
	l.advance_to_playoffs()
	fe.stats.forget_files()
	await sheet.note([])

## Simulate: fast-forward the CPU-only fixtures the hub action allows, in
## schedule order, then return to the hub (never auto-starting the controller's
## match). "simulate_until" stops before the team's next fixture; "simulate_rest"
## runs out the season. Human-vs-human fixtures are never touched. Results and
## statistics persist through the shared simulation path.
func _hub_simulate(l: League, team: int, action: String) -> void:
	await sheet.note(["Simulating games."])
	if action == "simulate_until":
		l.simulate_until(team)
	elif action == "simulate_rest":
		l.simulate_rest(team)
	fe.stats.forget_files()
	await sheet.note([])

## League settings page: the League Setup left column (same settings and
## values). Custom settings edit live: every change persists immediately
## through the league file and the session, so subsequent matches use it.
## League-specific camera/line-auto stay in the league trailer (never in the
## global preferences); the hub session restore still applies on hub exit.
func custom_settings_page(l: League) -> void:
	var tr := l.setup_trailer()
	var st := LeagueSetup.default_state(l.option_flags, tr[0], tr[1], tr[3], tr[4], tr[5], tr[6], l.custom_teams().size(), l.over_glass_shots(), l.goalie_rebounds())
	st["playoff"] = l.custom_playoff_teams()
	var sel := 0
	sheet.begin()
	while true:
		var p := settings_page(l, st, sel)
		sheet.page(p)
		var a: String = await sheet.wait()
		if sheet.pointed["row"] >= 0:
			sel = sheet.pointed["row"]
		match a:
			"north", "south":
				sel = InGameScreens.step_row(p["rows"], sel, -1 if a == "north" else 1)
			"west", "east", "confirm":
				_hub_settings_change(l, st, sel, -1 if a == "west" else 1)
			"escape":
				break
	await sheet.keys_up()

func settings_page(l: League, st: Dictionary, sel: int) -> Dictionary:
	var texts := hub_settings_rows(st, l.custom_teams().size())
	return {"photo": PhotoBg.GEM_HUB, "title": '"%s" league settings' % l.name, "rows": texts.map(func(t): return LeagueScreens.split_row(t, "value")), "sel": sel,
		"pitch": 44, "help": _about_setting(str(texts[sel]).get_slice(": ", 0)), "hints": MenuSheet.VALUES}

## apply one settings change to the league file and the live session
func _hub_settings_change(l: League, st: Dictionary, cur: int, dir: int) -> void:
	var keys := LeagueSetup.setting_keys(true)
	var key := str(keys[clampi(cur, 0, keys.size() - 1)])
	LeagueSetup.cycle_setting(st, key, dir, l.custom_teams().size())
	if key == "playoff":
		l.set_custom_playoff_teams(int(st.get("playoff", 0)))
	var fl := LeagueSetup.flags_for(st)
	League.store_runtime(l, fl, LeagueSetup.line_auto_for(st), LeagueSetup.camera_for(st), LeagueSetup.goalie_envelope_for(st), LeagueSetup.shot_power_for(st), LeagueSetup.speed_for(st), LeagueSetup.pass_speed_for(st), LeagueSetup.over_glass_for(st), LeagueSetup.goalie_rebounds_for(st))
	Session.option_flags = fl
	MatchSettings.line_auto = LeagueSetup.line_auto_for(st)
	MatchSettings.camera = LeagueSetup.camera_for(st)
	MatchSettings.goalie_envelope = LeagueSetup.goalie_envelope_for(st)
	MatchSettings.shot_power = LeagueSetup.shot_power_for(st)
	MatchSettings.speed = LeagueSetup.speed_for(st)
	MatchSettings.pass_speed = LeagueSetup.pass_speed_for(st)
	MatchSettings.over_glass_shots = LeagueSetup.over_glass_for(st)
	MatchSettings.goalie_rebounds = LeagueSetup.goalie_rebounds_for(st)

## Edit Lines for the controller's team: the same newer editor the in-game
## menu opens (the shared _run_edit_lines driver: same rendering, keyboard
## and controller handling, substitution and options), pointed at the
## league's roster instead of a live match. Exiting via Use These Lines
## persists the working table into the league's TEAMS.DB, so it survives hub
## visits and reopening and the next match loads it through the database
## line table. Unrelated teams and global line settings are untouched; the
## hub repaints on return.
func custom_edit_lines(l: League, team: int) -> void:
	var db := RosterSets.league_database(l)
	var info = db.load_team(team)
	if info == null:
		return
	var ed := InGameEdit.new(0)
	var gf := LinePresets.game_files(fe)
	# a persistently injured player is not a substitution candidate in any slot
	var oog := {}
	for r in l.injured_list(team):
		oog[r] = true
	# reconcile the displayed/saved formation first: the hub must show the
	# healthy lineup the next fixture will use, not merely hide the injured
	# players from the candidate list. The same reconciler runs after the
	# Use Original/Default options, and the reconciled table is also the
	# "original" snapshot so those options cannot reintroduce an injured player.
	var lt := l.reconcile_line_table(team, info.line_table)
	ed.load_team(team, info, lt, oog, lt)
	ed.reconcile = func(table: PackedByteArray) -> PackedByteArray:
		return l.reconcile_line_table(team, table)
	await fe.ingame._run_edit_lines(ed, func() -> void:
		League.store_lines(l, team, ed.lt))

## Team Settings rows for one team (pure, headless-testable): the same
## labels and option sets as the Team Settings UI; Player names come from
## the team's actual roster, "-" when the roster is unavailable
static func hub_team_settings_rows(st: Dictionary, profiles: Array, plist: Array) -> Array:
	var ctl := "-"
	if not profiles.is_empty():
		var at := profiles.find(str(st.get("ctl", "")))
		ctl = str(profiles[clampi(at, 0, profiles.size() - 1)])
	var cursor: String = Sim.CURSOR_LABELS[Sim.cursor_display_pos(int(st.get("cursor", 0)))]
	var lock: String = Sim.LOCK_LABELS[clampi(int(st.get("lock", 0)), 0, Sim.LOCK_LABELS.size() - 1)]
	var player := "-"
	if not plist.is_empty():
		var want := int(st.get("lock_player", -1))
		var shown := -1
		for item in plist:
			if int((item as Dictionary).get("roster", -2)) == want:
				shown = want
				break
		if shown < 0:
			shown = int((plist[0] as Dictionary).get("roster", 0))
		for item in plist:
			if int((item as Dictionary).get("roster", -2)) == shown:
				player = str((item as Dictionary).get("name", "-"))
				break
	var goalie := "Manual" if bool(st.get("goalie", false)) \
		or int(st.get("lock", 0)) == Sim.LOCK_GOALIE else "Auto"
	return ["Controller: %s" % ctl, "Cursor: %s" % cursor, "Position Lock: %s" % lock,
		"Player: %s" % player, "Goalie: %s" % goalie,
		"Skaters: %d" % clampi(int(st.get("skaters", 5)), 0, 5),
		"Drop Pass: %s" % ("On" if bool(st.get("drop_pass", false)) else "Off"),
		"Pass Hesitation: %s" % ("On" if bool(st.get("pass_hesitation", false)) else "Off"),
		"Shot Hesitation: %s" % ("On" if bool(st.get("shot_hesitation", false)) else "Off")]

## Team settings page for the controller's team: the front menu's team rows with
## the same values and meanings, persisted per league and team (never as a
## global preference). Play next match applies the team's record (profile,
## stances) and the opponent's own record; unconfigured sides keep engine
## defaults. Player follows the team's actual roster; the Player row edits
## only under a Player lock and Goalie only when unlocked (the Goalie lock
## takes the goalie itself), like the UI.
func custom_team_settings_page(l: League, team: int) -> void:
	var st := League.team_setting(l, team)
	var profiles := []
	for p in ControllerProfiles.load_all():
		profiles.append(str((p as Dictionary).get("name", "")))
	var db := RosterSets.league_database(l)
	var plist := FrontMenu.lock_player_list(db.load_team(team))
	var sel := 0
	sheet.begin()
	while true:
		var p := team_settings_page(l, team, st, profiles, plist, sel)
		sheet.page(p)
		var a: String = await sheet.wait()
		if sheet.pointed["row"] >= 0:
			sel = sheet.pointed["row"]
		match a:
			"north", "south":
				sel = InGameScreens.step_row(p["rows"], sel, -1 if a == "north" else 1)
			"west", "east", "confirm":
				_hub_team_settings_change(l, team, st, profiles, plist, sel, -1 if a == "west" else 1)
			"escape":
				break
	await sheet.keys_up()

func team_settings_page(l: League, team: int, st: Dictionary, profiles: Array, plist: Array, sel: int) -> Dictionary:
	var texts := hub_team_settings_rows(st, profiles, plist)
	var rows := texts.map(func(t): return LeagueScreens.split_row(t, "value"))
	var lock := int(st.get("lock", 0))
	rows[3]["enabled"] = lock == Sim.LOCK_PLAYER and not plist.is_empty()
	rows[4]["enabled"] = lock == Sim.LOCK_FREE
	return {"photo": PhotoBg.GEM_HUB, "title": "%s team settings" % _lg_team_full_name(l, team), "rows": rows, "sel": sel,
		"help": _about_setting(str(texts[sel]).get_slice(": ", 0)), "hints": MenuSheet.VALUES}

## cycle one team-settings row (gated like the Team Settings UI) and persist
func _hub_team_settings_change(l: League, team: int, st: Dictionary, profiles: Array, plist: Array, cur: int, dir: int) -> void:
	var step := 1 if dir >= 0 else -1
	match cur:
		0:
			if profiles.is_empty():
				return
			var at := profiles.find(str(st.get("ctl", "")))
			if at < 0:
				at = 0 if dir >= 0 else profiles.size() - 1
			else:
				at = (at + step + profiles.size()) % profiles.size()
			st["ctl"] = str(profiles[at])
		1:
			var pos := (Sim.cursor_display_pos(int(st.get("cursor", 0))) + step + Sim.CURSOR_LABELS.size()) % Sim.CURSOR_LABELS.size()
			st["cursor"] = Sim.cursor_value_at(pos)
		2:
			st["lock"] = (int(st.get("lock", 0)) + step + Sim.LOCK_LABELS.size()) % Sim.LOCK_LABELS.size()
		3:
			if int(st.get("lock", 0)) != Sim.LOCK_PLAYER or plist.is_empty():
				return
			var ids := []
			for item in plist:
				ids.append(int((item as Dictionary).get("roster", -2)))
			var at := ids.find(int(st.get("lock_player", -1)))
			if at < 0:
				at = 0 if dir >= 0 else ids.size() - 1
			else:
				at = (at + step + ids.size()) % ids.size()
			st["lock_player"] = ids[at]
		4:
			if int(st.get("lock", 0)) != Sim.LOCK_FREE:
				return
			st["goalie"] = not bool(st.get("goalie", false))
		5:
			st["skaters"] = clampi(int(st.get("skaters", 5)) + step, 0, 5)
		6:
			st["drop_pass"] = not bool(st.get("drop_pass", false))
		7:
			st["pass_hesitation"] = not bool(st.get("pass_hesitation", false))
		8:
			st["shot_hesitation"] = not bool(st.get("shot_hesitation", false))
	League.store_team_setting(l, team, st)

## Schedule page: My games (the controller team's fixtures in schedule
## order) and Every game tabs. Numbered rows show recorded scores
## once played; a played one opens its detail, no row launches a game. `playoffs`
## switches to the separate play-off schedule (the seeded series' games in the
## SCHEDULE play-off region) instead of the regular season.
func custom_schedule_page(l: League, team: int, playoffs := false) -> void:
	var tab := 0
	var sel := 0
	var games := []
	sheet.begin()
	while true:
		if games.is_empty():
			games = _sched_page_rows(l, team, tab, playoffs)
			sel = next_open_row(games)
		sheet.page(schedule_page(games, tab, sel, playoffs))
		var a: String = await sheet.wait()
		if sheet.pointed["row"] >= 0:
			sel = sheet.pointed["row"]
		if sheet.pointed["tab"] >= 0 and sheet.pointed["tab"] != tab:
			tab = sheet.pointed["tab"]
			games = []
		match a:
			"north", "south", "west", "east":
				sel = clampi(sel + int({"north": -1, "south": 1, "west": -10, "east": 10}[a]), 0, games.size() - 1)
			"prev", "next", "extra":
				tab = 1 - tab
				games = []
			"confirm":
				if games[sel]["played"]:
					await _game_detail(l, int(games[sel]["index"]))
					sheet.begin()
			"escape":
				break
	await sheet.keys_up()

func schedule_page(games: Array, tab: int, sel: int, playoffs: bool) -> Dictionary:
	var hints := [["move", "Move"], ["change", "10 games"], ["page", "Whose games"], ["escape", "Back"]]
	if games[sel]["played"]:
		hints.insert(2, ["confirm", "See the game"])
	return {"photo": PhotoBg.GEM_HUB, "title": "Playoff schedule" if playoffs else "Regular season schedule",
		"tabs": sched_tabs(), "tab": tab, "w": 1300, "sel": sel, "hints": hints,
		"rows": games.map(func(g: Dictionary): return MenuSheet.row(g["teams"], g["score"]))}

## the first game that has not been played, where a schedule opens; the first of all when none is left
static func next_open_row(games: Array) -> int:
	for i in games.size():
		if not games[i]["played"]:
			return i
	return 0

## the unified game-detail screen of one fixture: the matchup and final score,
## the per-period scores, the mixed chronological event log (goals, penalties
## and injuries) and confirm opening the scoring summary, penalty summary,
## game statistics and player statistics of the same game. A simulated
## fixture has no event summary and says so instead of inventing one.
func _game_detail(l: League, index: int) -> void:
	sheet.open(PhotoBg.GEM_HUB)            # (its font measures the lines)
	var data := l.custom_game_summary(index)
	var p := game_page(l, index, data)
	while await sheet.read(p) == "confirm":
		p["scroll"] = sheet._page["scroll"]
		await _detail_links(l, index, data, p)

func game_page(l: League, index: int, data: PackedByteArray) -> Dictionary:
	const W := 1000
	var lines := []
	for r: String in _game_detail_rows(l, index, data):
		for s in sheet.lines_of([r], W - 48):
			lines.append([s, MenuView.AMBER if r == "Game log" else MenuView.WHITE])
	return {"photo": PhotoBg.GEM_HUB, "title": "Game detail", "text": lines, "w": W,
		"help": ["Statistics", "Goals, penalties, and the statistics of both teams and their players."],
		"hints": [["move", "Scroll"], ["confirm", "Statistics"], ["escape", "Back"]]}

## the four statistics pages of a stored fixture, a short list beside the log
func _detail_links(l: League, index: int, data: PackedByteArray, under: Dictionary) -> void:
	var links := ["Scoring summary", "Penalty summary", "Game statistics", "Player statistics"]
	var sel := 0
	while true:
		sheet.page(under)
		sel = await sheet.choose_beside("Statistics", links.map(func(s): return MenuSheet.row(s)), sel)
		if sel < 0:
			return
		if sel == 2:
			await _fixture_game_statistics(l, index)
		elif sel == 3:
			await _fixture_player_statistics(l, index)
		elif data.is_empty():
			await sheet.ask(["The goals and penalties of this game were not kept.",
				"A simulated game has only its score and statistics."])
		else:
			await BoxScore.new(fe).stored_summary(data, sel + 1)

## the game-detail page rows: the matchup, the final and per-period scores and
## the mixed chronological log built from the recorded summary (empty for a
## simulated fixture, which says so)
func _game_detail_rows(l: League, index: int, data: PackedByteArray) -> Array:
	var rec := l.game(index)
	var home := int(rec[2])
	var away := int(rec[3])
	var rows: Array = ["%s at %s" % [_lg_team_name(l, away), _lg_team_name(l, home)]]
	rows.append("Final:  %s %d  -  %d %s" % [_lg_team_name(l, away), int(rec[5]),
		int(rec[4]), _lg_team_name(l, home)])
	if data.is_empty():
		rows.append("")
		rows.append("No stored summary is available for this fixture.")
		rows.append("(It was played before per-game detail was kept, or the summary file is missing.)")
		return rows
	var fp := GameLog.finished_periods(data)
	for r: Dictionary in fp:
		rows.append("Period %d:  %s %d  -  %d %s" % [int(r["period"]), _lg_team_name(l, away),
			int(r["away_goals"]), int(r["home_goals"]), _lg_team_name(l, home)])
	rows.append("")
	rows.append("Game log")
	var events := GameLog.events(data)
	if events.is_empty():
		rows.append("No goals or penalties were recorded.")
	for ev: Dictionary in events:
		rows.append(_detail_event_line(l, index, ev))
	return rows

## one log line: "P2 05:00  BOS  Neely (PP)  (Bourque, Oates)" or
## "P1 10:00  NYI  Smith  2 min : Roughing". The summary's side (0 = home,
## 1 = away) is resolved against the fixture so the abbreviation and the player
## always belong to a team that actually played this game.
func _detail_event_line(l: League, index: int, ev: Dictionary) -> String:
	var tm := "%02d:%02d" % [int(ev["mm"]), int(ev["ss"])]
	var team := _fixture_team(l, index, int(ev["side"]))
	var head := "P%d %s  %s  %s" % [int(ev["period"]), tm, _lg_team_abbrev(l, team),
		_lg_player_name(l, team, int(ev["roster"]))]
	match int(ev["kind"]):
		GameLog.KIND_GOAL:
			var flags := ""
			if int(ev["flags"]) & GameLog.FLAG_SH:
				flags = " (SH)"
			elif int(ev["flags"]) & GameLog.FLAG_PP:
				flags = " (PP)"
			elif int(ev["flags"]) & GameLog.FLAG_EN:
				flags = " (EN)"
			var s := head + "  Goal" + flags
			var assists: Array = []
			if int(ev["a1"]) != 0xff:
				assists.append(_lg_player_name(l, team, int(ev["a1"])))
			if int(ev["a2"]) != 0xff:
				assists.append(_lg_player_name(l, team, int(ev["a2"])))
			if not assists.is_empty():
				s += "  (" + ", ".join(assists) + ")"
			return s
		GameLog.KIND_PENALTY:
			var pname := ""
			if int(ev["infract"]) < 0x20:
				pname = Exe.str_ptr(BoxScore.PENALTY_NAMES + int(ev["infract"]) * 4)
			return "%s  %d min : %s" % [head, int(ev["minutes"]), pname]
		GameLog.KIND_INJURY:
			# the in-game announcement keeps the severity actually shown on the
			# ice; a post-game multi-game injury is a separate assessment, never
			# a rewrite of that announcement. injury_for_event also finds a
			# record after it has resolved, so the log stays accurate.
			var s := head + ("  Injury - gone for the game" if bool(ev.get("for_game", false))
				else "  Injury - gone for 1 period")
			# the fixture's stamped key is authoritative (the slot may have a
			# different occupant now after a trade); the current roster is the
			# fallback for a legacy fixture
			var k := -1
			var fst := l.custom_fixture_stats(index)
			if not fst.is_empty():
				var fill: Dictionary = fst["home"] if (int(ev["side"]) & 1) == 0 else fst["away"]
				for e: Dictionary in fill.get("skaters", []):
					if int(e["slot"]) == int(ev["roster"]):
						k = int(e.get("key", -1))
						break
			if k < 0:
				k = l.key_of(team, int(ev["roster"]))
			var rec := l.injury_for_event(index, k)
			if not rec.is_empty():
				var reason := str(rec.get("reason", ""))
				var est := _injury_estimate(l, rec)
				if reason != "":
					s += "  Post-game assessment: suffered a %s and is %s." % [reason, est]
				else:
					s += "  Post-game assessment: %s." % est
			return s
	return head

## the fixture's Game statistics page: the two participating teams' own
## snapshot values. A row no contributing snapshot carried (a simulated
## fixture's unmodelled rows) reads "-", never a fake zero.
func _fixture_game_statistics(l: League, index: int) -> void:
	var rec := l.game(index)
	var vh: Array = BoxScore.team_values(l.custom_fixture_team(index, 0))
	var va: Array = BoxScore.team_values(l.custom_fixture_team(index, 1))
	var st := l.custom_fixture_stats(index)
	if not st.is_empty():
		var kf: Dictionary = _known_dict(League._snapshot_known(st["home"]))
		var ka: Dictionary = _known_dict(League._snapshot_known(st["away"]))
		for i in 12:
			if not _row_known(kf, i):
				vh[i] = "-"
			if not _row_known(ka, i):
				va[i] = "-"
	await sheet.read(statistics_page([vh, va], [_lg_team_name(l, rec[2]), _lg_team_name(l, rec[3])]))

## the game statistics of two sides, with what a "-" means under them
static func statistics_page(vals: Array, names: Array) -> Dictionary:
	var p := BoxScore.statistics_page(vals, names)
	p["photo"] = PhotoBg.GEM_HUB
	if vals[0].has("-") or vals[1].has("-"):
		p["table"]["cells"].append(["-  is not known: simulated games do not have it."])
	return p

## the fixture's Player Statistics page, the real in-game Player Stats screen
## (goalie view leftmost), fed from the fixture's own per-skater and per-goalie
## lines so the participating players and their final match statistics show
func _fixture_player_statistics(l: League, index: int) -> void:
	var teams := [l.custom_fixture_team(index, 0), l.custom_fixture_team(index, 1)]
	var ps := [_streak_map(l, int(l.game(index)[2])), _streak_map(l, int(l.game(index)[3]))]
	var gp := [_fixture_gp_map(l, index, 0), _fixture_gp_map(l, index, 1)]
	await fe.ingame.pause_player_stats_teams(teams, 0, ps, gp)

## roster slot -> the player's current league point streak (the same persistent
## counter as League Leaders and the Next Match Preview), keyed by stable
## identity so a trade keeps the streak with the player
func _streak_map(l: League, team: int) -> Dictionary:
	var out := {}
	for r in 25:
		var k := l.key_of(team, r)
		if k >= 0:
			out[r] = l.player_streak(k)
	return out

## roster slot -> cumulative league games played, by stable identity (a traded
## player keeps the games he played for his previous club, exactly like his
## season record). Unplayed fixtures never contribute.
func _gp_map(l: League, team: int) -> Dictionary:
	var by_key := l.gp_by_key()
	var out := {}
	for r in 25:
		var k := l.key_of(team, r)
		if k >= 0:
			out[r] = int(by_key.get(k, 0))
	return out

## one side of a stored fixture's roster slot -> 1 when the skater was dressed
## in that game, 0 otherwise. A snapshot stored before the appearance flag was
## added has no `gp` and counts as an appearance (documented legacy fallback).
func _fixture_gp_map(l: League, index: int, side: int) -> Dictionary:
	var st := l.custom_fixture_stats(index)
	if st.is_empty():
		return {}
	var fill: Dictionary = st["home"] if side == 0 else st["away"]
	var out := {}
	for e: Dictionary in fill.get("skaters", []):
		out[int(e["slot"])] = 1 if bool(e.get("gp", true)) else 0
	return out

## a membership dictionary of a snapshot's known keys
static func _known_dict(keys: Array) -> Dictionary:
	var d: Dictionary = {}
	for k in keys:
		d[k] = true
	return d

## the league team id of one side of a fixture (0 = home rec[2], 1 = away rec[3]).
## The stored summary's side is relative to the fixture, never an absolute team.
func _fixture_team(l: League, index: int, side: int) -> int:
	var rec := l.game(index)
	return int(rec[2 + (side & 1)])

func _lg_team_abbrev(l: League, t: int) -> String:
	return Database.cstring(l.file("TEAMS"), t * League.TEAM, 5)

func _lg_team_name(l: League, t: int) -> String:
	return Database.cstring(l.file("TEAMS"), t * League.TEAM + 0x1a, 13)

func _lg_player_name(l: League, t: int, r: int) -> String:
	var k := l.key_of(t, r)
	if k < 0:
		return "?"
	return Database.cstring(l.file("KEY"), k + 0x13, 16)

## schedule rows for one tab in schedule order (played games carry scores).
## `playoffs` reads the play-off region (SCHEDULE index >= season_games()) so the
## two schedules are never mixed; the regular season reads the Custom fixtures.
func _sched_page_rows(l: League, team: int, tab: int, playoffs := false) -> Array:
	var out: Array = []
	var n := 0
	var first := l.season_games() if playoffs else 0
	var last := l.all_games() if playoffs else l.custom_game_count()
	for i in range(first, last):
		var r := l.game(i)
		if r[0] == 0xff or r[2] == 0xff or r[3] == 0xff:
			continue
		if tab == 0 and r[2] != team and r[3] != team:
			continue
		n += 1
		var done := League.played(r)
		var teams := fixture_row(n, LeagueScreens.team_full_name(r[3]), LeagueScreens.team_full_name(r[2]), false, 0, 0)
		var score := "%d-%d" % [r[5], r[4]] if done else ""
		out.append({"text": ("%s %s" % [teams, score]).strip_edges(), "teams": teams, "score": score, "index": i, "played": done,
			"summary": done and not l.custom_game_summary(i).is_empty()})
	if out.is_empty():
		var none := "No games have been scheduled yet."
		if playoffs:
			none = "You have no playoff games." if l.playoffs_started() else "No playoff games have been scheduled yet."
		out.append({"text": none, "teams": none, "score": "", "index": -1, "played": false, "summary": false})
	return out

## Playoff tree page: the seeded bracket round by round from the current
## standings and results. Each side carries its seed, the team and its series
## wins; the winner of a decided series stands out and goes on to the right.
func custom_playoff_tree_page(l: League) -> void:
	await sheet.read(playoff_tree_page(l))

func playoff_tree_page(l: League) -> Dictionary:
	var p := {"photo": PhotoBg.GEM_HUB, "title": "Playoff tree"}
	var b := playoff_bracket(l)
	if b.is_empty():
		p["text"] = ["The playoffs have not started.",
			"The %d best teams of the regular season play in them." % l.custom_playoff_teams()]
		p["w"] = 1000
		return p
	p["title"] = "Playoff tree, best of %d" % l.custom_series_length()
	p["shown"] = b                         # what _paint_bracket shows
	p["paint"] = _paint_bracket.bind(b)
	return p

## the bracket: {"rounds": [{"name", "series": [[side, side]]}], "champion"}, a side as {"name", "seed",
## "wins", "won"}, its name "Bye" when the other goes on without a game and "" while it is open.
## Empty before the playoffs start.
func playoff_bracket(l: League) -> Dictionary:
	if not l.playoffs_started():
		return {}
	var b := League.next_pow2(maxi(l.custom_playoff_teams(), 2))
	var n := l.custom_series_length()
	var quals := l.custom_qualifiers()
	var po := l._playoffs()
	var count := League.log2_int(b)
	var rounds := []
	for r in count:
		var span := League.round_span(b, r)
		var series := []
		for s in range(int(span[0]), int(span[0]) + int(span[1])):
			var wins: Array = League.custom_series_wins(po, s)
			var win := League.custom_series_winner(po, s, n)
			var sides := []
			for i in 2:
				var t: int = po[s * 42 + 2 + i]
				var there := t < League.MAX_TEAMS
				sides.append({"name": _lg_team_full_name(l, t) if there else ("Bye" if r == 0 else ""),
					"seed": str(quals.find(t) + 1) if quals.has(t) else "", "wins": str(wins[i]) if there else "",
					"won": there and win == t})
			series.append(sides)
		rounds.append({"name": _pt_round_name(count, r), "series": series})
	var champ := l.custom_playoff_champion()
	return {"rounds": rounds, "champion": _lg_team_full_name(l, champ) if champ >= 0 else ""}

## a column a round, each series between the two it comes from
func _paint_bracket(on: MenuSheet, b: Dictionary) -> void:
	const PITCH := 440
	const W := 400
	const H := 84
	const TOP := MenuPaint.TOP + 40
	const ROOM := MenuPaint.BAR_Y - 20 - TOP
	var rounds: Array = b["rounds"]
	for r in rounds.size():
		var x := MenuPaint.X - 8 + r * PITCH
		var series: Array = rounds[r]["series"]
		var step := ROOM / series.size()
		on._rect(x, MenuPaint.TOP - 16, W, 46, MenuPaint.PANEL)
		on._text(rounds[r]["name"], x + 16, MenuPaint.TOP + 7 - on.v.th(MenuPaint.BODY) / 2, MenuView.AMBER, MenuPaint.BODY)
		for k in series.size():
			var y := TOP + step * k + step / 2
			on._rect(x, y - H / 2, W, H, MenuPaint.PANEL)
			for i in 2:
				_paint_side(on, series[k][i], x, y - H / 2 + i * H / 2, W, H / 2)
			if r + 1 < rounds.size():
				on._rect(x + W, y - 1, 20, 2, MenuPaint.SOFT)
				if k % 2 == 0:
					on._rect(x + W + 19, y - 1, 2, step + 2, MenuPaint.SOFT)
					on._rect(x + W + 20, y + step / 2 - 1, PITCH - W - 20, 2, MenuPaint.SOFT)
			else:
				on._rect(x, y + H / 2 + 24, W, 96, MenuPaint.PANEL)
				on._text("Champions", x + 16, y + H / 2 + 32, MenuView.AMBER, MenuPaint.BODY)
				on._text(on.v.elide_text(b["champion"] if b["champion"] != "" else "To be decided", W - 32, MenuPaint.BODY),
					x + 16, y + H / 2 + 74, MenuView.WHITE, MenuPaint.BODY)

## a team of a series: its seed, its name and the games it has won; the winner dark on white
func _paint_side(on: MenuSheet, side: Dictionary, x: int, y: int, w: int, h: int) -> void:
	if side["won"]:
		on._rect(x + 2, y + 2, w - 4, h - 4, MenuView.PAPER)
	var c := MenuView.INK if side["won"] else MenuPaint.SOFT
	var ty := y + (h - on.v.th(MenuPaint.SMALL)) / 2
	on._text(side["seed"], x + 42 - on.v.tw(side["seed"], MenuPaint.SMALL), ty, c, MenuPaint.SMALL)
	on._text(on.v.elide_text(side["name"], w - 110, MenuPaint.SMALL), x + 58, ty, c, MenuPaint.SMALL)
	on._text(side["wins"], x + w - 16 - on.v.tw(side["wins"], MenuPaint.SMALL), ty, c, MenuPaint.SMALL)

func _pt_round_name(rounds: int, r: int) -> String:
	var left := rounds - r
	if left == 1:
		return "Final"
	if left == 2:
		return "Semifinals"
	if left == 3:
		return "Quarterfinals"
	return "Round %d" % (r + 1)

## Standings page: League always; Conference past one conference; Division
## past one total division. The page keys change the tab, the player's B key the
## conference or division, left and right (or a click on a header) the column
## the table is sorted by, best first, and confirm opens the team.
func custom_standings_page(l: League) -> void:
	var cfg := l.custom_sched()
	var tabs := standings_tabs(int(cfg["conf"]), int(cfg["div"]))
	var tab := 0
	var group := 0
	var col := standings_default_sort_col()
	var sel := 0
	var teams := []
	sheet.begin()
	while true:
		if teams.is_empty():
			teams = _standings_page_cells(l, tab, group, standings_sort_key(col))
			sel = 0
		sheet.page(standings_page(tabs, tab, group, col, teams, sel))
		var a: String = await sheet.wait()
		if sheet.pointed["row"] >= 0:
			sel = sheet.pointed["row"]
		if sheet.pointed["tab"] >= 0:
			tab = sheet.pointed["tab"]
			group = 0
			teams = []
		if sheet.pointed["column"] > 0:
			col = sheet.pointed["column"] - 1
			teams = []
		match a:
			"north", "south":
				sel = clampi(sel + (-1 if a == "north" else 1), 0, maxi(0, teams.size() - 1))
			"west", "east":
				col = standings_step_sort_col(col, -1 if a == "west" else 1)
				teams = []
			"prev", "next", "extra":
				tab = posmod(tab + (-1 if a == "prev" else 1), tabs.size())
				group = 0
				teams = []
			"special":
				group = _standings_group_step(l, tab, group, 1)
				teams = []
			"confirm":
				if sel < teams.size():
					await custom_team_page(l, int(teams[sel]["team"]))
					sheet.begin()
			"escape":
				break
	await sheet.keys_up()

func standings_page(tabs: Array, tab: int, group: int, col: int, teams: Array, sel: int) -> Dictionary:
	var title := "Standings"
	var hints := [["move", "Move"], ["change", "Sort by"], ["confirm", "Open the team"]]
	if tabs.size() > 1:
		hints.append(["page", "Table"])
	if tab > 0:
		title = "Standings: %s %d" % [str(tabs[tab]).to_lower(), group + 1]
		hints.append(["special", "Next %s" % str(tabs[tab]).to_lower()])
	hints.append(["escape", "Back"])
	return {"photo": PhotoBg.GEM_HUB, "title": title, "tabs": tabs if tabs.size() > 1 else [], "tab": tab, "sel": sel,
		"table": {"headers": standings_table_headers(), "cells": teams.map(func(t: Dictionary): return t["cells"]),
			"active": standings_sort_header(standings_sort_key(col))}, "hints": hints}

## the column index the standings page starts on: points (PTS), so the default
## sort is points descending. Counted over the sortable numeric columns, like
## standings_step_sort_col / standings_sort_key.
static func standings_default_sort_col() -> int:
	var cols := standings_columns()
	for i in range(1, cols.size()):
		if str((cols[i] as Dictionary)["key"]) == "p":
			return i - 1
	return 0

## step the standings page's active column (left -1 / right +1), wrapping over
## the sortable columns in the table's visual order. The team column is not
## sortable and is never selected: the active index counts over the numeric
## columns only (visual column index minus the leading team column).
static func standings_step_sort_col(active: int, dir: int) -> int:
	var count := standings_columns().size() - 1
	return (active + dir + count) % count

## the sort key of the active column index (the column's own `key`)
static func standings_sort_key(active: int) -> String:
	return str((standings_columns()[active + 1] as Dictionary)["key"])

## cycle the conference/division group of a standings tab (League has none)
func _standings_group_step(l: League, tab: int, group: int, dir: int) -> int:
	var cfg := l.custom_sched()
	var tabs := standings_tabs(int(cfg["conf"]), int(cfg["div"]))
	if tab < 0 or tab >= tabs.size():
		return 0
	if tabs[tab] == "Conference":
		return (group + (1 if dir >= 0 else -1) + int(cfg["conf"])) % int(cfg["conf"])
	if tabs[tab] == "Division":
		var total: int = int(cfg["div"])
		return (group + (1 if dir >= 0 else -1) + total) % total
	return 0

## standings table cells: the filtered teams of the tab/group, sorted by the
## active column (points descending by default), each row {team, cells} carrying
## the full team name and one cell per numeric column
func _standings_page_cells(l: League, tab: int, group: int, sort_key := "p",
		desc := true) -> Array:
	var out: Array = []
	var cfg := l.custom_sched()
	var tabs := standings_tabs(int(cfg["conf"]), int(cfg["div"]))
	var want := ""
	if tab >= 0 and tab < tabs.size():
		want = tabs[tab]
	var assign := l.custom_assign()
	var list: Array = []
	for e in l.custom_standings():
		var t: int = (e as Dictionary)["team"]
		if want == "Conference" and int((assign.get(t, {"conf": 0}) as Dictionary)["conf"]) != group:
			continue
		if want == "Division" and int((assign.get(t, {"div": 1}) as Dictionary)["div"]) != group + 1:
			continue
		list.append(e)
	var cmp := func(a: Dictionary, b: Dictionary) -> bool:
		return _standings_before(a, b, sort_key, desc)
	list.sort_custom(cmp)
	for e: Dictionary in list:
		out.append({"cells": standings_cells(_lg_team_full_name(l, int(e["team"])), e),
			"team": int(e["team"])})
	return out

## the standings sort: by the active column (descending or ascending), ties by
## points descending, then the team id — a deterministic order that never
## depends on the display name. A -1 rate value (no chance recorded) always
## sorts last in descending order.
static func _standings_before(a: Dictionary, b: Dictionary, key: String, desc: bool) -> bool:
	var av := int(a.get(key, 0))
	var bv := int(b.get(key, 0))
	if av != bv:
		if not desc:
			return av < bv
		if av < 0:
			return false
		if bv < 0:
			return true
		return av > bv
	if int(a["p"]) != int(b["p"]):
		return int(a["p"]) > int(b["p"])
	return int(a["team"]) < int(b["team"])

## the 3-letter team abbreviation from the league's TEAMS record (+0), never
## the city/name (keeps the wide standings row inside 640 px)
func _lg_team_code(l: League, t: int) -> String:
	var code := Database.cstring(l.file("TEAMS"), t * League.TEAM, 5).strip_edges()
	return code if code != "" else LeagueScreens.team_name(t).left(4)

## the league team's full "City Nickname" (from the league's own TEAMS record, so
## a custom league's renamed teams are shown, never the installation's). The
## record's +5 field already holds the whole name ("Boston Bruins"); its +0x1a
## field is only the short location ("Boston"), so the two are never combined —
## that appended the location to a name that already carried it. Falls back to
## the 3-letter code when the full-name field is blank.
func _lg_team_full_name(l: League, t: int) -> String:
	var rec := l.file("TEAMS")
	var full := Database.cstring(rec, t * League.TEAM + 5, 21).strip_edges()
	return full if full != "" else _lg_team_code(l, t)

## Top Scorers rows: "N. First Last G+A" for the regular-season point leaders
## (at least one point, capped at 50, ties broken deterministically)
static func top_scorer_rows(l: League, limit := 50) -> Array:
	var out: Array = []
	var all := l.custom_top_scorers(limit)
	for i in all.size():
		var e: Dictionary = all[i]
		out.append("%d. %s %d+%d" % [i + 1, str(e["name"]), int(e["g"]), int(e["a"])])
	if out.is_empty():
		out.append("No points have been scored yet.")
	return out

## Penalty Leaders rows: "N. First Last M minutes" for the regular-season PIM
## leaders (at least one minute, real accumulated minutes, capped at 50)
static func penalty_leader_rows(l: League, limit := 50) -> Array:
	var out: Array = []
	var all := l.custom_penalty_leaders(limit)
	for i in all.size():
		var e: Dictionary = all[i]
		out.append("%d. %s %d minutes" % [i + 1, str(e["name"]), int(e["pim"])])
	if out.is_empty():
		out.append("No penalties have been recorded yet.")
	return out

## The League Leaders table: every team's players and goalies, reusing the
## in-game Player Stats table layout. The nine goalie table columns
## (LEADER_GOALIE_FIELDS) occupy the leftmost views, then the skater categories
## in the in-game Player Stats sort order (LEADER_FIELDS). Plus/minus appears
## twice: "+/- (+)" ranks the best totals first and "+/- (-)" the worst first
## (LEADER_SKATER_VIEWS); every other category keeps its single, in-game sort.
## A single flat view index ranges 0..8 over the goalie columns then 9..17 over
## the nine skater categories (the seven in-game columns, the two plus/minus
## directions and the PS point-streak column), so the goalie table is the
## leftmost view exactly like the in-game goalie view and LEFT/RIGHT step
## through every category (including each goalie column).
const LEADER_FIELDS := ["gp", "g", "a", "p", "sog", "pim", "pm", "pct"]
const LEADER_GOALIE_FIELDS := ["gp", "min", "gaa", "w", "l", "t", "ga", "sa", "pct"]
## the skater views after the goalie table: `field` is the Player Stats column it
## ranks on, `col` its numeric-table column index (0 = GP, then the in-game
## columns, then the point streak), `desc` the sort direction and an optional
## `label` overriding the column name
const LEADER_SKATER_VIEWS := [
	{"field": "gp", "col": 0, "desc": true, "label": "GP"},
	{"field": "g", "col": 1, "desc": true},
	{"field": "a", "col": 2, "desc": true},
	{"field": "p", "col": 3, "desc": true},
	{"field": "sog", "col": 4, "desc": true},
	{"field": "pim", "col": 5, "desc": true},
	{"field": "pm", "col": 6, "desc": true, "label": "+/- (+)"},
	{"field": "pm", "col": 6, "desc": false, "label": "+/- (-)"},
	{"field": "pct", "col": 7, "desc": true},
	# PS is a normal column and a normal view (numeric column 8)
	{"field": "ps", "col": 8, "desc": true, "label": "PS"},
]
const LEADER_VIEW_COUNT := 19   # LEADER_GOALIE_FIELDS + LEADER_SKATER_VIEWS

static func leader_field(col: int) -> String:
	return str(LEADER_FIELDS[clampi(col, 0, LEADER_FIELDS.size() - 1)])

## the leaderboard header text (kept for the season statistics menu wording)
static func leaderboard_header() -> String:
	var labs := InGameStats.SHORT_COLUMNS
	return "%s %s %s %s %s %s %s %s %s %s %s" % ["Player".rpad(20), "Team".lpad(4),
		"GP".lpad(3), labs[0].lpad(3), labs[1].lpad(3), labs[2].lpad(3), labs[3].lpad(4),
		labs[4].lpad(4), labs[5].lpad(4), labs[6].lpad(6), "PS".lpad(3)]

## the default view: the skater points column, matching the in-game Player Stats
static func leader_default_view() -> int:
	for i in LEADER_SKATER_VIEWS.size():
		if str(LEADER_SKATER_VIEWS[i]["field"]) == "p":
			return LEADER_GOALIE_FIELDS.size() + i
	return LEADER_GOALIE_FIELDS.size() + 1

static func leader_is_goalie(view: int) -> bool:
	return view < LEADER_GOALIE_FIELDS.size()

## step the leaderboard view (left -1 / right +1), wrapping across the goalie
## table and the eight skater categories
static func leader_step_view(view: int, dir: int) -> int:
	return (view + dir + LEADER_VIEW_COUNT) % LEADER_VIEW_COUNT

## the skater category of a skater view (view >= LEADER_GOALIE_FIELDS.size()),
## clamped so a goalie view never indexes it by mistake
static func leader_skater(view: int) -> Dictionary:
	return LEADER_SKATER_VIEWS[clampi(view - LEADER_GOALIE_FIELDS.size(), 0,
		LEADER_SKATER_VIEWS.size() - 1)]

## the active category's display label (the goalie column's name, else the
## in-game Player Stats column label or the plus/minus category's own name)
static func leader_view_label(view: int) -> String:
	if leader_is_goalie(view):
		return str(LEADER_GOALIE_FIELDS[view]).to_upper()
	var sk := leader_skater(view)
	# never build the default eagerly: the PS column (8) is outside the
	# seven in-game labels, and GP is not the in-game Goals label
	if sk.has("label"):
		return str(sk["label"])
	return InGameStats.column_label(int(sk["col"]) - 1)

## the League Leaders table headers of the active view: the skater table is the
## in-game Player Stats columns with a team column, the goalie table the nine
## goalie columns with a team column. The plus/minus category names its own
## column ("+/- (+)" / "+/- (-)") instead of the shared "+/-" header.
static func leader_headers(view: int) -> Array:
	if leader_is_goalie(view):
		return ["Goalie", "Team", "GP", "MIN", "GAA", "W", "L", "T", "GA", "SA", "PCT"]
	# Player, Team and the nine numeric columns (GP..PS) are always present;
	# the active category only relabels its own header (the two +/- views)
	var out: Array = ["Player", "Team", "GP", "G", "A", "P", "SOG", "PIM", "+/-", "Pct", "PS"]
	var sk := leader_skater(view)
	if sk.has("label"):
		out[2 + int(sk["col"])] = str(sk["label"])
	return out

## the header index of the active sort column, for the highlighted indicator
static func leader_active(view: int) -> int:
	if leader_is_goalie(view):
		return view + 2
	return 2 + int(leader_skater(view)["col"])

## the League Leaders table cells: {cells} per row, the top 50 of the active
## category across every team (rank, name, team code and the category's columns).
## The plus/minus categories sort independently: "+/- (+)" best first, "+/- (-)"
## worst first, each with its own top 50
func _league_leader_cells(l: League, view: int, limit := 50) -> Array:
	var out: Array = []
	if leader_is_goalie(view):
		var field := str(LEADER_GOALIE_FIELDS[view])
		var goalies := l.custom_goalie_leaders(field, limit)
		for i in goalies.size():
			var e: Dictionary = goalies[i]
			var sa := int(e["sa"])
			out.append({"cells": ["%d. %s" % [i + 1, str(e["name"])],
				_lg_team_code(l, int(e["team"])), str(int(e["gp"])), str(int(e["min"])),
				InGameStats.goals_against_average(int(e["ga"]), int(e["gp"])),
				str(int(e["w"])), str(int(e["l"])), str(int(e["t"])), str(int(e["ga"])),
				str(sa), InGameStats.save_percentage(maxi(0, sa - int(e["ga"])), sa)]})
	else:
		var sk := leader_skater(view)
		var all := l.custom_skater_leaders(str(sk["field"]), limit, not bool(sk["desc"]))
		for i in all.size():
			var e: Dictionary = all[i]
			var g := int(e["g"])
			var sog := int(e["sog"])
			# the full skater table on every view: GP and PS are always shown,
			# whether or not they are the active sort category
			out.append({"cells": ["%d. %s" % [i + 1, str(e["name"])],
				_lg_team_code(l, int(e["team"])), str(int(e["gp"])), str(g),
				str(int(e["a"])), str(int(e["p"])), str(sog), str(int(e["pim"])),
				InGameStats.plus_minus_text(int(e["pm"])),
				InGameStats.shooting_percentage(g, sog),
				str(l.player_streak(int(e["key"])))]})
	if out.is_empty():
		out.append({"cells": ["No players qualify in this category yet."]})
	return out

# ---------------------------------------------------------------------------------------------
# Next Match Preview: the controller team against its next opponent, with the
# last three results, the last-three-game hot/cold players, the active point
# streaks and the persistent injury report for both teams. Read-only: opening
# or leaving the page never mutates the league (the recovery and the streaks
# only move in League's fixture finalisation). All the builders below are pure
# and headless-testable.
# ---------------------------------------------------------------------------------------------

const PREVIEW_GAMES := 3

## the next unplayed fixture of the controller's team (the play-off bracket
## once the regular season is done), -1 none
func preview_fixture(l: League, team: int) -> int:
	if l.custom_complete():
		return l.custom_playoff_next_for(team)
	return l.next_fixture_for(team)

## the fixture indices of a team's last `n` completed regular-season games, in
## schedule order (oldest first)
func _recent_fixture_indices(l: League, team: int, n: int) -> Array:
	var all: Array = []
	for i in l.custom_game_count():
		var r := l.game(i)
		if (r[2] == team or r[3] == team) and League.played(r):
			all.append(i)
	if all.size() > n:
		all = all.slice(all.size() - n)
	return all

## the result verdict from the stored score: a tie when the goals are equal.
## The persisted fixture record carries only the two final goals (the team block
## counts a third "tie" column; there is no overtime/shootout result data), so
## an equal score is a genuine draw, never a loss.
func _result_verdict(gf: int, ga: int) -> String:
	if gf > ga:
		return "win"
	if gf < ga:
		return "loss"
	return "tie"

## one team's recent results as {home, opp, gf, ga, verdict} (its own goals first)
func _recent_results(l: League, team: int, n: int) -> Array:
	var out: Array = []
	for i in _recent_fixture_indices(l, team, n):
		var r := l.game(i)
		var home := int(r[2]) == team
		var opp := int(r[3]) if home else int(r[2])
		var gf := int(r[4]) if home else int(r[5])
		var ga := int(r[5]) if home else int(r[4])
		out.append({"home": home, "opp": opp, "gf": gf, "ga": ga,
			"verdict": _result_verdict(gf, ga)})
	return out

## the last word of a full team name ("Florida Panthers" -> "Panthers")
func _team_nickname(l: League, t: int) -> String:
	var parts := _lg_team_full_name(l, t).split(" ", false)
	return str(parts[parts.size() - 1]) if parts.size() > 0 else _lg_team_code(l, t)

## a small integer as a word (1..twelve), else the digits ("four-game")
func _number_word(n: int) -> String:
	var words := ["", "one", "two", "three", "four", "five", "six",
		"seven", "eight", "nine", "ten", "eleven", "twelve"]
	if n >= 1 and n < words.size():
		return str(words[n])
	return str(n)

## one result as a sentence fragment from `team`'s point of view: home games
## name the visitor by nickname, away games name the opponent's city
func _result_phrase(l: League, team: int, res: Dictionary) -> String:
	var opp := int(res["opp"])
	var score := "%d-%d" % [int(res["gf"]), int(res["ga"])]
	var verdict := str(res["verdict"])
	if bool(res["home"]):
		return "a %s %s at home against the %s" % [score, verdict, _team_nickname(l, opp)]
	return "a %s %s at %s" % [score, verdict, _lg_team_name(l, opp)]

## the team's last `n` completed games as one sentence (fewer when fewer exist,
## a graceful note when none): "The Flames' last three games were a 3-2 win at
## Vancouver, a 1-4 loss at home against the Sabres, and a 4-2 win at home ..."
func _recent_results_sentence(l: League, team: int, n: int) -> String:
	var res := _recent_results(l, team, n)
	var name := _lg_team_full_name(l, team)
	if res.is_empty():
		return "%s have not played a game yet." % name
	var phrases: Array = []
	for r: Dictionary in res:
		phrases.append(_result_phrase(l, team, r))
	var joined := _join_list(phrases)
	if res.size() == 1:
		return "%s's only game so far was %s." % [name, joined]
	return "%s's last %s games were %s." % [name, _number_word(res.size()), joined]

## "a, b, and c" (an Oxford comma list)
func _join_list(items: Array) -> String:
	if items.is_empty():
		return ""
	if items.size() == 1:
		return str(items[0])
	var head: Array = []
	for i in items.size() - 1:
		head.append(str(items[i]))
	return "%s, and %s" % [", ".join(head), str(items[items.size() - 1])]

## a team's totals over its last `n` completed fixtures, summed from each
## fixture's stored skater lines (the authoritative per-player fixture
## statistics) and keyed by the player's stable KEY.DB offset, so a later
## occupant of the same roster slot never inherits an earlier player's points
## (a trade can move a key between slots and teams). A pre-identity fixture
## (stored before the key stamping) falls back to a slot-based key, its
## documented limitation. id -> {g, a, pm, gp, key, slot}
func _recent_players(l: League, team: int, n: int) -> Dictionary:
	var agg := {}
	for i in _recent_fixture_indices(l, team, n):
		var st := l.custom_fixture_stats(i)
		if st.is_empty():
			continue
		var rec := l.game(i)
		var mine: Dictionary = st["home"] if int(rec[2]) == team else st["away"]
		for e: Dictionary in mine.get("skaters", []):
			var slot := int(e["slot"])
			if slot < 0 or slot >= 25:
				continue
			var k := int(e.get("key", -1))
			var id := k if k >= 0 else -slot - 1
			var a: Dictionary = agg.get(id, {"g": 0, "a": 0, "pm": 0, "gp": 0,
				"key": k, "slot": slot})
			a["g"] = int(a["g"]) + int(e["g"])
			a["a"] = int(a["a"]) + int(e["a"])
			a["pm"] = int(a["pm"]) + int(e["pm"])
			a["gp"] = int(a["gp"]) + 1
			agg[id] = a
	return agg

## a player's full name from an aggregate entry: the stable key's name when it
## is known, else the fallback slot's current name
func _agg_name(l: League, team: int, a: Dictionary) -> String:
	var k := int(a.get("key", -1))
	if k >= 0:
		var nm := l.player_display_name(k)
		if nm != "":
			return nm
	var nm2 := l.player_display_name(l.key_of(team, int(a.get("slot", 0))))
	return nm2 if nm2 != "" else _lg_player_name(l, team, int(a.get("slot", 0)))

## every entry tied for the top `count` distinct values of `field` (best first,
## ascending = worst first). All ties at the cutoff are kept. `filter` keeps
## only the useful side: "positive" drops value <= 0, "negative" drops value
## >= 0 (so a board of zeroes is never shown); "" keeps everything.
func tied_leaders(agg: Dictionary, field: String, count: int, ascending := false, filter := "") -> Array:
	var vals: Array = []
	for id in agg:
		var v := int((agg[id] as Dictionary)[field])
		if filter == "positive" and v <= 0:
			continue
		if filter == "negative" and v >= 0:
			continue
		if not vals.has(v):
			vals.append(v)
	vals.sort()
	if not ascending:
		vals.reverse()
	if vals.size() > count:
		vals.resize(count)
	if vals.is_empty():
		return []
	var keep := {}
	for v in vals:
		keep[v] = true
	var out: Array = []
	for id in agg:
		var v := int((agg[id] as Dictionary)[field])
		if keep.has(v):
			var e: Dictionary = (agg[id] as Dictionary).duplicate()
			e["id"] = id
			e["value"] = v
			out.append(e)
	out.sort_custom(func(x: Dictionary, y: Dictionary) -> bool:
		if int(x["value"]) != int(y["value"]):
			return int(x["value"]) < int(y["value"]) if ascending else int(x["value"]) > int(y["value"])
		return str(x["id"]) < str(y["id"]))
	return out

## tied leaders over a list of {id, value} records (the point totals are
## derived, so they do not live in the per-slot aggregate dict)
func tied_leaders_from(rows: Array, count: int, ascending: bool, filter := "") -> Array:
	var vals: Array = []
	for e: Dictionary in rows:
		var v := int(e["value"])
		if filter == "positive" and v <= 0:
			continue
		if filter == "negative" and v >= 0:
			continue
		if not vals.has(v):
			vals.append(v)
	vals.sort()
	if not ascending:
		vals.reverse()
	if vals.size() > count:
		vals.resize(count)
	if vals.is_empty():
		return []
	var keep := {}
	for v in vals:
		keep[v] = true
	var out: Array = []
	for e: Dictionary in rows:
		if keep.has(int(e["value"])):
			out.append(e)
	out.sort_custom(func(x: Dictionary, y: Dictionary) -> bool:
		if int(x["value"]) != int(y["value"]):
			return int(x["value"]) < int(y["value"]) if ascending else int(x["value"]) > int(y["value"])
		return str(x["id"]) < str(y["id"]))
	return out

## the last-three-game top point scorers as a sentence: goals and assists
## counted separately, all players tied at the third distinct points total
## included, zero-point players never listed. "" when nobody scored.
func _top_scorers_sentence(l: League, team: int, n: int) -> String:
	var agg := _recent_players(l, team, n)
	if agg.is_empty():
		return ""
	var pts: Array = []
	for id in agg:
		pts.append({"id": id, "value": int((agg[id] as Dictionary)["g"]) + int((agg[id] as Dictionary)["a"])})
	var top := tied_leaders_from(pts, 3, false, "positive")
	if top.is_empty():
		return ""
	var bits: Array = []
	for e: Dictionary in top:
		var a: Dictionary = agg[e["id"]]
		bits.append("%s (%d %s, %d %s)" % [_agg_name(l, team, a), int(a["g"]),
			"goal" if int(a["g"]) == 1 else "goals", int(a["a"]),
			"assist" if int(a["a"]) == 1 else "assists"])
	return "The top scorers for the %s in the last %s-game stretch are %s." % [
		_team_nickname(l, team), _number_word(n), _join_list(bits)]

## the last-three-game plus/minus as a sentence (or two). Best (+1 and up) and
## worst (-1 and down) are each capped at the top three distinct values with
## every tie kept; an all-zero board is omitted entirely. "" when no player
## qualifies on either side.
func _plus_minus_paragraph(l: League, team: int, n: int) -> String:
	var agg := _recent_players(l, team, n)
	if agg.is_empty():
		return ""
	var best := tied_leaders(agg, "pm", 3, false, "positive")
	var worst := tied_leaders(agg, "pm", 3, true, "negative")
	var parts: Array = []
	if not best.is_empty():
		parts.append(_pm_sentence(l, team, best, false))
	if not worst.is_empty():
		parts.append(_pm_sentence(l, team, worst, true))
	return " ".join(parts)

## one plus/minus sentence for a set of leaders, grouped by value so a shared
## number is stated once. `cold` uses the negative phrasing.
func _pm_sentence(l: League, team: int, rows: Array, cold: bool) -> String:
	var groups: Array = []
	for e: Dictionary in rows:
		var v := int(e["value"])
		if groups.is_empty() or int((groups[groups.size() - 1] as Dictionary)["value"]) != v:
			groups.append({"value": v, "names": []})
		(groups[groups.size() - 1]["names"] as Array).append(_agg_name(l, team, e))
	var clauses: Array = []
	for g: Dictionary in groups:
		var names: Array = g["names"]
		var plural := names.size() > 1
		var who := _join_list(names) + (" are" if plural else " is")
		if cold:
			clauses.append("%s on a cold streak, with %s%s plus/minus rating%s over that stretch" % [
				who, "" if plural else "a ", InGameStats.plus_minus_text(int(g["value"])),
				"s" if plural else ""])
		else:
			clauses.append("%s %s in plus/minus over that stretch" % [
				who, InGameStats.plus_minus_text(int(g["value"]))])
	return _join_list(clauses) + "."

## the current point streaks (two games or more) of one team, grouped by length
## and longest first; the persisted streak is used, not a last-three recount.
## "" when no player has an active streak.
func _streak_sentence(l: League, team: int) -> String:
	var rows: Array = []
	for slot in 25:
		var k := l.key_of(team, slot)
		if k < 0:
			continue
		var s := l.player_streak(k)
		if s < 2:
			continue
		var nm := l.player_display_name(k)
		if nm == "":
			nm = _lg_player_name(l, team, slot)
		rows.append({"streak": s, "name": nm})
	if rows.is_empty():
		return ""
	rows.sort_custom(func(x: Dictionary, y: Dictionary) -> bool:
		if int(x["streak"]) != int(y["streak"]):
			return int(x["streak"]) > int(y["streak"])
		return str(x["name"]) < str(y["name"]))
	var groups: Array = []
	for e: Dictionary in rows:
		var s := int(e["streak"])
		if groups.is_empty() or int((groups[groups.size() - 1] as Dictionary)["streak"]) != s:
			groups.append({"streak": s, "names": []})
		(groups[groups.size() - 1]["names"] as Array).append(str(e["name"]))
	var clauses: Array = []
	for g: Dictionary in groups:
		var names: Array = g["names"]
		var plural := names.size() > 1
		clauses.append("%s %s on %s%s-game point streak%s" % [_join_list(names),
			"are" if plural else "is", "" if plural else "a ",
			_number_word(int(g["streak"])), "s" if plural else ""])
	return "For the %s, %s." % [_team_nickname(l, team), _join_list(clauses)]

## the "Nth period" wording of an injury's period (0/unknown -> "period unknown")
func _period_word(period: int) -> String:
	match period:
		1: return "1st period"
		2: return "2nd period"
		3: return "3rd period"
		4: return "overtime"
	return "period unknown"

## the incident detail of an injury record: reason, originating fixture and
## period, each piece omitted rather than invented when unavailable
func _injury_detail(l: League, r: Dictionary) -> String:
	var bits: Array = []
	var reason := str(r.get("reason", ""))
	if reason != "":
		bits.append("has a %s" % reason)
	var game_no := int(r.get("game_no", 0))
	var opp := int(r.get("opponent", -1))
	if game_no > 0 and opp >= 0:
		bits.append("sustained in game %d against %s" % [game_no, _lg_team_name(l, opp)])
	elif game_no > 0:
		bits.append("sustained in game %d" % game_no)
	var per := _period_word(int(r.get("period", 0)))
	if per != "period unknown":
		bits.append("during the %s" % per)
	return " ".join(bits)

## the displayed estimate of an injury, selected from its INITIAL stored
## duration (the persistent classification) so it never changes with the
## remaining recovery counter. Old v1 records also carry `initial`; if one is
## missing the remaining counter is the fallback, clamped to a valid range.
static func _injury_estimate(l: League, r: Dictionary) -> String:
	var initial := int(r.get("initial", -1))
	if initial <= 0:
		initial = maxi(1, int(r.get("remaining", 1)))
	var rng := Injury.display_range(initial)
	return "expected to be out for %d-%d days" % [int(rng[0]), int(rng[1])]

## the remaining estimate for the Next Match preview. Unlike the Game Log's
## post-game assessment (which keeps the original classification), the preview
## describes the absence still ahead, so it derives the range from the live
## remaining counter with the same +/-2 display rule the rest of the injury UI
## uses. A missing counter falls back to the stored classification; a counter
## that is already zero reads as a truthful short return rather than a number
## the model cannot support.
static func _injury_remaining_estimate(r: Dictionary) -> String:
	if r.has("remaining"):
		var rem := int(r["remaining"])
		if rem <= 0:
			return "expected to return shortly"
		var rng := Injury.recovery_range(rem)
		return "expected to be out for another %d-%d days" % [int(rng[0]), int(rng[1])]
	if int(r.get("initial", -1)) > 0:
		var orig := Injury.display_range(int(r["initial"]))
		return "expected to be out for %d-%d days" % [int(orig[0]), int(orig[1])]
	return "expected to be out"

## the active persistent injuries of one team as prose. Players who only missed
## a period or a single game have no persistent record and never appear; a team
## with none returns "". The record's stable key decides the team (a traded
## player follows his key), the stored team is the fallback.
func _injury_sentences(l: League, team: int) -> String:
	var rows: Array = []
	for r: Dictionary in l.active_injuries():
		var t := l._team_of_key(int(r.get("player", -1)))
		if t < 0:
			t = int(r.get("team", -1))
		if t != team:
			continue
		rows.append(r)
	if rows.is_empty():
		return ""
	var nick := _team_nickname(l, team)
	rows.sort_custom(func(x: Dictionary, y: Dictionary) -> bool:
		return int(x.get("game_no", 0)) < int(y.get("game_no", 0)))
	var named: Array = []
	for r: Dictionary in rows:
		var nm := str(r.get("name", ""))
		if nm == "":
			nm = l.player_display_name(int(r.get("player", -1)))
		named.append({"name": nm, "rec": r})
	if named.size() == 1:
		var nm1 := str((named[0] as Dictionary)["name"])
		var r1: Dictionary = (named[0] as Dictionary)["rec"]
		var s := "The %s will be without %s" % [nick, nm1]
		var d := _injury_detail(l, r1)
		if d != "":
			s += ", who " + d
		return s + ". He is " + _injury_remaining_estimate(r1) + "."
	var names: Array = []
	for e: Dictionary in named:
		names.append(str(e["name"]))
	var out := "The %s will be without %s." % [nick, _join_list(names)]
	for e: Dictionary in named:
		var d2 := _injury_detail(l, e["rec"])
		var tail := (" " + d2) if d2 != "" else ""
		out += " %s%s. He is %s." % [str(e["name"]), tail, _injury_remaining_estimate(e["rec"])]
	return out

## a varied, deterministic opening line (the template is chosen from the fixture
## index, so reopening the page never re-rolls it; the home/away roles are never
## swapped). The visiting team is `away`, the home team `home`.
func _opening_line(l: League, home: int, away: int, idx: int) -> String:
	var hn := _lg_team_full_name(l, home)
	var an := _lg_team_full_name(l, away)
	var ac := _lg_team_name(l, away)
	var hc := _lg_team_name(l, home)
	var templates := [
		"Next up: the %s visit the %s." % [an, hn],
		"Next up, the %s face the %s." % [an, hn],
		"The %s host the %s next." % [hn, an],
		"Coming up: %s at %s." % [ac, hc],
	]
	return str(templates[posmod(idx, templates.size())])

## the full preview report as logical paragraphs (one sentence or section per
## entry). Both teams get their own report, away first, in the requested order:
## recent results, top scorers, plus/minus, current streaks and injuries. The
## painter wraps each paragraph to the content width; the builder is pure and
## never touches league state.
func next_match_preview_rows(l: League, team: int) -> Array:
	var idx := preview_fixture(l, team)
	var rows: Array = []
	if idx < 0:
		rows.append("You have no game coming up.")
		if l.custom_season_over():
			rows.append("The season is complete.")
		return rows
	var rec := l.game(idx)
	var home := int(rec[2])
	var away := int(rec[3])
	rows.append(_opening_line(l, home, away, idx))
	rows.append("")
	for side in [1, 0]:
		var t := away if side == 1 else home
		var role := "Visiting team" if side == 1 else "Home team"
		rows.append("%s - %s" % [role, _lg_team_full_name(l, t)])
		rows.append(_recent_results_sentence(l, t, PREVIEW_GAMES))
		var top := _top_scorers_sentence(l, t, PREVIEW_GAMES)
		if top != "":
			rows.append(top)
		var pm := _plus_minus_paragraph(l, t, PREVIEW_GAMES)
		if pm != "":
			rows.append(pm)
		var st := _streak_sentence(l, t)
		if st != "":
			rows.append(st)
		var inj := _injury_sentences(l, t)
		if inj != "":
			rows.append(inj)
		rows.append("")
	return rows

## Next match preview page: the read-only pre-game report
func custom_next_match_preview(l: League, team: int) -> void:
	sheet.open(PhotoBg.GEM_HUB)            # (its font measures the lines)
	await sheet.read(preview_page(l, team))

func preview_page(l: League, team: int) -> Dictionary:
	const W := 1500
	var lines := []
	for r: String in next_match_preview_rows(l, team):
		var head := r.begins_with("Visiting team - ") or r.begins_with("Home team - ")
		for s in sheet.lines_of([r], W - 48):
			lines.append([s, MenuView.AMBER if head else MenuView.WHITE])
	return {"photo": PhotoBg.GEM_HUB, "title": "Next match preview", "text": lines, "w": W,
		"hints": [["move", "Scroll"], ["escape", "Back"]]}

## League leaders page: the all-teams Player stats leaderboard and the goalie
## table (top 50), a tab each. Left and right go through every category, the
## goalies' ones left of the first; a click on a header sorts by it.
func custom_league_leaders_page(l: League) -> void:
	var view := leader_default_view()
	var sel := 0
	var players := []
	sheet.begin()
	while true:
		if players.is_empty():
			players = _league_leader_cells(l, view)
			sel = 0
		sheet.page(leaders_page(view, players, sel))
		var a: String = await sheet.wait()
		var to := view
		if sheet.pointed["row"] >= 0:
			sel = sheet.pointed["row"]
		if sheet.pointed["tab"] >= 0 and leader_is_goalie(view) != (sheet.pointed["tab"] == 1):
			a = "extra"
		if sheet.pointed["column"] > 1:
			to = leader_view_at(view, sheet.pointed["column"])
		match a:
			"north", "south":
				sel = clampi(sel + (-1 if a == "north" else 1), 0, players.size() - 1)
			"west", "east":
				to = leader_step_view(view, -1 if a == "west" else 1)
			"prev", "next", "extra":
				to = leader_default_view() if leader_is_goalie(view) else LEADER_GOALIE_FIELDS.find("w")
			"confirm", "escape":
				break
		if to != view:
			view = to
			players = []
	await sheet.keys_up()

## the categories whose short label does not tell enough for a title
const LEADER_TITLES := {"GP": "Games played", "PS": "Point streak", "+/- (+)": "Best plus/minus", "+/- (-)": "Worst plus/minus",
	"MIN": "Minutes", "GAA": "Goals against average", "W": "Wins", "L": "Losses", "T": "Ties", "GA": "Goals against",
	"SA": "Shots against", "PCT": "Save percentage"}

func leaders_page(view: int, players: Array, sel: int) -> Dictionary:
	var label := leader_view_label(view)
	return {"photo": PhotoBg.GEM_HUB, "title": "League leaders: %s" % LEADER_TITLES.get(label, label),
		"tabs": ["Players", "Goalies"], "tab": 1 if leader_is_goalie(view) else 0, "sel": sel,
		"table": {"headers": leader_headers(view), "cells": players.map(func(e: Dictionary): return e["cells"]),
			"active": leader_active(view), "spread": true},
		"hints": [["move", "Move"], ["change", "Sort by"], ["page", "Players or goalies"], ["escape", "Back"]]}

## the view sorted by the column `header` of the table on the screen; plus/minus has two, best and
## worst first, and a second click takes the other
static func leader_view_at(view: int, header: int) -> int:
	if leader_is_goalie(view):
		return header - 2
	for i in LEADER_SKATER_VIEWS.size():
		var to := LEADER_GOALIE_FIELDS.size() + i
		if int(LEADER_SKATER_VIEWS[i]["col"]) == header - 2 and to != view:
			return to
	return view

## the twelve Game Statistics rows the fast simulation does not model: when a
## team's fixtures were not all human-played they are shown as unavailable
## ("-") instead of a fabricated zero (rows: One Timers, PP Minutes, PP Shots,
## Faceoffs Won, Offensive Faceoffs, Body Checks, Attack Zone, Passing).
const EXTENDED_STAT_ROWS := [2, 4, 5, 7, 8, 9, 10, 11]

## the snapshot statistic keys behind each of the twelve Game Statistics rows
const STAT_ROW_KEYS := [["goals"], ["shots"], ["one_timers"], ["pp_goals", "power_plays"],
	["pp_time"], ["pp_shots"], ["penalty_count", "penalty_minutes"], ["faceoffs_won"],
	["offensive_faceoffs"], ["hits"], ["zone_time"], ["passes", "passes_completed"]]

## whether a cumulative row has a genuine value: every key it displays must be
## known across the contributing fixtures (a missing key is never a zero)
static func _row_known(known: Dictionary, row: int) -> bool:
	for k in STAT_ROW_KEYS[row]:
		if not bool(known.get(k, false)):
			return false
	return true

## the selected team's cumulative pages, a tab each: its statistics against the
## aggregate of its opponents ("Against"), its players and its goalies. In the
## players' table left and right change the column it is sorted by, the goalies
## left of the first. The team's synthetic cumulative roster is built once.
func custom_team_page(l: League, team: int) -> void:
	var data := {"name": _lg_team_full_name(l, team), "roster": l.custom_team_roster(team),
		"ps": _streak_map(l, team), "gp": _gp_map(l, team),
		"team": statistics_page(_league_team_values(l, team), [_lg_team_name(l, team), "Against"])["table"]}
	var tab := 0
	var col := InGameStats.COL_GOALS
	var sel := 0
	sheet.begin()
	while true:
		var p := team_page(data, tab, col, sel)
		sheet.page(p)
		var a: String = await sheet.wait()
		var to := tab
		if sheet.pointed["row"] >= 0:
			sel = sheet.pointed["row"]
		if sheet.pointed["tab"] >= 0:
			to = sheet.pointed["tab"]
		if sheet.pointed["column"] > 0 and tab == 1:
			col = InGameScreens._sort_column(sheet.pointed["column"], true)
			sel = 0
		match a:
			"north", "south":
				sel = clampi(sel + (-1 if a == "north" else 1), 0, p["table"]["cells"].size() - 1)
			"west", "east":
				if tab > 0:
					var step := InGameStats.league_step_view(tab == 2, col, -1 if a == "west" else 1)
					to = 2 if step["goalie"] else 1
					col = int(step["col"])
					sel = 0
			"prev", "next", "extra":
				to = posmod(tab + (-1 if a == "prev" else 1), 3)
			"confirm", "escape":
				break
		if to != tab:
			tab = to
			sel = 0
	await sheet.keys_up()

func team_page(data: Dictionary, tab: int, col: int, sel: int) -> Dictionary:
	var p := {"photo": PhotoBg.GEM_HUB, "title": data["name"], "tabs": ["Team", "Players", "Goalies"], "tab": tab}
	if tab == 0:
		p["table"] = data["team"]
		p["hints"] = [["page", "Team, players, goalies"], ["escape", "Back"]]
		return p
	p["table"] = fe.ingame.player_table(data["roster"], col, data["ps"], data["gp"]) if tab == 1 else fe.ingame.goalie_table(data["roster"])
	p["sel"] = sel
	p["hints"] = [["move", "Move"], ["change", "Sort by" if tab == 1 else "Players"], ["page", "Team, players, goalies"], ["escape", "Back"]]
	return p

## the two Game Statistics value columns of a team's cumulative fixtures: the
## team's own totals and the opponents' aggregate ("Against"). Extended rows
## read "-" while any contributing fixture lacked them (never a fake zero).
func _league_team_values(l: League, team: int) -> Array:
	var tot := l.custom_team_totals(team)
	var tf := Team.new(0)
	var ta := Team.new(1)
	_apply_team_totals(tf, tot["for"])
	_apply_team_totals(ta, tot["against"])
	var vf: Array = BoxScore.team_values(tf)
	var va: Array = BoxScore.team_values(ta)
	var kf: Dictionary = tot.get("known_for", {})
	var ka: Dictionary = tot.get("known_against", {})
	for i in 12:
		if not _row_known(kf, i):
			vf[i] = "-"
		if not _row_known(ka, i):
			va[i] = "-"
	return [vf, va]

func _apply_team_totals(t: Team, d: Dictionary) -> void:
	t.goals = int(d["goals"])
	t.shots = int(d["shots"])
	t.one_timers = int(d["one_timers"])
	t.pp_goals = int(d["pp_goals"])
	t.power_plays = int(d["power_plays"])
	t.pp_time = int(d["pp_time"])
	t.pp_shots = int(d["pp_shots"])
	t.penalty_count = int(d["penalty_count"])
	t.penalty_minutes = int(d["penalty_minutes"])
	t.faceoffs_won = int(d["faceoffs_won"])
	t.offensive_faceoffs = int(d["offensive_faceoffs"])
	t.hits = int(d["hits"])
	t.zone_time = int(d["zone_time"])
	t.passes = int(d["passes"])
	t.passes_completed = int(d["passes_completed"])
