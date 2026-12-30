shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

// 3. Heavy-Duty Industrial Concrete Floor Shader — Multi-scale AI concrete detail, expansion joints & SSR-ready satin polish.
uniform vec4 concrete_tint : source_color = vec4(0.84, 0.86, 0.90, 1.0);
uniform float slab_size_m = 4.5;
uniform float base_roughness : hint_range(0.15, 0.95) = 0.48;
uniform sampler2D detail_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D macro_roughness : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;

// Everything is mapped in the model's own space. World space would slide across the ground, because the
// floating origin moves the whole launch site through the world as the rocket flies.
varying vec3 v_pos;
varying vec3 v_normal;

void vertex() {
	v_pos = VERTEX;
	v_normal = NORMAL;
}

void fragment() {
	// flat faces are mapped from above, walls and curbs from the side (mapped from above they smear into stripes)
	vec3 n = normalize(v_normal);
	vec3 axis_u = vec3(1.0, 0.0, 0.0);
	vec3 axis_v = vec3(0.0, 0.0, 1.0);
	if (abs(n.y) < 0.6) {
		axis_u = abs(n.x) > abs(n.z) ? vec3(0.0, 0.0, 1.0) : vec3(1.0, 0.0, 0.0);
		axis_v = vec3(0.0, 1.0, 0.0);
	}
	vec2 p = vec2(dot(v_pos, axis_u), dot(v_pos, axis_v));
	vec2 uv_fine = p * 0.22;
	vec2 uv_macro = p * 0.045;

	vec3 det_a = texture(detail_albedo, uv_fine).rgb;
	vec3 det_b = texture(detail_albedo, uv_macro + vec2(0.37, 0.61)).rgb;
	vec3 col = mix(det_a, det_b, 0.38) * concrete_tint.rgb;

	// Crisp poured-concrete expansion joints every `slab_size_m` meters
	vec2 grid = abs(fract(p / slab_size_m - 0.5) - 0.5) * slab_size_m;
	float min_edge = min(grid.x, grid.y);
	// far away a joint is thinner than a pixel: widen it and fade it out instead of letting it sparkle
	float px = max(fwidth(p.x), fwidth(p.y));
	float seam = (1.0 - smoothstep(0.012, 0.045 + px, min_edge)) * clamp(0.06 / max(px, 0.001), 0.0, 1.0);

	// Subtle worn tire/crawlerway traffic sheen near bay center (|x| < 5.5m)
	float bay_wear = smoothstep(7.5, 2.0, abs(v_pos.x));
	float r_tex = texture(macro_roughness, uv_fine * 0.7).r;

	col *= mix(1.0, 0.42, seam);
	ALBEDO = col;
	METALLIC = 0.02;
	ROUGHNESS = clamp(base_roughness + (r_tex - 0.5) * 0.26 - bay_wear * 0.10 + seam * 0.35, 0.24, 0.90);
	SPECULAR = 0.46;
	// the bumps are applied here instead of through NORMAL_MAP: the meshes' own tangents differ between
	// overlapping slabs, which made the two fight as dark flickering patches
	vec2 bump = (texture(normal_tex, uv_fine).rg * 2.0 - 1.0) * 0.52;
	vec3 bent = normalize(n + axis_u * bump.x - axis_v * bump.y);
	NORMAL = normalize((VIEW_MATRIX * MODEL_MATRIX * vec4(bent, 0.0)).xyz);
}
