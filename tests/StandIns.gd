extends RefCounted
## Invented stand-ins for the four roster packs that the repository does not have: the same IDs, set numbers,
## sizes and team codes, but made-up towns (except for the clubs of the original game), men, ratings and
## colours. Made anew for every test run, always the same. private/test.sh runs the tests with the real
## packs instead.

const RI := preload("res://rosters/RosterImport.gd")
const NI := preload("res://rosters/NosewebImport.gd")
const DIR := "user://stand_ins/"
const SETS := [
	{"id": "smliiga9293", "set": 1, "name": "SM-Liiga 92-93", "tag": "SM94", "short": "SM", "logos_also": "SM27", "lineup_intro": true,
		"teams": "HIFK HPK ILV JOK JYP KAL KES LUK REI TAP TPS ASS KAR JOKP"},
	{"id": "smliiga2627", "set": 2, "name": "SM-Liiga 26-27", "tag": "SM27", "short": "SM27", "lineup_intro": true,
		"teams": "ASS HIFK HPK ILV JOK JUK JYP KAL KAR KES KOO LUK PEL SAI SPO TAP TPS"},
	# (a code with a number is that club of the original game, in its colours of the other side)
	{"id": "nhl2627", "set": 3, "name": "NHL 26-27", "tag": "NHL27", "short": "NHL27", "lineup_intro": false,
		"teams": "BOS=0 BUF=1 CGY=2 CHI=3 DET=4 EDM=5 CAR LA=7 DAL=8 MTL=9 NJ=10 NYI=11 NYR=12 OTT=13 PHI=14 PIT=15 COL STL=17 SJ=18 TB=19 "
			+ "TOR=20 UTA SEA MIN ANA=24 FLA=25 NSH CBJ VAN=21 VGK WSH=22 WPG=23"},
	{"id": "intl2627", "set": 4, "name": "International 26-27", "tag": "INT", "short": "INT27", "lineup_intro": true,
		"teams": "CAN CZE FIN RUS SWE USA SUI"},
]
const FIRST := ["Aro", "Ben", "Cai", "Dan", "Eli", "Fin", "Gus", "Hal", "Ivo", "Jon", "Kit", "Leo", "Max"]
const LAST := ["Ash", "Birch", "Cedar", "Dune", "Elm", "Fjord", "Glen", "Hill", "Isle", "Juniper", "Knoll"]
const TAIL := ["", "son", "man", "ley", "by", "ton", "er", "well", "field", "wick", "stad"]
const COLORS := ["ffffff", "db0024", "00246d", "ffdb00", "000000", "006d49"]
const ROLES := ["body", "body_lower", "sleeve", "shoulder", "shoulder_stripe", "elbow1", "elbow2", "elbow3", "bottom1", "bottom2",
	"bottom3", "pants", "pants_stripe", "socks", "sock1", "sock2", "helmet", "equipment"]

## Writes them and makes them the game's packs.
static func install() -> void:
	for set_row: Dictionary in SETS:
		_write(set_row)
	RosterPacks.places = [DIR]
	RosterPacks.refresh()

static func _write(set_row: Dictionary) -> void:
	var dice := RandomNumberGenerator.new()
	dice.seed = set_row.set
	var original := RosterSets.exhibition_database(RosterSets.ORIGINAL)
	var dir: String = DIR + set_row.id + "/"
	DirAccess.make_dir_recursive_absolute(dir)
	var teams := []
	var defs := []
	var men := []
	var kits := {}
	var home := PackedByteArray()
	var away := PackedByteArray()
	for word: String in set_row.teams.split(" "):
		var t := teams.size()
		var code := word.get_slice("=", 0)
		var row := {"code": code}
		var colors := [COLORS[1 + t % 5], COLORS[(t + 2 + t / 5) % 6], COLORS[0]]
		if "=" in word:
			row.merge({"original": int(word.get_slice("=", 1)), "swap": true})
		else:
			home.append_array(_colors([colors[2], colors[0], colors[1]]))
			away.append_array(_colors([colors[0], colors[2], colors[1]]))
			kits[code] = {"stripe": "BAND", "pads": "BARS", "leather": "ece7dc",
				"home": _jersey(colors[2], colors[0], colors[1]), "road": _jersey(colors[0], colors[2], colors[1])}
		teams.append(row)
		var club := original.load_team(row.original) if row.has("original") else null
		defs.append({"slot": t, "source_team": t, "abbr": code, "city": club.city if club else "Testville %d %s" % [set_row.set, code],
			"name": club.name if club else "Testers " + code})
		for i in 25:
			men.append(_man(dice, set_row.set, t, i))
	var made := NI.build(defs, men, {})
	var info := set_row.duplicate()
	info.merge({"format": RosterPacks.FORMAT, "version": 1, "teams": teams, "kits": kits, "files": {}}, true)
	for n: String in RosterPacks.DATABASES:
		_file(dir + n.to_lower() + ".db", made[n], info.files)
	_file(dir + "homepals.bin", home, info.files)
	_file(dir + "awaypals.bin", away, info.files)
	_file(dir + "pack.json", JSON.stringify(info).to_utf8_buffer(), {})

## 14 forwards, 8 defenders and 3 goalies, each with a number and a name of his own. The first lines are the best.
static func _man(dice: RandomNumberGenerator, set_number: int, team: int, i: int) -> Dictionary:
	var n := set_number * 1000 + team * 25 + i
	var man := {"team": team, "order": i, "goalie": i >= 22, "pos": "F" if i < 14 else ("D" if i < 22 else "G"),
		"first": FIRST[n % 13], "last": LAST[n % 11] + TAIL[(n / 11) % 11], "jno": 2 + i * 3 if i < 22 else [1, 30, 35][i - 22],
		"wgt": dice.randi_range(3, 12), "hf": dice.randi_range(0, 15), "glh": dice.randi_range(0, 1)}
	var level := 12 - (i / 3 * 2 if i < 14 else ((i - 14) / 2 if i < 22 else 0))
	for field: String in NI.SCALED_FIELDS:
		man[field] = clampi(level + dice.randi_range(-2, 2), 2, 15)
	return man

static func _jersey(body: String, trim: String, second: String) -> Array:
	return [body, trim, body, trim, second, body, trim, body]

static func _colors(from: Array) -> PackedByteArray:
	var roles := {}
	for i in ROLES.size():
		roles[ROLES[i]] = NI.hex_pc("#" + from[0 if ROLES[i] in ["body", "body_lower", "sleeve", "socks", "helmet"] else 1 + i % 2])
	return NI.role_record(roles, PackedByteArray())

static func _file(path: String, data: PackedByteArray, sums: Dictionary) -> void:
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_buffer(data)
	f.close()
	sums[path.get_file()] = FileAccess.get_sha256(path)
