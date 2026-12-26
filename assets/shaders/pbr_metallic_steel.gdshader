shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

// 1. Metallic Structural Steel Shader — Forged mill-scale variation, micro-scratches & geometric edge wear.
uniform vec4 base_steel_color : source_color = vec4(0.18, 0.20, 0.23, 1.0);
uniform vec4 worn_edge_color : source_color = vec4(0.56, 0.60, 0.65, 1.0);
uniform float base_metallic : hint_range(0.0, 1.0) = 0.90;
uniform float base_roughness : hint_range(0.05, 1.0) = 0.44;
uniform float edge_wear_strength : hint_range(0.0, 2.0) = 0.65;
uniform float world_scale = 0.45;
uniform sampler2D imperfection_tex : filter_linear_mipmap, repeat_enable;
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap, repeat_enable;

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
	// Triplanar world-space UV so modular scaled/instanced beams never stretch textures
	vec3 an = abs(v_world_nrm);
	vec2 wuv = (an.x > an.y && an.x > an.z) ? v_world_pos.zy : ((an.y > an.z) ? v_world_pos.xz : v_world_pos.xy);
	wuv *= world_scale;

	float imp = texture(imperfection_tex, wuv).r;
	float micro = hash21(floor(wuv * 48.0)) * 0.04;

	// Screen-space normal derivative detects crisp beveled structural edges for realistic worn steel!
	float curv = clamp(length(fwidth(NORMAL)) * 5.5, 0.0, 1.0) * edge_wear_strength;
	float edge_mask = smoothstep(0.18, 0.85, curv * (0.65 + 0.7 * imp));

	vec3 col = mix(base_steel_color.rgb * (0.86 + 0.28 * imp), worn_edge_color.rgb, edge_mask * 0.65);
	ALBEDO = col;
	METALLIC = clamp(mix(base_metallic, 0.97, edge_mask), 0.0, 1.0);
	ROUGHNESS = clamp(base_roughness + (imp - 0.46) * 0.32 + micro - edge_mask * 0.16, 0.16, 0.82);
	SPECULAR = 0.55;
	NORMAL_MAP = texture(normal_tex, wuv * 1.4).rgb;
	NORMAL_MAP_DEPTH = 0.38;
}
