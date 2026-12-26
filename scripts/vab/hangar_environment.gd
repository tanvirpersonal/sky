class_name HangarEnvironment
extends Node3D

## Modular Aerospace Vehicle Assembly Hangar & Rendering Controller (Phases 4, 5, 6 & 9).
## - Assembles 22 reusable Blender glTF 2.0 modular assets from `res://assets/hangar/`
## - Upgrades surfaces with our 7 custom Godot 4.8 PBR spatial shaders (with wear & imperfections)
## - Provides balanced industrial lighting, dual ReflectionProbes, and Low/Medium/High/Ultra quality presets
## - Keeps the central Rocket assembly zone 100% independent, unbaked, and unobstructed!

enum QualityPreset { LOW = 0, MEDIUM = 1, HIGH = 2, ULTRA = 3 }
const QUALITY_NAMES: Array[String] = ["Low", "Medium", "High", "Ultra"]

var current_quality: QualityPreset = QualityPreset.HIGH

var world_env: WorldEnvironment
var env_res: Environment
var sun_light: DirectionalLight3D
var interior_lights_root: Node3D
var secondary_props_root: Node3D
var interior_probe: ReflectionProbe
var portal_probe: ReflectionProbe

var _shader_mats: Dictionary = {}
var _scene_cache: Dictionary = {}


func _ready() -> void:
	_build_custom_pbr_materials()
	_setup_lighting_and_atmosphere()
	_assemble_modular_facility()
	apply_quality_preset(current_quality)


# ---------------------------------------------------------------------------
# Phase 4: Bind All 7 Custom Godot PBR Shaders with Surface Imperfections
# ---------------------------------------------------------------------------

func _load_tex_safe(path: String) -> Texture2D:
	if ResourceLoader.exists(path):
		return load(path) as Texture2D
	return null


