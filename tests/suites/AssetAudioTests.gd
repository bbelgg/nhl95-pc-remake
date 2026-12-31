extends "res://tests/TestSuite.gd"
## AssetAudioTests: split out of the former single-file tests/run_tests.gd.
## The runner (tests/run_tests.gd) calls the entry points in the original order.

const HdScore := preload("res://view/hd/HdScore.gd")

func asset_tests() -> void:
	var GF := load("res://autoload/GameFiles.gd")   # static sprite_bank_name
	var gf: Node = _make_gf()
	if not gf.available():
		fail("game files not found (assets/original_gamefiles or NHL_GAME_DIR)")
		return
	print("game files: ", gf.game_dir)
	# sprite banks: 1134 run length coded frames; frame 0 is 16x32 with the hotspot (8, 25)
	var frames := {}
	for i in 23:
		var data: PackedByteArray = gf.read_bank(GF.sprite_bank_name(i))
		var bank := Shpi.parse(data)
		if bank == null:
			fail("sprite bank %s missing or unreadable" % GF.sprite_bank_name(i))
			continue
		for s in bank.shapes:
			if s.is_image() and s.name.is_valid_int():
				frames[int(s.name)] = s
	if frames.size() != 1134:
		fail("expected 1134 sprite frames, got %d" % frames.size())
	else:
		var f0: Shpi.Shape = frames[0]
		if f0.width != 16 or f0.height != 32 or f0.center_x != 8 or f0.center_y != 25 or f0.transparent != 0xff:
			fail("frame 0: %dx%d hotspot %d,%d" % [f0.width, f0.height, f0.center_x, f0.center_y])
		var opaque := 0
		for p in f0.pixels:
			if p != 0xff:
				opaque += 1
		if opaque < 100 or opaque > 400:
			fail("frame 0 has %d opaque pixels" % opaque)
		var net: Shpi.Shape = frames[404]
		if net.width != 50 or net.height != 36:
			fail("net frame 404 is %dx%d" % [net.width, net.height])
	# palette: RINKPAL plus the jersey blocks, remap tables of blit_sprite
	var pal := GamePalette.build(gf.read_raw("rinkpal.qfs"), gf.read_raw("homepals.bin"), gf.read_raw("awaypals.bin"), 0, 4)
	if pal == null or pal.colors.size() != 256:
		fail("palette not built")
	else:
		# the jersey indices 0x85..0xc4 of the frames go to the home block 0x80..0xbf / away block 0xc0..0xff
		if pal.colors[0] != Color.BLACK or pal.remap[0][0x90] < 0x80 or pal.remap[0][0x90] > 0xbf or pal.remap[1][0x90] < 0xc0:
			fail("palette/remap values: %s %d %d" % [pal.colors[0], pal.remap[0][0x90], pal.remap[1][0x90]])
		if pal.remap_mirrored[0][0xc0] != pal.remap[0][0xc4]:
			fail("mirrored remap swap")
	# rink surface with the Boston logo at the centre
	var rink_bank := Shpi.parse(gf.read_bank("rink"))
	var rink_shape := rink_bank.find("rink") if rink_bank != null else null
	if rink_shape == null or rink_shape.width != 384 or rink_shape.height != 592 or rink_shape.code != 0x7b:
		fail("rink shape missing")
	elif pal != null:
		var img := RinkTiles.compose(rink_shape, gf.read_raw("bos.til"), gf.read_raw("bos.map"), 0, pal.colors)
		if img == null or img.get_width() != 384:
			fail("rink composition")
		else:
			var centre := img.get_pixel(192, 320)
			var ice := img.get_pixel(192, 200)
			if centre == ice:
				fail("centre ice logo not drawn (centre %s ice %s)" % [centre, ice])
	# HUD shapes and fonts
	var scrbrd := Shpi.parse(gf.read_bank("scrbrd1"))
	if scrbrd == null or scrbrd.find("0000") == null or scrbrd.find("hlin") == null or scrbrd.find("1009") == null:
		fail("scoreboard shapes")
	var font := Vfn.parse(gf.read("hilight.vfn"))
	if font == null or font.text_width("A") != 10 or font.render("A", Color.WHITE).get_pixel(4, 0).a < 0.5:
		fail("HILIGHT font glyphs")
	# databases: Boston's roster, lines and ratings
	var db := Database.open(gf.read_raw("teams.db"), gf.read_raw("key.db"), gf.read_raw("att.db"))
	if db == null or db.team_count() != 28:
		fail("databases")
	else:
		var bos := db.load_team(0)
		var det := db.load_team(4)
		if bos.abbrev != "BOS" or bos.city != "Boston Bruins" or bos.name != "Boston" or det.abbrev != "DET":
			fail("team names: %s / %s / %s" % [bos.abbrev, bos.city, bos.name])
		var bourque: Database.Player = bos.skaters[10]
		if bourque == null or bourque.full_name() != "Ray Bourque" or bourque.number != 77 or bourque.position != "D" or bourque.ratings.size() != 0x14 or bourque.ratings[0] != 1:
			fail("Ray Bourque not found in the Boston roster")
		var casey: Database.Player = bos.goalies[0]
		if casey == null or casey.last != "Casey" or casey.number != 30 or not casey.goalie or casey.ratings.size() != 0x10:
			fail("Jon Casey not found")
		if bos.forwards[0] != [18, 7, 16] or bos.defense[0] != [4, 10] or bos.goalie_order[0] != 25:
			fail("Boston lines: %s %s %s" % [bos.forwards[0], bos.defense[0], bos.goalie_order])
		# a game between the two teams: the first lines are dressed with their ratings
		var sim := Sim.new()
		sim.set_teams(bos, det)
		var centre := sim.entities[sim.user1_slot]
		if centre.line_slot != 4 or centre.number != 12 or centre.roster_idx != 7 or centre.left_handed != 0 or (centre.flags4 & Entity.F4_MIRROR) == 0:
			fail("Adam Oates should centre the first line: number %d roster %d" % [centre.number, centre.roster_idx])
		var bourque_e: Entity = null
		var dressed := []
		for i in 6:
			dressed.append(sim.entities[i].roster_idx)
			if sim.entities[i].roster_idx == 10:
				bourque_e = sim.entities[i]
		if bourque_e == null or bourque_e.line_slot != 2 or bourque_e.number != 77 or bourque_e.speed_skill != 10 or bourque_e.weight != 10 or bourque_e.shot_skill != 13 or bourque_e.reaction != 7:
			# reaction: rating 13 + 2 home ice (TEAMS.DB +0x2de = 7), stored inverted ((15 ^ 15) + 15) >> 1
			fail("Bourque (RD) ratings: %s reaction %d" % [str(dressed), bourque_e.reaction if bourque_e != null else -1])
		dressed.sort()
		if dressed != [4, 7, 10, 16, 18, 25]:
			fail("Boston's first line is not dressed: %s" % str(dressed))
		if sim.teams[0].entity_of[25] != -1 or sim.teams[0].entity_of[26] != -2 or sim.teams[0].entity_of[22] != -7:
			fail("entity_of bookkeeping: %d %d %d" % [sim.teams[0].entity_of[25], sim.teams[0].entity_of[26], sim.teams[0].entity_of[22]])
		var det_goalie := -1
		for i in range(6, 12):
			if sim.entities[i].line_slot == 0:
				det_goalie = sim.entities[i].roster_idx
		if det_goalie != det.goalie_order[0]:
			fail("Detroit's starting goalie %d not dressed (%d)" % [det.goalie_order[0], det_goalie])
		run_until_play(sim, 1200)
		for i in 3000:
			sim.step(8, 8, 0, 0)
		print("BOS - DET after 3000 steps: %d-%d, clock %d:%02d" % [sim.teams[0].goals, sim.teams[1].goals, sim.clock_seconds / 60, sim.clock_seconds % 60])
		line_change_tests(bos, det)
		match_rules_tests(bos, det)
		ceremony_tests(bos, det)
		anthem_line_picker_tests(bos, det)
		lineup_intro_tests(bos, det)
		replay_tests(bos, det)
		crowd_tests(bos, det)
		save_tests(bos, det, db)
		highlight_tests(bos, det, db)
		highlight_reel_tests(bos, det)
		speech_tests(bos, det, gf)
	# sound effects: 30 digital samples found by their ids, the goal horn (0x9c) is the 7 second
	# sample; the post (0xac) is the 22050 Hz recording played at 11025 Hz two semitones down
	var snd := Sounds.load_bank(gf.read_raw("pcff001.pat"), gf.read_raw("pcff001.tim"), gf.read_raw("pcff001.dig"))
	if snd == null or snd.sample_count != 30 or snd.timbre_count != 30:
		fail("sound bank")
	else:
		var horn := snd.stream(0x9c)
		if horn == null or horn.data.size() != 77078 or horn.mix_rate != 11025:
			fail("goal horn sample")
		var crowd := snd.stream(0x7d)
		# the timbre's +0x18 is the loop start, +0x1c its length (mix_voice_sample)
		if crowd == null or crowd.loop_mode != AudioStreamWAV.LOOP_FORWARD or crowd.loop_begin != 3856 or crowd.loop_end != 3856 + 9971:
			fail("crowd loop")
		var post := snd.stream(0xac)
		if post == null or post.data.size() != 7040 or post.mix_rate != 9822:
			fail("post sample: %s" % str([post.data.size(), post.mix_rate] if post != null else null))
		if snd.has(0x90) or not snd.has(0x91) or not snd.has(0xa4) or snd.effects.size() != 33 or snd.has(0xab):
			fail("effect ids: %d" % snd.effects.size())
		if absf(snd.lengths.get(0x97, 0.0) - 0.36) > 0.001 or absf(snd.lengths.get(0x7b, 0.0) - 1.6) > 0.001:
			fail("effect note lengths")
		audio_tests(gf, snd)
		sound_card_tests(gf)
	league_tests(gf)
	for n in ["TESTLG", "TESTLG2"]:
		League.delete(n)
	for n in ["TESTPO", "TESTPO2"]:
		League.delete(n, ".PO")

