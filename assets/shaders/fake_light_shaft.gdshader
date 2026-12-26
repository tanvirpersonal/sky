shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_back, shadows_disabled, fog_disabled;

// A lamp beam drawn as a soft see-through cone: the look of volumetric fog for almost nothing.
uniform vec4 beam_color : source_color = vec4(1.0, 0.94, 0.82, 1.0);
uniform float strength = 0.16;

void fragment() {
	float edge = pow(abs(dot(normalize(NORMAL), normalize(VIEW))), 2.5);
	float fall = 1.0 - smoothstep(0.2, 1.2, UV.y * 2.0);
	ALBEDO = beam_color.rgb;
	ALPHA = edge * fall * strength;
}
