class_name LaunchTowerController
extends Node3D

## AAA Orbital Launch Complex LC-39A & 16-Story Launch Umbilical Tower Controller.
## - Upgrades all 16 Blender glTF surface slots (`LP_*`) with custom 2K PBR Godot spatial shaders
##   (sharing existing VRAM 2K CC0 textures — zero extra VRAM bloat!)
## - Automatically slides the NASA White Room Crew Access Arm (`LP_Arm_CrewAccess`) to match the
##   active rocket's Command Pod hatch height and clears wide cores/boosters with zero clipping!
## - Smoothly swings back all 4 articulated umbilical arms on ignition/liftoff (`-82 deg` / `+82 deg`)!
## - Emits soft cryogenic LOX boil-off mist wisps on the pad before launch.

var _pad_root: Node3D
var _shader_mats: Dictionary = {}
var _arms: Array[Dictionary] = []  # { node, name, deploy_rot, stow_rot, speed, current_rot, target_rot, active }
var _vent_particles: Array[CPUParticles3D] = []
var _retracted: bool = false


func setup(pad_root: Node3D, vessel: RocketVessel) -> void:
	_pad_root = pad_root
	if _pad_root == null:
		return
	_build_pbr_materials()
	_upgrade_tree_materials(_pad_root)
	_discover_and_fit_arms(vessel)
	_setup_cryo_vents()


func _load_tex_safe(path: String) -> Texture2D:
	if ResourceLoader.exists(path):
		return load(path) as Texture2D
	return null


