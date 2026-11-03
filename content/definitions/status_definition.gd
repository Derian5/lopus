class_name StatusDefinition
extends ContentDefinition


enum StackPolicy {
	REFRESH_DURATION,
	ADD_STACKS,
}

enum Polarity {
	NEUTRAL,
	POSITIVE,
	NEGATIVE,
}

@export_range(0.0, 3600.0, 0.1, "or_greater") var default_duration := 0.0
## 0 = unlimited. Existing content keeps its authored positive cap.
@export_range(0, 1000, 1, "or_greater") var max_stacks := 1
## Each application expires independently and retains its own damage source.
@export var independent_stack_durations := false
@export var stack_policy := StackPolicy.REFRESH_DURATION
@export_range(0.0, 3600.0, 0.1, "or_greater") var periodic_interval := 0.0
@export var periodic_effects: Array[AbilityEffect] = []
@export var stat_modifiers: Array[StatModifier] = []
@export var prevents_actions := false
@export var prevents_movement := false
@export var breaks_on_hp_damage := false
@export var grants_negative_status_immunity := false
## Negative statuses plus direct hostile control (taunt, charm and displacement).
@export var grants_effect_immunity := false
## Presentation only: scale the drawn body around its feet, never collision/reach.
@export_range(0.1, 5.0, 0.01) var visual_scale_multiplier := 1.0
@export var visual_glow_color := Color(0, 0, 0, 0)
## The unit flees from the status source and cannot attack or cast.
@export var causes_fear := false
## The unit takes no damage from any source.
@export var grants_invulnerability := false
@export var polarity := Polarity.NEUTRAL
## Persistent visual profile (e.g. fire), independent of damage and stacking.
@export var presentation_style: StringName
