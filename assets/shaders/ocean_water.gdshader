shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back;

// Synchronized 3D Spherical Gerstner Ocean Surface Shader (1-to-1 match with scripts/flight/ocean_physics.gd!)
// Renders high-res 3D rolling swells, Schlick Fresnel sky reflections, Beer-Lambert depth absorption,
// wave-crest subsurface turquoise scattering, crisp sun sparkle glints, whitecaps,
// expanding ship-impact circular ripple waves, hull contact foam collar, and coastal surf!

uniform vec3 planet_center = vec3(0.0);
uniform float planet_radius = 12000.0;
uniform float ocean_time = 0.0;
uniform float wave_scale = 1.0;

uniform vec3 sun_dir = vec3(0.0, 1.0, 0.0);
uniform vec3 sun_color : source_color = vec3(1.0, 0.94, 0.84);
uniform vec3 deep_color : source_color = vec3(0.012, 0.065, 0.165);
uniform vec3 shallow_color : source_color = vec3(0.045, 0.285, 0.365);
uniform vec3 sky_zenith : source_color = vec3(0.06, 0.22, 0.56);
uniform vec3 sky_horizon : source_color = vec3(0.56, 0.78, 0.98);
uniform vec3 haze_color : source_color = vec3(0.45, 0.66, 0.92);
uniform float haze_amount = 1.0;

// Live ship-water interaction (in planet-local coordinates relative to planet_center!)
uniform vec3 ship_planet_pos = vec3(0.0, 12000.0, 0.0);
uniform float ship_hull_radius = 2.4;
uniform float ship_in_water = 0.0; // 0..1 submerged/floating foam collar strength
uniform float ship_water_speed = 0.0;
uniform vec3 splash_planet_pos = vec3(0.0, 12000.0, 0.0);
uniform float splash_age = 99.0; // seconds since splashdown impact
uniform float splash_amp = 0.0;  // 0..1 impact ripple strength

uniform vec3 patch_center_dir = vec3(0.0, 1.0, 0.0);
uniform float patch_radius = 125.0;

varying vec3 v_sea_p;
varying vec3 v_up;
varying vec3 v_wave_normal;
varying float v_wave_h;
varying float v_crest_foam;
varying float v_water_mask;
varying float v_coast_depth;
varying float v_edge_fade;
varying float v_splash_ring;

// Exact same 4 pole-free 3D planetary Gerstner wave vectors as OceanPhysics.gd!
const vec3 K0 = vec3( 0.145,  0.042,  0.072);
const vec3 K1 = vec3(-0.115,  0.068,  0.245);
const vec3 K2 = vec3( 0.380, -0.175, -0.330);
const vec3 K3 = vec3(-0.680,  0.390,  0.640);
const float A0 = 0.56;
const float A1 = 0.30;
const float A2 = 0.13;
const float A3 = 0.055;
const float W0 = 1.18;
const float W1 = 1.64;
const float W2 = 2.42;
const float W3 = 3.30;

float hash3(vec3 p) {
	p = fract(p * 0.3183099 + 0.1);
	p *= 17.0;
	return fract(p.x * p.y * p.z * (p.x + p.y + p.z));
}

float noise3(vec3 p) {
	vec3 i = floor(p);
	vec3 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(
		mix(mix(hash3(i), hash3(i + vec3(1, 0, 0)), f.x), mix(hash3(i + vec3(0, 1, 0)), hash3(i + vec3(1, 1, 0)), f.x), f.y),
		mix(mix(hash3(i + vec3(0, 0, 1)), hash3(i + vec3(1, 0, 1)), f.x), mix(hash3(i + vec3(0, 1, 1)), hash3(i + vec3(1, 1, 1)), f.x), f.y),
		f.z
	);
}

