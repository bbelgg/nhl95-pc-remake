class_name Wire
## The datagrams of online play, framed like recomp-net's (NHL 94 Online) so its relay routes
## them: a 10-byte header (magic, type u16, session u32), the body, whose first byte is the
## sender's wire slot, and an FNV-1a 32 trailer over everything before it. Little-endian,
## 14..1200 bytes. docs/ONLINE.md lists the types and their bodies.

const MAGIC := 0x0035394e          # "N95\0" read as a little-endian u32
const MIN_SIZE := 14
const MAX_SIZE := 1200

const HELLO := 1
const INPUT := 4
const SEAL := 34         # AUTH_SEAL: the relay sends it from the authority to everyone
const ACK := 35          # AUTH_ACK: the relay sends a player's only to the authority
const STATUS := 36       # the authority to everyone, once a second: who is there, who is out of step
const BYE := 37          # a player leaves the match
# only on a direct link (DirectLink), never through the relay
const PING := 200
const PONG := 201
const TRIAL := 202       # LinkCheck's
const SERVER_WAY := 203  # DirectLink's: the sender's round trip to the server in ms

const FNV_OFFSET := 0x811c9dc5
const FNV_PRIME := 0x01000193

static func fnv1a(d: PackedByteArray, n: int) -> int:
	var h := FNV_OFFSET
	for i in n:
		h = ((h ^ d[i]) * FNV_PRIME) & 0xffffffff
	return h

## a datagram: header, the body (its first byte the sender's slot), trailer
static func pack(type: int, session: int, body: PackedByteArray) -> PackedByteArray:
	var d := PackedByteArray()
	d.resize(10)
	d.encode_u32(0, MAGIC)
	d.encode_u16(4, type)
	d.encode_u32(6, session & 0xffffffff)
	d.append_array(body)
	var n := d.size()
	d.resize(n + 4)
	d.encode_u32(n, fnv1a(d, n))
	return d

## {type, session, slot, body} of a valid datagram (body without the slot byte), or {} when it
## is not one of ours or is damaged
static func unpack(d: PackedByteArray) -> Dictionary:
	if d.size() < MIN_SIZE or d.size() > MAX_SIZE:
		return {}
	var n := d.size() - 4
	if d.decode_u32(0) != MAGIC or d.decode_u32(n) != fnv1a(d, n):
		return {}
	return {"type": d.decode_u16(4), "session": d.decode_u32(6), "slot": d[10], "body": d.slice(11, n)}

## a datagram's type alone, without a look at the rest (unpack goes through every byte), -1: none
static func type_of(d: PackedByteArray) -> int:
	return d.decode_u16(4) if d.size() >= MIN_SIZE else -1

## bodies --------------------------------------------------------------------------------------
## Each body starts with the sender's slot. The relay admits a player's datagram from 15 bytes
## on, so bodies are padded to 4 bytes with zeros (readers know their lengths).

static func _body(slot: int) -> PackedByteArray:
	return PackedByteArray([slot])

static func _pad(b: PackedByteArray) -> PackedByteArray:
	while b.size() < 4:
		b.append(0)
	return b

## version: LobbyClient.GAME_VERSION as a number, on both ends. Only its place is the same in every
## version of the game; anything else may change with it.
static func hello(slot: int, slot_count: int, version: int) -> PackedByteArray:
	var b := _body(slot)
	b.append_array([slot_count, 0, version])
	return _pad(b)

static func read_hello(body: PackedByteArray) -> Dictionary:
	if body.size() < 3:
		return {}
	return {"slot_count": body[0], "version": body[2]}

const LEFT := 255                  # of STATUS: this player has left the match

## how the match stands: the first step at which a player's digest differed (0: none did) and whose
## (bit i: seat i), and per seat the seconds without a word from it (LEFT: it said BYE)
static func status(slot: int, step: int, whose: int, silent: Array) -> PackedByteArray:
	var b := _body(slot)
	b.resize(6)
	b.encode_u32(1, step)
	b[5] = whose
	for s in silent:
		b.append(clampi(int(s), 0, LEFT))
	return _pad(b)

