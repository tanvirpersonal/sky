class_name PlanetRenderer
extends Node3D

## Builds procedural spherical 3D planetary meshes (Cube-Sphere with biome vertex colors
## + Atmosphere Fresnel shell + Sun Corona) AND a dynamic high-resolution LocalTerrainPatch
## right under the rocket for crisp, tactile planetary landings on Terra, Luna, Ares, Veridia, Cryon, Nehal, and Laiba!

const OceanPhysics := preload("res://scripts/flight/ocean_physics.gd")
const KSPPhysics := preload("res://scripts/flight/ksp_physics.gd")

var body: CelestialBody
var sphere_mesh_inst: MeshInstance3D
var surface_mat: ShaderMaterial
var ocean_patch_inst: MeshInstance3D
var ocean_patch_mat: ShaderMaterial
var _ocean_patch_dir: Vector3 = Vector3.ZERO
var _ocean_patch_active: bool = false
const OCEAN_PATCH_HALF := 420.0
var atmo_mesh_inst: MeshInstance3D
var atmo_mat: ShaderMaterial
var cloud_mat: ShaderMaterial
var ring_mesh_inst: MeshInstance3D
var ring_mat: ShaderMaterial
var aurora: Node3D

# Dynamic close-up high-res landing patch (activates below 2,500m radar altitude!)
var scatter_rocks: MultiMeshInstance3D
var planet_grass: PlanetGrass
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
		# Align gas giant's equatorial cloud bands (pole on local Z) with its axial tilt & ring plane!
		var tilt_x: float = body.ring_tilt_deg if body.has_ring else 8.0
		var roll_z: float = body.ring_roll_deg if body.has_ring else 0.0
		sphere_mesh_inst.rotation_degrees = Vector3(90.0 + tilt_x, 0.0, roll_z)
		var air := SphereMesh.new()
		air.radius = body.radius + maxf(body.atmo_height, body.radius * 0.08)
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
		atmo_mat.set_shader_parameter("scale_height", maxf(body.atmo_scale_height, body.radius * 0.025))
		atmo_mat.set_shader_parameter("density_sl", clampf(body.atmo_density_sl, 0.25, 3.0))
		atmo_mat.set_shader_parameter("intensity", 0.45)
		atmo_mat.render_priority = 1
		atmo_mesh_inst.material_override = atmo_mat
		add_child(atmo_mesh_inst)
	else:
		surface_mat = ShaderMaterial.new()
		surface_mat.shader = load("res://assets/shaders/planet_surface.gdshader")
		surface_mat.set_shader_parameter("grass_picture", load("res://assets/textures/T_Grass_Albedo.png"))
		if ResourceLoader.exists("res://assets/textures/planet/T_TerrainDetail_RGBA.png"):
			surface_mat.set_shader_parameter("terrain_detail_tex", load("res://assets/textures/planet/T_TerrainDetail_RGBA.png"))
		surface_mat.set_shader_parameter("planet_radius", body.radius)
		var meadow := PlanetGrass.picture(PlanetGrass.GROUND)
		if meadow != null:
			surface_mat.set_shader_parameter("meadow_picture", meadow)
			surface_mat.set_shader_parameter("has_meadow", true)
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
			# Exact 1-to-1 match with physical planetary atmosphere thickness (Karman boundary atmo_height!)
			var atmo_r: float = body.radius + maxf(body.atmo_height, body.radius * 0.06)
			am.radius = atmo_r
			am.height = atmo_r * 2.0
			am.radial_segments = 72
			am.rings = 36
			atmo_mesh_inst.mesh = am
			atmo_mat = ShaderMaterial.new()
			atmo_mat.shader = load("res://assets/shaders/atmosphere.gdshader")
			atmo_mat.set_shader_parameter("atmo_color", body.atmo_color)
			atmo_mat.set_shader_parameter("planet_radius", body.radius)
			atmo_mat.set_shader_parameter("shell_radius", atmo_r)
			atmo_mat.set_shader_parameter("scale_height", maxf(body.atmo_scale_height, 120.0))
			atmo_mat.set_shader_parameter("density_sl", maxf(body.atmo_density_sl, 0.08))
			# Forward+ adds light in linear space; optical thickness itself differentiates dense vs thin worlds!
			var gain := 1.0 if RenderingServer.get_current_rendering_method() == "gl_compatibility" else 0.72
			var col_damp := 0.62 if body.id in ["veridia", "cryon", "nehal"] or body.id.begins_with("x") else 1.0
			atmo_mat.set_shader_parameter("intensity", gain * col_damp)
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

		# GPU-instanced grass near the camera only (grassy atmospheric biomes only; never sea/sand/snow/rock/airless/pad)
		if body.can_have_grass():
			planet_grass = PlanetGrass.new()
			add_child(planet_grass)
			planet_grass.setup(body)

		# High-Resolution Local 3D Displaced Gerstner Ocean Surface Patch (activates < 480m over ocean worlds!)
		if body.has_ocean:
			_setup_ocean_patch()

	# Build 3D Roche-Limit Planetary Ring System (Saturn-class icy bands / Uranus slender rings!)
	if body.has_ring and not body.is_star:
		var r_pair := make_planetary_ring(body, body.radius)
		ring_mesh_inst = r_pair[0]
		ring_mat = r_pair[1]
		add_child(ring_mesh_inst)


