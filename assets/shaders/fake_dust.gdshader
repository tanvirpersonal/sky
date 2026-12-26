shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, shadows_disabled, fog_disabled;

// Dust drifting in the sunbeams. The motion is all here, so it costs one draw call.
varying float near;

void vertex() {
	float seed = float(INSTANCE_ID);
	vec3 drift = vec3(sin(TIME * 0.13 + seed), sin(TIME * 0.09 + seed * 1.7), cos(TIME * 0.11 + seed * 0.6)) * 0.7;
	vec3 world = (MODEL_MATRIX * vec4(0.0, 0.0, 0.0, 1.0)).xyz + drift;
	vec4 view = VIEW_MATRIX * vec4(world, 1.0);
	near = smoothstep(10.0, 25.0, -view.z); // no big blobs close to the camera
	POSITION = PROJECTION_MATRIX * (view + vec4(VERTEX.xy, 0.0, 0.0));
}

void fragment() {
	float dot_shape = 1.0 - smoothstep(0.1, 0.5, length(UV - 0.5));
	ALBEDO = vec3(1.0, 0.92, 0.72);
	ALPHA = dot_shape * near * 0.28;
}
