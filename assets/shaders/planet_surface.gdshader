shader_type spatial;

uniform float surf_roughness = 0.95;
uniform vec3 planet_center = vec3(0.0);
uniform float planet_radius = 12000.0;
uniform vec3 sun_dir = vec3(0.0, 1.0, 0.0);
uniform vec3 haze_color : source_color = vec3(0.45, 0.66, 0.92);
uniform float haze_amount = 1.0; // 0 on airless worlds
uniform sampler2D planet_map : source_color, filter_linear_mipmap, repeat_enable, hint_default_black;
uniform sampler2D cloud_picture : source_color, filter_linear_mipmap, repeat_enable, hint_default_black;
uniform bool has_clouds = false;
uniform bool map_has_sea = true; // blue in the picture means water
uniform bool map_grey = false; // an airless grey moon
uniform vec3 sea_key = vec3(-1.0, 0.0, 1.0); // which colour difference means water
uniform float map_colour = 0.0; // above 0: keep the picture's own colours at this brightness
uniform bool has_map = false; // a painted picture of the whole planet, for the distance
uniform sampler2D grass_picture : source_color, filter_linear_mipmap_anisotropic, repeat_enable, hint_default_black;

uniform sampler2D ground_picture : source_color, filter_linear_mipmap_anisotropic, repeat_enable, hint_default_black;
uniform bool has_ground = false; // this world's own soil, seen close up

varying vec3 planet_pos;
varying vec3 world_normal;

// turns the painted picture round the launch axis so its icy poles stay side-on to the sun
uniform float pole_turn = 0.0; // the world's angle on its way round the sun
vec3 turned(vec3 d) {
	float c = cos(pole_turn);
	float s = sin(pole_turn);
	return vec3(d.x * c - d.z * s, d.y, d.x * s + d.z * c);
}

