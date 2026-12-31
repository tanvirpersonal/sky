shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, ambient_light_disabled, specular_schlick_ggx;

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
uniform float patch_radius = 420.0;

uniform sampler2D ripple_normal : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D foam_noise : filter_linear_mipmap, repeat_enable;

varying vec3 v_sea_p;
varying vec3 v_up;
varying vec3 v_wave_normal;
varying float v_wave_h;
varying float v_crest_foam;
varying float v_water_mask;
varying float v_coast_depth;
varying float v_edge_fade;
varying float v_splash_ring;
varying float v_squeeze;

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
	float a0 = A0 * wave_scale * (1.0 - smoothstep(230.0, 400.0, ang_dist));
	float a1 = A1 * wave_scale * (1.0 - smoothstep(150.0, 300.0, ang_dist));
	float a2 = A2 * wave_scale * (1.0 - smoothstep(75.0, 160.0, ang_dist));
	float a3 = A3 * wave_scale * (1.0 - smoothstep(40.0, 90.0, ang_dist));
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

	// sideways pull sharpens the crests and widens the troughs
	vec3 chop = K0 / length(K0) * (a0 * c0) + K1 / length(K1) * (a1 * c1) + K2 / length(K2) * (a2 * c2) + K3 / length(K3) * (a3 * c3);
	chop = (chop - up * dot(chop, up)) * 0.6 * disp_mask;
	v_squeeze = (s0 * a0 * length(K0) + s1 * a1 * length(K1) + s2 * a2 * length(K2) + s3 * a3 * length(K3)) * disp_mask;

	// Lift water patch slightly (+0.08 m) over flat LOD seabed at close range -> ZERO z-fighting!
	float base_lift = 0.08 * v_edge_fade * v_water_mask;
	VERTEX = sea_p + up * (h + base_lift) + chop;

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

// noise normal map laid on the sphere from three sides, so it has no seam or pole
vec3 ripple(vec3 p, vec3 w) {
	vec2 x = texture(ripple_normal, p.zy).xy * 2.0 - 1.0;
	vec2 y = texture(ripple_normal, p.xz).xy * 2.0 - 1.0;
	vec2 z = texture(ripple_normal, p.xy).xy * 2.0 - 1.0;
	return vec3(0.0, x.y, x.x) * w.x + vec3(y.x, 0.0, y.y) * w.y + vec3(z.x, z.y, 0.0) * w.z;
}

float tri_noise(vec3 p, vec3 w) {
	return texture(foam_noise, p.zy).r * w.x + texture(foam_noise, p.xz).r * w.y + texture(foam_noise, p.xy).r * w.z;
}

void fragment() {
	float alpha_vis = v_edge_fade * smoothstep(0.08, 0.32, v_water_mask);
	if (alpha_vis < 0.02) {
		discard;
	}

	vec3 world_pos = planet_center + v_sea_p + v_up * v_wave_h;
	vec3 to_eye = CAMERA_POSITION_WORLD - world_pos;
	float dist = length(to_eye);
	vec3 view = to_eye / max(dist, 0.001);
	vec3 up = normalize(v_up);
	vec3 ldir = normalize(sun_dir);
	float day = smoothstep(-0.12, 0.25, dot(up, ldir));

	vec3 tw = pow(abs(up), vec3(4.0));
	tw /= tw.x + tw.y + tw.z;
	vec3 wind = vec3(0.012, 0.004, 0.007) * ocean_time;
	// three layers of wind ripples: broad, medium and fine
	vec3 rip = ripple(v_sea_p / 23.0 + wind, tw)
		+ ripple(v_sea_p / 7.0 - wind.zyx * 2.6 + vec3(0.37, 0.11, 0.23), tw)
		+ ripple(v_sea_p / 2.6 + wind.yzx * 6.0, tw) * 0.45;
	rip -= up * dot(rip, up);
	float detail = 0.44 / (1.0 + dist * 0.007);
	vec3 n = normalize(normalize(v_wave_normal) + rip * detail);

	float ndv = 1.0 - max(dot(n, view), 0.0);
	float ndv2 = ndv * ndv;
	float fresnel = 0.02 + 0.98 * (ndv2 * ndv2 * ndv);
	vec3 refl = reflect(-view, n);
	float sky_t = pow(max(dot(refl, up), 0.0), 0.45);
	vec3 sky = mix(sky_horizon * 0.62, sky_zenith * 0.55, sky_t) * mix(0.06, 1.0, day);

	float noise = tri_noise(v_sea_p / 11.0 + wind * 1.3, tw);
	float fine = tri_noise(v_sea_p / 3.2 - wind * 2.0, tw);

	// foam: breaking crests, the hull, the splash ring and the beach
	float crest = v_squeeze * 2.6;
	float whitecap = smoothstep(0.33, 0.63, crest + (noise - 0.5) * 0.45);
	whitecap *= smoothstep(0.35, 0.65, fine + whitecap * 0.3) * 0.85;
	vec3 d_sh = v_sea_p - ship_planet_pos;
	d_sh -= up * dot(d_sh, up);
	float collar = smoothstep(ship_hull_radius + 2.6 + noise * 1.5, ship_hull_radius * 0.8, length(d_sh)) * ship_in_water;
	float hull_foam = collar * smoothstep(0.28, 0.7, fine + 0.1 * sin(length(d_sh) * 2.5 - ocean_time * 4.0));
	float splash_foam = v_splash_ring * smoothstep(0.25, 0.7, fine) * 0.9;
	float beach = 1.0 - smoothstep(0.02, 0.3, v_coast_depth);
	float surf = beach * smoothstep(0.2, 0.8, 0.5 + 0.5 * sin(v_coast_depth * 30.0 - ocean_time * 1.9 + noise * 4.5)) * smoothstep(0.28, 0.72, fine + 0.2);
	float foam = clamp(max(max(whitecap, hull_foam), max(splash_foam, surf)), 0.0, 0.92);

	// deep teal water, turquoise in the shallows, emerald light through the crests
	float shallow = 1.0 - smoothstep(0.05, 0.75, v_coast_depth);
	vec3 water = mix(deep_color, shallow_color, shallow * 0.9);
	float sb = max(dot(view, -ldir), 0.0);
	float scatter = clamp(v_wave_h * 0.45 + 0.22 + crest * 0.25, 0.0, 1.0) * max(dot(view, n), 0.0);
	vec3 tint = shallow_color * 0.45 + vec3(0.0, 0.02, 0.0);
	water += tint * scatter * 0.55 + tint * (sb * sb * sb) * clamp(crest + 0.3, 0.0, 1.0);
	water *= mix(0.04, 1.0, day);

	// sun glitter path
	float spec = max(dot(refl, ldir), 0.0);
	vec3 glitter = sun_color * (pow(spec, 340.0) * 3.2 + pow(spec, 36.0) * 0.22) * day * (1.0 - foam);

	float haze = (1.0 - exp(-dist / 9000.0)) * haze_amount;
	NORMAL = normalize((VIEW_MATRIX * vec4(n, 0.0)).xyz);
	ALBEDO = mix(water * (1.0 - fresnel), vec3(0.78, 0.84, 0.86), foam) * (1.0 - haze);
	ROUGHNESS = mix(0.07, 0.88, foam);
	SPECULAR = 0.24;
	METALLIC = 0.0;
	EMISSION = (sky * fresnel * (1.0 - foam * 0.85) + water * 0.45 + foam * sky_horizon * 0.2 * day + glitter) * (1.0 - haze)
		+ haze_color * haze * day * 0.35;
	ALPHA = alpha_vis;
}
