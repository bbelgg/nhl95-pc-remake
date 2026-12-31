class_name LinkCode
extends RefCounted
## The codes of "Play a friend with a code" (docs/CODE-PLAY-PLAN.md): one side's description of its connection, short
## enough for a chat. The browser writes some 600 characters, of which only these differ from one to the next: the name
## and password of the connection, the fingerprint of its key and the addresses. A code is PREFIX and these bytes:
##   1  FORMAT << 4 | kind << 2 | who starts the encryption (SETUPS)
##   1  GAME_VERSION     4  the invite's number, the same in the reply to it
##   1 + n  name         1 + n  password         32  fingerprint
##   1  how many addresses, each: 1 kind of address (V4, V6, NAME; + SEEN), 4 or 16 its bytes, 2 port
##   4  checksum
## What comes in is read field by field into a description of our own, never passed on as it came: a code is typed by
## anybody. Without an underscore, star or tilde, which chats take for italics and bold.

const PREFIX := "NHL95+"
const FORMAT := 1
const INVITE := 0
const REPLY := 1
const SETUPS := ["actpass", "active", "passive"]
const V4 := 0
const V6 := 1
const NAME := 2                    # "<uuid>.local": how a browser hides a local address
const SEEN := 16                   # as a STUN server saw it (srflx), else the computer's own (host)
const ADDRESSES_MAX := 8

## kind: INVITE or REPLY; sdp: the browser's description; addresses: its candidates, as it wrote them. "" when
## something is missing or not as expected
static func write(kind: int, id: int, version: int, sdp: String, addresses: Array) -> String:
	var f := {}
	for line in sdp.split("\n"):
		for key in ["ice-ufrag", "ice-pwd", "fingerprint", "setup", "mid", "sctp-port"]:
			if line.begins_with("a=" + key + ":"):
				f[key] = line.substr(key.length() + 3).strip_edges()
	var mark := str(f.get("fingerprint", "")).to_lower()
	var setup := SETUPS.find(f.get("setup", ""))
	if not mark.begins_with("sha-256 ") or setup < 0 or f.get("mid") != "0" or f.get("sctp-port") != "5000":
		return ""
	var key_print := mark.substr(8).replace(":", "").hex_decode()
	var user := str(f.get("ice-ufrag", ""))
	var word := str(f.get("ice-pwd", ""))
	if key_print.size() != 32 or not _word_ok(user, 4, 32) or not _word_ok(word, 22, 64):
		return ""
	var ways: Array[PackedByteArray] = []
	for seen in [true, false]:         # (those from outside first: they stay when there are too many)
		for a in addresses:
			var way := _way(str(a), seen)
			if not way.is_empty() and not way in ways and ways.size() < ADDRESSES_MAX:
				ways.append(way)
	if ways.is_empty():
		return ""
	var b := PackedByteArray([FORMAT << 4 | kind << 2 | setup, version, 0, 0, 0, 0])
	b.encode_u32(2, id)
	for w in [user, word]:
		b.append(w.length())
		b.append_array(w.to_ascii_buffer())
	b.append_array(key_print)
	b.append(ways.size())
	for way in ways:
		b.append_array(way)
	b.resize(b.size() + 4)
	b.encode_u32(b.size() - 4, Wire.fnv1a(b, b.size() - 4))
	return PREFIX + Marshalls.raw_to_base64(b).trim_suffix("=").trim_suffix("=").replace("/", "=")

## {kind, id, version, sdp} of a pasted text with a code in it, or {problem}: "none" there is no code, "cut" a part of
## it is missing or changed, "version" (with version, when it is known) it is of another version of the game
static func read(text: String, own_version: int) -> Dictionary:
	# (a mail may break the line, and a chat may add words around it)
	var all := ""
	for c in text:
		if c.unicode_at(0) > 32 and c.unicode_at(0) < 127:
			all += c
	var at := all.find(PREFIX)
	if at < 0:
		return {"problem": "none"}
	var letters := RegEx.create_from_string("^[A-Za-z0-9+=]*").search(all.substr(at + PREFIX.length())).get_string().left(1000)
	letters = letters.replace("=", "/")
	if letters.length() % 4 == 1:
		letters = letters.left(-1)
	if letters.length() < 4:
		return {"problem": "cut"}
	var b := Marshalls.base64_to_raw(letters + "=".repeat((4 - letters.length() % 4) % 4))
	if b[0] >> 4 != FORMAT:
		return {"problem": "version"}
	var p := _Reader.new(b)
	var head := p.byte()
	var version := p.byte()
	var id := p.bytes(4)
	var user := p.bytes(p.byte()).get_string_from_ascii()
	var word := p.bytes(p.byte()).get_string_from_ascii()
	var key_print := p.bytes(32)
	var ways: Array[String] = []
	var count := p.byte()
	for i in count:
		ways.append(_line(p, i))
		if p.short:
			break
	var size := p.at
	var sum := p.bytes(4)
	if p.short or sum.decode_u32(0) != Wire.fnv1a(b, size):
		return {"problem": "cut"}
	if version != own_version:
		return {"problem": "version", "version": version}
	var kind := head >> 2 & 3
	var setup := head & 3
	if kind > REPLY or setup >= SETUPS.size() or count == 0 or count > ADDRESSES_MAX or "" in ways \
			or not _word_ok(user, 4, 32) or not _word_ok(word, 22, 64):
		return {"problem": "cut"}
	var marks := PackedStringArray()
	for x in key_print:
		marks.append("%02X" % x)
	var lines := PackedStringArray(["v=0", "o=- %d 2 IN IP4 127.0.0.1" % id.decode_u32(0), "s=-", "t=0 0", "a=group:BUNDLE 0",
		"m=application 9 UDP/DTLS/SCTP webrtc-datachannel", "c=IN IP4 0.0.0.0"])
	lines.append_array(PackedStringArray(ways))
	lines.append_array(PackedStringArray(["a=end-of-candidates", "a=ice-ufrag:" + user, "a=ice-pwd:" + word,
		"a=fingerprint:sha-256 " + ":".join(marks), "a=setup:" + SETUPS[setup], "a=mid:0", "a=sctp-port:5000",
		"a=max-message-size:65536"]))
	return {"kind": kind, "id": id.decode_u32(0), "version": version, "sdp": "\r\n".join(lines) + "\r\n"}

