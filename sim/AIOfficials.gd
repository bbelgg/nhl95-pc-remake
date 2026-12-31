class_name AIOfficials
## AI handlers for the penalty box (pen dopen expen) and the referee (rfaceoff rnorm rcallpen rpickup rgotofo rpointgoal rgetnew).
## Split out of sim/AI.gd (static handlers dispatched by AI.dispatch; shared
## helpers stay in AI).

# penalty box (pen dopen expen)
# --------------------------------------------------------------------------------------------

## ai_penalty_box (0x4adab): skate to the box at the boards (x = 0xa0, one seat per penalty)
static func penalty_box(sim: Sim, e: Entity) -> void:
	if e.flags & Entity.F_BUSY:
		return
	if e.flags & Entity.F_STATE_ENTERED:
		e.flags &= ~Entity.F_STATE_ENTERED
		e.flags2 |= Entity.F2_UNSELECTABLE
		if e.flags & Entity.F_USER:
			# the user takes the team mate nearest to the puck
			sim.switch_to_nearest(e, 0 if e.slot == sim.user1_slot else 2)
		e.want_dir = 8
		e.dir_timer = 0
		# the next free seat: the players already sitting in the box (penalized_count)
		var away := (e.flags & Entity.F_PLAYER2) != 0
		var seat := Entity.to_s8(sim.box_count[1 if away else 0]) & 0xf
		if seat > 2:
			seat = 2
		e.target_y = Sim._s16((seat + 3) * (0xb if away else -0xb))
		e.target_x = 0xa0
		e.timer_a = 0
		e.flags2 |= Entity.F2_NO_COLLIDE
		e.push_x = 0
		e.push_y = 0
	var dx := Sim._s16(e.xi - e.target_x)
	if absi(Sim._s16(e.yi - e.target_y)) > 0xc or dx < -0x18:
		AI.skate_towards(sim, e, e.target_x, e.target_y)
		return
	e.timer_a = Sim._s16(e.timer_a - 1)
	if e.timer_a >= 0:
		return
	e.timer_a += 8
	e.flags |= Entity.F_ARRIVED
	Anim.set_animation(e, Anim.GLIDE)
	var cmp := 4
	var hw := AIGoalie._heading_word(e)
	if cmp != hw:
		cmp = (cmp - hw) & 7
		AIGoalie._set_heading_word(e, (hw + (1 if cmp < 5 else -1)) & 7)
	sim.scratch_ac = cmp
	e.vy = 0
	e.vx = 0x1000
	if dx < -8:
		return
	e.vx = 0
	if cmp != AIGoalie._heading_word(e):
		return
	# over the boards into the box
	e.flags |= Entity.F_BUSY
	AIGoalie._set_heading_word(e, 2)
	Anim.set_animation(e, 0x7a1)
	e.flags2 &= ~Entity.F2_PENALIZED
	var team := sim.team_record(e)
	if team.skaters_on_ice > 4:
		team.skaters_on_ice -= 1
	e.set_state(Entity.State.DOOR_OPEN)

## ai_door_open (0x4affb): in the box: off the ice until the penalty expires
static func door_open(sim: Sim, e: Entity) -> void:
	if e.flags & Entity.F_BUSY:
		return
	# counted among the players in the box (penalty_box_update counts them afresh every step)
	var t := 1 if (e.flags & Entity.F_PLAYER2) else 0
	sim.box_count[t] = (sim.box_count[t] + 1) & 0xff
	e.line_slot = (e.line_slot & 0xff) | ~0xff      # high byte 0xff: hidden, still a skater slot
	e.frame = -1

