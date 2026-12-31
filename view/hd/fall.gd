extends RefCounted
# A man who falls. The small pictures of the match tell which way he goes down, but the poses read from
# them float: a shoulder or a leg stays in the air. Here he lies flat, chest, thighs and skates on the ice.
# It only draws: when he falls, how long he lies and where is the match's own.
const UP := Vector3(0, .854, .52)       # as in live.gd
const AWAY := Vector3(0, .52, -.854)
enum {KNEES, PRONE, SEAT, SUPINE, HURT, HURT_ON, SIDE, SIDE_L}
# Everything as (left, forward, up). Hips, spine, chest, nape, face; skates, where the knees bend to and
# the toes point; palms, elbows; the way of the stick from his right hand; the frame he counts as.
const BODIES := [
	# On hands and knees, down or up again.
	[Vector3(0, -4.6, 5.2), Vector3(0, .93, .36), Vector3(0, .36, -.93), Vector3(0, .8, .6), Vector3(0, .9, -.4),
		[Vector3(2.6, -9.6, .5), Vector3(-2.4, -10.2, .5)], [Vector3(.1, .7, -.7), Vector3(-.1, .7, -.7)], [Vector3(.5, -.5, -.6), Vector3(-.5, -.5, -.6)],
		[Vector3(4.6, 5.0, .2), Vector3(-4.8, 6.0, .3)], [Vector3(1, -.6, .2), Vector3(-1, -.6, .2)], Vector3(.10, 1, -.055), 305],
	# Flat on his front.
	[Vector3(0, -5.0, 1.6), Vector3(0, 1, .02), Vector3(0, .02, -1), Vector3(0, 1, .06), Vector3(.72, .25, -.5),
		[Vector3(3.0, -17.4, .5), Vector3(-2.7, -17.6, .5)], [Vector3(.6, 0, -.6), Vector3(-.6, 0, -.6)], [Vector3(.93, -.2, -.3), Vector3(-.93, -.2, -.3)],
		[Vector3(6.4, 8.2, .0), Vector3(-5.4, 10.2, .1)], [Vector3(1, -.2, -.1), Vector3(-1, -.2, -.1)], Vector3(.06, 1, -.04), 306],
	# Sitting, his hands behind him.
	[Vector3(0, -4.4, 1.7), Vector3(0, -.62, .78), Vector3(0, .78, .62), Vector3(0, .1, 1), Vector3(0, 1, -.1),
		[Vector3(3.4, 7.2, 1.5), Vector3(-3.0, 6.4, 1.5)], [Vector3(.2, .2, 1), Vector3(-.2, .2, 1)], [Vector3(.4, .3, .86), Vector3(-.4, .3, .86)],
		[Vector3(6.2, -11.2, .1), Vector3(-6.6, -10.4, .2)], [Vector3(.5, -1, .3), Vector3(-.5, -1, .3)], Vector3(-.75, .66, -.05), 273],
	# Flat on his back.
	[Vector3(0, -5.0, 1.6), Vector3(0, -1, .02), Vector3(0, .02, 1), Vector3(0, -1, .04), Vector3(.3, 0, .95),
		[Vector3(3.2, 7.5, 1.0), Vector3(-2.9, 7.7, 1.0)], [Vector3(.5, 0, .8), Vector3(-.5, 0, .8)], [Vector3(.6, .2, .76), Vector3(-.6, .2, .76)],
		[Vector3(9.8, -8.6, .0), Vector3(-9.4, -9.4, .1)], [Vector3(.2, 1, -.2), Vector3(-.2, 1, -.2)], Vector3(-.5, -.86, -.04), 274],
	# Hurt: a knee drawn up, a hand on it, the other arm out.
	[Vector3(0, -5.0, 1.6), Vector3(.06, -1, .02), Vector3(.05, .02, 1), Vector3(0, -1, .10), Vector3(.62, .1, .78),
		[Vector3(3.0, 1.2, 1.7), Vector3(-3.0, 7.6, 1.0)], [Vector3(.12, .2, 1), Vector3(-.5, 0, .8)], [Vector3(.2, .97, .1), Vector3(-.6, .2, .76)],
		[Vector3(4.4, -4.8, 5.4), Vector3(-9.4, -9.2, .1)], [Vector3(1, -.2, -.3), Vector3(-.2, 1, -.2)], Vector3(-.5, -.86, -.04), 274],
	[Vector3(0, -5.0, 1.6), Vector3(.06, -1, .02), Vector3(-.03, .02, 1), Vector3(0, -1, .10), Vector3(.35, .1, .9),
		[Vector3(3.0, 2.0, 1.7), Vector3(-3.0, 7.5, 1.0)], [Vector3(-.06, .2, 1), Vector3(-.5, 0, .8)], [Vector3(.2, .97, .1), Vector3(-.6, .2, .76)],
		[Vector3(4.0, -4.6, 5.2), Vector3(-9.4, -9.2, .1)], [Vector3(1, -.2, -.3), Vector3(-.2, 1, -.2)], Vector3(-.5, -.86, -.04), 274],
	# Down to block a shot: on his right side, his chest to the puck, his legs one on the other.
	[Vector3(0, -8.0, 2.3), Vector3(0, 1, .10), Vector3(1, 0, -.10), Vector3(.1, .86, .5), Vector3(.94, .3, -.1),
		[Vector3(1.6, -20.0, 2.8), Vector3(.2, -20.4, .4)], [Vector3(1, 0, .1), Vector3(1, 0, -.1)], [Vector3(1, -.2, -.1), Vector3(1, -.2, 0)],
		[Vector3(7.2, .8, .0), Vector3(3.4, 7.2, .1)], [Vector3(.1, -1, .4), Vector3(-.4, 1, -.1)], Vector3(.34, .94, -.04), 306],
	# And on his left.
	[Vector3(0, -8.0, 2.3), Vector3(0, 1, .10), Vector3(-1, 0, -.10), Vector3(-.1, .86, .5), Vector3(-.94, .3, -.1),
		[Vector3(-.2, -20.4, .4), Vector3(-1.6, -20.0, 2.8)], [Vector3(-1, 0, -.1), Vector3(-1, 0, .1)], [Vector3(-1, -.2, 0), Vector3(-1, -.2, -.1)],
		[Vector3(-3.4, 7.2, .0), Vector3(-7.4, 2.0, .2)], [Vector3(.4, 1, -.1), Vector3(-.1, -1, .4)], Vector3(-.14, .99, -.05), 306]]

