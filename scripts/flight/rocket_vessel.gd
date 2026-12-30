class_name RocketVessel
extends Node3D

const KSPPhysics := preload("res://scripts/flight/ksp_physics.gd")
const OceanPhysics := preload("res://scripts/flight/ocean_physics.gd")
const AntennaRig := preload("res://scripts/flight/antenna_rig.gd")

## Full 6-DOF KSP-style Rocket Vessel simulation with:
##   - Blender 3D modular parts + real stage decoupling into tumbling DebrisStages
##   - Per-stage liquid & solid fuel consumption, realistic Thrust/Isp/mass flow
##   - Animated Landing Legs [G], Deployable Solar Panels [U], Inflating Parachute [P]
##   - 6 SAS autopilot modes (STAB, PRO, RETRO, RAD+, TARGET, AUTO-LAND!)
##   - Continuous Terrain Contact & Landing Leg Suspension + Safe Touchdown / Crash detection!

signal stage_fired(stage_num: int, summary: String)
signal landed_safely(body: CelestialBody, impact_speed: float)
signal vessel_crashed(body: CelestialBody, impact_speed: float)
signal status_message(msg: String)
signal ocean_splashed(world_pos: Vector3, radial_up: Vector3, impact_speed: float, hull_radius_m: float)

enum VesselState { LANDED, FLYING, CRASHED }
enum SASMode { OFF, STAB, PROGRADE, RETROGRADE, RADIAL_OUT, TARGET, AUTO_LAND, MANEUVER, NORMAL, ANTI_NORMAL }
enum ChuteState { STOWED, ARMED, SEMI_DEPLOYED, FULLY_DEPLOYED, CUT }

# 64-bit universal position & velocity in Solar System coordinates
var pos_d: PackedFloat64Array = OrbitalMath.v64(0.0, 0.0, 0.0)
var vel_d: PackedFloat64Array = OrbitalMath.v64(0.0, 0.0, 0.0)

var ship_basis: Basis = Basis.IDENTITY
var ang_vel: Vector3 = Vector3.ZERO # Local angular velocity (rad/s)

var state: VesselState = VesselState.LANDED
var landed_body: CelestialBody = null
var landed_local_dir: Vector3 = Vector3.UP # Unit normal on landed body
var is_splashed: bool = false

# Flight controls
var throttle: float = 0.0
var sas_enabled: bool = true
var sas_mode: SASMode = SASMode.STAB
var rcs_enabled: bool = false
var current_stage: int = 0
var max_stage: int = 0

# Instrument deployment states
var gear_deployed: bool = false
var gear_anim: float = 0.0 # 0=stowed, 1=deployed
var solar_deployed: bool = false
var solar_anim: float = 0.0
var antennas_deployed: bool = false
var antenna_anim: float = 0.0 # 0=folded/stowed, 1=unfolded/deployed
var chutes_deployed: bool = false
var chute_state: ChuteState = ChuteState.STOWED
var chute_inflate: float = 0.0

# Live telemetry computed each step
var total_mass: float = 1.0
var dry_mass: float = 1.0
var moment_of_inertia_pitch: float = 10.0
var moment_of_inertia_roll: float = 3.0
var cop_y: float = 0.0
var cop_com_margin: float = 0.0
var active_thrust_kn: float = 0.0
var max_available_thrust_kn: float = 0.0
var total_liquid_fuel: float = 0.0
var max_liquid_fuel: float = 0.0
var total_solid_fuel: float = 0.0
var max_solid_fuel: float = 0.0
var monopropellant: float = 0.0
var max_monopropellant: float = 0.0
var remaining_dv: float = 0.0
var current_atmo_density: float = 0.0
var current_atmo_pressure_atm: float = 0.0
var current_atmo_temp_k: float = 288.15
var current_speed_of_sound: float = 115.0
var current_atmo_layer: String = "VACUUM"
var current_atmo_layer_short: String = "VAC"
var current_altitude_asl: float = 0.0
var current_altitude_agl: float = 0.0
var current_g_force: float = 1.0
var reentry_heat: float = 0.0
var current_mach: float = 0.0
var current_dyn_pressure_kpa: float = 0.0
var current_aoa_deg: float = 0.0
var current_drag_mult: float = 0.5
var current_skin_temp_k: float = 288.0
var current_internal_temp_k: float = 288.0
var max_skin_temp_k: float = 2200.0
var current_blackbody_glow: float = 0.0
var active_isp_vac: float = 310.0
var orbit_vel: Vector3 = Vector3.ZERO
var surface_vel: Vector3 = Vector3.ZERO
var orbit_speed: float = 0.0
var surface_speed: float = 0.0

# KSP Crew Sustained G-Load state
var crew_g_accum: float = 0.0
var crew_g_load_frac: float = 0.0
var crew_g_warn: bool = false
var crew_g_loc: bool = false

# Electric Charge (EC) & Solar Flux / Eclipse system
var electric_charge: float = 200.0
var max_electric_charge: float = 200.0
var net_ec_rate: float = 0.0
var in_eclipse: bool = false
var last_solar_flux: float = 1.0

# Heat Shield Ablator thermal protection
var ablator_remaining: float = 0.0
var max_ablator: float = 0.0
var heat_shield_aligned: bool = false

var has_landing_legs: bool = false
var has_parachutes: bool = false
var has_solar_panels: bool = false
var has_science_dish: bool = false
var has_antennas: bool = false
var intact_antenna_count: int = 0
var broken_antenna_count: int = 0
var comm_signal_strength: float = 1.0
var comm_link_status: String = "LOCAL"
var comm_occluded: bool = false
var comm_range_m: float = AntennaRig.INTERNAL_POD_RANGE_M
var comm_distance_m: float = 0.0
var has_rcs: bool = false
var rcs_part_count: int = 0
var effective_rcs_power: float = 0.0
var rcs_puff_intensity: float = 0.0
var _prev_gear_dep: bool = false
var _prev_solar_dep: bool = false
var _prev_ant_dep: bool = false

# Live assembled part instances
var live_parts: Array[Dictionary] = []
var detached_debris: Array[Dictionary] = [] # { node, pos_d, vel_d, ang_vel, age }
var _compound_links: Array[Dictionary] = [] # { kind, donor_uid, receiver_uid, node }
var _aero_profile: Dictionary = {}

var vessel_root: Node3D
var aero_fx: AeroFX
var _model_cache: Dictionary = {}
var _bottom_y_no_legs: float = -1.0
var _bottom_y_with_legs: float = -1.0
var _top_y_hull: float = 1.0
var _com_y: float = 0.0
var _manual_input: Vector3 = Vector3.ZERO
var _rcs_trans_input: Vector3 = Vector3.ZERO
var _last_ctrl_cmd: Vector3 = Vector3.ZERO
var _last_launch_time: float = 0.0
var _ever_launched: bool = false
var _overheat_timer: float = 0.0
var _last_dom_id: String = ""
var _last_dom_epoch: int = -1
var _in_water: bool = false
var _splash_settle_timer: float = 0.0
var _splash_impact_speed: float = 0.0
var _water_bob_phase: float = 0.0
var ocean_time: float = 0.0
var hull_water_radius_m: float = 2.2
var water_submerged_frac: float = 0.0
var water_speed: float = 0.0
var current_wave_height: float = 0.0
var current_wave_normal: Vector3 = Vector3.UP
var splash_planet_pos: Vector3 = Vector3.ZERO
var splash_age: float = 99.0
var splash_amp: float = 0.0


func build_from_blueprint(blueprint: Dictionary) -> void:
	if vessel_root != null:
		vessel_root.queue_free()
	vessel_root = Node3D.new()
	vessel_root.name = "VesselPartsRoot"
	vessel_root.scale = Vector3.ONE * VESSEL_SCALE
	add_child(vessel_root)

	live_parts.clear()
	_compound_links.clear()
	max_stage = 0
	current_stage = 0
	gear_deployed = false
	gear_anim = 0.0
	solar_deployed = false
	solar_anim = 0.0
	antennas_deployed = false
	antenna_anim = 0.0
	_prev_gear_dep = false
	_prev_solar_dep = false
	_prev_ant_dep = false
	last_solar_flux = 1.0
	effective_rcs_power = 0.0
	intact_antenna_count = 0
	broken_antenna_count = 0
	comm_signal_strength = 1.0
	comm_link_status = "LOCAL"
	comm_occluded = false
	comm_range_m = AntennaRig.INTERNAL_POD_RANGE_M
	comm_distance_m = 0.0
	chutes_deployed = false
	chute_state = ChuteState.STOWED
	chute_inflate = 0.0
	rcs_enabled = false
	is_splashed = false
	_in_water = false
	_splash_settle_timer = 0.0
	water_submerged_frac = 0.0
	water_speed = 0.0
	splash_age = 99.0
	splash_amp = 0.0
	_overheat_timer = 0.0
	crew_g_accum = 0.0
	crew_g_load_frac = 0.0
	crew_g_warn = false
	crew_g_loc = false
	current_skin_temp_k = 288.0
	current_internal_temp_k = 288.0

	var bp_parts: Array = blueprint.get("parts", [])
	for entry in bp_parts:
		var ptype: String = entry.get("type", "")
		var def := PartCatalog.get_part(ptype)
		if def.is_empty():
			continue
		var pnode := Node3D.new()
		pnode.name = "Part_%d_%s" % [int(entry.get("uid", 0)), ptype]
		var pos_arr: Array = entry.get("pos", [0, 0, 0])
		var lpos := Vector3(float(pos_arr[0]), float(pos_arr[1]), float(pos_arr[2]))
		var ry: float = float(entry.get("rot_y", 0.0))
		var rot_arr: Array = entry.get("rot", [0.0, ry, 0.0])
		var rvec := Vector3(float(rot_arr[0]), float(rot_arr[1]), float(rot_arr[2]))
		pnode.position = lpos
		pnode.rotation = rvec
		vessel_root.add_child(pnode)

		var model := _instantiate_glb(def["model"])
		if model != null:
			pnode.add_child(model)
			PartCatalog.apply_part_variant(model, str(entry.get("variant", "default")))
			HullDetail.apply(model)
			HullDetail.dress(model, str(entry["type"]), def)

		# Render custom Procedural Payload Fairing Shell if built on this Fairing Base!
		var fairing_node: Node3D = null
		if ptype == "fairing_base" and bool(entry.get("fairing_built", false)):
			var fh: float = float(entry.get("fairing_height", 4.2))
			var fr: float = float(entry.get("fairing_radius", 1.05))
			var ft: float = float(entry.get("fairing_taper", 0.42))
			fairing_node = PartCatalog.build_fairing_shell(float(def.get("radius", 0.94)), fr, fh, ft, false)
			pnode.add_child(fairing_node)

		var fx: ExhaustFX = null
		var role: String = def.get("part_role", "")
		if role == "liquid_engine" or role == "srb":
			fx = ExhaustFX.new()
			fx.setup(float(def.get("plume_scale", 1.0)), role == "srb")
			fx.position = def.get("nozzle_offset", Vector3(0.0, -0.6, 0.0))
			pnode.add_child(fx)

		var leg_strut: Node3D = null
		if role == "landing_leg" and model != null:
			var found := model.find_child("LegStrut", true, false)
			if found is Node3D:
				leg_strut = found
				leg_strut.rotation_degrees.z = 152.0 # Folded flush vertical against fuel tank!

		var solar_wing: Node3D = null
		if role == "solar_panel" and model != null:
			var found_sw := model.find_child("SolarWing", true, false)
			if found_sw is Node3D:
				solar_wing = found_sw
				solar_wing.scale.x = 0.06 # Folded inside housing for launch!

		var antenna_rig: Dictionary = {}
		if bool(def.get("is_antenna", false)) and model != null:
			antenna_rig = AntennaRig.bind_antenna_rig(model, str(def.get("antenna_anim_kind", "")))
			if bool(antenna_rig.get("valid", false)):
				AntennaRig.apply_pose(antenna_rig, 0.0, false) # Cleanly folded/stowed on launchpad!

		var chute_canopy: Node3D = null
		if role == "parachute":
			chute_canopy = _instantiate_glb("res://assets/models/parts/part_parachute_canopy.glb")
			if chute_canopy != null:
				chute_canopy.position = Vector3(0.0, 0.22, 0.0)
				chute_canopy.scale = Vector3(0.01, 0.01, 0.01)
				chute_canopy.visible = false
				pnode.add_child(chute_canopy)

		# Cold-gas 4-way RCS thruster puff jets on RV-105 RCS Thruster Blocks!
		var rcs_puff_root: Node3D = null
		var rcs_puff_mat: StandardMaterial3D = null
		if ptype == "rcs_block":
			var rcs_pair := _build_rcs_puff_rig()
			rcs_puff_root = rcs_pair[0]
			rcs_puff_mat = rcs_pair[1]
			pnode.add_child(rcs_puff_root)

		# If this stack decoupler sits directly beneath an upper-stage liquid engine or heat shield, attach a 2K PBR jettisonable interstage shroud!
		if role == "decoupler":
			var d_hh: float = float(def.get("height", 0.36)) * 0.5
			var top_pt := lpos + Vector3(0.0, d_hh, 0.0)
			var low_top_r: float = float(def.get("top_radius", def.get("radius", 0.625)))
			for up_e in bp_parts:
				var udef := PartCatalog.get_part(up_e.get("type", ""))
				var urole: String = str(udef.get("part_role", ""))
				if (urole == "liquid_engine" or urole == "heat_shield") and bool(up_e.get("shroud_enabled", true)):
					var upa: Array = up_e.get("pos", [0, 0, 0])
					var upos := Vector3(float(upa[0]), float(upa[1]), float(upa[2]))
					var uhh: float = float(udef.get("height", 1.0)) * 0.5
					if absf(upos.x - top_pt.x) < 0.16 and absf(upos.z - top_pt.z) < 0.16 and absf((upos.y - uhh) - top_pt.y) < 0.16:
						var top_r: float = float(udef.get("top_radius", udef.get("radius", 0.625)))
						if urole == "heat_shield":
							top_r = maxf(top_r, float(udef.get("radius", top_r)))
						var sh_h: float = float(udef.get("height", 1.0)) * (0.96 if urole == "heat_shield" else 1.0)
						var sh_nd := PartCatalog.build_interstage_shroud(top_r, low_top_r, sh_h, str(up_e.get("variant", "default")), urole == "heat_shield")
						sh_nd.position.y = d_hh + uhh
						pnode.add_child(sh_nd)
						break

		var nozzle_glow_mat: StandardMaterial3D = null
		if role == "liquid_engine" and model != null:
			# Attach subtle radiative blackbody glow mesh inside nozzle throat (heats cherry-red -> orange while firing!)
			var g_mi := MeshInstance3D.new()
			var g_cm := CylinderMesh.new()
			var nr: float = float(def.get("radius", 0.625)) * 0.52
			g_cm.top_radius = nr * 0.65; g_cm.bottom_radius = nr * 1.08
			g_cm.height = float(def.get("height", 1.2)) * 0.55
			g_cm.radial_segments = 18; g_cm.cap_top = false; g_cm.cap_bottom = false
			g_mi.mesh = g_cm
			g_mi.position.y = -float(def.get("height", 1.2)) * 0.16
			nozzle_glow_mat = StandardMaterial3D.new()
			nozzle_glow_mat.albedo_color = Color(0.18, 0.06, 0.03, 0.0)
			nozzle_glow_mat.emission_enabled = true
			nozzle_glow_mat.emission = Color(1.0, 0.28, 0.04)
			nozzle_glow_mat.emission_energy_multiplier = 0.0
			nozzle_glow_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			nozzle_glow_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
			nozzle_glow_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
			g_mi.material_override = nozzle_glow_mat
			model.add_child(g_mi)

		var stg: int = int(entry.get("stage", 0))
		if def.get("stageable", false):
			max_stage = maxi(max_stage, stg)

		var fpct: float = clampf(float(entry.get("fuel_pct", 1.0)), 0.0, 1.0)
		var tlim: float = clampf(float(entry.get("thrust_limit", 1.0)), 0.0, 1.0)
		var max_f: float = float(def.get("fuel_mass", 0.0))

		live_parts.append({
			"uid": int(entry.get("uid", 0)),
			"parent_uid": int(entry.get("parent_uid", -1)),
			"type": ptype,
			"def": def,
			"node": pnode,
			"model": model,
			"local_pos": lpos,
			"rot_y": ry,
			"stage": stg,
			"fuel": max_f * fpct,
			"max_fuel": max_f,
			"fuel_locked": false,
			"thrust_limit": tlim,
			"gimbal_locked": false,
			"gimbal_limit": 1.0,
			"torque_enabled": true,
			"torque_limit": 1.0,
			"rcs_part_enabled": true,
			"rcs_thrust_limit": 1.0,
			"part_deployed": false,
			"part_anim": 0.0,
			"chute_min_pressure": KSPPhysics.CHUTE_MIN_PRESSURE_ATM,
			"chute_deploy_alt": KSPPhysics.CHUTE_FULL_DEPLOY_AGL,
			"cur_thrust_kn": 0.0,
			"cur_isp": float(def.get("isp_vac", 0.0)),
			"fairing_built": bool(entry.get("fairing_built", false)),
			"fairing_jettisoned": false,
			"fairing_node": fairing_node,
			"active": false,
			"decoupled": false,
			"is_radial_booster": false,
			"nozzle_heat": 0.0,
			"nozzle_glow_mat": nozzle_glow_mat,
			"exhaust_fx": fx,
			"leg_strut": leg_strut,
			"solar_wing": solar_wing,
			"antenna_rig": antenna_rig,
			"antenna_broken": false,
			"chute_canopy": chute_canopy,
			"rcs_puff_root": rcs_puff_root,
			"rcs_puff_mat": rcs_puff_mat,
		})

	# Flag every part attached under a radial decoupler (enables authentic KSP Asparagus side-booster-first drain!)
	_tag_radial_boosters()

	# Render saved EAS-4 Strut Connectors & FTX-2 Fuel Ducts and bind Fuel Duct donor/receiver UIDs!
	for lk in blueprint.get("links", []):
		var sa: Array = lk.get("start", [0, 0, 0])
		var ea: Array = lk.get("end", [0, 0, 0])
		var p0 := Vector3(float(sa[0]), float(sa[1]), float(sa[2]))
		var p1 := Vector3(float(ea[0]), float(ea[1]), float(ea[2]))
		var kind_s: String = str(lk.get("kind", "strut"))
		var lk_node := PartCatalog.build_compound_link_mesh(p0, p1, kind_s == "fuel")
		vessel_root.add_child(lk_node)
		_compound_links.append({
			"kind": kind_s,
			"donor_uid": _find_nearest_part_uid(p0),
			"receiver_uid": _find_nearest_part_uid(p1),
			"node": lk_node,
		})

	# Complete Air-Resistance & Wind-Friction Heating FX (Mach Vapor Cone + Dual-Layer Plasma Fire + Wind Streaks + Sparks!)
	aero_fx = AeroFX.new()
	aero_fx.setup()
	aero_fx.visible = false
	vessel_root.add_child(aero_fx)

	_recompute_mass_and_bounds(true)
	_init_resource_pools()


