class_name Authority
extends RefCounted
## The match's authority (docs/ONLINE.md), after NHL 94 Online's host authority: it keeps the one
## timeline of rows. Each seat's rows are settled one by one as they arrive and go out to the
## others at once; a settled row is final. The players' clocks aim at a row's arrival some steps
## before its time + horizon; one that is still missing GRACE steps after that gets a substitute (the
## seat's last row, buttons released), so a late datagram costs nobody a button press. Steps whose
## rows are all settled are sealed: the authority steps its own Sim on them and compares the
## players' digests with its own.
## The delay is shared: a player far away would see the others later than they see it, so its
## clock runs behind by half of what its round trip is longer than the shortest one (`share`):
## all players show the same step at the same moment, and any two wait equally long for each other.
## Transport-free: feed it receive() and advance(), send what it puts in outbox.

const TICK_MS := 1000.0 / 60.0
const POLL_HZ := 240               # the server's process reads the relay this often: a row goes on at once
const GRACE := 6                   # steps a missing row is waited for beyond its deadline...
const GRACE_MAX := 10              # ...and at most, for a seat whose rows still came too late
const GRACE_CALM_MS := 10000.0     # without a late row for so long: a step less
const TALKING_MS := 1000.0         # a seat that sent no row for so long is not waited for
const SHARE_MAX := 6.0             # steps a far player's clock runs behind at most
const RTT_FIRST := 20              # round trips measured before the delay is shared
const WINDOW := 32                 # rows per seat in a SEAL while no player is heard
const RUN_MAX := 255               # rows per seat in one SEAL at most (the count is a byte)
const HERE_MS := 3000.0            # a player silent for longer is not waited for: its rows are sent when it is back
const AHEAD_MAX := 600             # rows further ahead of the clock than this are not kept
const DIGEST_EVERY := 60
const SLACK_WINDOW := 40

var session := 0
var seats := 2
var horizon := 3                   # H: steps between a step's time and its rows' deadline
var started_ms := -1.0
var through := -1                  # sealed through this step
var rows: Array = []               # per seat: PackedInt32Array of settled rows, index = step
var last_row: PackedInt32Array     # per seat: the last settled row
var absent: Array = []             # per seat: nobody sits there, its rows are never waited for
var held: PackedInt64Array         # per seat: sealed rows the player confirmed holding
var slack: Array = []              # per seat: the median slack (steps before the deadline) of the
                                   # last SLACK_WINDOW datagrams: what the player's clock steers by
var rtt: PackedFloat64Array        # per seat: its median round trip in ms (-1: not known)
var share: PackedFloat64Array      # per seat: steps its clock runs behind for the others' sake
var grace: PackedInt32Array        # per seat: steps a missing row is waited for now
var substituted: PackedInt64Array  # per seat: substitute rows so far
var late: PackedInt64Array         # per seat: rows that arrived after their substitute
var heard_ms: PackedFloat64Array   # per seat: when its last datagram came (-1: never)
var outbox: Array[PackedByteArray] = []
var game: OnlineMatch = null       # the authority's own match (null: rows only, DirectSession and tests)
var digests := {}                  # step -> own digest (low 32 bits), the last few seconds; without a
                                   # match of its own the one of the player who told it first
var desyncs: Array = []            # [seat, step]
var _pending: Array = []           # per seat: step -> row received ahead of its seal
var _recent: Array = []            # per seat: the slacks of the last datagrams
var _newest: PackedInt64Array      # per seat: the newest step it sent a row for
var _talked: PackedFloat64Array    # per seat: when its last rows came (-1: never)
var _late_ms: PackedFloat64Array   # per seat: when a row last came too late, or its grace was cut
var _trips: Array = []             # per seat: the last SLACK_WINDOW round trips
var _sealed_ms := {}               # step -> when it was sealed, until every player confirmed it
var _news := false                 # rows were settled since the last SEAL
var _shared_ms := 0.0
var _sent_ms := -1000.0

