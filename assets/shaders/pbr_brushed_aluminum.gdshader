shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

// 4. Brushed Aerospace Aluminum Shader — Directional fine brushed grain, anisotropic highlight & smudge breakup.
uniform vec4 aluminum_color : source_color = vec4(0.68, 0.71, 0.75, 1.0);
uniform float base_roughness : hint_range(0.08, 0.7) = 0.27;
uniform float anisotropy_amt : hint_range(0.0, 1.0) = 0.55;
uniform float grain_scale = 1.6;
uniform sampler2D brushed_normal : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D brushed_rough : filter_linear_mipmap, repeat_enable;

varying vec3 v_world_pos;
varying vec3 v_world_nrm;

void vertex() {
	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_world_nrm = normalize(MODEL_NORMAL_MATRIX * NORMAL);
}

void fragment() {
	vec3 an = abs(v_world_nrm);
	vec2 wuv = (an.x > an.y && an.x > an.z) ? v_world_pos.zy : ((an.y > an.z) ? v_world_pos.xz : v_world_pos.xy);
	wuv *= grain_scale;

	float r_var = texture(brushed_rough, wuv).r;
	ALBEDO = aluminum_color.rgb * (0.94 + 0.12 * r_var);
	METALLIC = 0.94;
	ROUGHNESS = clamp(base_roughness + (r_var - 0.35) * 0.22, 0.14, 0.55);
	ANISOTROPY = anisotropy_amt;
	SPECULAR = 0.60;
	NORMAL_MAP = texture(brushed_normal, wuv).rgb;
	NORMAL_MAP_DEPTH = 0.36;
}
