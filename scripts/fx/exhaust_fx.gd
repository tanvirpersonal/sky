class_name ExhaustFX
extends Node3D

## KSP2-Inspired Multi-Layer Volumetric Rocket Engine Exhaust Plume:
##   - Layer 0: Inner incandescent core spindle (crisp Mach diamonds in atmo, tight white-cyan core in vac)
##   - Layer 1: Mid feathered expansion fan (dramatic wide blue-lavender -> peach/amber rays in vacuum)
##   - Layer 2: Outer gossamer vacuum halo (smoky rose-amber / indigo volumetric envelope)
##   - Soft procedural billboard smoke puffs at sea level (zero faceted sphere balls!)
##   - Warm omni nozzle bounce light illuminating landing legs & nearby hull surfaces.

var plume_layers: Array[MeshInstance3D] = []
var plume_mats: Array[ShaderMaterial] = []
var nozzle_light: OmniLight3D
var smoke_particles: GPUParticles3D
var base_scale: float = 1.0
var is_srb: bool = false

static var _smoke_tex: ImageTexture = null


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
			# Subtle wispy breakup
			var n := 0.85 + 0.15 * sin(x * 0.45 + y * 0.35) * cos(x * 0.25 - y * 0.5)
			img.set_pixel(x, y, Color(1.0, 1.0, 1.0, clampf(a * n, 0.0, 1.0)))
	_smoke_tex = ImageTexture.create_from_image(img)
	return _smoke_tex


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
	var configs := [
		{"segs": 28, "rings": 14, "mode": 0.0, "len": 3.8 * base_scale, "rad": 0.29 * base_scale},
		{"segs": 28, "rings": 16, "mode": 1.0, "len": 4.2 * base_scale, "rad": 0.34 * base_scale},
		{"segs": 24, "rings": 12, "mode": 2.0, "len": 4.6 * base_scale, "rad": 0.38 * base_scale},
	]

	plume_layers.clear()
	plume_mats.clear()
	for cfg in configs:
		var mi := MeshInstance3D.new()
		mi.mesh = _build_unit_bell_mesh(int(cfg["segs"]), int(cfg["rings"]))
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		# Large custom AABB so vertex-expanded vacuum plumes never frustum-cull!
		mi.custom_aabb = AABB(Vector3(-6.0 * base_scale, -14.0 * base_scale, -6.0 * base_scale),
				Vector3(12.0 * base_scale, 15.0 * base_scale, 12.0 * base_scale))

		var pm := ShaderMaterial.new()
		pm.shader = sh
		pm.set_shader_parameter("layer_mode", float(cfg["mode"]))
		pm.set_shader_parameter("plume_length", float(cfg["len"]))
		pm.set_shader_parameter("base_radius", float(cfg["rad"]))
		if is_srb:
			pm.set_shader_parameter("core_color", Color(1.0, 0.96, 0.72))
			pm.set_shader_parameter("mid_color", Color(1.0, 0.72, 0.32))
			pm.set_shader_parameter("outer_color", Color(1.0, 0.38, 0.08))
		else:
			# Iconic KSP2 liquid vacuum palette: cyan-white throat -> electric blue-lavender -> warm peach-amber!
			pm.set_shader_parameter("core_color", Color(0.86, 0.95, 1.0))
			pm.set_shader_parameter("mid_color", Color(0.46, 0.56, 1.0))
			pm.set_shader_parameter("outer_color", Color(1.0, 0.46, 0.26))

		mi.material_override = pm
		mi.visible = false
		add_child(mi)
		plume_layers.append(mi)
		plume_mats.append(pm)

	nozzle_light = OmniLight3D.new()
	nozzle_light.light_color = Color(1.0, 0.68, 0.32) if is_srb else Color(0.92, 0.78, 0.96)
	nozzle_light.light_energy = 0.0
	nozzle_light.omni_range = 24.0 * base_scale
	nozzle_light.position = Vector3(0.0, -0.55, 0.0)
	add_child(nozzle_light)

	# Soft volumetric radial-gradient billboard smoke puffs (atmospheric launch only!)
	smoke_particles = GPUParticles3D.new()
	smoke_particles.amount = 36 if is_srb else 24
	smoke_particles.lifetime = 0.95
	smoke_particles.emitting = false
	smoke_particles.local_coords = false

	var pmat := ParticleProcessMaterial.new()
	pmat.direction = Vector3(0.0, -1.0, 0.0)
	pmat.spread = 15.0 if not is_srb else 24.0
	pmat.initial_velocity_min = 9.0 * base_scale
	pmat.initial_velocity_max = 17.0 * base_scale
	pmat.gravity = Vector3.ZERO
	pmat.scale_min = 0.65 * base_scale
	pmat.scale_max = 2.40 * base_scale
	pmat.color = Color(0.92, 0.88, 0.82, 0.42) if is_srb else Color(0.94, 0.88, 0.80, 0.28)
	smoke_particles.process_material = pmat

	var qm := QuadMesh.new()
	qm.size = Vector2(1.25, 1.25)
	var draw_mat := StandardMaterial3D.new()
	draw_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	draw_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	draw_mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	draw_mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	draw_mat.billboard_keep_scale = true
	draw_mat.vertex_color_use_as_albedo = true
	draw_mat.albedo_texture = _get_soft_smoke_texture()
	draw_mat.albedo_color = Color(0.95, 0.91, 0.86, 0.55)
	qm.material = draw_mat
	smoke_particles.draw_pass_1 = qm
	add_child(smoke_particles)


func update_exhaust(throttle: float, atmo_density: float) -> void:
	var active: bool = throttle > 0.01
	var vac: float = clampf(1.0 - atmo_density * 1.15, 0.0, 1.0)
	for i in range(plume_layers.size()):
		plume_layers[i].visible = active
		if active:
			plume_mats[i].set_shader_parameter("throttle", throttle)
			plume_mats[i].set_shader_parameter("vacuum_factor", vac)
	if active:
		nozzle_light.light_energy = throttle * (6.0 if is_srb else 4.8)
		nozzle_light.light_color = Color(1.0, 0.66, 0.30) if is_srb else Color(1.0, 0.78, 0.50).lerp(Color(0.76, 0.72, 1.0), vac * 0.45)
		smoke_particles.emitting = atmo_density > 0.08 or (is_srb and atmo_density > 0.02)
	else:
		nozzle_light.light_energy = 0.0
		smoke_particles.emitting = false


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
