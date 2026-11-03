class_name SinBanner
extends Control

## A cloth banner of one Sin hanging from a rod: dark cloth in the Sin's colour with a
## lighter middle stripe, gold trim, a swallowtail end and the Sin's emblem. The cloth
## sways in a slow wave travelling down it; the emblem glows softly.

const ROWS := 28

var cloth_color := Color(0.6, 0.2, 0.2)
var emblem: Texture2D
var cloth_width := 156.0
var cloth_length := 760.0
var emblem_size := Vector2(104.0, 124.0)
var emblem_y := 92.0
var phase := 0.0
var time := 0.0


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	time = phase


func _process(delta: float) -> void:
	time += delta
	queue_redraw()


## Horizontal sway of the cloth at depth t (0 at the rod, 1 at the tip).
func sway(t: float) -> float:
	return (sin(time * 1.1 + phase - t * 3.4) * 7.0 + sin(time * 0.53 + phase * 1.7 - t * 2.1) * 4.0) * t


func _draw() -> void:
	var half := cloth_width * 0.5
	var trim := Color(0.86, 0.66, 0.32)
	var notch := cloth_width * 0.32
	var left_edge := PackedVector2Array()
	var right_edge := PackedVector2Array()
	for row in ROWS:
		var t0 := float(row) / ROWS
		var t1 := float(row + 1) / ROWS
		var y0 := t0 * cloth_length
		var y1 := t1 * cloth_length
		var x0 := sway(t0)
		var x1 := sway(t1)
		# Folds: the slope of the wave lights or shades the cloth.
		var light0 := 1.0 + clampf((sway(t0 + 0.02) - x0) * 0.14, -0.4, 0.4)
		var light1 := 1.0 + clampf((sway(t1 + 0.02) - x1) * 0.14, -0.4, 0.4)
		var fade0 := 1.0 - t0 * 0.6
		var fade1 := 1.0 - t1 * 0.6
		var dark0 := cloth_color.darkened(0.82) * light0 * fade0
		var dark1 := cloth_color.darkened(0.82) * light1 * fade1
		var mid0 := cloth_color.darkened(0.6) * light0 * fade0
		var mid1 := cloth_color.darkened(0.6) * light1 * fade1
		var columns := [-half, -half * 0.3, half * 0.3, half]
		var colors0 := [dark0, mid0, mid0, dark0]
		var colors1 := [dark1, mid1, mid1, dark1]
		for c in 3:
			var a: float = columns[c]
			var b: float = columns[c + 1]
			var poly := PackedVector2Array([
				Vector2(x0 + a, y0), Vector2(x0 + b, y0), Vector2(x1 + b, y1), Vector2(x1 + a, y1),
			])
			var cols := PackedColorArray([colors0[c], colors0[c + 1], colors1[c + 1], colors1[c]])
			for i in 4:
				cols[i].a = 1.0
			draw_polygon(poly, cols)
		left_edge.append(Vector2(x0 - half, y0))
		right_edge.append(Vector2(x0 + half, y0))
	# The swallowtail: two tails below the body with a notch between them.
	var tip := sway(1.0)
	var tail := sway(1.06)
	var L := cloth_length
	var tail_color := cloth_color.darkened(0.82) * 0.4
	tail_color.a = 1.0
	var tail_mid := cloth_color.darkened(0.6) * 0.4
	tail_mid.a = 1.0
	draw_polygon(PackedVector2Array([Vector2(tip - half, L), Vector2(tip, L), Vector2(tail - half, L + notch)]),
		PackedColorArray([tail_color, tail_mid, tail_color]))
	draw_polygon(PackedVector2Array([Vector2(tip, L), Vector2(tip + half, L), Vector2(tail + half, L + notch)]),
		PackedColorArray([tail_mid, tail_color, tail_color]))
	left_edge.append(Vector2(tip - half, L))
	left_edge.append(Vector2(tail - half, L + notch))
	left_edge.append(Vector2(tip, L))
	left_edge.append(Vector2(tail + half, L + notch))
	right_edge.append(Vector2(tip + half, L))
	right_edge.append(Vector2(tail + half, L + notch))
	var trim_color := Color(trim, 0.75)
	draw_polyline(left_edge, trim_color, 2.0, true)
	draw_polyline(right_edge, trim_color, 2.0, true)
	# An inner line of trim, a little in from the edges.
	var inner_left := PackedVector2Array()
	var inner_right := PackedVector2Array()
	for row in range(1, ROWS - 1):
		var t := float(row) / ROWS
		inner_left.append(Vector2(sway(t) - half + 10.0, t * cloth_length))
		inner_right.append(Vector2(sway(t) + half - 10.0, t * cloth_length))
	draw_polyline(inner_left, Color(trim, 0.28), 1.0, true)
	draw_polyline(inner_right, Color(trim, 0.28), 1.0, true)
	# The emblem with a pulsing glow behind it.
	if emblem != null:
		var t_emblem := emblem_y / cloth_length
		var center := Vector2(sway(t_emblem), emblem_y)
		var pulse := 0.5 + 0.5 * sin(time * 1.6 + phase * 2.0)
		var glow := cloth_color.lightened(0.2)
		for step in 6:
			glow.a = (0.035 + 0.03 * pulse) * (1.0 - step / 6.0)
			draw_circle(center, emblem_size.x * (0.45 + step * 0.12), glow)
		draw_texture_rect(emblem, Rect2(center - emblem_size * 0.5, emblem_size), false, Color(1, 1, 1, 0.92 + 0.08 * pulse))
	# The rod with gold finials.
	var rod := Rect2(-half - 18.0, -7.0, cloth_width + 36.0, 12.0)
	draw_rect(rod, Color(0.16, 0.1, 0.06))
	draw_rect(Rect2(rod.position, Vector2(rod.size.x, 3.0)), Color(0.42, 0.3, 0.17))
	for side in [-1.0, 1.0]:
		var end := Vector2(side * (half + 22.0), -1.0)
		draw_circle(end, 8.0, Color(0.55, 0.4, 0.18))
		draw_circle(end + Vector2(-2.0, -2.0), 3.5, Color(0.95, 0.8, 0.45, 0.8))
	# Cords up to the top of the screen.
	draw_line(Vector2(-half + 10.0, -7.0), Vector2(0.0, -position.y - 10.0), Color(0.3, 0.22, 0.12, 0.8), 2.0, true)
	draw_line(Vector2(half - 10.0, -7.0), Vector2(0.0, -position.y - 10.0), Color(0.3, 0.22, 0.12, 0.8), 2.0, true)
