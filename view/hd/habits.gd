extends RefCounted
# What the men do besides playing: how they celebrate, and what they do with themselves while they
# wait. It only reads the match and only moves their arms, stick, head and stance; where they are
# and what they can do is the match's own. Gestures after NHL 27's celebrations and film of real
# matches. While the puck is in play a man near it does nothing of this.
const UP := Vector3(0, .854, .52)       # as in live.gd
const AWAY := Vector3(0, .52, -.854)
const FOOT := Vector3(.5, -.5, 0)
const STICK := 23.0
const REACH := 9.1
const OVER := 376           # the first of the four frames of a man on his way over the boards
const FLOOR := -.9          # height of the heel of a blade on the ice
const Scene := preload("res://view/DrawnScene.gd")
const Stance := preload("res://view/hd/stance.gd")
enum {NONE,
	LEAN, TUG, VISOR, RAP, CHECK, ROLL, CHAT, REST, STAND,      # waiting
	HANG, LOOKUP, SLAM,                                         # the other side after a goal
	ARMS, PUMP, KNEE, BOW, GUN, RIDE, SWORD, SKY, CHEST, WIND, LOUD, EAR, MATE, HUG,   # goals
	ONEHAND,                                                    # at full speed, away from the play...
	COAST, ACROSS,                                              # ...and at his ease there: the stick low in one hand, or over his thighs
	HOP}        # over the boards
enum {TALL, EASY, WIDE, KNEEL, BACK, BACK_L, BACK_R, SIT, NEAR, NEAR_L, NEAR_R, BODIES}       # the last: backwards, towards the camera
# How long each takes, in steps, and the body it is done with.
const LASTS := {LEAN: 130, TUG: 92, VISOR: 62, RAP: 34, CHECK: 84, ROLL: 80, CHAT: 78, REST: 120,
	HANG: 170, LOOKUP: 120, SLAM: 44,
	ARMS: 78, PUMP: 62, KNEE: 104, BOW: 92, GUN: 108, RIDE: 104, SWORD: 96, SKY: 84, CHEST: 84, WIND: 66, LOUD: 96, EAR: 92,
	MATE: 70, HUG: 90}
const STANCE := {LEAN: EASY, TUG: TALL, VISOR: TALL, CHECK: TALL, ROLL: TALL, CHAT: TALL, REST: TALL, STAND: TALL,
	HANG: TALL, LOOKUP: TALL, ARMS: WIDE, PUMP: WIDE, KNEE: KNEEL, BOW: WIDE, GUN: WIDE, RIDE: WIDE, SWORD: WIDE,
	SKY: TALL, CHEST: TALL, WIND: WIDE, LOUD: TALL, EAR: TALL, MATE: TALL, HUG: TALL}
const SKATING := [ONEHAND, COAST, ACROSS]       # while the puck is in play
const WAITING := [LEAN, LEAN, TUG, VISOR, RAP, CHECK, ROLL, CHAT, REST, NONE, NONE]
const BARE := [LEAN, LEAN, TUG, LEAN, RAP, CHECK, ROLL, CHAT, REST, NONE, NONE]     # no visor to wipe
const SCORER := [PUMP, KNEE, BOW, GUN, RIDE, SWORD, SKY, CHEST, WIND, LOUD, EAR, ARMS]
const MATES := [ARMS, MATE, PUMP, MATE, WIND, ARMS]
const BEATEN := [HANG, HANG, LOOKUP, SLAM, NONE]

var first := -1             # the first of the bodies in live.gd's library
var stopped := -1.0         # when the play stopped...
var pending := -1.0         # ...when they stood ready for the faceoff...
var goal_at := -1.0         # ...and when the last goal was
var goals := -1
var forced := 0             # for tests: everybody does this
# The answer of `hands`.
var a := Vector3.ZERO
var axis := Vector3.ZERO
var grips := [0.0, 0.0]     # where each hand is on the shaft; -1 it is off it
var palms := [Vector3.ZERO, Vector3.ZERO]
var own_stick := true       # false: the stick stays where it is

# --- Bodies: the match's pictures have nobody who just stands ---

