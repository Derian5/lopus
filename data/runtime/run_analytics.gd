extends RefCounted
## Deterministic, run-local telemetry. Transactions stage/copy this with RunState.
## Profile persistence belongs to the application, never combat or Balance Lab.

const GROUPS := ["heroes", "jobs", "items", "abilities", "encounters"]
const METRICS := ["damage", "tanked", "healing", "kills", "deaths", "uses", "units", "level_sum", "level_samples", "offered", "chosen", "upgrades", "spent", "purchases"]
const SPENDING := ["hero_items", "job_items", "job_unlock", "job_capacity", "job_ability", "unit_rewards", "reroll", "resurrection", "events"]


static func ensure(run: RunState) -> void:
	if not run.analytics.is_empty():
		return
	var heroes: Array = []
	for hero in run.heroes:
		heroes.append(String(hero.definition_id))
	run.analytics = {"version": 1, "heroes": heroes, "battles": [], "entities": {}, "spent": {}, "transactions": {}, "income": {},
		"legacy_battles": int(run.run_statistics.get("battles_fought", 0)), "reward_xp": 0, "reward_count": 0}
	for group in GROUPS:
		run.analytics.entities[group] = {}


static func entry(run: RunState, group: String, id: String) -> Dictionary:
	ensure(run)
	var entries: Dictionary = run.analytics.entities[group]
	if not entries.has(id):
		entries[id] = {"battles": 0, "battle_wins": 0, "max_level": 0, "levels": {}}
	return entries[id]


static func add(target: Dictionary, key: String, amount: float) -> void:
	target[key] = float(target.get(key, 0.0)) + amount


static func spend(run: RunState, mechanic: String, gold: int, content_id := "", group := "") -> void:
	ensure(run)
	add(run.analytics.spent, mechanic, gold)
	add(run.analytics.transactions, mechanic, 1)
	if not content_id.is_empty() and not group.is_empty():
		var row := entry(run, group, content_id)
		add(row, "spent", gold)
		add(row, "purchases", 1)


static func income(run: RunState, source: String, gold: int) -> void:
	ensure(run)
	add(run.analytics.income, source, gold)


static func hero_choice(run: RunState, offers: Array, chosen_id: String, upgrade: bool, level: int) -> void:
	for offer in offers:
		add(entry(run, "abilities", String(offer.ability_id)), "offered", 1)
	var row := entry(run, "abilities", chosen_id)
	add(row, "chosen", 1)
	add(row, "upgrades", 1 if upgrade else 0)
	row.max_level = maxi(int(row.max_level), level)


static func _touch(rows: Dictionary, group: String, id: String) -> Dictionary:
	if not rows[group].has(id):
		rows[group][id] = {"units": 0, "level_sum": 0, "level_samples": 0, "max_level": 0, "levels": {}}
	return rows[group][id]


static func _level(row: Dictionary, level: int) -> void:
	add(row, "level_sum", level)
	add(row, "level_samples", 1)
	row["max_level"] = maxi(int(row.get("max_level", 0)), level)


static func _unit_metrics(row: Dictionary, data: Dictionary) -> void:
	for pair in [["damage", "damage_dealt"], ["tanked", "damage_tanked"], ["healing", "effective_healing"], ["kills", "kills"], ["deaths", "deaths"]]:
		add(row, pair[0], float(data.get(pair[1], 0)))
	add(row, "units", 1)


