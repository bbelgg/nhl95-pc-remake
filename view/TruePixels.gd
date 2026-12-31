class_name TruePixels
extends RefCounted
## No more pixels than the screen has. On a Mac with a Retina screen Godot gives every window twice
## the pixels each way, also on a plain second screen: a match full screen at 2560x1440 was drawn
## at 5120x2880 and made small again, 48 pictures a second instead of 75. Here the root viewport of
## a match is drawn at the size the screen shows. The menus are small whole pictures: left alone.
## In a browser the page keeps the count (tools/web/screen.js): an HD match has at most WEB pixels,
## and fewer when the machine does not keep up (tick()).

const MOST := 9.0e6         # more pixels than this (a 5K screen) are halved each way too
const WEB := [3.7e6, 2.6e6, 1.8e6, 1.25e6]     # 2560x1440, and steps down from it: about 0.7 of the pixels each
const LATE := 1.0 / 45.0    # a picture that took longer than this came late...
const TOO_MANY := 0.25      # ...and when so many did in two looks running, the next step down is tried
const LOOK := 150           # pictures between two such looks (the first WARM of a match do not count: things still load)
const WARM := 400
const HELPS := 0.92         # the pictures must come at least so much quicker, or it was not the pixels

static var _set := 1        # what the root is drawn at now: every pixel, or every second
static var _step := 0       # in WEB, for the rest of the visit
static var _held := false   # fewer pixels do not help this machine
static var _seen := 0
static var _bad := 0        # looks in a row with too many late ones
static var _late := 0
static var _spent := 0.0
static var _before := 0.0   # how long a picture took before the last step down, 0 without one

static func watch(root: Window) -> void:
	if DisplayServer.get_name() == "headless" or OS.has_feature("web"):
		return
	var again := fit.bind(root)
	if not root.size_changed.is_connected(again):
		root.size_changed.connect(again)
	if not root.dpi_changed.is_connected(again):
		root.dpi_changed.connect(again)      # (dragged to another screen)
	fit(root)

## A browser: an HD match is on the screen, or no more
static func limit(on: bool) -> void:
	if not OS.has_feature("web"):
		return
	var page := JavaScriptBridge.get_interface("nhl95Screen")
	if page != null:
		page.most = WEB[_step] if on else 0
	_seen = -WARM
	_late = 0
	_spent = 0.0
	_bad = 0
	_before = 0.0

## A browser, once a picture of an HD match: `delta` since the last one. True when the pixels changed.
static func tick(delta: float) -> bool:
	if delta > 0.25:
		return false            # the page was hidden, or something loaded
	_seen += 1
	if _seen <= 0:
		return false
	_spent += delta
	_late += int(delta > LATE)
	if _seen < LOOK:
		return false
	var each := _spent / _seen
	_bad = _bad + 1 if float(_late) / _seen > TOO_MANY else 0
	var was := _step
	if _before > 0.0 and each > _before * HELPS:
		_step -= 1              # as slow as before: it waits for the processor, so back to the finer picture
		_held = true
		_before = 0.0
	elif _bad > 1 and not _held and _step < WEB.size() - 1:
		_before = each
		_step += 1
	else:
		_before = 0.0
	_seen = 0
	_late = 0
	_spent = 0.0
	if was == _step:
		return false
	var before := _before
	limit(true)
	_before = before
	_seen = -LOOK / 3
	return true

## the window's pixels for each pixel of its screen, one way
static func waste(root: Window) -> int:
	if root.content_scale_mode != Window.CONTENT_SCALE_MODE_CANVAS_ITEMS:
		return 1
	var own := maxf(DisplayServer.screen_get_scale(root.current_screen), 1.0)
	var by := maxi(1, roundi(DisplayServer.screen_get_max_scale() / own))
	if by == 1 and float(root.size.x) * root.size.y > MOST:
		by = 2
	return by

static func fit(root: Window) -> void:
	if DisplayServer.get_name() == "headless" or OS.has_feature("web"):
		return
	var by := waste(root)
	if by == 1 and _set == 1:
		return
	_set = by
	# The canvas keeps its 384x216; only the pixels under it change. The rest of the picture (the
	# place on the screen, the mouse) goes through the same transform.
	root.global_canvas_transform = Transform2D().scaled(Vector2.ONE / by)
	var sharp := Vector2i(Vector2(root.content_scale_size) * root.get_stretch_transform().get_scale() + Vector2(.5, .5))
	RenderingServer.viewport_set_size(root.get_viewport_rid(), maxi(2, sharp.x / by), maxi(2, sharp.y / by))
