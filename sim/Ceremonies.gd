class_name Ceremonies
## The sequences around the match: the national anthem before the game (init_match,
## match_sequence, ai_anthem, ai_ref_anthem), the end of a period and of the game (setup_faceoff,
## end_of_period), the Stanley Cup presentation (ai_puck_give_cup, ai_get_cup, ai_stanley_cup), the
## goal celebration (ai_celebrate_goal) and the three stars (three_stars_sequence 0x48f0b,
## compute_three_stars, compare_player_stats, ai_ref_three_stars, ai_three_stars). The info panel
## and its clips (InfoPanel) pace the referee like in the original.

const ANTHEM_STEPS := 0x708          # init_match: sequence_steps = 30 seconds
const STARS_STEPS := 12000           # three_stars_sequence
const LINEUP_STEPS := 12000          # the animated starting-lineup ceremony
const LINEUP_LINE_Y := 0x4e          # the blue line each team lines up on
const LINEUP_ENTRY_X := -0xd0        # players waiting off screen (draw order)
const LINEUP_BENCH_X := -0xa0        # the bench door they step on from
const LINEUP_GOAL_Y := [-0xb8, 0xb8] # home and away exit behind their own goal
const LINEUP_X := [0, -0x19, 0x19, -0x32, 0, 0x32]  # goalie, LD, RD, LW, C, RW
const LINEUP_POSITIONS := ["Goaltender", "Left Defenseman", "Right Defenseman", "Left Wing",
	"Center", "Right Wing"]
## away first, then home; goalies on their own, skaters LD, RD, LW, RW, C
const LINEUP_ORDER := [[1, 0], [1, 1], [1, 2], [1, 3], [1, 5], [1, 4],
	[0, 0], [0, 1], [0, 2], [0, 3], [0, 5], [0, 4]]

# --------------------------------------------------------------------------------------------
# national anthem and the animated starting lineup
# --------------------------------------------------------------------------------------------

## match_sequence (0x4830e): the anthem (init_match), which sequence_loop plays until its steps ran
## out or a user skipped it; a demo has none. The two teams whose home set opts in get the
## starting-lineup ceremony instead of the anthem.
static func begin_anthem(sim: Sim, starting_lineup := false) -> void:
	if sim.demo:
		return
	sim.intro = true
	sim.anthem_line_pick = false
	if starting_lineup:
		begin_lineup_intro(sim)
	else:
		MatchSetup.init_match(sim)
		_begin_anthem_line_pick(sim)

## open the same line prompt for every human team when the anthem starts; both teams share the
## whole anthem as their selection window
static func _begin_anthem_line_pick(sim: Sim) -> void:
	sim.anthem_line_pick = false
	for t in 2:
		sim.intro_line[t] = 0
		sim.intro_locked[t] = false
		sim.intro_pick_open[t] = false
		sim.intro_a_ready[t] = false
		if sim.line_mode() == Sim.LINE_ON and sim.is_user_team(t):
			_open_intro_picker(sim, t)
		else:
			sim.teams[t].line_change_ui = false
			sim.lc_show[t] = 0
			sim.lc_bar[t] = 0
		if sim.intro_pick_open[t]:
			sim.anthem_line_pick = true

## the end of match_sequence: play_match_from_start sets the first period up again
static func end_anthem(sim: Sim) -> void:
	var lines: Array = []
	var pairs: Array = []
	if sim.lineup_intro:
		lines = [sim.intro_line[0], sim.intro_line[1]]
		pairs = [sim.teams[0].dpair_counter, sim.teams[1].dpair_counter]
		for t in 2:
			sim.intro_pick_open[t] = false
			sim.teams[t].line_change_ui = false
			sim.lc_show[t] = 0
			sim.lc_bar[t] = 0
		InfoPanel.reset(sim)
		sim.announcer_queue.clear()
		sim.intro_stage = 0
		sim.intro_phase = 0
		sim.intro_wait = 0
		sim.intro_slot = -1
		sim.intro_lineups[0] = []
		sim.intro_lineups[1] = []
	elif sim.anthem_line_pick:
		for t in 2:
			if sim.is_user_team(t):
				lines.append(sim.intro_line[t] if sim.intro_locked[t] else 0)
				pairs.append(sim.teams[t].dpair_counter if sim.intro_locked[t] else 0)
			else:
				lines.append(sim.teams[t].current_line)
				pairs.append(sim.teams[t].dpair_counter)
		for t in 2:
			sim.intro_pick_open[t] = false
			sim.intro_locked[t] = false
			sim.intro_a_ready[t] = false
			sim.teams[t].line_change_ui = false
			sim.lc_show[t] = 0
			sim.lc_bar[t] = 0
	sim.anthem_line_pick = false
	sim.intro = false
	sim.lineup_intro = false
	MatchSetup.start_match(sim, lines, pairs)

## begin the pre-game lineup: match setup as for the anthem, then the ice cleared for the
## introductions; the line prompt opens only where a human may actually choose a line
static func begin_lineup_intro(sim: Sim) -> void:
	if sim.demo:
		return
	# same dressing, ratings and rink state as the anthem, without its flag clip or music
	MatchSetup.init_match(sim)
	sim.music_queue.clear()
	sim.clip = -1
	sim.clip_frame = -1
	InfoPanel.set_text(sim, [])
	sim.panel = InfoPanel.OPEN
	sim.lineup_intro = true
	sim.intro = true
	sim.play_stopped = true
	sim.period_num = -1
	sim.sequence_steps = LINEUP_STEPS
	sim.user1_slot = -1
	sim.user2_slot = -1
	sim.intro_stage = 0
	sim.intro_phase = 0
	sim.intro_wait = 0
	sim.intro_slot = -1
	for t in 2:
		sim.intro_line[t] = 0
		sim.intro_locked[t] = false
		sim.intro_pick_open[t] = false
		sim.intro_a_ready[t] = false
		sim.intro_lineups[t] = []
		Lines.assign_line_positions(sim, sim.teams[t])
		sim.intro_goalies[t] = _slot_roster(sim, 0)
		_reset_intro_team(sim, t)
	# the puck, its shadow and the referee would sit in the middle of the introductions
	for e in [sim.puck, sim.shadow, sim.referee]:
		e.x = 0
		e.y = (0x800 * 0x10000) | (e.y & 0xffff)
		e.target_x = 0
		e.target_y = 0x800
		e.vx = 0
		e.vy = 0
		e.vz = 0
		e.frame = -1
		e.anim = 0
		e.flags = 0
		e.flags2 = 0
		e.set_state(Entity.State.NONE)
	sim.puck_carrier = -1
	sim.camera_x = 0
	sim.camera_target_x = 0
	sim.camera_y = 0
	sim.camera_target_y = 0
	sim.action_hold_camera = true
	for t in 2:
		if sim.line_mode() == Sim.LINE_ON and sim.is_user_team(t):
			_open_intro_picker(sim, t)
		else:
			sim.teams[t].line_change_ui = false
			sim.lc_show[t] = 0
			sim.lc_bar[t] = 0
	sim.sort_draw_order()
	_begin_intro_stage(sim)

