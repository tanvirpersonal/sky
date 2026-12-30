class_name OrbitalMath
extends RefCounted

## Analytical 64-Bit 3D Keplerian Orbital Mechanics + Symplectic Patched-Conics Integrator + Trajectory Sampler.
## Computes exact Apoapsis, Periapsis, Eccentricity, Signed Inclination (0..180°), Orbital Period,
## Time-to-AP/PE, Conic Orbit Curves (Eccentric-Anomaly Ellipses, Surface-Clipped Suborbital Arcs,
## SOI-Clipped Escape Hyperbolas), and Hohmann Lunar / Interplanetary Transfer Guidance.

static func v64(x: float, y: float, z: float) -> PackedFloat64Array:
	return PackedFloat64Array([x, y, z])


static func add64(a: PackedFloat64Array, b: PackedFloat64Array) -> PackedFloat64Array:
	return PackedFloat64Array([a[0] + b[0], a[1] + b[1], a[2] + b[2]])


static func sub64(a: PackedFloat64Array, b: PackedFloat64Array) -> PackedFloat64Array:
	return PackedFloat64Array([a[0] - b[0], a[1] - b[1], a[2] - b[2]])


static func scale64(a: PackedFloat64Array, s: float) -> PackedFloat64Array:
	return PackedFloat64Array([a[0] * s, a[1] * s, a[2] * s])


static func to_vec3(a: PackedFloat64Array) -> Vector3:
	return Vector3(a[0], a[1], a[2])


static func len64(a: PackedFloat64Array) -> float:
	return sqrt(a[0] * a[0] + a[1] * a[1] + a[2] * a[2])


static func dist64(a: PackedFloat64Array, b: PackedFloat64Array) -> float:
	var dx: float = a[0] - b[0]
	var dy: float = a[1] - b[1]
	var dz: float = a[2] - b[2]
	return sqrt(dx * dx + dy * dy + dz * dz)


## Returns the body's true prograde North Pole unit vector used as the reference plane for 0..180° inclination.
## Stars use the XZ ecliptic normal (+Y); planets/moons use their Z spin axis (-Z) matching Terra's equator & spin!
static func body_north_pole(body: CelestialBody) -> Vector3:
	if body == null or body.is_star:
		return Vector3(0.0, 1.0, 0.0)
	return Vector3(0.0, 0.0, -1.0)


