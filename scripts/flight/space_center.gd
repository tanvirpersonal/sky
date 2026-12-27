class_name SpaceCenter
extends RefCounted
# The buildings, roads and trees around the launch pad, built from plain boxes and cylinders.
# Everything of one material is merged into one mesh, so the whole site costs few draw calls.
# The pad is the origin; the ground falls away with the planet's curve.

const PLANET_RADIUS := 12000.0
const COLOURS := {
	"wall": [Color(0.80, 0.81, 0.82), 0.85],
	"roof": [Color(0.33, 0.36, 0.41), 0.6],
	"road": [Color(0.12, 0.12, 0.13), 0.95],
	"paint": [Color(0.95, 0.75, 0.12), 0.7],
	"concrete": [Color(0.55, 0.54, 0.50), 0.95],
	"glass": [Color(0.10, 0.22, 0.34), 0.12],
	"tank": [Color(0.92, 0.93, 0.95), 0.35],
	"trunk": [Color(0.22, 0.14, 0.08), 0.95],
	"leaf": [Color(0.13, 0.30, 0.10), 0.95],
}

# painted surfaces: material -> [picture, metres per tile, tint]
const PICTURES := {
	"road": ["res://assets/textures/T_Asphalt_Albedo.png", 7.0, Color(0.85, 0.85, 0.85)],
	"concrete": ["res://assets/textures/T_Concrete_Scorched.png", 16.0, Color(0.95, 0.95, 0.93)],
}

var _tools := {}


static func build() -> Node3D:
	return SpaceCenter.new()._make()


func _make() -> Node3D:
	_apron()
	_roads()
	_assembly_building(Vector2(-150, -70))
	for i in 3:
		_shed(Vector2(-95 + i * 46.0, -150))
	_control_tower(Vector2(105, -110))
	_offices(Vector2(150, -45))
	_fuel_farm(Vector2(95, 85))

	var root := Node3D.new()
	root.name = "SpaceCenter"
	for key in _tools:
		var mat := StandardMaterial3D.new()
		mat.albedo_color = COLOURS[key][0]
		mat.roughness = COLOURS[key][1]
		if PICTURES.has(key) and ResourceLoader.exists(PICTURES[key][0]):
			mat.albedo_texture = load(PICTURES[key][0])
			mat.albedo_color = PICTURES[key][2]
			mat.uv1_triplanar = true  # in the site's own space, so it never slides
			mat.uv1_scale = Vector3.ONE / float(PICTURES[key][1])
		var node := MeshInstance3D.new()
		node.name = key
		node.mesh = _tools[key].commit()
		node.material_override = mat
		node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		root.add_child(node)
	_trees(root)
	return root


static func _ground(x: float, z: float) -> float:
	return -(x * x + z * z) / (2.0 * PLANET_RADIUS)


func _add(key: String, mesh: Mesh, at: Vector3, basis := Basis.IDENTITY) -> void:
	if not _tools.has(key):
		_tools[key] = SurfaceTool.new()
		_tools[key].begin(Mesh.PRIMITIVE_TRIANGLES)
	_tools[key].append_from(mesh, 0, Transform3D(basis, at))


# a box standing on the ground; `lift` raises its underside
func _box(key: String, at: Vector2, size: Vector3, lift := 0.0, yaw := 0.0) -> void:
	var box := BoxMesh.new()
	box.size = size
	_add(key, box, Vector3(at.x, _ground(at.x, at.y) + lift + size.y * 0.5, at.y), Basis(Vector3.UP, yaw))


func _cylinder(key: String, at: Vector2, top: float, bottom: float, height: float, lift := 0.0) -> void:
	var c := CylinderMesh.new()
	c.top_radius = top
	c.bottom_radius = bottom
	c.height = height
	c.radial_segments = 20
	c.rings = 1
	_add(key, c, Vector3(at.x, _ground(at.x, at.y) + lift + height * 0.5, at.y))


# a strip that follows the curve of the ground
func _strip(key: String, from: Vector2, to: Vector2, width: float, lift: float) -> void:
	var run := to - from
	var pieces := int(ceil(run.length() / 12.0))
	var yaw := atan2(-run.y, run.x)
	for i in pieces:
		var mid := from + run * ((i + 0.5) / pieces)
		_box(key, mid, Vector3(run.length() / pieces + 0.3, 0.1, width), lift, yaw)


func _apron() -> void:
	# ring road round the pad, with a painted safety line inside it
	for i in 40:
		var a := TAU * i / 40.0
		var b := TAU * (i + 1) / 40.0
		_strip("concrete", Vector2(cos(a), sin(a)) * 34.0, Vector2(cos(b), sin(b)) * 34.0, 7.0, 0.02)
		if i % 2 == 0:
			_strip("paint", Vector2(cos(a), sin(a)) * 29.5, Vector2(cos(b), sin(b)) * 29.5, 0.7, 0.05)


func _roads() -> void:
	var lines := [
		[Vector2(-34, 0), Vector2(-150, 0), 14.0],      # crawler way to the assembly building
		[Vector2(-150, 0), Vector2(-150, -45), 14.0],
		[Vector2(0, -34), Vector2(0, -115), 8.0],
		[Vector2(-110, -115), Vector2(150, -115), 8.0],
		[Vector2(150, -115), Vector2(150, -60), 8.0],
		[Vector2(24, 24), Vector2(95, 85), 6.0],
	]
	for l in lines:
		_strip("road", l[0], l[1], l[2], 0.04)
		var run: Vector2 = l[1] - l[0]
		var dashes := int(run.length() / 9.0)
		for i in dashes:
			var a: Vector2 = l[0] + run * (float(i) / dashes)
			_strip("paint", a, a + run.normalized() * 3.5, 0.35, 0.09)


