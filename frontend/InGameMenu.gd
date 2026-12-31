class_name InGameMenu
extends RefCounted
## The pause menu of a match: a short list, and a page of its own for the entries that belong
## together (lines, goalies, statistics, settings). Pure navigation model over explicit data so
## unit tests drive it without a tree; InGameScreens shows it and runs the actions, view/PauseMenu.gd
## does both for a match without the front end.
##
## An entry is known by its action id, never by its place or its text. An action that names a page
## (PAGES) opens it inside activate(); back() leaves it again.
##
## Human-control gating uses the live sim's is_user_team(t), the project's existing
## gameplay/team-control state. Disabled entries never activate.
##
## NHL_OLD_MENU=1 keeps the original's pause menu bar (SettingsScreens, GameScreens). It is frozen:
## nothing new goes there.

## page: [[action, label]]; "" is the menu itself
const PAGES := {
	"": [["back", "Back to game"], ["replay", "Instant replay"], ["lines", "Edit lines"], ["goalie", "Goalie"],
		["statistics", "Statistics"], ["settings", "Settings"], ["save", "Save game"], ["sports", "Leave match"],
		["exit", "Quit to desktop"]],
	"lines": [["edit_home", "Home team"], ["edit_away", "Away team"]],
	"goalie": [["goalie_home", "Home team"], ["goalie_away", "Away team"]],
	"statistics": [["stats", "Game statistics"], ["player_stats", "Player stats"], ["period_stats", "Period stats"],
		["scoring", "Scoring summary"], ["penalty", "Penalty summary"], ["scouting", "Scouting report"],
		["scratches", "Team scratches"]],
	"settings": [["game_settings", "Game settings"], ["team_settings", "Team settings"], ["controllers", "Controllers"],
		["how_to_play", "How to play"]],
}

## the scores of the other games, under "Back to game" while they are pending after a period
const OOTT := ["outoftown", "Out of town"]

var page := ""
var sel := 0
var exit_confirm := -1   # -1 closed, else 0 No / 1 Yes cursor
var oott := false        # pending period-end out-of-town entry after Back to game

## the entries of the open page, [[action, label]]
func entries() -> Array:
	var out: Array = PAGES[page].duplicate()
	if oott and page == "":
		out.insert(1, OOTT)
	return out

func n_items() -> int:
	return entries().size()

## add or remove the temporary entry; the selection stays on its row
func set_oott(value: bool) -> void:
	var on := action_at(sel)
	oott = value
	sel = maxi(0, entries().map(func(e): return e[0]).find(on))

## a browser tab has no desktop to quit to
static func quit_text(text: String, web: bool) -> String:
	return text.replace("Quitting to the desktop", "Quitting the game").replace("Quit to desktop", "Quit") if web else text

func label_at(i: int) -> String:
	return quit_text(entries()[clampi(i, 0, n_items() - 1)][1], OS.has_feature("web"))

func action_at(i: int) -> String:
	return entries()[clampi(i, 0, n_items() - 1)][0]

## the open page's name, "" on the menu itself
func page_title() -> String:
	for e in PAGES[""]:
		if e[0] == page:
			return e[1]
	return ""

## A goalie can be changed only by a person who plays that team. The lines open for either team: of
## one the player does not control they are shown read-only.
static func action_enabled(action: String, user_home: bool, user_away: bool) -> bool:
	match action:
		"goalie_home":
			return user_home
		"goalie_away":
			return user_away
		"goalie":
			return user_home or user_away
	return true

func enabled_at(i: int, user_home: bool, user_away: bool) -> bool:
	return action_enabled(action_at(i), user_home, user_away)

## move the selection dir steps, wrapping and skipping disabled entries.
## Stays put when nothing (else) is selectable.
func move(dir: int, user_home: bool, user_away: bool) -> void:
	for _k in n_items():
		sel = posmod(sel + (1 if dir >= 0 else -1), n_items())
		if enabled_at(sel, user_home, user_away):
			break

## select entry i directly; disabled or missing rows refuse.
func select(i: int, user_home: bool, user_away: bool) -> bool:
	if i < 0 or i >= n_items() or not enabled_at(i, user_home, user_away):
		return false
	sel = i
	return true

