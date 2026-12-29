shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

// Photorealistic 120m x 140m x 116m Aerospace Mega-VAB Architectural Wall Shader.
// - True 1:1 world-meter corrugated steel with analytical 3D rib normal relief + 2K metal weathering
// - Zero fake ambient self-emission: shaded walls fall into genuine deep industrial shadow!
// - High-altitude frosted-glass clerestory daylight windows on East (+X) sunlit wall (100% enclosed indoors!)

uniform vec4 wall_slate : source_color = vec4(0.17, 0.20, 0.24, 1.0);
uniform vec4 steel_rib : source_color = vec4(0.09, 0.11, 0.135, 1.0);
uniform vec4 concrete_dado : source_color = vec4(0.19, 0.21, 0.22, 1.0);
uniform vec4 safety_yellow : source_color = vec4(0.90, 0.60, 0.05, 1.0);
uniform float bay_width_m = 11.0;
uniform float is_sun_wall = 0.0; // 1.0 on East (+X) wall for sunlit frosted clerestory windows!
uniform sampler2D orm_tex : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;

varying vec3 v_world_pos;
varying vec3 v_world_nrm;

void vertex() {
	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_world_nrm = normalize(MODEL_NORMAL_MATRIX * NORMAL);
}

void fragment() {
	float h_coord = (abs(v_world_nrm.x) > 0.5) ? v_world_pos.z : v_world_pos.x;
	float y = v_world_pos.y;

	vec2 uv_fine = vec2(h_coord * 0.22, y * 0.22);
	vec2 uv_macro = vec2(h_coord * 0.035, y * 0.035);
	vec3 orm_f = texture(orm_tex, uv_fine).rgb;
	vec3 orm_m = texture(orm_tex, uv_macro + vec2(0.31, 0.17)).rgb;
	float wear = mix(orm_f.g, orm_m.g, 0.45);
	float ao_tex = mix(orm_f.r, orm_m.r, 0.35);

	// Vertical grime / rain-condensation drip streaks beneath every 4.2m multi-story wind-girt!
	float girt_phase = fract(y / 4.2);
	float drip = smoothstep(0.75, 1.0, girt_phase) * smoothstep(0.35, 0.78, orm_m.g);

	// Fine high-frequency 0.22m corrugated sheet steel cladding (doubles perceived building scale!)
	float rib_ang = h_coord * 28.56;
	float rib_wave = sin(rib_ang);
	float rib_slope = cos(rib_ang);
	vec3 col = wall_slate.rgb * (0.86 + 0.14 * rib_wave) * (0.76 + 0.38 * ao_tex);
	col *= mix(1.0, 0.70, drip * 0.65);
	float met = 0.68;
	float rgh = clamp(0.42 + (wear - 0.5) * 0.30 + drip * 0.18, 0.22, 0.84);
	vec3 em = vec3(0.0);

	// 16m structural steel bay pilasters + secondary 8m vertical mullion stiffeners
	float bay_u = abs(fract(h_coord / bay_width_m + 0.5) - 0.5) * bay_width_m;
	float major_col = 1.0 - smoothstep(0.55, 0.72, bay_u);
	float sub_u = abs(fract(h_coord / (bay_width_m * 0.5) + 0.5) - 0.5) * (bay_width_m * 0.5);
	float minor_col = 1.0 - smoothstep(0.14, 0.22, sub_u);

	// Fine multi-story horizontal wind-girts every 4.2m (17 architectural stories!) + lap seams every 1.4m
	float girt_v = abs(fract(y / 4.2) - 0.5) * 4.2;
	float girt = 1.0 - smoothstep(0.11, 0.18, girt_v);
	float seam_v = abs(fract(y / 1.4) - 0.5) * 1.4;
	float h_seam = 1.0 - smoothstep(0.014, 0.032, seam_v);

	// Recessed upper industrial ventilation louvers (Y: 7..25m)
	float tier_y = fract(y / 4.2);
	float louver_y = smoothstep(0.58, 0.62, tier_y) * (1.0 - smoothstep(0.84, 0.88, tier_y)) * step(6.0, y) * step(y, 26.0);
	float louver_x = smoothstep(1.2, 1.4, bay_u) * (1.0 - smoothstep(4.2, 4.4, bay_u));
	float louver_slat = 0.45 + 0.55 * sin(y * 54.0);
	float louver_m = louver_x * louver_y;
	col = mix(col, steel_rib.rgb * (0.42 + 0.36 * louver_slat), louver_m * 0.90);
	rgh = mix(rgh, 0.66, louver_m);

	// Fine Multi-Pane Sunlit Frosted-Glass Clerestory Daylight Windows high up on East (+X) Wall (Y: 28..58m)!
	float win_glass = 0.0;
	if (is_sun_wall > 0.5) {
		float wx = smoothstep(1.1, 1.3, bay_u) * (1.0 - smoothstep(4.6, 4.8, bay_u));
		float wy = smoothstep(28.0, 28.3, y) * (1.0 - smoothstep(58.0, 58.3, y));
		float win_m = wx * wy * step(abs(h_coord), 36.0);
		float mx = 1.0 - smoothstep(0.05, 0.09, abs(fract(h_coord * 0.95) - 0.5));
		float my = 1.0 - smoothstep(0.05, 0.09, abs(fract(y * 0.55) - 0.5));
		float mull = clamp(mx + my, 0.0, 1.0);
		win_glass = win_m * (1.0 - mull);
		float sun_grad = mix(0.78, 1.25, smoothstep(28.0, 58.0, y));
		vec3 frost = vec3(1.0, 0.90, 0.72) * (0.85 + 0.25 * orm_m.g) * sun_grad;
		col = mix(col, frost, win_glass);
		em += frost * (win_glass * 2.45);
		met = mix(met, 0.10, win_glass);
		rgh = mix(rgh, 0.18, win_glass);
		col = mix(col, steel_rib.rgb * 0.55, win_m * mull);
	}

	// Miniature-human-scale concrete base plinth (Y: 0..0.68m) + crisp 0.22m waist-height yellow/black hazard dado!
	float plinth = 1.0 - smoothstep(0.66, 0.70, y);
	float dado_band = smoothstep(0.68, 0.71, y) * (1.0 - smoothstep(0.90, 0.93, y));
	float chev = step(0.5, fract((h_coord + y * 0.9) * 1.85));
	vec3 hazard_col = mix(vec3(0.045, 0.05, 0.06), safety_yellow.rgb * (0.78 + 0.30 * ao_tex), chev);

	// Fine painted aerospace slate-teal architectural deck bands at Y = 3.8m, 7.6m & 15.2m
	float accent = clamp(
		smoothstep(3.75, 3.79, y) * (1.0 - smoothstep(3.96, 4.00, y)) +
		smoothstep(7.55, 7.59, y) * (1.0 - smoothstep(7.76, 7.80, y)) +
		smoothstep(15.15, 15.19, y) * (1.0 - smoothstep(15.36, 15.40, y)),
		0.0, 1.0
	);
	col = mix(col, vec3(0.14, 0.32, 0.42) * (0.8 + 0.25 * ao_tex), accent * (1.0 - major_col) * 0.70);

	col = mix(col, concrete_dado.rgb * (0.75 + 0.34 * ao_tex), plinth);
	met = mix(met, 0.05, plinth);
	rgh = mix(rgh, 0.82, plinth);

	col = mix(col, hazard_col, dado_band * (1.0 - major_col));
	met = mix(met, 0.10, dado_band * (1.0 - major_col));
	rgh = mix(rgh, 0.46, dado_band * (1.0 - major_col));

	float steel_mask = clamp(major_col + minor_col * 0.65 + girt * 0.85, 0.0, 1.0) * (1.0 - win_glass);
	col = mix(col, steel_rib.rgb * (0.82 + 0.32 * ao_tex), steel_mask);
	col *= mix(1.0, 0.72, h_seam * (1.0 - steel_mask) * (1.0 - win_glass));
	met = mix(met, 0.86, steel_mask);
	rgh = mix(rgh, 0.40, steel_mask);

	// Natural architectural floor & cavernous roof crevice occlusion (ZERO fake bright emission!)
	float floor_ao = mix(0.54, 1.0, smoothstep(0.0, 2.8, y));
	float ceil_ao = mix(1.0, 0.38, smoothstep(52.0, 72.0, y));
	col *= mix(floor_ao * ceil_ao, 1.0, win_glass);

	// Combine 2K metallic normal map with analytical 3D corrugated steel rib normals so sunlight glints across ribs!
	vec3 n_tex = texture(normal_tex, uv_fine).rgb;
	float rib_strength = (1.0 - plinth) * (1.0 - steel_mask) * (1.0 - win_glass) * (1.0 - louver_m);
	n_tex.r = clamp(n_tex.r + rib_slope * 0.24 * rib_strength, 0.0, 1.0);

	ALBEDO = col;
	METALLIC = met;
	ROUGHNESS = rgh;
	SPECULAR = 0.58;
	EMISSION = em;
	AO = clamp(ao_tex * floor_ao, 0.25, 1.0);
	AO_LIGHT_AFFECT = 0.55;
	NORMAL_MAP = n_tex;
	NORMAL_MAP_DEPTH = 0.68;
}
