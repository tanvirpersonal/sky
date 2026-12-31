extends RefCounted

## Deterministic 3D Spherical Gerstner Ocean Wave & Multi-Point Hydrodynamics Solver.
## Shared wave constants match `assets/shaders/ocean_water.gdshader` and
## `assets/shaders/planet_surface.gdshader` 1-to-1 so floating spacecraft visibly
## ride, heave, pitch, roll, splash, and drift on the EXACT same 3D ocean swells!

# 4 pole-free 3D planetary wave vectors (rad/m), amplitudes (m), and angular speeds (rad/s)
# Evaluated directly as phase_i = dot(planet_pos, K_i) - OMEGA_i * ocean_time -> ZERO UV/pole seams!
const WAVE_K: Array[Vector3] = [
	Vector3( 0.145,  0.042,  0.072), # Primary long ocean swell (~38 m wavelength)
	Vector3(-0.115,  0.068,  0.245), # Secondary cross swell (~22 m wavelength)
	Vector3( 0.380, -0.175, -0.330), # Medium wind chop (~11.8 m wavelength)
	Vector3(-0.680,  0.390,  0.640), # Short surface wavelet (~6.2 m wavelength)
]
const WAVE_AMP: PackedFloat32Array = [0.56, 0.30, 0.13, 0.055]
const WAVE_OMEGA: PackedFloat32Array = [1.18, 1.64, 2.42, 3.30]

const REF_WATER_DENSITY: float = 1025.0 # Terra ocean seawater (kg/m^3)
const SPLASH_CRASH_MULT: float = 1.45 # Realistic Apollo/KSP capsule water splashdown tolerance (~10.4 m/s)


## Liquid ocean density (kg/m^3) per planet (affects buoyancy float height & hydrodynamic drag!).
static func get_liquid_density(body: CelestialBody) -> float:
	if body == null:
		return REF_WATER_DENSITY
	match body.id:
		"terra": return 1025.0
		"veridia": return 1380.0 # Heavy mineral emerald sea -> vessels float higher!
		"nehal": return 960.0    # Lighter warm ocean
		_:
			return lerpf(920.0, 1280.0, clampf(1.0 - body.warmth * 0.5, 0.0, 1.0))


## Wave amplitude multiplier per planet (calmer on thin-atmo worlds, bigger swells on thick-atmo worlds).
static func get_wave_scale(body: CelestialBody) -> float:
	if body == null:
		return 1.0
	if not body.has_atmosphere:
		return 0.35
	return clampf(0.68 + (body.atmo_density_sl / 1.225) * 0.32, 0.55, 1.45)


## Exact deterministic 3D Gerstner ocean wave height, tangent surface normal, orbital velocity & crest foam.
## `planet_rel_pos` is position relative to planet center (meters).
static func sample_wave(body: CelestialBody, planet_rel_pos: Vector3, ocean_time: float) -> Dictionary:
	var r_len: float = maxf(planet_rel_pos.length(), 1.0)
	var up: Vector3 = planet_rel_pos / r_len
	# Evaluate on mean sea sphere so wave height is purely a function of surface direction & time
	var sea_p: Vector3 = up * (body.radius if body != null else r_len)
	var w_scale: float = get_wave_scale(body)

	var h: float = 0.0
	var grad_h := Vector3.ZERO
	var orb_v := Vector3.ZERO
	var foam_acc: float = 0.0

	for i in range(4):
		var k_vec: Vector3 = WAVE_K[i]
		var amp: float = WAVE_AMP[i] * w_scale
		var om: float = WAVE_OMEGA[i]
		var phase: float = sea_p.dot(k_vec) - om * ocean_time
		var s: float = sin(phase)
		var c: float = cos(phase)
		h += amp * s
		grad_h += k_vec * (amp * c)
		var k_tang: Vector3 = k_vec - up * k_vec.dot(up)
		var kt_len: float = k_tang.length()
		if kt_len > 1e-4:
			orb_v += (k_tang / kt_len) * (amp * om * s * 0.65)
		if i < 2:
			foam_acc += maxf(s, 0.0) * (amp / maxf(w_scale, 0.1))

	# Tangent-plane wave normal on the sphere: n = normalize(up - grad_tangent)
	var grad_tang: Vector3 = grad_h - up * grad_h.dot(up)
	var wave_normal: Vector3 = (up - grad_tang).normalized()
	var crest_foam: float = clampf((foam_acc - 0.36) * 2.4, 0.0, 1.0)

	return {
		"height": h,
		"normal": wave_normal,
		"orbital_vel": orb_v,
		"crest_foam": crest_foam,
		"liquid_density": get_liquid_density(body),
	}


## How a hull floats, from its real mean density (mass / volume) and its shape.
## `eq` = share of the hull's vertical extent that sits under water at rest.
## Squat hulls (capsules) are ballasted by the heat shield and float upright;
## long rockets are unstable on end and topple onto their side.
static func float_profile(mass_t: float, volume_m3: float, height_m: float, width_m: float, liquid_density: float) -> Dictionary:
	var rel: float = (mass_t * 1000.0 / maxf(volume_m3, 0.1)) / liquid_density
	var lie_flat: bool = height_m / maxf(width_m, 0.1) > 1.9
	# a capsule's cone holds most of its volume low down, so it needs less draft
	var eq: float = clampf(rel, 0.2, 0.74) if lie_flat else clampf(rel * 0.55, 0.14, 0.85)
	return {"eq": eq, "lie_flat": lie_flat}


