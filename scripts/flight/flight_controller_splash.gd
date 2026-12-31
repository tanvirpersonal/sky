extends "res://scripts/flight/flight_controller.gd"

## A rocket floating on its side cannot lift off, so its splashdown pop-up must not offer it.


func _on_landed_safely(body: CelestialBody, impact_speed: float) -> void:
	super(body, impact_speed)
	if vessel.is_splashed and vessel._float_profile(body)["lie_flat"]:
		modal_body.text = modal_body.text.replace(
			"Scan or fire engines to take off again!",
			"It floats on its side: scan the sea, but it cannot lift off lying down.")
