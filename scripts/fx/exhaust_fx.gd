class_name ExhaustFX
extends Node3D

## Cinematic Multi-Layer Volumetric Rocket Engine Fire & Exhaust Wake:
##   - Layer 0: Blinding white-gold supersonic combustion core & pulsing Mach shock diamonds
##   - Layer 1: Roaring turbulent solar-amber & molten-orange billowing fire tongues w/ 3D vertex flutter
##   - Layer 2: Wide glowing afterburning flame aura (atmo) -> ethereal blue-lavender/peach KSP2 vacuum bell (space)
##   - Lush warm-fire-illuminated rolling exhaust smoke cloud trail (zero sparse grey dots!)
##   - High-speed incandescent golden combustion ember sparks whipping backward through the flame!
##   - Rapidly flickering warm dynamic OmniLight3D illuminating nozzles, landing legs & hull skirts.

var plume_layers: Array[MeshInstance3D] = []
var plume_mats: Array[ShaderMaterial] = []
var nozzle_light: OmniLight3D
var smoke_particles: GPUParticles3D
var spark_particles: GPUParticles3D
var base_scale: float = 1.0
var is_srb: bool = false
var _flicker_t: float = 0.0

static var _smoke_tex: ImageTexture = null
static var _spark_tex: ImageTexture = null


static func _get_soft_smoke_texture() -> ImageTexture:
	if _smoke_tex != null:
		return _smoke_tex
	var sz := 64
	var img := Image.create(sz, sz, false, Image.FORMAT_RGBA8)
	var center := (sz - 1) * 0.5
	for y in range(sz):
		for x in range(sz):
			var dx := (x - center) / center
			var dy := (y - center) / center
			var r := sqrt(dx * dx + dy * dy)
			var a := clampf(1.0 - r, 0.0, 1.0)
			a = a * a * (3.0 - 2.0 * a)
			# Soft cloudy turbulent puff edge so overlapping smoke forms a seamless billowing cloud!
			var n := 0.78 + 0.14 * sin(x * 0.34 + y * 0.27) * cos(x * 0.21 - y * 0.38) + 0.08 * sin(x * 0.65 - y * 0.55)
			img.set_pixel(x, y, Color(1.0, 1.0, 1.0, clampf(a * n, 0.0, 1.0)))
	_smoke_tex = ImageTexture.create_from_image(img)
	return _smoke_tex


static func _get_spark_texture() -> ImageTexture:
	if _spark_tex != null:
		return _spark_tex
	var sz := 32
	var img := Image.create(sz, sz, false, Image.FORMAT_RGBA8)
	var c := (sz - 1) * 0.5
	for y in range(sz):
		for x in range(sz):
			var dx := (x - c) / (c * 0.38)
			var dy := (y - c) / c
			var r := sqrt(dx * dx + dy * dy)
			var a := pow(clampf(1.0 - r, 0.0, 1.0), 2.2)
			img.set_pixel(x, y, Color(1.0, 0.94, 0.72, a))
	_spark_tex = ImageTexture.create_from_image(img)
	return _spark_tex


func _build_unit_bell_mesh(segs: int, rings: int) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var ring_verts: Array[Array] = []
	for ir in range(rings + 1):
		var t: float = float(ir) / float(rings)
		var y: float = -t
		var rv: Array = []
		for s in range(segs + 1):
			var ang: float = TAU * float(s) / float(segs)
			rv.append([Vector3(cos(ang), y, sin(ang)), Vector2(float(s) / float(segs), t)])
		ring_verts.append(rv)

	for ir in range(rings):
		for s in range(segs):
			var p00 = ring_verts[ir][s]
			var p10 = ring_verts[ir][s + 1]
			var p01 = ring_verts[ir + 1][s]
			var p11 = ring_verts[ir + 1][s + 1]
			st.set_uv(p00[1]); st.add_vertex(p00[0])
			st.set_uv(p10[1]); st.add_vertex(p10[0])
			st.set_uv(p01[1]); st.add_vertex(p01[0])
			st.set_uv(p10[1]); st.add_vertex(p10[0])
			st.set_uv(p11[1]); st.add_vertex(p11[0])
			st.set_uv(p01[1]); st.add_vertex(p01[0])
	st.generate_normals()
	return st.commit()


