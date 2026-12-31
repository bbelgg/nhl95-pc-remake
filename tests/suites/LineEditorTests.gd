extends "res://tests/TestSuite.gd"
## LineEditorTests: split out of the former single-file tests/run_tests.gd.
## The runner (tests/run_tests.gd) calls the entry points in the original order.

## the front menu's line editor: attributes, the line list, substitution, options,
## independent per-team state
func front_lineedit_tests() -> void:
	_le_attr_order()
	_le_rows_values()
	_le_elig_cands()
	_le_substitute()
	_le_multiunit_kept()
	_le_no_scratched_and_active()
	_le_forward_not_on_defence()
	_le_defence_not_on_forward()
	_le_special_flex()
	_le_scratch_row_sub()
	_le_assign_dressed_additive()
	_le_assign_scratched_empty()
	_le_alscher_case()
	_le_ingame_state()
	_le_invalid_untouched()
	_le_options_ops()
	_le_nav()
	_le_routing_sub()
	_le_options_persist()
	_le_apply_start()

func _le_fake_ed() -> ExLineEdit:
	var ed := ExLineEdit.new(0)
	ed.load_team(7, _le_fake_info(), _le_fake_lt())
	return ed

## sorted roster indices referenced anywhere (active slots + scratch tail)
func _le_ref_set(lt: PackedByteArray) -> Array:
	var seen := {}
	for s in 0x30:
		var r := int(lt[s]) if s < lt.size() else 100
		if r >= 0 and r < 28:
			seen[r] = true
	var out := seen.keys()
	out.sort()
	return out

## true when no roster index is both dressed (active slot) and scratched (tail)
func _le_partition_ok(lt: PackedByteArray) -> bool:
	var active := {}
	for s in 0x28:
		var r := int(lt[s]) if s < lt.size() else 100
		if r >= 0 and r < 28:
			active[r] = true
	for k in 8:
		var i := 0x28 + k
		var r := int(lt[i]) if i < lt.size() else 100
		if r >= 0 and r < 28 and active.has(r):
			return false
	return true

## true when roster index r sits in the scratch tail
func _le_tail_has(lt: PackedByteArray, r: int) -> bool:
	for k in 8:
		var i := 0x28 + k
		if (int(lt[i]) if i < lt.size() else 100) == r:
			return true
	return false

## first active slot holding r, or -1
func _le_active_slot(lt: PackedByteArray, r: int) -> int:
	for s in 0x28:
		if (int(lt[s]) if s < lt.size() else 100) == r:
			return s
	return -1

## attribute order, wrapping, hidden default, selector text, conversions
func _le_attr_order() -> void:
	var ed := _le_fake_ed()
	if ed.attr != 0 or ed.selector_text() != "edit lines - hidden":
		fail("lineedit initial state")
		return
	var labels := []
	for a in ExLineEdit.ATTRS:
		labels.append(str((a as Dictionary)["label"]))
	if labels != ["hidden", "shoots", "speed", "agility", "weight", "shot power", "checking",
			"stick handling", "accuracy", "passing", "offensive awareness", "defensive awareness",
			"aggressiveness", "endurance", "shoot/pass bias", "faceoffs"]:
		fail("lineedit attribute order %s" % str(labels))
		return
	ed.cycle_attr(1)
	if ed.attr != 1 or ed.selector_text() != "edit lines - shoots":
		fail("lineedit cycle to shoots")
		return
	ed.cycle_attr(-1)
	if ed.attr != 0:
		fail("lineedit cycle back to hidden")
		return
	ed.cycle_attr(-1)
	if ed.attr != ExLineEdit.ATTRS.size() - 1 or ed.attr_label() != "faceoffs":
		fail("lineedit wrap to faceoffs")
		return
	ed.cycle_attr(1)
	if ed.attr != 0:
		fail("lineedit wrap to hidden")
		return
	if ExLineEdit.rating_text(1) != "30" or ExLineEdit.rating_text(15) != "100" \
			or ExLineEdit.rating_text(-1) != "-" or ExLineEdit.shoots_text(0) != "R" \
			or ExLineEdit.shoots_text(1) != "L":
		fail("lineedit rating conversions")
		return
	print("lineedit attributes: order, wrap, hidden default, conversions ok")

## category order, assigned positions, value mapping (incl. shoots/faceoffs/gaps)
func _le_rows_values() -> void:
	var ed := _le_fake_ed()
	ed.attr = 2   # speed -> att[1]
	var rows := ed.build_rows()
	var heads := []
	for d in rows:
		if str((d as Dictionary)["kind"]) == "head":
			heads.append(int((d as Dictionary)["cat"]))
	if heads != [0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, -1]:
		fail("lineedit category order %s" % str(heads))
		return
	# F1 slots carry structural LW/C/RW with jersey numbers and converted values
	var got := {}
	for d in rows:
		var dd: Dictionary = d
		if str(dd["kind"]) != "row":
			continue
		var key := "%d:%d" % [int(dd["cat"]), int(dd["slot"])]
		got[key] = [int(dd["roster"])]
	for k in [["0:0", 1], ["0:1", 0], ["0:2", 2], ["4:12", 3], ["4:13", 4], ["11:36", 25]]:
		if int(got.get(k[0], [-1])[0]) != k[1]:
			fail("lineedit assignment %s" % k[0])
			return
	if ExLineEdit.slot_pos(ed.info, 0, 0, 1) != "LW" or ExLineEdit.slot_pos(ed.info, 0, 1, 0) != "C" \
			or ExLineEdit.slot_pos(ed.info, 0, 2, 2) != "RW" \
			or ExLineEdit.slot_pos(ed.info, 4, 12, 3) != "LD" \
			or ExLineEdit.slot_pos(ed.info, 4, 13, 4) != "RD" \
			or ExLineEdit.slot_pos(ed.info, 11, 36, 25) != "G":
		fail("lineedit slot positions")
		return
	if ExLineEdit.attr_value(ed.info, 0, 1) != "30":
		fail("lineedit speed value")
		return
	if ExLineEdit.attr_value(ed.info, 0, -2) != "R":
		fail("lineedit shoots value")
		return
	ed.attr = 15
	if ExLineEdit.attr_value(ed.info, 0, 19) != "100":
		fail("lineedit faceoffs value")
		return
	if ExLineEdit.attr_value(ed.info, 25, 19) != "-":
		fail("lineedit goalie faceoffs gap not dashed")
		return
	if ExLineEdit.attr_value(ed.info, 100, 1) != "-":
		fail("lineedit empty slot not dashed")
		return
	print("lineedit rows: categories, positions, values incl. shoots/faceoffs ok")

