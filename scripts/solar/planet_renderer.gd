class_name PlanetRenderer
extends Node3D

## Builds procedural spherical 3D planetary meshes (Cube-Sphere with biome vertex colors
## + Atmosphere Fresnel shell + Sun Corona) AND a dynamic high-resolution LocalTerrainPatch
## right under the rocket for crisp, tactile planetary landings on Terra, Luna, Ares, Veridia, Cryon, Nehal, and Laiba!

var body: CelestialBody
var sphere_mesh_inst: MeshInstance3D
var surface_mat: ShaderMaterial
var atmo_mesh_inst: MeshInstance3D
var atmo_mat: ShaderMaterial
var cloud_mat: ShaderMaterial
var aurora: Node3D

# Dynamic close-up high-res landing patch (activates below 2,500m radar altitude!)
var scatter_rocks: MultiMeshInstance3D
var _last_patch_normal: Vector3 = Vector3.ZERO
var _patch_active: bool = false


const TERRA_GROUND := "res://assets/textures/planet/file_000000008340920ab84aca1c6c45cc28.png"
const TERRA_CLOUDY := "res://assets/textures/planet/file_00000000d070920aab488d66435b6318.png"

# Painted ground of the other worlds (no clouds on these)
const GROUND_PICTURES := {
	"luna": "res://assets/textures/planet/1798375325128.jpg",
	"ares": "res://assets/textures/planet/1798375554256.jpg",
	"veridia": "res://assets/textures/planet/1798375776509.jpg",
	"cryon": "res://assets/textures/planet/1798375960596.jpg",
	"nehal": "res://assets/textures/planet/nehal.jpg",
	"laiba": "res://assets/textures/planet/laiba.jpg",
}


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
		sun_mat.set_shader_parameter("surface", load("res://assets/textures/planet/sun.jpg"))
		if body.subtitle != "G-Type Yellow Star":
			sun_mat.set_shader_parameter("tint", body.color_peak)
			sun_mat.set_shader_parameter("tint_mix", 1.0)
		sphere_mesh_inst.material_override = sun_mat
		sphere_mesh_inst.add_child(make_sun_glow(body.radius, 16.0))
	elif body.is_gas:
		var ball := SphereMesh.new()
		ball.radius = body.radius
		ball.height = body.radius * 2.0
		ball.radial_segments = 128
		ball.rings = 64
		sphere_mesh_inst.mesh = ball
		var gas := ShaderMaterial.new()
		gas.shader = load("res://assets/shaders/gas_giant.gdshader")
		gas.set_shader_parameter("bands", body.painted_map)
		sphere_mesh_inst.material_override = gas
		var air := SphereMesh.new()
		air.radius = body.radius * 1.06
		air.height = air.radius * 2.0
		air.radial_segments = 64
		air.rings = 32
		atmo_mesh_inst = MeshInstance3D.new()
		atmo_mesh_inst.mesh = air
		atmo_mat = ShaderMaterial.new()
		atmo_mat.shader = load("res://assets/shaders/atmosphere.gdshader")
		atmo_mat.set_shader_parameter("atmo_color", body.atmo_color)
		atmo_mat.set_shader_parameter("planet_radius", body.radius)
		atmo_mat.set_shader_parameter("shell_radius", air.radius)
		atmo_mat.set_shader_parameter("intensity", 0.4)
		atmo_mat.render_priority = 1
		atmo_mesh_inst.material_override = atmo_mat
		add_child(atmo_mesh_inst)
	else:
		surface_mat = ShaderMaterial.new()
		surface_mat.shader = load("res://assets/shaders/planet_surface.gdshader")
		surface_mat.set_shader_parameter("grass_picture", load("res://assets/textures/T_Grass_Albedo.png"))
		surface_mat.set_shader_parameter("planet_radius", body.radius)
		var soil := "res://assets/textures/planet/%s_ground.jpg" % body.id
		if ResourceLoader.exists(soil):
			surface_mat.set_shader_parameter("ground_picture", load(soil))
			surface_mat.set_shader_parameter("has_ground", true)
		var other: String = GROUND_PICTURES.get(body.id, "")
		if other != "" and ResourceLoader.exists(other):
			surface_mat.set_shader_parameter("planet_map", load(other))
			surface_mat.set_shader_parameter("has_map", true)
			surface_mat.set_shader_parameter("map_has_sea", body.has_ocean)
			if body.id == "cryon":
				surface_mat.set_shader_parameter("map_colour", 0.52) # ice is bright; keep its cracks visible
			if body.id == "nehal":
				surface_mat.set_shader_parameter("map_colour", 0.7)
			if body.id == "veridia":
				# teal sea and violet land: water is where green beats red, not blue
				surface_mat.set_shader_parameter("sea_key", Vector3(-1.0, 1.0, 0.0))
				surface_mat.set_shader_parameter("map_colour", 0.66)
			surface_mat.set_shader_parameter("map_grey", body.id == "luna")
		if body.painted_map != null:
			surface_mat.set_shader_parameter("planet_map", body.painted_map)
			surface_mat.set_shader_parameter("has_map", true)
			surface_mat.set_shader_parameter("map_has_sea", false) # the ground mesh already knows its sea
			surface_mat.set_shader_parameter("map_colour", 0.55)
		if body.id == "terra" and ResourceLoader.exists(TERRA_GROUND):
			surface_mat.set_shader_parameter("planet_map", load(TERRA_GROUND))
			surface_mat.set_shader_parameter("has_map", true)
			if ResourceLoader.exists(TERRA_CLOUDY):
				surface_mat.set_shader_parameter("cloud_picture", load(TERRA_CLOUDY))
				surface_mat.set_shader_parameter("has_clouds", true)
		surface_mat.set_shader_parameter("haze_amount", (0.45 if body.id in ["veridia", "cryon", "nehal"] or body.id.begins_with("x") else 1.0) if body.has_atmosphere else 0.0)
		surface_mat.set_shader_parameter("haze_color", body.atmo_color)
		var terrain := PlanetLOD.new()
		terrain.name = "Terrain"
		add_child(terrain)
		terrain.setup(body, surface_mat)
		if body.id.begins_with("x") and body.has_ocean:
			_add_clouds()
		if body.id == "terra":
			_add_clouds()
			aurora = make_aurora(body.radius)
			add_child(aurora)

		if body.has_atmosphere:
			atmo_mesh_inst = MeshInstance3D.new()
			atmo_mesh_inst.name = "AtmosphereShell"
			var am := SphereMesh.new()
			var atmo_r: float = body.radius + minf(body.atmo_height * 0.55, body.radius * 0.16)
			am.radius = atmo_r
			am.height = atmo_r * 2.0
			am.radial_segments = 64
			am.rings = 32
			atmo_mesh_inst.mesh = am
			atmo_mat = ShaderMaterial.new()
			atmo_mat.shader = load("res://assets/shaders/atmosphere.gdshader")
			atmo_mat.set_shader_parameter("atmo_color", body.atmo_color)
			atmo_mat.set_shader_parameter("planet_radius", body.radius)
			atmo_mat.set_shader_parameter("shell_radius", atmo_r)
			# bright coloured or icy air would wash out the ground below
			# Forward+ adds light in linear space; tuned for KSP2-style crisp cerulean limb glow
			var gain := 1.0 if RenderingServer.get_current_rendering_method() == "gl_compatibility" else 0.62
			atmo_mat.set_shader_parameter("intensity", gain * (0.50 if body.id in ["veridia", "cryon", "nehal"] or body.id.begins_with("x") else 1.0))
			atmo_mat.render_priority = 1  # always after the clouds; they share a centre and would swap
			atmo_mesh_inst.material_override = atmo_mat
			add_child(atmo_mesh_inst)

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


