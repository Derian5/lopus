class_name PostBattleRow
extends PanelContainer


## Scoreboard line: the contribution bar is painted behind the columns so values
## stay right-aligned and comparable at a glance.

var fraction := 0.0
var accent := Color(0.9, 0.72, 0.32)
var highlighted := false
## Optional split of the bar: [{"share": float, "color": Color}, ...] (shares sum to 1).
var segments: Array = []
## Width kept free at the right end of the row (the reward tag sits there).
var reserved_right := 0.0
## 0..1: how far the bar has filled in (animated when the XP tab opens).
var reveal := 1.0:
	set(value):
		reveal = value
		queue_redraw()
## Level-up flash, 1 at its peak, fading to 0.
var flash := 0.0:
	set(value):
		flash = value
		queue_redraw()


func _draw() -> void:
	if flash > 0.0:
		_draw_flash()
	if fraction <= 0.0:
		return
	var inner := Rect2(Vector2(46.0, 3.0), Vector2((size.x - 52.0 - reserved_right) * clampf(fraction * reveal, 0.0, 1.0), size.y - 6.0))
	if segments.is_empty():
		var fill := accent
		fill.a = 0.2 if highlighted else 0.13
		draw_rect(inner, fill)
	else:
		var x := inner.position.x
		for index in segments.size():
			var segment: Dictionary = segments[index]
			var width := inner.size.x * float(segment.share)
			if index == segments.size() - 1:
				width = inner.end.x - x
			if width <= 0.0:
				continue
			var color: Color = segment.color
			color.a = 0.34 if highlighted else 0.26
			draw_rect(Rect2(Vector2(x, inner.position.y), Vector2(width, inner.size.y)), color)
			var rim: Color = segment.color
			rim.a = 0.75
			draw_rect(Rect2(Vector2(x, inner.end.y - 2.0), Vector2(width, 2.0)), rim)
			x += width
	var edge := accent
	edge.a = 0.7
	draw_rect(Rect2(Vector2(inner.end.x - 2.0, inner.position.y), Vector2(2.0, inner.size.y)), edge)


## Level up: a gold sweep across the row and a bright rim.
func _draw_flash() -> void:
	var gold := UiStyle.GOLD
	var sweep := (1.0 - flash) * (size.x + 160.0) - 80.0
	for step in 6:
		var width := 26.0 + step * 14.0
		draw_rect(Rect2(Vector2(sweep - width * 0.5, 0.0), Vector2(width, size.y)), Color(1.0, 0.9, 0.6, 0.05 * flash))
	draw_rect(Rect2(Vector2.ZERO, size), Color(gold, 0.18 * flash))
	draw_rect(Rect2(Vector2.ZERO, size), Color(gold, 0.9 * flash), false, 2.0)


## Damage / healing / tanking split by source, shown as a tooltip table:
## [{"label": String, "value": float}], largest first. Empty: plain text tooltip.
var source_breakdown: Array = []
var source_title := ""
var source_color := Color(0.92, 0.36, 0.3)


func _make_custom_tooltip(_for_text: String) -> Object:
	if source_breakdown.is_empty():
		return null
	var panel := PanelContainer.new()
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.06, 0.045, 0.03, 0.97)
	style.border_color = Color(UiStyle.BRONZE, 0.8)
	style.set_border_width_all(1)
	style.set_corner_radius_all(4)
	style.set_content_margin_all(10)
	panel.add_theme_stylebox_override("panel", style)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 4)
	panel.add_child(column)
	var title := Label.new()
	title.text = source_title
	title.theme_type_variation = &"EyebrowLabel"
	title.add_theme_font_size_override("font_size", 13)
	title.add_theme_color_override("font_color", UiStyle.GOLD_DIM)
	column.add_child(title)
	var total := 0.0
	for entry: Dictionary in source_breakdown:
		total += float(entry.value)
	for entry: Dictionary in source_breakdown:
		var line := SourceLine.new()
		line.label = String(entry.label)
		line.value = float(entry.value)
		line.share = float(entry.value) / total if total > 0.0 else 0.0
		line.color = source_color
		line.custom_minimum_size = Vector2(300.0, 24.0)
		column.add_child(line)
	return panel


class SourceLine:
	extends Control

	var label := ""
	var value := 0.0
	var share := 0.0
	var color := Color.WHITE

	func _draw() -> void:
		var font := get_theme_default_font()
		var number_font := get_theme_font(&"font", &"NumberLabel") if has_theme_font(&"font", &"NumberLabel") else font
		var bar := Rect2(Vector2(0.0, size.y - 6.0), Vector2(size.x, 4.0))
		draw_rect(bar, Color(0.12, 0.09, 0.07))
		draw_rect(Rect2(bar.position, Vector2(bar.size.x * share, bar.size.y)), Color(color, 0.85))
		draw_string(font, Vector2(0.0, 13.0), label, HORIZONTAL_ALIGNMENT_LEFT, size.x - 110.0, 14, UiStyle.TEXT)
		var amount := "%.0f   %d%%" % [value, roundi(share * 100.0)]
		draw_string(number_font, Vector2(0.0, 13.0), amount, HORIZONTAL_ALIGNMENT_RIGHT, size.x, 14, color.lightened(0.3))