## the sound cards (load_sound_config): the Sound Blaster's digital driver and its mixer (the
## effects on voices 0 / 1, the crowd's roar and murmur on 2 / 3), the AdLib's FM effects, the PC
## speaker driver and the MT-32's MIDI stream
func sound_card_tests(gf: Node) -> void:
	var reader := func(n: String) -> PackedByteArray: return gf.read_raw(n)
	var sb := MusicPlayer.new()
	if not sb.setup_card(2, reader) or sb.dac == null or sb.driver == null:
		fail("Sound Blaster setup")
		sb.free()
		return
	# the goal horn: drum note 0x40 on channel 9 plays record 0x9c (voices 0 / 1)
	sb.play_effect(0x9c)
	var m0: DacDriver.MixVoice = sb.dac.mix[0]
	if m0.active != 1 or sb.dac.voices[0].owner != 9 or m0.data.size() != 77078 or m0.step != 0x10000:
		fail("goal horn voice: %s" % str([m0.active, sb.dac.voices[0].owner, m0.data.size(), m0.step]))
	# update_ambient_audio: crowd 0x300 -> roar volume 25 on voice 2, murmur 74 on voice 3 bent to 56
	sb.ambient(0x300, 50, true)
	var m2: DacDriver.MixVoice = sb.dac.mix[2]
	var m3: DacDriver.MixVoice = sb.dac.mix[3]
	if m2.active != 1 or m2.volume != 25 or m3.active != 1 or m3.volume != 74 or sb.dac.channels[7].bend != 56 * 256 - 0x4000:
		fail("crowd voices: %s" % str([m2.active, m2.volume, m3.active, m3.volume, sb.dac.channels[7].bend]))
	if m2.loop_start != 3856 or m2.loop_end != 3856 + 9971:
		fail("roar loop %d..%d" % [m2.loop_start, m2.loop_end])
	var out := sb.render(int(MusicPlayer.RATE))
	var peak := 0.0
	var energy := 0.0
	for x in out:
		peak = maxf(peak, absf(x))
		energy += x * x
	if sqrt(energy / out.size()) < 0.01 or peak > 1.0:
		fail("Sound Blaster output: rms %.3f peak %.3f" % [sqrt(energy / out.size()), peak])
	# the level falls by 30 a tick: the roar stops (voice 2 stops at its note off), the murmur stays
	sb.ambient(0, 1000, true)
	if m2.active != 0 or m3.active != 1 or m3.volume != 10:
		fail("crowd down: %s" % str([m2.active, m3.active, m3.volume]))
	# a speech clip on voice 1 (playsample_raw_loop: the delta coded clip at 11025 Hz)
	var viv := Viv.parse(gf.read_raw("xbruce2.viv"))
	var clip := viv.samples("goalnum.cor")
	sb.play_sample(1, clip[0], clip[1], 0x7f)
	if (sb.dac.mix[1] as DacDriver.MixVoice).active != 1 or sb.sample_done(1):
		fail("speech voice")
	# a recording of the front end on voice 3: the 22050 Hz recording stepped by 2 at 11025 Hz
	var rec := Sounds.load_sample(gf.read_raw("tonights.iff"))
	sb.play_sample(3, rec.data, rec.mix_rate, 0x4c, rec.loop_begin, rec.loop_end - rec.loop_begin)
	var m3r: DacDriver.MixVoice = sb.dac.mix[3]
	if m3r.active != 1 or m3r.step != 0x20000 or m3r.volume != 0x4c or m3r.loop_len == 0:
		fail("recording voice: %s" % str([m3r.active, m3r.step, m3r.volume, m3r.loop_len]))
	sb.free()
	# the AdLib: the horn is an FM timbre of PCFF002.TIM (type 2) on the OPL2, no crowd
	var ad := MusicPlayer.new()
	if not ad.setup_card(4, reader) or ad.dac != null or ad.driver == null:
		fail("AdLib setup")
	else:
		ad.play_effect(0x9c)
		var horn := false
		for v: FmDriver.Voice in ad.driver.voices:
			if v.allocated and v.channel == 9 and v.program == 0x9c:
				horn = true
		if not horn:
			fail("AdLib horn")
		ad.ambient(0x300, 50, true)
		if ad.roar != 0 or ad.murmur != 0:
			fail("AdLib has no crowd")
	ad.free()
	# the PC speaker: one voice, the envelope ends the note; the gate opens with the note's divisor
	var pc := MusicPlayer.new()
	if not pc.setup_card(1, reader) or pc.speaker == null:
		fail("PC speaker setup")
	else:
		pc.play_effect(0x9c)
		var v1: PcSpeaker.Voice = pc.speaker.voices[1]
		if v1.active != 1 or v1.timbre.size() < 0x43:
			fail("speaker voice")
		pc._tick()
		if not pc.speaker.gate or pc.speaker.out_div <= 0:
			fail("speaker gate")
		var t := 0
		while v1.active != 0 and t < 1000:
			pc._tick()
			t += 1
		pc._tick()
		if v1.active != 0 or pc.speaker.gate:
			fail("speaker note did not end (%d ticks)" % t)
	pc.free()
	# the MT-32: MT32HOCK.KMS's system exclusive messages at the start, the horn a rhythm note
	var mt := MusicPlayer.new()
	if not mt.setup_card(8, reader) or mt.mt32 == null:
		fail("MT-32 setup")
	else:
		if mt.mt32.sysex_count < 10:
			fail("MT32HOCK set-up: %d messages" % mt.mt32.sysex_count)
		mt.play_effect(0x9c)
		var st := mt.mt32.stream
		if st.size() < 3 or Array(st.slice(st.size() - 3)) != [0x99, 0x40, 0x7f]:
			fail("MT-32 horn bytes: %s" % str(Array(st.slice(maxi(st.size() - 6, 0)))))
		print("sound cards: SB / AdLib / speaker / MT-32 checked (%d MT-32 set-up messages)" % mt.mt32.sysex_count)
	mt.free()

## the OPL2: the ROM tables, a note's attack and release, the waveforms; the native chip (when its
## library is loaded) against the GDScript one, sample for sample
func opl2_tests() -> void:
	var chip := Opl2.new(22050.0, false)
	if Opl2.logsin[0] != 0x859 or Opl2.logsin[255] != 0 or Opl2.exprom[0] != 0x7fa or Opl2.exprom[255] != 0x400:
		fail("OPL2 ROM tables: %x %x %x %x" % [Opl2.logsin[0], Opl2.logsin[255], Opl2.exprom[0], Opl2.exprom[255]])
	var setup := func(c) -> void:
		c.write(0x01, 0x20)
		c.write(0xbd, 0xc0)
		for r in [[0x20, 0x21, 0xe1], [0x40, 0x1a, 0x00], [0x60, 0xf4, 0x83], [0x80, 0x37, 0x46], [0xe0, 0x01, 0x02]]:
			c.write(r[0], r[1])
			c.write(r[0] + 3, r[2])
		c.write(0xc0, 0x0a)
		c.write(0xa0, 0x58)
		c.write(0xb0, 0x31)
		# a second channel with additive synthesis and vibrato / tremolo
		for r in [[0x21, 0xe2], [0x24, 0xc1], [0x41, 0x05], [0x44, 0x00], [0x61, 0xa5], [0x64, 0xd3], [0x81, 0x28], [0x84, 0x1a]]:
			c.write(r[0], r[1])
		c.write(0xc1, 0x01)
		c.write(0xa1, 0x81)
		c.write(0xb1, 0x2d)
	setup.call(chip)
	var buf := PackedInt32Array()
	buf.resize(4000)
	chip.chip_block(buf)
	var peak := 0
	for v in buf:
		peak = maxi(peak, absi(v))
	if peak < 1000:
		fail("OPL2 note level %d" % peak)
	if chip.s_gen[3] == Opl2.EG_ATTACK:
		fail("OPL2 attack did not end")
	chip.write(0xb0, 0x11)
	chip.write(0xb1, 0x0d)
	var tail := PackedInt32Array()
	tail.resize(200000)
	chip.chip_block(tail)
	if chip.active_channels() != 0:
		fail("OPL2 release did not end")
	if ClassDB.class_exists("Opl2Chip"):
		var nat: RefCounted = ClassDB.instantiate("Opl2Chip")
		var gd := Opl2.new(22050.0, false)
		setup.call(nat)
		setup.call(gd)
		var a: PackedInt32Array = nat.chip_samples(30000)
		var b := PackedInt32Array()
		b.resize(30000)
		gd.chip_block(b)
		nat.write(0xb0, 0x11)
		gd.write(0xb0, 0x11)
		a.append_array(nat.chip_samples(30000))
		var b2 := PackedInt32Array()
		b2.resize(30000)
		gd.chip_block(b2)
		b.append_array(b2)
		var diff := -1
		for i in a.size():
			if a[i] != b[i]:
				diff = i
				break
		if diff >= 0:
			fail("native OPL2 differs at sample %d: %d %d" % [diff, a[diff], b[diff]])
		else:
			print("native OPL2 = GDScript OPL2 for %d samples" % a.size())

## a league of computer teams: the schedule, a whole season of simulated games, the play-offs
func league_tests(gf: Node) -> void:
	var src := {}
	for n in League.FILES:
		src[n] = gf.read_raw(n.to_lower() + ".db")
	League.srand(12345)
	var l := League.create("TESTLG", src, [], false)
	var g0 := l.game(0)
	if g0[0] != 10 or g0[2] >= 26 or g0[3] >= 26 or League.played(g0) or l.games_played() != 0:
		fail("league schedule: first game %s" % g0.hex_encode())
		return
	l.play_day(1, -1, 7)
	var teams := l.file("TEAMS")
	var gp_ok := true
	var goals := 0
	var against := 0
	for t in 26:
		var b := t * League.TEAM + 0x28
		if teams[b] != 84 or teams[b + 1] + teams[b + 2] + teams[b + 3] != 84:
			gp_ok = false
		goals += teams.decode_u16(b + 4)
		against += teams.decode_u16(b + 6)
	var unplayed := 0
	for i in League.SEASON_GAMES:
		if not League.played(l.game(i)):
			unplayed += 1
	if not gp_ok or goals != against or unplayed != 0:
		fail("league season: 84 games each %s, goals %d / %d, unplayed %d" % [gp_ok, goals, against, unplayed])
	var po := l.file("SCHEDULE").slice(League.PLAYOFF_OFFSET, League.PLAYOFF_OFFSET + 0x276)
	var champ := League.series_winner(po, 14, League.series_count(po, 14))
	if not l.season_over or l.games_played() != League.ALL_GAMES or champ < 0:
		fail("league play-offs: over %s, games %x, champion %d" % [l.season_over, l.games_played(), champ])
	else:
		print("league: %d goals in 1092 games, champion %s" % [goals, Database.cstring(teams, champ * League.TEAM, 5)])
	# the scorers of the season: a leader with a plausible number of points
	var key := l.file("KEY")
	var season := l.file("SEASON")
	var best := 0
	for t in 26:
		for p in 25:
			var k := l.key_of(t, p)
			if k >= 0:
				best = maxi(best, season.decode_u16(l.key_i32(k, 0x2c) + 6))
	if best < 40 or best > 250:
		fail("league scoring leader with %d points" % best)
	else:
		print("league: scoring leader %d points" % best)
	# a human team: its first game played by the match simulation and recorded, the computer
	# games up to that date simulated, nothing after it
	var h := League.create("TESTLG2", src, [12], false)
	var gi := h.next_game(12)
	var rec := h.game(gi)
	var db := Database.open(h.file("TEAMS"), h.file("KEY"), h.file("ATT"))
	var sim := Sim.new()
	sim.user1_team = 0
	sim.user2_team = 0
	sim.set_period_length(20)
	sim.set_teams(db.load_team(rec[2]), db.load_team(rec[3]))
	sim.assign_users()
	var steps := 0
	while not sim.finished and steps < 60000:
		sim.step(8, 8, 0, 0)
		sim.intermission_pending = false
		steps += 1
	h.game_played(gi, sim)
	var hrec := h.game(gi)
	var tb := 12 * League.TEAM + 0x28
	var after := 0
	var before := 0
	var day := League.day_index(rec[0], rec[1])
	for i in League.SEASON_GAMES:
		var r := h.game(i)
		if League.played(r):
			if League.day_index(r[0], r[1]) > day:
				after += 1
		elif League.day_index(r[0], r[1]) <= day:
			before += 1
	var ht := h.file("TEAMS")
	if not sim.finished or hrec[4] != sim.teams[0].goals or hrec[5] != sim.teams[1].goals or ht[tb] != 1 \
			or ht[tb + 1] + ht[tb + 2] + ht[tb + 3] != 1 or after != 0 or before != 0 or h.games_played() != gi + 1:
		fail("league game played: over %s, %s, GP %d, after %d, unplayed before %d, games %d" % [sim.finished, hrec.hex_encode(), ht[tb], after, before, h.games_played()])
	else:
		print("league: game %d played %d-%d after %d steps" % [gi, hrec[4], hrec[5], steps])
	# play-off series: Rangers - Canucks meet in the final, Rangers - Bruins in the first round
	var ps := League.create_series("TESTPO", src, PackedByteArray(), 12, 21)
	var br := ps.bracket()
	var fin: Array = br[14]
	if not ((fin[0] == 12 and fin[1] == 21) or (fin[0] == 21 and fin[1] == 12)) or fin[2] != 0 or fin[3] != 0 or ps.games_played() != 0x4a6:
		fail("play-off series final: %s, games %x" % [str(fin), ps.games_played()])
	var ps2 := League.create_series("TESTPO2", src, PackedByteArray(), 12, 0)
	var met := false
	for s in 8:
		var sr: Array = ps2.bracket()[s]
		if (sr[0] == 12 and sr[1] == 0) or (sr[0] == 0 and sr[1] == 12):
			met = true
	if not met:
		fail("play-off series: Rangers and Bruins should meet in the first round")

