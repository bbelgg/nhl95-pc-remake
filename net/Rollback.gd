class_name Rollback
extends RefCounted
## A player's match with prediction and rollback (stage 2 of docs/ONLINE.md). The match is
## shown at the player's own newest step (NetClient.tick), not at the last sealed one:
## steps whose rows are not sealed yet are played on predicted rows (the player's own row as
## it was sent, the other seats' last sealed row), and a snapshot (MatchSnapshot) is kept before
## each of them. When a SEAL brings rows that differ from a prediction, the match goes back to
## the snapshot before that step and plays again, on the sealed rows and new predictions, to
## the present. A SEAL that matches costs nothing: the confirmed point just moves on.
## A seat's rows are compared as soon as they come, also those of steps that wait for another seat.
## `correction` tells the view how far a correction moved everybody, so that it can glide there.
##
## Sounds and speech: the caller plays a step's effects only for a step newer than every step
## shown before (on_fresh in advance()); a step played again drops what it queued (the effects,
## the songs, the announcer's sentences), and a restore keeps the sentences the sound layer has
## not taken yet (the snapshot's copy of them was already heard or is stale).
##
## Digests: SimDigest of a step whose number ends a second (NetClient.DIGEST_EVERY) is taken
## when the step is played and kept until the step is confirmed (all its rows and those before
## it sealed and equal to the ones played); a rollback over it plays it again and takes it again.

const CATCH_UP := 40                 # steps in one tick at most: a tab that was hidden for a minute has thousands
                                   # waiting, and all at once they would hold the page for seconds
const MAX_AHEAD := NetClient.MAX_AHEAD   # steps played beyond the sealed ones at most

enum Predict { REPEAT, DIRECTION }  # the other seats: their last sealed row's control byte, or
                                    # its direction only (the authority's substitute)

var client: NetClient
var game: OnlineMatch
var predict := Predict.REPEAT
var snap_every := 3                # a snapshot before each predicted step whose number is a multiple
                                   # of this, and before the first unsealed one: a rollback goes back
                                   # to the newest snapshot at or before the step that differs and
                                   # plays up to snap_every - 1 sealed steps more, but each frame
                                   # takes fewer snapshots (a snapshot costs ~0.3 of a step)
var confirmed := 0                 # steps played on sealed rows that the match state rests on
var shown := 0                     # the newest step count ever presented (fresh steps are beyond)
var played: Dictionary = {}        # step -> the rows it was played on (unconfirmed steps)
var snaps: Dictionary = {}         # step -> MatchSnapshot of the state before it (after `step` steps)
var correction: PackedVector3Array = []   # the last advance(): per entity, where the picture had it minus
                                   # where it is after a rollback, at the same step (empty: no rollback)
var _checked: PackedInt32Array     # per seat: the played rows before this step are its settled ones
var digests: Dictionary = {}       # digest step -> digest of the state after it, as played
# numbers for tests and logs
var rollbacks := 0
var restepped := 0                 # steps played a second (third...) time
var mispredicted: PackedInt64Array # per seat: rows that differed from the prediction
var waited: int:                   # ticks held back by MAX_AHEAD
	get: return client.waited
var uneven := 0                    # ticks that showed no new step, or more than one (offline: none)
var frame_us := 0                  # the last advance(): all of it but on_fresh
var max_frame_us := 0
var total_us := 0
var frames := 0
var snap_us := 0                   # parts of total_us: taking snapshots, restoring, digests
var restore_us := 0
var digest_us := 0
var worst := ""                    # the slowest frame: what it did

func _init(net_client: NetClient, online_match: OnlineMatch) -> void:
	client = net_client
	game = online_match
	confirmed = game.steps
	shown = game.steps
	mispredicted.resize(client.seats)
	_checked.resize(client.seats)
	_checked.fill(game.steps)
	MatchSnapshot.take(game)           # (the first one prepares its copying: not in the middle of play)

## steps played now (the presented state is after this many)
func present() -> int:
	return game.steps

