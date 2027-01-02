class_name FrontEnd
extends Node
## The front end of HOCKEY.EXE on the 640x480 screen: main (0x10094) after the intro, the EA SPORTS
## desk (frontend_main_menu 0x31ab5) with its menu bar, and the screens its entries run. Every menu
## callback is a method named like the routine of the original (Menus records name their callback),
## so run_menu dispatches by name. The screens are coroutines translated from the decompiled
## routines: they draw into the Screen8 frame buffer with the original coordinates and colour
## indices and wait for the events of the Ui like the original polls its event queue.
##
## The match runs in the App (view/App.gd): play_game asks it for a match and waits until the game
## is over or left.

signal play_match(setup: Dictionary)

const MenuInput := preload("res://ui/MenuInput.gd")
const SafeFile := preload("res://loaders/SafeFile.gd")

const LIGHT := 0xfa
const FACE := 0xf9
const DARK := 0xf8
var _ingame: InGameScreens = null
var ingame: InGameScreens:                 # see frontend/InGameScreens.gd
	get:
		if _ingame == null:
			_ingame = InGameScreens.new(self)
		return _ingame
var app: Node                        # view/App.gd (play_match_async, quit)
var _sheet: MenuSheet = null
## the pages over the 640x480 screen in the menus' own look, built on first use
var sheet: MenuSheet:
	get:
		if _sheet == null:
			_sheet = MenuSheet.new(self)
		return _sheet
var scr: Screen8
var ui: Ui
var layer: CanvasLayer
var fonts: Dictionary = {}           # s1 (font_main), scor2b, scor3b, kaufm020 (font_kaufm), indus030 ...
var font_main: Vfn
var font_kaufm: Vfn
var loop_player: AudioStreamPlayer   # channel 3 of the original: the recordings of the menu screens (dword_c721d)
var loop_name := ""
var loop_volume := 0x4c
var desk_toggle := false             # fe_desk_toggle: TONIGHTS.IFF and MAINDESK.IFF take turns on the desk
var loading_shown := false           # loading_shown
var db: Database
var games: GameScreens
var stats: StatsScreens
var settings: SettingsScreens
var game: Node = null               # view/Main.gd while a game is on (the pause screen's callbacks use it)
var _oott := {}                    # deferred period-end presentations (period_done) for Out of Town
var last_sim: Sim = null            # the simulation of the last game played to its end (the league records it)
var leagues: LeagueScreens
var intro: IntroScreens
var music: MusicPlayer = null        # the FM songs of the front end (the title song of the intro and the credits)
var announcer: Announcer = null      # the announcer's sentences of the screens (XBRUCE2.VIV)
var nhl_intro_pending := true        # dword_c588a: the title's "NHL.INT" not said yet

func _ready() -> void:
	layer = CanvasLayer.new()
	layer.layer = 20
	add_child(layer)
	scr = Screen8.new()
	layer.add_child(scr)
	ui = Ui.new()
	add_child(ui)
	ui.setup(scr, bank("pointer3"))
	if ui.pointer.texture == null:
		_fallback_pointer()
	for n in ["s1", "scor2b", "scor3b", "kaufm020", "indus030", "hilight", "wittle06", "teeny05", "helve025", "minifo05", "insig015", "ftimes24", "camouf39", "easn", "linedit"]:
		var data := GameFiles.read(n + ".vfn")
		if not data.is_empty():
			fonts[n] = Vfn.parse(data)
	font_main = fonts.get("s1", null)
	font_kaufm = fonts.get("kaufm020", font_main)
	scr.setfont(font_main)
	loop_player = AudioStreamPlayer.new()
	add_child(loop_player)
	read_players()
	games = GameScreens.new(self)
	stats = StatsScreens.new(self)
	settings = SettingsScreens.new(self)
	leagues = LeagueScreens.new(self)
	intro = IntroScreens.new(self)

## the teams of NHL 94-95 as the player has them now
func read_players() -> void:
	db = Database.open(GameFiles.read_raw("teams.db"), GameFiles.read_raw("key.db"), GameFiles.read_raw("att.db"))

## the mouse pointer of POINTER3.QFS (on the CD only): without it an arrow of the same size
func _fallback_pointer() -> void:
	var rows := ["X", "XX", "X.X", "X..X", "X...X", "X....X", "X.....X", "X......X", "X.......X", "X........X",
		"X.....XXXXX", "X..X..X", "X.X X..X", "XX  X..X", "X    X..X", "     X..X", "      XX"]
	var img := Image.create_empty(12, 18, false, Image.FORMAT_RGBA8)
	for y in rows.size():
		var r: String = rows[y]
		for x in r.length():
			if r[x] == "X":
				img.set_pixel(x, y, Color.BLACK)
			elif r[x] == ".":
				img.set_pixel(x, y, Color.WHITE)
	ui.pointer.texture = ImageTexture.create_from_image(img)
	ui.pointer.material = null

func show_screen(on: bool) -> void:
	layer.visible = on
	ui.active = on
	if on:
		get_window().content_scale_size = Vector2i(640, 480)
		get_window().content_scale_mode = Window.CONTENT_SCALE_MODE_VIEWPORT   # (a match: App._screen_match)
		TruePixels.fit(get_window())

# ---------------------------------------------------------------------------------------------
# assets
# ---------------------------------------------------------------------------------------------

func bank(name: String) -> Shpi:
	var data := GameFiles.read_bank(name)
	return Shpi.parse(data) if not data.is_empty() else null

## loadsound + playsample(.., channel 3, volume): the recording of a menu screen, looped as stored.
## With the Sound Blaster it plays on voice 3 of the digital driver's mixer (the packed 22050 Hz
## recording stepped by 2 at 11025 Hz), else (no card model) on a player of its own
func play_loop(name: String, volume: int = 0x4c) -> void:
	if not Session.sound_enabled:
		return
	if loop_playing() and loop_name == name:
		return
	stop_loop()
	var stream := Sounds.load_sample(GameFiles.read_raw(name + ".iff"))
	loop_name = name
	if stream == null:
		return
	loop_volume = volume
	if Session.option_flags & 0x40 == 0:
		return
	var m := fm_music()
	if m != null and m.digital():
		var looped := stream.loop_mode == AudioStreamWAV.LOOP_FORWARD
		m.play_sample(3, stream.data, stream.mix_rate, volume, stream.loop_begin if looped else 0,
			stream.loop_end - stream.loop_begin if looped else 0)
		return
	loop_player.stream = stream
	loop_player.volume_db = linear_to_db(volume / 127.0)
	loop_player.play()

## the recording still plays (sound_channel_status of channel 3)
func loop_playing() -> bool:
	if music != null and music.digital():
		return not music.sample_done(3)
	return loop_player.playing

## sound_fade(channel 3, speed) and the wait for the channel (sound_channel_status) before the
## sample is released: the fade takes `ticks` of the 100 Hz timer
func fade_loop(ticks: int = 100) -> void:
	var tw := start_fade_loop(ticks)
	if OS.has_environment("NHL_DEBUG_PAUSE"):
		print("DBG fade_loop tw=", tw != null, " frame=", Engine.get_process_frames())
	if tw != null:
		await _fade_done(tw, ticks)
		if OS.has_environment("NHL_DEBUG_PAUSE"):
			print("DBG fade_loop done frame=", Engine.get_process_frames())

## sound_fade without waiting: the tween of the fade (null when nothing plays)
func start_fade_loop(ticks: int = 100) -> Tween:
	if not loop_playing():
		loop_name = ""
		return null
	var tw := create_tween()
	if music != null and music.digital():
		var m := music
		tw.tween_method(func(v: float) -> void: m.dac.mix_volume(3, int(v)), float(loop_volume), 0.0, ticks / 100.0)
		tw.tween_callback(func() -> void: m.stop_sample(3))
	else:
		tw.tween_property(loop_player, "volume_db", -60.0, ticks / 100.0)
		tw.tween_callback(loop_player.stop)
	loop_name = ""
	return tw

func stop_loop() -> void:
	loop_player.stop()
	if music != null and music.digital():
		music.stop_sample(3)
	loop_name = ""

## the sound card of the front end (load_sound_config with the card of NHL.CFG): the title song of
## the intro and the credits
func fm_music() -> MusicPlayer:
	if music == null:
		music = MusicPlayer.new()
		add_child(music)
		music.setup_card(Session.sound_device, func(n: String) -> PackedByteArray: return GameFiles.read_raw(n))
	return music

## music_load_kms + play_sample_by_ptr: a song (the title song ADTITLE / MTTITLE) when the music is on
func play_song(name: String) -> void:
	if Session.option_flags & 0x40 == 0:
		return
	var m := fm_music()
	if m != null:
		m.play_song(name)

