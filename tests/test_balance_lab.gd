extends SceneTree

const BOT := preload("res://tools/balance/run_sim/sim_bot.gd")
const SIM := preload("res://tools/balance/run_sim/run_simulator.gd")
const BATCH := preload("res://tools/balance/run_sim/sim_batch.gd")
const REPORT := preload("res://tools/balance/run_sim/sim_report.gd")
const PARALLEL := preload("res://tools/balance/run_sim/sim_parallel.gd")
var failures := 0
var registry: Node
var simulator: RunSimulator

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	registry = root.get_node("ContentRegistry")
	simulator = SIM.new(self)
	_test_rewards()
	_test_current_management_rules()
	_test_execution_order()
	_test_options()
	if OS.get_cmdline_user_args().has("full"):
		await _test_runs_and_parallel_reports()
	await process_frame
	if failures == 0:
		print("Balance Lab tests passed: army-style XP rewards, budget/price/receipts, Hero exclusion, current Job upgrades, gear rules, Execution ordering and options%s." % (", whole-run/worker determinism and reports" if OS.get_cmdline_user_args().has("full") else ""))
	quit(1 if failures else 0)

func _config(style: String, extra: Dictionary = {}) -> Dictionary:
	return {"style": style, "seed": 1000, "job_a": "job.warrior", "job_b": "job.archer", "max_rerolls": 0,
		"reward_soldiers": true, "reward_budget_percent": 50}.merged(extra, true)

func _completed(boss := false) -> Dictionary:
	var run := DemoRunFactory.create_starting_run(2201)
	for job_id: StringName in [&"job.warrior", &"job.archer"]:
		run.unlocked_job_ids.append(job_id)
		run.job_capacities[String(job_id)] = 4
		var build := JobBuildState.new()
		build.job_id = job_id
		run.job_builds.append(build)
	var jobs: Array[StringName] = [&"job.warrior", &"job.archer", &"job.militia", &"job.warrior", &"job.warrior", &"job.archer"]
	for index in jobs.size():
		run.soldiers[index].current_job_id = jobs[index]
		run.soldiers[index].definition_id = jobs[index]
	run.soldiers[0].veterancy_xp = 20
	if boss:
		run.encounter_index = simulator.route.act_one_boss_index()
		run.available_encounter_ids.assign([load("res://content/demo/encounters/act_1/iron_warden.tres").id, load("res://content/demo/encounters/act_1/court_of_the_bog_king.tres").id])
		run.selected_encounter_id = run.available_encounter_ids[0]
	run.run_phase = &"combat"
	var result := CombatResult.new()
	result.result_id = "lab-reward-fixture"
	result.winner = &"player"
	result.encounter_id = run.selected_encounter_id
	for hero in run.heroes:
		var data := _stats(hero.unique_id, CombatUnitSnapshot.UnitKind.HERO, hero.definition_id, &"", 300.0, true)
		if hero.definition_id == &"hero.army_support":
			data["post_combat_xp_bonus_percent"] = 20.0
		result.unit_statistics.append(data)
	for index in run.soldiers.size():
		var soldier := run.soldiers[index]
		var damage := 200.0 if index == 0 else (150.0 if index == 2 else (100.0 if index in [1, 5] else 0.0))
		result.unit_statistics.append(_stats(soldier.unique_id, CombatUnitSnapshot.UnitKind.SOLDIER, soldier.definition_id, soldier.current_job_id, damage, index != 3))
	_check(CombatResultApplicator.apply(result, run, registry), "Reward fixture uses the real result applicator.")
	if not boss:
		run.run_phase = &"management"
		_check(RunCycleService.prepare_next_choice(run, registry).ok, "Reward fixture follows main's next-cycle-before-reward order.")
	run.gold = 200
	return {"run": run, "battle": {"result_id": result.result_id, "win": true}}

func _stats(id: String, kind: int, definition: StringName, job: StringName, damage: float, alive: bool) -> Dictionary:
	return {"runtime_id": id, "display_name": id, "team": CombatUnitSnapshot.Team.PLAYER, "unit_kind": kind,
		"definition_id": definition, "job_id": job, "damage_dealt": damage, "damage_tanked": 0.0,
		"effective_healing": 0.0, "alive": alive, "deaths": 0 if alive else 1, "kills": 0}

