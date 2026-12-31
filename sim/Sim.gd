class_name Sim
extends RefCounted
## The match simulation: 17 entities stepped at a fixed 60 Hz in the order of sim_tick /
## sim_update_players of the original. This file holds the state, the per step loop, the
## physics (integration, boards, nets, neighbours), the skating controls and the camera.
## The rules (stoppages, faceoffs, clock, goals) are in Rules.gd, the puck handling in PuckLogic.gd
## and the AI state handlers in AI.gd; all of them operate on a Sim instance.
##
## Fixed point conventions of the original are kept: positions 16.16, velocities 16 bit,
## pos += 16 * v per step, world x across the rink (boards at +-160), y along it (boards +-264,
## goal lines +-232, blue lines +-78), the home team starts shooting at the +y net.

const STEP_DT := 16                 # position += 16 * velocity per step (scratch_e03b2 >> 16)
const GRAVITY := 6 * 16
const RINK_HALF_W := 160            # boards: x = +-160 (0xa0)
const RINK_HALF_H := 264            # boards: y = +-264 (0x108)
const CORNER_RADIUS := 64
const GOAL_LINE_Y := 232            # 0xe8
const BLUE_LINE_Y := 78             # 0x4e
const NET_Y := 236                  # net entities sit at y = +-236
const MAX_SPEED := 16000

# option_flags of the original (settings menu): all rules on by default
var opt_penalties := true           # bit 0
var opt_offsides := true            # bit 1
var opt_line_changes := true        # bit 2: line changes and fatigue (Lines.gd)
## line-change Auto (option_flags bit 0x20, the unused fight bit): the AI
## coaches line changes like a CPU team. Only meaningful with bit 2 set;
## Off is bit 2 clear whatever this holds. Global like the other Match
## Settings (the existing architecture has no per-team line setting).
var opt_line_auto := false
## line-change mode: 0 Off, 1 On (human selection), 2 Auto (AI selection)
const LINE_OFF := 0
const LINE_ON := 1
const LINE_AUTO := 2
func line_mode() -> int:
	if not opt_line_changes:
		return LINE_OFF
	return LINE_AUTO if opt_line_auto else LINE_ON
var opt_two_line_pass := true       # bit 3
var opt_injuries := true            # bit 4 (option_flags starts as 0xff: every option on)
## the league Injury Proneness level (0..5, 3 = Normal = the shipped match
## probability). opt_injuries stays the enable gate (level != 0); friendly
## matches default to Normal.
var injury_proneness := 3
## the eight-mode Injuries setting in play (0 Off, 1 Very Low, 2 Original,
## 3/4/5/6 Varied Low/Normal/High/Extreme, 7 Varied Very Low). Default Original
## matches the shipped behavior and the goldens; injury_proneness keeps the
## faithful roll level.
var injury_mode := 2
## test/debug hook: make every otherwise-qualifying varied impact injure.
## Off in normal play and in every golden; tests set it explicitly. It never
## bypasses the injury_check/facing/penalty-shot gates.
var debug_force_injury := false
## test-only deterministic choice for the deferred-injury timing: -1 rolls the
## 90/10 split, 0 forces the early transition, 1 forces the get-up-then-fail.
var debug_injury_timing := -1
## test/debug-only: force the existing "out for the game" outcome so the
## announcement can be observed from a low-speed test event. Production leaves
## this false; it changes no probability table and is never persisted.
var debug_force_game_injury := false
## test-only deterministic event roll for the varied modes (-1 = draw from the
## simulation stream). Lets the probability boundaries be tested exactly.
var debug_injury_roll := -1
var opt_sound := true               # bit 7: the sound effects (a hotkey toggles them); no crowd clip without
var demo := false                   # dword_cc0ec: a demo game (no crowd clips at the stoppages)
## selected skater counts per team, goalie excluded (Exhibition Skaters menu,
## 0..5 each, default 5): the dressed total is skaters + goalie. Other modes
## keep the default, which dresses the classic 5 + goalie.
var team_skaters := [5, 5]

## dressed total for a team (goalie included): at most 6 fit the on-ice entity
## slots. The menu only offers 0..5; the mini below is structural safety, not a
## selectable value. All init and reset paths derive from here, never from a
## second hardcoded 6.
func dressed_total(t: int) -> int:
	return mini(team_skaters[t], 5) + 1

## how many players (goalie included) team t plays with while `boxed` of its players sit out
## penalties: each takes a man off as long as 3 skaters stay. A team chosen to play with 3 or
## fewer keeps them all, and its opponents get no extra man for it either.
func strength(t: int, boxed: int) -> int:
	var full := dressed_total(t)
	return maxi(mini(full, 4), full - boxed)

## a penalty of team t is over (its player no longer counted in the box): how many it plays with
## now. A full team gets a man back whoever else still sits, as in the original; one with fewer
## skaters never gets more than its other penalties leave it.
func strength_after_release(t: int) -> int:
	var now: int = teams[t].skaters_on_ice
	if dressed_total(t) == 6:
		return now + 1
	var boxed := 0
	for w in teams[t].entity_of:
		if w > 0 and (w & 0x1000) == 0:
			boxed += 1
	return maxi(now, strength(t, boxed))

var entities: Array[Entity] = []
var teams: Array[Team] = []
var team_info: Array = [null, null]  # Database.TeamInfo of the home and the away team (null: placeholders)
var team_ids := [0, 1]               # word_c90ca / away_team_id: the numbers of the two teams (the anthem's country)
var puck: Entity
var shadow: Entity
var referee: Entity
var puck_carrier: int = -1          # slot of the carrier, 16 = referee, -1 free
var user1_slot: int = -1
var user2_slot: int = -1
var user1_team: int = 1             # 0 none, 1 home, 2 away (user1_team / user2_team)
var user2_team: int = 0
var opt_manual_goalie := [false, false]   # manual goalie per team (NHL94 style): long-B takes
                                   # the goalie, C saves, A dives; off keeps the original
                                   # controls (tests). Index 0 home, 1 away.
## Goalie save envelope: anisotropic interception area around each goalie.
## goalie_envelope_lateral is the lateral half-width across the goal mouth (X
## axis); goalie_envelope_depth is the narrow depth half-tolerance (Y axis).
## Original is 0/0 (stock behaviour).
var goalie_envelope_lateral := 0
var goalie_envelope_depth := 0
var goalie_rebound_cache := GoalieRebound.Cache.new()
## the buttons and directions a user holds are kept per user (0 / 1, user_of), so two people on one
## team have a gesture each; how a team's goalie is played (goalie_mode, gm_*) is kept per team
const MANUAL_GOALIE_HOLD := 17     # B-held steps before the goalie is taken (NHL94: timer $11)
var b_hold := [0, 0]               # B-held count per user
var b_slot := [-1, -1]             # slot the current B hold started on per user
const DUMP_HOLD := 15             # A-held steps before a prompt release selects (NHL94: ~15 frames,
                                  # engine/inputx.py A_HOLD_LINE_FRAMES); releasing an armed hold
                                  # earlier cancels the prompt and dumps the puck (Pass_LaunchSaucerPass)
                                  # instead. A hold tainted by a stoppage/blocked/penalty state
                                  # mid-hold (a_hold = -1) always cancels without dumping.
var a_hold := [0, 0]               # A-held count per user, armed by a live carrier's A press
var a_slot := [-1, -1]             # slot the current A hold started on per user
const X_READY_STEPS := 120        # X one-timer-ready window: two seconds at 60 steps/s.
                                  # No hold needed: a single X edge arms it, contact or
                                  # expiry ends it (see x_ready / x_timer).
var x_ready := [-1, -1]            # slot of the skater holding an X one-timer-ready per user, -1 none
var x_timer := [0, 0]              # steps left in the ready window per user
const BC_NONE := 0                # no B/C release recorded yet
const BC_PASS := 1                # B (0x10): pass on the final release
const BC_SHOT := 2                # C (0x20): shot on the final release
const BC_PASS_FOREHAND := 0x389   # pass release art, forehand (same pair as do_pass)
const BC_PASS_BACKHAND := 0x3c1   # pass release art, backhand
const BC_SHOT_HOLD := 0x6         # slapshot stick-back apex: pause the held wind-up here
const BC_PASS_HOLD := 2           # pass middle frame: pause the held pass here
var opt_shot_hesitation := [false, false]   # shot hesitation (C press) per team
var opt_pass_hesitation := [false, false]   # pass hesitation (B press) per team
var opt_drop_pass := [false, false]         # drop pass (B release + up/down) per team
                                          # off keeps the legacy B release pass behavior
                                          # on lets B release with up/down leave the puck behind
                                          # Index 0 home, 1 away.
var bc_active := [false, false]   # B/C puck action pending per user (skater carriers only)
var bc_last := [BC_NONE, BC_NONE] # action of the most recent B/C release edge
var bc_cancel := [false, false]   # A latched as cancellation modifier while pending
var bc_slot := [-1, -1]           # carrier slot that armed it (control-change detection)
const CURSOR_NUMPOS := 0          # cursor label: jersey number + position, active player only ("91 C")
const CURSOR_NAME := 1            # cursor label: surname only, active player only ("Fedorov")
const CURSOR_NAME_ALL := 2        # cursor label: surname of every player on the team
const CURSOR_NUMPOS_ALL := 3      # cursor label: number + position of every player on the team
## display order of the cursor options (menus cycle and list them in this
## order): name (active), name (all), number&position (active),
## number&position (all). The stored values above keep the legacy numbers, so
## an old 0 still means number&position and an old 1 still means name.
const CURSOR_LABELS := ["name (active)", "name (all)", "number&position (active)", "number&position (all)"]
const CURSOR_ORDER := [CURSOR_NAME, CURSOR_NAME_ALL, CURSOR_NUMPOS, CURSOR_NUMPOS_ALL]
## display position of a stored cursor value (menus index CURSOR_LABELS by this)
static func cursor_display_pos(v: int) -> int:
	var at := CURSOR_ORDER.find(clampi(v, 0, CURSOR_LABELS.size() - 1))
	return at if at >= 0 else 0
## stored cursor value at a display position (menu selection writes this back)
static func cursor_value_at(pos: int) -> int:
	return CURSOR_ORDER[clampi(pos, 0, CURSOR_ORDER.size() - 1)]
## a stored value shows surnames (both name modes)
static func cursor_is_name(v: int) -> bool:
	return v == CURSOR_NAME or v == CURSOR_NAME_ALL
## a stored value labels every player of the team (both all modes)
static func cursor_is_all(v: int) -> bool:
	return v == CURSOR_NAME_ALL or v == CURSOR_NUMPOS_ALL
## label outcome for one skater: none, the number only, the number+position,
## or the surname. `active` marks the indicated players (controlled, carrier,
## replay follow); the (all) modes highlight every player of the team instead,
## show_names (Tab) numbers the rest. Pure model behind the on-ice renderer
## (Main._draw_numbers); the (active) outcomes match the legacy two modes.
const CURSOR_LABEL_NONE := 0
const CURSOR_LABEL_NUMBER := 1
const CURSOR_LABEL_NUMPOS := 2
const CURSOR_LABEL_NAME := 3
static func cursor_label_for(mode: int, active: bool, show_names: bool) -> int:
	var hl := active or cursor_is_all(mode)
	if not hl:
		return CURSOR_LABEL_NUMBER if show_names else CURSOR_LABEL_NONE
	return CURSOR_LABEL_NAME if cursor_is_name(mode) else CURSOR_LABEL_NUMPOS
var opt_cursor := [CURSOR_NAME, CURSOR_NAME]   # cursor label mode per team
                                  # (Exhibition Cursor menu, Game Settings Cursor
                                  # row; Name default, Number & Position opt-in).
                                  # Index 0 home, 1 away.
## per-team jersey type: 0 the team's home record, 1 its away record.  The
## gameplay side only picks the palette slot; this choice picks the complete
## palette record (jersey, remap, pants, socks, helmet, goalie equipment).
## Defaults preserve the historical home-home / away-away uniforms.
const JERSEY_HOME := 0
const JERSEY_AWAY := 1
const JERSEY_LABELS := ["Home", "Away"]
var opt_jersey := [JERSEY_HOME, JERSEY_AWAY]

## per-team option gates (index 0 home, 1 away): the new menu configures each team
## independently, the environment enables both or neither (legacy behavior)
func manual_goalie_on(team: int) -> bool:
	# a skater control lock forces automatic goalie play: the stored Manual
	# choice is kept so Free mode restores it, but it is never effectively
	# active locked. The Goalie lock is the exception: it takes the goalie
	# (like the long-B takeover) and always keeps its manual controls.
	var t := clampi(team, 0, 1)
	if opt_pos_lock[t] == LOCK_GOALIE and is_user_team(t):
		return true
	return opt_manual_goalie[t] and opt_pos_lock[t] == LOCK_FREE

func bc_release_on(team: int) -> bool:
	return opt_shot_hesitation[clampi(team, 0, 1)] or opt_pass_hesitation[clampi(team, 0, 1)]

func cursor_mode(team: int) -> int:
	return opt_cursor[clampi(team, 0, 1)]

func jersey_mode(team: int) -> int:
	return opt_jersey[clampi(team, 0, 1)]

## control lock (Exhibition Position Lock / Player rows, in-game Game
## Settings): Free keeps every existing switch; a position resolves the live
## formation slot (line_slot, never the roster letter); Player resolves one
## roster identity on the ice, the bench or the box. Index 0 home, 1 away.
const LOCK_FREE := 0
const LOCK_C := 1
const LOCK_LW := 2
const LOCK_RW := 3
const LOCK_LD := 4
const LOCK_RD := 5
const LOCK_PLAYER := 6
const LOCK_GOALIE := 7
const LOCK_LABELS := ["Free", "C", "LW", "RW", "LD", "RD", "Player", "G"]
## line_slot per position lock 1..5 (C 4, LW 3, RW 5, LD 1, RD 2): the actual
## dressed slot, so a power play with two roster Centers still locks the C
## slot, and a short-handed formation without the slot stays unresolved.
const LOCK_SLOTS := [4, 3, 5, 1, 2]
var opt_pos_lock := [LOCK_FREE, LOCK_FREE]
var opt_lock_player := [0, 0]         # roster index per team for LOCK_PLAYER

func pos_lock(team: int) -> int:
	return opt_pos_lock[clampi(team, 0, 1)]

func lock_player_roster(team: int) -> int:
	return opt_lock_player[clampi(team, 0, 1)]

## the lock constrains a human side: CPU sides and Free keep legacy behavior
func lock_active(team: int) -> bool:
	if team < 0 or team > 1:
		return false
	return opt_pos_lock[team] != LOCK_FREE and is_user_team(team)

## on-ice entity slot for the team's lock, -1 while unresolved (the player is
## benched, boxed or scratched, or the active formation has no such slot).
## Never an arbitrary teammate: callers keep or clear control instead.
func lock_resolve(t: int) -> int:
	t = clampi(t, 0, 1)
	var mode: int = opt_pos_lock[t]
	if mode == LOCK_FREE or not is_user_team(t):
		return -1
	var first := teams[t].first_slot
	if mode == LOCK_PLAYER:
		var r: int = opt_lock_player[t]
		if r < 0 or r >= 28 or teams[t].entity_of[r] != -1:
			return -1
		for i in 6:
			var e := entities[first + i]
			if Entity.to_s8(e.roster_idx) == r and e.line_slot > 0:
				return e.slot
		return -1
	# Goalie lock: the on-ice goalie of the side (never a skater). The scanned
	# slot is the source of truth; -1 while the goalie is pulled/off the ice.
	if mode == LOCK_GOALIE:
		var gs: int = teams[t].goalie_slot
		if gs < 0 or gs >= 12:
			return -1
		var g := entities[gs]
		if g.line_slot != 0:
			return -1
		return gs

	var want: int = LOCK_SLOTS[mode - 1]
	for i in 6:
		var e := entities[first + i]
		if e.line_slot != want:
			continue
		var r: int = Entity.to_s8(e.roster_idx)
		if r >= 0 and r < 28 and teams[t].entity_of[r] == -1:
			return e.slot
	return -1

## move side u's control (0 user1, 1 user2) onto its lock resolution, clearing
## to -1 while unresolved. No-op for Free and non-human sides.
func lock_reconcile_user(u: int) -> void:
	var team_no := user1_team if u == 0 else user2_team
	if team_no < 1 or team_no > 2:
		return
	var t := team_no - 1
	if opt_pos_lock[t] == LOCK_FREE or not is_user_team(t):
		return
	var L := lock_resolve(t)
	if u == 0:
		if user1_slot != L:
			user1_slot = find_switch_target(L, user1_slot)
	elif user2_slot != L:
		user2_slot = find_switch_target(L, user2_slot)

## reconcile every human side of team t (line changes, box exits, settings)
func lock_reconcile_team(t: int) -> void:
	if user1_team - 1 == t:
		lock_reconcile_user(0)
	if user2_team - 1 == t:
		lock_reconcile_user(1)

func bc_release_any() -> bool:
	return opt_shot_hesitation[0] or opt_pass_hesitation[0] or opt_shot_hesitation[1] or opt_pass_hesitation[1]
var skate_hold := [0, 0]           # manual-goalie direction hold length per user (accel ramp)
var skate_slot := [-1, -1]         # slot the current direction hold started on per user
var skate_dir := [8, 8]            # direction held per user (8 none; any change restarts the ramp)
var goalie_burst := [0, 0]         # fresh-input burst steps left per user (manual goalie only)
const GOALIE_ASSISTED := 0        # assisted crease/path mode (default on takeover)
const GOALIE_MANUAL := 1          # fully manual movement (deliberate override)
const ASSISTED_HALF := 0x18       # assisted segment half-width around the arc anchor
const ASSIST_DEAD := 4            # arrival/endpoint/depth deadband (rink units)
const ASSIST_HOLD := 50           # override hold threshold: ~0.5 s at 100 sim steps/s
const ASSIST_RETURN_DEAD := 6     # return-glide arrival distance (rink units)
const GOALIE_HOME_HALF_X := 0x40  # no-input stationary box around the own goal (fixed rink
const GOALIE_HOME_OUT := 0x68     # geometry, mirrored per net): this far in front of the
const GOALIE_HOME_BEHIND := 0x18  # goal line (0xe8), this wide, this far behind it
## fresh-input burst: a short acceleration kick from rest (about 30 cm: the rink is
## 320 units / 85 ft across, so one unit is about 8 cm). It applies only on a new
## direction while the goalie is nearly stopped, then the normal tap ramp resumes.
const GOALIE_BURST_STEPS := 6      # steps of the fresh-input kick
const GOALIE_BURST_MULT := 3       # acceleration multiplier during the kick
const GOALIE_BURST_SPEED := 0x800  # only start a kick at/below this speed (|vx| + |vy|)
## behind-net access: behind the goal line the post clamp is released and movement is
## immediate (no ASSIST_HOLD breakout). Near a post the same access starts just before
## the line so rounding the net does not wait for the ordinary breakout timer.
const BEHIND_NET_MARGIN := 0x18    # approach band in front of the goal line (rink units)
const BEHIND_NET_CLEAR_X := 0x24   # 36: goalie center clear of the net body on a return
var goalie_mode := [GOALIE_ASSISTED, GOALIE_ASSISTED]   # control mode per team
var gm_up := [0, 0]               # override hold timers per team: UP / DOWN /
var gm_down := [0, 0]             # LEFT-at-endpoint / RIGHT-at-endpoint (any
var gm_end_l := [0, 0]            # other direction, release included, resets them)
var gm_end_r := [0, 0]
var gm_ret := [0, 0]              # set while gliding back from off the path

