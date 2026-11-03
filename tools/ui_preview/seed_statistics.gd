extends SceneTree
## Persisted editor preview data, generated without fighting battles or changing
## a player save. Run locally with --headless --path . --script this file.
## Optional environment: OUT (statistics_preview directory), SEED (integer).

const ANALYTICS := preload("res://data/runtime/run_analytics.gd")
const STORE := preload("res://data/runtime/career_statistics_store.gd")
const QUERY := preload("res://ui/management/statistics_query.gd")
const PANEL := preload("res://ui/management/statistics_panel.gd")
const FINISHED_RUNS := 60
const FIXTURE := "editor-statistics-preview"
var registry: Node
var rng := RandomNumberGenerator.new()
var heroes: Array[HeroDefinition] = []
var jobs: Array[JobDefinition] = []
var items: Array[ItemDefinition] = []
var encounters: Array[EncounterDefinition] = []
var skills: Array[AbilityDefinition] = []
var route: RouteDefinition
var progression: ProgressionDefinition
var output := "user://save/statistics_preview"


func _initialize() -> void:
	call_deferred("_generate")


func _generate() -> void:
	registry = root.get_node("ContentRegistry")
	rng.seed = int(OS.get_environment("SEED")) if OS.has_environment("SEED") else 20261026
	if OS.has_environment("OUT"):
		output = OS.get_environment("OUT").replace("\\", "/").trim_suffix("/")
	if output.get_file() == "statistics":
		push_error("Use statistics_preview, not the player's real statistics directory.")
		quit(1)
		return
	route = registry.get_definition(RunState.ROUTE_DEFINITION_ID) as RouteDefinition
	progression = registry.get_definition(&"progression.demo") as ProgressionDefinition
	var definitions: Array = registry.definitions.values()
	definitions.sort_custom(func(a: ContentDefinition, b: ContentDefinition) -> bool: return String(a.id) < String(b.id))
	for definition in definitions:
		if definition is HeroDefinition and definition.available_in_new_game:
			heroes.append(definition)
		elif definition is JobDefinition and definition.id != &"job.militia":
			jobs.append(definition)
		elif definition is ItemDefinition:
			items.append(definition)
		elif definition is EncounterDefinition:
			encounters.append(definition)
		elif definition is AbilityDefinition and definition.available_to_heroes:
			skills.append(definition)
	var outcomes: Array = []
	for index in FINISHED_RUNS:
		outcomes.append("demo_complete" if index < 18 else ("abandoned" if index < 24 else "defeat"))
	_shuffle(outcomes)
	outcomes.append("active")
	var records: Array[Dictionary] = []
	var store := STORE.new(output)
	for index in outcomes.size():
		var record := _make_run(index, String(outcomes[index]))
		if not _valid_record(record):
			push_error("Generated record %d failed its consistency checks." % index)
			quit(1)
			return
		var error: Error = store._write(record)
		if error != OK:
			push_error("Could not write preview history: " + error_string(error))
			quit(1)
			return
		records.append(record)
		if index % 8 == 0:
			await process_frame
	var persisted: Array[Dictionary] = store.records()
	var summary := QUERY.summarize(records)
	if persisted.size() != records.size() or not store.error_message.is_empty():
		push_error("Preview archive read-back failed: " + store.error_message)
		quit(1)
		return
	# Verify the actual Statistics UI can load both scopes and all eight sections.
	var panel := PANEL.new()
	root.add_child(panel)
	panel.refresh(DemoRunFactory.create_starting_run(424242), output.get_base_dir().path_join("statistics"))
	if not panel.preview_toggle.visible or not panel.preview_toggle.button_pressed or panel.summary.runs != records.size():
		push_error("The editor Statistics window did not select its persisted preview data.")
		panel.free()
		quit(1)
		return
	for section in 8:
		panel._set_section(section)
		await process_frame
	panel.scope.select(0)
	panel._rebuild()
	if panel.summary.runs != 1 or panel.summary.battles < 1:
		push_error("The current-run preview has no battle history.")
		panel.free()
		quit(1)
		return
	panel.free()
	await process_frame
	print("Statistics preview saved: %d finished runs + 1 active, %d battles, %d clears (%.0f%%)." % [FINISHED_RUNS, summary.battles, summary.clears, 100.0 * summary.clears / summary.ended])
	print("Coverage: %d Heroes, %d Jobs, %d items, %d abilities, %d encounters." % [summary.entities.heroes.size(), summary.entities.jobs.size(), summary.entities.items.size(), summary.entities.abilities.size(), summary.entities.encounters.size()])
	print("Directory: " + ProjectSettings.globalize_path(output))
	print("Verified: archive read-back, non-negative Gold, legal content/levels, no battles after defeat, both scopes and all Statistics sections. No combat simulation or player-save writes.")
	quit()


