shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, shadows_disabled, fog_disabled;

// Sunlight lying on the floor under a roof window: soft edges, shadows of the frame bars.
uniform vec3 sun_color : source_color = vec3(1.0, 0.9, 0.68);
uniform float strength = 0.32;

void fragment() {
	vec2 edge = smoothstep(vec2(0.0), vec2(0.07), UV) * smoothstep(vec2(0.0), vec2(0.07), 1.0 - UV);
	vec2 pane = abs(fract(UV * vec2(3.0, 4.0)) - 0.5);
	float bar = smoothstep(0.43, 0.49, max(pane.x, pane.y));
	ALBEDO = sun_color;
	ALPHA = edge.x * edge.y * (1.0 - bar * 0.85) * strength;
}