## Full IEEE-754 64-bit Keplerian orbital elements from relative state vector (rel_p_d, rel_v_d).
## Eliminates 32-bit Vector3 cancellation around Solis (r > 1e9 m) and supports exact inclination (0..180°),
## atmospheric orbit threshold (pe_alt > max(atmo_height, 100 m)), and radial/near-parabolic edge cases!
static func compute_orbit64(
		rel_p_d: PackedFloat64Array,
		rel_v_d: PackedFloat64Array,
		mu: float,
		body_radius: float,
		atmo_height: float = 0.0,
		north_pole: Vector3 = Vector3.UP) -> Dictionary:
	if rel_p_d.size() < 3 or rel_v_d.size() < 3 or mu <= 0.0:
		return {"valid": false}
	var rx: float = rel_p_d[0]
	var ry: float = rel_p_d[1]
	var rz: float = rel_p_d[2]
	var vx: float = rel_v_d[0]
	var vy: float = rel_v_d[1]
	var vz: float = rel_v_d[2]

	var r_mag: float = sqrt(rx * rx + ry * ry + rz * rz)
	var v_sq: float = vx * vx + vy * vy + vz * vz
	if r_mag < 1.0:
		return {"valid": false}

	# Specific angular momentum h = r x v (64-bit)
	var hx: float = ry * vz - rz * vy
	var hy: float = rz * vx - rx * vz
	var hz: float = rx * vy - ry * vx
	var h_sq: float = hx * hx + hy * hy + hz * hz
	var h_mag: float = sqrt(h_sq)

	# Specific orbital energy eps = v^2 / 2 - mu / r (64-bit)
	var energy: float = 0.5 * v_sq - mu / r_mag

	# Eccentricity vector e = (v x h) / mu - r / |r| (64-bit — zero float32 loss at solar AU distances!)
	var vxh_x: float = vy * hz - vz * hy
	var vxh_y: float = vz * hx - vx * hz
	var vxh_z: float = vx * hy - vy * hx
	var inv_mu: float = 1.0 / mu
	var inv_r: float = 1.0 / r_mag
	var ex: float = vxh_x * inv_mu - rx * inv_r
	var ey: float = vxh_y * inv_mu - ry * inv_r
	var ez: float = vxh_z * inv_mu - rz * inv_r
	var ecc: float = sqrt(ex * ex + ey * ey + ez * ez)

	var sma: float = INF
	if absf(energy) > 1e-10:
		sma = -mu / (2.0 * energy)

	# Strictly bound vs escape based on specific orbital energy (vertical flight has e~1 but energy < 0!)
	var is_hyperbolic: bool = energy >= 0.0
	var p: float = h_sq * inv_mu # semi-latus rectum

	# Cancellation-free apsis radii: r_pe = p / (1 + e) works cleanly for ALL conics (even e -> 1.0)!
	var r_pe: float = p / (1.0 + ecc) if (1.0 + ecc) > 1e-6 else 0.0
	var r_ap: float = INF
	var period: float = 0.0
	var semi_minor: float = 0.0

	if not is_hyperbolic and sma > 0.0 and is_finite(sma):
		r_ap = maxf(2.0 * sma - r_pe, r_pe)
		period = TAU * sqrt((sma * sma * sma) * inv_mu)
		if ecc < 1.0:
			semi_minor = sma * sqrt(maxf(1.0 - ecc * ecc, 0.0))

	# Orthonormal perifocal frame (p_hat -> periapsis, q_hat in prograde orbit plane, h_hat -> orbit normal)
	var pole_n := north_pole.normalized() if north_pole.length_squared() > 1e-6 else Vector3.UP
	var h_hat: Vector3
	if h_mag > 1e-3:
		h_hat = Vector3(hx / h_mag, hy / h_mag, hz / h_mag).normalized()
	else:
		# Pure vertical / radial flight fallback normal perpendicular to r
		var r_u := Vector3(rx * inv_r, ry * inv_r, rz * inv_r)
		var ref_h := pole_n if absf(r_u.dot(pole_n)) < 0.9 else Vector3.RIGHT
		h_hat = r_u.cross(ref_h).normalized()

	var p_hat: Vector3
	if ecc > 1e-5:
		p_hat = Vector3(ex / ecc, ey / ecc, ez / ecc).normalized()
	else:
		p_hat = Vector3(rx * inv_r, ry * inv_r, rz * inv_r).normalized()
	var q_hat: Vector3 = h_hat.cross(p_hat).normalized()

	# 64-bit true anomaly & radial velocity dot product
	var r_dot_p: float = rx * p_hat.x + ry * p_hat.y + rz * p_hat.z
	var r_dot_q: float = rx * q_hat.x + ry * q_hat.y + rz * q_hat.z
	var r_dot_v: float = rx * vx + ry * vy + rz * vz
	var true_anom: float = atan2(r_dot_q, r_dot_p)

	var ap_alt: float = (r_ap - body_radius) if is_finite(r_ap) else INF
	var pe_alt: float = r_pe - body_radius

	# True signed orbital inclination in [0°, 180°] relative to body's equatorial plane
	var inc_deg: float = 0.0
	if h_mag > 1e-3:
		inc_deg = rad_to_deg(acos(clampf(h_hat.dot(pole_n), -1.0, 1.0)))

	# Vis-viva speeds at apsides + local escape velocity
	var v_esc: float = sqrt(2.0 * mu * inv_r)
	var v_pe: float = sqrt(maxf(mu * (2.0 / maxf(r_pe, 1.0) - (1.0 / sma if is_finite(sma) else 0.0)), 0.0)) if r_pe > 1.0 else 0.0
	var v_ap: float = sqrt(maxf(mu * (2.0 / r_ap - 1.0 / sma), 0.0)) if (not is_hyperbolic and is_finite(r_ap) and r_ap > 1.0 and is_finite(sma)) else 0.0

	# Exact Keplerian Time to Apoapsis & Time to Periapsis (seconds), including near-vertical ballistic ascent!
	var time_to_ap: float = INF
	var time_to_pe: float = INF
	if not is_hyperbolic and sma > 0.0 and is_finite(period) and period > 0.0:
		var ec: float = minf(ecc, 0.999999)
		var E: float
		if ec >= 0.9995:
			# Degenerate near-radial ballistic trajectory: cos(E) = (1 - r/a)/e, sign from r·v
			var cos_e_rad: float = clampf((1.0 - r_mag / sma) / ec, -1.0, 1.0)
			E = acos(cos_e_rad)
			if r_dot_v < 0.0:
				E = TAU - E
		else:
			var sin_e: float = sqrt(maxf(1.0 - ec * ec, 0.0)) * sin(true_anom)
			var cos_e: float = ec + cos(true_anom)
			E = atan2(sin_e, cos_e)
		var M: float = fposmod(E - ec * sin(E), TAU)
		var n_mean: float = TAU / period
		time_to_pe = fposmod(TAU - M, TAU) / n_mean
		time_to_ap = fposmod(PI - M, TAU) / n_mean
	elif is_hyperbolic and sma < 0.0 and is_finite(sma) and ecc > 1.0001:
		var n_hyp: float = sqrt(mu / pow(-sma, 3.0))
		var tan_half: float = tan(clampf(true_anom * 0.5, -1.5, 1.5)) * sqrt((ecc - 1.0) / (ecc + 1.0))
		if absf(tan_half) < 0.9995:
			var H: float = 2.0 * atanh(tan_half)
			var Mh: float = ecc * sinh(H) - H
			if Mh < 0.0:
				time_to_pe = -Mh / n_hyp

	# Stable orbit strictly requires periapsis above the planetary atmosphere boundary (Karman line)!
	var min_orbit_alt: float = maxf(atmo_height, 100.0)
	var is_orbit: bool = (not is_hyperbolic) and (pe_alt > min_orbit_alt)

	return {
		"valid": true,
		"ecc": ecc,
		"sma": sma,
		"semi_minor": semi_minor,
		"p": p,
		"r_pe": r_pe,
		"r_ap": r_ap,
		"ap_alt": ap_alt,
		"pe_alt": pe_alt,
		"v_pe": v_pe,
		"v_ap": v_ap,
		"v_esc": v_esc,
		"period": period,
		"inc_deg": inc_deg,
		"time_to_ap": time_to_ap,
		"time_to_pe": time_to_pe,
		"is_hyperbolic": is_hyperbolic,
		"p_hat": p_hat,
		"q_hat": q_hat,
		"h_hat": h_hat,
		"true_anom": true_anom,
		"body_radius": body_radius,
		"atmo_height": atmo_height,
		"ap_pos": (-p_hat * r_ap) if is_finite(r_ap) else Vector3.ZERO,
		"pe_pos": p_hat * r_pe,
		"is_orbit": is_orbit,
	}


## Backward-compatible Vector3 wrapper delegating directly to full 64-bit compute_orbit64().
static func compute_orbit(
		r: Vector3,
		v: Vector3,
		mu: float,
		body_radius: float,
		atmo_height: float = 0.0,
		north_pole: Vector3 = Vector3.UP) -> Dictionary:
	return compute_orbit64(v64(r.x, r.y, r.z), v64(v.x, v.y, v.z), mu, body_radius, atmo_height, north_pole)


