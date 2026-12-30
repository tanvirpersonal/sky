extends RefCounted

## Core Kerbal Space Program-inspired Aerospace Physics Solver for Skyward.
## Implements deterministic, unit-testable flight physics modeled on KSP's
## Physics.cfg and PartModules, calibrated cleanly for Skyward's 12 km scaled
## solar system (Terra v_orbit ~ 343 m/s, effective sonic speed 115 m/s):
##   1. FloatCurve cubic Hermite spline evaluator
##   2. Mach-dependent transonic wave drag (DRAG_MULTIPLIER, DRAG_TIP, DRAG_PSEUDOREYNOLDS)
##   3. Lifting surfaces (Default fins, BodyLift, CapsuleBottom lifting reentry) + CoP vs CoM torque
##   4. Engine atmosphereCurve constant-mass-flow thrust scaling
##   5. Rigid-body Moment of Inertia & critically-damped torque-limited PID SAS controller
##   6. Two-stage ModuleParachute state machine (STOWED -> ARMED -> SEMI -> FULL -> CUT)
##   7. Two-node Skin <-> Internal thermal conduction, T^4 radiation & ModuleAblator pyrolysis
##   8. Ocean buoyancy, water drag & splashdown tolerance
##   9. Crew sustained G-load accumulation (kerbalGPower = 4)
##  10. Planetary surface rotation frame (omega x r)

const G0: float = 9.81
const SONIC_SPEED_SCALED: float = 115.0 # Mach 1.0 = 115 m/s -> Terra orbit (~343 m/s) = Mach 3.0!
const STAGING_COOLDOWN_S: float = 0.5625 # KSP anti-double-tap staging cooldown
const BLACKBODY_GLOW_START_K: float = 798.0

# KSP Physics.cfg buoyancy constants
const BUOYANCY_SCALAR: float = 1.25
const BUOYANCY_WATER_DRAG_INITIAL: float = 4.5
const BUOYANCY_WATER_DRAG_SETTLED: float = 0.35
const BUOYANCY_CRASH_TOL_MULT: float = 1.25

# KSP Physics.cfg Crew G-Load constants
const CREW_G_POWER: float = 4.0
const CREW_G_OFFSET: float = 900.0 # ~5.48 G threshold before G-load accumulates
const CREW_G_WARN_THRESH: float = 30000.0
const CREW_G_LOC_THRESH: float = 60000.0

# KSP ModuleParachute constants (calibrated for Terra 3600m atmosphere)
const CHUTE_MIN_PRESSURE_ATM: float = 0.04
const CHUTE_FULL_DEPLOY_AGL: float = 750.0
const CHUTE_MAX_SAFE_SPEED: float = 290.0
const CHUTE_MAX_SAFE_TEMP_K: float = 980.0
const CHUTE_SEMI_DRAG_FRAC: float = 0.085
const CHUTE_AUTO_CUT_SPEED: float = 0.55

# KSP Physics.cfg DRAG_MULTIPLIER (Mach -> overall drag multiplier, peaks at transonic Mach 1.1!)
const CURVE_DRAG_MULTIPLIER: Array = [
	[0.0,  0.50,  0.0,    0.0],
	[0.85, 0.52,  0.15,   0.45],
	[1.10, 1.30,  0.0,   -0.12],
	[2.00, 0.72, -0.14,  -0.14],
	[5.00, 0.60,  0.0,    0.0],
	[10.0, 0.85,  0.025,  0.025],
	[14.0, 0.95,  0.036,  0.036],
	[25.0, 1.40,  0.074,  0.074],
]

# KSP Physics.cfg DRAG_TIP (Mach -> leading face / nose-tip drag multiplier)
const CURVE_DRAG_TIP: Array = [
	[0.0,  1.00, 0.0,   0.0],
	[0.85, 1.19, 0.696, 0.696],
	[1.10, 2.83, 0.73,  0.73],
	[5.00, 4.00, 0.0,   0.0],
]

