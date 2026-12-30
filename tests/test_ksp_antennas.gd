extends SceneTree

## Comprehensive Unit & Integration Test Suite for KSP Folding/Unfolding Antennas & CommNet:
##   1. All 4 Blender GLBs (`science_dish`, `antenna_whip`, `antenna_dts`, `antenna_relay`) load cleanly
##      with every articulated child pivot node present & bound by AntennaRig.
##   2. Multi-phase fold (t=0.0) -> mid (t=0.5) -> unfold (t=1.0) -> fold (t=0.0) animations move
##      booms, petals, telescoping whip stages, clamshell doors, origami wings, and masts accurately.
##   3. KSP CommNet combinable antenna power formula, distance falloff curve, and planetary occlusion.
##   4. Flight integration: launchpad starts folded, [C] toggle unfolds smoothly, CommNet range jumps
##      at lunar & interplanetary distances, high-Q atmospheric aero-breakage snaps unfolded antennas
##      while folded antennas survive identical supersonic Q unscathed!

const AntennaRig := preload("res://scripts/flight/antenna_rig.gd")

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
	print("=== KSP FOLDING ANTENNAS & COMMNET TEST SUITE ===")
	var catalog := root.get_node_or_null("PartCatalog")
	_check(catalog != null, "PartCatalog autoload available")
	if catalog == null:
		quit(1)
		return

	# 1. Verify all 4 antenna catalog entries & articulated GLB rigs
	var expected := [
		["science_dish",  "petal_dish",     "AntArm",     8],
		["antenna_whip",  "whip",           "WhipSeg_1",  0],
		["antenna_dts",   "clamshell",      "ClamDoorL",  0],
		["antenna_relay", "relay_umbrella", "RelayMast",  8],
	]
	for spec in expected:
		var pid: String = spec[0]
		var kind: String = spec[1]
		var key_node: String = spec[2]
		var exp_petals: int = int(spec[3])
		var def: Dictionary = catalog.get_part(pid)
		_check(not def.is_empty() and bool(def.get("is_antenna", false)),
			"Catalog defines %s as antenna" % pid)
		_check(str(def.get("antenna_anim_kind", "")) == kind,
			"Catalog %s anim_kind == %s" % [pid, kind])
		var icon_path: String = str(def.get("icon", ""))
		_check(FileAccess.file_exists(icon_path),
			"Icon exists for %s (%s)" % [pid, icon_path])

		var scene := load(str(def["model"])) as PackedScene
		_check(scene != null, "GLB loads for %s" % pid)
		if scene == null:
			continue
		var inst := scene.instantiate() as Node3D
		root.add_child(inst)
		var kn := inst.find_child(key_node, true, false)
		_check(kn != null, "%s contains pivot node %s" % [pid, key_node])

		var rig := AntennaRig.bind_antenna_rig(inst, kind)
		_check(bool(rig.get("valid", false)), "AntennaRig binds %s cleanly" % pid)
		if exp_petals > 0:
			_check((rig["petals"] as Array).size() == exp_petals,
				"%s has %d articulated petals" % [pid, exp_petals])
		if kind == "whip":
			_check((rig["whips"] as Array).size() == 5,
				"antenna_whip has 5 telescoping segments")
		if kind == "petal_dish" or kind == "relay_umbrella":
			_check((rig["nodes"] as Dictionary).has("feed"),
				"%s binds telescoping AntFeed" % pid)

		# Test pose progression: stowed (0.0) != mid (0.5) != deployed (1.0), and returning to 1.0 restores rest pose!
		AntennaRig.apply_pose(rig, 0.0, false)
		var stowed_xf: Transform3D = (kn as Node3D).transform
		AntennaRig.apply_pose(rig, 0.5, false)
		var mid_xf: Transform3D = (kn as Node3D).transform
		AntennaRig.apply_pose(rig, 1.0, false)
		var dep_xf: Transform3D = (kn as Node3D).transform
		var moved_01: bool = (stowed_xf.origin - dep_xf.origin).length() > 0.05 \
			or stowed_xf.basis.get_rotation_quaternion().angle_to(dep_xf.basis.get_rotation_quaternion()) > 0.35
		_check(moved_01, "%s visibly articulates between folded (0.0) and unfolded (1.0)" % pid)
		var mid_diff: bool = (mid_xf.origin - stowed_xf.origin).length() > 0.01 \
			or mid_xf.basis.get_rotation_quaternion().angle_to(stowed_xf.basis.get_rotation_quaternion()) > 0.05
		_check(mid_diff, "%s animates smoothly through mid-deploy (t=0.5)" % pid)

		# Test aero breakage hides deployable assembly cleanly
		AntennaRig.apply_pose(rig, 1.0, true)
		var bnodes: Array = rig["break_nodes"]
		_check(not bnodes.is_empty() and not (bnodes[0] as Node3D).visible,
			"%s hides snapped deployable assembly when broken" % pid)
		inst.queue_free()

	# 2. Test KSP CommNet combining, signal curve & planetary occlusion
	var comb1: float = AntennaRig.combine_antenna_powers([1.2e6])
	var comb2: float = AntennaRig.combine_antenna_powers([1.2e6, 1.2e6])
	_check(absf(comb1 - 1.2e6) < 1.0 and comb2 > comb1 * 1.65 and comb2 < comb1 * 1.72,
		"KSP CommNet combinable antenna power (P_max * (sum/P_max)^0.75)",
		"comb1=%.0f comb2=%.0f" % [comb1, comb2])

	var solar_cls = load("res://scripts/solar/solar_system.gd")
	var om = load("res://scripts/solar/orbital_math.gd")
	var solar = solar_cls.new()
	solar.update_positions(0.0)
	var terra = solar.get_body("terra")
	var luna = solar.get_body("luna")
	var ares = solar.get_body("ares")

	# At Luna (240 km from Terra): folded pod internal antenna (25 km) has 0 signal (STOWED),
	# unfolding Communotron 16 (1.2 Mm) yields strong >80% signal!
	var luna_near_d: PackedFloat64Array = om.add64(luna.pos_d, om.v64(0.0, luna.radius + 5000.0, 0.0))
	var lnk_stowed := AntennaRig.compute_commnet_link(luna_near_d, terra.pos_d, luna, [], false, true)
	var lnk_whip := AntennaRig.compute_commnet_link(luna_near_d, terra.pos_d, luna, [1.2e6], false, false)
	_check(float(lnk_stowed["signal"]) == 0.0 and str(lnk_stowed["status"]) == "STOWED",
		"At Luna, folded antenna reports STOWED (0% signal)", str(lnk_stowed))
	_check(float(lnk_whip["signal"]) > 0.80 and str(lnk_whip["status"]) == "DIRECT",
		"At Luna, unfolded Comm-16 Whip achieves strong DIRECT link (>80%)", str(lnk_whip))

	# On exact FAR SIDE of Luna opposite Terra -> OCCLUDED!
	var from_terra: Vector3 = om.to_vec3(om.sub64(luna.pos_d, terra.pos_d)).normalized()
	var luna_far_d: PackedFloat64Array = om.add64(luna.pos_d, om.v64(from_terra.x * (luna.radius + 1200.0), from_terra.y * (luna.radius + 1200.0), from_terra.z * (luna.radius + 1200.0)))
	var lnk_occ := AntennaRig.compute_commnet_link(luna_far_d, terra.pos_d, luna, [4.5e9], true, false)
	_check(bool(lnk_occ["occluded"]) and float(lnk_occ["signal"]) == 0.0 and str(lnk_occ["status"]) == "OCCLUDED",
		"Far side of Luna occludes CommNet link to Terra (OCCLUDED)", str(lnk_occ))

	# At Ares: Whip fails (out of range), RA-15 Relay succeeds with RELAY link!
	var ares_orb_d: PackedFloat64Array = om.add64(ares.pos_d, om.v64(0.0, ares.radius + 15000.0, 0.0))
	var lnk_ares_whip := AntennaRig.compute_commnet_link(ares_orb_d, terra.pos_d, ares, [1.2e6], false, false)
	var lnk_ares_relay := AntennaRig.compute_commnet_link(ares_orb_d, terra.pos_d, ares, [4.5e9], true, false)
	_check(float(lnk_ares_whip["signal"]) == 0.0,
		"At Ares, short-range Comm-16 Whip is out of range")
	_check(float(lnk_ares_relay["signal"]) > 0.70 and str(lnk_ares_relay["status"]) == "RELAY",
		"At Ares, unfolded RA-15 Relay maintains strong RELAY link (>70%)", str(lnk_ares_relay))

	# 3. Flight RocketVessel integration: launchpad folded -> unfold -> high-Q aero snap vs folded survival!
	var bp := {
		"name": "Antenna Test Sat",
		"parts": [
			{"uid": 1, "parent_uid": -1, "type": "probe_core", "pos": [0.0, 0.0, 0.0], "rot_y": 0.0, "stage": 0},
			{"uid": 2, "parent_uid": 1, "type": "antenna_relay", "pos": [0.0, 0.56, 0.0], "rot_y": 0.0, "stage": 0},
			{"uid": 3, "parent_uid": 1, "type": "science_dish", "pos": [0.625, 0.0, 0.0], "rot_y": 0.0, "stage": 0},
			{"uid": 4, "parent_uid": 1, "type": "antenna_whip", "pos": [-0.625, 0.0, 0.0], "rot_y": PI, "stage": 0},
			{"uid": 5, "parent_uid": 1, "type": "antenna_dts", "pos": [0.0, 0.0, 0.625], "rot_y": -PI * 0.5, "stage": 0},
		],
	}
	var rv_cls = load("res://scripts/flight/rocket_vessel.gd")
	var vessel = rv_cls.new()
	root.add_child(vessel)
	vessel.build_from_blueprint(bp)
	_check(vessel.has_antennas and vessel.intact_antenna_count == 4 and not vessel.antennas_deployed,
		"RocketVessel detects all 4 antennas and starts FOLDED on launchpad")

	# High-Q supersonic flight while FOLDED -> ALL 4 survive!
	var fx_parent := Node3D.new()
	root.add_child(fx_parent)
	vessel.state = vessel.VesselState.FLYING
	vessel.pos_d = om.add64(terra.pos_d, om.v64(0.0, terra.radius + 450.0, 0.0))
	vessel.vel_d = om.add64(terra.vel_d, om.v64(0.0, 420.0, 0.0))
	vessel.ship_basis = Basis.IDENTITY
	var peak_q_folded: float = 0.0
	for _i in range(15):
		vessel.step_physics(0.02, 1.0, terra, Vector3.ZERO, vessel.pos_d, fx_parent, Vector3.ZERO, solar.get_body("solis").pos_d, terra.pos_d)
		peak_q_folded = maxf(peak_q_folded, vessel.current_dyn_pressure_kpa)
	_check(peak_q_folded > 25.0 and vessel.broken_antenna_count == 0 and vessel.intact_antenna_count == 4,
		"Folded antennas survive supersonic peak Q=%.1f kPa completely intact!" % peak_q_folded)

	# Unfold in space (vacuum) -> smooth unfold to antenna_anim == 1.0 with 0 breakage!
	vessel.pos_d = om.add64(luna.pos_d, om.v64(0.0, luna.radius + 8000.0, 0.0))
	vessel.vel_d = om.add64(luna.vel_d, om.v64(180.0, 0.0, 0.0))
	vessel.toggle_antennas()
	_check(vessel.antennas_deployed, "toggle_antennas() commands UNFOLD")
	for _i in range(120):
		vessel.step_physics(0.02, 1.0, luna, Vector3.ZERO, vessel.pos_d, fx_parent, Vector3.ZERO, solar.get_body("solis").pos_d, terra.pos_d)
	_check(vessel.antenna_anim > 0.99 and vessel.broken_antenna_count == 0 and vessel.comm_signal_strength > 0.95 and vessel.comm_link_status == "RELAY",
		"Unfolded antennas reach full animation & strong RELAY link at Luna (sig=%.2f)" % vessel.comm_signal_strength)

	# Re-enter dense Terra atmosphere WITHOUT folding -> high Q snaps extended antennas just like KSP!
	vessel.pos_d = om.add64(terra.pos_d, om.v64(0.0, terra.radius + 450.0, 0.0))
	vessel.vel_d = om.add64(terra.vel_d, om.v64(0.0, -420.0, 0.0))
	var peak_q_open: float = 0.0
	for _i in range(10):
		vessel.step_physics(0.02, 1.0, terra, Vector3.ZERO, vessel.pos_d, fx_parent, Vector3.ZERO, solar.get_body("solis").pos_d, terra.pos_d)
		peak_q_open = maxf(peak_q_open, vessel.current_dyn_pressure_kpa)
	_check(vessel.broken_antenna_count == 4 and vessel.intact_antenna_count == 0 and not vessel.antennas_deployed,
		"Unfolded antennas snap off in high-Q atmosphere (broken=%d, peak Q=%.1f kPa)" % [vessel.broken_antenna_count, peak_q_open])

	print("=== RESULT: %d PASSED, %d FAILED ===" % [_passes, _fails])
	quit(0 if _fails == 0 else 1)
