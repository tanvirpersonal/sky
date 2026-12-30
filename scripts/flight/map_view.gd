class_name MapView
extends Node3D

## Interactive KSP-Grade 3D Solar System Orbital Map View [M]!
## Displays:
##   - All celestial bodies, circular planetary orbits, 3-axis 3D SOI wireframe shells & planetary rings/belts
##   - Live Keplerian trajectory (Cyan) + Predicted Post-Maneuver trajectory (Amber-Gold)
##   - True 2-Patch Patched Conics 2nd-patch curve (Magenta Moon/Planet Encounter OR Violet Solar Escape!)
##   - Live 3D CommNet signal beam (Ship -> Terra Space Center, color-coded by signal strength)
##   - Live Closest Approach 3D separation bridge (Orange)
##   - Planted planetary flag markers + smooth focus cycling (Tab / Shift+Tab / Backspace) + layer filters!

const MAP_SCALE: float = 0.001 # 1 map unit = 1,000 meters (1 km)
const MAP_LAYER: int = 1 << 10 # the chart has its own render layer

var solar: SolarSystem
var active: bool = false
var map_camera: Camera3D
var overlay_handles_markers: bool = true # Crisp 2D interactive MapOverlay draws AP/PE/AN/DN/CA/Gizmo!

# KSP Map Layer Filters (toggled from top filter bar)
var show_orbits: bool = true
var show_soi: bool = true
var show_commnet: bool = true
var show_nodes: bool = true
var show_flags: bool = true

var focus_body_id: String = "terra"
var cam_yaw: float = 0.65
var cam_pitch: float = -0.58
var cam_dist: float = 160.0
var current_origin_d: PackedFloat64Array = PackedFloat64Array([0.0, 0.0, 0.0])

var body_nodes: Dictionary = {}      # id -> Node3D
var _soi_nodes: Dictionary = {}      # id -> Node3D (3-axis wireframe SOI)
var _orbit_ring_nodes: Dictionary = {} # id -> MeshInstance3D
var _lit_mats: Dictionary = {}       # id -> materials that need the sun direction
var _ring_mats: Dictionary = {}      # id -> { mat, base_r, globe }
var _auroras: Dictionary = {}
var _belt_nodes: Array[Node3D] = []
var _flag_nodes: Array[MeshInstance3D] = []

var ship_marker: MeshInstance3D
var target_ring: MeshInstance3D
var ship_orbit_line: MeshInstance3D
var maneuver_orbit_line: MeshInstance3D
var patch_orbit_line: MeshInstance3D
var _patch_mat: StandardMaterial3D
var ca_bridge_line: MeshInstance3D
var commnet_line: MeshInstance3D
var _comm_mat: StandardMaterial3D

var maneuver_marker: MeshInstance3D
var ap_marker: MeshInstance3D
var pe_marker: MeshInstance3D

var _orbit_im: ImmediateMesh
var _maneuver_im: ImmediateMesh
var _patch_im: ImmediateMesh
var _ca_im: ImmediateMesh
var _comm_im: ImmediateMesh

# Cached live astrodynamics data shared cleanly with MapOverlay & Info Panel
var last_dom_body: CelestialBody
var last_target_body: CelestialBody
var last_ship_orb: Dictionary = {}
var last_maneuver_orb: Dictionary = {}
var last_an_dn: Dictionary = {}
var last_ca: Dictionary = {}
var last_patch: Dictionary = {}
var last_impact: Dictionary = {}
var last_dom_map_pos: Vector3 = Vector3.ZERO
var last_ship_map_pos: Vector3 = Vector3.ZERO


