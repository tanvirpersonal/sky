class_name RocketVessel
extends Node3D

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

enum VesselState { LANDED, FLYING, CRASHED }
enum SASMode { OFF, STAB, PROGRADE, RETROGRADE, RADIAL_OUT, TARGET, AUTO_LAND, MANEUVER }

# 64-bit universal position & velocity in Solar System coordinates
var pos_d: PackedFloat64Array = OrbitalMath.v64(0.0, 0.0, 0.0)
var vel_d: PackedFloat64Array = OrbitalMath.v64(0.0, 0.0, 0.0)

var ship_basis: Basis = Basis.IDENTITY
var ang_vel: Vector3 = Vector3.ZERO # Local angular velocity (rad/s)

var state: VesselState = VesselState.LANDED
var landed_body: CelestialBody = null
var landed_local_dir: Vector3 = Vector3.UP # Unit normal on landed body

# Flight controls
var throttle: float = 0.0
var sas_enabled: bool = true
var sas_mode: SASMode = SASMode.STAB
var submerged := 0.0 # share of the craft under water
var _calm := 0.0 # seconds spent floating quietly
var _splash_reported := false
var current_stage: int = 0
var max_stage: int = 0

# Instrument deployment states
var gear_deployed: bool = false
var gear_anim: float = 0.0 # 0=stowed, 1=deployed
var solar_deployed: bool = false
var solar_anim: float = 0.0
var chutes_deployed: bool = false
var chute_inflate: float = 0.0

# Live telemetry computed each step
var total_mass: float = 1.0
var dry_mass: float = 1.0
var active_thrust_kn: float = 0.0
var max_available_thrust_kn: float = 0.0
var total_liquid_fuel: float = 0.0
var max_liquid_fuel: float = 0.0
var total_solid_fuel: float = 0.0
var max_solid_fuel: float = 0.0
var remaining_dv: float = 0.0
var current_atmo_density: float = 0.0
var current_altitude_asl: float = 0.0
var current_altitude_agl: float = 0.0
var current_g_force: float = 1.0
var reentry_heat: float = 0.0
var current_mach: float = 0.0
var current_dyn_pressure_kpa: float = 0.0
var current_skin_temp_k: float = 288.0
var max_skin_temp_k: float = 2200.0
var active_isp_vac: float = 310.0

# Electric Charge (EC) & Solar Flux / Eclipse system
var electric_charge: float = 200.0
var max_electric_charge: float = 200.0
var net_ec_rate: float = 0.0
var in_eclipse: bool = false

# Heat Shield Ablator thermal protection
var ablator_remaining: float = 0.0
var max_ablator: float = 0.0
var heat_shield_aligned: bool = false

var has_landing_legs: bool = false
var has_parachutes: bool = false
var has_solar_panels: bool = false
var has_science_dish: bool = false

# Live assembled part instances
# Each dict: { uid, type, def, node, local_pos, rot_y, stage, fuel, max_fuel, active, decoupled,
#              exhaust_fx, leg_strut, solar_wing, chute_canopy }
var live_parts: Array[Dictionary] = []
var detached_debris: Array[Dictionary] = [] # { node, pos_d, vel_d, ang_vel, age }

var vessel_root: Node3D
var reentry_glow_mesh: MeshInstance3D
var reentry_mat: ShaderMaterial
var _model_cache: Dictionary = {}
var _bottom_y_no_legs: float = -1.0
var _bottom_y_with_legs: float = -1.0
var _com_y: float = 0.0
var _manual_input: Vector3 = Vector3.ZERO
var _last_launch_time: float = 0.0
var _ever_launched: bool = false


