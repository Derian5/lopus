extends Node


const BUTTON_MOTION_SCRIPT := preload("res://ui/common/button_motion.gd")


func _ready() -> void:
	get_tree().node_added.connect(_on_node_added)
	for node in get_tree().root.find_children("*", "BaseButton", true, false):
		_queue_button(node)


func _on_node_added(node: Node) -> void:
	if node is BaseButton:
		_queue_button(node)


func _queue_button(button: BaseButton) -> void:
	call_deferred("_attach_motion", button)


func _attach_motion(candidate) -> void:
	if not is_instance_valid(candidate) or not candidate is BaseButton:
		return
	var button := candidate as BaseButton
	if not button.is_inside_tree():
		return
	_attach_sound(button)
	if button.has_meta("disable_auto_motion"):
		return
	for child in button.get_children():
		if child.get_script() == BUTTON_MOTION_SCRIPT:
			return
	var motion := BUTTON_MOTION_SCRIPT.new()
	motion.name = "AutoButtonMotion"
	motion.hover_scale = 1.025
	motion.pressed_scale = 0.975
	button.add_child(motion)


## Every button clicks: toggles (tabs) swish, primary buttons clunk with a bell, the
## rest click; hovering ticks softly. Meta "sfx" names another sound, "sfx_silent"
## mutes the press (the screen plays its own sound for it).
func _attach_sound(button: BaseButton) -> void:
	if button.has_meta("sfx_attached"):
		return
	button.set_meta("sfx_attached", true)
	button.pressed.connect(_on_button_pressed.bind(button))
	button.mouse_entered.connect(_on_button_hovered.bind(button))


func _on_button_pressed(button: BaseButton) -> void:
	if not is_instance_valid(button) or button.has_meta("sfx_silent"):
		return
	var sound: StringName = &"ui_click"
	if button.has_meta("sfx"):
		sound = StringName(button.get_meta("sfx"))
	elif button.toggle_mode:
		sound = &"ui_tab"
	elif button is Button and (button as Button).theme_type_variation == &"PrimaryButton":
		sound = &"ui_confirm"
	GameSfx.play(sound)


func _on_button_hovered(button: BaseButton) -> void:
	if is_instance_valid(button) and not button.disabled and not button.has_meta("sfx_silent"):
		GameSfx.play(&"ui_hover")
