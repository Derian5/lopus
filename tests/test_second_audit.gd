extends SceneTree
const SESSION := preload("res://combat/combat_session.tscn")
const PROJECTILE := preload("res://combat/projectile.tscn")
const PANEL := preload("res://ui/combat/selected_unit_panel.tscn")
var registry: Node
var failures := 0


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	create_timer(30, true, false, true).timeout.connect(func(): push_error("Second audit test watchdog expired"); quit(1))
	registry = root.get_node("ContentRegistry")
	_test_pinned_execution()
	_test_charm_statistics()
	_test_quiver_shields()
	_test_status_icons_and_names()
	var item := registry.get_definition(&"item.greed_idol") as ItemDefinition
	_check(ContentButton.describe_item(item, registry).contains("stat bonuses stack; item ability effects do not"), "Duplicate-item behavior is explicitly explained")
	if failures == 0: print("Second audit passed: invalid pins, actual charm sides/replay/healing/kills, shield impacts without duplicate splash, structured status stacks and data-driven names.")
	quit(1 if failures else 0)


func _snapshot(id: String, enemy := false) -> CombatUnitSnapshot:
	var unit := CombatUnitSnapshot.new()
	unit.runtime_id = id
	unit.display_name = id
	unit.definition_id = &"test.second_audit"
	unit.team = CombatUnitSnapshot.Team.ENEMY if enemy else CombatUnitSnapshot.Team.PLAYER
	unit.unit_kind = CombatUnitSnapshot.UnitKind.ENEMY if enemy else CombatUnitSnapshot.UnitKind.HERO
	unit.stats.max_hp = 1000
	unit.stats.damage = 100
	unit.stats.attack_speed = 1
	return unit


func _session(players: Array[CombatUnitSnapshot], enemies: Array[CombatUnitSnapshot]) -> CombatSession:
	var session: CombatSession = SESSION.instantiate()
	session.vfx_enabled = false
	session.set_anchors_preset(Control.PRESET_TOP_LEFT)
	session.size = Vector2(1200, 700)
	root.add_child(session)
	session.setup(players, enemies, 20261103)
	for unit in session.combatants:
		unit.set_simulation_active(false)
		unit.damage_knockback_distance = 0
	return session


func _test_pinned_execution() -> void:
	var run := DemoRunFactory.create_starting_run(202611031)
	var progression := registry.get_definition(&"progression.demo") as ProgressionDefinition
	var route := registry.get_definition(RunState.ROUTE_DEFINITION_ID) as RouteDefinition
	run.heroes[0].xp = progression.hero_level_xp_thresholds[1]
	run.heroes[0].level = 2
	run.encounter_index = route.act_one_boss_index()
	EncounterService.begin_choice(run, registry)
	EncounterService.select_encounter(run, run.available_encounter_ids[0])
	var stats := CombatStatistics.new()
	for hero in run.heroes: stats.register_unit(CombatSnapshotBuilder.build_hero(hero, run.inventory, registry))
	stats.consume(CombatEvent.new(0, CombatEvent.BATTLE_FINISHED, "player"))
	run.run_phase = &"combat"
	var result := CombatResult.from_statistics("second-audit-boss", stats, registry.get_definition(run.selected_encounter_id), false, progression)
	_check(CombatResultApplicator.apply(result, run, registry), "Synthetic boss checkpoint is valid")
	var pin := MarketOffer.new()
	pin.offer_id = "pin-greed"
	pin.offer_type = &"hero_item"
	pin.content_id = &"item.greed_idol"
	pin.target_type = &"hero"
	pin.price = registry.get_definition(pin.content_id).price
	pin.is_pinned = true
	run.market.offers.assign([pin])
	# Eligibility must not be confused with current affordability.
	var budget := run.gold
	run.gold = 0
	_check(MarketService._keep_pinned_offer(run, pin, registry), "A useful unaffordable pin is retained")
	run.gold = budget
	var execution := ExecutionService.execute(run, run.heroes[0].unique_id, registry)
	_check(execution.ok, "Real execution stages the Act II transition")
	if not execution.ok: return
	var next: RunState = execution.run_state
	_check(not next.market.offers.any(func(offer): return offer.offer_id == pin.offer_id), "An executed Hero's incompatible unique item no longer occupies a pinned Market slot")
	_check(next.market.offers.size() == MarketState.OFFER_COUNT, "Removed invalid pin is replaced with a real offer")
	var full := DemoRunFactory.create_starting_run(202611032)
	full.unlocked_job_ids.append(&"job.warrior")
	full.job_capacities["job.warrior"] = full.soldiers.size()
	var capacity := MarketOffer.new()
	capacity.offer_id = "pin-full-capacity"
	capacity.offer_type = &"job_capacity"
	capacity.content_id = &"job.warrior"
	capacity.target_type = &"job"
	capacity.target_id = "job.warrior"
	capacity.allowed_job_ids = [&"job.warrior"]
	capacity.price = 1
	capacity.is_pinned = true
	_check(not MarketService._keep_pinned_offer(full, capacity, registry), "Maxed-out pinned Job capacity also expires")