func _instantiate_glb(path: String) -> Node3D:
	if not _model_cache.has(path):
		if not ResourceLoader.exists(path):
			return null
		_model_cache[path] = load(path)
	var sc = _model_cache[path]
	return sc.instantiate() as Node3D if (sc is PackedScene) else null


static var _rcs_plume_tex: ImageTexture = null


static func _get_rcs_plume_texture() -> ImageTexture:
	if _rcs_plume_tex != null:
		return _rcs_plume_tex
	var w := 16
	var h := 64
	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	for y in range(h):
		# v = 0 at nozzle tip (bright dense mist), v = 1 at outer plume tail (softly feathers to 0.0!)
		var v := float(y) / float(h - 1)
		var fade_tip := smoothstep(0.0, 0.14, v)
		var fade_tail := pow(clampf(1.0 - v, 0.0, 1.0), 1.9)
		var a := fade_tip * fade_tail
		for x in range(w):
			img.set_pixel(x, y, Color(0.86, 0.96, 1.0, a))
	_rcs_plume_tex = ImageTexture.create_from_image(img)
	return _rcs_plume_tex


func _build_rcs_puff_rig() -> Array:
	var root := Node3D.new()
	root.name = "RCSPuffRig"
	root.visible = false
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.albedo_texture = _get_rcs_plume_texture()
	mat.albedo_color = Color(0.74, 0.92, 1.0, 0.42)
	var cone := CylinderMesh.new()
	cone.top_radius = 0.012
	cone.bottom_radius = 0.095
	cone.height = 0.48
	cone.radial_segments = 14
	cone.cap_top = false
	cone.cap_bottom = false
	# 4-way RV-105 delicate feathered cold-gas nitrogen jets (+Y, -Y, +Z, -Z around outboard nozzle)
	var dirs := [
		[Vector3(0.14, 0.28, 0.0), Vector3(PI, 0.0, 0.0)],
		[Vector3(0.14, -0.28, 0.0), Vector3(0.0, 0.0, 0.0)],
		[Vector3(0.14, 0.0, 0.28), Vector3(-PI * 0.5, 0.0, 0.0)],
		[Vector3(0.14, 0.0, -0.28), Vector3(PI * 0.5, 0.0, 0.0)],
	]
	for d in dirs:
		var mi := MeshInstance3D.new()
		mi.mesh = cone
		mi.position = d[0]
		mi.rotation = d[1]
		mi.material_override = mat
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		root.add_child(mi)
	return [root, mat]


func _tag_radial_boosters() -> void:
	var uid_map: Dictionary = {}
	for p in live_parts:
		uid_map[int(p["uid"])] = p
	for p in live_parts:
		var cur: Dictionary = p
		var guard: int = 0
		var under_rdec: bool = false
		while not cur.is_empty() and guard < 16:
			guard += 1
			var role_c: String = str(cur["def"].get("part_role", ""))
			if role_c == "radial_decoupler" and cur.get("type", "") != "launch_clamp":
				under_rdec = true
				break
			var puid: int = int(cur.get("parent_uid", -1))
			cur = uid_map.get(puid, {})
		p["is_radial_booster"] = under_rdec


func _find_nearest_part_uid(pos: Vector3) -> int:
	var best_uid: int = -1
	var best_d2: float = INF
	for p in live_parts:
		var d2: float = pos.distance_squared_to(p["local_pos"])
		if d2 < best_d2:
			best_d2 = d2
			best_uid = int(p["uid"])
	return best_uid


func _prune_detached_links() -> void:
	var attached_uids: Dictionary = {}
	for p in live_parts:
		if not p["decoupled"]:
			attached_uids[int(p["uid"])] = true
	var kept: Array[Dictionary] = []
	for lk in _compound_links:
		var du: int = int(lk.get("donor_uid", -1))
		var ru: int = int(lk.get("receiver_uid", -1))
		if (du >= 0 and not attached_uids.has(du)) or (ru >= 0 and not attached_uids.has(ru)):
			var nd = lk.get("node")
			if is_instance_valid(nd):
				nd.queue_free()
		else:
			kept.append(lk)
	_compound_links = kept


## Recalculates Center of Mass, Moment of Inertia, CoP, Nose Streamlining, mass & touchdown bounds!
func _recompute_mass_and_bounds(recenter_parts: bool = false) -> void:
	var m_tot: float = 0.0
	var m_dry: float = 0.0
	var liq: float = 0.0
	var liq_max: float = 0.0
	var sol: float = 0.0
	var sol_max: float = 0.0
	var weighted_y: float = 0.0
	var min_y_no_leg: float = INF
	var min_y_leg: float = INF
	var max_y: float = -INF
	var core_r: float = 0.625
	var max_r: float = 0.625

	has_landing_legs = false
	has_parachutes = false
	has_solar_panels = false
	has_science_dish = false
	has_antennas = false
	intact_antenna_count = 0
	broken_antenna_count = 0
	has_rcs = false
	rcs_part_count = 0
	effective_rcs_power = 0.0

	for p in live_parts:
		if p["decoupled"]:
			continue
		var def: Dictionary = p["def"]
		var pm: float = float(def["dry_mass"]) + float(p["fuel"])
		m_tot += pm
		m_dry += float(def["dry_mass"])
		var py: float = p["local_pos"].y
		weighted_y += py * pm

		var ft: String = def.get("fuel_type", "none")
		if ft == "liquid":
			liq += float(p["fuel"])
			liq_max += float(p["max_fuel"])
		elif ft == "solid":
			sol += float(p["fuel"])
			sol_max += float(p["max_fuel"])

		var role: String = def.get("part_role", "")
		if p["type"] == "rcs_block":
			has_rcs = true
			rcs_part_count += 1
			if bool(p.get("rcs_part_enabled", true)):
				effective_rcs_power += clampf(float(p.get("rcs_thrust_limit", 1.0)), 0.0, 1.0)
		if role == "landing_leg":
			has_landing_legs = true
			min_y_leg = minf(min_y_leg, py - 1.36) # Deployed footpad tip reaches 1.36m below mount!
		elif p["type"] != "launch_clamp":
			var half_h: float = float(def.get("height", 1.0)) * 0.5
			min_y_no_leg = minf(min_y_no_leg, py - half_h)
			min_y_leg = minf(min_y_leg, py - half_h)
			max_y = maxf(max_y, py + half_h)
			var pr: float = float(def.get("radius", 0.625))
			var lp: Vector3 = p["local_pos"]
			var rad_xz: float = sqrt(lp.x * lp.x + lp.z * lp.z)
			if rad_xz < 0.25:
				core_r = maxf(core_r, pr)
			max_r = maxf(max_r, rad_xz + pr)

		if role == "parachute":
			has_parachutes = true
		elif role == "solar_panel":
			has_solar_panels = true
		elif role == "science_dish":
			has_science_dish = true
		if bool(def.get("is_antenna", false)):
			has_antennas = true
			if bool(p.get("antenna_broken", false)):
				broken_antenna_count += 1
			else:
				intact_antenna_count += 1

	total_mass = maxf(m_tot, 0.2)
	dry_mass = maxf(m_dry, 0.2)
	total_liquid_fuel = liq
	max_liquid_fuel = liq_max
	total_solid_fuel = sol
	max_solid_fuel = sol_max

	var new_com: float = weighted_y / total_mass
	if recenter_parts:
		_com_y = new_com
		for p in live_parts:
			if not p["decoupled"]:
				p["local_pos"].y -= new_com
				p["node"].position = p["local_pos"]
		for lk in _compound_links:
			var lnd = lk.get("node")
			if is_instance_valid(lnd):
				lnd.position.y -= new_com
		min_y_no_leg -= new_com
		min_y_leg -= new_com
		max_y -= new_com
		_com_y = 0.0
	else:
		_com_y = new_com

	_bottom_y_no_legs = min_y_no_leg if min_y_no_leg < INF else -1.0
	_bottom_y_with_legs = min_y_leg if min_y_leg < INF else _bottom_y_no_legs
	_top_y_hull = max_y if max_y > -INF else 1.0
	hull_water_radius_m = clampf(max_r * VESSEL_SCALE, 1.35, 8.5)

	# Second pass: compute true rigid-body Moment of Inertia (I_pitch, I_roll),
	# Center of Pressure (CoP), Lifting Surfaces, and Nose Cone / Fairing streamlining!
	var i_pitch: float = 0.0
	var i_roll: float = 0.0
	var axial_cd: float = 0.22
	var broadside_cd: float = 0.45
	var fin_lift_power: float = 0.0
	var fin_cop_num: float = 0.0
	var body_cop_num: float = 0.0
	var body_cop_den: float = 0.0
	var has_cap_bot: bool = false
	var nose_streamline_bonus: float = 0.0
	var top_part_y: float = -INF
	var top_part_type: String = ""
	var top_part_def: Dictionary = {}
	var has_fairing_shell: bool = false

	for p in live_parts:
		if p["decoupled"] or p["type"] == "launch_clamp":
			continue
		var def: Dictionary = p["def"]
		var pm: float = maxf(float(def["dry_mass"]) + float(p["fuel"]), 0.02)
		var lp: Vector3 = p["local_pos"]
		var dy: float = lp.y - _com_y
		var r_xz2: float = lp.x * lp.x + lp.z * lp.z
		var pr: float = float(def.get("radius", 0.5))
		var ph: float = float(def.get("height", 1.0))
		i_pitch += pm * (dy * dy + 0.5 * r_xz2 + (pr * pr * 0.25 + ph * ph / 12.0))
		i_roll += pm * (r_xz2 + 0.5 * pr * pr)

		var raw_cd: float = float(def.get("drag_coeff", 0.15))
		if raw_cd < 0.0:
			# Nose cones reduce axial tip drag!
			nose_streamline_bonus += absf(raw_cd)
		else:
			axial_cd += raw_cd
		var side_area: float = maxf(pr * ph * 0.65, 0.08)
		broadside_cd += side_area

		var lpow: float = float(def.get("lift_power", 0.0))
		if lpow > 0.01:
			fin_lift_power += lpow
			fin_cop_num += lp.y * lpow
		body_cop_num += lp.y * side_area
		body_cop_den += side_area

		var role: String = def.get("part_role", "")
		if role == "heat_shield" or def.get("is_pod", false):
			has_cap_bot = true
		if p["type"] == "fairing_base" and bool(p.get("fairing_built", false)):
			has_fairing_shell = true

		# Track top-most central column part to evaluate blunt vs streamlined tip!
		if r_xz2 < 0.16 and (lp.y + ph * 0.5) > top_part_y:
			top_part_y = lp.y + ph * 0.5
			top_part_type = str(p["type"])
			top_part_def = def

	moment_of_inertia_pitch = maxf(i_pitch, 0.85)
	moment_of_inertia_roll = maxf(i_roll, 0.35)

	var fin_cop_y: float = (fin_cop_num / fin_lift_power) if fin_lift_power > 0.01 else _com_y
	var body_cop_y: float = (body_cop_num / body_cop_den) if body_cop_den > 0.01 else _com_y
	var total_aero_w: float = fin_lift_power * 2.5 + maxf(body_cop_den, 0.1)
	cop_y = (fin_cop_y * fin_lift_power * 2.5 + body_cop_y * maxf(body_cop_den, 0.1)) / maxf(total_aero_w, 0.01)
	cop_com_margin = _com_y - cop_y # Positive = CoP behind CoM (aerodynamically stable dart!)

	# Evaluate Nose Cone / Parachute / Pod / Fairing streamlining factor (blunt open cylinder = 1.65x, sleek ogive = 0.52x!)
	var tip_factor: float = 1.0
	if top_part_type in ["nose_cone", "nose_cone_heavy"] or has_fairing_shell:
		tip_factor = 0.55
	elif top_part_type in ["parachute", "command_pod", "command_pod_heavy", "cupola_module"]:
		tip_factor = 0.78
	elif top_part_type.begins_with("fuel_tank") or top_part_def.get("part_role", "") == "decoupler" or top_part_type == "probe_core":
		tip_factor = 1.62 # Flat exposed cylinder top pays KSP DRAG_TIP blunt penalty!
	# Additional nose cones on side boosters further streamline total tip drag
	tip_factor = clampf(tip_factor - nose_streamline_bonus * 0.28, 0.44, 1.85)

	_aero_profile = {
		"axial_cd": maxf(axial_cd, 0.22),
		"broadside_cd": maxf(broadside_cd, 0.45),
		"nose_tip_factor": tip_factor,
		"fin_lift_power": fin_lift_power,
		"fin_cop_y": fin_cop_y,
		"body_cop_y": body_cop_y,
		"com_y": _com_y,
		"has_capsule_bottom": has_cap_bot,
		"chute_drag_area": 0.0,
		"total_mass": total_mass,
		"i_pitch": moment_of_inertia_pitch,
	}

	if aero_fx != null and max_y > -INF:
		aero_fx.fit_to_vessel(core_r, max_r, max_y, _bottom_y_no_legs)


