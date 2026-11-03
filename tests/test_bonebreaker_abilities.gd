extends SceneTree

const SESSION := preload("res://combat/combat_session.tscn")
var failures := 0
var registry: Node
var crush: AbilityDefinition
var reflection: AbilityDefinition


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	registry = root.get_node("ContentRegistry")
	crush = registry.get_definition(&"ability.ogre_bone_crush") as AbilityDefinition
	reflection = registry.get_definition(&"ability.ogre_bone_retribution") as AbilityDefinition
	_test_content()
	_test_replacement()
	_test_reflection()
	if failures == 0:
		print("Bonebreaker abilities passed: Berserker leap ownership, committed 150% target-centred replacement, four-second cooldown, current damage scaling, all-damage reflection, shields/armor/overkill and non-recursive legacy reflection.")
	quit(1 if failures else 0)


func _test_content() -> void:
	var bone := registry.get_definition(&"enemy.ogre_bonebreaker") as EnemyDefinition
	var troll := registry.get_definition(&"enemy.troll_berserker") as EnemyDefinition
	_check(bone.ability_ids.size() == 2 and not bone.ability_ids.has(&"ability.ogre_bone_leap"), "Bonebreaker has its two new abilities instead of Leap")
	_check(troll.ability_ids.has(&"ability.ogre_bone_leap") and troll.ability_ids.has(&"ability.troll_blood") and troll.ability_ids.has(&"ability.troll_berserk"), "Berserker inherits Leap and retains its other skills")
	_check(crush.activation_mode == AbilityDefinition.ActivationMode.REPLACE_BASIC_ATTACK and crush.cooldown_seconds == 4, "Crush is a four-second basic attack replacement")
	_check(AbilityText.plain(crush).contains("150%") and AbilityText.plain(reflection).contains("30%"), "Descriptions render their numbers from effect data")


func _snapshot(id: String, enemy := false) -> CombatUnitSnapshot:
	var unit := CombatUnitSnapshot.new()
	unit.runtime_id = id
	unit.definition_id = &"test.bonebreaker"
	unit.display_name = id
	unit.team = CombatUnitSnapshot.Team.ENEMY if enemy else CombatUnitSnapshot.Team.PLAYER
	# Heroes avoid mid-battle Soldier rank-ups changing HP during isolated damage checks.
	unit.unit_kind = CombatUnitSnapshot.UnitKind.ENEMY if enemy else CombatUnitSnapshot.UnitKind.HERO
	unit.stats.max_hp = 1000
	unit.stats.damage = 40
	unit.stats.attack_range = 100
	unit.stats.attack_speed = 1
	unit.stats.movement_speed = 0
	return unit


func _session(abilities: Array[AbilityDefinition]) -> CombatSession:
	var ogre := _snapshot("ogre", true)
	ogre.abilities = abilities
	var session: CombatSession = SESSION.instantiate()
	session.vfx_enabled = false
	session.set_anchors_preset(Control.PRESET_TOP_LEFT)
	session.size = Vector2(1200, 700)
	root.add_child(session)
	session.setup([_snapshot("target"), _snapshot("nearby"), _snapshot("outside")], [ogre], 514201)
	for unit in session.combatants:
		unit.set_simulation_active(false)
		unit.damage_knockback_distance = 0
	return session


