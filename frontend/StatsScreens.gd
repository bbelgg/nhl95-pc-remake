class_name StatsScreens
extends RefCounted
## The statistics pages of the front end, on fe.sheet: the standings (standings_table 0x27080), the
## team tables (team_stats_screen 0x235be), the player and goalie leaders (stats_table 0x25b24), a
## team's players (player_stats_screen 0x244e2) and a player's card (player_card_screen 0x21cde,
## goalie_card_screen 0x22581). The *_table functions gather what a page shows, _browse runs it. The data:
##   CARTEAMS.DB (the '93 - '94 statistics) / TEAMS.DB of a league: team records of 0x4c / 0x2e8
##     bytes: +0 abbreviation, +5 city and name, +0x1a short name, +0x27 division, +0x28 season and
##     +0x3a play-off team statistics of 0x12 bytes: GP, W, L, T, GF (u16), GA, PPG, ADV (power plays),
##     PPGA, TSH (times short handed), PIM
##   KEY.DB: 0x34 byte player records: +0 team, +1 number, +2 position, +3 first name, +0x13 last
##     name, +0x24 ATT.DB offset, +0x28 CAREER.DB offset ('93 - '94), +0x2c SEASON.DB offset (a league),
##     +0x30 portrait id
##   CAREER.DB / SEASON.DB: skaters 0x2f bytes, season and play-offs blocks of 0x12 bytes: GP, G, A,
##     PTS, PPG, SHG, PIM, SOG, +/- (s16); goalies 0x36 bytes, blocks of 0x16: GP, W, L, T, -, -, MIN,
##     GA, GAA x 100, SA, SV% x 1000
##   ATT.DB: the ratings of the player card (14 of the 0x14 bytes, shown as (r + 5) * 5)

var fe: FrontEnd
var scr: Screen8
var _files: Dictionary = {}

func _init(f: FrontEnd) -> void:
	fe = f
	scr = f.scr

# ---------------------------------------------------------------------------------------------
# the data (unk_c65d4: the directory of the statistics shown, stats_league: a league's files,
# stats_playoffs: the play-offs)
# ---------------------------------------------------------------------------------------------

## the file of the statistics source: the installation for the '93 - '94 statistics, the league's
## directory otherwise
func data(name: String) -> PackedByteArray:
	var key := Session.stats_dir + "/" + name
	if not _files.has(key):
		var d := PackedByteArray()
		if Session.stats_league and Session.stats_dir != "":
			d = FileAccess.get_file_as_bytes(Session.stats_dir.path_join(name.to_upper()))
		if d.is_empty():
			d = GameFiles.read_raw(name)
		_files[key] = d
	return _files[key]

func forget_files() -> void:
	_files.clear()

static func u16(d: PackedByteArray, at: int) -> int:
	return d.decode_u16(at) if at >= 0 and at + 2 <= d.size() else 0

static func s16(d: PackedByteArray, at: int) -> int:
	return d.decode_s16(at) if at >= 0 and at + 2 <= d.size() else 0

static func b8(d: PackedByteArray, at: int) -> int:
	return d[at] if at >= 0 and at < d.size() else 0

static func cstr(d: PackedByteArray, at: int, n: int) -> String:
	return Database.cstring(d, at, n) if at >= 0 and at < d.size() else ""

## the team records of the standings: CARTEAMS.DB ('93 - '94) or TEAMS.DB (a league)
func team_file() -> PackedByteArray:
	return data("teams.db" if Session.stats_league else "carteams.db")

func team_stride() -> int:
	return 0x2e8 if Session.stats_league else 0x4c

## the team statistics block (+0x28 season, +0x3a play-offs)
func team_block() -> int:
	return 0x3a if Session.stats_playoffs else 0x28

func stats_file() -> PackedByteArray:
	return data("season.db" if Session.stats_league else "career.db")

## a KEY.DB record's statistics offset (+0x28 CAREER.DB, +0x2c SEASON.DB)
func stats_offset(key: PackedByteArray) -> int:
	return key.decode_s32(0x2c if Session.stats_league else 0x28)

# ---------------------------------------------------------------------------------------------
# what is written the same in every table
# ---------------------------------------------------------------------------------------------

