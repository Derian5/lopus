class_name RewardSealButton
extends Button

## The per-unit "reward" control of the post-battle report: a small leather tag with a
## gold coin stamped "x2" and the price. Rewarded units show a red wax seal with the XP;
## units that cannot be rewarded show a faint, dimmed tag (the tooltip says why).
## The Button text stays meaningful ("REWARD  50 G" / "REWARDED") for tooltips, tests
## and accessibility, but is drawn by _draw rather than by the theme.

const WIDTH := 112.0
const HEIGHT := 34.0

var cost := 0
var bonus_xp := 0
var rewarded := false
var affordable := true
var eligible := true
var shine := 0.0:
	set(value):
		shine = value
		queue_redraw()


func setup(state: Dictionary) -> void:
	cost = int(state.get("cost", 0))
	bonus_xp = int(state.get("bonus_xp", 0))
	rewarded = bool(state.get("rewarded", false))
	eligible = int(state.get("bonus_xp", 0)) > 0 and not rewarded
	affordable = bool(state.get("ok", false))
	text = "REWARDED" if rewarded else "REWARD  %d G" % cost
	disabled = not affordable
	custom_minimum_size = Vector2(WIDTH, HEIGHT)
	size_flags_vertical = Control.SIZE_SHRINK_CENTER
	focus_mode = Control.FOCUS_NONE
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND if affordable else Control.CURSOR_ARROW
	flat = true
	# The (invisible) text must not widen the button: every tag has the same size.
	clip_text = true
	add_theme_font_size_override("font_size", 8)
	# Hide the theme's own text and frame: everything is drawn below.
	for state_name in ["font_color", "font_hover_color", "font_pressed_color", "font_disabled_color", "font_focus_color", "font_hover_pressed_color"]:
		add_theme_color_override(state_name, Color(0, 0, 0, 0))
	add_theme_constant_override("outline_size", 0)
	for box in ["normal", "hover", "pressed", "disabled", "focus"]:
		add_theme_stylebox_override(box, StyleBoxEmpty.new())
	set_meta("disable_auto_motion", true)
	mouse_entered.connect(queue_redraw)
	mouse_exited.connect(queue_redraw)
	queue_redraw()


## A short golden gleam over the seal once a unit has been rewarded.
func play_shine() -> void:
	shine = 1.0
	var tween := create_tween()
	tween.tween_property(self, "shine", 0.0, 0.9).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)


func _draw() -> void:
	var rect := Rect2(Vector2(size.x - WIDTH + 1.0, (size.y - HEIGHT) * 0.5 + 1.0), Vector2(WIDTH - 2.0, HEIGHT - 2.0))
	var hovered := is_hovered() and affordable
	var pressed := button_pressed or (hovered and Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT))
	if pressed:
		rect = rect.grow(-1.0)
	var font := get_theme_font(&"font", &"NumberLabel") if has_theme_font(&"font", &"NumberLabel") else get_theme_default_font()
	var heading := get_theme_font(&"font", &"HeaderLabel") if has_theme_font(&"font", &"HeaderLabel") else font
	var gold := UiStyle.GOLD
	if rewarded:
		_draw_rewarded(rect, heading, gold)
		return
	var active := affordable
	var rim := gold if active else Color(0.42, 0.36, 0.3)
	var leather := Color(0.14, 0.09, 0.05) if active else Color(0.07, 0.055, 0.045)
	# Tag body with a stitched inner line.
	_draw_tag(rect, leather.lightened(0.08 if hovered else 0.0), Color(rim, 0.95 if hovered else (0.7 if active else 0.35)))
	_draw_stitches(rect.grow(-4.0), Color(rim, 0.25 if active else 0.12))
	if hovered:
		for step in 4:
			_draw_tag_outline(rect.grow(1.5 + step * 1.5), Color(gold, 0.12 - step * 0.025), 2.0)
	# The coin stamped x2.
	var coin_center := Vector2(rect.position.x + rect.size.y * 0.55, rect.get_center().y)
	_draw_coin(coin_center, rect.size.y * 0.36, active, hovered)
	# Price.
	var price := str(cost)
	var price_color := gold.lightened(0.15) if active else (Color(0.85, 0.42, 0.36) if eligible else Color(0.45, 0.4, 0.35))
	var text_left := coin_center.x + rect.size.y * 0.5
	var available := rect.end.x - text_left - 6.0
	var size_px := 17
	var label_width := font.get_string_size(price, HORIZONTAL_ALIGNMENT_LEFT, -1, size_px).x
	var small := 11
	var unit_width := heading.get_string_size(" GOLD", HORIZONTAL_ALIGNMENT_LEFT, -1, small).x
	var start := text_left + (available - label_width - unit_width) * 0.5
	var baseline := rect.get_center().y + size_px * 0.36
	draw_string(font, Vector2(start, baseline), price, HORIZONTAL_ALIGNMENT_LEFT, -1, size_px, price_color)
	draw_string(heading, Vector2(start + label_width, baseline), " GOLD", HORIZONTAL_ALIGNMENT_LEFT, -1, small, Color(price_color, 0.75))
	if not eligible:
		# Nothing to reward: strike the tag through.
		draw_line(Vector2(rect.position.x + 8.0, rect.get_center().y), Vector2(rect.end.x - 8.0, rect.get_center().y), Color(0.45, 0.38, 0.32, 0.6), 1.5)


