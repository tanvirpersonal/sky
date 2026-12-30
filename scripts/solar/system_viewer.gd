extends Node3D
## Map view for a generated star system. N / P: next / previous, drag: rotate, wheel: zoom.
const Gen = preload("res://scripts/solar/star_generator.gd")
const SCALE := 0.001  # game metres -> view units
const COLORS := {"rocky": Color(0.6, 0.52, 0.45), "lava": Color(0.95, 0.35, 0.1), "habitable": Color(0.25, 0.6, 0.95),
	"desert": Color(0.85, 0.55, 0.3), "ice": Color(0.8, 0.92, 1.0), "ice_giant": Color(0.35, 0.75, 0.85),
	"gas_giant": Color(0.85, 0.68, 0.48), "hot_jupiter": Color(0.75, 0.3, 0.25)}
const STAR_COLORS := {"red_dwarf": Color(1.0, 0.45, 0.3), "sun_like": Color(1.0, 0.92, 0.7), "bright": Color(0.7, 0.82, 1.0),
	"red_giant": Color(1.0, 0.35, 0.18), "white_dwarf": Color(0.9, 0.95, 1.0)}

var seed_now := 7
var root: Node3D
var movers: Array = []  # [node, radius, speed, phase]
var cam := Camera3D.new()
var info := Label.new()
var yaw := 0.6
var pitch := 0.7
var dist := 500.0
var t := 0.0

func _ready() -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color.BLACK
	var path := "res://assets/textures/sky/space_panorama.jpg"
	if ResourceLoader.exists(path):
		var pm := PanoramaSkyMaterial.new()
		pm.panorama = load(path)
		var sky := Sky.new()
		sky.sky_material = pm
		env.sky = sky
		env.background_mode = Environment.BG_SKY
		env.background_energy_multiplier = 0.6
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.18, 0.2, 0.26)
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)
	cam.far = 200000.0
	add_child(cam)
	var ui := CanvasLayer.new()
	add_child(ui)
	info.position = Vector2(20, 16)
	ui.add_child(info)
	var bar := HBoxContainer.new()
	bar.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT, Control.PRESET_MODE_MINSIZE, 20)
	bar.grow_vertical = Control.GROW_DIRECTION_BEGIN
	ui.add_child(bar)
	for item in [["< Previous", func(): show_system(seed_now - 1)], ["Next >", func(): show_system(seed_now + 1)],
			["Back", func(): get_tree().change_scene_to_file("res://scenes/main_menu.tscn")]]:
		var b := Button.new()
		b.text = item[0]
		b.custom_minimum_size = Vector2(130, 44)
		b.pressed.connect(item[1])
		bar.add_child(b)
	show_system(seed_now)

func _ball(parent: Node3D, r: float, mat: Material) -> MeshInstance3D:
	var m := SphereMesh.new()
	m.radius = r
	m.height = r * 2.0
	var n := MeshInstance3D.new()
	n.mesh = m
	n.material_override = mat
	parent.add_child(n)
	return n

func _ring(r: float, color: Color) -> void:
	var mesh := ImmediateMesh.new()
	mesh.surface_begin(Mesh.PRIMITIVE_LINE_STRIP)
	for i in 129:
		var a := TAU * i / 128.0
		mesh.surface_add_vertex(Vector3(cos(a) * r, 0, -sin(a) * r))
	mesh.surface_end()
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = color
	var n := MeshInstance3D.new()
	n.mesh = mesh
	n.material_override = mat
	root.add_child(n)

func _label(node: Node3D, text: String, up: float) -> void:
	var l := Label3D.new()
	l.text = text
	l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	l.fixed_size = true
	l.pixel_size = 0.0009
	l.no_depth_test = true
	l.position.y = up
	node.add_child(l)

