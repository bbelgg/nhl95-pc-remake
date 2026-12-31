class_name AI
## The AI state machine: ports of the `ai_*` handlers dispatched by sim_update_players through
## ai_state_handlers[state]. Every player, the puck, its shadow and the referee run one handler per
## step. States and handlers are listed in assets/original_gamefiles/STRUCTURES.md; the mapping below follows
## ai_state_names. The anthem, the goal celebration, the three stars and the cup ceremony are in
## Ceremonies.gd.

static func dispatch(sim: Sim, e: Entity) -> void:
	match e.state():
		Entity.State.DEF_OFFENSE: def_offense(sim, e)
		Entity.State.DEF_DEFENSE: def_defense(sim, e)
		Entity.State.WING_DEFENSE: wing_defense(sim, e)
		Entity.State.WING_OFFENSE: wing_offense(sim, e)
		Entity.State.CENTER_DEFENSE: center_defense(sim, e)
		Entity.State.CENTER_OFFENSE: center_offense(sim, e)
		Entity.State.CELEBRATE: Ceremonies.celebrate(sim, e)
		Entity.State.GOALIE: AIGoalie.goalie(sim, e)
		Entity.State.GOALIE_GET_PUCK: AIGoalie.goalie_get_puck(sim, e)
		Entity.State.PUCK_CARRIER: AIPuck.puck_carrier(sim, e)
		Entity.State.NEAREST: AIPuck.nearest_to_puck(sim, e)
		Entity.State.SHOOT: AIPuck.shoot(sim, e)
		Entity.State.PASS_RECEIVER: AIPuck.pass_receiver(sim, e)
		Entity.State.FACEOFF_WAIT: AIFaceoff.faceoff_wait(sim, e)
		Entity.State.FACEOFF: AIFaceoff.faceoff(sim, e)
		Entity.State.PUCK_NORMAL: AIFaceoff.puck_normal(sim, e)
		Entity.State.PUCK_SHADOW: AIFaceoff.puck_shadow(sim, e)
		Entity.State.PUCK_IDLE: PuckLogic.puck_flat(sim, e)
		Entity.State.PUCK_FACEOFF: AIFaceoff.puck_faceoff(sim, e)
		Entity.State.PUCK_FACEOFF2: AIFaceoff.puck_faceoff2(sim, e)
		Entity.State.REF_FACEOFF: AIOfficials.ref_faceoff(sim, e)
		Entity.State.REF_NORMAL: AIOfficials.ref_normal(sim, e)
		Entity.State.REF_CALL_PENALTY: AIOfficials.ref_call_penalty(sim, e)
		Entity.State.REF_PICKUP: AIOfficials.ref_pickup(sim, e)
		Entity.State.REF_GOTO_FACEOFF: AIOfficials.ref_goto_faceoff(sim, e)
		Entity.State.REF_POINT_GOAL: AIOfficials.ref_point_goal(sim, e)
		Entity.State.REF_GET_NEW_PUCK: AIOfficials.ref_get_new_puck(sim, e)
		Entity.State.ALL_GOTO_FACEOFF: AIFaceoff.all_goto_faceoff(sim, e)
		Entity.State.BENCH: Lines.bench(sim, e)
		Entity.State.EXIT_BENCH: Lines.exit_bench(sim, e)
		Entity.State.BENCH_WAIT: Lines.bench_wait(sim, e)
		Entity.State.PENALTY_BOX: AIOfficials.penalty_box(sim, e)
		Entity.State.DOOR_OPEN: AIOfficials.door_open(sim, e)
		Entity.State.EXIT_PENALTY_BOX: AIOfficials.exit_penalty_box(sim, e)
		Entity.State.INIT_PERIOD: AIFaceoff.init_period(sim, e)
		Entity.State.BREAKAWAY: AIPuck.breakaway(sim, e)
		Entity.State.ANTHEM: Ceremonies.anthem(sim, e)
		Entity.State.LINEUP: Ceremonies.lineup_player(sim, e)
		Entity.State.REF_ANTHEM: Ceremonies.ref_anthem(sim, e)
		Entity.State.THREE_STARS: Ceremonies.three_stars(sim, e)
		Entity.State.REF_THREE_STARS: Ceremonies.ref_three_stars(sim, e)
		Entity.State.STANLEY_CUP: Ceremonies.stanley_cup(sim, e)
		Entity.State.GET_CUP: Ceremonies.get_cup(sim, e)
		Entity.State.PUCK_GIVE_CUP: Ceremonies.puck_give_cup(sim, e)
		Entity.State.REF_PENALTY_SHOT: AIFaceoff.ref_penalty_shot(sim, e)
		Entity.State.PENALTY_SHOT_WAIT: AIFaceoff.penalty_shot_wait(sim, e)
		Entity.State.GAME_MISCONDUCT: AIFaceoff.game_misconduct(sim, e)
		_:
			# states that are not ported: back to the default role
			if e.slot < 12 and e.line_slot >= 0:
				set_default_state(sim, e)

