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
	// Painted guide arcs round the pad and green walkways along the walls
	float r = length(world.xz);
	float arc = step(11.6, r) * step(r, 12.3) * step(abs(world.x), r * 0.96);
	float walk = step(18.6, abs(world.x)) * step(abs(world.x), 19.8);
	col = mix(col, vec3(0.85, 0.62, 0.05) * (0.6 + col.g), arc * 0.85);
	col = mix(col, vec3(0.05, 0.42, 0.22) * (0.6 + col.g), walk * 0.8);
	ALBEDO = col * tint;
	ROUGHNESS = 0.82;
	SPECULAR = 0.3;
}
