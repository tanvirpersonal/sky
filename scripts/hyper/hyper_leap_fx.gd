extends Node3D

## Lightweight live animation controller for the HL-1 Hyper Leap Module:
## Smoothly counter-rotates the 3 Blender-sculpted electromagnetic containment rings
## and breathes the interior quantum singularity bounce light (zero shadow cost).

var _ring_eq: Node3D
var _ring_ga: Node3D
var _ring_gb: Node3D
var _core_light: OmniLight3D
var _halo_ring: MeshInstance3D
var _t: float = 0.0


func _ready() -> void:
	_ring_eq = find_child("HL_Ring_Equatorial", true, false) as Node3D
	_ring_ga = find_child("HL_Ring_GyroA", true, false) as Node3D
	_ring_gb = find_child("HL_Ring_GyroB", true, false) as Node3D
	_core_light = get_node_or_null("CoreBounceLight") as OmniLight3D
	_halo_ring = get_node_or_null("SingularityHalo") as MeshInstance3D


func _process(delta: float) -> void:
	_t += delta
	if _ring_eq != null:
		_ring_eq.rotation.y += delta * 0.42
	if _ring_ga != null:
		_ring_ga.rotation = Vector3(
			0.38 + sin(_t * 0.65) * 0.12,
			_t * 0.85,
			-0.24 + cos(_t * 0.55) * 0.10
		)
	if _ring_gb != null:
		_ring_gb.rotation = Vector3(
			-0.44 + cos(_t * 0.72) * 0.14,
			-_t * 1.25,
			0.32 + sin(_t * 0.62) * 0.12
		)
	if _halo_ring != null:
		_halo_ring.rotation.y -= delta * 0.90
		var sc: float = 1.0 + 0.045 * sin(_t * 3.2)
		_halo_ring.scale = Vector3(sc, 1.0, sc)
	if _core_light != null:
		_core_light.light_energy = 1.45 + 0.35 * sin(_t * 2.8)
