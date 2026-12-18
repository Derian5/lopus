extends "res://tools/trailer/record_mgmt.gd"

func _run() -> void:
	main = load("res://main.tscn").instantiate()
	root.add_child(main)
	await snap("menu")
	main.show_hero_selection()
	await snap("heroes")
	run = _make_run()
	main.active_run = run
	main.show_management()
	screen = main.current_screen
	await snap("army")
	screen._select_unit("soldier", 1)
	await snap("soldier")
	screen.set_field_view(true)
	await snap("field")
	screen.set_statistics_view()
	await snap("stats")
	run.selected_encounter_id = &""
	main.show_encounter_choice()
	await snap("encounter")
	run.selected_encounter_id = run.available_encounter_ids[0]
	run.heroes[0].level = 5
	run.pending_hero_ability_reward.queue_level_ups(run.heroes[0].unique_id, 1)
	HeroAbilityRewardService.prepare_reward(run, root.get_node("ContentRegistry"))
	main.show_management()
	await snap("ability")
	run.run_phase = &"execution"
	main.show_execution()
	await snap("execution")
	run = _make_run()
	run.run_phase = &"combat"
	screen = main._replace_screen(main.COMBAT_SCENE)
	screen.setup_run(run, 11)
	for i in 80:
		await process_frame
	await snap("battle")
	# Force a result only on this disposable run to inspect the reward panel.
	if screen.combat_session.battle_active:
		screen.combat_session._finish_battle(&"player", false)
	await snap("rewards")
	quit()

func snap(key: String) -> void:
	for i in 16:
		await process_frame
	await RenderingServer.frame_post_draw
	var image := root.get_texture().get_image()
	var folder := OS.get_environment("OUT")
	image.save_png(folder.path_join(key + ".png"))
	image.resize(640, 360, Image.INTERPOLATE_LANCZOS)
	image.save_jpg(folder.path_join(key + ".jpg"), 0.9)
