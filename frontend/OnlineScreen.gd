class_name OnlineScreen
extends RefCounted
## Play Online: the lobby of the online server (net/LobbyClient.gd, docs/ONLINE.md) as a list of
## rows. Outside a room: create a room with the matchup's teams and settings, practise alone
## against the computer, join one of the listed rooms, or change one's name. In a room: Ready for
## the one who joined, this player's own roster set, team and jersey (Left/Right), for a creator alone
## also the computer's and an invite link (browsers), Start for the creator, Leave. With two
## people the creator can start only when the other is ready, and both see a short countdown.
## Beside them, the same for both players: who sits where with which team (the room's creator
## plays the home team) and what each has chosen for itself (seats()), and the creator's match
## settings. A friend's roster pack that is not here can be had straight from the friend's browser
## (PackShare): "Get ...". When the server starts the match the front menu plays it
## (FrontMenu.open_online) and comes back here.

var lobby: LobbyClient
var choice: Dictionary             # the match setup a created room asks for (FrontMenu.online_choice)
var own: Array                     # this player's own settings if it plays home / away (FrontMenu.online_own)
var route: MatchRoute              # the server or a direct link, for a match of two
var sel := 0
var note := ""                     # the last thing to tell the player (an error, a finished match)
var solo := false                  # the room was made to practise alone: start it at once
var ask_name := false              # the front menu is to ask for the name
var wants_name := false            # this player has none: asked for once there is a connection
var name_path := PlayerName.PATH   # where a typed name and the choice of the way are kept (tests use their own)
var link_base := ""                # the page's address, for invite links ("": not in a browser)
var join_wanted := ""              # the room of an invite link, joined once the lobby has listed
var ready := false                 # "I'm ready" of the one who joined
var _ready_ms := 0                 # when Ready was last sent
var _starting := false             # the creator: the countdown runs, Start follows it
var _count_from := -1              # when this machine saw the countdown begin, -1: none
var _uncount_ms := -RESEND_MS      # when the room was last told that there is none
var _host_ms := -RESEND_MS         # when the creator last told the room's host
var _was_direct := false
var _direct_start := false         # the last start asked for a direct match
var _was_closed := false
var _other_was_ready := false      # (the creator: to see the other becoming ready)

## {set, team, jersey} of this player and, in a room of its leader, of the computer: the wanted value
## here and what was last sent, _send_due keeps the room's in step. {}: nothing chosen
var mine: Dictionary = {}
var cpu: Dictionary = {}
var _mine_sent: Dictionary = {}
var _cpu_sent: Dictionary = {}
var _mine_ms := 0
var _cpu_ms := 0
var gives := true                  # the other one may have the pack this player plays with (PackShare.gives)
var _pack_state := ""              # of PackShare, as last seen
var _pack_note := ""               # why the last one did not come
var _packs_came := false           # one was installed, and the menus do not know yet
var _no_way := false               # the browsers found no way to each other, or the other one does not look for any
var _try_until := -1               # with two in the room: when a try of a way must have begun, -1: there are not two
var _room := ""                    # the room mine and cpu are for
var _seat := -1                    # the seat in it they are for
var _side := -1                    # which of `own` this player brought into the room
var _dbs := {}                     # roster set -> Database (OnlineMatch.set_database)
var _teams := {}                   # roster set -> FrontMenu.team_list
var _sel_key := ""                 # what the selected row does: it keeps the selection when rows come and go

const SEND_MS := 250               # a held key changes the team faster than the lobby should hear
const NO_WAY_MS := 10000           # with two in the room and no try of a direct way: the other one plays another way
const RESEND_MS := 2000            # the room still shows another value: the message was refused or lost
const COUNTDOWN_MS := 3000         # from the creator's Start to the start, with two people
const LINK_NOTE := "Invite link copied. It works for players who have an invite to the game."

func _init(url: String, name: String, setup: Dictionary, client: LobbyClient = null, own_picks: Array = [],
		stun := "") -> void:
	own = own_picks
	lobby = client if client != null else LobbyClient.new(url, name)
	if lobby.by_code:
		route = CodeRoute.new(lobby, lobby.link)
	else:
		route = MatchRoute.new(lobby, DirectLink.new(lobby, stun) if DirectLink.available() else null)
	choice = setup

const ERRORS := {
	"server_host_unavailable": "The server cannot host matches right now.",
	"game_limit": "The server is full. Try again in a while.",
	"server_host_busy": "The server is busy. Try again in a while.",
	"version_mismatch": "That room plays another version of the game. Reload the page and try again.",
	"full": "That room is full.", "gone": "That room is gone.", "no_such_lobby": "That room is gone.",
	"need_players": "The room needs a second player.",
	"too_soon": "Wait a few seconds before starting again.",
	"match_running": "The room's last match is still ending. Wait a moment.",
	"server_full": "The server is full. Try again in a while.",
	"too_many_connections": "Too many connections from here. Close the game's other tabs and try again.",
	"lobby_limit": "There are too many rooms. Try again in a while.",
	"room_limit": "There are too many rooms from here.",
	"server_host_failed": "The server could not start the match. Try again.",
	"relay_unavailable": "The match could not start. Try again.",
	"kicked_recently": "You were removed from that room.",
}

