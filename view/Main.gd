extends Node2D
## Match scene: steps the simulation at 60 Hz and draws the rink, the entities and the scoreboard
## like game_loop / draw_sprites / draw_clock of HOCKEY.EXE. The screen is 384x216: the ice view
## (384x184, the whole width of the 384x592 rink surface, no horizontal panning) on top and the
## 32 pixel scoreboard below.
## With the original game files (GameFiles.game_dir) the real rink, sprites, team colours, HUD
## shapes and sound effects are used, otherwise coloured placeholders.
##
## The match starts with the national anthem (a button skips it) and ends with the three stars and
## the pause screen of the finished game. In-game keys of handle_hotkey: Esc the pause screen
## (pause_menu), R the instant replay (instant_replay), Tab the jersey numbers of every player
## (show_names), S the sound effects, M the music, F1-F8 the lines, F9 / F10 the goalies.
##
## Environment variables for the headless tooling: NHL_HOME / NHL_AWAY (team indices 0..27,
## default Boston against Detroit), NHL_USER1 / NHL_USER2 (the team each user controls: 0 none,
## 1 home, 2 away; default user 1 home, no user 2), NHL_SCREENSHOT=path (save the view after NHL_SCREENSHOT_STEPS
## simulation steps and quit; NHL_SCREENSHOT_MODE=replay / pause shows the instant replay or the
## pause screen first), NHL_FAST_STEPS (simulation steps to run before the first frame),
## NHL_ANTHEM=0/1 (the anthem before the game; off for screenshots unless set).
## NHL_BC_RELEASE=1 enables NHL94-style B/C puck actions for skater carriers (off by
## default): nothing fires on press; the final release of B and C executes the action of
## whichever was released last (B passes, C shoots); holding A while B/C is pending
## cancels instead. With it off, B/C keep the legacy press/aim/fire behavior.
## NHL_CURSOR_HOME / NHL_CURSOR_AWAY select that side's label mode 0..3
## (name (active), name (all), number&position (active), number&position (all));
## unset sides default to name (active).
## NHL_CAMERA=0/1/2 picks the camera (Fixed Width Far / Close / Original) for
## direct launches and screenshots, overriding the saved preference; unset or
## unknown values keep Fixed Width Close.

## Widescreen gameplay: the view is RINK_W wide so the whole rink width fits without
## horizontal panning, and VIEW_W x (VIEW_H + HUD_H) = 384x216 is exactly 16:9, i.e. a
## clean integer scale to a 1920x1080 window. World units still map 1:1 to view pixels
## (sx = e.xi + WORLD_X), so players keep their size; only more rink is visible.
## The Camera setting (MatchSettings.camera) picks the layout: Fixed Width Close (this
## view), Original (the pre-widescreen 320x168 panning view centred in the same
## 384x216 screen, like commit 0d9d684's parent), or Fixed Width Far (the rink
## at 80% width with the right-side status column). Unknown modes render Close.
const VIEW_W := 384
const VIEW_H := 184
const HUD_H := 32
const VIEW_X0 := 32                # (VIEW_W - 320) / 2: centres the 320-wide HUD art
const VIEW_Y0 := 16                # (VIEW_H + HUD_H - 200) / 2: centres the 320x200 menus
const ORIG_VIEW_W := 320           # Original camera: the historical 320x168 ice window
const ORIG_VIEW_H := 168           # (a window onto the 384x592 rink surface, panning both axes)
const ORIG_X0 := 32                # (VIEW_W - ORIG_VIEW_W) / 2: the centred 320x200 region
const ORIG_Y0 := 8                 # (VIEW_H + HUD_H - 200) / 2
const FAR_SCALE := 0.8             # Fixed Width Far: the rink at 80% width, 1:1 units scaled
const FAR_VIEW_W := 384            # ice window in world units (307 screen px / 0.8: full width, laterally fixed)
const FAR_VIEW_H := 270            # 216 screen px / 0.8: the removed HUD bar shows more rink vertically
const FAR_COL_X := 307             # the right-side status column (the remaining ~20% of the width)
const RINK_W := 384
const RINK_H := 592
const WORLD_X := 192          # draw_sprite_world: screen x = world x + 0xc0
const WORLD_Y := 320          # screen y = 0x140 - world y

var sim := Sim.new()
var controls := Controls.new()
var world: Node2D
var rink: Sprite2D
const DrawnScene := preload("res://view/DrawnScene.gd")
const Stage := preload("res://view/hd/stage.gd")
const Wardrobe := preload("res://view/hd/wardrobe.gd")
var hd_stage
var select_art: Callable
var hd: HdPack
var hd_enabled := _hd_default()
var classic_rink: Texture2D
var hd_glass: Sprite2D
var center_crest: Sprite2D
var badges: Array[Node2D] = []
var sprites: Array[Sprite2D] = []
var markers: Array[Sprite2D] = []     # user 1, user 2, puck carrier (draw_sprites)
var overlay: Node2D                   # player numbers (draw_player_number)
var hd_name_ink: ShaderMaterial
var hud: Hud
var placeholders: Array[Polygon2D] = []

var palette: GamePalette
var frames: Dictionary = {}           # frame id -> Shpi.Shape (sprite_frames of load_sprite_banks)
var tex_cache: Dictionary = {}        # "frame|team|mirror" -> ImageTexture
var digit_shapes: Array = []          # NUMSHP "0000".."0009"
var letter_shapes: Dictionary = {}    # line slot -> NUMSHP position letter
var name_textures := {}               # surname -> solid two-pass Texture2D for Name cursor mode
var name_font_a: Vfn = null           # SCOR3B: the mate half of the dithered score font (see below)
var assets_ok := false

var sounds: Sounds
var announcer: Announcer             # XBRUCE2.VIV sentences (Speech.gd)
var music: MusicPlayer               # the FM songs and effects (KMS, PCFF000.TIM)
var cues: MusicCues                  # play_speech: cue -> song of the home team
var sound_card := 2                  # sound_card: the card the sound plays on (MusicPlayer)
var frame_ticks := 0                  # 100 Hz ticks of the last frame (update_ambient_audio's step)
var pause_player: AudioStreamPlayer   # PAUSE.IFF on the pause screen (pause_menu, music on)
var sfx_on := true                    # option_flags 0x80 (S)
var music_on := true                  # option_flags 0x40 (M)
var show_names := false               # show_names (Tab)
var glide: Glide = null                # smooth motion on big screens (null: whole steps, as in tests)
var marker_edge_at: Array[Vector2] = [Vector2.ZERO, Vector2.ZERO, Vector2.ZERO]
var marker_on: Array[int] = [-1, -1, -1]   # the entity each marker is under, -1 an arrow at the edge
var camera_mode := MatchSettings.CAM_CLOSE   # the Camera setting (Close default; unknown renders Close)

enum Mode { MATCH, REPLAY, PAUSED, HIGHLIGHT }
var mode := Mode.MATCH
var on_web := OS.has_feature("web")
var panel_view: PanelView
var vcr: VcrView
var save_dialog: SaveDialog           # the VCR menu's "Save To Hilights Reel" (replay_menu)
var saving := false                   # replay_menu is up: the replay waits
var menu_down := false                # the menu button is held (replay_menu once a press)
var menu_off := true                  # dword_ed6f8: GADGET6, the panel without the menu
var saved_highlight := PackedByteArray()   # highlights_play: a record of a highlights reel to replay
var pause_menu: PauseMenu
var box_sprites: Array[Sprite2D] = []   # the players sitting in the penalty boxes (frame 0x17e)
var end_boards: Sprite2D              # TRINKND.PPV over the sprites near the bottom end (draw_rink_end)
var effect_frames: Dictionary = {}    # F000_149.PPV "0000".."0104" (load_effect_frames)
var crowd_sprites: Array[Sprite2D] = []  # draw_nets_and_effects: 18 figures, per bench base / figure / overlay
var tick_acc := 0.0                   # 100 Hz timer ticks of the replay speed
var replay_from_menu := false
var end_shown := false
var anthem := true
var demo := false                     # demo_game_running: a demo game of the intro (demo_game), a key ends it

var db: Database = null              # the rosters of the match (and of a highlight's teams)
var evo_set := false                 # either side uses a generated set
var evo_home := false                # that side's set (mixed matches keep them separate)
var evo_away := false
var set_home := RosterSets.ORIGINAL   # the exact set index of each side
var set_away := RosterSets.ORIGINAL
var appearance_home := -1            # source slot for EVO kit/logo mapping (mixed)
var appearance_away := -1
var crest_bank: Shpi = null           # CRESTS4.PPV (the scoreboard's crests)
var hl_result := 0                    # league_highlight_game: 0, or -1 when the pause key ended it
signal highlight_over
var config: Dictionary = {}           # the front end's setup of the match (App.play_match_async): home, away,
                                      # user1, user2 (0 none, 1 home, 2 away), option_flags
var front: FrontEnd = null            # the front end draws the pause screen, intermissions and the end
var app: Node = null
var online: NetSession = null         # an online match (docs/ONLINE.md): its steps come from the relay
var notice: CanvasLayer = null       # an online match's line over the ice and its question (OnlineNotice)
var _online_end_ms := -1.0
var _online_logged := -1
var _online_busy_us := 0
var _bot: DeterminismCheck.Pad = null   # NHL_ONLINE_BOT: scripted input for tests
var front_busy := false               # a screen of the front end is up (the match waits)
var pause_when_left := false          # the pause screen comes when the window loses the focus (_ready)
var match_ui: CanvasLayer = null      # the scoreboard and the panels, over the ice
var picture := DrawnScene.new()       # what the picture being drawn shows (take_picture)
var _view_due := false                # the match moved on since the last picture (_keep_step)
var finished_period := -1
var _dbg_n := 0   # TEMP debug (revert): frame-state trace with NHL_DEBUG_LOOP
var home_team := 0
var away_team := 4
var user1_team := 1                   # user1_team / user2_team: 0 none, 1 home, 2 away
var user2_team := 0
var shot_path := ""
var shot_steps := 900
var steps_done := 0
var shot_taken := false