func build_from_blueprint(blueprint: Dictionary) -> void:
	if vessel_root != null:
		vessel_root.queue_free()
	vessel_root = Node3D.new()
	vessel_root.name = "VesselPartsRoot"
	add_child(vessel_root)

	live_parts.clear()
	max_stage = 0
	current_stage = 0
	gear_deployed = false
	gear_anim = 0.0
	solar_deployed = false
	solar_anim = 0.0
	chutes_deployed = false
	chute_inflate = 0.0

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
		if ptype == "fairing_base" and bool(entry.get("fairing_built", false)):
			var fh: float = float(entry.get("fairing_height", 4.2))
			var fr: float = float(entry.get("fairing_radius", 1.05))
			var ft: float = float(entry.get("fairing_taper", 0.42))
			pnode.add_child(PartCatalog.build_fairing_shell(float(def.get("radius", 0.94)), fr, fh, ft, false))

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

		var chute_canopy: Node3D = null
		if role == "parachute":
			chute_canopy = _instantiate_glb("res://assets/models/parts/part_parachute_canopy.glb")
			if chute_canopy != null:
				chute_canopy.position = Vector3(0.0, 0.22, 0.0)
				chute_canopy.scale = Vector3(0.01, 0.01, 0.01)
				chute_canopy.visible = false
				pnode.add_child(chute_canopy)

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
			"thrust_limit": tlim,
			"active": false,
			"decoupled": false,
			"nozzle_heat": 0.0,
			"nozzle_glow_mat": nozzle_glow_mat,
			"exhaust_fx": fx,
			"leg_strut": leg_strut,
			"solar_wing": solar_wing,
			"chute_canopy": chute_canopy,
		})

	# Render saved EAS-4 Strut Connectors & FTX-2 Fuel Ducts!
	for lk in blueprint.get("links", []):
		var sa: Array = lk.get("start", [0, 0, 0])
		var ea: Array = lk.get("end", [0, 0, 0])
		var p0 := Vector3(float(sa[0]), float(sa[1]), float(sa[2]))
		var p1 := Vector3(float(ea[0]), float(ea[1]), float(ea[2]))
		vessel_root.add_child(PartCatalog.build_compound_link_mesh(p0, p1, lk.get("kind", "strut") == "fuel"))

	# Reentry bow-shock plasma & Mach vapor shader shell (dynamically aligns to airflow!)
	reentry_glow_mesh = MeshInstance3D.new()
	var rm := CylinderMesh.new()
	rm.top_radius = 0.28
	rm.bottom_radius = 2.05
	rm.height = 4.4
	rm.radial_segments = 28
	rm.rings = 8
	reentry_glow_mesh.mesh = rm
	reentry_mat = ShaderMaterial.new()
	reentry_mat.shader = load("res://assets/shaders/reentry_plasma.gdshader")
	reentry_glow_mesh.material_override = reentry_mat
	reentry_glow_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	reentry_glow_mesh.visible = false
	vessel_root.add_child(reentry_glow_mesh)

	_recompute_mass_and_bounds(true)
	_init_resource_pools()


func _instantiate_glb(path: String) -> Node3D:
	if not _model_cache.has(path):
		if not ResourceLoader.exists(path):
			return null
		_model_cache[path] = load(path)
	var sc = _model_cache[path]
	return sc.instantiate() as Node3D if (sc is PackedScene) else null


## Recalculates Center of Mass, total/dry/fuel mass, instrument flags, and lowest touchdown Y!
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

	has_landing_legs = false
	has_parachutes = false
	has_solar_panels = false
	has_science_dish = false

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
		if role == "landing_leg":
			has_landing_legs = true
			min_y_leg = minf(min_y_leg, py - 1.36) # Deployed footpad tip reaches 1.36m below mount!
		else:
			var half_h: float = float(def.get("height", 1.0)) * 0.5
			min_y_no_leg = minf(min_y_no_leg, py - half_h)
			min_y_leg = minf(min_y_leg, py - half_h)
			max_y = maxf(max_y, py + half_h)

		if role == "parachute":
			has_parachutes = true
		elif role == "solar_panel":
			has_solar_panels = true
		elif role == "science_dish":
			has_science_dish = true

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
		min_y_no_leg -= new_com
		min_y_leg -= new_com
		max_y -= new_com
		_com_y = 0.0

	_bottom_y_no_legs = min_y_no_leg if min_y_no_leg < INF else -1.0
	_bottom_y_with_legs = min_y_leg if min_y_leg < INF else _bottom_y_no_legs
	if reentry_glow_mesh != null and max_y > -INF:
		reentry_glow_mesh.position = Vector3(0.0, max_y - 0.6, 0.0)


func get_lowest_local_y() -> float:
	if has_landing_legs and gear_anim > 0.55:
		return _bottom_y_with_legs
	return _bottom_y_no_legs


## Places the rocket standing upright on Terra's Launch Pad deck!
func place_on_launchpad(terra: CelestialBody) -> void:
	state = VesselState.LANDED
	landed_body = terra
	landed_local_dir = CelestialBody.LAUNCHPAD_NORMAL
	_ever_launched = false
	throttle = 0.0
	ang_vel = Vector3.ZERO
	ship_basis = Basis.IDENTITY # +Y straight up matching Terra's North Pole Launchpad!

	var pad_surf_r: float = terra.get_surface_radius(landed_local_dir) + 0.04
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
				if current_atmo_density > 0.008:
					p["active"] = true
					did_chute = true
					chutes_deployed = true
					activated_names.append("Parachute")
				else:
					emit_signal("status_message", "Parachute armed! Waiting for atmosphere...")
					return
			else:
				p["active"] = true
				did_engine = true
				var sn: String = p["def"]["short_name"]
				if not activated_names.has(sn):
					activated_names.append(sn)

	# Physically separate radial booster cores attached to fired Radial Decouplers!
	if radial_dec_uids.size() > 0:
		_detach_radial_boosters(radial_dec_uids, debris_parent, origin_d)
		SoundManager.play_sfx("stage", -3.0, 1.05)

	# Physically separate everything at or below the stack decoupler into a tumbling DebrisStage!
	if did_decouple:
		_detach_lower_stage(decoupler_cut_y + 0.05, debris_parent, origin_d)
		SoundManager.play_sfx("stage", -3.0, 0.92)

	if did_chute:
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

		var mean_local := Vector3.ZERO
		for sp in subtree:
			sp["decoupled"] = true
			sp["active"] = false
			if sp["exhaust_fx"] != null:
				sp["exhaust_fx"].update_exhaust(0.0, 0.0)
			mean_local += sp["local_pos"]
			var pn: Node3D = sp["node"]
			vessel_root.remove_child(pn)
			droot.add_child(pn)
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
			debris_root.add_child(pnode)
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
	SoundManager.play_sfx("gear", -6.0, 1.05 if gear_deployed else 0.85)
	emit_signal("status_message", "Landing Legs: " + ("DEPLOYING" if gear_deployed else "RETRACTING"))


