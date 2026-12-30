class_name Meadow
extends Node3D

## The grass of Color of the Sea on Terra: tufts over the green ground round the craft,
## kept off the concrete, roads, buildings, sand and sea.

const REACH := 85.0   # metres of grass round the centre
const STEP := 0.85    # one tuft per step, jittered
const MOVE := 25.0    # regrow when the craft has gone this far

var body: CelestialBody
var _field: MultiMeshInstance3D
var _centre := Vector3.ZERO # ground point the field grew round, from the planet's centre
var _built := {}            # 1 m cells covered by something man-made, near the launch site
var _surveyed := false


func _ready() -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in 7:
		var a := float(i) * TAU / 7.0
		var side := Vector3(cos(a), 0.0, sin(a)) * 0.05
		var root := Vector3(sin(a), 0.0, -cos(a)) * (0.10 if i % 2 == 0 else 0.26)
		st.set_uv(Vector2(0.0, 1.0))
		st.add_vertex(root - side)
		st.set_uv(Vector2(1.0, 1.0))
		st.add_vertex(root + side)
		st.set_uv(Vector2(0.5, 0.0))
		st.add_vertex(root * 1.9 + Vector3(0.0, 0.46 if i % 2 == 0 else 0.32, 0.0))
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.mesh = st.commit()
	_field = MultiMeshInstance3D.new()
	_field.multimesh = mm
	var mat := ShaderMaterial.new()
	mat.shader = load("res://assets/shaders/meadow_grass.gdshader")
	mat.set_shader_parameter("fade_from", REACH * 0.55)
	mat.set_shader_parameter("fade_to", REACH)
	_field.material_override = mat
	_field.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_field)


## Note what stands or lies on the ground at the launch site, so no grass grows through it.
func survey(site: Node3D) -> void:
	_surveyed = true
	for node in site.find_children("*", "MeshInstance3D", true, false):
		var inst := node as MeshInstance3D
		if inst.mesh == null:
			continue
		var to_site := site.global_transform.affine_inverse() * inst.global_transform
		var faces := inst.mesh.get_faces()
		for i in range(0, faces.size(), 3):
			var a := to_site * faces[i]
			var b := to_site * faces[i + 1]
			var c := to_site * faces[i + 2]
			if minf(a.y, minf(b.y, c.y)) > 2.0:
				continue
			_cover(Vector2(a.x, a.z), Vector2(b.x, b.z), Vector2(c.x, c.z))


func _cover(a: Vector2, b: Vector2, c: Vector2) -> void:
	var lo := a.min(b).min(c)
	var hi := a.max(b).max(c)
	if lo.length() > 400.0 or (b - a).cross(c - a) == 0.0:
		return
	for x in range(floori(lo.x), floori(hi.x) + 1):
		for z in range(floori(lo.y), floori(hi.y) + 1):
			var p := Vector2(x + 0.5, z + 0.5)
			if Geometry2D.point_is_inside_triangle(p, a, b, c):
				_built[Vector2i(x, z)] = true


## Call every frame. `rel` is the craft from the planet's centre, `centre` the planet
## from the screen's origin.
func follow(world: CelestialBody, rel: Vector3, centre: Vector3, height: float, shown: bool) -> void:
	visible = shown and world != null and world.id == "terra" and height < 250.0
	if not visible:
		return
	body = world
	var under := rel.normalized()
	var ground := under * body.get_surface_radius(under)
	if _centre == Vector3.ZERO or ground.distance_to(_centre) > MOVE:
		if height < 80.0: # flying past, it is not worth regrowing
			_grow(under)
	_field.position = centre + _centre


func _grow(up: Vector3) -> void:
	_centre = up * body.get_surface_radius(up)
	var east := up.cross(Vector3.BACK if absf(up.z) < 0.9 else Vector3.RIGHT).normalized()
	var north := east.cross(up)
	var turn_to_ground := Basis(east, up, -north)
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var spots: Array[Transform3D] = []
	var tints: Array[Color] = []
	var n := int(REACH / STEP)
	var pad := CelestialBody.LAUNCHPAD_NORMAL * body.get_surface_radius(CelestialBody.LAUNCHPAD_NORMAL)
	var greens := {} # the ground's colour changes slowly: ask once per 6 m
	for j in range(-n, n + 1):
		for i in range(-n, n + 1):
			var x := (i + rng.randf_range(-0.45, 0.45)) * STEP
			var z := (j + rng.randf_range(-0.45, 0.45)) * STEP
			var size := rng.randf_range(0.7, 1.3)
			var spin := rng.randf() * TAU
			var shade := Color(rng.randf(), 0.0, 0.0)
			if x * x + z * z > REACH * REACH:
				continue
			var u := (_centre + east * x + north * z).normalized()
			var h := body.get_terrain_height(u)
			var at := u * (body.radius + h)
			var from_pad := at - pad
			if from_pad.length() < 400.0 and _built.has(Vector2i(floori(from_pad.x), floori(from_pad.z))):
				continue
			var cell := Vector2i(floori(x / 6.0), floori(z / 6.0))
			if not greens.has(cell):
				var col := body.get_surface_color(u, h)
				greens[cell] = col.g > maxf(col.r, col.b) * 1.08 and not Water.is_sea(body, u)
			if not greens[cell]:
				continue
			shade.g = 0.5 + 0.5 * sin(x * 0.21) * sin(z * 0.17)
			var basis := turn_to_ground * Basis(Vector3.UP, spin).scaled(Vector3(size, size * 0.85, size))
			spots.append(Transform3D(basis, at - _centre - up * 0.04))
			tints.append(shade)
	var mm := _field.multimesh
	mm.instance_count = spots.size()
	for k in spots.size():
		mm.set_instance_transform(k, spots[k])
		mm.set_instance_color(k, tints[k])