# --------------------------------------------------------------------------------------------
# shared helpers
# --------------------------------------------------------------------------------------------

## set_default_state (0x5a2f8): the positional state of the player's line slot
static func set_default_state(_sim: Sim, e: Entity) -> void:
	if e.line_slot >= 0 and e.line_slot < 7:
		e.set_state(Tables.position_default_state[e.line_slot])

## skate_idle (0x5e9ab)
static func skate_idle(sim: Sim, e: Entity) -> void:
	if (e.flags & (Entity.F_BUSY | Entity.F_USER)) == 0:
		sim.apply_skating(e, 8)

## ai_default_skate (0x4d509): leave the current handler to the one below on the stack
static func default_skate(_sim: Sim, e: Entity) -> void:
	e.push_state()

## the usual preamble of a positional handler; returns false when the handler must stop
static func role_preamble(sim: Sim, e: Entity, offense_entry := false) -> bool:
	if e.flags & Entity.F_BUSY:
		return false
	if Lines.handle_line_change(sim, e):
		return false
	if sim.play_stopped:
		skate_idle(sim, e)
		return false
	if e.flags & Entity.F_USER:
		return false
	if e.flags & Entity.F_STATE_ENTERED:
		e.flags &= ~Entity.F_STATE_ENTERED
		if offense_entry:
			# ai_wing_offense / ai_center_offense: the high byte of +0x2e set, the zone unknown
			e.timer_b = Entity.to_s16((e.timer_b & 0xff) | 0xff00)
		e.timer_a = 0
		e.want_dir = 8           # (the word +0x28: the direction timer too)
		e.dir_timer = 0
	return true

## net_zone_flags (0x5f04e): outcodes of the player (fe) and his target (ft) against the box
## lo <= y < hi, -hw <= x < hw around a net: 4 below lo, 1 at or above hi, 2 right, 8 left.
## ok is false when both are outside on the same side (the straight line cannot cross the box).
static func net_zone_flags(ex: int, ey: int, tx: int, ty: int, lo: int, hi: int, hw: int) -> Array:
	var fe := 0
	var ft := 0
	if ey < lo:
		fe = 4
		if ty < lo:
			return [false, fe, ft]
	elif ty < lo:
		ft = 4
	if ey < hi:
		if ty >= hi:
			ft = 1
	else:
		fe = 1
		if ty >= hi:
			return [false, fe, ft]
	if ex < hw:
		if tx >= hw:
			ft |= 2
	else:
		fe |= 2
		if tx >= hw:
			return [false, fe, ft]
	if ex < -hw:
		fe |= 8
		if tx < -hw:
			return [false, fe, ft]
	elif tx < -hw:
		ft |= 8
	return [true, fe, ft]

