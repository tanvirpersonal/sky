class_name VABStageDnD
extends RefCounted

## KSP-style Drag-and-Drop Staging Helpers (zero per-frame cost, pure Godot Control DnD).


class StageDragRow extends HBoxContainer:
	var item_uid: int = -1
	var item_sym_group: int = -1
	var item_stage: int = 0
	var drag_label: String = ""
	var drag_icon: Texture2D = null

	func _get_drag_data(_at_position: Vector2) -> Variant:
		var preview := PanelContainer.new()
		preview.add_theme_stylebox_override("panel", UITheme.panel_style(Color(0.10, 0.20, 0.32, 0.94), Color(0.45, 0.85, 1.0, 0.95), 5, 1, 5))
		var h := HBoxContainer.new()
		h.add_theme_constant_override("separation", 6)
		preview.add_child(h)
		if drag_icon != null:
			var tr := TextureRect.new()
			tr.texture = drag_icon
			tr.custom_minimum_size = Vector2(22, 22)
			tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
			h.add_child(tr)
		h.add_child(UITheme.make_label(drag_label, 13, Color(0.95, 0.98, 1.0)))
		set_drag_preview(preview)
		return {
			"kind": "vab_stage_item",
			"uid": item_uid,
			"sym_group": item_sym_group,
			"from_stage": item_stage,
		}


class StageDropCard extends PanelContainer:
	var target_stage: int = 0
	var on_drop_cb: Callable

	func _can_drop_data(_at_position: Vector2, data: Variant) -> bool:
		return typeof(data) == TYPE_DICTIONARY and data.get("kind", "") == "vab_stage_item"

	func _drop_data(_at_position: Vector2, data: Variant) -> void:
		if on_drop_cb.is_valid():
			on_drop_cb.call(int(data["uid"]), int(data["sym_group"]), target_stage)
