shader_type canvas_item;

// Paints a whole world as one flat map (longitude across, latitude down). The height picture comes
// from the game's own terrain, so coasts and mountains sit where the ground really has them.
uniform sampler2D height_map : filter_linear, repeat_enable; // metres in red
uniform vec3 offset = vec3(0.0); // where in the noise this world lives
uniform float amp = 150.0;
uniform bool has_sea = false;
uniform bool has_air = false;
uniform sampler2D biome_map : filter_linear, repeat_enable; // ground colours from the biome engine
uniform bool has_biomes = false;
uniform vec3 low_colour = vec3(0.1, 0.2, 0.4);
uniform vec3 mid_colour = vec3(0.3, 0.4, 0.2);
uniform vec3 high_colour = vec3(0.5, 0.4, 0.3);
uniform vec3 peak_colour = vec3(0.9);

float hash(vec3 p) { p = fract(p * 0.3183099 + 0.1); p *= 17.0; return fract(p.x * p.y * p.z * (p.x + p.y + p.z)); }
float noise(vec3 p) {
	vec3 i = floor(p); vec3 f = fract(p); f = f * f * (3.0 - 2.0 * f);
	return mix(mix(mix(hash(i), hash(i + vec3(1,0,0)), f.x), mix(hash(i + vec3(0,1,0)), hash(i + vec3(1,1,0)), f.x), f.y),
			mix(mix(hash(i + vec3(0,0,1)), hash(i + vec3(1,0,1)), f.x), mix(hash(i + vec3(0,1,1)), hash(i + vec3(1,1,1)), f.x), f.y), f.z);
}
float fbm(vec3 p) {
	float sum = 0.0;
	float a = 0.5;
	for (int i = 0; i < 6; i++) {
		sum += noise(p) * a;
		p = p * 2.13 + 1.7;
		a *= 0.52;
	}
	return sum;
}
float ridges(vec3 p) {
	float sum = 0.0;
	float a = 0.55;
	for (int i = 0; i < 5; i++) {
		float n = 1.0 - abs(noise(p) * 2.0 - 1.0);
		sum += n * n * a;
		p = p * 2.2 + 3.1;
		a *= 0.5;
	}
	return sum;
}
// one size of crater: a dark bowl with a bright rim, in some of the cells
float craters(vec3 p) {
	vec3 cell = floor(p);
	float mark = 0.0;
	for (int x = -1; x <= 1; x++) for (int y = -1; y <= 1; y++) for (int z = -1; z <= 1; z++) {
		vec3 c = cell + vec3(float(x), float(y), float(z));
		if (hash(c + 7.3) > 0.45) continue;
		vec3 centre = c + vec3(hash(c), hash(c + 19.1), hash(c + 41.7));
		float size = 0.18 + 0.34 * hash(c + 3.9);
		float d = length(p - centre) / size;
		if (d < 1.5) {
			mark += exp(-pow((d - 1.0) * 6.0, 2.0)) * 0.7 - smoothstep(1.0, 0.5, d) * 0.45;
		}
	}
	return mark;
}