## A is the selection button for the open prompt. B/C keep their existing skip meaning in the
## outer sequence loop, so only the A edge is handled here. A press already held when the prompt
## opens (often the button that started the match) is ignored until it was released once, so it
## cannot lock the initially offered line before the player sees the picker.
static func lineup_intro_input(sim: Sim, control_p1: int, control_p2: int,
		pressed_p1: int, pressed_p2: int) -> void:
	for u in 2:
		var held := control_p1 if u == 0 else control_p2
		var pressed := pressed_p1 if u == 0 else pressed_p2
		if (held & 0x40) == 0:
			sim.intro_a_ready[u] = true
		if (pressed & 0x40) == 0 or not sim.intro_a_ready[u]:
			continue
		var side: int = sim.user1_team if u == 0 else sim.user2_team
		if side < 1 or side > 2:
			continue
		_lock_intro_line(sim, side - 1)

## the national anthem keeps its presentation; only the shared line prompt advances each step
static func anthem_line_step(sim: Sim) -> void:
	if not sim.anthem_line_pick:
		return
	for t in 2:
		if sim.intro_pick_open[t]:
			Lines.tick_line_picker(sim, t)

## one step of the ceremony: advance the shared line prompt, then the active player's route
static func lineup_intro_step(sim: Sim) -> void:
	if not sim.lineup_intro:
		return
	for t in 2:
		if sim.intro_pick_open[t]:
			Lines.tick_line_picker(sim, t)
	if sim.intro_stage >= LINEUP_ORDER.size():
		_finish_lineup_intro(sim)
		return
	if sim.intro_slot < 0:
		_begin_intro_stage(sim)
		return
	var e: Entity = sim.entities[sim.intro_slot]
	match sim.intro_phase:
		0:
			if (e.flags & Entity.F_ARRIVED) != 0:
				e.flags &= ~Entity.F_ARRIVED
				sim.intro_phase = 1
				sim.intro_wait = 4
		1:
			sim.intro_wait -= 1
			if sim.intro_wait <= 0:
				_set_stage_spot(sim, e)
				e.flags &= ~Entity.F_ARRIVED
				e.set_state(Entity.State.LINEUP)
				sim.intro_phase = 2
		2:
			if (e.flags & Entity.F_ARRIVED) != 0:
				e.flags &= ~Entity.F_ARRIVED
				e.vx = 0
				e.vy = 0
				e.flags2 |= Entity.F2_UNSELECTABLE
				e.flags &= ~Entity.F_BUSY
				if e.line_slot > 0:
					_face_center(e)
				e.set_state(Entity.State.NONE)
				sim.intro_phase = 3
				sim.intro_wait = 20
		3:
			if sim.intro_wait > 0:
				sim.intro_wait -= 1
				return
			if (sim.speech_busy or not sim.announcer_queue.is_empty()) and sim.intro_wait > -180:
				sim.intro_wait -= 1
				return
			_finish_intro_stage(sim)

## the player's standing position on his blue line, mirrored for the home team
static func _set_stage_spot(sim: Sim, e: Entity) -> void:
	var t := 1 if (e.flags & Entity.F_PLAYER2) != 0 else 0
	var mirror := -1 if t == 0 else 1
	e.target_x = Entity.to_s16(LINEUP_X[e.line_slot] * mirror)
	e.target_y = Entity.to_s16(LINEUP_LINE_Y if t == 1 else -LINEUP_LINE_Y)

## the starting player's move: the middle first, then the spot; the goalie goes straight for
## his own goal and off screen. Uses the same steering and skating as the three stars.
static func lineup_player(sim: Sim, e: Entity) -> void:
	if (e.flags & Entity.F_BUSY) != 0:
		return
	if (e.flags & Entity.F_STATE_ENTERED) != 0:
		e.flags &= ~Entity.F_STATE_ENTERED
		e.flags &= ~Entity.F_ARRIVED
		e.flags2 |= Entity.F2_UNSELECTABLE
	var dx := e.target_x - e.xi
	var dy := e.target_y - e.yi
	if dx * dx + dy * dy < 0x400 and absi(e.vx) < 0x200 and absi(e.vy) < 0x200:
		e.x = (e.target_x << 16) | (e.x & 0xffff)
		e.y = (e.target_y << 16) | (e.y & 0xffff)
		e.vx = 0
		e.vy = 0
		if (e.flags & Entity.F_ARRIVED) == 0:
			e.flags |= Entity.F_ARRIVED
			Anim.set_animation(e, Anim.GOALIE_IDLE if e.line_slot == 0 else Anim.GLIDE)
		return
	_steer(sim, e)

static func _open_intro_picker(sim: Sim, t: int) -> void:
	sim.intro_pick_open[t] = true
	sim.intro_locked[t] = false
	sim.teams[t].current_line = 0
	sim.teams[t].dpair_counter = 0
	sim.teams[t].line_change_ui = true
	sim.lc_place[t] = 1
	sim.lc_line[t] = 1
	sim.lc_timer[t] = 0x3c
	sim.lc_show[t] = 1
	sim.lc_blink[t] = 0xc
	sim.lc_bar[t] = 0

