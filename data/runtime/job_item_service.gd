extends RefCounted
## Shared Job equipment: one purchase, two slots, all current/future Soldiers.
const ANALYTICS := preload("res://data/runtime/run_analytics.gd")


static func build(run: RunState, job_id: StringName) -> JobBuildState:
	for entry in run.job_builds:
		if entry.job_id == job_id:
			return entry
	return null


static func can_buy(run: RunState, item: ItemDefinition, job_id: StringName) -> Dictionary:
	if item == null or not item.is_compatible_with_job(job_id):
		return _failure("This equipment belongs to another Job.")
	if not run.unlocked_job_ids.has(job_id):
		return _failure("Unlock that Job first.")
	var current := build(run, job_id)
	if current != null and current.item_ids.has(item.id):
		return _failure("This Job already owns that item.")
	if current != null and current.item_ids.size() >= JobBuildState.MAX_ITEM_SLOTS:
		return _failure("Both shared Job item slots are full. Sell one first.")
	return {"ok": true, "error": ""}


static func move(run: RunState, source: Dictionary, target: Dictionary) -> Dictionary:
	var id := StringName(source.get("job_id", ""))
	if id != StringName(target.get("job_id", "")):
		return _failure("Job equipment cannot be moved to a different profession.")
	var current := build(run, id)
	var index := int(source.get("slot_index", -1))
	if current == null or index < 0 or index >= current.item_ids.size() or current.item_ids[index] != StringName(source.get("item_id", "")):
		return _failure("That shared equipment slot is no longer available.")
	var destination := int(target.get("slot_index", -1))
	if destination < -1 or destination >= JobBuildState.MAX_ITEM_SLOTS:
		return _failure("Invalid shared Job equipment slot.")
	if destination >= 0 and destination < current.item_ids.size() and destination != index:
		var other: StringName = current.item_ids[destination]
		current.item_ids[destination] = current.item_ids[index]
		current.item_ids[index] = other
	return {"ok": true, "error": "", "action": &"job_equipment_changed"}


static func sell(run: RunState, source: Dictionary, registry: Node) -> Dictionary:
	var current := build(run, StringName(source.get("job_id", "")))
	var index := int(source.get("slot_index", -1))
	if current == null or index < 0 or index >= current.item_ids.size() or current.item_ids[index] != StringName(source.get("item_id", "")):
		return _failure("That shared equipment slot is no longer available.")
	var item := registry.get_definition(current.item_ids[index], false) as ItemDefinition
	if item == null or item.sell_price <= 0:
		return _failure("This item cannot be sold.")
	current.item_ids.remove_at(index)
	run.gold += item.sell_price
	ANALYTICS.income(run, "sales", item.sell_price)
	return {"ok": true, "error": "", "action": &"market_sale", "gold": item.sell_price}


static func _failure(message: String) -> Dictionary:
	return {"ok": false, "error": message}