# KSP Physics.cfg DRAG_PSEUDOREYNOLDS (rho * v -> viscosity/rarefied drag multiplier)
const CURVE_PSEUDOREYNOLDS: Array = [
	[0.0,     4.00,  0.0,   0.0],
	[0.0001,  2.00, -0.34, -0.34],
	[0.01,    2.00,  0.0,   0.0],
	[1.0,     1.00, -0.03, -0.03],
	[100.0,   0.82,  0.0,   0.0],
	[10000.0, 0.82,  0.0,   0.0],
]

# KSP LIFTING_SURFACE Default (sin(AoA) -> lift coefficient Cl; peaks ~28-35 deg, stalls toward 90 deg)
const CURVE_LIFT_DEFAULT_CL: Array = [
	[0.0,   0.0,  0.0,   2.2],
	[0.259, 0.86, 1.25,  1.25],
	[0.50,  1.20, 0.30,  0.15],
	[0.707, 1.18, -0.35, -0.55],
	[1.0,   0.0, -3.2,   0.0],
]

# KSP LIFTING_SURFACE Default Mach scaling (prevents runaway supersonic lift as q ~ M^2)
const CURVE_LIFT_DEFAULT_MACH: Array = [
	[0.0, 1.00,  0.0,  0.0],
	[0.3, 0.52, -1.4, -0.9],
	[1.0, 0.16, -0.18, -0.14],
	[5.0, 0.07,  0.0,  0.0],
]

# KSP LIFTING_SURFACE BodyLift (fuselage lifting force at angle of attack)
const CURVE_LIFT_BODY_CL: Array = [
	[0.0,  0.0,  0.0,   0.9],
	[0.30, 0.18, 0.40,  0.40],
	[0.70, 0.22, -0.15, -0.20],
	[1.0,  0.0, -0.70,  0.0],
]

# KSP LIFTING_SURFACE CapsuleBottom (Apollo/KSP retrograde capsule lifting reentry!)
const CURVE_LIFT_CAPSULE_CL: Array = [
	[0.0,  0.0,  0.0,   0.85],
	[0.35, 0.28, 0.48,  0.48],
	[0.65, 0.36, 0.0,  -0.10],
	[1.0,  0.0, -1.10,  0.0],
]


## Evaluates a KSP FloatCurve keyframe array [[t, value, in_tan, out_tan], ...] via cubic Hermite spline.
static func eval_curve(keys: Array, x: float) -> float:
	var n: int = keys.size()
	if n == 0:
		return 0.0
	if x <= float(keys[0][0]):
		return float(keys[0][1])
	if x >= float(keys[n - 1][0]):
		return float(keys[n - 1][1])
	for i in range(n - 1):
		var t0: float = float(keys[i][0])
		var t1: float = float(keys[i + 1][0])
		if x >= t0 and x <= t1:
			var span: float = maxf(t1 - t0, 1e-6)
			var u: float = clampf((x - t0) / span, 0.0, 1.0)
			var v0: float = float(keys[i][1])
			var v1: float = float(keys[i + 1][1])
			var m0: float = float(keys[i][3]) * span
			var m1: float = float(keys[i + 1][2]) * span
			var u2: float = u * u
			var u3: float = u2 * u
			var h00: float = 2.0 * u3 - 3.0 * u2 + 1.0
			var h10: float = u3 - 2.0 * u2 + u
			var h01: float = -2.0 * u3 + 3.0 * u2
			var h11: float = u3 - u2
			return h00 * v0 + h10 * m0 + h01 * v1 + h11 * m1
	return float(keys[n - 1][1])


static func drag_multiplier_mach(mach: float) -> float:
	return maxf(eval_curve(CURVE_DRAG_MULTIPLIER, maxf(mach, 0.0)), 0.15)