func _test_charm_statistics() -> void:
	var player := _snapshot("caster")
	var controlled := _snapshot("controlled", true)
	var enemy := _snapshot("enemy", true)
	var session := _session([player], [controlled, enemy])
	var caster := session.get_combatant_by_runtime_id("caster")
	var puppet := session.get_combatant_by_runtime_id("controlled")
	var target := session.get_combatant_by_runtime_id("enemy")
	session.deliver_ability(caster, puppet, registry.get_definition(&"ability.item_lust_veil"))
	target.take_damage(40, puppet)
	puppet.current_hp = 500
	puppet.receive_healing(50, caster, &"ability.priest_heal", &"test.heal")
	target.take_damage(10000, puppet)
	_check(session.statistics.unit_stats.controlled.damage_dealt == 1000 and session.statistics.unit_stats.controlled.kills == 1, "Charmed attacker receives real hostile damage and kill statistics")
	_check(session.statistics.unit_stats.caster.effective_healing == 50, "Healing a currently allied charmed unit grants actual contribution")
	_check(session.statistics.unit_stats.controlled.team == CombatUnitSnapshot.Team.ENEMY, "Temporary charm does not overwrite home-team identity")
	var run := RunState.new()
	var result := CombatResult.new()
	result.winner = &"player"
	for data in session.statistics.unit_stats.values(): result.unit_statistics.append(data.duplicate(true))
	CombatResultApplicator._record_run_statistics(result, run)
	_check(run.run_statistics.enemies_slain == 1, "Kill earned while charmed counts for the player's run")
	var replay := CombatStatistics.new()
	for unit in [player, controlled, enemy]: replay.register_unit(unit)
	for event in session.events: replay.consume(event)
	_check(replay.unit_stats.controlled.damage_dealt == 1000 and replay.unit_stats.caster.effective_healing == 50, "Event replay preserves actual sides without live nodes")
	puppet.items.end_charm()
	_check(session.statistics.unit_stats.controlled.current_team == CombatUnitSnapshot.Team.ENEMY, "Charm expiry restores the actual-team tracking")
	session.free()


func _arrow(session: CombatSession, source: Combatant, target: Combatant) -> void:
	var shot: CombatProjectile = PROJECTILE.instantiate()
	session.get_node("Projectiles").add_child(shot)
	shot.setup(source, target, source.get_effective_stat(&"damage"), Color.WHITE)
	shot.position = target.position
	shot._physics_process(0.01)


