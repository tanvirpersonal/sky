shader_type spatial;
render_mode blend_mix, cull_disabled, depth_draw_never, shadows_disabled, unshaded, fog_disabled;

uniform vec3 sun_dir = vec3(0.0, 1.0, 0.0);
// painted clouds: whatever is whiter in the second picture than in the first
uniform sampler2D clear_map : filter_linear_mipmap, repeat_enable, hint_default_black;
uniform sampler2D cloudy_map : filter_linear_mipmap, repeat_enable, hint_default_black;
uniform bool has_map = false;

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

float painted(vec3 d) {
	vec2 at = vec2(atan(d.x, d.y) / 6.2831853 + 0.5, 0.5 - asin(clamp(d.z, -1.0, 1.0)) / 3.1415927);
	vec3 a = textureLod(clear_map, at, 0.5).rgb;
	vec3 b = textureLod(cloudy_map, at, 0.5).rgb;
	float under = min(a.r, min(a.g, a.b));
	float over = min(b.r, min(b.g, b.b));
	return clamp((over - under - 0.04) / max(0.92 - under, 0.3), 0.0, 1.0);
}

void fragment() {
	float cover = 0.0;
	float relief = 0.0; // thicker cloud towards the sun puts this spot in shade
	if (has_map) {
		cover = painted(dir);
		vec3 s = normalize(sun_dir);
		vec3 along = s - dir * dot(s, dir); // planets do not turn, so world and mesh directions match
		relief = painted(normalize(dir + along * 0.012)) - cover;
		// ragged edges on the painted systems, and fields of small separate puffs between them
		float grain = fbm(dir * 110.0);
		cover = smoothstep(0.04, 0.75, cover * (0.45 + 1.3 * grain));
		float fields = smoothstep(0.32, 0.62, noise(dir * 6.0 + 11.0));
		float puffs = smoothstep(0.54, 0.72, fbm(dir * 48.0 + vec3(noise(dir * 14.0) * 2.0)) * 0.65 + grain * 0.35);
		cover = max(cover, puffs * fields * 0.95);
		// and a few broad swirled banks
		vec3 w = dir * 4.5 + vec3(noise(dir * 5.0), noise(dir * 5.0 + 4.0), noise(dir * 5.0 + 9.0)) * 2.2;
		cover = max(cover, smoothstep(0.52, 0.74, fbm(w)) * smoothstep(0.28, 0.7, grain) * 0.95);
	} else {
		vec3 p = dir * 9.0 + vec3(TIME * 0.0015, 0.0, 0.0);
		p += vec3(noise(p * 0.8), noise(p * 0.8 + 4.0), noise(p * 0.8 + 9.0)) * 1.6; // swirls
		float weather = smoothstep(0.35, 0.65, noise(dir * 3.0 + 2.0)); // some regions stay clear
		cover = smoothstep(0.50, 0.70, fbm(p)) * weather;
		cover *= smoothstep(0.30, 0.75, fbm(dir * 90.0) + cover * 0.4); // broken puffy edges
	}
	float sun = dot(world_dir, normalize(sun_dir));
	float day = smoothstep(-0.08, 0.38, sun);
	float dusk = exp(-pow((sun - 0.14) * 6.0, 2.0)); // clouds catch the low red light
	vec3 colour = mix(vec3(0.97, 0.98, 1.0), vec3(0.68, 0.73, 0.82), smoothstep(0.35, 0.95, cover));
	colour *= clamp(1.0 - relief * 1.1, 0.55, 1.15); // bright sunny sides, shaded far sides
	ALBEDO = mix(colour, vec3(1.0, 0.6, 0.35), dusk * 0.6) * (0.93 * day);
	// fade out close by and when seen edge-on, so no hard band sits on the horizon
	vec3 to_eye = CAMERA_POSITION_WORLD - world_pos;
	float edge = smoothstep(0.03, 0.55, abs(dot(normalize(to_eye), world_dir)));
	ALPHA = cover * 0.9 * edge * smoothstep(250.0, 1800.0, length(to_eye));
}
