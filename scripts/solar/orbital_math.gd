class_name OrbitalMath
extends RefCounted

## Analytical 3D Keplerian Orbital Mechanics + 64-bit Vector helpers + Trajectory Sampler.
## Computes Apoapsis, Periapsis, Eccentricity, Orbital Period, Conic Orbit Curves,
## and Interplanetary / Lunar Transfer Guidance.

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


## Computes Keplerian orbital elements from relative state vector (r, v) around body with mu & radius.
static func compute_orbit(r: Vector3, v: Vector3, mu: float, body_radius: float) -> Dictionary:
	var r_mag: float = r.length()
	var v_mag: float = v.length()
	if r_mag < 1.0 or mu <= 0.0:
		return {"valid": false}

	var h: Vector3 = r.cross(v)
	var h_mag: float = h.length()
	var energy: float = 0.5 * v_mag * v_mag - mu / r_mag

	# Eccentricity vector: e = (v x h)/mu - r/|r|
	var e_vec: Vector3 = (v.cross(h) / mu) - (r / r_mag)
	var ecc: float = e_vec.length()

	var sma: float = INF
	if absf(energy) > 1e-6:
		sma = -mu / (2.0 * energy)

	# Strictly bound vs escape based on specific orbital energy (vertical flight has e~1 but energy<0!)
	var is_hyperbolic: bool = energy >= 0.0
	var p: float = (h_mag * h_mag) / mu # semi-latus rectum

	var r_pe: float
	var r_ap: float
	var period: float = 0.0

	if not is_hyperbolic and sma > 0.0:
		var ecc_clamped: float = minf(ecc, 0.9999)
		r_pe = sma * (1.0 - ecc_clamped)
		r_ap = sma * (1.0 + ecc_clamped)
		period = TAU * sqrt((sma * sma * sma) / mu)
	else:
		r_pe = p / (1.0 + ecc) if (1.0 + ecc) > 1e-4 else r_mag
		r_ap = INF

	# Orthonormal perifocal frame (p_hat points toward periapsis, q_hat in orbit plane)
	var h_hat: Vector3 = h.normalized() if h_mag > 1e-3 else Vector3.UP
	var p_hat: Vector3
	if ecc > 1e-4:
		p_hat = e_vec.normalized()
	else:
		p_hat = r.normalized()
	var q_hat: Vector3 = h_hat.cross(p_hat).normalized()

	var true_anom: float = atan2(r.dot(q_hat), r.dot(p_hat))
	var ap_alt: float = (r_ap - body_radius) if is_finite(r_ap) else INF
	var pe_alt: float = r_pe - body_radius
	var inc_deg: float = rad_to_deg(acos(clampf(absf(h_hat.y), 0.0, 1.0)))

	# Exact Keplerian Time to Apoapsis & Time to Periapsis (seconds)
	var time_to_ap: float = INF
	var time_to_pe: float = INF
	if not is_hyperbolic and sma > 0.0 and period > 0.0:
		var ec := minf(ecc, 0.9999)
		var sin_e: float = sqrt(maxf(1.0 - ec * ec, 0.0)) * sin(true_anom)
		var cos_e: float = ec + cos(true_anom)
		var E: float = atan2(sin_e, cos_e)
		var M: float = fposmod(E - ec * sin(E), TAU)
		var n_mean: float = TAU / period
		time_to_pe = fposmod(TAU - M, TAU) / n_mean
		time_to_ap = fposmod(PI - M, TAU) / n_mean
	elif is_hyperbolic and sma < 0.0 and ecc > 1.0001:
		var n_hyp: float = sqrt(mu / pow(-sma, 3.0))
		var tan_half: float = tan(clampf(true_anom * 0.5, -1.5, 1.5)) * sqrt((ecc - 1.0) / (ecc + 1.0))
		if absf(tan_half) < 0.999:
			var H: float = 2.0 * atanh(tan_half)
			var Mh: float = ecc * sinh(H) - H
			if Mh < 0.0:
				time_to_pe = -Mh / n_hyp

	return {
		"valid": true,
		"ecc": ecc,
		"sma": sma,
		"p": p,
		"r_pe": r_pe,
		"r_ap": r_ap,
		"ap_alt": ap_alt,
		"pe_alt": pe_alt,
		"period": period,
		"inc_deg": inc_deg,
		"time_to_ap": time_to_ap,
		"time_to_pe": time_to_pe,
		"is_hyperbolic": is_hyperbolic,
		"p_hat": p_hat,
		"q_hat": q_hat,
		"h_hat": h_hat,
		"true_anom": true_anom,
		"ap_pos": (-p_hat * r_ap) if is_finite(r_ap) else Vector3.ZERO,
		"pe_pos": p_hat * r_pe,
		"is_orbit": (not is_hyperbolic) and pe_alt > 100.0,
	}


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
		for _it in 8:
			var f_val: float = E - ec * sin(E) - M1
			var fp: float = maxf(1.0 - ec * cos(E), 1e-5)
			E -= f_val / fp
		nu_new = atan2(sqrt(maxf(1.0 - ec * ec, 0.0)) * sin(E), cos(E) - ec)
	elif sma < 0.0 and ecc > 1.0005:
		var n_hyp: float = sqrt(mu / pow(-sma, 3.0))
		var th0: float = clampf(tan(clampf(nu0 * 0.5, -1.48, 1.48)) * sqrt((ecc - 1.0) / (ecc + 1.0)), -0.995, 0.995)
		var H0: float = 2.0 * atanh(th0)
		var Mh1: float = (ecc * sinh(H0) - H0) + n_hyp * dt_ahead
		var H: float = asinh(Mh1 / ecc)
		for _it in 8:
			var fh: float = ecc * sinh(H) - H - Mh1
			var fhp: float = maxf(ecc * cosh(H) - 1.0, 1e-5)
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


