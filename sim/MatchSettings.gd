class_name MatchSettings
## The gameplay and presentation settings a match runs with, and the rules
## behind them: period lengths, camera, line-change Auto, goalie envelope,
## goalie rebounds, shot power, speed, pass speed, over-glass shots and the
## shot/pass hesitation choices. They are session-scoped (never part of the
## GAME.SET block); a few persist in user://settings.cfg.
##
## The simulation (sim/) reads these; the menus (frontend/) edit them. This
## file must not reference anything in frontend/, view/ or ui/.

const SafeFile := preload("res://loaders/SafeFile.gd")

## period length options in selector order, with their simulation durations.
## Modes 5/10/20 keep the legacy bits-10-11 encoding (indices 3/5/6); the
## short modes ride the extended bit (indices 0/1/2/4), so old blocks (bit
## clear) decode exactly as before and old code reads new saves as 5/10/20.
const PERIOD_OPTIONS := ["0.5", "1", "2", "5", "7", "10", "20"]
const PERIOD_SECONDS := [30, 60, 120, 300, 420, 600, 1200]
const PERIOD_EXT := 0x10000

## selector index (0..6) for a flags word: legacy bases 00/01/10/11 decode to
## 5/10/20/20 (the 11 alias is preserved); extended bases to 0.5/1/2/7
static func period_index(flags: int) -> int:
	var base := (flags >> 10) & 3
	if flags & PERIOD_EXT == 0:
		return [3, 5, 6, 6][base]
	return [0, 1, 2, 4][base]

## flags word bits for a selector index (legacy indices clear the ext bit)
static func period_flags(index: int) -> int:
	index = clampi(index, 0, 6)
	var cfg: Array = [[1, 0], [1, 1], [1, 2], [0, 0], [1, 3], [0, 1], [0, 2]][index]
	return (PERIOD_EXT if cfg[0] else 0) | (cfg[1] << 10)

## camera mode of the match view (a rendering preference, never simulation):
## Fixed Width Far (the rink at ~80% width with the right-side status
## column), Fixed Width Close (the current full-width rink + bottom HUD),
## Original (the pre-widescreen 320x168 panning view + bottom HUD).
## Session-scoped like line_auto (never in the GAME.SET block, so old saves
## keep their meaning); persisted in user://settings.cfg instead.
const CAM_FAR := 0
const CAM_CLOSE := 1
const CAM_ORIG := 2
const CAM_LABELS := ["Fixed Width Far", "Fixed Width Close", "Original"]
const CAM_SETTINGS_PATH := "user://settings.cfg"   # mirrors GameFiles.SETTINGS_PATH (statics cannot name the autoload)
static var camera := CAM_CLOSE
## line-change Auto for the new menu (Exhibition Match Settings, in-game Game
## Settings): session-scoped, never persisted. The persisted rule stays in
## option_flags bit 2 (On while Auto is active, so legacy readers and the
## sim's fatigue paths see lines enabled); old saves keep meaning On/Off
## exactly as before since no flag bit is repurposed.
static var line_auto := false
## Goalie save envelope: an anisotropic interception area around each goalie.
## Session-scoped like line_auto, never part of GAME.SET or a league's
## settings. The index is the selector value; Original is the shipped
## behaviour. League games carry the same selection.
##
## Coordinate orientation (rink/world space):
##   - X is lateral across the goal mouth (the crease half-width is
##     GOALIE_HOME_HALF_X = 0x40 = 64 px).
##   - Y is depth toward/away from the goal (each goal line is at y = +/- 0xe8).
## The envelope is wide laterally and narrow in depth so close-range shots can
## still travel toward the goal without being intercepted merely for being near
## the goalie.
const GOALIE_ENVELOPE_LABELS := ["Original", "Bigger", "Exaggerated"]
const GOALIE_ENVELOPE_LATERAL := [0, 16, 32]   # lateral half-width, pixels (X axis)
const GOALIE_ENVELOPE_DEPTH := [0, 6, 8]       # depth half-tolerance, pixels (Y axis)
static var goalie_envelope := 0

## the lateral half-width in pixels for the current selector index
static func goalie_envelope_lateral() -> int:
	return GOALIE_ENVELOPE_LATERAL[clampi(
		goalie_envelope, 0, GOALIE_ENVELOPE_LATERAL.size() - 1)]

## the depth half-tolerance in pixels for the current selector index
static func goalie_envelope_depth() -> int:
	return GOALIE_ENVELOPE_DEPTH[clampi(
		goalie_envelope, 0, GOALIE_ENVELOPE_DEPTH.size() - 1)]

## sanitize a stored lateral half-width: only the offered values are accepted
static func goalie_envelope_lateral_for(v: int) -> int:
	return v if v in GOALIE_ENVELOPE_LATERAL else 0

## sanitize a stored depth tolerance: only the offered values are accepted
static func goalie_envelope_depth_for(v: int) -> int:
	return v if v in GOALIE_ENVELOPE_DEPTH else 0

## cycle the selector forward/backward over the three choices in menu order
static func goalie_envelope_cycle(dir: int) -> void:
	var n := GOALIE_ENVELOPE_LATERAL.size()
	goalie_envelope = (clampi(goalie_envelope, 0, n - 1) + (1 if dir >= 0 else -1) + n) % n

