class_name LockerRoom
extends RefCounted
## The front menu the player sees: a short hub, one matchup screen, the settings on six pages, and
## the seasons, saved games and extras as lists. A model without drawing: LockerView paints rows()
## and hints(), FrontMenu.run feeds input() with the menu actions and click()/hover() with the mouse.
##
## The settings, teams and saved games stay in FrontMenu (`fm`): its three columns are the data
## behind the matchup and Options pages, changed through cycle_row, so a value has the same side
## effects wherever it is changed. Rows are made anew each time, nothing here has to be kept in step.
##
## The same rules on every page: confirm opens (or steps a value), left and right change a value,
## back goes one page back, and what deletes or quits asks first with the harmless answer selected.

const HUB := [
	["match", "Play a game", "Pick two teams and face off."],
	["season", "Season", "Playoffs and leagues, new or continued."],
	["online", "Online", "Play against somebody over the internet."],
	["friend", "Play a friend", "Play over the internet. One of you sends the other a code in any chat."],
	["load", "Load game", "Every saved game, playoff series and league in one list."],
	["options", "Options", "Rules, speed, goalies, both teams, screen and sound."],
	["controllers", "Controllers", "The keys and buttons for playing. The menus work with any controller as it is."],
	["extras", "Extras", "Roster packs and the League maker, how to play, the Central Registry, pictures and credits."],
]
## whether there is a server to play Online on (App.has_online). Without one the menu does not name it
static var online := true
## whether it names "Play a friend" when there is no such server: in a browser, which can connect to another one
static var friend := false
const EXTRAS := [
	["how_to_play", "How to play", "The keys and buttons on the ice, and how goalie coverage and the new rebounds work."],
	["registry", "Central Registry", "Edit players and move them between teams."],
	["gallery", "Image gallery", "Pictures of the original game."],
	["credits", "Original credits", "The people who made NHL Hockey 95."],
	["mod_credits", "Mod credits", "The people behind this version, and the licences."],
]

const PACKS := ["packs", "Roster packs", "More teams, leagues and seasons, from files that others share."]

const SCREEN := "Screen & sound"
const TABS := [
	["Rules", 0, ["Period Length", "Penalties", "Offsides", "Two Line Pass", "Line Changes", "Injuries"]],
	["Speed", 0, ["Speed", "Shot Power", "Pass Speed", "Over Glass Shots"]],
	["Goalies", 0, ["Goalie Envelope", "Goalie Rebounds", "Blue Line", "Goal Crease", "Traffic Bonus Per Plr",
		"Shot Accuracy Bonus", "Shot Velocity Bonus", "Goalie Skill Rebound Bonus",
		"Cornerward Rbd", "Rinkward Rbd", "Goalward Rbd"]],
	["Home team", 1, ["Set", "Team", "Jersey", "Cursor", "Position Lock", "Player", "Goalie", "Skaters",
		"Drop Pass", "Pass Hesitation", "Shot Hesitation", "Edit Lines"]],
	["Away team", 2, ["Set", "Team", "Jersey", "Cursor", "Position Lock", "Player", "Goalie", "Skaters",
		"Drop Pass", "Pass Hesitation", "Shot Hesitation", "Edit Lines"]],
	[SCREEN, 0, ["Camera", "Music", "Sound", "Digitized Speech"]],
]

## what a setting is called and what it does (shared with the pause menu)
const SettingText := preload("res://frontend/SettingText.gd")
const ABOUT := SettingText.ABOUT
const EDIT_LINES := "Edit Lines"
const CONTROLLER_ROW := 3          # of FrontMenu.team_entries; here it is the matchup's side picking
const MAX_TOKENS := 4              # controllers shown on the matchup

const Faces := preload("res://view/hd/faces.gd")

var fm: FrontMenu
var page := "hub"                  # "hub", "match", "season", "load", "options", "extras", "packs", "lines"
var sel := 0                       # the selected row
var tab := 0                       # Options: the page
var side := 0                      # Edit lines: the team, 0 home
var stack: Array = []              # the pages to go back to, [page, sel, tab]
var ask: Dictionary = {}           # a question over the page: {lines, answers [no, yes], sel, act}
var note := ""                     # what the last press did, until the next one
var note_head := ""                # its heading, "" the selected row's
var _when := {}                    # when each save was written, read from the disk once a visit
var _hd_seen := []                 # what the HD page shows
var _handed := false                # the pack that is being installed comes from the league maker's page
var _packs_seen := []              # what the page of the roster packs shows
var tokens: PackedStringArray = [] # the controllers that can take a side
var here := {}                     # profile name -> it can play now: true its pad is connected, false by its keys

func _init(owner: FrontMenu) -> void:
	fm = owner

# ---------------------------------------------------------------------------------------------
# the rows of the page
# ---------------------------------------------------------------------------------------------

## a row: `kind` "go" (confirm opens it), "value" (left/right change it), "side" (a controller to
## slide), "start" (Face off) or "text" (only tells something)
static func row(kind: String, act: String, label: String, value: String, help: String, enabled := true,
		at := -1) -> Dictionary:
	return {"kind": kind, "act": act, "label": label, "value": value, "help": help, "enabled": enabled, "at": at}

