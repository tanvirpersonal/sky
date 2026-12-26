extends Node

## Global persistent game state across VAB & Flight scenes:
## active rocket blueprint, science points, discovered planet milestones, saved rockets.

const SAVE_DIR: String = "user://rockets"
const SUBASSEMBLY_DIR: String = "user://subassemblies"
const PROGRESS_PATH: String = "user://space_program_progress.json"

var active_blueprint: Dictionary = {}
var quality_preset_index: int = 2 # 0=Low, 1=Medium, 2=High, 3=Ultra
const GFX_PATH: String = "user://graphics.cfg"
var science_points: float = 0.0
var milestones: Dictionary = {} # key -> true (e.g. "orbit_terra", "land_luna", "land_ares")
var completed_scans: Dictionary = {} # key -> true
var target_body_id: String = "luna"


func _ready() -> void:
	DirAccess.make_dir_recursive_absolute(SAVE_DIR)
	DirAccess.make_dir_recursive_absolute(SUBASSEMBLY_DIR)
	_load_progress()
	_load_quality()
	if active_blueprint.is_empty():
		var presets := PartCatalog.get_presets()
		# Start with Kerbal-X Explorer (matches the twin-booster rocket in the Reference Image!)
		active_blueprint = presets[0].duplicate(true)


# The player's choice is remembered; a first run on a built-in GPU starts at Medium
func _load_quality() -> void:
	var cfg := ConfigFile.new()
	var fallback := 1 if RenderingServer.get_video_adapter_type() == RenderingDevice.DEVICE_TYPE_INTEGRATED_GPU else 2
	quality_preset_index = fallback
	if cfg.load(GFX_PATH) == OK:
		quality_preset_index = clampi(int(cfg.get_value("graphics", "preset", fallback)), 0, 3)


func set_quality(index: int) -> void:
	quality_preset_index = clampi(index, 0, 3)
	var cfg := ConfigFile.new()
	cfg.set_value("graphics", "preset", quality_preset_index)
	cfg.save(GFX_PATH)


# Anti-aliasing and 3D resolution, shared by every scene
func apply_render_scale(vp: Viewport, preset: int) -> void:
	if vp == null:
		return
	vp.msaa_3d = [Viewport.MSAA_DISABLED, Viewport.MSAA_2X, Viewport.MSAA_2X, Viewport.MSAA_4X][preset]
	vp.scaling_3d_mode = Viewport.SCALING_3D_MODE_FSR if preset == 0 else Viewport.SCALING_3D_MODE_BILINEAR
	vp.scaling_3d_scale = 0.77 if preset == 0 else 1.0


func launch_rocket(blueprint: Dictionary) -> void:
	active_blueprint = blueprint.duplicate(true)
	get_tree().change_scene_to_file("res://scenes/flight.tscn")


func return_to_vab() -> void:
	get_tree().change_scene_to_file("res://scenes/vab.tscn")


func open_main_menu() -> void:
	get_tree().change_scene_to_file("res://scenes/main_menu.tscn")


func save_subassembly(sub_name: String, sub_data: Dictionary) -> bool:
	var clean := sub_name.strip_edges().replace("/", "_").replace("\\", "_")
	if clean.is_empty():
		clean = "Subassembly"
	var path := "%s/%s.json" % [SUBASSEMBLY_DIR, clean]
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return false
	f.store_string(JSON.stringify(sub_data, "  "))
	f.close()
	return true


func list_subassemblies() -> Array[String]:
	var out: Array[String] = []
	var d := DirAccess.open(SUBASSEMBLY_DIR)
	if d == null:
		return out
	d.list_dir_begin()
	var fn := d.get_next()
	while fn != "":
		if not d.current_is_dir() and fn.ends_with(".json"):
			out.append(fn.trim_suffix(".json"))
		fn = d.get_next()
	d.list_dir_end()
	out.sort()
	return out


func load_subassembly(sub_name: String) -> Dictionary:
	var path := "%s/%s.json" % [SUBASSEMBLY_DIR, sub_name]
	if not FileAccess.file_exists(path):
		return {}
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(path))
	return parsed if parsed is Dictionary else {}


func delete_subassembly(sub_name: String) -> void:
	var path := "%s/%s.json" % [SUBASSEMBLY_DIR, sub_name]
	if FileAccess.file_exists(path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(path))


func award_milestone(key: String, title: String, reward: float) -> bool:
	if milestones.has(key):
		return false
	milestones[key] = {"title": title, "reward": reward}
	science_points += reward
	_save_progress()
	return true


func record_science_scan(key: String, reward: float) -> float:
	if completed_scans.has(key):
		return 0.0
	completed_scans[key] = true
	science_points += reward
	_save_progress()
	return reward


func save_blueprint(bp_name: String, blueprint: Dictionary) -> bool:
	var clean_name := bp_name.strip_edges().replace("/", "_").replace("\\", "_")
	if clean_name.is_empty():
		clean_name = "Custom Rocket"
	var data := blueprint.duplicate(true)
	data["name"] = clean_name
	var path := "%s/%s.json" % [SAVE_DIR, clean_name]
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return false
	f.store_string(JSON.stringify(data, "  "))
	f.close()
	return true


func list_saved_blueprints() -> Array[String]:
	var out: Array[String] = []
	var d := DirAccess.open(SAVE_DIR)
	if d == null:
		return out
	d.list_dir_begin()
	var fn := d.get_next()
	while fn != "":
		if not d.current_is_dir() and fn.ends_with(".json"):
			out.append(fn.trim_suffix(".json"))
		fn = d.get_next()
	d.list_dir_end()
	out.sort()
	return out


func load_saved_blueprint(bp_name: String) -> Dictionary:
	var path := "%s/%s.json" % [SAVE_DIR, bp_name]
	if not FileAccess.file_exists(path):
		return {}
	var txt := FileAccess.get_file_as_string(path)
	var parsed = JSON.parse_string(txt)
	if parsed is Dictionary:
		return parsed
	return {}


func _save_progress() -> void:
	var f := FileAccess.open(PROGRESS_PATH, FileAccess.WRITE)
	if f == null:
		return
	f.store_string(JSON.stringify({
		"science_points": science_points,
		"milestones": milestones,
		"completed_scans": completed_scans,
	}, "  "))
	f.close()


func _load_progress() -> void:
	if not FileAccess.file_exists(PROGRESS_PATH):
		return
	var txt := FileAccess.get_file_as_string(PROGRESS_PATH)
	var parsed = JSON.parse_string(txt)
	if parsed is Dictionary:
		science_points = float(parsed.get("science_points", 0.0))
		milestones = parsed.get("milestones", {})
		completed_scans = parsed.get("completed_scans", {})