func _add_clouds() -> void:
	var shell := SphereMesh.new()
	# Place cloud deck cleanly above highest mountain peaks (prevents cloud/mountain depth clipping!)
	shell.radius = body.radius + maxf(680.0, body.terrain_amp * 4.0)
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
	if ocean_patch_mat != null:
		ocean_patch_mat.set_shader_parameter("sun_dir", sun_dir_world)
		ocean_patch_mat.set_shader_parameter("planet_center", global_position)
	if planet_grass != null:
		planet_grass.update_lighting(sun_dir_world, global_position)
	if cloud_mat != null:
		cloud_mat.set_shader_parameter("sun_dir", sun_dir_world)
	if ring_mat != null:
		ring_mat.set_shader_parameter("sun_dir", sun_dir_world)
		ring_mat.set_shader_parameter("planet_center", global_position)
		ring_mat.set_shader_parameter("planet_radius", body.radius * scale.x)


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


func _setup_ocean_patch() -> void:
	ocean_patch_inst = MeshInstance3D.new()
	ocean_patch_inst.name = "LocalOceanWavePatch"
	ocean_patch_inst.visible = false
	ocean_patch_inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	ocean_patch_mat = ShaderMaterial.new()
	ocean_patch_mat.shader = load("res://assets/shaders/ocean_water.gdshader")
	ocean_patch_mat.set_shader_parameter("planet_radius", body.radius)
	ocean_patch_mat.set_shader_parameter("wave_scale", OceanPhysics.get_wave_scale(body))
	ocean_patch_mat.set_shader_parameter("haze_color", body.atmo_color)
	ocean_patch_mat.set_shader_parameter("haze_amount", 1.0 if body.has_atmosphere else 0.0)
	ocean_patch_mat.set_shader_parameter("sky_zenith", body.sky_zenith_color)
	ocean_patch_mat.set_shader_parameter("sky_horizon", body.sky_horizon_color)
	# Planet-authentic ocean palette (Terra sapphire-turquoise, Veridia emerald-teal, Nehal royal cobalt!)
	var deep_c := Color(0.035, 0.155, 0.235)
	var shallow_c := Color(0.12, 0.54, 0.56)
	if body.id == "veridia":
		deep_c = Color(0.018, 0.145, 0.155)
		shallow_c = Color(0.075, 0.440, 0.360)
	elif body.id == "nehal":
		deep_c = Color(0.020, 0.055, 0.185)
		shallow_c = Color(0.085, 0.285, 0.460)
	elif body.id.begins_with("x"):
		deep_c = body.color_low.darkened(0.45)
		shallow_c = body.color_low.lightened(0.18)
	ocean_patch_mat.set_shader_parameter("deep_color", deep_c)
	ocean_patch_mat.set_shader_parameter("shallow_color", shallow_c)
	ocean_patch_mat.set_shader_parameter("ripple_normal", _water_noise(0.018, true))
	ocean_patch_mat.set_shader_parameter("foam_noise", _water_noise(0.03, false))
	ocean_patch_inst.material_override = ocean_patch_mat
	add_child(ocean_patch_inst)

	if surface_mat != null:
		surface_mat.set_shader_parameter("wave_scale", OceanPhysics.get_wave_scale(body))
		surface_mat.set_shader_parameter("sky_zenith", body.sky_zenith_color)
		surface_mat.set_shader_parameter("sky_horizon", body.sky_horizon_color)
		surface_mat.set_shader_parameter("sea_deep", deep_c)


