shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

// 2. Painted Industrial Metal Shader — Satin powder-coat enamel with subtle grime & chipped metallic edge wear.
uniform vec4 paint_color : source_color = vec4(0.88, 0.60, 0.06, 1.0);
uniform vec4 bare_metal_color : source_color = vec4(0.46, 0.49, 0.53, 1.0);
uniform float paint_roughness : hint_range(0.1, 1.0) = 0.42;
uniform float wear_amount : hint_range(0.0, 1.5) = 0.55;
uniform float world_scale = 0.55;
uniform sampler2D imperfection_tex : filter_linear_mipmap, repeat_enable;
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap, repeat_enable;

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

	float imp = texture(imperfection_tex, wuv).r;
	float grime = texture(imperfection_tex, wuv * 0.27 + vec2(0.31, 0.17)).r;

	// Chipped enamel along sharp corners reveals bare steel underneath (metallic transitions 0.06 -> 0.90!)
	float curv = clamp(length(fwidth(NORMAL)) * 6.0, 0.0, 1.0);
	float chip = smoothstep(0.32, 0.88, curv * (0.5 + imp) * wear_amount);

	vec3 painted = paint_color.rgb * (0.88 + 0.22 * grime);
	ALBEDO = mix(painted, bare_metal_color.rgb, chip);
	METALLIC = mix(0.06, 0.90, chip);
	ROUGHNESS = clamp(mix(paint_roughness + (imp - 0.45) * 0.24, 0.30, chip), 0.22, 0.78);
	SPECULAR = 0.48;
	NORMAL_MAP = texture(normal_tex, wuv * 1.8).rgb;
	NORMAL_MAP_DEPTH = 0.24;
}
