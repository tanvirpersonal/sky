extends Node

## Adds the Hyper Leap Module to the part list. Loaded after PartCatalog (see project.godot).

const PART_ID := "hyper_leap"


func _ready() -> void:
	PartCatalog._reg({
		"id": PART_ID, "name": "HL-1 Hyper Leap Module", "short_name": "Hyper Leap",
		"category": "Engines", "mfr": "Wormhole Works", "cost": 12000,
		"model": "res://assets/models/parts/part_hyper_leap.tscn",
		"icon": "res://assets/icons/parts/icon_hyper_leap.png",
		"attach_mode": "stack", "surface_attach": false, "allow_surface_children": true,
		"height": 1.10, "radius": 0.625, "top_radius": 0.625, "bottom_radius": 0.625,
		"has_top_node": true, "has_bottom_node": true,
		"dry_mass": 0.60, "fuel_mass": 0.0, "fuel_type": "none",
		"thrust_kn": 0.0, "isp_atm": 0.0, "isp_vac": 0.0, "torque": 4.0, "drag_coeff": 0.25,
		"stageable": false, "part_role": "hyper_drive", "crash_tol": 12,
		"accent": Color(0.55, 0.35, 1.0),
		"desc": "Opens a wormhole to another star system. Fly into space above the air, then press [J]. Keep it on the part of the rocket that reaches orbit.",
	})