func _ready() -> void:
	# manual goalie per team (long-B take, C save, A dive); NHL_MANUAL_GOALIE=0 restores the
	# original controls for both teams. Headless tests leave Sim.opt_manual_goalie off.
	# The match setup may override each team below (config goalie_home/goalie_away).
	var mg := OS.get_environment("NHL_MANUAL_GOALIE") != "0"
	# NHL94-style release-ordered B/C puck actions per team (see above); off by default.
	# The match setup may override each team below (config shot_hesitation_home/away,
	# pass_hesitation_home/away).
	var bc := OS.get_environment("NHL_BC_RELEASE") == "1"
	# cursor label per team (stored values: 0 number&position active, 1 name
	# active, 2/3 the all-player modes; Name default).
	# The match setup may override each team below (config cursor_home/cursor_away).
	sim.opt_manual_goalie = [mg, mg]
	sim.opt_shot_hesitation = [bc, bc]
	sim.opt_pass_hesitation = [bc, bc]
	sim.opt_drop_pass = [bc, bc]
	# explicit manual-test hook: NHL_DEBUG_INJURY_GAME=1 makes any qualifying
	# injury use the existing game-ending announcement/record path. Normal runs
	# and all probability tables are unchanged.
	sim.debug_force_game_injury = OS.get_environment("NHL_DEBUG_INJURY_GAME") == "1"
	sim.opt_cursor = [_cursor_env("NHL_CURSOR_HOME"), _cursor_env("NHL_CURSOR_AWAY")]
	_read_settings()
	if online != null:
		OnlineMatch.apply_statics(config)
		# what this player hears is its own choice (the room's flags are its creator's)
		sfx_on = Session.option_flags & 0x80 != 0
		music_on = Session.option_flags & 0x40 != 0
		OnlineMatch.attach_databases(config)
	# a direction still held from the front end is not a gameplay command
	controls.reset()
	world = Node2D.new()
	add_child(world)
	rink = Sprite2D.new()
	rink.centered = false
	rink.z_index = -1000
	world.add_child(rink)
	center_crest = Sprite2D.new()
	center_crest.position = Vector2(192, 320)
	center_crest.z_index = -999
	center_crest.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	world.add_child(center_crest)
	hd_glass = Sprite2D.new()
	hd_glass.visible = false
	hd_glass.centered = false
	hd_glass.position = Vector2(0, 546)
	hd_glass.z_index = 4000
	hd_glass.scale = HdPack.UNIT
	hd_glass.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	world.add_child(hd_glass)
	_load_assets()
	if rink.texture == null:
		rink.texture = _placeholder_rink()
	# the intermissions of the front end run inside period_cleanup (end_match_from_period); a game
	# saved at an intermission goes on with the next period
	sim.hold_intermission = front != null and not demo and online == null
	if sim.intermission_held:
		sim.end_intermission()
	for i in 3:
		var m := Sprite2D.new()
		m.centered = false
		m.visible = false
		world.add_child(m)
		markers.append(m)
	for e in sim.entities:
		var s := Sprite2D.new()
		s.centered = false
		world.add_child(s)
		sprites.append(s)
		var p := _placeholder_node(e)
		world.add_child(p)
		placeholders.append(p)
	overlay = Node2D.new()
	overlay.z_index = 50
	overlay.draw.connect(_draw_numbers)
	# the cursor labels (names, numbers, position letters) draw at viewport
	# resolution, not scaled with the world: in Fixed Width Far the 0.8x
	# nearest minification drops the thin glyph strokes frame by frame (the
	# name shimmer), while viewport drawing keeps every glyph pixel stable.
	# Positions still anchor to the same world points (see _draw_numbers).
	add_child(overlay)
	for i in 6:
		var b := Sprite2D.new()
		b.centered = false
		b.visible = false
		world.add_child(b)
		box_sprites.append(b)
	for i in 18 + 6:
		var c := Sprite2D.new()
		c.centered = false
		c.visible = false
		c.z_index = -600 + i
		world.add_child(c)
		crowd_sprites.append(c)
	var fx_bank := _bank("f000_149")
	if fx_bank != null:
		for sh in fx_bank.shapes:
			if sh.is_image() and sh.name.strip_edges().is_valid_int():
				effect_frames[int(sh.name)] = sh
	end_boards = Sprite2D.new()
	end_boards.centered = false
	end_boards.visible = false
	end_boards.z_index = 4000
	world.add_child(end_boards)
	var trinknd := _bank("trinknd")
	if trinknd != null and palette != null:
		var shape := trinknd.find("0000")
		if shape != null and shape.is_image():
			end_boards.texture = shape.to_texture(palette.colors)
			end_boards.position = Vector2(0x37 - shape.center_x, 0x225 - shape.center_y)
	var fonts := _fonts()
	# the panel's names fit into 124 pixels of SCOR2B (format_player_name)
	InfoPanel.name_font = fonts.get("scor2b")
	# SCOR3B is the complementary stipple half of the same dithered score
	# font: the panels overlay both halves (PanelView.score_texture) for a
	# solid look, and so does the on-ice Name cursor (_name_texture).
	name_font_a = fonts.get("scor3b")
	# the scoreboard, the info panel and the replay panel are drawn over the sprites
	var ui := CanvasLayer.new()
	match_ui = ui
	ui.layer = 5
	add_child(ui)
	hud = Hud.new()
	ui.add_child(hud)
	crest_bank = _bank("crests4")
	hud.setup(sim, palette, _bank("scrbrd1"), fonts, _bank("scrbrd2"), crest_bank)
	hud.camera_mode = camera_mode
	hud.view_offset = Vector2(_cam_ox(), _cam_oy())
	hud.view_width = VIEW_W
	panel_view = PanelView.new()
	ui.add_child(panel_view)
	panel_view.setup(sim, palette, fonts, _bank)
	panel_view.camera_mode = camera_mode
	hud.panel_view = panel_view
	# instant_replay: the panel without the menu (GADGET6) unless a league's or a series' game has a
	# team played by a person (dword_c53fb, dword_c5403 / dword_c5407); the port also wants the
	# league open to save into
	menu_off = not sim.league_game or (Session.p1_team < 0 and Session.p2_team < 0) or front == null \
		or Session.league == null
	vcr = VcrView.new()
	ui.add_child(vcr)
	vcr.setup(sim.replay, _bank("gadget6" if menu_off else "gadget5"), palette)
	vcr.view_offset = Vector2(_cam_ox(), _cam_oy())
	vcr.view_width = VIEW_W
	save_dialog = SaveDialog.new()
	save_dialog.visible = false
	save_dialog.font = fonts.get("hilight")
	save_dialog.colors = palette.colors if palette != null else PackedColorArray()
	save_dialog.position = Vector2(_cam_ox(), 0)
	ui.add_child(save_dialog)
	if front == null and online == null:
		# a match started without the menus pauses on a screen of its own
		var layer := CanvasLayer.new()
		layer.layer = 10
		add_child(layer)
		pause_menu = PauseMenu.new()
		layer.add_child(pause_menu)
		pause_menu.setup(sim, fonts.get("s1", null), _bank)
		pause_menu.position = Vector2(_cam_ox(), _cam_oy())
		pause_menu.chosen.connect(_on_menu)
	take_picture()           # (the first frame can be drawn before the first step)
	if select_art.is_valid():
		select_art.call()
	if anthem:
		Ceremonies.begin_anthem(sim, RosterSets.has_starting_lineup_intro(set_home))
	if not saved_highlight.is_empty():
		# highlights_play: the record's period, clock, flags, numbers and replay ring, the VCR on it
		HighlightReel.restore(saved_highlight, sim)
		_start_replay(false)
	if app != null and app.glide:
		glide = Glide.new()
	if online != null and online.is_authority():
		# the server's match: nothing is drawn, so nothing of the view runs (it would still
		# draw every frame into the headless renderer)
		for c in get_children():
			c.process_mode = Node.PROCESS_MODE_DISABLED
			if c is CanvasItem or c is CanvasLayer:
				c.visible = false
	if online != null:
		var bank := Viv.parse(GameFiles.read_raw("xbruce2.viv"))
		online.begin(sim, func(n: String) -> int: return bank.ticks(n) if bank != null and bank.has(n) else -1)
		if announcer != null:
			announcer.clock = online.game.speech
	var fast := int(OS.get_environment("NHL_FAST_STEPS"))
	for i in fast:
		sim.step(8, 8, 0, 0)
		if sim.intermission_pending and front != null:
			break
	sim.sfx_queue.clear()
	# not for the scripts of tests and pictures, which nobody sits before
	pause_when_left = _is_own_match() and shot_path == "" and DisplayServer.get_name() != "headless" \
		and not OS.has_environment("NHL_UI_SCRIPT") and get_tree().get_script() == null
	if _is_own_match() and app != null:
		app.warn_before_leaving(true)

## a match played here, with nobody waiting at the other end: it can be paused, and is lost with the
## page. Not a demo of the intro or a highlight of the reel.
func _is_own_match() -> bool:
	return online == null and not demo and saved_highlight.is_empty()

func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_WINDOW_FOCUS_OUT or what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		_left_alone()

## the player went to another window or tab: the match waits for him on the pause screen
func _left_alone() -> void:
	if not pause_when_left or front_busy or mode != Mode.MATCH or sim.finished or sim.stars_running:
		return
	if front != null:
		_front_pause(0)
	else:
		_open_pause(false)

## a frame of an online match: the relay is read and written, and the match takes the steps
## the authority sealed (OnlineMatch); a player that fell behind catches up a few steps a frame.
## No pause, replay or skipping: the match runs on for both players, also while one of them is asked
## whether to leave it. The server's process (the
## authority) steps its match inside the session and draws nothing.
func _online_frame() -> void:
	var now := Time.get_ticks_usec() / 1000.0
	if online.is_authority():
		var t0 := Time.get_ticks_usec()
		online.poll(now)
		_online_busy_us += Time.get_ticks_usec() - t0
		var a := online.authority
		if a.through >= 0 and a.through / 3600 != _online_logged:
			_online_logged = a.through / 3600
			print("host-room: step %d, period %d, score %d-%d, substitutes %s, late %s, slack %s, desyncs %d, match %.1f %% of a core" % [
				a.through, sim.period, sim.teams[0].goals, sim.teams[1].goals, str(a.substituted),
				str(a.late), str(a.slack), a.desyncs.size(), _online_busy_us / 600000.0])
			_online_busy_us = 0
	else:
		_view_hotkeys()
		var c := controls.step()
		if OS.has_environment("NHL_ONLINE_BOT"):
			if _bot == null:
				_bot = DeterminismCheck.Pad.new(int(OS.get_environment("NHL_ONLINE_BOT")))
			c = _bot.next()
		if notice == null:
			notice = preload("res://view/OnlineNotice.gd").new()
			add_child(notice)
		if notice.tick(online, _pause_alias_pressed(), sim.finished):
			_online_end_ms = INF
			online.leave()
			if app != null:
				app.match_finished(2)
			return
		online.poll(now, OnlineMatch.row(c[0], _online_command()) if notice.hands_free() else OnlineMatch.row(8))
		# one step per physics tick; a few ticks more or fewer keep this player in time with the others
		Engine.physics_ticks_per_second = 60 + online.client.pace
		if online.rollback != null:
			# shown at the player's own tick; a step played again after a correction makes no sound
			if online.rollback.advance(_online_fresh_step) > 0:
				if glide != null:
					glide.absorb(online.rollback.correction)
				_keep_step()
		else:
			var n := online.client.ready()
			var take := n if n <= 1 else (2 if n <= 6 else mini(n - 4, Rollback.CATCH_UP))
			for i in take:
				online.game.step(online.client.next_step())
				online.client.after_step(sim)
				_online_fresh_step()
			if take > 0:
				_keep_step()
	# the end: the final score stays a few seconds, then back to the menus (the server quits). A
	# player stays a second longer than the server: with rollback it sees the end a few steps
	# before the server does, and its leaving the room ends the server's process
	if (sim.finished or online.state == "closed") and _online_end_ms < 0.0:
		_online_end_ms = now
		if PerfLog.wanted():
			print("online: the match ended, ", "played" if sim.finished else online.quiet())
	var stay := online.stay_ms(sim.finished)
	if _online_end_ms >= 0.0 and now - _online_end_ms > stay:
		_online_end_ms = INF
		online.close()
		if app != null:
			app.match_finished(1 if sim.finished else 3)

## after a step of an online match shown for the first time: its sounds, now and then a log line
func _online_fresh_step() -> void:
	steps_done += 1
	if steps_done % 600 == 0 and app != null and app._online_switch() != "":
		var rb := online.rollback
		print("online: step %d, sealed %d, period %d, score %d-%d, slack %.1f%s" % [steps_done,
			online.client.held(), sim.period, sim.teams[0].goals, sim.teams[1].goals, online.client.slack,
			"" if rb == null else ", rollbacks %d, played again %d, %d frames, %.2f ms a frame (snapshots %.2f, restores %.2f, digests %.2f; slowest %.1f)" % [
				rb.rollbacks, rb.restepped, rb.frames, rb.total_us / 1000.0 / maxi(rb.frames, 1), rb.snap_us / 1000.0 / maxi(rb.frames, 1),
				rb.restore_us / 1000.0 / maxi(rb.frames, 1), rb.digest_us / 1000.0 / maxi(rb.frames, 1), rb.max_frame_us / 1000.0]]
			+ ("" if rb == null else ", held back %d, uneven %d, pace %d" % [rb.waited, rb.uneven, online.client.pace]) + online.report())
	_play_queued_sfx()
	_play_music()

## the local player's keyboard command for the next row: F1-F4 lines, F9 pulls the goalie
func _online_command() -> int:
	for k in 4:
		if Input.is_action_just_pressed("p1_line%d" % (k + 1)):
			return OnlineMatch.CMD_LINE + k
	if Input.is_action_just_pressed("p1_pull_goalie"):
		return OnlineMatch.CMD_PULL_GOALIE
	return OnlineMatch.CMD_NONE

## cursor label env override: a stored value 0..3 (legacy 0 number&position /
## 1 name keep their meanings; 2/3 are the all-player modes), else Name.
func _cursor_env(name: String) -> int:
	var raw := OS.get_environment(name)
	if raw != "" and raw.is_valid_int():
		return clampi(int(raw), 0, Sim.CURSOR_LABELS.size() - 1)
	return Sim.CURSOR_NAME

## locked-player roster for side t: the saved selection when it is a dressed
## skater, else the first one (never a goalie, never an empty slot)
func _lock_roster(sim: Sim, t: int, saved: int) -> int:
	if saved >= 0 and saved < 25 and Lines.roster_exists(sim.teams[t], saved):
		return saved
	for r in 25:
		if Lines.roster_exists(sim.teams[t], r):
			return r
	return 0

