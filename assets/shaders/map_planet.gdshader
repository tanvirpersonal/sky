shader_type spatial;
render_mode unshaded;

// A planet on the map: day and night from the real direction of the sun, and a thin blue edge.
// Terra uses the painted pictures; other worlds use the colours of their own terrain.
uniform vec3 sun_dir = vec3(1.0, 0.0, 0.0);
uniform vec4 air_color : source_color = vec4(0.35, 0.65, 1.0, 1.0);
uniform float air = 0.0; // 1 for worlds with an atmosphere
uniform bool has_map = false;
uniform bool has_clouds = false;
uniform sampler2D ground_map : filter_linear_mipmap, repeat_enable;
uniform sampler2D cloudy_map : filter_linear_mipmap, repeat_enable;

varying vec3 dir;

void vertex() {
	dir = normalize(VERTEX);
}

// turns the painted picture round the launch axis so its icy poles stay side-on to the sun
uniform float pole_turn = 0.0; // the world's angle on its way round the sun
vec3 turned(vec3 d) {
	float c = cos(pole_turn);
	float s = sin(pole_turn);
	return vec3(d.x * c - d.z * s, d.y, d.x * s + d.z * c);
}

vec3 linear(vec3 c) {
	return pow(c, vec3(2.2));
}

float white(sampler2D map, vec2 at) {
	vec3 c = textureLod(map, at, 0.5).rgb;
	return min(c.r, min(c.g, c.b));
}

float clouds(vec2 at) {
	// same rule as the clouds seen in flight, so shore lines are not taken for cloud
	vec2 px = 2.0 / vec2(textureSize(ground_map, 0));
	float over = white(cloudy_map, at);
	float under = white(ground_map, at);
	vec2 around[4] = { vec2(1.0, 0.0), vec2(-1.0, 0.0), vec2(0.0, 1.0), vec2(0.0, -1.0) };
	for (int i = 0; i < 4; i++) {
		over = min(over, white(cloudy_map, at + around[i] * px));
		under = max(under, white(ground_map, at + around[i] * px));
	}
	return clamp((over - under * 0.8 - 0.02) / max(0.9 - under, 0.3) * 1.6, 0.0, 1.0) * smoothstep(0.14, 0.36, over);
}

void fragment() {
	vec3 d = normalize(dir);
	vec3 base;
	if (has_map) {
		vec3 m = turned(d);
		vec2 at = vec2(atan(m.x, m.y) / 6.2831853 + 0.5, 0.5 - asin(clamp(m.z, -1.0, 1.0)) / 3.1415927);
		// no mip picking by screen slope here, so no line where the picture wraps
		float lod = max(log2(length(fwidth(d)) * float(textureSize(ground_map, 0).x) / 6.2831853), 0.0);
		vec3 g = textureLod(ground_map, at, lod).rgb;
		g = mix(vec3(dot(g, vec3(0.21, 0.72, 0.07))), g, 0.72);
		base = linear(g) * 0.85;
		if (has_clouds) base = mix(base, vec3(0.85), clouds(at) * 0.9);
	} else {
		base = linear(COLOR.rgb);
	}
	float sun = dot(d, normalize(sun_dir));
	float day = smoothstep(-0.12, 0.45, sun);
	// never pitch black: this is a chart, the far side must still be readable
	vec3 lit = base * (0.28 + 0.85 * day);
	float rim = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 2.5);
	lit = mix(lit, linear(air_color.rgb) * (0.08 + 1.1 * day), rim * air * 0.85);
	ALBEDO = lit;
}