## stats_source_title (0x1ff86): "'93 - '94 Season" / "'93 - '94 Play-Offs" / the league's name
## in front of the page's title
func source_title(suffix: String, playoffs := Session.stats_playoffs, league := Session.stats_league) -> String:
	var t: String
	if not league:
		t = "'93 - '94 Season" if not playoffs else "'93 - '94 Playoffs"
	else:
		var name := Session.league_name if Session.league_name != "" else "League"
		t = '"%s" %s' % [name, "Playoffs" if playoffs else "Season"]
	return t + suffix

## format_team_name (0x29c75): "First Last", "F. Last" when wider than `width`, cut to fit
func format_name(first: String, last: String, width: int) -> String:
	var s := last
	if first != "":
		s = first + " " + last
		if scr.textwidth(s) > width:
			s = first.left(1) + ". " + last
	while s.length() > 0 and scr.textwidth(s) > width:
		s = s.left(s.length() - 1)
	return s

static func _team_name(r: PackedByteArray) -> String:
	if cstr(r, 0, 5).to_upper().begins_with("ANA"):
		return "Mighty Ducks of Anaheim"
	return cstr(r, 5, 21)

static func _player_name(k: PackedByteArray) -> String:
	var name := ("%s %s" % [cstr(k, 3, 16), cstr(k, 0x13, 16)]).strip_edges()
	return "#%d %s" % [k[1], name] if k[1] < 100 else name

## a value kept in tenths, the goals against average in hundredths, the save percentage in thousandths
static func _tenths(v: int) -> String:
	return "%d.%d" % [v / 10, v % 10]

static func _average(v: int) -> String:
	return "%d.%02d" % [v / 100, v % 100]

static func _pct(v: int) -> String:
	return "%d.%03d" % [v / 1000, v % 1000] if v > 999 else ".%03d" % v

## a table of a page; "ids" has what a row stands for: a team, a player's KEY.DB record, null for
## a heading
static func _table(headers: Array, active: int) -> Dictionary:
	return {"headers": headers, "cells": [], "ids": [], "active": active, "spread": true}

static func _add(t: Dictionary, id: Variant, cells: Array) -> void:
	t["ids"].append(id)
	t["cells"].append(cells.map(func(c): return str(c)))

# ---------------------------------------------------------------------------------------------
# the standings (standings_table 0x27080)
# ---------------------------------------------------------------------------------------------

## a conference (0 west, 1 east): its two divisions
func standings_table(conference: int) -> Dictionary:
	var rows: Array = []            # per team: short name, division, GP, W, L, T, GF, GA, PTS, PCT
	var d := team_file()
	var stride := team_stride()
	for t in 26:
		var r := d.slice(t * stride, t * stride + 0x34)
		var gp := b8(r, 0x28)
		var w := b8(r, 0x29)
		var tie := b8(r, 0x2b)
		var pts := w * 2 + tie
		var pct := (gp + pts * 1000) / (gp * 2) if gp != 0 else 0
		rows.append([cstr(r, 0x1a, 13), b8(r, 0x27), gp, w, b8(r, 0x2a), tie, s16(r, 0x2c), s16(r, 0x2e), pts, pct])
	var order := range(26)
	# cmp_standings: division, points, games played (fewer first), wins, goals for, goals against
	order.sort_custom(func(a: int, b: int) -> bool:
		var ra: Array = rows[a]
		var rb: Array = rows[b]
		if ra[1] != rb[1]:
			return ra[1] < rb[1]
		if ra[8] != rb[8]:
			return ra[8] > rb[8]
		if ra[2] != rb[2]:
			return ra[2] < rb[2]
		if ra[3] != rb[3]:
			return ra[3] > rb[3]
		if ra[6] != rb[6]:
			return ra[6] > rb[6]
		if ra[7] != rb[7]:
			return ra[7] < rb[7]
		return a < b)
	var names := Exe.str_table(0xc68bc, 4)
	var first := conference * 2
	# (the first division's name stands in the header, so that a conference fits the page)
	var out := _table([names[first], "GP", "W", "L", "T", "GF", "GA", "PTS", "PCT"], 7)
	var division := first
	for t: int in order:
		var row: Array = rows[t]
		if (row[1] % 4) / 2 != conference or not (Session.stats_league or row[2] != 0):
			continue
		if row[1] % 4 != division:
			division = row[1] % 4
			_add(out, null, [names[division]])
		_add(out, t, [row[0]] + row.slice(2, 9) + [_pct(row[9])])
	return out

# ---------------------------------------------------------------------------------------------
# the team tables (team_stats_screen 0x235be)
# ---------------------------------------------------------------------------------------------

