shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, shadows_disabled;

// Soft dark patch under the rocket; stands in for real shadows on lighter presets.
uniform float strength = 0.62;

void fragment() {
	float d = length(UV - vec2(0.5)) * 2.0;
	ALBEDO = vec3(0.0);
	ALPHA = (1.0 - smoothstep(0.15, 1.0, d)) * strength;
}
