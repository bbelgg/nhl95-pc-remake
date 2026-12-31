class_name AIFaceoff
## AI handlers for faceoffs (fowait faceoff agotofo initper pface pface2).
## Split out of sim/AI.gd (static handlers dispatched by AI.dispatch; shared
## helpers stay in AI).

# faceoffs (fowait faceoff agotofo initper pface pface2)
# --------------------------------------------------------------------------------------------

## ai_faceoff_wait (0x4d4f0): wait for the drop, then fall back to the role
static func faceoff_wait(sim: Sim, e: Entity) -> void:
	if (e.flags & Entity.F_BUSY) == 0 and not sim.faceoff_pending:
		e.push_state()

## ai_faceoff (0x4d528): the centre at the dot. His readiness (1 hunched, 2 and 3 the stick
## down, +3 for a right hander) goes to faceoff_ready for faceoff_resolve; the stick hitting the ice
## clicks. A CPU centre decides once (flags2 bit 2, cleared by the animations) when to move: a
## countdown of 0x28 (the away centre 0x14 + random 10) to the stick down (0x7f1); then with the
## drop close (0x10 steps) or one in 8, the swipe (0x7dd, busy) or, early, the anticipation (0xd05).
static func faceoff(sim: Sim, e: Entity) -> void:
	if e.flags & Entity.F_BUSY:
		return
	if not sim.faceoff_pending:
		e.timer_c = 0x14
		AI.default_skate(sim, e)
		return
	if e.flags & Entity.F_STATE_ENTERED:
		e.flags &= ~Entity.F_STATE_ENTERED
		e.timer_a = 0
		e.frame = 0x167 if AIGoalie._heading_word(e) != 0 else 0x16c
		Anim.set_animation(e, 0)
		e.timer_b = sim.random(10) + 0x14 if (e.flags & Entity.F_PLAYER2) else 0x28
	var side := 1 if (e.flags & Entity.F_PLAYER2) else 0
	var ready := 1
	if e.frame == 0x169 or e.frame == 0x16e:
		ready = 2
	elif e.frame == 0x16a or e.frame == 0x16f:
		if e.anim_hold == 7:
			sim.play_sfx(0x9e + side)
		ready = 3
	if e.left_handed == 0:
		ready += 3
	sim.scratch_a = ready
	sim.faceoff_ready[side] = ready
	if e.flags & Entity.F_USER:
		return
	if e.flags2 & Entity.F2_TURNING:
		return
	e.flags2 |= Entity.F2_TURNING
	if e.timer_b < 0 and ((sim.faceoff_timer & 0xffff) <= 0x10 or sim.random(8) == 0):
		e.timer_b = -1
		if sim.faceoff_timer < 0x11:
			e.flags |= Entity.F_BUSY
			Anim.set_animation(e, 0x7dd)
		else:
			Anim.set_animation(e, 0xd05)
		return
	e.timer_b = Sim._s16(e.timer_b - 1)
	if e.timer_b < 0:
		Anim.set_animation(e, 0x7f1)

## ai_all_goto_faceoff (0x52720): after a whistle every player skates to his place at the next
## faceoff (Rules.faceoff_position; the penalty shooter just inside his half at centre ice), turns
## to the dot step by step every 8 steps and stands (timer_b = -100: arrived, all_players_arrived);
## once there he goes back to the state below (and out of a celebration or a bench wait). A player
## off the ice goes through the door.
static func all_goto_faceoff(sim: Sim, e: Entity) -> void:
	if e.line_slot < 0:
		e.set_state(Entity.State.DOOR_OPEN)
		e.timer_b = -100
		e.flags2 |= Entity.F2_UNSELECTABLE
	if e.flags & Entity.F_BUSY:
		return
	if Lines.handle_line_change(sim, e):
		return
	if e.timer_b == -100:
		AI.default_skate(sim, e)
		var s := e.state()
		if s == Entity.State.CELEBRATE or s == Entity.State.BENCH_WAIT:
			AI.default_skate(sim, e)
		return
	if e.flags & Entity.F_STATE_ENTERED:
		e.flags &= ~Entity.F_STATE_ENTERED
		e.want_dir = 8
		e.dir_timer = 0
		e.timer_a = 0
		var pos := Rules.faceoff_position(sim, e)
		if sim.penalty_shot_phase != 0 and e.slot == sim.penalty_shot_slot:
			pos = Vector2i(0, -10 if (e.flags & Entity.F_ATTACK_UP) else 10)
		e.target_x = pos.x
		e.target_y = pos.y
		e.flags2 |= Entity.F2_NO_COLLIDE
		e.push_x = 0
		e.push_y = 0
		Anim.set_animation(e, 0x99 if e.line_slot == 0 else Anim.GLIDE)
	var dx := e.xi - e.target_x
	var dy := e.yi - e.target_y
	var d2 := dx * dx + dy * dy
	if d2 < 0x40 and absi(e.vx) < 0x10 and absi(e.vy) < 0x10:
		# on the spot (the fractions of the position stay)
		e.x = (e.target_x << 16) | (e.x & 0xffff)
		e.y = (e.target_y << 16) | (e.y & 0xffff)
		e.timer_a = Sim._s16(e.timer_a - 1)
		if e.timer_a >= 0:
			return
		e.timer_a += 8
		Anim.set_animation(e, 0x99 if e.line_slot == 0 else Anim.GLIDE)
		var want := Tables.direction8(Sim._s16(sim.faceoff_x - e.xi), Sim._s16(sim.faceoff_y - e.yi))
		if e.line_slot == 0:
			if want == 2:
				want = 1 if (e.flags & Entity.F_ATTACK_UP) else 3
			elif want == 6:
				want = 7 if (e.flags & Entity.F_ATTACK_UP) else 5
		sim.scratch_ac = want
		var hw := AIGoalie._heading_word(e)
		if want != hw:
			var rel := (want - hw) & 7
			sim.scratch_ac = rel
			AIGoalie._set_heading_word(e, (hw + (1 if rel < 5 else -1)) & 7)
			return
		e.vy = 0
		e.vx = 0
		e.timer_b = -100
		return
	sim.scratch_a = e.target_x
	sim.scratch_b = e.target_y
	if d2 < 0x190:
		AI.ref_skate_to_point(sim, e, e.target_x, e.target_y)
	else:
		AI.skate_towards(sim, e, e.target_x, e.target_y)

