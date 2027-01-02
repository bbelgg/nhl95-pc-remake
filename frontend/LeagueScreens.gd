class_name LeagueScreens
extends RefCounted

const RosterStoreScript := preload("res://rosters/RosterStore.gd")
## The league and play-off pages of the front end: a new league (its settings, teams and the people who
## play them), an older league's calendar with what its menus offered (statistics, trades, people,
## settings, highlights), a new play-off series and its bracket. The pages are painted by
## frontend/MenuSheet.gd (`fe.sheet`); the games and their statistics are sim/League.gd, the custom
## leagues' own pages frontend/LeagueHub.gd.

var fe: FrontEnd
var scr: Screen8
var ui: Ui
var hub: LeagueHub                  # see frontend/LeagueHub.gd

const MONTH_LENGTH := 0xc8445        # unk_c8445: days of the months January .. December
const FIRST_WEEKDAY := 0xc845e       # unk_c845e: the week day of the 1st of the month (the season's year)
const LOGO_NAMES := 0xc57cc
const TEAM_NAMES := 0xc54a9          # off_c54a9: city names

func _init(f: FrontEnd) -> void:
	fe = f
	scr = f.scr
	ui = f.ui
	hub = LeagueHub.new(self)

# ---------------------------------------------------------------------------------------------
# helpers: the files of a new league, the names of the teams, the menus of an open league
# ---------------------------------------------------------------------------------------------

## the seven databases a new league (or play-off series) is built from.
##
## Current (`use_org` false): `read_raw(<n>.db)` — the installation's live
## database, overlaid by the port's user://data copies when the front end
## changed them (LineEditor saves teams.db there, Registry its six .db
## files). This is the current, potentially modified database.
##
## Original (`use_org` true): the installation's `.org` files only, falling
## back to the installation's `.db` files when no `.org` is shipped. This is
## the untouched original roster database and never reads user://data.
##
## Creation copies the bytes into the league's own directory, and every
## later roster/player/trade/result write goes to those league copies, so
## neither choice mutates the installation, the originals stay available as
## a baseline, and reopening a league reads its own files consistently.
## Custom leagues, Original leagues and play-off series share this mapping
## (see use_org_for_choice); only the schedule question differs per set.
static func sources(use_org: bool) -> Dictionary:
	return RosterStoreScript.installation_sources(League.FILES, use_org)

## the database choice of the "Current database or the Original NHL database?"
## prompt: button 0 is Current, button 1 is Original (both the league and the
## play-off series prompts read the same button records)
static func use_org_for_choice(choice: int) -> bool:
	return choice == 1

static func team_name(t: int) -> String:
	var teams := GameFiles.read_raw("teams.db")
	if Session.league != null:
		teams = (Session.league as League).file("TEAMS")
	return Database.cstring(teams, t * 0x2e8 + 0x1a, 13)

static func team_full_name(t: int) -> String:
	var teams := GameFiles.read_raw("teams.db")
	if Session.league != null:
		teams = (Session.league as League).file("TEAMS")
	if t == 0x18 and not RosterSets.is_generated_index(RosterSets.set_of_bytes(teams)):
		return "Mighty Ducks of Anaheim"
	return Database.cstring(teams, t * 0x2e8 + 5, 21)

## set_menu_mode / new_league_mode: the File menu of an open league (Export Databases ...,
## Next League Game ..., the League Manager) and the league's name in the statistics menu
func activate_league_menus(on: bool) -> void:
	Menus.at(0xce4cf).cb = "league_select_team" if on else ""
	Menus.at(0xce4ef).cb = "league_calendar_screen" if on else ""
	var mgr := Menus.at(0xce50f)
	mgr.sub = 0xce64f if on else 0
	mgr.n = 13 if on else 0
	var l: League = Session.league
	var nm := l.name if l != null else "WWWWWWWW"
	# set_league_menu_titles: " "NAME" Season", " "NAME" Season Play-Offs"
	Menus.at(0xc6811).text = ' "%s" Season' % nm
	Menus.at(0xc6831).text = ' "%s" Season Play-Offs' % nm
	Menus.at(0xc6811).cb = "stats_source_league_season" if on else ""
	Menus.at(0xc6831).cb = "stats_source_league_season_playoffs" if on else ""

func open_league(l: League) -> void:
	Session.league = l
	Session.league_dir = l.name + ".LP"
	Session.league_name = l.name
	Session.stats_dir = l.dir
	activate_league_menus(true)

# ---------------------------------------------------------------------------------------------
# New League ...
# ---------------------------------------------------------------------------------------------

## new_league_mode (0x32ff4) and new_league_dialog (0x44dcf): the name, the schedule ('93 - '94 or
## random), the databases (current or original), the human teams with their names and passwords,
## the league's settings; then the files are written and the league is open
func new_league_mode() -> int:
	# new_league_mode: settings_league's defaults applied (Rangers - Canucks, every option, 0x7800 the
	# play-off series of 7, the first controller found for player 1 with the Rangers) for the whole
	# dialog; the exhibition's back at the end
	var keep := Session.save_block()
	Session.mode = 2
	Session.option_flags = (Session.option_flags | (0x3ff if Session.sound_enabled else 0x2ff)) & 0x83ff | 0x7800
	_first_teams()
	var before = Session.league
	Session.league = null              # (the settings asked are the new league's)
	var l := await _new_league_dialog()
	Session.apply_block(keep)
	if l == null:
		Session.league = before
		fe.sheet.close()
		return 2
	# a league just created is opened straight into its hub: the creator has
	# already authenticated by creating it, and there is no saved password to
	# ask for yet. The flag is explicit; saved-league loads still prompt.
	open_league(l)
	return await hub.custom_hub(true)

## Rangers - Canucks, player 1 with the first controller found playing the Rangers
func _first_teams() -> void:
	Session.home_team = 12
	Session.away_team = 21
	Session.p1_device = 0x10
	for d in [2, 4, 8, 1]:
		if Session.input_devices & d:
			Session.p1_device = d
			break
	Session.p1_team = 12 if Session.p1_device != 0x10 else -1
	Session.p2_device = 0x10
	Session.p2_team = -2
	Session.p1_side = 0
	Session.p2_side = 1

## schedule choice lives on League (headless-testable); see League.sched_for_set.

## pure creation assembly lives on League (headless-testable); see
## League.assemble_league. This wrapper keeps the Session-block default.
static func assemble_league(league_name: String, sources: Dictionary, humans: Array, sched_random: bool, opt_flags: int, line_auto: bool, camera: int, goalie_envelope: int, is_custom: bool, included: Array, pinfo: PackedByteArray, sched: Dictionary = {}, assign: Dictionary = {}, playoff_teams: int = -1, goalie_rebounds: int = 0) -> League:
	return League.assemble_league(league_name, sources, humans, sched_random, Session.save_block(),
		opt_flags, line_auto, camera, is_custom, included, pinfo, sched, assign, playoff_teams, goalie_envelope, 0, 0, 0, 0, goalie_rebounds)

## the page around assemble_league: a notice while it works, then the league saved
func _finish_league_creation(league_name: String, pinfo: PackedByteArray, sched_random: bool, use_org: bool, opt_flags: int, line_auto: bool, camera: int, goalie_envelope: int, shot_power: int, speed: int, is_custom: bool, included: Array, sched: Dictionary = {}, assign: Dictionary = {}, playoff_teams: int = -1, set_index: int = -1, source_map: Dictionary = {}, pass_speed: int = 0, over_glass_shots: int = 0, goalie_rebounds: int = 0) -> League:
	var humans: Array = []
	for t in League.pinfo_places(pinfo):
		if pinfo[0x20 + t * 0x1e + 0x17] == 1:
			humans.append(t)
	await _busy(["Creating the league."])
	var src := sources(use_org) if set_index < 0 else RosterSets.league_sources(set_index, use_org)
	if set_index == RosterSets.LEAGUE_MIXED:
		src = RosterSets.mixed_league_sources(source_map, use_org)
	if League.FILES.any(func(n): return (src.get(n, PackedByteArray()) as PackedByteArray).is_empty()):
		await fe.sheet.ask(["The teams of this league could not be read.", "The league was not made."])
		return null
	var l := League.assemble_league(league_name, src, humans, sched_random, Session.save_block(),
		opt_flags, line_auto, camera, is_custom, included, pinfo, sched, assign, playoff_teams, goalie_envelope, shot_power, speed, pass_speed, over_glass_shots, goalie_rebounds)
	return l if await _made(l) else null

## a new league or series onto the disk, over an old one of its name only when it is whole
func _made(l: League) -> bool:
	while not l.save_new():
		if await fe.sheet.ask(["It could not be saved: the disk may be full.", "Nothing has been changed."], ["Try again", "Cancel"]) != 0:
			return false
	return true

## Tells the player when the last change of the league did not get onto the disk
func saved(l: League) -> void:
	while l.unsaved:
		if await fe.message_dialog(["The league could not be saved: the disk may be full.",
				"The last changes are lost when you leave the game."], ["Try again", "Go on"]) != 0:
			return
		l.save()

## LEAGUE1, or the next number that no league has: a name to go on with, also from a pad
static func free_name(word: String, ext: String) -> String:
	var taken := League.list_leagues(ext)
	var n := 1
	while (word + str(n)) in taken and n < 99:
		n += 1
	return word + str(n)

