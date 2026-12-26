class_name MapView
extends Node3D

## Interactive 3D Solar System Orbital Map View [M]!
## Displays Solis, all 5 planets/moons, circular planetary orbits, SOI shells,
## the rocket's live Keplerian predicted orbit ellipse/hyperbola with AP & PE markers,
## and Target highlight ring!

const MAP_SCALE: float = 0.001 # 1 map unit = 1,000 meters (1 km)

var solar: SolarSystem
var active: bool = false
var map_camera: Camera3D

var focus_body_id: String = "terra"
var cam_yaw: float = 0.65
var cam_pitch: float = -0.58
var cam_dist: float = 160.0

var body_nodes: Dictionary = {} # id -> Node3D
var ship_marker: MeshInstance3D
var target_ring: MeshInstance3D
var ship_orbit_line: MeshInstance3D
var ap_marker: MeshInstance3D
var pe_marker: MeshInstance3D
var _orbit_im: ImmediateMesh


func setup(solar_system: SolarSystem) -> void:
	solar = solar_system
	visible = false

	map_camera = Camera3D.new()
	map_camera.name = "MapCamera"
	map_camera.fov = 52.0
	map_camera.near = 0.2
	map_camera.far = 6000.0
	add_child(map_camera)

	# Build each celestial body icon + orbit ring + faint SOI halo
	for bid in solar.body_order:
		var b: CelestialBody = solar.bodies[bid]
		var holder := Node3D.new()
		holder.name = "MapBody_" + bid
		add_child(holder)

		var sph := MeshInstance3D.new()
		var sm := SphereMesh.new()
		# Slightly exaggerated radius when zoomed out so planets are easy to see, accurate scale close up
		var r_vis: float = maxf(b.radius * MAP_SCALE, 2.2)
		sm.radius = r_vis
		sm.height = r_vis * 2.0
		sm.radial_segments = 24
		sm.rings = 12
		sph.mesh = sm
		var mat := StandardMaterial3D.new()
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.albedo_color = b.map_color
		if b.is_star:
			mat.emission_enabled = true
			mat.emission = Color(1.0, 0.86, 0.35)
			mat.emission_energy_multiplier = 2.0
		sph.material_override = mat
		holder.add_child(sph)

		# 3D floating name label above each planet!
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
		holder.add_child(lbl)

		# Faint SOI ring around non-star bodies
		if not b.is_star:
			var soi_ring := _make_circle_mesh(b.soi_radius * MAP_SCALE, Color(b.map_color.r, b.map_color.g, b.map_color.b, 0.24), 64)
			holder.add_child(soi_ring)

		body_nodes[bid] = holder

	# Build planetary orbital path rings parented to their parent body!
	for bid in solar.body_order:
		var b: CelestialBody = solar.bodies[bid]
		if b.parent_id != "" and body_nodes.has(b.parent_id):
			var orbit_ring := _make_circle_mesh(b.orbit_radius * MAP_SCALE, Color(b.map_color.r, b.map_color.g, b.map_color.b, 0.55), 128)
			body_nodes[b.parent_id].add_child(orbit_ring)

	# Rocket Marker (bright pulsing cyan octahedron/sphere)
	ship_marker = MeshInstance3D.new()
	var shm := SphereMesh.new()
	shm.radius = 1.15
	shm.height = 2.3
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

	# Live Keplerian Predicted Orbit Trajectory Line
	ship_orbit_line = MeshInstance3D.new()
	_orbit_im = ImmediateMesh.new()
	ship_orbit_line.mesh = _orbit_im
	var lmat := StandardMaterial3D.new()
	lmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	lmat.albedo_color = Color(0.25, 0.92, 1.0)
	lmat.no_depth_test = true
	ship_orbit_line.material_override = lmat
	add_child(ship_orbit_line)

	# AP & PE Markers
	ap_marker = _make_marker_dot("AP", Color(0.35, 0.85, 1.0))
	pe_marker = _make_marker_dot("PE", Color(1.0, 0.72, 0.22))
	add_child(ap_marker)
	add_child(pe_marker)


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
	l.pixel_size = 0.002
	l.font_size = 24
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
		cam_dist = 820.0
	elif bid == "terra":
		cam_dist = 135.0
	elif bid == "luna":
		cam_dist = 38.0
	else:
		cam_dist = 95.0


func update_map(ship_pos_d: PackedFloat64Array, dominant: CelestialBody,
		target_body: CelestialBody, orb: Dictionary) -> void:
	if not active:
		return

	# Position all bodies at MAP_SCALE
	for bid in solar.body_order:
		var b: CelestialBody = solar.bodies[bid]
		var node: Node3D = body_nodes[bid]
		node.position = OrbitalMath.to_vec3(b.pos_d) * MAP_SCALE

	var ship_map_pos := OrbitalMath.to_vec3(ship_pos_d) * MAP_SCALE
	ship_marker.position = ship_map_pos
	var marker_sc: float = clampf(cam_dist * 0.0085, 0.65, 9.0)
	ship_marker.scale = Vector3(marker_sc, marker_sc, marker_sc)

	if target_body != null:
		target_ring.visible = true
		target_ring.position = OrbitalMath.to_vec3(target_body.pos_d) * MAP_SCALE
		var tr_sc: float = maxf(target_body.radius * MAP_SCALE * 1.65, cam_dist * 0.03) / 16.0
		target_ring.scale = Vector3(tr_sc, tr_sc, tr_sc)
	else:
		target_ring.visible = false

	# Redraw live Keplerian predicted trajectory
	_orbit_im.clear_surfaces()
	var dom_pos := OrbitalMath.to_vec3(dominant.pos_d) * MAP_SCALE
	var pts := OrbitalMath.sample_orbit_points(orb, dominant.soi_radius, dominant.radius, 96)
	if pts.size() >= 2:
		_orbit_im.surface_begin(Mesh.PRIMITIVE_LINE_STRIP)
		for pt in pts:
			_orbit_im.surface_add_vertex(dom_pos + pt * MAP_SCALE)
		_orbit_im.surface_end()

	if orb.get("valid", false):
		var msc: float = clampf(cam_dist * 0.007, 0.5, 6.0)
		if is_finite(orb["ap_alt"]) and orb["ap_alt"] > 0.0:
			ap_marker.visible = true
			ap_marker.position = dom_pos + orb["ap_pos"] * MAP_SCALE
			ap_marker.scale = Vector3(msc, msc, msc)
		else:
			ap_marker.visible = false

		if orb["pe_alt"] > -dominant.radius * 0.9:
			pe_marker.visible = true
			pe_marker.position = dom_pos + orb["pe_pos"] * MAP_SCALE
			pe_marker.scale = Vector3(msc, msc, msc)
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