const TEAM_HEADERS := [["W", "L", "T", "GF"], ["W", "L", "T", "GA"], ["Short-handed", "Goals against", "Killed %"],
	["Advantages", "Goals", "Scored %"], ["PIM", "PIM a game"]]

## kind: 0 scoring, 1 defense, 2 penalty killing, 3 power play, 4 penalties, 5 standings by conference
func team_table(kind: int) -> Dictionary:
	# the teams, their records and values, sorted as the original gathers them (StatsSort)
	var sched := PackedByteArray()
	if Session.stats_playoffs:
		sched = data("schedule.db" if Session.stats_league else "lssched.db")
	var got := StatsSort.team_table(kind, Session.stats_playoffs, Session.stats_league, team_file(), sched)
	var st: StatsSort = got["sorter"]
	var teams: Array = got["teams"]
	var recs: Array = []
	for e in teams.size():
		recs.append(st.teams.slice(e * 0x4c, e * 0x4c + 0x4c))
	if kind == 5:
		return _conference_table(recs, teams, got)
	var blk := team_block()
	var heads: Array = TEAM_HEADERS[kind].duplicate()
	if kind < 2 and Session.stats_playoffs:
		heads.erase("T")
	var out := _table([source_title(""), "GP"] + heads, 1 + heads.size())
	var rank := 1
	for k: int in got["order"]:
		var r: PackedByteArray = recs[k]
		if not Session.stats_league and b8(r, blk) == 0:
			continue
		var row := ["%d. %s" % [rank, _team_name(r)], b8(r, blk)]
		match kind:
			0, 1:
				row.append_array([b8(r, blk + 1), b8(r, blk + 2)])
				if not Session.stats_playoffs:
					row.append(b8(r, blk + 3))
				row.append(u16(r, blk + (4 if kind == 0 else 6)))
			2:
				row.append_array([u16(r, blk + 0xe), u16(r, blk + 0xc), _tenths(st.values[k])])
			3:
				row.append_array([u16(r, blk + 0xa), u16(r, blk + 8), _tenths(st.values[k])])
			4:
				row.append_array([u16(r, blk + 0x10), _tenths(st.values[k])])
		_add(out, teams[k], row)
		rank += 1
	return out

## Team Standings by conference: the teams of each conference (the order of the '93 - '94
## standings comes from unk_c6af8 / unk_c6b30; a league's and the play-offs' are sorted, in a
## league a team of the other division moved up to second: StatsSort.team_table)
func _conference_table(recs: Array, teams: Array, got: Dictionary) -> Dictionary:
	var blk := team_block()
	var out := _table([source_title(""), "GP", "Wins" if Session.stats_playoffs else "PTS"], 2)
	for side in ["west", "east"]:
		if not recs.is_empty():
			_add(out, null, ["Western Conference" if side == "west" else "Eastern Conference"])
		var rank := 1
		for k: int in got[side]:
			# the '93 - '94 lists name teams (99 none); a league's and the play-offs' name elements
			if not Session.stats_playoffs and not Session.stats_league:
				k = teams.find(k)
			if k < 0:
				continue
			var r: PackedByteArray = recs[k]
			if not Session.stats_league and b8(r, blk) == 0:
				continue
			if rank == 9 and not Session.stats_playoffs:
				_add(out, null, ["Below the playoff line"])
			_add(out, teams[k], ["%d. %s" % [rank, _team_name(r)], b8(r, blk),
				b8(r, blk + 1) if Session.stats_playoffs else b8(r, blk + 1) * 2 + b8(r, blk + 3)])
			rank += 1
	return out

# ---------------------------------------------------------------------------------------------
# the leaders (stats_table 0x25b24)
# ---------------------------------------------------------------------------------------------

const LEADER_HEADERS := [["PTS"], ["PTS"], ["PTS"], ["PTS", "PPG"], ["PTS", "SHG"], ["PTS", "+/-"], ["PTS", "PIM"],
	["PTS", "Shots", "Shot %"], ["MIN", "GA", "GAA"], ["MIN", "W", "L", "T"], ["MIN", "GA", "SA", "PCT"]]

