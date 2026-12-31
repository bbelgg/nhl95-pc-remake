extends RefCounted
# The faceoff. The two centers bend over the dot, a stick's length apart and each a little to his right,
# so that both sticks are seen between them. The bodies are calm; the sticks do the work. They follow the
# match's own frames, so a press of the button is seen: the blade hovers, comes down on the ice, jabs at the
# other one, winds back and sweeps over the dot, too early too. When the puck is there the winner hooks it and
# pulls it where it goes. The referee holds the puck, leans in and lets it fall. The others bend their knees.
# It only draws, and nothing here tells when the puck will drop before the match's own referee does:
# all of it goes by the time since they lined up, or by those frames, until his hand opens.
const Scene := preload("res://view/DrawnScene.gd")
const UP := Vector3(0, .854, .52)       # as in live.gd
const AWAY := Vector3(0, .52, -.854)
const STICK := 23.0
const REACH := 9.1
const FRAMES := {360: PI, 361: PI, 362: PI, 363: PI, 365: 0.0, 366: 0.0, 367: 0.0, 368: 0.0}    # of the draw, and where he faces
const WAITS := {359: PI, 364: 0.0}      # he stands at the dot before it
const SWEEP := 9.0          # steps the winner's blade takes with the puck
# Over the dot; pulling the puck to his right, to his left, straight back; beaten to it. How much further
# he leans and how far his shoulders turn: little, the arms do it.
enum {SET, PULL, PUSH, HAUL, BEATEN, BODIES}
const BENDS := [[0.0, 0.0], [-.15, .34], [-.15, -.34], [-.20, .06], [.05, -.08]]
# What the match's frames do with the stick.
enum {HOVER, ICED, WIND, THROUGH, END}
const STROKES := {359: HOVER, 364: HOVER, 360: ICED, 365: ICED, 361: WIND, 366: WIND, 362: THROUGH, 367: THROUGH, 363: END, 368: END}
const SETTLES := 60.0       # steps after they line up everybody is down, the earliest drop is at 180
const BRACES := 120.0       # ...the others bend their knees...
const LEANS_IN := 85.0      # ...and the referee bends over the dot
# The referee's frames at the dot: which way he faces, 1 the right of the picture.
const DROPS := {703: 1, 843: 1, 844: 1, 711: -1, 845: -1, 846: -1}
const OPENS := 5.0          # steps from the start of his drop to the open hand...
const FALLS := 12.0         # ...and from there to the ice

var first := -1
var bodies := {}            # pose of the match's -> where he faces
# The answer of `hold`.
var top := Vector3.ZERO     # the end of the stick...
var heel := Vector3.ZERO    # ...the heel of the blade...
var grips := [0.0, 0.0]     # ...and how far down each hand is, the lower and the upper one
var waited := -1.0          # steps since they lined up, -1 when they are not
var let_go := -1.0          # when the referee began to drop the puck
var disc: Sprite2D          # the puck in his hand

func extend(live) -> void:
	first = live.table.size() / 4
	for q in first:
		var f := int(live.table[q * 4 + 3])
		if FRAMES.has(f) and int(live.table[q * 4 + 2]) >> 4 == 0:
			bodies[q] = FRAMES[f]
	live.lib.resize((first + BODIES * 2) * live.PARTS * 16)
	for k in BODIES * 2:
		live.table.append_array(PackedFloat32Array([.4, 0, 11, 359]))
		# The second lot is for the one who faces the camera.
		var how: Array = BENDS[k % BODIES]
		bend(live, live.stance.at(live.stance.CROUCH, live.stance.EVEN, 2 * (k / BODIES)), first + k, how[0], how[1])

# Once a picture, before the men.
func watch(game, habits, step: float) -> void:
	waited = step - habits.pending if habits.pending >= 0 and not habits.taped(game) else -1.0

func body(kind: int, faces: float) -> int:
	return first + kind + (BODIES if absf(faces) > 2.0 else 0)

func has(p: int) -> bool:
	return p >= first and p < first + BODIES * 2