## A locks the line currently offered. The window closes for that team at once, but the roster
## is only built when its goalie has finished, so the other team's actions cannot move it.
static func _lock_intro_line(sim: Sim, t: int) -> void:
	if not sim.intro_pick_open[t] or sim.intro_locked[t]:
		return
	sim.intro_locked[t] = true
	sim.intro_line[t] = clampi(sim.lc_line[t], 0, 3)
	if sim.teams[t].current_line != sim.intro_line[t]:
		Lines.rotate_defence(sim.teams[t])
	sim.teams[t].current_line = sim.intro_line[t]
	sim.intro_pick_open[t] = false
	sim.teams[t].line_change_ui = false
	sim.lc_show[t] = 0
	sim.lc_bar[t] = 0

## the goalie stage ends the window: an unlocked team starts on line 1
static func _finalize_intro_team(sim: Sim, t: int) -> void:
	var team := sim.teams[t]
	if sim.intro_pick_open[t]:
		sim.intro_pick_open[t] = false
		team.line_change_ui = false
		sim.lc_show[t] = 0
		sim.lc_bar[t] = 0
	if not sim.intro_locked[t]:
		sim.intro_line[t] = 0
		team.dpair_counter = 0
	team.current_line = sim.intro_line[t]
	Lines.assign_line_positions(sim, team)
	var lineup: Array = []
	lineup.resize(6)
	lineup.fill(-1)
	for k in 6:
		var slot: int = sim.req_slot[k]
		if slot >= 0 and slot < 6:
			lineup[slot] = sim.req_roster[k]
	sim.intro_lineups[t] = lineup
	_reset_intro_team(sim, t)

## clear the six entities and statuses of a team for the ceremony; the roster mapping is rebuilt
## from the saved players as each one is introduced
static func _reset_intro_team(sim: Sim, t: int) -> void:
	var team := sim.teams[t]
	for r in 28:
		if team.roster_status[r] == 4:
			team.roster_status[r] = 3
		var s := team.roster_status[r]
		team.entity_of[r] = MatchSetup.STATUS_ENTITY_OF[s] if s < MatchSetup.STATUS_ENTITY_OF.size() else -2
	for i in 6:
		var e: Entity = sim.entities[team.first_slot + i]
		e.roster_idx = -1
		e.line_slot = -1
		e.target_x = LINEUP_ENTRY_X
		e.target_y = Lines.BENCH_Y[t]
		e.x = (LINEUP_ENTRY_X * 0x10000) | (e.x & 0xffff)
		e.y = (Lines.BENCH_Y[t] * 0x10000) | (e.y & 0xffff)
		e.vx = 0
		e.vy = 0
		e.frame = -1
		e.anim = 0
		e.next_roster = -1
		e.next_line_slot = -1
		e.flags = (Entity.F_PLAYER2 if t == 1 else 0)
		if team.attacks_up:
			e.flags |= Entity.F_ATTACK_UP
		e.flags2 = Entity.F2_UNSELECTABLE
		e.set_state(Entity.State.NONE)

static func _begin_intro_stage(sim: Sim) -> void:
	while sim.intro_stage < LINEUP_ORDER.size():
		var stage: Array = LINEUP_ORDER[sim.intro_stage]
		var t: int = stage[0]
		var slot: int = stage[1]
		var roster := _intro_roster(sim, t, slot)
		if roster < 0:
			sim.intro_stage += 1
			continue
		var team := sim.teams[t]
		var e: Entity = sim.entities[team.first_slot + slot]
		e.team = t
		e.line_slot = slot
		e.roster_idx = roster
		sim.put_player_on_ice(e, roster)
		e.line_slot = slot
		e.flags = (Entity.F_PLAYER2 if t == 1 else 0)
		if team.attacks_up:
			e.flags |= Entity.F_ATTACK_UP
		e.flags2 = Entity.F2_UNSELECTABLE
		e.x = (LINEUP_BENCH_X * 0x10000) | (e.x & 0xffff)
		e.y = (Lines.BENCH_Y[t] * 0x10000) | (e.y & 0xffff)
		e.vx = 0
		e.vy = 0
		e.timer_a = 0
		e.timer_b = 0
		e.dir_timer = 0
		e.want_dir = 8
		e.frame = -1
		e.anim = 0
		# step on at the bench door (the same frames as a line change), then the middle or
		# the goal; the one-shot entry animation keeps him still until it has finished
		Anim.set_animation(e, 0xd15 if slot == 0 else 0x7a1)
		e.flags |= Entity.F_BUSY
		e.target_x = 0
		e.target_y = Entity.to_s16(LINEUP_GOAL_Y[t]) if slot == 0 else 0
		e.heading = (2 << 16) | (e.heading & 0xffff)
		e.set_state(Entity.State.LINEUP)
		sim.intro_slot = e.slot
		sim.intro_phase = 0
		sim.intro_wait = 0
		_set_intro_caption(sim, t, slot, roster)
		Speech.say(sim, Speech.player_number(Speech.number(sim, t, roster)))
		return
	_finish_lineup_intro(sim)

static func _finish_intro_stage(sim: Sim) -> void:
	var e: Entity = sim.entities[sim.intro_slot]
	var t := 1 if (e.flags & Entity.F_PLAYER2) != 0 else 0
	if e.line_slot == 0:
		_finalize_intro_team(sim, t)
	sim.intro_slot = -1
	sim.intro_stage += 1
	_begin_intro_stage(sim)

static func _finish_lineup_intro(sim: Sim) -> void:
	InfoPanel.reset(sim)
	sim.intro_slot = -1
	sim.intro_lineups[0] = []
	sim.intro_lineups[1] = []
	sim.sequence_steps = 0

static func _intro_roster(sim: Sim, t: int, slot: int) -> int:
	if slot == 0:
		return sim.intro_goalies[t]
	var lineup: Array = sim.intro_lineups[t]
	return int(lineup[slot]) if slot < lineup.size() else -1

