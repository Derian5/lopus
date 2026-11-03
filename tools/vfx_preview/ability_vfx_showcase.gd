extends SceneTree
## Renders every ability signature (CombatVfx.ABILITY_VFX) on a real unit over the
## battlefield and saves a crop per effect. Needs a renderer:
## xvfb-run godot --path . --rendering-driver opengl3 -s res://tools/vfx_preview/ability_vfx_showcase.gd  (env OUT)
const VFX := preload("res://combat/vfx/combat_vfx.gd")

func _initialize() -> void:
	call_deferred("_go")

func _go() -> void:
	var reg = root.get_node("ContentRegistry")
	var heroes: Array[StringName] = [&"hero.ashen_duelist", &"hero.glass_arcanist", &"hero.thorn_warden"]
	var run := DemoRunFactory.create_starting_run(5, heroes)
	var enc: EncounterDefinition
	for d in reg.definitions.values():
		if d is EncounterDefinition and String(d.id).contains("raider_line"): enc = d
	var session: CombatSession = load("res://combat/combat_session.tscn").instantiate()
	root.add_child(session)
	session.size = FormationService.REFERENCE_ARENA
	var scale := float(root.get_visible_rect().size.x) / FormationService.REFERENCE_ARENA.x
	session.scale = Vector2(scale, scale)
	session.setup(CombatSnapshotBuilder.build_player_army(run, reg), CombatDemoFactory.create_enemy_army_from_encounter(enc, 1.0, 1), 3)
	for i in 20: await process_frame
	session.process_mode = Node.PROCESS_MODE_DISABLED
	session.get_node("Effects").process_mode = Node.PROCESS_MODE_ALWAYS
	var hero: Combatant
	for c in session.combatants:
		if c.snapshot.unit_kind == CombatUnitSnapshot.UnitKind.HERO:
			hero = c
			break
	var done := {}
	for id in VFX.ABILITY_VFX:
		var entry: Dictionary = VFX.ABILITY_VFX[id]
		if done.has(entry.fx): continue
		done[entry.fx] = true
		session.vfx_director._play_signature(entry, hero, Color.WHITE)
		var frames := int(VFX.ATLASES[entry.fx].frames)
		for i in maxi(4, frames / 3): await process_frame
		await RenderingServer.frame_post_draw
		var img := root.get_texture().get_image()
		var p := Vector2i(session.get_global_transform_with_canvas() * hero.feet_position())
		var r := Rect2i(p - Vector2i(260, 380), Vector2i(520, 460)).intersection(Rect2i(Vector2i.ZERO, img.get_size()))
		img.get_region(r).save_jpg(OS.get_environment("OUT").path_join("%s.jpg" % entry.fx), 0.85)
		for c in session.get_node("Effects").get_children(): c.queue_free()
		for i in 3: await process_frame
	quit()