## the rows, as MenuSheet.row, with what they do: action, arg
func rows() -> Array:
	if not lobby.connected() or (lobby.by_code and lobby.lobby_id == ""):
		return ([_row("Try again", "retry")] if lobby.closed() and not lobby.by_code else []) + [_row("Back", "back")]
	var out: Array = []
	if lobby.lobby_id == "":
		out.append(_row("Create a room", "create", null, lobby.server_hosting))
		out.append(_row("Practise against the computer", "solo", null, lobby.server_hosting))
		for l in lobby.lobbies:
			var n := int(l.get("player_count", 0))
			var m := int(l.get("max_slots", 2))
			var busy := bool(l.get("playing", false)) or bool(l.get("in_progress", false))
			# (a free seat beside somebody who plays the computer is one for the next match)
			var free := n < m and (not busy or bool(l.get("next_match_join", false)))
			var ahead := LobbyClient.ahead(l)
			var r := _row("Join %s" % str(l.get("name", "room")), "join", str(l.get("lobby_id", "")), free and ahead == 0)
			r["value"] = ("Reload the page" if ahead > 0 else "Older version") if ahead != 0 \
				else ("Playing, " if busy and free else "") + ("%d of %d" % [n, m] if free or not busy else "Playing")
			out.append(r)
		var name_row := _row("My name", "name")
		name_row["value"] = lobby.display_name
		out.append(name_row)
		if route.link != null:
			out.append(_way_row())
		return out
	if not lobby.is_leader():
		out.append(_row("Wait, not ready yet" if ready else "I'm ready", "ready"))
	if not mine.is_empty():
		out.append(_value("My roster set", RosterSets.roster_set_name(mine["set"]), "my_set"))
		out.append(_value("My team", _team_name(mine), "my_team"))
		out.append(_jersey_row("My jersey", mine, "my_jersey"))
	if _alone_leader():
		var c := _cpu_pick()
		out.append(_value("Computer's roster set", RosterSets.roster_set_name(c["set"]), "cpu_set"))
		out.append(_value("Computer's team", _team_name(c), "cpu_team"))
		out.append(_jersey_row("Computer's jersey", c, "cpu_jersey"))
	out.append_array(_pack_rows())
	if route.link != null and lobby.seated() >= 2 and not lobby.by_code:
		out.append(_way_row())
	if link_base != "" and lobby.seated() < 2:
		out.append(_row("Copy invite link", "link"))
	if lobby.is_leader():
		if _starting:
			out.append(_row("Cancel the start", "start"))
		elif lobby.seated() >= 2:
			out.append(_row("Start the match", "start", null, other_ready() and not lobby.others_play() and not _team_missing()))
		else:
			out.append(_row("Start against the computer", "start", null, not lobby.others_play() and not _team_missing()))
	out.append(_row("Leave the room", "leave"))
	return out

func _jersey_row(label: String, p: Dictionary, action: String) -> Dictionary:
	var r := _value(label, Sim.JERSEY_LABELS[p["jersey"]], action)
	r["swatch"] = KitPreview.color(p["team"], p["set"], p["jersey"])
	return r

func _way_row() -> Dictionary:
	return _value("Always use the server", "On" if route.server_only else "Off", "way")

# the roster packs of the two (PackShare) --------------------------------------------------------

## what the two browsers give each other, null without a connection between them
func _share() -> PackShare:
	return route.link.packs if route.link != null and route.wanted() and route.link.packs.is_open() else null

## the pack of this player's team, when it is one that can be given
func _my_pack() -> RosterPacks.Pack:
	var pack := RosterPacks.of(mine["set"]) if not mine.is_empty() else null
	return pack if PackShare.can_give(pack) else null

static func _pack_here(id: String) -> RosterPacks.Pack:
	for pack: RosterPacks.Pack in RosterPacks.all().values():
		if pack.id.to_lower() == id.to_lower():
			return pack
	return null

## the other player's pack when this game does not have it, or not in that version: PackShare.there. Else {}
func _new_pack() -> Dictionary:
	var share := _share()
	if share == null or share.there.get("id", "") == "":
		return {}
	var here := _pack_here(share.there.id)
	if here == null:
		return share.there
	# one that came with the game gives way only to a newer one (PackInstall)
	var newer: bool = share.there.version > here.version
	return share.there if newer or (here.digest != share.there.digest and PackInstall.is_own(here)) else {}

func _pack_rows() -> Array:
	if lobby.seated() < 2:
		return []
	var out := []
	var share := _share()
	var new := _new_pack()
	var r := {}
	if share != null and share.state in ["asked", "coming", "installing"]:
		r = _row("Getting %s" % (share.name if share.name != "" else str(new.get("name", "the roster pack"))), "get")
		r["value"] = {"asked": "Waiting", "installing": "Installing"}.get(share.state, "%d%%" % floori(share.through * 100.0))
		r["bar"] = share.through
	elif not new.is_empty():
		r = _row("Get %s from %s" % [new.name, _other_name()], "get")
		r["value"] = "version %d, %s" % [new.version, _size(new.bytes)]
	else:
		# its team is here only as it came along with the player
		var team := lobby.pick_at(1 - lobby.my_slot(), _dbs)
		var guest := GuestTeam.of(int(team.get("set", -1)))
		if guest != null and (share.there.get("kept", false) if share != null else route.link == null or route.server_only or _no_way):
			r = _row("Get %s" % guest.name, "get", null, false)
			r["value"] = "%s keeps it" % _other_name() if share != null else "Needs a direct connection"
	if not r.is_empty():
		out.append(r)
	if share != null and _my_pack() != null:
		var going := share.giving.is_empty()
		out.append(_value("My pack: my friend can get it", ("On" if gives else "Off") if going else "Sending, %d%%" % share.giving.told, "give"))
	return out

static func _size(bytes: int) -> String:
	return "%d MB" % roundi(bytes / 1e6) if bytes >= 950000 else "under 1 MB"