void vertex() {
	// Patch mesh vertices live in planet-local coordinates relative to planet_center
	vec3 p = VERTEX;
	float r_len = max(length(p), 1.0);
	vec3 up = p / r_len;
	vec3 sea_p = up * planet_radius;

	// Vertex color encodes: r = water mask (1=sea, 0=dry land), g = shallow coast depth (0=shoreline, 1=deep)
	v_water_mask = COLOR.r;
	v_coast_depth = COLOR.g;

	// Smooth circular fade at outer patch rim so it merges invisibly into PlanetLOD ocean
	float ang_dist = length(sea_p - patch_center_dir * planet_radius);
	v_edge_fade = 1.0 - smoothstep(patch_radius * 0.62, patch_radius * 0.96, ang_dist);

	// 1. Exact 4-wave spherical Gerstner displacement + analytical tangent gradient
	float a0 = A0 * wave_scale;
	float a1 = A1 * wave_scale;
	float a2 = A2 * wave_scale;
	float a3 = A3 * wave_scale;
	float ph0 = dot(sea_p, K0) - W0 * ocean_time;
	float ph1 = dot(sea_p, K1) - W1 * ocean_time;
	float ph2 = dot(sea_p, K2) - W2 * ocean_time;
	float ph3 = dot(sea_p, K3) - W3 * ocean_time;

	float s0 = sin(ph0); float c0 = cos(ph0);
	float s1 = sin(ph1); float c1 = cos(ph1);
	float s2 = sin(ph2); float c2 = cos(ph2);
	float s3 = sin(ph3); float c3 = cos(ph3);

	float h = a0 * s0 + a1 * s1 + a2 * s2 + a3 * s3;
	vec3 grad_h = K0 * (a0 * c0) + K1 * (a1 * c1) + K2 * (a2 * c2) + K3 * (a3 * c3);

	// 2. Dynamic expanding circular splashdown ripple wave + hull bobbing ring wave!
	float ring_foam = 0.0;
	if (splash_amp > 0.01 && splash_age < 9.0) {
		vec3 d_sp = sea_p - splash_planet_pos;
		d_sp -= up * dot(d_sp, up);
		float r_sp = length(d_sp);
		float front_r = 2.0 + splash_age * 11.5;
		float env = exp(-abs(r_sp - front_r) * 0.19) * exp(-splash_age * 0.42) * splash_amp;
		float r_phase = (r_sp - front_r) * 1.45;
		h += sin(r_phase) * env * 0.62;
		if (r_sp > 0.1) {
			vec3 r_dir = d_sp / r_sp;
			grad_h += r_dir * (cos(r_phase) * 1.45 * env * 0.62);
		}
		ring_foam += clamp(env * (0.65 + 0.35 * sin(r_phase)), 0.0, 1.0);
	}

	// Continuous subtle floating ring waves radiating around a splashed vessel
	if (ship_in_water > 0.05) {
		vec3 d_sh = sea_p - ship_planet_pos;
		d_sh -= up * dot(d_sh, up);
		float r_sh = length(d_sh);
		float near_env = exp(-max(r_sh - ship_hull_radius, 0.0) * 0.12) * ship_in_water;
		float sh_phase = r_sh * 1.65 - ocean_time * 4.4;
		float bob_amp = (0.10 + clamp(ship_water_speed * 0.025, 0.0, 0.25)) * near_env;
		h += sin(sh_phase) * bob_amp;
		if (r_sh > 0.1) {
			grad_h += (d_sh / r_sh) * (cos(sh_phase) * 1.65 * bob_amp);
		}
		ring_foam += clamp(near_env * smoothstep(-0.1, 0.85, sin(sh_phase)) * 0.45, 0.0, 0.75);
	}

	// Damp wave amplitude right on shoreline & at outer patch boundary for seamless join
	float disp_mask = smoothstep(0.05, 0.35, v_coast_depth) * v_edge_fade * v_water_mask;
	h *= disp_mask;
	grad_h *= disp_mask;

	// Lift water patch slightly (+0.08 m) over flat LOD seabed at close range -> ZERO z-fighting!
	float base_lift = 0.08 * v_edge_fade * v_water_mask;
	VERTEX = sea_p + up * (h + base_lift);

	vec3 grad_tang = grad_h - up * dot(grad_h, up);
	vec3 w_nrm = normalize(up - grad_tang);
	NORMAL = w_nrm;

	v_sea_p = sea_p;
	v_up = up;
	v_wave_normal = w_nrm;
	v_wave_h = h;
	v_crest_foam = clamp((max(s0, 0.0) * A0 + max(s1, 0.0) * A1 - 0.34) * 2.5, 0.0, 1.0) * disp_mask;
	v_splash_ring = clamp(ring_foam, 0.0, 1.0);
}