## new_league_dialog (0x44dcf): the name, an old league of the name replaced at once, the schedule,
## the databases, the setup page; the league made with the settings of the session.
##
## Two paths share the name prompt: the legacy bar menu (NHL_OLD_MENU=1) keeps the original flow
## (schedule question, database question, the teams by division) and always makes an Original
## league; the new menu (the default) uses the Set choice and the League Setup page.
func _new_league_dialog() -> League:
	fe.sheet.page({"photo": PhotoBg.GEM_SETUP, "title": "New league"})
	var name := (await fe.text_entry_dialog("Name of the new league", 8, 5, true, free_name("LEAGUE", ".LP"))).to_upper()
	if name == "" or fe.entry_key == 0x1b:
		return null
	if League.list_leagues().has(name):
		if await fe.sheet.ask(["There is already a league with that name.", "Replace it when the new league is ready?"], ["No", "Yes"]) != 1:
			return null
	Session.league_dir = name + ".LP"
	Session.league_name = name
	if OS.get_environment("NHL_OLD_MENU") == "1":
		var sched0 := await _ask_schedule()
		var org0 := await _ask_database() if sched0 >= 0 else -1
		if org0 < 0:
			return null
		var pinfo0 := League.pinfo_create([])
		if await team_info_screen(1, "Who plays in the league?", pinfo0) == null:
			return null
		return await _finish_league_creation(name, pinfo0, sched0 == 1, org0 == 1,
			Session.option_flags, MatchSettings.line_auto, MatchSettings.camera, MatchSettings.goalie_envelope, MatchSettings.shot_power, MatchSettings.speed, false, [], {}, {}, -1, -1, {}, MatchSettings.pass_speed, MatchSettings.over_glass_shots, MatchSettings.goalie_rebounds)
	var is_custom := Session.league_set == RosterSets.LEAGUE_CUSTOM
	var sched := 1
	var gate := League.sched_for_set(is_custom, 0)
	if gate[0]:
		sched = await _ask_schedule()
		if sched < 0:
			return null
	var org := await _ask_database()
	if org < 0:
		return null
	var src := RosterSets.league_sources(RosterSets.LEAGUE_ORIGINAL, use_org_for_choice(org))
	var db := Database.open(src.get("TEAMS", PackedByteArray()), src.get("KEY", PackedByteArray()), src.get("ATT", PackedByteArray()))
	if db == null:
		await fe.message_dialog(["The team database is unavailable."])
		return null
	var teams: Array = []
	for t in FrontMenu.team_list(db):
		if int(t[0]) < 26:
			teams.append({"idx": int(t[0]), "name": str(t[1])})
	if teams.is_empty():
		await fe.message_dialog(["The team database is unavailable."])
		return null
	var mode := LeagueSetup.SETUP_CUSTOM if is_custom else LeagueSetup.SETUP_ORIGINAL
	var setup_set := "NHL 94-95 Original"
	# Custom setup keeps every usable roster set on the middle Set row. A
	# missing generated install is omitted rather than silently becoming 94-95.
	var set_options: Array = []
	if is_custom:
		# Set simply chooses which roster list Team browses. Already-added teams
		# keep their own source set, so switching here is how a mixed field is
		# assembled; no separate "Mixed sets" mode is needed in this screen.
		for si: int in RosterSets.installed().map(RosterSets.league_set_of):
			var option_teams := _setup_teams_for_set(si, use_org_for_choice(org))
			if option_teams.is_empty():
				continue
			var option_name := RosterSets.league_set_name(si)
			set_options.append({"set": si, "name": option_name,
				"teams": option_teams, "mixed": false})
	var res := await run_league_setup(mode, teams, Session.option_flags, MatchSettings.line_auto, MatchSettings.camera,
		MatchSettings.goalie_envelope, MatchSettings.shot_power, MatchSettings.speed, MatchSettings.pass_speed, setup_set, false, set_options,
		MatchSettings.over_glass_shots, MatchSettings.goalie_rebounds)
	if res.is_empty():
		return null
	var work: PackedByteArray = res["pinfo"]
	_team_info_confirm(work, work, 1)
	var included: Array = (res.get("included", []) if is_custom else [])
	var sched_cfg: Dictionary = (res.get("sched", {}) if is_custom else {})
	var assign_cfg: Dictionary = (res.get("assign", {}) if is_custom else {})
	var playoff_teams: int = (int(res.get("playoff", 0)) if is_custom else -1)
	var final_set := int(res.get("set_index", -1))
	if final_set < 0:
		final_set = Session.league_set
	var final_mixed := bool(res.get("mixed", false))
	if final_mixed:
		final_set = RosterSets.LEAGUE_MIXED
	return await _finish_league_creation(name, work, sched == 1, org == 1,
		LeagueSetup.flags_for(res["settings"]), LeagueSetup.line_auto_for(res["settings"]),
		LeagueSetup.camera_for(res["settings"]), LeagueSetup.goalie_envelope_for(res["settings"]),
		LeagueSetup.shot_power_for(res["settings"]), LeagueSetup.speed_for(res["settings"]),
		is_custom, included, sched_cfg, assign_cfg, playoff_teams,
		final_set, (res.get("source_map", {}) if final_mixed else {}),
		LeagueSetup.pass_speed_for(res["settings"]), LeagueSetup.over_glass_for(res["settings"]),
		LeagueSetup.goalie_rebounds_for(res["settings"]))

func _ask_schedule() -> int:
	return await fe.sheet.ask(["Which schedule?"], ["'93 - '94 season", "Random"])

func _ask_database() -> int:
	return await fe.sheet.ask(["Which players?", "Current: as you have edited them. Original: as they came with the game."], ["Current", "Original"])

## a notice over the page while the work after it runs; the next page is without it
func _busy(lines: Array) -> void:
	if not fe.sheet.opened:
		fe.sheet.page({"photo": PhotoBg.GEM_HUB})
	await fe.sheet.note(lines)
	fe.sheet._note = []

# --------------------------------------------------------------------------------------------
# New League setup: the settings, the teams and the people who play them, side by side
# --------------------------------------------------------------------------------------------

## selectable team rows for one roster set (the Custom middle Set row reloads
## this list live; an unavailable set is simply omitted from the choices)
func _setup_teams_for_set(set_index: int, use_org: bool) -> Array:
	if set_index == RosterSets.LEAGUE_MIXED:
		return RosterSets.mixed_team_entries()
	var src := RosterSets.league_sources(set_index, use_org)
	var db := Database.open(src.get("TEAMS", PackedByteArray()),
		src.get("KEY", PackedByteArray()), src.get("ATT", PackedByteArray()))
	var out: Array = []
	if db == null:
		return out
	for t in FrontMenu.team_list(db):
		if str(t[1]) == "":
			continue   # unused slot of a padded small generated set
		# Original's last two slots are the all-star teams.  Generated sets use
		# every club they contain (League.MAX_TEAMS is the most).
		if RosterSets.league_set_index(set_index) != RosterSets.ORIGINAL or int(t[0]) < 26:
			out.append({"idx": int(t[0]), "name": str(t[1])})
	return out

## Esc with something chosen asks first; false: the player goes on with it
func _throw_away(what: String) -> bool:
	return await fe.sheet.ask(["Leave without making the %s?" % what, "What you have chosen is lost."], ["No", "Yes"]) == 1

## the setup page of an original or a custom league, and who controls it (Esc there comes back to the
## page): {} when it is left, else {pinfo, settings, included, ...}. Teams are [{idx, name}] in
## alphabetical order.
func run_league_setup(mode: int, teams: Array, opt_flags: int, line_auto: bool, camera: int, goalie_envelope: int, shot_power: int, speed: int, pass_speed: int = 0, set_name: String = "NHL 94-95 Original", mixed := false, set_options: Array = [], over_glass_shots: int = 0, goalie_rebounds: int = 0) -> Dictionary:
	var run = LeagueSetup.SetupRun.new()
	run.mode = mode
	run.set_name = set_name
	run.mixed = mixed
	run.teams = teams
	run.set_options = set_options
	if not set_options.is_empty():
		for i in set_options.size():
			var opt: Dictionary = set_options[i]
			if str(opt.get("name", "")) == set_name and bool(opt.get("mixed", false)) == mixed:
				run.set_pos = i
				break
	run.pinfo = League.pinfo_create([], League.MAX_TEAMS if mode == LeagueSetup.SETUP_CUSTOM else League.PLACES)
	run.count = 0
	run.settings = LeagueSetup.default_state(opt_flags, line_auto, camera, goalie_envelope, shot_power, speed, pass_speed, 0, over_glass_shots, goalie_rebounds)
	run.sound_device = Session.sound_device
	run.sound_enabled = Session.sound_enabled
	var chosen := func() -> int: return hash([run.pinfo, run.settings, run.included, run.sched])
	var untouched: int = chosen.call()
	var sheet := fe.sheet
	sheet.begin()
	while true:
		sheet.page(setup_page(run))
		var a: String = await sheet.wait()
		_setup_point(run, list_at(sheet))
		var res := ""
		match a:
			"north", "south":
				run.up_down(-1 if a == "north" else 1)
			"west", "east":
				run.left_right(-1 if a == "west" else 1)
			"next":
				run.press_a()
			"prev":
				for k in run._ncols() - 1:
					run.press_a()
			"confirm":
				res = await _setup_confirm(run)
			"special":
				await _setup_cpu(run, run.press_b())
			"extra":
				if mode == LeagueSetup.SETUP_CUSTOM and run.active_col == 1:
					await _setup_schedule_preview(run)
				else:
					await _setup_remove(run, run.press_x())
			"start":
				res = run._done()
			"escape":
				if run.in_submenu():
					run.exit_sub()
				elif chosen.call() == untouched or await _throw_away("league"):
					await sheet.keys_up()
					return {}
		if run.notice != "":
			await sheet.ask([run.notice])
			run.notice = ""
		if res == "done":
			await sheet.keys_up()
			var pinfo: PackedByteArray = run.pinfo.duplicate()
			if not await league_control_dialog(pinfo, LeagueSetup.controller_options(pinfo).size()):
				sheet.begin()
				continue
			return {"pinfo": pinfo, "settings": run.settings,
				"sched": run.sched.duplicate(),
				"assign": run.resolved_assign(),
				"included": run.included.map(func(it: Dictionary) -> int: return int(it["idx"])),
				"source_map": run.source_map(),
				"set_index": run.primary_source_set(),
				"mixed": run.needs_source_map(),
				"playoff": int(run.settings.get("playoff", 0))}
	return {}   # unreachable: the loop only returns

## Several lists side by side: the page's "lists" are {"x", "w", "head", "rows", "sel" (-1: the keys
## are elsewhere)}. See list_at() for the mouse.
static func paint_lists(on: MenuSheet) -> void:
	const HEAD := 52
	const PITCH := 40
	var lists: Array = on._page["lists"]
	for k in lists.size():
		var c: Dictionary = lists[k]
		var rows: Array = c["rows"]
		var x: int = c["x"]
		var w: int = c["w"]
		var cap := (MenuPaint.BAR_Y - 70 - MenuPaint.TOP - HEAD) / PITCH
		var first := MenuPaint.first_row(maxi(int(c["sel"]), 0), rows.size(), cap)
		var n := mini(cap, rows.size())
		on._rect(x, MenuPaint.TOP - 16, w, HEAD + n * PITCH + 32, MenuPaint.PANEL)
		on._text(on.v.elide_text(c["head"], w - 40, MenuPaint.BODY), x + 20, MenuPaint.TOP, MenuView.AMBER, MenuPaint.BODY)
		for i in range(first, first + n):
			var y := MenuPaint.TOP + HEAD + (i - first) * PITCH
			var hits := on.v.hits.size()
			on._row(rows[i], i, x + 4, y, w - 8, PITCH, MenuPaint.SMALL, i == int(c["sel"]), "list%d" % k)
			if not rows[i]["enabled"] or rows[i]["kind"] == "text":
				on.v.hits.resize(hits)         # (nothing to click)
		on._more(first, n, rows.size(), x + w - 20, 0, MenuPaint.TOP + HEAD + n * PITCH + 16)