func _read_settings() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(GameFiles.SETTINGS_PATH) == OK:
		home_team = cfg.get_value("match", "home", home_team)
		away_team = cfg.get_value("match", "away", away_team)
		user1_team = cfg.get_value("match", "user1", user1_team)
		user2_team = cfg.get_value("match", "user2", user2_team)
	if not config.is_empty():
		home_team = config.get("home", home_team)
		away_team = config.get("away", away_team)
		user1_team = config.get("user1", user1_team)
		user2_team = config.get("user2", user2_team)
		var flags: int = config.get("option_flags", 0x7bff)
		sim.opt_penalties = flags & 1 != 0
		sim.opt_offsides = flags & 2 != 0
		sim.opt_line_changes = flags & 4 != 0
		# Auto travels in the per-match opts like the other new-menu stances
		# (never in option_flags, so old saves keep meaning On/Off)
		sim.opt_line_auto = bool(config.get("line_auto", false))
		# Goalie save envelope (absent: Original; only 0/16/32 lateral and
		# 0/6/8 depth are accepted)
		sim.goalie_envelope_lateral = MatchSettings.goalie_envelope_lateral_for(
			int(config.get("goalie_envelope", 0)))
		sim.goalie_envelope_depth = MatchSettings.goalie_envelope_depth_for(
			int(config.get("goalie_envelope_depth", 0)))
		# Shot Power (absent: Original; 0 Original / 1 Harder)
		MatchSettings.shot_power = MatchSettings.shot_power_for(
			int(config.get("shot_power", 0)))
		# Speed (absent: Original; 0 Original / 1 Faster)
		MatchSettings.speed = MatchSettings.speed_for(
			int(config.get("speed", 0)))
		# Pass Speed (absent: Original; 0 Original / 1 1.3x)
		MatchSettings.pass_speed = MatchSettings.pass_speed_for(
			int(config.get("pass_speed", 0)))
		# Over Glass Shots (absent: Original; 0 Original / 1 Off)
		MatchSettings.over_glass_shots = MatchSettings.over_glass_for(
			int(config.get("over_glass_shots", 0)))
		MatchSettings.goalie_rebounds = MatchSettings.goalie_rebounds_for(
			int(config.get("goalie_rebounds", 0)))
		sim.opt_two_line_pass = flags & 8 != 0
		sim.injury_mode = LeagueSetup.injury_mode(flags)
		sim.injury_proneness = LeagueSetup.injury_prone_level(sim.injury_mode)
		sim.opt_injuries = sim.injury_mode != 0
		# per-team stance overrides from the new menu (absent: the environment
		# values set in _ready stand, so legacy launches are unchanged)
		sim.opt_manual_goalie = [config.get("goalie_home", sim.opt_manual_goalie[0]),
			config.get("goalie_away", sim.opt_manual_goalie[1])]
		sim.opt_shot_hesitation = [config.get("shot_hesitation_home", sim.opt_shot_hesitation[0]),
			config.get("shot_hesitation_away", sim.opt_shot_hesitation[1])]
		sim.opt_pass_hesitation = [config.get("pass_hesitation_home", sim.opt_pass_hesitation[0]),
			config.get("pass_hesitation_away", sim.opt_pass_hesitation[1])]
		sim.opt_drop_pass = [config.get("drop_pass_home", sim.opt_drop_pass[0]),
			config.get("drop_pass_away", sim.opt_drop_pass[1])]
		# exhibition skater counts (absent: the 5-skater default stands, so legacy
		# launches and other modes are unchanged); clamped to the menu's 0..5
		sim.team_skaters = [clampi(int(config.get("skaters_home", 5)), 0, 5),
			clampi(int(config.get("skaters_away", 5)), 0, 5)]
		# exhibition cursor labels (absent: the Name default stands,
		# so legacy launches and other modes are unchanged; stored values
		# keep the legacy numbers, clamped to the four modes)
		sim.opt_cursor = [clampi(int(config.get("cursor_home", sim.opt_cursor[0])), 0, Sim.CURSOR_LABELS.size() - 1),
			clampi(int(config.get("cursor_away", sim.opt_cursor[1])), 0, Sim.CURSOR_LABELS.size() - 1)]
		# exhibition jersey choices (absent: home/away defaults stand, so legacy
		# launches and other modes keep their historical uniforms)
		sim.opt_jersey = [clampi(int(config.get("jersey_home", sim.opt_jersey[0])), 0, 1),
			clampi(int(config.get("jersey_away", sim.opt_jersey[1])), 0, 1)]
		# exhibition control locks (absent: Free stands, so legacy launches and
		# other modes are unchanged); the player identity falls back to the
		# first dressed skater when the saved selection is stale
		sim.opt_pos_lock = [clampi(int(config.get("lock_home", 0)), 0, Sim.LOCK_LABELS.size() - 1),
			clampi(int(config.get("lock_away", 0)), 0, Sim.LOCK_LABELS.size() - 1)]
		sim.opt_lock_player = [_lock_roster(sim, 0, int(config.get("lock_player_home", 0))),
			_lock_roster(sim, 1, int(config.get("lock_player_away", 0)))]
		sim.settings2 = (flags >> 8) & 0xff
		if config.has("period_length"):
			sim.set_period_length(config["period_length"])
		sim.cup_series = config.get("cup_series", PackedByteArray())
		sim.series_mode = config.get("series_mode", false)
		sim.league_game = config.get("league_game", false)
		sfx_on = flags & 0x80 != 0
		music_on = flags & 0x40 != 0
		sim.user1_team = user1_team
		sim.user2_team = user2_team
		sim.assign_users()
		anthem = config.get("anthem", true)
		# the Camera setting travels in the setup like the other new-menu
		# stances (MatchSettings.camera at play time); unknown modes render Close
		camera_mode = MatchSettings.camera_clamped(int(config.get("camera", MatchSettings.camera)))
		demo = config.get("demo", false)
		saved_highlight = config.get("saved_highlight", PackedByteArray())
		if not saved_highlight.is_empty():
			anthem = false
		sim.demo = demo
		return
	if OS.has_environment("NHL_HOME"):
		home_team = int(OS.get_environment("NHL_HOME"))
	if OS.has_environment("NHL_AWAY"):
		away_team = int(OS.get_environment("NHL_AWAY"))
	if OS.has_environment("NHL_USER1"):
		user1_team = clampi(int(OS.get_environment("NHL_USER1")), 0, 2)
	if OS.has_environment("NHL_USER2"):
		user2_team = clampi(int(OS.get_environment("NHL_USER2")), 0, 2)
	sim.user1_team = user1_team
	sim.user2_team = user2_team
	sim.assign_users()
	# direct launches (no front end): the saved preference, else Close;
	# NHL_CAMERA overrides for screenshots and headless runs
	MatchSettings.load_camera()
	camera_mode = MatchSettings.camera
	shot_path = OS.get_environment("NHL_SCREENSHOT")
	if OS.has_environment("NHL_SCREENSHOT_STEPS"):
		shot_steps = int(OS.get_environment("NHL_SCREENSHOT_STEPS"))
	anthem = shot_path == ""
	if OS.has_environment("NHL_ANTHEM"):
		anthem = OS.get_environment("NHL_ANTHEM") == "1"

func _process(delta: float) -> void:
	if online != null and online.is_authority():
		_online_frame()                # (at Authority.POLL_HZ: what a player sent goes on at once)
		return
	if front_busy:
		return
	if _view_due:
		settle_view()
	else:
		take_picture()
	if glide != null and glide.has_sample():
		_glide_view()
	if on_web and hd != null and hd_enabled:
		TruePixels.tick(delta)

func _physics_process(delta: float) -> void:
	if glide != null:
		glide.begin_step()
	tick_acc += delta * 100.0
	var ticks := int(tick_acc)
	tick_acc -= ticks
	frame_ticks = ticks
	if OS.has_environment("NHL_DEBUG_LOOP"):
		_dbg_n += 1
		if _dbg_n % 60 == 0:
			print("DBG loop mode=", mode, " busy=", front_busy, " period_over=", sim.period_over, " steps=", steps_done, " hlpend=", sim.intermission_pending)
	if front_busy:
		return
	if online != null:
		if not online.is_authority():
			_online_frame()
		return
	match mode:
		Mode.PAUSED:
			_pause_input()
			return
		Mode.REPLAY:
			_replay_step(ticks)
			return
		Mode.HIGHLIGHT:
			_highlight_step()
			return
	if demo and (Input.is_anything_pressed() or Input.is_action_just_pressed("pause")):
		# game_loop of a demo game: pause_requested ends it (dword_c53f7 = 2)
		_demo_over(2)
		return
	if sim.stars_running and _star_skip_pressed():
		# Esc/X during the three stars: end the presentation at once and tell the
		# front end to go straight to the post-game menu (no scoring summaries)
		sim.sequence_steps = 0
		sim.skip_postgame = true
		return
	if _skip_presentation_pressed():
		# X during a goal celebration / bench trip runs the existing transitions
		# to the line prompt (On) or the faceoff (Off/Auto); X at a period end
		# runs the normal period_cleanup and opens the real between-period menu.
		var skipped := sim.skip_presentation()
		if skipped == 2 and sim.intermission_pending:
			sim.intermission_pending = false
			_front_intermission(sim.period - 1)
			return
		if skipped != 0:
			_update_view()
			return
	if _pause_alias_pressed() and not sim.finished:
		if front != null:
			_front_pause(0)
		else:
			_open_pause(false)
		return
	if Input.is_action_just_pressed("replay") and not sim.intro and not sim.stars_running and sim.replay.frame_count() > 0:
		_start_replay(false)
		return
	_hotkeys()
	var c := controls.step()
	sim.step(c[0], c[1], c[2], c[3])
	sim.message_frame()
	steps_done += 1
	_play_queued_sfx()
	_play_music()
	_keep_step()
	if demo and (sim.intermission_pending or sim.finished):
		# the end of the demo game's first period (dword_c53f7 = 1): the intro goes on
		_demo_over(1)
		return
	if sim.intermission_pending and front != null:
		# end_of_period -> leave_match_video -> end_match_from_period: the box score of the period
		# and the pause screen of the intermission (pause_menu(1)) before the next period
		sim.intermission_pending = false
		_front_intermission(sim.period - 1)
		return
	sim.intermission_pending = false
	if sim.finished and not end_shown and shot_path == "":
		# three_stars_sequence is over: the pause screen of the finished game (pause_menu(2))
		end_shown = true
		if front != null:
			_front_end()
		else:
			_open_pause(true)
	if shot_path != "" and steps_done >= shot_steps and not shot_taken:
		shot_taken = true
		match OS.get_environment("NHL_SCREENSHOT_MODE"):
			"replay":
				# the replay, 3 seconds after the oldest frame, following the puck carrier
				_start_replay(false)
				sim.replay.press(Replay.B_PLAY, 1)
				sim.replay.seek(90, false, sim)
				sim.replay.follow = maxi(sim.replay.frame.puck_carrier, -1) if sim.replay.frame.puck_carrier < 12 else -1
				_update_view()
			"savedialog":
				# the VCR menu's dialog of two teams played by people (replay_save_dialog)
				_start_replay(false)
				sim.replay.seek(90, false, sim)
				var names := [sim.teams[0].info.city if sim.teams[0].info != null else "",
					sim.teams[1].info.city if sim.teams[1].info != null else ""]
				save_dialog.open(names[0], names[1])
				_update_view()
			"pause":
				_open_pause(false)
				pause_menu.open_menu = 1
				pause_menu.queue_redraw()
			"pauseedit":
				# the new in-game menu's Home Team Edit Lines screen (needs a
				# human home side, like direct launches default to)
				_open_pause(false)
				pause_menu.ig.reveal("edit_home")
				pause_menu._n_activate()
				pause_menu.queue_redraw()
			"highlight":
				# a highlight of Montreal - Toronto (NHL_HL_HOME / NHL_HL_AWAY), 2:1 in the 2nd period,
				# 120 frames in
				shot_taken = false
				play_highlight(int(OS.get_environment("NHL_HL_HOME")) if OS.has_environment("NHL_HL_HOME") else 9,
					int(OS.get_environment("NHL_HL_AWAY")) if OS.has_environment("NHL_HL_AWAY") else 20, [2, 1], 2)
				return
		_screenshot()

# --------------------------------------------------------------------------------------------
# pause screen (pause_menu) and instant replay (instant_replay)
# --------------------------------------------------------------------------------------------

## the demo game is over: 1 at the end of the period, 2 a key was pressed
func _demo_over(result: int) -> void:
	mode = Mode.PAUSED
	front_busy = true
	_stop_sounds()
	app.match_finished(result)

## a screen of the front end comes over the whole match, or goes. Below it nothing of the match is
## worked out or drawn; when it goes, the picture is made anew.
func cover(on: bool) -> void:
	front_busy = on
	visible = not on
	if match_ui != null:
		match_ui.visible = not on
	if app != null:
		app.front_over_match(on)
	_view_due = true

## the pause screen of the front end (pause_menu(0)): back to the game, the replay, or the match is left
func _front_pause(variant: int) -> void:
	mode = Mode.PAUSED
	_stop_sounds()
	cover(true)
	var code: int = await front.pause_menu(variant, self)
	_after_front(code)

## end_match_from_period (0x190be): the box score of the period, the scores around the league, the
## intermission desk (pause_menu(1))
func _front_intermission(period_done: int) -> void:
	mode = Mode.PAUSED
	_stop_sounds()
	cover(true)
	var code: int = await front.intermission(self, period_done)
	_after_front(code)

## X (either pad) skips a goal celebration / bench trip or a period-end
## presentation. Esc is deliberately not included: it opens the ordinary pause
## menu without running the period-break flow.
func _skip_presentation_pressed() -> bool:
	return Input.is_action_just_pressed("p1_x") or Input.is_action_just_pressed("menu_x")

## Esc or X (the back/X keys of either pad) while the three stars run: skips the
## remainder of the presentation and the post-game summaries behind it
func _star_skip_pressed() -> bool:
	return Input.is_action_just_pressed("pause") or Input.is_action_just_pressed("p1_x") \
		or Input.is_action_just_pressed("menu_x") or Input.is_action_just_pressed("ui_cancel")

## end_match_from_loop (0x1920f): the box score of the game, then the post-game
## menu until Sports Central (left) or Exit (quit)
func _front_end() -> void:
	mode = Mode.PAUSED
	_stop_sounds()
	cover(true)
	var code: int = await front.game_end(self)
	app.match_finished(2 if code == 2 else 1)