## ai_choose_direction (0x5f151): a skater whose straight path to (tx, ty) would cross a net goes
## around it: the target is replaced by a point beside the post (x = +-(0x2c + m)), in front of the
## net (fy), behind it (by = +-0xfd) or on the goal line. The top net is handled mirrored (y negated,
## outcodes 4 and 1 swapped) so 4 always means behind the net and 1 in front of it. Ported from the
## assembly, including the comparisons of x with the goalie's y (0x5f496, 0x5f611) and the
## asymmetric cases 2/8 and 6/12 of the outcode switch.
static func choose_direction(sim: Sim, e: Entity, tx: int, ty: int) -> Vector2i:
	var goalie_like := e.line_slot == 0 or e.state() == Entity.State.ALL_GOTO_FACEOFF
	var m := -6 if goalie_like else 10
	if sim.play_stopped and e.slot == Entity.Slot.REFEREE:
		if absi(ty) < 0xe8 and (e.yi ^ ty) >= 0:
			return Vector2i(tx, ty)
	var x := e.xi
	var ey := e.yi
	var mtx := tx
	var mty := ty
	var hw := 0x2c + (-8 if goalie_like else 0)
	var near := 6 if goalie_like else 0x23
	var r := net_zone_flags(x, ey, mtx, mty, 0xe8 - near, 0xfc, hw)
	var by: int        # behind the net (edx)
	var fy: int        # in front of the net (eax)
	var gl: int        # goal line
	var goalie_team: Team
	var fe: int
	var ft: int
	var attack_up := (e.flags & Entity.F_ATTACK_UP) != 0
	if r[0]:
		by = 0xfd
		fy = 0xe8 - (7 if goalie_like else 0x24)
		ey = -ey
		mty = -mty
		gl = 0xe8
		goalie_team = sim.opponents_of(e) if attack_up else sim.team_of(e)
		fe = r[1]
		ft = r[2]
		if fe & 5:
			fe ^= 5
		if ft & 5:
			ft ^= 5
	else:
		r = net_zone_flags(x, ey, mtx, mty, -0xfc, near - 0xe8, hw)
		if not r[0]:
			return Vector2i(tx, ty)
		by = -0xfd
		fy = (7 if goalie_like else 0x24) - 0xe8
		gl = -0xe8
		goalie_team = sim.team_of(e) if attack_up else sim.opponents_of(e)
		fe = r[1]
		ft = r[2]
	var gs := goalie_team.goalie_slot
	var g: Entity = sim.entities[gs] if gs >= 0 else null
	var right := m + 0x2c          # A
	var left := -0x2c - m          # B
	var left1 := left + 1
	# results (the original writes the words of the target in place)
	var ox := tx
	var oy := ty
	if ft == 0:
		if ey < -0xe8:
			# behind the goal line, the target inside the box (0x5f4a9)
			if mty < -0xe8:
				return Vector2i(ox, oy)
			if x < left1:
				ox = left
			elif x >= right:
				ox = right
			else:
				oy = by
				if tx >= 0:
					if right > tx:
						ox = right
				elif left1 <= tx:
					ox = left
			if absi(x) > 0x26:
				oy = fy
			return Vector2i(ox, oy)
		if goalie_like:
			if mty < -0xe8:
				return Vector2i(ox, oy)
			oy = fy
			if tx >= 0:
				if right > tx:
					ox = right
			elif left1 <= tx:
				ox = left
			if absi(x) > 0x26:
				oy = by
			return Vector2i(ox, oy)
		if mty >= -0xe8:
			# 0x5f46c
			if g == null:
				return Vector2i(ox, oy)
			if x < tx:
				if x < g.xi:
					oy = fy
			elif x >= g.yi:
				oy = fy
			return Vector2i(ox, oy)
		oy = fy
		return _around_post(x, tx, g, right, left, by, ox, oy, true)
	match fe:
		0:
			if ey < -0xe8:
				# 0x5f643
				if x < left1:
					ox = left
				elif x >= right:
					ox = right
				else:
					oy = by
					if tx >= 0:
						if right > tx:
							ox = right
					elif left1 <= tx:
						ox = left
				return Vector2i(ox, oy)
			if goalie_like:
				if ft & 1:
					return Vector2i(ox, oy)
				oy = fy
				if tx >= 0:
					if right > tx:
						ox = right
				elif left1 <= tx:
					ox = left
				return Vector2i(ox, oy)
			if mty < -0xe8:
				# 0x5f602
				oy = gl
				if g != null:
					ox = left if x < g.yi else right
				elif tx >= 0:
					if right > tx:
						ox = right
				elif left1 <= tx:
					ox = left
				return Vector2i(ox, oy)
			return _around_post(x, tx, g, right, left, by, ox, oy, false)
		1:
			oy = fy
			if ft & 4:
				return Vector2i(ox, oy)
			if tx >= 0:
				if tx < right:
					ox = right
			elif tx >= left1:
				ox = left
		2:
			ox = right
			if (ft & 5) == 0:
				oy = fy
		3:
			if ft == 8:
				oy = fy
			else:
				ox = right
		4:
			oy = by
			if ft & 1:
				if tx >= 0:
					if tx < right:
						ox = right
				elif tx >= left1:
					ox = left
		6:
			if ft != 8:
				ox = right
			else:
				oy = by
		8:
			ox = left
			if ft & 5:
				oy = fy
		9:
			if ft == 2:
				oy = fy
			else:
				ox = left
		12:
			if ft == 2:
				oy = by
	return Vector2i(ox, oy)

## the shared tail of ai_choose_direction (0x5f411..0x5f467, 0x5f5c4..0x5f5fd): pass the post on
## the side away from the goalie, or on the player's side when he is wide of the net. `limit` is
## the 0x5f431 variant, which gives up when the player is already wide of the post.
static func _around_post(x: int, tx: int, g: Entity, right: int, left: int, by: int, ox: int, oy: int, limit: bool) -> Vector2i:
	if g != null and ((tx - g.xi) ^ (x - tx)) < 0:
		ox = left if x < g.xi else right
	elif absi(x) >= right:
		if limit:
			return Vector2i(ox, oy)
	else:
		ox = left if x < 0 else right
	if absi(x) > 0x26:
		oy = by
	return Vector2i(ox, oy)