## [list, row] of paint_lists' rows under the mouse after sheet.wait(), [] for none
static func list_at(on: MenuSheet) -> Array:
	var hit = on.pointed["own"]
	return [int(hit["a"].right(1)), int(hit["b"])] if hit is Dictionary and hit["a"].begins_with("list") else []

## the lists of the setup page: the settings, for a custom league the choice of a team with the
## schedule, and the teams of the league (or the opened team of a custom one)
func setup_page(run) -> Dictionary:
	var custom: bool = run.mode == LeagueSetup.SETUP_CUSTOM
	var at: Array = [-1, -1, -1]
	at[run.active_col] = _setup_cursor(run)
	var settings := []
	for i in run.setting_keys().size():
		settings.append(split_row(run.settings_rows()[i], "value", run._set_enabled(i)))
	var lists := [{"x": 80, "w": 560 if custom else 860, "head": "League settings", "rows": settings, "sel": at[0]}]
	if custom:
		var middle := []
		for s: String in run.middle_rows():
			if s != "":
				middle.append(split_row(s, "go" if s.begins_with("Add all") else "value") if s.contains(": ") else MenuSheet.row(s, "", "head", false))
		lists.append({"x": 648, "w": 540, "head": "Add teams", "rows": middle, "sel": at[1]})
	var last := lists.size()
	var x := 1196 if custom else 960
	var w := 644 if custom else 880
	if run.in_submenu():
		var rows: Array = run.sub_rows().map(func(s: String): return split_row(s, "value"))
		rows[0]["kind"] = "go"
		for c in lists:                # (the open team first, then the others again)
			for r in c["rows"]:
				r["enabled"] = false
		lists.append({"x": x, "w": w, "head": run._team_name(run.sub_team), "rows": rows, "sel": at[last]})
	else:
		var rows := []
		var assign: Dictionary = run.resolved_assign() if custom else {}
		for it in run._right_teams():
			var t := int(it["idx"])
			var who := LeagueSetup.team_user(run.pinfo, t)
			who = who if who != "" else ("CPU" if custom else "Computer")
			if custom:
				who += "   %d - %d" % [int(assign[t]["conf"]) + 1, int(assign[t]["div"])]
			rows.append(MenuSheet.row(run._team_name(t), who))
		rows.append(MenuSheet.row("Create the league", "", "start"))
		lists.append({"x": x, "w": w, "head": "Teams: conference - division" if custom else "Teams", "rows": rows, "sel": at[last]})
	return {"photo": PhotoBg.GEM_SETUP, "title": "New league: %s" % Session.league_name, "lists": lists,
		"paint": paint_lists, "hints": setup_hints(run)}

## "Label: value" of the setup's rows as a row of the page, called as in the front menu
static func split_row(s: String, kind: String, enabled := true) -> Dictionary:
	var at := s.find(": ")
	var label: String = LeagueHub._about_setting(s.left(at))[0]
	return MenuSheet.row(label.left(1) + label.substr(1).to_lower(), s.substr(at + 2), kind, enabled)

## the chosen row of the open list as the page counts them (the middle list has a heading before the
## schedule)
func _setup_cursor(run) -> int:
	if run.active_col == 0:
		return run.set_cursor
	if run.in_submenu():
		return run.sub_cursor
	if run.mode == LeagueSetup.SETUP_CUSTOM and run.active_col == 1:
		return run.mid_cursor + (1 if run.mid_cursor >= run.MID_SCHEDULE else 0)
	return run._right_cursor()

## the row under the mouse chosen
func _setup_point(run, hit: Array) -> void:
	if hit.is_empty():
		return
	var list: int = hit[0]
	var row: int = hit[1]
	run.active_col = list
	if list == 0:
		run.set_cursor = row
	elif run.mode == LeagueSetup.SETUP_CUSTOM and list == 1:
		run.mid_cursor = row - (1 if row > run.MID_SCHEDULE else 0)
	elif run.in_submenu():
		run.sub_cursor = row
	else:
		run._set_right_cursor(row)

func setup_hints(run) -> Array:
	if run.in_submenu() and run.active_col == 2:
		return [["move", "Move"], ["confirm", "Player or computer"] if run.sub_cursor == 0 else ["change", "Change"],
			["escape", "Back to the teams"]]
	var out := [["move", "Move"], ["page", "List"]]
	if run.active_col == 0:
		out.append(["change", "Change"])
	elif run.mode == LeagueSetup.SETUP_ORIGINAL:
		out.append_array([["confirm", "Who plays it"], ["special", "To the computer"]])
	elif run.active_col == 1:
		if run.mid_cursor != 2:
			out.append(["change", "Change"])
		if run.mid_cursor in [1, 2]:
			out.append(["confirm", "Add the team" if run.mid_cursor == 1 else "Add all teams"])
		out.append(["extra", "Schedule"])
	else:
		out.append_array([["confirm", "Open"], ["special", "To the computer"], ["extra", "Remove"]])
	return out + [["start", "Create"], ["escape", "Cancel"]]

## confirm on the setup page, per the controller's token
func _setup_confirm(run) -> String:
	var tok: String = run.press_c()
	if tok.begins_with("subcpu "):
		await _setup_cpu(run, tok)
	elif tok.contains("claim "):
		var t := _setup_tok(tok)
		var who := await _ask_player(run.pinfo, t, run._team_name(t))
		if not who.is_empty():
			run.assign(t, who[0], who[1])
	return tok

## team index of a "verb idx" controller token
func _setup_tok(tok: String) -> int:
	return int(tok.get_slice(" ", 1))

## a team back to the computer, when its player's password is right; nothing for the token ""
func _setup_cpu(run, tok: String) -> void:
	if tok != "" and await _dismiss(run.pinfo, _setup_tok(tok)):
		run.set_cpu(_setup_tok(tok))

func _dismiss(pinfo: PackedByteArray, t: int) -> bool:
	return await fe.sheet.ask(["Take the team from %s?" % LeagueSetup.team_user(pinfo, t), "The computer plays it then."], ["No", "Yes"]) == 1 \
		and await _password_prompt_in(pinfo, t)

## a team out of a custom league; a player's team needs his password first
func _setup_remove(run, tok: String) -> void:
	if tok == "":
		return
	var t := _setup_tok(tok)
	if LeagueSetup.team_user(run.pinfo, t) == "" or await _password_prompt_in(run.pinfo, t):
		run.remove_team(t)

## the games as league creation will make them, with the settings and teams chosen so far
func _setup_schedule_preview(run) -> void:
	var idxs: Array = run.included.map(func(it): return int(it["idx"]))
	var st: Dictionary = run.sched
	var gen := LeagueSchedule.generate_schedule(idxs, int(st["conf"]), int(st["div"]),
		int(st["cgames"]), int(st["dgames"]), run.resolved_assign(), int(st.get("xgames", 1)))
	if not bool(gen.get("ok", false)):
		await fe.sheet.ask(["There is no schedule to show yet.", str(gen.get("error", ""))])
		return
	var rows := []
	for f: Dictionary in gen["fixtures"]:
		rows.append(["%d.  %s" % [rows.size() + 1, run._team_name(int(f["away"]))], "at " + run._team_name(int(f["home"]))])
	await fe.sheet.read({"title": "Schedule: %d games" % rows.size(), "table": {"headers": ["Away", "Home"], "cells": rows}})

# ---------------------------------------------------------------------------------------------
# the people of a league (team_info_screen): 1 choose the human teams of a new league, 2 add one,
# 4 remove one, 8 the team to play with, 0x10 two human teams
# ---------------------------------------------------------------------------------------------

## team_info_load_stats (0x384b8): the divisions of unk_c83c3, each in the order of its standings in
## TEAMS.DB (exchange sort): more points (2 a win, 1 a tie), fewer games, more wins, more goals for,
## fewer goals against
static func grid_by_standings(teams: PackedByteArray) -> PackedByteArray:
	var grid := Exe.bytes(League.DIVISION_TEAMS, 0x1c)
	var key := func(t: int) -> Array:
		var b := t * League.TEAM + 0x28
		return [teams[b + 1] * 2 + teams[b + 3], teams[b], teams[b + 1], teams.decode_u16(b + 4), teams.decode_u16(b + 6)]
	for r in 4:
		var n := 6 if r < 2 else 7
		for i in n - 1:
			for j in range(i + 1, n):
				var a: Array = key.call(grid[r * 7 + i])
				var b: Array = key.call(grid[r * 7 + j])
				var swap: bool = b[0] > a[0] \
					or (b[0] == a[0] and b[1] < a[1]) \
					or (b[0] == a[0] and b[1] == a[1] and b[2] > a[2]) \
					or (b[0] == a[0] and b[1] == a[1] and b[2] == a[2] and b[3] > a[3]) \
					or (b[0] == a[0] and b[1] == a[1] and b[2] == a[2] and b[3] == a[3] and b[4] < a[4])
				if swap:
					var k := grid[r * 7 + i]
					grid[r * 7 + i] = grid[r * 7 + j]
					grid[r * 7 + j] = k
	return grid

const DIVISIONS := ["Pacific", "Central", "Northeast", "Atlantic"]      # the rows of DIVISION_TEAMS

## team_info_screen (0x38b4f), its results as the original's: mode 8 the team chosen, 0x10 [first,
## second], 1, 2 and 4 true when `pinfo` was changed (+0 the number of human teams); null for Esc.
## Mode 1 goes on until Done (at least one player), then asks who controls the league; 2 and 4 end
## with the team that was added or removed.
func team_info_screen(mode: int, title: String, pinfo: PackedByteArray) -> Variant:
	if mode & 0x18:
		var first := await _pick_player(title if mode == 8 else "Trade: the first team", pinfo)
		if mode == 8:
			return first if first >= 0 else null
		var second := await _pick_player("Trade: the second team", pinfo, [first]) if first >= 0 else -1
		return [first, second] if second >= 0 else null
	var work := pinfo.duplicate()      # TPI
	if mode == 4:
		var t := await _pick_player(title, work, league_leader(work), false)
		if t < 0 or not await _dismiss(work, t):
			return null
		LeagueSetup.clear_user(work, t)
	elif not await _add_players(mode, title, work):
		return null
	var count := LeagueSetup.controller_options(work).size()
	if mode == 1 and not await league_control_dialog(work, count):
		return null
	_team_info_confirm(work, pinfo, mode)
	work.encode_u16(0, count)
	for k in work.size():
		pinfo[k] = work[k]
	return true