## a highlight at the intermission (Highlight.gd, as the front end plays it): Boston - Detroit with
## 2 minute periods held after the first (period_cleanup), a game of the scores around the league
## picked and played on the ice from its score until a stoppage ends it, then the match goes on
## with its own teams, score, period and clock, and is played to the end
## the highlights reel (HighlightReel): a record of a game's replay ring put back into another
## game gives the same frames, period, clock, flags and numbers; the description and the reel's
## file names
func highlight_reel_tests(bos: Database.TeamInfo, det: Database.TeamInfo) -> void:
	var sim := Sim.new()
	sim.set_teams(bos, det)
	for i in 1500:
		sim.step(8, 8, 0, 0)
	var rec := HighlightReel.record(sim, 0, 4, 3, 12)
	if rec.size() != HighlightReel.RECORD or rec[2] != 0 or rec[0x1f] != 4 or rec[3] != sim.teams[0].numbers[0]:
		fail("highlight reel: record header")
	var other := Sim.new()
	other.set_teams(det, bos)
	var teams := HighlightReel.restore(rec, other)
	if teams != [0, 4] or other.replay.buf != sim.replay.buf or other.replay.write != sim.replay.write \
			or other.replay.wrapped != sim.replay.wrapped or other.period_num != sim.period_num \
			or other.hud_clock != sim.hud_clock or other.teams[1].numbers != sim.teams[1].numbers:
		fail("highlight reel: the record put back differs")
	sim.replay.begin_playback()
	other.replay.begin_playback()
	for n in [0, 10, 100]:
		sim.replay.seek(n, false, sim)
		other.replay.seek(n, false, other)
		var a: ReplayFrame = sim.replay.frame
		var b: ReplayFrame = other.replay.frame
		if sim.replay.read != other.replay.read or a.camera_y != b.camera_y or a.puck_carrier != b.puck_carrier \
				or a.entities[3].xi != b.entities[3].xi or a.entities[3].frame != b.entities[3].frame:
			fail("highlight reel: frame %d differs" % n)
	var want := "3 12, %s vs %s, Period %d, Time %02d:%02d." % [Exe.str_ptr(HighlightReel.CITY_NAMES),
		Exe.str_ptr(HighlightReel.CITY_NAMES + 16), sim.period_num, sim.hud_clock[0], sim.hud_clock[1]]
	if HighlightReel.describe(rec.slice(0, 0x4c)) != want:
		fail("highlight reel: description %s (%s)" % [HighlightReel.describe(rec.slice(0, 0x4c)), want])
	if HighlightReel.team_of_file("bos.hi") != 0 or HighlightReel.team_of_file("MTL.HI") != 9 \
			or HighlightReel.team_of_file("XYZ.HI") != -1 or HighlightReel.abbrev(24) != "ANA":
		fail("highlight reel: file names")

func highlight_tests(bos: Database.TeamInfo, det: Database.TeamInfo, db: Database) -> void:
	var sim := Sim.new()
	sim.set_period_length(120)
	sim.set_teams(bos, det)
	sim.hold_intermission = true
	var steps := 0
	while not sim.intermission_held and steps < 20000:
		sim.step(8, 8, 0, 0)
		steps += 1
	if not sim.intermission_held or sim.period != 1:
		fail("highlight: the 1st intermission was not held (period %d)" % sim.period)
		return
	sim.intermission_pending = false
	var goals := [sim.teams[0].goals, sim.teams[1].goals]
	LeagueScores.init(bos.index, det.index)
	LeagueScores.advance(1, bos.index)
	var pick := Highlight.pick(sim)
	if pick.size() != 4 or LeagueScores.done_mask != 1 << pick[0]:
		fail("highlight: no game picked: %s" % str(pick))
		return
	var game: Array = LeagueScores.games[pick[0]]
	var saved := Highlight.begin(sim, [db.load_team(game[0]), db.load_team(game[1])], [pick[1], pick[2]], pick[3])
	if sim.team_ids != [game[0], game[1]] or sim.teams[0].info.index != game[0] or sim.teams[1].goals != pick[2] \
			or sim.clock_seconds < 60 or sim.clock_seconds >= 180 or sim.user1_team != 0 or sim.fade_in != 2 \
			or not sim.no_stats or sim.period_num != pick[3]:
		fail("highlight set up: teams %s clock %d period %d" % [str(sim.team_ids), sim.clock_seconds, sim.period_num])
	var n := 0
	while sim.period_over == 0 and n < 10000:
		sim.run_sim_step(8, 8)
		sim.replay.record(sim)
		Scoreboard.frame(sim)
		n += 1
	var hg := Highlight.end(sim, saved)
	if n >= 10000 or hg[0] < pick[1] or hg[1] < pick[2]:
		fail("highlight: no stoppage after %d steps (%s from %d:%d)" % [n, str(hg), pick[1], pick[2]])
	Highlight.finish(pick[0], hg)
	if LeagueScores.shown != LeagueScores.games.map(func(g): return g[2]):
		fail("highlight: the statuses shown")
	if game[2] <= 4 and (game[3] != hg[0] or game[4] != hg[1]):
		fail("highlight: the game's score %d:%d (highlight %s)" % [game[3], game[4], str(hg)])
	sim.end_intermission()
	if sim.team_ids != [bos.index, det.index] or sim.teams[0].info != bos or sim.teams[1].info != det \
			or [sim.teams[0].goals, sim.teams[1].goals] != goals or sim.period != 1 or sim.period_num != 2 \
			or sim.clock_seconds != 120 or sim.period_over != 0 or sim.no_stats or not sim.opt_penalties:
		fail("highlight: the match back: teams %s goals %d:%d period %d clock %d" % [str(sim.team_ids),
			sim.teams[0].goals, sim.teams[1].goals, sim.period, sim.clock_seconds])
	for t in 2:
		for r in 28:
			var pl: Database.Player = sim.teams[t].info.player(r)
			if pl != null and (sim.teams[t].numbers[r] != pl.number or sim.teams[t].last_names[r] != pl.last):
				fail("highlight: team %d's players after it (roster %d)" % [t, r])
				break
	var intermissions := 1
	steps = 0
	while not sim.finished and steps < 60000:
		sim.step(8, 8, 0, 0)
		if sim.intermission_held:
			sim.intermission_pending = false
			intermissions += 1
			sim.end_intermission()
		steps += 1
	if not sim.finished or intermissions < 2:
		fail("highlight: the match after it was not played to the end (%d intermissions)" % intermissions)
	print("highlight %s %d:%d from %d:%d in period %d, %d steps; BOS - DET %d:%d" % [Tables.team_abbrev[game[0]] + "-" + Tables.team_abbrev[game[1]],
		hg[0], hg[1], pick[1], pick[2], pick[3], n, sim.teams[0].goals, sim.teams[1].goals])

## a saved game (SaveGame.gd): the state restored into a new simulation goes on exactly the same
func save_tests(bos: Database.TeamInfo, det: Database.TeamInfo, db: Database) -> void:
	var a := Sim.new()
	a.user1_team = 0
	a.user2_team = 0
	a.set_teams(bos, det)
	a.assign_users()
	for i in 3000:
		a.step(8, 8, 0, 0)
	var data := var_to_bytes(SaveGame.capture_match(a))
	var b := Sim.new()
	b.user1_team = 0
	b.user2_team = 0
	# (teams of its own, as after a restart: the line tables are the teams', and change in play)
	b.set_teams(db.load_team(bos.index), db.load_team(det.index))
	SaveGame.restore_match(b, bytes_to_var(data))
	var same := true
	for i in 2000:
		a.step(8, 8, 0, 0)
		b.step(8, 8, 0, 0)
		for k in 17:
			if a.entities[k].x != b.entities[k].x or a.entities[k].y != b.entities[k].y:
				same = false
		if not same:
			fail("saved game diverges after %d steps" % i)
			return
	if a.clock_seconds != b.clock_seconds or a.teams[0].shots != b.teams[0].shots:
		fail("saved game: clock %d / %d" % [a.clock_seconds, b.clock_seconds])
	else:
		print("saved game: identical for 2000 steps after the restore")

## line changes, fatigue and goalie pulling (Lines.gd)
func line_change_tests(bos: Database.TeamInfo, det: Database.TeamInfo) -> void:
	# the user asks for the second line with F2: the first line skates to the bench and Boston's
	# second forward line (Hughes 18, Smolinski 20, Murray 44) and second pair come on
	var sim := Sim.new()
	sim.set_teams(bos, det)
	run_until_play(sim, 1200)
	var before := _dressed(sim, 0)
	sim.line_hotkey[0] = 1
	sim.line_hotkey_req[0] = 1
	var changed := false
	for i in 1500:
		sim.step(8, 8, 0, 0)
		var now := _dressed(sim, 0)
		if now.has(8) and now.has(1) and now.has(3) and not now.has(7) and not now.has(18):
			changed = true
			break
	if not changed:
		fail("F2 line change did not bring the second line on: before %s after %s (line %d)" % [str(before), str(_dressed(sim, 0)), sim.teams[0].current_line])
	elif sim.teams[0].current_line != 1 or sim.teams[0].dpair_counter != 1:
		fail("line bookkeeping after F2: line %d pair %d" % [sim.teams[0].current_line, sim.teams[0].dpair_counter])
	else:
		print("line change: second line on the ice after F2, dressed %s" % str(_dressed(sim, 0)))
	# everybody who left is on the bench, nobody is dressed twice (a player sent off on his way to
	# the box is in it already)
	var home := sim.teams[0]
	for i in 6:
		var e := sim.entities[i]
		var boxed := e.state() == Entity.State.PENALTY_BOX or e.state() == Entity.State.DOOR_OPEN
		if e.line_slot >= 0 and home.entity_of[e.roster_idx] != (1 if boxed else -1):
			fail("player %d on the ice but entity_of = %d" % [e.roster_idx, home.entity_of[e.roster_idx]])
	# the CPU coach: a tired line is replaced at the next faceoff
	sim = Sim.new()
	sim.set_teams(bos, det)
	run_until_play(sim, 1200)
	var away := sim.teams[1]
	for i in 6:
		var e := sim.entities[6 + i]
		if e.line_slot > 0:
			away.energy[e.roster_idx] = 0x400
	var cpu_before := _dressed(sim, 1)
	var cpu_changed := false
	Rules.maybe_queue_infraction(sim, sim.entities[1], Rules.INF_ICING)
	for i in 3000:
		sim.step(8, 8, 0, 0)
		if away.current_line != 0:
			cpu_changed = true
	run_until_play(sim, 2400)
	var cpu_after := _dressed(sim, 1)
	if not cpu_changed or cpu_after == cpu_before:
		fail("the CPU did not change its tired line: line %d before %s after %s" % [away.current_line, str(cpu_before), str(cpu_after)])
	else:
		print("CPU line change: line %d, dressed %s" % [away.current_line, str(cpu_after)])
	# fatigue: skaters lose energy during play, benched players recover
	for i in 120:
		sim.step(8, 8, 0, 0)
	var tired := false
	for r in 25:
		if away.entity_of[r] == -1 and away.energy[r] < 0x1000:
			tired = true
	var e_bench := -1
	for r in 25:
		if away.entity_of[r] == -2 and cpu_before.has(r):
			e_bench = away.energy[r]
	if not tired:
		fail("no skater lost energy")
	if e_bench >= 0 and e_bench <= 0x400:
		fail("benched players do not recover energy: %d" % e_bench)
	# pulling the goalie: six skaters, the goalie entity takes the extra attacker; F9 again returns him
	sim = Sim.new()
	sim.set_teams(bos, det)
	run_until_play(sim, 1200)
	Lines.toggle_pull_goalie(sim, 0)
	if sim.message != Lines.MSG_PULL_GOALIE:
		fail("PULL GOALIE message not shown (%d)" % sim.message)
	var pulled := false
	for i in 1500:
		sim.step(8, 8, 0, 0)
		var goalies := 0
		var skaters := 0
		for k in 6:
			var e := sim.entities[k]
			if e.line_slot == 0:
				goalies += 1
			elif e.line_slot > 0:
				skaters += 1
		if goalies == 0 and skaters == 6:
			pulled = true
			break
	if not pulled:
		fail("the goalie was not pulled (dressed %s request %x)" % [str(_dressed(sim, 0)), sim.teams[0].goalie_request])
	elif sim.teams[0].extra_attacker < 0 or sim.teams[0].entity_of[25] != -2:
		fail("extra attacker %d, goalie entity_of %d" % [sim.teams[0].extra_attacker, sim.teams[0].entity_of[25]])
	else:
		print("goalie pulled: extra attacker roster %d" % sim.teams[0].extra_attacker)
		Lines.toggle_pull_goalie(sim, 0)
		var back := false
		for i in 1500:
			sim.step(8, 8, 0, 0)
			for k in 6:
				if sim.entities[k].line_slot == 0 and sim.entities[k].roster_idx == 25:
					back = true
			if back:
				break
		if not back:
			fail("the goalie did not return")
	# a delayed penalty against Detroit: Boston pulls the goalie by itself while it has the puck
	sim = Sim.new()
	sim.set_teams(bos, det)
	sim.user1_team = 0
	sim.new_game()
	run_until_play(sim, 1200)
	var carrier := sim.entities[sim.centre_slot(0)]
	sim.puck_carrier = carrier.slot
	sim.puck.set_pos(carrier.xi, carrier.yi)
	sim.delayed_call = true
	var auto_pull := false
	# (cpu_line_change runs every 24 steps, sim_game_state's tick)
	for i in 26:
		sim.step(8, 8, 0, 0)
		if sim.teams[0].goalie_pulled():
			auto_pull = true
			break
	if not auto_pull:
		fail("no extra attacker on the delayed call")