func setup(solar_system: SolarSystem) -> void:
	solar = solar_system
	visible = false

	map_camera = Camera3D.new()
	map_camera.name = "MapCamera"
	map_camera.fov = 52.0
	map_camera.near = 0.2
	map_camera.far = 2.0e7
	map_camera.cull_mask = MAP_LAYER
	add_child(map_camera)

	# Build each celestial body globe + label + 3-axis 3D SOI wireframe shell
	for bid in solar.body_order:
		var b: CelestialBody = solar.bodies[bid]
		var holder := Node3D.new()
		holder.name = "MapBody_" + bid
		add_child(holder)

		var r_vis: float = maxf(b.radius * MAP_SCALE, 2.2)
		holder.add_child(_make_globe(b, r_vis))

		var lbl := Label3D.new()
		lbl.text = b.display_name
		lbl.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		lbl.no_depth_test = true
		lbl.fixed_size = true
		lbl.pixel_size = 0.0012
		lbl.font_size = 24
		lbl.outline_size = 6
		lbl.modulate = b.map_color.lightened(0.25)
		lbl.position = Vector3(0.0, r_vis + 2.2, 0.0)
		lbl.offset = Vector2(0.0, 30.0)
		holder.add_child(lbl)

		if not b.is_star:
			var soi_wire := _make_soi_wireframe(b.soi_radius * MAP_SCALE, Color(b.map_color.r, b.map_color.g, b.map_color.b, 0.22))
			soi_wire.name = "SOIWire"
			holder.add_child(soi_wire)
			_soi_nodes[bid] = soi_wire

		body_nodes[bid] = holder

	# Build planetary & lunar orbital path rings parented to their parent body!
	for bid in solar.body_order:
		var b: CelestialBody = solar.bodies[bid]
		if b.parent_id != "" and body_nodes.has(b.parent_id):
			var orbit_ring := _make_circle_mesh(b.orbit_radius * MAP_SCALE, Color(b.map_color.r, b.map_color.g, b.map_color.b, 0.55),
					1440 if b.parent_id == "solis" else 128)
			orbit_ring.name = "OrbitRing_" + bid
			body_nodes[b.parent_id].add_child(orbit_ring)
			_orbit_ring_nodes[bid] = orbit_ring

	# Build system-wide protoplanetary debris belts (Inner Rocky Asteroid Belt & Cold Outer Ice Ring!)
	if body_nodes.has("solis"):
		var sol_node: Node3D = body_nodes["solis"]
		for belt in solar.belts:
			var bn := _make_system_belt(belt)
			sol_node.add_child(bn)
			_belt_nodes.append(bn)

	# Rocket Marker (bright cyan sphere)
	ship_marker = MeshInstance3D.new()
	var shm := SphereMesh.new()
	shm.radius = 0.55
	shm.height = 1.1
	ship_marker.mesh = shm
	var shmat := StandardMaterial3D.new()
	shmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	shmat.albedo_color = Color(0.22, 0.96, 1.0)
	shmat.no_depth_test = true
	ship_marker.material_override = shmat
	add_child(ship_marker)

	# Target Selection Ring (Magenta!)
	target_ring = _make_circle_mesh(16.0, Color(1.0, 0.25, 0.88, 0.95), 48)
	add_child(target_ring)

	# 1. Live Keplerian Predicted Orbit Trajectory Line (Cyan)
	ship_orbit_line = MeshInstance3D.new()
	_orbit_im = ImmediateMesh.new()
	ship_orbit_line.mesh = _orbit_im
	var lmat := StandardMaterial3D.new()
	lmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	lmat.albedo_color = Color(0.25, 0.92, 1.0)
	lmat.no_depth_test = true
	ship_orbit_line.material_override = lmat
	add_child(ship_orbit_line)

	# 2. Predicted Post-Burn Maneuver Trajectory Line (Amber-Gold!)
	maneuver_orbit_line = MeshInstance3D.new()
	_maneuver_im = ImmediateMesh.new()
	maneuver_orbit_line.mesh = _maneuver_im
	var mmat := StandardMaterial3D.new()
	mmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mmat.albedo_color = Color(1.0, 0.78, 0.22)
	mmat.no_depth_test = true
	maneuver_orbit_line.material_override = mmat
	add_child(maneuver_orbit_line)

	# 3. True 2nd-Patch Patched Conics Curve (Magenta Moon/Planet Encounter OR Violet Solar Escape!)
	patch_orbit_line = MeshInstance3D.new()
	_patch_im = ImmediateMesh.new()
	patch_orbit_line.mesh = _patch_im
	_patch_mat = StandardMaterial3D.new()
	_patch_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_patch_mat.albedo_color = Color(0.92, 0.36, 1.0)
	_patch_mat.no_depth_test = true
	patch_orbit_line.material_override = _patch_mat
	add_child(patch_orbit_line)

	# 4. Closest Approach 3D Separation Bridge (Orange)
	ca_bridge_line = MeshInstance3D.new()
	_ca_im = ImmediateMesh.new()
	ca_bridge_line.mesh = _ca_im
	var camat := StandardMaterial3D.new()
	camat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	camat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	camat.albedo_color = Color(1.0, 0.56, 0.16, 0.85)
	camat.no_depth_test = true
	ca_bridge_line.material_override = camat
	add_child(ca_bridge_line)

	# 5. Live 3D CommNet Radio Link Beam (Ship -> Terra Space Center)
	commnet_line = MeshInstance3D.new()
	_comm_im = ImmediateMesh.new()
	commnet_line.mesh = _comm_im
	_comm_mat = StandardMaterial3D.new()
	_comm_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_comm_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_comm_mat.albedo_color = Color(0.24, 0.96, 0.45, 0.78)
	_comm_mat.no_depth_test = true
	commnet_line.material_override = _comm_mat
	add_child(commnet_line)

	# Fallback 3D dots (automatically hidden when crisp interactive MapOverlay is active)
	maneuver_marker = _make_marker_dot("NODE", Color(1.0, 0.80, 0.20))
	ap_marker = _make_marker_dot("AP", Color(0.35, 0.85, 1.0))
	pe_marker = _make_marker_dot("PE", Color(1.0, 0.72, 0.22))
	add_child(maneuver_marker)
	add_child(ap_marker)
	add_child(pe_marker)

	for node in find_children("*", "VisualInstance3D", true, false):
		(node as VisualInstance3D).layers = MAP_LAYER


