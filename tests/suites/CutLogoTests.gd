extends "res://tests/TestSuite.gd"
## CutLogoTests: tools/cut-logo.gd takes the plain background off a picture, and nothing of the logo.

const Cut := preload("res://tools/cut-logo.gd")

## a red ring with the background inside it, on `ground`
func _ring(ground: Color) -> Image:
	var i := Image.create_empty(64, 64, false, Image.FORMAT_RGBA8)
	i.fill(ground)
	for y in 64:
		for x in 64:
			var r := Vector2(x - 31.5, y - 31.5).length()
			if r < 24 and r > 12:
				i.set_pixel(x, y, Color.RED)
	return i

func cut_logo_tests() -> void:
	for ground: Color in [Color.WHITE, Color("23252c")]:
		var ring := _ring(ground)
		if not (Cut._plain(ring, 0) and Cut._ground(ring, 0).is_equal_approx(ring.get_pixel(0, 0))):
			fail("cut logo: " + "the background is found")
		var whole := Cut.cut(ring, ground)
		if not (whole.get_pixel(0, 0).a == 0 and whole.get_pixel(50, 32).is_equal_approx(Color.RED)):
			fail("cut logo: " + "the background goes, the logo stays")
		if not (whole.get_pixel(32, 32).a == 1):
			fail("cut logo: " + "the color inside the logo stays")
		if not (Cut.cut(ring, ground, true).get_pixel(32, 32).a == 0):
			fail("cut logo: " + "with holes it goes there too")
	var full := _ring(Color.WHITE).get_region(Rect2i(8, 8, 48, 48))
	if not (Cut.cut(full, Color.WHITE, false, true).get_pixel(24, 24).a == 1):
		fail("cut logo: " + "a round logo that fills the picture")
	var busy := _ring(Color.WHITE)
	busy.fill_rect(Rect2i(0, 0, 64, 30), Color.BLUE)
	if not (not Cut._plain(busy, 0)):
		fail("cut logo: " + "two colors along the edge are no background")
	if not (Cut._clear(_ring(Color(0, 0, 0, 0))) > .5 and Cut._clear(busy) == 0):
		fail("cut logo: " + "a logo that is cut out already")
