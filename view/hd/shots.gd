extends RefCounted
# The three shots of the live skaters: how he stands and where his stick goes. Four moments each, from
# models in Blender after photos of NHL players. In all of them the weight goes from the rear leg to the
# front one and the rear skate leaves the ice.
#   The slapshot: the stick goes back about as high as his head and comes down behind the puck.
#   The wrist shot, for a shot let go early: the blade stays by the puck, he pushes it and points after it.
#   The backhand: the same on the other side, with the back of the blade.
# Everybody here shoots left. Seen from behind him, facing the puck, he has the net on his right, and on his
# left for a backhand. live.gd turns him. When he shoots, and what comes of it, is the match's own.
const UP := Vector3(0, .854, .52)       # as in live.gd
const AWAY := Vector3(0, .52, -.854)
const STICK := 23.0
# Hips; the way his spine goes; how far his chest is turned to the net and how far the lower shoulder hangs; the
# front and the rear skate; how far his face is turned to the net; the top hand, the line of the stick, how far
# down it the other hand is. To the net, to the puck, up.
# After any of them: the rear skate is down again and the blade comes back to the ice before him.
const EASE := [Vector3(2.20, -1.10, 11.50), Vector3(0.24, 0.42, 0.88), 0.75, 0.08, Vector3(4.00, 0.60, 1.70), Vector3(-3.60, -1.60, 1.80), 1.10,
	Vector3(3.00, 4.80, 10.40), Vector3(0.62, 0.62, -0.42), 7.8]
const EASE_BACK := [Vector3(2.20, -1.00, 11.60), Vector3(0.24, 0.42, 0.88), 0.55, 0.0, Vector3(4.00, 0.60, 1.70), Vector3(-3.60, -1.40, 1.80), 1.10,
	Vector3(-1.00, 5.20, 10.40), Vector3(0.70, 0.54, -0.42), 8.0]
const SLAP := [
	[Vector3(-1.20, -2.04, 11.49), Vector3(0.10, 0.29, 1.00), -0.62, -0.20, Vector3(4.30, 1.20, 1.70), Vector3(-4.30, -0.20, 1.70), 0.30,
		Vector3(-0.32, 5.92, 10.98), Vector3(-0.64, 0.15, 0.75), 11.5],
	[Vector3(0.20, -1.90, 11.08), Vector3(0.05, 0.55, 0.83), -0.25, 0.40, Vector3(4.30, 1.10, 1.70), Vector3(-5.00, -0.60, 1.70), 0.20,
		Vector3(2.42, 5.55, 9.50), Vector3(-0.98, 0.13, -0.13), 9.6],
	[Vector3(1.40, -2.01, 9.95), Vector3(0.10, 0.81, 0.60), 0.12, 0.58, Vector3(4.40, 0.90, 1.70), Vector3(-6.00, -1.00, 2.00), 0.25,
		Vector3(9.38, 2.66, 10.91), Vector3(-0.54, 0.67, -0.51), 8.4],
	# Through the puck, low and with long arms; then the stick goes up after it, his chest to the net...
	[Vector3(2.30, -1.30, 10.20), Vector3(0.28, 0.60, 0.74), 0.60, 0.22, Vector3(4.30, 0.70, 1.70), Vector3(-6.20, -1.90, 2.90), 0.80,
		Vector3(4.40, 4.40, 10.60), Vector3(0.62, 0.66, -0.42), 7.8],
	[Vector3(3.10, -0.70, 11.10), Vector3(0.30, 0.36, 0.88), 1.15, -0.12, Vector3(4.20, 0.60, 1.70), Vector3(-6.20, -3.00, 4.80), 1.35,
		Vector3(2.60, 5.00, 12.40), Vector3(0.88, 0.34, 0.26), 7.8],
	EASE]
const WRIST := [
	[Vector3(-1.80, -0.06, 11.00), Vector3(-0.02, 0.57, 0.82), -0.35, 0.54, Vector3(4.00, 0.80, 1.70), Vector3(-3.90, -0.40, 1.70), 0.40,
		Vector3(0.31, 5.48, 9.91), Vector3(-0.77, 0.43, -0.47), 6.8],
	[Vector3(0.40, -0.98, 10.13), Vector3(0.08, 0.63, 0.78), 0.00, 0.60, Vector3(4.20, 0.80, 1.70), Vector3(-4.60, -0.60, 1.70), 0.50,
		Vector3(1.86, 5.00, 9.76), Vector3(-0.49, 0.74, -0.46), 6.8],
	[Vector3(2.20, -0.48, 10.96), Vector3(0.22, 0.63, 0.74), 0.45, 0.10, Vector3(4.20, 0.70, 1.70), Vector3(-5.80, -1.60, 2.60), 0.90,
		Vector3(2.47, 3.99, 9.59), Vector3(0.16, 0.89, -0.43), 6.8],
	[Vector3(3.00, -0.90, 11.50), Vector3(0.42, 0.50, 0.74), 0.90, -0.04, Vector3(4.20, 0.60, 1.70), Vector3(-6.60, -2.60, 4.80), 1.25,
		Vector3(2.36, 5.93, 12.19), Vector3(0.90, 0.38, -0.20), 7.7],
	EASE]