func _make_soi_wireframe(radius: float, col: Color) -> Node3D:
	var root_w := Node3D.new()
	var im := ImmediateMesh.new()
	var segs := 64
	# Equatorial XZ ring
	im.surface_begin(Mesh.PRIMITIVE_LINE_STRIP)
	for i in range(segs + 1):
		var a := TAU * float(i) / float(segs)
		im.surface_add_vertex(Vector3(cos(a) * radius, 0.0, -sin(a) * radius))
	im.surface_end()
	# Vertical XY meridian ring
	im.surface_begin(Mesh.PRIMITIVE_LINE_STRIP)
	for i in range(segs + 1):
		var a := TAU * float(i) / float(segs)
		im.surface_add_vertex(Vector3(cos(a) * radius, sin(a) * radius, 0.0))
	im.surface_end()
	# Vertical YZ meridian ring
	im.surface_begin(Mesh.PRIMITIVE_LINE_STRIP)
	for i in range(segs + 1):
		var a := TAU * float(i) / float(segs)
		im.surface_add_vertex(Vector3(0.0, sin(a) * radius, cos(a) * radius))
	im.surface_end()
	var mi := MeshInstance3D.new()
	mi.mesh = im
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_color = col
	mi.material_override = mat
	mi.layers = MAP_LAYER
	root_w.add_child(mi)
	return root_w


## Cycles Map Camera focus forward (+1 = Tab) or backward (-1 = Shift+Tab) through Ship + all celestial bodies!
func cycle_focus(dir: int) -> String:
	var seq: Array[String] = ["ship"]
	for bid in solar.body_order:
		seq.append(bid)
	var idx: int = seq.find(focus_body_id)
	if idx < 0:
		idx = 0
	idx = posmod(idx + dir, seq.size())
	var next_id: String = seq[idx]
	focus_body(next_id)
	return next_id


## Resets Map Camera focus directly back to active vessel (KSP Backspace hotkey!).
func reset_focus_to_ship() -> void:
	focus_body("ship")


## Returns currently focused body (or dominant_body when focused on "ship").
func get_focused_body(fallback_dom: CelestialBody) -> CelestialBody:
	if focus_body_id != "ship" and solar != null and solar.bodies.has(focus_body_id):
		return solar.bodies[focus_body_id]
	return fallback_dom


## Returns map-space 3D position & apparent visual radius of any celestial body for click picking!
func get_body_visual_info(bid: String) -> Dictionary:
	if not body_nodes.has(bid) or not solar.bodies.has(bid):
		return {"valid": false}
	var node: Node3D = body_nodes[bid]
	if not node.visible:
		return {"valid": false}
	var b: CelestialBody = solar.bodies[bid]
	var globe: Node3D = node.get_child(0)
	var base_r: float = maxf(b.radius * MAP_SCALE, 2.2)
	return {
		"valid": true,
		"pos": node.position,
		"vis_radius": base_r * globe.scale.x,
		"body": b,
	}


# Seen from one planet's neighbourhood, everything outside it is only a point of
# light, as far-off planets are. Focusing on the sun shows the whole system again.
func _shrink_far_bodies(focus_id: String) -> void:
	var centre: CelestialBody = solar.bodies[focus_id]
	if centre.parent_id != "" and centre.parent_id != "solis":
		centre = solar.bodies[centre.parent_id]
	for bid in solar.body_order:
		var b: CelestialBody = solar.bodies[bid]
		var node: Node3D = body_nodes[bid]
		var globe: Node3D = node.get_child(0)
		var label: Label3D = node.get_child(1)
		var far: bool = centre.id != "solis" and bid != centre.id and b.parent_id != centre.id
		node.visible = not (far and not b.is_star and b.parent_id != "solis")
		if centre.id == "solis" and not b.is_star and b.parent_id != "solis":
			node.visible = false
		var r_vis: float = maxf(b.radius * MAP_SCALE, 2.2)
		var shown := r_vis
		if centre.id == "solis" and not b.is_star:
			shown = maxf(r_vis, map_camera.position.distance_to(node.position) * 0.004)
		if far:
			var away := map_camera.position.distance_to(node.position)
			shown = minf(r_vis, away * (0.008 if b.is_star else 0.0022))
		globe.scale = Vector3.ONE * (shown / r_vis)
		label.position.y = shown + (0.0 if far else 2.2)
		label.font_size = 17 if far else 24
		label.modulate.a = 0.65 if far else 1.0

		# Respect KSP layer toggles (SOI wireframes & orbital path rings!)
		if _soi_nodes.has(bid):
			(_soi_nodes[bid] as Node3D).visible = (not far) and show_soi
		if _orbit_ring_nodes.has(bid):
			var ring_n: Node3D = _orbit_ring_nodes[bid]
			if b.parent_id == "solis":
				ring_n.visible = (centre.id == "solis") and show_orbits
			else:
				ring_n.visible = (not far) and show_orbits
		if b.is_star:
			for bn in _belt_nodes:
				bn.visible = (centre.id == "solis") and show_orbits


