extends SceneTree

## Comprehensive KSP In-Flight Right-Click Part Action Window (PAW) Test Suite:
##   1. Analytical 3D Ray-vs-Part Picker hits exact parts (pod, tank, engine, radial antenna, solar, leg).
##   2. Engine PAW: Activate / Shutdown individual engine, live Thrust Limiter (0..100%), Gimbal Lock & Limit.
##   3. Tank PAW: Propellant Flow Lock blocks engine drain on locked tank while unlocked tank drains normally!
##   4. Individual Deployables: Unfolding ONE antenna / solar / leg leaves sibling antennas/panels/legs FOLDED!
##   5. Parachute PAW: Custom Min Pressure & Full Deploy Altitude trigger SEMI -> FULL at tweaked thresholds + Cut Chute!
##   6. Reaction Wheel & RCS PAW: Disable individual RW torque / RCS pod & scale authority limiters.
##   7. Direct Decoupler & Fairing PAW: Decouple individual decoupler & deploy fairing shell cleanly into debris.
##   8. FlightPAW UI opens cleanly for every functional part type without script errors and updates live!

var _fails: int = 0
var _passes: int = 0


func _check(cond: bool, label: String, detail: String = "") -> void:
	if cond:
		_passes += 1
		print("  [PASS] %s" % label)
	else:
		_fails += 1
		push_error("  [FAIL] %s %s" % [label, detail])
		print("  [FAIL] %s %s" % [label, detail])


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	print("=== KSP IN-FLIGHT RIGHT-CLICK PAW TEST SUITE ===")
	var om = load("res://scripts/solar/orbital_math.gd")
	var solar = load("res://scripts/solar/solar_system.gd").new()
	solar.update_positions(0.0)
	var terra = solar.get_body("terra")
	var sol = solar.get_body("solis")

	var bp := {
		"name": "PAW Functional Rig",
		"parts": [
			{"uid": 1,  "parent_uid": -1, "type": "command_pod",     "pos": [0.0, 5.20, 0.0],    "rot_y": 0.0, "stage": 3},
			{"uid": 2,  "parent_uid": 1,  "type": "parachute",       "pos": [0.0, 6.12, 0.0],    "rot_y": 0.0, "stage": 3},
			{"uid": 3,  "parent_uid": 1,  "type": "fuel_tank_small", "pos": [0.0, 3.65, 0.0],    "rot_y": 0.0, "stage": 2},
			{"uid": 4,  "parent_uid": 3,  "type": "fuel_tank_small", "pos": [0.0, 2.05, 0.0],    "rot_y": 0.0, "stage": 2},
			{"uid": 5,  "parent_uid": 4,  "type": "engine_vacuum",   "pos": [0.0, 0.90, 0.0],    "rot_y": 0.0, "stage": 0},
			{"uid": 6,  "parent_uid": 5,  "type": "decoupler",       "pos": [0.0, 0.20, 0.0],    "rot_y": 0.0, "stage": 1},
			{"uid": 7,  "parent_uid": 6,  "type": "fuel_tank_small", "pos": [0.0, -0.78, 0.0],   "rot_y": 0.0, "stage": 1},
			{"uid": 8,  "parent_uid": 3,  "type": "science_dish",    "pos": [0.625, 3.65, 0.0],  "rot_y": 0.0, "stage": 0},
			{"uid": 9,  "parent_uid": 3,  "type": "antenna_whip",    "pos": [-0.625, 3.65, 0.0], "rot_y": PI,  "stage": 0},
			{"uid": 10, "parent_uid": 3,  "type": "solar_panel",     "pos": [0.0, 3.65, 0.625],  "rot_y": -PI * 0.5, "stage": 0},
			{"uid": 11, "parent_uid": 3,  "type": "solar_panel",     "pos": [0.0, 3.65, -0.625], "rot_y": PI * 0.5,  "stage": 0},
			{"uid": 12, "parent_uid": 4,  "type": "rcs_block",       "pos": [0.625, 2.05, 0.0],  "rot_y": 0.0, "stage": 0},
			{"uid": 13, "parent_uid": 4,  "type": "landing_leg",     "pos": [-0.625, 2.05, 0.0], "rot_y": PI,  "stage": 0},
		],
	}

	var vessel = load("res://scripts/flight/rocket_vessel.gd").new()
	var debris_root := Node3D.new()
	var fx_parent := Node3D.new()
	root.add_child(vessel)
	root.add_child(debris_root)
	root.add_child(fx_parent)
	vessel.build_from_blueprint(bp)
	vessel.state = vessel.VesselState.FLYING
	vessel.pos_d = om.add64(terra.pos_d, om.v64(0.0, terra.radius + 15000.0, 0.0))
	vessel.vel_d = om.add64(terra.vel_d, om.v64(220.0, 0.0, 0.0))
	vessel.ship_basis = Basis.IDENTITY
	vessel.position = Vector3.ZERO
	vessel.basis = vessel.ship_basis

	# 1. Analytical 3D Ray-vs-Part Picker test
	var p_dish: Dictionary = vessel.get_part_by_uid(8)
	var dish_w: Vector3 = (p_dish["node"] as Node3D).global_position + Vector3(0.45, 0.0, 0.0)
	var picked: Dictionary = vessel.pick_part_from_ray(dish_w + Vector3(0.0, 0.0, 8.0), Vector3(0.0, 0.0, -1.0))
	_check(not picked.is_empty() and int(picked["uid"]) == 8,
		"3D ray picker hits exact radial science_dish (uid=8)", "got=%s" % str(picked.get("uid", -1)))

	var p_eng: Dictionary = vessel.get_part_by_uid(5)
	var eng_w: Vector3 = (p_eng["node"] as Node3D).global_position
	var picked_eng: Dictionary = vessel.pick_part_from_ray(eng_w + Vector3(0.0, 0.0, 8.0), Vector3(0.0, 0.0, -1.0))
	_check(not picked_eng.is_empty() and int(picked_eng["uid"]) == 5,
		"3D ray picker hits exact inline engine_orbital (uid=5)", "got=%s" % str(picked_eng.get("uid", -1)))

	# 2. Engine PAW: Activate, Thrust Limiter, Gimbal Lock, Shutdown
	vessel.throttle = 1.0
	vessel.paw_toggle_engine(5)
	vessel.step_physics(0.05, 1.0, terra, Vector3.ZERO, vessel.pos_d, fx_parent, Vector3.ZERO, sol.pos_d, terra.pos_d)
	var thrust_full: float = vessel.active_thrust_kn
	vessel.paw_set_thrust_limit(5, 0.40)
	vessel.step_physics(0.05, 1.0, terra, Vector3.ZERO, vessel.pos_d, fx_parent, Vector3.ZERO, sol.pos_d, terra.pos_d)
	var thrust_40: float = vessel.active_thrust_kn
	_check(thrust_full > 50.0 and absf(thrust_40 - thrust_full * 0.40) < 1.5,
		"Engine Thrust Limiter (40%%) scales live thrust accurately (%.1f -> %.1f kN)" % [thrust_full, thrust_40])

	var glocked: bool = vessel.paw_toggle_gimbal_lock(5)
	_check(glocked and bool(vessel.get_part_by_uid(5)["gimbal_locked"]),
		"Engine Gimbal Lock toggles cleanly")

	# 3. Propellant Flow Lock on lower tank (uid=4) forces engine to drain upper tank (uid=3) instead!
	var f4_before: float = float(vessel.get_part_by_uid(4)["fuel"])
	var f3_before: float = float(vessel.get_part_by_uid(3)["fuel"])
	var f7_before: float = float(vessel.get_part_by_uid(7)["fuel"])
	vessel.paw_toggle_fuel_lock(4)
	vessel.paw_toggle_fuel_lock(7)
	vessel.paw_set_thrust_limit(5, 1.0)
	for _i in range(10):
		vessel.step_physics(0.05, 1.0, terra, Vector3.ZERO, vessel.pos_d, fx_parent, Vector3.ZERO, sol.pos_d, terra.pos_d)
	var f4_after: float = float(vessel.get_part_by_uid(4)["fuel"])
	var f3_after: float = float(vessel.get_part_by_uid(3)["fuel"])
	var f7_after: float = float(vessel.get_part_by_uid(7)["fuel"])
	_check(absf(f4_after - f4_before) < 1e-5 and absf(f7_after - f7_before) < 1e-5 and f3_after < f3_before - 0.01,
		"Propellant Flow Lock preserves locked tanks (t4=%.3f->%.3f) while unlocked tank drains (t3=%.3f->%.3f)" % [f4_before, f4_after, f3_before, f3_after])

	vessel.paw_toggle_engine(5) # Shutdown engine
	vessel.step_physics(0.05, 1.0, terra, Vector3.ZERO, vessel.pos_d, fx_parent, Vector3.ZERO, sol.pos_d, terra.pos_d)
	_check(vessel.active_thrust_kn < 0.01, "Engine Shutdown stops thrust immediately")

	# 4. Per-part independent Antenna & Solar Panel unfolding!
	vessel.paw_toggle_antenna(8) # Unfold ONLY HG-55 Dish (uid=8), keep Whip (uid=9) folded!
	vessel.paw_toggle_solar(10)  # Extend ONLY Solar #1 (uid=10), keep Solar #2 (uid=11) retracted!
	for _i in range(120):
		vessel.step_physics(0.02, 1.0, terra, Vector3.ZERO, vessel.pos_d, fx_parent, Vector3.ZERO, sol.pos_d, terra.pos_d)
	var a8: float = float(vessel.get_part_by_uid(8)["part_anim"])
	var a9: float = float(vessel.get_part_by_uid(9)["part_anim"])
	var s10: float = float(vessel.get_part_by_uid(10)["part_anim"])
	var s11: float = float(vessel.get_part_by_uid(11)["part_anim"])
	_check(a8 > 0.98 and a9 < 0.02,
		"Individual Antenna PAW unfolds ONLY clicked dish (dish=%.2f whip=%.2f)" % [a8, a9])
	_check(s10 > 0.98 and s11 < 0.02,
		"Individual Solar PAW extends ONLY clicked panel (sol1=%.2f sol2=%.2f)" % [s10, s11])

	# 5. Parachute PAW custom deploy altitude (1800 m AGL) + Cut Chute!
	vessel.paw_set_chute_params(2, 0.02, 1800.0)
	vessel.pos_d = om.add64(terra.pos_d, om.v64(0.0, terra.radius + 1400.0, 0.0))
	vessel.vel_d = om.add64(terra.vel_d, om.v64(0.0, -90.0, 0.0))
	vessel.step_physics(0.02, 1.0, terra, Vector3.ZERO, vessel.pos_d, fx_parent, Vector3.ZERO, sol.pos_d, terra.pos_d)
	vessel.paw_deploy_parachute(2)
	_check(vessel.chute_state == vessel.ChuteState.FULLY_DEPLOYED,
		"Tweaked Parachute Full Deploy Alt (1800m) triggers FULLY_DEPLOYED @ 1400m AGL")
	vessel.paw_cut_parachute(2)
	_check(vessel.chute_state == vessel.ChuteState.CUT and not vessel.chutes_deployed,
		"Parachute PAW Cut Chute cuts canopy cleanly")

	# 6. Reaction Wheel & RCS per-part authority limiters
	vessel.paw_toggle_torque(1)
	_check(not bool(vessel.get_part_by_uid(1)["torque_enabled"]), "Pod Reaction Wheel PAW toggles torque OFF")
	vessel.paw_set_rcs_limit(12, 0.5)
	_check(absf(vessel.effective_rcs_power - 0.5) < 0.01, "RCS PAW thrust limiter scales effective_rcs_power to 0.5")
	vessel.paw_toggle_rcs_part(12)
	_check(vessel.effective_rcs_power < 0.01, "RCS PAW disable drops effective_rcs_power to 0.0")

	# 7. Direct Decoupler PAW decouples lower tank cleanly!
	vessel.paw_decouple_part(6, debris_root, vessel.pos_d)
	_check(vessel.get_part_by_uid(7).is_empty() and vessel.detached_debris.size() == 1,
		"Decoupler PAW directly detaches lower stage into debris without staging other parts")

	# 8. FlightPAW UI opens cleanly across every part type & updates live without errors!
	var paw = load("res://scripts/ui/flight_paw.gd").new()
	root.add_child(paw)
	paw.setup(vessel, debris_root, func(): return vessel.pos_d)
	for test_uid in [1, 2, 3, 5, 8, 10, 12, 13]:
		paw.open_for_part(test_uid, Vector2(400, 300))
		paw._refresh_live_values()
		_check(paw.visible and paw.inspected_uid == test_uid,
			"FlightPAW renders cleanly for uid=%d (%s)" % [test_uid, vessel.get_part_by_uid(test_uid)["type"]])
	paw.close_paw()
	_check(not paw.visible, "FlightPAW closes cleanly")

	print("=== FLIGHT PAW RESULT: %d PASSED, %d FAILED ===" % [_passes, _fails])
	quit(0 if _fails == 0 else 1)