## ai_exit_penalty_box (0x4b02d): steps back onto the ice next to the box
static func exit_penalty_box(sim: Sim, e: Entity) -> void:
	if e.flags & Entity.F_BUSY:
		return
	if e.flags & Entity.F_STATE_ENTERED:
		e.flags = (e.flags | Entity.F_ARRIVED) & ~(Entity.F_STATE_ENTERED | Entity.F_BACKWARDS)
		e.flags2 |= Entity.F2_UNSELECTABLE
		# stands up at his seat in the box (the count of the players still sitting there)
		var t := 1 if (e.flags & Entity.F_PLAYER2) else 0
		sim.box_count[t] = (sim.box_count[t] - 1) & 0xff
		var seat := Entity.to_s8(sim.box_count[t])
		if seat > 2:
			seat = 2
		e.y = ((0x21 + 11 * seat if t == 1 else -0x21 - 11 * seat) << 16) | (e.y & 0xffff)
		e.vx = 0
		e.vy = 0
		e.x = (0x9e << 16) | (e.x & 0xffff)
		AIGoalie._set_heading_word(e, 2)
		e.flags |= Entity.F_BUSY
		Anim.set_animation(e, 0x7bf)
		sim.sort_draw_order()
		return
	AIGoalie._set_heading_word(e, 4)
	e.next_roster = -1
	e.next_line_slot = -1
	e.flags &= ~(Entity.F_ARRIVED | Entity.F_USER)
	e.flags2 &= ~(Entity.F2_UNSELECTABLE | Entity.F2_NO_COLLIDE)
	e.vx = -0x1000
	AI.default_skate(sim, e)

# --------------------------------------------------------------------------------------------
# referee (rfaceoff rnorm rcallpen rpickup rgotofo rpointgoal rgetnew)
# --------------------------------------------------------------------------------------------

## ai_ref_faceoff (0x4dff7): stands at the dot facing the centres
static func ref_faceoff(sim: Sim, e: Entity) -> void:
	if e.flags & Entity.F_BUSY or sim.injury_stoppage or (sim.clock_seconds == 0 and sim.clock_sub == 0):
		return
	if e.flags & Entity.F_STATE_ENTERED:
		e.flags &= ~Entity.F_STATE_ENTERED
		e.facing = 2 if sim.faceoff_x <= 0 else 6
		Anim.set_animation(e, 0xc57)
		e.flags &= ~Entity.F_ARRIVED
		e.flags2 &= ~Entity.F2_NO_COLLIDE
	if not sim.faceoff_pending:
		e.x = ((sim.faceoff_x + (-0xf if sim.faceoff_x <= 0 else 0xf)) << 16) | (e.x & 0xffff)
		e.y = (sim.faceoff_y << 16) | (e.y & 0xffff)
		e.vy = 0
		e.vx = 0

## ai_ref_normal (0x4e0bd): keeps up with the play along the boards
static func ref_normal(sim: Sim, e: Entity) -> void:
	if e.flags & Entity.F_BUSY:
		return
	if sim.clock_seconds == 0 and sim.clock_sub == 0:
		sim.apply_skating(e, 8)
		return
	if e.flags & Entity.F_STATE_ENTERED:
		e.flags &= ~Entity.F_STATE_ENTERED
		Anim.set_animation(e, Anim.REF_GLIDE)
	var puck := sim.puck
	var side := -1 if e.xi <= 0 else 1
	if absi(puck.xi) < 0x32 and absi(puck.yi) >= 0xad and absi(puck.yi) <= 0xe7:
		e.target_x = side * 0x46
		e.target_y = -0xed if puck.yi <= 0 else 0xed
	elif absi(puck.yi) < 99 or (sim.puck_carrier >= 0 and sim.puck_carrier < 12 and (puck.yi < 0) == ((sim.entities[sim.puck_carrier].flags & Entity.F_ATTACK_UP) != 0)):
		e.target_x = side * 0x90
		if absi(e.yi - sim.camera_y) >= 0x33:
			e.target_y = sim.camera_y
	else:
		e.target_x = side * 0x78
		e.target_y = -0xe8 if puck.yi <= 0 else 0xe8
	AI.skate_towards(sim, e, e.target_x, e.target_y, 2)