static var _water_noises: Dictionary = {}


## Seamless noise for the water: a normal map for ripples, plain noise for foam.
static func _water_noise(frequency: float, as_normal: bool) -> NoiseTexture2D:
	var key := "%s_%s" % [frequency, as_normal]
	if not _water_noises.has(key):
		var noise := FastNoiseLite.new()
		noise.frequency = frequency
		noise.fractal_octaves = 3
		var tex := NoiseTexture2D.new()
		tex.width = 256
		tex.height = 256
		tex.seamless = true
		tex.as_normal_map = as_normal
		tex.bump_strength = 6.0
		tex.noise = noise
		_water_noises[key] = tex
	return _water_noises[key]


## Synchronizes animated ocean time, sky colors, sun color & live ship splashdown/foam uniforms!
func update_ocean_state(ocean_t: float, zen_col: Color, hor_col: Color, sun_col: Color,
		ship_rel_pos: Vector3, hull_radius_m: float, ship_in_water_k: float, water_spd: float,
		splash_rel_pos: Vector3, splash_age_s: float, splash_amp: float) -> void:
	if not body.has_ocean:
		return
	if surface_mat != null:
		surface_mat.set_shader_parameter("ocean_time", ocean_t)
		surface_mat.set_shader_parameter("sky_zenith", zen_col)
		surface_mat.set_shader_parameter("sky_horizon", hor_col)
		surface_mat.set_shader_parameter("ship_planet_pos", _ocean_patch_dir * body.radius if _ocean_patch_active else ship_rel_pos)
		surface_mat.set_shader_parameter("ocean_patch_active", 1.0 if (ocean_patch_inst != null and ocean_patch_inst.visible) else 0.0)
		surface_mat.set_shader_parameter("ocean_patch_radius", OCEAN_PATCH_HALF)
	if ocean_patch_mat != null:
		ocean_patch_mat.set_shader_parameter("ocean_time", ocean_t)
		ocean_patch_mat.set_shader_parameter("sky_zenith", zen_col)
		ocean_patch_mat.set_shader_parameter("sky_horizon", hor_col)
		ocean_patch_mat.set_shader_parameter("sun_color", sun_col)
		ocean_patch_mat.set_shader_parameter("ship_planet_pos", ship_rel_pos)
		ocean_patch_mat.set_shader_parameter("ship_hull_radius", hull_radius_m)
		ocean_patch_mat.set_shader_parameter("ship_in_water", ship_in_water_k)
		ocean_patch_mat.set_shader_parameter("ship_water_speed", water_spd)
		ocean_patch_mat.set_shader_parameter("splash_planet_pos", splash_rel_pos)
		ocean_patch_mat.set_shader_parameter("splash_age", splash_age_s)
		ocean_patch_mat.set_shader_parameter("splash_amp", splash_amp)


func _update_ocean_patch(ship_dir: Vector3, radar_alt: float) -> void:
	if ocean_patch_inst == null or not body.has_ocean:
		return
	if radar_alt >= 480.0:
		ocean_patch_inst.visible = false
		_ocean_patch_active = false
		return
	var u := ship_dir.normalized()
	var move_thresh: float = 22.0 / maxf(body.radius, 1000.0)
	if (not _ocean_patch_active) or _ocean_patch_dir.angle_to(u) > move_thresh:
		_ocean_patch_dir = u
		var has_any_sea := _rebuild_ocean_patch_mesh(u)
		ocean_patch_inst.visible = has_any_sea
		_ocean_patch_active = true
		if has_any_sea and ocean_patch_mat != null:
			ocean_patch_mat.set_shader_parameter("patch_center_dir", u)