## eligibility per category (forwards/D/PP/PK/goalies/extra) incl. scratches
func _le_elig_cands() -> void:
	var ed := _le_fake_ed()
	if not ExLineEdit.slot_fits("C", 0) or ExLineEdit.slot_fits("D", 0) \
			or not ExLineEdit.slot_fits("D", 12) or ExLineEdit.slot_fits("C", 12) \
			or not ExLineEdit.slot_fits("G", 36) or ExLineEdit.slot_fits("C", 36) \
			or not ExLineEdit.slot_fits("D", 18) or ExLineEdit.slot_fits("G", 18) \
			or not ExLineEdit.slot_fits("C", 38) or ExLineEdit.slot_fits("G", 38):
		fail("lineedit slot fits")
		return
	var fw := ed.candidates(1)   # F1 centre: fitting C/L/R only, no D/G
	if fw != [0, 1, 2, 5, 6]:
		fail("lineedit forward candidates %s" % str(fw))
		return
	var dg := ed.candidates(36)   # net: goalies only
	if dg != [25, 26]:
		fail("lineedit goalie candidates %s" % str(dg))
		return
	var pp := ed.candidates(18)   # special teams: any skater, never goalies
	if pp.has(25) or not pp.has(3):
		fail("lineedit PP candidates %s" % str(pp))
		return
	print("lineedit eligibility: positions, goalies, scratches ok")

## substitution: dressed assignments are additive; scratches replace globally
func _le_substitute() -> void:
	var ed := _le_fake_ed()
	var rows := ed.build_rows()
	var flat := -1
	for i in rows.size():
		var d: Dictionary = rows[i]
		if str(d.get("kind", "")) == "row" and int(d.get("slot", -1)) == 1:
			flat = i
			break
	if flat < 0 or not ed.begin_sub(rows, flat):
		fail("lineedit sub entry")
		return
	if ed.mode != "sub" or ed.sub_target != flat:
		fail("lineedit sub state")
		return
	# the referenced player set must be preserved for these edits
	var before := _le_ref_set(ed.lt)
	# operation A: dressed r5 (F2 LW slot 3) into F1 C slot 1. r0 loses slot 1
	# but stays dressed on PP1 (slot 18); r5 keeps his F2 assignment.
	if ed.substitute(1, 5) != 1:
		fail("lineedit dressed assignment refused")
		return
	if int(ed.lt[1]) != 5 or int(ed.lt[3]) != 5 or int(ed.lt[18]) != 0:
		fail("lineedit dressed assignment wrong %s" % str(ed.lt))
		return
	if _le_tail_has(ed.lt, 0) or _le_tail_has(ed.lt, 5):
		fail("lineedit dressed assignment scratched someone")
		return
	# operation B: scratched r6 into F1 RW slot 2. r2 also plays PP1 (slot 20),
	# so every occurrence is replaced and r2 joins the scratch tail.
	if ed.substitute(2, 6) != 2:
		fail("lineedit scratched replacement refused")
		return
	if int(ed.lt[2]) != 6 or int(ed.lt[20]) != 6:
		fail("lineedit scratched replacement wrong %s" % str(ed.lt))
		return
	if not _le_tail_has(ed.lt, 2) or _le_tail_has(ed.lt, 6):
		fail("lineedit scratched replacement tail wrong")
		return
	if _le_ref_set(ed.lt) != before:
		fail("lineedit referenced set changed")
		return
	if not _le_partition_ok(ed.lt):
		fail("lineedit dressed/scratched overlap")
		return
	# invalid: wrong position, unknown roster, out-of-range slot
	if ed.substitute(1, 3) >= 0 or ed.substitute(1, 27) >= 0 or ed.substitute(99, 5) >= 0:
		fail("lineedit invalid sub accepted")
		return
	ed.cancel_sub()
	if ed.mode != "normal":
		fail("lineedit cancel state")
		return
	print("lineedit substitution: additive dressed, global scratched, integrity ok")

## a dressed multi-unit candidate keeps every existing assignment when added
func _le_multiunit_kept() -> void:
	var ed := _le_fake_ed()
	var before := _le_ref_set(ed.lt)
	# r3 (D1 slot 12 + PP1 slot 21) into the empty D2 LD slot 14
	if ed.substitute(14, 3) != 14:
		fail("lineedit multiunit assignment refused")
		return
	if int(ed.lt[14]) != 3 or int(ed.lt[12]) != 3 or int(ed.lt[21]) != 3:
		fail("lineedit multiunit assignment wrong %s" % str(ed.lt))
		return
	if _le_ref_set(ed.lt) != before or not _le_partition_ok(ed.lt):
		fail("lineedit multiunit assignment broke the model")
		return
	print("lineedit multiunit: additive assignment keeps other units ok")

## a displaced player is never both dressed and scratched
func _le_no_scratched_and_active() -> void:
	# scratched r6 replaces multi-unit r2 (slot 2 + PP1 20): r2 is scratched,
	# r6 takes both slots and leaves the tail.
	var ed := _le_fake_ed()
	if ed.substitute(2, 6) != 2:
		fail("lineedit multiunit scratched replacement refused")
		return
	if not _le_tail_has(ed.lt, 2) or _le_active_slot(ed.lt, 2) >= 0:
		fail("lineedit multiunit displaced both dressed and scratched")
		return
	if int(ed.lt[2]) != 6 or int(ed.lt[20]) != 6 or _le_tail_has(ed.lt, 6):
		fail("lineedit multiunit replacement wrong %s" % str(ed.lt))
		return
	if not _le_partition_ok(ed.lt):
		fail("lineedit multiunit displaced overlap")
		return
	# single-unit displaced (r0 only at slot 1 once PP1 is cleared): joins the tail
	var lt := _le_fake_lt()
	lt[18] = 100
	var ed2 := ExLineEdit.new(0)
	ed2.load_team(7, _le_fake_info(), lt)
	if ed2.substitute(1, 6) != 1:
		fail("lineedit single-unit scratched replacement refused")
		return
	if int(ed2.lt[1]) != 6 or not _le_tail_has(ed2.lt, 0) or _le_active_slot(ed2.lt, 0) >= 0:
		fail("lineedit single-unit displaced not scratched")
		return
	if not _le_partition_ok(ed2.lt):
		fail("lineedit single-unit displaced overlap")
		return
	print("lineedit displacement: scratched replacement partitions correctly ok")

