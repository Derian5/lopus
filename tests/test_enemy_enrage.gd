extends SceneTree

const SESSION := preload("res://combat/combat_session.tscn")
var failures := 0

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	_test_escalation()
	_test_clock_partition()
	_test_lab_step()
	await _test_banner()
	await process_frame
	if failures == 0:
		print("Enemy escalation tests passed: 90s/3s timing, compounded stats, HP ratio, tooltips, no timeout, late spawns, charm, restart, deterministic ticks and fading banner.")
	quit(1 if failures else 0)

func _snapshot(id: String, team: int) -> CombatUnitSnapshot:
	var unit := CombatUnitSnapshot.new()
	unit.runtime_id = id
	unit.display_name = id
	unit.team = team
	unit.stats.max_hp = 1000.0
	unit.stats.damage = 100.0
	unit.stats.attack_speed = 1.0
	unit.stats.movement_speed = 100.0
	unit.stats.armor = 0.0
	return unit

func _session() -> CombatSession:
	var session: CombatSession = SESSION.instantiate()
	session.vfx_enabled = false
	session.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
	session.size = Vector2(1200, 600)
	root.add_child(session)
	session.setup([_snapshot("ally", CombatUnitSnapshot.Team.PLAYER)], [_snapshot("foe", CombatUnitSnapshot.Team.ENEMY)], 7719)
	_freeze(session)
	return session

func _freeze(session: CombatSession) -> void:
	session.set_process(false)
	session.set_physics_process(false)
	for unit in session.combatants:
		unit.set_process(false)
		unit.set_physics_process(false)

func _test_escalation() -> void:
	var session := _session()
	var enemy := session.get_combatant_by_runtime_id("foe")
	var ally := session.get_combatant_by_runtime_id("ally")
	var hp_bonus := StatModifier.new()
	hp_bonus.stat = "max_hp"
	hp_bonus.value = 500.0
	enemy.add_temporary_modifier(hp_bonus, 999.0, enemy, &"", &"")
	enemy.current_hp = 750.0
	var rng_before := session.combat_rng.state
	session._process(89.99)
	_check(session.enemy_enrage_stacks == 0 and is_equal_approx(enemy.get_effective_stat(&"damage"), 100.0), "No escalation occurs before 90 seconds.")
	session._process(0.01)
	_check(session.enemy_enrage_stacks == 1, "The first escalation happens at 90 seconds.")
	_check(is_equal_approx(enemy.get_effective_stat(&"max_hp"), 1650.0) and is_equal_approx(enemy.current_hp, 825.0), "HP growth includes existing bonuses and preserves the health percentage.")
	_check(is_equal_approx(enemy.get_effective_stat(&"damage"), 110.0) and is_equal_approx(enemy.get_effective_stat(&"attack_speed"), 1.05) and is_equal_approx(enemy.get_effective_stat(&"movement_speed"), 105.0), "Damage grows 10 percent and both speeds grow 5 percent.")
	_check(is_equal_approx(ally.get_effective_stat(&"damage"), 100.0) and ally.enemy_enrage_stacks == 0, "Allies do not receive enemy escalation.")
	_check(enemy.get_stat_breakdown(&"max_hp").entries.any(func(entry: Dictionary) -> bool: return String(entry.source).contains("Enemy escalation")), "Inspector breakdowns explain the escalation multiplier.")
	session._process(2.99)
	_check(session.enemy_enrage_stacks == 1, "The next stage waits the full three seconds.")
	session._process(0.01)
	_check(session.enemy_enrage_stacks == 2 and is_equal_approx(enemy.get_effective_stat(&"damage"), 121.0), "Escalation compounds rather than adding a fixed bonus to the initial stat.")
	session._process(30.0)
	_check(session.battle_active and not session.last_battle_timed_out and session.enemy_enrage_stacks == 12, "A fight continues beyond 120 seconds and catches up every escalation tick.")
	_check(session.combat_rng.state == rng_before and is_equal_approx(enemy.snapshot.stats.max_hp, 1000.0), "Escalation changes neither gameplay RNG nor the original snapshot stats.")
	var late := session._spawn_combatant(_snapshot("late", CombatUnitSnapshot.Team.ENEMY), Vector2(900, 400), session.get_arena_bounds())
	_check(late.enemy_enrage_stacks == 12 and is_equal_approx(late.current_hp, 1000.0 * pow(1.1, 12)), "Late enemies and reinforcements inherit the current escalation at full HP.")
	var friendly := session._spawn_combatant(_snapshot("friendly-summon", CombatUnitSnapshot.Team.PLAYER), Vector2(200, 400), session.get_arena_bounds())
	_check(friendly.enemy_enrage_stacks == 0, "Allied summons do not inherit enemy escalation.")
	enemy.items.start_charm(CombatUnitSnapshot.Team.PLAYER, 999.0, &"")
	session._process(3.0)
	_check(enemy.enemy_enrage_stacks == 13, "Temporarily charmed enemies still belong to their original enemy army.")
	enemy.force_die(null, &"")
	session._process(3.0)
	_check(enemy.current_hp == 0.0 and enemy.enemy_enrage_stacks == 13, "Escalation cannot heal or revive fallen enemies.")
	late.force_die(null, &"")
	session._check_battle_end()
	_check(not session.battle_active and session.last_winner == &"player" and not session.last_battle_timed_out, "Defeating the enemy army, not a time comparison, ends the battle.")
	session.restart_battle()
	_freeze(session)
	_check(session.enemy_enrage_stacks == 0 and session.elapsed_time == 0.0 and session.get_combatant_by_runtime_id("foe").enemy_enrage_stacks == 0, "Restart clears all battle escalation.")
	session.free()

