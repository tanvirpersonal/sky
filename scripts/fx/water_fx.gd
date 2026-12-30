extends Node3D

## Ocean Splashdown Geyser, Hull Waterline Spray & Engine-on-Water Blast Mist VFX.
## Uses soft procedural radial-droplet sprite textures + lightweight CPUParticles3D
## for crisp Forward+ Vulkan ocean interaction on mid-range GPUs (zero shader stalls!).

var _splash_geyser: CPUParticles3D
var _splash_crown: CPUParticles3D
var _wake_spray: CPUParticles3D
var _engine_water_blast: CPUParticles3D

static var _mist_tex: ImageTexture = null


static func _get_mist_texture() -> ImageTexture:
	if _mist_tex != null:
		return _mist_tex
	var s := 64
	var img := Image.create(s, s, false, Image.FORMAT_RGBA8)
	var c := (s - 1) * 0.5
	for y in range(s):
		for x in range(s):
			var dx := (x - c) / c
			var dy := (y - c) / c
			var r := sqrt(dx * dx + dy * dy)
			var a := pow(clampf(1.0 - r, 0.0, 1.0), 1.85)
			# Subtle organic water-droplet mottling
			var ang := atan2(dy, dx)
			var mott := 0.86 + 0.14 * sin(ang * 5.0 + r * 7.0)
			img.set_pixel(x, y, Color(1.0, 1.0, 1.0, clampf(a * mott, 0.0, 1.0)))
	_mist_tex = ImageTexture.create_from_image(img)
	return _mist_tex


