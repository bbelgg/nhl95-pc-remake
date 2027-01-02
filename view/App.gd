extends Node
## The program: the front end (frontend/FrontEnd.gd) on the 640x480 screen and the match
## (view/Main.tscn) on the 320x200 one, like main / play_game / game_loop of HOCKEY.EXE switch the
## video mode (set_video_mode). The front end asks for a match with play_match_async; the match
## comes back here for the pause screen, the intermissions and its end, which the front end draws.
##
## NHL_HOME / NHL_AWAY / NHL_SCREENSHOT (see view/Main.gd) start a match directly without the front
## end, like the port did before the front end existed.

const MATCH_SCENE := preload("res://view/Main.tscn")

var front: FrontEnd
var match_node: Node = null
var glide := false                     # smooth motion in matches (Glide; NHL_NO_GLIDE=1, web ?noglide: off)
var _match_done := false
var _match_result := 0
var match_node_report := ""
var _match_settings_report := ""
var match_end := ""                    # why an online match ended before its end, for the player ("": it was played)
var lobby: LobbyClient = null      # kept read during an online match (the room list keeps coming)

func _process(_delta: float) -> void:
	if lobby != null:
		lobby.poll(Time.get_ticks_msec())
		lobby.events.clear()

func _ready() -> void:
	Controls.apply_env_bindings()
	glide = Glide.wanted() and not OS.has_environment("NHL_SCREENSHOT")
	if PerfLog.wanted():
		add_child(PerfLog.new())
	if PerfLog.switch_on("NHL_SELFTEST", "selftest") or ":" in OS.get_environment("NHL_SELFTEST"):
		# the determinism check of online play: compare this line between machines
		# NHL_SELFTEST=steps:period_seconds:dump_step plays longer (whole short matches), and
		# prints every digest and, after dump_step, every variable
		var parts := OS.get_environment("NHL_SELFTEST").split(":")
		var steps := int(parts[0]) if parts.size() > 1 else 3600
		var period := int(parts[1]) if parts.size() > 1 else 0
		var dump_at := int(parts[2]) if parts.size() > 2 else -1
		var t0 := Time.get_ticks_msec()
		var d := DeterminismCheck.run(steps, -1, period, dump_at)
		print(DeterminismCheck.summary(d), " (%d ms)" % (Time.get_ticks_msec() - t0))
		if parts.size() > 1:
			print("selftest digests ", DeterminismCheck.hex(d))
	if OS.get_environment("NHL_SELFTEST").begins_with("rebounds") or _query("selftest").begins_with("rebounds"):
		# the same for the dangerous goalie rebounds: rebounds, or rebounds=STEPS for another length
		var how := OS.get_environment("NHL_SELFTEST") + _query("selftest")
		var steps := int(how.get_slice("=", 1)) if "=" in how else DeterminismCheck.REBOUND_STEPS
		for line in DeterminismCheck.rebounds(maxi(steps, DeterminismCheck.CHECK_EVERY)):
			print(line)
	if "--host-room" in OS.get_cmdline_user_args():
		_host_room()
		return
	if _query("linkcheck") != "":
		_link_check(_query("linkcheck"))
		return
	LockerRoom.online = has_online()
	LockerRoom.friend = DirectLink.available()
	var online := _online_switch()
	if online != "":
		if online != "menu":           # (menu: the menus as always, only the log lines)
			_online_dev(online)
			return
	var direct := OS.has_environment("NHL_HOME") or OS.has_environment("NHL_AWAY") or OS.has_environment("NHL_SCREENSHOT")
	if direct and not OS.has_environment("NHL_FRONTEND"):
		_screen_match()
		match_node = MATCH_SCENE.instantiate()
		add_child(match_node)
		return
	front = FrontEnd.new()
	front.app = self
	add_child(front)
	Input.joy_connection_changed.connect(func(_device: int, _here: bool): _pads_changed.call_deferred())
	front.run()
	if OS.has_environment("NHL_UI_SCRIPT"):
		_run_script(OS.get_environment("NHL_UI_SCRIPT"))

