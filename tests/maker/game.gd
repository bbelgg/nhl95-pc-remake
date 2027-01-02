extends SceneTree
# Reads pairs of packs and compares what the game makes of them: started by tests/maker/game.mjs.

func _initialize() -> void:
	run.call_deferred()

func run() -> void:
	var Packs = load("res://rosters/RosterPacks.gd")
	var Data = load("res://loaders/Database.gd")
	var tests = load("res://tests/suites/PackFormatTests.gd").new()
	var bad := 0
	var given := OS.get_cmdline_user_args()
	var lines: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(given[0]))
	var looks = Packs.Pack.new()
	var said: String = Packs.read(given[1] + "/", looks)
	var right: bool = said == "" and looks.looks_for == "harbor_league" and looks.contents == {"logos": [1, 6], "faces": [0, 120], "masks": [0, 12]}
	print("ok   looks for the teams of a pack" if right else "FAIL looks: %s %s %s" % [said, looks.looks_for, looks.contents])
	bad += int(not right)
	given = given.slice(2)
	for i in range(0, given.size(), 2):
		var packs := []
		var wrong := ""
		for k in 2:
			if given[i + k] == "-":
				continue
			var pack = Packs.Pack.new()
			wrong += Packs.read(given[i + k] + "/", pack)
			packs.append(pack)
		var what := "%s as format %d" % [packs[-1].id, packs[-1].format]
		if wrong == "" and packs.size() == 2:
			var told := []
			for pack in packs:
				var files: Dictionary = tests._spaced(pack)
				var db = Data.open(pack.data.TEAMS, pack.data.KEY, pack.data.ATT)
				told.append(range(pack.teams.size()).map(func(t: int) -> Dictionary: return tests._told(db.load_team(t), pack, t, files)))
			for t in told[0].size():
				for key: String in told[0][t]:
					if t >= told[1].size() or told[0][t][key] != told[1][t][key]:
						wrong += "%s of %s differ. " % [key, packs[0].teams[t].code]
			for key in ["teams", "contents"] if packs[0].format == packs[1].format else ["teams"]:
				if packs[0].get(key) != packs[1].get(key):
					wrong += "%s differ. " % key
			for side in ["HOME", "AWAY"]:
				if packs[0].data[side] != packs[1].data[side]:
					wrong += "the classic colors differ. "
			for t in packs[0].teams.size():
				if kit(packs[0], t) != kit(packs[1], t):
					wrong += "the jerseys of %s differ. " % packs[0].teams[t].code
			if packs[1].format == packs[0].format and packs[0].digest != packs[1].digest:
				wrong += "the checksum differs. "
		if wrong == "" and lines.has(given[i + 1]):
			var db = Data.open(packs[-1].data.TEAMS, packs[-1].data.KEY, packs[-1].data.ATT)
			for t in packs[-1].teams.size():
				var made := Array(db.load_team(t).line_table.slice(0, 40))
				var shown: Array = lines[given[i + 1]][t].map(func(v: float) -> int: return int(v))
				if made != shown:
					wrong += "the lines of %s are %s, and the page shows %s. " % [packs[-1].teams[t].code, made, shown]
			what += ", lines too"
		print("FAIL %s: %s" % [what, wrong.left(600)] if wrong != "" else "ok   %s, %d teams" % [what, packs[-1].teams.size()])
		bad += int(wrong != "")
	quit(mini(bad, 1))

# The jerseys of a team; finished packs have those of an old club under its code of 1994-95
func kit(pack, t: int) -> String:
	var team: Dictionary = pack.teams[t]
	var old: String = load("res://view/hd/styles.gd").KITS.keys()[team.original] if team.original >= 0 and pack.format == 1 else team.code
	var found: Dictionary = pack.kits.get(team.code, pack.kits.get(old, {}))
	var parts := []
	for key: String in ["stripe", "pads", "leather", "gloves", "home", "road"]:
		parts.append(found.get(key))
	return str(parts).to_lower()