## ai_skate_towards (0x5e93b): re-evaluates the direction every 12 steps: around the nets
## (ai_choose_direction), standing (9) within 0xc of the point unless still short of the real
## target without moving; `mode` adjusts it (1 = ai_near_carrier_check, 2 = ai_ref_positioning,
## 3 = carrier_scan_opponents). Standing still he turns a step towards the puck (the camera target
## while the puck's flags2 bit 0 is set). The scratch words carry the target in and the direction
## (or the turn) and the y out, as in the original.
static func skate_towards(sim: Sim, e: Entity, tx: int, ty: int, mode: int = 0) -> void:
	sim.scratch_a = tx
	sim.scratch_b = ty
	e.dir_timer = Entity.to_s8(e.dir_timer - 1)
	if e.dir_timer < 0:
		e.dir_timer += 12
		var t := choose_direction(sim, e, tx, ty)
		var px := e.xi + Entity.to_s8(e.vx >> 8)
		var py := e.yi + Entity.to_s8(e.vy >> 8)
		var dx := Sim._s16(t.x - px)
		var dy := Sim._s16(t.y - py)
		sim.scratch_a = dx
		sim.scratch_b = dy
		var dir: int
		if absi(dx) <= 0xc and absi(dy) <= 0xc and (absi(tx - px) <= 0xc or e.vx != 0) and (absi(ty - py) <= 0xc or e.vy != 0):
			dir = 9
		else:
			dir = Tables.direction8(dx, dy)
		sim.scratch_a = dir
		if mode == 1:
			dir = near_carrier_check(sim, e, dir)
		elif mode == 2:
			dir = ref_positioning(sim, e, dir)
		elif mode == 3:
			dir = AIPuck.carrier_scan_opponents(sim, e, dir)
		sim.scratch_a = dir
		e.want_dir = dir & 0xff
		if Sim._s16(dir) > 7 and e.vx == 0 and e.vy == 0:
			var fx := sim.puck.xi
			var fy := sim.puck.yi
			if sim.puck.flags2 & 1:
				fx = sim.camera_target_x
				fy = sim.camera_target_y
			var ax := Sim._s16(fx - e.xi)
			var ay := Sim._s16(fy - e.yi)
			sim.scratch_b = ay
			var hw := AIGoalie._heading_word(e)
			var d := Sim._s16(hw - Tables.direction8(ax, ay))
			sim.scratch_a = d
			if d != 0:
				AIGoalie._set_heading_word(e, (hw + ((d & 4) >> 1) - 1) & 7)
	sim.apply_skating(e, Entity.to_s8(e.want_dir))

## ai_near_carrier_check (0x5e7fe): a defender close to the carrier moves into his path
static func near_carrier_check(sim: Sim, e: Entity, dir: int) -> int:
	if sim.puck_carrier < 0:
		return dir
	var c := sim.entities[sim.puck_carrier]
	var dx := Sim._s16(e.xi - c.xi)
	var fx := Sim._s16(Entity.to_s8(e.vx >> 8) - Entity.to_s8(c.vx >> 8) + dx)
	sim.scratch_ac = (sim.scratch_ac & 0xffff0000) | (fx & 0xffff)
	if absi(fx) > 0x28:
		return dir
	var dy := Sim._s16(e.yi - c.yi)
	var fy := Sim._s16(Entity.to_s8(e.vy >> 8) - Entity.to_s8(c.vy >> 8) + dy)
	sim.scratch_b = fy
	if absi(fy) > 0x28:
		return dir
	sim.scratch_b = dy
	var out := Tables.direction8(dx, dy)
	if sim.opt_offsides:
		var ry := Sim._s16((e.yi if (e.flags & Entity.F_ATTACK_UP) else -e.yi) - 0x4e)
		sim.scratch_b = ry
		if ry <= 0xa and ry >= -0x32:
			# at the blue line: slide along it instead of going offside
			sim.scratch_b = e.xi
			out = 2 if e.xi > c.xi else 6
	return out

