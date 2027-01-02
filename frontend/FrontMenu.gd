class_name FrontMenu
extends RefCounted

const MenuInput := preload("res://ui/MenuInput.gd")
const HowToPlay := preload("res://frontend/HowToPlay.gd")
const SafeFile := preload("res://loaders/SafeFile.gd")
## The front menu (NHL_OLD_MENU unset): the loop that feeds it, and the data behind it. The hub, the
## matchup, Options, the lists and Edit lines are LockerRoom's (`locker`); the pages of their own
## (controllers, gallery, registry, credits, guide, online) lie over it on `fe.sheet`: open_screen.
##
## The three columns (`cols`: the match settings, the home and the away team) are a model only: rows
## of MenuHub.Entry values, changed through cycle_row, so that a value has the same side effects
## wherever it is changed. Workflows run through FrontEnd.dispatch and the existing screens, so no
## game logic is reimplemented here. The model builders are static and take explicit data, so tests
## drive them without a tree.
##
## A/B/C/X are the menu_a/b/c/x actions of ControllerProfiles.apply_menu. Gameplay reads the
## separate p1_*/p2_* wires (Controls.read).
##
## NHL_OLD_MENU=1 opens the original's menu bar and pause menu instead (FrontEnd, SettingsScreens,
## GameScreens). That one is frozen: it is kept as the port it is and gets none of the changes made
## here, so do not add settings, texts or fixes of the new menus to it.

## what `mode` is about to start
const MODE_EXHIBITION := 0
const MODE_PLAYOFFS := 1
const MODE_LEAGUE := 2

const SAVE_TYPES := ["Exhibition Game", "Playoff", "League"]

## the README's "Credits and acknowledgements" section, kept here so the game
## never has to read README.md at runtime (Markdown emphasis/link syntax rendered
## as plain text, wording unchanged)
const MOD_CREDITS := [
	"The NHL Hockey 95 PC mod is an independent fan project based on EA SPORTS NHL '95 PC (DOS).",
	"",
	"Created by khlsvr. Developed further by bbelgg since December 2026.",
	"",
	"It is not affiliated with or endorsed by Electronic Arts or the NHL.",
	"",
	"Acknowledgements",
	"",
	"swos - The SM-Liiga 92-93 roster set was prepared with reference to the NHL 94 Genesis ROM SM94.bin, created by swos. The ROM provided player and team roster information and team colour palettes as a starting reference for preparing the corresponding data for this mod.",
	"",
	"StaticEck - For providing earlier code, technical material, and assistance that helped inform the development of this project.",
	"",
	"Godot Engine - The engine of the game, by Juan Linietsky, Ariel Manzur and the Godot Engine contributors. Its license is at the end of this page.",
	"",
	"Licensing",
	"",
	"Original mod code and other project material that its contributors own and are entitled to license may be released under the MIT License.",
	"",
	"The MIT License does not extend to EA's original game code, game files, graphics, music, sound effects, or other copyrighted game material. It also does not automatically cover third-party contributions, roster data, palettes, or other material originating from external sources.",
	"",
	"Such material remains subject to the copyright and licensing terms of its respective rights holders. Third-party material and licensing exclusions are documented in PROVENANCE.md and NOTICE.",
	"",
	"EA SPORTS, NHL, and related trademarks and original game material belong to their respective rights holders.",
]

## the README's "A new approach to scoring and goalie rebounds" section, kept
## here so the game never has to read README.md at runtime (Markdown emphasis
## and code spans rendered as plain text, wording unchanged). Entries are typed
## so the renderer can keep the section headings and the two settings tables
## (name, range, full description) visually distinct from the paragraphs.
const GAMEPLAY_GUIDE_TITLE := "A new approach to scoring and goalie rebounds"
const GAMEPLAY_GUIDE := [
	{"kind": "text", "text": "In the classic console NHL '92-'94 games, as well as NHL '95 PC (DOS), one of the established scoring metas revolves around exploiting the goalie's limited save envelope. A shot or pass-shot that reaches the goal outside this envelope can result in a goal without the goalie being able to make a save."},
	{"kind": "text", "text": "Some familiar examples include cutting towards the crease from the corner and releasing a wind-up shot before the goalie can cover the far post; skating to the high slot with a player who has good shot accuracy and power and taking a slapshot towards the far corner; or performing a breakaway deke at the right moment to create an opening. There are several other variations of these techniques."},
	{"kind": "text", "text": "The mod introduces optional goalie coverage settings that can enlarge the goalie's save envelope, reducing the effectiveness of these established scoring techniques."},
	{"kind": "text", "text": "To compensate for the increased goalie coverage, a new rebound system has also been introduced. Dangerous shots can produce controlled rebounds in different directions, with varying speeds and trajectories. Some of these rebounds can result in goals, creating new scoring opportunities even against goalies with greatly increased coverage."},
	{"kind": "subheading", "text": "Custom goalie rebounds"},
	{"kind": "text", "text": "The custom rebound system can be enabled through the Goalie Rebounds setting. When set to Custom, Random, or Random ?, shots and goalbound pass-shots are evaluated using additional calculations."},
	{"kind": "text", "text": "These calculations consider the time between the shot release and the puck reaching the goalie. The result determines whether the attempt enters the new dangerous shot path."},
	{"kind": "text", "text": "If an attempt is classified as dangerous, the custom rebound calculations determine its outcome. Otherwise, the original game mechanics determine what happens when the puck reaches the goalie."},
	{"kind": "text", "text": "The following settings control the probability of entering the dangerous-shot path:"},
	{"kind": "setting", "name": "Blue Line", "range": "0-100%", "desc": "Sets the base probability at the furthest distance from which a shot can enter the dangerous-shot path. This corresponds to the blue-line area near the boards."},
	{"kind": "setting", "name": "Goal Crease", "range": "0-100%", "desc": "Sets the base probability for a shot taken from the goal crease. This value should generally be higher than the Blue Line value. Probabilities between the two distances are linearly interpolated."},
	{"kind": "setting", "name": "Traffic Bonus Per Plr", "range": "0-100%", "desc": "Adds to the base probability for each eligible player positioned between the shooter and the goal, measured along a straight line. Players must be sufficiently close to this line (exactly within 40 pixels)."},
	{"kind": "setting", "name": "Shot Accuracy Bonus", "range": "0-100%", "desc": "Adds a bonus based on the shot accuracy attribute of the shooter. Higher shot accuracy results in a bonus closer to the configured maximum."},
	{"kind": "setting", "name": "Shot Velocity Bonus", "range": "0-100%", "desc": "Adds a bonus based on the shot or pass-shot velocity at the moment of release. Higher velocity results in a bonus closer to the configured maximum."},
	{"kind": "setting", "name": "Goalie Skill Rebound Bonus", "range": "0-100%", "desc": "Reduces the probability of entering the dangerous-shot path, based on the goalie's attributes. The configured value determines the maximum deduction from the probability after it has been clamped to 100%."},
	{"kind": "text", "text": "The goalie skill bonus is calculated using a weighted combination of the following attributes:"},
	{"kind": "attr", "name": "Puck Control", "value": "30%"},
	{"kind": "attr", "name": "Glove High", "value": "15%"},
	{"kind": "attr", "name": "Glove Low", "value": "10%"},
	{"kind": "attr", "name": "Glove Right", "value": "10%"},
	{"kind": "attr", "name": "Stick Left", "value": "10%"},
	{"kind": "attr", "name": "Stick Right", "value": "10%"},
	{"kind": "attr", "name": "Agility", "value": "10%"},
	{"kind": "attr", "name": "Defensive Ability", "value": "5%"},
	{"kind": "text", "text": "Together, these attributes determine how much the goalie's skills can reduce the dangerous-shot probability."},
	{"kind": "text", "text": "Once an attempt enters the dangerous-shot path, the system determines the rebound outcome using three distribution settings:"},
	{"kind": "setting", "name": "Cornerward Rbd", "range": "0-100%", "desc": "Determines the probability of a rebound towards the nearer corner. The puck is deflected at a varying angle, velocity, and height."},
	{"kind": "setting", "name": "Rinkward Rbd", "range": "0-100%", "desc": "Determines the probability of a rebound towards centre ice. The puck is deflected at a varying angle, velocity, and height."},
	{"kind": "setting", "name": "Goalward Rbd", "range": "0-100%", "desc": "Determines the probability of a rebound towards the goal. The puck travels at a varying velocity and height, and will almost always end up in the net."},
	{"kind": "text", "text": "The three rebound distribution values always total 100%."},
	{"kind": "subheading", "text": "Goalie coverage"},
	{"kind": "text", "text": "Goalie coverage can be configured independently using three options:"},
	{"kind": "bullet", "text": "Original: Retains the original game's goalie save envelope."},
	{"kind": "bullet", "text": "Bigger: Enlarges the goalie's save envelope, allowing it to cover a larger portion of the goal."},
	{"kind": "bullet", "text": "Exaggerated: Expands the save envelope to cover practically the entire goal."},
	{"kind": "text", "text": "With Exaggerated coverage, scoring through conventional shots becomes almost impossible. However, when Custom or Random goalie rebounds are enabled, an outcome resolving to a goalward rebound can still produce a goal."},
]

var _lines_ed: FrontLineEditor = null
var lines_ed: FrontLineEditor:                 # see frontend/FrontLineEditor.gd
	get:
		if _lines_ed == null:
			_lines_ed = FrontLineEditor.new(self)
		return _lines_ed
var fe = null
var ui: Ui = null
var le := [null, null]          # ExLineEdit per side (0 home, 1 away), lazy via le_ensure
var mode := MODE_EXHIBITION
var active_col := 0            # the column cycle_row changes, 0..2
var cols: Array = []           # 3 MenuHub (single-page stacks)
var saved := []                # [{kind, name}] of the saved-games list
var saved_hub: MenuHub = null
var online: OnlineScreen = null  # Play Online (the lobby; docs/ONLINE.md)
var room_wanted := ""            # the room of an invite link, for the next Play Online
var setup: ControlSetup = null  # controller configuration state while open
var _credits_c_prev := false   # menu-C edge state for the credits wait loop
var profiles_cache: Array = []  # profile names for the exhibition rows
var ex := {}                   # exhibition working state (see reset_exhibition)
var roster_db: Database = null  # home-side Exhibition database (compat alias)
var roster_dbs: Array = [null, null]  # per-side Exhibition databases
var btn_prev := [false, false, false, false]   # edge state for the menu_a/b/c/x poll below
var menu_in: MenuInput = MenuInput.new()   # menu-master keyboard/gamepad precedence
var pads_seen: Array = []          # the pads connected when the profiles were read
var locker: LockerRoom = null  # the hub, matchup, Options and lists of run(); null: the models alone (tests)
var view: MenuView = null      # node-based 1920x1080 renderer (Task 3)

func _init(f = null) -> void:
	fe = f
	if fe != null:
		ui = fe.ui

# ---------------------------------------------------------------------------------------------
# exhibition settings rows (the pairs of Game -> Exhibition Settings, with
# Period Length first and the remaining rows in dialog order)
# ---------------------------------------------------------------------------------------------

## setting row specs: label, option_flags bit (-1 = period length, handled specially;
## -2 = camera, a session rendering preference outside option_flags, like line_auto;
## -5 = goalie envelope, another session-scoped Exhibition/League choice;
## -10 = goalie rebounds, another session-scoped Exhibition/League choice;
## -6 = shot power, yet another session-scoped Exhibition/League choice;
## -7 = speed, yet another session-scoped Exhibition/League choice;
## -8 = pass speed, yet another session-scoped Exhibition/League choice;
## -9 = over glass shots, the same kind of choice)
static func setting_specs() -> Array:
	var out := [
		["Period Length", -1],
		["Penalties", 0], ["Offsides", 1], ["Line Changes", 2], ["Two Line Pass", 3],
		["Injuries", -4],
		["Camera", -2],
		["Shot Power", -6],
		["Speed", -7],
		["Pass Speed", -8],
		["Over Glass Shots", -9],
		["Goalie Envelope", -5],
		["Goalie Rebounds", -10],
	]
	# the dangerous-rebound sub-settings are part of the Goalie Rebounds
	# row: inserted immediately after Goalie Rebounds for Custom, Random and
	# Random ?; hidden when Original. Music, Sound and Digitized Speech always
	# remain the final three consecutive entries.
	if MatchSettings.goalie_rebounds >= 1:
		out.append(["Blue Line", -11])
		out.append(["Goal Crease", -12])
		out.append(["Traffic Bonus Per Plr", -13])
		out.append(["Shot Accuracy Bonus", -14])
		out.append(["Shot Velocity Bonus", -15])
		out.append(["Goalie Skill Rebound Bonus", -18])
		out.append(["Cornerward Rbd", -16])
		out.append(["Rinkward Rbd", -19])
		out.append(["Goalward Rbd", -17])
	out.append(["Music", 6])
	out.append(["Sound", 7])
	out.append(["Digitized Speech", 8])
	return out

