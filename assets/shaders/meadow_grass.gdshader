shader_type spatial;
// Meadow grass brought over from Color of the Sea: tufts that sway in rolling wind,
// darker at the root and sunlit at the tip, shrinking away with distance so none pop.
render_mode cull_disabled, specular_disabled;

uniform vec3 base_color : source_color = vec3(0.141, 0.333, 0.122);
uniform vec3 tip_color : source_color = vec3(0.49, 0.675, 0.243);
uniform float fade_from = 45.0;
uniform float fade_to = 85.0;

varying float h;
varying float patch;

void vertex() {
	h = 1.0 - UV.y;
	vec3 w = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	VERTEX.y *= 1.0 - smoothstep(fade_from, fade_to, distance(w, CAMERA_POSITION_WORLD));
	// the tuft's own colour carries its place, so the wind does not jump when the world origin moves
	float phase = COLOR.r * 6.283;
	float wind = sin(TIME * 1.85 + phase) + 0.42 * sin(TIME * 3.35 + phase * 2.7);
	VERTEX.xz += vec2(0.13, 0.07) * wind * 1.1 * h * h;
	patch = COLOR.g;
	NORMAL = vec3(0.0, 1.0, 0.0);
}

void fragment() {
	// lit like level ground, from both sides of a blade
	NORMAL = normalize((VIEW_MATRIX * vec4(0.0, 1.0, 0.0, 0.0)).xyz);
	ALBEDO = mix(base_color, tip_color, h) * mix(0.82, 1.14, patch);
	ROUGHNESS = 1.0;
}