## what the selected row of a pack does
func _pack_help(action: String) -> String:
	if action == "give":
		return ("On: %s can get %s from your browser, all its teams, logos and faces." if gives
			else "Off: %s can play against your team, but does not get %s.") % [_other_name(), _my_pack().name]
	if _share().state in ["asked", "coming", "installing"]:
		return "Press again to stop. During a match it waits, and goes on afterwards."
	var new := _new_pack()
	var here := _pack_here(new.id)
	if here == null:
		return "All its teams, logos and faces, straight from %s. You keep it, also for playing offline." % _other_name()
	return "It takes the place of your %s, version %d%s. Leagues go on with the players they have." % [here.name, here.version,
		", and of your changes to it in the Central Registry" if RosterSets.Store.is_edited(here.number) else ""]

const NOT_COME := {
	"gone": "it is no longer offered.", "connection": "the connection broke. Nothing of it was kept.",
	"big": "it is too large.", "damaged": "it came damaged. Try again.",
	"space": "it could not be saved. The storage may be full.", "number": "it has the same set number as a pack that you have.",
}

## once a frame: says what may be had here, and sees what has come
func _work_packs() -> void:
	if route.link == null:
		return
	var share := route.link.packs
	var pack := _my_pack()
	share.kept = pack != null and not gives
	if not gives:
		share.offered = ""
	elif share.giving.is_empty():      # (what is on its way goes on when its owner looks at another team)
		share.offered = pack.id if pack != null else ""
	if route.link.is_open():
		_no_way = false
	elif route.link.state == "failed":
		_no_way = true
	if lobby.seated() < 2:
		_try_until = -1
	elif _try_until < 0:
		_try_until = Time.get_ticks_msec() + NO_WAY_MS
	elif route.link.state == "idle" and Time.get_ticks_msec() > _try_until:
		_no_way = true                 # (the desktop game, or "Always use the server")
	if share.state == _pack_state:
		return
	_pack_state = share.state
	if share.state == "failed":
		_pack_note = "%s: %s" % [share.name if share.name != "" else "The roster pack", NOT_COME.get(share.why, "it cannot be used here.")]
	elif share.state == "done":
		_packs_came = true
		_dbs = {}
		_teams = {}
		_mine_sent = {}                # (told anew: it may be of the pack that was replaced)
		if not mine.is_empty():
			var now := _valid(mine["set"], mine["team"], mine["jersey"])
			mine = now if not now.is_empty() else _valid(RosterSets.ORIGINAL, mine["team"], mine["jersey"])
		note = "%s is here. Its teams are in My roster set." % share.name
		if _sel_key.begins_with("get "):
			_sel_key = _key({"action": "my_set", "arg": null})

## true once after a pack came: the menus have to read the packs anew
func packs_came() -> bool:
	var came := _packs_came
	_packs_came = false
	return came

func _installs() -> bool:
	return route.link != null and route.link.packs.state == "installing"

## what the way means for a player, told before there is any connection
func _way_note() -> String:
	if route.server_only:
		return "Your online matches run on the server. Your browser makes no connection to the other player's, which would show your IP address."
	return "A match between two players goes directly between you when that is faster than the server. Your browsers then see each other's IP address."

## the page as it is now, for MenuSheet.page()
func page() -> Dictionary:
	var r := rows()
	var p := {"title": "Play a friend" if lobby.by_code else "Online", "hints": [["move", "Move"], ["confirm", "Choose"], ["escape", "Back"]]}
	if lobby.connected() and lobby.lobby_id != "":
		p["title"] = lobby.room_name
		p["paint"] = _paint_room
		p["shown"] = {"rows": r, "sel": sel, "seats": seats(), "settings": _room_text(),
			"note": _told(), "hd": KitPreview.hd()}
		if r[clampi(sel, 0, r.size() - 1)]["kind"] == "value":
			p["hints"][1] = ["change", "Change"]
		p["hints"][2] = ["escape", "Leave the room" if lobby.by_code else "Main menu"]
		return p
	p["rows"] = r
	p["sel"] = sel
	if not lobby.connected() or lobby.by_code:
		p["help"] = ["", ("%s\n\n%s" % [note, _no_connection()]).strip_edges()]
		return p
	var about: String = {
		"create": "Another player can join it. It has the teams and settings of Play a game, and you play the home team.",
		"solo": "The same match against the computer, played over the server.",
		"join": "You play the away team. The settings are those of the room's creator.",
		"name": "The name the others see.",
		"way": _way_note(),
	}.get(str(r[clampi(sel, 0, r.size() - 1)]["action"]), "")
	if route.link != null and str(r[clampi(sel, 0, r.size() - 1)]["action"]) in ["create", "join"]:
		about += "\n\n" + _way_note()
	if not lobby.server_hosting:
		about = "The server does not host matches right now."
	elif lobby.lobbies.is_empty():
		about += "\n\nNobody has a room open."
	elif lobby.lobbies.any(func(l): return LobbyClient.ahead(l) > 0):
		about += "\n\nThere is a new version of the game. Reload the page to join the rooms that have it."
	p["help"] = ["Playing as %s" % lobby.display_name, note if note != "" else about]
	return p

func _no_connection() -> String:
	if lobby.by_code:
		return "%s Make a new invite to play again." % lobby.ended if lobby.closed() else "Connected. The room opens when your friend is back on the game's page."
	if not lobby.closed():
		return "Connecting to the online server..."
	if lobby.player_id != "":
		return "The connection to the online server was lost."
	if lobby.error != "":              # (it said why it let nobody in)
		return ERRORS.get(lobby.error, "The server said: %s" % lobby.error)
	return "No connection to the online server."

