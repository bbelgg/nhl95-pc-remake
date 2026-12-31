shader_type canvas_item;
render_mode unshaded;

// Text keeps its anchor, including when a loose puck crosses the name.
uniform vec2 viewport;
uniform vec2 puck;
uniform vec2 shadow;
uniform float camera_scale = 1.0;

void fragment() {
	vec2 at = SCREEN_UV * viewport;
	float p = length((at - puck) / (camera_scale * vec2(3.65, 3.2)));
	float s = length((at - shadow) / (camera_scale * vec2(4.0, 2.0)));
	COLOR.a *= smoothstep(0.95, 1.2, min(p, s));
}