func get_lowest_local_y() -> float:
	if has_landing_legs and gear_anim > 0.55:
		return _bottom_y_with_legs * VESSEL_SCALE
	return _bottom_y_no_legs * VESSEL_SCALE


const VESSEL_SCALE: float = 2.65 # True Saturn-V / Falcon-Heavy megascale matching the VAB Hangar's enormous rocket presence!
const LAUNCHPAD_DECK_Y: float = 3.84 # Elevated battered concrete launch table height in env_launchpad.glb
const LAUNCHPAD_APRON_Y: float = 0.06


## Returns elevated concrete launchpad deck height above Terra terrain at unit direction `u`.
## Only active inside the 29m LC-39A concrete pad on Terra; 0.0 everywhere else in the universe!
static func launchpad_deck_offset(body: CelestialBody, unit_dir: Vector3) -> float:
	if body == null or body.id != "terra":
		return 0.0
	var d := unit_dir.dot(CelestialBody.LAUNCHPAD_NORMAL)
	# Central elevated concrete launch pedestal (R <= 9.6m on Terra R=12000m -> cos(9.6/12000) = 0.99999968)
	if d > 0.99999968:
		return LAUNCHPAD_DECK_Y
	if d > 0.9999970:
		return LAUNCHPAD_APRON_Y
	return 0.0


## Places the rocket standing upright on Terra's Launch Pad deck!
func place_on_launchpad(terra: CelestialBody) -> void:
	state = VesselState.LANDED
	landed_body = terra
	landed_local_dir = CelestialBody.LAUNCHPAD_NORMAL
	is_splashed = false
	_in_water = false
	_splash_settle_timer = 0.0
	_ever_launched = false
	throttle = 0.0
	ang_vel = Vector3.ZERO
	ship_basis = Basis.IDENTITY # +Y straight up matching Terra's North Pole Launchpad!

	var pad_surf_r: float = terra.get_surface_radius(landed_local_dir) + LAUNCHPAD_DECK_Y
	var bottom_clearance: float = -get_lowest_local_y()
	var r_vec := landed_local_dir * (pad_surf_r + bottom_clearance)
	pos_d = OrbitalMath.add64(terra.pos_d, OrbitalMath.v64(r_vec.x, r_vec.y, r_vec.z))
	vel_d = terra.vel_d.duplicate()


## Fires the next KSP Stage (Spacebar)! Activates engines/SRBs, triggers decouplers, deploys chutes.
func fire_next_stage(debris_parent: Node3D, origin_d: PackedFloat64Array) -> void:
	if state == VesselState.CRASHED:
		return

	# Find the lowest stage number >= current_stage that still has un-activated stageable parts
	var target_stage: int = -1
	for p in live_parts:
		if p["decoupled"] or p["active"]:
			continue
		if p["def"].get("stageable", false):
			var st: int = int(p["stage"])
			if st >= current_stage:
				if target_stage == -1 or st < target_stage:
					target_stage = st

	if target_stage == -1:
		emit_signal("status_message", "All stages already activated!")
		return

	var activated_names: Array[String] = []
	var decoupler_cut_y: float = -INF
	var did_decouple: bool = false
	var radial_dec_uids: Array[int] = []
	var did_chute: bool = false
	var did_engine: bool = false

	for p in live_parts:
		if p["decoupled"] or p["active"]:
			continue
		if p["def"].get("stageable", false) and int(p["stage"]) == target_stage:
			var role: String = p["def"].get("part_role", "")
			if role == "decoupler":
				p["active"] = true
				did_decouple = true
				decoupler_cut_y = maxf(decoupler_cut_y, p["local_pos"].y)
				if not activated_names.has("Decoupler"):
					activated_names.append("Decoupler")
			elif role == "radial_decoupler":
				p["active"] = true
				radial_dec_uids.append(int(p["uid"]))
				if not activated_names.has("Radial Decoupler"):
					activated_names.append("Radial Decoupler")
			elif role == "parachute":
				# KSP ModuleParachute: armable even in vacuum/orbit! Auto-opens SEMI -> FULL when safe!
				p["active"] = true
				did_chute = true
				if chute_state == ChuteState.STOWED or chute_state == ChuteState.CUT:
					chute_state = ChuteState.ARMED
				if not activated_names.has("Parachute"):
					activated_names.append("Parachute")
			else:
				p["active"] = true
				did_engine = true
				var sn: String = p["def"]["short_name"]
				if not activated_names.has(sn):
					activated_names.append(sn)

	# Physically separate radial booster cores attached to fired Radial Decouplers!
	if radial_dec_uids.size() > 0:
		_detach_radial_boosters(radial_dec_uids, debris_parent, origin_d)
		_prune_detached_links()
		SoundManager.play_sfx("stage", -3.0, 1.05)

	# Physically separate everything at or below the stack decoupler into a tumbling DebrisStage!
	if did_decouple:
		_detach_lower_stage(decoupler_cut_y + 0.05, debris_parent, origin_d)
		_prune_detached_links()
		SoundManager.play_sfx("stage", -3.0, 0.92)

	if did_chute:
		_step_parachute_state(current_atmo_density / 1.225, surface_speed)
		if chute_state == ChuteState.ARMED:
			emit_signal("status_message", "Parachutes ARMED! Will auto-deploy in safe atmosphere.")
		else:
			SoundManager.play_sfx("chute", -4.0)

	if did_engine:
		SoundManager.play_sfx("stage", -5.0, 1.15)
		if throttle < 0.05 and state == VesselState.LANDED:
			throttle = 1.0 # Helpful KSP-friendly liftoff throttle boost when staging on pad!

	current_stage = target_stage + 1
	var summary := "Stage %d: %s" % [target_stage, ", ".join(activated_names)]
	emit_signal("stage_fired", target_stage, summary)


func _detach_radial_boosters(rdec_uids: Array[int], debris_parent: Node3D, origin_d: PackedFloat64Array) -> void:
	# Collect full subtree of parts parented under each radial decoupler
	var uid_to_part: Dictionary = {}
	for p in live_parts:
		uid_to_part[int(p["uid"])] = p

	for ruid in rdec_uids:
		var subtree: Array[Dictionary] = []
		for p in live_parts:
			if p["decoupled"]:
				continue
			var cur: Dictionary = p
			var guard: int = 0
			while not cur.is_empty() and guard < 16:
				guard += 1
				if int(cur["uid"]) == ruid:
					subtree.append(p)
					break
				var pu: int = int(cur.get("parent_uid", -1))
				cur = uid_to_part.get(pu, {})

		if subtree.is_empty():
			continue
		var droot := Node3D.new()
		droot.name = "DetachedSideBooster_%d" % ruid
		droot.position = OrbitalMath.to_vec3(OrbitalMath.sub64(pos_d, origin_d))
		droot.basis = ship_basis
		debris_parent.add_child(droot)
		# Child scale holder preserves exact VESSEL_SCALE even while _step_debris orthonormalizes droot.basis!
		var dscale := Node3D.new()
		dscale.scale = Vector3.ONE * VESSEL_SCALE
		droot.add_child(dscale)

		var mean_local := Vector3.ZERO
		for sp in subtree:
			sp["decoupled"] = true
			sp["active"] = false
			if sp["exhaust_fx"] != null:
				sp["exhaust_fx"].update_exhaust(0.0, 0.0)
			mean_local += sp["local_pos"]
			var pn: Node3D = sp["node"]
			vessel_root.remove_child(pn)
			dscale.add_child(pn)
		mean_local /= float(subtree.size())
		var radial_out := Vector3(mean_local.x, -0.25, mean_local.z).normalized()
		var push_world := (ship_basis * radial_out) * 5.2
		detached_debris.append({
			"node": droot,
			"pos_d": pos_d.duplicate(),
			"vel_d": OrbitalMath.add64(vel_d, OrbitalMath.v64(push_world.x, push_world.y, push_world.z)),
			"ang_vel": Vector3(radial_out.z * 0.55, 0.1, -radial_out.x * 0.55),
			"age": 0.0,
		})

	var old_com: float = _com_y
	_recompute_mass_and_bounds(true)
	var shift_w := ship_basis.y * (_com_y - old_com)
	pos_d = OrbitalMath.add64(pos_d, OrbitalMath.v64(shift_w.x, shift_w.y, shift_w.z))


func _detach_lower_stage(cut_y: float, debris_parent: Node3D, origin_d: PackedFloat64Array) -> void:
	var debris_root := Node3D.new()
	debris_root.name = "DetachedStageDebris"
	debris_root.position = OrbitalMath.to_vec3(OrbitalMath.sub64(pos_d, origin_d))
	debris_root.basis = ship_basis
	debris_parent.add_child(debris_root)
	var debris_scale := Node3D.new()
	debris_scale.scale = Vector3.ONE * VESSEL_SCALE
	debris_root.add_child(debris_scale)

	var moved_any: bool = false
	for p in live_parts:
		if p["decoupled"]:
			continue
		if p["local_pos"].y <= cut_y and not p["def"].get("is_pod", false):
			p["decoupled"] = true
			p["active"] = false
			if p["exhaust_fx"] != null:
				p["exhaust_fx"].update_exhaust(0.0, 0.0)
			var pnode: Node3D = p["node"]
			vessel_root.remove_child(pnode)
			debris_scale.add_child(pnode)
			moved_any = true

	if moved_any:
		# Give detached booster backward separation impulse (-ship_up) + slight tumble
		var sep_v := -ship_basis.y * 4.5
		detached_debris.append({
			"node": debris_root,
			"pos_d": pos_d.duplicate(),
			"vel_d": OrbitalMath.add64(vel_d, OrbitalMath.v64(sep_v.x, sep_v.y, sep_v.z)),
			"ang_vel": Vector3(0.35, 0.12, -0.28),
			"age": 0.0,
		})
		# Slight forward kick to upper stage
		var kick := ship_basis.y * 1.4
		vel_d = OrbitalMath.add64(vel_d, OrbitalMath.v64(kick.x, kick.y, kick.z))
		# Recenter COM smoothly without shifting world position visibly
		var old_com: float = _com_y
		_recompute_mass_and_bounds(true)
		var shift_world := ship_basis.y * (_com_y - old_com)
		pos_d = OrbitalMath.add64(pos_d, OrbitalMath.v64(shift_world.x, shift_world.y, shift_world.z))
	else:
		debris_root.queue_free()


func toggle_gear() -> void:
	if not has_landing_legs:
		emit_signal("status_message", "No Landing Legs installed on this rocket!")
		return
	gear_deployed = not gear_deployed
	_prev_gear_dep = gear_deployed
	for p in live_parts:
		if not p["decoupled"] and p["def"].get("part_role", "") == "landing_leg":
			p["part_deployed"] = gear_deployed
	SoundManager.play_sfx("gear", -6.0, 1.05 if gear_deployed else 0.85)
	emit_signal("status_message", "Landing Legs: " + ("DEPLOYING" if gear_deployed else "RETRACTING"))


func toggle_solar() -> void:
	if not has_solar_panels:
		return
	solar_deployed = not solar_deployed
	_prev_solar_dep = solar_deployed
	for p in live_parts:
		if not p["decoupled"] and p["def"].get("part_role", "") == "solar_panel":
			p["part_deployed"] = solar_deployed
	SoundManager.play_sfx("gear", -8.0, 1.35)
	emit_signal("status_message", "Solar Arrays: " + ("EXTENDED" if solar_deployed else "RETRACTED"))


func toggle_antennas() -> void:
	if not has_antennas:
		emit_signal("status_message", "No Deployable Antennas installed on this rocket!")
		return
	if intact_antenna_count <= 0:
		antennas_deployed = false
		_prev_ant_dep = false
		emit_signal("status_message", "All deployable antennas snapped off! Return to VAB to repair.")
		return
	antennas_deployed = not antennas_deployed
	_prev_ant_dep = antennas_deployed
	for p in live_parts:
		if not p["decoupled"] and bool(p["def"].get("is_antenna", false)) and not bool(p.get("antenna_broken", false)):
			p["part_deployed"] = antennas_deployed
	SoundManager.play_sfx("gear", -7.5, 1.32 if antennas_deployed else 0.88)
	emit_signal("status_message", "Antennas: " + ("UNFOLDING [C]" if antennas_deployed else "FOLDING [C]"))


func get_best_science_multiplier() -> float:
	var best: float = 1.0
	for p in live_parts:
		if p["decoupled"]:
			continue
		var def: Dictionary = p["def"]
		var bonus: float = float(def.get("science_bonus", 1.0))
		if bonus <= 1.0:
			continue
		if bool(def.get("is_antenna", false)):
			if not bool(p.get("antenna_broken", false)) and (bool(p.get("part_deployed", false)) or float(p.get("part_anim", 0.0)) > 0.45):
				best = maxf(best, bonus)
		else:
			best = maxf(best, bonus)
	return best


func consume_transmission_ec(amount: float) -> bool:
	if electric_charge < amount * 0.5:
		return false
	electric_charge = maxf(0.0, electric_charge - amount)
	return true


func deploy_parachutes() -> void:
	if not has_parachutes:
		emit_signal("status_message", "No Parachute installed on this rocket!")
		return
	if chute_state == ChuteState.SEMI_DEPLOYED or chute_state == ChuteState.FULLY_DEPLOYED:
		return
	if chute_state == ChuteState.ARMED:
		emit_signal("status_message", "Parachutes already ARMED (waiting for safe air / < 290 m/s).")
		return
	chute_state = ChuteState.ARMED
	for p in live_parts:
		if not p["decoupled"] and p["def"].get("part_role") == "parachute":
			p["active"] = true
	var prev_state := chute_state
	_step_parachute_state(current_atmo_density / 1.225, surface_speed)
	if chute_state == prev_state:
		emit_signal("status_message", "Parachutes ARMED! Auto-opens in safe atmosphere (drogue -> full @ 750m).")


func _step_parachute_state(atmo_atm: float, air_speed: float) -> void:
	if not has_parachutes:
		chute_state = ChuteState.STOWED
		chutes_deployed = false
		return
	# Read live tweaked KSP ModuleParachute pressure & altitude triggers across active chutes!
	var min_p_req: float = KSPPhysics.CHUTE_MIN_PRESSURE_ATM
	var full_alt_req: float = KSPPhysics.CHUTE_FULL_DEPLOY_AGL
	var found_chute_cfg: bool = false
	for p in live_parts:
		if not p["decoupled"] and p["def"].get("part_role", "") == "parachute":
			if not found_chute_cfg or bool(p["active"]):
				min_p_req = float(p.get("chute_min_pressure", KSPPhysics.CHUTE_MIN_PRESSURE_ATM))
				full_alt_req = float(p.get("chute_deploy_alt", KSPPhysics.CHUTE_FULL_DEPLOY_AGL))
				found_chute_cfg = true
				if bool(p["active"]):
					break
	if chute_state == ChuteState.ARMED:
		# KSP ModuleParachute: open semi-deployed drogue once pressure >= min_p_req AND safe speed/temp!
		if atmo_atm >= min_p_req \
				and air_speed <= KSPPhysics.CHUTE_MAX_SAFE_SPEED \
				and current_skin_temp_k <= KSPPhysics.CHUTE_MAX_SAFE_TEMP_K:
			if current_altitude_agl <= full_alt_req:
				chute_state = ChuteState.FULLY_DEPLOYED
				SoundManager.play_sfx("chute", -4.0)
				emit_signal("status_message", "Parachutes FULLY DEPLOYED!")
			else:
				chute_state = ChuteState.SEMI_DEPLOYED
				SoundManager.play_sfx("chute", -5.5, 1.18)
				emit_signal("status_message", "Parachutes SEMI-DEPLOYED (Drogue braking — full canopy @ %.0fm AGL)!" % full_alt_req)
	elif chute_state == ChuteState.SEMI_DEPLOYED:
		if current_altitude_agl <= full_alt_req:
			chute_state = ChuteState.FULLY_DEPLOYED
			SoundManager.play_sfx("chute", -3.5, 0.92)
			emit_signal("status_message", "Parachutes FULLY DEPLOYED!")
	chutes_deployed = (chute_state == ChuteState.SEMI_DEPLOYED or chute_state == ChuteState.FULLY_DEPLOYED)


