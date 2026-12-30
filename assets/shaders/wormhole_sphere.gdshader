shader_type spatial;
render_mode unshaded, cull_front, depth_draw_never, fog_disabled, shadows_disabled;

// Relativistic spherical wormhole (Morris-Thorne / Ellis gravitational lensing):
//  - Outside the throat (u >= 1): deep black space with background stars and distant worlds
//    gravitationally bent into delicate concentric tangential Einstein arcs around the orb.
//  - Inside the throat (u < 1): crystal-clear convex gravitational portal revealing the fiery
//    golden nebula & star clusters of the destination galaxy, wrapping smoothly at the limb
//    with a glassy translucent photon edge and subtle dark emerald-teal curved bands up close.
// All azimuthal noise uses periodic sin/cos coordinates -> strictly zero 9-o'clock seam.

uniform float throat_radius = 62.0;
uniform float halo_scale = 3.2;
uniform float lens_strength = 1.0;
uniform float reveal = 1.0;
uniform float flash = 0.0;
uniform float time_s = 0.0;
uniform float rim_teal_mix = 0.45;

uniform sampler2D screen_tex : hint_screen_texture, filter_linear_mipmap, repeat_disable;
uniform sampler2D depth_tex : hint_depth_texture, filter_nearest, repeat_disable;

uniform sampler2D near_map : source_color, filter_linear, repeat_enable;
uniform mat3 near_turn = mat3(1.0);
uniform float near_gain = 0.22;

uniform sampler2D far_map : source_color, filter_linear, repeat_enable;
uniform mat3 far_turn = mat3(1.0);
uniform float far_gain = 1.38;
uniform vec3 far_tint : source_color = vec3(1.12, 0.96, 0.82);

float hash31(vec3 p) {
	p = fract(p * vec3(443.8975, 397.2973, 491.1871));
	p += dot(p, p.yxz + 19.19);
	return fract((p.x + p.y) * p.z);
}

