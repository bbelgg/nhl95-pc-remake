extends "res://tests/TestSuite.gd"
## DumpDropPassTests: split out of the former single-file tests/run_tests.gd.
## The runner (tests/run_tests.gd) calls the entry points in the original order.

## Dump puck / release-timed A button (Genesis-logical buttons: B = 0x10, C = 0x20, A = 0x40).
## A carrier's A press opens the line prompt at once (unchanged) and arms a hold; releasing
## before Sim.DUMP_HOLD steps cancels the prompt and dumps NHL94-style (saucer lob) instead
## of changing lines, while a longer hold keeps the existing flickering selector whose
## release selects the displayed line without dumping. Without the puck A still hooks
## (skaters) or dives (manual goalie); F1-F4 stay immediate; B/C are untouched.
func dump_puck_tests() -> void:
	_dump_tap_skater()
	_dump_press_no_early_dump()
	_dump_threshold_boundary()
	_dump_long_hold_select()
	_dump_cycle_wrap()
	_dump_goalie_tap()
	_dump_goalie_hold()
	_dump_no_puck_hook()
	_dump_no_puck_dive()
	_dump_hotkeys()
	_dump_pass_shot_kept()
	_dump_trajectories()
	_dump_interruptions()
	_dump_lines_off_tap()
	_dump_lines_off_hold()
	_dump_lines_off_hook()
	_dump_lines_off_chord()
	_dump_auto_tap()
	_dump_auto_hold()

func _dump_prompt_open(sim: Sim, u: Entity) -> bool:
	return (u.flags2 & Entity.F2_LINE_CHANGE) != 0 and sim.teams[0].line_change_ui

## 1-3: skater tap dumps on release, never on the press, lines untouched
func _dump_tap_skater() -> void:
	var sim := _dump_sim()
	var u := _dump_give(sim, 0, -150, 0)
	if u.line_slot <= 0:
		return
	var line0 := sim.teams[0].current_line
	sim.step(0x48, 8, 0, 0)   # press
	if sim.puck_carrier != u.slot or sim.puck.vz != 0:
		fail("dump tap fired on the press")
		return
	if sim.user1_slot != u.slot:
		fail("dump tap switched control on the press")
		return
	sim.step(8, 8, 0, 0)      # release
	if sim.puck_carrier != -1:
		fail("dump tap did not release the puck (carrier %d)" % sim.puck_carrier)
		return
	if sim.teams[0].current_line != line0 or _dump_prompt_open(sim, u):
		fail("dump tap changed lines")
		return
	if sim.puck.vz <= 0:
		fail("dump tap did not lob (vz %d)" % sim.puck.vz)
		return
	if sim.pass_target != -1:
		fail("dump tap designated a receiver")
		return
	if u.anim != 0x389 and u.anim != 0x3c1:
		fail("dump tap missed the pass-release art (anim %d)" % u.anim)
		return
	if (u.flags & Entity.F_BUSY) == 0 or u.timer_c != 0x10:
		fail("dump tap missed the release bookkeeping")
		return
	print("dump tap: skater lob vz %d, lines kept" % sim.puck.vz)

## 2: holding without releasing never dumps (prompt stays open, puck stays glued)
func _dump_press_no_early_dump() -> void:
	var sim := _dump_sim()
	var u := _dump_give(sim, 0, -150, 0)
	if u.line_slot <= 0:
		return
	_dump_hold(sim, 10)
	if sim.puck_carrier != u.slot or sim.puck.vz != 0:
		fail("dump fired while A held")
		return
	if not _dump_prompt_open(sim, u):
		fail("prompt did not open on the press")
		return
	_dump_release(sim)
	if sim.puck_carrier != -1:
		fail("dump hold/release did not dump")
		return
	print("dump hold: nothing before release, dump on release")

## boundary: hold of DUMP_HOLD - 1 dumps, hold of DUMP_HOLD selects
func _dump_threshold_boundary() -> void:
	var sim := _dump_sim()
	var u := _dump_give(sim, 0, -150, 0)
	if u.line_slot <= 0:
		return
	var line0 := sim.teams[0].current_line
	_dump_hold(sim, Sim.DUMP_HOLD - 1)
	_dump_release(sim)
	if sim.puck_carrier != -1 or sim.teams[0].current_line != line0:
		fail("hold of %d did not dump cleanly" % (Sim.DUMP_HOLD - 1))
		return
	sim = _dump_sim()
	u = _dump_give(sim, 0, -150, 0)
	if u.line_slot <= 0:
		return
	line0 = sim.teams[0].current_line
	_dump_hold(sim, Sim.DUMP_HOLD)
	if sim.puck_carrier != u.slot:
		fail("threshold hold lost the puck early")
		return
	_dump_release(sim)
	if sim.puck_carrier != u.slot or sim.puck.vz != 0:
		fail("threshold hold dumped")
		return
	if sim.teams[0].current_line == line0:
		fail("threshold hold did not select a new line")
		return
	if _dump_prompt_open(sim, u):
		fail("threshold hold left the prompt open")
		return
	print("dump threshold: %d dumps, %d selects" % [Sim.DUMP_HOLD - 1, Sim.DUMP_HOLD])

## 4-6: a hold past the threshold enters the selector; release selects, never dumps
func _dump_long_hold_select() -> void:
	var sim := _dump_sim()
	var u := _dump_give(sim, 0, -150, 0)
	if u.line_slot <= 0:
		return
	var line0 := sim.teams[0].current_line
	_dump_hold(sim, Sim.DUMP_HOLD + 10)
	if not _dump_prompt_open(sim, u) or sim.puck_carrier != u.slot:
		fail("long hold left the selector")
		return
	var shown := sim.lc_line[0]
	_dump_release(sim)
	if sim.puck_carrier != u.slot or sim.puck.vz != 0:
		fail("long hold dumped on release")
		return
	if sim.teams[0].current_line != shown:
		fail("long hold selected %d, shown %d (was %d)" % [sim.teams[0].current_line, shown, line0])
		return
	if _dump_prompt_open(sim, u):
		fail("selector stayed open after a long-hold release")
		return
	print("dump long hold: selected line %d, no dump" % shown)

## 5+7: the selector keeps cycling through all four lines and wraps around
func _dump_cycle_wrap() -> void:
	var sim := _dump_sim()
	var u := _dump_give(sim, 0, -150, 0)
	if u.line_slot <= 0:
		return
	var offers := []
	var last := -99
	for i in 260:
		sim.step(0x48, 8, 0, 0)
		if sim.puck_carrier != u.slot:
			fail("cycling lost the puck at step %d" % i)
			return
		if sim.lc_line[0] != last:
			last = sim.lc_line[0]
			offers.append(last)
	if offers != [1, 2, 3, 0, 1]:
		fail("selector offers %s, want [1, 2, 3, 0, 1]" % str(offers))
		return
	var shown := sim.lc_line[0]
	_dump_release(sim)
	if sim.teams[0].current_line != shown:
		fail("cycle release selected %d, shown %d" % [sim.teams[0].current_line, shown])
		return
	if sim.puck_carrier != u.slot or sim.puck.vz != 0:
		fail("cycle release dumped")
		return
	print("dump cycle: offers %s, selected %d" % [str(offers), shown])

## 8: goalie tap dumps low and long
func _dump_goalie_tap() -> void:
	var sim := _dump_sim()
	var g := _dump_goalie_give(sim, 0, -200, 0)
	if g.line_slot != 0:
		return
	var line0 := sim.teams[0].current_line
	sim.step(0x48, 8, 0, 0)
	_dump_release(sim)
	if sim.puck_carrier != -1:
		fail("goalie tap did not release the puck")
		return
	if sim.teams[0].current_line != line0 or _dump_prompt_open(sim, g):
		fail("goalie tap changed lines")
		return
	var want_vz := Sim.isqrt32((0x12 * 0xc) << 16) - Sim.GRAVITY
	if sim.puck.vz != want_vz:
		fail("goalie dump vz %d, want short-flight %d" % [sim.puck.vz, want_vz])
		return
	print("goalie tap: low dump vz %d" % sim.puck.vz)

## 9: goalie hold selects without dumping
func _dump_goalie_hold() -> void:
	var sim := _dump_sim()
	var g := _dump_goalie_give(sim, 0, -200, 0)
	if g.line_slot != 0:
		return
	var line0 := sim.teams[0].current_line
	_dump_hold(sim, Sim.DUMP_HOLD + 10)
	if not _dump_prompt_open(sim, g) or sim.puck_carrier != g.slot:
		fail("goalie hold left the selector")
		return
	var shown := sim.lc_line[0]
	_dump_release(sim)
	if sim.puck_carrier != g.slot or sim.puck.vz != 0:
		fail("goalie hold dumped on release")
		return
	if sim.teams[0].current_line != shown:
		fail("goalie hold selected %d, shown %d (was %d)" % [sim.teams[0].current_line, shown, line0])
		return
	if _dump_prompt_open(sim, g):
		fail("goalie hold left the prompt open")
		return
	if sim.user1_slot != g.slot:
		fail("goalie hold lost the goalie")
		return
	print("goalie hold: selected line %d, kept the puck" % sim.teams[0].current_line)

