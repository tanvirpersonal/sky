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
const SUN_DIR := Vector3(0.58, 0.74, 0.34)  # normalized vector pointing toward East-Front high clerestory sun!
const SKYLIGHT_Y := 33.4
const DUST_PER_BEAM := 75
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
	# Shared 2K CC0 aerospace metal ORM/Normal textures already in VRAM — zero extra memory cost!
	var ti_orm := _load_tex_safe("res://assets/textures/capsules/T_Cap_Titanium_2K_ORM.png")
	var ti_nrm := _load_tex_safe("res://assets/textures/capsules/T_Cap_Titanium_2K_Normal.png")
	var imp_r := ti_orm if ti_orm != null else _load_tex_safe("res://assets/textures/T_MetalImperfection_Roughness.png")
	var imp_n := ti_nrm if ti_nrm != null else _load_tex_safe("res://assets/textures/T_MetalImperfection_Normal.png")
	var alu_n := _load_tex_safe("res://assets/textures/T_BrushedMetal_Normal.png")
	var alu_r := _load_tex_safe("res://assets/textures/T_BrushedMetal_Roughness.png")
	var grt_n := _load_tex_safe("res://assets/textures/T_Grating_Normal.png")
	var hull_n := ti_nrm if ti_nrm != null else _load_tex_safe("res://assets/textures/T_AeroHull_Normal.png")
	var conc_ai := _load_tex_safe("res://assets/textures/T_ConcreteDetail_AI.png")
	if conc_ai == null:
		conc_ai = _load_tex_safe("res://assets/textures/T_HangarFloor_Albedo.png")
	var conc_scorch := _load_tex_safe("res://assets/textures/T_Concrete_Scorched.png")
	if conc_scorch == null:
		conc_scorch = conc_ai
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

	# 8. True 3x Saturn-V Megascale 48m x 54m x 34m Photorealistic 2K PBR Wall & Epoxy Deck!
	var sh_mwall := load("res://assets/shaders/hangar_mega_wall.gdshader") as Shader
	var m_mwall := ShaderMaterial.new()
	m_mwall.shader = sh_mwall
	m_mwall.set_shader_parameter("bay_width_m", 6.0)
	m_mwall.set_shader_parameter("is_sun_wall", 0.0)
	m_mwall.set_shader_parameter("orm_tex", imp_r)
	m_mwall.set_shader_parameter("normal_tex", hull_n)
	_shader_mats["MH_MegaWall"] = m_mwall

	var m_msunwall := ShaderMaterial.new()
	m_msunwall.shader = sh_mwall
	m_msunwall.set_shader_parameter("bay_width_m", 6.0)
	m_msunwall.set_shader_parameter("is_sun_wall", 1.0)
	m_msunwall.set_shader_parameter("orm_tex", imp_r)
	m_msunwall.set_shader_parameter("normal_tex", hull_n)
	_shader_mats["MH_MegaSunWall"] = m_msunwall

	var sh_mfloor := load("res://assets/shaders/hangar_mega_floor.gdshader") as Shader
	var m_mfloor := ShaderMaterial.new()
	m_mfloor.shader = sh_mfloor
	m_mfloor.set_shader_parameter("hole_radius", 2.45)
	m_mfloor.set_shader_parameter("slab_size_m", 0.80)
	m_mfloor.set_shader_parameter("detail_albedo", conc_ai)
	m_mfloor.set_shader_parameter("scorch_albedo", conc_scorch)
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
		sky_mat.energy_multiplier = 0.56
		var sky_res := Sky.new()
		sky_res.sky_material = sky_mat
		sky_res.radiance_size = Sky.RADIANCE_SIZE_256
		env_res.sky = sky_res
		env_res.sky_rotation = Vector3(0.0, deg_to_rad(36.0), 0.0)
		env_res.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
		env_res.ambient_light_sky_contribution = 0.45
		env_res.ambient_light_color = Color(0.14, 0.22, 0.34)
		env_res.ambient_light_energy = 0.22
		env_res.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	else:
		env_res.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
		env_res.ambient_light_color = Color(0.14, 0.22, 0.34)
		env_res.ambient_light_energy = 0.24
		env_res.reflected_light_source = Environment.REFLECTION_SOURCE_BG

	# ACES Filmic Tonemapping — blazing realistic golden sunlight highlights + deep atmospheric shaded bays!
	env_res.tonemap_mode = Environment.TONE_MAPPER_ACES
	env_res.tonemap_exposure = 1.04
	env_res.tonemap_white = 7.0

	# Depth-based cinematic indoor haze (0% fog on rocket 0..14m, moody dark depth toward outer walls!)
	env_res.fog_enabled = true
	env_res.fog_mode = Environment.FOG_MODE_DEPTH
	env_res.fog_depth_begin = 14.0
	env_res.fog_depth_end = 78.0
	env_res.fog_depth_curve = 1.25
	env_res.fog_density = 0.56
	env_res.fog_light_color = Color(0.018, 0.030, 0.046)
	env_res.fog_sky_affect = 0.0

	world_env.environment = env_res
	add_child(world_env)

	# REAL PHYSICAL GOLDEN MORNING SUNLIGHT pouring diagonally from East (+X) High Clerestory Windows!
	sun_light = DirectionalLight3D.new()
	sun_light.name = "ClerestorySunlight"
	sun_light.light_color = Color(1.0, 0.90, 0.74)
	sun_light.light_energy = 2.85
	sun_light.shadow_enabled = true
	sun_light.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
	sun_light.directional_shadow_split_1 = 0.32
	sun_light.shadow_bias = 0.025
	sun_light.shadow_normal_bias = 1.10
	sun_light.shadow_blur = 2.0
	sun_light.directional_shadow_max_distance = 62.0
	sun_light.look_at_from_position(SUN_DIR.normalized() * 36.0, Vector3.ZERO, Vector3.UP)
	add_child(sun_light)

	# Focused, Physically Motivated Interior Lights ONLY (keeping non-sunlit corners moodily DARK!)
	interior_lights_root = Node3D.new()
	interior_lights_root.name = "InteriorLightingRig"
	add_child(interior_lights_root)

	# Warm sunlit concrete bounce-fill beneath & front-right of rocket
	_add_omni(Vector3(  3.5,  3.8,   3.5), Color(1.00, 0.86, 0.64), 1.25, 22.0)
	# Soft cool sky-shadow fill on shaded West side of rocket so parts remain cleanly editable while keeping rich contrast!
	_add_omni(Vector3( -7.0,  7.5,   7.5), Color(0.54, 0.70, 0.92), 0.78, 22.0)
	# Focused Overhead High-Bay Downward Spotlight strictly on central rocket assembly core
	_add_spot(Vector3(  2.5, 29.5,   2.5), Vector3(0.0, 6.0, 0.0), Color(1.0, 0.94, 0.82), 5.2, 48.0, 32.0)
	# Subtle localized fixture pools on sunlit East side & cyan Rear Control Gallery (West corners stay DARK!)
	_bounce_lights.append(_add_omni(Vector3( 12.5,  8.0,   2.0), Color(1.00, 0.86, 0.60), 1.30, 22.0))
	_bounce_lights.append(_add_omni(Vector3( 12.0, 19.0,   1.5), Color(1.00, 0.88, 0.66), 1.40, 24.0))
	_bounce_lights.append(_add_omni(Vector3(  0.0,  9.5,  21.5), Color(0.20, 0.68, 0.96), 2.00, 24.0))
	portal_probe = null


