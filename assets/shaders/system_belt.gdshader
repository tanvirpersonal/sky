shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled, unshaded, fog_disabled, shadows_disabled;

// System-wide protoplanetary debris belts (Inner Rocky Asteroid Belt & Outer Cold Ice / Kuiper Ring)
// Rendered as a shimmering annular dust & planetesimal ring in 3D Map View and deep space!

uniform float inner_radius = 100.0;
uniform float outer_radius = 160.0;
uniform vec3 belt_color : source_color = vec3(0.68, 0.56, 0.42);
uniform vec3 speck_color : source_color = vec3(0.95, 0.88, 0.78);
uniform float opacity = 0.28;
uniform float seed_val = 7.0;
uniform float spin_phase = 0.0;

varying vec3 v_local;

float hash21(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

float wnoise(vec2 q, float per) {
	vec2 i = floor(q);
	vec2 f = fract(q);
	f = f * f * (3.0 - 2.0 * f);
	float a = mod(i.x, per);
	float b = mod(i.x + 1.0, per);
	return mix(
		mix(hash21(vec2(a, i.y)), hash21(vec2(b, i.y)), f.x),
		mix(hash21(vec2(a, i.y + 1.0)), hash21(vec2(b, i.y + 1.0)), f.x),
		f.y
	);
}

void vertex() {
	v_local = VERTEX;
}

void fragment() {
	float r = length(v_local.xz);
	float t = (r - inner_radius) / max(outer_radius - inner_radius, 0.001);
	if (t < 0.0 || t > 1.0) {
		discard;
	}

	// Bell-shaped radial density distribution (Gaussian core + tapered wings)
	float bell = sin(t * PI);
	float profile = pow(max(bell, 0.0), 1.35);

	float ang = atan(v_local.z, v_local.x);
	float a01 = fract(ang / TAU + 0.5 + spin_phase);

	// Clumpy resonance sub-bands & zodiacal dust wisps
	float dust = 0.55 + 0.45 * wnoise(vec2(a01 * 24.0, t * 7.0 + seed_val), 24.0);
	float kirkwood = 0.65 + 0.35 * sin(t * 22.0 + seed_val * 3.1);
	// Fine glittering rocky/icy planetesimal grains
	float grain = pow(wnoise(vec2(a01 * 180.0, t * 34.0 + seed_val * 5.3), 180.0), 6.0);
	float grain2 = pow(wnoise(vec2(a01 * 96.0 + 0.3, t * 18.0 + seed_val * 2.7), 96.0), 5.0);

	float alpha = clamp(profile * (dust * kirkwood * opacity + (grain * 0.55 + grain2 * 0.30) * opacity * 2.4), 0.0, 0.85);
	if (alpha < 0.006) {
		discard;
	}

	vec3 col = mix(belt_color, speck_color, clamp((grain + grain2 * 0.6) * 2.2, 0.0, 1.0));
	ALBEDO = col;
	ALPHA = alpha;
}
