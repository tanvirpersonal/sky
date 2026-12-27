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
# straight-sided parts that carry pipes, boxes and rails; the others listed get flange rings only
const DRESSED := ["fuel_tank_tiny", "fuel_tank_small", "fuel_tank_large", "fuel_tank_heavy",
		"fuel_tank_jumbo", "fuel_tank_super", "fuel_tank_oscar", "rcs_tank", "crew_hitchhiker",
		"science_lab", "lander_can"]
const RINGED := ["decoupler", "decoupler_heavy", "reaction_wheel", "fairing_base", "docking_port"]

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
	for child in root.get_children():
		apply(child)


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
