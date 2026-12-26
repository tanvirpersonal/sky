shader_type spatial;
render_mode blend_add, depth_draw_never, cull_front, unshaded;

uniform vec4 atmo_color : source_color = vec4(0.34, 0.68, 1.0, 1.0);
uniform vec3 sun_dir = vec3(1.0, 0.2, 0.0);
uniform float intensity = 1.35;
uniform float power = 3.2;

void fragment() {
	vec3 n = normalize(NORMAL);
	// Front-culled sphere shell: normal faces inward, flip for view Fresnel
	vec3 view_dir = normalize(VIEW);
	float rim = clamp(1.0 - abs(dot(n, view_dir)), 0.0, 1.0);
	float glow = pow(rim, power);
	vec3 world_n = normalize((INV_VIEW_MATRIX * vec4(-n, 0.0)).xyz);
	float sun_lit = smoothstep(-0.35, 0.45, dot(world_n, normalize(sun_dir)));
	float alpha = glow * (0.22 + 0.78 * sun_lit) * intensity;
	ALBEDO = atmo_color.rgb * (0.7 + 0.6 * glow);
	ALPHA = clamp(alpha, 0.0, 0.92);
}
