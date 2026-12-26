shader_type spatial;
render_mode blend_mix, depth_prepass_alpha, cull_disabled, specular_schlick_ggx;

// 6. Industrial Ribbed Clerestory & Observation Glass Shader — Schlick Fresnel + subtle wire-glass ribbing.
uniform vec4 glass_tint : source_color = vec4(0.62, 0.78, 0.92, 0.26);
uniform float glass_roughness : hint_range(0.02, 0.5) = 0.09;
uniform float rib_frequency = 18.0;

varying vec3 v_world_pos;

void vertex() {
	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	float ndv = clamp(abs(dot(normalize(NORMAL), normalize(VIEW))), 0.0, 1.0);
	float fresnel = pow(1.0 - ndv, 3.6);

	// Subtle architectural ribbed wire-glass micro-normal
	float rib = sin(v_world_pos.x * rib_frequency) * 0.035;
	NORMAL = normalize(NORMAL + vec3(rib, 0.0, 0.0));

	ALBEDO = mix(glass_tint.rgb, vec3(0.88, 0.94, 1.0), fresnel * 0.65);
	METALLIC = 0.12;
	ROUGHNESS = clamp(glass_roughness + (1.0 - ndv) * 0.08, 0.04, 0.45);
	SPECULAR = 0.85;
	ALPHA = clamp(glass_tint.a + fresnel * 0.48, 0.16, 0.82);
}
