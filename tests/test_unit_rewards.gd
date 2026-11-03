extends SceneTree

const REWARDS := preload("res://data/runtime/unit_reward_service.gd")
var failures := 0
var registry: Node

class FailedSave:
	extends SaveManager
	func save_run(_run: RunState, _registry: Node) -> Dictionary:
		return {"ok": false, "message": "Simulated save failure."}

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	registry = root.get_node("ContentRegistry")
	_test_transactions()
	_test_special_cases()
	await _test_ui_and_save()
	await process_frame
	if failures == 0:
		print("Unit reward tests passed: Soldiers only, legacy Hero rejection, configurable price, doubled battle XP/Envy, Veterancy, persistence, UI and save-failure atomicity.")
	quit(1 if failures else 0)

func _fixture(boss := false, dead_hero := false, winner: StringName = &"player") -> Dictionary:
	var run := DemoRunFactory.create_starting_run(31002)
	run.gold = 200
	run.run_phase = &"combat"
	run.heroes[0].xp = 40
	run.soldiers[0].veterancy_xp = 20
	if boss:
		var route := registry.get_definition(RunState.ROUTE_DEFINITION_ID) as RouteDefinition
		run.encounter_index = route.act_one_boss_index()
		run.available_encounter_ids.assign([load("res://content/demo/encounters/act_1/iron_warden.tres").id, load("res://content/demo/encounters/act_1/court_of_the_bog_king.tres").id])
		run.selected_encounter_id = run.available_encounter_ids[0]
	var result := CombatResult.new()
	result.result_id = "reward-boss" if boss else "reward-battle"
	result.encounter_id = run.selected_encounter_id
	result.winner = winner
	result.duration = 18.0
	for index in run.heroes.size():
		var hero := run.heroes[index]
		var data := _data(hero.unique_id, CombatUnitSnapshot.UnitKind.HERO, hero.definition_id, "Hero %d" % index, 300.0 if index == 0 else 0.0, not (index == 0 and dead_hero))
		if hero.definition_id == &"hero.army_support":
			data["post_combat_xp_bonus_percent"] = 20.0
		result.unit_statistics.append(data)
	for index in run.soldiers.size():
		var soldier := run.soldiers[index]
		var damage := 200.0 if index == 0 else (150.0 if index == 2 else 0.0)
		result.unit_statistics.append(_data(soldier.unique_id, CombatUnitSnapshot.UnitKind.SOLDIER, &"job.militia", "Soldier %d" % index, damage, index != 1))
	_check(CombatResultApplicator.apply(result, run, registry), "The real result applicator records reward eligibility after normal XP/deaths.")
	if not boss:
		run.run_phase = &"management"
		_check(RunCycleService.prepare_next_choice(run, registry).ok, "Next-cycle preparation preserves the completed battle's reward ledger.")
	return {"run": run, "result": result}

func _data(id: String, kind: int, definition: StringName, display: String, damage: float, alive: bool) -> Dictionary:
	return {"runtime_id": id, "team": CombatUnitSnapshot.Team.PLAYER, "unit_kind": kind,
		"definition_id": definition, "job_id": &"job.militia" if kind == CombatUnitSnapshot.UnitKind.SOLDIER else &"",
		"display_name": display, "damage_dealt": damage, "damage_tanked": 0.0,
		"effective_healing": 0.0, "alive": alive, "deaths": 0 if alive else 1,
		"kills": 1 if damage > 0 else 0}

