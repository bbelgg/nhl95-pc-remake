class_name Glide
extends RefCounted
## Smooth motion of the match picture on big screens. The match moves 60 times a second and in
## whole pixels of its 384x216 picture; in fullscreen such a pixel is several screen pixels wide,
## and on a screen that is not 60 Hz the steps stay up for uneven times: both show as hops. This
## keeps where everything was at the last two steps, with the fractions the match has (16.16
## positions), and gives the place in between for the moment a frame is drawn, on whole screen
## pixels. View only: it reads the match, never writes to it.
## The picture is half a step (8 ms) older on average than without it.

const CAMERA_EASE := 0.4        # the camera moves whole pixels a step: eased, its speed is even
const MEND := 0.82              # an online correction: the part of it still left a step later
const JUMP := 40.0              # farther in one step is not motion (a faceoff, a cut): no gliding

var camera := Vector2.ZERO      # what at() last gave: the view's origin in the rink's pixels
var _cam_goal := Vector2.ZERO
var _cam := Vector2.ZERO
var _cam_prev := Vector2.ZERO
var _cam_set := false
var _pos: PackedVector3Array = []       # per entity: x, y on the ice and the height
var _prev: PackedVector3Array = []
var _off: PackedVector3Array = []       # per entity: how far a correction still has to glide...
var _off_prev: PackedVector3Array = []  # ...and a step before
var _f := 1.0

static func wanted() -> bool:
	if DisplayServer.get_name() == "headless":
		return false
	return not PerfLog.switch_on("NHL_NO_GLIDE", "noglide")

## before the match's work of a physics frame: what is shown now is where the motion starts
func begin_step() -> void:
	_prev = _pos.duplicate()
	_off_prev = _off.duplicate()
	for i in _off.size():
		_off[i] = _off[i] * MEND if _off[i].length_squared() > 0.04 else Vector3.ZERO
	_cam_prev = _cam
	_ease()

func _ease() -> void:
	var d := _cam_goal - _cam_prev
	if absf(d.x) > JUMP or absf(d.y) > JUMP:
		_cam_prev = _cam_goal
		_cam = _cam_goal
	elif d.length_squared() < 0.0025:
		_cam = _cam_goal
	else:
		_cam = _cam_prev + d * CAMERA_EASE

## the state after a step (or a seek of the replay): the view's origin and the entities
func take(origin: Vector2, ents: Array) -> void:
	_cam_goal = origin
	if not _cam_set:
		_cam_set = true
		_cam_prev = origin
	_ease()
	if _pos.size() != ents.size():
		_pos.resize(ents.size())
		_prev.resize(0)
	for i in ents.size():
		var e = ents[i]
		# (a replay's pictures have whole pixels only)
		_pos[i] = Vector3(e.x / 65536.0, e.y / 65536.0, e.z / 65536.0) if e is Entity else Vector3(e.xi, e.yi, e.zi)
	if _prev.size() != _pos.size():
		_prev = _pos.duplicate()

## an online match corrected its guess of the other player (Rollback.correction: per entity, where
## the picture had it minus where it belongs): everybody stays where the picture has them and glides
## to the right place within some steps. Before take() of the same step.
func absorb(correction: PackedVector3Array) -> void:
	if correction.size() != _prev.size():
		return
	if _off.size() != correction.size():
		_off.resize(correction.size())
		_off.fill(Vector3.ZERO)
		_off_prev = _off.duplicate()
	for i in correction.size():
		var d := correction[i]
		if d == Vector3.ZERO:
			continue
		_prev[i] -= d
		_off_prev[i] += d
		_off[i] += d * MEND
		if Vector2(_off[i].x, _off[i].y).length() > JUMP:      # another faceoff, not a correction
			_off[i] = Vector3.ZERO
			_off_prev[i] = Vector3.ZERO

## A match added during a render frame can draw before its first physics step.
func has_sample() -> bool:
	return _cam_set

## the moment to show: f of the way from the step before to the last one
func at(f: float) -> void:
	_f = clampf(f, 0.0, 1.0)
	camera = _cam_prev.lerp(_cam, _f)

## an entity at that moment: x, y on the ice and the height
func entity(i: int) -> Vector3:
	var a := _prev[i]
	var b := _pos[i]
	var at := b if absf(b.x - a.x) > JUMP or absf(b.y - a.y) > JUMP else a.lerp(b, _f)
	return at if _off.is_empty() else at + _off_prev[i].lerp(_off[i], _f)