## kind: 0 points, 1 goals, 2 assists, 3 power play goals, 4 short handed goals, 5 plus/minus,
## 6 penalty minutes, 7 shooting percentage, 8 goals against average, 9 wins, 10 save percentage
func leaders_table(kind: int) -> Dictionary:
	# the 20 leaders as the original gathers them (StatsSort.leaders)
	var goalie := kind >= 8
	var res := StatsSort.leaders(kind, Session.stats_playoffs, Session.stats_league, team_file(), data("key.db"), stats_file())
	var st: StatsSort = res["sorter"]
	var td := team_file()
	var stride := team_stride()
	var heads: Array = LEADER_HEADERS[kind].duplicate()
	if kind == 9 and Session.stats_playoffs:
		heads.erase("T")
	heads = [source_title(""), "Team", "Pos", "GP"] + ([] if goalie else ["G", "A"]) + heads
	var by: String = ["PTS", "G", "A", "PPG", "SHG", "+/-", "PIM", "Shot %", "GAA", "W", "PCT"][kind]
	var out := _table(heads, heads.find(by))
	for e: int in res["order"]:
		var k: PackedByteArray = res["keys"][e]
		var r := _block(st, e, goalie)
		var row := [_player_name(k), cstr(td, k[0] * stride + 0x1a, 13), char(k[2]), s16(r, 0)]
		if goalie:
			row.append(u16(r, 0xc))
		else:
			row.append_array([u16(r, 2), u16(r, 4), u16(r, 6)])
		match kind:
			3:
				row.append(u16(r, 8))
			4:
				row.append(u16(r, 0xa))
			5:
				row.append(s16(r, 0x10))
			6:
				row.append(u16(r, 0xc))
			7:
				row.append_array([u16(r, 0xe), _tenths(st.values[e])])
			8:
				row.append_array([u16(r, 0xe), _average(u16(r, 0x10))])
			9:
				row.append_array([u16(r, 2), u16(r, 4)])
				if not Session.stats_playoffs:
					row.append(u16(r, 6))
			10:
				row.append_array([u16(r, 0xe), u16(r, 0x12), _pct(u16(r, 0x14))])
		_add(out, k, row)
	return out

## the season's or the play-offs' half of element e of the sorter's skaters or goalies
static func _block(st: StatsSort, e: int, goalie: bool) -> PackedByteArray:
	var size := 0x36 if goalie else 0x2f
	var half := 0x16 if goalie else 0x12
	var at := e * size + (half if st.playoffs else 0)
	return (st.goalies if goalie else st.skaters).slice(at, at + half)

# ---------------------------------------------------------------------------------------------
# a team's players (player_stats_screen 0x244e2)
# ---------------------------------------------------------------------------------------------

func _roster_record(team: int) -> PackedByteArray:
	return data("teams.db").slice(team * 0x2e8, (team + 1) * 0x2e8)

## the roster of a team of TEAMS.DB with the statistics of the source: skaters by points, goalies
## by goals against average (StatsSort.roster)
func roster_table(team: int, goalie: bool) -> Dictionary:
	var res := StatsSort.roster(_roster_record(team), Session.stats_playoffs, Session.stats_league, data("key.db"), stats_file())
	var heads := ["Goalie", "GP", "MIN", "GAA", "W", "L", "T", "GA", "SA", "PCT"] if goalie else \
		["Player", "Pos", "GP", "G", "A", "PTS", "Shots", "PIM", "+/-"]
	if goalie and Session.stats_playoffs:
		heads.erase("T")
	var out := _table(heads, heads.find("GAA" if goalie else "PTS"))
	var slots: Array = res["goalie_roster" if goalie else "skater_roster"]
	for e: int in res["goalies" if goalie else "skaters"]:
		var k: PackedByteArray = res["keys"][slots[e]]
		var r := _block(res["sorter"], e, goalie)
		if goalie:
			_add(out, k, [_player_name(k)] + _goalie_cells(r, not Session.stats_playoffs))
		else:
			_add(out, k, [_player_name(k), char(k[2]), s16(r, 0), u16(r, 2), u16(r, 4), u16(r, 6), u16(r, 0xe), u16(r, 0xc), s16(r, 0x10)])
	return out

static func _goalie_cells(r: PackedByteArray, ties: bool) -> Array:
	return [s16(r, 0), u16(r, 0xc), _average(u16(r, 0x10)), u16(r, 2), u16(r, 4)] + ([u16(r, 6)] if ties else []) \
		+ [u16(r, 0xe), u16(r, 0x12), _pct(u16(r, 0x14))]

# ---------------------------------------------------------------------------------------------
# the player and goalie cards (player_card_screen 0x21cde, goalie_card_screen 0x22581)
# ---------------------------------------------------------------------------------------------