## build the Match Settings page fresh from live Session values; used as the
## MenuHub build callable so toggling Goalie Rebounds (Original<->Tweaked)
## reveals/hides the subordinate settings and cycled percentages are reflected.
static func _match_settings_build() -> MenuHub.Menu:
	return MenuHub.Menu.new("Match Settings", settings_entries(Session.option_flags, Session.sound_device, Session.sound_enabled))

## Line Changes value index: 0 Off (bit 2 clear), 1 On, 2 Auto (bit 2 set
## plus the session Auto switch). The persisted rule is only On/Off; Auto is
## session-scoped (MatchSettings.line_auto), so old saves keep their meaning.
static func line_value(flags: int) -> int:
	if flags & 4 == 0:
		return 0
	return 2 if MatchSettings.line_auto else 1

## the three Line Changes labels in value order
static func line_options() -> PackedStringArray:
	return PackedStringArray(["Off", "On", "Auto"])

## build the Match Settings rows from raw flags (pure except the session Auto
## switch on the Line Changes row)
static func settings_entries(flags: int, sound_device: int, sound_enabled: bool) -> Array:
	var out: Array = []
	for spec in setting_specs():
		var bit: int = spec[1]
		if bit == -2:
			out.append(MenuHub.Entry.new(spec[0], "", true, null, Callable(),
				PackedStringArray(MatchSettings.CAM_LABELS), MatchSettings.camera_clamped(MatchSettings.camera)))
			continue
		if bit == -4:
			out.append(MenuHub.Entry.new("Injuries", "", true, null, Callable(),
				PackedStringArray(LeagueSetup.INJURY_OPTIONS), LeagueSetup.injury_mode(flags)))
			continue
		if bit == -5:
			out.append(MenuHub.Entry.new(spec[0], "", true, null, Callable(),
				PackedStringArray(MatchSettings.GOALIE_ENVELOPE_LABELS), MatchSettings.goalie_envelope))
			continue
		if bit == -10:
			out.append(MenuHub.Entry.new(spec[0], "", true, null, Callable(),
				PackedStringArray(MatchSettings.GOALIE_REBOUNDS_LABELS), MatchSettings.goalie_rebounds))
			continue
		if bit == -6:
			out.append(MenuHub.Entry.new(spec[0], "", true, null, Callable(),
				PackedStringArray(MatchSettings.SHOT_POWER_LABELS), MatchSettings.shot_power))
			continue
		if bit == -7:
			out.append(MenuHub.Entry.new(spec[0], "", true, null, Callable(),
				PackedStringArray(MatchSettings.SPEED_LABELS), MatchSettings.speed))
			continue
		if bit == -8:
			out.append(MenuHub.Entry.new(spec[0], "", true, null, Callable(),
				PackedStringArray(MatchSettings.PASS_SPEED_LABELS), MatchSettings.pass_speed))
			continue
		if bit == -9:
			out.append(MenuHub.Entry.new(spec[0], "", true, null, Callable(),
				PackedStringArray(MatchSettings.OVER_GLASS_LABELS), MatchSettings.over_glass_shots))
			continue
		if bit == -11:
			var mode := MatchSettings.goalie_rebounds
			var en := mode == 1   # editable only in Custom mode
			var labels := MatchSettings.goalie_rebound_blue_labels()
			var vi := MatchSettings.goalie_rebound_blue_index(MatchSettings.goalie_rebound_pct_blue)
			if mode == 3:
				labels = PackedStringArray(["?"])
				vi = 0
			out.append(MenuHub.Entry.new(spec[0], "", en, null, Callable(),
				labels, vi))
			continue
		if bit == -12:
			var mode := MatchSettings.goalie_rebounds
			var en := mode == 1   # editable only in Custom mode
			var labels := MatchSettings.goalie_rebound_blue_labels()
			var vi := MatchSettings.goalie_rebound_blue_index(MatchSettings.goalie_rebound_pct_crease)
			if mode == 3:
				labels = PackedStringArray(["?"])
				vi = 0
			out.append(MenuHub.Entry.new(spec[0], "", en, null, Callable(),
				labels, vi))
			continue
		if bit == -13:
			var mode := MatchSettings.goalie_rebounds
			var en := mode == 1   # editable only in Custom mode
			var labels := MatchSettings.goalie_rebound_pct_labels()
			var vi := MatchSettings.goalie_rebound_pct_index(MatchSettings.goalie_rebound_traffic_bonus_pct)
			if mode == 3:
				labels = PackedStringArray(["?"])
				vi = 0
			out.append(MenuHub.Entry.new(spec[0], "", en, null, Callable(),
				labels, vi))
			continue
		if bit == -14:
			var mode := MatchSettings.goalie_rebounds
			var en := mode == 1   # editable only in Custom mode
			var labels := MatchSettings.goalie_rebound_pct_labels()
			var vi := MatchSettings.goalie_rebound_pct_index(MatchSettings.goalie_rebound_accuracy_bonus_pct)
			if mode == 3:
				labels = PackedStringArray(["?"])
				vi = 0
			out.append(MenuHub.Entry.new(spec[0], "", en, null, Callable(),
				labels, vi))
			continue
		if bit == -15:
			var mode := MatchSettings.goalie_rebounds
			var en := mode == 1   # editable only in Custom mode
			var labels := MatchSettings.goalie_rebound_pct_labels()
			var vi := MatchSettings.goalie_rebound_pct_index(MatchSettings.goalie_rebound_velocity_bonus_pct)
			if mode == 3:
				labels = PackedStringArray(["?"])
				vi = 0
			out.append(MenuHub.Entry.new(spec[0], "", en, null, Callable(),
				labels, vi))
			continue
		if bit == -18:
			var mode := MatchSettings.goalie_rebounds
			var en := mode == 1   # editable only in Custom mode
			var labels := MatchSettings.goalie_skill_rebound_bonus_labels()
			var vi := MatchSettings.goalie_skill_rebound_bonus_index(MatchSettings.goalie_skill_rebound_bonus_pct)
			if mode == 3:
				labels = PackedStringArray(["?"])
				vi = 0
			out.append(MenuHub.Entry.new(spec[0], "", en, null, Callable(),
				labels, vi))
			continue
		if bit == -16:
			var mode := MatchSettings.goalie_rebounds
			var en := mode == 1   # editable only in Custom mode
			var labels := MatchSettings.goalie_rebound_pct_labels()
			var vi := MatchSettings.goalie_rebound_pct_index(MatchSettings.goalie_rebound_cornerward_pct)
			if mode == 3:
				labels = PackedStringArray(["?"])
				vi = 0
			out.append(MenuHub.Entry.new(spec[0], "", en, null, Callable(),
				labels, vi))
			continue
		if bit == -19:
			var mode := MatchSettings.goalie_rebounds
			var en := mode == 1   # editable only in Custom mode
			var labels := MatchSettings.goalie_rebound_pct_labels()
			var vi := MatchSettings.goalie_rebound_pct_index(MatchSettings.goalie_rebound_rinkward_pct)
			if mode == 3:
				labels = PackedStringArray(["?"])
				vi = 0
			out.append(MenuHub.Entry.new(spec[0], "", en, null, Callable(),
				labels, vi))
			continue
		if bit == -17:
			var mode := MatchSettings.goalie_rebounds
			# Goalward is always calculated from Cornerward + Rinkward, so this
			# row is permanently read-only (drawn dimmed by the menu renderers).
			var en := false
			var labels := MatchSettings.goalie_rebound_pct_labels()
			var vi := MatchSettings.goalie_rebound_pct_index(MatchSettings.goalie_rebound_goalward_pct)
			if mode == 3:
				labels = PackedStringArray(["?"])
				vi = 0
			out.append(MenuHub.Entry.new(spec[0], "", en, null, Callable(),
				labels, vi))
			continue
		if bit < 0:
			var at := MatchSettings.period_index(flags)
			out.append(MenuHub.Entry.new("Period Length", "", true, null, Callable(), PackedStringArray(MatchSettings.PERIOD_OPTIONS), at))
			continue
		var en := true
		if bit >= 6 and sound_device == 0x10:
			en = false
		if bit == 8 and not sound_enabled:
			en = false
		if spec[0] == "Line Changes":
			out.append(MenuHub.Entry.new(spec[0], "", en, null, Callable(),
				line_options(), line_value(flags)))
			continue
		var e := MenuHub.Entry.new(spec[0], "", en, null, Callable(),
			PackedStringArray(["Off", "On"]), 1 if flags & (1 << bit) else 0)
		out.append(e)
	return out

## write one toggled row back into flags (pure helper for tests and the loop,
## except the session Auto switch it maintains for the Line Changes row)
static func toggled_flags(flags: int, row: int, upward: bool) -> int:
	var bit: int = setting_specs()[row][1]
	if bit == -2:
		# Camera: the session rendering preference cycles in menu order and
		# persists to settings.cfg; option_flags never carries it
		MatchSettings.camera_cycle(1 if upward else -1)
		MatchSettings.save_camera()
		return flags
	if bit == -4:
		var n := LeagueSetup.INJURY_OPTIONS.size()
		var mode := (LeagueSetup.injury_mode(flags) + (1 if upward else -1) + n) % n
		return LeagueSetup.set_injury_mode(flags, mode)
	if bit == -5:
		# Goalie Envelope: session-scoped Exhibition/League choice; option_flags
		# and the league setup never carry it
		MatchSettings.goalie_envelope_cycle(1 if upward else -1)
		return flags
	if bit == -10:
		for i in _steps(upward, MatchSettings.GOALIE_REBOUNDS_LABELS.size()):
			MatchSettings.goalie_rebounds_toggle()
		return flags
	# Random / Random ? generated values are read-only: never edit them.
	if MatchSettings.goalie_rebounds >= 2 and bit in [-11, -12, -13, -14, -15, -16, -17, -18, -19]:
		return flags
	if bit == -11:
		MatchSettings.goalie_rebound_pct_blue = MatchSettings.goalie_rebound_pct_cycle(
			MatchSettings.goalie_rebound_pct_blue, MatchSettings.goalie_rebound_blue_labels(), 1 if upward else -1)
		MatchSettings.goalie_rebound_normalize_anchors(true)
		MatchSettings.goalie_rebound_save_cfg()
		return flags
	if bit == -12:
		MatchSettings.goalie_rebound_pct_crease = MatchSettings.goalie_rebound_pct_cycle(
			MatchSettings.goalie_rebound_pct_crease, MatchSettings.goalie_rebound_blue_labels(), 1 if upward else -1)
		MatchSettings.goalie_rebound_normalize_anchors(false)
		MatchSettings.goalie_rebound_save_cfg()
		return flags
	if bit == -13:
		MatchSettings.goalie_rebound_traffic_bonus_pct = MatchSettings.goalie_rebound_pct_cycle(
			MatchSettings.goalie_rebound_traffic_bonus_pct, MatchSettings.goalie_rebound_pct_labels(), 1 if upward else -1)
		MatchSettings.goalie_rebound_save_cfg()
		return flags
	if bit == -14:
		MatchSettings.goalie_rebound_accuracy_bonus_pct = MatchSettings.goalie_rebound_pct_cycle(
			MatchSettings.goalie_rebound_accuracy_bonus_pct, MatchSettings.goalie_rebound_pct_labels(), 1 if upward else -1)
		MatchSettings.goalie_rebound_save_cfg()
		return flags
	if bit == -15:
		MatchSettings.goalie_rebound_velocity_bonus_pct = MatchSettings.goalie_rebound_pct_cycle(
			MatchSettings.goalie_rebound_velocity_bonus_pct, MatchSettings.goalie_rebound_pct_labels(), 1 if upward else -1)
		MatchSettings.goalie_rebound_save_cfg()
		return flags
	if bit == -18:
		MatchSettings.goalie_skill_rebound_bonus_pct = MatchSettings.goalie_skill_rebound_bonus_cycle(
			MatchSettings.goalie_skill_rebound_bonus_pct, 1 if upward else -1)
		MatchSettings.goalie_rebound_save_cfg()
		return flags
	if bit == -16:
		MatchSettings.goalie_rebound_cornerward_cycle(1 if upward else -1)
		MatchSettings.goalie_rebound_save_cfg()
		return flags
	if bit == -19:
		MatchSettings.goalie_rebound_rinkward_cycle(1 if upward else -1)
		MatchSettings.goalie_rebound_save_cfg()
		return flags
	if bit == -17:
		# Goalward is calculated automatically and is never edited directly.
		return flags
	if bit == -6:
		# Shot Power: session-scoped Exhibition/League choice; option_flags and
		# the league setup never carry it
		for i in _steps(upward, MatchSettings.SHOT_POWER_LABELS.size()):
			MatchSettings.shot_power_toggle()
		return flags
	if bit == -7:
		# Speed: session-scoped Exhibition/League choice; option_flags and the
		# league setup never carry it
		for i in _steps(upward, MatchSettings.SPEED_LABELS.size()):
			MatchSettings.speed_toggle()
		return flags
	if bit == -8:
		# Pass Speed: session-scoped Exhibition/League choice; option_flags and
		# the league setup never carry it
		MatchSettings.pass_speed_toggle()
		return flags
	if bit == -9:
		# Over Glass Shots: session-scoped Exhibition/League choice; the league
		# setup trailer carries it
		MatchSettings.over_glass_toggle()
		return flags
	if bit < 0:
		var at := (MatchSettings.period_index(flags) + (1 if upward else -1) + MatchSettings.PERIOD_OPTIONS.size()) % MatchSettings.PERIOD_OPTIONS.size()
		return (flags & ~(MatchSettings.PERIOD_EXT | (3 << 10))) | MatchSettings.period_flags(at)
	if setting_specs()[row][0] == "Line Changes":
		# Off -> On -> Auto -> Off (and back): the persisted bit carries
		# On/Off, the session switch the Auto modifier
		var at := (line_value(flags) + (1 if upward else -1) + 3) % 3
		if at == 0:
			MatchSettings.line_auto = false
			return flags & ~4
		if at == 1:
			MatchSettings.line_auto = false
			return flags | 4
		MatchSettings.line_auto = true
		return flags | 4
	return flags ^ (1 << bit)

