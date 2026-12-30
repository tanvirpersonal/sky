shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

// True 3x Saturn-V Megascale Aerospace VAB Weathered Epoxy Concrete Deck Shader (48m x 54m bay).
// 0.80m poured concrete slabs (1:5.15 human scale -> 4.1m real concrete pours!) so rockets span multiple slabs,
// tight R=2.45m pedestal cutout (zero z-fighting), worn epoxy safety markings & sunlit specular breakup.

uniform float hole_radius = 2.45;
uniform float slab_size_m = 0.80;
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

	vec2 uv_fine = v_world.xz * 0.82;
	vec2 uv_mid  = v_world.xz * 0.22 + vec2(0.37, 0.19);
	vec2 uv_mac  = v_world.xz * 0.055 + vec2(0.71, 0.53);

	vec3 det_a = texture(detail_albedo, uv_fine).rgb;
	vec3 det_b = texture(detail_albedo, uv_mid).rgb;
	vec3 scr_a = texture(scorch_albedo, uv_fine * 0.55).rgb;
	float r_fine = texture(macro_roughness, uv_fine * 0.75).r;
	float r_mac  = texture(macro_roughness, uv_mac).r;

	// Natural multi-scale concrete aggregate + subtle dark scorched grime near rocket blast pad & high-traffic lanes
	vec3 base_c = mix(det_a, det_b, 0.36);
	float pad_scorch = smoothstep(5.8, 2.55, r) * 0.48 + smoothstep(0.58, 0.84, r_mac) * 0.30;
	vec3 col = mix(base_c, scr_a * 0.88, clamp(pad_scorch, 0.0, 0.65)) * concrete_tint;

	// Per-slab subtle concrete pour tone variation (0.80m slabs -> true 4.1m real industrial pours!)
	vec2 slab_id = floor(v_world.xz / slab_size_m);
	float slab_var = fract(sin(dot(slab_id, vec2(127.1, 311.7))) * 43758.5453);
	col *= mix(0.90, 1.08, slab_var);

	// Crisp poured-concrete expansion joints every 0.80m with subtle chamfer darkening
	vec2 grid = abs(fract(v_world.xz / slab_size_m - 0.5) - 0.5) * slab_size_m;
	float min_g = min(grid.x, grid.y);
	float seam = 1.0 - smoothstep(0.008, 0.026, min_g);
	col *= mix(1.0, 0.38, seam);

	// 1. Tight Concentric Saturn-V Assembly Alignment Rings (R = 3.25m yellow, 5.10m white 72-tick compass, 8.20m outer!)
	float ring_1 = smoothstep(3.18, 3.20, r) * (1.0 - smoothstep(3.32, 3.34, r));
	float ring_2 = smoothstep(5.05, 5.07, r) * (1.0 - smoothstep(5.14, 5.16, r));
	float ring_3 = smoothstep(8.12, 8.15, r) * (1.0 - smoothstep(8.28, 8.31, r));

	float ang = atan(v_world.z, v_world.x);
	float tick_a = abs(fract((ang / 6.2831853) * 72.0 + 0.5) - 0.5);
	float compass_tick = (1.0 - smoothstep(0.04, 0.08, tick_a)) * smoothstep(4.80, 4.83, r) * (1.0 - smoothstep(5.10, 5.13, r));

	// 2. Tight Dual Crawler-Transporter Runway Safety Borders (X = +-2.42m & +-3.48m hugging X = +-2.95m rails!)
	float crawler_mask = step(r, 26.2) * smoothstep(2.60, 2.85, r) * step(v_world.z, 22.5);
	float track_line = (smoothstep(3.43, 3.45, abs(v_world.x)) * (1.0 - smoothstep(3.55, 3.57, abs(v_world.x)))
		+ smoothstep(2.36, 2.38, abs(v_world.x)) * (1.0 - smoothstep(2.47, 2.49, abs(v_world.x)))) * crawler_mask;
	float tread_wear = smoothstep(2.55, 2.70, abs(v_world.x)) * (1.0 - smoothstep(3.20, 3.35, abs(v_world.x))) * crawler_mask;
	col *= mix(1.0, 0.72, tread_wear * (0.55 + 0.35 * r_fine));

	// 3. Crisp 1:5.15 Human-Scale Green Cleanroom Pedestrian Walkways (0.36m wide at X = +-6.4m & Z = +-7.8m!)
	float walk_x = smoothstep(6.22, 6.25, abs(v_world.x)) * (1.0 - smoothstep(6.58, 6.61, abs(v_world.x))) * step(abs(v_world.z), 25.0);
	float walk_z = smoothstep(7.62, 7.65, abs(v_world.z)) * (1.0 - smoothstep(7.98, 8.01, abs(v_world.z))) * step(abs(v_world.x), 22.0);
	float walk_edge = (smoothstep(6.17, 6.19, abs(v_world.x)) * (1.0 - smoothstep(6.23, 6.25, abs(v_world.x)))
		+ smoothstep(6.59, 6.61, abs(v_world.x)) * (1.0 - smoothstep(6.65, 6.67, abs(v_world.x)))) * step(abs(v_world.z), 25.0);

	// 4. Fine Cleanroom Alignment Survey Crosses (+) every 0.80m inside central assembly deck
	vec2 cell = abs(fract(v_world.xz / slab_size_m + 0.5) - 0.5) * slab_size_m;
	float cross_m = clamp(step(cell.x, 0.008) * step(cell.y, 0.08) + step(cell.y, 0.008) * step(cell.x, 0.08), 0.0, 1.0);
	cross_m *= step(2.70, r) * step(abs(v_world.x), 6.0) * step(abs(v_world.z), 7.4);

	// Realistic paint wear & tire scuffing so floor stripes look painted onto concrete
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

	// Deep natural perimeter wall-junction ambient occlusion darkening in unlit corners (X: +-24m, Z: +-27m)
	float wall_ao = smoothstep(24.0, 18.5, abs(v_world.x)) * smoothstep(27.0, 21.5, abs(v_world.z));
	col *= mix(0.42, 1.0, wall_ao);

	// Rich specular roughness breakup: glossy epoxy-sealed concrete patches & paint lines catch sunlit reflections
	float polish_patch = smoothstep(0.32, 0.72, r_mac) * 0.16;
	float center_polish = smoothstep(16.0, 4.0, r) * 0.10;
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