## the team whose player controls the league (+0x19): he cannot leave it
static func league_leader(pinfo: PackedByteArray) -> Array:
	return range(League.pinfo_places(pinfo)).filter(func(t): return pinfo[0x20 + t * 0x1e + 0x17] == 1 and pinfo[0x20 + t * 0x1e + 0x19] != 0)

## one of the teams played by people, in the order of the standings; `closed` ones are shown but
## not to be chosen. The only one is taken at once unless `at_once` is off. -1 for Esc
func _pick_player(title: String, pinfo: PackedByteArray, closed: Array = [], at_once := true) -> int:
	var l: League = Session.league
	var order: Array = l.custom_standings().map(func(e): return e["team"]) if l.has_custom_schedule() else Array(grid_by_standings(l.file("TEAMS")))
	var teams := order.filter(func(t): return t != 99 and LeagueSetup.team_user(pinfo, t) != "")
	if at_once and closed.is_empty() and teams.size() == 1:
		return teams[0]
	var rows := teams.map(func(t): return MenuSheet.row(team_full_name(t), LeagueSetup.team_user(pinfo, t), "go", not t in closed))
	var sel := InGameScreens.step_row(rows, -1, 1)
	fe.sheet.begin()
	while true:
		fe.sheet.page({"photo": PhotoBg.GEM_HUB, "title": title, "rows": rows, "sel": sel, "w": 1000,
			"help": ["", "The computer plays the teams that are not in the list."],
			"hints": [["move", "Move"], ["confirm", "Choose"], ["special", "League settings"], ["escape", "Cancel"]]})
		var a: String = await fe.sheet.wait()
		if fe.sheet.pointed["row"] >= 0:
			sel = fe.sheet.pointed["row"]
		match a:
			"north", "south":
				sel = InGameScreens.step_row(rows, sel, -1 if a == "north" else 1)
			"special":
				await fe.settings.league_page("League settings", false)
			"confirm", "escape":
				await fe.sheet.keys_up()
				return teams[sel] if a == "confirm" and rows[sel]["enabled"] else -1
	return -1

## computer teams given to people, all teams by division. Mode 2 takes one; mode 1 goes on until
## Done. False for Esc
func _add_players(mode: int, title: String, pinfo: PackedByteArray) -> bool:
	var grid := Exe.bytes(League.DIVISION_TEAMS, 0x1c) if mode == 1 else grid_by_standings((Session.league as League).file("TEAMS"))
	var teams := []
	for r in 4:
		teams.append(Array(grid.slice(r * 7, r * 7 + 7)).filter(func(t): return t != 99))
	var col := 0
	var row := 0
	var sheet := fe.sheet
	sheet.begin()
	while true:
		sheet.page(players_page(mode, title, pinfo, teams, col, row))
		var a: String = await sheet.wait()
		var on := list_at(sheet)
		if not on.is_empty():
			col = on[0]
			row = on[1]
		match a:
			"north", "south":
				row = posmod(row + (-1 if a == "north" else 1), teams[col].size())
			"west", "east":
				col = posmod(col + (-1 if a == "west" else 1), 4)
				row = mini(row, teams[col].size() - 1)
			"special":
				await fe.settings.league_page("League settings", mode == 1)
			"start":
				if mode == 1 and not LeagueSetup.controller_options(pinfo).is_empty():
					await sheet.keys_up()
					return true
			"escape":
				await sheet.keys_up()
				return false
			"confirm":
				var t: int = teams[col][row]
				if LeagueSetup.team_user(pinfo, t) != "":
					await sheet.ask(["%s already plays %s." % [LeagueSetup.team_user(pinfo, t), team_name(t)]])
					continue
				var who := await _ask_player(pinfo, t, team_full_name(t))
				if not who.is_empty():
					LeagueSetup.assign_user(pinfo, t, who[0], who[1])
					if mode == 2:
						return true
	return false

func players_page(mode: int, title: String, pinfo: PackedByteArray, teams: Array, col: int, row: int) -> Dictionary:
	var lists := []
	for c in 4:
		lists.append({"x": 80 + c * 442, "w": 434, "head": DIVISIONS[c], "sel": row if c == col else -1,
			"rows": teams[c].map(func(t): return MenuSheet.row(team_name(t), LeagueSetup.team_user(pinfo, t)))})
	return {"photo": PhotoBg.GEM_SETUP, "title": title, "lists": lists, "paint": paint_lists,
		"hints": [["arrows", "Move"], ["confirm", "Give to a person"], ["special", "League settings"]]
			+ ([["start", "Done"]] if mode == 1 else []) + [["escape", "Cancel"]]}

## "Who plays <team>?" (Esc: none), a name no other human team has, then his password, which may be
## blank (Esc: back to the name): [name, password], [] for none. The password is seen while it is typed:
## it keeps friends on one computer from each other's teams, and the original asked for it twice
func _ask_player(pinfo: PackedByteArray, t: int, team: String) -> Array:
	var name := ""
	while true:
		name = await fe.text_entry_dialog("Who plays %s?" % team, 10, 4, true, name)
		if fe.entry_key == 0x1b:
			return []
		if LeagueSetup.name_taken(pinfo, name, t):
			await fe.sheet.ask(["That name is already used."])
			continue
		var pw := await fe.text_entry_dialog("Password for %s (may be blank)" % name, 10, 4)
		if fe.entry_key != 0x1b:
			return [name, pw]
	return []

## team_info_confirm (0x38386): the flags of the teams (+0x16, +0x18): 1 for the computer teams; a
## human team new in the league (mode 1: one the controller's dialog left at 2, mode 2: one that was
## not human before) is asked about when there is more than one human team: "Do you want to export
## <name> to a floppy disk?", Yes making it 2 (the team plays on another computer, its databases
## carried on a disk). The disk exchange of the original is not ported: the team stays here (1).
func _team_info_confirm(work: PackedByteArray, old: PackedByteArray, mode: int) -> void:
	for t in League.pinfo_places(work):
		var e := 0x20 + t * 0x1e
		var fresh := (mode & 1 and work[e + 0x17] == 1 and work[e + 0x18] == 2) \
			or (mode & 2 and work[e + 0x17] == 1 and old[e + 0x17] == 0)
		if fresh or work[e + 0x17] == 0:
			work[e + 0x18] = 1
			work[e + 0x16] = 1

## password_prompt (0x3a395): the password of a team's player (shown as dots; Esc gives up), three
## tries; true when it was right, and at once when he has none
func password_prompt(l: League, t: int) -> bool:
	return await _password_prompt_in(l.pinfo, t)

func _password_prompt_in(pinfo: PackedByteArray, t: int) -> bool:
	var e := 0x20 + t * 0x1e
	return await _ask_password("Password for %s" % Database.cstring(pinfo, e, 11), League.password_text(pinfo, e + 0xb, t))

## master_password_prompt (0x3a49e): the master password (PINFO.DB +0x15) from the controlling
## team's player (+2)
func master_password_prompt(l: League) -> bool:
	var t := l.pinfo.decode_u16(2)
	return await _ask_password("Master password of %s" % Database.cstring(l.pinfo, 0x20 + t * 0x1e, 11), League.password_text(l.pinfo, 0x15, t))

func _ask_password(prompt: String, right: String) -> bool:
	if right == "":
		return true
	for k in 3:
		var pw := await fe.text_entry_dialog(prompt, 10, 6)
		if fe.entry_key == 0x1b:
			return false
		if pw == right:
			return true
		await fe.sheet.ask(["That is not the password."])
	return false

## league_control_dialog (0x380e9): who controls the league (the human players by name in a list
## when there is more than one human team), his team's flags (+0x18, +0x19), the master password, which
## may be blank (_ask_player has why it is seen and asked once), kept scrambled with his team (+0x15); PINFO.DB +2 the
## controlling team, +4, +6 and +0x13 cleared. False when Esc left it (nothing was stored).
func league_control_dialog(pinfo: PackedByteArray, count: int) -> bool:
	var teams := range(League.pinfo_places(pinfo)).filter(func(t): return pinfo[0x20 + t * 0x1e + 0x17] == 1)
	if teams.is_empty():
		return true
	var names := teams.map(func(t): return Database.cstring(pinfo, 0x20 + t * 0x1e, 11))
	var k := 0
	if count > 1:
		k = await fe.sheet.choose("Who controls the league?", names)
		if k < 0:
			return false
	var t: int = teams[k]
	var e := 0x20 + t * 0x1e
	var pw := await fe.text_entry_dialog("Password for the league's settings (may be blank)", 10, 4)
	if fe.entry_key == 0x1b:
		return false
	pinfo[e + 0x18] = 1
	pinfo[e + 0x19] = 1
	pinfo.encode_u16(2, t)
	League.password_store(pinfo, 0x15, t, pw)
	pinfo.encode_u16(0x13, 0)
	pinfo.encode_u16(4, 0)
	pinfo[6] = 0
	return true

# ---------------------------------------------------------------------------------------------
# Open ... (league_select_screen 0x2b944): the saved games, play-off series and leagues
# ---------------------------------------------------------------------------------------------

## league_select_screen: the dialog (SelectDialog: scan_league_dirs' NAME.NHL saved exhibition games,
## NAME.PO play-off series and NAME.LP leagues, 32 of each at most) over the screen, given back
## afterwards; Open continues the saved game, opens the series (its tree) or the league
func league_select_screen() -> int:
	var dlg := SelectDialog.new(fe, false)
	var kinds := [SaveGame.list_saves(), League.list_leagues(".PO"), League.list_leagues(".LP")]
	for k in 3:
		var names: Array = Array(kinds[k]).slice(0, 0x20)
		if not names.is_empty():
			dlg.lists[k] = SelectDialog.make_list(names)
	var behind := scr.grab(0xa, 0x13, 0xee, 0xc6)
	var chosen := [-1, ""]
	var on_open := func(kind: int, name: String) -> int:
		chosen[0] = kind
		chosen[1] = name
		return 1
	var r := await dlg.run(on_open, _league_name_prompt)
	scr.put(behind)
	if r == 0:
		return 0
	var name: String = chosen[1]
	match chosen[0]:
		0:
			await fe.games.continue_exhibition(name)
			return 2
		1, 2:
			var l := League.open(name, ".PO" if chosen[0] == 1 else ".LP")
			if l == null:
				await fe.message_dialog(["Error while reading the league!"])
				return 0
			await tell_missing_packs(l)
			if chosen[0] == 1:
				open_series(l)
				return await playoff_tree_screen()
			open_league(l)
			if LeagueHub.hub_route(l) == "hub":
				return await hub.custom_hub()
			return await league_calendar_screen()
	return 0