## how often a value that only steps forward has to for one step up or down
static func _steps(upward: bool, n: int) -> int:
	return 1 if upward else n - 1

## Music rows drive live audio (nothing else does: the menu has no sfx channel,
## and toggling Sound must never alter the music channel)
static func needs_audio_apply(row: int) -> bool:
	return setting_specs()[clampi(row, 0, setting_specs().size() - 1)][1] == 6

## apply a music toggle to the menu audio at once (the legacy Accept mirror:
## off stops the loop, on restarts the desk tune). stop_loop() clears loop_name,
## so a bare play_loop(loop_name) can never resume: resolve the current desk tune
## the way draw_background picks it. The sfx flag has no menu-time channel and
## flows to the match through the saved option_flags.
func apply_audio() -> void:
	if Session.option_flags & 0x40:
		if not fe.loop_playing():
			var tune: String = fe.loop_name
			if tune == "":
				tune = "tonights" if fe.desk_toggle else "maindesk"
			fe.play_loop(tune)
	else:
		fe.stop_loop()

# ---------------------------------------------------------------------------------------------
# teams (the 1994-95 database set, alphabetical by displayed name)
# ---------------------------------------------------------------------------------------------

## [[team index, displayed name]] sorted alphabetically; db null gives []
static func team_list(db: Database) -> Array:
	var out: Array = []
	if db == null:
		return out
	for i in db.team_count():
		var t = db.load_team(i)
		if t != null:
			out.append([i, t.city])
	out.sort_custom(func(a, b): return (a[1] as String) < (b[1] as String))
	return out

## position of a team index in the sorted list (0 when missing)
static func team_pos(teams: Array, idx: int) -> int:
	for i in teams.size():
		if int(teams[i][0]) == idx:
			return i
	return 0

## next team position stepping dir with wrap, skipping a same-team all-star pairing
## exactly like the locker room (GameScreens._step for n == 0x1c)
static func step_team(pos: int, other: int, dir: int, n: int) -> int:
	if n <= 0:
		return 0
	var p := (pos + dir + n) % n
	if p == other and p > 25:
		p = (p + dir + n) % n
	return p

# ---------------------------------------------------------------------------------------------
# team columns
# ---------------------------------------------------------------------------------------------

## controller options for one side: the saved profile names plus CPU (a profile
## cannot serve both teams, like the old Keyboard/Mouse exclusion)
static func ctl_options(other: String, profiles: PackedStringArray) -> PackedStringArray:
	var out := PackedStringArray()
	for c in profiles:
		if c != other:
			out.append(c)
	out.append("CPU")
	return out

## the rows of team_entries that hold a value, in its order: a row is found by its name
const TEAM_ROWS := ["Set", "Team", "Jersey", "Controller", "Cursor", "Position Lock", "Player", "Goalie", "Skaters",
	"Drop Pass", "Pass Hesitation", "Shot Hesitation"]

## column rows for one side; st holds controller/goalie/skaters/bc/team_pos keys.
## lock_list parallels the Player row values: [{roster, name}] valid skaters.
static func team_entries(st: Dictionary, other_ctl: String, teams: Array, profiles: PackedStringArray,
		lock_list: Array = [], set_index: int = -1, jersey_default: int = Sim.JERSEY_HOME) -> Array:
	var copts := ctl_options(other_ctl, profiles)
	var names := PackedStringArray()
	for t in teams:
		names.append(t[1])
	var skaters := PackedStringArray(["0", "1", "2", "3", "4", "5"])
	var lock_idx := clampi(int(st.get("lock", 0)), 0, Sim.LOCK_LABELS.size() - 1)
	var pnames := PackedStringArray()
	var rosters: Array = []
	for item in lock_list:
		rosters.append(int((item as Dictionary).get("roster", -1)))
		pnames.append(str((item as Dictionary).get("name", "?")))
	if pnames.is_empty():
		pnames = PackedStringArray(["-"])
		rosters = [-1]
	var lp := lock_list_value(rosters, int(st.get("lock_player", -1)))
	return [
		MenuHub.Entry.new("Set", "", true, null, Callable(),
			RosterSets.installed_names(),
			maxi(0, RosterSets.installed().find(set_index if set_index >= 0 else Session.exhibition_set))),
		MenuHub.Entry.new("Team", "", true, null, Callable(), names, clampi(int(st.get("team_pos", 0)), 0, maxi(0, names.size() - 1))),
		MenuHub.Entry.new("Jersey", "", true, null, Callable(), PackedStringArray(Sim.JERSEY_LABELS),
			clampi(int(st.get("jersey", jersey_default)), Sim.JERSEY_HOME, Sim.JERSEY_AWAY)),
		MenuHub.Entry.new("Controller", "", true, null, Callable(), copts, maxi(0, copts.find(st.get("controller", "CPU")))),
		MenuHub.Entry.new("Cursor", "", true, null, Callable(), PackedStringArray(Sim.CURSOR_LABELS), Sim.cursor_display_pos(int(st.get("cursor", 1)))),
		MenuHub.Entry.new("Position Lock", "", true, null, Callable(), PackedStringArray(Sim.LOCK_LABELS), lock_idx),
		MenuHub.Entry.new("Player", "", lock_idx == Sim.LOCK_PLAYER, null, Callable(), pnames, lp),
		MenuHub.Entry.new("Goalie", "", lock_idx == Sim.LOCK_FREE, null, Callable(), PackedStringArray(["Auto", "Manual"]), 1 if lock_idx == Sim.LOCK_GOALIE else int(st.get("goalie", 0))),
		MenuHub.Entry.new("Skaters", "", true, null, Callable(), skaters, clampi(int(st.get("skaters", 5)), 0, 5)),
		MenuHub.Entry.new("Drop Pass", "", true, null, Callable(),
			PackedStringArray(["Off", "On"]), int(st.get("drop_pass", 0))),
		MenuHub.Entry.new("Pass Hesitation", "", true, null, Callable(),
			PackedStringArray(["Off", "On"]), int(st.get("pass_hesitation", 0))),
		MenuHub.Entry.new("Shot Hesitation", "", true, null, Callable(),
			PackedStringArray(["Off", "On"]), int(st.get("shot_hesitation", 0))),
		MenuHub.Entry.new("edit lines - hidden", "", true),
	]

## value index for a saved roster selection: its slot in the list, else first
static func lock_list_value(rosters: Array, saved: int) -> int:
	for i in rosters.size():
		if int(rosters[i]) == saved:
			return i
	return 0

## valid skaters for the Player row, roster order: [{roster, name}].
## info null (unit tests) yields an empty list (the row shows "-").
static func lock_player_list(info) -> Array:
	var out: Array = []
	if info == null:
		return out
	for r in 25:
		var p = info.player(r)
		if p != null:
			var nm := ("%s %s" % [str(p.first), str(p.last)]).strip_edges()
			out.append({"roster": r, "name": nm if nm != "" else "#%d" % int(p.number)})
	return out

## clamp a side's saved player selection to its roster (team changed or the
## entry is stale): the saved identity stands when valid, else the first entry
static func lock_validate(st: Dictionary, lock_list: Array) -> int:
	var saved := int(st.get("lock_player", -1))
	for item in lock_list:
		if int((item as Dictionary).get("roster", -2)) == saved:
			return saved
	if lock_list.is_empty():
		return -1
	return int((lock_list[0] as Dictionary).get("roster", 0))

# ---------------------------------------------------------------------------------------------
# saved games (discovery reused from the saved-game popup)
# ---------------------------------------------------------------------------------------------

## [{kind, name}] across exhibition saves (.NHL), series (.PO) and leagues (.LP)
static func saved_list(saves: PackedStringArray, series: PackedStringArray, leagues: PackedStringArray) -> Array:
	var out: Array = []
	for n in saves:
		out.append({"kind": 0, "name": n})
	for n in series:
		out.append({"kind": 1, "name": n})
	for n in leagues:
		out.append({"kind": 2, "name": n})
	return out

static func saved_title(s: Dictionary) -> String:
	return "%s - %s" % [s["name"], SAVE_TYPES[clampi(int(s["kind"]), 0, 2)]]

static func saved_menu(entries: Array) -> MenuHub.Menu:
	var rows: Array = []
	if entries.is_empty():
		rows.append(MenuHub.Entry.new("(no saved games)", "", false))
	for s in entries:
		rows.append(MenuHub.Entry.new(saved_title(s)))
	return MenuHub.Menu.new("Saved Games", rows)

# ---------------------------------------------------------------------------------------------
# runtime screen (needs the FrontEnd: drawing, input, workflows)
# ---------------------------------------------------------------------------------------------

## exhibition working state from the session and the environment defaults; each
## human side takes the first saved profile, CPU sides stay CPU
func reset_exhibition() -> void:
	var home_teams := _load_side_set(0, Session.exhibition_set_for(0))
	var away_teams := _load_side_set(1, Session.exhibition_set_for(1))
	var mg := OS.get_environment("NHL_MANUAL_GOALIE") != "0"
	var bc := OS.get_environment("NHL_BC_RELEASE") == "1"
	reload_profiles()
	ex = {
		# "teams" stays the home list for older helpers/tests; each side owns
		# its list so different roster sets can be selected in one match.
		"teams": home_teams,
		"teams_home": home_teams,
		"teams_away": away_teams,
		"home": {"controller": _side_profile(true), "goalie": 1 if mg else 0, "skaters": 5,
			"shot_hesitation": 0, "pass_hesitation": 0, "drop_pass": 0, "cursor": 1, "lock": 0, "lock_player": 0,
			"jersey": Sim.JERSEY_HOME,
			"team_pos": team_pos(home_teams, Session.home_team)},
		"away": {"controller": _side_profile(false), "goalie": 1 if mg else 0, "skaters": 5,
			"shot_hesitation": 0, "pass_hesitation": 0, "drop_pass": 0, "cursor": 1, "lock": 0, "lock_player": 0,
			"jersey": Sim.JERSEY_AWAY,
			"team_pos": team_pos(away_teams, Session.away_team)},
	}

