extends Node3D

## Professional Aerospace Vehicle Assembly Hangar & Build Mode Controller.
## Preserves full vehicle assembly workflow while integrating modular `HangarEnvironment`,
## 7 custom PBR industrial shaders, Low/Medium/High/Ultra quality presets, and upgraded aerospace UI.

const AntennaRig := preload("res://scripts/flight/antenna_rig.gd")
const SYM_MODES: Array[int] = [1, 2, 3, 4, 6, 8]
const ENV_NAMES: Array[String] = ["Terra", "Vacuum", "Luna", "Ares", "Veridia", "Cryon"]

enum BuildTool { PLACE = 1, MOVE = 2, ROTATE = 3, REROOT = 4 }
enum EditorTab { PARTS = 0, SUBASM = 1, ACTIONS = 2, CREW = 3 }

var blueprint: Dictionary = {}
var undo_stack: Array[Dictionary] = []
var redo_stack: Array[Dictionary] = []
var next_uid: int = 200
var next_sym_group: int = 800

# 3D Scene Nodes
var hangar_env: HangarEnvironment
var camera: Camera3D
var rocket_root: Node3D
var links_root: Node3D
var ghost_root: Node3D
var parked_root: Node3D
var snap_nodes_root: Node3D
var overlays_root: Node3D
var gizmo_root: Node3D
var part_nodes: Dictionary = {}   # uid -> Node3D
var _link_nodes: Array[Dictionary] = [] # { index, node, p0, p1, sym_group }
var model_cache: Dictionary = {}  # path -> PackedScene
var icon_cache: Dictionary = {}   # path -> Texture2D

# Heroic Monumental Upward-Gaze Aerospace Camera (52 deg wide architectural lens looking UP like Saturn V!)
var cam_yaw: float = 0.28
var cam_pitch: float = 0.18
var cam_dist: float = 18.0
var cam_target := Vector3(0.0, 7.0, 0.0)
var _cam_yaw_goal: float = 0.28
var _cam_pitch_goal: float = 0.18
var _cam_dist_goal: float = 18.0
var _cam_target_goal := Vector3(0.0, 7.0, 0.0)
var _rmb_down: bool = false
var _mmb_down: bool = false
var _mmb_dragged: bool = false
var _mmb_down_pos := Vector2.ZERO
var _rmb_dragged: bool = false
var _rmb_down_pos := Vector2.ZERO

# KSP Build State
var current_tool: BuildTool = BuildTool.PLACE
var current_tab: EditorTab = EditorTab.PARTS
var gizmo_local: bool = false        # [F] in Move/Rotate toggles Local vs Absolute gizmo coordinates!
var active_category: String = "All"
var active_size_profile: String = "All"
var search_text: String = ""
var sym_index: int = 1            # Default 2x symmetry (cycles 1,2,3,4,6,8)
var _saved_radial_sym_index: int = 1
var mirror_symmetry: bool = false # [R] toggles Radial (VAB) vs Mirror (SPH bilateral) symmetry!
var angle_snap: bool = true       # 15-degree KSP angle snap [C]
var ref_env_index: int = 0        # Terra default
var _hovered_uid: int = -1
var _hovered_gizmo_axis: int = -1
var _hovered_stage_uids: Array[int] = []
var _empty_stages: Array[int] = []
var active_action_group: String = "custom_1"
var crew_roster: Array[String] = ["Cmdr. Nova", "Eng. Vega", "Sci. Orion", "Pil. Lyra", "Eng. Atlas", "Sci. Rhea", "Cmdr. Sol", "Pil. Astra"]

# Held / Placing Part & Full KSP Subtree State + Parked Subassemblies
var placing_part_id: String = ""
var held_rot_offset := Vector3.ZERO
var _held_root_props: Dictionary = {}                # Preserves variant, fuel_pct, thrust_limit, stage, fairing_*!
var held_subtree: Array[Dictionary] = []            # Relative children attached to placing_part_id!
var parked_subtrees: Array[Dictionary] = []         # { id, root_type, root_props, pos, rot, subtree, node }
var _next_parked_id: int = 1
# Where the held part came from, so cancelling can put it back: {} = fresh from the catalog
var _held_origin: Dictionary = {}                   # { kind: "rocket", parts, undo_top } | { kind: "parked", item }
var _compound_start_active: bool = false
var _compound_start_pos := Vector3.ZERO
var _compound_start_uid: int = -1
var _current_placement_plan: Array[Dictionary] = [] # Computed live ghost transforms & parent links
var _placement_valid: bool = false
var _open_stack_nodes: Array[Dictionary] = []       # { pos, dir, dir_up, radius, parent_uid, sym_group }
var _ghost_pool: Array[Dictionary] = []             # Pooled ghost Node3D hierarchies (zero-alloc mouse move!)
var _ghost_pool_key: String = ""
var _ghost_pool_mat: Material = null

# Selection, Gizmo Dragging & Whole-Vessel Shift-Move
var selected_uid: int = -1
var preview_gear_down: bool = false
var preview_solar_open: bool = false
var preview_antennas_open: bool = false
var _vab_antenna_rigs: Array[Dictionary] = [] # { uid, rig, t }
var show_com: bool = false
var show_cot: bool = false
var show_col: bool = false
var _dragging_gizmo_axis: int = -1 # 0=X, 1=Y, 2=Z
var _gizmo_scale: float = 1.0
var _gizmo_axis_mats: Array[StandardMaterial3D] = []
var _gizmo_drag_axis_world := Vector3.UP
var _gizmo_drag_origin := Vector3.ZERO
var _gizmo_drag_start_t: float = 0.0
var _gizmo_drag_start_ang: float = 0.0
var _gizmo_drag_accum_ang: float = 0.0
var _gizmo_drag_prev_screen_ang: float = 0.0
var _gizmo_drag_snapshot: Array[Dictionary] = []
var _gizmo_drag_start_mouse := Vector2.ZERO
var _gizmo_drag_start_pos := Vector3.ZERO
var _dragging_vessel: bool = false
var _vessel_drag_start_mouse := Vector2.ZERO
var _vessel_drag_orig_positions: Dictionary = {}

# Materials
var _ghost_valid_mat: StandardMaterial3D
var _ghost_invalid_mat: StandardMaterial3D
var _select_mat: StandardMaterial3D
var _hover_mat: StandardMaterial3D
var _reroot_hover_mat: StandardMaterial3D
var _action_bound_mat: StandardMaterial3D
var _snap_node_mat: StandardMaterial3D
var _snap_node_hot_mat: StandardMaterial3D

# Overlays 3D
var _com_marker: Node3D
var _cot_marker: Node3D
var _col_marker: Node3D

# UI References
var ui_root: Control
var left_dock_rect: PanelContainer
var left_drawer_vbox: VBoxContainer
var left_collapse_btn: Button
var left_cat_title_lbl: Label
var left_panel_collapsed: bool = false
var right_dock_rect: PanelContainer
var bottom_tools_panel: PanelContainer
var bottom_right_bar: PanelContainer
var summary_popup: PanelContainer
var summary_toggle_btn: Button
var help_popup: PanelContainer
var help_btn: Button
var cat_buttons: Dictionary = {}
var profile_buttons: Dictionary = {}
var tab_buttons: Dictionary = {}
var tool_buttons: Dictionary = {}
var part_grid: GridContainer
var parts_panel_vbox: VBoxContainer
var subasm_panel_vbox: VBoxContainer
var crew_panel_vbox: VBoxContainer
var actions_panel_vbox: VBoxContainer
var search_edit: LineEdit
var tooltip_panel: PanelContainer
var tooltip_rtl: RichTextLabel
var craft_name_edit: LineEdit
var preset_menu_btn: MenuButton
var load_menu_btn: MenuButton
var cost_lbl: Label
var sym_btn: Button
var snap_btn: Button
var coord_btn: Button
var com_btn: Button
var cot_btn: Button
var col_btn: Button
var undo_btn: Button
var redo_btn: Button
var quality_btn: Button
var env_btn: Button
var com_coord_lbl: Label
var col_coord_lbl: Label
var sym_status_lbl: Label
var stats_dv_val: Label
var stats_mass_val: Label
var stats_twr_val: Label
var stats_parts_val: Label
var stats_size_val: Label
var stage_dv_box: VBoxContainer
var eng_report_btn: Button
var eng_checks_box: VBoxContainer
var staging_list_box: VBoxContainer
var subasm_name_edit: LineEdit
var paw_panel: PanelContainer
var paw_title_lbl: Label
var paw_body_box: VBoxContainer
var gizmo_bar: PanelContainer
var gizmo_info_lbl: Label
var toast_lbl: Label
var _toast_timer: float = 0.0
var _last_mouse_pos := Vector2(720, 450)


func _ready() -> void:
	SoundManager.stop_engine()
	_setup_materials()
	_setup_hangar_world()
	_setup_3d_overlays()
	_setup_ui()

	var cli_craft := ""
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--craft="):
			cli_craft = arg.substr(8)
	if cli_craft != "":
		var loaded_cli := GameState.load_saved_blueprint(cli_craft)
		blueprint = loaded_cli if not loaded_cli.is_empty() else PartCatalog.get_presets()[0].duplicate(true)
	elif GameState.active_blueprint.is_empty():
		blueprint = PartCatalog.get_presets()[0].duplicate(true)
	else:
		blueprint = GameState.active_blueprint.duplicate(true)

	_ensure_blueprint_fields()
	_sync_uid_counters()
	craft_name_edit.text = blueprint.get("name", "Kerbal-X Explorer")
	_rebuild_rocket_3d(true)
	_rebuild_part_grid()
	_frame_rocket(true)
	_refresh_all_ui()
	_show_toast("Click any part to attach. Right-click a part to tweak.")


# ---------------------------------------------------------------------------
# Materials, Forward+ Hangar World, Lighting & 3D CoM/CoT/CoL Markers
# ---------------------------------------------------------------------------

func _setup_materials() -> void:
	_ghost_valid_mat = StandardMaterial3D.new()
	_ghost_valid_mat.albedo_color = Color(0.24, 0.96, 0.46, 0.52)
	_ghost_valid_mat.emission_enabled = true
	_ghost_valid_mat.emission = Color(0.18, 0.88, 0.38)
	_ghost_valid_mat.emission_energy_multiplier = 0.85
	_ghost_valid_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA

	_ghost_invalid_mat = StandardMaterial3D.new()
	_ghost_invalid_mat.albedo_color = Color(1.0, 0.30, 0.22, 0.50)
	_ghost_invalid_mat.emission_enabled = true
	_ghost_invalid_mat.emission = Color(0.95, 0.22, 0.15)
	_ghost_invalid_mat.emission_energy_multiplier = 0.85
	_ghost_invalid_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA

	_select_mat = StandardMaterial3D.new()
	_select_mat.albedo_color = Color(0.32, 0.90, 1.0, 0.24)
	_select_mat.emission_enabled = true
	_select_mat.emission = Color(0.26, 0.82, 1.0)
	_select_mat.emission_energy_multiplier = 0.95
	_select_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA

	_hover_mat = StandardMaterial3D.new()
	_hover_mat.albedo_color = Color(0.24, 0.96, 0.44, 0.18)
	_hover_mat.emission_enabled = true
	_hover_mat.emission = Color(0.20, 0.92, 0.40)
	_hover_mat.emission_energy_multiplier = 0.72
	_hover_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA

	_reroot_hover_mat = StandardMaterial3D.new()
	_reroot_hover_mat.albedo_color = Color(1.0, 0.82, 0.20, 0.26)
	_reroot_hover_mat.emission_enabled = true
	_reroot_hover_mat.emission = Color(1.0, 0.78, 0.14)
	_reroot_hover_mat.emission_energy_multiplier = 0.95
	_reroot_hover_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA

	_action_bound_mat = StandardMaterial3D.new()
	_action_bound_mat.albedo_color = Color(0.26, 0.78, 1.0, 0.26)
	_action_bound_mat.emission_enabled = true
	_action_bound_mat.emission = Color(0.24, 0.76, 1.0)
	_action_bound_mat.emission_energy_multiplier = 0.90
	_action_bound_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA

	_snap_node_mat = StandardMaterial3D.new()
	_snap_node_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_snap_node_mat.albedo_color = Color(0.20, 0.96, 0.36, 0.72)
	_snap_node_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA

	_snap_node_hot_mat = StandardMaterial3D.new()
	_snap_node_hot_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_snap_node_hot_mat.albedo_color = Color(0.65, 1.0, 0.45, 0.96)
	_snap_node_hot_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA


func _setup_hangar_world() -> void:
	# Instantiate Modular Aerospace Vehicle Assembly Hangar (22 modular glTF assets + 7 custom PBR shaders!)
	hangar_env = HangarEnvironment.new()
	hangar_env.name = "ModularHangarEnvironment"
	add_child(hangar_env)

	rocket_root = Node3D.new()
	rocket_root.name = "RocketRoot"
	add_child(rocket_root)

	links_root = Node3D.new()
	links_root.name = "CompoundLinksRoot"
	add_child(links_root)

	snap_nodes_root = Node3D.new()
	snap_nodes_root.name = "SnapNodesRoot"
	add_child(snap_nodes_root)

	ghost_root = Node3D.new()
	ghost_root.name = "GhostRoot"
	add_child(ghost_root)

	parked_root = Node3D.new()
	parked_root.name = "ParkedSubassembliesRoot"
	add_child(parked_root)

	overlays_root = Node3D.new()
	overlays_root.name = "EngineeringOverlays"
	add_child(overlays_root)

	gizmo_root = Node3D.new()
	gizmo_root.name = "TransformGizmo"
	add_child(gizmo_root)

	camera = Camera3D.new()
	camera.name = "VABCamera"
	camera.fov = 52.0
	camera.near = 0.12
	camera.far = 560.0
	camera.current = true
	add_child(camera)
	_apply_camera_immediate()


func _setup_3d_overlays() -> void:
	_com_marker = _build_overlay_ball(Color(0.98, 0.80, 0.12), "CoM", Vector3.ZERO)
	_cot_marker = _build_overlay_ball(Color(0.96, 0.24, 0.86), "CoT", Vector3(0, -1.2, 0))
	_col_marker = _build_overlay_ball(Color(0.22, 0.84, 1.0),  "CoL", Vector3(0,  1.1, 0))
	overlays_root.add_child(_com_marker)
	overlays_root.add_child(_cot_marker)
	overlays_root.add_child(_col_marker)


func _build_overlay_ball(col: Color, tag: String, arrow_vec: Vector3) -> Node3D:
	var h := Node3D.new()
	h.visible = false
	var mi := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 0.28; sm.height = 0.56
	mi.mesh = sm
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.no_depth_test = true
	mat.albedo_color = col
	mi.material_override = mat
	h.add_child(mi)

	# Crosshair axes
	for ax in [Vector3(0.9, 0.04, 0.04), Vector3(0.04, 0.9, 0.04), Vector3(0.04, 0.04, 0.9)]:
		var bar := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = ax
		bar.mesh = bm
		bar.material_override = mat
		h.add_child(bar)

	if arrow_vec.length() > 0.1:
		var shaft := MeshInstance3D.new()
		var cm := CylinderMesh.new()
		cm.top_radius = 0.05; cm.bottom_radius = 0.05; cm.height = arrow_vec.length()
		shaft.mesh = cm
		shaft.position = arrow_vec * 0.5
		shaft.material_override = mat
		h.add_child(shaft)

	var lbl := Label3D.new()
	lbl.text = tag
	lbl.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	lbl.no_depth_test = true
	lbl.font_size = 26
	lbl.outline_size = 6
	lbl.modulate = col
	lbl.position = Vector3(0.45, 0.35, 0.0)
	h.add_child(lbl)
	return h


func _get_gizmo_basis(entry: Dictionary) -> Basis:
	if not gizmo_local or entry.is_empty():
		return Basis.IDENTITY
	var ry: float = float(entry.get("rot_y", 0.0))
	var ra: Array = entry.get("rot", [0.0, ry, 0.0])
	return Basis.from_euler(Vector3(float(ra[0]), float(ra[1]), float(ra[2]))).orthonormalized()


func _update_gizmo_transform_and_highlight() -> void:
	if gizmo_root == null or not gizmo_root.visible or selected_uid < 0:
		return
	var entry := _find_part_entry(selected_uid)
	if entry.is_empty():
		gizmo_root.visible = false
		return
	var pa: Array = entry["pos"]
	var pos := Vector3(float(pa[0]), float(pa[1]), float(pa[2]))
	gizmo_root.position = pos
	gizmo_root.basis = _get_gizmo_basis(entry)
	var dist: float = camera.global_position.distance_to(pos) if camera != null else 8.0
	_gizmo_scale = clampf(dist * 0.088, 0.55, 1.65)
	gizmo_root.scale = Vector3.ONE * _gizmo_scale
	var base_cols: Array[Color] = [Color(1.0, 0.25, 0.25), Color(0.26, 0.96, 0.40), Color(0.28, 0.64, 1.0)]
	for i in range(mini(_gizmo_axis_mats.size(), 3)):
		var hot: bool = (i == _dragging_gizmo_axis) or (_dragging_gizmo_axis < 0 and i == _hovered_gizmo_axis)
		_gizmo_axis_mats[i].albedo_color = Color(1.0, 0.96, 0.48) if hot else base_cols[i]


func _rebuild_3d_gizmo() -> void:
	for c in gizmo_root.get_children():
		c.queue_free()
	_gizmo_axis_mats.clear()
	if selected_uid < 0 or (current_tool != BuildTool.MOVE and current_tool != BuildTool.ROTATE):
		gizmo_root.visible = false
		return
	var entry := _find_part_entry(selected_uid)
	if entry.is_empty():
		gizmo_root.visible = false
		return

	gizmo_root.visible = true
	# Build Red (X), Green (Y), Blue (Z) bidirectional Offset arrows & full 360-deg Rotate rings (always rendered on top!)
	var axes := [
		{"axis": 0, "rot": Vector3(0, 0, -PI * 0.5), "col": Color(1.0, 0.25, 0.25)},
		{"axis": 1, "rot": Vector3.ZERO,             "col": Color(0.26, 0.96, 0.40)},
		{"axis": 2, "rot": Vector3(PI * 0.5, 0, 0),  "col": Color(0.28, 0.64, 1.0)},
	]
	for ad in axes:
		var arm := Node3D.new()
		arm.rotation = ad["rot"]
		gizmo_root.add_child(arm)

		var mat := StandardMaterial3D.new()
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.no_depth_test = true
		mat.render_priority = 12
		mat.albedo_color = ad["col"]
		_gizmo_axis_mats.append(mat)

		if current_tool == BuildTool.ROTATE:
			var ring := MeshInstance3D.new()
			var tm := TorusMesh.new()
			tm.inner_radius = 1.02
			tm.outer_radius = 1.11
			tm.rings = 40
			tm.ring_segments = 12
			ring.mesh = tm
			ring.material_override = mat
			arm.add_child(ring)
		else:
			# Bidirectional KSP Offset arrows (+dir and -dir tips)
			var shaft := MeshInstance3D.new()
			var cm := CylinderMesh.new()
			cm.top_radius = 0.032; cm.bottom_radius = 0.032; cm.height = 2.04
			shaft.mesh = cm
			shaft.position.y = 0.0
			shaft.material_override = mat
			arm.add_child(shaft)

			for sgn in [-1.0, 1.0]:
				var tip := MeshInstance3D.new()
				var cone := CylinderMesh.new()
				cone.top_radius = 0.0 if sgn > 0.0 else 0.105
				cone.bottom_radius = 0.105 if sgn > 0.0 else 0.0
				cone.height = 0.26
				tip.mesh = cone
				tip.position.y = sgn * 1.14
				tip.material_override = mat
				arm.add_child(tip)

	# Small center pivot dot
	var ctr := MeshInstance3D.new()
	var sm := SphereMesh.new(); sm.radius = 0.085; sm.height = 0.17
	ctr.mesh = sm
	var cmat := StandardMaterial3D.new()
	cmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	cmat.no_depth_test = true
	cmat.render_priority = 13
	cmat.albedo_color = Color(0.98, 0.96, 0.90)
	ctr.material_override = cmat
	gizmo_root.add_child(ctr)
	_update_gizmo_transform_and_highlight()


# ---------------------------------------------------------------------------
# Reference-Image KSP UI Layout (Top Bar, 4-Column 3D Icon Toolbox, Vessel Stats & Launch ▶)
# ---------------------------------------------------------------------------