# A lit, coloured globe for the chart; the sun itself just glows
func _make_globe(b: CelestialBody, r: float) -> Node3D:
	var sm := SphereMesh.new()
	sm.radius = r
	sm.height = r * 2.0
	sm.radial_segments = 96
	sm.rings = 64
	var globe := MeshInstance3D.new()
	if b.is_star:
		var sun_mat := ShaderMaterial.new()
		sun_mat.shader = load("res://assets/shaders/sun_corona.gdshader")
		sun_mat.set_shader_parameter("surface", load("res://assets/textures/planet/sun.jpg"))
		if b.subtitle != "G-Type Yellow Star":
			sun_mat.set_shader_parameter("tint", b.color_peak)
			sun_mat.set_shader_parameter("tint_mix", 1.0)
		globe.mesh = sm
		globe.material_override = sun_mat
		globe.add_child(PlanetRenderer.make_sun_glow(r))
		return globe

	var mat := ShaderMaterial.new()
	mat.shader = load("res://assets/shaders/map_planet.gdshader")
	mat.set_shader_parameter("air_color", b.atmo_color)
	mat.set_shader_parameter("air", 1.0 if b.has_atmosphere else 0.0)
	var other: String = PlanetRenderer.GROUND_PICTURES.get(b.id, "")
	if b.id == "terra" and ResourceLoader.exists(PlanetRenderer.TERRA_GROUND) \
			and ResourceLoader.exists(PlanetRenderer.TERRA_CLOUDY):
		mat.set_shader_parameter("ground_map", load(PlanetRenderer.TERRA_GROUND))
		mat.set_shader_parameter("cloudy_map", load(PlanetRenderer.TERRA_CLOUDY))
		mat.set_shader_parameter("has_map", true)
		mat.set_shader_parameter("has_clouds", true)
		globe.mesh = sm
	elif b.painted_map != null:
		mat.set_shader_parameter("ground_map", b.painted_map)
		mat.set_shader_parameter("has_map", true)
		globe.mesh = sm
	elif other != "" and ResourceLoader.exists(other):
		mat.set_shader_parameter("ground_map", load(other))
		mat.set_shader_parameter("has_map", true)
		globe.mesh = sm
	else:
		var arrays := sm.get_mesh_arrays()
		var colors := PackedColorArray()
		for v: Vector3 in arrays[Mesh.ARRAY_VERTEX]:
			var u := v.normalized()
			colors.append(b.get_surface_color(u, b.get_terrain_height(u)))
		arrays[Mesh.ARRAY_COLOR] = colors
		var am := ArrayMesh.new()
		am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		globe.mesh = am
	globe.material_override = mat
	_lit_mats[b.id] = [mat]
	if b.id == "terra":
		var lights := PlanetRenderer.make_aurora(r)
		globe.add_child(lights)
		_auroras[b.id] = lights

	if b.has_atmosphere:
		var halo := MeshInstance3D.new()
		var hm := SphereMesh.new()
		var atmo_ratio: float = clampf((b.atmo_height / maxf(b.radius, 1.0)) * 0.34, 0.045, 0.145)
		hm.radius = r * (1.0 + atmo_ratio)
		hm.height = hm.radius * 2.0
		hm.radial_segments = 64
		hm.rings = 32
		halo.mesh = hm
		var glow := ShaderMaterial.new()
		glow.shader = load("res://assets/shaders/map_glow.gdshader")
		glow.set_shader_parameter("air_color", b.atmo_color)
		glow.set_shader_parameter("air_density", clampf(b.atmo_density_sl / 1.225, 0.15, 2.2))
		halo.material_override = glow
		globe.add_child(halo)
		_lit_mats[b.id].append(glow)

	if b.has_ring:
		var r_pair := PlanetRenderer.make_planetary_ring(b, r)
		var ring_mi: MeshInstance3D = r_pair[0]
		var ring_mat: ShaderMaterial = r_pair[1]
		globe.add_child(ring_mi)
		_ring_mats[b.id] = {"mat": ring_mat, "base_r": r, "globe": globe}
	return globe