## the line under the room's rows: the countdown, else the last thing to tell and what is waited for
func _told() -> String:
	if _count_from >= 0:
		var left := COUNTDOWN_MS - (Time.get_ticks_msec() - _count_from)
		return "The match starts in %d..." % clampi(ceili(left / 1000.0), 1, COUNTDOWN_MS / 1000)
	var r := rows()
	if sel >= 0 and sel < r.size() and r[sel].action == "way":
		return WAY_ON if route.server_only else WAY_OFF
	if sel >= 0 and sel < r.size() and r[sel].enabled and r[sel].action in ["get", "give"]:
		return _pack_note if _pack_note != "" and r[sel].action == "get" else _pack_help(r[sel].action)
	var waits := ""
	if _team_missing():
		waits = MISSING
	elif lobby.others_play():
		waits = "%s is playing. You are in the next match." % _other_name() if lobby.seated() >= 2 \
			else "Your last match is still ending."
	elif not lobby.is_leader():
		waits = "Waiting for %s to start." % _leader_name() if ready else "Press \"I'm ready\" when you are."
	elif lobby.seated() >= 2 and not other_ready():
		waits = "Waiting for %s to be ready." % _other_name()
	var kits := seats()
	if note == "" and KitPreview.alike(kits[0][4], kits[1][4]):
		return ("%s %s" % [ALIKE, waits]).strip_edges()
	return ("%s %s" % [note if _pack_note == "" else _pack_note, waits]).strip_edges()

static var MISSING := "Your game does not have the roster set of one of the teams. %s or choose another team." % ("Reload the page" if OS.has_feature("web") else "Update the game")

## a team of the room is not in this game (OnlineMatch.missing_team)
func _team_missing() -> bool:
	var config := OnlineMatch.config(lobby.room_choice())
	return range(2).any(func(k): return OnlineMatch.missing_team(k, config, lobby.seat(k), _dbs))

## the other seated person has pressed Ready
func other_ready() -> bool:
	return bool(lobby.seat(1 - lobby.my_slot()).get("ready", false))

func _other_name() -> String:
	return str(lobby.seat(1 - lobby.my_slot()).get("display_name", "the other player"))

func _leader_name() -> String:
	for k in 2:
		if str(lobby.seat(k).get("player_id", "")) == str(lobby.room.get("host_player_id", "-")):
			return str(lobby.seat(k).get("display_name", "the creator"))
	return "the room's creator"

## home and away: [Home or Away, who sits there, its team, what it has chosen for itself, what it
## wears (KitPreview)]
func seats() -> Array:
	var config := OnlineMatch.config(lobby.room_choice())
	var out := []
	for k in 2:
		var s := lobby.seat(k)
		# the pick this side would play with if the match started now
		var pick := OnlineMatch.side_pick(k, config, lobby.room_choice(), s, _dbs)
		var who := "Waiting for a player" if s.is_empty() else str(s.get("display_name", "?"))
		if bool(s.get("ready", false)) and str(s.get("player_id", "")) != str(lobby.room.get("host_player_id", "")):
			who += " - ready"
		var text := _pick_text(pick)
		if OnlineMatch.missing_team(k, config, s, _dbs):
			var id := OnlineMatch.missing_pack(k, lobby.room_choice(), s)
			text = "A team your game does not have" if id == "" else "Needs the roster pack %s" % id
		out.append([["Home", "Away"][k], who, text, _own_text(pick),
			[pick["team"], pick["set"], pick["jersey"]]])
	return out

const WAY_ON := "On: your matches run on the server, with no connection between your browsers."
const WAY_OFF := "Off: direct when faster. Your browsers then see each other's IP address."
const DIRECT_NOTE := "You are connected directly: your browsers see each other's IP address."

## the match's settings on the room's page, with two people first the way it would go now
func _room_text() -> Array:
	return (route.text() if lobby.seated() >= 2 else []) + settings_text(OnlineMatch.config(lobby.room_choice()))

const ALIKE := "The jerseys look alike: one could change."
const SEAT_H := 160
const KIT_W := 170
const NOTE_H := 88                 # the panel of the line under the rows: two lines of text
const NOTE_GAP := 20

## where the room's n rows start, their pitch and where the line under them starts: the rows close
## up when there are many, so that the line stays above the keys
static func room_layout(n: int) -> Dictionary:
	var top := MenuPaint.TOP + 2 * SEAT_H + 40
	var pitch := mini(MenuSheet.ROW, (MenuPaint.BAR_Y - 4 - NOTE_H - NOTE_GAP - top) / maxi(n, 1))
	return {"top": top, "pitch": pitch, "note": top + n * pitch + NOTE_GAP}

