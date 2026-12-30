shader_type spatial;
render_mode blend_add, depth_draw_never, cull_back, unshaded, fog_disabled;

// Physically layered planetary atmosphere viewed from orbit & upper atmosphere:
//   - Inner Troposphere Mie aerosol layer (dense bright cyan/tinted band hugging surface & clouds)
//   - Mid/Upper Stratosphere + Mesosphere Rayleigh column (deep electric-blue horizon arc)
//   - Smooth C1 exobase taper to exact 0.0 at Karman boundary (shell_radius == planet_radius + atmo_height)
//   - Optical thickness responds directly to each planet's real scale_height & sea-level density!
uniform vec4 atmo_color : source_color = vec4(0.34, 0.68, 1.0, 1.0);
uniform vec3 sun_dir = vec3(1.0, 0.2, 0.0);
uniform float intensity = 1.0;
uniform float planet_radius = 12000.0;
uniform float shell_radius = 15600.0;
uniform float scale_height = 640.0;
uniform float density_sl = 1.225;

const int STEPS = 16;

varying vec3 centre;
varying vec3 world_pos;

void vertex() {
	centre = MODEL_MATRIX[3].xyz;
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec3 ray = normalize(world_pos - CAMERA_POSITION_WORLD);
	vec3 eye = CAMERA_POSITION_WORLD - centre;
	float top = shell_radius * 0.996; // just inside outer mesh so polygon corners never show
	float thickness = max(top - planet_radius, 50.0);

	// Tight, realistic Earth/ISS/KSP2 optical limb scale heights:
	// Troposphere Mie (bright cyan-white hugging clouds) + Stratosphere Rayleigh (crisp electric blue)
	// fading cleanly into pitch-black space through the Mesopause (just like real Earth's Thermosphere is visually black!)
	float dens_k = clamp(pow(max(density_sl, 0.05) / 1.225, 0.68), 0.22, 1.95);
	float opt_thick_mul = mix(0.46, 0.72, clamp((density_sl - 0.3) / 2.2, 0.0, 1.0));
	float h_rayleigh = clamp(scale_height * opt_thick_mul, thickness * 0.06, min(thickness * 0.22, planet_radius * 0.042));
	float h_mie = h_rayleigh * 0.42;

	float b = dot(eye, ray);
	float miss2 = dot(eye, eye) - b * b;
	float half_path = sqrt(max(top * top - miss2, 0.0));
	float from = max(-b - half_path, 0.0);
	float to = -b + half_path;
	if (miss2 < planet_radius * planet_radius) {
		to = -b - sqrt(planet_radius * planet_radius - miss2); // stops cleanly at planet surface
	}

	float step_length = max(to - from, 0.0) / float(STEPS);
	vec3 sun = normalize(sun_dir);

	float ray_air = 0.0;
	float ray_lit = 0.0;
	float mie_air = 0.0;
	float mie_lit = 0.0;
	float warm_air = 0.0;

	for (int i = 0; i < STEPS; i++) {
		vec3 p = eye + ray * (from + step_length * (float(i) + 0.5));
		float r = length(p);
		float h = max(r - planet_radius, 0.0);
		float z = clamp(h / thickness, 0.0, 1.0);
		// Smooth optical Mesopause fade (upper Thermosphere is near-vacuum invisible from orbit!)
		float karman_fade = 1.0 - smoothstep(0.44, 0.76, z);
		// Effective multi-layer density: tropospheric compression + stratospheric/mesospheric Rayleigh tail
		float d_ray = exp(-h / h_rayleigh) * karman_fade * (step_length / h_rayleigh);
		float d_mie = exp(-h / h_mie) * (1.0 - smoothstep(0.14, 0.38, z)) * (step_length / h_mie);
		float facing = dot(p / max(r, 1.0), sun);
		float lit = smoothstep(-0.20, 0.28, facing);
		float sunset_w = lit * (1.0 - smoothstep(-0.04, 0.30, facing));

		ray_air += d_ray;
		ray_lit += d_ray * lit;
		mie_air += d_mie;
		mie_lit += d_mie * lit;
		warm_air += (d_ray * 0.45 + d_mie * 0.85) * sunset_w;
	}

	float day_ray = ray_lit / max(ray_air, 0.0001);
	float day_mie = mie_lit / max(mie_air, 0.0001);
	float warm = warm_air / max(ray_lit * 0.45 + mie_lit * 0.85, 0.0001);

	// Dual-layer optical depth absorption (Beer-Lambert transmittance):
	// Dense lower troposphere produces crisp luminous horizon band; thin upper layers fade smoothly to black!
	vec3 ray_beta = (atmo_color.rgb * atmo_color.rgb * 0.16 + vec3(0.012, 0.024, 0.052)) * dens_k;
	vec3 mie_beta = mix(atmo_color.rgb, vec3(0.86, 0.94, 1.0), 0.48) * 0.095 * dens_k;
	vec3 col_ray = (1.0 - exp(-ray_air * ray_beta)) * day_ray;
	vec3 col_mie = (1.0 - exp(-mie_air * mie_beta)) * day_mie;

	// Anisotropic Mie forward scattering around the sun + warm orange-crimson sunset terminator
	float mu_sun = max(dot(ray, sun), 0.0);
	float mie_phase = 0.65 + 1.15 * pow(mu_sun, 6.0);
	vec3 rayleigh_blue = mix(atmo_color.rgb, vec3(0.24, 0.62, 1.0), 0.36);
	vec3 sunset_tint = mix(vec3(1.0, 0.44, 0.14), atmo_color.bgr * vec3(1.15, 0.78, 0.52), 0.35);

	vec3 scatter = col_ray * 0.95 + col_mie * mie_phase * 0.58;
	scatter = mix(scatter, mix(sunset_tint, rayleigh_blue * 0.55, 0.22) * length(scatter), warm * 0.65);

	// Crisp physical horizon limb ring peaking right along the Troposphere/Stratosphere tangent!
	float height = sqrt(max(miss2, 0.0)) - planet_radius;
	float z_limb = clamp(height / thickness, 0.0, 1.0);
	float tropo_band = exp(-max(height, 0.0) / (h_mie * 1.05)) * smoothstep(-h_mie * 0.28, h_mie * 0.06, height);
	float strato_band = exp(-max(height, 0.0) / (h_rayleigh * 0.92)) * (1.0 - smoothstep(0.36, 0.68, z_limb)) * smoothstep(-h_rayleigh * 0.20, h_rayleigh * 0.06, height);
	vec3 limb_col = (mix(atmo_color.rgb, vec3(0.78, 0.93, 1.0), 0.48) * tropo_band * 0.34
		+ rayleigh_blue * strato_band * 0.42) * day_ray * clamp(dens_k, 0.30, 1.45);

	// Refractive twilight ring when looking through the atmosphere edge toward a backlit sun
	float ring = exp(-abs(height) / (h_rayleigh * (height > 0.0 ? 0.80 : 0.28))) * (1.0 - smoothstep(0.55, 1.0, z_limb));
	float toward = pow(mu_sun, 9.0) * step(0.0, -b);
	vec3 glow = mix(vec3(1.0, 0.32, 0.06), vec3(1.0, 0.82, 0.50), smoothstep(0.0, h_mie * 1.6, height));
	glow = mix(glow, rayleigh_blue, smoothstep(h_mie * 1.2, h_rayleigh * 2.4, height));

	// Smooth handoff between interior skybox shader (below Karman line) and exterior orbital shell!
	float eye_alt = length(eye) - planet_radius;
	float outside = smoothstep(thickness * 0.62, thickness * 1.06, eye_alt);

	ALBEDO = (scatter * 0.86 + limb_col + glow * ring * toward * 1.85 * clamp(dens_k, 0.35, 1.5)) * intensity;
	ALPHA = outside;
}
