extends SceneTree
const MANAGEMENT := preload("res://ui/management/management.tscn")
const ITEM := &"item.bone_bell"
var registry: Node
var failures := 0
var serial := 0


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	create_timer(30, true, false, true).timeout.connect(func(): push_error("Item binding test watchdog expired"); quit(1))
	registry = root.get_node("ContentRegistry")
	root.size = Vector2i(1920, 1080)
	var run := DemoRunFactory.create_starting_run(202611041)
	var bought := _buy(run, 0)
	_check(not bought.is_empty(), "Market purchase creates an actual equipped item instance")
	_check(_move(run, bought, 1).ok and _move(run, bought, 2).ok, "A new item can move through several Heroes before battle")
	var pre_battle := run.to_dictionary()
	var saver := SaveManager.new("user://test_item_transfer_round/%d" % Time.get_ticks_usec())
	_check(saver.save_run(run, registry).ok, "Pre-battle transfer window saves")
	var loaded := saver.load_run(registry)
	_check(loaded.ok, "Pre-battle transfer window loads")
	if not loaded.ok: quit(1); return
	run = loaded.run_state
	_check(_move(run, bought, 0).ok and _move(run, bought, 2).ok, "Save/load before battle does not prematurely bind new gear")
	var spare := run.inventory.create_item(ITEM)
	_check(_resolve_battle(run), "Actual result application advances the round and locks existing items")
	_check(run.inventory.get_item(bought).transfer_locked and run.inventory.get_item(bought).bound_hero_id == run.heroes[2].unique_id, "Item binds to its final pre-battle owner")
	var before := run.to_dictionary()
	var blocked := _move(run, bought, 0)
	_check(not blocked.ok and blocked.error.contains("bound") and blocked.error.contains("before battle") and run.to_dictionary() == before, "Post-battle transfer is rejected atomically with an explanatory message")
	_check(saver.save_run(run, registry).ok, "Post-battle binding saves")
	loaded = saver.load_run(registry)
	_check(loaded.ok and not _move(loaded.run_state, bought, 1).ok, "Reloading cannot reopen a closed transfer window")
	_test_spare_bypass(run, bought)
	_test_swap_and_sale(run, bought)
	var fresh := _buy(run, 0)
	_check(not fresh.is_empty() and _move(run, fresh, 1).ok, "A purchase in the next round has its own fresh transfer window")
	_check(not _move(run, bought, 0).ok, "New purchase does not unlock an older item")
	_check(EquipmentService.equip_or_swap(run, &"hero", 0, run.heroes[0].item_ids.size(), spare, registry).ok, "Old spare item can receive its first owner")
	_check(run.inventory.get_item(spare).bound_hero_id == run.heroes[0].unique_id, "Old spare binds immediately instead of granting a new round of transfers")
	_check(not _move(run, spare, 1).ok, "Spare storage cannot extend the transfer window")
	_test_legacy(pre_battle, run)
	_test_ui(run, bought)
	_test_invalid_binding(run, bought, saver)
	saver.delete_save()
	if failures == 0: print("Item transfer round passed: real purchases, free pre-battle transfers, result-driven binding, save/load, legacy migration, swaps, spare bypass rejection, selling and actual UI feedback.")
	quit(1 if failures else 0)


func _buy(run: RunState, hero_index: int) -> StringName:
	serial += 1
	var offer := MarketOffer.new()
	offer.offer_id = "transfer-purchase-%d" % serial
	offer.offer_type = &"hero_item"
	offer.content_id = ITEM
	offer.target_type = &"hero"
	offer.price = 1
	run.market.offers.assign([offer])
	var result := ArmyBuildService.perform_drop(run, {"source": &"market", "offer_id": offer.offer_id},
		{"target": &"equipment", "owner_kind": &"hero", "owner_index": hero_index, "slot_index": -1}, registry)
	return run.heroes[hero_index].item_ids[-1] if result.ok else &""


func _owner(run: RunState, instance_id: StringName) -> int:
	for index in run.heroes.size():
		if run.heroes[index].item_ids.has(instance_id): return index
	return -1


func _source(run: RunState, instance_id: StringName) -> Dictionary:
	var owner := _owner(run, instance_id)
	return {"source": &"equipped_item", "owner_kind": &"hero", "owner_index": owner,
		"slot_index": run.heroes[owner].item_ids.find(instance_id), "instance_id": instance_id}


func _move(run: RunState, instance_id: StringName, hero_index: int, slot := -1) -> Dictionary:
	return ArmyBuildService.perform_drop(run, _source(run, instance_id),
		{"target": &"equipment", "owner_kind": &"hero", "owner_index": hero_index, "slot_index": slot}, registry)


func _resolve_battle(run: RunState) -> bool:
	var statistics := CombatStatistics.new()
	for snapshot in CombatSnapshotBuilder.build_player_army(run, registry): statistics.register_unit(snapshot)
	statistics.consume(CombatEvent.new(1, CombatEvent.BATTLE_FINISHED, "player", "", &"", &"", 1))
	var result := CombatResult.from_statistics("item-transfer-battle", statistics, registry.get_definition(run.selected_encounter_id), false, registry.get_definition(&"progression.demo"))
	run.run_phase = &"combat"
	var applied := CombatResultApplicator.apply(result, run, registry)
	run.run_phase = &"management"
	return applied and RunCycleService.prepare_next_choice(run, registry).ok