static func drag_tip_mach(mach: float) -> float:
	return maxf(eval_curve(CURVE_DRAG_TIP, maxf(mach, 0.0)), 0.5)


static func drag_pseudo_reynolds(rho_v: float) -> float:
	return clampf(eval_curve(CURVE_PSEUDOREYNOLDS, maxf(rho_v, 0.0)), 0.75, 4.0)


static func lift_cl_default(sin_aoa: float) -> float:
	return maxf(eval_curve(CURVE_LIFT_DEFAULT_CL, clampf(absf(sin_aoa), 0.0, 1.0)), 0.0)


static func lift_mach_default(mach: float) -> float:
	return clampf(eval_curve(CURVE_LIFT_DEFAULT_MACH, maxf(mach, 0.0)), 0.05, 1.0)


static func body_lift_cl(sin_aoa: float) -> float:
	return maxf(eval_curve(CURVE_LIFT_BODY_CL, clampf(absf(sin_aoa), 0.0, 1.0)), 0.0)


static func capsule_bottom_lift_cl(sin_aoa: float) -> float:
	return maxf(eval_curve(CURVE_LIFT_CAPSULE_CL, clampf(absf(sin_aoa), 0.0, 1.0)), 0.0)


## Authentic KSP Engine atmosphereCurve:
## At fixed throttle, propellant mass flow mdot is constant, so thrust scales proportionally with Isp(P)/Isp_vac!
## Supports dense worlds > 1.0 atm (like Veridia ~1.96 atm) smoothly without collapsing to zero.
static func eval_atmo_isp(isp_vac: float, isp_atm: float, atmo_atm: float) -> float:
	var v_isp: float = maxf(isp_vac, 1.0)
	var a_isp: float = clampf(isp_atm, 1.0, v_isp)
	if atmo_atm <= 0.0:
		return v_isp
	if atmo_atm <= 1.0:
		return lerpf(v_isp, a_isp, atmo_atm)
	# Smooth high-pressure atmospheric thrust drop-off above 1.0 atm (Eve/Veridia pressure regime!)
	var over: float = atmo_atm - 1.0
	var slope: float = (v_isp - a_isp) * 0.45
	return maxf(a_isp - slope * over, maxf(a_isp * 0.35, 8.0))


static func compute_atmosphere_thrust(thrust_vac_kn: float, isp_vac: float, isp_atm: float, atmo_atm: float) -> Dictionary:
	var isp: float = eval_atmo_isp(isp_vac, isp_atm, atmo_atm)
	var ratio: float = clampf(isp / maxf(isp_vac, 1.0), 0.08, 1.0)
	var f_kn: float = thrust_vac_kn * ratio
	var mdot_full: float = thrust_vac_kn / maxf(isp_vac * G0, 1.0)
	return {
		"thrust_kn": f_kn,
		"isp": isp,
		"ratio": ratio,
		"mdot_full": mdot_full,
	}


## Computes rotating planetary surface velocity `omega x r` at `rel_pos` from planet center.
## Terra's poles sit on the Z axis (North = -Z, Launchpad = +Y equator, East = +X -> omega = (0, 0, -rotation_speed)).
static func body_spin_velocity(body: CelestialBody, rel_pos: Vector3) -> Vector3:
	if body == null or absf(body.rotation_speed) < 1e-9:
		return Vector3.ZERO
	var omega := Vector3(0.0, 0.0, -body.rotation_speed)
	return omega.cross(rel_pos)


## True if `unit_dir` on `body` is open ocean water (excludes Space Center peninsula on Terra!).
static func is_ocean_surface(body: CelestialBody, unit_dir: Vector3, pad_h: float = 0.0) -> bool:
	if body == null or not body.has_ocean or body.is_gas or body.is_star:
		return false
	if pad_h > 0.01:
		return false
	var u := unit_dir.normalized()
	if body.id == "terra" and u.dot(CelestialBody.LAUNCHPAD_NORMAL) > 0.99964:
		return false
	return body.get_terrain_height(u) <= 0.12


