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

float white(sampler2D map, vec2 at) {
	vec3 c = textureLod(map, at, 0.5).rgb;
	return min(c.r, min(c.g, c.b));
}

// turns the painted picture round the launch axis so its icy poles stay side-on to the sun
uniform float pole_turn = 0.0; // the world's angle on its way round the sun
vec3 turned(vec3 d) {
	float c = cos(pole_turn);
	float s = sin(pole_turn);
	return vec3(d.x * c - d.z * s, d.y, d.x * s + d.z * c);
}

float painted(vec3 v) {
	vec3 d = turned(v);
	vec2 at = vec2(atan(d.x, d.y) / 6.2831853 + 0.5, 0.5 - asin(clamp(d.z, -1.0, 1.0)) / 3.1415927);
	// The two pictures do not line up to the pixel, so shores would show up as thin clouds.
	// A real cloud is wider than such a line: take the darkest of the cloudy picture around this
	// spot, and the brightest of the clear one.
	vec2 px = 2.0 / vec2(textureSize(clear_map, 0));
	float over = white(cloudy_map, at);
	float under = white(clear_map, at);
	vec2 around[4] = { vec2(1.0, 0.0), vec2(-1.0, 0.0), vec2(0.0, 1.0), vec2(0.0, -1.0) };
	for (int i = 0; i < 4; i++) {
		over = min(over, white(cloudy_map, at + around[i] * px));
		under = max(under, white(clear_map, at + around[i] * px));
	}
	return clamp((over - under * 0.8 - 0.02) / max(0.9 - under, 0.3) * 1.6, 0.0, 1.0) * smoothstep(0.14, 0.36, over);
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
		cover = max(cover, puffs * fields * 0.55);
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
	vec3 colour = mix(vec3(0.96, 0.97, 1.0), vec3(0.58, 0.65, 0.76), smoothstep(0.32, 0.94, cover));
	colour *= clamp(1.0 - relief * 1.45, 0.42, 1.12); // bright sunny sides, crisp shaded far sides
	ALBEDO = mix(colour, vec3(1.0, 0.60, 0.34), dusk * 0.72) * (0.88 * day);
	// fade out close by and when seen edge-on, so no hard band sits on the horizon or slices mountains
	vec3 to_eye = CAMERA_POSITION_WORLD - world_pos;
	float edge = smoothstep(0.08, 0.52, abs(dot(normalize(to_eye), world_dir)));
	ALPHA = cover * 0.92 * edge * smoothstep(550.0, 2600.0, length(to_eye));
}
