extends RefCounted

## Builds a complete flyable star system from one seed using astrophysical protoplanetary disk laws:
## Inner Rocky Worlds -> Rocky Asteroid Belt -> Ringed Gas Giants -> Cold Ice Giants -> Cold Outer Ice Ring!
## The primary star keeps id "solis", which flight_controller uses as the central light/orbit anchor.

const FIRST := ["Ar", "Bel", "Cor", "Dra", "El", "Ith", "Kel", "Lyr", "Mor", "Nyx", "Or", "Ser", "Tal", "Vel", "Zan"]
const LAST := ["a", "ara", "eon", "ia", "ion", "is", "os", "une", "yra", "eth"]
const Biomes := preload("res://scripts/hyper/biomes.gd")
const GasGiant := preload("res://scripts/hyper/gas_giant.gd")
const Rules := preload("res://scripts/solar/star_generator.gd")
const ROMAN := ["I", "II", "III", "IV", "V", "VI", "VII", "VIII", "IX"]

const AU_M := 1.9e8            # one AU in game metres (Solis system scale)
const SUN_R := 436.0 * 12000.0
const SUN_MU := 4.69e14
const STAR_KINDS := {
	"red_dwarf": ["Red Dwarf", Color(1.0, 0.52, 0.34)],
	"sun_like": ["Yellow Star", Color(1.0, 0.94, 0.80)],
	"bright": ["Blue-White Star", Color(0.62, 0.76, 1.0)],
	"red_giant": ["Red Giant", Color(1.0, 0.40, 0.22)],
	"white_dwarf": ["White Dwarf", Color(0.90, 0.95, 1.0)],
}


static func star_name(rng: RandomNumberGenerator) -> String:
	return FIRST[rng.randi() % FIRST.size()] + LAST[rng.randi() % LAST.size()]


