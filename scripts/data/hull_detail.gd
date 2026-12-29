class_name HullDetail
# Swaps the flat paint of a rocket part for the detailed hull shader, keeping its colour.
# Call after paint variants. Materials are shared, so each look is built only once.

# material name -> [panels, ribs]
const LOOKS := {
	"M_WhiteHull": [1.0, 0.0], "M_OffWhite": [0.6, 1.0], "M_AeroOrange": [0.8, 0.35],
	"M_OrangeFoam": [0.5, 0.6], "M_CryoOrange": [0.8, 0.35], "M_AeroRed": [0.8, 0.0],
	"M_Charcoal": [0.7, 0.5], "M_DarkMetal": [0.6, 0.0], "M_Steel": [0.45, 0.0],
	"M_Nozzle": [0.0, 1.0], "M_NozzleExt": [0.0, 0.8], "M_Copper": [0.0, 0.7],
}
# engine bells must shine: material name -> [metallic, roughness]
const SHINE := {"M_Nozzle": [0.9, 0.28], "M_NozzleExt": [0.85, 0.32], "M_Copper": [0.95, 0.25]}
# All parts are now sculpted in Blender 5.3 with native 2K PBR geometry!
const DRESSED: Array[String] = []
const RINGED: Array[String] = []

# materials that are simply a picture: name -> [file, tiles per metre, metallic, roughness]
const PAINTED := {
	"M_SolarCell": ["res://assets/textures/T_SolarCell_Albedo.png", 0.9, 0.35, 0.3],
	"M_SolarBlue": ["res://assets/textures/T_SolarCell_Albedo.png", 0.6, 0.35, 0.3],
	"M_GoldFoil": ["res://assets/textures/T_GoldFoil_Albedo.png", 1.1, 0.75, 0.34],
	"gold_foil": ["res://assets/textures/T_GoldFoil_Albedo.png", 1.1, 0.75, 0.34],
}
const HULL_PICTURE := "res://assets/textures/T_Hull_Albedo.png"

static var _shader: Shader
static var _cache := {}
static var _greebles := {}


static func apply(root: Node) -> void:
	if root is MeshInstance3D and (root as MeshInstance3D).mesh != null:
		var mi := root as MeshInstance3D
		for i in mi.mesh.get_surface_count():
			var source := mi.mesh.surface_get_material(i)
			var paint := mi.get_active_material(i) as BaseMaterial3D
			var look := ""
			if paint != null and PAINTED.has(paint.resource_name):
				look = paint.resource_name
			elif source != null and PAINTED.has(source.resource_name):
				look = source.resource_name
			if look != "":
				mi.set_surface_override_material(i, _picture(look))
			elif source != null and paint != null and LOOKS.has(source.resource_name):
				mi.set_surface_override_material(i, _material(paint, source.resource_name))
			elif source != null and source.resource_name.begins_with("M_Cap_"):
				mi.set_surface_override_material(i, _capsule_pbr(source, paint))
	for child in root.get_children():
		apply(child)


static func _bind_shared_2k_set(mat: StandardMaterial3D, prefix: String, normal_scale: float = 0.92, uv_scale: float = 1.0) -> void:
	var base := "res://assets/textures/capsules/" + prefix
	var t_alb := load(base + "_Albedo.png") as Texture2D
	var t_nrm := load(base + "_Normal.png") as Texture2D
	var t_orm := load(base + "_ORM.png") as Texture2D
	if t_alb != null:
		mat.albedo_texture = t_alb
	if t_nrm != null:
		mat.normal_enabled = true
		mat.normal_texture = t_nrm
		mat.normal_scale = normal_scale
	if t_orm != null:
		mat.ao_enabled = true
		mat.ao_texture = t_orm
		mat.ao_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_RED
		mat.ao_light_affect = 0.45
		mat.roughness_texture = t_orm
		mat.roughness_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_GREEN
		mat.metallic_texture = t_orm
		mat.metallic_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_BLUE
	if absf(uv_scale - 1.0) > 0.001:
		mat.uv1_scale = Vector3(uv_scale, uv_scale, 1.0)