## a page of the awards (NHL_AWARDS_PAGE: 0..10 the awards, 11 the summary) over the game's TEAMS.DB
## and KEY.DB with a season of random numbers and play-off wins (NHL_UI_SCRIPT
## call:awards_preview, for screenshots)
func awards_preview() -> int:
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var teams := GameFiles.read_raw("teams.db")
	var key := GameFiles.read_raw("key.db")
	var season := GameFiles.read_raw("season.db")
	for k in key.size() / 0x34:
		var at := key.decode_s32(k * 0x34 + 0x2c)
		var size := 0x36 if key[k * 0x34 + 2] == 0x47 else 0x2f
		if at < 0 or at + size > season.size():
			continue
		for o in range(0, size - 1, 2):
			season.encode_u16(at + o, rng.randi_range(0, 30 if o < 0x24 else 3))
		season.encode_u16(at + 0x10, rng.randi_range(0, 400) if size == 0x36 else rng.randi_range(0, 60))
		season[at + 0x2e] = rng.randi_range(0, 1) if size == 0x2f else season[at + 0x2e]
	for t in 26:
		for o in [0x29, 0x2a, 0x2b, 0x3b]:
			teams[t * 0x2e8 + o] = rng.randi_range(0, 40)
	scr.setfont(font_kaufm)
	var a := AwardsScreen.new(self)
	Awards.load(teams, key, season)
	var n := int(OS.get_environment("NHL_AWARDS_PAGE"))
	var pal := a.page(n) if n < 11 else a.summary(bank("awardsi"))
	await scr.fade_in(pal, 16)
	return 0

## the league's Hilights over a reel made here (NHL_UI_SCRIPT call:highlights_preview, for
## screenshots): Boston - Montreal played for 1500 steps, its replay saved twice to BOS.HI and once
## to MTL.HI in user://hl_preview
func highlights_preview() -> int:
	var d := Database.open(GameFiles.read_raw("teams.db"), GameFiles.read_raw("key.db"), GameFiles.read_raw("att.db"))
	var sim := Sim.new()
	sim.set_teams(d.load_team(0), d.load_team(9))
	for i in 1500:
		sim.step(8, 8, 0, 0)
	DirAccess.make_dir_recursive_absolute("user://hl_preview")
	var rec := HighlightReel.record(sim, 0, 9, 11, 4)
	for n: String in ["BOS", "BOS", "MTL"]:
		var path := "user://hl_preview".path_join(n + ".HI")
		var f := FileAccess.open(path, FileAccess.READ_WRITE) if FileAccess.file_exists(path) else FileAccess.open(path, FileAccess.WRITE)
		f.seek_end()
		f.store_buffer(rec)
		f.close()
	var l := League.new()
	l.dir = "user://hl_preview"
	Session.league = l
	Session.mode = 2
	await leagues.highlights_flow()
	for n in ["BOS.HI", "MTL.HI"]:
		DirAccess.remove_absolute("user://hl_preview".path_join(n))
	return 0

## Trade Players ... of a new league with Boston and Montreal played by people (NHL_UI_SCRIPT
## call:trade_preview, for screenshots); the league is deleted afterwards
func trade_preview() -> int:
	var src := {}
	for n: String in League.FILES:
		src[n] = GameFiles.read_raw(n.to_lower() + ".db")
	var l := League.create("TRADEPV", src, [0, 9], false)
	l.save()
	Session.league = l
	Session.mode = 2
	await leagues.league_trade_players()
	League.delete("TRADEPV")
	Session.league = null
	return 0

## the Custom League schedule and one played fixture's statistics pages, for
## scripted screenshots (NHL_UI_SCRIPT call:league_detail_preview). A disposable
## league with team 2's played fixture 2 (a full recorded snapshot) and an
## unrelated unplayed fixture, so the live screens can be driven and captured.
func league_detail_preview() -> int:
	var src := LeagueScreens.sources(false)
	var flags := (0x7bff & ~0xc00 & ~MatchSettings.PERIOD_EXT) | MatchSettings.period_flags(0) | 0x200
	League.delete("DETAILPV")
	var l := League.assemble_league("DETAILPV", src, [2], true, Session.save_block(),
		flags, false, MatchSettings.CAM_CLOSE, true, [0, 1, 2, 3], League.pinfo_create([2]),
		{"conf": 1, "div": 1, "cgames": 1, "dgames": 1})
	var fx := [[0, 1], [0, 2], [2, 3], [1, 3], [1, 2], [0, 3]]
	for i in fx.size():
		l.set_game(i, PackedByteArray([10, 1 + i, fx[i][0], fx[i][1], 0xff, 0xff]))
	l.set_game(2, PackedByteArray([10, 3, 2, 3, 1, 1]))
	var recs := [
		PackedByteArray([1, 0, 3, 5, 0xff, 0, 1, 12, 30, 0, 0]),
		PackedByteArray([1, 1, 7, 0xff, 0xff, 0, 2, 5, 0, 0, 0]),
		PackedByteArray([2, 1, 9, 4, 2, 1, 10, 0, 0, 0, 0]),
		PackedByteArray([4, 1, 8, 1, 5, 0, 0, 0, 0, 0, 0]),
		PackedByteArray([4, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0])]
	var data := PackedByteArray([0, 10, 3, 2, 3, 0, 0, 0, 0, 0, 0])
	for r: PackedByteArray in recs:
		data.append_array(r)
	data[5] = (recs.size() + 1) & 0xff
	l.store_custom_summary(2, data)
	var hs := League._blank_snapshot()
	hs["goals"] = 1
	hs["shots"] = 8
	hs["one_timers"] = 2
	hs["power_plays"] = 3
	hs["pp_goals"] = 1
	hs["pp_shots"] = 4
	hs["penalty_count"] = 3
	hs["penalty_minutes"] = 6
	hs["faceoffs_won"] = 12
	hs["offensive_faceoffs"] = 4
	hs["hits"] = 11
	hs["zone_time"] = 200
	hs["passes"] = 40
	hs["passes_completed"] = 30
	hs["ext"] = true
	hs["known"] = League.FSTAT_KEYS
	hs["skaters"] = [{"slot": 3, "g": 1, "a": 0, "pim": 0, "ppg": 1, "shg": 0, "sog": 3},
		{"slot": 5, "g": 0, "a": 1, "pim": 2, "ppg": 0, "shg": 0, "sog": 1},
		{"slot": 8, "g": 0, "a": 0, "pim": 0, "ppg": 0, "shg": 0, "sog": 2}]
	hs["goalies"] = [{"slot": 25, "min": 60, "sa": 6, "ga": 0}]
	var aws := League._blank_snapshot()
	aws["goals"] = 1
	aws["shots"] = 7
	aws["one_timers"] = 1
	aws["power_plays"] = 2
	aws["pp_goals"] = 0
	aws["pp_shots"] = 2
	aws["penalty_count"] = 5
	aws["penalty_minutes"] = 10
	aws["faceoffs_won"] = 7
	aws["offensive_faceoffs"] = 2
	aws["hits"] = 9
	aws["zone_time"] = 150
	aws["passes"] = 33
	aws["passes_completed"] = 21
	aws["ext"] = true
	aws["known"] = League.FSTAT_KEYS
	aws["skaters"] = [{"slot": 7, "g": 1, "a": 0, "pim": 0, "ppg": 0, "shg": 1, "sog": 4},
		{"slot": 9, "g": 0, "a": 0, "pim": 2, "ppg": 0, "shg": 0, "sog": 0},
		{"slot": 12, "g": 0, "a": 0, "pim": 0, "ppg": 0, "shg": 0, "sog": 1}]
	aws["goalies"] = [{"slot": 25, "min": 60, "sa": 8, "ga": 1}]
	l.store_fixture_stats(2, hs, aws)
	l.save()
	Session.league = l
	Session.mode = 2
	await leagues.hub.custom_schedule_page(l, 2)
	League.delete("DETAILPV")
	Session.league = null
	return 0

