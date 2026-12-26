class_name PlanetRenderer
extends Node3D

## Builds procedural spherical 3D planetary meshes (Cube-Sphere with biome vertex colors
## + Atmosphere Fresnel shell + Sun Corona) AND a dynamic high-resolution LocalTerrainPatch
## right under the rocket for crisp, tactile planetary landings on Terra, Luna, Ares, Veridia, and Cryon!

var body: CelestialBody
var sphere_mesh_inst: MeshInstance3D
var surface_mat: ShaderMaterial
var atmo_mesh_inst: MeshInstance3D
var atmo_mat: ShaderMaterial

# Dynamic close-up high-res landing patch (activates below 2,500m radar altitude!)
var local_patch: MeshInstance3D
var scatter_rocks: MultiMeshInstance3D
var _last_patch_normal: Vector3 = Vector3.ZERO
var _patch_active: bool = false


func setup(celestial_body: CelestialBody, subdivisions: int = 28) -> void:
	body = celestial_body
	name = "Planet_" + body.id

	sphere_mesh_inst = MeshInstance3D.new()
	sphere_mesh_inst.name = "SurfaceMesh"
	sphere_mesh_inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(sphere_mesh_inst)

	if body.is_star:
		var sm := SphereMesh.new()
		sm.radius = body.radius
		sm.height = body.radius * 2.0
		sm.radial_segments = 48
		sm.rings = 24
		sphere_mesh_inst.mesh = sm
		var sun_mat := ShaderMaterial.new()
		sun_mat.shader = load("res://assets/shaders/sun_corona.gdshader")
		sphere_mesh_inst.material_override = sun_mat
	else:
		sphere_mesh_inst.mesh = _build_cubesphere_mesh(subdivisions)
		surface_mat = ShaderMaterial.new()
		surface_mat.shader = load("res://assets/shaders/planet_surface.gdshader")
		surface_mat.set_shader_parameter("surf_roughness", 0.86 if not body.has_ocean else 0.72)
		surface_mat.set_shader_parameter("surf_metallic", 0.04)
		surface_mat.set_shader_parameter("hole_cos", 2.0)
		sphere_mesh_inst.material_override = surface_mat

		if body.has_atmosphere:
			atmo_mesh_inst = MeshInstance3D.new()
			atmo_mesh_inst.name = "AtmosphereShell"
			var am := SphereMesh.new()
			var atmo_r: float = body.radius + minf(body.atmo_height * 0.42, body.radius * 0.13)
			am.radius = atmo_r
			am.height = atmo_r * 2.0
			am.radial_segments = 48
			am.rings = 24
			atmo_mesh_inst.mesh = am
			atmo_mat = ShaderMaterial.new()
			atmo_mat.shader = load("res://assets/shaders/atmosphere.gdshader")
			atmo_mat.set_shader_parameter("atmo_color", body.atmo_color)
			atmo_mat.set_shader_parameter("intensity", 1.15 if body.id != "veridia" else 1.40)
			atmo_mat.set_shader_parameter("power", 2.35)
			atmo_mesh_inst.material_override = atmo_mat
			add_child(atmo_mesh_inst)

		# Prepare close-up high-res landing patch (hidden until close approach)
		local_patch = MeshInstance3D.new()
		local_patch.name = "LocalTerrainPatch"
		local_patch.visible = false
		var pmat := StandardMaterial3D.new()
		pmat.vertex_color_use_as_albedo = true
		pmat.roughness = 0.88
		pmat.metallic = 0.02
		local_patch.material_override = pmat
		add_child(local_patch)

		# Scattered surface rocks / boulders for landing depth perception
		scatter_rocks = MultiMeshInstance3D.new()
		scatter_rocks.name = "SurfaceBoulders"
		scatter_rocks.visible = false
		var rock_mm := MultiMesh.new()
		rock_mm.transform_format = MultiMesh.TRANSFORM_3D
		rock_mm.use_colors = true
		var rock_mesh := SphereMesh.new()
		rock_mesh.radius = 1.0
		rock_mesh.height = 1.35
		rock_mesh.radial_segments = 7
		rock_mesh.rings = 4
		rock_mm.mesh = rock_mesh
		rock_mm.instance_count = 72
		scatter_rocks.multimesh = rock_mm
		var rmat := StandardMaterial3D.new()
		rmat.vertex_color_use_as_albedo = true
		rmat.roughness = 0.92
		scatter_rocks.material_override = rmat
		add_child(scatter_rocks)


func update_sun_direction(sun_dir_world: Vector3) -> void:
	if atmo_mat != null:
		atmo_mat.set_shader_parameter("sun_dir", sun_dir_world)