# game_flags
var play_stopped := false           # bit 0: whistle, players go to the faceoff
var ends_switched := false          # bit 1: teams switched ends (2nd period)
var stoppage_countdown := false     # bit 2: stoppage_timer running
var delayed_call := false           # bit 3: a penalty is pending on the carrier's team
var no_stats := false               # bit 4
var game_over := false              # game_flags 0x40: the final whistle went
# ceremonies (Ceremonies.gd)
var intro := false                   # the anthem or lineup before the game (match_sequence) is running
var lineup_intro := false            # the animated starting-lineup ceremony is running instead
var intro_stage := 0                 # completed starting-lineup stages
var intro_phase := 0                 # 0 to the middle, 1 pause, 2 to the spot, 3 finish
var intro_wait := 0
var intro_slot := -1                 # entity being introduced
var intro_line := [0, 0]             # forward line chosen per team
var intro_locked := [false, false]
var intro_pick_open := [false, false]
var intro_a_ready := [false, false]  # A was released once since the prompt opened
var anthem_line_pick := false        # the national anthem's pre-game line prompt is active
var intro_goalies := [-1, -1]        # starting goalie roster per team
var intro_lineups: Array = [[], []]  # line slot -> roster after the window closes
var stars_running := false           # the three stars after the game (three_stars_sequence)
var match_over := false              # word game_over: the game is decided (set_game_over; 0 while the stars run, 1 once presented)
var finished := false                # end_match_from_loop: the three stars are over, the match is finished
var saved_period_num := 1            # three_stars_sequence keeps the period count while it runs
var intermission_pending := false    # end_of_period: a period ended, the front end shows the intermission
var hold_intermission := false       # the front end shows the intermissions: period_cleanup waits for them
var intermission_held := false       # period_cleanup stopped after leave_match_video (end_intermission goes on)
var sequence_steps: int = 0          # sequence_steps: steps left of the anthem / three stars
var skip_postgame := false           # Esc/X during the three stars: end them and skip the summaries to the menu
var cup_final := false               # game_over_check: this game decides the Stanley Cup (the harness's stub result)
var cup_series := PackedByteArray()  # dword_dc338 (alloc_cup_banner): the 7 games of the play-off final, empty otherwise
var series_mode := false             # dword_c53fb == 1: a play-off series alone, its length from option_flags bits 12..14
var milestone_gate := PackedByteArray([0, 0, 0, 0])   # word_e024c / word_e024e: both bytes of a team set, goal_milestone_check passes (only reset_game_state and the saved games write them)
var league_game := false             # dword_c53fb != 0: a game of a league or a play-off series (the panel counts the scorer's goals of the season)
var series_announce := false         # byte_ccca0: the cup was won, the pause menu says the series result
var intermission_camera := false     # game_flags 0x80 (the cup presentation)
var stars: Array = []                # e9af8: up to 3 x [team, roster], the 1st star first
var game_winner := Vector2i(-1, -1)  # e9af0 / e9af4: [team, roster] of the overtime winner
# the scoreboard panel of the stoppages (InfoPanel.gd): panel_state and the clip of panel_clip
var panel: int = -1                  # -1 closed, 0..0xf opening, 0x10 plays the clip, ..0xff open, 0x100 held, 600..0x268 closing
var clip: int = -1                   # the clip on the scoreboard (Tables.announcer_ppv_names), -1 none
var clip_frame: int = -1             # clip_frame: frame of the clip shown
var clip_pos: int = 0                # clip_script_pos high word: position in the clip script
var clip_time: int = 0               # clip_script_pos low word: steps left on this frame
var panel_text: Array = ["", "", "", "", ""]   # panel_title (byte_e02c8), byte_e0250, byte_e028c, byte_e0308, byte_e0344
var event_rec := PackedByteArray([0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0])   # dword_e9ac8: the record of the last event (goal 1, penalty 2, injury 3; the bytes a kind does not write stay)
var events: Array = [PackedByteArray(), PackedByteArray(), PackedByteArray(), PackedByteArray(),
	PackedByteArray(), PackedByteArray(), PackedByteArray(), PackedByteArray()]   # unk_e9b4c: the events of the stoppage
var event_count := 0                 # dword_cd34c
# the game summary (GSUMMARY.DB, gsummary_append_record): the header (unk_c5423: month, day, home,
# away, the number of records), the records of 11 bytes (1 goal, 2 penalty, 3 injury, 4 the goals
# and shots of a period) and the trailer of the running period (unk_c542e) that always ends the file
var gs_header := PackedByteArray([0, 0, 0, 0, 0, 1, 0, 0, 0, 0, 0])
var gs_records: Array = []
var gs_trailer := PackedByteArray([4, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0])
var ref_infraction_slot: int = -1    # ref_infraction high word: the entity the call is about
var infraction_type_served: int = 0  # the infraction of the penalty being served (record_penalty)
var goal_flags: int = 1             # goal_flags of the last goal: 1 even, 2 short handed, 4 power play, 8 empty net
var music_queue: Array = []          # play_speech ids: the organ songs and jingles (KMS) of the music driver
var announcer_queue: Array = []      # sentences of the announcer (Speech.gd): clip names of XBRUCE2.VIV
var goal_call: Array = []            # goal_call: [team, scorer, assist 1, assist 2] until the goal is announced
var last_penalty_team := -1          # announce_time (dword_e9aac) >> 16: the team of the last penalty called
var sound_enabled := true            # sound_enabled
var sound_device: int = 8            # sound_card: a digital device (bits 0x2a) plays the fan clip
var half_announce := false           # misc_flags 0x80: the halfway line is still to come (periods 1 and 2)
var announce_time: int = -1          # announce_time (dword_e9aac): clock time of the late game line in the 3rd period
var scorer_jumps: int = 0            # scorer_jumps: the goal scorer's jumps in ai_celebrate_goal
# stop_flags
var faceoff_pending := false        # bit 0: faceoff set up, waiting for the drop
var whistle_ready := false          # bit 2
var shot_in_flight := false         # bit 4: a shot was taken (goalie_save / score bookkeeping)
var shot_origin_x := 0              # puck x at the original shot release (Tweaked rebound distance)
var shot_origin_y := 0              # puck y at the original shot release
var shot_traffic_count := 0         # skaters near the shot lane at release (Tweaked rebound traffic bonus)
var puck_is_pass_shot := false      # a hard, goal-directed B pass eligible for dangerous rebounds
var shot_accuracy_captured := 0     # shooter's accuracy (0-15) captured at shot/pass-shot release
var shot_velocity_captured := 0     # release planar speed captured at shot/pass-shot release
var power_play := false             # bit 5: the teams have different numbers of skaters (update_power_play)
var power_play_team := 0            # bit 6: the team with more skaters (1 = away)
var offside_warning := false        # bit 7: a team mate is in the attacking zone before the puck (Lines.offside_warning_check)
var misc_first_touch := false       # misc_flags bit 4: first touch after the faceoff

var controls_blocked := false       # dword_ccc9c
var period: int = 0                 # period_idx (0 based)
var period_length: int = 300        # seconds on the clock at the start of a period (dword_e9ab6)
var period_lengths := PackedInt32Array([300, 600, 1200, 1200])   # word_cbc4a: by option_flags bits 10-11 (MatchSetup.period_length)
var period_length_next := -1          # the length the next period starts with (request_period_length), -1 as before
var period_num: int = 1              # _period_num: the period count (1 based, overtimes go on), -1 during the anthem
var clock_seconds: int = 300
var clock_sub: int = 0              # 24 sub ticks per second, decremented every step
var period_over: int = 0            # word period_over: 1 the period is over (end_period_flag), -1 after the intermission
var deferred := false               # dword_c5840: a deferred call is queued (the rest of the frame's steps wait)
var infraction_events := 0          # dword_cc0ac: the goalies (bit 0/1, away << 3) a frozen puck queued an event for
var stoppage_timer: int = -1
var whistle_timer: int = 0
var announce_timer: int = -1        # word_cc0b0
var box_count := [0, 0]            # penalized_count / byte_e9abb: players sitting in each penalty box
var last_sfx := -1                 # crowd_noise low word: the last play_sfx id (recorded by the replay)
var one_minute_said := false       # dword_ccc98: say_one_minute_left said the last minute line (league_highlight_game clears it); in a game without statistics the horn sounds over the announcer only then
# the scoreboard below the ice (Scoreboard): its clock (hud_clock_min/sec/tenths: minutes, seconds,
# hundredths), the hundredths played and not yet counted (dword_d8c78, 100 a step), those of the
# frame (dword_dc28c) and those draw_clock counted down (dword_c583c); per team the penalty list
# (word_c571c / word_c575c: 8 x number, minutes, seconds, hundredths), the "lines" flag
# (dword_c5844 / dword_c5848) and whether the panel shows the penalty clocks (draw_clock)
var hud_clock := PackedInt32Array([5, 0, 0])
var hud_acc := 0
var hud_hundredths := 0
var hud_frame := 0
var penalty_lists: Array = [[], []]
var hud_lines_only := [false, false]
var hud_penalties := [false, false]
var replay := Replay.new()
var crowd: Array = []              # crowd_figures: Crowd.Record x 20 (the figures around the ice and the benches)
var crowd_busy := PackedByteArray() # crowd_spots_busy: spots in use
var injury_stoppage := false       # injury_stoppage: a player was hurt; the faceoff follows without the referee's walk
var fade_in := 0                   # cut_to_scene: the view cuts (fades in) to the next scene (2: the intro of a highlight)
var penalty_box_mode := false      # penalty_box_mode (0xcbc44): a penalty is being handed out (no new calls)
var speech_busy := false           # speech_busy(): the announcer is talking (set by the audio layer)
var ref_phase: int = -1             # dword_c90d4: 0 = referee called, 1 = collecting, -1 = ready
var ref_infraction: int = 0         # dword_c90d6
var faceoff_x: int = 0              # dword_c90b2
var faceoff_y: int = 0
var faceoff_ready: Array = [0, 0]   # word_e038e / word_e0394: readiness of the two centres
var faceoff_side: Array = [0x8800, 0xa000]   # dword_e0392 / word_e0396
var faceoff_dir: Array = [-1, -1]   # word_c90b6 / word_c90b8: direction held by the users at the drop
var skip_wait := false              # dword_cc0f0: a user pressed a button during the pre faceoff wait
var infq := PackedByteArray()       # infraction_queue: 32 x [event, slot | 0x80 once its stoppage started] (Rules.inf_*)
var tick24: int = 0                 # byte_cc0d9: the steps to the next 24 step tick of sim_game_state
var tick_toggle: int = 0            # word_cc0d8: flips every 24 steps (the energy bar blinks)
var second_timer: int = 0           # dword_c90d0: the steps to the next second of play (update_line_timers)
var second_tick := false            # misc_flags 0x40: a second of play passed this step
var lc_bar := PackedInt32Array([0, 0])   # word_cbc52: the energy bar of a team changing on the fly blinks
var action_replay := false          # action_flags 0x80: no rule events (the replay)
var excitement_peak: int = 0        # word_e9aa4
var excitement_sum: int = 0         # dword_e009c
var excitement_samples: int = 0     # word_e9aa6
var last_touch_slot: int = -1       # dword_e9ac2
var last_touch_x: int = 0           # word_e9ac6
var last_touch_y: int = 0           # word_e9ac4
var last_passer: int = -1           # dword_c90a2
var last_shooter: int = -1          # word_c90a0
var pass_target: int = -1           # shot_power high word
var shot_power: int = 0             # shot_power low word
var pending_dir: int = 8            # pending_dir
var controller_type := PackedByteArray([8, 8])   # per user: 1 mouse, 2 / 4 joystick, 8 keyboard
# the line change prompt per team (start_line_change_ui, line_change_bench_step): shown (it
# blinks), the blink countdown, the place of the line offered (0..3), that line, the countdown to
# the next offer; team.line_change_ui is line_change_prompt
var lc_show := PackedInt32Array([0, 0])     # word_cbc56
var lc_blink := PackedInt32Array([0, 0])    # word_cbc5a
var lc_place := PackedInt32Array([0, 0])    # word_cbc5e
var lc_line := PackedInt32Array([0, 0])     # word_cbc62
var lc_timer := PackedInt32Array([0, 0])    # word_cbc66
# the scratch words of the original that some routines read as an earlier one left them:
# sim_update_players leaves the entity's vy (or its height step) in e03bc and its friction shift in
# e03ac before the AI handler runs, read_control_p1/p2 the control byte, the pressed and the
# changed buttons; ai_shoot aims with e03bc, ai_nearest_to_puck takes e03ac for a distance
var scratch_a: int = 0              # word e03bc
var scratch_b: int = 0              # word e03c0
var scratch_ac: int = 0xffffffff    # dword e03ac
var action_pass := false            # action_flags bit 2
var action_shot := false            # action_flags bit 3
var drop_arm_vy := 0                # carrier vy when the legacy pass armed (B press
                                    # with the puck): the gesture's travel direction.
                                    # Read only while action_pass holds (every arm
                                    # writes it fresh), so it can never go stale.
var drop_arm_yi := 0                # carrier yi at the same arm moment, for the
                                    # stopped-after-travel case below (travel
                                    # evidence when both velocities read zero).
var drop_exclude := -1              # slot the passer keeps off his own drop's
                                    # flight (see PuckLogic.drop_pass): -1 none.
var action_hold_camera := false     # action_flags bit 6
var one_timer := false              # dword_cc0f4
var breakaway := false              # dword_cc0f8
var defenders_ahead := 0            # dword_cc124
# ai_breakaway's lane (breakaway_pick_lane, breakaway_next_waypoint): the lane x and the y to skate
# to, the y from which the next waypoint is taken (-1: the last, shoot), the next waypoint, the
# side of the lane, the heading when the last waypoint was reached
var breakaway_lane_x := 0           # cc130
var breakaway_target_y := 0         # cc134
var breakaway_trigger_y := 0        # cc138
var breakaway_waypoint := 0         # cc13c
var breakaway_lane_side := 0        # cc140
var breakaway_heading := 0          # cc144
var icing_flags: int = 0            # dword_e9abe byte 2: 1 icing called, 2 direction, 4 candidate
var icing_shooter: int = -1
var goalie_pass_mode: int = 0         # goalie_pass_mode (word_c90aa): opponents near the carrier (carrier_scan_opponents)
var buttons_prev := [0, 0]           # the buttons (0xF0: pass/shot/dump/X) of each user at the last read (read_control_p1 / p2)
var last_controls := [8, 8]          # the control bytes of the last step (the steps of sim_tick outside the main loop)
var lineup_forwards := 0             # word_e9f12: the forwards of the lineup (count_dressed_players, lineup_pick_best)
var lineup_defence := 0              # word_e9f14: the defencemen of the lineup
var lineup_dressed := 0              # word_e9f16: both
var lineup_in_table := PackedInt32Array()   # unk_e9c24: 25 flags, the skaters in the line table (count_dressed_players)
var buttons_changed := 0             # scratch_e03ac: the buttons that went down or up since
var save_clip_shown := false       # dword_e9a9e low word: the SAVED clip was shown this period (no more save credits)
var stubs: Dictionary = {}          # golden tests: the routines replaced by a record of their calls (stubbed)
var stub_calls: Array = []
var goal_prediction: Array = [[0, -1], [0, -1]]   # unk_df812: [x, steps] per goal line (+y, -y)
var camera_x: int = 0
var camera_y: int = 0
var camera_target_x: int = 0
var camera_target_y: int = 0
var camera_offset_y: int = 0
var crowd_noise: int = 300
var excitement: int = 0
var step_count: int = 0
var sfx_queue: PackedInt32Array = PackedInt32Array()
var music_cues: Array = []         # play_sfx 0xaa on sound device 4 (kms_play)
var seed: int = 0xabcd4321           # random_seed: state of randomrange (demo_game reseeds it from rand(), init_match adds the team numbers)
var puck_in_net := false            # byte_c90ba
var bounced := false                # bounced_this_step: a net frame was hit (bounce_off_boards)
var scored_net := -1                # the net of the last score_goal call
var draw_list := PackedInt32Array()  # draw_order_slots: the 17 entities sorted by y (draw_order_list)
var draw_pos := PackedInt32Array()   # draw_order_pos: each entity's place in draw_list
var draw_keys := PackedInt32Array()  # draw_order_keys: the y each entity was last sorted by
# line changes (Lines.gd)
var req_roster: PackedInt32Array = PackedInt32Array([-1, -1, -1, -1, -1, -1])   # lineup_req_roster: lineup being assigned
var req_slot: PackedInt32Array = PackedInt32Array([0, 0, 0, 0, 0, 0])          # lineup_req_slot: its line slots
var line_hotkey_req: PackedInt32Array = PackedInt32Array([0, 0])   # word_e0304: an F1-F4 / F5-F8 request per team
var line_hotkey: PackedInt32Array = PackedInt32Array([0, 0])       # word_e0380: the line it asks for
# message box (word_cbec8 / panel_clip): index into Tables.message_strings, -1 none; the timer
# counts frames down to 0 and clears the message, 0 = stays until cleared
var message: int = -1
var message_timer: int = 0
## the puck's words +0x28 (frozen puck countdown) and +0x26 (the goal line prediction every 5 steps
## in play; before a faceoff the steps to the drop, the original's faceoff_timer 0xdff42)
var puck_stuck_timer: int:
	get: return Entity.to_s16((puck.want_dir & 0xff) | ((puck.dir_timer & 0xff) << 8))
	set(v):
		puck.want_dir = v & 0xff
		puck.dir_timer = Entity.to_s8(v >> 8)
var puck_goal_timer: int:
	get: return puck.timer_a
	set(v): puck.timer_a = Entity.to_s16(v)
var faceoff_timer: int:
	get: return puck.timer_a
	set(v): puck.timer_a = Entity.to_s16(v)
var faceoff_digit: int = 0          # word_e0398 faceoff_countdown_digit: 7, then 8, 9 in the last steps
var penalty_shot := false           # dword_cc128 penalty_shot_active: the shot is under way
var penalty_shot_phase := 0          # dword_cc118: 1 from the call until the shot ends
var penalty_shot_setup := false      # dword_cc11c: from the start of the shot until the next faceoff
var penalty_shot_slot := -1          # dword_cc0fc: the fouled player, who takes the shot
var penalty_shot_team := 0           # dword_cc104: 0 home, 1 away
var penalty_shot_user := -1          # dword_cc108: 1 when user 1 controlled the shooter, else -1
var penalty_shot_roster := -1        # dword_cc100
var penalty_shot_spot := Vector2i()  # dword_cc110 / penalty_shot_spot_y: faceoff spot after the shot
var penalty_shot_clock := 0          # dword_cc120: steps left for the shot (1000)
var penalty_shot_away := 0           # penalty_shot_timer (cc12c): steps the loose puck moved away from the net
var penalty_shot_goalie_user := [-1, -1]  # user (0/1) auto-assigned to the defending goalie: team_no (1/2)
var penalty_shot_prev_slot := [-1, -1]    # the user's normal slot before that assignment
var settings2: int = 0x7b           # byte_c5400 (option_flags + 1): bit 1 set = regular season game (normal penalty rate in penalty_odds, a tie after one overtime); clear = playoffs
var crowd_toggle := false            # crowd_hit_toggle: alternates the two crowd hit sounds
var injury_report: Array = []        # [team, roster, out for the game] of the last injury (announce_injury)
var ref_hits := 0                    # word_cbec2: body checks of a user on the referee (3 = game misconduct)
var last_impact := 0                 # word_e9b28: strength of the last collision between opponents

func _init() -> void:
	infq.resize(64)
	for t in 2:
		penalty_lists[t].resize(Scoreboard.ENTRIES * 4)
	Scoreboard.reset_lists(self)
	seed = 0xabcd4321
	teams.append(Team.new(0))
	teams.append(Team.new(1))
	for i in 17:
		var e := Entity.new()
		var init: Array = Tables.entity_init[i]
		e.slot = i
		e.set_pos(init[0], init[1])
		e.frame = init[3]
		e.side = init[4]
		e.half_w = init[5]
		e.half_h = init[6]
		e.state_stack[0] = init[7]
		e.flags = init[8]
		e.team = 0 if (i < 6 or i >= 12) else 1   # +0x6c / +0x70: the nets, the puck, its shadow and the referee point at the home team first
		if i < 12:
			e.line_slot = -1
			e.roster_idx = -1
		entities.append(e)
	puck = entities[Entity.Slot.PUCK]
	shadow = entities[Entity.Slot.SHADOW]
	referee = entities[Entity.Slot.REFEREE]
	puck.line_slot = 0
	shadow.line_slot = 0
	puck_stuck_timer = 0x78
	# entities_init: the draw order starts as the slots, then sorted
	draw_list.resize(17)
	draw_pos.resize(17)
	draw_keys.resize(17)
	for i in 17:
		draw_list[i] = i
		draw_pos[i] = i
	sort_draw_order()
	# the nets are bodies with a velocity too (a skater may knock one off its pegs, net_push_off)
	entities[Entity.Slot.NET_TOP].line_slot = 0
	entities[Entity.Slot.NET_BOTTOM].line_slot = 0
	teams[0].attacks_up = true
	teams[1].attacks_up = false
	teams[0].goalie_slot = 0
	teams[1].goalie_slot = 6
	new_game()

## fresh-match reset for the manual-goalie takeover/assisted state. The B hold
## and direction-hold trackers belong to the previous match (or the penalty-shot
## assignment) and must not make a fresh match depend on toggling the setting.
func reset_manual_goalie_state() -> void:
	release_held()
	goalie_mode = [GOALIE_ASSISTED, GOALIE_ASSISTED]
	gm_up = [0, 0]
	gm_down = [0, 0]
	gm_end_l = [0, 0]
	gm_end_r = [0, 0]
	gm_ret = [0, 0]

