extends "res://tests/TestSuite.gd"
## LineControlTests: split out of the former single-file tests/run_tests.gd.
## The runner (tests/run_tests.gd) calls the entry points in the original order.

## Control lock (Exhibition Position Lock / Player rows, in-game Game Settings):
## Free preserves every switch; positions pin the formation slot; Player pins
## one roster identity on the ice, the bench or the box. Locks default Free,
## so all gates below are no-ops for the existing golden runs.
func lock_tests() -> void:
	_lock_labels()
	_lock_free()
	_lock_position()
	_lock_formation()
	_lock_linechange()
	_lock_missing()
	_lock_player()
	_lock_goalie()
	_lock_goalie_position()

## labels, slot map, defaults: Free both sides, CPU-style transparency
func _lock_labels() -> void:
	if Sim.LOCK_LABELS != ["Free", "C", "LW", "RW", "LD", "RD", "Player", "G"]:
		fail("lock labels %s" % str(Sim.LOCK_LABELS))
		return
	if Sim.LOCK_SLOTS != [4, 3, 5, 1, 2]:
		fail("lock slots %s" % str(Sim.LOCK_SLOTS))
		return
	var sim := Sim.new()
	if sim.opt_pos_lock != [0, 0] or sim.pos_lock(0) != 0 or sim.pos_lock(1) != 0:
		fail("lock default not Free/Free")
		return
	if sim.lock_active(0) or sim.lock_active(1) or sim.lock_resolve(0) != -1:
		fail("lock active while Free")
		return
	# cursor and unrelated stances keep their defaults beside the lock
	if sim.opt_cursor != [1, 1] or sim.cursor_mode(0) != 1:
		fail("lock touched the cursor default")
		return
	print("lock labels: order, slots, Free default ok")

## Free preserves B switching, the carrier takeover and manual goalie takes
func _lock_free() -> void:
	var sim := _lock_live()
	if not _lock_free_moment(sim, 2400):
		fail("lock free setup (no free user moment)")
		return
	# B switches to the skater nearest the puck: park the puck on a mate
	var mates: Array = []
	for i in 6:
		var p: Entity = sim.entities[i]
		if p.slot != sim.user1_slot and p.line_slot > 0:
			mates.append(p.slot)
	if mates.is_empty():
		fail("lock free setup (no mates)")
		return
	var target: int = mates[0]
	var mp: Entity = sim.entities[target]
	sim.puck.set_pos(mp.xi, mp.yi)
	sim.puck.vx = 0
	sim.puck.vy = 0
	sim.puck_carrier = -1
	sim.switch_to_nearest(sim.entities[sim.user1_slot], 0)
	if sim.user1_slot != target:
		fail("free B did not switch to the nearest (slot %d)" % sim.user1_slot)
		return
	# the carrier takeover still follows the puck to a teammate
	var other := -1
	for m in mates:
		if int(m) != target:
			other = int(m)
			break
	if other < 0:
		fail("lock free setup (need two mates)")
		return
	PuckLogic.follow_puck_user_switch(sim, other)
	if sim.user1_slot != other:
		fail("free carrier takeover did not follow (slot %d)" % sim.user1_slot)
		return
	# manual goalie takes still work when enabled
	sim.opt_manual_goalie = [true, true]
	if not sim.manual_goalie_on(0):
		fail("free manual goalie gated while Free")
		return
	print("lock free: B, carrier takeover, manual take ok")

## Position modes: B, long B and the carrier takeover keep the slot
func _lock_position() -> void:
	var sim := _lock_live()
	if not _lock_free_moment(sim, 2400):
		fail("lock position setup (no free user moment)")
		return
	sim.opt_pos_lock = [Sim.LOCK_C, Sim.LOCK_FREE]
	sim.opt_manual_goalie = [true, false]
	if sim.manual_goalie_on(0):
		fail("locked manual goalie still effective")
		return
	if not sim.lock_active(0) or sim.lock_active(1):
		fail("lock_active wrong (home locked, away free)")
		return
	sim.lock_reconcile_team(0)
	var c0 := sim.user1_slot
	if c0 < 0 or sim.entities[c0].line_slot != 4:
		fail("lock C did not take the centre (slot %d)" % c0)
		return
	# B with the puck elsewhere: the slot holds (lunge at most, never a switch)
	var held := true
	for attempt in 3:
		if not _lock_free_moment(sim, 1200):
			break
		sim.lock_reconcile_team(0)
		c0 = sim.user1_slot
		var mp: Entity = sim.entities[c0]
		sim.puck.set_pos(-mp.xi, -mp.yi)
		sim.puck.vx = 0
		sim.puck.vy = 0
		sim.puck_carrier = -1
		for i in 5:
			sim.step(0x18, 8, 0, 0)
		sim.step(8, 8, 0, 0)
		if sim.user1_slot != c0 or sim.entities[sim.user1_slot].line_slot != 4:
			held = false
			break
		if sim.puck_carrier == sim.user1_slot:
			continue   # picked it up mid-press: a pass, not a switch; retry
		held = true
		break
	if not held:
		fail("locked B switched off the centre (slot %d)" % sim.user1_slot)
		return
	# the carrier takeover must not override the lock either
	var mate := -1
	for i in 6:
		if i != sim.user1_slot and sim.entities[i].line_slot > 0:
			mate = i
			break
	PuckLogic.follow_puck_user_switch(sim, mate)
	if sim.user1_slot != c0:
		fail("locked carrier takeover moved control (slot %d)" % sim.user1_slot)
		return
	# long B: hold past the goalie threshold, never take the goalie
	var gs := sim.teams[0].goalie_slot
	var took := false
	for i in 400:
		if sim.play_stopped or sim.puck_carrier == sim.user1_slot \
				or sim.penalty_shot_phase != 0 or sim.penalty_shot:
			sim.step(8, 8, 0, 0)
			continue
		sim.step(0x18, 8, 0, 0)
		if sim.user1_slot == gs or sim.entities[sim.user1_slot].line_slot == 0:
			took = true
			break
	if took:
		fail("locked long B took the goalie")
		return
	if sim.entities[sim.user1_slot].line_slot != 4:
		fail("locked long B left the centre (slot %d)" % sim.user1_slot)
		return
	print("lock C: B, long B and carrier takeover hold the slot")

