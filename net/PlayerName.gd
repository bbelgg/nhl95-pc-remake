class_name PlayerName
extends RefCounted
## The name a player has online (docs/ONLINE.md): the one typed here (user://online.cfg), else in
## the browser the one of the invite (the nhl95_name cookie, tools/web/nhl95-web.nginx), else on the
## desktop the computer's user name, else "Player": such a player is asked for a name on the Online
## page (the one shared invite names nobody).

const PATH := "user://online.cfg"
const COOKIE := "nhl95_name"
const MAX_LEN := 16
const NOBODY := "Player"           # a player without a name

## a name as the menu's font and dialogs have it: ' ' to 'z', no more than MAX_LEN
static func clean(name: String) -> String:
	var out := ""
	for c in name.strip_edges():
		var k := c.unicode_at(0)
		if k >= 0x20 and k <= 0x7a:
			out += c
	return out.left(MAX_LEN).strip_edges()

static func current(path := PATH) -> String:
	var name := saved(path)
	if name == "":
		name = from_cookie(_cookies()) if OS.has_feature("web") else clean(OS.get_environment("USER"))
	return name if name != "" else NOBODY

## the name typed here, "" without one
static func saved(path := PATH) -> String:
	var cfg := ConfigFile.new()
	if cfg.load(path) != OK:
		return ""
	return clean(str(cfg.get_value("player", "name", "")))

static func save(name: String, path := PATH) -> void:
	var cfg := ConfigFile.new()
	cfg.load(path)
	cfg.set_value("player", "name", clean(name))
	cfg.save(path)

## the invite's name in a page's cookies ("a=1; nhl95_name=ann"), "" without it
static func from_cookie(cookies: String) -> String:
	for part in cookies.split(";", false):
		var pair := part.strip_edges()
		if pair.begins_with(COOKIE + "="):
			return clean(pair.substr(COOKIE.length() + 1))
	return ""

static func _cookies() -> String:
	var page = JavaScriptBridge.get_interface("document")
	return str(page.cookie) if page != null else ""
