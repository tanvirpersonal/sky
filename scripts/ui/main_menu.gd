extends Node3D

## Original Aerospace Space Center Main Menu (Live 3D Orbital Planet Horizon Backdrop + VAB / Launch / Quality Navigation).

var planet_mesh: MeshInstance3D
var camera: Camera3D
var quality_btn: Button
const QUALITY_NAMES: Array[String] = ["Low", "Medium", "High", "Ultra"]

func _ready() -> void:
	SoundManager.stop_engine()
	_setup_3d_backdrop()
	_setup_ui()

func _setup_3d_backdrop() -> void:
	var wenv := WorldEnvironment.new()
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.015, 0.022, 0.042)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.16, 0.24, 0.38)
	env.ambient_light_energy = 0.5
	env.glow_enabled = true
	env.glow_intensity = 0.45
	wenv.environment = env
	add_child(wenv)

	var sun := DirectionalLight3D.new()
	sun.light_color = Color(1.0, 0.94, 0.82)
	sun.light_energy = 2.6
	sun.look_at_from_position(Vector3(18.0, 10.0, 12.0), Vector3.ZERO, Vector3.UP)
	add_child(sun)

	# Rotating Terra orbital horizon sphere
	planet_mesh = MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 12.0; sm.height = 24.0; sm.radial_segments = 64; sm.rings = 32
	planet_mesh.mesh = sm
	planet_mesh.position = Vector3(2.8, -9.8, -14.0)
	var pmat := StandardMaterial3D.new()
	pmat.albedo_color = Color(0.14, 0.36, 0.68)
	pmat.roughness = 0.55
	pmat.metallic = 0.08
	pmat.rim_enabled = true
	pmat.rim = 0.85
	pmat.rim_tint = 0.75
	planet_mesh.material_override = pmat
	add_child(planet_mesh)

	camera = Camera3D.new()
	camera.fov = 48.0
	add_child(camera)
	camera.look_at_from_position(Vector3(0.0, 1.5, 8.0), Vector3(1.2, -0.8, -8.0), Vector3.UP)

func _process(delta: float) -> void:
	if planet_mesh != null:
		planet_mesh.rotate_y(delta * 0.035)

func _setup_ui() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	layer.add_child(root)

	var card := PanelContainer.new()
	card.offset_left = 72
	card.offset_top = 120
	card.offset_right = 430
	card.offset_bottom = 660
	card.add_theme_stylebox_override("panel", UITheme.panel_style(Color(0.055, 0.08, 0.125, 0.93), Color(0.28, 0.44, 0.64, 0.90), 12, 1, 20))
	root.add_child(card)

	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 12)
	card.add_child(vb)

	vb.add_child(UITheme.make_label("ORBITAL AEROSPACE", 26, Color(0.96, 0.98, 1.0)))
	vb.add_child(UITheme.make_label("Vehicle Assembly Complex & Space Simulator", 12, Color(0.56, 0.82, 1.0)))
	vb.add_child(HSeparator.new())

	var enter_vab := Button.new()
	enter_vab.text = "▶  Enter Vehicle Assembly Hangar"
	enter_vab.custom_minimum_size = Vector2(0, 48)
	enter_vab.add_theme_font_size_override("font_size", 15)
	UITheme.style_button(enter_vab, Color(0.84, 0.56, 0.08), Color(1.0, 0.82, 0.30), Color(0.06, 0.06, 0.08), 8, 14, 10)
	enter_vab.pressed.connect(func(): SoundManager.play_sfx("click", -8.0); GameState.return_to_vab())
	vb.add_child(enter_vab)

	var quick_launch := Button.new()
	quick_launch.text = "🚀  Launch Active Rocket to Pad"
	quick_launch.custom_minimum_size = Vector2(0, 42)
	quick_launch.add_theme_font_size_override("font_size", 14)
	UITheme.style_button(quick_launch, Color(0.14, 0.28, 0.44), Color(0.38, 0.72, 1.0), Color.WHITE, 8, 12, 8)
	quick_launch.pressed.connect(func(): SoundManager.play_sfx("click", -8.0); GameState.launch_rocket(GameState.active_blueprint))
	vb.add_child(quick_launch)

	var systems_btn := Button.new()
	systems_btn.text = "✨  Explore Star Systems"
	systems_btn.custom_minimum_size = Vector2(0, 42)
	systems_btn.add_theme_font_size_override("font_size", 14)
	UITheme.style_button(systems_btn, Color(0.20, 0.16, 0.40), Color(0.62, 0.52, 1.0), Color.WHITE, 8, 12, 8)
	systems_btn.pressed.connect(func(): SoundManager.play_sfx("click", -8.0); get_tree().change_scene_to_file("res://scenes/system_viewer.tscn"))
	vb.add_child(systems_btn)

	quality_btn = Button.new()
	quality_btn.text = "⚙  Graphics Preset: %s" % QUALITY_NAMES[clampi(GameState.quality_preset_index, 0, 3)]
	quality_btn.custom_minimum_size = Vector2(0, 40)
	UITheme.style_button(quality_btn, Color(0.11, 0.16, 0.23), Color(0.28, 0.40, 0.56), Color.WHITE, 8, 12, 8)
	quality_btn.pressed.connect(func():
		SoundManager.play_sfx("click", -9.0)
		GameState.set_quality((GameState.quality_preset_index + 1) % 4)
		quality_btn.text = "⚙  Graphics Preset: %s" % QUALITY_NAMES[GameState.quality_preset_index]
	)
	vb.add_child(quality_btn)

	vb.add_child(HSeparator.new())
	vb.add_child(UITheme.make_label("Program Telemetry:", 12, Color(0.72, 0.84, 0.96)))
	vb.add_child(UITheme.make_label("Science Points: %.0f pts  |  Milestones: %d" % [GameState.science_points, GameState.milestones.size()], 12, Color(0.48, 0.96, 0.62)))
	vb.add_child(UITheme.make_label("Catalog: %d Modular Rocket Parts  |  22 Hangar Modules" % PartCatalog.part_order.size(), 11, Color(0.68, 0.78, 0.88)))

	var sp := Control.new(); sp.size_flags_vertical = Control.SIZE_EXPAND_FILL; vb.add_child(sp)

	var quit_b := Button.new()
	quit_b.text = "✖  Quit Simulator"
	quit_b.custom_minimum_size = Vector2(0, 38)
	UITheme.style_button(quit_b, Color(0.28, 0.11, 0.13), Color(0.76, 0.28, 0.30), Color(1.0, 0.86, 0.86), 8, 12, 8)
	quit_b.pressed.connect(func(): get_tree().quit())
	vb.add_child(quit_b)
