shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

// Bold 45-degree Weathered Diagonal Yellow/Black Industrial Hazard Chevron Shader
// Symmetrical inward-pointing chevrons (/// left bay, \\\ right bay) painted over poured concrete.
uniform vec4 yellow_paint : source_color = vec4(0.92, 0.62, 0.04, 1.0);
uniform vec4 charcoal_paint : source_color = vec4(0.055, 0.060, 0.068, 1.0);
uniform float stripe_freq = 1.85; // ~5-6 bold chunky diagonal stripes across each pedestal bay
uniform sampler2D concrete_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D wear_orm : filter_linear_mipmap_anisotropic, repeat_enable;

varying vec3 v_local_pos;
varying vec3 v_world_pos;

void vertex() {
	v_local_pos = VERTEX;
	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	// Symmetrical 45-degree diagonal chevrons: /// on left (x < 0), \\\ on right (x >= 0)
	float diag = (abs(v_local_pos.x) + v_local_pos.y) * stripe_freq;
	float f = fract(diag);
	// Crisp industrial stencil border with subtle anti-aliased edge
	float yellow_mask = smoothstep(0.015, 0.045, f) * (1.0 - smoothstep(0.495, 0.525, f));

	// Sample real 2K weathering & concrete formwork micro-relief
	vec2 wuv = vec2(v_local_pos.x * 0.45, v_local_pos.y * 0.45);
	vec3 orm = texture(wear_orm, wuv * 1.4).rgb;
	vec3 nrm = texture(concrete_normal, wuv * 1.1).rgb;

	// Subtle exhaust soot darkening toward base (y < 0.7m) and top concrete overhang shadow (y > 2.45m)
	float grime_bot = smoothstep(0.0, 0.85, v_local_pos.y);
	float grime_top = 1.0 - smoothstep(2.35, 3.05, v_local_pos.y) * 0.32;
	float wear_chip = smoothstep(0.66, 0.88, orm.g);

	vec3 y_col = mix(yellow_paint.rgb, vec3(0.48, 0.44, 0.38), wear_chip * 0.28);
	vec3 b_col = mix(charcoal_paint.rgb, vec3(0.16, 0.16, 0.17), wear_chip * 0.22);
	vec3 col = mix(b_col, y_col, yellow_mask);

	// Modulate with concrete grain & vertical weathering streaks
	col *= (0.76 + 0.24 * grime_bot) * grime_top * (0.88 + 0.18 * orm.r);

	ALBEDO = col;
	METALLIC = 0.04;
	ROUGHNESS = clamp(mix(0.76, 0.56, yellow_mask) + (orm.g - 0.5) * 0.22, 0.38, 0.92);
	SPECULAR = 0.42;
	NORMAL_MAP = nrm;
	NORMAL_MAP_DEPTH = 0.62;
}