func setup(scale_mult: float = 1.0, srb: bool = false) -> void:
	base_scale = scale_mult
	is_srb = srb

	var sh: Shader = load("res://assets/shaders/exhaust_plume.gdshader")
	# Long, heroic, billowing rocket fire bells matching real Kerolox / SRB ascent plumes!
	var configs := [
		{"segs": 26, "rings": 20, "mode": 0.0, "len": 7.6 * base_scale, "rad": 0.36 * base_scale},
		{"segs": 26, "rings": 22, "mode": 1.0, "len": 9.6 * base_scale, "rad": 0.44 * base_scale},
		{"segs": 22, "rings": 16, "mode": 2.0, "len": 11.4 * base_scale, "rad": 0.50 * base_scale},
	]

	plume_layers.clear()
	plume_mats.clear()
	for cfg in configs:
		var mi := MeshInstance3D.new()
		mi.mesh = _build_unit_bell_mesh(int(cfg["segs"]), int(cfg["rings"]))
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		# Generous custom AABB so long vertex-fluttering fire & wide vacuum plumes never frustum-cull!
		mi.custom_aabb = AABB(Vector3(-12.0 * base_scale, -34.0 * base_scale, -12.0 * base_scale),
				Vector3(24.0 * base_scale, 36.0 * base_scale, 24.0 * base_scale))

		var pm := ShaderMaterial.new()
		pm.shader = sh
		pm.set_shader_parameter("layer_mode", float(cfg["mode"]))
		pm.set_shader_parameter("plume_length", float(cfg["len"]))
		pm.set_shader_parameter("base_radius", float(cfg["rad"]))
		pm.set_shader_parameter("is_srb_f", 1.0 if is_srb else 0.0)
		if is_srb:
			pm.set_shader_parameter("core_color", Color(1.0, 0.98, 0.84))
			pm.set_shader_parameter("mid_color", Color(1.0, 0.74, 0.26))
			pm.set_shader_parameter("outer_color", Color(1.0, 0.36, 0.06))
			pm.set_shader_parameter("vac_core_color", Color(1.0, 0.96, 0.78))
			pm.set_shader_parameter("vac_mid_color", Color(1.0, 0.68, 0.28))
			pm.set_shader_parameter("vac_outer_color", Color(1.0, 0.36, 0.08))
		else:
			# Authentic Kerolox/RP-1 sea-level golden-orange combustion fire -> KSP2 blue-lavender vacuum fan!
			pm.set_shader_parameter("core_color", Color(1.0, 0.98, 0.86))
			pm.set_shader_parameter("mid_color", Color(1.0, 0.62, 0.14))
			pm.set_shader_parameter("outer_color", Color(1.0, 0.28, 0.04))
			pm.set_shader_parameter("vac_core_color", Color(0.86, 0.95, 1.0))
			pm.set_shader_parameter("vac_mid_color", Color(0.46, 0.56, 1.0))
			# blue to the tail: a peach fringe turned the whole plume red seen from astern
			pm.set_shader_parameter("vac_outer_color", Color(0.42, 0.58, 1.0))

		mi.material_override = pm
		mi.visible = false
		add_child(mi)
		plume_layers.append(mi)
		plume_mats.append(pm)

	nozzle_light = OmniLight3D.new()
	nozzle_light.light_color = Color(1.0, 0.64, 0.24) if is_srb else Color(1.0, 0.68, 0.28)
	nozzle_light.light_energy = 0.0
	nozzle_light.omni_range = 34.0 * base_scale
	nozzle_light.omni_attenuation = 1.15
	nozzle_light.position = Vector3(0.0, -0.85, 0.0)
	add_child(nozzle_light)

	# Lush, warm-fire-illuminated rolling exhaust cloud wake (seamless billowing golden-cream exhaust cloud!)
	smoke_particles = GPUParticles3D.new()
	smoke_particles.amount = 64 if is_srb else 52
	smoke_particles.lifetime = 1.60
	smoke_particles.emitting = false
	smoke_particles.local_coords = false
	smoke_particles.position = Vector3(0.0, -3.6 * base_scale, 0.0)
	smoke_particles.visibility_aabb = AABB(Vector3(-45, -140, -45), Vector3(90, 160, 90))

	var pmat := ParticleProcessMaterial.new()
	pmat.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	pmat.emission_sphere_radius = 0.45 * base_scale
	pmat.direction = Vector3(0.0, -1.0, 0.0)
	pmat.spread = 10.0 if not is_srb else 15.0
	pmat.initial_velocity_min = 12.0 * base_scale
	pmat.initial_velocity_max = 22.0 * base_scale
	pmat.damping_min = 3.8
	pmat.damping_max = 6.8
	pmat.gravity = Vector3.ZERO
	pmat.scale_min = 2.20 * base_scale
	pmat.scale_max = 4.20 * base_scale
	var sc_curve := CurveTexture.new()
	var c := Curve.new()
	c.add_point(Vector2(0.0, 0.40))
	c.add_point(Vector2(0.28, 1.10))
	c.add_point(Vector2(1.0, 2.55))
	sc_curve.curve = c
	pmat.scale_curve = sc_curve

	# Warm glowing amber-lit smoke near the fire -> creamy golden exhaust cloud -> soft fading wake!
	var ramp := GradientTexture1D.new()
	var g := Gradient.new()
	g.offsets = PackedFloat32Array([0.0, 0.16, 0.46, 0.80, 1.0])
	g.colors = PackedColorArray([
		Color(1.00, 0.72, 0.30, 0.0),
		Color(1.00, 0.70, 0.34, 0.44 if is_srb else 0.32),
		Color(0.95, 0.80, 0.64, 0.32 if is_srb else 0.22),
		Color(0.84, 0.84, 0.86, 0.12),
		Color(0.78, 0.80, 0.84, 0.0),
	])
	ramp.gradient = g
	pmat.color_ramp = ramp
	smoke_particles.process_material = pmat

	var qm := QuadMesh.new()
	qm.size = Vector2(2.6, 2.6)
	var draw_mat := StandardMaterial3D.new()
	draw_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	draw_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	draw_mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	draw_mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	draw_mat.billboard_keep_scale = true
	draw_mat.vertex_color_use_as_albedo = true
	draw_mat.albedo_texture = _get_soft_smoke_texture()
	draw_mat.albedo_color = Color(1.0, 0.96, 0.90, 0.85)
	qm.material = draw_mat
	smoke_particles.draw_pass_1 = qm
	add_child(smoke_particles)

	# Incandescent high-speed combustion ember sparks shooting through the flame core!
	spark_particles = GPUParticles3D.new()
	spark_particles.amount = 28 if is_srb else 18
	spark_particles.lifetime = 0.48
	spark_particles.emitting = false
	spark_particles.local_coords = false
	spark_particles.position = Vector3(0.0, -0.45 * base_scale, 0.0)
	spark_particles.visibility_aabb = AABB(Vector3(-24, -60, -24), Vector3(48, 70, 48))

	var spmat := ParticleProcessMaterial.new()
	spmat.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_RING
	spmat.emission_ring_radius = 0.24 * base_scale
	spmat.emission_ring_inner_radius = 0.05 * base_scale
	spmat.emission_ring_height = 0.2
	spmat.emission_ring_axis = Vector3(0, 1, 0)
	spmat.direction = Vector3(0.0, -1.0, 0.0)
	spmat.spread = 9.0
	spmat.initial_velocity_min = 24.0 * base_scale
	spmat.initial_velocity_max = 42.0 * base_scale
	spmat.gravity = Vector3.ZERO
	spmat.scale_min = 0.16 * base_scale
	spmat.scale_max = 0.36 * base_scale
	var sp_ramp := GradientTexture1D.new()
	var sg := Gradient.new()
	sg.offsets = PackedFloat32Array([0.0, 0.35, 1.0])
	sg.colors = PackedColorArray([
		Color(1.0, 0.98, 0.82, 1.0),
		Color(1.0, 0.62, 0.16, 0.90),
		Color(1.0, 0.22, 0.04, 0.0),
	])
	sp_ramp.gradient = sg
	spmat.color_ramp = sp_ramp
	spark_particles.process_material = spmat

	var sqm := QuadMesh.new()
	sqm.size = Vector2(0.24, 1.35)
	var sdraw := StandardMaterial3D.new()
	sdraw.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	sdraw.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	sdraw.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	sdraw.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	sdraw.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	sdraw.billboard_keep_scale = true
	sdraw.vertex_color_use_as_albedo = true
	sdraw.albedo_texture = _get_spark_texture()
	sqm.material = sdraw
	spark_particles.draw_pass_1 = sqm
	add_child(spark_particles)


