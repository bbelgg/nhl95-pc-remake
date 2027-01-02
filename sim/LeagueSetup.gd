class_name LeagueSetup
## The New League team setup model, split out of sim/League.gd: the shared
## League Settings rows and their option encoding, user/team records, and the
## SetupRun column state machine that the setup screens (frontend/
## LeagueScreens.gd) drive. Pure data and synchronous key feeds, so headless
## tests can drive the whole flow. The Custom schedule rows live in
## sim/LeagueSchedule.gd.

# New League team setup: shared settings, user records, column state machine
# (front-end support lives here so headless tests can drive it; pinfo_create
# set the precedent. game code references League.* directly - always cached.)
# --------------------------------------------------------------------------------------------

## Shared state and rules for the New League team setup screens (both the
## NHL 94-95 Original two-column screen and the Custom three-column screen).
## Pure data plus synchronous key-feed methods: no FrontEnd, dialogs, or asset
## access, so headless tests drive the whole state machine. The async driver
## (LeagueScreens) runs the username/password dialogs and league creation
## around it; password bytes reuse League.password_store/text and the pinfo
## team-block layout, so persistence matches the legacy grid exactly.
##
## Settings reuse the game's enumerations: option_flags bits (Session docs),
## MatchSettings.CAM_LABELS order, period 5/10/20 bit mapping, series 1/3/5/7.

## setup modes
const SETUP_ORIGINAL := 0
const SETUP_CUSTOM := 1

## League Settings keys in screen order (the shared engine settings only; the
## Custom-only qualifier row is appended by setting_keys, so Original leagues
## keep the exact legacy column)
const SETTING_KEYS := ["pen", "off", "lines", "twoline", "inj",
	"camera", "period", "series", "goalie", "goalie_rebounds",
	"shot_power", "speed", "pass_speed", "over_glass",
	"music", "sound", "speech"]

## the settings column for a league kind: Original keeps the shared rows;
## Custom appends the "Teams Advancing to Playoffs" qualifier row before the
## shared Over Glass Shots row (the qualifier is Custom-only, Over Glass is not)
static func setting_keys(is_custom: bool) -> Array:
	var keys := SETTING_KEYS.duplicate()
	if is_custom:
		# Custom qualifier row goes before Over Glass Shots
		keys.insert(keys.find("over_glass"), "playoff")
	return keys

## The eight Injury Proneness modes, in UI order. 0 disables injuries; 2 is the
## faithful Original (the shipped probability and narrow impact paths); 1 is
## exactly half of Original; 3..6 are the broader varied-impact modes with
## 5/10/20/75% base probabilities; 7 is Varied Very Low, the same varied
## mechanics with exactly one tenth of Varied Low's probability. Bit 0x10 is
## the legacy enable bit. Modes 1 and 3..7 ride the free option_flag bits
## 20-22; mode 2 deliberately writes the legacy code 0 so a default block
## (0x7bff) stays byte-identical and an old "injuries on" save reads back as
## Original. Legacy level bits 17-19 are still decoded when bits 20-22 are
## clear (old code 1/2 -> Very Low, 4 -> Varied Normal, 5 -> Varied High,
## 0/3 -> Original).
const INJURY_OPTIONS := ["Off", "Very Low", "Original", "Varied Low", "Varied Normal", "Varied High", "Varied Extreme", "Varied Very Low"]
const INJURY_BIT := 0x10
const INJURY_LEVEL_SHIFT := 17
const INJURY_LEVEL_MASK := 7
const INJURY_MODE_SHIFT := 20
const INJURY_MODE_MASK := 7
const INJURY_ORIGINAL := 2
const INJURY_VERY_LOW := 1
const INJURY_VARIED_LOW := 3
const INJURY_VARIED_NORMAL := 4
const INJURY_VARIED_HIGH := 5
const INJURY_VARIED_EXTREME := 6
const INJURY_VARIED_VERY_LOW := 7

## the new eight-mode value of an option_flags word. Legacies have no bits
## 20-22, so the old level bits still decode; the old Normal code 3 was never
## written by the UI (Normal was encoded 0), so it reads as Original.
static func injury_mode(flags: int) -> int:
	if flags & INJURY_BIT == 0:
		return 0
	var code := (flags >> INJURY_MODE_SHIFT) & INJURY_MODE_MASK
	if code >= 1 and code <= 7:
		return code
	var legacy := (flags >> INJURY_LEVEL_SHIFT) & INJURY_LEVEL_MASK
	match legacy:
		1, 2:
			return INJURY_VERY_LOW
		4:
			return INJURY_VARIED_NORMAL
		5:
			return INJURY_VARIED_HIGH
	return INJURY_ORIGINAL

## write one new mode into an option_flags word, clearing both the new and the
## legacy level fields. Mode 2 uses the legacy code 0 (the default flags stay
## 0x7bff); Off clears the enable bit.
static func set_injury_mode(flags: int, mode: int) -> int:
	var f := flags & ~(INJURY_MODE_MASK << INJURY_MODE_SHIFT) \
		& ~(INJURY_LEVEL_MASK << INJURY_LEVEL_SHIFT)
	var m := clampi(mode, 0, 7)
	if m == 0:
		return f & ~INJURY_BIT
	f |= INJURY_BIT
	if m == INJURY_ORIGINAL:
		return f
	return f | ((m & INJURY_MODE_MASK) << INJURY_MODE_SHIFT)

