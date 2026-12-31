class_name ExLineEdit
extends RefCounted
## Line editor state for one Exhibition team (the front menu's Edit lines). Pure
## logic over explicit data: no FrontEnd, Ui, tree or file access, so unit tests
## drive it directly. FrontMenu owns one instance per team, LockerRoom routes
## input to it, LockerView paints it, and FrontLineEditor persists through
## Session.line_override / Session.scratches (pre-game, like LineEditor._apply)
## and LinePresets (Use Original/Default/Save As Default Lines).
##
## Attribute order and rating display mirror the original player card
## (StatsScreens.player_card_screen names from Exe 0xc6a64/0xc6a9c): each label
## shows an ATT.DB byte converted with (r+5)*5, except shoots (handedness R/L).
## Line categories, slot ranges and substitution eligibility mirror
## LineEditor._click: forwards take C/L/R, pairs D, PP/PK/extra any skater,
## goalies G. The working table holds roster indices like LineEditor._table().
##
## The table legitimately references one player in several places (his
## even-strength line plus power-play / penalty-kill / extra-attacker units),
## so repeated roster indices are normal, not corruption, and there is no
## uniqueness limit on assignments.
##
## The scratch tail (0x28-0x2f) is the explicit scratched set. Every valid
## roster player not in that tail is dressed, including a dressed reserve with
## no active assignment. Assigning a dressed candidate only writes the chosen
## slot: the candidate keeps his other assignments and the displaced player is
## neither moved nor scratched (he stays dressed, possibly as a reserve).
## Assigning a scratched candidate globally replaces every active occurrence of
## the displaced player, removes the candidate from the tail and puts the
## displaced player there. A player is therefore never both active and
## scratched; the active/tail guard in _reconcile_tail only cleans legacy or
## corrupt tables (an active player wins over a stale tail entry).

## attribute list in selector order: {key, label, att index (-1 hidden, -2 shoots)}
const ATTRS := [
	{"key": "hidden", "label": "hidden", "att": -1},
	{"key": "shoots", "label": "shoots", "att": -2},
	{"key": "speed", "label": "speed", "att": 1},
	{"key": "agility", "label": "agility", "att": 2},
	{"key": "weight", "label": "weight", "att": 3},
	{"key": "shot power", "label": "shot power", "att": 4},
	{"key": "checking", "label": "checking", "att": 5},
	{"key": "stick handling", "label": "stick handling", "att": 6},
	{"key": "accuracy", "label": "accuracy", "att": 7},
	{"key": "passing", "label": "passing", "att": 9},
	{"key": "offensive awareness", "label": "offensive awareness", "att": 10},
	{"key": "defensive awareness", "label": "defensive awareness", "att": 11},
	{"key": "aggressiveness", "label": "aggressiveness", "att": 12},
	{"key": "endurance", "label": "endurance", "att": 13},
	{"key": "shoot/pass bias", "label": "shoot/pass bias", "att": 14},
	{"key": "faceoffs", "label": "faceoffs", "att": 19},
]

## line categories in display order: {title, first slot, size}
const CATS := [
	{"title": "Forward line 1", "first": 0, "size": 3},
	{"title": "Forward line 2", "first": 3, "size": 3},
	{"title": "Forward line 3", "first": 6, "size": 3},
	{"title": "Forward line 4", "first": 9, "size": 3},
	{"title": "Defensive pair 1", "first": 12, "size": 2},
	{"title": "Defensive pair 2", "first": 14, "size": 2},
	{"title": "Defensive pair 3", "first": 16, "size": 2},
	{"title": "Power play 1", "first": 18, "size": 5},
	{"title": "Power play 2", "first": 23, "size": 5},
	{"title": "Penalty kill 1", "first": 28, "size": 4},
	{"title": "Penalty kill 2", "first": 32, "size": 4},
	{"title": "Goaltenders", "first": 36, "size": 2},
	{"title": "Extra attackers", "first": 38, "size": 2},
]

## the scratch tail: the last 8 bytes of a line table
const SCRATCH_FIRST := 0x28

## line-editor options (no Use These Lines: a match starts with the current
## assignments, which is that behavior)
const OPTIONS := ["Use Original Lines", "Use Default Lines", "Save As Default Lines"]

## a displayed rating like the player card: (r+5)*5, "-" when unknown
static func rating_text(rating: int) -> String:
	if rating < 0:
		return "-"
	return str((rating + 5) * 5)

## handedness like the player card ("R" when att[0]==0 else "L")
static func shoots_text(hand: int) -> String:
	return "R" if hand == 0 else "L"

