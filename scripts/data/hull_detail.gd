class_name HullDetail
# Swaps the flat paint of a rocket part for the detailed hull shader, keeping its colour.
# Call after paint variants. Materials are shared, so each look is built only once.

# material name -> [panels, ribs]
const LOOKS := {
	"M_WhiteHull": [1.0, 0.0], "M_OffWhite": [0.6, 1.0], "M_AeroOrange": [0.8, 0.35],
	"M_OrangeFoam": [0.5, 0.6], "M_CryoOrange": [0.8, 0.35], "M_AeroRed": [0.8, 0.0],
	"M_Charcoal": [0.7, 0.5], "M_DarkMetal": [0.6, 0.0], "M_Steel": [0.45, 0.0],
}

static var _shader: Shader
static var _cache := {}


static func apply(root: Node) -> void:
	if root is MeshInstance3D and (root as MeshInstance3D).mesh != null:
		var mi := root as MeshInstance3D
		for i in mi.mesh.get_surface_count():
			var source := mi.mesh.surface_get_material(i)
			var paint := mi.get_active_material(i) as BaseMaterial3D
			if source != null and paint != null and LOOKS.has(source.resource_name):
				mi.set_surface_override_material(i, _material(paint, source.resource_name))
	for child in root.get_children():
		apply(child)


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
		_cache[key] = mat
	return _cache[key]
