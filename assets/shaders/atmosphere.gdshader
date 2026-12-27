shader_type spatial;
render_mode blend_add, depth_draw_never, cull_front, unshaded, fog_disabled;

// The air seen from outside: brightest where the line of sight grazes the planet,
// blue on the day side, orange along the sunset line, dark at night.
uniform vec4 atmo_color : source_color = vec4(0.34, 0.68, 1.0, 1.0);
uniform vec3 sun_dir = vec3(1.0, 0.2, 0.0);
uniform float intensity = 1.0;
uniform float planet_radius = 12000.0;
uniform float shell_radius = 13500.0;

varying vec3 centre;
varying vec3 world_pos;

void vertex() {
	centre = MODEL_MATRIX[3].xyz;
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec3 ray = normalize(world_pos - CAMERA_POSITION_WORLD);
	vec3 to_centre = centre - CAMERA_POSITION_WORLD;
	float along = dot(to_centre, ray);
	float miss = length(to_centre - ray * along); // how close the ray passes to the centre
	float thickness = shell_radius - planet_radius;
	float h = (miss - planet_radius) / thickness; // 0 at the ground, 1 at the top of the air
	// thins out exponentially upward; over the disc only a faint veil
	float limb = h >= 0.0 ? exp(-h * 3.6) * (1.0 - smoothstep(0.7, 1.0, h)) : exp(h * 2.6) * 0.75;
	vec3 point = normalize(CAMERA_POSITION_WORLD + ray * along - centre);
	float facing = dot(point, normalize(sun_dir));
	float day = smoothstep(-0.25, 0.35, facing);
	float dusk = exp(-pow((facing - 0.02) * 5.0, 2.0));
	vec3 colour = mix(atmo_color.rgb, vec3(0.75, 0.88, 1.0), limb * limb * 0.7);
	colour = mix(colour, vec3(1.0, 0.45, 0.18), dusk * 0.8);
	float outside = smoothstep(shell_radius * 0.995, shell_radius * 1.06, length(to_centre)); // the sky does the inside
	ALBEDO = colour * 1.25;
	ALPHA = clamp(limb * (0.04 + 0.96 * day) * intensity * outside, 0.0, 1.0);
}