## what is kept of each team's column between two starts of the game: its roster set and team, and the
## rows below. Not the controller: who plays is settled by what is in the player's hand
const KEPT := ["jersey", "goalie", "skaters", "shot_hesitation", "pass_hesitation", "drop_pass", "cursor", "lock", "lock_player"]
const KEPT_MOST := {"jersey": 1, "goalie": 1, "skaters": 5, "shot_hesitation": 1, "pass_hesitation": 1, "drop_pass": 1,
	"cursor": 3, "lock": 7, "lock_player": 27}
const KEPT_SECTION := "exhibition"

func save_exhibition(path := MatchSettings.CAM_SETTINGS_PATH) -> void:
	var cfg := ConfigFile.new()
	cfg.load(path)
	for side in 2:
		var name: String = ["home", "away"][side]
		var st: Dictionary = ex[name]
		var teams := _side_teams(side)
		cfg.set_value(KEPT_SECTION, name + "_set", Session.exhibition_set_for(side))
		if not teams.is_empty():
			cfg.set_value(KEPT_SECTION, name + "_team", int(teams[clampi(int(st["team_pos"]), 0, teams.size() - 1)][0]))
		for k in KEPT:
			cfg.set_value(KEPT_SECTION, "%s_%s" % [name, k], int(st.get(k, 0)))
	SafeFile.write(path, cfg.encode_to_text().to_utf8_buffer())

## the choices of the last visit over those of reset_exhibition()
func load_exhibition(path := MatchSettings.CAM_SETTINGS_PATH) -> void:
	var cfg := ConfigFile.new()
	if cfg.load(path) != OK or not cfg.has_section(KEPT_SECTION):
		return
	for side in 2:
		var name: String = ["home", "away"][side]
		var st: Dictionary = ex[name]
		var set_index := int(cfg.get_value(KEPT_SECTION, name + "_set", 0))
		if set_index != Session.exhibition_set_for(side):
			ex["teams_" + name] = _load_side_set(side, set_index)
		st["team_pos"] = team_pos(_side_teams(side), int(cfg.get_value(KEPT_SECTION, name + "_team",
			Session.home_team if side == 0 else Session.away_team)))
		for k in KEPT:
			if k == "goalie" and OS.has_environment("NHL_MANUAL_GOALIE"):
				continue
			st[k] = clampi(int(cfg.get_value(KEPT_SECTION, "%s_%s" % [name, k], st[k])), -1 if k == "lock_player" else 0, KEPT_MOST[k])
	ex["teams"] = _side_teams(0)

## the profile a side shows for the current session: the first one when human, and for the away side
## of two humans another one
func _side_profile(home: bool) -> String:
	var name := _side_human(home)
	if home or name == "CPU" or _side_human(true) == "CPU":
		return name
	var profiles := ControllerProfiles.load_all()
	var other := ControllerProfiles.other_profile(profiles, name, ControllerProfiles.pad_devices(profiles, ControllerProfiles.connected_pads()))
	return other if other != "" else "CPU"

func _side_human(home: bool) -> String:
	var idx := Session.home_team if home else Session.away_team
	for p in 2:
		var team := Session.p1_team if p == 0 else Session.p2_team
		var dev := Session.p1_device if p == 0 else Session.p2_device
		var side := Session.p1_side if p == 0 else Session.p2_side
		var want := Session.home_team if side == 0 else Session.away_team
		if team == idx and dev != 0x10 and want == idx:
			return profiles_cache[0] if not profiles_cache.is_empty() else "CPU"
	return "CPU"

func rebuild_columns() -> void:
	var home_teams := _side_teams(0)
	var away_teams := _side_teams(1)
	var home: Dictionary = ex["home"]
	var away: Dictionary = ex["away"]
	var profs := PackedStringArray(profiles_cache)
	# the Player row follows its side's roster: validate the saved selection
	# (a team change can orphan it) and hand the live list to the entries
	var home_list := lock_player_list(_lock_team_info(0, home, home_teams))
	var away_list := lock_player_list(_lock_team_info(1, away, away_teams))
	home["lock_player"] = lock_validate(home, home_list)
	away["lock_player"] = lock_validate(away, away_list)
	home["lock_list"] = home_list
	away["lock_list"] = away_list
	var defs := [
		["Match Settings", settings_entries(Session.option_flags, Session.sound_device, Session.sound_enabled)],
		["Home Team", team_entries(home, away["controller"], home_teams, profs, home_list,
			Session.exhibition_set_for(0), Sim.JERSEY_HOME)],
		["Away Team", team_entries(away, home["controller"], away_teams, profs, away_list,
			Session.exhibition_set_for(1), Sim.JERSEY_AWAY)],
	]
	var sels: Array = []
	for hub in cols:
		sels.append((hub as MenuHub).current_index())
	cols.clear()
	for d in defs:
		var hub := MenuHub.new(fe)
		if d[0] == "Match Settings":
			# the Match Settings page is rebuilt on refresh so toggling Goalie
			# Rebounds reveals or hides its subordinate settings
			var ms_menu := MenuHub.Menu.new(d[0], settings_entries(Session.option_flags, Session.sound_device, Session.sound_enabled))
			hub.open(ms_menu, _match_settings_build)
		else:
			hub.open(MenuHub.Menu.new(d[0], d[1]))
		cols.append(hub)
	for c in cols.size():
		var want := int(sels[c]) if c < sels.size() else 0
		(cols[c] as MenuHub).select(want)   # keeps the row, else first selectable
	# the Edit Lines selector shows the per-team attribute (state survives rebuilds)
	for side in 2:
		var hub: MenuHub = cols[side + 1]
		var m := hub.current_menu()
		if m != null and FrontLineEditor.LE_ROW < m.entries.size():
			var ed: ExLineEdit = le[side]
			(m.entries[FrontLineEditor.LE_ROW] as MenuHub.Entry).text = ed.selector_text() if ed != null else "edit lines - hidden"

## one side's database.  The original set follows the front end's live
## database (Registry/LineEditor edits); the EVO set is the generated copy
## loaded for that side.  _selected_db() is the home-side compatibility alias.
func _side_db(side: int) -> Database:
	var s := clampi(side, 0, 1)
	if RosterSets.is_generated_index(Session.exhibition_set_for(s)):
		return roster_dbs[s]
	var live := _fe_db()
	return live if live != null else roster_dbs[s]

func _selected_db() -> Database:
	return _side_db(0)

func _side_teams(side: int) -> Array:
	var key := "teams_home" if side == 0 else "teams_away"
	return ex.get(key, ex.get("teams", []))

## load one side's set; one that this game does not have (any more) becomes the original, which the
## page then shows (never silently substitute a team inside the set).
func _load_side_set(side: int, set_index: int) -> Array:
	var s := clampi(side, 0, 1)
	var want := set_index
	var db := RosterSets.exhibition_database(want)
	if db == null and want != RosterSets.ORIGINAL:
		want = RosterSets.ORIGINAL
		db = RosterSets.exhibition_database(want)
	Session.set_exhibition_set(s, want)
	roster_dbs[s] = db
	if s == 0:
		roster_db = db
	return team_list(db)

## the front end's current database, tolerant of the small fake front ends
## used by the tests (they only expose audio)
func _fe_db() -> Database:
	if fe == null:
		return null
	var v = fe.get("db")
	return v as Database if v is Database else null

## the database roster behind a side's Team row, null without a database
## (unit tests) or an empty team list
func _lock_team_info(side: int, st: Dictionary, teams: Array):
	var db: Database = _side_db(side)
	if db == null or teams.is_empty():
		return null
	var pos := clampi(int(st.get("team_pos", 0)), 0, teams.size() - 1)
	return db.load_team(int(teams[pos][0]))

func rebuild_saved() -> void:
	var keep := {}
	if saved_hub != null:
		var cur := saved_hub.current_entry()
		if cur != null and saved_hub.current_index() < saved.size():
			var s: Dictionary = saved[saved_hub.current_index()]
			keep = {"kind": s["kind"], "name": s["name"]}
	saved = saved_list(SaveGame.list_saves(), League.list_leagues(".PO"), League.list_leagues(".LP"))
	saved_hub = MenuHub.new(fe)
	saved_hub.open(saved_menu(saved))
	if not keep.is_empty():
		for i in saved.size():
			if int(saved[i]["kind"]) == int(keep["kind"]) and saved[i]["name"] == keep["name"]:
				saved_hub.select(i)
				break

# ---------------------------------------------------------------------------------------------
## run the front menu until Exit: 1 leaves (quit path), like the old menu bar
func run() -> int:
	reset_exhibition()
	load_exhibition()
	rebuild_columns()
	rebuild_saved()
	locker = LockerRoom.new(self)
	refresh_menu_buttons()
	mode = MODE_EXHIBITION
	active_col = 0
	set_scale(MenuView.W, MenuView.H)
	view = MenuView.new(fe)
	view.show()
	await ensure_menu_music()
	ui.show_pointer(false)
	ui.reset_events()
	while not ui.keys.is_empty():
		ui.getkey()
	view.sync(self)
	var pad_seen := [ui.last_pad, ui.pad_kind]   # what the legends name the buttons of
	ui.menu_depth += 1             # Ui.run_menu protocol for NHL_UI_SCRIPT call:
	var held := false              # inside a call: driver (hidden until it returns)
	room_wanted = fe.app.take_invited_room() if fe.app != null else ""
	if room_wanted != "" and LockerRoom.online:          # an invite link: straight to that room
		await open_screen("online")
		view.sync(self)
	while true:
		if ui.menu_depth <= ui.menu_hold:
			# NHL_UI_SCRIPT call: runs a screen outside this loop (same
			# protocol as Ui.run_menu): wait without drawing or consuming.
			# The MenuView layer sits above the Screen8 one, so hide it or
			# its stale desk would cover the driver's screens.
			if not held:
				held = true
				view.hide()
			await ui.frame()
			continue
		if held:
			held = false
			view.show()
			view.sync(self)
		if pads_seen != Input.get_connected_joypads():
			# a pad plugged in: it can take a side at once
			reload_profiles()
			refresh_menu_buttons()
			rebuild_columns()
			view.sync(self)
		if pad_seen != [ui.last_pad, ui.pad_kind]:
			pad_seen = [ui.last_pad, ui.pad_kind]
			view.sync(self)
		while not ui.keys.is_empty():
			var key := ui.getkey()
			if await locker_input(_locker_action(key)) == 1:
				return exit_hub()
		var btn := pressed_button()
		var pictures := HdDownload.arrived()
		var packs := locker.packs_moved()
		if locker.hd_moved() or packs or pictures:
			view.sync(self)
		if LockerRoom.installing():    # what is pressed meanwhile is dropped, as LockerRoom.input does
			ui.pad_start = false
			ui.poll()
			await ui.frame()
			continue
		var alt := menu_in.poll_alt_esc()
		var act := ""
		if ui.pad_start:
			act = "start"
		elif btn >= 0:
			act = ["", "special", "confirm", "escape"][btn]
		elif alt:
			act = "escape"     # the match's pause key is a way back here, on START it starts one
		ui.pad_start = false
		if act != "" and await locker_input(act) == 1:
			return exit_hub()
		var e: Dictionary = ui.poll()
		if e.is_empty():
			await ui.frame()
			continue
		if e.get("type", 0) == 1:
			var hit := view.hit_at(int(e["x"]), int(e["y"]))
			if ui.is_click(e):
				if await locker.click(hit) == 1:
					return exit_hub()
				view.sync(self)
			elif ui.mouse_moved and locker.hover(hit):
				view.sync(self)
			ui.mouse_moved = false
	ui.menu_depth -= 1
	return 0