func _add_clouds() -> void:
	var shell := SphereMesh.new()
	shell.radius = body.radius + 420.0  # low, or the rim shows them hanging in space
	shell.height = shell.radius * 2.0
	shell.radial_segments = 96
	shell.rings = 48
	var mat := ShaderMaterial.new()
	mat.shader = load("res://assets/shaders/planet_clouds.gdshader")
	if body.id == "terra" and ResourceLoader.exists(TERRA_GROUND) and ResourceLoader.exists(TERRA_CLOUDY):
		mat.set_shader_parameter("clear_map", load(TERRA_GROUND))
		mat.set_shader_parameter("cloudy_map", load(TERRA_CLOUDY))
		mat.set_shader_parameter("has_map", true)
	var node := MeshInstance3D.new()
	node.name = "Clouds"
	cloud_mat = mat
	node.mesh = shell
	node.material_override = mat
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(node)


func update_sun_direction(sun_dir_world: Vector3) -> void:
	var turn := pole_turn(body)
	if aurora != null:
		aim_aurora(aurora, turn, sun_dir_world)
	if surface_mat != null:
		surface_mat.set_shader_parameter("pole_turn", turn)
	if cloud_mat != null:
		cloud_mat.set_shader_parameter("pole_turn", turn)
	if atmo_mat != null:
		atmo_mat.set_shader_parameter("sun_dir", sun_dir_world)
	if surface_mat != null:
		surface_mat.set_shader_parameter("sun_dir", sun_dir_world)
		surface_mat.set_shader_parameter("planet_center", global_position)
	if cloud_mat != null:
		cloud_mat.set_shader_parameter("sun_dir", sun_dir_world)


