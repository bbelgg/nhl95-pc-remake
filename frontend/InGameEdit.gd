class_name InGameEdit
extends RefCounted
## Dedicated in-game line editor for one team (opened from the new in-game
## menu's Edit lines). Pure logic over explicit data so
## unit tests drive it without a tree.
##
## Reuses ExLineEdit's ordered attribute list, data mappings, rating
## conversions, position-fit rules and substitution mechanics; this class only
## adds the in-game presentation model: the eight fixed column regions, the
## "<Team> lines - <attribute>" title, the normal/sub/options modes, the
## directional rules and the live-match apply step.
##
## Layout (four columns x two rows), uniform with the Exhibition editor:
##   upper col 0: Forward line 1 (slots 0-2) + Defensive pair 1 (12-13)
##   upper col 1: Forward line 2 (3-5) + Defensive pair 2 (14-15)
##   upper col 2: Forward line 3 (6-8) + Defensive pair 3 (16-17)
##   upper col 3: Forward line 4 (9-11) + Extra attackers (38-39)
##   lower col 0: PP1 (18-22); col 1: PP2 (23-27)
##   lower col 2: PK1 (28-31); col 3: PK2 (32-35)
## Goaltenders (36-37) are changed through the goalie menu, not here.
## The first three slots of every upper column are forwards, the last two
## the pair (or the extra attackers in column 3).

const UPPER := [[0, 1, 2, 12, 13], [3, 4, 5, 14, 15], [6, 7, 8, 16, 17], [9, 10, 11, 38, 39]]
const LOWER := [[18, 19, 20, 21, 22], [23, 24, 25, 26, 27], [28, 29, 30, 31], [32, 33, 34, 35]]
const UPPER_TITLES := ["Forward line 1", "Forward line 2", "Forward line 3", "Forward line 4"]
const UPPER_SECONDS := ["Defensive pair 1", "Defensive pair 2", "Defensive pair 3", "Extra attackers"]
const LOWER_TITLES := ["Power play 1", "Power play 2", "Penalty kill 1", "Penalty kill 2"]

## draw-order items of one upper column: the forward-line head, its three
## rows, the pair/extra head, its two rows. Both painters (FrontEnd's wide
## canvas and PauseMenu's compact list) consume this so the section
## structure stays uniform; each item is {kind, text} for heads and
## {kind, slot} for rows.
static func upper_items(c: int) -> Array:
	var cc := clampi(c, 0, 3)
	var slots: Array = UPPER[cc]
	var out: Array = [{"kind": "head", "text": str(UPPER_TITLES[cc])}]
	for i in mini(3, slots.size()):
		out.append({"kind": "row", "slot": int(slots[i])})
	out.append({"kind": "head", "text": str(UPPER_SECONDS[cc])})
	for i in range(3, slots.size()):
		out.append({"kind": "row", "slot": int(slots[i])})
	return out

## line-editor options opened with A (same three as the main menu editor)
const OPTIONS := ["Use Original Lines", "Use Default Lines", "Save As Default Lines"]

var team_side := 0
var team_id := -1
var info: Database.TeamInfo = null
var lt := PackedByteArray()         # working line table (0x30 roster indices)
var original := PackedByteArray()   # snapshot for Use Original Lines
var attr := 2                       # ExLineEdit.ATTRS index; 2 = speed default (hidden skipped)
var col := 0                        # selected column 0..3
var row := 0                        # index into column_slots(col)
var mode := "normal"                # normal | sub | options
var sub_col := -1                   # pinned target column in sub mode
var sub_slot := -1                  # pinned target assignment slot
var sub_cursor := 0                 # candidate index
var sub_scroll := 0                 # first visible candidate index
var saved := {}                     # normal col/row/attr saved at sub entry
var note := ""                      # what the last press did, for the page (InGameScreens)
var options := -1                   # -1 closed, else 0..2 options cursor
var out_of_game := {}               # roster -> true for injured/out players (ineligible)
## dressed players of the live match (roster -> true): they can be picked also when no line holds
## them, as one back from an injury whose places were changed meanwhile
var bench := {}
## optional table reconciliation after a lineup-option choice (the hub supplies
## the league's injury-aware reconciler; live matches leave it invalid)
var reconcile: Callable = Callable()
var read_only := false              # AI team: open the editor but never edit it

func _init(side: int = 0) -> void:
	team_side = side

## slots of one column in cursor order (upper segment then lower segment)
static func column_slots(c: int) -> Array:
	var out: Array = []
	for s in (UPPER[clampi(c, 0, 3)] as Array):
		out.append(s)
	for s in (LOWER[clampi(c, 0, 3)] as Array):
		out.append(s)
	return out

