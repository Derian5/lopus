extends Control

## One presentation-only warning when escalation starts. Timings use real seconds
## so accelerated battles still leave time to read the message.
const TEXT := "ВРАГИ УСИЛЯЮТСЯ"
var animation: Tween


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	resized.connect(func() -> void: pivot_offset = size * 0.5)
	reset()


func show_warning() -> void:
	reset()
	show()
	pivot_offset = size * 0.5
	scale = Vector2.ONE * 0.96
	animation = create_tween().set_ignore_time_scale(true)
	animation.set_parallel(true)
	animation.tween_property(self, "modulate:a", 1.0, 0.7).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	animation.tween_property(self, "scale", Vector2.ONE, 0.7).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	animation.chain().tween_interval(2.0)
	animation.chain().tween_property(self, "modulate:a", 0.0, 1.1).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN)
	animation.chain().tween_callback(hide)


func pause_animation(paused: bool) -> void:
	if animation != null and animation.is_valid():
		if paused:
			animation.pause()
		else:
			animation.play()


func reset() -> void:
	if animation != null and animation.is_valid():
		animation.kill()
	animation = null
	modulate.a = 0.0
	scale = Vector2.ONE
	hide()


func _draw() -> void:
	# Soft dark ribbon with tapered amber rules; no rectangle over the scenery.
	for index in 48:
		var x := size.x * index / 48.0
		var u := (index + 0.5) / 48.0
		var fade := pow(sin(u * PI), 1.4)
		draw_rect(Rect2(x, 4.0, size.x / 48.0 + 1.0, size.y - 8.0), Color(0.045, 0.012, 0.009, 0.72 * fade))
		var line := Color(0.94, 0.51, 0.22, 0.65 * fade)
		draw_line(Vector2(x, 5), Vector2(x + size.x / 48.0, 5), line, 1.0)
		draw_line(Vector2(x, size.y - 5), Vector2(x + size.x / 48.0, size.y - 5), line, 1.0)
	# Lora (the regular UI font) includes Cyrillic, unlike the display-heading font.
	var font := get_theme_font(&"font", &"Label")
	var baseline := Vector2(28.0, size.y * 0.5 + 11.0)
	draw_string_outline(font, baseline, TEXT, HORIZONTAL_ALIGNMENT_CENTER, size.x - 56.0, 32, 4, Color(0.06, 0.015, 0.01, 0.95))
	draw_string(font, baseline, TEXT, HORIZONTAL_ALIGNMENT_CENTER, size.x - 56.0, 32, Color(1.0, 0.77, 0.48))