var first := -1

func extend(live) -> void:
	first = live.table.size() / 4
	live.lib.resize((first + BODIES.size()) * live.PARTS * 16)
	var row: PackedFloat32Array = live.now
	live.now = PackedFloat32Array()
	live.now.resize(16 * 6)
	for k in BODIES.size():
		live.table.append_array(PackedFloat32Array([0, .02, 3, 0]))
		body(live, first + k, BODIES[k])
	live.now = row

func has(p: int) -> bool:
	return p >= first and p < first + BODIES.size()

# Frames of the match in which he lies, or is on his way down or up, or sits against the boards.
static func covers(f: int) -> bool:
	return f >= 272 and f < 344 or f >= 632 and f < 644 or f >= 1072 and f < 1104 or f >= 924 and f < 934 or f >= 940 and f < 944

# Which body a frame is, and the way it faces, in eighths of a turn from away.
static func shown(f: int) -> Array:
	if f >= 272 and f < 336 and f % 4 != 0:
		return [([SEAT, SUPINE, SEAT] if f < 304 else [KNEES, PRONE, KNEES])[f % 4 - 1], (f - 272) % 32 / 4]
	if f >= 632 and f < 644:
		return [HURT_ON if (f - 632) % 6 == 4 else HURT, (f - 632) / 6 * 4]
	# Across the way he faced, as he gets up from it afterwards.
	if f >= 1072 and f < 1104 and f % 2 == 1:
		return [SIDE, (f - 1072) / 2 + 2] if f < 1088 else [SIDE_L, (f - 1088) / 2 - 2]
	return []

func map(live) -> void:
	for q in first:
		if int(live.table[q * 4 + 2]) >> 4 != 0:
			continue
		var how := shown(int(live.table[q * 4 + 3]))
		if not how.is_empty():
			live.stand[q] = [first + how[0], wrapf(how[1] * PI / 4, -PI, PI)]
	for k in BODIES.size():
		live.table[(first + k) * 4 + 3] = BODIES[k][11]

static func spot(v: Vector3) -> Vector3:
	return Vector3(-v.x, 0, 0) + AWAY * v.y + UP * v.z

func body(live, which: int, key: Array) -> void:
	var i: int = which * live.PARTS * 16
	var habits = live.habits
	var hips := spot(key[0])
	var back := spot(key[1]).normalized()
	var chest := spot(key[2]).slide(back).normalized()
	var wide := back.cross(chest)               # to his left
	var nape := spot(key[3]).normalized()
	var face := spot(key[4]).normalized()
	var roots: Array = live.stance.trunk(live, i, hips, back, wide, chest, nape, face, .10)
	var crown := nape.slide(face).normalized()
	habits.part(live, i, 3, crown.cross(face) * 1.04, crown * .95, face * .98, hips + back * live.stance.SPINE + nape * live.stance.NECK)
	var line := spot(key[10]).normalized()
	for s in 2:
		var out := wide if s == 0 else -wide
		var root := hips + out * 1.95
		var foot := spot(key[5][s])
		var toe := spot(key[7][s]).normalized()
		live.stance.legs(live, i, s, root, foot, toe, chest, spot(key[6][s]))
		# The sole goes on from the shin, as far as the toe lets it.
		var shin := Vector3(live.lib[i + (12 + s) * 16 + 4], live.lib[i + (12 + s) * 16 + 5], live.lib[i + (12 + s) * 16 + 6])
		var ankle := (-shin).slide(toe).normalized()
		var at: Vector3 = Vector3(live.lib[i + (14 + s) * 16 + 3], live.lib[i + (14 + s) * 16 + 7], live.lib[i + (14 + s) * 16 + 11]) - live.FOOT
		habits.part(live, i, 14 + s, ankle.cross(toe) * .93, ankle * .94, toe * .97, at)
		var shoulder: Vector3 = roots[s]
		var palm := spot(key[8][s])
		live.arm(0, s, shoulder + live.FOOT, (shoulder + palm) * .5 + spot(key[9][s]) * 4.0 + live.FOOT, palm + live.FOOT, line, s == 1, s == 1, out)
	for k in 16 * 6:
		live.lib[i + 4 * 16 + k] = live.now[k]
	live.stance.stick(live, i, spot(key[8][1]), line)
