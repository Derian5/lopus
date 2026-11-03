extends SceneTree


const MAIN_SCENE := preload("res://main.tscn")
const MANAGEMENT_SCENE := preload("res://ui/management/management.tscn")

class ChoiceStream:
	extends RngStreamState
	var first_value := 0
	var first := true
	func next_u32() -> int:
		if first:
			first = false
			return first_value
		return super.next_u32()

class EmptyRegistry:
	extends Node
	var definitions: Dictionary = {}

var failures := 0
var registry: Node


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	registry = root.get_node("ContentRegistry")
	_test_generation_and_bias()
	_test_army_probability_and_legacy_slots()
	_test_buy_transactions()
	_test_reroll_transactions()
	_test_pin_refresh_transactions()
	_test_sell_transactions()
	await _test_post_combat_visit()
	await _test_free_reroll_ui()
	if failures == 0:
		print("Stage 11 economy and Market tests passed.")
		quit()
	else:
		push_error("Stage 11 Market tests failed: %d" % failures)
		quit(1)


func _test_generation_and_bias() -> void:
	var first := DemoRunFactory.create_starting_run(1111)
	var second := DemoRunFactory.create_starting_run(1111)
	_check(first.market.offers.size() == 3, "Market generates exactly three offers.")
	_check(first.market.to_dictionary() == second.market.to_dictionary(), "Equal seeds generate identical persisted offers.")
	_check(first.market_rng.to_dictionary() == second.market_rng.to_dictionary(), "Equal generation consumes identical Market RNG draws.")
	var offer_ids: Dictionary = {}
	for offer in first.market.offers:
		_check(offer.is_valid(), "Every generated offer has a complete schema.")
		_check(not offer_ids.has(offer.offer_id), "Generated offer IDs are unique.")
		offer_ids[offer.offer_id] = true
		_check(offer.offer_type != &"hero_ability", "Hero abilities never appear in generated Market offers.")

	var eligible_types: Dictionary = {}
	var has_innate_summon_offer := false
	first.unlocked_job_ids.append(&"job.warrior")
	first.job_capacities["job.warrior"] = 1
	for candidate in MarketGenerator._collect_candidates(first, registry):
		eligible_types[candidate.offer_type] = true
		_check(candidate.offer_type != &"hero_ability", "Hero abilities are absent from the complete Market candidate pool.")
		has_innate_summon_offer = has_innate_summon_offer or candidate.content_id in [&"ability.summoner_job_summon", &"ability.enemy_summon"]
	for offer_type in [&"hero_item", &"job_unlock", &"job_capacity"]:
		_check(eligible_types.has(offer_type), "Offer type %s has eligible data-driven content." % offer_type)
	_check(eligible_types.has(&"job_ability"), "Unlocking Warrior offers its first purchasable skill level.")
	first.unlocked_job_ids.append(&"job.archer")
	first.job_capacities["job.archer"] = 1
	var unlocked_types: Dictionary = {}
	for candidate in MarketGenerator._collect_candidates(first, registry):
		unlocked_types[candidate.offer_type] = true
	_check(unlocked_types.has(&"job_ability"), "Unlocking Archer adds its first skill level to the Market pool.")
	_check(not has_innate_summon_offer, "Innate Job and enemy summon abilities stay hidden from the Market.")
	var malformed := _offer("malformed", &"unsupported_item", &"item.gravedigger_fang", 1, &"soldier", "")
	_check(not MarketService.validate_offer_schema(first, malformed, registry).ok, "Offer restrictions must match their referenced content.")
	malformed.target_type = &"hero"
	_check(not malformed.is_valid(), "Offer types reject contradictory target types.")

	var executed_id := first.heroes[1].unique_id
	first.heroes[1].life_state = HeroState.EXECUTED
	var staged := RngStreamState.from_dictionary(first.market_rng.to_dictionary())
	var generated := MarketGenerator.generate_offers(first, registry, staged, first.market.next_offer_serial)
	_check(generated.ok, "Market remains generatable after a Hero is executed.")
	if generated.ok:
		for offer in generated.offers:
			_check(offer.target_id != executed_id, "Executed Heroes never receive offers.")

	first.job_capacities["job.warrior"] = first.soldiers.size()
	for candidate in MarketGenerator._collect_candidates(first, registry):
		_check(
			candidate.offer_type != &"job_capacity" or candidate.content_id != &"job.warrior",
			"Capacity offers are omitted when no soldier can use the upgrade."
		)

	var main := first.heroes[0]
	var neglected := first.heroes[2]
	main.level = 5
	var expensive_item := first.inventory.create_item(&"item.bone_bell")
	main.item_ids.append(expensive_item)
	var main_score := MarketGenerator.hero_main_score(first, main, registry)
	var neglected_score := MarketGenerator.hero_main_score(first, neglected, registry)
	var main_bias := MarketGenerator.hero_bias_multiplier(first, main, registry)
	var neglected_bias := MarketGenerator.hero_bias_multiplier(first, neglected, registry)
	_check(main_score > neglected_score, "Main Score includes level, owned abilities, and equipped item value.")
	_check(neglected_bias > main_bias and neglected_bias < 3.0, "Neglected Heroes receive a soft, non-guaranteed quality weight increase.")