static func _slot_roster(sim: Sim, slot: int) -> int:
	for k in 6:
		if sim.req_slot[k] == slot:
			return sim.req_roster[k]
	return -1

static func _set_intro_caption(sim: Sim, t: int, slot: int, roster: int) -> void:
	var team := sim.teams[t]
	var first := team.first_names[roster] if roster >= 0 and roster < team.first_names.size() else ""
	var last := team.last_names[roster] if roster >= 0 and roster < team.last_names.size() else ""
	var name := InfoPanel.format_player_name(team.title_abbrev, Speech.number(sim, t, roster), first, last, "")
	var title := team.title_name if team.title_name != "" else team.title_abbrev
	InfoPanel.set_text(sim, ["Starting Lineup", title, "Starting " + LINEUP_POSITIONS[slot], name, ""])

static func _face_center(e: Entity) -> void:
	var d := Tables.direction8(Entity.to_s16(-e.xi), Entity.to_s16(-e.yi))
	e.heading = ((4 if d > 7 else d) << 16) | (e.heading & 0xffff)

## ai_anthem (0x4842a): standing on the blue line, now and then a little movement
static func anthem(sim: Sim, e: Entity) -> void:
	if (e.flags & Entity.F_BUSY) or e.timer_b == -100:
		return
	e.timer_b -= 1
	if e.timer_b < 1:
		e.set_state_reset(Entity.State.ALL_GOTO_FACEOFF)
		return
	if sim.random(100) == 0:
		PuckLogic._set_x(e, e.target_x + sim.random(2))
	if (e.flags2 & Entity.F2_TURNING) == 0 and sim.random(0x50) == 0:
		Anim.set_animation(e, Tables.anthem_fidgets[sim.random(9) % 5])
		e.flags2 |= Entity.F2_TURNING

## ai_ref_anthem (0x484da): the referee waits at the boards, then skates to centre ice; when
## everybody stands at the faceoff the sequence ends 10 steps later
static func ref_anthem(sim: Sim, e: Entity) -> void:
	if e.flags & Entity.F_BUSY:
		return
	if e.timer_b == -100:
		if sim.sequence_steps > 10:
			for i in 12:
				if sim.entities[i].timer_b != -100:
					return
			sim.sequence_steps = 10
		return
	if e.timer_b > 0:
		e.timer_b -= 1
		if e.timer_b > 0:
			if sim.random(100) == 0:
				PuckLogic._set_x(e, e.target_x + sim.random(2))
			if e.flags2 & Entity.F2_TURNING:
				return
			if sim.random(0x50) != 0:
				return
			Anim.set_animation(e, 0xdc3 if sim.random(2) == 0 else 0xdab)
			e.flags2 |= Entity.F2_TURNING
			return
	if e.flags & Entity.F_STATE_ENTERED:
		e.flags &= ~Entity.F_STATE_ENTERED
		e.want_dir = 8
		e.dir_timer = 0
		e.timer_a = 0
		e.target_x = -0xf
		e.target_y = 0
		e.flags2 |= Entity.F2_NO_COLLIDE
		e.push_x = 0
		e.push_y = 0
		Anim.set_animation(e, Anim.REF_GLIDE)
		sim.camera_target_y = 0
		sim.ref_phase = 1
		sim.crowd_noise = 800
	var dx := e.xi - e.target_x
	var dy := e.yi - e.target_y
	var d2 := dx * dx + dy * dy
	if d2 < 0x40 and absi(e.vx) < 0x10 and absi(e.vy) < 0x10:
		e.x = (e.target_x << 16) | (e.x & 0xffff)
		e.y = (e.target_y << 16) | (e.y & 0xffff)
		e.timer_a -= 1
		if e.timer_a >= 0:
			return
		e.timer_a += 8
		Anim.set_animation(e, Anim.REF_GLIDE)
		var want := Tables.direction8(-e.xi, -e.yi)
		if want == e.facing:
			e.vx = 0
			e.vy = 0
			e.timer_b = -100
			Anim.set_animation(e, 0xc57)
			return
		var diff := (want - e.facing) & 7
		e.facing = (e.facing + (1 if diff < 5 else -1)) & 7
		return
	if d2 > 0x90:
		AI.skate_towards(sim, e, e.target_x, e.target_y)
	else:
		AI.ref_skate_to_point(sim, e, e.target_x, e.target_y)

# --------------------------------------------------------------------------------------------
# the end of a period and of the game
# --------------------------------------------------------------------------------------------

## regular season game (option byte 2 bit 1): a tie after one overtime period; playoffs: sudden
## death until a goal
static func regular_season(sim: Sim) -> bool:
	return (sim.settings2 & 2) != 0

## game_over_check (0x15c30): does a win by this score decide the Stanley Cup? In the play-off
## final (sim.cup_series, the 7 games of the final series as the schedule file keeps them, 6 bytes
## each: a first byte 0xff while not scheduled, home, away at +2 / +3, the scores at +4 / +5, 0xff
## while unplayed) the score goes into the first unplayed game and the series is decided
## (series_winner: a team has won half its length and one more), its length from the options in a
## play-off series alone (series_mode), else from the games scheduled (playoff_series_count); the
## game is taken out again.
static func game_over_check(sim: Sim, home: int, away: int) -> bool:
	if sim.stubbed("game_over_check", [home, away]):
		return sim.cup_final
	if sim.cup_series.size() < 42:
		return false
	var po := sim.cup_series.duplicate()
	var k := 0
	while k < 7 and po[k * 6 + 4] != 0xff:
		k += 1
	if k < 7:
		po[k * 6 + 4] = home & 0xff
		po[k * 6 + 5] = away & 0xff
	# a play-off series alone has the length of the options, else the games scheduled say it
	var n := (sim.settings2 >> 4) & 7 if sim.series_mode else League.series_count(po, 0)
	return League.series_winner(po, 0, n) >= 0

# --------------------------------------------------------------------------------------------
# goal celebration and the Stanley Cup
# --------------------------------------------------------------------------------------------

