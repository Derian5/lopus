extends Control


signal resume_requested
signal main_menu_requested
signal quit_requested

const SETTINGS_SCENE := preload("res://ui/settings/audio_settings_panel.tscn")
var settings_panel: Control


func _ready() -> void:
	get_viewport().gui_release_focus()


func _unhandled_input(event: InputEvent) -> void:
	if is_instance_valid(settings_panel):
		return
	if event.is_action_pressed("pause"):
		get_viewport().set_input_as_handled()
		resume_requested.emit()


func _on_resume_button_pressed() -> void:
	resume_requested.emit()


func _on_main_menu_button_pressed() -> void:
	main_menu_requested.emit()


func _on_quit_button_pressed() -> void:
	quit_requested.emit()


func _on_settings_button_pressed() -> void:
	if is_instance_valid(settings_panel):
		return
	settings_panel = SETTINGS_SCENE.instantiate()
	settings_panel.closed.connect(_on_settings_closed)
	add_child(settings_panel)


func _on_settings_closed() -> void:
	settings_panel = null
	%SettingsButton.grab_focus()
