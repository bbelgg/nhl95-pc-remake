class_name PuckLogic
## Everything that happens between the puck and the players: carrying, picking up, deflections,
## goalie saves, passes, shots, body checks and hooks. Ports of puck_update, update_carrier,
## puck_check_players, puck_player_interaction, goalie_save, puck_hits_player, attach_puck_to_stick,
## do_pass, pass_lead (pass lead), start_shot, shot_control, do_shot, body_check, hook_button and
## the collision resolution of collide_pair (resolve_body_check, knock_down).

# --------------------------------------------------------------------------------------------
# puck state (ai_puck_normal -> puck_update)
# --------------------------------------------------------------------------------------------

static func puck_update(sim: Sim) -> void:
	var puck := sim.puck
	# the steps until the puck crosses the goal lines count down; every 5 steps they are predicted
	# again (predict_puck_goal_line; the timer is the puck's +0x26)
	for i in 2:
		sim.goal_prediction[i][1] = Sim._s16(sim.goal_prediction[i][1] - 1)
	sim.puck_goal_timer = Sim._s16(sim.puck_goal_timer - 1)
	if sim.puck_goal_timer < 0:
		sim.puck_goal_timer += 5
		predict_goal_line(sim)
	if sim.puck_carrier >= 0:
		var c := sim.entities[sim.puck_carrier]
		update_carrier(sim, c)
		# the puck eases towards the stick blade of the carrier
		var o := Tables.frame_offset(c.frame, (c.flags4 & Entity.F4_MIRROR) != 0)
		var tx := c.xi + o.x
		var ty := c.yi + o.y
		puck.x = (Sim._s16(puck.xi + ((tx - puck.xi) >> 2)) << 16) | (puck.x & 0xffff)
		puck.y = (Sim._s16(puck.yi + ((ty - puck.yi) >> 2)) << 16) | (puck.y & 0xffff)
		puck.vx = c.vx
		puck.vy = c.vy
	Rules.check_icing(sim)
	Rules.check_offside(sim)
	Rules.update_offside_flags(sim)
	if not sim.play_stopped:
		if sim.puck_carrier >= 0:
			sim.penalty_shot_away = 0
			sim.puck_stuck_timer = 0x78
		else:
			# penalty shot: a loose puck that keeps moving away from the net for 30 steps ends it
			var up := sim.teams[sim.penalty_shot_team].attacks_up
			if sim.penalty_shot and ((up and puck.vy <= 0) or (not up and puck.vy >= 0)):
				sim.penalty_shot_away += 1
				if sim.penalty_shot_away >= 0x1e:
					Rules.end_penalty_shot(sim)
					sim.penalty_shot_away = 0
			else:
				sim.penalty_shot_away = 0
			# a puck that does not move for 0x78 steps (behind the net, in a corner, or with
			# players of both teams near it) is frozen
			if puck.xi != Sim._s16(puck.prev_x >> 16) or puck.yi != Sim._s16(puck.prev_y >> 16) \
					or (absi(puck.xi) < 0xa3 and absi(puck.yi) < 0x10e and sim.teams[0].nearest_dist > 0x14 \
					and sim.teams[1].nearest_dist > 0x14):
				sim.puck_stuck_timer = 0x78
			else:
				sim.puck_stuck_timer = Sim._s16(sim.puck_stuck_timer - 1)
				if sim.puck_stuck_timer < 0:
					Rules.queue_infraction(sim, puck, Rules.INF_FROZEN)
	# a slow puck on the ice shows the flat disc
	if absi(puck.vz) < 0x100 and puck.zi == 0:
		puck_flat(sim, puck)
	puck_check_players(sim)

## predict_puck_goal_line (0x5a341): where (x, reflected off the side boards) and in how many steps
## (16 bit words, 0xffff none) the puck crosses each goal line (+y, then -y)
static func predict_goal_line(sim: Sim) -> void:
	var puck := sim.puck
	for i in 2:
		var gy := 0xe8 if i == 0 else -0xe8
		var pred: Array = sim.goal_prediction[i]
		var dy := Sim._s16(gy - puck.yi)
		var vy := Sim._s16(puck.vy)
		if vy == 0:
			pred[1] = -1
			continue
		var steps := (dy << 12) / vy
		if steps < 0 or steps >= 0x10000:
			pred[1] = -1
			continue
		pred[1] = Sim._s16(steps)
		var dx := (Sim._s16(puck.vx) * dy) / vy
		if dx >= 0x10000:
			pred[1] = -1
			continue
		var px := Sim._s16(dx + puck.xi)
		if px >= 0xa0:
			px = Sim._s16(0x140 - px)
		if px <= -0xa0:
			px = Sim._s16(-0x140 - px)
		pred[0] = px

## update_carrier (0x4de14): a player touches the puck: the place of the touch (last_touch_*, not
## when the touch makes a two line pass), the last three carriers of his team (the scorer and the
## assists of a goal: words +0x30/+0x32/+0x34 of the team record, a high byte of 0xff marks an
## entry that no longer counts), the end of a shot, offside and the two line pass, icing (called
## when a player of the other team, not the goalie, touches the puck first) or a new icing candidate
static func update_carrier(sim: Sim, c: Entity) -> void:
	var zone := carrier_zone_entry(sim, c)
	if not zone and not sim.play_stopped:
		sim.last_touch_x = c.xi
		sim.last_touch_y = c.yi
		sim.last_touch_slot = c.slot
	var team := sim.team_of(c)
	var r := Entity.to_s8(c.roster_idx)
	if r != team.carrier_history[0]:
		if team.flags & 8:
			team.flags &= ~8
		else:
			team.carrier_history[2] = team.carrier_history[1]
			team.carrier_history[1] = team.carrier_history[0]
		team.carrier_history[0] = r
		if r == team.carrier_history[2]:
			team.carrier_history[2] = Entity.to_s16(team.carrier_history[2] | 0xff00)
	elif team.flags & 8:
		team.flags &= ~8
	if c.line_slot != 0:
		sim.shot_in_flight = false
	if not offside_entry_check(sim, c) and zone:
		Rules.maybe_queue_infraction(sim, c, Rules.INF_TWO_LINE)
	# icing_state: byte 2 = flags (1 the puck crossed the goal line, 2 shot by the team attacking
	# +y, 4 a candidate), byte 3 = the shooter
	var ic := sim.icing_flags
	if (ic & 4) and (ic & 1) and c.line_slot != 0 and ((c.flags & Entity.F_ATTACK_UP) != 0) != ((ic & 2) != 0):
		Rules.maybe_queue_infraction(sim, sim.entities[sim.icing_shooter], Rules.INF_ICING)
		return
	sim.icing_flags = 0
	sim.icing_shooter = c.slot
	var a := sim.puck.yi
	if c.flags & Entity.F_ATTACK_UP:
		sim.icing_flags = 2
		a = -a
	if a >= 0:
		# from the own half, unless short handed
		a = sim.teams[0].skaters_on_ice - sim.teams[1].skaters_on_ice
		if c.flags & Entity.F_PLAYER2:
			a = -a
		if a >= 0:
			sim.icing_flags |= 4

## carrier_zone_entry (0x4dd51): a two line pass: with the puck in his own half (or flagged offside)
## the receiver is past the red line and the last touch was a team mate's in their own zone (the
## original takes any slot below 6, -1 included, for the home team)
static func carrier_zone_entry(sim: Sim, c: Entity) -> bool:
	if sim.no_stats or not sim.opt_two_line_pass:
		return false
	var up := (c.flags & Entity.F_ATTACK_UP) != 0
	if (c.flags2 & Entity.F2_OFFSIDE) == 0 and (sim.puck.yi > 0) == up:
		return false
	var lts := sim.last_touch_slot
	if c.slot == lts or (c.slot < 6) != (lts < 6):
		return false
	if up:
		return sim.last_touch_y <= -0x4e and c.yi >= 0
	return sim.last_touch_y >= 0x4e and c.yi <= 0

## offside_entry_check (0x4dcdd): the puck carried into the attacking zone (past y 0x4e) while the
## team is flagged offside (check_offside)
static func offside_entry_check(sim: Sim, c: Entity) -> bool:
	if not sim.opt_offsides or sim.penalty_shot or sim.penalty_shot_setup:
		return false
	var py := sim.puck.yi if (c.flags & Entity.F_ATTACK_UP) else -sim.puck.yi
	if py < 0x4e or (sim.team_of(c).flags & Team.FL_OFFSIDE) == 0 or sim.no_stats:
		return false
	Rules.maybe_queue_infraction(sim, c, Rules.INF_OFFSIDE)
	return true

## puck_check_players (0x548ac): the puck against the entities next to it in the draw order (sorted
## by y): upwards, then downwards, while their y is within 0x28 of the puck's
static func puck_check_players(sim: Sim) -> void:
	var puck := sim.puck
	if absi(puck.yi) > 0x190:
		puck.vy = 0
		puck.vx = 0
	if puck.zi > 0x10:
		return      # too high to be played
	var k := sim.draw_pos[puck.slot]
	while k != 0x10:
		var s := sim.draw_list[k + 1]
		if sim.draw_keys[s] - puck.yi > 0x28:
			break
		puck_player_interaction(sim, puck, s)
		k += 1
	k = sim.draw_pos[puck.slot]
	while k != 0:
		var s := sim.draw_list[k - 1]
		if puck.yi - sim.draw_keys[s] > 0x28:
			return
		puck_player_interaction(sim, puck, s)
		k -= 1

## puck_player_interaction (0x5428a): the puck against one player (or the referee):
##  - the goalie reaches it with his stick: the reach (stick_offset_from_frame) grows with the
##    rating of his animation (stickhandling_skill) and shrinks with the speed of the puck, the
##    height of the blade limits the height of the puck -> goalie_save; then also, like a puck
##    against his body (within 10) -> puck_hits_player
##  - a skater within 14 of the point his frame stands on (0xc4, 0x31 while the puck's timer_c
##    runs; 0x24 in the frames 0x430-0x44f) gets it (goalie_save, the shared "gets the puck")
##  - otherwise a skater or the referee near the blade of a stick handling frame (0x431-0x44f,
##    odd) with the puck low, or near his body (8, 0x10 in frames past 0x44f) -> attach_puck_to_stick
## The squared distance (and for puck_hits_player the offsets) are the scratch values the
## original leaves for the routine it calls.
static func puck_player_interaction(sim: Sim, puck: Entity, slot: int) -> void:
	if slot == sim.puck_carrier:
		return
	if slot > 0xb and slot != Entity.Slot.REFEREE:
		return
	var e := sim.entities[slot]
	if (e.flags & Entity.F_ARRIVED) or e.timer_c != 0:
		return
	var contact_checked: Array = [false]
	var mirrored := (e.flags4 & Entity.F4_MIRROR) != 0
	if (e.flags2 & Entity.F2_UNSELECTABLE) == 0 and e.line_slot == 0:
		var skill := stickhandling_skill(e)
		var sum := absi(Sim._s16(puck.vx)) + absi(Sim._s16(puck.vy))
		var speed := Sim._s16(sum) if (sum & 0xffff) != 0 else 1
		var reach := Sim._s16(((skill << 11) - 0xfa0) / speed)
		if reach < 0:
			reach = 0
		if reach > 4:
			reach = 4
		var so := Tables.stick_offset(e.frame, mirrored)
		var fo := Tables.frame_offset(e.frame, mirrored)
		var sa := Sim._s16(so.x - fo.x)
		var sb := absi(Sim._s16(so.y - fo.y))
		var sa43 := Sim._s16((absi(sa) << 2) / 3)
		var c := Sim._s16(absi(sa) + reach)
		var a := absi(Sim._s16(fo.x + e.xi - puck.xi))
		if a < c:
			var b := absi(Sim._s16(fo.y + e.yi - puck.yi))
			if b < c:
				var top := Sim._s16(sa43 + sb)
				if top <= 5:
					top = 5
				var low := Sim._s16(sb - sa43 - reach)
				if Sim._s16(top + reach) >= puck.zi and (low < 0 or low < puck.zi):
					var d2 := a * a + b * b
					var r2 := c * c
					if puck.timer_c > 0:
						r2 >>= 2
					if Sim._s16(r2) >= Sim._s16(d2):
						Rules.two_line_pass_check(sim, e)
						if goalie_save(sim, puck, e, d2, contact_checked):
							return
	elif (e.flags2 & Entity.F2_UNSELECTABLE) == 0 and e.line_slot >= 0 and slot != Entity.Slot.REFEREE \
			and puck.zi <= 5 and puck.vz <= 0x200:
		var fo := Tables.frame_offset(e.frame, mirrored)
		var a := Sim._s16(fo.x + e.xi - puck.xi)
		if absi(a) <= 0xe:
			var b := Sim._s16(fo.y + e.yi - puck.yi)
			if absi(b) <= 0xe:
				var d2 := a * a + b * b
				var r2 := 0x31 if puck.timer_c > 0 else 0xc4
				if d2 <= r2 and (e.frame < 0x430 or e.frame > 0x44f or d2 <= 0x24):
					goalie_save(sim, puck, e, d2, contact_checked)
					return
	if e.line_slot == 0:
		# the expanded save envelope: an anisotropic interception area around
		# the goalie - wide laterally (X axis, across the goal mouth) and narrow
		# in depth (Y axis, toward/away from the goal). Original (lateral 0)
		# keeps the stock behaviour unchanged. Close-range shots coming from the
		# rink side must enter the actual narrow-depth rectangle, not merely be
		# near the goalie, to be intercepted here. Only for a loose puck: a
		# carrier who skates into the goalie loses it to the body below.
		var lat := sim.goalie_envelope_lateral
		var dep := sim.goalie_envelope_depth
		if lat > 0 and sim.puck_carrier < 0:
			var ea := Sim._s16(e.xi - puck.xi)
			var eb := Sim._s16(e.yi - puck.yi)
			if absi(ea) <= lat and absi(eb) <= dep and puck.zi <= 0x10:
				Rules.two_line_pass_check(sim, e)
				goalie_save(sim, puck, e, ea * ea + eb * eb, contact_checked)
				return
		# a loose puck against the goalie's body
		var a := Sim._s16(e.xi - puck.xi)
		if absi(a) > 0xa:
			return
		var b := Sim._s16(e.yi - puck.yi)
		if absi(b) > 0xa or a * a + b * b > 0x64:
			return
		Rules.two_line_pass_check(sim, e)
		puck_hits_player(sim, puck, e, a, b, contact_checked)
		return
	var f := e.frame
	if f >= 0x431 and f <= 0x44f and (f & 1) and puck.zi < 8:
		# the blade of the stick, at half the offset of stick_offsets
		var so := Tables.stick_offset(f, mirrored)
		var sa := so.x >> 1
		var sb := so.y >> 1
		var r := absi(sa)
		var a := Sim._s16(sa + e.xi - puck.xi)
		if absi(a) <= r:
			var b := Sim._s16(sb + e.yi - puck.yi)
			if absi(b) <= r:
				var d2 := a * a + b * b
				if r * r >= d2:
					attach_puck_to_stick(sim, puck, e, d2)
					return
	var near := 8
	var near2 := 0x40
	if f > 0x44f:
		near = 0x10
		near2 = 0x100
	var a := Sim._s16(e.xi - puck.xi)
	if absi(a) > near:
		return
	var b := Sim._s16(e.yi - puck.yi)
	if absi(b) > near:
		return
	var d2 := a * a + b * b
	if d2 > near2:
		return
	attach_puck_to_stick(sim, puck, e, d2)

