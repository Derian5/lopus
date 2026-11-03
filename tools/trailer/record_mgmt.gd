extends SceneTree
## Trailer footage of the management screen (landscape, --write-movie or SHOT png dir).
## Env: MODE (shop | field | abilities | encounter | stats | still), DUR, STATS (dir), SHOT (png dir for still)
var main
var screen
var run: RunState

func _initialize() -> void:
	call_deferred("_run")

func _make_run() -> RunState:
	var reg = root.get_node("ContentRegistry")
	var r := DemoRunFactory.create_starting_run(31337, [&"hero.ashen_duelist", &"hero.glass_arcanist", &"hero.thorn_warden"])
	r.gold = 640
	r.encounter_index = 4
	var jobs := [&"job.militia", &"job.archer", &"job.archer", &"job.warrior", &"job.priest", &"job.shieldbearer", &"job.militia", &"job.summoner", &"job.warrior", &"job.militia"]
	for i in r.soldiers.size():
		var j: StringName = jobs[i % jobs.size()]
		if not r.unlocked_job_ids.has(j):
			r.unlocked_job_ids.append(j)
		r.job_capacities[String(j)] = 4
		r.soldiers[i].current_job_id = j
		r.soldiers[i].veterancy_level = [0, 1, 2, 1, 3, 0, 2, 1, 0, 1][i % 10]
	for h in r.heroes:
		h.level = 4
	r.available_encounter_ids.clear()
	for frag in ["ogres_attack", "hexers_mire"]:
		for d in reg.definitions.values():
			if d is EncounterDefinition and String(d.id).contains(frag):
				r.available_encounter_ids.append(d.id)
				break
	if OS.get_environment("MODE") == "encounter":
		r.selected_encounter_id = &""
	else:
		r.selected_encounter_id = r.available_encounter_ids[0]
	var given := 0
	for d in reg.definitions.values():
		if d is ItemDefinition and given < 2:
			r.inventory.create_item(d.id)
			given += 1
	return r

var cursor: Polygon2D

func _make_cursor() -> void:
	var layer := CanvasLayer.new()
	layer.layer = 120
	root.add_child(layer)
	cursor = Polygon2D.new()
	cursor.polygon = PackedVector2Array([Vector2(0, 0), Vector2(0, 30), Vector2(8, 23), Vector2(14, 36), Vector2(19, 34), Vector2(13, 21), Vector2(23, 21)])
	cursor.color = Color(0.98, 0.94, 0.86)
	var outline := Line2D.new()
	outline.points = cursor.polygon
	outline.closed = true
	outline.width = 2.5
	outline.default_color = Color(0.08, 0.05, 0.03)
	cursor.add_child(outline)
	cursor.visible = false
	layer.add_child(cursor)

## Moves the drawn cursor smoothly to a global point over n frames.
func _glide(to: Vector2, n: int) -> void:
	cursor.visible = true
	var from := cursor.position
	for i in n:
		var u := float(i + 1) / n
		cursor.position = from.lerp(to, u * u * (3.0 - 2.0 * u))
		await process_frame

func _run() -> void:
	main = load("res://main.tscn").instantiate()
	root.add_child(main)
	await process_frame
	_make_cursor()
	run = _make_run()
	main.active_run = run
	var mode0 := OS.get_environment("MODE")
	if mode0 == "ability":
		run.heroes[0].level = 5
		run.pending_hero_ability_reward.queue_level_ups(run.heroes[0].unique_id, 1)
		HeroAbilityRewardService.prepare_reward(run, root.get_node("ContentRegistry"))
	if mode0 == "encounter":
		main.show_encounter_choice()
	else:
		main.show_management()
	screen = main.current_screen
	if OS.get_environment("STATS") != "" and "statistics_directory" in screen:
		screen.statistics_directory = OS.get_environment("STATS")
	var mode := OS.get_environment("MODE")
	var frames := int(float(OS.get_environment("DUR")) * 30.0)
	for i in 6:
		await process_frame
	await _script(mode, frames)
	quit()