func toggle_solar() -> void:
	if not has_solar_panels:
		return
	solar_deployed = not solar_deployed
	SoundManager.play_sfx("gear", -8.0, 1.35)
	emit_signal("status_message", "Solar Arrays: " + ("EXTENDED" if solar_deployed else "RETRACTED"))


func deploy_parachutes() -> void:
	if not has_parachutes:
		emit_signal("status_message", "No Parachute installed on this rocket!")
		return
	if chutes_deployed:
		return
	if current_atmo_density < 0.006:
		emit_signal("status_message", "Too high / vacuum! Enter atmosphere to deploy Parachutes.")
		return
	chutes_deployed = true
	for p in live_parts:
		if not p["decoupled"] and p["def"].get("part_role") == "parachute":
			p["active"] = true
	SoundManager.play_sfx("chute", -4.0)
	emit_signal("status_message", "Parachutes DEPLOYED!")


func set_manual_control(pitch: float, yaw: float, roll: float) -> void:
	_manual_input = Vector3(pitch, roll, yaw)


## Main physics step called from FlightController (supports 1x physics & high-speed orbital Time Warp!).
func step_physics(dt: float, warp: float, dominant_body: CelestialBody, target_burn_dir: Vector3,
		origin_d: PackedFloat64Array, fx_parent: Node3D, maneuver_burn_dir: Vector3 = Vector3.ZERO, sun_pos_d: PackedFloat64Array = PackedFloat64Array()) -> void:
	if state == VesselState.CRASHED:
		SoundManager.stop_engine()
		return

	# Animate Blender articulated parts (Landing Legs, Solar Wings, Parachute Canopy)
	_animate_instruments(minf(dt, 0.05))

	# Update detached stage debris
	_step_debris(minf(dt, 0.05), dominant_body, origin_d)

	# Compute relative state to dominant celestial body
	var rel_pos_d := OrbitalMath.sub64(pos_d, dominant_body.pos_d)
	var rel_vel_d := OrbitalMath.sub64(vel_d, dominant_body.vel_d)
	var rel_pos := OrbitalMath.to_vec3(rel_pos_d)
	var rel_vel := OrbitalMath.to_vec3(rel_vel_d)
	var dist_center: float = maxf(rel_pos.length(), 10.0)
	var radial_up := rel_pos / dist_center
	var surf_r: float = dominant_body.get_surface_radius(radial_up)
	current_altitude_asl = dist_center - dominant_body.radius
	current_altitude_agl = dist_center - surf_r + get_lowest_local_y()
	current_atmo_density = dominant_body.get_atmo_density(current_altitude_asl)

	# --- HIGH TIME WARP ON-RAILS PROPAGATION (warp > 1.5 and flying in space) ---
	if state == VesselState.FLYING and warp > 1.5:
		throttle = 0.0
		active_thrust_kn = 0.0
		_update_all_exhaust(0.0)
		SoundManager.stop_engine()
		# enough steps that each is a small fraction of the time one orbit takes at this height
		var turn_time: float = sqrt(pow(maxf(OrbitalMath.dist64(rel_pos_d, OrbitalMath.v64(0.0, 0.0, 0.0)), dominant_body.radius), 3.0) / dominant_body.mu)
		var substeps: int = clampi(int(ceil(dt / (turn_time * 0.05))), 12, 6000)
		var res := OrbitalMath.integrate_orbit_verlet(rel_pos_d, rel_vel_d, dominant_body.mu, dt, substeps)
		pos_d = OrbitalMath.add64(dominant_body.pos_d, res[0])
		vel_d = OrbitalMath.add64(dominant_body.vel_d, res[1])
		current_g_force = 0.0
		return

	# --- COMPUTE ACTIVE THRUST & BURN FUEL ---
	var thrust_kn: float = 0.0
	var max_thrust_kn: float = 0.0
	var active_isp_num: float = 0.0
	var active_isp_den: float = 0.0
	var ctrl_torque: float = 0.0
	var aero_stab: float = 0.0
	var drag_sum: float = 0.45
	var has_active_liq_eng: bool = false
	var lowest_liq_tank_y: float = INF

	# Find lowest attached fuel tanks to drain first (bottom-up staging!)
	var liq_tanks: Array[Dictionary] = []
	for p in live_parts:
		if p["decoupled"]:
			continue
		var def: Dictionary = p["def"]
		ctrl_torque += float(def.get("torque", 0.0))
		aero_stab += float(def.get("aero_stability", 0.0))
		drag_sum += float(def.get("drag_coeff", 0.15))
		if def.get("fuel_type") == "liquid" and float(p["fuel"]) > 0.0001:
			liq_tanks.append(p)
			lowest_liq_tank_y = minf(lowest_liq_tank_y, p["local_pos"].y)

	# AUTO_LAND smart descent throttle controller!
	if sas_enabled and sas_mode == SASMode.AUTO_LAND and state == VesselState.FLYING:
		_compute_autoland_throttle(dominant_body, radial_up, rel_vel)

	# Check active engines & SRBs
	var atmo_frac: float = clampf(current_atmo_density / 1.225, 0.0, 1.0)
	var liq_fuel_needed: float = 0.0

	for p in live_parts:
		if p["decoupled"]:
			continue
		var def: Dictionary = p["def"]
		var role: String = def.get("part_role", "")
		if role == "liquid_engine" and p["active"]:
			var t_lim: float = float(p.get("thrust_limit", 1.0))
			var t_max: float = float(def["thrust_kn"]) * t_lim
			max_thrust_kn += t_max
			if liq_tanks.size() > 0 and throttle > 0.005:
				has_active_liq_eng = true
				var f_kn: float = t_max * throttle
				var isp: float = lerpf(float(def["isp_vac"]), float(def["isp_atm"]), atmo_frac)
				var mdot: float = f_kn / maxf(isp * PartCatalog.G0, 1.0)
				liq_fuel_needed += mdot * dt
				thrust_kn += f_kn
				active_isp_num += f_kn
				active_isp_den += f_kn / maxf(isp, 1.0)
				if p["exhaust_fx"] != null:
					p["exhaust_fx"].update_exhaust(throttle * t_lim, current_atmo_density)
				p["nozzle_heat"] = minf(1.0, float(p.get("nozzle_heat", 0.0)) + dt * 0.45 * throttle * t_lim)
				# Visual Engine Gimbal Deflection (±5° based on steering input!)
				if p.get("model") is Node3D:
					var gm := p["model"] as Node3D
					var target_rx: float = clampf(-_manual_input.x * 0.09, -0.09, 0.09)
					var target_rz: float = clampf(_manual_input.z * 0.09, -0.09, 0.09)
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
			var ngm = p.get("nozzle_glow_mat")
			if ngm is StandardMaterial3D:
				var nh: float = float(p.get("nozzle_heat", 0.0))
				var glow_k: float = smoothstep(0.18, 1.0, nh)
				ngm.albedo_color = Color(1.0, lerpf(0.18, 0.48, glow_k), 0.04, glow_k * 0.42)
				ngm.emission = Color(1.0, lerpf(0.15, 0.46, glow_k), lerpf(0.02, 0.12, glow_k))
				ngm.emission_energy_multiplier = glow_k * 5.2
		elif role == "srb" and p["active"]:
			if float(p["fuel"]) > 0.0001:
				var s_lim: float = float(p.get("thrust_limit", 1.0))
				var f_kn: float = float(def["thrust_kn"]) * s_lim
				max_thrust_kn += f_kn
				var isp: float = lerpf(float(def["isp_vac"]), float(def["isp_atm"]), atmo_frac)
				var burn: float = (f_kn / maxf(isp * PartCatalog.G0, 1.0)) * dt
				p["fuel"] = maxf(0.0, float(p["fuel"]) - burn)
				thrust_kn += f_kn
				active_isp_num += f_kn
				active_isp_den += f_kn / maxf(isp, 1.0)
				if p["exhaust_fx"] != null:
					p["exhaust_fx"].update_exhaust(1.0, current_atmo_density)
			else:
				if p["exhaust_fx"] != null:
					p["exhaust_fx"].update_exhaust(0.0, current_atmo_density)

	# Drain liquid fuel cleanly from active tanks (bottom-most tanks first)
	if has_active_liq_eng and liq_fuel_needed > 0.0 and liq_tanks.size() > 0:
		liq_tanks.sort_custom(func(a, b): return a["local_pos"].y < b["local_pos"].y)
		var rem: float = liq_fuel_needed
		for tk in liq_tanks:
			if rem <= 0.0:
				break
			var take: float = minf(float(tk["fuel"]), rem)
			tk["fuel"] = float(tk["fuel"]) - take
			rem -= take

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

	# --- GRAVITY & SURFACE / LANDED STATE ---
	var g_accel_mag: float = dominant_body.mu / (dist_center * dist_center)
	var gravity_vec: Vector3 = -radial_up * g_accel_mag

	if state == VesselState.LANDED:
		# Stay firmly planted on landed_body unless upward thrust exceeds gravity!
		var thrust_up: float = (ship_basis.y * (thrust_kn / total_mass)).dot(radial_up)
		if thrust_up > g_accel_mag * 1.04:
			state = VesselState.FLYING
			_ever_launched = true
			_last_launch_time = Time.get_ticks_msec() * 0.001
			# Small upward liftoff kick so it clears pad cleanly
			var kick := radial_up * 0.8
			vel_d = OrbitalMath.add64(dominant_body.vel_d, OrbitalMath.v64(kick.x, kick.y, kick.z))
			emit_signal("status_message", "LIFTOFF from %s!" % dominant_body.display_name)
		else:
			# Keep locked to surface smoothly (also accommodates deploying/retracting legs!)
			var pad_extra: float = 0.04 if (dominant_body.id == "terra" and landed_local_dir.dot(CelestialBody.LAUNCHPAD_NORMAL) > 0.9997) else 0.0
			var target_r: float = dominant_body.get_surface_radius(landed_local_dir) + pad_extra - get_lowest_local_y()
			var r_v := landed_local_dir * target_r
			pos_d = OrbitalMath.add64(dominant_body.pos_d, OrbitalMath.v64(r_v.x, r_v.y, r_v.z))
			vel_d = dominant_body.vel_d.duplicate()
			ang_vel = Vector3.ZERO
			current_g_force = g_accel_mag / 9.81
			reentry_heat = 0.0
			if reentry_glow_mesh != null:
				reentry_glow_mesh.visible = false
			return

	# --- FLYING 6-DOF FORCES ---
	var thrust_accel: Vector3 = ship_basis.y * (thrust_kn / total_mass)

	# Atmospheric drag + parachute braking + KSP Physics.cfg-inspired Mach Condensation & Reentry Plasma!
	var speed: float = rel_vel.length()
	var drag_accel: Vector3 = Vector3.ZERO
	reentry_heat = 0.0
	current_mach = (speed / 340.0) if current_atmo_density > 0.0002 else 0.0
	current_dyn_pressure_kpa = 0.5 * current_atmo_density * speed * speed * 0.001

	# Skin temperature integration with real Heat Shield Ablator & Retrograde alignment check!
	var has_hs: bool = false
	for p in live_parts:
		if not p["decoupled"] and p["def"].get("part_role", "") == "heat_shield":
			has_hs = true
			break
	max_skin_temp_k = 3200.0 if has_hs else 2100.0
	var ambient_k: float = lerpf(4.0, 288.0, clampf(current_atmo_density / 1.225, 0.0, 1.0))
	var shock_k: float = ambient_k
	var aero_fx_strength: float = 0.0
	var thermal_blend: float = 0.0
	heat_shield_aligned = false

	if current_atmo_density > 0.0001 and speed > 0.1:
		var eff_cd: float = maxf(drag_sum, 0.25)
		var chute_area: float = 0.0
		if chutes_deployed and chute_inflate > 0.05:
			for p in live_parts:
				if not p["decoupled"] and p["active"] and p["def"].get("part_role") == "parachute":
					chute_area += float(p["def"].get("chute_drag", 110.0)) * chute_inflate
		# Aerodynamic drag acceleration F_d / m = 0.5 * rho * v^2 * CdA / (m * 1000kg)
		var drag_force_kn: float = 0.5 * current_atmo_density * speed * speed * (eff_cd * 0.008 + chute_area * 0.0065)
		var max_drag_accel: float = speed / maxf(dt, 0.005) * 0.85
		drag_accel = -rel_vel.normalized() * minf(drag_force_kn / total_mass, max_drag_accel)

		# Convective shock temperature & dual-regime Aero FX (white Mach cone -> orange bow-shock plasma)
		var raw_shock_k: float = ambient_k + 22.0 * pow(speed, 0.78) * pow(clampf(current_atmo_density, 0.0, 2.0), 0.44)
		var vel_dot_nose: float = ship_basis.y.dot(rel_vel / speed)
		heat_shield_aligned = has_hs and ablator_remaining > 0.05 and vel_dot_nose < -0.45
		if heat_shield_aligned and raw_shock_k > 650.0:
			var heat_flux: float = (raw_shock_k - 650.0) * 0.0045
			ablator_remaining = maxf(0.0, ablator_remaining - heat_flux * dt)
			shock_k = ambient_k + (raw_shock_k - ambient_k) * 0.24
		else:
			shock_k = raw_shock_k

		thermal_blend = clampf((current_mach - 2.4) / 1.35, 0.0, 1.0)
		var mach_cond: float = clampf((current_mach - 0.85) * 1.4, 0.0, 1.0) * smoothstep(0.08, 0.28, current_atmo_density)
		var plasma_str: float = clampf((current_mach - 2.1) * 0.55, 0.0, 1.0) * smoothstep(0.0015, 0.10, current_atmo_density)
		aero_fx_strength = clampf(maxf(mach_cond * 0.60, plasma_str), 0.0, 1.0)
		reentry_heat = clampf(plasma_str, 0.0, 1.0)

	var conv_rate: float = clampf(0.18 + current_atmo_density * 1.6, 0.08, 2.2)
	current_skin_temp_k = lerpf(current_skin_temp_k, shock_k, minf(dt * conv_rate, 1.0))

	if reentry_glow_mesh != null:
		reentry_glow_mesh.visible = aero_fx_strength > 0.04
		if reentry_glow_mesh.visible:
			reentry_mat.set_shader_parameter("intensity", aero_fx_strength)
			reentry_mat.set_shader_parameter("thermal_blend", thermal_blend)
			reentry_mat.set_shader_parameter("time_s", Time.get_ticks_msec() * 0.001)
			if speed > 5.0:
				var local_air: Vector3 = (ship_basis.inverse() * (rel_vel / speed)).normalized()
				reentry_glow_mesh.basis = _align_basis_up(Basis.IDENTITY, local_air)
				var lead_y: float = (_bottom_y_no_legs + 0.6) if local_air.y < -0.2 else (absf(_bottom_y_no_legs) * 0.8)
				reentry_glow_mesh.position = local_air * clampf(absf(lead_y) * 0.5, 0.4, 2.8)

	# Step Electric Charge (Solar 1/r^2 flux + Planet Eclipse shadow + Engine Alternator + SAS draw)
	_step_electric_charge(dt, dominant_body, sun_pos_d)

	# --- THE SEA: buoyancy, water drag and the splash ---
	var was_wet := submerged > 0.0
	var water_accel := Vector3.ZERO
	var sea := {"sub": 0.0}
	# the planet has already moved on this step and the craft has not: line them up again,
	# or the waterline is off by as much as the planet travels in one frame
	var level := OrbitalMath.to_vec3(OrbitalMath.add64(rel_pos_d, OrbitalMath.scale64(dominant_body.vel_d, dt)))
	var sea_up := level.normalized()
	var above: float = level.length() - dominant_body.radius
	if above < 60.0 and Water.is_sea(dominant_body, sea_up):
		sea = Water.push(live_parts, ship_basis, above, sea_up,
				g_accel_mag, Time.get_ticks_msec() * 0.001)
	submerged = sea["sub"]
	if submerged > 0.0:
		var hit: float = rel_vel.length()
		if not was_wet and hit > 2.0:
			var at := OrbitalMath.to_vec3(OrbitalMath.sub64(pos_d, origin_d)) - sea_up * above
			Water.splash(fx_parent, at, sea_up * dominant_body.radius, sea_up, hit, g_accel_mag)
			var limit: float = lerpf(Water.SAFE_FLAT, Water.SAFE_ENTRY, absf(ship_basis.y.dot(radial_up)))
			if hit > limit:
				_wreck(dominant_body, origin_d, fx_parent, hit)
				return
			SoundManager.play_sfx("landed", -6.0)
			chutes_deployed = false
			chute_inflate = 0.0
			emit_signal("status_message", "SPLASHDOWN at %.1f m/s" % hit)
		# water is far thicker than air: it soaks up speed and spin
		var damp: float = minf(sqrt(submerged) * (0.7 + 0.07 * rel_vel.length()), 0.8 / maxf(dt, 0.001))
		water_accel = radial_up * (float(sea["force"]) / total_mass) - rel_vel * damp
		var length: float = maxf(absf(_bottom_y_no_legs) * 2.0, 2.0)
		var turn: Vector3 = (sea["torque"] as Vector3) / (total_mass * (length * length / 12.0 + 1.0))
		ang_vel += (ship_basis.inverse() * turn) * dt
		ang_vel *= exp(-1.6 * sqrt(submerged) * dt)
		_calm = _calm + dt if rel_vel.length() < 1.0 else 0.0
		if _calm > 3.0 and _ever_launched and not _splash_reported:
			_splash_reported = true
			emit_signal("landed_safely", dominant_body, rel_vel.length())
	elif current_altitude_agl > 50.0:
		_splash_reported = false
		_calm = 0.0

	var total_accel: Vector3 = gravity_vec + thrust_accel + drag_accel + water_accel
	current_g_force = (thrust_accel + drag_accel).length() / 9.81

	# Symplectic Euler integration in 64-bit coordinates
	vel_d = OrbitalMath.add64(vel_d, OrbitalMath.v64(total_accel.x * dt, total_accel.y * dt, total_accel.z * dt))
	pos_d = OrbitalMath.add64(pos_d, OrbitalMath.scale64(vel_d, dt))

	# --- ATTITUDE TORQUE, AERODYNAMIC STABILITY & SAS ---
	_step_attitude(dt, ctrl_torque, aero_stab, radial_up, rel_vel, target_burn_dir, maneuver_burn_dir)

	# --- PLANETARY SURFACE TOUCHDOWN / CRASH CHECK ---
	var new_rel := OrbitalMath.to_vec3(OrbitalMath.sub64(pos_d, dominant_body.pos_d))
	var new_dist: float = new_rel.length()
	var new_up := new_rel / maxf(new_dist, 1.0)
	var pad_h: float = 0.04 if (dominant_body.id == "terra" and new_up.dot(CelestialBody.LAUNCHPAD_NORMAL) > 0.9997) else 0.0
	var ground_r: float = dominant_body.get_surface_radius(new_up) + pad_h
	# no ground under the sea until the bed; a floating craft may also bump a beach gently
	if Water.is_sea(dominant_body, new_up):
		var deep: float = dominant_body.radius - 40.0 - (new_dist + get_lowest_local_y())
		if deep > 0.0: # something heavier than water comes to rest on the sea bed
			pos_d = OrbitalMath.add64(pos_d, OrbitalMath.v64(new_up.x * deep, new_up.y * deep, new_up.z * deep))
			vel_d = dominant_body.vel_d.duplicate()
		return
	elif submerged > 0.02 and OrbitalMath.len64(OrbitalMath.sub64(vel_d, dominant_body.vel_d)) < 7.0:
		return
	var lowest_r: float = new_dist + get_lowest_local_y()

	if lowest_r <= ground_r:
		var new_rel_vel := OrbitalMath.to_vec3(OrbitalMath.sub64(vel_d, dominant_body.vel_d))
		var v_down: float = -new_rel_vel.dot(new_up)
		var v_total: float = new_rel_vel.length()
		var upright_dot: float = ship_basis.y.dot(new_up)

		# Safe landing speed window (generous when landing legs are deployed!)
		var safe_speed: float = 11.5 if (has_landing_legs and gear_anim > 0.6) else 7.2
		var recently_launched: bool = (Time.get_ticks_msec() * 0.001 - _last_launch_time) < 1.2

		# a gas giant has no ground: whatever sinks that deep is crushed
		if dominant_body.is_gas or ((not recently_launched) and (v_total > safe_speed or upright_dot < 0.45)):
			_wreck(dominant_body, origin_d, fx_parent, v_total)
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
			landed_body = dominant_body
			landed_local_dir = new_up
			throttle = 0.0
			chutes_deployed = false
			chute_inflate = 0.0
			_update_all_exhaust(0.0)
			SoundManager.stop_engine()
			if _ever_launched and not recently_launched:
				SoundManager.play_sfx("landed", -4.0)
				emit_signal("landed_safely", dominant_body, v_total)


