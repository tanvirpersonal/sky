extends SceneTree
func _initialize() -> void:
	var StarGen = load("res://scripts/hyper/star_gen.gd")
	var solar = load("res://scripts/solar/solar_system.gd").new()
	var bad := {}
	var stars := {}
	for s in 400:
		StarGen.build(solar, 1000 + s)
		var sun = solar.get_body("solis")
		stars[sun.subtitle] = stars.get(sun.subtitle, 0) + 1
		var prev := 0.0
		var land := 0
		for bid in solar.body_order:
			var b = solar.bodies[bid]
			if b.parent_id == "solis" and not b.is_star:
				if b.orbit_radius <= prev or b.orbit_radius - b.radius <= sun.radius: bad["orbit"] = s
				prev = b.orbit_radius
				if not b.is_gas: land += 1
			elif b.parent_id != "" and not b.is_star:
				if b.orbit_radius >= solar.bodies[b.parent_id].soi_radius: bad["moon outside SOI"] = s
		if land == 0: bad["nothing to land on"] = s
	print(stars)
	print("FAILED " + str(bad) if bad else "400 flyable systems OK")
	quit(1 if bad else 0)