const GOALIE_REBOUNDS_LABELS := ["Original", "Custom", "Random", "Random ?"]
static var goalie_rebounds := 0   # 0 Original, 1 Custom, 2 Random, 3 Random ? (session-scoped match-wide choice)
## Tweaked dangerous-rebound radii, measured in rink units from the defending
## goal centre (0, +/- 0xe8):
##   R_blue  = hypot(RINK_HALF_W 160, GOAL_LINE_Y 232 - BLUE_LINE_Y 78)
##           = 222.07206037680652 (blue-line corner at the boards)
##   R_crease = GOAL_LINE_Y 232 - crease front edge y 207
##            = 25 (rink art: the red crease line in front of the blue paint)
const GOALIE_REBOUND_R_BLUE := 222.07206037680652
const GOALIE_REBOUND_R_CREASE := 25.0
## Always 100% at the goal centre; the crease-to-centre interpolation ends here.
const GOALIE_REBOUND_PCT_GOAL := 100
## Shot-lane traffic corridor half-width (rink units). Players within this distance
## of the straight lane from shot release to the defending goal centre count as
## traffic (shooter and defending goalie excluded).
const GOALIE_REBOUND_SHOT_LANE_CORRIDOR := 40.0
## Velocity-prototype calibration: the weakest and strongest meaningful shot
## (planar) speed. At or below the weak end the velocity bonus is zero; at or
## above the strong end it is the full configured bonus; between them it scales
## linearly. Measured in the same fixed-point units as puck.vx/vy.
const GOALIE_REBOUND_VELOCITY_WEAK := 0x2000   # 8192
const GOALIE_REBOUND_VELOCITY_STRONG := 0x6000 # 24576

## accuracy multiplier table: shot accuracy 0..15 -> multiplier percent.
## applied to the configured Shot Accuracy Bonus to get the actual
## percentage-point contribution. Even accuracy 0 contributes 1% of the
## configured bonus so every player retains some dangerous-rebound
## opportunity when accuracy is the only active bonus source.
const GOALIE_REBOUND_ACCURACY_MULTIPLIERS := [1, 3, 5, 8, 10, 15, 20, 25, 30, 35, 40, 50, 70, 80, 90, 100]

## Match-wide Tweaked dangerous-rebound configuration. Session-scoped like
## goalie_envelope / line_auto / camera: shared by Exhibition, in-game and
## league games during a session, persisted to user://settings.cfg so the choice
## survives restarts and is consistent in every menu location. Old configs
## without these fields decode to the defaults below, which reproduce the
## previously tested Tweaked behaviour.
## All percentages are whole numbers 0..100 (Blue Line also offers 1%).
static var goalie_rebound_pct_blue := 1          # base danger at R_blue
static var goalie_rebound_pct_crease := 10       # base danger at R_crease
static var goalie_rebound_traffic_bonus_pct := 100   # per eligible lane player
static var goalie_rebound_accuracy_bonus_pct := 100  # accuracy 10-15 qualifies
static var goalie_rebound_velocity_bonus_pct := 0    # max bonus, scaled by speed
static var goalie_skill_rebound_bonus_pct := 0       # max reduction from goalie skill
static var goalie_rebound_cornerward_pct := 90   # cornerward direction share
static var goalie_rebound_rinkward_pct := 0      # rinkward direction share
## Derived cache: goalward is never authoritative, it is always the remaining
## share of the three-way distribution. Refreshed by
## goalie_rebound_refresh_goalward() after any corner/rink change.
static var goalie_rebound_goalward_pct := 10     # = 100 - cornerward - rinkward

## Saved Custom values, preserved when entering Random / Random ? so that
## switching back to Custom restores the user's configured preferences.
static var goalie_rebound_custom_pct_blue := 1
static var goalie_rebound_custom_pct_crease := 10
static var goalie_rebound_custom_traffic_bonus_pct := 100
static var goalie_rebound_custom_accuracy_bonus_pct := 100
static var goalie_rebound_custom_velocity_bonus_pct := 0
static var goalie_skill_rebound_custom_bonus_pct := 0
static var goalie_rebound_custom_cornerward_pct := 90
static var goalie_rebound_custom_rinkward_pct := 0

## True when the current Session pct values were produced by a random roll
## (Random / Random ? mode). Prevents re-rolling on menu refreshes or
## navigation; a new roll happens only on a fresh transition into Random /
## Random ?.
static var goalie_rebound_random_active := false

## percent labels 0%..100% in 10% steps
const GOALIE_REBOUND_PCT_LABELS := ["0%", "10%", "20%", "30%", "40%", "50%", "60%",
    "70%", "80%", "90%", "100%"]
## Blue Line labels: deliberately opens with 1% so the shipped default can be
## reproduced, then 10%..100%.
const GOALIE_REBOUND_BLUE_LABELS := ["1%", "10%", "20%", "30%", "40%", "50%", "60%",
    "70%", "80%", "90%", "100%"]
## Goalie Skill Rebound Bonus choices: the maximum percentage-point reduction
## a maximum-quality goalie applies to the environmental dangerous-rebound
## probability.
const GOALIE_SKILL_REBOUND_BONUS_VALUES := [0, 5, 10, 15, 20, 30, 40, 50, 60, 70, 80, 90, 100]
const GOALIE_SKILL_REBOUND_BONUS_LABELS := ["0%", "5%", "10%", "15%", "20%", "30%", "40%",
    "50%", "60%", "70%", "80%", "90%", "100%"]
## the settings.cfg section carrying the match-wide dangerous-rebound config
const GOALIE_REBOUND_CFG_PATH := "user://settings.cfg"
const GOALIE_REBOUND_CFG_SECTION := "goalie_rebounds"

