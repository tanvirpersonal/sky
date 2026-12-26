shader_type spatial;

uniform float surf_roughness = 0.9;

varying vec3 local_pos;

void vertex() {
	local_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz - NODE_POSITION_WORLD;
}

float hash(vec3 p) { return fract(sin(dot(p, vec3(127.1, 311.7, 74.7))) * 43758.5453); }
float noise(vec3 p) {
	vec3 i = floor(p); vec3 f = fract(p); f = f * f * (3.0 - 2.0 * f);
	return mix(mix(mix(hash(i), hash(i + vec3(1,0,0)), f.x), mix(hash(i + vec3(0,1,0)), hash(i + vec3(1,1,0)), f.x), f.y),
			mix(mix(hash(i + vec3(0,0,1)), hash(i + vec3(1,0,1)), f.x), mix(hash(i + vec3(0,1,1)), hash(i + vec3(1,1,1)), f.x), f.y), f.z);
}

void fragment() {
	float water = 1.0 - COLOR.a;
	// ground grain at two scales, faded out before it can shimmer
	float px = length(fwidth(local_pos));
	float grain = (noise(local_pos / 3.0) - 0.5) * (1.0 - smoothstep(0.6, 1.8, px))
			+ (noise(local_pos / 28.0) - 0.5) * (1.0 - smoothstep(6.0, 16.0, px));
	float meadow = (noise(local_pos / 90.0) - 0.5) * (1.0 - smoothstep(20.0, 50.0, px));
	ALBEDO = COLOR.rgb * (1.0 + (grain * 0.55 + meadow * 0.45) * (1.0 - water));
	ROUGHNESS = mix(surf_roughness, 0.22, water);
	SPECULAR = mix(0.12, 0.6, water);
}