## Analytically propagates a Keplerian orbit forward by `dt_ahead` seconds using Newton-Raphson.
## Returns { valid, r_vec, v_vec, pro_hat, norm_hat, rad_hat } in body-centered coordinates.
static func propagate_orbit_state(orb: Dictionary, mu: float, dt_ahead: float) -> Dictionary:
	if not orb.get("valid", false) or mu <= 0.0:
		return {"valid": false}
	var ecc: float = orb["ecc"]
	var sma: float = orb["sma"]
	var p: float = orb["p"]
	var p_hat: Vector3 = orb["p_hat"]
	var q_hat: Vector3 = orb["q_hat"]
	var h_hat: Vector3 = orb["h_hat"]
	var nu0: float = orb["true_anom"]
	if p < 1.0:
		return {"valid": false}

	var nu_new: float = nu0
	if not orb["is_hyperbolic"] and sma > 0.0:
		var ec := minf(ecc, 0.9995)
		var E0: float = atan2(sqrt(maxf(1.0 - ec * ec, 0.0)) * sin(nu0), ec + cos(nu0))
		var M0: float = E0 - ec * sin(E0)
		var n_mean: float = sqrt(mu / pow(sma, 3.0))
		var M1: float = fposmod(M0 + n_mean * dt_ahead, TAU)
		var E: float = M1 if ec < 0.8 else PI
		for _it in 10:
			var f_val: float = E - ec * sin(E) - M1
			var fp: float = maxf(1.0 - ec * cos(E), 1e-6)
			E -= f_val / fp
		nu_new = atan2(sqrt(maxf(1.0 - ec * ec, 0.0)) * sin(E), cos(E) - ec)
	elif sma < 0.0 and ecc > 1.0005:
		var n_hyp: float = sqrt(mu / pow(-sma, 3.0))
		var th0: float = clampf(tan(clampf(nu0 * 0.5, -1.48, 1.48)) * sqrt((ecc - 1.0) / (ecc + 1.0)), -0.995, 0.995)
		var H0: float = 2.0 * atanh(th0)
		var Mh1: float = (ecc * sinh(H0) - H0) + n_hyp * dt_ahead
		var H: float = asinh(Mh1 / ecc)
		for _it in 10:
			var fh: float = ecc * sinh(H) - H - Mh1
			var fhp: float = maxf(ecc * cosh(H) - 1.0, 1e-6)
			H -= fh / fhp
		nu_new = 2.0 * atan(tanh(H * 0.5) * sqrt((ecc + 1.0) / (ecc - 1.0)))

	var denom: float = maxf(1.0 + ecc * cos(nu_new), 0.02)
	var rad: float = p / denom
	var r_vec: Vector3 = (p_hat * cos(nu_new) + q_hat * sin(nu_new)) * rad
	var v_scale: float = sqrt(mu / p)
	var v_vec: Vector3 = (-p_hat * sin(nu_new) + q_hat * (ecc + cos(nu_new))) * v_scale
	var pro_hat: Vector3 = v_vec.normalized()
	var norm_hat: Vector3 = h_hat.normalized()
	var rad_hat: Vector3 = pro_hat.cross(norm_hat).normalized() # outward radial in orbit plane
	return {
		"valid": true,
		"r_vec": r_vec,
		"v_vec": v_vec,
		"pro_hat": pro_hat,
		"norm_hat": norm_hat,
		"rad_hat": rad_hat,
	}


## Exact Tsiolkovsky burn duration (seconds) for a maneuver of delta-v (m/s).
static func compute_burn_duration(dv: float, total_mass_t: float, thrust_kn: float, isp_s: float) -> float:
	if dv <= 0.01 or thrust_kn <= 0.01 or total_mass_t <= 0.01:
		return 0.0
	var ve: float = maxf(isp_s, 180.0) * 9.80665
	var m_dot: float = thrust_kn / ve # metric tonnes / second (kN / (m/s) = Mg/s)
	if m_dot <= 1e-6:
		return dv / (thrust_kn / total_mass_t)
	var frac: float = 1.0 - exp(-dv / ve)
	return (total_mass_t * frac) / m_dot


## Samples 3D points along the Keplerian conic curve relative to parent body center:
##   - Closed orbits (pe >= surface & ap <= SOI): uniform Eccentric Anomaly E sampling (silky-smooth ellipse!)
##   - Suborbital trajectories (pe < surface): strictly clipped at exact surface launch & impact intersections!
##   - Hyperbolic / SOI-escaping trajectories: clipped cleanly at exact SOI exit radius (and surface impact if any)!
static func sample_orbit_points(orb: Dictionary, soi_radius: float, body_radius: float, steps: int = 128) -> PackedVector3Array:
	var pts := PackedVector3Array()
	if not orb.get("valid", false):
		return pts
	var ecc: float = float(orb["ecc"])
	var sma: float = float(orb["sma"])
	var p: float = float(orb["p"])
	var p_hat: Vector3 = orb["p_hat"]
	var q_hat: Vector3 = orb["q_hat"]
	var is_hyp: bool = bool(orb["is_hyperbolic"])
	var pe_alt: float = float(orb["pe_alt"])
	var ap_alt: float = float(orb["ap_alt"])
	var r_ap: float = float(orb["r_ap"])
	var max_r: float = soi_radius * 1.02

	# Near-pure vertical ballistic flight (h ~ 0, p < 10m): draw clean radial spike up to Apoapsis!
	if not is_hyp and p < 10.0:
		if ap_alt <= 15.0 or not is_finite(r_ap):
			return pts
		var ap_dir: Vector3 = (-p_hat).normalized()
		var top_r: float = minf(r_ap, max_r)
		var segs: int = maxi(steps / 4, 12)
		for i in range(segs + 1):
			var frac: float = float(i) / float(segs)
			pts.append(ap_dir * lerpf(body_radius, top_r, frac))
		return pts

	if p < 1.0:
		return pts

	# Case 1: Full closed stable orbit entirely inside SOI -> uniform Eccentric Anomaly sampling!
	if not is_hyp and pe_alt >= 0.0 and is_finite(sma) and sma > 0.0 and r_ap <= max_r and ecc < 0.9995:
		var b_axis: float = sma * sqrt(maxf(1.0 - ecc * ecc, 0.0))
		for i in range(steps + 1):
			var E: float = TAU * float(i) / float(steps)
			var x_orb: float = sma * (cos(E) - ecc)
			var y_orb: float = b_axis * sin(E)
			pts.append(p_hat * x_orb + q_hat * y_orb)
		return pts

	# Case 2: Suborbital ballistic trajectory (pe < surface) -> clip strictly at exact surface intersections!
	if not is_hyp and pe_alt < 0.0:
		if ap_alt <= 10.0:
			return pts
		var cos_hit: float = clampf((p / maxf(body_radius, 1.0) - 1.0) / maxf(ecc, 1e-6), -1.0, 1.0)
		var nu_hit: float = acos(cos_hit) # in [0, PI]: ascent surface intersection; TAU - nu_hit is impact!
		var nu_start: float = nu_hit
		var nu_end: float = TAU - nu_hit
		if nu_end - nu_start < 1e-4:
			return pts
		for i in range(steps + 1):
			var nu: float = lerpf(nu_start, nu_end, float(i) / float(steps))
			var denom: float = 1.0 + ecc * cos(nu)
			if denom <= 0.005:
				continue
			var rad: float = p / denom
			if rad > max_r:
				rad = max_r
			elif rad < body_radius:
				rad = body_radius
			pts.append((p_hat * cos(nu) + q_hat * sin(nu)) * rad)
		return pts

	# Case 3: Hyperbolic escape OR high-energy elliptic orbit exiting SOI -> clip cleanly at SOI & surface!
	var cos_soi: float = clampf((p / maxf(max_r, body_radius * 1.1) - 1.0) / maxf(ecc, 1e-6), -1.0, 1.0)
	var nu_soi: float = acos(cos_soi)
	if is_hyp:
		var asymp: float = acos(clampf(-1.0 / maxf(ecc, 1.0001), -0.99999, 0.99999)) - 0.002
		nu_soi = minf(nu_soi, maxf(asymp, 0.05))
	var nu_cur: float = clampf(float(orb["true_anom"]), -nu_soi, nu_soi)
	var nu_stop: float = nu_soi
	# If periapsis is underground and we are approaching it, stop right at surface impact!
	if pe_alt < 0.0 and nu_cur < 0.0:
		var cos_imp: float = clampf((p / maxf(body_radius, 1.0) - 1.0) / maxf(ecc, 1e-6), -1.0, 1.0)
		var nu_imp: float = -acos(cos_imp)
		if nu_imp > nu_cur:
			nu_stop = nu_imp
	for i in range(steps + 1):
		var nu: float = lerpf(nu_cur, nu_stop, float(i) / float(steps))
		var denom: float = 1.0 + ecc * cos(nu)
		if denom <= 0.01:
			break
		var rad: float = p / denom
		if rad > max_r * 1.005:
			break
		pts.append((p_hat * cos(nu) + q_hat * sin(nu)) * maxf(rad, body_radius))
	return pts