func _init(session_id: int, seat_count: int = 2, with_game: OnlineMatch = null) -> void:
	session = session_id
	seats = seat_count
	game = with_game
	last_row = PackedInt32Array()
	last_row.resize(seats)
	last_row.fill(8)
	held.resize(seats)
	held.fill(-1)
	heard_ms.resize(seats)
	heard_ms.fill(-1.0)
	substituted.resize(seats)
	late.resize(seats)
	rtt.resize(seats)
	rtt.fill(-1.0)
	share.resize(seats)
	grace.resize(seats)
	grace.fill(GRACE)
	_talked.resize(seats)
	_talked.fill(-1.0)
	_late_ms.resize(seats)
	_newest.resize(seats)
	_newest.fill(-1)
	for i in seats:
		rows.append(PackedInt32Array())
		absent.append(false)
		_pending.append({})
		slack.append(0.0)
		_recent.append([])
		_trips.append([])

## the wire slot of seat i (slot 0 is the authority itself)
static func slot_of(seat: int) -> int:
	return seat + 1

func start(now_ms: float) -> void:
	started_ms = now_ms

## the step whose time it is
func clock(now_ms: float) -> int:
	return int(floor((now_ms - started_ms) / TICK_MS)) if started_ms >= 0.0 else -1

func receive(d: PackedByteArray, now_ms: float) -> void:
	var m := Wire.unpack(d)
	if m.is_empty() or m.session != session:
		return
	var seat: int = m.slot - 1
	if seat < 0 or seat >= seats:
		return
	if absent[seat]:
		return
	heard_ms[seat] = now_ms
	match m.type:
		Wire.INPUT:
			var r := Wire.read_input(m.body)
			if r.is_empty():
				return
			var now := clock(now_ms)
			var first: int = r.first_tick
			var got: PackedInt32Array = r.rows
			var newest := first + got.size() - 1
			_talked[seat] = now_ms
			for t in range(maxi(first, rows[seat].size()), mini(newest, now + AHEAD_MAX) + 1):
				_pending[seat][t] = got[t - first]
			# (a player that waits repeats its newest row)
			if newest > _newest[seat] and newest < rows[seat].size():
				late[seat] += 1
				_late_ms[seat] = now_ms
				grace[seat] = mini(grace[seat] + 1, GRACE_MAX)
			_newest[seat] = maxi(_newest[seat], newest)
			_settle(seat, now)
			# slack of the newest row: steps left until its deadline (time sync of the player)
			var rec: Array = _recent[seat]
			slack[seat] = _median(rec, float(newest + horizon - now))
		Wire.ACK:
			var a := Wire.read_ack(m.body)
			if a.is_empty():
				return
			var h := mini(int(a.held), through)
			if h > held[seat]:
				held[seat] = h
				_measure(seat, h, now_ms)
			var dt: int = a.digest_tick
			# (a player repeats its last digest in every ACK: each difference is counted once)
			if game == null and dt > 0 and dt <= through and not digests.has(dt):      # of a step that was sealed
				digests[dt] = int(a.digest)
				digests.erase(dt - DIGEST_EVERY * 20)
			if dt > 0 and digests.has(dt) and digests[dt] != int(a.digest) and not desyncs.has([seat, dt]):
				desyncs.append([seat, dt])

## a player left for good: its man stands still from now on, and nobody waits for its rows
func leave(seat: int) -> void:
	absent[seat] = true
	last_row[seat] = 8
	_pending[seat].clear()

## the rows of a seat that are here and whose time has come become final (rows from the future stay
## open: a player whose clock ran ahead sends better ones)
func _settle(seat: int, now: int) -> void:
	var wait: Dictionary = _pending[seat]
	while rows[seat].size() <= now and wait.has(rows[seat].size()):
		var t: int = rows[seat].size()
		_put(seat, wait[t])
		wait.erase(t)

func _put(seat: int, row: int) -> void:
	rows[seat].append(row)
	last_row[seat] = row
	_news = true

## the newest step whose row is not waited for any longer
func _overdue(seat: int, now: int, now_ms: float) -> int:
	if absent[seat]:
		return now
	var talking := _talked[seat] >= 0.0 and now_ms - _talked[seat] <= TALKING_MS
	return now - 1 - horizon - (ceili(share[seat]) + grace[seat] if talking else 0)