## ai_ref_positioning (0x5e4c4): the referee keeps out of everybody's way
static func ref_positioning(sim: Sim, e: Entity, dir: int) -> int:
	if e.flags2 & Entity.F2_NO_COLLIDE:
		return dir
	var ay := absi(e.yi)
	if ay > 0xf2 and absi(e.xi) < 0x32:
		# behind a net: skate out along the boards
		if e.yi > 0:
			if e.vy > 0:
				return 7 if e.xi < 0 else 1
		elif e.vy < 0:
			return 5 if e.xi < 0 else 3
		return 6 if e.xi < 0 else 2
	# the nearest player (or the puck, unless a player is within 0x50) within 0x28 a step ahead:
	# out of his way, along the boards near them, never across the play in the middle
	var best := 100
	var out := dir
	for i in 15:
		if i == 12 or i == 13:
			continue
		if i == 14 and best <= 0x50:
			continue
		var o := sim.entities[i]
		var dx := Sim._s16(e.xi - o.xi)
		var afx := absi(Sim._s16(dx + Entity.to_s8(e.vx >> 8) - Entity.to_s8(o.vx >> 8)))
		sim.scratch_ac = (sim.scratch_ac & 0xffff0000) | afx
		if afx > 0x28:
			continue
		var dy := Sim._s16(e.yi - o.yi)
		var afy := absi(Sim._s16(dy + Entity.to_s8(e.vy >> 8) - Entity.to_s8(o.vy >> 8)))
		sim.scratch_b = afy
		if afy > 0x28 or best <= afx + afy:
			continue
		best = afx + afy
		var d := Tables.direction8(dx, dy)
		out = d
		if e.xi < -0x82:
			if d > 4 and d < 8:
				out = 4 if o.vy != 0 else 0
		elif e.xi > 0x82:
			if d > 0 and d < 4:
				out = 4 if o.vy != 0 else 0
		elif e.xi > -0x64 and e.xi < 0:
			if d > 0 and d < 4:
				out = 8 - d
				if out == 6 and o.vy != 0:
					out = 5 if dy < 0 else 4
				else:
					out = 7 if dy > 0 else 0
		elif e.xi >= 0 and e.xi < 0x64:
			if d > 4 and d < 8:
				out = 8 - d
				if out == 2 and o.vy != 0:
					out = 4 if dy >= 0 else 3
				else:
					out = 1 if dy > 0 else 0
	return out

## ref_skate_to_point (0x4e29c): skate to a point at walking pace: on it within 8 (the fractions
## stay); round the net from behind it (0xfc deep, 0x28 out) or from its side (0xdc, 0x28); slowed
## by a quarter within 0x19, at least 0x640 each way while 8 or more off (the skating animation
## from the glide, the glide from none), turned a step towards the point unless the direction
## timer runs (the original takes the point from the scratch words ai_skate_towards left)
static func ref_skate_to_point(sim: Sim, e: Entity, tx: int, ty: int) -> void:
	var a := tx
	var b := ty
	var sdx := Sim._s16(a - e.xi)
	var sdy := Sim._s16(b - e.yi)
	var adx := absi(sdx)
	var ady := absi(sdy)
	if adx < 8 and ady < 8:
		e.vy = 0
		e.vx = 0
		e.x = (a << 16) | (e.x & 0xffff)
		e.y = (b << 16) | (e.y & 0xffff)
		return
	var aex := absi(e.xi)
	var aey := absi(e.yi)
	var ab := absi(b)
	if aex <= 0x1e and aey >= 0xf2 and ab < 0xf2:
		# behind the net: out along the boards first
		b = -0xfc if e.yi < 0 else 0xfc
		a = -0x28 if a < 0 else 0x28
		if (e.vy > 0) != (e.yi > 0):
			e.vy = 0
		sdx = Sim._s16(a - e.xi)
		sdy = Sim._s16(b - e.yi)
		adx = absi(sdx)
		ady = absi(sdy)
	elif aex >= 0x10 and aex <= 0x1e and aey >= 0xe8 and (b ^ e.yi) >= 0 and ab < 0xe8 and ab > 0xe0 and absi(a) < 0x14:
		# beside the net, the point in front of it: round the post
		b = -0xdc if e.yi < 0 else 0xdc
		a = -0x28 if e.xi < 0 else 0x28
		if (e.vx > 0) != (e.xi > 0):
			e.vx = 0
		sdx = Sim._s16(a - e.xi)
		sdy = Sim._s16(b - e.yi)
		adx = absi(sdx)
		ady = absi(sdy)
	skate_towards(sim, e, a, b)
	if adx < 0x19 and ady < 0x19:
		if absi(e.vx) > 0x9c4:
			e.vx = Sim._s16(e.vx - AIPuck._div_trunc(e.vx, 4))
		if absi(e.vy) > 0x9c4:
			e.vy = Sim._s16(e.vy - AIPuck._div_trunc(e.vy, 4))
	var glide := 0x289
	var skate := 0x2e9
	if e.slot == Entity.Slot.REFEREE:
		glide = 0xa5b
		skate = 0xa73
	elif e.line_slot == 0:
		glide = 0x99
		skate = 0x1f1
	if adx >= 8 and absi(e.vx) < 0x640:
		if e.vx == 0 and e.anim == glide:
			Anim.set_animation(e, skate)
		elif e.anim == 0:
			Anim.set_animation(e, glide)
		e.vx = 0x640 if sdx > 0 else -0x640
	if ady >= 8 and absi(e.vy) < 0x640:
		if e.vx == 0 and e.anim == glide:
			Anim.set_animation(e, skate)
		elif e.anim == 0:
			Anim.set_animation(e, glide)
		e.vy = 0x640 if sdy > 0 else -0x640
	var hw := AIGoalie._heading_word(e)
	var rel := (Tables.direction8(Sim._s16(sim.scratch_a - e.xi), Sim._s16(sim.scratch_b - e.yi)) - hw) & 7
	if ((rel + 1) & 7) > 2 and e.dir_timer == 0:
		AIGoalie._set_heading_word(e, (hw + (1 if rel < 5 else -1)) & 7)

