shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

// Colossal 120m x 140m Mega-VAB Epoxy-Sealed Concrete Hangar Deck Shader.
// True-metric 5m concrete slabs, Crawler-Transporter lane borders, triple concentric compass rings,
// green cleanroom safety walkways, and crisp SSR-ready specular sheen — zero stretched wallpaper!

uniform float hole_radius = 7.42;
uniform float slab_size_m = 5.0;
uniform vec3 concrete_tint : source_color = vec3(0.46, 0.50, 0.54);
uniform sampler2D detail_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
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

	vec2 uv_fine = v_world.xz * 0.20;
	vec2 uv_macro = v_world.xz * 0.036;

	vec3 det_a = texture(detail_albedo, uv_fine).rgb;
	vec3 det_b = texture(detail_albedo, uv_macro + vec2(0.41, 0.23)).rgb;
	float r_tex = texture(macro_roughness, uv_fine * 0.65).r;
	vec3 col = mix(det_a, det_b, 0.42) * concrete_tint;

	// Crisp poured-concrete expansion joints every 5.0m
	vec2 grid = abs(fract(v_world.xz / slab_size_m - 0.5) - 0.5) * slab_size_m;
	float seam = 1.0 - smoothstep(0.015, 0.055, min(grid.x, grid.y));
	col *= mix(1.0, 0.46, seam);

	// 1. Concentric Rocket Assembly Alignment Rings (R = 11.2m yellow, 17.2m white compass, 26.5m outer caution!)
	float ring_1 = smoothstep(10.85, 10.92, r) * (1.0 - smoothstep(11.38, 11.45, r));
	float ring_2 = smoothstep(17.05, 17.10, r) * (1.0 - smoothstep(17.28, 17.34, r));
	float ring_3 = smoothstep(26.15, 26.22, r) * (1.0 - smoothstep(26.62, 26.70, r));

	// 36 radial 10-degree compass tick marks around R = 17.2m
	float ang = atan(v_world.z, v_world.x);
	float tick_a = abs(fract((ang / 6.2831853) * 36.0 + 0.5) - 0.5);
	float compass_tick = (1.0 - smoothstep(0.04, 0.08, tick_a)) * smoothstep(16.45, 16.50, r) * (1.0 - smoothstep(17.25, 17.30, r));

	// 2. Dual Crawler-Transporter Runway Safety Borders (X = +-11.6m running from pit to Z = -70m blast door!)
	float crawler_mask = step(r, 68.0) * smoothstep(8.2, 8.8, r) * step(v_world.z, 54.0);
	float track_line = (smoothstep(11.55, 11.62, abs(v_world.x)) * (1.0 - smoothstep(11.98, 12.05, abs(v_world.x)))
		+ smoothstep(7.75, 7.82, abs(v_world.x)) * (1.0 - smoothstep(8.08, 8.15, abs(v_world.x)))) * crawler_mask;
	// Subtle dark rubber/crawlerway tread wear between rails (|X| = 8.4..11.2m)
	float tread_wear = smoothstep(8.4, 8.9, abs(v_world.x)) * (1.0 - smoothstep(10.8, 11.3, abs(v_world.x))) * crawler_mask;
	col *= mix(1.0, 0.78, tread_wear * 0.65);

	// 3. Green Aerospace Cleanroom Pedestrian Walkways (X = +-23.2..24.8m & Z = +-30.5..32.0m!)
	float walk_x = smoothstep(23.15, 23.25, abs(v_world.x)) * (1.0 - smoothstep(24.75, 24.85, abs(v_world.x))) * step(abs(v_world.z), 64.0);
	float walk_z = smoothstep(30.45, 30.55, abs(v_world.z)) * (1.0 - smoothstep(31.95, 32.05, abs(v_world.z))) * step(abs(v_world.x), 56.0);
	float walk_edge = (smoothstep(23.02, 23.08, abs(v_world.x)) * (1.0 - smoothstep(23.20, 23.26, abs(v_world.x)))
		+ smoothstep(24.78, 24.84, abs(v_world.x)) * (1.0 - smoothstep(24.96, 25.02, abs(v_world.x)))) * step(abs(v_world.z), 64.0);

	// 4. Cleanroom Alignment Survey Crosses (+) every 5.0m inside central staging deck
	vec2 cell = abs(fract(v_world.xz / slab_size_m + 0.5) - 0.5) * slab_size_m;
	float cross_m = clamp(step(cell.x, 0.028) * step(cell.y, 0.36) + step(cell.y, 0.028) * step(cell.x, 0.36), 0.0, 1.0);
	cross_m *= step(8.6, r) * step(abs(v_world.x), 22.0) * step(abs(v_world.z), 28.0);

	// Blend crisp painted floor markings with realistic concrete grain bleed-through
	float grain = 0.72 + 0.28 * det_a.g;
	vec3 yellow_p = vec3(0.86, 0.60, 0.05) * grain;
	vec3 white_p = vec3(0.76, 0.80, 0.84) * grain;
	vec3 green_p = vec3(0.06, 0.36, 0.22) * grain;

	col = mix(col, green_p, clamp(walk_x + walk_z, 0.0, 1.0) * 0.80);
	col = mix(col, white_p, clamp(ring_2 + compass_tick + walk_edge + cross_m * 0.55, 0.0, 1.0) * 0.72);
	col = mix(col, yellow_p, clamp(ring_1 + ring_3 * 0.75 + track_line * 0.85, 0.0, 1.0) * 0.88);

	// Subtle perimeter wall-junction ambient occlusion darkening near X = +-60m, Z = +-70m
	float wall_ao = smoothstep(60.0, 52.0, abs(v_world.x)) * smoothstep(70.0, 62.0, abs(v_world.z));
	col *= mix(0.55, 1.0, wall_ao);

	// Satin epoxy industrial polish near center bay reflecting rocket & high-bay LEDs!
	float polish = smoothstep(38.0, 10.0, r);
	float rough = clamp(0.42 + (r_tex - 0.5) * 0.24 - polish * 0.12 + seam * 0.34, 0.24, 0.86);

	ALBEDO = col;
	METALLIC = 0.05;
	ROUGHNESS = rough;
	SPECULAR = 0.64;
	NORMAL_MAP = texture(normal_tex, uv_fine).rgb;
	NORMAL_MAP_DEPTH = 0.44;
}