func toggle_rcs() -> void:
	if not has_rcs:
		emit_signal("status_message", "No RV-105 RCS Thrusters installed on this rocket!")
		return
	rcs_enabled = not rcs_enabled
	SoundManager.play_sfx("click", -8.0, 1.25 if rcs_enabled else 0.85)
	if rcs_enabled and monopropellant <= 0.05:
		emit_signal("status_message", "RCS ON (Monopropellant depleted!)")
	else:
		emit_signal("status_message", "RCS Thrusters: " + ("ENABLED (WASDQE + H/B/Arrows)" if rcs_enabled else "OFF"))


func set_manual_control(pitch: float, yaw: float, roll: float) -> void:
	_manual_input = Vector3(pitch, roll, yaw)


func set_rcs_translation(trans_local: Vector3) -> void:
	_rcs_trans_input = trans_local


func has_active_launch_clamps() -> bool:
	for p in live_parts:
		if not p["decoupled"] and p["type"] == "launch_clamp":
			return true
	return false


## Main physics step called from FlightController (supports 1x physics & high-speed orbital Time Warp!).
## Optional `prev_dom_pos_d` / `prev_dom_vel_d` carry dominant_body's state at step start t0 (before solar.update_positions(t1))
## so relative patched-conics integration has ZERO planet-motion phase error at both 1x and 200,000x Time Warp!
func step_physics(dt: float, warp: float, dominant_body: CelestialBody, target_burn_dir: Vector3,
		origin_d: PackedFloat64Array, fx_parent: Node3D, maneuver_burn_dir: Vector3 = Vector3.ZERO,
		sun_pos_d: PackedFloat64Array = PackedFloat64Array(), terra_pos_d: PackedFloat64Array = PackedFloat64Array(),
		prev_dom_pos_d: PackedFloat64Array = PackedFloat64Array(), prev_dom_vel_d: PackedFloat64Array = PackedFloat64Array()) -> void:
	if state == VesselState.CRASHED:
		SoundManager.stop_engine()
		return

	# Advance synchronized 3D ocean wave clock (matches ocean_water.gdshader & planet_surface.gdshader 1-to-1!)
	var dt_wave: float = minf(dt, 0.05)
	ocean_time += dt_wave
	splash_age = minf(splash_age + dt_wave, 99.0)

	# Animate Blender articulated parts (Landing Legs, Solar Wings, Folding Antennas, Parachute Canopy)
	_animate_instruments(dt_wave)

	# Update live KSP CommNet link range, signal strength & planetary horizon occlusion!
	_step_commnet(dominant_body, terra_pos_d)

	# Update detached stage debris
	_step_debris(minf(dt, 0.05), dominant_body, origin_d)

	# Compute true t0 relative state to dominant celestial body (Inertial Orbit Frame + Rotating Surface Frame!)
	var ref_dom_pos_d: PackedFloat64Array
	var ref_dom_vel_d: PackedFloat64Array
	if prev_dom_pos_d.size() == 3 and prev_dom_vel_d.size() == 3:
		ref_dom_pos_d = prev_dom_pos_d
		ref_dom_vel_d = prev_dom_vel_d
	elif _last_dom_id == dominant_body.id and dominant_body.update_epoch == _last_dom_epoch + 1:
		ref_dom_pos_d = dominant_body.prev_pos_d
		ref_dom_vel_d = dominant_body.prev_vel_d
	else:
		ref_dom_pos_d = dominant_body.pos_d
		ref_dom_vel_d = dominant_body.vel_d
	_last_dom_id = dominant_body.id
	_last_dom_epoch = dominant_body.update_epoch
	var rel_pos_d := OrbitalMath.sub64(pos_d, ref_dom_pos_d)
	var rel_vel_d := OrbitalMath.sub64(vel_d, ref_dom_vel_d)
	var rel_pos := OrbitalMath.to_vec3(rel_pos_d)
	var rel_vel := OrbitalMath.to_vec3(rel_vel_d)
	var dist_center: float = maxf(rel_pos.length(), 10.0)
	var radial_up := rel_pos / dist_center
	var surf_r: float = dominant_body.get_surface_radius(radial_up)
	current_altitude_asl = dist_center - dominant_body.radius
	current_altitude_agl = dist_center - surf_r + get_lowest_local_y()
	var atmo_sample: Dictionary = dominant_body.get_atmosphere_sample(current_altitude_asl)
	current_atmo_density = float(atmo_sample["density"])
	current_atmo_pressure_atm = float(atmo_sample["pressure_atm"])
	current_atmo_temp_k = float(atmo_sample["temp_k"])
	current_speed_of_sound = float(atmo_sample["speed_of_sound"])
	current_atmo_layer = str(atmo_sample["layer_name"])
	current_atmo_layer_short = str(atmo_sample["layer_short"])

	# KSP Surface vs Orbit velocity frames (co-rotating surface/atmosphere velocity omega x r ramps in above launch tower)
	orbit_vel = rel_vel
	orbit_speed = rel_vel.length()
	var spin_blend: float = smoothstep(25.0, 220.0, current_altitude_agl) if state == VesselState.FLYING else 0.0
	var v_atmo_rot: Vector3 = KSPPhysics.body_spin_velocity(dominant_body, rel_pos) * spin_blend
	surface_vel = rel_vel - v_atmo_rot
	surface_speed = surface_vel.length()

	# --- HIGH TIME WARP ON-RAILS PROPAGATION (warp > 1.5 and flying in space) ---
	if state == VesselState.FLYING and warp > 1.5:
		throttle = 0.0
		active_thrust_kn = 0.0
		_update_all_exhaust(0.0)
		_update_rcs_puffs(0.0)
		SoundManager.stop_engine()
		# enough steps that each is a small fraction of the time one orbit takes at this height
		var turn_time: float = sqrt(pow(maxf(OrbitalMath.dist64(rel_pos_d, OrbitalMath.v64(0.0, 0.0, 0.0)), dominant_body.radius), 3.0) / dominant_body.mu)
		var substeps: int = clampi(int(ceil(dt / (turn_time * 0.05))), 12, 6000)
		var res := OrbitalMath.integrate_orbit_verlet(rel_pos_d, rel_vel_d, dominant_body.mu, dt, substeps)
		pos_d = OrbitalMath.add64(dominant_body.pos_d, res[0])
		vel_d = OrbitalMath.add64(dominant_body.vel_d, res[1])
		current_g_force = 0.0
		return

	# --- COMPUTE ACTIVE THRUST (KSP atmosphereCurve), GIMBAL LEVER-ARM & ASPARAGUS FUEL FLOW ---
	var thrust_kn: float = 0.0
	var max_thrust_kn: float = 0.0
	var active_isp_num: float = 0.0
	var active_isp_den: float = 0.0
	var rw_torque: float = 0.0
	var gimbal_torque: float = 0.0
	var has_active_liq_eng: bool = false

	var liq_tanks: Array[Dictionary] = []
	for p in live_parts:
		if p["decoupled"]:
			continue
		var def: Dictionary = p["def"]
		var role_t: String = def.get("part_role", "")
		# Reaction wheel torque comes from command pods, probe cores, SAS wheels, and batteries/RTGs (NOT engine gimbal or RCS!)
		if role_t != "liquid_engine" and role_t != "srb" and p["type"] != "rcs_block" and float(def.get("lift_power", 0.0)) <= 0.01:
			if bool(p.get("torque_enabled", true)):
				rw_torque += float(def.get("torque", 0.0)) * clampf(float(p.get("torque_limit", 1.0)), 0.0, 1.0)
		if def.get("fuel_type") == "liquid" and float(p["fuel"]) > 0.0001 and not bool(p.get("fuel_locked", false)):
			liq_tanks.append(p)

	# AUTO_LAND smart descent throttle controller!
	if sas_enabled and sas_mode == SASMode.AUTO_LAND and state == VesselState.FLYING:
		_compute_autoland_throttle(dominant_body, radial_up, surface_vel)

	# Authentic KSP Engine atmosphereCurve using real local static atmospheric pressure (Earth atm)!
	var atmo_atm: float = maxf(current_atmo_pressure_atm, 0.0)
	var liq_fuel_needed: float = 0.0

	for p in live_parts:
		if p["decoupled"]:
			continue
		var def: Dictionary = p["def"]
		var role: String = def.get("part_role", "")
		if role == "liquid_engine":
			p["cur_thrust_kn"] = 0.0
			var eng_curve_idle := KSPPhysics.compute_atmosphere_thrust(float(def["thrust_kn"]) * float(p.get("thrust_limit", 1.0)), float(def["isp_vac"]), float(def["isp_atm"]), atmo_atm)
			p["cur_isp"] = float(eng_curve_idle["isp"])
			if p["active"]:
				var t_lim: float = float(p.get("thrust_limit", 1.0))
				var t_vac: float = float(def["thrust_kn"]) * t_lim
				var isp_vac_e: float = float(def["isp_vac"])
				var isp_atm_e: float = float(def["isp_atm"])
				var eng_curve := KSPPhysics.compute_atmosphere_thrust(t_vac, isp_vac_e, isp_atm_e, atmo_atm)
				var t_max_cur: float = float(eng_curve["thrust_kn"])
				var isp_cur: float = float(eng_curve["isp"])
				p["cur_isp"] = isp_cur
				max_thrust_kn += t_max_cur
				var g_eff: float = 0.0 if bool(p.get("gimbal_locked", false)) else clampf(float(p.get("gimbal_limit", 1.0)), 0.0, 1.0)
				if liq_tanks.size() > 0 and throttle > 0.005 and t_lim > 0.001:
					has_active_liq_eng = true
					var f_kn: float = t_max_cur * throttle
					p["cur_thrust_kn"] = f_kn
					var mdot: float = float(eng_curve["mdot_full"]) * throttle
					liq_fuel_needed += mdot * dt
					thrust_kn += f_kn
					active_isp_num += f_kn
					active_isp_den += f_kn / maxf(isp_cur, 1.0)
					# Real Engine Gimbal Lever-Arm Torque: F * sin(5.5 deg) * |y_eng - y_com| * gimbal_limit!
					var lever_arm: float = maxf(absf(float(p["local_pos"].y) - _com_y), 0.75)
					gimbal_torque += f_kn * 0.0958 * lever_arm * 2.2 * g_eff
					if p["exhaust_fx"] != null:
						p["exhaust_fx"].update_exhaust(throttle * t_lim, current_atmo_density)
					p["nozzle_heat"] = minf(1.0, float(p.get("nozzle_heat", 0.0)) + dt * 0.45 * throttle * t_lim)
					# Visual Engine Gimbal Deflection (±5.5° responding to BOTH manual AND SAS PID commands!)
					if p.get("model") is Node3D:
						var gm := p["model"] as Node3D
						var target_rx: float = clampf(-_last_ctrl_cmd.x * 0.095 * g_eff, -0.095, 0.095)
						var target_rz: float = clampf(_last_ctrl_cmd.z * 0.095 * g_eff, -0.095, 0.095)
						gm.rotation.x = lerpf(gm.rotation.x, target_rx, minf(dt * 12.0, 1.0))
						gm.rotation.z = lerpf(gm.rotation.z, target_rz, minf(dt * 12.0, 1.0))
				else:
					if p["exhaust_fx"] != null:
						p["exhaust_fx"].update_exhaust(0.0, current_atmo_density)
					p["nozzle_heat"] = maxf(0.0, float(p.get("nozzle_heat", 0.0)) - dt * 0.14)
					if p.get("model") is Node3D:
						var gm2 := p["model"] as Node3D
						gm2.rotation.x = lerpf(gm2.rotation.x, 0.0, minf(dt * 8.0, 1.0))
						gm2.rotation.z = lerpf(gm2.rotation.z, 0.0, minf(dt * 8.0, 1.0))
			else:
				if p["exhaust_fx"] != null:
					p["exhaust_fx"].update_exhaust(0.0, current_atmo_density)
				p["nozzle_heat"] = maxf(0.0, float(p.get("nozzle_heat", 0.0)) - dt * 0.14)
				if p.get("model") is Node3D:
					var gm3 := p["model"] as Node3D
					gm3.rotation.x = lerpf(gm3.rotation.x, 0.0, minf(dt * 8.0, 1.0))
					gm3.rotation.z = lerpf(gm3.rotation.z, 0.0, minf(dt * 8.0, 1.0))
			var ngm = p.get("nozzle_glow_mat")
			if ngm is StandardMaterial3D:
				var nh: float = maxf(float(p.get("nozzle_heat", 0.0)), current_blackbody_glow * 0.65)
				var glow_k: float = smoothstep(0.18, 1.0, nh)
				ngm.albedo_color = Color(1.0, lerpf(0.18, 0.48, glow_k), 0.04, glow_k * 0.42)
				ngm.emission = Color(1.0, lerpf(0.15, 0.46, glow_k), lerpf(0.02, 0.12, glow_k))
				ngm.emission_energy_multiplier = glow_k * 5.2
		elif role == "srb":
			p["cur_thrust_kn"] = 0.0
			if p["active"] and float(p["fuel"]) > 0.0001:
				var s_lim: float = float(p.get("thrust_limit", 1.0))
				var s_vac: float = float(def["thrust_kn"]) * s_lim
				var s_curve := KSPPhysics.compute_atmosphere_thrust(s_vac, float(def["isp_vac"]), float(def["isp_atm"]), atmo_atm)
				var f_kn: float = float(s_curve["thrust_kn"])
				var isp_s: float = float(s_curve["isp"])
				p["cur_thrust_kn"] = f_kn
				p["cur_isp"] = isp_s
				max_thrust_kn += f_kn
				var burn: float = float(s_curve["mdot_full"]) * dt
				p["fuel"] = maxf(0.0, float(p["fuel"]) - burn)
				thrust_kn += f_kn
				active_isp_num += f_kn
				active_isp_den += f_kn / maxf(isp_s, 1.0)
				if p["exhaust_fx"] != null:
					p["exhaust_fx"].update_exhaust(clampf(s_lim, 0.2, 1.0), current_atmo_density)
			else:
				if p["exhaust_fx"] != null:
					p["exhaust_fx"].update_exhaust(0.0, current_atmo_density)

	# Drain liquid fuel with authentic KSP Asparagus / Fuel-Duct / Radial-Booster-First crossfeed priority!
	if has_active_liq_eng and liq_fuel_needed > 0.0 and liq_tanks.size() > 0:
		_drain_liquid_fuel(liq_tanks, liq_fuel_needed)

	active_thrust_kn = thrust_kn
	max_available_thrust_kn = max_thrust_kn
	if active_isp_den > 0.001:
		active_isp_vac = active_isp_num / active_isp_den
	else:
		# Estimate active-stage vacuum Isp even while throttled down (for Maneuver Burn Computer!)
		var est_num: float = 0.0
		var est_den: float = 0.0
		for p in live_parts:
			if not p["decoupled"] and p["active"]:
				var role_e: String = p["def"].get("part_role", "")
				if role_e == "liquid_engine" or role_e == "srb":
					var f_e: float = float(p["def"].get("thrust_kn", 0.0)) * float(p.get("thrust_limit", 1.0))
					var i_e: float = maxf(float(p["def"].get("isp_vac", 310.0)), 120.0)
					est_num += f_e
					est_den += f_e / i_e
		if est_den > 0.001:
			active_isp_vac = est_num / est_den
	_recompute_mass_and_bounds(false)

	# Compute remaining live Delta-V estimate
	if active_isp_den > 0.001 and (total_liquid_fuel + total_solid_fuel) > 0.01:
		var eff_isp: float = active_isp_num / active_isp_den
		remaining_dv = eff_isp * PartCatalog.G0 * log(total_mass / maxf(dry_mass, 0.1))
	else:
		# Fallback using average vacuum Isp (115s) while coasting
		remaining_dv = 115.0 * PartCatalog.G0 * log(total_mass / maxf(dry_mass, 0.1)) if total_mass > dry_mass + 0.01 else 0.0

	SoundManager.set_engine_thrust(thrust_kn / maxf(max_thrust_kn, 80.0) if thrust_kn > 0.1 else 0.0, current_atmo_density)

	# --- GRAVITY & SURFACE / LANDED / SPLASHED STATE ---
	var g_accel_mag: float = dominant_body.mu / (dist_center * dist_center)
	var gravity_vec: Vector3 = -radial_up * g_accel_mag

	if state == VesselState.LANDED:
		# Hold rocket down if TT18-A Launch Clamps are still attached; otherwise lift off when thrust > weight!
		var thrust_up: float = (ship_basis.y * (thrust_kn / total_mass)).dot(radial_up)
		if (not has_active_launch_clamps()) and thrust_up > g_accel_mag * 1.04:
			var was_splashed: bool = is_splashed
			state = VesselState.FLYING
			is_splashed = false
			_in_water = was_splashed
			_splash_settle_timer = 0.0
			_ever_launched = true
			_last_launch_time = Time.get_ticks_msec() * 0.001
			var kick := radial_up * 0.9
			pos_d = OrbitalMath.add64(dominant_body.pos_d, rel_pos_d)
			vel_d = OrbitalMath.add64(dominant_body.vel_d, OrbitalMath.v64(kick.x, kick.y, kick.z))
			if was_splashed:
				splash_planet_pos = landed_local_dir * dominant_body.radius
				splash_age = 0.0
				splash_amp = 0.85
				var w_pos_d := OrbitalMath.add64(dominant_body.pos_d, OrbitalMath.v64(splash_planet_pos.x, splash_planet_pos.y, splash_planet_pos.z))
				emit_signal("ocean_splashed", OrbitalMath.to_vec3(OrbitalMath.sub64(w_pos_d, origin_d)), landed_local_dir, 9.5, hull_water_radius_m)
				emit_signal("status_message", "SEA LIFTOFF from %s ocean!" % dominant_body.display_name)
			else:
				emit_signal("status_message", "LIFTOFF from %s!" % dominant_body.display_name)
		else:
			# Keep locked to solid terrain OR ride live 3D Gerstner ocean waves with real heave + pitch/roll tilt!
			var pad_extra: float = launchpad_deck_offset(dominant_body, landed_local_dir)
			var target_r: float
			if is_splashed:
				var sea_pos: Vector3 = landed_local_dir * dominant_body.radius
				var winfo := OceanPhysics.sample_wave(dominant_body, sea_pos, ocean_time)
				current_wave_height = float(winfo["height"])
				current_wave_normal = winfo["normal"]
				var liq_d: float = float(winfo["liquid_density"])
				# Denser alien oceans (Veridia) float higher; Terra seawater immerses lower heat shield ~1.12m
				var draft_m: float = lerpf(1.24, 0.72, clampf((liq_d - 950.0) / 450.0, 0.0, 1.0))
				target_r = dominant_body.radius + current_wave_height - draft_m - get_lowest_local_y()
				# Live 3D buoyant pitch & roll tilting organically with passing ocean swells!
				var wave_tilt_up: Vector3 = landed_local_dir.lerp(current_wave_normal, 0.82).normalized()
				var target_basis := _align_basis_up(ship_basis, wave_tilt_up)
				ship_basis = ship_basis.slerp(target_basis, minf(dt_wave * 3.4, 1.0)).orthonormalized()
				water_submerged_frac = 0.82
				water_speed = (winfo["orbital_vel"] as Vector3).length()
			else:
				target_r = dominant_body.get_surface_radius(landed_local_dir) + pad_extra - get_lowest_local_y()
				water_submerged_frac = 0.0
				water_speed = 0.0
				current_wave_height = 0.0
				current_wave_normal = landed_local_dir
			var r_v := landed_local_dir * target_r
			pos_d = OrbitalMath.add64(dominant_body.pos_d, OrbitalMath.v64(r_v.x, r_v.y, r_v.z))
			vel_d = dominant_body.vel_d.duplicate()
			ang_vel = Vector3.ZERO
			current_g_force = g_accel_mag / 9.81
			current_mach = 0.0
			current_dyn_pressure_kpa = 0.0
			current_aoa_deg = 0.0
			reentry_heat = 0.0
			crew_g_accum = maxf(0.0, crew_g_accum - 5000.0 * dt)
			crew_g_load_frac = clampf(crew_g_accum / KSPPhysics.CREW_G_LOC_THRESH, 0.0, 1.0)
			crew_g_warn = false
			crew_g_loc = false
			_update_rcs_puffs(0.0)
			if aero_fx != null:
				aero_fx.update_aero(Vector3.UP, 0.0, 0.0, 0.0, 0.0, 0.0)
			return

	# --- FLYING 6-DOF FORCES ---
	var thrust_accel: Vector3 = ship_basis.y * (thrust_kn / total_mass)

	# Authentic KSP Two-Stage Parachute State Machine (ARMED -> SEMI_DEPLOYED drogue -> FULLY_DEPLOYED @ 750m!)
	_step_parachute_state(atmo_atm, surface_speed)
	var chute_area: float = 0.0
	if chutes_deployed and chute_inflate > 0.04:
		var chute_stage_mult: float = KSPPhysics.CHUTE_SEMI_DRAG_FRAC if chute_state == ChuteState.SEMI_DEPLOYED else 1.0
		var norm_inf: float = clampf(chute_inflate / (0.38 if chute_state == ChuteState.SEMI_DEPLOYED else 1.0), 0.0, 1.0)
		# Smooth progressive canopy inflation curve prevents unrealistic 1-frame 20G opening shock!
		var blossom_k: float = pow(norm_inf, 2.2)
		for p in live_parts:
			if not p["decoupled"] and p["active"] and p["def"].get("part_role") == "parachute":
				chute_area += float(p["def"].get("chute_drag", 115.0)) * chute_stage_mult * blossom_k
	_aero_profile["chute_drag_area"] = chute_area
	_aero_profile["total_mass"] = total_mass

	# Authentic KSP Aerodynamics using real local atmospheric layer speed of sound c(h)!
	var aero_res := KSPPhysics.compute_aero_forces_and_torque(surface_vel, ship_basis, current_atmo_density, _aero_profile, dt, current_speed_of_sound)
	current_mach = float(aero_res["mach"])
	current_dyn_pressure_kpa = float(aero_res["q_kpa"])
	current_aoa_deg = float(aero_res["aoa_deg"])
	current_drag_mult = float(aero_res["drag_mult"])
	var drag_accel: Vector3 = aero_res["drag_accel"]
	var lift_accel: Vector3 = aero_res["lift_accel"]
	var aero_torque_local: Vector3 = aero_res["aero_torque_local"]
	var aero_ctrl_torque: float = float(aero_res["aero_ctrl_torque"])

	# Authentic KSP ModuleDeployableAntenna aerodynamic snap breakage under high atmospheric Q!
	_step_antenna_aero_breakage()

	# Authentic KSP Two-Node Thermal Physics (Skin <-> Internal Conduction, T^4 Radiation, ModuleAblator Pyrolysis!)
	var has_hs: bool = false
	for p in live_parts:
		if not p["decoupled"] and p["def"].get("part_role", "") == "heat_shield":
			has_hs = true
			break
	max_skin_temp_k = 3300.0 if has_hs else 2100.0
	heat_shield_aligned = false
	if current_atmo_density > 0.0001 and surface_speed > 1.0:
		var vel_dot_nose: float = ship_basis.y.dot(surface_vel / surface_speed)
		heat_shield_aligned = has_hs and ablator_remaining > 0.05 and vel_dot_nose < -0.45

	var eng_heat_frac: float = clampf(active_thrust_kn / maxf(max_available_thrust_kn, 1.0), 0.0, 1.0) if active_thrust_kn > 0.5 else 0.0
	var therm_res := KSPPhysics.step_thermal_two_node(
		current_skin_temp_k, current_internal_temp_k, ablator_remaining,
		has_hs, heat_shield_aligned, current_atmo_density, surface_speed, eng_heat_frac, dt,
		current_atmo_temp_k, current_speed_of_sound
	)
	current_skin_temp_k = float(therm_res["skin_temp_k"])
	current_internal_temp_k = float(therm_res["internal_temp_k"])
	ablator_remaining = float(therm_res["ablator_remaining"])
	current_blackbody_glow = float(therm_res["blackbody_glow"])

	# Real KSP Thermal Failure on sustained unshielded hypersonic overheat!
	if current_skin_temp_k >= max_skin_temp_k:
		_overheat_timer += dt
		if _overheat_timer >= 0.65:
			state = VesselState.CRASHED
			throttle = 0.0
			_update_all_exhaust(0.0)
			_update_rcs_puffs(0.0)
			SoundManager.stop_engine()
			SoundManager.play_sfx("explosion", -2.0)
			var boom_w := OrbitalMath.to_vec3(OrbitalMath.sub64(pos_d, origin_d))
			ExhaustFX.spawn_explosion(fx_parent, boom_w)
			vessel_root.visible = false
			emit_signal("status_message", "CRITICAL OVERHEAT! Vessel burned up on reentry (%.0f K)!" % current_skin_temp_k)
			emit_signal("vessel_crashed", dominant_body, surface_speed)
			return
	else:
		_overheat_timer = maxf(0.0, _overheat_timer - dt * 1.5)

	# Visual Transonic Mach Vapor Cone + Hypersonic Wind-Friction Fire FX!
	var vapor_str: float = 0.0
	var fire_str: float = 0.0
	var thermal_blend: float = 0.0
	reentry_heat = 0.0
	if current_atmo_density > 0.0001 and surface_speed > 0.1:
		var mach_rise := smoothstep(0.70, 1.05, current_mach)
		var mach_fall := 1.0 - smoothstep(1.55, 2.15, current_mach)
		var moist_k := smoothstep(0.06, 0.34, current_atmo_density)
		vapor_str = clampf(mach_rise * mach_fall * moist_k, 0.0, 1.0)

		var heat_flux_k := clampf((current_mach - 1.45) / 1.15, 0.0, 1.0) * smoothstep(0.004, 0.085, current_atmo_density)
		var q_heat_boost := smoothstep(4.5, 18.0, current_dyn_pressure_kpa) * smoothstep(1.30, 1.85, current_mach)
		fire_str = clampf(maxf(heat_flux_k, q_heat_boost * 0.85), 0.0, 1.0)
		thermal_blend = clampf((current_mach - 1.38) / 0.85, 0.0, 1.0)
		reentry_heat = clampf(fire_str * thermal_blend, 0.0, 1.0)

	if aero_fx != null:
		var local_air := (ship_basis.inverse() * (surface_vel / maxf(surface_speed, 0.1))).normalized() if surface_speed > 2.0 else Vector3.UP
		aero_fx.update_aero(local_air, vapor_str, fire_str, thermal_blend, current_dyn_pressure_kpa, eng_heat_frac)

	# Authentic KSP 6-DOF RCS Translation Impulse & Monopropellant consumption!
	var rcs_trans_accel := Vector3.ZERO
	var rcs_active_trans: float = 0.0
	var rcs_available: bool = rcs_enabled and has_rcs and effective_rcs_power > 0.01 and monopropellant > 0.01
	if rcs_available and _rcs_trans_input.length_squared() > 0.001:
		var t_vec: Vector3 = _rcs_trans_input.limit_length(1.0)
		rcs_active_trans = t_vec.length()
		var rcs_force_kn: float = effective_rcs_power * 4.2
		rcs_trans_accel = (ship_basis * t_vec) * (rcs_force_kn / total_mass)
		monopropellant = maxf(0.0, monopropellant - rcs_active_trans * effective_rcs_power * 0.16 * dt)

	# Step Electric Charge (Solar 1/r^2 flux + Planet Eclipse + RTG + Engine Alternator + SAS draw)
	_step_electric_charge(dt, dominant_body, sun_pos_d)

	var non_grav_accel: Vector3 = thrust_accel + drag_accel + lift_accel + rcs_trans_accel
	current_g_force = non_grav_accel.length() / 9.81

	# KSP Crew Sustained G-Load Accumulation (kerbalGPower = 4)
	var g_res := KSPPhysics.step_crew_g_load(crew_g_accum, current_g_force, dt)
	crew_g_accum = float(g_res["accum"])
	crew_g_load_frac = float(g_res["frac"])
	crew_g_warn = bool(g_res["warn"])
	crew_g_loc = bool(g_res["loc"])

	# 4-substep 64-bit Symplectic Velocity-Verlet integration in dominant_body's patched-conics inertial frame!
	# Eliminates solar-orbit frame drift at 1x AND matches high-warp Velocity-Verlet seamlessly!
	var verlet_res := OrbitalMath.integrate_orbit_verlet_accel(rel_pos_d, rel_vel_d, dominant_body.mu, non_grav_accel, dt, 4)
	pos_d = OrbitalMath.add64(dominant_body.pos_d, verlet_res[0])
	vel_d = OrbitalMath.add64(dominant_body.vel_d, verlet_res[1])

	# --- ATTITUDE TORQUE: REAL MOMENT OF INERTIA, PID SAS, ENGINE GIMBAL, FINS, CoP-vs-CoM & RCS ---
	var rcs_rot_act: float = _step_attitude(
		dt, rw_torque, gimbal_torque, aero_ctrl_torque, aero_torque_local,
		radial_up, rel_pos, surface_vel, orbit_vel, target_burn_dir, maneuver_burn_dir
	)
	_update_rcs_puffs(clampf(maxf(rcs_active_trans, rcs_rot_act), 0.0, 1.0) if rcs_available else 0.0)

	# --- PLANETARY SURFACE / 3D GERSTNER OCEAN BUOYANCY TOUCHDOWN / CRASH CHECK ---
	var new_rel := OrbitalMath.to_vec3(OrbitalMath.sub64(pos_d, dominant_body.pos_d))
	var new_dist: float = new_rel.length()
	var new_up := new_rel / maxf(new_dist, 1.0)
	var pad_h: float = launchpad_deck_offset(dominant_body, new_up)
	var ground_r: float = dominant_body.get_surface_radius(new_up) + pad_h
	var lowest_r: float = new_dist + get_lowest_local_y()
	var over_ocean: bool = KSPPhysics.is_ocean_surface(dominant_body, new_up, pad_h)

	var wave_surface_r: float = ground_r
	if over_ocean and not dominant_body.is_gas:
		var w_now := OceanPhysics.sample_wave(dominant_body, new_rel, ocean_time)
		current_wave_height = float(w_now["height"])
		current_wave_normal = w_now["normal"]
		wave_surface_r = dominant_body.radius + current_wave_height

	if lowest_r <= wave_surface_r or (_in_water and over_ocean and lowest_r <= wave_surface_r + 1.65):
		var new_rel_vel := OrbitalMath.to_vec3(OrbitalMath.sub64(vel_d, dominant_body.vel_d))
		var v_down: float = -new_rel_vel.dot(new_up)
		var v_total: float = new_rel_vel.length()
		var upright_dot: float = ship_basis.y.dot(new_up)

		# Safe landing speed window (generous when landing legs are deployed!)
		var safe_speed: float = 11.5 if (has_landing_legs and gear_anim > 0.6) else 7.2
		var recently_launched: bool = (Time.get_ticks_msec() * 0.001 - _last_launch_time) < 1.2

		if over_ocean and not dominant_body.is_gas:
			# Authentic KSP + Multi-Point 3D Gerstner Ocean Hydrodynamics & Splashdown!
			var water_safe: float = safe_speed * OceanPhysics.SPLASH_CRASH_MULT
			if (not _in_water) and (not recently_launched) and (v_total > water_safe or upright_dot < 0.16):
				state = VesselState.CRASHED
				throttle = 0.0
				water_submerged_frac = 0.0
				_update_all_exhaust(0.0)
				_update_rcs_puffs(0.0)
				SoundManager.stop_engine()
				SoundManager.play_sfx("explosion", -2.0)
				var crash_w := OrbitalMath.to_vec3(OrbitalMath.sub64(pos_d, origin_d))
				ExhaustFX.spawn_explosion(fx_parent, crash_w)
				vessel_root.visible = false
				emit_signal("vessel_crashed", dominant_body, v_total)
				return
			if not _in_water:
				_in_water = true
				_splash_impact_speed = v_total
				_splash_settle_timer = 0.0
				# Trigger physical expanding 3D ripple wave + whitewater splashdown geyser!
				splash_planet_pos = new_up * dominant_body.radius
				splash_age = 0.0
				splash_amp = clampf(v_total / 7.5, 0.35, 1.0)
				var hit_pos_d := OrbitalMath.add64(dominant_body.pos_d, OrbitalMath.v64(splash_planet_pos.x, splash_planet_pos.y, splash_planet_pos.z))
				emit_signal("ocean_splashed", OrbitalMath.to_vec3(OrbitalMath.sub64(hit_pos_d, origin_d)), new_up, v_total, hull_water_radius_m)
				if _ever_launched and not recently_launched:
					emit_signal("status_message", "SPLASHDOWN on %s ocean! 3D wave buoyancy stabilizing..." % dominant_body.display_name)

			var hull_h: float = maxf((_top_y_hull - _bottom_y_no_legs) * VESSEL_SCALE, 3.0)
			var hres := OceanPhysics.step_multipoint_hydrodynamics(
				dominant_body, new_rel, new_rel_vel, ship_basis, ang_vel,
				get_lowest_local_y(), hull_water_radius_m, hull_h,
				g_accel_mag, moment_of_inertia_pitch, ocean_time, dt
			)
			var b_acc: Vector3 = hres["accel"]
			vel_d = OrbitalMath.add64(vel_d, OrbitalMath.v64(b_acc.x * dt, b_acc.y * dt, b_acc.z * dt))
			# Apply multi-point wave-slope pitch/roll + metacentric righting angular acceleration!
			var h_ang_acc: Vector3 = hres["ang_accel_local"]
			ang_vel = (ang_vel + h_ang_acc * dt).limit_length(2.0)
			water_submerged_frac = float(hres["sub_frac"])
			water_speed = float(hres["water_speed"])
			current_wave_height = float(hres["wave_height"])
			current_wave_normal = hres["wave_normal"]

			# Prevent plunging deeper than 45% hull depth into seabed
			var min_r_water: float = wave_surface_r - minf(hull_h * 0.44, 4.8) - get_lowest_local_y()
			if new_dist < min_r_water:
				var clamp_v := new_up * min_r_water
				pos_d = OrbitalMath.add64(dominant_body.pos_d, OrbitalMath.v64(clamp_v.x, clamp_v.y, clamp_v.z))
			if v_total < 1.5 and chutes_deployed:
				chute_state = ChuteState.CUT
				chutes_deployed = false
			if bool(hres["settled"]) or v_total < 1.25:
				_splash_settle_timer += dt
			else:
				_splash_settle_timer = maxf(0.0, _splash_settle_timer - dt * 0.5)
			if _splash_settle_timer >= 0.30 and throttle < 0.05:
				var liq_d2: float = OceanPhysics.get_liquid_density(dominant_body)
				var draft_m2: float = lerpf(1.24, 0.72, clampf((liq_d2 - 950.0) / 450.0, 0.0, 1.0))
				var float_r: float = wave_surface_r - draft_m2 - get_lowest_local_y()
				var float_v := new_up * float_r
				pos_d = OrbitalMath.add64(dominant_body.pos_d, OrbitalMath.v64(float_v.x, float_v.y, float_v.z))
				vel_d = dominant_body.vel_d.duplicate()
				ang_vel = Vector3.ZERO
				var wave_up_f: Vector3 = new_up.lerp(current_wave_normal, 0.80).normalized()
				ship_basis = _align_basis_up(ship_basis, wave_up_f)
				state = VesselState.LANDED
				is_splashed = true
				_in_water = false
				water_submerged_frac = 0.82
				landed_body = dominant_body
				landed_local_dir = new_up
				throttle = 0.0
				chute_state = ChuteState.CUT
				chutes_deployed = false
				chute_inflate = 0.0
				_update_all_exhaust(0.0)
				_update_rcs_puffs(0.0)
				SoundManager.stop_engine()
				if _ever_launched and not recently_launched:
					SoundManager.play_sfx("landed", -4.0)
					emit_signal("landed_safely", dominant_body, _splash_impact_speed)
			return

		# Solid terrain (or gas giant crush)
		if dominant_body.is_gas or ((not recently_launched) and (v_total > safe_speed or upright_dot < 0.45)):
			# CRASH!
			state = VesselState.CRASHED
			throttle = 0.0
			water_submerged_frac = 0.0
			_update_all_exhaust(0.0)
			_update_rcs_puffs(0.0)
			SoundManager.stop_engine()
			SoundManager.play_sfx("explosion", -2.0)
			var crash_world := OrbitalMath.to_vec3(OrbitalMath.sub64(pos_d, origin_d))
			ExhaustFX.spawn_explosion(fx_parent, crash_world)
			vessel_root.visible = false
			emit_signal("vessel_crashed", dominant_body, v_total)
			return
		elif v_down >= -0.5:
			# SAFE TOUCHDOWN!
			var snap_r: float = ground_r - get_lowest_local_y()
			var snap_v := new_up * snap_r
			pos_d = OrbitalMath.add64(dominant_body.pos_d, OrbitalMath.v64(snap_v.x, snap_v.y, snap_v.z))
			vel_d = dominant_body.vel_d.duplicate()
			ang_vel = Vector3.ZERO
			# Gently align vessel upright onto surface normal
			ship_basis = _align_basis_up(ship_basis, new_up)
			state = VesselState.LANDED
			is_splashed = false
			_in_water = false
			water_submerged_frac = 0.0
			landed_body = dominant_body
			landed_local_dir = new_up
			throttle = 0.0
			chute_state = ChuteState.CUT
			chutes_deployed = false
			chute_inflate = 0.0
			_update_all_exhaust(0.0)
			_update_rcs_puffs(0.0)
			SoundManager.stop_engine()
			if _ever_launched and not recently_launched:
				SoundManager.play_sfx("landed", -4.0)
				emit_signal("landed_safely", dominant_body, v_total)
	else:
		_in_water = false
		water_submerged_frac = 0.0
		water_speed = 0.0


