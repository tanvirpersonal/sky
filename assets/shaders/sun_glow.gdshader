shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;

// The glare around the sun as a camera in space sees it: a white-hot centre,
// a smooth warm halo, with no drawn rays. Drawn on a quad that faces the viewer.
uniform float disc = 0.143; // the sun's radius as a fraction of the quad's half width

void vertex() {
	float s = length(MODEL_MATRIX[0].xyz);
	MODELVIEW_MATRIX = VIEW_MATRIX * mat4(INV_VIEW_MATRIX[0] * s, INV_VIEW_MATRIX[1] * s,
			INV_VIEW_MATRIX[2] * s, MODEL_MATRIX[3]);
}

void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float d = length(p);
	float out_d = max(d - disc, 0.0);
	float inner = exp(-out_d / (disc * 0.3));
	float halo = pow(disc / max(d, disc), 1.9);
	vec3 col = vec3(1.0, 0.96, 0.88) * inner * 1.25
			+ vec3(1.0, 0.80, 0.55) * halo * 0.42
			+ vec3(1.0, 0.82, 0.60) * exp(-d * 6.0) * 0.34;
	ALBEDO = col * (1.0 - smoothstep(0.3, 1.0, d));
}