## the locker room's action for a buffered key: the player's own keys first, then the menu's
func _locker_action(key: int) -> String:
	var act := _key_action(key)
	return act if act != "" else locker.extra_action(key)

## an action to the locker room, and the page as it is after it; 1 leaves the game
func locker_input(act: String) -> int:
	var code := await locker.input(act)
	if code != 1:
		view.sync(self)
	return code

const SCROLL := [["move", "Scroll"], ["escape", "Back"]]

## a page of its own over the menu, opened from the hub or Extras, and the menu again
func open_screen(name: String) -> void:
	if name != "credits":
		fe.sheet.open(PhotoBg.GEM_MAIN)
	match name:
		"controllers":
			await open_controllers()
		"gallery":
			await open_gallery()
		"registry":
			await open_registry()
		"mod_credits":
			await fe.sheet.read({"title": "Mod credits", "text": mod_credits_lines(), "hints": SCROLL})
		"how_to_play":
			await HowToPlay.guide(fe, gameplay_guide_lines())
		"online":
			await open_online()
		"friend":
			await open_friend()
		"credits":
			await open_credits()
	await fe.sheet.keys_up()
	fe.sheet.close()
	pressed_button()              # (what closed the page is no press here)
	profiles_changed()
	await settle_after_workflow()

## content scale + pointer bounds together (the legacy 640x480 screens need
## both at legacy values; the new menu needs both at 1920x1080)
func set_scale(w: int, h: int) -> void:
	fe.get_window().content_scale_size = Vector2i(w, h)
	if w == MenuView.W:
		ui.bound_x = MenuView.W - 1
		ui.bound_y = MenuView.H - 1
	else:
		ui.bound_x = Ui.MAX_X
		ui.bound_y = Ui.MAX_Y

## leave the hub for the quit path: hide the node layer, restore legacy scale
func exit_hub() -> int:
	ui.menu_depth -= 1            # matches the increment in run()
	view.hide()
	set_scale(640, 480)
	ui.show_pointer(false)
	return 1

## menu music without any Screen8 painting (draw_background's audio half)
func ensure_menu_music() -> void:
	fe.loading_shown = false
	if fe.loop_playing():
		await fe.fade_loop(70)
	fe.desk_toggle = not fe.desk_toggle
	fe.play_loop("tonights" if fe.desk_toggle else "maindesk")

# ---------------------------------------------------------------------------------------------
# input routing
# ---------------------------------------------------------------------------------------------

## the menu action of a buffered key. A pad's codes are the plain direction, Enter and Esc keys,
## whatever the keyboard profile has bound to those keys
func _key_action(key: int) -> String:
	return MenuInput.raw_action({} if ui.last_pad else menu_in.profile, key)

## edge-detected menu buttons from the split master configuration (menu_a/b/c/x):
## 0/1/2/3 for a fresh A/B/C/X press, -1 otherwise.
## Layout- and binding-independent: the user's keys arrive here as A/B/C/X with no
## menu change, exactly the roles the legends describe. X is menu back-navigation
## here; gameplay shot/burst/bodycheck lives on the separate p1_/p2_ wires.
func pressed_button() -> int:
	var cur := [Input.is_action_pressed("menu_a"), Input.is_action_pressed("menu_b"),
		Input.is_action_pressed("menu_c"), Input.is_action_pressed("menu_x")]
	var out := -1
	for i in 4:
		if cur[i] and not btn_prev[i] and out < 0:
			out = i
	btn_prev = cur
	return out

## cycle the active row's value and apply it (settings write through to Session)
func cycle_row(dir: int) -> void:
	var hub: MenuHub = cols[active_col]
	var e := hub.current_entry()
	if e == null:
		return
	var row := hub.current_index()
	if active_col == 0:
		if not e.enabled:
			return
		if e.values.size() < 2:
			return
		if not e.cycle(dir):
			return
		Session.option_flags = toggled_flags(Session.option_flags, row, dir >= 0)
		fe.save_game_set()
		if needs_audio_apply(row):
			apply_audio()
		# toggling Goalie Rebounds reveals/hides its subordinate settings;
		# rebuild the page via its build callable so they appear/disappear
		if setting_specs()[row][1] == -10:
			hub.refresh()
		# Cornerward/Rinkward are independently configurable and together derive
		# Goalward at Session level; refresh all three displays so they stay in
		# sync (Goalward also updates immediately when either editable row cycles).
		elif setting_specs()[row][1] in [-16, -19, -17]:
			hub.refresh()
		# Blue Line / Goal Crease anchors enforce Goal Crease >= Blue Line;
		# toggling either may adjust the complementary anchor at Session level,
		# so refresh both displays to show the normalized values.
		elif setting_specs()[row][1] in [-11, -12]:
			hub.refresh()
		return
	var st: Dictionary = ex["home" if active_col == 1 else "away"]
	var other: Dictionary = ex["away" if active_col == 1 else "home"]
	if row >= TEAM_ROWS.size():
		return                     # (Edit lines)
	match TEAM_ROWS[row]:
		"Set":   # switch this side's roster database; the other side keeps its
			# own set, team list and line editor untouched
			if e.values.size() < 2 or not e.cycle(dir):
				return
			var side := clampi(active_col - 1, 0, 1)
			_set_team[side][Session.exhibition_set_for(side)] = lines_ed._le_team_id(side)
			Session.set_exhibition_set(side, RosterSets.installed()[e.value])
			_switch_roster_set(side)
		"Team":   # (alphabetical, all-star pairing rule like the locker room
			# when both sides share a set; mixed sets step sequentially)
			var side := clampi(active_col - 1, 0, 1)
			var teams: Array = _side_teams(side)
			var opos := int(other.get("team_pos", 0))
			var same_set := Session.exhibition_set_for(0) == Session.exhibition_set_for(1)
			var other_id := -1
			if same_set and not teams.is_empty():
				var oteams := _side_teams(1 - side)
				if not oteams.is_empty():
					other_id = int(oteams[clampi(opos, 0, oteams.size() - 1)][0])
			st["team_pos"] = step_team(int(st.get("team_pos", 0)), other_id, 1 if dir >= 0 else -1, teams.size())
			rebuild_columns()
		"Jersey":   # (Home / Away): the full palette record this side wears,
			# independent of its gameplay side and of the other team
			if e.values.size() < 2 or not e.cycle(dir):
				return
			st["jersey"] = clampi(e.value, Sim.JERSEY_HOME, Sim.JERSEY_AWAY)
		"Controller":   # (mutual exclusion; conflicts bump the other side to CPU)
			if e.values.size() < 2 or not e.cycle(dir):
				return
			st["controller"] = e.values[e.value]
			if other["controller"] != "CPU" and other["controller"] == st["controller"]:
				other["controller"] = "CPU"
			rebuild_columns()
		"Cursor":   # (the label, the four modes in display order, per side: the
			# entry cycles display positions, the stored value keeps the
			# legacy numbers so old 0/1 keep meaning number&position/name)
			if e.cycle(dir):
				st["cursor"] = Sim.cursor_value_at(e.value)
		"Position Lock":   # (Free, C, LW, RW, LD, RD, Player, G): rebuilds so the
			# Player and Goalie rows enable/disable with the mode
			if e.cycle(dir):
				st["lock"] = e.value
				rebuild_columns()
				(cols[active_col] as MenuHub).select(row)
		"Player":   # (the locked identity): Left/Right browse the roster;
			# disabled unless Position Lock is Player, so this never fires dimmed
			if int(st.get("lock", 0)) != Sim.LOCK_PLAYER:
				return
			var rosters: Array = st.get("lock_list", [])
			if rosters.is_empty() or not e.cycle(dir):
				return
			var pick: Dictionary = rosters[clampi(e.value, 0, rosters.size() - 1)]
			st["lock_player"] = int(pick.get("roster", 0))
		"Goalie":
			if e.cycle(dir):
				st["goalie"] = e.value
		"Skaters":   # (0..5, wraps both ways via Entry.cycle)
			if e.cycle(dir):
				st["skaters"] = e.value
		"Drop Pass":
			if e.cycle(dir):
				st["drop_pass"] = e.value
		"Pass Hesitation":
			if e.cycle(dir):
				st["pass_hesitation"] = e.value
		"Shot Hesitation":
			if e.cycle(dir):
				st["shot_hesitation"] = e.value

var _set_team := [{}, {}]          # each side: set -> the team it had when the set was left

## switch one side's Exhibition roster set: the team this side last had from it, else the same team
## where the new database has it. The other side's set, roster and pre-game lines are deliberately
## left alone.
func _switch_roster_set(side: int = 0) -> void:
	var s := clampi(side, 0, 1)
	var old := lines_ed._le_team_id(s)
	Session.line_override.erase(s)
	Session.scratches.erase(s)
	le[s] = null
	var teams := _load_side_set(s, Session.exhibition_set_for(s))
	var key := "teams_home" if s == 0 else "teams_away"
	ex[key] = teams
	if ex.has("teams_home"):
		ex["teams"] = ex["teams_home"]
	var st: Dictionary = ex["home" if s == 0 else "away"]
	st["team_pos"] = team_pos(teams, int(_set_team[s].get(Session.exhibition_set_for(s), old)))
	rebuild_columns()

## a roster pack came, went or was replaced: a side with a team from one reads it again, or has the original
## set when it is gone. The other side keeps its lines
func packs_changed() -> void:
	for s in 2:
		if RosterSets.is_generated_index(Session.exhibition_set_for(s)):
			_set_team[s][Session.exhibition_set_for(s)] = lines_ed._le_team_id(s)
			_switch_roster_set(s)
	rebuild_columns()
	save_exhibition()

## players were changed in the Central Registry: both sides play with them from now on
func players_changed() -> void:
	fe.read_players()
	for s in 2:
		_set_team[s][Session.exhibition_set_for(s)] = lines_ed._le_team_id(s)
		_switch_roster_set(s)
	save_exhibition()

## the first two teams of a roster pack meet, as the league maker's page wants it
func play_with(number: int) -> void:
	for s in 2:
		_set_team[s][Session.exhibition_set_for(s)] = lines_ed._le_team_id(s)
		Session.set_exhibition_set(s, number)
		_set_team[s][number] = s
		_switch_roster_set(s)
	save_exhibition()

## the Central Registry (CentralRegistryScreen): its page until it is left
func open_registry() -> void:
	const KEYS := {"north": MenuHub.UP, "south": MenuHub.DOWN, "west": MenuHub.LEFT, "east": MenuHub.RIGHT,
		"confirm": MenuHub.ENTER, "escape": MenuHub.ESC}
	var reg := CentralRegistryScreen.new()
	fe.sheet.begin()
	while true:
		fe.sheet.page(reg.page(ui.last_pad))
		if reg.popup_editing:
			var key := await _typed_key()
			if ui.last_pad and key in [MenuHub.UP, MenuHub.DOWN, MenuHub.LEFT, MenuHub.RIGHT]:
				reg.pad_text_key(key)
			else:
				reg.handle_key(key)
			continue
		var act: String = await fe.sheet.wait()
		if act == "mouse":
			reg.point(fe.sheet.pointed, _clicked())
		elif KEYS.has(act) and reg.handle_key(KEYS[act]):
			if reg.wrote:
				players_changed()
			return

## MenuSheet puts a click on a row into the buffer as Enter
func _clicked() -> bool:
	return ui.keys.has(MenuHub.ENTER)

## the next key for a text that is typed on the page itself. A letter that is also one of the
## menu's buttons is only the letter
func _typed_key() -> int:
	while ui.keys.is_empty():
		await ui.frame()
		fe.sheet.mouse()
		if ui.keys.is_empty() and ui.last_pad:       # (a pad whose buttons have no names comes as actions only)
			var b: String = fe.sheet.button()
			if b in ["confirm", "escape"]:
				return MenuHub.ENTER if b == "confirm" else MenuHub.ESC
	fe.sheet.button()
	return ui.getkey()

## the original credits, opened from Extras (existing assets and rendering)
func open_credits() -> void:
	# they are painted on the 640x480 screen under the menu's layer
	settle_before_workflow()
	# the C press that opened this must not edge inside and close it instantly
	while Input.is_action_pressed("menu_c"):
		await ui.frame()
	_credits_c_prev = false
	await fe.intro.credits_screen(_credits_c_break)