# A copy of a pose whose upper body leans on forward and turns about the spine.
func bend(live, from: int, to: int, lean: float, twist: float) -> void:
	var i: int = from * live.PARTS * 16
	var o: int = to * live.PARTS * 16
	for k in live.PARTS * 16:
		live.lib[o + k] = live.lib[i + k]
	var place := func(part: int) -> Vector3: return Vector3(live.lib[i + part * 16 + 3], live.lib[i + part * 16 + 7], live.lib[i + part * 16 + 11])
	var hips: Vector3 = place.call(live.PELVIS)
	var spine: Vector3 = (place.call(live.NECK) - hips).normalized()
	var ahead := AWAY
	var over := UP.cross(ahead)
	var turn := Basis(over, lean) * Basis(spine, twist* -1.0)
	for part in [live.SPINE, live.NECK, live.HEAD, live.UPPER, live.UPPER_R, live.FORE, live.FORE_R, live.HAND, live.HAND_R, live.SHAFT, live.BLADE]:
		# He keeps his eyes on the dot.
		var by := turn if part != live.HEAD else Basis(over, lean * .3)
		var at: Vector3 = turn * (place.call(part) - hips) + hips
		for c in 3:
			var v := by * Vector3(live.lib[i + part * 16 + c * 4], live.lib[i + part * 16 + c * 4 + 1], live.lib[i + part * 16 + c * 4 + 2])
			for k in 3:
				live.lib[o + part * 16 + c * 4 + k] = v[k]
			live.lib[o + part * 16 + c * 4 + 3] = at[c]
	# He goes on from the dot with his blade, not from where the picture had it, far out to the side.
	var feet: float = minf(live.lib[i + live.SKATE * 16 + 7], live.lib[i + live.SKATE_R * 16 + 7]) - 2.6
	var y := 6.0
	var blade: int = o + live.BLADE * 16
	live.lib[blade + 3] = hips.x
	live.lib[blade + 7] = y
	live.lib[blade + 11] = (feet - y) * 1.642

# He stands at the dot and the puck is not dropped yet: his blade is down already.
func waiting(game, live, scene: Scene, j: int, m, p: int, other: int) -> bool:
	if other < 0 or m.still <= 2 and waited < 0 or not WAITS.has(int(live.table[p * 4 + 3])) or scene.kind == Scene.REPLAY \
			or game.sprites[14].visible and not game.sim.faceoff_pending:
		return false
	var dot: Vector2 = (game.sprites[other].position - game.sprites[j].position) * .5
	return absf(dot.x) < 5 and absf(dot.y) < 13

# The pose for him now, and how far the draw is.
func choose(game, live, scene: Scene, j: int, m, p: int, mirror: bool, step: float) -> int:
	var gone: float = step - m.time
	var fresh: bool = m.time < 0 or gone < 0 or gone > 20
	var other: int = live.facing(scene, j)
	var waits := waiting(game, live, scene, j, m, p, other)
	var on: bool = (bodies.has(p) or waits) and scene.entities[j].line_slot == 4
	# Until his stick goes down, or it is time, he stands up to the dot.
	var up: bool = waits and waited >= 0 and waited < SETTLES - 20.0 * (j / 6)
	m.stroke = STROKES.get(int(live.table[p * 4 + 3]), HOVER)
	m.draw = (1.0 if on and not up else 0.0) if fresh else live.toward(m.draw, 1.0 if on and not up else 0.0, gone, 7.0 if on and m.pulled < 0 else 4.0)
	if m.draw < .004:
		m.draw = 0.0
		m.pulled = -1.0
		m.sweep = Vector2.ZERO
	if not on:
		return p
	var own: Vector2 = game.sprites[j].position
	if m.pulled < 0 and other >= 0:
		m.dot = (own + game.sprites[other].position) * .5
	if waits:
		m.facing = WAITS[int(live.table[p * 4 + 3])]
		if up:
			return live.stance.at(live.stance.STAND, live.stance.EVEN, live.stance.view_of(m.facing))
		return body(SET, m.facing)
	var puck: Sprite2D = game.sprites[14]
	var off: Vector2 = puck.position - m.dot
	off = Vector2(-off.x if mirror else off.x, -off.y)
	if m.pulled < 0 and off.length() > 1.0 and off.length() < 40 and scene.entities[14].zi > -50:
		m.pulled = step
	if m.pulled >= 0 and off.length() > 1.0 and step - m.pulled < 6:
		# He whose way it goes has it. The other is beaten to it and slides past on his own side.
		var home := Vector2(0, signf(m.dot.y - own.y))
		var way := off.normalized()
		m.won = way.dot(home) > 0.0 or way.dot(home) == 0.0 and j < 6
		m.sweep = way * 13.0
	m.facing = bodies[p]
	if m.pulled < 0:
		return body(SET, m.facing)
	if not m.won:
		return body(BEATEN, m.facing)
	if absf(m.sweep.x) < 3.0:
		return body(HAUL, m.facing)
	# To the right of the picture is his left when he faces the camera.
	return body(PULL if (m.sweep.x > 0) == (bodies[p] == 0.0) else PUSH, m.facing)