## penalty shot, game misconduct, injuries, board knockdowns (Rules.gd, PuckLogic.gd)
func match_rules_tests(bos: Database.TeamInfo, det: Database.TeamInfo) -> void:
	# a foul on a breakaway: a penalty shot. Both teams are CPU controlled so the shooter skates.
	var sim := Sim.new()
	sim.set_teams(bos, det)
	run_until_play(sim, 1200)
	# (not in the first tick of the game: the faceoff wait is skipped while the clock shows 5:00)
	for i in 30:
		sim.step(8, 8, 0, 0)
	var victim := sim.entities[sim.user1_slot]
	sim.user1_slot = sim.find_switch_target(-1, sim.user1_slot)
	sim.user1_team = 0
	var culprit := sim.entities[7]
	victim.set_pos(0, 60)
	victim.facing = 0
	victim.vy = 0x200
	sim.puck_carrier = victim.slot
	sim.breakaway = true
	if not Rules.breakaway_foul(sim, victim):
		fail("a foul on the breakaway carrier should give a penalty shot")
		return
	Rules.award_penalty_shot(sim, victim, culprit)
	var spot := Vector2i(-1000, -1000)
	var started := -1
	var lined_up := true
	var ended := -1
	var goals := sim.teams[0].goals
	for i in 4000:
		sim.step(8, 8, 0, 0)
		if spot.x == -1000 and sim.penalty_shot_phase != 0:
			spot = sim.penalty_shot_spot
		if started < 0 and sim.penalty_shot:
			started = i
			# the shooter has the puck at centre ice, everybody else but the defending goalie is off
			if sim.puck_carrier != victim.slot or absi(victim.xi) > 2 or absi(victim.yi) > 12 or victim.state() != Entity.State.BREAKAWAY:
				lined_up = false
			for k in 12:
				var p := sim.entities[k]
				if p == victim or (p.team == 1 and p.line_slot == 0):
					continue
				if p.line_slot >= 0 and p.frame != -1:
					lined_up = false
		if started >= 0 and ended < 0 and not sim.penalty_shot:
			ended = i
		if ended >= 0 and not sim.play_stopped and sim.penalty_shot_phase == 0 and not sim.penalty_shot_setup:
			break
	if started < 0:
		fail("the penalty shot did not start (phase %d ref %s)" % [sim.penalty_shot_phase, Tables.ai_state_names[sim.referee.state() + 1]])
	elif not lined_up:
		var off := []
		for k in 12:
			var p := sim.entities[k]
			if p.line_slot >= 0 and p.frame != -1:
				off.append([k, p.line_slot, Tables.ai_state_names[p.state() + 1], p.xi, p.yi])
		fail("penalty shot line up: shooter %d at %d,%d carrier %d state %s, on the ice %s" % [victim.slot, victim.xi, victim.yi, sim.puck_carrier, Tables.ai_state_names[victim.state() + 1], str(off)])
	elif ended < 0 or sim.play_stopped:
		fail("the penalty shot did not end (clock %d)" % sim.penalty_shot_clock)
	else:
		var scored := sim.teams[0].goals > goals
		var want := Vector2i.ZERO if scored else spot
		if not scored and (sim.faceoff_x != want.x or sim.faceoff_y != want.y):
			fail("faceoff after the penalty shot at %d,%d, expected %d,%d" % [sim.faceoff_x, sim.faceoff_y, want.x, want.y])
		else:
			print("penalty shot: started after %d steps, over after %d more, %s" % [started, ended - started, "goal" if scored else "no goal"])
	# three body checks on the referee by a user: abuse of official, the player is thrown out
	sim = Sim.new()
	sim.set_teams(bos, det)
	run_until_play(sim, 1200)
	var bully := sim.entities[sim.user1_slot]
	var roster := bully.roster_idx
	for k in 3:
		sim.referee.speed = 0x200        # the impact: he cannot stay on his feet
		sim.referee.anim = 0
		bully.anim = Anim.BODY_CHECK
		PuckLogic.check_hit(sim, bully, sim.referee, 0x30)
	var queued := false
	for i in Rules.inf_count(sim):
		if Rules.inf_type(sim, i) == Rules.INF_ABUSE_OF_OFFICIAL:
			queued = true
	if not queued:
		fail("three hits on the referee should be a game misconduct (hits %d)" % sim.ref_hits)
	else:
		var gone := false
		for i in 3000:
			sim.step(8, 8, 0, 0)
			if sim.teams[0].entity_of[roster] == -5 and not sim.play_stopped:
				gone = true
				break
		if not gone or _dressed(sim, 0).has(roster):
			fail("the thrown out player is still dressed (status %d)" % sim.teams[0].entity_of[roster])
		else:
			print("game misconduct: roster %d out, dressed %s" % [roster, str(_dressed(sim, 0))])
	# the message box: ICING for 0x50 frames, a penalty's PENALTY until it is handed out
	sim = Sim.new()
	sim.set_teams(bos, det)
	run_until_play(sim, 1200)
	Rules.maybe_queue_infraction(sim, sim.entities[2], Rules.INF_ICING)
	if sim.message != 5 or sim.message_timer != 0x50:
		fail("icing message %d / %d" % [sim.message, sim.message_timer])
	# an injury: out for the period (or the game), back in the next period
	sim = Sim.new()
	sim.set_teams(bos, det)
	run_until_play(sim, 1200)
	var hurt := sim.entities[2]
	sim.last_impact = 5
	PuckLogic.injure_player(sim, hurt)
	Rules.queue_infraction(sim, sim.entities[8], Rules.INF_INJURY)
	if sim.teams[0].entity_of[hurt.roster_idx] != -3 or (hurt.flags2 & Entity.F2_UNSELECTABLE) == 0:
		fail("a light injury keeps the player out for the period (status %d)" % sim.teams[0].entity_of[hurt.roster_idx])
	else:
		# the whistle: a 0x140 step stoppage, then a cut to the faceoff without the referee's walk
		sim.step(8, 8, 0, 0)
		if sim.stoppage_timer < 0x13e or not sim.injury_stoppage:
			fail("injury stoppage timer %d" % sim.stoppage_timer)
		var cut := false
		# (the user's line change prompt at the faceoff runs its 0x258 steps without a button)
		for i in 2400:
			sim.step(8, 8, 0, 0)
			if sim.fade_in:
				cut = true
			if not sim.play_stopped:
				break
		if not cut or sim.play_stopped or sim.injury_stoppage:
			fail("no cut to the faceoff after the injury (stopped %s)" % sim.play_stopped)
		var hr := hurt.roster_idx
		Rules.end_of_period(sim)
		if sim.teams[0].entity_of[hr] == -3:
			fail("the injured player should be back for the next period")
	# a check against the right boards pins the victim to them (board animation, x from the table)
	sim = Sim.new()
	sim.set_teams(bos, det)
	run_until_play(sim, 1200)
	var pinned := sim.entities[8]
	var hitter := sim.entities[3]
	pinned.set_pos(0x90, 0)
	hitter.set_pos(0x80, 0)
	pinned.goalie_skill = 0
	pinned.anim = 0
	pinned.flags2 &= ~Entity.F2_KNOCKED
	PuckLogic.knock_down(sim, hitter, pinned)
	var f := pinned.facing
	if pinned.anim == 0xf9b:
		if pinned.xi != Tables.knockdown_right_x[f]:
			fail("board knockdown x %d" % pinned.xi)
	elif pinned.anim == 0xfe1:
		if pinned.xi != -Tables.knockdown_left_x[(8 - f) & 7]:
			fail("board knockdown x %d (mirrored)" % pinned.xi)
	else:
		fail("a hit against the boards should use a board animation, got %x" % pinned.anim)

