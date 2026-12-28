shader_type spatial;
render_mode cull_back, specular_disabled;

// A gas giant seen from space: its painted bands, stirred a little so they stay
// soft and alive close up. The poles are on Z, as on every other world.
uniform sampler2D bands : source_color, filter_linear_mipmap, repeat_enable;

varying vec3 dir;

void vertex() {
	dir = VERTEX;
}

void fragment() {
	vec3 m = normalize(dir);
	float stir = sin(m.x * 31.0 + sin(m.z * 57.0) * 2.0) * sin(m.y * 37.0 + m.z * 19.0);
	vec2 at = vec2(atan(m.x, m.y) / 6.2831853 + 0.5, 0.5 - asin(clamp(m.z, -1.0, 1.0)) / 3.1415927);
	at.y += stir * 0.004;
	ALBEDO = textureLod(bands, at, 0.0).rgb * (0.97 + 0.03 * sin(m.z * 260.0 + stir * 4.0));
	ROUGHNESS = 1.0;
}