const POSITIONS := {0x43: "Center", 0x44: "Defense", 0x4c: "Left wing", 0x52: "Right wing", 0x47: "Goaltender"}

## the page of a KEY.DB record: the season and the play-offs, and in "ratings" [name, value]
func card_page(k: PackedByteArray) -> Dictionary:
	var goalie := k[2] == 0x47
	var off := stats_offset(k)
	var st := stats_file().slice(off, off + (0x36 if goalie else 0x28)) if off >= 0 else PackedByteArray()
	st.resize(0x36)
	var att_off := k.decode_s32(0x24)
	var att := data("att.db").slice(att_off, att_off + 0x14)
	att.resize(0x14)
	var whose := ('"%s"' % Session.league_name) if Session.stats_league else "'93 - '94"
	var t := _table([whose] + (["GP", "MIN", "GAA", "W", "L", "T", "GA", "SA", "PCT"] if goalie else
		["GP", "G", "A", "PTS", "PIM", "+/-", "PPG", "SHG", "Shots", "Pct"]), -1)
	for half in 2:
		var r := st.slice(half * (0x16 if goalie else 0x12))
		var row := ["Playoffs" if half else "Season"]
		if goalie:
			row.append_array(_goalie_cells(r, true))
			if half:
				row[6] = ""                 # (no ties in the play-offs)
		else:
			var shots := u16(r, 0xe)
			var pct := (u16(r, 2) * 1000 + shots / 2) / shots if shots != 0 else 0
			row.append_array([s16(r, 0), u16(r, 2), u16(r, 4), u16(r, 6), u16(r, 0xc), s16(r, 0x10), u16(r, 8), u16(r, 0xa), shots, _tenths(pct)])
		_add(t, null, row)
	var ratings := [["Glove" if goalie else "Shoots", "Right" if att[0] == 0 else "Left"]]
	var names := Exe.str_table(0xc6a64, 14)
	var idx := Exe.bytes(0xc6a9c, 14)
	for i in 14:
		ratings.append([names[i].left(1) + names[i].substr(1).to_lower(), str((att[idx[i]] + 5) * 5 if idx[i] < att.size() else 0)])
	return {"photo": PhotoBg.GEM_HUB, "table": t, "ratings": ratings, "paint": _paint_ratings.bind(ratings),
		"title": "%s, %s, %s" % [_player_name(k), POSITIONS.get(k[2], ""), cstr(team_file(), k[0] * team_stride() + 0x1a, 13)],
		"hints": [["extra", "Write to a file"], ["escape", "Back"]]}

## the ratings under the card's table, in three columns
func _paint_ratings(on: MenuSheet, ratings: Array) -> void:
	const TOP := 380
	const PITCH := 60
	const W := MenuSheet.FULL / 3
	var rows := ceili(ratings.size() / 3.0)
	on._rect(MenuPaint.X - 16, TOP - 16, MenuSheet.FULL + 32, (rows + 1) * PITCH + 32, MenuPaint.PANEL)
	on._text("Ratings", MenuPaint.X + 24, TOP + 10, MenuView.AMBER, MenuPaint.BODY)
	for i in ratings.size():
		var x := MenuPaint.X + i / rows * W
		var y := TOP + (i % rows + 1) * PITCH + 10
		on._text(ratings[i][0], x + 24, y, MenuPaint.SOFT, MenuPaint.BODY)
		on._text(ratings[i][1], x + W - 60 - on.v.tw(ratings[i][1], MenuPaint.BODY), y, MenuView.WHITE, MenuPaint.BODY)

func player_card_screen(k: PackedByteArray) -> void:
	var p := card_page(k)
	fe.sheet.begin()
	while true:
		fe.sheet.page(p)
		match await fe.sheet.wait():
			"extra":
				await menu_output_current_data(card_text(p))
			"confirm", "escape":
				break
	await fe.sheet.keys_up()

# ---------------------------------------------------------------------------------------------
# the pages: a view is a row of tables, one a tab
# ---------------------------------------------------------------------------------------------

const VIEWS := {
	"standings": ["Western conference", "Eastern conference"],
	"teams": ["Standings", "Scoring", "Defense", "Penalty killing", "Power play", "Penalties"],
	"skaters": ["Points", "Goals", "Assists", "PP goals", "SH goals", "+/-", "PIM", "Shot %"],
	"goalies": ["Goals against average", "Wins", "Save percentage"],
	"roster": ["Players", "Goalies"],
}

