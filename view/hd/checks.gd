extends RefCounted
# Contact: checks, a cross-check, hooking and holding, a lunge for the puck, blocking a shot, a hit into the
# boards and getting up again. The match has one or two small pictures for each. Here they are bodies of the
# same man who skates, each with a moment before and after, and his arms are worked out like all the others.
# It only draws: who hits whom, when and how long it lasts is the match's own.
const UP := Vector3(0, .854, .52)       # as in live.gd
const AWAY := Vector3(0, .52, -.854)
const STICK := 23.0
enum {BRACE, HIT_L, AFTER_L, HIT_R, AFTER_R, HIP_L, OUT_L, HIP_R, OUT_R, LOAD, PUSH, REACH, PULL, HOLD, STEP, LUNGE,
	SCREEN, LOW, KNEEL, STUNG, RISE, SPLAT, SLUMP, SIT}
# Hips; the way of his back; how far his chest is turned to his right; his face; the left skate, the right one
# (left, forward, up); how far the toes turn out. Then from his shoulders, as his chest is turned: the top hand and
# the way of the stick (right, forward, up), whether the blade lies on the ice, and the other hand: how far
# down the stick, or where it is (left, forward, up).
const BODIES := [
	# Low before a check, his shoulder ready.
	[Vector3(0, -1.6, 11.3), Vector3(.10, .60, .79), .35, Vector3(0, 1, -.06), Vector3(3.4, 1.6, 1.7), Vector3(-3.0, -2.8, 1.7), .3, .4,
		Vector3(1.0, 3.8, -6.0), Vector3(-.74, .55, -.36), false, .40],
	# Through him with the left shoulder, off the rear leg; then up and on.
	[Vector3(1.5, .8, 11.9), Vector3(.40, .50, .77), .75, Vector3(.20, 1, -.1), Vector3(3.0, 3.2, 1.7), Vector3(-2.6, -6.4, 2.1), .15, .7,
		Vector3(.5, 4.6, -5.0), Vector3(-.80, .50, -.22), false, .40],
	[Vector3(1.0, .2, 13.0), Vector3(.18, .26, .95), .25, Vector3(.10, 1, -.05), Vector3(3.1, 1.6, 1.7), Vector3(-3.1, -2.8, 1.7), .2, .4,
		Vector3(1.0, 4.4, -6.0), Vector3(-.70, .58, -.42), false, .38],
	# With the right one.
	[Vector3(-1.5, .8, 11.9), Vector3(-.40, .50, .77), -.62, Vector3(-.20, 1, -.1), Vector3(2.6, -6.4, 2.1), Vector3(-3.0, 3.2, 1.7), .7, .15,
		Vector3(.6, 4.0, -5.4), Vector3(-.74, .60, -.24), false, .40],
	[Vector3(-1.0, .2, 13.0), Vector3(-.18, .26, .95), -.20, Vector3(-.10, 1, -.05), Vector3(3.1, -2.8, 1.7), Vector3(-3.1, 1.6, 1.7), .4, .2,
		Vector3(1.0, 4.4, -6.0), Vector3(-.70, .60, -.42), false, .38],
	# With the hip, to his left...
	[Vector3(2.8, -.4, 10.6), Vector3(-.18, .72, .67), .30, Vector3(.55, .85, -.12), Vector3(4.8, .8, 1.7), Vector3(-3.6, .4, 1.7), .5, .3,
		Vector3(.8, 4.8, -5.4), Vector3(-.72, .62, -.30), false, .40],
	[Vector3(1.2, -.9, 12.2), Vector3(0, .46, .89), .15, Vector3(.25, 1, -.08), Vector3(4.2, .8, 1.7), Vector3(-3.4, -.6, 1.7), .35, .3,
		Vector3(1.0, 4.4, -6.0), Vector3(-.70, .60, -.42), false, .36],
	# ...and to his right.
	[Vector3(-2.8, -.4, 10.6), Vector3(.18, .72, .67), -.30, Vector3(-.55, .85, -.12), Vector3(3.6, .4, 1.7), Vector3(-4.8, .8, 1.7), .3, .5,
		Vector3(.8, 4.6, -5.4), Vector3(-.72, .62, -.30), false, .40],
	[Vector3(-1.2, -.9, 12.2), Vector3(0, .46, .89), -.15, Vector3(-.25, 1, -.08), Vector3(3.4, -.6, 1.7), Vector3(-4.2, .8, 1.7), .3, .35,
		Vector3(1.0, 4.4, -6.0), Vector3(-.70, .60, -.42), false, .36],
	# The stick across his chest in both hands, and out with it.
	[Vector3(0, -1.0, 12.3), Vector3(0, .32, .95), .0, Vector3(0, 1, -.05), Vector3(3.2, 1.8, 1.7), Vector3(-2.9, -2.4, 1.7), .25, .4,
		Vector3(.3, 4.0, -3.4), Vector3(-1, .08, .05), false, .42],
	[Vector3(0, .8, 12.4), Vector3(0, .44, .90), .0, Vector3(0, 1, -.05), Vector3(3.0, 3.0, 1.7), Vector3(-2.8, -5.2, 1.9), .15, .5,
		Vector3(.2, 8.2, -2.2), Vector3(-1, .04, .06), false, .42],
	# Hooking: the stick at the other man's waist, then drawn in.
	[Vector3(0, -.4, 12.0), Vector3(.05, .56, .83), -.30, Vector3(0, 1, -.08), Vector3(2.9, 1.6, 1.7), Vector3(-2.8, -3.4, 1.7), .2, .4,
		Vector3(-.2, 6.6, -5.0), Vector3(-.38, .92, -.05), false, .34],
	[Vector3(0, -1.9, 12.1), Vector3(0, .36, .93), .05, Vector3(0, 1, -.04), Vector3(3.2, 2.4, 1.7), Vector3(-3.0, -2.0, 1.7), .3, .4,
		Vector3(.9, 3.6, -5.8), Vector3(-.44, .90, .05), false, .34],
	# Holding on to him: one hand out, the stick up in the other.
	[Vector3(.3, .2, 12.4), Vector3(.12, .46, .88), .40, Vector3(.05, 1, -.05), Vector3(3.0, 2.2, 1.7), Vector3(-3.0, -3.0, 1.7), .2, .4,
		Vector3(1.8, 4.4, -3.8), Vector3(.24, .16, .96), false, Vector3(-.8, 8.2, -2.0)],
	# A long step, then all he has: the stick far out along the ice in one hand.
	[Vector3(-.4, .6, 10.4), Vector3(-.06, .70, .71), -.45, Vector3(0, 1, -.12), Vector3(2.7, -4.6, 1.8), Vector3(-2.7, 4.2, 1.7), .5, .1,
		Vector3(.4, 6.8, -5.0), Vector3(-.16, .90, -.4), true, Vector3(4.2, -.6, -6.0)],
	[Vector3(-.6, 1.6, 7.8), Vector3(-.08, .86, .50), -.70, Vector3(0, 1, -.05), Vector3(2.8, -9.0, 1.7), Vector3(-2.9, 5.6, 1.7), .8, .05,
		Vector3(.3, 8.4, -3.2), Vector3(-.14, .95, -.3), true, Vector3(6.4, -2.6, -3.0)],
	# In the way of a shot: skates together, his glove by his knee; lower; and down on one knee.
	[Vector3(0, -.8, 12.4), Vector3(0, .34, .94), .0, Vector3(0, 1, -.12), Vector3(1.6, .6, 1.7), Vector3(-1.6, .2, 1.7), .12, .12,
		Vector3(2.4, 3.6, -6.8), Vector3(.10, .80, -.6), true, Vector3(1.8, 3.4, -7.0)],
	[Vector3(0, -2.2, 9.6), Vector3(0, .52, .85), .0, Vector3(0, 1, -.06), Vector3(2.0, 1.4, 1.7), Vector3(-1.9, -.6, 1.7), .15, .15,
		Vector3(3.0, 4.2, -5.6), Vector3(.16, .85, -.5), true, Vector3(2.4, 3.8, -6.2)],
	[Vector3(0, -1.2, 7.1), Vector3(0, .30, .95), .0, Vector3(0, 1, -.10), Vector3(2.5, 4.2, 1.7), Vector3(-1.9, -7.6, 1.2), .15, Vector3(0, -.35, -.93),
		Vector3(3.4, 3.8, -5.6), Vector3(.22, .88, -.4), true, Vector3(2.6, 3.8, -6.0)],
	# Stung by the puck: he shakes his glove.
	[Vector3(0, -1.2, 12.3), Vector3(.08, .44, .89), .10, Vector3(.35, .9, -.35), Vector3(2.8, .6, 1.7), Vector3(-2.9, -.6, 1.7), .25, .25,
		Vector3(1.6, 3.4, -7.6), Vector3(.06, .85, -.5), true, Vector3(-.6, 5.8, -2.6)],
	# Up from the ice: one skate under him, a hand on that knee.
	[Vector3(.3, -1.6, 8.8), Vector3(0, .58, .81), .0, Vector3(0, 1, -.05), Vector3(2.6, 2.6, 1.7), Vector3(-2.6, -5.6, 1.6), .15, .3,
		Vector3(2.6, 4.4, -5.8), Vector3(.10, .86, -.5), true, Vector3(-.4, 4.4, -5.4)],
	# Into the boards with arms and legs spread, down along them, and sitting there.
	[Vector3(0, -.2, 12.5), Vector3(0, .10, .99), .0, Vector3(.45, .85, .05), Vector3(4.4, -.8, 1.7), Vector3(-4.4, -.4, 1.7), .5, .5,
		Vector3(3.8, 3.8, .8), Vector3(.45, .25, .86), false, Vector3(4.0, 3.8, 1.4)],
	[Vector3(0, -1.6, 6.4), Vector3(0, -.16, .99), .0, Vector3(.10, .95, -.2), Vector3(3.6, 6.2, 1.6), Vector3(-3.3, 5.4, 1.6), .35, .35,
		Vector3(4.8, 3.0, -3.4), Vector3(.35, .62, .70), false, Vector3(5.2, 2.6, -3.6)],
	[Vector3(0, -2.6, 1.9), Vector3(0, -.16, .99), .0, Vector3(.15, .9, -.42), Vector3(3.3, 7.6, 1.6), Vector3(-3.0, 8.4, 1.5), .4, .4,
		Vector3(3.0, 3.0, -5.6), Vector3(.30, .95, -.1), true, Vector3(2.8, 1.6, -6.2)]]
