shader_type spatial;
render_mode blend_add, depth_draw_never, cull_back, unshaded, fog_disabled;

// The air seen from outside. Ten steps along each line of sight add up how much air it crosses:
// a faint veil over the middle of the planet, a soft bright rim, and a warm sunset line.
uniform vec4 atmo_color : source_color = vec4(0.34, 0.68, 1.0, 1.0);
uniform vec3 sun_dir = vec3(1.0, 0.2, 0.0);
uniform float intensity = 1.0;
uniform float planet_radius = 12000.0;
uniform float shell_radius = 13500.0;

const int STEPS = 14;

varying vec3 centre;
varying vec3 world_pos;

void vertex() {
	centre = MODEL_MATRIX[3].xyz;
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec3 ray = normalize(world_pos - CAMERA_POSITION_WORLD);
	vec3 eye = CAMERA_POSITION_WORLD - centre;
	float top = shell_radius * 0.996; // just inside the mesh, so its corners never show
	float thickness = top - planet_radius;
	float scale = thickness * 0.15; // height over which the air thins to about a third
	float b = dot(eye, ray);
	float miss2 = dot(eye, eye) - b * b;
	float half_path = sqrt(max(top * top - miss2, 0.0));
	float from = max(-b - half_path, 0.0);
	float to = -b + half_path;
	if (miss2 < planet_radius * planet_radius) {
		to = -b - sqrt(planet_radius * planet_radius - miss2); // stops at the ground
	}
	float step_length = max(to - from, 0.0) / float(STEPS);
	vec3 sun = normalize(sun_dir);
	float floor_density = exp(-thickness / scale);
	float air = 0.0;
	float lit_air = 0.0;
	float warm_air = 0.0;
	for (int i = 0; i < STEPS; i++) {
		vec3 p = eye + ray * (from + step_length * (float(i) + 0.5));
		float r = length(p);
		float d = max(exp(-max(r - planet_radius, 0.0) / scale) - floor_density, 0.0) * step_length / scale;
		float facing = dot(p / r, sun);
		float lit = smoothstep(-0.22, 0.3, facing);
		air += d;
		lit_air += d * lit;
		warm_air += d * lit * (1.0 - smoothstep(-0.02, 0.32, facing));
	}
	float day = lit_air / max(air, 0.0001);
	float warm = warm_air / max(lit_air, 0.0001);
	vec3 strength = atmo_color.rgb * atmo_color.rgb * 0.21 + 0.010; // the air's own colour scatters most
	vec3 colour = 1.0 - exp(-air * strength);
	vec3 rayleigh_blue = mix(atmo_color.rgb, vec3(0.28, 0.66, 1.0), 0.35);
	colour = mix(colour, mix(colour.bgr * vec3(1.18, 0.82, 0.56), rayleigh_blue * 0.72, 0.18), warm * 0.62);
	float forward = 1.0 + 0.65 * pow(max(dot(ray, sun), 0.0), 7.0); // glows when the sun is behind it
	float outside = smoothstep(shell_radius * 0.995, shell_radius * 1.055, length(eye)); // the sky does the inside
	// Electric-blue Rayleigh limb ring peeking brightly right around the curved planet horizon
	float height = sqrt(max(miss2, 0.0)) - planet_radius;
	float limb_band = exp(-max(height, 0.0) / (scale * 0.85)) * smoothstep(-scale * 0.25, scale * 0.06, height);
	vec3 limb_col = rayleigh_blue * limb_band * day * 0.38;
	// sunlight bending through the rim when the sun is behind the planet:
	// orange where it skims the ground, gold above, fading into the blue
	float ring = exp(-abs(height) / (scale * (height > 0.0 ? 0.85 : 0.3))) * (1.0 - smoothstep(thickness * 0.6, thickness, height));
	float toward = pow(max(dot(ray, sun), 0.0), 9.0) * step(0.0, -b); // only ahead of the eye
	vec3 glow = mix(vec3(1.0, 0.34, 0.08), vec3(1.0, 0.84, 0.56), smoothstep(0.0, scale * 1.2, height));
	glow = mix(glow, rayleigh_blue, smoothstep(scale, scale * 2.5, height));
	ALBEDO = (colour * day * forward * 0.85 + limb_col + glow * ring * toward * 2.0) * intensity;
	ALPHA = outside;
}