## the statistics there are: [play-offs, league]
func sources() -> Array:
	return [[false, false], [true, false]] + ([[false, true], [true, true]] if Session.league != null else [])

func next_source() -> Array:
	var all := sources()
	return all[(all.find([Session.stats_playoffs, Session.stats_league]) + 1) % all.size()]

func set_source(playoffs: bool, league: bool) -> void:
	Session.stats_playoffs = playoffs
	Session.stats_league = league
	forget_files()
	_mark_source()

## the marks of the Statistics Type list of a menu bar (glyph 1 the source shown, 2 the others)
func _mark_source() -> void:
	var of := {0xc67b1: [false, false], 0xc67d1: [true, false], 0xc6811: [false, true], 0xc6831: [true, true], 0xc6871: [true, true]}
	for addr: int in of:
		var it := Menus.at(addr)
		it.text = ("\u0001" if of[addr] == [Session.stats_playoffs, Session.stats_league] else "\u0002") + it.text.substr(1)

## the table of a view's tab and its title in full (a roster is `team`'s)
func view_table(view: String, tab: int, team := -1) -> Dictionary:
	match view:
		"standings":
			return standings_table(tab)
		"teams":
			return team_table(posmod(tab - 1, 6))       # (kind 5, the standings, comes first)
		"roster":
			return roster_table(team, tab == 1)
	return leaders_table(tab + (8 if view == "goalies" else 0))

func view_title(view: String, tab: int, team := -1) -> String:
	match view:
		"standings":
			return source_title(" Standings")
		"teams":
			return source_title(Exe.str_table(0xc6b70, 6)[posmod(tab - 1, 6)])
		"roster":
			return "%s, %s" % [_team_name(_roster_record(team)), source_title("")]
	return source_title(Exe.str_ptr(0xc6c14 + (tab + (8 if view == "goalies" else 0)) * 4))

func view_page(view: String, tab: int, team := -1) -> Dictionary:
	var t := view_table(view, tab, team)
	if t["ids"].is_empty():
		_add(t, null, ["No statistics here."])
	var next := next_source()
	# (the open tab says which table it is and its first header the season; six and more tabs leave
	# the title little room)
	var title: String = {"teams": "Teams", "skaters": "Players", "goalies": "Goalies"}.get(view, view_title(view, tab, team))
	return {"photo": PhotoBg.GEM_HUB, "title": title,
		"tabs": VIEWS[view], "tab": tab, "table": t,
		"hints": [["move", "Move"], ["confirm", "Players" if view in ["standings", "teams"] else "Card"], ["page", "Table"],
			["special", source_title("", next[0], next[1])], ["extra", "To a file"], ["escape", "Back"]]}

## the next row up or down that is no heading, round the ends; -1 when there is none
static func step(ids: Array, sel: int, dir: int) -> int:
	for i in ids.size():
		sel = posmod(sel + dir, ids.size())
		if ids[sel] != null:
			return sel
	return -1

## a view until it is left: a team opens its players, a player his card
func _browse(view: String, tab: int, team := -1) -> void:
	var sheet := fe.sheet
	var p := {}
	var sel := 0
	sheet.begin()
	while true:
		if p.is_empty():
			p = view_page(view, tab, team)
			sel = step(p["table"]["ids"], -1, 1)
		p["sel"] = sel
		sheet.page(p.duplicate())
		var ids: Array = p["table"]["ids"]
		var a: String = await sheet.wait()
		var at: int = sheet.pointed["row"]
		if at >= 0 and ids[at] != null:
			sel = at
		elif at >= 0:
			fe.ui.keys.clear()              # (a click on a heading chooses nothing)
		if sheet.pointed["tab"] >= 0:
			tab = sheet.pointed["tab"]
			p = {}
		match a:
			"north", "south":
				sel = step(ids, sel, -1 if a == "north" else 1)
			"west", "east", "prev", "next":
				tab = posmod(tab + (-1 if a in ["west", "prev"] else 1), VIEWS[view].size())
				p = {}
			"special":
				set_source.callv(next_source())
				p = {}
			"extra":
				await menu_output_current_data(view_text(view, tab, team))
			"confirm":
				if sel >= 0 and ids[sel] is int:
					var shown := next_source()
					await _browse("roster", 0, ids[sel])
					if next_source() != shown:
						p = {}
				elif sel >= 0:
					await player_card_screen(ids[sel])
			"escape":
				break
	await sheet.keys_up()

