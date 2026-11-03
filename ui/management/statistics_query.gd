extends RefCounted
## Read-only view model. Denominators are explicit: a battle counts once per
## content ID, regardless of duplicate gear or the number of Soldiers in a Job.

const ANALYTICS := preload("res://data/runtime/run_analytics.gd")


static func ended(record: Dictionary) -> bool:
	return String(record.get("status", "active")) in ["defeat", "demo_complete", "abandoned"]


static func clear(record: Dictionary) -> bool:
	return String(record.get("status", "")) == "demo_complete"


static func matches(record: Dictionary, hero: String, job: String) -> bool:
	if not hero.is_empty() and not (record.get("heroes", []) as Array).has(hero):
		return false
	return job.is_empty() or (record.get("entities", {}).get("jobs", {}) as Dictionary).has(job)


static func summarize(records: Array[Dictionary]) -> Dictionary:
	var result := {"runs": records.size(), "ended": 0, "clears": 0, "active": 0, "abandoned": 0, "battles": 0,
		"wins": 0, "best": 0, "depth": 0, "gold": 0, "lost": 0, "kills": 0, "duration": 0.0,
		"hero_level": 0.0, "veterancy": 0.0, "reward_count": 0, "reward_xp": 0, "spent": {}, "transactions": {}, "income": {}, "entities": {}, "depths": {}}
	for group in ANALYTICS.GROUPS:
		result.entities[group] = {}
	for record in records:
		result.ended += 1 if ended(record) else 0
		result.clears += 1 if clear(record) else 0
		result.active += 1 if record.get("status", "") == "active" else 0
		result.abandoned += 1 if record.get("status", "") == "abandoned" else 0
		result.battles += int(record.get("battles_fought", 0))
		var wins := int(record.get("battles_won", 0))
		result.wins += wins
		result.depth += wins
		result.best = maxi(result.best, wins)
		var depth_key := str(wins)
		result.depths[depth_key] = int(result.depths.get(depth_key, 0)) + 1
		result.gold += int(record.get("gold_earned", 0))
		result.lost += int(record.get("soldiers_lost", 0))
		result.kills += int(record.get("enemies_slain", 0))
		for metric in ["hero_level", "veterancy", "reward_count", "reward_xp"]:
			ANALYTICS.add(result, metric, float(record.get(metric, 0)))
		for group in ["spent", "transactions", "income"]:
			for key: String in record.get(group, {}):
				ANALYTICS.add(result[group], key, float(record[group][key]))
		for battle in record.get("battles", []):
			result.duration += float(battle.get("duration", 0))
		for group in ANALYTICS.GROUPS:
			var ids: Array = (record.get("entities", {}).get(group, {}) as Dictionary).keys()
			if group == "heroes":
				for id in record.get("heroes", []):
					if not ids.has(id):
						ids.append(id)
			for id: String in ids:
				var target: Dictionary = result.entities[group].get(id, {"id": id, "runs": 0, "ended": 0, "clears": 0, "depth": 0, "best": 0, "levels": {}})
				var source: Dictionary = record.get("entities", {}).get(group, {}).get(id, {})
				target.runs += 1
				target.ended += 1 if ended(record) else 0
				target.clears += 1 if clear(record) else 0
				target.depth += wins
				target.best = maxi(target.best, wins)
				ANALYTICS.merge_entity(target, source)
				ANALYTICS.add(target, "peak_level_sum", float(source.get("max_level", 0)))
				for metric in ["battles", "battle_wins"]:
					ANALYTICS.add(target, metric, float(source.get(metric, 0)))
				for level: String in source.get("levels", {}):
					var l: Dictionary = target.levels.get(level, {})
					ANALYTICS.add(l, "runs", 1)
					ANALYTICS.add(l, "ended", 1 if ended(record) else 0)
					ANALYTICS.add(l, "clears", 1 if clear(record) else 0)
					ANALYTICS.add(l, "depth", wins)
					l["best"] = maxi(int(l.get("best", 0)), wins)
					ANALYTICS.merge_entity(l, source.levels[level])
					for metric in ["battles", "battle_wins"]:
						ANALYTICS.add(l, metric, float(source.levels[level].get(metric, 0)))
					target.levels[level] = l
				result.entities[group][id] = target
	return result
