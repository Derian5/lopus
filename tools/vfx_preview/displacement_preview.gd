extends SceneTree
## Filmstrips of the instant-move pseudo-animations (displacement_vfx.gd) in a staged
## battle: a leap slam across the field (with knockbacks), a heavy shove and a blink.
## Needs a renderer: xvfb-run godot --path . --rendering-driver opengl3 --fixed-fps 30
##   -s res://tools/vfx_preview/displacement_preview.gd   (env OUT; SCENES=leap,shove,blink)

func _initialize() -> void:
	call_deferred("_go")


func _go() -> void:
	var scenes := OS.get_environment("SCENES").split(",") if OS.get_environment("SCENES") != "" else PackedStringArray(["leap", "shove", "blink"])
	for scene in scenes:
		await _scene(scene)
	quit()


func _scene(scene: String) -> void:
	var reg = root.get_node("ContentRegistry")
	var heroes: Array[StringName] = [&"hero.ashen_duelist", &"hero.glass_arcanist", &"hero.test_vanguard"]
	var run := DemoRunFactory.create_starting_run(3, heroes)
	var enc: EncounterDefinition
	for d in reg.definitions.values():
		if d is EncounterDefinition and String(d.id).contains("raider_line"):
			enc = d
	var session: CombatSession = load("res://combat/combat_session.tscn").instantiate()
	root.add_child(session)
	session.size = FormationService.REFERENCE_ARENA
	var s := float(root.get_visible_rect().size.x) / FormationService.REFERENCE_ARENA.x
	session.scale = Vector2(s, s)
	session.setup(CombatSnapshotBuilder.build_player_army(run, reg), CombatDemoFactory.create_enemy_army_from_encounter(enc, 1.0, 1), 2)
	for i in 8:
		await process_frame
	var hero: Combatant
	var enemies: Array = []
	for c in session.combatants:
		if c.snapshot.unit_kind == CombatUnitSnapshot.UnitKind.HERO and hero == null:
			hero = c
		if c.snapshot.team == CombatUnitSnapshot.Team.ENEMY:
			enemies.append(c)
	enemies.sort_custom(func(a, b): return a.position.x < b.position.x)
	var target: Combatant = enemies[0]
	var from := hero.position
	var centre := Vector2.ZERO
	match scene:
		"leap":
			session.perform_leap_slam(hero, target, 50.0, 220.0, 180.0, 0.5, &"ability.wrath_leap_slam", &"effect.x")
			centre = (from + hero.position) * 0.5 + Vector2(0, -60)
		"shove":
			from = target.position
			session.apply_lust_basic_knockback(hero, target, 200.0, 0.5, &"ability.lust_heartbreaker", &"effect.x")
			centre = (from + target.position) * 0.5 + Vector2(0, -60)
		"blink":
			session.teleport_to_farthest_enemy(hero, &"ability.greed_shadowstep")
			centre = (from + hero.position) * 0.5 + Vector2(0, -60)
	var frames: Array[Image] = []
	for i in 21:
		await RenderingServer.frame_post_draw
		var img := root.get_texture().get_image()
		var c := Vector2i(session.get_node("Units").get_global_transform_with_canvas() * centre)
		var half := Vector2i(560, 330) if scene != "shove" else Vector2i(360, 230)
		var r := Rect2i(c - half, half * 2).intersection(Rect2i(Vector2i.ZERO, img.get_size()))
		var crop := img.get_region(r)
		crop.resize(320, 200)
		crop.convert(Image.FORMAT_RGB8)
		frames.append(crop)
	var strip := Image.create(320 * 7, 200 * 3, false, Image.FORMAT_RGB8)
	for i in frames.size():
		strip.blit_rect(frames[i], Rect2i(Vector2i.ZERO, Vector2i(320, 200)), Vector2i((i % 7) * 320, (i / 7) * 200))
	strip.save_jpg(OS.get_environment("OUT").path_join(scene + ".jpg"), 0.85)
	session.queue_free()
	await process_frame