## 10: skater A without the puck still hooks
func _dump_no_puck_hook() -> void:
	var sim := _dump_sim()
	var u := _dump_give(sim, 0, -150, 0)
	if u.line_slot <= 0:
		return
	sim.puck_carrier = -1
	sim.puck.set_pos(150, 250)
	_dump_calm(sim, u)
	var line0 := sim.teams[0].current_line
	sim.step(0x48, 8, 0, 0)
	if (u.flags & Entity.F_BUSY) == 0:
		fail("hook did not engage")
		return
	_dump_release(sim, 2)
	if sim.puck_carrier != -1 or sim.teams[0].current_line != line0:
		fail("hook without puck disturbed puck/lines")
		return
	if sim.teams[0].line_change_ui:
		fail("hook opened the line prompt")
		return
	print("hook without puck kept (busy %d)" % u.anim)

## 11: manual goalie A without the puck still dives
func _dump_no_puck_dive() -> void:
	var sim := _dump_sim()
	var g := _dump_goalie_give(sim, 0, -200, 0)
	if g.line_slot != 0:
		return
	sim.puck_carrier = -1
	sim.puck.set_pos(150, 250)
	_dump_calm(sim, g)
	g.flags &= ~Entity.F_BUSY
	sim.step(0x48, 8, 0, 0)
	if g.anim != 0x181 or (g.flags & Entity.F_BUSY) == 0:
		fail("goalie dive lost (anim %d)" % g.anim)
		return
	_dump_release(sim, 2)
	if sim.puck_carrier != -1:
		fail("dive without puck disturbed the puck")
		return
	print("dive without puck kept (anim %d)" % g.anim)

## 12: F1-F4 stay immediate, with and without the puck, and never dump
func _dump_hotkeys() -> void:
	for with_puck in [false, true]:
		var sim := _dump_sim(false)
		var u := _dump_give(sim, 0, -150, 0)
		if u.line_slot <= 0:
			return
		if not with_puck:
			sim.puck_carrier = -1
			sim.puck.set_pos(150, 250)
		_dump_calm(sim, u)
		sim.line_hotkey[0] = 1
		sim.line_hotkey_req[0] = 1
		sim.step(8, 8, 0, 0)
		if sim.teams[0].current_line != 1:
			fail("F2 did not select line 1 at once (line %d)" % sim.teams[0].current_line)
			return
		if with_puck and (sim.puck_carrier != u.slot or sim.puck.vz != 0):
			fail("F2 with puck dumped")
			return
		sim.line_hotkey[0] = 3
		sim.line_hotkey_req[0] = 1
		sim.step(8, 8, 0, 0)
		if sim.teams[0].current_line != 3:
			fail("F4 did not select line 3 at once (line %d)" % sim.teams[0].current_line)
			return
		if sim.teams[0].line_change_ui:
			fail("hotkey left the prompt open")
			return
	print("F1-F4 immediate, never dump")

## 13-14: B/C paths and ordinary pass/shot trajectories are untouched
func _dump_pass_shot_kept() -> void:
	# B with puck still arms (and fires) a receiver pass, never a lob, no line UI
	var sim := _dump_sim(false)
	var u := _dump_give(sim, 0, -100, 0)
	if u.line_slot <= 0:
		return
	var mate := sim.entities[3 if u.slot != 3 else 2]
	mate.set_pos(0, -40)
	mate.vx = 0
	mate.vy = 0
	_dump_calm(sim, u)
	var line0 := sim.teams[0].current_line
	sim.step(0x18, 8, 0, 0)   # B press
	if not sim.action_pass:
		fail("B with puck did not arm a pass")
		return
	sim.step(8, 8, 0, 0)      # B release fires it
	if sim.pass_target < 0 or sim.entities[sim.pass_target].state() != Entity.State.PASS_RECEIVER:
		fail("B pass found no receiver")
		return
	if sim.puck.vz > 0xc00:
		fail("B pass lobbed like a dump (vz %d)" % sim.puck.vz)
		return
	if sim.teams[0].current_line != line0 or sim.teams[0].line_change_ui:
		fail("B pass touched the lines")
		return
	# C with puck still winds up a real shot at the goal line
	sim = _dump_sim(false)
	u = _dump_give(sim, 0, 100, 0)
	if u.line_slot <= 0:
		return
	_dump_calm(sim, u)
	line0 = sim.teams[0].current_line
	sim.step(0x28, 8, 0, 0)   # C press
	if not sim.action_shot:
		fail("C with puck did not start a shot")
		return
	var fired := false
	for i in 60:
		sim.step(8, 8, 0, 0)
		if sim.shot_in_flight:
			fired = true
			break
	if not fired or sim.last_shooter != u.slot:
		fail("C shot never released")
		return
	if sim.teams[0].current_line != line0 or sim.teams[0].line_change_ui:
		fail("C shot touched the lines")
		return
	# B without puck still switches (or lunges when nearest)
	sim = _dump_sim(false)
	u = _dump_give(sim, 0, -150, 0)
	if u.line_slot <= 0:
		return
	sim.puck_carrier = -1
	sim.puck.set_pos(150, 250)
	_dump_calm(sim, u)
	var s0 := sim.user1_slot
	for i in 5:
		sim.step(0x18, 8, 0, 0)
	sim.step(8, 8, 0, 0)
	var nu := sim.entities[sim.user1_slot]
	if sim.user1_slot == s0 and ((nu.flags & Entity.F_BUSY) == 0 or nu.anim != 0x589):
		fail("B without puck neither switched nor lunged")
		return
	# C without puck still body-checks, never dumps or selects
	sim = _dump_sim(false)
	u = _dump_give(sim, 0, -150, 0)
	if u.line_slot <= 0:
		return
	sim.puck_carrier = -1
	sim.puck.set_pos(150, 250)
	_dump_calm(sim, u)
	line0 = sim.teams[0].current_line
	sim.step(0x28, 8, 0, 0)
	var bu := sim.entities[sim.user1_slot]
	if (bu.flags & Entity.F_BUSY) == 0 or bu.anim != Anim.BODY_CHECK:
		fail("C without puck did not check (anim %d)" % bu.anim)
		return
	_dump_release(sim, 2)
	if sim.puck_carrier != -1 or sim.teams[0].current_line != line0:
		fail("check without puck disturbed puck/lines")
		return
	# goalie C with puck still skates, never shoots nor prompts
	sim = _dump_sim()
	var g := _dump_goalie_give(sim, 0, -200, 0)
	if g.line_slot != 0:
		return
	_dump_calm(sim, g)
	sim.step(0x28, 8, 0, 0)
	if sim.action_shot or sim.teams[0].line_change_ui or sim.puck_carrier != g.slot:
		fail("goalie C with puck misbehaved")
		return
	print("B/C kept: pass, shot, switch, check, goalie skate")

## 15: trajectories differ by zone and carrier, with rolling visuals that settle
func _dump_trajectories() -> void:
	# own-zone skater dump: far and high (long flight word)
	var sim := _dump_sim()
	var u := _dump_give(sim, 0, -150, 0)
	if u.line_slot <= 0:
		return
	sim.step(0x48, 8, 0, 0)
	sim.step(8, 8, 0, 0)
	var want_long := Sim.isqrt32((0x3a * 0xc) << 16) - Sim.GRAVITY
	if sim.puck.vz != want_long:
		fail("own-zone dump vz %d, want %d" % [sim.puck.vz, want_long])
		return
	var own := _dump_track(sim, 1200)
	# attacking-zone skater dump: short and low (short flight word; outside the deep
	# corner box so the regular attack table applies, not the behind-net one)
	sim = _dump_sim()
	u = _dump_give(sim, 70, 150, 0)
	if u.line_slot <= 0:
		return
	sim.step(0x48, 8, 0, 0)
	sim.step(8, 8, 0, 0)
	var want_short := Sim.isqrt32((0x12 * 0xc) << 16) - Sim.GRAVITY
	if sim.puck.vz != want_short:
		fail("attack-zone dump vz %d, want %d" % [sim.puck.vz, want_short])
		return
	var atk := _dump_track(sim, 1200)
	# goalie dump: low (short flight) but long, toward centre ice
	sim = _dump_sim()
	var g := _dump_goalie_give(sim, 0, -200, 0)
	if g.line_slot != 0:
		return
	sim.step(0x48, 8, 0, 0)
	sim.step(8, 8, 0, 0)
	if sim.puck.vz != want_short:
		fail("goalie dump vz %d, want low %d" % [sim.puck.vz, want_short])
		return
	var gl := _dump_track(sim, 1200)
	if not own["landed"] or not atk["landed"] or not gl["landed"]:
		fail("a dump never landed %s" % str([own, atk, gl]))
		return
	if not own["rolled"] or not atk["rolled"] or not gl["rolled"]:
		fail("a dump missed the rolling visual %s" % str([own, atk, gl]))
		return
	if not (own["range"] > atk["range"] * 2):
		fail("own-zone dump not far (%d vs attack %d)" % [own["range"], atk["range"]])
		return
	if not (own["apex"] > atk["apex"]):
		fail("own-zone dump not higher (%d vs attack %d)" % [own["apex"], atk["apex"]])
		return
	if not (gl["range"] > atk["range"] * 2):
		fail("goalie dump not long (%d vs attack %d)" % [gl["range"], atk["range"]])
		return
	print("trajectories: own %d/%d attack %d/%d goalie %d/%d (range/apex)" % [own["range"], own["apex"], atk["range"], atk["apex"], gl["range"], gl["apex"]])