func _draw_rewarded(rect: Rect2, _heading: Font, gold: Color) -> void:
	# Sealed: the same tag in darker, richer leather, a red wax seal pressed with a
	# gold tick, and the XP the unit received in gold numbers.
	var fill := Color(0.2, 0.12, 0.05).lerp(Color(0.34, 0.22, 0.08), shine)
	_draw_tag(rect, fill, Color(gold, 0.9))
	_draw_stitches(rect.grow(-4.0), Color(gold, 0.3))
	for step in 3:
		_draw_tag_outline(rect.grow(1.5 + step * 1.5), Color(gold, 0.07 - step * 0.02 + shine * 0.18), 2.0)
	var seal_center := Vector2(rect.position.x + rect.size.y * 0.55, rect.get_center().y)
	_draw_wax_seal(seal_center, rect.size.y * 0.38, gold)
	var font := get_theme_font(&"font", &"NumberLabel") if has_theme_font(&"font", &"NumberLabel") else get_theme_default_font()
	var label := "+%d" % bonus_xp
	var size_px := 17
	var small := 11
	var text_left := seal_center.x + rect.size.y * 0.5
	var available := rect.end.x - text_left - 6.0
	var label_width := font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, size_px).x
	var unit_font := get_theme_font(&"font", &"HeaderLabel") if has_theme_font(&"font", &"HeaderLabel") else font
	var unit_width := unit_font.get_string_size(" XP", HORIZONTAL_ALIGNMENT_LEFT, -1, small).x
	var start := text_left + (available - label_width - unit_width) * 0.5
	var baseline := rect.get_center().y + size_px * 0.36
	draw_string(font, Vector2(start, baseline), label, HORIZONTAL_ALIGNMENT_LEFT, -1, size_px, Color(1.0, 0.88, 0.55))
	draw_string(unit_font, Vector2(start + label_width, baseline), " XP", HORIZONTAL_ALIGNMENT_LEFT, -1, small, Color(gold, 0.8))
	if shine > 0.0:
		var x := rect.position.x + rect.size.x * (1.2 - shine * 1.4)
		draw_colored_polygon(PackedVector2Array([
			Vector2(x, rect.position.y + 2.0), Vector2(x + 12.0, rect.position.y + 2.0), Vector2(x + 3.0, rect.end.y - 2.0), Vector2(x - 9.0, rect.end.y - 2.0),
		]), Color(1, 0.95, 0.75, 0.3 * shine))


func _draw_wax_seal(center: Vector2, radius: float, gold: Color) -> void:
	# An irregular wax blob, a pressed ring and a gold tick.
	var blob := PackedVector2Array()
	for index in 14:
		var angle := TAU * index / 14.0
		var wobble := 1.0 + 0.09 * sin(index * 2.7) + 0.05 * cos(index * 5.1)
		blob.append(center + Vector2(cos(angle), sin(angle)) * radius * wobble)
	draw_colored_polygon(blob, Color(0.42, 0.08, 0.06))
	draw_circle(center + Vector2(0, 1.0), radius * 0.72, Color(0.3, 0.05, 0.04))
	draw_circle(center, radius * 0.7, Color(0.52, 0.1, 0.07))
	draw_arc(center, radius * 0.7, 0.0, TAU, 24, Color(0.22, 0.03, 0.02), 1.0, true)
	draw_circle(center + Vector2(-radius * 0.35, -radius * 0.4), radius * 0.18, Color(1, 0.7, 0.6, 0.25))
	var tick := PackedVector2Array([
		center + Vector2(-radius * 0.38, 0.0), center + Vector2(-radius * 0.08, radius * 0.3), center + Vector2(radius * 0.42, -radius * 0.32),
	])
	draw_polyline(tick, gold.lightened(0.2), 2.2, true)