func extend(live) -> void:
	first = live.table.size() / 4
	live.lib.resize((first + BODIES) * live.PARTS * 16)
	for k in BODIES:
		live.table.append_array(PackedFloat32Array([.4, 0, 3, 0]))
	var stands := [Vector3(-2.5, .5, 1.7), Vector3(2.5, -.5, 1.7)]
	body(live, TALL, Vector2(-.3, 13.7), .16, stands)
	body(live, EASY, Vector2(-3.4, 12.2), .98, [Vector3(-3.1, .3, 1.7), Vector3(3.1, -.3, 1.7)])
	body(live, WIDE, Vector2(-1.0, 12.3), .10, [Vector3(-3.7, 1.6, 1.7), Vector3(3.7, -1.2, 1.7)])
	body(live, KNEEL, Vector2(0, 7.6), .02, [Vector3(-2.5, 5.4, 1.6), Vector3(2.2, -7.4, 1.3)])
	# Backwards: he sits back over his skates with the chest up, and one skate after the other
	# cuts out and forward, its heel turned out, while the other carries him.
	body(live, BACK, Vector2(-2.3, 11.8), .58, [Vector3(-3.3, .5, 1.7), Vector3(3.3, -.1, 1.7)])
	body(live, BACK_L, Vector2(-2.4, 11.3), .62, [Vector3(-6.2, 3.0, 1.7), Vector3(1.5, -1.2, 1.7)], .9, [-.75, .05])
	body(live, BACK_R, Vector2(-2.4, 11.3), .62, [Vector3(-1.5, -1.2, 1.7), Vector3(6.2, 3.0, 1.7)], -.9, [.05, -.75])
	# On a bench: the thighs level, the skates flat on the floor under his knees.
	body(live, SIT, Vector2(-4.6, 7.6), .36, [Vector3(-1.9, 1.7, 1.7), Vector3(1.9, 1.7, 1.7)], 0.0, [.12, .12])
	# From the front the same would be a man on all fours: straighter, his skates and hands closer.
	body(live, NEAR, Vector2(-1.7, 12.3), .40, [Vector3(-2.9, .5, 1.7), Vector3(2.9, -.1, 1.7)])
	body(live, NEAR_L, Vector2(-1.8, 11.9), .44, [Vector3(-5.2, 2.4, 1.7), Vector3(1.5, -1.0, 1.7)], .7, [-.65, .05])
	body(live, NEAR_R, Vector2(-1.8, 11.9), .44, [Vector3(-1.5, -1.0, 1.7), Vector3(5.2, 2.4, 1.7)], -.7, [.05, -.65])
	for k in 3:
		live.table[(first + NEAR + k) * 4] = 0.0
		var hand := spot(Vector3(5.4, 3.6, 11.6))
		live.stance.stick(live, (first + NEAR + k) * live.PARTS * 16, hand, (spot(Vector3(-2.0, 20.5, -1.0)) - hand).normalized())
	for k in 3:
		live.table[(first + BACK + k) * 4] = 0.0        # one hand on the stick, the blade well before him
		var from := spot(Vector3(6.4, 4.0, 9.8))
		live.stance.stick(live, (first + BACK + k) * live.PARTS * 16, from, (spot(Vector3(-3.0, 21.5, -1.0)) - from).normalized())

func astern(p: int) -> bool:
	return p >= first + BACK and p <= first + BACK_R or p >= first + NEAR and p <= first + NEAR_R

static func spot(v: Vector3) -> Vector3:
	return Vector3(v.x, 0, 0) + AWAY * v.y + UP * v.z