## track a lobbed puck with neutral input until first touchdown; range from release, apex zi,
## and whether the rolling puck visual (anim 0x239) showed while airborne
func _dump_track(sim: Sim, limit: int) -> Dictionary:
	var x0 := sim.puck.xi
	var y0 := sim.puck.yi
	var apex := 0
	var air := false
	var rolled := false
	var lx := x0
	var ly := y0
	var landed := false
	for i in limit:
		sim.step(8, 8, 0, 0)
		apex = maxi(apex, sim.puck.zi)
		if sim.puck.zi > 0:
			air = true
			if sim.puck.anim == 0x239:
				rolled = true
		if air and sim.puck.zi == 0:
			lx = sim.puck.xi
			ly = sim.puck.yi
			landed = true
			break
	var dx := lx - x0
	var dy := ly - y0
	return {"range": int(sqrt(float(dx * dx + dy * dy))), "apex": apex, "landed": landed, "rolled": rolled}

## 16: possession loss, stoppages and control changes mid-hold: no dump, no line change
func _dump_interruptions() -> void:
	# losing the puck mid-hold: release closes the prompt quietly
	var sim := _dump_sim()
	var u := _dump_give(sim, 0, -150, 0)
	if u.line_slot <= 0:
		return
	var line0 := sim.teams[0].current_line
	sim.step(0x48, 8, 0, 0)
	sim.puck_carrier = -1
	sim.puck.set_pos(150, 250)
	sim.puck.vx = 0
	sim.puck.vy = 0
	sim.puck.vz = 0
	sim.step(8, 8, 0, 0)
	if sim.puck.vx != 0 or sim.puck.vy != 0 or sim.puck.vz != 0:
		fail("possession loss still dumped")
		return
	if sim.teams[0].current_line != line0 or _dump_prompt_open(sim, u):
		fail("possession loss changed/left lines")
		return
	# a stoppage mid-hold: release neither dumps nor selects (tainted hold)
	sim = _dump_sim()
	u = _dump_give(sim, 0, -150, 0)
	if u.line_slot <= 0:
		return
	line0 = sim.teams[0].current_line
	sim.step(0x48, 8, 0, 0)
	sim.play_stopped = true
	sim.step(8, 8, 0, 0)
	if sim.puck_carrier != u.slot or sim.puck.vz != 0:
		fail("stoppage hold dumped")
		return
	if sim.teams[0].current_line != line0 or _dump_prompt_open(sim, u):
		fail("stoppage hold changed/left lines")
		return
	# a stoppage during the hold taints it: resuming and releasing still cannot dump
	sim.play_stopped = false
	sim.step(8, 8, 0, 0)
	if sim.puck_carrier != u.slot or sim.puck.vz != 0:
		fail("tainted hold dumped after resume")
		return
	if sim.teams[0].current_line != line0:
		fail("tainted hold changed lines after resume")
		return
	# control cannot be yanked mid-hold: B is swallowed by the prompt (find_switch_target
	# refuses prompt holders), so the gesture completes normally with no phantom action.
	# holding B on top of A changes nothing: no switch, then a normal dump on release.
	sim = _dump_sim()
	u = _dump_give(sim, 0, -150, 0)
	if u.line_slot <= 0:
		return
	line0 = sim.teams[0].current_line
	var hold_slot := sim.user1_slot
	sim.step(0x48, 8, 0, 0)
	sim.step(0x58, 8, 0, 0)   # A+B held: B must not switch control away mid-prompt
	if sim.user1_slot != hold_slot:
		fail("B stole control mid-hold")
		return
	sim.step(8, 8, 0, 0)      # release both: the ordinary short-tap dump
	if sim.puck_carrier != -1 or sim.puck.vz <= 0:
		fail("B co-hold broke the tap dump")
		return
	if sim.teams[0].current_line != line0 or _dump_prompt_open(sim, u):
		fail("B co-hold changed/left lines")
		return
	# a forced reassignment (external takeover modelling) fires no delayed dump either:
	# the release is consumed by the newly controlled skater, the puck stays put.
	sim = _dump_sim()
	u = _dump_give(sim, 0, -150, 0)
	if u.line_slot <= 0:
		return
	line0 = sim.teams[0].current_line
	sim.step(0x48, 8, 0, 0)
	var other2 := 3 if u.slot != 3 else 2
	sim.entities[u.slot].flags &= ~Entity.F_USER
	sim.entities[other2].flags |= Entity.F_USER
	sim.user1_slot = other2
	sim.step(8, 8, 0, 0)
	if sim.puck_carrier != u.slot or sim.puck.vz != 0:
		fail("control change dumped")
		return
	print("interruptions: loss, stoppage, taint, co-hold and takeover quiet")

## lines off: a short A tap still dumps (no prompt exists to open)
func _dump_lines_off_tap() -> void:
	var sim := _dump_sim()
	sim.opt_line_changes = false
	var u := _dump_give(sim, 0, -150, 0)
	if u.line_slot <= 0:
		return
	var line0 := sim.teams[0].current_line
	sim.step(0x48, 8, 0, 0)   # press: arms, nothing fires, no prompt opens
	if sim.puck_carrier != u.slot or sim.puck.vz != 0:
		fail("lines-off tap fired on the press")
		return
	if _dump_prompt_open(sim, u):
		fail("lines-off tap opened a prompt")
		return
	sim.step(8, 8, 0, 0)      # release: the dump launches
	if sim.puck_carrier != -1:
		fail("lines-off tap did not release the puck (carrier %d)" % sim.puck_carrier)
		return
	if sim.teams[0].current_line != line0:
		fail("lines-off tap changed lines")
		return
	if sim.puck.vz <= 0:
		fail("lines-off tap did not lob (vz %d)" % sim.puck.vz)
		return
	if u.anim != 0x389 and u.anim != 0x3c1:
		fail("lines-off tap missed the pass-release art (anim %d)" % u.anim)
		return
	print("dump lines-off: tap lob vz %d, no prompt, lines kept" % sim.puck.vz)

## lines off: a long A hold releases quietly (no dump, no prompt, no select)
func _dump_lines_off_hold() -> void:
	var sim := _dump_sim()
	sim.opt_line_changes = false
	var u := _dump_give(sim, 0, -150, 0)
	if u.line_slot <= 0:
		return
	var line0 := sim.teams[0].current_line
	_dump_hold(sim, Sim.DUMP_HOLD + 10)
	if sim.puck_carrier != u.slot or sim.puck.vz != 0:
		fail("lines-off hold lost the puck early")
		return
	_dump_release(sim)
	if sim.puck_carrier != u.slot or sim.puck.vz != 0:
		fail("lines-off hold dumped on release")
		return
	if sim.teams[0].current_line != line0 or _dump_prompt_open(sim, u):
		fail("lines-off hold changed/left lines")
		return
	print("lines-off hold: quiet, puck kept")

## lines off: A without the puck still hooks, never dumps
func _dump_lines_off_hook() -> void:
	var sim := _dump_sim()
	sim.opt_line_changes = false
	var u := _dump_give(sim, 0, -150, 0)
	if u.line_slot <= 0:
		return
	sim.puck_carrier = -1
	sim.puck.set_pos(150, 250)
	_dump_calm(sim, u)
	sim.step(0x48, 8, 0, 0)
	if (u.flags & Entity.F_BUSY) == 0:
		fail("lines-off hook did not engage")
		return
	_dump_release(sim, 2)
	if sim.puck_carrier != -1:
		fail("lines-off hook disturbed the puck")
		return
	print("hook lines-off kept (busy %d)" % u.anim)

## lines off, B/C release machine on: an A press inside a pending B/C gesture
## cancels it (as with lines on) and the A release never dumps afterwards
func _dump_lines_off_chord() -> void:
	var sim := _dump_sim()
	sim.opt_line_changes = false
	sim.opt_shot_hesitation = [true, true]
	sim.opt_pass_hesitation = [true, true]
	var u := _dump_give(sim, 0, -150, 0)
	if u.line_slot <= 0:
		return
	sim.step(0x18, 8, 0, 0)   # B held: pass wind-up arms
	if not sim.bc_active[0]:
		fail("lines-off chord setup did not arm")
		return
	sim.step(0x58, 8, 0, 0)   # A joins: cancellation latches, no dump arm
	if not sim.bc_active[0]:
		fail("lines-off chord lost pending on A press")
		return
	sim.step(0x48, 8, 0, 0)   # release B under A: cancelled, fires nothing
	if sim.puck_carrier != u.slot or sim.shot_in_flight or sim.pass_target != -1:
		fail("lines-off chord fired on B release")
		return
	sim.step(8, 8, 0, 0)      # release A: still nothing (tainted, never armed)
	if sim.puck_carrier != u.slot or sim.puck.vz != 0:
		fail("lines-off chord dumped on A release")
		return
	if sim.shot_in_flight or sim.pass_target != -1:
		fail("lines-off chord fired late")
		return
	print("chord lines-off: cancel kept, A release quiet")