## the system pause key plus the selected profiles' alternative Esc alias
func _pause_alias_pressed() -> bool:
	return Input.is_action_just_pressed("pause") \
		or Input.is_action_just_pressed("p1_alt_esc") \
		or Input.is_action_just_pressed("p2_alt_esc") \
		or Input.is_action_just_pressed("menu_alt_esc")

## what the front end's pause screen decided: 1 back to the game, 2 the match is left, 7 the replay
func _after_front(code: int) -> void:
	if code == 2:
		app.match_finished(2)
		return
	cover(false)
	if code == 7:
		_start_replay(true)
		return
	if sim.intermission_held:
		sim.end_intermission()
	mode = Mode.MATCH
	sim.fade_in = 1

func _open_pause(after_game: bool) -> void:
	mode = Mode.PAUSED
	pause_menu.open(after_game)
	_stop_sounds()
	# pause_menu: loadsound("pause.iff"), played once on channel 3 at volume 0x4c when the music is on
	if pause_player != null and music_on:
		pause_player.volume_db = linear_to_db(0x4c / 127.0)
		pause_player.play()

## leaving the pause screen: sound_fade(channel 3, 100) fades the recording out over a second
func _fade_pause_music() -> void:
	if pause_player == null or not pause_player.playing:
		return
	var tw := create_tween()
	tw.tween_property(pause_player, "volume_db", -60.0, 1.0)
	tw.tween_callback(pause_player.stop)

func _pause_input() -> void:
	if pause_menu.use_new:
		_pause_input_new()
		return
	var dir := -1
	if Input.is_action_just_pressed("p1_up"):
		dir = 0
	elif Input.is_action_just_pressed("p1_down"):
		dir = 4
	elif Input.is_action_just_pressed("p1_left"):
		dir = 6
	elif Input.is_action_just_pressed("p1_right"):
		dir = 2
	var select := Input.is_action_just_pressed("p1_a") or Input.is_action_just_pressed("ui_accept")
	var back := Input.is_action_just_pressed("pause") or Input.is_action_just_pressed("p1_b") \
		or Input.is_action_just_pressed("p1_alt_esc") or Input.is_action_just_pressed("p2_alt_esc") \
		or Input.is_action_just_pressed("menu_alt_esc")
	if dir >= 0 or select or back:
		pause_menu.input(dir, select, back)

## Genesis-button sampling for the new in-game menu: arrows navigate,
## C (p1_b/menu_c) or Enter confirms, X (p1_x/menu_x) or Esc backs out,
## A (p1_c/menu_a) opens the line options, B (p1_a/menu_b) cycles attributes.
func _pause_input_new() -> void:
	var up := Input.is_action_just_pressed("p1_up")
	var down := Input.is_action_just_pressed("p1_down")
	var left := Input.is_action_just_pressed("p1_left")
	var right := Input.is_action_just_pressed("p1_right")
	var confirm := Input.is_action_just_pressed("p1_b") or Input.is_action_just_pressed("menu_c") \
		or Input.is_action_just_pressed("ui_accept")
	var back := Input.is_action_just_pressed("pause") or Input.is_action_just_pressed("p1_x") \
		or Input.is_action_just_pressed("menu_x") or Input.is_action_just_pressed("ui_cancel") \
		or Input.is_action_just_pressed("p1_alt_esc") or Input.is_action_just_pressed("p2_alt_esc") \
		or Input.is_action_just_pressed("menu_alt_esc")
	var btn_a := Input.is_action_just_pressed("p1_c") or Input.is_action_just_pressed("menu_a")
	var btn_b := Input.is_action_just_pressed("p1_a") or Input.is_action_just_pressed("menu_b")
	if up or down or left or right or confirm or back or btn_a or btn_b:
		pause_menu.new_input(up, down, left, right, confirm, back, btn_a, btn_b)

func _on_menu(action: String) -> void:
	match action:
		"back":
			pause_menu.close()
			_fade_pause_music()
			mode = Mode.MATCH
		"exit":
			get_tree().quit()
		"replay":
			pause_menu.close()
			_fade_pause_music()
			_start_replay(true)

func _start_replay(from_menu: bool) -> void:
	replay_from_menu = from_menu
	mode = Mode.REPLAY
	_stop_sounds()
	sim.replay.begin_playback()
	vcr.selected = Replay.B_PLAY
	vcr.visible = true
	hud.visible = false
	panel_view.visible = false
	_update_view()

func _end_replay() -> void:
	if not saved_highlight.is_empty():
		# the highlight of the reel is over: back to the front end
		_stop_sounds()
		mode = Mode.PAUSED
		front_busy = true
		if app != null:
			app.match_finished(0)
		return
	vcr.visible = false
	hud.visible = true
	panel_view.visible = true
	sim.last_sfx = -1
	sim.replay.held_sfx = -1
	_stop_sounds()
	if replay_from_menu and front != null and not end_shown:
		_front_pause(0)
	elif (replay_from_menu or end_shown) and pause_menu != null:
		mode = Mode.PAUSED
		pause_menu.visible = true
	else:
		mode = Mode.MATCH
	_update_view()

## replay_menu (0x7f0af): with one team played by a person (or both by the same) the replay is
## saved to that team's reel at once; else the dialog asks: the home team, the away team, both or
## neither. The replay waits a second (settimeout / waittimeout) and goes on paused. The disk's
## free space is not checked (the original refuses a record that does not fit: GADGET6 from then).
func _replay_menu() -> void:
	saving = true
	var p1 := Session.p1_team
	var p2 := Session.p2_team
	var started := Time.get_ticks_msec()
	if p1 < 0 or p2 < 0 or p1 == p2:
		var t := p1 if p1 >= 0 else p2
		_save_highlight(0 if home_team == t else 1)
	else:
		var names := ["", ""]
		for side in 2:
			var info: Database.TeamInfo = sim.teams[side].info
			names[side] = info.city if info != null else ""
		save_dialog.open(names[0], names[1])
		var k: int = await save_dialog.chosen
		save_dialog.press(k)
		started = Time.get_ticks_msec()
		match k:
			0:
				_save_highlight(0)
			1:
				_save_highlight(1)
			2:
				if _save_highlight(0) == 0:
					_save_highlight(1)
	while Time.get_ticks_msec() - started < 1000:
		await get_tree().process_frame
	save_dialog.visible = false
	sim.replay.mode = Replay.MODE_PAUSE
	saving = false
	_update_view()

## the keyboard on the dialog (the port's): up / down move the outline, A or Enter chooses
func _save_dialog_keys() -> void:
	if not save_dialog.visible or save_dialog.pressed >= 0:
		return
	if Input.is_action_just_pressed("p1_up"):
		save_dialog.selected = (save_dialog.selected + 3) % 4
		save_dialog.queue_redraw()
	elif Input.is_action_just_pressed("p1_down"):
		save_dialog.selected = (save_dialog.selected + 1) % 4
		save_dialog.queue_redraw()
	elif Input.is_action_just_pressed("p1_a") or Input.is_action_just_pressed("ui_accept"):
		save_dialog.chosen.emit(save_dialog.selected)

## replay_save_highlight (0x7fa10): the record (HighlightReel) added at the end of the team's
## TEAM.HI in the league's directory; 0, or 1 when the file cannot be written
func _save_highlight(side: int) -> int:
	var l: League = Session.league
	if l == null:
		return 1
	var month := 0
	var day := 0
	if Session.game_number >= 0:
		var g := l.game(Session.game_number)
		if g.size() >= 2:
			month = g[0]
			day = g[1]
	var info: Database.TeamInfo = sim.teams[side].info
	var abbrev := info.abbrev if info != null else HighlightReel.abbrev(home_team if side == 0 else away_team)
	var rec := HighlightReel.record(sim, home_team, away_team, month, day)
	var path := l.dir.path_join(abbrev + ".HI")
	var f := FileAccess.open(path, FileAccess.READ_WRITE) if FileAccess.file_exists(path) else FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return 1
	f.seek_end()
	f.store_buffer(rec)
	f.close()
	return 0

## replay_control_loop: a held button (mouse on the panel, or the keyboard selection with A)
## repeats every frame; a click on the ice picks the camera
func _replay_step(ticks: int) -> void:
	var r := sim.replay
	if saving:
		_save_dialog_keys()
		return
	var button := -1
	if Input.is_action_just_pressed("p1_left"):
		vcr.selected = Replay.BUTTONS[vcr.selected][4]
	elif Input.is_action_just_pressed("p1_right"):
		vcr.selected = Replay.BUTTONS[vcr.selected][5]
	if Input.is_action_pressed("p1_a") or Input.is_action_pressed("ui_accept"):
		button = vcr.selected
	if Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
		var m := get_viewport().get_mouse_position()
		if m.y >= VcrView.Y + _cam_oy():
			var b := VcrView.button_at(int(m.x) - _cam_ox(), int(m.y) - _cam_oy())
			if b >= 0:
				button = b
				vcr.selected = b
	if Input.is_action_just_pressed("pause") or Input.is_action_just_pressed("replay"):
		button = Replay.B_EXIT
	if button == Replay.B_MENU and menu_off:
		button = -1          # replay_control_loop: no menu on GADGET6
	if button == Replay.B_MENU:
		# replay_menu once a press, then the replay waits paused (dword_ed754 = 4)
		if not menu_down:
			menu_down = true
			_replay_menu()
		return
	menu_down = false
	var speed: Variant = r.press(button, ticks)
	if speed == null:
		_end_replay()
		return
	var n := r.advance(int(speed))
	r.seek(n, (r.mode & 0x3f) == Replay.MODE_PLAY, sim)
	_play_queued_sfx()
	_keep_step()

func _unhandled_input(event: InputEvent) -> void:
	if front_busy:
		return           # what is pressed or clicked now is for the front end's screen
	if (select_art.is_valid() and event is InputEventKey
			and event.pressed and not event.echo and not saving
			and event.get_keycode_with_modifiers() == KEY_G):
		if hd == null:
			if online != null:
				return       # opening the pack takes seconds, and the match would run on
			# --classic starts without opening any packs.
			hd_enabled = true
			select_art.call()
			if hd == null:
				return
		else:
			hd_enabled = not hd_enabled
			apply_art()
		_update_view()
		return
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		var pos: Vector2 = event.position
		if saving:
			# replay_menu: a click on a row of the dialog chooses it
			var k := SaveDialog.row_at(int(pos.x) - _cam_ox(), int(pos.y))
			if k >= 0 and save_dialog.visible and save_dialog.pressed < 0:
				save_dialog.chosen.emit(k)
			return
		if mode == Mode.PAUSED:
			if pause_menu != null:
				pause_menu.click(pos)
		elif mode == Mode.REPLAY and pos.y < VcrView.Y + _cam_oy():
			# the rink: follow the sprite there or look at the spot
			var origin := _view_origin()
			var w := _screen_to_world(pos, origin)
			sim.replay.click(w.x, w.y)

func _stop_sounds() -> void:
	if online == null:
		sim.sfx_queue.clear()       # (online these belong to the match, which clears them itself)
		# the pause screen (leave_match_video) and the replay stop the organ (stop_crowd_loop)
		sim.music_queue.clear()
	if announcer != null:
		announcer.stop()
	if music != null:
		music.stop_all()

## handle_hotkey: F1-F4 lines of player 1, F5-F8 lines of player 2, F9 / F10 pull the goalie,
## and those of _view_hotkeys
func _hotkeys() -> void:
	_view_hotkeys()
	for p in 2:
		var team := (sim.user1_team if p == 0 else sim.user2_team) - 1
		if team < 0:
			continue
		for k in 4:
			if Input.is_action_just_pressed("p%d_line%d" % [p + 1, k + 1]):
				sim.line_hotkey[team] = k
				sim.line_hotkey_req[team] = 1
		if Input.is_action_just_pressed("p%d_pull_goalie" % (p + 1)):
			Lines.toggle_pull_goalie(sim, team)

## what is only seen and heard here, so it works in an online match too: Tab the numbers of every
## player, S the sound effects (and the crowd), M the organ. The announcer's busy time online is
## counted by SpeechClock, whether or not he is heard.
func _view_hotkeys() -> void:
	if Input.is_action_just_pressed("toggle_names"):
		show_names = not show_names
	if Input.is_action_just_pressed("toggle_sfx"):
		sfx_on = not sfx_on
		if not sfx_on:
			_stop_sounds()
	if Input.is_action_just_pressed("toggle_music"):
		# option_flags 0x40: off stops the song and the sequencer's notes (music_disable)
		music_on = not music_on
		if music != null:
			music.set_music_enabled(music_on)
		if pause_player != null and not music_on:
			pause_player.stop()

func _screenshot() -> void:
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	var err := img.save_png(shot_path)
	print("screenshot %s: %s" % [shot_path, error_string(err)])
	get_tree().quit()

# --------------------------------------------------------------------------------------------
# sound
# --------------------------------------------------------------------------------------------

