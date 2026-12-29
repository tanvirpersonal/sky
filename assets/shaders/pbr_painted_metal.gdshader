shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

// 2. Photorealistic Painted Aerospace Enamel Shader — Satin powder-coat with micro-grime, clearcoat & steel chips!
uniform vec4 paint_color : source_color = vec4(0.90, 0.60, 0.05, 1.0);
uniform vec4 bare_metal_color : source_color = vec4(0.54, 0.57, 0.62, 1.0);
uniform float paint_roughness : hint_range(0.1, 1.0) = 0.36;
uniform float wear_amount : hint_range(0.0, 1.5) = 0.72;
uniform float world_scale = 0.42;
uniform sampler2D imperfection_tex : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;

varying vec3 v_world_pos;
varying vec3 v_world_nrm;

void vertex() {
	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_world_nrm = normalize(MODEL_NORMAL_MATRIX * NORMAL);
}

void fragment() {
	vec3 an = abs(v_world_nrm);
	vec2 wuv = (an.x > an.y && an.x > an.z) ? v_world_pos.zy : ((an.y > an.z) ? v_world_pos.xz : v_world_pos.xy);
	wuv *= world_scale;

	vec3 orm = texture(imperfection_tex, wuv).rgb;
	float imp = orm.g;
	float grime = texture(imperfection_tex, wuv * 0.22 + vec2(0.31, 0.17)).g;

	// Chipped enamel along sharp corners reveals brushed steel underneath
	float curv = clamp(length(fwidth(NORMAL)) * 6.5, 0.0, 1.0);
	float chip = smoothstep(0.28, 0.85, curv * (0.55 + imp) * wear_amount);

	vec3 painted = paint_color.rgb * (0.80 + 0.34 * grime);
	ALBEDO = mix(painted, bare_metal_color.rgb, chip);
	METALLIC = mix(0.08, 0.92, chip);
	ROUGHNESS = clamp(mix(paint_roughness + (imp - 0.46) * 0.28, 0.26, chip), 0.18, 0.82);
	SPECULAR = 0.56;
	CLEARCOAT = mix(0.45, 0.0, chip);
	CLEARCOAT_ROUGHNESS = 0.18;
	AO = clamp(mix(0.66, 1.0, orm.r), 0.48, 1.0);
	AO_LIGHT_AFFECT = 0.50;
	NORMAL_MAP = texture(normal_tex, wuv * 1.65).rgb;
	NORMAL_MAP_DEPTH = 0.42;
}
