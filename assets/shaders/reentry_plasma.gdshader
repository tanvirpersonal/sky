shader_type spatial;
render_mode blend_add, depth_draw_never, cull_disabled, unshaded, fog_disabled, shadows_disabled;

// Dynamic hypersonic bow-shock reentry plasma & transonic Mach condensation cone!
// Blends smoothly from frosty white vapor cone (Mach 0.9-1.4) to incandescent orange-white
// ionized shock plasma with streaming turbulent flame ribbons (Mach 2.5+).

uniform float intensity = 0.0;      // 0..1 overall FX strength
uniform float thermal_blend = 0.0;  // 0 = Mach vapor cone, 1 = blazing reentry plasma
uniform float time_s = 0.0;

varying vec3 v_local;
varying vec3 v_normal;

float hash21(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(
		mix(hash21(i), hash21(i + vec2(1.0, 0.0)), f.x),
		mix(hash21(i + vec2(0.0, 1.0)), hash21(i + vec2(1.0, 1.0)), f.x),
		f.y
	);
}

void vertex() {
	v_local = VERTEX;
	v_normal = NORMAL;
}

void fragment() {
	// Cone extends from +Y (leading stagnation shock tip) down to -Y (trailing plasma wake)
	float h01 = clamp((v_local.y + 2.2) / 4.4, 0.0, 1.0); // 1 at leading bow shock, 0 at tail
	float ang = atan(v_local.z, v_local.x);
	float flow = time_s * mix(6.0, 16.0, thermal_blend);

	// Streaming ionized plasma ribbons racing backward from the bow shock
	float n1 = vnoise(vec2(ang * 5.0, h01 * 5.0 + flow));
	float n2 = vnoise(vec2(ang * 13.0 + 3.1, h01 * 11.0 + flow * 1.4));
	float streak = 0.55 + 0.65 * (n1 * 0.6 + n2 * 0.4);

	// Soft edge Fresnel + strong leading bow-shock stagnation cap + tapering wake
	float fres = pow(1.0 - abs(dot(normalize(NORMAL), VIEW)), 1.35);
	float bow = pow(h01, 1.8) * 1.4;
	float wake = smoothstep(0.0, 0.25, h01) * (1.0 - smoothstep(0.92, 1.0, h01));
	float mask = clamp((bow * 0.65 + fres * 0.75) * wake * streak, 0.0, 1.0);

	// Color gradient: Mach vapor (cool misty white) vs Reentry Plasma (white-hot tip -> amber -> crimson tail)
	vec3 vapor_col = vec3(0.84, 0.93, 1.0);
	vec3 plasma_col = mix(
		vec3(0.95, 0.16, 0.03),
		mix(vec3(1.0, 0.52, 0.10), vec3(1.0, 0.94, 0.76), smoothstep(0.55, 0.95, h01)),
		smoothstep(0.15, 0.72, h01)
	);
	vec3 col = mix(vapor_col, plasma_col, thermal_blend) * (1.2 + 1.4 * thermal_blend * bow);

	ALBEDO = col;
	ALPHA = clamp(mask * intensity * mix(0.45, 0.85, thermal_blend), 0.0, 0.92);
}
