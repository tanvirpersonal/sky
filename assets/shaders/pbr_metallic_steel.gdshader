shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

// 1. Photorealistic Structural Steel Shader — 2K brushed mill-scale variation, grime drips & chipped edge wear!
uniform vec4 base_steel_color : source_color = vec4(0.24, 0.28, 0.33, 1.0);
uniform vec4 worn_edge_color : source_color = vec4(0.64, 0.68, 0.74, 1.0);
uniform float base_metallic : hint_range(0.0, 1.0) = 0.90;
uniform float base_roughness : hint_range(0.05, 1.0) = 0.40;
uniform float edge_wear_strength : hint_range(0.0, 2.0) = 0.82;
uniform float world_scale = 0.38;
uniform sampler2D imperfection_tex : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;

varying vec3 v_world_pos;
varying vec3 v_world_nrm;

float hash21(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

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
	float micro = hash21(floor(wuv * 48.0)) * 0.035;

	// Crisp geometric edge wear catches bright golden sunlight along steel girder chamfers!
	float curv = clamp(length(fwidth(NORMAL)) * 6.0, 0.0, 1.0) * edge_wear_strength;
	float edge_mask = smoothstep(0.16, 0.82, curv * (0.6 + 0.75 * imp));

	vec3 col = mix(base_steel_color.rgb * (0.74 + 0.42 * macro), worn_edge_color.rgb, edge_mask * 0.72);
	ALBEDO = col;
	METALLIC = clamp(mix(base_metallic, 0.98, edge_mask), 0.0, 1.0);
	ROUGHNESS = clamp(base_roughness + (imp - 0.48) * 0.36 + micro - edge_mask * 0.20, 0.14, 0.84);
	SPECULAR = 0.62;
	AO = clamp(mix(0.62, 1.0, ao_t), 0.45, 1.0);
	AO_LIGHT_AFFECT = 0.55;
	NORMAL_MAP = texture(normal_tex, wuv * 1.45).rgb;
	NORMAL_MAP_DEPTH = 0.62;
}
