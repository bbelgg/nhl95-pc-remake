extends "res://tests/TestSuite.gd"
## PaletteTests: split out of the former single-file tests/run_tests.gd.
## The runner (tests/run_tests.gd) calls the entry points in the original order.

func _palette_source_rgb(rec: PackedByteArray, source: int) -> Array:
	var dest := int(rec[0xc0 + source])
	if dest < 0x80 or dest >= 0xc0:
		return []
	return _palette_rgb(rec, dest - 0x80)

## independent jersey palettes: all four Home/Away combinations pick the full
## selected record (colours and complete remap) for each gameplay side, across
## the original and generated roster sets
func _jersey_remap(rec: PackedByteArray, away_slot: bool) -> PackedByteArray:
	var r := rec.slice(0xc0, 0x1c0)
	if away_slot:
		for i in range(0x90, 0x100):
			r[i] = (r[i] + 0x40) & 0xff
	return r

func _jersey_colors_match(pal: GamePalette, rec: PackedByteArray, base: int) -> bool:
	# the last five entries (0xfb..0xff) are the rink palette's fixed colours,
	# as in the original loader; the away block ends with them at i=59
	var n := 59 if base == 0xc0 else 64
	for i in n:
		var c := Color.from_rgba8(rec[i * 3] * 255 / 63, rec[i * 3 + 1] * 255 / 63, rec[i * 3 + 2] * 255 / 63)
		if pal.colors[base + i] != c:
			return false
	return true

func _jersey_record(recs: PackedByteArray, idx: int) -> PackedByteArray:
	return recs.slice(idx * RosterSets.PALETTE_RECORD, (idx + 1) * RosterSets.PALETTE_RECORD)

## The records of the packs come after those of the original game, which stay as they are: a team's own one as
## the pack has it, that of a club of the original game from the game files, with the sides changed over if the pack
## says so. A season in which white was worn at home has the original record itself.
func pack_palette_tests() -> void:
	var rec := RosterSets.PALETTE_RECORD
	var gf := RosterSets._game_files()
	var hp: PackedByteArray = gf.read_raw("homepals.bin")
	var ap: PackedByteArray = gf.read_raw("awaypals.bin")
	if RosterSets.palette_files(hp, ap, false) != [hp, ap]:
		fail("pack palettes: NHL 94-95 has other colours")
	var files := RosterSets.palette_files(hp, ap, true)
	if files[0].slice(0, 28 * rec) != hp.slice(0, 28 * rec) or files[1].slice(0, 28 * rec) != ap.slice(0, 28 * rec):
		fail("pack palettes: the original records changed")
	var at := RosterPacks.FIRST_PALETTE
	for pack: RosterPacks.Pack in RosterPacks.all().values():
		var own := 0
		for t in pack.teams.size():
			var team: Dictionary = pack.teams[t]
			var home: PackedByteArray = pack.data["HOME"].slice(own * rec, (own + 1) * rec)
			var away: PackedByteArray = pack.data["AWAY"].slice(own * rec, (own + 1) * rec)
			if team.original >= 0 and not team.swap:
				if RosterSets.appearance(t, pack.number) != [team.original, team.original]:
					fail("pack palettes: %s of %s looks like %s, not as in NHL 94-95" % [team.code, pack.id, RosterSets.appearance(t, pack.number)])
				continue
			if team.original >= 0:
				home = ap.slice(team.original * rec, (team.original + 1) * rec)
				away = hp.slice(team.original * rec, (team.original + 1) * rec)
			else:
				own += 1
			if RosterSets.appearance(t, pack.number) != [team.original, at]:
				fail("pack palettes: %s of %s looks like %s" % [team.code, pack.id, RosterSets.appearance(t, pack.number)])
			if files[0].slice(at * rec, (at + 1) * rec) != home or files[1].slice(at * rec, (at + 1) * rec) != away:
				fail("pack palettes: the colours of %s of %s" % [team.code, pack.id])
			if JerseyText.record_for(t, pack.number, Sim.JERSEY_HOME) != home or JerseyText.record_for(t, pack.number, Sim.JERSEY_AWAY) != away:
				fail("pack palettes: the menus' colours of %s of %s" % [team.code, pack.id])
			if GamePalette.build(gf.read_raw("rinkpal.qfs"), files[0], files[1], at, at) == null:
				fail("pack palettes: no match in the colours of %s of %s" % [team.code, pack.id])
			at += 1
	if files[0].size() != at * rec or files[1].size() != at * rec:
		fail("pack palettes: %d and %d bytes for %d records" % [files[0].size(), files[1].size(), at])
	print("pack palettes: own colours, clubs of the original game with the sides changed over")