## ai_celebrate_goal (0x4a90f): the scorers skate towards the camera side and raise their sticks;
## the goal scorer jumps up to three times in a row
static func celebrate(sim: Sim, e: Entity) -> void:
	if sim.puck_carrier == e.slot:
		sim.puck_carrier = -1
		if sim.puck.state() == Entity.State.PUCK_NORMAL:
			sim.puck.set_state(Entity.State.PUCK_IDLE)
	if e.flags & Entity.F_BUSY:
		return
	if Lines.handle_line_change(sim, e):
		return
	if e.flags & Entity.F_STATE_ENTERED:
		e.flags &= ~Entity.F_STATE_ENTERED
		e.timer_a = sim.random(0x78)
		e.want_dir = 8
		e.dir_timer = 0
		if not sim.intermission_camera:
			e.target_x = -100 if sim.camera_x < 0 else 100
			e.target_y = sim.camera_y - (0x37 if sim.camera_x < 0 else 0)
		else:
			e.target_x = -0x50
			e.target_y = 0
		if e.slot == sim.last_shooter:
			sim.scorer_jumps = 0
	e.timer_a -= 1
	if e.timer_a < 0:
		e.flags |= Entity.F_BUSY
		var anim := 0x731
		e.timer_a = sim.random(0x78)
		if e.slot == sim.last_shooter:
			anim = 0x769
			if sim.scorer_jumps == 0 or (sim.scorer_jumps < 3 and sim.random(2) == 0):
				e.timer_a = 0
				sim.scorer_jumps += 1
			else:
				sim.scorer_jumps = 0
				if e.timer_a < 0x1f:
					e.timer_a = 0x1e
		Anim.set_animation(e, anim)
		return
	if e.flags & Entity.F_USER:
		return
	AI.skate_towards(sim, e, e.target_x, e.target_y)

## ai_puck_give_cup (0x49bc2), run by the puck shadow: once the camera reached the bench door the
## Stanley Cup is carried in (0xe97) and waits there (frame 0x365)
static func puck_give_cup(sim: Sim, e: Entity) -> void:
	if e.flags & Entity.F_STATE_ENTERED:
		AIFaceoff.puck_shadow(sim, e)
		if sim.speech_busy:
			return
		if sim.panel == InfoPanel.HELD:
			sim.panel = InfoPanel.CLOSING
		if sim.camera_x > -0x20 or absi(sim.camera_y) > 0x14:
			return
		e.flags &= ~Entity.F_STATE_ENTERED
		e.x = (e.x & 0xffff) - (0xbe << 16)
		e.y = (3 << 16) | (e.y & 0xffff)
		e.timer_a = 0
		e.vy = 0
		e.vx = 0
		e.frame_wait = 0
		e.frame = 0x362
		Anim.set_animation(e, 0xe97)
	if e.timer_a < 100:
		if e.anim == 0:
			e.timer_a = 100
			return
		if e.anim_pos > 3 and e.anim_hold < 0xc:
			PuckLogic._set_x(e, -0xaf)
	elif e.timer_a == 200 and e.frame == 0x365 and e.anim == 0 and sim.random(0x28) == 0:
		Anim.set_animation(e, 0xeb5)

## ai_get_cup (0x499d8): the captain skates to the bench door and takes the cup from the shadow
static func get_cup(sim: Sim, e: Entity) -> void:
	sim.stoppage_timer = 300
	if e.flags & Entity.F_BUSY:
		return
	if e.flags & Entity.F_STATE_ENTERED:
		e.flags &= ~Entity.F_STATE_ENTERED
		e.want_dir = 8
		e.dir_timer = 0
		e.target_y = 6
		e.target_x = -0x91
		e.timer_a = 0
		e.timer_b = 0
	if e.timer_a == 100:
		var cup := sim.shadow
		if cup.timer_a == 100:
			cup.timer_a = 200
			cup.frame_wait = 0
			cup.flags |= Entity.F_BUSY
			Anim.set_animation(cup, 0xea9)
			e.flags4 &= ~Entity.F4_MIRROR
			e.frame = 0x165
			e.facing = 2
			e.frame_wait = 0
			e.flags |= Entity.F_BUSY
			Anim.set_animation(e, 0xe83)
			var r := Entity.to_s8(e.roster_idx)
			if r >= 0 and r < 28:
				sim.team_of(e).energy[r] = 0x800
			e.energy = 0x800
			AI.default_skate(sim, e)
			Crowd.bench_cheer(sim, 1 if e.flags & Entity.F_PLAYER2 else 0)
		return
	e.timer_a -= 1
	if e.timer_a < 0:
		e.timer_a += 8
		var dy := e.yi - e.target_y
		var dx := e.xi - e.target_x
		if absi(dy) < 5 and dx < 5:
			e.y = (e.target_y << 16) | (e.y & 0xffff)
			e.x = (e.target_x << 16) | (e.x & 0xffff)
			e.vy = 0
			e.vx = 0
			Anim.set_animation(e, Anim.GLIDE)
			e.flags |= Entity.F_ARRIVED
			if e.facing != 6:
				e.facing = (e.facing + (1 if (e.facing < 7 and e.facing > 2) else -1)) & 7
			if e.facing == 6:
				e.timer_a = 100
			return
	if (e.flags & Entity.F_ARRIVED) == 0:
		AI.ref_skate_to_point(sim, e, e.target_x, e.target_y)

## ai_stanley_cup (0x4a832): the captain skates around with the cup over his head
static func stanley_cup(sim: Sim, e: Entity) -> void:
	if e.flags & Entity.F_BUSY:
		return
	if e.flags & Entity.F_STATE_ENTERED:
		e.flags &= ~Entity.F_STATE_ENTERED
		e.target_x = -0x50
		e.target_y = 0
		e.timer_a = 0
		e.frame_wait = 0
		Anim.set_animation(e, 0xecb)
		sim.stoppage_timer = 0x100
	if e.anim == 0:
		# (the energy lives in the team record; the port's copy on the entity too)
		var r := Entity.to_s8(e.roster_idx)
		if r >= 0 and r < 28:
			sim.team_of(e).energy[r] = 0x300
		e.energy = 0x300
		Anim.set_animation(e, 0x833)
	var dir := Tables.direction8(e.target_x - e.xi, e.target_y - e.yi)
	if dir < 8:
		e.timer_a -= 1
		if e.timer_a < 0:
			e.timer_a += 0xc
			if e.facing != dir:
				e.facing = (e.facing + 1) & 7
		sim.skating_accelerate(e, dir)