## stickhandling_skill (0x5414e): the rating that goes with the animation (by the hand he shoots
## with): +0x5d / +0x62 for 0xb1, 0xc9, 0xe1, 0x11d5, +0x5f / +0x61 for 0x101, 0x119, 0x121d,
## otherwise +0x5b
static func stickhandling_skill(e: Entity) -> int:
	var a := e.anim
	var lh := e.left_handed != 0
	if a == 0xb1:
		return e.pass_skill if lh else e.check_skill
	if a == 0xc9 or a == 0xe1 or a == 0x11d5:
		return e.check_skill if lh else e.pass_skill
	if a == 0x119:
		return e.offense if lh else e.endurance
	if a == 0x101 or a == 0x121d:
		return e.endurance if lh else e.offense
	return e.shot_skill

## the energy of a player (team record +0x46, by roster index)
static func _team_energy(sim: Sim, e: Entity) -> int:
	var r := Entity.to_s8(e.roster_idx)
	if r < 0 or r >= 28:
		return 0x1000
	return Entity.to_s16(sim.team_of(e).energy[r])

const GOALIE_REBOUND_DANGER_SPEED := 0x4800
const GOALIE_REBOUND_MIN_GOALWARD := 0x3000
const GOALIE_REBOUND_CORNER_X := 0x60
const GOALIE_REBOUND_CORNER_Y := 0x100
## Dangerous-rebound direction distribution (Tweaked mode only, in percent).
## Cornerward and rinkward are configured; goalward is the remaining share.
## The direction roll itself lives in MatchSettings.goalie_rebound_outcome_for_roll.
const GOALIE_REBOUND_GOALWARD_CHANCE := 10
## Cornerward rebound minimum safe speed (Tweaked mode only). The goalie's
## no-pickup timer (0x18 frames, set in _goalie_rebound_danger) blocks all
## goalie contact for 24 frames; at 0x1000 the puck travels ~20 units in that
## window, clear of the goalie's ~8 unit reach even at the most inward
## permitted cornerward angle. The rebound_protect_timer adds a short
## post-timer no-corral window for edge cases.
const GOALIE_REBOUND_MIN_CORNER := 0x1000
## Cornerward rebound speed bands (Tweaked mode only), each expressed as a
## percentage of the incoming puck's horizontal speed at goalie contact. The
## band is chosen first (60% slow / 30% medium / 10% fast), then a speed is
## selected uniformly within the band, clamped to [floor, incoming].
const GOALIE_REBOUND_CORNER_BAND_SLOW_PCT := 60
const GOALIE_REBOUND_CORNER_BAND_MEDIUM_PCT := 30
## remaining 100 - 60 - 30 = 10% is the fast band
const GOALIE_REBOUND_CORNER_SLOW_MAX_PCT := 20
const GOALIE_REBOUND_CORNER_MEDIUM_MIN_PCT := 21
const GOALIE_REBOUND_CORNER_MEDIUM_MAX_PCT := 50
const GOALIE_REBOUND_CORNER_FAST_MIN_PCT := 51
## Maximum cornerward/rinkward rebound speed as a percentage of the incoming
## shot velocity. Halved from the previous 100% cap so no cornerward or rinkward
## rebound travels faster than half the original shot velocity. Goalward is not
## affected (it uses GOALIE_REBOUND_DANGER_SPEED directly).
const GOALIE_REBOUND_MAX_SPEED_PCT := 50
## Absolute maximum speed for rinkward dangerous rebounds, in puck velocity
## units (same scale as GOALIE_REBOUND_DANGER_SPEED and incoming shot speed).
## Applied only to rinkward rebounds; cornerward rebounds keep only the 50%
## incoming-velocity cap. Intended to prevent powerful rinkward rebounds from
## sliding beyond the blue line into the neutral zone. Tune this one constant.
const RINKWARD_REBOUND_MAX_SPEED := 0x0880
## Absolute minimum speed for rinkward dangerous rebounds, in puck velocity
## units. Ensures even very slow shots produce a rinkward rebound that moves
## away from the goal rather than stalling. Applied only to rinkward rebounds.
const RINKWARD_REBOUND_MIN_SPEED := 0x0200
## Cornerward rebound direction is aimed at the same-side corner centre plus a
## random offset in [-GOALIE_REBOUND_CORNER_ANGLE_VAR, +GOALIE_REBOUND_CORNER_ANGLE_VAR]
## degrees (Tweaked mode only).
const GOALIE_REBOUND_CORNER_ANGLE_VAR := 25.0
## Rinkward rebound direction is aimed at a central anchor in front of the
## defended goal (x = 0, y = the midpoint between the goal line and the blue
## line, mirrored for either net). It reuses the cornerward angular variation
## and speed bands, so rebounds travel away from the goal into the slot and
## central playing area rather than toward either corner.
const GOALIE_REBOUND_RINK_X := 0x00
const GOALIE_REBOUND_RINK_Y := 0x9b
const GOALIE_REBOUND_RINK_ANGLE_VAR := 45.0
## Dangerous rebounds keep the puck's contact height with a random offset in
## [-GOALIE_REBOUND_HEIGHT_VAR, +GOALIE_REBOUND_HEIGHT_VAR] puck-height (zi)
## units, clamped to [0, GOALIE_REBOUND_MAX_HEIGHT_ZI] so the puck stays
## playable (the game treats zi > 0x10 as too high to be played).
const GOALIE_REBOUND_HEIGHT_VAR := 10
const GOALIE_REBOUND_MAX_HEIGHT_ZI := 0x10

## Select a cornerward rebound speed uniformly within [lo, hi], clamping lo to
## the safe floor and hi to the incoming speed cap. If the interval is impossible
## (lo > hi after clamping) the result is exactly floor_speed -- never below the
## safe minimum, never above the incoming cap except in the degenerate case where
## incoming is itself below the floor.
static func _corner_rebound_speed(lo: int, hi: int, floor_speed: int, incoming: int) -> int:
	if lo < floor_speed:
		lo = floor_speed
	if hi > incoming:
		hi = incoming
	if lo > hi:
		# Interval impossible: clamp to floor, but never exceed the incoming cap.
		return min(floor_speed, incoming)
	return _randi_range(lo, hi)

## Select a dangerous-rebound speed with the existing 60/30/10 slow/medium/fast
## band distribution, capped at the incoming horizontal speed. Shared by the
## cornerward and rinkward trajectories so their velocity behaviour is identical.
static func _danger_rebound_speed(sim: Sim, incoming: int) -> int:
	var floor_speed := GOALIE_REBOUND_MIN_CORNER
	var roll := sim.random(100)
	if roll < GOALIE_REBOUND_CORNER_BAND_SLOW_PCT:
		# 60% band: very slow, floor .. 20% of incoming
		return _corner_rebound_speed(floor_speed, (incoming * GOALIE_REBOUND_CORNER_SLOW_MAX_PCT) / 100, floor_speed, incoming)
	if roll < GOALIE_REBOUND_CORNER_BAND_SLOW_PCT + GOALIE_REBOUND_CORNER_BAND_MEDIUM_PCT:
		# 30% band: medium, 21% .. 50% of incoming
		return _corner_rebound_speed((incoming * GOALIE_REBOUND_CORNER_MEDIUM_MIN_PCT) / 100, (incoming * GOALIE_REBOUND_CORNER_MEDIUM_MAX_PCT) / 100, floor_speed, incoming)
	# 10% band: fast, 51% .. 100% of incoming
	return _corner_rebound_speed((incoming * GOALIE_REBOUND_CORNER_FAST_MIN_PCT) / 100, incoming, floor_speed, incoming)

## Select a rinkward rebound speed using 50% of the incoming shot velocity as
## the basis for the existing 60/30/10 slow/medium/fast speed bands, then clamp
## to the hard rinkward min/max limits. Independent of cornerward speed
## selection so the rinkward floor/ceiling never affect cornerward rebounds.
static func _rinkward_rebound_speed(sim: Sim, incoming: int) -> int:
	var half := (incoming * GOALIE_REBOUND_MAX_SPEED_PCT) / 100
	var roll := sim.random(100)
	var lo: int
	var hi: int
	if roll < GOALIE_REBOUND_CORNER_BAND_SLOW_PCT:
		# 60% band: very slow, 0 .. 20% of half-incoming
		lo = 0
		hi = (half * GOALIE_REBOUND_CORNER_SLOW_MAX_PCT) / 100
	elif roll < GOALIE_REBOUND_CORNER_BAND_SLOW_PCT + GOALIE_REBOUND_CORNER_BAND_MEDIUM_PCT:
		# 30% band: medium, 21% .. 50% of half-incoming
		lo = (half * GOALIE_REBOUND_CORNER_MEDIUM_MIN_PCT) / 100
		hi = (half * GOALIE_REBOUND_CORNER_MEDIUM_MAX_PCT) / 100
	else:
		# 10% band: fast, 51% .. 100% of half-incoming
		lo = (half * GOALIE_REBOUND_CORNER_FAST_MIN_PCT) / 100
		hi = half
	var speed := _randi_range(lo, hi)
	return clampi(speed, RINKWARD_REBOUND_MIN_SPEED, RINKWARD_REBOUND_MAX_SPEED)

## The dangerous rebounds' own randomness (Goalie Rebounds Custom / Random): the global
## generator, or `rng` when set. An online match sets it (net/OnlineMatch.gd), seeded the same on
## every machine, since the global generator differs between processes.
static var rng: RandomNumberGenerator = null

static func _randi_range(lo: int, hi: int) -> int:
	return rng.randi_range(lo, hi) if rng != null else randi_range(lo, hi)

## (online scaled here, one rounded operation at a time: the engine's randf_range may be compiled to
## a fused multiply-add on one machine and not on another; it draws the same numbers)
static func _randf_range(lo: float, hi: float) -> float:
	return lo + rng.randf() * (hi - lo) if rng != null else randf_range(lo, hi)

## Build a unit rebound direction aimed at a directional anchor plus the same
## random angular offset used by the cornerward trajectory. Both trajectories
## share this so their variation mechanism cannot drift apart. Returns [x, y].
static func _rebound_direction(puck: Entity, anchor_x: int, anchor_y: int, angle_var: float) -> PackedFloat64Array:
	return rotated_direction(Sim._s16(anchor_x - puck.xi), Sim._s16(anchor_y - puck.yi),
		_randf_range(-angle_var, angle_var))

## the unit vector [x, y] of (dx, dy) turned by `degrees` (at most 45 either way); (0, 0) counts as
## (1, 0). An online match needs the same bits on every machine, and the last bits of a math
## library's sin, cos and atan2 differ between them: this uses only + - * / and sqrt, which IEEE
## 754 defines exactly, on 64-bit floats (a Vector2 has 32). The series are the sine's and the
## cosine's to x^13 / x^14: within 1e-13 up to 45 degrees.
static func rotated_direction(dx: int, dy: int, degrees: float) -> PackedFloat64Array:
	var x := 1.0
	var y := 0.0
	if dx != 0 or dy != 0:
		var length := sqrt(float(dx * dx + dy * dy))
		x = float(dx) / length
		y = float(dy) / length
	var a := degrees * PI / 180.0
	var q := a * a
	var s := 1.0
	var c := 1.0
	for k in [12.0, 10.0, 8.0, 6.0, 4.0, 2.0]:
		s = 1.0 - q / (k * (k + 1.0)) * s
	for k in [14.0, 12.0, 10.0, 8.0, 6.0, 4.0, 2.0]:
		c = 1.0 - q / (k * (k - 1.0)) * c
	s *= a
	return PackedFloat64Array([x * c - y * s, x * s + y * c])

static func _goalie_rebound_danger(sim: Sim, puck: Entity, e: Entity, checked: Array) -> bool:
	if MatchSettings.goalie_rebounds == 0 or checked[0]:
		return false
	checked[0] = true
	var goal_y := e.own_goal_y()
	var shot_dist := MatchSettings.goalie_rebound_shot_distance(sim.shot_origin_x, sim.shot_origin_y, goal_y)
	var speed := Sim.isqrt(puck.vx * puck.vx + puck.vy * puck.vy)
	var environment_pct := MatchSettings.goalie_rebound_danger_percent(shot_dist, sim.shot_traffic_count,
		sim.shot_accuracy_captured, MatchSettings.goalie_rebound_velocity_factor(float(speed)))
	var danger_pct := MatchSettings.goalie_rebound_apply_skill(environment_pct,
		sim.goalie_rebound_quality(e), MatchSettings.goalie_skill_rebound_bonus_pct)
	if danger_pct <= 0.0 or sim.random(100) >= danger_pct:
		return false
	# one probability decision and one direction decision per eligible contact:
	# a single roll against the cumulative three-way distribution
	var outcome := MatchSettings.goalie_rebound_outcome_for_roll(sim.random(100))
	# capture the puck's height and vertical velocity at goalie contact before
	# changing its velocity; dangerous rebounds keep (approximately) that height.
	var contact_z := puck.z
	var contact_zi := puck.zi
	var vx := 0
	var vy := 0
	if outcome == MatchSettings.REBOUND_OUTCOME_GOALWARD:
		# goalward rebound: existing horizontal behaviour unchanged
		var aim_x := sim.random(0x21) - 0x10
		var dx := Sim._s16(aim_x - puck.xi)
		var dy := Sim._s16(goal_y - puck.yi)
		if dy == 0:
			dy = 1 if goal_y >= 0 else -1
		var dist := Sim.isqrt(dx * dx + dy * dy)
		if dist == 0:
			dist = 1
		vx = Sim._div_trunc(dx * GOALIE_REBOUND_DANGER_SPEED, dist)
		vy = Sim._div_trunc(dy * GOALIE_REBOUND_DANGER_SPEED, dist)
		if vy > 0 and vy < GOALIE_REBOUND_MIN_GOALWARD:
			vy = GOALIE_REBOUND_MIN_GOALWARD
		elif vy < 0 and vy > -GOALIE_REBOUND_MIN_GOALWARD:
			vy = -GOALIE_REBOUND_MIN_GOALWARD
	else:
		# Cornerward and rinkward share the same direction/angle/height
		# handling and goalie cooldown, but use independent speed selection:
		# cornerward keeps the existing 60/30/10 bands on full incoming speed
		# with GOALIE_REBOUND_MIN_CORNER floor and 50% cap; rinkward uses
		# half-incoming bands with hard RINKWARD_REBOUND_MIN_SPEED/MAX_SPEED.
		var dir: PackedFloat64Array
		var goal_sign := 1 if goal_y > 0 else -1
		if outcome == MatchSettings.REBOUND_OUTCOME_CORNERWARD:
			# same-side corner centre plus a random angular offset
			var side := -1 if Sim._s16(puck.xi) < 0 else 1
			dir = _rebound_direction(puck, side * GOALIE_REBOUND_CORNER_X,
				goal_sign * GOALIE_REBOUND_CORNER_Y, GOALIE_REBOUND_CORNER_ANGLE_VAR)
		else:
			# central anchor in front of the goal, mirrored for either net
			dir = _rebound_direction(puck, GOALIE_REBOUND_RINK_X,
				goal_sign * GOALIE_REBOUND_RINK_Y, GOALIE_REBOUND_RINK_ANGLE_VAR)
		var incoming := Sim.isqrt(puck.vx * puck.vx + puck.vy * puck.vy)
		var rebound_speed: int
		if outcome == MatchSettings.REBOUND_OUTCOME_CORNERWARD:
			# cornerward: existing behaviour unchanged — 60/30/10 bands on the
			# full incoming speed, GOALIE_REBOUND_MIN_CORNER floor, 50% cap.
			rebound_speed = _danger_rebound_speed(sim, incoming)
			var max_speed := (incoming * GOALIE_REBOUND_MAX_SPEED_PCT) / 100
			if max_speed >= GOALIE_REBOUND_MIN_CORNER and rebound_speed > max_speed:
				rebound_speed = max_speed
		else:
			# rinkward: 60/30/10 bands on half the incoming speed, then hard
			# min/max limits. Independent of cornerward.
			rebound_speed = _rinkward_rebound_speed(sim, incoming)
		vx = Sim._s16(int(dir[0] * rebound_speed))
		vy = Sim._s16(int(dir[1] * rebound_speed))
	# preserve contact height with a small random vertical offset; keep vz so the
	# puck continues its vertical trajectory from the contact height.
	var new_zi := clampi(contact_zi + _randi_range(-GOALIE_REBOUND_HEIGHT_VAR, GOALIE_REBOUND_HEIGHT_VAR), 0, GOALIE_REBOUND_MAX_HEIGHT_ZI)
	puck.z = (new_zi << 16) | (contact_z & 0xffff)
	puck.vx = Sim._s16(vx)
	puck.vy = Sim._s16(vy)
	e.timer_c = 0x18
	# Temporary no-corral protection: prevent the goalie who produced the
	# dangerous rebound from immediately corralling it. The protection lasts
	# the full drop-pass flight window (DROP_FLIGHT = 0x68 = 104 frames),
	# matching the drop-pass mechanic where the passer sits out his own drop's
	# flight. After the 24-frame no-pickup timer expires, this window blocks
	# corral on subsequent contacts while the slow puck continues to escape.
	# Other players can still play the puck normally.
	e.rebound_protect_timer = DROP_FLIGHT
	update_carrier(sim, e)
	sim.play_sfx(0x99)
	puck_spin(sim, puck, 0)
	return true