func _build_custom_pbr_materials() -> void:
	var imp_r := _load_tex_safe("res://assets/textures/T_MetalImperfection_Roughness.png")
	var imp_n := _load_tex_safe("res://assets/textures/T_MetalImperfection_Normal.png")
	var alu_n := _load_tex_safe("res://assets/textures/T_BrushedMetal_Normal.png")
	var alu_r := _load_tex_safe("res://assets/textures/T_BrushedMetal_Roughness.png")
	var grt_n := _load_tex_safe("res://assets/textures/T_Grating_Normal.png")
	var hull_n := _load_tex_safe("res://assets/textures/T_AeroHull_Normal.png")
	var conc_ai := _load_tex_safe("res://assets/textures/T_ConcreteDetail_AI.png")
	if conc_ai == null:
		conc_ai = _load_tex_safe("res://assets/textures/T_HangarFloor_Albedo.png")
	var conc_r := _load_tex_safe("res://assets/textures/T_HangarFloor_Roughness.png")
	var conc_n := _load_tex_safe("res://assets/textures/T_HangarFloor_Normal.png")

	# 1. Metallic Structural Steel
	var sh_steel := load("res://assets/shaders/pbr_metallic_steel.gdshader") as Shader
	var m_steel := ShaderMaterial.new()
	m_steel.shader = sh_steel
	m_steel.set_shader_parameter("base_steel_color", Color(0.18, 0.20, 0.23))
	m_steel.set_shader_parameter("worn_edge_color", Color(0.56, 0.60, 0.66))
	m_steel.set_shader_parameter("base_roughness", 0.44)
	m_steel.set_shader_parameter("imperfection_tex", imp_r)
	m_steel.set_shader_parameter("normal_tex", imp_n)
	_shader_mats["MH_StructuralSteel"] = m_steel

	var m_dark_steel := ShaderMaterial.new()
	m_dark_steel.shader = sh_steel
	m_dark_steel.set_shader_parameter("base_steel_color", Color(0.10, 0.11, 0.13))
	m_dark_steel.set_shader_parameter("worn_edge_color", Color(0.45, 0.48, 0.54))
	m_dark_steel.set_shader_parameter("base_roughness", 0.48)
	m_dark_steel.set_shader_parameter("imperfection_tex", imp_r)
	m_dark_steel.set_shader_parameter("normal_tex", imp_n)
	_shader_mats["MH_DarkForgedSteel"] = m_dark_steel

	var m_grating := ShaderMaterial.new()
	m_grating.shader = sh_steel
	m_grating.set_shader_parameter("base_steel_color", Color(0.20, 0.22, 0.25))
	m_grating.set_shader_parameter("worn_edge_color", Color(0.52, 0.55, 0.60))
	m_grating.set_shader_parameter("base_roughness", 0.50)
	m_grating.set_shader_parameter("world_scale", 1.1)
	m_grating.set_shader_parameter("imperfection_tex", imp_r)
	m_grating.set_shader_parameter("normal_tex", grt_n)
	_shader_mats["MH_PlatformGrating"] = m_grating

	# 2. Painted Industrial Metal (Safety Yellow, Crane Yellow, Wall Slate, Red Cabinet, Blue Cylinders)
	var sh_paint := load("res://assets/shaders/pbr_painted_metal.gdshader") as Shader
	var paint_defs := {
		"MH_SafetyYellow":     [Color(0.90, 0.62, 0.05), 0.40, 0.60, imp_n],
		"MH_CraneYellow":      [Color(0.88, 0.58, 0.05), 0.42, 0.65, imp_n],
		"MH_PaintedWallSlate": [Color(0.24, 0.27, 0.32), 0.54, 0.35, hull_n],
		"MH_ToolRed":          [Color(0.68, 0.11, 0.09), 0.38, 0.50, imp_n],
		"MH_CylinderBlue":     [Color(0.14, 0.38, 0.66), 0.36, 0.45, imp_n],
	}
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

	# 3. Concrete Floor Shader (driven by seamless 1024x1024 AI Concrete + expansion joints!)
	var sh_conc := load("res://assets/shaders/pbr_concrete_floor.gdshader") as Shader
	var m_conc := ShaderMaterial.new()
	m_conc.shader = sh_conc
	m_conc.set_shader_parameter("concrete_tint", Color(0.86, 0.88, 0.92))
	m_conc.set_shader_parameter("slab_size_m", 4.5)
	m_conc.set_shader_parameter("base_roughness", 0.44)
	m_conc.set_shader_parameter("detail_albedo", conc_ai)
	m_conc.set_shader_parameter("macro_roughness", conc_r)
	m_conc.set_shader_parameter("normal_tex", conc_n)
	_shader_mats["MH_ConcreteFloor"] = m_conc
	_shader_mats["MH_ConcretePlinth"] = m_conc

	# 4. Brushed Aluminum Shader
	var sh_alu := load("res://assets/shaders/pbr_brushed_aluminum.gdshader") as Shader
	var m_alu := ShaderMaterial.new()
	m_alu.shader = sh_alu
	m_alu.set_shader_parameter("aluminum_color", Color(0.66, 0.69, 0.74))
	m_alu.set_shader_parameter("base_roughness", 0.27)
	m_alu.set_shader_parameter("brushed_normal", alu_n)
	m_alu.set_shader_parameter("brushed_rough", alu_r)
	_shader_mats["MH_BrushedAluminum"] = m_alu

	# 5. Emissive Warning-Light & High-Bay LED Diffuser Shader
	var sh_em := load("res://assets/shaders/pbr_warning_emissive.gdshader") as Shader
	var m_amber := ShaderMaterial.new()
	m_amber.shader = sh_em
	m_amber.set_shader_parameter("emission_color", Color(1.0, 0.54, 0.03))
	m_amber.set_shader_parameter("emission_energy", 5.2)
	m_amber.set_shader_parameter("pulse_speed", 2.4)
	_shader_mats["MH_WarningAmber"] = m_amber

	var m_led := ShaderMaterial.new()
	m_led.shader = sh_em
	m_led.set_shader_parameter("emission_color", Color(0.98, 0.96, 0.91))
	m_led.set_shader_parameter("emission_energy", 3.8)
	m_led.set_shader_parameter("pulse_speed", 0.0)
	_shader_mats["MH_HighBayLED"] = m_led

	var m_diag := ShaderMaterial.new()
	m_diag.shader = sh_em
	m_diag.set_shader_parameter("emission_color", Color(0.16, 0.78, 0.96))
	m_diag.set_shader_parameter("emission_energy", 2.2)
	m_diag.set_shader_parameter("pulse_speed", 0.0)
	_shader_mats["MH_DiagScreen"] = m_diag

	# 6. Industrial Glass Shader
	var sh_glass := load("res://assets/shaders/pbr_industrial_glass.gdshader") as Shader
	var m_glass := ShaderMaterial.new()
	m_glass.shader = sh_glass
	m_glass.set_shader_parameter("glass_tint", Color(0.54, 0.72, 0.88, 0.36))
	m_glass.set_shader_parameter("glass_roughness", 0.11)
	_shader_mats["MH_IndustrialGlass"] = m_glass

	# 7. Industrial Rubber & Blast-Pad Thermal Shader
	var sh_rub := load("res://assets/shaders/pbr_rubber_thermal.gdshader") as Shader
	var m_rub := ShaderMaterial.new()
	m_rub.shader = sh_rub
	m_rub.set_shader_parameter("rubber_color", Color(0.065, 0.068, 0.075))
	m_rub.set_shader_parameter("base_roughness", 0.86)
	_shader_mats["MH_IndustrialRubber"] = m_rub

	# Save reusable .tres material presets to res://assets/materials/ (non-blocking)
	for mname in _shader_mats:
		var save_p := "res://assets/materials/%s.tres" % mname
		if not FileAccess.file_exists(save_p):
			ResourceSaver.save(_shader_mats[mname], save_p)


