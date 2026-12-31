extends RefCounted
# The referee's signals. The match has a few pictures for each; here the same man who skates makes them, with
# the hands of the rule book: a fist into the palm for boarding, fists that roll for charging, and so on.
# It only draws: which signal, and when each part of it comes, is the frame the match shows.
const UP := Vector3(0, .854, .52)       # as in live.gd
const AWAY := Vector3(0, .52, -.854)
const Hands := preload("res://view/hd/hands.gd")
enum {PLANTED, STOOPS, REACHES, BODIES}
# Hips (forward, up), how far he leans, his skates (left, forward, up), how far his toes turn out.
const STANDS := [
	[-.2, 13.5, .10, Vector3(3.7, .5, 1.7), Vector3(-3.7, .1, 1.7), .34],
	[-1.6, 12.3, .62, Vector3(3.5, -.4, 1.7), Vector3(-3.3, 1.6, 1.7), .26],
	[-3.4, 8.9, 1.12, Vector3(3.2, -4.6, 1.9), Vector3(-2.6, 2.6, 1.7), .18]]
# Where the hands are, from their own shoulders: out to the side, forward, up. The left one, then the right.
const HANG := Vector3(1.5, 1.2, -8.4)
const FRAMES := {
	847: [HANG, HANG], 705: [HANG, HANG],
	859: [HANG, Vector3(3.4, 3.6, -2.0)], 860: [HANG, Vector3(8.9, .9, -.2)],                           # roughing
	863: [], 864: [], 865: [],                                                                          # charging
	852: [Vector3(.4, 7.5, -3.4), Vector3(-4.6, 5.2, 2.2)], 853: [Vector3(.4, 7.5, -3.4), Vector3(-6.3, 5.4, -2.5)],    # slashing
	854: [Vector3(-1.2, 3.4, -2.6), Vector3(-1.2, 3.4, -2.6)], 855: [Vector3(-.8, 8.5, -2.0), Vector3(-.8, 8.5, -2.0)], # cross-checking
	850: [Vector3(-.4, 7.9, -2.4), Vector3(-.4, 7.9, -2.4)], 851: [Vector3(-1.5, 3.7, -5.6), Vector3(-1.5, 3.7, -5.6)], # hooking
	861: [HANG, Vector3(.6, 4.6, -5.6)], 862: [HANG, Vector3(.6, 4.6, -5.6)],                           # tripping
	857: [Vector3(-4.7, 3.5, -1.5), Vector3(-4.7, 4.9, -1.7)],                                          # interference
	856: [Vector3(-3.3, 5.6, -2.7), Vector3(-4.9, 5.7, -3.3)],                                          # holding
	1131: [Vector3(-1.9, 4.4, -2.4), Vector3(-1.9, 4.4, -2.4)],                                         # high-sticking
	1132: [Vector3(-6.5, 3.9, 1.9), Vector3(.2, 3.7, 4.3)], 1133: [Vector3(-6.3, 4.7, .5), Vector3(.2, 4.5, 2.9)],
	848: [Vector3(-1.0, 6.2, -2.5), Vector3(-1.4, 3.6, -1.6)], 849: [Vector3(-1.0, 6.2, -2.5), Vector3(-4.0, 5.6, -2.5)],   # boarding
	1128: [Vector3(-.4, 5.2, -1.6), HANG], 1129: [Vector3(.2, 5.2, 2.9), Vector3(-3.6, 4.6, -4.4)],     # elbowing
	1130: [Vector3(.2, 5.2, 2.9), Vector3(-6.7, 4.4, -2.2)],
	858: [], 703: [], 704: [], 711: [], 712: []}                                                       # misconduct, and pointing
# Those he does twice while the match holds the picture: where the hands go back to, and how long one takes.
const AGAIN := {849: [848, 13.0], 855: [854, 13.0], 851: [850, 13.0], 853: [852, 13.0], 1130: [1129, 10.0], 862: [861, 12.0]}
const POINTS := [0xc1b, 0x1083]         # the animations in which 703 and 711 begin to point, not to drop a puck
const FETCHES := 691                    # eight frames, one for each heading, of him picking the puck up

var first := -1
var frame := -1
var since := 0.0

func extend(live) -> void:
	first = live.table.size() / 4
	for key in STANDS:
		body(live, key)

