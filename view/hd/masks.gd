extends RefCounted
# The goalies' own masks, made from real photos by tools/masks.sh. A goalie without one keeps the plain mask in
# his team's colors that live.gdshader paints. Found by his name, as in faces.gd, but never in another set: a
# mask belongs to a club and a season. `team` is his Database.TeamInfo, null where nobody knows it.
const Faces := preload("res://view/hd/faces.gd")
static var _books := {}         # folder -> {name in small letters, or "name (team)": {file, shape, shell, cage}}
static var _of := -1            # the Faces.fresh that they are from

# Of NHL 94-95. The project keeps them outside the pack, like the faces.
static func folder() -> String:
	var own := ProjectSettings.globalize_path("res://private/masks")
	return own if OS.has_feature("editor") and DirAccess.dir_exists_absolute(own) else HdAssets.root + "/masks"

static func _book(place: String) -> Dictionary:
	if _of != Faces.fresh:
		_of = Faces.fresh
		_books.clear()
	if not _books.has(place):
		_books[place] = {}
		var file := place.path_join("masks.json")
		var json := JSON.new()
		if FileAccess.file_exists(file) and json.parse(FileAccess.get_file_as_string(file)) == OK:
			var all = json.data
			if all is Dictionary and all.get("version") == 1 and all.get("masks") is Dictionary:
				_books[place] = all.masks
	return _books[place]

# [his row, its folder], [{}, ""] for a goalie without one
static func find(called: String, team) -> Array:
	if team == null:
		return [{}, ""]
	var places := [folder()]
	var code: String = team.abbrev.strip_edges()
	var pack: RosterPacks.Pack = RosterPacks.of(team.roster_set)
	if pack != null:
		places = HdAssets.pictures(pack, "masks")
		places = [places[0] if FileAccess.file_exists(places[0] + "/masks.json") else places[1]]
		code = pack.teams[team.source].code if team.source >= 0 and team.source < pack.teams.size() else ""
	elif team.roster_set > RosterSets.ORIGINAL:
		return [{}, ""]
	var name := called.to_lower()
	for place: String in HdAssets.looks(pack, "masks") + places:
		for key in ["%s (%s)" % [name, code.to_lower()], name]:
			var row = _book(place).get(key)
			if row is Dictionary:
				return [row, place]
	return [{}, ""]

static func wear(ink: ShaderMaterial, called: String, team = null) -> void:
	var found := find(called, team)
	var own: Dictionary = found[0]
	var page: Texture2D = Faces.picture(str(own.file), found[1]) if str(own.get("file", "")) != "" else null
	ink.set_shader_parameter("own_mask", page != null)
	ink.set_shader_parameter("mask_page", page)
	ink.set_shader_parameter("birdcage", own.get("shape") == "helmet")
	# Another goalie may have had this place before him: without a color it is the shader's own again.
	for part in ["shell", "cage"]:
		var c := str(own.get(part, ""))
		ink.set_shader_parameter(part + "_color", Vector4(Color.html(c).r, Color.html(c).g, Color.html(c).b, 1) if Color.html_is_valid(c) else null)
