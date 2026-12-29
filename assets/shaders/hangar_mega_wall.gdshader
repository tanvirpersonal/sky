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
uniform float bay_width_m = 16.0;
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

	// Vertical grime / rain-condensation drip streaks beneath every 12m horizontal wind-girt!
	float girt_phase = fract(y / 12.0);
	float drip = smoothstep(0.75, 1.0, girt_phase) * smoothstep(0.35, 0.78, orm_m.g);

	// True-scale 0.42m corrugated sheet steel cladding with crisp micro-albedo & 3D slope perturbation
	float rib_ang = h_coord * 14.96;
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

	// Horizontal wind-girts every 12m + panel horizontal lap seams every 4m
	float girt_v = abs(fract(y / 12.0) - 0.5) * 12.0;
	float girt = 1.0 - smoothstep(0.24, 0.36, girt_v);
	float seam_v = abs(fract(y / 4.0) - 0.5) * 4.0;
	float h_seam = 1.0 - smoothstep(0.022, 0.052, seam_v);

	// Recessed upper industrial ventilation louvers (Y: 16..52m)
	float tier_y = fract(y / 12.0);
	float louver_y = smoothstep(0.62, 0.65, tier_y) * (1.0 - smoothstep(0.84, 0.87, tier_y)) * step(14.0, y) * step(y, 54.0);
	float louver_x = smoothstep(2.2, 2.5, bay_u) * (1.0 - smoothstep(6.2, 6.5, bay_u));
	float louver_slat = 0.45 + 0.55 * sin(y * 36.0);
	float louver_m = louver_x * louver_y;
	col = mix(col, steel_rib.rgb * (0.42 + 0.36 * louver_slat), louver_m * 0.90);
	rgh = mix(rgh, 0.66, louver_m);

	// Sunlit Frosted-Glass Clerestory Daylight Windows high up on East (+X) Wall (Y: 58..90m)!
	// 100% translucent architectural glass — ZERO exterior terrain leak, authentic warm natural sunlight source!
	float win_glass = 0.0;
	if (is_sun_wall > 0.5) {
		float wx = smoothstep(1.6, 1.9, bay_u) * (1.0 - smoothstep(6.6, 6.9, bay_u));
		float wy = smoothstep(58.0, 58.4, y) * (1.0 - smoothstep(90.0, 90.4, y));
		float win_m = wx * wy * step(abs(h_coord), 56.0);
		float mx = 1.0 - smoothstep(0.07, 0.12, abs(fract(h_coord * 0.42) - 0.5));
		float my = 1.0 - smoothstep(0.06, 0.10, abs(fract(y * 0.24) - 0.5));
		float mull = clamp(mx + my, 0.0, 1.0);
		win_glass = win_m * (1.0 - mull);
		// Warm golden-white sunlit frosted skylight glow (strongest toward upper panes)
		float sun_grad = mix(0.75, 1.25, smoothstep(58.0, 90.0, y));
		vec3 frost = vec3(1.0, 0.90, 0.72) * (0.85 + 0.25 * orm_m.g) * sun_grad;
		col = mix(col, frost, win_glass);
		em += frost * (win_glass * 2.45);
		met = mix(met, 0.10, win_glass);
		rgh = mix(rgh, 0.18, win_glass);
		col = mix(col, steel_rib.rgb * 0.55, win_m * mull);
	}

	// Human-scale poured concrete lower wainscot plinth (Y: 0..2.35m) + weathered 0.58m safety-yellow chevron dado!
	float plinth = 1.0 - smoothstep(2.30, 2.40, y);
	float dado_band = smoothstep(2.36, 2.42, y) * (1.0 - smoothstep(2.94, 3.00, y));
	float chev = step(0.5, fract((h_coord + y * 0.9) * 0.72));
	vec3 hazard_col = mix(vec3(0.045, 0.05, 0.06), safety_yellow.rgb * (0.78 + 0.30 * ao_tex), chev);

	// Subtle painted industrial slate-teal architectural accent bands at Y = 11.4m & 23.4m
	float accent = clamp(
		smoothstep(11.4, 11.48, y) * (1.0 - smoothstep(11.92, 12.0, y)) +
		smoothstep(23.4, 23.48, y) * (1.0 - smoothstep(23.92, 24.0, y)),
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
	float floor_ao = mix(0.54, 1.0, smoothstep(0.0, 3.6, y));
	float ceil_ao = mix(1.0, 0.38, smoothstep(82.0, 116.0, y));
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