## sanitize a stored percent: only whole 0..100 values accepted
static func goalie_rebound_pct_for(v: int) -> int:
	v = clampi(v, 0, 100)
	return v if v % 10 == 0 else 0

## sanitize a stored Blue Line percent: 1% or 10%..100%
static func goalie_rebound_blue_for(v: int) -> int:
	if v == 1:
		return 1
	return goalie_rebound_pct_for(v)

## parse one of the percent labels back to an int percent
static func goalie_rebound_label_to_pct(label: String) -> int:
	var t := label.strip_edges()
	if t == "1%":
		return 1
	if t.length() > 1 and t.ends_with("%"):
		return goalie_rebound_pct_for(int(t.left(t.length() - 1)))
	return 0

## format an int percent as a label
static func goalie_rebound_pct_to_label(v: int) -> String:
	return "%d%%" % v if v != 1 else "1%"

## the Blue Line selector labels
static func goalie_rebound_blue_labels() -> PackedStringArray:
	var out := PackedStringArray()
	out.append("1%")
	for p in [10, 20, 30, 40, 50, 60, 70, 80, 90, 100]:
		out.append("%d%%" % p)
	return out

## the generic percent selector labels
static func goalie_rebound_pct_labels() -> PackedStringArray:
	var out := PackedStringArray()
	for p in [0, 10, 20, 30, 40, 50, 60, 70, 80, 90, 100]:
		out.append("%d%%" % p)
	return out

## sanitize a stored Goalie Skill Rebound Bonus: only the offered values
static func goalie_skill_rebound_bonus_for(v: int) -> int:
	return v if v in GOALIE_SKILL_REBOUND_BONUS_VALUES else 0

## selector index of a Goalie Skill Rebound Bonus value
static func goalie_skill_rebound_bonus_index(v: int) -> int:
	var i := GOALIE_SKILL_REBOUND_BONUS_VALUES.find(goalie_skill_rebound_bonus_for(v))
	return i if i >= 0 else 0

## the Goalie Skill Rebound Bonus selector labels
static func goalie_skill_rebound_bonus_labels() -> PackedStringArray:
	return PackedStringArray(GOALIE_SKILL_REBOUND_BONUS_LABELS)

## cycle the Goalie Skill Rebound Bonus forward or backward over its labels
static func goalie_skill_rebound_bonus_cycle(ref: int, dir: int) -> int:
	var n := GOALIE_SKILL_REBOUND_BONUS_VALUES.size()
	var i := goalie_skill_rebound_bonus_index(ref)
	i = (i + (1 if dir >= 0 else -1) + n) % n
	return int(GOALIE_SKILL_REBOUND_BONUS_VALUES[i])

## the percentage-point reduction from goalie skill: quality (0..1) times the
## selected maximum bonus. The menu setting is sanitized to an offered value.
static func goalie_rebound_skill_reduction(goalie_quality: float, bonus_pct: int) -> float:
	return clampf(goalie_quality, 0.0, 1.0) * float(goalie_skill_rebound_bonus_for(bonus_pct))

## apply the goalie skill reduction AFTER the environmental probability has
## been calculated and clamped to 0..100. The result stays in 0..100.
static func goalie_rebound_apply_skill(environment_pct: float, goalie_quality: float,
		bonus_pct: int) -> float:
	var base := clampf(environment_pct, 0.0, 100.0)
	return clampf(base - goalie_rebound_skill_reduction(goalie_quality, bonus_pct), 0.0, 100.0)

## Three-way dangerous-rebound outcome identifiers. Goalward is not stored:
## it is always the remaining share after cornerward and rinkward.
const REBOUND_OUTCOME_CORNERWARD := 0
const REBOUND_OUTCOME_RINKWARD := 1
const REBOUND_OUTCOME_GOALWARD := 2

## Sanitize the three-way distribution in place: each editable share is a whole
## percentage and cornerward + rinkward never exceeds 100. If a stale/invalid
## pair is supplied, rinkward gives way first so cornerward is preserved.
## Goalward is then recalculated as the exact remainder.
static func goalie_rebound_sanitize_distribution() -> void:
	goalie_rebound_cornerward_pct = goalie_rebound_pct_for(goalie_rebound_cornerward_pct)
	goalie_rebound_rinkward_pct = goalie_rebound_pct_for(goalie_rebound_rinkward_pct)
	if goalie_rebound_cornerward_pct + goalie_rebound_rinkward_pct > 100:
		goalie_rebound_rinkward_pct = 100 - goalie_rebound_cornerward_pct
	goalie_rebound_goalward_pct = 100 - goalie_rebound_cornerward_pct - goalie_rebound_rinkward_pct

## Recalculate the derived goalward cache from the two editable shares.
static func goalie_rebound_refresh_goalward() -> void:
	goalie_rebound_sanitize_distribution()

## Cycle one editable share within the discrete 0%..100% label options, never
## exceeding `max_value`. Scanning wraps like the existing single-value cycle,
## so a value at its maximum advances to the first valid option (normally 0%)
## instead of creating an invalid combination or changing the other setting.
static func _goalie_rebound_bounded_cycle(ref: int, max_value: int, dir: int) -> int:
	var n := GOALIE_REBOUND_PCT_LABELS.size()
	var start := goalie_rebound_pct_index(ref)
	var idx := start
	for _k in n:
		idx = (idx + (1 if dir >= 0 else -1) + n) % n
		var v := goalie_rebound_label_to_pct(GOALIE_REBOUND_PCT_LABELS[idx])
		if v <= max_value:
			return v
	return mini(goalie_rebound_pct_for(ref), max_value)

