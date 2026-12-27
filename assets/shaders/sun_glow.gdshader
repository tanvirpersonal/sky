shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;

// The glare around the sun: a white-hot centre in a warm fog, soft beams that
// reach mostly up and down, and a hazy band of light across the middle.
// Drawn on a quad that faces the viewer.
uniform float disc = 0.143; // the sun's radius as a fraction of the quad's half width

void vertex() {
	float s = length(MODEL_MATRIX[0].xyz);
	MODELVIEW_MATRIX = VIEW_MATRIX * mat4(INV_VIEW_MATRIX[0] * s, INV_VIEW_MATRIX[1] * s,
			INV_VIEW_MATRIX[2] * s, MODEL_MATRIX[3]);
}

// one soft-edged beam; it widens as it goes, so it melts into the fog
float beam(float a, float d, float toward, float width, float fade) {
	float off = atan(sin(a - radians(toward)), cos(a - radians(toward)));
	return exp(-off * off / (width * width * 2.6)) * exp(-d * fade);
}

void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float d = length(p);
	float a = atan(p.y, p.x); // -90 degrees is up on screen
	float inner = exp(-max(d - disc, 0.0) / (disc * 0.45));
	float halo = pow(disc / max(d, disc), 1.9);

	float rays = beam(a, d, -90.0, 0.075, 2.4) + beam(a, d, -101.0, 0.040, 3.2) * 0.7
			+ beam(a, d, -78.0, 0.045, 3.4) * 0.65 + beam(a, d, -122.0, 0.060, 4.2) * 0.45
			+ beam(a, d, -55.0, 0.050, 4.6) * 0.4 + beam(a, d, 92.0, 0.060, 3.0) * 0.8
			+ beam(a, d, 62.0, 0.070, 2.8) * 0.75 + beam(a, d, 115.0, 0.050, 3.4) * 0.65
			+ beam(a, d, 138.0, 0.045, 4.4) * 0.45 + beam(a, d, 43.0, 0.040, 4.8) * 0.35;
	rays *= smoothstep(disc * 0.4, disc * 1.6, d);

	float across = p.y / max(disc * 0.7, 0.085); // never a thin line
	float band = exp(-across * across) * exp(-abs(p.x) * 2.6)
			+ exp(-abs(across) * 0.8) * exp(-abs(p.x) * 4.0) * 0.45;

	vec3 col = vec3(1.0, 0.96, 0.87) * inner * 1.2
			+ vec3(1.0, 0.77, 0.50) * halo * 0.36
			+ vec3(1.0, 0.79, 0.56) * exp(-d * 5.0) * 0.30
			+ vec3(1.0, 0.82, 0.60) * rays * 0.25
			+ vec3(1.0, 0.82, 0.58) * band * 0.26;
	ALBEDO = col * (1.0 - smoothstep(0.4, 1.0, d));
}
