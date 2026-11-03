extends SceneTree

var failures := 0

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	var settings = root.get_node("AudioSettings")
	var original_path: String = settings.settings_path
	var test_path := "user://audio-settings-test-%d.cfg" % Time.get_ticks_usec()
	settings.settings_path = test_path
	settings.load_settings()
	_check(not settings.music_muted and not settings.sounds_muted, "First launch enables both audio groups.")
	_check(is_equal_approx(settings.music_volume, 1.0) and is_equal_approx(settings.sounds_volume, 1.0), "Missing volume preferences default to 100 percent.")
	var music_bus := AudioServer.get_bus_index(&"Music")
	var sfx_bus := AudioServer.get_bus_index(&"SFX")
	var ui_bus := AudioServer.get_bus_index(&"UI")
	_check(music_bus >= 0 and sfx_bus >= 0 and ui_bus >= 0, "Music, SFX and UI audio buses exist.")
	_check(AudioServer.get_bus_send(ui_bus) == &"SFX", "Interface sounds are part of the effects mute group.")
	var master_muted := AudioServer.is_bus_mute(AudioServer.get_bus_index(&"Master"))
	var master_volume := AudioServer.get_bus_volume_db(AudioServer.get_bus_index(&"Master"))
	var legacy := ConfigFile.new()
	legacy.set_value("audio", "music_muted", true)
	legacy.set_value("audio", "sounds_muted", false)
	legacy.save(test_path)
	settings.load_settings()
	_check(settings.music_muted and not settings.sounds_muted and is_equal_approx(settings.music_volume, 1.0) and is_equal_approx(settings.sounds_volume, 1.0), "Older mute-only preferences keep their flags and default both levels to 100 percent.")
	settings.set_music_muted(false)
	_check(settings.set_music_volume(0.35) == OK, "Music volume saves successfully.")
	_check(is_equal_approx(AudioServer.get_bus_volume_linear(music_bus), 0.35) and is_equal_approx(AudioServer.get_bus_volume_linear(sfx_bus), 1.0), "Music gain changes immediately and independently of effects.")
	settings.set_sounds_volume(0.0)
	_check(is_zero_approx(AudioServer.get_bus_volume_linear(sfx_bus)) and not root.get_node("Sfx").play(&"ui_click"), "Zero volume is silent and does not start new effect voices.")
	settings.set_sounds_volume(0.6)
	_check(is_equal_approx(AudioServer.get_bus_volume_linear(sfx_bus), 0.6) and is_equal_approx(AudioServer.get_bus_volume_linear(music_bus), 0.35), "Effects gain changes without altering music.")
	_check(is_equal_approx(AudioServer.get_bus_volume_linear(ui_bus), 1.0), "Interface audio inherits effects gain once, without double attenuation.")
	settings.set_music_volume(1.5)
	settings.set_sounds_volume(-0.5)
	_check(is_equal_approx(settings.music_volume, 1.0) and is_zero_approx(settings.sounds_volume), "Volume preferences are clamped to their supported range.")
	settings.set_music_volume(0.35)
	settings.set_sounds_volume(0.6)
	_check(settings.set_music_muted(true) == OK, "Music preferences save successfully.")
	_check(AudioServer.is_bus_mute(music_bus) and not AudioServer.is_bus_mute(sfx_bus), "Muting music leaves sound effects enabled.")
	_check(settings.set_sounds_muted(true) == OK, "Sound preferences save successfully.")
	_check(AudioServer.is_bus_mute(sfx_bus) and AudioServer.is_bus_mute(music_bus), "Both groups can be muted independently.")
	_check(AudioServer.is_bus_mute(AudioServer.get_bus_index(&"Master")) == master_muted, "Audio preferences do not mute the master bus.")
	settings.music_muted = false
	settings.sounds_muted = false
	settings.music_volume = 1.0
	settings.sounds_volume = 1.0
	settings.load_settings()
	_check(settings.music_muted and settings.sounds_muted, "Reloading preferences restores both saved mute states.")
	_check(is_equal_approx(settings.music_volume, 0.35) and is_equal_approx(settings.sounds_volume, 0.6), "Reloading restores the independent saved volumes while muted.")
	_check(is_equal_approx(AudioServer.get_bus_volume_db(AudioServer.get_bus_index(&"Master")), master_volume), "Group volume settings leave the master volume unchanged.")
	var bus_count := AudioServer.bus_count
	settings.apply_settings()
	_check(AudioServer.bus_count == bus_count, "Reapplying settings reuses the existing buses.")
	for voice in root.get_node("Sfx").players:
		_check(voice.bus in [&"SFX", &"UI"], "Real sound-effect voices are routed away from Master.")
	var menu = load("res://ui/main_menu/main_menu.tscn").instantiate()
	# This test exercises settings/navigation, without starting video or weather.
	menu.get_node("Background").battlefield = false
	root.add_child(menu)
	menu.setup({"exists": false, "ok": false})
	menu.get_node("%SettingsButton").pressed.emit()
	await process_frame
	var panel = menu.settings_panel
	_check(is_instance_valid(panel) and panel.is_visible_in_tree(), "Main menu SETTINGS opens the audio panel.")
	_check(panel.get_node("%MusicButton").button_pressed and panel.get_node("%SoundsButton").button_pressed, "The panel shows saved mute preferences.")
	_check(panel.get_node("%MusicVolumeSlider").value == 35.0 and panel.get_node("%SoundsVolumeSlider").value == 60.0, "The sliders display saved volume values.")
	panel.get_node("%MusicButton").set_pressed(false)
	_check(not settings.music_muted and settings.sounds_muted and not AudioServer.is_bus_mute(music_bus), "The music toggle applies immediately without changing effects.")
	_check(panel.get_node("%MusicButton").text == "ON" and panel.get_node("%SoundsButton").text == "MUTED", "Toggle captions explain the current audio states.")
	_check(is_equal_approx(AudioServer.get_bus_volume_linear(music_bus), 0.35), "Unmuting restores the chosen loudness instead of resetting it.")
	panel.get_node("%MusicVolumeSlider").value = 25.0
	_check(is_equal_approx(settings.music_volume, 0.25) and panel.get_node("%MusicVolumeValue").text == "25%", "The music slider updates actual gain and its percent caption.")
	panel.get_node("%SoundsVolumeSlider").value = 45.0
	_check(is_equal_approx(settings.sounds_volume, 0.45) and settings.sounds_muted and AudioServer.is_bus_mute(sfx_bus), "Adjusting a muted group preserves mute while changing its remembered level.")
	panel.get_node("%BackButton").pressed.emit()
	await process_frame
	_check(menu.settings_panel == null and not paused, "Back closes settings and returns to the unpaused main menu.")
	menu.get_node("%SettingsButton").pressed.emit()
	await process_frame
	_check(not menu.settings_panel.get_node("%MusicButton").button_pressed, "Reopening settings keeps the latest choice.")
	_check(menu.settings_panel.get_node("%MusicVolumeSlider").value == 25.0 and menu.settings_panel.get_node("%SoundsVolumeValue").text == "45%", "Reopening settings restores both slider values and captions.")
	menu.settings_panel.close()
	menu.free()
	await process_frame
	var pause_menu = load("res://ui/game_menu/game_menu.tscn").instantiate()
	root.add_child(pause_menu)
	var resumes := [0]
	pause_menu.resume_requested.connect(func() -> void: resumes[0] += 1)
	paused = true
	pause_menu.get_node("%SettingsButton").pressed.emit()
	await process_frame
	_check(is_instance_valid(pause_menu.settings_panel) and paused, "Settings opens while the game remains paused.")
	pause_menu.settings_panel.get_node("%SoundsButton").set_pressed(false)
	_check(not settings.sounds_muted and not AudioServer.is_bus_mute(sfx_bus), "Sound controls remain functional while the game is paused.")
	pause_menu.settings_panel.get_node("%SoundsVolumeSlider").value = 10.0
	_check(is_equal_approx(AudioServer.get_bus_volume_linear(sfx_bus), 0.1) and is_equal_approx(AudioServer.get_bus_volume_linear(music_bus), 0.25), "Volume sliders work independently during pause.")
	var escape := InputEventAction.new()
	escape.action = &"pause"
	escape.pressed = true
	Input.parse_input_event(escape)
	await process_frame
	_check(pause_menu.settings_panel == null and paused and resumes[0] == 0, "Escape closes only settings, keeping the pause menu and paused battle.")
	paused = false
	pause_menu.free()
	await process_frame
	settings.settings_path = original_path
	settings.load_settings()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(test_path))
	if failures == 0:
		print("Audio settings tests passed: independent Music/SFX gain, zero volume, mute preservation, persistence, sliders/percent captions, paused controls and Escape navigation.")
	quit(1 if failures else 0)

func _check(condition: bool, message: String) -> void:
	if not condition:
		failures += 1
		push_error(message)