## Angle of a world on its way round the sun (the sun sits at the origin). A moon gets its planet's.
static func pole_turn(b: CelestialBody) -> float:
	if b.id == "luna":
		return 0.0 # no ice to keep side-on, and its ground is shaped to match the picture
	return atan2(-b.pos_d[2], b.pos_d[0])


## A cloud of light round both poles of a world of this radius. The node's own Y is the pole axis.
static func make_aurora(radius: float) -> Node3D:
	var root := Node3D.new()
	root.name = "Aurora"
	var shell := SphereMesh.new()
	shell.radius = radius * 1.18
	shell.height = shell.radius * 2.0
	shell.radial_segments = 64
	shell.rings = 32
	var mat := ShaderMaterial.new()
	mat.shader = load("res://assets/shaders/aurora.gdshader")
	mat.set_shader_parameter("planet_radius", radius)
	mat.render_priority = 2
	var glow := MeshInstance3D.new()
	glow.mesh = shell
	glow.material_override = mat
	glow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(glow)
	return root


## Lays the aurora's axis along the same poles as the painted ice.
static func aim_aurora(node: Node3D, turn: float, sun_dir_world: Vector3) -> void:
	var pole := Vector3(sin(turn), 0.0, cos(turn))
	node.basis = Basis(Vector3.UP, pole, Vector3.UP.cross(pole))
	for glow: MeshInstance3D in node.get_children():
		(glow.material_override as ShaderMaterial).set_shader_parameter("sun_dir", sun_dir_world)


## Keeps boulders scattered under the rocket while it is low.
func update_local_patch(ship_rel_dir: Vector3, radar_alt: float) -> void:
	if body.is_star or scatter_rocks == null:
		return
	if radar_alt >= 2600.0:
		scatter_rocks.visible = false
		_patch_active = false
		return
	var u := ship_rel_dir.normalized()
	if (not _patch_active) or _last_patch_normal.angle_to(u) > 85.0 / maxf(body.radius, 1000.0):
		_last_patch_normal = u
		_scatter_boulders(u)
		scatter_rocks.visible = true
		_patch_active = true


func _scatter_boulders(center_u: Vector3) -> void:
	var ref := Vector3.RIGHT if absf(center_u.x) < 0.85 else Vector3.FORWARD
	var t1 := center_u.cross(ref).normalized()
	var t2 := center_u.cross(t1).normalized()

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


# reach: how many sun radii the glare spreads from the centre
static func make_sun_glow(radius: float, reach := 7.0) -> MeshInstance3D:
	var quad := QuadMesh.new()
	quad.size = Vector2.ONE * radius * reach * 2.0
	var mat := ShaderMaterial.new()
	mat.shader = load("res://assets/shaders/sun_glow.gdshader")
	mat.set_shader_parameter("disc", 1.0 / reach)
	var glow := MeshInstance3D.new()
	glow.mesh = quad
	glow.material_override = mat
	glow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return glow