func _setup_ui() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)

	ui_root = Control.new()
	ui_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	ui_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(ui_root)

	# ===================== 1. TOP COMPACT AEROSPACE BAR =====================
	var top_bar := PanelContainer.new()
	top_bar.set_anchors_preset(Control.PRESET_TOP_WIDE)
	top_bar.offset_bottom = 46
	top_bar.mouse_filter = Control.MOUSE_FILTER_STOP
	top_bar.add_theme_stylebox_override("panel", UITheme.panel_style(Color(0.065, 0.09, 0.13, 0.95), Color(0.24, 0.34, 0.46, 0.88), 0, 1, 5))
	ui_root.add_child(top_bar)

	var top_h := HBoxContainer.new()
	top_h.add_theme_constant_override("separation", 5)
	top_bar.add_child(top_h)

	# Top Left: Small Mode Tabs (Parts, Subassemblies, Actions, Crew) + Undo/Redo icons
	var tab_defs := [
		[EditorTab.PARTS,   "Parts",   "tab_parts",   "Parts Catalog"],
		[EditorTab.SUBASM,  "Subasm",  "tab_subasm",  "Saved Subassemblies"],
		[EditorTab.ACTIONS, "Actions", "tab_actions", "Action Groups"],
		[EditorTab.CREW,    "Crew",    "tab_crew",    "Crew Roster"],
	]
	for td_m in tab_defs:
		var mtb := Button.new()
		mtb.text = td_m[1]
		mtb.icon = VABIcons.get_icon(td_m[2], Color(0.88, 0.94, 1.0), 16)
		mtb.tooltip_text = td_m[3]
		mtb.add_theme_font_size_override("font_size", 13)
		mtb.pressed.connect(_set_editor_tab.bind(td_m[0]))
		top_h.add_child(mtb)
		tab_buttons[td_m[0]] = mtb

	top_h.add_child(VSeparator.new())

	undo_btn = Button.new()
	undo_btn.custom_minimum_size = Vector2(34, 32)
	undo_btn.icon = VABIcons.get_icon("undo", Color(0.88, 0.94, 1.0), 18)
	undo_btn.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	undo_btn.tooltip_text = "Undo [Ctrl+Z]"
	UITheme.style_button(undo_btn, Color(0.11, 0.15, 0.22), Color(0.24, 0.34, 0.48), Color.WHITE, 5, 4, 4)
	undo_btn.pressed.connect(_undo)
	top_h.add_child(undo_btn)

	redo_btn = Button.new()
	redo_btn.custom_minimum_size = Vector2(34, 32)
	redo_btn.icon = VABIcons.get_icon("redo", Color(0.88, 0.94, 1.0), 18)
	redo_btn.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	redo_btn.tooltip_text = "Redo [Ctrl+Y]"
	UITheme.style_button(redo_btn, Color(0.11, 0.15, 0.22), Color(0.24, 0.34, 0.48), Color.WHITE, 5, 4, 4)
	redo_btn.pressed.connect(_redo)
	top_h.add_child(redo_btn)

	var sp_l := Control.new(); sp_l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top_h.add_child(sp_l)

	# Top Centre: Clean Craft Name Field
	craft_name_edit = LineEdit.new()
	craft_name_edit.custom_minimum_size = Vector2(230, 32)
	craft_name_edit.alignment = HORIZONTAL_ALIGNMENT_CENTER
	craft_name_edit.placeholder_text = "Craft Name"
	craft_name_edit.tooltip_text = "Edit craft name"
	craft_name_edit.add_theme_font_size_override("font_size", 14)
	craft_name_edit.text_changed.connect(func(t: String): blueprint["name"] = t)
	top_h.add_child(craft_name_edit)

	var sp_r := Control.new(); sp_r.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top_h.add_child(sp_r)

	# Top Right: Compact Icon Buttons (New, Load [with Stock Designs], Save, Main Menu, GFX, Launch)
	var new_btn := Button.new()
	new_btn.custom_minimum_size = Vector2(36, 32)
	new_btn.icon = VABIcons.get_icon("file_new", Color(0.92, 0.95, 1.0), 18)
	new_btn.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	new_btn.tooltip_text = "New Vessel"
	UITheme.style_button(new_btn, Color(0.14, 0.18, 0.25), Color(0.28, 0.38, 0.52), Color.WHITE, 5, 4, 4)
	new_btn.pressed.connect(_on_new_craft)
	top_h.add_child(new_btn)

	load_menu_btn = MenuButton.new()
	load_menu_btn.custom_minimum_size = Vector2(36, 32)
	load_menu_btn.icon = VABIcons.get_icon("file_load", Color(0.92, 0.95, 1.0), 18)
	load_menu_btn.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	load_menu_btn.tooltip_text = "Load Craft or Stock Design"
	load_menu_btn.flat = false
	UITheme.style_button(load_menu_btn, Color(0.14, 0.18, 0.25), Color(0.28, 0.38, 0.52), Color.WHITE, 5, 4, 4)
	load_menu_btn.about_to_popup.connect(_populate_saved_menu)
	load_menu_btn.get_popup().id_pressed.connect(_on_load_saved_item)
	top_h.add_child(load_menu_btn)

	var save_btn := Button.new()
	save_btn.custom_minimum_size = Vector2(36, 32)
	save_btn.icon = VABIcons.get_icon("file_save", Color(0.92, 0.95, 1.0), 18)
	save_btn.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	save_btn.tooltip_text = "Save Craft"
	UITheme.style_button(save_btn, Color(0.14, 0.18, 0.25), Color(0.28, 0.38, 0.52), Color.WHITE, 5, 4, 4)
	save_btn.pressed.connect(_on_save_craft)
	top_h.add_child(save_btn)

	var menu_btn := Button.new()
	menu_btn.custom_minimum_size = Vector2(36, 32)
	menu_btn.icon = VABIcons.get_icon("main_menu", Color(0.92, 0.95, 1.0), 18)
	menu_btn.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	menu_btn.tooltip_text = "Main Menu"
	UITheme.style_button(menu_btn, Color(0.14, 0.18, 0.25), Color(0.28, 0.38, 0.52), Color.WHITE, 5, 4, 4)
	menu_btn.pressed.connect(func(): _cancel_placing(); GameState.active_blueprint = blueprint.duplicate(true); GameState.open_main_menu())
	top_h.add_child(menu_btn)

	quality_btn = Button.new()
	quality_btn.custom_minimum_size = Vector2(36, 32)
	quality_btn.icon = VABIcons.get_icon("gfx_settings", Color(0.92, 0.95, 1.0), 18)
	quality_btn.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	quality_btn.tooltip_text = "Graphics Quality: High (click to cycle Low / Medium / High / Ultra)"
	UITheme.style_button(quality_btn, Color(0.14, 0.18, 0.25), Color(0.28, 0.38, 0.52), Color.WHITE, 5, 4, 4)
	quality_btn.pressed.connect(_on_cycle_quality)
	top_h.add_child(quality_btn)

	top_h.add_child(VSeparator.new())

	var top_launch_btn := Button.new()
	top_launch_btn.custom_minimum_size = Vector2(46, 32)
	top_launch_btn.icon = VABIcons.get_icon("launch", Color(0.06, 0.08, 0.10), 20)
	top_launch_btn.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	top_launch_btn.tooltip_text = "Launch Vessel to Pad"
	UITheme.style_button(top_launch_btn, Color(0.28, 0.78, 0.42), Color(0.54, 0.96, 0.64), Color(0.06, 0.08, 0.10), 6, 6, 4)
	top_launch_btn.pressed.connect(_on_launch_pressed)
	top_h.add_child(top_launch_btn)

	# ===================== 2. LEFT PART TOOLBOX (VERTICAL CATEGORY RAIL + COLLAPSIBLE 3-COL GRID) =====================
	left_dock_rect = PanelContainer.new()
	left_dock_rect.anchor_top = 0.0
	left_dock_rect.anchor_bottom = 1.0
	left_dock_rect.offset_left = 6
	left_dock_rect.offset_top = 52
	left_dock_rect.offset_right = 312
	left_dock_rect.offset_bottom = -8
	left_dock_rect.mouse_filter = Control.MOUSE_FILTER_STOP
	left_dock_rect.add_theme_stylebox_override("panel", UITheme.panel_style(Color(0.07, 0.095, 0.135, 0.94), Color(0.24, 0.34, 0.46, 0.88), 7, 1, 5))
	ui_root.add_child(left_dock_rect)

	var left_root_h := HBoxContainer.new()
	left_root_h.add_theme_constant_override("separation", 5)
	left_dock_rect.add_child(left_root_h)

	# Narrow Vertical Category Icon Rail (far-left edge, original vector SVG icons, zero emojis!)
	var cat_rail := VBoxContainer.new()
	cat_rail.custom_minimum_size = Vector2(40, 0)
	cat_rail.add_theme_constant_override("separation", 4)
	left_root_h.add_child(cat_rail)

	left_collapse_btn = Button.new()
	left_collapse_btn.custom_minimum_size = Vector2(38, 34)
	left_collapse_btn.icon = VABIcons.get_icon("chevron_left", Color(0.88, 0.94, 1.0), 20)
	left_collapse_btn.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	left_collapse_btn.tooltip_text = "Collapse / Expand Parts Panel"
	UITheme.style_button(left_collapse_btn, Color(0.11, 0.16, 0.23), Color(0.30, 0.44, 0.60), Color.WHITE, 5, 4, 4)
	left_collapse_btn.pressed.connect(_toggle_left_panel)
	cat_rail.add_child(left_collapse_btn)

	cat_rail.add_child(HSeparator.new())

	for cdef in PartCatalog.CATEGORIES:
		var cid: String = cdef["id"]
		var cb := Button.new()
		cb.custom_minimum_size = Vector2(38, 38)
		cb.icon = VABIcons.get_icon("cat_" + cid, Color(0.86, 0.92, 0.98), 22)
		cb.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
		cb.tooltip_text = cdef["label"]
		cb.pressed.connect(func():
			if left_panel_collapsed:
				_set_left_panel_collapsed(false)
			if current_tab != EditorTab.PARTS:
				_set_editor_tab(EditorTab.PARTS)
			_on_select_category(cid)
		)
		cat_rail.add_child(cb)
		cat_buttons[cid] = cb

	# Collapsible Drawer Area (3-column part grid + search + diameter filters + sub-tabs)
	left_drawer_vbox = VBoxContainer.new()
	left_drawer_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left_drawer_vbox.size_flags_vertical = Control.SIZE_EXPAND_FILL
	left_drawer_vbox.add_theme_constant_override("separation", 6)
	left_root_h.add_child(left_drawer_vbox)

	parts_panel_vbox = VBoxContainer.new()
	parts_panel_vbox.size_flags_vertical = Control.SIZE_EXPAND_FILL
	parts_panel_vbox.add_theme_constant_override("separation", 5)
	left_drawer_vbox.add_child(parts_panel_vbox)

	left_cat_title_lbl = UITheme.make_label("All Parts", 14, Color(0.94, 0.97, 1.0))
	parts_panel_vbox.add_child(left_cat_title_lbl)

	# Instant Search Filter (13px readable text, no emoji)
	search_edit = LineEdit.new()
	search_edit.placeholder_text = "Search parts..."
	search_edit.tooltip_text = "Filter parts by name, manufacturer, or role"
	search_edit.clear_button_enabled = true
	search_edit.add_theme_font_size_override("font_size", 13)
	search_edit.text_changed.connect(func(q: String): search_text = q; _rebuild_part_grid())
	parts_panel_vbox.add_child(search_edit)

	# Diameter Profile Filter Grid (2 rows x 3 cols so every label is >= 13px with zero clipping!)
	var prof_grid := GridContainer.new()
	prof_grid.columns = 3
	prof_grid.add_theme_constant_override("h_separation", 4)
	prof_grid.add_theme_constant_override("v_separation", 4)
	parts_panel_vbox.add_child(prof_grid)
	for sp in PartCatalog.SIZE_PROFILES:
		var pb := Button.new()
		pb.text = "Rad" if sp == "Radial" else sp
		pb.tooltip_text = "Filter by cross-section profile: " + sp
		pb.add_theme_font_size_override("font_size", 13)
		pb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		pb.pressed.connect(func():
			SoundManager.play_sfx("click", -12.0)
			active_size_profile = sp
			_rebuild_part_grid()
		)
		prof_grid.add_child(pb)
		profile_buttons[sp] = pb

	# Classic 3-Column Part Icon Grid Scroll Area
	var p_scroll := ScrollContainer.new()
	p_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	p_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	parts_panel_vbox.add_child(p_scroll)

	part_grid = GridContainer.new()
	part_grid.columns = 3
	part_grid.add_theme_constant_override("h_separation", 6)
	part_grid.add_theme_constant_override("v_separation", 6)
	part_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	p_scroll.add_child(part_grid)

	# Saved Subassemblies Tab Panel
	subasm_panel_vbox = VBoxContainer.new()
	subasm_panel_vbox.size_flags_vertical = Control.SIZE_EXPAND_FILL
	subasm_panel_vbox.add_theme_constant_override("separation", 6)
	subasm_panel_vbox.visible = false
	left_drawer_vbox.add_child(subasm_panel_vbox)

	# Action Groups Tab Panel (hidden when Parts tab is active)
	actions_panel_vbox = VBoxContainer.new()
	actions_panel_vbox.size_flags_vertical = Control.SIZE_EXPAND_FILL
	actions_panel_vbox.add_theme_constant_override("separation", 6)
	actions_panel_vbox.visible = false
	left_drawer_vbox.add_child(actions_panel_vbox)

	# Crew Roster Tab Panel (hidden when Parts tab is active)
	crew_panel_vbox = VBoxContainer.new()
	crew_panel_vbox.size_flags_vertical = Control.SIZE_EXPAND_FILL
	crew_panel_vbox.add_theme_constant_override("separation", 6)
	crew_panel_vbox.visible = false
	left_drawer_vbox.add_child(crew_panel_vbox)

	# Compact Funds footer at bottom of Left Drawer (all tool/overlay toggles moved to round bottom bars!)
	var cost_box := PanelContainer.new()
	cost_box.add_theme_stylebox_override("panel", UITheme.panel_style(Color(0.04, 0.06, 0.09, 0.96), Color(0.28, 0.48, 0.30, 0.85), 5, 1, 5))
	left_drawer_vbox.add_child(cost_box)
	cost_lbl = UITheme.make_label("Funds: 0", 13, Color(0.72, 0.98, 0.56), HORIZONTAL_ALIGNMENT_RIGHT)
	cost_box.add_child(cost_lbl)

	# Floating Hover Part Specs Tooltip (appears right next to left toolbox when hovering any part icon!)
	tooltip_panel = PanelContainer.new()
	tooltip_panel.offset_left = 320
	tooltip_panel.offset_top = 120
	tooltip_panel.offset_right = 605
	tooltip_panel.offset_bottom = 325
	tooltip_panel.visible = false
	tooltip_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tooltip_panel.add_theme_stylebox_override("panel", UITheme.panel_style(Color(0.06, 0.085, 0.13, 0.97), Color(0.38, 0.68, 0.98, 0.92), 8, 1, 10))
	ui_root.add_child(tooltip_panel)

	tooltip_rtl = RichTextLabel.new()
	tooltip_rtl.bbcode_enabled = true
	tooltip_rtl.fit_content = true
	tooltip_rtl.scroll_active = false
	tooltip_rtl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tooltip_rtl.add_theme_font_size_override("normal_font_size", 13)
	tooltip_rtl.add_theme_font_size_override("bold_font_size", 14)
	tooltip_panel.add_child(tooltip_rtl)

	# ===================== 3. RIGHT EDGE: NARROW STAGING STACK =====================
	right_dock_rect = PanelContainer.new()
	right_dock_rect.anchor_left = 1.0
	right_dock_rect.anchor_right = 1.0
	right_dock_rect.anchor_top = 0.0
	right_dock_rect.anchor_bottom = 1.0
	right_dock_rect.offset_left = -168
	right_dock_rect.offset_top = 52
	right_dock_rect.offset_right = -6
	right_dock_rect.offset_bottom = -62
	right_dock_rect.mouse_filter = Control.MOUSE_FILTER_STOP
	right_dock_rect.add_theme_stylebox_override("panel", UITheme.panel_style(Color(0.07, 0.095, 0.135, 0.92), Color(0.24, 0.34, 0.46, 0.85), 7, 1, 6))
	ui_root.add_child(right_dock_rect)

	var rv := VBoxContainer.new()
	rv.add_theme_constant_override("separation", 6)
	right_dock_rect.add_child(rv)

	var stg_hdr := HBoxContainer.new()
	stg_hdr.add_theme_constant_override("separation", 4)
	rv.add_child(stg_hdr)
	var stg_lbl := UITheme.make_label("Staging", 13, Color(0.92, 0.95, 1.0))
	stg_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	stg_hdr.add_child(stg_lbl)

	var add_stg_b := Button.new()
	add_stg_b.custom_minimum_size = Vector2(26, 26)
	add_stg_b.icon = VABIcons.get_icon("stage_add", Color(0.76, 0.98, 0.80), 15)
	add_stg_b.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	add_stg_b.tooltip_text = "Add new empty stage (drag items here)"
	UITheme.style_button(add_stg_b, Color(0.11, 0.25, 0.16), Color(0.32, 0.72, 0.44), Color.WHITE, 4, 2, 2)
	add_stg_b.pressed.connect(_add_empty_stage)
	stg_hdr.add_child(add_stg_b)

	var auto_b := Button.new()
	auto_b.text = "Auto"
	auto_b.tooltip_text = "Auto-sort staging sequence"
	auto_b.add_theme_font_size_override("font_size", 13)
	UITheme.style_button(auto_b, Color(0.14, 0.24, 0.36), Color(0.36, 0.62, 0.90), Color.WHITE, 4, 6, 2)
	auto_b.pressed.connect(_auto_stage_rocket.bind(false))
	stg_hdr.add_child(auto_b)

	var stg_scroll := ScrollContainer.new()
	stg_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	stg_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	rv.add_child(stg_scroll)

	staging_list_box = VBoxContainer.new()
	staging_list_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	staging_list_box.add_theme_constant_override("separation", 5)
	stg_scroll.add_child(staging_list_box)

	# ===================== 4. BOTTOM-LEFT ROUND TOOLS BAR (BESIDE LEFT PANEL!) =====================
	bottom_tools_panel = PanelContainer.new()
	bottom_tools_panel.anchor_left = 0.0
	bottom_tools_panel.anchor_right = 0.0
	bottom_tools_panel.anchor_top = 1.0
	bottom_tools_panel.anchor_bottom = 1.0
	bottom_tools_panel.offset_left = 320
	bottom_tools_panel.offset_right = 694
	bottom_tools_panel.offset_top = -56
	bottom_tools_panel.offset_bottom = -8
	bottom_tools_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	bottom_tools_panel.add_theme_stylebox_override("panel", UITheme.panel_style(Color(0.065, 0.09, 0.13, 0.92), Color(0.24, 0.34, 0.46, 0.85), 24, 1, 4))
	ui_root.add_child(bottom_tools_panel)

	var bt_h := HBoxContainer.new()
	bt_h.alignment = BoxContainer.ALIGNMENT_CENTER
	bt_h.add_theme_constant_override("separation", 6)
	bottom_tools_panel.add_child(bt_h)

	sym_btn = Button.new()
	sym_btn.custom_minimum_size = Vector2(46, 38)
	sym_btn.add_theme_font_size_override("font_size", 13)
	sym_btn.tooltip_text = "Cycle Symmetry [X] / Toggle Radial or Mirror [R]"
	sym_btn.pressed.connect(_cycle_symmetry)
	bt_h.add_child(sym_btn)

	snap_btn = Button.new()
	snap_btn.custom_minimum_size = Vector2(38, 38)
	snap_btn.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	snap_btn.tooltip_text = "Toggle 15-degree Angle Snap [C]"
	snap_btn.pressed.connect(_toggle_angle_snap)
	bt_h.add_child(snap_btn)

	bt_h.add_child(VSeparator.new())

	var round_tools := [
		[BuildTool.PLACE,  "tool_place",  "Place Tool [1]"],
		[BuildTool.MOVE,   "tool_offset", "Offset Gizmo Tool [2]"],
		[BuildTool.ROTATE, "tool_rotate", "Rotate Gizmo Tool [3]"],
		[BuildTool.REROOT, "tool_reroot", "Re-Root Vessel Tool [4]"],
	]
	for rt in round_tools:
		var rtb := Button.new()
		rtb.custom_minimum_size = Vector2(38, 38)
		rtb.icon = VABIcons.get_icon(rt[1], Color(0.88, 0.94, 1.0), 20)
		rtb.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
		rtb.tooltip_text = rt[2]
		rtb.pressed.connect(_set_build_tool.bind(rt[0]))
		bt_h.add_child(rtb)
		tool_buttons[rt[0]] = rtb

	coord_btn = Button.new()
	coord_btn.custom_minimum_size = Vector2(38, 38)
	coord_btn.icon = VABIcons.get_icon("coord_abs", Color(0.88, 0.94, 1.0), 19)
	coord_btn.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	coord_btn.tooltip_text = "Gizmo Coordinates: Absolute [F] (click or press F in Offset/Rotate to switch Local/Absolute)"
	UITheme.style_button(coord_btn, Color(0.11, 0.16, 0.23), Color(0.28, 0.40, 0.56), Color.WHITE, 19, 4, 4)
	coord_btn.pressed.connect(_toggle_gizmo_coord_space)
	bt_h.add_child(coord_btn)

	bt_h.add_child(VSeparator.new())

	help_btn = Button.new()
	help_btn.custom_minimum_size = Vector2(38, 38)
	help_btn.icon = VABIcons.get_icon("help_question", Color(0.88, 0.94, 1.0), 20)
	help_btn.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	help_btn.tooltip_text = "Show Controls & Hotkeys"
	UITheme.style_button(help_btn, Color(0.11, 0.16, 0.23), Color(0.28, 0.40, 0.56), Color.WHITE, 19, 4, 4)
	help_btn.pressed.connect(func():
		SoundManager.play_sfx("click", -10.0)
		help_popup.visible = not help_popup.visible
	)
	bt_h.add_child(help_btn)

	# On-Demand Controls & Key-Hints Popup (hidden by default!)
	help_popup = PanelContainer.new()
	help_popup.anchor_left = 0.0
	help_popup.anchor_top = 1.0
	help_popup.anchor_bottom = 1.0
	help_popup.offset_left = 320
	help_popup.offset_right = 736
	help_popup.offset_top = -376
	help_popup.offset_bottom = -64
	help_popup.visible = false
	help_popup.mouse_filter = Control.MOUSE_FILTER_STOP
	help_popup.add_theme_stylebox_override("panel", UITheme.panel_style(Color(0.06, 0.085, 0.13, 0.97), Color(0.32, 0.54, 0.78, 0.92), 8, 1, 12))
	ui_root.add_child(help_popup)

	var hp_v := VBoxContainer.new()
	hp_v.add_theme_constant_override("separation", 5)
	help_popup.add_child(hp_v)
	var hp_top := HBoxContainer.new()
	hp_v.add_child(hp_top)
	var hp_title := UITheme.make_label("Hangar Controls & Hotkeys", 14, Color(0.95, 0.97, 1.0))
	hp_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hp_top.add_child(hp_title)
	var hp_close := Button.new()
	hp_close.custom_minimum_size = Vector2(26, 26)
	hp_close.icon = VABIcons.get_icon("close_x", Color.WHITE, 14)
	hp_close.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hp_close.tooltip_text = "Close Controls Help"
	UITheme.style_button(hp_close, Color(0.24, 0.13, 0.15), Color(0.65, 0.30, 0.30), Color.WHITE, 5, 3, 3)
	hp_close.pressed.connect(func(): help_popup.visible = false)
	hp_top.add_child(hp_close)
	hp_v.add_child(HSeparator.new())
	for hl in [
		"LMB: Pick up / Snap part  |  Alt+LMB: Clone subtree",
		"Shift+LMB Drag: Move whole rocket  |  RMB Click: Tweakables",
		"RMB Drag: Orbit  |  MMB Click: Focus part  |  MMB Drag: Pan",
		"Scroll / +/-: Zoom  |  Shift+Scroll / W,S / PgUp,Dn: Vertical Pan",
		"1 / 2 / 3 / 4: Place / Offset / Rotate / Re-Root",
		"F: Local/Absolute gizmo (in Move/Rotate) or Focus part",
		"W/A/S/D/Q/E: Rotate part (Shift: 5 deg, Space: Reset)",
		"X / Shift+X: Symmetry  |  R: Radial/Mirror  |  C: Angle snap",
		"Hold Alt placing: Node-Snap Only  |  Drag staging rows to reorder",
		"Ctrl+Z / Ctrl+Y: Undo/Redo  |  ` or Ctrl+F: Search  |  Esc: Cancel",
	]:
		hp_v.add_child(UITheme.make_label(hl, 13, Color(0.80, 0.88, 0.96)))

	# ===================== 5. BOTTOM-RIGHT OVERLAY TOGGLES + COLLAPSIBLE VESSEL SUMMARY =====================
	bottom_right_bar = PanelContainer.new()
	bottom_right_bar.anchor_left = 1.0
	bottom_right_bar.anchor_right = 1.0
	bottom_right_bar.anchor_top = 1.0
	bottom_right_bar.anchor_bottom = 1.0
	bottom_right_bar.offset_left = -234
	bottom_right_bar.offset_right = -6
	bottom_right_bar.offset_top = -56
	bottom_right_bar.offset_bottom = -8
	bottom_right_bar.mouse_filter = Control.MOUSE_FILTER_STOP
	bottom_right_bar.add_theme_stylebox_override("panel", UITheme.panel_style(Color(0.065, 0.09, 0.13, 0.92), Color(0.24, 0.34, 0.46, 0.85), 24, 1, 4))
	ui_root.add_child(bottom_right_bar)

	var br_h := HBoxContainer.new()
	br_h.alignment = BoxContainer.ALIGNMENT_CENTER
	br_h.add_theme_constant_override("separation", 6)
	bottom_right_bar.add_child(br_h)

	com_btn = Button.new()
	com_btn.custom_minimum_size = Vector2(38, 38)
	com_btn.icon = VABIcons.get_icon("overlay_com", Color(0.98, 0.82, 0.24), 20)
	com_btn.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	com_btn.tooltip_text = "Toggle Center of Mass (CoM)"
	com_btn.pressed.connect(func(): show_com = not show_com; _refresh_overlays())
	br_h.add_child(com_btn)

	cot_btn = Button.new()
	cot_btn.custom_minimum_size = Vector2(38, 38)
	cot_btn.icon = VABIcons.get_icon("overlay_cot", Color(0.96, 0.36, 0.88), 20)
	cot_btn.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	cot_btn.tooltip_text = "Toggle Center of Thrust (CoT)"
	cot_btn.pressed.connect(func(): show_cot = not show_cot; _refresh_overlays())
	br_h.add_child(cot_btn)

	col_btn = Button.new()
	col_btn.custom_minimum_size = Vector2(38, 38)
	col_btn.icon = VABIcons.get_icon("overlay_col", Color(0.32, 0.86, 1.0), 20)
	col_btn.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col_btn.tooltip_text = "Toggle Center of Lift (CoL)"
	col_btn.pressed.connect(func(): show_col = not show_col; _refresh_overlays())
	br_h.add_child(col_btn)

	var gear_prev_btn := Button.new()
	gear_prev_btn.custom_minimum_size = Vector2(38, 38)
	gear_prev_btn.icon = VABIcons.get_icon("deploy_preview", Color(0.84, 0.92, 1.0), 20)
	gear_prev_btn.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	gear_prev_btn.tooltip_text = "Toggle Landing Gear, Solar & Antenna Fold/Unfold Preview"
	UITheme.style_button(gear_prev_btn, Color(0.11, 0.16, 0.23), Color(0.28, 0.40, 0.56), Color.WHITE, 19, 4, 4)
	gear_prev_btn.pressed.connect(_toggle_deploy_preview)
	br_h.add_child(gear_prev_btn)

	summary_toggle_btn = Button.new()
	summary_toggle_btn.custom_minimum_size = Vector2(38, 38)
	summary_toggle_btn.icon = VABIcons.get_icon("summary_report", Color(0.68, 0.98, 0.76), 20)
	summary_toggle_btn.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	summary_toggle_btn.tooltip_text = "Toggle Vessel Summary & Engineer's Report"
	UITheme.style_button(summary_toggle_btn, Color(0.09, 0.22, 0.14), Color(0.32, 0.78, 0.46), Color.WHITE, 19, 4, 4)
	summary_toggle_btn.pressed.connect(func():
		SoundManager.play_sfx("click", -10.0)
		summary_popup.visible = not summary_popup.visible
	)
	br_h.add_child(summary_toggle_btn)

	# Collapsible Vessel Summary & Engineer's Report Popup (HIDDEN BY DEFAULT!)
	summary_popup = PanelContainer.new()
	summary_popup.anchor_left = 1.0
	summary_popup.anchor_right = 1.0
	summary_popup.anchor_top = 1.0
	summary_popup.anchor_bottom = 1.0
	summary_popup.offset_left = -504
	summary_popup.offset_right = -176
	summary_popup.offset_top = -468
	summary_popup.offset_bottom = -64
	summary_popup.visible = false
	summary_popup.mouse_filter = Control.MOUSE_FILTER_STOP
	summary_popup.add_theme_stylebox_override("panel", UITheme.panel_style(Color(0.06, 0.085, 0.13, 0.97), Color(0.28, 0.44, 0.64, 0.92), 8, 1, 12))
	ui_root.add_child(summary_popup)

	var sv := VBoxContainer.new()
	sv.add_theme_constant_override("separation", 6)
	summary_popup.add_child(sv)

	var sh_row := HBoxContainer.new()
	sv.add_child(sh_row)
	var st_title := UITheme.make_label("Vessel Summary", 15, Color(0.95, 0.97, 1.0))
	st_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sh_row.add_child(st_title)

	env_btn = Button.new()
	env_btn.text = "Terra"
	env_btn.tooltip_text = "Cycle reference gravity & atmosphere (Terra, Vacuum, Luna, Ares, Veridia, Cryon)"
	env_btn.add_theme_font_size_override("font_size", 13)
	UITheme.style_button(env_btn, Color(0.13, 0.24, 0.38), Color(0.35, 0.65, 0.95), Color(0.88, 0.96, 1.0), 5, 8, 2)
	env_btn.pressed.connect(_cycle_ref_env)
	sh_row.add_child(env_btn)

	var sum_close := Button.new()
	sum_close.custom_minimum_size = Vector2(26, 26)
	sum_close.icon = VABIcons.get_icon("close_x", Color.WHITE, 14)
	sum_close.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	sum_close.tooltip_text = "Close Vessel Summary"
	UITheme.style_button(sum_close, Color(0.24, 0.13, 0.15), Color(0.65, 0.30, 0.30), Color.WHITE, 5, 3, 3)
	sum_close.pressed.connect(func(): summary_popup.visible = false)
	sh_row.add_child(sum_close)

	sv.add_child(HSeparator.new())

	stats_dv_val    = _add_stat_row(sv, "Delta-v",    "0 m/s")
	stats_mass_val  = _add_stat_row(sv, "Wet Mass",   "0.0 t")
	stats_twr_val   = _add_stat_row(sv, "TWR (SL)",   "0.00")
	stats_parts_val = _add_stat_row(sv, "Part Count", "0")
	stats_size_val  = _add_stat_row(sv, "Dimensions", "0.0m x 0.0m")

	stage_dv_box = VBoxContainer.new()
	stage_dv_box.add_theme_constant_override("separation", 3)
	sv.add_child(stage_dv_box)

	eng_report_btn = Button.new()
	eng_report_btn.text = "Engineer's Report: Flight Ready"
	eng_report_btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
	eng_report_btn.clip_text = true
	eng_report_btn.tooltip_text = "Pre-flight engineering checks"
	eng_report_btn.add_theme_font_size_override("font_size", 13)
	UITheme.style_button(eng_report_btn, Color(0.09, 0.22, 0.14), Color(0.28, 0.72, 0.42), Color(0.68, 0.98, 0.76), 5, 8, 4)
	sv.add_child(eng_report_btn)

	var eng_scroll := ScrollContainer.new()
	eng_scroll.custom_minimum_size = Vector2(0, 108)
	eng_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	eng_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	sv.add_child(eng_scroll)
	eng_checks_box = VBoxContainer.new()
	eng_checks_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	eng_checks_box.add_theme_constant_override("separation", 3)
	eng_scroll.add_child(eng_checks_box)

	# ===================== 6. PART ACTION WINDOW (PAW — RIGHT-CLICK TWEAKABLES!) =====================
	paw_panel = PanelContainer.new()
	paw_panel.custom_minimum_size = Vector2(276, 0)
	paw_panel.visible = false
	paw_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	paw_panel.add_theme_stylebox_override("panel", UITheme.panel_style(Color(0.065, 0.095, 0.145, 0.97), Color(0.94, 0.72, 0.20, 0.92), 8, 1, 10))
	ui_root.add_child(paw_panel)

	var paw_v := VBoxContainer.new()
	paw_v.add_theme_constant_override("separation", 6)
	paw_panel.add_child(paw_v)

	var paw_top := HBoxContainer.new()
	paw_v.add_child(paw_top)
	paw_title_lbl = UITheme.make_label("Part Tweakables", 14, Color(1.0, 0.84, 0.35))
	paw_title_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	paw_top.add_child(paw_title_lbl)
	var paw_close := Button.new()
	paw_close.custom_minimum_size = Vector2(26, 26)
	paw_close.icon = VABIcons.get_icon("close_x", Color.WHITE, 14)
	paw_close.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	paw_close.tooltip_text = "Close Part Action Window"
	UITheme.style_button(paw_close, Color(0.25, 0.14, 0.15), Color(0.65, 0.30, 0.30), Color.WHITE, 4, 4, 2)
	paw_close.pressed.connect(func(): paw_panel.visible = false)
	paw_top.add_child(paw_close)

	paw_v.add_child(HSeparator.new())
	paw_body_box = VBoxContainer.new()
	paw_body_box.add_theme_constant_override("separation", 6)
	paw_v.add_child(paw_body_box)

	# Unused legacy footer refs kept null cleanly (long bottom bar removed per redesign!)
	gizmo_bar = null
	com_coord_lbl = null
	col_coord_lbl = null
	sym_status_lbl = null
	gizmo_info_lbl = null

	var toast_box := PanelContainer.new()
	toast_box.anchor_left = 0.5
	toast_box.anchor_right = 0.5
	toast_box.offset_left = -300
	toast_box.offset_right = 300
	toast_box.offset_top = 52
	toast_box.offset_bottom = 80
	toast_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	toast_box.add_theme_stylebox_override("panel", UITheme.panel_style(Color(0.05, 0.075, 0.115, 0.86), Color(0.26, 0.40, 0.58, 0.70), 6, 1, 6))
	ui_root.add_child(toast_box)

	toast_lbl = UITheme.make_label("", 13, Color(0.95, 0.94, 0.86), HORIZONTAL_ALIGNMENT_CENTER)
	toast_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	toast_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	toast_box.add_child(toast_lbl)


func _add_stat_row(parent: VBoxContainer, key_txt: String, val_txt: String) -> Label:
	var row := HBoxContainer.new()
	parent.add_child(row)
	var kl := UITheme.make_label(key_txt, 13, Color(0.66, 0.75, 0.86))
	kl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(kl)
	var vl := UITheme.make_label(val_txt, 14, Color(0.96, 0.98, 1.0), HORIZONTAL_ALIGNMENT_RIGHT)
	row.add_child(vl)
	return vl


# ---------------------------------------------------------------------------
# 4-Column 3D Icon Grid & Hover Tooltip
# ---------------------------------------------------------------------------

func _load_icon(path: String) -> Texture2D:
	if not icon_cache.has(path):
		if ResourceLoader.exists(path):
			icon_cache[path] = load(path)
		else:
			icon_cache[path] = null
	return icon_cache[path]


func _toggle_left_panel() -> void:
	SoundManager.play_sfx("click", -11.0)
	_set_left_panel_collapsed(not left_panel_collapsed)


func _set_left_panel_collapsed(collapsed: bool) -> void:
	left_panel_collapsed = collapsed
	if left_drawer_vbox != null:
		left_drawer_vbox.visible = not collapsed
	if left_dock_rect != null:
		left_dock_rect.offset_right = 56 if collapsed else 312
	if left_collapse_btn != null:
		left_collapse_btn.icon = VABIcons.get_icon("chevron_right" if collapsed else "chevron_left", Color(0.88, 0.94, 1.0), 20)
	if bottom_tools_panel != null:
		var bx: float = 64.0 if collapsed else 320.0
		bottom_tools_panel.offset_left = bx
		bottom_tools_panel.offset_right = bx + 374.0
	if help_popup != null:
		var hx: float = 64.0 if collapsed else 320.0
		help_popup.offset_left = hx
		help_popup.offset_right = hx + 416.0
	_hide_part_tooltip()


func _rebuild_part_grid() -> void:
	if left_cat_title_lbl != null:
		for cdef in PartCatalog.CATEGORIES:
			if cdef["id"] == active_category:
				left_cat_title_lbl.text = cdef["label"]
				break

	for cid in cat_buttons:
		var cb: Button = cat_buttons[cid]
		if cid == active_category:
			UITheme.style_button(cb, Color(0.18, 0.42, 0.62), Color(0.48, 0.86, 1.0), Color.WHITE, 6, 4, 4)
			cb.icon = VABIcons.get_icon("cat_" + cid, Color(1.0, 0.96, 0.84), 22)
		else:
			UITheme.style_button(cb, Color(0.10, 0.14, 0.20), Color(0.22, 0.30, 0.42), Color(0.78, 0.86, 0.96), 6, 4, 4)
			cb.icon = VABIcons.get_icon("cat_" + cid, Color(0.74, 0.82, 0.92), 22)

	for sp in profile_buttons:
		var pb: Button = profile_buttons[sp]
		if sp == active_size_profile:
			UITheme.style_button(pb, Color(0.16, 0.36, 0.56), Color(0.45, 0.85, 1.0), Color.WHITE, 4, 4, 2)
		else:
			UITheme.style_button(pb, Color(0.09, 0.12, 0.18), Color(0.20, 0.28, 0.40), Color(0.74, 0.82, 0.92), 4, 4, 2)

	for c in part_grid.get_children():
		c.queue_free()

	var filtered := PartCatalog.get_parts_filtered(active_category, search_text, active_size_profile)
	for p in filtered:
		var pid: String = p["id"]
		var is_held: bool = (placing_part_id == pid)

		var tile := Button.new()
		tile.custom_minimum_size = Vector2(74, 74)
		tile.clip_contents = true
		tile.tooltip_text = p["name"]
		var bg_c := Color(0.16, 0.36, 0.56, 0.98) if is_held else Color(0.11, 0.15, 0.21, 0.96)
		var bd_c := Color(0.45, 0.92, 1.0, 1.0) if is_held else Color(0.24, 0.33, 0.46, 0.88)
		UITheme.style_button(tile, bg_c, bd_c, Color.WHITE, 6, 3, 3)
		tile.pressed.connect(_on_tile_clicked.bind(pid))
		tile.mouse_entered.connect(_show_part_tooltip.bind(p, tile))
		tile.mouse_exited.connect(_hide_part_tooltip)
		part_grid.add_child(tile)

		# Clean 3D Studio Thumbnail filling the square tile (hover shows 13px+ part info card)
		var tex := _load_icon(p["icon"])
		if tex != null:
			var tr := TextureRect.new()
			tr.texture = tex
			tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
			tr.set_anchors_preset(Control.PRESET_FULL_RECT)
			tr.offset_left = 4; tr.offset_top = 4; tr.offset_right = -4; tr.offset_bottom = -4
			tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
			tile.add_child(tr)


func _show_part_tooltip(p: Dictionary, tile: Control) -> void:
	var size_tag := "Radial"
	if p.get("attach_mode") == "stack":
		var r: float = float(p.get("radius", 0.625))
		size_tag = "1.875m Heavy" if r > 0.8 else ("0.625m Small" if r < 0.45 else "1.25m Standard")

	var txt := "[b][color=#7ad4ff]%s[/color][/b]\n" % p["name"]
	txt += "[color=#889db8]%s  •  %s[/color]\n" % [p.get("mfr", "Kerbal Space"), size_tag]
	txt += "[color=#8ef57a]Cost: ₡ %d[/color]   |   [color=#dce8f8]Dry Mass: %.2f t[/color]\n" % [int(p.get("cost", 0)), float(p["dry_mass"])]
	if float(p.get("fuel_mass", 0.0)) > 0.0:
		txt += "[color=#ffb85c]Propellant: %.2f t (%s)[/color]\n" % [float(p["fuel_mass"]), str(p["fuel_type"]).capitalize()]
	if float(p.get("thrust_kn", 0.0)) > 0.0:
		txt += "[color=#ff8855]Thrust: %.0f kN[/color]   |   [color=#ffd866]Isp: %.0fs (ASL) – %.0fs (Vac)[/color]\n" % [
			float(p["thrust_kn"]), float(p["isp_atm"]), float(p["isp_vac"])
		]
	if float(p.get("torque", 0.0)) > 0.0:
		txt += "[color=#f5d76e]SAS / RCS Torque: %.1f kN·m[/color]\n" % float(p["torque"])
	txt += "\n[color=#b8cae0]%s[/color]" % p["desc"]
	tooltip_rtl.text = txt
	var gy: float = clampf(tile.global_position.y - 10.0, 62.0, get_viewport().get_visible_rect().size.y - 220.0)
	var gx: float = (left_dock_rect.get_global_rect().end.x + 8.0) if left_dock_rect != null else 320.0
	tooltip_panel.position = Vector2(gx, gy)
	tooltip_panel.visible = true


func _hide_part_tooltip() -> void:
	if tooltip_panel != null:
		tooltip_panel.visible = false


# ---------------------------------------------------------------------------
# KSP Green Snap Nodes + Surface Raycast Snapping + Symmetry Mirroring!
# ---------------------------------------------------------------------------

func _on_tile_clicked(part_id: String) -> void:
	SoundManager.play_sfx("click", -9.0)
	if placing_part_id == part_id and held_subtree.is_empty():
		# Second click cancels holding
		_cancel_placing()
		return
	current_tool = BuildTool.PLACE
	_cancel_placing() # put back whatever was already in hand
	placing_part_id = part_id
	held_rot_offset = Vector3.ZERO
	_held_root_props = {}
	selected_uid = -1
	paw_panel.visible = false
	_rebuild_3d_gizmo()
	_rebuild_open_stack_nodes()
	_rebuild_part_grid()
	_refresh_tool_buttons()
	_update_ghost_from_mouse(_last_mouse_pos)
	var def := PartCatalog.get_part(part_id)
	_show_toast("Holding %s — Snap onto green node or hull (hold [Alt] for Node-Only snap, [W/A/S/D/Q/E] rotate, [R] Radial/Mirror)!" % def["name"])


func _clear_ghost_pool() -> void:
	_ghost_pool.clear()
	_ghost_pool_key = ""
	_ghost_pool_mat = null
	_clear_children(ghost_root)


func _cancel_placing(restore: bool = true) -> void:
	var origin := _held_origin
	_held_origin = {}
	placing_part_id = ""
	_held_root_props = {}
	held_subtree.clear()
	_compound_start_active = false
	_compound_start_uid = -1
	_current_placement_plan.clear()
	_placement_valid = false
	_clear_ghost_pool()
	_clear_children(snap_nodes_root)
	if restore and not origin.is_empty():
		_restore_held(origin)
	_rebuild_part_grid()
	if current_tab == EditorTab.SUBASM:
		_rebuild_subasm_tab()


func _restore_held(origin: Dictionary) -> void:
	if origin["kind"] == "parked":
		_add_parked(origin["item"])
		return
	var parts: Array = blueprint.get("parts", [])
	parts.append_array(origin["parts"])
	blueprint["parts"] = parts
	# Restore any EAS-4 Struts & FTX-2 Fuel Ducts that were anchored to the picked-up parts!
	if origin.has("links"):
		blueprint["links"] = (origin["links"] as Array).duplicate(true)
	# The detach never happened, so drop its undo step too
	if not undo_stack.is_empty() and is_same(undo_stack.back(), origin["undo_top"]):
		undo_stack.pop_back()
	_rebuild_rocket_3d()
	_refresh_all_ui()


