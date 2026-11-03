extends Control

signal closed

var audio_settings: Node


func _ready() -> void:
	audio_settings = get_node("/root/AudioSettings")
	audio_settings.settings_changed.connect(_refresh)
	%MusicButton.toggled.connect(_on_music_toggled)
	%SoundsButton.toggled.connect(_on_sounds_toggled)
	%MusicVolumeSlider.value_changed.connect(_on_music_volume_changed)
	%SoundsVolumeSlider.value_changed.connect(_on_sounds_volume_changed)
	%BackButton.pressed.connect(close)
	_refresh()
	%BackButton.grab_focus()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("pause"):
		get_viewport().set_input_as_handled()
		close()


func close() -> void:
	hide()
	closed.emit()
	queue_free()


func _refresh() -> void:
	%MusicButton.set_pressed_no_signal(audio_settings.music_muted)
	%MusicButton.text = "MUTED" if audio_settings.music_muted else "ON"
	%SoundsButton.set_pressed_no_signal(audio_settings.sounds_muted)
	%SoundsButton.text = "MUTED" if audio_settings.sounds_muted else "ON"
	%MusicVolumeSlider.set_value_no_signal(audio_settings.music_volume * 100.0)
	%SoundsVolumeSlider.set_value_no_signal(audio_settings.sounds_volume * 100.0)
	%MusicVolumeValue.text = "%d%%" % roundi(audio_settings.music_volume * 100.0)
	%SoundsVolumeValue.text = "%d%%" % roundi(audio_settings.sounds_volume * 100.0)


func _on_music_toggled(muted: bool) -> void:
	_show_save_result(audio_settings.set_music_muted(muted))


func _on_sounds_toggled(muted: bool) -> void:
	_show_save_result(audio_settings.set_sounds_muted(muted))


func _on_music_volume_changed(percent: float) -> void:
	_show_save_result(audio_settings.set_music_volume(percent / 100.0))


func _on_sounds_volume_changed(percent: float) -> void:
	_show_save_result(audio_settings.set_sounds_volume(percent / 100.0))


func _show_save_result(error: Error) -> void:
	%Status.text = "" if error == OK else "Audio changed, but settings could not be saved: %s" % error_string(error)
	%Status.visible = error != OK