func rows() -> Array:
	match page:
		"hub":
			var out := HUB.filter(func(h): return {"online": online, "friend": friend and not online}.get(h[0], true)).map(func(h): return row("go", h[0], h[1], "", h[2]))
			out[0]["help"] += "\n%s - %s" % [team_name(0), team_name(1)]
			return out
		"extras":
			return ([PACKS] + EXTRAS).map(func(h): return row("go", h[0], h[1], "", h[2]))
		"match":
			return _match_rows()
		"options":
			return _option_rows()
		"season":
			return _season_rows()
		"load":
			return _load_rows()
		"packs":
			return _pack_rows()
	return []

func _match_rows() -> Array:
	var out := [row("value", "home", "Home", team_name(0), ""), row("value", "away", "Away", team_name(1), "")]
	for s in 2:
		var jersey := row("value", "jersey", ["Home team's jersey", "Away team's jersey"][s], Sim.JERSEY_LABELS[jersey_of(s)], "", true, s)
		var k := kit(s)
		if not k.is_empty():
			jersey["swatch"] = KitPreview.color(k[0], k[1], k[2])
		out.append(jersey)
	for i in tokens.size():
		out.append(row("side", "token", tokens[i], ["Home", "Not playing", "Away"][place_of(tokens[i])], "", true, i))
	out.append(row("go", "options", "Options", summary(), ""))
	out.append(row("start", "start", "Face off", "", ""))
	return out

func _option_rows() -> Array:
	var out: Array = []
	var col: int = TABS[tab][1]
	var entries: Array = (fm.cols[col] as MenuHub).current_menu().entries
	for name in TABS[tab][2]:
		var at := entry_index(col, name)
		if at < 0:
			continue
		var about: Array = ABOUT[name]
		if name == EDIT_LINES:
			out.append(row("go", "lines", about[0], "", about[1], true, at))
			continue
		var e: MenuHub.Entry = entries[at]
		var value := e.values[clampi(e.value, 0, e.values.size() - 1)]
		out.append(row("value", name, about[0], SettingText.value_of(name, value), about[1], e.enabled, at))
	if TABS[tab][0] == SCREEN:
		out.append(_hd_row())
	return out

## a setting's place in its FrontMenu column, -1 when it is not there now
func entry_index(col: int, name: String) -> int:
	if name == EDIT_LINES:
		return FrontLineEditor.LE_ROW
	var entries: Array = (fm.cols[col] as MenuHub).current_menu().entries
	for i in entries.size():
		if (entries[i] as MenuHub.Entry).text == name:
			return i
	return -1

func _season_rows() -> Array:
	var out := [
		row("go", "new_playoffs", "New playoffs", "", "Play for the cup, one series after another."),
		row("value", "new_league", "New league", Session.LEAGUE_SETS[clampi(Session.league_set, 0, Session.LEAGUE_SETS.size() - 1)],
			"Left and right choose the kind of league: your own teams and schedule, or the original season."),
	]
	for i in fm.saved.size():
		if int(fm.saved[i]["kind"]) != 0:
			out.append(_saved_row(i, "Continue "))
	return out

func _load_rows() -> Array:
	var out: Array = []
	for i in fm.saved.size():
		out.append(_saved_row(i, ""))
	if out.is_empty():
		out.append(row("text", "", "No saved games yet", "", "A game is saved from the pause menu, a season by itself.", false))
	return out

func _saved_row(i: int, before: String) -> Dictionary:
	var s: Dictionary = fm.saved[i]
	var kind := clampi(int(s["kind"]), 0, 2)
	var key := "%d %s" % [kind, s["name"]]
	if not _when.has(key):
		_when[key] = saved_when(kind, s["name"])
	var help: String = "Saved %s." % _when[key] if _when[key] != "" else ""
	if kind == 0:
		help = (help + "\nOpening it takes it off the list. Save again to keep it.").strip_edges()
	return row("go", "saved", before + str(s["name"]), ["Game", "Playoffs", "League"][kind], help, true, i)

## the switch of the HD graphics (view/hd/HdDownload.gd), among the settings of the screen
func _hd_row() -> Dictionary:
	_hd_seen = _hd_now()
	var on: bool = _hd_seen[0]
	var help := "Redrawn players, ice and arena, from the next match. In a match, G compares the two."
	if not HdDownload.possible():
		return row("value", "hd_on", "HD graphics", "Off", "This browser cannot show them. Try a current Chrome, Edge, Firefox or Safari." if not HdDownload.supported()
			else ("This browser cannot keep them here. Use a normal window, not a private one." if HdDownload.site() != null and str(HdDownload.site().state) == "unsupported" else "This copy of the game came without them."), false)
	if on and _hd_seen[2] == "space" and _hd_seen[1] < 100:      # (else only the pictures of a roster pack have no room)
		help = "This browser has no room for them, so matches are in the classic graphics. Free some disk space and open the page again."
	elif on and _hd_seen[1] < 100:
		help = "%d %% is here. Matches are in the classic graphics until the rest has come." % _hd_seen[1]
		if _hd_seen[2] == "network":
			help += " The connection stopped. It goes on by itself."
	return row("value", "hd_on", "HD graphics", "On" if on else "Off", help)

