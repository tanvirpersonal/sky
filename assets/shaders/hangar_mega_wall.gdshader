shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

// Colossal 120m x 140m x 116m Sealed Indoor Mega-VAB Architectural Perimeter Wall Shader.
// True 1:1 world-meter scale (human-height 0.58m yellow hazard dado, 16m structural bays,
// 0.42m deep corrugated steel panels, 12m wind-girts & acoustic louvers) — 2 triangles per wall!

uniform vec4 wall_slate : source_color = vec4(0.14, 0.18, 0.22, 1.0);
uniform vec4 steel_rib : source_color = vec4(0.085, 0.105, 0.13, 1.0);
uniform vec4 concrete_dado : source_color = vec4(0.16, 0.18, 0.20, 1.0);
uniform vec4 safety_yellow : source_color = vec4(0.88, 0.60, 0.05, 1.0);
uniform float bay_width_m = 16.0;
uniform sampler2D imperfection_tex : filter_linear_mipmap_anisotropic, repeat_enable;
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

	vec2 uv_fine = vec2(h_coord * 0.18, y * 0.18);
	vec2 uv_macro = vec2(h_coord * 0.032, y * 0.032);
	float imp = mix(texture(imperfection_tex, uv_fine).r, texture(imperfection_tex, uv_macro).r, 0.45);

	// True-scale vertical corrugated steel cladding (0.42m rib period)
	float rib_wave = sin(h_coord * 14.96);
	float rib_shade = 0.88 + 0.12 * rib_wave;
	vec3 col = wall_slate.rgb * rib_shade * (0.84 + 0.28 * imp);
	float met = 0.62;
	float rgh = clamp(0.46 + (imp - 0.5) * 0.26, 0.24, 0.78);
	vec3 em = vec3(0.0);

	// 16m structural steel bay pilasters + secondary 8m vertical mullion stiffeners
	float bay_u = abs(fract(h_coord / bay_width_m + 0.5) - 0.5) * bay_width_m;
	float major_col = 1.0 - smoothstep(0.55, 0.72, bay_u);
	float sub_u = abs(fract(h_coord / (bay_width_m * 0.5) + 0.5) - 0.5) * (bay_width_m * 0.5);
	float minor_col = 1.0 - smoothstep(0.14, 0.22, sub_u);

	// Horizontal structural wind-girts every 12m + panel horizontal lap seams every 4m
	float girt_v = abs(fract(y / 12.0) - 0.5) * 12.0;
	float girt = 1.0 - smoothstep(0.24, 0.36, girt_v);
	float seam_v = abs(fract(y / 4.0) - 0.5) * 4.0;
	float h_seam = 1.0 - smoothstep(0.025, 0.055, seam_v);

	// Recessed upper acoustic ventilation louver banks between columns (Y: 16..88m, repeated per 12m tier)
	float tier_y = fract(y / 12.0);
	float louver_y = smoothstep(0.62, 0.65, tier_y) * (1.0 - smoothstep(0.84, 0.87, tier_y)) * step(14.0, y) * step(y, 88.0);
	float louver_x = smoothstep(2.2, 2.5, bay_u) * (1.0 - smoothstep(6.2, 6.5, bay_u));
	float louver_slat = 0.5 + 0.5 * sin(y * 36.0);
	float louver_m = louver_x * louver_y;
	col = mix(col, steel_rib.rgb * (0.48 + 0.34 * louver_slat), louver_m * 0.88);
	rgh = mix(rgh, 0.62, louver_m);

	// Human-scale reinforced concrete lower plinth (Y: 0..2.35m) + crisp 0.58m diagonal yellow/black hazard dado!
	float plinth = 1.0 - smoothstep(2.30, 2.40, y);
	float dado_band = smoothstep(2.36, 2.42, y) * (1.0 - smoothstep(2.94, 3.00, y));
	float chev = step(0.5, fract((h_coord + y * 0.9) * 0.72));
	vec3 hazard_col = mix(vec3(0.05, 0.06, 0.07), safety_yellow.rgb * (0.86 + 0.22 * imp), chev);

	// Upper bay painted cleanroom stripe at Y = 11.4..12.0m & Y = 23.4..24.0m (subtle aerospace teal-cyan accent!)
	float accent_1 = smoothstep(11.4, 11.48, y) * (1.0 - smoothstep(11.92, 12.0, y));
	float accent_2 = smoothstep(23.4, 23.48, y) * (1.0 - smoothstep(23.92, 24.0, y));
	col = mix(col, vec3(0.14, 0.34, 0.44), clamp(accent_1 + accent_2, 0.0, 1.0) * (1.0 - major_col) * 0.75);

	// Apply plinth, hazard dado, and steel structural framing
	col = mix(col, concrete_dado.rgb * (0.85 + 0.24 * imp), plinth);
	met = mix(met, 0.08, plinth);
	rgh = mix(rgh, 0.78, plinth);

	col = mix(col, hazard_col, dado_band * (1.0 - major_col));
	met = mix(met, 0.14, dado_band * (1.0 - major_col));
	rgh = mix(rgh, 0.42, dado_band * (1.0 - major_col));

	float steel_mask = clamp(major_col + minor_col * 0.65 + girt * 0.85, 0.0, 1.0);
	col = mix(col, steel_rib.rgb * (0.9 + 0.2 * imp), steel_mask);
	col *= mix(1.0, 0.76, h_seam * (1.0 - steel_mask));
	met = mix(met, 0.84, steel_mask);
	rgh = mix(rgh, 0.42, steel_mask);

	// Monumental vertical height ambient occlusion (darker near floor junction & deep cavernous ceiling 92..116m!)
	float floor_ao = mix(0.66, 1.0, smoothstep(0.0, 3.2, y));
	float ceil_ao = mix(1.0, 0.42, smoothstep(82.0, 116.0, y));
	col *= floor_ao * ceil_ao;

	// Subtle indirect teal-steel indoor readability lift so far walls never crush to pure black
	em += col * vec3(0.16, 0.22, 0.26);

	ALBEDO = col;
	METALLIC = met;
	ROUGHNESS = rgh;
	SPECULAR = 0.56;
	EMISSION = em;
	NORMAL_MAP = texture(normal_tex, uv_fine).rgb;
	NORMAL_MAP_DEPTH = 0.42;
}
