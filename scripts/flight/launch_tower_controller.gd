class_name LaunchTowerController
extends Node3D

## AAA Orbital Launch Complex & Dynamic Hangar-Grade Pad Lighting Controller.
## - Upgrades all 17 Blender glTF surface slots (`LP_*`) with custom 2K PBR Godot spatial shaders
##   including weathered 2K diagonal yellow/black hazard chevrons & cast concrete formwork
## - Dynamically slides the Crew Access Bridge to match the Command Pod height above the +3.24m blast table
##   and swings back all 3 umbilical bridges + 2 heavy angled strongback clamps on liftoff!
## - Drives real-time Forward+ stadium floodlight SpotLight3Ds, volumetric floodlight shafts,
##   glowing under-pad flame-trench OmniLight3D (flaring dynamically on ignition!), and warm tungsten tower fill —
##   auto-fading to ZERO GPU cost above 300m flight altitude!

var _pad_root: Node3D
var _shader_mats: Dictionary = {}
var _arms: Array[Dictionary] = []  # { node, name, axis, deploy_rot, stow_rot, speed, current_rot, target_rot, active }
var _vent_particles: Array[CPUParticles3D] = []
var _retracted: bool = false

# Dynamic Pad Lighting Rig (Hangar-Grade Shadow-Casting Atmospheric Contrast & Live Ignition Inferno)
var _lights_root: Node3D
var _flood_spots: Array[SpotLight3D] = []
var _tower_omnis: Array[OmniLight3D] = []
var _blast_ember_light: OmniLight3D
var _nozzle_uplight: OmniLight3D
var _ignition_inferno_light: OmniLight3D
var _faa_strobe_lights: Array[OmniLight3D] = []
var _apron_bounce_light: OmniLight3D
var _flood_glows: Array[MeshInstance3D] = []
var _flood_shafts: Array[MeshInstance3D] = []
var _pad_probe: ReflectionProbe
var _base_energies: Dictionary = {}
var _time_acc: float = 0.0


