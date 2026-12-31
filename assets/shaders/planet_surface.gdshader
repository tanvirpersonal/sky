shader_type spatial;

uniform float surf_roughness = 0.95;
uniform vec3 planet_center = vec3(0.0);
uniform float planet_radius = 12000.0;
uniform vec3 sun_dir = vec3(0.0, 1.0, 0.0);
uniform float ocean_time = 0.0;
uniform float wave_scale = 1.0;
uniform vec3 ship_planet_pos = vec3(0.0, 12000.0, 0.0);
uniform float ocean_patch_active = 0.0;
uniform float ocean_patch_radius = 420.0;
uniform vec3 sea_deep : source_color = vec3(0.05, 0.19, 0.28);
uniform vec3 sky_zenith : source_color = vec3(0.06, 0.22, 0.56);
uniform vec3 sky_horizon : source_color = vec3(0.56, 0.78, 0.98);
uniform vec3 haze_color : source_color = vec3(0.45, 0.66, 0.92);
uniform float haze_amount = 1.0; // 0 on airless worlds
uniform sampler2D planet_map : source_color, filter_linear_mipmap, repeat_enable, hint_default_black;
uniform sampler2D cloud_picture : source_color, filter_linear_mipmap, repeat_enable, hint_default_black;
uniform bool has_clouds = false;
uniform bool map_has_sea = true; // blue in the picture means water
uniform bool map_grey = false; // an airless grey moon
uniform vec3 sea_key = vec3(-1.0, 0.0, 1.0); // which colour difference means water
uniform float map_colour = 0.0; // above 0: keep the picture's own colours at this brightness
uniform bool has_map = false; // a painted picture of the whole planet, for the distance
uniform sampler2D grass_picture : source_color, filter_linear_mipmap_anisotropic, repeat_enable, hint_default_black;
uniform sampler2D terrain_detail_tex : filter_linear_mipmap_anisotropic, repeat_enable, hint_default_white;

uniform sampler2D ground_picture : source_color, filter_linear_mipmap_anisotropic, repeat_enable, hint_default_black;
uniform sampler2D meadow_picture : source_color, filter_linear_mipmap_anisotropic, repeat_enable, hint_default_black;
uniform bool has_meadow = false; // a photo of grass seen from above, for the grassland layer
uniform bool has_ground = false; // this world's own soil, seen close up

varying vec3 planet_pos;
varying vec3 world_normal;
varying vec3 local_normal;

// turns the painted picture round the launch axis so its icy poles stay side-on to the sun
uniform float pole_turn = 0.0; // the world's angle on its way round the sun
vec3 turned(vec3 d) {
	float c = cos(pole_turn);
	float s = sin(pole_turn);
	return vec3(d.x * c - d.z * s, d.y, d.x * s + d.z * c);
}