func _shuffle(values: Array) -> void:
	for index in range(values.size() - 1, 0, -1):
		var other := rng.randi_range(0, index)
		var value: Variant = values[index]
		values[index] = values[other]
		values[other] = value


func _make_run(number: int, outcome: String) -> Dictionary:
	var pool: Array = heroes.duplicate()
	_shuffle(pool)
	var picks: Array[StringName] = []
	for index in 3:
		picks.append(pool[index].id)
	var run := DemoRunFactory.create_starting_run(813000 + number, picks)
	ANALYTICS.ensure(run)
	run.analytics["id"] = "%s-%03d" % [FIXTURE, number]
	run.analytics["started_at"] = int(Time.get_unix_time_from_system()) - (FINISHED_RUNS - number) * 86400 - rng.randi_range(600, 7200)
	var total := route.act_one_boss_wave + route.act_two_battle_count
	var count := total if outcome == "demo_complete" else (9 if outcome == "active" else rng.randi_range(1, total - 1))
	var army_style := rng.randf() < 0.6
	var focus: Array = jobs.duplicate()
	_shuffle(focus)
	focus.resize(2 if rng.randf() < 0.45 else 1)
	for battle_index in count:
		if battle_index == route.act_one_boss_wave:
			run.current_act = 2
			run.encounter_index = 0
			# Act I forces one Hero's execution. Keep the original trio in cohorts.
			var strongest := run.heroes[0]
			for hero in run.heroes:
				if hero.xp > strongest.xp:
					strongest = hero
			strongest.life_state = HeroState.EXECUTED
			var recruit := SoldierState.new()
			recruit.unique_id = "soldier-act-two"
			run.soldiers.append(recruit)
		_prepare(run, focus, army_style, battle_index)
		var encounter := _encounter(run)
		var won := outcome != "defeat" or battle_index < count - 1
		var result := _battle(run, encounter, won, number, battle_index)
		ANALYTICS.record_battle(run, result, registry)
		var gained := 0
		var losses := 0
		for data in result.unit_statistics:
			gained += int(data.get("kills", 0))
			if int(data.unit_kind) == CombatUnitSnapshot.UnitKind.SOLDIER:
				losses += int(data.deaths)
		ANALYTICS.add(run.run_statistics, "battles_fought", 1)
		ANALYTICS.add(run.run_statistics, "battles_won", 1 if won else 0)
		ANALYTICS.add(run.run_statistics, "gold_earned", result.gold_reward)
		ANALYTICS.add(run.run_statistics, "enemies_slain", gained)
		ANALYTICS.add(run.run_statistics, "soldiers_lost", losses)
		run.gold += result.gold_reward
		_advance_units(run, result, army_style, battle_index < count - 1)
		if won:
			run.encounter_index += 1
	run.run_status = StringName(outcome if outcome != "abandoned" else "active")
	var record := ANALYTICS.snapshot(run)
	record.status = outcome
	record["synthetic"] = true
	record["fixture"] = FIXTURE
	record["strategy"] = "Army investment" if army_style else "Hero equipment"
	return record