## a dressed defenceman can be added to a special slot without displacing a
## forward into defence (Necas/Pastrnak): additive assignment only
func _le_forward_not_on_defence() -> void:
	var ed := _le_fake_ed()
	# slot 18 (PP1) holds r0 (C); candidate r3 (D) lives on D1 (slot 12)
	if ed.substitute(18, 3) != 18:
		fail("lineedit defence assignment on PP refused")
		return
	if int(ed.lt[18]) != 3:
		fail("lineedit defence assignment on PP wrong")
		return
	# r0 lost PP1 but is still the F1 centre (slot 1), never moved to defence
	if int(ed.lt[1]) != 0 or _le_active_slot(ed.lt, 0) != 1:
		fail("lineedit displaced forward moved")
		return
	for s in range(0x0c, 0x12):
		var r := int(ed.lt[s])
		if r >= 0 and r < 28:
			var p: Database.Player = ed.info.player(r)
			if p != null and p.position != "D":
				fail("lineedit forward on defence slot %d" % s)
				return
	print("lineedit Necas/Pastrnak: additive PP assignment keeps forward off defence ok")

## a dressed forward can be added to a special slot without displacing a
## defenceman into a forward slot: additive assignment only
func _le_defence_not_on_forward() -> void:
	var ed := _le_fake_ed()
	# slot 21 (PP1) holds r3 (D); candidate r5 (C) lives on F2 (slot 3)
	if ed.substitute(21, 5) != 21:
		fail("lineedit forward assignment on PP refused")
		return
	if int(ed.lt[21]) != 5:
		fail("lineedit forward assignment on PP wrong")
		return
	# r3 lost PP1 but is still on D1 (slot 12), never moved to a forward slot
	if int(ed.lt[12]) != 3 or _le_active_slot(ed.lt, 3) != 12:
		fail("lineedit displaced defenceman moved")
		return
	print("lineedit defence kept off forward slots ok")

## special teams still accept forwards and defencemen (no over-restriction)
func _le_special_flex() -> void:
	if not ExLineEdit.slot_fits("C", 28) or not ExLineEdit.slot_fits("D", 28):
		fail("lineedit special slot rejects a skater")
		return
	if ExLineEdit.slot_fits("G", 28):
		fail("lineedit special slot accepts a goalie")
		return
	# forward into a PP slot (displaces a forward)
	var ed := _le_fake_ed()
	if ed.substitute(20, 5) != 20 or int(ed.lt[20]) != 5:
		fail("lineedit forward rejected on the power play")
		return
	# defenceman into a PP slot (displaces a defenceman); r4 keeps D1 RD
	var ed2 := _le_fake_ed()
	if ed2.substitute(21, 4) != 21 or int(ed2.lt[21]) != 4 or int(ed2.lt[13]) != 4:
		fail("lineedit defence rejected on the power play")
		return
	print("lineedit special teams: forwards and defence accepted ok")

## a scratch row opens substitution and can dress a same-class player
func _le_scratch_row_sub() -> void:
	var ed := _le_fake_ed()
	var rows := ed.build_rows()
	var flat := -1
	for i in rows.size():
		var d: Dictionary = rows[i]
		if str(d.get("kind", "")) == "row" and int(d.get("slot", -1)) < 0:
			flat = i
			break
	if flat < 0:
		fail("lineedit scratch row missing")
		return
	if not ed.begin_sub(rows, flat) or ed.mode != "sub":
		fail("lineedit scratch row cannot be selected")
		return
	if ed.sub_slot != -1 or ed.sub_roster != 6:
		fail("lineedit scratch target wrong")
		return
	var cands := ed.sub_candidates()
	if not cands.has(5) or cands.has(3) or cands.has(25):
		fail("lineedit scratch candidates wrong %s" % str(cands))
		return
	if ed.apply_sub(5) != 3:
		fail("lineedit scratch substitution refused")
		return
	if int(ed.lt[3]) != 6 or not _le_tail_has(ed.lt, 5) or _le_tail_has(ed.lt, 6):
		fail("lineedit scratch substitution wrong %s" % str(ed.lt))
		return
	ed.end_sub()
	if ed.mode != "normal" or ed.sub_roster != -1:
		fail("lineedit scratch sub did not end")
		return
	print("lineedit scratch row: substitution dresses the scratch ok")

## dressed assignments are additive: the incoming player keeps his other units,
## the displaced player stays dressed, and assignments are unlimited
func _le_assign_dressed_additive() -> void:
	var lt := _le_fake_lt()
	lt[3] = 100    # r5 only on FL4 C below
	lt[9] = 1      # r1 on FL4 LW
	lt[10] = 5     # r5 on FL4 C (single unit)
	lt[32] = 1     # r1 also on PK2
	var ed := ExLineEdit.new(0)
	ed.load_team(7, _le_fake_info(), lt)
	# r1 (PK2 + FL4 LW) into FL4 C: additive, r5 loses his only slot
	if ed.substitute(10, 1) != 10:
		fail("lineedit dressed additive assignment refused")
		return
	if int(ed.lt[10]) != 1 or int(ed.lt[9]) != 1 or int(ed.lt[32]) != 1:
		fail("lineedit dressed additive assignment wrong %s" % str(ed.lt))
		return
	if int(ed.lt[0]) != 1 or int(ed.lt[19]) != 1:
		fail("lineedit incoming lost his other units")
		return
	if _le_active_slot(ed.lt, 5) >= 0 or _le_tail_has(ed.lt, 5):
		fail("lineedit displaced dressed player was moved or scratched")
		return
	if int(ed.lt[18]) != 0 or int(ed.lt[12]) != 3 or int(ed.lt[21]) != 3:
		fail("lineedit additive assignment broke other units")
		return
	# same player can fill every forward role on the line (no uniqueness limit)
	if ed.substitute(11, 1) != 11 or int(ed.lt[11]) != 1:
		fail("lineedit second forward role refused")
		return
	if int(ed.lt[9]) != 1 or int(ed.lt[10]) != 1 or int(ed.lt[11]) != 1:
		fail("lineedit LW/C/RW assignments not additive")
		return
	if not _le_partition_ok(ed.lt):
		fail("lineedit additive assignment overlap")
		return
	print("lineedit additive: PK2/FL4 keeps units, displaced stays dressed, unlimited ok")