## the value text for one roster player under an attribute ("" when hidden)
static func attr_value(info: Database.TeamInfo, roster: int, attr_idx: int) -> String:
	if attr_idx == -1:
		return ""
	if info == null:
		return "-"
	var p: Database.Player = info.player(roster)
	if p == null or p.ratings.is_empty():
		return "-"
	if attr_idx == -2:
		return shoots_text(int(p.ratings[0]))
	if attr_idx < 0 or attr_idx >= p.ratings.size():
		return "-"
	return rating_text(int(p.ratings[attr_idx]))

## structural position of an assigned slot (forwards LW/C/RW in order, pairs
## LD/RD, net G); special units and scratches fall back to the roster letter
static func slot_pos(info: Database.TeamInfo, cat_idx: int, slot: int, roster: int) -> String:
	if cat_idx < 0:
		if info != null:
			var sp: Database.Player = info.player(roster)
			if sp != null and sp.position != "":
				return sp.position
		return "?"
	var rel := slot - int(CATS[cat_idx]["first"])
	if cat_idx < 4:
		return ["LW", "C", "RW"][clampi(rel, 0, 2)]
	if cat_idx < 7:
		return ["LD", "RD"][clampi(rel, 0, 1)]
	if cat_idx == 11:
		return "G"
	if info != null:
		var p: Database.Player = info.player(roster)
		if p != null and p.position != "":
			return p.position
	return "?"

var team_side := 0               # 0 home, 1 away
var team_id := -1
var info: Database.TeamInfo = null
var lt := PackedByteArray()      # working line table (0x30 roster indices)
var original := PackedByteArray()   # snapshot for Use Original Lines
var attr := 0                    # ATTRS index, 0 = hidden
var cursor := -1                 # flat player-row index, -1 = on the selector
var mode := "normal"             # normal | sub
var sub_target := -1             # flat player index being replaced
var sub_slot := -1               # target slot (>=0 active, -1 for a scratch row)
var sub_roster := -1             # target roster when sub_slot < 0 (a scratch)
var sub_cursor := 0              # candidate index
var saved := {}                  # normal cursor/attr saved at sub entry
var options := -1                # -1 closed, else 0..2 options cursor

func _init(side: int = 0) -> void:
	team_side = side

## (re)load a team: working table from the override or the database, snapshot
## the original, reset cursor/mode but keep the selected attribute.
## `orig` is the pristine original formation (LinePresets.original_table):
## Use Original Lines restores it. Empty keeps the legacy entry snapshot.
func load_team(tid: int, tinfo: Database.TeamInfo, table: PackedByteArray, orig := PackedByteArray()) -> void:
	team_id = tid
	info = tinfo
	lt = table.duplicate()
	lt.resize(0x30)
	_reconcile_tail()
	original = orig.duplicate() if orig.size() >= 0x28 else lt.duplicate()
	original.resize(0x30)
	cursor = -1
	mode = "normal"
	sub_target = -1
	sub_slot = -1
	sub_roster = -1
	sub_cursor = 0
	saved = {}
	options = -1

## cycle the attribute dir steps (+1/-1, wrapping over the whole list)
func cycle_attr(dir: int) -> void:
	attr = (attr + (1 if dir >= 0 else -1) + ATTRS.size()) % ATTRS.size()

func attr_label() -> String:
	return str((ATTRS[clampi(attr, 0, ATTRS.size() - 1)] as Dictionary)["label"])

func attr_idx() -> int:
	return int((ATTRS[clampi(attr, 0, ATTRS.size() - 1)] as Dictionary)["att"])

func selector_text() -> String:
	return "edit lines - %s" % attr_label()

## expanded flat rows: [{kind, cat, slot, roster}]; headers kind "head", players "row"
func build_rows() -> Array:
	var out: Array = []
	for ci in CATS.size():
		out.append({"kind": "head", "cat": ci, "slot": -1, "roster": -1})
		var first := int(CATS[ci]["first"])
		for k in int(CATS[ci]["size"]):
			var s := first + k
			var r := int(lt[s]) if s < lt.size() else 100
			out.append({"kind": "row", "cat": ci, "slot": s, "roster": r})
	var tail: Array = []
	for k in 8:
		var r := int(lt[0x28 + k]) if 0x28 + k < lt.size() else 100
		if r >= 0 and r < 28:
			tail.append(r)
	if not tail.is_empty():
		out.append({"kind": "head", "cat": -1, "slot": -1, "roster": -1})
		for r in tail:
			out.append({"kind": "row", "cat": -1, "slot": -1, "roster": r})
	return out

