extends SceneTree
## Filmstrip of the Root status look (root_bind_vfx.gd): roots burst out, hold, then
## retreat when the status ends, on a Hero, a Soldier and an enemy of a staged battle.
## Needs a renderer: xvfb-run godot --path . --rendering-driver opengl3 --fixed-fps 30
##   -s res://tools/vfx_preview/root_preview.gd   (env OUT = folder for root.jpg)

const FRAMES := [1, 3, 5, 8, 12, 20, 34, 50, 56, 59, 62, 66]


func _initialize() -> void:
	call_deferred("_go")


func _go() -> void:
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
	for i in 4:
		await process_frame
	var status := StatusDefinition.new()
	status.id = &"status.preview_root"
	status.display_name = "Root"
	status.prevents_movement = true
	status.default_duration = 1.8
	var picks: Array = []
	for kind in [CombatUnitSnapshot.UnitKind.HERO, CombatUnitSnapshot.UnitKind.SOLDIER]:
		for c in session.combatants:
			if c.snapshot.team == CombatUnitSnapshot.Team.PLAYER and c.snapshot.unit_kind == kind:
				picks.append(c)
				break
	for c in session.combatants:
		if c.snapshot.team == CombatUnitSnapshot.Team.ENEMY:
			picks.append(c)
			break
	for c in session.combatants:
		if not picks.has(c):
			c.visible = false
	for c in picks:
		c.apply_status(status, c, &"")
	var rows: Array = []
	for c in picks:
		rows.append([])
	for frame in FRAMES[FRAMES.size() - 1] + 1:
		await RenderingServer.frame_post_draw
		if not FRAMES.has(frame):
			continue
		var img := root.get_texture().get_image()
		if frame == 20:
			img.save_jpg(OS.get_environment("OUT").path_join("root_full.jpg"), 0.8)
		for i in picks.size():
			var c: Combatant = picks[i]
			var feet: Vector2 = root.get_final_transform() * (c.get_global_transform_with_canvas() * c.feet_offset())
			var half := Vector2i(66, 72)
			var centre := Vector2i(feet) + Vector2i(0, -40)
			var r := Rect2i(centre - half, half * 2).intersection(Rect2i(Vector2i.ZERO, img.get_size()))
			var crop := img.get_region(r)
			crop.resize(220, 240)
			crop.convert(Image.FORMAT_RGB8)
			rows[i].append(crop)
	var strip := Image.create(220 * FRAMES.size(), 240 * picks.size(), false, Image.FORMAT_RGB8)
	for i in rows.size():
		for k in rows[i].size():
			strip.blit_rect(rows[i][k], Rect2i(Vector2i.ZERO, Vector2i(220, 240)), Vector2i(k * 220, i * 240))
	strip.save_jpg(OS.get_environment("OUT").path_join("root.jpg"), 0.88)
	quit()
