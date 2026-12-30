shader_type spatial;
render_mode blend_add, depth_draw_never, cull_disabled, unshaded, fog_disabled, shadows_disabled;

// Cinematic Multi-Layer Volumetric Rocket Engine Fire & Vacuum Expansion Plume Shader:
//   - Sea-Level / Atmosphere: Blinding white-gold throat -> pulsing supersonic Mach shock diamonds ->
//     roaring turbulent solar-amber & molten-orange billowing fire tongues with 3D vertex flame flutter!
//   - High-Altitude / Vacuum: Smoothly expands into wide ethereal cyan-white -> violet-blue -> peach-amber bell!
//   layer_mode = 0 : Inner incandescent combustion core & Mach shock diamonds
//   layer_mode = 1 : Mid roaring turbulent fire envelope (atmo) / feathered expansion fan (vac)
//   layer_mode = 2 : Outer billowing afterburner flame halo & golden tail glow

uniform vec4 core_color : source_color = vec4(1.0, 0.98, 0.88, 1.0);
uniform vec4 mid_color : source_color = vec4(1.0, 0.62, 0.16, 1.0);
uniform vec4 outer_color : source_color = vec4(1.0, 0.28, 0.04, 1.0);
uniform vec4 vac_core_color : source_color = vec4(0.86, 0.95, 1.0, 1.0);
uniform vec4 vac_mid_color : source_color = vec4(0.46, 0.56, 1.0, 1.0);
uniform vec4 vac_outer_color : source_color = vec4(1.0, 0.46, 0.26, 1.0);
uniform float throttle = 0.0;
uniform float vacuum_factor = 0.0;
uniform float layer_mode = 0.0;
uniform float plume_length = 8.4;
uniform float base_radius = 0.40;
uniform float is_srb_f = 0.0;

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
	float a = 0.52;
	mat2 rot = mat2(vec2(0.80, -0.60), vec2(0.60, 0.80));
	for (int i = 0; i < 4; i++) {
		s += vnoise(p) * a;
		p = rot * p * 2.08 + vec2(11.3, 6.7);
		a *= 0.49;
	}
	return s;
}

void vertex() {
	// Unit cylinder along Y in [0, -1], unit radius 1.0
	float t = clamp(-VERTEX.y, 0.0, 1.0);
	v_t = t;
	v_ang = atan(VERTEX.z, VERTEX.x);

	float vac = clamp(vacuum_factor, 0.0, 1.0);
	float thr = clamp(throttle, 0.0, 1.0);
	float atmo_k = 1.0 - vac;

	// High-velocity combustion roar oscillation + supersonic shock pinch + turbulent 3D tail billow!
	float shock_pinch = 1.0 + 0.16 * atmo_k * sin(t * 32.0 - TIME * 58.0) * (1.0 - t * 0.72);
	float radial_turb = 1.0 + (0.08 * sin(TIME * 42.0 + t * 14.0 + v_ang * 2.0)
			+ 0.05 * cos(TIME * 71.0 - t * 22.0 + v_ang * 3.0)) * (0.25 + 0.75 * t);

	float len_scale = 1.0;
	float rad_scale = base_radius;

	if (layer_mode < 0.5) {
		// Layer 0: Blinding supersonic combustion core + Mach diamond pinch column
		len_scale = plume_length * (0.45 + 0.72 * thr) * mix(1.0, 0.65, vac);
		float atmo_shape = mix(1.05, 0.42, pow(t, 0.90)) * shock_pinch;
		float vac_shape = mix(0.95, 2.25, pow(t, 0.78));
		rad_scale = base_radius * mix(atmo_shape, vac_shape, vac);
	} else if (layer_mode < 1.5) {
		// Layer 1: Muscular billowing roaring fire body (thickens subtly as exhaust entrains ambient air!)
		len_scale = plume_length * (0.55 + 0.88 * thr) * mix(1.18, 1.65, vac);
		float atmo_shape = mix(1.12, 1.65, pow(t, 0.65)) * mix(1.0, 0.52, pow(t, 2.2));
		float vac_shape = mix(1.00, 5.40, pow(t, 0.74));
		rad_scale = base_radius * mix(atmo_shape, vac_shape, vac);
	} else {
		// Layer 2: Wide glowing turbulent afterburner aura (atmo) -> gossamer vacuum halo (space)
		len_scale = plume_length * (0.62 + 0.96 * thr) * mix(1.32, 2.10, vac);
		float atmo_shape = mix(1.25, 2.45, pow(t, 0.62)) * mix(1.0, 0.65, pow(t, 2.4));
		float vac_shape = mix(1.08, 8.20, pow(t, 0.72));
		rad_scale = base_radius * mix(atmo_shape, vac_shape, vac);
	}

	// Organic supersonic tail whip/flutter in X/Z so fire visibly roars & dances instead of a rigid cone!
	float sway_amp = base_radius * 0.42 * pow(t, 1.65) * atmo_k * (0.35 + 0.65 * thr);
	float sway_x = sin(TIME * 26.0 - t * 11.5) * sway_amp + cos(TIME * 43.0 - t * 19.0) * sway_amp * 0.45;
	float sway_z = cos(TIME * 29.0 - t * 12.8) * sway_amp + sin(TIME * 39.0 - t * 17.5) * sway_amp * 0.45;

	VERTEX.x = VERTEX.x * rad_scale * radial_turb + sway_x;
	VERTEX.z = VERTEX.z * rad_scale * radial_turb + sway_z;
	VERTEX.y = -t * len_scale * (0.96 + 0.04 * sin(TIME * 54.0 + v_ang));
}

