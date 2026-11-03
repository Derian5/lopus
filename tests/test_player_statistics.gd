extends SceneTree

const ANALYTICS := preload("res://data/runtime/run_analytics.gd")
const STORE := preload("res://data/runtime/career_statistics_store.gd")
const QUERY := preload("res://ui/management/statistics_query.gd")
const MANAGEMENT := preload("res://ui/management/management.tscn")
const MAIN := preload("res://main.gd")
var failures := 0
var registry: Node
var directory := ""


func _initialize() -> void:
	call_deferred("_run")


func _check(condition: bool, message: String) -> void:
	if not condition:
		failures += 1
		push_error(message)


func _run() -> void:
	registry = root.get_node("ContentRegistry")
	directory = "user://test-player-statistics-%d" % Time.get_ticks_usec()
	var run := _battle_fixture()
	_test_economy(run)
	_test_history(run)
	await _test_ui(run)
	_cleanup(directory)
	await process_frame
	if failures == 0:
		print("Player statistics passed: attribution, deduplication, economy staging, old saves, profile recovery, cohort/level denominators and Management tabs/tables/charts.")
	quit(1 if failures else 0)


func _battle_fixture() -> RunState:
	var run := DemoRunFactory.create_starting_run(923001)
	ANALYTICS.ensure(run)
	run.analytics["id"] = "player-statistics-fixture"
	run.analytics["started_at"] = 100
	var stats := CombatStatistics.new()
	var army := CombatSnapshotBuilder.build_player_army(run, registry)
	var hero_id := run.heroes[0].unique_id
	var ability_id := &"ability.item_lamp_of_penance"
	for snapshot in army:
		if snapshot.runtime_id == hero_id:
			var ability := (registry.get_definition(ability_id) as AbilityDefinition).duplicate() as AbilityDefinition
			ability.set_meta("hero_level", 2)
			snapshot.abilities.append(ability)
			snapshot.equipped_item_definition_ids.assign([&"item.lamp_of_penance", &"item.lamp_of_penance"])
		stats.register_unit(snapshot)
	var enemy := CombatUnitSnapshot.new()
	enemy.runtime_id = "statistics-enemy"
	enemy.team = CombatUnitSnapshot.Team.ENEMY
	enemy.unit_kind = CombatUnitSnapshot.UnitKind.ENEMY
	stats.register_unit(enemy)
	var summon := CombatUnitSnapshot.new()
	summon.runtime_id = "statistics-summon"
	summon.unit_kind = CombatUnitSnapshot.UnitKind.SUMMON
	summon.summoner_runtime_id = hero_id
	summon.summoning_ability_id = ability_id
	summon.summoner_contribution_percent = 50
	stats.register_unit(summon)
	stats.consume(CombatEvent.new(0, CombatEvent.DAMAGE_APPLIED, hero_id, enemy.runtime_id, ability_id, &"", 200))
	stats.consume(CombatEvent.new(0, CombatEvent.DAMAGE_APPLIED, summon.runtime_id, enemy.runtime_id, &"attack.basic", &"", 60))
	stats.consume(CombatEvent.new(0, CombatEvent.DAMAGE_APPLIED, enemy.runtime_id, hero_id, ability_id, &"", 100))
	stats.consume(CombatEvent.new(0, CombatEvent.HEALING_APPLIED, hero_id, hero_id, ability_id, &"", 40))
	stats.consume(CombatEvent.new(0, CombatEvent.ABILITY_USED, hero_id, "", ability_id))
	stats.consume(CombatEvent.new(0, CombatEvent.BATTLE_FINISHED, "player", "", &"", &"", 20))
	var encounter := registry.get_definition(run.selected_encounter_id) as EncounterDefinition
	var progression := registry.get_definition(&"progression.demo") as ProgressionDefinition
	var result := CombatResult.from_statistics("statistics-result", stats, encounter, false, progression)
	run.run_phase = &"combat"
	_check(CombatResultApplicator.apply(result, run, registry), "Fixture combat result applies")
	_check(not CombatResultApplicator.apply(result, run, registry), "Replay cannot count a battle twice")
	_check(run.analytics.battles.size() == 1 and run.analytics.legacy_battles == 0, "New tracked battle is not also counted as legacy")
	var a: Dictionary = run.analytics.entities.abilities[String(ability_id)]
	_check(is_equal_approx(float(a.damage), 230), "Ability damage includes weighted summons and excludes enemy casts")
	_check(is_equal_approx(float(a.healing), 40) and int(a.uses) == 1, "Ability effective healing and casts tracked")
	_check(int(a.battles) == 1 and int(a.battle_wins) == 1, "An ability counts one company battle")
	_check(int(run.analytics.entities.jobs["job.militia"].battles) == 1, "Ten Soldiers are one Job battle exposure")
	var item: Dictionary = run.analytics.entities.items["item.lamp_of_penance"]
	_check(int(item.units) == 2 and int(item.battles) == 1 and is_equal_approx(float(item.damage), 230), "Duplicate items do not multiply battle samples or attributed effects")
	run.run_phase = &"management"
	return run