## ai_chase_puck (0x5eb17): skate to where the puck will be, lunge when it is just out of reach
static func chase_puck(sim: Sim, e: Entity) -> void:
	var puck := sim.puck
	var tx := puck.xi + (puck.vx >> 9)
	var ty := puck.yi + (puck.vy >> 9)
	e.dir_timer -= 1
	if e.dir_timer < 0:
		e.dir_timer += 5 if e.line_slot == 0 else 10
		var t := choose_direction(sim, e, tx, ty)
		var dir: int
		# (nobody carries the puck, it is fast or still far: towards the target from the stick, the
		# words e03bc / e03c0; else the direction of the puck)
		if sim.puck_carrier < 0 or absi(puck.vx) > 300 or absi(puck.vy) > 300 or Sim.approx_distance(t.x - e.xi, t.y - e.yi) > 0x18:
			var o := Tables.frame_offset(e.frame, (e.flags4 & Entity.F4_MIRROR) != 0)
			sim.scratch_a = Sim._s16(t.x - ((e.vx >> 8) + o.x) - e.xi)
			sim.scratch_b = Sim._s16(t.y - ((e.vy >> 8) + o.y) - e.yi)
			dir = Tables.direction8(sim.scratch_a, sim.scratch_b)
		else:
			dir = e.puck_dir
		e.want_dir = dir
		if e.line_slot != 0:
			var from := Tables.direction8(puck.vx, puck.vy) ^ 4
			var fast := absi(puck.vx) >= 4000 or absi(puck.vy) >= 4000
			if not (from == e.facing and fast and sim.random(4) != 0):
				var d2 := Tables.direction8(puck.xi - e.xi, puck.yi - e.yi)
				if d2 == e.facing:
					var dx := puck.xi - e.xi
					var dy := puck.yi - e.yi
					var dist := dx * dx + dy * dy
					if dist > 900 and dist < 0x5a5:
						e.flags |= Entity.F_BUSY
						Anim.set_animation(e, 0x589)   # lunge for the puck
						return
	sim.apply_skating(e, e.want_dir)

## ai_try_check (0x53537): hit or hook a nearby opponent, or try to block a shot
static func try_check(sim: Sim, e: Entity) -> void:
	var k := 0x14 - e.aggression
	if sim.opt_penalties:
		k += k >> 1
	if sim.random(k * 2) >= 9:
		return
	var opp := sim.opponents_of(e)
	for i in 6:
		var o := sim.entities[opp.first_slot + i]
		if o.line_slot == 0 or (o.flags & Entity.F_BUSY) or (o.flags2 & Entity.F2_KNOCKED):
			continue
		var dx := o.xi - e.xi
		if absi(dx) >= 0x1f:
			continue
		var dy := o.yi - e.yi
		if absi(dy) >= 0x1f or Tables.direction8(dx, dy) != e.facing:
			continue
		if sim.random(4) != 0:
			PuckLogic.body_check(sim, e)
		else:
			PuckLogic.start_hook(sim, e, o)
		return
	# try_shot_block: block a shot
	var k2 := 8
	if sim.power_play and sim.power_play_team != e.team:
		k2 = 4
	k2 += 0xf - e.awareness
	if sim.random(maxi(1, k2 / 2)) < 2:
		var r := PuckLogic.try_block_shot(sim, e)
		if r != 0:
			PuckLogic.start_poke_check(sim, e, r)

# --------------------------------------------------------------------------------------------
# positional play (defo defd wingd wingo centd cento)
# --------------------------------------------------------------------------------------------