## every button and direction the users hold is let go: no gesture is under way
func release_held() -> void:
	a_hold = [0, 0]
	a_slot = [-1, -1]
	b_hold = [0, 0]
	b_slot = [-1, -1]
	bc_active = [false, false]
	bc_last = [BC_NONE, BC_NONE]
	bc_cancel = [false, false]
	bc_slot = [-1, -1]
	skate_hold = [0, 0]
	skate_slot = [-1, -1]
	skate_dir = [8, 8]
	goalie_burst = [0, 0]

## begin_game_session (0x1befd) and play_match_from_start (0x13e8f) up to the anthem: the player
## statistics and the summary of a new game, the candidate lists (build_lines) and the line tables
## checked for missing players (count_dressed_players); the match
## globals reset (reset_game_state: the first period set up). With the anthem init_match follows
## (Ceremonies.begin_anthem), the match starts when it is over (MatchSetup.start_match); without it
## the match starts at once
func new_game(anthem: bool = false) -> void:
	reset_manual_goalie_state()
	Scoreboard.reset_lists(self)
	period_num = -1
	for t in 2:
		var team := teams[t]
		team.info = team_info[t]
		team.reset_stats()
		team.goalie_menu = PackedByteArray([1, 2, 2])
	goalie_rebound_cache.build(teams)
	summary_init(0, 0)
	Lines.build_lines(self)
	Lines.count_dressed_players(self, 0)
	Lines.count_dressed_players(self, 1)
	# the pre-game lineup is the appearance universe: count_dressed_players
	# has already replaced unavailable skaters, while in-game injuries will
	# later rewrite the live table, so snapshot it now for fixture GP
	for t in 2:
		teams[t].game_dressed = Lines.dressed_skaters(teams[t])
	period = -1
	crowd_noise = 0
	skip_wait = false
	MatchSetup.reset_game_state(self)
	Scoreboard.start(self, true)
	crowd_noise = 0
	if not anthem:
		MatchSetup.start_match(self)

func rebuild_goalie_rebound_cache() -> void:
	goalie_rebound_cache.build(teams)

func goalie_rebound_quality(e: Entity) -> float:
	if e == null:
		return 0.0
	return goalie_rebound_cache.quality_for_slot(clampi(e.team, 0, 1), Entity.to_s8(e.roster_idx))

func goalie_rebound_quality_for_slot(t: int, roster_idx: int) -> float:
	return goalie_rebound_cache.quality_for_slot(clampi(t, 0, 1), roster_idx)

## the length of the periods for the period setting of option_flags (word_cbc4a; demo_game makes
## its periods a minute long this way)
func set_period_length(seconds: int) -> void:
	period_lengths[(settings2 >> 2) & 3] = seconds

## the pause menu's period length (index: MatchSettings.period_index numbering): the period being
## played keeps its length, the next one starts with this. Only for a match on this machine: an
## online match changes nothing but by its players' rows.
func request_period_length(index: int) -> void:
	period_length_next = clampi(index, 0, MatchSettings.PERIOD_SECONDS.size() - 1)

## at the start of a period (MatchSetup.period_clock_init): the length asked for, as if the match
## had been set up with it (so a regular season overtime keeps its own length)
func take_period_length() -> void:
	if period_length_next < 0:
		return
	settings2 = (settings2 & ~0x0c) | ((MatchSettings.period_flags(period_length_next) >> 8) & 0x0c)
	period_lengths = PackedInt32Array([300, 600, 1200, 1200])
	set_period_length(MatchSettings.PERIOD_SECONDS[period_length_next])
	period_length_next = -1

## sim_tick (0x5c1c4) outside the main loop (period_init, init_match, three_stars_sequence): a
## step of the simulation with the controls as they were last read
func sim_tick() -> void:
	Rules.sim_game_state(self)
	sim_update_players(last_controls[0], last_controls[1])
	update_camera()
	replay.record(self)

## gsummary_init (0x1aed0..): a new summary for the date of the game
func summary_init(month: int, day: int) -> void:
	gs_header = PackedByteArray([0, month, day, team_info[0].index if team_info[0] != null else 0,
		team_info[1].index if team_info[1] != null else 1, 1, 0, 0, 0, 0, 0])
	gs_records.clear()
	gs_trailer = PackedByteArray([4, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0])

## gsummary_flush (0x61b85, at the faceoff): the events of the stoppage go into the summary (the
## port appends them as they happen; a hook) and the list of the events starts again
func summary_flush() -> void:
	if stubbed("gsummary_flush", []):
		return
	for i in event_count:
		summary_append(events[i].duplicate())
	event_count = 0

## center_mouse (0x50ade, at the faceoff): the mouse pointer back to the centre (a hook)
func center_mouse() -> void:
	stubbed("center_mouse", [])

## gsummary_append_record: an event of the game (the trailer stays the last record)
func summary_append(rec: PackedByteArray) -> void:
	rec.resize(11)
	gs_records.append(rec)

## gsummary_write_final after the intermission: the trailer of the period stays, a new one starts
func summary_close_period() -> void:
	gs_records.append(gs_trailer)
	gs_trailer = PackedByteArray([4, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0])

## GSUMMARY.DB as the original writes it: the header, the records, the trailer
func summary_bytes() -> PackedByteArray:
	var n := gs_records.size() + 1
	gs_header[5] = n & 0xff
	gs_header[6] = n >> 8
	var out := gs_header.duplicate()
	for r: PackedByteArray in gs_records:
		out.append_array(r)
	out.append_array(gs_trailer)
	return out

## the records of a summary (GSUMMARY.DB) after its header, the trailer included
static func summary_records(data: PackedByteArray) -> Array:
	var out: Array = []
	var n := data.decode_u16(5) if data.size() >= 11 else 0
	var at := 11
	for i in n:
		if at + 11 > data.size():
			break
		out.append(data.slice(at, at + 11))
		at += 11
	return out

## the users take their skaters for a faceoff (switch_to_nearest from ai_puck_faceoff2): the
## skater nearest to the puck, which is the centre; a second user on the same team takes the
## nearest of the others. Locked sides take their lock resolution instead (unresolved
## stays off-ice), so faceoffs and period resets re-establish the lock.
func assign_users() -> void:
	user1_slot = -1
	user2_slot = -1
	for i in 12:
		entities[i].flags &= ~Entity.F_USER
	if user1_team != 0:
		user1_slot = find_switch_target(_user_pick(user1_team - 1, -1), -1)
	if user2_team != 0:
		user2_slot = find_switch_target(_user_pick(user2_team - 1, user1_slot), -1)

## initial pick for side t avoiding `exclude`: the lock resolution when locked,
## else the centre (a same-team second user takes the nearest of the others)
func _user_pick(t: int, exclude: int) -> int:
	if t >= 0 and t < 2 and opt_pos_lock[t] != LOCK_FREE and is_user_team(t):
		var L := lock_resolve(t)
		if L >= 0:
			if L != exclude:
				return L
			return nearest_free_skater(t, exclude)
		return -1
	var c := centre_slot(t)
	if c == exclude:
		c = nearest_free_skater(t, exclude)
	return c

## vessel for line selection (faceoff prompts, F-keys) for user u: the
## controlled on-ice slot, else the first on-ice entity assigned as a
## temporary vessel (returns -1 when nothing is dressed). The prompt, timers
## and confirms then run unchanged; faceoffs re-resolve control right after
## (locks included), so the vessel never leaks into live play.
func ensure_user_vessel(u: int) -> int:
	var team_no := user1_team if u == 0 else user2_team
	var cur := user1_slot if u == 0 else user2_slot
	if cur >= 0 and cur < 12:
		return cur
	if team_no < 1 or team_no > 2:
		return -1
	var t := team_no - 1
	var other := user2_slot if u == 0 else user1_slot
	for i in 6:
		var e := entities[teams[t].first_slot + i]
		if e.line_slot >= 0 and e.slot != other:
			if u == 0:
				user1_slot = find_switch_target(e.slot, user1_slot)
			else:
				user2_slot = find_switch_target(e.slot, user2_slot)
			return e.slot
	return -1

## the selectable skater of team t nearest to the puck, other than `exclude`
func nearest_free_skater(t: int, exclude: int) -> int:
	var best := -1
	var best_d := 0x7fffffff
	for i in 6:
		var p := entities[teams[t].first_slot + i]
		if p.line_slot <= 0 or p.slot == exclude or (p.flags2 & Entity.F2_UNSELECTABLE) or (p.flags & Entity.F_BUSY):
			continue
		var dx := puck.xi - p.xi
		var dy := puck.yi - p.yi
		var d := dx * dx + dy * dy
		if d <= best_d:
			best_d = d
			best = p.slot
	return best

## the entity of the centre (line slot 4) of a team, or its first skater
func centre_slot(t: int) -> int:
	var first := teams[t].first_slot
	for i in 6:
		if entities[first + i].line_slot == 4:
			return first + i
	for i in 6:
		if entities[first + i].line_slot > 0:
			return first + i
	return first + 1

## 1 home, 2 away: is the team controlled by a user
func is_user_team(t: int) -> bool:
	return user1_team == t + 1 or user2_team == t + 1

## word_cbec8 / panel_clip: shows a message of Tables.message_strings (0 = until cleared)
func show_message(idx: int, frames: int) -> void:
	message = idx
	message_timer = frames

## Selects the teams from the databases (Database.load_team); call before the first step
## the teams of the match (db_load_team_roster): the status byte of each player's record, 3 (to be
## dressed) for the players of the roster, 0 for the empty places, 2 for the players scratched in
## the line editor before the game (`scratches`: per team the roster indices); then a new game
func set_teams(home: Database.TeamInfo, away: Database.TeamInfo, scratches: Dictionary = {}, anthem: bool = false, injured: Dictionary = {}) -> void:
	team_info = [home, away]
	for t in 2:
		var team := teams[t]
		team.info = team_info[t]
		team_ids[t] = team_info[t].index if team_info[t] != null else t
		team.numbers.resize(28)
		team.title_abbrev = team_info[t].abbrev if team_info[t] != null else ""
		team.title_name = team_info[t].name if team_info[t] != null else ""
		for r in 28:
			team.roster_status[r] = 3 if Lines.roster_exists(team, r) else 0
			var p: Database.Player = team.info.player(r) if team.info != null else null
			team.numbers[r] = p.number if p != null else 0
			team.first_names[r] = p.first if p != null else ""
			team.last_names[r] = p.last if p != null else ""
		for r in scratches.get(t, []):
			team.roster_status[r] = 2
		# a persistently injured player is out for this match (status 1):
		# build_lines drops him from every candidate list and count_dressed_players
		# replaces him in the line table with an eligible skater, so he is never
		# dressed by the AI nor placed on the ice
		for r in injured.get(t, []):
			if r >= 0 and r < 28:
				team.roster_status[r] = 1
	new_game(anthem)

## put_player_on_ice (0x5b2c5): the entity takes roster player `roster`. From the bench he skates
## out (EXIT_BENCH), from the box he leaves it (EXIT_PENALTY_BOX); his place is the ice (entity_of
## -1, status byte 4). His number and ratings come from the player records (skaters: player_ratings,
## 0x14 bytes; goalies: 0x10 bytes from +0xe2, the tenth unused, +0x60 kept), adjusted for a skater
## by the team factors of TEAMS.DB (+0x2dc..+0x2df, Database.TeamInfo.factors): short handed and
## power play, at home or away, and 2 late in the game (overtime, or the second half of the third
## period) unless his team leads. Right handed players are drawn mirrored.
func put_player_on_ice(e: Entity, roster: int) -> void:
	if stubbed("put_player_on_ice", [e.slot, roster & 0xffff]):
		return
	e.flags2 &= ~Entity.F2_HOOKED
	var team := teams[1] if e.slot >= 6 else teams[0]
	var r := Entity.to_s16(roster)
	e.roster_idx = Entity.to_s8(r)
	scratch_b = team.entity_of[r]
	if scratch_b >= 0 or scratch_b == -2:
		e.set_state_reset(Entity.State.EXIT_PENALTY_BOX if scratch_b >= 0 else Entity.State.EXIT_BENCH)
		e.flags &= ~Entity.F_BUSY
		e.anim = 0
	team.entity_of[r] = -1
	team.roster_status[r] = 4
	var f := PackedByteArray([7, 7, 7, 3])
	if team.info != null and team.info.factors.size() == 4:
		f = team.info.factors
	var sh := 0
	var home := 0
	var late := 0
	var pp := 0
	var away := (e.flags & Entity.F_PLAYER2) != 0
	if e.line_slot != 0:
		if power_play:
			if away != (power_play_team == 1):
				sh = _factor(f[0]) - 2
			else:
				pp = _factor(f[1])
		home = _factor(f[3]) - 2 if away else _factor(f[2])
		if period > 2 or (period == 2 and clock_seconds < (period_length >> 1)):
			var d := Entity.to_s16(teams[0].goals - teams[1].goals)
			if d == 0 or (d > 0) == away:
				late = 2
	e.pass_target = 0
	e.timer_f = 0
	e.timer_e = 0
	e.pass_ok = 0
	e.energy = team.energy[r] if r >= 0 and r < 28 else 0x1000
	if team.info == null:
		_default_skills(e)
		return
	var p: Database.Player = team.info.player(r)
	var g := PackedByteArray()
	g.resize(0x14)
	if p != null:
		for i in mini(p.ratings.size(), 0x14):
			g[i] = p.ratings[i]
	e.number = p.number if p != null else 0
	e.left_handed = g[0]
	e.flags4 &= ~Entity.F4_MIRROR
	if g[0] == 0:
		e.flags4 |= Entity.F4_MIRROR
	if r < 0x19:
		e.stamina = g[1] - mini(g[1], 3)
		e.speed_skill = g[2] - mini(g[2], 3)
		e.weight = g[3]
		e.shot_skill = g[4]
		e.aggression = _clamp15(g[5] + late)
		e.goalie_skill = _clamp15(g[6] + pp + sh + home)
		e.shot_accuracy = _clamp15(g[7] + pp + sh + home)
		e.pass_skill = _clamp15(g[9] + pp + home)
		e.reaction = ((_clamp15(g[10] + pp + sh + home + late) ^ 0xf) + 0xf) >> 1
		e.awareness = ((_clamp15(g[11] + home) ^ 0xf) + 0xf) >> 1
		e.check_skill = g[12]
		e.endurance = g[13]
		e.offense = _clamp15(g[14] + late + late)
	else:
		e.check_skill = g[1]
		e.pass_skill = g[2]
		e.offense = g[3]
		e.endurance = g[4]
		e.shot_skill = g[5]
		e.stamina = g[6] - mini(g[6], 3)
		e.speed_skill = g[7] - mini(g[7], 3)
		e.weight = g[8]
		e.reaction = ((_clamp15(g[10] + pp + sh + home + late) ^ 0xf) + 0xf) >> 1
		e.awareness = ((_clamp15(g[11] + home) ^ 0xf) + 0xf) >> 1

static func _clamp15(v: int) -> int:
	return clampi(Entity.to_s16(v), 0, 15)

static func _factor(v: int) -> int:
	return 0 if v < 4 else (1 if v < 7 else 2)

## default ratings in the 0..15 scale of the player database (put_player_on_ice would read them)
func _default_skills(e: Entity) -> void:
	e.weight = 8 + (e.slot % 3)
	e.speed_skill = 9 if e.roster_idx < 25 else 5
	e.stamina = 8
	e.reaction = 6
	e.awareness = 7
	e.shot_skill = 8
	e.shot_accuracy = 7
	e.pass_skill = 8
	e.offense = 7
	e.goalie_skill = 9
	e.endurance = 8
	e.check_skill = 7
	e.aggression = 6
	e.left_handed = 1 if (e.slot % 4) == 1 else 0
	e.flags4 = Entity.F4_MIRROR if e.left_handed else 0
	e.number = 10 + e.roster_idx if e.roster_idx >= 0 else 10 + e.slot

## pick_player_for_position (0x655cc, Lines.pick_player_for_position): the line table of a team
## that lost a player for the game (game misconduct, injury) is rebuilt around him
func pick_player_for_position(team: int, roster: int) -> void:
	if stubbed("pick_player_for_position", [team, roster]):
		return
	Lines.lose_player(self, team, roster)

func team_of(e: Entity) -> Team:
	return teams[e.team]

## the team record an entity points at (+0x6c): the puck, the nets, the shadow and the referee
## point at the home team's
func team_record(e: Entity) -> Team:
	return teams[0] if e.slot >= 12 else teams[e.team]

func opponents_of(e: Entity) -> Team:
	return teams[1 - e.team]

func same_team(a: int, b: int) -> bool:
	return (a < 6) == (b < 6)

func carrier() -> Entity:
	return entities[puck_carrier] if puck_carrier >= 0 else null

## randomrange (0x8c230): seed = seed * 0xBB40E62D + 1 (mod 2^32), computed in 16 bit halves as the
## original does; the result is bits 8..23 of the new seed scaled to 0 .. n-1 (n is a 16 bit word)
func random(n: int) -> int:
	var lo := seed & 0xffff
	var hi := (seed >> 16) & 0xffff
	var mid := (hi * 0xe62d + lo * 0xbb40) & 0xffff
	seed = (lo * 0xe62d + (mid << 16) + 1) & 0xffffffff
	return ((((seed >> 8) & 0xffff) * (n & 0xffff)) >> 16)

## play_sfx (0x59884): remembers the id for the replay; while the announcer talks only the goal
## horn plays; the digital devices 4 and 8 leave out 0xa0 / 0xa1; 0x7d is a cheer of the crowd;
## the end of period horn 0x90 plays sample 0x91 (device 4: both)
func play_sfx(id: int) -> void:
	if stubbed("play_sfx", [id]):
		return
	last_sfx = id
	if speech_busy:
		if id != 0x9c:
			return
		if no_stats and not one_minute_said:
			return
	if (sound_device == 8 or sound_device == 4) and (id == 0xa0 or id == 0xa1):
		return
	if id == 0x7d:
		crowd_noise = Entity.to_s16(crowd_noise + 0x1f4)
		return
	if sound_device == 4 and id == 0xaa:
		if not stubbed("kms_play", []):
			music_cues.append(id)
		return
	if id == 0x90:
		if sound_device == 4:
			_snd_play_sfx(0x90)
		id = 0x91
	_snd_play_sfx(id)

## snd_play_sfx (0x8f61d): the sample to the sound driver (the audio layer plays the queue)
func _snd_play_sfx(id: int) -> void:
	if stubbed("snd_play_sfx", [id]):
		return
	sfx_queue.append(id)

## the crowd figures for the replay frame (10 frame counter bytes, 20 spot bytes)
func effect_record_bytes() -> PackedByteArray:
	if crowd.size() < Crowd.RECORDS:
		Crowd.reset(self)
	return Crowd.record_bytes(self)

## golden tests (tests/run_tests.gd): the routines the emulator replaces by a record of their calls
## (tools/nhl/golden.py stubs) do the same here: stubbed(name, args) records the call and is true
func stubbed(name: String, args: Array) -> bool:
	if not stubs.has(name):
		return false
	stub_calls.append([name] + args)
	return true

func add_crowd(amount: int, cap: int) -> void:
	if crowd_noise < cap + 1:
		crowd_noise = mini(crowd_noise + amount, cap)

# --------------------------------------------------------------------------------------------
# main step (sim_tick -> sim_game_state, sim_update_players, update_camera)
# --------------------------------------------------------------------------------------------