func _hd_now() -> Array:
	return [HdDownload.wanted(), HdDownload.percent(), HdDownload.problem()]

## something is being installed: a few seconds in which nothing else may happen
static func installing() -> bool:
	return PackInstall.busy

## the roster packs that are here, and the player's own to remove (rosters/PackInstall.gd)
func _pack_rows() -> Array:
	_packs_seen = _packs_now()
	if PackInstall.busy:
		return [row("text", "", "Installing ...", "", "", false)]
	var trouble := _pack_trouble()
	var page_key := PackInstall.problem == "key_page"      # it is about the other row
	var out := [row("go", "pack_open", "Install from a zip file", "", trouble if trouble != "" and not page_key
		else "Open the zip file of a pack. A newer version of a pack that you have takes its place.")]
	if PackInstall.can_make():
		out.append(row("go", "pack_make", "League maker", "", trouble if page_key else "Your own league, or a new version of a pack: teams, players, jerseys, logos and faces. Opens a page in the browser."))
		if PackInstall.site() == null:         # the browser's page gets them with the click
			out.append(row("go", "pack_names", "Save the names for new looks", "", "The teams and players that you have, as a file for the page: it can then make logos, faces and masks for them. No ratings."))
	for i in RosterPacks.looks.size():
		var pack: RosterPacks.Pack = RosterPacks.looks[i]
		var own := PackInstall.is_own(pack)
		var of := RosterPacks.set_of_looks(pack)
		out.append(row("go" if own else "text", "pack_looks", pack.name, "Looks", ("New looks for the teams of %s." % RosterSets.roster_set_name(of) if of >= 0
			else "New looks for the teams of a pack that is not here.") + (" Select it to remove it." if own else ""), true, i))
		out[-1]["facts"] = pack_facts(pack)
	for pack: RosterPacks.Pack in RosterPacks.all().values():
		var own := PackInstall.is_own(pack)
		var shows := "Faces and goalie masks show with the HD graphics." if ["faces", "masks"].any(func(k): return pack.contents.get(k, [0])[0] > 0) else ""
		out.append(row("go" if own else "text", "pack" if own else "pack_info", pack.name, "%d teams" % pack.teams.size(),
			(shows + (" Select it to remove it." if own else "")).strip_edges(), true, pack.number))
		out[-1]["facts"] = pack_facts(pack)
		if pack.over >= 0:
			out[-1]["help"] = (shows + " It is in the place of version %d, which came with the game. Select it to go back to that one." % pack.over).strip_edges()
	for i in RosterPacks.unused.size():
		var pack: RosterPacks.Pack = RosterPacks.unused[i]
		if PackInstall.is_own(pack):       # the game has brought one that is as new or newer
			out.append(row("go", "pack_unused", pack.name, "Your version %d" % pack.version,
				"Not in use, as the game has come with one that is not older. Select it to use it all the same.", true, i))
			out[-1]["facts"] = pack_facts(pack)
	var broken := PackInstall.broken()
	for i in broken.size():
		var dir: String = broken.keys()[i]
		out.append(row("go", "pack_broken", dir.trim_suffix("/").get_file(), "Not usable", "What is wrong: %s. Select it to remove it." % broken[dir], true, i))
	return out

## [[what, how much]] of a pack, for the panel beside the list
static func pack_facts(pack: RosterPacks.Pack) -> Array:
	var out := [["Version", str(pack.version)]]
	if pack.author != "":
		out.append(["Made by", pack.author])
	if pack.contents.has("statistics"):
		out.append(["Players", str(pack.contents["statistics"][1])])
	var names := {"logos": "Logos", "jerseys": "Jerseys", "statistics": "Statistics", "faces": "Player faces", "masks": "Goalie masks"}
	for kind: String in pack.contents:
		out.append([names[kind], "%d/%d" % pack.contents[kind]])
	return out

func _pack_trouble() -> String:
	var words: String = {"file": "That is not a roster pack. Open the zip file of a pack.",
		"big": "The file is too large for a roster pack.",
		"damaged": "The file is damaged or not complete: %s. Download it again.",
		"picture": "A picture in the pack cannot be used: %s.",
		"unfit": "This pack cannot be used: %s.",
		"older": "The game has %s already. Only a newer version can take its place.",
		"number": "It has the same set number as %s. Only one of the two can be here.",
		"space": "It could not be saved. Check that the disk has free space.",
		"dialog": "No file window here. Unpack the zip into the folder packs of the game's saved files.",
		"key": "Press Enter or click here. A browser opens files only for a key or the mouse.",
		"key_page": "Press Enter on League maker, or click it. A browser opens a page only for a key or the mouse."}.get(PackInstall.problem, "")
	return words % PackInstall.detail if "%s" in words else words

func _packs_now() -> Array:
	return [PackInstall.busy, PackInstall.problem, PackInstall.detail]