## play_sfx of the original queues sound ids; update_ambient_audio keeps the crowd loop running
func _play_queued_sfx() -> void:
	if music == null or not sfx_on:
		sim.sfx_queue.clear()
		return
	# play_sfx -> snd_play_patch: the effect on the driver of its record (the digital driver's
	# voices, the OPL2, the speaker or the MT-32), the note ending after the record's length
	for id in sim.sfx_queue:
		music.play_effect(id)
	sim.sfx_queue.clear()
	# update_ambient_audio: the crowd of the frame (the replay's recorded crowd)
	var crowd := sim.crowd_noise
	if _on_tape():
		crowd = sim.replay.frame.crowd
	music.ambient(crowd, maxi(frame_ticks, 1), sfx_on)

## play_speech / stop_crowd_loop of the simulation: the organ songs (MusicCues)
func _play_music() -> void:
	if music == null or cues == null:
		sim.music_queue.clear()
		return
	for id in sim.music_queue:
		if id < 0:
			music.stop_song()
		elif music_on:
			music.play_song(cues.song_for(id))
	sim.music_queue.clear()

# --------------------------------------------------------------------------------------------
# view
# --------------------------------------------------------------------------------------------

## what the picture being drawn shows (DrawnScene): the simulation, or the frame of the replay, at
## this moment. Once for each picture; whoever draws reads `picture`.
func take_picture() -> void:
	var p := picture
	p.kind = {Mode.REPLAY: DrawnScene.REPLAY, Mode.HIGHLIGHT: DrawnScene.HIGHLIGHT}.get(mode, DrawnScene.LIVE)
	p.entities = _entities()
	if _on_tape():
		var f: ReplayFrame = sim.replay.frame
		p.user1 = f.user1_slot
		p.user2 = f.user2_slot
		p.carrier = f.puck_carrier
		p.blocked = false
		p.box = f.box_count
		p.follow = sim.replay.follow
	else:
		p.user1 = sim.user1_slot
		p.user2 = sim.user2_slot
		p.carrier = sim.puck_carrier
		p.blocked = sim.controls_blocked
		p.box = sim.box_count
		p.follow = -1
	p.step = sim.step_count
	if p.kind == DrawnScene.HIGHLIGHT:
		p.step = steps_done
	elif p.kind == DrawnScene.REPLAY:
		# one frame every second step, in a ring that starts at its oldest frame
		var tape := sim.replay
		p.step = posmod(tape.read - (tape.write if tape.wrapped else 0), Replay.SIZE) / Replay.FRAME * 2
	p.glide = glide
	p.fraction = Engine.get_physics_interpolation_fraction()
	p.far = _cam_is_far()
	p.fit = FAR_SCALE if p.far else 1.0
	p.room = Vector2(_cam_view_w(), _cam_view_h())
	p.corner = Vector2(_cam_rx(), _cam_ry())
	p.fine = maxf(get_viewport().get_screen_transform().get_scale().x, 0.01) if is_inside_tree() else 1.0

## the replay has a frame to show
func _on_tape() -> bool:
	return mode == Mode.REPLAY and sim.replay.frame != null

func _entities() -> Array:
	return sim.replay.frame.entities if _on_tape() else sim.entities

func _view_origin() -> Vector2i:
	if _on_tape():
		var cam := sim.replay.camera()
		return Vector2i(clampi(cam.x + 0x20, 0, RINK_W - _cam_view_w()), clampi(0xec - cam.y, 0, RINK_H - _cam_view_h()))
	# Sim.view_origin() maps the same camera state onto the original 320x168 bounds; the
	# Close view maps it onto its own bounds instead (the simulation is untouched, so
	# replays and golden comparisons of the camera state are unaffected). RINK_W - VIEW_W
	# is 0: the whole rink width is always visible, horizontal panning is gone.
	return Vector2i(clampi(sim.camera_x + 0x20, 0, RINK_W - _cam_view_w()), clampi(0xec - sim.camera_y, 0, RINK_H - _cam_view_h()))

## camera-mode geometry (MatchSettings.camera; unknown modes render as Close).
## Close is the current fixed-width view; Original reconstructs the
## pre-widescreen mapping (commit 0d9d684's parent: a 320x168 window onto the
## 384x592 rink, panning x in 0..0x40 and y in 0..0x1a8, the 32px scoreboard
## below), centred as a 320x200 region in the same 384x216 screen.
func _cam_is_orig() -> bool:
	return camera_mode == MatchSettings.CAM_ORIG

func _cam_is_far() -> bool:
	return camera_mode == MatchSettings.CAM_FAR

## world-to-screen scale (Far shrinks the rink to its ~80% region; the other
## modes map 1:1)
## (close_up: the HD goal camera, view/hd/goal.gd)
func _cam_scale() -> float:
	return (FAR_SCALE if _cam_is_far() else 1.0) * picture.close_up

## ice-view size in world units (Far: the scaled window; Close: full width;
## Original: the historical 320x168 window)
func _cam_view_w() -> int:
	if _cam_is_far():
		return FAR_VIEW_W
	return ORIG_VIEW_W if _cam_is_orig() else VIEW_W

func _cam_view_h() -> int:
	if _cam_is_far():
		return FAR_VIEW_H
	return ORIG_VIEW_H if _cam_is_orig() else VIEW_H

## top-left of the ice region on the 384x216 screen
func _cam_rx() -> int:
	return ORIG_X0 if _cam_is_orig() else 0

func _cam_ry() -> int:
	return ORIG_Y0 if _cam_is_orig() else 0

## screen offset of the 320-wide panel art (HUD, replay, dialogs, pause)
func _cam_ox() -> int:
	return ORIG_X0 if _cam_is_orig() else VIEW_X0

func _cam_oy() -> int:
	return ORIG_Y0 if _cam_is_orig() else VIEW_Y0

## switch the camera live (the in-game Game Settings row): unknown modes
## fall back to Fixed Width Close. Re-applies every mode-dependent offset
## and redraws the rink at once; the sim camera state is untouched.
func apply_camera(mode: int) -> void:
	set_camera(mode)
	_update_view()

## set the camera and re-apply every mode-dependent offset without redrawing
## (null-safe so headless harnesses can drive the mode selection)
func set_camera(mode: int) -> void:
	camera_mode = MatchSettings.camera_clamped(mode)
	if hud != null:
		hud.camera_mode = camera_mode
		hud.view_offset = Vector2(_cam_ox(), _cam_oy())
	if panel_view != null:
		panel_view.camera_mode = camera_mode
	if vcr != null:
		vcr.view_offset = Vector2(_cam_ox(), _cam_oy())
	if save_dialog != null:
		save_dialog.position = Vector2(_cam_ox(), 0)
	if pause_menu != null:
		pause_menu.position = Vector2(_cam_ox(), _cam_oy())

## Far sprite-snapping helper: texture origin screen = (p + off) * s + wpos
## (uniform world scale s = FAR_SCALE, no per-actor counter-scaling: Far keeps
## exactly Close's proportions). Snapping p so the origin lands on integer
## viewport pixels keeps nearest sampling identical until the sprite truly
## reaches the next viewport pixel. Together with the snapped shared offset
## and the viewport-resolution overlay, every dynamic texture origin in Far
## is integer every frame, so no relative popping is possible.
static func far_snap_origin(p: Vector2, off: Vector2, wpos: Vector2) -> Vector2:
	var sx := (p.x + off.x) * FAR_SCALE + wpos.x
	var sy := (p.y + off.y) * FAR_SCALE + wpos.y
	return Vector2((round(sx) - wpos.x) / FAR_SCALE - off.x, (round(sy) - wpos.y) / FAR_SCALE - off.y)

static func _hd_default() -> bool:
	var args := OS.get_cmdline_user_args()
	if "--classic" in args:
		return false
	if OS.has_feature("web"):
		return HdDownload.wanted() and HdAssets.available()   # App.gd brings the files in
	return "--hd" in args or (DisplayServer.get_name() != "headless" and HdDownload.wanted())

## the graphics chosen (hd, hd_enabled) go onto the rink, the panels and the window
func apply_art() -> void:
	if hd != null:
		hd.motion.previous.clear()
	var active := hd != null and hd_enabled
	if classic_rink != null:
		rink.texture = hd.arena if active else classic_rink
	rink.scale = HdPack.UNIT if active else Vector2.ONE
	rink.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR if active else CanvasItem.TEXTURE_FILTER_PARENT_NODE
	center_crest.visible = active
	hd_glass.visible = active
	hd_glass.texture = hd.glass if active else null
	if active:
		center_crest.texture = hd.ice if hd.ice != null else hd.crests[0]
		# Frost just the ice crest, keeping the shirt and HUD textures at full strength.
		center_crest.modulate.a = 0.48 if hd.bowl != null else 1.0
		center_crest.scale = Vector2(46, 30) / center_crest.texture.get_size()
	if hd != null and hd.bowl != null:
		hd.bowl.attach(world, active)
	if overlay != null:
		# Both centres' names must read even when the lower skater covers the upper label.
		if active and hd_name_ink == null:
			hd_name_ink = ShaderMaterial.new()
			hd_name_ink.shader = preload("res://shaders/name_clearance.gdshader")
		overlay.z_index = 650 if active else 50
		overlay.material = hd_name_ink if active else null
	if hud != null:
		hud.hd = hd if active else null
	# Keep the logical viewport and mouse coordinates intact, including non-Glide screenshots.
	if not front_busy:
		var native_size: bool = active or glide != null or (app != null and app.glide)
		get_window().content_scale_mode = Window.CONTENT_SCALE_MODE_CANVAS_ITEMS if native_size \
			else Window.CONTENT_SCALE_MODE_VIEWPORT
		TruePixels.fit(get_window())
		TruePixels.limit(active)

## after a step, or another picture of the tape: what a picture has to know of every step is kept
## now, the last two places of everybody (Glide) and how far each motion is (HdMotion). The rest is
## worked out once for each picture that is drawn, however many steps came since (settle_view).
func _keep_step() -> void:
	_view_due = true
	var ents := _entities()
	if glide != null:
		glide.take(Vector2(_view_origin()), ents)
	if hd == null:
		return
	if mode == Mode.REPLAY:
		hd.motion.previous.clear()
	elif hd_enabled and assets_ok:
		for i in 12:
			var e: Entity = ents[i]
			if e.frame >= 0 and frames.has(e.frame) and hd.texture(e.frame, DrawnScene.team_of(e.slot), frames[e.frame]) != null:
				hd.stride(e, DrawnScene.team_of(e.slot), sim.step_count, sim.puck_carrier == i)

## the picture as the match is now, at once
func _update_view() -> void:
	_keep_step()
	settle_view()