## ai_init_period (0x526ed): the players wait off the ice until handle_line_change puts them on
## (then 100 steps to come on)
static func init_period(sim: Sim, e: Entity) -> void:
	if e.flags & Entity.F_BUSY:
		return
	e.frame = -1
	if Lines.handle_line_change(sim, e):
		e.timer_a = 0x64
		e.timer_b = 0

## ai_puck_normal (0x4d8c7)
static func puck_normal(sim: Sim, e: Entity) -> void:
	if e.flags & Entity.F_STATE_ENTERED:
		e.flags &= ~Entity.F_STATE_ENTERED
		sim.puck_goal_timer = 0
		sim.puck_stuck_timer = 0x78
		sim.penalty_shot_away = 0
	PuckLogic.puck_update(sim)

## ai_puck_shadow (0x56ecf): the shadow sits under the puck (slot 15), a step down the screen (or
## to the side in the turned view of action_flags 0x80); after a goal (its animation 0x7fd) it
## stays as the net's bulge behind the goal line of the net scored on
static func puck_shadow(sim: Sim, e: Entity) -> void:
	var puck := sim.puck
	if e.frame == 0x189:
		e.x = (puck.xi << 16) | (e.x & 0xffff)
		e.y = (puck.yi << 16) | (e.y & 0xffff)
		e.z &= 0xffff
		if sim.action_replay:
			e.x = (Entity.to_s16(e.xi + 1) << 16) | (e.x & 0xffff)
		else:
			e.y = (Entity.to_s16(e.yi + 1) << 16) | (e.y & 0xffff)
		return
	if e.frame != -1 and e.anim == 0x7fd:
		e.x &= 0xffff
		e.y = (0x122 << 16) | (e.y & 0xffff)
		e.z = (0xe << 16) | (e.z & 0xffff)
		if puck.yi < 0:
			e.side = 0
			e.flags4 = 0x80
			e.y = (e.y & 0xffff) - (0x10a << 16)
			e.z = (0xd << 16) | (e.z & 0xffff)

## the line change countdown of team t on the puck's record while the faceoff is set up (+0x26
## home, +0x28 away: the steps the user has to pick a line at the prompt; its high byte set to
## 0xff, negative, when there is none) and the player who got the prompt (+0x2a home, +0x2c away)
static func _pf_timer(e: Entity, t: int) -> int:
	if t == 0:
		return e.timer_a
	return Entity.to_s16((e.want_dir & 0xff) | ((e.dir_timer & 0xff) << 8))

static func _pf_set_timer(e: Entity, t: int, v: int) -> void:
	if t == 0:
		e.timer_a = Entity.to_s16(v)
	else:
		e.want_dir = v & 0xff
		e.dir_timer = Entity.to_s8(v >> 8)

static func _pf_no_timer(e: Entity, t: int) -> void:
	if t == 0:
		e.react_timer = -1
	else:
		e.dir_timer = -1