func _test_rewards() -> void:
	for style in BOT.STYLES:
		var config := _config(style)
		var fixture := _completed()
		var run: RunState = fixture.run
		var before := run.to_dictionary()
		var report := simulator._new_report(config, run)
		var bot := BOT.new(config, registry, 1000)
		var rewarded: RunState = bot.reward_after_battle(run, fixture.battle, report)
		var expected := 2 if style in ["army", "two_jobs"] else (1 if style == "one_job" else 0)
		_check(report.rewarded_soldiers == expected and report.spent.unit_rewards == expected * 50, "Only army styles purchase eligible Soldier XP within their budget: %s." % style)
		_check(rewarded.gold == 200 - expected * 50, "Reward spending is taken from actual company Gold: %s." % style)
		var after := rewarded.to_dictionary()
		_check(after.heroes == before.heroes and after.pending_hero_ability_reward == before.pending_hero_ability_reward, "Bot rewards leave Heroes and their choices unchanged.")
		for stream in ["run_rng", "market_rng", "combat_rng", "event_rng", "hero_ability_reward_rng"]:
			_check(after[stream] == before[stream], "Rewards do not consume RNG: %s." % stream)
		if expected > 0:
			_check(fixture.battle.unit_rewards[0].runtime_id == "soldier-00" and fixture.battle.unit_rewards[0].xp == 24, "Highest earned XP (including Envy) is rewarded first.")
			_check(rewarded.soldiers[0].veterancy_xp == 68 and rewarded.soldiers[0].veterancy_level == 1, "Paid XP recalculates the real Soldier rank.")
		if style == "army":
			_check(fixture.battle.unit_rewards[1].runtime_id == "soldier-02", "Army rewards include Militia.")
		if style == "two_jobs":
			_check(fixture.battle.unit_rewards[1].runtime_id == "soldier-01", "Focused Jobs exclude Militia and resolve equal XP by stable unit ID.")
		var gold_before := rewarded.gold
		bot.reward_after_battle(rewarded, fixture.battle, report)
		_check(report.rewarded_soldiers == expected and rewarded.gold == gold_before, "The same post-battle budget and receipts cannot be processed twice.")
	var fixture := _completed()
	var run: RunState = fixture.run
	run.heroes[1].life_state = HeroState.DEAD
	var config := _config("army")
	var report := simulator._new_report(config, run)
	var bot := BOT.new(config, registry, 1000)
	var rewarded: RunState = bot.reward_after_battle(run, fixture.battle, report)
	_check(fixture.battle.reward_budget_gold == 75 and report.rewarded_soldiers == 1 and rewarded.gold >= simulator.progression.resurrection_cost, "Reward budgets reserve configured resurrection costs.")
	var price := simulator.progression.unit_reward_cost
	simulator.progression.unit_reward_cost = 75
	fixture = _completed()
	report = simulator._new_report(config, fixture.run)
	bot.reward_after_battle(fixture.run, fixture.battle, report)
	_check(report.spent.unit_rewards == 75 and report.rewarded_soldiers == 1, "Balance Lab reads the real configurable price, not a hardcoded 50.")
	simulator.progression.unit_reward_cost = 0
	fixture = _completed()
	report = simulator._new_report(config, fixture.run)
	BOT.new(_config("army", {"reward_budget_percent": 0}), registry, 1000).reward_after_battle(fixture.run, fixture.battle, report)
	_check(report.rewarded_soldiers == 4 and report.spent.unit_rewards == 0, "Zero-price rewards are finite and work without a Gold budget.")
	simulator.progression.unit_reward_cost = price
	for extra in [{"reward_soldiers": false}, {"reward_budget_percent": 0}]:
		fixture = _completed()
		report = simulator._new_report(config, fixture.run)
		BOT.new(_config("army", extra), registry, 1000).reward_after_battle(fixture.run, fixture.battle, report)
		_check(report.rewarded_soldiers == 0, "Reward controls can disable paid XP for A/B comparisons.")
	for terminal in [RunState.STATUS_DEFEAT, RunState.STATUS_DEMO_COMPLETE]:
		fixture = _completed()
		fixture.run.run_status = terminal
		report = simulator._new_report(config, fixture.run)
		bot.reward_after_battle(fixture.run, fixture.battle, report)
		_check(report.rewarded_soldiers == 0, "The bot does not waste Gold after a run has ended.")