const GATHERS := 0x621                          # the match's animation of a man who goes for a check
const BOARDS := [0xf0f, 0xf55, 0xf9b, 0xfe1]    # and of one hit into the boards
const RISES := 7.0          # steps from the hit to the moment after it

var first := -1
var known := {}             # frame of the match -> [what it is, which way he faces in eighths]

func extend(live) -> void:
	first = live.table.size() / 4
	live.lib.resize((first + BODIES.size()) * live.PARTS * 16)
	for k in BODIES.size():
		live.table.append_array(PackedFloat32Array([.36, 0, 3, 926 if k == SLUMP or k == SIT else 240]))
		body(live, first + k, BODIES[k])
	for d in 8:
		for pair in [[224, HIP_L], [232, HIP_R], [240, HIT_L], [248, HIT_R], [344, HOLD], [336, RISE]]:
			known[pair[0] + d] = [pair[1], d]
		for pair in [[256, STEP], [257, LUNGE], [568, STUNG], [569, STUNG], [584, REACH], [585, PULL], [888, LOAD], [889, PUSH]]:
			known[pair[0] + d * 2] = [pair[1], d]
		for n in 3:
			known[1104 + d * 3 + n] = [SCREEN + n, d]
		for id in BOARDS:
			var at: int = id + ((Tables.anim_word(id) & 0x7fff) if d == 0 else Tables.anim_word(id + d)) + 8
			for n in 8:
				var f: int = Tables.anim_sword(at + n * 2)
				if f >= 904 and f < 956 and not known.has(f):
					known[f] = [[SPLAT, SLUMP, SIT, SIT, RISE][mini(n, 4)], d]
				if Tables.anim_sword(at + n * 2 + 1) < 0:
					break

