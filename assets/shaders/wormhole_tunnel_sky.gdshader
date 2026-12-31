shader_type sky;

// Inside the Interstellar-inspired wormhole bulk transit (matching Ref 2 & Ref 5):
// - Deep glossy obsidian & curved liquid-glass spacetime walls (NO rigid straight laser spokes!).
// - Broad, sweeping, motion-smeared diagonal sheets of blazing warm-white & golden light
//   flowing past left and right (Ref 2), plus a dramatic jagged incandescent white-gold
//   caustic light river ripping along the lower-right curved wall straight into the throat (Ref 5).
// - Ahead along travel_axis: a dark glossy refractive lensing sphere encircled by an
//   asymmetric shimmering golden-white beaded caustic arc (Ref 2), dilating open near exit
//   to reveal the fiery destination galaxy (with zero center pinch!).

uniform vec3 travel_axis = vec3(0.0, 0.0, -1.0);
uniform float time_s = 0.0;
uniform float progress = 0.0;   // 0 just entered .. 1 emerging into new galaxy
uniform float speed = 1.0;
uniform float intensity = 1.0;

uniform sampler2D near_map : source_color, filter_linear, repeat_enable;
uniform mat3 near_turn = mat3(1.0);
uniform sampler2D far_map : source_color, filter_linear, repeat_enable;
uniform mat3 far_turn = mat3(1.0);
uniform vec3 far_tint : source_color = vec3(1.12, 0.96, 0.82);

float hash11(float p) { return fract(sin(p * 127.1) * 43758.5453); }
float hash21(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }

float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(
		mix(hash21(i), hash21(i + vec2(1.0, 0.0)), f.x),
		mix(hash21(i + vec2(0.0, 1.0)), hash21(i + vec2(1.0, 1.0)), f.x),
		f.y
	);
}

float wnoise(vec2 q, float p) {
	vec2 i = floor(q);
	vec2 f = fract(q);
	f = f * f * (3.0 - 2.0 * f);
	float a = mod(i.x, p);
	float b = mod(i.x + 1.0, p);
	return mix(
		mix(hash21(vec2(a, i.y)), hash21(vec2(b, i.y)), f.x),
		mix(hash21(vec2(a, i.y + 1.0)), hash21(vec2(b, i.y + 1.0)), f.x),
		f.y
	);
}

float wfbm(vec2 q, float p) {
	float v = 0.0;
	float a = 0.5;
	for (int i = 0; i < 4; i++) {
		v += a * wnoise(q, p);
		q *= 2.0;
		p *= 2.0;
		a *= 0.5;
	}
	return v;
}

float fbm2(vec2 q) {
	float v = 0.0;
	float a = 0.5;
	for (int i = 0; i < 4; i++) {
		v += a * vnoise(q);
		q = q * 2.05 + vec2(7.3, 13.1);
		a *= 0.5;
	}
	return v;
}

vec2 equirect(vec3 d) {
	return vec2(atan(d.x, -d.z) / TAU + 0.5, acos(clamp(d.y, -1.0, 1.0)) / PI);
}

vec3 sky_at(sampler2D m, mat3 turn, vec3 d) {
	return textureLod(m, equirect(turn * d), 0.0).rgb;
}

