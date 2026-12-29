shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

// Draws panel seams, rivets, corrugation, small hatches and grime on a rocket hull.
// All from the part's own coordinates (Y = rocket axis): no textures, no extra geometry.
uniform vec4 base_color : source_color = vec4(0.85, 0.86, 0.88, 1.0);
uniform sampler2D base_tex : source_color, hint_default_white, filter_linear_mipmap;
uniform float metal = 0.2;
uniform float rough = 0.45;
uniform float ribs = 0.0;    // vertical corrugation, 0..1
uniform float panels = 1.0;  // seams, rivets and hatches, 0..1
uniform sampler2D wear_tex : source_color, hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;
uniform float wear = 0.0;    // painted plates and rivets, replaces the drawn ones

varying vec3 local_pos;
varying vec3 local_nrm;

void vertex() {
	local_pos = VERTEX;
	local_nrm = NORMAL;
}

float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float noise(vec2 p) {
	vec2 i = floor(p); vec2 f = fract(p); f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1, 0)), f.x), mix(hash(i + vec2(0, 1)), hash(i + vec2(1, 1)), f.x), f.y);
}
// A line of half-width w at distance d, softened to the pixel size so it never shimmers
float line(float d, float w, float px) { return 1.0 - smoothstep(w - px, w + px, d); }

void fragment() {
	float radius = max(length(local_pos.xz), 0.05);
	float side = 1.0 - smoothstep(0.75, 0.9, abs(local_nrm.y)); // caps stay plain
	float turns = atan(local_pos.z, local_pos.x) / 6.2831853 + 0.5;
	float columns = max(6.0, floor(6.2831853 * radius / 0.62));
	float rows_per_m = 1.0 / 0.46;
	vec2 cell = vec2(turns * columns, local_pos.y * rows_per_m);
	vec2 size = vec2(6.2831853 * radius / columns, 1.0 / rows_per_m); // metres
	vec2 f = fract(cell);
	vec2 edge = min(f, 1.0 - f) * size; // metres to the nearest seam
	float px = max(length(fwidth(local_pos)), 0.001);
	float far_fade = 1.0 - smoothstep(0.015, 0.05, px);

	float seam = max(line(edge.x, 0.005, px), line(edge.y, 0.006, px));
	// rivets in a row just inside every horizontal seam
	float rx = (fract(turns * columns * 5.0) - 0.5) * size.x / 5.0;
	float rivet = line(length(vec2(rx, edge.y - 0.035)), 0.011, px) * far_fade;
	// a hatch or vent on a few of the panels
	vec2 id = floor(cell);
	vec2 q = abs(f - 0.5) * size - size * vec2(0.24, 0.22);
	float box = max(q.x, q.y);
	float has_hatch = step(0.88, hash(id + 3.1));
	float hatch_line = line(abs(box), 0.006, px) * has_hatch;
	float hatch_fill = (1.0 - smoothstep(-px, px, box)) * has_hatch;
	float vent = hatch_fill * step(0.55, hash(id + 9.7)) * step(0.5, fract(local_pos.y * 28.0));

	float tone = 1.0 + (hash(id) - 0.5) * 0.10 * panels; // panels differ a little
	float grime = noise(vec2(turns * columns * 3.0, local_pos.y * 1.4)) * 0.6
			+ noise(vec2(turns * columns * 11.0, local_pos.y * 3.0)) * 0.4;
	float dirt = smoothstep(0.45, 0.9, grime) * 0.22;

	float rib_n = floor(6.2831853 * radius / 0.085);
	float rib = sin(turns * rib_n * 6.2831853) * ribs * far_fade;

	float lines = max(seam, hatch_line) * panels * side;
	vec3 col = base_color.rgb * texture(base_tex, UV).rgb;
	col *= mix(1.0, tone * (1.0 - dirt), side);
	col *= 1.0 - (lines * 0.55 + rivet * panels * side * 0.25) * (1.0 - wear) - vent * panels * side * 0.6;
	col *= 1.0 + rib * 0.10 * side;
	// plates, rivets and scratches from the picture, wrapped a whole number of times round the hull
	float tiles = max(1.0, floor(6.2831853 * radius / 1.8 + 0.5));
	vec2 at = vec2(turns * tiles, -local_pos.y / 1.8);
	vec2 step_ = vec2(px / 1.8);
	float plate = textureGrad(wear_tex, at, vec2(step_.x, 0.0), vec2(0.0, step_.y)).r / 0.68;
	col *= mix(1.0, plate, wear * side);
	ALBEDO = col;
	METALLIC = metal;
	ROUGHNESS = clamp(rough + dirt * side - hatch_fill * 0.1 * side, 0.05, 1.0);
	CLEARCOAT = mix(0.0, 0.24, 1.0 - metal);
	CLEARCOAT_ROUGHNESS = 0.24;

	// relief: tilt the normal by the slope of an imagined height map
	float height = (-lines * 0.006 + rivet * panels * side * 0.006 + hatch_fill * panels * side * 0.008
			+ rib * 0.008 * side);
	vec3 dpx = dFdx(VERTEX);
	vec3 dpy = dFdy(VERTEX);
	vec3 r1 = cross(dpy, NORMAL);
	vec3 r2 = cross(NORMAL, dpx);
	float det = dot(dpx, r1);
	vec3 grad = sign(det) * (dFdx(height) * r1 + dFdy(height) * r2);
	NORMAL = normalize(abs(det) * NORMAL - grad * far_fade);
}
