shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;

// Cinematic Volumetric Sunlight Shaft pouring diagonally from high clerestory windows into dark hangar air.
// Subtle window-mullion light-bar streaks, soft silhouette Fresnel falloff & smooth camera-proximity fade.
uniform vec4 beam_color : source_color = vec4(1.0, 0.88, 0.66, 1.0);
uniform float strength : hint_range(0.0, 1.0) = 0.105;

void fragment() {
	float ndv = abs(dot(normalize(NORMAL), normalize(VIEW)));
	float edge = pow(ndv, 2.35);
	// UV.y = 0 at top clerestory window, 1 at floor impact
	float top_soft = smoothstep(0.0, 0.08, UV.y);
	float bot_soft = 1.0 - smoothstep(0.76, 1.0, UV.y);
	float fall = mix(1.0, 0.32, smoothstep(0.0, 0.95, UV.y)) * top_soft * bot_soft;
	// Subtle mullions & slow air-current shimmer inside shaft
	float a = UV.x * 6.2831853;
	float streak = 0.68 + 0.20 * sin(a * 6.0 + TIME * 0.06) + 0.12 * sin(a * 14.0 - TIME * 0.04);
	// Softly fade if camera flies right inside beam so rocket assembly never washes out!
	float near = smoothstep(6.0, 22.0, length(VERTEX));
	ALBEDO = beam_color.rgb;
	ALPHA = edge * fall * streak * near * strength;
}