## selectable player-row flat indices (headers skipped)
func selectable(rows: Array) -> Array:
	var out: Array = []
	for i in rows.size():
		if str((rows[i] as Dictionary)["kind"]) == "row":
			out.append(i)
	return out

## move the cursor dir steps over selectable rows; returns false at the ends
## (caller handles leaving the list)
func move_cursor(rows: Array, dir: int) -> bool:
	var sel := selectable(rows)
	if sel.is_empty():
		return false
	if cursor < 0:
		cursor = int(sel[0]) if dir >= 0 else int(sel[sel.size() - 1])
		return true
	var at := sel.find(cursor)
	if at < 0:
		cursor = int(sel[0])
		return true
	at += 1 if dir >= 0 else -1
	if at < 0 or at >= sel.size():
		return false
	cursor = int(sel[at])
	return true

## roster index at a flat row (-1 for headers/empty)
func row_roster(rows: Array, flat: int) -> int:
	if flat < 0 or flat >= rows.size():
		return -1
	var d: Dictionary = rows[flat]
	if str(d["kind"]) != "row":
		return -1
	var r := int(d["roster"])
	return r if r >= 0 and r < 28 else -1

## position-fit rule of LineEditor._click for an assignment slot
static func slot_fits(pos: String, slot: int) -> bool:
	if slot < 0x0c:
		return pos == "C" or pos == "L" or pos == "R"
	if slot < 0x12:
		return pos == "D"
	if slot < 0x24:
		return pos != "G"
	if slot < 0x26:
		return pos == "G"
	return pos != "G"

## eligible replacement rosters for an assignment slot: every roster player
## whose position fits, whether dressed, a dressed reserve or scratched. A
## scratched candidate is offered only when his global replacement of the
## current occupant is position-valid. Roster order.
func candidates(slot: int) -> Array:
	var out: Array = []
	if info == null or slot < 0 or slot >= 0x28:
		return out
	var rt := int(lt[slot]) if slot < lt.size() else 100
	for r in 28:
		var p: Database.Player = info.player(r)
		if p == null or not slot_fits(p.position, slot):
			continue
		if _in_tail(r) and not _can_replace_into(r, rt):
			continue
		out.append(r)
	return out

## confirm an assignment: validate, then either add a single assignment for a
## dressed candidate or globally replace a scratched candidate. Returns the
## edited slot (-1 refused, table untouched).
##
## Dressed candidate: only lt[slot] changes. He keeps every other assignment
## and the displaced player is neither moved nor scratched; he stays dressed
## (possibly with no assignment left, a reserve).
##
## Scratched candidate: every active occurrence of the displaced player is
## replaced, the candidate leaves the tail and the displaced player joins it.
## Refused unless the candidate fits every active slot the displaced player
## occupies (cross-class global replacement).
func substitute(slot: int, cand: int) -> int:
	if info == null or slot < 0 or slot >= 0x28:
		return -1
	var pl: Database.Player = info.player(cand)
	if pl == null or not slot_fits(pl.position, slot):
		return -1
	if _in_tail(cand):
		return _replace_scratched(slot, cand)
	if int(lt[slot]) == cand:
		return slot
	lt[slot] = cand
	return slot

## operation B: scratched cand replaces every active occurrence of the
## displaced player at slot, then the two swap scratch status. All validation
## happens before any mutation, so a refusal leaves the table untouched.
func _replace_scratched(slot: int, cand: int) -> int:
	var rt := int(lt[slot]) if slot < lt.size() else 100
	if rt >= 0 and rt < 28 and rt != cand:
		if not _can_replace_into(cand, rt):
			return -1
		for s in 0x28:
			if s < lt.size() and int(lt[s]) == rt:
				lt[s] = cand
	else:
		lt[slot] = cand
	_remove_from_tail(cand)
	if rt >= 0 and rt < 28 and rt != cand:
		_add_to_tail(rt)
	return slot

## true when incoming can be written into every active slot occupied by
## displaced (empty or invalid displaced always fits)
func _can_replace_into(incoming: int, displaced: int) -> bool:
	if info == null:
		return false
	var p: Database.Player = info.player(incoming)
	if p == null:
		return false
	if displaced < 0 or displaced >= 28:
		return true
	for s in 0x28:
		if s < lt.size() and int(lt[s]) == displaced and not slot_fits(p.position, s):
			return false
	return true

## true when roster index r occupies any active lineup slot (0x00-0x27)
func _active_has(r: int) -> bool:
	return _active_slot_of(r) >= 0

## first active slot holding r, or -1
func _active_slot_of(r: int) -> int:
	if r < 0 or r >= 28:
		return -1
	for s in 0x28:
		if s < lt.size() and int(lt[s]) == r:
			return s
	return -1

