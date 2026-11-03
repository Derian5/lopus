class_name JobItemEffect
extends AbilityEffect
## Data-driven shared Job equipment; all mutable counters belong to Combatant.
@export var mechanic: StringName
@export var parameters: Dictionary = {}


func apply(source, target, ability: AbilityDefinition) -> void:
	if not is_instance_valid(source):
		return
	if ability.kind == AbilityDefinition.AbilityKind.PASSIVE:
		source.job_items.register(self, ability)
	else:
		source.job_items.activate(self, ability)


func can_apply(source, _target, ability: AbilityDefinition) -> bool:
	return is_instance_valid(source) and source.job_items.can_activate(self, ability)