## the action for the current selection, "" when disabled (must not activate) or when it opened a
## page. With one person playing "Goalie" is that team's at once.
func activate(user_home: bool, user_away: bool) -> String:
	if sel < 0 or sel >= n_items() or not enabled_at(sel, user_home, user_away):
		return ""
	var act := action_at(sel)
	if act == "goalie" and user_home != user_away:
		return "goalie_home" if user_home else "goalie_away"
	if not PAGES.has(act):
		return act
	page = act
	# (the team the player has comes first)
	sel = 1 if act in ["lines", "goalie"] and user_away and not user_home else 0
	return ""

## one page back; false on the menu itself
func back() -> bool:
	if page == "":
		return false
	var from := page
	page = ""
	sel = entries().map(func(e): return e[0]).find(from)
	return true

## opens the page an action is on, with it selected
func reveal(action: String) -> void:
	for p in PAGES:
		var at: int = PAGES[p].map(func(e): return e[0]).find(action)
		if at >= 0:
			page = p
			sel = at + (1 if oott and p == "" and at > 0 else 0)

## the question before leaving the match, by where it leads (the legacy dialog's lines; its "sports
## central" is the main menu now)
static func sports_lines(mode: int) -> Array:
	var first := "Returning to the main menu"
	if mode == 1:
		first = "Returning to the playoff tree"
	elif mode == 2:
		first = "Returning out of the game"
	return [first, "may lose this game's data.", "Do you wish to return?"]

## the question before the whole program ends
static func exit_lines() -> Array:
	return [quit_text("Quitting to the desktop", OS.has_feature("web")), "may lose this game's data.", "Do you wish to quit?"]

## currently pressed dismiss buttons from the split menu transport (A/B never dismiss)
static func dismiss_buttons() -> Array:
	return [false, false,
		Input.is_action_pressed("menu_c"),
		Input.is_action_pressed("menu_x")]

## the new-menu keyboard vocabulary in the Ui buffer's codes: Enter confirms or
## pages forward, Esc goes back. The C and X buttons are NOT characters: they are
## the configured menu_c/menu_x actions (the top controller profile's logical C/X
## wires, apply_menu), consumed as press edges by every screen through
## dismiss_buttons/_pause_pressed/_hub_buttons. So rebinding C/X to any physical
## key or gamepad button needs no code here, and a literal 'c'/'x' keystroke has
## no menu meaning unless it is itself the configured binding (in which case the
## action edge carries it). Never re-add the 0x43/0x63/0x58/0x78 codes.
static func is_confirm(k: int) -> bool:
	return k == MenuHub.ENTER

static func is_back(k: int) -> bool:
	return k == MenuHub.ESC

## dismissal keys of the new-menu screens (Enter/Esc; C/X come from the actions)
static func dismiss_keys() -> Array:
	return [MenuHub.ENTER, MenuHub.ESC]

## consume a keyboard buffer (Array of Ui buffer codes), true when it held a
## dismissal key. Always drains, so dismissal input never leaks into the next
## screen or back into the menu (no reopen, no accidental resume).
static func consume_dismiss(keys: Array) -> bool:
	var hit := false
	for k in keys:
		if k in dismiss_keys():
			hit = true
	keys.clear()
	return hit

## Game Settings reuses the Exhibition left-column settings content and
## behavior (FrontMenu.setting_specs/settings_entries/toggled_flags).
## These helpers expose that reuse for the menu layer and the tests.
static func settings_specs() -> Array:
	return FrontMenu.setting_specs()

static func settings_entries(flags: int, sound_device: int, sound_enabled: bool) -> Array:
	return FrontMenu.settings_entries(flags, sound_device, sound_enabled)

static func settings_toggle(flags: int, row: int, upward: bool) -> int:
	return FrontMenu.toggled_flags(flags, row, upward)

## Game Settings per-team rows, shared with the Exhibition team columns:
## Jersey picks the complete HOMEPALS/AWAYPALS record per team, Position Lock
## cycles the eight modes, the Player row below it names the locked skater
## (enabled in Player mode only), Goalie reads automatic while a skater lock
## holds and Manual under the Goalie lock (which takes the goalie itself).
## Pure model over the live match (m is the match node or any object with
## .sim), so tests drive it without a tree.
const SETTING_ROWS := ["Jersey", "Controller", "Cursor", "Position Lock", "Player",
	"Goalie", "Skaters", "Drop Pass", "Pass Hesitation", "Shot Hesitation"]