## ai_puck_faceoff (0x516e1): the stoppage is over. On entry: the puck leaves the hand that holds
## it (a goalie who froze it during a penalty shot set-up may not take it again for 0x78 steps);
## the period ends here when the clock ran out or the game is over (end_period_flag), an overtime
## goal ends the game (setup_faceoff), a delayed penalty is called now (start_stoppage). For a
## penalty shot both teams just send their players. Otherwise, after a penalty shot the users take
## a skater again, the CPU puts its goalie back, and with line changes on each user gets the line
## change prompt (user_line_change_prompt) while the CPU coach of the away team picks his line.
## Every step: a user who picked his line at the prompt, or whose countdown ran out (the line of
## the prompt, cpu_line_change_select), sends his players; once both teams are done the home CPU
## coach picks and the faceoff is set up (ai_puck_faceoff2).
static func puck_faceoff(sim: Sim, e: Entity) -> void:
	var home := sim.teams[0]
	var away := sim.teams[1]
	if e.flags & Entity.F_STATE_ENTERED:
		var c := sim.puck_carrier
		if c != Entity.Slot.REFEREE:
			if c >= 0 and sim.penalty_shot_setup:
				var ce := sim.entities[c]
				if ce.line_slot == 0:
					ce.timer_c = 0x78
					sim.puck.vy = 0
					sim.puck.vx = 0
			sim.puck_carrier = -1
		e.flags &= ~Entity.F_STATE_ENTERED
		if (sim.clock_seconds == 0 and sim.clock_sub == 0) or sim.game_over:
			Rules.end_period_flag(sim)
			return
		if sim.period == 3 and home.goals != away.goals:
			Rules.setup_faceoff(sim)
			return
		if sim.delayed_call:
			Rules.start_stoppage(sim, 0)
			return
		if sim.penalty_shot_phase != 0:
			e.react_timer = -1
			e.dir_timer = -1
			Lines.apply_line_change(sim, away)
			Lines.send_team_to_faceoff(sim, away)
			sim.lc_show[1] = 0
			sim.lc_bar[1] = 0
			away.line_change_ui = false
			Lines.apply_line_change(sim, home)
			Lines.send_team_to_faceoff(sim, home)
			sim.lc_show[0] = 0
			sim.lc_bar[0] = 0
			home.line_change_ui = false
			e.set_state(Entity.State.PUCK_FACEOFF2)
			e.timer_b = 1000
			return
		if sim.penalty_shot_setup:
			if sim.user1_slot < 0 and sim.user1_team != 0:
				if sim.lock_active(sim.user1_team - 1):
					sim.lock_reconcile_user(0)
				else:
					var first := 0 if sim.user1_team == 1 else 6
					for i in 6:
						var p := sim.entities[first + i]
						if p.line_slot < 0 or p.slot == sim.user2_slot:
							continue
						if p.slot != sim.user1_slot:
							sim.user1_slot = sim.find_switch_target(p.slot, sim.user1_slot)
						break
			if sim.user2_slot < 0 and sim.user2_team != 0:
				if sim.lock_active(sim.user2_team - 1):
					sim.lock_reconcile_user(1)
				else:
					var first := 0 if sim.user2_team == 1 else 6
					for i in 6:
						var p := sim.entities[first + i]
						if p.line_slot < 0 or p.slot == sim.user1_slot:
							continue
						if p.slot != sim.user2_slot:
							sim.user2_slot = sim.find_switch_target(p.slot, sim.user2_slot)
						break
		Lines.cpu_pull_goalie_check(sim)
		if not sim.opt_line_changes:
			Lines.apply_line_change(sim, home)
			Lines.apply_line_change(sim, away)
		elif sim.opt_line_auto:
			# Auto: the AI coaches both teams at once (choose, apply, send).
			# No prompts open, nothing flickers, no human timeout runs: the
			# lines are decided before the countdown starts. Stale prompt
			# state is cleared so the countdown below takes no one's offer.
			home.flags &= ~Team.FL_LINE_CHANGE_UI
			away.flags &= ~Team.FL_LINE_CHANGE_UI
			for i in 12:
				sim.entities[i].flags2 &= ~Entity.F2_LINE_CHANGE
			Lines.choose_line(sim, away, home)
			Lines.apply_line_change(sim, home)
			Lines.send_team_to_faceoff(sim, home)
			Lines.choose_line(sim, home, away)
			Lines.apply_line_change(sim, away)
			Lines.send_team_to_faceoff(sim, away)
		e.react_timer = -1
		e.dir_timer = -1
		if sim.opt_line_changes and not sim.opt_line_auto:
			home.flags &= ~Team.FL_LINE_CHANGE_UI
			away.flags &= ~Team.FL_LINE_CHANGE_UI
			for i in 12:
				sim.entities[i].flags2 &= ~Entity.F2_LINE_CHANGE
			if (sim.user1_team | sim.user2_team) != 0 and sim.penalty_box_mode:
				sim.action_hold_camera = true
				sim.action_replay = false         # sort_draw_order
				sim.sort_draw_order()
				sim.penalty_box_mode = false
			sim.scratch_a = sim.user1_slot
			if sim.user1_slot >= 0:
				Lines.user_line_change_prompt(sim, e, sim.entities[sim.user1_slot])
			elif sim.user1_team != 0 and sim.lock_active(sim.user1_team - 1) \
					and sim.ensure_user_vessel(0) >= 0:
				# On mode with no controlled skater (a benched lock): the
				# selector still opens on a temporary vessel, so the human
				# can choose with F-keys and the flicker shows. Free teams
				# without a vessel keep the legacy quiet entry.
				Lines.user_line_change_prompt(sim, e, sim.entities[sim.user1_slot])
			sim.scratch_a = sim.user2_slot
			if sim.user2_slot >= 0 and sim.user2_team != sim.user1_team:
				Lines.user_line_change_prompt(sim, e, sim.entities[sim.user2_slot])
			elif sim.user2_team != 0 and sim.user2_team != sim.user1_team \
					and sim.lock_active(sim.user2_team - 1) \
					and sim.ensure_user_vessel(1) >= 0:
				Lines.user_line_change_prompt(sim, e, sim.entities[sim.user2_slot])
			sim.scratch_a = 2
			if sim.user1_team != 2 and sim.user2_team != 2:
				Lines.choose_line(sim, home, away)
				Lines.apply_line_change(sim, away)
				Lines.send_team_to_faceoff(sim, away)
	for t in 2:
		var w := _pf_timer(e, t)
		if w < 0:
			continue
		sim.scratch_b = e.target_x if t == 0 else e.target_y
		var p := sim.entities[sim.scratch_b]
		var team := sim.teams[t]
		if (p.flags2 & Entity.F2_LINE_CHANGE) == 0:
			_pf_no_timer(e, t)
			sim.lc_show[t] = 0
			team.line_change_ui = false
		else:
			w -= 1
			_pf_set_timer(e, t, w)
			if Entity.to_s16(w) >= 0:
				continue
			sim.scratch_ac = sim.scratch_ac & ~0xffff
			Lines.cpu_line_change_select(sim, p)
			sim.lc_show[t] = 0
			team.line_change_ui = false
		Lines.apply_line_change(sim, team)
		Lines.send_team_to_faceoff(sim, team)
		Lines.dress_line_if_start(sim, t)
	if e.timer_a >= 0 or _pf_timer(e, 1) >= 0:
		return
	sim.scratch_a = 1
	if sim.opt_line_changes and sim.user1_team != 1 and sim.user2_team != 1:
		Lines.choose_line(sim, away, home)
		Lines.apply_line_change(sim, home)
		Lines.send_team_to_faceoff(sim, home)
	if not sim.opt_line_changes:
		away.dpair_counter = 0
		away.current_line = 0
		home.dpair_counter = 0
		home.current_line = 0
		Lines.draw_line_indicator(sim, 0, 0)
		Lines.draw_line_indicator(sim, 1, 0)
	e.set_state(Entity.State.PUCK_FACEOFF2)
	e.timer_b = 1000