func _prepare(run: RunState, focus: Array, army_style: bool, battle: int) -> void:
	for hero in run.heroes:
		if hero.life_state == HeroState.DEAD and _pay(run, "resurrection", progression.resurrection_cost):
			hero.life_state = HeroState.ALIVE
	if battle > 0 and battle % 4 == 0:
		var gift := rng.randi_range(60, 120)
		run.gold += gift
		ANALYTICS.income(run, "events", gift)
		if rng.randf() < 0.3:
			_pay(run, "events", 75)
	# One free refresh before a battle, with occasional paid refreshes.
	ANALYTICS.spend(run, "reroll", 0)
	if run.gold > 300 and rng.randf() < 0.28:
		_pay(run, "reroll", 50)
		if run.gold > 400 and rng.randf() < 0.2:
			_pay(run, "reroll", 75)
	for job: JobDefinition in focus:
		if not army_style and rng.randf() < 0.55:
			continue
		if not run.unlocked_job_ids.has(job.id):
			if not _pay(run, "job_unlock", job.unlock_price, String(job.id), "jobs"):
				continue
			run.unlocked_job_ids.append(job.id)
			run.job_capacities[String(job.id)] = 1
			var build := JobBuildState.new()
			build.job_id = job.id
			run.job_builds.append(build)
		var build := _build(run, job.id)
		var capacity := int(run.job_capacities.get(String(job.id), 0))
		if capacity < mini(5, run.soldiers.size()) and rng.randf() < 0.65 and _pay(run, "job_capacity", job.capacity_price, String(job.id), "jobs"):
			capacity += 1
			run.job_capacities[String(job.id)] = capacity
		var assigned := 0
		for soldier in run.soldiers:
			if soldier.current_job_id == job.id:
				assigned += 1
		for soldier in run.soldiers:
			if assigned < capacity and soldier.current_job_id == &"job.militia":
				soldier.current_job_id = job.id
				soldier.veterancy_xp = 0
				soldier.veterancy_level = 0
				assigned += 1
		for id in job.available_ability_ids:
			var ability := registry.get_definition(id) as AbilityDefinition
			if battle < 2 or not build.can_purchase(ability, registry):
				continue
			if _pay(run, "job_ability", ability.price, String(id), "abilities"):
				build.unlock_ability(id)
				build.equip_purchased_ability(ability)
				var row := ANALYTICS.entry(run, "abilities", String(id))
				ANALYTICS.add(row, "chosen", 1)
				ANALYTICS.add(row, "upgrades", 1 if not ability.upgrades_ability_id.is_empty() else 0)
				row.max_level = ability.job_skill_level(registry)
			break
	if rng.randf() < (0.55 if army_style else 0.95):
		_buy_item(run, battle)


func _pay(run: RunState, mechanic: String, gold: int, id := "", group := "") -> bool:
	if run.gold < gold:
		return false
	run.gold -= gold
	ANALYTICS.spend(run, mechanic, gold, id, group)
	return true


func _build(run: RunState, id: StringName) -> JobBuildState:
	for build in run.job_builds:
		if build.job_id == id:
			return build
	return JobBuildState.new()


func _buy_item(run: RunState, battle: int) -> void:
	var owners: Array = []
	for hero in run.heroes:
		if hero.life_state == HeroState.ALIVE:
			owners.append(hero)
	_shuffle(owners)
	for hero: HeroState in owners:
		var definition := registry.get_definition(hero.definition_id) as HeroDefinition
		if hero.item_ids.size() == HeroState.MAX_ITEM_SLOTS and battle > 6 and rng.randf() < 0.2:
			var instance: StringName = hero.item_ids.pop_front()
			var old := registry.get_definition(run.inventory.get_definition_id(instance)) as ItemDefinition
			run.inventory.remove_item(instance)
			run.gold += old.sell_price
			ANALYTICS.income(run, "sales", old.sell_price)
		if hero.item_ids.size() >= HeroState.MAX_ITEM_SLOTS:
			continue
		var pool: Array[ItemDefinition] = []
		for item in items:
			if item.price <= run.gold and item.is_compatible_with_hero(definition):
				pool.append(item)
		if pool.is_empty():
			continue
		var item := pool[rng.randi_range(0, pool.size() - 1)]
		_pay(run, "hero_items", item.price, String(item.id), "items")
		hero.item_ids.append(run.inventory.create_item(item.id))
		return


func _encounter(run: RunState) -> EncounterDefinition:
	var pool: Array[EncounterDefinition] = []
	for encounter in encounters:
		if encounter.act == run.current_act and encounter.is_boss == (run.current_act == 1 and run.encounter_index == route.act_one_boss_index()) and encounter.min_encounter_index <= run.encounter_index and encounter.max_encounter_index >= run.encounter_index:
			pool.append(encounter)
	return pool[rng.randi_range(0, pool.size() - 1)]


