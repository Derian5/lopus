class_name StatusInstance
extends RefCounted


var definition: StatusDefinition
var remaining_duration := 0.0
var stacks := 1
var source_id := ""
var source_ability_id: StringName
var periodic_timer := 0.0
var source
var infinite_duration := false
var independent_stacks: Array[Dictionary] = []


func setup(status_definition: StatusDefinition, source_combatant, ability_id: StringName) -> void:
	definition = status_definition
	infinite_duration = definition.default_duration <= 0.0
	remaining_duration = definition.default_duration if not infinite_duration else -1.0
	source = source_combatant
	source_id = source.snapshot.runtime_id if is_instance_valid(source) else ""
	source_ability_id = ability_id
	periodic_timer = definition.periodic_interval
	if definition.independent_stack_durations:
		_add_independent_stack(source_combatant, ability_id)


func refresh(source_combatant, ability_id: StringName) -> void:
	if definition.independent_stack_durations:
		_add_independent_stack(source_combatant, ability_id)
		return
	infinite_duration = definition.default_duration <= 0.0
	remaining_duration = definition.default_duration if not infinite_duration else -1.0
	source = source_combatant
	source_id = source.snapshot.runtime_id if is_instance_valid(source) else ""
	source_ability_id = ability_id
	if definition.stack_policy == StatusDefinition.StackPolicy.ADD_STACKS:
		stacks = stacks + 1 if definition.max_stacks == 0 else mini(stacks + 1, definition.max_stacks)


func update(delta: float, target) -> bool:
	if definition.independent_stack_durations:
		return _update_independent(delta, target)
	var active_delta := delta if infinite_duration else minf(delta, remaining_duration)
	if not infinite_duration:
		remaining_duration -= delta
	if definition.periodic_interval > 0.0:
		periodic_timer -= active_delta
		while periodic_timer <= 0.000001:
			periodic_timer += definition.periodic_interval
			var ability: AbilityDefinition = target.session.get_ability_definition(source_ability_id)
			if ability != null:
				for _stack_index in stacks:
					for effect in definition.periodic_effects:
						if definition.polarity == StatusDefinition.Polarity.NEGATIVE and target.has_effect_immunity():
							break
						effect.apply(source, target, ability)
	return not infinite_duration and remaining_duration <= 0.0


func _add_independent_stack(actor, ability_id: StringName) -> void:
	if definition.max_stacks > 0 and independent_stacks.size() >= definition.max_stacks:
		independent_stacks.pop_front()
	independent_stacks.append({"source": actor, "ability_id": ability_id, "remaining": definition.default_duration, "timer": definition.periodic_interval})
	source = actor
	source_id = actor.snapshot.runtime_id if is_instance_valid(actor) else ""
	source_ability_id = ability_id
	infinite_duration = definition.default_duration <= 0
	remaining_duration = definition.default_duration if not infinite_duration else -1.0
	stacks = independent_stacks.size()


func _update_independent(delta: float, target) -> bool:
	remaining_duration = -1.0 if infinite_duration else 0.0
	for index in range(independent_stacks.size() - 1, -1, -1):
		var entry: Dictionary = independent_stacks[index]
		var active_delta := delta if infinite_duration else minf(delta, float(entry.remaining))
		if definition.periodic_interval > 0:
			entry.timer = float(entry.timer) - active_delta
			while float(entry.timer) <= 0.000001:
				entry.timer = float(entry.timer) + definition.periodic_interval
				var ability: AbilityDefinition = target.session.get_ability_definition(StringName(entry.ability_id))
				if ability != null:
					for effect in definition.periodic_effects:
						if definition.polarity == StatusDefinition.Polarity.NEGATIVE and target.has_effect_immunity():
							break
						effect.apply(entry.source, target, ability)
		if not infinite_duration:
			entry.remaining = float(entry.remaining) - delta
			if float(entry.remaining) <= 0.000001:
				independent_stacks.remove_at(index)
			else:
				remaining_duration = maxf(remaining_duration, float(entry.remaining))
	stacks = independent_stacks.size()
	return stacks == 0