## the installation of a pack moved on since the page was painted
func packs_moved() -> bool:
	if PackInstall.handed() and ask.is_empty():      # from the league maker's page: installed, and ready to play
		while back():
			pass
		go("extras")
		go("packs")
		_handed = true
		PackInstall.take()
	PackInstall.begin(page == "packs")
	if page != "packs" or _packs_seen == _packs_now():
		return false
	if not PackInstall.busy and _packs_seen[0]:
		read_packs()
		var done := PackInstall.last
		if not done.is_empty():
			note_head = done["name"]
			note = "Installed. Choose its teams in Play a game, or make a league of them." if done["before"] < 0 \
				else "Version %d has taken the place of version %d. Leagues go on with the players they have." % [done["version"], done["before"]]
			var waiting := _pack_saves(done["number"]) if done["other"] else PackedStringArray()
			if done["looks"]:
				var there: bool = done["number"] >= 0
				note = "Installed. The teams of %s wear it now." % RosterSets.roster_set_name(done["number"]) if there else "Installed. It shows when the pack with its teams is here too."
				_handed = _handed and there
			if _handed:
				fm.play_with(done["number"])
				while back():
					pass
				go("match")
				sel = rows().size() - 1
				note = "Installed. Choose a team that wears it." if done["looks"] else "Installed, and the first two teams of it are chosen. Face off, or choose others."
				sel = 0 if done["looks"] else sel
			if done["edited"]:
				note += " Your changes in the Central Registry were to version %d and no longer count." % done["before"]
			if not waiting.is_empty():
				note += " Saved with the old one, and need it to go on: %s." % _some(waiting)
		_handed = false
	elif not PackInstall.busy and PackInstall.problem != "":      # it did not even begin
		_handed = false
	clamp_sel()
	return true

func read_packs() -> void:
	MenuPaint.forget_logos()
	ClassicLogos.forget()
	KitPreview.forget()
	Faces.refresh()
	fm.packs_changed()

## the saved exhibitions with a team of the set
func _pack_saves(number: int) -> PackedStringArray:
	var out := PackedStringArray()
	for s in fm.saved:
		if int(s["kind"]) == 0:
			var opts = SaveGame.read(SaveGame.saves_dir().path_join(str(s["name"]) + ".NHL")).get("opts")
			if opts is Dictionary and number in [int(opts.get("set_home", 0)), int(opts.get("set_away", 0))]:
				out.append(s["name"])
	return out

## what stays behind when a pack goes, as lines of the question
func _pack_users(number: int) -> Array:
	var grey := PackedStringArray()
	var waiting := _pack_saves(number)
	for s in fm.saved:
		var kind := clampi(int(s["kind"]), 0, 2)
		if kind == 0:
			continue
		var l := League.open(s["name"], [".NHL", ".PO", ".LP"][kind])
		if l != null and range(l.file("TEAMS").size() / RosterPacks.TEAM_RECORD).any(func(t): return int(RosterSets.source_team(l, t)["set"]) == number):
			grey.append(s["name"])
	var out := []
	if PackInstall.takes_edits(RosterPacks.of(number)):
		out.append("Your changes to its players in the Central Registry go with it.")
	var back := RosterPacks.of(number).over
	if back >= 0:
		out.append("Version %d, which came with the game, takes its place." % back)
		if not waiting.is_empty():
			out.append("Cannot go on with other players: %s." % _some(waiting))
		return out
	if FileAccess.file_exists(RosterPacks.of(number).dir + "faces/faces.json"):
		out.append("The faces of its players go with it.")
	if not grey.is_empty():
		out.append("Its teams turn grey in %s." % _some(grey))
	if not waiting.is_empty():
		out.append("Cannot go on without it: %s." % _some(waiting))
	return out

static func _some(names: PackedStringArray) -> String:
	return ", ".join(names) if names.size() < 4 else "%s, %s and %d more" % [names[0], names[1], names.size() - 2]

## the HD graphics moved on since the page with their switch was painted
func hd_moved() -> bool:
	return page == "options" and TABS[tab][0] == SCREEN and _hd_seen != _hd_now()

## when a save was last written, "" when that cannot be told
static func saved_when(kind: int, name: String) -> String:
	var path := SaveGame.saves_dir().path_join(name + ".NHL")
	var at := 0
	if kind == 0:
		at = FileAccess.get_modified_time(path) if FileAccess.file_exists(path) else 0
	else:
		var dir := League.root().path_join(name + [".NHL", ".PO", ".LP"][kind])
		for f in (DirAccess.get_files_at(dir) if DirAccess.dir_exists_absolute(dir) else PackedStringArray()):
			at = maxi(at, FileAccess.get_modified_time(dir.path_join(f)))
	if at <= 0:
		return ""
	var bias: int = int(Time.get_time_zone_from_system()["bias"]) * 60
	var d := Time.get_datetime_dict_from_unix_time(at + bias)
	return "%d.%d.%d at %02d:%02d" % [d["day"], d["month"], d["year"], d["hour"], d["minute"]]

## the team of a side: its name, "?" without a database
func team_name(s: int) -> String:
	var teams := fm._side_teams(s)
	return str(teams[_team_pos(s)][1]) if not teams.is_empty() else "?"

