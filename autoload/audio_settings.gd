extends Node

## Application preferences, separate from run saves. Access by node path so CLI
## scripts can compile before autoload names are registered.
signal settings_changed

var settings_path := "user://settings.cfg"
var music_muted := false
var sounds_muted := false
## Linear gain, 0..1. Mute is separate so it preserves the preferred loudness.
var music_volume := 1.0
var sounds_volume := 1.0
var _config := ConfigFile.new()


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	load_settings()


func load_settings() -> void:
	_config = ConfigFile.new()
	_config.load(settings_path)
	var music: Variant = _config.get_value("audio", "music_muted", false)
	var sounds: Variant = _config.get_value("audio", "sounds_muted", false)
	music_muted = music if music is bool else false
	sounds_muted = sounds if sounds is bool else false
	music_volume = _volume_value(_config.get_value("audio", "music_volume", 1.0))
	sounds_volume = _volume_value(_config.get_value("audio", "sounds_volume", 1.0))
	apply_settings()
	settings_changed.emit()


func set_music_muted(value: bool) -> Error:
	music_muted = value
	return _save_and_apply()


func set_sounds_muted(value: bool) -> Error:
	sounds_muted = value
	return _save_and_apply()


func set_music_volume(value: float) -> Error:
	music_volume = _volume_value(value)
	return _save_and_apply()


func set_sounds_volume(value: float) -> Error:
	sounds_volume = _volume_value(value)
	return _save_and_apply()


func _volume_value(value: Variant) -> float:
	if typeof(value) in [TYPE_INT, TYPE_FLOAT] and is_finite(float(value)):
		return clampf(float(value), 0.0, 1.0)
	return 1.0


func apply_settings() -> void:
	# The project bus layout supplies these normally; standalone tools may have
	# replaced it. Reuse existing buses without creating duplicate groups.
	for name: StringName in [&"Music", &"SFX", &"UI"]:
		if AudioServer.get_bus_index(name) < 0:
			AudioServer.add_bus()
			var index := AudioServer.bus_count - 1
			AudioServer.set_bus_name(index, name)
			AudioServer.set_bus_send(index, &"Master")
	AudioServer.set_bus_send(AudioServer.get_bus_index(&"UI"), &"SFX")
	AudioServer.set_bus_mute(AudioServer.get_bus_index(&"Music"), music_muted)
	AudioServer.set_bus_mute(AudioServer.get_bus_index(&"SFX"), sounds_muted)
	AudioServer.set_bus_volume_linear(AudioServer.get_bus_index(&"Music"), music_volume)
	AudioServer.set_bus_volume_linear(AudioServer.get_bus_index(&"SFX"), sounds_volume)


func _save_and_apply() -> Error:
	apply_settings()
	_config.set_value("audio", "music_muted", music_muted)
	_config.set_value("audio", "sounds_muted", sounds_muted)
	_config.set_value("audio", "music_volume", music_volume)
	_config.set_value("audio", "sounds_volume", sounds_volume)
	var error := _config.save(settings_path)
	settings_changed.emit()
	return error