## a view from the menus; 2: their screen is to be drawn again
func _open(view: String, tab: int, team := -1) -> int:
	await fe._on_sheet(func(): await _browse(view, tab, team))
	return 2

## a team's players and goalies
func player_stats_screen(team: int) -> int:
	return await _open("roster", 0, team)

# ---------------------------------------------------------------------------------------------
# the entries of the menus, by the names of the executable's menu records
# ---------------------------------------------------------------------------------------------

func _source(playoffs: bool, league: bool) -> int:
	set_source(playoffs, league)
	return 0

func stats_source_9394_season() -> int:
	return _source(false, false)

func stats_source_9394_playoffs() -> int:
	return _source(true, false)

func stats_source_league_season() -> int:
	return _source(false, true)

func stats_source_league_playoffs() -> int:
	return _source(true, true)

func stats_source_league_season_playoffs() -> int:
	return _source(true, true)

func team_stats_standings() -> int:
	return await _open("teams", 0)

func team_stats_scoring() -> int:
	return await _open("teams", 1)

func team_stats_defense() -> int:
	return await _open("teams", 2)

func team_stats_penalty_killing() -> int:
	return await _open("teams", 3)

func team_stats_power_play() -> int:
	return await _open("teams", 4)

func team_stats_penalties() -> int:
	return await _open("teams", 5)

func leaders_points() -> int:
	return await _open("skaters", 0)

func leaders_goals() -> int:
	return await _open("skaters", 1)

func leaders_assists() -> int:
	return await _open("skaters", 2)

func leaders_pp_goals() -> int:
	return await _open("skaters", 3)

func leaders_sh_goals() -> int:
	return await _open("skaters", 4)

func leaders_plus_minus() -> int:
	return await _open("skaters", 5)

func leaders_penalty_minutes() -> int:
	return await _open("skaters", 6)

func leaders_shooting_pct() -> int:
	return await _open("skaters", 7)

func leaders_gaa() -> int:
	return await _open("goalies", 0)

func leaders_wins() -> int:
	return await _open("goalies", 1)

func leaders_save_pct() -> int:
	return await _open("goalies", 2)

func exh_hub_stats() -> int:
	return await _open("standings", 0)

func hub_stats() -> int:
	return await _open("standings", 0)

# ---------------------------------------------------------------------------------------------
# writing the page to a file
# ---------------------------------------------------------------------------------------------

## a table as text, its columns under one another
static func table_text(t: Dictionary) -> String:
	var rows: Array = [t["headers"]] + t["cells"]
	var widths := []
	for c in t["headers"].size():
		widths.append(rows.reduce(func(w, r): return maxi(w, str(r[c]).length()) if c < r.size() else w, 0))
	var out := ""
	for r: Array in rows:
		var line := str(r[0]).rpad(widths[0])
		for c in range(1, r.size()):
			line += "  " + str(r[c]).lpad(widths[c])
		out += line.rstrip(" ") + "\n"
	return out

## what the page shows; the standings and a team's players with both their tabs, as the original
## had them on one screen
func view_text(view: String, tab: int, team := -1) -> String:
	var tables := [0, 1] if view in ["standings", "roster"] else [tab]
	return view_title(view, tab, team) + "\n\n" + "\n".join(tables.map(func(i): return table_text(view_table(view, i, team))))

static func card_text(p: Dictionary) -> String:
	return "%s\n\n%s\n%s" % [p["title"], table_text(p["table"]), table_text({"headers": ["Ratings", ""], "cells": p["ratings"]})]

## menu_output_current_data (0x18d7f): the text of the page into NAME.OUT (export_stats_dialog)
func menu_output_current_data(text: String) -> void:
	var name: String = await fe.text_entry_dialog("Name of the file", 8, 5)
	if fe.entry_key == 0x1b or name == "":
		return
	name = name.to_upper() + ".OUT"
	var path := "user://" + name
	if FileAccess.file_exists(path) and await fe.sheet.ask(["There is already a file %s." % name, "Write over it?"], ["No", "Yes"]) != 1:
		return
	if not preload("res://loaders/SafeFile.gd").write(path, text.to_utf8_buffer()):
		await fe.sheet.ask(["The file could not be written."])
		return
	await fe.sheet.ask(["The statistics are in the file %s" % name, "in the game's data folder."])