func _wreck(body: CelestialBody, origin_d: PackedFloat64Array, fx_parent: Node3D, speed: float) -> void:
	state = VesselState.CRASHED
	throttle = 0.0
	_update_all_exhaust(0.0)
	SoundManager.stop_engine()
	SoundManager.play_sfx("explosion", -2.0)
	var crash_world := OrbitalMath.to_vec3(OrbitalMath.sub64(pos_d, origin_d))
	ExhaustFX.spawn_explosion(fx_parent, crash_world)
	vessel_root.visible = false
	emit_signal("vessel_crashed", body, speed)


func _compute_autoland_throttle(body: CelestialBody, radial_up: Vector3, rel_vel: Vector3) -> void:
	# Deploy landing legs automatically below 350m AGL!
	if has_landing_legs and not gear_deployed and current_altitude_agl < 350.0:
		toggle_gear()
	# Deploy parachutes automatically if planet has atmosphere and below 1200m
	if has_parachutes and not chutes_deployed and body.has_atmosphere and current_altitude_agl < 1200.0 and rel_vel.length() < 260.0:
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


func _step_attitude(dt: float, ctrl_torque: float, aero_stab: float,
		radial_up: Vector3, rel_vel: Vector3, target_burn_dir: Vector3, maneuver_burn_dir: Vector3 = Vector3.ZERO) -> void:
	var eff_torque: float = (ctrl_torque + (18.0 if active_thrust_kn > 1.0 else 0.0)) / maxf(total_mass * 2.4, 2.0)
	eff_torque = clampf(eff_torque, 1.2, 6.5)

	# Manual W/S (pitch X), A/D (yaw Z), Q/E (roll Y)
	var has_manual: bool = _manual_input.length() > 0.02
	if has_manual:
		ang_vel += _manual_input * eff_torque * 1.35 * dt

	# Aerodynamic weathercock stability from Fins & Parachutes!
	var speed: float = rel_vel.length()
	if current_atmo_density > 0.005 and speed > 4.0:
		if chutes_deployed and chute_inflate > 0.1:
			# Parachute pulls rocket upright (nose toward -vel)
			var chute_up := (-rel_vel).normalized()
			_steer_nose_toward(chute_up, 4.5, dt)
		elif aero_stab > 0.2:
			var vel_dir := rel_vel / speed
			var stab_gain: float = clampf(aero_stab * current_atmo_density * speed * 0.004, 0.0, 2.2)
			_steer_nose_toward(vel_dir, stab_gain, dt)

	# SAS Flight Computer
	if sas_enabled and not has_manual:
		var desired_dir := Vector3.ZERO
		match sas_mode:
			SASMode.STAB:
				if submerged < 0.05: # reaction wheels cannot hold a rocket against the sea
					ang_vel = ang_vel.lerp(Vector3.ZERO, minf(dt * 6.0, 1.0))
			SASMode.PROGRADE:
				if speed > 1.0:
					desired_dir = rel_vel / speed
			SASMode.RETROGRADE:
				if speed > 1.0:
					desired_dir = -rel_vel / speed
			SASMode.RADIAL_OUT:
				desired_dir = radial_up
			SASMode.TARGET:
				if target_burn_dir.length() > 0.1:
					desired_dir = target_burn_dir.normalized()
			SASMode.MANEUVER:
				if maneuver_burn_dir.length() > 0.1:
					desired_dir = maneuver_burn_dir.normalized()
			SASMode.AUTO_LAND:
				var v_rad: float = rel_vel.dot(radial_up)
				var v_horiz := rel_vel - radial_up * v_rad
				if v_horiz.length() > 1.2 and current_altitude_agl > 4.0:
					# Lean smoothly against horizontal drift while keeping vertical thrust component strong!
					var brake_h := -v_horiz.normalized()
					var tilt_w: float = clampf(v_horiz.length() * 0.08, 0.05, 0.52)
					desired_dir = (radial_up + brake_h * tilt_w).normalized()
				else:
					desired_dir = radial_up

		if desired_dir.length() > 0.1:
			_steer_nose_toward(desired_dir, eff_torque * 1.4, dt)
			ang_vel = ang_vel.lerp(Vector3.ZERO, minf(dt * 4.5, 1.0))
	else:
		# Natural gentle rotational damping so rocket is enjoyable to fly with keyboard!
		ang_vel = ang_vel.lerp(Vector3.ZERO, minf(dt * (2.6 if sas_enabled else 0.35), 1.0))

	ang_vel = ang_vel.limit_length(2.4)
	# Integrate local angular velocity onto ship_basis
	if ang_vel.length() > 1e-5:
		ship_basis = ship_basis.rotated(ship_basis.x, ang_vel.x * dt)
		ship_basis = ship_basis.rotated(ship_basis.y, ang_vel.y * dt)
		ship_basis = ship_basis.rotated(ship_basis.z, ang_vel.z * dt)
		ship_basis = ship_basis.orthonormalized()