## Direction the hull's long axis wants to point while floating.
static func rest_axis(ship_basis: Basis, radial_up: Vector3, wave_normal: Vector3, lie_flat: bool) -> Vector3:
	var surf_up: Vector3 = radial_up.lerp(wave_normal, 0.75).normalized()
	if not lie_flat:
		return surf_up
	var flat: Vector3 = ship_basis.y - surf_up * ship_basis.y.dot(surf_up)
	if flat.length() < 0.05:
		flat = ship_basis.x - surf_up * ship_basis.x.dot(surf_up)
	return flat.normalized()


## Buoyancy + water drag + rotation for a hull in the sea. The hull is cut into
## slices along its axis; each slice pushes up by how much of it is under the
## live wave, so weight, shape and density decide how deep it rides.
static func step_multipoint_hydrodynamics(
		body: CelestialBody,
		rel_pos: Vector3,
		rel_vel: Vector3,
		ship_basis: Basis,
		ang_vel_local: Vector3,
		bottom_y: float,
		top_y: float,
		radius_m: float,
		profile: Dictionary,
		g_mag: float,
		ocean_time: float,
		dt: float) -> Dictionary:
	var radial_up: Vector3 = rel_pos / maxf(rel_pos.length(), 10.0)
	var sea_r: float = body.radius
	var center_wave := sample_wave(body, rel_pos, ocean_time)
	var liq_density: float = float(center_wave["liquid_density"])
	var density_ratio: float = liq_density / REF_WATER_DENSITY

	const SLICES := 6
	var seg: float = maxf(top_y - bottom_y, 1.0) / SLICES
	var cos_a: float = absf(ship_basis.y.dot(radial_up))
	var half_v: float = cos_a * seg * 0.5 + sqrt(maxf(1.0 - cos_a * cos_a, 0.0)) * radius_m
	half_v = maxf(half_v, 0.25)

	var sub_frac: float = 0.0
	var max_sub_depth: float = 0.0
	var avg_wave_normal := Vector3.ZERO
	var avg_wave_vel := Vector3.ZERO
	for idx in range(SLICES):
		var w_pt: Vector3 = rel_pos + ship_basis * Vector3(0.0, bottom_y + seg * (float(idx) + 0.5), 0.0)
		var winfo := sample_wave(body, w_pt, ocean_time)
		var depth: float = sea_r + float(winfo["height"]) - (w_pt.length() - half_v)
		sub_frac += clampf(depth / (2.0 * half_v), 0.0, 1.0) / SLICES
		max_sub_depth = maxf(max_sub_depth, depth)
		avg_wave_normal += (winfo["normal"] as Vector3) / SLICES
		avg_wave_vel += (winfo["orbital_vel"] as Vector3) / SLICES
	avg_wave_normal = avg_wave_normal.normalized()
	var wet: float = clampf(sub_frac * 2.5, 0.0, 1.0)

	# 1. Archimedes: weight is balanced exactly when `eq` of the hull is under water
	var buoy_accel: Vector3 = radial_up * (g_mag * minf(sub_frac / float(profile["eq"]), 2.8))

	# 2. Water drag relative to the moving water. Light enough to bob a few times
	var v_rel_water: Vector3 = rel_vel - avg_wave_vel * wet
	var v_rad: float = v_rel_water.dot(radial_up)
	var v_horiz: Vector3 = v_rel_water - radial_up * v_rad
	var spd_w: float = v_rel_water.length()
	var water_drag: Vector3 = (-radial_up * (v_rad * (1.7 + 0.32 * absf(v_rad)))
		- v_horiz * (1.5 + 0.22 * v_horiz.length())) * wet * density_ratio
	var max_stop: float = (spd_w / maxf(dt, 0.005)) * 0.85
	if water_drag.length() > max_stop and spd_w > 0.01:
		water_drag = water_drag.normalized() * max_stop

	# 3. Turn toward the floating pose: a capsule rights itself, a rocket topples over
	var lie_flat: bool = profile["lie_flat"]
	var axis: Vector3 = rest_axis(ship_basis, radial_up, avg_wave_normal, lie_flat)
	var local_axis: Vector3 = (ship_basis.inverse() * axis).normalized()
	var turn: Vector3 = Vector3.UP.cross(local_axis)
	var stiff: float = 1.9 if lie_flat else 4.6
	var damp: float = 1.7 if lie_flat else 1.9
	var ang_accel: Vector3 = ((turn * stiff - ang_vel_local * damp) * wet).limit_length(5.0)

	var tilt_left: float = ship_basis.y.angle_to(axis)
	var settled: bool = (absf(v_rad) < 0.8 and v_horiz.length() < 1.45 and max_sub_depth > 0.02
		and tilt_left < 0.16 and ang_vel_local.length() < 0.35)

	return {
		"accel": buoy_accel + water_drag,
		"ang_accel_local": ang_accel,
		"sub_frac": clampf(sub_frac, 0.0, 1.0),
		"max_sub_depth": max_sub_depth,
		"wave_height": float(center_wave["height"]),
		"wave_normal": avg_wave_normal,
		"wave_vel": avg_wave_vel,
		"crest_foam": float(center_wave["crest_foam"]),
		"water_speed": spd_w,
		"settled": settled,
	}