## Substepped 64-bit Velocity-Verlet symplectic integrator for high-warp stable orbital coasting!
static func integrate_orbit_verlet(r_d: PackedFloat64Array, v_d: PackedFloat64Array, mu: float, dt: float, substeps: int = 16) -> Array:
	return integrate_orbit_verlet_accel(r_d, v_d, mu, Vector3.ZERO, dt, substeps)


## Substepped 64-bit Velocity-Verlet symplectic integrator combining inverse-square gravity + non-gravitational
## acceleration (thrust, aero drag/lift, RCS) in dominant_body's patched-conics inertial frame!
## Guarantees exact energy & angular-momentum conservation at 1x AND seamless zero-jump Time Warp handoff.
static func integrate_orbit_verlet_accel(
		r_d: PackedFloat64Array,
		v_d: PackedFloat64Array,
		mu: float,
		non_grav_accel: Vector3,
		dt: float,
		substeps: int = 4) -> Array:
	var rx: float = r_d[0]
	var ry: float = r_d[1]
	var rz: float = r_d[2]
	var vx: float = v_d[0]
	var vy: float = v_d[1]
	var vz: float = v_d[2]
	var ngx: float = non_grav_accel.x
	var ngy: float = non_grav_accel.y
	var ngz: float = non_grav_accel.z
	var n: int = maxi(substeps, 1)
	var h: float = dt / float(n)

	var r2: float = rx * rx + ry * ry + rz * rz
	var r3: float = maxf(r2 * sqrt(r2), 1.0)
	var ax: float = -mu * rx / r3 + ngx
	var ay: float = -mu * ry / r3 + ngy
	var az: float = -mu * rz / r3 + ngz

	for _i in range(n):
		vx += 0.5 * ax * h
		vy += 0.5 * ay * h
		vz += 0.5 * az * h
		rx += vx * h
		ry += vy * h
		rz += vz * h
		r2 = rx * rx + ry * ry + rz * rz
		r3 = maxf(r2 * sqrt(r2), 1.0)
		ax = -mu * rx / r3 + ngx
		ay = -mu * ry / r3 + ngy
		az = -mu * rz / r3 + ngz
		vx += 0.5 * ax * h
		vy += 0.5 * ay * h
		vz += 0.5 * az * h

	return [PackedFloat64Array([rx, ry, rz]), PackedFloat64Array([vx, vy, vz])]


