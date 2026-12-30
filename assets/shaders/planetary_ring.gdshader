shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_disabled, unshaded, fog_disabled, shadows_disabled;

// Photorealistic planetary ring system (Saturn / Uranus / dusty silicate rings):
//  - Multi-frequency radial ringlets + Cassini & Encke resonance divisions
//  - Real-time analytical planet-sphere shadow cast across the ring plane (crisp umbra + penumbra)
//  - Subtle icy Mie forward/back scattering & mineral albedo banding

uniform vec3 planet_center = vec3(0.0);
uniform float planet_radius = 90000.0;
uniform float inner_radius = 122000.0;
uniform float outer_radius = 225000.0;
uniform vec3 sun_dir = vec3(1.0, 0.2, 0.0);

uniform vec3 color_inner : source_color = vec3(0.76, 0.70, 0.58);
uniform vec3 color_outer : source_color = vec3(0.88, 0.84, 0.76);
uniform float ring_opacity = 0.86;
uniform float gap_pos = 0.62;       // Cassini-style main resonance division (0..1)
uniform float gap_width = 0.075;
uniform float seed_val = 17.0;

varying vec3 v_world_pos;
varying vec3 v_local_pos;

float hash11(float p) {
	p = fract(p * 0.1031);
	p *= p + 33.33;
	p *= p + p;
	return fract(p);
}

float n1(float x) {
	float i = floor(x);
	float f = fract(x);
	f = f * f * (3.0 - 2.0 * f);
	return mix(hash11(i), hash11(i + 1.0), f);
}

void vertex() {
	v_local_pos = VERTEX;
	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	float r = length(v_local_pos.xz);
	float t = (r - inner_radius) / max(outer_radius - inner_radius, 1.0);
	if (t < 0.0 || t > 1.0) {
		discard;
	}

	// Smooth inner C-ring taper & crisp outer A-ring edge
	float env = smoothstep(0.0, 0.09, t) * (1.0 - smoothstep(0.94, 1.0, t));
	// Translucent inner crepe ring (C-ring) ramping into dense bright B-ring
	float crepe = mix(0.28, 1.0, smoothstep(0.06, 0.26, t));

	// Multi-scale concentric ringlet optical depth
	float r_seed = seed_val * 13.7;
	float bands_broad = 0.55 + 0.45 * n1(t * 14.0 + r_seed);
	float bands_mid = 0.50 + 0.50 * sin(t * 95.0 + n1(t * 20.0 + r_seed) * 4.0);
	float bands_fine = 0.60 + 0.40 * sin(t * 290.0 + r_seed * 2.1);
	float micro = 0.72 + 0.28 * n1(t * 140.0 + r_seed * 3.7);
	float density = clamp(bands_broad * (0.62 + 0.38 * bands_mid) * (0.76 + 0.24 * bands_fine) * micro, 0.0, 1.0);

	// Primary Cassini resonance division + secondary Encke & Maxwell micro-gaps
	float d_main = abs(t - gap_pos);
	float main_gap = smoothstep(gap_width * 0.35, gap_width * 0.95, d_main);
	float encke_pos = clamp(gap_pos + 0.22, 0.72, 0.91);
	float encke_gap = smoothstep(0.006, 0.022, abs(t - encke_pos));
	float inner_gap = smoothstep(0.005, 0.018, abs(t - 0.21));
	float gaps = (0.06 + 0.94 * main_gap) * (0.18 + 0.82 * encke_gap) * (0.35 + 0.65 * inner_gap);

	float alpha = clamp(env * crepe * (0.25 + 0.85 * density) * gaps * ring_opacity, 0.0, 0.96);
	if (alpha < 0.012) {
		discard;
	}

	// Mineral & water-ice color variation across the ring plane
	float tint_n = n1(t * 28.0 + r_seed * 1.9);
	vec3 base_col = mix(color_inner, color_outer, smoothstep(0.15, 0.85, t) * 0.75 + tint_n * 0.25);
	// Slightly cooler/darker crepe inner band, richer warm B-ring
	base_col *= mix(0.74, 1.12, smoothstep(0.10, 0.36, t));
	base_col *= (0.86 + 0.22 * bands_mid);

	// Real-time analytical planet shadow cast onto the rings (ray from fragment toward star!)
	vec3 sdir = normalize(sun_dir);
	vec3 rel = v_world_pos - planet_center;
	float proj = dot(rel, sdir);
	float shadow = 1.0;
	if (proj < 0.0) {
		// Point is on the antisolar side of the planet: check perpendicular distance to planet axis
		float perp_sq = max(dot(rel, rel) - proj * proj, 0.0);
		float perp = sqrt(perp_sq);
		// Soft penumbra width (~2.5% of planet radius)
		shadow = smoothstep(planet_radius * 0.985, planet_radius * 1.028, perp);
	}
	// Very faint ambient starlight/planetshine bounce in umbra so rings don't vanish abruptly
	float lit = mix(0.055, 1.0, shadow);

	// Realistic icy particle phase scattering (subtle opposition surge + sunlit glow)
	vec3 view_dir = normalize(CAMERA_POSITION_WORLD - v_world_pos);
	float back_scatter = pow(max(dot(view_dir, sdir), 0.0), 3.0) * 0.24;
	float fwd_scatter = pow(max(dot(-view_dir, sdir), 0.0), 4.0) * 0.32 * (1.0 - alpha * 0.45);
	// Subtle thickness sheen when viewed near edge-on
	vec3 ring_n = normalize(MODEL_MATRIX[1].xyz);
	float graze = abs(dot(view_dir, ring_n));
	float optical_boost = mix(1.22, 0.95, clamp(graze * 2.2, 0.0, 1.0));

	vec3 final_col = base_col * (0.95 + back_scatter + fwd_scatter) * optical_boost * lit;
	ALBEDO = final_col;
	ALPHA = alpha;
}