static func _word_ok(w: String, least: int, most: int) -> bool:
	return w.length() >= least and w.length() <= most and RegEx.create_from_string("^[A-Za-z0-9+/]+$").search(w) != null

## the bytes of a candidate line ("candidate:1 1 udp 2113937151 192.168.1.20 50000 typ host ..."), none when it is of
## the other sort (seen), or no use: TCP, a relay, an address of this computer or this cable only
static func _way(text: String, seen: bool) -> PackedByteArray:
	var f := text.trim_prefix("a=").split(" ", false)
	if f.size() < 8 or f[1] != "1" or f[2].to_lower() != "udp" or f[6] != "typ" or f[7] != ("srflx" if seen else "host"):
		return []
	var port := int(f[5])
	var kind := V4
	var a := _v4(f[4])
	if a.is_empty() and f[4].ends_with(".local"):
		kind = NAME
		var uuid := f[4].trim_suffix(".local").replace("-", "")
		a = uuid.hex_decode() if uuid.length() == 32 and uuid.is_valid_hex_number() else PackedByteArray()
	elif a.is_empty():
		kind = V6
		a = _v6(f[4])
	if a.is_empty() or port < 1 or port > 65535 or (kind == V4 and a[0] in [0, 127]) \
			or (kind == V6 and (a[0] == 0 or (a[0] == 0xfe and a[1] & 0xc0 == 0x80))):
		return []
	var b := PackedByteArray([kind | (SEEN if seen else 0)])
	b.append_array(a)
	b.append_array([port & 255, port >> 8])
	return b

static func _v4(text: String) -> PackedByteArray:
	var parts := text.split(".")
	var b := PackedByteArray()
	for part in parts:
		if not part.is_valid_int() or int(part) < 0 or int(part) > 255:
			return []
		b.append(int(part))
	return b if b.size() == 4 else PackedByteArray()

static func _v6(text: String) -> PackedByteArray:
	var halves := text.split("::")
	if halves.size() > 2:
		return []
	var groups: Array = [[], []]
	for h in halves.size():
		for g in halves[h].split(":", false):
			if g.length() > 4 or not g.is_valid_hex_number():
				return []
			groups[h].append(g.hex_to_int())
	var gap: int = 8 - groups[0].size() - groups[1].size()
	if gap < 0 or (halves.size() == 1 and gap != 0):
		return []
	var b := PackedByteArray()
	for g in groups[0] + range(gap).map(func(_i): return 0) + groups[1]:
		b.append_array([g >> 8, g & 255])
	return b

## the next address as a line of a description, "" when it is none
static func _line(p: _Reader, i: int) -> String:
	var head := p.byte()
	var a := p.bytes(4 if head & 15 == V4 else 16)
	var port := p.byte() | p.byte() << 8
	if p.short or port == 0 or head & ~SEEN > NAME:
		return ""
	var name := ""
	match head & 15:
		V4:
			name = "%d.%d.%d.%d" % [a[0], a[1], a[2], a[3]]
		V6:
			name = ":".join(range(8).map(func(k): return "%x" % (a[k * 2] << 8 | a[k * 2 + 1])))
		NAME:
			var x := a.hex_encode()
			name = "-".join([x.substr(0, 8), x.substr(8, 4), x.substr(12, 4), x.substr(16, 4), x.substr(20)]) + ".local"
	var seen := head & SEEN != 0
	return "a=candidate:%d 1 udp %d %s %d typ %s" % [i + 1, (100 if seen else 126) << 24 | (65535 - i) << 8 | 255, name, port,
		"srflx raddr 0.0.0.0 rport 0" if seen else "host"]

class _Reader extends RefCounted:
	var b: PackedByteArray
	var at := 0
	var short := false                 # it wanted more than there is
	func _init(data: PackedByteArray) -> void:
		b = data
	func byte() -> int:
		return bytes(1)[0]
	## n bytes, zeros when there are not that many
	func bytes(n: int) -> PackedByteArray:
		var got := b.slice(at, at + n)
		if got.size() < n:
			short = true
			got.resize(n)
			got.fill(0)
		at += n
		return got