## a controller plugged in or out in the middle of a match: its player goes on with what there is now
func _pads_changed() -> void:
	if match_node != null:
		FrontMenu.apply_session_profiles()

## NHL_UI_SCRIPT: scripted input for screenshots of the front end, commands separated by ";":
## wait:FRAMES, click:X,Y (a click of the mouse at X,Y of the 640x480 screen), key:enter|esc|up|down (or
## left|right|home|end|ins|del|bksp|pgup|pgdn for the keyboard buffer),
## press:ACTION[,FRAMES] (an input action of the match, e.g. pause; held across
## FRAMES process frames, 6 by default, so slow frames still sample the edge), shot:PATH (the window as PNG),
## simgame:PERIODS[,SECONDS] (the session's teams play that many periods without a view; the
## front end's screens then see it as the game on the ice), call:CALLBACK (a menu callback run
## like run_menu does, without waiting for it), scores:PERIOD (the scores around the league),
## type:TEXT (keys and Enter for a text entry), keys:TEXT (the keys only),
## pick:PATH (what the file window of Extras > Roster packs would answer),
## realkey:NAME[,FRAMES[,REPEATS]] (a real keyboard event like a physical key:
## esc|enter|up|down|left|right held FRAMES process frames, 6 by default, with
## REPEATS typematic echo events while held), quit
func _run_script(script: String) -> void:
	for cmd in script.split(";", false):
		var parts := cmd.strip_edges().split(":", true, 1)
		var arg := parts[1] if parts.size() > 1 else ""
		match parts[0]:
			"wait":
				for i in int(arg):
					await get_tree().process_frame
			"pick":
				PackInstall._picked = arg
			"click":
				var xy := arg.split(",")
				var ui := front.ui
				ui.set_pointer(int(xy[0]), int(xy[1]))
				ui.push(1, 1, 0, int(xy[0]), int(xy[1]))
				await get_tree().process_frame
				ui.push(1, 2, 0, int(xy[0]), int(xy[1]))
				await get_tree().process_frame
			"key":
				var ui := front.ui
				if arg == "esc":
					ui.push(3, 4)
					ui.push_key(0x1b)
				elif arg == "enter":
					ui.push(3, 1)
					ui.push(3, 2)
					ui.push_key(0xd)
				elif arg == "up":
					ui.push(3, 0)
					ui.push_key(0x4800)
				elif arg == "down":
					ui.push(3, 0)
					ui.push_key(0x5000)
				else:
					# another key of the keyboard buffer
					var codes := {"left": 0x4b00, "right": 0x4d00, "home": 0x4700, "end": 0x4f00,
						"ins": 0x5200, "del": 0x5300, "bksp": 8, "pgup": 0x4900, "pgdn": 0x5100}
					ui.push(3, 0)
					ui.push_key(codes.get(arg, 0))
				await get_tree().process_frame
			"press":
				# a button edge the menu loops poll per process frame: hold it
				# across several process frames (not physics frames), so a slow
				# software frame cannot press AND release between two samples
				# and lose the edge entirely. Optional hold count: press:ACTION,N.
				var hold := 6
				var pname := arg
				if arg.contains(","):
					var pa_ := arg.split(",", true, 1)
					pname = pa_[0]
					hold = clampi(int(pa_[1]), 1, 600)
				Input.action_press(pname)
				for i in hold:
					await get_tree().process_frame
				Input.action_release(pname)
			"shot":
				await RenderingServer.frame_post_draw
				var img := get_viewport().get_texture().get_image()
				print("screenshot %s: %s" % [arg, error_string(img.save_png(arg))])
			"simgame":
				var pa := arg.split(",")
				front.game = _sim_game(int(pa[0]), int(pa[1]) if pa.size() > 1 else 30)
			"call":
				_call_held(arg)
				await get_tree().process_frame
			"type":
				# text for a text entry dialog, then Enter
				for ch in arg:
					front.ui.push(3, 0x20, ch.unicode_at(0))
					front.ui.push_key(ch.unicode_at(0))
				front.ui.push(3, 2)
				front.ui.push_key(0xd)
				await get_tree().process_frame
			"keys":
				# letters into the keyboard buffer only (no Enter)
				for ch in arg:
					front.ui.push_key(ch.unicode_at(0))
				await get_tree().process_frame
			"scores":
				# the scores around the league after period ARG (end_match_from_period)
				LeagueScores.init(Session.home_team, Session.away_team)
				for p in range(1, int(arg) + 1):
					LeagueScores.advance(p, Session.home_team)
				front.games.boxscore_screen(0x20, int(arg), 0)
				await get_tree().process_frame
			"realkey":
				var rk := arg.split(",")
				var kc: int = {"esc": KEY_ESCAPE, "enter": KEY_ENTER, "up": KEY_UP, "down": KEY_DOWN,
					"left": KEY_LEFT, "right": KEY_RIGHT}.get(rk[0], KEY_NONE)
				var hold := int(rk[1]) if rk.size() > 1 else 6
				var reps := int(rk[2]) if rk.size() > 2 else 0
				var ev := InputEventKey.new()
				ev.keycode = kc
				ev.physical_keycode = kc
				ev.pressed = true
				Input.parse_input_event(ev)
				for i in maxi(1, hold):
					await get_tree().process_frame
					if reps > 0 and i >= hold - reps:
						var echo := ev.duplicate() as InputEventKey
						echo.echo = true
						Input.parse_input_event(echo)
				var up := ev.duplicate() as InputEventKey
				up.pressed = false
				Input.parse_input_event(up)
				await get_tree().process_frame
			"quit":
				get_tree().quit()

