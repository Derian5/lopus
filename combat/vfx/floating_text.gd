extends Node2D

## Floating combat numbers (presentation only): damage, critical hits and healing pop
## out of the unit, rise and fade. One node draws every number, so dozens of them cost
## a single draw call. CombatVfxDirector decides which hits deserve a number.

const MAX_ENTRIES := 140
const RISE := 46.0
## Font size from the lightest to the heaviest number (criticals add CRIT_EXTRA).
const MIN_SIZE := 12.0
const MAX_SIZE := 32.0
const CRIT_EXTRA := 6.0

## Entries: {position, text, color, size, age, life, drift, crit}
var entries: Array[Dictionary] = []
var font: Font


func _ready() -> void:
	z_as_relative = false
	z_index = 104
	var unshaded := CanvasItemMaterial.new()
	unshaded.light_mode = CanvasItemMaterial.LIGHT_MODE_UNSHADED
	material = unshaded
	var theme := ThemeDB.get_project_theme()
	font = ThemeDB.fallback_font
	if theme != null:
		# Lining numerals (the heading font's old-style digits read poorly at a glance).
		font = theme.get_font(&"font", &"NumberLabel") if theme.has_font(&"font", &"NumberLabel") else theme.default_font


## kind: &"damage_enemy" (hits on enemies), &"damage_ally" (hits on our units),
## &"crit", &"heal", &"burn", &"bleed", &"poison". weight 0..1: how much the hit
## mattered; heavier numbers are bigger, brighter, rise higher and stay longer.
func add(at: Vector2, amount: float, kind: StringName, weight := 0.5) -> void:
	if amount < 0.5:
		return
	while entries.size() >= MAX_ENTRIES:
		entries.pop_front()
	weight = clampf(weight, 0.0, 1.0)
	var text := str(roundi(amount))
	var color := Color(1.0, 0.93, 0.78)
	match kind:
		&"damage_ally":
			color = Color(1.0, 0.5, 0.42)
		&"crit":
			color = Color(1.0, 0.62, 0.16)
			text += "!"
		&"heal":
			color = Color(0.52, 1.0, 0.5)
			text = "+" + text
		&"burn":
			color = Color(1.0, 0.6, 0.25)
		&"bleed":
			color = Color(0.92, 0.22, 0.2)
		&"poison":
			color = Color(0.6, 0.95, 0.35)
	# Light hits are dim and muted; heavy ones glow toward white-hot.
	var muted := color.lerp(Color(0.55, 0.52, 0.5), 0.35)
	var shown := muted.lerp(color, clampf(weight * 1.6, 0.0, 1.0)).lerp(Color(1.0, 0.98, 0.9), clampf((weight - 0.7) * 1.2, 0.0, 0.35))
	shown.a = lerpf(0.62, 1.0, weight)
	var size := lerpf(MIN_SIZE, MAX_SIZE, pow(weight, 0.8)) + (CRIT_EXTRA if kind == &"crit" else 0.0)
	entries.append({
		"position": at + Vector2(randf_range(-14.0, 14.0), randf_range(-6.0, 4.0)),
		"text": text,
		"color": shown,
		"size": roundi(size),
		"age": 0.0,
		"life": lerpf(0.6, 1.25, weight) + (0.15 if kind == &"crit" else 0.0),
		"rise": lerpf(26.0, RISE + 14.0, weight),
		"drift": randf_range(-14.0, 14.0),
		"crit": kind == &"crit",
		"weight": weight,
	})
	queue_redraw()


func clear() -> void:
	entries.clear()
	queue_redraw()


func _process(delta: float) -> void:
	if entries.is_empty():
		return
	for entry in entries:
		entry.age += delta
	entries = entries.filter(func(entry: Dictionary) -> bool: return entry.age < entry.life)
	queue_redraw()


func _draw() -> void:
	if font == null:
		return
	for entry in entries:
		var t: float = entry.age / entry.life
		# Pop: overshoot in, settle, then rise and fade out over the last half.
		var pop: float = 1.0 + (0.6 if entry.crit else 0.15 + 0.3 * float(entry.weight)) * exp(-t * 18.0)
		var size := int(entry.size * pop)
		var alpha := clampf(t / 0.06, 0.0, 1.0) * clampf((1.0 - t) / 0.45, 0.0, 1.0)
		var rise: float = float(entry.rise) * (1.0 - pow(1.0 - t, 2.0))
		var text: String = entry.text
		var width := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
		var origin: Vector2 = entry.position + Vector2(entry.drift * t - width * 0.5, -rise)
		var color: Color = entry.color
		var outline := 5 if entry.crit else (3 if float(entry.weight) < 0.3 else 4)
		draw_string_outline(font, origin, text, HORIZONTAL_ALIGNMENT_LEFT, -1, size, outline, Color(0.05, 0.02, 0.01, 0.9 * alpha * color.a))
		draw_string(font, origin, text, HORIZONTAL_ALIGNMENT_LEFT, -1, size, Color(color, alpha * color.a))
