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

	# Keep 2,500-instance lattice MultiMesh out of directional shadow pass for 60 FPS on integrated GPUs!
	_batch(_beams, _steel(YELLOW), false)
	_batch(_lamps, _glow(Color(1.0, 0.76, 0.22), 4.6), false)
	_batch(_strips, _glow(Color(0.92, 0.96, 1.0), 3.8), false)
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


func _batch(list: Array[Transform3D], material: Material, cast_sh: bool = false) -> void:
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
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if cast_sh else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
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
	# East (+X) sunlit frosted skylight banks glow warm golden natural daylight; West (-X) banks stay dimmer moody cool fixtures!
	var sh_sun := Shader.new()
	sh_sun.code = """shader_type spatial;
render_mode unshaded, cull_disabled;
void fragment() {
	vec2 pane = abs(fract(UV * vec2(8.0, 22.0)) - 0.5);
	float frame = step(0.36, max(pane.x, pane.y));
	float falloff = 1.0 - dot(pane, pane) * 1.35;
	ALBEDO = mix(vec3(2.55, 2.15, 1.55) * falloff, vec3(0.025, 0.032, 0.042), frame);
}"""
	var mat_sun := ShaderMaterial.new()
	mat_sun.shader = sh_sun

	var sh_cool := Shader.new()
	sh_cool.code = """shader_type spatial;
render_mode unshaded, cull_disabled;
void fragment() {
	vec2 pane = abs(fract(UV * vec2(8.0, 22.0)) - 0.5);
	float frame = step(0.36, max(pane.x, pane.y));
	float falloff = 1.0 - dot(pane, pane) * 1.55;
	ALBEDO = mix(vec3(0.56, 0.68, 0.80) * falloff, vec3(0.02, 0.026, 0.034), frame);
}"""
	var mat_cool := ShaderMaterial.new()
	mat_cool.shader = sh_cool

	for x in [-34.0, -11.0, 11.0, 34.0]:
		var quad := PlaneMesh.new()
		quad.size = Vector2(14.0, 114.0)
		var node := MeshInstance3D.new()
		node.mesh = quad
		node.material_override = mat_sun if x > 0.0 else mat_cool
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
	# Warm golden sunlight reinforcement key strictly aligned with East clerestory sun + subtle cool West shadow rim!
	var key := SpotLight3D.new()
	key.light_color = Color(1.0, 0.90, 0.72)
	key.light_energy = 8.5
	key.spot_range = 88.0
	key.spot_angle = 26.0
	key.spot_angle_attenuation = 0.75
	add_child(key)
	key.look_at_from_position(Vector3(24.0, 32.0, 16.0), Vector3(0, 9.0, 0), Vector3.UP)

	# Subtle cool skylight-shadow rim on dark West side so silhouette separates cleanly from deep shadow bays!
	var rim := SpotLight3D.new()
	rim.light_color = Color(0.46, 0.66, 0.92)
	rim.light_energy = 3.4
	rim.spot_range = 68.0
	rim.spot_angle = 26.0
	add_child(rim)
	rim.look_at_from_position(Vector3(-22.0, 20.0, -16.0), Vector3(0, 9.0, 0), Vector3.UP)


func dim(hangar: Node3D) -> void:
	# High-contrast sunlit chiaroscuro: blazing golden sunbeams + genuinely dark moody unlit shadow bays!
	hangar.env_res.ambient_light_energy = 0.16
	hangar.env_res.ambient_light_color = Color(0.11, 0.18, 0.30)
	hangar.env_res.fog_mode = Environment.FOG_MODE_DEPTH
	hangar.env_res.fog_depth_begin = 28.0
	hangar.env_res.fog_depth_end = 185.0
	hangar.env_res.fog_depth_curve = 1.24
	hangar.env_res.fog_density = 0.62
	hangar.env_res.fog_light_color = Color(0.016, 0.028, 0.044)
	hangar.sun_light.light_energy = 2.85
	for light in hangar.interior_lights_root.get_children():
		if not light.has_meta("full"):
			light.set_meta("full", light.light_energy)
		light.light_energy = light.get_meta("full") * 0.90