static func _capsule_pbr(source: Material, paint: BaseMaterial3D) -> Material:
	if not (source is StandardMaterial3D):
		return paint if paint != null else source
	var active: BaseMaterial3D = paint if paint != null else (source as BaseMaterial3D)
	var sname := source.resource_name
	var is_variant := (active != source and active is StandardMaterial3D)
	var v_key := active.resource_name if is_variant else "factory"
	var key := "cap/%s/%s" % [sname, v_key]
	if _cache.has(key):
		return _cache[key]

	var mat := StandardMaterial3D.new()
	mat.resource_name = sname
	mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC

	if sname.begins_with("M_Cap_Hull_Paint_Ti"):
		_bind_shared_2k_set(mat, "T_Cap_Titanium_2K", 0.86)
		mat.albedo_color = active.albedo_color if is_variant else Color(0.94, 0.96, 0.99)
		mat.metallic = 1.0
		mat.roughness = 0.80
		mat.metallic_specular = 0.92
		mat.anisotropy_enabled = true
		mat.anisotropy = 0.58
		mat.clearcoat_enabled = true
		mat.clearcoat = 0.24
		mat.clearcoat_roughness = 0.14
	elif sname.begins_with("M_Cap_Tank_Cryo"):
		if is_variant and v_key == "gold_foil":
			_bind_shared_2k_set(mat, "T_Cap_GoldMLI_2K", 1.38)
			mat.albedo_color = Color(1.0, 1.0, 1.0)
			mat.metallic = 1.0
			mat.roughness = 0.82
			mat.metallic_specular = 0.96
		elif is_variant and v_key == "titanium":
			_bind_shared_2k_set(mat, "T_Cap_Titanium_2K", 0.88)
			mat.albedo_color = Color(0.92, 0.95, 0.99)
			mat.metallic = 1.0
			mat.roughness = 0.78
			mat.metallic_specular = 0.92
			mat.anisotropy_enabled = true
			mat.anisotropy = 0.58
			mat.clearcoat_enabled = true
			mat.clearcoat = 0.24
			mat.clearcoat_roughness = 0.14
		elif is_variant and v_key != "cryo_orange":
			# Repainting an orange cryo tank into Aero White or Carbon swaps cleanly to glossy aerospace lacquer!
			_bind_shared_2k_set(mat, "T_Cap_HullWhite_2K", 0.92)
			mat.albedo_color = active.albedo_color
			mat.metallic = maxf(active.metallic, 0.04)
			mat.metallic_texture = null
			mat.roughness = 0.84
			mat.metallic_specular = 0.74
			mat.clearcoat_enabled = true
			mat.clearcoat = 0.86
			mat.clearcoat_roughness = 0.075
		else:
			# Factory or Cryo Orange: authentic NASA SLS burnt-amber spray-on cryogenic SOFI foam!
			_bind_shared_2k_set(mat, "T_Tank_CryoFoam_2K", 1.08)
			mat.albedo_color = Color(1.0, 1.0, 1.0)
			mat.metallic = 1.0
			mat.roughness = 0.94
			mat.metallic_specular = 0.42
			mat.clearcoat_enabled = true
			mat.clearcoat = 0.06
			mat.clearcoat_roughness = 0.42
	elif sname.begins_with("M_Cap_Hull_Paint"):
		if is_variant and v_key == "cryo_orange":
			_bind_shared_2k_set(mat, "T_Tank_CryoFoam_2K", 1.08)
			mat.albedo_color = Color(1.0, 1.0, 1.0)
			mat.metallic = 1.0
			mat.roughness = 0.94
			mat.metallic_specular = 0.42
			mat.clearcoat_enabled = true
			mat.clearcoat = 0.06
			mat.clearcoat_roughness = 0.42
		elif is_variant and v_key == "gold_foil":
			_bind_shared_2k_set(mat, "T_Cap_GoldMLI_2K", 1.38)
			mat.albedo_color = Color(1.0, 1.0, 1.0)
			mat.metallic = 1.0
			mat.roughness = 0.82
			mat.metallic_specular = 0.96
		elif is_variant and v_key == "titanium":
			_bind_shared_2k_set(mat, "T_Cap_Titanium_2K", 0.88)
			mat.albedo_color = Color(0.92, 0.95, 0.99)
			mat.metallic = 1.0
			mat.roughness = 0.78
			mat.metallic_specular = 0.92
			mat.anisotropy_enabled = true
			mat.anisotropy = 0.58
			mat.clearcoat_enabled = true
			mat.clearcoat = 0.24
			mat.clearcoat_roughness = 0.14
		else:
			_bind_shared_2k_set(mat, "T_Cap_HullWhite_2K", 0.92)
			mat.albedo_color = active.albedo_color if is_variant else Color(1.0, 1.0, 1.0)
			mat.metallic = maxf(active.metallic, 0.04) if is_variant else 1.0
			if is_variant:
				mat.metallic_texture = null
			mat.roughness = 0.84
			mat.metallic_specular = 0.74
			mat.clearcoat_enabled = true
			mat.clearcoat = 0.86
			mat.clearcoat_roughness = 0.075
	elif sname.begins_with("M_Cap_Dark_NozzleNiobium"):
		_bind_shared_2k_set(mat, "T_Eng_NozzleBell_2K", 1.18)
		mat.albedo_color = Color(0.76, 0.80, 0.88)
		mat.metallic = 1.0
		mat.roughness = 0.84
		mat.metallic_specular = 0.92
		mat.anisotropy_enabled = true
		mat.anisotropy = 0.58
		mat.clearcoat_enabled = true
		mat.clearcoat = 0.22
		mat.clearcoat_roughness = 0.16
	elif sname.begins_with("M_Cap_Dark_Nozzle"):
		_bind_shared_2k_set(mat, "T_Eng_NozzleBell_2K", 1.18)
		mat.albedo_color = Color(1.0, 1.0, 1.0)
		mat.metallic = 1.0
		mat.roughness = 0.86
		mat.metallic_specular = 0.94
		mat.anisotropy_enabled = true
		mat.anisotropy = 0.62
		mat.clearcoat_enabled = true
		mat.clearcoat = 0.22
		mat.clearcoat_roughness = 0.15
	elif sname.begins_with("M_Cap_Dark_Copper"):
		_bind_shared_2k_set(mat, "T_Eng_CopperCoil_2K", 1.08)
		mat.albedo_color = Color(1.0, 1.0, 1.0)
		mat.metallic = 1.0
		mat.roughness = 0.82
		mat.metallic_specular = 0.95
		mat.anisotropy_enabled = true
		mat.anisotropy = 0.56
		mat.clearcoat_enabled = true
		mat.clearcoat = 0.30
		mat.clearcoat_roughness = 0.12
	elif sname.begins_with("M_Cap_Dark_TitaniumTrim"):
		_bind_shared_2k_set(mat, "T_Cap_Titanium_2K", 0.92)
		mat.albedo_color = Color(0.38, 0.42, 0.48)
		mat.metallic = 1.0
		mat.roughness = 0.88
		mat.metallic_specular = 0.90
		mat.anisotropy_enabled = true
		mat.anisotropy = 0.52
	elif sname.begins_with("M_Cap_Dark_Titanium"):
		_bind_shared_2k_set(mat, "T_Cap_Titanium_2K", 0.90)
		mat.albedo_color = Color(0.93, 0.96, 0.99)
		mat.metallic = 1.0
		mat.roughness = 0.78
		mat.metallic_specular = 0.92
		mat.anisotropy_enabled = true
		mat.anisotropy = 0.58
		mat.clearcoat_enabled = true
		mat.clearcoat = 0.22
		mat.clearcoat_roughness = 0.14
	elif sname.begins_with("M_Cap_Dark_Bronze"):
		_bind_shared_2k_set(mat, "T_Cap_Titanium_2K", 0.74)
		mat.albedo_color = Color(0.98, 0.74, 0.28)
		mat.metallic = 1.0
		mat.roughness = 0.72
		mat.metallic_specular = 0.95
		mat.anisotropy_enabled = true
		mat.anisotropy = 0.55
		mat.clearcoat_enabled = true
		mat.clearcoat = 0.38
		mat.clearcoat_roughness = 0.09
	elif sname.begins_with("M_Cap_Dark_PyroHazard"):
		_bind_shared_2k_set(mat, "T_Conn_Hazard_2K", 1.15)
		mat.albedo_color = Color(1.0, 1.0, 1.0)
		mat.metallic = 1.0
		mat.roughness = 0.88
		mat.metallic_specular = 0.84
		mat.clearcoat_enabled = true
		mat.clearcoat = 0.24
		mat.clearcoat_roughness = 0.16
	elif sname.begins_with("M_Cap_Dark_PICA"):
		_bind_shared_2k_set(mat, "T_HeatShield_PICA_2K", 1.28)
		mat.albedo_color = Color(1.42, 1.36, 1.26)
		mat.metallic = 1.0
		mat.roughness = 0.86
		mat.metallic_specular = 0.56
		mat.clearcoat_enabled = true
		mat.clearcoat = 0.14
		mat.clearcoat_roughness = 0.30
	elif sname.begins_with("M_Cap_Dark_Ablator"):
		_bind_shared_2k_set(mat, "T_Cap_DarkTPS_2K", 1.15, 2.6)
		mat.albedo_color = Color(0.54, 0.44, 0.36)
		mat.metallic = 1.0
		mat.roughness = 0.88
		mat.metallic_specular = 0.60
		mat.clearcoat_enabled = true
		mat.clearcoat = 0.22
		mat.clearcoat_roughness = 0.26
	elif sname.begins_with("M_Cap_Dark_TPS"):
		_bind_shared_2k_set(mat, "T_Cap_DarkTPS_2K", 1.18, 2.2)
		mat.albedo_color = Color(1.0, 1.0, 1.0)
		mat.metallic = 1.0
		mat.roughness = 0.78
		mat.metallic_specular = 0.64
		mat.clearcoat_enabled = true
		mat.clearcoat = 0.34
		mat.clearcoat_roughness = 0.20
	elif sname.begins_with("M_Cap_Dark_Composite"):
		_bind_shared_2k_set(mat, "T_Cap_DarkComposite_2K", 0.88, 3.6)
		mat.albedo_color = Color(1.0, 1.0, 1.0)
		mat.metallic = 1.0
		mat.roughness = 0.82
		mat.metallic_specular = 0.66
		mat.clearcoat_enabled = true
		mat.clearcoat = 0.45
		mat.clearcoat_roughness = 0.12
	elif sname.begins_with("M_Cap_Dark_SolarCell"):
		var s_tex := load("res://assets/textures/T_SolarCell_Albedo.png") as Texture2D
		if s_tex != null:
			mat.albedo_texture = s_tex
		mat.uv1_scale = Vector3(2.8, 2.8, 1.0)
		mat.albedo_color = Color(0.92, 0.96, 1.0)
		mat.metallic = 0.48
		mat.roughness = 0.14
		mat.metallic_specular = 0.98
		mat.clearcoat_enabled = true
		mat.clearcoat = 0.96
		mat.clearcoat_roughness = 0.04
	elif sname.begins_with("M_Cap_Dark_GantryRed"):
		_bind_shared_2k_set(mat, "T_Cap_Titanium_2K", 0.72)
		mat.albedo_color = Color(0.62, 0.08, 0.055)
		mat.metallic = 0.24
		mat.metallic_texture = null
		mat.roughness = 0.50
		mat.clearcoat_enabled = true
		mat.clearcoat = 0.48
		mat.clearcoat_roughness = 0.14
	elif sname.begins_with("M_Cap_Dark_GoldMLI"):
		_bind_shared_2k_set(mat, "T_Cap_GoldMLI_2K", 1.38)
		mat.albedo_color = Color(1.0, 1.0, 1.0)
		mat.metallic = 1.0
		mat.roughness = 0.82
		mat.metallic_specular = 0.96
	elif sname.begins_with("M_Cap_Glass_Quartz"):
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		mat.albedo_color = Color(0.28, 0.54, 0.78, 0.16)
		mat.metallic = 0.22
		mat.metallic_specular = 1.0
		mat.roughness = 0.018
		mat.clearcoat_enabled = true
		mat.clearcoat = 1.0
		mat.clearcoat_roughness = 0.010
	elif sname.begins_with("M_Cap_Glass_Window"):
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		mat.albedo_color = Color(0.20, 0.34, 0.46, 0.74)
		mat.metallic = 0.46
		mat.metallic_specular = 1.0
		mat.roughness = 0.02
		mat.clearcoat_enabled = true
		mat.clearcoat = 1.0
		mat.clearcoat_roughness = 0.012
	elif sname.begins_with("M_Cap_Dark_CyanPlasma"):
		mat.albedo_color = Color(0.08, 0.78, 1.0)
		mat.metallic = 0.05
		mat.roughness = 0.14
		mat.emission_enabled = true
		mat.emission = Color(0.14, 0.92, 1.0)
		mat.emission_energy_multiplier = 3.2
	elif sname.begins_with("M_Cap_Dark_VioletPlasma"):
		mat.albedo_color = Color(0.46, 0.16, 1.0)
		mat.metallic = 0.05
		mat.roughness = 0.14
		mat.emission_enabled = true
		mat.emission = Color(0.56, 0.22, 1.0)
		mat.emission_energy_multiplier = 3.6
	else:
		# Solid trim / interior / emissives / handrails keep exact exported PBR & emission settings!
		mat = (source as StandardMaterial3D).duplicate() as StandardMaterial3D
		if sname.begins_with("M_Cap_Dark_YellowHandrail") or sname.begins_with("M_Cap_Dark_SafetyOrange"):
			mat.clearcoat_enabled = true
			mat.clearcoat = 0.62
			mat.clearcoat_roughness = 0.12

	_cache[key] = mat
	return mat