func _test_current_management_rules() -> void:
	var run := DemoRunFactory.create_starting_run(56)
	var job := registry.get_definition(&"job.warrior") as JobDefinition
	var first := registry.get_definition(job.available_ability_ids[0]) as AbilityDefinition
	var second: AbilityDefinition
	for id in job.available_ability_ids:
		var ability := registry.get_definition(id) as AbilityDefinition
		if ability.upgrades_ability_id == first.id:
			second = ability
	_check(second != null, "Warrior fixture has a purchased two-level skill chain.")
	if second == null:
		return
	run.unlocked_job_ids.append(job.id)
	run.job_capacities[String(job.id)] = 1
	var build := JobBuildState.new()
	build.job_id = job.id
	run.job_builds.append(build)
	run.gold = first.price + second.price
	run.market.offers.assign([_offer(&"job_ability", first.id, first.price, job.id), _offer(&"job_ability", second.id, second.price, job.id)])
	var config := _config("one_job")
	var report := simulator._new_report(config, run)
	var bot := BOT.new(config, registry, 56)
	bot.manage(run, report)
	build = run.job_builds[-1]
	_check(build.owned_ability_ids.has(first.id) and build.owned_ability_ids.has(second.id) and build.passive_ability_ids == [second.id], "Market skill II replaces I; the bot cannot stack both levels.")
	build.passive_ability_ids.assign([first.id, second.id])
	bot._organize_army(run)
	_check(build.passive_ability_ids == [second.id], "Organizing also removes obsolete levels from older builds.")
	var free_run := DemoRunFactory.create_starting_run(57)
	free_run.inventory.create_item(&"item.bone_bell")
	BOT.new(_config("nothing"), registry, 57).manage(free_run, simulator._new_report(_config("nothing"), free_run))
	_check(free_run.heroes[0].item_ids.size() == 1 and EquipmentService.get_unequipped_items(free_run).is_empty(), "Free event gear auto-equips even for No upgrades, matching Management.")
	var item_run := DemoRunFactory.create_starting_run(58)
	var cheap := registry.get_definition(&"item.bone_bell") as ItemDefinition
	var expensive: ItemDefinition
	for definition in registry.definitions.values():
		if definition is ItemDefinition and definition.price > cheap.price and definition.is_compatible_with_hero(registry.get_definition(item_run.heroes[0].definition_id)):
			expensive = definition
			break
	_check(expensive != null, "Gear fixture has a compatible upgrade.")
	if expensive != null:
		for slot in HeroState.MAX_ITEM_SLOTS:
			EquipmentService.equip_or_swap(item_run, &"hero", 0, slot, item_run.inventory.create_item(cheap.id), registry)
		item_run.gold = expensive.price
		item_run.market.offers.assign([_offer(&"hero_item", expensive.id, expensive.price)])
		var item_report := simulator._new_report(_config("one_hero"), item_run)
		BOT.new(_config("one_hero"), registry, 58).manage(item_run, item_report)
		_check(item_run.heroes[0].item_ids.size() == 6 and item_run.inventory.items.size() == 6 and item_run.gold == cheap.sell_price and item_report.gold_from_sales == cheap.sell_price, "Full-gear upgrades sell an old item and buy into a free slot, without spare inventory.")
	var recruits := DemoRunFactory.create_starting_run(59)
	recruits.unlocked_job_ids.append(job.id)
	recruits.job_capacities[String(job.id)] = 1
	for soldier in recruits.soldiers:
		soldier.veterancy_xp = 49
	recruits.soldiers[1].veterancy_xp = 2
	bot._organize_army(recruits)
	_check(recruits.soldiers[1].current_job_id == job.id and recruits.soldiers[0].veterancy_xp == 49, "Job changes reset the least invested recruit's XP rather than throwing away veteran XP.")

