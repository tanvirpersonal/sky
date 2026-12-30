extends Node3D
# True 3x Saturn-V Megascale 48m x 54m x 34m Mega-VAB Architectural Framing:
# Single-draw-call MultiMesh ultra-fine yellow lattice gantry spires, warm aviation bulbs,
# crisp LED work-light bars, sunlit East vs shaded West skylights, 11-story elevation stencils,
# and sunlight-aligned hero rocket spotlights.

const YELLOW := Color(0.86, 0.62, 0.06)

var _beam_mesh := BoxMesh.new()
var _beams: Array[Transform3D] = []
var _lamps: Array[Transform3D] = []
var _strips: Array[Transform3D] = []


func _ready() -> void:
	for side in [-1.0, 1.0]:
		# Outer perimeter yellow lattice service spires (X = +-20.5m, 31m tall!)
		for z in [-19.0, -6.5, 6.5, 19.0]:
			_tower(Vector3(side * 20.5, 0.0, z), 0.54, 31.0, false)
		# Inner fine KSP2-style mid-ground yellow lattice access spires (X = +-13.2m, Z = +-11.5m -> frames rocket cleanly without blocking sunbeams!)
		for z in [-11.5, 11.5]:
			_tower(Vector3(side * 13.2, 0.0, z), 0.42, 29.0, true)
		# Fine 11-story horizontal gantry tie-beams & delicate 0.21m OSHA safety rails
		for y in [2.0, 4.0, 6.0, 8.0, 10.0, 12.0, 14.2, 16.5, 19.0, 21.6, 24.4]:
			_beam(Vector3(side * 20.0, y, -19.0), Vector3(side * 20.0, y, 19.0), 0.10)
			_beam(Vector3(side * 20.0, y + 0.21, -19.0), Vector3(side * 20.0, y + 0.21, 19.0), 0.024)
			_beam(Vector3(side * 13.2, y, -11.5), Vector3(side * 20.5, y, -11.5), 0.085)
			_beam(Vector3(side * 13.2, y,  11.5), Vector3(side * 20.5, y,  11.5), 0.085)
		# Crisp horizontal perimeter wall LED work-light strips
		for z in [-16.0, -6.0, 4.0, 14.0, 21.5]:
			for y in [3.5, 8.2, 13.0, 18.0, 23.0]:
				_strips.append(Transform3D(Basis.from_scale(Vector3(0.09, 0.13, 2.5)), Vector3(side * 23.6, y, z)))

	_batch(_beams, _steel(YELLOW), false)
	_batch(_lamps, _glow(Color(1.0, 0.76, 0.22), 4.4), false)
	_batch(_strips, _glow(Color(0.92, 0.96, 1.0), 3.4), false)
	_add_ceiling_light_banks()
	_add_elevation_signage()
	_add_key_light()


func _tower(at: Vector3, r: float = 0.42, height_m: float = 29.0, with_led_bars: bool = false) -> void:
	var corners := [Vector3(-r, 0, -r), Vector3(r, 0, -r), Vector3(r, 0, r), Vector3(-r, 0, r)]
	for c in corners:
		_beam(at + c, at + c + Vector3(0, height_m, 0), 0.075)
	var inward := -signf(at.x)
	var bay_h := 1.25
	var levels := int(height_m / bay_h)
	for level in levels:
		var y := level * bay_h
		for i in 4:
			var a: Vector3 = at + corners[i] + Vector3(0, y, 0)
			var b: Vector3 = at + corners[(i + 1) % 4] + Vector3(0, y, 0)
			_beam(a, b, 0.040)
			_beam(a, b + Vector3(0, bay_h, 0), 0.026)
			_beam(b, a + Vector3(0, bay_h, 0), 0.026)
		if level >= 1 and level <= levels - 2 and level % 2 == 1:
			_lamps.append(Transform3D(Basis.from_scale(Vector3(0.085, 0.085, 0.085)), at + Vector3(inward * (r + 0.06), y, r)))
			_lamps.append(Transform3D(Basis.from_scale(Vector3(0.085, 0.085, 0.085)), at + Vector3(inward * (r + 0.06), y, -r)))
		if with_led_bars and level in [2, 5, 8, 12, 16, 20]:
			_strips.append(Transform3D(Basis.from_scale(Vector3(0.84, 0.065, 0.065)), at + Vector3(0.0, y - 0.45, r + 0.055)))
			_strips.append(Transform3D(Basis.from_scale(Vector3(0.065, 0.065, 0.84)), at + Vector3(inward * (r + 0.06), y - 0.45, 0.0)))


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
	var sh_sun := Shader.new()
	sh_sun.code = """shader_type spatial;
render_mode unshaded, cull_disabled;
void fragment() {
	vec2 pane = abs(fract(UV * vec2(8.0, 20.0)) - 0.5);
	float frame = step(0.36, max(pane.x, pane.y));
	float falloff = 1.0 - dot(pane, pane) * 1.35;
	ALBEDO = mix(vec3(2.35, 1.98, 1.44) * falloff, vec3(0.025, 0.032, 0.042), frame);
}"""
	var mat_sun := ShaderMaterial.new()
	mat_sun.shader = sh_sun

	var sh_cool := Shader.new()
	sh_cool.code = """shader_type spatial;
render_mode unshaded, cull_disabled;
void fragment() {
	vec2 pane = abs(fract(UV * vec2(8.0, 20.0)) - 0.5);
	float frame = step(0.36, max(pane.x, pane.y));
	float falloff = 1.0 - dot(pane, pane) * 1.55;
	ALBEDO = mix(vec3(0.52, 0.64, 0.78) * falloff, vec3(0.02, 0.026, 0.034), frame);
}"""
	var mat_cool := ShaderMaterial.new()
	mat_cool.shader = sh_cool

	for x in [-13.5, -4.6, 4.6, 13.5]:
		var quad := PlaneMesh.new()
		quad.size = Vector2(5.8, 44.0)
		var node := MeshInstance3D.new()
		node.mesh = quad
		node.material_override = mat_sun if x > 0.0 else mat_cool
		node.position = Vector3(x, 33.4, 0.0)
		node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(node)