func settle_view() -> void:
	if not _view_due or front_busy:
		return
	_view_due = false
	take_picture()
	var ents := picture.entities
	var carrier := picture.carrier
	var origin := _view_origin()
	var s := _cam_scale()
	world.scale = Vector2(s, s)
	world.position = Vector2(_cam_rx() - origin.x * s, _cam_ry() - origin.y * s)
	if _cam_is_far():
		# single rounding point for the static scene: the shared camera offset
		# lands on integer viewport pixels, so static textures keep identical
		# nearest sampling until the camera truly reaches the next pixel.
		world.position = Vector2(round(world.position.x), round(world.position.y))
	# Far keeps Close's exact proportions (uniform 0.8 world, no per-actor
	# counter-scaling). Moving actors snap their texture origins as well (see
	# far_snap_origin): with every dynamic origin integer every frame, sampling
	# stays put and no relative popping is possible; static actors are already
	# stable under the snapped offset.
	for i in ents.size():
		var e = ents[i]
		var visible: bool = e.on_ice() or e.slot == Entity.Slot.PUCK or e.slot == Entity.Slot.NET_TOP or e.slot == Entity.Slot.NET_BOTTOM
		var z: int = WORLD_Y - e.yi
		var force_mirror := false
		if e.slot == Entity.Slot.SHADOW:
			# draw_sprites: the shadow entity shows the puck's shadow (0x189) while the puck is up,
			# frames 0x22a..0x237 (over the end boards behind the bottom goal line), 0x284..0x288
			# mirrored on the left; draw_nets_and_effects draws the Stanley Cup (frames > 0x361)
			var f: int = e.frame
			var puck_e = ents[Entity.Slot.PUCK]
			visible = false
			# (drawn first, before the puck and the players: the puck covers it)
			z = -401
			if f >= 0x284 and f <= 0x288:
				visible = true
				force_mirror = e.xi < 0
			elif f == 0x189 and puck_e.zi >= 0 and carrier != Entity.Slot.REFEREE:
				visible = true
			elif f > 0x229 and f < 0x238:
				visible = true
				if e.yi < 0:
					z = 4100
			elif f > 0x361 and mode != Mode.REPLAY and sim.intermission_camera:
				visible = true
				z = -550
		if e.slot == Entity.Slot.PUCK:
			if e.zi < 0 or carrier == Entity.Slot.REFEREE:
				visible = false      # in the referee's hand
			elif carrier >= 0 or e.zi <= 0xc:
				z = -400             # under the players (drawn before them); in the air it is sorted in
			if carrier < 0 and e.yi < -0x108 and e.zi >= 0:
				z = 4100             # behind the bottom goal line: over the end boards
		var sx: int = e.xi + WORLD_X
		var sy: int = WORLD_Y - e.yi - (e.zi * 3) / 2
		var spr := sprites[i]
		var ph := placeholders[i]
		# Far keeps Close's exact proportions (uniform 0.8 world, no per-actor
		# counter-scaling); dynamic texture origins snap to integer viewport
		# pixels so sampling stays put (see far_snap_origin).
		var far_snap := _cam_is_far()
		if assets_ok and e.frame >= 0 and frames.has(e.frame):
			var mirrored: bool = ((e.flags4 & Entity.F4_MIRROR) != 0 and e.slot < 12) or force_mirror
			var team := DrawnScene.team_of(e.slot)
			var shape: Shpi.Shape = frames[e.frame]
			var art := hd.texture(e.frame, team, shape) if hd != null and hd_enabled else null
			var step_art: Array = []
			if art != null and i < 12:
				if mode != Mode.REPLAY:
					step_art = hd.stride(e, team, sim.step_count, carrier == i)
				elif e.frame >= 184 and e.frame < 216:
					# Replays record the displayed key, without an animation cursor.
					step_art = hd.motion.lookup(e.frame, 0, team)
				if not step_art.is_empty():
					art = step_art[0]
			spr.texture = art if art != null else _texture(e.frame, team, mirrored)
			spr.scale = HdPack.UNIT if art != null else Vector2.ONE
			spr.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR if art != null else CanvasItem.TEXTURE_FILTER_PARENT_NODE
			spr.flip_h = mirrored
			var cx := shape.width - 1 - shape.center_x if mirrored else shape.center_x
			var origin_offset := Vector2(-cx, -shape.center_y)
			spr.offset = origin_offset * HdPack.SCALE if art != null else origin_offset
			if not step_art.is_empty():
				var pad: Vector4 = step_art[2]
				spr.offset -= Vector2(pad.z if mirrored else pad.x, pad.y)
			if team >= 0:
				if art != null:
					var patch: Array = hd.patches[team].get(e.frame, []) if step_art.is_empty() else step_art[1]
					badges[i].apply(patch, hd.crests[team], hd.dark[team], e.number, spr)
				elif spr.material != null and i < badges.size():
					badges[i].clear(spr)
			spr.position = Vector2(sx, sy)
			if far_snap:
				spr.position = far_snap_origin(spr.position, origin_offset, world.position)
			spr.z_index = clampi(z, RenderingServer.CANVAS_ITEM_Z_MIN, RenderingServer.CANVAS_ITEM_Z_MAX)
			spr.visible = visible
			ph.visible = false
		else:
			spr.visible = false
			ph.position = Vector2(sx, sy)
			if far_snap:
				ph.position = far_snap_origin(ph.position, Vector2.ZERO, world.position)
			ph.z_index = WORLD_Y - e.yi
			ph.visible = visible and not (assets_ok and e.slot < 12)
	_update_box(picture.box)
	_update_crowd()
	# draw_sprites: the near end boards cover the sprites when the camera is at the bottom end
	var cam_y := sim.camera_y
	if _on_tape():
		cam_y = sim.replay.camera().y
	end_boards.visible = end_boards.texture != null and cam_y < -0x90 and not hd_glass.visible
	_update_markers()
	overlay.queue_redraw()

## a drawn frame between two steps (Glide): the places _update_view gave, moved to where things are
## at this moment. Every picture starts on a whole pixel of the screen, so its pixels keep their
## shape while it moves
func _glide_view() -> void:
	var ents := picture.entities
	if ents.size() != sprites.size():
		return
	glide.at(picture.fraction)
	var px := picture.fine
	var eye: Vector2 = hd_stage.look(glide.camera) if hd_stage != null else glide.camera
	var s := _cam_scale()
	world.scale = Vector2(s, s)
	world.position = ((Vector2(_cam_rx(), _cam_ry()) - eye * s) * px).round() / px
	for i in ents.size():
		var spr := sprites[i]
		var node: Node2D = spr if spr.visible else placeholders[i]
		if node.visible:
			var g := glide.entity(i)
			node.position = picture.on_pixel(Vector2(g.x + WORLD_X, WORLD_Y - g.y - g.z * 1.5))
	var origin := Vector2(_view_origin())
	for m in 3:
		if markers[m].visible:
			if marker_on[m] >= 0:
				var g := glide.entity(marker_on[m])
				markers[m].position = picture.on_pixel(Vector2(g.x + WORLD_X, WORLD_Y - g.y))
			else:
				# an arrow stays at the edge of the view
				markers[m].position = picture.on_pixel(marker_edge_at[m] - origin + glide.camera)
	overlay.queue_redraw()

## draw_nets_and_effects: the 18 figures at their spots (mirrored at the bottom end), then the
## away and the home bench: the base picture 0x60 under overlay frames (> 100) or when nobody
## stands up, the bench frame in the team colours, and frame 100 over the home bench
func _update_crowd() -> void:
	var ids: Array = []
	var counters: Array = []
	if _on_tape():
		ids = sim.replay.frame.effect_ids
		counters = sim.replay.frame.effect_frames
	else:
		for r: Crowd.Record in sim.crowd:
			ids.append(r.id)
			counters.append(r.counter)
	for c in crowd_sprites:
		c.visible = false
	if hd != null and hd_enabled:
		if hd.bowl != null:
			hd.bowl.update(ids, counters)
		return
	if not assets_ok or effect_frames.is_empty() or ids.size() < 20:
		return
	for i in 18:
		var id: int = ids[i]
		if id < 0:
			continue
		var spot: Array = Tables.crowd_spots[id]
		_effect(crowd_sprites[i], Crowd.frame_of(id, counters[i]), spot[0], spot[1], spot[1] > 0xc0, -1)
	var k := 18
	for team in [1, 0]:
		var rec: int = 0x13 if team == 1 else 0x12
		var id: int = ids[rec]
		var f := -1 if id < 0 else Crowd.frame_of(id, counters[rec])
		if f > 100 or id < 0:
			_effect(crowd_sprites[k], 0x60, 4, Tables.bench_y[team], false, team)
		k += 1
		if f >= 0:
			var spot: Array = Tables.crowd_spots[id]
			_effect(crowd_sprites[k], f, spot[0], spot[1], false, team)
		k += 1
		if team == 0:
			_effect(crowd_sprites[k], 100, 4, Tables.bench_y[0], false, -1)
		k += 1

func _effect(spr: Sprite2D, frame: int, x: int, y: int, mirror: bool, team: int) -> void:
	if not effect_frames.has(frame):
		spr.visible = false
		return
	var shape: Shpi.Shape = effect_frames[frame]
	var key := "fx%d|%d|%d" % [frame, team, 1 if mirror else 0]
	if not tex_cache.has(key):
		tex_cache[key] = shape.to_texture(palette.colors, palette.table(team, mirror) if team >= 0 else PackedByteArray())
	spr.texture = tex_cache[key]
	spr.flip_h = mirror
	var cx := shape.width - 1 - shape.center_x if mirror else shape.center_x
	spr.offset = Vector2(-cx, -shape.center_y)
	spr.position = Vector2(x, y)
	spr.visible = true

## draw_sprites: the players sitting in the boxes, frame 0x17e at (0xb3, -(n + 3) * 0xb) for the
## home team and (0xb3, (n + 3) * 0xb) for the visitors, up to three each
func _update_box(counts: Array) -> void:
	for t in 2:
		for n in 3:
			var b := box_sprites[t * 3 + n]
			if not assets_ok or n >= counts[t] or not frames.has(0x17e):
				b.visible = false
				continue
			var shape: Shpi.Shape = frames[0x17e]
			var y := (n + 3) * 0xb * (1 if t == 1 else -1)
			var art := hd.texture(0x17e, t, shape) if hd != null and hd_enabled else null
			b.texture = art if art != null else _texture(0x17e, t, false)
			b.scale = HdPack.UNIT if art != null else Vector2.ONE
			b.offset = Vector2(-shape.center_x, -shape.center_y) / b.scale
			# box sitters never locomote: static positions stay exactly stable
			# under the snapped shared offset, no per-sprite work needed
			b.position = Vector2(0xb3 + WORLD_X, WORLD_Y - y)
			b.z_index = WORLD_Y - y
			b.visible = true

## draw_sprites: the frames under the controlled players (389 / 390) and the puck carrier (391);
## a controlled player outside the view gets an arrow at the edge instead (arrow_frames by the
## direction of joystick_direction, mirrored on the left side)
const ARROW_DIR := [0, 1, 5, 0, 3, 2, 4, 3, 7, 8, 6, 7, 0, 1, 5, 0]    # unk_d41b7: edge flags -> direction

## clamp a controlled-player marker into the ice view (world units): arrows at
## the edge when the player is outside, like the 0d9d684 mapping generalized
## over the view size. Returns [x, y, edge flags].
static func _marker_edge(x: int, y: int, origin: Vector2i, vw: int, vh: int) -> Array:
	var flags := 0
	if y < WORLD_Y - (origin.y + vh):
		flags = 2
		y = WORLD_Y - (origin.y + vh)
	elif y >= WORLD_Y - origin.y:
		flags = 1
		y = WORLD_Y + 1 - origin.y
	# the view spans world x [origin.x - WORLD_X, origin.x + vw - WORLD_X]
	var right := origin.x + (vw - WORLD_X)
	var left := origin.x - WORLD_X
	if flags == 0:
		if x >= right:
			x = right - 1
			flags = 4
		elif x < left:
			x = left
			flags = 8
	else:
		if x >= right - 0xc:
			x = right - 0xd
			flags |= 4
		elif x < left + 0xc:
			x = left + 0xc
			flags |= 8
	return [x, y, flags]

## rink click (screen pixels) to world units for the replay camera pick: the
## inverse of the world mapping (region offset, origin, mode scale)
func _screen_to_world(pos: Vector2, origin: Vector2i) -> Vector2i:
	var s := _cam_scale()
	return Vector2i(int((pos.x - _cam_rx()) / s) + origin.x - WORLD_X,
		WORLD_Y - (int((pos.y - _cam_ry()) / s) + origin.y))

func _update_markers() -> void:
	var ents := picture.entities
	var slots := [picture.user1, picture.user2, picture.carrier]
	var origin := _view_origin()
	for k in 3:
		var m := markers[k]
		var slot: int = slots[k]
		if not assets_ok or slot < 0 or slot >= 12 or (k < 2 and picture.blocked):
			m.visible = false
			continue
		var e = ents[slot]
		if e.frame < 0:
			m.visible = false
			continue
		var frame: int = Tables.marker_frames[k]
		var x: int = e.xi
		var y: int = e.yi
		var mirror := false
		marker_on[k] = slot
		if k < 2:
			var edge := _marker_edge(x, y, origin, _cam_view_w(), _cam_view_h())
			x = edge[0]
			y = edge[1]
			var flags: int = edge[2]
			if flags != 0:
				marker_on[k] = -1
				marker_edge_at[k] = Vector2(x + WORLD_X, WORLD_Y - y)
				var dir: int = ARROW_DIR[flags & 0xf]
				frame = Tables.arrow_frames[k][dir - 1] if dir >= 1 and dir <= 8 else frame
				mirror = (flags & 8) != 0
		if not frames.has(frame):
			m.visible = false
			continue
		var shape: Shpi.Shape = frames[frame]
		var art := hd.texture(frame, -1, shape) if hd != null and hd_enabled else null
		m.texture = art if art != null else _texture(frame, 0, mirror)
		m.scale = HdPack.UNIT if art != null else Vector2.ONE
		m.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR if art != null else CanvasItem.TEXTURE_FILTER_PARENT_NODE
		m.flip_h = mirror
		var cx := shape.width - 1 - shape.center_x if mirror else shape.center_x
		var offset := Vector2(-cx, -shape.center_y)
		m.offset = offset * HdPack.SCALE if art != null else offset
		# markers follow their players, so their origins snap like sprites
		m.position = Vector2(x + WORLD_X, WORLD_Y - y)
		if _cam_is_far():
			m.position = far_snap_origin(m.position, offset, world.position)
		m.z_index = WORLD_Y - y - 1
		m.visible = true

## world point to screen pixels for the viewport-resolution overlay: the same
## mapping the scaled world uses (region offset, origin, mode scale), so
## labels anchor exactly to their sprites. In Fixed Width Far the result is
## quantized to integer viewport pixels: glyph origins then rasterize
## identically every frame instead of resampling thin strokes per position.
func _world_to_screen(p: Vector2) -> Vector2:
	var sp := p * _cam_scale() + world.position
	if _cam_is_far() and glide == null:
		sp = Vector2(round(sp.x), round(sp.y))
	return sp

## Fixed gap in viewport units from the displayed skate pivot. A turn, a
## pass or a replay seek must never send the name to a different side.
const HD_LABEL_OFFSET := Vector2(0, 10)
const HD_NAME_COLOR := Color("142441")
const HD_USER_COLORS := [Color("ad2430"), Color("1048b4")]

func _hd_label(slot: int) -> Vector2:
	return _hd_skates(slot) + HD_LABEL_OFFSET

func _hd_skates(slot: int) -> Vector2:
	var lead: Vector2 = hd_stage.lead(slot) if hd_stage != null else Vector2.ZERO
	return _world_to_screen(sprites[slot].position + lead)