## ai_ref_call_penalty (0x4eb04): for a call with a signal the referee skates to the side (0xa0, 0),
## turns step by step to the signal's direction and signals it (busy); a goal (7) is announced
## (announce_goal: the team the puck is in the net of, the last three carriers); then REF_PICKUP.
## (After a turn the original compares the size of the turn with the new heading, so now and then
## the signal comes a step early.)
static func ref_call_penalty(sim: Sim, e: Entity) -> void:
	if e.flags & Entity.F_BUSY:
		return
	var inf := sim.ref_infraction
	if e.flags & Entity.F_STATE_ENTERED:
		e.flags &= ~Entity.F_STATE_ENTERED
		if Tables.ref_signal_dir[inf] < 0:
			if inf == Rules.INF_GOAL:
				var t := 1 if (sim.puck.yi < 0) != sim.ends_switched else 0
				var team := sim.teams[t]
				var a1: int = team.carrier_history[1] if team.carrier_history[1] >= 0 else -1
				var a2: int = team.carrier_history[2] if team.carrier_history[2] >= 0 else -1
				InfoPanel.announce_goal(sim, t, team.carrier_history[0], a1, a2)
			e.set_state(Entity.State.REF_PICKUP)
			return
		e.want_dir = 8
		e.dir_timer = 0
		e.target_y = 0
		e.target_x = 0xa0
		e.timer_a = 0
		e.flags2 |= Entity.F2_NO_COLLIDE
		e.push_x = 0
		e.push_y = 0
	if absi(Sim._s16(e.yi - e.target_y)) > 0xc or Sim._s16(e.xi - e.target_x) < -0x14:
		AI.ref_skate_to_point(sim, e, e.target_x, e.target_y)
		return
	e.timer_a = Sim._s16(e.timer_a - 1)
	if e.timer_a >= 0:
		return
	e.timer_a += 8
	Anim.set_animation(e, Anim.REF_GLIDE)
	var cmp: int = Tables.ref_signal_dir[inf]
	var hw := AIGoalie._heading_word(e)
	if cmp != hw:
		cmp = (cmp - hw) & 7
		AIGoalie._set_heading_word(e, (hw + (1 if cmp < 5 else -1)) & 7)
	sim.scratch_ac = (sim.scratch_ac & 0xffff0000) | (cmp & 0xffff)
	e.vy = 0
	e.vx = 0
	if cmp != AIGoalie._heading_word(e):
		return
	e.flags |= Entity.F_BUSY
	# (the original reads a dword and keeps its high word: the entry after the call's)
	Anim.set_animation(e, Tables.ref_signal_anim[inf + 1])
	e.set_state(Entity.State.REF_PICKUP)

