extends Control
## Lightweight vector charts: no textures, dependencies or gameplay processing.

const GOLD := Color("e2b468")
const BLUE := Color("74afcf")
const GRID := Color(0.55, 0.49, 0.38, 0.18)
const INK := Color("b9ac94")
var bar_colors: Array[Color] = []
var labels: Array = []
var values: Array = []
var secondary: Array = []
var mode := "bars"
var percent := false
var hovered := -1


func _ready() -> void:
	custom_minimum_size.y = 220
	size_flags_horizontal = SIZE_EXPAND_FILL
	mouse_exited.connect(func() -> void:
		hovered = -1
		queue_redraw())
	resized.connect(queue_redraw)


func _gui_input(event: InputEvent) -> void:
	if not event is InputEventMouseMotion or values.is_empty():
		return
	if mode == "bars":
		hovered = clampi(int((event.position.y - 12) / maxf((size.y - 28) / values.size(), 1)), 0, values.size() - 1)
	else:
		hovered = clampi(roundi((event.position.x - 52) / maxf(size.x - 76, 1) * (values.size() - 1)), 0, values.size() - 1)
	tooltip_text = "%s: %s%s" % [labels[hovered], _number(float(values[hovered])), "%" if percent else ""]
	if secondary.size() == values.size():
		tooltip_text += " / " + _number(float(secondary[hovered]))
	queue_redraw()


func _number(value: float) -> String:
	return "%.1fk" % (value / 1000) if absf(value) >= 10000 else ("%.1f" % value if percent else str(roundi(value)))


func _text(at: Vector2, text: String, color := INK, font_size := 15, width := -1.0) -> void:
	draw_string(get_theme_default_font(), at, text, HORIZONTAL_ALIGNMENT_LEFT, width, font_size, color)


func _draw() -> void:
	if values.is_empty():
		_text(Vector2(20, 70), "Your next battle will begin this chart.", INK, 16)
		return
	var maximum := 100.0 if percent else 1.0
	for value in values + secondary:
		maximum = maxf(maximum, float(value))
	if mode == "bars":
		var label_width := minf(size.x * 0.38, 190)
		var width := maxf(size.x - label_width - 70, 1)
		var step := (size.y - 28) / values.size()
		for i in values.size():
			var y := 12 + i * step
			var color := bar_colors[i] if i < bar_colors.size() else GOLD
			if i == hovered:
				color = color.lightened(0.4)
			_text(Vector2(0, y + step * 0.62), String(labels[i]), color if i < bar_colors.size() else INK, 15, label_width - 12)
			draw_style_box(_bar_style(Color(0.5, 0.42, 0.29, 0.13)), Rect2(label_width, y + step * 0.25, width, step * 0.5))
			var fraction := clampf(float(values[i]) / maximum, 0, 1)
			if fraction > 0:
				draw_style_box(_bar_style(color), Rect2(label_width, y + step * 0.25, maxf(2, width * fraction), step * 0.5))
			_text(Vector2(label_width + width + 8, y + step * 0.62), _number(float(values[i])) + ("%" if percent else ""), color)
		return
	var plot := Rect2(52, 16, maxf(size.x - 76, 1), maxf(size.y - 56, 1))
	for tick in 5:
		var y := plot.end.y - plot.size.y * tick / 4.0
		draw_line(Vector2(plot.position.x, y), Vector2(plot.end.x, y), GRID)
		_text(Vector2(0, y + 4), _number(maximum * tick / 4.0), INK, 12, 47)
	var points := PackedVector2Array()
	var other := PackedVector2Array()
	for i in values.size():
		var x := plot.position.x + plot.size.x * i / maxf(values.size() - 1, 1)
		points.append(Vector2(x, plot.end.y - plot.size.y * float(values[i]) / maximum))
		if secondary.size() == values.size():
			other.append(Vector2(x, plot.end.y - plot.size.y * float(secondary[i]) / maximum))
		if i == 0 or i == values.size() - 1 or i % maxi(1, ceili(values.size() / 7.0)) == 0:
			_text(Vector2(x - 12, plot.end.y + 23), String(labels[i]), INK, 12, 68)
	if points.size() > 1:
		var area := points.duplicate()
		area.append(Vector2(points[-1].x, plot.end.y))
		area.append(Vector2(points[0].x, plot.end.y))
		draw_colored_polygon(area, Color(GOLD, 0.08))
		draw_polyline(points, GOLD, 2, true)
		if other.size() > 1:
			draw_polyline(other, BLUE, 2, true)
	for i in points.size():
		draw_circle(points[i], 4 if hovered == i else 2.5, GOLD)
	if hovered >= 0 and hovered < points.size():
		draw_line(Vector2(points[hovered].x, plot.position.y), Vector2(points[hovered].x, plot.end.y), Color(GOLD, 0.35))


func _bar_style(color: Color) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = color
	style.set_corner_radius_all(3)
	return style
