class_name SimBot
extends RefCounted


## Scripted player for RunSimulator. Every style takes the same free decisions
## (events, Hero level-up rewards, Encounter cards); styles differ only in how Gold is
## spent in the Market and on post-battle Soldier rewards:
##   heroes    - items for every Hero (the weakest Hero gets the next item)
##   one_hero  - items only for focus_hero (0..2); strongest-Hero Execution still applies
##   army      - Job unlocks, capacity and purchased skills for every Job
##   one_job   - all army spending on job_a
##   two_jobs  - army spending split between job_a and job_b
## Army styles buy skill levels through the same Market service as the player.
## A Job can grow up to the whole roster.
##   nothing   - never buys anything

const STYLES := ["heroes", "one_hero", "army", "one_job", "two_jobs", "nothing"]
const STYLE_NAMES := {
	"heroes": "Heroes only",
	"one_hero": "One Hero",
	"army": "Army only",
	"one_job": "One Job",
	"two_jobs": "Two Jobs",
	"nothing": "No upgrades",
}
const ARMY_OFFERS := [&"job_unlock", &"job_capacity", &"job_ability", &"job_item"]
const ARMY_STYLES := ["army", "one_job", "two_jobs"]
const UNIT_REWARDS := preload("res://data/runtime/unit_reward_service.gd")
const JOB_ITEMS := preload("res://data/runtime/job_item_service.gd")
const TIER_RANK := {"Low": 0, "Moderate": 1, "High": 2, "Elite": 3, "Boss": 4}

var style := "nothing"
var job_a: StringName = &"job.warrior"
var job_b: StringName = &"job.archer"
var focus_hero := 0
var encounter_pick := "easiest"
var resurrect := true
var max_rerolls := 1
var reward_soldiers := true
var reward_budget_percent := 50
var registry: Node
var rng := RandomNumberGenerator.new()


func _init(config: Dictionary, content_registry: Node, seed: int) -> void:
	style = String(config.get("style", "nothing"))
	job_a = StringName(config.get("job_a", "job.warrior"))
	job_b = StringName(config.get("job_b", "job.archer"))
	focus_hero = int(config.get("focus_hero", 0))
	encounter_pick = String(config.get("encounter_pick", "easiest"))
	resurrect = bool(config.get("resurrect", true))
	max_rerolls = int(config.get("max_rerolls", 1))
	reward_soldiers = bool(config.get("reward_soldiers", true))
	reward_budget_percent = clampi(int(config.get("reward_budget_percent", 50)), 0, 100)
	registry = content_registry
	rng.seed = seed * 7919 + 17


# --- free decisions -------------------------------------------------------------

## Resolves Hero level-up rewards and pending Run Events.
func resolve_pending(run: RunState) -> RunState:
	# The player must execute the strongest Hero before opening deferred Boss
	# level-up offers. Choosing skills first changes both the build and RNG stream.
	if run.run_phase == &"execution":
		return run
	var guard := 0
	while guard < 128 and (not run.pending_hero_ability_reward.is_empty() or not run.pending_event.is_empty()):
		guard += 1
		if not run.pending_hero_ability_reward.is_empty():
			if run.pending_hero_ability_reward.offers.is_empty():
				var prepared := HeroAbilityRewardService.prepare_reward(run, registry)
				if not prepared.ok or run.pending_hero_ability_reward.offers.is_empty():
					run.pending_hero_ability_reward = PendingHeroAbilityReward.new()
					continue
			var offers := run.pending_hero_ability_reward.offers
			var chosen := HeroAbilityRewardService.choose(run, offers[rng.randi_range(0, offers.size() - 1)].offer_id, registry)
			if chosen.ok:
				run = chosen.run_state
			else:
				run.pending_hero_ability_reward = PendingHeroAbilityReward.new()
			continue
		var event := registry.get_definition(run.pending_event.event_id, false) as RunEventDefinition
		var node := event.get_node_definition(run.pending_event.node_id) if event != null else null
		var available: Array[RunEventChoice] = []
		if node != null:
			for choice in node.choices:
				if choice != null and RunEventService.choice_status(run, choice, registry).ok:
					available.append(choice)
		if available.is_empty():
			run.pending_event.clear()
			continue
		var result := RunEventService.choose(run, available[rng.randi_range(0, available.size() - 1)].choice_id, registry)
		if result.ok:
			run = result.run_state
		else:
			run.pending_event.clear()
	return run