## goalie_save (0x57483): a player gets to the puck (d2: the squared distance the caller measured).
## A goalie first ends the shot (shot_landed) and is credited a save worth the SAVED clip (once a
## period: save_clip_shown) when the home goalie stops a hard shot from the far zone. A loose puck
## is taken (take_puck) unless faster than the hold speed (13000 + 700 x +0x60, without the bonus
## while a shot is on its way) — the pass receiver takes it one time in two anyway — else it
## rebounds off him. With a carrier it is a stick check: the puck comes loose (release_puck_random)
## when he is within 6 of an opponent and wins the roll of the +0x60 ratings and energies.
static func goalie_save(sim: Sim, puck: Entity, e: Entity, d2: int, contact_checked = null) -> bool:
	if contact_checked == null:
		contact_checked = [false]
	var pass_shot := sim.puck_is_pass_shot
	sim.puck_is_pass_shot = false   # a pass-shot is resolved at the first goalie contact
	var was_shot := sim.shot_in_flight or pass_shot
	var save := 0
	if e.line_slot == 0:
		if sim.no_stats:
			return false
		e.save_result = 0
		if not sim.save_clip_shown and (e.flags & Entity.F_PLAYER2) == 0 and sim.shot_in_flight \
				and (e.slot < 6) != (sim.last_shooter < 6):
			var sh := sim.entities[sim.last_shooter]
			if absi(sh.yi) > 0x58 and (sh.yi > 0) != ((e.flags & Entity.F_ATTACK_UP) != 0):
				var vy := absi(Sim._s16(puck.vy))
				if vy > 0x2ee0 or (vy > 0x1770 and e.anim >= 0x119d and e.anim <= 0x121d):
					save = 1
		shot_landed(sim)
	e.flags &= ~Entity.F_HAS_TARGET
	if sim.puck_carrier >= 0:
		if e.anim >= 0x13c5 and e.anim <= 0x14ad:
			return false
		var c := sim.entities[sim.puck_carrier]
		if ((e.flags ^ c.flags) & Entity.F_PLAYER2) == 0:
			return false
		if d2 > 0x24:
			return false
		if e.line_slot != 0:
			if c.line_slot == 0:
				return false
			var cs := Sim._s16((_team_energy(sim, c) * c.goalie_skill) >> 12)
			var es := Sim._s16((_team_energy(sim, e) * e.goalie_skill) >> 12)
			var odds := Sim._s16(cs + 0x20 - es)
			if (c.flags & Entity.F_USER) and (e.flags & Entity.F_USER) == 0:
				odds = Sim._s16(odds + _div_trunc(odds, 8))
			if Sim._s16(sim.random(odds)) > 2:
				return false
		c.timer_c = Sim._s16(Sim._s16((_team_energy(sim, c) * c.goalie_skill) >> 12) + 0x14)
		e.timer_c = Sim._s16(Sim._s16((_team_energy(sim, e) * e.goalie_skill) >> 12) + 0x14)
		sim.last_passer = c.slot
		sim.action_pass = false
		sim.action_shot = false
	else:
		# the passer sits out his own drop's flight: no take, no rebound, the
		# puck itself is untouched and stays collectable for everyone else.
		# Stick checks against a carrier below are unaffected (separate path).
		if e.slot == sim.drop_exclude and puck.timer_c > 0:
			return false
		if e.line_slot == 0:
			# close gate: limit how far from the goalie's centre a body/stick
			# save reaches. With the envelope active this widens laterally (X
			# axis) only; depth stays narrow so shots from the rink side are
			# not clipped merely for being near the goalie. Original keeps the
			# stock circular 8 px gate exactly.
			if sim.goalie_envelope_lateral == 0:
				if d2 > 0x40:
					return false
			else:
				var save_reach := 8
				if sim.goalie_envelope_lateral > save_reach:
					save_reach = sim.goalie_envelope_lateral
				if absi(Sim._s16(e.xi - puck.xi)) > save_reach:
					return false
			if was_shot and _goalie_rebound_danger(sim, puck, e, contact_checked):
				return true
		var vx := Sim._s16(puck.vx)
		var vy := Sim._s16(puck.vy)
		var v2 := vx * vx + vy * vy
		var hold := 0
		if not sim.shot_in_flight:
			hold = (e.goalie_skill * 0x2bc) & 0xffff
		hold = Sim._s16(hold + 0x32c8)
		if e.anim < 0x13c5 or e.anim > 0x14ad:
			if v2 <= hold * hold or (e.slot == sim.pass_target and sim.random(2) != 0):
				if e.rebound_protect_timer > 0:
					# dangerous rebound protection: do not corral the rebound,
					# release it loose so slow cornerward shots can escape.
					# Do not randomize velocity -- the rebound proceeds on its
					# original trajectory during the protection window.
					sim.play_sfx(0x99)
					update_carrier(sim, e)
					sim.puck_carrier = -1
					return false
				puck.vz = 0
				# an X-ready skater shoots the one-timer at once instead of catching
				if sim.x_contact_ready(e):
					sim.fire_x_onetimer(e)
					return false
				take_puck(sim, e)
				if e.line_slot != 0:
					return false
				if puck.zi > 8:
					puck.z = (8 << 16) | (puck.z & 0xffff)
				puck.vx = Sim._s16(puck.vx) >> 2
				puck.vy = Sim._s16(puck.vy) >> 2
				e.save_result = save
				return false
		e.timer_c = 8
	sim.play_sfx(0x99)
	update_carrier(sim, e)
	if e.rebound_protect_timer > 0:
		sim.puck_carrier = -1
	else:
		release_puck_random(sim)
	return false

## a signed division truncated towards zero, like the original's shift with the sign correction
static func _div_trunc(v: int, d: int) -> int:
	return -((-v) / d) if v < 0 else v / d

## puck_hits_player (0x57096): a loose puck against a goalie's body (a, b: the goalie's offset from
## the puck). It ends a shot, may count as a save (as in goalie_save, the speed is |vx| + |vy|);
## slow enough for his rating (+0x5b) he takes it (take_puck), otherwise it is knocked loose from a
## carrier and bounces off him (half the offset of the puck, in the direction opposite his motion)
static func puck_hits_player(sim: Sim, puck: Entity, e: Entity, a: int, b: int, contact_checked = null) -> void:
	if contact_checked == null:
		contact_checked = [false]
	var pass_shot := sim.puck_is_pass_shot
	sim.puck_is_pass_shot = false   # a pass-shot is resolved at the first goalie contact
	var was_shot := sim.shot_in_flight or pass_shot
	var save := 0
	if sim.no_stats:
		return
	# the side of the body that is hit (kept in scratch_e03ac, not used further): a straight hit
	# draws a random number
	var rel := (Tables.direction8(Sim._s16(-a), Sim._s16(-b)) - ((e.heading >> 16) & 0xffff)) & 7
	if (rel & 3) == 0:
		sim.random(0x100)
	if e.frame >= 0x206 and e.frame < 0x216 and puck.zi >= 5:
		return
	e.save_result = 0
	if not sim.save_clip_shown and (e.flags & Entity.F_PLAYER2) == 0 and sim.shot_in_flight \
			and (e.slot < 6) != (sim.last_shooter < 6):
		var sh := sim.entities[sim.last_shooter]
		if absi(sh.yi) > 0x58 and (sh.yi > 0) != ((e.flags & Entity.F_ATTACK_UP) != 0):
			var s := Sim._s16(absi(Sim._s16(puck.vy)) + absi(Sim._s16(puck.vx)))
			if s > 0x4268 or (s > 0x1770 and e.anim >= 0x119d and e.anim <= 0x121d):
				save = 1
	shot_landed(sim)
	if was_shot and e.line_slot == 0 and _goalie_rebound_danger(sim, puck, e, contact_checked):
		return
	update_carrier(sim, e)
	if not sim.play_stopped and absi(Sim._s16(puck.vy)) > 0xfa0:
		sim.play_sfx(0xa1 if (e.flags & Entity.F_PLAYER2) else 0x7d)
	sim.play_sfx(0x9d if absi(Sim._s16(puck.vy)) > 0xbb8 else 0xa3)
	if sim.puck_carrier < 0:
		var lim := Sim._s16(sim.random(Sim._s16(((((e.shot_skill * 5) >> 2) + 2) << 9))) + 0x2000)
		if absi(Sim._s16(puck.vx)) <= lim and absi(Sim._s16(puck.vy)) <= lim and (e.flags2 & Entity.F2_UNSELECTABLE) == 0 and e.rebound_protect_timer <= 0:
			puck.vz = 0
			if puck.zi > 8:
				puck.z = (8 << 16) | (puck.z & 0xffff)
			puck.vx = Sim._s16(puck.vx) >> 2
			puck.vy = Sim._s16(puck.vy) >> 2
			take_puck(sim, e)
			e.save_result = save
			return
	else:
		var c := sim.entities[sim.puck_carrier]
		sim.puck_carrier = -1
		c.timer_c = 0x14
		sim.last_passer = c.slot
		sim.action_pass = false
		sim.action_shot = false
	if e.rebound_protect_timer > 0:
		# dangerous rebound protection: do not deflect or otherwise change
		# puck velocity; the rebound proceeds on normal physics
		return
	puck.vz = 0
	if puck.zi > 10:
		puck.z = (10 << 16) | (puck.z & 0xffff)
	e.timer_c = 10
	e.target_y = 4
	var pa := Sim._s16(puck.xi - e.xi)
	var pb := Sim._s16(puck.yi - e.yi)
	if pb == 0:
		var fo := Tables.frame_offset(e.frame, (e.flags4 & Entity.F4_MIRROR) != 0)
		pa = fo.x
		pb = fo.y
	if pb == 0:
		pb = 1
	if (pb ^ Sim._s16(e.vy)) >= 0:
		pb = Sim._s16(-pb)
	puck.vx = Sim._s16(((Entity.to_s8(pa) >> 1) << 8) | (puck.vx & 0xff))
	puck.vy = Sim._s16(((Entity.to_s8(pb) >> 1) << 8) | (puck.vy & 0xff))
	puck_spin(sim, puck, pa)

## attach_puck_to_stick (0x56d06): the puck meets a skater's stick or body (d2: the squared distance
## the caller measured; a low puck in another frame than the rolling ones needs its low 4 bits clear,
## a rolling one at stick height is too high). He becomes the carrier (update_carrier, not the
## referee): the high bytes of the puck's velocity hold its offset from him (that of his frame when
## level with him). A puck in the air hurts: hard enough (speed over 3000) and high (over 12) it
## knocks him down, otherwise he is stung (animation 0x84b).
static func attach_puck_to_stick(sim: Sim, puck: Entity, e: Entity, d2: int) -> void:
	# no stick-stop glue on the passer's own travelling drop (as above)
	if e.slot == sim.drop_exclude and puck.timer_c > 0:
		return
	# dangerous rebound protection: the originating goalie must not
	# stick-stop or deflect the rebound during the protection window
	if e.line_slot == 0 and e.rebound_protect_timer > 0:
		return
	var f := puck.frame
	if f >= 0x430 and f <= 0x467:
		if f <= 0x44f and (f & 1) and puck.zi > 8:
			return
	elif puck.zi <= 8 and (d2 & 0xf) != 0:
		return
	# a genuine contact (same criteria as a normal catch) inside an X ready
	# window shoots the one-timer at once instead of catching the puck
	if sim.x_contact_ready(e):
		sim.fire_x_onetimer(e)
		return
	if e.slot != Entity.Slot.REFEREE:
		update_carrier(sim, e)
	puck.vz = 0
	e.timer_c = 8
	var a := Sim._s16(puck.xi - e.xi)
	var b := Sim._s16(puck.yi - e.yi)
	if b == 0:
		var fo := Tables.frame_offset(e.frame, (e.flags4 & Entity.F4_MIRROR) != 0)
		a = fo.x
		b = fo.y
	var vx := Sim._s16(puck.vx)
	var vy := Sim._s16(puck.vy)
	puck.vx = Sim._s16(((a & 0xff) << 8) | (puck.vx & 0xff))
	puck.vy = Sim._s16(((b & 0xff) << 8) | (puck.vy & 0xff))
	puck_spin(sim, puck, a)
	if puck.zi <= 8:
		if e.anim != 0x84b:
			sim.play_sfx(0xa3)
		return
	var sfx := 0xa3
	if vx * vx + vy * vy > 0x895440 and puck.zi > 0xc:
		sfx = 0xa2
		knock_down(sim, puck, e)
	if e.anim != 0x84b:
		sim.play_sfx(sfx)
	if (e.flags & Entity.F_BUSY) == 0 and e.slot != Entity.Slot.REFEREE:
		e.flags |= Entity.F_BUSY
		Anim.set_animation(e, 0x84b)    # stung by the puck

## take_puck (0x56f5a): a player becomes the carrier. A penalty shooter playing the puck again ends
## the penalty shot; the other team's history of carriers no longer gives assists; the first touch
## after a faceoff wins it (an offensive zone faceoff past y 0x4e), the crowd stirs; a completed
## pass; a goalie ends the shot and gets 140 steps (5 after a poke check) to play the puck; the
## user follows the puck to the new carrier of his team
static func take_puck(sim: Sim, e: Entity) -> void:
	sim.puck_carrier = e.slot
	sim.puck_is_pass_shot = false   # the puck was taken: any pass-shot ends
	var team := sim.team_of(e)
	var opp := sim.opponents_of(e)
	if sim.penalty_shot and Entity.to_s8(e.roster_idx) == team.carrier_history[0]:
		Rules.end_penalty_shot(sim)
		sim.one_timer = false
		sim.breakaway = false
	opp.carrier_history[1] = Entity.to_s16(opp.carrier_history[1] | 0xff00)
	opp.carrier_history[2] = Entity.to_s16(opp.carrier_history[2] | 0xff00)
	opp.flags |= 8
	if sim.misc_first_touch:
		sim.misc_first_touch = false
		if not sim.no_stats:
			team.faceoffs_won += 1
			var up := (e.flags & Entity.F_ATTACK_UP) != 0
			if (sim.puck.yi > 0x4e and up) or (sim.puck.yi < -0x4e and not up):
				team.offensive_faceoffs += 1
		sim.add_crowd(200, 1000)
		if (e.flags & Entity.F_PLAYER2) == 0:
			sim.excitement += 10
	else:
		sim.play_sfx(0x9b)
	pass_completed(sim, e)
	sim.action_pass = false
	sim.action_shot = false
	if e.line_slot == 0:
		shot_landed(sim)
		Rules.end_penalty_shot(sim)
		e.timer_b = 5 if e.anim == 0x181 else 0x8c   # time until the goalie must play the puck
	follow_puck_user_switch(sim, e.slot)