func _shot(name: String) -> void:
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(OS.get_environment("SHOT").path_join(name + ".png"))

func _script(mode: String, frames: int) -> void:
	if mode == "still":
		DirAccess.make_dir_recursive_absolute(OS.get_environment("SHOT"))
		await _shot("default")
		screen.set_field_view(true)
		for i in 10: await process_frame
		await _shot("field")
		screen.set_statistics_view()
		for i in 10: await process_frame
		await _shot("stats_overview")
		for s in [1, 6, 7]:
			screen.get_node("%StatisticsPanel")._set_section(s)
			for i in 8: await process_frame
			await _shot("stats_%d" % s)
		return
	var done := 0
	if mode == "shop":
		var offers: Array = run.market.offers.map(func(o): return o.offer_id)
		cursor.position = Vector2(1500, 900)
		await _glide(Vector2(1560, 300), 10)
		screen._buy_market_offer(offers[0])
		for i in 8: await process_frame
		await _glide(Vector2(1560, 610), 8)
		screen._buy_market_offer(offers[2])
		for i in 8: await process_frame
		await _glide(Vector2(1440, 215), 8)
		screen._on_market_reroll_pressed()
		done = 42
	elif mode == "field":
		screen.set_field_view(true)
		for i in 6: await process_frame
		var preview = screen.get_node("%BattlefieldPreview")
		var ids: Array = preview.player_positions().keys()
		cursor.position = Vector2(1500, 800)
		for k in 2:
			var id: String = ids[[0, 3][k]]
			var token: Dictionary = preview._token(id)
			var at: Vector2 = preview._to_screen(token.pos)
			await _glide(preview.get_global_transform() * at, 8)
			var press := InputEventMouseButton.new()
			press.button_index = MOUSE_BUTTON_LEFT
			press.pressed = true
			press.position = at
			preview._gui_input(press)
			var target := at + Vector2([210.0, 260.0][k], [70.0, -90.0][k])
			for i in 14:
				var u := float(i + 1) / 14.0
				var motion := InputEventMouseMotion.new()
				motion.position = at.lerp(target, u * u * (3.0 - 2.0 * u))
				preview._gui_input(motion)
				cursor.position = preview.get_global_transform() * motion.position
				await process_frame
			var release := InputEventMouseButton.new()
			release.button_index = MOUSE_BUTTON_LEFT
			release.pressed = false
			release.position = target
			preview._gui_input(release)
			for i in 4: await process_frame
		done = 52
	elif mode == "ability":
		for i in 6: await process_frame
		var popup = screen.get_node("%HeroAbilityRewardPopup")
		cursor.position = Vector2(1300, 900)
		await _glide(Vector2(690, 560), 10)
		for i in 4: await process_frame
		await _glide(Vector2(1230, 560), 10)
		for i in 6: await process_frame
		if run.pending_hero_ability_reward.offers.size() > 1:
			popup._on_offer_pressed(run.pending_hero_ability_reward.offers[1].offer_id)
		done = 30
	elif mode == "encounter":
		for i in 10: await process_frame
		var cards: Array = screen.get_node("%Cards").get_children()
		cursor.position = Vector2(960, 1000)
		for c in cards.size():
			var card: Control = cards[c]
			await _glide(card.get_global_rect().get_center(), 8)
			for panel in card.find_children("*", "Control", true, false):
				if panel.has_signal("mouse_entered") and panel.mouse_entered.get_connections().size() > 0:
					panel.mouse_entered.emit()
			for i in 6: await process_frame
			for panel in card.find_children("*", "Control", true, false):
				if panel.mouse_exited.get_connections().size() > 0:
					panel.mouse_exited.emit()
		done = 10 + cards.size() * 14
	elif mode == "stats":
		screen.set_statistics_view()
		var panel = screen.get_node("%StatisticsPanel")
		panel.scope.select(1)
		panel._rebuild()
		for i in 22: await process_frame
		for s in [1, 6]:
			panel._set_section(s)
			for i in 20: await process_frame
		done = 62
	for i in maxi(0, frames - done):
		await process_frame