## changeable cells: the Player row only in Player mode, the Goalie row only
## Free (a skater lock forces automatic; the Goalie lock forces its own
## manual controls); every other row always.
static func setting_changeable(m, t: int, row: int) -> bool:
	match SETTING_ROWS[row]:
		"Player":
			return m.sim.pos_lock(t) == Sim.LOCK_PLAYER
		"Goalie":
			return m.sim.pos_lock(t) == Sim.LOCK_FREE
	return true

## the live value of one cell: actual match state, never defaults. The Player
## cell names the locked skater (dimmed unless Player mode); Goalie reads
## Auto while a skater lock forces it and Manual under the Goalie lock.
static func setting_value(m, t: int, row: int) -> String:
	var sim = m.sim
	match SETTING_ROWS[row]:
		"Jersey":
			return str(Sim.JERSEY_LABELS[clampi(sim.jersey_mode(t), 0, Sim.JERSEY_LABELS.size() - 1)])
		"Controller":
			return side_controller(m, t)
		"Cursor":
			return cursor_text(m, t)
		"Position Lock":
			return str(Sim.LOCK_LABELS[clampi(sim.pos_lock(t), 0, Sim.LOCK_LABELS.size() - 1)])
		"Player":
			for item in lock_players(m, t):
				if int((item as Dictionary)["roster"]) == sim.lock_player_roster(t):
					return str((item as Dictionary)["name"])
			return "-"
		"Goalie":
			return "Manual" if sim.manual_goalie_on(t) else "Auto"
		"Skaters":
			return str(clampi(sim.team_skaters[t], 0, 5))
		"Drop Pass":
			return "On" if sim.opt_drop_pass[t] else "Off"
		"Pass Hesitation":
			return "On" if sim.opt_pass_hesitation[t] else "Off"
		"Shot Hesitation":
			return "On" if sim.opt_shot_hesitation[t] else "Off"
	return ""

## cycle a value row (dir 1 forward, -1 back) with the Exhibition choices and write the same
## live state Exhibition configures at match start
static func settings_cycle(m, t: int, row: int, dir := 1) -> void:
	var sim = m.sim
	match SETTING_ROWS[row]:
		"Jersey":   # the chosen complete palette record (Home <-> Away)
			sim.opt_jersey[t] = Sim.JERSEY_AWAY if sim.jersey_mode(t) == Sim.JERSEY_HOME else Sim.JERSEY_HOME
		"Cursor":   # forward cycle through the four modes in display order
			sim.opt_cursor[t] = Sim.cursor_value_at(posmod(Sim.cursor_display_pos(sim.cursor_mode(t)) + dir, Sim.CURSOR_LABELS.size()))
		"Position Lock":   # forward cycle over the eight modes; control
			# re-pins at once (a goalie in hand is released to the lock)
			sim.opt_pos_lock[t] = posmod(sim.pos_lock(t) + dir, Sim.LOCK_LABELS.size())
			sim.lock_reconcile_team(t)
		"Player":   # forward cycle over the live roster (C/Enter convention)
			var plist := lock_players(m, t)
			if not plist.is_empty():
				var at := 0
				for i in plist.size():
					if int((plist[i] as Dictionary)["roster"]) == sim.lock_player_roster(t):
						at = posmod(i + dir, plist.size())
						break
				sim.opt_lock_player[t] = int((plist[at] as Dictionary)["roster"])
				sim.lock_reconcile_team(t)
		"Goalie":
			sim.opt_manual_goalie[t] = not sim.manual_goalie_on(t)
		"Skaters":
			sim.team_skaters[t] = posmod(clampi(sim.team_skaters[t], 0, 5) + dir, 6)
		"Drop Pass":
			sim.opt_drop_pass[t] = not sim.opt_drop_pass[t]
		"Pass Hesitation":
			sim.opt_pass_hesitation[t] = not sim.opt_pass_hesitation[t]
		"Shot Hesitation":
			sim.opt_shot_hesitation[t] = not sim.opt_shot_hesitation[t]