func _test_buy_transactions() -> void:
	var test_job_ability := AbilityDefinition.new()
	test_job_ability.id = &"ability.test_job_active"
	test_job_ability.display_name = "Test Job Active"
	test_job_ability.available_to_heroes = false
	registry.register_definition(test_job_ability, false)
	(registry.get_definition(&"job.archer") as JobDefinition).available_ability_ids.append(test_job_ability.id)
	var run := DemoRunFactory.create_starting_run(2222)
	run.unlocked_job_ids.append(&"job.warrior")
	run.job_capacities["job.warrior"] = 1
	run.gold = 1000
	var purchase_cases: Array[Dictionary] = [
		{"offer": _offer("buy-hi", &"hero_item", &"item.gravedigger_fang", 45, &"hero", ""), "kind": "hero_item"},
		{"offer": _offer("buy-ju", &"job_unlock", &"job.archer", 50, &"job", "job.archer"), "kind": "job_unlock"},
		{"offer": _offer("buy-jc", &"job_capacity", &"job.warrior", 55, &"job", "job.warrior"), "kind": "job_capacity"},
		{"offer": _offer("buy-ja", &"job_ability", &"ability.test_job_active", 60, &"job", "job.archer"), "kind": "job_ability"},
	]
	for test_case in purchase_cases:
		var offer: MarketOffer = test_case.offer
		run.market.offers.append(offer)
		var gold_before := run.gold
		var items_before := run.inventory.items.size()
		var capacity_before := int(run.job_capacities.get("job.warrior", 0))
		var result := MarketService.buy_offer(run, offer.offer_id, registry)
		_check(result.ok, "%s purchase succeeds." % test_case.kind)
		_check(run.gold == gold_before - offer.price and not run.market.offers.has(offer), "%s atomically spends Gold and removes its offer." % test_case.kind)
		match test_case.kind:
			"hero_item":
				_check(run.inventory.items.size() == items_before + 1, "Hero item purchase creates exactly one stable inventory instance.")
				var purchased := run.inventory.items[-1]
				_check(not purchased.has("bound_target_id"), "Hero item purchases do not persist a personal Hero binding.")
				var another_hero := EquipmentService.equip_or_swap(run, &"hero", 1, 0, StringName(purchased.instance_id), registry)
				_check(another_hero.ok, "An unrestricted purchased item can be equipped by any Hero.")
			"job_unlock": _check(run.unlocked_job_ids.has(&"job.archer") and int(run.job_capacities["job.archer"]) == 1, "Job purchase unlocks the Job with usable capacity.")
			"job_capacity": _check(int(run.job_capacities["job.warrior"]) == capacity_before + 1, "Capacity purchase applies exactly one upgrade.")
			"job_ability": _check(_job_build(run, &"job.archer").owned_ability_ids.has(offer.content_id), "Job Ability purchase grants shared ownership.")
	var stale_unlock := _offer("stale-unlock", &"job_unlock", &"job.warrior", 50, &"job", "job.warrior")
	run.market.offers.append(stale_unlock)
	var warrior_capacity_before := int(run.job_capacities["job.warrior"])
	var stale_result := MarketService.buy_offer(run, stale_unlock.offer_id, registry)
	_check(stale_result.ok and int(run.job_capacities["job.warrior"]) == warrior_capacity_before + 1, "A stale Job unlock offer from an older save purchases capacity instead of becoming unusable.")

	var blocked := _offer("blocked", &"hero_ability", &"ability.greed_dagger_nova", 999, &"hero", run.heroes[0].unique_id)
	run.market.offers.append(blocked)
	_check(not blocked.is_valid() and not MarketService.validate_offer_schema(run, blocked, registry).ok, "A forged Hero Ability Market offer is rejected by the schema.")
	run.gold = 0
	var before := run.to_dictionary()
	var failed := MarketService.buy_offer(run, blocked.offer_id, registry)
	_check(not failed.ok and run.to_dictionary() == before, "A rejected purchase changes neither Gold, ownership, nor offer state.")