func jersey_palette_tests() -> void:
	var rink := FileAccess.get_file_as_bytes("res://assets/original_gamefiles/RINKPAL.QFS")
	var base_h := FileAccess.get_file_as_bytes("res://assets/original_gamefiles/HOMEPALS.BIN")
	var base_a := FileAccess.get_file_as_bytes("res://assets/original_gamefiles/AWAYPALS.BIN")
	var cases := [
		[RosterSets.ORIGINAL, 5],
		[NHL_26_27, 28],
		[INTERNATIONAL_2627, 0],
		[SM_LIIGA, 13],
		[SM_LIIGA_2627, 16],
	]
	for entry in cases:
		var set_index := int(entry[0])
		var team := int(entry[1])
		var hrecs := base_h
		var arecs := base_a
		if RosterSets.is_generated_index(set_index):
			var files := RosterSets.palette_files(base_h, base_a, true)
			hrecs = files[0]
			arecs = files[1]
		var idx := RosterSets.palette_index(team, set_index)
		var home_rec := _jersey_record(hrecs, idx)
		var away_rec := _jersey_record(arecs, idx)
		for combo in [[Sim.JERSEY_HOME, Sim.JERSEY_AWAY], [Sim.JERSEY_HOME, Sim.JERSEY_HOME],
				[Sim.JERSEY_AWAY, Sim.JERSEY_AWAY], [Sim.JERSEY_AWAY, Sim.JERSEY_HOME]]:
			var hj := int(combo[0])
			var aj := int(combo[1])
			var pal := GamePalette.build(rink, hrecs, arecs, idx, idx, hj, aj)
			if pal == null:
				fail("jersey palette null set %d combo %s" % [set_index, str(combo)])
				return
			var want_h := away_rec if hj == Sim.JERSEY_AWAY else home_rec
			var want_a := home_rec if aj == Sim.JERSEY_HOME else away_rec
			if not _jersey_colors_match(pal, want_h, 0x80) \
					or not _jersey_colors_match(pal, want_a, 0xc0):
				fail("jersey colours wrong set %d combo %s" % [set_index, str(combo)])
				return
			if pal.remap[0] != _jersey_remap(want_h, false) \
					or pal.remap[1] != _jersey_remap(want_a, true):
				fail("jersey complete remap wrong set %d combo %s" % [set_index, str(combo)])
				return
			# default behaviour still reads exactly the historical records
			if hj == Sim.JERSEY_HOME and aj == Sim.JERSEY_AWAY \
					and (pal.remap[0] != _jersey_remap(home_rec, false) \
						or pal.remap[1] != _jersey_remap(away_rec, true)):
				fail("default jersey records changed set %d" % set_index)
				return
	print("jersey palettes: four independent combinations, complete records, all sets ok")

## The Jersey selector rows read the body colour from source 0xa5 through each
## record's own remap, for every roster set and both jersey choices.
func jersey_text_tests() -> void:
	var cases := [
		[RosterSets.ORIGINAL, 5],
		[NHL_26_27, 28],
		[INTERNATIONAL_2627, 0],
		[SM_LIIGA, 13],
		[SM_LIIGA_2627, 16],
	]
	for entry in cases:
		var set_index := int(entry[0])
		var team := int(entry[1])
		for jersey in [Sim.JERSEY_HOME, Sim.JERSEY_AWAY]:
			var rec: PackedByteArray = JerseyText.record_for(team, set_index, jersey)
			if rec.size() != RosterSets.PALETTE_RECORD:
				fail("jersey text record set %d jersey %d" % [set_index, jersey])
				return
			var want := _palette_source_rgb(rec, JerseyText.BODY_SOURCE)
			if want.is_empty():
				fail("jersey text source set %d jersey %d" % [set_index, jersey])
				return
			var got := JerseyText.body_color(rec)
			if got != Color.from_rgba8(want[0] * 255 / 63, want[1] * 255 / 63, want[2] * 255 / 63):
				fail("jersey text body set %d jersey %d" % [set_index, jersey])
				return
			if JerseyText.team_color(team, set_index, jersey) != got:
				fail("jersey text lookup set %d jersey %d" % [set_index, jersey])
				return
			if JerseyText.touches_fill(rec):
				fail("jersey text record claims scratch index set %d jersey %d" % [set_index, jersey])
				return
	var dac := JerseyText.dac_triple(Color.from_rgba8(255, 128, 0))
	if dac != PackedByteArray([63, 32, 0]):
		fail("jersey text dac %s" % str(dac))
		return
	var font: Vfn = Vfn.parse(FileAccess.get_file_as_bytes("res://assets/original_gamefiles/indus030.vfn"))
	if font != null:
		var scr := Screen8.new()
		scr.setfont(font)
		scr.clear(0)
		JerseyText.draw_outlined(scr, 10, 10, "Away", JerseyText.HOME_FILL_INDEX, JerseyText.BLACK)
		var indexed_fill := 0
		var indexed_outline := 0
		for y in 20:
			for x in 80:
				var i := scr.img.get_pixel(x, y).r8
				if i == JerseyText.HOME_FILL_INDEX:
					indexed_fill += 1
				elif i == JerseyText.BLACK and x > 9:
					indexed_outline += 1
		if indexed_fill == 0 or indexed_outline == 0:
			fail("jersey text indexed outline fill %d outline %d" % [indexed_fill, indexed_outline])
			return
	print("jersey text: body colour 0xa5, all sets, 8-neighbour outline ok")
