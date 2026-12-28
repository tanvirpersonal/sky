shader_type canvas_item;
// A lit sphere painted with the sky/ground map, turned to match the rocket.

uniform sampler2D map : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform mat3 ship = mat3(1.0);  // ship axes in the world; +Y is the nose
uniform vec3 up_dir = vec3(0.0, 1.0, 0.0);
uniform vec3 north_dir = vec3(0.0, 0.0, -1.0);
uniform vec3 east_dir = vec3(1.0, 0.0, 0.0);

void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float r = length(p);
	float soft = fwidth(r);
	float depth = sqrt(max(1.0 - r * r, 0.0));
	// screen right is the ship's +X and screen up its +Z, so the numbers read the right way round
	vec3 w = normalize(ship * vec3(p.x, depth, -p.y));
	float pitch = asin(clamp(dot(w, up_dir), -1.0, 1.0));
	float heading = atan(dot(w, east_dir), dot(w, north_dir));
	vec2 at = vec2(heading / TAU, 0.5 - pitch / PI);
	// derivatives from a wrapped angle would leave a seam, so take the smaller of two
	vec2 other = vec2(fract(at.x + 0.5) - 0.5, at.y);
	vec2 dx = vec2(dFdx(at.x), dFdx(at.y));
	vec2 dy = vec2(dFdy(at.x), dFdy(at.y));
	if (abs(dFdx(other.x)) < abs(dx.x)) { dx.x = dFdx(other.x); }
	if (abs(dFdy(other.x)) < abs(dy.x)) { dy.x = dFdy(other.x); }
	vec3 col = textureGrad(map, at, dx * 0.7, dy * 0.7).rgb;
	col *= 0.45 + 0.55 * depth;
	col += vec3(0.16) * pow(max(dot(vec3(p, depth), normalize(vec3(-0.45, -0.55, 0.7))), 0.0), 18.0);
	COLOR = vec4(col, 1.0 - smoothstep(1.0 - soft, 1.0, r));
}
