extends RefCounted
# The men on both benches: the live skater (live.gd) sitting, seen from the side like those in the penalty
# boxes (box.gd), his face to the ice. The match gives each seat one of three poses (HdArena._bench): he
# sits, he leans out to see, or he is up with an arm in the air. Here he goes from one to the next, and he
# looks where the puck is. All of them share one picture that is painted only while somebody moves and the
# benches are seen; stands.gd draws it where the painted men were, below the glass.
const Live := preload("res://view/hd/live.gd")
const Studio := preload("res://view/hd/studio.gd")
const SPAN := Vector2(16, 17)       # half a man's tile in rink units...
const SOLE := 4.0                   # ...and from its lower edge up to his place on the floor
const TILES := Vector2i(4, 4)
const SEATS := 8
const MEN := SEATS * 2
const RIGHT := PI / 2 + .12         # to the ice, and a little to the camera
const TAKES := 9.0                  # steps from one pose to the next...
const TURNS := .07                  # ...and radians a step his head turns
const EVERY := 2.0                  # steps between two pictures while he does
const LOOKS := 40.0                 # steps between two glances at the puck
enum {SITS, LEANS, CHEERS, BODIES}
# Hips forward and up, lean, skates.
const STANDS := [
	[-4.6, 7.6, .34, Vector3(-1.9, 1.7, 1.7), Vector3(1.9, 1.3, 1.7)],
	[-4.2, 7.7, .74, Vector3(-2.3, .7, 1.7), Vector3(2.3, .3, 1.7)],
	[-4.4, 7.8, .06, Vector3(-2.2, 1.5, 1.7), Vector3(2.2, 2.1, 1.7)]]
# Each seat a little different, as in the boxes: how far the stick leans, his head turned and bent, a hand
# on his knee, more yaw.
const WAYS := [[-.02, .08, .10, false, .0], [-.12, -.16, .02, true, .10], [.05, .14, .20, false, -.08], [-.06, .0, .06, true, .16],
	[.02, -.10, .14, false, .06], [-.10, .10, .0, false, -.05], [.06, .04, .24, true, .04], [-.03, -.06, .08, false, .12]]

var game
var stage
var live
var port: SubViewport
var bodies := []
var men := []                       # Live.Man, for each seat
var rises := PackedFloat32Array()   # per man, how much of him leans and how much cheers
var looks := PackedFloat32Array()
var watched := PackedFloat32Array() # where he turns his head...
var glanced := -1                   # ...and since when
var settled := PackedByteArray()    # the poses, once nobody moves
var who := PackedInt32Array()       # his place in the roster, -1 for nobody known
var sides := [null, null]           # the teams they are of: a highlight shows two others
var now := PackedFloat32Array()
var now_tex: ImageTexture
var fine := 0
var kit := []
var since := -1.0
var painted := -1.0
var stale := true
var shown := 0                      # the seats in the last picture, a bit each

static func extend(l) -> void:
	for k in BODIES:
		var how: Array = STANDS[k]
		var p: int = l.table.size() / 4
		l.lib.resize((p + 1) * l.PARTS * 16)
		l.table.append_array([1.0, 1.0, 0.0, 0.0])
		l.habits.body(l, p - l.habits.first, Vector2(how[0], how[1]), how[2], [how[3], how[4]], 0.0, [.12, .12])

func _init(g, s, l) -> void:
	game = g
	stage = s
	live = l
	port = Studio.port("Benches", true)
	now.resize(Live.ROW * MEN * 4)
	now_tex = ImageTexture.create_from_image(picture())
	rises.resize(MEN * 2)
	looks.resize(MEN)
	watched.resize(MEN)
	who.resize(MEN)
	who.fill(-1)
	var digits := HdAssets.texture(HdAssets.root + "/baked/numbers.png")
	var half := Vector2.ONE / Vector2(TILES)
	for k in MEN:
		var cell := Vector2i(k % TILES.x, k / TILES.x)
		var body := MeshInstance3D.new()
		body.mesh = live.mesh[0]
		var ink := ShaderMaterial.new()
		ink.shader = Live.SHADER
		ink.set_shader_parameter("tile", Vector4(-1 + half.x * (2 * cell.x + 1), 1 - half.y * (2 * cell.y + 1), half.x, half.y))
		ink.set_shader_parameter("span", SPAN)
		ink.set_shader_parameter("pivot", Vector2(Live.FOOT.x, SPAN.y - SOLE))
		ink.set_shader_parameter("slot", k)
		ink.set_shader_parameter("poses", live.poses_tex)
		ink.set_shader_parameter("now", now_tex)
		ink.set_shader_parameter("digits", digits)
		body.material_override = ink
		port.add_child(body)
		bodies.append(body)
		var m := Live.Man.new()
		m.count = BODIES
		for b in BODIES:
			m.who[b] = live.benched + b
			m.heads[b] = (live.benched + b) * Live.PARTS * 16
		men.append(m)
	game.add_child(port)

