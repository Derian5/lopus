extends SceneTree
## QUICK=1 checks two encounters only. Visual check: ability_vfx_showcase.gd.
## Plays short battles with every Hero, Job and enemy encounter (headless) and reports
## which ability signature effects (CombatVfx.ABILITY_VFX) actually appeared.
## godot --headless --path . -s res://tools/vfx_preview/ability_vfx_check.gd
const VFX := preload("res://combat/vfx/combat_vfx.gd")
var seen := {}
var cast := {}

func _initialize() -> void:
	call_deferred("_go")

func _go() -> void:
	var reg = root.get_node("ContentRegistry")
	var by_frames := {}
	for id in VFX.ABILITY_VFX:
		var fx: StringName = VFX.ABILITY_VFX[id].fx
		var frames = VFX.get_frames(fx)
		if frames == null:
			print("MISSING ATLAS ", fx)
		by_frames[frames] = fx
	var only := OS.get_environment("ONLY_TRIO")
	var trios := [["hero.ashen_duelist", "hero.glass_arcanist", "hero.thorn_warden"], ["hero.control_savant", "hero.test_vanguard", "hero.army_support"], ["hero.iron_oracle", "hero.ashen_duelist", "hero.test_vanguard"]]
	var encounters := ["raider_line", "bonebreakers", "hexers_mire", "bog_king_court", "berserker_pack", "warband"]
	if OS.get_environment("QUICK") != "":
		encounters = ["hexers_mire", "bog_king_court"]
	var k := 0
	for trio in trios:
		for enc_frag in encounters:
			k += 1
			var heroes: Array[StringName] = []
			for h in trio: heroes.append(StringName(h))
			var run := DemoRunFactory.create_starting_run(100 + k, heroes)
			var jobs := [&"job.priest", &"job.summoner", &"job.archer", &"job.warrior", &"job.shieldbearer", &"job.militia"]
			for i in run.soldiers.size():
				var j: StringName = jobs[i % jobs.size()]
				if not run.unlocked_job_ids.has(j): run.unlocked_job_ids.append(j)
				run.soldiers[i].current_job_id = j
			for job in [&"job.priest", &"job.summoner"]:
				var b := JobBuildState.new(); b.job_id = job
				var aid: StringName = &"ability.priest_professionalism_cleansing_flame_tier_1" if job == &"job.priest" else &"ability.summoner_professionalism_merge_tier_1"
				b.owned_ability_ids.append(aid); b.active_ability_id = aid
				run.job_builds.append(b)
			var sins := {"hero.ashen_duelist": "wrath", "hero.glass_arcanist": "lust", "hero.thorn_warden": "gluttony", "hero.control_savant": "pride", "hero.test_vanguard": "greed", "hero.army_support": "envy", "hero.iron_oracle": "despair"}
			for h in run.heroes:
				h.level = 4
				h.ability_ids.clear()
				for id in VFX.ABILITY_VFX:
					if String(id).begins_with("ability.%s_" % sins.get(String(h.definition_id), "?")):
						h.unlock_ability(id)
						h.ability_levels[String(id)] = 2
						h.ability_ids.append(id)
			var enc: EncounterDefinition
			for d in reg.definitions.values():
				if d is EncounterDefinition and String(d.id).contains(enc_frag): enc = d
			var session: CombatSession = load("res://combat/combat_session.tscn").instantiate()
			root.add_child(session)
			session.size = FormationService.REFERENCE_ARENA
			session.setup(CombatSnapshotBuilder.build_player_army(run, reg), CombatDemoFactory.create_enemy_army_from_encounter(enc, 1.2, 4), 7 + k)
			session.combat_event_emitted.connect(func(e): if e.event_type == CombatEvent.ABILITY_USED: cast[e.ability_id] = true)
			var effects := session.get_node("Effects")
			for f in 30 * 40:
				await process_frame
				for c in effects.get_children():
					if c is AnimatedSprite2D and by_frames.has(c.sprite_frames):
						seen[by_frames[c.sprite_frames]] = true
				if not session.battle_active: break
			session.queue_free()
			await process_frame
	var missing := []
	for id in VFX.ABILITY_VFX:
		var fx: StringName = VFX.ABILITY_VFX[id].fx
		print("%-60s cast=%s fx=%s %s" % [id, cast.has(id), fx, "SEEN" if seen.has(fx) else "-"])
	quit()