func _battle(run: RunState, encounter: EncounterDefinition, won: bool, number: int, index: int) -> CombatResult:
	var result := CombatResult.new()
	result.result_id = "%s-%03d-battle-%02d" % [FIXTURE, number, index]
	result.encounter_id = encounter.id
	result.winner = &"player" if won else &"enemy"
	result.gold_reward = encounter.gold_reward if won else 0
	result.duration = rng.randf_range(30, 66) + index * rng.randf_range(0.7, 1.5) + (15 if not won else 0)
	result.enrage_stacks = 1 + int((result.duration - 90) / 3) if result.duration >= 90 else 0
	var hp := 0.0
	var foes: Array[StringName] = encounter.enemy_ids.duplicate()
	foes.append_array(encounter.reinforcement_enemy_ids)
	for id in foes:
		var enemy := registry.get_definition(id) as EnemyDefinition
		hp += enemy.base_stats.max_hp
	var damage := hp * pow(encounter.enemy_power * route.enemy_power_for(run.current_act, run.encounter_index), 0.85) * (1.0 if won else rng.randf_range(0.35, 0.85))
	var weights: Array[float] = []
	for hero in run.heroes:
		if hero.life_state != HeroState.ALIVE:
			continue
		var definition := registry.get_definition(hero.definition_id) as HeroDefinition
		var ability_levels := {}
		for id in hero.ability_ids:
			ability_levels[String(id)] = hero.ability_level(id)
		var gear: Array[String] = []
		var bonus := 0.0
		for instance in hero.item_ids:
			var item := registry.get_definition(run.inventory.get_definition_id(instance)) as ItemDefinition
			gear.append(String(item.id))
			for id in item.ability_ids:
				ability_levels[String(id)] = 1
			for modifier in item.passive_effects:
				if modifier.stat == "damage":
					bonus += modifier.value
		result.unit_statistics.append(_data(hero.unique_id, String(hero.definition_id), "", hero.level, ability_levels, gear, not won or rng.randf() < 0.045))
		weights.append(maxf(5, definition.base_stats.damage + bonus) * definition.base_stats.attack_speed * (1 + hero.level * 0.15) * rng.randf_range(0.8, 1.25))
	for soldier in run.soldiers:
		var job := registry.get_definition(soldier.current_job_id) as JobDefinition
		var ability_levels := {}
		for id in job.innate_ability_ids:
			ability_levels[String(id)] = 1
		var build := _build(run, job.id)
		var ids := build.passive_ability_ids.duplicate()
		if not build.active_ability_id.is_empty():
			ids.append(build.active_ability_id)
		for id in ids:
			ability_levels[String(id)] = (registry.get_definition(id) as AbilityDefinition).job_skill_level(registry)
		result.unit_statistics.append(_data(soldier.unique_id, String(job.id), String(job.id), soldier.veterancy_level, ability_levels, [], not won or rng.randf() < 0.07 + index * 0.002))
		weights.append(maxf(5, job.stat_modifiers.damage) * maxf(0.3, job.stat_modifiers.attack_speed) * (1 + soldier.veterancy_level * 0.15) * rng.randf_range(0.8, 1.2))
	var total := 0.0
	for weight in weights:
		total += weight
	var kills := foes.size() if won else roundi(foes.size() * rng.randf_range(0.3, 0.8))
	for row_index in result.unit_statistics.size():
		var data: Dictionary = result.unit_statistics[row_index]
		data["damage_dealt"] = damage * weights[row_index] / total
		data["damage_tanked"] = rng.randf_range(60, 360) * (1 + index * 0.09) * (1.8 if int(data.deaths) > 0 else 1.0)
		_sources(data, result.duration)
	for kill in kills:
		var roll := rng.randf() * total
		for row_index in weights.size():
			roll -= weights[row_index]
			if roll <= 0:
				result.unit_statistics[row_index].kills += 1
				break
	return result


func _data(id: String, definition: String, job: String, level: int, abilities: Dictionary, gear: Array, died: bool) -> Dictionary:
	return {"runtime_id": id, "definition_id": definition, "display_name": id, "job_id": job,
		"team": CombatUnitSnapshot.Team.PLAYER, "unit_kind": CombatUnitSnapshot.UnitKind.HERO if job.is_empty() else CombatUnitSnapshot.UnitKind.SOLDIER,
		"veterancy_level": level, "alive": not died, "deaths": 1 if died else 0, "kills": 0,
		"analytics_abilities": abilities, "analytics_items": gear, "analytics_sources": {}, "effective_healing": 0.0}


func _sources(data: Dictionary, duration: float) -> void:
	var damaging: Array[String] = []
	var healing: Array[String] = []
	for id: String in data.analytics_abilities:
		var ability := registry.get_definition(StringName(id)) as AbilityDefinition
		var deals_damage := false
		var heals := false
		for effect in ability.effects:
			var filename: String = effect.get_script().resource_path.get_file()
			heals = heals or filename.contains("heal") or filename.contains("regeneration") or filename.contains("lifesteal")
			deals_damage = deals_damage or filename.contains("damage") or filename.contains("slam") or filename.contains("reflect") or filename.contains("on_hit") or effect is SummonEffect
		if deals_damage:
			damaging.append(id)
		if heals:
			healing.append(id)
		data.analytics_sources[id] = {"uses": maxi(1, int(duration / maxf(4, ability.cooldown_seconds))) if ability.kind == AbilityDefinition.AbilityKind.ACTIVE else 0}
	for id in damaging:
		data.analytics_sources[id]["damage"] = float(data.damage_dealt) * 0.55 / damaging.size()
	if not healing.is_empty():
		data.effective_healing = rng.randf_range(70, 270) * duration / 45.0
		for id in healing:
			data.analytics_sources[id]["healing"] = float(data.effective_healing) / healing.size()