## the anthem, the goal panel, the end of the game, the three stars, overtime and the cup
func ceremony_tests(bos: Database.TeamInfo, det: Database.TeamInfo) -> void:
	# the anthem: blue lines, the US flag clip for Boston, then the opening faceoff
	var sim := Sim.new()
	sim.set_teams(bos, det)
	Ceremonies.begin_anthem(sim)
	var ok := sim.intro and sim.clip == InfoPanel.CLIP_USA_FLAG
	for i in 12:
		var e := sim.entities[i]
		if e.line_slot == 0 and absi(e.yi) != 0xdc:
			ok = false
		if e.line_slot > 0 and (absi(e.yi) < 0x2e or absi(e.yi) > 0x3c or e.state() != Entity.State.ANTHEM):
			ok = false
	if not ok:
		fail("anthem line up (intro %s clip %d)" % [sim.intro, sim.clip])
	var steps := 0
	while sim.intro and steps < 3000:
		sim.step(8, 8, 0, 0)
		steps += 1
	var drop := run_until_play(sim, 2000)
	if sim.intro or drop < 0:
		fail("the anthem did not end in a faceoff (steps %d, intro %s)" % [steps, sim.intro])
	else:
		print("anthem: %d steps, faceoff %d steps later" % [steps, drop])
	sim = Sim.new()
	sim.set_teams(bos, det)
	Ceremonies.begin_anthem(sim)
	sim.step(8, 8, 0x20, 0)
	if sim.intro:
		fail("a button should skip the anthem")
	# a goal: the panel opens with the scorer and the assists and the referee waits for it
	sim = Sim.new()
	sim.set_teams(bos, det)
	run_until_play(sim, 1200)
	var home := sim.teams[0]
	home.carrier_history = PackedInt32Array([7, 10, -1])
	sim.last_touch_slot = 4
	Rules.score_goal(sim, sim.entities[Entity.Slot.NET_TOP] if home.attacks_up else sim.entities[Entity.Slot.NET_BOTTOM])
	var opened := -1
	var shown := ""
	for i in 1500:
		sim.step(8, 8, 0, 0)
		if opened < 0 and sim.panel >= 0:
			opened = i
			shown = "%s | %s | %s | %s" % sim.panel_text.slice(0, 4)
		if opened >= 0 and not sim.play_stopped:
			break
	if opened < 0 or not shown.contains("Boston") or not shown.contains("Assists:") or home.stat(7, Team.ST_GOALS) != 1 or home.stat(10, Team.ST_ASSISTS) != 1:
		fail("goal panel: '%s' goals %d assists %d" % [shown, home.stat(7, Team.ST_GOALS), home.stat(10, Team.ST_ASSISTS)])
	else:
		print("goal panel: ", shown)
	# the game summary: the goal record (team, scorer, assists, period 1) and the trailer's goal
	var gs := sim.summary_bytes()
	var recs := Sim.summary_records(gs)
	var goal_rec: PackedByteArray = recs[0] if recs.size() > 0 else PackedByteArray()
	if gs.size() != 11 * (recs.size() + 1) or recs.size() != 2 or goal_rec[0] != 1 or goal_rec[1] != 0 or goal_rec[2] != 7 \
			or goal_rec[3] != 10 or goal_rec[4] != 0xff or goal_rec[6] != 1 or recs[-1][0] != 4 or recs[-1][1] != 1:
		fail("game summary after a goal: %s" % gs.hex_encode())
	sim.summary_close_period()
	if Sim.summary_records(sim.summary_bytes()).size() != 3:
		fail("the period record should stay when a period is closed")
	# the final whistle, the three stars (two goals, two assists, one goal) and the end of the game
	sim = Sim.new()
	sim.set_teams(bos, det)
	sim.user1_team = 0
	sim.assign_users()
	run_until_play(sim, 1200)
	sim.period = 2
	sim.period_num = 3
	sim.clock_seconds = 2
	sim.teams[0].goals = 2
	sim.teams[0].player_stats[7][Team.ST_GOALS] = 2
	sim.teams[0].player_stats[10][Team.ST_ASSISTS] = 2
	sim.teams[1].goals = 1
	sim.teams[1].player_stats[3][Team.ST_GOALS] = 1
	# (decided in regular time: no game winner bonus, which compute_three_stars gives only after an
	# overtime; the two point players first, then the one goal)
	var star_lines := []
	var board := {}      # what the scoreboard calls the period while the stars skate
	var reach := -999    # and how far to the right they come
	for i in 16000:
		sim.step(8, 8, 0, 0)
		if sim.stars_running:
			board[[Scoreboard.shown_period(sim), HdScore.clock_label(sim)]] = true
			for slot in [5, 6]:
				if sim.entities[slot].frame >= 0:
					reach = maxi(reach, sim.entities[slot].xi)
		if sim.stars_running and sim.panel_text[1] != "" and not star_lines.has(sim.panel_text[1]):
			star_lines.append(sim.panel_text[1])
		if sim.finished:
			break
	if not sim.finished or str(sim.stars) != "[[0, 7], [0, 10], [1, 3]]" or star_lines != ["3rd Star", "2nd Star", "1st Star"]:
		fail("three stars: over %s stars %s shown %s" % [sim.finished, str(sim.stars), str(star_lines)])
	else:
		print("three stars: ", str(sim.stars))
	board[[Scoreboard.shown_period(sim), HdScore.clock_label(sim)]] = true
	if board.keys() != [[2, "FINAL"]]:
		fail("the scoreboard after regular time: %s" % str(board.keys()))
	if GameScreens.periods_of(sim) != 3:
		fail("the summary after regular time has %d periods" % GameScreens.periods_of(sim))
	sim.period_num = 4
	if GameScreens.periods_of(sim) != 4:
		fail("the summary after an overtime has %d periods" % GameScreens.periods_of(sim))
	if [Scoreboard.shown_period(sim), HdScore.clock_label(sim)] != [3, "FINAL / OT"]:
		fail("the scoreboard after an overtime: %d %s" % [Scoreboard.shown_period(sim), HdScore.clock_label(sim)])
	# the board of the stars hangs clear of their laps in every view, and inside the ice view
	for view in [[MatchSettings.CAM_FAR, 0, 307, 0.8], [MatchSettings.CAM_CLOSE, 0, 384, 1.0], [MatchSettings.CAM_ORIG, 32, 352, 1.0]]:
		var left := PanelView.place(view[0], true).x + PanelView.X0 - 4
		var skater: float = view[1] + (reach + 192 + 24) * view[3]
		if reach < -100 or skater > left or left + PanelView.W + 8 > view[2] or PanelView.place(view[0], false).x != view[1]:
			fail("the board of the three stars in view %d: %d, a star reaches %d" % [view[0], left, skater])
	# Esc/X skips the three stars: zeroing the sequence steps (what the front end
	# does on the skip key) ends them at once, with the post-game flag set
	sim = Sim.new()
	sim.set_teams(bos, det)
	sim.user1_team = 0
	sim.assign_users()
	run_until_play(sim, 1200)
	sim.period = 2
	sim.period_num = 3
	sim.clock_seconds = 2
	sim.teams[0].goals = 2
	sim.teams[1].goals = 1
	var ran := false
	for i in 1200:
		sim.step(8, 8, 0, 0)
		if sim.stars_running:
			ran = true
			break
	if not ran:
		fail("three stars should be running to be skipped")
	else:
		sim.sequence_steps = 0
		sim.skip_postgame = true
		sim.step(8, 8, 0, 0)
		if sim.stars_running or not sim.finished or not sim.skip_postgame:
			fail("the skip key should end the three stars and set the skip flag")
		else:
			print("three stars: skip ok")
	# a regular season game tied after the overtime ends tied; in the playoffs the overtime goes on
	sim = Sim.new()
	sim.set_teams(bos, det)
	run_until_play(sim, 1200)
	sim.period = 3
	sim.clock_seconds = 1
	for i in 600:
		sim.step(8, 8, 0, 0)
		if sim.game_over:
			break
	if not sim.game_over or sim.teams[0].goals != sim.teams[1].goals:
		fail("a regular season game should end tied after the overtime")
	sim = Sim.new()
	sim.set_teams(bos, det)
	sim.settings2 &= ~2
	run_until_play(sim, 1200)
	sim.period = 2
	sim.clock_seconds = 1
	var switched := sim.ends_switched
	for i in 1200:
		sim.step(8, 8, 0, 0)
		if sim.period == 3:
			break
	if sim.period != 3 or sim.game_over or sim.ends_switched == switched:
		fail("playoff overtime: period %d over %s" % [sim.period, sim.game_over])
	# a cup final: the captain fetches the Stanley Cup
	sim = Sim.new()
	sim.set_teams(bos, det)
	# the final series (game_over_check): the home team won the first three games, a win now
	# decides it
	var po := PackedByteArray()
	for g in 7:
		po.append_array(PackedByteArray([0, 0, 1, 2, 3 if g < 3 else 0xff, 1 if g < 3 else 0xff]))
	sim.cup_series = po
	sim.user1_team = 0
	sim.assign_users()
	run_until_play(sim, 1200)
	sim.period = 2
	sim.clock_seconds = 1
	sim.teams[0].goals = 1
	var got_cup := false
	for i in 4000:
		sim.step(8, 8, 0, 0)
		for k in 6:
			if sim.entities[k].state() == Entity.State.STANLEY_CUP:
				got_cup = true
		if got_cup:
			break
	if not got_cup:
		fail("the Stanley Cup was not handed over (shadow %s)" % Tables.ai_state_names[sim.shadow.state() + 1])