## a disposable Custom League with a few recorded results and accumulated skater
## and goalie statistics so the Standings and League Leaders tables have real
## rows to draw in the scripted screenshots
func _league_table_preview_league() -> League:
	var src := LeagueScreens.sources(false)
	var flags := (0x7bff & ~0xc00 & ~MatchSettings.PERIOD_EXT) | MatchSettings.period_flags(0) | 0x200
	League.delete("TABLEPV")
	var l := League.assemble_league("TABLEPV", src, [2], true, Session.save_block(),
		flags, false, MatchSettings.CAM_CLOSE, true, [0, 1, 2, 3], League.pinfo_create([2]),
		{"conf": 1, "div": 1, "cgames": 1, "dgames": 1})
	var fx := [[0, 1], [0, 2], [2, 3], [1, 3], [1, 2], [0, 3]]
	for i in fx.size():
		l.set_game(i, PackedByteArray([10, 1 + i, fx[i][0], fx[i][1], 0xff, 0xff]))
	l.set_game(0, PackedByteArray([10, 1, 0, 1, 4, 2]))
	l.set_game(1, PackedByteArray([10, 2, 0, 2, 3, 3]))
	l.set_games_played(2)
	var teams: PackedByteArray = l.files["TEAMS"]
	for tb in [[0, 2, 1, 0, 1, 7, 5, 2, 8, 1, 6], [1, 2, 0, 0, 2, 5, 7, 1, 7, 2, 8],
			[2, 1, 0, 0, 1, 3, 3, 0, 4, 0, 3], [3, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0]]:
		var b: int = int(tb[0]) * League.TEAM + 0x28
		teams[b] = int(tb[1])
		teams[b + 1] = int(tb[2])
		teams[b + 2] = int(tb[3])
		teams[b + 3] = int(tb[4])
		teams.encode_u16(b + 4, int(tb[5]))
		teams.encode_u16(b + 6, int(tb[6]))
		teams.encode_u16(b + 8, int(tb[7]))
		teams.encode_u16(b + 0xa, int(tb[8]))
		teams.encode_u16(b + 0xc, int(tb[9]))
		teams.encode_u16(b + 0xe, int(tb[10]))
	l.files["TEAMS"] = teams
	var season: PackedByteArray = l.files["SEASON"]
	# team, slot, gp, g, a, pim, sog, plus/minus
	for sl in [[0, 2, 2, 5, 3, 4, 14, 4], [0, 3, 2, 3, 6, 2, 11, 5], [0, 5, 2, 2, 1, 12, 8, -1],
			[1, 2, 2, 4, 2, 6, 12, 2], [1, 4, 2, 1, 5, 0, 7, 3], [2, 2, 1, 2, 0, 2, 6, 1]]:
		var at := l.key_i32(l.key_of(int(sl[0]), int(sl[1])), 0x2c)
		season.encode_u16(at, int(sl[2]))
		season.encode_u16(at + 2, int(sl[3]))
		season.encode_u16(at + 4, int(sl[4]))
		season.encode_u16(at + 0xc, int(sl[5]))
		season.encode_u16(at + 0xe, int(sl[6]))
		season.encode_s16(at + 0x10, int(sl[7]))
	# goalies: team, gp, w, l, t, min, ga, sa
	for gl in [[0, 4, 3, 1, 0, 240, 8, 110], [1, 4, 2, 2, 0, 240, 12, 100], [2, 1, 0, 1, 0, 60, 3, 24]]:
		var at := l.key_i32(l.key_of(int(gl[0]), 25), 0x2c)
		season.encode_u16(at, int(gl[1]))
		season.encode_u16(at + 2, int(gl[2]))
		season.encode_u16(at + 4, int(gl[3]))
		season.encode_u16(at + 6, int(gl[4]))
		season.encode_u16(at + 0xc, int(gl[5]))
		season.encode_u16(at + 0xe, int(gl[6]))
		season.encode_u16(at + 0x12, int(gl[7]))
	l.files["SEASON"] = season
	l.save()
	Session.league = l
	Session.mode = 2
	return l

## scripted screenshots (NHL_UI_SCRIPT call:league_standings_preview): the
## Standings page over the disposable league
func league_standings_preview() -> int:
	var l := _league_table_preview_league()
	await leagues.hub.custom_standings_page(l)
	League.delete("TABLEPV")
	Session.league = null
	return 0

## scripted screenshots (NHL_UI_SCRIPT call:league_leaders_preview): the League
## Leaders page (LEFT/RIGHT cycle the skater categories and the goalie table)
func league_leaders_preview() -> int:
	var l := _league_table_preview_league()
	await leagues.hub.custom_league_leaders_page(l)
	League.delete("TABLEPV")
	Session.league = null
	return 0

## scripted screenshots (NHL_UI_SCRIPT call:league_hub_preview): the hub of a disposable league just
## made, 12 teams in two conferences of two divisions, 6 of them in the playoffs (so with byes), with
## half a minute a period and only the first game of the human team left to play
func league_hub_preview() -> int:
	League.delete("HUBPV")
	var l := League.assemble_league("HUBPV", LeagueScreens.sources(false), [2], true, Session.save_block(),
		(0x73ff & ~0xc00) | MatchSettings.period_flags(0), false, MatchSettings.CAM_CLOSE, true, range(12), League.pinfo_create([2]),
		{"conf": 2, "div": 2, "cgames": 1, "dgames": 1, "xgames": 1}, {}, 6)
	var mine := range(l.custom_game_count()).filter(func(i): return l.game(i)[2] == 2 or l.game(i)[3] == 2)
	for i: int in mine.slice(1):
		l.custom_record_score(i, 4, 2)
	l.save()
	Session.league = l
	await leagues.hub.custom_hub(true)
	League.delete("HUBPV")
	Session.league = null
	return 0

## the song still plays (kms_finished)
func song_playing() -> bool:
	return music != null and music.song_playing()

## stop_crowd_loop + kms_unload
func stop_song() -> void:
	if music != null:
		music.stop_song()

## say_goodnight (0x59c3e): the announcer's GOODNITE.INT
func say_goodnight() -> void:
	say_clip("goodnite.int")

## a clip of the announcer (speech_say_clip) with sound and speech on (option_flags 0x100)
func say_clip(clip: String) -> void:
	say(PackedStringArray([clip]))

## a sentence of the announcer (speech_play_sentence) with sound and speech on: its clips one
## after the other, a new sentence interrupts the last (Speech.gd builds them)
func say(clips: PackedStringArray) -> void:
	if clips.is_empty() or not Session.sound_enabled or Session.option_flags & 0x100 == 0:
		return
	if announcer == null:
		announcer = Announcer.new()
		add_child(announcer)
		announcer.setup(null, Viv.parse(GameFiles.read_raw("xbruce2.viv")))
	announcer.say(clips)

## speech_stop: the sentence being said ends
func speech_stop() -> void:
	if announcer != null:
		announcer.stop()


## the screen fades to black with the recording (the usual way out of a screen)
func leave_screen(ticks: int = 100) -> void:
	var tw := start_fade_loop(ticks)
	if OS.has_environment("NHL_DEBUG_PAUSE"):
		print("DBG leave_screen fade frame=", Engine.get_process_frames(), " tw=", tw != null,
			" playing=", loop_player.playing if loop_player != null else false,
			" loop=", loop_name, " flags=", Session.option_flags, " snd=", Session.sound_enabled)
	if sheet.opened:
		await sheet.fade_out()
	else:
		await scr.fade_out(16)
	if OS.has_environment("NHL_DEBUG_PAUSE"):
		print("DBG leave_screen faded frame=", Engine.get_process_frames(),
			" twrun=", tw != null and tw.is_running() if tw != null else false)
	if tw != null and tw.is_running():
		await _fade_done(tw, ticks)

## wait out a sound fade without hanging the screen transition on it: the
## tween runs its course when healthy (about ticks of the 100 Hz timer); the
## frame bound only releases a fade that stopped completing (a stuck fade
## must never wedge a menu or a screen).
func _fade_done(tw: Tween, ticks: int) -> void:
	var bound := maxi(300, ticks * 3)
	var w := 0
	while tw.is_valid() and tw.is_running() and w < bound:
		await get_tree().process_frame
		w += 1
	if OS.has_environment("NHL_DEBUG_PAUSE") and w >= bound:
		print("DBG fade gave up after ", w, " frames")

# ---------------------------------------------------------------------------------------------
# main (0x10094) and the desk
# ---------------------------------------------------------------------------------------------

## main after initgraphics: the settings of GAME.SET (or the defaults of the executable), the
## loading screen, the desk; credits_screen on the way out. On the new-menu
## path the legacy loading screen is skipped: all genuine setup above (config,
## settings, srand) still runs, only its presentation is bypassed.
func run() -> void:
	show_screen(true)
	scr.black()
	load_nhl_cfg()
	MatchSettings.load_camera()
	MatchSettings.goalie_rebound_load_cfg()
	MatchSettings.load_choices()
	if IntroScreens.intro_wanted():
		await intro.intro_sequence()
	var set_file := FileAccess.get_file_as_bytes("user://GAME.SET")
	Session.apply_block(set_file if set_file.size() >= Session.SETTINGS_SIZE else Session.default_block())
	League.srand_clock()
	if set_file.size() < Session.SETTINGS_SIZE:
		# main without GAME.SET: player 1 gets the best controller and the home team
		Session.p1_device = 8
		Session.p2_device = 0x10
		Session.p1_side = 0
		Session.p2_side = 1
		Session.p1_team = Session.home_team
		Session.p2_team = -2
	if OS.get_environment("NHL_OLD_MENU") == "1":
		await loading_screen()
	await frontend_main_menu()
	await leave_screen(100)
	await quit_program()