## real formations: the PP C slot, four- and three-man PK mappings
func _lock_formation() -> void:
	var sim := _lock_live()
	if not _lock_free_moment(sim, 2400):
		fail("lock formation setup (no free user moment)")
		return
	var team := sim.teams[0]
	# power play: five skater slots, the C lock is the line_slot-4 entity
	team.current_line = 4
	team.skaters_on_ice = 6
	Lines.assign_line_positions(sim, team)
	Lines.apply_line_change(sim, team)
	Lines.dress_line(sim, team)
	sim.opt_pos_lock = [Sim.LOCK_C, Sim.LOCK_FREE]
	sim.lock_reconcile_team(0)
	var got := sim.lock_resolve(0)
	if got < 0 or sim.entities[got].line_slot != 4:
		fail("PP C did not resolve the C slot (%d)" % got)
		return
	var slots := {}
	for i in 6:
		slots[sim.entities[i].line_slot] = true
	if not slots.has_all([0, 1, 2, 3, 4, 5]):
		fail("PP dress shape wrong: %s" % str(slots.keys()))
		return
	# four-man kill: LW C LD RD skate, RW has no slot
	team.current_line = 6
	team.skaters_on_ice = 5
	Lines.assign_line_positions(sim, team)
	Lines.apply_line_change(sim, team)
	Lines.dress_line(sim, team)
	sim.opt_pos_lock = [Sim.LOCK_LW, Sim.LOCK_FREE]
	sim.lock_reconcile_team(0)
	if sim.lock_resolve(0) < 0 or sim.entities[sim.lock_resolve(0)].line_slot != 3:
		fail("PK4 LW did not resolve")
		return
	sim.opt_pos_lock = [Sim.LOCK_RW, Sim.LOCK_FREE]
	if sim.lock_resolve(0) != -1:
		fail("PK4 RW resolved without a slot (%d)" % sim.lock_resolve(0))
		return
	sim.opt_pos_lock = [Sim.LOCK_C, Sim.LOCK_FREE]
	if sim.lock_resolve(0) < 0 or sim.entities[sim.lock_resolve(0)].line_slot != 4:
		fail("PK4 C did not resolve")
		return
	# three-man kill: C LD RD only
	team.skaters_on_ice = 4
	Lines.assign_line_positions(sim, team)
	Lines.apply_line_change(sim, team)
	Lines.dress_line(sim, team)
	sim.opt_pos_lock = [Sim.LOCK_LW, Sim.LOCK_FREE]
	if sim.lock_resolve(0) != -1:
		fail("PK3 LW resolved without a slot")
		return
	sim.opt_pos_lock = [Sim.LOCK_C, Sim.LOCK_FREE]
	sim.lock_reconcile_team(0)
	if sim.lock_resolve(0) < 0 or sim.entities[sim.lock_resolve(0)].line_slot != 4:
		fail("PK3 C did not resolve")
		return
	print("lock formations: PP C, PK4 and PK3 mappings ok")

## run one side's vessels through handle/bench until no next_* pending
## (a stopped, deterministic line change without skating out in real time)
func _lock_drive_change(sim: Sim, t: int) -> void:
	sim.play_stopped = true
	sim.faceoff_pending = false
	var first := t * 6
	for i in 300:
		var pending := false
		for k in 6:
			var v: Entity = sim.entities[first + k]
			if v.state() == Entity.State.BENCH:
				v.timer_a = 100
				Lines.bench(sim, v)
				pending = true
			elif Lines.handle_line_change(sim, v):
				pending = true
		if not pending:
			break

## line changes move the star to the incoming slot holder (position); the
## locked identity benches with no substitute and returns intact (player)
func _lock_linechange() -> void:
	var sim := _lock_live()
	if not _lock_free_moment(sim, 2400):
		fail("lock linechange setup (no free user moment)")
		return
	var team := sim.teams[0]
	var line0 := team.current_line
	# position: the star follows the C slot into the new line
	sim.opt_pos_lock = [Sim.LOCK_C, Sim.LOCK_FREE]
	sim.lock_reconcile_team(0)
	team.current_line = (line0 + 1) % 4
	Lines.assign_line_positions(sim, team)
	var want := -1
	for k in 6:
		if sim.req_slot[k] == 4:
			want = sim.req_roster[k]
	if want < 0:
		fail("lock linechange setup (no C requested)")
		return
	Lines.apply_line_change(sim, team)
	_lock_drive_change(sim, 0)
	if sim.user1_slot < 0 or sim.entities[sim.user1_slot].line_slot != 4:
		fail("line change did not land on the C (slot %d)" % sim.user1_slot)
		return
	if Entity.to_s8(sim.entities[sim.user1_slot].roster_idx) != want:
		fail("line change C roster %d, want %d" % [Entity.to_s8(sim.entities[sim.user1_slot].roster_idx), want])
		return
	# player: the identity benches with no substitute, returns intact
	var r1: int = want
	sim.opt_pos_lock = [Sim.LOCK_PLAYER, Sim.LOCK_FREE]
	sim.opt_lock_player = [r1, 0]
	sim.lock_reconcile_team(0)
	team.current_line = (line0 + 2) % 4
	Lines.assign_line_positions(sim, team)
	var keeps := false
	for k in 6:
		if sim.req_roster[k] == r1:
			keeps = true
	Lines.apply_line_change(sim, team)
	_lock_drive_change(sim, 0)
	if keeps:
		if sim.user1_slot < 0 or Entity.to_s8(sim.entities[sim.user1_slot].roster_idx) != r1:
			fail("kept identity lost (slot %d)" % sim.user1_slot)
			return
	elif sim.user1_slot != -1:
		fail("benched identity kept control (slot %d)" % sim.user1_slot)
		return
	team.current_line = (line0 + 1) % 4
	Lines.assign_line_positions(sim, team)
	Lines.apply_line_change(sim, team)
	_lock_drive_change(sim, 0)
	if sim.user1_slot < 0 or Entity.to_s8(sim.entities[sim.user1_slot].roster_idx) != r1:
		fail("returned identity did not regain control (slot %d)" % sim.user1_slot)
		return
	print("lock linechange: star follows the slot, identity benches and returns")