func _test_spare_bypass(run: RunState, instance_id: StringName) -> void:
	var copy := RunState.from_dictionary(run.to_dictionary())
	var owner := _owner(copy, instance_id)
	var stored := ArmyBuildService.perform_drop(copy, _source(copy, instance_id), {"target": &"inventory"}, registry)
	_check(stored.ok, "Bound gear can be unequipped without losing its identity")
	var before := copy.to_dictionary()
	var transfer := ArmyBuildService.perform_drop(copy, {"source": &"inventory_item", "instance_id": instance_id},
		{"target": &"equipment", "owner_kind": &"hero", "owner_index": 0, "slot_index": -1}, registry)
	_check(not transfer.ok and copy.to_dictionary() == before, "Unequipping does not bypass the transfer restriction")
	_check(not EquipmentService.equip_or_swap(copy, &"hero", 0, 0, instance_id, registry).ok, "Direct equipment API also enforces binding")
	_check(EquipmentService.equip_or_swap(copy, &"hero", owner, 0, instance_id, registry).ok, "Original owner can re-equip their bound item")


func _test_swap_and_sale(run: RunState, bound: StringName) -> void:
	var copy := RunState.from_dictionary(run.to_dictionary())
	var fresh := _buy(copy, 0)
	var before := copy.to_dictionary()
	var swap := _move(copy, fresh, 2, copy.heroes[2].item_ids.find(bound))
	_check(not swap.ok and copy.to_dictionary() == before, "Swapping a new item with another Hero's bound item fails atomically")
	while copy.heroes[0].item_ids.size() < HeroState.MAX_ITEM_SLOTS:
		var filler := copy.inventory.create_item(ITEM)
		EquipmentService.equip_or_swap(copy, &"hero", 0, copy.heroes[0].item_ids.size(), filler, registry)
	var full_target := _move(copy, bound, 0)
	_check(not full_target.ok and full_target.error.contains("bound"), "Dropping onto a full Hero still explains binding instead of suggesting that freeing a slot would allow transfer")
	var same_owner := _buy(copy, 2)
	_check(_move(copy, bound, 2, copy.heroes[2].item_ids.find(same_owner)).ok, "Bound items can be rearranged within the same Hero")
	var gold := copy.gold
	var sold := ArmyBuildService.perform_drop(copy, _source(copy, bound), {"target": &"sell"}, registry)
	_check(sold.ok and not copy.inventory.has_instance(bound) and copy.gold == gold + registry.get_definition(ITEM).sell_price, "Binding does not prevent a normal sale")


func _test_legacy(pre_battle: Dictionary, after_battle: RunState) -> void:
	var old := pre_battle.duplicate(true)
	for item in old.inventory.items:
		item.erase("transfer_locked")
		item.erase("bound_hero_id")
	var initial := RunState.from_dictionary(old)
	var instance_id: StringName = initial.heroes[2].item_ids[0]
	_check(_move(initial, instance_id, 1).ok, "Legacy pre-first-battle save preserves its preparation window")
	old = after_battle.to_dictionary()
	for item in old.inventory.items:
		item.erase("transfer_locked")
		item.erase("bound_hero_id")
	var migrated := RunState.from_dictionary(old)
	for hero in migrated.heroes:
		for id in hero.item_ids:
			_check(migrated.inventory.get_item(id).transfer_locked and migrated.inventory.get_item(id).bound_hero_id == hero.unique_id, "Legacy used equipment is bound to its existing Hero")


func _test_ui(run: RunState, instance_id: StringName) -> void:
	run = RunState.from_dictionary(run.to_dictionary())
	run.pending_event.clear()
	var screen = MANAGEMENT.instantiate()
	root.add_child(screen)
	screen.setup(run)
	var before := run.to_dictionary()
	var recipient := screen.get_node("%Roster").get_node("HeroCard0")
	var target_slot := recipient.find_child("ItemSlots", true, false).get_child(0) as ManagementDropSlot
	_check(target_slot._can_drop_data(Vector2.ZERO, _source(run, instance_id)), "A blocked transfer reaches the UI handler instead of silently rejecting the drag")
	target_slot._drop_data(Vector2.ZERO, _source(run, instance_id))
	var feedback := screen.get_node("%FeedbackLabel") as Label
	_check(feedback.text.contains("bound") and feedback.text.contains("before battle") and run.to_dictionary() == before, "Actual drag-and-drop UI explains rejected transfers without changing the build")
	var card := screen.get_node("%Roster").get_node("HeroCard2")
	var slot := card.find_child("ItemSlots", true, false).get_child(0) as ContentButton
	_check(slot._content_tooltip_text().contains("bound"), "Equipped item tooltip explains its transfer state")
	screen.free()


func _test_invalid_binding(run: RunState, instance_id: StringName, saver: SaveManager) -> void:
	var copy := RunState.from_dictionary(run.to_dictionary())
	copy.inventory.get_item(instance_id).bound_hero_id = "missing-hero"
	_check(not saver.save_run(copy, registry).ok, "Save validation rejects an unknown bound owner")
	var bad := run.to_dictionary()
	bad.inventory.items[0].transfer_locked = "yes"
	_check(not saver._validate_shape(bad).is_empty(), "Wrong metadata types are rejected before save normalization")


func _check(condition: bool, message: String) -> void:
	if not condition:
		failures += 1
		push_error(message)
