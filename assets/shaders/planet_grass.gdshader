shader_type spatial;
render_mode cull_disabled, diffuse_burley, specular_schlick_ggx;

// GPU-instanced planetary grass shader:
// - Vertex-shader multi-frequency wind waves (zero CPU animation cost)
// - Smooth per-instance density & distance fade (blades thin & sink smoothly with zero popping)
// - Planet-local wind phase (floating-origin safe)
// - Root-to-tip ambient occlusion + subtle backlit sunlight translucency

uniform vec3 planet_center = vec3(0.0);
uniform vec3 sun_dir = vec3(0.0, 1.0, 0.0);
uniform float wind_strength = 0.24;
uniform float wind_speed = 1.65;
uniform vec3 wind_axis = vec3(0.82, 0.12, 0.56);
uniform float fade_start = 70.0;
uniform float fade_end = 135.0;
uniform float inner_cutoff = 0.0; // >0 on far ring to smoothly hand off from shadow-casting near ring
uniform float inner_blend = 8.0;

varying vec3 v_base_col;
varying float v_tip;
varying float v_fade;
varying float v_gust;
varying vec3 v_world_up;
varying float v_bright;
varying float v_light;

void vertex() {
	// Per-instance attributes:
	// COLOR.rgb = biome grass tint (sRGB-like -> convert linear in fragment)
	// INSTANCE_CUSTOM.r = deterministic density threshold (0..1) for organic thinning
	// INSTANCE_CUSTOM.g = wind phase offset (0..1)
	// INSTANCE_CUSTOM.b = blade height multiplier (0.75..1.35)
	float tip = clamp(UV.y, 0.0, 1.0);
	float density_key = INSTANCE_CUSTOM.r;
	float phase = INSTANCE_CUSTOM.g * 6.2831853;
	float h_var = max(INSTANCE_CUSTOM.b, 0.25);

	// Instance root position in world space & stable planet-local space (floating-origin proof)
	vec3 inst_world = (MODEL_MATRIX * vec4(0.0, 0.0, 0.0, 1.0)).xyz;
	vec3 planet_pos = inst_world - planet_center;
	float cam_dist = length(CAMERA_POSITION_WORLD - inst_world);

	// Organic density thinning + smooth distance fade:
	// Higher density_key blades begin shrinking earlier so density thins smoothly across distance
	float personal_end = mix(fade_end, mix(fade_start, fade_end, 0.28), density_key);
	float personal_start = min(fade_start * mix(0.62, 1.0, 1.0 - density_key), personal_end - 8.0);
	float far_fade = 1.0 - smoothstep(personal_start, personal_end, cam_dist);

	// Optional inner ring handoff (avoid double density where near & far rings meet)
	float near_fade = 1.0;
	if (inner_cutoff > 0.5) {
		near_fade = smoothstep(inner_cutoff - inner_blend, inner_cutoff + 1.5, cam_dist);
	}
	float vis = far_fade * near_fade;

	// Scale blade smoothly toward root when fading out (eliminates popping & alpha overdraw!)
	vec3 local_v = VERTEX;
	local_v.y *= h_var * vis;
	local_v.xz *= mix(0.35, 1.0, vis);

	// Coherent multi-frequency rolling wind waves in world tangent plane, anchored at root (tip^2)
	float bend = tip * tip * vis;
	float gust_vis = 0.0;
	if (bend > 0.001) {
		vec3 up_w = normalize(MODEL_MATRIX[1].xyz);
		vec3 w_tang = normalize(wind_axis - up_w * dot(wind_axis, up_w) + vec3(0.0001, 0.0, 0.0001));
		vec3 w_perp = normalize(cross(up_w, w_tang));
		float gust_coord = dot(planet_pos, w_tang);
		float cross_coord = dot(planet_pos, w_perp);
		float t = TIME * wind_speed;
		// Rolling wind gusts + cross ripple + fine tip flutter
		float gust = sin(gust_coord * 0.11 - t * 1.15) * 0.55 + sin(gust_coord * 0.27 - t * 1.95 + 1.3) * 0.45;
		gust_vis = gust * 0.5 + 0.5;
		float wave = sin(cross_coord * 0.35 - t * 1.45 + phase) * 0.35;
		float flutter = sin(t * 3.4 + phase + UV.x * 5.0) * 0.16;
		float sway = (0.35 + 0.65 * gust_vis) * wind_strength;
		vec3 disp_w = (w_tang * (sway + flutter * wind_strength) + w_perp * (wave * wind_strength * 0.65)) * bend;
		vec3 mx = normalize(MODEL_MATRIX[0].xyz);
		vec3 mz = normalize(MODEL_MATRIX[2].xyz);
		local_v.x += dot(disp_w, mx);
		local_v.z += dot(disp_w, mz);
		// Subtle arc conservation so tall blades bow instead of stretching
		local_v.y -= abs(sway) * 0.24 * bend;
	}

	VERTEX = local_v;
	v_base_col = COLOR.rgb;
	v_tip = tip;
	v_fade = vis;
	v_gust = gust_vis;
	v_world_up = normalize(planet_pos + vec3(0.0, 0.0001, 0.0));
	v_bright = INSTANCE_CUSTOM.a;
	// broad drifting patches of light and shade, like broken cloud over a meadow
	vec2 q = planet_pos.xz + planet_pos.y * 0.37 + vec2(TIME * 0.9, TIME * 0.35);
	float m = sin(q.x * 0.071 + sin(q.y * 0.043) * 2.1) + sin(q.y * 0.089 + sin(q.x * 0.037) * 1.7);
	v_light = smoothstep(-0.7, 0.8, m);
}

void fragment() {
	if (v_fade < 0.02) {
		discard;
	}
	// Linearize biome grass tint to match planet_surface.gdshader turf seamlessly
	vec3 base_lin = pow(max(v_base_col, vec3(0.0)), vec3(1.55));
	// dark at the root, bright yellow-green at the tip
	vec3 root_col = base_lin * 0.22;
	vec3 tip_col = base_lin * mix(vec3(1.05, 1.18, 0.75), vec3(2.3, 2.15, 0.7), v_bright) * (0.9 + 0.22 * v_gust);
	vec3 col = mix(root_col, tip_col, pow(max(v_tip, 0.0), 1.15)) * mix(0.42, 1.12, v_light);

	// the blades' normals point up on both sides: without this the far side is lit from below, black
	if (!FRONT_FACING) NORMAL = -NORMAL;
	ALBEDO = col;
	ROUGHNESS = mix(0.90, 0.58, v_tip);
	SPECULAR = mix(0.02, 0.22, v_tip);
	float sun_up = dot(v_world_up, normalize(sun_dir));
	BACKLIGHT = tip_col * (0.55 * v_tip * clamp(sun_up, 0.0, 1.0)) * v_light;
	// with a low sun the sky still lights the blades: without this the meadow turns black at sunset
	EMISSION = col * 0.75 * smoothstep(-0.05, 0.12, sun_up) * (1.0 - smoothstep(0.2, 0.6, sun_up));
}
