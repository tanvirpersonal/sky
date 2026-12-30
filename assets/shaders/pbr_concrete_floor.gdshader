shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

// 3. Heavy-Duty Industrial Concrete Shader — Seamless Model-Space Triplanar AI concrete detail, anti-aliased joints & satin wear.
// Mapped in model space so the texture never slides with the floating origin, with tangent-free normals to prevent slab flicker.
uniform vec4 concrete_tint : source_color = vec4(0.84, 0.86, 0.90, 1.0);
uniform float slab_size_m = 4.5;
uniform float base_roughness : hint_range(0.15, 0.95) = 0.48;
uniform sampler2D detail_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D macro_roughness : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;

varying vec3 v_pos;
varying vec3 v_normal;

void vertex() {
	v_pos = VERTEX;
	v_normal = NORMAL;
}

void fragment() {
	// Flat faces map from above; vertical walls and curbs map cleanly from the side without smearing
	vec3 n = normalize(v_normal);
	vec3 axis_u = vec3(1.0, 0.0, 0.0);
	vec3 axis_v = vec3(0.0, 0.0, 1.0);
	if (abs(n.y) < 0.6) {
		axis_u = abs(n.x) > abs(n.z) ? vec3(0.0, 0.0, 1.0) : vec3(1.0, 0.0, 0.0);
		axis_v = vec3(0.0, 1.0, 0.0);
	}
	vec2 uv_p = vec2(dot(v_pos, axis_u), dot(v_pos, axis_v));
	vec2 uv_fine = uv_p * 0.22;
	vec2 uv_macro = uv_p * 0.045;

	vec3 det_a = texture(detail_albedo, uv_fine).rgb;
	vec3 det_b = texture(detail_albedo, uv_macro + vec2(0.37, 0.61)).rgb;
	vec3 col = mix(det_a, det_b, 0.38) * concrete_tint.rgb;

	// Crisp poured-concrete expansion joints with anti-aliased distance fade (zero distant sparkle!)
	vec2 grid = abs(fract(uv_p / slab_size_m - 0.5) - 0.5) * slab_size_m;
	float min_edge = min(grid.x, grid.y);
	float px = max(fwidth(uv_p.x), fwidth(uv_p.y));
	float seam = (1.0 - smoothstep(0.012, 0.045 + px, min_edge)) * clamp(0.06 / max(px, 0.001), 0.0, 1.0);

	// Subtle worn traffic sheen on horizontal decks near bay center (|x| < 5.5m)
	float bay_wear = smoothstep(7.5, 2.0, abs(v_pos.x)) * smoothstep(0.55, 0.85, abs(n.y));
	float r_tex = texture(macro_roughness, uv_fine * 0.7).r;

	col *= mix(1.0, 0.48, seam);
	ALBEDO = col;
	METALLIC = 0.02;
	ROUGHNESS = clamp(base_roughness + (r_tex - 0.5) * 0.26 - bay_wear * 0.10 + seam * 0.32, 0.26, 0.92);
	SPECULAR = 0.46;
	// Tangent-free model-space normal perturbation avoids conflicting slab tangents flickering dark
	vec2 bump = (texture(normal_tex, uv_fine).rg * 2.0 - 1.0) * 0.52;
	vec3 bent = normalize(n + axis_u * bump.x - axis_v * bump.y);
	NORMAL = normalize((VIEW_MATRIX * MODEL_MATRIX * vec4(bent, 0.0)).xyz);
}