## A label that lies over another skater steps back instead of moving away. It
## eases on the clock of the screen, so any number of steps between two
## pictures looks the same. A label that was not shown starts settled.
const HD_LABEL_FAINT := 0.45
const HD_LABEL_EASE := 0.15
var _hd_label_ink := PackedFloat32Array()
var _hd_label_seen := PackedInt64Array()

func _hd_label_alpha(slot: int, box: Rect2) -> float:
	if _hd_label_ink.is_empty():
		_hd_label_ink.resize(12)
		_hd_label_seen.resize(12)
	var now := Time.get_ticks_msec()
	var gone := now - _hd_label_seen[slot]
	var fresh := _hd_label_seen[slot] == 0 or gone > 400
	var scale := _cam_scale()
	# A faint label waits for a little more room before it comes back.
	if not fresh and _hd_label_ink[slot] < 0.99:
		box = box.grow(scale)
	var body := Vector2(18, 34) * scale
	var goal := 1.0
	for i in 12:
		if i != slot and sprites[i].visible and box.intersects(Rect2(_hd_skates(i) - Vector2(body.x / 2, body.y), body)):
			goal = HD_LABEL_FAINT
			break
	_hd_label_seen[slot] = now
	_hd_label_ink[slot] = goal if fresh else move_toward(_hd_label_ink[slot], goal, gone / 1000.0 * (1.0 - HD_LABEL_FAINT) / HD_LABEL_EASE)
	return _hd_label_ink[slot]

## Tie the ink to the red/blue control rings, even when the visitors are P1.
## Use the displayed slots so a replay seek also restores the recorded users.
func _hd_label_color(slot: int) -> Color:
	if picture.user1 >= 0 and picture.user2 >= 0:
		if slot == picture.user1:
			return HD_USER_COLORS[0]
		if slot == picture.user2:
			return HD_USER_COLORS[1]
	return HD_NAME_COLOR

## Leave a small transparent area around the puck and its actual shadow.
## The shadow slot also carries other effects, which should not mask text.
func _hd_name_clearance(ents: Array) -> void:
	var scale := _cam_scale()
	var puck := sprites[Entity.Slot.PUCK]
	var shadow := sprites[Entity.Slot.SHADOW]
	var outside := Vector2(-100, -100)
	var show_shadow: bool = shadow.visible and ents[Entity.Slot.SHADOW].frame == 393
	hd_name_ink.set_shader_parameter("viewport", get_viewport_rect().size)
	hd_name_ink.set_shader_parameter("camera_scale", scale)
	hd_name_ink.set_shader_parameter("puck", _world_to_screen(puck.position) if puck.visible else outside)
	var center := _world_to_screen(shadow.position) - Vector2(0.5, 0.5) * scale
	hd_name_ink.set_shader_parameter("shadow", center if show_shadow else outside)

## draw_player_number: the jersey number below the skates in the NUMSHP digits with the position
## letter for the highlighted players (the controlled players and the carrier, in a replay also
## the followed player; plus, in the two (all) cursor modes, every player of a team using one)
## and, without the letter, for the others only with show_names (Tab). When that player's team
## uses a name mode, the surname (solid two-pass score font, centered on the same
## anchor) replaces the number+letter; the star markers and the
## labeled-player choice are unchanged.
func _draw_numbers() -> void:
	if not assets_ok or digit_shapes.size() < 10:
		return
	var ents := picture.entities
	if hd_enabled and hd != null:
		_hd_name_clearance(ents)
	var px := picture.fine if glide != null else 1.0
	for i in 12:
		var e = ents[i]
		if e.line_slot < 0 or e.frame < 0:
			continue
		var mode := sim.cursor_mode(DrawnScene.team_of(e.slot))
		var active: bool = i == picture.user1 or i == picture.user2 or i == picture.carrier or i == picture.follow
		var kind := Sim.cursor_label_for(mode, active, show_names)
		if kind == Sim.CURSOR_LABEL_NONE:
			continue
		var hl := kind == Sim.CURSOR_LABEL_NAME or kind == Sim.CURSOR_LABEL_NUMPOS
		if hd_enabled and hd != null:
			var label := _surname_of(e) if kind == Sim.CURSOR_LABEL_NAME else ""
			if label.is_empty():
				label = str(e.number)
				if kind == Sim.CURSOR_LABEL_NUMPOS and letter_shapes.has(e.line_slot):
					label += "  " + ["G", "D", "D", "L", "C", "R", "X"][e.line_slot]
			var font := ThemeDB.fallback_font
			var size := 25 if hl else 22
			label = label.to_upper()
			var ink := _hd_label_color(i)
			var label_scale := HdPack.UNIT
			var width := font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
			if ink != HD_NAME_COLOR:
				# Bound long surnames relative to a ring, with no neighbour-dependent reflow.
				label_scale.x *= clampf(120.0 / maxf(width, 1.0), 0.65, 1.0)
			var spot := _hd_label(i)
			var tall := size * 0.8   # from the capitals to just below the line
			var edge := Color("f6fbff")
			edge.a = _hd_label_alpha(i, Rect2(spot + Vector2(-width / 2, size - tall) * label_scale, Vector2(width, tall) * label_scale))
			ink.a = edge.a
			overlay.draw_set_transform(spot, 0, label_scale)
			var pos := Vector2(-200, size)
			overlay.draw_string_outline(font, pos, label, HORIZONTAL_ALIGNMENT_CENTER, 400, size, 5, edge)
			overlay.draw_string(font, pos, label, HORIZONTAL_ALIGNMENT_CENTER, 400, size, ink)
			overlay.draw_set_transform(Vector2.ZERO)
			continue
		# the overlay draws at viewport resolution (see _ready): the world
		# anchor maps through the same camera transform the sprites use
		var ice := Vector2(e.xi, e.yi)
		if glide != null and glide.has_sample():
			var g := glide.entity(i)
			ice = Vector2(g.x, g.y)
		var sp := _world_to_screen(Vector2(ice.x + WORLD_X - (4 if hl else 0), WORLD_Y - ice.y + (15 if hl else 13)))
		# whole pixels of the view, or of the screen when the motion is smooth
		var x := floorf(sp.x) if glide == null else roundf(sp.x * px) / px
		var y := floorf(sp.y) if glide == null else roundf(sp.y * px) / px
		if kind == Sim.CURSOR_LABEL_NAME:
			var tex := _name_texture(_surname_of(e))
			if tex != null:
				overlay.draw_texture(tex, Vector2(x + 3 - tex.get_width() / 2, y))
				continue
		var number: int = e.number
		if number >= 10:
			_draw_digit(digit_shapes[(number / 10) % 10], x - 3, y)
			x += 4
			number %= 10
		_draw_digit(digit_shapes[number], x, y)
		if kind == Sim.CURSOR_LABEL_NUMPOS and letter_shapes.has(e.line_slot):
			_draw_digit(letter_shapes[e.line_slot], x + 8, y)

## the roster surname of an on-ice skater for the Name cursor mode ("" when
## unknown: the caller falls back to the number). Same data the panels use.
func _surname_of(e) -> String:
	# ReplayFrame stores a slot and shirt number, not a live roster index.
	if e is ReplayFrame.Sprite:
		var side := DrawnScene.team_of(e.slot)
		if side < 0 or side >= sim.teams.size():
			return ""
		var recorded := sim.teams[side]
		var index := DrawnScene.roster_of(e, recorded)
		return recorded.last_names[index] if index >= 0 and index < recorded.last_names.size() else ""
	if e.team < 0 or e.team > 1 or sim.teams.size() <= e.team:
		return ""
	var team = sim.teams[e.team]
	if e.roster_idx < 0 or e.roster_idx >= team.last_names.size():
		return ""
	return str(team.last_names[e.roster_idx])

## cached surname texture in the panel name fonts, for the overlay.
## SCOR2B alone is only one stipple half of the dithered score font, so a
## single pass renders dotted outlines; like PanelView.score_texture this
## draws both halves (SCOR3B first, then SCOR2B) in the same dark on-ice
## color for solid glyphs. Without the mate font it falls back to SCOR2B.
func _name_texture(surname: String) -> Texture2D:
	if surname == "" or InfoPanel.name_font == null:
		return null
	if name_textures.has(surname):
		return name_textures[surname]
	var col := Color(0.06, 0.06, 0.12, 1)
	var b: Vfn = InfoPanel.name_font
	var w := maxi(b.text_width(surname), 1)
	var h := b.height
	if name_font_a != null:
		w = maxi(name_font_a.text_width(surname), w)
		h = maxi(name_font_a.height, h)
	var img := Image.create_empty(w, h, false, Image.FORMAT_RGBA8)
	if name_font_a != null:
		name_font_a.draw(img, surname, 0, 0, col)
	b.draw(img, surname, 0, 0, col)
	var tex := ImageTexture.create_from_image(img)
	name_textures[surname] = tex
	return tex

func _draw_digit(tex: Texture2D, x: float, y: float) -> void:
	if tex != null:
		overlay.draw_texture(tex, Vector2(x - 4, y - 4))   # NUMSHP hotspots are (4, 4)

## sprite frame as texture, drawn through the remap table of the team (blit_sprite)
func _texture(frame: int, team: int, mirrored: bool) -> ImageTexture:
	var key := "%d|%d|%d" % [frame, team, 1 if mirrored else 0]
	if tex_cache.has(key):
		return tex_cache[key]
	var shape: Shpi.Shape = frames[frame]
	var remap := palette.table(team, mirrored)
	var tex := shape.to_texture(palette.colors, remap)
	tex_cache[key] = tex
	return tex

func _placeholder_node(e: Entity) -> Polygon2D:
	var p := Polygon2D.new()
	match e.slot:
		Entity.Slot.PUCK:
			p.polygon = PackedVector2Array([Vector2(-2, -1), Vector2(2, -1), Vector2(2, 1), Vector2(-2, 1)])
			p.color = Color.BLACK
		Entity.Slot.REFEREE:
			p.polygon = PackedVector2Array([Vector2(-3, -12), Vector2(3, -12), Vector2(3, 0), Vector2(-3, 0)])
			p.color = Color.WHITE
		Entity.Slot.NET_TOP, Entity.Slot.NET_BOTTOM:
			p.polygon = PackedVector2Array([Vector2(-20, -6), Vector2(20, -6), Vector2(20, 6), Vector2(-20, 6)])
			p.color = Color(0.85, 0.2, 0.2, 0.6)
		Entity.Slot.SHADOW:
			p.visible = false
		_:
			p.polygon = PackedVector2Array([Vector2(-4, -14), Vector2(4, -14), Vector2(4, 0), Vector2(-4, 0)])
			p.color = Color(0.9, 0.2, 0.2) if e.team == 0 else Color(0.2, 0.4, 0.9)
	p.visible = false
	return p

# --------------------------------------------------------------------------------------------
# assets
# --------------------------------------------------------------------------------------------

func _bank(name: String) -> Shpi:
	var data := GameFiles.read_bank(name)
	return Shpi.parse(data) if not data.is_empty() else null

func _fonts() -> Dictionary:
	var out := {}
	for n in ["scor2b", "scor3b", "hilight", "wittle06", "s1"]:
		var data := GameFiles.read(n + ".vfn")
		if not data.is_empty():
			out[n] = Vfn.parse(data)
	return out

## db_load_team_roster (unk_deb74): each skater's records before the game, SEASON.DB at his KEY.DB
## record's +0x2c and CAREER.DB at +0x28: in the regular season (option byte 2 bit 1) the career's
## goals and points (CAREER +0x24, +0x26) and the season's (SEASON +2, +4), in the play-offs the
## play-offs' (SEASON +0x14, +0x16) and no career. The goal panel of a league game adds the goals to
## the game's, goal_milestone_check looks for the round numbers.
func _season_records(dbs: Array, ti: Array, season: PackedByteArray, career: PackedByteArray) -> void:
	var regular := (sim.settings2 & 2) != 0
	for t in 2:
		var team: Team = sim.teams[t]
		var db: Database = dbs[t]
		if db == null:
			continue
		for r in 25:
			team.career_goals[r] = 0
			team.career_points[r] = 0
			team.season_goals[r] = 0
			team.season_points[r] = 0
			var p: Database.Player = ti[t].player(r) if ti[t] != null else null
			if p == null or p.key < 0 or p.key + 0x30 > db.key_db.size():
				continue
			var s := db.key_db.decode_s32(p.key + 0x2c) + (2 if regular else 0x14)
			if s >= 2 and s + 4 <= season.size():
				team.season_goals[r] = season.decode_u16(s)
				team.season_points[r] = season.decode_u16(s) + season.decode_u16(s + 2)
			var c := db.key_db.decode_s32(p.key + 0x28) + 0x24
			if regular and c >= 0x24 and c + 4 <= career.size():
				team.career_goals[r] = career.decode_u16(c)
				team.career_points[r] = career.decode_u16(c) + career.decode_u16(c + 2)