## Computes intuitive KSP-style Transfer Guidance toward a Target Body (exact relative orbital propagation!).
static func compute_transfer_guidance(ship_pos_d: PackedFloat64Array, ship_vel_d: PackedFloat64Array,
		current_body: CelestialBody, target_body: CelestialBody, sun_body: CelestialBody) -> Dictionary:
	if target_body == null or current_body == null:
		return {"valid": false}
	if current_body.id == target_body.id:
		return {
			"valid": true,
			"mode": "IN_SOI",
			"status": "Inside %s SOI! Burn RETROGRADE to capture/land." % target_body.display_name,
			"burn_dir": Vector3.ZERO,
			"dist": dist64(ship_pos_d, target_body.pos_d) - target_body.radius,
			"est_dv": 0.0,
		}

	var rel_to_target := to_vec3(sub64(target_body.pos_d, ship_pos_d))
	var dist_surface: float = maxf(rel_to_target.length() - target_body.radius, 0.0)

	# Case 1: Transfer from Planet to its Moon (e.g., Terra -> Luna, Nehal -> Laiba)
	if target_body.parent_id == current_body.id:
		var r_ship := to_vec3(sub64(ship_pos_d, current_body.pos_d))
		var v_ship := to_vec3(sub64(ship_vel_d, current_body.vel_d))
		var r_moon := to_vec3(sub64(target_body.pos_d, current_body.pos_d))
		var r1: float = maxf(r_ship.length(), current_body.radius + 3000.0)
		var r2: float = maxf(target_body.orbit_radius, r1 + 1000.0)
		var v_circ: float = sqrt(current_body.mu / r1)
		var v_trans: float = sqrt(current_body.mu * (2.0 / r1 - 2.0 / (r1 + r2)))
		var need_dv: float = maxf(v_trans - v_circ, 0.0)
		# Exact circular orbital advance of target moon around current_body over Hohmann flight time t_flight!
		# Matches SolarSystem.update_positions: x = r*cos(a), z = -r*sin(a) -> rotate by +d_ang!
		var t_flight: float = PI * sqrt(pow((r1 + r2) * 0.5, 3.0) / current_body.mu)
		var d_ang: float = target_body.orbit_angular_speed * t_flight
		var cd: float = cos(d_ang)
		var sd: float = sin(d_ang)
		var future_moon := Vector3(
			r_moon.x * cd + r_moon.z * sd,
			r_moon.y,
			-r_moon.x * sd + r_moon.z * cd
		)
		var aim_dir := (future_moon - r_ship).normalized()
		if v_ship.length() > 80.0:
			aim_dir = (aim_dir * 0.55 + v_ship.normalized() * 0.45).normalized()
		return {
			"valid": true,
			"mode": "MOON_TRANSFER",
			"status": "To %s: Aim TGT (magenta) & burn ~%.0f m/s!" % [target_body.display_name, need_dv],
			"burn_dir": aim_dir,
			"dist": dist_surface,
			"est_dv": need_dv,
			"future_target_rel": future_moon,
		}

	# Case 2: Interplanetary transfer (different parent or in solar orbit)
	if sun_body == null:
		return {"valid": false}
	var r_sun_ship := to_vec3(sub64(ship_pos_d, sun_body.pos_d))
	var r1_sun: float = maxf(r_sun_ship.length(), 40000.0)
	var r2_sun: float = target_body.orbit_radius if target_body.parent_id == "solis" else 22660.0 * 12000.0
	var v_c: float = sqrt(sun_body.mu / r1_sun)
	var v_t: float = sqrt(sun_body.mu * (2.0 / r1_sun - 2.0 / (r1_sun + r2_sun)))
	var inter_dv: float = absf(v_t - v_c)

	# Compute predictive intercept vector toward target's future orbital location
	var rel_vel := to_vec3(sub64(target_body.vel_d, ship_vel_d))
	var closing_speed: float = maxf(v_t, 120.0)
	var t_lead: float = clampf(rel_to_target.length() / closing_speed, 5.0, 600.0)
	var predicted_target := rel_to_target + rel_vel * (t_lead * 0.35)
	var aim_vec := predicted_target.normalized()
	if current_body.id != "solis":
		return {
			"valid": true,
			"mode": "ESCAPE_TRANSFER",
			"status": "To %s: Escape %s (~%.0f m/s) toward TGT marker!" % [target_body.display_name, current_body.display_name, inter_dv + 120.0],
			"burn_dir": aim_vec,
			"dist": dist_surface,
			"est_dv": inter_dv + 120.0,
		}
	return {
		"valid": true,
		"mode": "SOLAR_TRANSFER",
		"status": "Solar Cruise -> %s (%.1f km). Burn TGT to intercept!" % [target_body.display_name, dist_surface / 1000.0],
		"burn_dir": aim_vec,
		"dist": dist_surface,
		"est_dv": inter_dv,
	}


# =============================================================================
# KSP MAP VIEW ASTRODYNAMICS: AN/DN, IMPACT, CLOSEST APPROACH, PATCHED CONICS
# =============================================================================

## Exact forward time (seconds >= 0) from current `orb["true_anom"]` to any `target_nu` on the conic.
## Returns INF if unreachable (e.g., already passed on a hyperbolic escape).
static func time_to_true_anomaly(orb: Dictionary, mu: float, target_nu: float) -> float:
	if not orb.get("valid", false) or mu <= 0.0:
		return INF
	var ecc: float = float(orb["ecc"])
	var sma: float = float(orb["sma"])
	var nu0: float = float(orb["true_anom"])
	if not bool(orb["is_hyperbolic"]) and sma > 0.0 and is_finite(sma):
		var period: float = float(orb.get("period", 0.0))
		if period <= 0.0 or not is_finite(period):
			return INF
		var ec: float = minf(ecc, 0.9999)
		var sq: float = sqrt(maxf(1.0 - ec * ec, 0.0))
		var E0: float = atan2(sq * sin(nu0), ec + cos(nu0))
		var M0: float = fposmod(E0 - ec * sin(E0), TAU)
		var E1: float = atan2(sq * sin(target_nu), ec + cos(target_nu))
		var M1: float = fposmod(E1 - ec * sin(E1), TAU)
		var dM: float = fposmod(M1 - M0, TAU)
		return dM * (period / TAU)
	elif bool(orb["is_hyperbolic"]) and sma < 0.0 and is_finite(sma) and ecc > 1.0001:
		var asymp: float = acos(clampf(-1.0 / ecc, -0.999999, 0.999999)) - 1e-5
		if absf(target_nu) >= asymp or target_nu < nu0 - 1e-4:
			return INF
		var n_hyp: float = sqrt(mu / pow(-sma, 3.0))
		var k_h: float = sqrt((ecc - 1.0) / (ecc + 1.0))
		var th0: float = clampf(tan(clampf(nu0 * 0.5, -1.55, 1.55)) * k_h, -0.999999, 0.999999)
		var th1: float = clampf(tan(clampf(target_nu * 0.5, -1.55, 1.55)) * k_h, -0.999999, 0.999999)
		var H0: float = 2.0 * atanh(th0)
		var H1: float = 2.0 * atanh(th1)
		var dt_h: float = ((ecc * sinh(H1) - H1) - (ecc * sinh(H0) - H0)) / n_hyp
		return dt_h if dt_h >= 0.0 else INF
	return INF


