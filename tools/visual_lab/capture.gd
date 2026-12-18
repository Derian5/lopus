extends SceneTree

func _initialize() -> void:
	call_deferred("_capture")

func _capture() -> void:
	var folder := OS.get_environment("OUT")
	if folder.is_empty():
		quit(1)
		return
	var registry = root.get_node("ContentRegistry")
	var run := DemoRunFactory.create_starting_run(7, [&"hero.army_support", &"hero.control_savant", &"hero.ashen_duelist"])
	run.gold = 900
	var items: Array[String] = []
	for definition in registry.definitions.values():
		if definition is ItemDefinition and definition.allowed_job_ids.is_empty():
			items.append(String(definition.id))
	items.sort()
	for id in items.slice(0, 5):
		run.inventory.create_item(StringName(id))
	var scene = load("res://ui/management/management.tscn").instantiate()
	root.add_child(scene)
	scene.setup(run)
	for i in 6:
		await process_frame
	for variant in ["A", "B", "C"]:
		if variant != "A":
			_style(scene, variant)
		for i in 5:
			await process_frame
		await RenderingServer.frame_post_draw
		var image := root.get_texture().get_image()
		if image.save_png(folder.path_join(variant + ".png")) != OK:
			quit(1)
			return
	quit()

func _style(scene: Node, variant: String) -> void:
	var portrait := scene.get_node("%PortraitFrame") as PanelContainer
	var title := scene.get_node("%SelectedTitle") as Label
	var stats := scene.get_node("%StatsGrid") as GridContainer
	var ornate := variant == "C"
	portrait.custom_minimum_size = Vector2(268, 322) if ornate else Vector2(230, 264)
	stats.columns = 2 if ornate else 3
	stats.add_theme_constant_override("v_separation", 15 if ornate else 10)
	title.add_theme_font_size_override("font_size", 44 if ornate else 36)
	var accent := Color("80e0ad") if ornate else Color("efc479")
	title.add_theme_color_override("font_color", accent)
	var frame := portrait.get_theme_stylebox("panel").duplicate() as StyleBoxFlat
	frame.border_color = accent
	frame.set_border_width_all(2)
	frame.shadow_color = Color(accent, 0.25)
	frame.shadow_size = 12 if ornate else 4
	portrait.add_theme_stylebox_override("panel", frame)