const BACK := [
	[Vector3(-1.60, -0.97, 10.85), Vector3(-0.05, 0.61, 0.79), -0.55, -0.06, Vector3(4.00, 0.80, 1.70), Vector3(-3.90, -0.40, 1.70), 0.30,
		Vector3(-2.39, 4.95, 10.31), Vector3(0.09, 0.87, -0.49), 6.8],
	[Vector3(0.20, -0.92, 10.23), Vector3(0.05, 0.67, 0.75), -0.10, -0.15, Vector3(4.20, 0.80, 1.70), Vector3(-4.60, -0.60, 1.70), 0.50,
		Vector3(-4.35, 3.65, 10.45), Vector3(0.43, 0.76, -0.49), 7.8],
	[Vector3(2.00, 0.00, 10.97), Vector3(0.20, 0.60, 0.77), 0.35, -0.18, Vector3(4.20, 0.70, 1.70), Vector3(-5.60, -1.50, 2.40), 0.90,
		Vector3(-2.10, 4.99, 9.58), Vector3(0.77, 0.48, -0.43), 6.8],
	[Vector3(2.80, -1.11, 12.09), Vector3(0.36, 0.46, 0.79), 0.80, -0.14, Vector3(4.20, 0.60, 1.70), Vector3(-6.20, -2.40, 4.00), 1.25,
		Vector3(0.31, 6.07, 11.17), Vector3(0.91, 0.39, 0.14), 8.0],
	EASE_BACK]
# The bodies in the library: the wind up from standing by the puck to the top, the way down and past the
# puck, the push of a wrist shot, the backhand. The shot, two of its moments, how far from one to the other.
const UPWARD := 4
const BODIES := [[0, 0.0], [0, .33], [0, .67], [0, 1.0],
	[1, 1.0], [1, 2.0], [1, 2.5], [1, 3.0], [1, 3.5], [1, 4.0], [1, 4.33], [1, 4.67], [1, 5.0],
	[2, 1.0], [2, 2.0], [2, 2.5], [2, 3.0], [2, 3.33], [2, 3.67], [2, 4.0],
	[3, 0.0], [3, 1.0], [3, 2.0], [3, 2.5], [3, 3.0], [3, 3.33], [3, 3.67], [3, 4.0]]

var first := -1             # the first of the bodies in live.gd's library

func extend(live) -> void:
	first = live.table.size() / 4
	live.lib.resize((first + BODIES.size()) * live.PARTS * 16)
	for k in BODIES.size():
		live.table.append_array(PackedFloat32Array([.36, 0, 3, 120]))
		var way: int = BODIES[k][0]
		var at: float = BODIES[k][1]
		body(live, first + k, mixed(WRIST[0], SLAP[0], at) if way == 0 else moment([SLAP, SLAP, WRIST, BACK][way], at), -1.0 if way == 3 else 1.0)

static func mixed(a: Array, b: Array, by: float) -> Array:
	var out := []
	for n in a.size():
		out.append(lerp(a[n], b[n], by))
	return out

static func moment(keys: Array, at: float) -> Array:
	var k := mini(int(at), keys.size() - 2)
	return mixed(keys[k], keys[k + 1], at - k)

func has(p: int) -> bool:
	return p >= first and p < first + BODIES.size()

# Let go before the stick was up: a wrist shot.
static func quick(m) -> bool:
	return m.high < .45 and m.did != 2      # a one-timer is always struck

# How far he is after the puck has gone, in moments of his shot: 2.0 on the puck, the last but one the end of
# the swing. He holds that for a blink, and lets the stick come down before the match has done with him.
static func after(m, moments: int) -> float:
	var t: float = m.clock - 7.0
	var end := moments - 2
	var goes: float
	if end == 4:
		goes = 2.0 + t / .7 if t < .7 else 3.0 + slowing((t - .7) / 1.9)
	else:
		goes = 2.0 + slowing(t / 1.9)
	# A soft one ends lower.
	goes = minf(goes, lerpf(end - .3, end, m.hard))
	return lerpf(goes, end + 1.0, smoothstep(3.0, 5.6, t))