func anthem_line_picker_tests(bos: Database.TeamInfo, det: Database.TeamInfo) -> void:
	# the picker opens on the first anthem step for both human teams, with equal windows
	var sim := _anthem_pick_sim(bos, det, 1, 2)
	var ok: bool = sim.intro and not sim.lineup_intro and sim.anthem_line_pick \
		and sim.sequence_steps == Ceremonies.ANTHEM_STEPS \
		and sim.intro_pick_open[0] and sim.intro_pick_open[1] \
		and sim.teams[0].line_change_ui and sim.teams[1].line_change_ui \
		and sim.lc_line[0] == 1 and sim.lc_line[1] == 1 \
		and sim.lc_timer[0] == sim.lc_timer[1]
	if not ok:
		fail("anthem picker did not open for both teams at the start")
	for i in 70:
		sim.step(8, 8, 0, 0)
	if sim.lc_line[0] != sim.lc_line[1] or sim.lc_timer[0] != sim.lc_timer[1] \
			or not sim.intro_pick_open[0] or not sim.intro_pick_open[1]:
		fail("anthem pickers should share one selection window")
	# A locks the line highlighted at that moment and leaves the anthem running
	var guard := 0
	while sim.lc_line[0] != 3 and guard < 200 and sim.intro:
		sim.step(8, 8, 0, 0)
		guard += 1
	if sim.lc_line[0] != 3:
		fail("anthem picker did not reach the third line")
	var steps_before := sim.sequence_steps
	sim.step(0x40, 8, 0x40, 0)
	if not sim.intro or sim.sequence_steps != steps_before - 1:
		fail("A interrupted the anthem instead of only locking the line")
	if not sim.intro_locked[0] or sim.intro_pick_open[0] \
			or sim.teams[0].current_line != 3 or sim.teams[0].dpair_counter != 1:
		fail("A did not lock the displayed anthem line/pair")
	if sim.intro_locked[1] or not sim.intro_pick_open[1]:
		fail("the home lock changed the away picker")
	# the manual line and the untouched away default both reach the faceoff without another A
	guard = 0
	while sim.intro and guard < Ceremonies.ANTHEM_STEPS + 100:
		sim.step(8, 8, 0, 0)
		guard += 1
	if sim.intro or sim.teams[0].current_line != 3 or sim.teams[0].dpair_counter != 1 \
			or sim.teams[1].current_line != 0 or sim.teams[1].dpair_counter != 0:
		fail("anthem lines were not kept independently (home %d/%d away %d/%d)" % [
			sim.teams[0].current_line, sim.teams[0].dpair_counter, sim.teams[1].current_line, sim.teams[1].dpair_counter])
	if sim.anthem_line_pick or not _opening_prompt_closed(sim) or sim.puck.state() != Entity.State.PUCK_FACEOFF2:
		fail("an opening line prompt survived the anthem")
	if not _line_is_dressed_at(sim, 0, 3, 1) or not _line_is_dressed_at(sim, 1, 0, 0):
		fail("the anthem's selected/default lines were not dressed")
	if run_until_play(sim, 2000) < 0:
		fail("the anthem faceoff did not start without another A")

	# the away picker is independent: its manual line survives and the home team defaults
	sim = _anthem_pick_sim(bos, det, 1, 2)
	sim.step(8, 8, 0, 0)
	sim.lc_line[1] = 2
	steps_before = sim.sequence_steps
	sim.step(8, 0x40, 0, 0x40)
	if not sim.intro or sim.sequence_steps != steps_before - 1 or not sim.intro_locked[1] \
			or sim.intro_pick_open[1] or sim.teams[1].current_line != 2 or sim.teams[1].dpair_counter != 1:
		fail("away A did not lock its displayed anthem line")
	sim.step(8, 8, 0x20, 0)
	if sim.intro or sim.anthem_line_pick or sim.teams[0].current_line != 0 or sim.teams[0].dpair_counter != 0 \
			or sim.teams[1].current_line != 2 or sim.teams[1].dpair_counter != 1:
		fail("C skip lost the away selection or the home default")
	if not _opening_prompt_closed(sim) or sim.puck.state() != Entity.State.PUCK_FACEOFF2:
		fail("C skip left the anthem picker or a legacy prompt open")
	if not _line_is_dressed_at(sim, 0, 0, 0) or not _line_is_dressed_at(sim, 1, 2, 1):
		fail("C skip did not dress the selected/default anthem lines")

	# B skips an untouched anthem and defaults both human teams independently
	sim = _anthem_pick_sim(bos, det, 1, 2)
	sim.step(8, 8, 0x10, 0)
	if sim.intro or sim.anthem_line_pick or sim.teams[0].current_line != 0 or sim.teams[0].dpair_counter != 0 \
			or sim.teams[1].current_line != 0 or sim.teams[1].dpair_counter != 0:
		fail("B skip did not default both anthem teams")
	if not _opening_prompt_closed(sim) or sim.puck.state() != Entity.State.PUCK_FACEOFF2:
		fail("B skip left a picker or a legacy prompt open")
	if run_until_play(sim, 2000) < 0:
		fail("B skip did not reach the faceoff")

	# two manual lines survive a B skip, independently of the defaults
	sim = _anthem_pick_sim(bos, det, 1, 2)
	sim.step(8, 8, 0, 0)
	sim.lc_line[0] = 1
	sim.lc_line[1] = 3
	sim.step(0x40, 0x40, 0x40, 0x40)
	sim.step(8, 8, 0x10, 0)
	if sim.intro or sim.teams[0].current_line != 1 or sim.teams[0].dpair_counter != 1 \
			or sim.teams[1].current_line != 3 or sim.teams[1].dpair_counter != 1:
		fail("B skip after both picks did not keep both manual lines")
	if not _opening_prompt_closed(sim):
		fail("B skip after both picks left an opening prompt")

	# CPU teams never open a prompt or wait for the human; their default line/pair is kept
	for cpu_home in [false, true]:
		var u1 := 2 if cpu_home else 1
		var u2 := 0
		sim = _anthem_pick_sim(bos, det, u1, u2)
		var human := 1 if cpu_home else 0
		var cpu := 0 if cpu_home else 1
		if not sim.anthem_line_pick or not sim.intro_pick_open[human] \
				or sim.intro_pick_open[cpu] or sim.teams[cpu].line_change_ui:
			fail("CPU side %d opened a human picker" % cpu)
		var cpu_line := sim.teams[cpu].current_line
		var cpu_pair := sim.teams[cpu].dpair_counter
		sim.step(8, 8, 0x10, 0)
		if sim.intro or sim.teams[cpu].current_line != cpu_line or sim.teams[cpu].dpair_counter != cpu_pair:
			fail("CPU side %d blocked the anthem skip or lost its default" % cpu)
		if not _opening_prompt_closed(sim) or sim.puck.state() != Entity.State.PUCK_FACEOFF2:
			fail("CPU side %d left a prompt after the anthem skip" % cpu)

	# Off and Auto keep their own line handling and never show the human picker
	for mode in [Sim.LINE_OFF, Sim.LINE_AUTO]:
		sim = Sim.new()
		sim.set_teams(bos, det, {}, true)
		sim.user1_team = 1
		sim.user2_team = 2
		sim.assign_users()
		sim.opt_line_changes = mode != Sim.LINE_OFF
		sim.opt_line_auto = mode == Sim.LINE_AUTO
		Ceremonies.begin_anthem(sim)
		if sim.anthem_line_pick or sim.intro_pick_open[0] or sim.intro_pick_open[1] \
				or sim.teams[0].line_change_ui or sim.teams[1].line_change_ui:
			fail("line mode %d opened the anthem picker" % mode)
		sim.step(8, 8, 0x10, 0)
		if sim.intro or not _opening_prompt_closed(sim):
			fail("line mode %d did not skip cleanly" % mode)
	print("anthem lines: clock window, A lock, defaults and B/C skips ok")

func _anthem_pick_sim(bos: Database.TeamInfo, det: Database.TeamInfo, u1: int, u2: int) -> Sim:
	var sim := Sim.new()
	sim.set_teams(bos, det, {}, true)
	sim.user1_team = u1
	sim.user2_team = u2
	sim.assign_users()
	Ceremonies.begin_anthem(sim)
	return sim

func lineup_intro_tests(bos: Database.TeamInfo, det: Database.TeamInfo) -> void:
	# only the two sets whose home teams asked for the ceremony
	if RosterSets.has_starting_lineup_intro(RosterSets.ORIGINAL) or RosterSets.has_starting_lineup_intro(NHL_26_27) \
			or not RosterSets.has_starting_lineup_intro(INTERNATIONAL_2627) \
			or not RosterSets.has_starting_lineup_intro(SM_LIIGA):
		fail("starting-lineup activation per set")
	# the opening frame: both prompts, no anthem clip or music, the away goalie introduced first
	var sim := Sim.new()
	sim.set_teams(bos, det)
	sim.user1_team = 1
	sim.user2_team = 2
	sim.assign_users()
	Ceremonies.begin_anthem(sim, true)
	var shown := sim.panel_text
	var ok: bool = sim.intro and sim.lineup_intro and sim.period_num == -1 and sim.clip == -1 \
		and sim.music_queue.is_empty() and sim.sequence_steps == Ceremonies.LINEUP_STEPS \
		and sim.camera_x == 0 and sim.camera_target_x == 0 and sim.camera_y == 0 \
		and sim.action_hold_camera and sim.intro_goalies[0] == bos.goalie_order[0] \
		and sim.intro_goalies[1] == det.goalie_order[0]
	if not ok:
		fail("lineup intro setup (intro %s period %d clip %d camera %d/%d)" % [sim.lineup_intro, sim.period_num, sim.clip, sim.camera_x, sim.camera_target_x])
	if not sim.teams[0].line_change_ui or not sim.teams[1].line_change_ui or sim.panel != InfoPanel.OPEN:
		fail("both human prompts should open")
	if shown.size() != 5 or shown[0] != "Starting Lineup" or shown[1] != det.name \
			or shown[2] != "Starting Goaltender" or not shown[3].contains("DET#" + str(Speech.number(sim, 1, det.goalie_order[0]))):
		fail("lineup card: %s" % str(shown))
	if sim.announcer_queue.size() != 1 or not sim.announcer_queue[0].has("number.cor") \
			or not sim.announcer_queue[0].has(Speech._num(Speech.number(sim, 1, det.goalie_order[0]))):
		fail("lineup number call: %s" % str(sim.announcer_queue))
	# the A that started the match may still be held: it must not lock the initially offered
	# line before the player chose one; after a release the same controller can select
	sim.step(0x40, 0x40, 0x40, 0x40)
	if sim.intro_locked[0] or sim.intro_locked[1] or not sim.intro:
		fail("held A locked the opening line or ended the ceremony")
	sim.step(8, 8, 0, 0)
	# the home and away windows are independent; A locks the line each currently offers
	sim.lc_line[0] = 2
	sim.lc_line[1] = 1
	sim.step(0x40, 0x40, 0x40, 0x40)
	if not sim.intro:
		fail("A ended the lineup ceremony")
	if not sim.intro_locked[0] or sim.teams[0].current_line != 2 or sim.teams[0].line_change_ui \
			or not sim.intro_locked[1] or sim.teams[1].current_line != 1 or sim.teams[1].line_change_ui:
		fail("A should lock each team's own line (home %d/%s away %d/%s)" % [sim.teams[0].current_line, sim.teams[0].line_change_ui, sim.teams[1].current_line, sim.teams[1].line_change_ui])
	var ran := 0
	while sim.intro and ran < 12000:
		sim.step(8, 8, 0, 0)
		ran += 1
	if sim.intro or ran >= 12000:
		fail("the lineup ceremony did not reach the faceoff")
	elif not sim.intro_lineups[0].is_empty() or not sim.intro_lineups[1].is_empty():
		fail("the ceremony's roster maps should be cleared with the intro")
	if sim.teams[0].current_line != 2 or sim.teams[1].current_line != 1:
		fail("the chosen starting lines were not kept (home %d away %d)" % [sim.teams[0].current_line, sim.teams[1].current_line])
	if not _line_is_dressed(sim, 0, bos, 2, 1) or not _line_is_dressed(sim, 1, det, 1, 1):
		fail("wrong starting line dressed: home %s away %s (pairs %d/%d)" % [str(_dressed(sim, 0)), str(_dressed(sim, 1)), sim.teams[0].dpair_counter, sim.teams[1].dpair_counter])
	if sim.teams[0].dpair_counter != 1 or sim.teams[1].dpair_counter != 1:
		fail("the selected forward line did not rotate its defence pair (home %d away %d)" % [sim.teams[0].dpair_counter, sim.teams[1].dpair_counter])
	if not _opening_prompt_closed(sim):
		fail("the legacy opening line prompt survived the natural ceremony")
	for t in 2:
		var seen := {}
		for i in 6:
			var r := sim.entities[t * 6 + i].roster_idx
			if seen.has(r):
				fail("duplicate starting entity for roster %d" % r)
			seen[r] = true
	# a later flicker phase: controller 1 picks the displayed third line, the away prompt
	# stays open and its own controller is not touched
	sim = Sim.new()
	sim.set_teams(bos, det)
	sim.user1_team = 1
	sim.user2_team = 2
	sim.assign_users()
	Ceremonies.begin_anthem(sim, true)
	for i in 121:
		sim.step(8, 8, 0, 0)
	var offered: int = sim.lc_line[0]
	if offered != 3:
		fail("line picker did not reach the third line (%d)" % offered)
	sim.step(0x40, 8, 0x40, 0)
	if not sim.intro or sim.teams[0].current_line != offered or not sim.intro_pick_open[1]:
		fail("A must pick the displayed line and leave the other prompt open (intro %s home %d offered %d away open %s)" % [sim.intro, sim.teams[0].current_line, offered, sim.intro_pick_open[1]])
	ran = 0
	while sim.intro and ran < 12000:
		sim.step(8, 8, 0, 0)
		ran += 1
	# (other tests may have edited Boston's line table, so compare against the table the
	# match actually uses rather than the original roster record)
	var lt := Lines.line_table(sim.teams[0])
	var dressed_now := _dressed(sim, 0)
	var ok_line := sim.intro == false and sim.teams[0].current_line == offered \
		and sim.teams[1].current_line == 0
	for k in 3:
		var r := Entity.to_s8(lt[offered * 3 + k])
		if r >= 0 and not dressed_now.has(r):
			ok_line = false
	if not ok_line:
		fail("later line choice was not kept (intro %s home %d/%d away %d offered %d ran %d dressed %s)" % [sim.intro, sim.teams[0].current_line, offered, sim.teams[1].current_line, offered, ran, str(dressed_now)])
	# without a lock the away window closes when its goalie is done and defaults to line 1,
	# while the home prompt stays open through the away introductions
	sim = Sim.new()
	sim.set_teams(bos, det)
	sim.user1_team = 1
	sim.user2_team = 2
	sim.assign_users()
	Ceremonies.begin_anthem(sim, true)
	ran = 0
	while sim.intro and sim.intro_stage < 1 and ran < 4000:
		sim.step(8, 8, 0, 0)
		ran += 1
	if sim.intro_stage < 1 or sim.teams[1].line_change_ui or sim.teams[1].current_line != 0 \
			or not sim.teams[0].line_change_ui:
		fail("away default line or home prompt timing (stage %d away %d/%s home %s)" % [sim.intro_stage, sim.teams[1].current_line, sim.teams[1].line_change_ui, sim.teams[0].line_change_ui])
	for r in det.forwards[0]:
		if r > 0 and not sim.intro_lineups[1].has(r):
			fail("away default lineup %s" % str(sim.intro_lineups[1]))
	if not sim.intro_lineups[1].has(det.goalie_order[0]):
		fail("away default goalie %s" % str(sim.intro_lineups[1]))
	ran = 0
	while sim.intro and sim.intro_stage < 7 and ran < 8000:
		sim.step(8, 8, 0, 0)
		ran += 1
	if sim.intro_stage < 7 or sim.teams[0].line_change_ui or sim.teams[0].current_line != 0:
		fail("home default line (stage %d line %d ui %s)" % [sim.intro_stage, sim.teams[0].current_line, sim.teams[0].line_change_ui])
	# Off, Auto and On without a controller never open a prompt; Line Off is what disables them
	for mode in 3:
		sim = Sim.new()
		sim.set_teams(bos, det)
		sim.user1_team = 1
		sim.user2_team = 2
		sim.assign_users()
		if mode == 0:
			sim.opt_line_changes = false
		elif mode == 1:
			sim.opt_line_changes = true
			sim.opt_line_auto = true
		else:
			sim.user1_team = 0
			sim.user2_team = 0
			sim.assign_users()
		Ceremonies.begin_anthem(sim, true)
		if sim.intro_pick_open[0] or sim.intro_pick_open[1] or sim.teams[0].line_change_ui or sim.teams[1].line_change_ui:
			fail("line prompt opened in mode %d" % mode)
	# skipping the ceremony keeps a locked line and uses line 1 for the other team
	sim = Sim.new()
	sim.set_teams(bos, det)
	sim.user1_team = 1
	sim.user2_team = 2
	sim.assign_users()
	Ceremonies.begin_anthem(sim, true)
	sim.step(8, 8, 0, 0)
	sim.lc_line[0] = 2
	# a controller that reports A together with another button still only selects: A never
	# ends the ceremony.  C (0x20) then skips it.
	sim.step(0x50, 8, 0x50, 0)
	if not sim.intro:
		fail("A with another button ended the lineup ceremony")
	sim.step(8, 8, 0x20, 0)
	if sim.intro or sim.lineup_intro or sim.teams[0].current_line != 2 or sim.teams[1].current_line != 0 \
			or sim.teams[0].dpair_counter != 1:
		fail("skip should keep the locked line and pair (intro %s home %d/%d away %d)" % [sim.intro, sim.teams[0].current_line, sim.teams[0].dpair_counter, sim.teams[1].current_line])
	if not _opening_prompt_closed(sim):
		fail("C skip left the legacy opening line prompt open")
	# B is the other skip button; both must work without the ceremony's A selection
	sim = Sim.new()
	sim.set_teams(bos, det)
	sim.user1_team = 1
	sim.user2_team = 2
	sim.assign_users()
	Ceremonies.begin_anthem(sim, true)
	sim.step(8, 8, 0x10, 0)
	if sim.intro or sim.lineup_intro:
		fail("B did not skip the lineup ceremony")
	if not _opening_prompt_closed(sim):
		fail("B skip left the legacy opening line prompt open")
	print("lineup intro: %d steps, home line %d, away line %d" % [ran, sim.teams[0].current_line, sim.teams[1].current_line])