func _add_elevation_signage() -> void:
	var tiers := [
		[ 2.0, "DECK 01 // +10M"],
		[ 4.0, "DECK 02 // +21M"],
		[ 6.0, "DECK 03 // +31M"],
		[ 8.0, "DECK 04 // +41M"],
		[10.0, "DECK 05 // +52M"],
		[12.0, "DECK 06 // +62M"],
		[14.2, "DECK 07 // +73M"],
		[16.5, "DECK 08 // +85M"],
		[19.0, "DECK 09 // +98M"],
		[21.6, "DECK 10 // +111M"],
		[24.4, "DECK 11 // +126M"],
		[26.8, "CRANE // +140M"],
	]
	for side in [-1.0, 1.0]:
		for t in tiers:
			var label := Label3D.new()
			label.text = str(t[1])
			label.font_size = 84
			label.pixel_size = 0.0056
			label.modulate = Color(0.86, 0.72, 0.24, 0.65)
			label.outline_size = 0
			label.position = Vector3(side * 23.4, float(t[0]) + 0.55, -6.0)
			label.rotation.y = -side * PI * 0.5
			add_child(label)

	var bay_lbl := Label3D.new()
	bay_lbl.text = "HIGH BAY 01  //  ORBITAL VEHICLE INTEGRATION"
	bay_lbl.font_size = 112
	bay_lbl.pixel_size = 0.0068
	bay_lbl.modulate = Color(0.92, 0.74, 0.20, 0.86)
	bay_lbl.outline_size = 0
	bay_lbl.position = Vector3(0.0, 13.7, -25.1)
	add_child(bay_lbl)

	var ctrl_lbl := Label3D.new()
	ctrl_lbl.text = "SKYWARD AEROSPACE  //  LAUNCH CONTROL GALLERY"
	ctrl_lbl.font_size = 104
	ctrl_lbl.pixel_size = 0.0068
	ctrl_lbl.modulate = Color(0.68, 0.88, 0.98, 0.78)
	ctrl_lbl.outline_size = 0
	ctrl_lbl.position = Vector3(0.0, 15.6, 23.6)
	ctrl_lbl.rotation.y = PI
	add_child(ctrl_lbl)


func _add_key_light() -> void:
	var key := SpotLight3D.new()
	key.light_color = Color(1.0, 0.90, 0.72)
	key.light_energy = 7.2
	key.spot_range = 42.0
	key.spot_angle = 28.0
	key.spot_angle_attenuation = 0.75
	add_child(key)
	key.look_at_from_position(Vector3(12.0, 16.5, 8.5), Vector3(0, 6.5, 0), Vector3.UP)

	var rim := SpotLight3D.new()
	rim.light_color = Color(0.46, 0.66, 0.92)
	rim.light_energy = 2.8
	rim.spot_range = 36.0
	rim.spot_angle = 28.0
	add_child(rim)
	rim.look_at_from_position(Vector3(-11.0, 11.5, -8.0), Vector3(0, 6.5, 0), Vector3.UP)


func dim(hangar: Node3D) -> void:
	hangar.env_res.ambient_light_energy = 0.16
	hangar.env_res.ambient_light_color = Color(0.11, 0.18, 0.30)
	hangar.env_res.fog_mode = Environment.FOG_MODE_DEPTH
	hangar.env_res.fog_depth_begin = 14.0
	hangar.env_res.fog_depth_end = 78.0
	hangar.env_res.fog_depth_curve = 1.24
	hangar.env_res.fog_density = 0.56
	hangar.env_res.fog_light_color = Color(0.016, 0.028, 0.044)
	hangar.sun_light.light_energy = 2.85
	for light in hangar.interior_lights_root.get_children():
		if not light.has_meta("full"):
			light.set_meta("full", light.light_energy)
		light.light_energy = light.get_meta("full") * 0.90