## league_name_prompt (0x2ce29): "Confirm Deletion of the" / "Exhibition Game Called:" ("Play-Off
## Series Called:", "League Called:") / the name, NO / YES; the directory deleted (the open league or
## series closed first) or the saved game's file
func _league_name_prompt(kind: int, name: String) -> bool:
	var what: String = ["Exhibition Game Called:", "Playoff Series Called:", "League Called:"][kind]
	return await fe.message_dialog_buttons(["Confirm Deletion of the", what, name], FrontEnd.buttons_at(0xd2b38, 2)) == 1 and delete_save(kind, name)

## a saved game (kind 0), play-off series or league deleted, the open league or series closed
## first; false when there was none
func delete_save(kind: int, name: String) -> bool:
	if kind == 0:
		var path := SaveGame.saves_dir().path_join(name + ".NHL")
		if not FileAccess.file_exists(path):
			return false
		DirAccess.remove_absolute(path)
		return true
	var ext: String = [".NHL", ".PO", ".LP"][kind]
	var dir := League.root().path_join(name + ext)
	if not DirAccess.dir_exists_absolute(dir):
		return false
	if Session.league_dir.to_upper() == (name + ext).to_upper():
		if kind == 2:
			activate_league_menus(false)
		else:
			for a in [0xce56f, 0xce58f, 0xce5af]:
				Menus.at(a).cb = ""
		Session.league = null
		Session.league_dir = ""
	# league/play-off directories carry sidecar subdirectories (STATS/, SUMMARY/);
	# DirAccess.remove_absolute silently refuses non-empty directories, so recurse.
	League._remove_tree(dir)
	return true

## Export Databases ... (league_select_team: a team's files for its player on another computer)
func league_select_team() -> int:
	await fe.message_dialog(["All human teams of this league", "play on this computer."])
	return 0

# ---------------------------------------------------------------------------------------------
# Next League Game ... (league_calendar_screen / league_calendar_flow)
# ---------------------------------------------------------------------------------------------

## Configure the controller/profile and per-team stances for a league match.
## Both the hub (Play Next Match) and the legacy calendar/tree use this, so a
## league match no longer falls back to environment defaults just because its
## launch path predates the per-team settings. `team` is the human controller;
## the other side is CPU. Returns the match opts for FrontEnd.play_game.
static func prepare_league_match(l: League, team: int, home: int, away: int) -> Dictionary:
	var side := 0 if home == team else 1
	var other := away if side == 0 else home
	var mine := League.team_setting(l, team)
	var theirs := League.team_setting(l, other)
	Session.p1_team = team
	Session.p1_side = side
	Session.p1_device = 8
	var wanted := str(mine.get("ctl", ""))
	var profiles := ControllerProfiles.names(ControllerProfiles.load_all())
	if wanted == "" or not profiles.has(wanted):
		wanted = profiles[0] if not profiles.is_empty() else ""
	Session.p1_profile = wanted
	FrontMenu.apply_side_profile(wanted, 0)
	Session.p2_team = other
	Session.p2_side = 1 - side
	Session.p2_device = 0x10
	Session.p2_profile = ""
	return League.match_opts(
		mine if side == 0 else theirs,
		theirs if side == 0 else mine).merged(team_looks(l, home, away), true)

## where the kits, the logos and the faces of two teams of the league come from, for the match: a
## mixed league keeps the roster set that each of its teams came from
static func team_looks(l: League, home: int, away: int) -> Dictionary:
	var h := RosterSets.source_team(l, home)
	var a := RosterSets.source_team(l, away)
	return {"set_home": int(h["set"]), "set_away": int(a["set"]),
		"evo_home": RosterSets.is_generated_index(int(h["set"])), "evo_away": RosterSets.is_generated_index(int(a["set"])),
		"appearance_home": int(h["idx"]), "appearance_away": int(a["idx"])}

## the settings of a league in the session while its pages are open; give_back() with the result
static func take_settings(l: League) -> Dictionary:
	var keep := {"session": Session.save_block(), "match": MatchSettings.snapshot(),
		"lines": Session.line_override.duplicate(), "scratches": Session.scratches.duplicate()}
	if l.game_set.size() >= Session.SETTINGS_SIZE:
		Session.apply_block(l.game_set)
	Session.league_dir = l.dir.get_file()        # (the block may know another; the settings are kept by it)
	var b := l.game_set                # (the leagues of older versions keep fewer of them)
	if b.size() >= 0x78:
		MatchSettings.line_auto = b[0x75] != 0
		MatchSettings.camera = MatchSettings.camera_clamped(b[0x76])
		MatchSettings.over_glass_shots = l.over_glass_shots()
		MatchSettings.goalie_rebounds = l.goalie_rebounds()
	if b.size() >= 0x79:
		MatchSettings.goalie_envelope = clampi(b[0x78], 0, 2)
	if b.size() >= 0x7a:
		MatchSettings.shot_power = clampi(b[0x79], 0, 2)
	if b.size() >= 0x7b:
		MatchSettings.speed = clampi(b[0x7a], 0, 2)
	if b.size() >= 0x7c:
		MatchSettings.pass_speed = clampi(b[0x7b], 0, 1)
	return keep

static func give_back(keep: Dictionary) -> void:
	Session.apply_block(keep["session"])
	MatchSettings.restore(keep["match"])
	Session.line_override = keep["lines"]
	Session.scratches = keep["scratches"]

## the team to play (the only human team, else one of them), its password; then the calendar until
## it is left: the game chosen is played and recorded, the other games of its date simulated
func league_calendar_screen() -> int:
	var l: League = Session.league
	if l == null:
		return 0
	if LeagueHub.hub_route(l) == "hub":
		return await hub.custom_hub()
	if l.humans().is_empty():
		await fe.message_dialog(["This league has no human teams."])
		return 2
	var keep := take_settings(l)
	Session.mode = 2
	fe.sheet.page({"photo": PhotoBg.GEM_HUB, "title": '"%s" league' % l.name})
	var team = await team_info_screen(8, "Which team do you play with?", l.pinfo)
	if team != null and await password_prompt(l, team):
		Session.league_team = team
		fe.set_hub_title(2)
		await _continue_saved(l, team)
		while true:
			var index := await calendar_screen(team)
			if index < 0:
				break
			await _play(l, team, index)
			await saved(l)
		save_league_setup(l)
		await saved(l)
	fe.sheet.close()
	give_back(keep)
	Session.mode = 0
	fe.set_hub_title(0)
	return 2

## a game of the league or the series: the scouting report (which can be left again), the match, its
## result and what follows from it
func _play(l: League, team: int, index: int) -> void:
	var how := await saved_choice(l, index)
	if how == CANCEL:
		return
	if how == CONTINUE:
		await _continue(l, team)
		return
	var rec := l.game(index)
	Session.home_team = rec[2]
	Session.away_team = rec[3]
	Session.game_number = index
	if index < l.season_games():
		Session.option_flags |= 0x200
	else:
		Session.option_flags &= ~0x200
	var opts := prepare_league_match(l, team, rec[2], rec[3])
	var db := RosterSets.league_database(l)
	if await fe.games.scouting_report_screen(rec[2], rec[3]) == 4:
		return
	fe.sheet.close()
	if await record(l, index, await fe.play_game(db, {}, opts), team) and l.season_over:
		await awards_screen()

## The game that has been played into the league (League.record_match), and what was saved of it away.
## True when it was recorded
func record(l: League, index: int, played: int, team: int) -> bool:
	var done := false
	if League.match_completed(played, fe.last_sim):
		await _busy(["Updating the schedule."])
		done = l.record_match(index, played, fe.last_sim, team)
		fe.stats.forget_files()
		await saved(l)
		if done and not l.unsaved:
			saved_index(l)
	fe.last_sim = null
	return done

## snapshot the session block back into the league, keeping the creation-time
## setup trailer (see League.save_league_setup)
static func save_league_setup(l: League) -> void:
	League.save_league_setup(l, Session.save_block())

## The game of the league that was left half-way (GAME.SAV, one of them): its number in the schedule,
## -1 for none. The file goes when its game has its result, not before; one that cannot be read stays
static func saved_index(l: League) -> int:
	var path := l.dir.path_join("GAME.SAV")
	var data := SaveGame.read(path) if FileAccess.file_exists(path) else {}
	var index: int = data.get("index", -1)
	if index < 0 or index >= l.all_games() or not SaveGame.problem(data).is_empty():
		return -1
	if League.played(l.game(index)):
		DirAccess.remove_absolute(path)
		return -1
	return index

enum { ANEW, CONTINUE, CANCEL }

## the game `index` is to be played: from the start, or on from where it was saved?
func saved_choice(l: League, index: int) -> int:
	if saved_index(l) != index:
		return ANEW
	var a := await fe.message_dialog(["This game was saved half-way."], ["Continue it", "Start it again", "Cancel"])
	return [CONTINUE, ANEW, CANCEL][a] if a >= 0 else CANCEL

## The league is opened (league_calendar_screen: a saved game is continued first; here the player may
## leave it for later). True when it was played to its end and the season with it
func _continue_saved(l: League, team := -1) -> bool:
	var path := l.dir.path_join("GAME.SAV")
	if not FileAccess.file_exists(path):
		return false
	if saved_index(l) < 0:
		if FileAccess.file_exists(path):
			var why := SaveGame.problem(SaveGame.read(path))
			await fe.message_dialog(why if not why.is_empty() else ["This saved game cannot be read.", "It has been kept."])
		return false
	if await fe.message_dialog(["A game of this league was saved half-way."], ["Continue it", "Not now"]) != 0:
		return false
	return await _continue(l, team)

## GAME.SAV played on and recorded like any game
func _continue(l: League, team: int) -> bool:
	var index := saved_index(l)
	var data := SaveGame.read(l.dir.path_join("GAME.SAV"))
	if index >= l.season_games():
		# (saved before 2026-12-31 a playoff game of a custom league had the season's rule for ties)
		data["settings"].encode_u32(0x59, data["settings"].decode_u32(0x59) & ~0x200)
		data["sim"]["settings2"] = int(data["sim"].get("settings2", 0x79)) & ~2
	var keep := Session.save_block()
	var db := RosterSets.league_database(l)
	fe.sheet.close()
	var rec := l.game(index)
	var played := await fe.games.continue_saved(data, db, team_looks(l, rec[2], rec[3]))
	Session.apply_block(keep)
	var over := await record(l, index, played, team) and l.season_over
	if over and LeagueHub.hub_route(l) != "hub":
		await awards_screen()
	return over

# ---------------------------------------------------------------------------------------------
# the calendar (calendar_screen, calendar_draw_games) with what its menu bar and the League Manager
# offered
# ---------------------------------------------------------------------------------------------

const MONTHS := ["January", "February", "March", "April", "May", "June", "July", "August", "September",
	"October", "November", "December"]