func _setup_reflection_probe() -> void:
	interior_probe = ReflectionProbe.new()
	interior_probe.name = "HighBayReflectionProbe"
	interior_probe.update_mode = ReflectionProbe.UPDATE_ONCE
	interior_probe.box_projection = true
	interior_probe.size = Vector3(52.0, 38.0, 58.0)
	interior_probe.position = Vector3(0.0, 17.5, 0.0)
	interior_probe.intensity = 1.05
	interior_probe.max_distance = 72.0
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
	# TRUE 3x SATURN-V MEGASCALE 48m W x 54m D x 34m H AEROSPACE HIGH-BAY 01!
	# - Tight R_in=3.85m 11-story curved work platforms hug right around the rocket!
	# - 0.34m white-suited cleanroom engineers, 0.40m yellow tow tugs & 0.80m concrete slabs
	#   make EVERY rocket feel 2.5x-3x MORE COLOSSAL like a real 110m Saturn V / Artemis SLS!
	# - Zero camera wall clipping even at 26m max zoom!
	# =========================================================================

	# 1. TIGHT SATURN-V R=2.48m RECESSED FLAME-TRENCH PEDESTAL & 48m x 54m EPOXY CONCRETE DECK!
	_spawn_module(floor_grp, "mega/mega_integration_pedestal.glb", Vector3.ZERO)
	var mega_deck := MeshInstance3D.new()
	var deck_pm := PlaneMesh.new()
	deck_pm.size = Vector2(49.0, 55.0)
	mega_deck.mesh = deck_pm
	mega_deck.position = Vector3(0.0, 0.0, 0.0)
	mega_deck.material_override = _shader_mats["MH_MegaFloor"]
	floor_grp.add_child(mega_deck)

	# 2. LIGHTWEIGHT 8-TRIANGLE SEALED PERIMETER SHELL (East +X wall has sunlit frosted clerestory windows!)
	for sx in [-1.0, 1.0]:
		var sw := MeshInstance3D.new()
		var qm := QuadMesh.new()
		qm.size = Vector2(55.0, 35.0)
		sw.mesh = qm
		sw.position = Vector3(sx * 24.0, 17.0, 0.0)
		sw.rotation_degrees = Vector3(0.0, 90.0 if sx < 0.0 else -90.0, 0.0)
		sw.material_override = _shader_mats["MH_MegaSunWall"] if sx > 0.0 else _shader_mats["MH_MegaWall"]
		struct_grp.add_child(sw)

	var front_wall := MeshInstance3D.new()
	var fqm := QuadMesh.new()
	fqm.size = Vector2(49.0, 35.0)
	front_wall.mesh = fqm
	front_wall.position = Vector3(0.0, 17.0, -27.0)
	front_wall.material_override = _shader_mats["MH_MegaWall"]
	struct_grp.add_child(front_wall)

	var rear_wall := MeshInstance3D.new()
	var rqm := QuadMesh.new()
	rqm.size = Vector2(49.0, 35.0)
	rear_wall.mesh = rqm
	rear_wall.position = Vector3(0.0, 17.0, 27.0)
	rear_wall.rotation_degrees = Vector3(0.0, 180.0, 0.0)
	rear_wall.material_override = _shader_mats["MH_MegaWall"]
	struct_grp.add_child(rear_wall)

	var roof_cap := MeshInstance3D.new()
	var rbox := BoxMesh.new()
	rbox.size = Vector3(50.0, 1.0, 56.0)
	roof_cap.mesh = rbox
	roof_cap.position = Vector3(0.0, 34.2, 0.0)
	roof_cap.material_override = _shader_mats["MH_DarkForgedSteel"]
	struct_grp.add_child(roof_cap)

	# 3. 16 MONUMENTAL 33m VERTICAL STEEL SUPER-COLUMNS (X=+-23.0m) & 7 CATHEDRAL 46.5m ROOF TRUSSES (Y=30.2m)!
	for cz in [-21.0, -15.0, -9.0, -3.0, 3.0, 9.0, 15.0, 21.0]:
		_spawn_module(struct_grp, "mega/mega_super_column.glb", Vector3(-23.0, 0.0, cz), Vector3(0.0, 0.0, 0.0))
		_spawn_module(struct_grp, "mega/mega_super_column.glb", Vector3( 23.0, 0.0, cz), Vector3(0.0, 180.0, 0.0))
	for tz in [-18.0, -12.0, -6.0, 0.0, 6.0, 12.0, 18.0]:
		_spawn_module(struct_grp, "mega/mega_roof_truss.glb", Vector3(0.0, 30.2, tz), Vector3.ZERO)

	# 4. 11 TIGHT-HUGGING STORIES OF RETRACTABLE SATURN-V CURVED WORK PLATFORMS (R_in=3.85m, 0.21m rails + 0.34m engineers!)
	var plat_tiers := [
		[ 2.0, 1.10],
		[ 4.0, 1.06],
		[ 6.0, 1.03],
		[ 8.0, 1.00],
		[10.0, 1.00],
		[12.0, 1.00],
		[14.2, 1.00],
		[16.5, 1.00],
		[19.0, 1.00],
		[21.6, 1.00],
		[24.4, 1.00],
	]
	for pt in plat_tiers:
		var py: float = pt[0]
		var ps: float = pt[1]
		_spawn_module(plat_grp, "mega/mega_curved_work_platform.glb", Vector3(0.0, py, 0.0), Vector3(0.0, 0.0, 0.0), Vector3(ps, 1.0, ps))
		_spawn_module(plat_grp, "mega/mega_curved_work_platform.glb", Vector3(0.0, py, 0.0), Vector3(0.0, 180.0, 0.0), Vector3(ps, 1.0, ps))

	# 5. TWIN 325-TON & 175-TON DOUBLE-GIRDER YELLOW OVERHEAD BRIDGE CRANES (Y = 26.8m -> hook looms right above nosecone!)
	_spawn_module(crane_grp, "mega/mega_hero_bridge_crane.glb", Vector3(0.0, 26.8, -2.5), Vector3.ZERO)
	_spawn_module(crane_grp, "mega/mega_hero_bridge_crane.glb", Vector3(0.0, 26.8, 14.5), Vector3(0.0, 180.0, 0.0))

	# 6. SEALED 29m NASA INVERTED-T LAUNCH PORTAL (20 leaves + 0.38m human man-doors!) & 8-STORY CONTROL GALLERY!
	_spawn_module(door_grp, "mega/mega_highbay_blast_door.glb", Vector3(0.0, 0.0, -26.4), Vector3.ZERO)
	_spawn_module(door_grp, "mega/mega_control_gallery.glb", Vector3(0.0, 0.0, 26.5), Vector3.ZERO)

	# 7. TRUE 1:5.15 MICRO-HUMAN AEROSPACE GSE (0.34m Engineers, 0.40m Tow Tugs, 1.28m Rolling Stairs!)
	for sx in [-1.0, 1.0]:
		# Compact White LOX/LH2 Cryo Vessels along outer bay
		_spawn_module(secondary_props_root, "mega/mega_gse_cryo_tank.glb", Vector3(sx * 15.2, 0.0, -11.5), Vector3(0.0, 90.0 if sx < 0.0 else -90.0, 0.0))
		_spawn_module(secondary_props_root, "mega/mega_gse_cryo_tank.glb", Vector3(sx * 15.2, 0.0,   7.5), Vector3(0.0, 90.0 if sx < 0.0 else -90.0, 0.0))
		# Tiny 1.28m 3-Deck Rolling Maintenance Stair Towers w/ Engineer on top beside the rocket apron!
		_spawn_module(secondary_props_root, "mega/mega_gse_cradle.glb", Vector3(sx * 6.8, 0.0, -5.4), Vector3(0.0, 24.0 * sx, 0.0))
		_spawn_module(secondary_props_root, "mega/mega_gse_cradle.glb", Vector3(sx * 7.4, 0.0,  5.2), Vector3(0.0, -156.0 * sx, 0.0))
		# Tiny 0.40m Yellow Tow Tractors, Red Tool Chests, Blue N2 Bottles, Telemetry Carts & pairs of 0.34m Engineers!
		_spawn_module(secondary_props_root, "mega/mega_gse_console.glb", Vector3(sx * 4.6, 0.0, -2.8), Vector3(0.0, -68.0 * sx, 0.0))
		_spawn_module(secondary_props_root, "mega/mega_gse_console.glb", Vector3(sx * 5.0, 0.0,  3.6), Vector3(0.0, -112.0 * sx, 0.0))
		# True 1:5.15 Yellow Scissor Lifts (0.20x scale = 0.68m tall — dwarfed by rocket engine nozzle!)
		_spawn_module(secondary_props_root, "props/mod_scissor_lift.glb", Vector3(sx * 4.3, 0.0, -6.2), Vector3(0.0, 28.0 * sx, 0.0), Vector3(0.20, 0.20, 0.20))
		_spawn_module(secondary_props_root, "props/mod_scissor_lift.glb", Vector3(sx * 4.8, 0.0,  1.4), Vector3(0.0, -145.0 * sx, 0.0), Vector3(0.20, 0.20, 0.20))