## a missing slot never assigns an arbitrary teammate: control clears
func _lock_missing() -> void:
	var sim := _lock_live()
	if not _lock_free_moment(sim, 2400):
		fail("lock missing setup (no free user moment)")
		return
	# erase the LW slot synthetically (two LDs, no LW): the shape is
	# unnatural but the policy answer must be -1 either way
	for i in 6:
		if sim.entities[i].line_slot == 3:
			sim.entities[i].line_slot = 1
	sim.opt_pos_lock = [Sim.LOCK_LW, Sim.LOCK_FREE]
	if sim.lock_resolve(0) != -1:
		fail("missing LW resolved to %d" % sim.lock_resolve(0))
		return
	sim.switch_to_nearest(sim.entities[sim.user1_slot], 0)
	if sim.user1_slot != -1:
		fail("missing LW kept control (slot %d)" % sim.user1_slot)
		return
	for i in 6:
		if (sim.entities[i].flags & Entity.F_USER) != 0:
			fail("missing LW left a user flag on slot %d" % i)
			return
	print("lock missing: unresolved clears, no arbitrary teammate")

## Player lock: the identity survives slots, benches and carrier takes
func _lock_player() -> void:
	var sim := _lock_live()
	if not _lock_free_moment(sim, 2400):
		fail("lock player setup (no free user moment)")
		return
	# pick a dressed mate's roster as the identity
	var R := -1
	for i in 6:
		var r: int = Entity.to_s8(sim.entities[i].roster_idx)
		if i != sim.user1_slot and sim.entities[i].line_slot > 0 and r >= 0:
			R = r
			break
	if R < 0:
		fail("lock player setup (no mate identity)")
		return
	sim.opt_pos_lock = [Sim.LOCK_PLAYER, Sim.LOCK_FREE]
	sim.opt_lock_player = [R, 0]
	sim.lock_reconcile_team(0)
	if sim.user1_slot < 0 or Entity.to_s8(sim.entities[sim.user1_slot].roster_idx) != R:
		fail("player lock did not take roster %d" % R)
		return
	# the identity beats the slot: re-tag the vessel, control stays
	var vessel := sim.user1_slot
	sim.entities[vessel].line_slot = 1 if sim.entities[vessel].line_slot != 1 else 2
	sim.lock_reconcile_team(0)
	if sim.user1_slot != vessel:
		fail("player lock followed the slot, not roster %d" % R)
		return
	# the carrier takeover must not replace the identity
	var mate := -1
	for i in 6:
		if i != vessel and sim.entities[i].line_slot > 0:
			mate = i
			break
	PuckLogic.follow_puck_user_switch(sim, mate)
	if sim.user1_slot != vessel:
		fail("player lock lost to the carrier (slot %d)" % sim.user1_slot)
		return
	# bench round-trip: off-ice clears the slot, return restores it
	sim.teams[0].entity_of[R] = -2
	sim.lock_reconcile_team(0)
	if sim.user1_slot != -1:
		fail("benched player kept control (slot %d)" % sim.user1_slot)
		return
	sim.teams[0].entity_of[R] = -1
	sim.lock_reconcile_team(0)
	if sim.user1_slot != vessel or Entity.to_s8(sim.entities[sim.user1_slot].roster_idx) != R:
		fail("returned player did not regain control (slot %d)" % sim.user1_slot)
		return
	# faceoffs and period resets preserve the identity
	sim.assign_users()
	if sim.user1_slot != vessel:
		fail("assign_users lost roster %d (slot %d)" % [R, sim.user1_slot])
		return
	print("lock player: identity across slots, bench and faceoff ok")

## manual goalie is forced off under a lock and restored with Free
func _lock_goalie() -> void:
	var sim := _lock_live()
	sim.opt_manual_goalie = [true, true]
	if not sim.manual_goalie_on(0) or not sim.manual_goalie_on(1):
		fail("goalie baseline wrong")
		return
	sim.opt_pos_lock = [Sim.LOCK_LD, Sim.LOCK_FREE]
	if sim.manual_goalie_on(0):
		fail("locked manual goalie still on")
		return
	if not sim.manual_goalie_on(1):
		fail("away goalie leaked the home lock")
		return
	sim.opt_pos_lock = [Sim.LOCK_FREE, Sim.LOCK_FREE]
	if not sim.manual_goalie_on(0):
		fail("free did not restore the Manual choice")
		return
	# behavioral: a long B hold under a lock never takes the goalie
	if not _lock_free_moment(sim, 2400):
		fail("lock goalie setup (no free user moment)")
		return
	sim.opt_pos_lock = [Sim.LOCK_RD, Sim.LOCK_FREE]
	sim.lock_reconcile_team(0)
	var gs := sim.teams[0].goalie_slot
	var took := false
	for i in 400:
		if sim.play_stopped or sim.puck_carrier == sim.user1_slot \
				or sim.penalty_shot_phase != 0 or sim.penalty_shot:
			sim.step(8, 8, 0, 0)
			continue
		sim.step(0x18, 8, 0, 0)
		if sim.user1_slot == gs or sim.entities[sim.user1_slot].line_slot == 0:
			took = true
			break
	if took:
		fail("locked long B took the goalie")
		return
	print("lock goalie: forced auto under lock, Manual restored")

