extends RefCounted
# How a skater stands and strides. The match's pictures were read into poses that bent him over by 75
# degrees from behind and 10 from the front. Here he has the same body whatever way he goes: upright
# when he stands, lower the faster he skates, and deep only for a faceoff. Heights and hands
# are from the approved models in Blender, after photos of NHL players. Everybody here shoots left.
# It only draws: when he strides and where he goes is the match's own.
const UP := Vector3(0, .854, .52)       # as in live.gd
const AWAY := Vector3(0, .52, -.854)
const STICK := 23.0
enum {STAND, GLIDE, SKATE, FAST, CROUCH, TALL, OVER}    # the last two are the referee's: whatever his speed, and over the dot
# Hips (forward, up) and how far he leans; how far the lower hand's shoulder drops; how long his strides
# are; the top hand and the heel of the blade (left, forward, up); how far down the shaft the lower hand is.
const LEVELS := [
	[-.3, 13.7, .20, .45, .25, Vector3(-5.3, 3.5, 13.1), Vector3(12.3, 7.5, -.9), 6.8],
	[-.8, 13.2, .33, .5, .55, Vector3(-5.8, 3.5, 12.5), Vector3(12.0, 7.8, -.9), 7.3],
	[-1.4, 12.7, .49, .6, .8, Vector3(-6.3, 3.9, 11.9), Vector3(11.7, 8.6, -.9), 8.1],
	[-1.9, 12.0, .68, .6, 1.0, Vector3(-7.0, 4.7, 10.9), Vector3(11.3, 9.6, -.9), 8.8],
	[-3.5, 11.3, 1.00, .3, 0.0, Vector3(-4.6, 5.4, 8.4), Vector3(8.6, 13.6, -.9), 9.5],
	[-.3, 13.7, .16, .45, .6, Vector3(-5.6, 3.8, 13.1), Vector3(12.3, 7.5, -.9), 6.8],
	[-2.4, 12.8, .72, .3, 0.0, Vector3(-5.6, 3.8, 11.1), Vector3(12.3, 7.5, -.9), 6.8]]
# The camera looks down on them: seen from the front the same lean brings the head to the chest and the gloves
# to the shins. The nearer he faces it, the straighter he stands. From behind and from the side; aslant; from the front.
const VIEWS := 3
const FACES := [0, 0, 0, 1, 2, 1, 0, 0]     # which of them each of the eight headings has
const LEANS := [1.0, .84, .64]              # how much of his lean is left...
const RISES := [.04, .18, .30]              # ...how far his knees straighten...
const LIFTS := [.0, .3, .6]                # ...and how much higher he has his hands besides
const GRIPS := [1.0, .90, .78]              # ...and how far down the stick the lower one is
const SHOULDER := 3.15      # from the spine...
const HANGS := 1.3          # ...and down from the neck, along it
const SPINE := 7.7
const NECK := 3.1
const VIGOR := .8           # how far his strides and crossovers go: 1 looks too busy
const TWIST := [.30, .22, .08]  # his chest, towards the top hand, for each of those views: square from the front...
const HANGING := [1.0, .7, .3]  # ...and how much the lower hand's shoulder hangs
const FASTER := [.14, .62, 1.08]        # rink units a step to the next level...
const SLOWER := [.08, .50, .94]         # ...and back
# The match's five frames of a stride, a stop, and what the legs do in a turn to the left and to the right:
# the outer one comes in, steps over the other, and both open again for its next push.
enum {EVEN, PUSH_R, BACK_R, PUSH_L, BACK_L, STOP, IN_L, OVER_L, OPEN_L, IN_R, OVER_R, OPEN_R, LOOKS}
const ROUND := [[PUSH_R, IN_L, OVER_L, OPEN_L], [PUSH_L, IN_R, OVER_R, OPEN_R]]
const BEAT := 11.0          # steps each of those takes, about as long as a frame of the match's stride

const TURN := 1000

var first := -1
var virtual := -1           # the first of the poses for a frame at a level
var frames := {}            # frame of the match -> its place among those, a turn's in all four of its beats

