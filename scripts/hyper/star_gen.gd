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
const Biomes := preload("res://scripts/hyper/biomes.gd")
const GasGiant := preload("res://scripts/hyper/gas_giant.gd")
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
		# inner worlds are hot, outer ones frozen; the home world sits in the mild belt
		var warmth := 0.55 if i == home else clampf(1.0 - float(i) / (count - 1) + rng.randf_range(-0.1, 0.1), 0.0, 1.0)
		var p := _world(rng, "x%d" % i, "%s %s" % [sun.display_name, ROMAN[i]], i == home, warmth)
		# cold outer orbits can hold a gas giant; the last one always does
		if i != home and warmth < 0.4 and (i == count - 1 or rng.randf() < 0.4):
			GasGiant.make(p, rng, rng.randi() % GasGiant.PALETTES.size())
		p.parent_id = "solis"
		p.orbit_radius = orbit
		orbit *= rng.randf_range(1.45, 1.8)
		solar._add(p)
		if p.radius > 6000.0 and rng.randf() < 0.45:
			var m := _world(rng, "x%dm" % i, p.display_name + "a", false, warmth)
			m.parent_id = p.id
			m.radius = rng.randf_range(2200.0, 3400.0)
			m.gravity_surface = rng.randf_range(1.2, 2.8)
			m.biome_kind = Biomes.Kind.ICE if warmth < 0.3 else (Biomes.Kind.VOLCANIC if warmth > 0.8 else Biomes.Kind.BARREN)
			Biomes.dress(m, rng)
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


static func _world(rng: RandomNumberGenerator, id: String, title: String, lively: bool, warmth: float) -> CelestialBody:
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
	b.warmth = warmth
	b.setup_noise() # the biome engine reads the noise
	b.biome_kind = Biomes.choose(rng, warmth, lively)
	Biomes.dress(b, rng)
	b.science_multiplier = 4.0
	b.setup_noise()
	return b
