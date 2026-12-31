class_name RocketVessel
extends "res://scripts/flight/rocket_vessel_base.gd"

## Full 6-DOF KSP-style Rocket Vessel simulation with:
##   - Blender 3D modular parts + real stage decoupling into tumbling DebrisStages
##   - Per-stage liquid & solid fuel consumption, realistic Thrust/Isp/mass flow
##   - Animated Landing Legs [G], Deployable Solar Panels [U], Inflating Parachute [P]
##   - 6 SAS autopilot modes (STAB, PRO, RETRO, RAD+, TARGET, AUTO-LAND!)
##   - Continuous Terrain Contact & Landing Leg Suspension + Safe Touchdown / Crash detection!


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

func _find_nearest_part_uid(pos: Vector3) -> int:
	var best_uid: int = -1
	var best_d2: float = INF
	for p in live_parts:
		var d2: float = pos.distance_squared_to(p["local_pos"])
		if d2 < best_d2:
			best_d2 = d2
			best_uid = int(p["uid"])
	return best_uid

func get_lowest_local_y() -> float:
	if has_landing_legs and gear_anim > 0.55:
		return _bottom_y_with_legs * VESSEL_SCALE
	return _bottom_y_no_legs * VESSEL_SCALE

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

func consume_transmission_ec(amount: float) -> bool:
	if electric_charge < amount * 0.5:
		return false
	electric_charge = maxf(0.0, electric_charge - amount)
	return true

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
				var rest := _sea_rest_pose(dominant_body, landed_local_dir)
				target_r = rest["r"]
				var axis: Vector3 = rest["axis"]
				var tilt := Quaternion(ship_basis.y.normalized(), axis)
				var step_q := Quaternion.IDENTITY.slerp(tilt, minf(dt_wave * 2.6, 1.0))
				ship_basis = (Basis(step_q) * ship_basis).orthonormalized()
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
		# a toppled hull reaches the water with its side, not its tail
		var c_up: float = ship_basis.y.dot(new_up)
		if _in_water:
			var low_end: float = minf(c_up * _bottom_y_no_legs, c_up * _top_y_hull) * VESSEL_SCALE
			lowest_r = new_dist + low_end - sqrt(maxf(1.0 - c_up * c_up, 0.0)) * hull_float_radius_m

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
				_water_time = 0.0
				# Trigger physical expanding 3D ripple wave + whitewater splashdown geyser!
				splash_planet_pos = new_up * dominant_body.radius
				splash_age = 0.0
				splash_amp = clampf(v_total / 7.5, 0.35, 1.0)
				var hit_pos_d := OrbitalMath.add64(dominant_body.pos_d, OrbitalMath.v64(splash_planet_pos.x, splash_planet_pos.y, splash_planet_pos.z))
				emit_signal("ocean_splashed", OrbitalMath.to_vec3(OrbitalMath.sub64(hit_pos_d, origin_d)), new_up, v_total, hull_water_radius_m)
				if _ever_launched and not recently_launched:
					emit_signal("status_message", "SPLASHDOWN on %s ocean! 3D wave buoyancy stabilizing..." % dominant_body.display_name)

			var profile := _float_profile(dominant_body)
			var hres := OceanPhysics.step_multipoint_hydrodynamics(
				dominant_body, new_rel, new_rel_vel, ship_basis, ang_vel,
				_bottom_y_no_legs * VESSEL_SCALE, _top_y_hull * VESSEL_SCALE, hull_float_radius_m,
				profile, g_accel_mag, ocean_time, dt
			)
			_water_time += dt
			var b_acc: Vector3 = hres["accel"]
			vel_d = OrbitalMath.add64(vel_d, OrbitalMath.v64(b_acc.x * dt, b_acc.y * dt, b_acc.z * dt))
			# Apply multi-point wave-slope pitch/roll + metacentric righting angular acceleration!
			var h_ang_acc: Vector3 = hres["ang_accel_local"]
			ang_vel = (ang_vel + h_ang_acc * dt).limit_length(2.0)
			water_submerged_frac = float(hres["sub_frac"])
			water_speed = float(hres["water_speed"])
			current_wave_height = float(hres["wave_height"])
			current_wave_normal = hres["wave_normal"]

			# Shallow-sea safety net: never plunge more than a few metres past the rest depth
			var rest_now := _sea_rest_pose(dominant_body, new_up)
			var min_r_water: float = float(rest_now["r"]) - 5.0
			if new_dist < min_r_water:
				var clamp_v := new_up * min_r_water
				pos_d = OrbitalMath.add64(dominant_body.pos_d, OrbitalMath.v64(clamp_v.x, clamp_v.y, clamp_v.z))
			if v_total < 1.5 and chutes_deployed:
				chute_state = ChuteState.CUT
				chutes_deployed = false
			if bool(hres["settled"]) or (_water_time > 14.0 and v_total < 2.0):
				_splash_settle_timer += dt
			else:
				_splash_settle_timer = maxf(0.0, _splash_settle_timer - dt * 0.5)
			if _splash_settle_timer >= 0.30 and throttle < 0.05:
				var rest := _sea_rest_pose(dominant_body, new_up)
				var float_v: Vector3 = new_up * float(rest["r"])
				pos_d = OrbitalMath.add64(dominant_body.pos_d, OrbitalMath.v64(float_v.x, float_v.y, float_v.z))
				vel_d = dominant_body.vel_d.duplicate()
				ang_vel = Vector3.ZERO
				ship_basis = (Basis(Quaternion(ship_basis.y.normalized(), rest["axis"])) * ship_basis).orthonormalized()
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
					if profile["lie_flat"]:
						emit_signal("status_message", "Floating on its side: it cannot lift off lying down.")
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

