extends "res://tests/TestSuite.gd"
## The players' own faces from photos (view/hd/faces.gd, tools/faces.sh)
const Faces := preload("res://view/hd/faces.gd")

func face_tests() -> void:
	var before = Faces._book
	var ink := ShaderMaterial.new()
	ink.shader = preload("res://view/hd/live.gdshader")
	var page := ImageTexture.create_from_image(Image.create(4, 4, false, Image.FORMAT_RGBA8))
	Faces._book = {"some body": {"file": "test-face", "skin": "#ff8000", "hair": "#000000", "brow": "none", "look": "1 -1 0 0 0.5 0 0 2", "locks": "1.0"}, "no picture": {"file": "test-gone", "skin": "#ff8000"}}
	Faces._pictures["test-face"] = page
	Faces._pictures["test-gone"] = null
	Faces.wear(ink, "Some Body")
	if ink.get_shader_parameter("own_face") != true or ink.get_shader_parameter("face") != page:
		fail("face: a man with a photo does not wear it")
	if not (ink.get_shader_parameter("skin_color") as Vector3).is_equal_approx(Vector3(1, 128 / 255.0, 0)):
		fail("face: wrong skin")
	if ink.get_shader_parameter("brow_color") != null:
		fail("face: a color that is none was used")
	if ink.get_shader_parameter("look") != Vector4(1, -1, 0, 0) or ink.get_shader_parameter("gaze") != Vector4(.5, 0, 0, 2) or ink.get_shader_parameter("locks") != 1.0:
		fail("face: wrong proportions or hair")
	if not Faces.has("Some Body") or Faces.has("Any Other") or Faces.has("No Picture"):
		fail("face: wrong answer to who has one")
	if Faces.photo("Some Body") != null:
		fail("face: a photo for the goal card from nowhere")
	Faces._book["some body"]["photo"] = "test-face"
	if Faces.photo("Some Body") != page or Faces.photo("Any Other") != null:
		fail("face: wrong photo on the goal card")
	# No visor over a face of his own; everybody else as before.
	const Live := preload("res://view/hd/live.gd")
	for n in 20:
		var called := "Test Man %d" % n
		Faces._book[called.to_lower()] = {"file": "test-face"}
		if Live.wears_visor(called):
			fail("face: %s has a visor over it" % called)
		Faces._book.erase(called.to_lower())
		if Live.wears_visor(called) != (called.to_lower().md5_buffer()[0] < 179):
			fail("face: the visor of %s changed" % called)
	# The next man in the same place has nothing of him.
	for called in ["Any Other", "No Picture"]:
		Faces.wear(ink, "Some Body")
		Faces.wear(ink, called)
		if ink.get_shader_parameter("own_face") != false:
			fail("face: %s wears another man's face" % called)
		if ink.get_shader_parameter("locks") != 0.0:
			fail("face: %s has another man's hair" % called)
		for part in ["skin_color", "hair_color", "brow_color", "iris_color", "look", "gaze"]:
			if ink.get_shader_parameter(part) != null:
				fail("face: %s keeps another man's %s" % [called, part])
	Faces._pictures.erase("test-face")
	Faces._pictures.erase("test-gone")
	Faces._book = before
