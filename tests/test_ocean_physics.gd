extends SceneTree
## Automated verification suite for 3D Gerstner Ocean Wave & Hydrodynamics Physics.
## Run: godot --headless --fixed-fps 60 -s tests/test_ocean_physics.gd

const KSPPhys := preload("res://scripts/flight/ksp_physics.gd")
const OceanPhys := preload("res://scripts/flight/ocean_physics.gd")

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
	print("=== OCEAN WATER PHYSICS VERIFICATION SUITE ===")
	var pc = root.get_node_or_null("PartCatalog")
	var flight_sc := load("res://scenes/flight.tscn") as PackedScene
	var f = flight_sc.instantiate()
	root.add_child(f)
	current_scene = f
	await process_frame
	await process_frame

	var terra = f.solar.get_body("terra")
	var veridia = f.solar.get_body("veridia")
	var nehal = f.solar.get_body("nehal")
	var solis = f.solar.get_body("solis")

	# 1. Deterministic 3D spherical Gerstner wave height, slope normal & orbital velocity
	var sample_p := Vector3(0.4, 0.9, 0.15).normalized() * float(terra.radius)
	var h_min := 99.0
	var h_max := -99.0
	var max_tilt_deg := 0.0
	var max_orb_spd := 0.0
	for k in range(60):
		var t := float(k) * 0.25
		var w := OceanPhys.sample_wave(terra, sample_p, t)
		var h := float(w["height"])
		h_min = minf(h_min, h)
		h_max = maxf(h_max, h)
		var n: Vector3 = w["normal"]
		var tilt := rad_to_deg(acos(clampf(n.dot(sample_p.normalized()), -1.0, 1.0)))
		max_tilt_deg = maxf(max_tilt_deg, tilt)
		max_orb_spd = maxf(max_orb_spd, (w["orbital_vel"] as Vector3).length())
	_check(h_max > 0.35 and h_min < -0.35 and max_tilt_deg > 2.5 and max_orb_spd > 0.25,
		"1. 3D Gerstner wave field produces real crests, troughs, wave slopes & orbital drift",
		"h=[%.2f..%.2f]m tilt=%.1fdeg v_orb=%.2fm/s" % [h_min, h_max, max_tilt_deg, max_orb_spd])

	# 2. Planet liquid density & wave scale differences (Veridia brine > Terra > Nehal)
	var d_ver := OceanPhys.get_liquid_density(veridia)
	var d_ter := OceanPhys.get_liquid_density(terra)
	var d_neh := OceanPhys.get_liquid_density(nehal)
	_check(d_ver > d_ter and d_ter > d_neh,
		"2. Planet ocean densities scale realistically (Veridia > Terra > Nehal)",
		"Veridia=%.0f Terra=%.0f Nehal=%.0f kg/m3" % [d_ver, d_ter, d_neh])

	# Locate an open ocean patch on Terra
	var ocean_dir := Vector3.ZERO
	for ring in range(1, 24):
		var rad_ang := float(ring) * 0.04
		for k in range(36):
			var a := TAU * float(k) / 36.0
			var cand := Vector3(sin(rad_ang) * cos(a), cos(rad_ang), sin(rad_ang) * sin(a)).normalized()
			if KSPPhys.is_ocean_surface(terra, cand, 0.0):
				ocean_dir = cand
				break
		if ocean_dir.length() > 0.5:
			break
	_check(ocean_dir.length() > 0.5, "3a. Located open ocean surface on Terra")

	# 3. Splashdown impact event, expanding ripple signal & multi-point buoyant stabilization
	var splashed_count := [0]
	var last_splash_spd := [0.0]
	f.vessel.ocean_splashed.connect(func(_wp, _up, spd, _r):
		splashed_count[0] += 1
		last_splash_spd[0] = spd
	)
	var pod_bp := {"name": "OceanPod", "parts": [
		{"uid": 1, "type": "command_pod", "pos": [0, 2.0, 0], "rot": [0, 0, 0], "rot_y": 0.0, "stage": 0, "parent_uid": -1, "fuel_pct": 1.0, "thrust_limit": 1.0},
		{"uid": 2, "type": "parachute", "pos": [0, 2.96, 0], "rot": [0, 0, 0], "rot_y": 0.0, "stage": 0, "parent_uid": 1, "fuel_pct": 1.0, "thrust_limit": 1.0},
		{"uid": 3, "type": "heat_shield", "pos": [0, 1.13, 0], "rot": [0, 0, 0], "rot_y": 0.0, "stage": 0, "parent_uid": 1, "fuel_pct": 1.0, "thrust_limit": 1.0},
	]}
	f.vessel.build_from_blueprint(pod_bp)
	f.vessel.state = f.vessel.VesselState.FLYING
	f.vessel._ever_launched = true
	f.vessel._last_launch_time = -10.0
	f.vessel.ship_basis = Basis(Quaternion(Vector3.UP, ocean_dir))
	var drop_r: float = float(terra.radius) - float(f.vessel.get_lowest_local_y()) + 2.4
	f.vessel.pos_d = OrbitalMath.add64(terra.pos_d, OrbitalMath.v64(ocean_dir.x * drop_r, ocean_dir.y * drop_r, ocean_dir.z * drop_r))
	var v_in := -ocean_dir * 4.4
	f.vessel.vel_d = OrbitalMath.add64(terra.vel_d, OrbitalMath.v64(v_in.x, v_in.y, v_in.z))
	for _i in range(150):
		f.sim_time += 1.0 / 60.0
		f.solar.update_positions(f.sim_time)
		f.vessel.step_physics(1.0 / 60.0, 1.0, terra, Vector3.ZERO, f.origin_d, f.fx_world_root, Vector3.ZERO, solis.pos_d)
	_check(splashed_count[0] >= 1 and f.vessel.splash_amp > 0.35 and f.vessel.state == f.vessel.VesselState.LANDED and f.vessel.is_splashed,
		"3b. Splashdown triggers geyser/ripple signal & stabilizes buoyantly -> SPLASHED",
		"splashes=%d impact=%.2fm/s amp=%.2f splashed=%s" % [splashed_count[0], last_splash_spd[0], f.vessel.splash_amp, str(f.vessel.is_splashed)])

	# 4. Live continuous wave heave & 3D pitch/roll tilt while floating!
	var r_min := INF
	var r_max := -INF
	var tilt_max := 0.0
	var tilt_change := 0.0
	var prev_up: Vector3 = f.vessel.ship_basis.y
	for _i in range(210): # 3.5 seconds of ocean swells!
		f.sim_time += 1.0 / 60.0
		f.solar.update_positions(f.sim_time)
		f.vessel.step_physics(1.0 / 60.0, 1.0, terra, Vector3.ZERO, f.origin_d, f.fx_world_root, Vector3.ZERO, solis.pos_d)
		var r_cur := OrbitalMath.dist64(f.vessel.pos_d, terra.pos_d)
		r_min = minf(r_min, r_cur)
		r_max = maxf(r_max, r_cur)
		var t_deg := rad_to_deg(acos(clampf(f.vessel.ship_basis.y.dot(ocean_dir), -1.0, 1.0)))
		tilt_max = maxf(tilt_max, t_deg)
		tilt_change += rad_to_deg(acos(clampf(f.vessel.ship_basis.y.dot(prev_up), -1.0, 1.0)))
		prev_up = f.vessel.ship_basis.y
	_check((r_max - r_min) > 0.35 and tilt_max > 1.2 and tilt_change > 2.5,
		"4. Floating vessel physically heaves & pitches/rolls continuously on 3D waves",
		"heave=%.2fm max_tilt=%.2fdeg total_rock=%.1fdeg" % [r_max - r_min, tilt_max, tilt_change])

	# 5. Local 3D high-res Ocean Patch activates low over sea & hides in orbit!
	var terra_pr = f.planet_renderers["terra"]
	terra_pr.update_local_patch(ocean_dir, 12.0)
	var patch_low_vis: bool = terra_pr.ocean_patch_inst != null and terra_pr.ocean_patch_inst.visible
	terra_pr.update_local_patch(ocean_dir, 2500.0)
	var patch_high_vis: bool = terra_pr.ocean_patch_inst != null and terra_pr.ocean_patch_inst.visible
	_check(patch_low_vis and not patch_high_vis,
		"5. High-res 3D local Ocean Wave Patch activates over sea & hides at high altitude",
		"low_vis=%s high_vis=%s" % [str(patch_low_vis), str(patch_high_vis)])

	# 6. Sea Liftoff: firing engines while SPLASHED launches cleanly out of the ocean!
	var hopper_bp: Dictionary = pc.get_presets()[2].duplicate(true)
	f.vessel.build_from_blueprint(hopper_bp)
	f.vessel.state = f.vessel.VesselState.LANDED
	f.vessel.is_splashed = true
	f.vessel.landed_body = terra
	f.vessel.landed_local_dir = ocean_dir
	f.vessel.ship_basis = Basis(Quaternion(Vector3.UP, ocean_dir))
	var float_r0: float = float(terra.radius) - float(f.vessel.get_lowest_local_y()) - 1.0
	f.vessel.pos_d = OrbitalMath.add64(terra.pos_d, OrbitalMath.v64(ocean_dir.x * float_r0, ocean_dir.y * float_r0, ocean_dir.z * float_r0))
	f.vessel.vel_d = terra.vel_d.duplicate()
	var splashes_before: int = splashed_count[0]
	f.vessel.fire_next_stage(f.debris_root, f.origin_d)
	f.vessel.throttle = 1.0
	for _i in range(75):
		f.sim_time += 1.0 / 60.0
		f.solar.update_positions(f.sim_time)
		f.vessel.step_physics(1.0 / 60.0, 1.0, terra, Vector3.ZERO, f.origin_d, f.fx_world_root, Vector3.ZERO, solis.pos_d)
	_check(f.vessel.state == f.vessel.VesselState.FLYING and (not f.vessel.is_splashed) and f.vessel.current_altitude_agl > 8.0 and splashed_count[0] > splashes_before,
		"6. Sea Liftoff launches cleanly out of ocean with engine spray burst",
		"state=%d agl=%.1fm splashed=%s" % [f.vessel.state, f.vessel.current_altitude_agl, str(f.vessel.is_splashed)])

	# 7. A long rocket topples onto its side and floats lower than it is wide
	f.vessel.build_from_blueprint(pc.get_presets()[1].duplicate(true))
	f.vessel.state = f.vessel.VesselState.FLYING
	f.vessel.is_splashed = false
	f.vessel._in_water = false
	f.vessel.throttle = 0.0
	f.vessel._ever_launched = true
	f.vessel._last_launch_time = -10.0
	f.vessel.ang_vel = Vector3.ZERO
	f.vessel.ship_basis = Basis(Quaternion(Vector3.UP, ocean_dir))
	var tall_r: float = float(terra.radius) - float(f.vessel.get_lowest_local_y()) + 1.5
	f.vessel.pos_d = OrbitalMath.add64(terra.pos_d, OrbitalMath.v64(ocean_dir.x * tall_r, ocean_dir.y * tall_r, ocean_dir.z * tall_r))
	f.vessel.vel_d = OrbitalMath.add64(terra.vel_d, OrbitalMath.v64(-ocean_dir.x * 3.0, -ocean_dir.y * 3.0, -ocean_dir.z * 3.0))
	var settle_s := -1.0
	for i in range(1200):
		f.sim_time += 1.0 / 60.0
		f.solar.update_positions(f.sim_time)
		f.vessel.step_physics(1.0 / 60.0, 1.0, terra, Vector3.ZERO, f.origin_d, f.fx_world_root, Vector3.ZERO, solis.pos_d)
		if settle_s < 0.0 and f.vessel.is_splashed:
			settle_s = i / 60.0
	var lean := rad_to_deg(f.vessel.ship_basis.y.angle_to(ocean_dir))
	var com_h: float = OrbitalMath.dist64(f.vessel.pos_d, terra.pos_d) - float(terra.radius)
	_check(f.vessel.is_splashed and lean > 75.0 and absf(com_h) < 6.0,
		"7. Long rocket topples and floats on its side",
		"lean=%.1fdeg com_height=%.2fm settled_after=%.1fs vol=%.1f mass=%.1f" % [lean, com_h, settle_s, f.vessel.hull_volume_m3, f.vessel.total_mass])

	print("=== OCEAN RESULTS: %d PASSED, %d FAILED ===" % [passed, failed])
	for fm in failures:
		print("  FAILURE: ", fm)
	quit(0 if failed == 0 else 1)
