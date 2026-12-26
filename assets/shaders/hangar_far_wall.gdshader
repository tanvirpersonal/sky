shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

// Lightweight 2-Triangle Architectural Backdrop Shader for Distant Mega-VAB Hangar Walls.
// Renders corrugated steel cladding, vertical structural bay pilasters, safety-yellow dado bands,
// horizontal wind girts, and glowing frosted clerestory windows at near-zero GPU cost!
uniform vec4 wall_slate : source_color = vec4(0.18, 0.21, 0.26, 1.0);
uniform vec4 steel_beam : source_color = vec4(0.11, 0.13, 0.16, 1.0);
uniform vec4 safety_yellow : source_color = vec4(0.88, 0.60, 0.06, 1.0);
uniform vec4 window_glow : source_color = vec4(0.68, 0.82, 0.96, 1.0);
uniform float bay_width_m = 9.0;
uniform float is_rear_wall = 0.0; // 1.0 for rear wall with Mission Control Gallery & Freight Door
uniform sampler2D detail_tex : filter_linear_mipmap, repeat_enable;

varying vec3 v_world_pos;
varying vec3 v_world_nrm;

void vertex() {
	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_world_nrm = normalize(MODEL_NORMAL_MATRIX * NORMAL);
}

void fragment() {
	// Horizontal coordinate along wall + vertical height Y
	float h_coord = (abs(v_world_nrm.x) > 0.5) ? v_world_pos.z : v_world_pos.x;
	float y = v_world_pos.y;

	float imp = texture(detail_tex, vec2(h_coord * 0.14, y * 0.14)).r;

	// Fine vertical corrugated steel rib shading
	float rib = 0.92 + 0.08 * sin(h_coord * 14.0);
	vec3 col = wall_slate.rgb * rib * (0.88 + 0.22 * imp);
	float met = 0.52;
	float rgh = clamp(0.54 + (imp - 0.5) * 0.22, 0.28, 0.80);
	vec3 em = vec3(0.0);

	// Vertical structural steel pilasters every bay_width_m
	float bay_u = abs(fract(h_coord / bay_width_m + 0.5) - 0.5) * bay_width_m;
	float pilaster = 1.0 - smoothstep(0.42, 0.52, bay_u);

	// Horizontal wind girts every 7.5m + lower dado concrete/steel base (Y < 2.2m)
	float girt_v = abs(fract(y / 7.5) - 0.5) * 7.5;
	float girt = 1.0 - smoothstep(0.16, 0.24, girt_v);
	float lower_base = 1.0 - smoothstep(2.0, 2.25, y);

	// Safety-yellow industrial dado stripe at Y = 2.25..2.65m
	float yellow_band = smoothstep(2.22, 2.28, y) * (1.0 - smoothstep(2.60, 2.66, y));

	if (is_rear_wall < 0.5) {
		// Side Walls: Tall recessed clerestory daylight windows (Y: 16..42m, centered in each bay)
		float win_x = smoothstep(1.35, 1.50, bay_u) * (1.0 - smoothstep(3.45, 3.60, bay_u));
		float win_y = smoothstep(16.0, 16.3, y) * (1.0 - smoothstep(42.0, 42.3, y));
		float win_mask = win_x * win_y;
		// Mullion grid inside clerestory window
		float mull_x = 1.0 - smoothstep(0.06, 0.11, abs(fract(h_coord * 0.55) - 0.5));
		float mull_y = 1.0 - smoothstep(0.05, 0.09, abs(fract(y * 0.28) - 0.5));
		float mull = clamp(mull_x + mull_y, 0.0, 1.0);
		float glass = win_mask * (1.0 - mull);
		col = mix(col, window_glow.rgb * 0.55, glass);
		em += window_glow.rgb * (glass * 0.72);
		rgh = mix(rgh, 0.14, glass);
		met = mix(met, 0.18, glass);
		// Dark steel mullions
		col = mix(col, steel_beam.rgb, win_mask * mull);
	} else {
		// Rear Wall: Monumental Center Freight Blast Door (|X| < 8m, Y < 13m) + Control Room Gallery (|X| < 14m, Y: 18..23m)
		float door_m = (1.0 - smoothstep(7.8, 8.1, abs(h_coord))) * (1.0 - smoothstep(12.8, 13.1, y));
		float door_seam = 1.0 - smoothstep(0.05, 0.12, abs(h_coord));
		float door_head = (1.0 - smoothstep(8.2, 8.5, abs(h_coord))) * smoothstep(12.8, 13.0, y) * (1.0 - smoothstep(13.6, 13.8, y));
		col = mix(col, steel_beam.rgb * 1.15, door_m);
		col = mix(col, vec3(0.05), door_m * door_seam);
		col = mix(col, safety_yellow.rgb, door_head);

		// Elevated Glass Mission Control Observation Room
		float ctrl_x = 1.0 - smoothstep(13.5, 13.8, abs(h_coord));
		float ctrl_y = smoothstep(18.2, 18.4, y) * (1.0 - smoothstep(22.6, 22.8, y));
		float ctrl_m = ctrl_x * ctrl_y;
		float cmull = 1.0 - smoothstep(0.05, 0.09, abs(fract(h_coord * 0.35) - 0.5));
		float cglass = ctrl_m * (1.0 - cmull);
		col = mix(col, vec3(0.18, 0.32, 0.44), cglass);
		em += vec3(0.32, 0.58, 0.78) * (cglass * 0.85);
		rgh = mix(rgh, 0.12, cglass);
		col = mix(col, steel_beam.rgb, ctrl_m * cmull);
	}

	// Apply pilasters, girts, lower base, and safety yellow stripe
	float struct_m = clamp(pilaster + girt * 0.65 + lower_base * 0.85, 0.0, 1.0);
	col = mix(col, steel_beam.rgb, struct_m);
	met = mix(met, 0.84, pilaster);
	col = mix(col, safety_yellow.rgb, yellow_band * (1.0 - pilaster));
	met = mix(met, 0.10, yellow_band);

	ALBEDO = col;
	METALLIC = met;
	ROUGHNESS = rgh;
	EMISSION = em;
}