## pass_completed (0x50afe): a pass to a team mate (the pass target, shot_power's high word) counts
## for the team
static func pass_completed(sim: Sim, e: Entity) -> void:
	if sim.pass_target >= 0 and (sim.pass_target < 6) == (e.slot < 6) and not sim.no_stats:
		sim.team_of(e).passes_completed += 1
	sim.pass_target = -1

## follow_puck_user_switch (0x5b1ce): a user follows the puck to the new carrier of his team (the
## second user first when he made the pass)
static func follow_puck_user_switch(sim: Sim, slot: int) -> void:
	if sim.stubbed("follow_puck_user_switch", [slot]):
		return
	# locked users never follow the puck to a teammate: pin each to the lock
	# resolution (a no-op while settled) and take nothing
	var l1 := sim.user1_team != 0 and sim.lock_active(sim.user1_team - 1)
	var l2 := sim.user2_team != 0 and sim.lock_active(sim.user2_team - 1)
	if l1:
		sim.lock_reconcile_user(0)
	if l2:
		sim.lock_reconcile_user(1)
	if slot == sim.user1_slot or slot == sim.user2_slot:
		return
	var t := 2 if slot >= 6 else 1
	if sim.user2_slot == sim.last_passer:
		if sim.user2_team == t:
			if l2:
				return
			sim.user2_slot = sim.find_switch_target(slot, sim.user2_slot)
			_assist_on_takeover(sim, slot)
			return
		if t != sim.user1_team:
			return
	elif sim.user1_team != t:
		if t != sim.user2_team:
			return
		if l2:
			return
		sim.user2_slot = sim.find_switch_target(slot, sim.user2_slot)
		_assist_on_takeover(sim, slot)
		return
	if l1:
		return
	sim.user1_slot = sim.find_switch_target(slot, sim.user1_slot)
	_assist_on_takeover(sim, slot)

## a user who just took the puck with his goalie starts in assisted path mode
static func _assist_on_takeover(sim: Sim, slot: int) -> void:
	if sim.entities[slot].line_slot == 0:
		var t := 1 if sim.entities[slot].flags & Entity.F_PLAYER2 else 0
		sim.assist_arm(t)

## shot_landed (0x55d28): the shot in flight (stop_flags 0x10) reached a player or the net: with the
## puck in the shooter's attacking half a shot on goal (the crowd, the excitement, the team's
## shots and power play shots, the game summary, the shooter's shots, the goalie's shots against)
static func shot_landed(sim: Sim) -> void:
	if not sim.shot_in_flight:
		return
	sim.shot_in_flight = false
	if sim.play_stopped:
		return
	# no shooter (-1, a goal nobody touched the puck for): the original reads the record before
	# the entities, whose flags byte is the away team's box queue entry 22
	var flags: int = sim.teams[1].box_queue[22] & 0xff if sim.last_shooter < 0 else sim.entities[sim.last_shooter].flags
	if ((flags & Entity.F_ATTACK_UP) != 0) != (sim.puck.yi > 0):
		return
	sim.add_crowd(100, 1000)
	sim.excitement = Entity.to_s16(sim.excitement + 10)
	if sim.no_stats or sim.last_shooter < 0:
		return
	var s := sim.entities[sim.last_shooter]
	var team := sim.team_of(s)
	var opp := sim.opponents_of(s)
	team.shots += 1
	if sim.power_play and team.skaters_on_ice > opp.skaters_on_ice:
		team.pp_shots += 1
	sim.gs_trailer[4 if (s.flags & Entity.F_PLAYER2) else 2] += 1
	var r := Entity.to_s8(s.roster_idx)
	if r < 0x19:
		team.add_stat(r, Team.ST_SHOTS)
	var gr := Entity.to_s16(opp.goalie_request)
	var lt := Lines.line_table(opp)
	if gr >= 0 and 0x24 + gr < lt.size():
		var g := lt[0x24 + gr] - 0x19
		if g >= 0 and g < 3:
			opp.goalie_stats[g][1] += 1

## release_puck_random: the puck squirts away from a failed take
static func release_puck_random(sim: Sim) -> void:
	sim.puck_carrier = -1
	var puck := sim.puck
	puck.vy = sim.random(0x2000) - 0x1000
	puck.vx = sim.random(0x2000) - 0x1000
	puck.vz = sim.random(0x1000)
	puck_spin(sim, puck, puck.vz)

## puck_spin / puck_flat: puck frame bookkeeping (flat disc vs rolling)
## a: the value in scratch_a of the caller (its low bit flips the spin)
static func puck_spin(sim: Sim, puck: Entity, a: int) -> void:
	# the original adds the two velocity words (+0xc, +0xe) as they are
	if puck.vx + puck.vy < 0x14:
		puck_flat(sim, puck)
		return
	puck.spin = ((a & 1) ^ puck.spin) & 3
	puck.anim_hold = -1
	Anim.set_animation(puck, 0x239)

static func puck_flat(_sim: Sim, puck: Entity) -> void:
	if puck.anim_pos > 3 and puck.anim_pos < 0xc:
		puck.spin ^= 2
	puck.spin |= 4
	puck.anim_pos = 0
	puck.anim_hold = -1

## net_push_off (0x54990): now and then (1 in 32) a skater hitting the net hard (a velocity word
## over 0x1b58) with the puck near it knocks the net off its pegs: the net takes a quarter of his
## velocity, he stops and the whistle goes (infraction 0x1e)
static func net_push_off(sim: Sim, e: Entity, net: Entity) -> bool:
	if sim.random(0x20) != 0:
		return false
	if absi(Sim._s16(sim.puck.yi - net.yi)) > 0x28:
		return false
	if absi(e.vx) < 0x1b59 and absi(e.vy) < 0x1b59:
		return false
	net.vx = e.vx >> 2
	net.vy = e.vy >> 2
	e.vx = 0
	e.vy = 0
	sim.action_hold_camera = true
	if not sim.play_stopped:
		Rules.queue_infraction(sim, e, Rules.INF_NET_OFF)
	return true

# --------------------------------------------------------------------------------------------
# passing (pass_button, do_pass, pass_to_entity, pass_lead)
# --------------------------------------------------------------------------------------------

## pass_button (0x5514e): while the pass is aimed: when A changes (is released) it goes out; a
## direction held is taken as the aim (the scratch control byte then marked "no direction") and
## the pass goes out at once, except for a user on the mouse, who releases A
static func pass_button(sim: Sim, e: Entity) -> void:
	if (sim.scratch_ac & 0x10) == 0:
		if sim.scratch_a & 8:
			return
		var dir := sim.scratch_a & 7
		if dir == 0 or dir == 4:
			# Potential drop pass: the carrier travels one vertical way and aims
			# the opposite vertical way while B is still held. Firing at once
			# (the legacy behavior below) would throw a normal fast pass before
			# B is ever released, so the release-time drop in Sim._try_drop_pass
			# could never trigger. Aim (pending_dir) but wait for the B release
			# instead; the release decides drop vs normal (same shared rule, so
			# a waited aim always resolves there). Same-way, stationary with no
			# travel, goalie and non-vertical holds keep the legacy fire.
			# Skaters only: goalie clears keep their up-ice behavior below.
			# With the setting off there is no drop to wait for: fires as the original does.
			if e.line_slot != 0 and sim.opt_drop_pass[clampi(e.team, 0, 1)] and sim._drop_eligible(e, dir):
				if sim.pending_dir != dir:
					Sim.drop_dbg("DROPDBG hold-aim slot=%d dir=%d vy=%d arm_vy=%d facing=%d -> waiting for B release" % [e.slot, dir, e.vy, sim.drop_arm_vy, e.facing])
				sim.pending_dir = dir
				return
		sim.pending_dir = sim.scratch_a & 7
		sim.scratch_a |= 8
		if e.flags & Entity.F_USER:
			if sim.controller_type[0 if e.slot == sim.user1_slot else 1] == 1:
				return
	do_pass(sim, e)

## do_pass (0x54df4): the carrier lets the puck go. A computer player with a lane picked
## (ai_choose_pass_target: pass_ok, the target in +0x48) passes to him directly; otherwise the
## shot power is the passing rating (8 for a goalie) x 4 + 0xa0 and the receiver is the team mate
## nearest to the puck in the aimed direction (pending_dir, one step either side counting 0x10000
## more): a user with an open lane passes directly, else the pass leads him (pass_lead); with nobody
## there the puck goes the aimed way at that power (a blind pass). A goalie clears it up the ice
## (and the users follow the puck), a skater passes fore or backhand.
static func do_pass(sim: Sim, e: Entity) -> void:
	var puck := sim.puck
	sim.one_timer = false
	sim.action_pass = false
	sim.puck_carrier = -1
	sim.drop_exclude = -1   # a new intentional launch supersedes any drop flight
	e.timer_c = 0x10
	sim.last_passer = e.slot
	if (e.flags & Entity.F_USER) == 0 and e.pass_ok != 0 and e.pass_target >= 0:
		pass_to_entity(sim, e, sim.entities[e.pass_target])
		return
	sim.shot_power = (8 if e.line_slot == 0 else e.pass_skill) * 4 + 0xa0
	# Pass Speed: scale the calculated pass power by 13/10 when 1.3x is active,
	# preserving direction and relative pass strength. Scaling shot_power here
	# flows into both the blind pass (below) and the lead pass (pass_lead reads
	# sim.shot_power >> 2). pass_to_entity scales its own vx/vy separately.
	if MatchSettings.pass_speed == 1:
		sim.shot_power = Sim._s16((sim.shot_power * 13) / 10)
	var best: Entity = null
	var best_d := 0xffffffff
	var first := 0 if e.slot < 6 else 6
	for i in 6:
		var p := sim.entities[first + i]
		if p == e or p.line_slot <= 0 or (p.flags2 & Entity.F2_UNSELECTABLE):
			continue
		var dx := Sim._s16(p.xi - puck.xi)
		var dy := Sim._s16(p.yi - puck.yi)
		var d := (Tables.direction8(dx, dy) - sim.pending_dir) & 7
		if d <= 1 or d == 7:
			var score := (dy * dy + dx * dx + (0 if d == 0 else 0x10000)) & 0xffffffff
			if score <= best_d:
				best_d = score
				best = p
	if best == null:
		# (no direction, 8: the original reads past the table into random_seed, which follows it)
		var v: Array = Tables.dir8_vectors[sim.pending_dir] if sim.pending_dir < 8 \
			else [Sim._s16(sim.seed), Sim._s16(sim.seed >> 16)]
		puck.vy = Sim._s16(_div_trunc(Sim._s32((v[1] * sim.shot_power) << 10), 3000) + e.vy)
		puck.vx = Sim._s16(_div_trunc(Sim._s32((v[0] * sim.shot_power) << 10), 3000) + e.vx)
		puck.vz = sim.random(0x1000)
		# A blind (no-receiver) B pass launched toward the defending goal is a
		# goal-directed pass-shot: if the goalie saves it, it can enter the
		# dangerous-rebound handling just like a shot. Ordinary passes to team
		# mates (pass_to_entity / pass_lead, above) are never pass-shots and are
		# untouched by this.
		var pass_goal_y := 0xe8 if (e.flags & Entity.F_ATTACK_UP) else -0xe8
		if Sim._s16(-puck.xi) * Sim._s16(puck.vx) + Sim._s16(pass_goal_y - puck.yi) * Sim._s16(puck.vy) > 0:
			sim.puck_is_pass_shot = true
			sim.shot_origin_x = puck.xi
			sim.shot_origin_y = puck.yi
			sim.shot_traffic_count = _shot_lane_traffic(sim, e, puck.xi, puck.yi, pass_goal_y)
			sim.shot_accuracy_captured = e.shot_accuracy
			sim.shot_velocity_captured = Sim.isqrt(puck.vx * puck.vx + puck.vy * puck.vy)
	else:
		if (e.flags & Entity.F_USER) and pass_lane_ok(sim, e, best):
			pass_to_entity(sim, e, best)
			return
		pass_lead(sim, best)
	var a := 0
	if e.line_slot == 0:
		# the goalie clears towards his own blue line
		if (puck.vy < 0) != ((e.flags & Entity.F_ATTACK_UP) == 0):
			puck.vy = Sim._s16(-puck.vy)
		a = 0x1b9
		e.flags2 |= Entity.F2_TURNING
		if e.flags & Entity.F_USER:
			if best != null and (best.flags & Entity.F_USER) == 0:
				if e.slot == sim.user1_slot:
					if sim.user1_slot != best.slot:
						sim.user1_slot = sim.find_switch_target(best.slot, sim.user1_slot)
				elif best.slot != sim.user2_slot:
					sim.user2_slot = sim.find_switch_target(best.slot, sim.user2_slot)
			else:
				sim.switch_to_nearest(e, 0 if e.slot == sim.user1_slot else 1)
	else:
		var d := Tables.direction8(puck.vx, puck.vy)
		a = 0x3c1 if shot_is_backhand(e, d) else 0x389
	Anim.set_animation(e, a)
	e.flags |= Entity.F_BUSY
	# a lifted pass (the high byte of vz 6 or more) sounds different
	sim.play_sfx(0x99 if Entity.to_s8(puck.vz >> 8) >= 6 else 0x98)
	if e.flags & Entity.F_USER:
		Sim.drop_dbg("DROPDBG PASS! slot=%d pend=%d edge=%d puck=%d,%d v=%d,%d vz=%d" % [e.slot, sim.pending_dir, 1 if (sim.scratch_ac & 0x10) != 0 else 0, puck.xi, puck.yi, puck.vx, puck.vy, puck.vz])

# --------------------------------------------------------------------------------------------
# dump (NHL94 A-tap saucer: Pass_ChooseTargetSpot + Pass_LaunchSaucerPass)
# --------------------------------------------------------------------------------------------

## saucer target tables in the attacking-top frame (engine/passing.py, FUN_000f67e4):
## own-zone dumps go deep up-ice to the boards side of the facing half, attacking-zone dumps
## just inside the zone; goalie dumps run to centre ice. Values are rink units, shared with the
## NHL95 rink (half-width 160, half-height 264: 0x74/0xc2/0xab/0x103 all lie on the ice).
const SAUCER_OWN := [[0x74, 0xc2], [0x74, 0xc2], [0x74, 0xc2], [0x74, 0xc2],
	[-0x74, 0xc2], [-0x74, 0xc2], [-0x74, 0xc2], [-0x74, 0xc2]]
const SAUCER_ATK := [[-5, 0xab], [-5, 0xab], [-5, 0xab], [-5, 0xab],
	[-5, 0xab], [-5, 0xab], [-5, 0xab], [-5, 0xab]]
const SAUCER_GOALIE := [[-5, -9], [0x32, -9], [0x32, -9], [0x32, -9],
	[-5, -9], [-0x32, -9], [-0x32, -9], [-0x32, -9]]
const SAUCER_DEEP_Y := 0x8a         # deep-corner |y| that forces the 0x103 target
const SAUCER_DEEP_X := 0x37         # ... while |x| is inside this
const SAUCER_DEEP_T2 := 0x103       # deep-corner target y (behind the net area boards)
const SAUCER_XLEAD := 0x3c          # skater target-x clamp vs the passer
const SAUCER_SHORT_T := 0x12        # attack-zone / goalie flight word (low, short hang)
const SAUCER_LONG_T := 0x3a         # own-zone flight word (higher, longer hang)