## ai_defense_offense (0x49cdd): a defenceman on the attack stays at the point
static func def_offense(sim: Sim, e: Entity) -> void:
	if not role_preamble(sim, e):
		return
	e.react_timer -= 1
	if e.react_timer < 0:
		e.react_timer = e.awareness
		if sim.team_of(e).flags & Team.FL_OFFSIDE:
			e.set_state(Entity.State.DEF_DEFENSE)
			return
		var py := sim.puck.yi if (e.flags & Entity.F_ATTACK_UP) else -sim.puck.yi
		if py < 0x53 or (sim.puck_carrier >= 0 and not sim.same_team(sim.puck_carrier, e.slot)):
			e.set_state(Entity.State.DEF_DEFENSE)
			return
	var tx := 100 if e.line_slot == 2 else -100
	var ty := 0x58
	if (e.flags & Entity.F_ATTACK_UP) == 0:
		tx = -tx
		ty = -ty
	if (sim.puck.xi ^ tx) < 0:
		tx += sim.puck.xi >> 1
	else:
		tx = sim.puck.xi
	skate_towards(sim, e, tx, ty, 1)

## ai_defense_defense (0x49e3a): stay between the attackers and the own net
static func def_defense(sim: Sim, e: Entity) -> void:
	if not role_preamble(sim, e):
		return
	e.react_timer -= 1
	if e.react_timer < 0:
		e.react_timer = e.awareness
		var puck := sim.puck
		var py := puck.yi
		var pvy := puck.vy >> 6
		if (e.flags & Entity.F_ATTACK_UP) == 0:
			py = -py
			pvy = -pvy
		pvy = maxi(0, pvy) + py
		if pvy > 0x4d and (sim.team_of(e).flags & Team.FL_OFFSIDE) == 0 and sim.puck_carrier >= 0:
			var short_handed := sim.power_play and sim.power_play_team != e.team
			if not short_handed and sim.same_team(sim.puck_carrier, e.slot):
				e.set_state(Entity.State.DEF_OFFENSE)
				return
		var tx := 0x50 if e.line_slot == 2 else -0x50
		var opp := sim.opponents_of(e)
		var deepest: int
		if (e.flags & Entity.F_ATTACK_UP) == 0:
			deepest = -1000
			for i in 6:
				var o := sim.entities[opp.first_slot + i]
				if o.line_slot >= 0 and (o.flags2 & Entity.F2_UNSELECTABLE) == 0:
					deepest = maxi(deepest, Sim._s16((maxi(0, o.vy) >> 4) + o.yi))
			deepest = Sim._s16(deepest + 0x32)
			if deepest >= 0xaa:
				deepest = 0xc3       # deep in the own zone: the goal line
			tx = -tx
		else:
			deepest = 1000
			for i in 6:
				var o := sim.entities[opp.first_slot + i]
				if o.line_slot >= 0 and (o.flags2 & Entity.F2_UNSELECTABLE) == 0:
					deepest = mini(deepest, Sim._s16((mini(0, o.vy) >> 4) + o.yi))
			deepest = Sim._s16(deepest - 0x32)
			if deepest <= -0xaa:
				deepest = -0xc3
		e.target_x = tx
		e.target_y = deepest
		if (puck.xi ^ tx) < 0:
			e.target_x = 0
			if absi(deepest) == 0xc3:
				e.target_y = -0xb6 if deepest < 0 else 0xb6
	skate_towards(sim, e, e.target_x, e.target_y, 1)
	try_check(sim, e)

## ai_wing_defense (0x4a1a6): the winger covers his side (x 0x78) between the blue line and the
## goal line of his own zone, up with the puck when it is out of the zone, at the puck's x when the
## puck is on his side
static func wing_defense(sim: Sim, e: Entity) -> void:
	if not role_preamble(sim, e):
		return
	e.react_timer -= 1
	if e.react_timer < 0:
		e.react_timer = e.reaction
		if sim.puck_carrier >= 0 and sim.same_team(sim.puck_carrier, e.slot):
			e.set_state(Entity.State.WING_OFFENSE)
			return
	var puck := sim.puck
	var tx := -0x78 if e.line_slot == 5 else 0x78
	var ty := 0x8e
	var offside := (sim.team_of(e).flags & Team.FL_OFFSIDE) != 0
	if e.flags & Entity.F_ATTACK_UP:
		tx = -tx
		ty = -0x8e
		if offside:
			ty = -0x44
		elif puck.yi >= -0x44:
			ty = puck.yi
		elif puck.yi <= -0xe8:
			ty = -0xe8
	else:
		if offside:
			ty = 0x44
		elif puck.yi <= 0x44:
			ty = puck.yi
		elif puck.yi >= 0xe8:
			ty = 0xe8
	if (tx ^ puck.xi) >= 0:
		tx = puck.xi
	skate_towards(sim, e, tx, ty)

