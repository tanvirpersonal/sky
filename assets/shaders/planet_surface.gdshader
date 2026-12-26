shader_type spatial;

uniform vec3 hole_dir = vec3(0.0, 1.0, 0.0);
uniform float hole_cos = 2.0; // > 1.0 disables cutout
uniform float surf_roughness = 0.86;
uniform float surf_metallic = 0.04;

varying vec3 v_unit_dir;

void vertex() {
	v_unit_dir = normalize(VERTEX);
}

void fragment() {
	if (hole_cos < 1.5 && dot(normalize(v_unit_dir), normalize(hole_dir)) > hole_cos) {
		discard;
	}
	ALBEDO = COLOR.rgb;
	ROUGHNESS = surf_roughness;
	METALLIC = surf_metallic;
}
