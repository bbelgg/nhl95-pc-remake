extends "res://tests/TestSuite.gd"
## A roster pack from one player's browser to the other's (net/PackShare.gd, rosters/PackParcel.gd), with stand-ins for the
## channel. tests/web/share.mjs does it with two browsers.

const SafeFile := preload("res://loaders/SafeFile.gd")
const ZipFile := preload("res://loaders/ZipFile.gd")
const SAMPLE := "res://maker/sample/harbor_league/"
const ID := "harbor_league"
const Front := preload("res://tests/suites/FrontScreenTests.gd")

## One end of a channel. As the engine's: what does not fit into the buffer of the one who receives is lost
class End extends RefCounted:
	const ROOM := 65535
	var other: End = null
	var write_mode := 0
	var state := WebRTCDataChannel.STATE_OPEN
	var lost := 0
	var most := 0                  # bytes that waited at once
	var _came := []
	var _waiting := 0
	var _was_text := false

	func get_ready_state() -> int:
		return state

	func poll() -> void:
		pass

	func close() -> void:
		state = WebRTCDataChannel.STATE_CLOSED

	func get_available_packet_count() -> int:
		return _came.size()

	func get_packet() -> PackedByteArray:
		var row: Array = _came.pop_front()
		_waiting -= row[0].size() + 5
		_was_text = row[1]
		return row[0]

	func was_string_packet() -> bool:
		return _was_text

	func put_packet(data: PackedByteArray) -> int:
		if other._waiting + data.size() + 5 > ROOM:
			other.lost += 1
			return OK
		other._came.append([data, write_mode == WebRTCDataChannel.WRITE_MODE_TEXT])
		other._waiting += data.size() + 5
		other.most = maxi(other.most, other._waiting)
		return OK

func _two() -> Array[PackShare]:
	var ends := [End.new(), End.new()]
	ends[0].other = ends[1]
	ends[1].other = ends[0]
	var out: Array[PackShare] = [PackShare.new(), PackShare.new()]
	for i in 2:
		out[i].channel = ends[i]
	return out

func _part(pair: Array[PackShare]) -> void:
	for share in pair:
		if share.channel != null:
			share.channel.other = null

func _copy(from: String, to: String) -> void:
	DirAccess.make_dir_recursive_absolute(to)
	for file in DirAccess.get_files_at(from):
		DirAccess.copy_absolute(from + file, to + file)
	for folder in DirAccess.get_directories_at(from):
		_copy(from + folder + "/", to + folder + "/")

func _store(path: String, data: PackedByteArray) -> void:
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_buffer(data)
	f.close()

## a picture that PNG cannot make small, as a photo
func _photo(wide: int, high: int, clear: bool, dice: RandomNumberGenerator) -> Image:
	var img := Image.create_empty(wide, high, false, Image.FORMAT_RGBA8 if clear else Image.FORMAT_RGB8)
	for y in high:
		for x in wide:
			var v := 0.5 + 0.3 * sin(x * 0.07) * cos(y * 0.05) + dice.randf() * 0.08
			img.set_pixel(x, y, Color(v, v * 0.8, v * 0.6, 1.0 if not clear or x > 20 else 0.0))
	return img

func _forget() -> void:
	DirAccess.remove_absolute(RosterPacks.removed_file)
	RosterPacks.refresh()

