extends SceneTree
## Trailer footage: records one battle with --write-movie and logs key moments.
## Portrait (1080x1920 via a cloud-only override.cfg): the arena is scaled by SCALE and
## the camera follows FOCUS (clash | ogre | hero | summon | boss). SKIP seconds run at 4x first.
## Env: ENC (encounter id fragment), DUR (seconds), LOG (json path), SEED, POWER, HEROES (comma ids)
var session: CombatSession
var moments: Array = []
var frame := 0

func _initialize() -> void:
	call_deferred("_go")

func _screen(p: Vector2) -> Vector2:
	return session.global_position + p * session.camera_zoom + session.camera_pan

func _go() -> void:
	var reg = root.get_node("ContentRegistry")
	var heroes: Array[StringName] = [&"hero.ashen_duelist", &"hero.glass_arcanist", &"hero.thorn_warden"]
	if OS.get_environment("HEROES") != "":
		heroes.clear()
		for h in OS.get_environment("HEROES").split(","):
			heroes.append(StringName(h))
	var run := DemoRunFactory.create_starting_run(int(OS.get_environment("SEED")) if OS.get_environment("SEED") != "" else 17, heroes)
	var jobs := [&"job.militia", &"job.archer", &"job.warrior", &"job.militia", &"job.archer", &"job.priest", &"job.shieldbearer", &"job.summoner", &"job.militia", &"job.warrior"]
	for i in run.soldiers.size():
		var j: StringName = jobs[i % jobs.size()]
		if not run.unlocked_job_ids.has(j):
			run.unlocked_job_ids.append(j)
		run.soldiers[i].current_job_id = j
	var build := JobBuildState.new()
	build.job_id = &"job.archer"
	build.owned_ability_ids.append(&"ability.archer_professionalism_fire_arrow_tier_1")
	build.active_ability_id = &"ability.archer_professionalism_fire_arrow_tier_1"
	run.job_builds.append(build)
	for h in run.heroes:
		h.level = 4
	var enc: EncounterDefinition
	var frag := OS.get_environment("ENC") if OS.get_environment("ENC") != "" else "raider_line"
	for d in reg.definitions.values():
		if d is EncounterDefinition and String(d.id).contains(frag):
			enc = d
	var view := Vector2(root.get_visible_rect().size)
	var bg := ColorRect.new()
	bg.color = Color(0.05, 0.045, 0.04)
	bg.size = view
	root.add_child(bg)
	session = load("res://combat/combat_session.tscn").instantiate()
	root.add_child(session)
	session.size = FormationService.REFERENCE_ARENA
	var scale := float(OS.get_environment("SCALE")) if OS.get_environment("SCALE") != "" else 2.3
	session.scale = Vector2(scale, scale)
	session.position = Vector2(0.0, (view.y - FormationService.REFERENCE_ARENA.y * scale) * 0.5)
	var power := float(OS.get_environment("POWER")) if OS.get_environment("POWER") != "" else 1.4
	session.setup(CombatSnapshotBuilder.build_player_army(run, reg), CombatDemoFactory.create_enemy_army_from_encounter(enc, power, 3), 11)
	session.combat_event_emitted.connect(_on_event)
	ScreenFx.key_moment(session, &"battle_start")
	var dur := float(OS.get_environment("DUR")) if OS.get_environment("DUR") != "" else 8.0
	var skip := float(OS.get_environment("SKIP")) if OS.get_environment("SKIP") != "" else 0.0
	var focus_mode := OS.get_environment("FOCUS") if OS.get_environment("FOCUS") != "" else "clash"
	var frames := int(dur * 30.0)
	var focus_x := -1.0
	Engine.time_scale = 4.0 if skip > 0.0 else 1.0
	while frame < frames:
		await process_frame
		frame += 1
		if Engine.time_scale > 1.0 and session.elapsed_time >= skip:
			Engine.time_scale = 1.0
			moments.append({"f": frame, "t": "live"})
		var target := _focus(focus_mode)
		focus_x = target if focus_x < 0.0 else lerpf(focus_x, target, 0.08)
		var screen_x: float = focus_x * session.camera_zoom + session.camera_pan.x
		session.position.x = clampf(view.x * 0.5 - screen_x * scale, view.x - FormationService.REFERENCE_ARENA.x * scale, 0.0)
		for c in session.combatants:
			if c.ground_hit_frame >= 0 and c.unit_sprite.animation == &"attack" and c.unit_sprite.frame == c.ground_hit_frame and c.is_alive():
				moments.append({"f": frame, "t": "ground_hit", "id": String(c.snapshot.definition_id), "p": [_screen(c.position).x, _screen(c.position).y]})
		if frame % 15 == 0:
			var units := []
			for c in session.combatants:
				if c.is_alive():
					units.append([String(c.snapshot.definition_id), int(c.snapshot.team), _screen(c.position).x, _screen(c.position).y])
			moments.append({"f": frame, "t": "units", "u": units, "zoom": session.camera_zoom})
	var f := FileAccess.open(OS.get_environment("LOG"), FileAccess.WRITE)
	f.store_string(JSON.stringify(moments))
	f.close()
	quit()

## Arena x the camera should centre on.
func _focus(mode: String) -> float:
	var xs: Array[float] = []
	for c in session.combatants:
		if not c.is_alive():
			continue
		var id := String(c.snapshot.definition_id)
		var hero := c.snapshot.unit_kind == CombatUnitSnapshot.UnitKind.HERO
		if mode == "clash" or (mode == "ogre" and id in ["enemy.raider", "enemy.ogre_bonebreaker", "enemy.iron_warden"]) or (mode == "hero" and hero) or (mode == "summon" and c.snapshot.job_id == &"job.summoner") or (mode == "boss" and id == "enemy.bog_king"):
			xs.append(c.position.x)
	if xs.is_empty():
		return FormationService.REFERENCE_ARENA.x * 0.5
	if mode == "clash":
		xs.sort()
		return xs[xs.size() / 2]
	return xs[0]


func _on_event(e: CombatEvent) -> void:
	var t := ""
	if e.event_type == CombatEvent.ABILITY_USED:
		t = "ability"
	elif e.event_type == CombatEvent.UNIT_DIED:
		t = "death"
	elif e.event_type == CombatEvent.UNIT_SUMMONED:
		t = "summon"
	else:
		return
	var c = session.get_combatant_by_runtime_id(e.target_id if t != "ability" else e.source_id)
	var p := _screen(c.position) if c != null else Vector2.ZERO
	moments.append({"f": frame, "t": t, "a": String(e.ability_id), "p": [p.x, p.y], "id": String(c.snapshot.definition_id) if c != null else ""})