void fragment() {
	float lon = (UV.x - 0.5) * 6.2831853;
	float lat = (0.5 - UV.y) * 3.1415927;
	vec3 m = vec3(sin(lon) * cos(lat), cos(lon) * cos(lat), sin(lat)); // poles on z
	vec3 p = m + offset;
	vec3 warp = vec3(fbm(p * 3.0), fbm(p * 3.0 + 5.2), fbm(p * 3.0 + 9.4)) - 0.5;
	// ragged the edges of the height picture, which is coarser than this map
	vec2 jag = (vec2(fbm(p * 45.0), fbm(p * 45.0 + 8.0)) - 0.5) * 0.008;
	vec2 at = UV + jag;
	float h = texture(height_map, at).r;
	float east = texture(height_map, at + vec2(0.004, 0.0)).r;
	float north = texture(height_map, at - vec2(0.0, 0.008)).r;

	float moist = fbm(p * 4.0 + warp * 3.0);
	float grain = fbm(p * 40.0 + warp * 8.0);
	float rough = ridges(p * 9.0 + warp * 4.0);
	float height = clamp((h + amp * 0.35) / (amp * 1.0), 0.0, 1.0);

	vec3 colour = mix(mid_colour, high_colour, smoothstep(0.25, 0.75, height + (moist - 0.5) * 0.9));
	colour = mix(colour, mid_colour * (has_air ? vec3(0.55, 0.62, 0.55) : vec3(0.58)), smoothstep(0.5, 0.68, moist)); // dark growth or dust seas
	colour = mix(colour, high_colour * vec3(1.25, 1.12, 0.92), smoothstep(0.48, 0.30, moist)); // dry plains
	colour = mix(colour, peak_colour, smoothstep(0.90, 1.15, height + rough * 0.25) * (has_air ? 1.0 : 0.35));
	colour *= has_air ? 0.72 + 0.56 * grain : 0.86 + 0.28 * grain;
	colour *= 1.0 + (rough - 0.5) * 0.35 * smoothstep(0.2, 0.6, height);
	// light from the north-west picks out slopes
	float slope = clamp(((h - east) + (h - north)) / (amp * 0.22), -1.0, 1.0);
	colour *= 1.0 + slope * 0.35;

	if (has_biomes) {
		// the biomes decide the colour; the painting adds grain, ridges and slope light
		colour = texture(biome_map, at + warp.xy * 0.012).rgb;
		colour *= 0.82 + 0.36 * grain;
		colour *= 1.0 + (rough - 0.5) * 0.3 * smoothstep(0.2, 0.6, height);
		colour *= 1.0 + slope * 0.3;
	}

	if (!has_air) {
		float mark = craters(p * 4.0 + warp * 0.3) + craters(p * 11.0 + 4.0) * 0.8 + craters(p * 30.0 + 9.0) * 0.5;
		colour *= clamp(1.0 + mark * 0.85, 0.35, 1.7);
		colour *= 1.0 - smoothstep(0.52, 0.64, fbm(p * 2.2 + warp * 2.0)) * 0.35;
	} else if (!has_sea && !has_biomes) {
		// wind bands and long cracks across a dry world
		float band = noise(vec3(m.z * 9.0 + warp.x * 5.0, warp.y * 3.0, offset.x));
		colour *= 0.82 + 0.36 * band;
		float crack = 1.0 - abs(noise(p * 6.0 + warp * 6.0) * 2.0 - 1.0);
		colour *= 1.0 - smoothstep(0.93, 0.99, crack) * 0.3;
	}

	if (has_sea) {
		// shallows where land is near
		float near_land = 0.0;
		for (int i = 0; i < 8; i++) {
			float a = float(i) * 0.785398;
			near_land += step(0.6, texture(height_map, at + vec2(cos(a) * 0.006, sin(a) * 0.012)).r);
		}
		near_land /= 8.0;
		vec3 sea = low_colour * (0.55 + 0.35 * fbm(p * 5.0 + warp * 4.0));
		sea = mix(sea, low_colour * 1.25 + vec3(0.02, 0.14, 0.12), smoothstep(0.0, 0.6, near_land) * 0.8);
		float wet = 1.0 - smoothstep(0.2, 1.4, h);
		vec3 sand = mix(high_colour, vec3(0.82, 0.74, 0.55), 0.5);
		if (!has_biomes) colour = mix(colour, sand, (1.0 - smoothstep(1.0, 7.0, h)) * 0.7);
		colour = mix(colour, sea, wet);
		// thin rivers over the low land
		float river = 1.0 - abs(noise(p * 11.0 + warp * 9.0) * 2.0 - 1.0);
		colour = mix(colour, sea * 1.2, smoothstep(0.965, 0.99, river) * (1.0 - wet) * (1.0 - smoothstep(0.25, 0.6, height)));
	}

	if (has_air && !has_biomes) {
		float cold = abs(m.z) + (fbm(p * 8.0) - 0.5) * 0.3 + (fbm(p * 30.0) - 0.5) * 0.12;
		float ice = smoothstep(0.89, 0.94, cold);
		colour = mix(colour, vec3(0.90, 0.93, 0.97) * (0.85 + 0.2 * grain), ice);
	}
	COLOR = vec4(clamp(colour, 0.0, 1.0), 1.0);
}
