shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

// 3. Heavy-Duty Industrial Concrete Shader — Seamless Triplanar AI concrete detail, expansion/formwork joints & satin floor wear.
// Horizontal floors use exact world XZ projection; vertical walls use XY/ZY formwork projection with ZERO stretching!
uniform vec4 concrete_tint : source_color = vec4(0.84, 0.86, 0.90, 1.0);
uniform float slab_size_m = 4.5;
uniform float base_roughness : hint_range(0.15, 0.95) = 0.48;
uniform sampler2D detail_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D macro_roughness : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;

varying vec3 v_world_pos;
varying vec3 v_world_nrm;

void vertex() {
	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_world_nrm = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

void fragment() {
	vec3 w = pow(abs(v_world_nrm), vec3(4.0));
	w /= max(w.x + w.y + w.z, 1e-4);

	// Select primary triplanar UV (keeps horizontal slabs sharp & gives vertical walls clean poured-concrete texture!)
	vec2 uv_p;
	if (w.y >= w.x && w.y >= w.z) {
		uv_p = v_world_pos.xz;
	} else if (w.z >= w.x) {
		uv_p = v_world_pos.xy;
	} else {
		uv_p = v_world_pos.zy;
	}

	vec2 uv_fine = uv_p * 0.22;
	vec2 uv_macro = uv_p * 0.045;

	vec3 det_a = texture(detail_albedo, uv_fine).rgb;
	vec3 det_b = texture(detail_albedo, uv_macro + vec2(0.37, 0.61)).rgb;
	vec3 col = mix(det_a, det_b, 0.38) * concrete_tint.rgb;

	// Crisp poured-concrete expansion joints on floors / architectural formwork panel joints on vertical walls
	vec2 grid = abs(fract(uv_p / slab_size_m - 0.5) - 0.5) * slab_size_m;
	float min_edge = min(grid.x, grid.y);
	float seam = 1.0 - smoothstep(0.012, 0.045, min_edge);

	// Subtle worn traffic sheen on horizontal decks near bay center (|x| < 5.5m)
	float bay_wear = smoothstep(7.5, 2.0, abs(v_world_pos.x)) * w.y;
	float r_tex = texture(macro_roughness, uv_fine * 0.7).r;

	col *= mix(1.0, 0.48, seam);
	ALBEDO = col;
	METALLIC = 0.02;
	ROUGHNESS = clamp(base_roughness + (r_tex - 0.5) * 0.26 - bay_wear * 0.10 + seam * 0.32, 0.26, 0.92);
	SPECULAR = 0.46;
	NORMAL_MAP = texture(normal_tex, uv_fine).rgb;
	NORMAL_MAP_DEPTH = 0.54;
}