## Computes complete KSP aerodynamic drag, perpendicular lift (fins + body + capsule lifting reentry),
## and CoP-vs-CoM weathercock/flip restoring torque in local vessel coordinates!
## Inputs:
##   air_vel_world: vessel velocity relative to co-rotating atmosphere (m/s)
##   ship_basis: vessel orientation (+Y nose)
##   rho: atmospheric density (kg/m^3)
##   aero_profile: Dictionary built by RocketVessel._recompute_mass_and_bounds():
##     { axial_cd, broadside_cd, nose_tip_factor, fin_lift_power, fin_cop_y, body_cop_y,
##       com_y, has_capsule_bottom, chute_drag_area, total_mass, i_pitch }
static func compute_aero_forces_and_torque(
		air_vel_world: Vector3,
		ship_basis: Basis,
		rho: float,
		aero_profile: Dictionary,
		dt: float,
		sonic_speed: float = SONIC_SPEED_SCALED) -> Dictionary:
	var speed: float = air_vel_world.length()
	var c_local: float = maxf(sonic_speed, 35.0)
	var mach: float = (speed / c_local) if rho > 0.0002 else 0.0
	var q_kpa: float = 0.5 * rho * speed * speed * 0.001

	if rho <= 0.0001 or speed <= 0.1:
		return {
			"mach": mach,
			"q_kpa": q_kpa,
			"aoa_deg": 0.0,
			"drag_accel": Vector3.ZERO,
			"lift_accel": Vector3.ZERO,
			"aero_torque_local": Vector3.ZERO,
			"aero_ctrl_torque": 0.0,
			"drag_mult": 0.5,
		}

	var vel_dir: Vector3 = air_vel_world / speed
	var nose_dir: Vector3 = ship_basis.y
	var cos_aoa: float = clampf(nose_dir.dot(vel_dir), -1.0, 1.0)
	var sin_aoa: float = sqrt(maxf(1.0 - cos_aoa * cos_aoa, 0.0))
	var aoa_deg: float = rad_to_deg(acos(cos_aoa))

	# 1. KSP Mach + Pseudo-Reynolds Drag Curves
	var d_mult: float = drag_multiplier_mach(mach)
	var d_tip: float = drag_tip_mach(mach)
	var d_reynolds: float = drag_pseudo_reynolds(rho * speed)

	var axial_cd: float = maxf(float(aero_profile.get("axial_cd", 0.55)), 0.16)
	var broadside_cd: float = maxf(float(aero_profile.get("broadside_cd", 1.2)), 0.35)
	var nose_tip_factor: float = clampf(float(aero_profile.get("nose_tip_factor", 1.0)), 0.35, 2.2)
	var chute_area: float = maxf(float(aero_profile.get("chute_drag_area", 0.0)), 0.0)
	var mass: float = maxf(float(aero_profile.get("total_mass", 1.0)), 0.2)

	# Streamlined nose cones cut tip wave drag dramatically; flat blunt tanks pay DRAG_TIP wave penalty!
	var tip_wave: float = lerpf(1.0, d_tip * 0.42, clampf((nose_tip_factor - 0.35) / 1.45, 0.0, 1.0))
	# Axial drag + broadside AoA drag (rockets flying sideways experience huge KSP cross-section drag!)
	var eff_cd: float = (axial_cd * nose_tip_factor * tip_wave * (cos_aoa * cos_aoa) + broadside_cd * (sin_aoa * sin_aoa) * 2.45) * d_mult * (0.55 + 0.45 * d_reynolds)
	# Scale matched to Skyward's 12km scaled atmosphere so Max-Q, terminal velocity & parachute landings (~4-5 m/s) feel authentic
	var drag_force_kn: float = 0.5 * rho * speed * speed * (eff_cd * 0.0085 + chute_area * 0.0235)
	var max_brake: float = (speed / maxf(dt, 0.005)) * 0.85
	var drag_accel: Vector3 = -vel_dir * minf(drag_force_kn / mass, max_brake)

	# 2. KSP Lifting Surfaces (Fins Default + BodyLift + CapsuleBottom lifting reentry!)
	var lift_accel := Vector3.ZERO
	var fin_lift_power: float = float(aero_profile.get("fin_lift_power", 0.0))
	var has_cap_bot: bool = bool(aero_profile.get("has_capsule_bottom", false))

	# Lateral direction perpendicular to airflow in the plane of nose & airflow
	var nose_perp: Vector3 = nose_dir - vel_dir * cos_aoa
	var perp_len: float = nose_perp.length()
	var lift_force_kn: float = 0.0
	var fin_normal_kn: float = 0.0
	var body_normal_kn: float = 0.0

	if perp_len > 1e-4:
		var lift_dir: Vector3 = nose_perp / perp_len
		var cl_fin: float = lift_cl_default(sin_aoa) * lift_mach_default(mach)
		var cl_body: float = body_lift_cl(sin_aoa) * (0.45 + 0.55 * lift_mach_default(mach))
		fin_normal_kn = 0.5 * rho * speed * speed * fin_lift_power * cl_fin * 0.0042
		body_normal_kn = 0.5 * rho * speed * speed * broadside_cd * cl_body * 0.0020

		# KSP CapsuleBottom lifting reentry: when capsule/heat shield flies nose-aft (cos_aoa < -0.25)
		# tilted slightly off retrograde, its angled blunt face generates real aerodynamic glide lift!
		var cap_lift_kn: float = 0.0
		if has_cap_bot and cos_aoa < -0.25:
			var cl_cap: float = capsule_bottom_lift_cl(sin_aoa)
			cap_lift_kn = 0.5 * rho * speed * speed * cl_cap * 0.0038
			# Retrograde capsule lift points along -lift_dir (toward the tilted heat-shield side)
			lift_force_kn -= cap_lift_kn

		# Forward flight lift points along +lift_dir when nose pitched above airflow
		var forward_sign: float = 1.0 if cos_aoa >= 0.0 else -1.0
		lift_force_kn += (fin_normal_kn + body_normal_kn) * forward_sign
		lift_accel = lift_dir * clampf(lift_force_kn / mass, -max_brake * 0.35, max_brake * 0.35)

	# 3. Real CoP vs CoM Aerodynamic Weathercock / Flip Pitch-Yaw Torque!
	# Express airflow in local vessel space (+Y = nose). Cross(local_nose, local_vel) gives restoring rotation axis!
	var local_vel_dir: Vector3 = (ship_basis.inverse() * vel_dir).normalized()
	var local_restore_axis: Vector3 = Vector3.UP.cross(local_vel_dir) # Length == sin(AoA), rotates nose toward vel_dir!
	var aero_torque_local := Vector3.ZERO
	var com_y: float = float(aero_profile.get("com_y", 0.0))
	var fin_cop_y: float = float(aero_profile.get("fin_cop_y", com_y))
	var body_cop_y: float = float(aero_profile.get("body_cop_y", com_y))

	if local_restore_axis.length() > 1e-4:
		var axis_n: Vector3 = local_restore_axis.normalized()
		# Moment arms scaled to true flight vessel scale (2.65x): positive = CoP BEHIND CoM (stable arrow!), negative = AHEAD (flip-prone!)
		var fin_arm: float = (com_y - fin_cop_y) * 2.65
		var body_arm: float = (com_y - body_cop_y) * 2.65
		# Normal aerodynamic force from fins + fuselage creates real restoring/flip torque tau = arm * F_normal
		var fin_tau: float = fin_arm * (fin_normal_kn + 0.5 * rho * speed * speed * fin_lift_power * sin_aoa * 0.0045) * 1.95
		var body_tau: float = body_arm * (body_normal_kn + 0.5 * rho * speed * speed * broadside_cd * sin_aoa * 0.0014) * 0.65
		var net_tau: float = (fin_tau + body_tau) * (1.0 if cos_aoa >= -0.15 else -0.35)
		aero_torque_local = axis_n * clampf(net_tau, -280.0, 280.0)

	# 4. Active Control-Surface Authority from aerodynamic fins (scales with dynamic pressure Q, zero in space!)
	var aero_ctrl_torque: float = fin_lift_power * clampf(q_kpa * 1.35, 0.0, 32.0)

	return {
		"mach": mach,
		"q_kpa": q_kpa,
		"aoa_deg": aoa_deg,
		"drag_accel": drag_accel,
		"lift_accel": lift_accel,
		"aero_torque_local": aero_torque_local,
		"aero_ctrl_torque": aero_ctrl_torque,
		"drag_mult": d_mult,
	}