func _paint_room(on: MenuPaint) -> void:
	const BODY := MenuPaint.BODY
	const SMALL := MenuPaint.SMALL
	const X := MenuPaint.X
	const TOP := MenuPaint.TOP
	const W := 1000
	on._rect(X - 16, TOP - 16, W + 32, 2 * SEAT_H + 16, MenuPaint.PANEL)
	var wide := W - 154 - KIT_W
	var both := seats()
	for k in 2:
		var s: Array = both[k]
		var y := TOP + k * SEAT_H
		on._rect(X + W + 8 - KIT_W, y - 8, KIT_W, SEAT_H - 8, KitPreview.ICE)
		KitPreview.draw(on, k, s[4], Vector2(X + W + 8 - KIT_W / 2 + [6, -6][k], y + SEAT_H - 22), SEAT_H - 14)
		on._text(s[0], X + 24, y, MenuView.AMBER, BODY)
		on._text(on.v.elide_text(s[1], wide, BODY), X + 130, y, MenuView.WHITE, BODY)
		on._text(on.v.elide_text(s[2], wide, BODY), X + 130, y + 36, MenuPaint.SOFT, BODY)
		on._wrapped(s[3], X + 130, y + 74, wide, MenuPaint.SOFT, SMALL)
	var r := rows()
	var at := room_layout(r.size())
	var top: int = at["top"]
	var pitch_y: int = at["pitch"]
	on._rect(X - 16, top - 16, W + 32, r.size() * pitch_y + 32, MenuPaint.PANEL)
	for i in r.size():
		on._row(r[i], i, X, top + i * pitch_y, W, pitch_y, BODY, i == sel)
		if r[i].has("bar"):
			on._rect(X + 24, top + (i + 1) * pitch_y - 9, W - 48, 4, MenuPaint.SOFT)
			on._rect(X + 24, top + (i + 1) * pitch_y - 9, roundi((W - 48) * r[i]["bar"]), 4, MenuView.RED_INK if i == sel else MenuView.AMBER)
	var told := _told()
	if told != "":
		var y: int = at["note"]
		on._rect(X - 16, y, W + 32, NOTE_H, MenuPaint.PANEL)
		on._wrapped(told, X + 24, y + 12, W - 48, MenuView.AMBER, BODY)
	var settings := _room_text()
	var x := MenuSheet.SPLIT + 28
	var right := MenuView.W - X - 28
	var pitch := mini(38, (MenuPaint.BAR_Y - TOP - 80) / settings.size())
	on._rect(MenuSheet.SPLIT, TOP - 16, MenuView.W - X - MenuSheet.SPLIT, 56 + settings.size() * pitch + 20, MenuPaint.PANEL)
	on._text("Match settings", x, TOP - 4, MenuView.AMBER, BODY)
	for i in settings.size():
		var y := TOP + 40 + i * pitch
		on._text(settings[i][0], x, y, MenuPaint.SOFT, SMALL)
		on._text(settings[i][1], right - on.v.tw(settings[i][1], SMALL), y, MenuView.WHITE, SMALL)

## the settings of a match (OnlineMatch.config), [[name, value]] with the menus' labels; those of
## each side as home / away
static func settings_text(c: Dictionary) -> Array:
	var on := func(bit: int) -> String: return "On" if int(c.option_flags) & bit != 0 else "Off"
	var period := MatchSettings.PERIOD_SECONDS.find(c.period_length)
	var lines := 0 if int(c.option_flags) & 4 == 0 else (2 if c.line_auto else 1)
	var envelope := MatchSettings.GOALIE_ENVELOPE_LATERAL.find(MatchSettings.goalie_envelope_lateral_for(c.goalie_envelope))
	var both := func(k: String, off: String, yes: String) -> String:
		return "%s / %s" % [yes if c[k + "_home"] else off, yes if c[k + "_away"] else off]
	return [
		["Period length", MatchSettings.PERIOD_OPTIONS[period] + " min" if period >= 0 else "%d seconds" % c.period_length],
		["Penalties", on.call(1)],
		["Offsides", on.call(2)],
		["Line changes", FrontMenu.line_options()[lines]],
		["Two line pass", on.call(8)],
		["Injuries", LeagueSetup.INJURY_OPTIONS[LeagueSetup.injury_mode(c.option_flags)]],
		["Skating speed", MatchSettings.SPEED_LABELS[MatchSettings.speed_for(c.speed)]],
		["Shot power", MatchSettings.SHOT_POWER_LABELS[MatchSettings.shot_power_for(c.shot_power)]],
		["Pass speed", MatchSettings.PASS_SPEED_LABELS[MatchSettings.pass_speed_for(c.pass_speed)]],
		["Shots over the glass", MatchSettings.OVER_GLASS_LABELS[MatchSettings.over_glass_for(c.over_glass_shots)]],
		["Goalie coverage", MatchSettings.GOALIE_ENVELOPE_LABELS[envelope]],
	] + rebounds_text(c) + [
		["Goalie", both.call("goalie", "Auto", "Manual")],
		["Skaters", "%d / %d" % [clampi(c.skaters_home, 0, 5), clampi(c.skaters_away, 0, 5)]],
		["Drop pass", both.call("drop_pass", "Off", "On")],
		["Pass hesitation", both.call("pass_hesitation", "Off", "On")],
		["Shot hesitation", both.call("shot_hesitation", "Off", "On")],
	]

## Goalie rebounds with its percentages; Random ? keeps them secret, Original has none
static func rebounds_text(c: Dictionary) -> Array:
	var mode := MatchSettings.goalie_rebounds_for(c.goalie_rebounds)
	var out := [["Goalie rebounds", MatchSettings.GOALIE_REBOUNDS_LABELS[mode]]]
	if mode != 1 and mode != 2:
		return out
	var p: Array = c.rebound_pcts
	var names := ["Blue line", "Goal crease", "Traffic", "Shot accuracy", "Shot velocity", "Goalie skill"]
	for i in names.size():
		out.append(["   " + names[i], "%d%%" % p[i]])
	return out + [["   To corner / rink / goal", "%d%% / %d%% / %d%%" % [p[6], p[7], 100 - p[6] - p[7]]]]

## what a side's player has chosen for itself (OnlineMatch.side_pick)
func _own_text(p: Dictionary) -> String:
	var lock := int(p.get("lock", Sim.LOCK_FREE))
	var who := ""
	if lock == Sim.LOCK_PLAYER:
		var player := OnlineMatch.team_info(p["set"], p["team"], _dbs).player(p["player"])
		who = " (%s)" % ("%s %s" % [player.first, player.last]).strip_edges()
	return "Cursor: %s   Lines: %s\nPosition lock: %s%s" % [
		Sim.CURSOR_LABELS[Sim.cursor_display_pos(p.get("cursor", Sim.CURSOR_NAME))],
		"edited" if p.has("lines") else "the team's own", Sim.LOCK_LABELS[lock], who]

## the teams ---------------------------------------------------------------------------------