func _tag_points(rect: Rect2) -> PackedVector2Array:
	# A tag with clipped corners on the left and a notch on the right.
	var c := 6.0
	var p := rect.position
	var e := rect.end
	var mid := rect.get_center().y
	return PackedVector2Array([
		Vector2(p.x + c, p.y), Vector2(e.x - c, p.y), Vector2(e.x, p.y + c), Vector2(e.x - 4.0, mid),
		Vector2(e.x, e.y - c), Vector2(e.x - c, e.y), Vector2(p.x + c, e.y), Vector2(p.x, e.y - c), Vector2(p.x, p.y + c),
	])


func _draw_tag(rect: Rect2, fill: Color, rim: Color) -> void:
	var points := _tag_points(rect)
	draw_colored_polygon(points, fill)
	# Darker lower half: a little relief.
	var lower := Rect2(rect.position + Vector2(2.0, rect.size.y * 0.55), Vector2(rect.size.x - 6.0, rect.size.y * 0.4))
	draw_rect(lower, Color(0, 0, 0, 0.18))
	_draw_tag_outline(rect, rim, 1.5)


func _draw_tag_outline(rect: Rect2, color: Color, width: float) -> void:
	var points := _tag_points(rect)
	points.append(points[0])
	draw_polyline(points, color, width, true)


func _draw_stitches(rect: Rect2, color: Color) -> void:
	var x := rect.position.x + 6.0
	while x < rect.end.x - 6.0:
		draw_line(Vector2(x, rect.position.y), Vector2(x + 3.0, rect.position.y), color, 1.0)
		draw_line(Vector2(x, rect.end.y), Vector2(x + 3.0, rect.end.y), color, 1.0)
		x += 6.0


func _draw_coin(center: Vector2, radius: float, active: bool, hovered: bool) -> void:
	var face := UiStyle.GOLD if active else Color(0.45, 0.4, 0.33)
	draw_circle(center + Vector2(0, 1.5), radius, Color(0, 0, 0, 0.45))
	draw_circle(center, radius, face.darkened(0.45))
	draw_circle(center, radius - 1.5, face.lightened(0.1 if hovered else 0.0))
	draw_arc(center, radius - 3.5, 0.0, TAU, 28, face.darkened(0.4), 1.0, true)
	draw_circle(center + Vector2(-radius * 0.3, -radius * 0.32), radius * 0.22, Color(1, 1, 0.9, 0.35 if active else 0.12))
	_draw_times_two(center, radius, face.darkened(0.6))


## "x2" stamped on a coin: a drawn multiplication cross and a 2 in the number font.
func _draw_times_two(center: Vector2, radius: float, ink: Color) -> void:
	var font := get_theme_font(&"font", &"NumberLabel") if has_theme_font(&"font", &"NumberLabel") else get_theme_default_font()
	var size_px := int(radius * 1.15)
	var two_width := font.get_string_size("2", HORIZONTAL_ALIGNMENT_LEFT, -1, size_px).x
	var cross := radius * 0.22
	var total := cross * 2.0 + 2.0 + two_width
	var left := center.x - total * 0.5
	var cross_center := Vector2(left + cross, center.y)
	draw_line(cross_center + Vector2(-cross, -cross), cross_center + Vector2(cross, cross), ink, 1.6, true)
	draw_line(cross_center + Vector2(-cross, cross), cross_center + Vector2(cross, -cross), ink, 1.6, true)
	draw_string(font, Vector2(left + cross * 2.0 + 2.0, center.y + size_px * 0.36), "2", HORIZONTAL_ALIGNMENT_LEFT, -1, size_px, ink)