func jersey_of(s: int) -> int:
	return clampi(int(_state(s).get("jersey", s)), Sim.JERSEY_HOME, Sim.JERSEY_AWAY)

## what a side wears, for KitPreview: [team, roster set, jersey], [] without a database
func kit(s: int) -> Array:
	var teams := fm._side_teams(s)
	return [int(teams[_team_pos(s)][0]), Session.exhibition_set_for(s), jersey_of(s)] if not teams.is_empty() else []

## the two teams of the matchup would be hard to tell apart
func look_alike() -> bool:
	return not kit(0).is_empty() and not kit(1).is_empty() and KitPreview.alike(kit(0), kit(1))

func _team_pos(s: int) -> int:
	return clampi(int(_state(s).get("team_pos", 0)), 0, maxi(0, fm._side_teams(s).size() - 1))

func _state(s: int) -> Dictionary:
	return fm.ex.get("home" if s == 0 else "away", {})

## the settings worth a look before a match, on one line
func summary() -> String:
	var v := func(name: String) -> String:
		var at := entry_index(0, name)
		if at < 0:
			return "?"
		var e: MenuHub.Entry = (fm.cols[0] as MenuHub).current_menu().entries[at]
		return e.values[e.value].to_lower()
	return "%s min, penalties %s, speed %s" % [v.call("Period Length"), v.call("Penalties"), v.call("Speed")]

# ---------------------------------------------------------------------------------------------
# sides: each controller stands at home (0), in the middle (1) or away (2)
# ---------------------------------------------------------------------------------------------

## the profiles that can play: one without a key whose pad is not here has only the keyboard, which
## one player can have when nobody has keys of their own. One that has a side is always there, so
## that it can be taken off it.
func set_profiles(profiles: Array) -> void:
	tokens = PackedStringArray()
	here.clear()
	var keyboard_free := ControllerProfiles.menu_keyboard_profile(profiles).is_empty()
	for p in profiles:
		var name := str((p as Dictionary).get("name", ""))
		var pad := ControllerProfiles.resolve_pad_device(p) >= 0
		var plays := pad or ControllerProfiles.has_key_bindings(p)
		if plays:
			here[name] = pad
		if not plays and keyboard_free and ControllerProfiles.has_gamepad_bindings(p):
			plays = true
			keyboard_free = false
		if tokens.size() < MAX_TOKENS and (plays or place_of(name) != 1):
			tokens.append(name)

func place_of(name: String) -> int:
	for s in 2:
		if _state(s).get("controller", "CPU") == name:
			return s * 2
	return 1

## who sets out to play plays with what is in their hand: its profile takes the side of the one human,
## the home side when nobody has one, and with two humans the side of a controller that is not here, or
## a pad that of a keyboard when no pad plays. Two players with their controllers here keep them.
## Done then and not later, so that the choice made on the matchup stays.
func take_side() -> void:
	var mine := fm.device_profile()
	if mine == "" or place_of(mine) != 1 or not mine in tokens:
		return
	var humans := [0, 1].filter(func(s): return _state(s).get("controller", "CPU") != "CPU")
	if humans.is_empty():
		put(mine, 0)
		return
	if humans.size() == 2:
		var names := humans.map(func(s): return _state(s)["controller"])
		var free := humans.filter(func(s): return not here.has(names[s]))
		if free.is_empty() and here.get(mine, false) and not names.any(func(n): return here[n]):
			free = humans
		humans = free
	if not humans.is_empty():
		put(mine, humans[0] * 2)

## who plays a side
func player_of(s: int) -> String:
	var c := str(_state(s).get("controller", "CPU"))
	return "Computer" if c == "CPU" else c

## a side has one controller: the one that was there steps into the middle
func put(name: String, place: int) -> void:
	for s in 2:
		if place == s * 2 or _state(s).get("controller", "CPU") == name:
			_state(s)["controller"] = name if place == s * 2 else "CPU"
	fm.rebuild_columns()

# ---------------------------------------------------------------------------------------------
# input: the actions of MenuInput.raw_action and "prev"/"next" (the Options page, a team's set), "special" (the
# page's third button) and "start". 1 leaves the game, else 0
# ---------------------------------------------------------------------------------------------

func input(a: String) -> int:
	if installing():               # a few seconds, and a match must not begin while the files change
		return 0
	note = ""
	note_head = ""
	if not ask.is_empty():
		return await _ask_input(a)
	if page == "lines":
		_lines_input(a)
		return 0
	match a:
		"north":
			_move(-1)
		"south":
			_move(1)
		"west":
			_change(-1)
		"east":
			_change(1)
		"prev", "next":
			if page == "options":
				_turn(1 if a == "next" else -1)
			elif current().get("act", "") in ["home", "away"]:
				change_set(0 if current()["act"] == "home" else 1, 1 if a == "next" else -1)
		"confirm":
			return await _confirm()
		"special":
			if page == "options":
				_original()
			elif page == "load":
				_ask_delete()
		"start":
			if page in ["hub", "match", "options"]:
				if page == "hub":
					take_side()
				return await fm.start_exhibition()
		"escape":
			if not back() and _can_exit():
				_question(["Exit the game?"], ["Stay", "Exit"], "exit")
	return 0

