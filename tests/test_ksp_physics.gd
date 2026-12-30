extends SceneTree
## Comprehensive verification suite for all 10 KSP flight physics mechanics in Skyward.
## Run: godot --headless --fixed-fps 60 -s tests/test_ksp_physics.gd

const KSPPhys := preload("res://scripts/flight/ksp_physics.gd")

var passed: int = 0
var failed: int = 0
var failures: Array[String] = []


func _check(cond: bool, name: String, detail: String = "") -> void:
	if cond:
		passed += 1
		print("  [PASS] ", name, (" (" + detail + ")" if detail != "" else ""))
	else:
		failed += 1
		var msg := name + (" :: " + detail if detail != "" else "")
		failures.append(msg)
		print("  [FAIL] ", msg)


func _initialize() -> void:
	call_deferred("_run_all")


func _run_all() -> void:
	print("=== KSP PHYSICS MECHANICS VERIFICATION SUITE ===")
	var pc = root.get_node_or_null("PartCatalog")
	var gs = root.get_node_or_null("GameState")
	_check(pc != null and gs != null, "Autoloads registered (PartCatalog & GameState)")
	if pc == null or gs == null:
		quit(1)
		return

	# Instantiate flight scene cleanly for full end-to-end integration tests
	var flight_sc := load("res://scenes/flight.tscn") as PackedScene
	var f = flight_sc.instantiate()
	root.add_child(f)
	current_scene = f
	await process_frame
	await process_frame

	var terra = f.solar.get_body("terra")
	var solis = f.solar.get_body("solis")
	var presets: Array = pc.get_presets()

	# ------------------------------------------------------------------
	# 1. Mach DRAG_MULTIPLIER transonic peak, Pseudo-Reynolds & Streamlining
	# ------------------------------------------------------------------
	var d_sub := KSPPhys.drag_multiplier_mach(0.5)
	var d_trans := KSPPhys.drag_multiplier_mach(1.1)
	var d_sup := KSPPhys.drag_multiplier_mach(2.8)
	_check(d_trans > d_sub * 2.0 and d_trans > d_sup * 1.5,
		"1a. Transonic Mach 1.1 wave-drag barrier",
		"M0.5=%.2f M1.1=%.2f M2.8=%.2f" % [d_sub, d_trans, d_sup])

	var re_thin := KSPPhys.drag_pseudo_reynolds(0.0005)
	var re_dense := KSPPhys.drag_pseudo_reynolds(80.0)
	_check(re_thin > re_dense * 1.8, "1b. Pseudo-Reynolds curve (rarefied > dense)",
		"thin=%.2f dense=%.2f" % [re_thin, re_dense])

	# Compare nose-cone streamlined rocket vs flat-top blunt fuel tank at Mach 1.1
	var blunt_bp := {"name": "BluntTest", "parts": [
		{"uid": 1, "type": "fuel_tank_large", "pos": [0, 3.0, 0], "rot": [0, 0, 0], "rot_y": 0.0, "stage": 0, "parent_uid": -1, "fuel_pct": 1.0, "thrust_limit": 1.0},
		{"uid": 2, "type": "engine_main", "pos": [0, 0.95, 0], "rot": [0, 0, 0], "rot_y": 0.0, "stage": 0, "parent_uid": 1, "fuel_pct": 1.0, "thrust_limit": 1.0},
	]}
	var sleek_bp := {"name": "SleekTest", "parts": [
		{"uid": 1, "type": "fuel_tank_large", "pos": [0, 3.0, 0], "rot": [0, 0, 0], "rot_y": 0.0, "stage": 0, "parent_uid": -1, "fuel_pct": 1.0, "thrust_limit": 1.0},
		{"uid": 2, "type": "engine_main", "pos": [0, 0.95, 0], "rot": [0, 0, 0], "rot_y": 0.0, "stage": 0, "parent_uid": 1, "fuel_pct": 1.0, "thrust_limit": 1.0},
		{"uid": 3, "type": "nose_cone", "pos": [0, 4.90, 0], "rot": [0, 0, 0], "rot_y": 0.0, "stage": 0, "parent_uid": 1, "fuel_pct": 1.0, "thrust_limit": 1.0},
	]}
	var vessel_cls = f.vessel.get_script()
	var v_blunt = vessel_cls.new()
	root.add_child(v_blunt)
	v_blunt.build_from_blueprint(blunt_bp)
	var v_sleek = vessel_cls.new()
	root.add_child(v_sleek)
	v_sleek.build_from_blueprint(sleek_bp)

	var a_blunt := KSPPhys.compute_aero_forces_and_torque(Vector3(0, 126.5, 0), Basis.IDENTITY, 0.65, v_blunt._aero_profile, 0.016)
	var a_sleek := KSPPhys.compute_aero_forces_and_torque(Vector3(0, 126.5, 0), Basis.IDENTITY, 0.65, v_sleek._aero_profile, 0.016)
	var a_broad := KSPPhys.compute_aero_forces_and_torque(Vector3(126.5, 0, 0), Basis.IDENTITY, 0.65, v_sleek._aero_profile, 0.016)
	_check(a_sleek["drag_accel"].length() < a_blunt["drag_accel"].length() * 0.65,
		"1c. Nose cone streamlines transonic axial drag",
		"sleek=%.2f blunt=%.2f m/s^2" % [a_sleek["drag_accel"].length(), a_blunt["drag_accel"].length()])
	_check(a_broad["drag_accel"].length() > a_sleek["drag_accel"].length() * 1.8,
		"1d. Broadside AoA drag penalty > axial drag",
		"broad=%.2f axial=%.2f m/s^2" % [a_broad["drag_accel"].length(), a_sleek["drag_accel"].length()])
	v_blunt.queue_free()
	v_sleek.queue_free()

	# ------------------------------------------------------------------
	# 2. Lifting Surfaces (Fins + CapsuleBottom) & CoP-vs-CoM Stability
	# ------------------------------------------------------------------
	var hopper_bp: Dictionary = presets[2].duplicate(true) # Hopper Mk-I (4x tail fins!)
	f.vessel.build_from_blueprint(hopper_bp)
	var hopper_margin: float = f.vessel.cop_com_margin
	var air_20deg := Vector3(sin(deg_to_rad(20.0)), cos(deg_to_rad(20.0)), 0.0) * 105.0
	var lift_res := KSPPhys.compute_aero_forces_and_torque(air_20deg, Basis.IDENTITY, 0.9, f.vessel._aero_profile, 0.016)
	_check(hopper_margin > 0.05 and lift_res["lift_accel"].length() > 0.15,
		"2a. Finned Hopper has CoP behind CoM & generates aero lift",
		"margin=%.2fm lift=%.2f m/s^2" % [hopper_margin, lift_res["lift_accel"].length()])

	# Verify natural weathercock stabilization with SAS OFF!
	f.vessel.state = f.vessel.VesselState.FLYING
	f.vessel.sas_enabled = false
	f.vessel.throttle = 0.0
	f.vessel.ang_vel = Vector3.ZERO
	f.vessel.ship_basis = Basis.IDENTITY.rotated(Vector3.FORWARD, deg_to_rad(22.0))
	var start_r: float = terra.radius + 700.0
	f.vessel.pos_d = OrbitalMath.add64(terra.pos_d, OrbitalMath.v64(0.0, start_r, 0.0))
	f.vessel.vel_d = OrbitalMath.add64(terra.vel_d, OrbitalMath.v64(0.0, 120.0, 0.0))
	var aoa_start: float = rad_to_deg(acos(clampf(f.vessel.ship_basis.y.dot(Vector3.UP), -1.0, 1.0)))
	for _i in range(75):
		f.vessel.step_physics(1.0 / 60.0, 1.0, terra, Vector3.ZERO, f.origin_d, f.fx_world_root, Vector3.ZERO, solis.pos_d)
	var aoa_end: float = f.vessel.current_aoa_deg
	_check(aoa_end < aoa_start * 0.65,
		"2b. CoP-behind-CoM naturally weathercocks AoA toward prograde (SAS OFF)",
		"aoa %.1f -> %.1f deg" % [aoa_start, aoa_end])

	# CapsuleBottom lifting reentry check
	var retro_20 := Vector3(sin(deg_to_rad(20.0)), -cos(deg_to_rad(20.0)), 0.0) * 260.0
	var cap_prof := {"axial_cd": 0.45, "broadside_cd": 0.9, "nose_tip_factor": 0.9, "fin_lift_power": 0.0,
		"fin_cop_y": 0.0, "body_cop_y": 0.0, "com_y": 0.0, "has_capsule_bottom": true, "chute_drag_area": 0.0, "total_mass": 1.1, "i_pitch": 1.2}
	var cap_lift := KSPPhys.compute_aero_forces_and_torque(retro_20, Basis.IDENTITY, 0.45, cap_prof, 0.016)
	_check(cap_lift["lift_accel"].length() > 0.4,
		"2c. CapsuleBottom generates lifting-reentry glide acceleration",
		"lift=%.2f m/s^2" % cap_lift["lift_accel"].length())

	# ------------------------------------------------------------------
	# 3. Moment of Inertia, Reaction Wheel EC Authority & Solar Panel Fix
	# ------------------------------------------------------------------
	var orb_bp: Dictionary = presets[0].duplicate(true) # Orbital Explorer (4x RCS, 2x Solar, multi-stage)
	f.vessel.build_from_blueprint(orb_bp)
	var i_full: float = f.vessel.moment_of_inertia_pitch
	f.vessel.state = f.vessel.VesselState.FLYING
	f.vessel.pos_d = OrbitalMath.add64(terra.pos_d, OrbitalMath.v64(0.0, terra.radius + 6000.0, 0.0))
	f.vessel.vel_d = terra.vel_d.duplicate()
	# Stage 0 (engines), Stage 1 (radial SRBs), Stage 2 (lower core decoupler!)
	f.vessel.fire_next_stage(f.debris_root, f.origin_d)
	f.vessel.fire_next_stage(f.debris_root, f.origin_d)
	f.vessel.fire_next_stage(f.debris_root, f.origin_d)
	var i_upper: float = f.vessel.moment_of_inertia_pitch
	_check(i_upper < i_full * 0.40,
		"3a. Moment of Inertia drops sharply after decoupling lower stage",
		"I_full=%.1f -> I_upper=%.1f" % [i_full, i_upper])

	# Verify dead battery removes RW torque in vacuum (engines off, RCS off), and RCS restores it!
	f.vessel.throttle = 0.0
	f.vessel.sas_enabled = false
	f.vessel.rcs_enabled = false
	f.vessel.ang_vel = Vector3.ZERO
	f.vessel.electric_charge = 0.0
	f.vessel.set_manual_control(1.0, 0.0, 0.0)
	for _i in range(20):
		f.vessel.step_physics(1.0 / 60.0, 1.0, terra, Vector3.ZERO, f.origin_d, f.fx_world_root, Vector3.ZERO, solis.pos_d)
	var dead_ang_rate: float = absf(f.vessel.ang_vel.x)
	f.vessel.rcs_enabled = true
	for _i in range(20):
		f.vessel.step_physics(1.0 / 60.0, 1.0, terra, Vector3.ZERO, f.origin_d, f.fx_world_root, Vector3.ZERO, solis.pos_d)
	var rcs_ang_rate: float = absf(f.vessel.ang_vel.x)
	f.vessel.set_manual_control(0.0, 0.0, 0.0)
	_check(dead_ang_rate < 0.01 and rcs_ang_rate > 0.35,
		"3b. Zero EC disables Reaction Wheels in vacuum; RCS restores attitude torque",
		"dead=%.4f rcs=%.3f rad/s" % [dead_ang_rate, rcs_ang_rate])

	# Verify Solar Panel EC generation fix in sunlight!
	f.vessel.rcs_enabled = false
	f.vessel.solar_deployed = true
	f.vessel.solar_anim = 1.0
	f.vessel.electric_charge = 50.0
	# Place on sunward side of Terra
	var sun_dir: Vector3 = OrbitalMath.to_vec3(OrbitalMath.sub64(solis.pos_d, terra.pos_d)).normalized()
	var sun_side: Vector3 = sun_dir * (float(terra.radius) + 6000.0)
	f.vessel.pos_d = OrbitalMath.add64(terra.pos_d, OrbitalMath.v64(sun_side.x, sun_side.y, sun_side.z))
	f.vessel.step_physics(0.1, 1.0, terra, Vector3.ZERO, f.origin_d, f.fx_world_root, Vector3.ZERO, solis.pos_d)
	var ec_sun_rate: float = f.vessel.net_ec_rate
	var in_ecl_sun: bool = f.vessel.in_eclipse
	# Place in Terra's shadow (anti-sunward)
	var dark_side: Vector3 = -sun_dir * (float(terra.radius) + 6000.0)
	f.vessel.pos_d = OrbitalMath.add64(terra.pos_d, OrbitalMath.v64(dark_side.x, dark_side.y, dark_side.z))
	f.vessel.step_physics(0.1, 1.0, terra, Vector3.ZERO, f.origin_d, f.fx_world_root, Vector3.ZERO, solis.pos_d)
	var in_ecl_dark: bool = f.vessel.in_eclipse
	_check(ec_sun_rate > 5.0 and not in_ecl_sun and in_ecl_dark,
		"3c. Solar arrays generate EC in sunlight and enter eclipse behind Terra",
		"sun_rate=+%.1f/s ecl_sun=%s ecl_dark=%s" % [ec_sun_rate, str(in_ecl_sun), str(in_ecl_dark)])

	# ------------------------------------------------------------------
	# 4. Two-Stage ModuleParachute State Machine (ARMED -> SEMI -> FULL -> CUT)
	# ------------------------------------------------------------------
	var pod_chute_bp := {"name": "PodChute", "parts": [
		{"uid": 1, "type": "command_pod", "pos": [0, 2.0, 0], "rot": [0, 0, 0], "rot_y": 0.0, "stage": 0, "parent_uid": -1, "fuel_pct": 1.0, "thrust_limit": 1.0},
		{"uid": 2, "type": "parachute", "pos": [0, 2.96, 0], "rot": [0, 0, 0], "rot_y": 0.0, "stage": 0, "parent_uid": 1, "fuel_pct": 1.0, "thrust_limit": 1.0},
		{"uid": 3, "type": "heat_shield", "pos": [0, 1.13, 0], "rot": [0, 0, 0], "rot_y": 0.0, "stage": 0, "parent_uid": 1, "fuel_pct": 1.0, "thrust_limit": 1.0},
	]}
	f.vessel.build_from_blueprint(pod_chute_bp)
	f.vessel.state = f.vessel.VesselState.FLYING
	f.vessel.ship_basis = Basis.IDENTITY
	# Arm in space (alt = 5000 m > 3600 m atmo)
	f.vessel.pos_d = OrbitalMath.add64(terra.pos_d, OrbitalMath.v64(0.0, terra.radius + 5000.0, 0.0))
	f.vessel.vel_d = OrbitalMath.add64(terra.vel_d, OrbitalMath.v64(0.0, -50.0, 0.0))
	f.vessel.step_physics(0.02, 1.0, terra, Vector3.ZERO, f.origin_d, f.fx_world_root, Vector3.ZERO, solis.pos_d)
	f.vessel.deploy_parachutes()
	var st_armed: bool = (f.vessel.chute_state == f.vessel.ChuteState.ARMED)
	# Drop to 1450 m AGL (safe pressure > 0.04 atm, above 750 m full deploy) -> SEMI_DEPLOYED!
	f.vessel.pos_d = OrbitalMath.add64(terra.pos_d, OrbitalMath.v64(0.0, terra.radius + 1450.0, 0.0))
	f.vessel.vel_d = OrbitalMath.add64(terra.vel_d, OrbitalMath.v64(0.0, -95.0, 0.0))
	f.vessel.step_physics(0.02, 1.0, terra, Vector3.ZERO, f.origin_d, f.fx_world_root, Vector3.ZERO, solis.pos_d)
	var st_semi: bool = (f.vessel.chute_state == f.vessel.ChuteState.SEMI_DEPLOYED)
	# Drop to 650 m AGL -> FULLY_DEPLOYED and brakes gently!
	f.vessel.pos_d = OrbitalMath.add64(terra.pos_d, OrbitalMath.v64(0.0, terra.radius + 650.0, 0.0))
	f.vessel.vel_d = OrbitalMath.add64(terra.vel_d, OrbitalMath.v64(0.0, -45.0, 0.0))
	for _i in range(240):
		f.vessel.step_physics(1.0 / 60.0, 1.0, terra, Vector3.ZERO, f.origin_d, f.fx_world_root, Vector3.ZERO, solis.pos_d)
	var st_full: bool = (f.vessel.chute_state == f.vessel.ChuteState.FULLY_DEPLOYED)
	var chute_v: float = f.vessel.surface_speed
	_check(st_armed and st_semi and st_full and chute_v < 7.5,
		"4. Two-stage ModuleParachute transitions ARMED -> SEMI -> FULL & brakes < 7.5 m/s",
		"armed=%s semi=%s full=%s v=%.2f m/s" % [str(st_armed), str(st_semi), str(st_full), chute_v])

	# ------------------------------------------------------------------
	# 5. Ocean Buoyancy & Splashdown (is_splashed == true without crash!)
	# ------------------------------------------------------------------
	var ocean_dir := Vector3.ZERO
	for k in range(200):
		var a := float(k) * 0.37
		var cand := Vector3(cos(a) * 0.85, sin(a) * 0.85, 0.15).normalized()
		if KSPPhys.is_ocean_surface(terra, cand, 0.0):
			ocean_dir = cand
			break
	_check(ocean_dir.length() > 0.5, "5a. Located open ocean patch on Terra")
	if ocean_dir.length() > 0.5:
		f.vessel.build_from_blueprint(pod_chute_bp)
		f.vessel.state = f.vessel.VesselState.FLYING
		f.vessel._ever_launched = true
		f.vessel._last_launch_time = -10.0
		f.vessel.ship_basis = Basis(Quaternion(Vector3.UP, ocean_dir))
		var drop_r: float = terra.get_surface_radius(ocean_dir) - f.vessel.get_lowest_local_y() + 2.2
		f.vessel.pos_d = OrbitalMath.add64(terra.pos_d, OrbitalMath.v64(ocean_dir.x * drop_r, ocean_dir.y * drop_r, ocean_dir.z * drop_r))
		var v_in := -ocean_dir * 4.6
		f.vessel.vel_d = OrbitalMath.add64(terra.vel_d, OrbitalMath.v64(v_in.x, v_in.y, v_in.z))
		for _i in range(150):
			f.vessel.step_physics(1.0 / 60.0, 1.0, terra, Vector3.ZERO, f.origin_d, f.fx_world_root, Vector3.ZERO, solis.pos_d)
		_check(f.vessel.state == f.vessel.VesselState.LANDED and f.vessel.is_splashed,
			"5b. Ocean splashdown floats via Archimedes buoyancy -> SPLASHED",
			"state=%d splashed=%s agl=%.2f in_water=%s v=%.2f" % [f.vessel.state, str(f.vessel.is_splashed), f.vessel.current_altitude_agl, str(f.vessel._in_water), f.vessel.surface_speed])

	# ------------------------------------------------------------------
	# 6. Engine atmosphereCurve Thrust & Asparagus Side-Booster-First Drain
	# ------------------------------------------------------------------
	var ter_sl := KSPPhys.compute_atmosphere_thrust(68.0, 140.0, 56.0, 1.0)
	var ter_vac := KSPPhys.compute_atmosphere_thrust(68.0, 140.0, 56.0, 0.0)
	var swiv_sl := KSPPhys.compute_atmosphere_thrust(195.0, 98.0, 78.0, 1.0)
	_check(ter_sl["thrust_kn"] < ter_vac["thrust_kn"] * 0.45 and swiv_sl["thrust_kn"] > 150.0,
		"6a. Engine atmosphereCurve scales vacuum vs booster thrust realistically",
		"Terrier SL=%.1f/Vac=%.1f kN, Swivel SL=%.1f kN" % [ter_sl["thrust_kn"], ter_vac["thrust_kn"], swiv_sl["thrust_kn"]])

	var all_presets_lift := true
	var min_preset_twr := 99.0
	for pr in presets:
		var st: Dictionary = pc.analyze_blueprint(pr, "Terra")
		min_preset_twr = minf(min_preset_twr, float(st["twr"]))
		if float(st["twr"]) < 1.30:
			all_presets_lift = false
	_check(all_presets_lift, "6b. All 6 stock presets retain healthy Terra sea-level TWR > 1.30",
		"min_twr=%.2f" % min_preset_twr)

	# Asparagus radial-booster-first drain on Kerbal-X Explorer (presets[1])
	f.vessel.build_from_blueprint(presets[1].duplicate(true))
	f.vessel.place_on_launchpad(terra)
	f.vessel.fire_next_stage(f.debris_root, f.origin_d)
	f.vessel.throttle = 1.0
	var core_before: float = 0.0
	var side_before: float = 0.0
	for p in f.vessel.live_parts:
		if p["def"].get("fuel_type") == "liquid":
			if p["is_radial_booster"]:
				side_before += float(p["fuel"])
			elif p["type"] == "fuel_tank_large":
				core_before += float(p["fuel"])
	for _i in range(60):
		f.vessel.step_physics(1.0 / 60.0, 1.0, terra, Vector3.ZERO, f.origin_d, f.fx_world_root, Vector3.ZERO, solis.pos_d)
	var core_after: float = 0.0
	var side_after: float = 0.0
	for p in f.vessel.live_parts:
		if p["def"].get("fuel_type") == "liquid":
			if p["is_radial_booster"]:
				side_after += float(p["fuel"])
			elif p["type"] == "fuel_tank_large":
				core_after += float(p["fuel"])
	_check(side_after < side_before - 0.5 and absf(core_after - core_before) < 0.001,
		"6c. Asparagus fuel drain empties radial side boosters BEFORE central core",
		"side %.2f->%.2ft, core %.2f->%.2ft" % [side_before, side_after, core_before, core_after])

	# ------------------------------------------------------------------
	# 7. Two-Node Thermal Model (Skin <-> Internal, Ablator, T^4 cooling, Overheat)
	# ------------------------------------------------------------------
	var sk := 300.0; var it := 300.0; var abl := 200.0
	for _i in range(180):
		var tr := KSPPhys.step_thermal_two_node(sk, it, abl, true, true, 0.72, 560.0, 0.0, 0.05)
		sk = float(tr["skin_temp_k"]); it = float(tr["internal_temp_k"]); abl = float(tr["ablator_remaining"])
	_check(abl < 190.0 and sk < 1900.0 and it < sk * 0.72,
		"7a. Retrograde Heat Shield pyrolyzes ablator & insulates internal temp",
		"skin=%.0fK int=%.0fK abl=%.1f" % [sk, it, abl])

	# Radiative cooling in vacuum (rho = 0)
	var sk_hot := 1500.0; var it_hot := 600.0
	for _i in range(120):
		var tr2 := KSPPhys.step_thermal_two_node(sk_hot, it_hot, 0.0, false, false, 0.0, 0.0, 0.0, 0.1)
		sk_hot = float(tr2["skin_temp_k"]); it_hot = float(tr2["internal_temp_k"])
	_check(sk_hot < 1100.0, "7b. Stefan-Boltzmann T^4 radiation cools hot skin in vacuum",
		"1500K -> %.0fK" % sk_hot)

	# Unshielded violent reentry destroys vessel via overheat (heavy unprotected tank+pod plunging at 780 m/s)!
	var no_hs_bp := {"name": "BareReentry", "parts": [
		{"uid": 1, "type": "command_pod", "pos": [0, 3.0, 0], "rot": [0, 0, 0], "rot_y": 0.0, "stage": 0, "parent_uid": -1, "fuel_pct": 1.0, "thrust_limit": 1.0},
		{"uid": 2, "type": "fuel_tank_large", "pos": [0, 0.85, 0], "rot": [0, 0, 0], "rot_y": 0.0, "stage": 0, "parent_uid": 1, "fuel_pct": 1.0, "thrust_limit": 1.0},
	]}
	f.vessel.build_from_blueprint(no_hs_bp)
	f.vessel.state = f.vessel.VesselState.FLYING
	f.vessel.pos_d = OrbitalMath.add64(terra.pos_d, OrbitalMath.v64(0.0, terra.radius + 950.0, 0.0))
	f.vessel.vel_d = OrbitalMath.add64(terra.vel_d, OrbitalMath.v64(660.0, -320.0, 0.0))
	for _i in range(140):
		if f.vessel.state == f.vessel.VesselState.CRASHED:
			break
		f.vessel.step_physics(0.02, 1.0, terra, Vector3.ZERO, f.origin_d, f.fx_world_root, Vector3.ZERO, solis.pos_d)
	_check(f.vessel.state == f.vessel.VesselState.CRASHED,
		"7c. Unshielded hypersonic reentry overheats & destroys vessel",
		"skin=%.0fK max=%.0fK" % [f.vessel.current_skin_temp_k, f.vessel.max_skin_temp_k])

	# ------------------------------------------------------------------
	# 8. 6-DOF RCS Translation Impulse & Monopropellant
	# ------------------------------------------------------------------
	f.vessel.build_from_blueprint(presets[0].duplicate(true)) # Orbital Explorer (4x RCS)
	f.vessel.state = f.vessel.VesselState.FLYING
	f.vessel.ship_basis = Basis.IDENTITY
	f.vessel.throttle = 0.0
	f.vessel.pos_d = OrbitalMath.add64(terra.pos_d, OrbitalMath.v64(0.0, terra.radius + 8000.0, 0.0))
	f.vessel.vel_d = terra.vel_d.duplicate()
	var mp0: float = f.vessel.monopropellant
	f.vessel.toggle_rcs()
	f.vessel.set_rcs_translation(Vector3(1.0, 0.0, 0.0)) # Translate laterally (+X)!
	for _i in range(60):
		f.vessel.step_physics(1.0 / 60.0, 1.0, terra, Vector3.ZERO, f.origin_d, f.fx_world_root, Vector3.ZERO, solis.pos_d)
	var rcs_vx: float = OrbitalMath.to_vec3(OrbitalMath.sub64(f.vessel.vel_d, terra.vel_d)).x
	var mp1: float = f.vessel.monopropellant
	var puff_seen: bool = f.vessel.rcs_puff_intensity > 0.5
	f.vessel.set_rcs_translation(Vector3.ZERO)
	_check(f.vessel.has_rcs and rcs_vx > 0.25 and mp1 < mp0 and puff_seen,
		"8. 6-DOF RCS translates vessel in vacuum, fires cold-gas puffs & drains MP",
		"dv_x=%.2f m/s MP %.1f->%.1f" % [rcs_vx, mp0, mp1])

	# ------------------------------------------------------------------
	# 9. Rotating Surface vs Orbit Velocity Frame & Crew G-Load
	# ------------------------------------------------------------------
	f.vessel.pos_d = OrbitalMath.add64(terra.pos_d, OrbitalMath.v64(0.0, terra.radius + 500.0, 0.0))
	f.vessel.vel_d = OrbitalMath.add64(terra.vel_d, OrbitalMath.v64(100.0, 0.0, 0.0))
	f.vessel.step_physics(0.016, 1.0, terra, Vector3.ZERO, f.origin_d, f.fx_world_root, Vector3.ZERO, solis.pos_d)
	var frame_diff: float = (f.vessel.orbit_vel - f.vessel.surface_vel).x
	_check(frame_diff > 4.5 and frame_diff < 5.5,
		"9a. Surface vs Orbit frame reflects Terra eastward spin (omega x r)",
		"orbit_x - surface_x = +%.2f m/s" % frame_diff)

	var ga := 0.0; var gwarn := false
	for _i in range(100):
		var gr := KSPPhys.step_crew_g_load(ga, 9.5, 0.05)
		ga = float(gr["accum"]); gwarn = bool(gr["warn"])
	var gr_rec := KSPPhys.step_crew_g_load(ga, 1.0, 1.0)
	_check(gwarn and float(gr_rec["accum"]) < ga,
		"9b. Crew G-Load warns on sustained 9.5G & recovers at 1G",
		"peak_accum=%.0f recovered=%.0f" % [ga, float(gr_rec["accum"])])

	# ------------------------------------------------------------------
	# 10. KSP 0.5625 s Staging Cooldown anti-double-tap
	# ------------------------------------------------------------------
	f.vessel.build_from_blueprint(presets[1].duplicate(true))
	f.vessel.place_on_launchpad(terra)
	f._stage_cooldown = 0.0
	f._try_fire_stage()
	var stg_after_1: int = f.vessel.current_stage
	f._try_fire_stage() # Immediate double-tap -> MUST be blocked by 0.5625s cooldown!
	var stg_after_dbl: int = f.vessel.current_stage
	f._stage_cooldown = 0.0
	f._try_fire_stage() # After cooldown -> fires next stage!
	var stg_after_2: int = f.vessel.current_stage
	_check(stg_after_1 == stg_after_dbl and stg_after_2 > stg_after_1,
		"10. KSP 0.5625s staging cooldown blocks accidental double-tap",
		"stages: 1st=%d dbl=%d 2nd=%d" % [stg_after_1, stg_after_dbl, stg_after_2])

	print("=== RESULTS: %d PASSED, %d FAILED ===" % [passed, failed])
	for fail_msg in failures:
		print("  FAILURE: ", fail_msg)
	quit(0 if failed == 0 else 1)
