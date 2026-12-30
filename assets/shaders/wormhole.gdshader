shader_type canvas_item;

// Camera effects laid over the 3D view during a wormhole leap: rushing radial blur with colour
// fringes towards the point we fly to, a white flash, darkened corners and cinema bars.
uniform sampler2D screen_tex : hint_screen_texture, filter_linear_mipmap;
uniform vec2 focus = vec2(0.5, 0.5);  // screen point the blur streams away from
uniform float blur = 0.0;              // 0..1
uniform float fringe = 0.0;            // colour split 0..1
uniform float flash = 0.0;             // 0..1 white-out
uniform float vignette = 0.0;          // 0..1
uniform float bars = 0.0;              // 0..1 cinema bars sliding in
uniform float aspect = 1.6;
uniform float time_s = 0.0;

float hash(vec2 p) { return fract(sin(dot(p, vec2(12.9898, 78.233))) * 43758.5453); }

void fragment() {
	vec2 uv = SCREEN_UV;
	vec2 d = uv - focus;
	vec3 col = vec3(0.0);
	float jitter = hash(uv * 913.0 + time_s) * 0.5;
	const int N = 14;
	for (int i = 0; i < N; i++) {
		float k = (float(i) + jitter) / float(N);
		float s = 1.0 - blur * 0.16 * k;
		float f = fringe * 0.012 * k;
		col.r += textureLod(screen_tex, focus + d * (s + f), 0.0).r;
		col.g += textureLod(screen_tex, focus + d * s, 0.0).g;
		col.b += textureLod(screen_tex, focus + d * (s - f), 0.0).b;
	}
	col /= float(N);
	// darker corners
	vec2 v = (uv - 0.5) * vec2(aspect, 1.0);
	col *= 1.0 - vignette * smoothstep(0.35, 1.05, length(v));
	// flash, warm white
	col = mix(col, vec3(1.0, 0.97, 0.92), clamp(flash, 0.0, 1.0));
	// cinema bars, 2.39:1 when fully in
	float bar_h = bars * max(0.0, 0.5 - aspect / 2.39 * 0.5);
	if (uv.y < bar_h || uv.y > 1.0 - bar_h) {
		col = vec3(0.0);
	}
	COLOR = vec4(col, 1.0);
}