# One more pose at the end of the model's own: a man who stands as `key` says.
func body(live, key: Array) -> void:
	var i: int = live.table.size() / 4 * live.PARTS * 16
	live.lib.resize(i + live.PARTS * 16)
	live.table.append_array(PackedFloat32Array([.4, 0, 3, 0]))
	var side := Vector3(1, 0, 0)
	var hips: Vector3 = live.stance.spot(Vector3(0, key[0], key[1]))
	var lean: float = key[2]
	var crane := lean * .55 + .04
	var roots: Array = live.stance.trunk(live, i, hips, UP * cos(lean) + AWAY * sin(lean), -side, AWAY, UP * cos(crane) + AWAY * sin(crane), AWAY * .98 + UP * (.22 - .7 * maxf(lean - .1, 0.0)))
	for s in 2:
		var out := -1.0 if s == 0 else 1.0
		var toe: Vector3 = (AWAY * cos(key[5]) + side * out * sin(key[5])).normalized()
		live.stance.legs(live, i, s, hips + side * out * 1.95, live.stance.spot(key[3 + s]), toe, AWAY, AWAY + side * out * .35)
		live.stance.rest(live, i, s, roots[s], roots[s] - UP * 8.0, AWAY, side * out)
	live.stance.stick(live, i, hips, -UP)

# His pose for a signal, or -1. Sets where he faces.
func judge(live, m, actor, f: int, step: float) -> int:
	var fetches := f >= FETCHES and f < FETCHES + 8
	if not fetches and not FRAMES.has(f) or (f == 703 or f == 711) and not (actor is Entity and actor.anim in POINTS):
		frame = -1
		return -1
	if f != frame or step < since:
		frame = f
		since = step
	if fetches:
		m.facing = wrapf((8 - (f - FETCHES)) % 8 * PI / 4, -PI, PI)
		return first + REACHES
	if f == 703 or f == 704 or f == 711 or f == 712:
		m.facing = PI / 2 if f < 710 else -PI / 2
		return first + PLANTED
	m.facing = PI
	return first + (STOOPS if f == 861 or f == 862 else PLANTED)

# Where the palm of arm `s` is and which way its elbow goes. `knee` and `skate` are those of his right leg.
func palm(s: int, root: Vector3, out: Vector3, front: Vector3, hips: Vector3, knee: Vector3, skate: Vector3, step: float) -> Array:
	var bend := out * 1.0 - UP * .7
	var t := step - since
	if frame >= FETCHES and frame < FETCHES + 8:
		if s == 0:
			return [root + (front * 3.0 - UP * 6.4 + out * .8), out - front * .4]
		return [skate + front * 4.6 - out * .6 - UP * .5, out * .8 - front * .6]
	match frame:
		703, 711, 704, 712:
			# The arm on the camera's side.
			if out.z < 0:
				return [root + turned(HANG, out, front), out * .6 - front]
			if frame == 703 or frame == 711:
				return [root + turned(Vector3(-.4, 5.0, -3.6), out, front), out * .5 - UP]
			return [root + turned(Vector3(-.2, 9.0, -.9), out, front), out * .5 - UP]
		858:
			return [hips + out * 3.7 + UP * 1.7 + front * .9, out - front * .5]
		863, 864, 865:
			# From the step alone, so that the three frames are one roll.
			var by := step * .24 + s * PI
			return [root + turned(Vector3(-2.7, 5.9, -3.4), out, front) + (front * cos(by) + UP * sin(by)) * 1.9, bend]
	var at: Vector3 = FRAMES[frame][s]
	var there := root + turned(at, out, front)
	if s == 1 and (frame == 861 or frame == 862):
		there = knee + front * 2.0 + out * .5 + UP * (.8 if frame == 861 else -1.0)
	if AGAIN.has(frame):
		var back: Array = AGAIN[frame]
		if fposmod(t, back[1]) > back[1] * .62 and t < back[1] * 1.7:
			var from := root + turned(FRAMES[back[0]][s], out, front)
			there = there.lerp(from, .75)
	if at == HANG:
		bend = out * .7 - front
	elif frame == 1132 or frame == 1133:
		bend = out * .8 - UP - front * .3
	elif s == 0 and (frame == 1129 or frame == 1130):
		bend = -UP + front * .3
	return [there, bend]

# Closed, open or pointing, and where the back of the hand faces.
func hand(s: int, out: Vector3, front: Vector3) -> Array:
	match frame:
		703, 704, 711, 712:
			if out.z >= 0:
				return [Hands.POINT if frame == 704 or frame == 712 else Hands.OPEN, UP]
		848, 849:
			if s == 0:
				return [Hands.OPEN, out + UP * .3]      # the palm the fist goes into
		852, 853:
			if s == 1:
				return [Hands.OPEN, out + UP * .2]      # the edge of it on the other arm
		1128, 1129, 1130, 856:
			if s == 1:
				return [Hands.OPEN, out + front * .5]
		857: return [Hands.OPEN, front]
		858: return [Hands.OPEN, out + front * .6]
		861, 862:
			if s == 1:
				return [Hands.OPEN, front + out * .4]
	return [Hands.FIST, Vector3.ZERO]

static func turned(v: Vector3, out: Vector3, front: Vector3) -> Vector3:
	return (out * v.x + front * v.y + UP * v.z).limit_length(9.05)