## a scratched player assigned to an empty slot leaves the tail, adds no scratch
func _le_assign_scratched_empty() -> void:
	var lt := _le_fake_lt()
	lt[13] = 100
	lt[22] = 100
	lt[0x28] = 4
	var ed := ExLineEdit.new(0)
	ed.load_team(7, _le_fake_info(), lt)
	if ed.substitute(14, 4) != 14:
		fail("lineedit scratched empty assignment refused")
		return
	if int(ed.lt[14]) != 4 or _le_tail_has(ed.lt, 4) or not ed.scratch_list().is_empty():
		fail("lineedit scratched empty assignment wrong %s" % str(ed.lt))
		return
	if not _le_partition_ok(ed.lt):
		fail("lineedit scratched empty assignment overlap")
		return
	print("lineedit scratched empty: tail cleared, no new scratch ok")

## the Alscher case: a scratched D replaces every unit of a multi-unit D and
## the displaced D becomes the scratch
func _le_alscher_case() -> void:
	var lt := _le_fake_lt()
	lt[13] = 100   # r4 scratched only
	lt[22] = 100
	lt[32] = 3     # r3 (D) also kills penalties on PK2 (multi-unit)
	lt[0x28] = 4   # r4 scratched
	lt[0x29] = 100
	var ed := ExLineEdit.new(0)
	ed.load_team(7, _le_fake_info(), lt)
	if ed.substitute(32, 4) != 32:
		fail("lineedit Alscher substitution refused")
		return
	if int(ed.lt[32]) != 4 or int(ed.lt[12]) != 4 or int(ed.lt[21]) != 4:
		fail("lineedit Alscher global replacement wrong %s" % str(ed.lt))
		return
	if not _le_tail_has(ed.lt, 3) or _le_tail_has(ed.lt, 4):
		fail("lineedit Alscher scratch status wrong")
		return
	if _le_active_slot(ed.lt, 3) >= 0:
		fail("lineedit Alscher displaced player still active")
		return
	if not _le_partition_ok(ed.lt):
		fail("lineedit Alscher partition broken")
		return
	print("lineedit Alscher: scratched D replaces every unit and scratches the displaced D ok")

## the in-game editor marks dressed players dressed even when a stale tail names them
func _le_ingame_state() -> void:
	var lt := _le_fake_lt()
	lt[0x29] = 2   # r2 is dressed (slot 2 + PP1 20) but also in the tail
	var st := PackedByteArray()
	st.resize(28)
	st.fill(3)
	LineStates.apply_scratches(st, lt, [2, 6])
	if st[2] != 3:
		fail("lineedit in-game: dressed player marked scratched")
		return
	if st[6] != 2:
		fail("lineedit in-game: genuine scratch not marked")
		return
	if LineStates.is_scratched(st, 2) or not LineStates.is_scratched(st, 6):
		fail("lineedit in-game: scratch predicate wrong")
		return
	if not LineStates.dressed_rosters(lt).has(2):
		fail("lineedit in-game: dressed roster set wrong")
		return
	# a dressed reserve (no active slot, not in the tail) stays state 3
	var rlt := _le_fake_lt()
	rlt[3] = 100
	rlt[0x28] = 100
	var rst := PackedByteArray()
	rst.resize(28)
	rst.fill(3)
	LineStates.apply_scratches(rst, rlt, [])
	if rst[5] != 3 or rst[6] != 3:
		fail("lineedit in-game: dressed reserve marked scratched")
		return
	print("lineedit in-game: dressed players and reserves stay movable ok")

## invalid substitutions leave the table byte-for-byte unchanged
func _le_invalid_untouched() -> void:
	var ed := _le_fake_ed()
	var before := ed.lt.duplicate()
	# scratched forward r6 fits the PP slot but cannot replace r3's D1 slot:
	# cross-class global replacement is refused before any mutation
	if ed.substitute(21, 6) >= 0 or ed.lt != before:
		fail("lineedit cross-class scratch replacement not atomic")
		return
	var bad := [ed.substitute(1, 3), ed.substitute(12, 5), ed.substitute(1, 25),
		ed.substitute(36, 5), ed.substitute(1, 27), ed.substitute(99, 5)]
	for v in bad:
		if int(v) >= 0:
			fail("lineedit invalid substitution accepted")
			return
	if ed.lt != before:
		fail("lineedit invalid substitution changed the table")
		return
	if ed.apply_sub(5) >= 0:
		fail("lineedit apply without a target accepted")
		return
	print("lineedit invalid: table unchanged ok")

## options table ops: original restore, default replace (pure parts)
func _le_options_ops() -> void:
	var ed := _le_fake_ed()
	if ed.options != -1 or ExLineEdit.OPTIONS != ["Use Original Lines", "Use Default Lines", "Save As Default Lines"]:
		fail("lineedit options list")
		return
	ed.lt[1] = 5
	ed.lt = ed.original.duplicate()
	if int(ed.lt[1]) != 0:
		fail("lineedit use-original")
		return
	var deflt := PackedByteArray()
	deflt.resize(0x30)
	deflt.fill(100)
	deflt[1] = 6
	ed.lt = deflt.duplicate()
	if int(ed.lt[1]) != 6:
		fail("lineedit use-default")
		return
	print("lineedit options: original/default table ops ok")

## editor harness: a front menu with injected editor state, on the Edit lines page of the side
func _le_harness(side: int) -> FrontMenu:
	var fm := FrontMenu.new(null)
	fm.ex = {"teams": [[7, "A"], [8, "B"]],
		"home": {"controller": "CPU", "goalie": 0, "bc": 0, "team_pos": 0},
		"away": {"controller": "CPU", "goalie": 0, "bc": 0, "team_pos": 1}}
	fm.rebuild_columns()
	var ed := ExLineEdit.new(side)
	ed.load_team(7 if side == 0 else 8, _le_fake_info(), _le_fake_lt())
	fm.le[side] = ed
	fm.locker = LockerRoom.new(fm)
	fm.locker._open_lines(side)
	return fm

