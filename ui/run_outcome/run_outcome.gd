extends Control


signal new_run_requested
signal main_menu_requested

var summary_root: VBoxContainer


func setup(run_status: StringName, act: int, encounter_index: int, run_state: RunState = null) -> void:
	if run_status == RunState.STATUS_DEFEAT:
		%Eyebrow.text = "THE ARMY HAS FALLEN"
		%Title.text = "RUN DEFEAT"
		%Body.text = "The campaign ended in Act %d after %d completed battles in this act.\nThe next run begins with a fresh army, market, and route." % [act, encounter_index]
	else:
		%Eyebrow.text = "STEAM DEMO COMPLETE"
		%Title.text = "THE WAR CONTINUES"
		var registry := get_node_or_null("/root/ContentRegistry")
		var route := registry.get_definition(RunState.ROUTE_DEFINITION_ID, false) as RouteDefinition if registry != null else null
		var campaign := "You survived Act I and completed all %d battles of Act II." % route.act_two_battle_count if route != null else "You survived Act I and completed Act II."
		%Body.text = campaign + "\nThank you for playing Can Be Only One Hero."
	var victory := run_status != RunState.STATUS_DEFEAT
	var ornament := $Center/Panel/Ornament as OrnateFrame
	ornament.accent_color = UiStyle.GOLD if victory else Color(0.86, 0.3, 0.24)
	ornament.corner_gem = &"gold" if victory else &"red"
	%Eyebrow.add_theme_color_override("font_color", Color(0.98, 0.84, 0.5) if victory else Color(0.95, 0.55, 0.45))
	if run_state != null:
		_build_summary(run_state, victory)
	%NewRunButton.grab_focus()


func set_status(message: String) -> void:
	%StatusLabel.text = message


func _on_new_run_pressed() -> void:
	new_run_requested.emit()


func _on_main_menu_pressed() -> void:
	main_menu_requested.emit()


# --- run summary --------------------------------------------------------------------

## The illustration (the company's Heroes at dusk, graves for the fallen) and the run
## totals: battles won, foes slain, soldiers lost, gold, and the run's best Hero.
func _build_summary(run_state: RunState, victory: bool) -> void:
	if summary_root != null:
		summary_root.queue_free()
	$Center/Panel.custom_minimum_size = Vector2(860.0, 0.0)
	%Body.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	summary_root = VBoxContainer.new()
	summary_root.name = "RunSummary"
	summary_root.add_theme_constant_override("separation", 16)
	%Body.add_sibling(summary_root)
	var registry := get_node_or_null("/root/ContentRegistry")
	var statistics := run_state.run_statistics
	var best := _best_hero(run_state, statistics)
	var illustration := OutcomeIllustration.new()
	illustration.custom_minimum_size = Vector2(0.0, 230.0)
	summary_root.add_child(illustration)
	illustration.setup(run_state, victory, best)

	var tiles := HBoxContainer.new()
	tiles.add_theme_constant_override("separation", 12)
	summary_root.add_child(tiles)
	var won := int(statistics.get("battles_won", _battles_won_fallback(run_state, registry)))
	tiles.add_child(_stat_tile("BATTLES WON", str(won), UiStyle.GOLD))
	tiles.add_child(_stat_tile("FOES SLAIN", str(int(statistics.get("enemies_slain", 0))), Color(0.92, 0.5, 0.36)))
	tiles.add_child(_stat_tile("SOLDIERS LOST", str(int(statistics.get("soldiers_lost", 0))), Color(0.72, 0.68, 0.62)))
	tiles.add_child(_stat_tile("BATTLE GOLD", str(int(statistics.get("gold_earned", 0))), UiStyle.GOLD))

	if best != null:
		summary_root.add_child(_best_hero_row(best, statistics, registry))


func _battles_won_fallback(run_state: RunState, registry: Node) -> int:
	var route := registry.get_definition(RunState.ROUTE_DEFINITION_ID, false) as RouteDefinition if registry != null else null
	if run_state.current_act >= 2 and route != null:
		return route.act_one_boss_wave + run_state.encounter_index
	return run_state.encounter_index