## the faithful roll level used by PuckLogic for modes 0..2: Off 0, Very Low 2
## (Injury.proneness_threshold halves the Original value), Original 3. The
## varied modes keep the Original level for the unrelated severity roll.
static func injury_prone_level(mode: int) -> int:
	match mode:
		0:
			return 0
		1:
			return 2
	return 3

## the varied modes' base event percentages; 0 for the faithful modes (Varied
## Very Low is sub-percent, see injury_very_low_per_mille)
static func injury_base_percent(mode: int) -> int:
	match mode:
		3:
			return 5
		4:
			return 10
		5:
			return 20
		6:
			return 75
	return 0

static func injury_very_low_per_mille(strength: int) -> int:
	return Injury.varied_percent(INJURY_VARIED_LOW, strength)

## the faithful roll level of an option_flags word (kept for old callers/tests)
static func injury_proneness(flags: int) -> int:
	return injury_prone_level(injury_mode(flags))

## setting definition: key -> {label, options}; values cycle with LEFT/RIGHT.
## The Custom-only "playoff" row carries no fixed options: setting_options
## computes its even values from the league's team count.
static func setting_defs() -> Array:
	return [
		{"key": "pen", "label": "Penalties", "options": ["Off", "On"]},
		{"key": "off", "label": "Offsides", "options": ["Off", "On"]},
		{"key": "lines", "label": "Line Changes", "options": ["Off", "On", "Auto"]},
		{"key": "twoline", "label": "Two Line Pass", "options": ["Off", "On"]},
		{"key": "inj", "label": "Injuries", "options": INJURY_OPTIONS.duplicate()},
		{"key": "camera", "label": "Camera", "options": MatchSettings.CAM_LABELS.duplicate()},
		{"key": "period", "label": "Period Length", "options": MatchSettings.PERIOD_OPTIONS.duplicate()},
		{"key": "series", "label": "Playoff Games", "options": ["1", "3", "5", "7"]},
		{"key": "goalie", "label": "Goalie Envelope", "options": MatchSettings.GOALIE_ENVELOPE_LABELS.duplicate()},
		{"key": "goalie_rebounds", "label": "Goalie Rebounds", "options": MatchSettings.GOALIE_REBOUNDS_LABELS.duplicate()},
		{"key": "shot_power", "label": "Shot Power", "options": MatchSettings.SHOT_POWER_LABELS.duplicate()},
		{"key": "speed", "label": "Speed", "options": MatchSettings.SPEED_LABELS.duplicate()},
		{"key": "pass_speed", "label": "Pass Speed", "options": MatchSettings.PASS_SPEED_LABELS.duplicate()},
		{"key": "over_glass", "label": "Over Glass Shots", "options": MatchSettings.OVER_GLASS_LABELS.duplicate()},
		{"key": "music", "label": "Music", "options": ["Off", "On"]},
		{"key": "sound", "label": "Sound", "options": ["Off", "On"]},
		{"key": "speech", "label": "Digitized Speech", "options": ["Off", "On"]},
	]

## the Custom-only qualifier row's label (kept out of setting_defs so the
## Original column's definitions and order stay exactly as shipped)
const PLAYOFF_LABEL := "Teams Advancing to Playoffs"

## display/cycle options of one setting for a league of `n` teams: fixed for
## the engine rows, the even qualifier values for "playoff"
static func setting_options(key: String, n: int) -> Array:
	if key == "playoff":
		var out: Array = []
		for v in League.playoff_counts(n):
			out.append(str(v))
		return out
	for d in setting_defs():
		if str((d as Dictionary)["key"]) == key:
			return ((d as Dictionary)["options"] as Array).duplicate()
	return []

## the display string of one setting row ("<label>: <value>") for a league of
## `n` teams; the qualifier row reads the count from state["playoff"]
static func setting_row(key: String, state: Dictionary, n: int) -> String:
	if key == "playoff":
		return "%s: %d" % [PLAYOFF_LABEL, League.clamp_playoff_count(int(state.get("playoff", 0)), n)]
	var label := key
	for d in setting_defs():
		if str((d as Dictionary)["key"]) == key:
			label = str((d as Dictionary)["label"])
			break
	var opts := setting_options(key, n)
	if opts.is_empty():
		return "%s: -" % label
	return "%s: %s" % [label, str(opts[clampi(int(state.get(key, 0)), 0, opts.size() - 1)])]

## fresh settings state (key -> value index) from a flags/line_auto/camera/goalie_envelope/shot_power tuple.
## `n` is the Custom team count for the qualifier default (0 for Original, where
## the row is never shown).
static func default_state(opt_flags: int, line_auto: bool, camera: int, goalie_envelope: int = 0, shot_power: int = 0, speed: int = 0, pass_speed: int = 0, n: int = 0, over_glass_shots: int = 0, goalie_rebounds: int = 0) -> Dictionary:
	var st := {}
	st["playoff"] = League.default_playoff_teams(n)
	st["pen"] = 1 if opt_flags & 1 else 0
	st["off"] = 1 if opt_flags & 2 else 0
	st["lines"] = 0 if opt_flags & 4 == 0 else (2 if line_auto else 1)
	st["twoline"] = 1 if opt_flags & 8 else 0
	st["inj"] = injury_mode(opt_flags)
	st["music"] = 1 if opt_flags & 0x40 else 0
	st["sound"] = 1 if opt_flags & 0x80 else 0
	st["speech"] = 1 if opt_flags & 0x100 else 0
	st["camera"] = MatchSettings.camera_clamped(camera)
	st["period"] = MatchSettings.period_index(opt_flags)
	var ser := (opt_flags >> 12) & 7
	st["series"] = 0 if ser == 1 else (1 if ser == 3 else (2 if ser == 5 else 3))
	st["goalie"] = clampi(goalie_envelope, 0, MatchSettings.GOALIE_ENVELOPE_LABELS.size() - 1)
	st["goalie_rebounds"] = clampi(goalie_rebounds, 0, MatchSettings.GOALIE_REBOUNDS_LABELS.size() - 1)
	st["shot_power"] = clampi(shot_power, 0, MatchSettings.SHOT_POWER_LABELS.size() - 1)
	st["speed"] = clampi(speed, 0, MatchSettings.SPEED_LABELS.size() - 1)
	st["pass_speed"] = clampi(pass_speed, 0, MatchSettings.PASS_SPEED_LABELS.size() - 1)
	st["over_glass"] = clampi(over_glass_shots, 0, MatchSettings.OVER_GLASS_LABELS.size() - 1)
	return st

