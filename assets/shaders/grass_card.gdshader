shader_type spatial;
render_mode cull_disabled, diffuse_burley, specular_disabled;

// Photo grass clumps on crossed cards, for the ground beyond the nearest blades.
// Same instance data, fading and light as planet_grass.gdshader.

uniform sampler2D atlas : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform vec3 planet_center = vec3(0.0);
uniform vec3 sun_dir = vec3(0.0, 1.0, 0.0);
uniform float fade_start = 70.0;
uniform float fade_end = 100.0;
uniform float inner_cutoff = 0.0;
uniform float inner_blend = 8.0;

varying vec3 v_tint;
varying float v_fade;
varying float v_light;
varying float v_high;
varying float v_up;
varying vec2 v_uv;

void vertex() {
	vec3 inst_world = (MODEL_MATRIX * vec4(0.0, 0.0, 0.0, 1.0)).xyz;
	vec3 planet_pos = inst_world - planet_center;
	float cam_dist = length(CAMERA_POSITION_WORLD - inst_world);
	float key = INSTANCE_CUSTOM.r;
	float personal_end = mix(fade_end, mix(fade_start, fade_end, 0.3), key);
	float vis = 1.0 - smoothstep(min(fade_start, personal_end - 8.0), personal_end, cam_dist);
	if (inner_cutoff > 0.5) {
		vis *= smoothstep(inner_cutoff - inner_blend, inner_cutoff + 1.5, cam_dist);
	}
	// one of the three pictures, sometimes mirrored
	float phase = INSTANCE_CUSTOM.g;
	float column = floor(min(phase * 3.0, 2.999));
	float u = fract(phase * 17.0) > 0.5 ? 1.0 - UV.x : UV.x;
	v_uv = vec2((column + u) / 3.0, UV.y);

	float high = 1.0 - UV.y;
	VERTEX.y *= max(INSTANCE_CUSTOM.b, 0.25) * vis;
	VERTEX.xz *= mix(0.4, 1.0, vis);
	vec2 wp = planet_pos.xz + planet_pos.y * 0.37;
	float gust = sin(wp.x * 0.11 - TIME * 1.9) * 0.6 + sin(wp.y * 0.23 - TIME * 3.1 + phase * 6.28) * 0.4;
	VERTEX.x += gust * 0.16 * high * high * vis;
	VERTEX.z += gust * 0.09 * high * high * vis;

	// the pictures are Earth green: other worlds lean them toward their own grass colour
	v_tint = mix(vec3(1.0), clamp(COLOR.rgb / vec3(0.20, 0.34, 0.09), vec3(0.4), vec3(2.2)), 0.6);
	v_fade = vis;
	v_high = high;
	v_up = dot(normalize(planet_pos + vec3(0.0, 0.0001, 0.0)), normalize(sun_dir));
	vec2 q = wp + vec2(TIME * 0.9, TIME * 0.35);
	float m = sin(q.x * 0.071 + sin(q.y * 0.043) * 2.1) + sin(q.y * 0.089 + sin(q.x * 0.037) * 1.7);
	v_light = smoothstep(-0.7, 0.8, m);
	// cards are lit like the ground under them, whichever way they face
	NORMAL = vec3(0.0, 1.0, 0.0);
}

void fragment() {
	vec4 t = texture(atlas, v_uv);
	// thin blades fade out of the small mip levels: give them back some weight
	float level = textureQueryLod(atlas, v_uv).y;
	if (v_fade < 0.02 || t.a * (1.0 + level * 0.3) < 0.4) {
		discard;
	}
	if (!FRONT_FACING) NORMAL = -NORMAL;
	vec3 col = t.rgb * v_tint * mix(0.34, 0.78, v_light) * mix(0.55, 1.0, v_high);
	ALBEDO = col;
	ROUGHNESS = 0.9;
	BACKLIGHT = col * 0.3 * clamp(v_up, 0.0, 1.0) * v_high;
	EMISSION = col * 0.55 * smoothstep(-0.05, 0.12, v_up) * (1.0 - smoothstep(0.2, 0.6, v_up));
}