func _make_system_belt(belt: Dictionary) -> Node3D:
	var holder := Node3D.new()
	holder.name = "Belt_" + str(belt.get("kind", "belt"))
	var r_in: float = float(belt.get("inner_m", 1.0e8)) * MAP_SCALE
	var r_out: float = float(belt.get("outer_m", 1.5e8)) * MAP_SCALE
	var col: Color = belt.get("color", Color(0.68, 0.56, 0.44))
	var scol: Color = belt.get("speck_color", Color(0.95, 0.86, 0.74))

	var disk := MeshInstance3D.new()
	disk.mesh = PlanetRenderer.build_annulus_mesh(r_in, r_out, 192)
	var mat := ShaderMaterial.new()
	mat.shader = load("res://assets/shaders/system_belt.gdshader")
	mat.set_shader_parameter("inner_radius", r_in)
	mat.set_shader_parameter("outer_radius", r_out)
	mat.set_shader_parameter("belt_color", col)
	mat.set_shader_parameter("speck_color", scol)
	mat.set_shader_parameter("opacity", float(belt.get("opacity", 0.30)))
	mat.set_shader_parameter("seed_val", float(belt.get("seed", 11.0)))
	mat.render_priority = -1
	disk.material_override = mat
	disk.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	holder.add_child(disk)

	var mm_inst := MultiMeshInstance3D.new()
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	var rock := SphereMesh.new()
	rock.radius = 1.0
	rock.height = 1.6
	rock.radial_segments = 6
	rock.rings = 3
	mm.mesh = rock
	mm.instance_count = 360
	var rng := RandomNumberGenerator.new()
	rng.seed = int(float(belt.get("seed", 11.0)) * 1000.0)
	var span := maxf(r_out - r_in, 1000.0)
	var dot_size := clampf(span * 0.012, 120.0, 2600.0)
	for i in 360:
		var u := (rng.randf() + rng.randf()) * 0.5
		var rad := lerpf(r_in, r_out, u)
		var ang := rng.randf() * TAU
		var y_off := (rng.randf() - 0.5) * span * 0.08
		var sc := dot_size * rng.randf_range(0.45, 1.55)
		var b_mat := Basis.from_euler(Vector3(rng.randf() * TAU, rng.randf() * TAU, rng.randf() * TAU)).scaled(Vector3(sc, sc * 0.72, sc * 1.15))
		mm.set_instance_transform(i, Transform3D(b_mat, Vector3(cos(ang) * rad, y_off, -sin(ang) * rad)))
		mm.set_instance_color(i, col.lerp(scol, rng.randf_range(0.25, 0.95)))
	mm_inst.multimesh = mm
	var rmat := StandardMaterial3D.new()
	rmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	rmat.vertex_color_use_as_albedo = true
	mm_inst.material_override = rmat
	mm_inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	holder.add_child(mm_inst)
	return holder


func _make_marker_dot(tag: String, col: Color) -> MeshInstance3D:
	var m := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 0.85
	sm.height = 1.7
	m.mesh = sm
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = col
	mat.no_depth_test = true
	m.material_override = mat
	var l := Label3D.new()
	l.text = tag
	l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	l.no_depth_test = true
	l.fixed_size = true
	l.pixel_size = 0.001
	l.font_size = 20
	l.modulate = col
	l.position = Vector3(0.0, 1.8, 0.0)
	m.add_child(l)
	m.visible = false
	return m


func _make_circle_mesh(radius: float, col: Color, segs: int = 96) -> MeshInstance3D:
	var im := ImmediateMesh.new()
	im.surface_begin(Mesh.PRIMITIVE_LINE_STRIP)
	for i in range(segs + 1):
		var a: float = TAU * float(i) / float(segs)
		im.surface_add_vertex(Vector3(cos(a) * radius, 0.0, -sin(a) * radius))
	im.surface_end()
	var mi := MeshInstance3D.new()
	mi.mesh = im
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_color = col
	mi.material_override = mat
	return mi


func set_active(enable: bool) -> void:
	active = enable
	visible = enable
	if active:
		map_camera.make_current()


func focus_body(bid: String) -> void:
	focus_body_id = bid
	if bid == "solis":
		cam_dist = 1.1e6
	elif bid == "ship":
		cam_dist = 95.0
	elif solar.bodies.has(bid) and solar.bodies[bid].is_gas:
		cam_dist = 600.0
	elif bid == "terra" or bid == "nehal":
		cam_dist = 320.0
	elif bid == "luna" or bid == "laiba":
		cam_dist = 42.0
	else:
		cam_dist = 140.0


