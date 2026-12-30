shader_type sky;

uniform vec3 planet_up = vec3(0.0, 1.0, 0.0);
uniform vec3 sun_dir = vec3(-0.83, 0.095, -0.55);
uniform vec3 sky_zenith : source_color = vec3(0.020, 0.085, 0.28);
uniform vec3 sky_horizon : source_color = vec3(0.84, 0.46, 0.22);
uniform float atmo_blend = 1.0;    // 1.0 = sea level atmosphere, 0.0 = deep space
uniform float cloud_cover = 0.65;  // >0 on atmospheric cloud worlds like Terra
uniform float sunset_glow = 1.0;   // 1.0 = rich coastal golden-hour sunset, 0.0 = crisp midday, 0.2 = twilight dusk
uniform float sky_brightness = 1.0; // scales overall sky luminance (e.g. 0.24 for twilight night launch)
// painted panorama of the star sky; no mipmaps, so there is no seam where the picture wraps
uniform sampler2D space_map : source_color, filter_linear, repeat_enable;
uniform bool has_space_map = false;
uniform float space_dim = 1.0; // below 1.0 on the map, so orbit lines stay readable
// each star system sees the galaxy from its own angle (set when arriving through a wormhole)
uniform mat3 space_turn = mat3(1.0);
uniform vec3 space_tint : source_color = vec3(1.0);

float hash31(vec3 p) {
	p = fract(p * vec3(443.8975, 397.2973, 491.1871));
	p += dot(p, p.yxz + 19.19);
	return fract((p.x + p.y) * p.z);
}