## Discovers every unoccupied top & bottom stack node across the entire rocket (orientation-aware!)
func _rebuild_open_stack_nodes() -> void:
	_clear_children(snap_nodes_root)
	_open_stack_nodes.clear()
	if placing_part_id == "":
		return
	var held_def := PartCatalog.get_part(placing_part_id)
	if held_def.is_empty():
		return

	var bp_parts: Array = blueprint.get("parts", [])
	# Collect existing node centers & orientations to check occupancy
	var all_centers: Array[Dictionary] = []
	for e in bp_parts:
		var ed := PartCatalog.get_part(e["type"])
		if ed.is_empty():
			continue
		var pa: Array = e["pos"]
		var ry: float = float(e.get("rot_y", 0.0))
		var ra: Array = e.get("rot", [0.0, ry, 0.0])
		var eb := Basis.from_euler(Vector3(float(ra[0]), float(ra[1]), float(ra[2]))).orthonormalized()
		all_centers.append({
			"uid": int(e["uid"]),
			"pos": Vector3(float(pa[0]), float(pa[1]), float(pa[2])),
			"up": eb.y.normalized(),
			"hh": float(ed["height"]) * 0.5,
			"def": ed,
			"sym_group": int(e.get("sym_group", -1)),
		})

	for info in all_centers:
		var ed: Dictionary = info["def"]
		var cpos: Vector3 = info["pos"]
		var up_v: Vector3 = info["up"]
		var hh: float = info["hh"]

		if ed.get("has_top_node", false):
			var top_pt := cpos + up_v * hh
			if not _is_stack_point_occupied(top_pt, info["uid"], all_centers):
				var nr: float = float(ed.get("top_radius", ed.get("radius", 0.625)))
				var marker := _spawn_green_node_sphere(top_pt, nr)
				_open_stack_nodes.append({
					"pos": top_pt, "dir": up_v, "dir_up": 1, "radius": nr,
					"parent_uid": info["uid"], "sym_group": info["sym_group"],
					"marker": marker,
				})

		if ed.get("has_bottom_node", false):
			var bot_pt := cpos - up_v * hh
			if not _is_stack_point_occupied(bot_pt, info["uid"], all_centers):
				var nr2: float = float(ed.get("bottom_radius", ed.get("radius", 0.625)))
				var marker2 := _spawn_green_node_sphere(bot_pt, nr2)
				_open_stack_nodes.append({
					"pos": bot_pt, "dir": -up_v, "dir_up": -1, "radius": nr2,
					"parent_uid": info["uid"], "sym_group": info["sym_group"],
					"marker": marker2,
				})


func _shortest_arc_basis(from_dir: Vector3, to_dir: Vector3) -> Basis:
	var a := from_dir.normalized()
	var b := to_dir.normalized()
	var d: float = clampf(a.dot(b), -1.0, 1.0)
	if d > 0.9999:
		return Basis.IDENTITY
	if d < -0.9999:
		var ortho := Vector3.RIGHT if absf(a.x) < 0.9 else Vector3.FORWARD
		return Basis(a.cross(ortho).normalized(), PI)
	return Basis(a.cross(b).normalized(), acos(d))


## Exact right-handed (det = +1) bilateral mirror across the YZ (X = 0) plane for KSP Mirror Symmetry!
func _mirror_basis_yz(b: Basis) -> Basis:
	var bx := Vector3(-b.x.x, b.x.y, b.x.z)
	var by := Vector3(-b.y.x, b.y.y, b.y.z)
	var bz := bx.cross(by)
	if bz.length_squared() < 1e-6:
		return b
	return Basis(bx.normalized(), by.normalized(), bz.normalized()).orthonormalized()


func _compute_plan_child_transform(item: Dictionary, item0: Dictionary, ch: Dictionary) -> Dictionary:
	if bool(item.get("mirror_from_zero", false)) and not item0.is_empty():
		var b0 := Basis.from_euler(item0["rot"] as Vector3).orthonormalized()
		var cp0: Vector3 = (item0["pos"] as Vector3) + b0 * (ch["rel_pos"] as Vector3)
		var cb0 := (b0 * Basis.from_euler(ch["rel_rot"] as Vector3)).orthonormalized()
		return {
			"pos": Vector3(-cp0.x, cp0.y, cp0.z),
			"rot": _mirror_basis_yz(cb0).get_euler(),
		}
	var root_basis := Basis.from_euler(item["rot"] as Vector3).orthonormalized()
	return {
		"pos": (item["pos"] as Vector3) + root_basis * (ch["rel_pos"] as Vector3),
		"rot": (root_basis * Basis.from_euler(ch["rel_rot"] as Vector3)).orthonormalized().get_euler(),
	}


func _is_stack_point_occupied(pt: Vector3, self_uid: int, all_centers: Array[Dictionary]) -> bool:
	for other in all_centers:
		if other["uid"] == self_uid:
			continue
		var od: Dictionary = other["def"]
		if od.get("attach_mode") != "stack":
			continue
		var opos: Vector3 = other["pos"]
		var oup: Vector3 = other["up"]
		var ohh: float = other["hh"]
		if bool(od.get("has_top_node", false)) and pt.distance_to(opos + oup * ohh) < 0.11:
			return true
		if bool(od.get("has_bottom_node", false)) and pt.distance_to(opos - oup * ohh) < 0.11:
			return true
	return false


## Discovers ALL unoccupied stack attach points on the held root AND any held subtree / merged craft!
func _held_free_attach_points(def: Dictionary) -> Array[Dictionary]:
	var local_parts: Array[Dictionary] = [{
		"idx": -1,
		"pos": Vector3.ZERO,
		"up": Vector3.UP,
		"hh": float(def.get("height", 1.0)) * 0.5,
		"def": def,
	}]
	for ci in range(held_subtree.size()):
		var ch: Dictionary = held_subtree[ci]
		var cdef := PartCatalog.get_part(ch.get("type", ""))
		if cdef.is_empty() or cdef.get("attach_mode", "") != "stack":
			continue
		var cb := Basis.from_euler(ch["rel_rot"] as Vector3).orthonormalized()
		local_parts.append({
			"idx": ci,
			"pos": ch["rel_pos"] as Vector3,
			"up": cb.y.normalized(),
			"hh": float(cdef.get("height", 1.0)) * 0.5,
			"def": cdef,
		})

	var out: Array[Dictionary] = []
	for lp in local_parts:
		var ld: Dictionary = lp["def"]
		var lpos: Vector3 = lp["pos"]
		var lup: Vector3 = lp["up"]
		var lhh: float = lp["hh"]
		var is_root: bool = (int(lp["idx"]) == -1)
		var ends: Array = []
		if bool(ld.get("has_bottom_node", false)):
			ends.append({"pos": lpos - lup * lhh, "dir": -lup})
		if bool(ld.get("has_top_node", false)):
			ends.append({"pos": lpos + lup * lhh, "dir": lup})
		for ep in ends:
			var pt: Vector3 = ep["pos"]
			var occupied: bool = false
			for other in local_parts:
				if int(other["idx"]) == int(lp["idx"]):
					continue
				var od: Dictionary = other["def"]
				var opos: Vector3 = other["pos"]
				var oup: Vector3 = other["up"]
				var ohh: float = other["hh"]
				if bool(od.get("has_top_node", false)) and pt.distance_to(opos + oup * ohh) < 0.11:
					occupied = true
					break
				if bool(od.get("has_bottom_node", false)) and pt.distance_to(opos - oup * ohh) < 0.11:
					occupied = true
					break
			if not occupied:
				out.append({
					"local_pos": pt,
					"local_dir": ep["dir"],
					"is_root": is_root,
				})
	return out


func _spawn_green_node_sphere(pos: Vector3, node_radius: float) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var sm := SphereMesh.new()
	var r: float = clampf(node_radius * 0.30, 0.13, 0.28)
	sm.radius = r; sm.height = r * 2.0
	sm.radial_segments = 16; sm.rings = 8
	mi.mesh = sm
	mi.position = pos
	mi.material_override = _snap_node_mat
	snap_nodes_root.add_child(mi)
	return mi


## Computes live KSP snap placement plan (Stack Node magnetic snap OR Radial Surface Raycast!)
func _update_ghost_from_mouse(screen_pos: Vector2) -> void:
	_current_placement_plan.clear()
	_placement_valid = false

	if placing_part_id == "" or camera == null:
		_clear_ghost_pool()
		return
	var def := PartCatalog.get_part(placing_part_id)
	if def.is_empty():
		_clear_ghost_pool()
		return

	# Reset green node highlights
	for nd in _open_stack_nodes:
		if is_instance_valid(nd["marker"]):
			nd["marker"].material_override = _snap_node_mat

	# Special Point-to-Point Compound Connector Preview (EAS-4 Strut / FTX-2 Fuel Duct, Radial & Mirror!)
	if def.get("is_compound", false):
		_clear_ghost_pool()
		var hit_c := _raycast_parts_analytical(screen_pos)
		var is_fuel_c: bool = (def.get("compound_kind", "strut") == "fuel")
		if _compound_start_active:
			var end_uid: int = int(hit_c["uid"])
			var end_pt: Vector3 = hit_c["position"] if end_uid >= 0 else (_compound_start_pos + Vector3(0.6, 0.0, 0.0))
			_placement_valid = (end_uid >= 0 and _compound_start_pos.distance_to(end_pt) > 0.12)
			var gmat_c := _ghost_valid_mat if _placement_valid else _ghost_invalid_mat
			var sym_n_c: int = SYM_MODES[sym_index]
			var is_mir_c: bool = (mirror_symmetry and sym_n_c >= 2)
			if is_mir_c:
				for sgn in [1.0, -1.0]:
					var s_m := Vector3(_compound_start_pos.x * sgn, _compound_start_pos.y, _compound_start_pos.z)
					var e_m := Vector3(end_pt.x * sgn, end_pt.y, end_pt.z)
					ghost_root.add_child(PartCatalog.build_compound_link_mesh(s_m, e_m, is_fuel_c, gmat_c))
			else:
				for si in range(sym_n_c):
					var ang_c: float = TAU * float(si) / float(sym_n_c)
					var s_rot := _compound_start_pos.rotated(Vector3.UP, ang_c)
					var e_rot := end_pt.rotated(Vector3.UP, ang_c)
					ghost_root.add_child(PartCatalog.build_compound_link_mesh(s_rot, e_rot, is_fuel_c, gmat_c))
			_current_placement_plan.append({
				"compound": true, "kind": def.get("compound_kind", "strut"),
				"start": _compound_start_pos, "end": end_pt,
				"start_uid": _compound_start_uid, "end_uid": end_uid,
				"sym_count": 2 if is_mir_c else sym_n_c,
				"is_mirror": is_mir_c,
			})
		elif int(hit_c["uid"]) >= 0:
			var dot_mi := MeshInstance3D.new()
			var sm_c := SphereMesh.new(); sm_c.radius = 0.14; sm_c.height = 0.28
			dot_mi.mesh = sm_c; dot_mi.position = hit_c["position"]; dot_mi.material_override = _ghost_valid_mat
			ghost_root.add_child(dot_mi)
			_placement_valid = true
			_current_placement_plan.append({
				"compound_anchor": true, "pos": hit_c["position"], "uid": int(hit_c["uid"]),
			})
		return

	# If rocket is completely empty, place root part at (0, H, 0)
	if blueprint.get("parts", []).is_empty():
		_current_placement_plan.append({
			"type": placing_part_id,
			"pos": Vector3(0.0, _first_part_height(def), 0.0),
			"rot": held_rot_offset,
			"parent_uid": -1,
			"attach_kind": "stack",
			"sym_method": "radial",
		})
		_placement_valid = true
		_spawn_ghosts_from_plan()
		return

	# 1. Check Magnetic Green Stack Node Snapping (true 3D orientation alignment + full subtree / merged craft open ends!)
	var free_pts := _held_free_attach_points(def)
	var held_basis := Basis.from_euler(held_rot_offset).orthonormalized()
	var best_node: Dictionary = {}
	var best_attach_pt: Dictionary = {}
	var best_px_dist: float = 84.0

	if not free_pts.is_empty():
		for nd in _open_stack_nodes:
			var npos: Vector3 = nd["pos"]
			if camera.is_position_behind(npos):
				continue
			var ndir: Vector3 = nd.get("dir", Vector3(0.0, float(nd["dir_up"]), 0.0)).normalized()
			# Find best open attach point on the held part/subtree whose outward normal faces opposite to ndir!
			var matched_pt: Dictionary = {}
			var best_dot: float = -0.50 # Must face within 60 deg of opposite to target node!
			for fp in free_pts:
				var wdir: Vector3 = (held_basis * (fp["local_dir"] as Vector3)).normalized()
				var dot_v: float = wdir.dot(ndir)
				# Prefer root's own free ends over deep child ends on ties
				var eff_dot: float = dot_v - (0.04 if bool(fp["is_root"]) else 0.0)
				if dot_v < -0.50 and eff_dot < best_dot:
					best_dot = eff_dot
					matched_pt = fp
			if matched_pt.is_empty():
				continue
			var sp := camera.unproject_position(npos)
			var d_px: float = sp.distance_to(screen_pos)
			if d_px < best_px_dist:
				best_px_dist = d_px
				best_node = nd
				best_attach_pt = matched_pt

	if not best_node.is_empty():
		if is_instance_valid(best_node["marker"]):
			best_node["marker"].material_override = _snap_node_hot_mat
		var dir_v: Vector3 = best_node.get("dir", Vector3(0.0, float(best_node["dir_up"]), 0.0)).normalized()
		var loc_pos: Vector3 = best_attach_pt["local_pos"]
		var loc_dir: Vector3 = best_attach_pt["local_dir"]
		var cur_wdir: Vector3 = (held_basis * loc_dir).normalized()
		var aligned_b := (_shortest_arc_basis(cur_wdir, -dir_v) * held_basis).orthonormalized()
		var target_pos: Vector3 = (best_node["pos"] as Vector3) - aligned_b * loc_pos

		# Automatic Symmetry Mirroring if snapping onto a symmetric Side Booster Tank!
		var p_sg: int = int(best_node["sym_group"])
		var p_entry := _find_part_entry(int(best_node["parent_uid"]))
		var p_sym_method: String = str(p_entry.get("sym_method", "radial")) if not p_entry.is_empty() else "radial"
		if p_sg >= 0:
			var p_yaw: float = float(p_entry.get("rot_y", 0.0)) if not p_entry.is_empty() else 0.0
			# Primary item first so mirror siblings can mirror cleanly from item 0!
			_current_placement_plan.append({
				"type": placing_part_id,
				"pos": target_pos,
				"rot": aligned_b.get_euler(),
				"parent_uid": int(best_node["parent_uid"]),
				"attach_kind": "stack",
				"sym_method": p_sym_method,
			})
			for sib in blueprint.get("parts", []):
				var suid: int = int(sib["uid"])
				if int(sib.get("sym_group", -1)) == p_sg and suid != int(best_node["parent_uid"]):
					var sdef := PartCatalog.get_part(sib["type"])
					var spa: Array = sib["pos"]
					var spos := Vector3(float(spa[0]), float(spa[1]), float(spa[2]))
					var sra: Array = sib.get("rot", [0.0, float(sib.get("rot_y", 0.0)), 0.0])
					var sb := Basis.from_euler(Vector3(float(sra[0]), float(sra[1]), float(sra[2]))).orthonormalized()
					var s_dir := sb.y.normalized() * float(best_node["dir_up"])
					var shh: float = float(sdef["height"]) * 0.5
					var s_node_pt := spos + s_dir * shh
					if p_sym_method == "mirror":
						var mir_b := _mirror_basis_yz(aligned_b)
						var mir_pos := Vector3(-target_pos.x, target_pos.y, target_pos.z)
						_current_placement_plan.append({
							"type": placing_part_id,
							"pos": mir_pos,
							"rot": mir_b.get_euler(),
							"parent_uid": suid,
							"attach_kind": "stack",
							"sym_method": "mirror",
							"mirror_from_zero": true,
						})
					else:
						var dyaw: float = float(sib.get("rot_y", 0.0)) - p_yaw
						var rot_s := (Basis(Vector3.UP, dyaw) * aligned_b).orthonormalized()
						var s_wdir := (rot_s * loc_dir).normalized()
						rot_s = (_shortest_arc_basis(s_wdir, -s_dir) * rot_s).orthonormalized()
						_current_placement_plan.append({
							"type": placing_part_id,
							"pos": s_node_pt - rot_s * loc_pos,
							"rot": rot_s.get_euler(),
							"parent_uid": suid,
							"attach_kind": "stack",
							"sym_method": p_sym_method,
						})
		else:
			_current_placement_plan.append({
				"type": placing_part_id,
				"pos": target_pos,
				"rot": aligned_b.get_euler(),
				"parent_uid": int(best_node["parent_uid"]),
				"attach_kind": "stack",
				"sym_method": "radial",
			})
		_placement_valid = true
		_spawn_ghosts_from_plan()
		return

	# 2. Check Magnetic Radial Decoupler Pylons first (so boosters never accidentally glue to the core tank behind a thin decoupler!),
	#    then fall back to Oriented & Tapered Radial / Surface Raycast onto any existing rocket hull!
	var node_snap_only: bool = Input.is_key_pressed(KEY_ALT)
	if not node_snap_only:
		var can_mount_rdec: bool = (not bool(def.get("is_radial_mount", false))) and (bool(def.get("surface_attach", false)) or def.get("attach_mode", "") == "stack")
		if can_mount_rdec:
			var occupied_rdecs: Dictionary = {}
			for pe_chk in blueprint.get("parts", []):
				var p_par: int = int(pe_chk.get("parent_uid", -1))
				if p_par >= 0:
					occupied_rdecs[p_par] = true
			var best_rd_e: Dictionary = {}
			var best_rd_def: Dictionary = {}
			var best_rd_pos := Vector3.ZERO
			var best_rd_px: float = 48.0
			var best_rd_depth: float = INF
			for e_rd in blueprint.get("parts", []):
				var rduid: int = int(e_rd["uid"])
				if occupied_rdecs.has(rduid):
					continue
				var rdd := PartCatalog.get_part(e_rd.get("type", ""))
				if not bool(rdd.get("is_radial_mount", false)):
					continue
				var rdpa: Array = e_rd["pos"]
				var rdp := Vector3(float(rdpa[0]), float(rdpa[1]), float(rdpa[2]))
				var rdra: Array = e_rd.get("rot", [0.0, float(e_rd.get("rot_y", 0.0)), 0.0])
				var rdb := Basis.from_euler(Vector3(float(rdra[0]), float(rdra[1]), float(rdra[2]))).orthonormalized()
				var mpt := rdp + rdb * Vector3(float(rdd.get("outboard_x", 0.22)), 0.0, 0.0)
				if camera.is_position_behind(mpt):
					continue
				var d_px: float = camera.unproject_position(mpt).distance_to(screen_pos)
				var d_cam: float = camera.global_position.distance_to(mpt)
				if d_px < best_rd_px and (d_px < best_rd_px - 8.0 or d_cam < best_rd_depth):
					best_rd_px = d_px
					best_rd_depth = d_cam
					best_rd_e = e_rd
					best_rd_def = rdd
					best_rd_pos = mpt
			if not best_rd_e.is_empty():
				_build_radial_surface_plan(def, best_rd_e, best_rd_def, best_rd_pos)
				if not _current_placement_plan.is_empty():
					_placement_valid = true
					_spawn_ghosts_from_plan()
					return

		var hit_info := _raycast_parts_analytical(screen_pos)
		if int(hit_info["uid"]) >= 0:
			var hit_uid: int = int(hit_info["uid"])
			var parent_entry := _find_part_entry(hit_uid)
			if not parent_entry.is_empty():
				var pdef := PartCatalog.get_part(parent_entry["type"])
				var allow_on_rad_dec: bool = bool(pdef.get("is_radial_mount", false)) and (bool(def.get("surface_attach", false)) or def.get("attach_mode", "") == "stack")
				var allow_srf: bool = bool(def.get("surface_attach", false)) and bool(pdef.get("allow_surface_children", true))
				if allow_on_rad_dec or allow_srf:
					_build_radial_surface_plan(def, parent_entry, pdef, hit_info["position"])
					if not _current_placement_plan.is_empty():
						_placement_valid = true
						_spawn_ghosts_from_plan()
						return

	# 3. Friendly Fallback Preview near cursor ray so player always sees the 3D part in hand!
	var ro2 := camera.project_ray_origin(screen_pos)
	var rd2 := camera.project_ray_normal(screen_pos)
	var cam_fwd := -camera.global_transform.basis.z
	var plane_n := Vector3(cam_fwd.x, 0.0, cam_fwd.z).normalized()
	if plane_n.length() < 0.01:
		plane_n = Vector3.BACK
	var denom: float = rd2.dot(plane_n)
	var hover_pt := Vector3(0, 4, 0)
	if absf(denom) > 1e-4:
		var t: float = (cam_target - ro2).dot(plane_n) / denom
		if t > 0.5:
			hover_pt = ro2 + rd2 * t

	_current_placement_plan.append({
		"type": placing_part_id,
		"pos": hover_pt,
		"rot": held_rot_offset,
		"parent_uid": -1,
		"attach_kind": "floating",
	})
	_placement_valid = false # Shows red/orange ghost until touching a green node or hull!
	_spawn_ghosts_from_plan()


func _first_part_height(def: Dictionary) -> float:
	var lowest: float = -float(def["height"]) * 0.5
	for ch in held_subtree:
		var half: float = float(PartCatalog.get_part(ch["type"]).get("height", 0.0)) * 0.5
		lowest = minf(lowest, (ch["rel_pos"] as Vector3).y - half)
	return maxf(3.0, 0.8 - lowest)


func _build_radial_surface_plan(def: Dictionary, parent_entry: Dictionary, pdef: Dictionary, hit_pos: Vector3) -> void:
	var sym_count: int = SYM_MODES[sym_index]
	var ppa: Array = parent_entry["pos"]
	var ppos := Vector3(float(ppa[0]), float(ppa[1]), float(ppa[2]))
	var pra: Array = parent_entry.get("rot", [0.0, float(parent_entry.get("rot_y", 0.0)), 0.0])
	var p_basis := Basis.from_euler(Vector3(float(pra[0]), float(pra[1]), float(pra[2]))).orthonormalized()
	var p_inv_b := p_basis.inverse()
	var phh: float = float(pdef["height"]) * 0.5
	var local_hit := p_inv_b * (hit_pos - ppos)
	var local_y: float = clampf(snappedf(local_hit.y, 0.05), -phh + 0.08, phh - 0.08)
	var held_b := Basis.from_euler(held_rot_offset).orthonormalized()

	# Case A: Attaching a Side Fuel Tank or SRB directly onto a TT-38K Radial Decoupler!
	if pdef.get("is_radial_mount", false):
		# Prevent overlapping a second booster on an already occupied radial decoupler!
		var p_uid_a: int = int(parent_entry["uid"])
		for existing_e in blueprint.get("parts", []):
			if int(existing_e.get("parent_uid", -1)) == p_uid_a:
				return
		var out_x: float = float(pdef.get("outboard_x", 0.22))
		var offset_r: float = out_x + (float(def["radius"]) if def.get("attach_mode") == "stack" else 0.0)
		var p_sg: int = int(parent_entry.get("sym_group", -1))
		var p_sm_a: String = str(parent_entry.get("sym_method", "radial"))
		var targets: Array = [parent_entry]
		if p_sg >= 0:
			for e in blueprint.get("parts", []):
				if int(e.get("sym_group", -1)) == p_sg and int(e["uid"]) != p_uid_a:
					targets.append(e)
		var p0_world: Vector3 = ppos + p_basis * Vector3(offset_r, local_y, 0.0)
		var b0_world := (p_basis * held_b).orthonormalized()
		for ti in range(targets.size()):
			var te: Dictionary = targets[ti]
			if ti == 0:
				_current_placement_plan.append({
					"type": def["id"],
					"pos": p0_world,
					"rot": b0_world.get_euler(),
					"parent_uid": int(te["uid"]),
					"attach_kind": "radial",
					"sym_method": p_sm_a,
				})
			elif p_sm_a == "mirror":
				_current_placement_plan.append({
					"type": def["id"],
					"pos": Vector3(-p0_world.x, p0_world.y, p0_world.z),
					"rot": _mirror_basis_yz(b0_world).get_euler(),
					"parent_uid": int(te["uid"]),
					"attach_kind": "radial",
					"sym_method": "mirror",
					"mirror_from_zero": true,
				})
			else:
				var tpa: Array = te["pos"]
				var tpos := Vector3(float(tpa[0]), float(tpa[1]), float(tpa[2]))
				var tra: Array = te.get("rot", [0.0, float(te.get("rot_y", 0.0)), 0.0])
				var tb := Basis.from_euler(Vector3(float(tra[0]), float(tra[1]), float(tra[2]))).orthonormalized()
				_current_placement_plan.append({
					"type": def["id"],
					"pos": tpos + tb * Vector3(offset_r, local_y, 0.0),
					"rot": (tb * held_b).orthonormalized().get_euler(),
					"parent_uid": int(te["uid"]),
					"attach_kind": "radial",
					"sym_method": p_sm_a,
				})
		return

	# Case B: True 3D Oriented & Tapered Radial Surface Attachment around cylindrical/conical parent!
	# Account for radial parents whose cylinder centerline is shifted outward along +X (e.g. SRBs: outboard_x == radius)!
	var p_axis_off := Vector3(float(pdef.get("outboard_x", 0.0)), 0.0, 0.0) if pdef.get("attach_mode") == "radial" else Vector3.ZERO
	var local_hit_axis := local_hit - p_axis_off
	var base_angle: float = atan2(-local_hit_axis.z, local_hit_axis.x)
	if angle_snap:
		var snap_rad: float = deg_to_rad(15.0)
		base_angle = round(base_angle / snap_rad) * snap_rad

	# Interpolate exact surface radius along conical/tapered hulls (Pods, Nose Cones, Adapters)!
	var r_bot: float = float(pdef.get("bottom_radius", pdef.get("radius", PartCatalog.R_STD)))
	var r_top: float = float(pdef.get("top_radius", pdef.get("radius", PartCatalog.R_STD)))
	var frac_y: float = clampf((local_y + phh) / maxf(2.0 * phh, 0.01), 0.0, 1.0)
	var attach_r: float = lerpf(r_bot, r_top, frac_y)
	var slope_tilt: float = 0.0
	if def.get("attach_mode") == "stack":
		attach_r += float(def.get("radius", PartCatalog.R_STD))
	else:
		# Tilt radial surface hardware (RCS, Solar, Chutes) flush against tapered capsule walls!
		var cone_slope: float = atan2(r_bot - r_top, maxf(2.0 * phh, 0.05))
		if absf(cone_slope) > 0.05:
			slope_tilt = cone_slope

	var center_xz := Vector2(ppos.x, ppos.z)
	var around_origin: bool = center_xz.length() < 0.08
	var p_sg2: int = int(parent_entry.get("sym_group", -1))

	if around_origin:
		if mirror_symmetry and sym_count >= 2:
			var loc_p0 := p_axis_off + Vector3(cos(base_angle) * attach_r, local_y, -sin(base_angle) * attach_r)
			var loc_b0 := (Basis(Vector3.UP, base_angle) * Basis(Vector3.BACK, slope_tilt) * held_b).orthonormalized()
			var w_p0 := ppos + p_basis * loc_p0
			var w_b0 := (p_basis * loc_b0).orthonormalized()
			_current_placement_plan.append({
				"type": def["id"],
				"pos": w_p0,
				"rot": w_b0.get_euler(),
				"parent_uid": int(parent_entry["uid"]),
				"attach_kind": "radial",
				"sym_method": "mirror",
			})
			_current_placement_plan.append({
				"type": def["id"],
				"pos": Vector3(-w_p0.x, w_p0.y, w_p0.z),
				"rot": _mirror_basis_yz(w_b0).get_euler(),
				"parent_uid": int(parent_entry["uid"]),
				"attach_kind": "radial",
				"sym_method": "mirror",
				"mirror_from_zero": true,
			})
		else:
			for i in range(sym_count):
				var a: float = base_angle + (TAU * float(i) / float(sym_count))
				var loc_pi := p_axis_off + Vector3(cos(a) * attach_r, local_y, -sin(a) * attach_r)
				var loc_bi := (Basis(Vector3.UP, a) * Basis(Vector3.BACK, slope_tilt) * held_b).orthonormalized()
				_current_placement_plan.append({
					"type": def["id"],
					"pos": ppos + p_basis * loc_pi,
					"rot": (p_basis * loc_bi).orthonormalized().get_euler(),
					"parent_uid": int(parent_entry["uid"]),
					"attach_kind": "radial",
					"sym_method": "radial",
				})
	elif p_sg2 >= 0 and sym_count > 1:
		# Inherit parent side-booster symmetry (both Mirror & Radial handled cleanly in 3D!)
		var p_sm2: String = str(parent_entry.get("sym_method", "radial"))
		var loc_p0 := p_axis_off + Vector3(cos(base_angle) * attach_r, local_y, -sin(base_angle) * attach_r)
		var loc_b0 := (Basis(Vector3.UP, base_angle) * Basis(Vector3.BACK, slope_tilt) * held_b).orthonormalized()
		var w_p0 := ppos + p_basis * loc_p0
		var w_b0 := (p_basis * loc_b0).orthonormalized()
		var p_uid2: int = int(parent_entry["uid"])
		_current_placement_plan.append({
			"type": def["id"],
			"pos": w_p0,
			"rot": w_b0.get_euler(),
			"parent_uid": p_uid2,
			"attach_kind": "radial",
			"sym_method": p_sm2,
		})
		for sib in blueprint.get("parts", []):
			var suid2: int = int(sib["uid"])
			if int(sib.get("sym_group", -1)) == p_sg2 and suid2 != p_uid2:
				if p_sm2 == "mirror":
					_current_placement_plan.append({
						"type": def["id"],
						"pos": Vector3(-w_p0.x, w_p0.y, w_p0.z),
						"rot": _mirror_basis_yz(w_b0).get_euler(),
						"parent_uid": suid2,
						"attach_kind": "radial",
						"sym_method": "mirror",
						"mirror_from_zero": true,
					})
				else:
					var spa: Array = sib["pos"]
					var spos := Vector3(float(spa[0]), float(spa[1]), float(spa[2]))
					var sra: Array = sib.get("rot", [0.0, float(sib.get("rot_y", 0.0)), 0.0])
					var sb := Basis.from_euler(Vector3(float(sra[0]), float(sra[1]), float(sra[2]))).orthonormalized()
					_current_placement_plan.append({
						"type": def["id"],
						"pos": spos + sb * loc_p0,
						"rot": (sb * loc_b0).orthonormalized().get_euler(),
						"parent_uid": suid2,
						"attach_kind": "radial",
						"sym_method": p_sm2,
					})
	else:
		# Non-symmetric off-center parent: revolve sym_count around this parent's own axis!
		for i in range(sym_count):
			var a2: float = base_angle + (TAU * float(i) / float(sym_count))
			var loc_p2 := p_axis_off + Vector3(cos(a2) * attach_r, local_y, -sin(a2) * attach_r)
			var loc_b2 := (Basis(Vector3.UP, a2) * Basis(Vector3.BACK, slope_tilt) * held_b).orthonormalized()
			_current_placement_plan.append({
				"type": def["id"],
				"pos": ppos + p_basis * loc_p2,
				"rot": (p_basis * loc_b2).orthonormalized().get_euler(),
				"parent_uid": int(parent_entry["uid"]),
				"attach_kind": "radial",
				"sym_method": "radial",
			})


