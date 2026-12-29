shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, shadows_disabled, fog_disabled;

// Warm natural golden sunlight pool landing on hangar concrete through high clerestory window mullions.
uniform vec3 sun_color : source_color = vec3(1.0, 0.87, 0.64);
uniform float strength : hint_range(0.0, 1.0) = 0.26;

void fragment() {
	vec2 edge = smoothstep(vec2(0.0), vec2(0.22), UV) * smoothstep(vec2(0.0), vec2(0.22), 1.0 - UV);
	vec2 pane = abs(fract(UV * vec2(4.0, 3.0)) - 0.5);
	float bar = smoothstep(0.41, 0.48, max(pane.x, pane.y));
	float radial = 1.0 - smoothstep(0.24, 0.62, length(UV - 0.5));
	ALBEDO = sun_color;
	ALPHA = edge.x * edge.y * radial * (1.0 - bar * 0.72) * strength;
}