func _steer_nose_toward(target_world_dir: Vector3, strength: float, dt: float) -> void:
	var cur_up: Vector3 = ship_basis.y
	var axis := cur_up.cross(target_world_dir)
	var sin_a: float = axis.length()
	var cos_a: float = clampf(cur_up.dot(target_world_dir), -1.0, 1.0)
	if sin_a < 1e-4:
		if cos_a < -0.99:
			# 180 deg flip smoothly around local X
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
	for p in live_parts:
		if p["decoupled"]:
			continue
		var role: String = p["def"].get("part_role", "")
		if role == "command":
			max_electric_charge += 120.0
		elif role == "battery" or role == "utility":
			max_electric_charge += 250.0
		elif role == "heat_shield":
			max_ablator += 200.0
	electric_charge = max_electric_charge
	ablator_remaining = max_ablator


func _step_electric_charge(dt: float, dominant_body: CelestialBody, sun_pos_d: PackedFloat64Array) -> void:
	var gen: float = 0.0
	var drain: float = 0.06 # Baseline avionics draw
	if sas_enabled and state == VesselState.FLYING:
		drain += 0.28 + ang_vel.length() * 0.35

	# Engine alternator charges batteries while liquid engines fire!
	if active_thrust_kn > 5.0:
		gen += clampf(active_thrust_kn * 0.03, 0.8, 12.0)

	# Solar panel inverse-square flux with real planetary eclipse check!
	in_eclipse = false
	if solar_deployed and solar_anim > 0.5:
		var solar_count: int = 0
		for p in live_parts:
			if not p["decoupled"] and p["def"].get("part_role", "") == "solar":
				solar_count += 1
		if solar_count > 0:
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
			if not in_eclipse:
				# Inverse-square solar flux normalized to Terra orbit (~2.72e8 m)
				var ref_au := 22660.0 * 12000.0
				var flux := clampf(pow(ref_au / sun_dist, 2.0), 0.08, 6.0)
				gen += float(solar_count) * 4.5 * flux

	net_ec_rate = gen - drain
	electric_charge = clampf(electric_charge + net_ec_rate * minf(dt, 1.5), 0.0, max_electric_charge)
	if electric_charge <= 0.01 and sas_enabled:
		sas_enabled = false
		emit_signal("status_message", "Electric Charge depleted! Deploy Solar Arrays [U] or fire engines.")