## Auto: a short A tap dumps exactly like lines-off (no prompt can open,
## lines untouched). The AI keeps owning selection; the dump is the only
## outcome of a short press.
func _dump_auto_tap() -> void:
	var sim := _dump_sim()
	sim.opt_line_auto = true
	var u := _dump_give(sim, 0, -150, 0)
	if u.line_slot <= 0:
		return
	var line0 := sim.teams[0].current_line
	sim.step(0x48, 8, 0, 0)   # press: arms, nothing fires, no prompt opens
	if sim.puck_carrier != u.slot or sim.puck.vz != 0:
		fail("auto tap fired on the press")
		return
	if _dump_prompt_open(sim, u):
		fail("auto tap opened a prompt")
		return
	sim.step(8, 8, 0, 0)      # release: the dump launches
	if sim.puck_carrier != -1:
		fail("auto tap did not release the puck (carrier %d)" % sim.puck_carrier)
		return
	if sim.teams[0].current_line != line0:
		fail("auto tap changed lines")
		return
	if sim.puck.vz <= 0:
		fail("auto tap did not lob (vz %d)" % sim.puck.vz)
		return
	if u.anim != 0x389 and u.anim != 0x3c1:
		fail("auto tap missed the pass-release art (anim %d)" % u.anim)
		return
	print("dump auto: tap lob vz %d, no prompt, lines kept" % sim.puck.vz)

## Auto: a long A hold releases quietly (no dump, no prompt, no select).
## The long-A line-change request stays an On-mode action only.
func _dump_auto_hold() -> void:
	var sim := _dump_sim()
	sim.opt_line_auto = true
	var u := _dump_give(sim, 0, -150, 0)
	if u.line_slot <= 0:
		return
	var line0 := sim.teams[0].current_line
	_dump_hold(sim, Sim.DUMP_HOLD + 10)
	if sim.puck_carrier != u.slot or sim.puck.vz != 0:
		fail("auto hold lost the puck early")
		return
	if _dump_prompt_open(sim, u):
		fail("auto hold opened a prompt")
		return
	_dump_release(sim)
	if sim.puck_carrier != u.slot or sim.puck.vz != 0:
		fail("auto hold dumped on release")
		return
	if sim.teams[0].current_line != line0:
		fail("auto hold changed lines")
		return
	# the shared helpers decline Auto directly too (both input routes covered)
	Lines.request_line_change_button(sim, u)
	if _dump_prompt_open(sim, u):
		fail("auto direct prompt request opened")
		return
	if Lines.request_line_change(sim, u, (line0 + 1) % 4):
		fail("auto direct line request accepted")
		return
	print("auto hold: quiet, puck kept, requests declined")

## Directional drop pass (B release with UP/DOWN alone, skating opposite).
## +y is the top of the rink (screen sy = 320 - yi, UP input dir 0 = +y): vy > 0
## moving up drops DOWN (dir 4), vy < 0 drops UP (dir 0). Release-time direction
## decides; press-time direction never drops by itself.
func drop_pass_tests() -> void:
	_drop_up_down()
	_drop_down_up()
	_drop_small_vertical()
	_drop_zero_vertical()
	_drop_same_dir()
	_drop_side_held()
	_drop_no_dir()
	_drop_no_possession()
	_drop_release_decides()
	_drop_press_holds_no_early()
	_drop_hold_then_dir_down()
	_drop_hold_then_dir_up()
	_drop_long_hold_then_dir()
	_drop_hold_horizontal_small()
	_drop_bounce_mid_hold()
	_drop_shove_mid_hold()
	_drop_stopped_facing_travel()
	_drop_fresh_no_travel()
	_drop_travel_down()
	_drop_travel_up()
	_drop_travel_horizontal()
	_drop_solo_settle()
	_drop_normal_kept()
	_drop_clears_carrier()

## fresh live sim for the drop tests (manual goalie off: the B machine stays out).
## Drop pass is a per-team option (off by default since the Team Settings split),
## so these tests switch it on explicitly.
func _drop_sim() -> Sim:
	var sim := _dump_sim(false)
	sim.opt_drop_pass = [true, true]
	return sim

## carrier setup like _dump_give but with explicit velocity (vy sign drives eligibility)
func _drop_give(sim: Sim, x: int, y: int, face: int, vx: int, vy: int) -> Entity:
	var u := _dump_give(sim, x, y, face)
	if u.line_slot <= 0:
		return u
	# the roaming referee is not parked by _dump_give and can skate into the
	# carrier mid-hold (a collide_pair jolt flips vy and voids eligibility);
	# hold him in the far corner for the measurement window
	sim.referee.set_pos(150, 244)
	sim.referee.vx = 0
	sim.referee.vy = 0
	u.vx = vx
	u.vy = vy
	_dump_calm(sim, u)
	sim.puck.vx = 0
	sim.puck.vy = 0
	sim.puck.vz = 0
	sim.puck_carrier = u.slot
	sim.pass_target = -1
	sim.action_pass = false
	sim.action_shot = false
	return u

## B press then release with the given release dir; returns the carrier record
func _drop_press_release(sim: Sim, u: Entity, press: int, release_dir: int) -> Entity:
	sim.step(press, 8, 0, 0)
	sim.step(release_dir, 8, 0, 0)
	return sim.entities[u.slot]

## a drop release leaves the puck AT the blade with launch velocity (never
## teleported): positions are asserted by the trajectory tests below, not here.
## (tolerates the same-step integrate: one friction tick 416->415.)
func _drop_is_drop(sim: Sim, u: Entity, want_dir: int) -> bool:
	if sim.puck_carrier != -1:
		return false
	if sim.pass_target != -1:
		return false
	if sim.puck.vx != 0 or sim.puck.vz != 0:
		return false
	var want_vy := PuckLogic.DROP_SPEED if want_dir == 0 else -PuckLogic.DROP_SPEED
	if absi(sim.puck.vy - want_vy) > 4:
		return false
	if (want_dir == 0) != (sim.puck.vy > 0):
		return false
	if u.anim != 0x389 and u.anim != 0x3c1:
		return false
	if (u.flags & Entity.F_BUSY) == 0 or u.timer_c != 0x10:
		return false
	if sim.puck.timer_c != PuckLogic.DROP_FLIGHT - 1:
		return false   # flight window running (one same-step decay)
	return true

## upward carrier + DOWN only at release drops DOWN, short and behind
func _drop_up_down() -> void:
	var sim := _drop_sim()
	var u := _drop_give(sim, 0, 0, 0, 0, 500)
	if u.line_slot <= 0:
		return
	_drop_press_release(sim, u, 0x18, 4)
	u = sim.entities[u.slot]
	if not _drop_is_drop(sim, u, 4):
		fail("up+DOWN did not drop DOWN (carrier %d vy %d puck %d,%d v %d,%d)" % [sim.puck_carrier, u.vy, sim.puck.xi, sim.puck.yi, sim.puck.vx, sim.puck.vy])
		return
	print("drop up+DOWN: puck %d,%d v %d,%d" % [sim.puck.xi, sim.puck.yi, sim.puck.vx, sim.puck.vy])

## downward carrier + UP only at release drops UP
func _drop_down_up() -> void:
	var sim := _drop_sim()
	var u := _drop_give(sim, 0, 0, 0, 0, -500)
	if u.line_slot <= 0:
		return
	_drop_press_release(sim, u, 0x18, 0)
	u = sim.entities[u.slot]
	if not _drop_is_drop(sim, u, 0):
		fail("down+UP did not drop UP (carrier %d vy %d puck %d,%d v %d,%d)" % [sim.puck_carrier, u.vy, sim.puck.xi, sim.puck.yi, sim.puck.vx, sim.puck.vy])
		return
	print("drop down+UP: puck %d,%d v %d,%d" % [sim.puck.xi, sim.puck.yi, sim.puck.vx, sim.puck.vy])

## mostly-LEFT motion with a small upward component still drops DOWN (sign only)
func _drop_small_vertical() -> void:
	var sim := _drop_sim()
	var u := _drop_give(sim, 0, 0, 0, -1000, 50)
	if u.line_slot <= 0:
		return
	_drop_press_release(sim, u, 0x18, 4)
	u = sim.entities[u.slot]
	if not _drop_is_drop(sim, u, 4):
		fail("small-up+DOWN did not drop (vy %d puck v %d,%d)" % [u.vy, sim.puck.vx, sim.puck.vy])
		return
	if sim.puck.vx != 0:
		fail("drop kept horizontal motion (vx %d)" % sim.puck.vx)
		return
	print("drop small vertical: kept sign, ignored horizontal")