## the sample league as the player's own pack, with faces and a mask
func _pack() -> Dictionary:
	_copy(SAMPLE, PackInstall.home + ID + "/")
	var dir := PackInstall.home + ID + "/"
	var dice := RandomNumberGenerator.new()
	dice.seed = 7
	var faces := {}
	for i in 12:
		var who := "man-%d" % i if i else "isak-rosén"
		faces[who] = {"file": who + ".png", "photo": who + "-photo.png"}
		_store(dir + "faces/%s.png" % who, _photo(64, 64, true, dice).save_png_to_buffer())
		_store(dir + "faces/%s-photo.png" % who, _photo(130, 143, false, dice).save_png_to_buffer())
	_store(dir + "faces/man-1.webp", "not this one".to_utf8_buffer())
	_store(dir + "faces/faces.json", JSON.stringify({"version": 1, "faces": faces}).to_utf8_buffer())
	_store(dir + "masks/man-1.png", _photo(32, 32, false, dice).save_png_to_buffer())
	_store(dir + "masks/masks.json", JSON.stringify({"version": 1, "masks": {}}).to_utf8_buffer())
	for i in 4:                        # what cannot be made smaller, so that it takes several frames
		var noise := PackedByteArray()
		noise.resize(300 * 300 * 3)
		for k in range(0, noise.size(), 4):
			noise.encode_u32(k, dice.randi())
		_store(dir + "logos/NOISE%d.png" % i, Image.create_from_data(300, 300, false, Image.FORMAT_RGB8, noise).save_png_to_buffer())
	_store(dir + "notes.txt", "mine alone".to_utf8_buffer())
	RosterPacks.refresh()
	return faces

func _here() -> RosterPacks.Pack:
	for pack: RosterPacks.Pack in RosterPacks.all().values():
		if pack.id == ID:
			return pack
	return null

## frames of both pages until `over`, or until one of them has nothing to do any more
func _run(pair: Array[PackShare], over: Callable, most := 2000) -> bool:
	for i in most:
		if over.call():
			return true
		for share in pair:
			share.work()
	return over.call()

func pack_share_tests() -> void:
	async_ok = true
	async_deadline = Time.get_ticks_msec() + 60000
	var kept := RosterPacks.places
	RosterPacks.places = [PackInstall.home]
	_forget()
	_pack()
	_parcel()
	await _trip()
	await _not_to_have()
	await _broken()
	await _room()
	SafeFile.erase(ProjectSettings.globalize_path(PackInstall.home).trim_suffix("/"))
	RosterPacks.places = kept
	_forget()
	PackInstall.problem = ""
	PackInstall.last = {}
	async_ok = false
	print("pack sharing: a pack goes to the other player whole or not at all")

## the zip that it goes as
func _parcel() -> void:
	var dir := PackInstall.home + ID + "/"
	var parcel := PackParcel.new(dir)
	var bytes := PackedByteArray()
	while not parcel.over():
		var piece := parcel.more()
		if piece.is_empty():
			fail("parcel: a piece is missing")
			return
		bytes.append_array(piece)
	_store("user://parcel.zip", bytes)
	var theirs := ZIPReader.new()
	if theirs.open("user://parcel.zip") != OK or not "faces/isak-rosén.webp" in theirs.get_files() \
			or theirs.read_file("players.csv") != FileAccess.get_file_as_bytes(dir + "players.csv"):
		fail("parcel: another program cannot read it")
	theirs.close()
	DirAccess.remove_absolute("user://parcel.zip")
	var zip := ZipFile.new()
	if not zip.open(bytes) or zip.sizes.has("notes.txt") or zip.sizes.has("faces/man-1.png"):
		fail("parcel: %s" % [zip.sizes.keys()])
		return
	for name: String in zip.sizes:
		var data = zip.read(name)
		var from := dir + name
		if data == null:
			fail("parcel: %s is damaged" % name)
		elif name.ends_with(".webp"):
			var now := Image.new()
			var was := Image.new()
			if now.load_webp_from_buffer(data) != OK or was.load_png_from_buffer(FileAccess.get_file_as_bytes(from.get_basename() + ".png")) != OK \
					or now.get_size() != was.get_size() or (now.detect_alpha() == Image.ALPHA_NONE) != (was.detect_alpha() == Image.ALPHA_NONE):
				fail("parcel: %s is another picture" % name)
				continue
			now.convert(Image.FORMAT_RGBA8)
			was.convert(Image.FORMAT_RGBA8)
			var far: float = was.compute_image_metrics(now, false).root_mean_squared
			if far > (0.0 if name.begins_with("masks/") else 16.0):
				fail("parcel: %s is %.1f off" % [name, far])
		elif data != FileAccess.get_file_as_bytes(from):
			fail("parcel: %s is not as it was" % name)