func _load_assets() -> void:
	if not GameFiles.available():
		return
	_load_rosters()
	if online != null and online.is_authority():
		return          # the server's match draws nothing: no palette, sprites, sounds (memory)
	appearance_home = int(config.get("appearance_home", home_team))
	appearance_away = int(config.get("appearance_away", away_team))
	_team_view(home_team, away_team, mini(home_team, Tables.rink_tile_names.size() - 1),
		set_home, set_away, appearance_home, appearance_away)
	if palette == null:
		return
	# the 1134 sprite frames in 23 banks (load_sprite_banks)
	for i in 23:
		var bank := _bank(GameFiles.sprite_bank_name(i))
		if bank == null:
			continue
		for s in bank.shapes:
			if s.is_image() and s.name.strip_edges().is_valid_int():
				frames[int(s.name)] = s
	assets_ok = frames.size() > 1000
	# HUD digits and position letters (load_player_graphics)
	var numshp := _bank("numshp")
	if numshp != null:
		for d in 10:
			var s := numshp.find("%04d" % d)
			digit_shapes.append(s.to_texture(palette.colors, palette.table(0, false)) if s != null else null)
		var letters := ["000G", "000D", "000D", "000L", "000C", "000R", "000X"]
		for k in letters.size():
			var s := numshp.find(letters[k])
			if s != null:
				letter_shapes[k] = s.to_texture(palette.colors, palette.table(0, false))
	# the announcer (speech_load_bank: XBRUCE2.VIV)
	announcer = Announcer.new()
	add_child(announcer)
	announcer.setup(sim, Viv.parse(GameFiles.read_raw("xbruce2.viv")))
	# the sound card (load_sound_config): the card chosen in the front end (NHL.CFG), NHL_SOUND
	# (sb, adlib, mt32, speaker, gus, none) for a match without it; its banks and drivers play the
	# songs, the effects, the crowd and (with digitised sound) the speech
	sound_card = _sound_card()
	sounds = Sounds.load_bank(GameFiles.read_raw("pcff001.pat"), GameFiles.read_raw("pcff001.tim"), GameFiles.read_raw("pcff001.dig"))
	# the recording of the pause screen (PAUSE.IFF, packed 8SVX)
	var pause_wav := Sounds.load_sample(GameFiles.read_raw("pause.iff"))
	if pause_wav != null:
		pause_player = AudioStreamPlayer.new()
		pause_player.stream = pause_wav
		add_child(pause_player)
	music = MusicPlayer.new()
	add_child(music)
	music.setup_card(sound_card, func(n: String) -> PackedByteArray: return GameFiles.read_raw(n))
	music.ambient_resume()
	announcer.music = music
	announcer.enabled = music.digital()
	# the songs of the home team (load_music_banks)
	cues = MusicCues.new(func(n: String) -> bool: return GameFiles.has(n + ".kms"))
	cues.setup(home_team, sound_card)

## rosters, lines and ratings (db_open_files / db_load_team_roster), and the state of a saved game
func _load_rosters() -> void:
	# a league game plays with the league's databases (its trades and free agents)
	db = config.get("db", null)
	if db == null:
		db = Database.open(GameFiles.read_raw("teams.db"), GameFiles.read_raw("key.db"), GameFiles.read_raw("att.db"))
	if db != null:
		var dbh: Database = config.get("db_home", db)
		var dba: Database = config.get("db_away", db)
		if dbh == null:
			dbh = db
		if dba == null:
			dba = db
		set_home = int(config.get("set_home", RosterSets.set_of_bytes(dbh.teams_db)))
		set_away = int(config.get("set_away", RosterSets.set_of_bytes(dba.teams_db)))
		evo_home = bool(config.get("evo_home", RosterSets.is_generated_index(set_home)))
		evo_away = bool(config.get("evo_away", RosterSets.is_generated_index(set_away)))
		evo_set = evo_home or evo_away
		home_team = clampi(home_team, 0, dbh.team_count() - 1)
		away_team = clampi(away_team, 0, dba.team_count() - 1)
		var ti := [dbh.load_team(home_team), dba.load_team(away_team)]
		# the lines and scratches of the line editor before the game (the front end)
		var lines: Dictionary = config.get("lines", {})
		for side in 2:
			if lines.has(side) and ti[side] != null:
				# a copy: the match changes its table (injuries, the pause menu)
				ti[side].line_table = (lines[side] as PackedByteArray).duplicate()
		sim.set_teams(ti[0], ti[1], config.get("scratches", {}), anthem, config.get("injured", {}))
		_season_records([dbh, dba], ti, config.get("season_db", PackedByteArray()), config.get("career_db", PackedByteArray()))
		# a saved game continues where it was left (savegame_io)
		var saved: Dictionary = config.get("restore", {})
		if not saved.is_empty():
			SaveGame.restore_match(sim, saved)
			sim.sort_draw_order()
			sim.replay.reset()
			anthem = false

## the palette with the jersey colours of the teams (load_team_palettes) and the rink surface with
## the centre ice logo (load_rink); the sprites are drawn again in the new colours.
## `home_jersey`/`away_jersey` override the live match choices (-1 keeps them);
## highlights and other non-match views pass the historical home/away default.
func _team_view(home: int, away: int, logo: int, set_h := set_home, set_a := set_away,
		src_h := -1, src_a := -1, home_jersey := -1, away_jersey := -1) -> void:
	var generated := RosterSets.is_generated_index(set_h) or RosterSets.is_generated_index(set_a)
	var files := RosterSets.palette_files(GameFiles.read_raw("homepals.bin"),
		GameFiles.read_raw("awaypals.bin"), generated)
	var ph := RosterSets.palette_index(src_h if src_h >= 0 else home, set_h)
	var pa := RosterSets.palette_index(src_a if src_a >= 0 else away, set_a)
	var hj := int(sim.opt_jersey[0]) if home_jersey < 0 else home_jersey
	var aj := int(sim.opt_jersey[1]) if away_jersey < 0 else away_jersey
	palette = GamePalette.build(GameFiles.read_raw("rinkpal.qfs"), files[0], files[1], ph, pa, hj, aj)
	if palette == null:
		return
	tex_cache.clear()
	var rink_bank := _bank("rink")
	if rink_bank != null:
		var shape := rink_bank.find("rink")
		if shape != null and shape.is_image():
			var generated_home := RosterSets.is_generated_index(set_h)
			var tile := RosterSets.logo_index(src_h if src_h >= 0 else home, set_h) if generated_home else clampi(logo, 0, Tables.rink_tile_names.size() - 1)
			if tile >= 0:
				tile = tile if generated_home else clampi(tile, 0, Tables.rink_tile_names.size() - 1)
				var base := Tables.rink_tile_names[tile].strip_edges()
				var img := RinkTiles.compose(shape, GameFiles.read_raw(base + ".til"), GameFiles.read_raw(base + ".map"), tile, palette.colors)
				rink.texture = ImageTexture.create_from_image(img)
			else:
				var img := RinkTiles.compose(shape, PackedByteArray(), PackedByteArray(), -1, palette.colors)
				rink.texture = ImageTexture.create_from_image(img)
	classic_rink = rink.texture
	if hud != null:
		hud.palette = palette
		hud.load_crests(crest_bank)
	if panel_view != null:
		panel_view.palette = palette
		panel_view.clip_frames.clear()
	# Initial palette setup precedes sprite and HUD construction. Later swaps
	# (jerseys, intermission highlights) can change the art immediately.
	select_art = _select_art.bind([Wardrobe.pick(src_h if src_h >= 0 else home, set_h, hj),
		Wardrobe.pick(src_a if src_a >= 0 else away, set_a, aj)])
	if hud != null:
		select_art.call()

## `kits`: the kit name, jersey and logo of each side (view/hd/wardrobe.gd)
func _select_art(kits: Array) -> void:
	if not hd_enabled and hd_stage == null:
		return
	if hd_enabled and badges.is_empty():
		for i in 12:
			var badge := preload("res://view/hd/badge.gd").new()
			badge.visible = false
			sprites[i].add_child(badge)
			badges.append(badge)
	hd_stage = Stage.select(self, hd_stage, kits, hd_enabled)

func _exit_tree() -> void:
	TruePixels.limit(false)
	if _is_own_match() and app != null:
		app.warn_before_leaving(false)
	if online != null:
		Engine.physics_ticks_per_second = 60
	if hd_stage != null:
		hd_stage.release()
		hd_stage = null

## Rebuild the live match palette after the in-game Team Settings changed a
## jersey choice.  Every cached sprite texture is dropped through _team_view,
## so the next frame draws both teams in their newly selected records.
func apply_jerseys() -> void:
	if not GameFiles.available():
		return
	_team_view(home_team, away_team, mini(home_team, Tables.rink_tile_names.size() - 1),
		set_home, set_away, appearance_home, appearance_away)

# --------------------------------------------------------------------------------------------
# the highlight of another game at an intermission (league_highlight_game)
# --------------------------------------------------------------------------------------------

## league_highlight_game (0x69336) on the ice of the match: the teams of the other game (their
## colours, the rink of the home team, the all star teams on rink 0xc) play a scene the computer
## controls from `goals` in `period` until a stoppage ends it (period_over), a button or the pause
## key (-1); then the match comes back. Returns [result, [home goals, away goals]].
func play_highlight(home: int, away: int, goals: Array, period: int) -> Array:
	var infos := [db.load_team(home), db.load_team(away)] if db != null else [null, null]
	var saved := Highlight.begin(sim, infos, goals, period)
	# The scores name teams of this match's own database, whatever the sets on the ice.
	var teams_set := RosterSets.set_of_bytes(db.teams_db) if db != null else RosterSets.ORIGINAL
	_team_view(home, away, 0xc if home >= 0x1a else home, teams_set, teams_set,
		home, away, GamePalette.JERSEY_HOME, GamePalette.JERSEY_AWAY)
	hl_result = 0
	sim.sfx_queue.clear()
	cover(false)
	mode = Mode.HIGHLIGHT
	_update_view()
	await highlight_over
	if shot_path != "" and not shot_taken:
		shot_taken = true
		_screenshot()
	_stop_sounds()
	var out := Highlight.end(sim, saved)
	_team_view(home_team, away_team, mini(home_team, Tables.rink_tile_names.size() - 1),
		set_home, set_away, appearance_home, appearance_away)
	sim.sfx_queue.clear()
	_keep_step()              # (where everybody of the match stands again: nothing glides from the highlight)
	mode = Mode.PAUSED
	cover(true)
	return [hl_result, out]

## a frame of the highlight's loop: the steps (run_sim_steps: no users), the picture, the clock
## (draw_clock); the first frame fades in with the announcer's introduction and a crowd noise of
## 100 to 299; a stoppage, the buttons A / B of either player or the pause key end it
func _highlight_step() -> void:
	if sim.period_over != 0:
		return
	var c := controls.step()
	sim.run_sim_step(8, 8)
	sim.replay.record(sim)
	sim.message_frame()
	Scoreboard.frame(sim)
	_play_queued_sfx()
	_play_music()
	_keep_step()
	steps_done += 1
	if shot_path != "" and steps_done >= shot_steps + 120 and not shot_taken:
		shot_taken = true
		_screenshot()
	if sim.fade_in == 2:
		Speech.say(sim, Speech.highlight_intro(Speech.abbrev(sim, 0), Speech.abbrev(sim, 1)))
		sim.fade_in = 0
		sim.crowd_noise = sim.random(0xc8) + 0x64
	if Input.is_action_just_pressed("pause"):
		hl_result = -1
	elif ((c[0] | c[1]) & 0x30) == 0 and sim.period_over == 0:
		return
	mode = Mode.PAUSED
	highlight_over.emit()

## the card of the match: the front end's choice, else NHL_SOUND, else the Sound Blaster
func _sound_card() -> int:
	if front != null:
		return Session.sound_device
	match OS.get_environment("NHL_SOUND").to_lower():
		"adlib":
			return 4
		"mt32":
			return 8
		"speaker":
			return 1
		"gus":
			return 0x20
		"none":
			return 0x10
	return 2

func _placeholder_rink() -> Texture2D:
	var img := Image.create_empty(RINK_W, RINK_H, false, Image.FORMAT_RGBA8)
	img.fill(Color(0.15, 0.2, 0.3))
	# ice 320x528 with rounded corners, blue lines at y = ±78, goal lines at ±232, centre line
	for yy in RINK_H:
		for xx in RINK_W:
			var wx := xx - WORLD_X
			var wy := WORLD_Y - yy
			var inside := absi(wx) <= 160 and absi(wy) <= 264
			if inside and absi(wx) > 96 and absi(wy) > 200:
				var dx := absi(wx) - 96
				var dy := absi(wy) - 200
				inside = dx * dx + dy * dy <= 64 * 64
			if inside:
				var c := Color(0.92, 0.95, 1.0)
				if absi(absi(wy) - 78) <= 2:
					c = Color(0.2, 0.3, 0.9)
				elif absi(wy) <= 1:
					c = Color(0.9, 0.2, 0.2)
				elif absi(absi(wy) - 232) <= 1 and absi(wx) < 150:
					c = Color(0.9, 0.2, 0.2)
				img.set_pixel(xx, yy, c)
	return ImageTexture.create_from_image(img)