## all editable slots in column-major order (reachability helper)
static func all_slots() -> Array:
	var out: Array = []
	for c in 4:
		out.append_array(column_slots(c))
	return out

func load_team(tid: int, tinfo: Database.TeamInfo, table: PackedByteArray, oog: Dictionary = {}, orig := PackedByteArray()) -> void:
	team_id = tid
	info = tinfo
	lt = table.duplicate()
	lt.resize(0x30)
	# the pristine original formation (LinePresets.original_table), never the
	# entry table: Use Original Lines must survive edits and saved defaults.
	# Empty keeps the legacy entry snapshot for file-free harnesses.
	original = orig.duplicate() if orig.size() >= 0x28 else lt.duplicate()
	original.resize(0x30)
	attr = 2
	col = 0
	row = 0
	mode = "normal"
	sub_col = -1
	sub_slot = -1
	sub_cursor = 0
	sub_scroll = 0
	saved = {}
	options = -1
	out_of_game = oog.duplicate()

## display name for the title: the database city field already carries the
## full name ("Detroit Red Wings", like LeagueScreens.team_full_name reads it),
## while the short name field repeats its tail ("Detroit"); appending both
## would print the team twice. The short name is only appended when it adds
## something new (e.g. synthetic test teams with a bare city).
func team_title() -> String:
	if info == null:
		return "Team"
	var c := str(info.city).strip_edges()
	var nn := str(info.name).strip_edges()
	if c == "":
		return nn if nn != "" else "Team"
	if nn == "":
		return c
	var words := nn.split(" ", false)
	var tail := str(words[words.size() - 1]) if words.size() > 0 else nn
	if tail.replace(".", "").to_lower() != "" and c.replace(".", "").to_lower().contains(tail.replace(".", "").to_lower()):
		return _collapse_spaces(c)
	return _collapse_spaces(c + " " + nn)

## collapse repeated blanks (database fields are fixed-width, space-padded)
static func _collapse_spaces(t: String) -> String:
	while t.contains("  "):
		t = t.replace("  ", " ")
	return t.strip_edges() if t.strip_edges() != "" else "Team"

func attr_label() -> String:
	return str((ExLineEdit.ATTRS[clampi(attr, 0, ExLineEdit.ATTRS.size() - 1)] as Dictionary)["label"])

func attr_idx() -> int:
	return int((ExLineEdit.ATTRS[clampi(attr, 0, ExLineEdit.ATTRS.size() - 1)] as Dictionary)["att"])

## centered one-line title: "<Team Name> lines - <attribute>"
func title_text() -> String:
	var t := "%s lines - %s" % [team_title(), attr_label()]
	return t + " (read only)" if read_only else t

## left-column title lines for substitution mode: the team stacked over the
## attribute ("<Team>" / "<attribute>"), both live so LEFT/RIGHT/B attribute
## changes show on the next paint without extra plumbing.
func subtitle_lines() -> Array:
	return [team_title(), attr_label()]

## cycle the attribute forward/backward over the in-game list (hidden left
## out: indices 1..15 wrap; default speed). Updates title + values at paint.
func cycle_attr(dir: int) -> void:
	var n := ExLineEdit.ATTRS.size()
	var a := attr + (1 if dir >= 0 else -1)
	if a < 1:
		a = n - 1
	elif a >= n:
		a = 1
	attr = a

## current assignment slot under the cursor (-1 when unsettled)
func cursor_slot() -> int:
	var slots := column_slots(col)
	if row < 0 or row >= slots.size():
		return -1
	return int(slots[row])

## roster index of an assignment slot (-1 for empty/unknown)
func slot_roster(slot: int) -> int:
	if slot < 0 or slot >= lt.size():
		return -1
	var r := int(lt[slot])
	return r if r >= 0 and r < 28 else -1

## player entry text like the main menu list:
## "<pos> <first-initial + last> <attribute value>"
## pos is the current assigned position for the line (R/L/C/D), never the
## assumed roster slot.
func entry_text(slot: int) -> String:
	var r := slot_roster(slot)
	var pos := ExLineEdit.slot_pos(info, _cat_of(slot), slot, r)
	var nm := entry_name(slot)
	var val := ExLineEdit.attr_value(info, r, attr_idx())
	if attr_idx() == -1:
		return "%s %s" % [pos, nm]
	return "%s %s %s" % [pos, nm, val]

func entry_name(slot: int) -> String:
	var p: Database.Player = info.player(slot_roster(slot)) if info != null and slot_roster(slot) >= 0 else null
	return "%s. %s" % [p.first.left(1), p.last] if p != null else "(empty)"

