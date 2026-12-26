shader_type spatial;
render_mode unshaded;

uniform vec4 core_color : source_color = vec4(1.0, 0.96, 0.78, 1.0);
uniform vec4 limb_color : source_color = vec4(1.0, 0.52, 0.10, 1.0);

void fragment() {
	float ndv = clamp(dot(normalize(NORMAL), normalize(VIEW)), 0.0, 1.0);
	float pulse = 0.5 + 0.5 * sin(TIME * 1.4 + VERTEX.x * 0.001 + VERTEX.y * 0.001);
	vec3 col = mix(limb_color.rgb, core_color.rgb, pow(ndv, 0.55));
	ALBEDO = col * (1.85 + 0.2 * pulse);
}
