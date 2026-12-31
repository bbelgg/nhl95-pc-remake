class_name NetClient
extends RefCounted
## A player's side of an online match (docs/ONLINE.md). It takes one step of its own per physics
## tick, as an offline match does, samples its control byte for it and sends it with the newest
## unsettled rows repeated. A second clock, send_tick, says where the player should be: it follows
## the real time and the slack the authority reports. The steps follow that clock without a hop:
## `pace` asks for a few physics ticks more or fewer a second until they agree again; only a large
## difference (the start, a page that stood still) is made up at once.
## Transport-free: feed it receive() and advance(), send what it puts in outbox.

const TICK_MS := 1000.0 / 60.0
const TARGET_SLACK := 1.5          # the slack the clock aims for
const MAX_RATE := 0.04             # the clock runs at most 4 % fast or slow
const RESYNC := 6.0                # a slack this far off moves the clock at once...
const RESYNC_EARLY := 2.5          # ...in the first steps already this far...
const EARLY := 300
const RESYNC_COOLDOWN_MS := 1000.0 # ...at most once a second (the reported slack is an average)
const PACE_FROM := 0.75            # steps from the clock at which the pace changes...
const PACE_TO := 0.1               # ...and at which it is even again
const PACE_MAX := 3                # physics ticks a second more or fewer at most (5 %)
const LEAP := 3.5                  # so far from the clock: at once
const REDUNDANCY := 30             # unsettled own rows repeated in each INPUT at most
const DIGEST_EVERY := 60
const MAX_AHEAD := 24              # steps beyond the sealed ones at most: further the player waits, and
                                   # samples nothing (its row for a step it cannot see yet would be a guess).
                                   # Well above the usual 3 to 10, so that a lost packet (a TCP connection
                                   # stands still until it is sent again) does not stop the picture

var session := 0
var slot := 1
var seat := 0
var seats := 2
var outbox: Array[PackedByteArray] = []
var sealed: Array = []             # per seat: PackedInt32Array of the sealed rows, index = step
var stepped := 0                   # steps the match has taken (the next one to take)
var send_tick := -1.0              # the clock, in steps (-1: not synced yet)
var tick := -1                     # the newest step this player has a row for (-1: none yet)
var waited := 0                    # ticks held back by MAX_AHEAD
var pace := 0                      # physics ticks a second wanted beyond 60 (view/Main.gd sets them)
var rate := 1.0
var slack := 0.0                   # this seat's slack as the authority last reported it
var own: Dictionary = {}           # step -> own row, not settled yet
var digest_tick := 0
var digest := 0
var _last_ms := -1.0
var _resync_ms := -1e9
var _began := 0                    # the first step
var _command := 0
var _newest := -1                  # the newest SEAL heard was through this step
var _gap := 0.0                    # how far the clock is ahead of the steps, smoothed
var _answer := false               # a SEAL came: the next advance() acknowledges it

func _init(session_id: int, wire_slot: int, seat_count: int = 2) -> void:
	session = session_id
	slot = wire_slot
	seat = wire_slot - 1
	seats = seat_count
	for i in seats:
		sealed.append(PackedInt32Array())

## sealed through (every seat's rows are known up to here)
func held() -> int:
	var h := 1 << 40
	for i in seats:
		h = mini(h, sealed[i].size() - 1)
	return h

## true when it was a SEAL of this match
func receive(d: PackedByteArray) -> bool:
	var m := Wire.unpack(d)
	if m.is_empty() or m.session != session or m.type != Wire.SEAL or m.slot != 0:
		return false
	var s := Wire.read_seal(m.body)
	if s.is_empty() or s.runs.size() != seats:
		return false
	for i in seats:
		var first: int = s.runs[i][0]
		var got: PackedInt32Array = s.runs[i][1]
		var have: int = sealed[i].size()
		if first <= have and first + got.size() > have:
			sealed[i].append_array(got.slice(have - first))
	if int(s.through) >= _newest:      # (a direct link may bring an older one later)
		_newest = s.through
		slack = float(s.slack[seat])
	if send_tick < 0.0:
		send_tick = float(s.through) + 3.0 + TARGET_SLACK      # first guess; the slack corrects it
	for t in own.keys():
		if t < sealed[seat].size():
			own.erase(t)
	_answer = true
	return true

## once a physics tick: this player's next step, with its control byte now
func advance(now_ms: float, row: int) -> void:
	if _last_ms < 0.0:
		_last_ms = now_ms
	var dt := now_ms - _last_ms
	_last_ms = now_ms
	if row >> 8 != 0:
		_command = row >> 8            # a command goes out once, on the next new row
	if send_tick < 0.0:
		return
	# (without the first row there is nothing to confirm: an ACK of row 0 would say that it came)
	if _answer and held() >= 0:
		outbox.append(Wire.pack(Wire.ACK, session, Wire.ack(slot, held(), digest_tick, digest)))
	_answer = false
	var err := slack - TARGET_SLACK
	if tick >= 0 and absf(err) >= (RESYNC_EARLY if tick < _began + EARLY else RESYNC) and now_ms - _resync_ms >= RESYNC_COOLDOWN_MS:
		send_tick = tick + 0.5 - err   # (the slack is that of the newest row)
		_resync_ms = now_ms
		err = 0.0
	rate = 1.0 - clampf(err * 0.005, -MAX_RATE, MAX_RATE)
	send_tick += dt / TICK_MS * rate
	if tick < 0:
		tick = int(floor(send_tick)) - 1
		_began = tick + 1
	var from := tick
	var room := maxi(held() + MAX_AHEAD - tick, 0)
	var n := _steps()
	if n > room:
		waited += 1
		n = room
	tick += n
	for t in range(maxi(from + 1, tick - REDUNDANCY + 1), tick + 1):
		if t >= sealed[seat].size():
			own[t] = (row & 0xff) | (_command << 8)
			_command = 0
	# (a player that waits says its newest row again: the authority hears that it is here, and how far)
	var first: int = maxi(own.keys().min() if not own.is_empty() else tick, tick - REDUNDANCY + 1)
	var rows := PackedInt32Array()
	for t in range(first, tick + 1):
		rows.append(own.get(t, row & 0xff))
	if not rows.is_empty() and first >= 0:
		outbox.append(Wire.pack(Wire.INPUT, session, Wire.input(slot, first, rows)))

## the steps this physics tick takes: one, unless the clock is far away; sets the pace
func _steps() -> int:
	var gap := send_tick - 0.5 - (tick + 1)      # after one step
	if absf(gap) >= LEAP:
		_gap = 0.0
		pace = 0
		return maxi(1 + roundi(gap), 0)
	_gap = lerpf(_gap, gap, 0.1)
	if absf(_gap) >= PACE_FROM:
		pace = clampi(int(signf(_gap) * ceilf(absf(_gap))), -PACE_MAX, PACE_MAX)
	elif pace != 0 and _gap * signf(pace) <= PACE_TO:
		pace = 0
	return 1

## sealed steps not played yet
func ready() -> int:
	return held() + 1 - stepped

## the rows of the next sealed step, one per seat (OnlineMatch.step plays them)
func next_step() -> Array:
	var r := []
	for i in seats:
		r.append(sealed[i][stepped])
	stepped += 1
	return r

## after the match took next_step(): the digest the authority checks
func after_step(sim: Sim) -> void:
	var t := stepped - 1
	if (t + 1) % DIGEST_EVERY == 0:
		digest_tick = t
		digest = SimDigest.of(sim) & 0xffffffff
