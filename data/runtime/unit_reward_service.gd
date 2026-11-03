extends RefCounted

## A staged post-battle transaction. The caller saves the returned run before
## publishing it, so a failed save cannot spend Gold or grant the reward in memory.
const PROGRESSION_ID := &"progression.demo"
const ANALYTICS := preload("res://data/runtime/run_analytics.gd")


static func record_battle(run: RunState, result_id: String, changes: Array) -> void:
	var units := {}
	for change: Dictionary in changes:
		var xp := int(change.get("xp", 0))
		if bool(change.get("lost", false)) or xp <= 0:
			continue
		if int(change.get("unit_kind", -1)) != CombatUnitSnapshot.UnitKind.SOLDIER:
			continue
		units[String(change.runtime_id)] = {"xp": xp, "rewarded": false}
	run.last_battle_rewards = {"result_id": result_id, "units": units}


static func status(run: RunState, result_id: String, runtime_id: String, registry: Node) -> Dictionary:
	var progression := registry.get_definition(PROGRESSION_ID, false) as ProgressionDefinition
	var answer := {"ok": false, "error": "", "cost": maxi(progression.unit_reward_cost, 0) if progression != null else 0,
		"bonus_xp": 0, "rewarded": false}
	if run == null or result_id.is_empty() or String(run.last_battle_rewards.get("result_id", "")) != result_id or not run.applied_combat_result_ids.has(result_id):
		answer.error = "Rewards are only available for the latest completed battle."
		return answer
	# Check the roster, not only the ledger: older saves can contain Hero entries.
	for hero in run.heroes:
		if hero.unique_id == runtime_id:
			answer.error = "Heroes cannot receive unit rewards."
			return answer
	var units: Dictionary = run.last_battle_rewards.get("units", {})
	var entry: Dictionary = units.get(runtime_id, {})
	answer.bonus_xp = maxi(int(entry.get("xp", 0)), 0)
	answer.rewarded = bool(entry.get("rewarded", false))
	if answer.rewarded:
		answer.error = "Already rewarded: +%d bonus XP." % answer.bonus_xp
	elif progression == null:
		answer.error = "Progression settings are missing."
	elif _find_soldier(run, runtime_id) == null:
		answer.error = "This unit is no longer in the company."
	elif answer.bonus_xp <= 0:
		answer.error = "This unit kept no XP from the battle."
	elif run.gold < int(answer.cost):
		answer.error = "Need %d more Gold to reward this unit." % (int(answer.cost) - run.gold)
	else:
		answer.ok = true
	return answer


static func reward(run: RunState, result_id: String, runtime_id: String, registry: Node) -> Dictionary:
	var checked := status(run, result_id, runtime_id, registry)
	if not checked.ok:
		return checked
	var staged := RunState.from_dictionary(run.to_dictionary())
	var unit := _find_soldier(staged, runtime_id)
	var progression := registry.get_definition(PROGRESSION_ID) as ProgressionDefinition
	var bonus_xp := int(checked.bonus_xp)
	var old_level := unit.veterancy_level
	unit.veterancy_xp += bonus_xp
	unit.veterancy_level = progression.veterancy_level_for_xp(unit.veterancy_xp)
	var new_level := unit.veterancy_level
	staged.gold -= int(checked.cost)
	ANALYTICS.spend(staged, "unit_rewards", int(checked.cost))
	ANALYTICS.add(staged.analytics, "reward_count", 1)
	ANALYTICS.add(staged.analytics, "reward_xp", bonus_xp)
	staged.last_battle_rewards.units[runtime_id]["rewarded"] = true
	staged.last_battle_rewards.units[runtime_id]["new_level"] = new_level
	return {"ok": true, "error": "", "run_state": staged, "runtime_id": runtime_id,
		"bonus_xp": bonus_xp, "cost": int(checked.cost), "old_level": old_level, "new_level": new_level}


static func _find_soldier(run: RunState, runtime_id: String) -> SoldierState:
	for soldier in run.soldiers:
		if soldier.unique_id == runtime_id:
			return soldier
	return null
