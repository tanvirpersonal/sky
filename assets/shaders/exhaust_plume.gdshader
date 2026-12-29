shader_type spatial;
render_mode blend_add, depth_draw_never, cull_disabled, unshaded, fog_disabled;

// KSP2-Inspired Multi-Layer Volumetric Rocket Exhaust Plume Shader:
//   layer_mode = 0 : Inner incandescent core spindle (bright shock diamonds in atmo, tight white-cyan core in vac)
//   layer_mode = 1 : Mid feathered expansion fan (tucked in atmo, wide blue-lavender -> peach/amber rays in vac)
//   layer_mode = 2 : Outer gossamer vacuum halo (ultra-wide smoky rose-amber/indigo volumetric envelope in vac)

uniform vec4 core_color : source_color = vec4(0.92, 0.97, 1.0, 1.0);
uniform vec4 mid_color : source_color = vec4(0.54, 0.62, 1.0, 1.0);
uniform vec4 outer_color : source_color = vec4(1.0, 0.48, 0.24, 1.0);
uniform float throttle = 0.0;
uniform float vacuum_factor = 0.0;
uniform float layer_mode = 0.0;
uniform float plume_length = 4.2;
uniform float base_radius = 0.34;

varying float v_t;
varying float v_ang;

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
	float a = 0.5;
	for (int i = 0; i < 4; i++) {
		s += vnoise(p) * a;
		p = p * 2.13 + vec2(13.7, 7.1);
		a *= 0.5;
	}
	return s;
}

void vertex() {
	// Input mesh is a unit cylinder/cone along Y in [0, -1], radius 1.0 at unit cross-section
	float t = clamp(-VERTEX.y, 0.0, 1.0);
	v_t = t;
	v_ang = atan(VERTEX.z, VERTEX.x);

	float vac = clamp(vacuum_factor, 0.0, 1.0);
	float thr = clamp(throttle, 0.0, 1.0);
	float flicker = 1.0 + 0.035 * sin(TIME * 48.0 + t * 18.0) + 0.025 * cos(TIME * 79.0 + v_ang * 3.0);

	float len_scale = 1.0;
	float rad_scale = base_radius;

	if (layer_mode < 0.5) {
		// Layer 0: Inner core spindle
		len_scale = plume_length * (0.45 + 0.72 * thr) * mix(1.0, 0.88, vac);
		float atmo_shape = mix(1.0, 0.14, pow(t, 0.85)) * (1.0 + 0.12 * sin(t * 24.0 - TIME * 42.0));
		float vac_shape = mix(0.95, 2.05, pow(t, 0.78));
		rad_scale = base_radius * mix(atmo_shape, vac_shape, vac);
	} else if (layer_mode < 1.5) {
		// Layer 1: Mid feathered expansion fan (dramatic wide flare in vacuum!)
		len_scale = plume_length * (0.55 + 0.85 * thr) * mix(1.05, 1.85, vac);
		float atmo_shape = mix(1.05, 0.32, pow(t, 0.75));
		float vac_shape = mix(0.98, 5.20, pow(t, 0.74));
		rad_scale = base_radius * mix(atmo_shape, vac_shape, vac);
	} else {
		// Layer 2: Outer gossamer vacuum halo
		len_scale = plume_length * (0.65 + 0.90 * thr) * mix(1.10, 2.35, vac);
		float atmo_shape = mix(1.15, 0.55, pow(t, 0.7));
		float vac_shape = mix(1.05, 8.20, pow(t, 0.72));
		rad_scale = base_radius * mix(atmo_shape, vac_shape, vac);
	}

	VERTEX.x *= rad_scale * flicker;
	VERTEX.z *= rad_scale * flicker;
	VERTEX.y = -t * len_scale * (0.97 + 0.03 * flicker);
}