# ---------------------------------------------------------------------------
# Phase 5: Industrial Aerospace Lighting, Atmosphere & Sky Rig
# ---------------------------------------------------------------------------

func _setup_lighting_and_atmosphere() -> void:
	world_env = WorldEnvironment.new()
	world_env.name = "HangarWorldEnvironment"
	env_res = Environment.new()
	env_res.background_mode = Environment.BG_SKY

	var sky := Sky.new()
	var sky_mat := ShaderMaterial.new()
	sky_mat.shader = load("res://assets/shaders/hangar_sky_clouds.gdshader")
	# Sun angled from outside the open hangar door (-Z) & slightly right (+X) so sunlight pours into the bay!
	var sun_vec := Vector3(0.36, 0.56, -0.74).normalized()
	sky_mat.set_shader_parameter("sun_dir", sun_vec)
	sky.sky_material = sky_mat
	sky.process_mode = Sky.PROCESS_MODE_QUALITY
	sky.radiance_size = Sky.RADIANCE_SIZE_128
	env_res.sky = sky

	env_res.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env_res.ambient_light_sky_contribution = 0.55
	env_res.ambient_light_color = Color(0.62, 0.70, 0.82)
	env_res.ambient_light_energy = 0.72
	env_res.reflected_light_source = Environment.REFLECTION_SOURCE_SKY

	# ACES Cinematic Tonemapping — keeps metallic highlights crisp without washing out whites!
	env_res.tonemap_mode = Environment.TONE_MAPPER_ACES
	env_res.tonemap_exposure = 0.98
	env_res.tonemap_white = 6.0

	# Subtle aerial perspective depth fog for the distant 350m launch tower & mountain range
	env_res.fog_enabled = true
	env_res.fog_light_color = Color(0.68, 0.80, 0.93)
	env_res.fog_density = 0.00022
	env_res.fog_sky_affect = 0.04

	world_env.environment = env_res
	add_child(world_env)

	# Primary Warm Daylight Sun pouring through the open high-bay doors & side windows!
	sun_light = DirectionalLight3D.new()
	sun_light.name = "SpaceportSunLight"
	sun_light.light_color = Color(1.0, 0.95, 0.86)
	sun_light.light_energy = 1.85
	sun_light.shadow_enabled = true
	sun_light.shadow_bias = 0.03
	sun_light.shadow_normal_bias = 1.4
	sun_light.shadow_blur = 1.35
	sun_light.directional_shadow_max_distance = 165.0
	# Point light FROM sun_vec toward origin
	sun_light.look_at_from_position(sun_vec * 50.0, Vector3.ZERO, Vector3.UP)
	add_child(sun_light)

	# Balanced Interior Aerospace Engineering Work Lights (Neutral 4800K + Warm Safety Accents)
	interior_lights_root = Node3D.new()
	interior_lights_root.name = "InteriorLightingRig"
	add_child(interior_lights_root)

	# Front-Right & Front-Left Key/Fill worklights so the camera-facing side of the rocket has rich 3D modeling!
	_add_omni(Vector3( 6.2, 10.5, 11.0), Color(0.97, 0.96, 0.94), 1.75, 28.0)
	_add_omni(Vector3(-6.4,  8.0, 10.5), Color(0.80, 0.88, 1.00), 1.30, 26.0)
	# Overhead High-Bay Downward SpotLights illuminating the central rocket stack & turntable
	_add_spot(Vector3( 0.0, 23.5,  3.5), Vector3(0.0, 5.0, 0.0), Color(0.98, 0.97, 0.93), 3.4, 34.0, 46.0)
	_add_spot(Vector3( 0.0, 23.5, -6.5), Vector3(0.0, 6.0, -3.0), Color(0.96, 0.97, 1.00), 2.8, 34.0, 48.0)
	# Warm industrial under-catwalk & floor-equipment bounce lights (left & right gantry bays)
	for sx in [-1.0, 1.0]:
		_add_omni(Vector3(sx * 9.2, 3.6, -6.0), Color(1.0, 0.78, 0.44), 0.95, 14.0)
		_add_omni(Vector3(sx * 9.2, 9.2,  2.0), Color(0.95, 0.94, 0.90), 0.85, 15.0)

	# Dual ReflectionProbes (Interior High-Bay + Portal Threshold) for accurate metallic & floor reflections
	interior_probe = ReflectionProbe.new()
	interior_probe.name = "HighBayReflectionProbe"
	interior_probe.update_mode = ReflectionProbe.UPDATE_ONCE
	interior_probe.box_projection = true
	interior_probe.size = Vector3(26.5, 28.5, 37.0)
	interior_probe.position = Vector3(0.0, 13.5, 0.0)
	interior_probe.intensity = 0.82
	interior_probe.max_distance = 65.0
	interior_probe.mesh_lod_threshold = 4.0
	interior_probe.ambient_mode = ReflectionProbe.AMBIENT_ENVIRONMENT
	add_child(interior_probe)

	portal_probe = ReflectionProbe.new()
	portal_probe.name = "PortalReflectionProbe"
	portal_probe.update_mode = ReflectionProbe.UPDATE_ONCE
	portal_probe.size = Vector3(22.0, 24.0, 24.0)
	portal_probe.position = Vector3(0.0, 11.0, -16.0)
	portal_probe.intensity = 0.75
	portal_probe.max_distance = 75.0
	portal_probe.mesh_lod_threshold = 4.0
	add_child(portal_probe)