## Goalie (G) Position Lock: the human side pins the on-ice goalie at the
## initial pick, every faceoff/period reset and every B switch, keeps the
## manual save/dive/movement gates on even with the Goalie row on Auto, and
## never touches the CPU side's goalie.
func _lock_goalie_position() -> void:
	var sim := _lock_live()
	sim.opt_manual_goalie = [false, false]
	sim.opt_pos_lock = [Sim.LOCK_GOALIE, Sim.LOCK_FREE]
	if not sim.lock_active(0) or sim.lock_active(1):
		fail("goalie lock activity wrong")
		return
	var gs := sim.teams[0].goalie_slot
	if gs < 0 or gs >= 12:
		fail("goalie lock setup (no home goalie)")
		return
	if sim.lock_resolve(0) != gs:
		fail("goalie lock resolved to %d (goalie %d)" % [sim.lock_resolve(0), gs])
		return
	if not sim.manual_goalie_on(0):
		fail("goalie lock did not enable the manual goalie")
		return
	if sim.manual_goalie_on(1):
		fail("goalie lock leaked manual goalie to the CPU side")
		return
	# initial pick: the user is on the goalie, no skater keeps the user flag
	sim.assign_users()
	if sim.user1_slot != gs or (sim.entities[gs].flags & Entity.F_USER) == 0:
		fail("goalie lock initial pick (%d, goalie %d)" % [sim.user1_slot, gs])
		return
	for i in 6:
		if i != gs and (sim.entities[i].flags & Entity.F_USER) != 0:
			fail("goalie lock left a skater user-flagged (%d)" % i)
			return
	# the manual controls stay live under the lock: C saves, A dives
	var g := sim.entities[gs]
	for i in 120:
		sim.step(8, 8, 0, 0)
		if not sim.play_stopped and (g.flags & Entity.F_BUSY) == 0:
			break
	if sim.play_stopped or (g.flags & Entity.F_BUSY) != 0:
		fail("goalie lock save setup (stopped or busy)")
		return
	sim.step(0x28, 8, 0, 0)
	var saves := Array(Tables.goalie_save_anims).slice(1)
	if not (g.anim in saves) or (g.flags & Entity.F_BUSY) == 0:
		fail("goalie lock C did not save (anim %d)" % g.anim)
		return
	for i in 60:
		sim.step(8, 8, 0, 0)
	if sim.play_stopped or (g.flags & Entity.F_BUSY) != 0:
		fail("goalie lock dive setup (stopped or busy)")
		return
	sim.step(0x48, 8, 0, 0)   # A (0x40) with no puck: the dive
	if g.anim != 0x181 or (g.flags & Entity.F_BUSY) == 0:
		fail("goalie lock A did not dive (anim %d)" % g.anim)
		return
	# B keeps the lock: the locked switch never leaves the goalie
	sim.switch_to_nearest(g, 0)
	if sim.user1_slot != gs:
		fail("goalie lock switched off on B (%d)" % sim.user1_slot)
		return
	# period reset: the wing pick while stopped gives way to the goalie at the
	# drop (the faceoff re-pin), so the next period starts on the lock
	sim.period = 0
	MatchSetup.period_init(sim)
	if sim.lock_active(0) and sim.lock_resolve(0) < 0:
		fail("goalie lock unresolved at period init")
		return
	for i in 4000:
		sim.step(8, 8, 0, 0)
		if not sim.play_stopped:
			break
	gs = sim.teams[0].goalie_slot
	if gs < 0 or sim.user1_slot != gs or (sim.entities[gs].flags & Entity.F_USER) == 0:
		fail("goalie lock lost at period start (%d, goalie %d)" % [sim.user1_slot, gs])
		return
	# a pass to a skater never drags the locked user off the goalie
	var mate := -1
	for i in 6:
		if sim.entities[i].line_slot > 0:
			mate = i
			break
	if mate >= 0:
		PuckLogic.follow_puck_user_switch(sim, mate)
		if sim.user1_slot != gs:
			fail("goalie lock followed the puck to skater %d" % mate)
			return
	# a pulled goalie leaves the lock unresolved instead of picking a skater
	sim.entities[gs].line_slot = -1
	sim.teams[0].goalie_slot = -1
	if sim.lock_resolve(0) != -1:
		fail("goalie lock resolved with the goalie pulled")
		return
	# the CPU side keeps its own AI goalie: no lock, no manual, no user flag
	if sim.lock_resolve(1) != -1 or sim.manual_goalie_on(1):
		fail("goalie lock leaked to the away side")
		return
	var ags := sim.teams[1].goalie_slot
	if ags >= 0 and ags < 12 and (sim.entities[ags].flags & Entity.F_USER) != 0:
		fail("CPU goalie took the user flag")
		return
	print("lock goalie (G): pinned across resets, manual save/dive, CPU untouched")

