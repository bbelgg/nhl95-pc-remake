extends "res://tests/TestSuite.gd"
## Settings that meet each other on the ice: hesitation with the drop pass, fewer skaters with
## penalties, the highlight of another game with every injury setting, the bigger goalie with a
## carrier; two users on one team; and a period length asked for in the middle of a match.

const SimDigest := preload("res://sim/SimDigest.gd")

# --------------------------------------------------------------------------------------------
# hesitation x drop pass
# --------------------------------------------------------------------------------------------

## user 1 carries the puck up the ice at (0, -100); team mates and the referee are out of the way
func _carrier(shot_hes: bool, pass_hes: bool, drop: bool) -> Array:
	var sim := _dump_sim(false)
	sim.opt_shot_hesitation = [shot_hes, false]
	sim.opt_pass_hesitation = [pass_hes, false]
	sim.opt_drop_pass = [drop, false]
	var u := _dump_give(sim, 0, -100, 0)
	sim.referee.set_pos(150, 244)
	u.vy = 0x1000
	sim.pending_dir = 8
	return [sim, u]

## B held, then pulled down against the way he skates, then released: a drop pass when that is on,
## otherwise a pass; either way the puck leaves him. [shot hesitation, pass hesitation, drop pass,
## the pass goes at the pull already (as the original's), without waiting for the release]
const DROP_CASES := [
	[false, false, false, true],
	[false, false, true, false],
	[false, true, false, false],
	[false, true, true, false],
	[true, false, false, true],
	[true, false, true, false],
	[true, true, false, false],
	[true, true, true, false],
]

func hesitation_drop_tests() -> void:
	for c in DROP_CASES:
		var made := _carrier(c[0], c[1], c[2])
		var sim: Sim = made[0]
		var u: Entity = made[1]
		for i in 4:
			sim.step(0x18, 8, 0, 0)
		if sim.puck_carrier != u.slot:
			fail("combination %s: the puck went at the press" % str(c))
			continue
		sim.step(0x14, 8, 0, 0)
		if (sim.puck_carrier != u.slot) != c[3]:
			fail("combination %s: at the pull the carrier is %d" % [str(c), sim.puck_carrier])
			continue
		sim.step(0x14, 8, 0, 0)
		sim.step(4, 8, 0, 0)
		if sim.puck_carrier == u.slot:
			fail("combination %s: the pass was swallowed" % str(c))
		elif (sim.drop_exclude == u.slot) != c[2]:
			fail("combination %s: drop pass %s" % [str(c), str(sim.drop_exclude == u.slot)])
	print("combinations: hesitation and drop pass, %d cases" % DROP_CASES.size())

# --------------------------------------------------------------------------------------------
# two users
# --------------------------------------------------------------------------------------------

## Whatever team the users are on, each has his own held buttons; the goalie's mode is the team's.
## [user 1's team, user 2's team] (1 home, 2 away)
func two_user_tests() -> void:
	for teams in [[1, 1], [2, 2], [1, 2], [2, 1]]:
		var sim := Sim.new()
		sim.user1_team = teams[0]
		sim.user2_team = teams[1]
		sim.opt_manual_goalie = [true, true]
		sim.assign_users()
		run_until_play(sim, 1200)
		for i in 600:
			if not sim.play_stopped and sim.puck_carrier not in [sim.user1_slot, sim.user2_slot] \
					and sim.user1_slot >= 0 and sim.user2_slot >= 0 \
					and not (sim.entities[sim.user1_slot].flags & Entity.F_BUSY) \
					and not (sim.entities[sim.user2_slot].flags & Entity.F_BUSY):
				break
			sim.step(8, 8, 0, 0)
		_dump_park(sim, -1, -150, -244)
		sim.puck_carrier = -1
		sim.puck.set_pos(100, 100)
		sim.release_held()
		for i in 5:
			sim.step(8, 0x18, 0, 0)     # only user 2 holds B
		if sim.b_hold != [0, 5] or sim.b_slot != [-1, sim.user2_slot]:
			fail("users on %s: user 2's held B is %s of %s" % [str(teams), str(sim.b_hold), str(sim.b_slot)])
			continue
		for i in Sim.MANUAL_GOALIE_HOLD:
			sim.step(8, 0x18, 0, 0)
		var t: int = teams[1] - 1
		if sim.user2_slot != sim.teams[t].goalie_slot or sim.user1_slot == sim.user2_slot:
			fail("users on %s: user 2 did not get his goalie (%d, %d)" % [str(teams), sim.user1_slot, sim.user2_slot])
			continue
		sim.assist_manual(t)
		sim.goalie_mode[1 - t] = Sim.GOALIE_ASSISTED
		var g := sim.entities[sim.user2_slot]
		g.vx = 0
		g.set_pos(0, g.yi)
		for i in 20:
			sim.step(8, 2, 0, 0)
		if sim.skate_dir[1] != 2 or sim.skate_hold[1] < 19 or sim.skate_hold[0] != 0 \
				or g.xi <= 0:
			fail("users on %s: user 2's goalie at %d, held %s %s" % [str(teams), g.xi, str(sim.skate_dir), str(sim.skate_hold)])
	print("combinations: two users on the same and on different teams")

