extends SceneTree
# Tells what is wrong in a roster pack of the readable format (docs/PACKS.md#format-2), all of it at once.
#   $(tools/find-godot.sh) --headless --path . --script tools/check-pack.gd -- <folder of the pack>...

func _initialize() -> void:
	run.call_deferred()

func run() -> void:
	var Packs = load("res://rosters/RosterPacks.gd")
	var Build = load("res://rosters/PackBuild.gd")
	var bad := 0
	var folders := OS.get_cmdline_user_args()
	for given in folders:
		var dir := (given if given.is_absolute_path() else ProjectSettings.globalize_path("res://").path_join(given)).trim_suffix("/") + "/"
		var pack = Packs.Pack.new()
		var wrong: String = Packs.read(dir, pack)
		if pack.format == Packs.READABLE:
			for text in Build.make(dir).warnings:
				print("%s: look at this: %s" % [given, text])
		if wrong != "":
			print("%s: cannot be used: %s" % [given, wrong])
			bad = 1
			continue
		print("%s: %s, version %d, %d teams. It holds %s" % [given, pack.name, pack.version, pack.teams.size(),
			", ".join(pack.contents.keys().map(func(k): return "%s %d/%d" % [k, pack.contents[k][0], pack.contents[k][1]]))])
	if folders.is_empty():
		print("-- <folder of the pack>...")
	quit(bad if not folders.is_empty() else 2)