## Line Changes On / Off / Auto: human selection, AI selection, faceoff
## ownership and key handling per mode (locks included)
func line_mode_tests() -> void:
	_lm_flags()
	_lm_faceoff_auto()
	_lm_faceoff_on_vessel()
	_lm_fkeys_benched()
	_lm_auto_ignores_keys()
	_lm_off_unchanged()
	line_ownership_tests()

## enter a faceoff stoppage on a live sim (entry + first countdown pass)
func _lm_faceoff(sim: Sim) -> void:
	sim.puck.set_state_reset(Entity.State.PUCK_FACEOFF)
	sim.puck.flags |= Entity.F_STATE_ENTERED
	sim.faceoff_x = 0
	sim.faceoff_y = 0
	AIFaceoff.puck_faceoff(sim, sim.puck)

## tri-state flags: Off/On/Auto cycle both ways, other bits preserved.
## The Auto switch is session-scoped (MatchSettings.line_auto); the persisted rule
## stays On/Off, so stale fight bits in old saves keep meaning On.
func _lm_flags() -> void:
	MatchSettings.line_auto = false
	if FrontMenu.line_value(0x7bfb) != 0 or FrontMenu.line_value(0x7bff) != 1:
		fail("line value decode wrong")
		return
	MatchSettings.line_auto = true
	if FrontMenu.line_value(0x7bff) != 2 or FrontMenu.line_value(0x7bfb) != 0:
		fail("line Auto needs bit 2 set")
		return
	MatchSettings.line_auto = false
	if FrontMenu.line_options() != PackedStringArray(["Off", "On", "Auto"]):
		fail("line options wrong")
		return
	# upward: Off -> On -> Auto -> Off; the persisted flags only carry
	# On/Off, the Auto switch lives in Session (asserted alongside)
	var f := 0xc5200
	if FrontMenu.toggled_flags(f, 3, true) != (0xc5200 | 4) or MatchSettings.line_auto:
		fail("line toggle Off -> On wrong")
		return
	if FrontMenu.toggled_flags(0xc5204, 3, true) != 0xc5204 or not MatchSettings.line_auto:
		fail("line toggle On -> Auto wrong")
		return
	MatchSettings.line_auto = true
	if FrontMenu.toggled_flags(0xc5204, 3, true) != 0xc5200 or MatchSettings.line_auto:
		fail("line toggle Auto -> Off wrong")
		return
	# downward: Off -> Auto -> On -> Off
	if FrontMenu.toggled_flags(0xc5200, 3, false) != 0xc5204 or not MatchSettings.line_auto:
		fail("line toggle Off -> Auto wrong")
		return
	if FrontMenu.toggled_flags(0xc5204, 3, false) != 0xc5204 or MatchSettings.line_auto:
		fail("line toggle Auto -> On wrong")
		return
	if FrontMenu.toggled_flags(0xc5204, 3, false) != 0xc5200 or MatchSettings.line_auto:
		fail("line toggle On -> Off wrong")
		return
	MatchSettings.line_auto = false
	# the entries carry three choices on the Line Changes row only
	var rows := FrontMenu.settings_entries(0x7bff, 2, true)
	if (rows[3] as MenuHub.Entry).values != PackedStringArray(["Off", "On", "Auto"]) \
			or (rows[3] as MenuHub.Entry).value != 1:
		fail("line entries wrong for lines-on flags")
		return
	rows = FrontMenu.settings_entries(0x7bfb, 2, true)
	if (rows[3] as MenuHub.Entry).value != 0 \
			or (rows[1] as MenuHub.Entry).values != PackedStringArray(["Off", "On"]):
		fail("line entries wrong for lines-off flags")
		return
	MatchSettings.line_auto = true
	rows = FrontMenu.settings_entries(0x7bff, 2, true)
	MatchSettings.line_auto = false
	if (rows[3] as MenuHub.Entry).value != 2:
		fail("line entries wrong for Auto")
		return
	# the sim mirrors the flags (Auto needs bit 2 set; Off wins regardless)
	var sim := Sim.new()
	if sim.line_mode() != Sim.LINE_ON:
		fail("sim default line mode not On")
		return
	sim.opt_line_auto = true
	if sim.line_mode() != Sim.LINE_AUTO:
		fail("sim Auto not engaged")
		return
	sim.opt_line_changes = false
	if sim.line_mode() != Sim.LINE_OFF:
		fail("sim Off did not win over Auto")
		return
	print("line flags: Off/On/Auto decode, cycle, entries ok")

## Auto: the AI chooses at once — no prompt, no flicker, no human timeout
func _lm_faceoff_auto() -> void:
	var sim := _lock_live()
	if not _lock_free_moment(sim, 2400):
		fail("line auto setup (no free user moment)")
		return
	sim.opt_line_auto = true
	sim.stubs = {"draw_line_indicator": true}
	sim.stub_calls.clear()
	_lm_faceoff(sim)
	if sim.lc_show[0] != 0 or sim.lc_show[1] != 0:
		fail("auto faceoff opened a selector")
		return
	if sim.teams[0].line_change_ui or sim.teams[1].line_change_ui:
		fail("auto faceoff left a prompt open")
		return
	var chose := false
	for c in sim.stub_calls:
		if (c as Array)[0] == "draw_line_indicator":
			chose = true
	if not chose:
		fail("auto faceoff did not choose lines")
		return
	sim.stubs = {}
	print("line auto: promptless AI selection at the faceoff ok")