## the end of main (and of exit_game_dialog): the loading screen, credits_screen, back to DOS.
## On the new-menu path the confirmed exit quits directly: the loading and
## credits screens are destinations there, not an exit sequence (Credits
## stays reachable from Main Menu -> Other).
func quit_program() -> void:
	if OS.get_environment("NHL_OLD_MENU") != "1":
		app.quit()
		return
	loading_shown = false
	await loading_screen()
	await intro.credits_screen()
	app.quit()

## loading_screen (0x47a9c..): LOAD.QFS "load" at (100, 75), its palette brought up from black
## while three rotated copies of colours 1..0x8f cycle every 4 ticks (loading_screen_timer)
func loading_screen(min_ticks: int = 60) -> void:
	if loading_shown:
		return
	await scr.fade_out(8)
	scr.clearclip()
	scr.clear(0)
	var b := bank("load")
	if b == null:
		return
	var pal := Screen8.shape_palette(b.find("!pal"))
	var pals: Array = [pal, pal.duplicate(), pal.duplicate()]
	for i in range(1, 0x90):
		var j := i + 0x2f if i < 0x60 else i - 0x5f
		var k := i + 0x60 if i < 0x30 else i - 0x2f
		for c in 3:
			pals[1][i * 3 + c] = pal[j * 3 + c]
			pals[2][i * 3 + c] = pal[k * 3 + c]
	scr.drawshape(b.find("load"), 100, 0x4b)
	scr.black()
	# the three palettes (unk_de26c) rise together by one step every 2 ticks; the timer shows
	# one of them after the other every 4 ticks
	var shown: Array = []
	for k in 3:
		var z := PackedByteArray()
		z.resize(768)
		shown.append(z)
	var t := 0.0
	var done := false
	while not done or t * 100.0 < min_ticks:
		done = true
		for k in 3:
			var cur: PackedByteArray = pals[k]
			var sh: PackedByteArray = shown[k]
			for i in 768:
				if sh[i] < cur[i]:
					sh[i] += 1
					done = false
			shown[k] = sh
		var phase := int(t * 25.0) % 3
		scr.setpalette(shown[phase])
		await get_tree().process_frame
		t += get_process_delta_time()
	loading_shown = true

## load the split menu masters once on entry to a menu screen: the first
## keyboard profile supplies keyboard transport keys; the pads have their fixed
## layout (ControllerProfiles.PAD_*).
func refresh_menu_input() -> void:
	var profiles := ControllerProfiles.load_all()
	ControllerProfiles.apply_menu(profiles)
	ui.configure_menu(profiles)

## frontend_main_menu (0x31ab5): EASNDESK.QFS, the menu bar of 0xce3af, TONIGHTS.IFF and
## MAINDESK.IFF in turns; a callback returning 2 draws the desk again, 1 leaves (Exit).
## The dynamic FrontMenu screen replaces the bar by default (same actions
## through dispatch and the existing workflows); NHL_OLD_MENU=1 keeps the legacy bar.
func frontend_main_menu() -> void:
	refresh_menu_input()
	set_hub_title(0)
	Menus.at(0xce7ef).text = _game_label()
	if OS.get_environment("NHL_OLD_MENU") != "1":
		await FrontMenu.new(self).run()
	else:
		await draw_desk()
		await ui.run_menu(Menus.list(0xce3af, 3), LIGHT, FACE, DARK, dispatch, draw_desk)
	ui.show_pointer(false)

## the desk drawn again after a screen (the recording changes)
func draw_desk() -> void:
	loading_shown = false
	if loop_playing():
		await fade_loop(70)
	desk_toggle = not desk_toggle
	play_loop("tonights" if desk_toggle else "maindesk")
	scr.clearclip()
	var b := bank("easndesk")
	scr.black()
	if b != null:
		scr.drawshape_home(b.find("desk"))
	scr.setfont(font_main)
	ui.draw_menu_items(Menus.list(0xce3af, 3), LIGHT, FACE, DARK)
	Menus.at(0xce7ef).text = _game_label()
	await scr.fade_in(Screen8.shape_palette(b.find("!pal")) if b != null else _grey_palette(), 16)

static func _grey_palette() -> PackedByteArray:
	var p := PackedByteArray()
	p.resize(768)
	for i in 256:
		for c in 3:
			p[i * 3 + c] = i >> 2
	return p

## "Game: LA  at MTL ..." (aGameLAAtMTL, apply_settings / locker_room_menu): the two abbreviations
func _game_label() -> String:
	var away := Tables.team_abbrev[Session.away_team] if Session.away_team < Tables.team_abbrev.size() else "?"
	var home := Tables.team_abbrev[Session.home_team] if Session.home_team < Tables.team_abbrev.size() else "?"
	return "Game: %s at %s ..." % [away.rpad(3), home.rpad(3)]

## set_hub_title (0x1d610): the "Return To" entries of the statistics screens name the screen
## that opened them
func set_hub_title(which: int) -> void:
	var titles := ["Sports Central", "Playoff Tree", "League Calendar", "Broadcast Booth", "Intermission Desk", "Rink Side"]
	var widths := [0x67, 0x59, 0x76, 0x73, 0x7e, 0x41]
	var t: String = titles[clampi(which, 0, 5)]
	var w: int = widths[clampi(which, 0, 5)]
	for a in [0xcf50f, 0xcf5cf, 0xcf60f, 0xcf66f]:
		var it := Menus.at(a)
		if it != null:
			it.text = t
	for a in [0xcf50f, 0xcf5cf]:
		var it := Menus.at(a)
		if it != null:
			it.x1 = w
	for a in [0xcf5ef, 0xcf60f, 0xcf62f, 0xcf64f, 0xcf66f]:
		var it := Menus.at(a)
		if it != null:
			it.x1 = maxi(w, 0x7d)

## run_menu's callback: the method of the same name (1 leaves the menu, 2 redraws the screen)
func dispatch(cb: String):
	for target in [self, games, stats, settings, leagues, intro]:
		if target != null and target.has_method(cb):
			var r = await target.call(cb)
			return r if r is int else 0
	await message_dialog(["This part of the front end", "(%s)" % cb, "is not available yet."], ["OK"])
	return 0

## menu_exit (0x3270b)
func menu_exit() -> int:
	return 1

# ---------------------------------------------------------------------------------------------
# dialogs (message_dialog 0x31013, dialog_pointer_loop 0x31250, button_draw 0x30b16)
# ---------------------------------------------------------------------------------------------

var dlg_face := 0xf9                 # set_dialog_colors: dword_c71cc face, c71d0 light, c71d4 dark,
var dlg_light := 0xfa                # c71d8 text, c71dc text shadow
var dlg_dark := 0xf8
var dlg_text := 0xfa
var dlg_shadow := 0xf7

func set_dialog_colors(face: int, light: int, dark: int, text: int, shadow: int) -> void:
	dlg_face = face
	dlg_light = light
	dlg_dark = dark
	dlg_text = text
	dlg_shadow = shadow

## draw_dialog_frame (0x2fe49): filled, light top and left edges, dark bottom and right
func draw_dialog_frame(x: int, y: int, w: int, h: int, face: int, light: int, dark: int) -> void:
	scr.fillrect(x, y, w, h, face)
	scr.drawline(x, y, x, y + h - 1, light)
	scr.drawline(x, y, x + w - 1, y, light)
	scr.drawline(x, y + h - 1, x + w - 1, y + h - 1, dark)
	scr.drawline(x + w - 1, y, x + w - 1, y + h - 1, dark)

## draw_bevel_box (0x29d00): the dialog colours, corners with dots when `dots`
func draw_bevel_box(x0: int, y0: int, x1: int, y1: int, dots: bool) -> void:
	scr.fillrect(x0, y0, x1 - x0 + 1, y1 - y0 + 1, dlg_face)
	scr.drawline(x0, y0, x1, y0, dlg_light)
	scr.drawline(x0, y0, x0, y1, dlg_light)
	scr.drawline(x1, y0, x1, y1, dlg_dark)
	scr.drawline(x0, y1, x1, y1, dlg_dark)
	if dots:
		for c in [[x0 + 2, y0 + 2], [x0 + 2, y1 - 3], [x1 - 3, y0 + 2], [x1 - 3, y1 - 3]]:
			scr.putpixel(c[0], c[1], dlg_light)
			scr.putpixel(c[0] + 1, c[1] + 1, dlg_light)
			scr.putpixel(c[0] + 1, c[1], dlg_dark)
			scr.putpixel(c[0], c[1] + 1, dlg_dark)

