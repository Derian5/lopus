extends Control

## Decoration of the post-battle reward banner: a stack of gold coins under a laurel
## ("coins") or a single coin ("coin") for the treasury.

@export var mode := &"coins"


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func _draw() -> void:
	var gold := UiStyle.GOLD
	var c := size * 0.5
	if mode == &"coin":
		_coin(c, minf(size.x, size.y) * 0.4, gold)
		return
	# Three coins, the front one stamped x2, a laurel arching behind.
	for side in [-1.0, 1.0]:
		for index in 4:
			var angle: float = PI * (0.62 + index * 0.1) if side < 0 else PI * (0.38 - index * 0.1)
			var leaf: Vector2 = c + Vector2(cos(angle), -sin(angle)) * size.y * 0.42 + Vector2(0, size.y * 0.08)
			var direction: Vector2 = Vector2(-sin(angle), -cos(angle)) * side
			var normal := Vector2(-direction.y, direction.x)
			draw_colored_polygon(PackedVector2Array([leaf - direction * 4.5, leaf + normal * 2.4, leaf + direction * 4.5, leaf - normal * 2.4]), Color(gold.darkened(0.15), 0.85))
	var r := size.y * 0.24
	_coin(c + Vector2(-r * 0.9, r * 0.35), r * 0.85, gold.darkened(0.2))
	_coin(c + Vector2(r * 0.9, r * 0.35), r * 0.85, gold.darkened(0.2))
	_coin(c + Vector2(0, r * 0.1), r, gold, "x2")


func _coin(center: Vector2, radius: float, face: Color, label := "") -> void:
	draw_circle(center + Vector2(0, 1.5), radius, Color(0, 0, 0, 0.45))
	draw_circle(center, radius, face.darkened(0.45))
	draw_circle(center, radius - 1.5, face)
	draw_arc(center, radius - 3.5, 0.0, TAU, 28, face.darkened(0.4), 1.0, true)
	draw_circle(center + Vector2(-radius * 0.3, -radius * 0.32), radius * 0.22, Color(1, 1, 0.9, 0.35))
	if label.is_empty():
		return
	var font := get_theme_font(&"font", &"NumberLabel") if has_theme_font(&"font", &"NumberLabel") else get_theme_default_font()
	var ink := face.darkened(0.6)
	var size_px := int(radius * 1.15)
	var two_width := font.get_string_size("2", HORIZONTAL_ALIGNMENT_LEFT, -1, size_px).x
	var cross := radius * 0.22
	var left := center.x - (cross * 2.0 + 2.0 + two_width) * 0.5
	var cross_center := Vector2(left + cross, center.y)
	draw_line(cross_center + Vector2(-cross, -cross), cross_center + Vector2(cross, cross), ink, 1.6, true)
	draw_line(cross_center + Vector2(-cross, cross), cross_center + Vector2(cross, -cross), ink, 1.6, true)
	draw_string(font, Vector2(left + cross * 2.0 + 2.0, center.y + size_px * 0.36), "2", HORIZONTAL_ALIGNMENT_LEFT, -1, size_px, ink)
