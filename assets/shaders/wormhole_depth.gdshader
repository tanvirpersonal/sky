shader_type spatial;
render_mode unshaded, cull_front, depth_draw_always, blend_mix, fog_disabled, shadows_disabled;

// Invisible second pass of the wormhole: writes depth across the throat only, so rings,
// air shells and clouds on our side of space (drawn after it) cannot show through the mouth.
// Anything nearer than the mouth, our ship included, still passes in front.

uniform float throat_radius = 62.0;
uniform float reveal = 1.0;

void fragment() {
	vec3 cam = CAMERA_POSITION_WORLD;
	vec3 dir = normalize((INV_VIEW_MATRIX * vec4(VERTEX, 1.0)).xyz - cam);
	vec3 oc = NODE_POSITION_WORLD - cam;
	float t = dot(oc, dir);
	if (reveal < 0.05 || t <= 0.0 || length(oc - dir * t) >= throat_radius * reveal) {
		discard;
	}
	vec4 clip = PROJECTION_MATRIX * (VIEW_MATRIX * vec4(cam + dir * t, 1.0));
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
	DEPTH = clip.z / clip.w * 0.5 + 0.5;
#else
	DEPTH = clip.z / clip.w;
#endif
	ALBEDO = vec3(0.0);
	ALPHA = 0.0;
}