## draw_bevel_box_b (0x78be7) with its colours (dword_d0b16 .. d0b2a: face, light, dark, the two
## corners, the corner dots' two colours; 0x41, 0x40, 0x42, 0x41, 0x40, 0x42 unless changed): the
## face, light top and left edges, dark right and bottom ones, two corner pixels, with `dots` a 2 x 2
## checker of dots in each corner
const BEVEL_B := [0x41, 0x40, 0x42, 0x41, 0x40, 0x42]

func draw_bevel_box_b(x0: int, y0: int, x1: int, y1: int, dots: bool, c: Array = BEVEL_B) -> void:
	scr.fillrect(x0, y0, x1 - x0 + 1, y1 - y0 + 1, c[0])
	scr.drawline(x0, y0, x1 - 1, y0, c[1])
	scr.drawline(x0, y0, x0, y1 - 1, c[1])
	scr.drawline(x1, y0 + 1, x1, y1, c[2])
	scr.drawline(x0 + 1, y1, x1, y1, c[2])
	scr.putpixel(x0, y1, c[3])
	scr.putpixel(x1, y0, c[3])
	if dots:
		for p in [[x0 + 2, y0 + 2, 5], [x0 + 3, y0 + 3, 5], [x0 + 3, y0 + 2, 4], [x0 + 2, y0 + 3, 4],
				[x0 + 2, y1 - 2, 4], [x0 + 3, y1 - 3, 4], [x0 + 3, y1 - 2, 5], [x0 + 2, y1 - 3, 5],
				[x1 - 3, y0 + 2, 5], [x1 - 2, y0 + 3, 5], [x1 - 2, y0 + 2, 4], [x1 - 3, y0 + 3, 4],
				[x1 - 3, y1 - 2, 4], [x1 - 2, y1 - 3, 4], [x1 - 2, y1 - 2, 5], [x1 - 3, y1 - 3, 5]]:
			scr.putpixel(p[0], p[1], c[p[2]])

## a button record (0x1c bytes): x, y, w, h, pressed, flags (1: x from the left edge, 4: y from the
## top edge of the dialog), text
class UiButton:
	var x: int
	var y: int
	var w: int
	var h: int
	var pressed := false
	var flags := 5
	var text: String
	func _init(bx: int, by: int, bw: int, bh: int, t: String, f: int = 5) -> void:
		x = bx
		y = by
		w = bw
		h = bh
		text = t
		flags = f

## the button records of the executable: count records of 0x1c bytes at addr
static func buttons_at(addr: int, count: int) -> Array:
	var out: Array = []
	for i in count:
		var a := addr + i * 0x1c
		out.append(UiButton.new(Exe.i32(a), Exe.i32(a + 4), Exe.i32(a + 8), Exe.i32(a + 12), Exe.str_ptr(a + 0x18), Exe.i32(a + 0x14)))
	return out

## the texts of the executable's button records (labels for transparent
## choice rows, which lay out their own rects)
static func button_texts(addr: int, count: int) -> Array:
	var out := []
	for b in buttons_at(addr, count):
		out.append((b as UiButton).text)
	return out

## button_draw (0x30b16): a frame (light and dark swapped while pressed), the text centred
func button_draw(b: UiButton) -> void:
	var light := dlg_dark if b.pressed else dlg_light
	var dark := dlg_light if b.pressed else dlg_dark
	draw_dialog_frame(b.x, b.y, b.w, b.h, dlg_face, light, dark)
	if b.text != "":
		scr.set_text_colors(dlg_text, dlg_shadow)
		scr.print_text_at((b.w - scr.textwidth(b.text)) / 2 + b.x, b.y + (b.h - scr.font_height()) / 2, b.text)

func buttons_draw_all(list: Array) -> void:
	for b: UiButton in list:
		b.pressed = false
		button_draw(b)

## button_at (0x30a39): the button under (x, y) for a release (2) / press (1); -1 none
func button_at(list: Array, x: int, y: int, buttons: int) -> int:
	var hit := -1
	for i in list.size():
		var b: UiButton = list[i]
		var inside: bool = x >= b.x and x < b.x + b.w and y >= b.y and y < b.y + b.h
		if inside:
			if not b.pressed and buttons & 1:
				b.pressed = true
				button_draw(b)
			if buttons & 2:
				hit = i
				b.pressed = false
				button_draw(b)
		elif b.pressed:
			b.pressed = false
			button_draw(b)
	return hit

## scrollbar_draw (0x30c3d): the track, the thumb (pressed: its edges swapped)
func _scrollbar_draw(b: Dictionary) -> void:
	draw_dialog_frame(b["x"], b["y"], b["w"], b["h"], dlg_face, dlg_light, dlg_dark)
	var light := dlg_dark if b["pressed"] else dlg_light
	var dark := dlg_light if b["pressed"] else dlg_dark
	draw_dialog_frame(b["x"] + 2, b["y"] + b["ty"] + 2, b["w"] - 4, b["th"], dlg_face, light, dark)

## scrollbar_at (0x30d0e): a press or a release on the bar puts the thumb's middle at the pointer
## (kept inside the track) and the first row where it points; true when the pointer is on the bar
func _scrollbar_at(b: Dictionary, x: int, y: int, buttons: int) -> bool:
	if x >= b["x"] and x < b["x"] + b["w"] and y >= b["y"] and y < b["y"] + b["h"]:
		var prev: int = b["ty"]
		if buttons & 1 and not b["pressed"]:
			b["pressed"] = true
			prev = -1
		if buttons & 2:
			b["pressed"] = false
			prev = -1
		var ty: int = y - b["y"] - b["th"] / 2
		if ty < 0:
			ty = 0
		elif ty > b["h"] - b["th"] - 4:
			ty = b["h"] - b["th"] - 4
		b["ty"] = ty
		b["top"] = ty * b["total"] / (b["h"] - 4)
		if prev != ty:
			_scrollbar_draw(b)
		return true
	if b["pressed"]:
		b["pressed"] = false
		_scrollbar_draw(b)
	return false

## The questions, lists and texts are asked on the sheet, over its page, or over the menus' picture
## when none is open; the 640x480 screen then comes back as it was.
func _on_sheet(body: Callable) -> Variant:
	if sheet.opened:
		return await body.call()
	var colours := scr.dac.duplicate()
	sheet.open(PhotoBg.GEM_HUB)
	var r = await body.call()
	sheet.close()
	scr.setpalette(colours)
	return r

## typematic repeats of a held confirm key must not leak into the next screen: swallow buffered keys
## until the physical Enter/Esc is up. Instant when nothing is held, so mouse and scripted input
## never stall.
func _dialog_keys_up() -> void:
	while Ui.confirm_held():
		ui.reset_events()
		ui.keys.clear()
		await ui.frame()

## message_dialog (0x31013): the lines and the answers to choose from. Returns the answer's index,
## -1 for Esc
func message_dialog(lines: Array, labels: Array = ["OK"]) -> int:
	return await _on_sheet(func(): return await sheet.ask(lines, labels if not labels.is_empty() else ["OK"]))

## message_dialog with the executable's button records (buttons_at)
func message_dialog_buttons(lines: Array, list: Array) -> int:
	return await message_dialog(lines, list.map(func(b: UiButton): return b.text))

## the choice prompts and notices of the league screens
func choice_dialog(lines: Array, labels: Array) -> int:
	return await message_dialog(lines, labels)

func message_transparent(lines: Array, labels: Array = ["OK"]) -> int:
	return await message_dialog(lines, labels)

var _alone := PackedByteArray()      # the screen's colours while message_show has the sheet for itself

## message_dialog without buttons: left on the screen until restore_dialog_background, while the
## caller works (it waits a frame first, so that the message is seen)
func message_show(lines: Array) -> void:
	if not sheet.opened:
		_alone = scr.dac.duplicate()
		sheet.open(PhotoBg.GEM_HUB)
	sheet.note(lines)

func restore_dialog_background() -> void:
	sheet.note([])
	if not _alone.is_empty():
		sheet.close()
		scr.setpalette(_alone)
		_alone = PackedByteArray()

## listbox_dialog (0x303fb): a list to choose from under the title. With `multi` rows are marked and
## unmarked (`marks`, 0xff each) until Done. Returns the row, -1 for Esc.
func listbox_dialog(items: Array, title: String, multi: bool = false, marks: PackedByteArray = PackedByteArray()) -> int:
	return await _on_sheet(func(): return await sheet.choose(title, items, marks if multi else PackedByteArray()))

## the NO / YES buttons of the confirmation dialogs (unk_d2b38)
func yes_no_dialog(lines: Array) -> bool:
	return await message_dialog_buttons(lines, buttons_at(0xd2b38, 2)) > 0