## Zero-allocation pooled ghost preview: instantiates GLBs once per pickup and updates only transforms on mouse move!
func _spawn_ghosts_from_plan() -> void:
	if _current_placement_plan.is_empty():
		for slot in _ghost_pool:
			if is_instance_valid(slot["holder"]):
				(slot["holder"] as Node3D).visible = false
		return

	var key_parts: PackedStringArray = [placing_part_id]
	for ch in held_subtree:
		key_parts.append(str(ch["type"]))
	var pool_key := "|".join(key_parts)
	if _ghost_pool_key != pool_key:
		_clear_ghost_pool()
		_ghost_pool_key = pool_key

	var gmat := _ghost_valid_mat if _placement_valid else _ghost_invalid_mat
	var need_cnt: int = _current_placement_plan.size()
	var def := PartCatalog.get_part(placing_part_id)

	while _ghost_pool.size() < need_cnt:
		var holder := Node3D.new()
		ghost_root.add_child(holder)
		var r_nd: Node3D = _instantiate_glb(def["model"])
		if r_nd != null:
			_apply_override_recursive(r_nd, gmat)
			holder.add_child(r_nd)
		var ch_nodes: Array[Node3D] = []
		for ch in held_subtree:
			var cdef := PartCatalog.get_part(ch["type"])
			var cg: Node3D = _instantiate_glb(cdef["model"]) if not cdef.is_empty() else null
			if cg != null:
				_apply_override_recursive(cg, gmat)
				holder.add_child(cg)
			ch_nodes.append(cg)
		_ghost_pool.append({"holder": holder, "root": r_nd, "children": ch_nodes})

	if _ghost_pool_mat != gmat:
		_ghost_pool_mat = gmat
		for slot in _ghost_pool:
			if is_instance_valid(slot["holder"]):
				_apply_override_recursive(slot["holder"], gmat)

	var item0: Dictionary = _current_placement_plan[0]
	for i in range(_ghost_pool.size()):
		var slot: Dictionary = _ghost_pool[i]
		var holder: Node3D = slot["holder"]
		if i >= need_cnt:
			holder.visible = false
			continue
		holder.visible = true
		var item: Dictionary = _current_placement_plan[i]
		var r_nd: Node3D = slot["root"]
		if r_nd != null:
			r_nd.position = item["pos"] as Vector3
			r_nd.rotation = item["rot"] as Vector3
		var ch_nodes: Array = slot["children"]
		for ci in range(mini(held_subtree.size(), ch_nodes.size())):
			var cg: Node3D = ch_nodes[ci]
			if cg == null:
				continue
			var ct := _compute_plan_child_transform(item, item0, held_subtree[ci])
			cg.position = ct["pos"] as Vector3
			cg.rotation = ct["rot"] as Vector3


func _commit_current_placement() -> void:
	# Handle 2-step Point-to-Point Compound Connector (EAS-4 Strut / FTX-2 Fuel Duct!)
	if not _current_placement_plan.is_empty() and bool(_current_placement_plan[0].get("compound_anchor", false)):
		_compound_start_active = true
		_compound_start_pos = _current_placement_plan[0]["pos"]
		_compound_start_uid = int(_current_placement_plan[0]["uid"])
		SoundManager.play_sfx("click", -8.0, 1.25)
		_show_toast("Anchor 1 locked! Now Left-Click the target part to complete the %s!" % PartCatalog.get_part(placing_part_id)["name"])
		return
	if not _current_placement_plan.is_empty() and bool(_current_placement_plan[0].get("compound", false)):
		if not _placement_valid:
			_show_toast("Click a second rocket part to complete the connector (or [Esc] to cancel)!")
			return
		_push_undo()
		if not blueprint.has("links"):
			blueprint["links"] = []
		var item_c: Dictionary = _current_placement_plan[0]
		var s0: Vector3 = item_c["start"]
		var e0: Vector3 = item_c["end"]
		var scnt: int = int(item_c.get("sym_count", 1))
		var is_mir_c: bool = bool(item_c.get("is_mirror", false))
		var lsg: int = next_sym_group if scnt > 1 else -1
		if lsg >= 0:
			next_sym_group += 1
		for si in range(scnt):
			var sr: Vector3
			var er: Vector3
			if is_mir_c:
				var sgn: float = 1.0 if si == 0 else -1.0
				sr = Vector3(s0.x * sgn, s0.y, s0.z)
				er = Vector3(e0.x * sgn, e0.y, e0.z)
			else:
				var ang_c: float = TAU * float(si) / float(scnt)
				sr = s0.rotated(Vector3.UP, ang_c)
				er = e0.rotated(Vector3.UP, ang_c)
			var suid: int = _find_nearest_part_uid_to_point(sr, int(item_c.get("start_uid", -1)) if si == 0 else -1)
			var euid: int = _find_nearest_part_uid_to_point(er, int(item_c.get("end_uid", -1)) if si == 0 else -1)
			var s_loc := _world_to_part_local(suid, sr)
			var e_loc := _world_to_part_local(euid, er)
			var luid: int = next_uid
			next_uid += 1
			blueprint["links"].append({
				"uid": luid,
				"kind": item_c["kind"],
				"sym_group": lsg,
				"start_uid": suid,
				"end_uid": euid,
				"start_local": [s_loc.x, s_loc.y, s_loc.z],
				"end_local": [e_loc.x, e_loc.y, e_loc.z],
				"start": [sr.x, sr.y, sr.z],
				"end": [er.x, er.y, er.z],
			})
		SoundManager.play_sfx("stage", -8.0, 1.45)
		_compound_start_active = false
		_rebuild_rocket_3d()
		_refresh_all_ui()
		_show_toast("Connected %dx %s! (Right-click a strut/duct to remove)" % [scnt, PartCatalog.get_part(placing_part_id)["name"]])
		return

	if not _placement_valid or _current_placement_plan.is_empty():
		# True KSP Subassembly Parking: clicking empty hangar air parks a detached subtree semi-transparently!
		if not _current_placement_plan.is_empty():
			var park_item: Dictionary = _current_placement_plan[0]
			_park_held_subassembly(park_item["pos"], park_item["rot"])
			return
		SoundManager.play_sfx("click", -8.0, 0.65)
		_show_toast("Move part onto a glowing GREEN stack node or directly onto a tank hull to snap!")
		return

	var moving: bool = _held_origin.get("kind", "") == "rocket" and not undo_stack.is_empty() and is_same(undo_stack.back(), _held_origin["undo_top"])
	if not moving:
		_push_undo()
	var def := PartCatalog.get_part(placing_part_id)
	var sg: int = next_sym_group if _current_placement_plan.size() > 1 else -1
	if sg >= 0:
		next_sym_group += 1

	var bp_parts: Array = blueprint.get("parts", [])
	var child_sym_groups: Array[int] = []
	for _ci in range(held_subtree.size()):
		if _current_placement_plan.size() > 1:
			child_sym_groups.append(next_sym_group)
			next_sym_group += 1
		else:
			child_sym_groups.append(-1)

	var item0_c: Dictionary = _current_placement_plan[0]
	for item in _current_placement_plan:
		var pvec: Vector3 = item["pos"]
		var rvec: Vector3 = item["rot"]
		var root_new_uid: int = next_uid
		next_uid += 1
		var new_root_entry: Dictionary = {
			"uid": root_new_uid,
			"type": item["type"],
			"pos": [pvec.x, pvec.y, pvec.z],
			"rot": [rvec.x, rvec.y, rvec.z],
			"rot_y": rvec.y,
			"stage": int(_held_root_props.get("stage", item.get("stage", 0))),
			"parent_uid": int(item["parent_uid"]),
			"sym_group": sg,
			"sym_method": str(item.get("sym_method", "mirror" if (mirror_symmetry and sg >= 0) else "radial")),
			"attach_kind": item["attach_kind"],
			"fuel_pct": float(_held_root_props.get("fuel_pct", item.get("fuel_pct", 1.0))),
			"thrust_limit": float(_held_root_props.get("thrust_limit", item.get("thrust_limit", 1.0))),
			"variant": str(_held_root_props.get("variant", item.get("variant", "default"))),
		}
		# Preserve custom fairing settings when moving/cloning a Fairing Base!
		for fk in ["fairing_built", "fairing_height", "fairing_radius", "fairing_taper", "fairing_xray", "shroud_enabled"]:
			if _held_root_props.has(fk):
				new_root_entry[fk] = _held_root_props[fk]
		bp_parts.append(new_root_entry)
		# Commit all attached subtree children with exact mirrored/radial transforms, variants, fuel & staging!
		if not held_subtree.is_empty():
			var local_to_uid: Dictionary = {-1: root_new_uid}
			for ci in range(held_subtree.size()):
				var ch: Dictionary = held_subtree[ci]
				var c_uid: int = next_uid
				next_uid += 1
				local_to_uid[ci] = c_uid
				var ct := _compute_plan_child_transform(item, item0_c, ch)
				var c_pos: Vector3 = ct["pos"]
				var c_rot: Vector3 = ct["rot"]
				var c_parent: int = int(local_to_uid.get(int(ch["local_parent"]), root_new_uid))
				var child_entry: Dictionary = {
					"uid": c_uid,
					"type": ch["type"],
					"pos": [c_pos.x, c_pos.y, c_pos.z],
					"rot": [c_rot.x, c_rot.y, c_rot.z],
					"rot_y": c_rot.y,
					"stage": int(ch.get("stage", 0)),
					"parent_uid": c_parent,
					"sym_group": child_sym_groups[ci],
					"sym_method": str(item.get("sym_method", "radial")),
					"attach_kind": ch.get("attach_kind", "stack"),
					"fuel_pct": float(ch.get("fuel_pct", 1.0)),
					"thrust_limit": float(ch.get("thrust_limit", 1.0)),
					"variant": str(ch.get("variant", "default")),
				}
				for fk2 in ["fairing_built", "fairing_height", "fairing_radius", "fairing_taper", "fairing_xray", "shroud_enabled"]:
					if ch.has(fk2):
						child_entry[fk2] = ch[fk2]
				bp_parts.append(child_entry)

	var placed_cnt: int = _current_placement_plan.size()
	SoundManager.play_sfx("stage", -7.0, 1.28)
	if held_subtree.is_empty() and not _held_root_props.has("stage"):
		_auto_stage_rocket(true)
	_rebuild_rocket_3d()
	_cancel_placing(false)
	_refresh_all_ui()
	_show_toast("Snapped %s%s!" % [def["name"], (" (%dx Symmetry)" % placed_cnt) if sg >= 0 else ""])


func _park_held_subassembly(park_pos: Vector3, park_rot: Vector3) -> void:
	# A detach already has its undo step; anything else needs one before it lands in the hangar
	if _held_origin.get("kind", "") != "rocket":
		_push_undo()
	var pid: int = _next_parked_id
	_next_parked_id += 1
	_add_parked({
		"id": pid,
		"root_type": placing_part_id,
		"root_props": _held_root_props.duplicate(true),
		"pos": park_pos,
		"rot": park_rot,
		"subtree": held_subtree.duplicate(true),
	})
	SoundManager.play_sfx("click", -10.0, 0.90)
	_cancel_placing(false)
	_show_toast("Subassembly parked in hangar! Click it anytime to pick back up and snap onto your rocket.")


func _add_parked(item: Dictionary) -> void:
	var holder := Node3D.new()
	holder.name = "Parked_%d" % int(item["id"])
	holder.position = item["pos"]
	holder.rotation = item["rot"]
	var pdef := PartCatalog.get_part(item["root_type"])
	var rg := _instantiate_glb(pdef["model"])
	if rg != null:
		_apply_override_recursive(rg, _ghost_invalid_mat)
		holder.add_child(rg)
	for ch in item["subtree"]:
		var cdef := PartCatalog.get_part(ch["type"])
		if cdef.is_empty():
			continue
		var cg := _instantiate_glb(cdef["model"])
		if cg != null:
			cg.position = ch["rel_pos"]
			cg.rotation = ch["rel_rot"]
			_apply_override_recursive(cg, _ghost_invalid_mat)
			holder.add_child(cg)
	parked_root.add_child(holder)
	item["node"] = holder
	parked_subtrees.append(item)


func _clear_parked() -> void:
	for pk in parked_subtrees:
		if is_instance_valid(pk.get("node")):
			pk["node"].queue_free()
	parked_subtrees.clear()


func _try_pickup_parked_subassembly(screen_pos: Vector2) -> bool:
	if parked_subtrees.is_empty():
		return false
	var best_idx: int = -1
	var best_px: float = 56.0
	for i in range(parked_subtrees.size()):
		var pk: Dictionary = parked_subtrees[i]
		var wpos: Vector3 = pk["pos"]
		var pkb := Basis.from_euler(pk["rot"] as Vector3).orthonormalized()
		var pts: Array[Vector3] = [wpos]
		for ch in pk.get("subtree", []):
			pts.append(wpos + pkb * (ch["rel_pos"] as Vector3))
		for pt in pts:
			if camera.is_position_behind(pt):
				continue
			var d: float = camera.unproject_position(pt).distance_to(screen_pos)
			if d < best_px:
				best_px = d
				best_idx = i
	if best_idx < 0:
		return false
	_cancel_placing()
	var pk_pick: Dictionary = parked_subtrees[best_idx]
	parked_subtrees.remove_at(best_idx)
	if is_instance_valid(pk_pick["node"]):
		pk_pick["node"].queue_free()
	placing_part_id = pk_pick["root_type"]
	_held_root_props = (pk_pick.get("root_props", {}) as Dictionary).duplicate(true)
	held_subtree.assign((pk_pick["subtree"] as Array).duplicate(true))
	held_rot_offset = pk_pick["rot"]
	_held_origin = {"kind": "parked", "item": pk_pick}
	_rebuild_open_stack_nodes()
	_rebuild_part_grid()
	_update_ghost_from_mouse(screen_pos)
	SoundManager.play_sfx("click", -8.0, 1.15)
	_show_toast("Picked up parked subassembly (%d parts) — Snap onto a green node or hull!" % (1 + held_subtree.size()))
	return true


# ---------------------------------------------------------------------------
# 3D Rocket Assembly, Selection, Duplicate, Detach & PAW Tweakables
# ---------------------------------------------------------------------------

func _rebuild_rocket_3d(force_floor_snap: bool = false) -> void:
	_normalize_rocket_floor_clearance(force_floor_snap)
	_clear_children(rocket_root)
	part_nodes.clear()
	_vab_antenna_rigs.clear()

	var bp_list: Array = blueprint.get("parts", [])
	for entry in bp_list:
		var def := PartCatalog.get_part(entry.get("type", ""))
		if def.is_empty():
			continue
		var uid: int = int(entry["uid"])
		var holder := Node3D.new()
		holder.name = "Part_%d_%s" % [uid, entry["type"]]
		var pa: Array = entry["pos"]
		var epos := Vector3(float(pa[0]), float(pa[1]), float(pa[2]))
		holder.position = epos
		var ry: float = float(entry.get("rot_y", 0.0))
		var ra: Array = entry.get("rot", [0.0, ry, 0.0])
		holder.rotation = Vector3(float(ra[0]), float(ra[1]), float(ra[2]))
		rocket_root.add_child(holder)

		var model := _instantiate_glb(def["model"])
		if model != null:
			holder.add_child(model)
			PartCatalog.apply_part_variant(model, str(entry.get("variant", "default")))
			HullDetail.apply(model)
			HullDetail.dress(model, str(entry["type"]), def)
			var leg_strut := model.find_child("LegStrut", true, false)
			if leg_strut is Node3D:
				leg_strut.rotation_degrees.z = 0.0 if preview_gear_down else 152.0
			var solar_wing := model.find_child("SolarWing", true, false)
			if solar_wing is Node3D:
				solar_wing.scale.x = 1.0 if preview_solar_open else 0.08
			if bool(def.get("is_antenna", false)):
				var a_kind: String = str(def.get("antenna_anim_kind", ""))
				var a_rig := AntennaRig.bind_antenna_rig(model, a_kind)
				if bool(a_rig.get("valid", false)):
					var init_open: bool = bool(entry.get("antenna_preview_open", preview_antennas_open))
					var init_t: float = 1.0 if init_open else 0.0
					AntennaRig.apply_pose(a_rig, init_t, false)
					_vab_antenna_rigs.append({"uid": uid, "rig": a_rig, "t": init_t})

		# Render custom Procedural Payload Fairing Shell if built on this Fairing Base!
		if entry["type"] == "fairing_base" and bool(entry.get("fairing_built", false)):
			var fh: float = float(entry.get("fairing_height", 4.2))
			var fr: float = float(entry.get("fairing_radius", 1.05))
			var ft: float = float(entry.get("fairing_taper", 0.42))
			var fxray: bool = bool(entry.get("fairing_xray", false))
			holder.add_child(PartCatalog.build_fairing_shell(float(def.get("radius", 0.94)), fr, fh, ft, fxray))

		# Automatic KSP2-style 2K PBR Interstage Shroud (engines & heat shields) + Diameter Step Collar!
		if def.get("attach_mode") == "stack":
			var e_hh: float = float(def.get("height", 1.0)) * 0.5
			var bot_node := epos - Vector3(0.0, e_hh, 0.0)
			var below_entry := _find_part_attached_below(uid, bot_node, bp_list)
			if not below_entry.is_empty():
				var bdef := PartCatalog.get_part(str(below_entry.get("type", "")))
				var low_top_r: float = float(bdef.get("top_radius", bdef.get("radius", 0.625)))
				var role_s: String = str(def.get("part_role", ""))
				if (role_s == "liquid_engine" or role_s == "heat_shield") and bool(entry.get("shroud_enabled", true)):
					var top_r: float = float(def.get("top_radius", def.get("radius", 0.625)))
					if role_s == "heat_shield":
						top_r = maxf(top_r, float(def.get("radius", top_r)))
					var sh_h: float = float(def.get("height", 1.0)) * (0.96 if role_s == "heat_shield" else 1.0)
					holder.add_child(PartCatalog.build_interstage_shroud(top_r, low_top_r, sh_h, str(entry.get("variant", "default")), role_s == "heat_shield"))
				elif role_s != "liquid_engine" and role_s != "heat_shield":
					var my_bot_r: float = float(def.get("bottom_radius", def.get("radius", 0.625)))
					if absf(my_bot_r - low_top_r) > 0.06:
						var collar := PartCatalog.build_step_transition_collar(my_bot_r, low_top_r)
						collar.position.y = -e_hh
						holder.add_child(collar)

		# Accurate 3D click & radial surface raycast collider
		var sb := StaticBody3D.new()
		sb.set_meta("part_uid", uid)
		var cs := CollisionShape3D.new()
		var cyl := CylinderShape3D.new()
		cyl.radius = maxf(float(def.get("radius", 0.40)), 0.20)
		cyl.height = maxf(float(def.get("height", 0.60)), 0.26)
		cs.shape = cyl
		if def.get("attach_mode") == "radial":
			cs.position.x = float(def.get("outboard_x", 0.30))
		sb.add_child(cs)
		holder.add_child(sb)

		part_nodes[uid] = holder

	# Render & synchronize all anchor-bound EAS-4 Strut Connectors & FTX-2 External Fuel Ducts!
	_refresh_compound_links_world()

	_update_selection_highlight()
	_rebuild_3d_gizmo()
	_refresh_overlays()


func _world_to_part_local(uid: int, wpos: Vector3) -> Vector3:
	var e := _find_part_entry(uid)
	if e.is_empty():
		return wpos
	var pa: Array = e["pos"]
	var ppos := Vector3(float(pa[0]), float(pa[1]), float(pa[2]))
	var ra: Array = e.get("rot", [0.0, float(e.get("rot_y", 0.0)), 0.0])
	var b := Basis.from_euler(Vector3(float(ra[0]), float(ra[1]), float(ra[2]))).orthonormalized()
	return b.inverse() * (wpos - ppos)


func _part_local_to_world(uid: int, lpos: Vector3) -> Vector3:
	var e := _find_part_entry(uid)
	if e.is_empty():
		return lpos
	var pa: Array = e["pos"]
	var ppos := Vector3(float(pa[0]), float(pa[1]), float(pa[2]))
	var ra: Array = e.get("rot", [0.0, float(e.get("rot_y", 0.0)), 0.0])
	var b := Basis.from_euler(Vector3(float(ra[0]), float(ra[1]), float(ra[2]))).orthonormalized()
	return ppos + b * lpos


func _find_nearest_part_uid_to_point(pt: Vector3, fallback_uid: int = -1) -> int:
	if fallback_uid >= 0 and not _find_part_entry(fallback_uid).is_empty():
		return fallback_uid
	var best_u: int = -1
	var best_d: float = INF
	for e in blueprint.get("parts", []):
		var pa: Array = e["pos"]
		var p := Vector3(float(pa[0]), float(pa[1]), float(pa[2]))
		var d: float = p.distance_to(pt)
		if d < best_d:
			best_d = d
			best_u = int(e["uid"])
	return best_u


func _refresh_compound_links_world() -> void:
	_clear_children(links_root)
	_link_nodes.clear()
	var raw_links: Array = blueprint.get("links", [])
	if raw_links.is_empty():
		return
	var kept_links: Array = []
	for lk in raw_links:
		var suid: int = int(lk.get("start_uid", -1))
		var euid: int = int(lk.get("end_uid", -1))
		# Drop orphan compound links if an anchor part was deleted!
		if suid >= 0 and _find_part_entry(suid).is_empty():
			continue
		if euid >= 0 and _find_part_entry(euid).is_empty():
			continue
		var p0: Vector3
		var p1: Vector3
		if suid >= 0 and lk.has("start_local"):
			var sl: Array = lk["start_local"]
			p0 = _part_local_to_world(suid, Vector3(float(sl[0]), float(sl[1]), float(sl[2])))
			lk["start"] = [p0.x, p0.y, p0.z]
		else:
			var sa: Array = lk.get("start", [0, 0, 0])
			p0 = Vector3(float(sa[0]), float(sa[1]), float(sa[2]))
		if euid >= 0 and lk.has("end_local"):
			var el: Array = lk["end_local"]
			p1 = _part_local_to_world(euid, Vector3(float(el[0]), float(el[1]), float(el[2])))
			lk["end"] = [p1.x, p1.y, p1.z]
		else:
			var ea: Array = lk.get("end", [0, 0, 0])
			p1 = Vector3(float(ea[0]), float(ea[1]), float(ea[2]))
		var mesh_nd := PartCatalog.build_compound_link_mesh(p0, p1, lk.get("kind", "strut") == "fuel")
		links_root.add_child(mesh_nd)
		_link_nodes.append({
			"index": kept_links.size(),
			"node": mesh_nd,
			"p0": p0,
			"p1": p1,
			"sym_group": int(lk.get("sym_group", -1)),
		})
		kept_links.append(lk)
	blueprint["links"] = kept_links


func _raycast_compound_link(screen_pos: Vector2) -> int:
	if camera == null or _link_nodes.is_empty():
		return -1
	var best_idx: int = -1
	var best_px: float = 18.0
	for ln in _link_nodes:
		var p0: Vector3 = ln["p0"]
		var p1: Vector3 = ln["p1"]
		if camera.is_position_behind(p0) and camera.is_position_behind(p1):
			continue
		var s0 := camera.unproject_position(p0)
		var s1 := camera.unproject_position(p1)
		var seg := s1 - s0
		var l2: float = seg.length_squared()
		var t: float = clampf((screen_pos - s0).dot(seg) / maxf(l2, 1.0), 0.0, 1.0)
		var d_px: float = screen_pos.distance_to(s0 + seg * t)
		if d_px < best_px:
			best_px = d_px
			best_idx = int(ln["index"])
	return best_idx


func _delete_compound_link(link_idx: int) -> void:
	var links: Array = blueprint.get("links", [])
	if link_idx < 0 or link_idx >= links.size():
		return
	_push_undo()
	var target_lk: Dictionary = links[link_idx]
	var lsg: int = int(target_lk.get("sym_group", -1))
	var kind_name := "FTX-2 Fuel Duct" if str(target_lk.get("kind", "strut")) == "fuel" else "EAS-4 Strut Connector"
	var kept: Array = []
	var removed_cnt: int = 0
	for i in range(links.size()):
		var lk: Dictionary = links[i]
		if i == link_idx or (lsg >= 0 and int(lk.get("sym_group", -1)) == lsg):
			removed_cnt += 1
		else:
			kept.append(lk)
	blueprint["links"] = kept
	SoundManager.play_sfx("click", -7.0, 0.72)
	_refresh_compound_links_world()
	_refresh_all_ui()
	_show_toast("Removed %dx %s ([Ctrl+Z] to Undo)" % [removed_cnt, kind_name])


func _find_part_attached_below(self_uid: int, bot_node: Vector3, bp_list: Array) -> Dictionary:
	for other in bp_list:
		if int(other.get("uid", -1)) == self_uid:
			continue
		var od := PartCatalog.get_part(other.get("type", ""))
		if od.is_empty() or od.get("attach_mode") != "stack":
			continue
		var opa: Array = other["pos"]
		var opos := Vector3(float(opa[0]), float(opa[1]), float(opa[2]))
		var ohh: float = float(od.get("height", 0.4)) * 0.5
		if absf(opos.x - bot_node.x) < 0.16 and absf(opos.z - bot_node.z) < 0.16:
			if absf((opos.y + ohh) - bot_node.y) < 0.16:
				return other
	return {}


func _normalize_rocket_floor_clearance(force_snap: bool = false) -> void:
	if blueprint.get("parts", []).is_empty():
		return
	var b := _get_rocket_y_bounds()
	# Keep bottom nozzle above the hangar blast pad (y >= 0.14m), while preserving user Shift+LMB vertical elevation!
	var shift_y: float = 0.0
	if force_snap:
		shift_y = 0.14 - b.x
	elif b.x < 0.14:
		shift_y = 0.14 - b.x
	elif b.y > 26.5:
		shift_y = 26.5 - b.y
	if absf(shift_y) > 0.01:
		for e in blueprint.get("parts", []):
			e["pos"][1] = float(e["pos"][1]) + shift_y
		for lk in blueprint.get("links", []):
			if not lk.has("start_uid"):
				lk["start"][1] = float(lk["start"][1]) + shift_y
			if not lk.has("end_uid"):
				lk["end"][1] = float(lk["end"][1]) + shift_y


func _get_rocket_y_bounds() -> Vector2:
	var min_y: float = INF
	var max_y: float = -INF
	for e in blueprint.get("parts", []):
		var def := PartCatalog.get_part(e.get("type", ""))
		if def.is_empty():
			continue
		var py: float = float(e["pos"][1])
		var hh: float = float(def["height"]) * 0.5
		min_y = minf(min_y, py - hh)
		max_y = maxf(max_y, py + hh)
	if min_y > max_y:
		return Vector2(0.5, 3.5)
	return Vector2(min_y, max_y)