func _test_economy(run: RunState) -> void:
	run.gold = 10000
	var offer := MarketOffer.new()
	offer.offer_id = "statistics-purchase"
	offer.offer_type = &"hero_item"
	offer.target_type = &"hero"
	offer.content_id = &"item.lamp_of_penance"
	offer.price = 180
	run.market.offers.append(offer)
	_check(MarketService.buy_offer(run, offer.offer_id, registry).ok, "Real purchase succeeds")
	_check(int(run.analytics.spent.hero_items) == 180, "Real purchase records the mechanic's Gold")
	var before := run.analytics.duplicate(true)
	_check(not MarketService.buy_offer(run, offer.offer_id, registry).ok and run.analytics == before, "Failed purchase records nothing")
	var source := {"source": &"inventory_item", "instance_id": run.inventory.items[-1].instance_id}
	var sold := ArmyBuildService.perform_drop(run, source, {"target": &"sell"}, registry)
	_check(sold.ok and int(run.analytics.income.get("sales", 0)) > 0, "Staged sell commits telemetry with the build")
	var staged := RunState.from_dictionary(run.to_dictionary())
	ANALYTICS.spend(staged, "unit_rewards", 50)
	_check(not run.analytics.spent.has("unit_rewards"), "Unpublished staged transaction cannot affect the original journal")
	var restored := RunState.from_dictionary(run.to_dictionary())
	_check(restored.analytics == run.analytics, "Journal survives a save dictionary round trip")
	var legacy := run.to_dictionary()
	legacy.erase("analytics")
	var old := RunState.from_dictionary(legacy)
	ANALYTICS.ensure(old)
	_check(int(old.analytics.legacy_battles) == 1 and old.analytics.battles.is_empty(), "Old saves retain totals without inventing detailed battles")


