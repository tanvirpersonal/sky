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
		"is_hyperbolic": is_hyperbolic,
		"p_hat": p_hat,
		"q_hat": q_hat,
		"h_hat": h_hat,
		"true_anom": true_anom,
		"ap_pos": (-p_hat * r_ap) if is_finite(r_ap) else Vector3.ZERO,
		"pe_pos": p_hat * r_pe,
		"is_orbit": (not is_hyperbolic) and pe_alt > 100.0,
	}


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
