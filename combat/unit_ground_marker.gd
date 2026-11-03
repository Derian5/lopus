extends Node2D

## Separate ground-plane marker: never paint the selection ring across a body.
## Heroes also stand in a soft, slowly pulsing aura in the colour of their sin, so
## they read apart from the Soldiers around them.
const AURA_PERIOD := 2.4


func _draw_hero_aura(unit: Combatant) -> void:
	var radius := maxf(unit.body_radius + 16.0, 36.0)
	var tint := unit.hero_accent_color()
	var pulse := 0.5 + 0.5 * sin(Time.get_ticks_msec() / 1000.0 * TAU / AURA_PERIOD + float(unit.get_instance_id() % 97))
	draw_set_transform(Vector2.ZERO, 0.0, Vector2(1.0, 0.35))
	for ring in 4:
		var r := radius * (1.0 - ring * 0.18)
		draw_circle(Vector2.ZERO, r, Color(tint, 0.05 + 0.03 * pulse))
	draw_arc(Vector2.ZERO, radius, 0.0, TAU, 64, Color(tint, 0.35 + 0.25 * pulse), 2.0, true)
	draw_arc(Vector2.ZERO, radius + 4.0 + 3.0 * pulse, 0.0, TAU, 64, Color(tint, 0.12 * (1.0 - pulse)), 1.5, true)
	draw_set_transform(Vector2.ZERO)


func _draw() -> void:
	var unit := get_parent() as Combatant
	if unit == null or not unit.is_alive():
		return
	var is_hero := unit.snapshot.unit_kind == CombatUnitSnapshot.UnitKind.HERO
	if is_hero:
		_draw_hero_aura(unit)
	if not unit.selected and not unit.snapshot.is_boss:
		return
	var radius := maxf(unit.body_radius + 12.0, 30.0)
	var tint := Color(1.0, 0.82, 0.38) if unit.selected else Color(unit.snapshot.boss_telegraph_color, 0.7)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2(1.0, 0.35))
	draw_circle(Vector2.ZERO, radius, Color(tint, 0.09))
	draw_arc(Vector2.ZERO, radius, 0.0, TAU, 64, Color(0.03, 0.02, 0.01, 0.9), 5.0, true)
	draw_arc(Vector2.ZERO, radius, 0.0, TAU, 64, tint, 2.0, true)
	if unit.snapshot.is_boss:
		for phase in range(1, unit.boss_phase):
			draw_arc(Vector2.ZERO, radius + phase * 3.0, 0.0, TAU, 64, Color(unit.snapshot.boss_telegraph_color.lightened(0.2), 0.6), 1.5, true)
	if unit.snapshot.is_boss and unit.state == Combatant.State.ATTACK_WINDUP:
		var progress := clampf(1.0 - unit.state_timer / maxf(unit.windup_duration, 0.01), 0.0, 1.0)
		draw_arc(Vector2.ZERO, radius + 6.0, -PI * 0.5, -PI * 0.5 + TAU * progress, 64, unit.snapshot.boss_telegraph_color, 4.0, true)
	draw_set_transform(Vector2.ZERO)