## the cursor stops on every player and on no header, and stays at both ends; left and right cycle
## the attribute in place, never to the hidden one
func _le_nav() -> void:
	var fm := _le_harness(0)
	var ed: ExLineEdit = fm.le[0]
	var rows := ed.build_rows()
	var players := ed.selectable(rows)
	if ed.attr != 1 or ed.cursor != players[0]:
		fail("lineedit does not open on the first player")
		return
	var seen := [ed.cursor]
	for i in 80:
		var was := ed.cursor
		fm.locker._lines_input("south")
		if ed.cursor == was:
			break
		seen.append(ed.cursor)
	if seen != players:
		fail("lineedit DOWN stopped at %s, the players are %s" % [seen, players])
		return
	for i in players.size() + 1:
		fm.locker._lines_input("north")
	if ed.cursor != players[0]:
		fail("lineedit UP did not end at the first player")
		return
	fm.locker._lines_input("south")
	var keep := ed.cursor
	var attrs := []
	for i in ExLineEdit.ATTRS.size() - 1:
		attrs.append(ed.attr)
		fm.locker._lines_input("east")
	if attrs != range(1, ExLineEdit.ATTRS.size()) or ed.attr != 1 or ed.cursor != keep:
		fail("lineedit RIGHT went through the attributes %s, cursor %d -> %d" % [attrs, keep, ed.cursor])
		return
	fm.locker._lines_input("west")
	if ed.attr != ExLineEdit.ATTRS.size() - 1 or ed.cursor != keep:
		fail("lineedit LEFT did not wrap to the last attribute")
		return
	print("lineedit nav: cursor, ends, attr cycle ok")

## the flat row of an assignment slot, -1 without one
func _le_row_of(ed: ExLineEdit, slot: int) -> int:
	var rows := ed.build_rows()
	for i in rows.size():
		var d: Dictionary = rows[i]
		if str(d.get("kind", "")) == "row" and int(d.get("slot", -2)) == slot:
			return i
	return -1

## substitution confirm/cancel through the routing layer, per-team independence
func _le_routing_sub() -> void:
	var fm := _le_harness(0)
	var ed: ExLineEdit = fm.le[0]
	var flat := _le_row_of(ed, 1)
	if flat < 0:
		fail("lineedit setup: no slot-1 row")
		return
	# the other team has a state of its own
	var away := ExLineEdit.new(1)
	away.load_team(8, _le_fake_info(), _le_fake_lt())
	away.attr = 5
	away.cursor = 2
	fm.le[1] = away
	var away_lt := away.lt.duplicate()
	ed.cursor = flat
	fm.locker._lines_input("confirm")
	if ed.mode != "sub" or ed.sub_target != flat:
		fail("lineedit confirm did not enter substitution")
		return
	# back cancels and restores the saved state (cursor and attribute)
	var sattr := ed.attr
	fm.locker._lines_input("east")
	fm.locker._lines_input("south")
	if ed.attr == sattr or ed.sub_cursor != 1:
		fail("lineedit candidates: attribute or cursor did not move")
		return
	fm.locker._lines_input("escape")
	if ed.mode != "normal" or ed.cursor != flat or ed.attr != sattr or fm.locker.page != "lines":
		fail("lineedit cancel failed")
		return
	# confirm adds r5 to slot 1 and lands the cursor on the edited slot
	fm.locker._lines_input("confirm")
	var td: Dictionary = ed.build_rows()[ed.sub_target]
	var cands := ed.candidates(int(td.get("slot", -1)))
	var want := cands.find(5)
	if want < 0:
		fail("lineedit candidate r5 missing")
		return
	ed.sub_cursor = want
	fm.locker._lines_input("confirm")
	if ed.mode != "normal" or int(ed.lt[1]) != 5:
		fail("lineedit routing confirm failed")
		return
	if ed.cursor != _le_row_of(ed, 1):
		fail("lineedit cursor not on the edited assignment")
		return
	if away.attr != 5 or away.cursor != 2 or away.mode != "normal" or away.lt != away_lt:
		fail("lineedit leaked across teams")
		return
	Session.line_override.erase(0)
	Session.scratches.erase(0)
	print("lineedit routing: substitute, cancel, confirm, independence ok")

## options open/move/choose/cancel; Session write-through for match start
func _le_options_persist() -> void:
	var keep_lines := Session.line_override.duplicate(true)
	var keep_scr := Session.scratches.duplicate(true)
	var fm := _le_harness(0)
	var ed: ExLineEdit = fm.le[0]
	fm.locker._lines_input("special")
	if ed.options != 0:
		fail("lineedit options did not open")
		return
	fm.locker._lines_input("south")
	if ed.options != 1:
		fail("lineedit options did not move")
		return
	fm.locker._lines_input("escape")
	if ed.options >= 0 or fm.locker.page != "lines":
		fail("lineedit options cancel failed")
		return
	ed.lt[1] = 5
	fm.locker._lines_input("special")
	if ed.options != 0:
		fail("lineedit options reopen failed")
		return
	fm.locker._lines_input("confirm")
	if ed.options >= 0 or int(ed.lt[1]) != 0:
		fail("lineedit Use Original Lines failed")
		return
	if not (Session.line_override.get(0, PackedByteArray()) == ed.lt):
		fail("lineedit options did not write the session override")
		return
	Session.line_override = keep_lines
	Session.scratches = keep_scr
	print("lineedit options: open, move, choose, cancel, persist ok")