static func get_shroud_hull_material(variant: String = "default", uv_u: float = 2.0, uv_v: float = 1.0, double_sided: bool = true) -> StandardMaterial3D:
	var v_key := variant if variant != "" else "default"
	var key := "shroud_hull/%s/%.2f/%.2f/%s" % [v_key, uv_u, uv_v, str(double_sided)]
	if _cache.has(key):
		return _cache[key]
	var mat := StandardMaterial3D.new()
	mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	if double_sided:
		mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	if v_key == "cryo_orange":
		_bind_shared_2k_set(mat, "T_Tank_CryoFoam_2K", 1.05)
		mat.albedo_color = Color(1.0, 1.0, 1.0)
		mat.metallic = 1.0
		mat.roughness = 0.94
		mat.metallic_specular = 0.42
	elif v_key == "gold_foil":
		_bind_shared_2k_set(mat, "T_Cap_GoldMLI_2K", 1.32)
		mat.albedo_color = Color(1.0, 1.0, 1.0)
		mat.metallic = 1.0
		mat.roughness = 0.82
		mat.metallic_specular = 0.95
	elif v_key == "titanium":
		_bind_shared_2k_set(mat, "T_Cap_Titanium_2K", 0.88)
		mat.albedo_color = Color(0.92, 0.95, 0.99)
		mat.metallic = 1.0
		mat.roughness = 0.78
		mat.metallic_specular = 0.92
		mat.anisotropy_enabled = true
		mat.anisotropy = 0.56
	elif v_key == "stealth_dark":
		_bind_shared_2k_set(mat, "T_Cap_HullWhite_2K", 0.92)
		mat.albedo_color = Color(0.18, 0.20, 0.24)
		mat.metallic = 0.34
		mat.metallic_texture = null
		mat.roughness = 0.82
		mat.clearcoat_enabled = true
		mat.clearcoat = 0.68
		mat.clearcoat_roughness = 0.10
	else:
		_bind_shared_2k_set(mat, "T_Cap_HullWhite_2K", 0.92)
		mat.albedo_color = Color(0.98, 0.99, 1.0)
		mat.metallic = 1.0
		mat.roughness = 0.84
		mat.metallic_specular = 0.74
		mat.clearcoat_enabled = true
		mat.clearcoat = 0.82
		mat.clearcoat_roughness = 0.08
	mat.uv1_scale = Vector3(uv_u, uv_v, 1.0)
	_cache[key] = mat
	return mat


