shader_type spatial;
render_mode unshaded;

uniform sampler2D surface : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec4 limb_color : source_color = vec4(0.85, 0.25, 0.02, 1.0);
uniform float brightness = 1.15;

void fragment() {
	// slow boiling: the picture is nudged a little over time
	vec2 flow = vec2(sin(UV.y * 90.0 + TIME * 0.35), cos(UV.x * 140.0 + TIME * 0.3)) * 0.0012;
	vec3 col = texture(surface, UV + flow * sin(UV.y * PI)).rgb;
	float ndv = clamp(dot(normalize(NORMAL), normalize(VIEW)), 0.0, 1.0);
	// darker and redder toward the edge, as on the real Sun
	col = mix(col * limb_color.rgb, col, pow(ndv, 0.45));
	ALBEDO = col * brightness;
}