## a callback of call: with the menu loops running now held, so its own screens get the input
func _call_held(cb: String) -> void:
	var keep: int = front.ui.menu_hold
	front.ui.menu_hold = front.ui.menu_depth
	print("DBG call ", cb, " depth=", front.ui.menu_depth, " hold=", front.ui.menu_hold)
	await front.dispatch(cb)
	print("DBG call ", cb, " done")
	front.ui.menu_hold = keep

func _sim_game(periods: int, seconds: int) -> Node:
	var holder: Node = load("res://view/SimHolder.gd").new()
	add_child(holder)
	var sim := Sim.new()
	holder.sim = sim
	holder.db = front.db
	sim.user1_team = 0
	sim.user2_team = 0
	sim.set_period_length(seconds)
	sim.set_teams(front.db.load_team(Session.home_team), front.db.load_team(Session.away_team))
	sim.assign_users()
	var steps := 0
	while steps < 200000 and not sim.finished and sim.period < periods:
		sim.step(8, 8, 0, 0)
		steps += 1
		if sim.intermission_pending:
			sim.intermission_pending = false
	print("simgame: %d steps, period %d, %d:%d, %d summary records" % [steps, sim.period, sim.teams[0].goals,
		sim.teams[1].goals, sim.gs_records.size()])
	return holder

## a function of the page (tools/web), if it has it; false when there is none
func _page_has(name: String) -> bool:
	return OS.has_feature("web") and JavaScriptBridge.get_interface("window")[name] != null   # no eval: the site's CSP forbids it

## leaving the program leads somewhere: a browser tab needs the page's own "closed" picture for it
func can_quit() -> bool:
	return not OS.has_feature("web") or _page_has("nhl95Closed")

## while on, the browser asks before it closes the tab (a match is played)
func warn_before_leaving(on: bool) -> void:
	if _page_has("nhl95Leave"):
		JavaScriptBridge.get_interface("window").nhl95Leave(on)

