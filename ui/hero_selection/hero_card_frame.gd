extends Control


## Decorative frame of a Hero Selection card: a single frame in the Hero's colour
## (see _draw_frame). Selected cards light it, add a soft glow, lit gems on the cut
## corners and a crown on the top edge whose gem count equals the roster position.

const CUT := 24.0
## The frame hugs the clipped artwork (ChamferClip inset 25, cut 22).
const FRAME_INSET := 23.0
const CORNER_GEM_SIZE := 34.0
const CROWN_GEM_SIZE := 40.0
const CROWN_GEM_SPACING := 44.0

var accent_color := Color(0.72, 0.62, 0.48)
var active := false
var selected := false
var selected_order := -1
var lit_gem: Texture2D
var dim_gem: Texture2D
var flash := 0.0:
	set(value):
		flash = value
		queue_redraw()

var _time := 0.0
var _flash_tween: Tween


func _ready() -> void:
	set_process(false)


func configure(color: Color, is_active: bool, order: int, lit_gem_texture: Texture2D, dim_gem_texture: Texture2D, animate := false) -> void:
	var was_selected := selected
	accent_color = color
	active = is_active
	selected_order = order
	selected = order >= 0
	lit_gem = lit_gem_texture
	dim_gem = dim_gem_texture
	set_process(selected and is_visible_in_tree())
	if animate and selected and not was_selected:
		play_selection_flash()
	elif not selected:
		_stop_flash()
	queue_redraw()


func play_selection_flash() -> void:
	_stop_flash()
	flash = 1.0
	_flash_tween = create_tween().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	_flash_tween.tween_property(self, "flash", 0.0, 0.55)


func _stop_flash() -> void:
	if _flash_tween != null and _flash_tween.is_valid():
		_flash_tween.kill()
	flash = 0.0


func _notification(what: int) -> void:
	if what == NOTIFICATION_VISIBILITY_CHANGED:
		set_process(selected and is_visible_in_tree())


func _process(delta: float) -> void:
	_time += delta
	queue_redraw()


func _draw() -> void:
	var outer_rect := Rect2(Vector2.ONE * FRAME_INSET, size - Vector2.ONE * FRAME_INSET * 2.0)
	if selected:
		_draw_selected(outer_rect)
	else:
		_draw_idle(outer_rect)


## One frame in the Hero's colour: a dark bevel, the coloured band with a light top
## edge, small diamonds on the cut corners. Idle cards show it dimmed; selected cards
## light it, add a soft glow outside, lit gems and the crown.
func _draw_frame(rect: Rect2, strength: float, pulse: float) -> void:
	var band := accent_color.lerp(Color(0.1, 0.08, 0.07), 0.55 - 0.55 * strength)
	var light := accent_color.lightened(0.35 + 0.25 * pulse * strength)
	# Bevel shadow under the band.
	draw_polyline(_chamfer(rect.grow(1.5), CUT + 1.0), Color(0, 0, 0, 0.75), 5.0, true)
	# The band itself and its lit inner edge.
	draw_polyline(_chamfer(rect, CUT), band, 3.5, true)
	draw_polyline(_chamfer(rect.grow(-2.5), CUT - 1.0), Color(light, 0.35 + 0.45 * strength), 1.0, true)
	for corner in _cut_midpoints(rect):
		var radius := 5.0 + 2.0 * strength
		var diamond := PackedVector2Array([
			corner + Vector2(0, -radius), corner + Vector2(radius, 0), corner + Vector2(0, radius), corner + Vector2(-radius, 0),
		])
		draw_colored_polygon(diamond, Color(0.04, 0.03, 0.03))
		diamond.append(diamond[0])
		draw_polyline(diamond, Color(light, 0.5 + 0.5 * strength), 1.5, true)


func _draw_idle(outer_rect: Rect2) -> void:
	_draw_frame(outer_rect, 0.55 if active else 0.25, 0.0)