func _open_paw_for_part(uid: int, screen_pos: Vector2) -> void:
	var entry := _find_part_entry(uid)
	if entry.is_empty():
		paw_panel.visible = false
		return
	selected_uid = uid
	_update_selection_highlight()
	_rebuild_3d_gizmo()

	var def := PartCatalog.get_part(entry["type"])
	paw_title_lbl.text = "%s  (#%d)" % [def["name"], uid]
	_clear_children(paw_body_box)

	var sg: int = int(entry.get("sym_group", -1))
	var sym_cnt: int = _count_sym_members(sg)
	var fpct: float = clampf(float(entry.get("fuel_pct", 1.0)), 0.0, 1.0)
	var cur_mass: float = float(def["dry_mass"]) + float(def["fuel_mass"]) * fpct
	paw_body_box.add_child(UITheme.make_label("Mass: %.2f t  |  Cost: %d Cr%s" % [
		cur_mass, int(def.get("cost", 0)), ("  |  %dx Sym" % sym_cnt) if sym_cnt > 1 else ""
	], 13, Color(0.76, 0.86, 0.96)))

	# Fuel Fill Tweakable Slider (0% - 100%)
	if float(def.get("fuel_mass", 0.0)) > 0.0:
		var f_lbl := UITheme.make_label("Propellant Fill: %d%% (%.2f t)" % [int(round(fpct * 100.0)), float(def["fuel_mass"]) * fpct], 13, Color(1.0, 0.76, 0.36))
		paw_body_box.add_child(f_lbl)
		var f_sl := HSlider.new()
		f_sl.min_value = 0.0; f_sl.max_value = 100.0; f_sl.step = 5.0
		f_sl.value = fpct * 100.0
		f_sl.value_changed.connect(func(v: float):
			_set_entry_and_sym_prop(uid, "fuel_pct", v / 100.0)
			f_lbl.text = "Propellant Fill: %d%% (%.2f t)" % [int(round(v)), float(def["fuel_mass"]) * (v / 100.0)]
			_refresh_all_ui()
		)
		paw_body_box.add_child(f_sl)

	# Engine Thrust Limiter Slider (5% - 100%)
	if float(def.get("thrust_kn", 0.0)) > 0.0:
		var tlim: float = clampf(float(entry.get("thrust_limit", 1.0)), 0.05, 1.0)
		var t_lbl := UITheme.make_label("Thrust Limiter: %d%% (%.0f kN)" % [int(round(tlim * 100.0)), float(def["thrust_kn"]) * tlim], 13, Color(1.0, 0.56, 0.32))
		paw_body_box.add_child(t_lbl)
		var t_sl := HSlider.new()
		t_sl.min_value = 5.0; t_sl.max_value = 100.0; t_sl.step = 5.0
		t_sl.value = tlim * 100.0
		t_sl.value_changed.connect(func(v: float):
			_set_entry_and_sym_prop(uid, "thrust_limit", v / 100.0)
			t_lbl.text = "Thrust Limiter: %d%% (%.0f kN)" % [int(round(v)), float(def["thrust_kn"]) * (v / 100.0)]
			_refresh_all_ui()
		)
		paw_body_box.add_child(t_sl)

	# Stage selector if stageable
	if def.get("stageable", false):
		var s_row := HBoxContainer.new()
		paw_body_box.add_child(s_row)
		var s_lbl := UITheme.make_label("Firing Stage: %d" % int(entry.get("stage", 0)), 13, Color(0.56, 0.88, 1.0))
		s_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		s_row.add_child(s_lbl)
		var sm_b := Button.new(); sm_b.text = " - "; UITheme.style_button(sm_b)
		sm_b.pressed.connect(func():
			var ns := maxi(0, int(entry.get("stage", 0)) - 1)
			_set_entry_and_sym_prop(uid, "stage", ns)
			s_lbl.text = "Firing Stage: %d" % ns
			_refresh_all_ui()
		)
		s_row.add_child(sm_b)
		var sp_b := Button.new(); sp_b.text = " + "; UITheme.style_button(sp_b)
		sp_b.pressed.connect(func():
			var ns := mini(9, int(entry.get("stage", 0)) + 1)
			_set_entry_and_sym_prop(uid, "stage", ns)
			s_lbl.text = "Firing Stage: %d" % ns
			_refresh_all_ui()
		)
		s_row.add_child(sp_b)

	# KSP-Style Part Variant / Paint Theme Swatches (preserved in Blueprint & Flight!)
	var cur_var: String = str(entry.get("variant", "default"))
	paw_body_box.add_child(UITheme.make_label("Paint Variant Theme:", 13, Color(0.78, 0.88, 0.98)))
	var var_grid := GridContainer.new()
	var_grid.columns = 3
	var_grid.add_theme_constant_override("h_separation", 4)
	var_grid.add_theme_constant_override("v_separation", 4)
	paw_body_box.add_child(var_grid)
	for vt in PartCatalog.VARIANT_THEMES:
		var vid: String = vt["id"]
		var vb := Button.new()
		vb.text = vt["label"]
		vb.add_theme_font_size_override("font_size", 13)
		vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var active_v: bool = (vid == cur_var)
		var sw_c: Color = vt["color"]
		UITheme.style_button(vb,
			sw_c.darkened(0.45) if active_v else Color(0.11, 0.15, 0.21),
			Color(1.0, 0.86, 0.34) if active_v else sw_c.lightened(0.15),
			Color.WHITE, 4, 4, 3)
		vb.pressed.connect(func():
			_push_undo()
			_set_entry_and_sym_prop(uid, "variant", vid)
			_rebuild_rocket_3d()
			_open_paw_for_part(uid, screen_pos)
			_show_toast("Applied '%s' paint variant!" % vt["label"])
		)
		var_grid.add_child(vb)

	# KSP-Style Interstage Shroud Toggle (Liquid Engines & Ablative Heat Shields!)
	var p_role_sh: String = str(def.get("part_role", ""))
	if p_role_sh == "liquid_engine" or p_role_sh == "heat_shield":
		var sh_on: bool = bool(entry.get("shroud_enabled", true))
		var sh_btn := Button.new()
		sh_btn.text = "Interstage Shroud: ON" if sh_on else "Interstage Shroud: OFF"
		sh_btn.tooltip_text = "Toggle automatic aerodynamic interstage connector shroud when stacked above a decoupler"
		sh_btn.add_theme_font_size_override("font_size", 13)
		UITheme.style_button(sh_btn,
			Color(0.14, 0.34, 0.24) if sh_on else Color(0.18, 0.20, 0.26),
			Color(0.36, 0.90, 0.58) if sh_on else Color(0.55, 0.62, 0.72),
			Color.WHITE, 5, 6, 4)
		sh_btn.pressed.connect(func():
			_push_undo()
			_set_entry_and_sym_prop(uid, "shroud_enabled", not sh_on)
			_rebuild_rocket_3d()
			_open_paw_for_part(uid, screen_pos)
			_show_toast("Interstage Shroud %s" % ("Enabled" if not sh_on else "Disabled"))
		)
		paw_body_box.add_child(sh_btn)

	# Procedural Payload Fairing Builder Controls (when Right-Clicking an AE-FF2 Fairing Base!)
	if entry["type"] == "fairing_base":
		var f_built: bool = bool(entry.get("fairing_built", false))
		var f_xray: bool = bool(entry.get("fairing_xray", false))
		var f_h: float = float(entry.get("fairing_height", 4.2))
		var f_r: float = float(entry.get("fairing_radius", 1.05))
		var f_row := HBoxContainer.new()
		f_row.add_theme_constant_override("separation", 4)
		paw_body_box.add_child(f_row)
		var fb_btn := Button.new()
		fb_btn.text = "Hide Fairing" if f_built else "Build Fairing Shell"
		fb_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		UITheme.style_button(fb_btn, Color(0.16, 0.36, 0.56), Color(0.45, 0.85, 1.0))
		fb_btn.pressed.connect(func():
			_push_undo()
			entry["fairing_built"] = not f_built
			_rebuild_rocket_3d()
			_open_paw_for_part(uid, screen_pos)
		)
		f_row.add_child(fb_btn)
		if f_built:
			var fx_btn := Button.new()
			fx_btn.text = "Solid" if f_xray else "X-Ray"
			UITheme.style_button(fx_btn, Color(0.20, 0.28, 0.38), Color(0.55, 0.80, 1.0))
			fx_btn.pressed.connect(func():
				entry["fairing_xray"] = not f_xray
				_rebuild_rocket_3d()
				_open_paw_for_part(uid, screen_pos)
			)
			f_row.add_child(fx_btn)
			var fh_lbl := UITheme.make_label("Fairing Height: %.1f m" % f_h, 11, Color(0.78, 0.90, 1.0))
			paw_body_box.add_child(fh_lbl)
			var fh_sl := HSlider.new(); fh_sl.min_value = 2.0; fh_sl.max_value = 9.0; fh_sl.step = 0.2; fh_sl.value = f_h
			fh_sl.value_changed.connect(func(v: float): entry["fairing_height"] = v; fh_lbl.text = "Fairing Height: %.1f m" % v; _rebuild_rocket_3d())
			paw_body_box.add_child(fh_sl)
			var fr_lbl := UITheme.make_label("Fairing Radius: %.2f m" % f_r, 11, Color(0.78, 0.90, 1.0))
			paw_body_box.add_child(fr_lbl)
			var fr_sl := HSlider.new(); fr_sl.min_value = 0.95; fr_sl.max_value = 2.20; fr_sl.step = 0.05; fr_sl.value = f_r
			fr_sl.value_changed.connect(func(v: float): entry["fairing_radius"] = v; fr_lbl.text = "Fairing Radius: %.2f m" % v; _rebuild_rocket_3d())
			paw_body_box.add_child(fr_sl)

	# Remove from Symmetry (true KSP Symmetry Break!) when part belongs to a >1x symmetry group
	if sym_cnt > 1:
		var brk_b := Button.new()
		brk_b.text = "Remove from %dx Symmetry" % sym_cnt
		brk_b.tooltip_text = "Detach this part and its children from symmetry partners so it can be edited individually"
		brk_b.add_theme_font_size_override("font_size", 13)
		UITheme.style_button(brk_b, Color(0.24, 0.18, 0.10), Color(0.92, 0.66, 0.24), Color(1.0, 0.94, 0.78), 5, 6, 4)
		brk_b.pressed.connect(func():
			_remove_from_symmetry(uid)
			_open_paw_for_part(uid, screen_pos)
		)
		paw_body_box.add_child(brk_b)

	# Save Subtree as Reusable Subassembly Button!
	var sub_b := Button.new()
	sub_b.text = "Save Subtree as Subassembly"
	sub_b.icon = VABIcons.get_icon("tab_subasm", Color(0.86, 0.94, 1.0), 16)
	sub_b.tooltip_text = "Save this part and its attached children as a reusable subassembly"
	sub_b.add_theme_font_size_override("font_size", 13)
	UITheme.style_button(sub_b, Color(0.14, 0.24, 0.34), Color(0.38, 0.72, 0.96))
	sub_b.pressed.connect(func():
		_save_part_subtree_as_subassembly(uid)
		paw_panel.visible = false
	)
	paw_body_box.add_child(sub_b)

	# Deploy preview toggle for Legs / Solar Panels / Folding Antennas (KSP PAW right-click fold/unfold!)
	var role: String = def.get("part_role", "")
	if bool(def.get("is_antenna", false)):
		var r_str: String = AntennaRig.format_range_m(float(def.get("antenna_power_m", 0.0)))
		var a_type: String = "RELAY" if bool(def.get("antenna_relay", false)) else "DIRECT"
		var bq: float = float(def.get("break_q_kpa", 15.0))
		paw_body_box.add_child(UITheme.make_label("CommNet: %s  •  Range %s  •  Max Q %.0f kPa" % [a_type, r_str, bq], 12, Color(0.56, 0.90, 1.0)))
		var ant_open: bool = bool(entry.get("antenna_preview_open", preview_antennas_open))
		var ant_b := Button.new()
		ant_b.text = "Retract Antenna (Fold)" if ant_open else "Extend Antenna (Unfold)"
		ant_b.tooltip_text = "Preview smooth fold / unfold mechanical animation right inside the Hangar (Flight hotkey: [C])"
		UITheme.style_button(ant_b, Color(0.12, 0.30, 0.38), Color(0.32, 0.86, 0.96))
		ant_b.pressed.connect(func():
			var next_open: bool = not bool(entry.get("antenna_preview_open", preview_antennas_open))
			var ant_sg: int = int(entry.get("sym_group", 0))
			for e2 in blueprint.get("parts", []):
				if int(e2["uid"]) == uid or (ant_sg > 0 and int(e2.get("sym_group", 0)) == ant_sg):
					e2["antenna_preview_open"] = next_open
			SoundManager.play_sfx("gear", -8.0, 1.28 if next_open else 0.90)
			_show_toast("%s: %s" % [def["short_name"], "UNFOLDING (Preview)" if next_open else "FOLDING (Preview)"])
			_open_paw_for_part(uid, screen_pos)
		)
		paw_body_box.add_child(ant_b)
	elif role == "landing_leg" or role == "solar_panel":
		var dep_b := Button.new()
		dep_b.text = "Toggle Deploy Preview"
		UITheme.style_button(dep_b, Color(0.14, 0.28, 0.36), Color(0.35, 0.78, 0.92))
		dep_b.pressed.connect(_toggle_deploy_preview)
		paw_body_box.add_child(dep_b)

	# Action buttons: Re-attach (Pick Up), Duplicate, Delete
	var act_h := HBoxContainer.new()
	act_h.add_theme_constant_override("separation", 5)
	paw_body_box.add_child(act_h)

	var grab_b := Button.new(); grab_b.text = "Move [G]"; grab_b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	UITheme.style_button(grab_b, Color(0.15, 0.28, 0.42), Color(0.38, 0.72, 1.0))
	grab_b.pressed.connect(func(): paw_panel.visible = false; _pickup_existing_part(uid, false))
	act_h.add_child(grab_b)

	var dup_b := Button.new(); dup_b.text = "Clone"; dup_b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	UITheme.style_button(dup_b, Color(0.14, 0.34, 0.24), Color(0.36, 0.86, 0.56))
	dup_b.pressed.connect(func(): paw_panel.visible = false; _pickup_existing_part(uid, true))
	act_h.add_child(dup_b)

	var del_b := Button.new(); del_b.text = "Scrap"; del_b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	UITheme.style_button(del_b, Color(0.42, 0.13, 0.14), Color(0.92, 0.32, 0.32))
	del_b.pressed.connect(func(): paw_panel.visible = false; _delete_part_and_children(uid))
	act_h.add_child(del_b)

	var vp_size := get_viewport().get_visible_rect().size
	paw_panel.position = Vector2(
		clampf(screen_pos.x + 16.0, 332.0, vp_size.x - 570.0),
		clampf(screen_pos.y - 20.0, 62.0, vp_size.y - 260.0)
	)
	paw_panel.visible = true


func _pickup_existing_part(uid: int, duplicate_only: bool) -> void:
	_cancel_placing() # put back whatever was already in hand
	var entry := _find_part_entry(uid)
	if entry.is_empty():
		return
	var ptype: String = entry["type"]
	if not duplicate_only and not _can_delete_part(uid):
		_show_toast("That part cannot be picked up.")
		return

	# Collect the ENTIRE attached subtree under this picked part (preserving relative positions, rotations, variants & fuel!)
	var sub_uids := _collect_subtree_uids([uid])
	var rpa: Array = entry["pos"]
	var root_pos := Vector3(float(rpa[0]), float(rpa[1]), float(rpa[2]))
	var r_ry: float = float(entry.get("rot_y", 0.0))
	var rra: Array = entry.get("rot", [0.0, r_ry, 0.0])
	var root_rot := Vector3(float(rra[0]), float(rra[1]), float(rra[2]))
	var inv_basis := Basis.from_euler(root_rot).inverse()

	var uid_to_entry: Dictionary = {}
	for e in blueprint.get("parts", []):
		if sub_uids.has(int(e["uid"])):
			uid_to_entry[int(e["uid"])] = e
	var ordered_children: Array[Dictionary] = []
	var uid_to_local: Dictionary = {uid: -1}
	var bfs_q: Array[int] = [uid]
	while not bfs_q.is_empty():
		var cur_u: int = bfs_q.pop_front()
		for cand_u in uid_to_entry:
			if cand_u == uid or uid_to_local.has(cand_u):
				continue
			var ce: Dictionary = uid_to_entry[cand_u]
			if int(ce.get("parent_uid", -1)) == cur_u:
				var cpa: Array = ce["pos"]
				var cpos := Vector3(float(cpa[0]), float(cpa[1]), float(cpa[2]))
				var cry: float = float(ce.get("rot_y", 0.0))
				var cra: Array = ce.get("rot", [0.0, cry, 0.0])
				var crot := Vector3(float(cra[0]), float(cra[1]), float(cra[2]))
				var local_idx: int = ordered_children.size()
				uid_to_local[cand_u] = local_idx
				var child_d: Dictionary = {
					"type": ce["type"],
					"rel_pos": inv_basis * (cpos - root_pos),
					"rel_rot": (inv_basis * Basis.from_euler(crot)).get_euler(),
					"local_parent": int(uid_to_local.get(cur_u, -1)),
					"stage": int(ce.get("stage", 0)),
					"attach_kind": ce.get("attach_kind", "stack"),
					"fuel_pct": float(ce.get("fuel_pct", 1.0)),
					"thrust_limit": float(ce.get("thrust_limit", 1.0)),
					"variant": str(ce.get("variant", "default")),
				}
				for fk in ["fairing_built", "fairing_height", "fairing_radius", "fairing_taper", "fairing_xray", "shroud_enabled"]:
					if ce.has(fk):
						child_d[fk] = ce[fk]
				ordered_children.append(child_d)
				bfs_q.append(cand_u)

	# Preserve ALL custom properties of the picked/cloned root part itself!
	var saved_root_props: Dictionary = {
		"stage": int(entry.get("stage", 0)),
		"fuel_pct": float(entry.get("fuel_pct", 1.0)),
		"thrust_limit": float(entry.get("thrust_limit", 1.0)),
		"variant": str(entry.get("variant", "default")),
	}
	for fk_r in ["fairing_built", "fairing_height", "fairing_radius", "fairing_taper", "fairing_xray", "shroud_enabled"]:
		if entry.has(fk_r):
			saved_root_props[fk_r] = entry[fk_r]

	var origin: Dictionary = {}
	var picked_attach_kind: String = str(entry.get("attach_kind", "stack"))
	var picked_sym_method: String = str(entry.get("sym_method", "radial"))
	if not duplicate_only:
		# Remember EVERY part AND compound link (struts/fuel ducts) leaving the rocket so Esc restores 100%!
		var sg: int = int(entry.get("sym_group", -1))
		var sym_seeds: Array[int] = [uid]
		if sg >= 0:
			for e in blueprint.get("parts", []):
				if int(e.get("sym_group", -1)) == sg and int(e["uid"]) != uid:
					sym_seeds.append(int(e["uid"]))
		var leaving := _collect_subtree_uids(sym_seeds)
		var removed: Array = []
		for e in blueprint.get("parts", []):
			if leaving.has(int(e["uid"])):
				removed.append((e as Dictionary).duplicate(true))
		var saved_links: Array = (blueprint.get("links", []) as Array).duplicate(true)
		_delete_part_and_children(uid, true)
		origin = {"kind": "rocket", "parts": removed, "links": saved_links, "undo_top": undo_stack.back()}
		# Preserve both symmetry count AND Radial/Mirror mode so re-attaching brings every side back cleanly!
		if sym_seeds.size() > 1:
			mirror_symmetry = (picked_sym_method == "mirror")
			if mirror_symmetry:
				sym_index = 1
			else:
				var mode: int = SYM_MODES.find(sym_seeds.size())
				if mode >= 0:
					sym_index = mode
					_saved_radial_sym_index = mode
			_refresh_all_ui()

	_held_origin = origin
	placing_part_id = ptype
	_held_root_props = saved_root_props
	held_subtree = ordered_children
	# Preserve picked part's custom 3D orientation (subtract radial azimuth if radial so re-attaching doesn't double-spin!)
	if picked_attach_kind == "radial" and Vector2(root_pos.x, root_pos.z).length() > 0.08:
		var az: float = atan2(-root_pos.z, root_pos.x)
		var rel_b := (Basis(Vector3.UP, -az) * Basis.from_euler(root_rot)).orthonormalized()
		held_rot_offset = rel_b.get_euler()
	else:
		held_rot_offset = root_rot
	_rebuild_open_stack_nodes()
	_rebuild_part_grid()
	if current_tab == EditorTab.SUBASM:
		_rebuild_subasm_tab()
	_update_ghost_from_mouse(_last_mouse_pos)
	var tot_cnt: int = 1 + held_subtree.size()
	_show_toast("%s %s (%d part%s) — Snap onto a node/hull, click empty air to Park, or drop on Parts panel to Scrap!" % [
		"Cloned" if duplicate_only else "Picked up", PartCatalog.get_part(ptype).get("name", "Part"),
		tot_cnt, "s" if tot_cnt > 1 else ""
	])


func _remove_from_symmetry(uid: int) -> void:
	var entry := _find_part_entry(uid)
	if entry.is_empty() or int(entry.get("sym_group", -1)) < 0:
		return
	_push_undo()
	var sub := _collect_subtree_uids([uid])
	for e in blueprint.get("parts", []):
		if sub.has(int(e["uid"])):
			e["sym_group"] = -1
			e["sym_method"] = "radial"
	SoundManager.play_sfx("click", -9.0, 1.12)
	_update_selection_highlight()
	_refresh_all_ui()
	_show_toast("Removed %s (%d part%s) from symmetry group." % [
		PartCatalog.get_part(entry["type"]).get("short_name", "Part"), sub.size(), "s" if sub.size() > 1 else ""
	])


func _scrap_held() -> void:
	if _held_origin.get("kind", "") == "parked":
		_push_undo()
	_cancel_placing(false)


func _can_delete_part(uid: int) -> bool:
	return not _find_part_entry(uid).is_empty() # nothing is locked; launching still needs a pod


func _collect_subtree_uids(seed_uids: Array[int]) -> Dictionary:
	var to_remove: Dictionary = {}
	for u in seed_uids:
		to_remove[u] = true
	var changed: bool = true
	while changed:
		changed = false
		for e in blueprint.get("parts", []):
			var eu: int = int(e["uid"])
			var pu: int = int(e.get("parent_uid", -1))
			if not to_remove.has(eu) and pu >= 0 and to_remove.has(pu):
				to_remove[eu] = true
				changed = true
	return to_remove


func _delete_part_and_children(uid: int, silent: bool = false) -> void:
	if not _can_delete_part(uid):
		_show_toast("Nothing to remove there.")
		return
	_push_undo()
	var entry := _find_part_entry(uid)
	var sg: int = int(entry.get("sym_group", -1))
	var seeds: Array[int] = [uid]
	if sg >= 0:
		for e in blueprint.get("parts", []):
			if int(e.get("sym_group", -1)) == sg and not seeds.has(int(e["uid"])):
				seeds.append(int(e["uid"]))
	var rem_set := _collect_subtree_uids(seeds)
	var kept: Array = []
	for e in blueprint.get("parts", []):
		if not rem_set.has(int(e["uid"])):
			kept.append(e)
	blueprint["parts"] = kept
	selected_uid = -1
	paw_panel.visible = false
	if not silent:
		SoundManager.play_sfx("click", -6.0, 0.72)
		_show_toast("Scrapped %d part(s). ([Ctrl+Z] to Undo)" % rem_set.size())
	_rebuild_rocket_3d()
	_refresh_all_ui()


# ---------------------------------------------------------------------------
# Input Handling: Camera, Gizmo Dragging, Hotkeys, Undo/Redo
# ---------------------------------------------------------------------------

func _process(delta: float) -> void:
	if _toast_timer > 0.0:
		_toast_timer -= delta
		if _toast_timer <= 0.0:
			toast_lbl.text = ""
	if toast_lbl != null and toast_lbl.get_parent() is Control:
		(toast_lbl.get_parent() as Control).visible = (toast_lbl.text != "")

	# Keyboard camera orbit (A/D/Left/Right), vertical pan (W/S/Up/Down/PgUp/PgDn), and zoom (+ / -) when not typing & not holding a part!
	if not _is_typing_text() and placing_part_id == "":
		var vpan: float = 0.0
		if Input.is_key_pressed(KEY_W) or Input.is_key_pressed(KEY_UP) or Input.is_key_pressed(KEY_PAGEUP):
			vpan += 1.0
		if Input.is_key_pressed(KEY_S) or Input.is_key_pressed(KEY_DOWN) or Input.is_key_pressed(KEY_PAGEDOWN):
			vpan -= 1.0
		if absf(vpan) > 0.01:
			_cam_target_goal.y = clampf(_cam_target_goal.y + vpan * 9.5 * delta, 0.45, 28.5)

		var horbit: float = 0.0
		if Input.is_key_pressed(KEY_A) or Input.is_key_pressed(KEY_LEFT):
			horbit -= 1.0
		if Input.is_key_pressed(KEY_D) or Input.is_key_pressed(KEY_RIGHT):
			horbit += 1.0
		if absf(horbit) > 0.01:
			_cam_yaw_goal += horbit * 1.65 * delta

		var kzoom: float = 0.0
		if Input.is_key_pressed(KEY_EQUAL) or Input.is_key_pressed(KEY_KP_ADD):
			kzoom -= 1.0
		if Input.is_key_pressed(KEY_MINUS) or Input.is_key_pressed(KEY_KP_SUBTRACT):
			kzoom += 1.0
		if absf(kzoom) > 0.01:
			_cam_dist_goal = clampf(_cam_dist_goal * (1.0 + kzoom * 1.45 * delta), 1.45, 26.0)

	# Smooth critically-damped camera interpolation
	var t_lerp: float = minf(delta * 14.0, 1.0)
	cam_yaw = lerpf(cam_yaw, _cam_yaw_goal, t_lerp)
	cam_pitch = lerpf(cam_pitch, _cam_pitch_goal, t_lerp)
	cam_dist = lerpf(cam_dist, _cam_dist_goal, t_lerp)
	cam_target = cam_target.lerp(_cam_target_goal, t_lerp)
	_apply_camera_immediate()
	_update_gizmo_transform_and_highlight()

	# Smooth live mechanical fold / unfold animation for all antennas in the Hangar!
	for ar in _vab_antenna_rigs:
		var a_uid: int = int(ar["uid"])
		var e_ant := _find_part_entry(a_uid)
		var want_open: bool = bool(e_ant.get("antenna_preview_open", preview_antennas_open)) if not e_ant.is_empty() else preview_antennas_open
		var tgt: float = 1.0 if want_open else 0.0
		var cur_t: float = float(ar["t"])
		if absf(cur_t - tgt) > 0.0005:
			cur_t = move_toward(cur_t, tgt, delta * 0.56)
			ar["t"] = cur_t
			AntennaRig.apply_pose(ar["rig"], cur_t, false)


func _is_typing_text() -> bool:
	return (craft_name_edit != null and craft_name_edit.has_focus()) \
		or (search_edit != null and search_edit.has_focus()) \
		or (subasm_name_edit != null and is_instance_valid(subasm_name_edit) and subasm_name_edit.has_focus())


func _is_over_dock(pos: Vector2) -> bool:
	if left_dock_rect != null and left_dock_rect.get_global_rect().has_point(pos):
		return true
	if right_dock_rect != null and right_dock_rect.get_global_rect().has_point(pos):
		return true
	if bottom_tools_panel != null and bottom_tools_panel.get_global_rect().has_point(pos):
		return true
	if bottom_right_bar != null and bottom_right_bar.get_global_rect().has_point(pos):
		return true
	if summary_popup != null and summary_popup.visible and summary_popup.get_global_rect().has_point(pos):
		return true
	if help_popup != null and help_popup.visible and help_popup.get_global_rect().has_point(pos):
		return true
	if paw_panel != null and paw_panel.visible and paw_panel.get_global_rect().has_point(pos):
		return true
	return pos.y < 48.0


func _unhandled_input(event: InputEvent) -> void:
	if _is_typing_text():
		if event is InputEventKey and event.pressed and event.keycode == KEY_ESCAPE:
			get_viewport().gui_release_focus()
		return

	if event is InputEventKey and event.pressed and not event.echo:
		# Ctrl+Z / Ctrl+Y Undo-Redo & Ctrl+F Search Focus
		if event.ctrl_pressed and event.keycode == KEY_Z:
			if event.shift_pressed:
				_redo()
			else:
				_undo()
			return
		elif event.ctrl_pressed and event.keycode == KEY_Y:
			_redo()
			return
		elif event.ctrl_pressed and event.keycode == KEY_F:
			_focus_parts_search()
			return

		match event.keycode:
			KEY_QUOTELEFT:
				_focus_parts_search()
			KEY_1: _set_build_tool(BuildTool.PLACE)
			KEY_2: _set_build_tool(BuildTool.MOVE)
			KEY_3: _set_build_tool(BuildTool.ROTATE)
			KEY_4: _set_build_tool(BuildTool.REROOT)
			KEY_X:
				if event.shift_pressed:
					_cycle_symmetry(-1)
				else:
					_cycle_symmetry(1)
			KEY_C:
				_toggle_angle_snap()
			KEY_F:
				# Exact KSP Editor_coordSystem [F]: toggles Local/Absolute coordinates in Offset/Rotate mode!
				# In Place/Re-Root mode, focuses camera on selected/hovered part (or frames full rocket).
				if current_tool == BuildTool.MOVE or current_tool == BuildTool.ROTATE:
					_toggle_gizmo_coord_space()
				else:
					var focus_u: int = selected_uid if selected_uid >= 0 else _hovered_uid
					if focus_u >= 0:
						var fe := _find_part_entry(focus_u)
						if not fe.is_empty():
							_cam_target_goal = Vector3(float(fe["pos"][0]), float(fe["pos"][1]), float(fe["pos"][2]))
							_cam_dist_goal = 3.8
					else:
						_frame_rocket(false)
			KEY_Q:
				_rotate_held_or_selected(Vector3(0, deg_to_rad(-5.0 if event.shift_pressed else -90.0), 0))
			KEY_E:
				_rotate_held_or_selected(Vector3(0, deg_to_rad(5.0 if event.shift_pressed else 90.0), 0))
			KEY_W:
				if placing_part_id != "" or (selected_uid >= 0 and current_tool == BuildTool.ROTATE):
					_rotate_held_or_selected(Vector3(deg_to_rad(-5.0 if event.shift_pressed else -90.0), 0, 0))
			KEY_S:
				if placing_part_id != "" or (selected_uid >= 0 and current_tool == BuildTool.ROTATE):
					_rotate_held_or_selected(Vector3(deg_to_rad(5.0 if event.shift_pressed else 90.0), 0, 0))
			KEY_A:
				if placing_part_id != "" or (selected_uid >= 0 and current_tool == BuildTool.ROTATE):
					_rotate_held_or_selected(Vector3(0, 0, deg_to_rad(-5.0 if event.shift_pressed else -90.0)))
			KEY_D:
				if placing_part_id != "" or (selected_uid >= 0 and current_tool == BuildTool.ROTATE):
					_rotate_held_or_selected(Vector3(0, 0, deg_to_rad(5.0 if event.shift_pressed else 90.0)))
			KEY_R:
				SoundManager.play_sfx("click", -10.0)
				mirror_symmetry = not mirror_symmetry
				if mirror_symmetry:
					_saved_radial_sym_index = sym_index
					sym_index = 1 if SYM_MODES[sym_index] > 1 else 0
				else:
					sym_index = _saved_radial_sym_index
				_refresh_all_ui()
				if placing_part_id != "":
					_update_ghost_from_mouse(_last_mouse_pos)
				_show_toast("Symmetry Mode: %s" % ("Mirror (Bilateral)" if mirror_symmetry else "Radial (VAB)"))
			KEY_HOME:
				var by_top := _get_rocket_y_bounds()
				_cam_target_goal.y = clampf(by_top.y, 1.2, 28.5)
			KEY_END:
				var by_bot := _get_rocket_y_bounds()
				_cam_target_goal.y = clampf(by_bot.x + 1.2, 0.8, 24.0)
			KEY_SPACE:
				if placing_part_id != "":
					held_rot_offset = Vector3.ZERO
					_update_ghost_from_mouse(_last_mouse_pos)
					_show_toast("Reset held part rotation.")
				elif selected_uid >= 0 and current_tool == BuildTool.ROTATE:
					_reset_selected_part_rotation(selected_uid)
			KEY_G:
				if selected_uid >= 0 and placing_part_id == "":
					_pickup_existing_part(selected_uid, false)
			KEY_DELETE, KEY_BACKSPACE:
				if placing_part_id != "":
					_scrap_held()
				elif selected_uid >= 0:
					_delete_part_and_children(selected_uid)
			KEY_ESCAPE:
				if placing_part_id != "":
					_cancel_placing()
				else:
					selected_uid = -1
					paw_panel.visible = false
					_update_selection_highlight()
					_rebuild_3d_gizmo()

	elif event is InputEventMouseButton:
		_last_mouse_pos = event.position
		if event.button_index == MOUSE_BUTTON_WHEEL_UP and event.pressed and not _is_over_dock(event.position):
			if event.shift_pressed:
				_cam_target_goal.y = clampf(_cam_target_goal.y + 1.4, 0.6, 28.5)
			else:
				_cam_dist_goal = clampf(_cam_dist_goal * 0.89, 1.45, 26.0)
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN and event.pressed and not _is_over_dock(event.position):
			if event.shift_pressed:
				_cam_target_goal.y = clampf(_cam_target_goal.y - 1.4, 0.6, 28.5)
			else:
				_cam_dist_goal = clampf(_cam_dist_goal * 1.12, 1.45, 26.0)

		elif event.button_index == MOUSE_BUTTON_RIGHT:
			if event.pressed:
				_rmb_down = true
				_rmb_dragged = false
				_rmb_down_pos = event.position
			else:
				_rmb_down = false
				# Quick Right-Click (without orbit drag!) cancels held part, removes strut/duct, OR opens KSP Part Action Window!
				if not _rmb_dragged and not _is_over_dock(event.position):
					if placing_part_id != "":
						_cancel_placing()
					else:
						var hit_uid := _raycast_part_uid(event.position)
						if hit_uid >= 0:
							SoundManager.play_sfx("click", -9.0)
							_open_paw_for_part(hit_uid, event.position)
						else:
							var hit_link := _raycast_compound_link(event.position)
							if hit_link >= 0:
								_delete_compound_link(hit_link)
							else:
								paw_panel.visible = false

		elif event.button_index == MOUSE_BUTTON_MIDDLE:
			if event.pressed:
				_mmb_down = true
				_mmb_dragged = false
				_mmb_down_pos = event.position
			else:
				_mmb_down = false
				# Quick MMB click on a part focuses the VAB camera straight onto that part (classic KSP VABCamera)!
				if not _mmb_dragged and not _is_over_dock(event.position):
					var m_uid := _raycast_part_uid(event.position)
					if m_uid >= 0:
						var m_e := _find_part_entry(m_uid)
						if not m_e.is_empty():
							_cam_target_goal = Vector3(float(m_e["pos"][0]), float(m_e["pos"][1]), float(m_e["pos"][2]))
							_cam_dist_goal = clampf(_cam_dist_goal, 2.4, 8.5)
							SoundManager.play_sfx("click", -12.0)
					else:
						_frame_rocket(false)

		elif event.button_index == MOUSE_BUTTON_LEFT:
			if event.pressed:
				if _is_over_dock(event.position):
					# Dropping a held part onto left toolbox scraps it (or saves subassembly if Subasm tab is open!)
					if placing_part_id != "" and left_dock_rect.get_global_rect().has_point(event.position):
						if current_tab == EditorTab.SUBASM:
							_save_held_as_subassembly()
						else:
							_scrap_held()
					return

				if placing_part_id != "":
					_commit_current_placement()
					return

				# Check Unobstructed Analytical 3D Gizmo Handle first when in MOVE or ROTATE mode!
				if selected_uid >= 0 and (current_tool == BuildTool.MOVE or current_tool == BuildTool.ROTATE):
					var g_axis := _raycast_gizmo_axis(event.position)
					if g_axis >= 0:
						_begin_gizmo_drag(g_axis, event.position)
						return

				# Check if clicking a Parked Subassembly in empty hangar air first!
				if _try_pickup_parked_subassembly(event.position):
					return

				# Pick a part on the rocket (True KSP Ergonomics!)
				var uid := _raycast_part_uid(event.position)
				if uid >= 0:
					SoundManager.play_sfx("click", -9.0)
					# In Action Groups tab: clicking any part toggles it in/out of the active Custom Action Group!
					if current_tab == EditorTab.ACTIONS and active_action_group.begins_with("custom_"):
						_toggle_part_in_action_group(uid, active_action_group)
						return
					if event.alt_pressed:
						# KSP Alt+Click Subtree Duplicate!
						_pickup_existing_part(uid, true)
						return
					if event.shift_pressed and current_tool == BuildTool.PLACE:
						# True KSP Shift+Click Whole-Vessel Drag!
						_begin_vessel_drag(event.position)
						return
					if current_tool == BuildTool.REROOT:
						_reroot_vessel(uid)
						return
					if current_tool == BuildTool.PLACE:
						var fe_p := _find_part_entry(uid)
						if not fe_p.is_empty() and int(fe_p.get("parent_uid", -1)) >= 0:
							# True KSP Place Mode: Left-Click any non-root part picks it up immediately!
							_pickup_existing_part(uid, false)
							return
						elif not fe_p.is_empty():
							# Clicking Root Part in Place Mode lets you drag the whole vessel smoothly!
							selected_uid = uid
							_update_selection_highlight()
							_begin_vessel_drag(event.position)
							return
					selected_uid = uid
					paw_panel.visible = false
					_update_selection_highlight()
					_rebuild_3d_gizmo()
				else:
					selected_uid = -1
					paw_panel.visible = false
					_update_selection_highlight()
					_rebuild_3d_gizmo()
			else:
				if _dragging_gizmo_axis >= 0:
					_end_gizmo_drag()
				if _dragging_vessel:
					_end_vessel_drag()

	elif event is InputEventMouseMotion:
		_last_mouse_pos = event.position
		if _rmb_down:
			if event.position.distance_to(_rmb_down_pos) > 4.0:
				_rmb_dragged = true
			if event.shift_pressed:
				_cam_target_goal.y = clampf(_cam_target_goal.y + event.relative.y * 0.024, 0.45, 28.5)
			else:
				_cam_yaw_goal -= event.relative.x * 0.0075
				_cam_pitch_goal = clampf(_cam_pitch_goal - event.relative.y * 0.0075, -1.20, 0.72)
		elif _mmb_down:
			if event.position.distance_to(_mmb_down_pos) > 4.0:
				_mmb_dragged = true
			var right_v := camera.global_transform.basis.x
			var pan_scale: float = clampf(cam_dist * 0.0018, 0.006, 0.045)
			_cam_target_goal.y = clampf(_cam_target_goal.y + event.relative.y * pan_scale, 0.45, 28.5)
			var xz_shift := Vector3(-right_v.x * event.relative.x * pan_scale, 0.0, -right_v.z * event.relative.x * pan_scale)
			_cam_target_goal.x = clampf(_cam_target_goal.x + xz_shift.x, -7.5, 7.5)
			_cam_target_goal.z = clampf(_cam_target_goal.z + xz_shift.z, -7.5, 7.5)
		elif _dragging_vessel:
			_apply_vessel_drag(event.position)
		elif _dragging_gizmo_axis >= 0 and selected_uid >= 0:
			_apply_gizmo_drag(event.position, event.relative)
		elif placing_part_id != "":
			_update_ghost_from_mouse(event.position)
		else:
			# Real-time KSP part & gizmo handle hover highlight!
			var over_ui := _is_over_dock(event.position)
			var new_g_ax: int = -1
			if not over_ui and selected_uid >= 0 and (current_tool == BuildTool.MOVE or current_tool == BuildTool.ROTATE):
				new_g_ax = _raycast_gizmo_axis(event.position)
			if new_g_ax != _hovered_gizmo_axis:
				_hovered_gizmo_axis = new_g_ax
				_update_gizmo_transform_and_highlight()
			var new_hov: int = -1 if (over_ui or new_g_ax >= 0) else _raycast_part_uid(event.position)
			if new_hov != _hovered_uid:
				_hovered_uid = new_hov
				_update_selection_highlight()