const HOME_COLOR := Color(0.80, 0.16, 0.18)
const AWAY_COLOR := Color(0.20, 0.38, 0.86)

## what a row of the calendar's and the bracket's menu does, beside its name
const ABOUT := {
	"play": "Left and right take another game that has not been played.",
	"team": "The controller, the cursor, the goalie and the other settings of the team in its games.",
	"trade": "Two teams that people play change players with each other.",
	"add": "Somebody new plays a team that the computer has played.",
	"remove": "A person leaves the league and the computer plays the team.",
	"highlights": "The highlights saved from the games.",
	"settings": "The rules, the length of the periods and of a playoff series.",
}

## the games of a team that have a date: [index, record]
static func team_games(l: League, team: int) -> Array:
	var out := []
	for i in League.ALL_GAMES:
		var rec := l.game(i)
		if (rec[2] == team or rec[3] == team) and rec[0] != 0xff and rec[1] != 0xff:
			out.append([i, rec])
	return out

## The games that can be chosen: those not played yet, of the play-offs only the next one
static func open_games(games: Array) -> Array:
	var left := games.filter(func(g): return not League.played(g[1]))
	return left.filter(func(g): return g[0] < League.SEASON_GAMES or g[0] == left[0][0])

## the month before or after (the season runs from October to June)
static func step_month(month: int, dir: int) -> int:
	return (clampi((month + 3) % 12 + dir, 0, 8) + 9) % 12

## calendar_screen: the month of the next game and the menu beside it. A game is chosen on the Play
## row or by a click on its day, a second click plays it. Returns the game's index, -1 to leave.
func calendar_screen(team: int) -> int:
	var l: League = Session.league
	var games := team_games(l, team)
	var left := open_games(games)
	var pick := 0                      # of `left`
	var month := -1
	if left.is_empty():
		var last := l.game(maxi(l.games_played() - 1, 0))
		month = (last[0] - 1) if last[0] != 0xff else 3
	else:
		month = left[0][1][0] - 1
	var sel := 0
	var sheet := fe.sheet
	fe.play_loop("calendar")
	sheet.begin()
	while true:
		var game: int = left[pick][0] if not left.is_empty() else -1
		var p := calendar_page(l, team, games, game, month, sel)
		sheet.page(p)
		var a: String = await sheet.wait()
		if sheet.pointed["row"] >= 0:
			sel = sheet.pointed["row"]
		var day: Variant = sheet.pointed["own"]
		if day is Dictionary:
			if ui.keys.is_empty():
				continue               # (only the pointer on it)
			ui.keys.clear()
			sel = 0
			if day["b"] == game:
				a = "confirm"
			else:
				pick = left.find_custom(func(g): return g[0] == day["b"])
		match a:
			"north", "south":
				sel = InGameScreens.step_row(p["rows"], sel, -1 if a == "north" else 1)
			"prev", "next":
				month = step_month(month, -1 if a == "prev" else 1)
			"west", "east":
				if sel == 0 and not left.is_empty():
					pick = clampi(pick + (-1 if a == "west" else 1), 0, left.size() - 1)
					month = left[pick][1][0] - 1
			"escape":
				await fe.leave_screen(100)
				return -1
			"confirm":
				match p["rows"][sel]["act"]:
					"play":
						if game >= 0:
							await fe.leave_screen(100)
							return game
					"stats":
						await _statistics()
					"team":
						await hub.custom_team_settings_page(l, team)
					"trade":
						await league_trade_players()
					"add":
						await league_add_team()
					"remove":
						await league_remove_team()
					"highlights":
						await highlights_flow()
					"settings":
						await fe.settings.league_page("League settings", false, master_password_prompt.bind(l))
					"back":
						await fe.leave_screen(100)
						return -1
				sheet.begin()
	return -1

static func act_row(act: String, label: String, value := "", kind := "go", enabled := true) -> Dictionary:
	return MenuSheet.row(label, value, kind, enabled).merged({"act": act})

func calendar_page(l: League, team: int, games: Array, game: int, month: int, sel: int) -> Dictionary:
	var next := "No games left"
	if game >= 0:
		var r := l.game(game)
		next = "%s %d %s" % [MONTHS[r[0] - 1].left(3), r[1], "vs %s" % team_name(r[3]) if r[2] == team else "at %s" % team_name(r[2])]
	var rows := [act_row("play", "Play", next, "value", game >= 0), act_row("stats", "Statistics"),
		act_row("team", "Team settings"), act_row("trade", "Trade players"), act_row("add", "Give a team to a person"),
		act_row("remove", "Give a team to the computer"), act_row("highlights", "Highlights"),
		act_row("settings", "League settings"), act_row("back", "Main menu")]
	return {"photo": PhotoBg.GEM_HUB, "title": '"%s" league: %s' % [l.name, team_full_name(team)], "rows": rows, "sel": sel, "w": 640,
		"about": ABOUT.get(rows[sel]["act"], ""), "month": month, "days": month_days(l, team, games, game, month), "paint": _paint_month,
		"hints": [["move", "Move"]] + ([["change", "Another game"]] if sel == 0 else []) + [["page", "Month"],
			["confirm", "Play" if sel == 0 else "Choose"], ["escape", "Main menu"]]}

## the days of a month: [the day, the place in the week, the game's index (-1 none or not to be
## chosen), against whom, at home, the result, chosen, whose logo and of which set]
func month_days(l: League, team: int, games: Array, game: int, month: int) -> Array:
	var on := {}
	for g in games:
		if g[1][0] == month + 1:
			on[int(g[1][1])] = g
	var free := open_games(games).map(func(g): return g[0])
	var out := []
	for d in range(1, Exe.u8(MONTH_LENGTH + month) + 1):
		var place := Exe.u8(FIRST_WEEKDAY + month) + d - 1
		if not on.has(d):
			out.append([d, place, -1, "", false, "", false, {}])
			continue
		var i: int = on[d][0]
		var r: PackedByteArray = on[d][1]
		var home := r[2] == team
		var result := ""
		if League.played(r):
			var mine := r[4] if home else r[5]
			var theirs := r[5] if home else r[4]
			result = "%s %d-%d" % ["Won" if mine > theirs else ("Lost" if mine < theirs else "Tied"), mine, theirs]
		var other := r[3] if home else r[2]
		out.append([d, place, i if i in free else -1, team_name(other), home, result, i == game, RosterSets.source_team(l, other)])
	return out

static func _paint_month(on: MenuSheet) -> void:
	const LEFT := 784
	const W := 149
	const H := 118
	var p := on._page
	var month: int = p["month"]
	on._rect(LEFT - 16, MenuPaint.TOP - 16, 7 * W + 32, 6 * H + 108, MenuPaint.PANEL)
	on._text("%s %d" % [MONTHS[month], 1994 if month < 9 else 1993], LEFT + 4, MenuPaint.TOP - 4, MenuView.WHITE, MenuPaint.BIG)
	var x := LEFT + 7 * W - 330
	for k in 2:
		on._rect(x, MenuPaint.TOP + 12, 26, 14, [HOME_COLOR, AWAY_COLOR][k])
		on._text(["At home", "Away"][k], x + 36, MenuPaint.TOP + 6, MenuPaint.SOFT, MenuPaint.SMALL)
		x += 180
	for d: Array in p["days"]:
		x = LEFT + (d[1] % 7) * W
		var y: int = MenuPaint.TOP + 56 + (d[1] / 7) * H
		var chosen: bool = d[6]
		var game: bool = d[3] != ""
		on._rect(x + 2, y + 2, W - 4, H - 4, MenuView.PAPER if chosen else Color(1, 1, 1, 0.10 if game else 0.03))
		var ink := MenuView.INK if chosen else (MenuView.WHITE if game else MenuView.DIM)
		on._text(str(d[0]), x + 10, y + 12, ink, MenuPaint.SMALL)
		if not game:
			continue
		on._rect(x + 2, y + 2, W - 4, 6, HOME_COLOR if d[4] else AWAY_COLOR)
		on._draw_logo(int(d[7]["idx"]), int(d[7]["set"]), not chosen, Vector2(x + W - 46, y + 46), 0.36)
		on._text(d[5], x + 8, y + 48, ink if chosen else MenuPaint.SOFT, 1.05)
		on._text(on.v.elide_text(d[3], W - 10, 1.0), x + 7, y + H - 31, ink, 1.0)
		if d[2] >= 0:
			on._hit(x, y, W, H, "day", d[2])
	if p["about"] != "":
		var top: int = MenuPaint.TOP + p["rows"].size() * MenuSheet.ROW + 32
		on._rect(MenuPaint.X - 16, top, 672, 126, MenuPaint.PANEL)
		on._wrapped(p["about"], MenuPaint.X + 20, top + 14, 610, MenuPaint.SOFT, MenuPaint.SMALL)

## the statistics (StatsScreens): what they are sorted by and of which season is chosen on their pages
func _statistics() -> void:
	var k := 0
	while k >= 0:
		k = await fe.sheet.choose("Statistics", ["Standings", "Teams", "Players", "Goalies"], PackedByteArray(), k)
		match k:
			0:
				await fe.stats.hub_stats()
			1:
				await fe.stats.team_stats_scoring()
			2:
				await fe.stats.leaders_points()
			3:
				await fe.stats.leaders_gaa()

# ---------------------------------------------------------------------------------------------
# the awards after the play-offs (awards_screen 0x13320, AwardsScreen.gd)
# ---------------------------------------------------------------------------------------------

func awards_screen() -> void:
	var l: League = Session.league
	fe.sheet.close()
	await AwardsScreen.new(fe).run(l.file("TEAMS"), l.file("KEY"), l.file("SEASON"))

# ---------------------------------------------------------------------------------------------
# the League Manager (unk_ce64f)
# ---------------------------------------------------------------------------------------------

## the merges of the original bring the results of the human teams' copies together and simulate
## the games of the computer teams; here the results are in the league's files already: the
## games up to the last one played are simulated
func _update() -> int:
	var l: League = Session.league
	if l == null:
		return 0
	fe.message_show(["Updating the schedule."])
	await fe.get_tree().process_frame
	l.play_day(l.games_played(), -1, 7)
	l.save()
	fe.stats.forget_files()
	fe.restore_dialog_background()
	await saved(l)
	if l.season_over:
		await awards_screen()
		return 2
	return 0

func league_merge_files() -> int:
	return await _update()

func league_merge_update_teams() -> int:
	return await _update()

func league_update_team_databases() -> int:
	return await _update()

func league_rebuild_databases() -> int:
	return await _update()