## On with no controlled skater (benched lock): the selector still opens
func _lm_faceoff_on_vessel() -> void:
	var sim := _lock_live()
	if not _lock_free_moment(sim, 2400):
		fail("line vessel setup (no free user moment)")
		return
	# bench a Player-lock identity: the team is locked but skates no one
	var R := -1
	for i in 6:
		var r: int = Entity.to_s8(sim.entities[i].roster_idx)
		if i != sim.user1_slot and sim.entities[i].line_slot > 0 and r >= 0:
			R = r
			break
	if R < 0:
		fail("line vessel setup (no mate identity)")
		return
	sim.opt_pos_lock = [Sim.LOCK_PLAYER, Sim.LOCK_FREE]
	sim.opt_lock_player = [R, 0]
	sim.teams[0].entity_of[R] = -2
	sim.lock_reconcile_team(0)
	if sim.user1_slot != -1:
		fail("line vessel setup (still controlled)")
		return
	_lm_faceoff(sim)
	if sim.user1_slot < 0 or sim.user1_slot >= 12:
		fail("faceoff did not seat a vessel (slot %d)" % sim.user1_slot)
		return
	var v: Entity = sim.entities[sim.user1_slot]
	if (v.flags & Entity.F_USER) == 0 or v.line_slot < 0:
		fail("faceoff vessel inconsistent (slot %d)" % sim.user1_slot)
		return
	if sim.lc_show[0] != 1 or not sim.teams[0].line_change_ui:
		fail("faceoff opened no prompt for the vesselless lock")
		return
	if sim.puck.timer_a != 0x258 - 1:
		fail("faceoff prompt countdown not armed (%d)" % sim.puck.timer_a)
		return
	if sim.lc_show[1] != 0 or sim.teams[1].line_change_ui:
		fail("faceoff prompted the CPU side")
		return
	print("line on: vesselless prompt opens with countdown ok")

## On: F1-F4 select lines with the selection benched or off the ice
func _lm_fkeys_benched() -> void:
	var sim := _lock_live()
	if not _lock_free_moment(sim, 2400):
		fail("line fkeys setup (no free user moment)")
		return
	sim.user1_slot = sim.find_switch_target(-1, sim.user1_slot)
	var team := sim.teams[0]
	var l0 := team.current_line
	sim.line_hotkey[0] = (l0 + 1) % 4
	sim.line_hotkey_req[0] = 1
	var ok := false
	for i in 600:
		if sim.play_stopped or sim.penalty_shot_phase != 0 or sim.penalty_shot:
			sim.step(8, 8, 0, 0)
			continue
		sim.step(8, 8, 0, 0)
		if sim.line_hotkey_req[0] == 0:
			ok = true
			break
	if not ok:
		fail("vesselless F-key never consumed")
		return
	if team.current_line == l0:
		fail("vesselless F-key did not change the line")
		return
	if sim.user1_slot < 0 or sim.user1_slot >= 12:
		fail("vesselless F-key seated no vessel")
		return
	print("line on: benched F-keys select lines ok")

## Auto ignores F-keys and the long-A prompt without taking them over
func _lm_auto_ignores_keys() -> void:
	var sim := _lock_live()
	if not _lock_free_moment(sim, 2400):
		fail("line auto-keys setup (no free user moment)")
		return
	sim.opt_line_auto = true
	var team := sim.teams[0]
	var l0 := team.current_line
	sim.line_hotkey[0] = (l0 + 1) % 4
	sim.line_hotkey_req[0] = 1
	for i in 120:
		if sim.play_stopped or sim.penalty_shot_phase != 0 or sim.penalty_shot:
			sim.step(8, 8, 0, 0)
			continue
		sim.step(8, 8, 0, 0)
	if sim.line_hotkey_req[0] != 0:
		fail("auto left the F-key stuck")
		return
	if team.current_line != l0:
		fail("auto F-key overrode the AI line")
		return
	if sim.lc_show[0] != 0 or team.line_change_ui:
		fail("auto F-key opened a prompt")
		return
	# the long-A prompt opener declines directly too
	var e: Entity = sim.entities[sim.user1_slot]
	Lines.request_line_change_button(sim, e)
	if (e.flags2 & Entity.F2_LINE_CHANGE) != 0 or sim.lc_show[0] != 0 \
			or team.line_change_ui:
		fail("auto long-A opened a prompt")
		return
	if Lines.request_line_change(sim, e, (l0 + 2) % 4):
		fail("auto direct request accepted")
		return
	print("line auto: F-keys and long-A ignored ok")

## Off preserves its behavior: no prompts, direct requests declined
func _lm_off_unchanged() -> void:
	var sim := _lock_live()
	if not _lock_free_moment(sim, 2400):
		fail("line off setup (no free user moment)")
		return
	sim.opt_line_changes = false
	_lm_faceoff(sim)
	if sim.lc_show[0] != 0 or sim.lc_show[1] != 0:
		fail("off faceoff opened a selector")
		return
	if sim.teams[0].line_change_ui or sim.teams[1].line_change_ui:
		fail("off faceoff left a prompt open")
		return
	if Lines.request_line_change(sim, sim.entities[sim.user1_slot], 1):
		fail("off direct request accepted")
		return
	print("line off: no prompts, requests declined ok")

## Line-change ownership (On/Auto/Off x human/CPU) and the controlled-player
## bench return. Ownership is team-level: under On the AI never initiates a
## live change for a human team (Auto: every team; Off: nobody). A controlled
## skater with a pending replacement hands control over at the bench door.
func line_ownership_tests() -> void:
	_lo_no_ai_human()
	_lo_ai_cpu()
	_lo_auto_human()
	_lo_lock_vesselless_key()
	_lo_bench_completion()
	_lo_carrier_kept()
	_lo_off_dead()

