extends Control
## A glowing frame that slams in around another control and keeps pulsing, to show the
## player what still needs doing (Management pre-battle check). Purely visual: ignores the
## mouse, follows the target while it scrolls and removes itself after `lifetime`, when the
## target disappears or when `dismiss()` is called.

var target: Control
var colour := Color(1.0, 0.5, 0.22)
var lifetime := 7.0
var time := 0.0
var label := ""
const MARGIN := 34.0
const INTRO := 0.32


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	top_level = true
	z_index = 200
	_follow()


func dismiss() -> void:
	var fade := create_tween()
	fade.tween_property(self, "modulate:a", 0.0, 0.2)
	fade.tween_callback(queue_free)
	set_process(false)


func _process(delta: float) -> void:
	time += delta
	if not is_instance_valid(target) or not target.is_visible_in_tree() or time > lifetime:
		queue_free()
		return
	if time > lifetime - 0.6:
		modulate.a = clampf((lifetime - time) / 0.6, 0.0, 1.0)
	_follow()
	queue_redraw()


func _follow() -> void:
	if not is_instance_valid(target):
		return
	var rect := target.get_global_rect()
	global_position = rect.position - Vector2(MARGIN, MARGIN)
	size = rect.size + Vector2(MARGIN, MARGIN) * 2.0


func _draw() -> void:
	var inner := Rect2(Vector2(MARGIN, MARGIN), size - Vector2(MARGIN, MARGIN) * 2.0)
	var intro := clampf(time / INTRO, 0.0, 1.0)
	var ease_out := 1.0 - pow(1.0 - intro, 3.0)
	# Slam in from a wide, faint frame onto the target, then breathe.
	var grow := lerpf(MARGIN * 0.9, 3.0, ease_out)
	var pulse := 0.5 + 0.5 * sin(time * 7.5)
	var strength := lerpf(0.4, 1.0, ease_out) * (0.65 + 0.35 * pulse)
	var frame := inner.grow(grow)
	# Warm wash over the target.
	draw_rect(inner, Color(colour.r, colour.g, colour.b, 0.08 + 0.1 * pulse * ease_out))
	# Soft glow: wider, fainter outlines outside the frame.
	for k in range(7, 0, -1):
		draw_rect(frame.grow(k * 3.0), Color(colour.r, colour.g, colour.b, strength * 0.07 * (8 - k) / 7.0), false, 3.0)
	draw_rect(frame, Color(1.0, 0.9, 0.72, strength), false, 2.5)
	draw_rect(frame.grow(2.0), Color(colour.r, colour.g, colour.b, strength), false, 2.0)
	# Corner studs.
	for corner in [frame.position, frame.position + Vector2(frame.size.x, 0.0), frame.end, frame.position + Vector2(0.0, frame.size.y)]:
		var s := 6.0 + 2.0 * pulse
		draw_colored_polygon(PackedVector2Array([corner + Vector2(0, -s), corner + Vector2(s, 0), corner + Vector2(0, s), corner + Vector2(-s, 0)]), Color(1.0, 0.86, 0.55, strength))
	# A chevron pointing at the target from the right edge.
	var tip := Vector2(frame.end.x + 10.0 + 6.0 * pulse, frame.get_center().y)
	draw_colored_polygon(PackedVector2Array([tip, tip + Vector2(16, -11), tip + Vector2(16, 11)]), Color(colour.r, colour.g, colour.b, strength))