func _offer(kind: StringName, id: StringName, price: int, job: StringName = &"") -> MarketOffer:
	var offer := MarketOffer.new()
	offer.offer_id = "lab-%s" % id
	offer.offer_type = kind
	offer.content_id = id
	offer.price = price
	offer.target_type = &"hero" if kind == &"hero_item" else &"job"
	if not job.is_empty():
		offer.target_id = String(job)
		offer.allowed_job_ids.assign([job])
	return offer

func _test_execution_order() -> void:
	var fixture := _completed(true)
	fixture.run.pending_hero_ability_reward.queue_level_ups("hero-00", 1)
	var before: Dictionary = fixture.run.to_dictionary()
	var bot := BOT.new(_config("army"), registry, 2201)
	var rng_before: int = bot.rng.state
	bot.resolve_pending(fixture.run)
	_check(fixture.run.to_dictionary() == before and bot.rng.state == rng_before, "Deferred Boss offers do not resolve or consume RNG before mandatory Execution.")
	_check(bot.execution_target(fixture.run) == ExecutionService.strongest_hero_id(fixture.run, registry), "All styles execute the actual strongest Hero.")

func _test_options() -> void:
	var configs := BATCH.new(registry).build_configs({"styles": "army,one_job,two_jobs", "runs": 1, "rewards": "false", "reward_budget": 30})
	_check(configs.size() == 3 and configs.all(func(config: Dictionary) -> bool: return not config.reward_soldiers and config.reward_budget_percent == 30), "CLI/worker configs retain reward controls.")
	var lab = load("res://tools/balance/run_sim/balance_lab.tscn").instantiate()
	root.add_child(lab)
	lab.rewards_box.button_pressed = false
	lab.reward_budget_spin.value = 35
	var options: Dictionary = lab._options()
	_check(options.rewards == "false" and options.reward_budget == 35, "Balance Lab UI exposes the same reward controls.")
	lab.free()

func _test_runs_and_parallel_reports() -> void:
	var configs := BATCH.new(registry).build_configs({"styles": "army,two_jobs", "runs": 1, "seed": 1000, "jobs": "fixed", "reward_budget": 50})
	var sequential: Array[Dictionary] = []
	for config in configs:
		var report: Dictionary = await simulator.simulate_run(config)
		_check(report.error.is_empty(), "A real whole run completes without simulator errors.")
		var gold := 0
		var xp := 0
		var count := 0
		for battle in report.battles:
			gold += int(battle.reward_gold)
			xp += int(battle.reward_xp)
			count += battle.unit_rewards.size()
			_check(battle.gold_after == battle.gold_after_battle - battle.reward_gold, "Battle Gold includes the actual paid XP expenses.")
		_check(gold == report.spent.unit_rewards and xp == report.reward_xp and count == report.rewarded_soldiers, "Run and battle reward accounting agree.")
		sequential.append(report)
	var workers := PARALLEL.new()
	_check(workers.start(configs, 2) == OK, "Parallel simulation starts.")
	var deadline := Time.get_ticks_msec() + 180000
	while workers.is_running() and Time.get_ticks_msec() < deadline:
		await create_timer(0.2).timeout
	if workers.is_running():
		workers.stop()
	var parallel := workers.collect()
	_check(parallel == sequential, "Worker processes reproduce the same battles, rewards, Gold, XP and ranks as one process.")
	workers.cleanup()
	var folder := "user://tests/balance-lab-%d" % Time.get_ticks_usec()
	var paths := REPORT.write(sequential, folder, registry)
	var json := JSON.parse_string(FileAccess.get_file_as_string(paths.json)) as Dictionary
	_check(json.balance.unit_reward_cost == simulator.progression.unit_reward_cost and json.summary.styles.army.has("reward_xp"), "JSON reports include current balance parameters and reward totals.")
	_check(FileAccess.get_file_as_string(paths.csv).contains("spent_unit_rewards"), "CSV reports expose reward spending.")
	_check(FileAccess.get_file_as_string(paths.html).contains("Soldier XP reward receipts"), "HTML reports expose the individual reward receipts.")
	for path in paths.values():
		DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(folder))

func _check(condition: bool, message: String) -> void:
	if not condition:
		failures += 1
		push_error(message)