## a match saved before the held buttons were kept by user: they count as let go
func old_save_tests() -> void:
	var a := _dump_sim(true)
	a.b_hold = [9, 0]
	a.b_slot = [3, -1]
	a.bc_active = [true, false]
	var d := SaveGame.capture_match(a)
	var b := Sim.new()
	SaveGame.restore_match(b, bytes_to_var(var_to_bytes(d)))
	if b.b_hold != [9, 0] or not b.bc_active[0]:
		fail("a saved match lost the held buttons")
	d.erase("held_by_user")
	var c := Sim.new()
	SaveGame.restore_match(c, bytes_to_var(var_to_bytes(d)))
	if c.b_hold != [0, 0] or c.b_slot != [-1, -1] or c.bc_active != [false, false] or c.clock_seconds != a.clock_seconds:
		fail("an older saved match: held %s of %s" % [str(c.b_hold), str(c.b_slot)])
	print("combinations: an older saved match starts with nothing held")

# --------------------------------------------------------------------------------------------
# fewer skaters x penalties
# --------------------------------------------------------------------------------------------

## [skaters chosen, players in the box, skaters on the ice, after one of them has served his]
## With 5 it is the original's (a third penalty waits, and the first one served brings a man back).
const BOX_CASES := [
	[5, 1, 4, 5], [5, 2, 3, 4], [5, 3, 3, 4],
	[4, 1, 3, 4], [4, 2, 3, 3], [4, 3, 3, 3],
	[3, 1, 3, 3], [3, 2, 3, 3],
	[2, 1, 2, 2], [1, 1, 1, 1], [0, 1, 0, 0],
]

func _on_ice(sim: Sim, t: int) -> int:
	var n := 0
	for i in 6:
		if sim.entities[t * 6 + i].line_slot >= 0:
			n += 1
	return n

func box_strength_tests() -> void:
	for c in BOX_CASES:
		for t in 2:
			var sim := Sim.new()
			sim.team_skaters = [5, 5]
			sim.team_skaters[t] = c[0]
			sim.new_game()
			run_until_play(sim, 1200)
			var team := sim.teams[t]
			var bench := []
			for r in range(0x18, -1, -1):
				if team.entity_of[r] < 0 and bench.size() < c[1]:
					team.entity_of[r] = 100
					bench.append(r)
			sim.box_count[t] = bench.size()
			MatchSetup.reset_bench_slots(sim)
			if team.skaters_on_ice - 1 != c[2] or sim.teams[1 - t].skaters_on_ice != 6:
				fail("skaters %s team %d: %d play, the others %d" % [str(c), t, team.skaters_on_ice - 1,
					sim.teams[1 - t].skaters_on_ice - 1])
				continue
			team.entity_of[bench[0]] = 0
			Rules.release_from_box(sim, team, bench[0])
			if team.skaters_on_ice - 1 != c[3] or _on_ice(sim, t) > c[0] + 1:
				fail("skaters %s team %d: %d play after a penalty is served (%d on the ice)" % [str(c), t,
					team.skaters_on_ice - 1, _on_ice(sim, t)])
			if team.entity_of[bench[0]] == 0:
				fail("skaters %s team %d: the served player is nowhere" % [str(c), t])
	print("combinations: fewer skaters and penalties, %d cases for both teams" % BOX_CASES.size())

## whole matches with a call every few seconds, served in eight: no team ever has more men than were chosen, nor
## fewer than the rule leaves it
func box_match_tests() -> void:
	for chosen in [[5, 5], [4, 5], [3, 4], [2, 3], [1, 5]]:
		var sim := Sim.new()
		sim.team_skaters = chosen.duplicate()
		sim.seed = 0x1995 + chosen[0]
		sim.set_period_length(120)
		sim.new_game()
		var calls := 0
		var worst := ""
		var served := 0
		var boxed_before := 0
		for i in 16000:
			if i % 500 == 499 and not sim.play_stopped:
				var e := sim.entities[(calls * 7) % 12]
				if e.line_slot > 0:
					Rules.queue_infraction(sim, e, Rules.INF_TRIPPING)
				calls += 1
			sim.step(8, 8, 0, 0)
			var boxed := 0
			for t in 2:
				var team := sim.teams[t]
				for r in 28:
					if team.entity_of[r] <= 0:
						continue
					boxed += 1
					if (team.entity_of[r] & 0x2000) == 0 and (team.entity_of[r] & 0xfff) > 8:
						team.entity_of[r] = (team.entity_of[r] & ~0xfff) | 8
				var men: int = sim.teams[t].skaters_on_ice
				var full: int = sim.dressed_total(t)
				if (men > full or men < mini(full, 4)) and worst == "":
					worst = "team %d has %d of %d at step %d" % [t, men - 1, chosen[t], i]
			if boxed < boxed_before:
				served += 1
			boxed_before = boxed
			if sim.finished:
				break
		if worst != "":
			fail("skaters %s with penalties: %s" % [str(chosen), worst])
		if served < 2:
			fail("skaters %s: only %d penalties were served (%d calls)" % [str(chosen), served, calls])
	print("combinations: five matches full of penalties keep the chosen skaters")