## saucer_target (FUN_000f67e4): the dump target spot (tx, ty) and flight word t for carrier `e`.
## Skaters pick the table by zone progress towards the attacked goal (own blue line gates);
## goalies always use their centre-ice table. Facing is normalized to the attacking-top frame
## (bottom attackers +4) and the table spot is negated back for them, jittered by rand(0xa),
## with the skater target-x clamped within 0x3c of the passer (goalies skip the clamp).
static func saucer_target(sim: Sim, e: Entity) -> Array:
	var top := (e.flags & Entity.F_ATTACK_UP) != 0
	var is_goalie := e.line_slot == 0
	var table: Array = SAUCER_GOALIE
	var own_zone := false
	if not is_goalie:
		var prog := e.yi if top else -e.yi
		own_zone = prog < Sim.BLUE_LINE_Y
		table = SAUCER_OWN if own_zone else SAUCER_ATK
	var fd := e.facing
	if not top:
		fd = (fd + 4) & 7
	var t1: int = table[fd & 7][0]
	var t2: int = table[fd & 7][1]
	if not is_goalie and not own_zone and absi(e.yi) >= SAUCER_DEEP_Y and absi(e.xi) <= SAUCER_DEEP_X:
		t2 = SAUCER_DEEP_T2
	if not top:
		t1 = -t1
		t2 = -t2
	t1 = Sim._s16(t1 + sim.random(0xa))
	t2 = Sim._s16(t2 + sim.random(0xa))
	var tx := Sim._s16(t1)
	if not is_goalie:
		var d := Sim._s16(t1 - e.xi)
		if d >= 0:
			var over := Sim._s16(d - SAUCER_XLEAD)
			if over >= 0:
				tx = Sim._s16(t1 - over)
		else:
			var under := Sim._s16(d + SAUCER_XLEAD)
			if under < 0:
				tx = Sim._s16(t1 - under)
	var flight := SAUCER_SHORT_T
	if not is_goalie and own_zone:
		flight = SAUCER_LONG_T
	return [tx, Sim._s16(t2), flight]

## dump_puck (dopass saucer branch + FUN_000f6778): the carrier lobs the puck to the saucer
## target with no designated receiver (never assisted). vz = isqrt(12t) and v = dist/(vz/3)
## are the literal Genesis formulas, meaningful here because the units match: 16.16 positions,
## 16-bit velocities, pos += 16*v per step, gravity 6*16 per step (NHL94 NTSC runs d4 = 17, a ~6%
## rate difference inside gameplay tolerance; the rink scales match, so the tables port as-is).
## The shared dopass tail is kept: fore/backhand pass-release art (0x389/0x3c1, reusing the pass
## animation — NHL94 uses its pass release art here too), busy follow-through, the lifted-pass
## sfx, and the goalie up-ice reflection. Puck spin marks the rolling visual (presentation only).
static func dump_puck(sim: Sim, e: Entity) -> void:
	var puck := sim.puck
	sim.one_timer = false
	sim.action_pass = false
	sim.puck_carrier = -1
	sim.pass_target = -1
	sim.drop_exclude = -1   # as in do_pass
	e.timer_c = 0x10
	sim.last_passer = e.slot
	var tgt := saucer_target(sim, e)
	var tx: int = tgt[0]
	var ty: int = tgt[1]
	var t: int = tgt[2]
	var vz := Sim.isqrt32((t * 0xc) << 16)
	var q := vz / 3
	if q == 0:
		q = 1
	var dx := Sim._s16(tx - puck.xi)
	var dy := Sim._s16(ty - puck.yi)
	puck.vx = Sim._s16(_div_trunc(Sim._s32(dx << 16), q))
	puck.vy = Sim._s16(_div_trunc(Sim._s32(dy << 16), q))
	puck.vz = Sim._s16(vz)
	# NHL94 always starts the saucer spinning (puckflip $0102D2): the spin facing bus is
	# (spin ^ (vz & 1)) & 3 with the rolling art 0x239. This uses the same presentation-only
	# spin state as puck_spin (consumed by Anim.advance direction indexing, never physics),
	# but skips its slow-puck flat gate so that even slow sideways dumps tumble in flight.
	puck.spin = ((puck.vz & 1) ^ puck.spin) & 3
	puck.anim_hold = -1
	Anim.set_animation(puck, 0x239)
	if e.line_slot == 0:
		# goalie clears keep travelling up-ice, away from his own net (dopass exit rule)
		if (puck.vy < 0) != ((e.flags & Entity.F_ATTACK_UP) == 0):
			puck.vy = Sim._s16(-puck.vy)
	var d := Tables.direction8(puck.vx, puck.vy)
	Anim.set_animation(e, 0x3c1 if shot_is_backhand(e, d) else 0x389)
	e.flags |= Entity.F_BUSY
	sim.play_sfx(0x99 if Entity.to_s8(puck.vz >> 8) >= 6 else 0x98)

# --------------------------------------------------------------------------------------------
# directional drop pass (B release with UP/DOWN alone, moving opposite)
# --------------------------------------------------------------------------------------------

## Drop-pass trajectory (measured, shift-9 puck friction): the puck leaves the
## blade with DROP_SPEED and crawls to ~DROP_DIST by plain integration, slow
## and controlled (a blind pass is ~13000 fast and travels 100+). There is no
## teleport: the displacement emerges frame by frame. The slowest case (a
## stopped carrier: separation is puck travel alone) stays inside catch range
## for ~100 steps, so the flight window below outlasts it; the carrier's own
## 0x10 timer covers only the release instant. Nobody else's pickup changes
## (catch radius merely halved while the flight runs; deliberate takes inside 7
## still work, and the exclusion below touches only the passer).
const DROP_DIST := 20
const DROP_SPEED := 0x1A0
const DROP_FLIGHT := 0x68

## drop_pass: the carrier leaves the puck a short step behind (UP = +y, DOWN = -y),
## with no horizontal component (ignores the carrier's vx). The puck is NOT
## repositioned: it starts at the blade and travels by normal integration.
## Uses the normal pass-release art (0x389/0x3c1) and busy follow-through,
## grounded (vz 0). The puck's pickup timer runs the flight window (catch radius
## halved for everyone meanwhile, deliberate collection unaffected) and the
## passer sits the flight out via drop_exclude (below), so he cannot reclaim
## his own travelling drop; both expire on their own and any later intentional
## launch supersedes them.
static func drop_pass(sim: Sim, e: Entity, dir: int) -> void:
	var puck := sim.puck
	sim.one_timer = false
	sim.action_pass = false
	sim.puck_carrier = -1
	sim.pass_target = -1
	e.timer_c = 0x10
	sim.last_passer = e.slot
	puck.vx = 0
	puck.vy = Sim._s16(DROP_SPEED if dir == 0 else -DROP_SPEED)
	puck.vz = 0
	puck.timer_c = DROP_FLIGHT
	sim.drop_exclude = e.slot
	var dd := Tables.direction8(puck.vx, puck.vy)
	Anim.set_animation(e, 0x3c1 if shot_is_backhand(e, dd) else 0x389)
	e.flags |= Entity.F_BUSY
	sim.play_sfx(0x98)
	Sim.drop_dbg("DROPDBG DROP! slot=%d dir=%d puck=%d,%d v=%d,%d" % [e.slot, dir, puck.xi, puck.yi, puck.vx, puck.vy])

## pass_to_entity (0x54d63): a direct pass: the receiver (PASS_RECEIVER) skates onto a soft puck
## (a random speed, less for a better passer); the puck's pickup timer is cleared
static func pass_to_entity(sim: Sim, e: Entity, target: Entity) -> void:
	e.timer_c = 0x28
	if not sim.no_stats:
		sim.team_record(e).passes += 1
	sim.pass_target = target.slot
	e.pass_ok = 0
	target.set_state_reset(Entity.State.PASS_RECEIVER)
	sim.puck.vz = 0
	var spread := Sim._s16((0x12 - e.pass_skill) * 0x14)
	sim.puck.vx = Sim._s16(sim.random(spread))
	sim.puck.vy = Sim._s16(sim.random(spread))
	# Pass Speed: scale direct pass velocity by 13/10 when 1.3x is active,
	# preserving direction and relative differences between pass strengths.
	if MatchSettings.pass_speed == 1:
		sim.puck.vx = Sim._s16((sim.puck.vx * 13) / 10)
		sim.puck.vy = Sim._s16((sim.puck.vy * 13) / 10)
	sim.puck.timer_c = 0

## pass_lead (0x551cf): the pass is led to where the receiver (PASS_RECEIVER) will be: the flight
## time t (in units of 4 steps, 1..0x18) solves |q + v t| = speed t for his offset q (from the point
## his frame stands on, /4) and velocity v (x 0xf0 / 0x10000) at a quarter of the shot power, in the
## original's 16 bit words; the puck is lifted up to 12 (random above 6), the receiver waits t x 8 - 10
## steps (a byte) and skates to the meeting point; the puck's pickup timer runs 6 steps less
static func pass_lead(sim: Sim, target: Entity) -> void:
	var puck := sim.puck
	if not sim.no_stats:
		sim.team_record(target).passes += 1
	sim.pass_target = target.slot
	target.set_state_reset(Entity.State.PASS_RECEIVER)
	var o := Tables.frame_offset(target.frame, (target.flags4 & Entity.F4_MIRROR) != 0)
	var dx := Sim._s16(o.x + target.xi - puck.xi)
	var dy := Sim._s16(o.y + target.yi - puck.yi)
	var qx := dx >> 2
	var qy := dy >> 2
	var tvx := Sim._s16((Sim._s16(target.vx) * 0xf0) >> 16)
	var tvy := Sim._s16((Sim._s16(target.vy) * 0xf0) >> 16)
	var b := Sim._s16((tvx * qx + tvy * qy) * 2)
	var speed := sim.shot_power >> 2
	var a := Sim._s16(tvx * tvx + tvy * tvy - Sim._s16(speed) * Sim._s16(speed))
	var disc := Sim._s32(b * b - Sim._s32(Sim._s32((qx * qx + qy * qy) * a) << 2))
	var root := Sim.isqrt32(disc) if disc > 0 else 0
	a = a >> 2
	if a == 0:
		a = 1
	var t := 0
	var r := Sim._s16(root)
	for k in 2:
		t = Sim._s16(_div_trunc(r - b, a))
		if t >= 0:
			break
		r = Sim._s16(-root)
	if t <= 0:
		t = 1
	if t > 0x18:
		t = 0x18
	var h := t if t < 0xc else 0xc
	if h > 6:
		h = sim.random(h >> 1) + ((h + 1) >> 1)
	puck.vz = Sim._s16(((h & 0xff) << 8) | (puck.vz & 0xff))
	target.react_timer = Entity.to_s8((t << 3) - 10)
	# the puck's +0x3e (word_dff5a): while it runs, the puck is harder to pick up (puck_player_interaction)
	puck.timer_c = target.react_timer - 6
	var lx := ((tvx * t) >> 1) + dx
	var ly := ((tvy * t) >> 1) + dy
	# (the lead is computed in the scratch dwords e03bc / e03c0)
	sim.scratch_a = Sim._s16(lx)
	sim.scratch_b = Sim._s16(ly)
	target.target_x = Sim._s16(puck.xi + lx)
	target.target_y = Sim._s16(puck.yi + ly)
	var tt := Sim._s16(t * 0x78)
	puck.vx = Sim._s16(_div_trunc(Sim._s32(lx << 16), tt))
	puck.vy = Sim._s16(_div_trunc(Sim._s32(ly << 16), tt))

## pass_lane_ok (0x54c09): may a user pass directly (pass_to_entity) to a team mate: not a goalie,
## no breakaway, from his own side of his blue line, back towards his own net, both skating that
## way, the receiver (a step ahead) on the passer's side of the line 0x4e, within 0x3c and 0x28, and
## the passer in the direction the receiver is skating
static func pass_lane_ok(sim: Sim, e: Entity, target: Entity) -> bool:
	var up := (e.flags & Entity.F_ATTACK_UP) != 0
	if e.line_slot == 0:
		return false
	if Rules.count_defenders_ahead(sim):
		return false
	var ty := target.yi
	var ey := e.yi
	var line := 0x4e if up else -0x4e
	if (ey > line) != up:
		return false
	if absi(ey) <= absi(ty) or absi(ey) > 0x76:
		return false
	if up and (target.vy < 0 or e.vy < 0):
		return false
	if not up and (target.vy > 0 or e.vy > 0):
		return false
	if ((Entity.to_s8(target.vy >> 8) + ty - 0x4e) ^ (ey - 0x4e)) < 0:
		return false
	if absi(ty - ey) > 0x3c or absi(e.xi - target.xi) > 0x28:
		return false
	var tdir := Tables.direction8(target.vx, target.vy)
	if tdir == 8:
		tdir = (target.heading >> 16) & 0xffff
	var rdir := Tables.direction8(e.xi - target.xi, e.yi - target.yi)
	return ((tdir - rdir + 1) & 7) < 3

# --------------------------------------------------------------------------------------------
# shooting (start_shot, shot_control, do_shot, shot_setup)
# --------------------------------------------------------------------------------------------

## start_shot (0x5786e): the wind up towards the middle of the net line (y 0xf0), fore or backhand;
## the shot power starts at 0xf
static func start_shot(sim: Sim, e: Entity) -> void:
	sim.pending_dir = 8
	sim.action_shot = true
	var target_y := 0xf0 if (e.flags & Entity.F_ATTACK_UP) else -0xf0
	var dir := Tables.direction8(Sim._s16(-e.xi), Sim._s16(target_y - e.yi))
	sim.scratch_a = dir           # (the aim at the net's centre in the scratch words)
	sim.scratch_b = target_y
	sim.shot_power = 0xf
	# the player is not "busy" during the wind up: shot_control runs every step until the release
	Anim.set_animation(e, Anim.SHOT_BACKHAND if shot_is_backhand(e, dir) else Anim.SHOT_FOREHAND)

## shot_control (0x578fa): every step of the wind up (the original's scratch inputs: dir the
## control word, 8 none; pressed the buttons that went down; changed those that went down or up).
## At frame 0xe the shot goes (do_shot). The direction held aims it. Before frame 0xa, A or C fake
## it (the deke animations); before frame 8 the power grows, and B let go (or, for a shooter rated
## below 10, frame 5) jumps to the release.
static func shot_control(sim: Sim, e: Entity, dir: int, pressed: int, changed: int) -> void:
	if e.anim_pos >= 0xe:
		do_shot(sim, e)
		return
	if (dir & 8) == 0:
		sim.pending_dir = dir & 7
		sim.scratch_a = dir & 7
	if e.anim_pos >= 0xa:
		return
	if pressed & 0x50:
		# fake: skate on with the puck
		sim.action_shot = false
		e.flags |= Entity.F_BUSY
		match e.anim:
			Anim.SHOT_FOREHAND: e.anim = 0x1265
			Anim.SHOT_BACKHAND: e.anim = 0x12dd
			0xdd3: e.anim = 0x1355
			0xe2b: e.anim = 0x138d
		return
	if e.anim_pos >= 8:
		return
	sim.shot_power = Sim._s16(sim.shot_power + 1)
	if (e.shot_skill < 0xa and e.anim_pos > 4) or (changed & 0x20):
		e.anim_pos = Sim._s16(0xe - e.anim_pos)

