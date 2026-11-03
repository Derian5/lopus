extends SceneTree
## Synthetic reproductions of BUG_AUDIT.md; no full battle or Balance Lab run.
const SESSION := preload("res://combat/combat_session.tscn")
const COMBAT := preload("res://combat/combat.tscn")
const PROJECTILE := preload("res://combat/projectile.tscn")
const INSPECTOR := preload("res://ui/combat/selected_unit_panel.tscn")
const OUTCOME := preload("res://ui/run_outcome/run_outcome.tscn")
const MENU := preload("res://ui/main_menu/main_menu.tscn")
var registry: Node
var failures := 0


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	create_timer(30, true, false, true).timeout.connect(func() -> void: push_error("Audit regression watchdog expired"); quit(1))
	registry = root.get_node("ContentRegistry")
	root.size = Vector2i(1920, 1080)
	_test_knockback()
	_test_aura_immunity()
	_test_projectile_target_loss()
	_test_summon_kill_totals()
	_test_save_recovery()
	_test_cooldown_indicator()
	_test_outcome_text()
	_test_range_text()
	await _test_pause_and_hitstop()
	if failures == 0:
		print("Audit regressions passed: pause/hit-stop generations, aura immunity, all knockbacks, frozen lost shots, summon kills, backup recovery, CDR indicators, route-driven outcome and labelled ability ranges.")
	quit(1 if failures else 0)


func _snapshot(id: String, enemy := false) -> CombatUnitSnapshot:
	var unit := CombatUnitSnapshot.new()
	unit.runtime_id = id
	unit.definition_id = &"test.audit"
	unit.display_name = id
	unit.unit_kind = CombatUnitSnapshot.UnitKind.HERO
	unit.team = CombatUnitSnapshot.Team.ENEMY if enemy else CombatUnitSnapshot.Team.PLAYER
	unit.stats.max_hp = 1000
	unit.stats.damage = 10
	unit.stats.attack_speed = 1
	unit.stats.movement_speed = 100
	return unit


func _session(players: Array[CombatUnitSnapshot], enemies: Array[CombatUnitSnapshot]) -> CombatSession:
	var session: CombatSession = SESSION.instantiate()
	session.vfx_enabled = false
	session.set_anchors_preset(Control.PRESET_TOP_LEFT)
	session.size = Vector2(1200, 700)
	root.add_child(session)
	session.setup(players, enemies, 441198)
	for unit in session.combatants:
		unit.set_simulation_active(false)
		unit.damage_knockback_distance = 0
	return session


func _test_knockback() -> void:
	var equipped := _snapshot("greaves")
	equipped.abilities.append(registry.get_definition(&"ability.item_job_shieldbearer_rooted_greaves"))
	var session := _session([equipped, _snapshot("primary")], [_snapshot("enemy", true)])
	var wearer := session.get_combatant_by_runtime_id("greaves")
	var primary := session.get_combatant_by_runtime_id("primary")
	var enemy := session.get_combatant_by_runtime_id("enemy")
	wearer.position = Vector2(500, 400)
	primary.position = Vector2(700, 400)
	enemy.position = Vector2(450, 400)
	var before := wearer.position
	session.apply_lust_basic_knockback(enemy, wearer, 80, 1, &"test.knockback", &"test.knockback")
	_check(is_equal_approx(wearer.position.distance_to(before), 16) and wearer.is_stunned(), "Greaves reduce active knockback by 80% without removing its stun")
	primary.position = Vector2(500, 400)
	wearer.position = Vector2(540, 400)
	enemy.position = Vector2(450, 400)
	before = wearer.position
	session.perform_leap_slam(enemy, primary, 0, 160, 80, 0, &"test.leap", &"test.leap")
	_check(is_equal_approx(wearer.position.distance_to(before), 16), "Leap Slam applies the same knockback resistance once")
	wearer.damage_knockback_distance = 10
	_check(is_equal_approx(wearer.damage_knockback_for(100), 4), "Ordinary damage knockback retains its existing 80% reduction")
	session.free()