## ai_puck_faceoff2 (0x51bdb): on entry it waits (up to 1000 steps) for the referee, the scoreboard
## panel and every player on the ice (all_players_arrived), unless the wait was skipped, after an
## injury, in a demo or at the opening faceoff. Then the stoppage ends: the panel closes, the
## summary takes the period's events, the camera, the puck (in the referee's hand, at the dot)
## and the nets are set. A penalty shot starts here (the user takes the shooter, the defending
## user nobody, the goalie gets ready). Otherwise the lines are dressed and everybody is placed at
## the dot (the faceoff spots of the line slots, the defencemen squeezed towards the middle, the
## goalie shaded towards a dot in his end), the referee beside it, the users take the players
## nearest to the puck and the drop comes in 180..299 steps. Every step after: the countdown
## digits, the referee's drop animation at 0x11 and the drop itself (faceoff_resolve).
static func puck_faceoff2(sim: Sim, e: Entity) -> void:
	if (e.flags & Entity.F_STATE_ENTERED) == 0:
		e.timer_a = Entity.to_s16(e.timer_a - 1)
		if e.timer_a < 0:
			Rules.faceoff_resolve(sim)
			return
		if e.timer_a == 0x11:
			Anim.set_animation(sim.referee, 0xc43)
		if e.timer_a == 0:
			return
		sim.scratch_a = (e.timer_a + 6) >> 3
		if sim.scratch_a <= 2:
			sim.faceoff_digit = 10 - sim.scratch_a
		return
	e.timer_b = Entity.to_s16(e.timer_b - 1)
	var start := sim.period == 0 and sim.clock_sub == 0 and sim.clock_seconds == sim.period_length
	if e.timer_b > 0 and not sim.demo and not sim.skip_wait and not sim.injury_stoppage and not start:
		if sim.ref_phase >= 0 or sim.panel >= 0 or not Rules.all_players_arrived(sim):
			return
	e.flags &= ~Entity.F_STATE_ENTERED
	sim.penalty_shot_setup = false
	sim.summary_flush()
	sim.message = -1
	sim.clip_frame = -1
	sim.clip = -1
	sim.panel = -1
	sim.message_timer = 0
	InfoPanel.set_text(sim, [])
	if not sim.demo and start and not sim.skip_wait:
		sim.fade_in = 0
	else:
		sim.fade_in = 1 if sim.demo or sim.skip_wait or sim.injury_stoppage else 0
	sim.ref_phase = -1
	sim.skip_wait = false
	sim.injury_stoppage = false
	sim.icing_flags = 0
	sim.whistle_timer = 0
	Rules._no_prediction(sim)
	sim.offside_warning = false
	sim.faceoff_pending = true
	sim.whistle_ready = true
	sim.pass_target = -1
	sim.action_replay = false             # sort_draw_order
	sim.sort_draw_order()
	sim.penalty_box_mode = false
	sim.camera_y = 0
	sim.camera_x = 0
	sim.camera_target_x = sim.faceoff_x
	sim.camera_target_y = sim.faceoff_y
	if absi(sim.camera_target_x) > 0x20:
		sim.camera_target_x = 0x20 if sim.faceoff_x > 0 else -0x20
	if sim.camera_target_y <= -0xbc:
		sim.camera_target_y = -0xbc
	elif sim.camera_target_y >= 0xec:
		sim.camera_target_y = 0xec
	sim.camera_x = sim.camera_target_x
	sim.camera_y = sim.camera_target_y
	sim.camera_offset_y = 0
	var puck := sim.puck
	puck.x = (sim.faceoff_x << 16) | (puck.x & 0xffff)
	puck.y = (sim.faceoff_y << 16) | (puck.y & 0xffff)
	puck.z = ((-100 if sim.penalty_shot_phase == 0 else 0) << 16) | (puck.z & 0xffff)
	puck.vx = 0
	puck.vy = 0
	puck.vz = 0
	sim.puck_carrier = -1
	for n in [Entity.Slot.NET_TOP, Entity.Slot.NET_BOTTOM]:
		var net := sim.entities[n]
		net.vx = 0
		net.vy = 0
		net.x = net.x & 0xffff
		net.y = ((0xec if n == Entity.Slot.NET_TOP else -0xec) << 16) | (net.y & 0xffff)
	sim.ref_infraction = 0
	sim.ref_infraction_slot = -1
	sim.last_penalty_team = -1
	sim.last_touch_x = sim.faceoff_x
	sim.last_touch_y = sim.faceoff_y
	sim.shadow.frame = 0x189
	sim.shadow.anim = 0
	sim.shadow.side = 0
	sim.shadow.flags4 = 0
	puck.side = 0
	puck.flags4 = 0
	puck.frame = 0x18a
	sim.action_hold_camera = false
	sim.update_camera()
	if sim.penalty_shot_phase != 0:
		_penalty_shot_faceoff(sim, e)
		return
	Rules.count_penalized(sim)
	Lines.apply_line_change(sim, sim.teams[0])
	Lines.dress_line(sim, sim.teams[0])
	Lines.apply_line_change(sim, sim.teams[1])
	Lines.dress_line(sim, sim.teams[1])
	Rules.reset_players_for_faceoff(sim)
	for i in 12:
		var p := sim.entities[i]
		p.x = (p.x & 0xffff) - (0xf0 << 16)
		p.y = p.y & 0xffff
		sim.scratch_b = p.line_slot
		if p.timer_b == -0x64:
			p.timer_b = 0
		if p.line_slot >= 0:
			_faceoff_place(sim, p)
		p.flags2 &= 0x7f
	sim.scratch_ac = sim.scratch_ac & ~0xffff
	var ref := sim.referee
	if sim.faceoff_x > 0:
		ref.facing = 6
		ref.x = ((sim.faceoff_x + 0xf) << 16) | (ref.x & 0xffff)
	else:
		ref.facing = 2
		ref.x = ((sim.faceoff_x - 0xf) << 16) | (ref.x & 0xffff)
	ref.y = (sim.faceoff_y << 16) | (ref.y & 0xffff)
	ref.frame = 0x2c7 if ref.facing > 3 else 0x2bf
	ref.set_state_reset(Entity.State.REF_FACEOFF)
	ref.vx = 0
	ref.vy = 0
	ref.flags &= ~Entity.F_BUSY
	Anim.set_animation(ref, 0xc57)
	sim.sort_draw_order()
	sim.user1_slot = -1
	sim.user2_slot = -1
	if sim.user1_team != 0:
		sim.switch_to_nearest(e, 0)
	if sim.user2_team != 0:
		sim.switch_to_nearest(e, 2)
	sim.center_mouse()
	e.timer_a = sim.random(0x78) + 0xb4
	sim.faceoff_ready = [1, 4]
	sim.faceoff_side = [0x8000, 0xa800]
	sim.faceoff_digit = 7
	if not sim.ends_switched:
		sim.faceoff_side = [0x8800, 0xa000]
	sim.faceoff_dir = [-1, -1]