void sky() {
	vec3 dir = normalize(EYEDIR);
	vec3 ax = normalize(travel_axis);
	vec3 u1 = normalize(cross(ax, abs(ax.y) < 0.95 ? vec3(0.0, 1.0, 0.0) : vec3(1.0, 0.0, 0.0)));
	vec3 u2 = cross(ax, u1);
	float c = dot(dir, ax);
	float th = acos(clamp(c, -1.0, 1.0));
	float phi = atan(dot(dir, u2), dot(dir, u1));
	float phi01 = phi / TAU + 0.5;
	vec3 radial = normalize(dir - ax * c + u1 * 1e-5);

	if (AT_CUBEMAP_PASS) {
		float fwd = smoothstep(0.45, 1.0, c);
		float side_wave = pow(max(0.0, cos(phi - 0.65)), 4.0) * (1.0 - abs(c));
		COLOR = (vec3(0.025, 0.035, 0.045) + vec3(0.85, 0.72, 0.52) * (fwd * (0.4 + progress) + side_wave * 0.6)) * intensity;
	} else {
		float p = clamp(progress, 0.0, 1.0);
		// Throat starts compact & dark glossy ahead (Refs 2 & 5), then dilates smoothly in the final 30%
		float exit_r = mix(0.20, 1.15, pow(smoothstep(0.58, 1.0, p), 2.3));
		float entr_r = mix(0.35, 0.02, smoothstep(0.0, 0.45, p));
		float th_back = PI - th;

		// ---- CURVED LIQUID-GLASS SPACETIME WALLS (Refs 2 & 5) ----
		float span = max(PI - exit_r - entr_r, 0.05);
		float w = clamp((th - exit_r) / span, 0.0, 1.0); // 0 at exit throat .. 1 at entrance
		float z = 1.55 / max(th - exit_r * 0.78, 0.09) - 1.55 / max(PI - th, 0.14);
		float flow = time_s * 4.4 * speed;

		// Gentle curved helical spacetime warp (bends straight lines into organic liquid-glass curves!)
		float swirl = 0.24 * sin(z * 0.35 - flow * 0.18) + 0.14 * cos(th * 2.5 - time_s * 0.7);
		float phi_w = phi + swirl;
		float phi_w01 = fract(phi_w / TAU + 0.5);

		// Deep obsidian & dark glossy reflective steel-slate curved bulk
		float fold_n = wfbm(vec2(phi_w01 * 8.0, z * 0.26 - flow * 0.24), 8.0);
		float glass_n = wfbm(vec2(phi_w01 * 18.0 + fold_n * 0.35, z * 0.55 - flow * 0.45), 18.0);

		vec3 smear_far = sky_at(far_map, far_turn, normalize(ax * 0.35 + radial)) * far_tint;
		vec3 smear_near = sky_at(near_map, near_turn, normalize(-ax * 0.35 + radial));
		vec3 smear = mix(smear_near, smear_far, clamp(1.0 - w + (p - 0.5), 0.0, 1.0));

		// Pitch-black obsidian base with subtle curved blue-slate glass sheen & warped star clusters
		vec3 wall = vec3(0.002, 0.004, 0.007)
			+ vec3(0.014, 0.028, 0.038) * smoothstep(0.35, 0.85, fold_n)
			+ smear * (0.12 + 0.55 * pow(glass_n, 2.2));

		// Subtle glossy curved spacetime lens folds (dark mirror-like arcs wrapping around the tube!)
		float lens_arc = pow(0.5 + 0.5 * sin(th * 11.0 - time_s * 2.2 + fold_n * 5.0), 8.0);
		wall += vec3(0.18, 0.24, 0.30) * lens_arc * 0.35 * smoothstep(0.02, 0.35, w) * (1.0 - smoothstep(0.55, 0.92, w));

		// Soft curved star smudges rushing past (delicate, NOT hard laser spokes!)
		float star_smear = pow(wnoise(vec2(phi_w01 * 48.0, z * 0.35 - flow * 0.85), 48.0), 10.0) * 3.5
			+ pow(wnoise(vec2(phi_w01 * 22.0 + 0.3, z * 0.22 - flow * 0.55), 22.0), 9.0) * 2.8;
		vec3 sm_col = mix(vec3(0.75, 0.86, 1.0), vec3(1.0, 0.88, 0.68), wnoise(vec2(phi_w01 * 16.0, 2.0), 16.0));
		wall += sm_col * star_smear * smoothstep(0.05, 0.30, w) * 0.55;

		// ---- DRAMATIC SWEPT GOLDEN-WHITE CAUSTIC LIGHT SHEETS & JAGGED RIVER (Refs 2 & 5!) ----
		// 1) Lower-right blazing jagged white-gold spacetime fissure/river (Ref 5 hero feature!)
		// 2) Sweeping wide diagonal warm-white/amber light sheet rushing past left side (Ref 2!)
		// 3) Lower-right secondary sweeping golden glare wave (Ref 2!)
		vec3 sheets = vec3(0.0);
		for (int k = 0; k < 3; k++) {
			float fk = float(k);
			// In camera space where u1 = right, u2 = up:
			// phi = -0.68 -> lower-right diagonal; phi = 2.52 -> upper-left/left sweep; phi = -1.65 -> lower sweep
			float base_ang = (k == 0) ? -0.68 : ((k == 1) ? 2.52 : -1.72);
			float curve_bend = (k == 0)
				? (0.28 * sin(z * 0.25 - time_s * 0.8) + 0.38 * (fbm2(vec2(z * 0.65 - flow * 0.35, 3.7)) - 0.5))
				: (0.42 * sin(z * 0.16 - time_s * (0.45 + fk * 0.2) + fk * 1.4) + 0.22 * (vnoise(vec2(z * 0.4 - flow * 0.3, fk * 9.0)) - 0.5));
			float ang = base_ang + curve_bend;
			float dphi = abs(mod(phi - ang + PI, TAU) - PI);
			float dist_a = dphi * max(sin(th), 0.16);

			// k=0 is a sharp blazing jagged light river; k=1,2 are broad silky golden-white light waves
			float core_w = (k == 0) ? 0.010 : ((k == 1) ? 0.020 : 0.016);
			float aura_w = (k == 0) ? 0.060 : ((k == 1) ? 0.095 : 0.075);
			float core = exp(-pow(dist_a / core_w, 2.0));
			float aura = exp(-pow(dist_a / aura_w, 2.0));

			// Wispy motion-streaked smoke/fog texture riding the edges of each light sheet
			float veil = 0.45 + 0.75 * fbm2(vec2(z * 0.55 - flow * 0.48, dphi * 6.5 + fk * 4.2));
			float reach = smoothstep(0.01, 0.22, w) * (1.0 - smoothstep(0.75, 0.98, w));
			float pulse = 0.78 + 0.22 * sin(time_s * (1.9 + fk * 0.7) - z * 0.25 + fk * 2.0);

			// Ref 2 fades left/right sweeping sheets strongly; Ref 5 emphasizes the lower-right jagged river
			float phase_w = (k == 0) ? mix(0.85, 1.45, smoothstep(0.35, 0.70, p)) : mix(1.25, 0.45, smoothstep(0.35, 0.70, p));

			vec3 col_core = vec3(1.0, 0.98, 0.94);
			vec3 col_aura = (k == 0) ? vec3(0.90, 0.84, 0.76) : vec3(1.0, 0.74, 0.44);
			// silk strands inside each sheet, so it reads as flowing light instead of a white blob
			float strand = 0.35 + 1.3 * pow(wnoise(vec2(phi_w01 * 90.0, z * 0.5 - flow * 0.6), 90.0), 3.0);
			sheets += (col_core * core * 1.7 + col_aura * aura * 0.55 * veil) * strand * reach * pulse * phase_w;
		}
		wall += sheets;

		// ---- SPACETIME LANDSCAPE: the galaxies beyond, smeared into flowing canyon walls ----
		float body_k = smoothstep(0.02, 0.20, w) * (1.0 - smoothstep(0.82, 0.99, w));
		float run = z * 0.11 - flow * 0.085;
		float warp = wfbm(vec2(phi_w01 * 5.0, z * 0.20 - flow * 0.16), 5.0) - 0.5;
		// mirrored v keeps the texture seamless while it streams past
		float v = abs(fract(run + warp * 0.35) * 2.0 - 1.0) * 0.56 + 0.22;
		vec3 land = textureLod(far_map, vec2(phi_w01 * 2.0 + warp * 0.22, v), 0.0).rgb;
		vec3 deep_land = textureLod(near_map, vec2(phi_w01 * 3.0 - warp * 0.3, 1.0 - v), 0.0).rgb;
		land = pow(max(land, vec3(0.0)), vec3(1.25)) * far_tint * 2.3 + deep_land * vec3(0.45, 0.65, 0.95) * 0.8;
		// ridges: light from the throat catches one face of every fold
		float h0 = wfbm(vec2(phi_w01 * 11.0 + warp, z * 0.34 - flow * 0.27), 11.0);
		float h1 = wfbm(vec2(phi_w01 * 11.0 + warp, z * 0.34 - flow * 0.27 + 0.16), 11.0);
		float lit = clamp(0.42 + (h0 - h1) * 5.5, 0.04, 1.7);
		float crest = pow(clamp(1.0 - abs(h0 - 0.52) * 7.0, 0.0, 1.0), 3.0);
		vec3 terrain = land * lit + vec3(1.0, 0.86, 0.66) * crest * lit * 0.55 + vec3(0.004, 0.008, 0.016);
		wall = mix(wall, terrain + sheets * 0.30, body_k * 0.88);
		float lane = wnoise(vec2(phi_w01 * 120.0, 7.0), 120.0);
		float thread = pow(lane, 10.0) * smoothstep(0.5, 0.95, wnoise(vec2(phi_w01 * 60.0, z * 0.45 - flow * 0.7), 60.0));
		wall += mix(vec3(0.45, 0.75, 1.0), vec3(1.0, 0.82, 0.55), lane) * thread * body_k * 1.3;

		vec3 col = wall;

		// ---- AHEAD: DARK GLOSSY REFRACTIVE LENSING THROAT SPHERE (Refs 2 & 5) ----
		if (th < exit_r) {
			float q = th / exit_r; // 0 center .. 1 rim
			float open_k = smoothstep(0.55, 0.98, p);

			// Zero-pinch relativistic throat transmission into destination galaxy
			float log0 = log(1.0 + 0.22 / 1.02);
			float log_q = log(1.0 + 0.22 / (1.0 - q + 0.02)) - log0;
			float a_far = PI * 0.64 * pow(q, 1.32) + 0.30 * log_q;
			vec3 fdir = ax * cos(a_far) + radial * sin(a_far);
			vec3 far_view = sky_at(far_map, far_turn, fdir) * far_tint;

			// Early/mid transit: deep glossy volcanic-glass / obsidian orb reflecting faint warped starlight (Refs 2 & 5!)
			// Late transit: opens brilliantly into the fiery golden destination galaxy!
			vec3 throat_col = far_view * mix(0.18, 1.35, open_k);

			// Crisp glassy internal curved reflections & faint star glints on the obsidian sphere
			float glint_n = wfbm(vec2(phi01 * 5.0 + time_s * 0.08, q * 6.5), 5.0);
			float spec_arc = pow(glint_n, 4.5) * smoothstep(0.30, 0.98, q);
			throat_col += vec3(0.75, 0.82, 0.92) * spec_arc * (1.0 - open_k * 0.7) * 0.85;

			// Subtle dark Fresnel glass trough right inside the rim
			throat_col *= mix(1.0, 0.45, pow(q, 5.0) * (1.0 - open_k * 0.6));
			col = throat_col;
		}

		// ---- RAZOR-CRISP GLASS RIM + BROKEN BEADED GOLDEN CAUSTIC BELT (Ref 2!) ----
		// Thin glassy photon edge (NO bloated white-blue donut!)
		float sharp_rim = exp(-pow((th - exit_r) / (0.0045 + exit_r * 0.012), 2.0));
		col += vec3(0.85, 0.90, 0.96) * sharp_rim * (0.18 + 0.30 * p);
		col += vec3(0.30, 0.55, 0.85) * exp(-pow((th - exit_r) / (0.05 + exit_r * 0.12), 2.0)) * 0.22;

		// Shimmering broken necklace of bright golden-white caustic beads hugging the lower throat curve (Ref 2!)
		float belt_dist = abs(th - exit_r * (1.08 + 0.06 * sin(phi * 3.0 + time_s)));
		float belt_env = exp(-pow(belt_dist / (0.010 + exit_r * 0.025), 2.0));
		float beads = pow(
			wnoise(vec2(phi01 * 18.0 + time_s * 0.14, time_s * 1.1), 18.0) *
			wnoise(vec2(phi01 * 36.0 - time_s * 0.22, time_s * 1.7 + 4.0), 36.0),
			1.55
		) * 3.4;
		// Asymmetric arc strongest along the lower & equatorial curve where light sheets meet the throat (Ref 2)
		float lower_arc = smoothstep(-0.35, 0.65, -sin(phi) + 0.25 * cos(phi));
		float belt_phase = mix(1.0, 0.35, smoothstep(0.45, 0.85, p));
		vec3 bead_col = mix(vec3(1.0, 0.72, 0.38), vec3(1.0, 0.98, 0.92), clamp(beads * 0.55, 0.0, 1.0));
		col += bead_col * belt_env * beads * (0.25 + 0.95 * lower_arc) * belt_phase * 1.45;

		// ---- BEHIND: SHRINKING ENTRANCE MOUTH ----
		if (th_back < entr_r) {
			float q = th_back / entr_r;
			float a = PI * 0.75 * pow(q, 1.35);
			vec3 ndir = -ax * cos(a) + radial * sin(a);
			col = sky_at(near_map, near_turn, ndir) * 0.45;
		}
		col += vec3(0.75, 0.85, 0.95) * exp(-pow((th_back - entr_r) / 0.010, 2.0)) * 0.45;

		COLOR = col * intensity;
	}
}
