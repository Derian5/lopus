class_name XpProgressBar
extends Control

## Progress toward the unit's next Hero level / Veterancy rank on the post-battle XP
## tab. The bar always spans the current level only (not XP compared between units):
## what the unit had before the battle (dim), what it earned (bright gold), what a
## reward would add (a pulsing preview while the reward tag is hovered) and what is
## still missing. A rank gained in battle shows as a "RANK UP" chevron.

const GOLD := Color(0.96, 0.77, 0.4)

var caption: Label
## Level / rank numbers and XP: before the battle and now (after battle and reward).
var hero := false
var level_before := 0
var level_after := 0
var xp_before := 0
var xp_after := 0
var thresholds := PackedInt32Array()
var reveal := 1.0:
	set(value):
		reveal = value
		queue_redraw()
var preview_xp := 0
var preview := 0.0:
	set(value):
		preview = value
		queue_redraw()
var time := 0.0
var _preview_tween: Tween


func setup(is_hero: bool, xp_now: int, gained: int, level_thresholds: PackedInt32Array, caption_text: String) -> void:
	hero = is_hero
	thresholds = level_thresholds
	xp_after = xp_now
	xp_before = maxi(xp_now - gained, 0)
	level_before = _level_for(xp_before)
	level_after = _level_for(xp_after)
	custom_minimum_size = Vector2(220.0, 40.0)
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	size_flags_stretch_ratio = 2.0
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	caption = Label.new()
	caption.text = caption_text
	caption.add_theme_font_size_override("font_size", 13)
	caption.add_theme_color_override("font_color", Color(0.83, 0.77, 0.65))
	caption.position = Vector2(0.0, -1.0)
	caption.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(caption)
	# The RANK UP caption breathes; preview hovering redraws too.
	set_process(level_after > level_before)


## Hover preview of a reward: animates the extra XP into the bar (0 hides it).
func show_preview(amount: int) -> void:
	if amount > 0:
		preview_xp = amount
	if _preview_tween != null and _preview_tween.is_valid():
		_preview_tween.kill()
	_preview_tween = create_tween().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	_preview_tween.tween_property(self, "preview", 1.0 if amount > 0 else 0.0, 0.35 if amount > 0 else 0.15)
	set_process(amount > 0 or level_after > level_before)


func _process(delta: float) -> void:
	time += delta
	queue_redraw()


## Level number for an XP total: Heroes start at level 1, Soldiers at rank 0.
func _level_for(xp: int) -> int:
	var level := 1
	for index in thresholds.size():
		if xp >= thresholds[index]:
			level = index + 1
	return level if hero else level - 1


## [lower, upper] XP of a level; upper is -1 at the top level.
func _bounds(level: int) -> Vector2i:
	var index := level - 1 if hero else level
	var lower := thresholds[clampi(index, 0, thresholds.size() - 1)]
	var upper := thresholds[index + 1] if index + 1 < thresholds.size() else -1
	return Vector2i(lower, upper)


func _level_name(level: int) -> String:
	return ("LEVEL %d" if hero else "RANK %d") % level