## cycle the cornerward share, keeping the current rinkward share when valid.
## Goalward is recalculated from the pair.
static func goalie_rebound_cornerward_cycle(dir: int) -> void:
	goalie_rebound_sanitize_distribution()
	goalie_rebound_cornerward_pct = _goalie_rebound_bounded_cycle(
		goalie_rebound_cornerward_pct, 100 - goalie_rebound_rinkward_pct, dir)
	goalie_rebound_refresh_goalward()

## cycle the rinkward share, keeping the current cornerward share when valid.
## Goalward is recalculated from the pair.
static func goalie_rebound_rinkward_cycle(dir: int) -> void:
	goalie_rebound_sanitize_distribution()
	goalie_rebound_rinkward_pct = _goalie_rebound_bounded_cycle(
		goalie_rebound_rinkward_pct, 100 - goalie_rebound_cornerward_pct, dir)
	goalie_rebound_refresh_goalward()

## Select one dangerous-rebound outcome from a single 0..99 roll against the
## cumulative distribution. Uses the same effective sanitization as gameplay so
## a stale pair can never yield an impossible total.
static func goalie_rebound_outcome_for_roll(roll: int) -> int:
	var corner := clampi(goalie_rebound_cornerward_pct, 0, 100)
	var rink := clampi(goalie_rebound_rinkward_pct, 0, 100)
	if corner + rink > 100:
		rink = 100 - corner
	if roll < corner:
		return REBOUND_OUTCOME_CORNERWARD
	if roll < corner + rink:
		return REBOUND_OUTCOME_RINKWARD
	return REBOUND_OUTCOME_GOALWARD

## cycle any single percent setting (Blue Line / Goal Crease / traffic / accuracy /
## velocity) forward or backward over its labels; returns the new percent
static func goalie_rebound_pct_cycle(ref: int, labels: PackedStringArray, dir: int) -> int:
	var found := -1
	for p in range(labels.size()):
		var t := labels[p].strip_edges()
		var pv := 0
		if t == "1%":
			pv = 1
		elif t.length() > 1 and t.ends_with("%"):
			pv = int(t.left(t.length() - 1))
		if pv == ref:
			found = p
			break
	if found < 0:
		found = 0
	var n := labels.size()
	var i := (found + (1 if dir >= 0 else -1) + n) % n
	var t := labels[i].strip_edges()
	return 1 if t == "1%" else int(t.left(t.length() - 1).to_int())

## the match-wide goalward share used by the direction roll: always derived
## from the two editable shares, never read from an independently stored value
static func goalie_rebound_goalward_chance() -> int:
	var corner := clampi(goalie_rebound_cornerward_pct, 0, 100)
	var rink := clampi(goalie_rebound_rinkward_pct, 0, 100)
	if corner + rink > 100:
		rink = 100 - corner
	return 100 - corner - rink

## selector index of a Blue Line percent in the blue labels (1% -> 0, 10% -> 1, ..)
static func goalie_rebound_blue_index(pct: int) -> int:
	if pct == 1:
		return 0
	return clampi(pct / 10, 1, 10)

## selector index of a whole percent in the generic percent labels
static func goalie_rebound_pct_index(pct: int) -> int:
	return clampi(pct / 10, 0, 10)

## normalize a release planar speed to a 0..1 velocity factor for the prototype:
## 0 at/below the weak end, 1 at/above the strong end, linear between.
static func goalie_rebound_velocity_factor(speed: float) -> float:
	var weak := GOALIE_REBOUND_VELOCITY_WEAK
	var strong := GOALIE_REBOUND_VELOCITY_STRONG
	if strong <= weak:
		return 0.0
	var f := (speed - weak) / (strong - weak)
	return clampf(f, 0.0, 1.0)

## dangerous-rebound activation probability in percent for a shot-origin distance,
## within the R_blue hard-zero boundary. All inputs captured at shot/pass-shot
## release; nothing is re-derived at goalie contact.
##   d            distance from shot origin to defending goal centre
##   traffic      eligible skaters in the shot lane
##   accuracy     shooter/passer accuracy (0-15); 10-15 qualifies for the bonus
##   velocity_factor normalized release speed 0..1 (0 means no velocity bonus)
static func goalie_rebound_danger_percent(d: float, traffic: int = 0, accuracy: int = 0,
		velocity_factor: float = 0.0) -> float:
	# Hard zero: no dangerous rebound outside the permitted radius, regardless
	# of traffic, accuracy or velocity bonuses.
	if d > GOALIE_REBOUND_R_BLUE:
		return 0.0
	var base := 0.0
	if d >= GOALIE_REBOUND_R_CREASE:
		base = float(goalie_rebound_pct_blue) + float(goalie_rebound_pct_crease - goalie_rebound_pct_blue) \
			* (GOALIE_REBOUND_R_BLUE - d) / (GOALIE_REBOUND_R_BLUE - GOALIE_REBOUND_R_CREASE)
	else:
		base = float(goalie_rebound_pct_crease) + float(GOALIE_REBOUND_PCT_GOAL - goalie_rebound_pct_crease) \
			* (GOALIE_REBOUND_R_CREASE - d) / GOALIE_REBOUND_R_CREASE
	var pct := base
	pct += float(traffic) * float(goalie_rebound_traffic_bonus_pct)
	# accuracy bonus: multiplier table by shot accuracy 0..15, applied to the
	# configured Shot Accuracy Bonus percent. Always applies (even accuracy 0
	# contributes 1% of the configured bonus); accuracy 15 reaches the full
	# configured amount. Lookup uses the value captured at shot release.
	if accuracy >= 0 and accuracy <= 15:
		var mult := int(GOALIE_REBOUND_ACCURACY_MULTIPLIERS[clampi(accuracy, 0, 15)])
		pct += float(goalie_rebound_accuracy_bonus_pct) * float(mult) / 100.0
	pct += float(goalie_rebound_velocity_bonus_pct) * velocity_factor
	return clampf(pct, 0.0, 100.0)