## match-start lineup application: both teams' live edits reach the session
## and the match data, untouched lineups keep working, no file is written
func _le_apply_start() -> void:
	var keep_lines := Session.line_override.duplicate(true)
	var keep_scr := Session.scratches.duplicate(true)
	var data_path := "user://data/teams.db"
	var file_had := FileAccess.file_exists(data_path)
	var file_before := FileAccess.get_file_as_bytes(data_path) if file_had else PackedByteArray()
	var fm := _le_harness(0)
	var home: ExLineEdit = fm.le[0]
	var away := ExLineEdit.new(1)
	away.load_team(8, _le_fake_info(), _le_fake_lt())
	fm.le[1] = away
	# home edit through the routing layer (substitution commits at once)
	var flat := _le_row_of(home, 1)
	if flat < 0:
		fail("lineedit apply setup: no slot-1 row")
		Session.line_override = keep_lines
		Session.scratches = keep_scr
		return
	home.cursor = flat
	fm.locker._lines_input("confirm")
	if home.mode != "sub":
		fail("lineedit apply setup: no substitution")
		Session.line_override = keep_lines
		Session.scratches = keep_scr
		return
	var td: Dictionary = home.build_rows()[home.sub_target]
	var want := home.candidates(int(td.get("slot", -1))).find(5)
	home.sub_cursor = want
	fm.locker._lines_input("confirm")
	if int(home.lt[1]) != 5:
		fail("lineedit apply setup: home substitution lost")
		Session.line_override = keep_lines
		Session.scratches = keep_scr
		return
	# away edit straight into the working table (uncommitted until match start)
	if away.substitute(2, 6) != 2 or int(away.lt[2]) != 6:
		fail("lineedit apply setup: away substitution lost")
		Session.line_override = keep_lines
		Session.scratches = keep_scr
		return
	# the team-change clear of match start wipes the session ...
	Session.line_override.clear()
	Session.scratches.clear()
	# ... but applying the live editor state brings both teams' edits back
	fm.lines_ed.apply_current_lines()
	if int((Session.line_override.get(0, PackedByteArray()) as PackedByteArray)[1]) != 5:
		fail("lineedit apply lost the home substitution")
		Session.line_override = keep_lines
		Session.scratches = keep_scr
		return
	if int((Session.line_override.get(1, PackedByteArray()) as PackedByteArray)[2]) != 6:
		fail("lineedit apply lost the away substitution")
		Session.line_override = keep_lines
		Session.scratches = keep_scr
		return
	if (Session.scratches.get(0, []) as Array) != [6] or (Session.scratches.get(1, []) as Array) != [2]:
		fail("lineedit apply scratches %s" % str(Session.scratches))
		Session.line_override = keep_lines
		Session.scratches = keep_scr
		return
	# the assignments reach the match data the way the gameplay layer reads it
	# (Main._load_assets: override tables onto the team records)
	var ti := [_le_fake_info(), _le_fake_info()]
	for side in 2:
		(ti[side] as Database.TeamInfo).line_table = \
			(Session.line_override[side] as PackedByteArray).duplicate()
	var sim := Sim.new()
	sim.teams[0].info = ti[0]
	sim.teams[1].info = ti[1]
	if int(Lines.line_table(sim.teams[0])[1]) != 5 \
			or int(Lines.line_table(sim.teams[1])[2]) != 6:
		fail("lineedit apply did not reach the match line tables")
		Session.line_override = keep_lines
		Session.scratches = keep_scr
		return
	# starting without edits keeps the existing lineups
	var plain := _le_fake_lt()
	home.lt = plain.duplicate()
	away.lt = plain.duplicate()
	Session.line_override.clear()
	Session.scratches.clear()
	fm.lines_ed.apply_current_lines()
	if (Session.line_override.get(0, PackedByteArray()) as PackedByteArray) != plain \
			or (Session.line_override.get(1, PackedByteArray()) as PackedByteArray) != plain:
		fail("lineedit apply changed unedited lineups")
		Session.line_override = keep_lines
		Session.scratches = keep_scr
		return
	# Use Original Lines before starting still produces the original assignments
	home.lt[1] = 5
	home.options = 0
	fm.lines_ed._le_options_choose(home)
	Session.line_override.clear()
	Session.scratches.clear()
	fm.lines_ed.apply_current_lines()
	if int((Session.line_override.get(0, PackedByteArray()) as PackedByteArray)[1]) != 0:
		fail("lineedit apply after Use Original Lines wrong")
		Session.line_override = keep_lines
		Session.scratches = keep_scr
		return
	# match-start application never writes the default-line files
	var file_has := FileAccess.file_exists(data_path)
	var file_after := FileAccess.get_file_as_bytes(data_path) if file_has else PackedByteArray()
	if file_has != file_had or file_after != file_before:
		fail("lineedit apply wrote the default-line files")
		Session.line_override = keep_lines
		Session.scratches = keep_scr
		return
	Session.line_override = keep_lines
	Session.scratches = keep_scr
	print("lineedit apply: both teams, untouched, original, match data, no save ok")

## Shared line presets (LinePresets): the save/original/default semantics both
## the Exhibition and the in-game editors run on, persisted per team on disk
func linepreset_tests() -> void:
	_lp_begin()
	_lp_roundtrip()
	_lp_overwrite()
	_lp_teams_independent()
	_lp_both_editors()
	_lp_restart()
	_lp_missing_malformed()
	_lp_outdated()
	_lp_use_these_lines()
	_lp_no_teamsdb_write()
	_lp_end()

## scratch defaults file for the preset tests (the real user data untouched)
func _lp_path() -> String:
	return "user://line_defaults_test.cfg"

func _lp_wipe() -> void:
	var d := DirAccess.open("user://")
	if d != null and d.file_exists("line_defaults_test.cfg"):
		d.remove("line_defaults_test.cfg")

func _lp_begin() -> void:
	LinePresets.path_override = _lp_path()
	_lp_wipe()

func _lp_end() -> void:
	_lp_wipe()
	LinePresets.path_override = ""

func _lp_keep_session() -> Array:
	return [Session.line_override.duplicate(true), Session.scratches.duplicate(true)]

func _lp_restore_session(keep: Array) -> void:
	Session.line_override = keep[0]
	Session.scratches = keep[1]

