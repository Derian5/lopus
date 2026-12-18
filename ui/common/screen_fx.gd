class_name ScreenFx
extends RefCounted

## Key-moment accents over the whole window (presentation only): a coloured flash and,
## its sound through the Sfx autoload (res://audio/sfx/<moment>.ogg).
## Moments: &"battle_start", &"victory", &"defeat", &"betrayal".

const MOMENTS := {
	&"battle_start": {"color": Color(1.0, 0.86, 0.6), "strength": 0.32, "duration": 0.55, "additive": true},
	&"victory": {"color": Color(1.0, 0.8, 0.42), "strength": 0.45, "duration": 0.9, "additive": true},
	&"defeat": {"color": Color(0.5, 0.04, 0.02), "strength": 0.5, "duration": 1.1, "additive": false},
	&"betrayal": {"color": Color(0.85, 0.05, 0.03), "strength": 0.55, "duration": 0.7, "additive": false},
}
const FLASH_LAYER := 90


static func key_moment(anchor: Node, moment: StringName) -> void:
	if anchor == null or not anchor.is_inside_tree() or DisplayServer.get_name() == "headless":
		return
	var settings: Dictionary = MOMENTS.get(moment, {})
	if settings.is_empty():
		return
	flash(anchor, settings.color, settings.strength, settings.duration, settings.additive)
	_play_sound(anchor, moment)


static func flash(anchor: Node, color: Color, strength: float, duration: float, additive := true) -> void:
	var tree := anchor.get_tree()
	var layer := CanvasLayer.new()
	layer.layer = FLASH_LAYER
	var rect := ColorRect.new()
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	rect.color = Color(color, strength)
	if additive:
		var material := CanvasItemMaterial.new()
		material.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
		rect.material = material
	layer.add_child(rect)
	tree.root.add_child(layer)
	var tween := rect.create_tween()
	tween.set_ignore_time_scale(true)
	tween.tween_property(rect, "color:a", 0.0, duration).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tween.tween_callback(layer.queue_free)


static func _play_sound(_anchor: Node, moment: StringName) -> void:
	GameSfx.play(moment)


## Screen change: the new screen fades in while settling from a slight zoom.
## Animate opacity only, keeping layout and pointer targets stable across fast tab changes.
static func reveal(panel: Control) -> void:
	if not panel.is_visible_in_tree() or DisplayServer.get_name() == "headless":
		return
	var previous := panel.get_meta("reveal_tween") as Tween if panel.has_meta("reveal_tween") else null
	if previous != null and previous.is_valid():
		previous.kill()
	var tween := panel.create_tween()
	panel.set_meta("reveal_tween", tween)
	tween.tween_property(panel, "modulate:a", 1.0, 0.20).from(0.42).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)


static func enter_screen(screen: Control) -> void:
	screen.modulate.a = 0.0
	var tween := screen.create_tween().set_parallel(true).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	tween.tween_property(screen, "modulate:a", 1.0, 0.26)
	if DisplayServer.get_name() == "headless":
		return
	var size := screen.get_parent_area_size() if screen.get_parent() is Control else screen.size
	screen.pivot_offset = size * 0.5
	screen.scale = Vector2.ONE * 1.035
	tween.tween_property(screen, "scale", Vector2.ONE, 0.42).set_trans(Tween.TRANS_CUBIC)
