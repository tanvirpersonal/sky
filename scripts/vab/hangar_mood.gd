extends Node3D
# Dark, tall assembly-building feel: yellow lattice towers, small work lamps,
# strip lights, skylights, bay numbers and one strong light on the rocket.

const YELLOW := Color(0.84, 0.63, 0.07)

var _beam_mesh := BoxMesh.new()
var _beams: Array[Transform3D] = []
var _lamps: Array[Transform3D] = []
var _strips: Array[Transform3D] = []

func _ready() -> void:
	for side in [-1.0, 1.0]:
		# Outer perimeter yellow lattice towers (X = +-24m)
		for z in [-31.0, -12.0, 12.0, 31.0]:
			_tower(Vector3(side * 24.0, 0, z), 1.3, false)
		# Inner KSP2-style foreground/midground yellow lattice service towers (X = +-14.5m, clear 29m center bay!)
		for z in [-14.0, 11.5]:
			_tower(Vector3(side * 14.5, 0, z), 1.15, true)
		# Horizontal gantry tie-beams joining inner & outer service towers
		for y in [8.0, 16.0, 24.0, 34.0, 46.0]:
			_beam(Vector3(side * 22.6, y, -31.0), Vector3(side * 22.6, y, 31.0), 0.26)
			_beam(Vector3(side * 22.6, y + 1.1, -31.0), Vector3(side * 22.6, y + 1.1, 31.0), 0.08)
			_beam(Vector3(side * 14.5, y, -14.0), Vector3(side * 24.0, y, -14.0), 0.20)
			_beam(Vector3(side * 14.5, y,  11.5), Vector3(side * 24.0, y,  11.5), 0.20)
		# Perimeter wall vertical/horizontal LED strips
		for z in [-22.0, 0.0, 22.0]:
			for y in [7.0, 18.0, 30.0]:
				_strips.append(Transform3D(Basis.from_scale(Vector3(0.14, 0.24, 4.2)), Vector3(side * 27.2, y, z)))
	_batch(_beams, _steel(YELLOW))
	_batch(_lamps, _glow(Color(1.0, 0.80, 0.26), 4.2))
	_batch(_strips, _glow(Color(0.92, 0.97, 1.0), 4.8))
	_add_skylights()
	_add_numbers()
	_add_key_light()

# Four posts with crossed X-braces, warm golden node bulbs, and horizontal white LED work-light bars!
func _tower(at: Vector3, r: float = 1.3, with_led_bars: bool = false) -> void:
	var corners := [Vector3(-r, 0, -r), Vector3(r, 0, -r), Vector3(r, 0, r), Vector3(-r, 0, r)]
	for c in corners:
		_beam(at + c, at + c + Vector3(0, 52, 0), 0.22)
	var inward := -signf(at.x)
	for level in 13:
		var y := level * 4.0
		for i in 4:
			var a: Vector3 = at + corners[i] + Vector3(0, y, 0)
			var b: Vector3 = at + corners[(i + 1) % 4] + Vector3(0, y, 0)
			_beam(a, b, 0.11)
			_beam(a, b + Vector3(0, 4, 0), 0.075)
			_beam(b, a + Vector3(0, 4, 0), 0.075)
		if level >= 1 and level <= 9:
			# Warm golden node lamps on front-facing lattice posts (signature KSP2 VAB look!)
			_lamps.append(Transform3D(Basis.from_scale(Vector3(0.22, 0.22, 0.22)), at + Vector3(inward * (r + 0.14), y, r)))
			_lamps.append(Transform3D(Basis.from_scale(Vector3(0.22, 0.22, 0.22)), at + Vector3(inward * (r + 0.14), y, -r)))
		if with_led_bars and level in [2, 4, 6]:
			# Bright horizontal white LED work-light bar spanning the lattice bay!
			_strips.append(Transform3D(Basis.from_scale(Vector3(2.25, 0.18, 0.18)), at + Vector3(0.0, y - 1.4, r + 0.12)))
			_strips.append(Transform3D(Basis.from_scale(Vector3(0.18, 0.18, 2.25)), at + Vector3(inward * (r + 0.15), y - 1.4, 0.0)))

func _beam(a: Vector3, b: Vector3, thick: float) -> void:
	var d := b - a
	var up := d.normalized()
	var side := up.cross(Vector3.FORWARD if absf(up.z) < 0.9 else Vector3.RIGHT).normalized()
	var basis := Basis(side * thick, d, side.cross(up).normalized() * thick)
	_beams.append(Transform3D(basis, (a + b) * 0.5))