func _rebuild_ocean_patch_mesh(center_u: Vector3) -> bool:
	var grid_n: int = 104
	var half_span: float = OCEAN_PATCH_HALF
	var ref := Vector3.RIGHT if absf(center_u.x) < 0.85 else Vector3.FORWARD
	var t1 := center_u.cross(ref).normalized()
	var t2 := center_u.cross(t1).normalized()
	var inv_r: float = 1.0 / maxf(body.radius, 500.0)

	var side: int = grid_n + 1
	var verts := PackedVector3Array()
	var norms := PackedVector3Array()
	var cols := PackedColorArray()
	verts.resize(side * side)
	norms.resize(side * side)
	cols.resize(side * side)

	var sea_verts: int = 0
	var pad_n := CelestialBody.LAUNCHPAD_NORMAL
	for j in range(side):
		var sy: float = float(j) / float(grid_n) * 2.0 - 1.0
		var fy: float = sy * (0.26 + 0.74 * sy * sy) * half_span
		for i in range(side):
			var sx: float = float(i) / float(grid_n) * 2.0 - 1.0
			var fx: float = sx * (0.26 + 0.74 * sx * sx) * half_span
			var dir_v := (center_u + (t1 * fx + t2 * fy) * inv_r).normalized()
			var idx: int = j * side + i
			verts[idx] = dir_v * body.radius
			norms[idx] = dir_v

			# Exact ocean & shoreline depth mask (excludes Terra Space Center peninsula!)
			var th: float = body.get_terrain_height(dir_v)
			var is_pad: bool = (body.id == "terra" and dir_v.dot(pad_n) > 0.99964)
			var w_mask: float = 0.0
			var c_depth: float = 0.0
			if not is_pad and th <= 0.45:
				w_mask = clampf(1.0 - smoothstep(0.05, 0.42, th), 0.0, 1.0)
				if w_mask > 0.1:
					sea_verts += 1
				# True open sea = deep (0.85..1.0); only immediate coastline near terrain > 0 is shallow (< 0.25)!
				var coast_pad: float = 1.0
				if body.id == "terra":
					var dp := dir_v.dot(pad_n)
					coast_pad = clampf((0.99966 - dp) * 9000.0, 0.0, 1.0)
				c_depth = clampf((1.0 - smoothstep(0.0, 0.42, th)) * coast_pad, 0.04, 1.0)
			cols[idx] = Color(w_mask, c_depth, 0.0, 1.0)

	if sea_verts < 4:
		return false

	var indices := PackedInt32Array()
	indices.resize(grid_n * grid_n * 6)
	var w: int = 0
	# Ensure outward-facing CW front face winding relative to center_u!
	# (t1 x t2) == -center_u -> flip so front face faces OUTWARD toward sky!
	var flip_w: bool = t1.cross(t2).dot(center_u) > 0.0
	for j in range(grid_n):
		for i in range(grid_n):
			var a: int = j * side + i
			var b: int = a + 1
			var c: int = a + side
			var d: int = a + side + 1
			if flip_w:
				indices[w] = a; indices[w + 1] = c; indices[w + 2] = b; w += 3
				indices[w] = b; indices[w + 1] = c; indices[w + 2] = d; w += 3
			else:
				indices[w] = a; indices[w + 1] = b; indices[w + 2] = c; w += 3
				indices[w] = b; indices[w + 1] = d; indices[w + 2] = c; w += 3

	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = norms
	arrays[Mesh.ARRAY_COLOR] = cols
	arrays[Mesh.ARRAY_INDEX] = indices
	var am := ArrayMesh.new()
	am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	ocean_patch_inst.mesh = am
	return true