## Add Team to League (select_human_team_dialog 0x408f9): a computer team for somebody new
func league_add_team() -> int:
	var l: League = Session.league
	if l == null:
		return 0
	if l.humans().size() >= 26:
		await fe.message_dialog(["People play all the teams already."])
		return 0
	if await team_info_screen(2, "Which team to a person?", l.pinfo) != null:
		l.save()
		await saved(l)
	return 2

## Remove Team From League (select_human_control_dialog 0x40c29): a team back to the computer; the
## last one stays
func league_remove_team() -> int:
	var l: League = Session.league
	if l == null:
		return 0
	if l.humans().size() <= 1:
		await fe.message_dialog(["Only one team of this league", "is played by a person."])
		return 0
	if await team_info_screen(4, "Which team to the computer?", l.pinfo) != null:
		l.save()
		await saved(l)
	return 2

## Change League Play Settings of the desk (league_change_play_settings 0x332f8): the league's
## settings after the master password (league_settings_flow 0x40f4e)
func league_change_play_settings() -> int:
	var l: League = Session.league
	if l != null and await master_password_prompt(l):
		await _settings_of(l, 2, "League settings")
	return 0

## Play-Off Settings ... of the desk with a series open (league_settings_screen 0x7a29c)
func league_settings_screen() -> int:
	if Session.league != null:
		await _settings_of(Session.league, 1, "Playoff settings")
	return 0

func _settings_of(l: League, mode: int, title: String) -> void:
	var keep := take_settings(l)
	Session.mode = mode
	await fe.settings.league_page(title, true, Callable(), series_game(l))
	await saved(l)
	fe.sheet.close()
	give_back(keep)
	Session.mode = 0

## dword_d29fb: the game of the series to be played next (the play-off games played, modulo 7)
static func series_game(l: League) -> int:
	return maxi(l.games_played() - League.SEASON_GAMES, 0) % 7

## Trade Players ... (league_trade_players 0x33523 -> statistics_menu 0x40183): no saved game waiting,
## before the trading deadline (the next game's date: March 22nd; April on; the play-offs), more than
## one human team; two of them chosen (team_info_screen), their passwords, the trade screen
## (TradeScreen), the trade written (team_edit_screen: Trade.edit, the number dialogs) and both teams'
## line editors. (The original also wants the league's databases merged; here there is one copy.)
func league_trade_players() -> int:
	var l: League = Session.league
	if l == null:
		return 0
	if saved_index(l) >= 0:
		await fe.message_dialog(["Play the saved game of the league first."])
		return 0
	var gp := l.games_played()
	var deadline := gp >= 0x444
	if gp < 0x4ad:
		var g := l.game(gp)
		deadline = (g[0] == 3 and g[1] >= 0x16) or (g[0] > 3 and g[0] < 10) or gp >= 0x444
	if deadline:
		await fe.message_dialog(["The trading deadline has passed."])
		return 0
	if l.humans().size() == 1:
		await fe.message_dialog(["Only one team of this league", "is played by a person. A trade needs two."])
		return 0
	var picks = await team_info_screen(0x10, "", l.pinfo)
	if picks == null:
		return 0
	if not await password_prompt(l, picks[0]) or not await password_prompt(l, picks[1]):
		return 0
	var shirts = await TradeScreen.new(fe).run(l.file("TEAMS"), l.file("KEY"), picks[0], picks[1])
	if shirts == null:
		return 0
	var err := await _trade(l, picks[0], picks[1], shirts)
	if err != 0:
		await fe.message_dialog(["The trade did not succeed."])
	return 0

## team_edit_screen: the trade into the league's files (the number dialogs asked), then the lines of
## both teams, where the new players have their places
func _trade(l: League, a: int, b: int, shirts: PackedByteArray) -> int:
	var answer := func(side: int, slot: int, keys: Array) -> int:
		var k: PackedByteArray = keys[slot]
		await fe.message_dialog(["Number %d is already used in %s." % [k[1], team_name(a if side == 0 else b)]])
		return await fe.number_entry_dialog("New number for %s %s" % [Trade._cstr(k, 3), Trade._cstr(k, 0x13)], 2, 1, 99)
	var r: Array = await Trade.edit(l.file("TEAMS").duplicate(), l.file("KEY").duplicate(), a, b, shirts, answer)
	var f: Trade.Files = r[2]
	if f != null:
		l.files["TEAMS"] = f.teams.data
		l.files["KEY"] = f.key.data
		l.save()
		await saved(l)
		fe.stats.forget_files()
	if r[0] == 0 and r[1]:
		for t in [a, b]:
			await hub.custom_edit_lines(l, t)
	return r[0]

## Central Registry ... (menu_central_registry 0x6be95: the editor of the game's current databases)
func menu_central_registry() -> int:
	return await Registry.new(fe).run()

func league_hilights() -> int:
	return await highlights_flow()

# ---------------------------------------------------------------------------------------------
# the highlights reels (league_highlights_flow 0x80075, highlights_screen 0x7fcf8)
# ---------------------------------------------------------------------------------------------

## league_highlights_flow: a team with a reel, one of its highlights, read and replayed
## (highlights_play); -1 when there is none or the read fails
func highlights_flow() -> int:
	var l: League = Session.league
	if l == null:
		return -1
	var pick := await highlights_screen(l.dir)
	if pick.is_empty():
		return -1
	var f := FileAccess.open(pick[0], FileAccess.READ)
	if f == null:
		return -1
	f.seek(pick[1] * HighlightReel.RECORD)
	var rec := f.get_buffer(HighlightReel.RECORD)
	f.close()
	if rec.size() != HighlightReel.RECORD:
		return -1
	fe.sheet.close()
	await fe.play_saved_highlight(rec)
	return 0

## highlights_screen: the teams that have a reel (TEAM.HI in the league's directory; their order by
## team, qsort with cmp_ints) by city in a list, a word when there is none; then the
## chosen team's highlights by date, teams, period and time (format_save_description). Returns
## [the reel's path, the highlight], [] when there is none.
func highlights_screen(dir: String) -> Array:
	var teams := []
	var d := DirAccess.open(dir)
	if d != null:
		for n in d.get_files():
			if n.to_upper().ends_with(".HI"):
				teams.append(HighlightReel.team_of_file(n))
	if teams.is_empty():
		await fe.message_dialog(["There are no highlights yet."])
		return []
	Clib.qsort(teams, func(a: int, b: int) -> int: return 1 if a > b else (-1 if a < b else 0))
	var names := teams.map(func(t: int) -> String: return Exe.str_ptr(HighlightReel.CITY_NAMES + t * 4))
	var k := await fe.listbox_dialog(names, "Highlights: which team?")
	if k < 0:
		return []
	var path := dir.path_join(HighlightReel.abbrev(teams[k]) + ".HI")
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return []
	var n := f.get_length() / HighlightReel.RECORD
	var descs := []
	for i in n:
		f.seek(i * HighlightReel.RECORD)
		var h := f.get_buffer(0x4c)
		if h.size() != 0x4c:
			break
		descs.append(HighlightReel.describe(h))
	f.close()
	if descs.is_empty():
		return []
	var h := await fe.listbox_dialog(descs, "Which highlight?")
	return [path, h] if h >= 0 else []

func league_import_databases() -> int:
	await fe.message_dialog(["All human teams of this league", "play on this computer."])
	return 0

# ---------------------------------------------------------------------------------------------
# New Play-Off Series ... (stanley_cup_tree_screen) and the series with its bracket
# (playoff_tree_screen, playoff_bracket_screen 0x8a652)
# ---------------------------------------------------------------------------------------------

## stanley_cup_tree_screen (0x8669e): the name (NAME.PO), an old series of the name replaced, the
## databases (current or original), the two teams with the settings (settings_playoff's defaults); the
## bracket is seeded (cup_tree_seed_bracket), the files are written and the series is open
func stanley_cup_tree_screen() -> int:
	var keep := Session.save_block()
	Session.mode = 1
	Session.option_flags = (Session.option_flags & 0x8000) | 0x79ff
	_first_teams()
	var before = Session.league
	Session.league = null              # (the settings asked are the new series')
	var l := await _new_series()
	Session.apply_block(keep)
	if l == null:
		Session.league = before
		fe.sheet.close()
		return 2
	open_series(l)
	return await playoff_tree_screen()

func _new_series() -> League:
	fe.sheet.page({"photo": PhotoBg.GEM_SETUP, "title": "New playoffs"})
	var name := (await fe.text_entry_dialog("Name of the new playoffs", 8, 5, true, free_name("CUP", ".PO"))).to_upper()
	if fe.entry_key == 0x1b or name == "":
		return null
	if League.list_leagues(".PO").has(name):
		if await fe.sheet.ask(["There are already playoffs with that name.", "Replace them when the new ones are ready?"], ["No", "Yes"]) != 1:
			return null
	var org := await _ask_database()
	if org < 0:
		return null
	var src := sources(use_org_for_choice(org))
	if not await _series_setup(name, src):
		return null
	await _busy(["Setting up the playoffs."])
	var l := League.create_series(name, src, Session.save_block(), Session.home_team, Session.away_team)
	return l if await _made(l) else null

## the two teams played by people and the settings; the teams' databases are `src`. False for Esc
func _series_setup(name: String, src: Dictionary) -> bool:
	var teams := FrontMenu.team_list(Database.open(src["TEAMS"], src["KEY"], src["ATT"])).filter(func(t): return int(t[0]) < 26)
	var ids := teams.map(func(t): return int(t[0]))
	var pick := [ids.find(Session.home_team), ids.find(Session.away_team)]
	var untouched := hash([pick, Session.option_flags])
	var sheet := fe.sheet
	var sel := 0
	sheet.begin()
	while true:
		sheet.page(series_page(name, teams, pick, sel))
		var a: String = await sheet.wait()
		if sheet.pointed["row"] >= 0:
			sel = sheet.pointed["row"]
		if a in ["north", "south"]:
			sel = posmod(sel + (-1 if a == "north" else 1), 4)
		elif sel < 2 and a in ["west", "east", "confirm"]:
			# the other team is passed over: a team does not play itself
			for k in 2 if posmod(pick[sel] + (-1 if a == "west" else 1), teams.size()) == pick[1 - sel] else 1:
				pick[sel] = posmod(pick[sel] + (-1 if a == "west" else 1), teams.size())
		elif sel == 2 and a == "confirm":
			await fe.settings.league_page("Playoff settings", true)
			sheet.begin()
		elif a == "start" or a == "confirm" and sel == 3:
			Session.home_team = ids[pick[0]]
			Session.away_team = ids[pick[1]]
			if Session.p1_team >= 0:
				Session.p1_team = Session.home_team
			await sheet.keys_up()
			return true
		elif a == "escape" and (hash([pick, Session.option_flags]) == untouched or await _throw_away("playoffs")):
			await sheet.keys_up()
			return false
	return false