func _test_transactions() -> void:
	var fixture := _fixture()
	var run: RunState = fixture.run
	var result: CombatResult = fixture.result
	var progression := registry.get_definition(&"progression.demo") as ProgressionDefinition
	_check(progression.unit_reward_cost == 50, "Demo reward price starts at 50 Gold.")
	_check(run.heroes[0].xp == 76 and run.soldiers[0].veterancy_xp == 44, "Initial combat grants include Envy's bonus exactly once.")
	var before := run.to_dictionary()
	_check(not run.last_battle_rewards.units.has("hero-00"), "New battle reward ledgers exclude Heroes even when they earn XP.")
	_check(not REWARDS.reward(run, result.result_id, "hero-00", registry).ok and run.to_dictionary() == before, "Hero rewards are rejected without changing Gold, XP or skill choices.")
	var soldier_reward := REWARDS.reward(run, result.result_id, "soldier-00", registry)
	_check(soldier_reward.ok and run.to_dictionary() == before, "Preparing a Soldier reward never mutates the original run before save/commit.")
	if not soldier_reward.ok:
		return
	var rewarded: RunState = soldier_reward.run_state
	_check(rewarded.gold == run.gold - 50 and rewarded.soldiers[0].veterancy_xp == 68 and rewarded.soldiers[0].veterancy_level == 1, "Reward adds the original 24 battle XP including Envy, updating Veterancy without doubling lifetime XP.")
	var staged_data := rewarded.to_dictionary()
	for stream in ["run_rng", "market_rng", "combat_rng", "event_rng", "hero_ability_reward_rng"]:
		_check(staged_data[stream] == before[stream], "Rewarding does not consume an unrelated RNG stream: %s." % stream)
	_check(staged_data.heroes == before.heroes and staged_data.pending_hero_ability_reward == before.pending_hero_ability_reward, "Soldier rewards never change Hero progression or ability choices.")
	_check(CombatSnapshotBuilder.build_soldier(rewarded.soldiers[0], null, registry).stats.max_hp > CombatSnapshotBuilder.build_soldier(run.soldiers[0], null, registry).stats.max_hp, "The new Veterancy rank improves the Soldier's real battle stats.")
	var repeat_before := rewarded.to_dictionary()
	_check(not REWARDS.reward(rewarded, result.result_id, "soldier-00", registry).ok and rewarded.to_dictionary() == repeat_before, "Repeated rewarding is rejected without spending or extra XP.")
	_check(not CombatResultApplicator.apply(result, rewarded, registry) and bool(rewarded.last_battle_rewards.units["soldier-00"].rewarded), "Reapplying the combat result cannot reset a paid reward.")
	var second_reward := REWARDS.reward(rewarded, result.result_id, "soldier-02", registry)
	_check(second_reward.ok, "Different Soldiers can each receive a reward in the same battle.")
	if second_reward.ok:
		_check(second_reward.run_state.soldiers[1].veterancy_xp == 36 and second_reward.run_state.gold == run.gold - 100, "The second Soldier's reward doubles their own battle XP and charges separately.")
	for id in ["soldier-01", "soldier-03", "hero-02", "unknown-enemy", run.soldiers[-1].unique_id]:
		_check(not REWARDS.status(run, result.result_id, id, registry).ok, "Lost, zero-XP, unknown and replacement units cannot be rewarded: %s." % id)
	var poor := RunState.from_dictionary(run.to_dictionary())
	poor.gold = 49
	var poor_before := poor.to_dictionary()
	_check(not REWARDS.reward(poor, result.result_id, "soldier-00", registry).ok and poor.to_dictionary() == poor_before, "Insufficient Gold is rejected atomically.")
	progression.unit_reward_cost = 75
	var tuned := REWARDS.reward(run, result.result_id, "soldier-00", registry)
	_check(tuned.ok and tuned.run_state.gold == run.gold - 75, "The configured progression price controls the real transaction.")
	progression.unit_reward_cost = 50
	var restored := RunState.from_dictionary(rewarded.to_dictionary())
	_check(not REWARDS.reward(restored, result.result_id, "soldier-00", registry).ok, "Rewarded flags survive serialization.")
	var legacy := RunState.from_dictionary(before)
	legacy.last_battle_rewards.units["hero-00"] = {"xp": 36, "rewarded": false}
	for life_state in [HeroState.ALIVE, HeroState.DEAD, HeroState.EXECUTED]:
		legacy.heroes[0].life_state = life_state
		var legacy_before := legacy.to_dictionary()
		_check(not REWARDS.reward(legacy, result.result_id, "hero-00", registry).ok and legacy.to_dictionary() == legacy_before, "Old reward ledgers cannot make a Hero eligible: %s." % life_state)
	var old_save := before.duplicate(true)
	old_save.erase("last_battle_rewards")
	_check(RunState.from_dictionary(old_save).last_battle_rewards.is_empty(), "Existing saves without reward data load with an empty ledger.")
	var next := CombatResult.new()
	next.result_id = "reward-next-battle"
	next.winner = &"player"
	next.unit_statistics = result.unit_statistics.duplicate(true)
	var next_run := RunState.from_dictionary(rewarded.to_dictionary())
	next_run.selected_encounter_id = next_run.available_encounter_ids[0]
	next.encounter_id = next_run.selected_encounter_id
	next_run.run_phase = &"combat"
	_check(CombatResultApplicator.apply(next, next_run, registry), "A new applied battle replaces reward eligibility.")
	_check(not REWARDS.status(next_run, result.result_id, "soldier-00", registry).ok and REWARDS.status(next_run, next.result_id, "soldier-00", registry).ok, "Previous battle rewards expire, and the next battle allows another reward.")

func _test_special_cases() -> void:
	var fixture := _fixture(true)
	var reward := REWARDS.reward(fixture.run, fixture.result.result_id, "soldier-00", registry)
	_check(reward.ok and reward.run_state.run_phase == &"execution", "Rewarding at the Boss checkpoint preserves mandatory Execution.")
	if reward.ok:
		_check(reward.run_state.pending_hero_ability_reward.to_dictionary() == fixture.run.pending_hero_ability_reward.to_dictionary(), "Soldier rewards preserve any Hero level-up choices already earned at the Boss checkpoint.")
		var executed := ExecutionService.execute(reward.run_state, ExecutionService.strongest_hero_id(reward.run_state, registry), registry)
		_check(executed.ok, "Execution still resolves after a Soldier earns a paid Veterancy rank.")
		if executed.ok:
			_check(executed.run_state.pending_hero_ability_reward.is_empty(), "Executed Heroes leave no dangling reward ability choice.")
	var fallen := _fixture(false, true)
	var fallen_reward := REWARDS.reward(fallen.run, fallen.result.result_id, "hero-00", registry)
	_check(not fallen_reward.ok, "Revivable Heroes cannot receive paid rewards either.")
	var defeat := _fixture(false, false, &"enemy")
	var defeat_reward := REWARDS.reward(defeat.run, defeat.result.result_id, "soldier-00", registry)
	_check(defeat_reward.ok and defeat_reward.run_state.soldiers[0].veterancy_level == 1 and defeat_reward.run_state.pending_hero_ability_reward.is_empty(), "Surviving Soldiers can be rewarded after defeat without changing Hero progression.")