func _build_pbr_materials() -> void:
	var ti_orm := _load_tex_safe("res://assets/textures/capsules/T_Cap_Titanium_2K_ORM.png")
	var ti_nrm := _load_tex_safe("res://assets/textures/capsules/T_Cap_Titanium_2K_Normal.png")
	var imp_r := ti_orm if ti_orm != null else _load_tex_safe("res://assets/textures/T_MetalImperfection_Roughness.png")
	var imp_n := ti_nrm if ti_nrm != null else _load_tex_safe("res://assets/textures/T_MetalImperfection_Normal.png")
	var alu_n := _load_tex_safe("res://assets/textures/T_BrushedMetal_Normal.png")
	var alu_r := _load_tex_safe("res://assets/textures/T_BrushedMetal_Roughness.png")
	var grt_n := _load_tex_safe("res://assets/textures/T_Grating_Normal.png")
	var conc_ai := _load_tex_safe("res://assets/textures/T_ConcreteDetail_AI.png")
	if conc_ai == null:
		conc_ai = _load_tex_safe("res://assets/textures/T_HangarFloor_Albedo.png")
	var conc_scorch := _load_tex_safe("res://assets/textures/T_Concrete_Scorched.png")
	if conc_scorch == null:
		conc_scorch = conc_ai
	var conc_r := _load_tex_safe("res://assets/textures/T_HangarFloor_Roughness.png")
	var conc_n := _load_tex_safe("res://assets/textures/T_HangarFloor_Normal.png")

	# 1. Painted Industrial Aerospace Metals (Vibrant NASA International Orange-Red LUT, White Room, Safety Yellow, Crane Yellow, Blue Purge)
	var sh_paint := load("res://assets/shaders/pbr_painted_metal.gdshader") as Shader
	var paint_defs := {
		"LP_TowerRed":     [Color(0.86, 0.17, 0.06), 0.40, 0.18, imp_n],
		"LP_WhiteAero":    [Color(0.92, 0.93, 0.95), 0.36, 0.14, imp_n],
		"LP_SafetyYellow": [Color(0.96, 0.68, 0.04), 0.38, 0.22, imp_n],
		"LP_CraneYellow":  [Color(0.94, 0.62, 0.04), 0.40, 0.24, imp_n],
		"LP_PipeBlue":     [Color(0.16, 0.46, 0.78), 0.36, 0.20, imp_n],
	}
	if sh_paint != null:
		for pkey in paint_defs:
			var pd: Array = paint_defs[pkey]
			var mp := ShaderMaterial.new()
			mp.shader = sh_paint
			mp.set_shader_parameter("paint_color", pd[0])
			mp.set_shader_parameter("paint_roughness", pd[1])
			mp.set_shader_parameter("wear_amount", pd[2])
			mp.set_shader_parameter("imperfection_tex", imp_r)
			mp.set_shader_parameter("normal_tex", pd[3])
			_shader_mats[pkey] = mp

	# 2. Structural & Forged Steel + Platform Grating
	var sh_steel := load("res://assets/shaders/pbr_metallic_steel.gdshader") as Shader
	if sh_steel != null:
		var m_steel := ShaderMaterial.new()
		m_steel.shader = sh_steel
		m_steel.set_shader_parameter("base_steel_color", Color(0.30, 0.34, 0.39))
		m_steel.set_shader_parameter("worn_edge_color", Color(0.66, 0.70, 0.76))
		m_steel.set_shader_parameter("base_roughness", 0.40)
		m_steel.set_shader_parameter("imperfection_tex", imp_r)
		m_steel.set_shader_parameter("normal_tex", imp_n)
		_shader_mats["LP_StructuralSteel"] = m_steel

		var m_dark := ShaderMaterial.new()
		m_dark.shader = sh_steel
		m_dark.set_shader_parameter("base_steel_color", Color(0.14, 0.16, 0.20))
		m_dark.set_shader_parameter("worn_edge_color", Color(0.48, 0.52, 0.58))
		m_dark.set_shader_parameter("base_roughness", 0.46)
		m_dark.set_shader_parameter("imperfection_tex", imp_r)
		m_dark.set_shader_parameter("normal_tex", imp_n)
		_shader_mats["LP_DarkForgedSteel"] = m_dark

		var m_grate := ShaderMaterial.new()
		m_grate.shader = sh_steel
		m_grate.set_shader_parameter("base_steel_color", Color(0.22, 0.25, 0.29))
		m_grate.set_shader_parameter("worn_edge_color", Color(0.56, 0.60, 0.65))
		m_grate.set_shader_parameter("base_roughness", 0.48)
		m_grate.set_shader_parameter("world_scale", 1.2)
		m_grate.set_shader_parameter("imperfection_tex", imp_r)
		m_grate.set_shader_parameter("normal_tex", grt_n)
		_shader_mats["LP_PlatformGrating"] = m_grate

	# 3. Brushed Cryo Aluminum Pipes & Quick-Disconnect Plates
	var sh_alu := load("res://assets/shaders/pbr_brushed_aluminum.gdshader") as Shader
	if sh_alu != null:
		var m_alu := ShaderMaterial.new()
		m_alu.shader = sh_alu
		m_alu.set_shader_parameter("aluminum_color", Color(0.74, 0.77, 0.82))
		m_alu.set_shader_parameter("base_roughness", 0.26)
		m_alu.set_shader_parameter("brushed_normal", alu_n)
		m_alu.set_shader_parameter("brushed_rough", alu_r)
		_shader_mats["LP_BrushedAluminum"] = m_alu

	# 4. Reinforced Concrete Launch Apron & Scorched Flame-Trench Refractory Concrete
	var sh_conc := load("res://assets/shaders/pbr_concrete_floor.gdshader") as Shader
	if sh_conc != null:
		var m_conc := ShaderMaterial.new()
		m_conc.shader = sh_conc
		m_conc.set_shader_parameter("concrete_tint", Color(0.78, 0.77, 0.74))
		m_conc.set_shader_parameter("slab_size_m", 3.6)
		m_conc.set_shader_parameter("base_roughness", 0.72)
		m_conc.set_shader_parameter("detail_albedo", conc_ai)
		m_conc.set_shader_parameter("macro_roughness", conc_r)
		m_conc.set_shader_parameter("normal_tex", conc_n)
		_shader_mats["LP_ConcretePad"] = m_conc

		var m_scorch := ShaderMaterial.new()
		m_scorch.shader = sh_conc
		m_scorch.set_shader_parameter("concrete_tint", Color(0.60, 0.58, 0.55))
		m_scorch.set_shader_parameter("slab_size_m", 2.4)
		m_scorch.set_shader_parameter("base_roughness", 0.84)
		m_scorch.set_shader_parameter("detail_albedo", conc_scorch)
		m_scorch.set_shader_parameter("macro_roughness", conc_r)
		m_scorch.set_shader_parameter("normal_tex", conc_n)
		_shader_mats["LP_ScorchedConcrete"] = m_scorch

	# 5. Armored Observation Glass (Elevator Shaft, White Room Portholes, Hammerhead Crane Cab)
	var sh_glass := load("res://assets/shaders/pbr_industrial_glass.gdshader") as Shader
	if sh_glass != null:
		var m_glass := ShaderMaterial.new()
		m_glass.shader = sh_glass
		m_glass.set_shader_parameter("glass_tint", Color(0.18, 0.42, 0.68, 0.36))
		m_glass.set_shader_parameter("glass_roughness", 0.08)
		_shader_mats["LP_IndustrialGlass"] = m_glass

	# 6. Rubber Soft-Dock Collar & Flexible Cryo Hoses
	var sh_rub := load("res://assets/shaders/pbr_rubber_thermal.gdshader") as Shader
	if sh_rub != null:
		var m_rub := ShaderMaterial.new()
		m_rub.shader = sh_rub
		m_rub.set_shader_parameter("rubber_color", Color(0.06, 0.065, 0.07))
		m_rub.set_shader_parameter("base_roughness", 0.86)
		_shader_mats["LP_IndustrialRubber"] = m_rub

	# 7. Pulsing Red FAA Aviation Beacons, Work LEDs & Cleanroom Telemetry Displays
	var sh_em := load("res://assets/shaders/pbr_warning_emissive.gdshader") as Shader
	if sh_em != null:
		var m_red := ShaderMaterial.new()
		m_red.shader = sh_em
		m_red.set_shader_parameter("emission_color", Color(1.0, 0.08, 0.03))
		m_red.set_shader_parameter("emission_energy", 7.2)
		m_red.set_shader_parameter("pulse_speed", 2.8)
		_shader_mats["LP_WarningRed"] = m_red

		var m_led := ShaderMaterial.new()
		m_led.shader = sh_em
		m_led.set_shader_parameter("emission_color", Color(1.0, 0.96, 0.88))
		m_led.set_shader_parameter("emission_energy", 4.6)
		m_led.set_shader_parameter("pulse_speed", 0.0)
		_shader_mats["LP_WorkLED"] = m_led

		var m_diag := ShaderMaterial.new()
		m_diag.shader = sh_em
		m_diag.set_shader_parameter("emission_color", Color(0.16, 0.84, 1.0))
		m_diag.set_shader_parameter("emission_energy", 3.8)
		m_diag.set_shader_parameter("pulse_speed", 0.0)
		_shader_mats["LP_DiagCyan"] = m_diag


