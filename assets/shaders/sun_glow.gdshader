shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;

// The glare around the sun as a camera in space sees it: a white-hot centre,
// a soft warm halo and a few faint rays. Drawn on a quad that faces the viewer.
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
	float inner = exp(-out_d / (disc * 0.35));
	float halo = pow(disc / max(d, disc), 2.0);
	float rays = pow(abs(cos(a * 3.0 + 0.4)), 60.0) + 0.5 * pow(abs(cos(a * 7.0 + 1.3)), 40.0);
	rays *= exp(-d * 4.0) * smoothstep(disc * 0.8, disc * 1.6, d);
	vec3 col = vec3(1.0, 0.96, 0.88) * inner * 1.3
			+ vec3(1.0, 0.80, 0.50) * halo * 0.45
			+ vec3(1.0, 0.90, 0.72) * rays * 0.18;
	ALBEDO = col * (1.0 - smoothstep(0.55, 1.0, d));
}
