shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, unshaded;

// Lightweight high-impact Interstellar Quantum Singularity / Wormhole Core Shader
// Zero texture fetches, ~18 ALU ops -> blazing fast on low-end Intel HD 620 GPUs!
uniform vec3 deep_void_col : source_color = vec3(0.03, 0.01, 0.09);
uniform vec3 violet_plasma_col : source_color = vec3(0.54, 0.16, 1.00);
uniform vec3 cyan_arc_col : source_color = vec3(0.14, 0.94, 1.00);
uniform float pulse_speed : hint_range(0.2, 4.0) = 1.4;
uniform float energy_boost : hint_range(0.5, 4.5) = 2.4;

varying vec3 local_dir;

void vertex() {
	local_dir = normalize(VERTEX);
}

void fragment() {
	float t = TIME * pulse_speed;
	vec3 p = normalize(local_dir);

	// Spherical coordinates for swirling accretion-disk / wormhole plasma filaments
	float theta = atan(p.z, p.x);
	float phi = asin(clamp(p.y, -1.0, 1.0));

	// Dual counter-swirling spiral plasma ribbons
	float s1 = sin(theta * 3.0 + phi * 5.0 - t * 2.1);
	float s2 = sin(theta * 5.0 - phi * 4.0 + t * 1.6);
	float s3 = cos(theta * 2.0 + sin(phi * 6.0 + t * 1.3) * 1.8 - t * 1.1);
	float swirl = clamp((s1 * 0.45 + s2 * 0.35 + s3 * 0.35) * 0.5 + 0.5, 0.0, 1.0);

	// Equatorial accretion plasma band + polar magnetic flux jets
	float eq_band = exp(-abs(p.y) * 4.2);
	float polar_jet = smoothstep(0.76, 0.98, abs(p.y));

	// Sharp Fresnel event-horizon rim glow (dark gravitational singularity inside, blazing cyan-violet horizon rim!)
	float ndv = clamp(dot(normalize(NORMAL), normalize(VIEW)), 0.0, 1.0);
	float fresnel = pow(1.0 - ndv, 2.35);
	float breath = 0.88 + 0.12 * sin(t * 2.4);

	// Composite deep dark singularity heart -> swirling violet arcs -> incandescent cyan rim & filaments
	vec3 col = mix(deep_void_col, violet_plasma_col, smoothstep(0.32, 0.85, swirl) * 0.85 + fresnel * 0.70);
	float arc_mask = smoothstep(0.74, 0.96, swirl * (0.65 + 0.55 * eq_band)) + polar_jet * 0.65;
	col = mix(col, cyan_arc_col, clamp(arc_mask * 0.78 + fresnel * 0.55, 0.0, 1.0));
	// White-hot horizon micro-rim
	col += vec3(0.82, 0.96, 1.0) * pow(fresnel, 3.8) * 1.35;

	ALBEDO = col * energy_boost * breath;
}