## control_p1/control_p2: control bytes (bits 0-3 direction, 8 none, 9 stop, 0x10 A, 0x20 B, 0x40 C)
## pressed_p1/pressed_p2: the button bits that went down with this sample
func step(control_p1: int, control_p2: int, pressed_p1: int, pressed_p2: int) -> void:
	if intermission_held:
		return              # the intermission runs inside game_loop's end_of_period
	step_count += 1
	last_controls = [control_p1, control_p2]
	deferred = false            # game_loop ran the deferred calls (empty ones in this build)
	# match_sequence / three_stars_sequence: sequence_loop runs the steps of the sequence until
	# sequence_steps ran out (B/C skip; in the lineup A locks the offered line); then the match
	# starts or is finished
	if intro or stars_running:
		if intro and (lineup_intro or anthem_line_pick):
			Ceremonies.lineup_intro_input(self, control_p1, control_p2, pressed_p1, pressed_p2)
		# B/C skip the sequence; A is only the lineup's selection button and never ends it,
		# even if a controller reports it together with a skip bit.
		var buttons := pressed_p1 | pressed_p2
		var skip := buttons & 0x30
		if (buttons & 0x40) != 0:
			skip = 0
		if intro and skip != 0:
			sequence_steps = 0
		if sequence_steps == 0:
			if intro:
				Ceremonies.end_anthem(self)
			else:
				Ceremonies.end_three_stars(self)
				return
		else:
			run_sim_step(control_p1, control_p2)
			if intro and lineup_intro:
				Ceremonies.lineup_intro_step(self)
			elif intro and anthem_line_pick:
				Ceremonies.anthem_line_step(self)
			replay.record(self)
			sequence_steps = maxi(0, sequence_steps - 1)
			return
	if finished:
		return
	run_sim_step(control_p1, control_p2)
	replay.record(self)
	Scoreboard.frame(self)
	# game_loop: a period over (end_period_flag, ai_ref_pickup_puck) ends after this frame
	# (end_of_period: the intermission, the next period); then the line hotkeys and the period flag
	# are cleared, and a game over starts the three stars (three_stars_sequence)
	if period_over != 0 and not stars_running and not finished:
		Rules.end_of_period(self)
		if intermission_held:
			return
		_after_end_of_period()

## Fast-forward the current on-ice presentation through the normal state
## machine to the next playable transition. A goal celebration / bench trip
## stops as soon as a human line prompt opens (On) or the faceoff wait is
## reached (Off/Auto); a period-end stops as soon as the between-period flag is
## set by period_cleanup. Returns 1 goal, 2 period-break, 0 no skippable
## presentation. No state is jumped to directly and no line is chosen here.
func skip_presentation() -> int:
	if intro or stars_running or finished:
		return 0
	if period_over != 0:
		var guard := 0
		while period_over != 0 and not intermission_pending and not stars_running \
				and not finished and guard < 6000:
			step(8, 8, 0, 0)
			guard += 1
		return 2 if intermission_pending else 0
	var goal_presentation := false
	for i in 17:
		var st := entities[i].state()
		if st == Entity.State.CELEBRATE or st == Entity.State.EXIT_BENCH \
				or st == Entity.State.BENCH_WAIT:
			goal_presentation = true
			break
	if not goal_presentation:
		return 0
	var guard := 0
	while guard < 6000:
		# the human selector must be left open for the user's choice
		if opt_line_changes and not opt_line_auto:
			for t in 2:
				if is_user_team(t) and teams[t].line_change_ui:
					return 1
		if puck.state() == Entity.State.PUCK_FACEOFF2:
			return 1
		step(8, 8, 0, 0)
		guard += 1
	return 0

## the intermission the front end showed is over (end_match_from_period returned): the rest of
## period_cleanup (period_init, reset_bench_slots) and of game_loop after end_of_period
func end_intermission() -> void:
	intermission_held = false
	MatchSetup.period_init(self)
	MatchSetup.reset_bench_slots(self)
	_after_end_of_period()

## game_loop after end_of_period: the line hotkeys and the period flag cleared; a game over starts
## the three stars, otherwise the scoreboard and the music of the next period
func _after_end_of_period() -> void:
	line_hotkey_req[1] = 0
	line_hotkey_req[0] = 0
	deferred = false
	period_over = 0
	hud_acc = 0
	if match_over:
		summary_flush()
		Ceremonies.begin_three_stars(self)
		if not stars_running:
			finished = true
	else:
		Scoreboard.start(self, true)
		InfoPanel.music(self, 0)

## a step of run_sim_steps (0x1149a): the clock while play is on (game_clock_tick), then sim_tick
## (0x5c1c4): sim_game_state, sim_update_players and update_camera (the replay frame is recorded
## by the caller); the controls are the bytes read_control_p1 / read_control_p2 read
func run_sim_step(control_p1: int, control_p2: int) -> void:
	if not play_stopped:
		Scoreboard.step_played(self)
		Rules.game_clock_tick(self)
	Rules.sim_game_state(self)
	sim_update_players(control_p1, control_p2)
	update_camera()

## draw_sprites (0x5ce12), every drawn frame: the message box counts its frames down and closes
func message_frame() -> void:
	if message != -1 and message_timer > 0:
		message_timer -= 1
		if message_timer <= 0:
			message_timer = 0
			message = -1

## sim_update_players (0x5c40f), every step after sim_game_state: whether the users may move
## (controls_blocked), the distances to the puck, then for every record on the ice (the referee
## always): the previous position, the animation, the pick-up and second timers, the goalie's
## time on the ice, friction, gravity and the move, the user's controls (control_player), the AI
## state, the goalie kept out of the posts, the collisions (move_entity) and the hit strength
## fading; finally the carried puck is kept inside the boards and in front of the end boards
func sim_update_players(control_p1: int = 8, control_p2: int = 8) -> void:
	var rstate := referee.state()
	var blocked := false
	if play_stopped:
		if intermission_camera:
			blocked = true
		elif not faceoff_pending and stoppage_timer < 0 and Rules.inf_type(self, 0) == 0 \
				and rstate != Entity.State.REF_CALL_PENALTY and rstate != Entity.State.REF_POINT_GOAL:
			blocked = clip == 2 or clip == 0 or panel < 0 or panel >= 0x100
	controls_blocked = blocked
	update_puck_distances()
	for i in 17:
		var e := entities[i]
		e.prev_x = e.x
		e.prev_y = e.y
		e.prev_z = e.z
		if e.line_slot < 0 and e.slot != Entity.Slot.REFEREE:
			e.speed_prev = e.speed
			continue
		var team: Team = teams[e.team] if e.slot < 12 else null
		if team != null and e.roster_idx >= 0 and e.roster_idx < 28:
			e.energy = team.energy[e.roster_idx]      # the energy lives in the team record (+0x46)
		# 90% early: finish the lying/slide hold, then replace the first get-up
		# frame before it is drawn. Resolve before advancing that frame.
		if e.pending_injury and not e.pending_injury_late \
				and e.anim == e.pending_injury_anim:
			var rest := Anim.resting_frame_pos(e)
			if rest >= 0 and e.anim_pos >= rest and e.anim_hold <= 0:
				PuckLogic.resolve_pending_injury(self, e)
		Anim.advance(e, self)
		# a fall/slide selected for an injury keeps its natural animation; once
		# it leaves that animation (recovery, a faceoff reset, a stoppage) the
		# lying animation and the injury record replace the get-up transition
		if e.pending_injury:
			if e.anim == e.pending_injury_anim:
				var last := Anim.final_frame_pos(e)
				if e.pending_injury_late:
					# the deliberate late variant shows the first get-up frame
					# (still on the way up, never the final standing frame) for
					# three steps, then the injury pose replaces it in place
					if last >= 0 and e.anim_pos >= last - 2:
						if e.pending_injury_wait <= 0:
							e.pending_injury_wait = 3
						else:
							e.pending_injury_wait -= 1
							if e.pending_injury_wait <= 0:
								PuckLogic.resolve_pending_injury(self, e)
				elif last >= 0 and e.anim_pos >= last - 2:
					# fallback for an early fall whose rest frame was skipped
					PuckLogic.resolve_pending_injury(self, e)
			else:
				PuckLogic.resolve_pending_injury(self, e)
		e.timer_c = Entity.to_s16(e.timer_c - 1)
		if e.timer_c < 0:
			e.timer_c = 0
		e.timer_d = Entity.to_s16(e.timer_d - 1)
		if e.timer_d < 0:
			e.timer_d = 0
		e.rebound_protect_timer = Entity.to_s16(e.rebound_protect_timer - 1)
		if e.rebound_protect_timer < 0:
			e.rebound_protect_timer = 0
		# the goalie's time on the ice (the second tick of sim_game_state)
		var r := Entity.to_s8(e.roster_idx)
		if e.slot != Entity.Slot.REFEREE and second_tick and r >= 0 and e.line_slot == 0 and r >= 0x19 and r < 0x1c \
				and not no_stats:
			teams[e.team].goalie_stats[r - 0x19][0] += 1
		integrate(e)
		if e.slot == user1_slot:
			buttons_changed = (control_p1 & 0xF0) ^ buttons_prev[0]    # read_control_p1
			buttons_prev[0] = control_p1 & 0xF0
			_read_control_scratch(control_p1)
			control_player(e, 0)
		elif e.slot == user2_slot:
			buttons_changed = (control_p2 & 0xF0) ^ buttons_prev[1]
			buttons_prev[1] = control_p2 & 0xF0
			_read_control_scratch(control_p2)
			control_player(e, 2)
		if e.state() != Entity.State.NONE:
			AI.dispatch(self, e)
		clamp_goalie_to_crease(e)
		e.push_x = 0
		e.push_y = 0
		if e.xi != e.prev_x >> 16 or e.yi != e.prev_y >> 16 or e.slot == Entity.Slot.PUCK:
			move_entity(e)
		e.speed = Entity.to_s16(e.speed - 2)
		if e.speed < 0:
			e.speed = 0
		e.speed_prev = e.speed
		if team != null and e.roster_idx >= 0 and e.roster_idx < 28:
			team.energy[e.roster_idx] = e.energy
	# F1-F8 for human teams whose users skate no one (see below)
	consume_line_hotkeys()
	# the carrier cannot drag the puck through the boards or behind the goal line
	if puck.zi < 0x18 and absi(puck.xi) > 0xa0 and puck_carrier >= 0:
		puck.x = ((-0xa0 if puck.xi < 0 else 0xa0) << 16) | (puck.x & 0xffff)
		puck.frame = 0x18a
	if puck.zi <= 0 and puck_carrier >= 0 and (puck.yi < -0x104 or puck.yi > 0x108):
		puck.y = ((-0x104 if puck.yi < 0 else 0x108) << 16) | (puck.y & 0xffff)
		puck.frame = 0x18a

## F1-F8 for a human team whose users skate no one (a benched Player Lock,
## an unresolved Position Lock): the controlled-entity path in control_player
## cannot fire, so serve the request here with a temporary vessel (On mode,
## live play only). A team with a vessel keeps the control_player path with
## its exact conditions; stoppages route through the faceoff flows; Auto
## ignores the keys; Off declines inside request_line_change.
func consume_line_hotkeys() -> void:
	if penalty_shot:
		return
	for t in 2:
		if line_hotkey_req[t] == 0:
			continue
		line_hotkey_req[t] = 0
		if not opt_line_changes or opt_line_auto or play_stopped:
			continue
		var u := -1
		if user1_team - 1 == t:
			u = 0
		elif user2_team - 1 == t:
			u = 1
		else:
			continue   # not a human team (keys only arm for users' teams)
		var cur := user1_slot if u == 0 else user2_slot
		if cur >= 0 and cur < 12:
			continue   # a vessel skates: control_player owns the request
		var vessel := ensure_user_vessel(u)
		if vessel < 0:
			continue
		if Lines.request_line_change(self, entities[vessel], line_hotkey[t]):
			lc_show[t] = 0
			teams[t].line_change_ui = false

## the first loop of sim_update_players: distance, direction and squared quarter distance of
## every player to the puck; the goalie on the ice and the skater nearest to the puck (by the
## squared distance, not busy or unselectable) of each team
func update_puck_distances() -> void:
	for t in 2:
		teams[t].goalie_slot = -1        # word_df70e / word_df80e: no goalie until one is found
		teams[t].nearest_dist = 0xffff
		teams[t].nearest_slot = -1
	for i in 12:
		var e := entities[i]
		var dx := puck.xi - e.xi
		var dy := puck.yi - e.yi
		e.puck_dist = approx_distance(dx, dy)
		e.puck_dir = Tables.direction8(Entity.to_s16(dx), Entity.to_s16(dy))
		var qx := dx >> 2
		var qy := dy >> 2
		e.puck_dist_sq = Entity.to_s16(qx * qx + qy * qy)
		var team := teams[e.team]
		if e.line_slot == 0:
			team.goalie_slot = i
		elif e.line_slot > 0 and (e.flags2 & Entity.F2_UNSELECTABLE) == 0 and (e.flags & Entity.F_BUSY) == 0:
			if e.puck_dist_sq < team.nearest_dist:
				team.nearest_dist = e.puck_dist_sq
				team.nearest_slot = i

## friction, speed clamp, gravity and the position update of sim_update_players
func integrate(e: Entity) -> void:
	if e.anim == 0xa0b or (e.anim >= 0xf0f and e.anim <= 0x1055):
		return    # falling / lying animations move the entity through frame_offsets instead
	if e.zi == 0:
		var shift := 9 if (e.flags & 1) else 6
		scratch_ac = shift
		if e.vx != 0:
			var d := e.vx >> shift
			if d == 0:
				d = 1 if e.vx > 0 else -1
			e.vx -= d
			if e.slot < 12 and absi(e.vx) > MAX_SPEED:
				e.vx = MAX_SPEED if e.vx > 0 else -MAX_SPEED
		if e.vy != 0:
			var d := e.vy >> shift
			if d == 0:
				d = 1 if e.vy > 0 else -1
			e.vy -= d
			if e.slot < 12 and absi(e.vy) > MAX_SPEED:
				e.vy = MAX_SPEED if e.vy > 0 else -MAX_SPEED
	if e.vx != 0:
		e.x += STEP_DT * e.vx
	if e.vy != 0:
		e.y += STEP_DT * e.vy
	scratch_a = _s16(e.vy)
	if e.zi >= 0 and (e.zi != 0 or e.vz != 0):
		e.vz = _s16(e.vz - GRAVITY)
		scratch_a = _s16(STEP_DT * e.vz)
		var nz := e.z + STEP_DT * e.vz
		if nz < 0:
			e.z = 0
			e.vz = _s16(-e.vz) >> 1
			scratch_a = maxi(0, 5 - Entity.to_s8(e.vz >> 8))
			if scratch_a <= 3:
				play_sfx(0xab)   # the bounce of a dropping puck
		else:
			e.z = nz

## what read_control_p1/p2 leave in the scratch words: the control byte, the buttons that went
## down, the buttons that changed
func _read_control_scratch(control: int) -> void:
	scratch_a = control & 0xff
	scratch_b = control & 0xF0 & buttons_changed
	scratch_ac = (scratch_ac & 0xffff0000) | buttons_changed

## X one-timer-ready upkeep, every step of the controlling user: the window ticks down
## while the same skater stays controlled; a stoppage, a faceoff or a control change ends
## it. Possession by another skater does not end it, so an incoming pass can still fire it.
func _x_ready_tick(e: Entity, t: int) -> void:
	if x_ready[t] < 0:
		return
	var armed: int = x_ready[t]
	if faceoff_pending or play_stopped or e.slot != armed:
		_x_ready_clear(t)
		return
	x_timer[t] -= 1
	if x_timer[t] <= 0:
		_x_ready_clear(t)
		Anim.set_animation(e, Anim.GLIDE)

func _x_ready_clear(t: int) -> void:
	x_ready[t] = -1
	x_timer[t] = 0

## the user (0 / 1) whose player `e` is; of a player nobody controls the user of his team, the
## first when both are on it. A user can be on either team, so this is not the team's index.
func user_of(e: Entity) -> int:
	if user1_slot >= 0 and e.slot == user1_slot:
		return 0
	if user2_slot >= 0 and e.slot == user2_slot:
		return 1
	var team_no := 2 if (e.flags & Entity.F_PLAYER2) else 1
	if user1_team == team_no:
		return 0
	return 1 if user2_team == team_no else team_no - 1

## the skater currently shows the X ready wind-up: an idle step keeps it (below),
## a striding step animates normally
func _x_pose_holds(e: Entity) -> bool:
	var t := user_of(e)
	return x_ready[t] == e.slot and x_timer[t] > 0

## loose-puck contact inside a user's X ready window: exactly one immediate one-timer
## (the AI one-timer power formula, middle aim, receiver fire visual), then the window
## is consumed first so overlapping contact callbacks can never fire a second shot
## for one activation.
func fire_x_onetimer(e: Entity) -> void:
	var t := user_of(e)
	x_ready[t] = -1
	x_timer[t] = 0
	pending_dir = 8
	shot_power = MatchSettings.shot_power_effective(e.shot_skill) / 2 + 0x1e
	if e.anim != 0xdd3 and e.anim != 0xe2b:
		var target_y := 0xf0 if (e.flags & Entity.F_ATTACK_UP) else -0xf0
		var aim := Tables.direction8(_s16(-e.xi), _s16(target_y - e.yi))
		Anim.set_animation(e, 0xe2b if PuckLogic.shot_is_backhand(e, aim) else 0xdd3)
	e.anim_pos = 4
	e.anim_hold = 4
	e.frame_wait = 0
	Anim.advance(e, self)
	PuckLogic.update_carrier(self, e)
	PuckLogic.do_shot(self, e)
	PuckLogic.pass_completed(self, e)
	action_pass = false
	action_shot = false
	team_record(e).one_timers += 1

## may this entity's puck contact fire the X one-timer: armed, live window, still the
## user's controlled skater (covers control changes between the contact and control phases)
func x_contact_ready(e: Entity) -> bool:
	if e.line_slot < 0 or puck_carrier >= 0:
		return false
	var t := user_of(e)
	if x_ready[t] != e.slot or x_timer[t] <= 0:
		return false
	if t == 0 and e.slot != user1_slot:
		return false
	if t == 1 and e.slot != user2_slot:
		return false
	return (e.flags & Entity.F_USER) != 0

## sim_update_players: a goalie without the puck is kept out of the net posts area
func clamp_goalie_to_crease(e: Entity) -> void:
	if e.slot >= 12 or play_stopped or e.line_slot != 0 or puck_carrier == e.slot or (e.flags3 & 1):
		return
	# Behind the goal line a human goalie is free to round the net and follow the
	# back boards: the post clamp below is only a front-of-goal constraint. The AI
	# goalie keeps its original path (flag bit 1 already releases it for loose pucks).
	var behind := absi(e.yi) > GOAL_LINE_Y and manual_goalie_on(e.team) \
		and (e.flags & Entity.F_USER) != 0
	var px := e.xi
	if not behind:
		if px < -0x2b:
			if px > -0x32:
				e.x = (e.x & 0xffff) - (0x2b << 16)
				e.vx = 0
		elif px > 0x2b and px < 0x31:
			e.x = (0x2b << 16) | (e.x & 0xffff)
			e.vx = 0
	var py := e.yi
	if py < 0:
		if py > -0xc6 and py < -0xc0:
			e.y = (e.y & 0xffff) - (0xc6 << 16)
			e.vy = 0
	elif py > 0xc0 and py < 0xc6:
		e.y = (0xc6 << 16) | (e.y & 0xffff)
		e.vy = 0

# --------------------------------------------------------------------------------------------
# controls (control_player, apply_skating, skating_turn, skating_accelerate, stop_skating, brake)
# --------------------------------------------------------------------------------------------