## settles what is due, seals the steps that are complete and queues a SEAL when there is news
func advance(now_ms: float) -> void:
	var now := clock(now_ms)
	if now < 0:
		return
	for seat in seats:
		_settle(seat, now)
		var overdue := _overdue(seat, now, now_ms)
		while rows[seat].size() <= overdue:
			_put(seat, last_row[seat] & 0x0F)    # the substitute: direction held, buttons and command released
			substituted[seat] += 1
			_settle(seat, now)
		if grace[seat] > GRACE and now_ms - _late_ms[seat] > GRACE_CALM_MS:
			grace[seat] -= 1
			_late_ms[seat] = now_ms
	var complete: int = rows.map(func(r): return r.size()).min() - 1
	while through < complete:
		through += 1
		_sealed_ms[through] = now_ms
		_step_sim(through)
	_share_delay(now_ms)
	if _news or now_ms - _sent_ms >= 3.0 * TICK_MS:
		_news = false
		_sent_ms = now_ms
		_send_seal(now_ms)

## adds a value to the last SLACK_WINDOW ones: their median (a pause or a lost packet does not move it)
static func _median(recent: Array, value: float) -> float:
	recent.append(value)
	if recent.size() > SLACK_WINDOW:
		recent.pop_front()
	var sorted := recent.duplicate()
	sorted.sort()
	return sorted[sorted.size() >> 1]

## a player confirmed the steps through h: its round trip
func _measure(seat: int, h: int, now_ms: float) -> void:
	if _sealed_ms.has(h):
		rtt[seat] = _median(_trips[seat], now_ms - _sealed_ms[h])
	var all := through
	for s in seats:
		if heard_ms[s] >= 0.0 and now_ms - heard_ms[s] <= HERE_MS:
			all = mini(all, held[s])
	for t in _sealed_ms.keys():
		if t <= all or t < through - AHEAD_MAX:
			_sealed_ms.erase(t)

## moves each seat's share of the delay towards half of what its round trip is longer than the
## shortest one, at most a step a second: the players' clocks follow it at their own pace
func _share_delay(now_ms: float) -> void:
	var dt := clampf(now_ms - _shared_ms, 0.0, 1000.0)
	_shared_ms = now_ms
	var least := INF
	for seat in seats:
		if _trips[seat].size() >= RTT_FIRST:
			least = minf(least, rtt[seat])
	for seat in seats:
		if _trips[seat].size() >= RTT_FIRST:
			var want := clampf((rtt[seat] - least) / 2.0 / TICK_MS, 0.0, SHARE_MAX)
			share[seat] = move_toward(share[seat], want, dt / 1000.0)

func _step_sim(t: int) -> void:
	if game == null:
		return
	var r := []
	for seat in rows.size():
		r.append(rows[seat][t])
	game.step(r)
	if (t + 1) % DIGEST_EVERY == 0:
		digests[t] = SimDigest.of(game.sim) & 0xffffffff
		digests.erase(t - DIGEST_EVERY * 20)

## The SEAL goes to every player, so its runs start at the first row that any player here still
## misses. When that is more than one SEAL holds (a long stall, a player who came late), the
## newest rows go out as ever and a second SEAL carries the oldest missing ones, until its player
## has caught up.
func _send_seal(now_ms: float) -> void:
	if through < 0:
		return
	var most := run_max()
	var newest := -1                   # where the SEAL with the newest rows starts
	var oldest := through
	for seat in seats:
		if heard_ms[seat] < 0.0 or now_ms - heard_ms[seat] > HERE_MS:
			continue
		var need := mini(held[seat] + 1, through)
		oldest = mini(oldest, need)
		if through - need < most:
			newest = need if newest < 0 else mini(newest, need)
	if newest < 0:
		newest = maxi(0, through - WINDOW + 1)
	_seal_from(newest, most)
	if oldest < newest:
		_seal_from(oldest, most)

## the rows per seat that fit in one datagram (Wire.seal)
func run_max() -> int:
	return clampi((Wire.MAX_SIZE - Wire.MIN_SIZE - 6 - 6 * seats) / (2 * seats), 1, RUN_MAX)

func _seal_from(first: int, most: int) -> void:
	var runs := []
	var sl := []
	for seat in seats:
		runs.append([first, rows[seat].slice(first, first + most)])      # (also rows of steps not sealed yet)
		sl.append(roundi(slack[seat] + share[seat]))
	outbox.append(Wire.pack(Wire.SEAL, session, Wire.seal(through, sl, runs)))
