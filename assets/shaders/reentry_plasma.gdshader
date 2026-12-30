shader_type spatial;
render_mode blend_add, depth_draw_never, cull_disabled, unshaded, fog_disabled, shadows_disabled;

// Cinematic Dual-Layer Hypersonic Wind-Friction Aerodynamic Heating Fire & Reentry Plasma Shader!
//   layer_mode = 0 : Blinding incandescent bow-shock compression cap hugging the leading nose/heat-shield
//   layer_mode = 1 : Swept roaring turbulent friction fire sheath & ionized crimson/violet plasma wake!
// Zero seam artifacts (seamless cos/sin cylindrical domain-warped FBM + 3D vertex shock-flame whip!).

uniform float intensity : hint_range(0.0, 1.0) = 0.0;
uniform float thermal_blend : hint_range(0.0, 1.0) = 1.0; // 0 = cool shock shimmer -> 1 = roaring friction fire
uniform float layer_mode = 0.0; // 0 = Bow Shock Cap, 1 = Swept Turbulent Fire Wake
uniform float time_s = 0.0;

varying float v_u; // 0 = stagnation nose tip (+Y), 1 = trailing wake tail (-Y)
varying vec2 v_dir; // unit XZ direction — interpolates smoothly across -X with ZERO atan wrap seam!

float hash21(vec2 p) {
	p = fract(p * vec2(127.1, 311.7));
	p += dot(p, p + 34.5);
	return fract(p.x * p.y);
}

float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(
		mix(hash21(i), hash21(i + vec2(1.0, 0.0)), f.x),
		mix(hash21(i + vec2(0.0, 1.0)), hash21(i + vec2(1.0, 1.0)), f.x),
		f.y
	);
}

float fbm(vec2 p) {
	float s = 0.0;
	float a = 0.52;
	mat2 rot = mat2(vec2(0.80, -0.60), vec2(0.60, 0.80));
	for (int i = 0; i < 4; i++) {
		s += vnoise(p) * a;
		p = rot * p * 2.06 + vec2(13.1, 5.9);
		a *= 0.48;
	}
	return s;
}

void vertex() {
	// UV.y = 0 at leading bow-shock tip (+Y), UV.y = 1 at trailing wake (-Y)
	v_u = clamp(UV.y, 0.0, 1.0);
	float ang = atan(VERTEX.z, VERTEX.x);
	v_dir = vec2(cos(ang), sin(ang));

	// Violent hypersonic shockwave ripple & turbulent flame-tongue flutter along the hull!
	float amp = mix(0.04, 0.14, layer_mode) * pow(v_u, 1.15) * (0.4 + 0.6 * intensity);
	float rip = sin(time_s * 36.0 - v_u * 14.0 + ang * 3.0) * amp
			+ cos(time_s * 57.0 - v_u * 23.0 - ang * 5.0) * amp * 0.55;
	VERTEX.x *= 1.0 + rip;
	VERTEX.z *= 1.0 + rip;
}

void fragment() {
	float u = clamp(v_u, 0.0, 1.0);
	vec2 d_ang = normalize(v_dir + vec2(1e-5, 0.0));
	float ca = d_ang.x;
	float sa = d_ang.y;
	float flow = time_s * mix(9.5, 19.5, thermal_blend);

	// Seamless high-velocity domain-warped turbulent plasma tongues streaming backward from bow shock
	vec2 p0 = vec2(ca * 2.8 + sa * 1.5, u * 3.8 - flow * 0.25);
	float w = fbm(p0 * 1.2 + vec2(2.3, -flow * 0.16));
	float n_lo = fbm(p0 * 1.35 + vec2(w * 1.25, -flow * 0.22));
	float n_hi = fbm(vec2(sa * 7.2 - ca * 5.1 + w * 1.8, u * 8.4 - flow * 0.42));
	float turb = clamp(n_lo * 0.56 + n_hi * 0.44, 0.0, 1.0);
	float ribbons = smoothstep(0.22, 0.84, turb);

	float ndv = abs(dot(normalize(NORMAL), normalize(VIEW)));
	// Soft volumetric edge dissolution (dissolves cleanly into glowing flame tendrils — zero hard balloon outline!)
	float soft_edge = smoothstep(0.0, 0.46, ndv);
	float fres = pow(1.0 - ndv * 0.72, 1.45) * soft_edge;

	vec3 col = vec3(0.0);
	float alpha = 0.0;

	if (layer_mode < 0.5) {
		// Layer 0: Blinding white-yellow -> molten amber bow-shock stagnation cap hugging the leading nose/shield!
		float cap_mask = smoothstep(0.0, 0.10, u) * pow(max(0.0, 1.0 - u), 1.45);
		float hot_tip = pow(max(0.0, 1.0 - u), 2.5);
		vec3 cool_sh = vec3(0.75, 0.88, 1.0);
		vec3 fire_cap = mix(
			vec3(1.0, 0.42, 0.06),
			mix(vec3(1.0, 0.78, 0.28), vec3(1.0, 0.98, 0.88), smoothstep(0.25, 0.88, hot_tip)),
			smoothstep(0.15, 0.80, 1.0 - u)
		);
		col = mix(cool_sh, fire_cap, thermal_blend) * (1.75 + 2.05 * hot_tip * thermal_blend) * mix(0.78, 1.28, turb);
		alpha = cap_mask * (hot_tip * 0.68 + fres * 1.05) * mix(0.62, 1.15, ribbons) * 0.85;
	} else {
		// Layer 1: Roaring turbulent friction fire ribbons licking along the rocket body -> crimson & ionized magenta wake!
		float lead_in = smoothstep(0.03, 0.18, u);
		float eroded_tail = smoothstep(0.0, 0.56, (1.0 - u) + (turb - 0.5) * 0.52);
		vec3 cool_wake = vec3(0.72, 0.84, 0.98);
		vec3 fire_wake = mix(vec3(1.0, 0.74, 0.24), vec3(1.0, 0.34, 0.04), smoothstep(0.06, 0.42, u));
		fire_wake = mix(fire_wake, vec3(0.92, 0.12, 0.08), smoothstep(0.40, 0.76, u));
		fire_wake = mix(fire_wake, vec3(0.74, 0.14, 0.48), smoothstep(0.72, 1.0, u) * 0.55);

		col = mix(cool_wake, fire_wake, thermal_blend) * mix(1.0, 2.05, thermal_blend) * mix(0.42, 1.65, ribbons);
		float sheath = fres * 1.18 + pow(ndv, 1.55) * 0.30;
		alpha = lead_in * eroded_tail * pow(max(0.0, 1.0 - u), 0.72) * sheath * mix(0.32, 1.25, ribbons) * 0.76;
	}

	ALBEDO = col;
	ALPHA = clamp(alpha * intensity, 0.0, 0.96);
}