func _draw() -> void:
	var font := get_theme_font(&"font", &"NumberLabel") if has_theme_font(&"font", &"NumberLabel") else get_theme_default_font()
	var bounds := _bounds(level_after)
	var at_max := bounds.y < 0
	var leveled := level_after > level_before
	var span := float(maxi(bounds.y - bounds.x, 1))
	# Level medallions at both ends of the track: the current level and the next.
	var medal := 11.0
	var track := Rect2(Vector2(medal * 2.0 + 6.0, size.y - 13.0), Vector2(size.x - medal * 4.0 - 16.0, 9.0))
	_draw_medal(Vector2(medal + 1.0, track.get_center().y), medal, level_after, true, font)
	_draw_medal(Vector2(size.x - medal - 3.0, track.get_center().y), medal, level_after + 1, not at_max and preview > 0.0 and xp_after + preview_xp >= bounds.y, font, at_max)
	draw_rect(track.grow(1.0), Color(0, 0, 0, 0.6))
	draw_rect(track, Color(0.09, 0.07, 0.05))
	for tick in range(1, 10):
		var x := track.position.x + track.size.x * tick / 10.0
		draw_line(Vector2(x, track.position.y + 2.0), Vector2(x, track.end.y - 2.0), Color(1, 1, 1, 0.05), 1.0)
	var old_share := 0.0
	var new_share := 1.0
	if not at_max:
		old_share = 0.0 if leveled else clampf(float(xp_before - bounds.x) / span, 0.0, 1.0)
		new_share = clampf(float(xp_after - bounds.x) / span, 0.0, 1.0)
	var gained_share := old_share + (new_share - old_share) * reveal
	if old_share > 0.0:
		draw_rect(Rect2(track.position, Vector2(track.size.x * old_share, track.size.y)), Color(0.5, 0.4, 0.24))
	if gained_share > old_share:
		var earned := Rect2(track.position + Vector2(track.size.x * old_share, 0.0), Vector2(track.size.x * (gained_share - old_share), track.size.y))
		draw_rect(earned, GOLD.darkened(0.1))
		draw_rect(Rect2(earned.position, Vector2(earned.size.x, 3.0)), Color(1.0, 0.92, 0.7, 0.8))
		draw_line(Vector2(earned.end.x, track.position.y - 1.0), Vector2(earned.end.x, track.end.y + 1.0), Color(1, 0.95, 0.8), 1.5)
	var size_px := 12
	var right_text := ""
	var right_color := Color(0.72, 0.66, 0.58)
	var pulse := 0.6 + 0.4 * sin(time * 7.0)
	if preview > 0.0 and not at_max:
		var preview_total := xp_after + preview_xp
		var crosses := preview_total >= bounds.y
		var end_share := 1.0 if crosses else clampf(float(preview_total - bounds.x) / span, 0.0, 1.0)
		var shown_end := new_share + (end_share - new_share) * preview
		var ghost := Rect2(track.position + Vector2(track.size.x * new_share, 0.0), Vector2(track.size.x * (shown_end - new_share), track.size.y))
		draw_rect(ghost, Color(0.55, 0.95, 0.6, 0.35 + 0.35 * pulse))
		draw_rect(ghost, Color(0.75, 1.0, 0.75, 0.8), false, 1.0)
		right_text = ("+%d XP  ·  %s UP!" % [preview_xp, "LEVEL" if hero else "RANK"]) if crosses else ("+%d XP  ·  %d TO GO" % [preview_xp, bounds.y - preview_total])
		right_color = Color(0.7, 1.0, 0.72).lerp(Color.WHITE, 0.2 * pulse)
	elif at_max:
		right_text = "MAX %s" % ("LEVEL" if hero else "RANK")
		right_color = GOLD
	else:
		right_text = "%d XP TO GO" % (bounds.y - xp_after)
	draw_rect(track, Color(GOLD, 0.35), false, 1.0)
	var width := font.get_string_size(right_text, HORIZONTAL_ALIGNMENT_LEFT, -1, size_px).x
	draw_string(font, Vector2(size.x - 4.0 - width, 12.0), right_text, HORIZONTAL_ALIGNMENT_LEFT, -1, size_px, right_color)
	# Rank gained in battle: a gold chevron and "RANK UP!" after the caption.
	if leveled:
		var up := "%s UP!" % ("LEVEL" if hero else "RANK")
		var left := (caption.get_minimum_size().x if caption != null else 0.0) + 18.0
		var glow := 0.8 + 0.2 * sin(time * 4.0)
		var c := Vector2(left - 8.0, 7.0)
		draw_polyline(PackedVector2Array([c + Vector2(-4, 3), c + Vector2(0, -2), c + Vector2(4, 3)]), Color(1, 0.86, 0.45, glow), 2.0, true)
		draw_string(font, Vector2(left, 12.0), up, HORIZONTAL_ALIGNMENT_LEFT, -1, size_px, Color(1.0, 0.86, 0.45, glow))


## A small shield with the level number; "lit" glows (current level, or the next one
## while a reward preview would reach it).
func _draw_medal(center: Vector2, radius: float, level: int, lit: bool, font: Font, empty := false) -> void:
	var shield := PackedVector2Array([
		center + Vector2(-radius, -radius), center + Vector2(radius, -radius), center + Vector2(radius, radius * 0.25),
		center + Vector2(0, radius * 1.1), center + Vector2(-radius, radius * 0.25),
	])
	var face := Color(0.32, 0.22, 0.08) if lit else Color(0.1, 0.08, 0.06)
	draw_colored_polygon(shield, face)
	shield.append(shield[0])
	draw_polyline(shield, Color(GOLD, 0.9 if lit else 0.4), 1.2, true)
	if empty:
		return
	var text := str(level)
	var size_px := 12
	var width := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, size_px).x
	draw_string(font, Vector2(center.x - width * 0.5, center.y + 4.0), text, HORIZONTAL_ALIGNMENT_LEFT, -1, size_px, GOLD.lightened(0.2) if lit else Color(0.6, 0.55, 0.48))