func _test_reroll_transactions() -> void:
	var run := DemoRunFactory.create_starting_run(3333)
	var restored := RunState.from_dictionary(run.to_dictionary())
	run.gold = 1000
	restored.gold = 1000
	var first := MarketService.reroll(run, registry)
	var restored_first := MarketService.reroll(restored, registry)
	_check(first.ok and restored_first.ok and first.price == 0 and run.gold == 1000 and run.market.free_reroll_used, "The first reroll is free and consumes its one-use allowance.")
	_check(run.market.to_dictionary() == restored.market.to_dictionary(), "The next reroll after Load produces the same assortment.")
	_check(run.market_rng.to_dictionary() == restored.market_rng.to_dictionary(), "Reroll commits the same persisted RNG state after Load.")
	var second := MarketService.reroll(run, registry)
	_check(second.ok and second.price == 50 and run.market.reroll_count == 1, "The first paid reroll costs 50 Gold; free rerolls do not increase the paid price.")
	var third := MarketService.reroll(run, registry)
	_check(third.ok and third.price == 75 and run.market.reroll_count == 2, "Subsequent paid rerolls increase by 25 Gold.")
	var same_visit := run.to_dictionary()
	_check(MarketService.begin_visit(run, registry).ok and run.to_dictionary() == same_visit, "Reopening the same battle's Market does not regenerate offers or reset free/paid rerolls.")
	run.encounter_index += 1
	var visit := MarketService.begin_visit(run, registry)
	_check(visit.ok and run.market.reroll_count == 0 and MarketService.reroll_price(run.market) == 0, "A new battle resets paid escalation and grants one free reroll.")

	run.gold = 0
	_check(MarketService.reroll(run, registry).ok and run.gold == 0, "The free reroll works with zero Gold.")
	var before := run.to_dictionary()
	var failed := MarketService.reroll(run, registry)
	_check(not failed.ok and run.to_dictionary() == before, "A rejected reroll consumes neither Gold nor RNG state.")
	var free_run := DemoRunFactory.create_starting_run(3335)
	var empty := EmptyRegistry.new()
	var before_failure := free_run.to_dictionary()
	_check(not MarketService.reroll(free_run, empty).ok and free_run.to_dictionary() == before_failure, "Failed generation does not consume the free reroll, IDs, telemetry or RNG.")
	empty.free()


func _test_pin_refresh_transactions() -> void:
	var run := DemoRunFactory.create_starting_run(3334)
	run.gold = 1000
	var pinned_index := run.market.offers.size() - 1
	var pinned_offer := run.market.offers[pinned_index]
	_check(MarketService.set_offer_pinned(run, pinned_offer.offer_id, true).ok, "A Market position can be locked.")
	var restored := RunState.from_dictionary(run.to_dictionary())
	var old_ids: Array[String] = []
	for offer in run.market.offers:
		old_ids.append(offer.offer_id)
	var rerolled := MarketService.reroll(run, registry)
	var restored_reroll := MarketService.reroll(restored, registry)
	_check(rerolled.ok and restored_reroll.ok, "A Market with a locked position can reroll.")
	_check(run.market.to_dictionary() == restored.market.to_dictionary() and run.market_rng.to_dictionary() == restored.market_rng.to_dictionary(), "Locked rerolls remain deterministic after Load.")
	_check(run.market.offers.size() > pinned_index and run.market.offers[pinned_index].offer_id == pinned_offer.offer_id and run.market.offers[pinned_index].is_pinned, "A locked offer keeps its exact position and lock across rerolls.")
	for index in run.market.offers.size():
		if index != pinned_index:
			_check(not old_ids.has(run.market.offers[index].offer_id), "Unlocked Market positions receive fresh offers.")
	run.encounter_index += 1
	var visit := MarketService.begin_visit(run, registry)
	_check(visit.ok and run.market.offers[pinned_index].offer_id == pinned_offer.offer_id and run.market.reroll_count == 0, "Locked positions survive a new Market visit.")
	_check(MarketService.set_offer_pinned(run, pinned_offer.offer_id, false).ok, "A Market position can be unlocked.")
	_check(MarketService.reroll(run, registry).ok and run.market.offers.all(func(offer: MarketOffer) -> bool: return offer.offer_id != pinned_offer.offer_id), "An unlocked offer is replaced by the next reroll.")

	var purchasable := run.market.offers[0]
	MarketService.set_offer_pinned(run, purchasable.offer_id, true)
	_check(MarketService.buy_offer(run, purchasable.offer_id, registry).ok and run.market.offers.all(func(offer: MarketOffer) -> bool: return not offer.is_pinned), "Buying a locked offer removes its lock with the offer.")
	run.market.offers[0].is_pinned = true
	run.gold = 0
	var before := run.to_dictionary()
	_check(not MarketService.reroll(run, registry).ok and run.to_dictionary() == before, "A rejected reroll preserves locked positions and RNG state.")