static func get_shroud_metal_material(kind: String = "ti_dark", uv_u: float = 2.0, uv_v: float = 1.0) -> StandardMaterial3D:
	var key := "shroud_metal/%s/%.2f/%.2f" % [kind, uv_u, uv_v]
	if _cache.has(key):
		return _cache[key]
	var mat := StandardMaterial3D.new()
	mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	if kind == "bronze":
		_bind_shared_2k_set(mat, "T_Cap_Titanium_2K", 0.74)
		mat.albedo_color = Color(0.98, 0.74, 0.28)
		mat.metallic = 1.0
		mat.roughness = 0.72
		mat.metallic_specular = 0.95
		mat.clearcoat_enabled = true
		mat.clearcoat = 0.36
		mat.clearcoat_roughness = 0.10
	elif kind == "ti_bright":
		_bind_shared_2k_set(mat, "T_Cap_Titanium_2K", 0.88)
		mat.albedo_color = Color(0.92, 0.95, 0.99)
		mat.metallic = 1.0
		mat.roughness = 0.76
		mat.metallic_specular = 0.92
		mat.anisotropy_enabled = true
		mat.anisotropy = 0.55
	elif kind == "hazard":
		_bind_shared_2k_set(mat, "T_Conn_Hazard_2K", 1.12)
		mat.albedo_color = Color(1.0, 1.0, 1.0)
		mat.metallic = 1.0
		mat.roughness = 0.88
		mat.clearcoat_enabled = true
		mat.clearcoat = 0.24
		mat.clearcoat_roughness = 0.16
	elif kind == "composite":
		_bind_shared_2k_set(mat, "T_Cap_DarkComposite_2K", 0.88)
		mat.albedo_color = Color(1.0, 1.0, 1.0)
		mat.metallic = 1.0
		mat.roughness = 0.82
		mat.clearcoat_enabled = true
		mat.clearcoat = 0.40
		mat.clearcoat_roughness = 0.14
	else:
		_bind_shared_2k_set(mat, "T_Cap_Titanium_2K", 0.92)
		mat.albedo_color = Color(0.36, 0.40, 0.46)
		mat.metallic = 1.0
		mat.roughness = 0.86
		mat.metallic_specular = 0.90
		mat.anisotropy_enabled = true
		mat.anisotropy = 0.50
	mat.uv1_scale = Vector3(uv_u, uv_v, 1.0)
	_cache[key] = mat
	return mat