func go(to: String, at := 0) -> void:
	stack.append([page, sel, tab])
	page = to
	sel = at
	if to == "options":
		tab = 0
	if to in ["season", "load", "packs"]:
		fm.rebuild_saved()
	clamp_sel()

## one page back; false on the hub
func back() -> bool:
	if stack.is_empty():
		return false
	var p: Array = stack.pop_back()
	page = p[0]
	sel = p[1]
	tab = p[2]
	clamp_sel()
	return true

## the rows may have changed under the selection (a deleted save, a match in between)
func clamp_sel() -> void:
	_when.clear()
	var n := rows().size()
	sel = clampi(sel, 0, maxi(0, n - 1))
	if n > 0 and not rows()[sel]["enabled"]:
		_move(1)

func current() -> Dictionary:
	var r := rows()
	return r[sel] if sel >= 0 and sel < r.size() else {}

func _move(dir: int) -> void:
	var r := rows()
	for k in r.size():
		sel = posmod(sel + dir, r.size())
		if r[sel]["enabled"]:
			return

func _turn(dir: int) -> void:
	tab = posmod(tab + dir, TABS.size())
	sel = 0
	clamp_sel()

func _change(dir: int) -> void:
	var r := current()
	if r.is_empty() or not r["enabled"]:
		return
	match r["act"]:
		"home", "away":
			_cycle(1 if r["act"] == "home" else 2, 1, dir)
		"jersey":
			change_jersey(r["at"], dir)
		"token":
			put(tokens[r["at"]], clampi(place_of(tokens[r["at"]]) + dir, 0, 2))
		"new_league":
			Session.league_set = posmod(Session.league_set + dir, Session.LEAGUE_SETS.size())
		"hd_on":
			HdDownload.choose(not HdDownload.wanted())
		_:
			if page == "options" and r["kind"] == "value":
				_cycle(TABS[tab][1], r["at"], dir)
	clamp_sel()

## the league and season a side picks its team from
func change_set(s: int, dir: int) -> void:
	sel = s
	_cycle(s + 1, 0, dir)

func change_jersey(s: int, dir: int) -> void:
	_cycle(s + 1, entry_index(s + 1, "Jersey"), dir)

## FrontMenu changes the value of the row its column has selected. The choice is kept for the next
## start here, where every change of the front menu goes through (nothing is borrowed on these pages)
func _cycle(col: int, at: int, dir: int) -> void:
	fm.active_col = col
	(fm.cols[col] as MenuHub).select(at)
	fm.cycle_row(dir)
	if col == 0:
		MatchSettings.save_choices()
	else:
		fm.save_exhibition()

func _confirm() -> int:
	var r := current()
	if r.is_empty() or not r["enabled"]:
		return 0
	match r["act"]:
		"match":
			take_side()
			go("match")
			sel = rows().size() - 1       # on Face off: the last teams again is one press
		"season", "load", "options", "extras", "packs":
			go(r["act"])
		"start":
			return await fm.start_exhibition()
		"token":
			# round and round, for one button
			put(tokens[r["at"]], (place_of(tokens[r["at"]]) + 1) % 3)
		"new_playoffs", "new_league":
			fm.mode = FrontMenu.MODE_PLAYOFFS if r["act"] == "new_playoffs" else FrontMenu.MODE_LEAGUE
			var code := await fm.launch_panel()
			fm.mode = FrontMenu.MODE_EXHIBITION
			clamp_sel()
			return code
		"saved":
			fm.saved_hub.select(r["at"])
			await fm.open_saved()
			clamp_sel()
		"pack_open":
			_handed = false
			PackInstall.choose()
		"pack_make":
			PackInstall.make()
		"pack_names":
			var path := SetNames.save()
			note_head = "The names are saved" if path != "" else "They could not be saved"
			note = "%s is in your downloads. Open it on the page with Looks for teams you have." % path.get_file() if path != "" else "Check that the disk has free space."
		"pack_looks":
			_question(["Remove %s?" % r["label"], "The teams look as before then."], ["Keep it", "Remove"], "pack_remove")
		"pack":
			_question(["Remove %s?" % r["label"]] + _pack_users(r["at"]), ["Keep it", "Remove"], "pack_remove")
		"pack_unused":
			_question(["Use your version of %s?" % r["label"], "Saved games with the other one wait until it is back."], ["No", "Use it"], "pack_choose")
		"pack_broken":
			_question(["Remove %s?" % r["label"]], ["Keep it", "Remove"], "pack_remove")
		"lines":
			_open_lines(int(TABS[tab][1]) - 1)
		"online", "friend", "controllers", "how_to_play", "registry", "gallery", "credits", "mod_credits":
			await fm.open_screen(r["act"])
		_:
			_change(1)
	return 0

# ---------------------------------------------------------------------------------------------
# original values
# ---------------------------------------------------------------------------------------------