## control_player (0x504da): the user's player `e` (user `player`, 0 / 1) for one step. The inputs
## are in the scratch words as read_control leaves them: e03bc the control byte (direction 0-7, 8
## none, buttons 0x10 pass, 0x20 shot, 0x40 dump, 0x80 X), e03c0 the buttons pressed this step,
## e03ac the buttons that changed. A line hotkey (F1-F8) changes lines (with both users on one team user 1's only);
## at a faceoff the user times the drop; with the line change prompt open the prompt runs; while
## the puck waits to be dropped a button skips the wait. A busy player can still switch (pass wire) or aim
## a one timer; the carrier passes (0x10, released or aimed), shoots (0x20), opens the prompt
## on 0x40 (a short hold released dumps instead of changing lines); without the puck 0x10
## switches, 0x20 checks or takes over a pass on its way for a one timer, 0x40 hooks.
## X (0x80) with the puck folds into the C edge below, so every C path treats it identically;
## without the puck it arms the one-timer-ready state (x_ready / x_timer) instead.
func control_player(e: Entity, player: int) -> void:
	var t := 1 if e.flags & Entity.F_PLAYER2 else 0     # his team
	var u := user_of(e)
	_x_ready_tick(e, u)
	# X with the puck is C: mirror the X wire onto the C wire (held state, fresh
	# presses and releases alike) for skater carriers, so the legacy shot, the B/C
	# machine, fakes and release timing treat X exactly as C. Goalies are excluded:
	# X is a no-op for them. The raw 0x80 edge survives for the puckless path.
	if Entity.to_s8(puck_carrier) == e.slot and e.line_slot != 0:
		if (scratch_a & 0x80) != 0:
			scratch_a |= 0x20
		if (scratch_b & 0x80) != 0:
			scratch_b |= 0x20
		if (buttons_changed & 0x80) != 0:
			buttons_changed |= 0x20
			scratch_ac |= 0x20
	# a pending B/C action dies with its context: control or carrier moved on, play
	# stopped/blocked, faceoff setup/wait, prompt opened, busy, or user flag lost.
	# No stale gesture may fire a delayed shot/pass after any of these.
	if bc_release_any() and bc_active[u]:
		if e.slot != bc_slot[u] or Entity.to_s8(puck_carrier) != e.slot or play_stopped \
				or controls_blocked or faceoff_pending or (e.flags2 & Entity.F2_LINE_CHANGE) \
				or (e.flags & Entity.F_BUSY) != 0 or (e.flags & Entity.F_USER) == 0 \
				or puck.state() == Entity.State.PUCK_FACEOFF2:
			_bc_clear(e, u)
	if (penalty_shot_phase != 0 or penalty_shot) and play_stopped:
		a_hold[u] = 0
		a_slot[u] = -1
		return
	if line_hotkey_req[t] != 0 and not penalty_shot and (user1_team != user2_team or e.slot == user1_slot):
		# Auto never takes human line keys (the AI owns selection); Off and
		# On flow through request_line_change, which declines Off itself
		if not opt_line_auto and (not play_stopped or (e.flags2 & Entity.F2_LINE_CHANGE)):
			if Lines.request_line_change(self, e, line_hotkey[t]):
				lc_show[t] = 0
				teams[t].line_change_ui = false
		line_hotkey_req[t] = 0
	if faceoff_pending:
		faceoff_control(e)
		skate_hold[u] = 0
		skate_slot[u] = -1
		skate_dir[u] = 8
		a_hold[u] = 0
		a_slot[u] = -1
		return
	if e.flags2 & Entity.F2_LINE_CHANGE:
		if _prompt_tap_release(e, u):
			skate_hold[u] = 0
			skate_slot[u] = -1
			skate_dir[u] = 8
			return
		if (scratch_a & 0x40) != 0 and a_slot[u] == e.slot:
			if play_stopped or controls_blocked or penalty_shot or penalty_shot_phase != 0:
				a_hold[u] = -1
			elif a_hold[u] >= 0 and a_hold[u] < DUMP_HOLD:
				a_hold[u] += 1
		Lines.line_change_bench_step(self, e)
		skate_hold[u] = 0
		skate_slot[u] = -1
		skate_dir[u] = 8
		if (e.flags2 & Entity.F2_LINE_CHANGE) == 0:
			a_hold[u] = 0
			a_slot[u] = -1
		return
	# Short-A dump without any line-change UI: Off always, and Auto too (the
	# AI owns selection there, so the prompt path below declines; a long-A
	# hold simply counts out quietly instead of selecting). On keeps the
	# prompt + tap-release path.
	if (not opt_line_changes or opt_line_auto) and Entity.to_s8(puck_carrier) == e.slot:
		if _dump_tap_step(e, u):
			return
	if puck.state() == Entity.State.PUCK_FACEOFF2 and penalty_shot_phase == 0:
		if scratch_b & 0x30:
			skip_wait = true
		a_hold[u] = 0
		a_slot[u] = -1
		return
	if (e.flags & Entity.F_USER) == 0:
		a_hold[u] = 0
		a_slot[u] = -1
		return
	if manual_goalie_on(e.team):
		_manual_goalie_step(e, player, u)
	if e.flags & Entity.F_BUSY:
		if Entity.to_s8(puck_carrier) == e.slot or controls_blocked:
			return
		if scratch_b & 0x10:
			switch_to_nearest(e, player)
			return
		if pass_target == e.slot:
			if one_timer:
				pending_dir = scratch_a & 0xf
			return
		if Entity.to_s8(puck_carrier) >= 0 or (scratch_b & 0x20) == 0 or pass_target < 0:
			return
		var pt := entities[pass_target]
		if pt.line_slot <= 0:
			return
		_take_one_timer(e, pt)
		return
	if Entity.to_s8(puck_carrier) == e.slot:
		Lines.offside_warning_check(self, e)
		if e.line_slot == 0 and (e.flags2 & Entity.F2_TURNING):
			return
		if _try_drop_pass(e):
			return
		if action_pass:
			PuckLogic.pass_button(self, e)
			return
		if action_shot:
			PuckLogic.shot_control(self, e, scratch_a, scratch_b, scratch_ac & 0xffff)
			return
		if bc_release_on(e.team) and e.line_slot != 0:
			if _bc_carrier(e, u):
				return
		if scratch_b & 0x10:
			# shoot_button (0x551af): the pass is aimed where he faces until it is
			# released (legacy; with bc_release_on the _bc_carrier machine below
			# owns B/C presses instead and this line never sees them)
			pending_dir = e.facing & 7
			action_pass = true
			drop_arm_vy = e.vy
			drop_arm_yi = e.yi
			drop_dbg("DROPDBG press slot=%d sample=0x%x dir=%d vy=%d facing=%d -> pass armed" % [e.slot, scratch_a & 0xff, scratch_a & 0xf, e.vy, e.facing])
			return
		if (scratch_b & 0x40) and not penalty_shot:
			# the prompt opens at once (as before); a short hold released below DUMP_HOLD
			# cancels it and dumps instead (see _prompt_tap_release), a longer hold keeps
			# the existing selector. Goalie carriers open it too (dump/line alike). The
			# hold is only armed in live play: a press while stopped/blocked keeps the
			# legacy release-selects behavior (no dump can exist there), while a hold
			# armed live that runs into a stoppage still cancels on release.
			Lines.request_line_change_button(self, e)
			# the prompt arms the hold; with line changes off the dump-only
			# step above owns arming instead (the prompt never opens). Auto
			# likewise owns nothing here (the request declines), so the
			# dump-only step's arm must survive this press untouched.
			if opt_line_changes and not opt_line_auto:
				if (e.flags2 & Entity.F2_LINE_CHANGE) and not play_stopped and not controls_blocked:
					a_slot[u] = e.slot
					a_hold[u] = 1
				elif a_slot[u] == e.slot:
					a_hold[u] = 0
					a_slot[u] = -1
			return
		if e.line_slot == 0:
			if manual_goalie_on(e.team):
				_goalie_control(e, scratch_a, u)   # assisted path or legacy manual skate
			return
		if scratch_b & 0x20:
			PuckLogic.start_shot(self, e)
			return
		apply_skating(e, scratch_a, _manual_div(e, u))
		return
	if controls_blocked:
		a_hold[u] = 0
		a_slot[u] = -1
		return
	# without the puck the A hold carries no dump/line state (hook/dive below stay press-edged)
	a_hold[u] = 0
	a_slot[u] = -1
	# a controlled skater with a pending replacement who reached the bench
	# door hands over to the AI trip (On and Auto alike; never with the puck,
	# never without a pending change). The AI dispatch below sends him off.
	if Lines.try_user_bench_release(self, e):
		skate_hold[u] = 0
		skate_slot[u] = -1
		skate_dir[u] = 8
		return
	# X without the puck: arm the one-timer-ready window (no hold needed; a fresh
	# press re-arms). Goalies sit out, blocked input sits out, busy skaters sit out;
	# skating continues below, so the pose never roots the player.
	if (scratch_b & 0x80) != 0 and e.line_slot != 0 and not controls_blocked \
			and (e.flags & Entity.F_BUSY) == 0:
		x_ready[u] = e.slot
		x_timer[u] = X_READY_STEPS
		var target_y := 0xf0 if (e.flags & Entity.F_ATTACK_UP) else -0xf0
		var aim := Tables.direction8(_s16(-e.xi), _s16(target_y - e.yi))
		Anim.set_animation(e, 0xe2b if PuckLogic.shot_is_backhand(e, aim) else 0xdd3)
	if scratch_b & 0x40:
		if manual_goalie_on(e.team) and e.line_slot == 0 and (e.flags & Entity.F_BUSY) == 0:
			AIGoalie.goalie_dive(self, e)   # manual dive (the AI's loose-puck dive)
			return
		PuckLogic.hook_button(self, e, player)
		return
	if scratch_b & 0x10:
		if manual_goalie_on(e.team) and (e.flags & Entity.F_BUSY) == 0:
			apply_skating(e, scratch_a, _manual_div(e, u))   # press only arms the hold (the tracker
			return                        # switches on release, takes on hold)
		switch_to_nearest(e, player)
		return
	if e.line_slot == 0:
		if manual_goalie_on(e.team) and (scratch_b & 0x20) != 0 and (e.flags & Entity.F_BUSY) == 0:
			AIGoalie.goalie_save(self, e)   # manual save (the AI's shot-side save selection)
			return
		if manual_goalie_on(e.team):
			_goalie_control(e, scratch_a, u)   # assisted path or legacy manual skate
		return
	if e.slot == pass_target:
		if scratch_b & 0x20:
			PuckLogic.body_check(self, e)
		if one_timer:
			pending_dir = scratch_a & 0xf
			return
		if scratch_b & 0x10:
			if manual_goalie_on(e.team) and (e.flags & Entity.F_BUSY) == 0:
				apply_skating(e, scratch_a, _manual_div(e, u))
				return
			switch_to_nearest(e, player)
			return
		if controls_blocked:
			return
		apply_skating(e, scratch_a, _manual_div(e, u))
		return
	if Entity.to_s8(puck_carrier) < 0 and (scratch_b & 0x20) and pass_target >= 0:
		if _take_one_timer(e, entities[pass_target]):
			return
	if scratch_b & 0x20:
		PuckLogic.body_check(self, e)
		return
	if controls_blocked:
		return
	apply_skating(e, scratch_a, _manual_div(e, u))

## manual goalie acceleration ramp: the per-step acceleration divisor for the held
## direction. Quarter accel for the first 15 steps (precise taps), then a step up every
## 15 steps to full AI rate after 45 steps (0.75 s); the speed cap is unchanged, so a
## sustained hold still reaches the same top speed, only later. 1 whenever the feature
## is off or the entity is no goalie (skaters and the AI goalie keep legacy physics).
func _manual_div(e: Entity, u: int) -> int:
	if not manual_goalie_on(e.team) or e.line_slot != 0:
		return 1
	# behind the goal is the loose-puck region, not the precise crease: no tap ramp
	if absi(e.yi) > GOAL_LINE_Y:
		return 1
	var h: int = skate_hold[u]
	if h < 15:
		return 4
	if h < 30:
		return 3
	if h < 45:
		return 2
	return 1

## Fresh-input burst for a human-controlled goalie: called by skating_accelerate once
## per movement step. Returns the acceleration multiplier and consumes one burst step.
## Skaters and AI goalies return 0, so their physics are untouched.
func _goalie_burst_mult(e: Entity) -> int:
	if e.line_slot != 0 or not manual_goalie_on(e.team):
		return 0
	var u := user_of(e)
	if goalie_burst[u] <= 0:
		return 0
	goalie_burst[u] -= 1
	return GOALIE_BURST_MULT

## manual goalie (opt_manual_goalie, NHL94 style): the B (0x10) hold/release state machine.
## A press only arms the hold (no immediate switch); holding MANUAL_GOALIE_HOLD steps takes the
## goalie; a short release switches (from the goalie back to a skater, else the normal switch).
## Runs every step for the controlled entity; skipped while busy, blocked, undressed or
## carrying (legacy): B with the puck belongs to the pass logic, so a hold straddling an
## automatic takeover (or any B tap with the puck) can never yank control off the carrier.
## Also tracks the direction hold for the manual acceleration ramp (see _manual_div).
func _manual_goalie_step(e: Entity, player: int, u: int) -> void:
	var d := scratch_a & 0xf
	if d >= 8 or (e.flags & Entity.F_BUSY) != 0 or controls_blocked or e.line_slot < 0:
		skate_hold[u] = 0
		skate_slot[u] = -1
		skate_dir[u] = 8
		goalie_burst[u] = 0
	else:
		if skate_slot[u] != e.slot or skate_dir[u] != d:
			skate_slot[u] = e.slot
			skate_dir[u] = d
			skate_hold[u] = 0
			# a fresh direction from (near) rest gets the short kick; holding it
			# keeps the same skate_dir, so no new kick until the next transition
			if e.line_slot == 0 and absi(e.vx) + absi(e.vy) <= GOALIE_BURST_SPEED:
				goalie_burst[u] = GOALIE_BURST_STEPS
			else:
				goalie_burst[u] = 0
		skate_hold[u] += 1
	if (e.flags & Entity.F_BUSY) != 0 or controls_blocked or e.line_slot < 0 \
			or Entity.to_s8(puck_carrier) == e.slot:
		b_hold[u] = 0
		b_slot[u] = -1
		return
	if (scratch_a & 0x10) != 0:
		if b_slot[u] != e.slot:
			b_slot[u] = e.slot
			b_hold[u] = 0
		b_hold[u] += 1
		if b_hold[u] == MANUAL_GOALIE_HOLD and e.line_slot != 0 and Entity.to_s8(puck_carrier) != e.slot:
			var ti := e.team if e.slot < 12 else -1
			if ti >= 0 and ti < 2:
				var gs := teams[ti].goalie_slot
				if gs >= 0:
					if player == 0:
						user1_slot = find_switch_target(gs, user1_slot)
					else:
						user2_slot = find_switch_target(gs, user2_slot)
					# leave any AI errand (e.g. GOALIE_GET_PUCK, whose puck-seeking
					# facing would override the user's direction in goalie_move)
					entities[gs].set_state_reset(Entity.State.GOALIE)
					b_hold[u] = MANUAL_GOALIE_HOLD
					b_slot[u] = gs
					assist_arm(ti)   # takeovers start in assisted mode
	elif b_slot[u] == e.slot and b_hold[u] > 0 and b_hold[u] < MANUAL_GOALIE_HOLD:
		b_hold[u] = 0
		b_slot[u] = -1
		switch_to_nearest(e, player)
	else:
		b_hold[u] = 0
		b_slot[u] = -1

## (re)enter assisted mode for the goalie of team t (takeover, smooth return arrival): the default
## that keeps the goalie on the AI's crease arc
func assist_arm(t: int) -> void:
	goalie_mode[t] = GOALIE_ASSISTED
	gm_up[t] = 0
	gm_down[t] = 0
	gm_end_l[t] = 0
	gm_end_r[t] = 0
	gm_ret[t] = 0

## release the goalie of team t into fully manual movement (deliberate override gesture complete)
func assist_manual(t: int) -> void:
	goalie_mode[t] = GOALIE_MANUAL
	gm_up[t] = 0
	gm_down[t] = 0
	gm_end_l[t] = 0
	gm_end_r[t] = 0
	gm_ret[t] = 0

## goalie movement dispatch for a human-controlled goalie: the assisted/manual mode
## machine (path following, overrides, smooth return); anything else keeps legacy movement
func _goalie_control(e: Entity, dir: int, u: int) -> void:
	if manual_goalie_on(e.team) and (e.flags & Entity.F_USER) != 0 and e.line_slot == 0:
		_assisted_goalie(e, dir & 0xf, u)
	else:
		apply_skating(e, dir, _manual_div(e, u))

## assisted crease/path mode (AIGoalie.goalie_arc_target geometry, no AI decisions): west-east is
## strictly the user's (LEFT/RIGHT accelerate laterally and stop at the segment ends, whose
## continued hold releases to manual); north-south follows held UP/DOWN and the arc depth
## under held directions. UP/DOWN holds move literally (existing physics) and release to
## manual after ASSIST_HOLD steps. No directional input holds position: no puck tracking
## and no crease return while inside the fixed home box around the own goal (the stop key
## still brakes first); outside that box it glides back like MANUAL return. Fully manual
## mode keeps legacy free movement; releasing all directions (8) glides back to the nearest
## segment point at AI pace and re-enters assisted on arrival (no teleports).
func _assisted_goalie(e: Entity, d: int, u: int) -> void:
	var t := e.team
	var tgt := AIGoalie.goalie_arc_target(self, e)
	var lo := tgt.x - ASSISTED_HALF
	var hi := tgt.x + ASSISTED_HALF
	if goalie_mode[t] == GOALIE_MANUAL:
		if d == 8:
			# no input: glide back only when actually off the path (near it, keep the
			# legacy idle stand so settles/brakes never flip modes by themselves; the
			# flip happens on arrival from a glide, tracked by gm_ret)
			var tx := clampi(e.xi, lo, hi)
			var ret := _goalie_return_target(e, tx, tgt.y)
			var dx := ret.x - e.xi
			var dy := ret.y - e.yi
			if not _behind_goal_line(e) \
					and absi(dx) <= ASSIST_RETURN_DEAD and absi(dy) <= ASSIST_RETURN_DEAD:
				if gm_ret[t] != 0:
					assist_arm(t)
				else:
					apply_skating(e, d, _manual_div(e, u))
			else:
				gm_ret[t] = 1
				AIGoalie.goalie_move_dir(self, e, Tables.direction8(dx, dy))
		else:
			gm_ret[t] = 0
			apply_skating(e, d, _manual_div(e, u))
		return
	# Behind the net (and just before rounding a post toward it) is loose-puck
	# territory: free, immediate movement instead of the crease segment and its
	# ASSIST_HOLD breakout timer. Releasing the input still takes the return path.
	if _behind_net_access(e, d):
		gm_up[t] = 0
		gm_down[t] = 0
		gm_end_l[t] = 0
		gm_end_r[t] = 0
		gm_ret[t] = 0
		apply_skating(e, d, _manual_div(e, u))
		return
	AIGoalie.goalie_face_puck(self, e)
	# assisted lateral velocity exists only while the input sustains it: ground friction
	# alone takes ~100 steps to kill it, so without this a short tap would keep gliding
	# off the path long after release. Depth keeps AI-tracking below regardless (held
	# directions only). No input (8) and stop (9) manage velocity in the fallthrough.
	var want_rx := d == 2 or d == 1 or d == 3
	var want_lx := d == 6 or d == 5 or d == 7
	if d != 8 and d != 9:
		if not want_rx and e.vx > 0:
			e.vx = 0
		if not want_lx and e.vx < 0:
			e.vx = 0
	if d == 0 or d == 4:
		apply_skating(e, d, _manual_div(e, u))
		if d == 0:
			gm_up[t] += 1
			gm_down[t] = 0
		else:
			gm_down[t] += 1
			gm_up[t] = 0
		gm_end_l[t] = 0
		gm_end_r[t] = 0
		if gm_up[t] >= ASSIST_HOLD or gm_down[t] >= ASSIST_HOLD:
			assist_manual(t)
		return
	if d == 2 or d == 6:
		gm_up[t] = 0
		gm_down[t] = 0
		if d == 2:
			gm_end_l[t] = 0
			if e.xi >= hi - ASSIST_DEAD:
				if e.vx > 0:
					e.vx = 0
				gm_end_r[t] += 1
			else:
				gm_end_r[t] = 0
				skating_accelerate(e, 2)
		else:
			gm_end_r[t] = 0
			if e.xi <= lo + ASSIST_DEAD:
				if e.vx < 0:
					e.vx = 0
				gm_end_l[t] += 1
			else:
				gm_end_l[t] = 0
				skating_accelerate(e, 6)
		_assist_depth(e, tgt.y)
		if gm_end_l[t] >= ASSIST_HOLD or gm_end_r[t] >= ASSIST_HOLD:
			assist_manual(t)
		return
	if d == 1 or d == 3 or d == 5 or d == 7:
		gm_up[t] = 0
		gm_down[t] = 0
		gm_end_l[t] = 0
		gm_end_r[t] = 0
		if d == 1 or d == 3:
			# rightward diagonals obey the right end too, without any timer
			if e.xi < hi - ASSIST_DEAD:
				skating_accelerate(e, 2)
			elif e.vx > 0:
				e.vx = 0
		else:
			if e.xi > lo + ASSIST_DEAD:
				skating_accelerate(e, 6)
			elif e.vx < 0:
				e.vx = 0
		_assist_depth(e, tgt.y)
		return
	# No directional input: hold position. No puck tracking and no crease return
	# while inside the allowed boundary (the stop key is an explicit input, so
	# it brakes first); outside the boundary glide back like MANUAL return.
	# Residual velocity is killed on arrival inside so release stops exactly
	# (ground friction alone takes ~100 steps to do it); the override timers
	# restart on the next input.
	if d == 9:
		brake(e)
	gm_up[t] = 0
	gm_down[t] = 0
	gm_end_l[t] = 0
	gm_end_r[t] = 0
	if _assist_inside_crease(e):
		if e.vx != 0:
			e.vx = 0
		if e.vy != 0:
			e.vy = 0
		apply_skating(e, 8, _manual_div(e, u))
	else:
		var tx := clampi(e.xi, lo, hi)
		var ret := _goalie_return_target(e, tx, tgt.y)
		AIGoalie.goalie_move_dir(self, e, Tables.direction8(ret.x - e.xi, ret.y - e.yi))

