shader_type spatial;
render_mode unshaded, blend_add, cull_front, depth_draw_never;

// Soft halo of air just outside a planet on the map (drawn on a slightly bigger sphere).
uniform vec3 sun_dir = vec3(1.0, 0.0, 0.0);
uniform vec4 air_color : source_color = vec4(0.35, 0.65, 1.0, 1.0);

varying vec3 dir;

void vertex() {
	dir = normalize(VERTEX);
}

void fragment() {
	// seen from the inside: strongest right behind the planet's edge, gone at the outer edge
	float a = pow(clamp(abs(dot(NORMAL, VIEW)) * 2.6, 0.0, 1.0), 2.0);
	float day = smoothstep(-0.25, 0.5, dot(normalize(dir), normalize(sun_dir)));
	ALBEDO = air_color.rgb * a * day * 0.8;
}