## save a swapped formation, restore the original, reload the default: the
## saved swap returns exactly, through the real Exhibition option path and
## the shared model the in-game editor reads
func _lp_roundtrip() -> void:
	var keep := _lp_keep_session()
	var fm := _le_harness(0)
	var ed: ExLineEdit = fm.le[0]
	ed.lt[0] = 0
	ed.lt[1] = 1
	var want := ed.lt.duplicate()
	ed.options = 2
	fm.lines_ed._le_options_choose(ed)
	if not LinePresets.has_default(7):
		fail("linepreset save missing")
		_lp_restore_session(keep)
		return
	# saving must not alter the original formation
	if int(ed.original[0]) != 1 or int(ed.original[1]) != 0:
		fail("linepreset save altered the original")
		_lp_restore_session(keep)
		return
	# Use Original Lines restores the pristine formation at once, even
	# immediately after saving a different default, without touching the save
	ed.options = 0
	fm.lines_ed._le_options_choose(ed)
	if int(ed.lt[0]) != 1 or int(ed.lt[1]) != 0:
		fail("linepreset use-original did not restore the original")
		_lp_restore_session(keep)
		return
	if not LinePresets.has_default(7):
		fail("linepreset use-original clobbered the default")
		_lp_restore_session(keep)
		return
	# Use Default Lines restores the exact saved swap at once
	ed.options = 1
	fm.lines_ed._le_options_choose(ed)
	if ed.lt != want:
		fail("linepreset use-default did not restore the saved swap")
		_lp_restore_session(keep)
		return
	_lp_restore_session(keep)
	print("linepreset: save, original, default round-trip ok")

## saving a second formation replaces the previous default of that team
func _lp_overwrite() -> void:
	var info := _le_fake_info()
	var orig := _le_fake_lt()
	var first := orig.duplicate()
	first[0] = 0
	first[1] = 1
	if not LinePresets.save_default(7, first, info):
		fail("linepreset first save refused")
		return
	var second := orig.duplicate()
	second[12] = 4
	second[13] = 3
	if not LinePresets.save_default(7, second, info):
		fail("linepreset second save refused")
		return
	var d := LinePresets.load_default(7, info, orig)
	if d != second:
		fail("linepreset overwrite did not replace the default")
		return
	print("linepreset: overwrite replaces the default ok")

## defaults of two teams are independent
func _lp_teams_independent() -> void:
	var info7 := _le_fake_info()
	var info8 := _le_fake_info()
	var orig := _le_fake_lt()
	var swap7 := orig.duplicate()
	swap7[0] = 0
	swap7[1] = 1
	var swap8 := orig.duplicate()
	swap8[12] = 4
	swap8[13] = 3
	if not LinePresets.save_default(7, swap7, info7) or not LinePresets.save_default(8, swap8, info8):
		fail("linepreset per-team save refused")
		return
	if LinePresets.load_default(7, info7, orig) != swap7:
		fail("linepreset team 7 default wrong")
		return
	if LinePresets.load_default(8, info8, orig) != swap8:
		fail("linepreset team 8 default wrong")
		return
	# overwriting one team leaves the other alone
	var swap7b := orig.duplicate()
	swap7b[2] = 6
	if not LinePresets.save_default(7, swap7b, info7):
		fail("linepreset team 7 re-save refused")
		return
	if LinePresets.load_default(8, info8, orig) != swap8:
		fail("linepreset team 8 default moved")
		return
	print("linepreset: per-team independence ok")

## both editors share the saved formation: saved in one, loaded in the other
func _lp_both_editors() -> void:
	var keep := _lp_keep_session()
	# save through the in-game option wiring (PauseMenu._n_edit_option_choose)
	var ged := InGameEdit.new(0)
	ged.load_team(7, _le_fake_info(), _le_fake_lt(), {}, _le_fake_lt())
	ged.lt[2] = 6
	var want := ged.lt.duplicate()
	var msg := ged.run_option(2, PackedByteArray(),
		func(lt: PackedByteArray) -> bool: return LinePresets.save_default(7, lt, ged.info))
	if msg != "saved":
		fail("linepreset in-game save refused")
		_lp_restore_session(keep)
		return
	# load through the Exhibition option path
	var fm := _le_harness(0)
	var ed: ExLineEdit = fm.le[0]
	ed.options = 1
	fm.lines_ed._le_options_choose(ed)
	if ed.lt != want:
		fail("linepreset exhibition did not load the in-game save")
		_lp_restore_session(keep)
		return
	# and back: save through Exhibition, load through the in-game wiring
	ed.lt[0] = 0
	ed.lt[1] = 1
	want = ed.lt.duplicate()
	ed.options = 2
	fm.lines_ed._le_options_choose(ed)
	var ged2 := InGameEdit.new(0)
	ged2.load_team(7, _le_fake_info(), _le_fake_lt(), {}, _le_fake_lt())
	var d := LinePresets.load_default(7, ged2.info, ged2.original)
	if ged2.run_option(1, d) != "default" or ged2.lt != want:
		fail("linepreset in-game did not load the exhibition save")
		_lp_restore_session(keep)
		return
	_lp_restore_session(keep)
	print("linepreset: both editors share the saved formation ok")

## a saved formation survives a simulated restart: a fresh model (new team
## info objects) reloads the exact table from disk
func _lp_restart() -> void:
	var info := _le_fake_info()
	var want := _le_fake_lt()
	want[0] = 0
	want[1] = 1
	want[12] = 4
	want[13] = 3
	if not LinePresets.save_default(7, want, info):
		fail("linepreset restart save refused")
		return
	if not FileAccess.file_exists(_lp_path()):
		fail("linepreset save did not reach disk")
		return
	var fresh := _le_fake_info()
	var d := LinePresets.load_default(7, fresh, _le_fake_lt())
	if d != want:
		fail("linepreset restart did not restore the saved formation")
		return
	print("linepreset: disk persistence across restarts ok")

