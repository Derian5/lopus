extends Node2D
## Root (status that prevents movement): gnarled roots burst out of a cracked patch of
## earth and coil up around the unit's legs. Each root is a helix around the body, so
## the parts that pass behind the legs are drawn by a `front == false` twin that sits
## below the unit sprite and the parts in front by the `front == true` one above it.
## Owned and fed by unit_status_vfx.gd; purely presentational.

const ROOTS := 6
const SEGMENTS := 22
const BARK_DARK := Color(0.055, 0.032, 0.018)
const BARK := Color(0.29, 0.17, 0.085)
const BARK_SHADOW := Color(0.15, 0.085, 0.04)
const BARK_LIGHT := Color(0.58, 0.4, 0.22)
const MOSS := Color(0.3, 0.46, 0.14)
const LEAF := Color(0.3, 0.52, 0.16)
const SOIL := Color(0.16, 0.11, 0.07)

var front := true
## 0..1: how far the roots have grown out of the ground (retreats when the root ends).
var strength := 0.0
## Seconds since the roots started growing (drives the burst of soil).
var age := 0.0
var time := 0.0
var height := 128.0
var seed_value := 0


func _ready() -> void:
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR


func _root_params(index: int) -> Dictionary:
	var rnd := RandomNumberGenerator.new()
	rnd.seed = seed_value * 31 + index * 977 + 5
	return {
		"phase": TAU * float(index) / ROOTS + rnd.randf_range(-0.35, 0.35),
		"turns": rnd.randf_range(0.4, 0.75) * (1.0 if index % 2 == 0 else -1.0),
		"rise": rnd.randf_range(0.24, 0.46),
		"thick": rnd.randf_range(0.85, 1.25),
		"knot": rnd.randf_range(0.0, TAU),
		"delay": rnd.randf_range(0.0, 0.3),
		"sway": rnd.randf_range(0.0, TAU),
	}


func _body_radius() -> float:
	return clampf(height * 0.17, 12.0, 38.0)


## Point on root `p` at parameter t (0 = ground, 1 = tip) and its depth (-1 back, 1 front).
func _root_point(p: Dictionary, t: float) -> Array:
	var w := _body_radius()
	var squeeze := 1.0 - 0.05 * (0.5 + 0.5 * sin(time * 3.2 + p.sway)) * t
	var angle: float = p.phase + p.turns * TAU * t + sin(time * 1.7 + p.sway) * 0.08 * t
	var radius := lerpf(w * 1.45, w * 0.62, pow(t, 0.7)) * squeeze
	var rise: float = p.rise * height * t
	# Gnarled: a slow irregular kink along the root, so it never reads as a clean spring.
	angle += (sin(t * 9.0 + p.knot) * 0.11 + sin(t * 23.0 + p.knot * 2.0) * 0.04) * t
	rise += sin(t * 13.0 + p.knot) * 1.6 * (height / 128.0) * t
	return [Vector2(cos(angle) * radius, sin(angle) * radius * 0.34 - rise), sin(angle)]


func _draw() -> void:
	if strength <= 0.0:
		return
	var w := _body_radius()
	var s := height / 128.0
	if not front:
		_draw_ground(w, s)
	for index in ROOTS:
		var p := _root_params(index)
		var grow := clampf((strength * 1.3 - p.delay) / 1.0, 0.0, 1.0)
		if grow <= 0.0:
			continue
		grow = 1.0 - pow(1.0 - grow, 2.2)
		_draw_root(p, grow, s)
	if front:
		_draw_soil_burst(w, s)