func _trip() -> void:
	var digest := _here().digest
	var pair := _two()
	pair[0].offered = ID
	pair[1].ask(ID)
	var ways := [0.0]
	var coming := func() -> bool:
		if pair[1].through < ways[-1] and pair[1].state == "coming":
			fail("pack sharing: the bar goes back")
		ways.append(pair[1].through)
		return pair[1].state != "asked" and pair[1].through > 0.3
	if not _run(pair, coming) or pair[1].state != "coming" or pair[1].name != "Harbor League" or pair[1].version != 1:
		fail("pack sharing: it does not begin: %s %s %s" % [pair[1].state, pair[1].why, pair[1].name])
	# a match: the other one's page goes on for a while, this one does not
	for i in 300:
		pair[0].work()
	if pair[1].state != "coming":
		fail("pack sharing: something moved during a match")
	if not _run(pair, func() -> bool: return pair[1].state == "installing"):
		fail("pack sharing: it does not arrive: %s %s" % [pair[1].state, pair[1].why])
	if pair[1].channel.lost > 0 or not pair[0].giving.is_empty():
		fail("pack sharing: %d lost, %d bytes at once, giving %s" % [pair[1].channel.lost, pair[1].channel.most, pair[0].giving.keys()])
	# (on the other computer there was none)
	SafeFile.erase(ProjectSettings.globalize_path(PackInstall.home + ID))
	_forget()
	await _settled(pair[1])
	var pack := _here()
	if pair[1].state != "done" or pack == null or pack.digest != digest or PackInstall.last.before != -1 \
			or not FileAccess.file_exists(pack.dir + "faces/isak-rosén-photo.webp") or FileAccess.file_exists(pack.dir + "notes.txt"):
		fail("pack sharing: not installed: %s %s %s" % [pair[1].state, pair[1].why, PackInstall.detail])
	# and from here to the next one, whose own it replaces
	pair[1].offered = ID
	pair[0].ask(ID)
	_run(pair, func() -> bool: return pair[0].state == "installing")
	await _settled(pair[0])
	if pair[0].state != "done" or PackInstall.last.before != 1 or _here().digest != digest:
		fail("pack sharing: not passed on: %s %s" % [pair[0].state, pair[0].why])
	_part(pair)

func _settled(share: PackShare) -> void:
	var until := Time.get_ticks_msec() + 10000
	while share.state == "installing" and Time.get_ticks_msec() < until:
		await runner.process_frame

## what the other one does not give, or no longer, or the player does not want any more
func _not_to_have() -> void:
	var pair := _two()
	var ended := func() -> bool: return pair[1].state in ["failed", "done", "installing"]
	pair[1].ask(ID)
	if not _run(pair, ended) or pair[1].why != "gone":
		fail("pack sharing: given without being offered: %s %s" % [pair[1].state, pair[1].why])
	pair[0].offered = ID
	pair[1].ask("../" + ID)
	if not _run(pair, ended) or pair[1].why != "gone":
		fail("pack sharing: another ID: %s %s" % [pair[1].state, pair[1].why])
	var half := func() -> bool: return pair[1].through > 0.3
	pair[1].ask(ID)
	_run(pair, half)
	pair[0].offered = ""
	if not _run(pair, ended) or pair[1].why != "gone" or pair[1].came != 0 or not pair[0].giving.is_empty():
		fail("pack sharing: no longer offered: %s %s" % [pair[1].state, pair[1].why])
	pair[0].offered = ID
	pair[1].ask(ID)
	_run(pair, half)
	pair[1].stop()
	if pair[1].state != "" or pair[1].came != 0:
		fail("pack sharing: it cannot be stopped")
	pair[1].ask(ID)                    # at once: what was on its way is not taken for the new one
	pair[1].work()
	if pair[1].came != 0:
		fail("pack sharing: what was on its way is taken for the new one")
	if not _run(pair, ended) or pair[1].state != "installing":
		fail("pack sharing: not again after a stop: %s %s" % [pair[1].state, pair[1].why])
	await _settled(pair[1])
	if pair[1].state != "done":
		fail("pack sharing: after a stop: %s %s" % [pair[1].why, PackInstall.detail])
	if PackShare.can_give(RosterPacks.of(RosterSets.ORIGINAL)) or PackShare.can_give(null):
		fail("pack sharing: what is not the player's own can be given")
	_part(pair)