# ---------------------------------------------------------------------------------------------
# a game: play_game and the screens the match comes back for
# ---------------------------------------------------------------------------------------------

## reload_mode_settings (0x8b92f) / load_game_set (0x32b1d): the settings block written into the
## GAME.SET of the mode when the settings change: an exhibition's GAME.SET, a play-off series' or a
## league's in its directory (the League open of that name: its game set; one being made takes the
## session's settings when its files are written). The league's setup trailer (line_auto, camera,
## the custom-set bit) survives the replacement: a raw session block would otherwise silently
## unmark a custom league (empty hub Schedule/Standings, legacy calendar routing). False when it could
## not be written (a league is `unsaved` then: LeagueScreens.saved tells the player).
func save_game_set() -> bool:
	if Session.mode != 0:
		var l = Session.league
		if l != null and (l.dir as String).get_file() == Session.league_dir:
			League.set_game_block(l, Session.save_block())
			League.store_trailer(l, MatchSettings.line_auto, MatchSettings.camera,
				MatchSettings.goalie_envelope, MatchSettings.shot_power, MatchSettings.speed, MatchSettings.pass_speed,
				MatchSettings.over_glass_shots, MatchSettings.goalie_rebounds)
			l.option_flags = Session.option_flags
			return l.save()
		return true
	if SafeFile.write("user://GAME.SET", Session.save_block()):
		return true
	push_warning("GAME.SET could not be written: the settings last until the game is closed")
	return false

## session-scoped match choices that live outside option_flags. Goalie
## Envelope is packed as its stored lateral/depth pixels, never the selector
## index: Main accepts only 0/16/32 lateral and 0/6/8 depth.
static func apply_match_defaults(setup: Dictionary) -> void:
	if not setup.has("line_auto"):
		setup["line_auto"] = MatchSettings.line_auto
	if not setup.has("goalie_envelope"):
		setup["goalie_envelope"] = MatchSettings.goalie_envelope_lateral()
	if not setup.has("goalie_envelope_depth"):
		setup["goalie_envelope_depth"] = MatchSettings.goalie_envelope_depth()
	if not setup.has("shot_power"):
		setup["shot_power"] = MatchSettings.shot_power
	if not setup.has("speed"):
		setup["speed"] = MatchSettings.speed
	if not setup.has("pass_speed"):
		setup["pass_speed"] = MatchSettings.pass_speed
	if not setup.has("over_glass_shots"):
		setup["over_glass_shots"] = MatchSettings.over_glass_shots
	if not setup.has("goalie_rebounds"):
		setup["goalie_rebounds"] = MatchSettings.goalie_rebounds

## play_game (0x11d09): the match with the teams, users and options of the session.
## opts carries per-match overrides the session block has no room for (the new menu's
## per-team goalie_home/goalie_away and bc_home/bc_away stance, skaters_home/skaters_away
## counts); absent keys keep the environment-derived sim values, so legacy callers
## are unaffected.
func play_game(db_override: Database = null, restore: Dictionary = {}, opts: Dictionary = {}) -> int:
	await FrontMenu.HowToPlay.offer(self)      # (a new player's first match)
	await leave_screen(100)
	# every launch path (league, saved game, exhibition) starts from the remembered
	# named profiles, never from whatever InputMap state the previous screen left
	FrontMenu.apply_session_profiles()
	last_sim = null
	var setup := {
		"db": db_override,
		"restore": restore,
		"home": Session.home_team, "away": Session.away_team,
		"user1": Session.user_side(0), "user2": Session.user_side(1),
		"option_flags": Session.option_flags,
		"period_length": Session.period_seconds(1),
		"anthem": true,
		"lines": Session.line_override.duplicate(),
		"scratches": Session.scratches.duplicate(),
		"injured": _league_injured(),
		"camera": MatchSettings.camera,
		"cup_series": _cup_series(),
		"series_mode": Session.mode == 1,
		"league_game": Session.mode != 0,
		"season_db": _game_db("SEASON"),
		"career_db": _game_db("CAREER"),
	}
	for k in ["goalie_home", "goalie_away", "bc_home", "bc_away", "skaters_home", "skaters_away",
			"cursor_home", "cursor_away", "lock_home", "lock_away", "lock_player_home", "lock_player_away",
			"jersey_home", "jersey_away",
			"line_auto", "goalie_envelope", "goalie_envelope_depth", "shot_power", "speed", "pass_speed",
			"over_glass_shots", "goalie_rebounds",
			"shot_hesitation_home", "shot_hesitation_away", "pass_hesitation_home", "pass_hesitation_away",
			"drop_pass_home", "drop_pass_away",
			"db_home", "db_away", "set_home", "set_away", "evo_home", "evo_away",
			"appearance_home", "appearance_away"]:
		if opts.has(k):
			setup[k] = opts[k]
	apply_match_defaults(setup)
	var r: int = await app.play_match_async(setup)
	game = null
	return r

## highlights_play (0x8011c): a record of a highlights reel replayed on the ice of its teams (their
## colours, the home team's rink, the league's rosters), the VCR on it until its exit
func play_saved_highlight(rec: PackedByteArray) -> void:
	await leave_screen(100)
	await app.play_match_async(saved_highlight_setup(rec, Session.league))
	game = null

static func saved_highlight_setup(rec: PackedByteArray, lg) -> Dictionary:
	var setup := {
		"db": null, "home": rec[2], "away": rec[0x1f], "user1": 0, "user2": 0,
		"option_flags": Session.option_flags, "anthem": false,
		"series_mode": Session.mode == 1, "league_game": Session.mode != 0,
		"saved_highlight": rec,
	}
	if lg != null:
		setup["db"] = RosterSets.league_database(lg)
		setup.merge(LeagueScreens.team_looks(lg, rec[2], rec[0x1f]))
	return setup

## the league (or series) whose game is about to start, null for an exhibition: a league stays open
## for its statistics after its pages are left, and must have no say in a game that is not its own
static func game_league() -> League:
	return Session.league if Session.mode != 0 else null

## the league's persistently injured roster indices for both sides of the
## match about to start ({0: home, 1: away}); {} for a non-league game
func _league_injured() -> Dictionary:
	var lg = game_league()
	if lg == null:
		return {}
	var l := lg as League
	var by_side := {}
	var sides := {0: int(Session.home_team), 1: int(Session.away_team)}
	for side in sides:
		by_side[side] = l.injured_list(int(sides[side]))
	return by_side

## SEASON.DB / CAREER.DB of the game's databases (the league's, else the game's own): the records
## before the game the goal panel and the milestones read (db_load_team_roster)
func _game_db(n: String) -> PackedByteArray:
	var lg = game_league()
	if lg != null:
		var d: PackedByteArray = (lg as League).file(n)
		if not d.is_empty():
			return d
	return GameFiles.read_raw(n.to_lower() + ".db")

## alloc_cup_banner (0x15b76): a game of the play-off final keeps the final's 7 games of the
## schedule (game_over_check: does this game win the Stanley Cup)
func _cup_series() -> PackedByteArray:
	var lg = game_league()
	if lg == null:
		return PackedByteArray()
	var final := (lg as League).final_series()
	var first := (lg as League).season_games() + final * 7
	if Session.game_number < first or Session.game_number >= first + 7:
		return PackedByteArray()
	return (lg as League)._playoffs().slice(final * 42, (final + 1) * 42)

## pause_menu (0x1935d): EADESK%d.QFS (0 paused, 1 intermission, 2 after the game) with the menu
## bar of 0xceb8f (after the game 0xcec4f). 1 back to the game, 2 the game is left (Sports Desk),
## 7 the instant replay (menu_go_to_replay)
func pause_menu(variant: int, m: Node) -> int:
	refresh_menu_input()
	game = m
	if variant == 0 and OS.get_environment("NHL_OLD_MENU") != "1":
		return await ingame.pause_menu_new(m)
	set_pause_menu_labels(Session.mode)
	set_hub_title(variant + 3)
	Menus.at(0xcef0f).cb = "menu_go_to_replay" if m != null and m.sim.replay.frame_count() > 0 else ""
	games.set_goalie_menu_labels()
	var desk := bank("eadesk%d" % variant)
	var pal := Screen8.shape_palette(desk.find("!pal")) if desk != null else _grey_palette()
	await scr.fade_out(16)
	scr.clearclip()
	if desk != null:
		scr.drawshape_home(desk.find("desk"))
	scr.setfont(font_main)
	var root := Menus.list(0xcec4f, 3) if variant == 2 else Menus.list(0xceb8f, 6)
	ui.draw_menu_items(root, LIGHT, FACE, DARK)
	play_loop("pause")
	await scr.fade_in(pal, 16)
	if variant == 2 and Session.original_game() >= League.SEASON_GAMES and m != null:
		# say_series_result: the winner of the game (the visitors on a tie), the series' game
		var sim: Sim = m.sim
		var h: int = sim.team_ids[0]
		var a: int = sim.team_ids[1]
		var winner := 0 if sim.teams[0].goals > sim.teams[1].goals else 1
		var said: Array = Session.league.round_said(Session.game_number, h, a)
		say(Speech.series_result(Speech.abbrev(sim, winner), (Session.original_game() - League.SEASON_GAMES) % 7 + 1,
			said[0], said[1], sim.period_num > 3, sim.series_announce))
		sim.series_announce = false
	var redraw := func() -> void:
		await scr.fade_out(16)
		if desk != null:
			scr.drawshape_home(desk.find("desk"))
		ui.draw_menu_items(root, LIGHT, FACE, DARK)
		await scr.fade_in(pal, 16)
	# an intermission of a game without users goes on by itself after 15 seconds (0x5dc ticks)
	var auto := variant == 1 and Session.p1_team < 0 and Session.p2_team < 0
	var t0 := Time.get_ticks_msec()
	var idle := func():
		if auto and Time.get_ticks_msec() - t0 > 15000:
			return 1
		return 0
	var code := await ui.run_menu(root, LIGHT, FACE, DARK, dispatch, redraw, [1, 5, 7], idle)
	ui.show_pointer(false)
	await leave_screen(100)
	if code == 5:
		return 2
	return code