func has(p: int) -> bool:
	return p >= first and p < first + BODIES.size()

# The body for what happens to him now, or the one he had.
func choose(live, m, actor, p: int, step: float) -> int:
	var fresh: bool = m.time < 0 or step < m.time or step - m.time > 20
	var gone: float = 0.0 if fresh else step - m.time
	var what := -1
	var way := 0
	var f := int(actor.frame)
	if actor.line_slot > 0 and m.act == 0:
		if known.has(f):
			what = known[f][0]
			way = known[f][1]
		elif f < 80 and actor is Entity and actor.anim == GATHERS:
			what = BRACE
			way = f % 40 / 5
	if what < 0:
		m.touch = -1
	else:
		if what != m.touch or fresh:
			m.touch = what
			m.touched = step - (30.0 if fresh else 0.0)
		m.contact = what
		if what in [HIT_L, HIT_R, HIP_L, HIP_R] and step - m.touched > RISES:
			m.contact = what + 1
		m.facing = wrapf(way * PI / 4, -PI, PI)
		p = first + m.contact
	var want := 0.0 if what < 0 else 1.0
	m.holds = want if fresh else live.toward(m.holds, want, gone, 1.8 if what >= 0 else 3.4)
	if m.holds < .01 and what < 0:
		m.holds = 0.0
	return p