# ---------------------------------------------------------------------------
# Performance: the hangar never moves, so weld it into one mesh per material
# (hundreds of draw calls become a few dozen) and keep it out of the shadow pass.
# Only the rocket casts shadows; the closed roof would otherwise black out the bay.
# ---------------------------------------------------------------------------

func _bake_static_geometry() -> void:
	for group in get_children():
		if group is Node3D and String(group.name).ends_with("Group"):
			# Platforms & Bridge Cranes cast REAL directional sunlight shadows across floor & walls at ultra-low GPU cost!
			# Outer walls, roof & small props stay shadow-OFF so clerestory sunlight streams cleanly at 60 FPS!
			var cast_sh := String(group.name) in ["PlatformsGroup", "CranesGroup"]
			_weld_group(group, cast_sh)

func _weld_group(group: Node3D, cast_shadows: bool = false) -> void:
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
		welded.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if cast_shadows else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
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

# Dramatic Angled Sunlight Shafts pouring from East (+X) High Clerestory Windows down onto rocket & floor!
func _add_sunlight() -> void:
	var beam := ShaderMaterial.new()
	beam.shader = load("res://assets/shaders/fake_sun_beam.gdshader")
	beam.set_shader_parameter("strength", 0.068)
	var cone := CylinderMesh.new()
	cone.top_radius = 1.0
	cone.bottom_radius = 1.42
	cone.height = 1.0
	cone.radial_segments = 20
	cone.rings = 1
	cone.cap_top = false
	cone.cap_bottom = false

	var floor_light := ShaderMaterial.new()
	floor_light.shader = load("res://assets/shaders/fake_sun_patch.gdshader")
	floor_light.set_shader_parameter("strength", 0.21)
	var patch := PlaneMesh.new()
	patch.size = Vector2(8.5, 6.8)

	var sdir := SUN_DIR.normalized()
	# 3 hero clerestory window bays on East (+X = 23.6m, Y = 23.5m) pouring diagonally right across rocket & central deck!
	for wz in [4.0, 11.5, 18.5]:
		var top := Vector3(23.6, 23.5, wz)
		var drop := sdir * (top.y / sdir.y)
		var foot := top - drop
		var shaft := MeshInstance3D.new()
		shaft.mesh = cone
		shaft.material_override = beam
		shaft.transform = Transform3D(Basis(Vector3(2.3, 0, 0), drop, Vector3(0, 0, 2.8)), (top + foot) * 0.5)
		shaft.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(shaft)

		var lit := MeshInstance3D.new()
		lit.mesh = patch
		lit.material_override = floor_light
		lit.position = Vector3(foot.x, 0.020, foot.z)
		lit.rotation.y = atan2(sdir.x, sdir.z)
		lit.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(lit)
		_add_dust(top, drop)


