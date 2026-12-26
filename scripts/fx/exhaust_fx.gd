class_name ExhaustFX
extends Node3D

## Procedural rocket engine exhaust plume cone + warm nozzle light + atmospheric smoke particles,
## plus static helpers for Reentry Plasma Glow and Crash Explosion bursts.

var plume_mesh: MeshInstance3D
var plume_mat: ShaderMaterial
var nozzle_light: OmniLight3D
var smoke_particles: GPUParticles3D
var base_scale: float = 1.0
var is_srb: bool = false


func setup(scale_mult: float = 1.0, srb: bool = false) -> void:
	base_scale = scale_mult
	is_srb = srb

	# Elongated tapered cone pointing along -Y (from nozzle exit 0 down to -3.6m)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var segs: int = 18
	var rings: int = 6
	var length: float = 3.4 * base_scale
	var r0: float = 0.28 * base_scale
	var r_mid: float = 0.44 * base_scale
	var r_end: float = 0.06 * base_scale

	var ring_verts: Array[Array] = []
	for ir in range(rings + 1):
		var t: float = float(ir) / float(rings)
		var y: float = -t * length
		var r: float = lerpf(r0, r_mid, minf(t * 2.5, 1.0)) if t < 0.4 else lerpf(r_mid, r_end, (t - 0.4) / 0.6)
		var rv: Array = []
		for s in range(segs + 1):
			var ang: float = TAU * float(s) / float(segs)
			rv.append([Vector3(cos(ang) * r, y, sin(ang) * r), Vector2(float(s) / float(segs), t)])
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

	plume_mesh = MeshInstance3D.new()
	plume_mesh.mesh = st.commit()
	plume_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	plume_mat = ShaderMaterial.new()
	plume_mat.shader = load("res://assets/shaders/exhaust_plume.gdshader")
	if is_srb:
		plume_mat.set_shader_parameter("core_color", Color(1.0, 0.94, 0.68))
		plume_mat.set_shader_parameter("outer_color", Color(1.0, 0.34, 0.05))
	else:
		plume_mat.set_shader_parameter("core_color", Color(0.85, 0.95, 1.0))
		plume_mat.set_shader_parameter("outer_color", Color(1.0, 0.50, 0.14))
	plume_mesh.material_override = plume_mat
	plume_mesh.visible = false
	add_child(plume_mesh)

	nozzle_light = OmniLight3D.new()
	nozzle_light.light_color = Color(1.0, 0.68, 0.32) if is_srb else Color(1.0, 0.78, 0.48)
	nozzle_light.light_energy = 0.0
	nozzle_light.omni_range = 16.0 * base_scale
	nozzle_light.position = Vector3(0.0, -0.5, 0.0)
	add_child(nozzle_light)

	# Exhaust smoke & spark particles
	smoke_particles = GPUParticles3D.new()
	smoke_particles.amount = 28 if is_srb else 18
	smoke_particles.lifetime = 0.85
	smoke_particles.emitting = false
	smoke_particles.local_coords = false

	var pmat := ParticleProcessMaterial.new()
	pmat.direction = Vector3(0.0, -1.0, 0.0)
	pmat.spread = 14.0 if not is_srb else 22.0
	pmat.initial_velocity_min = 9.0 * base_scale
	pmat.initial_velocity_max = 16.0 * base_scale
	pmat.gravity = Vector3.ZERO
	pmat.scale_min = 0.35 * base_scale
	pmat.scale_max = 1.45 * base_scale
	pmat.color = Color(0.92, 0.86, 0.78, 0.55) if is_srb else Color(0.95, 0.80, 0.60, 0.35)
	smoke_particles.process_material = pmat

	var sm := SphereMesh.new()
	sm.radius = 0.42
	sm.height = 0.84
	sm.radial_segments = 8
	sm.rings = 4
	var draw_mat := StandardMaterial3D.new()
	draw_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	draw_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	draw_mat.vertex_color_use_as_albedo = true
	draw_mat.albedo_color = Color(0.94, 0.90, 0.85, 0.45)
	sm.material = draw_mat
	smoke_particles.draw_pass_1 = sm
	add_child(smoke_particles)


func update_exhaust(throttle: float, atmo_density: float) -> void:
	var active: bool = throttle > 0.01
	plume_mesh.visible = active
	if active:
		var vac: float = clampf(1.0 - atmo_density * 1.1, 0.0, 1.0)
		plume_mat.set_shader_parameter("throttle", throttle)
		plume_mat.set_shader_parameter("vacuum_factor", vac)
		nozzle_light.light_energy = throttle * (4.5 if is_srb else 3.2)
		smoke_particles.emitting = atmo_density > 0.05 or is_srb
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
	pm.scale_min = 0.6
	pm.scale_max = 2.4
	pm.color = Color(1.0, 0.48, 0.12, 0.92)
	burst.process_material = pm

	var sm := SphereMesh.new()
	sm.radius = 0.6
	sm.height = 1.2
	sm.radial_segments = 8
	sm.rings = 4
	var dm := StandardMaterial3D.new()
	dm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	dm.emission_enabled = true
	dm.emission = Color(1.0, 0.42, 0.08)
	dm.emission_energy_multiplier = 2.6
	dm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	sm.material = dm
	burst.draw_pass_1 = sm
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