func _add_omni(pos: Vector3, col: Color, energy: float, rng: float) -> OmniLight3D:
	var l := OmniLight3D.new()
	l.position = pos
	l.light_color = col
	l.light_energy = energy
	l.omni_range = rng
	l.omni_attenuation = 1.2
	interior_lights_root.add_child(l)
	return l


func _add_spot(pos: Vector3, target: Vector3, col: Color, energy: float, rng: float, angle_deg: float) -> SpotLight3D:
	var s := SpotLight3D.new()
	s.light_color = col
	s.light_energy = energy
	s.spot_range = rng
	s.spot_angle = angle_deg
	s.spot_attenuation = 1.15
	s.shadow_enabled = false
	interior_lights_root.add_child(s)
	s.look_at_from_position(pos, target, Vector3.FORWARD)
	return s


# ---------------------------------------------------------------------------
# Phase 6: Modular Hangar Facility Assembly (Reusable glTF 2.0 Kit Pieces!)
# ---------------------------------------------------------------------------

func _spawn_module(parent: Node3D, rel_path: String, pos: Vector3, rot_deg: Vector3 = Vector3.ZERO,
		sc: Vector3 = Vector3.ONE, lod_end: float = 0.0) -> Node3D:
	var full_p := "res://assets/hangar/" + rel_path
	if not _scene_cache.has(full_p):
		if not ResourceLoader.exists(full_p):
			push_warning("Missing modular hangar asset: " + full_p)
			return null
		_scene_cache[full_p] = load(full_p)
	var packed = _scene_cache[full_p]
	if not (packed is PackedScene):
		return null
	var inst := packed.instantiate() as Node3D
	inst.position = pos
	inst.rotation_degrees = rot_deg
	inst.scale = sc
	_upgrade_node_materials(inst, lod_end)
	parent.add_child(inst)
	return inst


func _upgrade_node_materials(node: Node, lod_end: float) -> void:
	if node is MeshInstance3D:
		var mi := node as MeshInstance3D
		if lod_end > 0.0:
			mi.visibility_range_end = lod_end
			mi.visibility_range_end_margin = 8.0
			mi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
		if mi.mesh != null:
			for si in range(mi.mesh.get_surface_count()):
				var orig_mat := mi.mesh.surface_get_material(si)
				if orig_mat != null and _shader_mats.has(orig_mat.resource_name):
					mi.set_surface_override_material(si, _shader_mats[orig_mat.resource_name])
	for c in node.get_children():
		_upgrade_node_materials(c, lod_end)