# A man who faces away: his hips (forward, up), how far he leans, his skates (right, forward, up).
func body(live, which: int, hip: Vector2, lean: float, feet: Array, aside := 0.0, toes := [.28, .28]) -> void:
	var i: int = (first + which) * live.PARTS * 16
	var side := Vector3(1, 0, 0)
	var hips := spot(Vector3(aside, hip.x, hip.y))
	var back := UP * cos(lean) + AWAY * sin(lean)
	var crane := lean * .5 + .20
	var roots: Array = Stance.trunk(live, i, hips, back, -side, AWAY, UP * cos(crane) + AWAY * sin(crane), AWAY * .99 + UP * .06)
	for s in 2:
		var out := -1.0 if s == 0 else 1.0
		var top := hips + side * out * 1.95
		var foot := spot(feet[s])
		var knee: Vector3
		var up := UP
		var toe: Vector3 = (AWAY + side * out * toes[s]).normalized()
		if which == KNEEL and s == 1:
			knee = spot(Vector3(2.1, -.6, 1.9))
			up = (AWAY + UP * .1).normalized()
			toe = (AWAY * .1 - UP).normalized()
		else:
			var line := foot - top
			var far := minf(line.length(), 12.7)
			var along := (32.5 + far * far - 50.4) / (2 * far)      # thigh 5.7, shin 7.1
			var pole := (AWAY + side * out * .22).slide(line.normalized()).normalized()
			knee = top + line.normalized() * along + pole * sqrt(maxf(0, 32.5 - along * along))
		bone(live, i, 10 + s, top, knee, 5.22, AWAY)
		bone(live, i, 12 + s, knee, foot, 7.87, AWAY if not (which == KNEEL and s == 1) else -UP)
		part(live, i, 14 + s, up.cross(toe).normalized() * .93, up * .94, toe * .97, foot)
		var shoulder: Vector3 = roots[s]
		var palm := shoulder + AWAY * 4.0 - UP * 7.4 + side * out * .6
		var elbow := (shoulder + palm) * .5 - AWAY * 2.2 + side * out * 1.4
		bone(live, i, 4 + s, shoulder, elbow, 5.08, AWAY)
		bone(live, i, 6 + s, elbow, palm, 5.08, AWAY)
		part(live, i, 8 + s, side, UP, -AWAY, palm)
		if s == 1:
			var down := (AWAY * .72 + side * .1 - UP * .62).normalized()
			part(live, i, 16, down.cross(side).normalized(), down * STICK / 24.28, down.cross(side).cross(down).normalized(), palm)
			part(live, i, 17, UP, -side, UP.cross(-side), palm + down * STICK)

static func part(live, i: int, k: int, x: Vector3, y: Vector3, z: Vector3, o: Vector3) -> void:
	i += k * 16
	o += FOOT
	var c := [x, y, z, Vector3.ZERO]
	for n in 4:
		for d in 3:
			live.lib[i + n * 4 + d] = c[n][d]
		live.lib[i + n * 4 + 3] = o[n] if n < 3 else 0.0

static func bone(live, i: int, k: int, from: Vector3, to: Vector3, rest: float, front: Vector3) -> void:
	var y := (to - from) / rest
	var n := y.normalized()
	var z := front.slide(n).normalized()
	part(live, i, k, n.cross(z) * .95, y, z, from)

# --- Who does what, and when ---

# Once a picture, before the men.
func watch(game, scene: Scene, step: float) -> void:
	if taped(game):
		return                  # the match waits, and goes on where it was
	var sim = game.sim
	var score: int = sim.teams[0].goals + sim.teams[1].goals
	if score > goals and goals >= 0:
		goal_at = step
	goals = score
	if stopped > step or pending > step or goal_at > step:
		stopped = -1.0
		pending = -1.0
		goal_at = -1.0
	if sim.play_stopped or sim.faceoff_pending:
		if stopped < 0:
			stopped = step
	else:
		# The match stops a few steps after the goal is counted.
		if stopped >= 0 or step - goal_at > 200:
			goal_at = -1.0
		stopped = -1.0
	if not sim.faceoff_pending:
		pending = -1.0
	elif pending < 0:
		pending = step

static func taped(game) -> bool:
	return game.picture.kind != Scene.LIVE

static func dice(x: int, y: int, z: int) -> int:
	var h := (x * 73856093) ^ (y * 19349663) ^ (z * 83492791)
	h = (h ^ (h >> 13)) * 1274126177
	return ((h ^ (h >> 16)) & 0x7fffffff)

# One after the other from a list, with rests between them.
static func turn_of(list: Array, seed: int, since: float, rest: float, late := 46) -> int:
	var t := since - float(dice(seed, 1, 0) % late)
	if t < 0:
		return NONE
	var start := dice(seed, 2, 0) % list.size()
	for n in 12:
		var kind: int = list[(start + n * 5) % list.size()]
		var long := float(LASTS.get(kind, 90))
		if t < long:
			return kind
		t -= long + rest + dice(seed, 3, n) % 40
		if t < 0:
			return NONE
	return NONE

