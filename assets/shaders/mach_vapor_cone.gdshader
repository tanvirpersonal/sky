shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled, unshaded, fog_disabled, shadows_disabled;

// Prandtl-Glauert Transonic Air-Resistance Mach Condensation Vapor Cone ("Batas er Badha")!
// Wraps smoothly around the rocket's fairing shoulder & waist during Max-Q / transonic punch-through (Mach 0.75..1.9),
// with seamless cylindrical turbulent mist wisps, soft Fresnel volume feathering, and warm engine/sunlight scatter!

uniform float intensity : hint_range(0.0, 1.0) = 0.0;
uniform float time_s = 0.0;
uniform vec3 sun_tint : source_color = vec3(0.95, 0.97, 1.0);
uniform vec3 engine_warmth : source_color = vec3(1.0, 0.78, 0.52);
uniform float engine_glow = 0.35;

varying float v_u; // 0 = leading shock lip, 1 = trailing mist skirt
varying float v_ang;

float hash21(vec2 p) {
	p = fract(p * vec2(127.1, 311.7));
	p += dot(p, p + 34.5);
	return fract(p.x * p.y);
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

float fbm(vec2 p) {
	float s = 0.0;
	float a = 0.52;
	mat2 rot = mat2(vec2(0.80, -0.60), vec2(0.60, 0.80));
	for (int i = 0; i < 4; i++) {
		s += vnoise(p) * a;
		p = rot * p * 2.04 + vec2(7.3, 4.1);
		a *= 0.48;
	}
	return s;
}

void vertex() {
	// UV.y = 0 at leading shock collar (+Y), UV.y = 1 at trailing vapor skirt (-Y)
	v_u = clamp(UV.y, 0.0, 1.0);
	v_ang = atan(VERTEX.z, VERTEX.x);

	// Transonic aerodynamic buffet micro-flutter along the trailing vapor edge
	float flutter = (sin(time_s * 34.0 + v_ang * 3.0 + v_u * 8.0) * 0.055
			+ cos(time_s * 51.0 - v_ang * 5.0 + v_u * 12.0) * 0.035) * pow(v_u, 1.2);
	VERTEX.x *= 1.0 + flutter;
	VERTEX.z *= 1.0 + flutter;
}

void fragment() {
	float u = clamp(v_u, 0.0, 1.0);
	float ca = cos(v_ang);
	float sa = sin(v_ang);
	float flow = time_s * 7.8;

	// Seamless swirling condensation cloud turbulence racing backward from the Mach shock wave
	float n1 = fbm(vec2(ca * 2.4 + sa * 1.1, u * 3.6 - flow * 0.35));
	float n2 = fbm(vec2(sa * 5.6 - ca * 3.2 + 2.7, u * 7.4 - flow * 0.62));
	float cloud = clamp(n1 * 0.62 + n2 * 0.38, 0.0, 1.0);

	// Soft fluffy cloud condensation cone: ragged noisy leading & trailing mist edges (zero sharp plastic cone!)
	float lead_in = smoothstep(0.0, 0.28, u + (cloud - 0.5) * 0.24);
	float trail_out = smoothstep(1.0, 0.20, u + (cloud - 0.5) * 0.48);
	float ndv = abs(dot(normalize(NORMAL), normalize(VIEW)));
	// Soft fluffy 3D cloud rim fade (dissolves gently at silhouette edges like real condensed water vapor!)
	float vol_edge = pow(smoothstep(0.02, 0.64, ndv), 1.35);

	float density = lead_in * trail_out * vol_edge * smoothstep(0.24, 0.76, cloud + (1.0 - u) * 0.24);

	// Bright silver-white condensation cloud w/ subtle golden back-scatter from roaring engines below!
	vec3 base_mist = mix(vec3(0.76, 0.84, 0.94), sun_tint * 1.06, 0.45 + 0.55 * cloud);
	vec3 warm_back = engine_warmth * engine_glow * smoothstep(0.25, 0.95, u) * 0.48;

	ALBEDO = base_mist + warm_back;
	ALPHA = clamp(density * intensity * 0.82, 0.0, 0.84);
}