## normalize the two distance anchors so Goal Crease >= Blue Line, keeping the
## base-probability curve monotonic (it never decreases as the shot gets closer
## to the goal). `changed_blue` indicates which anchor was just edited:
##   true  -> Blue Line was changed; if it now exceeds Goal Crease, raise Crease
##   false -> Goal Crease was changed; if it now falls below Blue Line, lower Blue
static func goalie_rebound_normalize_anchors(changed_blue: bool) -> void:
	if changed_blue:
		if goalie_rebound_pct_blue > goalie_rebound_pct_crease:
			goalie_rebound_pct_crease = goalie_rebound_pct_blue
	else:
		if goalie_rebound_pct_crease < goalie_rebound_pct_blue:
			goalie_rebound_pct_blue = goalie_rebound_pct_crease

## load the match-wide dangerous-rebound config from user://settings.cfg;
## missing fields or a missing file decode to the defaults. Invalid saved
## combinations (Goal Crease < Blue Line) are normalized on load.
static func goalie_rebound_load_cfg() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(GOALIE_REBOUND_CFG_PATH) != OK:
		return
	goalie_rebound_pct_blue = goalie_rebound_blue_for(int(cfg.get_value(GOALIE_REBOUND_CFG_SECTION, "blue_line", 1)))
	goalie_rebound_pct_crease = goalie_rebound_pct_for(int(cfg.get_value(GOALIE_REBOUND_CFG_SECTION, "goal_crease", 10)))
	goalie_rebound_traffic_bonus_pct = goalie_rebound_pct_for(int(cfg.get_value(GOALIE_REBOUND_CFG_SECTION, "traffic_bonus", 100)))
	goalie_rebound_accuracy_bonus_pct = goalie_rebound_pct_for(int(cfg.get_value(GOALIE_REBOUND_CFG_SECTION, "accuracy_bonus", 100)))
	goalie_rebound_velocity_bonus_pct = goalie_rebound_pct_for(int(cfg.get_value(GOALIE_REBOUND_CFG_SECTION, "velocity_bonus", 0)))
	goalie_skill_rebound_bonus_pct = goalie_skill_rebound_bonus_for(int(cfg.get_value(GOALIE_REBOUND_CFG_SECTION, "skill_rebound_bonus", 0)))
	goalie_rebound_cornerward_pct = goalie_rebound_pct_for(int(cfg.get_value(GOALIE_REBOUND_CFG_SECTION, "cornerward", 90)))
	# configs saved before the rinkward share existed default to 0%, which
	# reproduces the previous cornerward/goalward split exactly.
	goalie_rebound_rinkward_pct = goalie_rebound_pct_for(int(cfg.get_value(GOALIE_REBOUND_CFG_SECTION, "rinkward", 0)))
	# reject/sanitize invalid stored pairs and recalculate goalward
	goalie_rebound_refresh_goalward()
	# on load, Blue Line is the outer anchor; raise Crease if needed
	goalie_rebound_normalize_anchors(true)
	# initialize the Custom preservation slots from the loaded values
	goalie_rebound_snapshot_custom()

## store the match-wide dangerous-rebound config to user://settings.cfg,
## keeping the other keys.
static func goalie_rebound_save_cfg() -> void:
	var cfg := ConfigFile.new()
	cfg.load(GOALIE_REBOUND_CFG_PATH)
	cfg.set_value(GOALIE_REBOUND_CFG_SECTION, "blue_line", goalie_rebound_pct_blue)
	cfg.set_value(GOALIE_REBOUND_CFG_SECTION, "goal_crease", goalie_rebound_pct_crease)
	cfg.set_value(GOALIE_REBOUND_CFG_SECTION, "traffic_bonus", goalie_rebound_traffic_bonus_pct)
	cfg.set_value(GOALIE_REBOUND_CFG_SECTION, "accuracy_bonus", goalie_rebound_accuracy_bonus_pct)
	cfg.set_value(GOALIE_REBOUND_CFG_SECTION, "velocity_bonus", goalie_rebound_velocity_bonus_pct)
	cfg.set_value(GOALIE_REBOUND_CFG_SECTION, "skill_rebound_bonus", goalie_skill_rebound_bonus_pct)
	cfg.set_value(GOALIE_REBOUND_CFG_SECTION, "cornerward", goalie_rebound_cornerward_pct)
	cfg.set_value(GOALIE_REBOUND_CFG_SECTION, "rinkward", goalie_rebound_rinkward_pct)
	SafeFile.write(GOALIE_REBOUND_CFG_PATH, cfg.encode_to_text().to_utf8_buffer())

## snapshot the current Session pct values into the Custom preservation slots.
static func goalie_rebound_snapshot_custom() -> void:
	goalie_rebound_custom_pct_blue = goalie_rebound_pct_blue
	goalie_rebound_custom_pct_crease = goalie_rebound_pct_crease
	goalie_rebound_custom_traffic_bonus_pct = goalie_rebound_traffic_bonus_pct
	goalie_rebound_custom_accuracy_bonus_pct = goalie_rebound_accuracy_bonus_pct
	goalie_rebound_custom_velocity_bonus_pct = goalie_rebound_velocity_bonus_pct
	goalie_skill_rebound_custom_bonus_pct = goalie_skill_rebound_bonus_pct
	goalie_rebound_custom_cornerward_pct = goalie_rebound_cornerward_pct
	goalie_rebound_custom_rinkward_pct = goalie_rebound_rinkward_pct