void fragment() {
	float t = clamp(v_t, 0.0, 1.0);
	float vac = clamp(vacuum_factor, 0.0, 1.0);
	float thr = clamp(throttle, 0.0, 1.0);
	float ndv = abs(dot(normalize(NORMAL), normalize(VIEW)));

	// Seamless 2D domain-warped turbulent fire coordinates using cos/sin (ZERO wrap seam!)
	float ca = cos(v_ang);
	float sa = sin(v_ang);
	float flow = TIME * mix(13.0, 21.0, thr);
	vec2 p_base = vec2(ca * 2.6 + sa * 1.4, t * 3.2 - flow * 0.22);
	float warp = fbm(p_base * 1.35 + vec2(3.1, -flow * 0.14));
	float flame_lo = fbm(p_base * 1.25 + vec2(warp * 1.15, -flow * 0.18));
	float flame_hi = fbm(vec2(sa * 6.4 - ca * 4.2 + warp * 1.6, t * 6.2 - flow * 0.34));
	float fire_turb = clamp(flame_lo * 0.58 + flame_hi * 0.42, 0.0, 1.0);
	float licks = smoothstep(0.24, 0.82, fire_turb);

	// 5 crisp supersonic Mach shock diamonds oscillating in the upper-mid core!
	float shock_wave = pow(max(0.0, sin(t * 34.0 - TIME * 64.0)), 5.5);
	float shock = (1.0 - vac * 0.90) * shock_wave * smoothstep(0.01, 0.08, t) * (1.0 - smoothstep(0.32, 0.72, t));

	float throat_in = smoothstep(0.0, 0.032, t);
	vec3 col = vec3(0.0);
	float alpha = 0.0;

	if (layer_mode < 0.5) {
		// Layer 0: Blinding incandescent white-gold supersonic core + crisp readable Mach shock diamonds!
		vec3 atmo_c = mix(mid_color.rgb, core_color.rgb, clamp(pow(ndv, 1.15) * (1.0 - t * 0.62) + shock * 0.95, 0.0, 1.0));
		atmo_c = mix(atmo_c, outer_color.rgb, smoothstep(0.45, 0.95, t) * (0.55 + 0.45 * (1.0 - licks)));
		vec3 vac_c = mix(vac_mid_color.rgb, vac_core_color.rgb, clamp(1.0 - smoothstep(0.0, 0.32, t), 0.0, 1.0));
		vac_c = mix(vac_c, vac_outer_color.rgb, smoothstep(0.35, 0.85, t));

		col = mix(atmo_c, vac_c, vac) * (mix(1.85, 1.55, vac) + shock * 2.15) * mix(0.84, 1.18, fire_turb);
		float edge = pow(ndv, mix(1.35, 1.9, vac));
		float tail = pow(max(0.0, 1.0 - t), mix(1.05, 1.65, vac));
		alpha = throat_in * tail * edge * mix(0.92, 0.76, vac);
	} else if (layer_mode < 1.5) {
		// Layer 1: Roaring golden-orange turbulent flame envelope (atmo) -> KSP2 lavender-peach vacuum fan!
		vec3 atmo_c = mix(core_color.rgb * vec3(1.0, 0.86, 0.52), mid_color.rgb, smoothstep(0.02, 0.28, t));
		atmo_c = mix(atmo_c, outer_color.rgb, smoothstep(0.28, 0.72, t));
		atmo_c = mix(atmo_c, vec3(0.62, 0.16, 0.03), smoothstep(0.70, 1.0, t));
		atmo_c = mix(atmo_c, vec3(1.0, 0.80, 0.36), is_srb_f * (1.0 - t) * 0.30);

		vec3 vac_c = mix(vac_core_color.rgb, vac_mid_color.rgb, smoothstep(0.03, 0.25, t));
		vac_c = mix(vac_c, vac_outer_color.rgb, smoothstep(0.24, 0.60, t));
		vac_c = mix(vac_c, vac_outer_color.rgb * vec3(0.62, 0.34, 0.34), smoothstep(0.60, 0.96, t));

		float striations = mix(0.42, 1.52, licks);
		col = mix(atmo_c, vac_c, vac) * mix(1.35, 1.10, vac) * striations;
		float edge = pow(ndv, mix(1.85, 1.75, vac));
		float eroded_tail = smoothstep(0.0, 0.55, (1.0 - t) + (fire_turb - 0.5) * 0.42);
		alpha = throat_in * eroded_tail * pow(max(0.0, 1.0 - t), 0.75) * edge * mix(0.64, 0.62, vac) * mix(0.55, 1.25, licks);
	} else {
		// Layer 2: Wide glowing turbulent amber afterburner aura (atmo) -> ethereal rose/indigo vacuum envelope!
		vec3 atmo_aura = mix(mid_color.rgb * 0.95, outer_color.rgb * 0.88, smoothstep(0.12, 0.62, t));
		atmo_aura = mix(atmo_aura, vec3(0.42, 0.16, 0.06), smoothstep(0.60, 1.0, t));
		vec3 vac_halo = mix(vac_mid_color.rgb * vec3(0.68, 0.74, 1.0), vac_outer_color.rgb * vec3(0.84, 0.46, 0.40), smoothstep(0.18, 0.72, t));
		vac_halo = mix(vac_halo, vec3(0.28, 0.20, 0.36), smoothstep(0.68, 1.0, t));

		float striations = mix(0.35, 1.45, licks);
		col = mix(atmo_aura * 0.85, vac_halo * 0.62, vac) * striations;
		float edge = pow(ndv, 1.85);
		float tail = pow(max(0.0, 1.0 - t), 1.15) * smoothstep(0.0, 0.45, (1.0 - t) + (fire_turb - 0.5) * 0.45);
		alpha = throat_in * tail * edge * mix(0.36, 0.34, vac) * mix(0.45, 1.2, licks);
	}

	float thr_fade = clamp(thr * 1.45, 0.0, 1.0);
	ALBEDO = col;
	ALPHA = clamp(alpha * thr_fade, 0.0, 0.96);
}