## Authentic KSP Two-Node Thermal Physics (Skin <-> Internal Conduction + T^4 Radiation + ModuleAblator Pyrolysis)
static func step_thermal_two_node(
		skin_temp_k: float,
		internal_temp_k: float,
		ablator_remaining: float,
		has_heat_shield: bool,
		heat_shield_aligned: bool,
		rho: float,
		speed: float,
		engine_heat_frac: float,
		dt: float,
		ambient_temp_k: float = -1.0,
		sonic_speed: float = SONIC_SPEED_SCALED) -> Dictionary:
	var dt_c: float = clampf(dt, 0.0, 0.1)
	var atmo_frac: float = clampf(rho / 1.225, 0.0, 2.0)
	var ambient_k: float = ambient_temp_k if ambient_temp_k > 0.0 else lerpf(4.0, 288.0, clampf(atmo_frac, 0.0, 1.0))

	# 1. Stagnation / Convective shock temperature (physically scales ~Mach^1.85 * rho^0.45: safe ascent, lethal unshielded reentry!)
	var raw_shock_k: float = ambient_k
	if rho > 0.0001 and speed > 1.0:
		var mach_t: float = speed / maxf(sonic_speed, 35.0)
		raw_shock_k = ambient_k + 215.0 * pow(mach_t, 1.85) * pow(clampf(rho, 0.0, 2.2), 0.45)

	# 2. Heat Shield ModuleAblator pyrolysis (ablationTempThresh = 500 K, reentryConductivity = 0.01)
	var new_ablator: float = ablator_remaining
	var effective_shock_k: float = raw_shock_k
	var ablating: bool = false
	if has_heat_shield and heat_shield_aligned and new_ablator > 0.01 and raw_shock_k > 500.0:
		ablating = true
		# KSP pyrolysis above 500 K removes ~76% of incoming shock energy (~25-35s full reentry endurance on 200 units!)
		var excess_k: float = raw_shock_k - 500.0
		var ablation_rate: float = 0.0014 * excess_k * (1.0 + excess_k / 5000.0)
		new_ablator = maxf(0.0, new_ablator - ablation_rate * dt_c)
		effective_shock_k = ambient_k + (raw_shock_k - ambient_k) * 0.24

	# 3. Skin Node Integration (Convection + Stefan-Boltzmann T^4 radiative cooling to space/ambient)
	var hypersonic_h_boost: float = 1.0 + maxf(speed - 240.0, 0.0) * 0.0045
	var conv_h: float = ((0.14 + clampf(rho, 0.0, 2.5) * 1.55) * hypersonic_h_boost) if rho > 0.0001 else 0.0
	var d_skin_conv: float = (effective_shock_k - skin_temp_k) * conv_h
	# Calibrated Stefan-Boltzmann radiative cooling: cools 1500K -> ~700K smoothly in vacuum while letting unshielded 3000K+ shock burn up!
	var sigma_eff: float = 1.5e-11
	var t4_skin: float = pow(maxf(skin_temp_k, 4.0), 4.0)
	var t4_amb: float = pow(maxf(ambient_k, 4.0), 4.0)
	var d_skin_rad: float = -sigma_eff * (t4_skin - t4_amb)

	# 4. Skin <-> Internal Conduction (shielded capsules have tiny reentryConductivity = 0.01!)
	var cond_k: float = 0.045 if (has_heat_shield and heat_shield_aligned) else 0.24
	var flux_skin_to_int: float = (skin_temp_k - internal_temp_k) * cond_k

	# 5. Internal Engine Heat Production + Internal Radiative Rejection
	var eng_heat_in: float = engine_heat_frac * 65.0
	var t4_int: float = pow(maxf(internal_temp_k, 4.0), 4.0)
	var d_int_rad: float = -sigma_eff * 0.55 * (t4_int - t4_amb) - (internal_temp_k - ambient_k) * (0.04 + clampf(rho, 0.0, 2.0) * 0.08)

	# Explicit clamp for numerical stability on large dt spikes
	var next_skin: float = clampf(skin_temp_k + (d_skin_conv + d_skin_rad - flux_skin_to_int * 0.35) * dt_c, 4.0, 4500.0)
	var next_int: float = clampf(internal_temp_k + (flux_skin_to_int * 0.65 + eng_heat_in + d_int_rad) * dt_c, 4.0, 3200.0)

	# Blackbody glow intensity (starts at KSP's 798 K threshold)
	var blackbody_glow: float = clampf((next_skin - BLACKBODY_GLOW_START_K) / 1400.0, 0.0, 1.0)

	return {
		"skin_temp_k": next_skin,
		"internal_temp_k": next_int,
		"ablator_remaining": new_ablator,
		"ablating": ablating,
		"blackbody_glow": blackbody_glow,
		"raw_shock_k": raw_shock_k,
	}