static func _picture(look: String) -> StandardMaterial3D:
	if not _cache.has(look):
		var mat := StandardMaterial3D.new()
		mat.albedo_texture = load(PAINTED[look][0])
		mat.uv1_triplanar = true  # the part's own space; works whatever the model's UVs are
		mat.uv1_scale = Vector3.ONE * float(PAINTED[look][1])
		mat.metallic = float(PAINTED[look][2])
		mat.roughness = float(PAINTED[look][3])
		_cache[look] = mat
	return _cache[look]


static func _material(paint: BaseMaterial3D, part_name: String) -> ShaderMaterial:
	var key := "%d/%s" % [paint.get_instance_id(), part_name]
	if not _cache.has(key):
		if _shader == null:
			_shader = load("res://assets/shaders/hull_detail.gdshader")
		var mat := ShaderMaterial.new()
		mat.shader = _shader
		mat.set_shader_parameter("base_color", paint.albedo_color)
		if paint.albedo_texture != null:
			mat.set_shader_parameter("base_tex", paint.albedo_texture)
		mat.set_shader_parameter("metal", paint.metallic)
		mat.set_shader_parameter("rough", paint.roughness)
		mat.set_shader_parameter("panels", LOOKS[part_name][0])
		mat.set_shader_parameter("ribs", LOOKS[part_name][1])
		if part_name in ["M_WhiteHull", "M_OffWhite"]:
			mat.set_shader_parameter("wear_tex", load(HULL_PICTURE))
			mat.set_shader_parameter("wear", 0.85)
		if SHINE.has(part_name):
			mat.set_shader_parameter("metal", SHINE[part_name][0])
			mat.set_shader_parameter("rough", SHINE[part_name][1])
		_cache[key] = mat
	return _cache[key]