func picture() -> Image:
	return Studio.rows(now, MEN)

func release() -> void:
	live = null
	stage = null
	game = null
	sides = [null, null]

# His picture, and where it goes when his seat has its floor there, in units of the stands.
func tile_of(k: int) -> Rect2:
	var one := SPAN * 2.0 * fine
	return Rect2(Vector2(k % TILES.x, k / TILES.x) * one, one)

func place_of(k: int, floor_at: Vector2) -> Rect2:
	var unit: float = 5.0 * Live.SKATER * (1.0 + Live.TALLER * Live.heft(player_of(k)))
	return Rect2(floor_at - Vector2(SPAN.x, SPAN.y * 2.0 - SOLE) * unit, SPAN * 2.0 * unit)

# Nobody sits there: a short roster.
func vacant(k: int) -> bool:
	return who[k] < 0 and game.sim.teams[k / SEATS].info != null

func player_of(k: int) -> Database.Player:
	var team = game.sim.teams[k / SEATS]
	return team.info.player(who[k]) if team.info != null and who[k] >= 0 else null

# After the stands. Whether they have to be drawn anew: the picture has another size, or other men sit there.
func sync(step: float, crowd) -> bool:
	if live.scale <= 0:
		return false
	var anew := false
	if fine != live.scale:
		fine = live.scale
		port.size = Vector2i(SPAN * 2) * fine * TILES
		for body in bodies:
			body.material_override.set_shader_parameter("density", float(fine))
		anew = true
	var pack = stage.pack
	if kit.is_empty() or kit[0] != stage.palette or kit[1] != pack.worn or kit[2] != pack.identities or kit[3] != pack.jerseys:
		kit = [stage.palette, pack.worn.duplicate(), pack.identities.duplicate(), pack.jerseys.duplicate()]
		stale = true
		for k in MEN:
			var t := k / SEATS
			stage.binder.colors(bodies[k].material_override, stage.palette, t, pack.worn[t], pack.identities[t], pack.jerseys[t] == 1)
	for t in 2:
		if sides[t] != game.sim.teams[t].info:
			sides[t] = game.sim.teams[t].info
			for n in SEATS:
				who[t * SEATS + n] = -1
			glanced = -1
	var turn := int(step / LOOKS)
	var again := turn != glanced
	glanced = turn
	if again and seat():
		anew = true
	var gone := step - since if since >= 0 else 100.0
	if gone < 0 or gone > 30:
		gone = 100.0
	since = step
	if again or gone >= 100.0:
		# Now and then, and in steps, so that they do not move all the time.
		var puck: Vector2 = game.sprites[14].position * 5.0
		for k in MEN:
			var off: Vector2 = puck - crowd.floors[k]
			# A head turns to his left above zero (live.gdshader): up the rink, for a man who faces the ice.
			var to_puck := clampf(-atan2(off.y, maxf(off.x, 150.0)), -.8, .8)
			if absf(to_puck - watched[k]) > .3:
				watched[k] = to_puck
	var poses: PackedByteArray = crowd.bowl.poses.slice(HdArena.FAN_COUNT)
	var there := seen(crowd)
	if there & ~shown:
		stale = true        # another seat came into view
	if poses == settled and watched == looks and not stale and not anew:
		return false
	var still := true
	for k in MEN:
		var pose: int = poses[k]
		for b in 2:
			var to := 1.0 if pose == b + 1 else 0.0
			var is_now := rises[k * 2 + b]
			if is_now != to:
				rises[k * 2 + b] = move_toward(is_now, to, gone / TAKES)
				still = false
		if looks[k] != watched[k]:
			looks[k] = move_toward(looks[k], watched[k], gone * TURNS)
			still = false
	settled = poses if still else PackedByteArray()
	stale = stale or anew or not still
	if stale and there and (there & ~shown or gone >= 100.0 or anew or step - painted >= EVERY or step < painted):
		painted = step
		stale = false
		shown = there
		var mine: PackedFloat32Array = live.now
		live.now = now
		for k in MEN:
			bodies[k].visible = there >> k & 1 == 1
			if bodies[k].visible:
				sit(k)
		now = live.now
		live.now = mine
		now_tex.update(picture())
		port.render_target_update_mode = SubViewport.UPDATE_ONCE
	return anew

