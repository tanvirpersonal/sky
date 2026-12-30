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


## Multi-point 3D hydrodynamics & buoyancy solver:
## Samples 5 hull buoyancy points (center + 4 bottom perimeter pontoons) against the live 3D Gerstner ocean!
## Returns buoyant acceleration, hydrodynamic drag acceleration, wave-slope pitch/roll + metacentric righting torque,
## submerged fraction, live wave height/normal, and settled-floating state.
static func step_multipoint_hydrodynamics(
		body: CelestialBody,
		rel_pos: Vector3,
		rel_vel: Vector3,
		ship_basis: Basis,
		ang_vel_local: Vector3,
		lowest_local_y: float,
		hull_radius_m: float,
		hull_height_m: float,
		g_mag: float,
		i_pitch: float,
		ocean_time: float,
		dt: float) -> Dictionary:
	var dist: float = maxf(rel_pos.length(), 10.0)
	var radial_up: Vector3 = rel_pos / dist
	var sea_r: float = body.radius

	# Sample 5 hull buoyancy points (center bottom + 4 orthogonal perimeter points at hull waterline ring!)
	var ring_r: float = clampf(hull_radius_m, 1.2, 6.5)
	var bot_y: float = lowest_local_y
	var sample_local: Array[Vector3] = [
		Vector3(0.0, bot_y, 0.0),
		Vector3( ring_r, bot_y + 0.35, 0.0),
		Vector3(-ring_r, bot_y + 0.35, 0.0),
		Vector3(0.0, bot_y + 0.35,  ring_r),
		Vector3(0.0, bot_y + 0.35, -ring_r),
	]
	var weights: PackedFloat32Array = [0.36, 0.16, 0.16, 0.16, 0.16]

	var center_wave := sample_wave(body, rel_pos, ocean_time)
	var liq_density: float = float(center_wave["liquid_density"])
	var density_ratio: float = liq_density / REF_WATER_DENSITY
	var draft_scale: float = maxf(hull_height_m * 0.34, 1.4)

	var total_sub_frac: float = 0.0
	var max_sub_depth: float = 0.0
	var torque_local := Vector3.ZERO
	var avg_wave_normal := Vector3.ZERO
	var avg_wave_vel := Vector3.ZERO

	for idx in range(5):
		var lp: Vector3 = sample_local[idx]
		var w_pt: Vector3 = rel_pos + ship_basis * lp
		var pt_r: float = w_pt.length()
		var winfo := center_wave if idx == 0 else sample_wave(body, w_pt, ocean_time)
		var local_water_r: float = sea_r + float(winfo["height"])
		var sub_d: float = local_water_r - pt_r
		var w_i: float = weights[idx]
		avg_wave_normal += (winfo["normal"] as Vector3) * w_i
		avg_wave_vel += (winfo["orbital_vel"] as Vector3) * w_i
		if sub_d > 0.0:
			max_sub_depth = maxf(max_sub_depth, sub_d)
			var sf: float = clampf(sub_d / draft_scale, 0.0, 1.6)
			total_sub_frac += sf * w_i
			# Perimeter pontoon differential buoyancy creates genuine wave-slope pitch & roll torque!
			if idx > 0:
				var up_local: Vector3 = (ship_basis.inverse() * radial_up).normalized()
				var f_buoy_pt: Vector3 = up_local * (sf * g_mag * density_ratio * w_i * 5.2)
				torque_local += lp.cross(f_buoy_pt)

	avg_wave_normal = avg_wave_normal.normalized()

	# 1. Archimedes Buoyancy Acceleration (equilibrium float around sub_frac ~ 0.62, higher on dense Veridia ocean!)
	var buoy_mag: float = g_mag * density_ratio * clampf(total_sub_frac * 1.62, 0.0, 1.85)
	var buoy_accel: Vector3 = radial_up * buoy_mag

	# 2. Hydrodynamic Water Drag (linear + quadratic drag relative to live wave orbital velocity!)
	var v_rel_water: Vector3 = rel_vel - avg_wave_vel * clampf(total_sub_frac * 1.2, 0.0, 1.0)
	var v_rad: float = v_rel_water.dot(radial_up)
	var v_horiz: Vector3 = v_rel_water - radial_up * v_rad
	var spd_w: float = v_rel_water.length()
	var drag_k: float = lerpf(0.45, 4.6, clampf(spd_w / 4.2, 0.0, 1.0)) * density_ratio
	var sub_drag_k: float = clampf(total_sub_frac * 1.35 + (0.35 if max_sub_depth > 0.0 else 0.0), 0.0, 1.25)
	# Strong critically-damped vertical drag + quadratic wave-making horizontal drag
	var quad_h: float = 0.14 * v_horiz.length()
	var water_drag: Vector3 = (-radial_up * (v_rad * maxf(drag_k * 2.35, 5.0)) - v_horiz * (maxf(drag_k * 1.45, 2.2) + quad_h)) * sub_drag_k
	var max_stop: float = (spd_w / maxf(dt, 0.005)) * 0.85
	if water_drag.length() > max_stop and spd_w > 0.01:
		water_drag = water_drag.normalized() * max_stop

	# 3. Metacentric Righting Torque + Rotational Water Damping (floats upright while rolling organically with waves!)
	var target_up_world: Vector3 = radial_up.lerp(avg_wave_normal, 0.68).normalized()
	var local_target_up: Vector3 = (ship_basis.inverse() * target_up_world).normalized()
	var righting_axis: Vector3 = Vector3.UP.cross(local_target_up)
	var metacentric_alpha: Vector3 = righting_axis * (4.6 * clampf(sub_drag_k, 0.25, 1.0)) - ang_vel_local * (4.2 * clampf(sub_drag_k, 0.25, 1.0))
	var wave_alpha: Vector3 = (torque_local / maxf(i_pitch, 1.0)).limit_length(2.4)
	var total_ang_accel: Vector3 = (metacentric_alpha + wave_alpha).limit_length(6.5)

	var settled: bool = (absf(v_rad) < 1.15 and v_horiz.length() < 1.45 and max_sub_depth > 0.02)

	return {
		"accel": buoy_accel + water_drag,
		"ang_accel_local": total_ang_accel,
		"sub_frac": clampf(total_sub_frac, 0.0, 1.0),
		"max_sub_depth": max_sub_depth,
		"wave_height": float(center_wave["height"]),
		"wave_normal": avg_wave_normal,
		"wave_vel": avg_wave_vel,
		"crest_foam": float(center_wave["crest_foam"]),
		"water_speed": spd_w,
		"settled": settled,
	}
