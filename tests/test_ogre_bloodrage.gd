extends SceneTree
## Synthetic hits and timer steps only; no full battle / Balance Lab simulation.
const SESSION := preload("res://combat/combat_session.tscn")
var failures := 0
var registry: Node
var rage: AbilityDefinition


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	registry = root.get_node("ContentRegistry")
	rage = registry.get_definition(&"ability.ogre_bloodrage") as AbilityDefinition
	var definition := registry.get_definition(&"enemy.raider") as EnemyDefinition
	_check(definition.ability_ids.has(rage.id) and definition.ability_ids.has(&"ability.ogre_skull_crack"), "Brute keeps Skull Crack and gains Bloodrage")
	var text := AbilityText.plain(rage)
	_check(text.contains("30%") and text.contains("50%") and text.contains("4s") and not text.contains("{"), "Tooltip resolves authored size, damage and duration tokens")
	_check(rage.cooldown_seconds == 12 and AbilityText.type_line(rage).contains("ON DAMAGE TAKEN"), "Twelve-second reactive cooldown is visible")
	_test_trigger_and_presentation()
	_test_measured_feet_and_light()
	_test_immunity_and_expiry()
	_test_zero_shield_lethal_and_periodic()
	if failures == 0:
		print("Ogre Bloodrage passed: immediate damage trigger, 4s / 12s timers, +50% damage, 30% feet-anchored growth, red shader glow, immunity/cleanse, expiry, shields/zero/lethal hits and periodic-damage safety.")
	quit(1 if failures else 0)


func _session() -> CombatSession:
	var ally := CombatUnitSnapshot.new()
	ally.runtime_id = "attacker"
	ally.definition_id = &"test.attacker"
	ally.unit_kind = CombatUnitSnapshot.UnitKind.HERO
	ally.team = CombatUnitSnapshot.Team.PLAYER
	ally.stats.max_hp = 10000
	ally.stats.damage = 10
	var enemy := CombatSnapshotBuilder.build_enemy(registry.get_definition(&"enemy.raider"), "brute", "Ogre Brute", registry)
	var session: CombatSession = SESSION.instantiate()
	session.vfx_enabled = false
	session.set_anchors_preset(Control.PRESET_TOP_LEFT)
	session.size = Vector2(1200, 700)
	root.add_child(session)
	session.setup([ally], [enemy], 314159)
	for unit in session.combatants:
		unit.set_simulation_active(false)
		unit.damage_knockback_distance = 0
	return session


func _test_trigger_and_presentation() -> void:
	var session := _session()
	var brute := session.get_combatant_by_runtime_id("brute")
	var attacker := session.get_combatant_by_runtime_id("attacker")
	brute._update_unit_sprite()
	var old_scale := brute.unit_sprite.scale
	var feet := brute.feet_position()
	var radius := brute.body_radius
	var damage := brute.get_effective_stat(&"damage")
	_check(not brute._try_activate_ability(rage, false) and not brute.has_effect_immunity(), "AI cannot cast before damage")
	brute.target = attacker
	brute._start_attack()
	_check(brute.attack_committed, "Attack committed before reactive proc")
	brute.take_damage(10, attacker)
	_check(brute.has_effect_immunity() and brute.attack_committed, "Proc is immediate and does not cancel a committed attack")
	_check(is_equal_approx(brute.get_effective_stat(&"damage"), damage * 1.5), "Exactly +50% current damage")
	_check(brute.snapshot.stats.damage == damage and brute.ability_cooldowns[rage.id] == 12, "Snapshot unchanged; cooldown starts on the triggering hit")
	# Return presentation to the same neutral pose for an exact size comparison.
	brute.attack_committed = false
	brute.attack_motion_lock_remaining = 0
	brute.state = Combatant.State.ACQUIRE_TARGET
	brute._update_unit_sprite()
	_check(brute.unit_sprite.scale.is_equal_approx(old_scale * 1.3), "Drawn body is exactly 30% larger")
	_check(brute.feet_position().is_equal_approx(feet) and brute.body_radius == radius, "Feet and gameplay collision stay fixed")
	var material := brute.unit_sprite.material as ShaderMaterial
	var glow: Color = material.get_shader_parameter("status_glow")
	_check(glow.r > 0.9 and glow.g < 0.1 and glow.a > 0.0, "Red glow is passed to the sprite shader")
	brute.take_damage(10, attacker)
	_check(brute.statuses.size() == 1 and brute.ability_cooldowns[rage.id] == 12, "Repeated hits neither stack nor refresh the buff")
	brute._update_runtime(4.0)
	brute._update_unit_sprite()
	_check(not brute.has_effect_immunity() and brute.unit_sprite.scale.is_equal_approx(old_scale) and is_equal_approx(brute.get_effective_stat(&"damage"), damage), "All temporary bonuses end after four seconds")
	brute.take_damage(10, attacker)
	_check(not brute.has_effect_immunity(), "Still cooling down after buff ends")
	brute._update_runtime(7.9)
	brute.take_damage(10, attacker)
	_check(not brute.has_effect_immunity(), "Cannot trigger before twelve seconds")
	brute._update_runtime(0.11)
	brute.take_damage(10, attacker)
	_check(brute.has_effect_immunity(), "Next hit triggers after cooldown, without AI ticks")
	session.free()


