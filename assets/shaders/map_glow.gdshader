shader_type spatial;
render_mode unshaded, blend_add, cull_front, depth_draw_never;

// Soft halo of air just outside a planet on the map (scaled proportionally to real atmosphere density & thickness).
uniform vec3 sun_dir = vec3(1.0, 0.0, 0.0);
uniform vec4 air_color : source_color = vec4(0.35, 0.65, 1.0, 1.0);
uniform float air_density = 1.0;

varying vec3 dir;

void vertex() {
	dir = normalize(VERTEX);
}

void fragment() {
	// seen from the inside: strongest right behind the planet's edge, gone at the outer edge
	float falloff = mix(2.8, 1.65, clamp(air_density * 0.5, 0.0, 1.0));
	float a = pow(clamp(abs(dot(NORMAL, VIEW)) * 2.6, 0.0, 1.0), falloff);
	float day = smoothstep(-0.25, 0.5, dot(normalize(dir), normalize(sun_dir)));
	float gain = clamp(pow(max(air_density, 0.1), 0.55), 0.32, 1.35);
	ALBEDO = air_color.rgb * a * day * 0.82 * gain;
}
