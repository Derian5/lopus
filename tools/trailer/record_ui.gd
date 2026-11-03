extends SceneTree
## Trailer footage of menus (landscape, --write-movie). Env: MODE (menu | hero), DUR.
## hero: picks the centre card, flips to the next one, picks it, and so on.
func _initialize() -> void:
	call_deferred("_run")
func _run() -> void:
	var main = load("res://main.tscn").instantiate()
	root.add_child(main)
	await process_frame
	var mode := OS.get_environment("MODE")
	if mode == "hero":
		main.show_hero_selection()
	var frames := int(float(OS.get_environment("DUR")) * 30.0)
	for i in frames:
		await process_frame
		if mode != "hero":
			continue
		var screen = main.current_screen
		if i in [18, 48, 78]:
			screen._on_card_requested(screen.center_card)
		elif i in [33, 63]:
			screen._on_next_pressed()
	quit()