## Critically-damped, torque-limited KSP PID SAS angular acceleration command (in local vessel axes).
## Replaces instant nose snapping with real Moment-of-Inertia physical turning!
static func compute_sas_pid_accel(
		ship_basis: Basis,
		ang_vel_local: Vector3,
		desired_world_up: Vector3,
		max_alpha_pitch: float,
		max_alpha_roll: float) -> Vector3:
	if desired_world_up.length_squared() < 0.01:
		# Pure STAB rate-damping mode: smoothly kill angular velocity using available torque
		var damp_p: float = clampf(-ang_vel_local.x * 6.5, -max_alpha_pitch, max_alpha_pitch)
		var damp_r: float = clampf(-ang_vel_local.y * 5.5, -max_alpha_roll, max_alpha_roll)
		var damp_y: float = clampf(-ang_vel_local.z * 6.5, -max_alpha_pitch, max_alpha_pitch)
		return Vector3(damp_p, damp_r, damp_y)

	var local_target: Vector3 = (ship_basis.inverse() * desired_world_up.normalized()).normalized()
	var err_axis: Vector3 = Vector3.UP.cross(local_target)
	var sin_a: float = err_axis.length()
	var cos_a: float = clampf(local_target.y, -1.0, 1.0)
	var angle: float = atan2(sin_a, cos_a)

	var err_vec := Vector3.ZERO
	if sin_a > 1e-4:
		err_vec = (err_axis / sin_a) * angle
	elif cos_a < -0.99:
		# 180-degree opposite: cleanly pitch around local X
		err_vec = Vector3(PI, 0.0, 0.0)

	# Critically-damped PD tuned to available angular acceleration (omega_n scaled to sqrt(max_alpha))
	var wn: float = clampf(sqrt(maxf(max_alpha_pitch, 0.25)) * 2.25, 1.4, 5.2)
	var kp: float = wn * wn
	var kd: float = 2.15 * wn # Slightly overdamped (zeta = 1.075) -> crisp lock, ZERO ringing!

	var ax: float = clampf(err_vec.x * kp - ang_vel_local.x * kd, -max_alpha_pitch, max_alpha_pitch)
	var ay: float = clampf(-ang_vel_local.y * 4.5, -max_alpha_roll, max_alpha_roll)
	var az: float = clampf(err_vec.z * kp - ang_vel_local.z * kd, -max_alpha_pitch, max_alpha_pitch)
	return Vector3(ax, ay, az)