func _test_ui_and_save() -> void:
	var fixture := _fixture()
	var run: RunState = fixture.run
	var result: CombatResult = fixture.result
	# Simulate an older save with an unclaimed Hero reward entry.
	run.last_battle_rewards.units["hero-00"] = {"xp": 36, "rewarded": false}
	var directory := "user://tests/unit-rewards-%d" % Time.get_ticks_usec()
	var manager := SaveManager.new(directory)
	var app = load("res://main.tscn").instantiate()
	app.save_manager = manager
	root.add_child(app)
	var combat = load("res://combat/combat.tscn").instantiate()
	combat.battle_started = true
	combat.get_node("%CombatSession").vfx_enabled = false
	combat.setup_run(run)
	combat.last_result = result
	app.current_screen.queue_free()
	app.screen_root.add_child(combat)
	app.current_screen = combat
	app.active_run = run
	combat.unit_reward_requested.connect(app._on_unit_reward_requested)
	var panel = combat.get_node("%PostBattlePanel")
	panel.show_result(result, run)
	await process_frame
	for tab in 5:
		panel._select_tab(tab)
		_check(_button(panel, "hero-00") == null and _button(panel, "hero-01") == null and _button(panel, "hero-02") == null, "Hero rows have no reward control on statistics tab %d." % tab)
	panel._select_tab(0)
	var button := _button(panel, "soldier-00")
	_check(button != null and not button.disabled and button.text.contains("REWARD") and button.text.contains("50"), "The XP row has a usable REWARD button showing its price.")
	_check(_button(panel, "soldier-01").disabled and _button(panel, "soldier-03").disabled, "Lost and zero-XP Soldier rows explain disabled rewards.")
	var before := run.to_dictionary()
	app._on_unit_reward_requested(result.result_id, "hero-00")
	_check(app.active_run.to_dictionary() == before and _button(panel, "hero-00") == null, "The real controller rejects Hero requests from legacy reward entries.")
	app.save_manager = FailedSave.new()
	_button(panel, "soldier-00").pressed.emit()
	await process_frame
	await process_frame
	_check(app.active_run.to_dictionary() == before and not _button(panel, "soldier-00").disabled, "A save failure grants nothing, charges nothing and permits retry.")
	_check(panel.get_node("%RewardHint").text.contains("not applied"), "The panel reports the actual save failure.")
	app.save_manager = manager
	_button(panel, "soldier-00").pressed.emit()
	await process_frame
	await process_frame
	_check(app.active_run.gold == run.gold - 50 and app.active_run.soldiers[0].veterancy_xp == 68 and app.active_run.heroes[0].xp == 76, "The real button/controller path commits Soldier XP while Hero XP stays unchanged.")
	_check(_button(panel, "soldier-00").disabled and _button(panel, "soldier-00").text == "REWARDED", "The Soldier row becomes REWARDED and cannot be clicked again.")
	var changes: Array = result.application_summary.contribution_changes.filter(func(change: Dictionary) -> bool: return change.runtime_id == "soldier-00")
	_check(changes[0].xp == 48 and panel.get_node("%CompanyGold").text.contains(str(app.active_run.gold)), "The report displays doubled Soldier battle XP and the current Gold balance.")
	panel.get_node("%DamageTab").pressed.emit()
	_check(_button(panel, "hero-00") == null and _button(panel, "soldier-00").text == "REWARDED" and not _button(panel, "soldier-02").disabled, "Other statistics tabs keep Hero controls hidden and share Soldier reward state.")
	_button(panel, "soldier-02").pressed.emit()
	await process_frame
	await process_frame
	var loaded := manager.load_run(registry)
	_check(loaded.ok, "Rewarded runs load through the actual save manager.")
	if loaded.ok:
		_check(loaded.run_state.heroes[0].xp == 76 and loaded.run_state.soldiers[0].veterancy_xp == 68 and loaded.run_state.soldiers[1].veterancy_xp == 36 and loaded.run_state.gold == run.gold - 100, "Disk saves retain Soldier rewards and leave Hero XP unchanged.")
		_check(not REWARDS.status(loaded.run_state, result.result_id, "soldier-00", registry).ok and not REWARDS.status(loaded.run_state, result.result_id, "hero-00", registry).ok, "Reload cannot repeat Soldier rewards or enable Hero rewards.")
	app.free()
	manager.delete_save()
	await process_frame

func _button(panel: Node, runtime_id: String) -> Button:
	for button in panel.find_children("RewardButton", "Button", true, false):
		if String(button.get_meta("runtime_id", "")) == runtime_id:
			return button
	return null

func _check(condition: bool, message: String) -> void:
	if not condition:
		failures += 1
		push_error(message)