func _draw_ground(w: float, s: float) -> void:
	var a := minf(strength * 1.6, 1.0)
	# Churned, darkened earth with a soft edge.
	for k in 4:
		var r := w * (2.1 - k * 0.28)
		_ellipse(Vector2.ZERO, r, r * 0.36, Color(SOIL, a * (0.18 + k * 0.1)))
	# Radial cracks.
	var rnd := RandomNumberGenerator.new()
	rnd.seed = seed_value + 71
	for k in 9:
		var angle := TAU * k / 9.0 + rnd.randf_range(-0.2, 0.2)
		var length := w * rnd.randf_range(1.5, 2.3) * minf(strength * 1.4, 1.0)
		var points := PackedVector2Array()
		var at := Vector2(cos(angle), sin(angle) * 0.36) * w * 0.5
		points.append(at)
		for step in 3:
			var bend := angle + rnd.randf_range(-0.35, 0.35)
			at += Vector2(cos(bend), sin(bend) * 0.36) * length / 3.0
			points.append(at)
		draw_polyline(points, Color(0.05, 0.03, 0.015, a * 0.85), 1.6 * s, true)
	# Mounds of soil where each root breaks the surface.
	for index in ROOTS:
		var p := _root_params(index)
		var base: Vector2 = _root_point(p, 0.0)[0]
		_ellipse(base + Vector2(0, 1.5 * s), 6.5 * s, 2.8 * s, Color(0.1, 0.065, 0.035, a * 0.9))
		_ellipse(base + Vector2(-1.0 * s, 0.3 * s), 4.5 * s, 1.6 * s, Color(0.3, 0.2, 0.11, a * 0.7))


func _draw_root(p: Dictionary, grow: float, s: float) -> void:
	var count := maxi(2, int(ceil(SEGMENTS * grow)))
	var points: Array[Vector2] = []
	var depths: Array[float] = []
	for k in count + 1:
		var t := grow * float(k) / count
		var sample := _root_point(p, t)
		points.append(sample[0])
		depths.append(sample[1])
	var base_width: float = 8.5 * s * p.thick
	var widths: Array[float] = []
	for k in count + 1:
		var t := grow * float(k) / count
		widths.append(lerpf(base_width, 1.0 * s, pow(t, 0.75)) * (1.0 + 0.12 * sin(t * 17.0 + p.knot)))
	var visible_segments: Array[int] = []
	for k in count:
		if ((depths[k] + depths[k + 1]) * 0.5 >= 0.0) == front:
			visible_segments.append(k)
	# Pass 1: dark outline. Pass 2: shadowed body. Pass 3: lit upper half and grain.
	for k in visible_segments:
		draw_line(points[k], points[k + 1], BARK_DARK, widths[k] + 2.6 * s, true)
		draw_circle(points[k + 1], (widths[k + 1] + 2.6 * s) * 0.5, BARK_DARK)
	for k in visible_segments:
		var depth := (depths[k] + depths[k + 1]) * 0.5
		var shade := 0.75 + 0.25 * depth if front else 0.55 + 0.15 * (1.0 + depth)
		draw_line(points[k], points[k + 1], _shade(BARK_SHADOW, shade), widths[k], true)
		draw_circle(points[k + 1], widths[k + 1] * 0.5, _shade(BARK_SHADOW, shade))
	for k in visible_segments:
		var depth := (depths[k] + depths[k + 1]) * 0.5
		var shade := 0.75 + 0.25 * depth if front else 0.55 + 0.15 * (1.0 + depth)
		var a := points[k]
		var b := points[k + 1]
		var normal := (b - a).orthogonal().normalized()
		if normal.y > 0.0:
			normal = -normal
		var width := widths[k]
		draw_line(a + normal * width * 0.14, b + normal * width * 0.14, _shade(BARK, shade), width * 0.62, true)
		if not front:
			continue
		var t0 := float(k) / count * grow
		draw_line(a + normal * width * 0.3, b + normal * width * 0.3, Color(BARK_LIGHT, 0.75 * clampf(depth + 0.4, 0.0, 1.0)), maxf(width * 0.16, 0.7), true)
		# Bark grain: short dark notches across the root.
		if k % 2 == 1 and width > 3.0 * s:
			var mid := a.lerp(b, 0.5)
			draw_line(mid + normal * width * 0.42, mid - normal * width * 0.05, Color(BARK_DARK, 0.8), 0.9 * s, true)
		# Moss tufts near the ground.
		if t0 < 0.22 and k % 4 == 1:
			draw_circle(a + normal * width * 0.32, width * 0.22, _shade(MOSS, shade * 0.85))
			draw_circle(a + normal * width * 0.22 + (b - a) * 0.6, width * 0.15, _shade(MOSS, shade))
		# Thorns on the outer side.
		if k % 4 == 2 and grow > 0.4 and width > 2.0 * s:
			var tip := a.lerp(b, 0.5) + (normal * 0.8 + (b - a).normalized() * 0.5).normalized() * (width * 0.5 + 4.5 * s)
			draw_colored_polygon(PackedVector2Array([a + normal * width * 0.35, b + normal * width * 0.35, tip]), BARK_DARK)
	# Curled tip with a pair of leaves once the root has reached up.
	var tip_depth: float = depths[count]
	if (tip_depth >= 0.0) == front and grow > 0.55:
		var tip := points[count]
		var dir := (points[count] - points[count - 1]).normalized()
		var curl := PackedVector2Array()
		for k in 6:
			var angle := dir.angle() + (k / 5.0) * 2.4 * signf(p.turns)
			curl.append(tip + Vector2.from_angle(angle) * 3.2 * s * (1.0 - k / 7.0) - dir * 3.0 * s + Vector2.from_angle(dir.angle()) * 3.0 * s)
		draw_polyline(curl, BARK, 1.4 * s, true)
		if front:
			var leaf_size := 7.0 * s * clampf((grow - 0.55) / 0.3, 0.0, 1.0)
			var flutter := sin(time * 2.6 + p.sway) * 0.25
			_leaf(tip, dir.angle() - 0.9 + flutter, leaf_size)
			_leaf(points[maxi(count - 3, 0)], dir.angle() + 1.1 - flutter, leaf_size * 0.8)