func wanted(game, scene: Scene, j: int, m, frame: int, p: int, step: float) -> int:
	var e = scene.entities[j]
	if taped(game) or not e is Entity or not e.on_ice():
		return NONE
	var sim = game.sim
	if forced > 0:
		return forced
	var state: int = e.state()
	var luck := dice(j, goals + 1, sim.clock_seconds + sim.period * 1201)
	if state == Entity.State.ANTHEM:
		return STAND if dice(j, 7, 7) % 3 else REST       # upright and quiet
	if state in [Entity.State.THREE_STARS, Entity.State.STANLEY_CUP, Entity.State.GET_CUP, Entity.State.LINEUP]:
		return NONE
	var ours := j / 6
	var ahead := scored(game, scene) if goal_at >= 0 else -1
	if frame >= OVER and frame < OVER + 4:
		return HOP
	if frame >= 96 and not (frame >= 184 and frame < 216):
		return NONE             # hit, shooting, falling, by the boards, with the Cup
	if state == Entity.State.CELEBRATE:
		if goal_at < 0:
			return NONE
		if j == sim.last_shooter:
			if luck % 12 == 0:
				return NONE     # jumps as he always did
			# His own begins as the camera finds him, behind the last of the GOAL graphic.
			return turn_of(SCORER, luck, step - goal_at - 92, 26, 1)
		var near := near_mate(game, scene, j)
		if near >= 0 and game.sprites[near].position.distance_to(game.sprites[j].position) < 17:
			return HUG
		if frame >= 200:
			return NONE
		return turn_of(MATES, luck, step - goal_at + 25, 30)
	if goal_at >= 0 and ahead >= 0 and ours != ahead and step - goal_at < 460:
		return turn_of(BEATEN, luck, step - goal_at, 40)
	if state == Entity.State.FACEOFF:
		return NONE             # the two centers have work to do
	if stopped >= 0:
		# They are ready in good time before the puck drops.
		if pending >= 0 and step - pending > 135:
			return NONE
		if m.still < 4 and (m.play == NONE or m.play in SKATING):
			return NONE
		return turn_of(WAITING if m.visor else BARE, luck, step - stopped if pending < 0 else step - pending, 34)
	# The puck is in play. Slow and far from it he takes it easy, a while at a time.
	if scene.carrier != j and not astern(p) and frame < 96 and not is_nan(m.pace.x) and m.level <= Stance.GLIDE:
		var eased: bool = m.play in [COAST, ACROSS]
		if game.sprites[14].position.distance_to(game.sprites[j].position) < (85.0 if eased else 115.0) or in_play(game, scene, j, eased):
			return NONE
		var ease: int = [COAST, ACROSS, COAST, NONE][dice(j, int(step + j * 47) / 260, 21) % 4]
		# From his side and half from behind his body would hide a stick over his thighs.
		var away: float = cos(m.yaw)
		return COAST if ease == ACROSS and away > -.5 and away < .85 else ease
	# At full speed he has the stick in one hand, and goes on so until he slows down.
	if scene.carrier == j or astern(p) or is_nan(m.pace.x) or m.level < (Stance.SKATE if m.play == ONEHAND else Stance.FAST):
		return NONE
	if dice(j, int(step + j * 35) / 420, 9) % 100 >= int(m.single * 100) or in_play(game, scene, j, m.play == ONEHAND):
		return NONE
	return ONEHAND

# He needs both hands: the puck or an opponent is close, or a pass is on its way to him. `free`: he has one
# hand off now, and keeps it off a little longer than he would wait to take it off.
static func in_play(game, scene: Scene, j: int, free: bool) -> bool:
	if scene.carrier < 0 and game.sim.pass_target == j:
		return true
	var here: Vector2 = game.sprites[j].position
	if game.sprites[14].position.distance_to(here) < (50.0 if free else 66.0):
		return true
	for k in range(6 - j / 6 * 6, 12 - j / 6 * 6):
		if scene.entities[k].line_slot != 0 and game.sprites[k].visible and game.sprites[k].position.distance_to(here) < (20.0 if free else 28.0):
			return true
	return false

# The side that scored last, 0 or 1.
func scored(game, scene: Scene) -> int:
	for k in 12:
		if scene.entities[k].state() == Entity.State.CELEBRATE:
			return k / 6
	return game.sim.last_shooter / 6 if game.sim.last_shooter >= 0 and game.sim.last_shooter < 12 else -1

static func near_mate(game, scene: Scene, j: int) -> int:
	var best := -1
	var gap := 1e9
	for k in range(j / 6 * 6, j / 6 * 6 + 6):
		if k != j and scene.entities[k].line_slot != 0 and scene.entities[k].frame >= 0 and game.sprites[k].visible:
			var d: float = game.sprites[k].position.distance_squared_to(game.sprites[j].position)
			if d < gap:
				gap = d
				best = k
	return best