func _test_aura_immunity() -> void:
	var player := _snapshot("slower")
	player.abilities.append(registry.get_definition(&"ability.item_despair_chains_aura"))
	var brute := CombatSnapshotBuilder.build_enemy(registry.get_definition(&"enemy.raider"), "brute", "Brute", registry)
	var session := _session([player], [brute])
	var source := session.get_combatant_by_runtime_id("slower")
	var target := session.get_combatant_by_runtime_id("brute")
	source.position = Vector2(450, 400)
	target.position = Vector2(500, 400)
	_check(target.get_effective_stat(&"movement_speed") < target.snapshot.stats.movement_speed, "Item aura slows an ordinary target")
	target.take_damage(10, source)
	_check(target.has_effect_immunity() and is_equal_approx(target.get_effective_stat(&"movement_speed"), 95) and is_equal_approx(target.get_effective_stat(&"attack_speed"), 0.7), "Bloodrage blocks both item-aura slow components")
	target._update_runtime(4)
	_check(is_equal_approx(target.get_effective_stat(&"movement_speed"), 52.25), "An aura resumes normally when temporary immunity ends")
	session.free()


func _test_projectile_target_loss() -> void:
	var session := _session([_snapshot("source")], [_snapshot("target", true)])
	var source := session.get_combatant_by_runtime_id("source")
	var target := session.get_combatant_by_runtime_id("target")
	source.position = Vector2(200, 400)
	target.position = Vector2(500, 400)
	var shot: CombatProjectile = PROJECTILE.instantiate()
	session.get_node("Projectiles").add_child(shot)
	shot.setup(source, target, 10, Color.WHITE)
	target.position = Vector2(530, 400)
	shot._physics_process(0.01)
	_check(shot.last_target_position == target.position, "A shot follows a visible moving target")
	target.apply_stealth(5)
	target.position = Vector2(700, 400)
	_check(shot._destination() == Vector2(530, 400), "Even a presentation query cannot sample the hidden target before physics")
	shot._physics_process(0.01)
	target.position = Vector2(800, 400)
	shot._physics_process(0.01)
	_check(shot.target_lost and shot.last_target_position == Vector2(530, 400) and target.current_hp == 1000, "Lost shots retain the last known position and deal no damage")
	session.free()


func _test_summon_kill_totals() -> void:
	var run := DemoRunFactory.create_starting_run(77198)
	var hero := _snapshot(run.heroes[0].unique_id)
	hero.definition_id = run.heroes[0].definition_id
	var summon := _snapshot("summon")
	summon.unit_kind = CombatUnitSnapshot.UnitKind.SUMMON
	summon.summoner_runtime_id = hero.runtime_id
	var stats := CombatStatistics.new()
	for unit in [hero, summon, _snapshot("victim1", true), _snapshot("victim2", true), _snapshot("foe", true)]:
		stats.register_unit(unit)
	stats.consume(CombatEvent.new(0, CombatEvent.UNIT_DIED, "summon", "victim1"))
	stats.consume(CombatEvent.new(0, CombatEvent.UNIT_DIED, hero.runtime_id, "victim2"))
	stats.consume(CombatEvent.new(0, CombatEvent.UNIT_DIED, "foe", hero.runtime_id))
	var result := CombatResult.new()
	result.winner = &"player"
	for entry in stats.unit_stats.values(): result.unit_statistics.append(entry.duplicate(true))
	CombatResultApplicator._record_run_statistics(result, run)
	_check(run.run_statistics.enemies_slain == 2, "Run total counts direct and summon kills once and excludes enemy kills")
	_check(run.run_statistics.heroes[hero.runtime_id].kills == 1, "Hero's personal kill count remains separate")