## restore the saved Custom values into the Session pct slots.
static func goalie_rebound_restore_custom() -> void:
	goalie_rebound_pct_blue = goalie_rebound_custom_pct_blue
	goalie_rebound_pct_crease = goalie_rebound_custom_pct_crease
	goalie_rebound_traffic_bonus_pct = goalie_rebound_custom_traffic_bonus_pct
	goalie_rebound_accuracy_bonus_pct = goalie_rebound_custom_accuracy_bonus_pct
	goalie_rebound_velocity_bonus_pct = goalie_rebound_custom_velocity_bonus_pct
	goalie_skill_rebound_bonus_pct = goalie_skill_rebound_custom_bonus_pct
	goalie_rebound_cornerward_pct = goalie_rebound_custom_cornerward_pct
	goalie_rebound_rinkward_pct = goalie_rebound_custom_rinkward_pct
	goalie_rebound_refresh_goalward()

## generate a random valid configuration for all eight dangerous-rebound
## settings, stored directly into the Session pct slots (the values used by
## gameplay). Goal Crease is always >= Blue Line; Cornerward + Rinkward never
## exceeds 100 and Goalward is derived as the remainder.
static func goalie_rebound_generate_random() -> void:
	var blue := goalie_rebound_blue_labels().size()
	var crease := goalie_rebound_blue_labels().size()
	var traffic := goalie_rebound_pct_labels().size()
	var accuracy := goalie_rebound_pct_labels().size()
	var velocity := goalie_rebound_pct_labels().size()
	var corner := goalie_rebound_pct_labels().size()
	# Blue Line: 1%, 10% .. 100% (index 0 .. 10)
	goalie_rebound_pct_blue = 1 if randi() % blue == 0 else (randi() % 10 + 1) * 10
	# Goal Crease: 1%, 10% .. 100%, constrained to be >= Blue Line
	var crease_min := goalie_rebound_pct_blue
	var crease_vals := []
	for p in [1, 10, 20, 30, 40, 50, 60, 70, 80, 90, 100]:
		if p >= crease_min:
			crease_vals.append(p)
	goalie_rebound_pct_crease = crease_vals[randi() % crease_vals.size()]
	# Traffic / Accuracy / Velocity: 0% .. 100%
	goalie_rebound_traffic_bonus_pct = (randi() % 11) * 10
	goalie_rebound_accuracy_bonus_pct = (randi() % 11) * 10
	goalie_rebound_velocity_bonus_pct = (randi() % 11) * 10
	goalie_skill_rebound_bonus_pct = int(GOALIE_SKILL_REBOUND_BONUS_VALUES[
		randi() % GOALIE_SKILL_REBOUND_BONUS_VALUES.size()])
	# Cornerward: 0% .. 100%; Rinkward: 0% .. (100 - Cornerward); Goalward derived
	goalie_rebound_cornerward_pct = (randi() % 11) * 10
	var rink_steps := (100 - goalie_rebound_cornerward_pct) / 10
	goalie_rebound_rinkward_pct = (randi() % (rink_steps + 1)) * 10
	goalie_rebound_refresh_goalward()
	goalie_rebound_random_active = true

static func goalie_rebounds_for(v: int) -> int:
	return v if v in [0, 1, 2, 3] else 0

static func goalie_rebounds_toggle() -> void:
	var old := goalie_rebounds
	goalie_rebounds = (goalie_rebounds + 1) % 4
	# Entering Custom: restore the user's saved Custom values.
	if goalie_rebounds == 1:
		goalie_rebound_restore_custom()
	# Leaving Custom: snapshot current values so they survive Random modes.
	if old == 1:
		goalie_rebound_snapshot_custom()
	# Entering Random / Random ?: generate a fresh random configuration.
	if goalie_rebounds in [2, 3]:
		goalie_rebound_generate_random()

## Euclidean distance from the original shot position to the defending goal
## centre, mirrored for either net.
static func goalie_rebound_shot_distance(shot_x: int, shot_y: int, goal_y: int) -> float:
	var dx := float(shot_x)
	var dy := float(shot_y - goal_y)
	return sqrt(dx * dx + dy * dy)

## Shortest distance from point (px, py) to the finite segment (ax, ay)->(bx, by),
## in rink units. The projection is clamped to the segment, so a player behind the
## shooter or beyond the goal is measured against the nearest endpoint rather than
## against the infinite line through them.
static func shot_lane_point_segment_distance(px: float, py: float, ax: float, ay: float, bx: float, by: float) -> float:
	var abx := bx - ax
	var aby := by - ay
	var len2 := abx * abx + aby * aby
	if len2 == 0.0:
		return sqrt((px - ax) * (px - ax) + (py - ay) * (py - ay))
	var t := ((px - ax) * abx + (py - ay) * aby) / len2
	t = clampf(t, 0.0, 1.0)
	var cx := ax + t * abx
	var cy := ay + t * aby
	return sqrt((px - cx) * (px - cx) + (py - cy) * (py - cy))