## cycle one setting's value with wrap; returns the new value. `teams` is the
## Custom league's team count, needed only by the dynamic "playoff" row (the
## other rows ignore it).
static func cycle_setting(state: Dictionary, key: String, dir: int, teams: int = 0) -> int:
	if key == "playoff":
		var counts := League.playoff_counts(teams)
		if counts.is_empty():
			state["playoff"] = 0
			return 0
		var cur := League.clamp_playoff_count(int(state.get("playoff", 0)), teams)
		var at := counts.find(cur)
		if at < 0:
			at = 0
		at = (at + (1 if dir >= 0 else -1) + counts.size()) % counts.size()
		state["playoff"] = int(counts[at])
		return int(counts[at])
	if key == "goalie":
		var n := MatchSettings.GOALIE_ENVELOPE_LABELS.size()
		var v := (int(state.get("goalie", 0)) + (1 if dir >= 0 else -1) + n) % n
		state["goalie"] = v
		return v
	if key == "goalie_rebounds":
		var n := MatchSettings.GOALIE_REBOUNDS_LABELS.size()
		var v := (int(state.get("goalie_rebounds", 0)) + (1 if dir >= 0 else -1) + n) % n
		state["goalie_rebounds"] = v
		return v
	if key == "shot_power":
		var n := MatchSettings.SHOT_POWER_LABELS.size()
		var v := (int(state.get("shot_power", 0)) + (1 if dir >= 0 else -1) + n) % n
		state["shot_power"] = v
		return v
	if key == "speed":
		var n := MatchSettings.SPEED_LABELS.size()
		var v := (int(state.get("speed", 0)) + (1 if dir >= 0 else -1) + n) % n
		state["speed"] = v
		return v
	if key == "pass_speed":
		var n := MatchSettings.PASS_SPEED_LABELS.size()
		var v := (int(state.get("pass_speed", 0)) + (1 if dir >= 0 else -1) + n) % n
		state["pass_speed"] = v
		return v
	var n := 0
	for d in setting_defs():
		if (d as Dictionary)["key"] == key:
			n = ((d as Dictionary)["options"] as Array).size()
			break
	if n < 2:
		return int(state.get(key, 0))
	var v := (int(state.get(key, 0)) + (1 if dir >= 0 else -1) + n) % n
	state[key] = v
	return v

## option_flags u32 for a settings state (period bits 10-11, series bits 12-14)
static func flags_for(state: Dictionary) -> int:
	var f := 0
	if int(state.get("pen", 0)): f |= 1
	if int(state.get("off", 0)): f |= 2
	if int(state.get("lines", 0)): f |= 4
	if int(state.get("twoline", 0)): f |= 8
	var inj := clampi(int(state.get("inj", 0)), 0, 7)
	f = set_injury_mode(f, inj)
	if int(state.get("music", 0)): f |= 0x40
	if int(state.get("sound", 0)): f |= 0x80
	if int(state.get("speech", 0)): f |= 0x100
	f |= MatchSettings.period_flags(clampi(int(state.get("period", 0)), 0, 6))
	f |= [0x1000, 0x3000, 0x5000, 0x7000][clampi(int(state.get("series", 0)), 0, 3)]
	return f

## line_auto switch for a settings state (bit 2 stays the persisted On rule)
static func line_auto_for(state: Dictionary) -> bool:
	return int(state.get("lines", 0)) == 2

## camera mode for a settings state (Session.CAM_* int)
static func camera_for(state: Dictionary) -> int:
	return MatchSettings.camera_clamped(int(state.get("camera", MatchSettings.CAM_CLOSE)))

## goalie envelope selector index for a settings state (0 Original, 1 Bigger,
## 2 Exaggerated); absent or invalid falls back to Original
static func goalie_envelope_for(state: Dictionary) -> int:
	return clampi(int(state.get("goalie", 0)), 0, MatchSettings.GOALIE_ENVELOPE_LABELS.size() - 1)

static func goalie_rebounds_for(state: Dictionary) -> int:
	return clampi(int(state.get("goalie_rebounds", 0)), 0, MatchSettings.GOALIE_REBOUNDS_LABELS.size() - 1)

## shot power selector index for a settings state (0 Original, 1 Hard, 2 Harder);
## absent or invalid falls back to Original
static func shot_power_for(state: Dictionary) -> int:
	return clampi(int(state.get("shot_power", 0)), 0, MatchSettings.SHOT_POWER_LABELS.size() - 1)