## UP/DOWN over the two columns: step row by row but land only on editable
## cells, so dimmed Player/Goalie rows never hold the selection; wraps at the
## ends like the other screens.
static func settings_move(m, sel: int, dir: int) -> int:
	var col := sel % 2
	var row := sel / 2
	for i in SETTING_ROWS.size():
		row = (row + (1 if dir >= 0 else -1) + SETTING_ROWS.size()) % SETTING_ROWS.size()
		if setting_changeable(m, col, row):
			break
	return row * 2 + col

## LEFT/RIGHT lands on the mirror cell, staying put when that cell is dimmed
static func settings_snap(m, want: int) -> int:
	if setting_changeable(m, want % 2, want / 2):
		return want
	return want / 2 * 2 + (want + 1) % 2

## the live roster behind the Player cell, roster order: [{roster, name}]
static func lock_players(m, t: int) -> Array:
	var sim = m.sim
	var team = sim.teams[t]
	var out: Array = []
	for r in 25:
		if Lines.roster_exists(team, r):
			var nm := ("%s %s" % [str(team.first_names[r]), str(team.last_names[r])]).strip_edges()
			if nm == "":
				nm = "#%d" % int(team.numbers[r])
			out.append({"roster": r, "name": nm})
	return out

## the controller name of a side: CPU when none, the saved profile whose live
## bindings match (captured like the Controllers screen compares them), else
## the remembered profile, or "Custom" for unmatched/default bindings.
static func side_controller(m, t: int) -> String:
	var sim = m.sim
	var prefix := ""
	if sim.user1_team - 1 == t:
		prefix = "p1"
	elif sim.user2_team - 1 == t:
		prefix = "p2"
	else:
		return "CPU"
	# capture() takes the bare prefix (it appends "_" + wire itself, inverse
	# to apply_to_player's "p1_"/"p2_" prefixes)
	var nm := profile_named(prefix)
	if nm != "":
		return nm
	# unmatched live bindings are custom/default, not a profile named "P1";
	# fall back to the profile remembered for this player when it still exists
	var remembered := Session.p1_profile if prefix == "p1" else Session.p2_profile
	var profiles := ControllerProfiles.load_all()
	for p in profiles:
		if str((p as Dictionary).get("name", "")) == remembered:
			return remembered
	return "Custom"

## the saved profile matching a player's live bindings, "" when custom.
static func profile_named(prefix: String) -> String:
	var profiles := ControllerProfiles.load_all()
	var cap: Dictionary = ControllerProfiles.capture(prefix, "")
	var cap_a: Dictionary = cap.get("actions", {})
	for p in profiles:
		var pa: Dictionary = (p as Dictionary).get("actions", {})
		var same := true
		for a in ControllerProfiles.ACTIONS:
			var b1: Dictionary = pa.get(a, {})
			var b2: Dictionary = cap_a.get(a, {})
			if int(b1.get("key", -1)) != int(b2.get("key", -1)) \
					or bool(b1.get("positional", false)) != bool(b2.get("positional", false)) \
					or int(b1.get("joy", -2)) != int(b2.get("joy", -2)):
				same = false
				break
		if same:
			return str((p as Dictionary).get("name", ""))
	return ""

## the cursor label mode of a side: the live Exhibition choice in display
## order ("name (active)" default; stored values keep the legacy numbers).
static func cursor_text(m, t: int) -> String:
	var sim = m.sim
	return str(Sim.CURSOR_LABELS[Sim.cursor_display_pos(sim.cursor_mode(t))])

## write the shared rules into the live match (the legacy Accept mirror;
## the line-change Auto switch travels explicitly since it lives outside
## option_flags). Turning lines off rests everybody like the original.
static func rules_apply(sim, flags: int, auto: bool) -> void:
	sim.opt_penalties = flags & 1 != 0
	sim.opt_offsides = flags & 2 != 0
	sim.opt_line_changes = flags & 4 != 0
	sim.opt_two_line_pass = flags & 8 != 0
	sim.injury_mode = LeagueSetup.injury_mode(flags)
	sim.injury_proneness = LeagueSetup.injury_prone_level(sim.injury_mode)
	sim.opt_injuries = sim.injury_mode != 0
	sim.opt_line_auto = flags & 4 != 0 and auto
	if not sim.opt_line_changes:
		for t in sim.teams:
			for i in 28:
				t.energy[i] = 0x1000
