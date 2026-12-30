extends SceneTree
## Comprehensive automated verification suite for all KSP Map View features:
##   1. Ascending/Descending Nodes (AN/DN) & Relative Inclination
##   2. Suborbital Surface Impact Predictor
##   3. Closest Approach (CA) & True 2-Patch Lunar SOI Encounter
##   4. True 2-Patch Planetary SOI Escape -> Heliocentric Conic
##   5. Interactive 6-Handle Maneuver Gizmo, Click-on-Orbit Picking, +Orbit/-Orbit, Warp Here
##   6. Focus Cycling (Tab/Shift+Tab/Backspace), Layer Filters, CommNet Beam & Planet/Craft Info Panel
## Run: godot --headless --fixed-fps 60 -s tests/test_ksp_map_view.gd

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
	print("=== KSP MAP VIEW COMPLETE FEATURE VERIFICATION SUITE ===")
	var flight_sc := load("res://scenes/flight.tscn") as PackedScene
	var f = flight_sc.instantiate()
	root.add_child(f)
	current_scene = f
	await process_frame
	await process_frame

	f.set_physics_process(false)
	var solar: SolarSystem = f.solar
	var solis: CelestialBody = solar.get_body("solis")
	var terra: CelestialBody = solar.get_body("terra")
	var luna: CelestialBody = solar.get_body("luna")
	var ares: CelestialBody = solar.get_body("ares")
	var pole_t := OrbitalMath.body_north_pole(terra)

	# ------------------------------------------------------------------
	# 1. Ascending / Descending Nodes (AN / DN) & Relative Inclination
	# ------------------------------------------------------------------
	var r0: float = terra.radius + 9000.0
	var v0: float = sqrt(terra.mu / r0)
	# Orbit inclined 35 deg relative to Luna's XZ orbital plane (+Y normal):
	# At r = (+r0, 0, 0), prograde in XZ is (0, 0, -v0); tilt velocity upward by 35 deg -> (0, sin35, -cos35)*v0!
	var v_inc := Vector3(0.0, sin(deg_to_rad(35.0)), -cos(deg_to_rad(35.0))) * v0
	var orb_inc := OrbitalMath.compute_orbit64(
		OrbitalMath.v64(r0, 0.0, 0.0), OrbitalMath.v64(v_inc.x, v_inc.y, v_inc.z),
		terra.mu, terra.radius, terra.atmo_height, pole_t
	)
	var andn := OrbitalMath.compute_an_dn(orb_inc, terra.mu, Vector3.UP, terra.radius, terra.soi_radius)
	var an_pos: Vector3 = andn.get("an_pos", Vector3.ONE * 999.0)
	var dn_pos: Vector3 = andn.get("dn_pos", Vector3.ONE * 999.0)
	_check(
		andn.get("valid", false) and bool(andn.get("an_valid", false)) and bool(andn.get("dn_valid", false))
		and absf(float(andn["rel_inc_deg"]) - 35.0) < 0.2
		and absf(an_pos.y) < 1.0 and absf(dn_pos.y) < 1.0
		and is_finite(float(andn["time_to_an"])) and is_finite(float(andn["time_to_dn"])),
		"1. AN/DN nodes lie accurately on target orbital plane with exact 35.0° relative inclination",
		"rel_inc=%.2f° an_y=%.3f dn_y=%.3f t_an=%.1fs t_dn=%.1fs" % [
			float(andn.get("rel_inc_deg", -1.0)), an_pos.y, dn_pos.y,
			float(andn.get("time_to_an", -1.0)), float(andn.get("time_to_dn", -1.0))
		]
	)

	# ------------------------------------------------------------------
	# 2. Suborbital Surface Impact Predictor
	# ------------------------------------------------------------------
	var orb_sub := OrbitalMath.compute_orbit64(
		OrbitalMath.v64(0.0, terra.radius + 2500.0, 0.0), OrbitalMath.v64(140.0, 180.0, 0.0),
		terra.mu, terra.radius, terra.atmo_height, pole_t
	)
	var imp := OrbitalMath.compute_impact_point(orb_sub, terra.mu, terra.radius)
	var imp_r: float = (imp.get("pos", Vector3.ZERO) as Vector3).length()
	_check(
		imp.get("valid", false) and absf(imp_r - terra.radius) < 1.5 and float(imp["dt"]) > 5.0,
		"2. Suborbital impact solver locates exact surface touchdown radius & ETA",
		"r=%.1fm (R=%.0fm) dt=%.1fs" % [imp_r, terra.radius, float(imp.get("dt", 0.0))]
	)

	# ------------------------------------------------------------------
	# 3. Closest Approach (CA) & True 2-Patch Lunar SOI Encounter
	# ------------------------------------------------------------------
	# Construct an exact Hohmann transfer orbit in Terra's XZ plane timed to intercept Luna's SOI!
	var r1: float = terra.radius + 8000.0
	var r2: float = luna.orbit_radius
	var sma_tr: float = (r1 + r2) * 0.5
	var t_hoh: float = PI * sqrt(pow(sma_tr, 3.0) / terra.mu)
	# Where is Luna at t = t_hoh? Place our Apoapsis right on Luna's future position (so Periapsis is opposite it!)
	var luna_fut := OrbitalMath.child_rel_state_at_time(luna, t_hoh)
	var ap_dir := (luna_fut["pos"] as Vector3).normalized()
	var pe_dir := -ap_dir
	# Prograde tangent in XZ plane (+Y normal): v_dir = Vector3.UP.cross(pe_dir)
	var v_tr_dir := Vector3.UP.cross(pe_dir).normalized()
	var v_pe_tr: float = sqrt(terra.mu * (2.0 / r1 - 1.0 / sma_tr))
	var orb_luna_tr := OrbitalMath.compute_orbit64(
		OrbitalMath.v64(pe_dir.x * r1, 0.0, pe_dir.z * r1),
		OrbitalMath.v64(v_tr_dir.x * v_pe_tr, 0.0, v_tr_dir.z * v_pe_tr),
		terra.mu, terra.radius, terra.atmo_height, pole_t
	)
	var ca_luna := OrbitalMath.compute_closest_approach(orb_luna_tr, terra, luna, 0.0)
	var patch_luna := OrbitalMath.compute_patched_conics(orb_luna_tr, terra, solar, luna, 0.0)
	var enc_orb: Dictionary = patch_luna.get("patch_orb", {})
	_check(
		ca_luna.get("valid", false) and bool(ca_luna.get("has_encounter", false))
		and float(ca_luna["sep_center_m"]) < luna.soi_radius
		and patch_luna.get("has_patch", false)
		and str(patch_luna.get("kind", "")) == "ENCOUNTER"
		and patch_luna.get("patch_body") == luna
		and enc_orb.get("valid", false) and bool(enc_orb.get("is_hyperbolic", false)),
		"3. Closest Approach & 2-Patch Patched Conics detect Luna SOI Encounter & capture hyperbola",
		"sep=%.0fm (SOI=%.0fm) dt_enc=%.1fs enc_pe=%.1fkm" % [
			float(ca_luna.get("sep_center_m", -1.0)), luna.soi_radius,
			float(patch_luna.get("dt_transition", -1.0)), float(enc_orb.get("pe_alt", -9999.0)) / 1000.0
		]
	)

	# ------------------------------------------------------------------
	# 4. True 2-Patch Planetary SOI Escape -> Heliocentric Conic around Solis
	# ------------------------------------------------------------------
	var v_esc_hi: float = sqrt(2.0 * terra.mu / r1) * 1.35
	var orb_esc := OrbitalMath.compute_orbit64(
		OrbitalMath.v64(r1, 0.0, 0.0), OrbitalMath.v64(0.0, 0.0, -v_esc_hi),
		terra.mu, terra.radius, terra.atmo_height, pole_t
	)
	var patch_esc := OrbitalMath.compute_patched_conics(orb_esc, terra, solar, ares, 0.0)
	var sol_orb: Dictionary = patch_esc.get("patch_orb", {})
	_check(
		patch_esc.get("has_patch", false)
		and str(patch_esc.get("kind", "")) == "ESCAPE"
		and patch_esc.get("patch_body") == solis
		and sol_orb.get("valid", false) and float(sol_orb["sma"]) > solis.radius * 10.0,
		"4. 2-Patch Patched Conics predicts Terra SOI Escape -> exact Solis heliocentric orbit",
		"dt_esc=%.1fs sol_sma=%.2fMm ecc=%.3f" % [
			float(patch_esc.get("dt_transition", -1.0)),
			float(sol_orb.get("sma", 0.0)) / 1.0e6, float(sol_orb.get("ecc", 0.0))
		]
	)

	# ------------------------------------------------------------------
	# 5. Live Map View, Overlay, 6-Handle Gizmo, Orbit Picking, Focus & Filters
	# ------------------------------------------------------------------
	f.vessel.state = f.vessel.VesselState.FLYING
	f.dominant_body = terra
	f.target_body = luna
	f.sim_time = 0.0
	solar.update_positions(0.0)
	f.vessel.pos_d = OrbitalMath.add64(terra.pos_d, OrbitalMath.v64(r0, 0.0, 0.0))
	f.vessel.vel_d = OrbitalMath.add64(terra.vel_d, OrbitalMath.v64(v_inc.x, v_inc.y, v_inc.z))
	f.vessel.current_altitude_asl = 9000.0
	f.vessel.current_altitude_agl = 9000.0
	f.vessel.current_atmo_density = 0.0
	f._orbit_info = orb_inc

	# Toggle Map View ON -> verify MapOverlay active & old focus bar retired
	f._toggle_map_view()
	f.map_view.focus_body("terra")
	f.map_view.cam_dist = 95.0
	f.map_view.update_map(f.vessel.pos_d, terra, luna, orb_inc, {}, Vector3.ZERO, 0.0, -1.0, 0.92, false, [])
	f.map_overlay.update_overlay(0.016)
	await process_frame

	_check(
		f.map_mode and f.map_overlay.visible and (not f.map_focus_bar.visible)
		and f.map_overlay._markers.size() >= 4,
		"5a. MapOverlay activates with Ap/Pe/AN/DN interactive markers (legacy bar hidden)",
		"markers=%d" % f.map_overlay._markers.size()
	)

	# Orbit screen-space clicking (find_nearest_orbit_point)
	var sample_pts := OrbitalMath.sample_orbit_points(orb_inc, terra.soi_radius, terra.radius, 128)
	var test_pt_w: Vector3 = f.map_view.last_dom_map_pos + sample_pts[32] * MapView.MAP_SCALE
	var scr_pt: Vector2 = f.map_view.map_camera.unproject_position(test_pt_w)
	var pick_res := OrbitalMath.find_nearest_orbit_point(
		orb_inc, terra.mu, terra.soi_radius, terra.radius,
		f.map_view.map_camera, f.map_view.last_dom_map_pos, MapView.MAP_SCALE, scr_pt, 24.0
	)
	_check(
		pick_res.get("hit", false) and float(pick_res["dist_px"]) < 4.0 and float(pick_res["dt_ahead"]) > 0.0,
		"5b. Click-on-orbit ray picker accurately resolves clicked point & future T-time",
		"err=%.2fpx dt=%.1fs alt=%.1fkm" % [float(pick_res.get("dist_px", 99.0)), float(pick_res.get("dt_ahead", -1.0)), float(pick_res.get("alt_m", 0.0)) / 1000.0]
	)

	# Create maneuver node at clicked time, drag Prograde handle, test +Orbit & Warp Here!
	var click_t: float = f.sim_time + float(pick_res["dt_ahead"])
	f.maneuver_planner.create_node_at_time(click_t)
	f.maneuver_planner.step_maneuver(0.016)
	f.map_view.update_map(f.vessel.pos_d, terra, luna, orb_inc, f.maneuver_planner.predicted_orb, f.maneuver_planner.node_rel_pos, 0.0, f.maneuver_planner.node_sim_time, 0.92, false, [])
	f.map_overlay.update_overlay(0.016)
	var giz_ok: bool = f.map_overlay._gizmo_visible and f.map_overlay._gizmo_handles.size() == 6
	var ap_before: float = float(f.maneuver_planner.predicted_orb["ap_alt"])
	f.map_overlay._apply_handle_delta("pro", 42.0)
	f.maneuver_planner.step_maneuver(0.016)
	var ap_after: float = float(f.maneuver_planner.predicted_orb["ap_alt"])
	var t_before_orb: float = f.maneuver_planner.node_sim_time
	f.maneuver_planner.step_node_orbit(1, float(orb_inc["period"]))
	var t_after_orb: float = f.maneuver_planner.node_sim_time
	f.maneuver_planner.warp_to_sim_time(f.sim_time + 120.0, "ORBIT POINT")
	var warp_set: bool = f.maneuver_planner._warp_target_time > f.sim_time + 100.0
	f.maneuver_planner.cancel_warp()
	_check(
		giz_ok and absf(f.maneuver_planner.dv_pro - 42.0) < 0.01
		and ap_after > ap_before + 3000.0
		and absf((t_after_orb - t_before_orb) - float(orb_inc["period"])) < 1.0
		and warp_set,
		"5c. 6-Handle Maneuver Gizmo creates node, scales dV live, steps +1 Orbit & supports Warp Here",
		"handles=%d AP %.1f->%.1fkm +1orb=+%.0fs warp=%s" % [
			f.map_overlay._gizmo_handles.size(), ap_before / 1000.0, ap_after / 1000.0,
			t_after_orb - t_before_orb, str(warp_set)
		]
	)

	# Focus Cycling (Tab / Shift+Tab / Backspace), Layer Filters & KSP Planet/Orbit Info Panel
	f.map_view.focus_body("terra")
	var next_b: String = f.map_view.cycle_focus(1)
	var prev_b: String = f.map_view.cycle_focus(-1)
	f.map_view.reset_focus_to_ship()
	var reset_b: String = f.map_view.focus_body_id

	f.map_overlay._toggle_filter("soi")
	var soi_off: bool = not f.map_view.show_soi
	f.map_overlay._toggle_filter("comm")
	var comm_off: bool = not f.map_view.show_commnet
	f.map_overlay.set_info_open(true, 0)
	f.map_overlay.update_overlay(0.016)
	var planet_info_txt: String = f.map_overlay._info_body.text
	f.map_overlay.set_info_open(true, 1)
	f.map_overlay.update_overlay(0.016)
	var orbit_info_txt: String = f.map_overlay._info_body.text
	f.clear_target_body()
	_check(
		next_b != "terra" and prev_b == "terra" and reset_b == "ship"
		and soi_off and comm_off and f.target_body == null
		and planet_info_txt.contains("Escape Velocity") and planet_info_txt.contains("Atmosphere")
		and orbit_info_txt.contains("Semi-Major Axis") and orbit_info_txt.contains("CommNet Link"),
		"5d. Focus cycling (Tab/Shift+Tab/Backspace), Layer Filters, Target Clear & Planet/Orbit Info Drawer",
		"next=%s prev=%s reset=%s soi_off=%s comm_off=%s" % [next_b, prev_b, reset_b, str(soi_off), str(comm_off)]
	)

	# ------------------------------------------------------------------
	# 6. Redesigned Flight/Map HUD (Toroid SAS, Top-Left 5x Warp, Slide-Down Menu, Eye Clean Mode, Navball Arrow, Compact Stage)
	# ------------------------------------------------------------------
	f._update_hud(Vector3(r0, 0.0, 0.0), v_inc)
	await process_frame

	# 6a. Top-left 5-button functional Time Warp (works both in orbit & when landed!)
	f.warp_index = 0
	f.warp_bar.picked.emit(3)
	var warp_orbit_ok: bool = (f.warp_index == 3 and f.warp_bar.index == 3)
	f.warp_bar.picked.emit(0)
	var warp_reset_ok: bool = (f.warp_index == 0)
	var prev_state = f.vessel.state
	f.vessel.state = f.vessel.VesselState.LANDED
	f.vessel.throttle = 0.0
	f.vessel.active_thrust_kn = 0.0
	f.warp_bar.picked.emit(2)
	var warp_pad_ok: bool = (f.warp_index == 2)
	f.warp_bar.picked.emit(0)
	f.vessel.state = prev_state
	_check(
		f.WARP_LEVELS.size() == 5 and f.warp_bar.count == 5
		and f.top_left_warp_panel.anchor_left == 0.0 and f.top_left_warp_panel.anchor_top == 0.0
		and warp_orbit_ok and warp_reset_ok and warp_pad_ok,
		"6a. Top-left 5-button Time Warp bar is anchored top-left & functional in Orbit and on Pad",
		"levels=%d orbit=%s pad=%s" % [f.WARP_LEVELS.size(), str(warp_orbit_ok), str(warp_pad_ok)]
	)

	# 6b. Curved Toroid SAS Arch concentric above Navball + zero double top banner in Map View
	var max_rad_err: float = 0.0
	var sas_count: int = 1 + int(f.sas_buttons.size())
	var arch_c: Vector2 = f.toroid_arch.center_pt
	var arch_r: float = f.toroid_arch.radius
	for sb in [f.sas_round] + f.sas_buttons.values():
		var sb_c: Control = sb
		var btn_c: Vector2 = sb_c.position + sb_c.size * 0.5
		max_rad_err = maxf(max_rad_err, absf(btn_c.distance_to(arch_c) - arch_r))
		if btn_c.y >= arch_c.y:
			max_rad_err = 999.0
	_check(
		f.toroid_arch != null and sas_count == 8 and max_rad_err < 1.5
		and (not f.top_status_box.visible) and (not f.speed_ruler.visible)
		and f.navball_cluster.is_ancestor_of(f.rcs_btn) and f.navball_cluster.is_ancestor_of(f.gear_btn)
		and f.solar_btn == null and f.chute_btn == null and f.flag_btn == null and f.comm_btn == null
		and f.stage_panel.custom_minimum_size.x <= 220.0 and f.go_btn.custom_minimum_size.y <= 32.0,
		"6b. Curved Toroid SAS + Navball RCS/GEAR; top banner & extra top-right buttons removed; Stage compact",
		"sas=%d max_rad_err=%.2fpx stage_w=%.0f" % [sas_count, max_rad_err, f.stage_panel.custom_minimum_size.x]
	)

	# 6c. Slide-down MENU holds Map/Node/Info/Filters + Navball independent collapse arrow + Eye clean-HUD toggle
	f._set_menu_open(true)
	var menu_ok: bool = f.menu_drawer.visible and f.menu_filters_box.visible and f.menu_drawer.is_ancestor_of(f.map_filters_btn) and f.menu_drawer.is_ancestor_of(f.map_info_btn) and f.menu_drawer.is_ancestor_of(f.map_btn)
	f._set_menu_open(false)
	f._set_navball_collapsed(true)
	var nav_hide_ok: bool = (not f.navball_cluster.visible) and f.navball_show_btn.visible and f.stage_panel.visible
	f._set_navball_collapsed(false)
	var nav_show_ok: bool = f.navball_cluster.visible and (not f.navball_show_btn.visible)
	f._toggle_clean_hud()
	var eye_hide_ok: bool = f._hud_hidden and f.hud_eye_btn.visible and (not f.menu_btn.visible) and (not f.top_left_warp_panel.visible) and (not f.navball_cluster.visible) and (not f.stage_panel.visible) and (not f.map_overlay.visible)
	f._toggle_clean_hud()
	var eye_rest_ok: bool = (not f._hud_hidden) and f.menu_btn.visible and f.top_left_warp_panel.visible and f.navball_cluster.visible and f.stage_panel.visible and f.map_overlay.visible
	_check(
		menu_ok and nav_hide_ok and nav_show_ok and eye_hide_ok and eye_rest_ok,
		"6c. Slide-down MENU, independent Navball collapse arrow & Eye Clean-HUD toggle all work cleanly",
		"menu=%s nav_hide=%s nav_show=%s eye_hide=%s eye_rest=%s" % [str(menu_ok), str(nav_hide_ok), str(nav_show_ok), str(eye_hide_ok), str(eye_rest_ok)]
	)

	print("=== KSP MAP VIEW RESULTS: %d PASSED, %d FAILED ===" % [passed, failed])
	for fm in failures:
		print("  FAILURE: ", fm)
	quit(0 if failed == 0 else 1)
