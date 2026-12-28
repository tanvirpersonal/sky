shader_type spatial;
render_mode blend_add, cull_disabled, depth_draw_never, shadows_disabled, unshaded, fog_disabled;

// A soft glowing cloud of light round both magnetic poles. The mesh is a sphere just outside the
// glow; each pixel walks along its line of sight through the layer and adds up the light.
// The poles lie on the node's own Y axis.
uniform vec3 sun_dir = vec3(1.0, 0.0, 0.0);
uniform float planet_radius = 12000.0;
uniform float strength = 1.0;

varying vec3 point;
varying vec3 eye;

void vertex() {
	point = VERTEX / planet_radius;
	eye = (inverse(MODEL_MATRIX) * vec4(CAMERA_POSITION_WORLD, 1.0)).xyz / planet_radius;
}

float hash(vec3 p) { p = fract(p * 0.3183099 + 0.1); p *= 17.0; return fract(p.x * p.y * p.z * (p.x + p.y + p.z)); }
float noise(vec3 p) {
	vec3 i = floor(p); vec3 f = fract(p); f = f * f * (3.0 - 2.0 * f);
	return mix(mix(mix(hash(i), hash(i + vec3(1,0,0)), f.x), mix(hash(i + vec3(0,1,0)), hash(i + vec3(1,1,0)), f.x), f.y),
			mix(mix(hash(i + vec3(0,0,1)), hash(i + vec3(1,0,1)), f.x), mix(hash(i + vec3(0,1,1)), hash(i + vec3(1,1,1)), f.x), f.y), f.z);
}

const float LOW = 1.035; // lower and upper edge, in planet radii
const float HIGH = 1.17;

// near and far crossing of a sphere round the middle; near > far when the ray misses it
vec2 cross_sphere(vec3 o, vec3 d, float r) {
	float b = dot(o, d);
	float c = dot(o, o) - r * r;
	float q = b * b - c;
	if (q < 0.0) return vec2(1.0, -1.0);
	return vec2(-b - sqrt(q), -b + sqrt(q));
}

vec3 glow_at(vec3 p) {
	float r = length(p);
	float h = (r - LOW) / (HIGH - LOW);
	if (h <= 0.0 || h >= 1.0) return vec3(0.0);
	vec3 n = p / r;
	float from_pole = acos(clamp(abs(n.y), 0.0, 1.0)); // in radians
	if (from_pole > 0.75) return vec3(0.0);
	float t = TIME * 0.05;
	// the ring wanders and swells
	vec3 q = n * 5.0 + vec3(t, 0.0, -t);
	float wander = noise(q) - 0.5;
	float ring = (from_pole - 0.40 - wander * 0.22) / 0.11;
	float band = exp(-ring * ring);
	if (band < 0.01) return vec3(0.0);
	// billows, stirred so they curl like smoke
	vec3 w = p * 13.0 + vec3(wander * 4.0, t * 3.0, noise(q * 2.0) * 3.0);
	float puffs = noise(w) * 0.65 + noise(w * 2.3 - vec3(t * 5.0)) * 0.35;
	float cloud = 0.18 + 0.82 * smoothstep(0.26, 0.82, puffs); // a faint veil fills the gaps
	// soft upright streaks
	float streak = noise(n * 55.0 + vec3(0.0, t * 6.0, 0.0));
	float profile = smoothstep(0.0, 0.2, h) * (1.0 - h) * (1.0 - h);
	float amount = band * cloud * profile * (0.55 + 0.9 * streak);
	vec3 colour = mix(vec3(0.10, 1.0, 0.48), vec3(0.50, 0.20, 0.90), smoothstep(0.15, 0.7, h));
	return colour * amount;
}

vec3 walk(vec3 o, vec3 d, float from, float to, float jitter) {
	if (to <= from) return vec3(0.0);
	float step_len = (to - from) / 18.0;
	vec3 sum = vec3(0.0);
	for (int i = 0; i < 18; i++) {
		sum += glow_at(o + d * (from + (float(i) + jitter) * step_len));
	}
	return sum * step_len;
}

void fragment() {
	// from outside draw the near face of the shell, from inside it the far face
	if (FRONT_FACING == (length(eye) < HIGH)) discard;
	vec3 d = normalize(point - eye);
	vec2 outer = cross_sphere(eye, d, HIGH);
	if (outer.y <= 0.0) discard;
	float start = max(outer.x, 0.0);
	float end = outer.y;
	vec2 ground = cross_sphere(eye, d, 1.0);
	if (ground.x > 0.0 && ground.x < ground.y) end = min(end, ground.x);
	// the empty middle under the layer is skipped
	vec2 inner = cross_sphere(eye, d, LOW);
	float first_end = end;
	float second = end;
	if (inner.x < inner.y && inner.y > start) {
		first_end = min(end, max(inner.x, start));
		second = max(start, inner.y);
	}
	float jitter = fract(sin(dot(FRAGCOORD.xy, vec2(12.9898, 78.233))) * 43758.5453);
	vec3 light = walk(eye, d, start, first_end, jitter) + walk(eye, d, second, end, jitter);
	// drowned by daylight, clear over the dark half
	vec3 mid = normalize(eye + d * start);
	vec3 world = normalize((MODEL_MATRIX * vec4(mid, 0.0)).xyz);
	float night = mix(1.0, 0.25, smoothstep(-0.2, 0.35, dot(world, normalize(sun_dir))));
	vec3 lit = light * 17.0 * strength * night;
	ALBEDO = vec3(1.0) - exp(-lit); // never burns out to white
	ALPHA = 1.0;
}
