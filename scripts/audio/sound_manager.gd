extends Node

## Audio manager for procedural rocket engine roar (dynamic pitch & volume),
## stage separation, parachute deploy, landing gear servo, science chime, UI click, and explosion.

var _sfx_players: Array[AudioStreamPlayer] = []
var _engine_player: AudioStreamPlayer
var _streams: Dictionary = {}
var _target_engine_vol: float = -80.0
var _target_engine_pitch: float = 0.85


func _ready() -> void:
	_load_streams()
	for i in range(6):
		var p := AudioStreamPlayer.new()
		p.bus = "Master"
		add_child(p)
		_sfx_players.append(p)

	_engine_player = AudioStreamPlayer.new()
	_engine_player.bus = "Master"
	_engine_player.volume_db = -80.0
	if _streams.has("engine_loop"):
		_engine_player.stream = _streams["engine_loop"]
	add_child(_engine_player)


func _load_streams() -> void:
	var files := {
		"engine_loop": "res://assets/audio/engine_roar.wav",
		"stage":       "res://assets/audio/stage_clunk.wav",
		"chute":       "res://assets/audio/chute_whoosh.wav",
		"gear":        "res://assets/audio/gear_servo.wav",
		"science":     "res://assets/audio/science_chime.wav",
		"click":       "res://assets/audio/ui_click.wav",
		"explosion":   "res://assets/audio/explosion.wav",
		"landed":      "res://assets/audio/mission_fanfare.wav",
		"wormhole":    "res://assets/audio/wormhole_transit.wav",
	}
	for key in files:
		var path: String = files[key]
		if ResourceLoader.exists(path):
			var st = load(path)
			if st != null:
				_streams[key] = st


func _process(delta: float) -> void:
	if _engine_player == null or _engine_player.stream == null:
		return
	if _target_engine_vol > -55.0:
		if not _engine_player.playing:
			_engine_player.play()
		_engine_player.volume_db = lerpf(_engine_player.volume_db, _target_engine_vol, minf(delta * 10.0, 1.0))
		_engine_player.pitch_scale = lerpf(_engine_player.pitch_scale, _target_engine_pitch, minf(delta * 8.0, 1.0))
	else:
		_engine_player.volume_db = lerpf(_engine_player.volume_db, -80.0, minf(delta * 12.0, 1.0))
		if _engine_player.playing and _engine_player.volume_db < -62.0:
			_engine_player.stop()


func set_engine_thrust(normalized_thrust: float, atmo_density: float) -> void:
	var t := clampf(normalized_thrust, 0.0, 1.5)
	if t <= 0.01:
		_target_engine_vol = -80.0
		return
	# Slightly muffled in vacuum like KSP, fuller roar in atmosphere
	var atmo_factor: float = clampf(0.45 + 0.55 * clampf(atmo_density, 0.0, 1.0), 0.45, 1.0)
	_target_engine_vol = lerpf(-22.0, -5.0, clampf(t, 0.0, 1.0)) * (1.0 / atmo_factor)
	_target_engine_vol = clampf(_target_engine_vol, -28.0, -4.0)
	_target_engine_pitch = 0.65 + clampf(t, 0.0, 1.2) * 0.55


func stop_engine() -> void:
	_target_engine_vol = -80.0
	if _engine_player != null and _engine_player.playing:
		_engine_player.stop()


func play_sfx(key: String, volume_db: float = -6.0, pitch: float = 1.0) -> void:
	if not _streams.has(key):
		return
	for p in _sfx_players:
		if not p.playing:
			p.stream = _streams[key]
			p.volume_db = volume_db
			p.pitch_scale = pitch
			p.play()
			return
	_sfx_players[0].stream = _streams[key]
	_sfx_players[0].volume_db = volume_db
	_sfx_players[0].pitch_scale = pitch
	_sfx_players[0].play()
