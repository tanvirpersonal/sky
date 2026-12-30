class_name Water
extends RefCounted

## The sea as something a craft floats in: buoyancy part by part (Archimedes), water drag,
## a little swell and the splash of going in. Masses are tonnes, so water weighs 1 t/m³.

const SAFE_ENTRY := 16.0 # m/s nose or tail first
const SAFE_FLAT := 12.0  # m/s lying flat (a belly flop)
# the game's parts are far heavier for their size than real ones; counting bells, fairings
# and fittings as hull lets a fuelled rocket float low and an empty capsule ride high
const HULL := 2.0


static func is_sea(body: CelestialBody, up: Vector3) -> bool:
	if not body.has_ocean or body.get_terrain_height(up) > 0.6:
		return false
	# the launch site is flat land at sea level
	return not (body.id == "terra" and up.dot(CelestialBody.LAUNCHPAD_NORMAL) > 0.99975)


## How the sea pushes on the craft. `centre_h` is its centre of mass above still water.
## Returns {sub: share under water, force: kN along `up`, torque: kN·m in world space}.
static func push(parts: Array, ship_basis: Basis, centre_h: float, up: Vector3, g: float, time: float) -> Dictionary:
	var force := 0.0
	var torque := Vector3.ZERO
	var wet := 0.0
	var whole := 0.0
	var upright: float = absf(ship_basis.y.dot(up))
	var side: float = sqrt(maxf(1.0 - upright * upright, 0.0))
	for p in parts:
		if p["decoupled"]:
			continue
		var height: float = maxf(float(p["def"].get("height", 1.0)), 0.1)
		var r: float = maxf(float(p["def"].get("radius", 0.6)), 0.1)
		var volume: float = PI * r * r * height * HULL
		var arm: Vector3 = ship_basis * (p["local_pos"] as Vector3)
		# half of how tall the part stands the way it now lies
		var half: float = 0.5 * height * upright + r * side
		var swell: float = 0.22 * sin(time * 1.3 + arm.x * 0.35) + 0.12 * sin(time * 2.1 + arm.z * 0.6)
		var under: float = clampf(0.5 - (centre_h + arm.dot(up) - swell) / (2.0 * half), 0.0, 1.0)
		var lift: float = volume * under * g
		force += lift
		torque += arm.cross(up * lift)
		wet += volume * under
		whole += volume
	return {"sub": wet / maxf(whole, 0.001), "force": force, "torque": torque}


## A burst of spray thrown up where something hits the water.
# `rel` is the spot measured from the planet's centre: the planet is on the move, so the
# flight screen keeps the spray there with follow()
static func splash(parent: Node3D, at: Vector3, rel: Vector3, up: Vector3, speed: float, g: float) -> void:
	var burst := GPUParticles3D.new()
	burst.one_shot = true
	burst.local_coords = true
	burst.visibility_aabb = AABB(Vector3.ONE * -40.0, Vector3.ONE * 80.0)
	burst.set_meta("sea_spot", rel)
	burst.explosiveness = 0.9
	burst.amount = int(clampf(speed * 14.0, 40.0, 220.0))
	burst.lifetime = 1.8
	var pm := ParticleProcessMaterial.new()
	pm.direction = up
	pm.spread = 42.0
	pm.initial_velocity_min = 2.0 + speed * 0.25
	pm.initial_velocity_max = 5.0 + speed * 0.9
	pm.gravity = -up * g
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	pm.emission_sphere_radius = 1.6
	pm.scale_min = 0.4
	pm.scale_max = 1.4
	burst.process_material = pm
	var drop := QuadMesh.new()
	drop.size = Vector2(0.55, 0.55)
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	mat.billboard_keep_scale = true
	mat.albedo_texture = ExhaustFX._get_soft_smoke_texture()
	mat.albedo_color = Color(0.86, 0.93, 0.98, 0.8)
	drop.material = mat
	burst.draw_pass_1 = drop
	burst.position = at
	parent.add_child(burst)
	burst.emitting = true
	burst.finished.connect(burst.queue_free)


static func follow(parent: Node3D, body_pos_d: PackedFloat64Array, origin_d: PackedFloat64Array) -> void:
	for c in parent.get_children():
		if c.has_meta("sea_spot"):
			var centre := OrbitalMath.to_vec3(OrbitalMath.sub64(body_pos_d, origin_d))
			(c as Node3D).position = centre + (c.get_meta("sea_spot") as Vector3)