func _test_replacement() -> void:
	var session := _session([crush])
	var ogre := session.get_combatant_by_runtime_id("ogre")
	var target := session.get_combatant_by_runtime_id("target")
	var nearby := session.get_combatant_by_runtime_id("nearby")
	var outside := session.get_combatant_by_runtime_id("outside")
	ogre.position = Vector2(350, 330)
	target.position = Vector2(420, 330)
	nearby.position = Vector2(470, 330)
	outside.position = Vector2(600, 330)
	ogre.target = target
	ogre._start_attack()
	_check(ogre.attack_committed and ogre.committed_attack_ability == crush, "Ready Crush commits through the basic attack cycle")
	# Target motion cannot cancel the swing; the area follows its target, not the caster.
	target.position = Vector2(750, 330)
	nearby.position = Vector2(800, 330)
	outside.position = Vector2(420, 330)
	ogre.snapshot.stats.damage = 80
	ogre._update_attack_windup(1)
	_check(target.current_hp == 880 and nearby.current_hp == 880, "Primary and nearby targets take exactly 150% of current damage, without an extra basic hit")
	_check(outside.current_hp == 1000 and ogre.current_hp == 1000, "Area is centred at the target and excludes units outside it and the caster's team")
	_check(float(ogre.ability_cooldowns.get(crush.id, 0)) == 4, "Cooldown starts when the replacement hits")
	_check(ogre._ready_basic_replacement() == null, "Crush does not replace attacks while cooling down")
	ogre._update_runtime(3.9)
	_check(ogre._ready_basic_replacement() == null, "Crush is not ready before four seconds")
	ogre._update_runtime(0.11)
	_check(ogre._ready_basic_replacement() == crush, "Crush becomes ready after four seconds")
	var uses := session.events.filter(func(event: CombatEvent) -> bool: return event.event_type == CombatEvent.ABILITY_USED and event.ability_id == crush.id)
	_check(uses.size() == 1, "One committed attack records one ability use")
	session.free()


func _test_reflection() -> void:
	var session := _session([reflection])
	var ogre := session.get_combatant_by_runtime_id("ogre")
	var attacker := session.get_combatant_by_runtime_id("target")
	ogre.take_damage(100, attacker)
	_check(ogre.current_hp == 900 and attacker.current_hp == 970, "Basic attacks return 30% of HP damage")
	ogre.take_damage(100, attacker, &"ability.test", &"effect.test")
	_check(ogre.current_hp == 800 and attacker.current_hp == 940, "Ability damage also returns 30%")
	ogre.shields.append({"amount": 100.0, "remaining": 10.0, "ability_id": &"test.shield", "effect_id": &"test.shield"})
	ogre.take_damage(100, attacker)
	_check(ogre.current_hp == 800 and attacker.current_hp == 940, "Fully absorbed hits return no damage")
	ogre.snapshot.stats.armor = 100
	ogre.take_damage(100, attacker)
	_check(ogre.current_hp == 750 and attacker.current_hp == 925, "Reflection uses damage remaining after armor")
	ogre.snapshot.stats.armor = 0
	attacker.set_attack_reflection(30, reflection.id, &"effect.test_reflect", true)
	ogre.take_damage(100, attacker)
	_check(is_equal_approx(ogre.current_hp, 650) and is_equal_approx(attacker.current_hp, 895), "Two all-damage reflectors cannot bounce damage recursively (ogre %.5f, attacker %.5f)" % [ogre.current_hp, attacker.current_hp])
	attacker.set_attack_reflection(30, &"ability.legacy_reflect", &"effect.legacy_reflect")
	var hp := ogre.current_hp
	attacker.take_damage(100, ogre, &"ability.test", &"effect.test")
	_check(ogre.current_hp == hp, "Existing basic-attack-only reflection does not start reflecting abilities")
	attacker.take_damage(100, ogre)
	_check(ogre.current_hp == hp - 30, "Existing basic-attack-only reflection still reflects basic attacks once")
	ogre.current_hp = 10
	var attacker_hp := attacker.current_hp
	ogre.take_damage(100, attacker)
	_check(is_equal_approx(attacker.current_hp, attacker_hp - 3) and not ogre.is_alive(), "A lethal overkill returns 30%% of actual remaining HP lost (before %.5f, after %.5f, ogre alive %s)" % [attacker_hp, attacker.current_hp, ogre.is_alive()])
	session.free()


func _check(condition: bool, message: String) -> void:
	if not condition:
		failures += 1
		push_error(message)
