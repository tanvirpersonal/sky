shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_front;

// Ultra-soft Fresnel-feathered volumetric stadium floodlight air-haze beam (zero hard cylinder edges!)
uniform vec4 beam_color : source_color = vec4(0.88, 0.94, 1.0, 1.0);
uniform float strength : hint_range(0.0, 0.5) = 0.08;
uniform float mist_speed = 0.16;

float hash21(vec2 p) {
	p = fract(p * vec2(127.1, 311.7));
	p += dot(p, p + 34.5);
	return fract(p.x * p.y);
}

float noise2(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(
		mix(hash21(i), hash21(i + vec2(1.0, 0.0)), f.x),
		mix(hash21(i + vec2(0.0, 1.0)), hash21(i + vec2(1.0, 1.0)), f.x),
		f.y
	);
}

void fragment() {
	// Because cull_front draws inner wall, NORMAL faces inward; abs(dot(N, V)) peaks at cylinder center & drops smoothly to 0 at edges!
	float ndv = abs(dot(normalize(NORMAL), normalize(VIEW)));
	float edge_soft = pow(clamp(ndv, 0.0, 1.0), 2.85);

	// Axial fade: UV.y = 0 at floodlight head -> UV.y = 1 at outer beam end
	float head_fade = smoothstep(0.0, 0.14, UV.y);
	float tail_fade = pow(clamp(1.0 - UV.y, 0.0, 1.0), 1.65);

	// Subtle drifting cryogenic coastal mist & dust currents inside the light beam
	float mist1 = noise2(vec2(UV.x * 5.0 + TIME * mist_speed * 0.4, UV.y * 3.5 - TIME * mist_speed));
	float mist2 = noise2(vec2(UV.x * 11.0 - TIME * mist_speed * 0.6, UV.y * 7.0 - TIME * mist_speed * 1.4));
	float mist = 0.72 + 0.28 * (mist1 * 0.65 + mist2 * 0.35);

	// Soft distance fade so camera never hits a sudden pop when orbiting close to floodlight head
	float cam_fade = smoothstep(3.0, 12.0, length(VERTEX));

	float intensity = strength * edge_soft * head_fade * tail_fade * mist * cam_fade;
	ALBEDO = beam_color.rgb * intensity;
	ALPHA = clamp(intensity, 0.0, 1.0);
}
