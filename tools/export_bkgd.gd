extends SceneTree
## Asset exporter: SHPI image shapes to full-color PNGs.
## Run: godot --path . --headless --script tools/export_bkgd.gd -- BANK SHAPE OUTFILE [PALSHAPE] [PALBANK]
## Defaults preserve the original Tonight's Lineups export (CTBKGD bkgd, !pal).
##
## Batch mode for the NHL 95 Image Gallery (called by setup.sh / setup.ps1):
##   godot --path . --headless --script tools/export_bkgd.gd -- --gallery
## extracts the nine original gallery images from the user's own game files
## into assets/exports/ with the exact names FrontMenu.gallery_source() expects.
## The images are rendered and validated (9 files, 640x480) in a staging
## directory that lives INSIDE assets/exports/ (same filesystem, so publishing
## is a plain rename rather than a cross-device move), every destination is
## preflighted before anything is published, and only files that were absent are
## created. A pre-existing file that differs from the extracted image is a
## conflict: nothing is published and the run exits non-zero, so a stale,
## truncated or user-created file is never reported as a successful extraction.
## If a publish operation fails partway, the files created by that run are rolled
## back. Byte-identical existing files are left untouched, so user-created files
## and the five project-owned gem*.png menu backgrounds are never overwritten.

## The nine gallery images: [bank, shape, output file name, palette shape,
## palette bank]. The palette bank is empty when the image bank carries its own
## palette; the palette shape is empty to use the first palette shape found.
## These mappings reproduce the gallery art exactly as the original game draws
## it (verified byte-for-byte against the historical exports).
const GALLERY := [
	["ctbkgd", "bkgd", "ctbkgd_bkgd.png", "!pal", ""],
	["easndesk", "desk", "easndesk_desk.png", "!pal", ""],
	["eadesk0", "desk", "eadesk0_desk.png", "!pal", ""],
	["eadesk1", "desk", "eadesk1_desk.png", "!pal", ""],
	["eadesk2", "desk", "eadesk2_desk.png", "!pal", ""],
	["arena", "rink", "arena_rink.png", "!pal", ""],
	["embnhl", "bkgd", "embnhl_bkgd.png", "!pal", "embpal"],
	["embscup", "bkgd", "embscup_bkgd.png", "!pal", "embpal"],
	["lockroom", "room", "lockroom_room.png", "!p01", ""],
]
const GALLERY_DIR := "assets/exports"
## Staging directory, relative to GALLERY_DIR. Keeping it inside the destination
## directory makes publishing a same-filesystem rename (no cross-device EXDEV /
## cross-volume move failures). The leading dot hides it from a directory listing.
const GALLERY_STAGE := ".gallery_staging"
const GALLERY_W := 640
const GALLERY_H := 480

## Exit codes of --gallery, consumed by setup.sh / setup.ps1.
const EXIT_OK := 0
const EXIT_SOURCES := 1
const EXIT_CONFLICT := 2
const EXIT_PUBLISH := 3

func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() > 0 and args[0] == "--gallery":
		_gallery()
		return
	var bank_name := "ctbkgd" if args.size() < 1 else args[0]
	var shape_name := "bkgd" if args.size() < 2 else args[1]
	var out_path := GALLERY_DIR + "/ctbkgd_bkgd.png" if args.size() < 3 else args[2]
	var pal_name := "!pal" if args.size() < 4 else args[3]
	var pal_bank := bank_name if args.size() < 5 else args[4]
	var gf: Node = _game_files()
	if gf == null:
		quit(2)
		return
	var bank: Shpi = Shpi.parse(gf.read_bank(bank_name))
	if bank == null:
		print("export: no bank " + bank_name)
		quit(2)
		return
	var s: Shpi.Shape = bank.find(shape_name)
	if s == null or not s.is_image():
		print("export: no image shape " + shape_name + " in " + bank_name)
		quit(2)
		return
	print("export: shape %s %dx%d at (%d,%d)" % [shape_name, s.width, s.height, s.x, s.y])
	var pal := _palette(gf, bank, bank_name, pal_name, pal_bank)
	var img := _render(s, pal)
	DirAccess.make_dir_recursive_absolute(out_path.get_base_dir())
	var err := img.save_png(out_path)
	print("export: saved %d pixels -> %s (%s)" % [s.width * s.height, out_path, error_string(err)])
	quit(0 if err == OK else 2)

func _game_files() -> Node:
	var GF = load("res://autoload/GameFiles.gd")
	var gf: Node = GF.new()
	gf.use_data = false
	var dir := OS.get_environment("NHL_GAME_DIR")
	if dir == "" or not DirAccess.dir_exists_absolute(dir):
		dir = GF.repository_game_dir()
	if dir != "":
		gf.set_game_dir(dir, false)
	if not gf.available():
		print("export: no game files (set NHL_GAME_DIR or run setup)")
		return null
	return gf