## a connection that breaks, and another page that sends nonsense
func _broken() -> void:
	var files := func() -> Array: return [DirAccess.get_directories_at(PackInstall.home), DirAccess.dir_exists_absolute(PackInstall._beside(".new")), PackInstall.last]
	var before: Array = files.call()
	var pair := _two()
	pair[0].offered = ID
	pair[1].ask(ID)
	_run(pair, func() -> bool: return pair[1].through > 0.5)
	_part(pair)
	for share in pair:
		share.cut()
	if pair[1].state != "failed" or pair[1].why != "connection" or pair[1].came != 0 or not pair[0].giving.is_empty() or files.call() != before:
		fail("pack sharing: a broken connection leaves %s %s %s" % [pair[1].state, pair[1].why, files.call()])
	pair[1].ask(ID)
	pair[1].work()
	if pair[1].state != "failed":
		fail("pack sharing: asked without a connection")
	pair = _two()
	var me := pair[1]
	var them: End = pair[0].channel
	var says := func(words: Array) -> String:
		me.stop()
		me.ask(ID)
		for word in words:
			them.write_mode = WebRTCDataChannel.WRITE_MODE_TEXT if word is String else WebRTCDataChannel.WRITE_MODE_BINARY
			them.put_packet(word.replace("N", str(me._n)).to_utf8_buffer() if word is String else word)
			me.work()
		return "%s %s" % [me.state, me.why]
	var begin := "{\"op\":\"pack\",\"n\":N,\"name\":\"X\",\"version\":1}"
	var piece := PackedByteArray([1, 2, 3, 4])
	for row in [[["[]", "{", "{\"op\":7,\"n\":N}", "{\"op\":\"end\",\"n\":N,\"bytes\":0}", piece], "asked "],
			[["{\"op\":\"pack\",\"n\":900}"], "asked "],
			[[begin, piece, "{\"op\":\"end\",\"n\":N,\"bytes\":5}"], "failed damaged"],
			[[begin, piece, "{\"op\":\"end\",\"n\":N,\"bytes\":\"4\"}"], "failed damaged"],
			[[begin, "{\"op\":\"at\",\"n\":N,\"percent\":1e300}", "{\"op\":\"at\",\"n\":N}", "{\"op\":\"no\",\"n\":N,\"why\":[]}"], "failed gone"]]:
		var got: String = says.call(row[0])
		if got != row[1]:
			fail("pack sharing: after %s: %s, not %s" % [row[0], got, row[1]])
	says.call([begin])
	me.came = PackInstall.MOST_BYTES - 3
	them.write_mode = WebRTCDataChannel.WRITE_MODE_BINARY
	them.put_packet(piece)
	me.work()
	if me.why != "big":
		fail("pack sharing: more than a pack may have: %s %s" % [me.state, me.why])
	says.call([begin, piece, "{\"op\":\"end\",\"n\":N,\"bytes\":4}"])
	await _settled(me)
	if me.state != "failed" or me.why != "file":
		fail("pack sharing: no zip at all: %s %s" % [me.state, me.why])
	# another pack than the one that the player said yes to
	_copy(SAMPLE, PackInstall.home + "other/")
	var info: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(SAMPLE + "pack.json"))
	_store(PackInstall.home + "other/pack.json", JSON.stringify(info.merged({"id": "other"}, true)).to_utf8_buffer())
	var parcel := PackParcel.new(PackInstall.home + "other/")
	var sent := [begin]
	var size := 0
	while not parcel.over():
		sent.append(parcel.more())
		size += sent[-1].size()
	says.call(sent + ["{\"op\":\"end\",\"n\":N,\"bytes\":%d}" % size])
	await _settled(me)
	if me.state != "failed" or me.why != "unfit" or PackInstall.detail != "it is another pack":
		fail("pack sharing: another pack: %s %s %s" % [me.state, me.why, PackInstall.detail])
	# words to the one who has it
	them = pair[1].channel
	them.write_mode = WebRTCDataChannel.WRITE_MODE_TEXT
	for word in ["{\"op\":\"got\",\"n\":1,\"bytes\":99}", "{\"op\":\"stop\"}", "{\"op\":\"get\"}", "{\"op\":\"get\",\"id\":[1],\"n\":\"x\"}"]:
		them.put_packet(word.to_utf8_buffer())
	pair[0].work()
	if not pair[0].giving.is_empty():
		fail("pack sharing: nonsense begins something")
	# asked many times in one frame: the pack's folder is read once, for the last of them
	for i in 500:
		them.put_packet(("{\"op\":\"get\",\"id\":\"%s\",\"n\":%d}" % [ID, 1000 + i]).to_utf8_buffer())
	pair[0].offered = ID
	pair[0].work()
	var begun: int = them._came.filter(func(row: Array) -> bool: return row[1] and "\"pack\"" in row[0].get_string_from_utf8()).size()
	if begun != 1 or pair[0].giving.get("n") != 1499:
		fail("pack sharing: 500 words begin it %d times" % begun)
	_part(pair)
	# nothing that waits at once may be more than the engine's buffer holds, with what it adds to each
	if PackShare.WINDOW + PackShare.PIECE + 2048 > End.ROOM or ProjectSettings.get_setting("network/limits/webrtc/max_channel_in_buffer_kb", 64) != 64:
		fail("pack sharing: more on its way than the engine's 64 KB, which must stay as they are")