func _advance_units(run: RunState, result: CombatResult, army_style: bool, continue_run: bool) -> void:
	for hero in run.heroes:
		var data := result.get_unit_statistics(hero.unique_id)
		if data.is_empty():
			continue
		var old := hero.level
		hero.xp += int(progression.contribution_breakdown(data).total_xp)
		hero.level = progression.hero_level_for_xp(hero.xp)
		if int(data.deaths) > 0:
			hero.life_state = HeroState.DEAD
		if result.winner == &"player":
			for level in range(old, hero.level):
				_choose_skill(run, hero)
	for soldier in run.soldiers:
		var data := result.get_unit_statistics(soldier.unique_id)
		if int(data.deaths) > 0:
			soldier.veterancy_xp = 0
			soldier.veterancy_level = 0
			soldier.current_job_id = &"job.militia"
			continue
		var xp := int(progression.contribution_breakdown(data).total_xp)
		soldier.veterancy_xp += xp
		if continue_run and army_style and rng.randf() < 0.14 and _pay(run, "unit_rewards", progression.unit_reward_cost):
			soldier.veterancy_xp += xp
			ANALYTICS.add(run.analytics, "reward_count", 1)
			ANALYTICS.add(run.analytics, "reward_xp", xp)
		soldier.veterancy_level = progression.veterancy_level_for_xp(soldier.veterancy_xp)
	if result.winner != &"player":
		run.soldiers.clear()


func _choose_skill(run: RunState, hero: HeroState) -> void:
	var pool: Array[AbilityDefinition] = []
	var upgrades: Array[AbilityDefinition] = []
	for ability in skills:
		if not ability.is_allowed_for_hero(hero.definition_id):
			continue
		if hero.owned_ability_ids.has(ability.id):
			if hero.ability_level(ability.id) < AbilityDefinition.MAX_HERO_ABILITY_LEVEL:
				pool.append(ability)
				upgrades.append(ability)
		elif hero.ability_ids.size() < HeroState.MAX_ABILITY_SLOTS:
			pool.append(ability)
	if pool.is_empty():
		return
	var ability := upgrades[rng.randi_range(0, upgrades.size() - 1)] if not upgrades.is_empty() and rng.randf() < 0.55 else pool[rng.randi_range(0, pool.size() - 1)]
	var offers: Array = []
	var chosen := HeroAbilityRewardOffer.new()
	chosen.ability_id = ability.id
	offers.append(chosen)
	for candidate in pool:
		if candidate.id != ability.id:
			var alternative := HeroAbilityRewardOffer.new()
			alternative.ability_id = candidate.id
			offers.append(alternative)
			break
	var upgraded := hero.owned_ability_ids.has(ability.id)
	if upgraded:
		hero.upgrade_ability(ability.id)
	else:
		hero.unlock_ability(ability.id)
		hero.equip_ability(ability.id)
	ANALYTICS.hero_choice(run, offers, String(ability.id), upgraded, hero.ability_level(ability.id))


func _valid_record(record: Dictionary) -> bool:
	if int(record.gold) < 0 or int(record.battles_fought) != record.battles.size():
		return false
	var spent := 0
	for value in record.spent.values():
		spent += int(value)
	var income := 300 + int(record.gold_earned)
	for value in record.income.values():
		income += int(value)
	if income - spent != int(record.gold):
		return false
	for index in record.battles.size():
		var battle: Dictionary = record.battles[index]
		if not bool(battle.win) and (record.status != "defeat" or index != record.battles.size() - 1):
			return false
		for group in ANALYTICS.GROUPS:
			for id: String in battle.entities[group]:
				if registry.get_definition(StringName(id), false) == null:
					return false
		for id: String in battle.entities.abilities:
			var row: Dictionary = battle.entities.abilities[id]
			for level: String in row.levels:
				if int(level) < 1 or int(level) > AbilityDefinition.MAX_HERO_ABILITY_LEVEL:
					return false
	for row: Dictionary in record.entities.abilities.values():
		if float(row.get("offered", 0)) > 0 and float(row.get("chosen", 0)) > float(row.offered):
			return false
	return true