## Shot-lane traffic (Tweaked goalie rebounds only): at shot release, count the
## on-ice players of either team whose position sits within the wide corridor
## around the straight lane from the release point to the defending goal centre.
## The shooter and the defending goalie are excluded. The distance is the shortest
## distance to the finite segment (not the infinite line), so players behind the
## shooter or beyond the goal are never counted merely for being on the line.
## The count is stored on the sim at release and read at goalie contact, so players
## moving in the meantime do not change it. No randomness is consumed here.
static func _shot_lane_traffic(sim: Sim, shooter: Entity, origin_x: int, origin_y: int, goal_y: int) -> int:
	var half_w := MatchSettings.GOALIE_REBOUND_SHOT_LANE_CORRIDOR
	var defending_goalie := -1
	for i in 12:
		var p := sim.entities[i]
		if p.line_slot == 0 and p.own_goal_y() == goal_y:
			defending_goalie = i
	var count := 0
	for i in 12:
		var p := sim.entities[i]
		if p.slot == shooter.slot or i == defending_goalie:
			continue
		if p.line_slot < 0:
			continue
		var d := MatchSettings.shot_lane_point_segment_distance(float(p.xi), float(p.yi),
			float(origin_x), float(origin_y), 0.0, float(goal_y))
		if d <= half_w:
			count += 1
	return count

## do_shot (0x57c0b): the release. The shot power (less a quarter on the backhand) grows with the
## shooting rating (more for a good shooter near the net, then +1 for each of 10, 13, 14 passed) and
## the energy, x 0x5249 / 0x10000; a weak shot (power / 16 below 3) sounds different. The puck goes
## to the aim point of shot_targets in pending_dir (shot_setup aims a computer player) on the goal
## line, scattered unless the shooter is accurate and close; it is lifted by the target's height.
static func do_shot(sim: Sim, e: Entity) -> void:
	var puck := sim.puck
	shot_setup(sim, e)
	sim.last_shooter = e.slot
	sim.action_shot = false
	sim.drop_exclude = -1   # as in do_pass: a new launch ends any drop flight
	e.flags |= Entity.F_BUSY
	if sim.puck_carrier != e.slot and e.anim != 0xdd3 and e.anim != 0xe2b:
		sim.play_sfx(0x99)
		return
	sim.shot_in_flight = true
	sim.puck_is_pass_shot = false   # a new shot supersedes any pass-shot state
	sim.shot_origin_x = puck.xi
	sim.shot_origin_y = puck.yi
	sim.shot_traffic_count = _shot_lane_traffic(sim, e, puck.xi, puck.yi,
		0xe8 if (e.flags & Entity.F_ATTACK_UP) else -0xe8)
	sim.shot_accuracy_captured = e.shot_accuracy
	var sfx := 0xaa
	if e.anim == Anim.SHOT_BACKHAND or e.anim == 0xe2b:
		sim.shot_power = Sim._s16(sim.shot_power - (sim.shot_power >> 2))
	var skill := MatchSettings.shot_power_effective(e.shot_skill)
	if skill > 0xc and absi(e.xi) + absi(e.yi) < 0x1f4:
		skill += 2
	if skill > 0xe:
		skill += 1
	if skill > 0xd:
		skill += 1
	if skill > 0xa:
		skill += 1
	var es := Sim._s16((_team_energy(sim, e) * Sim._s16(skill)) >> 12)
	sim.shot_power = Sim._s16(sim.shot_power * (es + 0x14))
	sim.shot_power = Sim._s16(((sim.shot_power * 0x5249) & 0xffffffff) >> 16)
	if sim.breakaway:
		Rules.count_defenders_ahead(sim)
		sim.breakaway = sim.defenders_ahead != 0
	if Sim._s16(3 - (sim.shot_power >> 4)) > 0:
		sfx = 0x9a
	sim.puck_carrier = -1
	e.timer_c = 0x10
	sim.last_passer = e.slot
	var goal_y := 0xe8 if (e.flags & Entity.F_ATTACK_UP) else -0xe8
	var aim := sim.pending_dir
	var dx := Sim._s16(Tables.shot_targets[aim * 2] - puck.xi)
	var dy := Sim._s16(goal_y - puck.yi)
	var az := Sim._s16(Tables.shot_targets[aim * 2 + 1])
	var dist := Sim.approx_distance(dx, dy)
	if dist == 0:
		dist = 1
	if not sim.no_stats:
		var acc := e.shot_accuracy
		if acc > 0xe:
			acc += 1
		if acc > 0xd:
			acc += 1
		if dist > 0xc8 or Sim._s16(sim.random(e.shot_accuracy + 0x10)) <= 0xe:
			var spread := ((dist * ((sim.shot_power >> 4) - acc + 0x10)) & 0xffff) >> 6
			if dist < 0xfa:
				spread >>= 1
			if spread > 0xa0:
				spread = 0xa0
			dx = Sim._s16(dx + sim.random(Sim._s16(spread * 2)) - spread)
			if spread > 0x3c:
				spread = 0x3c
			var sy := spread if dy >= 0 else spread >> 1
			dy = Sim._s16(dy + sim.random(Sim._s16(sy * 2)) - sy)
			var sz := spread >> 1
			if dist < 0xa0:
				sz = _div_trunc(spread, 3)
			if dist < 0x50:
				sz = spread >> 2
			az = Sim._s16(az + sim.random(Sim._s16(sz)))
	var k := sim.shot_power * 0x3b
	puck.vx = Sim._s16(_div_trunc(Sim._s32(dx * k), dist))
	puck.vy = Sim._s16(_div_trunc(Sim._s32(dy * k), dist))
	if sim.penalty_shot:
		# on a penalty shot the puck is at least as fast as the shooter, plus 0x1f4
		if (e.vx ^ puck.vx) >= 0 and absi(puck.vx) < absi(e.vx):
			puck.vx = Sim._s16(e.vx + 0x1f4)
		if (e.vy ^ puck.vy) >= 0 and absi(puck.vy) < absi(e.vy):
			puck.vy = Sim._s16(e.vy + 0x1f4)
	# capture the release planar speed for the velocity bonus prototype
	sim.shot_velocity_captured = Sim.isqrt(puck.vx * puck.vx + puck.vy * puck.vy)
	if az != 0:
		# unsigned 32 bit divisions, like the original's
		var lift := (((sim.shot_power * 0x44 * az) & 0xffffffff) / dist) & 0xffffffff
		lift = (lift + ((dist * 0xb33) & 0xffffffff) / (sim.shot_power & 0xffffffff)) & 0xffff
		if lift > 0x1800:
			lift = 0x1800
		puck.vz = Sim._s16(lift)
	# Off keeps direct shots below the glass behind the goal (zi > 0x12 at
	# corner boards = out of play). Cap vz so the puck's absolute peak height
	# stays at or below ~16 zi, safely under the zi > 18 glass-related
	# out-of-play threshold. Uses the exact discrete integration rules
	# (z += 16*vz, vz -= 96 per step) so the cap matches the real simulation,
	# not a continuous approximation. Rebounds, deflections, passes and other
	# non-shot puck movement are unaffected: this only runs at shot launch in
	# do_shot(), and shot_in_flight ends on any save/deflection.
	if MatchSettings.over_glass_shots == 1:
		var max_vz := _max_safe_shot_vz(puck.z, 16)
		if max_vz >= 0:
			puck.vz = mini(puck.vz, max_vz)
	sim.play_sfx(sfx)
	if sim.penalty_shot:
		e.set_state(Entity.State.NEAREST)

## _max_safe_shot_vz: maximum initial vertical velocity that keeps the puck's
## absolute peak height at or below target_peak_zi, given the current puck.z.
## Uses the exact discrete integration rules (z += 16*vz, vz -= 96 per step)
## so the cap matches the real simulation, not a continuous approximation.
## Returns 0 if even vz=0 would exceed the target (initial z already at or
## above the target height).
static func _max_safe_shot_vz(z0: int, target_peak_zi: int) -> int:
	var target_z := target_peak_zi << 16
	if z0 >= target_z:
		return 0
	var lo := 0
	var hi := 0x7fff
	while lo < hi:
		var mid := (lo + hi + 1) >> 1
		if _peak_shot_z(mid, z0) <= target_z:
			lo = mid
		else:
			hi = mid - 1
	return lo

## _peak_shot_z: simulate the puck's vertical trajectory for vz0 initial
## velocity starting at z0, returning the peak z value reached. Mirrors
## Sim.integrate() exactly: vz decreases by 96 first, then z advances by
## 16*vz. Stops when the puck hits the ground (z would go below 0).
static func _peak_shot_z(vz0: int, z0: int) -> int:
	var z := z0
	var vz := vz0
	var peak := z0
	var step := 0
	while step < 128:
		vz = Sim._s16(vz - 96)      # GRAVITY = 6 * 16
		var nz := z + 16 * vz       # STEP_DT = 16
		if nz < 0:
			break
		z = nz
		if z > peak:
			peak = z
		step += 1
	return peak

## shot_setup (0x57a98): a computer shooter aims at the side of the net (0x12 either side of the
## middle) the goalie leaves open (his position and a part of his velocity), or the middle
static func shot_setup(sim: Sim, e: Entity) -> void:
	if e.flags & Entity.F_USER:
		return
	var puck := sim.puck
	var goalie: Entity = null
	var first := 6 if e.slot < 6 else 0
	for i in 6:
		var p := sim.entities[first + i]
		if p.line_slot == 0:
			goalie = p
			break
	if goalie == null:
		sim.pending_dir = 8
		return
	var gx := Sim._s16(goalie.xi + (Sim._s16(goalie.vx) >> 9) - puck.xi)
	var gy := Sim._s16(goalie.yi + (Sim._s16(goalie.vy) >> 9) - puck.yi)
	var d := Sim.approx_distance(gx, gy)
	if d == 0:
		d = 1
	var goal_y := 0xe8 if (e.flags & Entity.F_ATTACK_UP) else -0xe8
	var num := gx * (goal_y - puck.yi)
	var side := Sim._s16(_div_trunc(num - (0x12 - puck.xi) * gy, d) + _div_trunc(num - (-0x12 - puck.xi) * gy, d))
	if absi(side) > 0x2c:
		sim.pending_dir = 0
		return
	if e.flags & Entity.F_ATTACK_UP:
		side = -side
	sim.pending_dir = 2 if side >= 0 else 6

static func shot_is_backhand(e: Entity, dir: int) -> bool:
	var rel := (e.facing - dir) & 7
	var mask := 0xf0 if (e.flags4 & Entity.F4_MIRROR) else 0x1e
	return ((1 << rel) & mask) != 0

# --------------------------------------------------------------------------------------------
# checking (body_check, hook_button, start_hook, start_poke_check, try_block_shot,
# opponent_in_reach, resolve_body_check, knock_down)
# --------------------------------------------------------------------------------------------

## body_check (0x532bd): a burst in the facing direction, energy / 128 (with line changes on a
## check costs 0xcc of the player's energy, in the team record); the scratch word e03bc keeps the burst
static func body_check(sim: Sim, e: Entity) -> void:
	var team := sim.team_of(e)
	var r := Entity.to_s8(e.roster_idx)
	sim.scratch_a = Entity.to_s16(Lines.energy_word(team, r))
	if sim.opt_line_changes:
		sim.scratch_a = Entity.to_s16(sim.scratch_a - 0xcc)
		var en := 0 if sim.scratch_a < 0 else sim.scratch_a
		if r >= 0 and r < 28:
			team.energy[r] = en
			e.energy = en
		if sim.scratch_a < 0:
			sim.scratch_a = 0
	sim.scratch_a >>= 7
	var v: Array = Tables.dir8_vectors[e.facing & 7]
	e.vx = Entity.to_s16(e.vx + int(v[0]) * sim.scratch_a)
	e.vy = Entity.to_s16(e.vy + int(v[1]) * sim.scratch_a)
	e.flags |= Entity.F_BUSY
	Anim.set_animation(e, Anim.BODY_CHECK)

## lunge_for_puck (0x532a2): the dive at the puck (A with nobody nearer to switch to)
static func lunge_for_puck(_sim: Sim, e: Entity) -> void:
	e.flags |= Entity.F_BUSY
	Anim.set_animation(e, 0x589)

## hook_button (0x503cd): C without the puck. Standing still (no contact lately): an opponent in
## reach is hooked (0x873), a shot on his net is poked at (try_block_shot); otherwise the player who
## touched him last (hit_by) is hooked. The original does not pass try_block_shot's answer to
## start_poke_check: the kind it reads is what control_player left in edx (the player's flags in the
## second byte, the user in the first), so a user always pokes forward, never drops to block.
static func hook_button(sim: Sim, e: Entity, player: int = 0) -> void:
	e.flags |= Entity.F_BUSY
	if e.speed == 0:
		if opponent_in_reach(sim, e):
			Anim.set_animation(e, Anim.HOOK_B)
			return
		if try_block_shot(sim, e) != 0:
			start_poke_check(sim, e, (e.flags << 8) | (player & 0xff))
			return
	start_hook(sim, e, sim.entities[e.hit_by] if e.hit_by >= 0 and e.hit_by < 17 else null)

## opponent_in_reach (0x5033d): an opponent less than 0x1e away in front of the player (within
## two directions of his facing). The original measures only the x difference, for the direction
## too (direction8(dx, dx)).
static func opponent_in_reach(sim: Sim, e: Entity) -> bool:
	var first := 6 if e.slot < 6 else 0
	for i in 6:
		var p := sim.entities[first + i]
		var dx := p.xi - e.xi
		var d := Tables.direction8(Entity.to_s16(dx), Entity.to_s16(dx))
		if ((d - e.facing + 2) & 7) <= 4 and absi(dx) < 0x1e:
			return true
	return false

## try_block_shot (0x4ffee): a shot on his own net he can block or poke at: 0 none, 10 drop to
## block (facing the puck, the puck coming straight), else 1..9 (the direction class of the poke,
## the direction from the net kept in timer_e)
static func try_block_shot(sim: Sim, e: Entity) -> int:
	var puck := sim.puck
	var c := Entity.to_s8(sim.puck_carrier)
	if c >= 0 and (e.slot < 6) == (c < 6):
		return 0
	var ay := absi(Entity.to_s16(puck.yi))
	if ay > 0xe8 or ay < 0x4e or e.puck_dist > 0x50:
		return 0
	var up := (e.flags & Entity.F_ATTACK_UP) != 0
	if int(sim.goal_prediction[1 if up else 0][1]) < 0xa:
		return 0
	var shooter_slot := c
	if c < 0:
		if up and puck.vy > 0:
			return 0
		if not up and puck.vy < 0:
			return 0
		if sim.last_shooter < 0 or (e.slot < 6) == (sim.last_shooter < 6):
			return 0
		shooter_slot = sim.last_shooter
	var sa := sim.entities[shooter_slot].anim
	if not (sa == 0x3f9 or sa == 0x491 or sa == 0xdd3 or sa == 0xe2b or sa == 0x1265 or sa == 0x12dd or sa == 0x1355 or sa == 0x138d):
		return 0
	var net := sim.entities[Entity.Slot.NET_BOTTOM if up else Entity.Slot.NET_TOP]
	var pdx := Entity.to_s16(puck.xi) - net.xi
	var pdy := Entity.to_s16(puck.yi) - net.yi
	var pd := Sim.approx_distance(pdx, pdy)
	var pdir := Tables.direction8(Entity.to_s16(pdx), Entity.to_s16(pdy))
	var ey := e.yi
	if up:
		if not (ey < -0x4e and ey > -0xe8 and ey < Entity.to_s16(puck.yi)):
			return 0
	elif not (ey > 0x4e and ey < 0xe8 and ey > Entity.to_s16(puck.yi)):
		return 0
	var edx := e.xi - net.xi
	var edy := ey - net.yi
	var ed := Sim.approx_distance(edx, edy)
	var edir := Tables.direction8(Entity.to_s16(edx), Entity.to_s16(edy))
	if (e.flags & Entity.F_USER) == 0:
		if edir == 2 or edir == 6:
			return 0
		if absi(e.yi) < 0x80 or absi(e.xi) > 0x64:
			return 0
	var rel_face := (e.puck_dir - e.facing + 2) & 7
	var rel_dir := (pdir - edir + 2) & 7
	if ((e.puck_dir - pdir + 1) & 7) > 2:
		return 0
	if not ((e.flags & Entity.F_USER) and rel_face <= 4 and rel_dir <= 4):
		if e.flags & Entity.F_USER:
			return 0
		if rel_face < 1 or rel_dir < 1 or rel_face > 3 or rel_dir > 3:
			return 0
	if ed >= pd or ed + e.puck_dist >= pd * 2:
		return 0
	if rel_face == 2 and rel_dir == 2:
		return 10
	e.timer_e = pdir
	return rel_dir + 1