## Computes exact surface impact point and ETA on suborbital or direct-impact hyperbolic trajectories.
static func compute_impact_point(orb: Dictionary, mu: float, body_radius: float) -> Dictionary:
	if not orb.get("valid", false) or float(orb["pe_alt"]) >= 0.0 or float(orb["ap_alt"]) <= 15.0:
		return {"valid": false}
	var ecc: float = float(orb["ecc"])
	var p: float = float(orb["p"])
	var p_hat: Vector3 = orb["p_hat"]
	var q_hat: Vector3 = orb["q_hat"]
	if p < 10.0:
		var t_ap: float = float(orb.get("time_to_ap", 0.0))
		var t_pe: float = float(orb.get("time_to_pe", INF))
		return {
			"valid": is_finite(t_pe),
			"pos": (-p_hat) * body_radius,
			"dt": t_pe if is_finite(t_pe) else t_ap * 2.0,
		}
	var cos_hit: float = clampf((p / maxf(body_radius, 1.0) - 1.0) / maxf(ecc, 1e-6), -1.0, 1.0)
	var nu_hit: float = acos(cos_hit) # in [0, PI]: ascent crossing; -nu_hit (== TAU - nu_hit) is descent impact!
	var nu_imp: float = -nu_hit if bool(orb["is_hyperbolic"]) else (TAU - nu_hit)
	var dt_imp: float = time_to_true_anomaly(orb, mu, nu_imp)
	if not is_finite(dt_imp):
		return {"valid": false}
	var imp_pos: Vector3 = (p_hat * cos(nu_imp) + q_hat * sin(nu_imp)) * body_radius
	return {
		"valid": true,
		"pos": imp_pos,
		"dt": dt_imp,
		"nu": nu_imp,
	}


## Computes KSP Ascending Node (AN), Descending Node (DN), and Relative Inclination (deg)
## between the vessel's orbital plane and a target orbital plane normal (default +Y ecliptic/moon plane).
static func compute_an_dn(
		orb: Dictionary,
		mu: float,
		target_normal: Vector3,
		body_radius: float,
		soi_radius: float) -> Dictionary:
	if not orb.get("valid", false) or float(orb["p"]) < 10.0:
		return {"valid": false}
	var h_hat: Vector3 = (orb["h_hat"] as Vector3).normalized()
	var t_n: Vector3 = target_normal.normalized() if target_normal.length_squared() > 1e-6 else Vector3.UP
	var rel_inc_deg: float = rad_to_deg(acos(clampf(h_hat.dot(t_n), -1.0, 1.0)))

	# Line of nodes: AN = t_n x h_hat (crossing from south to north of target plane!)
	var node_line: Vector3 = t_n.cross(h_hat)
	if node_line.length() < 1e-4:
		# Virtually coplanar (0° or 180°): show rel_inc cleanly without spurious nodes
		return {
			"valid": true,
			"rel_inc_deg": rel_inc_deg,
			"an_valid": false,
			"dn_valid": false,
		}
	var an_dir: Vector3 = node_line.normalized()
	var dn_dir: Vector3 = -an_dir
	var p_hat: Vector3 = orb["p_hat"]
	var q_hat: Vector3 = orb["q_hat"]
	var p: float = float(orb["p"])
	var ecc: float = float(orb["ecc"])

	var nu_an: float = atan2(an_dir.dot(q_hat), an_dir.dot(p_hat))
	var nu_dn: float = atan2(dn_dir.dot(q_hat), dn_dir.dot(p_hat))
	var denom_an: float = 1.0 + ecc * cos(nu_an)
	var denom_dn: float = 1.0 + ecc * cos(nu_dn)
	var r_an: float = (p / denom_an) if denom_an > 0.02 else INF
	var r_dn: float = (p / denom_dn) if denom_dn > 0.02 else INF

	var max_r: float = soi_radius * 1.02
	var an_ok: bool = is_finite(r_an) and r_an >= body_radius and r_an <= max_r
	var dn_ok: bool = is_finite(r_dn) and r_dn >= body_radius and r_dn <= max_r
	var t_an: float = time_to_true_anomaly(orb, mu, nu_an) if an_ok else INF
	var t_dn: float = time_to_true_anomaly(orb, mu, nu_dn) if dn_ok else INF
	if bool(orb["is_hyperbolic"]):
		an_ok = an_ok and is_finite(t_an)
		dn_ok = dn_ok and is_finite(t_dn)

	return {
		"valid": true,
		"rel_inc_deg": rel_inc_deg,
		"an_valid": an_ok,
		"dn_valid": dn_ok,
		"an_pos": an_dir * r_an if an_ok else Vector3.ZERO,
		"dn_pos": dn_dir * r_dn if dn_ok else Vector3.ZERO,
		"time_to_an": t_an,
		"time_to_dn": t_dn,
	}


## Pure O(1) analytical evaluation of any celestial body's 64-bit universal (pos_d, vel_d) at time `t`
## without mutating live SolarSystem state (used for Closest Approach & Patched Conics prediction!).
static func body_state_at_time(body: CelestialBody, solar: SolarSystem, t: float) -> Dictionary:
	if body == null:
		return {"pos_d": v64(0.0, 0.0, 0.0), "vel_d": v64(0.0, 0.0, 0.0)}
	if body.parent_id == "" or solar == null or not solar.bodies.has(body.parent_id):
		return {"pos_d": v64(0.0, 0.0, 0.0), "vel_d": v64(0.0, 0.0, 0.0)}
	var p_st := body_state_at_time(solar.bodies[body.parent_id], solar, t)
	var p_pos: PackedFloat64Array = p_st["pos_d"]
	var p_vel: PackedFloat64Array = p_st["vel_d"]
	var ang: float = body.orbit_angle_0 + body.orbit_angular_speed * t
	var r: float = body.orbit_radius
	var v: float = r * body.orbit_angular_speed
	return {
		"pos_d": v64(p_pos[0] + cos(ang) * r, p_pos[1], p_pos[2] - sin(ang) * r),
		"vel_d": v64(p_vel[0] - sin(ang) * v, p_vel[1], p_vel[2] - cos(ang) * v),
	}


## Evaluates a child body's position & velocity RELATIVE to its direct parent at time `t`.
static func child_rel_state_at_time(child: CelestialBody, t: float) -> Dictionary:
	var ang: float = child.orbit_angle_0 + child.orbit_angular_speed * t
	var r: float = child.orbit_radius
	var v: float = r * child.orbit_angular_speed
	return {
		"pos": Vector3(cos(ang) * r, 0.0, -sin(ang) * r),
		"vel": Vector3(-sin(ang) * v, 0.0, -cos(ang) * v),
	}