func update_exhaust(throttle: float, atmo_density: float) -> void:
	var active: bool = throttle > 0.01
	# Keep blazing golden-amber Kerolox combustion fire throughout lower & mid atmosphere (rho > 0.22),
	# transitioning smoothly into ethereal blue-lavender KSP2 vacuum expansion only in thin upper air & space!
	var vac: float = 1.0 - smoothstep(0.004, 0.26, atmo_density)
	_flicker_t = Time.get_ticks_msec() * 0.001
	for i in range(plume_layers.size()):
		plume_layers[i].visible = active
		if active:
			plume_mats[i].set_shader_parameter("throttle", throttle)
			plume_mats[i].set_shader_parameter("vacuum_factor", vac)
	if active:
		var flk := 0.86 + 0.10 * sin(_flicker_t * 31.0) + 0.06 * cos(_flicker_t * 53.0)
		nozzle_light.light_energy = throttle * (7.2 if is_srb else 5.6) * flk
		nozzle_light.light_color = Color(1.0, 0.62, 0.22).lerp(Color(0.76, 0.72, 1.0), vac * 0.45)
		smoke_particles.emitting = atmo_density > 0.04 or (is_srb and atmo_density > 0.01)
		spark_particles.emitting = atmo_density > 0.02 or is_srb
	else:
		nozzle_light.light_energy = 0.0
		smoke_particles.emitting = false
		spark_particles.emitting = false