## ai_wing_offense (0x4a343): find space in the offensive zone: by where the puck is (and is going)
## a zone (0, 4, 8, 12: behind the red line, the neutral zone, the attacking zone, past the goal
## line) whose box of wing_zones gives a random target (one time in 128 a new one in the same zone);
## the left wing mirrors it. A change of state forgets the zone (+0x2f = 0xff).
static func wing_offense(sim: Sim, e: Entity) -> void:
	if not role_preamble(sim, e, true):
		return
	e.react_timer -= 1
	if e.react_timer < 0:
		e.react_timer = e.reaction
		if sim.puck_carrier >= 0 and not sim.same_team(sim.puck_carrier, e.slot):
			e.set_state(Entity.State.WING_DEFENSE)
			return
		var puck := sim.puck
		var py := puck.yi
		var lead := Sim._s16(puck.yi + (Sim._s16(puck.vy) >> 6))
		if (e.flags & Entity.F_ATTACK_UP) == 0:
			py = Sim._s16(-py)
			lead = Sim._s16(-lead)
		var zone := 0
		if lead >= -0x4e:
			zone = 4
			if py >= 0x4e and (sim.team_of(e).flags & Team.FL_OFFSIDE) == 0:
				zone = 8
				if lead >= 0xe8:
					zone = 0xc
		if zone != e.timer_b or sim.random(0x80) == 0:
			e.timer_b = zone
			var z: Array = Tables.wing_zones[zone >> 2]
			e.target_x = Sim._s16(z[0] + sim.random(Sim._s16(z[1] * 2)) - z[1] + e.reaction)
			e.target_y = Sim._s16(z[2] + sim.random(Sim._s16(z[3] * 2)) - z[3])
	var tx := e.target_x if e.line_slot == 5 else -e.target_x
	var ty := e.target_y
	if (e.flags & Entity.F_ATTACK_UP) == 0:
		tx = -tx
		ty = -ty
	skate_towards(sim, e, tx, ty, 1)

## ai_center_defense (0x4a53a): the centre stays between the puck (half its x) and his own blue
## line, at -0x71 when the puck is in his zone
static func center_defense(sim: Sim, e: Entity) -> void:
	if not role_preamble(sim, e):
		return
	e.react_timer -= 1
	if e.react_timer < 0:
		e.react_timer = e.reaction
		if sim.puck_carrier >= 0 and sim.same_team(sim.puck_carrier, e.slot):
			e.set_state(Entity.State.CENTER_OFFENSE)
			return
	var puck := sim.puck
	var tx := puck.xi >> 1
	var py := puck.yi if (e.flags & Entity.F_ATTACK_UP) else Sim._s16(-puck.yi)
	var ty := -0x71
	if py >= -0x4e:
		ty = Sim._s16((puck.yi - 0x71) >> 1)
	if (e.flags & Entity.F_ATTACK_UP) == 0:
		ty = Sim._s16(-ty)
	skate_towards(sim, e, tx, ty)

## ai_center_offense (0x4a65c): like the wing (center_zones, the zone by the puck's position alone,
## not mirrored in x)
static func center_offense(sim: Sim, e: Entity) -> void:
	if not role_preamble(sim, e, true):
		return
	e.react_timer -= 1
	if e.react_timer < 0:
		e.react_timer = e.reaction
		if sim.puck_carrier >= 0 and not sim.same_team(sim.puck_carrier, e.slot):
			e.set_state(Entity.State.CENTER_DEFENSE)
			return
		var py := sim.puck.yi if (e.flags & Entity.F_ATTACK_UP) else Sim._s16(-sim.puck.yi)
		var zone := 0
		if py >= -0x4e:
			zone = 4
			if py >= 0x4e and (sim.team_of(e).flags & Team.FL_OFFSIDE) == 0:
				zone = 8
				if py >= 0xe8:
					zone = 0xc
		if zone != e.timer_b or sim.random(0x80) == 0:
			e.timer_b = zone
			var z: Array = Tables.center_zones[zone >> 2]
			e.target_x = Sim._s16(sim.random(Sim._s16(z[1] * 2)) - z[1] + z[0])
			e.target_y = Sim._s16(sim.random(Sim._s16(z[3] * 2)) - z[3] + z[2])
	var ty := e.target_y if (e.flags & Entity.F_ATTACK_UP) else Sim._s16(-e.target_y)
	skate_towards(sim, e, e.target_x, ty, 1)

