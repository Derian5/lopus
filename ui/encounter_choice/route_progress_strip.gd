class_name RouteProgressStrip
extends Control

## The act's road as a strip of nodes above the Encounter cards: battles behind
## (sealed), the coming battle (glowing), battles ahead (dim), scripted events between
## them (small diamonds) and the act's Boss at the end (a crowned skull node).

var battle_count := 13
var current_index := 0
var act := 1
var event_after: Array[int] = []
var has_boss := true
var time := 0.0


func setup(run_state: RunState) -> void:
	custom_minimum_size = Vector2(0.0, 64.0)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	act = run_state.current_act
	current_index = run_state.encounter_index
	event_after.clear()
	var registry := get_node_or_null("/root/ContentRegistry")
	var route := registry.get_definition(RunState.ROUTE_DEFINITION_ID, false) as RouteDefinition if registry != null else null
	if route != null:
		battle_count = route.final_encounter_index(act) + 1
		# Act I ends at its Boss; Act II at the last battle for the crown (gold).
		has_boss = true
		for completed in range(1, battle_count):
			if route.post_battle_event_id(act, completed) != &"":
				event_after.append(completed - 1)
	queue_redraw()


func _process(delta: float) -> void:
	time += delta
	queue_redraw()


func _draw() -> void:
	if battle_count <= 0:
		return
	var font := get_theme_default_font()
	var number_font := get_theme_font(&"font", &"NumberLabel") if has_theme_font(&"font", &"NumberLabel") else font
	var width := minf(size.x, 64.0 * battle_count + 80.0)
	var left := (size.x - width) * 0.5 + 40.0
	var right := left + width - 80.0
	var y := 26.0
	var step := (right - left) / maxf(battle_count - 1, 1)
	var gold := UiStyle.GOLD
	var bronze := UiStyle.BRONZE
	var dim := Color(0.42, 0.36, 0.3, 0.7)
	# The road: walked part in gold, the rest dashed.
	var walked_x := left + step * current_index
	draw_line(Vector2(left, y), Vector2(walked_x, y), Color(gold, 0.75), 3.0, true)
	var x := walked_x
	while x < right:
		draw_line(Vector2(x, y), Vector2(minf(x + 7.0, right), y), dim, 2.0, true)
		x += 13.0
	# "ACT I" plate at the start.
	var act_text := "ACT %s" % ["I", "II", "III"][clampi(act - 1, 0, 2)]
	draw_string(font, Vector2(left - 120.0, y + 6.0), act_text, HORIZONTAL_ALIGNMENT_RIGHT, 90.0, 17, Color(gold, 0.9))
	for after in event_after:
		var ex := left + step * (after + 0.5)
		var seen := after < current_index
		var color := Color(0.68, 0.55, 0.9, 0.95 if not seen else 0.55)
		var diamond := PackedVector2Array([Vector2(ex, y - 7), Vector2(ex + 7, y), Vector2(ex, y + 7), Vector2(ex - 7, y)])
		draw_colored_polygon(diamond, Color(0.08, 0.06, 0.1))
		diamond.append(diamond[0])
		draw_polyline(diamond, color, 1.6, true)
	for index in battle_count:
		var center := Vector2(left + step * index, y)
		var is_boss := has_boss and index == battle_count - 1
		var radius := 9.0
		if index < current_index:
			draw_circle(center, radius, Color(0.22, 0.15, 0.08))
			draw_arc(center, radius, 0.0, TAU, 24, Color(bronze, 0.9), 1.6, true)
			# A tick: won.
			draw_polyline(PackedVector2Array([center + Vector2(-4, 0), center + Vector2(-1, 3.5), center + Vector2(4.5, -3.5)]), Color(gold, 0.85), 2.0, true)
		elif index == current_index:
			var pulse := 0.5 + 0.5 * sin(time * 3.0)
			for ring in 4:
				draw_circle(center, radius + 4.0 + ring * 3.0 + pulse * 2.0, Color(gold, 0.07))
			draw_circle(center, radius + 3.0, Color(0.3, 0.2, 0.08))
			draw_arc(center, radius + 3.0, 0.0, TAU, 32, gold, 2.4, true)
			draw_circle(center, 4.0 + pulse, Color(1.0, 0.9, 0.6))
		else:
			draw_circle(center, radius - 1.0, Color(0.06, 0.05, 0.04, 0.95))
			draw_arc(center, radius - 1.0, 0.0, TAU, 24, dim, 1.4, true)
		if is_boss:
			_draw_boss_node(center, index == current_index)
		# Battle numbers under the nodes, every node for short acts.
		if index == current_index or battle_count <= 13:
			var label := str(index + 1)
			var color := gold if index == current_index else (Color(bronze, 0.8) if index < current_index else dim)
			draw_string(number_font, Vector2(center.x - 20.0, y + 34.0), label, HORIZONTAL_ALIGNMENT_CENTER, 40.0, 15 if index != current_index else 17, color)


func _draw_boss_node(center: Vector2, current: bool) -> void:
	var red := Color(0.86, 0.2, 0.16) if act == 1 else UiStyle.GOLD
	var radius := 15.0
	draw_circle(center, radius + 5.0, Color(red, 0.12 + (0.1 * (0.5 + 0.5 * sin(time * 2.0)))))
	draw_circle(center, radius, Color(0.14, 0.03, 0.02))
	draw_arc(center, radius, 0.0, TAU, 36, red if not current else UiStyle.GOLD, 2.2, true)
	# A skull with a crown.
	var bone := Color(0.92, 0.84, 0.72)
	draw_circle(center + Vector2(0, 1), 7.0, bone)
	draw_rect(Rect2(center + Vector2(-4.0, 5.0), Vector2(8.0, 4.0)), bone)
	draw_circle(center + Vector2(-2.6, 1.0), 1.9, Color(0.14, 0.03, 0.02))
	draw_circle(center + Vector2(2.6, 1.0), 1.9, Color(0.14, 0.03, 0.02))
	var crown := PackedVector2Array([
		center + Vector2(-7, -5), center + Vector2(-7, -12), center + Vector2(-3.5, -8), center + Vector2(0, -13),
		center + Vector2(3.5, -8), center + Vector2(7, -12), center + Vector2(7, -5),
	])
	draw_colored_polygon(crown, UiStyle.GOLD)