func _shade(color: Color, amount: float) -> Color:
	return Color(color.r * amount, color.g * amount, color.b * amount, color.a)


func _leaf(at: Vector2, angle: float, size: float) -> void:
	if size <= 0.3:
		return
	var axis := Vector2.from_angle(angle)
	var side := axis.orthogonal()
	var points := PackedVector2Array()
	for k in 9:
		var t := k / 8.0
		points.append(at + axis * size * t + side * sin(t * PI) * size * 0.38)
	for k in range(7, 0, -1):
		var t := k / 8.0
		points.append(at + axis * size * t - side * sin(t * PI) * size * 0.38)
	draw_colored_polygon(points, LEAF)
	draw_line(at, at + axis * size * 0.9, Color(0.22, 0.4, 0.12), maxf(size * 0.08, 0.6), true)


func _draw_soil_burst(w: float, s: float) -> void:
	if age > 0.6:
		return
	var rnd := RandomNumberGenerator.new()
	rnd.seed = seed_value + 404
	for k in 14:
		var angle := rnd.randf_range(-PI, 0.0)
		var speed := rnd.randf_range(40.0, 95.0) * s
		var t := age
		var start := Vector2(cos(angle * 2.0) * w * 1.2, rnd.randf_range(-2.0, 3.0) * s)
		var at := start + Vector2(cos(angle) * speed * t * 0.8, sin(angle) * speed * t + 260.0 * s * t * t)
		if at.y > start.y + 2.0 and t > 0.1:
			continue
		var fade := 1.0 - age / 0.6
		draw_circle(at, rnd.randf_range(1.0, 2.4) * s, Color(0.22, 0.15, 0.08, fade))


func _ellipse(center: Vector2, rx: float, ry: float, color: Color) -> void:
	var points := PackedVector2Array()
	for k in 24:
		var angle := TAU * k / 24.0
		points.append(center + Vector2(cos(angle) * rx, sin(angle) * ry))
	draw_colored_polygon(points, color)