## live, even-strength sim for the ownership probes
func _lo_live() -> Sim:
	var sim := _lock_live()
	for i in 3600:
		if not sim.play_stopped and sim.penalty_shot_phase == 0 and not sim.penalty_shot \
				and sim.teams[0].skaters_on_ice == sim.teams[1].skaters_on_ice:
			var u := sim.user1_slot
			if u >= 0 and u < 12 and sim.puck_carrier != u:
				var e: Entity = sim.entities[u]
				if (e.flags & Entity.F_BUSY) == 0 and e.line_slot > 0:
					return sim
		sim.step(8, 8, 0, 0)
	return null

## tired-line scenario for team t: on-ice skaters gassed, bench lines fresh,
## puck dead centre (neutral zone either way), clock late. Returns an AI
## (non-user) skater of team t, or null when none is available.
func _lo_tired(sim: Sim, t: int) -> Entity:
	var team: Team = sim.teams[t]
	for i in 6:
		var p: Entity = sim.entities[team.first_slot + i]
		if p.line_slot > 0:
			var r := Entity.to_s8(p.roster_idx)
			if r >= 0 and r < 28:
				team.energy[r] = 0x200
	team.energy_threshold = 0xccc
	team.flags2 &= ~0x40
	sim.clock_seconds = 0x200
	sim.clock_sub = 0
	sim.puck.set_pos(0, 0)
	sim.puck.vx = 0
	sim.puck.vy = 0
	for i in 6:
		var p: Entity = sim.entities[team.first_slot + i]
		if p.line_slot > 0 and (p.flags & Entity.F_USER) == 0 \
				and (p.flags2 & Entity.F2_LINE_CHANGE) == 0:
			return p
	return null

## 1. On + human-controlled team: the AI never initiates a live line change.
func _lo_no_ai_human() -> void:
	var sim := _lo_live()
	if sim == null:
		fail("ownership human setup (no live even moment)")
		return
	sim.opt_line_changes = true
	sim.opt_line_auto = false
	var e := _lo_tired(sim, 0)
	if e == null:
		fail("ownership human setup (no AI mate)")
		return
	var line0 := sim.teams[0].current_line
	for i in 120:
		if AIPuck.consider_shot(sim, e):
			fail("On+human: AI initiated a live line change")
			return
	if sim.teams[0].current_line != line0:
		fail("On+human: AI moved the line")
		return
	print("line ownership: On+human AI quiet ok")

## 2. On + CPU-controlled team: the AI can still initiate a live line change.
## Same scenario as (1), only the controller differs, so a firing change here
## also proves the (1) scenario was capable of firing at all.
func _lo_ai_cpu() -> void:
	var sim := _lo_live()
	if sim == null:
		fail("ownership cpu setup (no live even moment)")
		return
	sim.opt_line_changes = true
	sim.opt_line_auto = false
	var e := _lo_tired(sim, 1)
	if e == null:
		fail("ownership cpu setup (no AI mate)")
		return
	for i in 120:
		if AIPuck.consider_shot(sim, e):
			print("line ownership: On+CPU AI initiates ok")
			return
	fail("On+CPU: AI never initiated a live line change")

## 3. Auto + human-controlled team: automatic line changes still work.
func _lo_auto_human() -> void:
	var sim := _lo_live()
	if sim == null:
		fail("ownership auto setup (no live even moment)")
		return
	sim.opt_line_changes = true
	sim.opt_line_auto = true
	var e := _lo_tired(sim, 0)
	if e == null:
		fail("ownership auto setup (no AI mate)")
		return
	for i in 120:
		if AIPuck.consider_shot(sim, e):
			print("line ownership: Auto+human AI initiates ok")
			return
	fail("Auto+human: AI never initiated a live line change")

## 4. On + individual-player lock with nobody under control: the human can
## still request a line change (F-keys seat a temporary vessel).
func _lo_lock_vesselless_key() -> void:
	var sim := _lo_live()
	if sim == null:
		fail("ownership lock setup (no live even moment)")
		return
	var mate := -1
	for i in 6:
		var r: int = Entity.to_s8(sim.entities[i].roster_idx)
		if i != sim.user1_slot and sim.entities[i].line_slot > 0 and r >= 0:
			mate = r
			break
	if mate < 0:
		fail("ownership lock setup (no mate identity)")
		return
	sim.opt_pos_lock = [Sim.LOCK_PLAYER, Sim.LOCK_FREE]
	sim.opt_lock_player = [mate, 0]
	sim.teams[0].entity_of[mate] = -2
	sim.lock_reconcile_team(0)
	if sim.user1_slot != -1:
		fail("ownership lock setup (still controlled)")
		return
	var team: Team = sim.teams[0]
	var l0 := team.current_line
	sim.line_hotkey[0] = (l0 + 1) % 4
	sim.line_hotkey_req[0] = 1
	var ok := false
	for i in 600:
		if sim.play_stopped or sim.penalty_shot_phase != 0 or sim.penalty_shot:
			sim.step(8, 8, 0, 0)
			continue
		sim.step(8, 8, 0, 0)
		if sim.line_hotkey_req[0] == 0:
			ok = true
			break
	if not ok:
		fail("lock vesselless F-key never consumed")
		return
	if team.current_line == l0:
		fail("lock vesselless F-key did not change the line")
		return
	if sim.user1_slot < 0 or sim.user1_slot >= 12:
		fail("lock vesselless F-key seated no vessel")
		return
	print("line ownership: On+lock vesselless request ok")

## park everyone but `keep` in the far corner, motionless (contact-free setup)
func _lo_park(sim: Sim, keep: int) -> void:
	var k := 0
	for i in 12:
		if i == keep:
			continue
		var p: Entity = sim.entities[i]
		p.set_pos(-150 + (k % 4) * 9, -244 + (k / 4) * 9)
		p.vx = 0
		p.vy = 0
		k += 1