func quit() -> void:
	# The menu mixer keeps its generator alive even after the music fades.
	# Let the audio thread release its last buffer before Godot shuts down.
	if front != null and front.music != null and front.music.playback != null:
		var music := front.music
		var pending := weakref(music.playback) as WeakRef
		music.set_process(false)
		music.player.stop()
		music.playback = null
		var deadline := Time.get_ticks_msec() + 500
		while pending.get_ref() != null and Time.get_ticks_msec() < deadline:
			await get_tree().process_frame
	if OS.has_feature("web"):
		# nothing of the game stays on the page: no sound, and what was saved is in the browser's store
		# before the page offers to play again (the engine's own end saves once more)
		AudioServer.set_bus_mute(0, true)
		JavaScriptBridge.force_fs_sync()
		await get_tree().create_timer(0.3).timeout
		if _page_has("nhl95Closed"):
			JavaScriptBridge.get_interface("window").nhl95Closed()
	get_tree().quit()

func _screen_match() -> void:
	# widescreen gameplay: 384x216 logical (the full rink width, exactly 16:9),
	# an integer 5x scale to a 1920x1080 window (see view/Main.gd VIEW_W/VIEW_H)
	get_window().content_scale_size = Vector2i(384, 216)
	# smooth motion needs the screen's own pixels: the match is drawn straight at its size, the
	# menus (whole pictures) as before at theirs and then scaled
	# On return from a menu, the match may already have HD art loaded.
	var hd_active: bool = match_node != null and match_node.hd != null and match_node.hd_enabled
	get_window().content_scale_mode = Window.CONTENT_SCALE_MODE_CANVAS_ITEMS if glide or hd_active \
		else Window.CONTENT_SCALE_MODE_VIEWPORT
	# (the steps come when they are due, not when a frame is near: Glide shows the time between)
	Engine.physics_jitter_fix = 0.0 if glide else 0.5
	TruePixels.watch(get_window())

## play_game: a match with the front end's settings; waits until it is over (or left from the
## pause screen) and returns dword_c53f7 (1 finished, 2 left)
func play_match_async(setup: Dictionary) -> int:
	_match_done = false
	_match_result = 0
	await HdDownload.mount(get_tree(), [setup.get("set_home", 0), setup.get("set_away", 0)])
	front.show_screen(false)
	_screen_match()
	match_node = MATCH_SCENE.instantiate()
	match_node.config = setup
	match_node.front = front
	match_node.app = self
	add_child(match_node)
	while not _match_done:
		await get_tree().process_frame
	match_node.queue_free()
	match_node = null
	front.show_screen(true)
	return _match_result

const ANNOUNCER_WAIT_MS := 60000
const ANNOUNCER_RETRY_MS := 3000

## the announcer's bank is here: a web build waits for its download and asks again when it failed,
## but not for ever; without a page to fetch it from it is here or never
func _announcer_here() -> bool:
	var start := Time.get_ticks_msec()
	var asked := start
	while not GameFiles.has("xbruce2.viv"):
		var now := Time.get_ticks_msec()
		if not OS.has_feature("web") or now - start > ANNOUNCER_WAIT_MS:
			return false
		if now - asked >= ANNOUNCER_RETRY_MS:
			asked = now
			GameFiles.fetch_late_files()
		await get_tree().process_frame
	return true

## an online match (docs/ONLINE.md) as a player: the room's relay ticket and setup from the lobby;
## returns when the match is over: 1 played to the end, 2 this player left it, 3 it ended before its
## end (match_end says why), 4 not begun, the announcer's file is missing
func play_online_async(relay_url: String, session_id: int, slot: int, config: Dictionary, humans: Array) -> int:
	return await _play_session_async(func(): return NetSession.new(relay_url, session_id, slot, config), humans, config)

## the same between two players on an open DirectLink (docs/P2P.md); seat 0 runs the match
func play_direct_async(link: DirectLink, session_id: int, seat: int, config: Dictionary, humans: Array) -> int:
	return await _play_session_async(func(): return DirectSession.new(link, session_id, seat, config), humans, config)

