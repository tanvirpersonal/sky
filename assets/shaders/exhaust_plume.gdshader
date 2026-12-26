shader_type spatial;
render_mode blend_add, depth_draw_never, cull_disabled, unshaded;

uniform vec4 core_color : source_color = vec4(1.0, 0.96, 0.78, 1.0);
uniform vec4 outer_color : source_color = vec4(1.0, 0.42, 0.08, 1.0);
uniform float throttle = 0.0;
uniform float vacuum_factor = 0.0;

void vertex() {
	// Cone extends from Y=0 (nozzle exit) down to Y=-1 (tip)
	float t = clamp(-VERTEX.y, 0.0, 1.0);
	float flicker = 1.0 + 0.07 * sin(TIME * 52.0 + t * 14.0) + 0.04 * cos(TIME * 83.0);
	// Expand plume horizontally in vacuum (just like real rocket engines!)
	float vac_spread = 1.0 + vacuum_factor * t * 1.35;
	VERTEX.x *= vac_spread * (0.96 + 0.08 * flicker);
	VERTEX.z *= vac_spread * (0.96 + 0.08 * flicker);
	VERTEX.y *= (0.35 + 0.95 * throttle) * flicker;
}

void fragment() {
	float t = clamp(UV.y, 0.0, 1.0); // 0 at nozzle, 1 at tail
	float ndv = abs(dot(normalize(NORMAL), normalize(VIEW)));
	// Mach shock diamonds along exhaust core in atmosphere
	float diamonds = (1.0 - vacuum_factor * 0.8) * pow(max(0.0, sin(t * 22.0 - TIME * 40.0)), 4.0) * (1.0 - t);
	float core_mask = pow(ndv, 1.6) * (1.0 - t * 0.85);
	vec3 col = mix(outer_color.rgb, core_color.rgb, clamp(core_mask + diamonds * 0.7, 0.0, 1.0));
	float fade = pow(max(0.0, 1.0 - t), 1.35) * smoothstep(0.0, 0.08, t);
	float alpha = fade * (0.45 + 0.55 * ndv) * clamp(throttle * 1.4, 0.0, 1.0);
	ALBEDO = col * (2.2 + diamonds * 1.5);
	ALPHA = clamp(alpha, 0.0, 0.95);
}