func _drain_liquid_fuel(liq_tanks: Array[Dictionary], amount: float) -> void:
	# Build donor set from intact FTX-2 External Fuel Ducts!
	var donor_uids: Dictionary = {}
	for lk in _compound_links:
		if str(lk.get("kind", "")) == "fuel":
			var du: int = int(lk.get("donor_uid", -1))
			if du >= 0:
				donor_uids[du] = true

	var tier0: Array[Dictionary] = [] # Fuel-duct Asparagus donors
	var tier1: Array[Dictionary] = [] # Radial side-booster tanks (balanced parallel drain!)
	var tier2: Array[Dictionary] = [] # Central core tanks (bottom-most first!)
	for tk in liq_tanks:
		if donor_uids.has(int(tk["uid"])):
			tier0.append(tk)
		elif bool(tk.get("is_radial_booster", false)):
			tier1.append(tk)
		else:
			tier2.append(tk)

	var rem: float = amount
	# Drain balanced tiers evenly across all tanks in the tier (keeps radial cores symmetric!)
	for bal_tier in [tier0, tier1]:
		if rem <= 1e-6 or bal_tier.is_empty():
			continue
		var tier_avail: float = 0.0
		for tk in bal_tier:
			tier_avail += float(tk["fuel"])
		if tier_avail <= 1e-6:
			continue
		var take_tot: float = minf(tier_avail, rem)
		var frac: float = take_tot / tier_avail
		for tk in bal_tier:
			var take_i: float = minf(float(tk["fuel"]), float(tk["fuel"]) * frac)
			tk["fuel"] = maxf(0.0, float(tk["fuel"]) - take_i)
		rem -= take_tot

	# Drain remaining core stack tanks bottom-most first!
	if rem > 1e-6 and not tier2.is_empty():
		tier2.sort_custom(func(a, b): return a["local_pos"].y < b["local_pos"].y)
		for tk in tier2:
			if rem <= 1e-6:
				break
			var take: float = minf(float(tk["fuel"]), rem)
			tk["fuel"] = maxf(0.0, float(tk["fuel"]) - take)
			rem -= take


