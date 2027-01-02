extends RefCounted
# The faces that tools/faces.sh made from photos. A man without one keeps the painted face of
# live.gdshader. By his name, so that he has it in every shift, replay and match. A roster pack can have
# faces of its own (its folder faces/): they are for its teams only and come before the general ones, as
# a man looked different in another season. `team` is the man's Database.TeamInfo, null where nobody knows it.
static var _book = null         # name in small letters -> {file, photo, skin, hair, brow, iris, look, locks}, null before it is read. A man whose photo
                                # is too poor for a face has no file: only the goal card, his skin and his hair
static var _packs := {}         # folder of a pack's faces -> the same; also "name (team)", where two men share a name
static var _pictures := {}      # file -> texture, or null where it cannot be read
static var fresh := 0           # goes up when all is read anew, for masks.gd

# The project keeps them outside the pack, like the logos.
static func folder() -> String:
	var own := ProjectSettings.globalize_path("res://private/faces")
	return own if OS.has_feature("editor") and DirAccess.dir_exists_absolute(own) else HdAssets.root + "/faces"

static func book() -> Dictionary:
	if _book == null:
		_book = _read(folder())
	return _book

static func _read(place: String) -> Dictionary:
	var file := place.path_join("faces.json")
	var json := JSON.new()
	if FileAccess.file_exists(file) and json.parse(FileAccess.get_file_as_string(file)) == OK:
		var all = json.data
		if all is Dictionary and all.get("version") == 1 and all.get("faces") is Dictionary:
			return all.faces
	return {}

static func refresh() -> void:
	_book = null
	_packs.clear()
	_pictures.clear()
	fresh += 1

# [his row of a book, the folder of its pictures: "" the general one]. [{}, ""] when he has no such picture.
# `part`: "file", his face on the ice, or "photo"
static func _find(called: String, team, part := "file") -> Array:
	var name := called.to_lower()
	var pack: RosterPacks.Pack = RosterPacks.of(team.roster_set) if team != null else null
	var books := HdAssets.looks(pack, "faces") if pack != null or (team != null and team.roster_set == RosterSets.ORIGINAL) else []
	var code: String = team.abbrev.strip_edges() if team != null else ""
	if pack != null:
		var places := HdAssets.pictures(pack, "faces")
		books.append(places[0] if FileAccess.file_exists(places[0] + "/faces.json") else places[1])
		code = pack.teams[team.source].code if team.source >= 0 and team.source < pack.teams.size() else ""
	for place: String in books:
		if not _packs.has(place):
			_packs[place] = _read(place)
		for key in ["%s (%s)" % [name, code.to_lower()], name]:
			var own = _packs[place].get(key)
			if not own is Dictionary:
				continue
			if picture(str(own.get(part)), place) != null:
				return [own, place]
			if own.get("none") == true:      # taken out of the pack: no general one in its place
				return [{}, ""]
			# He is this man. With only a photo here he keeps his general face, unless the pack has two of his name.
			if picture(str(own.get("photo" if part == "file" else "file")), place) != null and (part == "photo" or key != name):
				return [{}, ""]
	var row = book().get(name)
	return [row, ""] if row is Dictionary and picture(str(row.get(part))) != null else [{}, ""]

# `place`: the folder, "" the general one
static func picture(file: String, place := "") -> Texture2D:
	var key := file if place == "" else place.path_join(file.get_file())
	if not _pictures.has(key):
		var img := Image.new()
		var path := (folder() if place == "" else place).path_join(file.get_file())
		var small := not FileAccess.file_exists(path)      # a build has them as WebP
		path = path.get_basename() + ".webp" if small else path
		var bytes := FileAccess.get_file_as_bytes(path) if FileAccess.file_exists(path) else PackedByteArray()
		if bytes.is_empty() or (img.load_webp_from_buffer(bytes) if small else img.load_png_from_buffer(bytes)) != OK:
			_pictures[key] = null
		else:
			img.generate_mipmaps()
			_pictures[key] = ImageTexture.create_from_image(img)
	return _pictures[key]

static func wear(ink: ShaderMaterial, called: String, team = null) -> void:
	var found := _find(called, team)
	var own: Dictionary = found[0]
	var page: Texture2D = picture(str(own.file), found[1]) if not own.is_empty() else null
	if page == null:
		own = _find(called, team, "photo")[0]
	ink.set_shader_parameter("own_face", page != null)
	ink.set_shader_parameter("face", page)
	# Another man may have had this place before him: without a color it is the shader's own again.
	for part in ["skin", "hair", "brow", "iris"]:
		var c := str(own.get(part, ""))
		ink.set_shader_parameter(part + "_color", tone(Color.html(c)) if Color.html_is_valid(c) else null)

	var ways := str(own.get("look", "")).split_floats(" ", false)
	var known := ways.size() == 8
	for k in ways.size():
		ways[k] = clampf(ways[k], -2.0, 2.0) if is_finite(ways[k]) else 0.0      # as the tool has them
	ink.set_shader_parameter("look", Vector4(ways[0], ways[1], ways[2], ways[3]) if known else null)
	ink.set_shader_parameter("gaze", Vector4(ways[4], ways[5], ways[6], ways[7]) if known else null)
	ink.set_shader_parameter("locks", clampf(str(own.get("locks", "0")).to_float(), 0.0, 1.0))

# Has he a face of his own? Then no visor covers it.
static func has(called: String, team = null) -> bool:
	return not _find(called, team)[0].is_empty()

# The photo itself, for the goal card. Null for a man without one.
static func photo(called: String, team = null) -> Texture2D:
	var found := _find(called, team, "photo")
	return picture(str(found[0].photo), found[1]) if not found[0].is_empty() else null

static func tone(c: Color) -> Vector3:
	return Vector3(c.r, c.g, c.b)