## ai_ref_pickup_puck (0x4ed7c): the referee picks the puck up after the whistle. While the
## panel opens with a clip (not the fans' or the clapping) he waits, and once it is up says the
## goal; with more calls queued he signals them (ref_phase -1); a puck out of the rink: a new one
## (REF_GET_NEW_PUCK). On entering: after an injury, at 0:00 or a decided overtime straight to the
## faceoff; else everybody to the faceoff (all_goto_positions) and, by the call: a goalie's frozen
## puck queues its event or shows the SAVED clip, a goal checks the milestones, the others bring the
## announcements. Then he skates to the puck (leading it, stopping short of the goal line in
## front of a net, at the net's mouth for a puck in the net), turns to it and picks it up (carrier
## 16, held up out of sight); after 0x258 steps he takes a new one.
static func ref_pickup(sim: Sim, e: Entity) -> void:
	if e.flags & Entity.F_BUSY:
		return
	var puck := sim.puck
	if sim.clip != InfoPanel.CLIP_CLAP and sim.clip != InfoPanel.CLIP_FAN_ANTHEM and sim.panel >= 0 and sim.panel < InfoPanel.HELD:
		Anim.set_animation(e, Anim.REF_GLIDE)
		if sim.panel < 0xec or sim.goal_call.is_empty():
			return
		var g: Array = sim.goal_call
		# say_goal_wrapper: with sound and speech on, in a game with statistics
		# (the assists counted as the bytes not 0xff, the first one's number said first: a second
		# assist without a first says the number of record 0xff)
		if sim.sound_enabled and (sim.settings2 & 1) != 0 and not sim.no_stats:
			var count := (1 if (int(g[2]) & 0xff) != 0xff else 0) + (1 if (int(g[3]) & 0xff) != 0xff else 0)
			var assists: Array = [Speech.number(sim, g[0], int(g[2]) & 0xff), Speech.number(sim, g[0], int(g[3]) & 0xff)]
			Speech.say(sim, Speech.goal(Speech.abbrev(sim, g[0]), Speech.number(sim, g[0], int(g[1]) & 0xff), assists.slice(0, count)))
		sim.goal_call = []
		if sim.period >= 3:
			sim.panel = 0x38
		return
	if Rules.inf_type(sim, 0) != 0:
		Anim.set_animation(e, Anim.REF_GLIDE)
		sim.ref_phase = -1
		return
	if absi(puck.xi) > 0xa0 or absi(puck.yi) > 0x112:
		e.set_state(Entity.State.REF_GET_NEW_PUCK)
		return
	if e.flags & Entity.F_STATE_ENTERED:
		if sim.injury_stoppage or (sim.clock_seconds == 0 and sim.clock_sub == 0) \
				or (sim.period == 3 and sim.teams[0].goals != sim.teams[1].goals):
			sim.ref_phase = -1
			if sim.panel == InfoPanel.HELD:
				sim.panel = InfoPanel.CLOSING
			puck.set_state(Entity.State.PUCK_FACEOFF)
			e.set_state(Entity.State.REF_FACEOFF)
			return
		sim.ref_phase = 1
		e.flags &= ~Entity.F_STATE_ENTERED
		Rules.all_goto_positions(sim)
		e.want_dir = 8
		e.dir_timer = 0
		e.timer_a = 0
		e.timer_b = 0
		e.flags2 |= Entity.F2_NO_COLLIDE
		e.push_x = 0
		e.push_y = 0
		Anim.set_animation(e, Anim.REF_GLIDE)
		var inf := sim.ref_infraction
		var announce := true
		if inf == Rules.INF_GOALIE_HOLD:
			if Rules.ref_queue_infraction_event(sim):
				announce = false
			elif sim.ref_infraction_slot >= 0 and sim.entities[sim.ref_infraction_slot].save_result != 0 and not sim.save_clip_shown:
				sim.entities[sim.ref_infraction_slot].save_result = 0
				announce = false
				InfoPanel.load_clip(sim, InfoPanel.CLIP_SAVE)
				if sim.clip != -1:
					sim.save_clip_shown = true      # once a period
					InfoPanel.open(sim)
					return
		elif inf == Rules.INF_GOAL:
			if sim.no_stats:
				sim.period_over = 1
				return
			Rules.goal_milestone_check(sim)
			announce = false
		if announce and InfoPanel.ref_announcements(sim):
			return
		if sim.panel == InfoPanel.HELD:
			sim.panel = InfoPanel.CLOSING
	if sim.deferred:
		return
	if sim.puck_carrier >= 0:
		sim.puck_carrier = -1
		puck.set_state(Entity.State.PUCK_IDLE)
	if e.timer_b > 0x258:
		# took too long: a new puck
		sim.puck_carrier = Entity.Slot.REFEREE
		puck.vx = 0
		puck.vy = 0
		puck.vz = 0
		puck.z = (100 << 16) | (puck.z & 0xffff)
		e.set_state(Entity.State.REF_GOTO_FACEOFF)
		return
	var a: int
	var b: int
	var in_net := absi(puck.xi) == 6 and absi(puck.yi) == 0xf0
	if in_net:
		e.target_x = puck.xi
		e.target_y = -0xe3 if puck.yi < 0 else 0xe3
		a = Sim._s16(e.xi - e.target_x)
		b = Sim._s16(e.yi - (-0xee if puck.yi < 0 else 0xee))
	else:
		e.target_x = Sim._s16(puck.xi + (Sim._s16(puck.vx) >> 7))
		e.target_y = Sim._s16(puck.yi + (Sim._s16(puck.vy) >> 7))
		var dv := Tables.direction8(Sim._s16(puck.vx), Sim._s16(puck.vy))
		var dp := Tables.direction8(Sim._s16(e.xi - puck.xi), Sim._s16(e.yi - puck.yi))
		if dv > 7 or dp > 7 or dp == dv:
			e.target_x = puck.xi
			e.target_y = puck.yi
		# not across a goal line: where the way to the lead crosses it, stay with the puck
		for gl: int in [0xe8, -0xe8]:
			var ty := e.target_y
			if ((ty - gl) ^ (puck.yi - gl)) < 0:
				var c: int = (gl - puck.yi) * (e.target_x - puck.xi)
				if ty - puck.yi != 0:
					c = AIPuck._div_trunc(c, ty - puck.yi)
				if absi(Sim._s16(puck.xi + c)) < 0x19:
					e.target_x = puck.xi
					e.target_y = puck.yi
		a = Sim._s16(e.xi - puck.xi)
		b = Sim._s16(e.yi - puck.yi)
	sim.scratch_b = b
	var close := absi(a) <= 0xc and absi(b) <= 0xc and not (in_net and absi(e.yi) > 0xe8)
	if close:
		e.timer_a = Sim._s16(e.timer_a - 1)
		if e.timer_a >= 0:
			return
		e.timer_a += 8
		Anim.set_animation(e, Anim.REF_GLIDE)
		var want := Tables.direction8(Sim._s16(puck.xi - e.xi), Sim._s16(puck.yi - e.yi))
		sim.scratch_ac = want
		var hw := AIGoalie._heading_word(e)
		if want >= 8 or ((want - hw + 1) & 7) <= 2:
			e.vy = 0
			e.vx = 0
			sim.puck_carrier = Entity.Slot.REFEREE
			puck.vx = 0
			puck.vy = 0
			puck.vz = 0
			puck.z = (-100 * 0x10000) | (puck.z & 0xffff)
			if want < 8:
				AIGoalie._set_heading_word(e, want)
			e.flags |= Entity.F_BUSY
			Anim.set_animation(e, 0xc03)        # picks the puck up
			e.set_state(Entity.State.REF_GOTO_FACEOFF)
			return
		var rel := (want - hw) & 7
		sim.scratch_ac = rel
		AIGoalie._set_heading_word(e, (hw + (1 if rel < 5 else -1)) & 7)
	e.timer_b = Sim._s16(e.timer_b + 1)
	AI.ref_skate_to_point(sim, e, e.target_x, e.target_y)