## the teams of a roster set, [[index, name]] by name (FrontMenu.team_list)
func _team_list(set_index: int) -> Array:
	if not _teams.has(set_index):
		_teams[set_index] = FrontMenu.team_list(OnlineMatch.set_database(set_index, _dbs))
	return _teams[set_index]

func _team_name(p: Dictionary) -> String:
	for t in _team_list(p["set"]):
		if t[0] == p["team"]:
			return t[1]
	return "?"

func _pick_text(p: Dictionary) -> String:
	return "%s (%s)" % [_team_name(p), RosterSets.roster_set_name(p["set"])]

## the team a side of a setup has
static func _side_pick(config: Dictionary, k: int) -> Dictionary:
	var side: String = OnlineMatch.SIDES[k]
	return {"set": int(config["set_" + side]), "team": int(config[side]),
		"jersey": clampi(int(config["jersey_" + side]), Sim.JERSEY_HOME, Sim.JERSEY_AWAY)}

## this player's pick as the room gets it: the team chosen here with this player's own settings
## of the side it sat down on; the locked player and the lines only with the team they were made for
func my_pick() -> Dictionary:
	var k := lobby.my_slot()
	var o: Dictionary = own[_side] if _side >= 0 and _side < own.size() else {}
	if mine.is_empty():
		return mine
	var same := OnlineMatch.same_team(o, mine)
	var p := (o if same else mine).duplicate()
	p.erase("jersey")
	if k in [0, 1] and mine.get("jersey", k) != OnlineMatch.own_jersey(k):
		p["jersey"] = mine["jersey"]
	if same:
		return p
	if o.has("cursor"):
		p["cursor"] = o["cursor"]
	if o.has("lock") and o["lock"] != Sim.LOCK_PLAYER:
		p["lock"] = o["lock"]
	return p

## the leader alone in the room: the other side is the computer's, its team the room's choice
func _alone_leader() -> bool:
	return lobby.is_leader() and lobby.seated() == 1 and lobby.my_slot() in [0, 1]

func _cpu_pick() -> Dictionary:
	if not cpu.is_empty():
		return cpu
	return _side_pick(OnlineMatch.config(lobby.room_choice()), 1 - lobby.my_slot())

## the same to choose another one from: not a team that only came with a player who has left (GuestTeam)
func _cpu_own() -> Dictionary:
	var p := _cpu_pick()
	return p if p["set"] < GuestTeam.FIRST else _valid(RosterSets.ORIGINAL, p["team"], p["jersey"])

## Left/Right on the selected row
func change(dir: int) -> void:
	var r := rows()
	if sel < 0 or sel >= r.size():
		return
	match str(r[sel].action):
		"my_set":
			mine = _step_set(mine, dir)
		"my_team":
			mine = _step_team(mine, dir)
		"cpu_set":
			cpu = _step_set(_cpu_own(), dir)
		"cpu_team":
			cpu = _step_team(_cpu_own(), dir)
		"my_jersey":
			mine = _other_jersey(mine)
		"cpu_jersey":
			cpu = _other_jersey(_cpu_own())
		"way":
			route.choose(not route.server_only, name_path)
		"give":
			gives = not gives
			PackShare.let(gives, name_path)

static func _other_jersey(p: Dictionary) -> Dictionary:
	return {"set": p["set"], "team": p["team"], "jersey": 1 - int(p["jersey"])}

func _step_team(p: Dictionary, dir: int) -> Dictionary:
	var teams := _team_list(p["set"])
	if teams.is_empty():
		return p
	# -1: no pairing to skip, two players may have the same team
	return {"set": p["set"], "team": teams[FrontMenu.step_team(FrontMenu.team_pos(teams, p["team"]), -1, dir, teams.size())][0],
		"jersey": p["jersey"]}

## the next roster set this machine has; the team keeps its index where the set has it, as on
## the Exhibition screen
func _step_set(p: Dictionary, dir: int) -> Dictionary:
	var sets := RosterSets.installed()
	for i in range(1, sets.size()):
		var s: int = sets[posmod(sets.find(int(p["set"])) + dir * i, sets.size())]
		if not _team_list(s).is_empty():
			return _valid(s, p["team"], p["jersey"])
	return p

## a team of a set: the wanted one, else the set's first by name, {} without the set
func _valid(set_index: int, team: int, jersey: int) -> Dictionary:
	var teams := _team_list(set_index)
	return {} if teams.is_empty() else {"set": set_index, "team": teams[FrontMenu.team_pos(teams, team)][0],
		"jersey": jersey}

## a room entered: this player starts with its Exhibition screen's team of the side it plays
func _enter_room() -> void:
	if lobby.lobby_id == _room:
		if _room != "" and lobby.my_slot() in [0, 1] and lobby.my_slot() != _seat:
			_change_seat(lobby.my_slot())
		return
	mine = {}
	cpu = {}
	_mine_sent = {}
	_cpu_sent = {}
	_pack_note = ""
	_no_way = false
	_try_until = -1
	_reset_ready()
	if lobby.lobby_id != "":
		var k := lobby.my_slot()
		if k != 0 and k != 1:
			return                       # the room has not told our seat yet
		var p := _side_pick(OnlineMatch.config(choice), k)
		mine = _valid(p["set"] if p["set"] in RosterSets.installed() else RosterSets.ORIGINAL, p["team"], p["jersey"])
		_seat = k
		_side = k
	_room = lobby.lobby_id

## The lobby moved this player to the other side (the creator left, and it leads the room now): the team
## and the own settings come along, and so does a jersey that is not the side's usual one.
func _change_seat(k: int) -> void:
	if not mine.is_empty() and mine["jersey"] == OnlineMatch.own_jersey(_seat):
		mine = mine.duplicate()
		mine["jersey"] = OnlineMatch.own_jersey(k)
	cpu = {}
	_cpu_sent = {}
	_seat = k

