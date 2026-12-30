shader_type sky;

uniform vec3 planet_up = vec3(0.0, 1.0, 0.0);
uniform vec3 sun_dir = vec3(0.7, 0.5, 0.5);
uniform vec3 sky_zenith : source_color = vec3(0.06, 0.22, 0.56);
uniform vec3 sky_horizon : source_color = vec3(0.56, 0.78, 0.98);
uniform float atmo_blend = 1.0; // 1.0 = sea level atmosphere, 0.0 = deep space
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
	// distance to the star, as an angle, measured in screen pixels
	float d = length(g - cell - at) / cells * major * major / px;
	float mag = pow(hash31(key + 11.3), power);
	float radius = size * (0.45 + 0.75 * mag);
	float core = 1.0 - smoothstep(radius - 0.6, radius + 0.6, d);
	float warm = hash31(key + 19.9);
	vec3 tint = warm < 0.5 ? mix(vec3(0.68, 0.78, 1.0), vec3(1.0), warm * 2.0) : mix(vec3(1.0), vec3(1.0, 0.78, 0.55), warm * 2.0 - 1.0);
	// the largest ones bleed a little light, as through a lens
	float halo = exp(-d * d / (radius * radius * 6.0)) * 0.14 * step(1.5, size) * mag;
	return tint * (core * (0.025 + mag) + halo);
}

void sky() {
	vec3 dir = normalize(EYEDIR);
	vec3 sdir_sky = space_turn * dir; // where the stars and the galaxy are looked up
	vec3 up = normalize(planet_up);
	vec3 sdir = normalize(sun_dir);
	float px = max(length(fwidth(dir)) * 0.7, 0.0002); // size of one pixel as an angle

	vec3 space_col = vec3(0.0);
	float galaxy = 0.0;
	bool starry = false; // a very large picture carries its own faint stars
	if (has_space_map) {
		vec2 at = vec2(atan(sdir_sky.x, -sdir_sky.z) / TAU + 0.5, acos(clamp(sdir_sky.y, -1.0, 1.0)) / PI);
		ivec2 size = textureSize(space_map, 0);
		starry = size.x > 6000;
		// four taps inside one screen pixel, so the picture's small stars do not shimmer
		vec2 spread = vec2(px / TAU, px / PI) * 0.3;
		space_col = (texture(space_map, at + spread).rgb + texture(space_map, at - spread).rgb
				+ texture(space_map, at + vec2(spread.x, -spread.y)).rgb + texture(space_map, at + vec2(-spread.x, spread.y)).rgb) * 0.25;
		space_col *= space_tint;
		galaxy = dot(space_col, vec3(0.33));
	}
	float crowd = 1.0 + galaxy * 7.0; // many more faint stars inside the band
	vec3 points = vec3(0.0);
	if (!starry) {
		points = stars(sdir_sky, 230.0, 0.035, 3.0, px, 0.62, crowd) * 0.45
				+ stars(sdir_sky, 95.0, 0.060, 4.0, px, 0.85, crowd) * 0.80;
	}
	points += stars(sdir_sky, 34.0, 0.055, 3.0, px, 1.20, 1.0) * 1.35
			+ stars(sdir_sky, 9.0, 0.10, 2.2, px, 1.30, 1.0) * 1.9;
	// deep velvety black space (keeps milkyway rich and subtle so planets & plumes pop!)
	space_col *= 0.38;
	// dust in front of the galaxy hides stars too
	space_col += points;

	// Atmospheric sky gradient modulated by sun elevation
	float elev = dot(dir, up);
	float horizon_t = clamp(1.0 - max(elev, 0.0), 0.0, 1.0);
	float day_lit = smoothstep(-0.22, 0.25, dot(up, sdir));
	vec3 day_sky = mix(sky_zenith, sky_horizon, pow(horizon_t, 2.2));
	// Sunset warm scatter near sun direction
	float sun_dot = max(dot(dir, sdir), 0.0);
	day_sky += vec3(1.0, 0.72, 0.42) * pow(sun_dot, 12.0) * 0.28 * day_lit;
	// Ground hemisphere darkening when looking below horizon
	// (the planet is small, so its real horizon sits below level: keep the horizon colour there)
	if (elev < 0.0) {
		day_sky = mix(day_sky, sky_zenith * 0.3, smoothstep(0.12, 0.6, -elev));
	}
	day_sky *= (0.08 + 0.92 * day_lit);

	// Blend smoothly between atmospheric sky and deep space based on altitude density!
	float eff_atmo = clamp(atmo_blend, 0.0, 1.0);
	vec3 final_col = mix(space_col * space_dim, day_sky, eff_atmo);

	// Always draw bright Sun disc glare in sky
	float sun_disc = smoothstep(0.99972, 0.99982, sun_dot);
	// the wide glow is scattering in the air, so it fades out in space
	float sun_halo = pow(sun_dot, 3000.0) * 0.45 + pow(sun_dot, 80.0) * 0.16 * eff_atmo;
	// (the map draws its own sun, so no second one in its sky)
	final_col += vec3(1.0, 0.96, 0.88) * (sun_disc * 4.0 + sun_halo) * step(1.0, space_dim);

	COLOR = final_col;
}