func _float_profile(body: CelestialBody) -> Dictionary:
	var height: float = maxf(_top_y_hull - _bottom_y_no_legs, 0.5) * VESSEL_SCALE
	return OceanPhysics.float_profile(total_mass, hull_volume_m3, height,
		hull_float_radius_m * 2.0, OceanPhysics.get_liquid_density(body))

## Where the hull rests on the live swell: distance of its centre of mass from
## the planet centre ("r") and the direction of its long axis ("axis").
func _sea_rest_pose(body: CelestialBody, up: Vector3) -> Dictionary:
	var profile := _float_profile(body)
	var eq: float = profile["eq"]
	var sea_pos: Vector3 = up * body.radius
	var winfo := OceanPhysics.sample_wave(body, sea_pos, ocean_time)
	var h: float = winfo["height"]
	var axis: Vector3 = OceanPhysics.rest_axis(ship_basis, up, winfo["normal"], profile["lie_flat"])
	var bottom: float = _bottom_y_no_legs * VESSEL_SCALE
	var top: float = _top_y_hull * VESSEL_SCALE
	if not profile["lie_flat"]:
		return {"r": body.radius + h - eq * (top - bottom) - bottom, "axis": axis}
	# a long hull spans several swells: rest on the water under both ends
	var flat: Vector3 = (axis - up * axis.dot(up)).normalized()
	var h_top: float = OceanPhysics.sample_wave(body, sea_pos + flat * top, ocean_time)["height"]
	var h_bot: float = OceanPhysics.sample_wave(body, sea_pos + flat * bottom, ocean_time)["height"]
	var slope: float = (h_top - h_bot) / maxf(top - bottom, 1.0)
	var h_com: float = lerpf(h_bot, h_top, clampf(-bottom / maxf(top - bottom, 1.0), 0.0, 1.0))
	return {
		"r": body.radius + lerpf(h_com, h, 0.35) + hull_float_radius_m * (1.0 - 2.0 * eq),
		"axis": (flat + up * slope).normalized(),
	}

func _align_basis_up(b: Basis, target_up: Vector3) -> Basis:
	var new_y := target_up.normalized()
	var new_x := b.x - new_y * b.x.dot(new_y)
	if new_x.length() < 0.01:
		new_x = new_y.cross(Vector3.FORWARD)
	new_x = new_x.normalized()
	var new_z := new_x.cross(new_y).normalized()
	return Basis(new_x, new_y, new_z).orthonormalized()

func get_part_by_uid(uid: int) -> Dictionary:
	for p in live_parts:
		if not p["decoupled"] and int(p["uid"]) == uid:
			return p
	return {}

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