## speed selector index for a settings state (0 Original, 1 Fast, 2 Faster);
## absent or invalid falls back to Original
static func speed_for(state: Dictionary) -> int:
	return clampi(int(state.get("speed", 0)), 0, MatchSettings.SPEED_LABELS.size() - 1)

## pass speed selector index for a settings state (0 Original, 1 1.3x);
## absent or invalid falls back to Original
static func pass_speed_for(state: Dictionary) -> int:
	return clampi(int(state.get("pass_speed", 0)), 0, MatchSettings.PASS_SPEED_LABELS.size() - 1)

## over glass shots selector index for a settings state (0 Original, 1 Off);
## absent or invalid falls back to Original
static func over_glass_for(state: Dictionary) -> int:
	return clampi(int(state.get("over_glass", 0)), 0, MatchSettings.OVER_GLASS_LABELS.size() - 1)

## username of a pinfo team block, "" when CPU (name bytes empty)
static func team_user(pinfo: PackedByteArray, t: int) -> String:
	var e := 0x20 + t * 0x1e
	if t < 0 or pinfo.size() < e + 0x18:
		return ""
	if pinfo[e + 0x17] != 1:
		return ""
	return Database.cstring(pinfo, e, 11)

## display row for a team: "<name> - CPU" or "<name> - <username>"
static func team_row(name: String, user: String) -> String:
	return "%s - %s" % [name, user if user != "" else "CPU"]

## case-insensitive duplicate username check against other human teams
static func name_taken(pinfo: PackedByteArray, name: String, except: int) -> bool:
	for k in League.pinfo_places(pinfo):
		if k != except and pinfo[0x20 + k * 0x1e + 0x17] == 1 \
				and Database.cstring(pinfo, 0x20 + k * 0x1e, 11).to_lower() == name.to_lower():
			return true
	return false

## record a human assignment into a pinfo work copy (name + scrambled team
## password, human flag); mirrors _make_human's byte layout exactly
static func assign_user(pinfo: PackedByteArray, t: int, name: String, pw: String) -> void:
	var e := 0x20 + t * 0x1e
	for k in 0x16:
		pinfo[e + k] = 0
	var a := name.to_ascii_buffer()
	for i in 11:
		pinfo[e + i] = a[i] if i < a.size() and i < 10 else 0
	pinfo[e + 0x17] = 1
	League.password_store(pinfo, e + 0xb, t, pw)

## return a team to CPU (mirrors the legacy ToCPU clearing)
static func clear_user(pinfo: PackedByteArray, t: int) -> void:
	var e := 0x20 + t * 0x1e
	pinfo[e + 0x17] = 0
	for k in 0x16:
		pinfo[e + k] = 0

## controller resolution for Done: none (validate + stay), auto (single human),
## or a username choice (multiple humans)
static func controller_options(pinfo: PackedByteArray) -> Array:
	var out: Array = []
	for t in League.pinfo_places(pinfo):
		var u := team_user(pinfo, t)
		if u != "" and not out.has(u):
			out.append(u)
	return out

## --------------------------------------------------------------------------------------------
## team setup screens: column state machine (original 2-col, custom 3-col)
## --------------------------------------------------------------------------------------------
##
## Synchronous and asset-free: teams and dialogs are injected, so headless tests
## drive the full flow (navigation, wrapping, add/remove/claim/cpu,
## validation) through key-feed methods that return action tokens. The async
## driver (LeagueScreens) performs the dialogs the tokens request and applies
## the pure mutators below. Usernames/passwords live in the pinfo work copy
## (same bytes as the legacy grid), so creation reuses the legacy tail verbatim.