## line-group block [first slot, size] of an assignment slot, mirroring the
## original editor (LineEditor._click): forward lines of 3, pairs of 2, power
## play units of 5, penalty killing units of 4, goalies of 2, extra of 2.
## Duplicates are resolved within this block, never across groups.
static func group_of(slot: int) -> Array:
	if slot < 0:
		return [0, 0]
	if slot < 12:
		return [slot / 3 * 3, 3]
	if slot < 18:
		return [12 + (slot - 12) / 2 * 2, 2]
	if slot < 23:
		return [18, 5]
	if slot < 28:
		return [23, 5]
	if slot < 32:
		return [28, 4]
	if slot < 36:
		return [32, 4]
	if slot < 38:
		return [36, 2]
	if slot < 40:
		return [38, 2]
	return [0, 0]

## ExLineEdit category index of an assignment slot (for slot_pos mapping)
func _cat_of(slot: int) -> int:
	if slot < 0:
		return 0
	if slot < 12:
		return slot / 3
	if slot < 18:
		return 4 + (slot - 12) / 2
	if slot < 23:
		return 7
	if slot < 28:
		return 8
	if slot < 32:
		return 9
	if slot < 36:
		return 10
	if slot < 38:
		return 11
	return 12

## directional navigation in normal mode: LEFT/RIGHT between columns (keeps a
## sensible vertical position), UP/DOWN one player at a time (never headings
## or the legend, which are not cursor positions at all).
func move_left_right(dir: int) -> void:
	if mode != "normal":
		return
	col = (col + (1 if dir >= 0 else -1) + 4) % 4
	row = clampi(row, 0, column_slots(col).size() - 1)

func move_up_down(dir: int) -> void:
	if mode != "normal":
		return
	var n := column_slots(col).size()
	row = clampi(row + (1 if dir >= 0 else -1), 0, maxi(0, n - 1))

## enter substitution mode for the cursor assignment: pin + highlight the
## target (bright red at paint), list eligible candidates below it.
func begin_sub() -> bool:
	if read_only or mode != "normal":
		return false
	var slot := cursor_slot()
	if slot < 0:
		return false
	saved = {"col": col, "row": row, "attr": attr}
	mode = "sub"
	sub_col = col
	sub_slot = slot
	sub_cursor = 0
	sub_scroll = 0
	options = -1
	return true

func cancel_sub() -> void:
	mode = "normal"
	sub_col = -1
	sub_slot = -1
	sub_cursor = 0
	sub_scroll = 0
	if not saved.is_empty():
		col = int(saved.get("col", col))
		row = int(saved.get("row", row))
		attr = int(saved.get("attr", attr))
		saved = {}

## eligible replacement rosters for an assignment slot: existing position-fit
## rules over dressed working-table players (incl. scratch tail), minus
## injured/out players of the live match. Roster order, like the main menu.
func candidates(slot: int) -> Array:
	var out: Array = []
	if info == null or slot < 0 or slot >= 0x28:
		return out
	var dressed := bench.duplicate()
	for s in 0x28:
		var r := int(lt[s]) if s < lt.size() else 100
		if r >= 0 and r < 28:
			dressed[r] = true
	for k in 8:
		var r := int(lt[0x28 + k]) if 0x28 + k < lt.size() else 100
		if r >= 0 and r < 28:
			dressed[r] = true
	for r in 28:
		if not dressed.has(r):
			continue
		if out_of_game.get(r, false):
			continue
		var p: Database.Player = info.player(r)
		if p == null:
			continue
		if ExLineEdit.slot_fits(p.position, slot):
			out.append(r)
	return out

## move the candidate cursor one player at a time; false at the ends (the
## pinned target never scrolls away; the caller clamps sub_scroll).
func move_candidate(dir: int, count: int) -> bool:
	if count <= 0:
		return false
	var at := sub_cursor + (1 if dir >= 0 else -1)
	if at < 0 or at >= count:
		return false
	sub_cursor = at
	return true

## clamp the candidate scroll window around the cursor
static func follow_sub(ed: InGameEdit, count: int, cap: int) -> void:
	if ed.sub_cursor < ed.sub_scroll:
		ed.sub_scroll = ed.sub_cursor
	while ed.sub_cursor >= ed.sub_scroll + cap and ed.sub_scroll + cap < count:
		ed.sub_scroll += 1
	if ed.sub_scroll < 0:
		ed.sub_scroll = 0