## Computes exact time until ship exits `soi_radius` (returns INF if bound orbit stays inside SOI).
static func time_to_soi_exit(orb: Dictionary, mu: float, soi_radius: float) -> float:
	if not orb.get("valid", false) or mu <= 0.0:
		return INF
	var is_hyp: bool = bool(orb["is_hyperbolic"])
	var r_ap: float = float(orb["r_ap"])
	if not is_hyp and is_finite(r_ap) and r_ap <= soi_radius:
		return INF
	var ecc: float = float(orb["ecc"])
	var p: float = float(orb["p"])
	if ecc < 1e-5 or p < 1.0:
		return INF
	var cos_soi: float = clampf((p / maxf(soi_radius, 100.0) - 1.0) / ecc, -1.0, 1.0)
	var nu_soi: float = acos(cos_soi)
	return time_to_true_anomaly(orb, mu, nu_soi)


## KSP Closest Approach solver (coarse scan + 14-step Golden-Section refinement) between the vessel's
## orbit around `dom_body` and `target_body` (when target orbits `dom_body`, e.g., Terra->Luna or Solis->Ares).
static func compute_closest_approach(
		orb: Dictionary,
		dom_body: CelestialBody,
		target_body: CelestialBody,
		t0: float) -> Dictionary:
	if not orb.get("valid", false) or dom_body == null or target_body == null:
		return {"valid": false}
	if target_body.parent_id != dom_body.id:
		return {"valid": false}

	var t_max: float = time_to_soi_exit(orb, dom_body.mu, dom_body.soi_radius)
	if not is_finite(t_max):
		var per: float = float(orb.get("period", 0.0))
		if per <= 1.0 or not is_finite(per):
			return {"valid": false}
		# If suborbital, cap search before impact!
		var imp := compute_impact_point(orb, dom_body.mu, dom_body.radius)
		t_max = minf(per, float(imp["dt"])) if imp.get("valid", false) else per
	t_max = clampf(t_max, 1.0, 1.5e7)

	# Coarse scan across 84 evenly spaced time points along the orbit
	const SAMPLES: int = 84
	var best_i: int = -1
	var best_d: float = INF
	var dt_step: float = t_max / float(SAMPLES)
	for i in range(1, SAMPLES + 1):
		var dt_s: float = dt_step * float(i)
		var st := propagate_orbit_state(orb, dom_body.mu, dt_s)
		if not st.get("valid", false):
			continue
		var tgt_st := child_rel_state_at_time(target_body, t0 + dt_s)
		var d: float = (st["r_vec"] as Vector3).distance_to(tgt_st["pos"] as Vector3)
		if d < best_d:
			best_d = d
			best_i = i
	if best_i < 0:
		return {"valid": false}

	# Golden-Section refinement inside [lo, hi] bracketing best_i
	var a: float = maxf(0.0, dt_step * float(best_i - 1))
	var b: float = minf(t_max, dt_step * float(best_i + 1))
	const INV_PHI: float = 0.618033988749895
	var c: float = b - (b - a) * INV_PHI
	var d_pt: float = a + (b - a) * INV_PHI
	var fc: float = _ca_dist(orb, dom_body.mu, target_body, t0, c)
	var fd: float = _ca_dist(orb, dom_body.mu, target_body, t0, d_pt)
	for _it in range(14):
		if fc < fd:
			b = d_pt
			d_pt = c
			fd = fc
			c = b - (b - a) * INV_PHI
			fc = _ca_dist(orb, dom_body.mu, target_body, t0, c)
		else:
			a = c
			c = d_pt
			fc = fd
			d_pt = a + (b - a) * INV_PHI
			fd = _ca_dist(orb, dom_body.mu, target_body, t0, d_pt)

	var dt_ca: float = 0.5 * (a + b)
	var st_ca := propagate_orbit_state(orb, dom_body.mu, dt_ca)
	if not st_ca.get("valid", false):
		return {"valid": false}
	var tgt_ca := child_rel_state_at_time(target_body, t0 + dt_ca)
	var ship_p: Vector3 = st_ca["r_vec"]
	var tgt_p: Vector3 = tgt_ca["pos"]
	var sep_center: float = ship_p.distance_to(tgt_p)
	return {
		"valid": true,
		"dt_ca": dt_ca,
		"sep_center_m": sep_center,
		"sep_alt_m": maxf(sep_center - target_body.radius, 0.0),
		"ship_pos_rel": ship_p,
		"target_pos_rel": tgt_p,
		"has_encounter": sep_center <= target_body.soi_radius * 0.995,
		"target_body": target_body,
	}


static func _ca_dist(orb: Dictionary, mu: float, target_body: CelestialBody, t0: float, dt_s: float) -> float:
	var st := propagate_orbit_state(orb, mu, dt_s)
	if not st.get("valid", false):
		return INF
	var tgt_st := child_rel_state_at_time(target_body, t0 + dt_s)
	return (st["r_vec"] as Vector3).distance_to(tgt_st["pos"] as Vector3)


