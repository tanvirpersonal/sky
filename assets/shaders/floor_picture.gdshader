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
	ALBEDO = texture(picture, UV).rgb * tint;
	ROUGHNESS = 0.82;
	SPECULAR = 0.3;
}