## open: makes the NetSession once this machine is ready to play
func _play_session_async(open: Callable, humans: Array, config: Dictionary) -> int:
	# the announcer's clip lengths time the match (SpeechClock): a web build waits for the bank
	if not await _announcer_here():
		return 4
	# before the connection: the server starts without a player that is silent for 20 s
	var hd := await HdDownload.mount(get_tree(), [config.get("set_home", 0), config.get("set_away", 0)], HdDownload.WAIT)
	var net: NetSession = open.call()
	net.humans = humans
	if lobby != null:
		net.meet(lobby)
	# NHL_ONLINE_ROLLBACK=0 / ?norollback: the match waits for the sealed rows (stage 1), to compare
	net.rollback_on = OS.get_environment("NHL_ONLINE_ROLLBACK") != "0" and not _query_word("norollback")
	_match_done = false
	_match_result = 0
	warn_before_leaving(true)
	# the match writes the room's settings into MatchSettings, where this player's own are
	var own_settings := OnlineMatch.save_statics()
	if front != null:
		front.show_screen(false)
	_screen_match()
	match_node = MATCH_SCENE.instantiate()
	match_node.config = net.config
	match_node.online = net
	match_node.app = self
	if OS.has_feature("web") and not hd:
		match_node.hd_enabled = false        # (a late file must not start it halfway)
	add_child(match_node)
	while not _match_done:
		await get_tree().process_frame
	warn_before_leaving(false)
	match_end = net.quiet() if _match_result == 3 else ""
	if net.game != null:
		_match_settings_report = net.game.settings_report()
		net.game.finish()
	OnlineMatch.restore_statics(own_settings)
	match_node_report = "%d steps, %s, lag now %d steps" % [net.client.stepped, net.close_reason,
		net.client.held() - net.client.stepped]
	if net.rollback != null:
		var rb := net.rollback
		match_node_report += ", rollback: %d rollbacks, %d steps played again, mispredicted %s, held back %d frames, uneven %d, %.2f ms a frame (slowest %.1f)" % [
			rb.rollbacks, rb.restepped, str(rb.mispredicted), rb.waited, rb.uneven, rb.total_us / 1000.0 / maxi(rb.frames, 1), rb.max_frame_us / 1000.0]
	else:
		match_node_report += ", no rollback"
	match_node_report += net.report()
	if _online_switch() == "menu":
		print("online: match over (%d), %s" % [_match_result, match_node_report])
	match_node.queue_free()
	match_node = null
	if front != null:
		front.show_screen(true)
	return _match_result

## NHL_ONLINE (desktop) / ?online= (web): an online match without the menus, for testing:
## "solo" (a room alone against the computer), "create" (a room for two; its id is printed),
## "join:ID", or "menu" (the menus, with the log lines of a match); web: "invite" and "reply", a room without a lobby
## between two who pass on codes (CodeRoom), with ?matches= so many. NHL_LOBBY_URL is the lobby (default: the page's own server on the web,
## ws://127.0.0.1:8765/ws on the desktop); NHL_ONLINE_PERIOD (web: ?period=) the period in seconds;
## NHL_ONLINE_PICK (web: ?pick=) "set:team", this player's own team; ?direct the direct link (docs/P2P.md).
func _online_switch() -> String:
	if OS.has_feature("web"):
		return _query("online")
	return OS.get_environment("NHL_ONLINE")

## a value of the page's query string (web), or ""
func _query(key: String) -> String:
	var loc = JavaScriptBridge.get_interface("location") if OS.has_feature("web") else null
	if loc != null:
		for part in str(loc.search).trim_prefix("?").split("&", false):
			if part.begins_with(key + "="):
				return part.substr(key.length() + 1).uri_decode()
	return ""

