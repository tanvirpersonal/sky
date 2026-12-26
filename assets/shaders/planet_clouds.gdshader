shader_type spatial;
render_mode blend_mix, cull_disabled, depth_draw_never, shadows_disabled;

varying vec3 dir;
varying float eye_distance;

void vertex() {
	dir = normalize(VERTEX);
	eye_distance = length((MODELVIEW_MATRIX * vec4(VERTEX, 1.0)).xyz);
}

float hash(vec3 p) { return fract(sin(dot(p, vec3(127.1, 311.7, 74.7))) * 43758.5453); }
float noise(vec3 p) {
	vec3 i = floor(p); vec3 f = fract(p); f = f * f * (3.0 - 2.0 * f);
	return mix(mix(mix(hash(i), hash(i + vec3(1,0,0)), f.x), mix(hash(i + vec3(0,1,0)), hash(i + vec3(1,1,0)), f.x), f.y),
			mix(mix(hash(i + vec3(0,0,1)), hash(i + vec3(1,0,1)), f.x), mix(hash(i + vec3(0,1,1)), hash(i + vec3(1,1,1)), f.x), f.y), f.z);
}

void fragment() {
	vec3 p = dir * 7.0 + vec3(TIME * 0.002, 0.0, 0.0);
	p += vec3(noise(p * 1.7), noise(p * 1.7 + 4.0), noise(p * 1.7 + 9.0)) * 0.9; // swirls
	float n = noise(p) * 0.55 + noise(p * 2.6) * 0.28 + noise(p * 7.0) * 0.17;
	ALBEDO = vec3(0.95, 0.97, 1.0);
	ROUGHNESS = 1.0;
	ALPHA = smoothstep(0.5, 0.72, n) * 0.85 * smoothstep(300.0, 2500.0, eye_distance);
}