func _test_save_recovery() -> void:
	var saver := SaveManager.new("user://test_audit_regressions/%d" % Time.get_ticks_usec())
	var run := DemoRunFactory.create_starting_run(77199)
	run.gold = 1001
	var first := saver.save_run(run, registry)
	run.gold = 1222
	var second := saver.save_run(run, registry)
	_check(first.ok and second.ok, "Recovery fixture publishes two valid generations")
	if not first.ok or not second.ok: return
	_write(second.path, "{damaged")
	var recovered := saver.load_run(registry)
	_check(recovered.ok and recovered.get("recovered", false) and recovered.run_state.gold == 1001 and recovered.path == first.path, "Corrupt newest save recovers the previous validated state")
	var menu = MENU.instantiate()
	root.add_child(menu)
	menu.setup(saver.probe(registry))
	_check(not menu.get_node("%ContinueButton").disabled and menu.get_node("%StatusLabel").text.contains("Recovered"), "Continue is enabled and recovery is explained")
	menu.free()
	var invalid := run.to_dictionary()
	invalid.gold = -10
	_write(second.path, JSON.stringify(invalid))
	_check(saver.load_run(registry).get("recovered", false), "Semantic corruption also uses a validated backup")
	invalid = run.to_dictionary()
	invalid.save_version = RunState.CURRENT_SAVE_VERSION + 1
	_write(second.path, JSON.stringify(invalid))
	_check(saver.load_run(registry).code == &"unsupported_version", "A newer save format is not silently replaced by an older run")
	_write(second.path, "{damaged")
	_write(first.path, "{also damaged")
	_check(not saver.load_run(registry).ok, "Two damaged generations do not fabricate a playable run")
	saver.delete_save()


func _write(path: String, text: String) -> void:
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_string(text)
	file.close()


func _test_cooldown_indicator() -> void:
	var player := _snapshot("caster")
	player.stats.cooldown_reduction = 50
	var heal := registry.get_definition(&"ability.priest_heal") as AbilityDefinition
	player.abilities.append(heal)
	var session := _session([player], [_snapshot("foe", true)])
	var caster := session.get_combatant_by_runtime_id("caster")
	caster.current_hp -= 10
	_check(caster._try_activate_ability(heal, false), "Real active ability starts its CDR-adjusted cooldown")
	var panel := INSPECTOR.instantiate()
	root.add_child(panel)
	panel.show_combatant(caster)
	var slot := panel.get_node("%AbilityIcons").get_child(0) as AbilityCooldownIcon
	_check(is_equal_approx(slot.cooldown_ratio, 1) and is_equal_approx(slot.cooldown_total, 1.5), "Ability overlay starts full at actual cooldown, not base cooldown")
	caster._update_runtime(0.75)
	panel.refresh_cooldowns()
	_check(is_equal_approx(slot.cooldown_ratio, 0.5), "Half the adjusted cooldown produces a half-filled overlay")
	caster.snapshot.stats.cooldown_reduction = 0
	panel.refresh_cooldowns()
	_check(is_equal_approx(slot.cooldown_total, 1.5) and is_equal_approx(slot.cooldown_ratio, 0.5), "A later CDR change does not rescale a timer already in progress")
	panel.free()
	session.free()
	var delayed := heal.duplicate() as AbilityDefinition
	delayed.initial_cooldown_seconds = 10
	player = _snapshot("delayed")
	player.stats.cooldown_reduction = 50
	player.abilities.append(delayed)
	session = _session([player], [_snapshot("foe", true)])
	caster = session.get_combatant_by_runtime_id("delayed")
	panel = INSPECTOR.instantiate()
	root.add_child(panel)
	panel.show_combatant(caster)
	slot = panel.get_node("%AbilityIcons").get_child(0)
	_check(is_equal_approx(slot.cooldown_total, 10) and is_equal_approx(slot.cooldown_ratio, 1), "Initial ability delay uses its own full indicator")
	caster._update_runtime(10)
	caster.current_hp -= 10
	_check(caster._try_activate_ability(delayed, false), "Ability casts after its initial delay")
	panel.refresh_cooldowns()
	_check(is_equal_approx(slot.cooldown_total, 1.5) and is_equal_approx(slot.cooldown_ratio, 1), "A cast replaces the longer initial delay with its actual CDR-adjusted duration")
	panel.free()
	session.free()