## no-input stationary box: fixed rink geometry around the own goal (mirrored
## for both nets). Inside it the assisted goalie holds position with no input;
## outside it (dives, behind-net returns and other displacements can strand it
## there) it glides home on the next no-input step. The box stops at the goal
## line so releasing behind the net starts the return instead of holding there.
func _assist_inside_crease(e: Entity) -> bool:
	var s := -1 if e.yi < 0 else 1
	return absi(e.xi) <= GOALIE_HOME_HALF_X \
		and e.yi * s >= 0xe8 - GOALIE_HOME_OUT \
		and e.yi * s <= 0xe8

## behind the own goal line (mirrored for both nets)
func _behind_goal_line(e: Entity) -> bool:
	return absi(e.yi) > GOAL_LINE_Y

## the input points toward the own goal (straight or diagonal)
func _toward_own_goal(e: Entity, d: int) -> bool:
	var own := 4 if e.yi < 0 else 0
	return d >= 0 and d < 8 and ((d - own + 1) & 7) < 3

## Special behind-net movement region: any direction once behind the line, or
## the approach from a post just in front of it. This is what bypasses the
## ordinary ASSIST_HOLD crease breakout for loose pucks around the net.
func _behind_net_access(e: Entity, d: int) -> bool:
	if d >= 8:
		return false
	if _behind_goal_line(e):
		return true
	return absi(e.yi) >= GOAL_LINE_Y - BEHIND_NET_MARGIN \
		and absi(e.xi) >= 0x14 and _toward_own_goal(e, d)

## Return target for the automatic glide: direct in front of the goal, but a
## behind-net goalie first clears the net sideways and then comes out round the
## post instead of pushing into the goal frame.
func _goalie_return_target(e: Entity, tx: int, ty: int) -> Vector2i:
	if not _behind_goal_line(e):
		return Vector2i(tx, ty)
	var side := -1 if e.xi < 0 else 1
	if absi(e.xi) < BEHIND_NET_CLEAR_X:
		return Vector2i(side * BEHIND_NET_CLEAR_X, e.yi)
	# the arc target may itself sit behind the goal with the puck there; the return
	# must still come out in front, round the post
	var front := (GOAL_LINE_Y - 0x14) * (-1 if e.yi < 0 else 1)
	return Vector2i(side * BEHIND_NET_CLEAR_X, front)

## assisted north-south: steer toward the arc depth, deadbanded (AI-driven, human-free)
func _assist_depth(e: Entity, ty: int) -> void:
	var dy := ty - e.yi
	if dy > ASSIST_DEAD:
		skating_accelerate(e, 0)
	elif dy < -ASSIST_DEAD:
		skating_accelerate(e, 4)

## Short-tap release inside the line-change prompt (Genesis-logical A = 0x40, NHL94 style).
## The prompt opens on the press edge (unchanged); releasing an armed hold before DUMP_HOLD
## steps cancels it without changing lines and dumps the puck instead (PuckLogic.dump_puck,
## the NHL94 Pass_LaunchSaucerPass path). A hold that reaches DUMP_HOLD, or was tainted by a
## stoppage/blocked/penalty state mid-hold (a_hold < 0), never dumps: an untainted long hold
## falls through to the existing selector, whose release path (Lines.line_change_bench_step)
## then selects the displayed line exactly once, while a tainted one still cancels. Prompts
## never armed by this entity (stoppage prompts, F1-F4 flows) keep the original
## release-selects behavior. Returns true when a tap release was consumed.
## No dump fires on the press, while held, without the puck, blocked, or on penalty shots.
func _prompt_tap_release(e: Entity, u: int) -> bool:
	if (buttons_changed & 0x40) == 0 or (scratch_a & 0x40) != 0:
		return false
	if a_slot[u] != e.slot or a_hold[u] == 0 or a_hold[u] >= DUMP_HOLD:
		return false
	# a hold tainted by a stoppage/blocked/penalty state mid-hold (a_hold < 0) cancels like a
	# short one but never dumps; only an untainted short hold dumps.
	var dump: bool = a_hold[u] > 0
	a_hold[u] = 0
	a_slot[u] = -1
	# cancel the prompt without taking the offered line
	e.flags2 &= ~Entity.F2_LINE_CHANGE
	var team := team_of(e)
	team.flags &= ~Team.FL_LINE_CHANGE_UI
	team.line_change_ui = false
	var tt := 1 if e.flags & Entity.F_PLAYER2 else 0
	lc_show[tt] = 0
	if dump and Entity.to_s8(puck_carrier) == e.slot and not controls_blocked \
			and not play_stopped and not penalty_shot:
		PuckLogic.dump_puck(self, e)
	return true

## dump-only A tap while line changes are off (no prompt exists then): arms on a
## live carrier's PURE A press (no B/C edge on the same step, no pending B/C
## gesture: those belong to a pass/shot context), counts the hold, and dumps the
## puck on a short untainted release. A B/C press edge mid-hold taints it, like a
## stoppage taint: the release disarms quietly instead of dumping. Mirrors
## _prompt_tap_release without touching any line-change UI or selection.
func _dump_tap_step(e: Entity, u: int) -> bool:
	if (scratch_a & 0x40) != 0:
		if a_slot[u] != e.slot:
			if (scratch_b & 0x70) == 0x40 and not bc_active[u] and not play_stopped \
					and not controls_blocked and not penalty_shot and penalty_shot_phase == 0:
				a_slot[u] = e.slot
				a_hold[u] = 1
			return false
		if (scratch_b & 0x30) != 0:
			a_hold[u] = -1
		elif play_stopped or controls_blocked or penalty_shot or penalty_shot_phase != 0:
			a_hold[u] = -1
		elif a_hold[u] >= 0 and a_hold[u] < DUMP_HOLD:
			a_hold[u] += 1
		return false
	if (buttons_changed & 0x40) == 0 or a_slot[u] != e.slot:
		return false
	var dump: bool = a_hold[u] > 0 and a_hold[u] < DUMP_HOLD
	a_hold[u] = 0
	a_slot[u] = -1
	skate_hold[u] = 0
	skate_slot[u] = -1
	skate_dir[u] = 8
	if dump and Entity.to_s8(puck_carrier) == e.slot and not controls_blocked \
			and not play_stopped and not penalty_shot:
		PuckLogic.dump_puck(self, e)
	return true

## Directional drop pass: B released with UP/DOWN alone while skating the opposite
## way leaves the puck a short step behind (PuckLogic.drop_pass) instead of the
## normal pass. Release-timed: only the release-step direction matters, never the
## press-step one. Coordinates: +y is the top of the rink (screen sy = 320 - yi,
## UP input is dir 0 = +y, DOWN is dir 4 = -y), so moving up (vy > 0) drops DOWN
## and moving down (vy < 0) drops UP. Any other direction (including diagonals,
## none/stop, or LEFT/RIGHT combinations, which never encode as 0/4), zero vertical
## velocity, stoppages/blocks, goalie carriers, and the opt-in B/C machine (which
## never arms action_pass) all fall through to the legacy pass below. Requires the
## armed legacy pass (action_pass) so a B press without the puck (switch/lunge)
## can never drop, and losing possession before release keeps the legacy path.
## The travel direction is the gesture's: the release-frame velocity, the
## velocity latched at the B press (drop_arm_vy), or — stopped after traveling —
## the carrier's facing with travel evidence. A long unsteerable B-hold glide
## can coast into the boards and bounce, flipping the release-frame sign, and a
## long pre-press glide can read zero at the press already; the latch and the
## facing (which board bounces, jolts and friction never turn) keep the
## gesture's original travel direction. Either velocity sign alone qualifies
## (no dominance requirement).
## Returns true when the drop fired (the caller must not also run pass_button).
func _try_drop_pass(e: Entity) -> bool:
	if not action_pass:
		return false
	var t := e.team
	if t < 0 or t > 1:
		return false
	if not opt_drop_pass[t]:
		return false   # drop pass disabled for this team
	if (buttons_changed & 0x10) == 0 or (scratch_a & 0x10) != 0:
		return false   # not a B release edge (press, hold, or no change)
	if e.line_slot == 0:
		return false
	if play_stopped or controls_blocked:
		return false
	var dir := scratch_a & 0xf
	if not _drop_eligible(e, dir):
		drop_dbg("DROPDBG release slot=%d sample=0x%x dir=%d vy=%d arm_vy=%d arm_yi=%d facing=%d -> normal pass (conditions unmet)" % [e.slot, scratch_a & 0xff, dir, e.vy, drop_arm_vy, drop_arm_yi, e.facing])
		return false
	drop_dbg("DROPDBG release slot=%d sample=0x%x dir=%d vy=%d arm_vy=%d arm_yi=%d facing=%d -> DROP" % [e.slot, scratch_a & 0xff, dir, e.vy, drop_arm_vy, drop_arm_yi, e.facing])
	PuckLogic.drop_pass(self, e, dir)
	return true

## drop eligibility for a release/hold direction, shared by the B-release check
## and the mid-hold wait in pass_button (both must agree, so a waited aim always
## resolves at release). dir must be UP/DOWN alone; travel must be opposite:
## release-frame velocity, B-press velocity, or facing (exact opposite only)
## with travel evidence. A nonzero same-way release-frame velocity always wins
## (ground truth of motion now); facing never overrides it. Never-moved
## skaters (zero velocities, undisplaced) always fall through to normal.
func _drop_eligible(e: Entity, dir: int) -> bool:
	if dir != 0 and dir != 4:
		return false
	if _drop_is_opposite(e.vy, dir):
		return true
	if _drop_is_opposite(drop_arm_vy, dir):
		return true
	if e.vy != 0:
		return false
	if e.facing != (4 if dir == 0 else 0):
		return false
	if drop_arm_vy == 0 and e.yi == drop_arm_yi:
		return false
	return true

## drop-eligible travel for a release/hold direction: strictly opposite vertical
## sign (dir 0 UP needs vy < 0, dir 4 DOWN needs vy > 0). Zero never qualifies.
static func _drop_is_opposite(vy: int, dir: int) -> bool:
	if dir == 0:
		return vy < 0
	if dir == 4:
		return vy > 0
	return false

## Drop-pass input diagnostic for the next manual test (NHL_DROP_DEBUG=1):
## edge-triggered trace of the B/down/up/release gesture for user carriers.
## Prints to stdout and appends to user://drop_debug.log (path printed once).
## Off by default: zero output and no gameplay effect otherwise.
static func drop_dbg(msg: String) -> void:
	if OS.get_environment("NHL_DROP_DEBUG") != "1":
		return
	print(msg)
	var f := FileAccess.open("user://drop_debug.log", FileAccess.READ_WRITE)
	if f == null:
		f = FileAccess.open("user://drop_debug.log", FileAccess.WRITE)
		if f == null:
			return
		print("DROPDBG log: " + OS.get_user_data_dir() + "/drop_debug.log")
		f.store_string("# drop-pass input trace (NHL_DROP_DEBUG=1)\n")
	else:
		f.seek_end()
	f.store_string(msg + "\n")

## NHL94-style release-ordered B/C puck actions (opt_bc_release, skater carriers only;
## goalies keep legacy B/C). Returns true when this step belongs to the pending/armed
## gesture (the caller skips the legacy B/C/A lines, which cannot arm or fire then).
## B = pass, C = shot; nothing executes on press. Every B/C release edge refreshes the
## last-release candidate; the final release (neither held) executes it, unless A
## cancelled (latched by an A press while pending, or held at the final release).
## While pending, directional input only aims (pending_dir): it never skates, turns,
## or brakes the carrier, who glides on the existing friction. An A press with no
## pending falls through to the legacy dump/line-change path; a
## same-step A+C chord (no B) yields to it the way the legacy line order does, while a
## same-step A press loses to an armed B/C gesture. Simultaneous B+C releases tiebreak
## to the shot; a same-step A press wins over any release (cancel is the safe action).
## When pass wins at the final release, the directional drop pass takes it first
## if it qualifies (held UP/DOWN-alone release direction against the gesture's
## travel: release-frame or B-press velocity, facing with travel evidence);
## otherwise the ordinary pass. Shot wins and cancellation are untouched.
func _bc_carrier(e: Entity, u: int) -> bool:
	var b_down := (scratch_a & 0x10) != 0
	var c_down := (scratch_a & 0x20) != 0
	var shot_hes := bool(opt_shot_hesitation[e.team])
	var pass_hes := bool(opt_pass_hesitation[e.team])
	if not bc_active[u]:
		if (scratch_b & 0x10) == 0 and (scratch_b & 0x20) == 0:
			return false   # neither B nor C pressed this frame
		if (scratch_b & 0x40) != 0 and (scratch_b & 0x10) == 0:
			return false   # A+C chord with no B: legacy A line order wins
		if play_stopped or controls_blocked:
			return false   # let the legacy lines handle blocked play as before
		# only arm hesitation for a button whose setting is on
		var arm_b := b_down and pass_hes
		var arm_c := c_down and shot_hes
		if not arm_b and not arm_c:
			return false   # neither pressed button has hesitation on; legacy path handles it
		bc_active[u] = true
		bc_last[u] = BC_NONE
		bc_cancel[u] = false
		bc_slot[u] = e.slot
		pending_dir = e.facing & 7
		shot_power = 0xf
		b_hold[u] = 0
		b_slot[u] = -1   # the B switch machine must not fire for carrier gestures
		drop_arm_vy = e.vy
		drop_arm_yi = e.yi
		drop_dbg("DROPDBG bc-arm slot=%d sample=0x%x vy=%d yi=%d facing=%d (shot hesitation=%d pass hesitation=%d)" % [e.slot, scratch_a & 0xff, e.vy, e.yi, e.facing, int(shot_hes), int(pass_hes)])
		if c_down and shot_hes and e.anim != Anim.SHOT_FOREHAND and e.anim != Anim.SHOT_BACKHAND:
			_bc_shot_pose(e)
		return true
	# pending: an A press latches cancellation (the line prompt stays shut)
	if (scratch_b & 0x40) != 0:
		bc_cancel[u] = true
	if (buttons_changed & 0x10) != 0 and not b_down:
		bc_last[u] = BC_PASS
		drop_dbg("DROPDBG bc-edge slot=%d B-release -> candidate PASS" % e.slot)
	if (buttons_changed & 0x20) != 0 and not c_down:
		bc_last[u] = BC_SHOT
		drop_dbg("DROPDBG bc-edge slot=%d C-release -> candidate SHOT" % e.slot)
	if not b_down and not c_down:
		var cancel: bool = bc_cancel[u] or (scratch_a & 0x40) != 0
		var last: int = bc_last[u]
		if not cancel and last == BC_SHOT:
			if e.anim != Anim.SHOT_FOREHAND and e.anim != Anim.SHOT_BACKHAND:
				_bc_shot_pose(e)
			# release from the contact frame so the follow-through plays out
			e.anim_pos = 0xe
			e.frame_wait = 0
		bc_active[u] = false
		bc_last[u] = BC_NONE
		bc_cancel[u] = false
		bc_slot[u] = -1
		if not cancel:
			if last == BC_PASS:
				# Drop pass wins here too when it qualifies: the held release
				# direction against the gesture's travel (release-frame or
				# B-press velocity, facing with travel evidence). Otherwise
				# the ordinary pass below, arbitration untouched.
				var rdir := scratch_a & 0xf
				if opt_drop_pass[e.team] and _drop_eligible(e, rdir):
					drop_dbg("DROPDBG bc-final slot=%d last=PASS dir=%d vy=%d arm_vy=%d arm_yi=%d facing=%d -> DROP" % [e.slot, rdir, e.vy, drop_arm_vy, drop_arm_yi, e.facing])
					PuckLogic.drop_pass(self, e, rdir)
				else:
					drop_dbg("DROPDBG bc-final slot=%d last=PASS dir=%d vy=%d arm_vy=%d arm_yi=%d facing=%d -> ordinary PASS" % [e.slot, rdir, e.vy, drop_arm_vy, drop_arm_yi, e.facing])
					PuckLogic.do_pass(self, e)
					if e.anim == BC_PASS_FOREHAND or e.anim == BC_PASS_BACKHAND:
						e.anim_pos = BC_PASS_HOLD   # resume from the held middle frame
			elif last == BC_SHOT:
				drop_dbg("DROPDBG bc-final slot=%d last=SHOT -> ordinary SHOT" % e.slot)
				PuckLogic.do_shot(self, e)
		else:
			_bc_neutral_pose(e)
			apply_skating(e, scratch_a, _manual_div(e, u))
		return true
	if (scratch_a & 8) == 0:
		pending_dir = scratch_a & 7
	if c_down and shot_power < 0x1f:
		shot_power = Entity.to_s16(shot_power + 1)
	# establish the held pose (transitions only: a showing pose is never restarted)
	# and pause it at its hold frame. No skating here: the direction nibble only
	# feeds pending_dir above, so the carrier holds facing and glides on friction.
	if c_down:
		if e.anim != Anim.SHOT_FOREHAND and e.anim != Anim.SHOT_BACKHAND:
			_bc_shot_pose(e)
		elif e.anim_pos >= BC_SHOT_HOLD:
			e.anim_hold = 1
	elif b_down:
		if e.anim != BC_PASS_FOREHAND and e.anim != BC_PASS_BACKHAND:
			_bc_pass_pose(e)
		elif e.anim_pos >= BC_PASS_HOLD:
			e.anim_hold = 1
	return true

## begin the shot wind-up display (start_shot without arming legacy action_shot and
## without touching the scratch words, whose control byte the skater still needs)
func _bc_shot_pose(e: Entity) -> void:
	var target_y := 0xf0 if (e.flags & Entity.F_ATTACK_UP) else -0xf0
	var dir := Tables.direction8(Sim._s16(-e.xi), Sim._s16(target_y - e.yi))
	Anim.set_animation(e, Anim.SHOT_BACKHAND if PuckLogic.shot_is_backhand(e, dir) else Anim.SHOT_FOREHAND)

## begin the pass wind-up display: the same release art do_pass will use, aimed by the
## pending direction (never the shot stick-up pose, which stays reserved for C)
func _bc_pass_pose(e: Entity) -> void:
	Anim.set_animation(e, BC_PASS_BACKHAND if PuckLogic.shot_is_backhand(e, pending_dir) else BC_PASS_FOREHAND)

## restore the neutral skating pose, unless it already shows (never a fired animation)
func _bc_neutral_pose(e: Entity) -> void:
	if e.anim == Anim.SHOT_FOREHAND or e.anim == Anim.SHOT_BACKHAND \
			or e.anim == BC_PASS_FOREHAND or e.anim == BC_PASS_BACKHAND:
		Anim.set_animation(e, Anim.GLIDE_BACK if (e.flags & Entity.F_BACKWARDS) else Anim.GLIDE)

## discard a pending B/C gesture (execution, cancellation, or invalidation): the wind-up
## display, if any, is restored to the neutral skating pose, never a fired animation
func _bc_clear(e: Entity, u: int) -> void:
	bc_active[u] = false
	bc_last[u] = BC_NONE
	bc_cancel[u] = false
	bc_slot[u] = -1
	_bc_neutral_pose(e)

## the one timer of control_player: the user takes over the team mate the pass goes to (not
## another user's, nor one who cannot be selected); he shoots as soon as it arrives
func _take_one_timer(e: Entity, pt: Entity) -> bool:
	if (e.slot < 6) != (pt.slot < 6) or (pt.flags & Entity.F_USER) or (pt.flags2 & Entity.F2_UNSELECTABLE):
		return false
	# locked users keep their man: no automatic one-timer takeover either
	var ut := -1
	if e.slot == user1_slot:
		ut = user1_team - 1
	elif e.slot == user2_slot:
		ut = user2_team - 1
	if ut >= 0 and opt_pos_lock[ut] != LOCK_FREE and is_user_team(ut):
		return false
	if e.slot == user1_slot:
		if pt.slot != user1_slot:
			user1_slot = find_switch_target(pt.slot, user1_slot)
	elif pt.slot != user2_slot:
		user2_slot = find_switch_target(pt.slot, user2_slot)
	one_timer = true
	return true

