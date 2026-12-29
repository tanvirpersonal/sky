shader_type spatial;
// One painted floor picture that still takes light and shadows,
// with a round opening for the recessed turntable.

uniform sampler2D picture : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform float hole_radius = 4.65;
uniform vec3 tint : source_color = vec3(0.68);

varying vec3 world;

void vertex() {
	world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	if (length(world.xz) < hole_radius) {
		discard;
	}
	vec3 col = texture(picture, UV).rgb;
	// Painted guide arcs round the pad, green safety walkways, and crisp white cleanroom alignment crosses
	float r = length(world.xz);
	float arc = step(11.6, r) * step(r, 12.3) * step(abs(world.x), r * 0.96);
	float walk = step(18.6, abs(world.x)) * step(abs(world.x), 19.8);
	vec2 cell = abs(fract(world.xz / 4.5 + 0.5) - 0.5) * 4.5;
	float cross_mark = (step(cell.x, 0.032) * step(cell.y, 0.42) + step(cell.y, 0.032) * step(cell.x, 0.42));
	cross_mark = clamp(cross_mark, 0.0, 1.0) * step(5.4, r) * step(abs(world.x), 18.0);
	col = mix(col, vec3(0.85, 0.62, 0.05) * (0.6 + col.g), arc * 0.85);
	col = mix(col, vec3(0.06, 0.40, 0.22) * (0.6 + col.g), walk * 0.78);
	col = mix(col, vec3(0.76, 0.80, 0.82), cross_mark * 0.48);
	ALBEDO = col * tint;
	METALLIC = 0.06;
	ROUGHNESS = clamp(0.32 + (1.0 - col.g) * 0.20, 0.26, 0.52);
	SPECULAR = 0.66;
}