## The Hero with the most damage plus healing over the run (highest level without
## recorded statistics).
func _best_hero(run_state: RunState, statistics: Dictionary) -> HeroState:
	var heroes: Dictionary = statistics.get("heroes", {})
	var best: HeroState
	var best_score := -1.0
	for hero in run_state.heroes:
		var entry: Dictionary = heroes.get(hero.unique_id, {})
		var score := float(entry.get("damage_dealt", 0.0)) + float(entry.get("healing", 0.0))
		if entry.is_empty():
			score = hero.level * 0.001 + hero.xp * 0.000001
		if score > best_score:
			best_score = score
			best = hero
	return best


func _stat_tile(caption: String, value: String, color: Color) -> Control:
	var tile := PanelContainer.new()
	tile.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.06, 0.045, 0.03, 0.92)
	style.border_color = Color(UiStyle.BRONZE, 0.45)
	style.set_border_width_all(1)
	style.border_width_top = 2
	style.set_corner_radius_all(3)
	style.content_margin_top = 8
	style.content_margin_bottom = 10
	tile.add_theme_stylebox_override("panel", style)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 0)
	tile.add_child(column)
	var number := Label.new()
	number.text = value
	number.theme_type_variation = &"NumberLabel"
	number.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	number.add_theme_font_size_override("font_size", 34)
	number.add_theme_color_override("font_color", color)
	column.add_child(number)
	var label := Label.new()
	label.text = caption
	label.theme_type_variation = &"EyebrowLabel"
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.add_theme_font_size_override("font_size", 13)
	label.add_theme_color_override("font_color", UiStyle.GOLD_DIM)
	column.add_child(label)
	return tile


func _best_hero_row(hero: HeroState, statistics: Dictionary, registry: Node) -> Control:
	var definition := registry.get_definition(hero.definition_id, false) as HeroDefinition if registry != null else null
	var entry: Dictionary = (statistics.get("heroes", {}) as Dictionary).get(hero.unique_id, {})
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 14)
	var caption := Label.new()
	caption.text = "BEST HERO"
	caption.theme_type_variation = &"EyebrowLabel"
	caption.add_theme_font_size_override("font_size", 14)
	caption.add_theme_color_override("font_color", UiStyle.GOLD_DIM)
	row.add_child(caption)
	var name_label := Label.new()
	var hero_name := definition.display_name if definition != null else String(hero.definition_id)
	name_label.text = "%s  ·  Level %d" % [hero_name, hero.level]
	name_label.theme_type_variation = &"HeaderLabel"
	name_label.add_theme_font_size_override("font_size", 22)
	var colors: Dictionary = preload("res://combat/vfx/combat_vfx.gd").HERO_COLORS
	name_label.add_theme_color_override("font_color", Color(colors.get(hero.definition_id, UiStyle.GOLD)).lightened(0.25))
	row.add_child(name_label)
	if not entry.is_empty():
		var numbers := Label.new()
		numbers.text = "%d damage  /  %d kills%s" % [roundi(float(entry.get("damage_dealt", 0.0))), int(entry.get("kills", 0)), ("  /  %d healing" % roundi(float(entry.healing))) if float(entry.get("healing", 0.0)) >= 1.0 else ""]
		numbers.add_theme_font_size_override("font_size", 16)
		numbers.add_theme_color_override("font_color", UiStyle.TEXT_MUTED)
		row.add_child(numbers)
	return row