## the place of a player on the ice at the dot (ai_puck_faceoff2): the centre faces off, the others
## wait (FACEOFF_WAIT); the faceoff spot of his line slot (faceoff_lineup by the skaters on the
## ice, one more row with the goalie pulled), mirrored for the team attacking down; the
## defencemen (spots 0..2) squeeze towards the middle, the goalie stays in his crease, shaded
## towards a dot in his end; he faces the puck, in his standing frame
static func _faceoff_place(sim: Sim, p: Entity) -> void:
	var team := sim.team_of(p)
	var ls := p.line_slot
	if ls > 0:
		if ls == 4:
			team.carrier_history[0] = Entity.to_s8(p.roster_idx)
			team.carrier_history[1] = Entity.to_s16((team.carrier_history[1] & 0xff) | 0xff00)
			team.carrier_history[2] = Entity.to_s16((team.carrier_history[2] & 0xff) | 0xff00)
			team.flags &= ~8
			sim.scratch_a = Entity.State.FACEOFF
		else:
			sim.scratch_a = Entity.State.FACEOFF_WAIT
		p.set_state_reset(sim.scratch_a)
	var row := Entity.to_s16(-team.skaters_on_ice)
	if row > -6 and Entity.to_s16(team.goalie_request) < 0:
		row -= 1
	# the table only has even-strength rows down to 4 dressed; fewer (an
	# exhibition selection) share the 4-dressed row instead of running off it
	row = mini(row, -4)
	row = Entity.to_s16((row + 6) << 3)
	var flat := row + sim.scratch_b
	var idx: int = Tables.faceoff_lineup[flat >> 3][flat & 7]
	var spot: Array = Tables.faceoff_spots[idx]
	sim.scratch_a = spot[0]
	sim.scratch_b = spot[1]
	var up := (p.flags & Entity.F_ATTACK_UP) != 0
	if not up:
		sim.scratch_a = Entity.to_s16(-sim.scratch_a)
		sim.scratch_b = Entity.to_s16(-sim.scratch_b)
	var fx := sim.faceoff_x
	var fy := sim.faceoff_y
	if ls != 0:
		if idx * 2 <= 4:
			if (sim.scratch_a ^ fx) < 0:
				sim.scratch_b = Entity.to_s16(sim.scratch_b - (fy >> 3))
			sim.scratch_a = Entity.to_s16(sim.scratch_a - (fx >> 2))
		sim.scratch_a = Entity.to_s16(sim.scratch_a + fx)
		sim.scratch_b = Entity.to_s16(sim.scratch_b + fy)
	elif absi(fy) > 0x27 and up == (fy < 0):
		var d := absi(Entity.to_s16(fy - (-0x27 if up else 0x27)))
		sim.scratch_a = Entity.to_s16(sim.scratch_a + AIPuck._div_trunc(fx * d * 3, 0x1000))
	p.x = (sim.scratch_a << 16) | (p.x & 0xffff)
	p.y = (sim.scratch_b << 16) | (p.y & 0xffff)
	p.vx = 0
	p.vy = 0
	var puck := sim.puck
	p.facing = Tables.direction8(Entity.to_s16(puck.xi - sim.scratch_a), Entity.to_s16(puck.yi - sim.scratch_b))
	var f := p.facing if p.left_handed != 0 else (8 - p.facing) & 7
	if ls == 0:
		p.frame = f * 3 + 0x196
		sim.scratch_b = 1
		if p.facing == 2:
			p.facing = 1 if up else 3
		elif p.facing == 6:
			p.facing = 7 if up else 5
	elif ls == 4:
		p.frame = 0x167 if p.facing != 0 else 0x16c
		sim.scratch_b = 0
	else:
		p.frame = f * 5
		sim.scratch_b = 0x289
	p.flags2 &= ~Entity.F2_UNSELECTABLE
	p.flags &= ~Entity.F_BUSY
	Anim.set_animation(p, sim.scratch_b)

