shader_type canvas_item;

// The tunnel seen while leaping: rings and streaks of light rushing outwards from the middle.
uniform float amount = 0.0; // 0 nothing, 1 the tunnel fills the screen
uniform float travel = 0.0;
uniform float aspect = 1.6;

float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float noise(vec2 p, float wrap) {
	vec2 i = floor(p); vec2 f = fract(p); f = f * f * (3.0 - 2.0 * f);
	float a = mod(i.x, wrap); float b = mod(i.x + 1.0, wrap);
	return mix(mix(hash(vec2(a, i.y)), hash(vec2(b, i.y)), f.x), mix(hash(vec2(a, i.y + 1.0)), hash(vec2(b, i.y + 1.0)), f.x), f.y);
}

void fragment() {
	vec2 p = (UV - 0.5) * vec2(aspect, 1.0);
	float r = max(length(p), 0.002);
	float a = atan(p.y, p.x) / 6.2831853 + 0.5;
	float depth = 0.28 / r; // far end of the tunnel is in the middle
	float twist = a + depth * 0.09 + travel * 0.05;
	float cloud = noise(vec2(twist * 8.0, depth * 2.0 + travel * 3.0), 8.0) * 0.6
			+ noise(vec2(twist * 24.0, depth * 5.0 + travel * 7.0), 24.0) * 0.4;
	float streak = pow(noise(vec2(twist * 140.0, depth * 0.7 + travel * 9.0), 140.0), 6.0);
	vec3 col = mix(vec3(0.02, 0.0, 0.09), vec3(0.34, 0.12, 0.85), smoothstep(0.35, 0.75, cloud));
	col = mix(col, vec3(0.1, 0.8, 1.0), smoothstep(0.62, 0.9, cloud));
	col += vec3(0.8, 0.9, 1.0) * streak * 2.2;
	col *= smoothstep(0.02, 0.35, r);
	col += vec3(0.85, 0.9, 1.0) * exp(-r * r * 90.0); // light at the far end
	// opens from the middle outwards
	float cover = smoothstep(amount * 1.5 - 0.02, amount * 1.5 - 0.3, r) * step(0.001, amount);
	cover = max(cover, smoothstep(0.85, 1.0, amount));
	COLOR = vec4(col, cover);
}