# Real raised details, merged into one mesh per part type (two materials, built once)
static func dress(model: Node3D, id: String, def: Dictionary) -> void:
	if not (id in DRESSED or id in RINGED):
		return
	if not _greebles.has(id):
		_greebles[id] = _build(id, float(def["radius"]), float(def["height"]), id in DRESSED)
	var node := MeshInstance3D.new()
	node.name = "Greebles"
	node.mesh = _greebles[id]
	node.visibility_range_end = 90.0
	model.add_child(node)


static func _build(id: String, r: float, h: float, full: bool) -> ArrayMesh:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(id)
	var light := SurfaceTool.new()
	var dark := SurfaceTool.new()
	light.begin(Mesh.PRIMITIVE_TRIANGLES)
	dark.begin(Mesh.PRIMITIVE_TRIANGLES)

	# flange rings with bolts at both ends
	for end in [-1.0, 1.0]:
		var y: float = end * (h * 0.5 - 0.045)
		var ring := TorusMesh.new()
		ring.inner_radius = r - 0.005
		ring.outer_radius = r + 0.028
		ring.rings = 32
		ring.ring_segments = 6
		dark.append_from(ring, 0, Transform3D(Basis.IDENTITY, Vector3(0, y, 0)))
		var bolts := int(r * 36.0)
		for i in bolts:
			_box(light, r + 0.028, TAU * i / bolts, y, Vector3(0.022, 0.022, 0.016))

	if full:
		var start := rng.randf() * TAU
		# cable raceway and two thin feed pipes running the length of the part
		_box(light, r + 0.022, start, 0.0, Vector3(0.11, h * 0.86, 0.05))
		for k in 2:
			var a := start + 2.3 + k * 0.11
			_rod(dark, r + 0.035, a, 0.0, 0.019, h * 0.86)
			for c in int(h / 0.45) + 1:
				_box(light, r + 0.022, a, -h * 0.38 + c * 0.45, Vector3(0.07, 0.035, 0.05))
		# service boxes
		for i in int(clampf(h * r * 2.5, 2.0, 9.0)):
			var size := Vector3(rng.randf_range(0.09, 0.22), rng.randf_range(0.07, 0.19), 0.045)
			var a := rng.randf() * TAU
			var y := rng.randf_range(-0.36, 0.36) * h
			_box(light if i % 3 else dark, r + 0.018, a, y, size)
		# small pressure bottles on the bigger parts
		if h > 1.0:
			for i in 3:
				var bottle := CapsuleMesh.new()
				bottle.radius = minf(0.075, r * 0.12)
				bottle.height = minf(0.42, h * 0.3)
				bottle.radial_segments = 10
				bottle.rings = 3
				var a := start + 4.1 + i * 0.3
				var at := Vector3(cos(a), 0, sin(a)) * (r + bottle.radius * 0.8)
				at.y = -h * 0.24
				light.append_from(bottle, 0, Transform3D(Basis.IDENTITY, at))
				_box(dark, r + 0.02, a, -h * 0.24, Vector3(0.05, 0.05, 0.06))
		# handrail
		var rail := start + 5.4
		var length := minf(h * 0.6, 1.6)
		for side in [-1.0, 1.0]:
			_rod(light, r + 0.06, rail + side * 0.11 / r, 0.0, 0.011, length)
		for i in int(length / 0.2) + 1:
			var y := -length * 0.5 + i * 0.2
			_box(light, r + 0.06, rail, y, Vector3(0.22, 0.016, 0.016))
			if i % 3 == 0:
				for side in [-1.0, 1.0]:
					_box(light, r + 0.028, rail + side * 0.11 / r, y, Vector3(0.018, 0.018, 0.065))

	var mesh := light.commit()
	dark.commit(mesh)
	mesh.surface_set_material(0, _metal(Color(0.72, 0.74, 0.77), 0.55, 0.38))
	mesh.surface_set_material(1, _metal(Color(0.13, 0.14, 0.16), 0.7, 0.34))
	return mesh


# a box lying flat on the hull: size = (width, height, thickness), centred at radius `out`
static func _box(st: SurfaceTool, out: float, angle: float, y: float, size: Vector3) -> void:
	var box := BoxMesh.new()
	box.size = size
	var dir := Vector3(cos(angle), 0, sin(angle))
	var basis := Basis(Vector3.UP.cross(dir), Vector3.UP, dir)
	st.append_from(box, 0, Transform3D(basis, dir * out + Vector3(0, y, 0)))


static func _rod(st: SurfaceTool, out: float, angle: float, y: float, radius: float, length: float) -> void:
	var rod := CylinderMesh.new()
	rod.top_radius = radius
	rod.bottom_radius = radius
	rod.height = length
	rod.radial_segments = 8
	rod.rings = 1
	st.append_from(rod, 0, Transform3D(Basis.IDENTITY, Vector3(cos(angle) * out, y, sin(angle) * out)))


static func _metal(colour: Color, metallic: float, roughness: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = colour
	m.metallic = metallic
	m.roughness = roughness
	return m