# --------------------------------------------------------------------------------------------
# highlight x injury setting
# --------------------------------------------------------------------------------------------

func highlight_injury_tests() -> void:
	for mode in LeagueSetup.INJURY_OPTIONS.size():
		var sim := Sim.new()
		sim.opt_injuries = mode != 0
		sim.injury_mode = mode
		sim.injury_proneness = LeagueSetup.injury_prone_level(mode)
		run_until_play(sim, 1200)
		var saved := Highlight.begin(sim, [null, null], [1, 0], 2)
		if sim.injury_mode != 0 or sim.opt_injuries:
			fail("injury setting %d: men are hurt in the highlight" % mode)
		for i in 50:
			sim.run_sim_step(8, 8)
		Highlight.end(sim, saved)
		if sim.injury_mode != mode or sim.injury_proneness != LeagueSetup.injury_prone_level(mode) \
				or sim.opt_injuries != (mode != 0):
			fail("injury setting %d is %d (level %d) after a highlight" % [mode, sim.injury_mode, sim.injury_proneness])
	print("combinations: every injury setting outlives a highlight")

# --------------------------------------------------------------------------------------------
# goalie envelope x a carrier
# --------------------------------------------------------------------------------------------

## a carrier who skates into the goalie loses the puck with every size of goalie
func envelope_carrier_tests() -> void:
	for size in [[0, 0], [16, 6], [32, 8]]:
		var sim := Sim.new()
		run_until_play(sim, 1200)
		sim.goalie_envelope_lateral = size[0]
		sim.goalie_envelope_depth = size[1]
		var goalie := sim.entities[sim.teams[0].goalie_slot]
		goalie.flags &= ~(Entity.F_ARRIVED | Entity.F_BUSY)
		goalie.timer_c = 0
		goalie.timer_d = 0
		goalie.anim = 0
		var c := sim.entities[7]
		sim.puck.set_pos(goalie.xi + 7, goalie.yi)   # (over 6 away: no stick check, his body)
		sim.puck.z = 0
		sim.puck_carrier = c.slot
		PuckLogic.puck_player_interaction(sim, sim.puck, goalie.slot)
		if sim.puck_carrier == c.slot:
			fail("goalie envelope %s: the carrier skates through the goalie" % str(size))
	print("combinations: a carrier loses the puck to a goalie of any size")

# --------------------------------------------------------------------------------------------
# the period length of the pause menu
# --------------------------------------------------------------------------------------------

func _next_period(sim: Sim) -> void:
	var now := sim.period_num
	for i in 40000:
		if sim.period_num != now and sim.clock_seconds > 0 or sim.finished:
			return
		sim.step(8, 8, 0, 0)
		if sim.intermission_held:
			sim.intermission_pending = false
			sim.end_intermission()

func period_length_tests() -> void:
	for index in MatchSettings.PERIOD_SECONDS.size():
		var sim := Sim.new()
		sim.set_period_length(30)
		sim.new_game()
		run_until_play(sim, 1200)
		var clock := sim.clock_seconds
		sim.request_period_length(index)
		if sim.clock_seconds != clock or sim.period_length != 30 or MatchSetup.period_length(sim) != 30:
			fail("period length %d: the period being played changed" % index)
		# through a saved match
		var kept := Sim.new()
		SaveGame.restore_match(kept, bytes_to_var(var_to_bytes(SaveGame.capture_match(sim))))
		for s in [sim, kept]:
			_next_period(s)
			if s.period_num != 2 or s.period_length != MatchSettings.PERIOD_SECONDS[index]:
				fail("period length %d: period %d has %d s" % [index, s.period_num, s.period_length])
			if s.period_length_next != -1:
				fail("period length %d is still waiting" % index)
	# asked twice: the last one counts; an index out of range is brought into it
	var twice := Sim.new()
	twice.request_period_length(2)
	twice.request_period_length(99)
	twice.take_period_length()
	if MatchSetup.period_length(twice) != 1200:
		fail("period length asked twice: %d s" % MatchSetup.period_length(twice))
	# nothing asked: nothing changes, not even the digest
	var a := Sim.new()
	var before := SimDigest.of(a)
	a.take_period_length()
	if SimDigest.of(a) != before:
		fail("a period length nobody asked for changed the match")
	print("combinations: the period length asked for counts from the next period, saved or not")