## a word alone in the page's query string (web: ?norollback), else false
func _query_word(word: String) -> bool:
	var loc = JavaScriptBridge.get_interface("location") if OS.has_feature("web") else null
	return loc != null and word in str(loc.search).trim_prefix("?").split("&", false)

## the page's own address without its query (web), else ""
func page_address() -> String:
	var loc = JavaScriptBridge.get_interface("location") if OS.has_feature("web") else null
	return str(loc.origin) + str(loc.pathname) if loc != null else ""

## the room of an invite link (?room=, web), "" without one. It leaves the address, so that a
## reload does not join again
func take_invited_room() -> String:
	var id := _query("room")
	if id == "":
		return ""
	var loc = JavaScriptBridge.get_interface("location")
	var kept := Array(str(loc.search).trim_prefix("?").split("&", false)).filter(
		func(part: String): return not part.begins_with("room="))
	JavaScriptBridge.get_interface("history").replaceState(null, "",
		str(loc.pathname) + ("?" + "&".join(PackedStringArray(kept)) if not kept.is_empty() else ""))
	return id if OnlineScreen.room_id_ok(id) else ""

## whether the menu offers Online: on the web when the page was built for a site with a lobby (NHL95_WEB_ONLINE,
## tools/build-web.sh) or its address names one, on the desktop when NHL_LOBBY_URL does
func has_online() -> bool:
	if OS.has_environment("NHL_LOBBY_URL") or _online_switch() != "" or _query("lobby") != "":
		return true
	return _page_says("data-online") == "yes"

## a setting that tools/build-web.sh wrote into the page (web), else ""
func _page_says(what: String) -> String:
	var page = JavaScriptBridge.get_interface("document") if OS.has_feature("web") else null
	return str(page.documentElement.getAttribute(what)) if page != null and page.documentElement.hasAttribute(what) else ""

func lobby_url() -> String:
	if OS.has_environment("NHL_LOBBY_URL"):
		return OS.get_environment("NHL_LOBBY_URL")
	if _query("lobby") != "":
		return _query("lobby")
	if OS.has_feature("web"):
		var loc = JavaScriptBridge.get_interface("location")
		if loc != null:
			return "%s//%s/ws" % ["wss:" if str(loc.protocol) == "https:" else "ws:", str(loc.host)]
	return "ws://127.0.0.1:8765/ws"

## the server that tells a browser its public address for a direct link (docs/P2P.md), "": none. A site with a lobby
## has its own beside it, and none on this computer. Else it is the one the page was built with (NHL95_WEB_STUN,
## tools/build-web.sh). ?stun=HOST:PORT names another, ?stun=none none
func stun_server() -> String:
	if _query("stun") != "" or not OS.has_feature("web"):
		return _query("stun") if _query("stun") != "none" else ""
	if _page_says("data-online") != "yes" and _query("lobby") == "":
		return _page_says("data-stun")
	var loc = JavaScriptBridge.get_interface("location")
	return "%s:3478" % loc.hostname if loc != null and str(loc.protocol) == "https:" else ""