func _compute_autoland_throttle(body: CelestialBody, radial_up: Vector3, rel_vel: Vector3) -> void:
	# Deploy landing legs automatically below 350m AGL!
	if has_landing_legs and not gear_deployed and current_altitude_agl < 350.0:
		toggle_gear()
	# Arm/deploy parachutes automatically if planet has atmosphere and below 1200m
	if has_parachutes and chute_state == ChuteState.STOWED and body.has_atmosphere and current_altitude_agl < 1200.0 and rel_vel.length() < 260.0:
		deploy_parachutes()

	var v_rad: float = rel_vel.dot(radial_up) # negative = descending
	var v_horiz: Vector3 = rel_vel - radial_up * v_rad
	var g_loc: float = body.mu / pow(maxf(body.radius + current_altitude_asl, 100.0), 2.0)
	var max_a: float = maxf(max_available_thrust_kn / total_mass, 0.1)

	# Desired safe descent speed smoothly decreasing with radar altitude
	var target_v_down: float
	if current_altitude_agl > 350.0:
		target_v_down = minf(sqrt(2.0 * maxf(max_a - g_loc, 1.5) * current_altitude_agl * 0.42), 85.0)
	elif current_altitude_agl > 35.0:
		target_v_down = clampf(current_altitude_agl * 0.22, 6.0, 38.0)
	else:
		target_v_down = clampf(current_altitude_agl * 0.16 + 2.4, 2.6, 6.5)

	var desired_v_rad: float = -target_v_down
	var err_v: float = desired_v_rad - v_rad # positive if falling too fast!
	var cos_tilt: float = maxf(ship_basis.y.dot(radial_up), 0.35)
	var need_accel: float = (g_loc + err_v * 1.65) / cos_tilt
	if v_rad > 1.2 and v_horiz.length() < 3.5:
		throttle = 0.0
	else:
		throttle = clampf(need_accel / max_a, 0.0, 1.0)


func _step_attitude(dt: float, rw_torque: float, gimbal_torque: float, aero_ctrl_torque: float,
		aero_torque_local: Vector3, radial_up: Vector3, rel_pos: Vector3,
		air_vel: Vector3, orb_vel: Vector3, target_burn_dir: Vector3, maneuver_burn_dir: Vector3 = Vector3.ZERO) -> float:
	# 1. Real Torque Sources (Reaction Wheels require EC; Gimbal requires active liquid engine; Aero Fins require Q; RCS requires [R] + Monoprop!)
	var rw_avail: float = rw_torque if electric_charge > 0.05 else 0.0
	var rcs_avail: float = (effective_rcs_power * 18.0) if (rcs_enabled and has_rcs and effective_rcs_power > 0.01 and monopropellant > 0.01) else 0.0
	var total_pitch_torque: float = rw_avail + gimbal_torque + aero_ctrl_torque + rcs_avail
	var total_roll_torque: float = rw_avail * 0.75 + aero_ctrl_torque * 0.65 + rcs_avail * 0.85

	# True Rigid-Body Angular Acceleration limit: alpha_max = tau / I!
	var i_p: float = maxf(moment_of_inertia_pitch, 0.85)
	var i_r: float = maxf(moment_of_inertia_roll, 0.35)
	var max_alpha_pitch: float = clampf((total_pitch_torque * 1.45) / i_p, 0.0, 6.0)
	var max_alpha_roll: float = clampf((total_roll_torque * 1.25) / i_r, 0.0, 5.5)

	# 2. External Aerodynamic Weathercock / Flip Torque (CoP vs CoM!) + Parachute Pendulum Righting Torque!
	var air_speed: float = air_vel.length()
	if current_atmo_density > 0.0005 and air_speed > 2.5:
		if chutes_deployed and chute_inflate > 0.08:
			# Deployed parachute pulls nose smoothly upright opposite airflow!
			var chute_up := (-air_vel).normalized()
			var local_chute_up := (ship_basis.inverse() * chute_up).normalized()
			var err_c := Vector3.UP.cross(local_chute_up)
			var c_gain: float = 5.5 if chute_state == ChuteState.FULLY_DEPLOYED else 3.2
			ang_vel += (err_c * c_gain - Vector3(ang_vel.x, 0.0, ang_vel.z) * 2.8) * dt
		elif aero_torque_local.length_squared() > 1e-6:
			var aero_alpha: Vector3 = (aero_torque_local / i_p).limit_length(4.2)
			ang_vel += aero_alpha * dt
			# Natural aerodynamic pitch/yaw damping in dense air
			var air_damp: float = clampf(current_dyn_pressure_kpa * 0.045, 0.0, 1.4)
			ang_vel = ang_vel.lerp(Vector3.ZERO, minf(dt * air_damp, 1.0))

	# 3. Manual Pilot Input OR Critically-Damped Torque-Limited KSP PID SAS Controller!
	var has_manual: bool = _manual_input.length() > 0.02
	var ctrl_alpha := Vector3.ZERO
	if has_manual and (max_alpha_pitch > 0.01 or max_alpha_roll > 0.01):
		ctrl_alpha = Vector3(
			_manual_input.x * max_alpha_pitch,
			_manual_input.y * max_alpha_roll,
			_manual_input.z * max_alpha_pitch
		)
		ang_vel += ctrl_alpha * dt
		# Gentle rate limit feel when SAS is on and user releases another axis
		if sas_enabled:
			if absf(_manual_input.x) < 0.02: ang_vel.x = move_toward(ang_vel.x, 0.0, max_alpha_pitch * 0.75 * dt)
			if absf(_manual_input.y) < 0.02: ang_vel.y = move_toward(ang_vel.y, 0.0, max_alpha_roll * 0.75 * dt)
			if absf(_manual_input.z) < 0.02: ang_vel.z = move_toward(ang_vel.z, 0.0, max_alpha_pitch * 0.75 * dt)
		_last_ctrl_cmd = _manual_input
	elif sas_enabled and (max_alpha_pitch > 0.01 or max_alpha_roll > 0.01):
		var desired_dir := Vector3.ZERO
		# Choose Surface velocity in lower atmosphere, Orbital velocity in space (authentic KSP SAS!)
		var ref_vel: Vector3 = air_vel if current_atmo_density > 0.004 else orb_vel
		var ref_spd: float = ref_vel.length()
		match sas_mode:
			SASMode.STAB:
				desired_dir = Vector3.ZERO
			SASMode.PROGRADE:
				if ref_spd > 1.0:
					desired_dir = ref_vel / ref_spd
			SASMode.RETROGRADE:
				if ref_spd > 1.0:
					desired_dir = -ref_vel / ref_spd
			SASMode.RADIAL_OUT:
				desired_dir = radial_up
			SASMode.NORMAL:
				var h_vec := rel_pos.cross(orb_vel)
				if h_vec.length() > 1.0:
					desired_dir = h_vec.normalized()
			SASMode.ANTI_NORMAL:
				var h_vec2 := rel_pos.cross(orb_vel)
				if h_vec2.length() > 1.0:
					desired_dir = -h_vec2.normalized()
			SASMode.TARGET:
				if target_burn_dir.length() > 0.1:
					desired_dir = target_burn_dir.normalized()
			SASMode.MANEUVER:
				if maneuver_burn_dir.length() > 0.1:
					desired_dir = maneuver_burn_dir.normalized()
			SASMode.AUTO_LAND:
				var v_rad: float = air_vel.dot(radial_up)
				var v_horiz := air_vel - radial_up * v_rad
				if v_horiz.length() > 1.2 and current_altitude_agl > 4.0:
					var brake_h := -v_horiz.normalized()
					var tilt_w: float = clampf(v_horiz.length() * 0.08, 0.05, 0.52)
					desired_dir = (radial_up + brake_h * tilt_w).normalized()
				else:
					desired_dir = radial_up

		ctrl_alpha = KSPPhysics.compute_sas_pid_accel(ship_basis, ang_vel, desired_dir, max_alpha_pitch, max_alpha_roll)
		ang_vel += ctrl_alpha * dt
		_last_ctrl_cmd = Vector3(
			clampf(ctrl_alpha.x / maxf(max_alpha_pitch, 0.5), -1.0, 1.0),
			clampf(ctrl_alpha.y / maxf(max_alpha_roll, 0.5), -1.0, 1.0),
			clampf(ctrl_alpha.z / maxf(max_alpha_pitch, 0.5), -1.0, 1.0)
		)
	else:
		_last_ctrl_cmd = Vector3.ZERO
		# Very gentle micro-damping in free tumble (keeps uncontrolled ships realistically spinning!)
		ang_vel = ang_vel.lerp(Vector3.ZERO, minf(dt * 0.12, 1.0))

	# Consume EC proportional to reaction-wheel usage, and Monopropellant proportional to RCS rotation usage!
	var ctrl_effort: float = clampf(ctrl_alpha.length() / maxf(max_alpha_pitch, 0.5), 0.0, 1.0)
	if rw_avail > 0.1 and ctrl_effort > 0.02:
		electric_charge = maxf(0.0, electric_charge - ctrl_effort * 0.22 * dt)
	var rcs_rot_activity: float = 0.0
	if rcs_avail > 0.1 and ctrl_effort > 0.05:
		rcs_rot_activity = ctrl_effort
		monopropellant = maxf(0.0, monopropellant - rcs_rot_activity * float(rcs_part_count) * 0.11 * dt)

	ang_vel = ang_vel.limit_length(2.4)
	# Integrate local angular velocity onto ship_basis
	if ang_vel.length() > 1e-5:
		ship_basis = ship_basis.rotated(ship_basis.x, ang_vel.x * dt)
		ship_basis = ship_basis.rotated(ship_basis.y, ang_vel.y * dt)
		ship_basis = ship_basis.rotated(ship_basis.z, ang_vel.z * dt)
		ship_basis = ship_basis.orthonormalized()
	return rcs_rot_activity


