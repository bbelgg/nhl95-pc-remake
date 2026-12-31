extends RefCounted
# The faces that tools/faces.sh made from photos. A man without one keeps the painted face of
# live.gdshader. By his name, so that he has it in every roster, shift, replay and match.
static var _book = null         # name in small letters -> {file, photo, skin, hair, brow, iris, look, locks}, null before it is read
static var _pictures := {}      # file -> texture, or null where it cannot be read

# The project keeps them outside the pack, like the logos.
static func folder() -> String:
	var own := ProjectSettings.globalize_path("res://private/faces")
	return own if OS.has_feature("editor") and DirAccess.dir_exists_absolute(own) else HdAssets.root + "/faces"

static func book() -> Dictionary:
	if _book == null:
		_book = {}
		var file := folder() + "/faces.json"
		if FileAccess.file_exists(file):
			var all = JSON.parse_string(FileAccess.get_file_as_string(file))
			if all is Dictionary and all.get("version") == 1 and all.get("faces") is Dictionary:
				_book = all.faces
	return _book

static func refresh() -> void:
	_book = null
	_pictures.clear()

static func picture(file: String) -> Texture2D:
	if not _pictures.has(file):
		var img := Image.new()
		var path := folder().path_join(file.get_file())
		var small := not FileAccess.file_exists(path)      # a pack to download has them as WebP
		var bytes := FileAccess.get_file_as_bytes(path.get_basename() + ".webp" if small else path)
		if bytes.is_empty() or (img.load_webp_from_buffer(bytes) if small else img.load_png_from_buffer(bytes)) != OK:
			_pictures[file] = null
		else:
			img.generate_mipmaps()
			_pictures[file] = ImageTexture.create_from_image(img)
	return _pictures[file]

static func wear(ink: ShaderMaterial, called: String) -> void:
	var own = book().get(called.to_lower())
	var page: Texture2D = picture(str(own.get("file"))) if own is Dictionary else null
	ink.set_shader_parameter("own_face", page != null)
	ink.set_shader_parameter("face", page)
	# Another man may have had this place before him: without a color it is the shader's own again.
	for part in ["skin", "hair", "brow", "iris"]:
		var c := str(own.get(part)) if page != null else ""
		ink.set_shader_parameter(part + "_color", tone(Color.html(c)) if Color.html_is_valid(c) else null)

	var ways := str(own.get("look", "")).split_floats(" ", false) if page != null else PackedFloat64Array()
	var known := ways.size() == 8
	ink.set_shader_parameter("look", Vector4(ways[0], ways[1], ways[2], ways[3]) if known else null)
	ink.set_shader_parameter("gaze", Vector4(ways[4], ways[5], ways[6], ways[7]) if known else null)
	ink.set_shader_parameter("locks", clampf(str(own.get("locks", "0")).to_float(), 0.0, 1.0) if page != null else 0.0)

# Has he a face of his own? Then no visor covers it.
static func has(called: String) -> bool:
	var own = book().get(called.to_lower())
	return own is Dictionary and picture(str(own.get("file"))) != null

# The photo itself, for the goal card. Null for a man without one.
static func photo(called: String) -> Texture2D:
	var own = book().get(called.to_lower())
	return picture(str(own.photo)) if own is Dictionary and own.get("photo") is String else null

static func tone(c: Color) -> Vector3:
	return Vector3(c.r, c.g, c.b)