## faceoff_control (0x4ff0d): at the dot the users time the drop: the direction they hold is kept
## for faceoff_resolve (the attacking-up side's in the second word); A commits: too early (before
## 0x11 steps of the countdown are left) he swings and misses
func faceoff_control(e: Entity) -> void:
	if e.state() != Entity.State.FACEOFF:
		return
	if e.flags & Entity.F_ATTACK_UP:
		faceoff_dir[1] = Entity.to_s16(scratch_a)
	else:
		faceoff_dir[0] = Entity.to_s16(scratch_a)
	if e.flags2 & Entity.F2_TURNING:
		return
	if (scratch_b & 0x10) == 0:
		e.timer_b = Entity.to_s16(e.timer_b - 1)
		if e.timer_b < 0:
			Anim.set_animation(e, 0x7f1)
		return
	e.flags2 |= Entity.F2_TURNING
	if faceoff_timer < 0x11:
		e.flags |= Entity.F_BUSY
		Anim.set_animation(e, 0x7dd)
	else:
		Anim.set_animation(e, 0xd05)
	e.timer_b = -1

func apply_skating(e: Entity, dir: int, manual_div: int = 1) -> void:
	if e.line_slot == 0:
		goalie_move(e, dir, manual_div)
		return
	dir &= 0xf
	# animation without movement input: glide (one frame per direction)
	var idle_anim := Anim.GLIDE
	if e.flags & Entity.F_BACKWARDS:
		idle_anim = Anim.GLIDE_BACK
	elif e.slot == Entity.Slot.REFEREE:
		idle_anim = Anim.REF_GLIDE_ARM if ref_arm_up() else Anim.REF_GLIDE
	if dir >= 8:
		if dir == 9 and (e.vx != 0 or e.vy != 0):
			stop_skating(e)
			return
		# an X-ready skater holds the one-timer wind-up while idle; striding
		# below takes over normally once he moves
		if (e.flags2 & Entity.F2_TURNING) == 0 and not _x_pose_holds(e):
			Anim.set_animation(e, idle_anim)
		return
	# skating backwards: a defender facing the carrier keeps his facing and skates away
	if puck_carrier != e.slot:
		var dx := puck.xi - e.xi
		var dy := puck.yi + (puck.vy >> 8) - e.yi
		var d := dir
		var py := e.yi
		if (e.flags & Entity.F_ATTACK_UP) == 0:
			dx = -dx
			dy = -dy
			py = -py
			d ^= 4
		var toward_puck := Tables.direction8(dx, dy)
		var cond_a := (e.flags & Entity.F_BACKWARDS) != 0 or (py < 0 and d == 4 and ((toward_puck + 1) & 7) < 3)
		var cond_b := (e.flags & Entity.F_BACKWARDS) == 0 or ((((d - 3) & 7) < 3) and ((toward_puck + 2) & 7) < 5)
		if cond_a and cond_b:
			if (e.flags & Entity.F_BACKWARDS) == 0 and e.slot != Entity.Slot.REFEREE and not play_stopped:
				var moving := (e.vx != 0 or e.vy != 0)
				var vdir := Tables.direction8(e.vx, e.vy)
				if not moving or ((vdir - dir + 1) & 7) < 3:
					e.flags |= Entity.F_BACKWARDS
		else:
			e.flags &= ~Entity.F_BACKWARDS
	else:
		e.flags &= ~Entity.F_BACKWARDS
	var turn := (dir - e.facing) & 7
	var tt := Tables.turn_table[turn]
	if tt != 0:
		var sp := (e.vx * e.vx + e.vy * e.vy) >> 16
		var rate := 0x300 - sp
		if rate < 0x180:
			rate = 0x180
		var dh := rate * tt
		if e.flags & Entity.F_BACKWARDS:
			dh = -dh
		e.heading += dh
		e.heading &= 0x7ffff
		if sp > 0x14:
			var right := ((e.flags4 & Entity.F4_MIRROR) != 0) == (tt < 0)
			if e.slot == Entity.Slot.REFEREE:
				if ref_arm_up():
					Anim.set_animation(e, Anim.REF_TURN_R_ARM if right else Anim.REF_TURN_L_ARM)
				else:
					Anim.set_animation(e, Anim.REF_TURN_R if right else Anim.REF_TURN_L)
			else:
				Anim.set_animation(e, Anim.TURN_R if right else Anim.TURN_L)
			e.flags2 |= Entity.F2_TURNING
		else:
			Anim.set_animation(e, idle_anim)
		if sp > 2:
			var accel_dir := e.facing ^ 4 if (e.flags & Entity.F_BACKWARDS) else e.facing
			skating_accelerate(e, accel_dir, manual_div)
		return
	skating_turn(e, turn, manual_div)

## skating_turn (0x5f98a): turn is the input direction relative to the facing (0 or 4 here, the
## other turns steer in apply_skating). Facing the input (or facing away from it when skating
## backwards) the skater accelerates; otherwise he brakes while still moving towards his facing
## and then turns around one step at a time.
func skating_turn(e: Entity, turn: int, accel_div: int = 1) -> void:
	var back := (e.flags & Entity.F_BACKWARDS) != 0
	var k := 2
	if back:
		turn ^= 4
		k = 6
	if turn != 0:
		var vdir := Tables.direction8(e.vx, e.vy)     # 8 when standing
		scratch_a = vdir
		if (vdir & 8) == 0:
			scratch_a = (vdir - (heading_word(e)) + k) & 7
			if scratch_a < 4:
				stop_skating(e)
				return
		if (e.flags4 & Entity.F4_MIRROR) == 0:
			e.facing = e.facing + 1
		else:
			e.facing = e.facing - 1
		var g := Anim.GLIDE
		if back:
			g = Anim.GLIDE_BACK
		elif e.slot == Entity.Slot.REFEREE:
			g = Anim.REF_GLIDE_ARM if ref_arm_up() else Anim.REF_GLIDE
		Anim.set_animation(e, g)
		return
	var a := Anim.SKATE
	if back:
		a = Anim.SKATE_BACK
	elif e.slot == Entity.Slot.REFEREE:
		a = Anim.REF_SKATE_ARM if ref_arm_up() else Anim.REF_SKATE
	elif puck_carrier == e.slot:
		a = Anim.SKATE_CARRIER
	elif e.flags2 & Entity.F2_HOOKED:
		a = Anim.SKATE_HOOKED
	if (e.flags2 & Entity.F2_TURNING) == 0:
		Anim.set_animation(e, a)
	skating_accelerate(e, e.facing ^ 4 if back else e.facing, accel_div)

## the referee raises his arm: the whistle, or during play a delayed call or the offside warning
func ref_arm_up() -> bool:
	return whistle_timer != 0 or (not play_stopped and (offside_warning or delayed_call))

## the word +0x36: the high word of the heading
static func heading_word(e: Entity) -> int:
	return _s16(e.heading >> 16)

func skating_accelerate(e: Entity, dir: int, accel_div: int = 1) -> void:
	var is_mg := manual_goalie_on(e.team) and e.line_slot == 0
	var skill: int
	if is_mg:
		# Manual goalies bypass the Speed setting mapping: use raw rating.
		# Under Original and Fast, speed is ~80% of current Original; under
		# Faster, ~100% of current Original (never the excessive Faster boost).
		skill = e.speed_skill
		if MatchSettings.speed <= 1:
			skill = (skill * 4) / 5
	else:
		skill = MatchSettings.speed_effective(e.speed_skill)
	var k := skill + 0x30
	var v: Array = Tables.dir8_vectors[dir & 7]
	var ax := _div_trunc(v[0] * k, 64)
	var ay := _div_trunc(v[1] * k, 64)
	# no acceleration into the boards just touched (push_x/push_y hold the board normal)
	if e.push_y != 0 and ((e.push_y ^ ax) < 0):
		ax = 0
	if e.push_x != 0 and ((e.push_x ^ ay) >= 0):
		ay = 0
	var factor := skill + (0x20 - (e.weight >> 3))
	if e.line_slot == 0:
		factor += skill + 0x14
	var axf := (ax * factor) >> 5
	var ayf := (ay * factor) >> 5
	var burst := _goalie_burst_mult(e)
	var nvx: int
	var nvy: int
	if burst > 0:
		# fresh-input kick: a short, stronger step from rest; it ignores the tap
		# ramp, then the normal ramp takes over for the rest of the hold
		nvx = e.vx + axf * burst
		nvy = e.vy + ayf * burst
	else:
		# manual goalie ramp: gentler steps at first (same cap, reached later)
		nvx = e.vx + (axf / accel_div)
		nvy = e.vy + (ayf / accel_div)
	var sp2 := nvx * nvx + nvy * nvy
	scratch_a = _s16(nvx)
	scratch_b = _s16(nvy)
	var level: int
	if e.slot == Entity.Slot.REFEREE:
		# slower while the play is stopped away from the centre
		level = 0xc if (play_stopped and absi(e.yi) >= 0x74) else 0xf
	else:
		level = (e.stamina * e.energy) >> 12
	level = clampi(level, 0, 15)
	var limit := Tables.max_speed_sq[level]
	# Faster: raise the speed cap proportionally to the effective speed rating.
	# Manual goalies never receive the Faster cap boost.
	# Original and Fast manual goalies are scaled to ~80% speed
	# (limit × 16/25 ≈ 0.64 → speed × 0.8).
	if MatchSettings.speed == 2 and not is_mg:
		var eff := MatchSettings.speed_effective(e.speed_skill)
		limit = (limit * eff) / 8
	# Fast: intermediate speed-cap boost, below Faster but above Original.
	if MatchSettings.speed == 1 and not is_mg:
		var eff := MatchSettings.speed_effective(e.speed_skill)
		var boosted := (limit * eff) / 10
		if boosted > limit:
			limit = boosted
	if is_mg and MatchSettings.speed <= 1:
		limit = (limit * 16) / 25
	if e.flags2 & Entity.F2_HOOKED:
		limit >>= 3
	scratch_ac = limit & 0xffffffff
	if sp2 <= limit:
		e.vx = nvx
		e.vy = nvy
	# fatigue (end of skating_accelerate): now and then a skater loses 0x28 energy; a fresh one
	# (>= 0xc00 left) gets his endurance rating back
	if e.slot < 12 and opt_line_changes and not play_stopped and e.line_slot != 0:
		scratch_a = random(0x80)
		if scratch_a == 0:
			var en := _s16(e.energy - 0x28)
			if en < 0xc00:
				scratch_a = en
				e.energy = maxi(en, 0)
			else:
				scratch_a = mini(en + e.endurance, 0x1000)
				e.energy = maxi(scratch_a, 0)

func stop_skating(e: Entity) -> void:
	if absi(e.vx) > 0x1000 or absi(e.vy) > 0x1000:
		if (e.flags & Entity.F_BACKWARDS) == 0:
			e.flags2 |= Entity.F2_TURNING
			if e.slot == Entity.Slot.REFEREE:
				Anim.set_animation(e, Anim.REF_STOP_ARM if ref_arm_up() else Anim.REF_STOP)
			else:
				Anim.set_animation(e, Anim.STOP)
		elif e.slot == Entity.Slot.REFEREE:
			Anim.set_animation(e, Anim.REF_GLIDE_ARM if ref_arm_up() else Anim.REF_GLIDE)
		else:
			Anim.set_animation(e, Anim.GLIDE)
	brake(e)

func brake(e: Entity) -> void:
	var dec := MatchSettings.speed_effective(e.speed_skill) + 200
	if e.line_slot == 0:
		dec += MatchSettings.speed_effective(e.speed_skill) * 2
	if e.vx < 0:
		e.vx = mini(0, e.vx + dec)
	else:
		e.vx = maxi(0, e.vx - dec)
	if e.vy < 0:
		e.vy = mini(0, e.vy + dec)
	else:
		e.vy = maxi(0, e.vy - dec)

## goalie_move (0x5f8b2): the goalie turns in steps of one and always uses the goalie animations
func goalie_move(e: Entity, dir: int, manual_div: int = 1) -> void:
	dir &= 0xf
	if dir >= 8:
		if dir == 9 and (e.vx != 0 or e.vy != 0):
			brake(e)
			return
		if e.flags2 & Entity.F2_TURNING:
			return
		Anim.set_animation(e, 1)
		return
	# while he goes for the puck (GOALIE_GET_PUCK) he turns towards it, else towards the input;
	# one step a call, the shorter way (clockwise when it is behind him)
	var target_dir := dir
	if not play_stopped and puck_carrier != e.slot and e.state() == Entity.State.GOALIE_GET_PUCK:
		target_dir = e.puck_dir
	if target_dir != e.facing:
		e.facing = (e.facing + (1 if ((e.facing - target_dir) & 4) != 0 else -1)) & 7
	Anim.set_animation(e, Anim.GOALIE_IDLE)
	skating_accelerate(e, e.facing, manual_div)

## switch_to_nearest (0x59e69): the user takes the skater of his team nearest to where the puck
## is going (its position plus 1/256 of its velocity), not one who is busy, cannot be selected or is
## the other user's; when that is himself he lunges for the puck (lunge_for_puck). (A user without a
## team, 0, gets the away team's skaters, as in the original.)
func switch_to_nearest(e: Entity, player: int) -> void:
	var team_no := user2_team if player != 0 else user1_team
	var u := 1 if player != 0 else 0
	var t := team_no - 1
	if t >= 0 and t < 2 and opt_pos_lock[t] != LOCK_FREE and is_user_team(t):
		# locked: the formation slot or the selected identity, never the
		# nearest skater (B keeps the lock; unresolved clears control instead
		# of assigning an arbitrary teammate)
		var L := lock_resolve(t)
		var cur := user2_slot if u == 1 else user1_slot
		var other := user1_slot if u == 1 else user2_slot
		if L < 0:
			if cur != -1:
				if u == 1:
					user2_slot = find_switch_target(-1, user2_slot)
				else:
					user1_slot = find_switch_target(-1, user1_slot)
			return
		if L == other:
			# shared-team partner holds the resolution: nearest free skater
			L = nearest_free_skater(t, other)
			if L < 0:
				return
		if cur == L:
			PuckLogic.lunge_for_puck(self, e)
			return
		if u == 1:
			user2_slot = find_switch_target(L, user2_slot)
		else:
			user1_slot = find_switch_target(L, user1_slot)
		return
	var px := Entity.to_s16(puck.xi + (puck.vx >> 8))
	var py := Entity.to_s16(puck.yi + (puck.vy >> 8))
	var first := 0 if team_no == 1 else 6
	var other := user1_slot if player != 0 else user2_slot
	var best := e.slot
	var best_d := 0xffffffff
	for i in 6:
		var p := entities[first + i]
		if p.line_slot <= 0 or (p.flags2 & Entity.F2_UNSELECTABLE) or (p.flags & Entity.F_BUSY):
			continue
		var dx := px - p.xi
		var dy := py - p.yi
		var d := (dx * dx + dy * dy) & 0xffffffff
		if d > best_d or p.slot == other:
			continue
		best_d = d
		best = p.slot
	var cur := user2_slot if player != 0 else user1_slot
	if cur == best:
		PuckLogic.lunge_for_puck(self, e)
		return
	if player == 0:
		if best != user1_slot:
			user1_slot = find_switch_target(best, user1_slot)
	elif best != user2_slot:
		user2_slot = find_switch_target(best, user2_slot)

## find_switch_target (0x59fe1): moves the user flag from `cur` to `target`, returns the new slot
func find_switch_target(target: int, cur: int) -> int:
	if cur >= 0 and cur < 12:
		var c := entities[cur]
		if c.flags2 & Entity.F2_LINE_CHANGE:
			return cur
		c.flags = (c.flags & ~(Entity.F_USER | Entity.F_STATE_ENTERED)) | Entity.F_STATE_ENTERED
	if target >= 0 and target < 12:
		entities[target].flags |= Entity.F_USER
	return target

# --------------------------------------------------------------------------------------------
# movement and collisions (move_entity -> collide_boards -> collide_corner / collide_net ->
# bounce_off_boards; collide_neighbours -> collide_pair)
# --------------------------------------------------------------------------------------------

## move_entity (0x580f5): boards and nets for the body (then, when it did not bounce, for the stick
## of a player at the frame's offset), body contacts with the neighbours in the draw order, and the
## entity's new place in the draw order (sorted by y); after a contact that sent the puck in / an
## exchange of momentum (puck_in_net) the entity goes back to its last position instead
func move_entity(e: Entity) -> void:
	bounced = false
	puck_in_net = false
	var x := e.xi
	var y := e.yi
	if (e.flags & Entity.F_ARRIVED) == 0:
		collide_boards(e, e.xi, e.yi, e.half_w, e.half_h)
		if e.push_y == 0 and e.push_x == 0 and e.slot < 12:
			var o := Tables.frame_offset(e.frame, (e.flags4 & Entity.F4_MIRROR) != 0)
			collide_boards(e, _s16(e.xi + o.x), _s16(e.yi + o.y), 1, 1)
		collide_neighbours(e, x, y)
	if not puck_in_net:
		_draw_order_move(e.slot, y)
	elif e.anim < 0xf0f or e.anim > 0x1055:
		e.x = (e.prev_x & ~0xffff) | (e.x & 0xffff)
		e.y = (e.prev_y & ~0xffff) | (e.y & 0xffff)

## sort_draw_order (0x5dd6b): every entity's y as its key, bubble sorted (stable)
func sort_draw_order() -> void:
	for i in 17:
		draw_keys[i] = entities[i].yi
	var swapped := true
	while swapped:
		swapped = false
		for k in 16:
			var a := draw_list[k]
			var b := draw_list[k + 1]
			if draw_keys[b] < draw_keys[a]:
				draw_list[k] = b
				draw_list[k + 1] = a
				draw_pos[a] = k + 1
				draw_pos[b] = k
				swapped = true

## the end of move_entity: the entity moves up or down the draw order to its new y
func _draw_order_move(slot: int, y: int) -> void:
	var k := draw_pos[slot]
	while k != 16:
		var o := draw_list[k + 1]
		if y <= draw_keys[o]:
			break
		draw_list[k] = o
		draw_list[k + 1] = slot
		draw_pos[slot] += 1
		draw_pos[o] -= 1
		k += 1
	k = draw_pos[slot]
	while k != 0:
		var o := draw_list[k - 1]
		if draw_keys[o] <= y:
			break
		draw_list[k] = o
		draw_list[k - 1] = slot
		draw_pos[slot] -= 1
		draw_pos[o] += 1
		k -= 1
	draw_keys[slot] = y

## collide_boards (0x582c9): boards with rounded corners (radius 64); between the corners at the
## ends the nets are checked first. a, b (scratch_a / scratch_b) are the board's direction,
## (ny, -nx) * 256
func collide_boards(e: Entity, px: int, py: int, hw: int, hh: int) -> void:
	var w := RINK_HALF_W - hw
	var h := RINK_HALF_H - hh
	var cw := w - CORNER_RADIUS
	var ch := h - CORNER_RADIUS
	if py <= -ch or py >= ch:
		if px < -cw or px > cw:
			var dy := py - (-ch if py <= -ch else ch)
			var dx := px - (-cw if px < -cw else cw)
			scratch_b = _s16(dx)
			scratch_a = _s16(dy)
			# the original passes (dy, dx)
			var dist := _s16(approx_distance(dy, dx))
			scratch_b = _s16(-scratch_b)
			if dist > CORNER_RADIUS - 1:
				scratch_a = _s16((dy << 8) / dist)
				scratch_b = _s16((-dx << 8) / dist)
				collide_corner(e, scratch_a, scratch_b)
		else:
			collide_net(e, entities[Entity.Slot.NET_BOTTOM if py <= -ch else Entity.Slot.NET_TOP], px, py, hw, hh)
	# the boards: the normal (scratch_a, scratch_b) of the side hit
	var push := (e.push_x | e.push_y) & 0xffff
	if push != 0:
		scratch_a = _s16(push)
		return
	scratch_a = 0x100
	scratch_b = 0
	if py < h:
		scratch_a = -0x100
		if py > -h:
			scratch_a = 0
			scratch_b = -0x100
			if px < w:
				scratch_b = 0x100
				if px > -w:
					return
	collide_corner(e, scratch_a, scratch_b)

## a 32 bit signed value (the original's registers wrap)
static func _s32(v: int) -> int:
	v &= 0xffffffff
	return v - 0x100000000 if v >= 0x80000000 else v

static func _s16(v: int) -> int:
	v &= 0xffff
	return v - 0x10000 if v >= 0x8000 else v