## missing and malformed defaults refuse safely in both editors: the working
## table is left untouched, never silently substituted
func _lp_missing_malformed() -> void:
	_lp_wipe()
	var keep := _lp_keep_session()
	var info := _le_fake_info()
	if LinePresets.has_default(7):
		fail("linepreset phantom default")
		_lp_restore_session(keep)
		return
	if not LinePresets.load_default(7, info, _le_fake_lt()).is_empty():
		fail("linepreset missing default loaded")
		_lp_restore_session(keep)
		return
	# in-game refusal keeps the working table
	var ged := InGameEdit.new(0)
	ged.load_team(7, info, _le_fake_lt(), {}, _le_fake_lt())
	var snap := ged.lt.duplicate()
	if ged.run_option(1, PackedByteArray()) != "refused" or ged.lt != snap:
		fail("linepreset in-game missing default not refused")
		_lp_restore_session(keep)
		return
	# exhibition refusal keeps the working table and the session override
	var fm := _le_harness(0)
	var ed: ExLineEdit = fm.le[0]
	var esnap := ed.lt.duplicate()
	var override_before: PackedByteArray = Session.line_override.get(0, PackedByteArray())
	ed.options = 1
	fm.lines_ed._le_options_choose(ed)
	if ed.lt != esnap:
		fail("linepreset exhibition missing default changed the table")
		_lp_restore_session(keep)
		return
	if (Session.line_override.get(0, PackedByteArray()) as PackedByteArray) != override_before:
		fail("linepreset exhibition missing default committed")
		_lp_restore_session(keep)
		return
	# malformed entries (short arrays, out-of-range slots) refuse as missing
	var cfg := ConfigFile.new()
	cfg.set_value("team_7", "slots", [1, 2])
	cfg.set_value("team_7", "names", ["a", "b"])
	cfg.save(_lp_path())
	if LinePresets.has_default(7) or not LinePresets.load_default(7, info, _le_fake_lt()).is_empty():
		fail("linepreset short entry accepted")
		_lp_restore_session(keep)
		return
	var slots: Array = []
	var names: Array = []
	for i in 0x30:
		slots.append(99)
		names.append("")
	cfg.set_value("team_7", "slots", slots)
	cfg.set_value("team_7", "names", names)
	cfg.save(_lp_path())
	if LinePresets.has_default(7) or not LinePresets.load_default(7, info, _le_fake_lt()).is_empty():
		fail("linepreset out-of-range entry accepted")
		_lp_restore_session(keep)
		return
	_lp_wipe()
	_lp_restore_session(keep)
	print("linepreset: missing/malformed defaults refused ok")

## outdated saves resolve against the current roster: kept players by stable
## identity (even moved), gone players fall back to the original slot
func _lp_outdated() -> void:
	var info := _le_fake_info()
	var orig := _le_fake_lt()
	var saved := orig.duplicate()
	saved[0] = 0   # Alpha
	saved[1] = 1   # Beta
	if not LinePresets.save_default(7, saved, info):
		fail("linepreset outdated setup save refused")
		return
	# Alpha removed, Beta renamed: both slots fall back to the original
	var changed := _le_fake_info()
	changed.skaters[0] = null
	(changed.skaters[1] as Database.Player).last = "Nobody"
	var d := LinePresets.load_default(7, changed, orig)
	if d.is_empty() or int(d[0]) != int(orig[0]) or int(d[1]) != int(orig[1]):
		fail("linepreset outdated slots did not fall back, got %s" % str(d.slice(0, 2)))
		return
	# moved players are found by identity, not by roster index
	var moved := _le_fake_info()
	var a0: Database.Player = moved.skaters[0]
	var a1: Database.Player = moved.skaters[1]
	moved.skaters[0] = a1
	moved.skaters[1] = a0
	var d2 := LinePresets.load_default(7, moved, orig)
	if d2.is_empty() or int(d2[0]) != 1 or int(d2[1]) != 0:
		fail("linepreset moved players not resolved by identity")
		return
	print("linepreset: outdated saves resolve against the roster ok")

## Exhibition match start still uses the currently visible formation (Use
## These Lines): neither the saved default nor the original replaces it
func _lp_use_these_lines() -> void:
	var keep := _lp_keep_session()
	var fm := _le_harness(0)
	var ed: ExLineEdit = fm.le[0]
	# the visible formation: a swap committed like a substitution commits
	ed.lt[0] = 0
	ed.lt[1] = 1
	fm.lines_ed._le_commit(0)
	# a different saved default must not leak into the match
	var other := _le_fake_lt()
	other[12] = 4
	other[13] = 3
	if not LinePresets.save_default(7, other, ed.info):
		fail("linepreset start setup save refused")
		_lp_restore_session(keep)
		return
	# pack like FrontEnd.play_game, apply like Main._load_assets
	var setup := {
		"lines": Session.line_override.duplicate(),
		"scratches": Session.scratches.duplicate(),
	}
	var ti := _le_fake_info()
	ti.line_table = ((setup["lines"] as Dictionary).get(0, _le_fake_lt()) as PackedByteArray).duplicate()
	if int(ti.line_table[0]) != 0 or int(ti.line_table[1]) != 1:
		fail("linepreset match start lost the visible formation")
		_lp_restore_session(keep)
		return
	if ti.line_table == other:
		fail("linepreset match start took the saved default")
		_lp_restore_session(keep)
		return
	_lp_restore_session(keep)
	print("linepreset: Use These Lines passes the visible formation ok")

## saving defaults never touches the TEAMS.DB user copy (the install
## databases stay as installed; GameFiles.write_data("teams.db") is gone
## from the Exhibition and in-game editors)
func _lp_no_teamsdb_write() -> void:
	var data_path := "user://data/teams.db"
	var had := FileAccess.file_exists(data_path)
	var before := FileAccess.get_file_as_bytes(data_path) if had else PackedByteArray()
	var keep := _lp_keep_session()
	if not LinePresets.save_default(7, _le_fake_lt(), _le_fake_info()):
		fail("linepreset teamsdb setup save refused")
		_lp_restore_session(keep)
		return
	var fm := _le_harness(0)
	var ed: ExLineEdit = fm.le[0]
	ed.options = 2
	fm.lines_ed._le_options_choose(ed)
	var ged := InGameEdit.new(0)
	ged.load_team(7, _le_fake_info(), _le_fake_lt(), {}, _le_fake_lt())
	if ged.run_option(2, PackedByteArray(),
			func(lt: PackedByteArray) -> bool: return LinePresets.save_default(7, lt, ged.info)) != "saved":
		fail("linepreset teamsdb in-game save refused")
		_lp_restore_session(keep)
		return
	var has := FileAccess.file_exists(data_path)
	var after := FileAccess.get_file_as_bytes(data_path) if has else PackedByteArray()
	if has != had or after != before:
		fail("linepreset save touched teams.db")
		_lp_restore_session(keep)
		return
	_lp_restore_session(keep)
	print("linepreset: saves never touch teams.db ok")
