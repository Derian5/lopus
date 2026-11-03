extends Control


signal new_game_requested
signal continue_requested
signal quit_requested

const DESIGN_SIZE := Vector2(1920.0, 1080.0)
const SETTINGS_SCENE := preload("res://ui/settings/audio_settings_panel.tscn")
const BACKGROUND_ATLAS := preload("res://graphics/ui/atlas_ui.png")
const BADGE_REGIONS := [
	Rect2(18, 432, 77, 92), Rect2(99, 432, 77, 92), Rect2(180, 432, 77, 92),
	Rect2(261, 432, 77, 92), Rect2(342, 432, 77, 92), Rect2(425, 432, 77, 92),
	Rect2(508, 432, 77, 92),
]

var save_exists := false
var settings_panel: Control


func _ready() -> void:
	_build_atlas_backdrop()
	resized.connect(_apply_design_scale)
	_apply_design_scale()
	%DebugBadge.visible = get_node("/root/DevMode").enabled
	if %ContinueButton.disabled:
		%NewGameButton.grab_focus()
	else:
		%ContinueButton.grab_focus()


func setup(save_probe: Dictionary) -> void:
	save_exists = bool(save_probe.get("exists", false))
	%ContinueButton.disabled = not bool(save_probe.get("ok", false))
	# Only problems are worth a line of text; a loadable save speaks through the Continue button.
	%StatusLabel.text = String(save_probe.get("status_override", ""))
	if bool(save_probe.get("ok", false)) and bool(save_probe.get("recovered", false)):
		%StatusLabel.text = String(save_probe.get("status_override", save_probe.message))
	if not bool(save_probe.get("ok", false)) and save_exists:
		%StatusLabel.text = "%s\nStart a New Game to replace this save." % save_probe.get("status_override", save_probe.get("message", "Save cannot be loaded."))
	if not %ContinueButton.disabled:
		%ContinueButton.grab_focus()


func _on_new_game_button_pressed() -> void:
	new_game_requested.emit()


func _on_continue_button_pressed() -> void:
	continue_requested.emit()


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


## The seven Sins hang as banners across the hall; the middle ones are partly hidden
## behind the menu panel, their emblems above it.
const SIN_COLORS := [
	Color(0.86, 0.62, 0.16), Color(0.5, 0.24, 0.9), Color(0.82, 0.12, 0.12),
	Color(0.18, 0.72, 0.24), Color(0.16, 0.46, 0.88), Color(0.92, 0.46, 0.12),
	Color(0.9, 0.22, 0.5),
]
const BANNER_SPACING := 262.0
const BANNER_LENGTHS := [800.0, 720.0, 600.0, 560.0, 600.0, 720.0, 800.0]


func _build_atlas_backdrop() -> void:
	for index in BADGE_REGIONS.size():
		var banner := SinBanner.new()
		banner.name = "SinBanner%d" % index
		banner.position = Vector2(960.0 + (index - 3) * BANNER_SPACING, 14.0)
		banner.cloth_color = SIN_COLORS[index]
		banner.cloth_length = BANNER_LENGTHS[index]
		banner.emblem = _atlas_texture(BADGE_REGIONS[index])
		banner.phase = index * 1.37
		%BannerLayer.add_child(banner)


func _apply_design_scale() -> void:
	if not is_node_ready():
		return
	var factor := minf(size.x / DESIGN_SIZE.x, size.y / DESIGN_SIZE.y)
	%DesignRoot.scale = Vector2.ONE * factor
	%DesignRoot.position = (size - DESIGN_SIZE * factor) * 0.5


func _atlas_texture(region: Rect2) -> AtlasTexture:
	var texture := AtlasTexture.new()
	texture.atlas = BACKGROUND_ATLAS
	texture.region = region
	return texture
