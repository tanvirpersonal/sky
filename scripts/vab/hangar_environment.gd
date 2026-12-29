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
var contact_shadow: MeshInstance3D
var _bounce_lights: Array[OmniLight3D] = []
var _idle_time := 0.0
const IDLE_FPS := 30
# Painted walls replace the built ones when the pictures are in the project
const SIDE_WALL_IMAGE := "res://assets/textures/walls/1000044972.png"
const DOOR_WALL_IMAGE := "res://assets/textures/walls/1000044971.png"
const BACK_WALL_IMAGE := "res://assets/textures/walls/back_wall.png"
const SUN_DIR := Vector3(0.21, 0.97, 0.12)  # towards the sun
const SKYLIGHT_Y := 54.9
const DUST_PER_BEAM := 70
var _dust: Array[Node3D] = []
const FLOOR_IMAGE := "res://assets/textures/floor/hangar_floor.png"
const WORKSHOP_HDRI := "res://assets/textures/hdri/aircraft_workshop_01_2k.hdr"
var portal_probe: ReflectionProbe
var mood: Node3D

var _shader_mats: Dictionary = {}
var _scene_cache: Dictionary = {}


func _ready() -> void:
	_build_custom_pbr_materials()
	_setup_lighting_and_atmosphere()
	_assemble_modular_facility()
	_bake_static_geometry()
	_add_cheap_effects()
	mood = preload("res://scripts/vab/hangar_mood.gd").new()
	add_child(mood)
	_setup_reflection_probe()
	apply_quality_preset(GameState.quality_preset_index as QualityPreset)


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

	# 1. Metallic Structural Steel (calibrated gunmetal highlight contrast so trusswork never crushes to flat black!)
	var sh_steel := load("res://assets/shaders/pbr_metallic_steel.gdshader") as Shader
	var m_steel := ShaderMaterial.new()
	m_steel.shader = sh_steel
	m_steel.set_shader_parameter("base_steel_color", Color(0.26, 0.30, 0.35))
	m_steel.set_shader_parameter("worn_edge_color", Color(0.62, 0.66, 0.72))
	m_steel.set_shader_parameter("base_roughness", 0.42)
	m_steel.set_shader_parameter("imperfection_tex", imp_r)
	m_steel.set_shader_parameter("normal_tex", imp_n)
	_shader_mats["MH_StructuralSteel"] = m_steel

	var m_dark_steel := ShaderMaterial.new()
	m_dark_steel.shader = sh_steel
	m_dark_steel.set_shader_parameter("base_steel_color", Color(0.15, 0.18, 0.22))
	m_dark_steel.set_shader_parameter("worn_edge_color", Color(0.50, 0.54, 0.60))
	m_dark_steel.set_shader_parameter("base_roughness", 0.46)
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
		"MH_AeroWhiteTank":    [Color(0.84, 0.87, 0.90), 0.34, 0.28, hull_n],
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
	m_diag.set_shader_parameter("emission_color", Color(0.16, 0.82, 1.0))
	m_diag.set_shader_parameter("emission_energy", 3.6)
	m_diag.set_shader_parameter("pulse_speed", 0.0)
	_shader_mats["MH_DiagScreen"] = m_diag

	# 6. Industrial Glass Shader (crystal-clear blue-tinted armored observation glass revealing illuminated telemetry bays!)
	var sh_glass := load("res://assets/shaders/pbr_industrial_glass.gdshader") as Shader
	var m_glass := ShaderMaterial.new()
	m_glass.shader = sh_glass
	m_glass.set_shader_parameter("glass_tint", Color(0.32, 0.56, 0.78, 0.22))
	m_glass.set_shader_parameter("glass_roughness", 0.08)
	_shader_mats["MH_IndustrialGlass"] = m_glass

	# 7. Industrial Rubber & Blast-Pad Thermal Shader
	var sh_rub := load("res://assets/shaders/pbr_rubber_thermal.gdshader") as Shader
	var m_rub := ShaderMaterial.new()
	m_rub.shader = sh_rub
	m_rub.set_shader_parameter("rubber_color", Color(0.065, 0.068, 0.075))
	m_rub.set_shader_parameter("base_roughness", 0.86)
	_shader_mats["MH_IndustrialRubber"] = m_rub

	# 8. Colossal 120m x 140m x 116m True-Scale Mega-VAB Architectural Wall & Epoxy Deck Shaders!
	var sh_mwall := load("res://assets/shaders/hangar_mega_wall.gdshader") as Shader
	var m_mwall := ShaderMaterial.new()
	m_mwall.shader = sh_mwall
	m_mwall.set_shader_parameter("bay_width_m", 16.0)
	m_mwall.set_shader_parameter("imperfection_tex", imp_r)
	m_mwall.set_shader_parameter("normal_tex", hull_n)
	_shader_mats["MH_MegaWall"] = m_mwall

	var sh_mfloor := load("res://assets/shaders/hangar_mega_floor.gdshader") as Shader
	var m_mfloor := ShaderMaterial.new()
	m_mfloor.shader = sh_mfloor
	m_mfloor.set_shader_parameter("hole_radius", 7.42)
	m_mfloor.set_shader_parameter("slab_size_m", 5.0)
	m_mfloor.set_shader_parameter("detail_albedo", conc_ai)
	m_mfloor.set_shader_parameter("macro_roughness", conc_r)
	m_mfloor.set_shader_parameter("normal_tex", conc_n)
	_shader_mats["MH_MegaFloor"] = m_mfloor

	var sh_far := load("res://assets/shaders/hangar_far_wall.gdshader") as Shader
	var m_far_side := ShaderMaterial.new()
	m_far_side.shader = sh_far
	m_far_side.set_shader_parameter("is_rear_wall", 0.0)
	m_far_side.set_shader_parameter("bay_width_m", 16.0)
	m_far_side.set_shader_parameter("detail_tex", imp_r)
	_shader_mats["MH_FarSideWall"] = m_far_side

	var m_far_rear := ShaderMaterial.new()
	m_far_rear.shader = sh_far
	m_far_rear.set_shader_parameter("is_rear_wall", 1.0)
	m_far_rear.set_shader_parameter("bay_width_m", 16.0)
	m_far_rear.set_shader_parameter("detail_tex", imp_r)
	_shader_mats["MH_FarRearWall"] = m_far_rear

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
	# 100% Isolated Indoor High-Bay: background stays BG_COLOR so zero outdoor sky is ever drawn,
	# while env_res.sky provides real 32-bit CC0 indoor workshop HDRI specular reflections!
	env_res.background_mode = Environment.BG_COLOR
	env_res.background_color = Color(0.024, 0.038, 0.052)

	if ResourceLoader.exists(WORKSHOP_HDRI):
		var sky_mat := PanoramaSkyMaterial.new()
		sky_mat.panorama = load(WORKSHOP_HDRI) as Texture2D
		sky_mat.energy_multiplier = 0.92
		var sky_res := Sky.new()
		sky_res.sky_material = sky_mat
		sky_res.radiance_size = Sky.RADIANCE_SIZE_256
		env_res.sky = sky_res
		env_res.sky_rotation = Vector3(0.0, deg_to_rad(36.0), 0.0)
		env_res.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
		env_res.ambient_light_sky_contribution = 0.62
		env_res.ambient_light_color = Color(0.32, 0.44, 0.54)
		env_res.ambient_light_energy = 0.56
		env_res.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	else:
		env_res.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
		env_res.ambient_light_color = Color(0.38, 0.46, 0.56)
		env_res.ambient_light_energy = 0.54
		env_res.reflected_light_source = Environment.REFLECTION_SOURCE_BG

	# ACES Cinematic Tonemapping — keeps metallic highlights & LED light bars crisp without washing out whites!
	env_res.tonemap_mode = Environment.TONE_MAPPER_ACES
	env_res.tonemap_exposure = 0.98
	env_res.tonemap_white = 6.2

	# Subtle KSP2-style deep teal-industrial indoor high-bay depth haze
	env_res.fog_enabled = true
	env_res.fog_light_color = Color(0.052, 0.086, 0.112)
	env_res.fog_density = 0.0022
	env_res.fog_sky_affect = 0.0

	world_env.environment = env_res
	add_child(world_env)

	# Overhead Indoor High-Bay Key Directional Light (neutral aerospace LED color, no outdoor yellow sunbeam!)
	sun_light = DirectionalLight3D.new()
	sun_light.name = "HighBayOverheadKeyLight"
	sun_light.light_color = Color(0.96, 0.97, 1.0)
	sun_light.light_energy = 0.95
	sun_light.shadow_enabled = true
	sun_light.shadow_bias = 0.03
	sun_light.shadow_normal_bias = 1.4
	sun_light.shadow_blur = 1.5
	sun_light.directional_shadow_max_distance = 110.0
	sun_light.look_at_from_position(SUN_DIR * 50.0, Vector3.ZERO, Vector3.UP)
	add_child(sun_light)

	# Balanced Interior Aerospace Engineering Work Lights (Neutral 4800K + Warm Safety Accents)
	interior_lights_root = Node3D.new()
	interior_lights_root.name = "InteriorLightingRig"
	add_child(interior_lights_root)

	# Front-Right & Front-Left Key/Fill worklights scaled for the COLOSSAL 120m x 140m x 116m Mega-VAB!
	_add_omni(Vector3( 14.0, 20.0,  22.0), Color(0.98, 0.97, 0.95), 2.85, 76.0)
	_add_omni(Vector3(-14.0, 16.0,  20.5), Color(0.84, 0.91, 1.00), 2.15, 72.0)
	# Rear rim-fill so the back of the rocket & closed 96m blast door stay cleanly readable
	_add_omni(Vector3(  0.0, 24.0, -28.0), Color(0.92, 0.95, 1.00), 2.25, 78.0)
	# Overhead Cathedral High-Bay Downward SpotLights illuminating the central rocket stack & flame trench!
	_add_spot(Vector3( 0.0, 96.0,  10.0), Vector3(0.0, 10.0,  0.0), Color(0.98, 0.97, 0.93), 9.5, 130.0, 52.0)
	_add_spot(Vector3( 0.0, 96.0, -14.0), Vector3(0.0, 12.0, -4.0), Color(0.94, 0.97, 1.00), 8.0, 130.0, 52.0)
	# Warm work-platform bounce lights & Rear Mission Control Gallery cyan glow!
	for sx in [-1.0, 1.0]:
		_bounce_lights.append(_add_omni(Vector3(sx * 24.0, 14.0, -12.0), Color(1.0, 0.78, 0.36), 2.6, 48.0))
		_bounce_lights.append(_add_omni(Vector3(sx * 24.0, 34.0,   6.0), Color(0.90, 0.96, 1.00), 2.8, 52.0))
		_bounce_lights.append(_add_omni(Vector3(sx * 26.0, 62.0,  -4.0), Color(0.86, 0.94, 1.00), 3.0, 58.0))
	_bounce_lights.append(_add_omni(Vector3(0.0, 26.0, 52.0), Color(0.24, 0.72, 0.96), 3.4, 52.0))
	portal_probe = null