## Updates or hides the high-res curved local terrain patch centered beneath the rocket.
func update_local_patch(ship_rel_dir: Vector3, radar_alt: float) -> void:
	if body.is_star or local_patch == null:
		return
	var should_show: bool = radar_alt < 2600.0
	if not should_show:
		if _patch_active:
			local_patch.visible = false
			scatter_rocks.visible = false
			if surface_mat != null:
				surface_mat.set_shader_parameter("hole_cos", 2.0)
			_patch_active = false
		return

	var u := ship_rel_dir.normalized()
	# Recenter ultra-fine concentric patch closely during low-altitude landing!
	var step_m: float = 20.0 if radar_alt < 260.0 else 85.0
	var ang_threshold: float = step_m / maxf(body.radius, 1000.0)
	if (not _patch_active) or _last_patch_normal.angle_to(u) > ang_threshold:
		_last_patch_normal = u
		_rebuild_local_patch(u)
		local_patch.visible = true
		scatter_rocks.visible = true
		_patch_active = true
		if surface_mat != null:
			var half_span_m: float = 640.0
			var hole_ang: float = (half_span_m * 0.86) / maxf(body.radius, 500.0)
			surface_mat.set_shader_parameter("hole_dir", u)
			surface_mat.set_shader_parameter("hole_cos", cos(hole_ang))


func _rebuild_local_patch(center_u: Vector3) -> void:
	var ref := Vector3.RIGHT if absf(center_u.x) < 0.85 else Vector3.FORWARD
	var t1 := center_u.cross(ref).normalized()
	var t2 := center_u.cross(t1).normalized()

	var grid_n: int = 40
	var half_span_m: float = 640.0
	var ang_span: float = half_span_m / maxf(body.radius, 500.0)

	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)

	var verts: Array[Vector3] = []
	var cols: Array[Color] = []
	verts.resize((grid_n + 1) * (grid_n + 1))
	cols.resize((grid_n + 1) * (grid_n + 1))

	for iz in range(grid_n + 1):
		var uz: float = (float(iz) / float(grid_n)) * 2.0 - 1.0
		# Non-linear concentration: ~3m ultra-fine cells near landing site, expanding smoothly to 640m horizon!
		var fz: float = signf(uz) * (0.18 * absf(uz) + 0.82 * uz * uz)
		for ix in range(grid_n + 1):
			var ux: float = (float(ix) / float(grid_n)) * 2.0 - 1.0
			var fx: float = signf(ux) * (0.18 * absf(ux) + 0.82 * ux * ux)
			var dir := (center_u + t1 * (fx * ang_span) + t2 * (fz * ang_span)).normalized()
			var h: float = body.get_terrain_height(dir)
			var r_local: float = body.radius + h
			var idx: int = iz * (grid_n + 1) + ix
			verts[idx] = dir * r_local
			var base_c := body.get_surface_color(dir, h)
			# Subtle micro-variation checkerboard speckle so speed near ground is vividly felt!
			var speckle: float = sin(dir.x * 1600.0) * cos(dir.z * 1600.0) * 0.045
			cols[idx] = Color(
				clampf(base_c.r + speckle, 0.0, 1.0),
				clampf(base_c.g + speckle, 0.0, 1.0),
				clampf(base_c.b + speckle, 0.0, 1.0)
			)

	for iz in range(grid_n):
		for ix in range(grid_n):
			var i00: int = iz * (grid_n + 1) + ix
			var i10: int = i00 + 1
			var i01: int = i00 + (grid_n + 1)
			var i11: int = i01 + 1

			# Ensure outward-facing winding
			var tri_n := (verts[i10] - verts[i00]).cross(verts[i01] - verts[i00])
			if tri_n.dot(center_u) >= 0.0:
				st.set_color(cols[i00]); st.add_vertex(verts[i00])
				st.set_color(cols[i10]); st.add_vertex(verts[i10])
				st.set_color(cols[i01]); st.add_vertex(verts[i01])
				st.set_color(cols[i10]); st.add_vertex(verts[i10])
				st.set_color(cols[i11]); st.add_vertex(verts[i11])
				st.set_color(cols[i01]); st.add_vertex(verts[i01])
			else:
				st.set_color(cols[i00]); st.add_vertex(verts[i00])
				st.set_color(cols[i01]); st.add_vertex(verts[i01])
				st.set_color(cols[i10]); st.add_vertex(verts[i10])
				st.set_color(cols[i10]); st.add_vertex(verts[i10])
				st.set_color(cols[i01]); st.add_vertex(verts[i01])
				st.set_color(cols[i11]); st.add_vertex(verts[i11])

	st.generate_normals()
	local_patch.mesh = st.commit()

	# Scatter deterministic boulders/rocks around landing zone (skip Terra Launchpad immediate area!)
	var mm := scatter_rocks.multimesh
	var count := mm.instance_count
	for i in range(count):
		var a: float = float(i) * 2.3999632 # Golden angle spiral
		var dist_m: float = 28.0 + sqrt(float(i + 1) / float(count)) * 310.0
		var rdir := (center_u + (t1 * cos(a) + t2 * sin(a)) * (dist_m / maxf(body.radius, 500.0))).normalized()
		var h: float = body.get_terrain_height(rdir)
		# Keep Terra launchpad apron & ocean clean of boulders
		if body.id == "terra" and (rdir.dot(CelestialBody.LAUNCHPAD_NORMAL) > 0.9994 or h < 2.0):
			mm.set_instance_transform(i, Transform3D(Basis().scaled(Vector3.ZERO), Vector3.ZERO))
			continue
		var pos := rdir * (body.radius + h + 0.1)
		var sc: float = 0.45 + fmod(float(i) * 0.73, 1.85)
		var up := rdir
		var right := up.cross(t1 if absf(up.dot(t1)) < 0.9 else t2).normalized()
		var fwd := right.cross(up).normalized()
		var b_mat := Basis(right, up, fwd).rotated(up, a).scaled(Vector3(sc * 1.25, sc * 0.72, sc))
		mm.set_instance_transform(i, Transform3D(b_mat, pos))
		var rc := body.color_high.darkened(0.18 + fmod(float(i) * 0.17, 0.22))
		mm.set_instance_color(i, rc)