func _declutter_labels(dominant: CelestialBody, target_body: CelestialBody) -> void:
	var order: Array = []
	if solar.bodies.has(focus_body_id):
		order.append(focus_body_id)
	if target_body != null:
		order.append(target_body.id)
	order.append(dominant.id)
	order.append("solis")
	order.append_array(solar.body_order)
	var k: float = 0.0012 * map_camera.get_viewport().get_visible_rect().size.y / (2.0 * tan(deg_to_rad(map_camera.fov) * 0.5))
	var taken: Array[Rect2] = []
	var seen := {}
	for bid in order:
		if seen.has(bid) or not body_nodes.has(bid):
			continue
		seen[bid] = true
		var node: Node3D = body_nodes[bid]
		var label: Label3D = node.get_child(1)
		label.visible = false
		var at: Vector3 = label.global_position
		if not node.visible or map_camera.is_position_behind(at):
			continue
		var size := Vector2(label.text.length() * label.font_size * 0.55, label.font_size * 1.2) * k
		var mid: Vector2 = map_camera.unproject_position(at) - Vector2(0.0, label.offset.y * k)
		var box := Rect2(mid - size * 0.5, size)
		if not taken.any(func(other: Rect2): return other.intersects(box)):
			taken.append(box)
			label.visible = true


