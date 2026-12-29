shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

// 1. Photorealistic Structural Steel Shader — 2K brushed mill-scale variation & stable anti-aliased edge wear!
uniform vec4 base_steel_color : source_color = vec4(0.24, 0.28, 0.33, 1.0);
uniform vec4 worn_edge_color : source_color = vec4(0.56, 0.60, 0.66, 1.0);
uniform float base_metallic : hint_range(0.0, 1.0) = 0.78;
uniform float base_roughness : hint_range(0.05, 1.0) = 0.48;
uniform float edge_wear_strength : hint_range(0.0, 2.0) = 0.35;
uniform float world_scale = 0.34;
uniform sampler2D imperfection_tex : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;

varying vec3 v_world_pos;
varying vec3 v_world_nrm;

void vertex() {
	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_world_nrm = normalize((MODEL_NORMAL_MATRIX * NORMAL));
}

void fragment() {
	vec3 an = abs(v_world_nrm);
	vec2 wuv = (an.x > an.y && an.x > an.z) ? v_world_pos.zy : ((an.y > an.z) ? v_world_pos.xz : v_world_pos.xy);
	wuv *= world_scale;

	vec3 orm = texture(imperfection_tex, wuv).rgb;
	float imp = orm.g;
	float ao_t = orm.r;
	float macro = texture(imperfection_tex, wuv * 0.19 + vec2(0.41, 0.29)).g;

	// Stable world-space normal derivative (suppressed on flat horizontal floor faces to prevent grazing-angle shimmer!)
	float flat_damp = 1.0 - smoothstep(0.85, 0.98, abs(v_world_nrm.y));
	float curv = clamp(length(fwidth(v_world_nrm)) * 2.2, 0.0, 1.0) * edge_wear_strength * flat_damp;
	float edge_mask = smoothstep(0.28, 0.85, curv * (0.65 + 0.55 * imp));

	vec3 col = mix(base_steel_color.rgb * (0.78 + 0.34 * macro), worn_edge_color.rgb, edge_mask * 0.52);
	ALBEDO = col;
	METALLIC = clamp(mix(base_metallic, 0.92, edge_mask), 0.0, 1.0);
	ROUGHNESS = clamp(base_roughness + (imp - 0.48) * 0.28 - edge_mask * 0.14, 0.26, 0.86);
	SPECULAR = 0.54;
	AO = clamp(mix(0.68, 1.0, ao_t), 0.52, 1.0);
	AO_LIGHT_AFFECT = 0.50;
	NORMAL_MAP = texture(normal_tex, wuv * 1.15).rgb;
	NORMAL_MAP_DEPTH = mix(0.32, 0.48, flat_damp);
}