## set_pause_menu_labels (0x805c4): "Exhibition Settings ...", "Playoff Settings ..." or "Show League
## Settings ..."; the Sports Desk entries name the screen they return to
func set_pause_menu_labels(m: int) -> void:
	var it := Menus.at(0xcee2f)
	var desk1 := Menus.at(0xcecef)
	var desk2 := Menus.at(0xced2f)
	match m:
		0:
			it.text = "Exhibition Settings ..."
			desk1.text = "Sports Central"
			desk2.text = "Sports Central"
		1:
			it.text = "Playoff Settings ..."
			desk1.text = "Playoff Tree"
			desk2.text = "Playoff Tree"
		2:
			it.text = "Show League Settings ..."
			desk1.text = "Return"
			desk2.text = "Return"

## the game summary of the game on the ice written to GSUMMARY.DB (gsummary_flush,
## gsummary_write_header)
func write_summary(m: Node) -> void:
	if m != null and not m.sim.no_stats:
		GameFiles.write_data("gsummary.db", m.sim.summary_bytes())

## the scores around the league are followed in exhibitions without the all star teams
func _league_scores_on(m: Node) -> bool:
	if Session.mode != 0 or m == null:
		return false
	for t in 2:
		var info: Database.TeamInfo = m.sim.teams[t].info
		if info != null and info.index >= 0x1a:
			return false
	return true

## end_match_from_period (0x190be): the box score of the period, a highlight of another game and the
## scores around the league (started after the 1st period), then the intermission desk.
## With the new in-game menu, the presentations after the box score are deferred behind a
## temporary Out of Town entry instead (unattended intermissions run them at once).
func intermission(m: Node, period_done: int) -> int:
	game = m
	write_summary(m)
	if OS.get_environment("NHL_OLD_MENU") != "1":
		var auto := Session.p1_team < 0 and Session.p2_team < 0
		if _league_scores_on(m) and auto:
			if not await _period_presentations(m, period_done):
				return await ingame.pause_menu_new(m, 1)
		elif _league_scores_on(m):
			_oott = {"period_done": period_done}
		return await ingame.pause_menu_new(m, 1)
	var period := period_done + 1
	var r := await games.boxscore_screen(1, period, period)
	if _league_scores_on(m):
		if period == 1:
			LeagueScores.init(m.sim.teams[0].info.index, m.sim.teams[1].info.index)
		if r & 4 == 0:
			LeagueScores.advance(period, m.sim.teams[0].info.index)
			if await simulate_pending(m) >= 0:
				await games.boxscore_screen(0x20, period, 0)
	return await pause_menu(1, m)

## the end-of-period presentations shared by the legacy intermission and the
## deferred Out of Town run: the period box score, the scores around the league
## advancing, one pending highlight scene and the scores screen.
func _period_presentations(m: Node, period_done: int) -> bool:
	var period := period_done + 1
	var r := await games.boxscore_screen(1, period, period)
	# X/Esc on the period box score: go straight to the between-period menu
	if r & 4 != 0:
		return false
	if _league_scores_on(m):
		if period == 1:
			LeagueScores.init(m.sim.teams[0].info.index, m.sim.teams[1].info.index)
		LeagueScores.advance(period, m.sim.teams[0].info.index)
		if await simulate_pending(m) >= 0:
			await games.boxscore_screen(0x20, period, 0)
	return true

## run the deferred period-end sequence once for the Out of Town entry and
## forget it (the menu redraws without the entry afterwards).
func _run_pending_oott(m: Node) -> void:
	if _oott.is_empty():
		return
	var period_done := int(_oott.get("period_done", 0))
	_oott = {}
	await _period_presentations(m, period_done)

## simulate_pending_games (0x18f8d): a game around the league not shown to its end is picked
## (Highlight.pick) and a scene of it played on the ice (league_highlight_game, Main.play_highlight);
## its score goes to the scores around the league. -1 when the pause key ended the scene (the
## intermission skips the scores), 0 otherwise (also when every game was shown already)
func simulate_pending(m: Node) -> int:
	if LeagueScores.games.is_empty():
		return 0
	var pick := Highlight.pick(m.sim)
	if pick.is_empty():
		return 0
	var game: Array = LeagueScores.games[pick[0]]
	var res: Array = await m.play_highlight(game[0], game[1], [pick[1], pick[2]], pick[3])
	Highlight.finish(pick[0], res[1])
	return res[0]

## end_match_from_loop (0x1920f): the box score of the game, a highlight of another game and the
## final scores around the league (the coach's clip of the CD is missing), then the post-game
## menu. Returns its code: 2 left for the sports desk, 0 quit through Exit.
func game_end(m: Node) -> int:
	game = m
	last_sim = m.sim
	write_summary(m)
	var period: int = m.sim.period + 1
	# Esc/X during the three stars (skip_postgame): go straight to the post-game
	# menu, skipping the scoring summary and the scores around the league
	var skip: bool = m.sim.skip_postgame
	m.sim.skip_postgame = false
	if not skip:
		var r := await games.boxscore_screen(1, 1, GameScreens.periods_of(m.sim))
		if _league_scores_on(m) and r & 4 == 0 and not LeagueScores.games.is_empty():
			LeagueScores.advance(period, m.sim.teams[0].info.index)
			await simulate_pending(m)
			await games.boxscore_screen(0x20, period, 0)
	var code := await ingame.pause_postgame(m)
	game = null
	return code

## the lines of a team before the game (from the scouting report), kept for this game
func edit_lines_for(team: int) -> void:
	var side := 0 if team == Session.home_team else 1
	var l: League = Session.league if Session.mode != 0 else null
	var from := RosterSets.league_database(l) if l != null else db
	var info := from.load_team(team)
	if info == null:
		return
	var hurt := {}
	for r in (l.injured_list(team) if l != null else []):
		hurt[r] = true
	var ed := InGameEdit.new(side)
	var lines := LineEditor.team_lines(side, info)
	ed.load_team(team, info, lines, hurt, lines)
	await ingame._run_edit_lines(ed, func(): Session.line_override[side] = ed.lt.duplicate())

## Scripted-UI driver: open the new in-game menu over the simgame holder for
## scripted runs (NHL_UI_SCRIPT call:debug_pause_new). Prints the menu result
## code so scripts can check it (1 back to the game, 2 left, 7 replay).
func debug_pause_new() -> int:
	print("DBG driver debug_pause_new entry game=", game != null)
	if game == null:
		return 0
	game.sim.user1_team = 1
	game.sim.assign_users()
	show_screen(true)
	var r := await ingame.pause_menu_new(game, 0)
	print("DBG driver debug_pause_new menu code=", r)
	return 0

## Scripted-UI driver: the menu after the game over the simgame holder (NHL_UI_SCRIPT call:debug_postgame)
func debug_postgame() -> int:
	if game != null:
		show_screen(true)
		print("DBG driver debug_postgame menu code=", await ingame.pause_postgame(game))
	return 0

## Scripted-UI driver: the intermission path over the simgame holder for
## scripted runs (NHL_UI_SCRIPT call:debug_oott_new): period 1 done with a
## user present, so the period-end sequence defers behind the temporary Out
## of Town entry instead of running at once.
func debug_oott_new() -> int:
	if game == null:
		return 0
	game.sim.user1_team = 1
	game.sim.assign_users()
	Session.p1_team = Session.home_team
	show_screen(true)
	var r := await intermission(game, 0)
	Session.p1_team = -1
	print("DBG driver debug_oott_new intermission code=", r)
	return 0

