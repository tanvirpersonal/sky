shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

// Photorealistic 120m x 140m Aerospace Mega-VAB Weathered Epoxy Concrete Deck Shader.
// Multi-scale AI concrete + scorched aerospace grime/oil breakup, worn industrial epoxy safety markings,
// crisp 5m poured expansion joints, and realistic specular gloss contrast in sunlight vs deep shadow!

uniform float hole_radius = 5.44;
uniform float slab_size_m = 4.0;
uniform vec3 concrete_tint : source_color = vec3(0.56, 0.59, 0.62);
uniform sampler2D detail_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D scorch_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D macro_roughness : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;

varying vec3 v_world;

void vertex() {
	v_world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	float r = length(v_world.xz);
	if (r < hole_radius) {
		discard;
	}

	vec2 uv_fine = v_world.xz * 0.22;
	vec2 uv_mid  = v_world.xz * 0.062 + vec2(0.37, 0.19);
	vec2 uv_mac  = v_world.xz * 0.018 + vec2(0.71, 0.53);

	vec3 det_a = texture(detail_albedo, uv_fine).rgb;
	vec3 det_b = texture(detail_albedo, uv_mid).rgb;
	vec3 scr_a = texture(scorch_albedo, uv_fine * 0.55).rgb;
	float r_fine = texture(macro_roughness, uv_fine * 0.75).r;
	float r_mac  = texture(macro_roughness, uv_mac).r;

	// Natural multi-scale concrete aggregate + subtle dark scorched grime near rocket blast pad & high-traffic lanes!
	vec3 base_c = mix(det_a, det_b, 0.36);
	float pad_scorch = smoothstep(13.5, 5.6, r) * 0.48 + smoothstep(0.58, 0.84, r_mac) * 0.30;
	vec3 col = mix(base_c, scr_a * 0.88, clamp(pad_scorch, 0.0, 0.65)) * concrete_tint;

	// Per-slab subtle concrete pour tone variation (each 5m poured slab differs slightly in real hangars!)
	vec2 slab_id = floor(v_world.xz / slab_size_m);
	float slab_var = fract(sin(dot(slab_id, vec2(127.1, 311.7))) * 43758.5453);
	col *= mix(0.90, 1.08, slab_var);

	// Crisp poured-concrete expansion joints every 5.0m with subtle chamfer darkening
	vec2 grid = abs(fract(v_world.xz / slab_size_m - 0.5) - 0.5) * slab_size_m;
	float min_g = min(grid.x, grid.y);
	float seam = 1.0 - smoothstep(0.014, 0.052, min_g);
	col *= mix(1.0, 0.36, seam);

	// 1. Concentric Rocket Assembly Alignment Rings (R = 7.3m yellow, 11.4m white compass, 17.5m outer caution!)
	float ring_1 = smoothstep(7.05, 7.12, r) * (1.0 - smoothstep(7.48, 7.55, r));
	float ring_2 = smoothstep(11.25, 11.30, r) * (1.0 - smoothstep(11.48, 11.54, r));
	float ring_3 = smoothstep(17.25, 17.32, r) * (1.0 - smoothstep(17.65, 17.72, r));

	float ang = atan(v_world.z, v_world.x);
	float tick_a = abs(fract((ang / 6.2831853) * 36.0 + 0.5) - 0.5);
	float compass_tick = (1.0 - smoothstep(0.04, 0.08, tick_a)) * smoothstep(10.72, 10.78, r) * (1.0 - smoothstep(11.42, 11.48, r));

	// 2. Dual Crawler-Transporter Runway Safety Borders (X = +-5.25m & +-7.65m running cleanly to front blast door!)
	float crawler_mask = step(r, 43.0) * smoothstep(5.6, 6.2, r) * step(v_world.z, 36.0);
	float track_line = (smoothstep(7.58, 7.64, abs(v_world.x)) * (1.0 - smoothstep(7.92, 7.98, abs(v_world.x)))
		+ smoothstep(5.12, 5.18, abs(v_world.x)) * (1.0 - smoothstep(5.38, 5.44, abs(v_world.x)))) * crawler_mask;
	float tread_wear = smoothstep(5.5, 6.0, abs(v_world.x)) * (1.0 - smoothstep(7.1, 7.5, abs(v_world.x))) * crawler_mask;
	col *= mix(1.0, 0.72, tread_wear * (0.55 + 0.35 * r_fine));

	// 3. Green Aerospace Cleanroom Pedestrian Walkways (X = +-15.0..16.2m & Z = +-19.5..20.7m!)
	float walk_x = smoothstep(14.95, 15.05, abs(v_world.x)) * (1.0 - smoothstep(16.15, 16.25, abs(v_world.x))) * step(abs(v_world.z), 40.0);
	float walk_z = smoothstep(19.45, 19.55, abs(v_world.z)) * (1.0 - smoothstep(20.65, 20.75, abs(v_world.z))) * step(abs(v_world.x), 36.0);
	float walk_edge = (smoothstep(14.84, 14.90, abs(v_world.x)) * (1.0 - smoothstep(15.00, 15.06, abs(v_world.x)))
		+ smoothstep(16.18, 16.24, abs(v_world.x)) * (1.0 - smoothstep(16.34, 16.40, abs(v_world.x)))) * step(abs(v_world.z), 40.0);

	// 4. Cleanroom Alignment Survey Crosses (+) every 4.0m inside central staging deck
	vec2 cell = abs(fract(v_world.xz / slab_size_m + 0.5) - 0.5) * slab_size_m;
	float cross_m = clamp(step(cell.x, 0.024) * step(cell.y, 0.30) + step(cell.y, 0.024) * step(cell.x, 0.30), 0.0, 1.0);
	cross_m *= step(6.0, r) * step(abs(v_world.x), 14.5) * step(abs(v_world.z), 18.5);

	// Realistic paint wear & tire scuffing so floor stripes look painted onto concrete, not floating digital lines!
	float paint_wear = smoothstep(0.18, 0.52, det_a.g * 0.7 + r_fine * 0.45) * (1.0 - seam * 0.85);
	float grain = 0.68 + 0.32 * det_a.g;
	vec3 yellow_p = vec3(0.88, 0.58, 0.04) * grain;
	vec3 white_p  = vec3(0.78, 0.82, 0.85) * grain;
	vec3 green_p  = vec3(0.05, 0.34, 0.20) * grain;

	float painted_mask = 0.0;
	float wm = clamp(walk_x + walk_z, 0.0, 1.0) * 0.82 * paint_wear;
	col = mix(col, green_p, wm);
	painted_mask = max(painted_mask, wm);

	float whm = clamp(ring_2 + compass_tick + walk_edge + cross_m * 0.55, 0.0, 1.0) * 0.76 * paint_wear;
	col = mix(col, white_p, whm);
	painted_mask = max(painted_mask, whm);

	float ym = clamp(ring_1 + ring_3 * 0.78 + track_line * 0.88, 0.0, 1.0) * 0.90 * paint_wear;
	col = mix(col, yellow_p, ym);
	painted_mask = max(painted_mask, ym);

	// Deep natural perimeter wall-junction ambient occlusion darkening in unlit corners (X: +-39m, Z: +-44m)!
	float wall_ao = smoothstep(39.0, 31.0, abs(v_world.x)) * smoothstep(44.0, 36.0, abs(v_world.z));
	col *= mix(0.42, 1.0, wall_ao);

	// Rich specular roughness breakup: glossy epoxy-sealed concrete patches & paint lines catch sunlit reflections!
	float polish_patch = smoothstep(0.32, 0.72, r_mac) * 0.16;
	float center_polish = smoothstep(28.0, 7.0, r) * 0.10;
	float rough = clamp(0.46 + (r_fine - 0.5) * 0.34 - polish_patch - center_polish - painted_mask * 0.14 + seam * 0.38, 0.18, 0.88);

	ALBEDO = col;
	METALLIC = 0.04;
	ROUGHNESS = rough;
	SPECULAR = 0.68;
	AO = mix(0.55, 1.0, wall_ao) * (1.0 - seam * 0.55);
	AO_LIGHT_AFFECT = 0.65;
	NORMAL_MAP = texture(normal_tex, uv_fine).rgb;
	NORMAL_MAP_DEPTH = 0.68;
}
