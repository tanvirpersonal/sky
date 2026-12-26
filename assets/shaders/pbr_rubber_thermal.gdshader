shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

// 7. Industrial Rubber & Heat-Resistant Blast-Pad Shader — High-roughness matte damping with micro-tread grain.
uniform vec4 rubber_color : source_color = vec4(0.065, 0.068, 0.074, 1.0);
uniform float base_roughness : hint_range(0.55, 1.0) = 0.86;
uniform float tread_scale = 24.0;

varying vec3 v_world_pos;
varying vec3 v_world_nrm;

void vertex() {
	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_world_nrm = normalize(MODEL_NORMAL_MATRIX * NORMAL);
}

void fragment() {
	vec3 an = abs(v_world_nrm);
	vec2 wuv = (an.x > an.y && an.x > an.z) ? v_world_pos.zy : ((an.y > an.z) ? v_world_pos.xz : v_world_pos.xy);
	float knurl = sin(wuv.x * tread_scale) * sin(wuv.y * tread_scale);

	ALBEDO = rubber_color.rgb * (0.94 + 0.08 * knurl);
	METALLIC = 0.0;
	ROUGHNESS = clamp(base_roughness - knurl * 0.05, 0.68, 0.96);
	SPECULAR = 0.22; // Damped dielectric reflectance — never looks like shiny plastic!
}