## ai_ref_goto_faceoff (0x4f5bf): the referee takes the puck (carrier 16, held up out of sight)
## to the faceoff dot, stands beside it (0xf towards the middle) and turns to face it every 8
## steps; once the announcer is quiet and no clip plays he drops it (ref_phase -1, REF_FACEOFF).
## During a penalty shot: REF_PENALTY_SHOT.
static func ref_goto_faceoff(sim: Sim, e: Entity) -> void:
	if sim.penalty_shot_phase != 0:
		e.set_state(Entity.State.REF_PENALTY_SHOT)
		return
	if e.flags & Entity.F_BUSY:
		return
	var puck := sim.puck
	if e.flags & Entity.F_STATE_ENTERED:
		e.flags &= ~Entity.F_STATE_ENTERED
		e.want_dir = 8
		e.dir_timer = 0
		e.timer_a = 0
		e.target_x = Sim._s16(sim.faceoff_x + (-0xf if sim.faceoff_x <= 0 else 0xf))
		e.target_y = sim.faceoff_y
		e.flags2 |= Entity.F2_NO_COLLIDE
		e.push_x = 0
		e.push_y = 0
		sim.puck_carrier = Entity.Slot.REFEREE
		puck.vx = 0
		puck.vy = 0
		puck.vz = 0
		puck.z = (-100 * 0x10000) | (puck.z & 0xffff)
		Anim.set_animation(e, Anim.REF_GLIDE)
	var dx := e.xi - e.target_x
	var dy := e.yi - e.target_y
	if dx * dx + dy * dy < 0x40 and absi(e.vx) < 0x10 and absi(e.vy) < 0x10:
		e.x = (e.target_x << 16) | (e.x & 0xffff)
		e.y = (e.target_y << 16) | (e.y & 0xffff)
		e.timer_a = Sim._s16(e.timer_a - 1)
		if e.timer_a >= 0:
			return
		e.timer_a += 8
		Anim.set_animation(e, Anim.REF_GLIDE)
		var want := 2 if sim.faceoff_x <= 0 else 6
		sim.scratch_ac = want
		var hw := AIGoalie._heading_word(e)
		if want != hw:
			var rel := (want - hw) & 7
			sim.scratch_ac = rel
			AIGoalie._set_heading_word(e, (hw + (1 if rel < 5 else -1)) & 7)
			return
		e.vy = 0
		e.vx = 0
		if sim.speech_busy or sim.clip != -1:
			return
		sim.ref_phase = -1
		e.set_state(Entity.State.REF_FACEOFF)
		return
	AI.ref_skate_to_point(sim, e, e.target_x, e.target_y)