func _focus_parts_search() -> void:
	if current_tab != EditorTab.PARTS:
		_set_editor_tab(EditorTab.PARTS)
	if left_panel_collapsed:
		_set_left_panel_collapsed(false)
	if search_edit != null:
		search_edit.grab_focus()
		search_edit.select_all()


func _toggle_gizmo_coord_space() -> void:
	gizmo_local = not gizmo_local
	SoundManager.play_sfx("click", -10.0, 1.15 if gizmo_local else 0.92)
	_refresh_coord_button()
	_update_gizmo_transform_and_highlight()
	_show_toast("Gizmo Coordinates: %s [F]" % ("Local (Part Space)" if gizmo_local else "Absolute (World Space)"))


func _refresh_coord_button() -> void:
	if coord_btn == null:
		return
	coord_btn.icon = VABIcons.get_icon("coord_local" if gizmo_local else "coord_abs", Color(0.95, 0.98, 1.0), 19)
	coord_btn.tooltip_text = "Gizmo Coordinates: %s [F]" % ("Local (Part)" if gizmo_local else "Absolute (World)")
	UITheme.style_button(coord_btn,
		Color(0.26, 0.20, 0.08) if gizmo_local else Color(0.11, 0.16, 0.23),
		Color(0.98, 0.78, 0.28) if gizmo_local else Color(0.28, 0.40, 0.56),
		Color.WHITE, 19, 4, 4)


func _begin_vessel_drag(screen_pos: Vector2) -> void:
	if blueprint.get("parts", []).is_empty():
		return
	_push_undo()
	_dragging_vessel = true
	_vessel_drag_start_mouse = screen_pos
	_vessel_drag_orig_positions.clear()
	for e in blueprint.get("parts", []):
		var pa: Array = e["pos"]
		_vessel_drag_orig_positions[int(e["uid"])] = Vector3(float(pa[0]), float(pa[1]), float(pa[2]))
	_show_toast("Dragging entire vessel vertically — release mouse to place.")


func _apply_vessel_drag(screen_pos: Vector2) -> void:
	var dy_px: float = _vessel_drag_start_mouse.y - screen_pos.y
	var dy_m: float = dy_px * clampf(cam_dist * 0.0022, 0.008, 0.05)
	if angle_snap and not Input.is_key_pressed(KEY_SHIFT):
		dy_m = snappedf(dy_m, 0.10)
	var min_orig_y: float = INF
	for e in blueprint.get("parts", []):
		var u: int = int(e["uid"])
		var def := PartCatalog.get_part(e.get("type", ""))
		if _vessel_drag_orig_positions.has(u) and not def.is_empty():
			min_orig_y = minf(min_orig_y, (_vessel_drag_orig_positions[u] as Vector3).y - float(def["height"]) * 0.5)
	dy_m = clampf(dy_m, 0.14 - min_orig_y, 26.0 - min_orig_y)
	for e in blueprint.get("parts", []):
		var u: int = int(e["uid"])
		if _vessel_drag_orig_positions.has(u):
			var p0: Vector3 = _vessel_drag_orig_positions[u]
			e["pos"] = [p0.x, p0.y + dy_m, p0.z]
	_sync_part_transforms_live()


func _end_vessel_drag() -> void:
	_dragging_vessel = false
	_vessel_drag_orig_positions.clear()
	_refresh_compound_links_world()
	_refresh_all_ui()


func _closest_t_on_axis(origin: Vector3, axis_dir: Vector3, screen_pos: Vector2) -> float:
	var ro := camera.project_ray_origin(screen_pos)
	var rd := camera.project_ray_normal(screen_pos)
	var w0: Vector3 = origin - ro
	var b_dot: float = axis_dir.dot(rd)
	var denom: float = 1.0 - b_dot * b_dot
	if absf(denom) < 1e-4:
		return 0.0
	return (b_dot * rd.dot(w0) - axis_dir.dot(w0)) / denom


func _begin_gizmo_drag(g_axis: int, screen_pos: Vector2) -> void:
	var entry := _find_part_entry(selected_uid)
	if entry.is_empty():
		return
	_push_undo()
	_dragging_gizmo_axis = g_axis
	_gizmo_drag_start_mouse = screen_pos
	var pa: Array = entry["pos"]
	_gizmo_drag_origin = Vector3(float(pa[0]), float(pa[1]), float(pa[2]))
	var gbasis := _get_gizmo_basis(entry)
	_gizmo_drag_axis_world = gbasis[g_axis].normalized()
	_gizmo_drag_start_t = _closest_t_on_axis(_gizmo_drag_origin, _gizmo_drag_axis_world, screen_pos)
	var c2d := camera.unproject_position(_gizmo_drag_origin)
	_gizmo_drag_start_ang = atan2(screen_pos.y - c2d.y, screen_pos.x - c2d.x)
	_gizmo_drag_prev_screen_ang = _gizmo_drag_start_ang
	_gizmo_drag_accum_ang = 0.0

	# Snapshot exact initial transforms of selected part, symmetry partners, and EVERY attached child subtree!
	_gizmo_drag_snapshot.clear()
	var sg: int = int(entry.get("sym_group", -1))
	var base_yaw: float = float(entry.get("rot_y", 0.0))
	var base_sym_method: String = str(entry.get("sym_method", "radial"))
	var seeds: Array[int] = [selected_uid]
	if sg >= 0:
		for e in blueprint.get("parts", []):
			if int(e.get("sym_group", -1)) == sg and not seeds.has(int(e["uid"])):
				seeds.append(int(e["uid"]))
	for s_idx in range(seeds.size()):
		var s_uid: int = seeds[s_idx]
		var se := _find_part_entry(s_uid)
		var spa: Array = se["pos"]
		var pivot := Vector3(float(spa[0]), float(spa[1]), float(spa[2]))
		var syaw: float = float(se.get("rot_y", 0.0))
		var is_mirror_partner: bool = (base_sym_method == "mirror" and s_idx > 0)
		var sub := _collect_subtree_uids([s_uid])
		var items: Array[Dictionary] = []
		for e in blueprint.get("parts", []):
			var eu: int = int(e["uid"])
			if sub.has(eu):
				var epa: Array = e["pos"]
				var ery: float = float(e.get("rot_y", 0.0))
				var era: Array = e.get("rot", [0.0, ery, 0.0])
				items.append({
					"uid": eu,
					"pos": Vector3(float(epa[0]), float(epa[1]), float(epa[2])),
					"basis": Basis.from_euler(Vector3(float(era[0]), float(era[1]), float(era[2]))).orthonormalized(),
				})
		_gizmo_drag_snapshot.append({
			"seed_uid": s_uid,
			"pivot": pivot,
			"yaw_diff": syaw - base_yaw,
			"is_mirror": is_mirror_partner,
			"items": items,
		})
	_update_gizmo_transform_and_highlight()


func _apply_gizmo_drag(mouse_pos: Vector2, _rel: Vector2) -> void:
	if _gizmo_drag_snapshot.is_empty():
		return
	var shift_fine: bool = Input.is_key_pressed(KEY_SHIFT)
	var axis_names: Array[String] = ["X", "Y", "Z"]
	var coord_tag := "Local" if gizmo_local else "Abs"

	if current_tool == BuildTool.MOVE:
		var t_now: float = _closest_t_on_axis(_gizmo_drag_origin, _gizmo_drag_axis_world, mouse_pos)
		var raw_d: float = t_now - _gizmo_drag_start_t
		var step_m: float = 0.02 if shift_fine else (0.10 if angle_snap else 0.01)
		var max_m: float = 5.0 if shift_fine else 1.80
		var snapped_d: float = clampf(snappedf(raw_d, step_m), -max_m, max_m)
		var dvec := _gizmo_drag_axis_world * snapped_d

		for grp in _gizmo_drag_snapshot:
			var local_d: Vector3
			if bool(grp["is_mirror"]):
				local_d = Vector3(-dvec.x, dvec.y, dvec.z)
			else:
				local_d = dvec.rotated(Vector3.UP, float(grp["yaw_diff"]))
			for it in grp["items"]:
				var e := _find_part_entry(int(it["uid"]))
				if not e.is_empty():
					var np: Vector3 = (it["pos"] as Vector3) + local_d
					e["pos"] = [np.x, np.y, np.z]

		_sync_part_transforms_live()
		_show_toast("Offset %s (%s): %+.2f m  [Shift: Fine / Unlock, F: Local/Abs]" % [axis_names[_dragging_gizmo_axis], coord_tag, snapped_d])

	elif current_tool == BuildTool.ROTATE:
		var c2d := camera.unproject_position(_gizmo_drag_origin)
		var cur_ang: float = atan2(mouse_pos.y - c2d.y, mouse_pos.x - c2d.x)
		var step_delta: float = wrapf(cur_ang - _gizmo_drag_prev_screen_ang, -PI, PI)
		_gizmo_drag_prev_screen_ang = cur_ang
		var cam_fwd := -camera.global_transform.basis.z
		var winding: float = 1.0 if _gizmo_drag_axis_world.dot(cam_fwd) >= 0.0 else -1.0
		_gizmo_drag_accum_ang += step_delta * winding

		var tick_deg: float = 5.0 if shift_fine else (15.0 if angle_snap else 1.0)
		var snapped_deg: float = snappedf(rad_to_deg(_gizmo_drag_accum_ang), tick_deg)
		var snapped_rad: float = deg_to_rad(snapped_deg)

		for grp in _gizmo_drag_snapshot:
			var pivot: Vector3 = grp["pivot"]
			var s_axis: Vector3
			var s_rad: float = snapped_rad
			if bool(grp["is_mirror"]):
				s_axis = Vector3(_gizmo_drag_axis_world.x, -_gizmo_drag_axis_world.y, -_gizmo_drag_axis_world.z)
				if s_axis.length() < 1e-4:
					s_axis = _gizmo_drag_axis_world
				s_axis = s_axis.normalized()
			else:
				s_axis = _gizmo_drag_axis_world.rotated(Vector3.UP, float(grp["yaw_diff"])).normalized()
			var rot_b := Basis(s_axis, s_rad)
			for it in grp["items"]:
				var e := _find_part_entry(int(it["uid"]))
				if not e.is_empty():
					var np: Vector3 = pivot + rot_b * ((it["pos"] as Vector3) - pivot)
					var nb: Basis = (rot_b * (it["basis"] as Basis)).orthonormalized()
					var ne: Vector3 = nb.get_euler()
					e["pos"] = [np.x, np.y, np.z]
					e["rot"] = [ne.x, ne.y, ne.z]
					e["rot_y"] = ne.y

		_sync_part_transforms_live()
		_show_toast("Rotate %s (%s): %+.0f deg  [Shift: 5 deg, Space: Reset, F: Local/Abs]" % [axis_names[_dragging_gizmo_axis], coord_tag, snapped_deg])


func _end_gizmo_drag() -> void:
	_dragging_gizmo_axis = -1
	_gizmo_drag_snapshot.clear()
	_rebuild_rocket_3d()
	_refresh_all_ui()


## Zero-stutter 60 FPS live sync of all existing 3D part nodes, gizmos, overlays & compound links during drag!
func _sync_part_transforms_live() -> void:
	for e in blueprint.get("parts", []):
		var u: int = int(e["uid"])
		if part_nodes.has(u) and is_instance_valid(part_nodes[u]):
			var nd: Node3D = part_nodes[u]
			var pa: Array = e["pos"]
			nd.position = Vector3(float(pa[0]), float(pa[1]), float(pa[2]))
			var ra: Array = e.get("rot", [0.0, float(e.get("rot_y", 0.0)), 0.0])
			nd.rotation = Vector3(float(ra[0]), float(ra[1]), float(ra[2]))
	_refresh_compound_links_world()
	_update_gizmo_transform_and_highlight()
	_refresh_overlays()


func _translate_part_with_symmetry_and_children(uid: int, dvec: Vector3) -> void:
	var entry := _find_part_entry(uid)
	if entry.is_empty():
		return
	var sg: int = int(entry.get("sym_group", -1))
	var base_yaw: float = float(entry.get("rot_y", 0.0))
	var sym_m: String = str(entry.get("sym_method", "radial"))
	var seeds: Array[int] = [uid]
	if sg >= 0:
		for e in blueprint.get("parts", []):
			if int(e.get("sym_group", -1)) == sg and not seeds.has(int(e["uid"])):
				seeds.append(int(e["uid"]))

	for s_idx in range(seeds.size()):
		var s_uid: int = seeds[s_idx]
		var se := _find_part_entry(s_uid)
		var syaw: float = float(se.get("rot_y", 0.0))
		var local_d := Vector3(-dvec.x, dvec.y, dvec.z) if (sym_m == "mirror" and s_idx > 0) else dvec.rotated(Vector3.UP, syaw - base_yaw)
		var sub := _collect_subtree_uids([s_uid])
		for e in blueprint.get("parts", []):
			if sub.has(int(e["uid"])):
				e["pos"][0] = float(e["pos"][0]) + local_d.x
				e["pos"][1] = float(e["pos"][1]) + local_d.y
				e["pos"][2] = float(e["pos"][2]) + local_d.z


func _rotate_held_or_selected(rdelta: Vector3) -> void:
	SoundManager.play_sfx("click", -11.0)
	if placing_part_id != "":
		# Gimbal-lock-free 3D Basis rotation composition (world-aligned W/S/A/D/Q/E like KSP!)
		var cur_b := Basis.from_euler(held_rot_offset).orthonormalized()
		var step_b := Basis.from_euler(rdelta).orthonormalized()
		held_rot_offset = (step_b * cur_b).orthonormalized().get_euler()
		_update_ghost_from_mouse(_last_mouse_pos)
	elif selected_uid >= 0:
		_push_undo()
		_rotate_part_with_symmetry(selected_uid, rdelta)
		_rebuild_rocket_3d()
		_refresh_all_ui()


func _rotate_part_with_symmetry(uid: int, rdelta: Vector3) -> void:
	var entry := _find_part_entry(uid)
	if entry.is_empty():
		return
	var sg: int = int(entry.get("sym_group", -1))
	var base_yaw: float = float(entry.get("rot_y", 0.0))
	var sym_m: String = str(entry.get("sym_method", "radial"))
	var seeds: Array[int] = [uid]
	if sg >= 0:
		for e in blueprint.get("parts", []):
			if int(e.get("sym_group", -1)) == sg and not seeds.has(int(e["uid"])):
				seeds.append(int(e["uid"]))
	var rot_base := Basis.from_euler(rdelta).orthonormalized()
	for s_idx in range(seeds.size()):
		var s_uid: int = seeds[s_idx]
		var se := _find_part_entry(s_uid)
		var spa: Array = se["pos"]
		var pivot := Vector3(float(spa[0]), float(spa[1]), float(spa[2]))
		var syaw: float = float(se.get("rot_y", 0.0))
		var rot_s: Basis
		if sym_m == "mirror" and s_idx > 0:
			rot_s = Basis.from_euler(Vector3(rdelta.x, -rdelta.y, -rdelta.z)).orthonormalized()
		else:
			var yaw_b := Basis(Vector3.UP, syaw - base_yaw)
			rot_s = (yaw_b * rot_base * yaw_b.inverse()).orthonormalized()
		var sub := _collect_subtree_uids([s_uid])
		for e in blueprint.get("parts", []):
			if sub.has(int(e["uid"])):
				var epa: Array = e["pos"]
				var ep := Vector3(float(epa[0]), float(epa[1]), float(epa[2]))
				var era: Array = e.get("rot", [0.0, float(e.get("rot_y", 0.0)), 0.0])
				var eb := Basis.from_euler(Vector3(float(era[0]), float(era[1]), float(era[2]))).orthonormalized()
				var np := pivot + rot_s * (ep - pivot)
				var ne := (rot_s * eb).orthonormalized().get_euler()
				e["pos"] = [np.x, np.y, np.z]
				e["rot"] = [ne.x, ne.y, ne.z]
				e["rot_y"] = ne.y


func _reset_selected_part_rotation(uid: int) -> void:
	var entry := _find_part_entry(uid)
	if entry.is_empty():
		return
	_push_undo()
	var sg: int = int(entry.get("sym_group", -1))
	var seeds: Array[int] = [uid]
	if sg >= 0:
		for e in blueprint.get("parts", []):
			if int(e.get("sym_group", -1)) == sg and not seeds.has(int(e["uid"])):
				seeds.append(int(e["uid"]))
	for s_uid in seeds:
		var se := _find_part_entry(s_uid)
		var spa: Array = se["pos"]
		var pivot := Vector3(float(spa[0]), float(spa[1]), float(spa[2]))
		var era: Array = se.get("rot", [0.0, float(se.get("rot_y", 0.0)), 0.0])
		var cur_b := Basis.from_euler(Vector3(float(era[0]), float(era[1]), float(era[2]))).orthonormalized()
		var target_yaw: float = atan2(-pivot.z, pivot.x) if Vector2(pivot.x, pivot.z).length() > 0.08 else 0.0
		var target_b := Basis(Vector3.UP, target_yaw)
		var delta_b := (target_b * cur_b.inverse()).orthonormalized()
		var sub := _collect_subtree_uids([s_uid])
		for e in blueprint.get("parts", []):
			if sub.has(int(e["uid"])):
				var epa: Array = e["pos"]
				var ep := Vector3(float(epa[0]), float(epa[1]), float(epa[2]))
				var cra: Array = e.get("rot", [0.0, float(e.get("rot_y", 0.0)), 0.0])
				var cb := Basis.from_euler(Vector3(float(cra[0]), float(cra[1]), float(cra[2]))).orthonormalized()
				var np := pivot + delta_b * (ep - pivot)
				var ne := (delta_b * cb).orthonormalized().get_euler()
				e["pos"] = [np.x, np.y, np.z]
				e["rot"] = [ne.x, ne.y, ne.z]
				e["rot_y"] = ne.y
	SoundManager.play_sfx("click", -9.0, 1.15)
	_rebuild_rocket_3d()
	_refresh_all_ui()
	_show_toast("Reset selected part rotation [Space].")


# ---------------------------------------------------------------------------
# UI Refresh: Vessel Stats, Staging Stack, Overlays, Undo/Redo
# ---------------------------------------------------------------------------

func _refresh_all_ui() -> void:
	_sync_blueprint_crew()
	var env_name: String = ENV_NAMES[ref_env_index]
	var stats := PartCatalog.analyze_blueprint(blueprint, env_name)

	cost_lbl.text = "Funds: %s" % _fmt_thousands(int(stats["cost"]))
	env_btn.text = env_name

	stats_dv_val.text = "%s m/s" % _fmt_thousands(int(round(float(stats["total_dv"]))))
	stats_dv_val.add_theme_color_override("font_color", Color(0.46, 0.96, 0.54))

	stats_mass_val.text = "%.1f t" % float(stats["wet_mass"])

	var twr: float = float(stats["twr"])
	stats_twr_val.text = "%.2f" % twr
	var twr_c := Color(0.46, 0.96, 0.56) if twr >= 1.15 else (Color(0.98, 0.80, 0.28) if twr >= 0.98 else Color(1.0, 0.40, 0.36))
	stats_twr_val.add_theme_color_override("font_color", twr_c)

	stats_parts_val.text = "%d" % int(stats["part_count"])
	var dims: Vector3 = stats["dims"]
	stats_size_val.text = "%.1fm x %.1fm" % [dims.y, maxf(dims.x, dims.z)]

	# Per-stage Delta-v + TWR + Burn Time rows (13px readable text!)
	_clear_children(stage_dv_box)
	var sbd: Array = stats.get("stage_breakdown", [])
	for item in sbd:
		var row := HBoxContainer.new()
		stage_dv_box.add_child(row)
		var sl := UITheme.make_label("Stage %d" % int(item["index"]), 13, Color(0.94, 0.76, 0.32))
		sl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(sl)
		var bt: int = int(round(float(item.get("burn_time", 0.0))))
		var bt_str := "%dm%02ds" % [bt / 60, bt % 60] if bt >= 60 else "%ds" % bt
		row.add_child(UITheme.make_label("%.0f m/s | TWR %.2f | %s" % [float(item["dv"]), float(item["twr"]), bt_str], 13, Color(0.78, 0.88, 0.98)))

	# Update Pre-Flight Engineer's Report Readiness Pill, Checklist & Bottom-Right Summary Toggle
	var checks: Array = stats.get("engineer_checks", [])
	if eng_report_btn != null:
		var errs: int = 0
		var warns: int = 0
		var tip_lines: PackedStringArray = []
		for ch in checks:
			var lv: String = ch.get("level", "info")
			if lv == "error":
				errs += 1
				tip_lines.append("[CRITICAL] " + ch["msg"])
			elif lv == "warn":
				warns += 1
				tip_lines.append("[ADVISORY] " + ch["msg"])
			else:
				tip_lines.append("[TIP] " + ch["msg"])
		if errs > 0:
			eng_report_btn.text = "Engineer's Report: %d Critical" % errs
			UITheme.style_button(eng_report_btn, Color(0.32, 0.10, 0.12), Color(0.96, 0.34, 0.34), Color(1.0, 0.82, 0.82), 5, 8, 4)
			if summary_toggle_btn != null:
				UITheme.style_button(summary_toggle_btn, Color(0.32, 0.10, 0.12), Color(0.96, 0.34, 0.34), Color.WHITE, 19, 4, 4)
				summary_toggle_btn.icon = VABIcons.get_icon("summary_report", Color(1.0, 0.72, 0.72), 20)
		elif warns > 0:
			eng_report_btn.text = "Engineer's Report: %d Advisory" % warns
			UITheme.style_button(eng_report_btn, Color(0.30, 0.22, 0.07), Color(0.96, 0.74, 0.24), Color(1.0, 0.92, 0.68), 5, 8, 4)
			if summary_toggle_btn != null:
				UITheme.style_button(summary_toggle_btn, Color(0.28, 0.20, 0.06), Color(0.96, 0.74, 0.24), Color.WHITE, 19, 4, 4)
				summary_toggle_btn.icon = VABIcons.get_icon("summary_report", Color(1.0, 0.88, 0.56), 20)
		else:
			eng_report_btn.text = "Engineer's Report: Flight Ready"
			UITheme.style_button(eng_report_btn, Color(0.09, 0.22, 0.14), Color(0.28, 0.72, 0.42), Color(0.68, 0.98, 0.76), 5, 8, 4)
			tip_lines.append("All pre-flight checks nominal. Capability: %s" % stats.get("capability", "Ready"))
			if summary_toggle_btn != null:
				UITheme.style_button(summary_toggle_btn, Color(0.09, 0.22, 0.14), Color(0.32, 0.78, 0.46), Color.WHITE, 19, 4, 4)
				summary_toggle_btn.icon = VABIcons.get_icon("summary_report", Color(0.68, 0.98, 0.76), 20)
		eng_report_btn.tooltip_text = "\n".join(tip_lines)

	if eng_checks_box != null:
		_clear_children(eng_checks_box)
		if checks.is_empty():
			var ok_lbl := UITheme.make_label("[NOMINAL] All pre-flight checks passed (%s)" % stats.get("capability", "Ready"), 13, Color(0.56, 0.96, 0.68))
			ok_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			ok_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			eng_checks_box.add_child(ok_lbl)
		else:
			for ch in checks:
				var lv: String = str(ch.get("level", "info"))
				var tag := "[TIP] "
				var col := Color(0.64, 0.86, 1.0)
				if lv == "error":
					tag = "[CRITICAL] "
					col = Color(1.0, 0.46, 0.44)
				elif lv == "warn":
					tag = "[ADVISORY] "
					col = Color(1.0, 0.82, 0.36)
				var clbl := UITheme.make_label(tag + str(ch.get("msg", "")), 13, col)
				clbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
				clbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
				eng_checks_box.add_child(clbl)

	# Round Symmetry & Angle Snap buttons (original SVG icons + zero emojis!)
	var sym_n: int = SYM_MODES[sym_index]
	var is_mir: bool = (mirror_symmetry and sym_n >= 2)
	sym_btn.text = "%dx" % sym_n
	sym_btn.icon = VABIcons.get_icon("sym_mirror" if is_mir else "sym_radial", Color(0.90, 0.98, 0.92) if sym_n > 1 else Color(0.72, 0.80, 0.90), 16)
	sym_btn.tooltip_text = "Symmetry: %dx %s (Cycle [X], Radial/Mirror [R])" % [sym_n, "Mirror" if is_mir else "Radial"]
	UITheme.style_button(sym_btn, Color(0.14, 0.34, 0.22) if sym_n > 1 else Color(0.11, 0.16, 0.23),
		Color(0.42, 0.86, 0.52) if sym_n > 1 else Color(0.28, 0.38, 0.52), Color.WHITE, 19, 6, 4)

	snap_btn.text = ""
	snap_btn.icon = VABIcons.get_icon("snap_angle" if angle_snap else "snap_free", Color(0.86, 0.96, 1.0) if angle_snap else Color(0.72, 0.80, 0.90), 20)
	snap_btn.tooltip_text = "Angle Snap: %s [C]" % ("15 deg" if angle_snap else "Free")
	UITheme.style_button(snap_btn, Color(0.14, 0.32, 0.48) if angle_snap else Color(0.11, 0.16, 0.23),
		Color(0.45, 0.78, 1.0) if angle_snap else Color(0.28, 0.38, 0.52), Color.WHITE, 19, 4, 4)

	undo_btn.disabled = undo_stack.is_empty()
	redo_btn.disabled = redo_stack.is_empty()

	_refresh_tool_buttons()
	_refresh_coord_button()
	_refresh_tab_buttons()
	_refresh_overlays(stats)
	_rebuild_staging_ui(stats)
	if current_tab == EditorTab.SUBASM:
		_rebuild_subasm_tab()
	elif current_tab == EditorTab.ACTIONS:
		_rebuild_actions_tab()
	elif current_tab == EditorTab.CREW:
		_rebuild_crew_tab()


func _refresh_overlays(precomputed_stats: Dictionary = {}) -> void:
	var stats := precomputed_stats if not precomputed_stats.is_empty() else PartCatalog.analyze_blueprint(blueprint, ENV_NAMES[ref_env_index])
	_com_marker.visible = show_com
	_cot_marker.visible = show_cot and bool(stats.get("has_thrust", false))
	_col_marker.visible = show_col
	var com_v: Vector3 = stats.get("com", Vector3.ZERO)
	var col_v: Vector3 = stats.get("col", Vector3.ZERO)
	_com_marker.position = com_v
	_cot_marker.position = stats.get("cot", Vector3.ZERO)
	_col_marker.position = col_v

	if com_coord_lbl != null:
		com_coord_lbl.text = "◎ Center of Mass: (%.2f, %.2f, %.2f) m" % [com_v.x, com_v.y, com_v.z]
	if col_coord_lbl != null:
		var stable: bool = col_v.y <= com_v.y + 0.35
		col_coord_lbl.text = "▲ Center of Lift: (%.2f, %.2f, %.2f) m" % [col_v.x, col_v.y, col_v.z]
		col_coord_lbl.add_theme_color_override("font_color", Color(0.52, 0.88, 1.0) if stable else Color(1.0, 0.62, 0.32))
	if sym_status_lbl != null:
		sym_status_lbl.text = "✦ Symmetry: %dx (OK)" % SYM_MODES[sym_index]

	UITheme.style_button(com_btn, Color(0.38, 0.30, 0.08) if show_com else Color(0.11, 0.16, 0.23), Color(0.98, 0.80, 0.16) if show_com else Color(0.28, 0.38, 0.52), Color.WHITE, 19, 4, 4)
	UITheme.style_button(cot_btn, Color(0.38, 0.12, 0.34) if show_cot else Color(0.11, 0.16, 0.23), Color(0.96, 0.32, 0.88) if show_cot else Color(0.28, 0.38, 0.52), Color.WHITE, 19, 4, 4)
	UITheme.style_button(col_btn, Color(0.12, 0.32, 0.44) if show_col else Color(0.11, 0.16, 0.23), Color(0.30, 0.86, 1.0) if show_col else Color(0.28, 0.38, 0.52), Color.WHITE, 19, 4, 4)


