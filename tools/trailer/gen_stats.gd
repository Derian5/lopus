extends SceneTree
## Trailer only: fills a statistics directory (env OUT) with plausible career records
## (several finished and one active run) so the Statistics tab has tables and charts.
const ANALYTICS := preload("res://data/runtime/run_analytics.gd")
const STORE := preload("res://data/runtime/career_statistics_store.gd")

func _initialize() -> void:
	call_deferred("_go")

func _go() -> void:
	var reg = root.get_node("ContentRegistry")
	var rng := RandomNumberGenerator.new()
	rng.seed = 4242
	var hero_ids: Array[StringName] = []
	var encounters: Array[StringName] = []
	var items: Array[StringName] = []
	var hero_abilities: Array[StringName] = []
	for d in reg.definitions.values():
		if d is HeroDefinition and not String(d.id).contains("test"):
			hero_ids.append(d.id)
		elif d is EncounterDefinition and not d.is_boss:
			encounters.append(d.id)
		elif d is ItemDefinition:
			items.append(d.id)
		elif d is AbilityDefinition and d.available_to_heroes:
			hero_abilities.append(d.id)
	var jobs := [&"job.militia", &"job.archer", &"job.warrior", &"job.priest", &"job.shieldbearer", &"job.summoner"]
	var store = STORE.new(OS.get_environment("OUT"))
	for r in 9:
		var picks: Array[StringName] = []
		var pool := hero_ids.duplicate()
		pool.shuffle()
		for i in 3:
			picks.append(pool[(i + r * 2) % pool.size()])
		var run := DemoRunFactory.create_starting_run(9000 + r, picks)
		ANALYTICS.ensure(run)
		run.analytics.id = "trailer-run-%d" % r
		run.analytics.started_at = 1790000000 + r * 86400
		var battles := rng.randi_range(4, 14) if r < 8 else 7
		var wins := 0
		for b in battles:
			var result := CombatResult.new()
			result.result_id = "trailer-%d-%d" % [r, b]
			result.encounter_id = encounters[rng.randi() % encounters.size()]
			var skill := 0.0
			for h in picks:
				skill += (String(h).hash() % 17) / 100.0
			var won := rng.randf() < (0.62 + skill * 0.6 - b * 0.012)
			result.winner = &"player" if won else &"enemy"
			result.duration = rng.randf_range(38.0, 95.0)
			result.gold_reward = rng.randi_range(70, 160) if result.winner == &"player" else 0
			result.enrage_stacks = rng.randi_range(0, 2) if rng.randf() < 0.3 else 0
			var scale := 1.0 + b * 0.22
			for hero in run.heroes:
				hero.level = mini(1 + b / 2, 8)
				var ability: StringName = hero_abilities[rng.randi() % hero_abilities.size()]
				var item: StringName = items[rng.randi() % items.size()]
				result.unit_statistics.append({"runtime_id": hero.unique_id, "team": CombatUnitSnapshot.Team.PLAYER, "unit_kind": CombatUnitSnapshot.UnitKind.HERO,
					"definition_id": hero.definition_id, "damage_dealt": rng.randf_range(220, 520) * scale, "damage_tanked": rng.randf_range(120, 400) * scale,
					"effective_healing": rng.randf_range(0, 160) * scale, "kills": rng.randi_range(1, 6), "deaths": 1 if rng.randf() < 0.12 else 0,
					"analytics_abilities": {String(ability): 1 + b / 4}, "analytics_sources": {String(ability): {"damage": rng.randf_range(60, 220) * scale, "uses": rng.randi_range(2, 7)}},
					"analytics_items": [String(item)]})
			for s in run.soldiers.size():
				var job: StringName = jobs[(s + r) % jobs.size()]
				result.unit_statistics.append({"runtime_id": run.soldiers[s].unique_id, "team": CombatUnitSnapshot.Team.PLAYER, "unit_kind": CombatUnitSnapshot.UnitKind.SOLDIER,
					"definition_id": job, "job_id": job, "veterancy_level": mini(b / 3, 4), "damage_dealt": rng.randf_range(40, 190) * scale,
					"damage_tanked": rng.randf_range(30, 260) * scale, "effective_healing": rng.randf_range(0, 120) * scale if job == &"job.priest" else 0.0,
					"kills": rng.randi_range(0, 3), "deaths": 1 if rng.randf() < 0.1 else 0})
			ANALYTICS.record_battle(run, result, reg)
			for k in rng.randi_range(1, 3):
				var mechanic: String = ANALYTICS.SPENDING[rng.randi() % 6]
				ANALYTICS.spend(run, mechanic, rng.randi_range(40, 160))
			ANALYTICS.income(run, "battle", result.gold_reward)
			ANALYTICS.income(run, "sales", rng.randi_range(0, 40))
			run.run_statistics["battles_fought"] = int(run.run_statistics.get("battles_fought", 0)) + 1
			if result.winner == &"player":
				wins += 1
				run.run_statistics["battles_won"] = int(run.run_statistics.get("battles_won", 0)) + 1
			run.run_statistics["gold_earned"] = int(run.run_statistics.get("gold_earned", 0)) + result.gold_reward
			run.run_statistics["soldiers_lost"] = int(run.run_statistics.get("soldiers_lost", 0)) + rng.randi_range(0, 2)
			run.run_statistics["enemies_slain"] = int(run.run_statistics.get("enemies_slain", 0)) + rng.randi_range(8, 16)
			run.encounter_index += 1
		if r < 8:
			run.run_status = RunState.STATUS_DEMO_COMPLETE if wins >= 10 else RunState.STATUS_DEFEAT
		print(store.checkpoint(run), " run ", r, " battles ", battles)
	quit()