## the current line table can have been rebuilt by earlier tests (a game misconduct replaces a
## player in it); check the anthem's own team tables instead of the original team info
func _line_is_dressed_at(sim: Sim, t: int, line: int, pair: int) -> bool:
	var lt := Lines.line_table(sim.teams[t])
	var dressed := _dressed(sim, t)
	if not dressed.has(Entity.to_s8(lt[36])):
		return false
	for i in 2:
		var d := Entity.to_s8(lt[12 + pair * 2 + i])
		if d > 0 and not dressed.has(d):
			return false
	for i in 3:
		var f := Entity.to_s8(lt[line * 3 + i])
		if f > 0 and not dressed.has(f):
			return false
	return true

func _line_is_dressed(sim: Sim, t: int, info: Database.TeamInfo, line: int, pair: int) -> bool:
	var dressed := _dressed(sim, t)
	if pair < 0 or pair >= info.defense.size() or not dressed.has(info.goalie_order[0]) \
			or not dressed.has(info.defense[pair][0]) or not dressed.has(info.defense[pair][1]):
		return false
	for r in info.forwards[line]:
		if r > 0 and not dressed.has(r):
			return false
	return true

func _opening_prompt_closed(sim: Sim) -> bool:
	for t in 2:
		if sim.teams[t].line_change_ui or sim.lc_show[t] != 0 or sim.intro_pick_open[t]:
			return false
		for i in 6:
			if (sim.entities[t * 6 + i].flags2 & Entity.F2_LINE_CHANGE) != 0:
				return false
	return true

func _dressed(sim: Sim, t: int) -> Array:
	var out := []
	for i in 6:
		var e := sim.entities[t * 6 + i]
		if e.line_slot >= 0:
			out.append(e.roster_idx)
	out.sort()
	return out

## the instant replay: a frame every second step into the 300 frame ring, the newest frame
## matches the simulation, seeking stops at both ends, sounds come back when playing forward
func replay_tests(bos: Database.TeamInfo, det: Database.TeamInfo) -> void:
	var sim := Sim.new()
	sim.set_teams(bos, det)
	run_until_play(sim, 2400)
	var r := sim.replay
	# (the ring filled up during the line change prompt of the opening faceoff)
	r.reset()
	var before := r.frame_count()
	for i in 40:
		sim.step(8, 8, 0, 0)
	if sim.play_stopped:
		print("replay test: the play stopped early")
	var grown := r.frame_count() - before
	if grown < 15 or grown > 21:
		fail("replay: %d frames for 40 steps" % grown)
	if r.half != 0:
		sim.step(8, 8, 0, 0)      # the frame is written on every second step
	var f := r.decode(r.buffer_start())
	for i in 17:
		var e: Entity = sim.entities[i]
		var g: ReplayFrame.Sprite = f.entities[i]
		if g.xi != e.xi or g.yi != e.yi or g.frame != (e.frame if e.frame >= 0 else -1):
			fail("replay frame of entity %d: %d,%d frame %d, sim %d,%d frame %d" % [i, g.xi, g.yi, g.frame, e.xi, e.yi, e.frame])
			break
	if f.camera_y != sim.camera_y or f.user1_slot != sim.user1_slot or f.entities[3].number != sim.entities[3].number:
		fail("replay frame header: camera %d user %d" % [f.camera_y, f.user1_slot])
	# a sound effect is recorded and played again when the replay runs forward
	sim.play_sfx(0x9c)
	sim.step(8, 8, 0, 0)
	sim.step(8, 8, 0, 0)
	r.begin_playback()
	sim.sfx_queue.clear()
	var n := 0
	while r.seek(1, true, sim) != -1 and n < 400:
		n += 1
	if not sim.sfx_queue.has(0x9c):
		fail("replay: the goal horn was not replayed (%s)" % str(sim.sfx_queue))
	if r.seek(-1000, false, sim) != -1 or r.read != 0:
		fail("replay: seeking back stops at the oldest frame (%d)" % r.read)
	# VCR: play advances 0.3 frames per tick, rewind four times as fast
	r.press(Replay.B_PLAY, 10)
	if r.advance(10) != 3:
		fail("replay speed")
	# the ring wraps after 300 frames
	for i in 700:
		sim.step(8, 8, 0, 0)
	if not r.wrapped and sim.play_stopped == false:
		fail("replay: the ring did not wrap")
	if r.wrapped and r.frame_count() != Replay.FRAMES:
		fail("replay: %d frames in a full ring" % r.frame_count())
	print("replay: %d frames, wrapped %s" % [r.frame_count(), r.wrapped])

## the crowd figures: idle at the start, distinct spots, sequences of F000_149 frames, the bench
## cheers a goal
func crowd_tests(bos: Database.TeamInfo, det: Database.TeamInfo) -> void:
	var sim := Sim.new()
	sim.set_teams(bos, det)
	for r: Crowd.Record in sim.crowd:
		if r.id != -1 or r.timer < 60 or r.timer > 99:
			fail("crowd record at the start: id %d timer %d" % [r.id, r.timer])
			break
	for i in 300:
		sim.step(8, 8, 0, 0)
	var seen := {}
	var active := 0
	for i in 18:
		var r: Crowd.Record = sim.crowd[i]
		if r.id < 0:
			continue
		active += 1
		if seen.has(r.id):
			fail("crowd spot %d used twice" % r.id)
		seen[r.id] = true
		if r.frame != Crowd.frame_of(r.id, r.counter) or r.frame < 0 or r.frame > 104:
			fail("crowd frame %d of spot %d counter %d" % [r.frame, r.id, r.counter])
	if active < 5:
		fail("only %d crowd figures after 300 steps" % active)
	Crowd.bench_cheer(sim, 1)
	var bench: Crowd.Record = sim.crowd[Crowd.AWAY_BENCH]
	if bench.id != 0x88 or bench.y != Tables.bench_y[1]:
		fail("away bench cheer: spot %d at y %d" % [bench.id, bench.y])
	print("crowd: %d figures after 300 steps" % active)