func extend(live) -> void:
	first = live.table.size() / 4
	var bodies := VIEWS * LEVELS.size() * LOOKS
	live.lib.resize((first + bodies) * live.PARTS * 16)
	for view in VIEWS:
		for level in LEVELS.size():
			for look in LOOKS:
				live.table.append_array(PackedFloat32Array([seen(level, view)[7] / STICK, 0, 3, 0]))
				body(live, at(level, look, view), level, look, view)

func at(level: int, look: int, view: int) -> int:
	return first + (view * LEVELS.size() + level) * LOOKS + look

func has(p: int) -> bool:
	return p >= first and p < first + VIEWS * LEVELS.size() * LOOKS

# Which of them he has when he faces that way.
static func view_of(faces: float) -> int:
	return FACES[posmod(roundi(faces / (PI / 4)), 8)]

# A level as he has it from one of those views: his hands go up and back with his shoulders.
static func seen(level: int, view: int) -> Array:
	var key: Array = LEVELS[level].duplicate()
	var was := Vector2(key[0] + SPINE * sin(key[2]), key[1] + SPINE * cos(key[2]))
	key[2] *= LEANS[view]
	key[1] += (13.6 - key[1]) * RISES[view]
	key[0] *= 1.0 - .5 * RISES[view]
	var by := Vector2(key[0] + SPINE * sin(key[2]), key[1] + SPINE * cos(key[2])) - was
	key[7] *= GRIPS[view]
	key[5] += Vector3(0, by.x * .8, by.y * .9 + LIFTS[view])
	return key

# A pose for each frame and level: one of the bodies, turned to the frame's heading.
func map(live) -> void:
	virtual = live.facings.size()
	for f in 160:
		frames[f] = f
	for f in [359, 364]:
		frames[f] = frames.size()
	for beat in 4:
		for f in range(80, 96):
			frames[TURN * (beat + 1) + f] = frames.size()
	for level in LEVELS.size():
		for key in frames:
			var f: int = key % TURN
			var way := 0
			var look := EVEN
			if f < 80:
				way = f % 40 / 5
				look = f % 5
			elif f < 96:
				way = f % 8
				if key >= TURN:
					look = ROUND[int(f >= 88)][key / TURN - 1]
			elif f < 144:
				way = (f - 96) / 6
			elif f < 160:
				way = (f - 144) / 2
				look = STOP
			elif f == 359:
				way = 4
			var faces := wrapf(way * PI / 4, -PI, PI)
			live.table.append_array(PackedFloat32Array([seen(level, FACES[way])[7] / STICK, 0, 3, f]))
			live.facings.append(faces)
			live.stand[virtual + level * frames.size() + frames[key]] = [at(CROUCH if f > 300 else level, look, FACES[way]), faces]

# The pose for him now: the one of the match, at the level of his speed.
func choose(live, m, p: int, step: float, judge := false) -> int:
	if int(live.table[p * 4 + 2]) >> 4 != 0 or p >= first:
		return p
	var f := int(live.table[p * 4 + 3])
	if not frames.has(f):
		return p
	var pace: float = 0.0 if is_nan(m.pace.x) else m.pace.length()
	if m.time < 0:
		m.level = GLIDE
	while m.level < FAST and pace > FASTER[m.level]:
		m.level += 1
	while m.level > STAND and pace < SLOWER[m.level - 1]:
		m.level -= 1
	var level: int = m.level
	if f >= 96 or m.had or live.draw.waited > live.draw.BRACES:
		level = maxi(level, SKATE)      # with the puck, passing and stopping he has his knees bent
	if judge:
		level = TALL if level > STAND else STAND
	var key := f
	if f >= 80 and f < 96:
		key += TURN * (turning(m, int(f >= 88), step) + 1)
	else:
		m.look = f % 5 if f < 80 else EVEN
	return virtual + level * frames.size() + frames[key]

# The match has one frame for a heading in a turn, whatever his legs do. Here they go on from what
# they did last. Which of the four beats it is comes from the step alone, so a pause holds it.
func turning(m, side: int, step: float) -> int:
	var fresh: bool = m.round != side or step < m.round_since or step - m.round_seen > 4.0
	if fresh:
		var outer := PUSH_R if side == 0 else PUSH_L
		m.round_first = 0
		if m.look == outer:
			m.round_first = 1
		elif m.look == outer + 1:
			m.round_first = 2
		elif m.look == PUSH_R or m.look == PUSH_L or m.look == OVER_L or m.look == OVER_R:
			m.round_first = 3
		m.round = side
		m.round_since = step
	m.round_seen = step
	var beat: int = (m.round_first + int((step - m.round_since) / BEAT)) % 4
	m.look = ROUND[side][beat]
	return beat