# Who sits where. A man keeps his seat until he goes over the boards; then one who came back has it.
func seat() -> bool:
	var other := false
	for t in 2:
		var team = game.sim.teams[t]
		if team.info == null:
			continue
		var empty := []
		for n in SEATS:
			var is_there: int = who[t * SEATS + n]
			if is_there < 0 or team.entity_of[is_there] != -2:
				empty.append(t * SEATS + n)
		if empty.is_empty():
			continue
		for i in team.entity_of.size():
			if empty.is_empty():
				break
			if team.entity_of[i] != -2 or who.slice(t * SEATS, (t + 1) * SEATS).has(i):
				continue
			var player: Database.Player = team.info.player(i)
			if player == null or player.goalie:
				continue
			var k: int = empty.pop_front()
			who[k] = i
			var ink: ShaderMaterial = bodies[k].material_override
			ink.set_shader_parameter("shirt_number", player.number)
			ink.set_shader_parameter("build", Live.girth(Live.heft(player)))
			ink.set_shader_parameter("visor", Live.wears_visor(player.full_name(), team.info))
			Live.Faces.wear(ink, player.full_name(), team.info)
			other = true
		for k in empty:
			# Nobody is left for it: the man who sat there is on the ice.
			if who[k] >= 0:
				who[k] = -1
				other = true
	return other

# A bit for each seat in view, or nearly.
func seen(crowd) -> int:
	var layer: Node2D = crowd.bowl.layer
	if not is_instance_valid(layer) or not layer.is_visible_in_tree():
		return 0
	var view: Rect2 = layer.get_global_transform_with_canvas().affine_inverse() * game.get_viewport_rect()
	var bits := 0
	for k in MEN:
		var at: Vector2 = crowd.floors[k]
		if vacant(k):
			continue
		if at.x > view.position.x - 110 and at.x < view.end.x + 110 and at.y > view.position.y - 40 and at.y < view.end.y + 230:
			bits |= 1 << k
	return bits

func sit(k: int) -> void:
	var how: Array = WAYS[(k * 3 + k / SEATS) % WAYS.size()]
	var m = men[k]
	var leans := smoothstep(0.0, 1.0, rises[k * 2])
	var cheers := smoothstep(0.0, 1.0, rises[k * 2 + 1])
	m.share[SITS] = 1.0 - leans - cheers
	m.share[LEANS] = leans
	m.share[CHEERS] = cheers
	m.yaw = RIGHT + how[4]
	live.settle(m)
	var base := k * Live.ROW * 4
	live.poses_row(m, base)
	live.now[base + 9] = 1.0
	live.now[base + 10] = clampf(how[1] + looks[k], -.9, .9)
	live.now[base + 11] = how[2] * (1.0 - cheers) - leans * .25
	var up := Live.UP
	var roots := [live.mix_origin(m, Live.UPPER), live.mix_origin(m, Live.UPPER_R)]
	var lat: Vector3 = (roots[1] - roots[0]).slide(up).normalized()
	var front := up.cross(lat)
	if front.dot(live.mix_col(m, Live.HEAD, 2)) < 0:
		front = -front
	# The blade stands on the floor between his toes.
	var heel := Live.FOOT + front * 4.6 + up * 1.0
	var axis: Vector3 = -(up + front * how[0]).normalized()
	var top := heel - axis * Live.STICK
	live.put(base + 16 + 6 * 16, axis.cross(Vector3(.3, .2, 1)).normalized(), axis * Live.STICK / 24.28, Vector3.ZERO, top, Vector3.ZERO, true)
	var toe := (front * .25 + lat).normalized()     # along the bench: the boards are near
	var rise := Live.rise_of(toe, axis)
	live.put(base + 16 + 7 * 16, rise, toe, rise.cross(toe), heel, Vector3.ZERO, false)
	for s in 2:
		var out := lat * (1.0 if s == 1 else -1.0)
		var near_one := s == 1
		var root: Vector3 = roots[s]
		var palm := top + axis * Live.STICK * ((.50 if near_one else .64) + .17 * leans)      # lower when he leans out
		var holds: bool = near_one or not how[3]
		if not holds:
			palm = live.mix_origin(m, Live.SHIN + s) + up * (1.5 - 2.5 * leans) - front * (1.4 - 3.4 * leans)      # on his knee
		if s == 0:
			# One arm goes up, the other keeps the stick.
			palm = palm.lerp(root + up * 8.0 + front * 4.4 + out * .4, cheers)
			holds = holds and cheers < .3
		live.arm(base + 16, s, root, (root + palm) * .5 + (out * .7 * (1.0 - leans) - up * (1.0 - cheers) - front * .3) * 3.0, palm, axis, near_one, holds, out)
