shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back;

// 5. Emissive Industrial Warning-Light & High-Bay LED Diffuser Shader.
uniform vec4 emission_color : source_color = vec4(1.0, 0.56, 0.04, 1.0);
uniform float emission_energy : hint_range(0.2, 16.0) = 4.2;
uniform float pulse_speed : hint_range(0.0, 10.0) = 2.6; // Set 0.0 for steady overhead LED luminaires
uniform float phase_offset = 0.0;

varying vec3 v_local_pos;

void vertex() {
	v_local_pos = VERTEX;
}

void fragment() {
	float ndv = clamp(dot(normalize(NORMAL), normalize(VIEW)), 0.0, 1.0);
	float pulse = 1.0;
	if (pulse_speed > 0.01) {
		// Rotating beacon sweep + smooth strobe pulse
		float rot_ang = atan(v_local_pos.x, v_local_pos.z);
		float sweep = 0.5 + 0.5 * cos(rot_ang - TIME * pulse_speed * 2.4 + phase_offset);
		pulse = 0.25 + 0.75 * pow(sweep, 2.2);
	} else {
		// Subtle micro-louvre diffuser grid for overhead high-bay LEDs
		float grid = 0.92 + 0.08 * sin(UV.x * 90.0) * sin(UV.y * 90.0);
		pulse = grid;
	}
	float center_hot = 0.65 + 0.35 * pow(ndv, 0.7);
	ALBEDO = emission_color.rgb * 0.45;
	ROUGHNESS = 0.18;
	METALLIC = 0.05;
	EMISSION = emission_color.rgb * (emission_energy * pulse * center_hot);
}