## confirm the substitution: validate through the existing rules, then resolve
## duplicates within the target's own line group only (a same-group occupant
## swaps, like the original editor). A candidate from another group or the
## pool is added without touching that other group, so one player may hold one
## assignment in each special-teams group at once; the displaced occupant joins
## the scratch-tail pool (inert in-match). Refuses instead of displacing when
## the pool is full. Returns the edited slot, -1 when refused.
func confirm_sub(cand: int) -> int:
	if read_only or mode != "sub" or sub_slot < 0:
		return -1
	var pl: Database.Player = info.player(cand) if info != null else null
	if pl == null or not ExLineEdit.slot_fits(pl.position, sub_slot):
		return -1
	if not candidates(sub_slot).has(cand):
		return -1
	var grp := group_of(sub_slot)
	var s2 := -1
	for s in range(int(grp[0]), int(grp[0]) + int(grp[1])):
		if s != sub_slot and int(lt[s]) == cand:
			s2 = s
			break
	var rt := int(lt[sub_slot])
	lt[sub_slot] = cand
	if s2 >= 0:
		lt[s2] = rt if rt >= 0 and rt < 28 else 100
	elif rt >= 0 and rt < 28 and rt != cand:
		if not _bench(rt, cand) and not bench.has(rt):
			lt[sub_slot] = rt
			return -1
	mode = "normal"
	col = sub_col
	var slots := column_slots(col)
	row = clampi(slots.find(sub_slot), 0, maxi(0, slots.size() - 1))
	var keep_attr := attr
	sub_col = -1
	sub_slot = -1
	sub_cursor = 0
	sub_scroll = 0
	saved = {}
	attr = keep_attr
	return int(slots[row])

## relocate a displaced occupant without touching other groups: into the
## candidate's old pool slot when it came from the scratch-tail pool, else
## into the first empty pool slot. False when the pool is full (the caller
## refuses instead of displacing another group's assignment).
func _bench(rt: int, cand: int) -> bool:
	for k in 8:
		if int(lt[0x28 + k]) == cand:
			lt[0x28 + k] = rt
			return true
	for k in 8:
		if int(lt[0x28 + k]) == 100:
			lt[0x28 + k] = rt
			return true
	return false

## options popup: open with A on any player entry, keyboard navigable.
func open_options() -> bool:
	if read_only or mode != "normal":
		return false
	mode = "options"
	options = 0
	return true

func move_options(dir: int) -> void:
	if mode != "options":
		return
	options = (options + (1 if dir >= 0 else -1) + OPTIONS.size()) % OPTIONS.size()

func cancel_options() -> void:
	mode = "normal"
	options = -1

## run an options choice over explicit data: original restore, default
## replace (caller supplies the default table + save callable so tests stay
## file-free). Saving stores the working table through the caller and leaves
## the original alone (Use Original Lines stays independent of saved
## defaults). Returns what happened.
func run_option(which: int, default_lt: PackedByteArray, save_fn: Callable = Callable()) -> String:
	if which == 0:
		lt = original.duplicate()
		reconcile_working()
		return "original"
	if which == 1:
		if default_lt.size() >= 0x28:
			lt = default_lt.duplicate()
			lt.resize(0x30)
			reconcile_working()
			return "default"
		return "refused"
	if which == 2:
		if save_fn.is_valid():
			if not bool(save_fn.call(lt.duplicate())):
				return "refused"
		return "saved"
	return "refused"

## re-apply the caller's availability reconciliation to the working table (a
## "Use Original/Default Lines" choice must not put an injured player back)
func reconcile_working() -> void:
	if not reconcile.is_valid():
		return
	var out = reconcile.call(lt.duplicate())
	if out is PackedByteArray and (out as PackedByteArray).size() >= 0x28:
		lt = (out as PackedByteArray).duplicate()
		lt.resize(0x30)

## candidate row text for a roster without touching the working table
func cand_text(slot: int, roster: int) -> String:
	var pos := ExLineEdit.slot_pos(info, _cat_of(slot), slot, roster)
	var nm := "(empty)"
	if info != null:
		var p: Database.Player = info.player(roster)
		if p != null:
			nm = "%s. %s" % [p.first.left(1), p.last]
	var val := ExLineEdit.attr_value(info, roster, attr_idx())
	if attr_idx() == -1:
		return "%s %s" % [pos, nm]
	return "%s %s %s" % [pos, nm, val]

## normal-mode legend lines
static func legend_normal() -> Array:
	return ["X/Esc: Use These Lines and Exit",
		"C/Enter: Choose Player",
		"A: Load/Save Lines",
		"B: Toggle Player Attribute",
		"UP/DOWN/LEFT/RIGHT: navigation"]

## substitution-mode legend lines (no column navigation advertised)
static func legend_sub() -> Array:
	return ["Esc: Cancel",
		"C/Enter: Choose player",
		"LEFT/RIGHT/B: Toggle player attributes"]