## the penalty shot branch of ai_puck_faceoff2 (0x51fc6): the user of the shooter's team takes the
## shooter, the defending goalie gets ready, a defending user controls nobody; play resumes and
## start_penalty_shot hands the puck to the shooter
static func _penalty_shot_faceoff(sim: Sim, e: Entity) -> void:
	sim.sort_draw_order()
	var pss := sim.penalty_shot_slot
	if sim.user1_slot != pss and sim.user2_slot != pss:
		var st := sim.penalty_shot_team + 1
		if sim.user1_team == st:
			sim.user1_slot = sim.find_switch_target(Entity.to_s16(pss), sim.user1_slot)
		elif sim.user2_team == st:
			sim.user2_slot = sim.find_switch_target(Entity.to_s16(pss), sim.user2_slot)
	var i := 0
	while i < 12:
		var p := sim.entities[i]
		if p.line_slot == 0 and ((1 if p.flags & Entity.F_PLAYER2 else 0) ^ sim.penalty_shot_team) != 0:
			break
		i += 1
	var g := sim.entities[i]
	g.pass_target = 0
	g.timer_f = 0
	g.timer_e = 0
	g.pass_ok = 0
	g.flags2 &= 0xdb
	g.flags &= ~Entity.F_ARRIVED
	var d := (1 if sim.penalty_shot_team == 0 else 0) + 1
	if sim.user1_team == d:
		if sim.user1_slot != -1:
			sim.user1_slot = sim.find_switch_target(-1, sim.user1_slot)
	elif sim.user2_team == d and sim.user2_slot != -1:
		sim.user2_slot = sim.find_switch_target(-1, sim.user2_slot)
	sim.center_mouse()
	InfoPanel.stop_music(sim)
	sim.faceoff_pending = false
	sim.whistle_ready = false
	sim.play_stopped = false
	e.flags2 &= ~Entity.F2_KNOCKED
	sim.misc_first_touch = true
	e.flags &= ~Entity.F_ARRIVED
	e.set_state(Entity.State.PUCK_NORMAL)
	Rules.start_penalty_shot(sim)