func _steer_nose_toward(target_world_dir: Vector3, strength: float, dt: float) -> void:
	var cur_up: Vector3 = ship_basis.y
	var axis := cur_up.cross(target_world_dir)
	var sin_a: float = axis.length()
	var cos_a: float = clampf(cur_up.dot(target_world_dir), -1.0, 1.0)
	if sin_a < 1e-4:
		if cos_a < -0.99:
			ship_basis = ship_basis.rotated(ship_basis.x, clampf(strength * dt, 0.0, 0.08)).orthonormalized()
		return
	var angle: float = atan2(sin_a, cos_a)
	var step_a: float = minf(angle, angle * strength * dt)
	ship_basis = ship_basis.rotated(axis / sin_a, step_a).orthonormalized()


func _align_basis_up(b: Basis, target_up: Vector3) -> Basis:
	var new_y := target_up.normalized()
	var new_x := b.x - new_y * b.x.dot(new_y)
	if new_x.length() < 0.01:
		new_x = new_y.cross(Vector3.FORWARD)
	new_x = new_x.normalized()
	var new_z := new_x.cross(new_y).normalized()
	return Basis(new_x, new_y, new_z).orthonormalized()


func _init_resource_pools() -> void:
	max_electric_charge = 150.0
	max_ablator = 0.0
	max_monopropellant = 0.0
	for p in live_parts:
		if p["decoupled"]:
			continue
		var def: Dictionary = p["def"]
		var role: String = def.get("part_role", "")
		var ptype: String = str(p["type"])
		if def.get("is_pod", false) or role == "command":
			max_electric_charge += 120.0
			max_monopropellant += 20.0
		var ec_bonus: float = float(def.get("elec_charge", 0.0))
		if ec_bonus > 0.0:
			max_electric_charge += ec_bonus
		elif role == "battery" or role == "utility":
			max_electric_charge += 250.0
		if role == "heat_shield":
			max_ablator += 200.0
		if ptype == "rcs_tank":
			max_monopropellant += 120.0
		elif ptype == "rcs_block":
			max_monopropellant += 25.0
	electric_charge = max_electric_charge
	ablator_remaining = max_ablator
	monopropellant = max_monopropellant


func _step_electric_charge(dt: float, dominant_body: CelestialBody, sun_pos_d: PackedFloat64Array) -> void:
	var gen: float = 0.0
	var drain: float = 0.05 # Baseline avionics draw
	if sas_enabled and state == VesselState.FLYING:
		drain += 0.24 + ang_vel.length() * 0.30
	if antennas_deployed and antenna_anim > 0.5 and intact_antenna_count > 0:
		drain += 0.06 * float(intact_antenna_count)

	# Engine alternator charges batteries while liquid engines fire!
	if active_thrust_kn > 5.0:
		gen += clampf(active_thrust_kn * 0.03, 0.8, 12.0)

	# Continuous PB-NUK Radioisotope RTG nuclear power (works even in deep space & planet eclipse!)
	var solar_power_w: float = 0.0
	for p in live_parts:
		if p["decoupled"]:
			continue
		var ptype: String = str(p["type"])
		var role: String = p["def"].get("part_role", "")
		if ptype == "rtg_generator":
			gen += 1.65
		elif (role == "solar_panel" or role == "solar") and (float(p.get("part_anim", 0.0)) > 0.5 or (solar_deployed and solar_anim > 0.5 and bool(p.get("part_deployed", true)))):
			solar_power_w += 11.0 if ptype == "solar_gigantor" else 4.5

	# Solar panel inverse-square flux with real planetary eclipse check!
	in_eclipse = false
	var sun_d := sun_pos_d if sun_pos_d.size() == 3 else OrbitalMath.v64(0.0, 0.0, 0.0)
	var to_sun := OrbitalMath.to_vec3(OrbitalMath.sub64(sun_d, pos_d))
	var sun_dist := maxf(to_sun.length(), 1.0e6)
	var sun_dir := to_sun / sun_dist
	if dominant_body != null and not dominant_body.is_star:
		var rel_body := OrbitalMath.to_vec3(OrbitalMath.sub64(pos_d, dominant_body.pos_d))
		var proj := rel_body.dot(sun_dir)
		if proj < 0.0:
			var perp_sq := maxf(rel_body.length_squared() - proj * proj, 0.0)
			if perp_sq < dominant_body.radius * dominant_body.radius * 0.98:
				in_eclipse = true
	var ref_au := 22660.0 * 12000.0
	last_solar_flux = 0.0 if in_eclipse else clampf(pow(ref_au / sun_dist, 2.0), 0.08, 6.0)
	if solar_power_w > 0.1 and not in_eclipse:
		gen += solar_power_w * last_solar_flux

	net_ec_rate = gen - drain
	electric_charge = clampf(electric_charge + net_ec_rate * minf(dt, 1.5), 0.0, max_electric_charge)
	if electric_charge <= 0.01 and sas_enabled and not (rcs_enabled and has_rcs and monopropellant > 0.01):
		sas_enabled = false
		emit_signal("status_message", "Electric Charge depleted! Deploy Solar Arrays [U], enable RCS [R], or fire engines.")


func _update_rcs_puffs(intensity: float) -> void:
	rcs_puff_intensity = intensity
	var jitter: float = 0.88 + 0.24 * sin(float(Time.get_ticks_msec()) * 0.065)
	for p in live_parts:
		if p["decoupled"]:
			continue
		var rig = p.get("rcs_puff_root")
		if rig is Node3D:
			var part_on: bool = bool(p.get("rcs_part_enabled", true)) and float(p.get("rcs_thrust_limit", 1.0)) > 0.02
			rig.visible = part_on and intensity > 0.04
			if rig.visible:
				var sc: float = clampf(intensity * float(p.get("rcs_thrust_limit", 1.0)) * jitter, 0.25, 1.25)
				rig.scale = Vector3(sc, sc, sc)
				var mat = p.get("rcs_puff_mat")
				if mat is StandardMaterial3D:
					mat.albedo_color = Color(0.74, 0.92, 1.0, clampf(intensity * 0.44, 0.0, 0.48))


func _step_antenna_aero_breakage() -> void:
	if not has_antennas:
		return
	var snapped_any: bool = false
	for p in live_parts:
		if p["decoupled"] or bool(p.get("antenna_broken", false)):
			continue
		var def: Dictionary = p["def"]
		if not bool(def.get("is_antenna", false)):
			continue
		if not bool(p.get("part_deployed", false)) or float(p.get("part_anim", 0.0)) <= 0.35:
			continue
		var break_q: float = float(def.get("break_q_kpa", 15.0))
		if current_dyn_pressure_kpa > break_q:
			p["antenna_broken"] = true
			p["part_deployed"] = false
			p["part_anim"] = 0.0
			snapped_any = true
			var rig: Dictionary = p.get("antenna_rig", {})
			if not rig.is_empty():
				AntennaRig.apply_pose(rig, 0.0, true)
			SoundManager.play_sfx("decouple", -5.0, 1.45)
			emit_signal("status_message", "%s snapped off by aerodynamic pressure (Q=%.1f kPa)! Fold antennas [C] in atmosphere!" % [
				str(def.get("short_name", "Antenna")), current_dyn_pressure_kpa
			])
	if snapped_any:
		_sync_aggregate_deploy_flags()


func _sync_aggregate_deploy_flags() -> void:
	intact_antenna_count = 0
	broken_antenna_count = 0
	var any_ant_open: bool = false
	var any_sol_open: bool = false
	var any_leg_open: bool = false
	for p in live_parts:
		if p["decoupled"]:
			continue
		var def: Dictionary = p["def"]
		var role: String = str(def.get("part_role", ""))
		if bool(def.get("is_antenna", false)):
			if bool(p.get("antenna_broken", false)):
				broken_antenna_count += 1
			else:
				intact_antenna_count += 1
				if bool(p.get("part_deployed", false)):
					any_ant_open = true
		elif role == "solar_panel":
			if bool(p.get("part_deployed", false)):
				any_sol_open = true
		elif role == "landing_leg":
			if bool(p.get("part_deployed", false)):
				any_leg_open = true
	antennas_deployed = any_ant_open
	_prev_ant_dep = antennas_deployed
	solar_deployed = any_sol_open
	_prev_solar_dep = solar_deployed
	gear_deployed = any_leg_open
	_prev_gear_dep = gear_deployed


func _step_commnet(dominant_body: CelestialBody, terra_pos_d: PackedFloat64Array) -> void:
	var active_powers: Array[float] = []
	var has_active_relay: bool = false
	var has_stowed: bool = false
	for p in live_parts:
		if p["decoupled"] or bool(p.get("antenna_broken", false)):
			continue
		var def: Dictionary = p["def"]
		if not bool(def.get("is_antenna", false)):
			continue
		if bool(p.get("part_deployed", false)) and float(p.get("part_anim", 0.0)) > 0.60:
			active_powers.append(float(def.get("antenna_power_m", 1.0e6)))
			if bool(def.get("antenna_relay", false)):
				has_active_relay = true
		else:
			has_stowed = true
	var ref_terra_d: PackedFloat64Array = terra_pos_d
	if ref_terra_d.size() != 3 and dominant_body != null and str(dominant_body.id) == "terra":
		ref_terra_d = dominant_body.pos_d
	var res := AntennaRig.compute_commnet_link(
		pos_d, ref_terra_d, dominant_body, active_powers, has_active_relay, has_stowed
	)
	comm_signal_strength = float(res["signal"])
	comm_link_status = str(res["status"])
	comm_occluded = bool(res["occluded"])
	comm_range_m = float(res["range_m"])
	comm_distance_m = float(res["distance_m"])


func _animate_instruments(dt: float) -> void:
	# Propagate any external script writes to vessel-wide gear_deployed/solar_deployed/antennas_deployed
	if gear_deployed != _prev_gear_dep:
		_prev_gear_dep = gear_deployed
		for p in live_parts:
			if not p["decoupled"] and p["def"].get("part_role", "") == "landing_leg":
				p["part_deployed"] = gear_deployed
				if gear_anim >= 0.99 and gear_deployed: p["part_anim"] = 1.0
	if solar_deployed != _prev_solar_dep:
		_prev_solar_dep = solar_deployed
		for p in live_parts:
			if not p["decoupled"] and p["def"].get("part_role", "") == "solar_panel":
				p["part_deployed"] = solar_deployed
				if solar_anim >= 0.99 and solar_deployed: p["part_anim"] = 1.0
	if antennas_deployed != _prev_ant_dep:
		_prev_ant_dep = antennas_deployed
		for p in live_parts:
			if not p["decoupled"] and bool(p["def"].get("is_antenna", false)) and not bool(p.get("antenna_broken", false)):
				p["part_deployed"] = antennas_deployed
				if antenna_anim >= 0.99 and antennas_deployed: p["part_anim"] = 1.0

	var target_chute: float = 0.0
	if chute_state == ChuteState.SEMI_DEPLOYED:
		target_chute = 0.38
	elif chute_state == ChuteState.FULLY_DEPLOYED:
		target_chute = 1.0
	chute_inflate = move_toward(chute_inflate, target_chute, dt * (0.62 if chute_state == ChuteState.FULLY_DEPLOYED else 0.78))

	var max_leg_a: float = 0.0
	var max_sol_a: float = 0.0
	var max_ant_a: float = 0.0
	for p in live_parts:
		if p["decoupled"]:
			continue
		var def: Dictionary = p["def"]
		var role: String = str(def.get("part_role", ""))
		if p["leg_strut"] != null or role == "landing_leg":
			var lt: float = move_toward(float(p.get("part_anim", 0.0)), 1.0 if bool(p.get("part_deployed", false)) else 0.0, dt * 1.4)
			p["part_anim"] = lt
			max_leg_a = maxf(max_leg_a, lt)
			if p["leg_strut"] != null:
				var ls: Node3D = p["leg_strut"]
				var s_t: float = lt * lt * (3.0 - 2.0 * lt)
				ls.rotation_degrees.z = lerpf(152.0, 0.0, s_t)
		if p["solar_wing"] != null or role == "solar_panel":
			var st: float = move_toward(float(p.get("part_anim", 0.0)), 1.0 if bool(p.get("part_deployed", false)) else 0.0, dt * 1.1)
			p["part_anim"] = st
			max_sol_a = maxf(max_sol_a, st)
			if p["solar_wing"] != null:
				var sw: Node3D = p["solar_wing"]
				var s_s: float = st * st * (3.0 - 2.0 * st)
				sw.scale.x = lerpf(0.06, 1.0, s_s)
		if bool(def.get("is_antenna", false)):
			var broken: bool = bool(p.get("antenna_broken", false))
			var at_tgt: float = 1.0 if (bool(p.get("part_deployed", false)) and not broken) else 0.0
			var at: float = 0.0 if broken else move_toward(float(p.get("part_anim", 0.0)), at_tgt, dt * 0.54)
			p["part_anim"] = at
			if not broken:
				max_ant_a = maxf(max_ant_a, at)
			var arig = p.get("antenna_rig")
			if arig is Dictionary and not arig.is_empty():
				AntennaRig.apply_pose(arig, at, broken)
		if p["chute_canopy"] != null:
			var cc: Node3D = p["chute_canopy"]
			cc.visible = chute_inflate > 0.02 and bool(p.get("active", false))
			if cc.visible:
				if chute_state == ChuteState.SEMI_DEPLOYED:
					# Narrow elongated KSP drogue streamer silhouette before full inflation!
					var semi_t: float = clampf(chute_inflate / 0.38, 0.0, 1.0)
					var w_sc: float = lerpf(0.06, 0.32, semi_t)
					var h_sc: float = lerpf(0.16, 1.08, semi_t)
					cc.scale = Vector3(w_sc, h_sc, w_sc)
				else:
					# Smooth blossom from narrow drogue (0.38) -> full billowed wide recovery canopy (1.0)!
					var full_t: float = clampf((chute_inflate - 0.38) / 0.62, 0.0, 1.0)
					var w_sc2: float = lerpf(0.32, 1.0, full_t)
					var h_sc2: float = lerpf(1.08, 1.0, full_t)
					cc.scale = Vector3(w_sc2, h_sc2, w_sc2)
	gear_anim = max_leg_a
	solar_anim = max_sol_a
	antenna_anim = max_ant_a