# A push is the quick part of a stride.
func pushes(p: int) -> bool:
	return has(p) and (p - first) % LOOKS in [PUSH_R, PUSH_L, OVER_L, OVER_R]

static func spot(v: Vector3) -> Vector3:
	return Vector3(-v.x, 0, 0) + AWAY * v.y + UP * v.z

func body(live, which: int, level: int, look: int, view := 0) -> void:
	var key := seen(level, view)
	var stride: float = key[4] * VIGOR
	var left := Vector3(2.7, .9, 1.7)           # skates: left, forward, up
	var right := Vector3(-2.7, -.7, 1.7)
	var toes := [.22, .22]
	var hip := Vector3(0, key[0], key[1])
	if level == CROUCH:
		left = Vector3(4.6, .8, 1.7)
		right = Vector3(-4.6, .4, 1.7)
	elif look == STOP:
		# Both skates across the way he came, his weight behind them.
		left = Vector3(1.6, 2.6, 1.7)
		right = Vector3(-1.4, -1.6, 1.7)
		toes = [-1.05, 1.05]
		hip += Vector3(.2, -.9, -.4)
	elif look >= IN_L:
		# A turn to the left: `right` is the outer leg.
		var beat := (look - IN_L) % 3
		left = [Vector3(1.4, -.2, 1.7), Vector3(-.6 - 1.7 * stride, -.8 - 3.6 * stride, 1.7 + .4 * stride), Vector3(1.6, -.6 - 1.0 * stride, 1.7 + 1.1 * stride)][beat]
		right = [Vector3(-1.9, .2 + 1.2 * stride, 1.7 + 1.3 * stride), Vector3(-.4 + 3.4 * stride, 1.6 + 1.9 * stride, 1.7), Vector3(-1.0, 1.0 + .6 * stride, 1.7)][beat]
		toes = [[.2, .1], [.35, -.15], [.25, .15]][beat]
		hip += Vector3([.2, .5, .2][beat] * stride, 0, -.3 * stride)
		if look >= IN_R:
			var other := left
			left = Vector3(-right.x, right.y, right.z)
			right = Vector3(-other.x, other.y, other.z)
			toes = [toes[1], toes[0]]
			hip.x = -hip.x
	elif look != EVEN:
		var push := look == PUSH_R or look == PUSH_L
		var carries := Vector3(lerpf(2.4, 1.5, stride), lerpf(.9, 2.0, stride) if push else .8 - 1.0 * stride, 1.7)
		var works := Vector3(-2.7 - 4.2 * stride, -.7 - 5.8 * stride, 1.7 + .5 * stride) if push \
				else Vector3(-2.1, -.6 + 1.7 * stride, 1.7 + 1.4 * stride)     # in under him for the next push
		hip += Vector3(.6 * stride, 0, -.35 * stride if push else 0.0)
		left = carries
		right = works
		toes = [.12, .25 + (.6 * stride if push else .1)]
		if look == PUSH_L or look == BACK_L:
			left = Vector3(-works.x, works.y, works.z)
			right = Vector3(-carries.x, carries.y, carries.z)
			toes = [toes[1], toes[0]]
			hip.x = -hip.x
	var i: int = which * live.PARTS * 16
	var side := Vector3(1, 0, 0)
	var lean: float = key[2]
	var hips := spot(hip)
	var back := UP * cos(lean) + AWAY * sin(lean)
	var wide := (-side).rotated(back, -float(TWIST[view]))
	wide = (wide - back * .16 * float(HANGING[view])).normalized()     # the lower hand's shoulder hangs
	var crane := lean * .5 + .22
	var face := AWAY * .98 - UP * .10
	var roots := trunk(live, i, hips, back, wide, AWAY, UP * cos(crane) + AWAY * sin(crane), face)
	var top := spot(key[5])
	var heel := spot(key[6])
	var line := (heel - top).normalized()
	for s in 2:
		var out := -1.0 if s == 0 else 1.0
		var root := hips + side * out * 1.95
		var foot := spot(left if s == 0 else right)
		var toe := (AWAY * cos(toes[s]) + side * out * sin(toes[s])).normalized()
		legs(live, i, s, root, foot, toe, AWAY, AWAY + side * out * .3 + toe * .3)
		var shoulder: Vector3 = roots[s] - back * (float(key[3]) * float(HANGING[view]) if s == 0 else 0.0)
		rest(live, i, s, shoulder, top - line * .7 if s == 1 else top + line * float(key[7]), wide.cross(back), side * out)
	stick(live, i, top, line)