func _test_sell_transactions() -> void:
	var run := DemoRunFactory.create_starting_run(4444)
	run.inventory.create_item(&"item.gravedigger_fang")
	run.inventory.create_item(&"item.bone_bell")
	var equipped_id := StringName(run.inventory.items[0].instance_id)
	EquipmentService.equip_or_swap(run, &"hero", 0, 0, equipped_id, registry)
	var equipped_before := run.to_dictionary()
	var blocked := MarketService.sell_item(run, equipped_id, registry)
	_check(not blocked.ok and run.to_dictionary() == equipped_before, "Equipped items cannot be sold and remain unchanged.")

	var sold_id := StringName(run.inventory.items[1].instance_id)
	var sold_definition := registry.get_definition(run.inventory.get_definition_id(sold_id)) as ItemDefinition
	var gold_before := run.gold
	var sold := MarketService.sell_item(run, sold_id, registry)
	_check(sold.ok and not run.inventory.has_instance(sold_id), "Selling removes exactly the selected unequipped instance.")
	_check(run.gold == gold_before + sold_definition.sell_price, "Selling grants the data-driven sell price.")


func _test_post_combat_visit() -> void:
	var save_directory := "user://tests/stage11-%d" % Time.get_ticks_usec()
	var manager := SaveManager.new(save_directory)
	manager.delete_save()
	var main = MAIN_SCENE.instantiate()
	main.save_manager = manager
	root.add_child(main)
	await process_frame
	main.active_run = DemoRunFactory.create_starting_run(5555)
	main.active_run.market.reroll_count = 3
	main.active_run.encounter_index += 1
	main.active_run.run_phase = &"combat"
	var pinned_offer_id: String = main.active_run.market.offers[0].offer_id
	main.active_run.market.offers[0].is_pinned = true
	var old_offer_ids := PackedStringArray()
	for offer in main.active_run.market.offers:
		old_offer_ids.append(offer.offer_id)
	main._return_from_combat()
	await process_frame
	var new_offer_ids := PackedStringArray()
	for offer in main.active_run.market.offers:
		new_offer_ids.append(offer.offer_id)
	_check(main.active_run.market.reroll_count == 0 and old_offer_ids != new_offer_ids, "Returning from combat starts exactly one fresh Market visit.")
	_check(main.active_run.market.offers[0].offer_id == pinned_offer_id and main.active_run.market.offers[0].is_pinned, "A locked Market position survives the post-combat refresh.")
	var loaded := manager.load_run(registry)
	_check(loaded.ok and loaded.run_state.market.to_dictionary() == main.active_run.market.to_dictionary(), "The post-combat Market visit is autosaved without regeneration on Load.")
	_check(MarketService.reroll(main.active_run, registry).ok, "Post-combat free reroll can be consumed.")
	_check(manager.save_run(main.active_run, registry).ok, "Consumed free reroll is autosaved.")
	var after_free := manager.load_run(registry)
	_check(after_free.ok and after_free.run_state.market.free_reroll_used and MarketService.reroll_price(after_free.run_state.market) == 50, "Actual Save/Load does not restore a consumed free reroll.")
	main.free()
	manager.delete_save()


