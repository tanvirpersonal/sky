extends RefCounted

## Builds a whole star system from one number: the same seed always gives the same worlds.
## The star keeps the id "solis", which the flight code takes to mean "the sun".

const FIRST := ["Ar", "Bel", "Cor", "Dra", "El", "Ith", "Kel", "Lyr", "Mor", "Nyx", "Or", "Ser", "Tal", "Vel", "Zan"]
const LAST := ["a", "ara", "eon", "ia", "ion", "is", "os", "une", "yra", "eth"]
const Biomes := preload("res://scripts/hyper/biomes.gd")
const GasGiant := preload("res://scripts/hyper/gas_giant.gd")
const ROMAN := ["I", "II", "III", "IV", "V", "VI", "VII", "VIII", "IX"]


static func star_name(rng: RandomNumberGenerator) -> String:
	return FIRST[rng.randi() % FIRST.size()] + LAST[rng.randi() % LAST.size()]


const Rules := preload("res://scripts/solar/star_generator.gd")
const AU_M := 1.9e8            # one AU in game metres (Solis system scale)
const SUN_R := 436.0 * 12000.0
const SUN_MU := 4.69e14
const STAR_KINDS := {
	"red_dwarf": ["Red Dwarf", Color(1.0, 0.52, 0.34)], "sun_like": ["Yellow Star", Color(1.0, 0.94, 0.80)],
	"bright": ["Blue-White Star", Color(0.62, 0.76, 1.0)], "red_giant": ["Red Giant", Color(1.0, 0.40, 0.22)],
	"white_dwarf": ["White Dwarf", Color(0.90, 0.95, 1.0)],
}


# the rules decide what the system holds; some rolls have nothing to land on, so roll again
static func rules_for(seed_value: int) -> Dictionary:
	var data := Rules.generate(seed_value)
	var k := 1
	while not data.planets.any(func(p): return p.landable):
		data = Rules.generate(seed_value + k * 99991)
		k += 1
	return data


static func build(solar: SolarSystem, seed_value: int) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash("skyward-%d" % seed_value)
	var data := rules_for(seed_value)
	solar.bodies.clear()
	solar.body_order.clear()

	var name := star_name(rng)
	var sun := _sun("solis", name, data.stars[0])
	if data.binary == "circumbinary":
		# the pair is flown around as one mass sitting on the primary
		sun.gravity_surface = SUN_MU * data.mass / (sun.radius * sun.radius)
		sun.setup_noise()
	if data.binary != "":
		sun.subtitle += " (binary)"
	solar._add(sun)
	var keep_out := sun.radius * 2.5
	if data.binary != "":
		var other := _sun("star_b", name + " B", data.stars[1])
		other.parent_id = "solis"
		if data.binary == "circumbinary":
			other.orbit_radius = (sun.radius + other.radius) * 1.6
			keep_out = maxf(keep_out, other.orbit_radius * 3.0)
		else:
			other.orbit_radius = minf(data.separation_au * AU_M, 3.0e10)
		solar._add(other)

	var prev := 0.0
	for i in data.planets.size():
		var d: Dictionary = data.planets[i]
		var warmth := 0.55 if d.kind == "habitable" else clampf((d.temp_k - 150.0) / 350.0, 0.0, 1.0)
		var p := _world(rng, "x%d" % i, "%s %s" % [name, ROMAN[mini(i, ROMAN.size() - 1)]], d.kind == "habitable", warmth)
		if not d.landable:
			GasGiant.make(p, rng, rng.randi() % GasGiant.PALETTES.size())
			if d.kind == "ice_giant":
				p.subtitle = "Ice Giant"
				p.radius *= 0.55
				p.atmo_height = p.radius * 0.2
				p.atmo_scale_height = p.atmo_height * 0.2
		else:
			_apply(p, d, rng)
		p.parent_id = "solis"
		p.orbit_radius = maxf(d.a_au * AU_M, maxf(keep_out, prev * 1.3))
		prev = p.orbit_radius
		p.setup_noise()
		solar._add(p)
		var soi := maxf(p.orbit_radius * pow(p.mu / sun.mu, 0.4), p.radius * 2.5)
		for k in mini(d.moons.size(), 2):
			var orbit := p.radius * (6.0 + 6.0 * k)
			if orbit > soi * 0.8:
				break # the planet cannot hold a moon this far out
			var m := _world(rng, "x%dm%d" % [i, k], p.display_name + ["a", "b"][k], false, warmth)
			m.parent_id = p.id
			m.radius = clampf(d.moons[k].radius_m, 2200.0, 3400.0)
			m.gravity_surface = clampf(d.moons[k].gravity, 1.2, 2.8)
			m.biome_kind = Biomes.Kind.ICE if warmth < 0.3 else (Biomes.Kind.VOLCANIC if warmth > 0.8 else Biomes.Kind.BARREN)
			Biomes.dress(m, rng)
			m.has_atmosphere = false
			m.has_ocean = false
			m.atmo_height = 0.0
			m.orbit_radius = orbit
			m.setup_noise()
			solar._add(m)

	for bid in solar.body_order:
		var b: CelestialBody = solar.bodies[bid]
		if b.parent_id != "":
			var parent: CelestialBody = solar.bodies[b.parent_id]
			b.orbit_angular_speed = sqrt(parent.mu / pow(b.orbit_radius, 3.0))
			if not b.is_star:
				b.soi_radius = maxf(b.orbit_radius * pow(b.mu / parent.mu, 0.4), b.radius * 2.5)


static func _sun(id: String, title: String, d: Dictionary) -> CelestialBody:
	var kind: Array = STAR_KINDS[d.type]
	var sun := CelestialBody.new()
	sun.id = id
	sun.display_name = title
	sun.subtitle = kind[0]
	sun.is_star = true
	# giants are capped so they stay drawable
	sun.radius = SUN_R * clampf(d.radius, 0.02, 12.0)
	sun.gravity_surface = SUN_MU * d.mass / (sun.radius * sun.radius)
	sun.soi_radius = 5.0e10
	sun.color_peak = kind[1]
	sun.map_color = kind[1]
	sun.setup_noise()
	return sun


# turns one rocky, lava, desert, ice or living planet into a landable world
static func _apply(p: CelestialBody, d: Dictionary, rng: RandomNumberGenerator) -> void:
	var kind: int = p.biome_kind
	match d.kind:
		"lava": kind = Biomes.Kind.VOLCANIC
		"desert": kind = Biomes.Kind.DESERT
		"ice": kind = Biomes.Kind.ICE
		"rocky": kind = Biomes.Kind.DESERT if d.atmosphere else Biomes.Kind.BARREN
	p.biome_kind = kind
	Biomes.dress(p, rng)
	p.radius = clampf(d.radius_m, 4500.0, 15000.0)
	p.gravity_surface = clampf(d.gravity, 1.6, 14.0)
	if not d.atmosphere:
		p.has_atmosphere = false
		p.has_ocean = false
		p.atmo_height = 0.0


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