float hash21(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

float noise2(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(
		mix(hash21(i), hash21(i + vec2(1.0, 0.0)), f.x),
		mix(hash21(i + vec2(0.0, 1.0)), hash21(i + vec2(1.0, 1.0)), f.x),
		f.y
	);
}

float cloud_fbm(vec2 p) {
	float s = 0.0;
	float a = 0.52;
	mat2 rot = mat2(vec2(0.80, -0.60), vec2(0.60, 0.80));
	for (int i = 0; i < 4; i++) {
		s += noise2(p) * a;
		p = rot * p * 2.07 + vec2(3.1, 1.7);
		a *= 0.50;
	}
	return s;
}

// One layer of stars on the faces of a cube. They are drawn straight to the screen,
// never from a picture, so every one stays a sharp point at any resolution.
vec3 stars(vec3 dir, float cells, float chance, float power, float px, float size, float crowd) {
	vec3 a = abs(dir);
	float face;
	vec2 uv;
	float major;
	if (a.x >= a.y && a.x >= a.z) { face = dir.x > 0.0 ? 0.0 : 1.0; uv = dir.yz / a.x; major = a.x; }
	else if (a.y >= a.z) { face = dir.y > 0.0 ? 2.0 : 3.0; uv = dir.xz / a.y; major = a.y; }
	else { face = dir.z > 0.0 ? 4.0 : 5.0; uv = dir.xy / a.z; major = a.z; }
	vec2 g = uv * cells;
	vec2 cell = floor(g);
	vec3 key = vec3(cell, face * 17.0 + cells);
	float r = hash31(key);
	if (r > chance * crowd) {
		return vec3(0.0);
	}
	vec2 at = 0.15 + 0.7 * vec2(hash31(key + 3.1), hash31(key + 7.7));
	float d = length(g - cell - at) / cells * major * major / px;
	float mag = pow(hash31(key + 11.3), power);
	float radius = size * (0.45 + 0.75 * mag);
	float core = 1.0 - smoothstep(radius - 0.6, radius + 0.6, d);
	float warm = hash31(key + 19.9);
	vec3 tint = warm < 0.5 ? mix(vec3(0.68, 0.78, 1.0), vec3(1.0), warm * 2.0) : mix(vec3(1.0), vec3(1.0, 0.78, 0.55), warm * 2.0 - 1.0);
	float halo = exp(-d * d / (radius * radius * 6.0)) * 0.14 * step(1.5, size) * mag;
	return tint * (core * (0.025 + mag) + halo);
}

void sky() {
	vec3 dir = normalize(EYEDIR);
	vec3 sdir_sky = space_turn * dir;
	vec3 up = normalize(planet_up);
	vec3 sdir = normalize(sun_dir);
	float px = max(length(fwidth(dir)) * 0.7, 0.0002);

	vec3 space_col = vec3(0.0);
	float galaxy = 0.0;
	bool starry = false;
	if (has_space_map) {
		vec2 at = vec2(atan(sdir_sky.x, -sdir_sky.z) / TAU + 0.5, acos(clamp(sdir_sky.y, -1.0, 1.0)) / PI);
		ivec2 size = textureSize(space_map, 0);
		starry = size.x > 6000;
		vec2 spread = vec2(px / TAU, px / PI) * 0.3;
		space_col = (texture(space_map, at + spread).rgb + texture(space_map, at - spread).rgb
				+ texture(space_map, at + vec2(spread.x, -spread.y)).rgb + texture(space_map, at + vec2(-spread.x, spread.y)).rgb) * 0.25;
		space_col *= space_tint;
		galaxy = dot(space_col, vec3(0.33));
	}
	float crowd = 1.0 + galaxy * 7.0;
	vec3 points = vec3(0.0);
	if (!starry) {
		points = stars(sdir_sky, 230.0, 0.035, 3.0, px, 0.62, crowd) * 0.45
				+ stars(sdir_sky, 95.0, 0.060, 4.0, px, 0.85, crowd) * 0.80;
	}
	points += stars(sdir_sky, 34.0, 0.055, 3.0, px, 1.20, 1.0) * 1.35
			+ stars(sdir_sky, 9.0, 0.10, 2.2, px, 1.30, 1.0) * 1.9;
	space_col *= 0.38;
	space_col += points;

	// Dynamic Coastal Golden-Hour / Crisp Morning / Deep Twilight Atmospheric Scattering!
	float elev = dot(dir, up);
	float sun_elev = dot(up, sdir);
	float horizon_t = clamp(1.0 - max(elev, 0.0), 0.0, 1.0);
	float day_lit = smoothstep(-0.18, 0.08, sun_elev);
	float golden = clamp(sunset_glow, 0.0, 1.0);
	float sun_dot = max(dot(dir, sdir), 0.0);
	float sun_az_dot = max(dot(normalize(dir - up * elev + vec3(1e-4)), normalize(sdir - up * sun_elev + vec3(1e-4))), 0.0);

	// Upper 70% stays rich deep royal-cobalt blue! Warm amber-orange band hugs the sun-side horizon tightly!
	vec3 cool_hor = mix(sky_horizon, vec3(0.14, 0.28, 0.56), golden * 0.85);
	vec3 warm_hor = mix(sky_horizon, vec3(0.96, 0.48, 0.18), golden * 0.82);
	vec3 eff_horizon = mix(cool_hor, warm_hor, pow(sun_az_dot, 2.2));
	// Tight exponent (3.8) prevents pale horizon wash from bleaching the deep cobalt upper sky
	vec3 day_sky = mix(sky_zenith, eff_horizon, pow(horizon_t, 3.8));

	// Controlled warm sunset aureole right around the sun azimuth & horizon (never blows out whole sky!)
	float low_band = pow(horizon_t, 4.8);
	day_sky += vec3(0.95, 0.44, 0.14) * low_band * pow(sun_az_dot, 4.0) * golden * 0.58 * day_lit;
	day_sky += vec3(1.00, 0.58, 0.22) * pow(sun_dot, 18.0) * golden * 0.42 * day_lit;

	// Dramatic Volumetric-Style Sunlit Cumulus Clouds (golden-orange sunlit rims + cool indigo bellies!)
	float eff_atmo = clamp(atmo_blend, 0.0, 1.0);
	if (eff_atmo > 0.06 && cloud_cover > 0.05 && elev > 0.005) {
		vec3 ref_a = abs(up.x) < 0.85 ? vec3(1.0, 0.0, 0.0) : vec3(0.0, 0.0, 1.0);
		vec3 east = normalize(cross(ref_a, up));
		vec3 north = normalize(cross(up, east));
		// Curved cloud-dome projection gives realistic puffy horizon cumulus banks + airy upper clouds
		float dome_d = 1.0 / (elev + 0.125);
		vec2 cuv = vec2(dot(dir, east), dot(dir, north)) * dome_d * 0.72 + vec2(TIME * 0.0022, -TIME * 0.0012);

		float n_macro = cloud_fbm(cuv * 0.58 + vec2(2.7, -3.4));
		float n_puff = cloud_fbm(cuv * 1.48 + vec2(n_macro * 0.65));
		// Fuller cumulus bank along low-mid horizon (elev 0.03..0.28), sparser wispy clouds overhead
		float band_bias = mix(0.18, -0.08, smoothstep(0.03, 0.36, elev));
		float raw_c = n_macro * 0.55 + n_puff * 0.45 + band_bias;
		float dens = smoothstep(0.49, 0.74, raw_c) * smoothstep(0.005, 0.065, elev) * (1.0 - smoothstep(0.68, 0.96, elev));
		dens *= cloud_cover;

		if (dens > 0.005) {
			vec2 sun_2d = normalize(vec2(dot(sdir, east), dot(sdir, north)) + vec2(1e-4));
			float n_sun = cloud_fbm((cuv + sun_2d * 0.09) * 1.48 + vec2(n_macro * 0.65));
			float sun_edge = clamp((raw_c - (n_macro * 0.55 + n_sun * 0.45 + band_bias)) * 4.2 + 0.46, 0.0, 1.0);
			float silver = pow(sun_dot, 8.0) * (1.0 - dens * 0.42);

			// Golden-hour cumulus palette: glowing warm peach/amber sunlit puffs against deep slate-lavender shadows!
			vec3 cloud_lit = mix(vec3(0.95, 0.96, 0.98), vec3(1.00, 0.68, 0.38), golden * 0.92);
			vec3 cloud_dark = mix(vec3(0.36, 0.44, 0.60), vec3(0.16, 0.21, 0.36), golden * 0.88);
			vec3 cloud_col = mix(cloud_dark, cloud_lit, clamp(sun_edge * 0.85 + 0.15, 0.0, 1.0));
			cloud_col += vec3(1.0, 0.64, 0.28) * silver * (0.25 + 0.55 * golden);
			float dist_fade = smoothstep(0.008, 0.09, elev);
			day_sky = mix(day_sky, cloud_col, dens * dist_fade * 0.90);
		}
	}

	if (elev < 0.0) {
		day_sky = mix(day_sky, sky_zenith * 0.25, smoothstep(0.10, 0.55, -elev));
	}
	day_sky *= (0.04 + 0.96 * day_lit) * clamp(sky_brightness, 0.08, 1.25);

	// During deep twilight (low sky_brightness), let bright zenith stars peek gracefully through the navy night sky!
	float night_stars = (1.0 - smoothstep(0.22, 0.62, sky_brightness)) * smoothstep(0.12, 0.55, elev);
	vec3 final_col = mix(space_col * space_dim, day_sky + space_col * night_stars * 0.55, eff_atmo);

	// Crisp glowing golden Sun disc sitting cleanly above the left ocean horizon
	float sun_disc = smoothstep(0.99945, 0.99975, sun_dot);
	float sun_halo = pow(sun_dot, 1200.0) * (0.65 + 0.55 * golden) + pow(sun_dot, 85.0) * (0.12 + 0.22 * golden) * eff_atmo;
	vec3 sun_col = mix(vec3(1.0, 0.95, 0.86), vec3(1.0, 0.72, 0.34), golden * eff_atmo);
	final_col += sun_col * (sun_disc * 4.5 + sun_halo) * clamp(sky_brightness, 0.15, 1.0) * step(1.0, space_dim);

	COLOR = final_col;
}
