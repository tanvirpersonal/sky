extends Node3D
# Colossal 120m x 140m x 116m Mega-VAB Architectural Framing:
# Single-draw-call MultiMesh yellow lattice gantry towers, warm aviation bulbs,
# crisp LED work-light bars, recessed ceiling luminaire grids, elevation stencils,
# and dramatic 3-point hero rocket spotlights.

const YELLOW := Color(0.86, 0.62, 0.06)

var _beam_mesh := BoxMesh.new()
var _beams: Array[Transform3D] = []
var _lamps: Array[Transform3D] = []
var _strips: Array[Transform3D] = []


func _ready() -> void:
	for side in [-1.0, 1.0]:
		# Outer perimeter monumental yellow lattice service spires (X = +-52.0m, 102m tall!)
		for z in [-48.0, -16.0, 16.0, 48.0]:
			_tower(Vector3(side * 52.0, 0.0, z), 1.65, 100.0, false)
		# Inner KSP2-style mid-ground yellow lattice access towers (X = +-41.5m -> outside curved platform rings, 83m clear canyon!)
		for z in [-28.0, 24.0]:
			_tower(Vector3(side * 41.5, 0.0, z), 1.45, 92.0, true)
		# Horizontal gantry longitudinal tie-beams & safety rails connecting outer spires along entire 100m depth
		for y in [18.0, 34.0, 50.0, 66.0, 80.0, 92.0]:
			_beam(Vector3(side * 50.2, y, -48.0), Vector3(side * 50.2, y, 48.0), 0.34)
			_beam(Vector3(side * 50.2, y + 1.15, -48.0), Vector3(side * 50.2, y + 1.15, 48.0), 0.09)
			_beam(Vector3(side * 41.5, y, -28.0), Vector3(side * 52.0, y, -28.0), 0.28)
			_beam(Vector3(side * 41.5, y,  24.0), Vector3(side * 52.0, y,  24.0), 0.28)
		# Crisp horizontal perimeter wall LED work-light strips
		for z in [-40.0, -16.0, 8.0, 32.0, 54.0]:
			for y in [10.0, 24.0, 40.0, 56.0, 72.0]:
				_strips.append(Transform3D(Basis.from_scale(Vector3(0.18, 0.30, 5.8)), Vector3(side * 59.3, y, z)))

	_batch(_beams, _steel(YELLOW))
	_batch(_lamps, _glow(Color(1.0, 0.78, 0.24), 4.4))
	_batch(_strips, _glow(Color(0.92, 0.97, 1.0), 5.0))
	_add_ceiling_light_banks()
	_add_elevation_signage()
	_add_key_light()


# Four steel corner posts with crossed X-bracing, warm golden aviation node bulbs & horizontal LED bars
func _tower(at: Vector3, r: float = 1.45, height_m: float = 96.0, with_led_bars: bool = false) -> void:
	var corners := [Vector3(-r, 0, -r), Vector3(r, 0, -r), Vector3(r, 0, r), Vector3(-r, 0, r)]
	for c in corners:
		_beam(at + c, at + c + Vector3(0, height_m, 0), 0.26)
	var inward := -signf(at.x)
	var bay_h := 5.0
	var levels := int(height_m / bay_h)
	for level in levels:
		var y := level * bay_h
		for i in 4:
			var a: Vector3 = at + corners[i] + Vector3(0, y, 0)
			var b: Vector3 = at + corners[(i + 1) % 4] + Vector3(0, y, 0)
			_beam(a, b, 0.13)
			_beam(a, b + Vector3(0, bay_h, 0), 0.085)
			_beam(b, a + Vector3(0, bay_h, 0), 0.085)
		if level >= 1 and level <= levels - 2 and level % 2 == 1:
			# Warm golden node bulbs along inward lattice edges (signature KSP2 VAB depth rhythm!)
			_lamps.append(Transform3D(Basis.from_scale(Vector3(0.28, 0.28, 0.28)), at + Vector3(inward * (r + 0.18), y, r)))
			_lamps.append(Transform3D(Basis.from_scale(Vector3(0.28, 0.28, 0.28)), at + Vector3(inward * (r + 0.18), y, -r)))
		if with_led_bars and level in [2, 5, 8, 11, 14]:
			# Bright horizontal white LED work-light bar spanning the lattice bay
			_strips.append(Transform3D(Basis.from_scale(Vector3(2.8, 0.22, 0.22)), at + Vector3(0.0, y - 1.6, r + 0.16)))
			_strips.append(Transform3D(Basis.from_scale(Vector3(0.22, 0.22, 2.8)), at + Vector3(inward * (r + 0.18), y - 1.6, 0.0)))


func _beam(a: Vector3, b: Vector3, thick: float) -> void:
	var d := b - a
	var up := d.normalized()
	var side := up.cross(Vector3.FORWARD if absf(up.z) < 0.9 else Vector3.RIGHT).normalized()
	var basis := Basis(side * thick, d, side.cross(up).normalized() * thick)
	_beams.append(Transform3D(basis, (a + b) * 0.5))


func _batch(list: Array[Transform3D], material: Material) -> void:
	if list.is_empty():
		return
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = _beam_mesh
	mm.instance_count = list.size()
	for i in list.size():
		mm.set_instance_transform(i, list[i])
	var node := MultiMeshInstance3D.new()
	node.multimesh = mm
	node.material_override = material
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(node)