func _setup_reflection_probe() -> void:
	# Created AFTER hangar walls, curved work platforms, bridge cranes, and LED banks so cubemap captures the whole 120x140x116m hall!
	interior_probe = ReflectionProbe.new()
	interior_probe.name = "HighBayReflectionProbe"
	interior_probe.update_mode = ReflectionProbe.UPDATE_ONCE
	interior_probe.box_projection = true
	interior_probe.size = Vector3(124.0, 120.0, 144.0)
	interior_probe.position = Vector3(0.0, 56.0, 0.0)
	interior_probe.intensity = 1.05
	interior_probe.max_distance = 175.0
	interior_probe.mesh_lod_threshold = 4.0
	interior_probe.ambient_mode = ReflectionProbe.AMBIENT_ENVIRONMENT
	add_child(interior_probe)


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


func _disable_shadows(node: Node) -> void:
	if node is GeometryInstance3D:
		(node as GeometryInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	for c in node.get_children():
		_disable_shadows(c)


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

	# =========================================================================
	# COLOSSAL 120m W x 140m D x 116m H AEROSPACE MEGA-VAB HIGH-BAY 01!
	# - Zero camera wall clipping even at 58m max zoom & 72m vertical pan!
	# - True 1:1 world-meter PBR wall & epoxy floor shaders (8 tris perimeter!)
	# - 10 bespoke Blender 5.3 MCP monumental modules welded per material for high FPS!
	# =========================================================================

	# 1. HERO R=8.4m RECESSED FLAME-TRENCH PEDESTAL & 120m x 140m TRUE-SCALE EPOXY CONCRETE DECK!
	_spawn_module(floor_grp, "mega/mega_integration_pedestal.glb", Vector3.ZERO)
	var mega_deck := MeshInstance3D.new()
	var deck_pm := PlaneMesh.new()
	deck_pm.size = Vector2(121.0, 141.0)
	mega_deck.mesh = deck_pm
	mega_deck.position = Vector3(0.0, 0.0, 0.0)
	mega_deck.material_override = _shader_mats["MH_MegaFloor"]
	floor_grp.add_child(mega_deck)

	# 2. LIGHTWEIGHT 8-TRIANGLE SEALED PERIMETER SHELL (X: +-60m, Z: +-70m, Y: 0..116m — ZERO OUTSIDE LIGHT LEAK!)
	for sx in [-1.0, 1.0]:
		var sw := MeshInstance3D.new()
		var qm := QuadMesh.new()
		qm.size = Vector2(141.0, 117.0)
		sw.mesh = qm
		sw.position = Vector3(sx * 60.0, 58.0, 0.0)
		sw.rotation_degrees = Vector3(0.0, 90.0 if sx < 0.0 else -90.0, 0.0)
		sw.material_override = _shader_mats["MH_MegaWall"]
		struct_grp.add_child(sw)

	var front_wall := MeshInstance3D.new()
	var fqm := QuadMesh.new()
	fqm.size = Vector2(121.0, 117.0)
	front_wall.mesh = fqm
	front_wall.position = Vector3(0.0, 58.0, -70.0)
	front_wall.material_override = _shader_mats["MH_MegaWall"]
	struct_grp.add_child(front_wall)

	var rear_wall := MeshInstance3D.new()
	var rqm := QuadMesh.new()
	rqm.size = Vector2(121.0, 117.0)
	rear_wall.mesh = rqm
	rear_wall.position = Vector3(0.0, 58.0, 70.0)
	rear_wall.rotation_degrees = Vector3(0.0, 180.0, 0.0)
	rear_wall.material_override = _shader_mats["MH_MegaWall"]
	struct_grp.add_child(rear_wall)

	var roof_cap := MeshInstance3D.new()
	var rbox := BoxMesh.new()
	rbox.size = Vector3(124.0, 1.2, 144.0)
	roof_cap.mesh = rbox
	roof_cap.position = Vector3(0.0, 116.2, 0.0)
	roof_cap.material_override = _shader_mats["MH_DarkForgedSteel"]
	struct_grp.add_child(roof_cap)

	# 3. 16 MONUMENTAL 112m VERTICAL STEEL SUPER-COLUMNS (X=+-58.0m) & 7 CATHEDRAL 118m ROOF TRUSSES (Y=104m)!
	for cz in [-56.0, -40.0, -24.0, -8.0, 8.0, 24.0, 40.0, 56.0]:
		_spawn_module(struct_grp, "mega/mega_super_column.glb", Vector3(-58.0, 0.0, cz), Vector3(0.0, 0.0, 0.0))
		_spawn_module(struct_grp, "mega/mega_super_column.glb", Vector3( 58.0, 0.0, cz), Vector3(0.0, 180.0, 0.0))
	for tz in [-52.0, -35.0, -18.0, 0.0, 18.0, 35.0, 52.0]:
		_spawn_module(struct_grp, "mega/mega_roof_truss.glb", Vector3(0.0, 103.8, tz), Vector3.ZERO)

	# 4. 5 MONUMENTAL TIERS OF RETRACTABLE NASA VAB CURVED CIRCULAR ROCKET WORK PLATFORMS (49m..54m WIDE-OPEN CENTRAL WELL!)
	var plat_tiers := [
		[18.0, 1.06],
		[34.0, 1.03],
		[50.0, 1.00],
		[66.0, 1.00],
		[80.0, 1.00],
	]
	for pt in plat_tiers:
		var py: float = pt[0]
		var ps: float = pt[1]
		_spawn_module(plat_grp, "mega/mega_curved_work_platform.glb", Vector3(0.0, py, 0.0), Vector3(0.0, 0.0, 0.0), Vector3(ps, 1.0, ps))
		_spawn_module(plat_grp, "mega/mega_curved_work_platform.glb", Vector3(0.0, py, 0.0), Vector3(0.0, 180.0, 0.0), Vector3(ps, 1.0, ps))

	# 5. TWIN COLOSSAL 325-TON & 175-TON DOUBLE-GIRDER YELLOW OVERHEAD BRIDGE CRANES (Y = 91.8m!)
	_spawn_module(crane_grp, "mega/mega_hero_bridge_crane.glb", Vector3(0.0, 91.8, -6.0), Vector3.ZERO)
	_spawn_module(crane_grp, "mega/mega_hero_bridge_crane.glb", Vector3(0.0, 91.8, 38.0), Vector3(0.0, 180.0, 0.0))

	# 6. MONUMENTAL 96m SEALED NASA INVERTED-T LAUNCH PORTAL (FRONT Z=-69.0m) & 3-STORY CONTROL GALLERY (REAR Z=+69.2m)!
	_spawn_module(door_grp, "mega/mega_highbay_blast_door.glb", Vector3(0.0, 0.0, -69.0), Vector3.ZERO)
	_spawn_module(door_grp, "mega/mega_control_gallery.glb", Vector3(0.0, 0.0, 69.2), Vector3.ZERO)

	# 7. HUMAN-SCALE AEROSPACE GROUND SUPPORT EQUIPMENT (OUTER STAGING BAYS |X| >= 20m — 100% CLEAR OF BUILD ZONE!)
	# 4x 12m Horizontal LOX/LH2 Ground Cryogenic Storage Vessels
	for sx in [-1.0, 1.0]:
		_spawn_module(secondary_props_root, "mega/mega_gse_cryo_tank.glb", Vector3(sx * 45.0, 0.0, -34.0), Vector3(0.0, 90.0 if sx < 0.0 else -90.0, 0.0))
		_spawn_module(secondary_props_root, "mega/mega_gse_cryo_tank.glb", Vector3(sx * 45.0, 0.0,  20.0), Vector3(0.0, 90.0 if sx < 0.0 else -90.0, 0.0))
		# 4x 9m Mobile Rocket Service Scaffold Towers
		_spawn_module(secondary_props_root, "mega/mega_gse_cradle.glb", Vector3(sx * 29.0, 0.0, -20.0), Vector3(0.0, 18.0 * sx, 0.0))
		_spawn_module(secondary_props_root, "mega/mega_gse_cradle.glb", Vector3(sx * 31.0, 0.0,  18.0), Vector3(0.0, -162.0 * sx, 0.0))
		# 4x Human-Scale Mobile Telemetry Consoles, Red Tool Chests & Pressurized N2 Gas Racks
		_spawn_module(secondary_props_root, "mega/mega_gse_console.glb", Vector3(sx * 21.5, 0.0, -10.0), Vector3(0.0, -72.0 * sx, 0.0))
		_spawn_module(secondary_props_root, "mega/mega_gse_console.glb", Vector3(sx * 22.5, 0.0,  14.0), Vector3(0.0, -108.0 * sx, 0.0))
		# Yellow High-Reach Scissor Lifts parked near staging line
		_spawn_module(secondary_props_root, "props/mod_scissor_lift.glb", Vector3(sx * 19.5, 0.0, -24.0), Vector3(0.0, 22.0 * sx, 0.0))


# ---------------------------------------------------------------------------
# Performance: the hangar never moves, so weld it into one mesh per material
# (hundreds of draw calls become a few dozen) and keep it out of the shadow pass.
# Only the rocket casts shadows; the closed roof would otherwise black out the bay.
# ---------------------------------------------------------------------------

func _bake_static_geometry() -> void:
	for group in get_children():
		if group is Node3D and String(group.name).ends_with("Group"):
			_weld_group(group)

func _weld_group(group: Node3D) -> void:
	var tools := {}      # [material, vertex layout] -> SurfaceTool
	var materials := {}
	var sources := group.find_children("*", "MeshInstance3D", true, false)
	for node in sources:
		var mi := node as MeshInstance3D
		if mi.mesh == null:
			continue
		for si in mi.mesh.get_surface_count():
			var mat: Material = mi.get_active_material(si)
			var arrays := mi.mesh.surface_get_arrays(si)
			var layout := 0
			for a in [Mesh.ARRAY_NORMAL, Mesh.ARRAY_TANGENT, Mesh.ARRAY_COLOR, Mesh.ARRAY_TEX_UV, Mesh.ARRAY_TEX_UV2, Mesh.ARRAY_INDEX]:
				if arrays[a] != null:
					layout |= 1 << a
			var key := [mat, layout]
			if not tools.has(key):
				tools[key] = SurfaceTool.new()
				materials[key] = mat
			(tools[key] as SurfaceTool).append_from(mi.mesh, si, mi.global_transform)
	for child in group.get_children():
		group.remove_child(child)
		child.queue_free()
	for key in tools:
		var welded := MeshInstance3D.new()
		welded.mesh = (tools[key] as SurfaceTool).commit()
		welded.material_override = materials[key]
		welded.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		group.add_child(welded)


# A single quad just above the concrete, from wall to wall
func _add_painted_floor(parent: Node3D) -> void:
	var plane := PlaneMesh.new()
	plane.size = Vector2(55.2, 71.6)
	var mat := ShaderMaterial.new()
	mat.shader = load("res://assets/shaders/floor_picture.gdshader")
	mat.set_shader_parameter("picture", load(FLOOR_IMAGE))
	var node := MeshInstance3D.new()
	node.mesh = plane
	node.material_override = mat
	node.position.y = 0.015
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(node)

# PBR-lit industrial hangar wall quad with soft KSP2 teal-slate ambient readability + metallic sheen!
func _picture_wall(path: String, fallback: Material) -> Material:
	if not ResourceLoader.exists(path):
		return fallback
	var tex := load(path) as Texture2D
	var mat := StandardMaterial3D.new()
	mat.albedo_texture = tex
	mat.albedo_color = Color(0.54, 0.64, 0.66)
	mat.metallic = 0.32
	mat.roughness = 0.44
	mat.metallic_specular = 0.58
	mat.emission_enabled = true
	mat.emission_texture = tex
	mat.emission = Color(0.32, 0.42, 0.44)
	mat.emission_operator = BaseMaterial3D.EMISSION_OP_MULTIPLY
	mat.emission_energy_multiplier = 0.68
	var nrm := _load_tex_safe("res://assets/textures/T_AeroHull_Normal.png")
	if nrm != null:
		mat.normal_enabled = true
		mat.normal_texture = nrm
		mat.normal_scale = 0.32
	mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	return mat


# ---------------------------------------------------------------------------
# Tricks that look rich and cost little
# ---------------------------------------------------------------------------

# Every sunbeam starts at a roof window and follows the sun, so the light has a visible source
func _add_sunlight() -> void:
	var beam := ShaderMaterial.new()
	beam.shader = load("res://assets/shaders/fake_sun_beam.gdshader")
	var cone := CylinderMesh.new()
	cone.top_radius = 1.0
	cone.bottom_radius = 1.25
	cone.height = 1.0
	cone.radial_segments = 16
	cone.rings = 1
	cone.cap_top = false
	cone.cap_bottom = false
	var floor_light := ShaderMaterial.new()
	floor_light.shader = load("res://assets/shaders/fake_sun_patch.gdshader")
	var patch := PlaneMesh.new()
	patch.size = Vector2(9.0, 12.0)

	_add_spot(Vector3(11.0, SKYLIGHT_Y - 8.0, -3.0), Vector3(0.0, 7.0, 0.0), Color(1.0, 0.86, 0.58), 3.5, 60.0, 20.0)
	var drop := SUN_DIR * (SKYLIGHT_Y / SUN_DIR.y)  # from a window down to the floor
	for window in [Vector2(-13.0, -8.0), Vector2(-13.0, 16.0), Vector2(13.0, -8.0), Vector2(13.0, 16.0)]:
		var top := Vector3(window.x, SKYLIGHT_Y, window.y)
		var foot := top - drop
		var shaft := MeshInstance3D.new()
		shaft.mesh = cone
		shaft.material_override = beam
		shaft.transform = Transform3D(Basis(Vector3(4.0, 0, 0), drop, Vector3(0, 0, 5.5)), (top + foot) * 0.5)
		shaft.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(shaft)

		var lit := MeshInstance3D.new()
		lit.mesh = patch
		lit.material_override = floor_light
		lit.position = Vector3(foot.x, 0.05, foot.z)
		lit.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(lit)
		_add_dust(top, drop)


# A few motes inside one beam; _dust_count keeps the same layout on every run
func _add_dust(top: Vector3, drop: Vector3) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(top)
	var quad := QuadMesh.new()
	quad.size = Vector2(0.06, 0.06)
	var mat := ShaderMaterial.new()
	mat.shader = load("res://assets/shaders/fake_dust.gdshader")
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = quad
	mm.instance_count = DUST_PER_BEAM
	for i in DUST_PER_BEAM:
		var along := rng.randf_range(0.25, 0.98)
		var angle := rng.randf() * TAU
		var out := sqrt(rng.randf())
		var at := top - drop * along + Vector3(cos(angle) * out * 4.0, 0.0, sin(angle) * out * 5.5)
		mm.set_instance_transform(i, Transform3D(Basis.IDENTITY, at))
	var motes := MultiMeshInstance3D.new()
	motes.multimesh = mm
	motes.material_override = mat
	motes.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(motes)
	_dust.append(motes)


func _add_cheap_effects() -> void:
	# Hangar is 100% sealed indoors (no fake diagonal outdoor sunbeam fog cutting across the rocket!)
	var patch := PlaneMesh.new()
	patch.size = Vector2(9.0, 9.0)
	var dark := ShaderMaterial.new()
	dark.shader = load("res://assets/shaders/fake_contact_shadow.gdshader")
	contact_shadow = MeshInstance3D.new()
	contact_shadow.mesh = patch
	contact_shadow.material_override = dark
	contact_shadow.position = Vector3(0.0, 0.07, 0.0)
	contact_shadow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(contact_shadow)


# Nothing moves while the player is only looking, so draw less often and let the laptop cool
func _input(_event: InputEvent) -> void:
	_idle_time = 0.0
	Engine.max_fps = 0


func _process(delta: float) -> void:
	_idle_time += delta
	if _idle_time > 4.0 and Engine.max_fps != IDLE_FPS:
		Engine.max_fps = IDLE_FPS


func _exit_tree() -> void:
	Engine.max_fps = 0


# Real shadows and the side bounce lights are kept for the stronger presets
func _apply_cheap_lighting(preset: int) -> void:
	var rich := preset >= 2
	sun_light.shadow_enabled = rich
	contact_shadow.visible = not rich
	for motes in _dust:
		motes.visible = preset >= 1  # Low preset skips the dust
	for lamp in _bounce_lights:
		lamp.visible = rich
	env_res.ambient_light_energy = 0.58 if rich else 0.72
	env_res.adjustment_enabled = true  # a touch of punch, nearly free
	env_res.adjustment_contrast = 1.06
	env_res.adjustment_saturation = 1.08


# ---------------------------------------------------------------------------
# Phase 9: Real-Time Graphics Quality Presets (Low / Medium / High / Ultra)
# ---------------------------------------------------------------------------

func apply_quality_preset(preset: QualityPreset) -> void:
	current_quality = preset
	if env_res == null:
		return

	var vp := get_viewport()
	GameState.apply_render_scale(vp, int(preset))
	_apply_cheap_lighting(int(preset))
	if mood:
		mood.dim(self)
	match preset:
		QualityPreset.LOW:
			env_res.ssao_enabled = false
			env_res.ssil_enabled = false
			env_res.ssr_enabled = false
			env_res.volumetric_fog_enabled = false
			env_res.glow_enabled = false
			RenderingServer.directional_shadow_atlas_set_size(1024, true)
			if secondary_props_root != null:
				secondary_props_root.visible = false
			if portal_probe != null:
				portal_probe.visible = false

		QualityPreset.MEDIUM:
			env_res.ssao_enabled = false
			env_res.ssil_enabled = false
			env_res.ssr_enabled = false
			env_res.volumetric_fog_enabled = false
			env_res.glow_enabled = true
			env_res.glow_intensity = 0.24
			RenderingServer.directional_shadow_atlas_set_size(2048, true)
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
			env_res.ssr_fade_in = 0.12
			env_res.ssr_fade_out = 2.0
			env_res.volumetric_fog_enabled = false
			env_res.glow_enabled = true
			env_res.glow_hdr_threshold = 1.15
			env_res.glow_intensity = 0.36
			env_res.glow_bloom = 0.05
			RenderingServer.directional_shadow_atlas_set_size(4096, true)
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
			if secondary_props_root != null:
				secondary_props_root.visible = true
			if portal_probe != null:
				portal_probe.visible = true


func cycle_quality() -> String:
	var nxt := ((int(current_quality) + 1) % 4) as QualityPreset
	apply_quality_preset(nxt)
	GameState.set_quality(int(nxt))
	return QUALITY_NAMES[int(current_quality)]