func _test_clock_partition() -> void:
	var first := _session()
	var second := _session()
	for index in 186:
		first._process(0.5)
	second._process(93.0)
	var events_a := first.events.filter(func(event: CombatEvent) -> bool: return event.event_type == CombatEvent.ENEMIES_EMPOWERED)
	var events_b := second.events.filter(func(event: CombatEvent) -> bool: return event.event_type == CombatEvent.ENEMIES_EMPOWERED)
	_check(events_a.size() == 2 and events_b.size() == 2 and events_b[0].timestamp == 90.0 and events_b[1].timestamp == 93.0, "Escalation events keep exact scheduled times across different clock partitions.")
	_check(is_equal_approx(first.get_combatant_by_runtime_id("foe").current_hp, second.get_combatant_by_runtime_id("foe").current_hp), "Frame partitions produce the same enemy health.")
	first.free()
	second.free()

func _test_lab_step() -> void:
	var session := _session()
	for unit in session.combatants:
		unit.set_simulation_active(false)
	var simulator = load("res://tools/balance/run_sim/run_simulator.gd").new(self)
	session.elapsed_time = 89.99
	simulator._step(session)
	_check(session.enemy_enrage_stacks == 1, "Balance Lab's real fixed-step driver applies enemy escalation.")
	session.elapsed_time = 129.99
	simulator._step(session)
	_check(session.battle_active and session.enemy_enrage_stacks == 14, "Balance Lab's clock also continues past the former 130-second fallback.")
	session.free()

func _test_banner() -> void:
	var combat = load("res://combat/combat.tscn").instantiate()
	combat.battle_started = true
	combat.get_node("%CombatSession").vfx_enabled = false
	root.add_child(combat)
	combat.set_process(false)
	var session: CombatSession = combat.combat_session
	session.setup([_snapshot("ally", CombatUnitSnapshot.Team.PLAYER)], [_snapshot("foe", CombatUnitSnapshot.Team.ENEMY)], 7719)
	_freeze(session)
	var banner = combat.get_node("%EnemyEnrageBanner")
	session._process(90.0)
	_check(banner.visible and banner.modulate.a == 0.0 and combat.enrage_announced, "The first escalation opens the warning with a transparent entrance.")
	banner.animation.custom_step(0.35)
	_check(banner.modulate.a > 0.0 and banner.modulate.a < 1.0, "The warning fades in gradually.")
	banner.pause_animation(true)
	var alpha: float = banner.modulate.a
	await process_frame
	_check(is_equal_approx(banner.modulate.a, alpha), "Battle pause freezes the warning animation.")
	banner.pause_animation(false)
	banner.animation.custom_step(0.6)
	_check(is_equal_approx(banner.modulate.a, 1.0), "The warning becomes fully readable for its hold interval.")
	session._process(3.0)
	_check(is_equal_approx(banner.modulate.a, 1.0), "Later escalation ticks do not restart the entrance animation.")
	banner.animation.custom_step(2.0)
	_check(banner.modulate.a > 0.0 and banner.modulate.a < 1.0, "The warning also disappears through a gradual fade.")
	banner.animation.custom_step(2.0)
	_check(not banner.visible, "The warning hides after a few seconds instead of persisting through every tick.")
	combat.free()

func _check(condition: bool, message: String) -> void:
	if not condition:
		failures += 1
		push_error(message)