## same horizontal motion with zero vertical velocity never drops (normal pass)
func _drop_zero_vertical() -> void:
	var sim := _drop_sim()
	var u := _drop_give(sim, 0, 0, 0, -1000, 0)
	if u.line_slot <= 0:
		return
	_drop_press_release(sim, u, 0x18, 4)
	u = sim.entities[u.slot]
	if sim.puck_carrier != -1:
		fail("zero-vy DOWN kept the puck")
		return
	if _drop_is_drop(sim, u, 4):
		fail("zero-vy DOWN dropped")
		return
	print("drop zero vertical: normal pass kept")

## same-direction input keeps the normal B behavior (up+UP, down+DOWN)
func _drop_same_dir() -> void:
	var sim := _drop_sim()
	var u := _drop_give(sim, 0, 0, 0, 0, 500)
	if u.line_slot <= 0:
		return
	_drop_press_release(sim, u, 0x18, 0)
	u = sim.entities[u.slot]
	if sim.puck_carrier != -1 and sim.puck_carrier != u.slot:
		pass
	if _drop_is_drop(sim, u, 0) or _drop_is_drop(sim, u, 4):
		fail("up+UP dropped")
		return
	if sim.puck_carrier != -1:
		fail("up+UP did not fire the normal pass")
		return
	sim = _drop_sim()
	u = _drop_give(sim, 0, 0, 4, 0, -500)
	if u.line_slot <= 0:
		return
	_drop_press_release(sim, u, 0x18, 4)
	u = sim.entities[u.slot]
	if _drop_is_drop(sim, u, 0) or _drop_is_drop(sim, u, 4):
		fail("down+DOWN dropped")
		return
	if sim.puck_carrier != -1:
		fail("down+DOWN did not fire the normal pass")
		return
	print("drop same dir: normal B kept")

## LEFT/RIGHT alongside UP/DOWN never drops (diagonals encode as 1/3/5/7)
func _drop_side_held() -> void:
	var sim := _drop_sim()
	var u := _drop_give(sim, 0, 0, 0, 0, 500)
	if u.line_slot <= 0:
		return
	_drop_press_release(sim, u, 0x18, 7)
	u = sim.entities[u.slot]
	if _drop_is_drop(sim, u, 0) or _drop_is_drop(sim, u, 4):
		fail("up+UP-LEFT dropped (dir 7)")
		return
	sim = _drop_sim()
	u = _drop_give(sim, 0, 0, 0, 0, -500)
	if u.line_slot <= 0:
		return
	_drop_press_release(sim, u, 0x18, 1)
	u = sim.entities[u.slot]
	if _drop_is_drop(sim, u, 0) or _drop_is_drop(sim, u, 4):
		fail("down+UP-RIGHT dropped (dir 1)")
		return
	print("drop side held: diagonals kept normal")

## no direction (also the UP+DOWN / LEFT+RIGHT encoding) never drops
func _drop_no_dir() -> void:
	var sim := _drop_sim()
	var u := _drop_give(sim, 0, 0, 0, 0, 500)
	if u.line_slot <= 0:
		return
	_drop_press_release(sim, u, 0x18, 8)
	u = sim.entities[u.slot]
	if _drop_is_drop(sim, u, 0) or _drop_is_drop(sim, u, 4):
		fail("up+none dropped")
		return
	if sim.puck_carrier != -1:
		fail("up+none did not fire the normal pass")
		return
	print("drop no dir: normal B kept")

## B released without possession never drops
func _drop_no_possession() -> void:
	var sim := _drop_sim()
	var u := _drop_give(sim, 0, 0, 0, 0, 500)
	if u.line_slot <= 0:
		return
	sim.puck_carrier = -1
	sim.puck.set_pos(150, 250)
	sim.puck.vx = 0
	sim.puck.vy = 0
	sim.puck.vz = 0
	_dump_calm(sim, u)
	var px := sim.puck.xi
	var py := sim.puck.yi
	sim.step(0x18, 8, 0, 0)
	sim.step(4, 8, 0, 0)
	if sim.puck_carrier == u.slot:
		fail("no-possession B took the puck as a drop")
		return
	u = sim.entities[u.slot]
	if _drop_is_drop(sim, u, 0) or _drop_is_drop(sim, u, 4):
		fail("no-possession B dropped")
		return
	if sim.puck.xi == px and sim.puck.yi == py and sim.puck.vx == 0 and sim.puck.vy == 0:
		pass
	print("drop no possession: no drop")

## release-time direction decides, not the press-time one
func _drop_release_decides() -> void:
	var sim := _drop_sim()
	var u := _drop_give(sim, 0, 0, 0, 0, 500)
	if u.line_slot <= 0:
		return
	sim.step(0x10, 8, 0, 0)   # B+UP pressed
	sim.step(4, 8, 0, 0)      # DOWN at release
	u = sim.entities[u.slot]
	if not _drop_is_drop(sim, u, 4):
		fail("press-UP/release-DOWN did not drop DOWN")
		return
	sim = _drop_sim()
	u = _drop_give(sim, 0, 0, 0, 0, 500)
	if u.line_slot <= 0:
		return
	sim.step(0x14, 8, 0, 0)   # B+DOWN pressed
	sim.step(0, 8, 0, 0)      # UP at release, same way as motion
	u = sim.entities[u.slot]
	if _drop_is_drop(sim, u, 0) or _drop_is_drop(sim, u, 4):
		fail("press-DOWN/release-UP dropped while moving up")
		return
	print("drop release decides: press ignored, release kept")

## holding UP/DOWN while B is pressed never drops by itself
func _drop_press_holds_no_early() -> void:
	var sim := _drop_sim()
	var u := _drop_give(sim, 0, 0, 0, 0, 500)
	if u.line_slot <= 0:
		return
	sim.step(0x14, 8, 0, 0)   # B+DOWN pressed
	if sim.puck_carrier != u.slot:
		fail("B+DOWN press dropped early")
		return
	if not sim.action_pass:
		fail("B+DOWN press did not arm the pass")
		return
	sim.step(8, 8, 0, 0)      # released with no direction
	u = sim.entities[u.slot]
	if _drop_is_drop(sim, u, 0) or _drop_is_drop(sim, u, 4):
		fail("press-DOWN/release-none dropped")
		return
	if sim.puck_carrier != -1:
		fail("press-DOWN/release-none did not fire the normal pass")
		return
	print("drop press holds: no early drop, normal release")

## B press/hold helper for the lifecycle tests: press B, hold it `hold_n` steps
## with no direction, then hold B+`dir` for `dir_n` steps. Fails if the puck leaves
## early (the old bug fired a normal fast pass as soon as the direction appeared).
func _drop_hold_dir(sim: Sim, u: Entity, hold_n: int, dir: int, dir_n: int) -> bool:
	sim.step(0x18, 8, 0, 0)   # B press
	for i in hold_n:
		sim.step(0x18, 8, 0, 0)
		if sim.puck_carrier != u.slot or not sim.action_pass:
			fail("B hold lost the armed pass at hold step %d" % i)
			return false
	var bdir := 0x10 | dir    # B + direction held
	for i in dir_n:
		sim.step(bdir, 8, 0, 0)
		if sim.puck_carrier != u.slot:
			fail("direction %d fired early while B held (step %d)" % [dir, i])
			return false
		if not sim.action_pass:
			fail("B+dir hold disarmed the pass at step %d" % i)
			return false
	return true

## the reported failure: skate down, hold B, press UP while holding, release -> drop UP
func _drop_hold_then_dir_down() -> void:
	var sim := _drop_sim()
	var u := _drop_give(sim, 0, 0, 4, 0, -600)
	if u.line_slot <= 0:
		return
	if not _drop_hold_dir(sim, u, 5, 0, 3):
		return
	sim.step(0, 8, 0, 0)      # B released, UP still held
	u = sim.entities[u.slot]
	if not _drop_is_drop(sim, u, 0):
		fail("hold-B then UP did not drop UP (puck v %d,%d)" % [sim.puck.vx, sim.puck.vy])
		return
	print("drop hold then UP: drop UP after B hold")

## mirror: skate up, hold B, press DOWN while holding, release -> drop DOWN
func _drop_hold_then_dir_up() -> void:
	var sim := _drop_sim()
	var u := _drop_give(sim, 0, 0, 0, 0, 600)
	if u.line_slot <= 0:
		return
	if not _drop_hold_dir(sim, u, 5, 4, 3):
		return
	sim.step(4, 8, 0, 0)      # B released, DOWN still held
	u = sim.entities[u.slot]
	if not _drop_is_drop(sim, u, 4):
		fail("hold-B then DOWN did not drop DOWN (puck v %d,%d)" % [sim.puck.vx, sim.puck.vy])
		return
	print("drop hold then DOWN: drop DOWN after B hold")

## B held for an extended glide (120 steps), then opposite dir, then release
func _drop_long_hold_then_dir() -> void:
	var sim := _drop_sim()
	var u := _drop_give(sim, 0, 0, 4, 0, -800)
	if u.line_slot <= 0:
		return
	if not _drop_hold_dir(sim, u, 120, 0, 3):
		return
	u = sim.entities[u.slot]
	if u.vy >= 0:
		fail("long glide lost downward momentum (vy %d)" % u.vy)
		return
	sim.step(0, 8, 0, 0)
	u = sim.entities[u.slot]
	if not _drop_is_drop(sim, u, 0):
		fail("long B hold then UP did not drop UP (vy %d puck v %d,%d)" % [u.vy, sim.puck.vx, sim.puck.vy])
		return
	print("drop long hold: drop UP after 120-step B glide")