func pick_encounter(run: RunState) -> StringName:
	var ids := run.available_encounter_ids.duplicate()
	if ids.is_empty():
		return &""
	if encounter_pick == "random" or ids.size() == 1:
		return ids[rng.randi_range(0, ids.size() - 1)]
	ids.sort_custom(func(a: StringName, b: StringName) -> bool:
		var first := _difficulty(a)
		var second := _difficulty(b)
		return first < second if not is_equal_approx(first, second) else String(a) < String(b)
	)
	return ids[0] if encounter_pick == "easiest" else ids[-1]


func _difficulty(encounter_id: StringName) -> float:
	var encounter := registry.get_definition(encounter_id, false) as EncounterDefinition
	if encounter == null:
		return 0.0
	return float(TIER_RANK.get(encounter.difficulty_hint, 1)) * 10.0 + encounter.enemy_power


## The Hero to execute after the Act I Boss. The game only allows executing the
## strongest Hero (ExecutionService), so every style - One Hero included - loses it.
func execution_target(run: RunState) -> String:
	return ExecutionService.strongest_hero_id(run, registry)


# --- post-battle Soldier rewards -------------------------------------------------

## Called in the result window, after next-cycle generation but before events,
## Execution and Market shopping. Uses the same receipt/price/XP service as the UI.
func reward_after_battle(run: RunState, battle: Dictionary, report: Dictionary) -> RunState:
	if not battle.has("unit_rewards"):
		battle["unit_rewards"] = []
		battle["reward_gold"] = 0
		battle["reward_xp"] = 0
	if not reward_soldiers or style not in ARMY_STYLES or not bool(battle.get("win", false)) or run.run_status != RunState.STATUS_ACTIVE:
		return run
	if battle.has("reward_budget_gold"):
		return run
	var reserve := 0
	if resurrect:
		var condemned := execution_target(run) if run.run_phase == &"execution" else ""
		for hero in run.heroes:
			if hero.life_state == HeroState.DEAD and hero.unique_id != condemned:
				reserve += progression_cost()
	var budget := floori(maxi(run.gold - reserve, 0) * reward_budget_percent / 100.0)
	battle["reward_budget_gold"] = budget
	var candidates: Array[Dictionary] = []
	var result_id := String(battle.get("result_id", ""))
	for soldier in run.soldiers:
		if style != "army" and not _job_allowed(soldier.current_job_id):
			continue
		var state := UNIT_REWARDS.status(run, result_id, soldier.unique_id, registry)
		if state.ok:
			candidates.append({"id": soldier.unique_id, "job": String(soldier.current_job_id), "xp": int(state.bonus_xp)})
	candidates.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return int(a.xp) > int(b.xp) if int(a.xp) != int(b.xp) else String(a.id) < String(b.id)
	)
	for candidate in candidates:
		var state := UNIT_REWARDS.status(run, result_id, candidate.id, registry)
		if not state.ok or int(state.cost) > budget:
			continue
		var paid := UNIT_REWARDS.reward(run, result_id, candidate.id, registry)
		if not paid.ok:
			continue
		run = paid.run_state
		budget -= int(paid.cost)
		report.spent["unit_rewards"] = int(report.spent.get("unit_rewards", 0)) + int(paid.cost)
		report["rewarded_soldiers"] = int(report.get("rewarded_soldiers", 0)) + 1
		report["reward_xp"] = int(report.get("reward_xp", 0)) + int(paid.bonus_xp)
		battle.reward_gold = int(battle.reward_gold) + int(paid.cost)
		battle.reward_xp = int(battle.reward_xp) + int(paid.bonus_xp)
		battle.unit_rewards.append({"runtime_id": String(candidate.id), "job_id": candidate.job,
			"xp": int(paid.bonus_xp), "cost": int(paid.cost), "rank_before": int(paid.old_level), "rank_after": int(paid.new_level)})
	return run


# --- Management -----------------------------------------------------------------

func manage(run: RunState, report: Dictionary) -> void:
	_auto_equip_spare_items(run)
	if resurrect:
		for hero in run.heroes:
			if hero.life_state == HeroState.DEAD and ResurrectionService.resurrect(run, hero.unique_id, registry).ok:
				report.spent.resurrection = int(report.spent.resurrection) + progression_cost()
	if style == "nothing":
		return
	var rerolls := 0
	var guard := 0
	while guard < 20:
		guard += 1
		var offer := _best_offer(run)
		if offer == null:
			var price := MarketService.reroll_price(run.market)
			if rerolls >= max_rerolls or run.gold < price + 150 or not MarketService.reroll(run, registry).ok:
				break
			rerolls += 1
			report.spent.reroll = int(report.spent.reroll) + price
			continue
		var bought := _buy_offer(run, offer, report)
		if not bought.ok:
			break
		var key := "hero_items" if offer.offer_type == &"hero_item" else ("job_items" if offer.offer_type == &"job_item" else String(offer.offer_type))
		report.spent[key] = int(report.spent.get(key, 0)) + offer.price
	_organize_army(run)