func _assemble_modular_facility() -> void:
	var struct_grp := Node3D.new(); struct_grp.name = "StructuralGroup"; add_child(struct_grp)
	var plat_grp   := Node3D.new(); plat_grp.name   = "PlatformsGroup";  add_child(plat_grp)
	var crane_grp  := Node3D.new(); crane_grp.name  = "CranesGroup";     add_child(crane_grp)
	var light_grp  := Node3D.new(); light_grp.name  = "LightingGroup";   add_child(light_grp)
	var door_grp   := Node3D.new(); door_grp.name   = "DoorsGroup";      add_child(door_grp)
	var floor_grp  := Node3D.new(); floor_grp.name  = "FloorGroup";      add_child(floor_grp)
	secondary_props_root = Node3D.new(); secondary_props_root.name = "PropsGroup"; add_child(secondary_props_root)

	# 1. FLOOR & CENTRAL ROCKET INTEGRATION TURNTABLE (R=4.65m pit at 0,0,0)
	_spawn_module(floor_grp, "floor/mod_floor_slab.glb", Vector3.ZERO)
	_spawn_module(floor_grp, "floor/mod_integration_turntable.glb", Vector3.ZERO)
	for bz in [-15.0, -9.0, -3.0, 3.0, 9.0, 15.0]:
		_spawn_module(floor_grp, "floor/mod_trench_grate.glb", Vector3(-6.75, 0.0, bz), Vector3.ZERO, Vector3.ONE, 95.0)
		_spawn_module(floor_grp, "floor/mod_trench_grate.glb", Vector3( 6.75, 0.0, bz), Vector3.ZERO, Vector3.ONE, 95.0)

	# 2. STRUCTURAL STEEL H-BEAM COLUMNS (14x), WINDOW TRUSS BAYS (12x), ROOF TRUSSES (7x) & REAR WALL
	var col_zs: Array[float] = [-18.0, -12.0, -6.0, 0.0, 6.0, 12.0, 18.0]
	for cz in col_zs:
		# Left tower column at X=-12.2 (facing +X inward), Right tower column at X=+12.2 (rotated 180° facing -X inward!)
		_spawn_module(struct_grp, "structural/mod_steel_column.glb", Vector3(-12.2, 0.0, cz), Vector3(0, 0, 0))
		_spawn_module(struct_grp, "structural/mod_steel_column.glb", Vector3( 12.2, 0.0, cz), Vector3(0, 180, 0))
		# Spanning overhead roof truss at Y=25.4m
		_spawn_module(struct_grp, "structural/mod_roof_truss.glb", Vector3(0.0, 25.4, cz))

	var bay_zs: Array[float] = [-15.0, -9.0, -3.0, 3.0, 9.0, 15.0]
	for bz in bay_zs:
		_spawn_module(struct_grp, "structural/mod_wall_truss_bay.glb", Vector3(-12.75, 0.0, bz), Vector3(0, 0, 0))
		_spawn_module(struct_grp, "structural/mod_wall_truss_bay.glb", Vector3( 12.75, 0.0, bz), Vector3(0, 180, 0))

	# Enclosed solid ceiling roof deck above the roof trusses so overhead interior stays dark/industrial!
	var roof_cap := MeshInstance3D.new()
	var rbox := BoxMesh.new()
	rbox.size = Vector3(27.0, 0.45, 37.5)
	roof_cap.mesh = rbox
	roof_cap.position = Vector3(0.0, 28.35, 0.0)
	roof_cap.material_override = _shader_mats["MH_DarkForgedSteel"]
	struct_grp.add_child(roof_cap)

	# Rear engineering wall at Z = +18.2m
	_spawn_module(struct_grp, "structural/mod_rear_wall.glb", Vector3(0.0, 0.0, 18.2))

	# 3. MULTI-LEVEL MAINTENANCE PLATFORMS (3 tiers x 6 bays x 2 sides), WRAP BALCONIES, ELEVATOR & STAIRS!
	for lv_y in [4.8, 9.6, 14.4]:
		for bz in bay_zs:
			_spawn_module(plat_grp, "platforms/mod_gantry_platform.glb", Vector3(-12.1, lv_y, bz), Vector3(0, 0, 0))
			_spawn_module(plat_grp, "platforms/mod_gantry_platform.glb", Vector3( 12.1, lv_y, bz), Vector3(0, 180, 0))

	# NASA VAB-inspired C-shaped semi-circular upper service jaws at Y=14.4m (retracted cleanly outside central bay!)
	_spawn_module(plat_grp, "platforms/mod_wrap_platform.glb", Vector3(-12.0, 14.42, -2.5), Vector3(0, 0, 0))
	_spawn_module(plat_grp, "platforms/mod_wrap_platform.glb", Vector3( 12.0, 14.42, -2.5), Vector3(0, 180, 0))

	# Caged Freight/Crew Elevator Shaft on Left Rear Gantry + Switchback Stairs on Right Gantry!
	_spawn_module(plat_grp, "platforms/mod_elevator_shaft.glb", Vector3(-10.2, 0.0, 10.5))
	for si in range(3):
		_spawn_module(plat_grp, "platforms/mod_access_stair.glb", Vector3(10.3, float(si) * 4.8, -11.5 + float(si) * 5.2), Vector3(0, 0, 0), Vector3.ONE, 110.0)

	# 4. OVERHEAD 250-TON BRIDGE CRANE + TWIN UPPER DOORWAY CANTILEVER JIB CRANES (Ref Image 2!)
	_spawn_module(crane_grp, "cranes/mod_bridge_crane.glb", Vector3(0.0, 23.55, -3.5))
	_spawn_module(crane_grp, "cranes/mod_cantilever_jib.glb", Vector3(-11.4, 18.2, -14.8), Vector3(0, 0, 0))
	_spawn_module(crane_grp, "cranes/mod_cantilever_jib.glb", Vector3( 11.4, 18.2, -14.8), Vector3(0, 180, 0))

	# 5. MONUMENTAL HIGH-BAY PORTAL, SLIDING DOORS & OVERHEAD RIBBED WEATHER SHUTTER (Z = -18.2m)
	_spawn_module(door_grp, "doors/mod_door_portal.glb", Vector3(0.0, 0.0, -18.2))
	_spawn_module(door_grp, "doors/mod_sliding_door_panel.glb", Vector3(-10.1, 0.0, -18.85))
	_spawn_module(door_grp, "doors/mod_sliding_door_panel.glb", Vector3( 10.1, 0.0, -18.85))
	_spawn_module(door_grp, "doors/mod_overhead_shutter.glb", Vector3(0.0, 19.3, -18.0))

	# 6. OVERHEAD HIGH-BAY LED LUMINAIRES & PULSING AMBER SAFETY BEACONS
	for lz in [-12.0, -6.0, 0.0, 6.0, 12.0]:
		for lx in [-5.8, 0.0, 5.8]:
			_spawn_module(light_grp, "lighting/mod_highbay_luminaire.glb", Vector3(lx, 24.55, lz), Vector3.ZERO, Vector3.ONE, 120.0)
	for bpos in [Vector3(-6.85, 2.2, -17.6), Vector3(6.85, 2.2, -17.6), Vector3(-8.9, 4.95, -6.0), Vector3(8.9, 4.95, -6.0)]:
		_spawn_module(light_grp, "lighting/mod_warning_beacon.glb", bpos, Vector3.ZERO, Vector3.ONE, 90.0)

	# 7. INDUSTRIAL PROPS (Yellow Floor Scissor Lifts, Tool Stations, HVAC/Cable Runs) & OUTDOOR LAUNCH COMPLEX!
	_spawn_module(secondary_props_root, "props/mod_scissor_lift.glb", Vector3(-7.4, 0.0, -9.8), Vector3(0, 14, 0), Vector3.ONE, 95.0)
	_spawn_module(secondary_props_root, "props/mod_scissor_lift.glb", Vector3( 7.6, 0.0, -8.6), Vector3(0, -162, 0), Vector3.ONE, 95.0)
	_spawn_module(secondary_props_root, "props/mod_tool_station.glb", Vector3(-8.3, 0.0, -2.2), Vector3(0, 0, 0), Vector3.ONE, 85.0)
	_spawn_module(secondary_props_root, "props/mod_tool_station.glb", Vector3( 8.3, 0.0,  1.8), Vector3(0, 180, 0), Vector3.ONE, 85.0)
	for bz in bay_zs:
		_spawn_module(secondary_props_root, "props/mod_cable_duct_run.glb", Vector3(-11.4, 19.8, bz), Vector3(0, 0, 0), Vector3.ONE, 110.0)
		_spawn_module(secondary_props_root, "props/mod_cable_duct_run.glb", Vector3( 11.4, 19.8, bz), Vector3(0, 180, 0), Vector3.ONE, 110.0)

	# Outdoor Spaceport Launch Complex (Blender +Y exported to Godot -Z outside open hangar doors!)
	_spawn_module(door_grp, "props/mod_exterior_facility.glb", Vector3.ZERO)


