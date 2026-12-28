extends RefCounted

## Builds a whole star system from one number: the same seed always gives the same worlds.
## The star keeps the id "solis", which the flight code takes to mean "the sun".

const FIRST := ["Ar", "Bel", "Cor", "Dra", "El", "Ith", "Kel", "Lyr", "Mor", "Nyx", "Or", "Ser", "Tal", "Vel", "Zan"]
const LAST := ["a", "ara", "eon", "ia", "ion", "is", "os", "une", "yra", "eth"]
const STARS := [
	["Red Dwarf", Color(1.0, 0.52, 0.34)], ["Orange Star", Color(1.0, 0.76, 0.48)],
	["Yellow Star", Color(1.0, 0.94, 0.80)], ["White Star", Color(0.93, 0.96, 1.0)],
	["Blue Giant", Color(0.62, 0.76, 1.0)],
]
const ROMAN := ["I", "II", "III", "IV", "V", "VI"]


static func star_name(rng: RandomNumberGenerator) -> String:
	return FIRST[rng.randi() % FIRST.size()] + LAST[rng.randi() % LAST.size()]


static func build(solar: SolarSystem, seed_value: int) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash("skyward-%d" % seed_value)
	solar.bodies.clear()
	solar.body_order.clear()
	var kind: Array = STARS[rng.randi() % STARS.size()]
	var sun := CelestialBody.new()
	sun.id = "solis"
	sun.display_name = star_name(rng)
	sun.subtitle = kind[0]
	sun.is_star = true
	sun.radius = 436.0 * 12000.0
	sun.gravity_surface = 17.14
	sun.soi_radius = 5.0e10
	sun.color_peak = kind[1]
	sun.map_color = kind[1]
	sun.setup_noise()
	solar._add(sun)

	var count := rng.randi_range(3, 6)
	var home := rng.randi_range(1, mini(2, count - 1)) # this one always has air and sea
	var orbit := rng.randf_range(14000.0, 18000.0) * 12000.0
	for i in count:
		var p := _world(rng, "x%d" % i, "%s %s" % [sun.display_name, ROMAN[i]], i == home)
		p.parent_id = "solis"
		p.orbit_radius = orbit
		orbit *= rng.randf_range(1.45, 1.8)
		solar._add(p)
		if p.radius > 6000.0 and rng.randf() < 0.45:
			var m := _world(rng, "x%dm" % i, p.display_name + "a", false)
			m.parent_id = p.id
			m.radius = rng.randf_range(2200.0, 3400.0)
			m.gravity_surface = rng.randf_range(1.2, 2.8)
			m.has_atmosphere = false
			m.has_ocean = false
			m.atmo_height = 0.0
			m.orbit_radius = p.radius * rng.randf_range(15.0, 24.0)
			m.setup_noise()
			solar._add(m)

	for bid in solar.body_order:
		var b: CelestialBody = solar.bodies[bid]
		if b.parent_id != "":
			var parent: CelestialBody = solar.bodies[b.parent_id]
			b.orbit_angular_speed = sqrt(parent.mu / pow(b.orbit_radius, 3.0))
			b.soi_radius = b.orbit_radius * pow(b.mu / parent.mu, 0.4)


static func _world(rng: RandomNumberGenerator, id: String, title: String, lively: bool) -> CelestialBody:
	var b := CelestialBody.new()
	b.id = id
	b.display_name = title
	b.radius = rng.randf_range(4500.0, 13000.0)
	b.gravity_surface = rng.randf_range(2.5, 11.0)
	b.orbit_angle_0 = rng.randf_range(0.0, TAU)
	b.rotation_speed = 0.0004
	b.noise_seed = rng.randi() % 100000
	b.terrain_amp = rng.randf_range(90.0, 220.0)
	b.terrain_freq = rng.randf_range(1.3, 2.4)
	b.has_atmosphere = lively or rng.randf() < 0.45
	b.has_ocean = lively or (b.has_atmosphere and rng.randf() < 0.35)
	var hue := rng.randf()
	var sat := rng.randf_range(0.22, 0.48) if b.has_atmosphere else rng.randf_range(0.05, 0.3)
	b.color_low = Color.from_hsv(fposmod(hue - 0.08, 1.0), sat, 0.30)
	b.color_mid = Color.from_hsv(hue, sat, 0.48)
	b.color_high = Color.from_hsv(fposmod(hue + 0.04, 1.0), sat * 0.6, 0.60)
	b.color_peak = Color.from_hsv(fposmod(hue + 0.06, 1.0), sat * 0.2, 0.90)
	if b.has_ocean:
		b.color_low = Color.from_hsv(rng.randf_range(0.52, 0.64), 0.85, 0.36) # the sea
	if b.has_atmosphere:
		var air := rng.randf()
		b.atmo_height = b.radius * 0.3
		b.atmo_scale_height = b.atmo_height * 0.2
		b.atmo_density_sl = rng.randf_range(0.5, 1.8)
		b.atmo_color = Color.from_hsv(air, 0.6, 1.0)
		b.sky_zenith_color = Color.from_hsv(air, 0.75, 0.42)
		b.sky_horizon_color = Color.from_hsv(air, 0.35, 0.95)
	b.map_color = Color.from_hsv(hue, maxf(sat, 0.3), 1.0)
	b.subtitle = "Ocean World" if b.has_ocean else ("Hazy World" if b.has_atmosphere else "Airless World")
	b.science_multiplier = 4.0
	b.setup_noise()
	return b