func _rebuild_staging_ui(stats: Dictionary = {}) -> void:
	_clear_children(staging_list_box)

	var stage_groups: Dictionary = {}
	var seen_sym: Dictionary = {}
	for p in blueprint.get("parts", []):
		var def := PartCatalog.get_part(p["type"])
		if not def.get("stageable", false):
			continue
		var sg: int = int(p.get("sym_group", -1))
		var sn: int = int(p.get("stage", 0))
		if sg >= 0:
			var key := "%d_%d" % [sn, sg]
			if seen_sym.has(key):
				seen_sym[key]["count"] += 1
				continue
			var item := {"uid": int(p["uid"]), "sym_group": sg, "type": p["type"], "stage": sn, "count": 1}
			seen_sym[key] = item
			if not stage_groups.has(sn): stage_groups[sn] = []
			stage_groups[sn].append(item)
		else:
			if not stage_groups.has(sn): stage_groups[sn] = []
			stage_groups[sn].append({"uid": int(p["uid"]), "sym_group": -1, "type": p["type"], "stage": sn, "count": 1})

	# Prune empty stage placeholders that now have parts, and merge remaining empty stages!
	var kept_empty: Array[int] = []
	for es in _empty_stages:
		if not stage_groups.has(es):
			stage_groups[es] = []
			if not kept_empty.has(es):
				kept_empty.append(es)
	_empty_stages = kept_empty

	var dv_by_stage: Dictionary = {}
	for sb_it in stats.get("stage_breakdown", []):
		dv_by_stage[int(sb_it.get("index", -1))] = float(sb_it.get("dv", 0.0))

	var keys: Array = stage_groups.keys()
	keys.sort()

	for sn in keys:
		var items: Array = stage_groups[sn]
		var is_empty_stg: bool = items.is_empty()
		var card := VABStageDnD.StageDropCard.new()
		card.target_stage = int(sn)
		card.on_drop_cb = _drop_stage_item
		card.tooltip_text = "Stage %d — Drag any stage row here to reassign" % int(sn)
		card.add_theme_stylebox_override("panel", UITheme.panel_style(
			Color(0.065, 0.09, 0.13, 0.94) if not is_empty_stg else Color(0.055, 0.08, 0.115, 0.84),
			Color(0.24, 0.35, 0.50, 0.78) if not is_empty_stg else Color(0.32, 0.52, 0.42, 0.80),
			6, 1, 5))
		staging_list_box.add_child(card)

		var cv := VBoxContainer.new()
		cv.add_theme_constant_override("separation", 4)
		card.add_child(cv)

		# Compact Stage Number Header + per-stage Delta-v + delete button on empty stages
		var hdr_h := HBoxContainer.new()
		hdr_h.add_theme_constant_override("separation", 5)
		cv.add_child(hdr_h)
		var badge := PanelContainer.new()
		badge.add_theme_stylebox_override("panel", UITheme.panel_style(Color(0.84, 0.52, 0.12, 0.98), Color(1.0, 0.78, 0.32), 4, 1, 2))
		hdr_h.add_child(badge)
		badge.add_child(UITheme.make_label(" %d " % sn, 13, Color(0.08, 0.08, 0.10)))
		var title_lbl := UITheme.make_label("Liftoff" if sn == 0 else ("Stage %d" % sn), 13, Color(0.84, 0.90, 0.98))
		title_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		title_lbl.clip_text = true
		hdr_h.add_child(title_lbl)

		var s_dv: float = float(dv_by_stage.get(int(sn), 0.0))
		if s_dv > 0.5:
			var dv_str := "%.1fk" % (s_dv * 0.001) if s_dv >= 1000.0 else "%.0f" % s_dv
			var dv_lbl := UITheme.make_label(dv_str, 13, Color(0.48, 0.94, 0.62))
			dv_lbl.tooltip_text = "Stage %d Delta-v: %.0f m/s" % [int(sn), s_dv]
			hdr_h.add_child(dv_lbl)
		elif is_empty_stg:
			var del_s := Button.new()
			del_s.custom_minimum_size = Vector2(22, 22)
			del_s.icon = VABIcons.get_icon("stage_del", Color(1.0, 0.74, 0.74), 13)
			del_s.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
			del_s.tooltip_text = "Remove empty Stage %d" % int(sn)
			UITheme.style_button(del_s, Color(0.30, 0.12, 0.14), Color(0.76, 0.28, 0.30), Color.WHITE, 4, 2, 2)
			del_s.pressed.connect(_remove_empty_stage.bind(int(sn)))
			hdr_h.add_child(del_s)

		if is_empty_stg:
			cv.add_child(UITheme.make_label("Drop parts here", 13, Color(0.56, 0.66, 0.78)))
			continue

		for item in items:
			var def := PartCatalog.get_part(item["type"])
			var ptex := _load_icon(def["icon"])
			var row := VABStageDnD.StageDragRow.new()
			row.item_uid = int(item["uid"])
			row.item_sym_group = int(item["sym_group"])
			row.item_stage = int(sn)
			row.drag_label = "%s%s" % [def["short_name"], (" x%d" % item["count"]) if item["count"] > 1 else ""]
			row.drag_icon = ptex
			row.add_theme_constant_override("separation", 4)
			row.mouse_filter = Control.MOUSE_FILTER_PASS
			row.mouse_default_cursor_shape = Control.CURSOR_DRAG
			row.tooltip_text = "%s%s — Drag onto any stage card or click arrows to reorder" % [def["name"], (" x%d" % item["count"]) if item["count"] > 1 else ""]
			var item_uid: int = int(item["uid"])
			var item_sg: int = int(item["sym_group"])
			row.mouse_entered.connect(func():
				_hovered_stage_uids.clear()
				for bp_e in blueprint.get("parts", []):
					var buid: int = int(bp_e["uid"])
					if buid == item_uid or (item_sg >= 0 and int(bp_e.get("sym_group", -1)) == item_sg):
						_hovered_stage_uids.append(buid)
				_update_selection_highlight()
			)
			row.mouse_exited.connect(func():
				_hovered_stage_uids.clear()
				_update_selection_highlight()
			)
			cv.add_child(row)

			# Crisp 26x26 3D Part Thumbnail Icon!
			if ptex != null:
				var tr := TextureRect.new()
				tr.texture = ptex
				tr.custom_minimum_size = Vector2(26, 26)
				tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
				tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
				tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
				row.add_child(tr)

			var cnt_lbl := UITheme.make_label(("x%d" % item["count"]) if item["count"] > 1 else "x1", 13, Color(0.88, 0.94, 1.0))
			cnt_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			cnt_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
			row.add_child(cnt_lbl)

			var bm := Button.new()
			bm.custom_minimum_size = Vector2(26, 24)
			bm.icon = VABIcons.get_icon("arrow_up", Color(0.88, 0.94, 1.0), 14)
			bm.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
			bm.tooltip_text = "Move to earlier stage"
			UITheme.style_button(bm, Color(0.12, 0.17, 0.25), Color(0.28, 0.38, 0.54), Color.WHITE, 4, 2, 2)
			bm.pressed.connect(_shift_stage.bind(item["uid"], item["sym_group"], -1))
			row.add_child(bm)

			var bp := Button.new()
			bp.custom_minimum_size = Vector2(26, 24)
			bp.icon = VABIcons.get_icon("arrow_down", Color(0.88, 0.94, 1.0), 14)
			bp.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
			bp.tooltip_text = "Move to later stage"
			UITheme.style_button(bp, Color(0.12, 0.17, 0.25), Color(0.28, 0.38, 0.54), Color.WHITE, 4, 2, 2)
			bp.pressed.connect(_shift_stage.bind(item["uid"], item["sym_group"], 1))
			row.add_child(bp)


func _add_empty_stage() -> void:
	var max_s: int = -1
	for p in blueprint.get("parts", []):
		if PartCatalog.get_part(p["type"]).get("stageable", false):
			max_s = maxi(max_s, int(p.get("stage", 0)))
	for es in _empty_stages:
		max_s = maxi(max_s, es)
	var new_s: int = clampi(max_s + 1, 0, 9)
	if not _empty_stages.has(new_s):
		_empty_stages.append(new_s)
	SoundManager.play_sfx("click", -10.0, 1.12)
	_refresh_all_ui()
	_show_toast("Added Stage %d — drag any stage row onto it!" % new_s)


func _remove_empty_stage(sn: int) -> void:
	_empty_stages.erase(sn)
	SoundManager.play_sfx("click", -10.0, 0.88)
	_refresh_all_ui()


func _drop_stage_item(uid: int, sym_group: int, target_stage: int) -> void:
	var clamped: int = clampi(target_stage, 0, 9)
	var changed: bool = false
	for p in blueprint.get("parts", []):
		if int(p["uid"]) == uid or (sym_group >= 0 and int(p.get("sym_group", -1)) == sym_group):
			if int(p.get("stage", 0)) != clamped:
				changed = true
				break
	if not changed:
		return
	_push_undo()
	for p in blueprint.get("parts", []):
		if int(p["uid"]) == uid or (sym_group >= 0 and int(p.get("sym_group", -1)) == sym_group):
			p["stage"] = clamped
	_empty_stages.erase(clamped)
	_hovered_stage_uids.clear()
	SoundManager.play_sfx("click", -9.0, 1.18)
	_refresh_all_ui()
	_update_selection_highlight()
	_show_toast("Moved part group to Stage %d." % clamped)


# ---------------------------------------------------------------------------
# Helpers, Undo/Redo, Auto-Staging, Save/Load & Launch
# ---------------------------------------------------------------------------

func _snapshot() -> Dictionary:
	var snap: Dictionary = blueprint.duplicate(true)
	var parked: Array = []
	for pk in parked_subtrees:
		var copy: Dictionary = (pk as Dictionary).duplicate(true)
		copy.erase("node")
		parked.append(copy)
	if _held_origin.get("kind", "") == "parked":
		var held: Dictionary = (_held_origin["item"] as Dictionary).duplicate(true)
		held.erase("node")
		parked.append(held)
	snap["_parked"] = parked
	return snap


func _apply_snapshot(snap: Dictionary) -> void:
	blueprint = snap.duplicate(true)
	blueprint.erase("_parked")
	_clear_parked()
	for item in snap.get("_parked", []):
		_add_parked((item as Dictionary).duplicate(true))


func _push_undo() -> void:
	undo_stack.append(_snapshot())
	if undo_stack.size() > 40:
		undo_stack.pop_front()
	redo_stack.clear()


func _undo() -> void:
	# Ctrl+Z with something in hand just puts it back
	if not _held_origin.is_empty():
		_cancel_placing()
		_show_toast("Undo applied.")
		return
	_cancel_placing()
	if undo_stack.is_empty():
		return
	redo_stack.append(_snapshot())
	_apply_snapshot(undo_stack.pop_back())
	selected_uid = -1
	paw_panel.visible = false
	SoundManager.play_sfx("click", -8.0, 0.85)
	_sync_uid_counters()
	craft_name_edit.text = blueprint.get("name", "Craft")
	_rebuild_rocket_3d()
	_refresh_all_ui()
	_show_toast("Undo applied.")


func _redo() -> void:
	_cancel_placing()
	if redo_stack.is_empty():
		return
	undo_stack.append(_snapshot())
	_apply_snapshot(redo_stack.pop_back())
	selected_uid = -1
	paw_panel.visible = false
	SoundManager.play_sfx("click", -8.0, 1.15)
	_sync_uid_counters()
	craft_name_edit.text = blueprint.get("name", "Craft")
	_rebuild_rocket_3d()
	_refresh_all_ui()
	_show_toast("Redo applied.")


func _auto_stage_rocket(silent: bool = false) -> void:
	if not silent:
		_push_undo()
	var uid_map: Dictionary = {}
	var dec_ys: Array[float] = []
	var has_rdec: bool = false
	for p in blueprint.get("parts", []):
		uid_map[int(p["uid"])] = p
		var role: String = PartCatalog.get_part(p["type"]).get("part_role", "")
		if role == "decoupler":
			dec_ys.append(float(p["pos"][1]))
		elif role == "radial_decoupler":
			has_rdec = true
	dec_ys.sort()

	var stage_offset: int = 1 if has_rdec else 0
	var top_stage: int = dec_ys.size() + stage_offset

	for p in blueprint.get("parts", []):
		var def := PartCatalog.get_part(p["type"])
		if not def.get("stageable", false):
			continue
		var role: String = def.get("part_role", "")
		var py: float = float(p["pos"][1])
		if role == "parachute":
			p["stage"] = top_stage + 1
		elif role == "radial_decoupler":
			p["stage"] = 1
		elif role == "decoupler":
			var idx: int = 0
			for dy in dec_ys:
				if absf(py - dy) < 0.06:
					break
				idx += 1
			p["stage"] = idx + 1 + stage_offset
		else:
			# Engine or SRB: if mounted on radial decoupler OR below lowest stack decoupler -> Stage 0 Liftoff!
			if PartCatalog._is_attached_to_radial_decoupler(p, uid_map):
				p["stage"] = 0
			else:
				var sec: int = 0
				for dy in dec_ys:
					if py > dy + 0.02:
						sec += 1
				p["stage"] = 0 if sec == 0 else (sec + stage_offset)

	_empty_stages.clear()
	if not silent:
		SoundManager.play_sfx("click", -8.0)
		_refresh_all_ui()
		_show_toast("Auto-staged boosters, radial decouplers, upper stages, and recovery chutes!")


func _shift_stage(uid: int, sym_group: int, delta_s: int) -> void:
	_push_undo()
	for p in blueprint.get("parts", []):
		if int(p["uid"]) == uid or (sym_group >= 0 and int(p.get("sym_group", -1)) == sym_group):
			p["stage"] = clampi(int(p.get("stage", 0)) + delta_s, 0, 9)
	SoundManager.play_sfx("click", -10.0)
	_refresh_all_ui()


func _set_build_tool(t: BuildTool) -> void:
	SoundManager.play_sfx("click", -10.0)
	current_tool = t
	if t != BuildTool.PLACE and placing_part_id != "":
		_cancel_placing()
	_refresh_tool_buttons()
	_refresh_coord_button()
	_rebuild_3d_gizmo()
	_update_selection_highlight()


func _refresh_tool_buttons() -> void:
	for t in tool_buttons:
		var b: Button = tool_buttons[t]
		if t == current_tool:
			UITheme.style_button(b, Color(0.18, 0.44, 0.72), Color(0.50, 0.84, 1.0), Color.WHITE, 19, 4, 4)
		else:
			UITheme.style_button(b, Color(0.11, 0.16, 0.23), Color(0.26, 0.36, 0.50), Color(0.82, 0.88, 0.96), 19, 4, 4)


func _on_select_category(cid: String) -> void:
	SoundManager.play_sfx("click", -10.0)
	active_category = cid
	_rebuild_part_grid()


func _cycle_symmetry(step: int = 1) -> void:
	SoundManager.play_sfx("click", -10.0)
	if mirror_symmetry:
		sym_index = 0 if sym_index > 0 else 1
	else:
		sym_index = posmod(sym_index + step, SYM_MODES.size())
		_saved_radial_sym_index = sym_index
	_refresh_all_ui()
	if placing_part_id != "":
		_update_ghost_from_mouse(_last_mouse_pos)


func _toggle_angle_snap() -> void:
	SoundManager.play_sfx("click", -10.0)
	angle_snap = not angle_snap
	_refresh_all_ui()
	if placing_part_id != "":
		_update_ghost_from_mouse(_last_mouse_pos)


func _cycle_ref_env() -> void:
	SoundManager.play_sfx("click", -10.0)
	ref_env_index = (ref_env_index + 1) % ENV_NAMES.size()
	_refresh_all_ui()


func _toggle_deploy_preview() -> void:
	SoundManager.play_sfx("gear", -9.0)
	preview_gear_down = not preview_gear_down
	preview_solar_open = preview_gear_down
	preview_antennas_open = preview_gear_down
	for e in blueprint.get("parts", []):
		if e.has("antenna_preview_open"):
			e["antenna_preview_open"] = preview_antennas_open
	# Rebuild legs/solar immediately while keeping live antenna rigs smoothly animating!
	var prev_ts: Dictionary = {}
	for ar in _vab_antenna_rigs:
		prev_ts[int(ar["uid"])] = float(ar["t"])
	_rebuild_rocket_3d()
	for ar in _vab_antenna_rigs:
		var a_uid: int = int(ar["uid"])
		if prev_ts.has(a_uid):
			ar["t"] = prev_ts[a_uid]
			AntennaRig.apply_pose(ar["rig"], float(ar["t"]), false)
	_show_toast("Gear, Solar & Antennas preview: " + ("UNFOLDING" if preview_gear_down else "FOLDING"))


func _on_cycle_quality() -> void:
	if hangar_env == null:
		return
	SoundManager.play_sfx("click", -9.0)
	var qname := hangar_env.cycle_quality()
	quality_btn.tooltip_text = "Graphics Quality: %s (click to cycle Low / Medium / High / Ultra)" % qname
	_show_toast("Graphics Quality: %s" % qname)


func _frame_rocket(immediate: bool = false) -> void:
	var b := _get_rocket_y_bounds()
	var h: float = maxf(b.y - b.x, 3.2)
	_cam_target_goal = Vector3(0.0, (b.x + b.y) * 0.5 + 0.15, 0.0)
	_cam_dist_goal = clampf(h * 1.18 + 1.8, 4.0, 26.0)
	if immediate:
		cam_target = _cam_target_goal
		cam_dist = _cam_dist_goal
		cam_yaw = _cam_yaw_goal
		cam_pitch = _cam_pitch_goal
		_apply_camera_immediate()


func _apply_camera_immediate() -> void:
	if camera == null:
		return
	var horiz: float = cos(cam_pitch) * cam_dist
	var offset := Vector3(sin(cam_yaw) * horiz, -sin(cam_pitch) * cam_dist, cos(cam_yaw) * horiz)
	var desired := cam_target + offset
	# Keep camera cleanly inside the 3x Saturn-V 48m x 54m x 34m High-Bay — zero wall clipping even at max zoom!
	desired.x = clampf(desired.x, -21.0, 21.0)
	desired.y = clampf(desired.y, 0.45, 30.5)
	desired.z = clampf(desired.z, -23.5, 23.5)
	camera.position = desired
	camera.look_at(cam_target, Vector3.UP)


func _raycast_part_uid(screen_pos: Vector2) -> int:
	var info := _raycast_parts_analytical(screen_pos)
	return int(info["uid"])


## Zero-latency 3D oriented & tapered frustum raycast against ALL assembled rocket parts (handles rotated tanks & conical capsules!).
func _raycast_parts_analytical(screen_pos: Vector2) -> Dictionary:
	var ro := camera.project_ray_origin(screen_pos)
	var rd := camera.project_ray_normal(screen_pos)
	var best_t: float = INF
	var best_uid: int = -1
	var best_pos := Vector3.ZERO

	for e in blueprint.get("parts", []):
		var def := PartCatalog.get_part(e.get("type", ""))
		if def.is_empty():
			continue
		var pa: Array = e["pos"]
		var center := Vector3(float(pa[0]), float(pa[1]), float(pa[2]))
		var ra: Array = e.get("rot", [0.0, float(e.get("rot_y", 0.0)), 0.0])
		var eb := Basis.from_euler(Vector3(float(ra[0]), float(ra[1]), float(ra[2]))).orthonormalized()
		if def.get("attach_mode") == "radial":
			var out_off: float = float(def.get("outboard_x", 0.30))
			center += eb * Vector3(out_off, 0.0, 0.0)
		var inv_eb := eb.inverse()
		var lro := inv_eb * (ro - center)
		var lrd := (inv_eb * rd).normalized()

		var hh: float = maxf(float(def.get("height", 0.5)) * 0.5, 0.16)
		var r_bot: float = maxf(float(def.get("bottom_radius", def.get("radius", 0.35))), 0.18)
		var r_top: float = maxf(float(def.get("top_radius", def.get("radius", 0.35))), 0.18)
		var r_mid: float = 0.5 * (r_bot + r_top)
		var k: float = (r_top - r_bot) / (2.0 * hh)

		# Local-space frustum / cylinder side intersection: x^2 + z^2 = (r_mid + k*y)^2
		var r0: float = r_mid + k * lro.y
		var dr: float = k * lrd.y
		var a: float = lrd.x * lrd.x + lrd.z * lrd.z - dr * dr
		var b: float = 2.0 * (lro.x * lrd.x + lro.z * lrd.z - r0 * dr)
		var c: float = lro.x * lro.x + lro.z * lro.z - r0 * r0

		if absf(a) > 1e-6:
			var disc: float = b * b - 4.0 * a * c
			if disc >= 0.0:
				var sq: float = sqrt(disc)
				for t_cand in [(-b - sq) / (2.0 * a), (-b + sq) / (2.0 * a)]:
					if t_cand > 0.1 and t_cand < best_t:
						var ly: float = lro.y + lrd.y * t_cand
						if ly >= -hh and ly <= hh:
							best_t = t_cand
							best_uid = int(e["uid"])
							best_pos = center + eb * (lro + lrd * t_cand)
		elif absf(b) > 1e-6:
			var t_lin: float = -c / b
			if t_lin > 0.1 and t_lin < best_t:
				var ly2: float = lro.y + lrd.y * t_lin
				if ly2 >= -hh and ly2 <= hh:
					best_t = t_lin
					best_uid = int(e["uid"])
					best_pos = center + eb * (lro + lrd * t_lin)

		# Local-space top/bottom circular caps with exact top_radius / bottom_radius
		if absf(lrd.y) > 1e-5:
			for cap_info in [[-hh, r_bot], [hh, r_top]]:
				var cap_y: float = float(cap_info[0])
				var cap_r: float = float(cap_info[1])
				var tc: float = (cap_y - lro.y) / lrd.y
				if tc > 0.1 and tc < best_t:
					var hx: float = lro.x + lrd.x * tc
					var hz: float = lro.z + lrd.z * tc
					if hx * hx + hz * hz <= cap_r * cap_r:
						best_t = tc
						best_uid = int(e["uid"])
						best_pos = center + eb * (lro + lrd * tc)

	return {"uid": best_uid, "position": best_pos, "t": best_t}


## Unobstructed analytical 3D hit-test for Offset arrows & Rotate rings (never blocked by rocket colliders!).
func _raycast_gizmo_axis(screen_pos: Vector2) -> int:
	if gizmo_root == null or not gizmo_root.visible or selected_uid < 0 or camera == null:
		return -1
	var entry := _find_part_entry(selected_uid)
	if entry.is_empty():
		return -1
	var origin: Vector3 = gizmo_root.position
	var gbasis: Basis = _get_gizmo_basis(entry)
	var gscale: float = _gizmo_scale
	var ro := camera.project_ray_origin(screen_pos)
	var rd := camera.project_ray_normal(screen_pos)

	var best_axis: int = -1
	var best_px: float = 22.0 if current_tool == BuildTool.MOVE else 18.0
	var best_depth: float = INF

	if current_tool == BuildTool.MOVE:
		var half_len: float = 1.28 * gscale
		for i in range(3):
			var dir: Vector3 = gbasis[i].normalized()
			var t_c: float = clampf(_closest_t_on_axis(origin, dir, screen_pos), -half_len, half_len)
			var cands: Array[float] = [t_c, -1.14 * gscale, -0.72 * gscale, -0.34 * gscale, 0.34 * gscale, 0.72 * gscale, 1.14 * gscale]
			for t in cands:
				if absf(t) < 0.11 * gscale:
					continue
				var pt := origin + dir * t
				if camera.is_position_behind(pt):
					continue
				var d_px: float = camera.unproject_position(pt).distance_to(screen_pos)
				var depth: float = camera.global_position.distance_to(pt)
				if d_px < best_px - 3.0 or (absf(d_px - best_px) <= 3.0 and depth < best_depth):
					best_px = minf(best_px, d_px)
					best_depth = depth
					best_axis = i
		return best_axis

	if current_tool == BuildTool.ROTATE:
		var ring_r: float = 1.065 * gscale
		for i in range(3):
			var normal: Vector3 = gbasis[i].normalized()
			var ref_v := Vector3.UP if absf(normal.y) < 0.9 else Vector3.RIGHT
			var u := normal.cross(ref_v).normalized()
			var v := normal.cross(u).normalized()

			# 1) Exact plane-ray intersection projected onto ring radius
			var denom: float = rd.dot(normal)
			if absf(denom) > 0.08:
				var t_p: float = (origin - ro).dot(normal) / denom
				if t_p > 0.05:
					var hit := ro + rd * t_p
					var rvec := hit - origin
					if rvec.length() > 1e-4:
						var ring_pt := origin + rvec.normalized() * ring_r
						if not camera.is_position_behind(ring_pt):
							var d_px: float = camera.unproject_position(ring_pt).distance_to(screen_pos)
							var depth: float = camera.global_position.distance_to(ring_pt)
							if d_px < best_px - 3.0 or (absf(d_px - best_px) <= 3.0 and depth < best_depth):
								best_px = minf(best_px, d_px)
								best_depth = depth
								best_axis = i

			# 2) Perimeter sampling for grazing / edge-on ring views
			for k in range(36):
				var ang: float = TAU * float(k) / 36.0
				var pt := origin + (u * cos(ang) + v * sin(ang)) * ring_r
				if camera.is_position_behind(pt):
					continue
				var d_px: float = camera.unproject_position(pt).distance_to(screen_pos)
				var depth: float = camera.global_position.distance_to(pt)
				if d_px < best_px - 3.0 or (absf(d_px - best_px) <= 3.0 and depth < best_depth):
					best_px = minf(best_px, d_px)
					best_depth = depth
					best_axis = i
		return best_axis

	return -1


func _find_part_entry(uid: int) -> Dictionary:
	for e in blueprint.get("parts", []):
		if int(e.get("uid", -1)) == uid:
			return e
	return {}


func _count_sym_members(sg: int) -> int:
	if sg < 0:
		return 1
	var c: int = 0
	for e in blueprint.get("parts", []):
		if int(e.get("sym_group", -1)) == sg:
			c += 1
	return maxi(c, 1)


func _set_entry_and_sym_prop(uid: int, key: String, val) -> void:
	var entry := _find_part_entry(uid)
	if entry.is_empty():
		return
	var sg: int = int(entry.get("sym_group", -1))
	for e in blueprint.get("parts", []):
		if int(e["uid"]) == uid or (sg >= 0 and int(e.get("sym_group", -1)) == sg):
			e[key] = val


func _ensure_blueprint_fields() -> void:
	for e in blueprint.get("parts", []):
		if not e.has("fuel_pct"): e["fuel_pct"] = 1.0
		if not e.has("thrust_limit"): e["thrust_limit"] = 1.0
		if not e.has("rot"): e["rot"] = [0.0, float(e.get("rot_y", 0.0)), 0.0]


func _sync_uid_counters() -> void:
	for e in blueprint.get("parts", []):
		next_uid = maxi(next_uid, int(e.get("uid", 0)) + 1)
		next_sym_group = maxi(next_sym_group, int(e.get("sym_group", -1)) + 1)


func _instantiate_glb(path: String) -> Node3D:
	if not model_cache.has(path):
		if not ResourceLoader.exists(path):
			return null
		model_cache[path] = load(path)
	var sc = model_cache[path]
	return sc.instantiate() as Node3D if (sc is PackedScene) else null


func _set_editor_tab(tab: EditorTab) -> void:
	SoundManager.play_sfx("click", -10.0)
	current_tab = tab
	if left_panel_collapsed:
		_set_left_panel_collapsed(false)
	# Allow carrying a held subtree into the Subassemblies tab to drop-save it!
	if tab != EditorTab.PARTS and tab != EditorTab.SUBASM and placing_part_id != "":
		_cancel_placing()
	parts_panel_vbox.visible = (tab == EditorTab.PARTS)
	subasm_panel_vbox.visible = (tab == EditorTab.SUBASM)
	actions_panel_vbox.visible = (tab == EditorTab.ACTIONS)
	crew_panel_vbox.visible = (tab == EditorTab.CREW)
	_refresh_tab_buttons()
	if tab == EditorTab.SUBASM:
		_rebuild_subasm_tab()
	elif tab == EditorTab.ACTIONS:
		_rebuild_actions_tab()
	elif tab == EditorTab.CREW:
		_rebuild_crew_tab()
	_update_selection_highlight()


func _extract_part_custom_props(entry: Dictionary) -> Dictionary:
	var props: Dictionary = {
		"stage": int(entry.get("stage", 0)),
		"fuel_pct": float(entry.get("fuel_pct", 1.0)),
		"thrust_limit": float(entry.get("thrust_limit", 1.0)),
		"variant": str(entry.get("variant", "default")),
	}
	for fk in ["fairing_built", "fairing_height", "fairing_radius", "fairing_taper", "fairing_xray", "shroud_enabled"]:
		if entry.has(fk):
			props[fk] = entry[fk]
	return props


func _save_part_subtree_as_subassembly(uid: int) -> void:
	var entry := _find_part_entry(uid)
	if entry.is_empty():
		return
	var sub_uids := _collect_subtree_uids([uid])
	var rpa: Array = entry["pos"]
	var root_pos := Vector3(float(rpa[0]), float(rpa[1]), float(rpa[2]))
	var r_ry: float = float(entry.get("rot_y", 0.0))
	var rra: Array = entry.get("rot", [0.0, r_ry, 0.0])
	var root_rot := Vector3(float(rra[0]), float(rra[1]), float(rra[2]))
	var inv_basis := Basis.from_euler(root_rot).inverse()

	var uid_to_entry: Dictionary = {}
	for e in blueprint.get("parts", []):
		if sub_uids.has(int(e["uid"])):
			uid_to_entry[int(e["uid"])] = e
	var children_ser: Array = []
	var uid_to_local: Dictionary = {uid: -1}
	var bfs_q: Array[int] = [uid]
	while not bfs_q.is_empty():
		var cur_u: int = bfs_q.pop_front()
		for cand_u in uid_to_entry:
			if cand_u == uid or uid_to_local.has(cand_u):
				continue
			var ce: Dictionary = uid_to_entry[cand_u]
			if int(ce.get("parent_uid", -1)) == cur_u:
				var cpa: Array = ce["pos"]
				var cpos := Vector3(float(cpa[0]), float(cpa[1]), float(cpa[2]))
				var cry: float = float(ce.get("rot_y", 0.0))
				var cra: Array = ce.get("rot", [0.0, cry, 0.0])
				var crot := Vector3(float(cra[0]), float(cra[1]), float(cra[2]))
				var rp := inv_basis * (cpos - root_pos)
				var rr := (inv_basis * Basis.from_euler(crot)).get_euler()
				uid_to_local[cand_u] = children_ser.size()
				var cd: Dictionary = {
					"type": ce["type"],
					"rel_pos": [rp.x, rp.y, rp.z],
					"rel_rot": [rr.x, rr.y, rr.z],
					"local_parent": int(uid_to_local.get(cur_u, -1)),
					"stage": int(ce.get("stage", 0)),
					"attach_kind": ce.get("attach_kind", "stack"),
					"fuel_pct": float(ce.get("fuel_pct", 1.0)),
					"thrust_limit": float(ce.get("thrust_limit", 1.0)),
					"variant": str(ce.get("variant", "default")),
				}
				for fk in ["fairing_built", "fairing_height", "fairing_radius", "fairing_taper", "fairing_xray", "shroud_enabled"]:
					if ce.has(fk):
						cd[fk] = ce[fk]
				children_ser.append(cd)
				bfs_q.append(cand_u)
	var def := PartCatalog.get_part(entry["type"])
	var sname := "%s (%d parts)" % [def["short_name"], 1 + children_ser.size()]
	GameState.save_subassembly(sname, {
		"root_type": entry["type"],
		"root_props": _extract_part_custom_props(entry),
		"children": children_ser,
	})
	_show_toast("Saved Subassembly: '%s' — Open Subasm tab to reuse." % sname)
	if current_tab == EditorTab.SUBASM:
		_rebuild_subasm_tab()


func _save_held_as_subassembly() -> void:
	if placing_part_id == "":
		_show_toast("Pick up a part or stage first, then drop it in the Subassembly Drop-Zone!")
		return
	var def := PartCatalog.get_part(placing_part_id)
	var typed_name: String = subasm_name_edit.text.strip_edges() if subasm_name_edit != null else ""
	var sname: String = typed_name if typed_name != "" else ("%s (%d parts)" % [def.get("short_name", placing_part_id), 1 + held_subtree.size()])
	var children_ser: Array = []
	for ch in held_subtree:
		var rp: Vector3 = ch["rel_pos"]
		var rr: Vector3 = ch["rel_rot"]
		var cd: Dictionary = {
			"type": ch["type"],
			"rel_pos": [rp.x, rp.y, rp.z],
			"rel_rot": [rr.x, rr.y, rr.z],
			"local_parent": int(ch.get("local_parent", -1)),
			"stage": int(ch.get("stage", 0)),
			"attach_kind": ch.get("attach_kind", "stack"),
			"fuel_pct": float(ch.get("fuel_pct", 1.0)),
			"thrust_limit": float(ch.get("thrust_limit", 1.0)),
			"variant": str(ch.get("variant", "default")),
		}
		for fk in ["fairing_built", "fairing_height", "fairing_radius", "fairing_taper", "fairing_xray", "shroud_enabled"]:
			if ch.has(fk):
				cd[fk] = ch[fk]
		children_ser.append(cd)
	GameState.save_subassembly(sname, {
		"root_type": placing_part_id,
		"root_props": _held_root_props.duplicate(true),
		"children": children_ser,
	})
	SoundManager.play_sfx("science", -9.0)
	_cancel_placing(true) # Restore the picked subtree back onto the rocket cleanly!
	_show_toast("Saved Subassembly '%s'!" % sname)
	if current_tab == EditorTab.SUBASM:
		_rebuild_subasm_tab()