# He breathes over the dot, and his weight goes from skate to skate.
func sway(m, j: int, step: float) -> Vector3:
	if m.pulled >= 0:
		return Vector3.ZERO
	var t := step * .07 + j * 1.9
	return (Vector3(sin(t) * .35, 0, 0) + UP * .16 * sin(t * 2.0 + .6)) * m.draw

# Where his blade wants to be, from the dot: to the side of his top hand, ahead of him, up. And how fast it goes.
static func stroke(m, step: float) -> Array:
	var t: float = step + m.slot * 23.0
	match m.stroke:
		HOVER:
			# Over the ice on his own side: small circles, and now and then two taps.
			var knock := fmod(t, 46.0)
			var up := .7 + .4 * sin(t * .13)
			if knock < 20.0:
				up = 2.6 * absf(sin(knock / 20.0 * TAU))
			return [Vector3(-1.0 + 2.2 * sin(t * .10), -3.4 + 1.3 * cos(t * .10), up), 2.4]
		ICED:
			# On the ice before the dot. He jabs at the other blade and takes it back.
			var jab := fmod(t, 40.0) / 18.0
			var out := sin(jab * PI) if jab < 1.0 else 0.0
			var side := sin(t * .12) * (1.0 - out)
			return [Vector3(-.6 + 1.3 * side - 2.6 * out, -2.4 + 2.8 * out, .9 * maxf(sin(jab * TAU), 0.0) if jab < 1.0 else 0.0), 1.5]
		WIND:
			return [Vector3(-3.0, -3.6, 2.6), 1.8]
		THROUGH:
			return [Vector3(1.2, 1.2, 0), 1.9]
	return [Vector3(-3.4, -4.2, .3), 3.4]      # back to him, where it is seen

# Where the stick is. `lat` points to the side of his top hand, root is that shoulder.
func hold(m, own: Vector2, feet: float, root: Vector3, other: Vector3, lat: Vector3, front: Vector3, step: float, gone: float) -> void:
	var to: Vector2 = m.own(m.dot - own)
	var dot := Vector3(to.x, to.y, (feet - to.y) * 1.642)
	var off := Vector3.ZERO     # of the blade from the dot, in the picture's own directions
	# They stand behind one another: each has his blade out on the side he shoots from, or the back of
	# the near one would hide them both.
	var open := lat * (-6.0 if front.z < 0 else -5.6)
	if m.pulled < 0:
		var want := stroke(m, step)
		m.blade = want[0] if m.draw < .05 else m.blade + (want[0] - m.blade) * (1.0 - exp(-gone / float(want[1])))
		off = open + lat * m.blade.x + front * m.blade.y + UP * m.blade.z
	else:
		var from: Vector3 = open + lat * m.blade.x + front * m.blade.y + UP * m.blade.z
		var past := smoothstep(0.0, SWEEP, step - m.pulled)
		if m.won:
			# Over the puck first, then back with it.
			var over: Vector3 = front * 1.2 - lat * .6
			var end := Vector3(m.sweep.x, m.sweep.y, -1.642 * m.sweep.y)
			off = from.lerp(over, past).lerp(over.lerp(end, past), past)
		else:
			# Knocked aside, and up.
			off = from.lerp(front * 2.6 - lat * 3.4, past) + UP * 2.2 * sin(past * PI * .8)
	var ground := dot + off
	# The top hand by his hip, the end of the stick out behind it. It goes a little the way the blade does.
	var fist := root + lat * 1.5 + front * 3.3 - UP * 6.5 + off.slide(UP).limit_length(6.0) * .16
	var toe := (ground - fist).slide(UP).normalized()
	heel = ground - toe * 2.7
	fist = root + (fist - root).limit_length(REACH * .97)
	var line := heel - fist
	var far := line.length()
	line /= far
	# The other as far down as that arm reaches.
	var low := far * .56
	while low > 5.0 and (fist + line * low).distance_to(other) > REACH + .8:
		low -= .3
	# He holds it a little short of its end. What it still lacks nobody sees.
	var spare := clampf(STICK - far, .7, 3.2)
	top = fist - line * spare
	grips[0] = (spare + low) / (spare + far)
	grips[1] = spare / (spare + far)