func update_map(
		ship_pos_d: PackedFloat64Array,
		dominant: CelestialBody,
		target_body: CelestialBody,
		orb: Dictionary,
		maneuver_orb: Dictionary = {},
		maneuver_rel_pos: Vector3 = Vector3.ZERO,
		sim_time: float = 0.0,
		maneuver_time_s: float = -1.0,
		comm_strength: float = 1.0,
		comm_occluded: bool = false,
		planted_flags: Array = []) -> void:
	if not active:
		return

	last_dom_body = dominant
	last_target_body = target_body
	last_ship_orb = orb
	last_maneuver_orb = maneuver_orb

	var origin: PackedFloat64Array = ship_pos_d
	if focus_body_id != "ship" and solar.bodies.has(focus_body_id):
		origin = solar.bodies[focus_body_id].pos_d
	current_origin_d = origin.duplicate()

	map_camera.near = maxf(cam_dist * 0.002, 0.2)
	map_camera.far = cam_dist * 30.0 + 4000.0

	for bid in solar.body_order:
		var b: CelestialBody = solar.bodies[bid]
		var node: Node3D = body_nodes[bid]
		node.position = OrbitalMath.to_vec3(OrbitalMath.sub64(b.pos_d, origin)) * MAP_SCALE
		if _lit_mats.has(bid):
			var to_sun := OrbitalMath.to_vec3(solar.bodies["solis"].pos_d) - OrbitalMath.to_vec3(b.pos_d)
			for m: ShaderMaterial in _lit_mats[bid]:
				m.set_shader_parameter("sun_dir", to_sun.normalized())
				m.set_shader_parameter("pole_turn", PlanetRenderer.pole_turn(b))
			if _auroras.has(bid):
				PlanetRenderer.aim_aurora(_auroras[bid], PlanetRenderer.pole_turn(b), to_sun.normalized())
		if _ring_mats.has(bid):
			var rd: Dictionary = _ring_mats[bid]
			var rmat: ShaderMaterial = rd["mat"]
			var gnode: Node3D = rd["globe"]
			var to_sun_r := (OrbitalMath.to_vec3(solar.bodies["solis"].pos_d) - OrbitalMath.to_vec3(b.pos_d)).normalized()
			rmat.set_shader_parameter("sun_dir", to_sun_r)
			rmat.set_shader_parameter("planet_center", node.position)
			rmat.set_shader_parameter("planet_radius", float(rd["base_r"]) * gnode.scale.x)

	var ship_map_pos := OrbitalMath.to_vec3(OrbitalMath.sub64(ship_pos_d, origin)) * MAP_SCALE
	last_ship_map_pos = ship_map_pos
	ship_marker.position = ship_map_pos
	var marker_sc: float = clampf(cam_dist * 0.0085, 0.65, 9.0)
	ship_marker.scale = Vector3(marker_sc, marker_sc, marker_sc)

	if target_body != null:
		target_ring.visible = true
		target_ring.position = OrbitalMath.to_vec3(OrbitalMath.sub64(target_body.pos_d, origin)) * MAP_SCALE
		var tr_sc: float = maxf(target_body.radius * MAP_SCALE * 1.65, cam_dist * 0.03) / 16.0
		target_ring.scale = Vector3(tr_sc, tr_sc, tr_sc)
	else:
		target_ring.visible = false

	# 1. Redraw Live Keplerian Orbit Line (Cyan)
	_orbit_im.clear_surfaces()
	var dom_pos := OrbitalMath.to_vec3(OrbitalMath.sub64(dominant.pos_d, origin)) * MAP_SCALE
	last_dom_map_pos = dom_pos
	var pts := OrbitalMath.sample_orbit_points(orb, dominant.soi_radius, dominant.radius, 128)
	if pts.size() >= 2:
		_orbit_im.surface_begin(Mesh.PRIMITIVE_LINE_STRIP)
		for pt in pts:
			_orbit_im.surface_add_vertex(dom_pos + pt * MAP_SCALE)
		_orbit_im.surface_end()

	# 2. Redraw Post-Burn Maneuver Trajectory Line (Amber-Gold)
	_maneuver_im.clear_surfaces()
	var has_man: bool = maneuver_orb.get("valid", false)
	if has_man:
		var mpts := OrbitalMath.sample_orbit_points(maneuver_orb, dominant.soi_radius, dominant.radius, 128)
		if mpts.size() >= 2:
			_maneuver_im.surface_begin(Mesh.PRIMITIVE_LINE_STRIP)
			for pt in mpts:
				_maneuver_im.surface_add_vertex(dom_pos + pt * MAP_SCALE)
			_maneuver_im.surface_end()

	# 3. Compute Live KSP Astrodynamics: Impact, AN/DN, Closest Approach & 2nd-Patch Patched Conics!
	# When a maneuver node is planned, evaluate AN/DN, CA & Patched Conics on the POST-MANEUVER orbit so
	# dragging the 6-axis maneuver handles lets you dial in Luna/Ares encounters LIVE on the map!
	var eval_orb: Dictionary = maneuver_orb if has_man else orb
	var eval_t0: float = maneuver_time_s if (has_man and maneuver_time_s >= sim_time) else sim_time

	last_impact = OrbitalMath.compute_impact_point(orb, dominant.mu, dominant.radius)
	if target_body != null and target_body != dominant and eval_orb.get("valid", false):
		# Target orbital plane normal: all moons/planets orbit in the XZ plane (+Y normal)!
		last_an_dn = OrbitalMath.compute_an_dn(eval_orb, dominant.mu, Vector3.UP, dominant.radius, dominant.soi_radius)
		last_ca = OrbitalMath.compute_closest_approach(eval_orb, dominant, target_body, eval_t0)
	else:
		last_an_dn = {"valid": false}
		last_ca = {"valid": false}

	last_patch = OrbitalMath.compute_patched_conics(eval_orb, dominant, solar, target_body, eval_t0)

	# 4. Draw 2nd-Patch Patched Conics Curve (KSP Conic Mode 3: drawn relative to target/parent globe!)
	_patch_im.clear_surfaces()
	if last_patch.get("has_patch", false):
		var p_body: CelestialBody = last_patch["patch_body"]
		var p_orb: Dictionary = last_patch["patch_orb"]
		var is_enc: bool = str(last_patch.get("kind", "")) == "ENCOUNTER"
		_patch_mat.albedo_color = Color(0.95, 0.36, 1.0) if is_enc else Color(0.45, 0.62, 1.0)
		var p_anchor: Vector3 = OrbitalMath.to_vec3(OrbitalMath.sub64(p_body.pos_d, origin)) * MAP_SCALE
		var p_pts := OrbitalMath.sample_orbit_points(p_orb, p_body.soi_radius, p_body.radius, 96)
		if p_pts.size() >= 2:
			_patch_im.surface_begin(Mesh.PRIMITIVE_LINE_STRIP)
			for pt in p_pts:
				_patch_im.surface_add_vertex(p_anchor + pt * MAP_SCALE)
			_patch_im.surface_end()

	# 5. Draw Closest Approach Orange Separation Bridge Line!
	_ca_im.clear_surfaces()
	if show_nodes and last_ca.get("valid", false) and not bool(last_ca.get("has_encounter", false)):
		var sp_w: Vector3 = dom_pos + (last_ca["ship_pos_rel"] as Vector3) * MAP_SCALE
		var tp_w: Vector3 = dom_pos + (last_ca["target_pos_rel"] as Vector3) * MAP_SCALE
		_ca_im.surface_begin(Mesh.PRIMITIVE_LINES)
		_ca_im.surface_add_vertex(sp_w)
		_ca_im.surface_add_vertex(tp_w)
		_ca_im.surface_end()

	# 6. Draw Live 3D CommNet Radio Link Beam (Ship -> Terra Space Center!)
	_comm_im.clear_surfaces()
	var terra_b: CelestialBody = solar.get_body("terra")
	if show_commnet and terra_b != null:
		var ksc_d := OrbitalMath.add64(terra_b.pos_d, OrbitalMath.v64(0.0, terra_b.radius, 0.0))
		var ksc_map := OrbitalMath.to_vec3(OrbitalMath.sub64(ksc_d, origin)) * MAP_SCALE
		if comm_occluded or comm_strength <= 0.01:
			_comm_mat.albedo_color = Color(0.95, 0.25, 0.22, 0.42)
		elif comm_strength < 0.55:
			_comm_mat.albedo_color = Color(1.0, 0.72, 0.18, 0.72)
		else:
			_comm_mat.albedo_color = Color(0.22, 0.96, 0.48, 0.80)
		_comm_im.surface_begin(Mesh.PRIMITIVE_LINES)
		_comm_im.surface_add_vertex(ship_map_pos)
		_comm_im.surface_add_vertex(ksc_map)
		_comm_im.surface_end()

	# 7. Sync Planted Planetary Flags on the Map Globe
	_sync_flag_markers(planted_flags, origin)

	# Fallback 3D marker dots only if 2D interactive MapOverlay is disabled
	if overlay_handles_markers:
		ap_marker.visible = false
		pe_marker.visible = false
		maneuver_marker.visible = false
	else:
		if has_man and maneuver_rel_pos.length() > 1.0:
			var nm_sc: float = clampf(cam_dist * 0.008, 0.55, 6.5)
			maneuver_marker.visible = true
			maneuver_marker.position = dom_pos + maneuver_rel_pos * MAP_SCALE
			maneuver_marker.scale = Vector3(nm_sc, nm_sc, nm_sc)
			(maneuver_marker.get_child(0) as Node3D).scale = Vector3.ONE / nm_sc
		else:
			maneuver_marker.visible = false
		if orb.get("valid", false) and cam_dist < 3000.0:
			var msc: float = clampf(cam_dist * 0.007, 0.5, 6.0)
			if is_finite(orb["ap_alt"]) and orb["ap_alt"] > 250.0 and float(orb["r_ap"]) <= dominant.soi_radius * 1.02:
				ap_marker.visible = true
				ap_marker.position = dom_pos + orb["ap_pos"] * MAP_SCALE
				ap_marker.scale = Vector3(msc, msc, msc)
				(ap_marker.get_child(0) as Node3D).scale = Vector3.ONE / msc
			else:
				ap_marker.visible = false
			if float(orb["pe_alt"]) >= 0.0:
				pe_marker.visible = true
				pe_marker.position = dom_pos + orb["pe_pos"] * MAP_SCALE
				pe_marker.scale = Vector3(msc, msc, msc)
				(pe_marker.get_child(0) as Node3D).scale = Vector3.ONE / msc
			else:
				pe_marker.visible = false
		else:
			ap_marker.visible = false
			pe_marker.visible = false

	# Update Map Orbit Camera around focus body or ship
	var focus_pos: Vector3 = ship_map_pos
	if focus_body_id != "ship" and body_nodes.has(focus_body_id):
		focus_pos = body_nodes[focus_body_id].position
	var horiz: float = cos(cam_pitch) * cam_dist
	var offset := Vector3(sin(cam_yaw) * horiz, -sin(cam_pitch) * cam_dist, cos(cam_yaw) * horiz)
	map_camera.position = focus_pos + offset
	map_camera.look_at(focus_pos, Vector3.UP)

	_shrink_far_bodies(focus_body_id if body_nodes.has(focus_body_id) else dominant.id)
	_declutter_labels(dominant, target_body)