static func slowing(t: float) -> float:
	return 1.0 - pow(1.0 - clampf(t, 0.0, 1.0), 2)

# His body for m.clock.
func pose(m) -> int:
	var t: float = m.clock
	var way := 3 if not m.from_left else (2 if quick(m) else 1)
	if m.from_left and t < 7.0 and (t < 4.6 or t < m.turned):
		return first + clampi(roundi(m.high * (UPWARD - 1)), 0, UPWARD - 1)
	var at := 0.0
	if t < 7.0:
		at = (0.0 if t < 4.6 and way == 3 else 1.0) if t < 6.4 else 2.0
	else:
		at = after(m, [SLAP, SLAP, WRIST, BACK][way].size())
	var best := -1
	for k in range(UPWARD, BODIES.size()):
		if BODIES[k][0] == way and (best < 0 or absf(BODIES[k][1] - at) < absf(BODIES[best][1] - at)):
			best = k
	return first + best

func body(live, which: int, key: Array, net: float) -> void:
	var i: int = which * live.PARTS * 16
	var on := Vector3(net, 0, 0)
	var spot := func(v: Vector3) -> Vector3: return on * v.x + AWAY * v.y + UP * v.z
	var left := Vector3(-1, 0, 0)
	var hips: Vector3 = spot.call(key[0])
	var back: Vector3 = spot.call(key[1]).normalized()
	var twist: float = key[2] * net             # to his right
	var chest := AWAY.slide(back).normalized()
	var wide := left.slide(back)
	wide = wide.slide(chest).normalized().rotated(back, -twist)
	chest = chest.rotated(back, -twist)
	wide = (wide - back * float(key[3]) * net).normalized()
	chest = chest.slide(wide).normalized()
	var look: float = key[6]
	var face := (AWAY * cos(look) + on * sin(look) - UP * .14).normalized()
	var nape := (back + UP).normalized()
	# The hips turn half as far as the shoulders.
	var way := AWAY * cos(twist * .5) - left * sin(twist * .5)
	var side := UP.cross(way)
	var roots: Array = live.stance.trunk(live, i, hips, back, wide, way, nape, face)
	var top: Vector3 = spot.call(key[7])
	var line: Vector3 = spot.call(key[8]).normalized()
	for s in 2:
		var out := 1.0 if s == 0 else -1.0
		var front: bool = (s == 1) == (net > 0)
		var foot: Vector3 = spot.call(key[4] if front else key[5])
		# The front skate points half to the net, the rear one to the puck.
		var open: float = (.8 if front else .1) + key[2] * .25
		var toe := AWAY * cos(open) + on * sin(open)
		toe = (toe - UP * clampf((foot.dot(UP) - 1.9) / 2.0, 0.0, 1.0) * .55).normalized()
		live.stance.legs(live, i, s, hips + side * out * 1.95, foot, toe, way, AWAY + on * (.35 if front else .15))
		var shoulder: Vector3 = roots[s] + (chest * .7 - back * .5 if s == 0 else Vector3.ZERO)
		live.stance.rest(live, i, s, shoulder, top - line * .7 if s == 1 else top + line * float(key[9]), chest, side * out)
	live.stance.stick(live, i, top, line)

# Where he looks, clockwise from away: across the way of the puck, and some of the way to a puck that
# lies more towards the net or behind him.
func facing(m) -> float:
	var frame := axes(m)
	return atan2(frame[1].x, frame[1].dot(AWAY))

# To the net and to the puck for him as he is turned, and as the shot goes.
static func axes(m) -> Array:
	var along: Vector3 = (Vector3(m.to.x, 0, 0) + AWAY * m.to.y).normalized()
	var out := UP.cross(along) * (1.0 if m.from_left else -1.0)
	var puck: Vector3 = Vector3(m.spot_hit.x, 0, 0) + AWAY * m.spot_hit.y
	var by := clampf(atan2(puck.dot(along), puck.dot(out)), -.5, 1.3) * .6
	return [along * cos(by) - out * sin(by), out * cos(by) + along * sin(by), along, out]