# --------------------------------------------------------------------------------------------
# the three stars
# --------------------------------------------------------------------------------------------

## three_stars_sequence (0x48f0b): after the game (not in a demo) the three stars are chosen,
## the scoreboard cleared, the period number -1 while it runs; everybody off the ice at the left
## boards, the puck and its shadow at the right, the referee presents the stars
## (ai_ref_three_stars); two steps of the simulation, the camera at the left, the panel opens;
## sequence_loop then runs it for 12000 steps (end_three_stars)
static func begin_three_stars(sim: Sim) -> void:
	if sim.demo:
		return
	sim.stars_running = true
	sim.saved_period_num = sim.period_num
	sim.fade_in = 1
	compute_three_stars(sim)
	sim.event_rec[0] = 0xff
	sim.penalty_box_mode = false
	sim.ref_infraction = 0
	sim.whistle_timer = 0
	sim.second_timer = 0
	sim.message_timer = 0
	sim.injury_stoppage = false
	sim.teams[1].line_change_ui = false
	sim.teams[0].line_change_ui = false
	sim.lc_show[1] = 0
	sim.lc_show[0] = 0
	sim.lc_bar[1] = 0
	sim.lc_bar[0] = 0
	sim.line_hotkey_req[1] = 0
	sim.line_hotkey_req[0] = 0
	sim.message = -1
	sim.clip_frame = -1
	sim.clip = -1
	InfoPanel.set_text(sim, [])
	sim.period_num = -1
	sim.period_over = 0
	sim.match_over = false
	sim.play_stopped = true
	sim.intermission_camera = false
	sim.sequence_steps = STARS_STEPS
	sim.user2_slot = -1
	sim.user1_slot = -1
	sim.box_count = [0, 0]
	for i in 12:
		var e: Entity = sim.entities[i]
		e.x = (e.x & 0xffff) - (200 << 16)
		e.target_x = -200
		e.y &= 0xffff
		e.target_y = 0
		e.timer_b = -100
		e.vy = 0
		e.vx = 0
		e.frame = -1
		e.next_line_slot = -1
		e.next_roster = -1
		Anim.set_animation(e, 0)
		e.set_state(Entity.State.NONE)
		e.flags &= 0xd7
		e.flags2 |= Entity.F2_UNSELECTABLE
	var puck := sim.puck
	sim.puck_stuck_timer = 0x78
	puck.x = (200 << 16) | (puck.x & 0xffff)
	puck.y = (puck.y & 0xffff) - (0x12c << 16)
	puck.vx = 0
	puck.vy = 0
	puck.set_state(Entity.State.PUCK_IDLE)
	var shadow := sim.shadow
	shadow.want_dir = 0x78
	shadow.dir_timer = 0
	shadow.x = (200 << 16) | (shadow.x & 0xffff)
	shadow.y = (shadow.y & 0xffff) - (0x12c << 16)
	shadow.vx = 0
	shadow.vy = 0
	shadow.set_state(Entity.State.PUCK_SHADOW)
	var ref := sim.referee
	ref.timer_a = 0
	ref.x = (ref.x & 0xffff) - (200 << 16)
	ref.target_x = -200
	ref.y &= 0xffff
	ref.target_y = 0
	ref.vy = 0
	ref.vx = 0
	Anim.set_animation(ref, 0)
	ref.frame = -1
	ref.set_state(Entity.State.REF_THREE_STARS)
	sim.ref_phase = 0
	sim.action_hold_camera = true
	sim.sim_tick()
	sim.sim_tick()
	sim.sort_draw_order()
	sim.puck_carrier = -1
	sim.camera_x = -0x20
	sim.camera_target_x = -0x20
	sim.camera_y = 0
	sim.camera_target_y = 0
	InfoPanel.open(sim)

## the end of three_stars_sequence (sequence_loop is over): the period number back, a quiet crowd;
## end_match_from_loop follows (the match is finished)
static func end_three_stars(sim: Sim) -> void:
	sim.stars_running = false
	sim.period_num = sim.saved_period_num
	sim.crowd_noise = 0
	sim.finished = true