var entry_key := 0                   # the key that ended the last text_entry_dialog: 0xd Enter, 0x1b Esc

## text_entry_dialog (0x2fedf): the prompt and under it the text typed (at most `maxlen` letters); with
## `required` an empty text is asked again unless Esc ended it. Flags: 1 letters and digits only, 2 a
## '*' for each letter (passwords), 4 Esc ends it, 8 digits only, 0x10 letters and the space only.
## Returns the text; entry_key holds the key that ended it.
func text_entry_dialog(prompt: String, maxlen: int, flags: int = 0, required: bool = false, text := "") -> String:
	var buf := entry_buffer(maxlen, text)
	entry_key = await _on_sheet(func():
		await _dialog_keys_up()
		ui.reset_events()
		ui.keys.clear()
		while true:
			var key: int = await _entry_loop(buf, maxlen, prompt, flags)
			if not required or buf[0] != 0 or key == 0x1b:
				return key)
	await _dialog_keys_up()
	ui.reset_events()
	return cstring_of(buf)

## text_entry_dialog with a range (its first stack argument set): the number of the text, asked again
## until it is in lo..hi
func number_entry_dialog(prompt: String, maxlen: int, lo: int, hi: int) -> int:
	while true:
		var n := atoi(await text_entry_dialog(prompt, maxlen, 8))
		if n >= lo and n <= hi:
			return n
	return lo

static func entry_buffer(maxlen: int, text := "") -> PackedByteArray:
	var plain := ""
	for c in text:
		plain += char(plain_letter(c.unicode_at(0)))
	var buf := plain.to_ascii_buffer().slice(0, maxlen)
	buf.resize(maxlen + 2)
	return buf

## text_entry_loop (0x3170d): the keys of the buffer (getkey) into the text at the cursor: overwriting
## or inserting (Ins); left, right, Home, End, Del and the backspace; the cursor blinks every 4 ticks
## of the 20 Hz counter. Ends with Enter (or Esc, flag 4): the key. From a pad, which has no letters, up and down turn the letter at the cursor (or add
## one at the end) and the A button erases it.
func _entry_loop(buf: PackedByteArray, maxlen: int, prompt: String, flags: int) -> int:
	var pos := _cstrlen(buf)
	var insert := false
	var since := _ticks20()
	var erase_was := true          # (the A button may still be held from the screen before)
	while true:
		sheet.typing(prompt, cstring_of(buf), pos if (_ticks20() - since) / 4 % 2 == 0 else -1, flags & 2 != 0, flags & 4 != 0)
		sheet.mouse()
		var k := plain_letter(ui.getkey())
		var erase := Input.is_action_pressed("menu_a")
		if k == 0 and ui.last_pad and erase and not erase_was:
			k = 8 if buf[pos] == 0 else 0x5300   # (at the end the letter before, else this one)
		erase_was = erase
		if k == 0:
			await ui.frame()
			continue
		if k == 0xd or (k == 0x1b and flags & 4):
			sheet.typing_done()
			return k
		since = _ticks20()             # (the cursor stays in sight while keys come)
		if ui.last_pad and k in [MenuHub.UP, MenuHub.DOWN]:
			if pos < maxlen:
				buf[pos] = entry_turn(buf[pos], 1 if k == MenuHub.UP else -1, flags)
			continue
		match k:
			0x4d00:
				if buf[pos] != 0 and pos < maxlen:
					pos += 1
			0x4b00:
				pos = maxi(0, pos - 1)
			0x4700:
				pos = 0
			0x4f00:
				pos = _cstrlen(buf)
			0x5200:
				insert = not insert
			0x5300, 8:
				if k == 8:
					if pos == 0:
						continue
					pos -= 1
				if pos < maxlen:
					buf.remove_at(pos)
					buf.append(0)
			_:
				if not _entry_key_ok(k, flags, pos < maxlen):
					continue
				if insert:
					buf.insert(pos, k)
					buf[maxlen] = 0
					buf.resize(maxlen + 2)
				else:
					buf[pos] = k
				pos += 1
	return 0

## the 20 Hz counter of the timer interrupt (dword_d2fe0: every 5th tick of the 100 Hz timer)
static func _ticks20() -> int:
	return Time.get_ticks_msec() / 50

## the text of a buffer up to its 0
static func cstring_of(buf: PackedByteArray) -> String:
	return buf.slice(0, _cstrlen(buf)).get_string_from_ascii()

static func _cstrlen(buf: PackedByteArray) -> int:
	var n := 0
	while n < buf.size() and buf[n] != 0:
		n += 1
	return n

## The fonts and the files of 1994 have only the letters of English: a letter with a mark is written
## without it (a key that is no letter stays as it is)
const MARKED := {"a": "àáâãäåāăąæ", "c": "çćč", "d": "ďđð", "e": "èéêëēęě", "g": "ğ", "i": "ìíîïī", "l": "ĺľł",
	"n": "ñńň", "o": "òóôõöøōőœ", "r": "ŕř", "s": "śşšș", "t": "ţťț", "u": "ùúûüūůű", "y": "ýÿ", "z": "źżž"}

static func plain_letter(k: int) -> int:
	if k < 0xc0 or k > 0x24f:
		return k
	var small := char(k).to_lower()
	for c: String in MARKED:
		if small in MARKED[c]:
			return (c if small == char(k) else c.to_upper()).unicode_at(0)
	return k

## text_entry_loop's letters, while there is room left: digits (flag 8), letters and the space (0x10),
## else ' '..'z', only letters and digits with flag 1
static func _entry_key_ok(k: int, flags: int, room: bool) -> bool:
	if not room:
		return false
	if flags & 8:
		return k >= 0x30 and k <= 0x39
	if flags & 0x10:
		return k == 0x20 or (k >= 0x41 and k <= 0x5a) or (k >= 0x61 and k <= 0x7a)
	if k < 0x20 or k > 0x7a:
		return false
	if flags & 1:
		return (k >= 0x30 and k <= 0x39) or (k >= 0x41 and k <= 0x5a) or (k >= 0x61 and k <= 0x7a)
	return true

## the letter after (dir 1) or before (-1) `c` for a pad: A-Z, 0-9 and the space, those the flags
## allow; from an empty place the first or the last
static func entry_turn(c: int, dir: int, flags: int) -> int:
	var wheel := Array("ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789 ".to_ascii_buffer()).filter(
		func(k): return _entry_key_ok(k, flags, true))
	var at := wheel.find(c - 0x20 if c >= 0x61 and c <= 0x7a else c)
	if at < 0:
		return wheel[0 if dir > 0 else -1]
	return wheel[posmod(at + dir, wheel.size())]

## atoi: spaces, a sign, the digits
static func atoi(t: String) -> int:
	var i := 0
	while i < t.length() and t[i] == " ":
		i += 1
	var neg := false
	if i < t.length() and (t[i] == "-" or t[i] == "+"):
		neg = t[i] == "-"
		i += 1
	var n := 0
	while i < t.length() and t.unicode_at(i) >= 0x30 and t.unicode_at(i) <= 0x39:
		n = n * 10 + t.unicode_at(i) - 0x30
		i += 1
	return -n if neg else n

## load_nhl_cfg (0x8baaf): NHL.CFG (the copy of the port in user:// when the card was changed): the
## sound card as an index into the table at 0xd243a, the CD drive, the installed files
func load_nhl_cfg() -> void:
	var text := FileAccess.get_file_as_string("user://NHL.CFG")
	if text == "":
		text = GameFiles.read_raw("nhl.cfg").get_string_from_ascii()
	var lines := text.split("\n", false)
	if lines.size() > 0 and lines[0].strip_edges().is_valid_hex_number():
		var idx := lines[0].strip_edges().hex_to_int()
		var card := Exe.u8(0xd243a + idx) if idx >= 0 and idx < 6 else 2
		Session.sound_device = card if card != 0 else 2
	if lines.size() > 1:
		Session.cd_drive = lines[1].strip_edges()
	var inst := PackedStringArray()
	for i in range(2, lines.size()):
		inst.append(lines[i].strip_edges())
	Session.installed = inst
	Session.sound_enabled = Session.sound_device & 0x22 != 0

## NHL.CFG written again with the card chosen (sound_setup_screen)
func save_nhl_cfg() -> void:
	var idx := 3
	for i in 6:
		if Exe.u8(0xd243a + i) == Session.sound_device:
			idx = i
	var out := "%04x\n%s\n" % [idx, Session.cd_drive] + "\n".join(Session.installed) + "\n"
	SafeFile.write("user://NHL.CFG", out.to_utf8_buffer())

# ---------------------------------------------------------------------------------------------