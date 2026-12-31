extends Node2D
## One material per skater. Keep atlas coordinates in step with the live pose.
var ink := ShaderMaterial.new()
var last_patch: Array = []
var last_value := -1
var last_flip := false
var last_crest: Texture2D
var last_dark := false
var contacts: Array = []

func _init() -> void:
	show_behind_parent = true
	ink.shader = preload("res://shaders/jersey.gdshader")

func clear(sprite: Sprite2D) -> void:
	sprite.material = null
	visible = false
	last_patch = []

func apply(patch: Array, team_crest: Texture2D, away: bool, value: int, sprite: Sprite2D) -> void:
	if patch.is_empty():
		clear(sprite)
		return
	if last_patch == patch and last_flip == sprite.flip_h and last_value == value \
			and last_crest == team_crest and last_dark == away and sprite.material == ink:
		return
	last_patch = patch
	last_flip = sprite.flip_h
	last_value = value
	last_crest = team_crest
	last_dark = away
	ink.set_shader_parameter("print_map", patch[1])
	ink.set_shader_parameter("digits", patch[2])
	ink.set_shader_parameter("crest", team_crest)
	ink.set_shader_parameter("shirt_number", value)
	ink.set_shader_parameter("mirrored", sprite.flip_h)
	ink.set_shader_parameter("front", patch[0] == 1)
	ink.set_shader_parameter("dark_kit", away)
	ink.set_shader_parameter("flyers", patch[3])
	sprite.material = ink
	# Separate contact shadow under the current pose, outside the colour pass.
	var next_contacts: Array = patch[5] if patch.size() > 5 else []
	if contacts != next_contacts:
		contacts = next_contacts
		queue_redraw()
	if not contacts.is_empty():
		position = sprite.offset
		scale = Vector2.ONE
		if last_flip:
			position.x += sprite.texture.get_width()
			scale.x = -1.0
		visible = true
		return
	var bounds: Array = patch[4]
	var middle := float(bounds[0] + bounds[2]) * 2.5
	if last_flip:
		middle = sprite.texture.get_width() - middle
	position = sprite.offset + Vector2(middle + 3.0, float(bounds[3])*5.0 - 4.0)
	scale = Vector2(clampf(float(bounds[2]-bounds[0])*2.2, 26.0, 53.0), 9.0)
	visible = true

func _draw() -> void:
	if not contacts.is_empty():
		for mark in contacts:
			draw_set_transform(Vector2(mark[0], mark[1]), 0, Vector2(mark[2], 8))
			for j in 8:
				draw_circle(Vector2.ZERO, 1.18 - j*0.12, Color(0.06, 0.17, 0.32, 0.021), true, -1.0, false)
		return
	for i in range(12):
		draw_circle(Vector2.ZERO, 1.15 - i*0.075, Color(0.06, 0.17, 0.32, 0.018), true, -1.0, false)