func setup(pad_root: Node3D, vessel: RocketVessel) -> void:
	_pad_root = pad_root
	if _pad_root == null:
		return
	_build_pbr_materials()
	_upgrade_tree_materials(_pad_root)
	_discover_and_fit_arms(vessel)
	_setup_cryo_vents()
	_setup_dynamic_pad_lights()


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

	# 1. Painted Industrial Metals (Aerospace White Hortonsphere, OSHA Safety Yellow Rails & Markings)
	var sh_paint := load("res://assets/shaders/pbr_painted_metal.gdshader") as Shader
	var paint_defs := {
		"LP_WhiteAero":    [Color(0.88, 0.89, 0.91), 0.36, 0.16, imp_n],
		"LP_SafetyYellow": [Color(0.95, 0.68, 0.04), 0.38, 0.22, imp_n],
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

	# 2. Bold 45-degree Weathered Diagonal Yellow/Black Industrial Hazard Chevrons (Concrete Pedestal Bays!)
	var sh_haz := load("res://assets/shaders/pbr_hazard_chevron.gdshader") as Shader
	if sh_haz != null:
		var m_haz := ShaderMaterial.new()
		m_haz.shader = sh_haz
		m_haz.set_shader_parameter("yellow_paint", Color(0.94, 0.65, 0.05))
		m_haz.set_shader_parameter("charcoal_paint", Color(0.055, 0.060, 0.068))
		m_haz.set_shader_parameter("stripe_freq", 1.85)
		m_haz.set_shader_parameter("concrete_normal", conc_n)
		m_haz.set_shader_parameter("wear_orm", imp_r)
		_shader_mats["LP_HazardChevron"] = m_haz
	else:
		var m_haz_fb := StandardMaterial3D.new()
		m_haz_fb.albedo_color = Color(0.92, 0.64, 0.06)
		m_haz_fb.roughness = 0.62
		_shader_mats["LP_HazardChevron"] = m_haz_fb

	# 3. Weathered Brutalist Aerospace Gunmetal Steel, Forged Steel & Platform Grating
	var sh_steel := load("res://assets/shaders/pbr_metallic_steel.gdshader") as Shader
	if sh_steel != null:
		var m_steel := ShaderMaterial.new()
		m_steel.shader = sh_steel
		m_steel.set_shader_parameter("base_steel_color", Color(0.28, 0.31, 0.36))
		m_steel.set_shader_parameter("worn_edge_color", Color(0.64, 0.68, 0.74))
		m_steel.set_shader_parameter("base_roughness", 0.38)
		m_steel.set_shader_parameter("imperfection_tex", imp_r)
		m_steel.set_shader_parameter("normal_tex", imp_n)
		_shader_mats["LP_StructuralSteel"] = m_steel

		var m_dark := ShaderMaterial.new()
		m_dark.shader = sh_steel
		m_dark.set_shader_parameter("base_steel_color", Color(0.13, 0.15, 0.19))
		m_dark.set_shader_parameter("worn_edge_color", Color(0.46, 0.50, 0.56))
		m_dark.set_shader_parameter("base_roughness", 0.44)
		m_dark.set_shader_parameter("imperfection_tex", imp_r)
		m_dark.set_shader_parameter("normal_tex", imp_n)
		_shader_mats["LP_DarkForgedSteel"] = m_dark

		var m_grate := ShaderMaterial.new()
		m_grate.shader = sh_steel
		m_grate.set_shader_parameter("base_steel_color", Color(0.20, 0.23, 0.27))
		m_grate.set_shader_parameter("worn_edge_color", Color(0.54, 0.58, 0.63))
		m_grate.set_shader_parameter("base_roughness", 0.46)
		m_grate.set_shader_parameter("world_scale", 1.25)
		m_grate.set_shader_parameter("imperfection_tex", imp_r)
		m_grate.set_shader_parameter("normal_tex", grt_n)
		_shader_mats["LP_PlatformGrating"] = m_grate

	# 4. Brushed Cryo Aluminum Pipes, Run-Tank Caps & Hydraulic Pistons
	var sh_alu := load("res://assets/shaders/pbr_brushed_aluminum.gdshader") as Shader
	if sh_alu != null:
		var m_alu := ShaderMaterial.new()
		m_alu.shader = sh_alu
		m_alu.set_shader_parameter("aluminum_color", Color(0.76, 0.79, 0.84))
		m_alu.set_shader_parameter("base_roughness", 0.24)
		m_alu.set_shader_parameter("brushed_normal", alu_n)
		m_alu.set_shader_parameter("brushed_rough", alu_r)
		_shader_mats["LP_BrushedAluminum"] = m_alu

	# 5. Reinforced Concrete Launch Apron, Brutalist Cast Concrete Pedestal Walls & Scorched Blast Tunnel
	var sh_conc := load("res://assets/shaders/pbr_concrete_floor.gdshader") as Shader
	if sh_conc != null:
		var m_conc := ShaderMaterial.new()
		m_conc.shader = sh_conc
		m_conc.set_shader_parameter("concrete_tint", Color(0.78, 0.77, 0.74))
		m_conc.set_shader_parameter("slab_size_m", 3.8)
		m_conc.set_shader_parameter("base_roughness", 0.62)
		m_conc.set_shader_parameter("detail_albedo", conc_ai)
		m_conc.set_shader_parameter("macro_roughness", conc_r)
		m_conc.set_shader_parameter("normal_tex", conc_n)
		_shader_mats["LP_ConcretePad"] = m_conc

		var m_wall := ShaderMaterial.new()
		m_wall.shader = sh_conc
		m_wall.set_shader_parameter("concrete_tint", Color(0.70, 0.69, 0.66))
		m_wall.set_shader_parameter("slab_size_m", 2.8)
		m_wall.set_shader_parameter("base_roughness", 0.70)
		m_wall.set_shader_parameter("detail_albedo", conc_ai)
		m_wall.set_shader_parameter("macro_roughness", conc_r)
		m_wall.set_shader_parameter("normal_tex", conc_n)
		_shader_mats["LP_ConcreteWall"] = m_wall

		var m_scorch := ShaderMaterial.new()
		m_scorch.shader = sh_conc
		m_scorch.set_shader_parameter("concrete_tint", Color(0.42, 0.41, 0.40))
		m_scorch.set_shader_parameter("slab_size_m", 2.4)
		m_scorch.set_shader_parameter("base_roughness", 0.84)
		m_scorch.set_shader_parameter("detail_albedo", conc_scorch)
		m_scorch.set_shader_parameter("macro_roughness", conc_r)
		m_scorch.set_shader_parameter("normal_tex", conc_n)
		_shader_mats["LP_ScorchedConcrete"] = m_scorch

	# 6. Armored Glass & Black Industrial Rubber Bumpers
	var sh_glass := load("res://assets/shaders/pbr_industrial_glass.gdshader") as Shader
	if sh_glass != null:
		var m_glass := ShaderMaterial.new()
		m_glass.shader = sh_glass
		m_glass.set_shader_parameter("glass_tint", Color(0.18, 0.40, 0.64, 0.36))
		m_glass.set_shader_parameter("glass_roughness", 0.08)
		_shader_mats["LP_IndustrialGlass"] = m_glass

	var sh_rub := load("res://assets/shaders/pbr_rubber_thermal.gdshader") as Shader
	if sh_rub != null:
		var m_rub := ShaderMaterial.new()
		m_rub.shader = sh_rub
		m_rub.set_shader_parameter("rubber_color", Color(0.06, 0.065, 0.07))
		m_rub.set_shader_parameter("base_roughness", 0.86)
		_shader_mats["LP_IndustrialRubber"] = m_rub

	# 7. High-Dynamic-Range Emissive Fixtures (Bloom cleanly under ACES!)
	var sh_em := load("res://assets/shaders/pbr_warning_emissive.gdshader") as Shader
	if sh_em != null:
		var m_flood := ShaderMaterial.new()
		m_flood.shader = sh_em
		m_flood.set_shader_parameter("emission_color", Color(1.0, 0.97, 0.90))
		m_flood.set_shader_parameter("emission_energy", 15.0)
		m_flood.set_shader_parameter("pulse_speed", 0.0)
		_shader_mats["LP_FloodBright"] = m_flood

		var m_led := ShaderMaterial.new()
		m_led.shader = sh_em
		m_led.set_shader_parameter("emission_color", Color(1.0, 0.86, 0.64))
		m_led.set_shader_parameter("emission_energy", 6.2)
		m_led.set_shader_parameter("pulse_speed", 0.0)
		_shader_mats["LP_WorkLED"] = m_led

		var m_amb := ShaderMaterial.new()
		m_amb.shader = sh_em
		m_amb.set_shader_parameter("emission_color", Color(1.0, 0.48, 0.06))
		m_amb.set_shader_parameter("emission_energy", 9.5)
		m_amb.set_shader_parameter("pulse_speed", 0.0)
		_shader_mats["LP_AmberDeckLight"] = m_amb

		var m_ember := ShaderMaterial.new()
		m_ember.shader = sh_em
		m_ember.set_shader_parameter("emission_color", Color(1.0, 0.24, 0.03))
		m_ember.set_shader_parameter("emission_energy", 7.8)
		m_ember.set_shader_parameter("pulse_speed", 1.4)
		_shader_mats["LP_BlastEmber"] = m_ember

		var m_red := ShaderMaterial.new()
		m_red.shader = sh_em
		m_red.set_shader_parameter("emission_color", Color(1.0, 0.08, 0.03))
		m_red.set_shader_parameter("emission_energy", 11.5)
		m_red.set_shader_parameter("pulse_speed", 2.8)
		_shader_mats["LP_WarningRed"] = m_red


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
		var nname := String(mi.name)
		if nname == "LP_PadBase":
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		else:
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	for c in node.get_children():
		if c.name == "SpaceCenter":
			continue
		_upgrade_tree_materials(c)


# Give launchpad concrete surfaces one clean flat normal per face so smoothed slab edges never flicker dark.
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

	# Measure active megascale rocket's exact pad-relative height above the +3.84m concrete launch pedestal!
	var deck_y: float = RocketVessel.LAUNCHPAD_DECK_Y
	var vscale: float = RocketVessel.VESSEL_SCALE
	var rocket_top_y: float = deck_y + 22.0
	var pod_y: float = deck_y + 20.0
	var has_pod: bool = false
	var lowest_y: float = vessel.get_lowest_local_y() if vessel != null else 0.0 # Already scaled by VESSEL_SCALE!
	var parts_arr: Array = vessel.live_parts if vessel != null else []
	if not parts_arr.is_empty():
		rocket_top_y = deck_y + 4.0
		for p in parts_arr:
			if p.get("decoupled", false):
				continue
			var def: Dictionary = p.get("def", {})
			var py: float = float(p["local_pos"].y) * vscale - lowest_y + deck_y
			var hh: float = float(def.get("height", 1.0)) * 0.5 * vscale
			rocket_top_y = maxf(rocket_top_y, py + hh)
			if def.get("is_pod", false) and (not has_pod or py > pod_y):
				pod_y = py
				has_pod = true

	# 1. Configure the 3 horizontal swing-back open-truss umbilical access bridges (hinged at X = +6.85m)
	var specs := [
		{"name": "LP_Arm_CrewAccess", "stow_deg": -82.0, "speed": 1.35, "base_reach": 5.05, "is_crew": true},
		{"name": "LP_Arm_CryoUpper",  "stow_deg":  82.0, "speed": 2.35, "base_reach": 5.00, "is_crew": false},
		{"name": "LP_Arm_CryoCore",   "stow_deg": -82.0, "speed": 2.55, "base_reach": 4.90, "is_crew": false},
	]
	for sp in specs:
		var arm_node := _pad_root.find_child(sp["name"], true, false) as Node3D
		if arm_node == null:
			continue
		if sp["is_crew"] and has_pod:
			arm_node.position.y = clampf(pod_y, deck_y + 6.0, 22.4)

		var arm_y: float = arm_node.position.y
		var is_active: bool = (arm_y <= rocket_top_y - 0.5) or (sp["is_crew"] and has_pod and arm_y <= rocket_top_y + 1.2)

		# Measure scaled rocket radial clearance strictly within this bridge's vertical envelope (half-height 0.38m)
		var hull_r: float = _sample_rocket_radius_at_y(parts_arr, lowest_y, deck_y, arm_y, 0.38)
		var deploy_deg: float = 0.0
		if is_active:
			var hinge_x: float = absf(arm_node.position.x)
			var target_gap: float = hull_r + (0.42 if sp["is_crew"] else 0.34)
			var needed_reach: float = maxf(hinge_x - target_gap, 1.0)
			var reach_diff: float = float(sp["base_reach"]) - needed_reach
			if reach_diff > 0.05:
				var extra_deg: float = clampf(rad_to_deg(acos(clampf(needed_reach / float(sp["base_reach"]), 0.22, 1.0))) * 0.78, 0.0, 58.0)
				deploy_deg = extra_deg * signf(float(sp["stow_deg"]))

		var stow_rad: float = deg_to_rad(float(sp["stow_deg"]))
		var deploy_rad: float = deg_to_rad(deploy_deg) if is_active else stow_rad
		arm_node.rotation.y = deploy_rad
		_arms.append({
			"node": arm_node,
			"name": sp["name"],
			"axis": "y",
			"deploy_rot": deploy_rad,
			"stow_rot": stow_rad,
			"speed": float(sp["speed"]),
			"current_rot": deploy_rad,
			"target_rot": deploy_rad,
			"active": is_active,
		})

	# 2. Configure the 2 massive angled Hold-Down Strongback Clamps (hinged at X = +-8.05m, gripping giant side boosters!)
	var clamp_specs := [
		{"name": "LP_Arm_ClampLeft",  "stow_deg":  28.0, "speed": 2.4}, # tilts outward toward -X
		{"name": "LP_Arm_ClampRight", "stow_deg": -28.0, "speed": 2.4}, # tilts outward toward +X
	]
	for cs in clamp_specs:
		var cn := _pad_root.find_child(cs["name"], true, false) as Node3D
		if cn == null:
			continue
		# Auto-clear extra-wide heavy cores if rocket lower radius exceeds 5.5m
		var low_r := _sample_rocket_radius_at_y(parts_arr, lowest_y, deck_y, deck_y + 7.5, 3.8)
		var base_tilt_deg := clampf((low_r - 5.45) * 6.5, 0.0, 16.0) * signf(float(cs["stow_deg"]))
		var deploy_r := deg_to_rad(base_tilt_deg)
		var stow_r := deg_to_rad(float(cs["stow_deg"]))
		cn.rotation.z = deploy_r
		_arms.append({
			"node": cn,
			"name": cs["name"],
			"axis": "z",
			"deploy_rot": deploy_r,
			"stow_rot": stow_r,
			"speed": float(cs["speed"]),
			"current_rot": deploy_r,
			"target_rot": deploy_r,
			"active": true,
		})


func _sample_rocket_radius_at_y(parts_arr: Array, lowest_y: float, deck_y: float, target_y: float, band_half_h: float) -> float:
	var vscale: float = RocketVessel.VESSEL_SCALE
	var max_r: float = 0.65 * vscale
	for p in parts_arr:
		if p.get("decoupled", false):
			continue
		var def: Dictionary = p.get("def", {})
		var lp: Vector3 = p["local_pos"] * vscale
		var py: float = lp.y - lowest_y + deck_y
		var hh: float = float(def.get("height", 1.0)) * 0.5 * vscale
		if py + hh >= target_y - band_half_h and py - hh <= target_y + band_half_h:
			var pr: float = float(def.get("radius", 0.625)) * vscale
			var extent_t: float = maxf(absf(lp.x) + pr, sqrt(lp.x * lp.x + lp.z * lp.z) + pr * 0.65)
			max_r = maxf(max_r, extent_t)
	return max_r


func _setup_cryo_vents() -> void:
	_vent_particles.clear()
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
	mesh.size = Vector2(0.85, 0.85)
	var mat := StandardMaterial3D.new()
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	mat.vertex_color_use_as_albedo = true
	mat.albedo_texture = puff_tex
	mat.albedo_color = Color(0.96, 0.94, 0.90, 0.36)
	mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	mesh.material = mat

	var grad := Gradient.new()
	grad.offsets = PackedFloat32Array([0.0, 0.22, 0.72, 1.0])
	grad.colors = PackedColorArray([
		Color(1.0, 0.96, 0.90, 0.0),
		Color(0.98, 0.95, 0.90, 0.30),
		Color(0.92, 0.94, 0.98, 0.14),
		Color(0.90, 0.94, 1.00, 0.0),
	])

	# Cryo LOX wisps drifting gently off the +3.84m blast table hold-downs & upper umbilical bridge
	var vent_positions: Array[Vector3] = [
		Vector3( 4.6, 4.45,  0.0),
		Vector3(-4.6, 4.45,  0.0),
	]
	for a in _arms:
		if a["active"] and String(a["name"]) == "LP_Arm_CryoUpper":
			var an: Node3D = a["node"]
			vent_positions.append(Vector3(2.8, an.position.y + 0.2, 0.0))

	for vp in vent_positions:
		var cp := CPUParticles3D.new()
		cp.name = "CryoVentMist"
		cp.mesh = mesh
		cp.amount = 14
		cp.lifetime = 2.8
		cp.preprocess = 1.4
		cp.position = vp
		cp.direction = Vector3(0.75, 0.30, 0.25).normalized()
		cp.spread = 28.0
		cp.gravity = Vector3(0.35, 0.12, 0.10)
		cp.initial_velocity_min = 0.65
		cp.initial_velocity_max = 1.35
		cp.scale_amount_min = 0.55
		cp.scale_amount_max = 2.15
		cp.color_ramp = grad
		cp.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(cp)
		_vent_particles.append(cp)


## Hangar-Grade Dynamic Forward+ Pad Lighting Rig:
##   - Real-time shadow-casting stadium floodlight SpotLight3Ds with Orange/Teal rim sculpting
##   - Ultra-soft Fresnel-feathered volumetric stadium air-haze beams + photographic LED starburst glows
##   - Living multi-octave flickering flame-trench ember + under-nozzle crimson uplight
##   - 95m dynamic Engine Ignition Inferno OmniLight3D tracking rocket liftoff!
##   - Pulsing Red FAA aircraft strobe OmniLight3Ds + local Pad ReflectionProbe (UPDATE_ONCE)
func _setup_dynamic_pad_lights() -> void:
	_lights_root = Node3D.new()
	_lights_root.name = "DynamicPadLightingRig"
	add_child(_lights_root)

	var preset: int = GameState.quality_preset_index
	if preset >= 1 and get_viewport() != null:
		get_viewport().positional_shadow_atlas_size = [512, 1024, 2048, 2048][preset]

	# Local Pad ReflectionProbe (like VAB HighBayReflectionProbe — makes metallic rocket hull & cryo pipes reflect tower & lights!)
	if preset >= 2:
		_pad_probe = ReflectionProbe.new()
		_pad_probe.name = "LaunchpadReflectionProbe"
		_pad_probe.update_mode = ReflectionProbe.UPDATE_ONCE
		_pad_probe.box_projection = true
		_pad_probe.interior = false
		_pad_probe.size = Vector3(62.0, 44.0, 56.0)
		_pad_probe.position = Vector3(0.0, 18.0, 0.0)
		_pad_probe.intensity = 0.85
		_pad_probe.max_distance = 75.0
		_pad_probe.ambient_mode = ReflectionProbe.AMBIENT_ENVIRONMENT
		_lights_root.add_child(_pad_probe)

	# Soft radial photographic lens-starburst glow texture for the 4x2 stadium floodlight fixtures
	var g_img := Image.create(64, 64, false, Image.FORMAT_RGBA8)
	for gy in 64:
		for gx in 64:
			var dx := (float(gx) - 31.5) / 31.5
			var dy := (float(gy) - 31.5) / 31.5
			var r := sqrt(dx * dx + dy * dy)
			var halo := pow(clampf(1.0 - r, 0.0, 1.0), 2.8)
			var spike := exp(-absf(dx) * 14.0) * exp(-absf(dy) * 3.0) + exp(-absf(dy) * 14.0) * exp(-absf(dx) * 3.0)
			var a := clampf(halo * 0.72 + spike * 0.28 * clampf(1.0 - r, 0.0, 1.0), 0.0, 1.0)
			g_img.set_pixel(gx, gy, Color(1.0, 0.98, 0.92, a))
	var glow_tex := ImageTexture.create_from_image(g_img)

	var sh_shaft := load("res://assets/shaders/volumetric_pad_shaft.gdshader") as Shader

	# 1. Twin Flanking Stadium Floodlight SpotLight3Ds WITH SMART SHADOW HANDOFF!
	# Asymmetric 1.6:1 warm-white key (left) vs cool steel-blue rim (right) sculpts rich 3D cylinder shading (zero flat wash!)
	var flood_specs := [
		{
			"pos": Vector3(-18.1, 18.4, 7.6), "head": Vector3(-18.1, 18.25, 2.8),
			"target": Vector3( 1.2, 10.6, 0.8), "energy": 11.2, "col": Color(1.00, 0.93, 0.82),
			"beam_col": Color(1.00, 0.92, 0.80, 1.0), "beam_len": 25.0,
		},
		{
			"pos": Vector3( 19.3, 16.8, 7.6), "head": Vector3( 19.3, 16.65, 1.0),
			"target": Vector3(-1.2, 10.6, 0.8), "energy": 7.4, "col": Color(0.76, 0.89, 1.00),
			"beam_col": Color(0.78, 0.90, 1.00, 1.0), "beam_len": 25.0,
		},
	]

	for fs in flood_specs:
		var pos: Vector3 = fs["pos"]
		var head: Vector3 = fs["head"]
		var tgt: Vector3 = fs["target"]
		if preset >= 1:
			var sp := SpotLight3D.new()
			sp.light_color = fs["col"]
			sp.light_energy = float(fs["energy"])
			sp.spot_range = 78.0
			sp.spot_attenuation = 0.78
			sp.spot_angle = 38.0
			sp.spot_angle_attenuation = 1.12
			sp.shadow_enabled = false # Toggled dynamically in update_from_vessel() via smart sun->stadium shadow handoff!
			sp.shadow_bias = 0.055
			sp.shadow_normal_bias = 1.65
			sp.shadow_blur = 1.5
			_lights_root.add_child(sp)
			sp.look_at_from_position(pos, tgt, Vector3.UP)
			_flood_spots.append(sp)
			_base_energies[sp] = sp.light_energy

		# Subtle additive radial starburst lens glow right at each 4x2 stadium floodlight head
		var qm := QuadMesh.new()
		qm.size = Vector2(5.4, 5.4)
		var gmat := StandardMaterial3D.new()
		gmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		gmat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		gmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		gmat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
		gmat.albedo_texture = glow_tex
		gmat.albedo_color = Color(1.0, 0.96, 0.88, 0.55)
		gmat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
		var bmi := MeshInstance3D.new()
		bmi.name = "FloodlightHeadGlow"
		bmi.mesh = qm
		bmi.material_override = gmat
		bmi.position = head
		bmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_lights_root.add_child(bmi)
		_flood_glows.append(bmi)

		# Fresnel-feathered, mist-animated volumetric stadium air-haze beam (soft, short, zero hard X-crossing!)
		if sh_shaft != null and preset >= 1:
			var blen: float = float(fs["beam_len"])
			var cm := CylinderMesh.new()
			cm.top_radius = 0.72
			cm.bottom_radius = 5.4
			cm.height = blen
			cm.radial_segments = 24
			cm.rings = 1
			cm.cap_top = false
			cm.cap_bottom = false
			var smat := ShaderMaterial.new()
			smat.shader = sh_shaft
			smat.set_shader_parameter("beam_color", fs["beam_col"])
			smat.set_shader_parameter("strength", 0.065)
			var smi := MeshInstance3D.new()
			smi.name = "VolumetricFloodShaft"
			smi.mesh = cm
			smi.material_override = smat
			smi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			var dir := (tgt - head).normalized()
			var mid := head + dir * (blen * 0.5)
			var up_y := -dir # top_radius (+Y) at floodlight head -> fans cleanly toward target (-Y)
			var ref := Vector3.UP if absf(up_y.dot(Vector3.UP)) < 0.95 else Vector3.RIGHT
			var right := up_y.cross(ref).normalized()
			var fwd := right.cross(up_y).normalized()
			smi.transform = Transform3D(Basis(right, up_y, fwd), mid)
			_lights_root.add_child(smi)
			_flood_shafts.append(smi)

	# 2. Living Multi-Octave Flickering Under-Pad Blast Flame-Trench + Under-Nozzle Crimson Uplight!
	if preset >= 1:
		_blast_ember_light = _add_omni(Vector3(0.0, 1.95, 1.5), Color(1.0, 0.20, 0.025), 11.5, 17.5, 1.05)
		_nozzle_uplight = _add_omni(Vector3(0.0, 4.45, 0.2), Color(1.0, 0.26, 0.03), 6.2, 11.5, 1.15)
		# Dedicated 95m Engine Ignition Inferno OmniLight3D (0 energy while idle, explodes bright orange-gold on liftoff!)
		_ignition_inferno_light = _add_omni(Vector3(0.0, 4.8, 0.0), Color(1.0, 0.62, 0.22), 0.0, 95.0, 0.72)

	# 3. Warm Industrial Tungsten Gantry Pools, Blockhouse Doorways, Forecourt Amber & Pulsing Red FAA Strobes!
	if preset >= 2:
		_tower_omnis.append(_add_omni(Vector3( 8.2, 10.6, -0.3), Color(1.0, 0.78, 0.44), 4.8, 22.0, 1.18))
		_tower_omnis.append(_add_omni(Vector3( 8.2, 18.8, -0.3), Color(1.0, 0.80, 0.48), 4.6, 22.0, 1.18))
		# Crisp warm-white architectural doorway lights illuminating the Right Blast Blockhouse & Left Shelter fronts
		_tower_omnis.append(_add_omni(Vector3( 19.2, 3.8, 7.6), Color(1.0, 0.90, 0.72), 3.8, 15.0, 1.10))
		_tower_omnis.append(_add_omni(Vector3(-19.7, 3.0, 9.2), Color(1.0, 0.88, 0.68), 2.8, 13.0, 1.15))
		_apron_bounce_light = _add_omni(Vector3(0.0, 2.8, 11.6), Color(1.0, 0.54, 0.16), 3.6, 25.0, 1.12)
		# Real-time pulsing Red FAA Aircraft Strobe OmniLight3Ds atop Tower Spire & Hero Mast Tops!
		_faa_strobe_lights.append(_add_omni(Vector3(  8.6, 30.6, -0.6), Color(1.0, 0.08, 0.03), 5.5, 16.0, 1.25))
		_faa_strobe_lights.append(_add_omni(Vector3(-18.6, 22.2,  2.6), Color(1.0, 0.08, 0.03), 3.8, 12.0, 1.25))
		_faa_strobe_lights.append(_add_omni(Vector3( 19.8, 20.2,  0.8), Color(1.0, 0.08, 0.03), 3.8, 12.0, 1.25))


func refresh_reflection_probe() -> void:
	if _pad_probe != null and is_instance_valid(_pad_probe):
		# Re-triggers a single clean UPDATE_ONCE bake when dynamic lighting mode changes!
		_pad_probe.update_mode = ReflectionProbe.UPDATE_ONCE


func _add_omni(pos: Vector3, col: Color, energy: float, rng: float, atten: float = 1.25) -> OmniLight3D:
	var l := OmniLight3D.new()
	l.position = pos
	l.light_color = col
	l.light_energy = energy
	l.omni_range = rng
	l.omni_attenuation = atten
	l.shadow_enabled = false
	_lights_root.add_child(l)
	_base_energies[l] = energy
	return l


func update_from_vessel(vessel: RocketVessel, delta: float, light_boost: float = 1.0, use_spot_shadows: bool = false) -> void:
	if vessel == null:
		return
	_time_acc += delta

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
				if String(a["axis"]) == "z":
					an.rotation.z = cur
				else:
					an.rotation.y = cur

	# Dynamically modulate entire pad lighting rig every frame:
	# - Stadium floodlights + volumetric shafts respond smoothly to solar elevation / night factor
	# - Pulsing Red FAA strobes flash rhythmically atop tower spire & hero masts
	# - Flame trench breathes organically and ERUPTS into a 95m flickering Ignition Inferno tracking liftoff!
	# - Everything auto-disables cleanly above 320m altitude (zero orbital GPU cost!)
	if _lights_root != null:
		var alt_fade := 1.0 - smoothstep(140.0, 320.0, vessel.current_altitude_agl)
		_lights_root.visible = alt_fade > 0.01
		if _lights_root.visible:
			var k := alt_fade * light_boost
			var preset: int = GameState.quality_preset_index
			# Smart shadow handoff: at Dusk/Night sun shadows turn OFF and BOTH stadium spotlights cast real cross-shadows!
			var want_spot_shadows := (preset >= 2 and use_spot_shadows and k > 0.35)
			for sp in _flood_spots:
				if is_instance_valid(sp):
					sp.light_energy = float(_base_energies.get(sp, 10.0)) * k
					sp.shadow_enabled = want_spot_shadows
			for to in _tower_omnis:
				if is_instance_valid(to):
					to.light_energy = float(_base_energies.get(to, 4.2)) * clampf(k * 0.95 + 0.15 * alt_fade, 0.0, 1.6)
			if is_instance_valid(_apron_bounce_light):
				_apron_bounce_light.light_energy = float(_base_energies.get(_apron_bounce_light, 3.6)) * k

			# Rhythmic FAA aircraft red strobe pulse synced to LP_WarningRed (2.8 rad/s)
			var strobe_wave := pow(maxf(0.0, sin(_time_acc * 2.8)), 4.0)
			for st in _faa_strobe_lights:
				if is_instance_valid(st):
					st.light_energy = float(_base_energies.get(st, 4.0)) * (0.12 + 0.88 * strobe_wave) * clampf(k * 0.85 + 0.25, 0.0, 1.6) * alt_fade

			# Living multi-octave thermal ember flicker in blast pit + massive real-time Engine Ignition Inferno!
			var ember_flicker := 0.86 + 0.12 * sin(_time_acc * 3.7) + 0.06 * sin(_time_acc * 8.9) + 0.04 * sin(_time_acc * 15.3)
			var thrust_norm := clampf(vessel.active_thrust_kn / 380.0, 0.0, 1.4)
			var roar_flicker := 0.84 + 0.14 * sin(_time_acc * 23.0) + 0.10 * cos(_time_acc * 37.0)
			if is_instance_valid(_blast_ember_light):
				var flare := thrust_norm * 16.0 * roar_flicker
				_blast_ember_light.light_energy = (float(_base_energies.get(_blast_ember_light, 11.5)) * ember_flicker + flare) * alt_fade
				_blast_ember_light.light_color = Color(1.0, 0.20, 0.025).lerp(Color(1.0, 0.62, 0.20), clampf(thrust_norm * 0.85, 0.0, 1.0))
			if is_instance_valid(_nozzle_uplight):
				_nozzle_uplight.light_energy = (float(_base_energies.get(_nozzle_uplight, 6.2)) * ember_flicker + thrust_norm * 9.0 * roar_flicker) * alt_fade
				_nozzle_uplight.light_color = Color(1.0, 0.26, 0.03).lerp(Color(1.0, 0.66, 0.24), clampf(thrust_norm * 0.75, 0.0, 1.0))
			if is_instance_valid(_ignition_inferno_light):
				if thrust_norm > 0.02:
					# Positioned slightly below rocket nozzle bells so rich golden-orange rocket fire sweeps the pad & hull without clipping!
					var nozzle_y := clampf(vessel.current_altitude_agl - 2.6, 2.2, 105.0)
					_ignition_inferno_light.position = Vector3(0.0, nozzle_y, 1.2)
					_ignition_inferno_light.light_energy = 24.0 * thrust_norm * roar_flicker * alt_fade
					_ignition_inferno_light.light_color = Color(1.0, 0.50, 0.14).lerp(Color(1.0, 0.72, 0.34), clampf(thrust_norm * 0.50, 0.0, 1.0))
				else:
					_ignition_inferno_light.light_energy = 0.0

			# Photographic starburst lens glow + Fresnel-feathered volumetric stadium air-haze shafts!
			for bmi in _flood_glows:
				if is_instance_valid(bmi):
					var gm := bmi.material_override as StandardMaterial3D
					if gm != null:
						gm.albedo_color = Color(1.0, 0.96, 0.88, clampf(0.46 * k, 0.0, 0.90))
			for smi in _flood_shafts:
				if is_instance_valid(smi):
					var shaft_s := clampf(0.095 * pow(maxf(k, 0.0), 1.35), 0.0, 0.18)
					smi.visible = shaft_s > 0.01
					if smi.visible:
						var sm := smi.material_override as ShaderMaterial
						if sm != null:
							sm.set_shader_parameter("strength", shaft_s)