func _sync_flag_markers(planted_flags: Array, origin: PackedFloat64Array) -> void:
	while _flag_nodes.size() < planted_flags.size():
		var fm := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3(0.6, 0.9, 0.15)
		fm.mesh = bm
		var mat := StandardMaterial3D.new()
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.albedo_color = Color(0.28, 0.85, 1.0)
		mat.no_depth_test = true
		fm.material_override = mat
		fm.layers = MAP_LAYER
		add_child(fm)
		_flag_nodes.append(fm)
	for i in range(_flag_nodes.size()):
		var fn := _flag_nodes[i]
		if i < planted_flags.size() and show_flags:
			var fl: Dictionary = planted_flags[i]
			var fb: CelestialBody = fl["body"]
			var nrm: Vector3 = fl["normal"]
			var f_d := OrbitalMath.add64(fb.pos_d, OrbitalMath.v64(nrm.x * fb.radius, nrm.y * fb.radius, nrm.z * fb.radius))
			fn.position = OrbitalMath.to_vec3(OrbitalMath.sub64(f_d, origin)) * MAP_SCALE
			var sc := clampf(cam_dist * 0.008, 0.5, 4.0)
			fn.scale = Vector3(sc, sc, sc)
			fn.visible = true
		else:
			fn.visible = false
