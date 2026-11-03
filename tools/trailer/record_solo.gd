extends SceneTree
## Shorts footage: ONE hero (no army) against a horde, camera following the hero.
## Portrait output needs a cloud-only override.cfg (viewport 1080x1920); run with
##   xvfb-run godot --path . --rendering-driver opengl3 --fixed-fps 30 [--write-movie x.avi]
##   -s res://tools/trailer/record_solo.gd
## Env: HERO (id), ABILITIES (comma ids, equipped), LEVEL, ABILITY_LEVEL, ENEMIES
## ("enemy.raider*12,enemy.ogre_bonebreaker*3"), POWER, SEED, SCALE (arena zoom),
## DUR (seconds, stops early SETTLE s after the battle ends), LOG (json: kills, abilities,
## hp, result), COUNTER=1 draws a "KILLS n / total" counter.
var session: CombatSession
var moments: Array = []
var frame := 0
var kills := 0
var total := 0
var counter: Label
var hero: Combatant


func _initialize() -> void:
	call_deferred("_go")


func _env(key: String, fallback: String) -> String:
	return OS.get_environment(key) if OS.get_environment(key) != "" else fallback


func _go() -> void:
	var reg = root.get_node("ContentRegistry")
	var hero_id := StringName(_env("HERO", "hero.ashen_duelist"))
	# The run factory wants a trio; only HERO is put on the field.
	var heroes: Array[StringName] = [hero_id]
	for other in [&"hero.ashen_duelist", &"hero.glass_arcanist", &"hero.test_vanguard", &"hero.control_savant"]:
		if heroes.size() < 3 and other != hero_id:
			heroes.append(other)
	var run := DemoRunFactory.create_starting_run(int(_env("SEED", "17")), heroes)
	var state: HeroState
	for h in run.heroes:
		if h.definition_id == hero_id:
			state = h
	state.level = int(_env("LEVEL", "6"))
	state.ability_ids.clear()
	for id in _env("ABILITIES", "").split(",", false):
		state.unlock_ability(StringName(id))
		state.ability_levels[id] = int(_env("ABILITY_LEVEL", "3"))
		state.ability_ids.append(StringName(id))
	var players: Array[CombatUnitSnapshot] = []
	for snapshot in CombatSnapshotBuilder.build_player_army(run, reg):
		if snapshot.unit_kind == CombatUnitSnapshot.UnitKind.HERO and snapshot.definition_id == hero_id:
			players.append(snapshot)
	var ids: Array[StringName] = []
	for part in _env("ENEMIES", "enemy.raider*12,enemy.ogre_bonebreaker*2").split(",", false):
		var bits := part.split("*")
		for i in (int(bits[1]) if bits.size() > 1 else 1):
			ids.append(StringName(bits[0]))
	total = ids.size()
	var enemies: Array[CombatUnitSnapshot] = CombatDemoFactory._create_enemy_army_from_ids(ids, "enemy", null, float(_env("POWER", "1.0")), 2)
	var view := Vector2(root.get_visible_rect().size)
	var bg := ColorRect.new()
	bg.color = Color(0.05, 0.045, 0.04)
	bg.size = view
	root.add_child(bg)
	session = load("res://combat/combat_session.tscn").instantiate()
	root.add_child(session)
	session.size = FormationService.REFERENCE_ARENA
	var scale := float(_env("SCALE", "2.3"))
	session.scale = Vector2(scale, scale)
	session.position = Vector2(0.0, (view.y - FormationService.REFERENCE_ARENA.y * scale) * 0.5 + float(_env("YOFF", "0")))
	session.setup(players, enemies, int(_env("SEED", "17")))
	session.combat_event_emitted.connect(_on_event)
	for c in session.combatants:
		if c.snapshot.unit_kind == CombatUnitSnapshot.UnitKind.HERO:
			hero = c
	if _env("COUNTER", "0") == "1":
		_make_counter(view)
	ScreenFx.key_moment(session, &"battle_start")
	var frames := int(float(_env("DUR", "30")) * 30.0)
	var settle := int(float(_env("SETTLE", "2.5")) * 30.0)
	var ended_at := -1
	var focus := Vector2(-1, -1)
	while frame < frames:
		await process_frame
		frame += 1
		var target := _focus()
		focus = target if focus.x < 0.0 else focus.lerp(target, 0.07)
		var screen_x: float = focus.x * session.camera_zoom + session.camera_pan.x
		session.position.x = clampf(view.x * 0.5 - screen_x * scale, view.x - FormationService.REFERENCE_ARENA.x * scale, 0.0)
		if counter != null:
			counter.text = "KILLS  %d / %d" % [kills, total]
		if OS.get_environment("SNAP") != "" and frame % int(OS.get_environment("SNAP")) == 0:
			await RenderingServer.frame_post_draw
			root.get_texture().get_image().save_jpg(_env("LOG", "user://solo.json").get_base_dir().path_join("snap_%04d.jpg" % frame), 0.7)
		if frame % 15 == 0 and is_instance_valid(hero):
			moments.append({"f": frame, "t": "hp", "hp": hero.current_hp, "max": hero.get_effective_stat(&"max_hp")})
		if not session.battle_active and ended_at < 0:
			ended_at = frame
			moments.append({"f": frame, "t": "end", "hero_alive": is_instance_valid(hero) and hero.is_alive(), "kills": kills})
		if ended_at >= 0 and frame - ended_at >= settle:
			break
	moments.append({"f": frame, "t": "done", "kills": kills, "total": total})
	var f := FileAccess.open(_env("LOG", "user://solo.json"), FileAccess.WRITE)
	f.store_string(JSON.stringify(moments))
	f.close()
	print("solo: frames=%d kills=%d/%d hero_alive=%s" % [frame, kills, total, str(is_instance_valid(hero) and hero.is_alive())])
	quit()