# His hands and the stick, from the shoulders: the top hand, the way of the stick, then the other hand and
# whether it is on the stick.
func hands(live, m, root: Vector3, other: Vector3, lat: Vector3, front: Vector3, step: float) -> Array:
	var key: Array = BODIES[m.contact]
	var t: float = step - m.touched
	var top: Vector3 = root + lat * key[8].x + front * key[8].y + UP * key[8].z
	var line: Vector3 = (lat * key[9].x + front * key[9].y + UP * key[9].z).normalized()
	var on := true
	var palm: Vector3
	if key[11] is Vector3:
		on = false
		palm = other - lat * key[11].x + front * key[11].y + UP * key[11].z
		if m.contact == HOLD:
			palm -= front * (.9 + .9 * sin(t * .42))        # he tugs
		elif m.contact == STUNG:
			palm += (lat * sin(t * 1.5) * 1.2 + UP * cos(t * 1.5) * .6) * smoothstep(26.0, 4.0, t)
	else:
		palm = top + line * STICK * float(key[11])
	if key[10]:
		line = live.habits.on_ice(top, line)
	return [top, line, palm, on, key[11] if on else .4]

static func spot(v: Vector3) -> Vector3:
	return Vector3(-v.x, 0, 0) + AWAY * v.y + UP * v.z

func body(live, which: int, key: Array) -> void:
	var i: int = which * live.PARTS * 16
	var side := Vector3(1, 0, 0)
	var hips := spot(key[0])
	var back := spot(key[1]).normalized()
	var twist: float = key[2]
	var wide := (-side).slide(back).normalized().rotated(back, -twist)
	var over := maxf(back.angle_to(UP), .02)
	var ahead := AWAY.rotated(UP, -twist * .35)
	var nape := back.slerp(UP, .55)
	var roots: Array = live.stance.trunk(live, i, hips, back, wide, ahead, nape, spot(key[3]), -1.0 if over > .2 else .06)
	var lat := -wide.slide(UP).normalized()
	var front := UP.cross(lat)
	var top: Vector3 = roots[1] + lat * key[8].x + front * key[8].y + UP * key[8].z
	var line: Vector3 = (lat * key[9].x + front * key[9].y + UP * key[9].z).normalized()
	for s in 2:
		var out := -1.0 if s == 0 else 1.0
		var foot := spot(key[4 + s])
		var toe: Vector3
		var bends := AWAY + side * out * .3
		if key[6 + s] is Vector3:
			toe = spot(key[6 + s]).normalized()
			bends = AWAY * .7 - UP * .7
		else:
			toe = (AWAY * cos(key[6 + s]) + side * out * sin(key[6 + s])).normalized()
		if which - first == SIT or which - first == SLUMP:
			bends = UP + side * out * .25
			toe = (UP * .75 + AWAY * .55 + side * out * .35).normalized()
		live.stance.legs(live, i, s, hips + side.rotated(UP, -twist * .35) * out * 1.95, foot, toe, ahead, bends)
		var palm: Vector3 = top - line * .7
		if s == 0:
			palm = top + line * STICK * float(key[11]) if not key[11] is Vector3 else roots[0] - lat * key[11].x + front * key[11].y + UP * key[11].z
		live.stance.rest(live, i, s, roots[s], palm, front, side * out)
	live.stance.stick(live, i, top, line)