## Palette of an image bank: its own palette shape, else the first palette
## shape it carries, else the named palette shape of a separate palette bank.
func _palette(gf: Node, bank: Shpi, bank_name: String, pal_name: String, pal_bank: String) -> PackedByteArray:
	if pal_bank == "" or pal_bank == bank_name:
		var own: Shpi.Shape = bank.find(pal_name) if pal_name != "" else null
		if own == null:
			for s in bank.shapes:
				if s.palette.size() > 0:
					own = s
					break
		if own != null:
			return Screen8.shape_palette(own)
		print("export: no palette shape in " + bank_name)
		return PackedByteArray()
	var data: PackedByteArray = gf.read_bank(pal_bank)
	var pb: Shpi = Shpi.parse(data)
	if pb == null:
		print("export: no palette bank " + pal_bank)
		return PackedByteArray()
	var ps: Shpi.Shape = pb.find(pal_name) if pal_name != "" else null
	if ps == null:
		for s in pb.shapes:
			if s.palette.size() > 0:
				ps = s
				break
	if ps == null:
		print("export: no palette shape in " + pal_bank)
		return PackedByteArray()
	return Screen8.shape_palette(ps)

func _render(s: Shpi.Shape, pal: PackedByteArray) -> Image:
	var img := Image.create_empty(s.width, s.height, false, Image.FORMAT_RGBA8)
	for y in s.height:
		for x in s.width:
			var v: int = s.pixels[y * s.width + x]
			if v == 0xff:
				img.set_pixel(x, y, Color(0, 0, 0, 0))
			else:
				img.set_pixel(x, y, Color.from_rgba8(pal[v * 3] * 255 / 63, pal[v * 3 + 1] * 255 / 63, pal[v * 3 + 2] * 255 / 63))
	return img

## Extract all nine gallery images. Render + validate all nine into staging, then
## preflight every destination before publishing anything. Exit 0 on success,
## EXIT_SOURCES if the sources are unusable, EXIT_CONFLICT if a pre-existing file
## differs from the extracted image, EXIT_PUBLISH if publication itself failed.
func _gallery() -> void:
	var gf: Node = _game_files()
	if gf == null:
		_gallery_missing()
		quit(EXIT_SOURCES)
		return
	var out_dir := ProjectSettings.globalize_path(GALLERY_DIR)
	if DirAccess.make_dir_recursive_absolute(out_dir) != OK and not DirAccess.dir_exists_absolute(out_dir):
		print("gallery: cannot create output directory " + GALLERY_DIR)
		quit(EXIT_SOURCES)
		return
	# Staging inside the destination directory: publishing is then a
	# same-filesystem rename, not a cross-device move that can fail outright.
	var stage := out_dir.path_join(GALLERY_STAGE)
	_dir_clear(stage)
	DirAccess.make_dir_recursive_absolute(stage)
	var banks := {}
	var failed := ""
	for e in GALLERY:
		var bank_name: String = e[0]
		var shape_name: String = e[1]
		var file_name: String = e[2]
		var pal_name: String = e[3]
		var pal_bank: String = e[4]
		if not banks.has(bank_name):
			var data: PackedByteArray = gf.read_bank(bank_name)
			var b: Shpi = Shpi.parse(data)
			if b == null:
				failed = "%s: bank missing or not an SHPI shape bank (%d bytes)" % [bank_name, data.size()]
				break
			banks[bank_name] = b
		var bank: Shpi = banks[bank_name]
		var s: Shpi.Shape = bank.find(shape_name)
		if s == null or not s.is_image():
			failed = "%s: no image shape %s" % [bank_name, shape_name]
			break
		if s.width != GALLERY_W or s.height != GALLERY_H:
			failed = "%s/%s: unexpected size %dx%d (expected %dx%d)" % [bank_name, shape_name, s.width, s.height, GALLERY_W, GALLERY_H]
			break
		var pal := _palette(gf, bank, bank_name, pal_name, pal_bank)
		if pal.size() < 768:
			failed = "%s: no usable palette (shape %s, palette bank %s)" % [bank_name, pal_name, pal_bank if pal_bank != "" else bank_name]
			break
		var img := _render(s, pal)
		var err := img.save_png(stage.path_join(file_name))
		if err != OK:
			failed = "%s: cannot write %s (%s)" % [bank_name, file_name, error_string(err)]
			break
		print("gallery: %s <- %s/%s %dx%d" % [file_name, bank_name, shape_name, s.width, s.height])
	if failed != "":
		print("gallery: FAILED: " + failed)
		_dir_clear(stage)
		_gallery_missing()
		quit(EXIT_SOURCES)
		return
	var names := []
	for e in GALLERY:
		names.append(e[2])
	# Preflight every destination before creating any of them: absent or
	# byte-identical is publishable, anything else is a conflict.
	var plan := {}
	var conflicts := []
	var pre := _preflight(stage, out_dir, names, plan, conflicts)
	if pre == PREFLIGHT_STAGING_ERROR:
		print("gallery: FAILED: a staged image could not be read back; nothing was published")
		_dir_clear(stage)
		quit(EXIT_PUBLISH)
		return
	if pre == PREFLIGHT_CONFLICT:
		for c in conflicts:
			print("gallery: conflict: %s (differs from the extracted image; left untouched)" % out_dir.path_join(c))
		print("gallery: FAILED: %d pre-existing file(s) conflict; nothing was published. Move or" % conflicts.size())
		print("gallery: remove those files and re-run if you want the extracted images.")
		_dir_clear(stage)
		quit(EXIT_CONFLICT)
		return
	var created: Array = []
	if not _publish(stage, out_dir, names, plan, created):
		# Publish failed partway: remove only what this run created, so the
		# gallery is left exactly as it was (pre-existing files untouched).
		var removed := _rollback(created)
		print("gallery: FAILED: publication rolled back (%d of %d created file(s) removed)" % [removed, created.size()])
		_dir_clear(stage)
		quit(EXIT_PUBLISH)
		return
	_dir_clear(stage)
	var unchanged := 0
	for n in names:
		if plan.get(n, "") == "unchanged":
			unchanged += 1
	print("gallery: published %d images to %s (%d unchanged)" % [names.size(), GALLERY_DIR, unchanged])
	quit(EXIT_OK)

