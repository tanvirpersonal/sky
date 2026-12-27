shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;

// The glare around the sun as a camera in space sees it: a white-hot centre,
// a warm halo, fine rays and a lens streak. Drawn on a quad that faces the viewer.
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
	float inner = exp(-out_d / (disc * 0.3));
	float halo = pow(disc / max(d, disc), 1.9);
	// fine uneven rays all round, and one soft streak across, as through a camera lens
	float fine = pow(abs(cos(a * 9.0 + 0.7)), 40.0) * (0.55 + 0.45 * sin(a * 5.0 + 2.0))
			+ pow(abs(cos(a * 14.0 + 2.1)), 70.0) * 0.6;
	float rays = fine * exp(-d * 3.6) * smoothstep(disc * 0.7, disc * 1.5, d);
	float streak = exp(-abs(p.y) / (disc * 0.16)) * exp(-abs(p.x) * 3.2);
	vec3 col = vec3(1.0, 0.95, 0.84) * inner * 1.25
			+ vec3(1.0, 0.74, 0.44) * halo * 0.42
			+ vec3(1.0, 0.80, 0.55) * exp(-d * 6.0) * 0.34
			+ vec3(1.0, 0.82, 0.56) * rays * 0.34
			+ vec3(1.0, 0.80, 0.55) * streak * 0.4;
	ALBEDO = col * (1.0 - smoothstep(0.55, 1.0, d));
}