func _build_cubesphere_mesh(res: int) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)

	var faces: Array[Array] = [
		[Vector3.UP,      Vector3.RIGHT,   Vector3.BACK],
		[Vector3.DOWN,    Vector3.RIGHT,   Vector3.FORWARD],
		[Vector3.RIGHT,   Vector3.FORWARD, Vector3.UP],
		[Vector3.LEFT,    Vector3.BACK,    Vector3.UP],
		[Vector3.FORWARD, Vector3.LEFT,    Vector3.UP],
		[Vector3.BACK,    Vector3.RIGHT,   Vector3.UP],
	]

	for face in faces:
		var normal: Vector3 = face[0]
		var axis_a: Vector3 = face[1]
		var axis_b: Vector3 = face[2]

		var fverts: Array[Vector3] = []
		var fcols: Array[Color] = []
		fverts.resize((res + 1) * (res + 1))
		fcols.resize((res + 1) * (res + 1))

		for iy in range(res + 1):
			var fy: float = (float(iy) / float(res)) * 2.0 - 1.0
			for ix in range(res + 1):
				var fx: float = (float(ix) / float(res)) * 2.0 - 1.0
				var cube_pt: Vector3 = normal + axis_a * fx + axis_b * fy
				var u: Vector3 = cube_pt.normalized()
				var h: float = body.get_terrain_height(u)
				var idx: int = iy * (res + 1) + ix
				fverts[idx] = u * (body.radius + h)
				fcols[idx] = body.get_surface_color(u, h)

		for iy in range(res):
			for ix in range(res):
				var i00: int = iy * (res + 1) + ix
				var i10: int = i00 + 1
				var i01: int = i00 + (res + 1)
				var i11: int = i01 + 1
				var tri_n := (fverts[i10] - fverts[i00]).cross(fverts[i01] - fverts[i00])
				if tri_n.dot(fverts[i00]) >= 0.0:
					st.set_color(fcols[i00]); st.add_vertex(fverts[i00])
					st.set_color(fcols[i10]); st.add_vertex(fverts[i10])
					st.set_color(fcols[i01]); st.add_vertex(fverts[i01])
					st.set_color(fcols[i10]); st.add_vertex(fverts[i10])
					st.set_color(fcols[i11]); st.add_vertex(fverts[i11])
					st.set_color(fcols[i01]); st.add_vertex(fverts[i01])
				else:
					st.set_color(fcols[i00]); st.add_vertex(fverts[i00])
					st.set_color(fcols[i01]); st.add_vertex(fverts[i01])
					st.set_color(fcols[i10]); st.add_vertex(fverts[i10])
					st.set_color(fcols[i10]); st.add_vertex(fverts[i10])
					st.set_color(fcols[i01]); st.add_vertex(fverts[i01])
					st.set_color(fcols[i11]); st.add_vertex(fverts[i11])

	st.generate_normals()
	return st.commit()