## ai_ref_penalty_shot (0x52fb0): the referee carries the puck to centre ice, puts it down, skates
## to the side and whistles once the shooter and the goalie are ready
static func ref_penalty_shot(sim: Sim, e: Entity) -> void:
	if e.flags & Entity.F_BUSY:
		return
	var puck := sim.puck
	if e.flags & Entity.F_STATE_ENTERED:
		e.flags &= ~Entity.F_STATE_ENTERED
		e.want_dir = 8
		e.dir_timer = 0
		e.timer_a = e.timer_a & ~0xff
		e.react_timer = Tables.direction8(Entity.to_s16(-e.xi), Entity.to_s16(-e.yi))     # +0x27: facing towards centre ice
		e.target_x = 0
		e.target_y = 0
		e.timer_b = 0
		e.flags2 |= Entity.F2_NO_COLLIDE
		e.push_x = 0
		e.push_y = 0
		sim.puck_carrier = Entity.Slot.REFEREE
		puck.vx = 0
		puck.vy = 0
		puck.vz = 0
		puck.z = (puck.z & 0xffff) - (100 << 16)
		Anim.set_animation(e, Anim.REF_GLIDE)
	if sim.penalty_shot_slot == -1:
		e.set_state(Entity.State.REF_PICKUP)
		return
	if e.timer_b == 100:
		return
	if e.timer_b == 1:
		# the puck is put down at centre ice
		sim.puck_carrier = -1
		puck.vz = 0
		puck.vy = 0
		puck.vx = 0
		puck.z &= 0xffff
		puck.y &= 0xffff
		puck.x &= 0xffff
		e.timer_b += 1
	var dx := e.xi - e.target_x
	var dy := e.yi - e.target_y
	if dx * dx + dy * dy < 0x40 and absi(e.vx) < 0x10 and absi(e.vy) < 0x10:
		if e.timer_b != 0:
			e.x = (e.target_x << 16) | (e.x & 0xffff)
			e.y = (e.target_y << 16) | (e.y & 0xffff)
			sim.scratch_ac = 6
		else:
			sim.scratch_ac = e.react_timer
		# the low byte of +0x26 counts the steps between turns
		var t := Entity.to_s8(e.timer_a) - 1
		e.timer_a = (e.timer_a & ~0xff) | (t & 0xff)
		if t >= 0:
			return
		e.timer_a = (e.timer_a & ~0xff) | ((t + 8) & 0xff)
		Anim.set_animation(e, Anim.REF_GLIDE)
		if (sim.scratch_ac & 0xffff) != (e.facing & 0xffff):
			var diff := (sim.scratch_ac - e.facing) & 7
			sim.scratch_ac = (sim.scratch_ac & ~0xffff) | diff
			e.facing = (e.facing + (1 if diff < 5 else -1)) & 7
			return
		e.vy = 0
		e.vx = 0
		if e.timer_b != 0:
			if sim.speech_busy or sim.clip != -1 or not Rules.all_players_arrived(sim):
				return
			sim.ref_phase = -1
			sim.play_sfx(0xa4)          # whistle: the shot may start
			e.timer_b = 100
			return
		# at centre ice: puts the puck down and moves to the side
		e.flags |= Entity.F_BUSY
		Anim.set_animation(e, 0xc03)
		e.target_x = 0x96
		e.target_y = 10 if (0 if sim.ends_switched else 1) == sim.penalty_shot_team else -10
		e.timer_b += 1
		sim.ref_phase = 0
		sim.action_hold_camera = false
		return
	sim.scratch_a = e.target_x
	sim.scratch_b = e.target_y
	AI.ref_skate_to_point(sim, e, e.target_x, e.target_y)