# Hips, spine, neck and head: `back` from the hips to the neck, `wide` from his right shoulder to his left,
# `ahead` where the hips face. A man's back is round, the more the further he bends: his hips tilt less than
# that line and his shoulders more, and live.gdshader draws the spine as that curve. Returns his shoulders.
static func trunk(live, i: int, hips: Vector3, back: Vector3, wide: Vector3, ahead: Vector3, nape: Vector3, face: Vector3, round := -1.0) -> Array:
	var habits = live.habits
	if round < 0:
		round = clampf(.14 + .26 * back.angle_to(UP), 0.0, .38)
	var over := ahead.slide(back).normalized()
	var low := back * cos(round) - over * sin(round)
	var high := back * cos(round) + over * sin(round)
	var front := ahead.slide(low).normalized()
	habits.part(live, i, 0, low.cross(front) * .94, low * .94, front, hips)
	var across := wide.slide(back).normalized()
	habits.part(live, i, 1, across * .94, back * SPINE / 5.64, across.cross(back), hips)
	var neck := hips + back * SPINE
	nape = nape.normalized()
	face = face.normalized()
	var turned := face.slide(nape).normalized()
	habits.part(live, i, 2, nape.cross(turned) * .94, nape * NECK / 3.34, turned, neck)
	var crown := UP.slide(face).normalized() if absf(UP.dot(face)) < .8 else nape.slide(face).normalized()
	habits.part(live, i, 3, crown.cross(face) * 1.04, crown * .95, face * .98, neck + nape * NECK)
	return [neck - high * HANGS + wide * SHOULDER, neck - high * HANGS - wide * SHOULDER]

# Thigh 5.7, shin 7.1.
static func legs(live, i: int, s: int, root: Vector3, foot: Vector3, toe: Vector3, hip_way: Vector3, bends: Vector3) -> void:
	var line := foot - root
	var far := minf(line.length(), 12.7)
	line = line.normalized()
	foot = root + line * far
	var along := (32.5 + far * far - 50.4) / (2 * far)
	var knee := root + line * along + bends.slide(line).normalized() * sqrt(maxf(0, 32.5 - along * along))
	live.habits.bone(live, i, 10 + s, root, knee, 5.22, hip_way)
	live.habits.bone(live, i, 12 + s, knee, foot, 7.87, toe)
	var ankle := UP.slide(toe).normalized()
	live.habits.part(live, i, 14 + s, ankle.cross(toe) * .93, ankle * .94, toe * .97, foot)

# Arms as they are before live.gd works them out.
static func rest(live, i: int, s: int, shoulder: Vector3, palm: Vector3, chest: Vector3, out: Vector3) -> void:
	var elbow := (shoulder + palm) * .5 - chest * 1.6 + out * 1.6
	live.habits.bone(live, i, 4 + s, shoulder, elbow, 5.08, out)
	live.habits.bone(live, i, 6 + s, elbow, palm, 5.08, out)
	live.habits.part(live, i, 8 + s, Vector3(1, 0, 0), UP, -AWAY, palm)

static func stick(live, i: int, top: Vector3, line: Vector3) -> void:
	var x := line.cross(Vector3(.3, .2, 1)).normalized()
	live.habits.part(live, i, 16, x, line * STICK / 24.28, x.cross(line), top)
	var toe: Vector3 = live.blade_way(line, 1.0)
	var rise: Vector3 = live.rise_of(toe, line)
	live.habits.part(live, i, 17, rise, toe, rise.cross(toe), top + line * STICK)