## the same room as the Online page's (OnlineScreen), without anybody to press its rows
func _online_dev(how: String) -> void:
	var web := OS.has_feature("web")
	var pick := _dev_pick(_query("pick") if web else OS.get_environment("NHL_ONLINE_PICK"))
	var choice := {"rebound_pcts": OnlineMatch.rebound_pcts()}
	var period := _query("period") if web else OS.get_environment("NHL_ONLINE_PERIOD")
	if period != "":
		choice["period_length"] = int(period)
	var side: String = OnlineMatch.SIDES[1 if how.begins_with("join:") else 0]
	if not pick.is_empty():
		choice["set_" + side] = pick.get("set", 0)
		choice[side] = pick.get("team", 0)
		if pick.has("jersey"):
			choice["jersey_" + side] = pick["jersey"]
	var settings := _query("settings") if web else OS.get_environment("NHL_ONLINE_SETTINGS")
	var more = JSON.parse_string(settings) if settings != "" else null
	if more is Dictionary:
		choice.merge(more, true)
	var by_code: CodeRoom = null
	if how in ["invite", "reply"]:
		var codes := CodeExchange.new(how == "invite", stun_server())
		while not codes.codes.is_open():
			await get_tree().process_frame
			codes.poll(Time.get_ticks_usec() / 1000.0)
		codes.hide()
		by_code = CodeRoom.new(codes.codes, how == "invite", "Ann" if how == "invite" else "Bob", choice)
	var page := OnlineScreen.new(lobby_url(), "Player", choice, by_code, [pick, pick], stun_server())
	var lc := page.lobby
	lc.trace = true
	# ?direct (web): the two players connect to each other, and the match runs at the creator's
	var direct := by_code != null or (page.route.link != null and _query_word("direct"))
	if not direct:
		page.route = MatchRoute.new(lc)
	page.solo = how == "solo"
	for n in maxi(int(_query("matches")), 1):
		if not await _online_dev_match(page, how, choice, direct, web):
			return
	page.close()
	if not web:
		get_tree().quit(0)

## one match of it; false when it did not begin
func _online_dev_match(page: OnlineScreen, how: String, choice: Dictionary, direct: bool, web: bool) -> bool:
	var lc := page.lobby
	page.ready = true
	if how.begins_with("join:"):
		page.join_wanted = how.substr(5)
	var asked := false
	var started := false
	var t0 := Time.get_ticks_msec()
	while not page.poll():
		await get_tree().process_frame
		if lc.closed() or Time.get_ticks_msec() - t0 > 600000:
			print("online: no match (", lc.ended if lc.by_code else lc.error, ")")
			get_tree().quit(1)
			return false
		if direct and page.route.link.state == "failed":
			print("online: no direct link (", page.route.link.why, ")")
			return false
		if lc.connected() and not asked and not lc.by_code and page.join_wanted == "" and not how.begins_with("join:"):
			asked = true
			lc.create("NHL95 test", choice)
		page.ready = true                # (a room entered takes it back)
		if lc.is_leader() and not started and lc.seated() == 2 and page.other_ready() and lc.my_slot() >= 0 \
				and (not direct or page.route.link.is_open()):
			started = true
			lc.start(direct)
	var m := page.take_match()
	if m.is_empty():
		print("online: a team's roster set is not here")
		get_tree().quit(1)
		return false
	if direct:
		print("online: direct (%s), seat %d, session %s, %.0f ms" % [lc.direct_launch, m[2], m[1], page.route.link.rtt()])
	else:
		print("online: wire slot %s, session %s, humans %s, team %d:%d against %d:%d" % [m[2], m[1],
			str(m[4]), m[3].set_home, m[3].home, m[3].set_away, m[3].away])
	lc.direct_launch = false           # (the next one is another start)
	lobby = lc
	var r: int
	if direct:
		r = await play_direct_async(page.route.link, m[1], m[2], m[3], m[4])
	else:
		r = await play_online_async(m[0], m[1], m[2], m[3], m[4])
	lobby = null
	print("online: match over (%d), %s, %s" % [r, match_node_report, _match_settings_report])
	if lc.by_code:
		page.came_back(r, match_end, direct, false)
	return true

## ?linkcheck=create, ?linkcheck=join:ID (web): a trial of the direct link between two browsers, without
## a match (LinkCheck); ?stun=HOST:PORT the server that tells each its public address
## ?linkcheck=invite, ?linkcheck=reply: the same between two people who pass on codes, without a lobby (CodeCheck). Then
## with &give=ID and &get=ID a roster pack goes from one to the other
func _link_check(how: String) -> void:
	if how in ["invite", "reply"]:
		var codes := CodeCheck.new(how, stun_server(), _query("give"), _query("get"))
		while true:                    # (the page stays, with what came of it)
			await get_tree().process_frame
			codes.poll(Time.get_ticks_usec() / 1000.0)
	var lc := LobbyClient.new(lobby_url(), "Player")
	var check := LinkCheck.new(lc, how, _query("stun"))
	while not check.over and not lc.closed():
		await get_tree().process_frame
		check.poll(Time.get_ticks_usec() / 1000.0)
	print("linkcheck: over")
	# the link ends with this object: the other side may still be counting
	var t0 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < 3000 and not lc.closed():
		await get_tree().process_frame
		check.link.poll(Time.get_ticks_usec() / 1000.0)