## Samples 3D points along the Keplerian orbit curve relative to the parent body center.
static func sample_orbit_points(orb: Dictionary, soi_radius: float, body_radius: float, steps: int = 96) -> PackedVector3Array:
	var pts := PackedVector3Array()
	if not orb.get("valid", false):
		return pts
	var ecc: float = orb["ecc"]
	var p: float = orb["p"]
	var p_hat: Vector3 = orb["p_hat"]
	var q_hat: Vector3 = orb["q_hat"]

	if p < 1.0:
		return pts

	if not orb["is_hyperbolic"]:
		for i in range(steps + 1):
			var nu: float = TAU * float(i) / float(steps)
			var denom: float = 1.0 + ecc * cos(nu)
			if denom <= 0.01:
				continue
			var rad: float = clampf(p / denom, body_radius * 0.5, soi_radius * 1.15)
			pts.append((p_hat * cos(nu) + q_hat * sin(nu)) * rad)
	else:
		# Hyperbolic / escape arc clipped to SOI
		var max_nu: float = acos(clampf(-1.0 / maxf(ecc, 1.001), -0.995, 0.995)) * 0.92
		var start_nu: float = clampf(orb["true_anom"], -max_nu, max_nu)
		var end_nu: float = max_nu
		for i in range(steps + 1):
			var nu: float = lerpf(start_nu, end_nu, float(i) / float(steps))
			var denom: float = 1.0 + ecc * cos(nu)
			if denom <= 0.02:
				break
			var rad: float = p / denom
			if rad > soi_radius * 1.08:
				break
			pts.append((p_hat * cos(nu) + q_hat * sin(nu)) * rad)
	return pts


## Substepped Velocity-Verlet symplectic integrator for high-warp stable orbital coasting!
static func integrate_orbit_verlet(r_d: PackedFloat64Array, v_d: PackedFloat64Array, mu: float, dt: float, substeps: int = 16) -> Array:
	var rx: float = r_d[0]
	var ry: float = r_d[1]
	var rz: float = r_d[2]
	var vx: float = v_d[0]
	var vy: float = v_d[1]
	var vz: float = v_d[2]
	var h: float = dt / float(maxi(substeps, 1))

	var r2: float = rx * rx + ry * ry + rz * rz
	var r3: float = maxf(r2 * sqrt(r2), 1.0)
	var ax: float = -mu * rx / r3
	var ay: float = -mu * ry / r3
	var az: float = -mu * rz / r3

	for _i in range(substeps):
		vx += 0.5 * ax * h
		vy += 0.5 * ay * h
		vz += 0.5 * az * h
		rx += vx * h
		ry += vy * h
		rz += vz * h
		r2 = rx * rx + ry * ry + rz * rz
		r3 = maxf(r2 * sqrt(r2), 1.0)
		ax = -mu * rx / r3
		ay = -mu * ry / r3
		az = -mu * rz / r3
		vx += 0.5 * ax * h
		vy += 0.5 * ay * h
		vz += 0.5 * az * h

	return [PackedFloat64Array([rx, ry, rz]), PackedFloat64Array([vx, vy, vz])]


## Computes intuitive KSP-style Transfer Guidance toward a Target Body.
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
	var dir_to_target := rel_to_target.normalized()

	# Case 1: Transfer from Terra to Luna (target orbits current_body)
	if target_body.parent_id == current_body.id:
		var r_ship := to_vec3(sub64(ship_pos_d, current_body.pos_d))
		var v_ship := to_vec3(sub64(ship_vel_d, current_body.vel_d))
		var r1: float = maxf(r_ship.length(), current_body.radius + 3000.0)
		var r2: float = target_body.orbit_radius
		var v_circ: float = sqrt(current_body.mu / r1)
		var v_trans: float = sqrt(current_body.mu * (2.0 / r1 - 2.0 / (r1 + r2)))
		var need_dv: float = maxf(v_trans - v_circ, 0.0)
		# Recommended intercept aim: lead ahead of target along its orbital motion
		var t_flight: float = PI * sqrt(pow((r1 + r2) * 0.5, 3.0) / current_body.mu)
		var lead_pos := to_vec3(sub64(target_body.pos_d, current_body.pos_d)) + to_vec3(target_body.vel_d) * (t_flight * 0.45)
		var aim_dir := (lead_pos - r_ship).normalized()
		if v_ship.length() > 80.0:
			aim_dir = (aim_dir * 0.55 + v_ship.normalized() * 0.45).normalized()
		return {
			"valid": true,
			"mode": "MOON_TRANSFER",
			"status": "To %s: Aim TGT (magenta) & burn ~%.0f m/s!" % [target_body.display_name, need_dv],
			"burn_dir": aim_dir,
			"dist": dist_surface,
			"est_dv": need_dv,
		}

	# Case 2: Interplanetary transfer (different parent or in solar orbit)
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
