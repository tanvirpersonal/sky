shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_back, shadows_disabled, fog_disabled;

// A sunbeam from a roof window: streaked by the window bars, brightest near the glass.
uniform vec4 beam_color : source_color = vec4(1.0, 0.9, 0.68, 1.0);
uniform float strength = 0.6;

void fragment() {
	float edge = pow(abs(dot(normalize(NORMAL), normalize(VIEW))), 2.0);
	float down = clamp(UV.y * 2.0, 0.0, 1.0); // 0 at the window, 1 at the floor
	float fall = mix(1.0, 0.55, smoothstep(0.0, 0.9, down));
	float a = UV.x * 6.28318;
	float streak = 0.72 + 0.18 * sin(a * 7.0 + TIME * 0.11) + 0.10 * sin(a * 17.0 - TIME * 0.07);
	float near = smoothstep(4.0, 14.0, length(VERTEX)); // never wash out the view
	ALBEDO = beam_color.rgb;
	ALPHA = edge * fall * streak * near * strength;
}