## 5. A human-requested substitution completes at the bench door: control
## leaves the skater, the AI trip swaps the replacement in, and the ice shows
## no duplicate or ineligible players.
func _lo_bench_completion() -> void:
	var sim := _lo_live()
	if sim == null:
		fail("bench setup (no live even moment)")
		return
	sim.opt_line_changes = true
	sim.opt_line_auto = false
	var u: Entity = sim.entities[sim.user1_slot]
	var team: Team = sim.teams[0]
	var l0 := team.current_line
	var want := -1
	for k in 3:
		var line := (l0 + 1 + k) % 4
		if Lines.request_line_change(sim, u, line):
			u = sim.entities[sim.user1_slot]
			if u.next_roster >= 0 and u.next_roster != u.roster_idx:
				want = line
				break
	if want < 0:
		fail("bench setup (controlled skater never pending)")
		return
	_lo_park(sim, u.slot)
	sim.puck.set_pos(140, 200)
	sim.puck.vx = 0
	sim.puck.vy = 0
	sim.puck_carrier = -1
	var old_slot := u.slot
	var old_roster := Entity.to_s8(u.roster_idx)
	u.set_pos(-150, -50)
	u.vx = 0
	u.vy = 0
	var released := false
	for i in 10:
		if sim.play_stopped:
			sim.step(8, 8, 0, 0)
			continue
		sim.step(8, 8, 0, 0)
		if sim.user1_slot != old_slot:
			released = true
			break
	if not released:
		fail("bench return did not release control at the door")
		return
	if (sim.entities[old_slot].flags & Entity.F_USER) != 0:
		fail("bench return left the user flag on the skater")
		return
	var swapped := false
	for i in 400:
		sim.step(8, 8, 0, 0)
		if Entity.to_s8(sim.entities[old_slot].roster_idx) != old_roster \
				and sim.entities[old_slot].next_roster < 0:
			swapped = true
			break
	if not swapped:
		fail("bench return never swapped the replacement in")
		return
	if team.current_line != want:
		fail("bench completion lost the requested line")
		return
	var seen := {}
	for i in 6:
		var p: Entity = sim.entities[i]
		if p.line_slot < 0:
			continue
		var r := Entity.to_s8(p.roster_idx)
		if p.line_slot == 0:
			if r < 25:
				fail("bench completion: skater in the net")
				return
		elif r < 0 or r >= 25:
			fail("bench completion: ineligible skater on the ice")
			return
		if seen.has(r):
			fail("bench completion: duplicate roster %d on the ice" % r)
			return
		seen[r] = true
		if team.entity_of[r] != -1:
			fail("bench completion: roster %d not registered on the ice" % r)
			return
	print("line ownership: bench return completes cleanly ok")

## 6. Returning to the bench never removes a player who still has the puck.
func _lo_carrier_kept() -> void:
	var sim := _lo_live()
	if sim == null:
		fail("carrier setup (no live even moment)")
		return
	sim.opt_line_changes = true
	sim.opt_line_auto = false
	var u: Entity = sim.entities[sim.user1_slot]
	var team: Team = sim.teams[0]
	var l0 := team.current_line
	var pending := false
	for k in 3:
		if Lines.request_line_change(sim, u, (l0 + 1 + k) % 4):
			u = sim.entities[sim.user1_slot]
			if u.next_roster >= 0 and u.next_roster != u.roster_idx:
				pending = true
				break
	if not pending:
		fail("carrier setup (controlled skater never pending)")
		return
	# opponents to the far corner: nobody reaches the carrier in 15 steps
	var k := 0
	for i in 12:
		if i == u.slot:
			continue
		var p: Entity = sim.entities[i]
		p.set_pos(140 + (k % 4) * 6, 200 + (k / 4) * 6)
		p.vx = 0
		p.vy = 0
		k += 1
	u.set_pos(-150, -50)
	u.vx = 0
	u.vy = 0
	sim.puck.set_pos(-150, -50)
	sim.puck.vx = 0
	sim.puck.vy = 0
	sim.puck_carrier = u.slot
	for i in 15:
		if sim.play_stopped:
			sim.step(8, 8, 0, 0)
			continue
		sim.step(8, 8, 0, 0)
	if sim.user1_slot != u.slot:
		fail("carrier lost control at the bench door")
		return
	if (u.flags & Entity.F_USER) == 0:
		fail("carrier lost the user flag at the bench door")
		return
	if u.state() == Entity.State.BENCH:
		fail("carrier sent to the bench with the puck")
		return
	print("line ownership: carrier kept at the door ok")

## 7. Off preserves behavior: no AI initiation, no bench release.
func _lo_off_dead() -> void:
	var sim := _lo_live()
	if sim == null:
		fail("off setup (no live even moment)")
		return
	sim.opt_line_changes = false
	var e := _lo_tired(sim, 0)
	if e == null:
		fail("off setup (no AI mate)")
		return
	for i in 30:
		if AIPuck.consider_shot(sim, e):
			fail("Off: AI initiated a live line change")
			return
	var u: Entity = sim.entities[sim.user1_slot]
	u.next_roster = Entity.to_s8((u.roster_idx + 1) % 25)
	u.next_line_slot = u.line_slot
	u.set_pos(-150, -50)
	u.vx = 0
	u.vy = 0
	sim.puck.set_pos(140, 200)
	sim.puck.vx = 0
	sim.puck.vy = 0
	sim.puck_carrier = -1
	var slot0 := u.slot
	for i in 10:
		sim.step(8, 8, 0, 0)
	u = sim.entities[slot0]
	u.next_roster = -1
	u.next_line_slot = -1
	if sim.user1_slot != slot0 or (u.flags & Entity.F_USER) == 0:
		fail("Off: control released at the door")
		return
	print("line ownership: Off quiet ok")