func _assembly_building(at: Vector2) -> void:
	_box("wall", at, Vector3(46, 52, 38))
	_box("roof", at, Vector3(48, 2.5, 40), 52.0)
	_box("wall", at + Vector2(-34, 0), Vector3(22, 18, 38))
	_box("roof", at + Vector2(-34, 0), Vector3(23, 1.2, 39), 18.0)
	_box("roof", at + Vector2(0, 19.2), Vector3(18, 42, 0.8)) # tall door facing the road
	_box("paint", at + Vector2(0, 19.7), Vector3(0.5, 42, 0.3))
	for side in [-1.0, 1.0]:
		_box("glass", at + Vector2(side * 16.0, 19.1), Vector3(5, 40, 0.5), 6.0)
		for i in 5:
			_box("roof", at + Vector2(side * 23.2, -15.0 + i * 7.5), Vector3(0.8, 52, 1.2))
	_box("paint", at + Vector2(0, 19.3), Vector3(46.2, 3, 0.4), 45.0)


func _shed(at: Vector2) -> void:
	_box("wall", at, Vector3(34, 9, 24))
	var roof := CylinderMesh.new() # half-buried cylinder = arched roof
	roof.top_radius = 12.0
	roof.bottom_radius = 12.0
	roof.height = 34.5
	roof.radial_segments = 20
	roof.rings = 1
	_add("roof", roof, Vector3(at.x, _ground(at.x, at.y) + 9.0, at.y),
			Basis(Vector3(0, 0.45, 0), Vector3(-1, 0, 0), Vector3(0, 0, 1)))
	_box("glass", at + Vector2(0, 12.1), Vector3(14, 7, 0.3))


func _control_tower(at: Vector2) -> void:
	_cylinder("wall", at, 3.2, 4.5, 30.0)
	_cylinder("roof", at, 8.5, 5.0, 1.5, 30.0)
	_cylinder("glass", at, 8.0, 7.0, 4.5, 31.5)
	_cylinder("roof", at, 8.8, 8.8, 1.0, 36.0)
	_cylinder("paint", at, 0.15, 0.25, 9.0, 37.0)


func _offices(at: Vector2) -> void:
	for block in [[Vector2(0, 0), 36.0, 14.0], [Vector2(2, 34), 26.0, 10.0]]:
		var centre: Vector2 = at + block[0]
		_box("wall", centre, Vector3(block[1], block[2], 18))
		for floor_no in int(block[2] / 3.5):
			_box("glass", centre, Vector3(block[1] + 0.2, 1.6, 18.2), 1.4 + floor_no * 3.5)
		_box("roof", centre, Vector3(block[1] + 1.0, 0.8, 19), block[2])


func _fuel_farm(at: Vector2) -> void:
	_box("concrete", at, Vector3(48, 0.3, 34))
	for i in 3:
		var spot := at + Vector2(-15 + i * 15.0, -6)
		var ball := SphereMesh.new()
		ball.radius = 6.0
		ball.height = 12.0
		ball.radial_segments = 24
		ball.rings = 12
		_add("tank", ball, Vector3(spot.x, _ground(spot.x, spot.y) + 8.0, spot.y))
		for leg in 4:
			var a := PI * 0.25 + PI * 0.5 * leg
			_cylinder("roof", spot + Vector2(cos(a), sin(a)) * 4.2, 0.4, 0.4, 7.0)
		_cylinder("tank", at + Vector2(-15 + i * 15.0, 10), 3.0, 3.0, 13.0)


func _trees(root: Node3D) -> void:
	var trunk := CylinderMesh.new()
	trunk.top_radius = 0.25
	trunk.bottom_radius = 0.4
	trunk.height = 2.4
	trunk.radial_segments = 5
	trunk.rings = 1
	var crown := CylinderMesh.new()
	crown.top_radius = 0.0
	crown.bottom_radius = 2.4
	crown.height = 6.0
	crown.radial_segments = 7
	crown.rings = 1
	var rng := RandomNumberGenerator.new()
	rng.seed = 2026
	var spots: Array[Transform3D] = []
	var tries := 0
	while spots.size() < 650 and tries < 4000:
		tries += 1
		var a := rng.randf() * TAU
		var d := rng.randf_range(175.0, 480.0)
		var p := Vector2(cos(a), sin(a)) * d
		if absf(p.y) < 12.0 and p.x < 0.0:
			continue
		var size := rng.randf_range(0.7, 1.5)
		spots.append(Transform3D(Basis(Vector3.UP, a).scaled(Vector3.ONE * size), Vector3(p.x, _ground(p.x, p.y), p.y)))
	for part in [["trunk", trunk, 1.2], ["leaf", crown, 5.0]]:
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = part[1]
		mm.instance_count = spots.size()
		for i in spots.size():
			mm.set_instance_transform(i, spots[i].translated_local(Vector3(0, part[2], 0)))
		var mat := StandardMaterial3D.new()
		mat.albedo_color = COLOURS[part[0]][0]
		mat.roughness = 0.95
		mat.backlight_enabled = true # the shaded side would otherwise be black
		mat.backlight = Color(0.45, 0.55, 0.35)
		var node := MultiMeshInstance3D.new()
		node.multimesh = mm
		node.material_override = mat
		node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		root.add_child(node)