## Spawns a dramatic fiery explosion burst in world space on hard crash!
static func spawn_explosion(parent: Node3D, world_pos: Vector3) -> void:
	var holder := Node3D.new()
	holder.position = world_pos
	parent.add_child(holder)

	var burst := GPUParticles3D.new()
	burst.one_shot = true
	burst.explosiveness = 0.95
	burst.amount = 64
	burst.lifetime = 1.6
	var pm := ParticleProcessMaterial.new()
	pm.direction = Vector3(0, 1, 0)
	pm.spread = 180.0
	pm.initial_velocity_min = 4.0
	pm.initial_velocity_max = 19.0
	pm.damping_min = 2.0
	pm.damping_max = 5.0
	pm.scale_min = 0.8
	pm.scale_max = 3.0
	pm.color = Color(1.0, 0.48, 0.12, 0.92)
	burst.process_material = pm

	var qm := QuadMesh.new()
	qm.size = Vector2(1.4, 1.4)
	var dm := StandardMaterial3D.new()
	dm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	dm.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	dm.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	dm.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	dm.billboard_keep_scale = true
	dm.vertex_color_use_as_albedo = true
	dm.albedo_texture = _get_soft_smoke_texture()
	dm.emission_enabled = true
	dm.emission = Color(1.0, 0.42, 0.08)
	dm.emission_energy_multiplier = 2.6
	dm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	qm.material = dm
	burst.draw_pass_1 = qm
	burst.emitting = true
	holder.add_child(burst)

	var flash := OmniLight3D.new()
	flash.light_color = Color(1.0, 0.55, 0.18)
	flash.light_energy = 14.0
	flash.omni_range = 45.0
	holder.add_child(flash)

	var tw := holder.create_tween()
	tw.tween_property(flash, "light_energy", 0.0, 0.9)
	tw.tween_callback(holder.queue_free).set_delay(1.8)