## NHL_ONLINE_PICK: "set:team", or a whole pick as JSON (OnlineMatch.pick_from)
static func _dev_pick(text: String) -> Dictionary:
	if text.begins_with("{"):
		var p = JSON.parse_string(text)
		return p if p is Dictionary else {}
	var parts := text.split(":")
	return {"set": int(parts[0]), "team": int(parts[1])} if parts.size() == 2 else {}

## the server's process of an online room (`-- --host-room`, started by the lobby server): the
## launch on stdin as JSON {launch, relay_url, session_id}, the room's setup in
## launch.match_caps.nhl95; it plays the match as the authority (wire slot 0) and quits after it
func _host_room() -> void:
	# headless, the main loop would spin as fast as it can
	Engine.max_fps = Authority.POLL_HZ
	var raw := PackedByteArray()
	while true:
		var b := OS.read_buffer_from_stdin(65536)
		if b.is_empty():
			break
		raw.append_array(b)
	var job = JSON.parse_string(raw.get_string_from_utf8())
	if not job is Dictionary or not job.get("launch") is Dictionary:
		printerr("host-room: no launch on stdin")
		get_tree().quit(2)
		return
	var setup := OnlineMatch.from_launch(job.launch)
	var config: Dictionary = setup.config
	var net := NetSession.new(str(job.relay_url), int(job.get("session_id", job.launch.get("session_id", 0))), 0, config)
	net.humans = setup.humans
	if not LobbyClient.plays(job.launch):
		# this pack would play another match than the room's pages do: it says so and plays none
		# (a page older than "6" does not understand it and gives up by itself after 45 s)
		printerr("host-room: refused, this pack is version %s and the room is not" % LobbyClient.GAME_VERSION)
		net.refusing = true
		while net.state != "closed":
			await get_tree().process_frame
			net.poll(Time.get_ticks_usec() / 1000.0)
		get_tree().quit(3)
		return
	if not setup.missing.is_empty():
		# this pack lacks a team's roster set; to the players that is a server with an older version
		printerr("host-room: refused, a team's roster set is not here: %s" % str(setup.missing))
		net.version = 0
		net.refusing = true
		while net.state != "closed":
			await get_tree().process_frame
			net.poll(Time.get_ticks_usec() / 1000.0)
		get_tree().quit(3)
		return
	print("host-room: session %d, humans %s, team %d:%d against %d:%d" % [net.session, str(net.humans),
		config.set_home, config.home, config.set_away, config.away])
	match_node = MATCH_SCENE.instantiate()
	match_node.config = config
	match_node.online = net
	match_node.app = self
	add_child(match_node)
	while not _match_done:
		await get_tree().process_frame
	print("host-room: over (%s), %d steps, substitutes %s, late %s, desyncs %s" % [net.close_reason,
		net.game.steps if net.game != null else 0, str(net.authority.substituted), str(net.authority.late),
		str(net.authority.desyncs)])
	if net.game != null:
		print("host-room: ", net.game.settings_report())
	get_tree().quit(0)

## the match ended (Main.gd): 1 the game was played to the end, 2 it was left, 3 an online match
## ended before its end
func match_finished(result: int) -> void:
	_match_result = result
	_match_done = true

## the 640x480 screen over the match for its pause screen and intermissions; back to the match
func front_over_match(on: bool) -> void:
	if on:
		front.show_screen(true)
	else:
		front.show_screen(false)
		_screen_match()