func _test_measured_feet_and_light() -> void:
	var session := _session()
	var brute := session.get_combatant_by_runtime_id("brute")
	var attacker := session.get_combatant_by_runtime_id("attacker")
	# Enable only the attached presentation, without scenery or a battle run.
	session.vfx_enabled = true
	brute._setup_ground_shadow()
	brute._update_unit_sprite()
	var feet := brute.feet_position()
	var bar := brute.presentation_bar_offset()
	brute.take_damage(10, attacker)
	brute._update_unit_sprite()
	brute.status_vfx._process(0.1)
	_check(brute.feet_position().is_equal_approx(feet) and brute.presentation_bar_offset() > bar, "Measured feet stay planted and overhead bar moves above the grown body")
	_check(is_instance_valid(brute.status_vfx.status_glow_light) and brute.status_vfx.status_glow_light.color.r > 0.9, "Buff creates a red ground light")
	brute._update_runtime(4)
	brute._update_unit_sprite()
	brute.status_vfx._process(0.1)
	_check(brute.status_vfx.status_glow_light == null and is_equal_approx(brute.presentation_bar_offset(), bar), "Expiry removes glow light and restores bar position")
	session.free()


func _test_immunity_and_expiry() -> void:
	var session := _session()
	var brute := session.get_combatant_by_runtime_id("brute")
	var attacker := session.get_combatant_by_runtime_id("attacker")
	var stun := registry.get_definition(&"status.stun") as StatusDefinition
	brute.apply_status(stun, attacker, &"test.stun")
	_check(brute.is_stunned(), "Stun exists before proc")
	brute.take_damage(10, attacker)
	_check(not brute.is_stunned(), "Activation removes existing negative status")
	brute.apply_status(stun, attacker, &"test.stun")
	brute.set_forced_basic_target(attacker, 3, &"test.taunt")
	brute.items.start_charm(CombatUnitSnapshot.Team.PLAYER, 3, &"test.charm")
	var position_before := brute.position
	session.apply_lust_basic_knockback(attacker, brute, 80, 1, &"test.knockback", &"test.knockback")
	_check(not brute.is_stunned() and brute.forced_basic_target_remaining == 0 and brute.items.charm_remaining == 0 and brute.position == position_before, "Blocks stun, taunt, charm and displacement")
	_check(brute.damage_knockback_for(100) == 0, "Blocks ordinary hit knockback")
	var hp := brute.current_hp
	brute.take_damage(10, attacker)
	_check(brute.current_hp < hp, "Effect immunity is not damage invulnerability")
	brute._update_runtime(4)
	brute.apply_status(stun, attacker, &"test.stun")
	_check(brute.is_stunned(), "Negative effects work again after expiry")
	session.free()


func _test_zero_shield_lethal_and_periodic() -> void:
	var session := _session()
	var brute := session.get_combatant_by_runtime_id("brute")
	var attacker := session.get_combatant_by_runtime_id("attacker")
	brute.take_damage(0, attacker)
	_check(not brute.has_effect_immunity(), "Zero damage cannot trigger")
	brute.add_shield(1000, 10, brute, &"test.shield", &"test.shield")
	brute.take_damage(10, attacker)
	_check(not brute.has_effect_immunity(), "Fully absorbed damage cannot trigger")
	brute.shields.clear()
	var poison := StatusDefinition.new()
	poison.id = &"test.poison"
	poison.default_duration = 10
	poison.periodic_interval = 1
	poison.polarity = StatusDefinition.Polarity.NEGATIVE
	poison.max_stacks = 3
	poison.stack_policy = StatusDefinition.StackPolicy.ADD_STACKS
	var tick := DamageEffect.new()
	tick.amount = 10
	poison.periodic_effects.append(tick)
	brute.apply_status(poison, attacker, rage.id)
	brute.apply_status(poison, attacker, rage.id)
	brute.apply_status(poison, attacker, rage.id)
	var hp_before_tick := brute.current_hp
	var expected_tick := CombatRules.calculate_damage(10, brute.get_effective_stat(&"armor"))
	brute._update_runtime(1)
	_check(brute.has_effect_immunity() and not brute.has_status(poison.id), "Periodic damage can trigger a cleanse safely during status iteration")
	_check(is_equal_approx(hp_before_tick - brute.current_hp, expected_tick), "Cleanse stops the remaining simultaneous negative damage stacks")
	session.free()
	session = _session()
	brute = session.get_combatant_by_runtime_id("brute")
	attacker = session.get_combatant_by_runtime_id("attacker")
	brute.take_damage(1000000, attacker)
	_check(not brute.is_alive() and not brute.ability_cooldowns.has(rage.id) and brute.status_glow_color().a == 0, "Lethal damage does not trigger or leave corpse glow")
	session.free()


func _check(condition: bool, message: String) -> void:
	if not condition:
		failures += 1
		push_error(message)