func _test_army_probability_and_legacy_slots() -> void:
	var run := DemoRunFactory.create_starting_run(1112)
	for roll in [0, 3006477107, 3006477108, 4294967295]:
		var stream := ChoiceStream.new()
		stream.initialize(71234)
		stream.first_value = roll
		var generated := MarketGenerator.generate_offers(run, registry, stream, 100)
		var has_army := false
		for offer: MarketOffer in generated.offers:
			has_army = has_army or offer.target_type == &"job"
		_check(generated.ok and generated.offers.size() == 3 and has_army == (float(roll) / 4294967296.0 < 0.70), "Army offer policy respects the exact 70% boundary.")
	var pins: Array[MarketOffer] = []
	for index in 3:
		var offer := _offer("pinned-item-%d" % index, &"hero_item", &"item.bone_bell", 130, &"hero", "")
		offer.is_pinned = true
		pins.append(offer)
	var stream := RngStreamState.new()
	stream.initialize(512)
	var pinned := MarketGenerator.generate_offers(run, registry, stream, 200, pins)
	_check(pinned.ok and pinned.offers == pins and pinned.next_offer_serial == 200 and stream.draw_count == 0, "Three locked slots preserve their content instead of expanding the Market to force an army offer.")
	var mixed: Array[MarketOffer] = [pins[0], null, pins[2]]
	var guarantee := ChoiceStream.new()
	guarantee.initialize(513)
	var refreshed := MarketGenerator.generate_offers(run, registry, guarantee, 200, mixed)
	_check(refreshed.ok and refreshed.offers[0] == pins[0] and refreshed.offers[2] == pins[2] and refreshed.offers[1].target_type == &"job", "Army guarantee is applied to free slots without overwriting pins.")
	var old := {"offers": [], "reroll_count": 2, "next_offer_serial": 50}
	for index in 7:
		var offer := _offer("old-slot-%d" % index, &"hero_item", &"item.bone_bell", 130, &"hero", "")
		offer.is_pinned = index in [0, 6]
		old.offers.append(offer.to_dictionary())
	var migrated := MarketState.from_dictionary(old)
	_check(migrated.offers.size() == 3 and migrated.offers[0].offer_id == "old-slot-0" and migrated.offers.any(func(offer: MarketOffer) -> bool: return offer.offer_id == "old-slot-6"), "Older wide Markets compact to three slots while preserving pins.")
	_check(not migrated.free_reroll_used and migrated.reroll_count == 2, "Old saves gain the new free reroll without erasing their paid escalation.")


func _test_free_reroll_ui() -> void:
	var run := DemoRunFactory.create_starting_run(5556)
	run.gold = 0
	var screen := MANAGEMENT_SCENE.instantiate()
	root.add_child(screen)
	screen.setup(run)
	await process_frame
	var button := screen.get_node("%MarketRows").find_child("RerollButton", true, false) as Button
	_check(button != null and button.text.contains("FREE"), "Management clearly labels the available free reroll.")
	screen._on_market_reroll_pressed()
	await process_frame
	button = screen.get_node("%MarketRows").find_child("RerollButton", true, false) as Button
	_check(button != null and button.text.contains("50 G") and run.gold == 0, "Management shows the paid price after the free reroll.")
	screen.free()


func _offer(
	offer_id: String,
	offer_type: StringName,
	content_id: StringName,
	price: int,
	target_type: StringName,
	target_id: String
) -> MarketOffer:
	var offer := MarketOffer.new()
	offer.offer_id = offer_id
	offer.offer_type = offer_type
	offer.content_id = content_id
	offer.price = price
	offer.target_type = target_type
	offer.target_id = target_id
	if offer_type in [&"job_unlock", &"job_capacity", &"job_ability"]:
		offer.allowed_job_ids.append(StringName(target_id))
	return offer


func _job_build(run: RunState, job_id: StringName) -> JobBuildState:
	for build in run.job_builds:
		if build.job_id == job_id:
			return build
	return null


func _find_hero(run: RunState, unique_id: String) -> HeroState:
	for hero in run.heroes:
		if hero.unique_id == unique_id:
			return hero
	return null


func _check(condition: bool, message: String) -> void:
	if condition:
		return
	failures += 1
	push_error(message)