## Shot Power: Original (stock) or Harder (mapped effective power).
## Session-scoped like line_auto and goalie_envelope, never part of GAME.SET
## or a league's settings. League games carry the same selection.
##
## Shot Power mappings convert the player's shot-power rating (0-15) to an
## effective power via explicit lookup tables. Values above 15 genuinely
## produce stronger shots; nothing clamps them back to 15.
##
## Original uses the unmodified rating. Hard is a milder boost (4-18, capped
## at 18 for rating 15); Harder is the full boost (8-20).
const SHOT_POWER_LABELS := ["Original", "Hard", "Harder"]
const SHOT_POWER_HARD := [4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18, 18]
const SHOT_POWER_HARDER := [8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 17, 18, 18, 19, 19, 20]
static var shot_power := 0

## the effective shot power for a player rating given the current setting:
## Original = unmodified, Hard = mild boost, Harder = full boost.
static func shot_power_effective(rating: int) -> int:
	if shot_power == 0:
		return rating
	if shot_power == 1:
		return SHOT_POWER_HARD[clampi(rating, 0, SHOT_POWER_HARD.size() - 1)]
	return SHOT_POWER_HARDER[clampi(rating, 0, SHOT_POWER_HARDER.size() - 1)]

## sanitize a stored setting: only 0, 1 or 2 are accepted
static func shot_power_for(v: int) -> int:
	return v if v in [0, 1, 2] else 0

## cycle through Original -> Hard -> Harder -> Original
static func shot_power_toggle() -> void:
	shot_power = (shot_power + 1) % 3

## Speed: Original (stock) or Faster (mapped effective speed).
## Session-scoped like line_auto and goalie_envelope, never part of GAME.SET
## or a league's settings. League games carry the same selection.
##
## Speed mappings convert the player's speed rating (0-15) to an effective
## speed via explicit lookup tables. Values above 15 genuinely produce higher
## skating speeds through faster acceleration; nothing clamps them back to 15.
## The max speed cap remains stamina-based (Tables.max_speed_sq).
##
## Original uses the unmodified rating. Fast is a milder boost (4-18, capped
## at 18 for rating 15); Faster is the full boost (8-20).
const SPEED_LABELS := ["Original", "Fast", "Faster"]
const SPEED_FAST := [4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18, 18]
const SPEED_FASTER := [8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 17, 18, 18, 19, 19, 20]
static var speed := 0

## the effective speed rating for a player given the current setting:
## Original = unmodified, Fast = mild boost, Faster = full boost.
static func speed_effective(rating: int) -> int:
	if speed == 0:
		return rating
	if speed == 1:
		return SPEED_FAST[clampi(rating, 0, SPEED_FAST.size() - 1)]
	return SPEED_FASTER[clampi(rating, 0, SPEED_FASTER.size() - 1)]

## sanitize a stored setting: only 0, 1 or 2 are accepted
static func speed_for(v: int) -> int:
	return v if v in [0, 1, 2] else 0

## cycle through Original -> Fast -> Faster -> Original
static func speed_toggle() -> void:
	speed = (speed + 1) % 3

## Pass Speed: Original (stock) or 1.3x (pass velocities scaled by 13/10).
## Session-scoped like line_auto, goalie_envelope, shot_power and speed, never
## part of GAME.SET or a league's settings. League games carry the same
## selection.
##
## The multiplier is applied after the existing pass velocity calculation in
## PuckLogic.do_pass / pass_to_entity, preserving direction and relative pass
## strength differences. Shots, one-timers, rebounds, loose pucks and goalie
## clearances are unaffected.
const PASS_SPEED_LABELS := ["Original", "1.3x"]
static var pass_speed := 0

## the pass velocity multiplier numerator when 1.3x is active (13/10).
static func pass_speed_multiplier_num() -> int:
	return 13 if pass_speed == 1 else 10

## sanitize a stored setting: only 0 or 1 are accepted
static func pass_speed_for(v: int) -> int:
	return v if v in [0, 1] else 0

## toggle between Original and 1.3x
static func pass_speed_toggle() -> void:
	pass_speed = 1 - pass_speed

## Over Glass Shots: Original lets direct shots rise over the glass; Off keeps
## the peak-height cap in PuckLogic.do_shot. Session-scoped like the other new
## gameplay choices; league games carry the selection in the setup trailer.
const OVER_GLASS_LABELS := ["Original", "Off"]
static var over_glass_shots := 0

## sanitize a stored setting: only 0 or 1 are accepted
static func over_glass_for(v: int) -> int:
	return v if v in [0, 1] else 0

## cycle Original -> Off -> Original
static func over_glass_toggle() -> void:
	over_glass_shots = 1 - over_glass_shots

## Shot Hesitation: per-team (home/away) session-scoped choice. When Off, C
## press uses the legacy immediate shot behaviour. When On, C press enters the
## wind-up/release hesitation machine (_bc_carrier) before firing a shot.
## Index 0 home, 1 away.
const SHOT_HESITATION_LABELS := ["Off", "On"]
static var shot_hesitation := 0

## sanitize a stored setting: only 0 or 1 are accepted
static func shot_hesitation_for(v: int) -> int:
	return v if v in [0, 1] else 0

## toggle between Off and On
static func shot_hesitation_toggle() -> void:
	shot_hesitation = 1 - shot_hesitation

## Pass Hesitation: per-team (home/away) session-scoped choice. When Off, B
## press uses the legacy immediate pass behaviour. When On, B press enters the
## wind-up/release hesitation machine (_bc_carrier) before firing a pass.
## Index 0 home, 1 away.
const PASS_HESITATION_LABELS := ["Off", "On"]
static var pass_hesitation := 0

## sanitize a stored setting: only 0 or 1 are accepted
static func pass_hesitation_for(v: int) -> int:
	return v if v in [0, 1] else 0