# One draw call for all boxes that share a material
func _batch(list: Array[Transform3D], material: Material) -> void:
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
	m.metallic = 0.45
	m.roughness = 0.36
	m.clearcoat_enabled = true
	m.clearcoat = 0.40
	m.clearcoat_roughness = 0.18
	m.emission_enabled = true
	m.emission = colour
	m.emission_energy_multiplier = 0.04
	return m

func _glow(colour: Color, energy: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = colour
	m.emission_enabled = true
	m.emission = colour
	m.emission_energy_multiplier = energy
	return m

func _add_skylights() -> void:
	# Sealed indoor high-bay ceiling LED light banks (zero outdoor blue sky / clouds leaking in!)
	var shader := Shader.new()
	shader.code = """shader_type spatial;
render_mode unshaded, cull_disabled;
void fragment() {
	vec2 pane = abs(fract(UV * vec2(6.0, 14.0)) - 0.5);
	float frame = step(0.38, max(pane.x, pane.y));
	float falloff = 1.0 - dot(pane, pane) * 1.4;
	ALBEDO = mix(vec3(1.55, 1.62, 1.70) * falloff, vec3(0.035, 0.045, 0.055), frame);
}"""
	var mat := ShaderMaterial.new()
	mat.shader = shader
	for x in [-13.0, 13.0]:
		var quad := PlaneMesh.new()
		quad.size = Vector2(12.0, 50.0)
		var node := MeshInstance3D.new()
		node.mesh = quad
		node.material_override = mat
		node.position = Vector3(x, 54.9, 0)
		node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(node)

func _add_numbers() -> void:
	for side in [-1.0, 1.0]:
		for i in 4:
			var label := Label3D.new()
			label.text = str(i + 1)
			label.font_size = 256
			label.pixel_size = 0.012
			label.modulate = Color(0.75, 0.78, 0.8, 0.55)
			label.outline_size = 0
			label.position = Vector3(side * 27.2, 8.0 + i * 12.0, -7.0)
			label.rotation.y = -side * PI * 0.5
			add_child(label)

func _add_key_light() -> void:
	var key := SpotLight3D.new()
	key.light_color = Color(1.0, 0.97, 0.92)
	key.light_energy = 10.5
	key.spot_range = 64.0
	key.spot_angle = 26.0
	key.spot_angle_attenuation = 0.75
	add_child(key)
	key.look_at_from_position(Vector3(13.5, 24.0, 19.0), Vector3(0, 8.5, 0), Vector3.UP)
	# Cool LED side-rim light from left-front yellow gantry light bar (creates crisp KSP2 specular highlight!)
	var led_fill := SpotLight3D.new()
	led_fill.light_color = Color(0.86, 0.95, 1.0)
	led_fill.light_energy = 7.2
	led_fill.spot_range = 56.0
	led_fill.spot_angle = 28.0
	add_child(led_fill)
	led_fill.look_at_from_position(Vector3(-15.5, 14.5, 11.5), Vector3(0, 8.5, 0), Vector3.UP)
	# Warm rim from rear-left gantry lamps so silhouettes pop against dark teal bay doors
	var rim := SpotLight3D.new()
	rim.light_color = Color(0.76, 0.88, 1.0)
	rim.light_energy = 6.8
	rim.spot_range = 62.0
	rim.spot_angle = 26.0
	add_child(rim)
	rim.look_at_from_position(Vector3(-14.0, 24.0, -21.0), Vector3(0, 8.5, 0), Vector3.UP)

# Balances indoor atmosphere into KSP2's deep moody teal-slate industrial VAB look.
func dim(hangar: Node3D) -> void:
	hangar.env_res.ambient_light_energy = 0.52
	hangar.env_res.ambient_light_color = Color(0.32, 0.45, 0.56)
	hangar.env_res.fog_density = 0.0024
	hangar.env_res.fog_light_color = Color(0.052, 0.086, 0.112)
	hangar.sun_light.light_energy = 0.82
	for light in hangar.interior_lights_root.get_children():
		if not light.has_meta("full"):
			light.set_meta("full", light.light_energy)
		light.light_energy = light.get_meta("full") * 0.78
	for mesh in hangar.find_children("*", "MeshInstance3D", true, false):
		var mat: Material = mesh.material_override
		if mat is StandardMaterial3D and mat.albedo_texture:
			mat.albedo_color = Color(0.50, 0.60, 0.62)
		elif mat is ShaderMaterial and mat.shader and mat.shader.resource_path.ends_with("floor_picture.gdshader"):
			mat.set_shader_parameter("tint", Color(0.46, 0.50, 0.48))