func _test_quiver_shields() -> void:
	var archer := _snapshot("archer")
	archer.stats.lifesteal = 50
	archer.abilities.append(registry.get_definition(&"ability.item_job_archer_clay_tipped_quiver"))
	var session := _session([archer], [_snapshot("primary", true), _snapshot("nearby", true)])
	var source := session.get_combatant_by_runtime_id("archer")
	var target := session.get_combatant_by_runtime_id("primary")
	var nearby := session.get_combatant_by_runtime_id("nearby")
	source.position = Vector2(350, 400)
	source.current_hp = 900
	target.position = Vector2(500, 400)
	nearby.position = Vector2(520, 400)
	target.add_shield(1000, 10, target, &"test.shield", &"test.shield")
	_arrow(session, source, target)
	_check(target.current_hp == 1000 and nearby.current_hp == 965, "Fully shielded primary impact still creates exactly 35% splash")
	_check(source.current_hp == 900 and session.statistics.unit_stats.archer.damage_dealt == 35, "Shield absorption grants neither basic lifesteal nor HP-damage contribution")
	target.shields.clear()
	_arrow(session, source, target)
	_check(target.current_hp == 900 and nearby.current_hp == 930, "An ordinary hit still splashes once, without double-processing the success callback")
	var invulnerable := StatusDefinition.new()
	invulnerable.id = &"test.invulnerable"
	invulnerable.grants_invulnerability = true
	invulnerable.default_duration = 10
	target.apply_status(invulnerable, target, &"test.invulnerable")
	_arrow(session, source, target)
	_check(nearby.current_hp == 930, "A rejected/invulnerable hit is not a connected impact")
	target.remove_status(invulnerable.id)
	var reflect := registry.get_definition(&"ability.ogre_bone_retribution") as AbilityDefinition
	reflect.effects[0].apply(nearby, nearby, reflect)
	source.current_hp = 8
	_arrow(session, source, target)
	_check(source.is_alive() and is_equal_approx(source.current_hp, 47.5), "Unshielded lifesteal still resolves before splash reflection, preserving combat order")
	session.free()


func _test_status_icons_and_names() -> void:
	var gluttony := _snapshot("gluttony")
	for id in [&"ability.gluttony_damage_aura", &"ability.gluttony_regeneration"]: gluttony.abilities.append(registry.get_definition(id))
	var despair := _snapshot("despair")
	despair.abilities.append(registry.get_definition(&"ability.despair_withering_touch"))
	var session := _session([gluttony, despair], [_snapshot("target", true)])
	var source := session.get_combatant_by_runtime_id("despair")
	var target := session.get_combatant_by_runtime_id("target")
	var bleed := registry.get_definition(&"ability.item_job_warrior_executioners_serrated_cleaver") as AbilityDefinition
	var effect := bleed.effects[0] as JobItemEffect
	var status: StatusDefinition = effect.parameters.status
	for stack in 3: target.apply_status(status, source, bleed.id)
	var other := status.duplicate() as StatusDefinition
	other.id = &"test.same_status_name"
	other.default_duration = 8
	other.independent_stack_durations = false
	other.max_stacks = 1
	target.apply_status(other, source, bleed.id)
	var panel := PANEL.instantiate()
	root.add_child(panel)
	panel.show_combatant(target)
	var icons := panel.get_node("%StatusIcons")
	_check(icons.get_child(0).stacks == 3 and icons.get_child(0).remaining_duration == 4, "Stack count and duration come directly from the status instance")
	_check(icons.get_child(1).stacks == 1 and icons.get_child(1).remaining_duration == 8, "Statuses with equal display names do not borrow each other's state")
	source.record_successful_basic_hit(target, 1)
	panel.show_combatant(target)
	_check(panel.status_summary_text().contains(registry.get_definition(&"ability.despair_withering_touch").display_name), "Debuff carries its actual source ability name")
	panel.show_combatant(session.get_combatant_by_runtime_id("gluttony"))
	var text: String = panel.status_summary_text()
	_check(text.contains(registry.get_definition(&"ability.gluttony_damage_aura").display_name) and text.contains(registry.get_definition(&"ability.gluttony_regeneration").display_name), "Gluttony inspector names follow current content")
	panel.free()
	session.free()


func _check(condition: bool, message: String) -> void:
	if not condition:
		failures += 1
		push_error(message)