func _planet_material(kind: String, i: int) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = COLORS[kind]
	# bands for giants, patches for the rest
	var noise := FastNoiseLite.new()
	noise.seed = seed_now * 31 + i
	noise.frequency = 0.02
	var img := Image.create(256, 128, false, Image.FORMAT_RGB8)
	var giant := kind.ends_with("giant") or kind == "hot_jupiter"
	for x in 256:
		var a := TAU * x / 256.0
		for y in 128:
			var v := noise.get_noise_3d(cos(a) * 40.0, y * (5.0 if giant else 1.0), sin(a) * 40.0)
			var k := clampf(0.85 + v * 0.7, 0.4, 1.15)
			img.set_pixel(x, y, Color(k, k, k))
	mat.albedo_texture = ImageTexture.create_from_image(img)
	return mat

func show_system(s: int) -> void:
	seed_now = maxi(s, 0)
	if root:
		root.queue_free()
	root = Node3D.new()
	add_child(root)
	movers.clear()
	var sys := Gen.generate(seed_now)
	var star_r: float = sys.stars[0].radius_m * SCALE
	var far := star_r * 4.0
	for i in sys.stars.size():
		var st: Dictionary = sys.stars[i]
		var mat := StandardMaterial3D.new()
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.albedo_color = STAR_COLORS[st.type]
		mat.albedo_texture = load("res://assets/textures/planet/sun.jpg") if st.type in ["sun_like", "red_giant", "red_dwarf"] else null
		var n := _ball(root, st.radius_m * SCALE, mat)
		_label(n, st.type.replace("_", " "), st.radius_m * SCALE * 1.3)
		var light := OmniLight3D.new()
		light.light_color = STAR_COLORS[st.type].lerp(Color.WHITE, 0.5)
		light.omni_range = 100000.0
		light.omni_attenuation = 0.0
		light.light_energy = 1.4 if i == 0 else 0.4
		n.add_child(light)
		if sys.binary == "circumbinary":
			# both circle the common centre of mass, on opposite sides
			var other: Dictionary = sys.stars[1 - i]
			var gap: float = (sys.stars[0].radius_m + sys.stars[1].radius_m) * SCALE * 1.2
			movers.append([n, gap * other.mass / (st.mass + other.mass), 0.5, PI * i])
		elif i == 1:
			var d: float = (sys.planets.back().orbit_m * SCALE if sys.planets else far) * 1.5
			movers.append([n, d, 0.01, 2.2])
	for i in sys.planets.size():
		var p: Dictionary = sys.planets[i]
		var orbit: float = p.orbit_m * SCALE
		far = maxf(far, orbit)
		var in_zone: bool = p.a_au >= sys.zone.hab_in and p.a_au <= sys.zone.hab_out
		_ring(orbit, Color(0.2, 0.9, 0.4) if in_zone else Color(0.3, 0.45, 0.65))
		var n := _ball(root, p.radius_m * SCALE, _planet_material(p.kind, i))
		var tag: String = p.kind.replace("_", " ")
		var ring_d: Dictionary = p.get("ring", {})
		if not ring_d.is_empty():
			tag = "ringed " + tag
			var r_in: float = p.radius_m * SCALE * float(ring_d.inner_ratio)
			var r_out: float = p.radius_m * SCALE * float(ring_d.outer_ratio)
			var rmi := MeshInstance3D.new()
			rmi.mesh = PlanetRenderer.build_annulus_mesh(r_in, r_out, 96)
			var rmat := ShaderMaterial.new()
			rmat.shader = load("res://assets/shaders/planetary_ring.gdshader")
			rmat.set_shader_parameter("planet_radius", p.radius_m * SCALE)
			rmat.set_shader_parameter("inner_radius", r_in)
			rmat.set_shader_parameter("outer_radius", r_out)
			rmat.set_shader_parameter("color_inner", ring_d.color_inner)
			rmat.set_shader_parameter("color_outer", ring_d.color_outer)
			rmat.set_shader_parameter("ring_opacity", float(ring_d.opacity))
			rmat.set_shader_parameter("gap_pos", float(ring_d.gap_pos))
			rmat.set_shader_parameter("gap_width", float(ring_d.gap_width))
			rmat.set_shader_parameter("seed_val", float(ring_d.seed))
			rmi.material_override = rmat
			rmi.rotation_degrees = Vector3(float(ring_d.tilt_deg), 0.0, float(ring_d.roll_deg))
			n.add_child(rmi)
		_label(n, tag, p.radius_m * SCALE * 1.6)
		n.scale = Vector3.ONE * 1.8  # easier to see on the map
		movers.append([n, orbit, 0.6 / pow(maxf(orbit, 1.0), 0.75), i * 2.4])
		for k in p.moons.size():
			var moon: Dictionary = p.moons[k]
			var gray := StandardMaterial3D.new()
			gray.albedo_color = Color(0.65, 0.65, 0.68)
			var mn := _ball(n, moon.radius_m * SCALE, gray)
			movers.append([mn, moon.orbit_m * SCALE, 0.4 / (k + 1), k * 1.9])
	# Draw protoplanetary debris belts (Inner Rocky Asteroid Belt & Cold Outer Ice Ring)!
	var belts: Array = sys.get("belts", [])
	for b in belts:
		var r_in: float = Gen.GAME_AU * sqrt(float(b.inner_au)) * SCALE
		var r_out: float = Gen.GAME_AU * sqrt(float(b.outer_au)) * SCALE
		if str(b.kind) == "cold_ring":
			r_in = maxf(r_in, far * 1.15)
			r_out = maxf(r_out, r_in * 1.38)
		far = maxf(far, r_out)
		var b_mi := MeshInstance3D.new()
		b_mi.mesh = PlanetRenderer.build_annulus_mesh(r_in, r_out, 160)
		var b_mat := ShaderMaterial.new()
		b_mat.shader = load("res://assets/shaders/system_belt.gdshader")
		b_mat.set_shader_parameter("inner_radius", r_in)
		b_mat.set_shader_parameter("outer_radius", r_out)
		b_mat.set_shader_parameter("belt_color", b.color)
		b_mat.set_shader_parameter("speck_color", b.speck_color)
		b_mat.set_shader_parameter("opacity", float(b.opacity) * 1.35)
		b_mat.set_shader_parameter("seed_val", float(b.seed))
		b_mi.material_override = b_mat
		root.add_child(b_mi)

	dist = far * 1.85
	var names: Array = sys.stars.map(func(x): return x.type.replace("_", " "))
	var belt_names: Array = belts.map(func(x): return str(x.name))
	info.text = "System %d  ([Fe/H] %+.2f | Snow %.2f AU | CO %.1f AU)\nStar: %s%s\nPlanets: %d | Belts: %s   (green = habitable zone)" % [
		seed_now, float(sys.get("metallicity_feh", 0.0)), sys.zone.snow, float(sys.zone.get("co_line", 0.0)),
		" + ".join(names), "  (" + sys.binary + " binary)" if sys.binary else "",
		sys.planets.size(), ", ".join(belt_names) if not belt_names.is_empty() else "none"]

func _process(dt: float) -> void:
	t += dt
	for m in movers:
		var a: float = m[3] + m[2] * t
		m[0].position = Vector3(cos(a), 0, -sin(a)) * m[1]
	cam.position = Vector3(sin(yaw) * cos(pitch), sin(pitch), cos(yaw) * cos(pitch)) * dist
	cam.look_at(Vector3.ZERO)

func _unhandled_input(e: InputEvent) -> void:
	if e is InputEventMouseMotion and e.button_mask & MOUSE_BUTTON_MASK_LEFT:
		yaw -= e.relative.x * 0.006
		pitch = clampf(pitch + e.relative.y * 0.006, 0.08, 1.5)
	elif e is InputEventMouseButton and e.pressed:
		if e.button_index == MOUSE_BUTTON_WHEEL_UP:
			dist *= 0.88
		elif e.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			dist *= 1.14
	elif e is InputEventKey and e.pressed and not e.echo:
		if e.keycode == KEY_N:
			show_system(seed_now + 1)
		elif e.keycode == KEY_P:
			show_system(seed_now - 1)