float hash21(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

// Seamless periodic value noise in x with integer period `per` (zero discontinuity across -PI/+PI!)
float wnoise(vec2 q, float per) {
	vec2 i = floor(q);
	vec2 f = fract(q);
	f = f * f * (3.0 - 2.0 * f);
	float a = mod(i.x, per);
	float b = mod(i.x + 1.0, per);
	return mix(
		mix(hash21(vec2(a, i.y)), hash21(vec2(b, i.y)), f.x),
		mix(hash21(vec2(a, i.y + 1.0)), hash21(vec2(b, i.y + 1.0)), f.x),
		f.y
	);
}

float wfbm(vec2 q, float per) {
	float v = 0.0;
	float a = 0.5;
	for (int i = 0; i < 4; i++) {
		v += a * wnoise(q, per);
		q *= 2.0;
		per *= 2.0;
		a *= 0.5;
	}
	return v;
}

// Cube-face procedural starfield matching starfield_sky.gdshader;
// evaluated in gravitationally bent direction space so stars stretch naturally into curved arcs!
vec3 stars(vec3 dir, float cells, float chance, float power, float px, float size) {
	vec3 a = abs(dir);
	float face;
	vec2 uv;
	float major;
	if (a.x >= a.y && a.x >= a.z) { face = dir.x > 0.0 ? 0.0 : 1.0; uv = dir.yz / a.x; major = a.x; }
	else if (a.y >= a.z) { face = dir.y > 0.0 ? 2.0 : 3.0; uv = dir.xz / a.y; major = a.y; }
	else { face = dir.z > 0.0 ? 4.0 : 5.0; uv = dir.xy / a.z; major = a.z; }
	vec2 g = uv * cells;
	vec2 cell = floor(g);
	vec3 key = vec3(cell, face * 17.0 + cells);
	if (hash31(key) > chance) {
		return vec3(0.0);
	}
	vec2 at = 0.15 + 0.7 * vec2(hash31(key + 3.1), hash31(key + 7.7));
	float d = length(g - cell - at) / cells * major * major / px;
	float mag = pow(hash31(key + 11.3), power);
	float radius = size * (0.42 + 0.72 * mag);
	float core = 1.0 - smoothstep(radius - 0.5, radius + 0.6, d);
	float halo = exp(-d * d / max(radius * radius * 4.5, 0.04)) * 0.12 * step(1.15, size) * mag;
	float warm = hash31(key + 19.9);
	vec3 tint = warm < 0.5
		? mix(vec3(0.72, 0.84, 1.0), vec3(1.0), warm * 2.0)
		: mix(vec3(1.0), vec3(1.0, 0.82, 0.60), warm * 2.0 - 1.0);
	return tint * (core * (0.03 + mag) + halo);
}

vec2 equirect(vec3 d) {
	return vec2(atan(d.x, -d.z) / TAU + 0.5, acos(clamp(d.y, -1.0, 1.0)) / PI);
}

vec3 sky_near(vec3 d, float px, float arc_boost) {
	vec3 dd = near_turn * d;
	// Keep exterior space velvety black (suppress bright nebula smearing into rings, keep crisp stars!)
	vec3 tex = textureLod(near_map, equirect(dd), 0.0).rgb;
	vec3 c = pow(max(tex, vec3(0.0)), vec3(1.55)) * near_gain;
	vec3 pts = stars(dd, 105.0, 0.055, 3.8, px, 0.75) * 0.65
		+ stars(dd, 38.0, 0.060, 2.9, px, 1.05) * 1.30
		+ stars(dd, 13.0, 0.095, 2.2, px, 1.25) * 1.95;
	return c + pts * arc_boost;
}

vec3 sky_far(vec3 d, float px) {
	vec3 dd = far_turn * d;
	vec3 tex = textureLod(far_map, equirect(dd), 0.0).rgb;
	// Rich warm Interstellar nebula glow with deep velvety dark dust canyons
	vec3 neb = pow(max(tex, vec3(0.0)), vec3(1.12)) * far_gain * far_tint;
	vec3 pts = stars(dd, 135.0, 0.085, 3.1, px, 0.76) * 0.85
		+ stars(dd, 42.0, 0.075, 2.6, px, 1.12) * 1.50
		+ stars(dd, 15.0, 0.090, 2.2, px, 1.28) * 1.90;
	return neb + pts;
}

vec3 rot(vec3 v, vec3 k, float a) {
	float c = cos(a);
	float s = sin(a);
	return v * c + cross(k, v) * s + k * dot(k, v) * (1.0 - c);
}

void fragment() {
	vec3 cam = CAMERA_POSITION_WORLD;
	vec3 wpos = (INV_VIEW_MATRIX * vec4(VERTEX, 1.0)).xyz;
	vec3 dir = normalize(wpos - cam);
	vec3 centre = NODE_POSITION_WORLD;
	vec3 oc = centre - cam;
	float dist_c = length(oc);
	float t = dot(oc, dir);
	float b = t > 0.0 ? length(oc - dir * t) : dist_c;

	float R = max(throat_radius * max(reveal, 0.001), 0.001);
	float H = throat_radius * halo_scale;
	float px_raw = max(length(fwidth(dir)) * 0.7, 0.00022);

	vec3 cn = oc / max(dist_c, 0.0001);
	vec3 axis = normalize(cross(dir, cn) + vec3(1e-6, 0.0, 0.0));
	vec3 e1 = normalize(cross(cn, abs(cn.y) < 0.95 ? vec3(0.0, 1.0, 0.0) : vec3(1.0, 0.0, 0.0)));
	vec3 e2 = cross(e1, cn);
	float az = atan(dot(dir, e2), dot(dir, e1));
	float az01 = az / TAU + 0.5; // seamless [0..1) periodic angle

	vec3 col = vec3(0.0);
	float alpha = 1.0;
	float u = b / R;

	if (u >= 1.0) {
		// ---- EXTERIOR GRAVITATIONAL LENSING HALO (Refs 1, 3, 4) ----
		float edge = clamp(b / H, 0.0, 1.0);
		float fade = pow(max(1.0 - edge * edge, 0.0), 2.1);

		// Clean Ellis deflection: creates delicate concentric curved star-arcs in deep black space
		// without turning the background into chunky bright rings!
		float log_wrap = log(1.0 + 0.26 / (u - 1.0 + 0.022));
		float alpha_bend = lens_strength * reveal * (0.58 / u + 0.20 * log_wrap) * fade;
		alpha_bend *= smoothstep(-0.15 * dist_c, 0.08 * dist_c, t);

		vec3 bent = rot(dir, axis, alpha_bend);
		// Keep radial width crisp while letting tangential Einstein stretching draw sleek curved arcs
		float px_lens = mix(px_raw, clamp(length(fwidth(bent)) * 0.42, px_raw, px_raw * 2.0), 0.22);
		float arc_boost = 1.0 + 0.70 * exp(-(u - 1.0) * 2.6) * reveal;

		vec3 behind = sky_near(bent, px_lens, arc_boost);

		// Depth-safe background planet lensing (never duplicates foreground spacecraft!)
		vec4 clip = PROJECTION_MATRIX * (VIEW_MATRIX * vec4(cam + bent * max(dist_c * 2.0, 2000.0), 1.0));
		vec2 suv = clip.xy / max(clip.w, 0.0001) * 0.5 + 0.5;
		bool on_screen = clip.w > 0.0 && suv.x > 0.004 && suv.x < 0.996 && suv.y > 0.004 && suv.y < 0.996;
		if (on_screen) {
			float raw_d = textureLod(depth_tex, suv, 0.0).r;
			bool is_sky = (raw_d <= 0.00002) || (raw_d >= 0.99998);
			if (!is_sky) {
				vec4 vp = INV_PROJECTION_MATRIX * vec4(suv * 2.0 - 1.0, raw_d, 1.0);
				float scene_z = -vp.z / max(abs(vp.w), 1e-6);
				if (scene_z > dist_c + throat_radius * 0.25) {
					vec3 scr = textureLod(screen_tex, suv, 0.0).rgb;
					float keep = smoothstep(0.0, 0.06, min(min(suv.x, 1.0 - suv.x), min(suv.y, 1.0 - suv.y)));
					behind = mix(behind, scr, keep);
				}
			}
		}

		// Subtle silky dark emerald-teal curved lensing ribbon tight outside rim at close range (Ref 3)
		float near_rim = exp(-(u - 1.0) * 10.5);
		float silky = wfbm(vec2(az01 * 6.0 + time_s * 0.01, (u - 1.0) * 16.0), 6.0);
		float gossamer = pow(wnoise(vec2(az01 * 12.0, (u - 1.0) * 48.0), 12.0), 4.0) * exp(-(u - 1.0) * 9.0);
		vec3 teal_veil = vec3(0.035, 0.125, 0.095) * smoothstep(0.25, 0.85, silky) * near_rim * rim_teal_mix;
		vec3 gossamer_arc = vec3(0.75, 0.82, 0.78) * gossamer * (0.28 + 0.45 * rim_teal_mix);

		// Razor-thin, understated glassy crystal edge at u = 1.0 (NOT a thick white neon ring!)
		float glass_rim = exp(-pow((u - 1.0) / 0.0085, 2.0));
		float soft_aureole = exp(-(u - 1.0) * 7.5) * 0.032 * fade;

		col = behind + teal_veil + gossamer_arc + vec3(0.95, 0.90, 0.82) * (glass_rim * 0.28 + soft_aureole) * reveal;
		alpha = smoothstep(1.0, 0.96, edge);
	} else {
		// ---- INTERIOR CRYSTAL PORTAL: DESTINATION GALAXY (u < 1, Refs 1, 3, 4) ----
		vec3 side = dir - cn * dot(dir, cn);
		float sl = length(side);
		side = sl > 1e-6 ? side / sl : e1;

		// Smooth zero-at-origin relativistic throat transmission (ZERO center pinch!)
		float log0 = log(1.0 + 0.22 / 1.018);
		float log_u = log(1.0 + 0.22 / (1.0 - u + 0.018)) - log0;
		float theta_far = PI * 0.56 * pow(u, 1.32) + 0.34 * log_u;
		vec3 fdir = cn * cos(theta_far) + side * sin(theta_far);

		float px_far = px_raw * (1.0 + 2.2 * u * u);
		col = sky_far(fdir, px_far);

		// Secondary softly magnified warm nebula layer (gives Refs 1 & 3's lush full-orb golden glow)
		vec3 fdir2 = cn * cos(theta_far * 0.62) + side * sin(theta_far * 0.62);
		vec3 soft_neb = textureLod(far_map, equirect(far_turn * fdir2), 2.0).rgb * far_tint;
		col += pow(max(soft_neb, vec3(0.0)), vec3(1.25)) * 0.42 * (1.0 - smoothstep(0.65, 1.0, u));

		// Smooth, dark silky curved gravitational lensing bands hugging the inner perimeter (Ref 3)
		float rim = smoothstep(0.72, 1.0, u);
		float tight_rim = smoothstep(0.88, 1.0, u);
		float silky_in = wfbm(vec2(az01 * 5.0 - time_s * 0.008, pow(u, 2.5) * 14.0), 5.0);
		float shear_ring = smoothstep(0.35, 0.90, wnoise(vec2(az01 * 8.0, (1.0 - u) * 34.0), 8.0));

		// Deep glossy emerald-teal horizon tint & wrapped faint galaxy streaks (Ref 3)
		vec3 dark_teal = vec3(0.025, 0.11, 0.075) * (0.45 + 0.85 * silky_in) * rim_teal_mix;
		col = mix(col, col * 0.65 + dark_teal, rim * (0.30 + 0.48 * rim_teal_mix));

		// Faint wrapped reflection of our own sky right along the glassy edge
		vec3 ndir = rot(dir, axis, lens_strength * (1.2 + 1.0 * tight_rim));
		vec3 near_wrap = sky_near(ndir, px_raw * 2.0, 1.15);
		col = mix(col, max(col, near_wrap * 0.85), tight_rim * 0.38);

		// Delicate curved gossamer light filaments along the inner rim (never dotty!)
		col += vec3(0.85, 0.88, 0.82) * shear_ring * tight_rim * (0.14 + 0.18 * rim_teal_mix);

		// Subtle optical glass-sphere vignette trough just inside the limb + crisp thin crystal rim
		float trough = exp(-pow((u - 0.955) / 0.042, 2.0));
		col *= (1.0 - 0.42 * trough);
		float inner_glass_rim = exp(-pow((1.0 - u) / 0.009, 2.0));
		col += vec3(0.96, 0.92, 0.84) * inner_glass_rim * 0.34 * reveal;
	}

	// Opening / closing / throat-entry warm flash
	col += vec3(1.0, 0.96, 0.88) * flash * (exp(-u * u * 1.4) * 3.8 + 0.45 * exp(-u * 0.7));

	ALBEDO = col;
	ALPHA = alpha;
}