class SetupRun extends RefCounted:
	var mode := LeagueSetup.SETUP_ORIGINAL
	var set_name := "NHL 94-95 Original"  # the roster set label shown in the setup
	var mixed := false            # Custom field drawing teams from two roster sets
	var teams: Array = []        # [{idx, name}] alphabetical; mixed also has set/src
	var set_options: Array = []  # Custom middle Set row: [{name, teams, mixed, set}]
	var set_pos := 0             # selected option in set_options
	var pinfo := PackedByteArray()
	var count := 0               # human teams (recount after mutations)
	var settings := {}           # key -> value index (default_state below)
	var active_col := 0
	var set_cursor := 0          # settings column cursor
	var team_cursor := 0         # right-column cursor over team rows + Done
	var sel_pos := 0             # custom middle selector position into teams
	var mid_cursor := 0          # custom middle cursor: 0 Set row, 1 Team row, 2 all teams, then the schedule rows
	var inc_cursor := 0          # custom right cursor over included + Done
	var included: Array = []     # custom [{idx}] insertion order
	var sched := {"conf": 1, "div": 1, "cgames": 1, "dgames": 1, "xgames": 1}
	var overrides := {}          # custom idx -> {"conf": 0-based, "div": 1-based} manual picks
	var sub_team := -1           # custom team submenu (-1: team list)
	var sub_cursor := 0          # submenu cursor: 0 Control, 1 Conference, 2 Division
	var notice := ""             # driver-visible feedback text
	var sound_device := 2        # mirrors Session for row gating
	var sound_enabled := true

	## selectable middle-column rows (Set, Team, all teams plus the five schedule settings)
	const MID_COUNT := 8
	const MID_SCHEDULE := 3      # the first of the schedule's

	## submenu rows
	const SUB_COUNT := 3

	## inside the custom team submenu (right column shows one team's rows)
	func in_submenu() -> bool:
		return mode == LeagueSetup.SETUP_CUSTOM and sub_team >= 0

	## leave the submenu back to the team list (Esc); assignments persist
	func exit_sub() -> void:
		notice = ""
		sub_team = -1
		sub_cursor = 0

	func _ncols() -> int:
		return 2 if mode == LeagueSetup.SETUP_ORIGINAL else 3

	## right-column team rows (excluding the Done row); middle selector excluded
	func _right_teams() -> Array:
		if mode == LeagueSetup.SETUP_ORIGINAL:
			return teams
		var out: Array = []
		for it in included:
			out.append(it)
		return out

	func _right_count() -> int:
		return _right_teams().size() + 1   # teams plus the Done row

	func _right_cursor() -> int:
		return team_cursor if mode == LeagueSetup.SETUP_ORIGINAL else inc_cursor

	func _set_right_cursor(v: int) -> void:
		if mode == LeagueSetup.SETUP_ORIGINAL:
			team_cursor = v
		else:
			inc_cursor = v

	## the settings column for this mode: Original keeps the shared rows,
	## Custom appends the qualifier row
	func setting_keys() -> Array:
		return LeagueSetup.setting_keys(mode == LeagueSetup.SETUP_CUSTOM)

	## the league's team count (the qualifier row's valid range)
	func team_total() -> int:
		return _right_teams().size()

	## keep the qualifier count valid for the current team count (even, <= n):
	## called whenever the roster changes so a removed/added team never leaves
	## a stale value behind
	func clamp_playoff() -> void:
		var n := team_total()
		var cur := int(settings.get("playoff", 0))
		if cur <= 0:
			settings["playoff"] = League.default_playoff_teams(n)
		else:
			settings["playoff"] = League.clamp_playoff_count(cur, n)

	## settings rows skip sound-gated pairs (mirrors settings_entries gating)
	func _set_enabled(i: int) -> bool:
		var keys := setting_keys()
		if i < 0 or i >= keys.size():
			return false
		var key: String = keys[i]
		if key == "playoff":
			return mode == LeagueSetup.SETUP_CUSTOM and team_total() >= 2
		if (key == "music" or key == "sound") and sound_device == 0x10:
			return false
		if key == "speech" and not sound_enabled:
			return false
		return true

	## UP/DOWN: move the active column cursor (wraps; settings skip disabled).
	## Inside the team submenu the cursor moves over its three rows.
	func up_down(dir: int) -> void:
		notice = ""
		if in_submenu():
			sub_cursor = (sub_cursor + (1 if dir >= 0 else -1) + SUB_COUNT) % SUB_COUNT
			return
		if active_col == 0:
			var n := setting_keys().size()
			var c := set_cursor
			for k in n:
				c = (c + (1 if dir >= 0 else -1) + n) % n
				if _set_enabled(c):
					break
			set_cursor = c
			return
		if mode == LeagueSetup.SETUP_CUSTOM and active_col == 1:
			mid_cursor = (mid_cursor + (1 if dir >= 0 else -1) + MID_COUNT) % MID_COUNT
			return
		var total := _right_count()
		var c := (_right_cursor() + (1 if dir >= 0 else -1) + total) % total
		_set_right_cursor(c)

	## LEFT/RIGHT: settings cycle their value; on the custom middle column the
	## Team row steps the selector (wrapping) while a schedule row cycles its
	## own setting only — team selection never moves under schedule input.
	## Team columns ignore it so one button never acts twice. Inside the team
	## submenu the Conference/Division rows cycle (wrapping); the Control row
	## ignores it (C/Enter is the unambiguous control action: claiming needs
	## the name/password dialogs and CPU reset needs its password check).
	func left_right(dir: int) -> void:
		notice = ""
		if in_submenu():
			sub_cycle(dir)
			return
		if active_col == 0:
			LeagueSetup.cycle_setting(settings, setting_keys()[set_cursor], dir, team_total())
			return
		if mode == LeagueSetup.SETUP_CUSTOM and active_col == 1:
			if mid_cursor == 0:
				if set_options.size() > 1:
					set_pos = (set_pos + (1 if dir >= 0 else -1) + set_options.size()) % set_options.size()
					apply_set_option()
			elif mid_cursor == 1 and not teams.is_empty():
				sel_pos = (sel_pos + (1 if dir >= 0 else -1) + teams.size()) % teams.size()
			elif mid_cursor >= MID_SCHEDULE:
				LeagueSchedule.cycle_sched(sched, LeagueSchedule.SCHED_KEYS[mid_cursor - MID_SCHEDULE], dir)
				after_sched_change()

	## keep Divisions at least the conference count, then drop manual picks
	## the new configuration invalidates (automatic defaults always follow)
	func after_sched_change() -> void:
		if int(sched["div"]) < int(sched["conf"]):
			sched["div"] = int(sched["conf"])
		reassign_invalid()

	## drop manual conference/division picks the current configuration
	## invalidates (wrong conference range, division out of range, or a
	## division outside the team's conference). Valid picks survive every
	## change; teams without picks follow the automatic defaults.
	func reassign_invalid() -> void:
		var dc := LeagueSchedule.division_confs(int(sched["conf"]), int(sched["div"]))
		var drop := []
		for t in overrides:
			var a: Dictionary = overrides[t]
			if int(a.get("conf", -1)) < 0 or int(a.get("conf", -1)) >= int(sched["conf"]) \
					or int(a.get("div", 0)) < 1 or int(a.get("div", 0)) > int(sched["div"]) \
					or int(dc.get(int(a.get("div", 0)), -1)) != int(a.get("conf", -1)):
				drop.append(t)
		for t in drop:
			overrides.erase(t)

	## A: cycle the active column predictably (leaves the team submenu first)
	func press_a() -> String:
		notice = ""
		sub_team = -1
		sub_cursor = 0
		active_col = (active_col + 1) % _ncols()
		return ""

	## B: CPU control for a human team on the right (needs 2+ humans, like the
	## legacy grid); silent otherwise. The driver confirms + checks the team
	## password, then calls set_cpu. Inside the submenu B acts like C on the
	## Control row and is silent on the other rows.
	func press_b() -> String:
		notice = ""
		if in_submenu():
			if sub_cursor == 0 and LeagueSetup.team_user(pinfo, sub_team) != "" and count > 1:
				return "subcpu %d" % sub_team
			return ""
		if not _right_active():
			return ""
		var t := _right_team_at(_right_cursor())
		if t < 0 or LeagueSetup.team_user(pinfo, t) == "" or count <= 1:
			return ""
		return "cpu %d" % t

	## C/Enter: on the custom team list opens the team's submenu (claiming
	## moved there); on the Original list claims the team as before; the
	## middle selector adds; Done validates. Inside the submenu the Control
	## row claims (CPU teams) or offers the CPU reset (human teams), while
	## Conference/Division rows cycle immediately with no dialog.
	func press_c() -> String:
		notice = ""
		if in_submenu():
			return sub_press_c()
		if active_col == 0:
			return ""
		if mode == LeagueSetup.SETUP_CUSTOM and active_col == 1:
			if mid_cursor == 1:
				return _add_sel()
			if mid_cursor == 2:
				_add_all()
			return ""
		var rows := _right_count()
		var c := _right_cursor()
		if c >= rows - 1:
			return _done()
		var t := _right_team_at(c)
		if t < 0:
			return ""
		if mode == LeagueSetup.SETUP_CUSTOM:
			sub_team = t
			sub_cursor = 0
			return ""
		return "claim %d" % t

	## C/Enter inside the team submenu
	func sub_press_c() -> String:
		if sub_cursor == 1 or sub_cursor == 2:
			sub_cycle(1)
			return ""
		if LeagueSetup.team_user(pinfo, sub_team) == "":
			return "subclaim %d" % sub_team
		return "subcpu %d" % sub_team

	## cycle the submenu Conference/Division row under the cursor (wrapping);
	## the assignment stays valid by construction (a new conference takes its
	## first division; a new division takes its owning conference)
	func sub_cycle(dir: int) -> void:
		var cf := int(sched["conf"])
		var dv := int(sched["div"])
		var a := sub_assign(sub_team)
		if sub_cursor == 1 and cf > 0:
			var nc := (int(a["conf"]) + (1 if dir >= 0 else -1) + cf) % cf
			var owned := LeagueSchedule.conf_divisions(cf, dv, nc)
			overrides[sub_team] = {"conf": nc, "div": owned[0] if not owned.is_empty() else 1}
		elif sub_cursor == 2 and dv > 0:
			var nd := (int(a["div"]) - 1 + (1 if dir >= 0 else -1) + dv) % dv + 1
			overrides[sub_team] = {"conf": int(LeagueSchedule.division_confs(cf, dv)[nd]), "div": nd}

	## effective assignment of an included team: its manual pick, else the
	## automatic default for its position
	func sub_assign(t: int) -> Dictionary:
		if overrides.has(t):
			return overrides[t]
		var idxs := []
		for it in included:
			idxs.append(int(it["idx"]))
		return LeagueSchedule.auto_assign(idxs, int(sched["conf"]), int(sched["div"])).get(t, {"conf": 0, "div": 1})

	## every included team resolved (sorted indices): manual picks over the
	## automatic defaults. This is the saved setup state behind the rows.
	func resolved_assign() -> Dictionary:
		var idxs := []
		for it in included:
			idxs.append(int(it["idx"]))
		var out := LeagueSchedule.auto_assign(idxs, int(sched["conf"]), int(sched["div"]))
		for t in overrides:
			if out.has(t):
				out[t] = overrides[t]
		return out

	## X: remove the included team under the cursor (custom right column only,
	## never inside the submenu); the driver checks the team password for
	## human teams, then remove_team
	func press_x() -> String:
		notice = ""
		if in_submenu():
			return ""
		if mode == LeagueSetup.SETUP_CUSTOM and active_col == 2:
			var t := _right_team_at(inc_cursor)
			if t >= 0 and inc_cursor < _right_count() - 1:
				return "remove %d" % t
		return ""

	func esc() -> String:
		notice = ""
		return "abort"

	func _right_active() -> bool:
		return (mode == LeagueSetup.SETUP_ORIGINAL and active_col == 1) \
			or (mode == LeagueSetup.SETUP_CUSTOM and active_col == 2)

	func _right_team_at(row: int) -> int:
		var rows := _right_teams()
		if row < 0 or row >= rows.size():
			return -1
		var it = rows[row]
		return int(it["idx"]) if it is Dictionary else int(it)

	## Done validation shared by both screens (plus the custom schedule check)
	func _done() -> String:
		if mode == LeagueSetup.SETUP_CUSTOM and included.is_empty():
			notice = "Add at least one team first."
			return ""
		if count < 1:
			notice = "Assign at least one team to a human first."
			return ""
		var verr := validate_schedule()
		if verr != "":
			notice = verr
			return ""
		return "done"

	## custom schedule/configuration validation for Done and creation:
	## settings in range, divisions at least conferences, every included team
	## resolved to a valid conference/division (its division inside its
	## conference), and a generatable, persistable schedule. "" means valid.
	func validate_schedule() -> String:
		if mode != LeagueSetup.SETUP_CUSTOM:
			return ""
		for d in LeagueSchedule.sched_defs():
			var dd := d as Dictionary
			var v := int(sched.get(str(dd["key"]), 0))
			if v < int(dd["min"]) or v > int(dd["max"]):
				return "Invalid %s (fix the Schedule settings)." % str(dd["label"])
		var cf := int(sched["conf"])
		var dv := int(sched["div"])
		if dv < cf:
			return "Divisions cannot be fewer than conferences."
		var dc := LeagueSchedule.division_confs(cf, dv)
		if dc.size() != dv:
			return "Divisions cannot be fewer than conferences."
		var idxs := []
		for it in included:
			idxs.append(int(it["idx"]))
		var assign := resolved_assign()
		for t in idxs:
			if not assign.has(t):
				return "A team has no assignment (fix teams and Schedule)."
			var a: Dictionary = assign[t]
			if int(a.get("conf", -1)) < 0 or int(a.get("conf", -1)) >= cf \
					or int(a.get("div", 0)) < 1 or int(a.get("div", 0)) > dv \
					or int(dc.get(int(a.get("div", 0)), -1)) != int(a.get("conf", -1)):
				return "A team has an invalid conference/division."
		var gen := LeagueSchedule.generate_schedule(idxs, cf, dv,
			int(sched["cgames"]), int(sched["dgames"]), assign, int(sched.get("xgames", 1)))
		if not bool(gen.get("ok", false)):
			return "Cannot schedule these teams (%s)." % str(gen.get("error", "?"))
		if int(gen["games"]) > League.MAX_TEAM_GAMES:
			return "Schedule too large: %d games for each team, and %d is the most. Choose fewer against each opponent." % [int(gen["games"]), League.MAX_TEAM_GAMES]
		return ""

	## the roster-set choice represented by the current Set row
	func selected_set_index() -> int:
		if set_options.is_empty():
			return -1
		return int((set_options[clampi(set_pos, 0, set_options.size() - 1)] as Dictionary).get("set", -1))

	## roster sets represented by the teams that were actually added
	func source_sets() -> Array:
		var sets := {}
		for it in included:
			if it is Dictionary and it.has("set"):
				sets[int(it["set"])] = true
		var out := sets.keys()
		out.sort()
		return out

	## true when added teams came from more than one roster set
	func uses_mixed_sources() -> bool:
		return source_sets().size() > 1

	## every added team still sits in its source slot (so a single set can be
	## copied normally); a remapped destination requires the merged copy just
	## like a truly mixed field
	func source_slots_match() -> bool:
		for it in included:
			if it is Dictionary and it.has("set") \
					and int(it["idx"]) != int(it.get("src", it["idx"])):
				return false
		return true

	## the league must be assembled from the selected teams' own sources, not
	## from whichever roster the Set row happens to be browsing right now
	func needs_source_map() -> bool:
		if included.is_empty():
			return false
		if mixed or uses_mixed_sources():
			return true
		return not source_slots_match()

	## the single source set of the finished field, or -1 when it is mixed or
	## empty (the driver then uses the merged source-map copy)
	func primary_source_set() -> int:
		var sets := source_sets()
		if sets.size() == 1:
			return int(sets[0])
		if sets.is_empty():
			return selected_set_index()
		return -1

	## change the middle Set row: replace the whole selectable field (teams,
	## mixed source entries and the displayed name) and drop claims/assignments
	## that belonged to the old roster. The schedule configuration is kept.
	func apply_set_option() -> void:
		if set_options.is_empty():
			return
		var opt: Dictionary = set_options[clampi(set_pos, 0, set_options.size() - 1)]
		set_name = str(opt.get("name", set_name))
		mixed = bool(opt.get("mixed", false))
		teams = opt.get("teams", [])
		sel_pos = 0
		# already-added teams keep their destination slot and source metadata;
		# switching sets is how a Custom field selects teams from both sets.
		sub_team = -1
		sub_cursor = 0
		inc_cursor = clampi(inc_cursor, 0, maxi(0, _right_count() - 1))

	## add the middle selector team to the league (dup feedback, no dupes).
	## Normal sets keep their team id as the destination; a mixed setup assigns
	## the next free destination slot and remembers the source set/slot.
	func _add_sel() -> String:
		if not teams.is_empty():
			_add(teams[clampi(sel_pos, 0, teams.size() - 1)])
		return ""

	const FULL := "The league already has 64 teams, the most there can be."   # League.MAX_TEAMS

	## add every team of the chosen set that the league does not have yet
	func _add_all() -> void:
		var before := included.size()
		for sel: Dictionary in teams:
			_add(sel)
			if notice == FULL:
				return                          # (this one had no room)
		notice = "" if included.size() > before else "All teams of %s are included." % set_name

	## one team into the league; `notice` says why not
	func _add(sel: Dictionary) -> void:
		var src_idx := int(sel.get("src", sel["idx"]))
		var source_aware := mixed or not set_options.is_empty()
		var src_set := int(sel.get("set", selected_set_index()))
		if src_set < 0:
			src_set = 0
		var from_mixed_list := sel.has("set")
		# A team source is (set, source slot). Destination slots stay unique so
		# two Bostons from different sets can coexist; same-set additions keep
		# their historical slot whenever it is free.
		if source_aware:
			for it in included:
				if int(it.get("set", -1)) == src_set and int(it.get("src", -1)) == src_idx:
					notice = "%s is already included." % str(sel.get("name", src_idx))
					return
		var dest := src_idx
		if source_aware:
			var used := {}
			for it in included:
				used[int(it["idx"])] = true
			if from_mixed_list:
				dest = -1
			if dest < 0 or dest >= League.MAX_TEAMS or used.has(dest):
				dest = -1
				for d in League.MAX_TEAMS:
					if not used.has(d):
						dest = d
						break
				if dest < 0:
					notice = FULL
					return
		else:
			for it in included:
				if int(it["idx"]) == dest:
					notice = "%s is already included." % str(sel.get("name", dest))
					return
		var e := {"idx": dest}
		if source_aware:
			e["name"] = str(sel.get("name", dest))
			e["mixed"] = true
			e["set"] = src_set
			e["roster_set"] = src_set if from_mixed_list else RosterSets.league_set_index(src_set)
			e["src"] = src_idx
		included.append(e)
		clamp_playoff()
		inc_cursor = _right_count() - 2   # land on the added row

	## drop an included team (its user bytes and manual pick go with it: no
	## orphaned users, no stale assignments)
	func remove_team(idx: int) -> void:
		for i in included.size():
			if int(included[i]["idx"]) == idx:
				included.remove_at(i)
				break
		overrides.erase(idx)
		if sub_team == idx:
			sub_team = -1
			sub_cursor = 0
		var e := 0x20 + idx * 0x1e
		if pinfo.size() >= e + 0x17:
			for k in 0x16:
				pinfo[e + k] = 0
		recount()
		clamp_playoff()
		inc_cursor = clampi(inc_cursor, 0, maxi(0, _right_count() - 1))

	func assign(t: int, name: String, pw: String) -> void:
		LeagueSetup.assign_user(pinfo, t, name, pw)
		recount()

	func set_cpu(t: int) -> void:
		LeagueSetup.clear_user(pinfo, t)
		recount()

	func recount() -> void:
		var n := 0
		for t in League.pinfo_places(pinfo):
			if LeagueSetup.team_user(pinfo, t) != "":
				n += 1
		count = n

	## row text builders for paint (the qualifier row reads its count live)
	func settings_rows() -> Array:
		var out: Array = []
		var n := team_total()
		for key in setting_keys():
			out.append(LeagueSetup.setting_row(str(key), settings, n))
		return out

	func right_rows() -> Array:
		var out: Array = []
		var rows := _right_teams()
		if mode == LeagueSetup.SETUP_CUSTOM:
			if in_submenu():
				return sub_rows()
			var assign := resolved_assign()
			for it in rows:
				var idx := int(it["idx"])
				var a: Dictionary = assign.get(idx, {"conf": 0, "div": 1})
				out.append(LeagueSchedule.custom_row(_team_name(idx), LeagueSetup.team_user(pinfo, idx),
					int(a["conf"]) + 1, int(a["div"])))
		else:
			for it in rows:
				var idx := int(it["idx"])
				out.append(LeagueSetup.team_row(_team_name(idx), LeagueSetup.team_user(pinfo, idx)))
		out.append("Done")
		return out

	## the open team's submenu rows (Control, Conference, Division)
	func sub_rows() -> Array:
		var a := sub_assign(sub_team)
		var user := LeagueSetup.team_user(pinfo, sub_team)
		return ["Control: %s" % (user if user != "" else "CPU"),
			"Conference: %d" % (int(a["conf"]) + 1),
			"Division: %d" % int(a["div"])]

	func middle_rows() -> Array:
		var team_name := ""
		if not teams.is_empty():
			team_name = str(teams[clampi(sel_pos, 0, teams.size() - 1)]["name"])
		var out: Array = ["Set: " + set_name, "Team: " + team_name, "Add all: %d teams" % teams.size(), "", "Schedule"]
		for d in LeagueSchedule.sched_defs():
			var dd := d as Dictionary
			out.append("%s: %d" % [str(dd["label"]), int(sched.get(str(dd["key"]), 0))])
		return out

	func _team_name(idx: int) -> String:
		for t in included:
			if int(t["idx"]) == idx and t.has("name"):
				return str(t["name"])
		for t in teams:
			if int(t["idx"]) == idx:
				return str(t["name"])
		return "?%d" % idx

	## destination -> source selection for a mixed/remapped field
	## ({dest: {set, src}}); empty when normal single-source creation is enough
	func source_map() -> Dictionary:
		var out := {}
		if not needs_source_map():
			return out
		for it in included:
			if it is Dictionary and it.has("set"):
				out[int(it["idx"])] = {"set": int(it.get("set", 0)),
					"roster_set": int(it.get("roster_set", it.get("set", 0))),
					"src": int(it.get("src", it["idx"]))}
		return out

## fresh controller: alphabetical teams, empty CPU pinfo, settings from cfg triple
static func make_run(mode: int, teams: Array, opt_flags: int, line_auto: bool, camera: int, set_name: String = "NHL 94-95 Original", mixed := false) -> SetupRun:
	var r := SetupRun.new()
	r.mode = mode
	r.set_name = set_name
	r.mixed = mixed
	r.teams = teams
	r.pinfo = League.pinfo_create([], League.MAX_TEAMS if mode == SETUP_CUSTOM else League.PLACES)
	r.count = 0
	r.settings = default_state(opt_flags, line_auto, camera)
	r.sched = LeagueSchedule.sched_default()
	return r

