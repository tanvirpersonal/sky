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

float hash31(vec3 p) {
	p = fract(p * vec3(443.8975, 397.2973, 491.1871));
	p += dot(p, p.yxz + 19.19);
	return fract((p.x + p.y) * p.z);
}

void sky() {
	vec3 dir = normalize(EYEDIR);
	vec3 up = normalize(planet_up);
	vec3 sdir = normalize(sun_dir);

	// Deep space background with crisp multi-scale stars & subtle Milky Way nebula band
	vec3 space_col = vec3(0.006, 0.009, 0.018);
	float gal = exp(-pow(abs(dot(dir, normalize(vec3(0.32, 0.88, -0.35)))), 1.5) * 9.0);
	space_col += vec3(0.028, 0.036, 0.068) * gal;

	// with a panorama the drawn stars stay, fainter, to keep pin-sharp points on top
	float star_gain = 1.0;
	if (has_space_map) {
		vec2 at = vec2(atan(dir.x, -dir.z) / TAU + 0.5, acos(clamp(dir.y, -1.0, 1.0)) / PI);
		// soften the picture's grain for the dust, push faint noise to black,
		// and keep only its bright stars sharp
		vec2 px = 0.55 / vec2(textureSize(space_map, 0));
		vec3 soft = (texture(space_map, at + px).rgb + texture(space_map, at - px).rgb
				+ texture(space_map, at + vec2(px.x, -px.y)).rgb + texture(space_map, at - vec2(px.x, -px.y)).rgb) * 0.25;
		vec3 sharp = texture(space_map, at).rgb;
		space_col = pow(soft, vec3(1.45)) * 0.75 + max(sharp - vec3(0.22), vec3(0.0)) * 0.8;
		star_gain = 0.0;
	}

	// Sharp round pinpoint stars (two parallax densities)
	vec3 p1 = dir * 130.0;
	vec3 c1 = floor(p1);
	vec3 f1 = fract(p1) - 0.5;
	float r1 = hash31(c1);
	if (r1 > 0.94) {
		vec3 jit = (vec3(fract(r1 * 17.3), fract(r1 * 43.7), fract(r1 * 89.1)) - 0.5) * 0.55;
		float d1 = length(f1 - jit);
		float star1 = smoothstep(0.16, 0.02, d1) * ((r1 - 0.94) / 0.06);
		vec3 tint1 = mix(vec3(0.76, 0.88, 1.0), vec3(1.0, 0.90, 0.72), fract(r1 * 137.0));
		space_col += tint1 * star1 * 1.55 * star_gain;
	}
	vec3 p2 = dir * 58.0;
	vec3 c2 = floor(p2);
	vec3 f2 = fract(p2) - 0.5;
	float r2 = hash31(c2 + 13.7);
	if (r2 > 0.975) {
		vec3 jit2 = (vec3(fract(r2 * 23.1), fract(r2 * 61.9), fract(r2 * 97.3)) - 0.5) * 0.5;
		float d2 = length(f2 - jit2);
		float star2 = smoothstep(0.14, 0.015, d2) * ((r2 - 0.975) / 0.025);
		space_col += vec3(1.0, 0.97, 0.92) * star2 * 2.1 * star_gain;
	}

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