func _animate_instruments(dt: float) -> void:
	var target_gear: float = 1.0 if gear_deployed else 0.0
	gear_anim = move_toward(gear_anim, target_gear, dt * 1.4)
	var target_solar: float = 1.0 if solar_deployed else 0.0
	solar_anim = move_toward(solar_anim, target_solar, dt * 1.1)
	var target_chute: float = 1.0 if chutes_deployed else 0.0
	chute_inflate = move_toward(chute_inflate, target_chute, dt * 0.9)

	for p in live_parts:
		if p["decoupled"]:
			continue
		if p["leg_strut"] != null:
			var ls: Node3D = p["leg_strut"]
			# Smooth ease-out between 152 deg (folded flush up against tank) and 0 deg (deployed wide!)
			var s_t: float = gear_anim * gear_anim * (3.0 - 2.0 * gear_anim)
			ls.rotation_degrees.z = lerpf(152.0, 0.0, s_t)
		if p["solar_wing"] != null:
			var sw: Node3D = p["solar_wing"]
			var s_s: float = solar_anim * solar_anim * (3.0 - 2.0 * solar_anim)
			sw.scale.x = lerpf(0.06, 1.0, s_s)
		if p["chute_canopy"] != null:
			var cc: Node3D = p["chute_canopy"]
			cc.visible = chute_inflate > 0.02
			if cc.visible:
				var sc: float = lerpf(0.08, 1.0, chute_inflate)
				cc.scale = Vector3(sc, sc, sc)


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