void fragment() {
	float t = clamp(v_t, 0.0, 1.0);
	float vac = clamp(vacuum_factor, 0.0, 1.0);
	float thr = clamp(throttle, 0.0, 1.0);
	float ndv = abs(dot(normalize(NORMAL), normalize(VIEW)));

	// Seamless cylindrical plasma coordinates (zero wrap seam!)
	float ca = cos(v_ang);
	float sa = sin(v_ang);
	float flow = TIME * mix(9.0, 14.0, thr);
	float streak_lo = fbm(vec2(ca * 5.2 + sa * 2.1, t * 2.2 - flow * 0.16));
	float streak_hi = fbm(vec2(sa * 13.5 - ca * 6.8 + 4.3, t * 4.8 - flow * 0.24));
	float fine_rays = pow(clamp(fbm(vec2(ca * 18.0 + sa * 12.0, t * 1.4 - flow * 0.12)) * 1.25, 0.0, 1.0), 1.6);
	float striations = mix(0.62, 1.42, streak_lo * 0.55 + streak_hi * 0.45) * (0.72 + 0.48 * fine_rays);

	// Crisp animated Mach shock diamonds in atmosphere
	float shock = (1.0 - vac * 0.92) * pow(max(0.0, sin(t * 28.0 - TIME * 56.0)), 5.0) * (1.0 - t * 0.88);

	// Radial/axial volumetric fade (no hard cone silhouette!)
	float throat_in = smoothstep(0.0, 0.045, t);
	vec3 col = vec3(0.0);
	float alpha = 0.0;

	if (layer_mode < 0.5) {
		// Layer 0: Inner incandescent core (crisp cyan-white throat -> electric blue-lavender)
		vec3 atmo_col = mix(outer_color.rgb, core_color.rgb, clamp(pow(ndv, 1.2) * (1.0 - t * 0.45) + shock * 0.85, 0.0, 1.0));
		vec3 vac_col = mix(mid_color.rgb, vec3(0.84, 0.92, 1.0), clamp(1.0 - smoothstep(0.0, 0.28, t), 0.0, 1.0));
		vac_col = mix(vac_col, outer_color.rgb * vec3(1.05, 0.80, 0.72), smoothstep(0.32, 0.82, t));
		col = mix(atmo_col, vac_col, vac) * (mix(2.0, 1.48, vac) + shock * 1.9) * mix(0.85, 1.15, streak_hi);
		float edge = pow(ndv, mix(1.4, 2.0, vac));
		float tail = pow(max(0.0, 1.0 - t), mix(1.25, 1.75, vac));
		alpha = throat_in * tail * edge * mix(0.88, 0.72, vac);
	} else if (layer_mode < 1.5) {
		// Mid feathered fan (signature blue-lavender -> peach/amber KSP2 vacuum plume!)
		vec3 atmo_col = mix(outer_color.rgb, core_color.rgb, (1.0 - t) * 0.55);
		vec3 vac_grad = mix(vec3(0.70, 0.82, 1.0), mid_color.rgb, smoothstep(0.03, 0.24, t));
		vac_grad = mix(vac_grad, outer_color.rgb, smoothstep(0.22, 0.58, t));
		vac_grad = mix(vac_grad, outer_color.rgb * vec3(0.66, 0.36, 0.34), smoothstep(0.58, 0.95, t));
		col = mix(atmo_col, vac_grad, vac) * mix(0.92, 1.05, vac) * striations;
		float edge = pow(ndv, mix(2.1, 1.75, vac));
		float tail = pow(max(0.0, 1.0 - t), mix(1.9, 1.38, vac));
		float vac_boost = mix(0.28, 0.66, vac);
		alpha = throat_in * tail * edge * striations * vac_boost;
	} else {
		// Outer gossamer vacuum halo (only visible at high altitude / vacuum)
		vec3 halo_col = mix(mid_color.rgb * vec3(0.68, 0.74, 1.0), outer_color.rgb * vec3(0.84, 0.46, 0.40), smoothstep(0.18, 0.72, t));
		halo_col = mix(halo_col, vec3(0.28, 0.20, 0.36), smoothstep(0.68, 1.0, t));
		col = halo_col * 0.60 * striations;
		float edge = pow(ndv, 1.9);
		float tail = pow(max(0.0, 1.0 - t), 1.45);
		float vac_mask = smoothstep(0.18, 0.85, vac);
		alpha = throat_in * tail * edge * striations * 0.34 * vac_mask;
	}

	float thr_fade = clamp(thr * 1.45, 0.0, 1.0);
	ALBEDO = col;
	ALPHA = clamp(alpha * thr_fade, 0.0, 0.95);
}