void vertex() {
	planet_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz - planet_center;
	// Recess coarse flat PlanetLOD ocean vertices cleanly radially INWARD underneath the high-res 3D Gerstner OceanPatch
	// Note: PlanetLOD vertices are chunk-centered (offset by chunk centre), so radial up MUST come from planet_pos!
	if (ocean_patch_active > 0.5) {
		float v_elev = length(planet_pos) - planet_radius;
		float is_open_sea = (1.0 - smoothstep(0.02, 0.35, v_elev)) * (1.0 - smoothstep(0.15, 0.55, COLOR.a));
		if (is_open_sea > 0.01) {
			float d_patch = length(planet_pos - ship_planet_pos);
			float recess_k = (1.0 - smoothstep(ocean_patch_radius * 0.85, ocean_patch_radius * 1.45, d_patch)) * is_open_sea;
			if (recess_k > 0.001) {
				vec3 up_local = normalize(inverse(mat3(MODEL_MATRIX)) * normalize(planet_pos));
				VERTEX -= up_local * (2.2 * recess_k);
				planet_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz - planet_center;
			}
		}
	}
	// a flattened triangle has no normal, which turns into a glaring white blot: use "up" there
	if (!(dot(NORMAL, NORMAL) > 0.25)) {
		NORMAL = normalize(inverse(mat3(MODEL_MATRIX)) * planet_pos);
	}
	world_normal = (MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz;
	// Planet-local surface normal for stretch-free normal-weighted triplanar mapping
	local_normal = world_normal;
}

float hash(vec3 p) { p = fract(p * 0.3183099 + 0.1); p *= 17.0; return fract(p.x * p.y * p.z * (p.x + p.y + p.z)); }
float noise(vec3 p) {
	vec3 i = floor(p); vec3 f = fract(p); f = f * f * (3.0 - 2.0 * f);
	return mix(mix(mix(hash(i), hash(i + vec3(1,0,0)), f.x), mix(hash(i + vec3(0,1,0)), hash(i + vec3(1,1,0)), f.x), f.y),
			mix(mix(hash(i + vec3(0,0,1)), hash(i + vec3(1,0,1)), f.x), mix(hash(i + vec3(0,1,1)), hash(i + vec3(1,1,1)), f.x), f.y), f.z);
}
// noise centred on 0, gone once a cell is smaller than a few pixels
float detail(vec3 p, float cell, float px) {
	return (noise(p / cell) - 0.5) * (1.0 - smoothstep(cell * 0.2, cell * 0.6, px));
}

// 37-degree rotation breaks up any grid periodicity on secondary triplanar octave
vec2 rot37(vec2 uv) {
	return vec2(uv.x * 0.7986355 - uv.y * 0.6018150, uv.x * 0.6018150 + uv.y * 0.7986355);
}

// Surface-normal weighted triplanar fetch (eliminates vertical cliff stretching)
vec4 triplanar_rgba(sampler2D tex, vec3 p, vec3 w, float inv_scale, bool do_rot) {
	vec3 q = p * inv_scale;
	vec2 uvx = do_rot ? rot37(q.yz) + vec2(0.37, 0.71) : q.yz;
	vec2 uvy = do_rot ? rot37(q.xz) + vec2(0.61, 0.23) : q.xz;
	vec2 uvz = do_rot ? rot37(q.xy) + vec2(0.19, 0.83) : q.xy;
	return texture(tex, uvx) * w.x + texture(tex, uvy) * w.y + texture(tex, uvz) * w.z;
}

vec3 triplanar_rgb(sampler2D tex, vec3 p, vec3 w, float inv_scale, bool do_rot) {
	return triplanar_rgba(tex, p, w, inv_scale, do_rot).rgb;
}

void fragment() {
	vec4 tint = clamp(COLOR, vec4(0.0), vec4(1.0));
	// Distance-stabilized pixel scale: prevents grazing-angle fwidth explosions from shimmering or swapping maps at the horizon
	vec3 to_eye = CAMERA_POSITION_WORLD - (planet_center + planet_pos);
	float dist = length(to_eye);
	vec3 up = normalize(planet_pos);
	vec3 n_surf = normalize(local_normal);
	vec3 v_norm = to_eye / max(dist, 0.001);
	float px_raw = max(length(fwidth(planet_pos)), 0.001);
	float px_iso = max(dist * 0.00155, 0.001);
	float px = min(px_raw, px_iso * 2.4);

	float big = detail(planet_pos, 420.0, px_iso);
	float mid = detail(planet_pos + 31.0, 75.0, px_iso);
	float small = detail(planet_pos, 13.0, px_iso);
	float fine = detail(planet_pos, 2.2, px_iso) + detail(planet_pos, 0.5, px_iso) * 0.7;

	float camera_height = max(length(CAMERA_POSITION_WORLD - planet_center) - planet_radius, 0.0);
	float from_space = smoothstep(1400.0, 6200.0, camera_height);
	float elev = max(length(planet_pos) - planet_radius, 0.0);

	// Smooth sub-pixel organic coastline using continuous elevation + smooth vertex land mask (eliminates sawtooth shoreline!)
	float shore_noise = (big * 0.55 + mid * 0.35 + small * 0.14);
	float elev_land = smoothstep(0.18, 1.35, elev + shore_noise * 1.4);
	float mask_land = smoothstep(0.18, 0.82, tint.a + shore_noise * 0.38 * tint.a * (1.0 - tint.a));
	float land_presence = mix(max(elev_land, mask_land), mask_land, smoothstep(400.0, 2200.0, dist));
	float water = 1.0 - clamp(land_presence, 0.0, 1.0);
	// Inside the solid opaque inner disc of the high-res 92x92 3D Gerstner OceanPatch, skip coarse flat LOD sea pixels!
	if (ocean_patch_active > 0.5 && water > 0.65 && length(planet_pos - ship_planet_pos) < ocean_patch_radius * 0.58) {
		discard;
	}

	// vertex colours are picked by eye (sRGB); the lighting needs them linear or everything washes out
	vec3 base = pow(max(tint.rgb, vec3(0.0)), vec3(1.75)); // edge smoothing can dip below zero

	// True surface slope: 0 = flat horizontal ground, 1 = vertical cliff
	float slope = 1.0 - clamp(dot(n_surf, up), 0.0, 1.0);

	// Biome ground weights interpolated from PlanetLOD UV (grass, dirt) & UV2 (sand, snow)
	float w_grass = clamp(UV.x, 0.0, 1.0);
	float w_dirt  = clamp(UV.y, 0.0, 1.0);
	float w_sand  = clamp(UV2.x, 0.0, 1.0);
	float w_snow  = clamp(UV2.y, 0.0, 1.0);
	float w_rock  = clamp(1.0 - (w_grass + w_dirt + w_sand + w_snow), 0.0, 1.0);

	// Slope-driven geological stratification:
	// 1. Moderate slopes expose a natural dirt/scree collar under grass
	float scree_collar = smoothstep(0.06, 0.19, slope + small * 0.08) * w_grass * 0.65;
	w_grass -= scree_collar;
	w_dirt += scree_collar;

	// 2. Steep slopes strip away grass, dirt, and sand to expose cliff rock; snow clings slightly steeper
	float cliff_soft = smoothstep(0.11, 0.29, slope + (small * 0.10 + mid * 0.06));
	float cliff_snow = smoothstep(0.24, 0.46, slope + small * 0.10);
	float lost_grass = w_grass * cliff_soft;
	float lost_dirt  = w_dirt  * cliff_soft;
	float lost_sand  = w_sand  * cliff_soft;
	float lost_snow  = w_snow  * cliff_snow;
	w_grass -= lost_grass;
	w_dirt  -= lost_dirt;
	w_sand  -= lost_sand;
	w_snow  -= lost_snow;
	w_rock  += lost_grass + lost_dirt + lost_sand + lost_snow;

	// Normalize 5-layer weights cleanly
	float w_sum = max(w_grass + w_dirt + w_sand + w_snow + w_rock, 0.0001);
	w_grass /= w_sum; w_dirt /= w_sum; w_sand /= w_sum; w_snow /= w_sum; w_rock /= w_sum;

	// Surface-normal triplanar blend weights (stretch-free on steep cliffs & mountains!)
	vec3 tri_w = abs(n_surf);
	tri_w = pow(max(tri_w, vec3(0.0001)), vec3(5.0));
	tri_w /= (tri_w.x + tri_w.y + tri_w.z);

	// Anti-tiling multi-scale triplanar detail (active inside 3.5 km; zero cost in orbit/20 km!)
	float tri_active = (1.0 - smoothstep(1400.0, 3600.0, dist)) * (1.0 - water);
	vec4 det = vec4(0.5);
	float micro_bump_h = 0.5;
	float mat_rough = 0.90;
	float mat_spec = 0.08;

	vec3 land = base * (1.0 + big * 0.36 + mid * 0.22 + small * 0.24 + fine * 0.35);

	if (tri_active > 0.005) {
		// Subtle organic UV warp breaks straight repeating seams at every scale
		vec3 warp_p = planet_pos + vec3(big * 4.5 + mid * 1.8, mid * 2.2 - big * 3.1, big * 3.4 - mid * 1.5);
		// Smoothly transition from close (6.5m + 28m rotated) to mid-altitude (28m + 121m rotated)
		// Shared 28m rotated octave fetched once -> only 6 texture fetches at near/far distances!
		float mid_blend = smoothstep(75.0, 420.0, dist);
		vec4 det_mid_oct = triplanar_rgba(terrain_detail_tex, warp_p, tri_w, 1.0 / 28.0, true);
		vec4 det_near = det_mid_oct;
		if (mid_blend < 0.99) {
			vec4 det_fine_oct = triplanar_rgba(terrain_detail_tex, warp_p, tri_w, 1.0 / 6.5, false);
			det_near = mix(det_fine_oct, det_mid_oct, 0.44);
		}
		vec4 det_far = det_mid_oct;
		if (mid_blend > 0.01) {
			vec4 det_broad_oct = triplanar_rgba(terrain_detail_tex, warp_p, tri_w, 1.0 / 121.0, false);
			det_far = mix(det_mid_oct, det_broad_oct, 0.48);
		}
		det = mix(det_near, det_far, mid_blend);

		// Height-sharpened organic blending between layers so transitions feel rocky/earthy, not airbrushed
		float hg = w_grass > 0.001 ? (w_grass + (det.r - 0.5) * 0.26 * w_grass) : 0.0;
		float hd = w_dirt  > 0.001 ? (w_dirt  + (det.g - 0.5) * 0.28 * w_dirt)  : 0.0;
		float hr = w_rock  > 0.001 ? (w_rock  + (det.b - 0.5) * 0.34 * w_rock)  : 0.0;
		float hs = w_sand  > 0.001 ? (w_sand  + (det.a - 0.5) * 0.24 * w_sand)  : 0.0;
		float hw = w_snow  > 0.001 ? (w_snow  + (det.a - 0.5) * 0.22 * w_snow)  : 0.0;
		float hsum = max(hg + hd + hr + hs + hw, 0.0001);
		w_grass = hg / hsum; w_dirt = hd / hsum; w_rock = hr / hsum; w_sand = hs / hsum; w_snow = hw / hsum;

		// 1. GRASS LAYER: rich velvety non-tiling turf (blends seamlessly under 3D PlanetGrass)
		float grass_var = 0.86 + det.r * 0.28 + (big * 0.26 + mid * 0.16);
		vec3 col_grass = base * grass_var;
		float turf_near = (1.0 - smoothstep(85.0, 290.0, dist)) * step(0.01, w_grass);
		if (turf_near > 0.005) {
			vec3 turf_a = triplanar_rgb(grass_picture, warp_p, tri_w, 1.0 / 16.5, false);
			vec3 turf_b = triplanar_rgb(grass_picture, warp_p, tri_w, 1.0 / 43.0, true);
			vec3 turf_mean = max(textureLod(grass_picture, vec2(0.5), 10.0).rgb, vec3(0.02));
			// Preserve biome leaf hue (works for Terra green AND alien violet/gold/crimson flora!)
			vec3 turf_detail = clamp((turf_a * 0.55 + turf_b * 0.45) / turf_mean, vec3(0.65), vec3(1.45));
			vec3 turf_tinted = base * mix(vec3(1.0), turf_detail, 0.44) * (0.90 + det.r * 0.20 + big * 0.22 + mid * 0.14);
			col_grass = mix(col_grass, turf_tinted, turf_near * 0.82);
		}
		float dry_patch = smoothstep(0.04, 0.38, mid * 0.55 + big * 0.72 + (det.g - 0.5) * 0.42);
		col_grass = mix(col_grass, col_grass * vec3(1.24, 1.08, 0.80), dry_patch * 0.34);

		// 2. DIRT / SOIL LAYER: earthy pebble loam (or cool grey lunar regolith when map_grey is true)
		vec3 dirt_ref = map_grey ? (base * 0.96) : mix(vec3(0.16, 0.115, 0.075), base * vec3(0.84, 0.74, 0.62), 0.58);
		vec3 col_dirt = dirt_ref * (0.76 + det.g * 0.48 + mid * 0.22 + small * 0.16);

		// 3. ROCK LAYER: stratified cliff ledges + fractured crevices (tinted by planet geology)
		float strata_wave = sin(elev * 0.38 + big * 7.5 + det.b * 2.0) * 0.5 + 0.5;
		float strata_fine = sin(elev * 1.45 + mid * 5.0) * 0.5 + 0.5;
		float strata = mix(0.80, 1.18, strata_wave * 0.65 + strata_fine * 0.35);
		float crevice = smoothstep(0.18, 0.62, det.b);
		vec3 rock_base = map_grey ? (base * 0.84) : mix(vec3(0.16, 0.155, 0.15), base * vec3(0.68, 0.64, 0.60), 0.44);
		vec3 col_rock = rock_base * strata * mix(0.62, 1.22, crevice) * (1.0 + small * 0.16);

		// 4. SAND LAYER: wind-rippled coastal beaches & desert dunes (or lunar crater dust when map_grey)
		vec3 sand_ref = map_grey ? (base * 1.04) : mix(vec3(0.46, 0.37, 0.21), base * vec3(1.06, 1.00, 0.88), 0.62);
		vec3 col_sand = sand_ref * (0.85 + det.a * 0.30 + big * 0.18 + mid * 0.14);

		// 5. SNOW / ICE LAYER: crisp alpine snowfields & glacial frost with cool shadow pockets
		vec3 snow_shadow = vec3(0.62, 0.72, 0.85);
		vec3 snow_bright = vec3(0.93, 0.96, 0.99);
		vec3 col_snow = mix(snow_shadow, snow_bright, clamp(0.54 + (det.a - 0.5) * 0.38 + big * 0.14, 0.0, 1.0));

		if (has_meadow && w_grass > 0.001 && dist < 700.0) {
			vec3 turf_a = triplanar_rgb(meadow_picture, warp_p, tri_w, 1.0 / 5.0, false);
			vec3 turf_b = triplanar_rgb(meadow_picture, warp_p, tri_w, 1.0 / 29.0, true);
			vec3 turf_mean = max(textureLod(meadow_picture, vec2(0.5), 10.0).rgb, vec3(0.01));
			vec3 turf = turf_a * mix(vec3(1.0), turf_b / turf_mean, 0.6) * (1.0 + big * 0.3 + mid * 0.2);
			// each world keeps its own grass colour; the photo gives it the detail
			turf *= mix(vec3(1.0), clamp(col_grass / turf_mean, vec3(0.5), vec3(2.0)), 0.45);
			col_grass = mix(col_grass, turf, 1.0 - smoothstep(150.0, 700.0, dist));
		}

		vec3 layered = col_grass * w_grass + col_dirt * w_dirt + col_rock * w_rock + col_sand * w_sand + col_snow * w_snow;

		// Preserve custom world ground pictures (Nehal / Laiba) with true anti-tiling normal triplanar
		if (has_ground) {
			float close_g = 1.0 - smoothstep(120.0, 620.0, dist);
			if (close_g > 0.005) {
				vec3 soil_a = triplanar_rgb(ground_picture, warp_p, tri_w, 1.0 / 6.0, false);
				vec3 soil_b = triplanar_rgb(ground_picture, warp_p, tri_w, 1.0 / 31.0, true);
				vec3 gmean = max(textureLod(ground_picture, vec2(0.5), 10.0).rgb, vec3(0.01));
				vec3 custom_soil = soil_a * mix(vec3(1.0), soil_b / gmean, 0.55) * (1.0 + big * 0.32 + mid * 0.22);
				layered = mix(layered, custom_soil, close_g * 0.82);
			}
		}

		land = mix(land, layered, tri_active);

		// Per-layer PBR roughness, specular & smooth geological normal perturbation strength
		mat_rough = mix(0.90, w_grass * 0.89 + w_dirt * 0.93 + w_rock * 0.84 + w_sand * 0.78 + w_snow * 0.56, tri_active);
		mat_spec  = mix(0.08, w_grass * 0.06 + w_dirt * 0.04 + w_rock * 0.15 + w_sand * 0.16 + w_snow * 0.34, tri_active);
		// Only rocky cliffs, soil & dunes receive subtle relief bump; grass & snow stay velvety smooth!
		micro_bump_h = w_rock * ((det.b - 0.5) * 0.95 + (strata_wave - 0.5) * 0.65)
			+ w_dirt * (det.g - 0.5) * 0.42
			+ w_sand * (det.a - 0.5) * 0.28;
	}

	// Realistic animated planet-wide ocean shading (matches OceanPhysics + local 3D ocean_water.gdshader seamlessly!)
	vec3 sea = base * (1.0 + big * 0.35 + mid * 0.2);
	float ocean_near = (1.0 - smoothstep(280.0, 3400.0, dist)) * (1.0 - from_space) * water;
	vec3 sea_wave_n = up;
	float sea_foam = 0.0;
	float sea_glint_close = 0.0;
	vec3 sea_fresnel_em = vec3(0.0);
	if (water > 0.01 && from_space < 0.99) {
		vec3 sea_p = up * planet_radius;
		float a0 = 0.56 * wave_scale;
		float a1 = 0.30 * wave_scale;
		float a2 = 0.13 * wave_scale;
		vec3 k0 = vec3( 0.145,  0.042,  0.072);
		vec3 k1 = vec3(-0.115,  0.068,  0.245);
		vec3 k2 = vec3( 0.380, -0.175, -0.330);
		float ph0 = dot(sea_p, k0) - 1.18 * ocean_time;
		float ph1 = dot(sea_p, k1) - 1.64 * ocean_time;
		float ph2 = dot(sea_p, k2) - 2.42 * ocean_time;
		vec3 gh = k0 * (a0 * cos(ph0)) + k1 * (a1 * cos(ph1)) + k2 * (a2 * cos(ph2)) * ocean_near;
		vec3 gt = gh - up * dot(gh, up);
		float wave_amp_vis = mix(0.28, 1.0, ocean_near) * (1.0 - from_space) * smoothstep(0.03, 0.25, max(dot(v_norm, up), 0.0));
		sea_wave_n = normalize(up - gt * wave_amp_vis);

		// Physically-calibrated dark linear ocean ALBEDO (no blown-out white diffuse glare!)
		float shore_zone = clamp(1.0 - smoothstep(0.02, 0.65, water), 0.0, 1.0);
		vec3 deep_sea = base * vec3(0.22, 0.34, 0.48);
		vec3 shallow_sea = mix(base * vec3(0.45, 0.68, 0.72), vec3(0.025, 0.18, 0.22), 0.50);
		sea = mix(deep_sea, shallow_sea, shore_zone * 0.72 + clamp(big + 0.3, 0.0, 0.4) * 0.30);
		sea = mix(sea, mix(sea_deep, shallow_sea, shore_zone * 0.72), ocean_near);

		float ndv_s = clamp(dot(sea_wave_n, v_norm), 0.0, 1.0);
		float fresnel_s = 0.02 + 0.98 * pow(1.0 - ndv_s, 4.4);
		vec3 r_dir = reflect(-v_norm, sea_wave_n);
		float day_s = smoothstep(-0.15, 0.30, dot(up, normalize(sun_dir)));
		vec3 sky_z_s = pow(max(sky_zenith, vec3(0.001)), vec3(2.2));
		vec3 sky_h_s = pow(max(sky_horizon, vec3(0.001)), vec3(2.2));
		vec3 sky_r = mix(sky_h_s, sky_z_s, pow(clamp(dot(r_dir, up), 0.0, 1.0), 0.58)) * mix(0.08, 0.52, day_s);
		sea_fresnel_em = sky_r * fresnel_s * (1.0 - from_space) * water;
		sea_fresnel_em += sea_deep * 0.5 * day_s * ocean_near * water;

		// Animated wave whitecaps + shoreline surf foam lapping onto beaches!
		float wcap = clamp((max(sin(ph0), 0.0) * 0.56 + max(sin(ph1), 0.0) * 0.30 - 0.46) * 2.4, 0.0, 1.0) * ocean_near;
		float surf_f = smoothstep(0.18, 0.75, shore_zone) * (0.55 + 0.45 * sin(elev * 14.0 - ocean_time * 2.6 + small * 4.0)) * ocean_near;
		float f_grain = smoothstep(0.38, 0.74, noise(sea_p * 0.55 + vec3(ocean_time * 0.25, 0.0, -ocean_time * 0.2)));
		sea_foam = clamp(max(wcap * f_grain * 0.52, surf_f * (0.45 + 0.55 * f_grain)), 0.0, 0.85);
		sea = mix(sea, vec3(0.58, 0.66, 0.72), sea_foam);
		sea_fresnel_em *= (1.0 - sea_foam * 0.82);

		// Crisp close/mid-altitude sunlight sparkle glints across ocean swells
		vec3 h_close = normalize(v_norm + normalize(sun_dir));
		float ndh_c = max(dot(sea_wave_n, h_close), 0.0);
		sea_glint_close = (pow(ndh_c, 220.0) * 1.8 + pow(ndh_c, 36.0) * 0.22) * (1.0 - from_space) * day_s * (1.0 - sea_foam * 0.7);
	}
	ALBEDO = mix(land, sea, water);
	if (has_map) {
		// KSP MaterialFadeAltitudeDouble-style transition: driven by camera altitude & isotropic distance,
		// NOT anisotropic fwidth(planet_pos) which caused jarring horizon bands & shimmering at 1-3 km!
		// Luna's terrain matches its picture (LunaRelief), so it blends smoothly closer by distance.
		float far_off = map_grey
			? smoothstep(650.0, 3200.0, dist)
			: smoothstep(4200.0, 11500.0, camera_height);
		if (far_off > 0.0) {
			vec3 d = normalize(planet_pos);
			vec3 m = turned(d);
			vec2 at = vec2(atan(m.x, m.y) / 6.2831853 + 0.5, 0.5 - asin(clamp(m.z, -1.0, 1.0)) / 3.1415927);
			// Isotropic mip selection avoids seam lines where equirectangular atan wraps AND grazing shimmer
			float texel = 6.2831853 * planet_radius / float(textureSize(planet_map, 0).x);
			float map_lod = max(log2(px_iso / texel), 0.0) + 0.35;
			vec3 painted = textureLod(planet_map, at, map_lod).rgb;
			// deep, rich orbital colour fidelity matching KSP2 (Ref Images 1 & 2)
			vec3 muted = mix(vec3(dot(painted, vec3(0.21, 0.72, 0.07))), painted, 0.88) * vec3(0.64, 0.69, 0.78);
			muted *= 1.0 - 0.24 * smoothstep(0.02, 0.2, painted.g - painted.r) * smoothstep(0.0, 0.08, painted.b - painted.r); // richer deep ocean blues
			// directional relief from finite differences along sun direction & perpendicular tangent
			vec3 s0 = normalize(sun_dir);
			vec3 along_s = normalize(s0 - d * dot(s0, d) + vec3(1e-5));
			vec3 perp_s = normalize(cross(d, along_s));
			float eps_tap = map_grey ? 0.0028 : 0.0040;
			vec3 n2 = turned(normalize(d + along_s * eps_tap));
			vec3 n3 = turned(normalize(d - along_s * eps_tap));
			vec2 at2 = vec2(atan(n2.x, n2.y) / 6.2831853 + 0.5, 0.5 - asin(clamp(n2.z, -1.0, 1.0)) / 3.1415927);
			vec2 at3 = vec2(atan(n3.x, n3.y) / 6.2831853 + 0.5, 0.5 - asin(clamp(n3.z, -1.0, 1.0)) / 3.1415927);
			float tap_lod = max(log2(px_iso / texel), 0.0);
			float rise = dot(textureLod(planet_map, at2, tap_lod).rgb - textureLod(planet_map, at3, tap_lod).rgb, vec3(0.33));
			float is_sea_mask = map_has_sea ? smoothstep(0.0, 0.06, dot(painted, sea_key)) : 0.0;
			muted *= clamp(1.0 - rise * (map_grey ? 4.4 : 2.8) * (1.0 - is_sea_mask), 0.48, 1.52);
			if (!map_has_sea && !map_grey) {
				muted = painted * 0.80; // a dry world keeps its own warm colour
			}
			if (map_colour > 0.0) {
				muted = painted * map_colour; // an alien world keeps its own colours
			}
			if (map_grey) {
				// airless cratered moon (Ref Image 3): crisp sunlit regolith + sculptural crater relief + dark night side
				vec3 n4 = turned(normalize(d + perp_s * eps_tap));
				vec2 at4 = vec2(atan(n4.x, n4.y) / 6.2831853 + 0.5, 0.5 - asin(clamp(n4.z, -1.0, 1.0)) / 3.1415927);
				float side_rise = dot(textureLod(planet_map, at4, tap_lod).rgb - painted, vec3(0.33));
				float crater_bump = clamp(1.0 - rise * 3.0 + side_rise * 0.9, 0.42, 1.62);
				float micro_grain = 1.0 + (mid * 0.35 + small * 0.45 + fine * 0.55);
				float grey = dot(painted, vec3(0.24, 0.68, 0.08)) * 0.96 * crater_bump * micro_grain;
				float moon_lit = mix(0.025, 1.0, smoothstep(-0.04, 0.28, dot(up, s0)));
				muted = vec3(grey) * vec3(1.0, 0.99, 0.97) * moon_lit;
			}
			ALBEDO = mix(ALBEDO, muted, far_off);
			float cloud_shade = 0.0;
			if (has_clouds) {
				// crisp soft shadows under the clouds, shifted away from the sun
				vec3 s = normalize(sun_dir);
				vec3 c = turned(normalize(d + (s - d * dot(s, d)) * 0.045));
				vec2 cat = vec2(atan(c.x, c.y) / 6.2831853 + 0.5, 0.5 - asin(clamp(c.z, -1.0, 1.0)) / 3.1415927);
				vec3 cloudy = textureLod(cloud_picture, cat, 1.0).rgb;
				vec3 clear = textureLod(planet_map, cat, 1.0).rgb;
				cloud_shade = clamp((min(cloudy.r, min(cloudy.g, cloudy.b)) - min(clear.r, min(clear.g, clear.b))) * 1.6, 0.0, 1.0) * smoothstep(0.14, 0.36, min(cloudy.r, min(cloudy.g, cloudy.b))); // not from shores
				ALBEDO *= 1.0 - cloud_shade * 0.58 * far_off;
			}
			if (map_has_sea) water = mix(water, smoothstep(0.0, 0.06, dot(painted, sea_key)) * (1.0 - smoothstep(0.3, 0.6, painted.r)), far_off);
		}
	}
	// Crisp reflective ocean roughness + smooth space transition (zero distant shimmer!)
	float view_up = clamp(dot(v_norm, up), 0.0, 1.0);
	float water_grazing = 1.0 - smoothstep(0.05, 0.34, view_up);
	float ocean_rough = mix(mix(0.09, 0.26, water_grazing), 0.62, from_space);
	ocean_rough = mix(ocean_rough, 0.68, sea_foam);
	ROUGHNESS = mix(mat_rough, ocean_rough, water);
	SPECULAR = mix(mat_spec * (1.0 - from_space), mix(0.75 * (1.0 - sea_foam * 0.7), 0.14, from_space), water);
	RADIANCE = vec4(0.0, 0.0, 0.0, 1.0 - water * (1.0 - from_space) * 0.85);

	// Smooth analytic relief perturbation (no 2x2 dFdx pixel-quad speckle at grazing angles!)
	float relief_fade = (1.0 - smoothstep(140.0, 1200.0, dist)) * (1.0 - water) * smoothstep(0.10, 0.35, abs(dot(v_norm, n_surf)));
	if (relief_fade > 0.005 && abs(micro_bump_h) > 0.001) {
		vec3 relief_dir = normalize(vec3(small, micro_bump_h, mid) + vec3(0.0001));
		vec3 relief_v = (VIEW_MATRIX * vec4(relief_dir, 0.0)).xyz;
		NORMAL = normalize(NORMAL + relief_v * (0.24 * relief_fade * clamp(abs(micro_bump_h) * 1.6, 0.0, 1.0)));
	}

	// Ocean uses animated 3D Gerstner swell normals (eliminates flat shore-slope mirror artifacts!)
	NORMAL = normalize(mix(NORMAL, (VIEW_MATRIX * vec4(sea_wave_n, 0.0)).xyz, water));
	float ripple = (1.0 - smoothstep(90.0, 950.0, dist)) * smoothstep(0.06, 0.34, view_up) * water * (1.0 - from_space);
	if (ripple > 0.005) {
		vec3 wave = vec3(noise(planet_pos / 5.5 + ocean_time * 0.42), noise(planet_pos / 5.5 + 19.0 - ocean_time * 0.35),
				noise(planet_pos / 5.5 + 47.0 + ocean_time * 0.38)) - 0.5;
		NORMAL = normalize(NORMAL + (VIEW_MATRIX * vec4(wave, 0.0)).xyz * (0.18 * ripple));
	}

	// Smooth aerial-perspective haze: blends distant mountains & ocean seamlessly into the sky horizon
	float steep = max(abs(dot(v_norm, up)), 0.10);
	float low_path = min(dist, 1200.0 / steep);
	float thin = mix(1.0, 0.72, smoothstep(1000.0, 8000.0, camera_height));
	float haze = (1.0 - exp(-low_path * thin / 16000.0)) * haze_amount;
	// Soft horizon atmospheric scattering right at the planet rim (removes jagged terrain edge against sky)
	float low_horizon = pow(1.0 - view_up, 3.5) * smoothstep(900.0, 4500.0, dist) * (1.0 - from_space) * haze_amount * 0.52;
	haze = clamp(max(haze, low_horizon), 0.0, 0.92);
	float day = smoothstep(-0.15, 0.3, dot(up, normalize(sun_dir)));
	// seen from space the night is truly black, and the ground washes into pale blue at the edge
	vec3 s_norm = normalize(sun_dir);
	float night = mix(1.0, smoothstep(-0.06, 0.36, dot(up, s_norm)), from_space * haze_amount);
	float grazing = pow(1.0 - view_up, 2.4) * from_space * haze_amount;
	haze = mix(haze, 0.86, grazing);
	ALBEDO *= (1.0 - haze) * night;
	SPECULAR *= (1.0 - haze) * night;

	// Analytical smooth orbital ocean solar glint (zero triangle seams — Ref Image 2!)
	vec3 h_vec = normalize(v_norm + s_norm);
	float ndh = max(dot(up, h_vec), 0.0);
	float glint_core = pow(ndh, 64.0) * 0.95;
	float glint_broad = pow(ndh, 10.0) * 0.24;
	float ocean_glint = (glint_core + glint_broad) * water * from_space * day * smoothstep(-0.02, 0.25, dot(up, s_norm));

	// Subtle warm amber night-side city lights on Terra lowlands
	vec3 city_lights = vec3(0.0);
	if (has_clouds && map_has_sea) {
		float night_mask = smoothstep(0.06, -0.22, dot(up, s_norm)) * (1.0 - water) * from_space;
		if (night_mask > 0.01) {
			float cluster = smoothstep(0.62, 0.84, noise(planet_pos / 900.0 + 7.0));
			float dots = smoothstep(0.60, 0.90, noise(planet_pos / 110.0 + 23.0));
			city_lights = vec3(1.0, 0.72, 0.32) * (cluster * dots * night_mask * 0.52);
		}
	}

	EMISSION = mix(haze_color, vec3(0.54, 0.78, 1.0), grazing) * haze * day * 0.62
		+ sea_fresnel_em * (1.0 - haze)
		+ vec3(1.0, 0.95, 0.86) * (ocean_glint + sea_glint_close * water) * (1.0 - grazing * 0.45) * (1.0 - haze)
		+ city_lights;
	// along very thin slivers every blended value can come out broken (not a number), and the
	// glow then blows that into a glaring white blot: give such pixels plain safe values
	// with a low sun the open sky still lights the fields, so grassland does not turn black at sunset
	float sun_h = dot(up, s_norm);
	float low_sun = smoothstep(-0.05, 0.12, sun_h) * (1.0 - smoothstep(0.2, 0.6, sun_h));
	float green = smoothstep(0.0, 0.03, ALBEDO.g - max(ALBEDO.r, ALBEDO.b));
	EMISSION += ALBEDO * 0.55 * low_sun * green * (1.0 - water) * (1.0 - from_space);
	if (any(isnan(COLOR)) || any(isnan(ALBEDO)) || any(isnan(NORMAL))) {
		ALBEDO = vec3(0.02, 0.06, 0.14);
		EMISSION = vec3(0.0);
		NORMAL = vec3(0.0, 0.0, 1.0);
		ROUGHNESS = 1.0;
		SPECULAR = 0.0;
		RADIANCE = vec4(0.0, 0.0, 0.0, 1.0);
	}
}