## ai_ref_point_goal (0x4f7d0): after a goal the referee points at the net
static func ref_point_goal(sim: Sim, e: Entity) -> void:
	if e.flags & Entity.F_BUSY:
		return
	if e.flags & Entity.F_STATE_ENTERED:
		e.flags &= ~Entity.F_STATE_ENTERED
		e.want_dir = 8
		e.dir_timer = 0
		e.timer_a = 0
		e.target_y = -0xe6 if sim.puck.yi <= 0 else 0xe6
		e.target_x = -0x32 if e.xi <= 0 else 0x32
		e.flags2 |= Entity.F2_NO_COLLIDE
		e.push_x = 0
		e.push_y = 0
	if absi(Sim._s16(e.yi - e.target_y)) <= 0xc and absi(e.yi) <= absi(e.target_y) and absi(Sim._s16(e.xi - e.target_x)) <= 0xc:
		e.timer_a = Sim._s16(e.timer_a - 1)
		if e.timer_a >= 0:
			return
		e.timer_a += 8
		Anim.set_animation(e, Anim.REF_GLIDE)
		var want := Tables.direction8(Sim._s16(-e.xi), Sim._s16(e.target_y - e.yi))
		sim.scratch_ac = want
		var hw := AIGoalie._heading_word(e)
		if want != hw:
			var rel := (want - hw) & 7
			sim.scratch_ac = rel
			AIGoalie._set_heading_word(e, (hw + (1 if rel < 5 else -1)) & 7)
			return
		e.vx = 0
		e.vy = 0
		e.flags |= Entity.F_BUSY
		Anim.set_animation(e, 0xc1b)       # points at the goal
		e.set_state(Entity.State.REF_CALL_PENALTY)
		return
	AI.ref_skate_to_point(sim, e, e.target_x, e.target_y)

## ai_ref_get_new_puck (0x4e8ef): after a routine stoppage the referee sends everybody to their
## places (all_goto_positions), skates to the side (0xa0, 0) for a new puck, faces it and holds
## it up (busy), then REF_GOTO_FACEOFF; the stoppage may bring an announcement or a crowd clip
## (ref_check_announcements). After an injury, at 0:00 or once overtime is decided the faceoff
## follows at once (the open panel starts to close).
static func ref_get_new_puck(sim: Sim, e: Entity) -> void:
	if e.flags & Entity.F_BUSY:
		return
	if e.flags & Entity.F_STATE_ENTERED:
		if sim.injury_stoppage or (sim.clock_seconds == 0 and sim.clock_sub == 0) \
				or (sim.period == 3 and sim.teams[0].goals != sim.teams[1].goals):
			sim.ref_phase = -1
			if sim.panel == InfoPanel.HELD:
				sim.panel = InfoPanel.CLOSING
			sim.puck.set_state(Entity.State.PUCK_FACEOFF)
			e.set_state(Entity.State.REF_FACEOFF)
			return
		sim.ref_phase = 1
		e.flags &= ~Entity.F_STATE_ENTERED
		Rules.all_goto_positions(sim)
		e.want_dir = 8
		e.dir_timer = 0
		e.target_y = 0
		e.target_x = 0xa0
		e.timer_a = 0
		e.flags2 |= Entity.F2_NO_COLLIDE
		e.push_x = 0
		e.push_y = 0
		Anim.set_animation(e, Anim.REF_GLIDE)
		if InfoPanel.ref_announcements(sim):
			return
		if sim.panel == InfoPanel.HELD:
			sim.panel = InfoPanel.CLOSING
	if absi(Sim._s16(e.yi - e.target_y)) > 6 or Sim._s16(e.xi - e.target_x) < -0xa:
		AI.ref_skate_to_point(sim, e, e.target_x, e.target_y)
		return
	e.timer_a = Sim._s16(e.timer_a - 1)
	if e.timer_a >= 0:
		return
	e.timer_a += 8
	Anim.set_animation(e, Anim.REF_GLIDE)
	var cmp := 2
	var hw := AIGoalie._heading_word(e)
	if cmp != hw:
		cmp = (cmp - hw) & 7
		AIGoalie._set_heading_word(e, (hw + (1 if cmp < 5 else -1)) & 7)
	sim.scratch_ac = cmp
	e.vy = 0
	e.vx = 0
	if cmp != AIGoalie._heading_word(e):
		return
	e.flags |= Entity.F_BUSY
	Anim.set_animation(e, 0xc1b)
	e.set_state(Entity.State.REF_GOTO_FACEOFF)