## horizontal-dominant glide through the hold lifecycle still drops on sign alone
func _drop_hold_horizontal_small() -> void:
	var sim := _drop_sim()
	var u := _drop_give(sim, 0, 0, 4, -1000, -60)
	if u.line_slot <= 0:
		return
	if not _drop_hold_dir(sim, u, 5, 0, 3):
		return
	sim.step(0, 8, 0, 0)
	u = sim.entities[u.slot]
	if not _drop_is_drop(sim, u, 0):
		fail("hold-B horizontal/small-down then UP did not drop (puck v %d,%d)" % [sim.puck.vx, sim.puck.vy])
		return
	if sim.puck.vx != 0:
		fail("hold drop kept horizontal motion (vx %d)" % sim.puck.vx)
		return
	print("drop hold horizontal: sign-only drop, no horizontal carry")

## the live-game failure: the unsteerable B-hold glide reaches the boards (or
## takes a jolt) and the release-frame vy flips sign. The gesture's travel
## direction latched at the B press still qualifies the drop, and the opposite
## aim keeps waiting instead of firing a fast pass mid-hold.
func _drop_bounce_mid_hold() -> void:
	var sim := _drop_sim()
	var u := _drop_give(sim, 0, 0, 4, 0, -600)
	if u.line_slot <= 0:
		return
	sim.step(0x18, 8, 0, 0)   # B press latches the downward travel
	if not sim.action_pass:
		fail("bounce test did not arm")
		return
	u = sim.entities[u.slot]
	u.vy = 300                # boards bounce / jolt reverses release-frame vy
	sim.step(0x10, 8, 0, 0)   # UP pressed while B held: must wait, not fire
	u = sim.entities[u.slot]
	if sim.puck_carrier != u.slot or not sim.action_pass:
		fail("post-bounce UP hold fired early")
		return
	sim.step(0, 8, 0, 0)      # B released with UP held
	u = sim.entities[u.slot]
	if not _drop_is_drop(sim, u, 0):
		fail("post-bounce UP release did not drop UP (puck v %d,%d)" % [sim.puck.vx, sim.puck.vy])
		return
	print("drop bounce mid-hold: latched travel drops despite flipped vy")

## pressed B while stationary, shoved into downward motion mid-hold: the
## release-frame velocity qualifies the drop even though the press had none
func _drop_shove_mid_hold() -> void:
	var sim := _drop_sim()
	var u := _drop_give(sim, 0, 0, 4, 0, 0)
	if u.line_slot <= 0:
		return
	sim.step(0x18, 8, 0, 0)   # B press with no travel
	if not sim.action_pass:
		fail("shove test did not arm")
		return
	u = sim.entities[u.slot]
	u.vy = -400               # shoved downward mid-hold
	sim.step(0x10, 8, 0, 0)   # UP pressed while B held: must wait, not fire
	u = sim.entities[u.slot]
	if sim.puck_carrier != u.slot or not sim.action_pass:
		fail("shoved UP hold fired early")
		return
	sim.step(0, 8, 0, 0)
	u = sim.entities[u.slot]
	if not _drop_is_drop(sim, u, 0):
		fail("shoved UP release did not drop UP (puck v %d,%d)" % [sim.puck.vx, sim.puck.vy])
		return
	print("drop shove mid-hold: release-frame travel drops despite still press")

## stopped with zero velocity everywhere, but facing DOWN after real vertical
## travel since the B press: the facing fallback drops opposite it. Both
## velocities read zero, so only facing + travel evidence can qualify this.
func _drop_stopped_facing_travel() -> void:
	var sim := _drop_sim()
	var u := _drop_give(sim, 0, 0, 4, 0, 0)
	if u.line_slot <= 0:
		return
	sim.step(0x18, 8, 0, 0)   # B press while fully stopped (nothing latched)
	if not sim.action_pass:
		fail("facing test did not arm")
		return
	u = sim.entities[u.slot]
	u.vx = 0
	u.vy = 2000               # jolted upward mid-hold (still facing DOWN)
	for i in 12:
		sim.step(0x18, 8, 0, 0)
		if sim.puck_carrier != u.slot:
			fail("facing test lost the puck mid-hold")
			return
	u = sim.entities[u.slot]
	u.vy = 0                  # settled again, integer-displaced upward
	sim.step(0x10, 8, 0, 0)   # UP pressed while B held: must wait, not fire
	u = sim.entities[u.slot]
	if sim.puck_carrier != u.slot or not sim.action_pass:
		fail("stopped UP hold fired early")
		return
	sim.step(0, 8, 0, 0)      # B released with UP held
	u = sim.entities[u.slot]
	if not _drop_is_drop(sim, u, 0):
		fail("stopped UP release did not drop UP (puck v %d,%d)" % [sim.puck.vx, sim.puck.vy])
		return
	print("drop stopped facing: facing+travel drops with zero velocities")

## fresh skater, never moved: facing DOWN with zero velocities and no travel
## since the press must keep normal B behavior (no phantom drop)
func _drop_fresh_no_travel() -> void:
	var sim := _drop_sim()
	var u := _drop_give(sim, 0, 0, 4, 0, 0)
	if u.line_slot <= 0:
		return
	sim.step(0x18, 8, 0, 0)
	if not sim.action_pass:
		fail("fresh test did not arm")
		return
	sim.step(0, 8, 0, 0)      # B released with UP held, never traveled
	u = sim.entities[u.slot]
	if _drop_is_drop(sim, u, 0) or _drop_is_drop(sim, u, 4):
		fail("fresh skater dropped without travel")
		return
	if sim.puck_carrier != -1:
		fail("fresh UP release did not fire the normal pass")
		return
	print("drop fresh no travel: normal B kept")

## bench everyone except keep (plus park the referee): a 1v0 measurement rink
## with no collisions, checks, or pickups from anyone but the carrier
func _drop_bench_others(sim: Sim, keep: int) -> void:
	for i in 12:
		if i == keep:
			continue
		var p := sim.entities[i]
		p.line_slot = -1
		p.set_pos(-150 if i % 2 == 0 else 150, 244)
		p.vx = 0
		p.vy = 0
	sim.referee.set_pos(150, -244)
	sim.referee.vx = 0
	sim.referee.vy = 0

## continuous travel toward DOWN: no teleport at release, tiny monotonic steps,
## settles near DROP_DIST, carrier never reclaims, puck comes to rest
func _drop_travel_down() -> void:
	var sim := _drop_sim()
	var u := _drop_give(sim, 0, 0, 0, 0, 600)
	if u.line_slot <= 0:
		return
	var slot := u.slot
	_drop_bench_others(sim, slot)
	var px := sim.puck.xi
	var py := sim.puck.yi
	sim.step(0x18, 8, 0, 0)
	sim.step(4, 8, 0, 0)      # release DOWN
	u = sim.entities[slot]
	if not _drop_is_drop(sim, u, 4):
		fail("travel setup did not drop DOWN")
		return
	if absi(sim.puck.xi - px) > 2 or absi(sim.puck.yi - py) > 2:
		fail("drop teleported at release (%d,%d -> %d,%d)" % [px, py, sim.puck.xi, sim.puck.yi])
		return
	var rx := sim.puck.xi
	var ry := sim.puck.yi
	var last := ry
	for i in 450:
		sim.step(8, 8, 0, 0)
		if sim.puck_carrier == slot:
			fail("carrier reclaimed the travelling drop at step %d" % i)
			return
		var dy := sim.puck.yi - last
		if dy > 0:
			fail("drop reversed toward UP at step %d" % i)
			return
		if absi(dy) > 1:
			fail("drop jumped %d units at step %d" % [dy, i])
			return
		last = sim.puck.yi
	var travel := ry - last
	if travel < 16 or travel > 28:
		fail("drop settled %d units away, want ~%d" % [travel, PuckLogic.DROP_DIST])
		return
	if absi(sim.puck.vy) > 2 or sim.puck.vx != 0:
		fail("drop never settled (v %d,%d)" % [sim.puck.vx, sim.puck.vy])
		return
	print("drop travel DOWN: continuous, settles %d, rests" % travel)