static func record_battle(run: RunState, result: CombatResult, registry: Node) -> void:
	ensure(run)
	var rows := {}
	for group in GROUPS:
		rows[group] = {}
	var lost := 0
	var hero_deaths := 0
	var hero_damage := 0.0
	var army_damage := 0.0
	for data in result.unit_statistics:
		if int(data.get("team", -1)) != CombatUnitSnapshot.Team.PLAYER:
			continue
		var kind := int(data.get("unit_kind", -1))
		if kind not in [CombatUnitSnapshot.UnitKind.HERO, CombatUnitSnapshot.UnitKind.SOLDIER]:
			continue # Summon contribution is already credited to its owner.
		var id := String(data.get("definition_id", "")) if kind == CombatUnitSnapshot.UnitKind.HERO else String(data.get("job_id", ""))
		var group := "heroes" if kind == CombatUnitSnapshot.UnitKind.HERO else "jobs"
		var row := _touch(rows, group, id)
		_unit_metrics(row, data)
		var level := int(data.get("veterancy_level", 0))
		if group == "heroes":
			for hero in run.heroes:
				if hero.unique_id == String(data.runtime_id):
					level = hero.level
			hero_damage += float(data.get("damage_dealt", 0))
			hero_deaths += int(data.get("deaths", 0))
		else:
			army_damage += float(data.get("damage_dealt", 0))
			lost += int(data.get("deaths", 0))
		_level(row, level)
		var abilities: Dictionary = data.get("analytics_abilities", {})
		var sources: Dictionary = data.get("analytics_sources", {})
		for ability_id: String in abilities:
			var a := _touch(rows, "abilities", ability_id)
			var ability_level := int(abilities[ability_id])
			var definition := registry.get_definition(StringName(ability_id), false) as AbilityDefinition
			if definition != null and not definition.available_to_heroes and not definition.upgrades_ability_id.is_empty():
				ability_level = 2
			_level(a, ability_level)
			add(a, "units", 1)
			var level_key := str(ability_level)
			if not a.levels.has(level_key):
				a.levels[level_key] = {"units": 0}
			add(a.levels[level_key], "units", 1)
			_level(a.levels[level_key], ability_level)
			var source: Dictionary = sources.get(ability_id, {})
			for metric in ["damage", "healing", "uses"]:
				add(a, metric, float(source.get(metric, 0)))
				add(a.levels[level_key], metric, float(source.get(metric, 0)))
		var seen_items := {}
		for item_id: String in data.get("analytics_items", []):
			var item_row := _touch(rows, "items", item_id)
			add(item_row, "units", 1)
			if seen_items.has(item_id):
				continue
			seen_items[item_id] = true
			var item := registry.get_definition(StringName(item_id), false) as ItemDefinition
			if item != null:
				for ability_id in item.ability_ids:
					var source: Dictionary = sources.get(String(ability_id), {})
					for metric in ["damage", "healing", "uses"]:
						add(item_row, metric, float(source.get(metric, 0)))
	var encounter_row := _touch(rows, "encounters", String(result.encounter_id))
	add(encounter_row, "deaths", lost)
	add(encounter_row, "hero_deaths", hero_deaths)
	add(encounter_row, "duration", result.duration)
	add(encounter_row, "enrage_battles", 1 if result.enrage_stacks > 0 else 0)
	add(encounter_row, "enrage_stacks", result.enrage_stacks)
	var won := result.winner == &"player"
	var battle := {"id": result.result_id, "act": run.current_act, "index": run.encounter_index + 1,
		"encounter": String(result.encounter_id), "win": won, "duration": result.duration, "gold": run.gold + result.gold_reward,
		"reward": result.gold_reward, "soldiers_lost": lost, "hero_deaths": hero_deaths, "enrage_stacks": result.enrage_stacks,
		"hero_damage": hero_damage, "army_damage": army_damage, "entities": rows}
	run.analytics.battles.append(battle)
	for group in GROUPS:
		for id: String in rows[group]:
			var target := entry(run, group, id)
			merge_entity(target, rows[group][id])
			add(target, "battles", 1)
			add(target, "battle_wins", 1 if won else 0)
			for level_key: String in rows[group][id].get("levels", {}):
				var l: Dictionary = target.levels.get(level_key, {})
				merge_entity(l, rows[group][id].levels[level_key])
				add(l, "battles", 1)
				add(l, "battle_wins", 1 if won else 0)
				target.levels[level_key] = l


static func merge_entity(target: Dictionary, source: Dictionary) -> void:
	for metric in METRICS + ["duration", "hero_deaths", "enrage_battles", "enrage_stacks"]:
		add(target, metric, float(source.get(metric, 0)))
	target["max_level"] = maxi(int(target.get("max_level", 0)), int(source.get("max_level", 0)))


static func snapshot(run: RunState) -> Dictionary:
	ensure(run)
	var record := run.analytics.duplicate(true)
	# Stable legacy identity, without drawing from a gameplay RNG stream.
	if not record.has("id"):
		record.id = "legacy-" + (str(run.run_seed) + JSON.stringify(record.heroes)).sha256_text()
	var hero_levels := 0.0
	var final_heroes := {}
	for hero in run.heroes:
		hero_levels += hero.level
		final_heroes[String(hero.definition_id)] = {"level": hero.level, "state": String(hero.life_state)}
	var ranks := 0.0
	for soldier in run.soldiers:
		ranks += soldier.veterancy_level
	record["status"] = String(run.run_status)
	record["seed"] = str(run.run_seed)
	record["act"] = run.current_act
	record["index"] = run.encounter_index + 1
	record["gold"] = run.gold
	record["battles_fought"] = int(run.run_statistics.get("battles_fought", 0))
	record["battles_won"] = int(run.run_statistics.get("battles_won", 0))
	record["gold_earned"] = int(run.run_statistics.get("gold_earned", 0))
	record["enemies_slain"] = int(run.run_statistics.get("enemies_slain", 0))
	record["soldiers_lost"] = int(run.run_statistics.get("soldiers_lost", 0))
	record["hero_level"] = hero_levels / maxf(run.heroes.size(), 1)
	record["final_heroes"] = final_heroes
	record["veterancy"] = ranks / maxf(run.soldiers.size(), 1)
	return record