## collide_corner (0x58b7f): a high puck at the boards goes out of play (over the glass behind the
## top net it hits the protective glass first), anything else bounces
func collide_corner(e: Entity, a: int, b: int) -> void:
	if e.slot == Entity.Slot.PUCK:
		var out := false
		if e.zi > 0x1d:
			out = true
		elif (e.zi & 0xffff) > 0x12:
			if e.yi < 0xf8:
				out = true
			elif absi(e.xi) > 0x27 and absi(e.xi) < 0x39 and e.vy > 3999 and last_touch_y > 0x25:
				# into the protective glass behind the net: the glass shakes (the shadow entity
				# plays animation 0x821 there)
				e.vy >>= 1
				Anim.set_animation(shadow, 0x821)
				shadow.x = ((-0x40 if e.xi < 0 else 0x3f) << 16) | (shadow.x & 0xffff)
				shadow.y = (0x10b << 16) | (shadow.y & 0xffff)
				play_sfx(0xae)
				add_crowd(0x4b0, 0x5dc)
				excitement += 0xf
				out = true
		if out:
			# over the glass: out of play, a new puck is dropped
			action_hold_camera = true
			e.flags |= Entity.F_ARRIVED
			if e.yi < 0:
				e.flags4 |= Entity.F4_FLIP_Y
			shadow.frame = -1
			if not play_stopped:
				Rules.queue_infraction(self, entities[maxi(0, last_touch_slot)], Rules.INF_FROZEN)
			Rules.end_penalty_shot(self)
			one_timer = false
			breakaway = false
			return
	bounce_off_boards(e, a, b)

## bounce_off_boards (0x587d3): the velocity in the board's frame, vn = -(a vy - b vx) / 256 (into
## the board when negative) and vt along it; a skater keeps a quarter of vn (at least 1000 back),
## the puck a quarter and loses 1/64 + 1/128 of vt, a hard puck jumps and spins. After a net frame
## (bounced) a skater does not cross the posts' line
func bounce_off_boards(e: Entity, a: int, b: int) -> void:
	scratch_a = _s16(a)
	scratch_b = _s16(b)
	e.push_x = a
	e.push_y = b
	var vn := -_s16((a * e.vy - e.vx * b) >> 8)
	var vt := _s16((b * e.vy + e.vx * a) >> 8)
	scratch_ac = (scratch_ac & ~0xffff) | (vn & 0xffff)
	if e.slot != Entity.Slot.PUCK:
		if vn > 1000:
			bounced = false
			return
		if vn < -0xfff and e.speed > 9 and not bounced:
			play_sfx(0xb1)
		vn >>= 2
		if vn > -0x385:
			vn = -1000
		scratch_ac = (scratch_ac & ~0xffff) | (vn & 0xffff)
		e.vx = _s16((a * vt - vn * b) >> 8)
		e.vy = _s16((vn * a + b * vt) >> 8)
		if bounced:
			var pxi := e.prev_x >> 16
			if (pxi < -0x17 and e.vx > 0) or (_s16(pxi) > 0x17 and e.vx < 0):
				e.vx = 0
				e.x = (e.prev_x & ~0xffff) | (e.x & 0xffff)
			var pyi := e.prev_y >> 16
			var sy := -0xec if pyi < 0 else 0xec
			if (pyi > sy + 10 and e.vy < 0) or (pyi < sy - 6 and e.vy > 0):
				e.vy = 0
				e.y = (e.prev_y & ~0xffff) | (e.y & 0xffff)
	else:
		shot_in_flight = false
		pass_target = -1
		if vn >= 0:
			bounced = false
			return
		vn >>= 2
		scratch_ac = (scratch_ac & ~0xffff) | (vn & 0xffff)
		if vn < -0x3ff:
			e.vz = _s16(-random(0x800))
			PuckLogic.puck_spin(self, e, a)
			if not bounced:
				var sfx := -1
				if (e.zi & 0xffff) < 0xb:
					if puck_carrier < 0:
						var hard := maxi(0, (vn >> 10) + 4)
						sfx = [0xad, 0x7b, 0x95][hard % 3]
				else:
					sfx = [0xaf, 0xa5, 0xa7][random(3)]
				if sfx >= 0:
					play_sfx(sfx)
		vt = _s16(vt - (vt >> 6) - (vt >> 7))
		e.vx = _s16((a * vt - vn * b) >> 8)
		e.vy = _s16((vt * b + a * vn) >> 8)
		if puck_carrier < 0 or absi(puck.yi) > 0xe8:
			Rules.end_penalty_shot(self)
		one_timer = false
		breakaway = false
	bounced = false
	if e.vz > 0:
		e.vz = 0

## collide_net (0x584aa): the puck against a net (hw, hh: the half size of the moving entity);
## players are pushed around it (collide_player_net). Coming down onto the roof the puck stays on
## top; else the goal line is crossed between the posts (the crossing point from the step's motion)
## a goal (score_goal) unless the puck comes from behind the net or hits a post, otherwise it
## bounces off the frame
func collide_net(e: Entity, net: Entity, px: int, py: int, hw: int, hh: int) -> void:
	if e.zi > 0xd:
		return      # over the net
	if e.slot != Entity.Slot.PUCK:
		collide_player_net(e, net, px, py, hw, hh)
		return
	var dx := _s16(px - net.xi)
	var w := hw + 0x10
	if dx > w or dx < -w:
		return
	var dy := _s16(py - net.yi)
	var h := hh + 2
	if dy > h or dy < -h:
		return
	if _s16(e.prev_z >> 16) >= 0xd:
		# it came down onto the roof of the net: it stays at its height and bounces up
		e.z = (e.prev_z & ~0xffff) | (e.z & 0xffff)
		if e.vz < 0:
			e.vz = _s16(-e.vz) >> 1
		return
	puck_in_net = true
	e.flags &= ~Entity.F_ATTACK_UP
	if puck_carrier >= 0:
		var c := entities[puck_carrier]
		puck_carrier = -1
		c.timer_c = 8
		var ty := puck.yi if (c.flags & Entity.F_ATTACK_UP) else -puck.yi
		if _s16(ty) < 0:
			e.flags |= Entity.F_ATTACK_UP
	var a := -0x100
	var b := 0
	var dyv := (e.y - e.prev_y) >> 8
	scratch_a = a
	scratch_b = _s16(dyv)
	if dyv != 0:
		var depth := -h
		if dyv > 0:
			a = 0x100
			depth = h
		depth = _s16(depth + dy)
		var dxv := _s16((e.x - e.prev_x) >> 8)
		var div := _s16(dyv)
		# where the step crossed the front of the net (an unsigned 16 bit quotient in the original)
		var q := _div_trunc(dxv * depth, div) if div != 0 else -1
		if q >= 0 and q < 0x10000:
			var cx := _s16(dx - q)
			if cx >= -w and cx <= w:
				if _s16(e.yi ^ a) >= 0:
					a = -a
					scratch_a = a
					scratch_b = 0
					if (e.flags & Entity.F_ATTACK_UP) == 0:
						if e.zi != 0xd and cx <= w - 1 and cx >= -(w - 1):
							Rules.score_goal(self, net)
							return
						# off the post / crossbar
						shot_in_flight = false
						if not play_stopped:
							add_crowd(500, 0x4b0)
							excitement += 0x28
						play_sfx(0xac)
						var r := random(0x1000)
						e.vy = -r if e.yi >= 0 else r
						scratch_a = e.vy
						e.vx = random(0x2000) - 0x1000
						e.vz = random(0x2000) - 0x1000
						PuckLogic.puck_spin(self, e, e.vy)
						Rules.end_penalty_shot(self)
						one_timer = false
						breakaway = false
						return
				bounced = true
				bounce_off_boards(e, a, b)
				return
	# off the side of the frame
	a = 0
	b = 0x100 if _s16(e.xi - (e.prev_x >> 16)) < 0 else -0x100
	bounced = true
	bounce_off_boards(e, a, b)

## collide_player_net (0x53ce5): a skater or the referee bumps into the net frame (an elliptic
## body); a skater going fast enough may knock the net off instead (net_push_off)
func collide_player_net(e: Entity, net: Entity, px: int, py: int, hw: int, hh: int) -> void:
	if e.slot >= 12 and e.slot != Entity.Slot.REFEREE:
		return
	var dy := _s16(py - net.yi)
	var dx := _s16(px - net.xi)
	if net.slot == Entity.Slot.NET_TOP:
		if hh + dy < -0x22:
			return
	elif dy - hh > 0x21:
		return
	if absi(dx) - hw >= 0x40:
		return
	scratch_a = _s16(-dy)
	scratch_b = dx
	var q := (dx * dx) >> 2
	if q > 0x100 or dy * dy * 2 + q > 0x100:
		return
	if e.slot != Entity.Slot.REFEREE and PuckLogic.net_push_off(self, e, net):
		return
	var dist := (approx_distance(dx, dy) + 1) & 0xffff
	var a := clampi(_s16(_div_trunc(-dy << 8, dist)), -0xff, 0xff)
	var b := clampi(_s16(_div_trunc(dx << 8, dist)), -0xff, 0xff)
	bounced = true
	bounce_off_boards(e, a, b)

## collide_neighbours (0x58ce2): the entities next to this one in the draw order, up to 16 apart in
## y (by the keys of their last moves), upwards then downwards
func collide_neighbours(e: Entity, x: int, y: int) -> void:
	if e.flags2 & Entity.F2_NO_COLLIDE:
		return
	if e.slot >= 12 and e.slot != Entity.Slot.REFEREE:
		return
	var k := draw_pos[e.slot]
	while k != 16:
		var o := draw_list[k + 1]
		var d := _s16(draw_keys[o] - y)
		if d > 0x10:
			break
		collide_pair(e, x, d, entities[o])
		k += 1
	k = draw_pos[e.slot]
	while k != 0:
		var o := draw_list[k - 1]
		var d := _s16(y - draw_keys[o])
		if d > 0x10:
			return
		collide_pair(e, x, d, entities[o])
		k -= 1

## collide_pair (0x58dc7): x is the mover's x before its move, dy the neighbour's key against its y.
## Closing in, opponents (or the referee) hit each other (the impact, a byte of the closing speed,
## at least 5, adds to both +0x18 words; goalie_collision, resolve_body_check); then unless the puck
## went in the momentum is exchanged along the contact by the weights, and team mates step around
## each other
func collide_pair(e: Entity, x: int, dyk: int, o: Entity) -> void:
	if (o.flags & Entity.F_ARRIVED) or (o.flags2 & Entity.F2_NO_COLLIDE):
		return
	if o.slot >= 12 and o.slot != Entity.Slot.REFEREE:
		return
	var dx := _s16(o.xi - x)
	if absi(dx) > 0x10:
		return
	scratch_a = _s16(dx * dx + dyk * dyk)
	if dx * dx + dyk * dyk > 0x100:
		return
	var rvx := _s16(e.vx - o.vx)
	var dxr := _s16(o.xi - e.xi)
	var dyr := _s16(o.yi - e.yi)
	var rvy := _s16(e.vy - o.vy)
	var closing := dyr * rvy + rvx * dxr
	scratch_b = _s16(closing)
	if closing < 0:
		return
	var strength := _s16(closing >> 4)
	scratch_b = strength
	if e.slot == Entity.Slot.REFEREE or o.slot == Entity.Slot.REFEREE or ((o.flags ^ e.flags) & Entity.F_PLAYER2) != 0:
		var s := ((closing >> 4) >> 8) & 0xff
		if s >= 0x80:
			s -= 0x100
		if s < 6:
			s = 5
		last_impact = s
		e.speed = _s16(e.speed + s)
		o.speed = _s16(o.speed + s)
		if (o.flags2 & Entity.F2_KNOCKED) == 0:
			o.hit_by = e.slot
		if (e.flags2 & Entity.F2_KNOCKED) == 0:
			e.hit_by = o.slot
		if s > 0x13 and (puck_carrier == e.slot or puck_carrier == o.slot):
			PuckLogic.crowd_reaction_sfx(self, 0)
		PuckLogic.goalie_collision(self, e, o)
		PuckLogic.resolve_body_check(self, e, o, s)
	if puck_in_net:
		return
	var tang := _s16((dyr * rvx - rvy * dxr) >> 4)
	var me := e.weight + 0x8c
	var total := _s16(o.weight + 0x8c + me)
	var give := _div_trunc(me * strength, total)
	scratch_a = _s16(give)
	scratch_b = _s16(give)
	e.vx = _s16(o.vx + _s16((give * dxr + tang * dyr) >> 4))
	e.vy = _s16(o.vy + _s16((give * dyr - tang * dxr) >> 4))
	o.vx = _s16(o.vx + _s16((dxr * give) >> 4))
	o.vy = _s16(o.vy + _s16((dyr * give) >> 4))
	puck_in_net = true   # byte_c90ba: the mover goes back to its last position
	if not play_stopped and ((o.flags ^ e.flags) & Entity.F_PLAYER2) == 0:
		# team mates step around each other
		var away := Tables.direction8(dxr, dyr)
		if (e.flags & Entity.F_USER) == 0:
			var want := Tables.direction8(_s16(e.target_x - e.xi), _s16(e.target_y - e.yi))
			if want == away or (e.vx == 0 and e.vy == 0 and away == e.facing):
				e.want_dir = (away + 2) & 7
				apply_skating(e, e.want_dir)
		if (o.flags & Entity.F_USER) == 0:
			var back := (away + 4) & 7
			var want_o := Tables.direction8(_s16(o.target_x - o.xi), _s16(o.target_y - o.yi))
			if want_o == back or (e.vx == 0 and e.vy == 0 and back == o.facing):
				o.want_dir = (back + 2) & 7
				apply_skating(o, o.want_dir)

# --------------------------------------------------------------------------------------------
# camera (update_camera 0x65d8d)
# --------------------------------------------------------------------------------------------

## update_camera (0x65d01): the camera (the view's centre) follows its target with a dead zone of
## 0xa up and down and 0x28 sideways, moving 1/16 (1/8 when the carrier skates fast towards the
## edge of the view) of the way per step, at most 2 (0x20 >> 4) while the play is stopped. The
## target: the carrier (or the loose puck) and a lead of up to 0x32 in his direction of play (the
## referee's when he has the puck); while the referee works a stoppage the referee, the side of his
## way the camera already is on, then the faceoff dot once he is close to it; nothing at 0:00 or
## while the camera is held. For the cup presentation (game_flags 0x80) it looks at the bench
## door (-100, 0xf).
func update_camera() -> void:
	var dzx := 0x28
	var dzy := 0xa
	var fast := false
	var ac := camera_target_y
	var b0 := camera_target_x
	var a: int
	var b := scratch_b
	if intermission_camera:
		camera_target_x = -100
		b0 = -100
		camera_target_y = 0xf
		ac = 0xf
		a = _s16(0xf - camera_y)
		if a < -5:
			b = 0x14
		elif a > 5:
			b = 0xa
		if absi(a) > 5:
			b = clampi(_s16(b - camera_y), -0x20, 0x20)
			if b != 0:
				b >>= 5
				if b == 0:
					b = 1
				camera_y = _s16(camera_y + b)
		_camera_x_step(b0, dzx, 5, b, ac)
		return
	if clock_seconds != 0 or clock_sub != 0:
		var rp := _s16(ref_phase & 0xffff)
		if (stoppage_countdown and stoppage_timer < 0) or rp > 0:
			var r := referee
			camera_target_x = r.xi
			camera_target_y = r.yi
			var d1 := _s16(camera_target_x - camera_x)
			var d2 := _s16(r.target_x - camera_x)
			if (d1 ^ d2) < 0:
				camera_target_x = camera_x
			elif absi(d1) > absi(d2):
				camera_target_x = r.target_x
			d1 = _s16(camera_target_y - camera_y)
			d2 = _s16(r.target_y - camera_y)
			if (d1 ^ d2) < 0:
				camera_target_y = camera_y
			elif absi(d1) > absi(d2):
				camera_target_y = r.target_y
			ac = camera_target_y
			b0 = camera_target_x
			var rs := r.state()
			if rs == Entity.State.REF_GOTO_FACEOFF or rs == Entity.State.REF_PENALTY_SHOT:
				var fx := r.xi - faceoff_x
				var fy := r.yi - faceoff_y
				if fx * fx + fy * fy < 0x640:
					camera_target_y = faceoff_y
					ac = faceoff_y
					camera_target_x = faceoff_x
					b0 = faceoff_x
					dzy = 0
					dzx = 0
		elif not action_hold_camera:
			var t := puck
			if puck_carrier >= 0:
				t = entities[puck_carrier]
				if t.slot == Entity.Slot.REFEREE:
					camera_offset_y = _s16(-Entity.to_s8(t.vy >> 8))
				elif t.flags & Entity.F_ATTACK_UP:
					fast = t.vy < -0x64
					camera_offset_y = mini(_s16(camera_offset_y + 2), 0x32)
				else:
					fast = t.vy > 0x64
					camera_offset_y = _s16(camera_offset_y - 2)
					if camera_offset_y <= -0x32:
						camera_offset_y = -0x32
			ac = _s16(camera_offset_y + t.yi + Entity.to_s8(t.vy >> 8))
			camera_target_y = ac
			b0 = t.xi
			camera_target_x = b0
	a = _s16(ac - camera_y)
	var move := true
	if a < -dzy:
		b = maxi(_s16(ac + dzy), -0xbc)
	elif dzy < a:
		b = mini(ac if fast else _s16(ac - dzy), 0xec)
	else:
		move = false
	if move and absi(a) > dzy:
		b = _s16(b - camera_y)
		if play_stopped:
			b = clampi(b, -0x20, 0x20)
		if b != 0:
			b >>= 3 if fast else 4
			if b == 0:
				b = 1
			camera_y = _s16(camera_y + b)
	_camera_x_step(b0, dzx, 4, b, ac)

## the sideways part of update_camera: towards the target outside the dead zone, within +-0x20;
## the scratch words keep what the original leaves in them
func _camera_x_step(b0: int, dzx: int, shift: int, b: int, ac: int) -> void:
	scratch_ac = (scratch_ac & 0xffff0000) | (ac & 0xffff)
	var a := _s16(b0 - camera_x)
	scratch_a = a
	scratch_b = b
	if a < -dzx:
		b = maxi(_s16(b0 + dzx), -0x20)
	elif dzx < a:
		b = mini(_s16(b0 - dzx), 0x20)
	else:
		return
	b = clampi(_s16(b - camera_x), -0x20, 0x20)
	if b != 0:
		b >>= shift
		if b == 0:
			b = 1
		camera_x = _s16(camera_x + b)
	scratch_b = b

## scroll position of the 320x168 view over the 384x592 rink surface (game_loop)
func view_origin() -> Vector2i:
	return Vector2i(clampi(camera_x + 0x20, 0, 0x40), clampi(0xec - camera_y, 0, 0x1a8))

# --------------------------------------------------------------------------------------------
# helpers
# --------------------------------------------------------------------------------------------

## approx_distance (0xb3d94): octagonal approximation good enough for the AI decisions
## approx_distance (0xb3d94): |dx| / cos or |dy| / sin of the vector's angle (vector_octant), so
## within a few per mille of the euclidean length
static func approx_distance(dx: int, dy: int) -> int:
	var a := absi(Tables.vector_angle(dx, dy))
	if a > 0x100:
		a = 0x200 - a
	if a <= 0x80:
		return ((absi(dx) << 16) & 0xffffffff) / Tables.cos16(a)
	return ((absi(dy) << 16) & 0xffffffff) / Tables.sin16(a)

static func _div_trunc(a: int, b: int) -> int:
	# C division truncates towards zero; GDScript's / on ints does too, but keep it explicit
	var q := absi(a) / b
	return -q if a < 0 else q

## isqrt32: integer square root
## isqrt32 (0x93470): the original's square root of an unsigned 32 bit number: a subtraction of odd
## numbers below 0x931, below 0x10000 two Newton steps from a guess of the high byte, otherwise four
## Newton steps of 16 bit divisions (the original faults on numbers so large that a quotient
## exceeds 16 bits; they do not occur)
static func isqrt32(v: int) -> int:
	v &= 0xffffffff
	if v < 0x10000:
		if v <= 0x930:
			var d := v >> 1
			if d == 0:
				return v
			var a := -6
			while true:
				a += 0x10
				d -= a
				if d < 0:
					break
			d += a
			a = (a - 6) >> 2
			for i in 3:
				d -= a
				if d < 0:
					return a
				a += 1
			return a
		var bl := (v >> 8) + 0x30
		if bl >= 0x100:
			var bx := (v >> 9) + 0x80
			return ((v / bx) + bx) >> 1
		bl = (bl + v / bl) >> 1
		return ((v / bl) + bl) >> 1
	var b := ((v >> 16) + 0x800) & 0xffff
	for i in 3:
		b = ((b + v / b) & 0xffff) >> 1
	return ((v / b + b) & 0xffff) >> 1

static func isqrt(v: int) -> int:
	if v <= 0:
		return 0
	var r := int(sqrt(float(v)))
	while r * r > v:
		r -= 1
	while (r + 1) * (r + 1) <= v:
		r += 1
	return r
