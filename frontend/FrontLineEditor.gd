class_name FrontLineEditor
extends RefCounted
## The line editor's rules of the front menu: the per-team ExLineEdit state and
## what is written from it. LockerRoom's Edit lines page moves in it and paints
## it. FrontMenu creates one on first use (`menu.lines_ed`).

# FrontMenu owns the editor. Do not retain the menu after Exit.
var _menu: WeakRef
var fm: FrontMenu:
	get: return _menu.get_ref()
var override_team := [-1, -1]     # the team Session.line_override[side] was made for, -1 unknown
var fe:                     # the menu's FrontEnd (set after the menu is made)
	get: return fm.fe
var ui: Ui:
	get: return fm.ui

func _init(owner: FrontMenu) -> void:
	_menu = weakref(owner)

# ---------------------------------------------------------------------------------------------
# per-team ExLineEdit state
# ---------------------------------------------------------------------------------------------

## row of Edit Lines inside the team columns
const LE_ROW := 12


## the selected team index of a side, -1 when unknown
func _le_team_id(side: int) -> int:
	var teams := fm._side_teams(side)
	var st: Dictionary = fm.ex.get("home" if side == 0 else "away", {})
	var pos := int(st.get("team_pos", 0))
	if teams.is_empty():
		return -1
	return int(teams[clampi(pos, 0, teams.size() - 1)][0])

## current line table like LineEditor.team_lines: the session override (the
## visible Use-These-Lines formation), else the pristine original formation.
## The saved user default never leaks in here: starting a match must keep
## the visible formation, and the original must not depend on saved data.
func _le_table(side: int, info: Database.TeamInfo, orig: PackedByteArray) -> PackedByteArray:
	var made_for: int = override_team[side]
	if Session.line_override.has(side) and (made_for < 0 or info == null or made_for == info.index):
		var lt: PackedByteArray = Session.line_override[side]
		if lt.size() >= 0x28:
			return lt.duplicate()
	if orig.size() >= 0x28:
		return orig.duplicate()
	if info != null:
		return info.line_table.duplicate()
	return PackedByteArray()

## pristine original formation of a team (the install TEAMS.DB, never the
## user copy in user://data, so saved defaults cannot corrupt it)
func _le_original(side: int, tid: int) -> PackedByteArray:
	var src: PackedByteArray
	var sel := fm._side_db(side)
	if sel != null:
		src = sel.teams_db
	else:
		var gf := LinePresets.game_files(fe as Node)
		src = LinePresets.install_bytes(gf)
	return LinePresets.original_table(tid, src)

## ensure the editor state for a side (reloads when the selected team changed)
func le_ensure(side: int) -> ExLineEdit:
	if side < 0 or side > 1:
		return null
	var tid := _le_team_id(side)
	var ed: ExLineEdit = fm.le[side]
	if ed != null and ed.team_id == tid:
		return ed
	var info: Database.TeamInfo = null
	var db := fm._side_db(side)
	if db != null and tid >= 0:
		info = db.load_team(tid)
	if info == null:
		return null
	var fresh := ExLineEdit.new(side)
	var orig := _le_original(side, tid)
	fresh.load_team(tid, info, _le_table(side, info, orig), orig)
	fm.le[side] = fresh
	return fresh

## confirm the substitution: validate, apply, persist, land on the edited slot
func _le_sub_confirm(ed: ExLineEdit) -> void:
	var side := ed.team_side
	var cands := ed.sub_candidates()
	if ed.sub_cursor < 0 or ed.sub_cursor >= cands.size():
		ed.cancel_sub()
		return
	var edited := ed.apply_sub(int(cands[ed.sub_cursor]))
	if edited < 0:
		ed.cancel_sub()
		return
	_le_commit(side)
	ed.end_sub()
	var fresh := ed.build_rows()
	var at := -1
	for i in fresh.size():
		var d: Dictionary = fresh[i]
		if str(d.get("kind", "")) == "row" and int(d.get("slot", -2)) == edited:
			at = i
			break
	ed.cursor = at

## write the working table through (Use-These-Lines behavior for Enter-start)
func _le_commit(side: int) -> void:
	var ed: ExLineEdit = fm.le[side]
	if ed == null:
		return
	Session.line_override[side] = ed.lt.duplicate()
	Session.scratches[side] = ed.scratch_list()
	override_team[side] = ed.team_id

## the line table the side's team would start an Exhibition match with, tidied as the editor does
## (its last 8 bytes the scratched players): the editor's, else the session's when it was made for
## this team, else the formation of the side's database. Changes nothing. Empty without a database.
func current_table(side: int) -> PackedByteArray:
	var tid := _le_team_id(side)
	var ed: ExLineEdit = fm.le[side]
	if ed != null and ed.team_id == tid:
		return ed.lt.duplicate()
	var db := fm._side_db(side)
	var info := db.load_team(tid) if db != null and tid >= 0 else null
	if info == null:
		return PackedByteArray()
	var table := _le_original(side, tid)
	var made_for: int = override_team[side]
	if made_for < 0:
		made_for = Session.home_team if side == 0 else Session.away_team
	if Session.line_override.has(side) and made_for == tid and Session.line_override[side].size() >= 0x28:
		table = Session.line_override[side]
	return tidy_table(table)

## a line table as the editor loads it: 0x30 bytes, the scratches without repeats and players in a line
static func tidy_table(table: PackedByteArray) -> PackedByteArray:
	var ed := ExLineEdit.new()
	ed.load_team(-1, null, table)
	return ed.lt

## apply both teams' current working tables (the Use-These-Lines behavior for
## match start): each substitution commits at once, but a team change clears
## the session overrides first, so the live editor state is re-applied here
## before the scouting report and the gameplay layer read it. In-session only:
## the default-line files are never touched.
func apply_current_lines() -> void:
	for side in 2:
		var ed := le_ensure(side)
		if ed != null:
			_le_commit(side)

## run an options choice, then close the popup. All three operations update
## the working table (and the session Use-These-Lines state) at once, under
## the shared LinePresets rules: original restores the pristine formation,
## default loads the saved one (refused when none is saved yet), save stores
## the working table without touching the original.
func _le_options_choose(ed: ExLineEdit) -> void:
	var side := ed.team_side
	match ed.options:
		0:   # Use Original Lines
			ed.lt = ed.original.duplicate()
			_le_commit(side)
		1:   # Use Default Lines
			var dlt := LinePresets.load_default(ed.team_id, ed.info, ed.original)
			if dlt.size() >= 0x28:
				ed.lt = dlt.duplicate()
				ed.lt.resize(0x30)
				_le_commit(side)
		2:   # Save As Default Lines
			LinePresets.save_default(ed.team_id, ed.lt, ed.info)
	ed.options = -1