## menu-C edge for the credits wait loop (Enter/Esc already break it there).
func _credits_c_break() -> bool:
	var cur := Input.is_action_pressed("menu_c")
	var edge := cur and not _credits_c_prev
	_credits_c_prev = cur
	return edge

## the lines of the Mod credits page, for MenuSheet's "text". Godot's license asks to be shown with the game.
func mod_credits_lines() -> Array:
	var out := []
	var godot := ["", "Godot Engine license", ""]
	for p in Engine.get_license_text().strip_edges().split("\n\n"):
		godot.append_array([p.replace("\n", " "), ""])
	godot.append("The libraries in the engine and their licenses: godotengine.org/license")
	for p in MOD_CREDITS + godot:
		var head: bool = p in ["Acknowledgements", "Licensing", "Godot Engine license"]
		for s in fe.sheet.lines_of([p]):
			out.append([s, MenuView.AMBER if head else MenuView.WHITE])
	return out

## the lines of the guide's page about goalies and rebounds: headings, paragraphs, the settings with their range and
## description, the attributes and their weights. A list has no empty lines inside
func gameplay_guide_lines() -> Array:
	const INDENT := "    "
	var out := [[GAMEPLAY_GUIDE_TITLE, MenuView.AMBER], ["", MenuView.WHITE]]
	for i in GAMEPLAY_GUIDE.size():
		var e: Dictionary = GAMEPLAY_GUIDE[i]
		var kind: String = e["kind"]
		match kind:
			"setting":
				out.append(["%s  %s" % [e["name"], e["range"]], MenuView.AMBER])
				for s in fe.sheet.lines_of([e["desc"]], MenuSheet.FULL - 120):
					out.append([INDENT + s, MenuView.WHITE])
			"attr":
				out.append(["%s%s: %s" % [INDENT, e["name"], e["value"]], MenuPaint.SOFT])
			"bullet":
				var lines: Array = fe.sheet.lines_of([e["text"]], MenuSheet.FULL - 160)
				for j in lines.size():
					out.append([INDENT + ("- " if j == 0 else "  ") + lines[j], MenuView.WHITE])
			_:
				for s in fe.sheet.lines_of([e["text"]]):
					out.append([s, MenuView.AMBER if kind == "subheading" else MenuView.WHITE])
		if not kind in ["attr", "bullet"] or i + 1 >= GAMEPLAY_GUIDE.size() or GAMEPLAY_GUIDE[i + 1]["kind"] != kind:
			out.append(["", MenuView.WHITE])
	out.pop_back()
	return out

## profile names for selectors, CPU appended by callers
func reload_profiles() -> void:
	profiles_cache.clear()
	for p in ControllerProfiles.load_with_pads():
		profiles_cache.append((p as Dictionary).get("name", ""))

## the Controllers page (ControlSetup): its page until it is left
func open_controllers() -> void:
	setup = ControlSetup.new()
	setup.open()
	fe.sheet.begin()
	while true:
		fe.sheet.page(setup.page(ui.last_pad))
		if setup.entering:
			if setup.type_key(await _typed_key(), ui.last_pad):
				setup.save()
		elif setup.rebinding != "":
			await ui.frame()
			setup.rebind_tick(ui.get_process_delta_time())
			if setup.rebinding == "":
				_end_rebind()
				fe.sheet.begin()       # (the captured key may be a menu button: no press of it here)
				if not setup.clash.is_empty():
					await _ask_swap()
		else:
			var act: String = await fe.sheet.wait()
			if act == "mouse":
				if fe.sheet.pointed["own"] is Dictionary:
					setup.point(fe.sheet.pointed["own"], _clicked())
			elif act == "escape" and setup.focus_col == 0:
				break
			else:
				await setup_action(act)
	setup = null

## image gallery entries: established names for the exported original art that
## exists on disk (missing files are skipped with a diagnostic)
static func gallery_source() -> Array:
	return [
		["Tonight's Lineups", "assets/exports/ctbkgd_bkgd.png"],
		["Sports Central Desk", "assets/exports/easndesk_desk.png"],
		["Pause Desk", "assets/exports/eadesk0_desk.png"],
		["Intermission Desk", "assets/exports/eadesk1_desk.png"],
		["Post-Game Desk", "assets/exports/eadesk2_desk.png"],
		["Scouting Arena", "assets/exports/arena_rink.png"],
		["League Backdrop", "assets/exports/embnhl_bkgd.png"],
		["Playoff Backdrop", "assets/exports/embscup_bkgd.png"],
		["Locker Room", "assets/exports/lockroom_room.png"],
	]

## the pictures there are, [{name, path}]
static func gallery_items() -> Array:
	var out := []
	for g in gallery_source():
		if MenuView.load_image_file(g[1]) != null:
			out.append({"name": g[0], "path": g[1]})
		else:
			print("gallery: missing ", g[1])
	return out

const PICTURE := Rect2i(560, MenuPaint.TOP - 16, 1280, 830)   # beside the names of the gallery

## the gallery's page: the names, and the chosen picture beside them
static func gallery_page(items: Array, at: int) -> Dictionary:
	if items.is_empty():
		return {"title": "Image gallery", "text": ["There are no pictures on this machine."], "hints": MenuSheet.READ}
	return {"title": "Image gallery", "rows": items.map(func(g): return MenuSheet.row(g["name"])), "sel": at, "w": 420,
		"paint": _paint_picture.bind(items[at]["path"]), "hints": [["move", "Move"], ["escape", "Back"]]}

## as large as fits, with its own proportions
static func _paint_picture(on: MenuSheet, path: String) -> void:
	var tex := ImageTexture.create_from_image(MenuView.load_image_file(path))
	var sp := Sprite2D.new()
	sp.texture = tex
	sp.position = PICTURE.get_center()
	sp.scale = Vector2.ONE * minf(float(PICTURE.size.x) / tex.get_width(), float(PICTURE.size.y) / tex.get_height())
	sp.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	on.v.rows_root.add_child(sp)

func open_gallery() -> void:
	var items := gallery_items()
	var at := 0
	fe.sheet.begin()
	while true:
		fe.sheet.page(gallery_page(items, at))
		var act: String = await fe.sheet.wait()
		if act == "escape":
			return
		if fe.sheet.pointed["row"] >= 0:
			at = fe.sheet.pointed["row"]
		elif act in ["north", "south"] and not items.is_empty():
			at = posmod(at + (-1 if act == "north" else 1), items.size())

## menu buttons: the first keyboard profile's keys and the pads' fixed layout
## (ControllerProfiles.PAD_*) to the menu transport.
## Called on menu entry, after any profile edit, and after every workflow/match,
## so menus can never run on stale wires.
func refresh_menu_buttons() -> void:
	var profiles := ControllerProfiles.load_with_pads()
	pads_seen = Input.get_connected_joypads()
	ControllerProfiles.apply_menu(profiles)
	menu_in.configure(profiles)
	ui.configure_menu(profiles)
	if locker != null:
		locker.set_profiles(profiles)

## Play Online (OnlineScreen), the room set up from the matchup: the lobby read every frame, and
## the match played when the server started it
func open_online() -> void:
	await HowToPlay.offer(fe)      # (before the lobby: in a room the other player would wait)
	var own := online_own()
	online = OnlineScreen.new(fe.app.lobby_url() if fe.app != null else "ws://127.0.0.1:8765/ws",
		PlayerName.current(), online_choice(), null, own, fe.app.stun_server() if fe.app != null else "")
	online.route.server_only = MatchRoute.saved()
	online.gives = PackShare.gives()
	if lines_refused:
		online.note = "Your edited lines cannot be used online: the team's own lines are played."
	online.link_base = fe.app.page_address() if fe.app != null else ""
	online.join_wanted = room_wanted
	room_wanted = ""
	online.wants_name = online.lobby.display_name == PlayerName.NOBODY
	await _online_page()

## the page `online` until it is left, with its matches
func _online_page() -> void:
	fe.sheet.begin()
	while true:
		var begins := online.poll()
		_online_packs()
		if begins:
			await _play_online()
			_keep_page(online.lobby.by_code)
		HdDownload.arrived()    # (an invite link comes here before the front menu's own loop)
		fe.sheet.page(online.page())
		var act: String = await fe.sheet.wait(1)
		online.point(fe.sheet.pointed["row"])
		if act == "escape" and online.lobby.lobby_id != "" and not await _leave_room():
			continue
		if online_action(act):
			break
		if online.ask_name:
			await _ask_online_name()
	online.close()
	while not online.settled():
		await fe.get_tree().process_frame
	_online_packs()
	online = null

## a roster pack came from the other player: every menu reads the packs anew
func _online_packs() -> void:
	if online.packs_came():
		locker.read_packs()
		online.choice = online_choice()
		online.own = online_own()

## Play a friend (FriendScreen): the codes, then the online room's page on the connection they opened
func open_friend() -> void:
	await HowToPlay.offer(fe)
	var at := FriendScreen.new(PlayerName.current(), fe.app.stun_server() if fe.app != null else "")
	fe.sheet.begin()
	while true:
		fe.sheet.page(at.page())
		var act: String = await fe.sheet.wait()
		at.point(fe.sheet.pointed["row"])
		var chosen := at.act(act)
		if chosen == "back":
			return
		if chosen == "name" or (chosen != "" and at.name == PlayerName.NOBODY):
			var typed := await _type_name(at.name)
			if typed != "":
				PlayerName.save(typed)
				at.name = typed
		if chosen in ["invite", "reply"]:
			_keep_page(true)
			var codes := await _friend_codes(CodeExchange.new(chosen == "invite", at.stun))
			if codes != null:
				await _friend_room(codes, chosen == "invite", at.name)
			_keep_page(false)
			fe.sheet.begin()

## the browser asks before it closes or reloads the page: the codes and the connection would be gone
func _keep_page(on: bool) -> void:
	if fe.app != null:
		fe.app.warn_before_leaving(on)

## the codes back and forth on the page's panel: the open connection, null when the player went back
func _friend_codes(exchange: CodeExchange) -> CodeLink:
	var codes := exchange.codes
	fe.sheet.page({"title": "Play a friend"})
	fe.sheet.begin()
	while not codes.is_open():
		exchange.poll(Time.get_ticks_usec() / 1000.0)
		# (the panel has the keys; a controller's buttons come here)
		if (await fe.sheet.wait(1) == "escape" or exchange.left) and not codes.is_open():
			var sent := codes.code != "" and codes.state != "failed"
			exchange.hide()
			if not sent or await _drop_codes(codes):
				exchange.close()
				return null
	exchange.hide()
	return codes

## Back when a code is out: whether to give it up. A connection that opens meanwhile takes the question away
func _drop_codes(codes: CodeLink) -> bool:
	var over := [false]
	var keep := func():
		codes.poll(Time.get_ticks_usec() / 1000.0)
		if codes.is_open() and not over[0]:
			over[0] = true
			ui.push_key(MenuHub.ESC)
	fe.get_tree().process_frame.connect(keep)
	var out: int = await fe.sheet.ask(["Stop waiting for your friend?", "The code you made stops working."], ["Wait", "Stop"])
	fe.get_tree().process_frame.disconnect(keep)
	return out == 1 and not codes.is_open()

func _friend_room(codes: CodeLink, invites: bool, name: String) -> void:
	var choice := online_choice()
	var own := online_own()
	online = OnlineScreen.new("", name, choice, CodeRoom.new(codes, invites, name, choice), own)
	online.gives = PackShare.gives()
	if lines_refused:
		online.note = "Your edited lines cannot be used here: the team's own lines are played."
	await _online_page()

## "My name" on the online page: typed, saved and told to the lobby; Esc keeps the old one
func _ask_online_name() -> void:
	online.ask_name = false
	var now := online.lobby.display_name
	# the lobby is still read while the box is open (else its messages are dropped); what it says
	# is acted on by the page afterwards, so a room link is joined under the typed name
	var keep := func(): online.lobby.poll(Time.get_ticks_msec())
	fe.get_tree().process_frame.connect(keep)
	var typed := await _type_name(now)
	fe.get_tree().process_frame.disconnect(keep)
	if typed != "":
		online.rename(typed)

