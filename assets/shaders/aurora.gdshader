shader_type spatial;
render_mode blend_add, cull_disabled, depth_draw_never, shadows_disabled, unshaded, fog_disabled;

// A curtain of light hanging in a ring round a magnetic pole. UV.x goes round the ring, UV.y from
// the lower edge (0) to the top (1).
uniform vec3 sun_dir = vec3(1.0, 0.0, 0.0);
uniform float strength = 1.0;
uniform float seed = 0.0;

varying vec3 out_dir;

float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
// repeats after "wrap" cells along x, so the ring has no join
float noise(vec2 p, float wrap) {
	vec2 i = floor(p); vec2 f = fract(p); f = f * f * (3.0 - 2.0 * f);
	float x0 = mod(i.x, wrap); float x1 = mod(i.x + 1.0, wrap);
	return mix(mix(hash(vec2(x0, i.y)), hash(vec2(x1, i.y)), f.x),
			mix(hash(vec2(x0, i.y + 1.0)), hash(vec2(x1, i.y + 1.0)), f.x), f.y);
}

void vertex() {
	out_dir = normalize((MODEL_MATRIX * vec4(VERTEX, 0.0)).xyz);
}

void fragment() {
	float u = UV.x;
	float h = UV.y;
	float t = TIME * 0.12 + seed;
	float folds = noise(vec2(u * 24.0 + t, seed), 24.0);
	float rays = noise(vec2(u * 190.0 + folds * 6.0 - t * 2.0, t), 190.0);
	float patches = smoothstep(0.2, 0.75, noise(vec2(u * 7.0 - t * 0.4, seed + t * 0.3), 7.0));
	// bright sharp lower edge, long soft streaks upward
	float reach = 0.35 + 0.65 * folds;
	float body = smoothstep(0.0, 0.09, h) * pow(clamp(1.0 - h / reach, 0.0, 1.0), 1.4);
	float glow = body * (0.25 + 1.1 * rays * rays) * (0.2 + 0.8 * patches);
	vec3 colour = mix(vec3(0.12, 1.0, 0.45), vec3(0.55, 0.18, 0.85), smoothstep(0.18, 0.75, h));
	// drowned by daylight, clear over the dark half
	float night = mix(1.0, 0.22, smoothstep(-0.2, 0.35, dot(out_dir, normalize(sun_dir))));
	ALBEDO = colour * glow * night * strength;
	ALPHA = 1.0;
}