## the announcer: XBRUCE2.VIV clips (4 bit delta coded and byte pair packed, both 11025 Hz) and the sentences
func speech_tests(bos: Database.TeamInfo, det: Database.TeamInfo, gf: Node) -> void:
	var viv := Viv.parse(gf.read_raw("xbruce2.viv"))
	if viv == null or viv.count != 344 or viv.entries.size() != 336:
		fail("XBRUCE2.VIV index")
		return
	var raw := viv.samples("goalnum.cor")
	var packed := viv.samples("la.rnk")
	if raw.is_empty() or raw[1] != 11025 or raw[0].size() != 16384:
		fail("delta coded speech clip")
	else:
		# decoded, the clip never wraps the accumulator (as 8 bit PCM it would be noise)
		var lo := 0
		var hi := 0
		for b in raw[0]:
			var v: int = b - 256 if b >= 128 else b
			lo = mini(lo, v)
			hi = maxi(hi, v)
		if lo < -120 or hi > 120:
			fail("delta coded speech clip range %d..%d" % [lo, hi])
	if packed.is_empty() or packed[1] != 11025 or packed[0].size() != 23768 or packed[0][11] != 0xff:
		fail("packed speech clip: %s" % str(packed[0].size() if not packed.is_empty() else -1))
	# every clip a sentence can name exists in the bank
	var sentences := [
		Speech.goal("BOS", 12, [77, 8]),
		Speech.penalty("DET", 19, 2, Rules.INF_HOOKING, 12, 5, true, 1, true),
		Speech.penalty("DET", 5, -1, Rules.INF_ABUSE_OF_OFFICIAL, 0, 30, false, 2, true),
		Speech.penalty_shot("BOS", 12, 1, 0),
		Speech.star(1, "BOS", 77),
		Speech.one_minute(),
		Speech.player_number(12),
		Speech.player_number(99),
		Speech.game_intro("BOS", "DET"),
		Speech.game_intro("ASE", "ASW", "NYR"),
		Speech.highlight_intro("MTL", "TOR"),
		Speech.playoff_game_intro("BOS", "MTL", 3, 1, 1),
		Speech.playoff_game_intro("CHI", "DET", 7, 2, 3),
		Speech.playoff_game_intro("NYR", "VAN", 7, 3, 3),
		Speech.series_result("NYR", 7, 3, 3, true, true),
		Speech.series_result("PIT", 4, 1, 2, false, false),
		PackedStringArray([Speech.period_score(1, false, false), Speech.period_score(3, false, false),
			Speech.period_score(2, true, false), Speech.period_score(0, true, false), Speech.period_score(0, false, true),
			"elsenhl.int", "nhl.int", "lineups.int", "goodnite.int"]),
	]
	for snt: PackedStringArray in sentences:
		for c in snt:
			# (say_series_result's "gamenum.bar" is not in the bank: the original skips it too)
			if not viv.has(c) and c != "gamenum.bar":
				fail("speech clip %s is not in the bank" % c)
	# every jersey number the lineup ceremony can announce
	for n in range(1, 100):
		if not viv.has(Speech._num(n)):
			fail("jersey number clip %s is not in the bank" % Speech._num(n))
	var rounds := []
	for conf in [1, 2, 3]:
		for round in [1, 2, 3]:
			rounds.append(Speech.playoff_round(conf, round, round != 2))
	if str(rounds) != str(["eastquau.bar", "eastsemd.bar", "eastfinu.bar", "westquau.bar", "westsemd.bar", "westfinu.bar",
			"stanleyu.bar", "stanleyd.bar", "stanleyu.bar"]) or Speech.playoff_round(1, 4, true) != "" \
			or Speech.playoff_round(0, 1, true) != "":
		fail("play-off round clips: %s" % str(rounds))
	# unk_c5581: Boston and Buffalo in the east, Calgary and Chicago in the west
	if Speech.playoff_conference(0, 1) != 1 or Speech.playoff_conference(2, 3) != 2 or Speech.playoff_conference(0, 2) != 3 \
			or Speech.playoff_game_round(0x444) != 1 or Speech.playoff_game_round(0x47c) != 2 or Speech.playoff_game_round(0x4a6) != 3:
		fail("play-off conference and round of the announcer")
	if str(Speech.series_result("NYR", 7, 3, 3, true, true)) != str(PackedStringArray(["overtime.bar", "NYR.awa", "havewon.bar", "stanleyd.bar"])):
		fail("series result: %s" % str(Speech.series_result("NYR", 7, 3, 3, true, true)))
	for t in 28:
		var a: String = Tables.team_abbrev[t]
		if not viv.has(a + ".tea") or not viv.has(a + ".frm"):
			fail("team clips of " + a)
	for idx in Speech.PENALTY_CLIPS.size():
		var n: String = Speech.PENALTY_CLIPS[idx]
		if n != "" and n != "penshot" and not viv.has(n + ".pen"):
			fail("penalty clip " + n)
	if str(Speech.time(0, 1)) != str(PackedStringArray(["at.cor", "pause.cor", "1second.cor"])) \
			or str(Speech.time(12, 5)) != str(PackedStringArray(["at.cor", "pause.cor", "12.num", "05.num"])):
		fail("time of the period: %s / %s" % [Speech.time(0, 1), Speech.time(12, 5)])
	# a goal is announced once the panel is up
	var sim := Sim.new()
	sim.set_teams(bos, det)
	run_until_play(sim, 1200)
	sim.announcer_queue.clear()
	InfoPanel.announce_goal(sim, 0, 3, 10, -1)
	sim.play_stopped = true
	sim.panel = 0xf0
	sim.referee.set_state(Entity.State.REF_PICKUP)
	AIOfficials.ref_pickup(sim, sim.referee)
	if sim.announcer_queue.size() != 1 or sim.announcer_queue[0][0] != "BOS.tea" or not sim.goal_call.is_empty():
		fail("goal sentence: %s" % str(sim.announcer_queue))
	else:
		print("speech: ", " ".join(sim.announcer_queue[0]))

## the music: the patch bank, the KMS songs, the sequencer, the FM driver and chip, the cues
func audio_tests(gf: Node, snd: Sounds) -> void:
	# the menu recordings: packed 8SVX bodies, two samples per byte (fibdelta_decode)
	var pause := Sounds.load_sample(gf.read_raw("pause.iff"))
	if pause == null or pause.data.size() != 70656 or pause.mix_rate != 22050 or pause.loop_mode != AudioStreamWAV.LOOP_DISABLED:
		fail("PAUSE.IFF: %s" % str([pause.data.size(), pause.mix_rate] if pause != null else null))
	elif Array(pause.data.slice(30000, 30006)) != [47, 39, 44, 42, 21, 0]:
		fail("PAUSE.IFF samples: %s" % str(Array(pause.data.slice(30000, 30006))))
	var desk := Sounds.load_sample(gf.read_raw("maindesk.iff"))
	if desk == null or desk.data.size() != 624640 or desk.loop_mode != AudioStreamWAV.LOOP_FORWARD or desk.loop_begin != 24960 or desk.loop_end != 624639:
		fail("MAINDESK.IFF loop")
	elif Array(desk.data.slice(30000, 30006)) != [8, 251, 253, 245, 232, 240]:
		fail("MAINDESK.IFF samples")
	var bank := FmBank.load_bank(gf.read_raw("pcff001.pat"), [gf.read_raw("pcff000.tim")])
	if bank == null or bank.timbres.size() != 144:
		fail("FM timbres: %d" % (bank.timbres.size() if bank != null else -1))
		return
	var organ := bank.record(0x0b)
	if organ.is_empty() or organ[0] != 0 or organ[1] != 0x65 or organ[7] != 0xf4 or bank.timbre(0x65).size() != 80:
		fail("program 0x0b patch")
	if not bank.record(0x90).is_empty() or bank.record(0xab)[0] != 0 or bank.record(0x9c)[0] != 1:
		fail("effect patch types")
	# the driver's frequencies: note 60 = F-number 86 in block 5
	if FmDriver.note_freq(60, 0) != (86 | 5 << 10) or FmDriver.note_freq(39, 0) != (102 | 3 << 10) or FmDriver.note_freq(60, 12) != (171 | 5 << 10):
		fail("note frequencies")
	# every song of the tables parses (CGY2 is listed but not on the disks)
	var missing := []
	for n in Tables.music_songs:
		var k := Kms.parse(gf.read_raw(n + ".kms"), gf.read_raw(n + ".cfg"), n)
		if k == null or k.tracks.is_empty():
			missing.append(n)
	if missing != ["CGY2"]:
		fail("songs: " + str(missing))
	var bos1 := Kms.parse(gf.read_raw("bos1.kms"), gf.read_raw("bos1.cfg"), "BOS1")
	if bos1.tempo != 96 or bos1.tracks.size() != 2 or bos1.tracks[0][4] != "left" or bos1.tracks[1][1] != 4 or absf(bos1.duration() - 18.26) > 0.01:
		fail("BOS1: %s %s" % [bos1.tempo, bos1.tracks])
	# the sequencer: program 0x0b on channel 1, the first note 27 + 24 on the organ with its
	# transpose of -12 (driver note 39: F-number 102 in block 3) and fine tune of -1
	var mp := MusicPlayer.new()
	mp.setup(bank, func(n: String) -> PackedByteArray: return gf.read_raw(n), snd.programs)
	if not mp.play_song("BOS1"):
		fail("BOS1 does not start")
	# the first step comes after 3 timer ticks (128 a tick towards 32000 / 96)
	var v0: FmDriver.Voice = null
	var ticks := 0
	while v0 == null and ticks < 6:
		mp.driver.tick()
		mp.seq.tick()
		ticks += 1
		for v: FmDriver.Voice in mp.driver.voices:
			if v.allocated and v.channel == 1:
				v0 = v
	if ticks != 3:
		fail("BOS1 starts after %d ticks" % ticks)
	if v0 == null or v0.note != 51 or v0.program != 0x0b or v0.base_note != 39 or v0.freq != FmDriver.note_freq(39, 0) - 1:
		fail("BOS1 first note: %s" % (str([v0.note, v0.program, v0.base_note, v0.freq]) if v0 != null else "none"))
	var s := mp.render(int(MusicPlayer.RATE * 2))
	var peak := 0.0
	var energy := 0.0
	for x in s:
		peak = maxf(peak, absf(x))
		energy += x * x
	var rms := sqrt(energy / s.size())
	if rms < 0.01 or peak >= 1.0:
		fail("BOS1 level: rms %.3f peak %.3f" % [rms, peak])
	# the drum kit: channel 9 note 36 plays patch 0x80, the FM kick (timbre 0x83, transpose -48)
	# whose envelope drives the note offset: it starts 48 semitones up and falls 3 a tick
	mp.stop_all()
	mp.driver.midi(0x99, 36, 0x7f)
	var kick: FmDriver.Voice = null
	for v: FmDriver.Voice in mp.driver.voices:
		if v.allocated and v.channel == 9:
			kick = v
	if kick == null or kick.program != 0x80 or kick.base_note != 12:
		fail("kick drum voice")
	else:
		mp.driver.tick()
		var n1 := kick.cur_note
		mp.driver.tick()
		if n1 != 60 or kick.cur_note != 57:
			fail("kick drum sweep %d %d" % [n1, kick.cur_note])
	mp.stop_all()
	# FM effects: the puck drop is an FM instrument (0xab, timbre 0x5c, 6 ticks)
	if not mp.has_effect(0xab) or mp.has_effect(0x9c) or mp.has_effect(0x90):
		fail("FM effect ids")
	mp.play_effect(0xab)
	mp.driver.tick()
	var drop := false
	for v: FmDriver.Voice in mp.driver.voices:
		if v.allocated and v.channel == 9 and v.program == 0xab:
			drop = v.key
	if not drop:
		fail("puck drop voice")
	for i in 7:
		mp.seq.tick()
		mp.driver.tick()
	for v: FmDriver.Voice in mp.driver.voices:
		if v.allocated and v.program == 0xab and v.key:
			fail("puck drop note did not end")
	# SBROCKU: the stomp is the digital sample of program 0x7c played by the DAC driver
	mp.stop_all()
	mp.play_song("SBROCKU")
	var s2 := mp.render(int(MusicPlayer.RATE * 3))
	var e2 := 0.0
	for x in s2:
		e2 += x * x
	if sqrt(e2 / s2.size()) < 0.01:
		fail("SBROCKU is silent")
	mp.free()
	# the cues of a Boston home game: the team's songs, three random ones, the US anthem
	var cues := MusicCues.new(func(n: String) -> bool: return gf.has(n + ".kms"))
	cues.setup(0)
	if cues.team_songs != ["BOS2", "BOS1", "BOS3", "", "PITTS2", "BOS2"] or cues.song_for(1) != "BOS1" or cues.song_for(10) != "USA" \
			or cues.song_for(9) != "SBROCKU" or cues.song_for(11) != "ROCKDITI":
		fail("Boston cues " + str(cues.team_songs))
	var pool_names := []
	for i in Tables.music_pool:
		pool_names.append(Tables.music_songs[i])
	for k in 3:
		var r: String = cues.random_songs[k]
		if not pool_names.has(r) or cues.team_songs.has(r) or cues.random_songs.count(r) != 1:
			fail("random song " + r)
	if not cues.random_songs.has(cues.song_for(3)):
		fail("cue 3 of Boston is a random song")
	cues.setup(9)
	if cues.anthem != "CANADA" or cues.song_for(5) != "MON1":
		fail("Montreal cues")
	# the simulation's cues: the power play (team +0x36 skaters), the puck drop stops the song,
	# a home goal without the announcer plays cue 3
	var sim := Sim.new()
	sim.teams[0].skaters_on_ice = 6
	sim.teams[1].skaters_on_ice = 5
	Rules.update_power_play(sim)
	Rules.update_power_play(sim)
	if not sim.power_play or sim.power_play_team != 0 or sim.teams[0].power_plays != 1 or sim.teams[1].power_plays != 0:
		fail("power play")
	sim.teams[1].skaters_on_ice = 6
	Rules.update_power_play(sim)
	if sim.power_play:
		fail("power play over")
	sim.music_queue.clear()
	Rules.faceoff_resolve(sim)
	if sim.music_queue != [-1]:
		fail("puck drop music " + str(sim.music_queue))