## ai_all_penalty_shot_wait (0x52db0): everybody but the shooter and the goalie skates to his
## bench and steps off the ice until the shot is over
static func penalty_shot_wait(sim: Sim, e: Entity) -> void:
	if e.flags & Entity.F_BUSY:
		return
	if e.timer_a == 100:
		e.frame = -1
		PuckLogic._set_x(e, -0xa8)
		return
	if sim.penalty_shot_phase == 0:
		return
	if e.flags & Entity.F_STATE_ENTERED:
		e.flags &= ~Entity.F_STATE_ENTERED
		e.want_dir = 8
		e.dir_timer = 0
		e.target_y = (0x41 if (e.flags & Entity.F_PLAYER2) else -0x32) + (2 - sim.random(4)) * 0xf
		e.target_x = -0xa8
		e.timer_a = 0
		e.timer_b = 0
		e.next_line_slot = -1
		e.next_roster = -1
	e.timer_a -= 1
	if e.timer_a < 0:
		e.timer_a += 8
		var dy := e.yi - e.target_y
		var dx := e.xi - e.target_x
		if absi(dy) < 0x29 and dx < 0x21:
			if _leave_at_bench(sim, e, dx):
				e.flags2 |= Entity.F2_UNSELECTABLE
				e.timer_b = -100
				e.timer_a = 100
			return
	if (e.flags & Entity.F_ARRIVED) == 0:
		AI.skate_towards(sim, e, e.target_x, e.target_y, 1 if (not sim.play_stopped and e.line_slot != 0) else 0)

## the common end of ai_all_penalty_shot_wait / ai_game_misconduct: at the boards the player turns
## towards the bench door (facing 4) and steps off (0x7bf, goalies 0xd2d). True once he is off.
static func _leave_at_bench(_sim: Sim, e: Entity, dx: int) -> bool:
	Anim.set_animation(e, 1 if e.line_slot == 0 else Anim.GLIDE)
	e.flags |= Entity.F_ARRIVED
	if e.facing != 4:
		e.facing = (e.facing + (1 if e.facing < 4 else -1)) & 7
	e.vy = 0
	e.vx = -0x800
	if dx > 0x10:
		return false
	e.vx = 0
	if e.facing != 4:
		return false
	e.vx = -0x800
	e.facing = 2
	Anim.set_animation(e, 0xd2d if e.line_slot == 0 else 0x7bf)
	e.flags |= Entity.F_BUSY
	return true

## ai_game_misconduct (0x4ab87): the player is thrown out: he skates to the bench door, turns to
## it and steps off; the lines are rebuilt without him (pick_player_for_position)
static func game_misconduct(sim: Sim, e: Entity) -> void:
	if e.flags & Entity.F_BUSY:
		return
	if e.timer_a == 100:
		e.flags2 &= ~Entity.F2_PENALIZED
		e.frame = -1
		e.set_state(Entity.State.INIT_PERIOD)
		return
	if e.flags & Entity.F_STATE_ENTERED:
		e.flags &= ~Entity.F_STATE_ENTERED
		e.flags2 |= Entity.F2_UNSELECTABLE
		if e.flags & Entity.F_USER:
			sim.switch_to_nearest(e, 0 if e.slot == sim.user1_slot else 2)
		e.want_dir = 8
		e.dir_timer = 0
		e.target_y = 0x24 if (e.flags & Entity.F_PLAYER2) else -0x1c
		e.target_x = -0xa8
		e.timer_a = 0
		e.flags2 |= Entity.F2_NO_COLLIDE
		e.push_x = 0
		e.push_y = 0
	e.timer_a = Entity.to_s16(e.timer_a - 1)
	if e.timer_a < 0:
		e.timer_a += 8
		var dy := Entity.to_s16(e.yi - e.target_y)
		sim.scratch_a = Entity.to_s16(e.xi - e.target_x)
		if absi(dy) <= 0x14 and sim.scratch_a <= 0x20:
			sim.scratch_b = 1 if e.line_slot == 0 else Anim.GLIDE
			Anim.set_animation(e, sim.scratch_b)
			e.flags |= Entity.F_ARRIVED
			if e.facing != 4:
				e.facing = (e.facing + (1 if e.facing < 4 else -1)) & 7
			e.vy = 0
			e.vx = -0x800
			if sim.scratch_a > 0x10:
				return
			e.vx = 0
			if e.facing != 4:
				return
			e.vx = -0x800
			e.facing = 2
			Anim.set_animation(e, 0xd2d if e.line_slot == 0 else 0x7bf)
			e.flags |= Entity.F_BUSY
			e.timer_a = 100
			if sim.period < 4 and not sim.game_over:
				sim.pick_player_for_position(1 if e.flags & Entity.F_PLAYER2 else 0, e.roster_idx)
			return
	if (e.flags & Entity.F_ARRIVED) == 0:
		AI.skate_towards(sim, e, e.target_x, e.target_y)