func _shown(o: OnlineScreen, action: String) -> String:
	for row in o.rows():
		if row.action == action:
			return "%s%s: %s" % ["" if row.enabled else "grey ", row.label, row.value]
	return ""

func _go(o: OnlineScreen, action: String) -> void:
	for i in o.rows().size():
		if o.rows()[i].action == action:
			o.point(i)

func _is(what: String, got: String, wanted: String) -> void:
	if got != wanted:
		fail("pack in a room, %s: \"%s\", not \"%s\"" % [what, got, wanted])

## the room's rows: both pages are on this computer, so what the other one offers is changed here to be new
func _room() -> void:
	var caps := {"home": 1, "away": 2, "set_home": 0, "set_away": 0, "period_length": 60}
	var links := [Front._FakeCodes.new(), Front._FakeCodes.new()]
	links[0].other = links[1]
	links[1].other = links[0]
	var ends := [End.new(), End.new()]
	ends[0].other = ends[1]
	ends[1].other = ends[0]
	var path := "user://test_pack_room.cfg"
	DirAccess.remove_absolute(path)
	var pages: Array[OnlineScreen] = []
	for k in 2:
		links[k].packs.channel = ends[k]
		var room := CodeRoom.new(links[k], k == 0, ["Ann", "Bob"][k], caps)
		pages.append(OnlineScreen.new("", room.display_name, room._choice, room))
		pages[k].name_path = path
	var ann := pages[0]
	var bob := pages[1]
	var share: PackShare = links[1].packs
	var both := func(times := 4) -> void:
		for i in times:
			for page in pages:
				page.poll()
	both.call()
	_is("NHL 94-95", _shown(ann, "give") + _shown(bob, "get"), "")
	ann.mine = {"set": _here().number, "team": 0, "jersey": 0}
	both.call()
	_is("the owner", _shown(ann, "give"), "My pack: my friend can get it: On")
	_is("one that is here", _shown(bob, "get"), "")
	_is("what is told", "%s %s %d %s" % [share.there.id, share.there.name, share.there.version, share.there.digest == _here().digest], "harbor_league Harbor League 1 true")
	var said := share.there.duplicate()
	share.there = said.merged({"id": "moon_league", "name": "Moon League", "version": 3, "digest": "0123456789abcdef", "bytes": 7400000}, true)
	_is("a new one", _shown(bob, "get"), "Get Moon League from Ann: version 3, 7 MB")
	_go(bob, "get")
	if not "You keep it" in bob._told():
		fail("pack in a room: %s" % bob._told())
	share.there = said.merged({"version": 0}, true)
	_is("an older one with the same players", _shown(bob, "get"), "")
	share.there = said.merged({"digest": "0123456789abcdef"}, true)
	_go(bob, "get")
	if not "takes the place of your Harbor League, version 1" in bob._told():
		fail("pack in a room: nothing is said of the one that goes: %s" % bob._told())
	# Get, stop, and get it again
	bob.confirm()
	_is("asked", _shown(bob, "get"), "Getting Harbor League: Waiting")
	both.call(2)
	if share.state != "coming" or not "Sending" in _shown(ann, "give") or not "Press again" in bob._told():
		fail("pack in a room: %s, %s, %s" % [_shown(bob, "get"), _shown(ann, "give"), bob._told()])
	ann.mine = {"set": 0, "team": 3, "jersey": 0}
	both.call(1)
	if share.state != "coming":
		fail("pack in a room: another team of its owner ends it: %s %s" % [share.state, share.why])
	bob.confirm()
	both.call(3)
	if share.state != "" or not links[0].packs.giving.is_empty():
		fail("pack in a room: it cannot be stopped: %s" % share.state)
	ann.mine = {"set": _here().number, "team": 0, "jersey": 0}
	bob.mine = {"set": _here().number, "team": 2, "jersey": 1}
	both.call(3)
	share.there = said.merged({"digest": "0123456789abcdef"}, true)
	_go(bob, "get")
	bob.confirm()
	for i in 2000:
		if share.state == "installing":
			break
		both.call(1)
	bob.lobby.direct_launch = true
	if share.state != "installing" or bob.poll():
		fail("pack in a room: a match begins while it is installed: %s" % share.state)
	await _settled(share)
	var begins := bob.poll()
	bob.lobby.direct_launch = false
	share.there = said
	if not begins or share.state != "done" or not "Harbor League is here" in bob.note or not bob.packs_came() or bob.packs_came() \
			or bob.mine.get("team") != 2 or bob.rows()[bob.sel].action != "my_set" or _shown(bob, "get") != "":
		fail("pack in a room: after it came: %s %s %s %s %s" % [begins, share.state, bob.note, bob.mine, bob.rows()[bob.sel].action])
	# its owner keeps it
	_go(ann, "give")
	ann.change(1)
	both.call()
	if PackShare.gives(path) or share.there.id != "" or not share.there.kept or not "does not get Harbor League" in ann._told():
		fail("pack in a room: kept: %s %s" % [share.there, ann._told()])
	_is("the owner keeps it", _shown(ann, "give"), "My pack: my friend can get it: Off")
	ann.change(1)
	both.call()
	share.there = said.merged({"digest": "0123456789abcdef"}, true)
	_go(bob, "get")
	bob.confirm()
	both.call(2)
	share.cut()
	bob.poll()
	if not "the connection broke" in bob._told() or _shown(bob, "get") != "":
		fail("pack in a room: a broken connection: %s" % bob._told())
	for end: End in ends:
		end.other = null
	for link in links:
		link.other = null
	# somebody whose browser has no way to the other one, with a team that only came along
	var pick := OnlineMatch.pick_with_pack({"set": _here().number, "team": 0})
	pick["pack"] = "0123456789abcdef"
	var lobby := Front._FakeLobby.new("ann", "Ann")
	var far := OnlineScreen.new("", "Ann", caps, lobby)
	lobby.hear({"op": "created", "lobby_id": "room", "local_slot": 0, "host_player_id": "ann", "match_caps": {"host": "server", "nhl95": caps}})
	lobby.update(caps, [["ann", "Ann", {}], ["bob", "Bob", pick]])
	_is("no way", _shown(far, "get"), "grey Get Harbor League: Needs a direct connection")
	# nor does one whose browser waits for a try that never comes: the other one plays by the server
	far.route.link = DirectLink.new(lobby)
	far._work_packs()
	_is("a way may come", _shown(far, "get"), "")
	far._try_until = 0
	far._work_packs()
	_is("no try of a way", _shown(far, "get"), "grey Get Harbor League: Needs a direct connection")
	DirAccess.remove_absolute(path)