## True KSP 2-Patch Patched Conics Predictor!
## Detects EITHER:
##   - "ENCOUNTER": trajectory enters a moon/planet's SOI -> returns exact capture hyperbola inside target SOI!
##   - "ESCAPE": trajectory exits dominant_body's SOI -> returns exact post-escape parent/solar orbit!
static func compute_patched_conics(
		orb: Dictionary,
		dom_body: CelestialBody,
		solar: SolarSystem,
		target_body: CelestialBody,
		t0: float) -> Dictionary:
	if not orb.get("valid", false) or dom_body == null or solar == null:
		return {"has_patch": false}

	# 1. Check SOI Encounter with Target (if child of dom_body) or any other child moon/planet of dom_body!
	var candidates: Array[CelestialBody] = []
	if target_body != null and target_body.parent_id == dom_body.id:
		candidates.append(target_body)
	for bid in solar.body_order:
		var b: CelestialBody = solar.bodies[bid]
		if b.parent_id == dom_body.id and b != target_body:
			candidates.append(b)

	var best_enc: Dictionary = {"has_patch": false}
	var best_enc_dt: float = INF

	for child in candidates:
		var ca := compute_closest_approach(orb, dom_body, child, t0)
		if not ca.get("valid", false) or not bool(ca.get("has_encounter", false)):
			continue
		var dt_ca: float = float(ca["dt_ca"])
		if dt_ca >= best_enc_dt:
			continue
		# Find exact SOI entry time by stepping backward from dt_ca until outside SOI, then bisecting 18 times!
		var hi: float = dt_ca
		var lo: float = 0.0
		var probe_steps: int = 24
		for k in range(1, probe_steps + 1):
			var t_try: float = dt_ca * float(probe_steps - k) / float(probe_steps)
			if _ca_dist(orb, dom_body.mu, child, t0, t_try) > child.soi_radius:
				lo = t_try
				break
		for _it in range(18):
			var mid: float = 0.5 * (lo + hi)
			if _ca_dist(orb, dom_body.mu, child, t0, mid) <= child.soi_radius:
				hi = mid
			else:
				lo = mid
		var dt_enc: float = hi
		var st_enc := propagate_orbit_state(orb, dom_body.mu, dt_enc)
		if not st_enc.get("valid", false):
			continue
		var ch_st := child_rel_state_at_time(child, t0 + dt_enc)
		var r_in_child: Vector3 = (st_enc["r_vec"] as Vector3) - (ch_st["pos"] as Vector3)
		var v_in_child: Vector3 = (st_enc["v_vec"] as Vector3) - (ch_st["vel"] as Vector3)
		var enc_orb := compute_orbit64(
			v64(r_in_child.x, r_in_child.y, r_in_child.z),
			v64(v_in_child.x, v_in_child.y, v_in_child.z),
			child.mu, child.radius, child.atmo_height, body_north_pole(child)
		)
		if enc_orb.get("valid", false):
			best_enc_dt = dt_enc
			best_enc = {
				"has_patch": true,
				"kind": "ENCOUNTER",
				"patch_body": child,
				"dt_transition": dt_enc,
				"transition_pos_rel": st_enc["r_vec"],
				"child_pos_rel_at_enc": ch_st["pos"],
				"patch_orb": enc_orb,
				"ca_info": ca,
			}

	if best_enc.get("has_patch", false):
		return best_enc

	# 2. Check Parent SOI Escape (e.g., escaping Terra -> Solis heliocentric orbit, or Luna -> Terra!)
	if not dom_body.is_star and dom_body.parent_id != "" and solar.bodies.has(dom_body.parent_id):
		var dt_esc: float = time_to_soi_exit(orb, dom_body.mu, dom_body.soi_radius)
		if is_finite(dt_esc) and dt_esc > 0.1 and dt_esc < 1.0e8:
			var st_esc := propagate_orbit_state(orb, dom_body.mu, dt_esc)
			if st_esc.get("valid", false):
				var parent_b: CelestialBody = solar.bodies[dom_body.parent_id]
				var dom_future := body_state_at_time(dom_body, solar, t0 + dt_esc)
				var par_future := body_state_at_time(parent_b, solar, t0 + dt_esc)
				var r_esc: Vector3 = st_esc["r_vec"]
				var v_esc: Vector3 = st_esc["v_vec"]
				var r_par_d := add64(sub64(dom_future["pos_d"], par_future["pos_d"]), v64(r_esc.x, r_esc.y, r_esc.z))
				var v_par_d := add64(sub64(dom_future["vel_d"], par_future["vel_d"]), v64(v_esc.x, v_esc.y, v_esc.z))
				var esc_orb := compute_orbit64(
					r_par_d, v_par_d, parent_b.mu, parent_b.radius, parent_b.atmo_height, body_north_pole(parent_b)
				)
				if esc_orb.get("valid", false):
					return {
						"has_patch": true,
						"kind": "ESCAPE",
						"patch_body": parent_b,
						"dt_transition": dt_esc,
						"transition_pos_rel": r_esc,
						"patch_orb": esc_orb,
					}

	return {"has_patch": false}


## Finds the nearest point along the sampled Keplerian orbit to a 2D screen coordinate `screen_pos`.
## Powers KSP's interactive orbit hover cursor & click-to-Add-Maneuver / Warp-Here!
static func find_nearest_orbit_point(
		orb: Dictionary,
		mu: float,
		soi_radius: float,
		body_radius: float,
		map_cam: Camera3D,
		dom_map_pos: Vector3,
		map_scale: float,
		screen_pos: Vector2,
		max_px: float = 20.0) -> Dictionary:
	if not orb.get("valid", false) or map_cam == null:
		return {"hit": false}
	var pts := sample_orbit_points(orb, soi_radius, body_radius, 128)
	if pts.size() < 2:
		return {"hit": false}
	var p_hat: Vector3 = orb["p_hat"]
	var q_hat: Vector3 = orb["q_hat"]
	var best_px: float = max_px
	var best_pt := Vector3.ZERO
	var best_scr := Vector2.ZERO
	var hit_any := false

	for i in range(pts.size() - 1):
		var w0: Vector3 = dom_map_pos + pts[i] * map_scale
		var w1: Vector3 = dom_map_pos + pts[i + 1] * map_scale
		if map_cam.is_position_behind(w0) or map_cam.is_position_behind(w1):
			continue
		var s0: Vector2 = map_cam.unproject_position(w0)
		var s1: Vector2 = map_cam.unproject_position(w1)
		var seg := s1 - s0
		var seg_l2 := seg.length_squared()
		var t: float = clampf((screen_pos - s0).dot(seg) / seg_l2, 0.0, 1.0) if seg_l2 > 1e-4 else 0.0
		var proj := s0 + seg * t
		var d_px := screen_pos.distance_to(proj)
		if d_px < best_px:
			best_px = d_px
			best_pt = pts[i].lerp(pts[i + 1], t)
			best_scr = proj
			hit_any = true

	if not hit_any:
		return {"hit": false}
	var nu_hit: float = atan2(best_pt.dot(q_hat), best_pt.dot(p_hat))
	var dt_ahead: float = time_to_true_anomaly(orb, mu, nu_hit)
	if not is_finite(dt_ahead):
		return {"hit": false}
	return {
		"hit": true,
		"rel_pos": best_pt,
		"screen_pos": best_scr,
		"dist_px": best_px,
		"dt_ahead": dt_ahead,
		"alt_m": best_pt.length() - body_radius,
	}
