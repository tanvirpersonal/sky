extends Node3D
# Dark, tall assembly-building feel: yellow lattice towers, small work lamps,
# strip lights, skylights, bay numbers and one strong light on the rocket.

const YELLOW := Color(0.78, 0.56, 0.06)

var _beam_mesh := BoxMesh.new()
var _beams: Array[Transform3D] = []
var _lamps: Array[Transform3D] = []
var _strips: Array[Transform3D] = []

func _ready() -> void:
	for side in [-1.0, 1.0]:
		for z in [-31.0, -12.0, 12.0, 31.0]:
			_tower(Vector3(side * 24.0, 0, z))
		# Long rails joining the towers on every level
		for y in [12.0, 24.0, 36.0, 48.0]:
			_beam(Vector3(side * 22.6, y, -31.0), Vector3(side * 22.6, y, 31.0), 0.28)
			_beam(Vector3(side * 22.6, y + 1.2, -31.0), Vector3(side * 22.6, y + 1.2, 31.0), 0.08)
		for z in [-22.0, 0.0, 22.0]:
			for y in [7.0, 19.0, 31.0]:
				_strips.append(Transform3D(Basis.from_scale(Vector3(0.12, 0.22, 4.2)), Vector3(side * 27.3, y, z)))
	_batch(_beams, _steel(YELLOW))
	_batch(_lamps, _glow(Color(1.0, 0.78, 0.25), 2.6))
	_batch(_strips, _glow(Color(0.82, 0.9, 1.0), 2.2))
	_add_skylights()
	_add_numbers()
	_add_key_light()

# Four posts with crossed braces and a lamp at each level
func _tower(at: Vector3) -> void:
	var r := 1.3
	var corners := [Vector3(-r, 0, -r), Vector3(r, 0, -r), Vector3(r, 0, r), Vector3(-r, 0, r)]
	for c in corners:
		_beam(at + c, at + c + Vector3(0, 52, 0), 0.24)
	for level in 13:
		var y := level * 4.0
		for i in 4:
			var a: Vector3 = at + corners[i] + Vector3(0, y, 0)
			var b: Vector3 = at + corners[(i + 1) % 4] + Vector3(0, y, 0)
			_beam(a, b, 0.12)
			_beam(a, b + Vector3(0, 4, 0), 0.08)
		if level % 2 == 1:
			var inward := -signf(at.x)
			_lamps.append(Transform3D(Basis.from_scale(Vector3(0.28, 0.28, 0.28)), at + Vector3(inward * (r + 0.2), y, 0)))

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
	m.metallic = 0.35
	m.roughness = 0.55
	m.emission_enabled = true
	m.emission = colour
	m.emission_energy_multiplier = 0.05  # keeps the lattice readable in the dark
	return m

func _glow(colour: Color, energy: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = colour
	m.emission_enabled = true
	m.emission = colour
	m.emission_energy_multiplier = energy
	return m

func _add_skylights() -> void:
	var shader := Shader.new()
	shader.code = """shader_type spatial;
render_mode unshaded, cull_disabled;
float h(vec2 p) { return fract(sin(dot(p, vec2(12.7, 45.3))) * 4375.5); }
float noise(vec2 p) {
	vec2 i = floor(p); vec2 f = fract(p); f = f * f * (3.0 - 2.0 * f);
	return mix(mix(h(i), h(i + vec2(1, 0)), f.x), mix(h(i + vec2(0, 1)), h(i + vec2(1, 1)), f.x), f.y);
}
void fragment() {
	float cloud = smoothstep(0.45, 0.8, noise(UV * vec2(5.0, 9.0)) * 0.65 + noise(UV * vec2(13.0, 23.0)) * 0.35);
	vec2 pane = abs(fract(UV * vec2(8.0, 12.0)) - 0.5);
	float frame = step(0.46, max(pane.x, pane.y));
	ALBEDO = mix(mix(vec3(0.16, 0.30, 0.52), vec3(0.62, 0.68, 0.76), cloud), vec3(0.02), frame);
}"""
	var mat := ShaderMaterial.new()
	mat.shader = shader
	for x in [-13.0, 13.0]:
		var quad := PlaneMesh.new()
		quad.size = Vector2(14.0, 52.0)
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
	key.light_color = Color(1.0, 0.95, 0.86)
	key.light_energy = 9.0
	key.spot_range = 60.0
	key.spot_angle = 24.0
	key.spot_angle_attenuation = 0.8
	add_child(key)
	key.look_at_from_position(Vector3(14.0, 30.0, 20.0), Vector3(0, 8.0, 0), Vector3.UP)
	# Cool light from behind, so the rocket never turns into a black shape
	var rim := SpotLight3D.new()
	rim.light_color = Color(0.7, 0.8, 1.0)
	rim.light_energy = 6.0
	rim.spot_range = 60.0
	rim.spot_angle = 24.0
	add_child(rim)
	rim.look_at_from_position(Vector3(-15.0, 26.0, -22.0), Vector3(0, 8.0, 0), Vector3.UP)

# Dims the general light so the lamps and the rocket stand out.
# Safe to call again after every graphics preset change.
func dim(hangar: Node3D) -> void:
	hangar.env_res.ambient_light_energy *= 0.85
	hangar.env_res.ambient_light_color = Color(0.42, 0.5, 0.64)
	hangar.env_res.fog_density = 0.0035
	hangar.env_res.fog_light_color = Color(0.09, 0.12, 0.17)
	hangar.sun_light.light_energy = 0.8
	for light in hangar.interior_lights_root.get_children():
		if not light.has_meta("full"):
			light.set_meta("full", light.light_energy)
		light.light_energy = light.get_meta("full") * 0.72
	for mesh in hangar.find_children("*", "MeshInstance3D", true, false):
		var mat: Material = mesh.material_override
		if mat is StandardMaterial3D and mat.shading_mode == BaseMaterial3D.SHADING_MODE_UNSHADED and mat.albedo_texture:
			mat.albedo_color = Color(0.52, 0.56, 0.64)
		elif mat is ShaderMaterial and mat.shader and mat.shader.resource_path.ends_with("floor_picture.gdshader"):
			mat.set_shader_parameter("tint", Color(0.56, 0.57, 0.6))