## toggle between Off and On
static func pass_hesitation_toggle() -> void:
	pass_hesitation = 1 - pass_hesitation
## sanitize a stored camera value: unknown modes fall back to Fixed Width
## Close, so new installs and configs without the setting keep the current
## fixed-width behavior
static func camera_clamped(v: int) -> int:
	return CAM_CLOSE if v < CAM_FAR or v > CAM_ORIG else v

## cycle the camera forward/backward over the three modes in menu order
static func camera_cycle(dir: int) -> void:
	camera = camera_clamped(camera)
	camera = (camera + (1 if dir >= 0 else -1) + CAM_LABELS.size()) % CAM_LABELS.size()

## load the camera from user://settings.cfg ([view] camera); without a saved
## value (or a bad one) it stays Fixed Width Close. NHL_CAMERA=0/1/2
## overrides for screenshots and headless runs.
static func load_camera() -> void:
	camera = CAM_CLOSE
	var cfg := ConfigFile.new()
	if cfg.load(CAM_SETTINGS_PATH) == OK:
		camera = camera_clamped(int(cfg.get_value("view", "camera", CAM_CLOSE)))
	var env := OS.get_environment("NHL_CAMERA")
	if env != "" and env.is_valid_int():
		camera = camera_clamped(int(env))

## store the camera in user://settings.cfg, keeping the other keys
static func save_camera() -> void:
	var cfg := ConfigFile.new()
	cfg.load(CAM_SETTINGS_PATH)
	cfg.set_value("view", "camera", camera)
	SafeFile.write(CAM_SETTINGS_PATH, cfg.encode_to_text().to_utf8_buffer())

# ---------------------------------------------------------------------------------------------
# all of them at once
# ---------------------------------------------------------------------------------------------

## Every setting above (its variable). A match or a league borrows them: snapshot() before,
## restore() after, never a hand-made list of some of them. NetTests checks that none is missing.
const NAMES := ["line_auto", "goalie_envelope", "goalie_rebounds", "camera",
	"goalie_rebound_pct_blue", "goalie_rebound_pct_crease", "goalie_rebound_traffic_bonus_pct",
	"goalie_rebound_accuracy_bonus_pct", "goalie_rebound_velocity_bonus_pct",
	"goalie_skill_rebound_bonus_pct", "goalie_rebound_cornerward_pct", "goalie_rebound_rinkward_pct",
	"goalie_rebound_goalward_pct", "goalie_rebound_custom_pct_blue", "goalie_rebound_custom_pct_crease",
	"goalie_rebound_custom_traffic_bonus_pct", "goalie_rebound_custom_accuracy_bonus_pct",
	"goalie_rebound_custom_velocity_bonus_pct", "goalie_skill_rebound_custom_bonus_pct",
	"goalie_rebound_custom_cornerward_pct", "goalie_rebound_custom_rinkward_pct",
	"goalie_rebound_random_active", "shot_power", "speed", "pass_speed", "over_glass_shots",
	"shot_hesitation", "pass_hesitation"]

## {name: value} of all of them: plain values, fit for a saved game
static func snapshot() -> Dictionary:
	var script: Script = load("res://sim/MatchSettings.gd")
	var out := {}
	for n in NAMES:
		out[n] = script.get(n)
	return out

## a snapshot back; names it lacks (an older saved game) keep their value, unknown ones are ignored
static func restore(saved: Dictionary) -> void:
	var script: Script = load("res://sim/MatchSettings.gd")
	for n in saved:
		if n in NAMES and typeof(saved[n]) == typeof(script.get(n)):
			script.set(n, saved[n])

## the player's own choices that are kept from one start to the next, with what checks each
## (user://settings.cfg [match]; the camera and the rebound percentages have their own entries)
const CHOICES := ["goalie_envelope", "goalie_rebounds", "shot_power", "speed", "pass_speed",
	"over_glass_shots", "line_auto"]
const CHOICES_SECTION := "match"

## Only for the menus' own settings: never while a league's or an online room's are borrowed.
static func save_choices() -> void:
	var cfg := ConfigFile.new()
	cfg.load(CAM_SETTINGS_PATH)
	var now := snapshot()
	for n in CHOICES:
		cfg.set_value(CHOICES_SECTION, n, now[n])
	SafeFile.write(CAM_SETTINGS_PATH, cfg.encode_to_text().to_utf8_buffer())

## call it after goalie_rebound_load_cfg(): the Random modes roll new percentages over the Custom ones
static func load_choices() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(CAM_SETTINGS_PATH) != OK or not cfg.has_section(CHOICES_SECTION):
		return
	goalie_envelope = clampi(int(cfg.get_value(CHOICES_SECTION, "goalie_envelope", 0)), 0, 2)
	goalie_rebounds = goalie_rebounds_for(int(cfg.get_value(CHOICES_SECTION, "goalie_rebounds", 0)))
	shot_power = shot_power_for(int(cfg.get_value(CHOICES_SECTION, "shot_power", 0)))
	speed = speed_for(int(cfg.get_value(CHOICES_SECTION, "speed", 0)))
	pass_speed = pass_speed_for(int(cfg.get_value(CHOICES_SECTION, "pass_speed", 0)))
	over_glass_shots = over_glass_for(int(cfg.get_value(CHOICES_SECTION, "over_glass_shots", 0)))
	line_auto = bool(cfg.get_value(CHOICES_SECTION, "line_auto", false))
	if goalie_rebounds in [2, 3]:
		goalie_rebound_generate_random()