## a name for the other players, "" when the old one is kept
func _type_name(now: String) -> String:
	var typed: String = await fe.text_entry_dialog("Your name online", PlayerName.MAX_LEN, 4, false,
		"" if now == PlayerName.NOBODY else now)
	return PlayerName.clean(typed) if fe.entry_key != 0x1b else ""

## Esc in a room: whether to leave it. The room is read on meanwhile, and a match that starts, or
## a room that is gone, takes the question away
func _leave_room() -> bool:
	var room := online.lobby.lobby_id
	var over := [false]
	var keep := func():
		if (online.poll() or online.lobby.lobby_id != room) and not over[0]:
			over[0] = true             # (one press: a second one would go to the page)
			ui.push_key(MenuHub.ESC)
	fe.get_tree().process_frame.connect(keep)
	var after := "The room closes."
	if online.lobby.by_code:
		after = "It closes for both of you. To play again you need new codes."
	elif online.lobby.seated() > 1:
		after = "The other player stays without you."
	var out: int = await fe.sheet.ask(["Leave the room?", after], ["Stay", "Leave"])
	fe.get_tree().process_frame.disconnect(keep)
	return out == 1

## an action on the online page; true when it is left
func online_action(act: String) -> bool:
	match act:
		"north":
			online.move(-1)
		"south":
			online.move(1)
		"west":
			online.change(-1)
		"east":
			online.change(1)
		"confirm":
			return online.confirm()
	return act == "escape"

func _play_online() -> void:
	var m := online.take_match()
	if m.is_empty():
		return
	view.hide()                    # (it lies under the page that fades now)
	await fe.leave_screen(100)
	fe.sheet.close()
	settle_input()
	var before := [Session.p1_team, Session.p1_device, Session.p2_team, Session.p2_device]
	FrontMenu.apply_online_controller(str(ex.get("home", {}).get("controller", "")), str(ex.get("away", {}).get("controller", "")))
	fe.app.lobby = online.lobby
	var direct := online.lobby.direct_launch
	online.lobby.direct_launch = false
	var r := 0                     # (this machine has no direct links: nothing to play on)
	if direct and online.route.link != null:
		r = await fe.app.play_direct_async(online.route.link, m[1], m[2], m[3], m[4])
	elif not direct:
		r = await fe.app.play_online_async(m[0], m[1], m[2], m[3], m[4])
	fe.app.lobby = null
	Session.p1_team = before[0]
	Session.p1_device = before[1]
	Session.p2_team = before[2]
	Session.p2_device = before[3]
	online.came_back(r, fe.app.match_end, direct, m[4].count(true) == 1)
	refresh_menu_buttons()
	fe.sheet.begin()

## the setup of an online room from the Exhibition screen: rules and stances, and the teams and
## roster sets both players' own picks start from (OnlineScreen; the away one is also the computer's)
## (net/OnlineMatch.gd fills in the rest; every machine plays exactly this)
func online_choice() -> Dictionary:
	var ht := _side_teams(0)
	var at := _side_teams(1)
	var home: Dictionary = ex.get("home", {})
	var away: Dictionary = ex.get("away", {})
	var c := {
		"home": int(ht[clampi(int(home.get("team_pos", 0)), 0, ht.size() - 1)][0]) if not ht.is_empty() else Session.home_team,
		"away": int(at[clampi(int(away.get("team_pos", 0)), 0, at.size() - 1)][0]) if not at.is_empty() else Session.away_team,
		"set_home": Session.exhibition_set_for(0), "set_away": Session.exhibition_set_for(1),
		"option_flags": Session.option_flags, "period_length": Session.period_seconds(1),
		"goalie_home": int(home.get("goalie", 1)) == 1, "goalie_away": int(away.get("goalie", 1)) == 1,
		"shot_hesitation_home": int(home.get("shot_hesitation", 0)) == 1,
		"shot_hesitation_away": int(away.get("shot_hesitation", 0)) == 1,
		"pass_hesitation_home": int(home.get("pass_hesitation", 0)) == 1,
		"pass_hesitation_away": int(away.get("pass_hesitation", 0)) == 1,
		"drop_pass_home": int(home.get("drop_pass", 0)) == 1, "drop_pass_away": int(away.get("drop_pass", 0)) == 1,
		"skaters_home": clampi(int(home.get("skaters", 5)), 0, 5),
		"skaters_away": clampi(int(away.get("skaters", 5)), 0, 5),
		"line_auto": MatchSettings.line_auto,
		"goalie_envelope": MatchSettings.goalie_envelope_lateral(),
		"goalie_envelope_depth": MatchSettings.goalie_envelope_depth(),
		"shot_power": MatchSettings.shot_power, "speed": MatchSettings.speed,
		"pass_speed": MatchSettings.pass_speed, "over_glass_shots": MatchSettings.over_glass_shots,
		"goalie_rebounds": MatchSettings.goalie_rebounds,
		"rebound_pcts": OnlineMatch.rebound_pcts(),
	}
	c.merge(jersey_match_opts(home, away))
	# the computer plays the away team with this player's own settings for it
	c["cpu"] = online_own()[1]
	return c

var lines_refused := false        # online_own left edited lines out

## what belongs to one player online, for the Exhibition screen's home and away columns: each a
## pick (OnlineMatch.pick_from) with the column's team, jersey, cursor, position lock and lines. Online the
## teams have the rosters every machine has: where this player's own edited database has other
## players, the locked player and the lines mean nothing there and are left out.
func online_own() -> Array:
	var out := []
	var dbs := {}
	lines_refused = false
	for side in 2:
		var st: Dictionary = ex.get(OnlineMatch.SIDES[side], {})
		var teams := _side_teams(side)
		var team: int = Session.home_team if side == 0 else Session.away_team
		if not teams.is_empty():
			team = int(teams[clampi(int(st.get("team_pos", 0)), 0, teams.size() - 1)][0])
		var p := {"set": Session.exhibition_set_for(side), "team": team,
			"cursor": int(st.get("cursor", Sim.CURSOR_NAME)), "lock": int(st.get("lock", Sim.LOCK_FREE))}
		if int(st.get("jersey", side)) != OnlineMatch.own_jersey(side):
			p["jersey"] = int(st["jersey"])
		var info := OnlineMatch.team_info(p["set"], team, dbs)
		var db := _side_db(side)
		var shown := db.load_team(team) if db != null else null
		var edited := false
		if info != null and shown != null:
			var lt := lines_ed.current_table(side)
			edited = lt.size() == LinePresets.TABLE_SIZE and lt != FrontLineEditor.tidy_table(info.line_table)
			if _same_players(info, shown):
				p["player"] = int(st.get("lock_player", 0))
				if edited:
					p["lines"] = lt.hex_encode()
		var pick := OnlineMatch.pick_from(p, dbs)
		lines_refused = lines_refused or (edited and not pick.has("lines"))
		out.append(pick)
	return out

static func _same_players(a: Database.TeamInfo, b: Database.TeamInfo) -> bool:
	for r in 28:
		if LinePresets.ident_of(a.player(r)) != LinePresets.ident_of(b.player(r)):
			return false
	return true

## the menu as the profiles are after a page that may have changed them
func profiles_changed() -> void:
	refresh_menu_buttons()
	reload_profiles()
	# a deleted active profile falls back instead of dangling
	for side in ["home", "away"]:
		var c: String = (ex[side] as Dictionary).get("controller", "CPU")
		if c != "CPU" and not profiles_cache.has(c):
			(ex[side] as Dictionary)["controller"] = profiles_cache[0] if not profiles_cache.is_empty() else "CPU"
	rebuild_columns()

# ---------------------------------------------------------------------------------------------
# the Controllers page's actions and the capture of a new key
# ---------------------------------------------------------------------------------------------

func setup_action(act: String) -> void:
	match [act, setup.focus_col]:
		["north", 0]:
			setup.move_profile(-1)
		["south", 0]:
			setup.move_profile(1)
		["confirm", 0], ["east", 0]:
			setup.select_profile()
		["extra", 0]:
			setup.begin_create()
		["special", 0]:
			if setup.delete_press() == "armed":
				if await fe.sheet.ask(["Delete %s?" % setup.current_profile()["name"], "Its keys and buttons are lost."],
						["Keep it", "Delete"]) == 1:
					setup.delete_press()
					setup.save()
				setup.delete_arm = false
		["north", 1]:
			setup.move_action(-1)
		["south", 1]:
			setup.move_action(1)
		["confirm", 1]:
			if setup.on_reset():
				if await fe.sheet.ask(["Reset %s?" % setup.current_profile()["name"], setup.about()], ["Keep it", "Reset"]) == 1:
					setup.reset()
					setup.save()
				return
			setup.begin_rebind()
			ui.key_listener = _setup_key_event
			ui.joy_listener = _setup_joy_event
		["escape", 1], ["west", 1]:
			setup.back_to_profiles()

## the new key belongs to another action already: the two change keys, or all stays as it is
func _ask_swap() -> void:
	var q := setup.clash_question()
	if await fe.sheet.ask(q[0], ["Keep the old keys", q[1]]) == 1:
		setup.swap()
		setup.save()
	setup.clash = {}

func _end_rebind() -> void:
	ui.key_listener = Callable()
	ui.joy_listener = Callable()

## raw keydown tap for rebinding (Ui.key_listener): Escape cancels safely and is never assigned;
## anything else becomes the binding, and what the press left in the buffers goes. Echo repeats
## never disarm the capture (the initiating key's own typematic repeat must not kill it while held)
func _setup_key_event(ev: InputEventKey) -> void:
	if not ev.pressed or ev.echo:
		return
	if setup.feed_key(ev.keycode) == "assigned":
		setup.save()
	_end_rebind()
	settle_input()

## raw gamepad button capture for rebinding (Ui.joy_listener): the pad that
## generated the event becomes the profile's physical pad. A profile owned by
## another pad keeps the capture armed and reports through the existing notice.
func _setup_joy_event(ev: InputEventJoypadButton) -> void:
	if not ev.pressed:
		return
	var got := setup.feed_joy(ev.button_index, ev.device, ControllerProfiles.device_info(ev.device))
	if got == "assigned":
		setup.save()
	if got in ["assigned", "clash"]:
		_end_rebind()
	settle_input()

# ---------------------------------------------------------------------------------------------
# workflows (existing screens and match setup; nothing reimplemented)
# ---------------------------------------------------------------------------------------------

## stale input must never leak across a screen transition: drop queued events and
## keys so a satisfied press cannot fire inside the next screen
func settle_input() -> void:
	if ui == null:
		return
	ui.reset_events()
	ui.pad_start = false
	ui.mouse_moved = false
	while not ui.keys.is_empty():
		ui.getkey()

## hide the node layer (it would cover the legacy screens) and drop to legacy
## scale before delegating to any workflow
func settle_before_workflow() -> void:
	settle_input()
	view.hide()
	set_scale(640, 480)

## return to a stable menu after a workflow: legacy scale for the handoff is set
## by the caller via set_scale; here the node layer reshown and repainted
func settle_after_workflow() -> void:
	settle_input()
	refresh_menu_buttons()
	set_scale(MenuView.W, MenuView.H)
	view.show()
	view.sync(self)
	await ui.frame()

## controller columns to Session p1/p2 fields (pure: P1 takes the first human
## side, P2 the other; a side is human unless its profile is CPU; profile sides
## take device 8 as the has-controller marker, CPU sides 0x10, like before)
static func controller_session(home_ctl: String, away_ctl: String, home_idx: int, away_idx: int) -> Dictionary:
	var out := {"p1_team": -1, "p1_side": 0, "p1_device": 0x10,
		"p2_team": -2, "p2_side": 1, "p2_device": 0x10}
	var humans: Array = []
	if home_ctl != "CPU":
		humans.append({"team": home_idx, "side": 0, "dev": 8})
	if away_ctl != "CPU":
		humans.append({"team": away_idx, "side": 1, "dev": 8})
	if humans.size() > 0:
		out["p1_team"] = (humans[0] as Dictionary)["team"]
		out["p1_side"] = (humans[0] as Dictionary)["side"]
		out["p1_device"] = (humans[0] as Dictionary)["dev"]
	if humans.size() > 1:
		out["p2_team"] = (humans[1] as Dictionary)["team"]
		out["p2_side"] = (humans[1] as Dictionary)["side"]
		out["p2_device"] = (humans[1] as Dictionary)["dev"]
	return out

