shader_type sky;

// Daytime Spaceport Atmospheric Sky Shader with Soft Sunlit Cumulus Clouds & Horizon Aerial Haze.
uniform vec3 sky_zenith : source_color = vec3(0.17, 0.40, 0.76);
uniform vec3 sky_horizon : source_color = vec3(0.68, 0.81, 0.94);
uniform vec3 ground_haze : source_color = vec3(0.46, 0.56, 0.64);
uniform vec3 sun_dir = vec3(0.38, 0.52, 0.76);
uniform float cloud_phase = 1.4;

float hash21(vec2 p) {
	p = fract(p * vec2(234.34, 435.345));
	p += dot(p, p + 34.23);
	return fract(p.x * p.y);
}

float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	float a = hash21(i);
	float b = hash21(i + vec2(1.0, 0.0));
	float c = hash21(i + vec2(0.0, 1.0));
	float d = hash21(i + vec2(1.0, 1.0));
	return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
}

float fbm(vec2 p) {
	float v = 0.0;
	float amp = 0.5;
	for (int i = 0; i < 5; i++) {
		v += amp * vnoise(p);
		p = p * 2.03 + vec2(17.1, 31.7);
		amp *= 0.5;
	}
	return v;
}

void sky() {
	vec3 dir = normalize(EYEDIR);
	vec3 sdir = normalize(sun_dir);
	float elev = dir.y;

	// Rayleigh + Mie atmospheric gradient
	float h_t = clamp(1.0 - max(elev, 0.0), 0.0, 1.0);
	vec3 col = mix(sky_zenith, sky_horizon, pow(h_t, 2.35));

	// Warm solar Mie aureole
	float sdot = max(dot(dir, sdir), 0.0);
	col += vec3(1.0, 0.88, 0.68) * pow(sdot, 10.0) * 0.22;
	col += vec3(1.0, 0.96, 0.86) * pow(sdot, 96.0) * 0.65;

	// Soft sunlit cumulus cloud layer projected onto virtual sky dome above horizon
	// Skip expensive multi-octave FBM during cubemap radiance convolution so IBL bakes instantaneously!
	if (elev > 0.015) {
		if (AT_CUBEMAP_PASS) {
			col = mix(col, vec3(0.84, 0.89, 0.96), 0.18 * smoothstep(0.02, 0.35, elev));
		} else {
			vec2 cloud_uv = (dir.xz / (elev + 0.16)) * 0.85 + vec2(cloud_phase, 0.0);
			float n1 = fbm(cloud_uv);
			float n2 = fbm(cloud_uv * 2.4 + vec2(4.2, 1.9));
			float density = smoothstep(0.47, 0.76, n1 * 0.72 + n2 * 0.34);
			float horizon_fade = smoothstep(0.015, 0.16, elev);
			float lit = smoothstep(0.35, 0.82, n1 + sdot * 0.28);
			vec3 cloud_shadow = vec3(0.58, 0.67, 0.79);
			vec3 cloud_bright = vec3(0.99, 0.98, 0.96);
			vec3 c_col = mix(cloud_shadow, cloud_bright, lit);
			col = mix(col, c_col, density * horizon_fade * 0.82);
		}
	} else {
		col = mix(sky_horizon, ground_haze, clamp(-elev * 6.0, 0.0, 1.0));
	}

	COLOR = col;
}