# A few motes inside one beam; _dust_count keeps the same layout on every run
func _add_dust(top: Vector3, drop: Vector3) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(top)
	var quad := QuadMesh.new()
	quad.size = Vector2(0.055, 0.055)
	var mat := ShaderMaterial.new()
	mat.shader = load("res://assets/shaders/fake_dust.gdshader")
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = quad
	mm.instance_count = DUST_PER_BEAM
	for i in DUST_PER_BEAM:
		var along := rng.randf_range(0.18, 0.96)
		var angle := rng.randf() * TAU
		var out := sqrt(rng.randf())
		var at := top - drop * along + Vector3(cos(angle) * out * 3.6, 0.0, sin(angle) * out * 4.0)
		mm.set_instance_transform(i, Transform3D(Basis.IDENTITY, at))
	var motes := MultiMeshInstance3D.new()
	motes.multimesh = mm
	motes.material_override = mat
	motes.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(motes)
	_dust.append(motes)


func _add_cheap_effects() -> void:
	# Authentic diagonal clerestory sunlight shafts + twinkling sunlit dust + contact shadow fallback for Low preset!
	_add_sunlight()
	# Contact shadow fallback for Low preset sits strictly on central R=0.62m hub
	var patch := PlaneMesh.new()
	patch.size = Vector2(1.25, 1.25)
	var dark := ShaderMaterial.new()
	dark.shader = load("res://assets/shaders/fake_contact_shadow.gdshader")
	contact_shadow = MeshInstance3D.new()
	contact_shadow.mesh = patch
	contact_shadow.material_override = dark
	contact_shadow.position = Vector3(0.0, 0.022, 0.0)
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
	var rich := preset >= 1  # Enable real sunlight shadows on Medium, High & Ultra!
	sun_light.shadow_enabled = rich
	contact_shadow.visible = not rich
	for motes in _dust:
		motes.visible = preset >= 1
	for lamp in _bounce_lights:
		lamp.visible = preset >= 2
	env_res.ambient_light_energy = 0.22 if rich else 0.36
	env_res.adjustment_enabled = true
	env_res.adjustment_contrast = 1.12
	env_res.adjustment_saturation = 1.07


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
			env_res.ssao_intensity = 1.75
			env_res.ssil_enabled = false
			env_res.ssr_enabled = false
			env_res.volumetric_fog_enabled = false
			env_res.glow_enabled = true
			env_res.glow_hdr_threshold = 1.25
			env_res.glow_intensity = 0.40
			env_res.glow_bloom = 0.08
			RenderingServer.directional_shadow_atlas_set_size(2048, true)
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