func progression_cost() -> int:
	var progression := registry.get_definition(&"progression.demo", false) as ProgressionDefinition
	return progression.resurrection_cost if progression != null else 0


func _best_offer(run: RunState) -> MarketOffer:
	var best: MarketOffer
	var best_score := -INF
	for offer in run.market.offers:
		if offer.price > run.gold:
			continue
		var score := _offer_score(run, offer)
		if score > best_score:
			best = offer
			best_score = score
	return best if best_score > -INF and best_score > -1000.0 else null


## Higher is better; -INF means the style never buys it.
func _offer_score(run: RunState, offer: MarketOffer) -> float:
	match style:
		"heroes", "one_hero":
			if offer.offer_type != &"hero_item":
				return -INF
			var item := registry.get_definition(offer.content_id, false) as ItemDefinition
			if item == null or _item_target(run, item) < 0:
				return -INF
			return float(item.price)
		"army", "one_job", "two_jobs":
			if offer.offer_type not in ARMY_OFFERS:
				return -INF
			var job_id := StringName(offer.target_id if offer.offer_type in [&"job_ability", &"job_item"] else String(offer.content_id))
			if not _job_allowed(job_id):
				return -INF
			var capacity := int(run.job_capacities.get(String(job_id), 0))
			if not run.unlocked_job_ids.has(job_id):
				return 300.0 if offer.offer_type == &"job_unlock" else -INF
			if offer.offer_type == &"job_item":
				var item := registry.get_definition(offer.content_id, false) as ItemDefinition
				return 260.0 + minf(_assigned(run, job_id), 6) * 2.0 if _assigned(run, job_id) > 0 and JOB_ITEMS.can_buy(run, item, job_id).ok else -INF
			if offer.offer_type == &"job_ability":
				var ability := registry.get_definition(offer.content_id, false) as AbilityDefinition
				var can_buy := false
				for build in run.job_builds:
					if build.job_id == job_id and ability != null and build.can_purchase(ability, registry):
						can_buy = true
				if not can_buy:
					return -INF
				return 275.0
			# Extra places: the Job with fewer places goes first, so Two Jobs (and Army)
			# grow evenly. The only limit is the roster size.
			if capacity >= _total_job_slots_left(run, job_id):
				return -INF
			return 250.0 - capacity * 10.0
	return -INF


## A Job never needs more places than there are Soldiers not already in other Jobs.
func _total_job_slots_left(run: RunState, job_id: StringName) -> int:
	var in_other_jobs := 0
	for soldier in run.soldiers:
		if soldier.current_job_id != job_id and soldier.current_job_id != &"job.militia":
			in_other_jobs += 1
	return run.soldiers.size() - in_other_jobs


func _job_allowed(job_id: StringName) -> bool:
	if job_id == &"job.militia":
		return style == "army"
	match style:
		"one_job":
			return job_id == job_a
		"two_jobs":
			return job_id == job_a or job_id == job_b
	return true


func _assigned(run: RunState, job_id: StringName) -> int:
	return run.soldiers.filter(func(s: SoldierState) -> bool: return s.current_job_id == job_id).size()


## Index of the Hero who should wear a new item, or -1.
func _item_target(run: RunState, item: ItemDefinition) -> int:
	var best := -1
	var lowest := INF
	for index in run.heroes.size():
		var hero := run.heroes[index]
		if hero.life_state == HeroState.EXECUTED:
			continue
		if style == "one_hero" and index != focus_hero:
			continue
		var definition := registry.get_definition(hero.definition_id, false) as HeroDefinition
		if not item.is_compatible_with_hero(definition):
			continue
		if hero.item_ids.size() >= HeroState.MAX_ITEM_SLOTS and _cheapest_item_price(run, hero) >= item.price:
			continue
		var score := MarketGenerator.hero_main_score(run, hero, registry)
		if score < lowest:
			lowest = score
			best = index
	return best


func _cheapest_item_price(run: RunState, hero: HeroState) -> int:
	var cheapest := 1 << 30
	for instance_id in hero.item_ids:
		var item := registry.get_definition(run.inventory.get_definition_id(instance_id), false) as ItemDefinition
		if item != null:
			cheapest = mini(cheapest, item.price)
	return cheapest