void vertex() {
	planet_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz - planet_center;
	// a flattened triangle has no normal, which turns into a glaring white blot: use "up" there
	if (!(dot(NORMAL, NORMAL) > 0.25)) {
		NORMAL = normalize(inverse(mat3(MODEL_MATRIX)) * planet_pos);
	}
	world_normal = (MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz;
}

float hash(vec3 p) { p = fract(p * 0.3183099 + 0.1); p *= 17.0; return fract(p.x * p.y * p.z * (p.x + p.y + p.z)); }
float noise(vec3 p) {
	vec3 i = floor(p); vec3 f = fract(p); f = f * f * (3.0 - 2.0 * f);
	return mix(mix(mix(hash(i), hash(i + vec3(1,0,0)), f.x), mix(hash(i + vec3(0,1,0)), hash(i + vec3(1,1,0)), f.x), f.y),
			mix(mix(hash(i + vec3(0,0,1)), hash(i + vec3(1,0,1)), f.x), mix(hash(i + vec3(0,1,1)), hash(i + vec3(1,1,1)), f.x), f.y), f.z);
}
// noise centred on 0, gone once a cell is smaller than a few pixels
float detail(vec3 p, float cell, float px) {
	return (noise(p / cell) - 0.5) * (1.0 - smoothstep(cell * 0.2, cell * 0.6, px));
}

void fragment() {
	vec4 tint = clamp(COLOR, vec4(0.0), vec4(1.0));
	float px = max(length(fwidth(planet_pos)), 0.001);
	float big = detail(planet_pos, 420.0, px);
	float mid = detail(planet_pos + 31.0, 75.0, px);
	float small = detail(planet_pos, 13.0, px);
	float fine = detail(planet_pos, 2.2, px) + detail(planet_pos, 0.5, px) * 0.7;

	// a soft shore, broken up so it does not follow the triangles
	float shore = tint.a + (big + mid) * 1.6 * tint.a * (1.0 - tint.a);
	float water = 1.0 - smoothstep(0.05, 0.95, shore);
	// from high up the sea must not mirror the sky: flat triangles would flash as bright patches
	float camera_height = max(length(CAMERA_POSITION_WORLD - planet_center) - planet_radius, 0.0);
	float from_space = smoothstep(800.0, 5000.0, camera_height);

	// vertex colours are picked by eye (sRGB); the lighting needs them linear or everything washes out
	vec3 base = pow(max(tint.rgb, vec3(0.0)), vec3(1.75)); // edge smoothing can dip below zero

	// land: patches of darker and dryer ground, grain underfoot, rock where it is steep
	vec3 land = base * (1.0 + big * 0.4 + mid * 0.22 + small * 0.3 + fine * 0.7);
	float greenness = clamp((tint.g - max(tint.r, tint.b)) * 9.0, 0.0, 1.0);
	// close to the ground, green land shows real grass and soil
	float near = (1.0 - smoothstep(0.08, 0.7, px)) * greenness;
	if (near > 0.0) {
		vec3 w = abs(normalize(planet_pos));
		w = w * w * w * w;
		w /= w.x + w.y + w.z;
		// two sizes: large dirt patches, with blades on top
		vec3 q = planet_pos / 17.0;
		vec3 turf = texture(grass_picture, q.yz).rgb * w.x + texture(grass_picture, q.xz).rgb * w.y
				+ texture(grass_picture, q.xy).rgb * w.z;
		vec3 r = planet_pos / 4.3;
		vec3 blades = texture(grass_picture, r.yz).rgb * w.x + texture(grass_picture, r.xz).rgb * w.y
				+ texture(grass_picture, r.xy).rgb * w.z;
		vec3 mean = textureLod(grass_picture, vec2(0.5), 12.0).rgb;
		turf = max(mean + (turf - mean) * 1.4, vec3(0.0)) * mix(vec3(1.0), blades / max(mean, vec3(0.01)), 0.5);
		land = mix(land, turf * (1.0 + big * 0.4 + mid * 0.3), near);
	}
	float close_up = 1.0 - smoothstep(0.08, 0.7, px);
	if (has_ground && close_up > 0.0) {
		vec3 w = abs(normalize(planet_pos));
		w = w * w * w * w;
		w /= w.x + w.y + w.z;
		vec3 q = planet_pos / 5.0;
		vec3 soil = texture(ground_picture, q.yz).rgb * w.x + texture(ground_picture, q.xz).rgb * w.y
				+ texture(ground_picture, q.xy).rgb * w.z;
		vec3 r = planet_pos / 47.0; // a second, bigger copy hides the repeating
		vec3 broad = texture(ground_picture, r.yz).rgb * w.x + texture(ground_picture, r.xz).rgb * w.y
				+ texture(ground_picture, r.xy).rgb * w.z;
		vec3 mean = max(textureLod(ground_picture, vec2(0.5), 12.0).rgb, vec3(0.01));
		land = mix(land, soil * mix(vec3(1.0), broad / mean, 0.6) * (1.0 + big * 0.4 + mid * 0.3), close_up);
	}
	float dry = smoothstep(0.0, 0.35, mid * 0.6 + big * 0.8 + small * 0.7 + fine * 0.3);
	land = mix(land, land * vec3(1.55, 1.12, 0.75), dry * greenness * 0.75);
	vec3 up = normalize(planet_pos);
	float slope = 1.0 - clamp(dot(normalize(world_normal), up), 0.0, 1.0);
	float rock = smoothstep(0.10, 0.28, slope + small * 0.18) * (1.0 - smoothstep(0.6, 0.8, tint.g));
	land = mix(land, vec3(0.17, 0.15, 0.13) * (1.0 + small + fine), rock);

	// sea: deeper in places, with small waves that catch the sun
	vec3 sea = base * (1.0 + big * 0.35 + mid * 0.2);
	ALBEDO = mix(land, sea, water);
	if (has_map) {
		// the moon's ground is shaped to match its picture, so the picture may come in much nearer
		float far_off = map_grey ? smoothstep(0.5, 4.0, px) : smoothstep(3.0, 14.0, px);
		if (far_off > 0.0) {
			vec3 d = normalize(planet_pos);
			vec3 m = turned(d);
			vec2 at = vec2(atan(m.x, m.y) / 6.2831853 + 0.5, 0.5 - asin(clamp(m.z, -1.0, 1.0)) / 3.1415927);
			// picked by distance, not by screen slope, so no line shows where the picture wraps
			float texel = 6.2831853 * planet_radius / float(textureSize(planet_map, 0).x);
			vec3 painted = textureLod(planet_map, at, max(log2(px / texel), 0.0) + 0.3).rgb;
			// deep, rich orbital colour fidelity matching KSP2 (Ref Images 1 & 2)
			vec3 muted = mix(vec3(dot(painted, vec3(0.21, 0.72, 0.07))), painted, 0.88) * vec3(0.64, 0.69, 0.78);
			muted *= 1.0 - 0.24 * smoothstep(0.02, 0.2, painted.g - painted.r) * smoothstep(0.0, 0.08, painted.b - painted.r); // richer deep ocean blues
			// directional relief from finite differences along sun direction & perpendicular tangent
			vec3 s0 = normalize(sun_dir);
			vec3 along_s = normalize(s0 - d * dot(s0, d) + vec3(1e-5));
			vec3 perp_s = normalize(cross(d, along_s));
			float eps_tap = map_grey ? 0.0028 : 0.0040;
			vec3 n2 = turned(normalize(d + along_s * eps_tap));
			vec3 n3 = turned(normalize(d - along_s * eps_tap));
			vec2 at2 = vec2(atan(n2.x, n2.y) / 6.2831853 + 0.5, 0.5 - asin(clamp(n2.z, -1.0, 1.0)) / 3.1415927);
			vec2 at3 = vec2(atan(n3.x, n3.y) / 6.2831853 + 0.5, 0.5 - asin(clamp(n3.z, -1.0, 1.0)) / 3.1415927);
			float tap_lod = max(log2(px / texel), 0.0);
			float rise = dot(textureLod(planet_map, at2, tap_lod).rgb - textureLod(planet_map, at3, tap_lod).rgb, vec3(0.33));
			float is_sea_mask = map_has_sea ? smoothstep(0.0, 0.06, dot(painted, sea_key)) : 0.0;
			muted *= clamp(1.0 - rise * (map_grey ? 4.4 : 2.8) * (1.0 - is_sea_mask), 0.48, 1.52);
			if (!map_has_sea && !map_grey) {
				muted = painted * 0.80; // a dry world keeps its own warm colour
			}
			if (map_colour > 0.0) {
				muted = painted * map_colour; // an alien world keeps its own colours
			}
			if (map_grey) {
				// airless cratered moon (Ref Image 3): crisp sunlit regolith + sculptural crater relief + dark night side
				vec3 n4 = turned(normalize(d + perp_s * eps_tap));
				vec2 at4 = vec2(atan(n4.x, n4.y) / 6.2831853 + 0.5, 0.5 - asin(clamp(n4.z, -1.0, 1.0)) / 3.1415927);
				float side_rise = dot(textureLod(planet_map, at4, tap_lod).rgb - painted, vec3(0.33));
				float crater_bump = clamp(1.0 - rise * 3.0 + side_rise * 0.9, 0.42, 1.62);
				float micro_grain = 1.0 + (mid * 0.35 + small * 0.45 + fine * 0.55);
				float grey = dot(painted, vec3(0.24, 0.68, 0.08)) * 0.96 * crater_bump * micro_grain;
				float moon_lit = mix(0.025, 1.0, smoothstep(-0.04, 0.28, dot(up, s0)));
				muted = vec3(grey) * vec3(1.0, 0.99, 0.97) * moon_lit;
			}
			ALBEDO = mix(ALBEDO, muted, far_off);
			float cloud_shade = 0.0;
			if (has_clouds) {
				// crisp soft shadows under the clouds, shifted away from the sun
				vec3 s = normalize(sun_dir);
				vec3 c = turned(normalize(d + (s - d * dot(s, d)) * 0.045));
				vec2 cat = vec2(atan(c.x, c.y) / 6.2831853 + 0.5, 0.5 - asin(clamp(c.z, -1.0, 1.0)) / 3.1415927);
				vec3 cloudy = textureLod(cloud_picture, cat, 1.0).rgb;
				vec3 clear = textureLod(planet_map, cat, 1.0).rgb;
				cloud_shade = clamp((min(cloudy.r, min(cloudy.g, cloudy.b)) - min(clear.r, min(clear.g, clear.b))) * 1.6, 0.0, 1.0) * smoothstep(0.14, 0.36, min(cloudy.r, min(cloudy.g, cloudy.b))); // not from shores
				ALBEDO *= 1.0 - cloud_shade * 0.58 * far_off;
			}
			if (map_has_sea) water = mix(water, smoothstep(0.0, 0.06, dot(painted, sea_key)) * (1.0 - smoothstep(0.3, 0.6, painted.r)), far_off);
		}
	}
	ROUGHNESS = mix(1.0, mix(0.16, 0.6, from_space), water);
	SPECULAR = mix(0.0, mix(0.55, 0.12, from_space), water); // soil has no glancing shine
	RADIANCE = vec4(0.0, 0.0, 0.0, 1.0 - water * (1.0 - from_space)); // only a nearby sea mirrors the sky
	// the sea is level: without this the slope of the shore tilts whole triangles into mirrors
	NORMAL = normalize(mix(NORMAL, (VIEW_MATRIX * vec4(up, 0.0)).xyz, water));
	float ripple = (1.0 - smoothstep(1.0, 6.0, px)) * water;
	vec3 wave = vec3(noise(planet_pos / 7.0 + TIME * 0.25), noise(planet_pos / 7.0 + 19.0 - TIME * 0.2),
			noise(planet_pos / 7.0 + 47.0 + TIME * 0.22)) - 0.5;
	NORMAL = normalize(NORMAL + (VIEW_MATRIX * vec4(wave, 0.0)).xyz * 0.35 * ripple);

	// haze: the further the eye looks through low air, the bluer and paler the ground
	vec3 to_eye = CAMERA_POSITION_WORLD - (planet_center + planet_pos);
	float dist = length(to_eye);
	float steep = max(abs(dot(to_eye / dist, up)), 0.12);
	float low_path = min(dist, 1100.0 / steep);
	float thin = mix(1.0, 0.75, smoothstep(1000.0, 8000.0, camera_height));
	float haze = (1.0 - exp(-low_path * thin / 17000.0)) * haze_amount;
	float day = smoothstep(-0.15, 0.3, dot(up, normalize(sun_dir)));
	// seen from space the night is truly black, and the ground washes into pale blue at the edge
	vec3 s_norm = normalize(sun_dir);
	vec3 v_norm = to_eye / max(dist, 0.001);
	float night = mix(1.0, smoothstep(-0.06, 0.36, dot(up, s_norm)), from_space * haze_amount);
	float grazing = pow(1.0 - clamp(dot(v_norm, up), 0.0, 1.0), 2.4) * from_space * haze_amount;
	haze = mix(haze, 0.86, grazing);
	ALBEDO *= (1.0 - haze) * night;
	SPECULAR *= (1.0 - haze) * night;

	// Analytical smooth orbital ocean solar glint (zero triangle seams — Ref Image 2!)
	vec3 h_vec = normalize(v_norm + s_norm);
	float ndh = max(dot(up, h_vec), 0.0);
	float glint_core = pow(ndh, 64.0) * 0.95;
	float glint_broad = pow(ndh, 10.0) * 0.24;
	float ocean_glint = (glint_core + glint_broad) * water * from_space * day * smoothstep(-0.02, 0.25, dot(up, s_norm));

	// Subtle warm amber night-side city lights on Terra lowlands
	vec3 city_lights = vec3(0.0);
	if (has_clouds && map_has_sea) {
		float night_mask = smoothstep(0.06, -0.22, dot(up, s_norm)) * (1.0 - water) * from_space;
		if (night_mask > 0.01) {
			float cluster = smoothstep(0.62, 0.84, noise(planet_pos / 900.0 + 7.0));
			float dots = smoothstep(0.60, 0.90, noise(planet_pos / 110.0 + 23.0));
			city_lights = vec3(1.0, 0.72, 0.32) * (cluster * dots * night_mask * 0.52);
		}
	}

	EMISSION = mix(haze_color, vec3(0.54, 0.78, 1.0), grazing) * haze * day * 0.62
		+ vec3(1.0, 0.95, 0.86) * ocean_glint * (1.0 - grazing * 0.45)
		+ city_lights;
	// along very thin slivers every blended value can come out broken (not a number), and the
	// glow then blows that into a glaring white blot: give such pixels plain safe values
	if (any(isnan(COLOR))) {
		ALBEDO = vec3(0.02, 0.06, 0.14);
		EMISSION = vec3(0.0);
		NORMAL = vec3(0.0, 0.0, 1.0);
		ROUGHNESS = 1.0;
		SPECULAR = 0.0;
		RADIANCE = vec4(0.0, 0.0, 0.0, 1.0);
	}
}