func _test_history(run: RunState) -> void:
	var saves := SaveManager.new(directory.path_join("saves"))
	_check(RunCycleService.prepare_next_choice(run, registry).ok, "Fixture reaches the next real preparation checkpoint")
	var saved := saves.save_run(run, registry)
	_check(saved.ok, "Detailed journal passes real save validation: " + String(saved.get("message", "")))
	var loaded := saves.load_run(registry)
	_check(loaded.ok and loaded.run_state.analytics == JSON.parse_string(JSON.stringify(run.analytics)), "Actual JSON autosave restores the journal: " + String(loaded.get("message", "")))
	var store := STORE.new(directory)
	_check(store.checkpoint(run) == OK and store.checkpoint(run) == OK, "Profile writes and replaces the run checkpoint")
	_check(store.records().size() == 1, "Autosaves are not extra run samples")
	var next := RunState.from_dictionary(run.to_dictionary())
	next.analytics["id"] = "next-player-run"
	next.analytics["started_at"] = 200
	_check(store.checkpoint(next, true) == OK, "New run preserves and closes prior unfinished attempts")
	var records: Array[Dictionary] = store.records()
	_check(records.size() == 2 and records[0].status == "abandoned" and records[1].status == "active", "Leaving menu is resumable; a replaced run is abandoned")
	var summary := QUERY.summarize(records)
	_check(summary.runs == 2 and summary.ended == 1 and summary.clears == 0, "Active runs are excluded from the clear-rate denominator")
	_check(QUERY.matches(records[0], String(run.heroes[0].definition_id), "job.militia"), "Hero / Job cohort filters find matching runs")
	var levels: Dictionary = summary.entities.abilities["ability.item_lamp_of_penance"].levels
	_check(int(levels["2"].battles) == 2 and int(levels["2"].runs) == 2 and int(levels["2"].ended) == 1, "Level-specific battle and run denominators remain distinct")
	var path := directory.path_join(String(next.analytics.id).sha256_text() + ".json")
	_check(store.checkpoint(next) == OK, "Profile keeps a recovery generation")
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_string("damaged")
	file.close()
	_check(store.records().size() == 2, "History falls back to the previous readable generation")
	_check(store.checkpoint(next) == OK, "A valid backup permits recovery without losing the run")


func _test_ui(run: RunState) -> void:
	var screen := MANAGEMENT.instantiate()
	root.add_child(screen)
	screen.statistics_directory = directory
	screen.setup(run)
	await process_frame
	screen.set_statistics_view()
	_check(screen.get_node("%StatisticsViewTab").button_pressed and screen.get_node("%StatisticsPanel").visible and not screen.get_node("Page/Layout/ColumnsScroll").visible, "Statistics is a full-width third Management view")
	var panel = screen.get_node("%StatisticsPanel")
	_check(panel.content.get_child_count() >= 3, "Current-run overview builds its cards and charts")
	panel.scope.select(1)
	for section in 8:
		panel._set_section(section)
		await process_frame
		if section == 4:
			var ids := {}
			for row: Dictionary in panel.table_rows:
				ids[String(row.id)] = true
			for definition in registry.definitions.values():
				if definition is JobDefinition:
					for id in definition.innate_ability_ids + definition.available_ability_ids:
						_check(ids.has(String(id)), "Unpurchased Job skill is present in the ability index: " + String(id))
		if section not in [0]:
			_check(panel.table != null and panel.table.get_root() != null, "Section %d has a populated table" % section)
			panel._sort_table(1, MOUSE_BUTTON_LEFT)
			panel._sort_table(1, MOUSE_BUTTON_LEFT)
			var item: TreeItem = panel.table.get_root().get_first_child()
			if item != null and item.get_metadata(0) is Dictionary:
				item.select(0)
				if section in [1, 2, 3, 4, 5]:
					panel._show_entity(["", "heroes", "jobs", "items", "abilities", "encounters"][section])
				elif section == 7:
					panel._show_history()
	panel._set_section(4)
	panel.level_filter.select(2)
	panel._rebuild()
	panel.search.text = "no-content-matches-this-search"
	panel._rebuild()
	_check(panel.table_rows.is_empty(), "Search has a safe empty state")
	screen.set_field_view(false)
	_check(not panel.visible and screen.get_node("%ArmyViewTab").button_pressed, "Army restores its original layout")
	screen.set_field_view(true)
	_check(screen.get_node("%BattlefieldCard").visible and not panel.visible, "Battlefield remains available")
	screen.queue_free()
	await process_frame


func _cleanup(path: String) -> void:
	var folder := DirAccess.open(path)
	if folder == null:
		return
	for file in folder.get_files():
		folder.remove(file)
	for child in folder.get_directories():
		_cleanup(path.path_join(child))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