## compute_three_stars (0x48ac8): the overtime winner of a cup final, goalies with a shutout,
## skaters with two points or more (best first, see compare_player_stats), goalies with a save
## percentage above .924, then the best of the rest
static func compute_three_stars(sim: Sim) -> void:
	sim.stars = [[-1, -1], [-1, -1], [-1, -1]]
	sim.game_winner = Vector2i(-1, -1)
	var count := 0
	var home := sim.teams[0]
	var away := sim.teams[1]
	if sim.period_num > 3:
		var d := Entity.to_s16(away.goals - home.goals)
		if d != 0:
			var win := 1 if d > 0 else 0
			if int(sim.last_touch_slot < 6) ^ win != 0:
				sim.game_winner = Vector2i(win, sim.teams[win].carrier_history[0])
				if game_over_check(sim, home.goals, away.goals):
					count += _add_star(sim, count, win, sim.game_winner.y)
	var setting := (sim.settings2 >> 2) & 3
	for t in 2:
		if sim.teams[1 - t].goals == 0:
			var gs: Array = sim.teams[t].goalie_stats
			var g := 0
			if gs[1][1] > gs[0][1]:
				g = 1
			if gs[2][1] > gs[0][1] and gs[2][1] > gs[1][1]:
				g = 2
			if Tables.star_shutout_shots[setting] < gs[g][1]:
				count += _add_star(sim, count, t, 25 + g)
	# the players with a status (not empty, not scratched; the ones out for the game only with a
	# statistic), best first (the library's qsort)
	var list := []
	for i in 50:
		var t := i / 25
		var r := i % 25
		var team := sim.teams[t]
		var status := team.roster_status[r]
		if status == 0 or status == 2:
			continue
		var st: PackedInt32Array = team.player_stats[r]
		if status == 1 and st[Team.ST_GOALS] == 0 and st[Team.ST_ASSISTS] == 0 and st[Team.ST_PIM] == 0 \
				and st[Team.ST_PLUS_MINUS] == 0 and st[Team.ST_SHOTS] == 0:
			continue
		list.append(i)
	Clib.qsort(list, func(a: int, b: int) -> int: return compare_player_stats(sim, a, b))
	var k := 0
	while k < list.size():
		var t: int = list[k] / 25
		var r: int = list[k] % 25
		var st: PackedInt32Array = sim.teams[t].player_stats[r]
		if st[Team.ST_GOALS] + st[Team.ST_ASSISTS] <= 1:
			# the goalies with a good save percentage (the goals against per 1000 shots below 76)
			for g6 in 6:
				var gt := g6 / 3
				var g := g6 % 3
				var gs: PackedInt32Array = sim.teams[gt].goalie_stats[g]
				if Tables.star_save_shots[setting] > gs[1]:
					continue
				if (gs[2] * 1000 + gs[1] / 2) / gs[1] > 0x4b:
					continue
				count += _add_star(sim, count, gt, 25 + g)
				if count >= 3:
					return
			while k < list.size():
				count += _add_star(sim, count, list[k] / 25, list[k] % 25)
				if count >= 3:
					return
				k += 1
			return
		count += _add_star(sim, count, t, r)
		if count >= 3:
			return
		k += 1

## three_stars_add_unique (0x48785): adds a star unless he already is one; returns 1 when added
static func _add_star(sim: Sim, count: int, team: int, roster: int) -> int:
	for i in count:
		var s: Array = sim.stars[i]
		if s[0] == team and s[1] == roster:
			return 0
	sim.stars[count] = [team, roster]
	return 1

## compare_player_stats (0x4883b): > 0 when b ranks before a. Points (2 extra for the overtime
## winner), goals, the winning team (only a home win counts, as in the original), shots, then the
## plus/minus, or for two players without a plus the one on the ice and the better ratings.
static func compare_player_stats(sim: Sim, a: int, b: int) -> int:
	var ta := a / 25
	var ra := a % 25
	var tb := b / 25
	var rb := b % 25
	var sa: PackedInt32Array = sim.teams[ta].player_stats[ra]
	var sb: PackedInt32Array = sim.teams[tb].player_stats[rb]
	var pa := sa[Team.ST_GOALS] + sa[Team.ST_ASSISTS]
	if ta == sim.game_winner.x and ra == sim.game_winner.y:
		pa += 2
	var pb := sb[Team.ST_GOALS] + sb[Team.ST_ASSISTS]
	if tb == sim.game_winner.x and rb == sim.game_winner.y:
		pb += 2
	if pa != pb:
		return pb - pa
	if sb[Team.ST_GOALS] != sa[Team.ST_GOALS]:
		return sb[Team.ST_GOALS] - sa[Team.ST_GOALS]
	if pa > 0 and ta != tb:
		var d := sim.teams[tb].goals - sim.teams[ta].goals
		if d != 0 and int(d > 0) != tb:
			return d
	if sb[Team.ST_SHOTS] != sa[Team.ST_SHOTS]:
		return sb[Team.ST_SHOTS] - sa[Team.ST_SHOTS]
	if sb[Team.ST_PLUS_MINUS] < 1 and sa[Team.ST_PLUS_MINUS] < 1:
		var ia := _on_ice(sim, ta, ra)
		var ib := _on_ice(sim, tb, rb)
		if ia != ib:
			return 1 if ib else -1
		return _rating_sum(sim, tb, rb) - _rating_sum(sim, ta, ra)
	return sb[Team.ST_PLUS_MINUS] - sa[Team.ST_PLUS_MINUS]

## player_entity_dressed (0x487d9): the player is not on the bench or out (not as the extra
## attacker either)
static func _on_ice(sim: Sim, t: int, r: int) -> bool:
	if sim.teams[t].entity_of[r] < -1:
		return false
	for i in 6:
		var e: Entity = sim.entities[t * 6 + i]
		if Entity.to_s8(e.roster_idx) == r:
			return e.line_slot != 6
	return true

static func _rating_sum(sim: Sim, t: int, r: int) -> int:
	var team := sim.teams[t]
	if team.info == null:
		return 0
	var p: Database.Player = team.info.player(r)
	if p == null or p.ratings.size() < 14:
		return 0
	var sum := 0
	for i: int in [1, 2, 3, 4, 5, 6, 9, 10, 11, 13]:
		sum += p.ratings[i]
	return sum

## the caption of a star (ai_ref_three_stars): format_player_name with the team's abbreviation
## before the number, "BOS#77 Ray Bourque"
static func star_caption(sim: Sim, t: int, r: int) -> String:
	var team := sim.teams[t]
	var first := team.first_names[r] if r >= 0 and r < team.first_names.size() else ""
	var last := team.last_names[r] if r >= 0 and r < team.last_names.size() else ""
	return InfoPanel.format_player_name(team.title_abbrev, Speech.number(sim, t, r), first, last, "")

static func _announce_star(sim: Sim, index: int) -> void:
	sim.panel_text[1] = "%s Star" % Tables.star_names[index]
	var st: Array = sim.stars[index] if index < sim.stars.size() else [0, 0]
	sim.panel_text[2] = star_caption(sim, st[0], st[1])
	Speech.say(sim, Speech.star(index + 1, Speech.abbrev(sim, st[0]), Speech.number(sim, st[0], st[1])))

