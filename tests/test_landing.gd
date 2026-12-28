extends SceneTree
## Jumps into generated systems and sets the ship down gently on every solid world.
## Run: godot --headless --fixed-fps 60 -s tests/test_landing.gd
var f
var h
var n := 0
var systems := [1, 2, 3, 5, 8]
var queue: Array = []
var body
var start := 0
var ok := 0
var bad: Array = []

func _initialize() -> void:
	f = load("res://scenes/flight.tscn").instantiate()
	root.add_child(f)
	current_scene = f

func _find(node):
	if node.has_method("_arrive"):
		return node
	for c in node.get_children():
		var r = _find(c)
		if r:
			return r
	return null

func _drop() -> void:
	body = queue.pop_front()
	var v = f.vessel
	var up := Vector3(0.3, 0.9, 0.31).normalized()
	var ground: float = body.radius + body.get_terrain_height(up)
	var r: float = ground - v.get_lowest_local_y() + 1.0
	v.state = v.VesselState.FLYING
	v.landed_body = null
	v.throttle = 0.0
	v.ang_vel = Vector3.ZERO
	v.ship_basis = Basis(Quaternion(Vector3.UP, up))
	f.solar.update_positions(f.sim_time)
	v.pos_d = OrbitalMath.add64(body.pos_d, OrbitalMath.v64(up.x * r, up.y * r, up.z * r))
	v.vel_d = body.vel_d.duplicate()
	f.dominant_body = body
	f.origin_d = v.pos_d.duplicate()
	start = n

func _process(_d: float) -> bool:
	n += 1
	if n < 5:
		return false
	if body != null:
		if n - start < 180:
			return false
		var v = f.vessel
		var alt: float = v.current_altitude_agl
		if v.state == v.VesselState.LANDED and v.landed_body == body:
			ok += 1
		else:
			bad.append("%s (%s) state=%d agl=%.1f g=%.1f" % [body.display_name, body.subtitle, v.state, alt, body.gravity_surface])
		body = null
	if queue.is_empty():
		if systems.is_empty():
			print("landed on %d worlds, failed %d" % [ok, bad.size()])
			for line in bad:
				print("  ", line)
			quit(0 if bad.is_empty() else 1)
			return true
		h = _find(f)
		h._arrive(systems.pop_front())
		for bid in f.solar.body_order:
			var b = f.solar.get_body(bid)
			if not b.is_star and not b.is_gas:
				queue.append(b)
		return false
	_drop()
	return false