# Sets what he is doing. The pose he stands in for it, or the one he had.
func choose(game, live, scene: Scene, j: int, m, frame: int, p: int, mirror: bool, step: float) -> int:
	var gone: float = step - m.time
	var fresh: bool = m.time < 0 or gone < 0 or gone > 20
	var want := wanted(game, scene, j, m, frame, p, step) if m.act == 0 else NONE
	if fresh:
		m.play = want
		m.part = 1.0 if want != NONE else 0.0
		m.began = step - 30
	elif want != m.play and (m.part < .03 or m.play == NONE):
		m.play = want
		m.part = 0.0
		m.began = step
		m.mate = near_mate(game, scene, j) if want == CHAT else -1
		m.armed = NAN
	var on: bool = want != NONE and want == m.play
	if not fresh and m.play in SKATING:
		# The blade goes from one side of him to the other: evenly, and quicker when he needs it.
		m.part = move_toward(m.part, 1.0 if on else 0.0, gone / (16.0 if on else 10.0 if m.act == 0 and scene.carrier != j else 5.0))
	elif not fresh:
		var lag := (5.0 if on else 4.0) if stopped >= 0 else 2.6
		m.part = 1.0 if on and m.part > .995 else (0.0 if not on and m.part < .02 else (1.0 if on else 0.0) + (m.part - (1.0 if on else 0.0)) * exp(-gone / lag))
	if m.play == NONE and m.part > 0:
		m.part = 0.0
	m.facing = NAN
	if not on:
		return p
	if not STANCE.has(m.play):
		return p
	# He skates with his legs; only a celebration has him glide.
	if m.play < ARMS and frame < 80 and frame % 5 != 0 and m.pace.length() > .25:
		return p
	var faces := way(live, p)
	if is_nan(faces):
		return p
	m.facing = faces
	return first + STANCE[m.play]

static func way(live, p: int) -> float:
	return live.facings[live.stand[p][0]] + live.stand[p][1] if live.stand.has(p) else live.facings[p]

# --- How it looks ---

# His upper body, how far his head turns and nods, added to what he does anyway.
func sway(m, step: float) -> Array:
	var t: float = step - m.began
	var by := Vector3.ZERO
	var turn := 0.0
	var nod := 0.0
	match m.play:
		LEAN:
			nod = -.10
			by = UP * .22 * sin(t * .11)        # out of breath
		TUG: nod = .34
		VISOR: nod = .20
		CHECK: nod = .12
		ROLL:
			turn = .55 * sin(t * .085)
			nod = .22 * cos(t * .17)
			by = Vector3(.75 * sin(t * .085), 0, 0) + UP * .30 * absf(sin(t * .085))
		CHAT: nod = .10 * sin(t * .33)
		REST: nod = .10
		HANG:
			nod = .55
			turn = .16 * sin(t * .13) * smoothstep(60.0, 80.0, t) * smoothstep(150.0, 130.0, t)
		LOOKUP: nod = -.38
		SLAM: nod = .30
		PUMP, KNEE: nod = .16 * sin(t * .3)
		SKY: nod = -.42
		GUN: nod = -.16
		RIDE: by = UP * .7 * absf(sin(t * .16))
		CHEST: nod = .14
		LOUD: nod = -.12
		EAR:
			turn = .35
			by = Vector3(-.5, 0, 0)
		HUG: nod = .22
	return [by * m.part, turn * m.part, nod * m.part]

static func bell(t: float, from: float, to: float, soft := 8.0) -> float:
	return smoothstep(from, from + soft, t) * smoothstep(to, to - soft, t)