## start_poke_check (0x53387): `kind` 10 or 3 drops to block the shot (0x14ad low, 0x1475 high),
## else a poke in the direction kept in timer_e: the velocity nudged by the poke vector (backwards
## for kinds below 3), the forehand or backhand animation by his hand
static func start_poke_check(sim: Sim, e: Entity, kind: int) -> void:
	e.flags |= Entity.F_BUSY
	AIGoalie._set_heading_word(e, Entity.to_s8(e.puck_dir) & 0xffff)
	if kind == 10 or kind == 3:
		Anim.set_animation(e, 0x14ad if (Entity.to_s16(sim.puck.zi) < 3 and sim.puck.vz < 0x7d0) else 0x1475)
		return
	AIGoalie._set_heading_word(e, e.timer_e & 0xffff)
	var k := Entity.to_s16(e.timer_e * 2) + 0x200
	var raw := Tables.poke_vectors_raw
	var py: int = raw[k + 1] if k >= 0 and k + 1 < raw.size() else 0
	var px: int = raw[k] if k >= 0 and k < raw.size() else 0
	if kind < 3:
		py = Entity.to_s16(-py)
		px = Entity.to_s16(-px)
	if (py ^ e.vy) < 0 or absi(e.vy) <= absi(py):
		e.vy >>= 3
	else:
		e.vy >>= 1
	e.vy = Entity.to_s16(e.vy + py)
	var anim := 0x13c5 if (e.left_handed == 0) != (kind < 3) else 0x141d
	if (px ^ e.vx) < 0 or absi(e.vx) <= absi(px):
		e.vx >>= 3
	else:
		e.vx >>= 1
	e.vx = Entity.to_s16(e.vx + px)
	Anim.set_animation(e, anim)

## start_hook (0x4ffae): moving (a contact lately) the stick hook at the player behind him (0x639),
## else the hold (0x873); the target outside the records reads as y 0
static func start_hook(_sim: Sim, e: Entity, target: Entity) -> void:
	e.flags |= Entity.F_BUSY
	if e.speed != 0:
		var dy := Entity.to_s16(e.yi - (target.yi if target != null else 0))
		if e.flags & Entity.F_ATTACK_UP:
			dy = Entity.to_s16(-dy)
		if dy >= 0:
			Anim.set_animation(e, Anim.HOOK_A)
			return
	Anim.set_animation(e, Anim.HOOK_B)

## resolve_body_check (0x5382c): contact between two opponents (or a player and the referee),
## looked at both ways round: `b` hooks `a` with his stick (0x639 / 0x873, resolve_hook_hold),
## `b` dives at `a` (0x589, resolve_dive_hit) or `a` body checks `b` (0x621)
static func resolve_body_check(sim: Sim, e: Entity, o: Entity, strength: int) -> void:
	var a := e
	var b := o
	for k in 2:
		if b.anim == Anim.HOOK_A or b.anim == Anim.HOOK_B:
			resolve_hook(sim, a, b)
		elif b.anim == 0x589:
			resolve_dive(sim, a, b)
		elif a.anim == Anim.BODY_CHECK:
			check_hit(sim, a, b, strength)
		var t := a
		a = b
		b = t

## the body check part of resolve_body_check: the checker's follow through, then whether the
## victim goes down (weight, speed and the checker's aggression) and the penalty, if any
static func check_hit(sim: Sim, a: Entity, b: Entity, strength: int) -> void:
	if sim.play_stopped:
		a.speed = 0x100
		b.speed = 0x100
	var dir := Tables.direction8(b.xi - a.xi, b.yi - a.yi)
	var rel := (dir - a.facing) & 7
	if a.flags4 & Entity.F4_MIRROR:
		rel = (8 - rel) & 7
	a.flags |= Entity.F_BUSY
	# near the boards or in front of his own net the checker is more likely to lay a big hit
	var odds_range := 0x1e
	if absi(b.xi) > 0x90:
		odds_range = 0x14
	elif (a.yi > 0) != ((a.flags & Entity.F_ATTACK_UP) != 0) and absi(b.yi) - 0xe8 < 0x3c and absi(b.xi) < 0x50:
		odds_range = 0x14
	var anim: int = Tables.check_anims[rel]
	if b.slot != Entity.Slot.REFEREE and sim.random(odds_range) < a.check_skill and ((rel + 1) & 7) <= 2 \
			and absi(a.xi - b.xi) < 0x14 and absi(a.yi - b.yi) < 0x14:
		if absi(b.vx) < 500 and absi(b.vy) < 500:
			anim = 0xed7
		elif ((Tables.direction8(b.vx, b.vy) - a.facing + 2) & 3) != 0:
			anim = 0xed7
	Anim.set_animation(a, anim)
	if b.line_slot == 0 or strength < 0x14:
		return
	var base := 0xa0 if (a.flags & Entity.F_USER) else 100
	if ((b.flags & Entity.F_USER) != 0) != (base == 0xa0):
		base = 0x78
	var odds := Entity.to_s16(((base - a.weight + b.weight) >> 1) - b.speed)
	var down := odds <= 0
	if not down and not sim.no_stats and Rules.breakaway_foul(sim, b) and sim.penalty_shot_slot < 0:
		down = true
	if not down and sim.random(odds) <= a.aggression:
		down = true
	if not down:
		# he stays on his feet; the check may still be called (charging or slashing)
		if b.slot == Entity.Slot.REFEREE or penalty_odds(sim, a) > 4 or sim.no_stats:
			return
		Rules.maybe_queue_infraction(sim, a, Rules.INF_SLASHING if sim.random(2) != 0 else Rules.INF_CHARGING)
		return
	if b.slot == Entity.Slot.REFEREE:
		# a user who flattens the referee three times is thrown out (abuse of official)
		if (a.flags & Entity.F_USER) == 0:
			return
		sim.ref_hits += 1
		if sim.ref_hits >= 3:
			sim.ref_hits = 0
			Rules.maybe_queue_infraction(sim, a, Rules.INF_ABUSE_OF_OFFICIAL)
		knock_down(sim, a, b)
		return
	if not sim.no_stats:
		if Rules.breakaway_foul(sim, b):
			if sim.penalty_shot_slot < 0:
				Rules.award_penalty_shot(sim, b, a)
		else:
			var type := -1
			if b.speed > 0x23 and ((dir - a.facing + 1) & 7) <= 2 and ((b.facing - a.facing + 1) & 7) <= 2 \
					and facing_boards(b) and penalty_odds(sim, a) < 0x14:
				type = Rules.INF_CHECK_FROM_BEHIND
			elif penalty_odds(sim, a) <= 3:
				if a.anim == 0xed7:
					type = Rules.INF_HIGH_STICK if sim.random(10) > 8 else Rules.INF_CROSS_CHECK
				elif b.speed > 0x23 and sim.random(4) == 0:
					type = Rules.INF_ELBOWING_MAJOR
				else:
					type = Rules.INF_ELBOWING if sim.random(10) > 6 else Rules.INF_ROUGHING_HIT
			if type >= 0:
				Rules.maybe_queue_infraction(sim, a, type)
	knock_down(sim, a, b)

## facing_boards (0x5378d): the player faces the boards or the end boards close by (a check from behind
## would put him into them)
static func facing_boards(e: Entity) -> bool:
	var y := e.yi
	var f := e.facing
	if e.xi < -0x78:
		if f == 6 or (y > 0xe8 and f == 7):
			return true
		return y < -0xe8 and f == 5
	if e.xi < 0x79:
		if y > 0xf2 and f == 0:
			return true
		return y < -0xf2 and f == 4
	if f == 2 or (y > 0xe8 and f == 1):
		return true
	return y < -0xe8 and f == 3

## penalty_odds (0x5369f): a random number; the smaller, the likelier the referee calls the foul.
## Good checkers, fouls away from the puck, the third period, a team already short handed and a
## delayed call against the other team all make a call less likely.
static func penalty_odds(sim: Sim, e: Entity) -> int:
	var odds := (0x14 - e.check_skill) * (0x20 if (e.flags & Entity.F_USER) else 0x10)
	if absi(e.xi - sim.puck.xi) < 0x29 and absi(e.yi - sim.puck.yi) < 0x29:
		odds = (Entity.to_s16(odds) >> 1) & 0xffff
	if sim.period > 2:
		odds <<= 3
	if (sim.settings2 & 2) == 0:
		odds *= 2
	var short := sim.opponents_of(e).skaters_on_ice - sim.team_of(e).skaters_on_ice
	if short > 0:
		odds <<= 2
	if short > 1:
		odds <<= 2
	var o16 := Entity.to_s16(odds)
	if sim.delayed_call and sim.puck_carrier >= 0 and (sim.puck_carrier < 6) != (e.slot < 6):
		o16 = Entity.to_s16(odds << 2)
	return sim.random(Entity.to_s16((o16 >> 1) + o16))

## resolve_hook_hold (0x56b79): `b` hooks or holds `a` with his stick (0x639 / 0x873). Both are tied
## up at their common speed; holding (0x651) or hooking (0x88b) may be called, on a breakaway it
## is a penalty shot and the puck is lost.
static func resolve_hook(sim: Sim, a: Entity, b: Entity) -> void:
	if (a.flags & Entity.F_BUSY) or a.slot == Entity.Slot.REFEREE or a.line_slot == 0 or (a.flags2 & Entity.F2_KNOCKED):
		return
	var dir := Tables.direction8(a.xi - b.xi, a.yi - b.yi)
	if ((dir - b.facing + 1) & 7) >= 3:
		return
	if sim.puck_carrier == a.slot:
		sim.action_shot = false
	var vx := (b.vx + a.vx) >> 1
	a.vx = vx
	b.vx = vx
	var vy := (b.vy + a.vy) >> 1
	a.vy = vy
	b.vy = vy
	a.flags |= Entity.F_BUSY
	Anim.set_animation(a, 0x669)
	b.flags |= Entity.F_BUSY
	Anim.set_animation(b, 0x651 if b.anim == Anim.HOOK_A else 0x88b)
	if not Rules.breakaway_foul(sim, a):
		if penalty_odds(sim, b) < 7:
			Rules.maybe_queue_infraction(sim, b, Rules.INF_HOLDING if b.anim == 0x651 else Rules.INF_HOOKING)
	elif Rules.award_penalty_shot(sim, a, b):
		sim.puck_carrier = -1
		b.timer_c = 0x20
	sim.puck_in_net = true

## resolve_dive_hit (0x56a54): `b` dives at `a` (0x589) and trips him: tripping, or a penalty
## shot on a breakaway. Without the penalty option a user's dive often misses.
static func resolve_dive(sim: Sim, a: Entity, b: Entity) -> void:
	if (a.flags & Entity.F_BUSY) or a.slot == Entity.Slot.REFEREE or a.line_slot == 0 or (a.flags2 & Entity.F2_KNOCKED):
		return
	if not sim.opt_penalties and (b.flags & Entity.F_USER) and sim.random((b.aggression + 0x10) - a.speed_skill) < 0xc:
		return
	var dir := Tables.direction8(a.xi - b.xi, a.yi - b.yi)
	if ((dir - b.facing + 1) & 7) > 2:
		return
	knock_down(sim, b, a)
	if not Rules.breakaway_foul(sim, a):
		if penalty_odds(sim, b) <= 4:
			Rules.maybe_queue_infraction(sim, b, Rules.INF_TRIPPING)
	else:
		Rules.award_penalty_shot(sim, a, b)
	sim.puck_in_net = true

## goalie_collision (0x53e6a): a skater who crashes into a goalie (with
## the puck or at speed) falls; a hard hit on a goalie outside his crease may be called as
## interference
static func goalie_collision(sim: Sim, e: Entity, o: Entity) -> void:
	var p := e
	var g := o
	for k in 2:
		if g.line_slot == 0 and not sim.play_stopped and (sim.puck_carrier == p.slot or p.speed > 0x19) and p.speed > 2:
			knock_down(sim, g, p)
			if sim.last_impact > 7 and (sim.puck_carrier != p.slot or sim.last_impact > 9):
				if absi(g.yi) > 0x9f and p.slot != Entity.Slot.REFEREE and p.slot < 12 and p.roster_idx >= 0 \
						and sim.team_of(p).entity_of[p.roster_idx] > -3 and g.speed > 0x1e and (p.flags2 & Entity.F2_PENALIZED) == 0:
					# (and the goalie's y with bit 2 clear, as the original tests it)
					if sim.random(0x14 - p.check_skill) < 3 and not sim.no_stats and (g.yi & 4) == 0:
						Rules.maybe_queue_infraction(sim, p, Rules.INF_INTERFERENCE)
		var t := p
		p = g
		g = t

