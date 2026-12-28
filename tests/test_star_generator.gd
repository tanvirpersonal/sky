extends SceneTree
const Gen = preload("res://scripts/solar/star_generator.gd")
var fails := {}

func check(ok: bool, rule: String) -> void:
	if not ok:
		fails[rule] = fails.get(rule, 0) + 1

func _initialize() -> void:
	var stars := {}
	var kinds := {}
	var binaries := {}
	for s in 5000:
		var sys := Gen.generate(s)
		check(var_to_str(sys) == var_to_str(Gen.generate(s)), "same seed same system")
		stars[sys.stars[0].type] = stars.get(sys.stars[0].type, 0) + 1
		binaries[sys.binary] = binaries.get(sys.binary, 0) + 1
		var prev: float = sys.stars[0].radius_m
		for p in sys.planets:
			kinds[p.kind] = kinds.get(p.kind, 0) + 1
			check(p.orbit_m - p.radius_m > prev, "no overlap")
			prev = p.orbit_m + p.radius_m
			if p.kind == "habitable":
				check(p.a_au >= sys.zone.hab_in and p.a_au <= sys.zone.hab_out, "habitable in zone")
			if p.kind in ["gas_giant", "ice_giant", "ice"]:
				check(p.a_au > sys.zone.snow, "giants and ice beyond snow line")
			if sys.binary == "circumbinary":
				check(p.a_au >= sys.separation_au * 3.0, "stable around both stars")
			if sys.binary == "wide":
				check(p.a_au <= sys.separation_au / 4.0, "stable inside wide pair")
	print("stars: ", stars, "\nbinary: ", binaries, "\nplanets: ", kinds)
	print("FAILED: " + str(fails) if fails else "ALL RULES PASS (5000 systems)")
	for s in 200:
		var sys := Gen.generate(s)
		if sys.binary != "" and sys.planets.size() >= 4:
			print("\nexample seed %d: %s, %s" % [s, ", ".join(sys.stars.map(func(x): return x.type)), sys.binary])
			for p in sys.planets:
				print("  %.2f AU  %-11s %4d K  g=%.1f  moons=%d" % [p.a_au, p.kind, p.temp_k, p.gravity, p.moons.size()])
			break
	quit(1 if fails else 0)