func _draw_selected(outer_rect: Rect2) -> void:
	var pulse := 0.5 + 0.5 * sin(_time * 2.4)
	var glow := accent_color.lightened(0.15)
	# Soft glow outside the frame, in the Hero's colour.
	for step in 6:
		var halo := glow
		halo.a = (0.16 - step * 0.025) * (0.6 + 0.4 * pulse) + flash * 0.12
		draw_polyline(_chamfer(outer_rect.grow(3.0 + step * 2.5), CUT + step * 1.5), halo, 3.0, true)
	_draw_frame(outer_rect, 1.0, pulse)
	_draw_crown(Vector2(size.x * 0.5, outer_rect.position.y), pulse)
	if lit_gem != null:
		var gem_tint := Color(1, 1, 1, 1).lerp(Color(1.35, 1.35, 1.35), pulse * 0.4 + flash * 0.6)
		for corner in _cut_midpoints(outer_rect):
			_draw_gem(lit_gem, corner, CORNER_GEM_SIZE * 0.8, gem_tint)
	if flash > 0.0:
		var flash_color := accent_color.lightened(0.6)
		flash_color.a = flash * 0.2
		draw_colored_polygon(_chamfer(outer_rect, CUT, false), flash_color)


## Middle of each cut corner edge.
func _cut_midpoints(rect: Rect2) -> Array[Vector2]:
	var half := CUT * 0.5
	return [
		rect.position + Vector2(half, half),
		Vector2(rect.end.x - half, rect.position.y + half),
		rect.end - Vector2(half, half),
		Vector2(rect.position.x + half, rect.end.y - half),
	]


func _draw_crown(center: Vector2, pulse: float) -> void:
	var count := clampi(selected_order + 1, 1, 3)
	var width := (count - 1) * CROWN_GEM_SPACING
	var crest := OrnateFrame.CREST_TEXTURE
	var crest_size := Vector2(width + 170.0, (width + 170.0) * crest.get_height() / crest.get_width())
	# The crest in the Hero's colour, so the frame reads as one piece.
	draw_texture_rect(crest, Rect2(center - crest_size * 0.5, crest_size), false, Color(0.75, 0.75, 0.75).lerp(accent_color.lightened(0.45), 0.7))
	if lit_gem == null:
		return
	var tint := Color(1, 1, 1, 1).lerp(Color(1.4, 1.4, 1.4, 1), pulse * 0.35 + flash * 0.65)
	for index in count:
		var gem_center := center + Vector2(-width * 0.5 + index * CROWN_GEM_SPACING, 0)
		var gem_size := CROWN_GEM_SIZE * (1.0 + flash * 0.35)
		_draw_gem(lit_gem, gem_center, gem_size, tint)


func _draw_edge_crest(origin: Vector2, inward: Vector2, color: Color, soft_color: Color, gem_radius: float, wing: float) -> void:
	var across := Vector2(inward.y, -inward.x)
	draw_line(origin - across * wing, origin + across * wing, color, 2.0, true)
	draw_line(origin - across * (wing - 12.0) + inward * 6.0, origin + across * (wing - 12.0) + inward * 6.0, soft_color, 1.0, true)
	var diamond := PackedVector2Array([
		origin - inward * gem_radius, origin + across * gem_radius, origin + inward * gem_radius, origin - across * gem_radius,
	])
	draw_colored_polygon(diamond, Color(0.02, 0.015, 0.025, 0.95))
	diamond.append(diamond[0])
	draw_polyline(diamond, color, 2.0, true)


func _draw_side_notch(origin: Vector2, inward: Vector2, color: Color) -> void:
	var along := Vector2(inward.y, -inward.x)
	var notch := PackedVector2Array([
		origin + along * 26.0, origin + inward * 10.0 + along * 10.0, origin + inward * 14.0,
		origin + inward * 10.0 - along * 10.0, origin - along * 26.0,
	])
	draw_polyline(notch, color, 2.0, true)


func _draw_gem(texture: Texture2D, center: Vector2, gem_size: float, tint: Color) -> void:
	draw_texture_rect(texture, Rect2(center - Vector2.ONE * gem_size * 0.5, Vector2.ONE * gem_size), false, tint)


func _corner_points(rect: Rect2) -> Array[Vector2]:
	var offset := CUT * 0.5
	return [
		rect.position + Vector2(offset, offset),
		Vector2(rect.end.x - offset, rect.position.y + offset),
		rect.end - Vector2(offset, offset),
		Vector2(rect.position.x + offset, rect.end.y - offset),
	]


func _chamfer(rect: Rect2, cut: float, closed := true) -> PackedVector2Array:
	var p := rect.position
	var e := rect.end
	var points := PackedVector2Array([
		Vector2(p.x + cut, p.y), Vector2(e.x - cut, p.y), Vector2(e.x, p.y + cut),
		Vector2(e.x, e.y - cut), Vector2(e.x - cut, e.y), Vector2(p.x + cut, e.y),
		Vector2(p.x, e.y - cut), Vector2(p.x, p.y + cut),
	])
	if closed:
		points.append(points[0])
	return points