# Where the stick and both hands are. `lat` points to the side of the hand at the end of the stick,
# which is number `upper`; root and other are the shoulders.
func hands(game, live, scene: Scene, j: int, m, step: float, root: Vector3, other: Vector3, lat: Vector3, front: Vector3) -> bool:
	var t: float = step - m.began
	var upper := 1              # his right hand, always: see reach() in live.gd
	var lower := 1 - upper
	var beat := t * .3
	own_stick = true
	grips[upper] = .03
	grips[lower] = -1.0
	# To begin with: the stick low in one hand, the other arm hanging.
	palms[upper] = root + lat * 1.7 + front * 2.6 - UP * 7.8
	axis = (front * .72 + lat * .22 - UP * .60).normalized()
	palms[lower] = other - lat * 1.5 + front * 1.6 - UP * 8.6
	var head: Vector3 = live.mix_origin(m, 3)
	var hips: Vector3 = live.mix_origin(m, 0)
	var middle := (root + other) * .5
	match m.play:
		LEAN:
			var knees: Vector3 = (live.mix_origin(m, 12) + live.mix_origin(m, 13)) * .5 + UP * 1.7 + front * 1.0
			axis = (-lat + UP * .05).normalized()
			a = knees - axis * STICK * .5
			grips[upper] = .30
			grips[lower] = .70
			return true
		TUG:
			# The stick under his arm; he pulls one glove on, then the other.
			var second := smoothstep(42.0, 52.0, t)
			var pull := .9 * sin(t * .42) * (1.0 - bell(t, 38, 56, 6))
			axis = (front * .74 + lat * .12 - UP * .66).normalized()
			a = root + lat * .9 - UP * 3.6 - axis * 4.5
			grips[upper] = -1.0
			var one := middle + front * 7.0 - UP * 4.6 - lat * .6
			var two := middle + front * 6.0 - UP * 5.6 + lat * (1.9 + pull * .6) - front * pull * .5
			var three := middle + front * 6.0 - UP * 5.6 - lat * (1.9 + pull * .6) - front * pull * .5
			palms[upper] = one.lerp(three + lat * 1.2, second)
			palms[lower] = two.lerp(one, second)
			return true
		VISOR:
			palms[lower] = head + front * 3.0 - UP * (.5 - .2 * sin(t * .2)) - lat * (1.0 + 1.3 * sin(t * .24))
		RAP, SLAM:
			own_stick = false
			grips[lower] = -2.0         # as it was
			return true
		CHECK:
			palms[upper] = root - lat * .8 + front * 3.4 - UP * 7.4
			axis = (-lat * .70 + front * .62 + UP * (.24 + .05 * sin(t * .12))).normalized()
			grips[lower] = .34 + .05 * sin(t * .20)
		ROLL:
			palms[lower] += UP * .5 * sin(t * .17)
		CHAT:
			var mate: int = m.mate      # the same one until he has finished
			var to := front
			if mate >= 0:
				var d: Vector2 = game.sprites[mate].position - game.sprites[j].position
				to = (Vector3(-d.x if m.mirror else d.x, 0, 0) - AWAY * d.y).normalized()
				# A mate on the side of his stick: he turns the hand no further than before him.
				var over := maxf(to.dot(lat) - .2, 0.0)
				to = (to - lat * over + front * over).normalized()
			palms[lower] = other + to * (6.6 + 1.6 * sin(t * .20)) - UP * (1.6 - .9 * sin(t * .20))
		REST:
			# At ease: the stick across his thighs in both hands, arms hanging.
			axis = (-lat + front * .06 - UP * (.42 + .02 * sin(t * .05))).normalized()
			a = hips + front * 4.4 - UP * .4 - axis * STICK * .44
			grips[upper] = .27
			grips[lower] = .61
			return true
		HANG:
			palms[lower] += UP * .2 * sin(t * .09)
		LOOKUP:
			# The stick across his hips in both hands.
			axis = (-lat + front * .10 - UP * .12).normalized()
			a = hips + front * 4.6 + UP * 1.6 - axis * STICK * .45
			grips[upper] = .26
			grips[lower] = .62
			return true
		ARMS:
			palms[upper] = root + lat * (4.0 + .4 * sin(beat)) + front * 1.0 + UP * (8.0 + .5 * sin(beat))
			axis = (lat * .30 - front * .1 + UP * .95).normalized()
			palms[lower] = other - lat * (4.0 + .4 * sin(beat)) + front * 1.0 + UP * (8.0 + .5 * sin(beat))
		MATE:
			palms[upper] = root + lat * 2.0 + front * 1.6 + UP * (8.4 + .7 * sin(beat))
			axis = (front * .30 + lat * .2 + UP * .93).normalized()
		PUMP:
			pump(t, other, lat, front, lower)
			axis = (front * .52 + lat * .62 - UP * .50).normalized()
		KNEE:
			pump(t, other, lat, front, lower)
			palms[upper] = root + lat * 4.4 + front * 1.6 - UP * 5.4
			axis = (lat * .80 + front * .46 - UP * .24).normalized()
			var rise := smoothstep(58.0, 72.0, t)
			palms[upper] = palms[upper].lerp(root + lat * 4.6 + front * .8 + UP * 7.6, rise)
			axis = axis.slerp((lat * .40 + UP * .92).normalized(), rise)
			palms[lower] = palms[lower].lerp(other - lat * 4.4 + front * .8 + UP * 7.8, rise)
		BOW:
			# The stick is the bow. Draws, aims, lets go.
			var aim := (front * .55 - lat * .80 + UP * .22).normalized()
			var hold := other + aim * 9.2
			var drawn := smoothstep(20.0, 48.0, t) * (1.0 - smoothstep(62.0, 65.0, t))
			axis = (UP * .97 + lat * .12 + front * .1).normalized()
			a = hold - axis * STICK * .5
			grips[lower] = .5
			grips[upper] = -1.0
			var string := (hold - aim * 1.8).lerp(root - lat * .6 + front * 2.6 - UP * .4, drawn)
			if t > 62:
				string = string.lerp(root + lat * 5.5 + front * 2.0 + UP * 2.0, bell(t, 63, 90, 5))
			palms[upper] = string
			return true
		GUN:
			# 1993: a glove in the air, and the stick shoots it down. The glove stays on here.
			var kick := 0.0
			for shot in [48.0, 68.0, 88.0]:
				if t > shot:
					kick += exp(-(t - shot) / 4.0)
			axis = (front * .26 - lat * .74 + UP * (.60 + .22 * kick)).normalized()
			a = root + front * 3.4 - UP * 1.6 + lat * .4 - axis * 2.4 * kick
			grips[upper] = .13
			grips[lower] = .37
			return true
		RIDE:
			# Astride his stick, one hand in the air.
			axis = (-front * .92 - UP * .40).normalized()
			a = hips + front * 8.2 + UP * 1.9
			grips[upper] = .05
			palms[lower] = other - lat * (2.4 + 2.2 * cos(t * .28)) + UP * 8.4 + front * (1.0 + 2.2 * sin(t * .28))
			palms[upper] = a
			return true
		SWORD:
			# Up before his face, a circle, and into its sheath at the other hip.
			var high := root - lat * 2.4 + front * 6.4 + UP * .5
			var spin := smoothstep(26.0, 50.0, t)
			var home := smoothstep(50.0, 60.0, t)
			var turned := spin * TAU
			axis = (UP * cos(turned) + (front * .5 + lat * .86) * sin(turned)).normalized()
			var sheath := (-front * .84 - lat * .22 - UP * .48).normalized()
			var mouth := hips - lat * 3.4 + UP * 1.8 + front * 1.2
			axis = (axis * (1.0 - home) + sheath * home + lat * .3 * home * (1.0 - home)).normalized()
			a = high.lerp(mouth - sheath * lerpf(9.0, 2.6, smoothstep(60.0, 74.0, t)), home)
			palms[lower] = palms[lower].lerp(mouth, smoothstep(40.0, 56.0, t))
			grips[upper] = .04
			return true
		SKY:
			palms[lower] = other - lat * 1.2 + front * 1.8 + UP * (9.0 + .3 * sin(beat))
		CHEST:
			var hit := absf(sin(t * .16))
			var out := smoothstep(58.0, 68.0, t)
			palms[lower] = (middle + front * (2.8 + 4.4 * hit) - UP * (2.4 + 1.6 * hit) + lat * .6).lerp(other + front * 8.6 - lat * 1.5 + UP * 1.2, out)
		WIND:
			var round := t * .34
			palms[lower] = other - lat * 1.6 + front * (1.0 + 6.6 * sin(round)) + UP * (.4 + 6.8 * cos(round))
			axis = (front * .52 + lat * .62 - UP * .50).normalized()
		LOUD:
			# Come on, louder!
			var lift := .5 - .5 * cos(t * .20)
			palms[lower] = other - lat * 5.4 + front * 3.0 + UP * lerpf(-4.6, 5.6, lift)
			palms[upper] = root + lat * 5.4 + front * 3.0 + UP * lerpf(-4.6, 5.0, lift)
			axis = (lat * .55 + front * .15 + UP * .80).normalized()
		EAR:
			palms[lower] = head - lat * 4.4 + UP * 1.0 - front * .8
		HUG:
			var mate := near_mate(game, scene, j)
			var to := front
			if mate >= 0:
				var d: Vector2 = game.sprites[mate].position - game.sprites[j].position
				if d.length() > 1:
					to = (Vector3(-d.x if m.mirror else d.x, 0, 0) - AWAY * d.y).normalized()
			var pat := .8 * absf(sin(t * .24))
			palms[lower] = other + to * 7.0 + UP * (1.6 + pat) + lat * .6
			palms[upper] = root + to * 6.4 + UP * (3.4 + .4 * sin(beat)) + lat * .8
			axis = (UP * .90 + lat * .30 - to * .25).normalized()
		ONEHAND:
			# After slow motion film of a man at full speed. Each arm goes forward as the leg of its side
			# pushes: the free one from out beside him to before his belly, the other only a little. The
			# stick stays low before him, on the side of the hand that holds it.
			var stride: float = (live.mix_origin(m, 14 + lower) - live.mix_origin(m, 14 + upper)).dot(front)
			var by := .5 - .5 * clampf(stride * .15 * m.swing, -1.15, 1.15)     # 1 the free arm is forward
			# An arm has weight: it follows the leg a little late.
			m.armed = by if is_nan(m.armed) else m.armed + (by - m.armed) * (1.0 - exp(-clampf(step - m.time, 0.0, 20.0) / 3.5))
			by = m.armed
			palms[lower] = other + lat * lerpf(-4.6, 2.4, by) + front * lerpf(-1.4, 5.2, by) - UP * lerpf(6.4, 5.4, by)
			palms[upper] = root + lat * lerpf(-1.2, 1.6, by) + front * lerpf(5.2, 3.2, by) - UP * 7.8
			# Away from the camera it goes further out, or across him when that hand is on his far side:
			# his body would hide it.
			var aside: float = lerpf(.20, .42, by) + m.wide + smoothstep(.3, .9, front.dot(AWAY)) * lerpf(.45, -.95, smoothstep(.15, .5, lat.dot(AWAY)))
			axis = (front + lat * aside).normalized()
			axis = on_ice(palms[upper], axis)
		COAST:
			# Upright, the stick low before him, the other arm hanging. Both give a little as he goes.
			var slow := sin(t * .055)
			palms[lower] = other - lat * 2.0 + front * (1.2 + .7 * slow) - UP * 8.6
			palms[upper] = root + lat * 1.4 + front * (3.4 - .4 * slow) - UP * 8.0
			var aside: float = .30 + m.wide + .10 * slow + smoothstep(.3, .9, front.dot(AWAY)) * lerpf(.45, -.95, smoothstep(.15, .5, lat.dot(AWAY)))
			axis = on_ice(palms[upper], (front + lat * aside).normalized())
		HOP:
			# One hand on the boards, the stick low and level in the other.
			palms[upper] = root + lat * 1.8 + front * 3.0 - UP * 6.8
			axis = (front * .80 + lat * .34 - UP * .34).normalized()
			palms[lower] = other - lat * 1.6 + front * 4.6 - UP * 6.4
		ACROSS:
			# Both hands on it, the stick over his thighs.
			axis = (-lat + front * .12 - UP * (.14 + .03 * sin(t * .06))).normalized()
			a = hips + front * 5.0 - UP * .6 - axis * STICK * .43
			grips[upper] = .24
			grips[lower] = .62
			return true
		_:
			return false
	a = palms[upper] - axis * STICK * grips[upper]
	return true

# The stick from a hand at `from` that way, turned down until its blade is on the ice.
static func on_ice(from: Vector3, way: Vector3) -> Vector3:
	var down := clampf((from.dot(UP) - FLOOR) / STICK, .2, .95)
	return (way.slide(UP).normalized() * sqrt(1.0 - down * down) - UP * down).normalized()      # UP is a hair short of 1

func pump(t: float, other: Vector3, lat: Vector3, front: Vector3, lower: int) -> void:
	# From the shoulder down to the hip with a clenched fist, three times.
	var down := pow(.5 + .5 * sin(t * .30 - 1.2), 1.6)
	palms[lower] = other - lat * .4 + front * lerpf(5.6, 4.4, down) + UP * lerpf(3.4, -5.4, down)

# How far the blade is off the ice, as a slope of the stick, for a rap on it.
func rap(m, step: float) -> float:
	var t: float = step - m.began
	if m.play == RAP:
		return .16 * absf(sin(t * .30)) * m.part
	if m.play == SLAM:
		return (.75 * smoothstep(4.0, 18.0, t) * (1.0 - smoothstep(20.0, 24.0, t)) + .10 * bell(t, 24, 34, 4)) * m.part
	return 0.0