func series_page(name: String, teams: Array, pick: Array, sel: int) -> Dictionary:
	var same: bool = League.conference(int(teams[pick[0]][0])) == League.conference(int(teams[pick[1]][0]))
	return {"photo": PhotoBg.GEM_SETUP, "title": "New playoffs: %s" % name, "sel": sel,
		"rows": [MenuSheet.row("Your team", str(teams[pick[0]][1]), "value"), MenuSheet.row("Against", str(teams[pick[1]][1]), "value"),
			MenuSheet.row("Settings"), MenuSheet.row("Start the playoffs", "", "start")],
		"help": ["", "Both teams are in the same conference: they meet before the final." if same
			else "The teams are in different conferences: they meet in the final. The computer plays the rounds before it."],
		"hints": [["move", "Move"], ["change", "Team"], ["confirm", "Choose"], ["start", "Start"], ["escape", "Cancel"]]}

## Tells which roster packs the teams of a league or series come from, when they are not here. It has its own
## copy of the players, so it can go on.
func tell_missing_packs(l: League) -> void:
	var names := RosterSets.missing_packs(l)
	if not names.is_empty():
		await fe.message_dialog(["Not installed: the roster pack %s." % names[0] if names.size() == 1 else "These roster packs are not installed:"]
			+ (Array(names) if names.size() > 1 else [])
			+ ["You can play on, but %s teams are grey and have no logos." % ("its" if names.size() == 1 else "their")])

func open_series(l: League) -> void:
	Session.league = l
	Session.league_dir = l.name + ".PO"
	Session.league_name = l.name
	Session.stats_dir = l.dir
	Menus.at(0xce56f).cb = "playoff_tree_screen"
	Menus.at(0xce58f).cb = "league_settings_screen"
	Menus.at(0xce5af).cb = "playoff_highlights"

## the series that is open: its bracket with the menu under it. The next game of the two teams is
## played and recorded, the other series move on
func playoff_tree_screen() -> int:
	var l: League = Session.league
	if l == null:
		return 0
	var keep := take_settings(l)
	Session.mode = 1
	fe.set_hub_title(1)
	await _continue_saved(l)
	while await _tree_menu(l):
		var index := _next_human_game(l)
		var rec := l.game(index)
		await _play(l, rec[2] if l.human(rec[2]) else rec[3], index)
		await saved(l)
	save_league_setup(l)
	await saved(l)
	fe.sheet.close()
	give_back(keep)
	Session.mode = 0
	fe.set_hub_title(0)
	return 2

func _next_human_game(l: League) -> int:
	for i in range(League.SEASON_GAMES, League.ALL_GAMES):
		var r := l.game(i)
		if r[0] != 0xff and r[2] != 0xff and r[3] != 0xff and not League.played(r) and (l.human(r[2]) or l.human(r[3])):
			return i
	return -1

## the bracket until it is left; true: the next game is to be played
func _tree_menu(l: League) -> bool:
	var sheet := fe.sheet
	var sel := 0
	var bracket := bracket_teams(l)
	fe.play_loop("leaguetm")
	sheet.begin()
	while true:
		var p := tree_page(l, bracket, sel)
		sheet.page(p)
		var a: String = await sheet.wait()
		if sheet.pointed["row"] >= 0:
			sel = sheet.pointed["row"]
		match a:
			"north", "south":
				sel = InGameScreens.step_row(p["menu"], sel, -1 if a == "north" else 1)
			"escape":
				await fe.leave_screen(100)
				return false
			"confirm":
				var row: Dictionary = p["menu"][sel]
				match row["act"]:
					"play":
						if row["enabled"]:
							await fe.leave_screen(100)
							return true
					"stats":
						await _statistics()
					"team":
						await hub.custom_team_settings_page(l, row["team"])
					"highlights":
						await highlights_flow()
					"settings":
						await fe.settings.league_page("Playoff settings", true, Callable(), series_game(l))
					"back":
						await fe.leave_screen(100)
						return false
				sheet.begin()
	return false

func tree_page(l: League, bracket: Array, sel: int) -> Dictionary:
	var index := _next_human_game(l)
	var next := "No games left"
	if index >= 0:
		var r := l.game(index)
		next = "%s %d, %s at %s" % [MONTHS[r[0] - 1], r[1], team_name(r[3]), team_name(r[2])]
	var menu := [act_row("play", "Play the next game", next, "go", index >= 0), act_row("stats", "Statistics")]
	for t in l.humans():
		menu.append(act_row("team", "Team settings: %s" % team_name(t)).merged({"team": t}))
	menu.append_array([act_row("highlights", "Highlights"), act_row("settings", "Playoff settings"), act_row("back", "Main menu")])
	return {"photo": PhotoBg.GEM_HUB, "title": '"%s" playoffs' % l.name, "bracket": bracket, "menu": menu, "sel": sel,
		"about": ABOUT.get(menu[sel]["act"], "") if menu[sel]["act"] != "play" else "", "paint": _paint_bracket,
		"hints": [["move", "Move"], ["confirm", "Choose"], ["escape", "Main menu"]]}

## Play-Off Hilights ...: the series' reels (league_highlights_flow)
func playoff_highlights() -> int:
	return await highlights_flow()

## The 15 series of the bracket, two teams each: [seed, name, games won, through], [] while the team
## is not known; [] before the play-offs are seeded. 0..3 the first round of the west, 4..7 of the
## east, 8..11 the second round, 12 and 13 the conference finals, 14 the final
func bracket_teams(l: League) -> Array:
	var br := l.bracket()
	if br[0][0] < 0:
		return []
	var seeds := {}
	for s in 8:
		seeds[br[s][0]] = s % 4 + 1
		seeds[br[s][1]] = 8 - s % 4
	var out := []
	for s in 15:
		var pair := []
		# the winners are paired anew for each round: one is through when any of its series has him
		var next := br.slice(8, 12) if s < 8 else (br.slice(12, 14) if s < 12 else (br.slice(14) if s < 14 else []))
		for k in 2:
			var t: int = br[s][k]
			var through: bool = br[s][2 + k] > l.series_length() / 2 or next.any(func(n): return t in n.slice(0, 2))
			pair.append([seeds.get(t, 0), team_name(t), br[s][2 + k], through] if t >= 0 else [])
		out.append(pair)
	return out

## the west from the left, the east from the right, the final in the middle; the menu under them
static func _paint_bracket(on: MenuSheet) -> void:
	const W := 232
	const STEP := 249
	const PITCH := 104
	const LINE := 36
	var y0 := MenuPaint.TOP + 44
	var p := on._page
	on._rect(MenuPaint.X - 16, MenuPaint.TOP - 16, MenuSheet.FULL + 32, 4 * PITCH + 72, MenuPaint.PANEL)
	on._text("Western conference", MenuPaint.X, MenuPaint.TOP - 2, MenuView.AMBER, MenuPaint.SMALL)
	var east := "Eastern conference"
	on._text(east, MenuPaint.X + MenuSheet.FULL - on.v.tw(east, MenuPaint.SMALL), MenuPaint.TOP - 2, MenuView.AMBER, MenuPaint.SMALL)
	if p["bracket"].is_empty():
		on._text("The playoffs have not been seeded yet.", MenuPaint.X + 500, y0 + 180, MenuPaint.SOFT, MenuPaint.BODY)
	for s in p["bracket"].size():
		var round: int = 0 if s < 8 else (1 if s < 12 else (2 if s < 14 else 3))
		var first: int = [0, 8, 12, 14][round]
		var half: int = [4, 2, 1, 1][round]
		var right: bool = (s - first) / half == 1
		var x: int = MenuPaint.X + (6 - round if right else round) * STEP
		var y: int = y0 + ((s - first) % half) * (PITCH << round) + (PITCH * ((1 << round) - 1)) / 2 if round < 3 else y0 + PITCH * 3 / 2
		if round == 3:
			on._text("Final", x + (W - on.v.tw("Final", MenuPaint.BODY)) / 2, y - 44, MenuView.AMBER, MenuPaint.BODY)
		on._rect(x, y, W, 2 * LINE + 2, Color(1, 1, 1, 0.09))
		for k in 2:
			var t: Array = p["bracket"][s][k]
			if t.is_empty():
				continue
			var c := MenuView.AMBER if t[3] else MenuView.WHITE
			var ty := y + k * LINE + (LINE - on.v.th(MenuPaint.SMALL)) / 2
			on._text(str(t[0]), x + 8, ty, MenuPaint.SOFT, MenuPaint.SMALL)
			on._text(on.v.elide_text(t[1], W - 68, MenuPaint.SMALL), x + 32, ty, c, MenuPaint.SMALL)
			on._text(str(t[2]), x + W - 10 - on.v.tw(str(t[2]), MenuPaint.SMALL), ty, c, MenuPaint.SMALL)
	var menu: Array = p["menu"]
	var top := MenuPaint.TOP + 4 * PITCH + 88
	const ROW := 46
	on._rect(MenuPaint.X - 16, top - 12, MenuSheet.FULL + 32, menu.size() * ROW + 24, MenuPaint.PANEL)
	for i in menu.size():
		on._row(menu[i], i, MenuPaint.X, top + i * ROW, 1040, ROW, MenuPaint.BODY, i == p["sel"] and menu[i]["enabled"])
	if p["about"] != "":
		on._wrapped(p["about"], MenuSheet.SPLIT + 28, top + 8, 640, MenuPaint.SOFT, MenuPaint.BODY)

# ---------------------------------------------------------------------------------------------
# the small callbacks of the league menus
# ---------------------------------------------------------------------------------------------

## menu_play_next_game (0x86627): the tree's File menu plays the next game (code 4)
func menu_play_next_game() -> int:
	return 4

## menu_return_to_central (0x86637), menu_return_one (0x79dd1): back
func menu_return_to_central() -> int:
	return 1

func menu_return_one() -> int:
	return 1

## line_editor_done / line_editor_cancel (0x3edaa / 0x3ef27) of the league's line editor menu
func line_editor_done() -> int:
	return 1

func line_editor_cancel() -> int:
	return 1

## roster_dress_done (0x75456): the dressing of a roster is over
func roster_dress_done() -> int:
	return 1

## roster_regular_season_stats / roster_playoff_stats (0x75baa / 0x75bde): the roster's statistics
## of the regular season or the play-offs (stats_playoffs)
func roster_regular_season_stats() -> int:
	Session.stats_playoffs = false
	fe.stats.forget_files()
	return 2

func roster_playoff_stats() -> int:
	Session.stats_playoffs = true
	fe.stats.forget_files()
	return 2
