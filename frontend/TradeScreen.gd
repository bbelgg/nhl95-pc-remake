class_name TradeScreen
extends RefCounted
## The trade page of a league (line_editor 0x3ff52, team_roster_screen 0x3e9d2): the two teams'
## rosters left and right (line_editor_load_roster, sorted by cmp_player_names) and between them the
## trade, two players of each team at most. Confirm on a player puts him into the trade or takes him
## out again. A goalie goes only for a goalie, so when exactly one of a pair is one the other is
## taken out. Returns the four roster slots (0xff empty; 0 and 1 of the first team go for 2 and 3 of
## the second), null for Esc or when a roster cannot be read.

var fe: FrontEnd
var ids := [0, 0]
var names := ["", ""]
var lists := [[], []]             # unk_ddd8c / unk_ddff4: the entries [position, number, slot, name, last name], sorted
var shirts := PackedByteArray([0xff, 0xff, 0xff, 0xff])   # the roster slots in the trade

func _init(f: FrontEnd) -> void:
	fe = f

## the rosters read; false when one cannot be
func load_teams(teams: PackedByteArray, key_db: PackedByteArray, a: int, b: int) -> bool:
	ids = [a, b]
	for s in 2:
		var r = Trade.roster(teams, key_db, ids[s])
		if r == null:
			return false
		Clib.qsort(r, NameSort.cmp_player_names_b, 0x16)
		lists[s] = r.filter(func(e): return e[0] != "")
		names[s] = Database.cstring(teams, ids[s] * Trade.TEAM + 0x1a, 13)
	return true

func run(teams: PackedByteArray, key_db: PackedByteArray, a: int, b: int) -> Variant:
	if not load_teams(teams, key_db, a, b):
		return null
	var sheet := fe.sheet
	var col := 0
	var rows := [0, trade_rows().size() - 1, 0]       # the chosen row of each list
	sheet.begin()
	while true:
		sheet.page(page(col, rows))
		var a_: String = await sheet.wait()
		var at := LeagueScreens.list_at(sheet)
		if not at.is_empty():
			col = at[0]
			rows[col] = at[1]
		var notice := []
		match a_:
			"north", "south":
				if col != 1:
					rows[col] = posmod(rows[col] + (-1 if a_ == "north" else 1), lists[col / 2].size())
			"west", "east":
				col = clampi(col + (-1 if a_ == "west" else 1), 0, 2)
			"special":
				await fe.stats.player_stats_screen(ids[col / 2])
				sheet.begin()
			"confirm":
				if col != 1:
					if not toggle(col / 2, rows[col]):
						notice = ["Two players of a team can be traded at a time."]
				elif ready():
					await sheet.keys_up()
					return shirts
				else:
					notice = ["Each player needs one from the other team.", "A goalie is traded only for a goalie."]
			"start":
				if ready():
					await sheet.keys_up()
					return shirts
				notice = ["Each player needs one from the other team.", "A goalie is traded only for a goalie."]
			"escape":
				await sheet.keys_up()
				return null
		if not notice.is_empty():
			await sheet.ask(notice)
	return null

## a player into the trade, or out of it when he is there; false when his team has no place left
func toggle(s: int, row: int) -> bool:
	var e: Array = lists[s][row]
	var mine := [s * 2, s * 2 + 1]
	for k in mine:
		if shirts[k] == e[2]:
			shirts[k] = 0xff
			return true
	var free := mine.filter(func(k): return shirts[k] == 0xff)
	if free.is_empty():
		return false
	# opposite a player of his own kind, else where nobody waits, else in place of the wrong kind
	var goalie: bool = e[0] == "G"
	for want in 2:
		for k in free:
			var p: int = (k + 2) % 4
			if (shirts[p] != 0xff and is_goalie(1 - s, shirts[p]) == goalie) if want == 0 else shirts[p] == 0xff:
				shirts[k] = e[2]
				return true
	shirts[free[0]] = e[2]
	shirts[(free[0] + 2) % 4] = 0xff
	return true

func entry(s: int, slot: int) -> Array:
	for e: Array in lists[s]:
		if e[2] == slot:
			return e
	return []

func is_goalie(s: int, slot: int) -> bool:
	var e := entry(s, slot)
	return not e.is_empty() and e[0] == "G"

## line_editor_done: both places of a pair filled or both empty, and somebody in the trade
func ready() -> bool:
	for k in 2:
		if (shirts[k] == 0xff) != (shirts[k + 2] == 0xff):
			return false
	return shirts[0] != 0xff or shirts[1] != 0xff

func trade_rows() -> Array:
	var out := []
	for k in 2:
		out.append(MenuSheet.row("%s trade" % ["First", "Second"][k], "", "head", false))
		for s in 2:
			var e := entry(s, shirts[k + s * 2])
			out.append(MenuSheet.row(names[s] + ":", "%s %d %s" % [e[0], e[1], e[3]] if not e.is_empty() else "-", "text"))
	out.append(MenuSheet.row("Trade", "", "start"))
	return out

func page(col: int, rows: Array) -> Dictionary:
	var out := []
	for s in 2:
		out.append({"x": [80, 1280][s], "w": 560, "head": names[s], "sel": rows[s * 2] if col == s * 2 else -1,
			"rows": lists[s].map(func(e): return MenuSheet.row("%s %2d %s" % [e[0], e[1], e[3]], "In the trade" if e[2] in shirts.slice(s * 2, s * 2 + 2) else ""))})
	out.insert(1, {"x": 660, "w": 600, "head": "The trade", "rows": trade_rows(), "sel": rows[1] if col == 1 else -1})
	return {"photo": PhotoBg.GEM_HUB, "title": "Trade: %s and %s" % names, "lists": out, "paint": LeagueScreens.paint_lists,
		"hints": [["arrows", "Move"], ["confirm", "Into the trade or out"], ["special", "Statistics"], ["start", "Trade"], ["escape", "Cancel"]]}