## true when roster index r sits in the scratch tail (0x28-0x2f)
func _in_tail(r: int) -> bool:
	if r < 0 or r >= 28:
		return false
	for k in 8:
		var i := 0x28 + k
		if i < lt.size() and int(lt[i]) == r:
			return true
	return false

## true when roster index r is explicitly scratched in the working table
func is_scratched(r: int) -> bool:
	return _in_tail(r)

## remove every tail occurrence of r (operation B moves him into the lineup)
func _remove_from_tail(r: int) -> void:
	for k in 8:
		var i := 0x28 + k
		if i < lt.size() and int(lt[i]) == r:
			lt[i] = 100

## put r in the first empty scratch-tail cell unless already scratched/active
func _add_to_tail(r: int) -> void:
	if r < 0 or r >= 28 or _in_tail(r) or _active_has(r):
		return
	for k in 8:
		var i := 0x28 + k
		if i >= lt.size():
			continue
		var v := int(lt[i])
		if v < 0 or v >= 28:
			lt[i] = r
			return

## enforce the explicit scratch partition on the tail: drop players who are
## also active (dressed wins over a legacy/corrupt tail entry) and collapse
## duplicate or invalid entries
func _reconcile_tail() -> void:
	var seen := {}
	for k in 8:
		var i := 0x28 + k
		var r := int(lt[i]) if i < lt.size() else 100
		if r < 0 or r >= 28 or _active_has(r) or seen.has(r):
			if i < lt.size():
				lt[i] = 100
		else:
			seen[r] = true

## dressed players with at least one active slot that scratched player r can
## globally replace (position-valid for every slot they occupy), roster order
func scratch_targets(r: int) -> Array:
	var out: Array = []
	if info == null or not _in_tail(r):
		return out
	var p: Database.Player = info.player(r)
	if p == null:
		return out
	for c in 28:
		if c == r or _in_tail(c):
			continue
		var cp: Database.Player = info.player(c)
		if cp == null or _active_slot_of(c) < 0:
			continue
		if _can_replace_into(r, c):
			out.append(c)
	return out

## candidates for the current substitution target (active slot or scratch row)
func sub_candidates() -> Array:
	if sub_slot >= 0:
		return candidates(sub_slot)
	if sub_roster >= 0:
		return scratch_targets(sub_roster)
	return []

## apply the current substitution target with candidate cand; returns the
## edited slot (-1 refused)
func apply_sub(cand: int) -> int:
	if sub_slot >= 0:
		return substitute(sub_slot, cand)
	if sub_roster >= 0:
		var src := _active_slot_of(cand)
		if src < 0:
			return -1
		return substitute(src, sub_roster)
	return -1

## scratch roster list of the working table (Session.scratches mirror)
func scratch_list() -> Array:
	var out: Array = []
	for k in 8:
		var r := int(lt[0x28 + k]) if 0x28 + k < lt.size() else 100
		if r >= 0 and r < 28:
			out.append(r)
	return out

## enter substitution mode for a flat player row (saves normal state). Active
## rows and scratch rows are both valid targets; a scratch row lists dressed
## players that scratched player can globally replace.
func begin_sub(rows: Array, flat: int) -> bool:
	var d: Dictionary = rows[flat] if flat >= 0 and flat < rows.size() else {}
	if str(d.get("kind", "")) != "row":
		return false
	var slot := int(d.get("slot", -1))
	var roster := int(d.get("roster", -1))
	if slot < 0 and (roster < 0 or roster >= 28):
		return false
	saved = {"cursor": cursor, "attr": attr}
	mode = "sub"
	sub_target = flat
	sub_slot = slot
	sub_roster = roster if slot < 0 else -1
	sub_cursor = 0
	options = -1
	return true

## leave substitution mode after a committed edit (cursor repositioned by caller)
func end_sub() -> void:
	mode = "normal"
	sub_target = -1
	sub_slot = -1
	sub_roster = -1
	sub_cursor = 0
	saved = {}

## leave substitution mode, restoring the saved normal state
func cancel_sub() -> void:
	mode = "normal"
	sub_target = -1
	sub_slot = -1
	sub_roster = -1
	sub_cursor = 0
	if not saved.is_empty():
		cursor = int(saved.get("cursor", -1))
		attr = int(saved.get("attr", attr))
		saved = {}

## move the candidate cursor; false at the ends
func move_candidate(count: int, dir: int) -> bool:
	if count <= 0:
		return false
	var at := sub_cursor + (1 if dir >= 0 else -1)
	if at < 0 or at >= count:
		return false
	sub_cursor = at
	return true