## mirror toward UP
func _drop_travel_up() -> void:
	var sim := _drop_sim()
	var u := _drop_give(sim, 0, 0, 4, 0, -600)
	if u.line_slot <= 0:
		return
	var slot := u.slot
	_drop_bench_others(sim, slot)
	var px := sim.puck.xi
	var py := sim.puck.yi
	sim.step(0x18, 8, 0, 0)
	sim.step(0, 8, 0, 0)       # release UP
	u = sim.entities[slot]
	if not _drop_is_drop(sim, u, 0):
		fail("travel setup did not drop UP")
		return
	if absi(sim.puck.xi - px) > 2 or absi(sim.puck.yi - py) > 2:
		fail("drop teleported at release (%d,%d -> %d,%d)" % [px, py, sim.puck.xi, sim.puck.yi])
		return
	var rx := sim.puck.xi
	var ry := sim.puck.yi
	var last := ry
	for i in 450:
		sim.step(8, 8, 0, 0)
		if sim.puck_carrier == slot:
			fail("carrier reclaimed the travelling drop at step %d" % i)
			return
		var dy := sim.puck.yi - last
		if dy < 0:
			fail("drop reversed toward DOWN at step %d" % i)
			return
		if absi(dy) > 1:
			fail("drop jumped %d units at step %d" % [dy, i])
			return
		if sim.puck.xi != rx:
			fail("drop drifted horizontally at step %d" % i)
			return
		last = sim.puck.yi
	var travel := last - ry
	if travel < 16 or travel > 28:
		fail("drop settled %d units away, want ~%d" % [travel, PuckLogic.DROP_DIST])
		return
	if absi(sim.puck.vy) > 2 or sim.puck.vx != 0:
		fail("drop never settled (v %d,%d)" % [sim.puck.vx, sim.puck.vy])
		return
	print("drop travel UP: continuous, settles %d, rests" % travel)

## horizontal-dominant drop leaves x alone while y travels and settles
func _drop_travel_horizontal() -> void:
	var sim := _drop_sim()
	var u := _drop_give(sim, 0, 0, 4, -1000, -60)
	if u.line_slot <= 0:
		return
	var slot := u.slot
	_drop_bench_others(sim, slot)
	sim.step(0x18, 8, 0, 0)
	sim.step(0, 8, 0, 0)       # release UP
	u = sim.entities[slot]
	if not _drop_is_drop(sim, u, 0):
		fail("horizontal travel setup did not drop UP")
		return
	var rx := sim.puck.xi
	var ry := sim.puck.yi
	var last := ry
	for i in 450:
		sim.step(8, 8, 0, 0)
		if sim.puck_carrier == slot:
			fail("carrier reclaimed at step %d" % i)
			return
		if sim.puck.xi != rx:
			fail("drop carried horizontal motion at step %d" % i)
			return
		var dy := sim.puck.yi - last
		if dy < 0 or absi(dy) > 1:
			fail("drop moved wrong at step %d" % i)
			return
		last = sim.puck.yi
	var travel := last - ry
	if travel < 16 or travel > 28:
		fail("horizontal drop settled %d, want ~%d" % [travel, PuckLogic.DROP_DIST])
		return
	print("drop travel horizontal: x pinned, y settles %d" % travel)

## stationary 1v0 exclusion timing: arm while gliding slowly, glide to a FULL
## STOP during a long B hold, then release opposite. No reclaim may happen
## while the flight window runs (this pins the exclusion, not the carrier's
## 16-step timer, which expired long before); once it ends, the carrier takes
## the settled puck deliberately, proving no permanent lockout.
func _drop_solo_settle() -> void:
	var sim := _drop_sim()
	var u := _drop_give(sim, 0, 0, 4, 0, -60)
	if u.line_slot <= 0:
		return
	var slot := u.slot
	_drop_bench_others(sim, slot)
	sim.step(0x18, 8, 0, 0)   # B press while gliding (arms travel)
	if not sim.action_pass:
		fail("solo test did not arm")
		return
	for i in 300:
		sim.step(0x18, 8, 0, 0)   # hold B: coasts to a full stop mid-hold
		if sim.puck_carrier != slot or not sim.action_pass:
			fail("solo hold lost the gesture at step %d" % i)
			return
	u = sim.entities[slot]
	if u.vy != 0:
		fail("solo carrier never stopped (vy %d)" % u.vy)
		return
	sim.step(0x10, 8, 0, 0)   # B+UP with zero current vy: must wait, not fire
	sim.step(0x10, 8, 0, 0)
	u = sim.entities[slot]
	if sim.puck_carrier != u.slot or not sim.action_pass:
		fail("stopped UP hold fired early")
		return
	sim.step(0, 8, 0, 0)      # release UP: latched travel qualifies
	u = sim.entities[slot]
	if not _drop_is_drop(sim, u, 0):
		fail("stopped solo release did not drop UP")
		return
	var flight := 0
	while sim.puck.timer_c > 0:
		sim.step(8, 8, 0, 0)
		flight += 1
		if sim.puck_carrier == slot:
			fail("carrier reclaimed during the flight at step %d" % flight)
			return
		if flight > 200:
			fail("flight window never ended")
			return
	if flight < 95 or flight > 110:
		fail("flight lasted %d steps, want ~104" % flight)
		return
	# exclusion expired: park the carrier on the settled puck, it takes it back
	u = sim.entities[slot]
	u.set_pos(sim.puck.xi, sim.puck.yi)
	u.prev_x = 0
	u.prev_y = 0
	u.vx = 0
	u.vy = 0
	u.timer_c = 0
	u.flags &= ~Entity.F_BUSY
	var took := false
	for i in 15:
		sim.step(8, 8, 0, 0)
		if sim.puck_carrier == slot:
			took = true
			break
	if not took:
		fail("carrier could not reacquire after the flight")
		return
	print("drop solo settle: flight %d steps, no reclaim inside, takes after" % flight)

## normal B behavior is unchanged when conditions are not met (receiver pass)
func _drop_normal_kept() -> void:
	var sim := _drop_sim()
	var u := _drop_give(sim, 0, -100, 0, 0, 0)
	if u.line_slot <= 0:
		return
	u.vx = 0
	u.vy = 0
	_dump_calm(sim, u)
	sim.puck.vx = 0
	sim.puck.vy = 0
	sim.puck_carrier = u.slot
	var mate := sim.entities[3 if u.slot != 3 else 2]
	mate.set_pos(0, -40)
	mate.vx = 0
	mate.vy = 0
	_dump_calm(sim, mate)
	sim.step(0x18, 8, 0, 0)
	if not sim.action_pass:
		fail("normal B did not arm")
		return
	sim.step(8, 8, 0, 0)
	if sim.pass_target < 0 or sim.entities[sim.pass_target].state() != Entity.State.PASS_RECEIVER:
		fail("normal B found no receiver")
		return
	if sim.puck.vz > 0xc00:
		fail("normal B lobbed (vz %d)" % sim.puck.vz)
		return
	print("drop normal kept: receiver pass")

## the puck lands behind the carrier, stays out of his immediate reach, collectable
func _drop_clears_carrier() -> void:
	var sim := _drop_sim()
	var u := _drop_give(sim, 0, 0, 0, 0, 500)
	if u.line_slot <= 0:
		return
	var slot := u.slot
	var mate := sim.entities[3 if slot != 3 else 2]
	mate.set_pos(0, -50)
	mate.prev_x = 0
	mate.prev_y = 0
	mate.vx = 0
	mate.vy = 0
	mate.timer_c = 0
	mate.flags &= ~Entity.F_BUSY
	_drop_press_release(sim, u, 0x18, 4)
	u = sim.entities[slot]
	if not _drop_is_drop(sim, u, 4):
		fail("clear test did not drop")
		return
	# the puck starts at the blade (see the travel tests for continuity);
	# the exclusion window keeps the carrier off it while it crawls out
	if sim.puck.zi > 0x10:
		fail("drop unplayably high (zi %d)" % sim.puck.zi)
		return
	var took := -1
	for i in 150:
		sim.step(8, 8, 0, 0)
		if sim.puck_carrier == slot:
			fail("carrier reclaimed the drop at step %d" % i)
			return
		if sim.puck_carrier == mate.slot:
			took = i
			break
	if took < 0:
		fail("trailing teammate could not collect the drop")
		return
	print("drop clears: %d behind, teammate collects at step %d" % [PuckLogic.DROP_DIST, took])

## Directional drop pass inside Shot/Pass Hesitation (opt_shot_hesitation / opt_pass_hesitation, the Team
## Settings "Shot Hesitation" / "Pass Hesitation" stance, NHL_BC_RELEASE=1). B/C gestures arm
## the release-ordered machine instead of the legacy pass; when pass wins the
## final release, the drop takes it first if it qualifies, else the ordinary
## pass. Shot wins and cancellation are untouched, and last-release arbitration
## is byte-identical. Genesis-logical B = 0x10, C = 0x20.
func drop_bc_tests() -> void:
	_drop_bc_down_up()
	_drop_bc_up_down()
	_drop_bc_shot_wins()
	_drop_bc_pass_wins_invalid()
	_drop_bc_1v0()
	_drop_bc_hold_horizontal()
	_drop_bc_sign_flip()
	_drop_bc_disabled()

## fresh live sim with Advanced Shot Logic on for both teams (manual goalie off)
func _drop_bc_sim() -> Sim:
	var sim := Sim.new()
	sim.opt_manual_goalie = [false, false]
	sim.opt_shot_hesitation = [true, true]
	sim.opt_pass_hesitation = [true, true]
	sim.opt_drop_pass = [true, true]
	run_until_play(sim, 1200)
	return sim