# The top hand, the line of the stick, how long it is for the camera and how far down it the lower hand is.
# On the puck the stick is drawn from the hand to the puck, whatever the places of the match make of its length.
func stick(m, shoulder: Vector3, other: Vector3, feet: float, live) -> Array:
	var way := axes(m)
	var on: Vector3 = way[0]
	var out: Vector3 = way[1]
	var along: Vector3 = way[2]
	var t: float = m.clock
	var up: float = m.high * live.drop(m) if t < 7.0 else 0.0
	var down := 0.0             # from the top to the puck
	if t < 7.0 and t > m.turned:
		down = pow((t - m.turned) / maxf(7.0 - m.turned, .1), 2)
	var key: Array
	var keys: Array = BACK if not m.from_left else (WRIST if quick(m) else SLAP)
	if t >= 7.0:
		var at := after(m, keys.size())
		var k := mini(int(at), keys.size() - 2)
		key = held(keys[k], keys[k + 1], at - k)
	elif not m.from_left:
		key = held(BACK[0], BACK[1], down * 2.0) if down < .5 else held(BACK[1], BACK[2], down * 2.0 - 1.0)
	else:
		key = held(WRIST[0], SLAP[0], m.high)
		if down > 0:
			key = held(key, keys[1], down * 2.0) if down < .5 else held(keys[1], keys[2], down * 2.0 - 1.0)
	var fist: Vector3 = FOOT + on * key[0].x + out * key[0].y + UP * key[0].z
	# With his shoulders where they are now, and never above them.
	fist = fist.lerp(shoulder + (fist - shoulder).limit_length(8.5), .8)
	fist -= UP * maxf((fist - shoulder).dot(UP) + 2.0, 0.0)
	var line: Vector3 = (on * key[1].x + out * key[1].y + UP * key[1].z).normalized()
	if t >= 7.0:
		# After the puck, low or high as it goes.
		line = (line + UP * (.34 * m.lift - .12) * smoothstep(7.2, 8.4, t) * smoothstep(12.0, 10.0, t)).normalized()
	elif up > 0:
		# Drawn back straight at the camera, the blade would lie on his helmet: it goes past it, on its own side.
		var crown := (shoulder + other) * .5 + UP * 4.6
		var blade := fist + line * STICK
		var by := Vector2(blade.x - crown.x, blade.y - crown.y)
		if blade.z > crown.z and by.length() < CLEAR:
			blade.x += (CLEAR - by.length()) * 1.3 * smoothstep(0.0, .5, up) * (1.0 if other.x > shoulder.x else -1.0)
			line = (blade - fist).normalized()
	# On the puck? A blade in the air is not; one that waits for a pass is behind the place.
	var on_it := 1.0 - smoothstep(.0, .35, up) if t < 7.0 else 1.0 - minf((t - 7.0) / .5, 1.0)
	var spot := Vector3(m.spot_hit.x, m.spot_hit.y, (feet - m.spot_hit.y) * 1.642)
	if not m.from_left:
		on_it = 1.0 if t < 7.0 else on_it
		spot -= along * (8.0 if m.did == 2 else 1.2) * up
	elif t < 7.0:
		# A puck behind his own body: the blade leaves it at once, to his side, where it is seen.
		var behind := smoothstep(13.0, 9.0, absf(spot.x - live.hips_at.x)) * smoothstep(3.0, 7.0, spot.y - feet)
		on_it *= 1.0 - behind * (1.0 - down)
	var long := STICK
	for n in 3:
		var hold: Vector3 = fist + line * float(key[2])
		var short: float = hold.distance_to(other) - live.REACH
		if short > 0:
			fist += (other - hold).normalized() * short
		fist = live.held_by(shoulder, live.in_front(fist, 1.4))
		if on_it > 0:
			var lies := (spot - fist).slide(UP).normalized()
			var to_puck: Vector3 = spot - along * 1.6 - lies * live.BLADE_LONG * .5 - fist
			line = line.slerp(to_puck.normalized(), on_it).normalized()
			long = lerpf(STICK, clampf(to_puck.length(), 18.0, 27.0), on_it)
	return [fist, line, long, key[2]]

const FOOT := Vector3(.5, -.5, 0)
const CLEAR := 8.0      # from the middle of his head to the blade, as the camera sees them

static func held(a: Array, b: Array, by: float) -> Array:
	return [a[7].lerp(b[7], by) if a.size() > 3 else a[0].lerp(b[7], by),
		(a[8] if a.size() > 3 else a[1]).normalized().slerp(b[8].normalized(), by),
		lerpf(a[9] if a.size() > 3 else a[2], b[9], by)]