func _test_outcome_text() -> void:
	var route := registry.get_definition(RunState.ROUTE_DEFINITION_ID) as RouteDefinition
	var screen = OUTCOME.instantiate()
	root.add_child(screen)
	screen.setup(RunState.STATUS_DEMO_COMPLETE, 2, route.act_two_battle_count)
	_check(screen.get_node("%Body").text.contains("all %d battles" % route.act_two_battle_count), "Outcome text uses the route's actual battle count")
	screen.free()


func _test_range_text() -> void:
	var heal := registry.get_definition(&"ability.priest_heal") as AbilityDefinition
	var plain := AbilityText.stat_line(heal, 0, 0, false)
	_check(plain.contains("Range 300 px") and plain.contains("Target search 600 px"), "Cast range and target-search radius are both labelled in plain text")
	var rich := AbilityText.tooltip(heal)
	_check(rich.contains("Range[/color] [b]300 px[/b]") and rich.contains("Target search[/color] [b]600 px[/b]"), "Rich tooltip no longer hides cast range behind search")
	var aura := registry.get_definition(&"ability.item_despair_chains_aura") as AbilityDefinition
	_check(AbilityText.stat_line(aura, 0, 0, false).contains("Radius 450 px"), "Effect-owned passive aura radius is shown in the header")
	var sample := heal.duplicate() as AbilityDefinition
	sample.description = "Range {range} px."
	_check(AbilityText.plain(sample) == "Range 300 px.", "The range template alias resolves actual cast range")
	sample.target_search_radius = sample.cast_range
	_check(not AbilityText.stat_line(sample, 0, 0, false).contains("Target search"), "Equal range/search values do not create duplicate lines")
	var levels := AbilityDefinition.new()
	for radius in [100, 200]:
		var level := AbilityLevelDefinition.new()
		level.area_radius = radius
		levels.hero_levels.append(level)
	var upgrade := AbilityText.stat_line(levels, 2, 1)
	_check(upgrade.contains("100 px") and upgrade.contains("200 px") and upgrade.contains("Radius"), "Leveled radius and upgrade comparison retain their units")
	var enemy := EnemyDefinition.new()
	enemy.display_name = "Test healer"
	enemy.ability_ids.append(heal.id)
	var token := EnemyToken.new()
	token.setup(enemy, 1)
	_check(token.tooltip_text.contains("Range 300 px"), "Enemy card's plain tooltip also includes ability range")
	token.free()
	for definition in registry.definitions.values():
		if definition is AbilityDefinition:
			_check(not AbilityText.tooltip(definition).contains("{"), "Every content tooltip resolves after the formatter change: %s" % definition.id)


func _test_pause_and_hitstop() -> void:
	var screen = COMBAT.instantiate()
	root.add_child(screen)
	screen.battle_started = true
	screen.combat_session.battle_active = true
	screen.combat_session.set_process(false)
	screen.combat_session.set_physics_process(false)
	screen._on_hitstop_requested(0.01)
	screen._set_battle_paused(true)
	await create_timer(0.03, true, false, true).timeout
	screen._set_battle_paused(false)
	_check(is_equal_approx(Engine.time_scale, 1), "Pause during hit-stop resumes at the chosen normal speed")
	screen._on_hitstop_requested(0.01)
	screen._set_speed(3)
	await create_timer(0.03, true, false, true).timeout
	_check(is_equal_approx(Engine.time_scale, 4), "An old hit-stop timer cannot overwrite a later speed change")
	screen._on_hitstop_requested(0.01)
	screen._on_hitstop_requested(0.4)
	await create_timer(0.05, true, false, true).timeout
	_check(is_equal_approx(Engine.time_scale, 0.16), "An older overlapping timer cannot end a newer hit-stop")
	await create_timer(0.4, true, false, true).timeout
	_check(is_equal_approx(Engine.time_scale, 4), "The latest timer restores selected speed")
	screen.free()
	_check(is_equal_approx(Engine.time_scale, 1), "Leaving combat resets the application time scale")


func _check(condition: bool, message: String) -> void:
	if not condition:
		failures += 1
		push_error(message)