static func read_status(body: PackedByteArray) -> Dictionary:
	if body.size() < 7:
		return {}
	return {"step": body.decode_u32(0), "whose": body[4], "silent": Array(body.slice(5))}

static func bye(slot: int) -> PackedByteArray:
	return _pad(_body(slot))

## a row is 16 bits: the control byte (Controls) and a command byte (OnlineMatch.CMD_*)
static func _put_rows(b: PackedByteArray, rows: PackedInt32Array) -> void:
	var at := b.size()
	b.resize(at + rows.size() * 2)
	for i in rows.size():
		b.encode_u16(at + i * 2, rows[i] & 0xffff)

static func _get_rows(body: PackedByteArray, at: int, count: int) -> PackedInt32Array:
	var rows := PackedInt32Array()
	rows.resize(count)
	for i in count:
		rows[i] = body.decode_u16(at + i * 2)
	return rows

## a player's rows for steps first_tick .. first_tick + rows.size() - 1
static func input(slot: int, first_tick: int, rows: PackedInt32Array) -> PackedByteArray:
	var b := _body(slot)
	b.resize(6)
	b.encode_u32(1, first_tick)
	b[5] = rows.size()
	_put_rows(b, rows)
	return _pad(b)

static func read_input(body: PackedByteArray) -> Dictionary:
	if body.size() < 5 or body.size() < 5 + body[4] * 2:
		return {}
	return {"first_tick": body.decode_u32(0), "rows": _get_rows(body, 5, body[4])}

## the authority's settled rows: sealed through `through`; slack[i] = steps seat i's rows arrive
## before their deadline (negative: late); runs[i] = [first_tick, rows] of seat i
static func seal(through: int, slack: Array, runs: Array) -> PackedByteArray:
	var b := _body(0)
	b.resize(5)
	b.encode_u32(1, through)
	b.append(runs.size())
	for i in runs.size():
		b.append(clampi(int(slack[i]), -128, 127) & 0xff)
	for r in runs:
		var rows: PackedInt32Array = r[1]
		var at := b.size()
		b.resize(at + 5)
		b.encode_u32(at, int(r[0]))
		b[at + 4] = rows.size()
		_put_rows(b, rows)
	return _pad(b)

static func read_seal(body: PackedByteArray) -> Dictionary:
	if body.size() < 5:
		return {}
	var through := body.decode_u32(0)
	var seats := body[4]
	if body.size() < 5 + seats:
		return {}
	var slack := []
	for i in seats:
		slack.append(body.decode_s8(5 + i))
	var runs := []
	var p := 5 + seats
	for i in seats:
		if p + 5 > body.size():
			return {}
		var count := body[p + 4]
		if p + 5 + count * 2 > body.size():
			return {}
		runs.append([body.decode_u32(p), _get_rows(body, p + 5, count)])
		p += 5 + count * 2
	return {"through": through, "slack": slack, "runs": runs}

## a player's acknowledgement: the sealed rows it holds through `held`, and the digest of its
## state after step digest_tick (0 = none yet)
static func ack(slot: int, held: int, digest_tick: int, digest: int) -> PackedByteArray:
	var b := _body(slot)
	b.resize(13)
	b.encode_u32(1, held)
	b.encode_u32(5, digest_tick)
	b.encode_u32(9, digest & 0xffffffff)
	return _pad(b)

static func read_ack(body: PackedByteArray) -> Dictionary:
	if body.size() < 12:
		return {}
	return {"held": body.decode_u32(0), "digest_tick": body.decode_u32(4), "digest": body.decode_u32(8)}

## a direct link's ping and its answer: a number
static func ping(slot: int, id: int) -> PackedByteArray:
	var b := _body(slot)
	b.resize(5)
	b.encode_u32(1, id)
	return b

## the number of a PING, PONG, TRIAL or SERVER_WAY, -1 when there is none
static func read_ping(body: PackedByteArray) -> int:
	return body.decode_u32(0) if body.size() >= 4 else -1

## a numbered datagram, as long as an INPUT or (big) as long as any may be
static func trial(number: int, big: bool) -> PackedByteArray:
	var b := ping(0, number)
	b.resize(MAX_SIZE - MIN_SIZE if big else 24)
	return b