# ---------------------------------------------------------------------------
# Phase 9: Real-Time Graphics Quality Presets (Low / Medium / High / Ultra)
# ---------------------------------------------------------------------------

func apply_quality_preset(preset: QualityPreset) -> void:
	current_quality = preset
	if env_res == null:
		return

	var vp := get_viewport()
	match preset:
		QualityPreset.LOW:
			env_res.ssao_enabled = false
			env_res.ssil_enabled = false
			env_res.ssr_enabled = false
			env_res.volumetric_fog_enabled = false
			env_res.glow_enabled = false
			sun_light.shadow_enabled = true
			RenderingServer.directional_shadow_atlas_set_size(1024, true)
			if vp != null:
				vp.msaa_3d = Viewport.MSAA_DISABLED
			if secondary_props_root != null:
				secondary_props_root.visible = false
			if portal_probe != null:
				portal_probe.visible = false

		QualityPreset.MEDIUM:
			env_res.ssao_enabled = true
			env_res.ssao_radius = 1.0
			env_res.ssao_intensity = 1.25
			env_res.ssil_enabled = false
			env_res.ssr_enabled = false
			env_res.volumetric_fog_enabled = false
			env_res.glow_enabled = true
			env_res.glow_intensity = 0.24
			RenderingServer.directional_shadow_atlas_set_size(2048, true)
			if vp != null:
				vp.msaa_3d = Viewport.MSAA_2X
			if secondary_props_root != null:
				secondary_props_root.visible = true
			if portal_probe != null:
				portal_probe.visible = true

		QualityPreset.HIGH:
			env_res.ssao_enabled = true
			env_res.ssao_radius = 1.25
			env_res.ssao_intensity = 1.65
			env_res.ssil_enabled = false
			env_res.ssr_enabled = true
			env_res.ssr_max_steps = 32
			env_res.ssr_fade_in = 0.15
			env_res.ssr_fade_out = 2.0
			env_res.volumetric_fog_enabled = false
			env_res.glow_enabled = true
			env_res.glow_intensity = 0.30
			env_res.glow_bloom = 0.05
			RenderingServer.directional_shadow_atlas_set_size(4096, true)
			if vp != null:
				vp.msaa_3d = Viewport.MSAA_2X
			if secondary_props_root != null:
				secondary_props_root.visible = true
			if portal_probe != null:
				portal_probe.visible = true

		QualityPreset.ULTRA:
			env_res.ssao_enabled = true
			env_res.ssao_radius = 1.35
			env_res.ssao_intensity = 1.80
			env_res.ssil_enabled = true
			env_res.ssr_enabled = true
			env_res.ssr_max_steps = 56
			env_res.ssr_fade_in = 0.12
			env_res.ssr_fade_out = 2.2
			env_res.volumetric_fog_enabled = true
			env_res.volumetric_fog_density = 0.0038
			env_res.volumetric_fog_albedo = Color(0.92, 0.95, 1.0)
			env_res.volumetric_fog_anisotropy = 0.62
			env_res.volumetric_fog_length = 85.0
			env_res.volumetric_fog_sky_affect = 0.05
			env_res.glow_enabled = true
			env_res.glow_intensity = 0.34
			env_res.glow_bloom = 0.06
			RenderingServer.directional_shadow_atlas_set_size(4096, true)
			if vp != null:
				vp.msaa_3d = Viewport.MSAA_4X
			if secondary_props_root != null:
				secondary_props_root.visible = true
			if portal_probe != null:
				portal_probe.visible = true


func cycle_quality() -> String:
	var nxt := ((int(current_quality) + 1) % 4) as QualityPreset
	apply_quality_preset(nxt)
	return QUALITY_NAMES[int(current_quality)]