func _upgrade_tree_materials(node: Node) -> void:
	if node is MeshInstance3D:
		var mi := node as MeshInstance3D
		if mi.mesh != null:
			if String(mi.name) == "LP_PadBase":
				mi.mesh = _flat_shaded(mi.mesh)
			for si in range(mi.mesh.get_surface_count()):
				var orig_mat := mi.mesh.surface_get_material(si)
				if orig_mat != null and _shader_mats.has(orig_mat.resource_name):
					mi.set_surface_override_material(si, _shader_mats[orig_mat.resource_name])
		# Cast crisp sunlight shadows from the red lattice tower, arms & perimeter masts (concrete pad stays fast!)
		var nname := String(mi.name)
		if nname == "LP_PadBase":
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		else:
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	for c in node.get_children():
		if c.name == "SpaceCenter":
			continue
		_upgrade_tree_materials(c)


# The pad model was exported with normals smoothed across its slabs' edges, so flat concrete was lit as
# if it were curved: big dark wedges and hatched patches that crawled as the camera moved. Give the
# concrete surfaces one true normal per face.
static func _flat_shaded(mesh: Mesh) -> ArrayMesh:
	var out := ArrayMesh.new()
	for si in mesh.get_surface_count():
		var arrays := mesh.surface_get_arrays(si)
		var mat := mesh.surface_get_material(si)
		if mat != null and mat.resource_name in ["LP_ConcretePad", "LP_ScorchedConcrete"]:
			var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
			var old_normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
			var index := PackedInt32Array()
			if arrays[Mesh.ARRAY_INDEX] != null:
				index = arrays[Mesh.ARRAY_INDEX]
			else:
				index = PackedInt32Array(range(verts.size()))
			var flat_verts := PackedVector3Array()
			var flat_normals := PackedVector3Array()
			for t in range(0, index.size(), 3):
				var a := verts[index[t]]
				var b := verts[index[t + 1]]
				var c := verts[index[t + 2]]
				var n := (c - a).cross(b - a).normalized()
				if n.dot(old_normals[index[t]] + old_normals[index[t + 1]] + old_normals[index[t + 2]]) < 0.0:
					n = -n
				flat_verts.append_array([a, b, c])
				flat_normals.append_array([n, n, n])
			# the concrete shader maps by position, so no UVs or tangents are needed
			arrays = []
			arrays.resize(Mesh.ARRAY_MAX)
			arrays[Mesh.ARRAY_VERTEX] = flat_verts
			arrays[Mesh.ARRAY_NORMAL] = flat_normals
		out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		out.surface_set_material(si, mat)
	return out


