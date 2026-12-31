extends Node3D

## Shared state and self-contained helpers of RocketVessel (see rocket_vessel.gd).
## Nothing here may call a function that lives only in rocket_vessel.gd.

const KSPPhysics := preload("res://scripts/flight/ksp_physics.gd")

const OceanPhysics := preload("res://scripts/flight/ocean_physics.gd")

const AntennaRig := preload("res://scripts/flight/antenna_rig.gd")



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

var hull_volume_m3: float = 1.0 # design-scale volume, matched to part masses

var hull_float_radius_m: float = 1.6 # body radius without fins, legs and panels

var _water_time: float = 0.0

var water_submerged_frac: float = 0.0

var water_speed: float = 0.0

var current_wave_height: float = 0.0

var current_wave_normal: Vector3 = Vector3.UP

var splash_planet_pos: Vector3 = Vector3.ZERO

var splash_age: float = 99.0

var splash_amp: float = 0.0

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
	var vol: float = 0.0
	var body_r: float = 0.625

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
			var rb: float = float(def.get("bottom_radius", pr))
			var rt: float = float(def.get("top_radius", pr))
			vol += PI * half_h * 2.0 * (rb * rb + rb * rt + rt * rt) / 3.0
			if role not in ["fin", "solar_panel", "science_dish"] and p["type"] != "rcs_block" and not bool(def.get("is_antenna", false)):
				body_r = maxf(body_r, rad_xz + pr)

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
	hull_volume_m3 = maxf(vol, 0.3)
	hull_float_radius_m = body_r * VESSEL_SCALE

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