## Keeps boulders scattered & high-res 3D Ocean Wave Patch active under the rocket while low.
func update_local_patch(ship_rel_dir: Vector3, radar_alt: float) -> void:
	if body.is_star:
		return
	if body.has_ocean:
		_update_ocean_patch(ship_rel_dir, radar_alt)
	if scatter_rocks == null:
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

	# Scatter deterministic biome-driven boulders/rocks around landing zone
	var mm := scatter_rocks.multimesh
	var count := mm.instance_count
	for i in range(count):
		var a: float = float(i) * 2.3999632 # Golden angle spiral
		var dist_m: float = 28.0 + sqrt(float(i + 1) / float(count)) * 310.0
		var rdir := (center_u + (t1 * cos(a) + t2 * sin(a)) * (dist_m / maxf(body.radius, 500.0))).normalized()
		var h: float = body.get_terrain_height(rdir)
		var rock_info := body.get_rock_sample(rdir, h)
		var rock_density: float = float(rock_info[0])
		# Deterministic hash roll vs local biome rock density (keeps beaches/salt-flats/pad/ocean clean!)
		var roll := fmod(absf(sin(float(i + 1) * 12.9898 + float(body.noise_seed) * 0.017) * 43758.5453), 1.0)
		if rock_density <= 0.02 or roll > rock_density:
			mm.set_instance_transform(i, Transform3D(Basis().scaled(Vector3.ZERO), Vector3.ZERO))
			continue
		var pos := rdir * (body.radius + h + 0.08)
		var r_scale: float = float(rock_info[2])
		var sc: float = (0.42 + fmod(float(i) * 0.73, 1.75)) * r_scale
		var up := rdir
		var right := up.cross(t1 if absf(up.dot(t1)) < 0.9 else t2).normalized()
		var fwd := right.cross(up).normalized()
		var b_mat := Basis(right, up, fwd).rotated(up, a).scaled(Vector3(sc * 1.25, sc * 0.72, sc))
		mm.set_instance_transform(i, Transform3D(b_mat, pos))
		var base_rc: Color = rock_info[1]
		var rc := base_rc.darkened(0.08 + fmod(float(i) * 0.17, 0.22))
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


## Builds a high-resolution flat annular ring mesh in the XZ plane with custom Cassini/shadow shader.
## Used by both PlanetRenderer (full orbital scale) and MapView (map scale).
static func make_planetary_ring(b: CelestialBody, planet_r: float) -> Array:
	var r_in := planet_r * b.ring_inner_ratio
	var r_out := planet_r * b.ring_outer_ratio
	var mesh := build_annulus_mesh(r_in, r_out, 160)
	var mat := ShaderMaterial.new()
	mat.shader = load("res://assets/shaders/planetary_ring.gdshader")
	mat.set_shader_parameter("planet_radius", planet_r)
	mat.set_shader_parameter("inner_radius", r_in)
	mat.set_shader_parameter("outer_radius", r_out)
	mat.set_shader_parameter("color_inner", b.ring_color_inner)
	mat.set_shader_parameter("color_outer", b.ring_color_outer)
	mat.set_shader_parameter("ring_opacity", b.ring_opacity)
	mat.set_shader_parameter("gap_pos", b.ring_gap_pos)
	mat.set_shader_parameter("gap_width", b.ring_gap_width)
	mat.set_shader_parameter("seed_val", b.ring_seed)
	mat.render_priority = 2
	var mi := MeshInstance3D.new()
	mi.name = "PlanetaryRing"
	mi.mesh = mesh
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.rotation_degrees = Vector3(b.ring_tilt_deg, 0.0, b.ring_roll_deg)
	return [mi, mat]


static func build_annulus_mesh(r_in: float, r_out: float, segs: int = 128) -> ArrayMesh:
	var verts := PackedVector3Array()
	var normals := PackedVector3Array()
	var uvs := PackedVector2Array()
	var indices := PackedInt32Array()
	verts.resize((segs + 1) * 2)
	normals.resize((segs + 1) * 2)
	uvs.resize((segs + 1) * 2)
	for i in range(segs + 1):
		var frac := float(i) / float(segs)
		var a := frac * TAU
		var ca := cos(a)
		var sa := sin(a)
		var idx := i * 2
		verts[idx] = Vector3(ca * r_in, 0.0, sa * r_in)
		verts[idx + 1] = Vector3(ca * r_out, 0.0, sa * r_out)
		normals[idx] = Vector3.UP
		normals[idx + 1] = Vector3.UP
		uvs[idx] = Vector2(0.0, frac)
		uvs[idx + 1] = Vector2(1.0, frac)
		if i < segs:
			indices.append(idx)
			indices.append(idx + 1)
			indices.append(idx + 2)
			indices.append(idx + 1)
			indices.append(idx + 3)
			indices.append(idx + 2)
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_INDEX] = indices
	var am := ArrayMesh.new()
	am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return am