func _discover_and_fit_arms(vessel: RocketVessel) -> void:
	_arms.clear()
	_retracted = false

	# Measure active rocket's exact pad-relative height, pod elevation & radial envelope per altitude band!
	var rocket_top_y: float = 13.8
	var pod_y: float = 12.6
	var has_pod: bool = false
	var lowest_y: float = vessel.get_lowest_local_y() if vessel != null else 0.0
	var parts_arr: Array = vessel.live_parts if vessel != null else []
	if not parts_arr.is_empty():
		rocket_top_y = 2.0
		for p in parts_arr:
			if p.get("decoupled", false):
				continue
			var def: Dictionary = p.get("def", {})
			var py: float = float(p["local_pos"].y) - lowest_y + 0.04
			var hh: float = float(def.get("height", 1.0)) * 0.5
			rocket_top_y = maxf(rocket_top_y, py + hh)
			if def.get("is_pod", false) and (not has_pod or py > pod_y):
				pod_y = py
				has_pod = true

	# Configure the 4 independent hinged swing arms from env_launchpad.glb
	# Positive/negative stow direction swings each arm cleanly AWAY along its tower corner flank!
	var specs := [
		{"name": "LP_Arm_CrewAccess", "stow_deg": -82.0, "speed": 1.35, "base_reach": 3.05, "is_crew": true},
		{"name": "LP_Arm_CryoUpper",  "stow_deg":  82.0, "speed": 2.35, "base_reach": 3.00, "is_crew": false},
		{"name": "LP_Arm_CryoCore",   "stow_deg": -82.0, "speed": 2.55, "base_reach": 2.90, "is_crew": false},
		{"name": "LP_Arm_CryoBase",   "stow_deg":  82.0, "speed": 2.85, "base_reach": 2.25, "is_crew": false},
	]

	for sp in specs:
		var arm_node := _pad_root.find_child(sp["name"], true, false) as Node3D
		if arm_node == null:
			continue
		# Dynamically slide NASA White Room Crew Access Arm vertically along the tower track to kiss the Command Pod!
		if sp["is_crew"] and has_pod:
			arm_node.position.y = clampf(pod_y, 3.6, 17.2)

		var arm_y: float = arm_node.position.y
		var is_active: bool = (arm_y <= rocket_top_y - 0.35) or (sp["is_crew"] and has_pod and arm_y <= rocket_top_y + 0.4)

		# Measure rocket's maximum radial clearance at this arm's elevation so arm NEVER clips into wide cores/SRBs!
		var hull_r: float = _sample_rocket_radius_at_y(parts_arr, lowest_y, arm_y, 1.35)
		var deploy_deg: float = 0.0
		if is_active:
			var hinge_x: float = absf(arm_node.position.x)  # 4.40m
			var target_gap: float = hull_r + (0.36 if sp["is_crew"] else 0.28)
			var needed_reach: float = maxf(hinge_x - target_gap, 0.8)
			var reach_diff: float = float(sp["base_reach"]) - needed_reach
			if reach_diff > 0.05:
				# Swing arm slightly open toward its stow side to give crisp clearance!
				var extra_deg: float = clampf(rad_to_deg(acos(clampf(needed_reach / float(sp["base_reach"]), 0.25, 1.0))) * 0.72, 0.0, 48.0)
				deploy_deg = extra_deg * signf(float(sp["stow_deg"]))

		var stow_rad: float = deg_to_rad(float(sp["stow_deg"]))
		var deploy_rad: float = deg_to_rad(deploy_deg) if is_active else stow_rad
		arm_node.rotation.y = deploy_rad
		_arms.append({
			"node": arm_node,
			"name": sp["name"],
			"deploy_rot": deploy_rad,
			"stow_rot": stow_rad,
			"speed": float(sp["speed"]),
			"current_rot": deploy_rad,
			"target_rot": deploy_rad,
			"active": is_active,
		})


