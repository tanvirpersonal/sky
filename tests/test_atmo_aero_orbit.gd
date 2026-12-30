extends SceneTree
## Verification suite for:
##   1. Realistic Multi-Layer Planetary Atmosphere Thickness System
##   2. Pitched Rocket Wind-Resistance & Aero FX Hull Anchoring
##   3. Exact 64-Bit Orbital Mechanics, Patched-Conics Conservation (1x & High Warp) & Trajectory Drawing
## Run: godot --headless --fixed-fps 60 -s tests/test_atmo_aero_orbit.gd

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
	print("=== ATMOSPHERE THICKNESS, PITCHED AERO FX & ORBITAL REALISM SUITE ===")
	var flight_sc := load("res://scenes/flight.tscn") as PackedScene
	var f = flight_sc.instantiate()
	root.add_child(f)
	current_scene = f
	await process_frame
	await process_frame

	var solar = f.solar
	var solis: CelestialBody = solar.get_body("solis")
	var terra: CelestialBody = solar.get_body("terra")
	var luna: CelestialBody = solar.get_body("luna")
	var veridia: CelestialBody = solar.get_body("veridia")
	var ares: CelestialBody = solar.get_body("ares")
	var cryon: CelestialBody = solar.get_body("cryon")
	var nehal: CelestialBody = solar.get_body("nehal")

	# =========================================================================
	# 1. REALISTIC MULTI-LAYER PLANETARY ATMOSPHERE THICKNESS SYSTEM
	# =========================================================================
	var s_sl: Dictionary = terra.get_atmosphere_sample(0.0)
	var s_tropo: Dictionary = terra.get_atmosphere_sample(300.0)
	var s_tpause: Dictionary = terra.get_atmosphere_sample(terra.atmo_height * 0.22)
	var s_strato: Dictionary = terra.get_atmosphere_sample(terra.atmo_height * 0.40)
	var s_spause: Dictionary = terra.get_atmosphere_sample(terra.atmo_height * 0.52)
	var s_meso: Dictionary = terra.get_atmosphere_sample(terra.atmo_height * 0.68)
	var s_mpause: Dictionary = terra.get_atmosphere_sample(terra.atmo_height * 0.78)
	var s_thermo: Dictionary = terra.get_atmosphere_sample(terra.atmo_height * 0.88)
	var s_vac: Dictionary = terra.get_atmosphere_sample(terra.atmo_height)

	_check(
		absf(float(s_sl["density"]) - 1.225) < 1e-4
		and absf(float(s_sl["pressure_atm"]) - 1.0) < 1e-4
		and s_tropo["layer_name"] == "TROPOSPHERE"
		and s_strato["layer_name"] == "STRATOSPHERE"
		and s_meso["layer_name"] == "MESOSPHERE"
		and s_thermo["layer_name"] == "THERMOSPHERE"
		and s_vac["layer_name"] == "VACUUM"
		and float(s_vac["density"]) == 0.0,
		"1a. Terra 4-layer atmosphere (Troposphere -> Stratosphere -> Mesosphere -> Thermosphere -> Vacuum)",
		"SL=%.3f kg/m3 %.2fatm | Karman=%.4f" % [float(s_sl["density"]), float(s_sl["pressure_atm"]), float(s_vac["density"])]
	)

	# Strictly monotonic decrease across full vertical column + realistic tropospheric mass concentration
	var mono_ok := true
	var prev_rho := 999.0
	var prev_prs := 999.0
	for k in range(41):
		var h: float = terra.atmo_height * float(k) / 40.0
		var smp: Dictionary = terra.get_atmosphere_sample(h)
		var rho: float = float(smp["density"])
		var prs: float = float(smp["pressure_atm"])
		if rho > prev_rho + 1e-6 or prs > prev_prs + 1e-6:
			mono_ok = false
		prev_rho = rho
		prev_prs = prs
	var tropo_mass_frac: float = 1.0 - float(s_tpause["pressure_atm"])
	_check(
		mono_ok and tropo_mass_frac > 0.68 and tropo_mass_frac < 0.85 and float(s_thermo["density"]) > 0.0,
		"1b. Strictly monotonic barometric decay with ~75% air mass in Troposphere",
		"mono=%s tropo_mass=%.1f%% strato_P=%.3fatm meso_P=%.4fatm" % [
			str(mono_ok), tropo_mass_frac * 100.0, float(s_spause["pressure_atm"]), float(s_mpause["pressure_atm"])
		]
	)

	# Authentic temperature lapse/inversion + local speed-of-sound variation across layers & worlds
	var ares_sl: Dictionary = ares.get_atmosphere_sample(0.0)
	_check(
		float(s_tpause["temp_k"]) < float(s_sl["temp_k"]) - 40.0
		and float(s_spause["temp_k"]) > float(s_tpause["temp_k"]) + 25.0
		and float(s_mpause["temp_k"]) < float(s_spause["temp_k"]) - 45.0
		and float(s_tpause["speed_of_sound"]) < float(s_sl["speed_of_sound"]) - 10.0
		and float(ares_sl["speed_of_sound"]) < float(s_sl["speed_of_sound"]) * 0.80,
		"1c. Realistic T(h) lapse/ozone-inversion & local speed of sound c(h) across layers & CO2 Ares",
		"Terra SL=%.0fK(c=%.1f) TP=%.0fK(c=%.1f) SP=%.0fK MP=%.0fK | Ares c=%.1f" % [
			float(s_sl["temp_k"]), float(s_sl["speed_of_sound"]),
			float(s_tpause["temp_k"]), float(s_tpause["speed_of_sound"]),
			float(s_spause["temp_k"]), float(s_mpause["temp_k"]),
			float(ares_sl["speed_of_sound"])
		]
	)

	# Distinct planetary atmosphere thickness hierarchy
	_check(
		veridia.atmo_height > terra.atmo_height
		and terra.atmo_height > nehal.atmo_height
		and nehal.atmo_height > ares.atmo_height
		and ares.atmo_height > cryon.atmo_height
		and luna.get_atmo_density(0.0) == 0.0
		and veridia.get_atmo_pressure_atm(0.0) > 2.0
		and ares.get_atmo_pressure_atm(0.0) < 0.4,
		"1d. Distinct realistic planetary thickness & pressure hierarchy (Veridia > Terra > Nehal > Ares > Cryon > Luna)",
		"Ver=%.0fm(%.2fatm) Ter=%.0fm(%.2fatm) Are=%.0fm(%.2fatm) Cry=%.0fm" % [
			veridia.atmo_height, veridia.get_atmo_pressure_atm(0.0),
			terra.atmo_height, terra.get_atmo_pressure_atm(0.0),
			ares.atmo_height, ares.get_atmo_pressure_atm(0.0),
			cryon.atmo_height
		]
	)

	# =========================================================================
	# 2. PITCHED ROCKET WIND-RESISTANCE & AERO FX HULL ANCHORING
	# =========================================================================
	var pc = root.get_node("PartCatalog")
	var presets: Array = pc.get_presets()
	f.vessel.build_from_blueprint(presets[0].duplicate(true))
	var afx: AeroFX = f.vessel.aero_fx
	var top_y: float = afx._top_y
	var bot_y: float = afx._bot_y
	var max_r: float = afx._max_radius

	var all_anchored := true
	var worst_detail := ""
	for deg in [0.0, 20.0, 45.0, 70.0, 90.0, 140.0, 180.0]:
		var rad := deg_to_rad(deg)
		var air_dir := Vector3(sin(rad), cos(rad), 0.0).normalized()
		afx.update_aero(air_dir, 0.85, 0.90, 0.65, 22.0, 1.0)
		var vpos: Vector3 = afx.get_vapor_local_pos()
		var spos: Vector3 = afx.get_stagnation_local_pos()
		var root_id: bool = afx.basis.is_equal_approx(Basis.IDENTITY)
		var vapor_on_axis: bool = absf(vpos.x) < 0.01 and absf(vpos.z) < 0.01 and vpos.y >= bot_y and vpos.y <= top_y
		var stag_r_xz: float = Vector2(spos.x, spos.z).length()
		var stag_on_hull: bool = stag_r_xz <= max_r + 0.15 and spos.y >= bot_y - 0.15 and spos.y <= top_y + 0.15
		if not (root_id and vapor_on_axis and stag_on_hull):
			all_anchored = false
			worst_detail = "deg=%.0f root_id=%s vpos=%s spos=%s" % [deg, str(root_id), str(vpos), str(spos)]
			break
	_check(all_anchored,
		"2a. AeroFX vapor collar & bow-shock stay strictly anchored to rocket hull from 0..180 deg pitch/AoA",
		worst_detail if not all_anchored else "All 7 pitch angles (0..180 deg) glued to hull [y=%.1f..%.1f, r<=%.2f]" % [bot_y, top_y, max_r])

	# Verify specific 45° pitched windward skin contact & 180° retrograde heat shield contact
	afx.update_aero(Vector3(sin(deg_to_rad(45.0)), cos(deg_to_rad(45.0)), 0.0), 0.6, 0.9, 0.8, 25.0, 1.0)
	var stag_45: Vector3 = afx.get_stagnation_local_pos()
	afx.update_aero(Vector3(0.0, -1.0, 0.0), 0.0, 0.95, 1.0, 28.0, 0.0)
	var stag_180: Vector3 = afx.get_stagnation_local_pos()
	_check(
		stag_45.x > 0.35 and stag_45.x <= max_r and stag_45.y > 0.0 and stag_45.y <= top_y
		and absf(stag_180.x) < 0.01 and stag_180.y < bot_y * 0.70,
		"2b. 45° pitched flight locks shock onto windward upper skin; 180° retro locks onto heat shield",
		"45deg=(%.2f, %.2f) 180deg=(%.2f, %.2f) [top=%.2f bot=%.2f]" % [stag_45.x, stag_45.y, stag_180.x, stag_180.y, top_y, bot_y]
	)

	# =========================================================================
	# 3. EXACT 64-BIT ORBITAL MECHANICS & PATCHED-CONICS CONSERVATION
	# =========================================================================
	# 3a. Solar-scale 64-bit precision (Nehal distance ~ 1.375e9 m around Solis!)
	var r_sol := nehal.orbit_radius
	var v_sol_circ := sqrt(solis.mu / r_sol)
	var orb_sol := OrbitalMath.compute_orbit64(
		OrbitalMath.v64(r_sol, 0.0, 0.0),
		OrbitalMath.v64(0.0, 0.0, -v_sol_circ),
		solis.mu, solis.radius, 0.0, OrbitalMath.body_north_pole(solis)
	)
	var expected_t := TAU * sqrt(pow(r_sol, 3.0) / solis.mu)
	_check(
		orb_sol["valid"]
		and float(orb_sol["ecc"]) < 1e-6
		and absf(float(orb_sol["r_pe"]) - r_sol) < 5.0
		and absf(float(orb_sol["r_ap"]) - r_sol) < 5.0
		and absf(float(orb_sol["period"]) - expected_t) < 0.5
		and absf(float(orb_sol["inc_deg"])) < 0.01,
		"3a. 64-bit compute_orbit64 exact at 1.375e9 m solar AU scale (zero float32 cancellation)",
		"ecc=%.8f dR=%.2fm inc=%.2f deg" % [float(orb_sol["ecc"]), absf(float(orb_sol["r_ap"]) - r_sol), float(orb_sol["inc_deg"])]
	)

	# 3b. True signed inclination 0° (Eastward), 90° (Polar), 180° (Retrograde West) around Terra!
	var r_leo := terra.radius + 8000.0
	var v_leo := sqrt(terra.mu / r_leo)
	var pole_t := OrbitalMath.body_north_pole(terra)
	var orb_eq := OrbitalMath.compute_orbit64(OrbitalMath.v64(0.0, r_leo, 0.0), OrbitalMath.v64(v_leo, 0.0, 0.0), terra.mu, terra.radius, terra.atmo_height, pole_t)
	var orb_pol := OrbitalMath.compute_orbit64(OrbitalMath.v64(0.0, r_leo, 0.0), OrbitalMath.v64(0.0, 0.0, v_leo), terra.mu, terra.radius, terra.atmo_height, pole_t)
	var orb_ret := OrbitalMath.compute_orbit64(OrbitalMath.v64(0.0, r_leo, 0.0), OrbitalMath.v64(-v_leo, 0.0, 0.0), terra.mu, terra.radius, terra.atmo_height, pole_t)
	_check(
		absf(float(orb_eq["inc_deg"]) - 0.0) < 0.05
		and absf(float(orb_pol["inc_deg"]) - 90.0) < 0.05
		and absf(float(orb_ret["inc_deg"]) - 180.0) < 0.05,
		"3b. True signed orbital inclination (0° Eastward, 90° Polar, 180° Retrograde)",
		"eq=%.2f° pol=%.2f° retro=%.2f°" % [float(orb_eq["inc_deg"]), float(orb_pol["inc_deg"]), float(orb_ret["inc_deg"])]
	)

	# 3c. Atmospheric Karman line is_orbit check (PE inside Terra 3600m atmo is NOT an orbit!)
	var r_in_atmo := terra.radius + 1800.0
	var v_in_atmo := sqrt(terra.mu / r_in_atmo)
	var orb_atmo := OrbitalMath.compute_orbit64(OrbitalMath.v64(0.0, r_in_atmo, 0.0), OrbitalMath.v64(v_in_atmo, 0.0, 0.0), terra.mu, terra.radius, terra.atmo_height, pole_t)
	var r_luna_orb := luna.radius + 500.0
	var v_luna_orb := sqrt(luna.mu / r_luna_orb)
	var orb_luna := OrbitalMath.compute_orbit64(OrbitalMath.v64(0.0, r_luna_orb, 0.0), OrbitalMath.v64(v_luna_orb, 0.0, 0.0), luna.mu, luna.radius, luna.atmo_height, OrbitalMath.body_north_pole(luna))
	_check(
		(not bool(orb_atmo["is_orbit"])) and bool(orb_eq["is_orbit"]) and bool(orb_luna["is_orbit"]),
		"3c. is_orbit enforces planetary Karman atmosphere boundary (PE=1.8km Terra FALSE, PE=8km TRUE, PE=500m Luna TRUE)",
		"atmo=%s leo=%s luna=%s" % [str(orb_atmo["is_orbit"]), str(orb_eq["is_orbit"]), str(orb_luna["is_orbit"])]
	)

	# 3d. CRITICAL 1x Patched-Conics Conservation while Terra orbits Solis at 1,313 m/s!
	f.vessel.build_from_blueprint(presets[0].duplicate(true))
	f.vessel.state = f.vessel.VesselState.FLYING
	f.vessel.throttle = 0.0
	f.vessel.sas_enabled = false
	f.vessel.rcs_enabled = false
	f.dominant_body = terra
	var sim_t := 0.0
	solar.update_positions(sim_t)
	f.vessel.pos_d = OrbitalMath.add64(terra.pos_d, OrbitalMath.v64(0.0, r_leo, 0.0))
	f.vessel.vel_d = OrbitalMath.add64(terra.vel_d, OrbitalMath.v64(v_leo, 0.0, 0.0))
	var orb_0 := OrbitalMath.compute_orbit64(
		OrbitalMath.sub64(f.vessel.pos_d, terra.pos_d),
		OrbitalMath.sub64(f.vessel.vel_d, terra.vel_d),
		terra.mu, terra.radius, terra.atmo_height, pole_t
	)
	var terra_start_d := terra.pos_d.duplicate()
	var dt_1x := 1.0 / 60.0
	for _i in range(3600): # 60 full seconds of 1x physics while Terra travels ~78.8 km around Solis!
		var prev_p := terra.pos_d.duplicate()
		var prev_v := terra.vel_d.duplicate()
		sim_t += dt_1x
		solar.update_positions(sim_t)
		f.vessel.step_physics(dt_1x, 1.0, terra, Vector3.ZERO, f.origin_d, f.fx_world_root, Vector3.ZERO, solis.pos_d, terra.pos_d, prev_p, prev_v)
	var terra_moved_m := OrbitalMath.dist64(terra.pos_d, terra_start_d)
	var orb_1x := OrbitalMath.compute_orbit64(
		OrbitalMath.sub64(f.vessel.pos_d, terra.pos_d),
		OrbitalMath.sub64(f.vessel.vel_d, terra.vel_d),
		terra.mu, terra.radius, terra.atmo_height, pole_t
	)
	var dap_1x := absf(float(orb_1x["ap_alt"]) - float(orb_0["ap_alt"]))
	var dpe_1x := absf(float(orb_1x["pe_alt"]) - float(orb_0["pe_alt"]))
	_check(
		terra_moved_m > 70000.0 and dap_1x < 5.0 and dpe_1x < 5.0 and float(orb_1x["ecc"]) < 0.0005,
		"3d. 1x 60s orbit around moving Terra (moved %.1f km!) conserves AP/PE with ZERO frame drift" % (terra_moved_m / 1000.0),
		"dAP=%.3fm dPE=%.3fm ecc=%.5f" % [dap_1x, dpe_1x, float(orb_1x["ecc"])]
	)

	# 3e. CRITICAL High Time Warp (50x -> 200x -> 1000x) Orbit Conservation around moving Terra!
	for warp_lvl in [50.0, 200.0, 1000.0]:
		for _i in range(40):
			var prev_pw := terra.pos_d.duplicate()
			var prev_vw := terra.vel_d.duplicate()
			var dt_w: float = (1.0 / 60.0) * warp_lvl
			sim_t += dt_w
			solar.update_positions(sim_t)
			f.vessel.step_physics(dt_w, warp_lvl, terra, Vector3.ZERO, f.origin_d, f.fx_world_root, Vector3.ZERO, solis.pos_d, terra.pos_d, prev_pw, prev_vw)
	var orb_warp := OrbitalMath.compute_orbit64(
		OrbitalMath.sub64(f.vessel.pos_d, terra.pos_d),
		OrbitalMath.sub64(f.vessel.vel_d, terra.vel_d),
		terra.mu, terra.radius, terra.atmo_height, pole_t
	)
	var dap_w := absf(float(orb_warp["ap_alt"]) - float(orb_0["ap_alt"]))
	var dpe_w := absf(float(orb_warp["pe_alt"]) - float(orb_0["pe_alt"]))
	_check(
		dap_w < 15.0 and dpe_w < 15.0 and float(orb_warp["ecc"]) < 0.001,
		"3e. High Time Warp (50x/200x/1000x) conserves Terra orbit with ZERO planet-motion jump",
		"dAP=%.3fm dPE=%.3fm ecc=%.5f" % [dap_w, dpe_w, float(orb_warp["ecc"])]
	)

	# 3f. Conic Trajectory Sampling: closed ellipse, surface-clipped suborbital arc, SOI-clipped hyperbola!
	var v_ell := sqrt(terra.mu * (2.0 / r_leo - 1.0 / (r_leo * 1.8)))
	var orb_ell := OrbitalMath.compute_orbit64(OrbitalMath.v64(0.0, r_leo, 0.0), OrbitalMath.v64(v_ell, 0.0, 0.0), terra.mu, terra.radius, terra.atmo_height, pole_t)
	var pts_ell := OrbitalMath.sample_orbit_points(orb_ell, terra.soi_radius, terra.radius, 128)
	var closed_gap := pts_ell[0].distance_to(pts_ell[pts_ell.size() - 1]) if pts_ell.size() > 2 else 9999.0

	var orb_sub := OrbitalMath.compute_orbit64(OrbitalMath.v64(0.0, terra.radius + 1500.0, 0.0), OrbitalMath.v64(110.0, 210.0, 0.0), terra.mu, terra.radius, terra.atmo_height, pole_t)
	var pts_sub := OrbitalMath.sample_orbit_points(orb_sub, terra.soi_radius, terra.radius, 128)
	var min_sub_r := INF
	var max_sub_r := 0.0
	for pt in pts_sub:
		var rl := pt.length()
		min_sub_r = minf(min_sub_r, rl)
		max_sub_r = maxf(max_sub_r, rl)

	var v_esc := sqrt(2.0 * terra.mu / r_leo) * 1.25
	var orb_hyp := OrbitalMath.compute_orbit64(OrbitalMath.v64(0.0, r_leo, 0.0), OrbitalMath.v64(v_esc, 0.0, 0.0), terra.mu, terra.radius, terra.atmo_height, pole_t)
	var pts_hyp := OrbitalMath.sample_orbit_points(orb_hyp, terra.soi_radius, terra.radius, 128)
	var max_hyp_r := 0.0
	for pt in pts_hyp:
		max_hyp_r = maxf(max_hyp_r, pt.length())

	_check(
		pts_ell.size() == 129 and closed_gap < 1.0
		and pts_sub.size() > 20 and min_sub_r >= terra.radius - 1.0 and absf(max_sub_r - float(orb_sub["r_ap"])) < 25.0
		and pts_hyp.size() > 10 and max_hyp_r <= terra.soi_radius * 1.03,
		"3f. Trajectory sampling: smooth closed ellipse, exact surface-clipped suborbital arc, SOI-clipped hyperbola",
		"ell_gap=%.2fm sub_min=%.0fm(R=%.0f) sub_ap=%.0f/%.0f hyp_max=%.0f(SOI=%.0f)" % [
			closed_gap, min_sub_r, terra.radius, max_sub_r, float(orb_sub["r_ap"]), max_hyp_r, terra.soi_radius
		]
	)

	# 3g. Luna Transfer Guidance uses exact relative Luna orbit (NOT Terra's 1,313 m/s solar velocity!)
	solar.update_positions(0.0)
	var ship_leo_p := OrbitalMath.add64(terra.pos_d, OrbitalMath.v64(0.0, r_leo, 0.0))
	var ship_leo_v := OrbitalMath.add64(terra.vel_d, OrbitalMath.v64(v_leo, 0.0, 0.0))
	var guid := OrbitalMath.compute_transfer_guidance(ship_leo_p, ship_leo_v, terra, luna, solis)
	var fut_moon: Vector3 = guid.get("future_target_rel", Vector3.ZERO)
	_check(
		guid.get("valid", false) and guid.get("mode", "") == "MOON_TRANSFER"
		and absf(fut_moon.length() - luna.orbit_radius) < 5.0
		and float(guid.get("est_dv", 0.0)) > 80.0 and float(guid.get("est_dv", 0.0)) < 250.0,
		"3g. Terra -> Luna transfer guidance propagates Luna accurately in Terra's relative frame",
		"future_r=%.0fm (expected %.0fm) dv=%.1f m/s" % [fut_moon.length(), luna.orbit_radius, float(guid.get("est_dv", 0.0))]
	)

	print("=== RESULTS: %d PASSED, %d FAILED ===" % [passed, failed])
	for fm in failures:
		print("  FAILURE: ", fm)
	quit(0 if failed == 0 else 1)