func _rebuild_subasm_tab() -> void:
	var prev_name: String = subasm_name_edit.text if subasm_name_edit != null else ""
	_clear_children(subasm_panel_vbox)
	subasm_panel_vbox.add_child(UITheme.make_label("Subassemblies", 15, Color(1.0, 0.82, 0.32)))

	# KSP-style Subassembly Drop-Zone right inside the Subasm tab!
	subasm_name_edit = LineEdit.new()
	subasm_name_edit.placeholder_text = "Subassembly name..."
	subasm_name_edit.clear_button_enabled = true
	subasm_name_edit.text = prev_name
	subasm_name_edit.add_theme_font_size_override("font_size", 13)
	subasm_name_edit.tooltip_text = "Optional custom name when saving a held part/stage"
	subasm_panel_vbox.add_child(subasm_name_edit)

	var drop_btn := Button.new()
	drop_btn.custom_minimum_size = Vector2(0, 42)
	drop_btn.add_theme_font_size_override("font_size", 13)
	drop_btn.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	if placing_part_id != "":
		var hdef := PartCatalog.get_part(placing_part_id)
		drop_btn.text = "Click to Save Held: %s (%d)" % [hdef.get("short_name", placing_part_id), 1 + held_subtree.size()]
		drop_btn.tooltip_text = "Save currently held part/subtree as a reusable subassembly"
		UITheme.style_button(drop_btn, Color(0.12, 0.36, 0.22), Color(0.38, 0.90, 0.52), Color.WHITE, 6, 8, 6)
	else:
		drop_btn.text = "Subassembly Drop-Zone (Pick up a stage & drop here)"
		drop_btn.tooltip_text = "Pick up any non-root stage/booster on your rocket, switch to Subasm tab, and click here to save"
		UITheme.style_button(drop_btn, Color(0.08, 0.12, 0.18), Color(0.28, 0.44, 0.62), Color(0.70, 0.80, 0.92), 6, 8, 6)
	drop_btn.pressed.connect(_save_held_as_subassembly)
	subasm_panel_vbox.add_child(drop_btn)

	subasm_panel_vbox.add_child(HSeparator.new())
	var names := GameState.list_subassemblies()
	if names.is_empty():
		var empty_lbl := UITheme.make_label("No saved subassemblies yet.\nPick up a stage and drop it above, or right-click a part -> Save Subassembly.", 13, Color(0.68, 0.78, 0.90))
		empty_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		subasm_panel_vbox.add_child(empty_lbl)
		return
	for sn in names:
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 4)
		subasm_panel_vbox.add_child(row)
		var lb := Button.new()
		lb.text = sn
		lb.icon = VABIcons.get_icon("tab_subasm", Color(0.84, 0.92, 1.0), 16)
		lb.tooltip_text = "Load subassembly into hand: " + sn
		lb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		lb.alignment = HORIZONTAL_ALIGNMENT_LEFT
		lb.clip_text = true
		lb.add_theme_font_size_override("font_size", 13)
		UITheme.style_button(lb, Color(0.11, 0.17, 0.25), Color(0.32, 0.56, 0.82), Color.WHITE, 5, 7, 5)
		lb.pressed.connect(func():
			var data := GameState.load_subassembly(sn)
			if data.is_empty(): return
			_cancel_placing() # put back whatever was already in hand
			current_tool = BuildTool.PLACE
			placing_part_id = str(data.get("root_type", ""))
			_held_root_props = (data.get("root_props", {}) as Dictionary).duplicate(true)
			held_subtree.clear()
			for ch in data.get("children", []):
				var rpa: Array = ch.get("rel_pos", [0, 0, 0])
				var rra: Array = ch.get("rel_rot", [0, 0, 0])
				var item_ch: Dictionary = {
					"type": ch["type"],
					"rel_pos": Vector3(float(rpa[0]), float(rpa[1]), float(rpa[2])),
					"rel_rot": Vector3(float(rra[0]), float(rra[1]), float(rra[2])),
					"local_parent": int(ch.get("local_parent", -1)),
					"stage": int(ch.get("stage", 0)),
					"attach_kind": ch.get("attach_kind", "stack"),
					"fuel_pct": float(ch.get("fuel_pct", 1.0)),
					"thrust_limit": float(ch.get("thrust_limit", 1.0)),
					"variant": str(ch.get("variant", "default")),
				}
				for fk in ["fairing_built", "fairing_height", "fairing_radius", "fairing_taper", "fairing_xray", "shroud_enabled"]:
					if ch.has(fk):
						item_ch[fk] = ch[fk]
				held_subtree.append(item_ch)
			held_rot_offset = Vector3.ZERO
			_refresh_tool_buttons()
			_rebuild_3d_gizmo()
			_rebuild_open_stack_nodes()
			_update_ghost_from_mouse(_last_mouse_pos)
			_show_toast("Loaded Subassembly '%s' — Snap onto green node or hull." % sn)
		)
		row.add_child(lb)
		var db := Button.new()
		db.icon = VABIcons.get_icon("close_x", Color(1.0, 0.84, 0.84), 14)
		db.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
		db.tooltip_text = "Delete subassembly: " + sn
		db.custom_minimum_size = Vector2(30, 30)
		UITheme.style_button(db, Color(0.34, 0.12, 0.14), Color(0.84, 0.28, 0.30), Color.WHITE, 5, 4, 4)
		db.pressed.connect(func(): GameState.delete_subassembly(sn); _rebuild_subasm_tab())
		row.add_child(db)


func _refresh_tab_buttons() -> void:
	var tab_icons := {
		EditorTab.PARTS: "tab_parts",
		EditorTab.SUBASM: "tab_subasm",
		EditorTab.ACTIONS: "tab_actions",
		EditorTab.CREW: "tab_crew",
	}
	for tid in tab_buttons:
		var tb: Button = tab_buttons[tid]
		var ico: String = tab_icons.get(tid, "tab_parts")
		if tid == current_tab:
			UITheme.style_button(tb, Color(0.18, 0.42, 0.62), Color(0.48, 0.86, 1.0), Color.WHITE, 5, 8, 4)
			tb.icon = VABIcons.get_icon(ico, Color(1.0, 0.96, 0.86), 16)
		else:
			UITheme.style_button(tb, Color(0.10, 0.14, 0.20), Color(0.22, 0.30, 0.42), Color(0.78, 0.86, 0.96), 5, 8, 4)
			tb.icon = VABIcons.get_icon(ico, Color(0.72, 0.80, 0.90), 16)


func _toggle_part_in_action_group(uid: int, group_id: String) -> void:
	var entry := _find_part_entry(uid)
	if entry.is_empty():
		return
	_push_undo()
	if not blueprint.has("action_groups") or not (blueprint["action_groups"] is Dictionary):
		blueprint["action_groups"] = {}
	var ag: Dictionary = blueprint["action_groups"]
	var arr: Array = ag.get(group_id, []).duplicate()
	var sg: int = int(entry.get("sym_group", -1))
	var targets: Array[int] = [uid]
	if sg >= 0:
		for e in blueprint.get("parts", []):
			if int(e.get("sym_group", -1)) == sg and not targets.has(int(e["uid"])):
				targets.append(int(e["uid"]))
	var already_in: bool = arr.has(uid)
	if already_in:
		for t_u in targets:
			arr.erase(t_u)
	else:
		for t_u in targets:
			if not arr.has(t_u):
				arr.append(t_u)
	ag[group_id] = arr
	_rebuild_actions_tab()
	_update_selection_highlight()
	var def := PartCatalog.get_part(entry["type"])
	_show_toast("%s %s%s %s %s." % [
		"Removed" if already_in else "Bound",
		def["short_name"],
		(" x%d" % targets.size()) if targets.size() > 1 else "",
		"from" if already_in else "to",
		group_id.replace("_", " ").capitalize(),
	])


func _rebuild_actions_tab() -> void:
	_clear_children(actions_panel_vbox)
	actions_panel_vbox.add_child(UITheme.make_label("Vessel Action Groups", 15, Color(1.0, 0.82, 0.32)))
	var hint_a := UITheme.make_label("Select a Custom Group below, then click parts on the rocket to bind/unbind:", 13, Color(0.70, 0.80, 0.92))
	hint_a.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	actions_panel_vbox.add_child(hint_a)
	actions_panel_vbox.add_child(HSeparator.new())

	# Interactive Custom Action Groups (persisted in blueprint["action_groups"])
	var ag_map: Dictionary = blueprint.get("action_groups", {}) if blueprint.get("action_groups") is Dictionary else {}
	var custom_groups := [
		{"id": "custom_abort", "key": "[Bksp]", "name": "Abort System"},
		{"id": "custom_1",     "key": "[1]",    "name": "Custom Group 1"},
		{"id": "custom_2",     "key": "[2]",    "name": "Custom Group 2"},
		{"id": "custom_3",     "key": "[3]",    "name": "Custom Group 3"},
	]
	for cg in custom_groups:
		var gid: String = cg["id"]
		var is_sel: bool = (active_action_group == gid)
		var raw_uids: Array = ag_map.get(gid, [])
		var valid_names: Dictionary = {}
		var valid_cnt: int = 0
		for u_raw in raw_uids:
			var pe := _find_part_entry(int(u_raw))
			if not pe.is_empty():
				valid_cnt += 1
				var pd := PartCatalog.get_part(pe["type"])
				var nm: String = pd.get("short_name", pe["type"])
				valid_names[nm] = int(valid_names.get(nm, 0)) + 1

		var card := PanelContainer.new()
		card.add_theme_stylebox_override("panel", UITheme.panel_style(
			Color(0.09, 0.18, 0.28, 0.96) if is_sel else Color(0.06, 0.085, 0.13, 0.95),
			Color(0.42, 0.86, 1.0, 0.96) if is_sel else Color(0.24, 0.36, 0.52, 0.8),
			6, 1, 7))
		actions_panel_vbox.add_child(card)
		var cv := VBoxContainer.new()
		cv.add_theme_constant_override("separation", 4)
		card.add_child(cv)

		var top_r := HBoxContainer.new()
		top_r.add_theme_constant_override("separation", 4)
		cv.add_child(top_r)
		var sel_b := Button.new()
		sel_b.text = "%s %s (%d)" % [cg["key"], cg["name"], valid_cnt]
		sel_b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		sel_b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		sel_b.add_theme_font_size_override("font_size", 13)
		sel_b.tooltip_text = "Click to edit %s — then click any part on the rocket" % cg["name"]
		UITheme.style_button(sel_b,
			Color(0.16, 0.38, 0.58) if is_sel else Color(0.10, 0.15, 0.22),
			Color(0.48, 0.88, 1.0) if is_sel else Color(0.26, 0.38, 0.54),
			Color.WHITE, 4, 6, 3)
		sel_b.pressed.connect(func():
			active_action_group = gid
			SoundManager.play_sfx("click", -10.0)
			_rebuild_actions_tab()
			_update_selection_highlight()
		)
		top_r.add_child(sel_b)

		if valid_cnt > 0:
			var clr_b := Button.new()
			clr_b.text = "Clear"
			clr_b.tooltip_text = "Clear all parts from " + cg["name"]
			clr_b.add_theme_font_size_override("font_size", 13)
			UITheme.style_button(clr_b, Color(0.30, 0.12, 0.14), Color(0.78, 0.28, 0.30), Color.WHITE, 4, 6, 3)
			clr_b.pressed.connect(func():
				_push_undo()
				if blueprint.has("action_groups") and blueprint["action_groups"] is Dictionary:
					blueprint["action_groups"][gid] = []
				_rebuild_actions_tab()
				_update_selection_highlight()
			)
			top_r.add_child(clr_b)

		if valid_names.is_empty():
			cv.add_child(UITheme.make_label("  Click rocket parts to assign", 13, Color(0.56, 0.66, 0.78)))
		else:
			for nm in valid_names:
				cv.add_child(UITheme.make_label("  - %s x%d" % [nm, int(valid_names[nm])], 13, Color(0.78, 0.94, 1.0)))

	actions_panel_vbox.add_child(HSeparator.new())
	actions_panel_vbox.add_child(UITheme.make_label("Automatic Hardware Groups", 13, Color(0.84, 0.90, 0.98)))
	var groups := [
		{"key": "[Space]", "name": "Stage Sequence", "roles": ["liquid_engine", "srb", "decoupler", "radial_decoupler"]},
		{"key": "[G]",     "name": "Landing Gear",   "roles": ["landing_leg"]},
		{"key": "[C]",     "name": "Fold/Unfold Antennas", "roles": ["antenna", "science_dish"], "antenna_only": true},
		{"key": "[U]",     "name": "Solar & Science","roles": ["solar_panel", "science_dish"]},
		{"key": "[P]",     "name": "Recovery Chutes","roles": ["parachute"]},
	]
	for g in groups:
		var card := PanelContainer.new()
		card.add_theme_stylebox_override("panel", UITheme.panel_style(Color(0.06, 0.085, 0.13, 0.95), Color(0.24, 0.36, 0.52, 0.8), 6, 1, 7))
		actions_panel_vbox.add_child(card)
		var cv := VBoxContainer.new()
		cv.add_theme_constant_override("separation", 3)
		card.add_child(cv)
		cv.add_child(UITheme.make_label("%s  %s" % [g["key"], g["name"]], 13, Color(0.54, 0.88, 1.0)))
		var bound: Dictionary = {}
		var ant_only: bool = bool(g.get("antenna_only", false))
		for e in blueprint.get("parts", []):
			var d := PartCatalog.get_part(e.get("type", ""))
			if ant_only:
				if bool(d.get("is_antenna", false)):
					var nm: String = d["short_name"]
					bound[nm] = int(bound.get(nm, 0)) + 1
			elif g["roles"].has(d.get("part_role", "")):
				var nm: String = d["short_name"]
				bound[nm] = int(bound.get(nm, 0)) + 1
		if bound.is_empty():
			cv.add_child(UITheme.make_label("  - No parts installed", 13, Color(0.55, 0.62, 0.72)))
		else:
			for nm in bound:
				cv.add_child(UITheme.make_label("  - %s x%d" % [nm, int(bound[nm])], 13, Color(0.84, 0.92, 0.98)))


func _sync_blueprint_crew() -> void:
	if not blueprint.has("crew") or not (blueprint["crew"] is Dictionary):
		blueprint["crew"] = {}
	var crew_map: Dictionary = blueprint["crew"]
	var valid_keys: Dictionary = {}
	var used_names: Dictionary = {}
	for k in crew_map:
		var arr = crew_map[k]
		if arr is Array:
			for nm in arr:
				var s := str(nm).strip_edges()
				if s != "":
					used_names[s] = true

	for e in blueprint.get("parts", []):
		var d := PartCatalog.get_part(e.get("type", ""))
		var cap: int = int(d.get("crew", 0))
		if cap <= 0:
			continue
		var k := str(int(e["uid"]))
		valid_keys[k] = true
		if not crew_map.has(k) or not (crew_map[k] is Array):
			var seats: Array = []
			for _s in range(cap):
				var pick := ""
				for cand in crew_roster:
					if not used_names.has(cand):
						pick = cand
						used_names[cand] = true
						break
				seats.append(pick)
			crew_map[k] = seats
		else:
			var seats: Array = crew_map[k]
			while seats.size() < cap:
				seats.append("")
			if seats.size() > cap:
				seats.resize(cap)

	for k in crew_map.keys():
		if not valid_keys.has(k):
			crew_map.erase(k)


func _fill_all_crew() -> void:
	_push_undo()
	blueprint["crew"] = {}
	_sync_blueprint_crew()
	SoundManager.play_sfx("click", -9.0, 1.15)
	_refresh_all_ui()
	_show_toast("Assigned crew to all habitable pods.")


func _clear_all_crew() -> void:
	_push_undo()
	_sync_blueprint_crew()
	var crew_map: Dictionary = blueprint["crew"]
	for k in crew_map:
		var seats: Array = crew_map[k]
		for i in range(seats.size()):
			seats[i] = ""
	SoundManager.play_sfx("click", -9.0, 0.85)
	_refresh_all_ui()
	_show_toast("Cleared all crew seats (launch uncrewed with a Probe Core).")


func _toggle_crew_seat(uid_key: String, seat_idx: int) -> void:
	_sync_blueprint_crew()
	var crew_map: Dictionary = blueprint["crew"]
	if not crew_map.has(uid_key):
		return
	var seats: Array = crew_map[uid_key]
	if seat_idx < 0 or seat_idx >= seats.size():
		return
	_push_undo()
	var cur := str(seats[seat_idx]).strip_edges()
	if cur != "":
		seats[seat_idx] = ""
	else:
		var used: Dictionary = {}
		for k in crew_map:
			for nm in crew_map[k]:
				var s := str(nm).strip_edges()
				if s != "":
					used[s] = true
		var pick := ""
		for cand in crew_roster:
			if not used.has(cand):
				pick = cand
				break
		seats[seat_idx] = pick
	SoundManager.play_sfx("click", -10.0)
	_refresh_all_ui()


func _rebuild_crew_tab() -> void:
	_clear_children(crew_panel_vbox)
	_sync_blueprint_crew()
	crew_panel_vbox.add_child(UITheme.make_label("Flight Crew Roster", 15, Color(0.52, 0.90, 1.0)))
	var chint := UITheme.make_label("Click any seat to board or remove an astronaut:", 13, Color(0.70, 0.80, 0.92))
	chint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	crew_panel_vbox.add_child(chint)

	var btn_row := HBoxContainer.new()
	btn_row.add_theme_constant_override("separation", 6)
	crew_panel_vbox.add_child(btn_row)
	var fill_b := Button.new()
	fill_b.text = "Fill All"
	fill_b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	fill_b.tooltip_text = "Assign astronauts to all available pod seats"
	fill_b.add_theme_font_size_override("font_size", 13)
	UITheme.style_button(fill_b, Color(0.11, 0.28, 0.18), Color(0.32, 0.78, 0.46), Color.WHITE, 5, 6, 4)
	fill_b.pressed.connect(_fill_all_crew)
	btn_row.add_child(fill_b)

	var clr_b := Button.new()
	clr_b.text = "Clear All"
	clr_b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	clr_b.tooltip_text = "Empty all pod seats for uncrewed test flights"
	clr_b.add_theme_font_size_override("font_size", 13)
	UITheme.style_button(clr_b, Color(0.28, 0.13, 0.15), Color(0.78, 0.30, 0.32), Color.WHITE, 5, 6, 4)
	clr_b.pressed.connect(_clear_all_crew)
	btn_row.add_child(clr_b)

	crew_panel_vbox.add_child(HSeparator.new())
	var crew_map: Dictionary = blueprint.get("crew", {})
	var found_any: bool = false
	for e in blueprint.get("parts", []):
		var d := PartCatalog.get_part(e.get("type", ""))
		var cap: int = int(d.get("crew", 0))
		if cap <= 0:
			continue
		found_any = true
		var uid_key := str(int(e["uid"]))
		var seats: Array = crew_map.get(uid_key, [])
		var card := PanelContainer.new()
		card.add_theme_stylebox_override("panel", UITheme.panel_style(Color(0.06, 0.085, 0.13, 0.95), Color(0.24, 0.36, 0.52, 0.8), 6, 1, 8))
		crew_panel_vbox.add_child(card)
		var cv := VBoxContainer.new()
		cv.add_theme_constant_override("separation", 5)
		card.add_child(cv)
		cv.add_child(UITheme.make_label("%s  (%d Seats)" % [d["name"], cap], 13, Color(0.96, 0.82, 0.36)))
		for s in range(cap):
			var member: String = str(seats[s]).strip_edges() if s < seats.size() else ""
			var seat_b := Button.new()
			seat_b.alignment = HORIZONTAL_ALIGNMENT_LEFT
			seat_b.add_theme_font_size_override("font_size", 13)
			if member != "":
				seat_b.text = "Seat %d: %s  [Boarded]" % [s + 1, member]
				seat_b.tooltip_text = "Click to remove %s from Seat %d" % [member, s + 1]
				UITheme.style_button(seat_b, Color(0.10, 0.24, 0.16), Color(0.32, 0.78, 0.48), Color(0.84, 1.0, 0.88), 5, 6, 4)
			else:
				seat_b.text = "Seat %d: EMPTY  [+ Assign]" % (s + 1)
				seat_b.tooltip_text = "Click to assign next available astronaut to Seat %d" % (s + 1)
				UITheme.style_button(seat_b, Color(0.10, 0.13, 0.19), Color(0.30, 0.38, 0.50), Color(0.76, 0.84, 0.94), 5, 6, 4)
			seat_b.pressed.connect(_toggle_crew_seat.bind(uid_key, s))
			cv.add_child(seat_b)
	if not found_any:
		var np_lbl := UITheme.make_label("Uncrewed Autonomous Probe Vessel (0 Seats)", 13, Color(0.96, 0.78, 0.32))
		np_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		crew_panel_vbox.add_child(np_lbl)


func _reroot_vessel(new_root_uid: int) -> void:
	var target := _find_part_entry(new_root_uid)
	if target.is_empty():
		return
	_push_undo()
	# Rebuild undirected adjacency and BFS from new_root_uid so parent_uid tree is 100% valid!
	var adj: Dictionary = {}
	var by_uid: Dictionary = {}
	for e in blueprint.get("parts", []):
		var u: int = int(e["uid"])
		by_uid[u] = e
		if not adj.has(u): adj[u] = []
	for e in blueprint.get("parts", []):
		var u: int = int(e["uid"])
		var p: int = int(e.get("parent_uid", -1))
		if p >= 0 and by_uid.has(p):
			adj[u].append(p)
			adj[p].append(u)
	var visited: Dictionary = {new_root_uid: true}
	var q: Array[int] = [new_root_uid]
	by_uid[new_root_uid]["parent_uid"] = -1
	while not q.is_empty():
		var cur: int = q.pop_front()
		for nb in adj.get(cur, []):
			if not visited.has(nb):
				visited[nb] = true
				by_uid[nb]["parent_uid"] = cur
				q.append(nb)
	selected_uid = new_root_uid
	_refresh_compound_links_world()
	_set_build_tool(BuildTool.PLACE)
	_refresh_all_ui()
	_update_selection_highlight()
	var def := PartCatalog.get_part(target["type"])
	_show_toast("Re-Rooted vessel to: %s (#%d)!" % [def["name"], new_root_uid])


func _update_selection_highlight() -> void:
	var sel_entry := _find_part_entry(selected_uid)
	var sel_sg: int = int(sel_entry.get("sym_group", -1)) if not sel_entry.is_empty() else -99
	var hov_entry := _find_part_entry(_hovered_uid)
	var hov_sg: int = int(hov_entry.get("sym_group", -1)) if not hov_entry.is_empty() else -99
	var ag_uids: Array = []
	if current_tab == EditorTab.ACTIONS and active_action_group.begins_with("custom_"):
		var ag_m = blueprint.get("action_groups", {})
		if ag_m is Dictionary:
			ag_uids = ag_m.get(active_action_group, [])
	for uid in part_nodes:
		var nd: Node3D = part_nodes[uid]
		if not is_instance_valid(nd):
			continue
		var e := _find_part_entry(uid)
		var e_sg: int = int(e.get("sym_group", -1))
		var is_sel: bool = (uid == selected_uid) or (sel_sg >= 0 and e_sg == sel_sg) or _hovered_stage_uids.has(uid)
		var is_ag: bool = ag_uids.has(uid)
		var is_hov: bool = (uid == _hovered_uid) or (hov_sg >= 0 and e_sg == hov_sg)
		var mat: Material = null
		if is_sel:
			mat = _select_mat
		elif is_ag:
			mat = _action_bound_mat
		elif is_hov:
			mat = _reroot_hover_mat if current_tool == BuildTool.REROOT else _hover_mat
		_apply_overlay_recursive(nd, mat)


func _apply_overlay_recursive(node: Node, mat: Material) -> void:
	if node is MeshInstance3D:
		node.material_overlay = mat
	for c in node.get_children():
		_apply_overlay_recursive(c, mat)


func _apply_override_recursive(node: Node, mat: Material) -> void:
	if node is MeshInstance3D:
		node.material_override = mat
	for c in node.get_children():
		_apply_override_recursive(c, mat)


func _clear_children(node: Node) -> void:
	if node == null:
		return
	for c in node.get_children():
		c.queue_free()


func _on_load_preset(idx: int) -> void:
	var presets := PartCatalog.get_presets()
	if idx < 0 or idx >= presets.size():
		return
	_cancel_placing()
	_push_undo()
	_clear_parked()
	SoundManager.play_sfx("click", -8.0)
	_empty_stages.clear()
	selected_uid = -1
	paw_panel.visible = false
	blueprint = presets[idx].duplicate(true)
	_ensure_blueprint_fields()
	_sync_uid_counters()
	craft_name_edit.text = blueprint["name"]
	_rebuild_rocket_3d(true)
	_frame_rocket(false)
	_refresh_all_ui()
	_rebuild_part_grid()
	_show_toast("Loaded stock vessel: %s" % blueprint["name"])


func _on_new_craft() -> void:
	_cancel_placing()
	_push_undo()
	_clear_parked()
	SoundManager.play_sfx("click", -8.0)
	_empty_stages.clear()
	selected_uid = -1
	paw_panel.visible = false
	blueprint = {"name": "Untitled Space Craft", "parts": []}
	_sync_uid_counters()
	craft_name_edit.text = blueprint["name"]
	_rebuild_rocket_3d(true)
	_frame_rocket(false)
	_refresh_all_ui()
	_rebuild_part_grid()
	_show_toast("Empty bay. Pick any part to start — add a command pod or probe core before launch.")


func _on_save_craft() -> void:
	_cancel_placing()
	blueprint["name"] = craft_name_edit.text.strip_edges()
	if GameState.save_blueprint(blueprint["name"], blueprint):
		SoundManager.play_sfx("science", -9.0)
		_show_toast("Saved craft '%s'!" % blueprint["name"])


func _populate_saved_menu() -> void:
	var pm := load_menu_btn.get_popup()
	pm.clear()
	pm.add_separator("Load Stock Design")
	var presets := PartCatalog.get_presets()
	for i in range(presets.size()):
		pm.add_item(presets[i]["name"], i)

	pm.add_separator("Load Saved Craft")
	var saved := GameState.list_saved_blueprints()
	if saved.is_empty():
		pm.add_item("(No saved crafts yet)", 9999)
		pm.set_item_disabled(pm.get_item_index(9999), true)
	else:
		for i in range(saved.size()):
			pm.add_item(saved[i], 1000 + i)

	pm.add_separator("Merge into Current Vessel")
	var merge_ico := VABIcons.get_icon("file_merge", Color(0.68, 0.96, 0.78), 16)
	for i in range(presets.size()):
		pm.add_icon_item(merge_ico, "Merge: " + presets[i]["name"], 2000 + i)
	for i in range(saved.size()):
		pm.add_icon_item(merge_ico, "Merge: " + saved[i], 3000 + i)


func _on_load_saved_item(id: int) -> void:
	if id == 9999:
		return
	if id < 1000:
		_on_load_preset(id)
		return
	if id >= 2000 and id < 3000:
		var presets := PartCatalog.get_presets()
		var pidx: int = id - 2000
		if pidx >= 0 and pidx < presets.size():
			_merge_craft_into_hand(presets[pidx].duplicate(true))
		return
	if id >= 3000:
		var saved := GameState.list_saved_blueprints()
		var sidx: int = id - 3000
		if sidx >= 0 and sidx < saved.size():
			var loaded_m := GameState.load_saved_blueprint(saved[sidx])
			if not loaded_m.is_empty():
				_merge_craft_into_hand(loaded_m)
		return
	var pm := load_menu_btn.get_popup()
	var bname := pm.get_item_text(pm.get_item_index(id))
	var loaded := GameState.load_saved_blueprint(bname)
	if not loaded.is_empty():
		_cancel_placing()
		_push_undo()
		_clear_parked()
		_empty_stages.clear()
		selected_uid = -1
		paw_panel.visible = false
		blueprint = loaded
		_ensure_blueprint_fields()
		_sync_uid_counters()
		craft_name_edit.text = blueprint.get("name", bname)
		_rebuild_rocket_3d(true)
		_frame_rocket(false)
		_refresh_all_ui()
		_show_toast("Loaded saved craft: %s" % bname)


## True KSP Craft Merge: loads an entire stock or saved spacecraft into your hand ready to snap onto any open node!
func _merge_craft_into_hand(craft_bp: Dictionary) -> void:
	var src_parts: Array = craft_bp.get("parts", [])
	if src_parts.is_empty():
		_show_toast("Cannot merge an empty craft.")
		return
	_cancel_placing()
	var root_entry: Dictionary = {}
	for e in src_parts:
		if int(e.get("parent_uid", -1)) < 0:
			root_entry = e
			break
	if root_entry.is_empty():
		root_entry = src_parts[0]
	var root_uid: int = int(root_entry["uid"])
	var rpa: Array = root_entry["pos"]
	var root_pos := Vector3(float(rpa[0]), float(rpa[1]), float(rpa[2]))
	var rra: Array = root_entry.get("rot", [0.0, float(root_entry.get("rot_y", 0.0)), 0.0])
	var root_rot := Vector3(float(rra[0]), float(rra[1]), float(rra[2]))
	var inv_basis := Basis.from_euler(root_rot).inverse()

	var by_uid: Dictionary = {}
	for e in src_parts:
		by_uid[int(e["uid"])] = e
	var ordered: Array[Dictionary] = []
	var uid_to_local: Dictionary = {root_uid: -1}
	var bfs_q: Array[int] = [root_uid]
	while not bfs_q.is_empty():
		var cur_u: int = bfs_q.pop_front()
		for cand_u in by_uid:
			if cand_u == root_uid or uid_to_local.has(cand_u):
				continue
			var ce: Dictionary = by_uid[cand_u]
			if int(ce.get("parent_uid", -1)) == cur_u:
				var cpa: Array = ce["pos"]
				var cpos := Vector3(float(cpa[0]), float(cpa[1]), float(cpa[2]))
				var cra: Array = ce.get("rot", [0.0, float(ce.get("rot_y", 0.0)), 0.0])
				var crot := Vector3(float(cra[0]), float(cra[1]), float(cra[2]))
				uid_to_local[cand_u] = ordered.size()
				var cd: Dictionary = {
					"type": ce["type"],
					"rel_pos": inv_basis * (cpos - root_pos),
					"rel_rot": (inv_basis * Basis.from_euler(crot)).get_euler(),
					"local_parent": int(uid_to_local.get(cur_u, -1)),
					"stage": int(ce.get("stage", 0)),
					"attach_kind": ce.get("attach_kind", "stack"),
					"fuel_pct": float(ce.get("fuel_pct", 1.0)),
					"thrust_limit": float(ce.get("thrust_limit", 1.0)),
					"variant": str(ce.get("variant", "default")),
				}
				for fk in ["fairing_built", "fairing_height", "fairing_radius", "fairing_taper", "fairing_xray", "shroud_enabled"]:
					if ce.has(fk):
						cd[fk] = ce[fk]
				ordered.append(cd)
				bfs_q.append(cand_u)
	# Include any disconnected legacy entries cleanly attached to merged root
	for cand_u in by_uid:
		if uid_to_local.has(cand_u):
			continue
		var ce: Dictionary = by_uid[cand_u]
		var cpa: Array = ce["pos"]
		var cpos := Vector3(float(cpa[0]), float(cpa[1]), float(cpa[2]))
		var cra: Array = ce.get("rot", [0.0, float(ce.get("rot_y", 0.0)), 0.0])
		var crot := Vector3(float(cra[0]), float(cra[1]), float(cra[2]))
		uid_to_local[cand_u] = ordered.size()
		ordered.append({
			"type": ce["type"],
			"rel_pos": inv_basis * (cpos - root_pos),
			"rel_rot": (inv_basis * Basis.from_euler(crot)).get_euler(),
			"local_parent": -1,
			"stage": int(ce.get("stage", 0)),
			"attach_kind": ce.get("attach_kind", "stack"),
			"fuel_pct": float(ce.get("fuel_pct", 1.0)),
			"thrust_limit": float(ce.get("thrust_limit", 1.0)),
			"variant": str(ce.get("variant", "default")),
		})

	current_tool = BuildTool.PLACE
	placing_part_id = str(root_entry["type"])
	_held_root_props = _extract_part_custom_props(root_entry)
	held_subtree = ordered
	held_rot_offset = Vector3.ZERO
	_held_origin = {}
	selected_uid = -1
	paw_panel.visible = false
	SoundManager.play_sfx("click", -8.0, 1.15)
	_refresh_tool_buttons()
	_rebuild_3d_gizmo()
	_rebuild_open_stack_nodes()
	_rebuild_part_grid()
	_update_ghost_from_mouse(_last_mouse_pos)
	_show_toast("Merging '%s' (%d parts) — Snap onto an open green stack node!" % [craft_bp.get("name", "Craft"), 1 + ordered.size()])


func _on_launch_pressed() -> void:
	_cancel_placing()
	_sync_blueprint_crew()
	var parts: Array = blueprint.get("parts", [])
	var has_pod: bool = false
	var has_probe: bool = false
	var total_cap: int = 0
	for e in parts:
		var d := PartCatalog.get_part(e["type"])
		if d.get("is_pod", false):
			has_pod = true
			var cap: int = int(d.get("crew", 0))
			if cap <= 0:
				has_probe = true
			total_cap += cap
	if not has_pod:
		_show_toast("Place at least a Command Pod or Probe Core before launching!")
		return
	if not has_probe and total_cap > 0:
		var assigned: int = 0
		var cm = blueprint.get("crew", {})
		if cm is Dictionary:
			for k in cm:
				if cm[k] is Array:
					for nm in cm[k]:
						if str(nm).strip_edges() != "":
							assigned += 1
		if assigned <= 0:
			_show_toast("Assign at least 1 astronaut in the Crew tab (or attach a Probe Core) before launch!")
			return
	SoundManager.play_sfx("stage", -5.0, 0.92)
	blueprint["name"] = craft_name_edit.text.strip_edges()
	GameState.launch_rocket(blueprint)


func _fmt_thousands(n: int) -> String:
	var s := str(absi(n))
	var out := ""
	var cnt := 0
	for i in range(s.length() - 1, -1, -1):
		if cnt > 0 and cnt % 3 == 0:
			out = "," + out
		out = s[i] + out
		cnt += 1
	return ("-" + out) if n < 0 else out


func _show_toast(msg: String) -> void:
	if toast_lbl != null:
		toast_lbl.text = msg
		_toast_timer = 5.5