## once a frame, after the client heard the relay and moved its clock: confirms or corrects the
## played steps and plays on to the player's newest tick. on_fresh is called after each step
## that was never shown (play its sounds there). Returns the steps played.
func advance(on_fresh: Callable = Callable()) -> int:
	var t0 := Time.get_ticks_usec()
	var held := client.held()
	var rolled := rollbacks
	var took := 0
	correction.clear()
	var before := PackedVector3Array()
	var wrong := _first_wrong()
	if wrong >= 0:
		before = _places()
		_roll_back(wrong)
	_confirm(held)
	# where to be: the newest step the player has a row for, at most MAX_AHEAD past the sealed
	var goal := mini(client.tick + 1, held + 1 + MAX_AHEAD)
	if client.tick < 0:
		goal = held + 1
	# behind: catch up a few steps a frame (as the stage-1 player does)
	var d := goal - shown
	if d > 1:
		goal = shown + (2 if d <= 6 else mini(d - 4, CATCH_UP))
	goal = maxi(goal, shown)
	if client.tick >= 0 and goal - shown != 1:
		uneven += 1
	var n := 0
	while game.steps < goal:
		var t := game.steps
		if t == shown and not before.is_empty():
			_corrected(before)
		var fresh := t >= shown
		var said := game.speech.heard.size()
		if t <= held:
			_step(t, _sealed_rows(t))
			if confirmed == t:
				confirmed = t + 1
				_digest_confirmed(t)
		else:
			if t == held + 1 or t % maxi(snap_every, 1) == 0:
				var s0 := Time.get_ticks_usec()
				snaps[t] = MatchSnapshot.take(game)
				snap_us += Time.get_ticks_usec() - s0
				took += 1
			var rows := _predicted_rows(t)
			played[t] = rows
			_step(t, rows)
		n += 1
		if fresh:
			shown = t + 1
			if on_fresh.is_valid():
				var c0 := Time.get_ticks_usec()
				on_fresh.call()
				t0 += Time.get_ticks_usec() - c0       # (the sound layer's time is not ours)
		else:
			restepped += 1
			game.speech.heard.resize(mini(said, game.speech.heard.size()))
		# (SimDigest covers the queues: each step starts with them empty, as on the authority)
		game.sim.sfx_queue.clear()
		game.sim.music_queue.clear()
	if not before.is_empty():
		_corrected(before)
	client.stepped = confirmed
	frame_us = Time.get_ticks_usec() - t0
	if frame_us > max_frame_us:
		worst = "%d us: %d steps, %d snapshots, %d restores" % [frame_us, n, took, rollbacks - rolled]
	max_frame_us = maxi(max_frame_us, frame_us)
	total_us += frame_us
	frames += 1
	return n

## where everybody is
func _places() -> PackedVector3Array:
	var out := PackedVector3Array()
	for e in game.sim.entities:
		out.append(Vector3(e.x / 65536.0, e.y / 65536.0, e.z / 65536.0))
	return out

## played again up to the step the picture showed: what the rollback changed there
func _corrected(before: PackedVector3Array) -> void:
	var now := _places()
	for i in now.size():
		correction.append(before[i] - now[i])
	before.clear()

## the first played step with a row that differs from the settled one of its seat, -1: none
func _first_wrong() -> int:
	var wrong := -1
	for seat in client.seats:
		var rows: PackedInt32Array = client.sealed[seat]
		var last := mini(rows.size(), game.steps)
		for t in range(maxi(_checked[seat], confirmed), last):
			var was = played.get(t)
			if was != null and was[seat] != rows[t]:
				mispredicted[seat] += 1
				if wrong < 0 or t < wrong:
					wrong = t
		# (after a rollback every step is played on the settled rows there are)
		_checked[seat] = maxi(_checked[seat], last)
	return wrong

## the played steps whose rows are all sealed now, and were right
func _confirm(held: int) -> void:
	while confirmed <= held and confirmed < game.steps:
		played.erase(confirmed)
		confirmed += 1
		_digest_confirmed(confirmed - 1)
		_forget_before(confirmed)

## back to the newest snapshot at or before step t (every row settled so far of the steps before t
## is the one they were played on)
func _roll_back(t: int) -> void:
	var at := -1
	for k in snaps:
		if k <= t and k > at:
			at = k
	assert(at >= 0, "rollback: no snapshot at or before step %d" % t)
	var keep := game.speech.heard
	var r0 := Time.get_ticks_usec()
	snaps[at].restore(game)
	restore_us += Time.get_ticks_usec() - r0
	game.speech.heard = keep            # sentences not taken yet stay; the snapshot's are old
	game.sim.sfx_queue.clear()
	game.sim.music_queue.clear()
	for k in snaps.keys():
		if k > at:
			snaps.erase(k)
	for k in played.keys():
		if k >= at:
			played.erase(k)
	for k in digests.keys():
		if k >= at:
			digests.erase(k)
	confirmed = mini(confirmed, at)     # (a seat's row may be settled, and wrong, beyond the sealed steps)
	rollbacks += 1

## drops the snapshots no rollback can need: all before the newest one at or before step c
func _forget_before(c: int) -> void:
	if not snaps.has(c):
		var newest := -1
		for k in snaps:
			if k <= c and k > newest:
				newest = k
		c = newest
	for k in snaps.keys():
		if k < c:
			snaps.erase(k)

func _step(t: int, rows: Array) -> void:
	game.step(rows)
	if (t + 1) % NetClient.DIGEST_EVERY == 0:
		var d0 := Time.get_ticks_usec()
		digests[t] = SimDigest.of(game.sim) & 0xffffffff
		digest_us += Time.get_ticks_usec() - d0

## a confirmed step: its digest goes to the authority (in the next ACK)
func _digest_confirmed(t: int) -> void:
	if digests.has(t):
		client.digest_tick = t
		client.digest = digests[t]
		for k in digests.keys():
			if k <= t:
				digests.erase(k)

func _sealed_rows(t: int) -> Array:
	var r := []
	for seat in client.seats:
		r.append(client.sealed[seat][t])
	return r

## the rows to play step t on: a sealed row where the seat has one; the player's own row as sent;
## another seat's last sealed row (Predict), without its command
func _predicted_rows(t: int) -> Array:
	var r := []
	for seat in client.seats:
		var have: PackedInt32Array = client.sealed[seat]
		if have.size() > t:
			r.append(have[t])
		elif seat == client.seat and client.own.has(t):
			r.append(client.own[t])
		else:
			var last := have[have.size() - 1] if have.size() > 0 else 8
			r.append(last & (0xFF if predict == Predict.REPEAT else 0x0F))
	return r