func _make_water_mat(tint: Color, alpha_mult: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	m.billboard_keep_scale = true
	m.vertex_color_use_as_albedo = true
	m.albedo_texture = _get_mist_texture()
	m.albedo_color = Color(tint.r, tint.g, tint.b, alpha_mult)
	return m


func setup() -> void:
	name = "OceanWaterFX"
	var quad := QuadMesh.new()
	quad.size = Vector2(2.2, 2.2)

	# 1. Vertical Splashdown Impact Geyser (tall whitewater plume shooting upward on sea entry!)
	_splash_geyser = CPUParticles3D.new()
	_splash_geyser.name = "SplashImpactGeyser"
	_splash_geyser.one_shot = true
	_splash_geyser.explosiveness = 0.88
	_splash_geyser.amount = 64
	_splash_geyser.lifetime = 1.65
	_splash_geyser.emitting = false
	_splash_geyser.mesh = quad
	_splash_geyser.material_override = _make_water_mat(Color(0.92, 0.97, 1.0), 0.72)
	_splash_geyser.emission_shape = CPUParticles3D.EMISSION_SHAPE_RING
	_splash_geyser.emission_ring_radius = 2.6
	_splash_geyser.emission_ring_inner_radius = 0.6
	_splash_geyser.emission_ring_height = 0.4
	_splash_geyser.emission_ring_axis = Vector3.UP
	_splash_geyser.direction = Vector3.UP
	_splash_geyser.spread = 28.0
	_splash_geyser.initial_velocity_min = 7.5
	_splash_geyser.initial_velocity_max = 17.5
	_splash_geyser.gravity = Vector3(0.0, -11.5, 0.0)
	_splash_geyser.scale_amount_min = 0.7
	_splash_geyser.scale_amount_max = 2.2
	_splash_geyser.color_ramp = _build_ramp(Color(0.96, 0.99, 1.0, 0.85), Color(0.82, 0.94, 1.0, 0.0))
	add_child(_splash_geyser)

	# 2. Radial Splashdown Crown (arcing spray ring exploding outward around the impact!)
	_splash_crown = CPUParticles3D.new()
	_splash_crown.name = "SplashRadialCrown"
	_splash_crown.one_shot = true
	_splash_crown.explosiveness = 0.92
	_splash_crown.amount = 56
	_splash_crown.lifetime = 1.35
	_splash_crown.emitting = false
	_splash_crown.mesh = quad
	_splash_crown.material_override = _make_water_mat(Color(0.86, 0.96, 1.0), 0.64)
	_splash_crown.emission_shape = CPUParticles3D.EMISSION_SHAPE_RING
	_splash_crown.emission_ring_radius = 3.0
	_splash_crown.emission_ring_inner_radius = 1.4
	_splash_crown.emission_ring_height = 0.3
	_splash_crown.emission_ring_axis = Vector3.UP
	_splash_crown.direction = Vector3.UP
	_splash_crown.spread = 76.0
	_splash_crown.initial_velocity_min = 6.0
	_splash_crown.initial_velocity_max = 14.0
	_splash_crown.gravity = Vector3(0.0, -10.5, 0.0)
	_splash_crown.scale_amount_min = 0.8
	_splash_crown.scale_amount_max = 2.6
	_splash_crown.color_ramp = _build_ramp(Color(0.92, 0.98, 1.0, 0.78), Color(0.75, 0.92, 1.0, 0.0))
	add_child(_splash_crown)

	# 3. Continuous Hull Waterline Spray & Skim Wake Mist (active while floating / moving in waves!)
	_wake_spray = CPUParticles3D.new()
	_wake_spray.name = "OceanWakeSpray"
	_wake_spray.amount = 42
	_wake_spray.lifetime = 1.05
	_wake_spray.emitting = false
	_wake_spray.mesh = quad
	_wake_spray.material_override = _make_water_mat(Color(0.90, 0.97, 1.0), 0.44)
	_wake_spray.emission_shape = CPUParticles3D.EMISSION_SHAPE_RING
	_wake_spray.emission_ring_radius = 2.6
	_wake_spray.emission_ring_inner_radius = 1.6
	_wake_spray.emission_ring_height = 0.25
	_wake_spray.emission_ring_axis = Vector3.UP
	_wake_spray.direction = Vector3.UP
	_wake_spray.spread = 68.0
	_wake_spray.initial_velocity_min = 1.2
	_wake_spray.initial_velocity_max = 3.8
	_wake_spray.gravity = Vector3(0.0, -5.5, 0.0)
	_wake_spray.scale_amount_min = 0.45
	_wake_spray.scale_amount_max = 1.45
	_wake_spray.color_ramp = _build_ramp(Color(0.95, 0.99, 1.0, 0.65), Color(0.78, 0.94, 1.0, 0.0))
	add_child(_wake_spray)

	# 4. Rocket Engine-on-Water Blast Steam & Spray Crown (fires when thrusting near/on ocean!)
	_engine_water_blast = CPUParticles3D.new()
	_engine_water_blast.name = "EngineWaterBlastSpray"
	_engine_water_blast.amount = 72
	_engine_water_blast.lifetime = 1.15
	_engine_water_blast.emitting = false
	_engine_water_blast.mesh = quad
	_engine_water_blast.material_override = _make_water_mat(Color(0.95, 0.98, 1.0), 0.56)
	_engine_water_blast.emission_shape = CPUParticles3D.EMISSION_SHAPE_RING
	_engine_water_blast.emission_ring_radius = 3.2
	_engine_water_blast.emission_ring_inner_radius = 0.8
	_engine_water_blast.emission_ring_height = 0.5
	_engine_water_blast.emission_ring_axis = Vector3.UP
	_engine_water_blast.direction = Vector3.UP
	_engine_water_blast.spread = 84.0
	_engine_water_blast.initial_velocity_min = 9.0
	_engine_water_blast.initial_velocity_max = 22.0
	_engine_water_blast.gravity = Vector3(0.0, -7.5, 0.0)
	_engine_water_blast.scale_amount_min = 1.4
	_engine_water_blast.scale_amount_max = 3.8
	_engine_water_blast.color_ramp = _build_ramp(Color(1.0, 1.0, 1.0, 0.80), Color(0.84, 0.95, 1.0, 0.0))
	add_child(_engine_water_blast)


func _build_ramp(c_start: Color, c_end: Color) -> Gradient:
	var g := Gradient.new()
	g.offsets = PackedFloat32Array([0.0, 0.22, 0.72, 1.0])
	var c_mid := c_start.lerp(c_end, 0.35)
	c_mid.a = c_start.a * 0.78
	g.colors = PackedColorArray([Color(c_start.r, c_start.g, c_start.b, 0.0), c_start, c_mid, c_end])
	return g


func _align_to_up(world_pos: Vector3, radial_up: Vector3) -> void:
	global_position = world_pos
	var up := radial_up.normalized()
	var ref := Vector3.FORWARD if absf(up.dot(Vector3.FORWARD)) < 0.92 else Vector3.RIGHT
	var x_ax := ref.cross(up).normalized()
	var z_ax := x_ax.cross(up).normalized()
	global_basis = Basis(x_ax, up, z_ax)


## Triggers a dramatic whitewater splashdown geyser & radial spray crown scaled by impact speed & hull radius!
func trigger_splashdown(world_pos: Vector3, radial_up: Vector3, impact_speed: float, hull_radius_m: float) -> void:
	_align_to_up(world_pos, radial_up)
	var power := clampf(impact_speed / 7.0, 0.45, 2.2)
	var r_sc := clampf(hull_radius_m, 1.4, 6.0)
	_splash_geyser.emission_ring_radius = r_sc * 0.85
	_splash_geyser.initial_velocity_min = 6.0 * power
	_splash_geyser.initial_velocity_max = 15.5 * power
	_splash_geyser.scale_amount_min = 0.75 * clampf(power, 0.7, 1.6)
	_splash_geyser.scale_amount_max = 2.1 * clampf(power, 0.7, 1.8)
	_splash_geyser.restart()
	_splash_geyser.emitting = true

	_splash_crown.emission_ring_radius = r_sc * 1.05
	_splash_crown.initial_velocity_min = 5.5 * power
	_splash_crown.initial_velocity_max = 13.5 * power
	_splash_crown.restart()
	_splash_crown.emitting = true


## Updates continuous waterline spray & rocket-engine-over-ocean steam blast plumes each frame!
func update_water_fx(world_water_pos: Vector3, radial_up: Vector3, hull_radius_m: float,
		in_water_k: float, water_speed: float, engine_blast_k: float) -> void:
	if in_water_k <= 0.02 and engine_blast_k <= 0.02:
		_wake_spray.emitting = false
		_engine_water_blast.emitting = false
		return

	_align_to_up(world_water_pos, radial_up)
	var r_sc := clampf(hull_radius_m, 1.4, 6.5)

	if in_water_k > 0.05:
		_wake_spray.emission_ring_radius = r_sc * 1.02
		_wake_spray.emission_ring_inner_radius = r_sc * 0.62
		var spd_k := clampf(water_speed / 8.0, 0.0, 1.8)
		_wake_spray.initial_velocity_min = 1.2 + spd_k * 3.0
		_wake_spray.initial_velocity_max = 3.2 + spd_k * 7.2
		_wake_spray.emitting = true
	else:
		_wake_spray.emitting = false

	if engine_blast_k > 0.04:
		_engine_water_blast.emission_ring_radius = r_sc * 1.25
		_engine_water_blast.initial_velocity_min = 8.0 * engine_blast_k
		_engine_water_blast.initial_velocity_max = 22.0 * engine_blast_k
		_engine_water_blast.scale_amount_max = 2.6 + 2.2 * engine_blast_k
		_engine_water_blast.emitting = true
	else:
		_engine_water_blast.emitting = false