## Dusk over the field: the company's living Heroes stand on a ridge (the best one in
## front, a little larger), the fallen are swords planted in the ground. Victory gets a
## golden sky and rays, defeat a red sky with drifting smoke.
class OutcomeIllustration:
	extends Control

	var victory := false
	var time := 0.0
	var graves: Array[float] = []

	func setup(run_state: RunState, is_victory: bool, best: HeroState) -> void:
		victory = is_victory
		clip_contents = true
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		var living: Array[HeroState] = []
		var fallen := 0
		for hero in run_state.heroes:
			if hero.life_state == HeroState.ALIVE:
				living.append(hero)
			else:
				fallen += 1
		# Best Hero in the middle.
		living.sort_custom(func(a: HeroState, b: HeroState) -> bool: return a == best and b != best)
		var order: Array[HeroState] = []
		for index in living.size():
			if index % 2 == 0:
				order.push_back(living[index])
			else:
				order.push_front(living[index])
		var slots := order.size() + fallen
		var index := 0
		var positions: Array[float] = []
		for slot in slots:
			positions.append((slot + 1.0) / (slots + 1.0))
		# Graves at the outside, Heroes in the middle.
		graves.clear()
		var hero_positions: Array[float] = []
		var left_graves := fallen / 2
		for slot in slots:
			if slot < left_graves or slot >= left_graves + order.size():
				graves.append(positions[slot])
			else:
				hero_positions.append(positions[slot])
		for hero in order:
			var portrait := UnitPortrait.new()
			portrait.set_meta("x", hero_positions[index])
			portrait.set_meta("best", hero == best)
			add_child(portrait)
			portrait.setup(UnitPortrait.animation_id_for(hero.definition_id))
			index += 1
		resized.connect(_layout)
		_layout()

	func _layout() -> void:
		for child in get_children():
			if child is UnitPortrait:
				var best := bool(child.get_meta("best"))
				var height := 168.0 if best else 136.0
				var width := 160.0
				child.size = Vector2(width, height)
				child.position = Vector2(size.x * float(child.get_meta("x")) - width * 0.5, _ridge_y(float(child.get_meta("x"))) - height + 6.0)
				if not best:
					child.modulate = Color(0.82, 0.78, 0.74)
		queue_redraw()

	func _ridge_y(u: float) -> float:
		return size.y * (0.82 - 0.1 * sin(u * PI))

	func _process(delta: float) -> void:
		time += delta
		queue_redraw()

	func _draw() -> void:
		var top := Color(0.2, 0.12, 0.05) if victory else Color(0.14, 0.04, 0.04)
		var low := Color(0.86, 0.56, 0.22) if victory else Color(0.62, 0.16, 0.08)
		var bands := 16
		for band in bands:
			var t := float(band) / bands
			draw_rect(Rect2(0.0, size.y * t * 0.85, size.x, size.y * 0.85 / bands + 1.0), top.lerp(low, pow(t, 1.6)))
		var sun := Vector2(size.x * 0.5, size.y * 0.7)
		var sun_color := Color(1.0, 0.86, 0.5) if victory else Color(0.95, 0.35, 0.18)
		for ring in 10:
			draw_circle(sun, 150.0 - ring * 11.0, Color(sun_color, 0.035))
		draw_circle(sun, 38.0, Color(sun_color, 0.9))
		if victory:
			for ray in 12:
				var angle := PI + ray * PI / 11.0 + sin(time * 0.3) * 0.03
				var direction := Vector2(cos(angle), sin(angle))
				draw_line(sun + direction * 50.0, sun + direction * size.x, Color(1.0, 0.85, 0.5, 0.06), 10.0)
		else:
			for puff in 6:
				var x := fmod(puff * 173.0 + time * 12.0, size.x + 200.0) - 100.0
				var center := Vector2(x, size.y * (0.35 + 0.08 * sin(puff * 2.0)))
				for layer in 6:
					draw_circle(center + Vector2(layer * 9.0, -layer * 3.0), 80.0 - layer * 11.0, Color(0.05, 0.03, 0.03, 0.045))
		# The ridge.
		var ridge := PackedVector2Array()
		for step in 33:
			var u := step / 32.0
			ridge.append(Vector2(u * size.x, _ridge_y(u)))
		ridge.append(Vector2(size.x, size.y))
		ridge.append(Vector2(0.0, size.y))
		draw_colored_polygon(ridge, Color(0.05, 0.035, 0.03))
		# Graves: a sword planted in the ground with a little mound.
		for u in graves:
			var base := Vector2(u * size.x, _ridge_y(u) + 2.0)
			draw_set_transform(base, 0.06, Vector2.ONE)
			draw_rect(Rect2(-2.0, -62.0, 4.0, 62.0), Color(0.55, 0.55, 0.58))
			draw_rect(Rect2(-12.0, -62.0, 24.0, 4.0), Color(0.42, 0.3, 0.16))
			draw_rect(Rect2(-2.5, -78.0, 5.0, 16.0), Color(0.3, 0.2, 0.1))
			draw_circle(Vector2(0.0, -80.0), 4.0, Color(0.6, 0.45, 0.2))
			draw_set_transform(Vector2.ZERO)
			draw_set_transform(base, 0.0, Vector2(1.0, 0.3))
			draw_circle(Vector2.ZERO, 26.0, Color(0.09, 0.06, 0.05))
			draw_set_transform(Vector2.ZERO)
		draw_rect(Rect2(Vector2.ZERO, size), Color(UiStyle.BRONZE, 0.45), false, 1.0)