void fragment() {
	float alpha_vis = v_edge_fade * smoothstep(0.08, 0.32, v_water_mask);
	if (alpha_vis < 0.02) {
		discard;
	}

	vec3 world_pos = planet_center + v_sea_p + v_up * v_wave_h;
	vec3 to_eye = CAMERA_POSITION_WORLD - world_pos;
	float dist = length(to_eye);
	vec3 v_dir = to_eye / max(dist, 0.001);
	vec3 up = normalize(v_up);
	vec3 s_dir = normalize(sun_dir);

	// 1. Multi-octave high-frequency animated capillary ripples layered onto 3D Gerstner swell normal!
	float detail_fade = 1.0 - smoothstep(28.0, 145.0, dist);
	vec3 p1 = v_sea_p * 0.45 + vec3(ocean_time * 0.55, -ocean_time * 0.28, ocean_time * 0.42);
	vec3 p2 = v_sea_p * 1.25 + vec3(-ocean_time * 0.78, ocean_time * 0.46, -ocean_time * 0.64);
	float n1a = noise3(p1);
	float n1b = noise3(p1 + vec3(11.3, 5.7, 17.1));
	float n2a = noise3(p2);
	float n2b = noise3(p2 + vec3(7.1, 13.9, 3.7));
	vec3 cap_vec = vec3((n1a - 0.5) * 0.75 + (n2a - 0.5) * 0.55, 0.0, (n1b - 0.5) * 0.75 + (n2b - 0.5) * 0.55);
	vec3 ref_t = abs(up.y) < 0.9 ? vec3(0.0, 1.0, 0.0) : vec3(1.0, 0.0, 0.0);
	vec3 t1 = normalize(cross(ref_t, up));
	vec3 t2 = cross(up, t1);
	vec3 ripple_n = (t1 * cap_vec.x + t2 * cap_vec.z) * (0.34 * detail_fade);
	vec3 world_n = normalize(v_wave_normal + ripple_n);

	// 2. Physically-calibrated Linear Beer-Lambert Depth Absorption + Subsurface Turquoise Wave Crests!
	float depth_k = clamp(v_coast_depth, 0.0, 1.0);
	vec3 deep_lin = deep_color * 0.55;
	vec3 shallow_lin = shallow_color * 0.65;
	vec3 water_body = mix(shallow_lin, deep_lin, smoothstep(0.05, 0.85, depth_k));
	// Deepen wave troughs vs sunlit turquoise crests for dramatic sculpted 3D wave readability!
	float crest_elev = clamp((v_wave_h + 0.42) / 1.05, 0.0, 1.0);
	water_body *= mix(0.55, 1.25, crest_elev);
	float sss_view = pow(max(dot(v_dir, -s_dir + world_n * 0.45), 0.0), 3.0);
	float day_k = smoothstep(-0.12, 0.25, dot(up, s_dir));
	vec3 sss_col = vec3(0.015, 0.16, 0.19) * (pow(crest_elev, 1.6) * (0.35 + 0.85 * sss_view) * day_k);

	// 3. Linear Schlick Fresnel Sky & Golden-Hour Reflection (NEVER blown out in diffuse ALBEDO!)
	float ndv = clamp(dot(world_n, v_dir), 0.0, 1.0);
	float fresnel = 0.02 + 0.98 * pow(1.0 - ndv, 4.6);
	vec3 refl_dir = reflect(-v_dir, world_n);
	float refl_up = clamp(dot(refl_dir, up), 0.0, 1.0);
	vec3 sky_z_lin = pow(max(sky_zenith, vec3(0.001)), vec3(2.2));
	vec3 sky_h_lin = pow(max(sky_horizon, vec3(0.001)), vec3(2.2));
	vec3 sky_refl = mix(sky_h_lin, sky_z_lin, pow(refl_up, 0.58)) * mix(0.08, 0.52, day_k);
	float refl_sun = pow(max(dot(refl_dir, s_dir), 0.0), 14.0) * day_k;
	sky_refl += sun_color * refl_sun * 0.32;

	// 4. Crisp Multi-Scale Sun Specular Glitter Path sparkling cleanly on wave crests!
	vec3 h_vec = normalize(v_dir + s_dir);
	float ndh = max(dot(world_n, h_vec), 0.0);
	float glitter_sharp = pow(ndh, 320.0) * 2.4;
	float glitter_mid = pow(ndh, 48.0) * 0.28;
	vec3 sun_glint = sun_color * (glitter_sharp + glitter_mid) * day_k * smoothstep(-0.04, 0.22, dot(up, s_dir));

	// Gentle lacy whitewater foam (avoid oversized solid white blankets on foreground troughs!)
	float foam_tex = noise3(v_sea_p * 1.45 + vec3(ocean_time * 0.3, 0.0, -ocean_time * 0.25));
	float foam_fine = noise3(v_sea_p * 3.8 - vec3(ocean_time * 0.5, 0.0, ocean_time * 0.4));
	float lacy_foam = smoothstep(0.42, 0.78, foam_tex * 0.58 + foam_fine * 0.42);

	vec3 d_sh = v_sea_p - ship_planet_pos;
	d_sh -= up * dot(d_sh, up);
	float r_sh = length(d_sh);
	float collar_band = smoothstep(ship_hull_radius + 2.8, ship_hull_radius * 0.85, r_sh) * ship_in_water;
	float collar_pulse = 0.65 + 0.35 * sin(r_sh * 2.5 - ocean_time * 4.8 + foam_tex * 4.0);
	float hull_foam = clamp(collar_band * collar_pulse * (0.42 + 0.68 * lacy_foam), 0.0, 0.88);

	float splash_foam = clamp(v_splash_ring * (0.38 + 0.65 * lacy_foam) * 0.82, 0.0, 0.86);
	float whitecap = v_crest_foam * smoothstep(0.55, 0.84, foam_tex * 0.55 + foam_fine * 0.45) * 0.46;
	// Surf foam ONLY right on actual shallow beaches (v_coast_depth < 0.22), NEVER out in open sea!
	float surf_line = (1.0 - smoothstep(0.02, 0.22, v_coast_depth)) * (0.55 + 0.45 * sin(v_coast_depth * 28.0 - ocean_time * 2.6)) * (0.45 + 0.55 * lacy_foam);

	float total_foam = clamp(max(max(hull_foam, splash_foam), max(whitecap, surf_line)), 0.0, 0.86);

	// Rich deep diffuse water ALBEDO (foam stays crisp white) + linear Fresnel sky reflection in EMISSION!
	vec3 foam_alb = vec3(0.58, 0.66, 0.72);
	vec3 alb = mix(water_body, foam_alb, total_foam);

	float haze = (1.0 - exp(-dist / 16000.0)) * haze_amount;
	ALBEDO = alb * (1.0 - haze);
	ROUGHNESS = mix(0.07, 0.72, total_foam);
	SPECULAR = mix(0.85, 0.14, total_foam);
	METALLIC = 0.0;
	NORMAL = normalize((VIEW_MATRIX * vec4(world_n, 0.0)).xyz);
	EMISSION = (sky_refl * fresnel * (1.0 - total_foam * 0.85) + sss_col * (1.0 - total_foam) + sun_glint * (1.0 - total_foam * 0.75)) * (1.0 - haze)
		+ haze_color * haze * day_k * 0.35;
	ALPHA = alpha_vis;
}