# Guarantee every jumped-to system has at least one landable solid world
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
	solar.belts.clear()
	solar.system_meta = {
		"metallicity_feh": data.get("metallicity_feh", 0.0),
		"snow_au": data.zone.snow,
		"co_au": data.zone.get("co_line", data.zone.snow * 3.1),
		"binary": data.binary,
	}

	var name := star_name(rng)
	var sun := _sun("solis", name, data.stars[0])
	if data.binary == "circumbinary":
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
	var planet_orbits_m: Array[float] = []
	for i in data.planets.size():
		var d: Dictionary = data.planets[i]
		var warmth := 0.55 if d.kind == "habitable" else clampf((d.temp_k - 150.0) / 350.0, 0.0, 1.0)
		var p := _world(rng, "x%d" % i, "%s %s" % [name, ROMAN[mini(i, ROMAN.size() - 1)]], d.kind == "habitable", warmth)
		p.formation_zone = str(d.get("formation_zone", "inner_rocky"))
		p.equilibrium_temp_k = float(d.get("temp_k", 288.0))
		p.bulk_density_gcc = float(d.get("density_gcc", 5.2))
		p.tidally_locked = bool(d.get("tidally_locked", false))

		if not d.landable:
			# Ice giants use cold azure-cyan methane palette (index 2); gas giants use warm/green palettes!
			var pal_idx: int = 2 if d.kind == "ice_giant" else [0, 1, 3][rng.randi() % 3]
			GasGiant.make(p, rng, pal_idx)
			if d.kind == "ice_giant":
				p.subtitle = "Ice Giant"
				p.radius *= 0.58
				p.atmo_height = p.radius * 0.20
				p.atmo_scale_height = p.atmo_height * 0.20
			elif d.kind == "hot_jupiter":
				p.subtitle = "Hot Jupiter"
		else:
			_apply(p, d, rng)

		# Apply Roche-limit planetary ring system if generated!
		var ring_d: Dictionary = d.get("ring", {})
		if not ring_d.is_empty():
			p.has_ring = true
			p.ring_inner_ratio = float(ring_d.inner_ratio)
			p.ring_outer_ratio = float(ring_d.outer_ratio)
			p.ring_tilt_deg = float(ring_d.tilt_deg)
			p.ring_roll_deg = float(ring_d.roll_deg)
			p.ring_color_inner = ring_d.color_inner
			p.ring_color_outer = ring_d.color_outer
			p.ring_opacity = float(ring_d.opacity)
			p.ring_gap_pos = float(ring_d.gap_pos)
			p.ring_gap_width = float(ring_d.gap_width)
			p.ring_seed = float(ring_d.seed)
			if not p.subtitle.begins_with("Ringed"):
				p.subtitle = "Ringed " + p.subtitle

		p.parent_id = "solis"
		p.orbit_radius = maxf(d.a_au * AU_M, maxf(keep_out, prev * 1.32))
		prev = p.orbit_radius
		planet_orbits_m.append(p.orbit_radius)
		p.setup_noise()
		solar._add(p)

		var soi := maxf(p.orbit_radius * pow(p.mu / sun.mu, 0.4), p.radius * 2.5)
		var ring_clear := (p.radius * p.ring_outer_ratio * 1.48) if p.has_ring else (p.radius * 5.2)
		for k in mini(d.moons.size(), 2):
			var orbit := maxf(ring_clear, p.radius * 6.0) + p.radius * 5.5 * k
			if orbit > soi * 0.8:
				break
			var m := _world(rng, "x%dm%d" % [i, k], p.display_name + ["a", "b"][k], false, warmth)
			m.parent_id = p.id
			m.formation_zone = "moon"
			m.equilibrium_temp_k = p.equilibrium_temp_k
			m.radius = clampf(d.moons[k].radius_m, 2200.0, 3400.0)
			m.gravity_surface = clampf(d.moons[k].gravity, 1.2, 2.8)
			m.biome_kind = Biomes.Kind.ICE if warmth < 0.32 else (Biomes.Kind.VOLCANIC if warmth > 0.78 else Biomes.Kind.BARREN)
			Biomes.dress(m, rng)
			m.has_atmosphere = false
			m.has_ocean = false
			m.atmo_height = 0.0
			m.orbit_radius = orbit
			m.setup_noise()
			solar._add(m)

	# Translate protoplanetary belts (Inner Rocky Asteroid Belt & Cold Outer Ice Ring) into game metres!
	var raw_belts: Array = data.get("belts", [])
	for bd in raw_belts:
		var kind: String = str(bd.kind)
		var in_m := float(bd.inner_au) * AU_M
		var out_m := float(bd.outer_au) * AU_M
		if kind == "rocky_belt":
			# Align cleanly between the last rocky planet and first outer giant in game-metre space
			var split_idx := -1
			for i in data.planets.size():
				if data.planets[i].a_au > data.zone.snow:
					split_idx = i
					break
			if split_idx > 0 and split_idx < planet_orbits_m.size():
				var r_in := planet_orbits_m[split_idx - 1]
				var r_out := planet_orbits_m[split_idx]
				in_m = lerpf(r_in, r_out, 0.28)
				out_m = lerpf(r_in, r_out, 0.72)
		elif kind == "cold_ring" and not planet_orbits_m.is_empty():
			var outermost := planet_orbits_m[planet_orbits_m.size() - 1]
			in_m = maxf(out_m * 0.7, outermost * 1.18)
			out_m = in_m * rng.randf_range(1.32, 1.55)
		if out_m > in_m + 10000.0:
			solar.belts.append({
				"kind": kind,
				"name": str(bd.name),
				"inner_m": in_m,
				"outer_m": out_m,
				"color": bd.color,
				"speck_color": bd.speck_color,
				"opacity": float(bd.opacity),
				"seed": float(bd.seed),
			})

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
	sun.radius = SUN_R * clampf(d.radius, 0.02, 12.0)
	sun.gravity_surface = SUN_MU * d.mass / (sun.radius * sun.radius)
	sun.soi_radius = 5.0e10
	sun.color_peak = kind[1]
	sun.map_color = kind[1]
	sun.setup_noise()
	return sun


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
	b.setup_noise()
	b.biome_kind = Biomes.choose(rng, warmth, lively)
	Biomes.dress(b, rng)
	b.science_multiplier = 4.0
	b.setup_noise()
	return b