func _gallery_missing() -> void:
	print("gallery: the NHL 95 Image Gallery stays empty until the original")
	print("gallery banks (CTBKGD, EASNDESK, EADESK0-2, ARENA, EMBNHL, EMBSCUP,")
	print("LOCKROOM, EMBPAL) are supplied with your own copy of the game.")

## Preflight result codes.
const PREFLIGHT_OK := 0
const PREFLIGHT_CONFLICT := 1
const PREFLIGHT_STAGING_ERROR := 2

## Decide, for each of the nine outputs, whether it may be published. An absent
## destination is "new"; a destination byte-identical to the staged image is
## "unchanged" and is left alone; any other existing file is a conflict, which is
## reported with its exact path and aborts publication. This runs before any
## destination is written, so no stale, truncated, zero-byte or user-created file
## can be counted as a successful extraction.
func _preflight(stage: String, out_dir: String, names: Array, plan: Dictionary, conflicts: Array) -> int:
	var staged := 0
	for n in names:
		var src := stage.path_join(n)
		var fresh := FileAccess.get_file_as_bytes(src)
		if fresh.is_empty():
			print("gallery: staged file missing: " + src)
			return PREFLIGHT_STAGING_ERROR
		staged += 1
		var dst := out_dir.path_join(n)
		if not FileAccess.file_exists(dst):
			plan[n] = "new"
			continue
		if FileAccess.get_file_as_bytes(dst) == fresh:
			plan[n] = "unchanged"
			continue
		conflicts.append(n)
	print("gallery: staged %d image(s); %d to write, %d unchanged, %d conflict(s)" % [staged, plan.values().count("new"), plan.values().count("unchanged"), conflicts.size()])
	return PREFLIGHT_OK if conflicts.is_empty() else PREFLIGHT_CONFLICT

## Move the staged images into place. Staging and destination share a filesystem,
## so this is a rename. Only "new" destinations are written; "unchanged" ones are
## skipped. `created` records every destination successfully written by this run
## so that a later failure can roll back exactly those files and nothing else.
func _publish(stage: String, out_dir: String, names: Array, plan: Dictionary, created: Array) -> bool:
	for n in names:
		if plan.get(n, "") != "new":
			continue
		var src := stage.path_join(n)
		var dst := out_dir.path_join(n)
		if FileAccess.file_exists(dst):
			# Appeared after preflight (another process); never overwrite it.
			print("gallery: skipped %s (appeared during publication; not ours)" % n)
			continue
		var err := DirAccess.rename_absolute(src, dst)
		if err != OK:
			print("gallery: cannot publish %s (%s)" % [out_dir.path_join(n), error_string(err)])
			return false
		created.append(dst)
		print("gallery: wrote %s" % out_dir.path_join(n))
	return true

## Undo this run's publication: remove only the destinations recorded in
## `created` (files that were absent at preflight and were renamed in by us).
## Pre-existing files and unrelated files are never touched. Returns how many
## were removed.
func _rollback(created: Array) -> int:
	var removed := 0
	for p in created:
		if FileAccess.file_exists(p):
			if DirAccess.remove_absolute(p) == OK:
				removed += 1
			else:
				print("gallery: rollback could not remove %s" % p)
	return removed

func _dir_clear(path: String) -> void:
	var d := DirAccess.open(path)
	if d == null:
		return
	d.list_dir_begin()
	var n := d.get_next()
	while n != "":
		if not d.current_is_dir():
			d.remove(n)
		n = d.get_next()
	d.list_dir_end()
	DirAccess.remove_absolute(path)