func _sample_rocket_radius_at_y(parts_arr: Array, lowest_y: float, target_y: float, band_half_h: float) -> float:
	var max_r: float = 0.65
	for p in parts_arr:
		if p.get("decoupled", false):
			continue
		var def: Dictionary = p.get("def", {})
		var lp: Vector3 = p["local_pos"]
		var py: float = lp.y - lowest_y + 0.04
		var hh: float = float(def.get("height", 1.0)) * 0.5
		if py + hh >= target_y - band_half_h and py - hh <= target_y + band_half_h:
			# Consider rocket parts extending toward -Z (tower side!)
			var pr: float = float(def.get("radius", 0.625))
			var extent_t: float = maxf(-lp.z + pr, sqrt(lp.x * lp.x + lp.z * lp.z) + pr * 0.65)
			max_r = maxf(max_r, extent_t)
	return max_r


func _setup_cryo_vents() -> void:
	_vent_particles.clear()
	# Generate a crisp soft radial circular puff texture so LOX mist looks organic (never square quads!)
	var img := Image.create(32, 32, false, Image.FORMAT_RGBA8)
	for y in 32:
		for x in 32:
			var dx := (float(x) - 15.5) / 15.5
			var dy := (float(y) - 15.5) / 15.5
			var d := sqrt(dx * dx + dy * dy)
			var a := clampf(1.0 - smoothstep(0.12, 1.0, d), 0.0, 1.0)
			a = a * a
			img.set_pixel(x, y, Color(1.0, 1.0, 1.0, a))
	var puff_tex := ImageTexture.create_from_image(img)

	var mesh := QuadMesh.new()
	mesh.size = Vector2(0.75, 0.75)
	var mat := StandardMaterial3D.new()
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	mat.vertex_color_use_as_albedo = true
	mat.albedo_texture = puff_tex
	mat.albedo_color = Color(0.94, 0.97, 1.0, 0.42)
	mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	mesh.material = mat

	var grad := Gradient.new()
	grad.offsets = PackedFloat32Array([0.0, 0.22, 0.72, 1.0])
	grad.colors = PackedColorArray([
		Color(1.0, 1.0, 1.0, 0.0),
		Color(0.95, 0.98, 1.0, 0.34),
		Color(0.92, 0.96, 1.0, 0.14),
		Color(0.90, 0.95, 1.0, 0.0),
	])

	# Emit gentle cryogenic steam wisps from Tail Service Masts (X=+-3.55, Z=-2.10, Y=1.55) + upper cryo arm!
	var vent_positions: Array[Vector3] = [
		Vector3( 3.55, 1.55, -2.10),
		Vector3(-3.55, 1.55, -2.10),
	]
	for a in _arms:
		if a["active"] and String(a["name"]) == "LP_Arm_CryoUpper":
			var an: Node3D = a["node"]
			vent_positions.append(Vector3(0.0, an.position.y + 0.15, -2.2))

	for vp in vent_positions:
		var cp := CPUParticles3D.new()
		cp.name = "CryoVentMist"
		cp.mesh = mesh
		cp.amount = 14
		cp.lifetime = 2.6
		cp.preprocess = 1.4
		cp.position = vp
		cp.direction = Vector3(0.65, 0.38, -0.35).normalized()
		cp.spread = 28.0
		cp.gravity = Vector3(0.35, 0.18, -0.15)
		cp.initial_velocity_min = 0.65
		cp.initial_velocity_max = 1.45
		cp.scale_amount_min = 0.55
		cp.scale_amount_max = 2.15
		cp.color_ramp = grad
		cp.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(cp)
		_vent_particles.append(cp)


func update_from_vessel(vessel: RocketVessel, delta: float) -> void:
	if vessel == null:
		return
	var should_retract: bool = (vessel.state != RocketVessel.VesselState.LANDED) \
		or (vessel.active_thrust_kn > 0.5) \
		or (vessel.throttle > 0.08 and vessel.current_stage > 0)

	if should_retract and not _retracted:
		_retracted = true
		for a in _arms:
			a["target_rot"] = a["stow_rot"]
		for cp in _vent_particles:
			if is_instance_valid(cp):
				cp.emitting = false

	for a in _arms:
		var cur: float = float(a["current_rot"])
		var tgt: float = float(a["target_rot"])
		if absf(tgt - cur) > 0.002:
			var step: float = float(a["speed"]) * delta
			cur = move_toward(cur, tgt, step)
			a["current_rot"] = cur
			var an: Node3D = a["node"]
			if is_instance_valid(an):
				an.rotation.y = cur
