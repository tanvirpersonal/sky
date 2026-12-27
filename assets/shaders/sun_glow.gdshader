shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;

// The glare around the sun as a camera in space sees it: a white-hot centre,
// a tight white halo and barely any rays. Drawn on a quad that faces the viewer.
uniform float disc = 0.143; // the sun's radius as a fraction of the quad's half width

void vertex() {
	float s = length(MODEL_MATRIX[0].xyz);
	MODELVIEW_MATRIX = VIEW_MATRIX * mat4(INV_VIEW_MATRIX[0] * s, INV_VIEW_MATRIX[1] * s,
			INV_VIEW_MATRIX[2] * s, MODEL_MATRIX[3]);
}

void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float d = length(p);
	float a = atan(p.y, p.x);
	float out_d = max(d - disc, 0.0);
	float inner = exp(-out_d / (disc * 0.22));
	float halo = pow(disc / max(d, disc), 2.6);
	float rays = pow(abs(cos(a * 3.0 + 0.4)), 80.0) * exp(-d * 6.0) * smoothstep(disc * 0.8, disc * 1.6, d);
	vec3 col = vec3(1.0, 0.99, 0.96) * inner * 1.2
			+ vec3(1.0, 0.95, 0.88) * halo * 0.28
			+ vec3(1.0, 0.97, 0.92) * rays * 0.08;
	ALBEDO = col * (1.0 - smoothstep(0.55, 1.0, d));
}
