extends Node3D

## A 3D relativistic wormhole mouth hanging in space: a crystal gravitational-lensing sphere
## that reveals the destination galaxy inside its throat and bends starlight & distant worlds
## into concentric Einstein arcs around its perimeter. Driven by assets/shaders/wormhole_sphere.gdshader.

const HALO := 3.2

var throat_radius := 62.0
var reveal := 0.0
var flash := 0.0
var rim_teal_mix := 0.48
var lens_strength := 1.05
var mat: ShaderMaterial
var _depth_mat: ShaderMaterial
var _ball: MeshInstance3D
var _glow: OmniLight3D
var _t := 0.0


func _init() -> void:
	_ball = MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 1.0
	sm.height = 2.0
	sm.radial_segments = 64
	sm.rings = 32
	_ball.mesh = sm
	_ball.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_ball.extra_cull_margin = 32.0
	mat = ShaderMaterial.new()
	mat.shader = preload("res://assets/shaders/wormhole_sphere.gdshader")
	mat.set_shader_parameter("halo_scale", HALO)
	# the mouth first, then its depth: both ahead of rings (priority 2) and air shells (1)
	mat.render_priority = -2
	_depth_mat = ShaderMaterial.new()
	_depth_mat.shader = preload("res://assets/shaders/wormhole_depth.gdshader")
	_depth_mat.render_priority = -1
	mat.next_pass = _depth_mat
	_ball.material_override = mat
	add_child(_ball)

	# Soft warm glow cast onto nearby spacecraft hull panels from the far galaxy inside the mouth
	_glow = OmniLight3D.new()
	_glow.light_color = Color(1.0, 0.87, 0.68)
	_glow.shadow_enabled = false
	add_child(_glow)


## near: sky on this side; far: sky seen through the throat
func set_skies(near_tex: Texture2D, near_turn: Basis, far_tex: Texture2D, far_turn: Basis, far_tint := Color(1.06, 0.98, 0.90)) -> void:
	if near_tex != null:
		mat.set_shader_parameter("near_map", near_tex)
	mat.set_shader_parameter("near_turn", near_turn)
	if far_tex != null:
		mat.set_shader_parameter("far_map", far_tex)
	mat.set_shader_parameter("far_turn", far_turn)
	mat.set_shader_parameter("far_tint", Vector3(far_tint.r, far_tint.g, far_tint.b))


func _process(delta: float) -> void:
	_t += delta
	var r := throat_radius
	_ball.scale = Vector3.ONE * r * HALO
	mat.set_shader_parameter("throat_radius", r)
	mat.set_shader_parameter("reveal", reveal)
	_depth_mat.set_shader_parameter("throat_radius", r)
	_depth_mat.set_shader_parameter("reveal", reveal)
	mat.set_shader_parameter("flash", flash)
	mat.set_shader_parameter("rim_teal_mix", rim_teal_mix)
	mat.set_shader_parameter("lens_strength", lens_strength)
	mat.set_shader_parameter("time_s", _t)
	_glow.omni_range = r * 5.0
	_glow.light_energy = (0.75 * reveal + 5.5 * flash)
	visible = reveal > 0.001 or flash > 0.001