## knock_down (0x562db): `victim` falls (or only stumbles: 0x8d3). Against the boards he is put
## into a board animation (knockdown_position) and boarding may be called; a fall can injure him
## (injure_player). The hitter can be a player, the referee or the puck.
static func knock_down(sim: Sim, hitter: Entity, victim: Entity) -> void:
	if sim.stubbed("knock_down", [hitter.slot, victim.slot]):
		return
	if (victim.slot >= 12 and victim.slot != Entity.Slot.REFEREE) or (victim.flags2 & Entity.F2_KNOCKED):
		return
	var va := victim.anim
	if va == 0xa0b or va == 0x8d3 or va == 0x681 or va == 0x6d9 or va == 0x993 or va == 0x13c5 or va == 0x141d:
		return
	if victim.slot == Entity.Slot.REFEREE:
		if va == 0xb13:
			return
		victim.flags |= Entity.F_BUSY
		Anim.set_animation(victim, 0xb13)
		sim.add_crowd(500, 1000)
		sim.excitement += 0xf
		crowd_reaction_sfx(sim, 1)
		sim.play_sfx(0x7d)
		return
	# the puck and the nets have line slot 0 (like a goalie), the referee -1
	var hitter_slot := hitter.line_slot
	var anim: int
	# one injury roll per impact; the animation decides whether the fall
	# qualifies (a genuine knock-down, never the 0x8d3 stumble)
	var injury_ok := false
	var injury_value := 0
	var injury_puck := false
	# the shipped level (3 and below) keeps the original immediate rules and
	# random stream byte-for-byte; the Extreme/debug levels use the broader,
	# deferred fall paths (Phase 1). Level 4+ is an explicit gameplay choice.
	var extend := (sim.injury_mode >= LeagueSetup.INJURY_VARIED_LOW \
		or sim.debug_force_injury) and sim.injury_mode != 0
	if victim.goalie_skill >= 0xc and sim.random(0x10) + 0x10 > victim.speed:
		victim.timer_d = 0x3c
		anim = 0x8d3
	else:
		if hitter_slot != 0 and not sim.no_stats and not sim.play_stopped:
			sim.team_record(hitter).hits += 1
		victim.timer_c = 0x78
		var dir := Tables.direction8(hitter.xi - victim.xi, hitter.yi - victim.yi)
		anim = victim.anim
		if hitter_slot != 0 and (hitter.slot < 6) != (victim.slot < 6):
			anim = board_knockdown(sim, victim, dir)
		if anim == victim.anim:
			var rel := (dir - victim.facing + 1) & 7
			if rel < 3:
				anim = 0x6d9               # falls backwards
			elif hitter.slot == Entity.Slot.PUCK and (rel == 3 or rel == 7):
				anim = 0x6d9               # hit by the puck
				if extend:
					if hitter.frame < 0x450 and not sim.no_stats and sim.opt_injuries:
						injury_ok = true
						injury_puck = true
						# 0x14 is the inclusive bound of the shipped `< 0x15`
						injury_value = 0x14
				elif hitter.frame < 0x450 and sim.penalty_shot_slot < 0 and not sim.play_stopped \
						and not sim.no_stats and sim.opt_injuries and (victim.facing & 3) == 0 \
						and (victim.flags2 & Entity.F2_PENALIZED) == 0:
					var n := 200 if (victim.flags & Entity.F_USER) else 0xa0
					if sim.random(n) <= Injury.proneness_threshold(sim.injury_proneness, 0x14, n) \
							and Rules.injury_check(sim, victim):
						sim.add_crowd(500, 1000)
						sim.excitement += 0xf
						victim.flags |= Entity.F_BUSY
						Anim.set_injury_animation(victim)
						injure_player(sim, victim)
						Rules.queue_infraction(sim, hitter, Rules.INF_INJURY)
						return
			elif (victim.facing & 3) == 0 and hitter.aggression > 9 and hitter.slot < 12:
				anim = 0x993               # a big hit: the hitter's bench cheers
				Crowd.bench_cheer(sim, hitter.team)
			else:
				anim = 0x681               # spins down sideways
		else:
			sim.crowd_noise += 100
			if sim.puck_carrier != victim.slot and penalty_odds(sim, hitter) < 4 and anim > 0xf0e and anim < 0xfe2:
				Rules.maybe_queue_infraction(sim, hitter, Rules.INF_BOARDING if victim.speed < 0x24 else Rules.INF_BOARDING_MAJOR)
	victim.flags |= Entity.F_BUSY
	Anim.set_animation(victim, anim)
	if victim.state() == Entity.State.SHOOT:
		AI.default_skate(sim, victim)
	sim.add_crowd(500, 1000)
	sim.excitement += 0xf
	if not extend:
		# the shipped path: only a puck carrier falling backwards qualifies, the
		# lying animation replaces the fall at once, and the stream is untouched
		if sim.puck_carrier < 0 or sim.puck_carrier != victim.slot:
			crowd_reaction_sfx(sim, 1 if (anim < 0xf0f or anim > 0x1055) else 2)
			return
		sim.puck_carrier = -1
		if sim.penalty_shot_slot < 0 and not sim.no_stats and sim.opt_injuries and victim.anim == 0x6d9 \
				and (victim.facing & 3) == 0 and (victim.flags2 & Entity.F2_PENALIZED) == 0:
			var n := 200 if (victim.flags & Entity.F_USER) else 0xa0
			if sim.random(n) <= Injury.proneness_threshold(sim.injury_proneness, victim.speed, n) \
					and not sim.play_stopped and Rules.injury_check(sim, victim):
				victim.flags |= Entity.F_BUSY
				Anim.set_injury_animation(victim)
				injure_player(sim, victim)
				if hitter_slot == 0 or not sim.opt_penalties \
						or sim.box_count[1 if (hitter.flags & Entity.F_PLAYER2) else 0] >= 8 \
						or not Rules.injury_check(sim, hitter):
					Rules.queue_infraction(sim, hitter, Rules.INF_INJURY)
				else:
					var d := Tables.direction8(victim.xi - hitter.xi, victim.yi - hitter.yi)
					var hf := hitter.facing
					var behind := ((d - hf + 1) & 7) < 3 and ((victim.facing - hf + 1) & 7) < 3
					Rules.queue_infraction(sim, hitter, Rules.INF_CHECK_FROM_BEHIND if behind else Rules.INF_ROUGHING)
					for i in 0x20:
						if Rules.inf_type(sim, i) == 0:
							Rules.start_stoppage(sim, i - 1)
		sim.play_sfx(0x7d if (victim.flags & Entity.F_PLAYER2) else 0xa0)
		return
	var carrier := sim.puck_carrier == victim.slot
	if carrier:
		sim.puck_carrier = -1
	else:
		crowd_reaction_sfx(sim, 1 if (anim < 0xf0f or anim > 0x1055) else 2)
	# a genuine knock-down can injure a skater whether or not he had the puck:
	# backwards, sideways, the big hit and the board slides all qualify; the
	# fall keeps playing and the lying animation replaces the get-up later.
	var knockdown := anim == 0x6d9 or anim == 0x681 or anim == 0x993 \
		or (anim >= 0xf0f and anim <= 0x1055)
	if (injury_ok or knockdown) and victim.line_slot > 0 and not sim.no_stats \
			and sim.opt_injuries and not sim.play_stopped and sim.penalty_shot_slot < 0 \
			and (victim.flags2 & Entity.F2_PENALIZED) == 0 and Rules.injury_check(sim, victim):
		var n := 200 if (victim.flags & Entity.F_USER) else 0xa0
		var value := injury_value if injury_puck else victim.speed
		var pct := Injury.varied_percent(sim.injury_mode, value)
		var roll_max := 100
		if sim.injury_mode == LeagueSetup.INJURY_VARIED_VERY_LOW:
			pct = LeagueSetup.injury_very_low_per_mille(value)
			roll_max = 1000
		var roll := sim.debug_injury_roll if sim.debug_injury_roll >= 0 else sim.random(roll_max)
		if sim.debug_force_injury or (pct > 0 and roll < pct):
			victim.pending_injury = true
			victim.pending_injury_anim = anim
			victim.pending_injury_late = true if sim.debug_injury_timing == 1 \
				else false if sim.debug_injury_timing == 0 \
				else Injury.injury_timing_late(sim.random(100))
			victim.pending_injury_wait = 0
			if injury_puck:
				Rules.queue_infraction(sim, hitter, Rules.INF_INJURY)
			else:
				_injury_infraction(sim, hitter, hitter_slot, victim)
	if not carrier:
		return
	sim.play_sfx(0x7d if (victim.flags & Entity.F_PLAYER2) else 0xa0)

## the penalty call for a body check that injures: from behind (a major) or
## roughing, and the play stops at once (start_stoppage from the first free
## queue entry on); a goalie/referee hitter or a full box is a plain injury call
static func _injury_infraction(sim: Sim, hitter: Entity, hitter_slot: int, victim: Entity) -> void:
	if hitter_slot == 0 or not sim.opt_penalties \
			or sim.box_count[1 if (hitter.flags & Entity.F_PLAYER2) else 0] >= 8 \
			or not Rules.injury_check(sim, hitter):
		Rules.queue_infraction(sim, hitter, Rules.INF_INJURY)
		return
	var d := Tables.direction8(victim.xi - hitter.xi, victim.yi - hitter.yi)
	var hf := hitter.facing
	var behind := ((d - hf + 1) & 7) < 3 and ((victim.facing - hf + 1) & 7) < 3
	Rules.queue_infraction(sim, hitter,
		Rules.INF_CHECK_FROM_BEHIND if behind else Rules.INF_ROUGHING)
	for i in 0x20:
		if Rules.inf_type(sim, i) == 0:
			Rules.start_stoppage(sim, i - 1)

## finish a deferred injury: the fall/slide is over, so replace the get-up with
## the lying animation (north/south lying art, normalised from the orientation)
## and run the established announcement/record/lineup path once.
static func resolve_pending_injury(sim: Sim, e: Entity) -> void:
	if not e.pending_injury:
		return
	e.pending_injury = false
	e.pending_injury_anim = 0
	e.facing = 0 if (e.facing & 3) < 2 else 4
	e.flags |= Entity.F_BUSY
	Anim.set_injury_animation(e)
	injure_player(sim, e)

## the board part of knock_down (0x56441..0x566ad): a player hit against the side or end boards is
## pinned to them (the 0xf0f..0x1055 board animations); returns the victim's current animation
## when he falls on open ice
static func board_knockdown(sim: Sim, v: Entity, dir: int) -> int:
	var x := v.xi
	var y := v.yi
	var f := v.facing
	var mirror := (v.flags4 & Entity.F4_MIRROR) != 0
	if absi(x) > 0x5f and absi(y) > 0xc9:
		var a := knockdown_position(sim, v, dir)
		if a != v.anim:
			return a
	if x >= 0x80:
		# right boards
		if y < 0xd1 and y > -0xd7:
			if dir > 4:
				v.vx = 0
				if mirror:
					_set_x(v, -Tables.knockdown_left_x[(8 - f) & 7])
					return 0xfe1
				_set_x(v, Tables.knockdown_right_x[f])
				return 0xf9b
			return v.anim
		return knockdown_position(sim, v, dir)
	if x < -0x7f:
		# left boards
		if y > 0xd0 or y < -0xd6:
			return knockdown_position(sim, v, dir)
		if dir == 0 or dir > 3:
			return v.anim
		v.vx = 0
		if (y < -0x54 or y > -0xb) and (y < 0x27 or y > 0x74):
			if mirror:
				_set_x(v, -Tables.knockdown_right_x[(8 - f) & 7])
				return 0xf9b
			_set_x(v, Tables.knockdown_left_x[f])
			return 0xfe1
		# in front of a bench door
		if not mirror:
			_set_x(v, Tables.knockdown_left2_x[f])
			return 0x1055
		_set_x(v, -Tables.knockdown_right2_x[(8 - f) & 7])
		return 0x1027
	if y >= 0xee:
		# top end boards
		if x > 0x68 or x < -0x68:
			return knockdown_position(sim, v, dir)
		if ((dir + 2) & 7) > 4:
			_set_y(v, Tables.knockdown_top_y[f])
			v.vy = 0
			return 0xf0f
		return v.anim
	if y < -0xf1:
		# bottom end boards
		if x > 0x68 or x < -0x68:
			return knockdown_position(sim, v, dir)
		if ((dir + 1) & 7) < 3:
			_set_y(v, Tables.knockdown_bottom_y[f])
			v.vy = 0
			return 0xf55
	return v.anim

static func _set_x(e: Entity, x: int) -> void:
	e.x = (x << 16) | (e.x & 0xffff)

static func _set_y(e: Entity, y: int) -> void:
	e.y = (y << 16) | (e.y & 0xffff)

## knockdown_position (0x5601d): in a corner the player is pinned to the rounded boards: moved onto
## the corner circle (centre +-0x60, +-0xca) and given the side (0xf9b / 0xfe1) or end (0xf0f /
## 0xf55) board animation that faces the hit; returns his current animation otherwise
static func knockdown_position(_sim: Sim, e: Entity, dir: int) -> int:
	var cx := -0x60 if e.xi < 0 else 0x60
	var cy := -0xca if e.yi < 0 else 0xca
	var dx := e.xi - cx
	var dy := e.yi - cy
	var d := Sim.approx_distance(dx, dy)
	var mirror := (e.flags4 & Entity.F4_MIRROR) != 0
	var f := e.facing
	if d <= 0x17:
		return e.anim
	var ux := ((dx * 0x100) / d) >> 2
	var uy := ((dy * 0x100) / d) >> 2
	if absi(uy) < absi(ux):
		if cx < 0:
			if dir != 0 and dir - 1 < 3:
				_set_x(e, cx + ux + 6)
				_set_y(e, uy + cy + (0 if cy < 1 else -10))
				e.vx = 0
				e.vy = 0
				if not mirror:
					_set_x(e, e.xi + Tables.knockdown_left_x[f] + 0x9a)
					return 0xfe1
				_set_x(e, e.xi - (Tables.knockdown_right_x[(8 - f) & 7] - 0x9a))
				return 0xf9b
		elif dir > 4:
			_set_x(e, cx + ux - 6)
			_set_y(e, uy + cy + (0 if cy < 1 else -10))
			e.vx = 0
			e.vy = 0
			if not mirror:
				_set_x(e, e.xi + Tables.knockdown_right_x[f] - 0x9a)
				return 0xf9b
			_set_x(e, e.xi - (Tables.knockdown_left_x[(8 - f) & 7] + 0x9a))
			return 0xfe1
	elif cy < 0:
		if ((dir + 1) & 7) < 3:
			_set_x(e, cx + ux)
			_set_y(e, uy + cy)
			e.vx = 0
			e.vy = 0
			_set_y(e, e.yi + Tables.knockdown_bottom_y[f] + 0x108)
			return 0xf55
	elif ((dir + 2) & 7) > 4:
		_set_x(e, cx + ux)
		if cx < 0 and not mirror:
			_set_x(e, e.xi + 6)
		if cx > 0 and mirror:
			_set_x(e, e.xi - 6)
		_set_y(e, uy + cy - 8)
		e.vx = 0
		e.vy = 0
		_set_y(e, e.yi + Tables.knockdown_top_y[f] - 0x108)
		return 0xf0f
	return e.anim

## injure_player (0x55e72): the player is hurt: out for the period (-3) or, after a heavy hit and
## with bad luck (rating 15 of the player), for the game (-4). The camera looks at him.
##
## The injury EVENT itself is rolled in knock_down (random(n) <=
## Injury.proneness_threshold(level, value, n)); the league's Injury Proneness
## level changes only that frequency. This function's severity roll is separate
## and uses the player's rating byte 15: random(rating + 8) > 6, additionally
## gated by last_impact >= 0x2e. The TEMPORARY Extreme-level override below
## replaces that outcome with a fixed 60% game-ending roll for verification.
static func injure_player(sim: Sim, e: Entity) -> void:
	if sim.stubbed("injure_player", [e.slot]):
		return
	e.flags2 |= Entity.F2_UNSELECTABLE
	sim.add_crowd(300, 1000)
	sim.excitement += 0x1e
	sim.play_sfx(0xa1)
	sim.camera_target_x = e.xi
	sim.camera_target_y = e.yi + (0x32 if e.xi < sim.camera_x else 0)
	sim.action_hold_camera = true
	var team := sim.team_of(e)
	# (the injury proneness, rating byte 15 of player_ratings)
	var proneness := 8
	if team.info != null and e.roster_idx >= 0:
		var p: Database.Player = team.info.player(e.roster_idx)
		if p != null and p.ratings.size() > 15:
			proneness = p.ratings[15]
	var r := sim.random(proneness + 8)
	var for_game := r > 6 and sim.last_impact >= 0x2e
	if sim.debug_force_game_injury:
		for_game = true
	if Injury.DEBUG_GAME_INJURY_EXTREME and sim.injury_proneness >= 5:
		# TEMPORARY DIAGNOSTIC: Extreme (debug) forces at least half of injury
		# events to end the player's game. Revert by setting
		# Injury.DEBUG_GAME_INJURY_EXTREME = false.
		for_game = Injury.debug_game_injury(sim.injury_proneness, sim.random(100))
	# out for the game: status 1 (injured); for the period: status 6
	if e.roster_idx >= 0 and e.roster_idx < 28:
		team.entity_of[e.roster_idx] = -4 if for_game else -3
		team.roster_status[e.roster_idx] = 1 if for_game else 6
	sim.injury_stoppage = true
	sim.injury_report = [team.index, e.roster_idx, for_game]
	InfoPanel.announce_injury(sim, team.index, e.roster_idx, for_game)
	# the line table is rebuilt without him (after a period injury he gets his places back at the
	# next one: Lines.return_hurt_players)
	sim.pick_player_for_position(1 if (e.flags & Entity.F_PLAYER2) != 0 else 0, e.roster_idx)

## crowd_reaction_sfx (0x58084): 0 a hit, 1 a fall, 2 a fall against the boards (glass)
static func crowd_reaction_sfx(sim: Sim, kind: int) -> void:
	if kind == 2:
		sim.play_sfx(0xb1)
	if kind != 0 and sim.last_impact > 0x20 and sim.random(2) == 0:
		sim.play_sfx(0x93)
		return
	sim.crowd_toggle = not sim.crowd_toggle
	sim.play_sfx(0xb0 if sim.crowd_toggle else 0xb2)