# ---------------------------------------------------------------------------
# KSP In-Flight Right-Click Part Action Window (PAW) API & Analytical 3D Picker
# ---------------------------------------------------------------------------

func get_part_by_uid(uid: int) -> Dictionary:
	for p in live_parts:
		if not p["decoupled"] and int(p["uid"]) == uid:
			return p
	return {}


func pick_part_from_ray(ray_origin: Vector3, ray_dir: Vector3) -> Dictionary:
	## Fast analytical Ray-vs-OBB picker across all attached 3D parts (zero physics-body overhead!).
	var best_part: Dictionary = {}
	var best_dist: float = INF
	var rdir_n := ray_dir.normalized()
	for p in live_parts:
		if p["decoupled"]:
			continue
		var pnode: Node3D = p.get("node")
		if pnode == null or not is_instance_valid(pnode) or not pnode.visible:
			continue
		var def: Dictionary = p["def"]
		var h: float = maxf(float(def.get("height", 0.6)), 0.28)
		var r: float = maxf(float(def.get("radius", 0.35)), 0.16)
		var bmin: Vector3
		var bmax: Vector3
		if str(def.get("attach_mode", "stack")) == "radial":
			var out_x: float = maxf(float(def.get("outboard_x", 0.28)), r)
			var anim_p: float = float(p.get("part_anim", 0.0))
			if str(def.get("part_role", "")) == "solar_panel":
				out_x += (3.8 if p["type"] == "solar_gigantor" else 1.55) * anim_p
			elif bool(def.get("is_antenna", false)) and not bool(p.get("antenna_broken", false)):
				out_x += (1.25 if str(def.get("antenna_anim_kind", "")) == "whip" else 0.52) * anim_p
			bmin = Vector3(-0.08, -h * 0.5 - 0.10, -r - 0.10)
			bmax = Vector3(out_x + 0.16, h * 0.5 + 0.10, r + 0.10)
		else:
			var pad_r: float = r + 0.07
			var top_y: float = h * 0.5 + 0.06
			if bool(def.get("is_antenna", false)) and not bool(p.get("antenna_broken", false)):
				top_y += 0.58
				pad_r = maxf(pad_r, lerpf(0.36, 0.76, float(p.get("part_anim", 0.0))))
			bmin = Vector3(-pad_r, -h * 0.5 - 0.06, -pad_r)
			bmax = Vector3(pad_r, top_y, pad_r)

		var inv_xf: Transform3D = pnode.global_transform.affine_inverse()
		var lo: Vector3 = inv_xf * ray_origin
		var ld: Vector3 = inv_xf.basis * rdir_n
		var t_hit: float = _ray_aabb_intersect(lo, ld, bmin, bmax)
		if t_hit >= 0.0:
			var hit_w: Vector3 = pnode.global_transform * (lo + ld * t_hit)
			var w_dist: float = ray_origin.distance_to(hit_w)
			# Small click preference for radial surface attachments so small antennas/solar on big tanks are easy to click!
			var score: float = w_dist - (0.35 if str(def.get("attach_mode", "")) == "radial" else 0.0)
			if score < best_dist:
				best_dist = score
				best_part = p
	return best_part


static func _ray_aabb_intersect(ro: Vector3, rd: Vector3, bmin: Vector3, bmax: Vector3) -> float:
	var tmin: float = -INF
	var tmax: float = INF
	for axis in range(3):
		var d: float = rd[axis]
		var o: float = ro[axis]
		if absf(d) < 1e-7:
			if o < bmin[axis] or o > bmax[axis]:
				return -1.0
		else:
			var t1: float = (bmin[axis] - o) / d
			var t2: float = (bmax[axis] - o) / d
			if t1 > t2:
				var tmp := t1; t1 = t2; t2 = tmp
			tmin = maxf(tmin, t1)
			tmax = minf(tmax, t2)
			if tmin > tmax:
				return -1.0
	if tmax < 0.0:
		return -1.0
	return tmin if tmin >= 0.0 else tmax


func paw_toggle_engine(uid: int) -> String:
	var p := get_part_by_uid(uid)
	if p.is_empty():
		return ""
	var role: String = str(p["def"].get("part_role", ""))
	if role == "liquid_engine":
		p["active"] = not bool(p["active"])
		if not bool(p["active"]) and p["exhaust_fx"] != null:
			p["exhaust_fx"].update_exhaust(0.0, 0.0)
		SoundManager.play_sfx("click", -8.0, 1.15 if bool(p["active"]) else 0.85)
		var msg := "%s: %s" % [p["def"]["short_name"], "ACTIVATED" if bool(p["active"]) else "SHUTDOWN"]
		emit_signal("status_message", msg)
		return msg
	elif role == "srb":
		if bool(p["active"]):
			return "SRBs cannot be shut down once ignited!"
		if float(p["fuel"]) <= 0.0001:
			return "SRB depleted!"
		p["active"] = true
		SoundManager.play_sfx("stage", -5.0, 1.15)
		var msg := "%s IGNITED!" % p["def"]["short_name"]
		emit_signal("status_message", msg)
		return msg
	return ""


func paw_set_thrust_limit(uid: int, lim: float) -> void:
	var p := get_part_by_uid(uid)
	if p.is_empty():
		return
	p["thrust_limit"] = clampf(lim, 0.0, 1.0)


func paw_toggle_gimbal_lock(uid: int) -> bool:
	var p := get_part_by_uid(uid)
	if p.is_empty():
		return false
	p["gimbal_locked"] = not bool(p.get("gimbal_locked", false))
	SoundManager.play_sfx("click", -9.0)
	emit_signal("status_message", "%s Gimbal: %s" % [p["def"]["short_name"], "LOCKED" if bool(p["gimbal_locked"]) else "FREE"])
	return bool(p["gimbal_locked"])


func paw_set_gimbal_limit(uid: int, lim: float) -> void:
	var p := get_part_by_uid(uid)
	if not p.is_empty():
		p["gimbal_limit"] = clampf(lim, 0.0, 1.0)


func paw_toggle_fuel_lock(uid: int) -> bool:
	var p := get_part_by_uid(uid)
	if p.is_empty():
		return false
	p["fuel_locked"] = not bool(p.get("fuel_locked", false))
	SoundManager.play_sfx("click", -9.0)
	emit_signal("status_message", "%s Propellant Flow: %s" % [p["def"]["short_name"], "LOCKED" if bool(p["fuel_locked"]) else "ENABLED"])
	return bool(p["fuel_locked"])


func paw_toggle_torque(uid: int) -> bool:
	var p := get_part_by_uid(uid)
	if p.is_empty():
		return false
	p["torque_enabled"] = not bool(p.get("torque_enabled", true))
	SoundManager.play_sfx("click", -9.0)
	emit_signal("status_message", "%s Reaction Wheel: %s" % [p["def"]["short_name"], "ACTIVE" if bool(p["torque_enabled"]) else "DISABLED"])
	return bool(p["torque_enabled"])


func paw_set_torque_limit(uid: int, lim: float) -> void:
	var p := get_part_by_uid(uid)
	if not p.is_empty():
		p["torque_limit"] = clampf(lim, 0.0, 1.0)


func paw_toggle_rcs_part(uid: int) -> bool:
	var p := get_part_by_uid(uid)
	if p.is_empty():
		return false
	p["rcs_part_enabled"] = not bool(p.get("rcs_part_enabled", true))
	_recompute_mass_and_bounds(false)
	SoundManager.play_sfx("click", -9.0)
	emit_signal("status_message", "%s Thruster Pod: %s" % [p["def"]["short_name"], "ENABLED" if bool(p["rcs_part_enabled"]) else "DISABLED"])
	return bool(p["rcs_part_enabled"])


func paw_set_rcs_limit(uid: int, lim: float) -> void:
	var p := get_part_by_uid(uid)
	if not p.is_empty():
		p["rcs_thrust_limit"] = clampf(lim, 0.0, 1.0)
		_recompute_mass_and_bounds(false)


func paw_toggle_antenna(uid: int) -> String:
	var p := get_part_by_uid(uid)
	if p.is_empty() or not bool(p["def"].get("is_antenna", false)):
		return ""
	if bool(p.get("antenna_broken", false)):
		var bmsg := "%s is broken (snapped by aerodynamic Q)!" % p["def"]["short_name"]
		emit_signal("status_message", bmsg)
		return bmsg
	p["part_deployed"] = not bool(p.get("part_deployed", false))
	_sync_aggregate_deploy_flags()
	SoundManager.play_sfx("gear", -7.5, 1.32 if bool(p["part_deployed"]) else 0.88)
	var msg := "%s: %s" % [p["def"]["short_name"], "UNFOLDING" if bool(p["part_deployed"]) else "FOLDING"]
	emit_signal("status_message", msg)
	return msg


func paw_toggle_solar(uid: int) -> String:
	var p := get_part_by_uid(uid)
	if p.is_empty() or str(p["def"].get("part_role", "")) != "solar_panel":
		return ""
	p["part_deployed"] = not bool(p.get("part_deployed", false))
	_sync_aggregate_deploy_flags()
	SoundManager.play_sfx("gear", -8.0, 1.32 if bool(p["part_deployed"]) else 0.90)
	var msg := "%s: %s" % [p["def"]["short_name"], "EXTENDING" if bool(p["part_deployed"]) else "RETRACTING"]
	emit_signal("status_message", msg)
	return msg


func paw_toggle_leg(uid: int) -> String:
	var p := get_part_by_uid(uid)
	if p.is_empty() or str(p["def"].get("part_role", "")) != "landing_leg":
		return ""
	p["part_deployed"] = not bool(p.get("part_deployed", false))
	_sync_aggregate_deploy_flags()
	SoundManager.play_sfx("gear", -6.0, 1.05 if bool(p["part_deployed"]) else 0.85)
	var msg := "%s: %s" % [p["def"]["short_name"], "DEPLOYING" if bool(p["part_deployed"]) else "RETRACTING"]
	emit_signal("status_message", msg)
	return msg


func paw_set_chute_params(uid: int, min_atm: float, full_alt: float) -> void:
	var p := get_part_by_uid(uid)
	if p.is_empty():
		return
	p["chute_min_pressure"] = clampf(min_atm, 0.01, 0.50)
	p["chute_deploy_alt"] = clampf(full_alt, 200.0, 2500.0)


func paw_deploy_parachute(uid: int) -> String:
	var p := get_part_by_uid(uid)
	if p.is_empty() or str(p["def"].get("part_role", "")) != "parachute":
		return ""
	p["active"] = true
	if chute_state == ChuteState.STOWED or chute_state == ChuteState.CUT:
		chute_state = ChuteState.ARMED
	_step_parachute_state(current_atmo_density / 1.225, surface_speed)
	var msg := "%s ARMED / DEPLOYED!" % p["def"]["short_name"]
	emit_signal("status_message", msg)
	return msg


func paw_cut_parachute(uid: int) -> String:
	var p := get_part_by_uid(uid)
	if p.is_empty() or str(p["def"].get("part_role", "")) != "parachute":
		return ""
	p["active"] = false
	var any_active: bool = false
	for q in live_parts:
		if not q["decoupled"] and str(q["def"].get("part_role", "")) == "parachute" and bool(q["active"]):
			any_active = true
			break
	if not any_active:
		chute_state = ChuteState.CUT
		chutes_deployed = false
		chute_inflate = 0.0
	SoundManager.play_sfx("decouple", -6.0, 1.35)
	var msg := "%s CUT!" % p["def"]["short_name"]
	emit_signal("status_message", msg)
	return msg


func paw_decouple_part(uid: int, debris_parent: Node3D, origin_d: PackedFloat64Array) -> String:
	var p := get_part_by_uid(uid)
	if p.is_empty():
		return ""
	var role: String = str(p["def"].get("part_role", ""))
	if role == "decoupler":
		p["active"] = true
		_detach_lower_stage(float(p["local_pos"].y) + 0.05, debris_parent, origin_d)
		_prune_detached_links()
		SoundManager.play_sfx("stage", -3.0, 0.92)
		var msg := "%s DECOUPLED!" % p["def"]["short_name"]
		emit_signal("status_message", msg)
		return msg
	elif role == "radial_decoupler":
		p["active"] = true
		_detach_radial_boosters([uid], debris_parent, origin_d)
		_prune_detached_links()
		SoundManager.play_sfx("stage", -3.0, 1.05)
		var msg := "%s DETACHED!" % p["def"]["short_name"]
		emit_signal("status_message", msg)
		return msg
	elif str(p["type"]) == "launch_clamp":
		p["decoupled"] = true
		p["active"] = true
		var pn: Node3D = p["node"]
		if pn != null and pn.get_parent() == vessel_root:
			vessel_root.remove_child(pn)
			pn.queue_free()
		_recompute_mass_and_bounds(false)
		SoundManager.play_sfx("stage", -4.0, 1.1)
		var msg := "Launch Clamp RELEASED!"
		emit_signal("status_message", msg)
		return msg
	return ""


func paw_deploy_fairing(uid: int, debris_parent: Node3D, origin_d: PackedFloat64Array) -> String:
	var p := get_part_by_uid(uid)
	if p.is_empty() or str(p["type"]) != "fairing_base":
		return ""
	if not bool(p.get("fairing_built", false)) or bool(p.get("fairing_jettisoned", false)):
		return "Fairing already deployed."
	p["fairing_jettisoned"] = true
	var fnode = p.get("fairing_node")
	if fnode is Node3D and is_instance_valid(fnode):
		var fn := fnode as Node3D
		if fn.get_parent() != null:
			fn.get_parent().remove_child(fn)
		var droot := Node3D.new()
		droot.name = "DetachedFairing_%d" % uid
		droot.position = OrbitalMath.to_vec3(OrbitalMath.sub64(pos_d, origin_d))
		droot.basis = ship_basis
		debris_parent.add_child(droot)
		var dscale := Node3D.new()
		dscale.scale = Vector3.ONE * VESSEL_SCALE
		droot.add_child(dscale)
		fn.position = p["local_pos"]
		dscale.add_child(fn)
		var sep_v := ship_basis.x * 4.0 + ship_basis.y * 1.5
		detached_debris.append({
			"node": droot,
			"pos_d": pos_d.duplicate(),
			"vel_d": OrbitalMath.add64(vel_d, OrbitalMath.v64(sep_v.x, sep_v.y, sep_v.z)),
			"ang_vel": Vector3(0.4, 0.25, -0.5),
			"age": 0.0,
		})
	SoundManager.play_sfx("stage", -4.0, 1.25)
	var msg := "Payload Fairing JETTISONED!"
	emit_signal("status_message", msg)
	return msg


func _update_all_exhaust(level: float) -> void:
	for p in live_parts:
		if p["exhaust_fx"] != null:
			p["exhaust_fx"].update_exhaust(level, current_atmo_density)


func _step_debris(dt: float, body: CelestialBody, origin_d: PackedFloat64Array) -> void:
	var kept: Array[Dictionary] = []
	for d in detached_debris:
		d["age"] = float(d["age"]) + dt
		if float(d["age"]) > 28.0:
			d["node"].queue_free()
			continue
		var rel := OrbitalMath.to_vec3(OrbitalMath.sub64(d["pos_d"], body.pos_d))
		var dist: float = maxf(rel.length(), 100.0)
		var g_v := -(rel / dist) * (body.mu / (dist * dist))
		d["vel_d"] = OrbitalMath.add64(d["vel_d"], OrbitalMath.v64(g_v.x * dt, g_v.y * dt, g_v.z * dt))
		d["pos_d"] = OrbitalMath.add64(d["pos_d"], OrbitalMath.scale64(d["vel_d"], dt))
		var nd: Node3D = d["node"]
		nd.position = OrbitalMath.to_vec3(OrbitalMath.sub64(d["pos_d"], origin_d))
		var av: Vector3 = d["ang_vel"]
		nd.basis = nd.basis.rotated(nd.basis.x, av.x * dt).rotated(nd.basis.z, av.z * dt).orthonormalized()
		kept.append(d)
	detached_debris = kept