## Centre between the hero and the nearest living enemies, so the hero stays in shot
## with whatever he is fighting.
func _focus() -> Vector2:
	if not is_instance_valid(hero) or not hero.is_alive():
		return Vector2(FormationService.REFERENCE_ARENA.x * 0.5, 0)
	var nearest := []
	for c in session.combatants:
		if c.is_alive() and c.snapshot.team == CombatUnitSnapshot.Team.ENEMY:
			nearest.append(c)
	nearest.sort_custom(func(a, b): return a.position.distance_to(hero.position) < b.position.distance_to(hero.position))
	var at := hero.position
	if not nearest.is_empty():
		at = hero.position.lerp(nearest[0].position, 0.3)
	return at


func _make_counter(view: Vector2) -> void:
	var layer := CanvasLayer.new()
	layer.layer = 50
	root.add_child(layer)
	counter = Label.new()
	counter.position = Vector2(0, view.y * 0.2)
	counter.size = Vector2(view.x, 120)
	counter.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var font := load("res://tools/trailer/fonts/PirataOne-Regular.ttf") if ResourceLoader.exists("res://tools/trailer/fonts/PirataOne-Regular.ttf") else null
	if font != null:
		counter.add_theme_font_override("font", font)
	counter.add_theme_font_size_override("font_size", 84)
	counter.add_theme_color_override("font_color", Color(1.0, 0.86, 0.55))
	counter.add_theme_color_override("font_outline_color", Color(0.08, 0.02, 0.0))
	counter.add_theme_constant_override("outline_size", 18)
	layer.add_child(counter)


func _on_event(e: CombatEvent) -> void:
	var t := ""
	if e.event_type == CombatEvent.ABILITY_USED:
		t = "ability"
	elif e.event_type == CombatEvent.UNIT_DIED:
		var dead = session.get_combatant_by_runtime_id(e.target_id)
		if dead != null and dead.snapshot.team == CombatUnitSnapshot.Team.ENEMY:
			kills += 1
		t = "death"
	else:
		return
	moments.append({"f": frame, "t": t, "a": String(e.ability_id), "kills": kills})