func _buy_offer(run: RunState, offer: MarketOffer, report: Dictionary) -> Dictionary:
	if offer.offer_type != &"hero_item":
		return MarketService.buy_offer(run, offer.offer_id, registry)
	var item := registry.get_definition(offer.content_id, false) as ItemDefinition
	if item == null:
		return {"ok": false}
	var hero_index := _item_target(run, item)
	if hero_index < 0:
		return {"ok": false}
	var hero := run.heroes[hero_index]
	if hero.item_ids.size() >= HeroState.MAX_ITEM_SLOTS:
		var cheapest := 1 << 30
		var slot := -1
		for index in hero.item_ids.size():
			var old := registry.get_definition(run.inventory.get_definition_id(hero.item_ids[index]), false) as ItemDefinition
			if old != null and old.sell_price > 0 and old.price < cheapest:
				cheapest = old.price
				slot = index
		if slot < 0:
			return {"ok": false}
		var sale := ArmyBuildService.perform_drop(run, {"source": &"equipped_item", "owner_kind": &"hero", "owner_index": hero_index,
			"slot_index": slot, "instance_id": hero.item_ids[slot]}, {"target": &"sell"}, registry)
		if not sale.ok:
			return sale
		report["gold_from_sales"] = int(report.get("gold_from_sales", 0)) + int(sale.gold)
	# Player purchases go to a free slot; upgrades first sell old gear, never push
	# an occupied slot into a hidden inventory as the old simulator did.
	return ArmyBuildService.perform_drop(run, {"source": &"market", "offer_id": offer.offer_id},
		{"target": &"equipment", "owner_kind": &"hero", "owner_index": hero_index, "slot_index": -1}, registry)


## Management automatically equips free event gear, regardless of spending style.
func _auto_equip_spare_items(run: RunState) -> void:
	for entry in EquipmentService.get_unequipped_items(run):
		var item := registry.get_definition(StringName(entry.definition_id), false) as ItemDefinition
		if item == null:
			continue
		var order: Array[int] = []
		if style == "one_hero" and focus_hero >= 0 and focus_hero < run.heroes.size():
			order.append(focus_hero)
		for index in run.heroes.size():
			if not order.has(index):
				order.append(index)
		for index in order:
			var hero := run.heroes[index]
			var definition := registry.get_definition(hero.definition_id, false) as HeroDefinition
			if hero.life_state != HeroState.EXECUTED and hero.item_ids.size() < HeroState.MAX_ITEM_SLOTS and item.is_compatible_with_hero(definition):
				EquipmentService.equip_or_swap(run, &"hero", index, hero.item_ids.size(), StringName(entry.instance_id), registry)
				break


## Moves Militia into Jobs with free capacity and fills Job ability slots.
func _organize_army(run: RunState) -> void:
	for job_id in run.unlocked_job_ids:
		if job_id == &"job.militia":
			continue
		if style in ["one_job", "two_jobs"] and not _job_allowed(job_id):
			continue
		var free := int(run.job_capacities.get(String(job_id), 0)) - _assigned(run, job_id)
		while free > 0:
			var candidate := -1
			var lowest_veterancy := 1 << 30
			var lowest_xp := 1 << 60
			for index in run.soldiers.size():
				var soldier := run.soldiers[index]
				if soldier.current_job_id == &"job.militia" and (soldier.veterancy_level < lowest_veterancy or (soldier.veterancy_level == lowest_veterancy and soldier.veterancy_xp < lowest_xp)):
					lowest_veterancy = soldier.veterancy_level
					lowest_xp = soldier.veterancy_xp
					candidate = index
			if candidate < 0:
				break
			var moved := ArmyBuildService.perform_drop(run, {"source": &"soldier", "soldier_index": candidate}, {"target": &"job", "job_id": job_id}, registry)
			if not moved.ok:
				break
			free -= 1
	for build in run.job_builds:
		if build.has_owned_upgrade(build.active_ability_id, registry):
			build.active_ability_id = &""
		var current_passives: Array[StringName] = []
		for id in build.passive_ability_ids:
			if not build.has_owned_upgrade(id, registry):
				current_passives.append(id)
		build.passive_ability_ids = current_passives
		for ability_id in build.owned_ability_ids:
			var ability := registry.get_definition(ability_id, false) as AbilityDefinition
			if ability == null or build.has_owned_upgrade(ability_id, registry):
				continue
			build.equip_purchased_ability(ability)
