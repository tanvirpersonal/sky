shader_type spatial;
render_mode blend_mix, cull_disabled, depth_draw_never, shadows_disabled, unshaded, fog_disabled;

uniform vec3 sun_dir = vec3(0.0, 1.0, 0.0);

varying vec3 dir;
varying vec3 world_dir;
varying vec3 world_pos;

void vertex() {
	dir = normalize(VERTEX);
	world_dir = normalize((MODEL_MATRIX * vec4(VERTEX, 0.0)).xyz);
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

float hash(vec3 p) { p = fract(p * 0.3183099 + 0.1); p *= 17.0; return fract(p.x * p.y * p.z * (p.x + p.y + p.z)); }
float noise(vec3 p) {
	vec3 i = floor(p); vec3 f = fract(p); f = f * f * (3.0 - 2.0 * f);
	return mix(mix(mix(hash(i), hash(i + vec3(1,0,0)), f.x), mix(hash(i + vec3(0,1,0)), hash(i + vec3(1,1,0)), f.x), f.y),
			mix(mix(hash(i + vec3(0,0,1)), hash(i + vec3(1,0,1)), f.x), mix(hash(i + vec3(0,1,1)), hash(i + vec3(1,1,1)), f.x), f.y), f.z);
}
float fbm(vec3 p) {
	float sum = 0.0;
	float amp = 0.5;
	for (int i = 0; i < 5; i++) {
		sum += noise(p) * amp;
		p *= 2.17;
		amp *= 0.5;
	}
	return sum;
}

void fragment() {
	vec3 p = dir * 9.0 + vec3(TIME * 0.0015, 0.0, 0.0);
	p += vec3(noise(p * 0.8), noise(p * 0.8 + 4.0), noise(p * 0.8 + 9.0)) * 1.6; // swirls
	float weather = smoothstep(0.35, 0.65, noise(dir * 3.0 + 2.0)); // some regions stay clear
	float cover = smoothstep(0.50, 0.70, fbm(p)) * weather;
	cover *= smoothstep(0.30, 0.75, fbm(dir * 90.0) + cover * 0.4); // broken puffy edges
	float sun = dot(world_dir, normalize(sun_dir));
	float day = smoothstep(-0.2, 0.3, sun);
	float dusk = exp(-pow(sun * 5.0, 2.0));
	vec3 colour = mix(vec3(0.97, 0.98, 1.0), vec3(0.68, 0.73, 0.82), smoothstep(0.35, 0.95, cover));
	ALBEDO = mix(colour, vec3(1.0, 0.6, 0.35), dusk * 0.6) * (0.05 + 0.95 * day);
	// fade out close by and when seen edge-on, so no hard band sits on the horizon
	vec3 to_eye = CAMERA_POSITION_WORLD - world_pos;
	float edge = smoothstep(0.02, 0.22, abs(dot(normalize(to_eye), world_dir)));
	ALPHA = cover * 0.9 * edge * smoothstep(250.0, 1800.0, length(to_eye));
}
