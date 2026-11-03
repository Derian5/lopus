class_name GroundSlamEffect
extends AbilityEffect


@export_range(0.0, 100.0, 0.1, "or_greater") var damage_multiplier := 1.0
@export_range(0.0, 10000.0, 1.0, "or_greater") var radius := 150.0
## Replacement attacks resolve at their committed target instead of arming a buff.
@export var immediate_impact := false


func apply(source, target, ability: AbilityDefinition) -> void:
	if is_instance_valid(target):
		if immediate_impact and is_instance_valid(source):
			source.session.apply_ground_slam(source, target.position, source.get_effective_stat(&"damage") * damage_multiplier, radius, ability.id, effect_id)
		elif not immediate_impact:
			target.prepare_ground_slam(damage_multiplier, radius, ability.id, effect_id)
