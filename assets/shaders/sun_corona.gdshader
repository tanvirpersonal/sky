shader_type spatial;
render_mode unshaded;

uniform vec4 tint : source_color = vec4(1.0);
uniform float tint_mix = 0.0; // 0 keeps the Sun's own colours
uniform sampler2D surface : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec4 limb_color : source_color = vec4(1.0, 0.72, 0.38, 1.0);
uniform float brightness = 2.4;

void fragment() {
	// slow boiling: the picture is nudged a little over time
	vec2 flow = vec2(sin(UV.y * 90.0 + TIME * 0.35), cos(UV.x * 140.0 + TIME * 0.3)) * 0.0012;
	vec3 col = texture(surface, UV + flow * sin(UV.y * PI)).rgb;
	float ndv = clamp(dot(normalize(NORMAL), normalize(VIEW)), 0.0, 1.0);
	// darker and redder toward the edge, as on the real Sun
	col = mix(col * limb_color.rgb, col, pow(ndv, 0.45));
	// too bright to look at: nearly white, with only a trace of the surface
	col = mix(col, vec3(1.0, 0.98, 0.95), 0.92 * pow(ndv, 0.15));
	float lum = dot(col, vec3(0.3, 0.6, 0.1));
	col = mix(col, tint.rgb * (0.35 + 1.3 * lum), tint_mix);
	ALBEDO = col * brightness;
}