## the value index a setting has in a new game, -1 for one without (a team, a calculated share)
func original_of(col: int, name: String) -> int:
	if col > 0:
		match name:
			"Jersey":
				return Sim.JERSEY_HOME if col == 1 else Sim.JERSEY_AWAY
			"Cursor":
				return Sim.cursor_display_pos(1)
			"Goalie":
				return 1 if OS.get_environment("NHL_MANUAL_GOALIE") != "0" else 0
			"Skaters":
				return 5
			"Position Lock", "Drop Pass", "Pass Hesitation", "Shot Hesitation":
				return 0
		return -1
	match name:
		"Camera":
			return MatchSettings.CAM_CLOSE
		"Shot Power", "Speed", "Pass Speed", "Over Glass Shots", "Goalie Envelope", "Goalie Rebounds":
			return 0
		"Period Length", "Penalties", "Offsides", "Two Line Pass", "Line Changes", "Injuries", "Music", "Sound", \
				"Digitized Speech":
			var flags: int = Session.default_block().decode_u32(0x59)
			if name == "Line Changes":     # (Auto is not in the flags)
				return 1 if flags & 4 else 0
			for e: MenuHub.Entry in FrontMenu.settings_entries(flags, Session.sound_device, Session.sound_enabled):
				if e.text == name:
					return e.value
	return -1

## the selected setting back to its original value, through the same steps as by hand
func _original() -> void:
	var r := current()
	var col: int = TABS[tab][1]
	var want := original_of(col, r["act"]) if r["kind"] == "value" and r["enabled"] else -1
	if want < 0:
		return
	var hub: MenuHub = fm.cols[col]
	for k in (hub.current_menu().entries[r["at"]] as MenuHub.Entry).values.size():
		if ((fm.cols[col] as MenuHub).current_menu().entries[r["at"]] as MenuHub.Entry).value == want:
			break
		_cycle(col, r["at"], 1)
	clamp_sel()

# ---------------------------------------------------------------------------------------------
# questions
# ---------------------------------------------------------------------------------------------

func _question(lines: Array, answers: Array, act: String) -> void:
	ask = {"lines": lines, "answers": answers, "sel": 0, "act": act}

func _ask_delete() -> void:
	var r := current()
	if r.get("act", "") == "saved":
		_question(["Delete %s?" % r["label"], "This cannot be undone."], ["Keep it", "Delete"], "delete")

func _ask_input(a: String) -> int:
	match a:
		"north", "south", "west", "east":
			ask["sel"] = 1 - int(ask["sel"])
		"escape":
			ask = {}
		"confirm":
			var act: String = ask["act"] if ask["sel"] == 1 else ""
			ask = {}
			if act == "exit":
				return 1
			if act == "pack_remove":
				var r := current()
				if r["act"] == "pack":
					PackInstall.remove(RosterPacks.of(r["at"]))
				elif r["act"] == "pack_looks":
					PackInstall.remove(RosterPacks.looks[r["at"]])
				else:
					PackInstall.remove_folder(PackInstall.broken().keys()[r["at"]])
				PackInstall.problem = ""
				read_packs()
				clamp_sel()
			if act == "pack_choose":
				RosterPacks.choose(RosterPacks.unused[current()["at"]].id, true)
				read_packs()
				clamp_sel()
			if act == "delete":
				var s: Dictionary = fm.saved[current()["at"]]
				if not fm.fe.leagues.delete_save(int(s["kind"]), s["name"]):
					note = "It could not be deleted."
				fm.rebuild_saved()
				clamp_sel()
	return 0

# ---------------------------------------------------------------------------------------------
# Edit lines (the state is FrontLineEditor's ExLineEdit of the team)
# ---------------------------------------------------------------------------------------------

func lines() -> ExLineEdit:
	return fm.lines_ed.le_ensure(side)

func _open_lines(s: int) -> void:
	side = s
	var ed := lines()
	if ed == null:
		note = "The team's players could not be read."
		return
	stack.append([page, sel, tab])
	page = "lines"
	ed.options = -1
	ed.cancel_sub()
	ed.cursor = -1
	ed.move_cursor(ed.build_rows(), 1)
	ed.attr = 0
	_next_attr(ed, 1)

## the attribute shown beside the names; the hidden one is the old column's closed list
static func _next_attr(ed: ExLineEdit, dir: int) -> void:
	ed.cycle_attr(dir)
	if ed.attr == 0:
		ed.cycle_attr(dir)