# --- The referee ---

# His pose at the dot: up with the puck in his hand, then bent over it. NAN in m.facing: he is not there.
func judge(game, live, m, frame: int, step: float) -> int:
	m.facing = NAN
	if not DROPS.has(frame):
		let_go = -1.0
		return -1
	m.facing = DROPS[frame] * PI / 2
	if frame == 703 or frame == 711:
		if waited >= 0 and game.sim.puck.timer_a > 0x11 or waited < 0:
			let_go = -1.0
	elif let_go < 0 or let_go > step:
		let_go = step
	var bent := waited >= LEANS_IN or let_go >= 0
	return live.stance.at(live.stance.OVER if bent else live.stance.TALL, live.stance.EVEN, 0)

# Where his palm is, `near` the arm on the camera's side. It has the puck; the other hangs at his side, and
# leans on his knee when he bends down.
func palm(m, near: bool, root: Vector3, out: Vector3, front: Vector3, knee: Vector3, step: float) -> Vector3:
	var down := smoothstep(LEANS_IN - 4.0, LEANS_IN + 22.0, waited) if waited >= 0 else 1.0
	if let_go >= 0:
		down = 1.0
	if not near:
		return (root - UP * 8.6 + front * 1.4 + out * 1.0).lerp(knee + UP * 2.4 + front * 1.4 + out * .3, down)
	var held := root - UP * 5.2 + front * 5.0 - out * 1.2
	# Out over the dot, higher than the center who stands before him.
	var over := root + (front * .80 - UP * .56 - out * .05).normalized() * 8.9
	if let_go >= 0:
		# The hand dips, opens and goes back up out of their way.
		var t := step - let_go
		over += -UP * .9 * smoothstep(0.0, OPENS, t) + (UP * 3.0 - front * 2.0) * smoothstep(OPENS + 1.0, OPENS + 9.0, t)
	return held.lerp(over, down)

# The puck in his hand and on its way down.
func puck(live, m, parent: Node2D, hand: Vector3, scaled: Vector2, step: float) -> void:
	if disc == null:
		disc = Sprite2D.new()
		disc.name = "DroppedPuck"
		disc.texture = rubber()
		disc.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
		parent.add_child(disc)
	disc.visible = waited >= 0
	if not disc.visible:
		return
	var at := hand - UP * .9
	if let_go >= 0 and step - let_go > OPENS:
		if m.fired < let_go:
			m.fired = let_go
			m.hand = at
		at = m.hand
		var t := minf((step - let_go - OPENS) / FALLS, 1.0)
		var floor_y: float = (at - Vector3(.5, live.ICE, 0)).dot(UP)
		at += Vector3(signf(m.facing) * 3.6 * t, 0, 0) - UP * floor_y * t * t
	disc.position = m.shown(Vector2(at.x, at.y)) / scaled
	disc.scale = Vector2.ONE * .1 * m.size / scaled

# A puck seen from above at an angle: ten pixels for one of the match.
static func rubber() -> ImageTexture:
	var size := Vector2i(40, 28)
	var pixels := PackedByteArray()        # the browser's engine has no Image.create
	pixels.resize(size.x * size.y * 4)
	for y in size.y:
		for x in size.x:
			var top := Vector2((x - 19.5) / 17.0, (y - 10.5) / 8.5).length()
			var low := Vector2((x - 19.5) / 17.0, (y - 16.5) / 8.5).length()
			var side := absf(x - 19.5) < 17.0 and y > 10 and y < 17
			var a := clampf((1.06 - minf(top, low)) * 9.0, 0.0, 1.0) if not side else 1.0
			var l := .17 + .10 * clampf((.8 - top) * 3.0, 0.0, 1.0) if top < 1.0 else .05
			var i := (y * size.x + x) * 4
			pixels[i] = int(l * 235)
			pixels[i + 1] = int(l * 245)
			pixels[i + 2] = int(l * 275)
			pixels[i + 3] = int(a * 255)
	return ImageTexture.create_from_image(Image.create_from_data(size.x, size.y, false, Image.FORMAT_RGBA8, pixels))