## carrier setup with explicit velocity plus cleared B/C gesture state
func _drop_bc_give(sim: Sim, x: int, y: int, face: int, vx: int, vy: int) -> Entity:
	var u := _dump_give(sim, x, y, face)
	if u.line_slot <= 0:
		return u
	sim.referee.set_pos(150, 244)
	sim.referee.vx = 0
	sim.referee.vy = 0
	u.vx = vx
	u.vy = vy
	_dump_calm(sim, u)
	sim.action_pass = false
	sim.action_shot = false
	sim.bc_active = [false, false]
	sim.bc_last = [Sim.BC_NONE, Sim.BC_NONE]
	sim.bc_cancel = [false, false]
	sim.bc_slot = [-1, -1]
	sim.pending_dir = 8
	sim.shot_power = 0xf
	sim.pass_target = -1
	sim.puck.set_pos(x, y)
	sim.puck.vx = 0
	sim.puck.vy = 0
	sim.puck.vz = 0
	sim.puck_carrier = u.slot
	return u

## B press, hold, B+dir hold, release with dir: nothing may fire before release
func _drop_bc_hold(sim: Sim, u: Entity, hold_n: int, dir: int, dir_n: int) -> bool:
	var bdir := 0x10 | dir
	sim.step(0x18, 8, 0, 0)
	if not sim.bc_active[0] or sim.puck_carrier != u.slot:
		fail("bc B press did not arm cleanly")
		return false
	for i in hold_n:
		sim.step(0x18, 8, 0, 0)
		if sim.puck_carrier != u.slot or not sim.bc_active[0]:
			fail("bc B hold lost the gesture at hold step %d" % i)
			return false
	for i in dir_n:
		sim.step(bdir, 8, 0, 0)
		if sim.puck_carrier != u.slot or not sim.bc_active[0]:
			fail("bc dir %d fired early at step %d" % [dir, i])
			return false
	return true

## the reported failure, in bc mode: skate down, hold B, UP, release -> drop UP
func _drop_bc_down_up() -> void:
	var sim := _drop_bc_sim()
	var u := _drop_bc_give(sim, 0, 0, 4, 0, -600)
	if u.line_slot <= 0:
		return
	if not _drop_bc_hold(sim, u, 5, 0, 3):
		return
	sim.step(0, 8, 0, 0)
	u = sim.entities[u.slot]
	if not _drop_is_drop(sim, u, 0):
		fail("bc down+UP did not drop UP (puck v %d,%d shot %s)" % [sim.puck.vx, sim.puck.vy, str(sim.shot_in_flight)])
		return
	if sim.shot_in_flight or sim.bc_active[0]:
		fail("bc drop left shot/bc state behind")
		return
	print("drop bc down+UP: drop UP on pass-wins release")

## mirror: skate up, hold B, DOWN, release -> drop DOWN
func _drop_bc_up_down() -> void:
	var sim := _drop_bc_sim()
	var u := _drop_bc_give(sim, 0, 0, 0, 0, 600)
	if u.line_slot <= 0:
		return
	if not _drop_bc_hold(sim, u, 5, 4, 3):
		return
	sim.step(4, 8, 0, 0)
	u = sim.entities[u.slot]
	if not _drop_is_drop(sim, u, 4):
		fail("bc up+DOWN did not drop DOWN (puck v %d,%d)" % [sim.puck.vx, sim.puck.vy])
		return
	print("drop bc up+DOWN: drop DOWN on pass-wins release")

## shot wins the arbitration even with UP held and downward travel: ordinary shot
func _drop_bc_shot_wins() -> void:
	var sim := _drop_bc_sim()
	var u := _drop_bc_give(sim, 0, 0, 4, 0, -600)
	if u.line_slot <= 0:
		return
	sim.step(0x20, 8, 0, 0)   # C+UP press: arms the gesture
	sim.step(0x30, 8, 0, 0)   # B+C+UP: both held
	sim.step(0x20, 8, 0, 0)   # release B (C held): silent, candidate PASS
	if sim.puck_carrier != u.slot or sim.shot_in_flight:
		fail("bc B release fired early")
		return
	sim.step(0, 8, 0, 0)      # release C: C released last, shot wins
	u = sim.entities[u.slot]
	if not sim.shot_in_flight or sim.last_shooter != u.slot:
		fail("bc final C release did not shoot")
		return
	if _drop_is_drop(sim, u, 0) or _drop_is_drop(sim, u, 4):
		fail("bc shot win dropped instead")
		return
	print("drop bc shot wins: ordinary shot, no drop")

## pass wins (C released before B) but same-way input: ordinary pass, no drop
func _drop_bc_pass_wins_invalid() -> void:
	var sim := _drop_bc_sim()
	var u := _drop_bc_give(sim, 0, 0, 0, 0, 600)
	if u.line_slot <= 0:
		return
	sim.step(0x20, 8, 0, 0)   # C+UP press
	sim.step(0x30, 8, 0, 0)   # B+C+UP
	sim.step(0x10, 8, 0, 0)   # release C (B held): silent, candidate SHOT
	if sim.puck_carrier != u.slot or sim.shot_in_flight:
		fail("bc C release fired early")
		return
	sim.step(0, 8, 0, 0)      # release B: B released last, pass wins
	u = sim.entities[u.slot]
	if sim.puck_carrier != -1:
		fail("bc final B release did not pass")
		return
	if _drop_is_drop(sim, u, 0) or _drop_is_drop(sim, u, 4):
		fail("bc same-way pass win dropped")
		return
	if absi(sim.puck.vy) <= 0x1000:
		fail("bc pass win was not an ordinary fast pass (vy %d)" % sim.puck.vy)
		return
	if sim.bc_active[0]:
		fail("bc pass win left the gesture armed")
		return
	print("drop bc pass wins invalid: ordinary fast pass, no drop")

## 1v0: every other skater benched, referee parked: the drop needs no receiver
func _drop_bc_1v0() -> void:
	var sim := _drop_bc_sim()
	var u := _drop_bc_give(sim, 0, 0, 4, 0, -600)
	if u.line_slot <= 0:
		return
	var slot := u.slot
	for i in 12:
		if i != slot:
			sim.entities[i].line_slot = -1
	if not _drop_bc_hold(sim, u, 5, 0, 3):
		return
	sim.step(0, 8, 0, 0)
	u = sim.entities[slot]
	if not _drop_is_drop(sim, u, 0):
		fail("bc 1v0 did not drop UP (puck v %d,%d)" % [sim.puck.vx, sim.puck.vy])
		return
	for i in 150:
		sim.step(8, 8, 0, 0)
		if sim.puck_carrier == slot:
			fail("bc 1v0 carrier reclaimed at step %d" % i)
			return
	print("drop bc 1v0: drop UP with nobody to receive")

## horizontal-dominant movement through a bc hold still drops on sign alone
func _drop_bc_hold_horizontal() -> void:
	var sim := _drop_bc_sim()
	var u := _drop_bc_give(sim, 0, 0, 4, -1000, -60)
	if u.line_slot <= 0:
		return
	if not _drop_bc_hold(sim, u, 5, 0, 3):
		return
	sim.step(0, 8, 0, 0)
	u = sim.entities[u.slot]
	if not _drop_is_drop(sim, u, 0):
		fail("bc horizontal/small-down then UP did not drop (puck v %d,%d)" % [sim.puck.vx, sim.puck.vy])
		return
	if sim.puck.vx != 0:
		fail("bc hold drop kept horizontal motion (vx %d)" % sim.puck.vx)
		return
	print("drop bc horizontal: sign-only drop, no horizontal carry")

## latched travel survives a mid-hold sign flip in bc mode too
func _drop_bc_sign_flip() -> void:
	var sim := _drop_bc_sim()
	var u := _drop_bc_give(sim, 0, 0, 4, 0, -600)
	if u.line_slot <= 0:
		return
	sim.step(0x18, 8, 0, 0)
	if not sim.bc_active[0]:
		fail("bc sign-flip test did not arm")
		return
	u = sim.entities[u.slot]
	u.vy = 300                # bounce/jolt reverses release-frame vy mid-hold
	sim.step(0x10, 8, 0, 0)
	sim.step(0x10, 8, 0, 0)
	u = sim.entities[u.slot]
	if sim.puck_carrier != u.slot or not sim.bc_active[0]:
		fail("bc flipped UP hold fired early")
		return
	sim.step(0, 8, 0, 0)
	u = sim.entities[u.slot]
	if not _drop_is_drop(sim, u, 0):
		fail("bc flipped UP release did not drop UP (puck v %d,%d)" % [sim.puck.vx, sim.puck.vy])
		return
	print("drop bc sign flip: latched travel drops despite flipped vy")

## Advanced Shot Logic off: B arms the legacy pass, never the bc machine
func _drop_bc_disabled() -> void:
	var sim := _drop_sim()
	if sim.bc_release_on(0):
		fail("legacy sim has bc on")
		return
	var u := _drop_give(sim, 0, 0, 4, 0, -600)
	if u.line_slot <= 0:
		return
	sim.step(0x18, 8, 0, 0)
	if not sim.action_pass or sim.bc_active[0]:
		fail("legacy B press did not arm the legacy pass")
		return
	sim.step(0, 8, 0, 0)
	u = sim.entities[u.slot]
	if not _drop_is_drop(sim, u, 0):
		fail("legacy down+UP release did not drop UP")
		return
	print("drop bc disabled: legacy B behavior unchanged")