## ai_ref_three_stars (0x495b8), the hidden referee runs the presentation: the 3rd, 2nd and 1st
## star in turn come out of the bench (entity 5 for the home team, 6 for the away team), skate a
## lap and leave; then the game is over. It waits while the panel opens or closes.
static func ref_three_stars(sim: Sim, e: Entity) -> void:
	if sim.panel != -1 and (sim.panel < 0x10 or (sim.panel >= InfoPanel.CLOSING and sim.panel < 0x268)):
		return
	# the countdown is the word +0x28 (want_dir, dir_timer), the star on the ice +0x2a (target_x)
	var extra := 0xdc if InfoPanel.speech_on(sim) else 0
	if e.flags & Entity.F_STATE_ENTERED:
		e.flags &= ~Entity.F_STATE_ENTERED
		InfoPanel.set_text(sim, ["EA Sports", "", "", "", ""])
		e.timer_a = 2                                  # the star to present (2 = 3rd)
		AIFaceoff._pf_set_timer(e, 1, sim.random(0x14) + 0x14 + extra)
		e.target_x = -1
		_announce_star(sim, e.timer_a)
	var cd := AIFaceoff._pf_timer(e, 1) - 1
	AIFaceoff._pf_set_timer(e, 1, cd)
	if cd > 0:
		return
	if e.timer_a < 0:
		sim.sequence_steps = 0
		sim.period_over = 1
		sim.match_over = true
		return
	if e.target_x >= 0:
		var star: Entity = sim.entities[e.target_x]
		if star.timer_a == 100 and star.frame == -1:
			AIFaceoff._pf_set_timer(e, 1, sim.random(0x1e) + 0x14 + extra)
			e.target_x = -1
			e.timer_a -= 1
			if e.timer_a < 0:
				sim.panel = InfoPanel.CLOSING
				return
			_announce_star(sim, e.timer_a)
			return
	if cd < 0:
		return
	var st: Array = sim.stars[e.timer_a] if e.timer_a < sim.stars.size() else [0, 0]
	var slot := 6 if st[0] != 0 else 5
	e.target_x = slot
	var p: Entity = sim.entities[slot]
	var t := 1 if p.flags & Entity.F_PLAYER2 else 0
	sim.crowd_noise = 0x2bc if t == 1 else 0x5dc
	var roster: int = st[1]
	p.roster_idx = roster & 0xff
	p.line_slot = 4 if Entity.to_s8(roster) < 0x19 else 0
	p.timer_a = 0
	p.next_roster = -1
	p.next_line_slot = -1
	var r := Entity.to_s8(roster)
	if r >= 0 and r < 28:
		sim.teams[t].energy[r] = 0x300
	e.flags2 &= ~Entity.F2_UNSELECTABLE
	sim.put_player_on_ice(p, r)
	p.set_state(Entity.State.NONE)
	p.set_state_reset(Entity.State.GAME_MISCONDUCT)
	p.set_state_reset(Entity.State.THREE_STARS)
	p.set_state_reset(Entity.State.EXIT_BENCH)

## ai_three_stars (0x49460): a lap of honour along four points; a star of the winning home team
## raises his stick at one of them; after the lap the state below (ai_game_misconduct) takes him
## off the ice
static func three_stars(sim: Sim, e: Entity) -> void:
	if e.flags & Entity.F_BUSY:
		return
	var side := 1 if (e.flags & Entity.F_PLAYER2) else 0
	if e.flags & Entity.F_STATE_ENTERED:
		e.flags &= ~Entity.F_STATE_ENTERED
		e.timer_b = 0
		e.want_dir = 8
		e.dir_timer = 0
		if e.line_slot == 0 or side != 0 or sim.teams[0].goals <= sim.teams[1].goals:
			e.timer_a = -1
		else:
			e.timer_a = sim.random(8)
		var wp: Array = Tables.star_laps[side][0]
		e.target_x = wp[0]
		e.target_y = wp[1]
	var dx := e.xi - e.target_x
	var dy := e.yi - e.target_y
	if dx * dx + dy * dy < 900:
		e.timer_b += 1
		if e.timer_b > 3:
			AI.default_skate(sim, e)
			return
		var wp: Array = Tables.star_laps[side][e.timer_b]
		e.target_x = wp[0]
		e.target_y = wp[1]
		if e.timer_a == e.timer_b:
			e.flags |= Entity.F_BUSY
			Anim.set_animation(e, 0x731)
			return
	_steer(sim, e)

## three_stars_skate_to_spot: re-aims every 12 steps at the target (ahead of the own momentum); stops near it and
## turns to face it
static func _steer(sim: Sim, e: Entity) -> void:
	e.dir_timer -= 1
	if e.dir_timer < 0:
		e.dir_timer += 0xc
		var tx := e.target_x - Entity.to_s8(e.vx >> 8) - e.xi
		var ty := e.target_y - Entity.to_s8(e.vy >> 8) - e.yi
		var dir := 9
		if absi(tx) >= 0xd or absi(ty) >= 0xd:
			dir = Tables.direction8(tx, ty)
		e.want_dir = dir
		if dir > 7 and e.vx == 0 and e.vy == 0:
			var d := Tables.direction8(e.target_x - e.xi, e.target_y - e.yi)
			var diff := e.facing - d
			if diff != 0:
				e.facing = (e.facing + (((diff & 7) & 4) >> 1) - 1) & 7
	_skate(sim, e, e.want_dir)

## three_stars_skate_dir: skate in a direction (one facing step per call), brake on 9, glide otherwise
static func _skate(sim: Sim, e: Entity, dir: int) -> void:
	if e.line_slot == 0:
		sim.goalie_move(e, dir)
		return
	dir &= 0xf
	if dir < 8:
		var diff := dir - e.facing
		if diff != 0:
			e.facing = (e.facing + ((((-diff) & 7) & 4) >> 1) - 1) & 7
		Anim.set_animation(e, Anim.SKATE)
		sim.skating_accelerate(e, e.facing)
	elif dir == 9 and (e.vx != 0 or e.vy != 0):
		sim.brake(e)
	elif (e.flags2 & Entity.F2_TURNING) == 0:
		Anim.set_animation(e, Anim.GLIDE)