## sends the picks the room does not have yet; now: also one that would wait for its turn
func _send_due(ms: int, now := false) -> void:
	if _room == "":
		return
	var pick := my_pick()
	var want := ready and not lobby.is_leader()
	if _due(pick, lobby.pick_at(lobby.my_slot(), _dbs), _mine_sent, ms - _mine_ms, now):
		_mine_sent = pick
		_mine_ms = ms
		_ready_ms = ms
		lobby.send_pick(pick, want)
	elif want != lobby.my_ready() and ms - _ready_ms >= RESEND_MS:
		_ready_ms = ms
		lobby.set_ready(want)
	if not cpu.is_empty() and _alone_leader():
		var k := 1 - lobby.my_slot()
		var c := lobby.room_choice()
		if _due(cpu, _side_pick(OnlineMatch.config(c), k), _cpu_sent, ms - _cpu_ms, now):
			_cpu_sent = cpu
			_cpu_ms = ms
			c = OnlineMatch.put_team(c, k, cpu)
			# this player's own settings for the away team go with that team only
			c.erase("cpu")
			if k == 1 and own.size() > 1 and OnlineMatch.same_team(own[1], cpu):
				c["cpu"] = own[1]
			lobby.set_choice(c)

static func _due(want: Dictionary, room_has: Dictionary, sent: Dictionary, since: int, now: bool) -> bool:
	if want.is_empty():
		return false
	if sent.is_empty():
		return want != room_has
	if want != sent:
		return now or since >= SEND_MS
	return want != room_has and since >= RESEND_MS

static func _row(label: String, action: String, arg = null, enabled := true) -> Dictionary:
	var r := MenuSheet.row(label, "", "go", enabled)
	r.merge({"action": action, "arg": arg})
	return r

static func _value(label: String, value: String, action: String) -> Dictionary:
	var r := _row(label, action)
	r.merge({"value": value, "kind": "value"}, true)
	return r

## the mouse is over a row
func point(at: int) -> void:
	var r := rows()
	if at >= 0 and at < r.size() and r[at].enabled:
		sel = at
		_sel_key = _key(r[at])

## the selected row, kept on a row that does something
func selectable() -> Array:
	var r := rows()
	var out: Array = []
	for i in r.size():
		if r[i].enabled:
			out.append(i)
	return out

func move(dir: int) -> void:
	var s := selectable()
	if s.is_empty():
		return
	var at := s.find(sel)
	at = 0 if at < 0 else (at + dir + s.size()) % s.size()
	sel = s[at]
	_sel_key = _key(rows()[sel])

static func _key(row: Dictionary) -> String:
	return "%s %s" % [row.action, row.arg]

## the selection stays on the row it was on when others come or go (a player joins, a room opens)
func _keep_selection() -> void:
	var r := rows()
	if sel >= 0 and sel < r.size() and r[sel].enabled and _key(r[sel]) == _sel_key:
		return
	var first := -1
	for i in r.size():
		if r[i].enabled:
			if _key(r[i]) == _sel_key:
				sel = i
				return
			if first < 0:
				first = i
	if first >= 0:
		sel = first
		_sel_key = _key(r[first])

## C/Enter on the selected row: true when the screen is to close
func confirm() -> bool:
	var r := rows()
	if sel < 0 or sel >= r.size() or not r[sel].enabled:
		return false
	note = ""
	_pack_note = ""
	match str(r[sel].action):
		"get":
			if _share().state in ["asked", "coming"]:
				_share().stop()
			elif _share().state != "installing":
				_pack_state = ""
				_share().ask(_new_pack().id)
			return false
		"my_set", "my_team", "my_jersey", "cpu_set", "cpu_team", "cpu_jersey", "way", "give":
			change(1)
			return false
		"back":
			return true
		"retry":
			lobby.retry()
			return false
		"ready":
			ready = not ready
			_ready_ms = Time.get_ticks_msec()
			lobby.set_ready(ready)
			return false
		"link":
			DisplayServer.clipboard_set(invite_link(link_base, lobby.lobby_id))
			note = LINK_NOTE
			return false
		"name":
			ask_name = true
			return false
		"create", "solo":
			solo = r[sel].action == "solo"
			lobby.create("%s's room" % lobby.display_name, choice)
		"join":
			solo = false
			lobby.join(str(r[sel].arg))
		"start":
			_send_due(Time.get_ticks_msec(), true)
			if _starting:
				_stop_countdown()
			elif lobby.seated() >= 2:
				_starting = true
				_count_from = Time.get_ticks_msec()
				var c := lobby.room_choice().duplicate()
				c["countdown"] = true
				lobby.set_choice(c)
			else:
				lobby.start()
			return false
		"leave":
			lobby.leave()
			if lobby.by_code:
				return true
	sel = 0
	_sel_key = ""
	return false

## a typed name: kept for later and told to the lobby; nothing changes without a letter in it
func rename(typed: String) -> void:
	var name := PlayerName.clean(typed)
	if name == "":
		return
	PlayerName.save(name, name_path)
	lobby.rename(name)