## activate a side's profile on its player's actions (CPU sides keep defaults);
## a missing/unknown name resolves to the session's remembered profile, then the
## first saved profile, instead of silently leaving the stock bindings active
static func apply_side_profile(pname: String, player: int) -> void:
	if pname == "CPU":
		return
	var profiles := ControllerProfiles.load_all()
	var i := ControllerProfiles.index_of(profiles, pname)
	if i < 0:
		var remembered := Session.p1_profile if player == 0 else Session.p2_profile
		i = ControllerProfiles.index_of(profiles, remembered)
	if i < 0 and not profiles.is_empty():
		i = 0
	if i < 0:
		return
	var resolved := str((profiles[i] as Dictionary).get("name", ""))
	ControllerProfiles.apply_to_player(profiles[i], player)
	if player == 0:
		Session.p1_profile = resolved
	else:
		Session.p2_profile = resolved

## ensure the players about to take the ice carry their remembered profiles.
## This is the common match-start guard for league, saved and exhibition games:
## a fresh league must not run on the stock InputMap (displayed as "P1") or on
## a stale profile from the menu.
static func apply_session_profiles() -> void:
	var profiles := ControllerProfiles.load_all()
	if profiles.is_empty():
		return
	var both := [[Session.p1_team, Session.p1_device], [Session.p2_team, Session.p2_device]].all(
		func(p): return p[0] >= 0 and p[1] != 0x10)
	if both:
		# a saved game knows that two play, not with what: never both with the first profile
		if ControllerProfiles.index_of(profiles, Session.p1_profile) < 0:
			Session.p1_profile = str(profiles[0]["name"])
		if ControllerProfiles.index_of(profiles, Session.p2_profile) < 0 or Session.p2_profile == Session.p1_profile:
			var other := ControllerProfiles.other_profile(profiles, Session.p1_profile,
				ControllerProfiles.pad_devices(profiles, ControllerProfiles.connected_pads()))
			if other != "":
				Session.p2_profile = other
	for u in 2:
		var team := Session.p1_team if u == 0 else Session.p2_team
		var dev := Session.p1_device if u == 0 else Session.p2_device
		if team < 0 or dev == 0x10:
			continue
		apply_side_profile(Session.p1_profile if u == 0 else Session.p2_profile, u)
	apply_spare_controllers()

## an online match: whichever side it is on, this player is player 1 and the only one here. It plays
## with the controller of its side of the matchup (with two, player 1's: controller_session), and
## with the one it had before when both sides are the computer's
static func apply_online_controller(home_ctl: String, away_ctl: String) -> void:
	var ctl := home_ctl if home_ctl != "CPU" else away_ctl
	Session.p1_team = 0
	Session.p1_device = 8
	Session.p2_team = -2
	Session.p2_device = 0x10
	apply_side_profile(ctl if ctl != "CPU" else Session.p1_profile, 0)
	apply_spare_controllers()

## the profile of the device used last: the pad's own, or for the keyboard the first with keys
func device_profile() -> String:
	var profiles := ControllerProfiles.load_all()
	if not ui.last_pad:
		return str(ControllerProfiles.menu_keyboard_profile(profiles).get("name", ""))
	var devices := ControllerProfiles.pad_devices(profiles, ControllerProfiles.connected_pads())
	var i = devices.find_key(ui.pad_device)
	return "" if i == null else str(profiles[i]["name"])

## a match with one human: whatever controller they pick up is theirs. With two, the keyboard is
## for the one whose pad is not here.
static func apply_spare_controllers() -> void:
	var humans := [0, 1].filter(func(u): return (Session.p1_team if u == 0 else Session.p2_team) >= 0 \
		and (Session.p1_device if u == 0 else Session.p2_device) != 0x10)
	if humans.is_empty():
		return
	var profiles := ControllerProfiles.load_with_pads()
	var chosen := [Session.p1_profile, Session.p2_profile].map(func(n): return ControllerProfiles.index_of(profiles, n))
	if humans.size() == 1:
		ControllerProfiles.apply_spare(profiles, chosen[humans[0]], humans[0])
	else:
		ControllerProfiles.apply_stranded(profiles, chosen)

## advance the controller selector from the live pair. `cur` is normalized to a
## real profile first (an unmatched custom/default reads as the remembered or
## first profile), so the first C always enters the list and repeated C cannot
## stick on one name. Returns the new [home, away] pair; mutual exclusion bumps
## the other side to CPU exactly like the menu.
static func cycle_controller(home: String, away: String, side: int,
		profiles: PackedStringArray, forward := true) -> Array:
	if profiles.is_empty():
		return [home, away]
	var raw := home if side == 0 else away
	# CPU is a real selector value even though it is not a saved profile; treating
	# it as invalid made the in-game screen skip it and steal the other side's
	# controller (or alternate CPU/Controller 2)
	if raw != "CPU" and not profiles.has(raw):
		# an unmatched live name ("P1"/"Custom") means we are not on a saved
		# profile: the first press selects the remembered/first real profile
		# instead of silently advancing to the second one
		var remembered := Session.p1_profile if side == 0 else Session.p2_profile
		var first := remembered if profiles.has(remembered) else profiles[0]
		if side == 0:
			home = first
		else:
			away = first
		if home != "CPU" and home == away:
			if side == 0:
				away = "CPU"
			else:
				home = "CPU"
		return [home, away]
	var other := away if side == 0 else home
	var copts := ctl_options(other, profiles)
	var at := copts.find(raw)
	if at < 0:
		at = 0
	var next := copts[(at + (1 if forward else -1) + copts.size()) % copts.size()]
	if side == 0:
		home = next
	else:
		away = next
	if home != "CPU" and home == away:
		if side == 0:
			away = "CPU"
		else:
			home = "CPU"
	return [home, away]

## the per-match jersey keys of both sides (shared by the match start and the
## unit tests): each side's complete palette record choice, clamped to 0/1
static func jersey_match_opts(home: Dictionary, away: Dictionary) -> Dictionary:
	return {
		"jersey_home": clampi(int(home.get("jersey", Sim.JERSEY_HOME)), Sim.JERSEY_HOME, Sim.JERSEY_AWAY),
		"jersey_away": clampi(int(away.get("jersey", Sim.JERSEY_AWAY)), Sim.JERSEY_HOME, Sim.JERSEY_AWAY),
	}

## start the exhibition with the selected teams, rules, controllers and stances
func start_exhibition() -> int:
	var home_teams := _side_teams(0)
	var away_teams := _side_teams(1)
	var home: Dictionary = ex["home"]
	var away: Dictionary = ex["away"]
	var home_idx := int(home_teams[int(home["team_pos"])][0]) if not home_teams.is_empty() else Session.home_team
	var away_idx := int(away_teams[int(away["team_pos"])][0]) if not away_teams.is_empty() else Session.away_team
	if Session.home_team != home_idx or Session.away_team != away_idx:
		Session.line_override.clear()
		Session.scratches.clear()
	Session.home_team = home_idx
	Session.away_team = away_idx
	lines_ed.apply_current_lines()
	var humans_cfg := controller_session(home["controller"], away["controller"], home_idx, away_idx)
	Session.p1_team = humans_cfg["p1_team"]
	Session.p1_side = humans_cfg["p1_side"]
	Session.p1_device = humans_cfg["p1_device"]
	Session.p2_team = humans_cfg["p2_team"]
	Session.p2_side = humans_cfg["p2_side"]
	Session.p2_device = humans_cfg["p2_device"]
	apply_side_profile(home["controller"], 0 if humans_cfg["p1_side"] == 0 else 1)
	apply_side_profile(away["controller"], 0 if humans_cfg["p1_side"] == 1 else 1)
	Session.mode = 0
	Session.saved_game = -1
	fe.save_game_set()
	settle_before_workflow()
	# straight to face-off: the pre-game scouting report, tonight's lineups
	# and loading screens are presentation only (all match setup above is
	# done); the report stays reachable from the in-game menu instead. The
	# legacy exhibition_mode keeps its own scouting path untouched.
	var opts := {
		"db_home": _side_db(0), "db_away": _side_db(1),
		"set_home": Session.exhibition_set_for(0), "set_away": Session.exhibition_set_for(1),
		"evo_home": RosterSets.is_generated_index(Session.exhibition_set_for(0)),
		"evo_away": RosterSets.is_generated_index(Session.exhibition_set_for(1)),
		"goalie_home": int(home["goalie"]) == 1, "goalie_away": int(away["goalie"]) == 1,
		"shot_hesitation_home": int(home.get("shot_hesitation", 0)) == 1, "shot_hesitation_away": int(away.get("shot_hesitation", 0)) == 1,
		"pass_hesitation_home": int(home.get("pass_hesitation", 0)) == 1, "pass_hesitation_away": int(away.get("pass_hesitation", 0)) == 1,
		"drop_pass_home": int(home.get("drop_pass", 0)) == 1, "drop_pass_away": int(away.get("drop_pass", 0)) == 1,
		"skaters_home": clampi(int(home.get("skaters", 5)), 0, 5),
		"skaters_away": clampi(int(away.get("skaters", 5)), 0, 5),
		"cursor_home": clampi(int(home.get("cursor", 1)), 0, Sim.CURSOR_LABELS.size() - 1),
		"cursor_away": clampi(int(away.get("cursor", 1)), 0, Sim.CURSOR_LABELS.size() - 1),
		"line_auto": MatchSettings.line_auto,
		"goalie_envelope": MatchSettings.goalie_envelope_lateral(),
		"goalie_envelope_depth": MatchSettings.goalie_envelope_depth(),
		"shot_power": MatchSettings.shot_power,
		"speed": MatchSettings.speed,
		"pass_speed": MatchSettings.pass_speed,
		"over_glass_shots": MatchSettings.over_glass_shots,
		"shot_hesitation": MatchSettings.shot_hesitation,
		"pass_hesitation": MatchSettings.pass_hesitation,
		"lock_home": clampi(int(home.get("lock", 0)), 0, Sim.LOCK_LABELS.size() - 1),
		"lock_away": clampi(int(away.get("lock", 0)), 0, Sim.LOCK_LABELS.size() - 1),
		"lock_player_home": int(home.get("lock_player", 0)),
		"lock_player_away": int(away.get("lock_player", 0))}
	opts.merge(jersey_match_opts(home, away))
	await fe.play_game(_selected_db(), {}, opts)
	await settle_after_workflow()
	return 0

## open the selected save with the same per-type behavior as the Open dialog
func open_saved() -> int:
	var i := saved_hub.current_index()
	if i < 0 or i >= saved.size():
		return 0
	settle_before_workflow()
	var s: Dictionary = saved[i]
	var kind := int(s["kind"])
	var sname: String = s["name"]
	if kind == 0:
		await fe.games.continue_exhibition(sname)
		rebuild_saved()
		await settle_after_workflow()
		return 0
	var l := League.open(sname, ".PO" if kind == 1 else ".LP")
	if l == null:
		await fe.message_dialog(["Error while reading the league!"])
		await settle_after_workflow()
		return 0
	await fe.leagues.tell_missing_packs(l)
	if kind == 1:
		fe.leagues.open_series(l)
		await fe.leagues.playoff_tree_screen()
	else:
		fe.leagues.open_league(l)
		await fe.leagues.league_calendar_screen()
	rebuild_saved()
	await settle_after_workflow()
	return 0

## enter the playoffs/league setup workflow
func launch_panel() -> int:
	settle_before_workflow()
	ui.show_pointer(false)
	var code = await fe.dispatch("stanley_cup_tree_screen" if mode == MODE_PLAYOFFS else "new_league_mode")
	if not (code is int):
		code = 0
	if code == 1:
		return 1
	refresh_content()
	await settle_after_workflow()
	ui.show_pointer(true)
	ui.reset_events()
	return 0

## rebuild content after a workflow ran (fresh league gating and save lists)
func refresh_content() -> void:
	rebuild_columns()
	rebuild_saved()