func _lines_input(a: String) -> void:
	var ed := lines()
	if ed == null or (a == "escape" and ed.options < 0 and ed.mode != "sub"):
		if ed != null:
			ed.cursor = -1
			ed.attr = 0
		back()
		return
	var dir := -1 if a in ["north", "west"] else 1
	if ed.options >= 0:
		match a:
			"north", "south":
				ed.options = posmod(ed.options + dir, ExLineEdit.OPTIONS.size())
			"confirm":
				note = ["The original lines are back.", "Your saved lines are in use.", "Saved as the team's lines."][ed.options]
				if ed.options == 1 and LinePresets.load_default(ed.team_id, ed.info, ed.original).size() < 0x28:
					note = "You have not saved lines for this team yet."
				fm.lines_ed._le_options_choose(ed)
			"escape":
				ed.options = -1
		return
	match a:
		"west", "east":
			_next_attr(ed, dir)
		"north", "south":
			if ed.mode == "sub":
				ed.move_candidate(ed.sub_candidates().size(), dir)
			else:
				ed.move_cursor(ed.build_rows(), dir)
		"confirm":
			if ed.mode == "sub":
				fm.lines_ed._le_sub_confirm(ed)
				if ed.cursor < 0:
					ed.move_cursor(ed.build_rows(), 1)
			else:
				ed.begin_sub(ed.build_rows(), ed.cursor)
		"special":
			if ed.mode != "sub":
				ed.options = 0
		"escape":
			ed.cancel_sub()

# ---------------------------------------------------------------------------------------------
# mouse: the pointer selects, a click does what confirm does (a value's arrows step it their way)
# ---------------------------------------------------------------------------------------------

func hover(hit: Dictionary) -> bool:
	var at := int(hit.get("b", -1))
	match hit.get("a", ""):
		"row", "west", "east":
			if ask.is_empty() and page != "lines" and at != sel and at < rows().size() and rows()[at]["enabled"]:
				sel = at
				return true
		"answer":
			if not ask.is_empty() and ask["sel"] != at:
				ask["sel"] = at
				return true
	return false

func click(hit: Dictionary) -> int:
	if installing():
		return 0
	var at := int(hit.get("b", -1))
	var ed := lines() if page == "lines" else null
	match hit.get("a", ""):
		"answer":
			ask["sel"] = at
			return await input("confirm")
		"row", "west", "east":
			if at >= rows().size() or not rows()[at]["enabled"]:
				return 0
			sel = at
			return await input("confirm" if hit["a"] == "row" else hit["a"])
		"tab":
			_turn(at - tab)
		"side":
			_cycle(at + 1, 1, 1)
		"kit":
			sel = at + 2
			change_jersey(at, 1)
		"set_west", "set_east":
			change_set(at, 1 if hit["a"] == "set_east" else -1)
		"line":
			ed.cursor = at
			return await input("confirm")
		"cand":
			ed.sub_cursor = at
			return await input("confirm")
		"option":
			ed.options = at
			return await input("confirm")
		"hint":
			return await input(hit["b"])
	return 0

# ---------------------------------------------------------------------------------------------
# the hint bar
# ---------------------------------------------------------------------------------------------

## [[action, text]] of what can be done now
func hints() -> Array:
	if installing():
		return []
	if not ask.is_empty():
		return [["change", "Choose"], ["confirm", "Select"], ["escape", ask["answers"][0]]]
	if page == "lines":
		var ed := lines()
		if ed != null and ed.options >= 0:
			return [["move", "Move"], ["confirm", "Select"], ["escape", "Cancel"]]
		if ed != null and ed.mode == "sub":
			return [["move", "Move"], ["change", "Attribute"], ["confirm", "Put on the line"], ["escape", "Cancel"]]
		return [["move", "Move"], ["change", "Attribute"], ["confirm", "Replace"], ["special", "Save or restore lines"],
			["escape", "Done"]]
	var r := current()
	var out := [["move", "Move"]]
	match r.get("kind", ""):
		"value":
			if r["act"] in ["home", "away"]:
				out.append_array([["change", "Team"], ["page", "League and season"]])
			else:
				out.append(["change", "Change"])
		"side":
			out.append(["change", "Choose side"])
	if r.get("act", "") == "new_league" or r.get("kind", "") in ["go", "start"]:
		out.append(["confirm", "Face off" if r["kind"] == "start" else ("Select" if page == "hub" else ({"pack": "Remove", "pack_looks": "Remove", "pack_broken": "Remove", "pack_unused": "Use it"}.get(r["act"], "Open")))])
	if page == "options":
		out.append(["page", "Page"])
		if original_of(TABS[tab][1], r.get("act", "")) >= 0:
			out.append(["special", "Original value"])
	elif page == "load" and r.get("act", "") == "saved":
		out.append(["special", "Delete"])
	if page in ["hub", "options"] or (page == "match" and r["kind"] != "start"):
		out.append(["start", "Face off"])
	if page != "hub" or _can_exit():
		out.append(["escape", "Exit" if page == "hub" else "Back"])
	return out

## (a browser's page without a picture for a closed game: Exit would leave a dead one)
func _can_exit() -> bool:
	var app = fm.fe.get("app") if fm.fe != null else null
	return app == null or app.can_quit()

## the name of an action's key on the device in use, "" when it has none (MenuInput.key_name)
func key_name(a: String) -> String:
	return FrontMenu.MenuInput.key_name(a, fm.menu_in.profile, fm.ui.pad_kind if fm.ui != null and fm.ui.last_pad else "")

## the action of a key in the buffer that is none of the menu's own (MenuInput.raw_action gave "")
func extra_action(key: int) -> String:
	return FrontMenu.MenuInput.extra_action({} if fm.ui != null and fm.ui.last_pad else fm.menu_in.profile, key)