## once a frame: reads the lobby; true when a match is ready to play (lobby.launch + ticket)
func poll() -> bool:
	lobby.poll(Time.get_ticks_msec())
	var now := Time.get_ticks_usec() / 1000.0
	for e in lobby.events:
		route.hear(e, now)
		var code := str(e.get("code", e.get("error", "error")))
		if e.get("op") == "error" and code != "rate_limited":   # sent again anyway
			if code == "relay_unavailable" and _direct_start:
				_direct_start = false      # (the lobby starts no direct match in this room: the server's instead)
				lobby.start()
				continue
			solo = false               # (its room was refused: a later one is not started by itself)
			note = ERRORS.get(code, "The server said: %s" % code)
		elif e.get("op") == "relay_ticket" and not e.get("ok", false):
			note = "The server let nobody into the match (%s). Start it again." % code
		elif e.get("op") == "lobby_closed" and note == "":
			note = "The room was closed."
	lobby.events.clear()
	if wants_name and lobby.connected():
		wants_name = false
		ask_name = true
	if lobby.closed() and not _was_closed:
		sel = 0                        # (Try again)
		_sel_key = ""
	_was_closed = lobby.closed()
	if join_wanted != "" and lobby.connected() and lobby.listed and not ask_name:
		lobby.join(join_wanted)
		join_wanted = ""
	route.poll(now)
	_enter_room()
	_work_packs()
	_send_due(Time.get_ticks_msec())
	_keep_host(Time.get_ticks_msec())
	_tell_direct()
	_count(Time.get_ticks_msec())
	if note == LINK_NOTE and lobby.seated() >= 2:
		note = ""                      # (they came)
	if solo and lobby.lobby_id != "" and lobby.is_leader():
		solo = false
		lobby.start()
	_keep_selection()
	_offer_start()
	# (a match does not begin while the packs are read anew: a part of a second)
	return (not lobby.ticket.is_empty() or lobby.direct_launch) and not _installs()

## the creator: the room waits with the host the way needs, also after a match on the server
func _keep_host(ms: int) -> void:
	if _room != "" and lobby.is_leader() and lobby.room_host() != lobby.wait_host \
			and not bool(lobby.room.get("playing", false)) and ms - _host_ms >= RESEND_MS:
		_host_ms = ms
		lobby.set_choice(lobby.room_choice())

## once per link: that the other player's browser is connected to this one
func _tell_direct() -> void:
	var is_open := route.link != null and route.link.is_open()
	if is_open and not _was_direct and note == "":
		note = DIRECT_NOTE
	elif not is_open and note == DIRECT_NOTE:
		note = ""
	_was_direct = is_open

## the creator's selection goes to Start when the other one becomes ready
func _offer_start() -> void:
	var is_ready := lobby.lobby_id != "" and lobby.is_leader() and other_ready()
	if is_ready and not _other_was_ready:
		var r := rows()
		for i in r.size():
			if r[i].action == "start" and r[i].enabled:
				sel = i
				_sel_key = _key(r[i])
	_other_was_ready = is_ready

## the countdown: the creator runs it and says so in the room's choices, the other one shows it
func _count(ms: int) -> void:
	if lobby.lobby_id == "":
		return
	var told: bool = lobby.room_choice().get("countdown") == true
	if not lobby.is_leader():
		_starting = false
		if not told or not ready:
			_count_from = -1
		elif _count_from < 0:
			_count_from = ms
	elif _starting:
		if lobby.seated() < 2 or not other_ready() or _team_missing():
			_stop_countdown()
		elif ms - _count_from >= COUNTDOWN_MS:
			# the word goes first: the lobby changes no choices while a match runs
			_stop_countdown()
			_direct_start = route.direct()
			lobby.start(_direct_start)
	elif told and ms - _uncount_ms >= RESEND_MS:
		_uncount()                     # (left by a creator who went: nothing counts now)

func _stop_countdown() -> void:
	_starting = false
	_count_from = -1
	_uncount()

func _uncount() -> void:
	_uncount_ms = Time.get_ticks_msec()
	var c := lobby.room_choice().duplicate()
	c.erase("countdown")
	lobby.set_choice(c)

func _reset_ready() -> void:
	ready = false
	_starting = false
	_count_from = -1

static func invite_link(base: String, id: String) -> String:
	return "%s?room=%s" % [base, id]

## a room id as an address may carry it
static func room_id_ok(id: String) -> bool:
	return id != "" and id.length() <= 64 and RegEx.create_from_string("^[0-9A-Za-z-]+$").search(id) != null

## the match the server started: [relay url, session, wire slot, config, humans]; a direct one
## (lobby.direct_launch, on route.link) has no url, and the seat for the wire slot. Empty when a team of
## it is not in this game: it must not be played with another one
func take_match() -> Array:
	var setup := OnlineMatch.from_launch(lobby.launch)
	var t := lobby.ticket
	var url := lobby.relay_url()
	lobby.ticket = {}
	_reset_ready()                     # a rematch is agreed again
	if not setup.missing.is_empty():
		note = MISSING
		if lobby.direct_launch:
			route.decline(int(lobby.launch.session_id), lobby.my_slot())
		lobby.direct_launch = false
		if lobby.is_leader():
			lobby.match_over()
		return []
	if lobby.direct_launch:
		return ["", int(lobby.launch.session_id), lobby.my_slot(), setup.config, setup.humans]
	return [url, int(t.session_id), int(t.slot), setup.config, setup.humans]

## back from a match: what App.play_online_async answered (0 there was no way to play it) and why it ended
func came_back(r: int, why: String, direct: bool, alone: bool) -> void:
	if direct:
		if r == 4:
			route.decline(int(lobby.launch.session_id), lobby.my_slot())
		if lobby.is_leader():
			lobby.match_over()
	elif alone and r != 1 and lobby.is_leader():
		lobby.match_over()             # (else the server plays on with nobody in it)
	note = {1: "The match is over.", 2: "You left the match.",
		4: "The announcer's sound file has not loaded, and a match needs it. Try again in a moment."}.get(r,
		why + "." if why != "" else "The match ended.")

## a pack that is all here is installed before the page is left
func settled() -> bool:
	_work_packs()
	return not _installs()

func close() -> void:
	route.close()
	lobby.leave()
	lobby.close()