func _steel(colour: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = colour
	m.metallic = 0.48
	m.roughness = 0.36
	m.clearcoat_enabled = true
	m.clearcoat = 0.38
	m.clearcoat_roughness = 0.18
	m.emission_enabled = true
	m.emission = colour
	m.emission_energy_multiplier = 0.03
	return m


func _glow(colour: Color, energy: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = colour
	m.emission_enabled = true
	m.emission = colour
	m.emission_energy_multiplier = energy
	return m


func _add_ceiling_light_banks() -> void:
	# Sealed indoor high-bay recessed cathedral ceiling LED light banks at Y = 115.1m (zero outside sky!)
	var shader := Shader.new()
	shader.code = """shader_type spatial;
render_mode unshaded, cull_disabled;
void fragment() {
	vec2 pane = abs(fract(UV * vec2(8.0, 22.0)) - 0.5);
	float frame = step(0.36, max(pane.x, pane.y));
	float falloff = 1.0 - dot(pane, pane) * 1.45;
	ALBEDO = mix(vec3(1.50, 1.58, 1.68) * falloff, vec3(0.03, 0.04, 0.05), frame);
}"""
	var mat := ShaderMaterial.new()
	mat.shader = shader
	for x in [-34.0, -11.0, 11.0, 34.0]:
		var quad := PlaneMesh.new()
		quad.size = Vector2(14.0, 114.0)
		var node := MeshInstance3D.new()
		node.mesh = quad
		node.material_override = mat
		node.position = Vector3(x, 115.1, 0.0)
		node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(node)


func _add_elevation_signage() -> void:
	# Real-world architectural NASA VAB elevation markers & High-Bay identification stencils!
	var tiers := [
		[18.0, "LVL 1 // +18M"],
		[34.0, "LVL 2 // +34M"],
		[50.0, "LVL 3 // +50M"],
		[66.0, "LVL 4 // +66M"],
		[80.0, "LVL 5 // +80M"],
		[92.0, "CRANE // +92M"],
	]
	for side in [-1.0, 1.0]:
		for t in tiers:
			var label := Label3D.new()
			label.text = str(t[1])
			label.font_size = 128
			label.pixel_size = 0.017
			label.modulate = Color(0.86, 0.72, 0.24, 0.65)
			label.outline_size = 0
			label.position = Vector3(side * 59.1, float(t[0]) + 2.8, -16.0)
			label.rotation.y = -side * PI * 0.5
			add_child(label)

	# Monumental Front Bulkhead Sign centered cleanly on the 96m Sealed Blast Door Header Lintel!
	var bay_lbl := Label3D.new()
	bay_lbl.text = "HIGH BAY 01  //  ORBITAL VEHICLE INTEGRATION"
	bay_lbl.font_size = 136
	bay_lbl.pixel_size = 0.0175
	bay_lbl.modulate = Color(0.92, 0.74, 0.20, 0.86)
	bay_lbl.outline_size = 0
	bay_lbl.position = Vector3(0.0, 41.2, -66.4)
	add_child(bay_lbl)

	# Rear Mission Control Gallery Header Sign
	var ctrl_lbl := Label3D.new()
	ctrl_lbl.text = "SKYWARD AEROSPACE  //  LAUNCH CONTROL GALLERY"
	ctrl_lbl.font_size = 120
	ctrl_lbl.pixel_size = 0.018
	ctrl_lbl.modulate = Color(0.68, 0.88, 0.98, 0.78)
	ctrl_lbl.outline_size = 0
	ctrl_lbl.position = Vector3(0.0, 38.2, 62.5)
	ctrl_lbl.rotation.y = PI
	add_child(ctrl_lbl)


func _add_key_light() -> void:
	# Dramatic 3-point Aerospace Studio Lighting focused on the central rocket assembly well!
	var key := SpotLight3D.new()
	key.light_color = Color(1.0, 0.97, 0.92)
	key.light_energy = 11.5
	key.spot_range = 82.0
	key.spot_angle = 28.0
	key.spot_angle_attenuation = 0.72
	add_child(key)
	key.look_at_from_position(Vector3(16.0, 28.0, 22.0), Vector3(0, 9.0, 0), Vector3.UP)

	var led_fill := SpotLight3D.new()
	led_fill.light_color = Color(0.84, 0.94, 1.0)
	led_fill.light_energy = 7.8
	led_fill.spot_range = 74.0
	led_fill.spot_angle = 30.0
	add_child(led_fill)
	led_fill.look_at_from_position(Vector3(-19.5, 18.0, 14.0), Vector3(0, 9.0, 0), Vector3.UP)

	var rim := SpotLight3D.new()
	rim.light_color = Color(0.76, 0.88, 1.0)
	rim.light_energy = 7.4
	rim.spot_range = 78.0
	rim.spot_angle = 28.0
	add_child(rim)
	rim.look_at_from_position(Vector3(-16.0, 28.0, -24.0), Vector3(0, 9.5, 0), Vector3.UP)


func dim(hangar: Node3D) -> void:
	# Calibrated moody NASA / KSP2 High-Bay depth haze: 0% fog on rocket (0..28m), majestic atmospheric depth on 60..140m walls!
	hangar.env_res.ambient_light_energy = 0.50
	hangar.env_res.ambient_light_color = Color(0.30, 0.44, 0.56)
	hangar.env_res.fog_mode = Environment.FOG_MODE_DEPTH
	hangar.env_res.fog_depth_begin = 28.0
	hangar.env_res.fog_depth_end = 185.0
	hangar.env_res.fog_depth_curve = 1.22
	hangar.env_res.fog_density = 0.52
	hangar.env_res.fog_light_color = Color(0.044, 0.072, 0.098)
	hangar.sun_light.light_energy = 0.92
	for light in hangar.interior_lights_root.get_children():
		if not light.has_meta("full"):
			light.set_meta("full", light.light_energy)
		light.light_energy = light.get_meta("full") * 0.86