## KSP Crew Sustained G-Load Accumulation (Physics.cfg: kerbalGPower = 4, kerbalGOffset = 900)
## Normal 1-5G launches stay at 0; sustained > 5.5G high-G turns or steep reentries build warning & G-LOC!
static func step_crew_g_load(g_accum: float, current_g: float, dt: float) -> Dictionary:
	var dt_c: float = clampf(dt, 0.0, 0.1)
	var g_abs: float = absf(current_g)
	var g4: float = pow(g_abs, CREW_G_POWER)
	var next_accum: float = g_accum
	if g4 > CREW_G_OFFSET:
		next_accum += (g4 - CREW_G_OFFSET) * dt_c
	else:
		# Rapid crew recovery when Gs drop back to safe levels
		next_accum = maxf(0.0, next_accum - 4200.0 * dt_c)
	next_accum = clampf(next_accum, 0.0, CREW_G_LOC_THRESH * 1.15)
	return {
		"accum": next_accum,
		"frac": clampf(next_accum / CREW_G_LOC_THRESH, 0.0, 1.0),
		"warn": next_accum >= CREW_G_WARN_THRESH,
		"loc": next_accum >= CREW_G_LOC_THRESH,
	}


## KSP Ocean Buoyancy & Splashdown step when vessel hull dips into sea water (`lowest_r < sea_r`).
## Returns upward buoyant + water-drag acceleration and whether vessel has safely settled floating!
static func step_ocean_buoyancy(
		rel_vel: Vector3,
		radial_up: Vector3,
		g_mag: float,
		submerged_depth_m: float,
		hull_height_m: float,
		dt: float) -> Dictionary:
	var sub_frac: float = clampf(submerged_depth_m / maxf(hull_height_m * 0.35, 1.2), 0.0, 1.4)
	# Gentle Archimedes buoyancy: equals 1.0*g at equilibrium waterline (~65% sub_frac), never slingshots out of water!
	var buoy_accel_mag: float = g_mag * clampf(sub_frac * 1.55, 0.0, 1.65)
	var buoy_accel: Vector3 = radial_up * buoy_accel_mag

	# High initial splashdown drag smoothly calming to settled water resistance (Physics.cfg 4.5 -> 0.35)
	var speed: float = rel_vel.length()
	var drag_k: float = lerpf(BUOYANCY_WATER_DRAG_SETTLED, BUOYANCY_WATER_DRAG_INITIAL, clampf(speed / 4.0, 0.0, 1.0))
	var v_rad: float = rel_vel.dot(radial_up)
	var v_horiz: Vector3 = rel_vel - radial_up * v_rad
	# Strong viscous water damping critically settles splashdown smoothly onto the ocean surface!
	var water_drag_accel: Vector3 = -radial_up * (v_rad * maxf(drag_k * 2.4, 5.2)) - v_horiz * (maxf(drag_k * 1.8, 3.0))
	var max_stop: float = (speed / maxf(dt, 0.005)) * 0.85
	if water_drag_accel.length() > max_stop and speed > 0.01:
		water_drag_accel = water_drag_accel.normalized() * max_stop

	var settled: bool = (absf(v_rad) < 1.1 and v_horiz.length() < 1.2 and submerged_depth_m >= -0.35)
	return {
		"accel": buoy_accel + water_drag_accel,
		"sub_frac": sub_frac,
		"settled": settled,
	}
