extends SceneTree
## Targeted synthetic actions, not a full battle / Balance Lab simulation.
const SESSION := preload("res://combat/combat_session.tscn")
const JOBS := preload("res://data/runtime/job_item_service.gd")
const MANAGEMENT := preload("res://ui/management/management.tscn")
var registry: Node
var failures := 0


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	registry = root.get_node("ContentRegistry")
	_test_content_and_shared_purchase()
	_test_damage_and_control()
	_test_healing_and_death()
	_test_active_buffs()
	_test_specialized_effects()
	_test_summons()
	await _test_ui()
	await process_frame
	if failures == 0: print("Job items passed: all 24 definitions, shared purchase/sale/save, Hero rejection, independent timers, basic effects, unlimited timed stacks, healing without recursion, guaranteed delayed death and battle-end losses, summons/merging, and actual Management slots.")
	quit(1 if failures else 0)


func _item(job: String, slug: String) -> ItemDefinition:
	return registry.get_definition(StringName("item.job_"+job+"_"+slug)) as ItemDefinition


func _ability(job: String, slug: String) -> AbilityDefinition:
	return registry.get_definition(_item(job,slug).ability_ids[0]) as AbilityDefinition


func _unit(id: String, job := "warrior", enemy := false, abilities: Array[AbilityDefinition] = []) -> CombatUnitSnapshot:
	var unit := CombatUnitSnapshot.new()
	unit.runtime_id = id
	unit.definition_id = &"test.job_item"
	unit.display_name = id
	# No mid-battle Soldier rank-ups in isolated HP/damage assertions.
	unit.unit_kind = CombatUnitSnapshot.UnitKind.ENEMY if enemy else CombatUnitSnapshot.UnitKind.HERO
	unit.team = CombatUnitSnapshot.Team.ENEMY if enemy else CombatUnitSnapshot.Team.PLAYER
	unit.job_id = StringName("job."+job)
	unit.stats.max_hp = 1000
	unit.stats.damage = 100
	unit.stats.attack_speed = 1
	unit.stats.movement_speed = 100
	unit.stats.attack_range = 120
	unit.abilities = abilities
	return unit


func _session(players: Array[CombatUnitSnapshot], enemies: Array[CombatUnitSnapshot] = []) -> CombatSession:
	if enemies.is_empty(): enemies.append(_unit("enemy","warrior",true))
	var session: CombatSession = SESSION.instantiate()
	session.vfx_enabled = false
	session.set_anchors_preset(Control.PRESET_TOP_LEFT)
	session.size = Vector2(1200,700)
	root.add_child(session)
	session.setup(players,enemies,471134)
	var index := 0
	for unit in session.combatants:
		unit.set_simulation_active(false)
		unit.damage_knockback_distance = 0
		unit.position = Vector2(400+index*20,350)
		index += 1
	return session


func _offer(item: ItemDefinition) -> MarketOffer:
	var offer := MarketOffer.new()
	offer.offer_id = "test-"+String(item.id)
	offer.offer_type = &"job_item"
	offer.content_id = item.id
	offer.target_type = &"job"
	offer.target_id = String(item.allowed_job_ids[0])
	offer.allowed_job_ids = item.allowed_job_ids.duplicate()
	offer.price = item.price
	return offer


func _test_content_and_shared_purchase() -> void:
	var count := 0
	for definition in registry.definitions.values():
		if definition is ItemDefinition and definition.is_job_item():
			count += 1
			_check(not definition.is_compatible_with_hero(registry.get_definition(&"hero.test_vanguard")), "Job item rejects Hero equipment")
			var ability := registry.get_definition(definition.ability_ids[0]) as AbilityDefinition
			_check(not AbilityText.plain(ability).contains("{"), "Every Job ability description resolves its data tokens")
	_check(count==24 and registry.validation_errors.is_empty(), "All 24 Job items register with valid content")
	_check(AbilityText.plain(_ability("militia","harvest_hook_spear")).contains("Every 4 basic attacks") and AbilityText.plain(_ability("archer","grave_watchers_lens")).contains("50%"),"Dictionary-backed effect parameters render actual nonzero numbers")
	var run := DemoRunFactory.create_starting_run(71717)
	run.gold = 3000
	var spear := _item("militia","harvest_hook_spear")
	var armor := _item("militia","village_watch_gambeson")
	var before := CombatSnapshotBuilder.build_player_army(run,registry)[3].stats.attack_speed
	for item in [spear,armor]:
		var offer := _offer(item)
		run.market.offers.assign([offer])
		_check(MarketService.buy_offer(run,offer.offer_id,registry).ok, "A shared item purchases once")
	var build := JOBS.build(run,&"job.militia")
	_check(build.item_ids.size()==2 and run.inventory.items.is_empty(), "Two shared definition slots, no personal Soldier copies or Hero inventory pollution")
	var snapshots := CombatSnapshotBuilder.build_player_army(run,registry)
	for snapshot in snapshots:
		if snapshot.unit_kind==CombatUnitSnapshot.UnitKind.SOLDIER:
			_check(is_equal_approx(snapshot.stats.attack_speed,before*1.18) and snapshot.equipped_item_definition_ids.size()==2, "Every Soldier receives the shared gear")
		else: _check(snapshot.equipped_item_definition_ids.is_empty(),"Heroes receive no shared Job gear")
	var extra := SoldierState.new()
	extra.unique_id = "new-recruit"
	_check(is_equal_approx(CombatSnapshotBuilder.build_soldier(extra,build,registry).stats.attack_speed,before*1.18),"A future recruit inherits shared gear")
	var growth_session := _session([CombatSnapshotBuilder.build_soldier(extra,build,registry)])
	var combatant := growth_session.get_combatant_by_runtime_id(extra.unique_id)
	combatant.gain_veterancy_level(registry.get_definition(&"progression.demo"))
	extra.veterancy_level += 1
	var rebuilt := CombatSnapshotBuilder.build_soldier(extra,build,registry)
	_check(is_equal_approx(combatant.snapshot.stats.attack_speed,rebuilt.stats.attack_speed) and is_equal_approx(combatant.snapshot.stats.armor,rebuilt.stats.armor),"Mid-battle rank-ups preserve flat equipment and match next-battle shared item stats")
	growth_session.free()
	var blocked := _offer(_item("militia","field_kettle"))
	run.market.offers.assign([blocked])
	var state := run.to_dictionary()
	_check(not MarketService.buy_offer(run,blocked.offer_id,registry).ok and run.to_dictionary()==state,"A full Job rejects another purchase atomically")
	var directory := "user://tests/job-items-%d" % Time.get_ticks_usec()
	var manager := SaveManager.new(directory)
	_check(manager.save_run(run,registry).ok,"Shared equipment passes real save validation")
	var loaded := manager.load_run(registry)
	_check(loaded.ok and JOBS.build(loaded.run_state,&"job.militia").item_ids==build.item_ids,"Shared gear survives actual JSON Save/Load")
	manager.delete_save()
	var gold := run.gold
	var sold := ArmyBuildService.perform_drop(run,{"source":&"job_item","job_id":&"job.militia","item_id":spear.id,"slot_index":0},{"target":&"sell"},registry)
	_check(sold.ok and run.gold==gold+spear.sell_price and JOBS.build(run,&"job.militia").item_ids.size()==1,"Selling removes one shared item and pays once")
	var bot := SimBot.new({"style":"army"},registry,71717)
	_check(bot._offer_score(run,_offer(spear))>0,"Army bot recognizes shared Job equipment, including Militia")
	var old := run.to_dictionary()
	for data in old.job_builds: data.erase("item_ids")
	_check(JOBS.build(RunState.from_dictionary(old),&"job.militia").item_ids.is_empty(),"Old saves default to empty Job item slots")


func _test_damage_and_control() -> void:
	var lens := _ability("archer","grave_watchers_lens")
	var session := _session([_unit("archer","archer",false,[lens])])
	var archer := session.get_combatant_by_runtime_id("archer")
	var enemy := session.get_combatant_by_runtime_id("enemy")
	enemy.snapshot.stats.armor = 100
	_check(is_equal_approx(enemy.take_damage(100,archer),100.0*100/150),"Every ordinary hit ignores 50% armor")
	_check(is_equal_approx(enemy.take_damage(100,archer,&"ability.test",&"effect.test"),50),"Lens does not grant ability armor penetration")
	session.free()
	var duelist := _ability("warrior","judicial_duel_gauntlet")
	session = _session([_unit("fighter","warrior",false,[duelist])])
	var fighter := session.get_combatant_by_runtime_id("fighter")
	enemy = session.get_combatant_by_runtime_id("enemy")
	fighter.snapshot.stats.crit_chance = 100
	_check(enemy.take_damage(100,fighter)==500 and enemy.take_damage(100,fighter)==200,"250% opening damage multiplies with a critical strike and only applies once to that enemy")
	session.free()
	var spear := _ability("militia","harvest_hook_spear")
	session = _session([_unit("m1","militia",false,[spear]),_unit("m2","militia",false,[spear])])
	var m1 := session.get_combatant_by_runtime_id("m1")
	var m2 := session.get_combatant_by_runtime_id("m2")
	enemy = session.get_combatant_by_runtime_id("enemy")
	for hit in 3: m1.record_successful_basic_hit(enemy,1)
	_check(not enemy.is_stunned(),"Fourth-hit stun does not trigger early")
	m1.record_successful_basic_hit(enemy,1)
	_check(enemy.is_stunned() and m2.job_items.hit_count==0,"Stun counter belongs to each individual Soldier")
	enemy._update_runtime(1.01)
	_check(not enemy.is_stunned(),"Russian prose's one-second stun overrides stale 1.5-second parameter")
	session.free()
	var bleed := _ability("warrior","executioners_serrated_cleaver")
	session = _session([_unit("fighter","warrior",false,[bleed])])
	fighter = session.get_combatant_by_runtime_id("fighter")
	enemy = session.get_combatant_by_runtime_id("enemy")
	fighter.record_successful_basic_hit(enemy,1)
	enemy._update_runtime(1)
	fighter.record_successful_basic_hit(enemy,1)
	enemy._update_runtime(3)
	_check(enemy.statuses[0].stacks==1,"Bleed applications expire independently")
	enemy._update_runtime(1)
	_check(enemy.current_hp==968 and enemy.statuses.is_empty(),"Each unlimited bleed stack deals four ticks of four damage")
	for hit in 30: fighter.record_successful_basic_hit(enemy,1)
	_check(enemy.statuses[0].stacks==30,"Bleeding has no artificial stack cap")
	session.free()
	var splash := _ability("archer","clay_tipped_quiver")
	session = _session([_unit("archer","archer",false,[splash])],[_unit("primary","warrior",true),_unit("secondary","warrior",true)])
	archer = session.get_combatant_by_runtime_id("archer")
	var primary := session.get_combatant_by_runtime_id("primary")
	var secondary := session.get_combatant_by_runtime_id("secondary")
	for hit in 2:
		var dealt := primary.take_damage(100, archer)
		archer.record_successful_basic_hit(primary, dealt)
	_check(primary.current_hp==800 and secondary.current_hp==930,"Every real arrow impact splashes once, excluding the primary and without a cooldown")
	session.free()


func _test_healing_and_death() -> void:
	var echo := _ability("priest","iron_oath_gospel")
	var oil := _ability("priest","consecrated_oil_flask")
	var session := _session([_unit("priest","priest",false,[echo,oil]),_unit("ally"),_unit("other")])
	var priest := session.get_combatant_by_runtime_id("priest")
	var ally := session.get_combatant_by_runtime_id("ally")
	var other := session.get_combatant_by_runtime_id("other")
	var enemy := session.get_combatant_by_runtime_id("enemy")
	ally.current_hp = 700
	other.current_hp = 600
	ally.receive_healing(100,priest,&"ability.priest_heal",&"effect.test")
	_check(ally.current_hp==800 and other.current_hp==650,"Every heal echoes 50% once, without recursively healing the original target")
	_check(enemy.current_hp==925,"Healing damage uses 50% of actual primary and secondary healing")
	session.free()
	var censer := _ability("priest","quiet_prayer_censer")
	session = _session([_unit("priest","priest",false,[censer]),_unit("ally")])
	priest = session.get_combatant_by_runtime_id("priest")
	ally = session.get_combatant_by_runtime_id("ally")
	ally.current_hp = 990
	ally.receive_healing(100,priest,&"ability.priest_heal",&"effect.test")
	ally.receive_healing(1000,priest,&"ability.priest_heal",&"effect.test")
	_check(ally.shields.size()==1 and ally.shields[0].amount==1090 and ally.shields[0].remaining<0,"All overheal stacks into an uncapped permanent shield")
	session.free()
	var seal := _ability("priest","last_confession_seal")
	session = _session([_unit("priest","priest",false,[seal]),_unit("ally")])
	priest = session.get_combatant_by_runtime_id("priest")
	ally = session.get_combatant_by_runtime_id("ally")
	enemy = session.get_combatant_by_runtime_id("enemy")
	ally.current_hp = 200
	_check(priest._try_use_ability(),"Priest autonomously casts immortality on a critically wounded ally")
	ally.take_damage(500,enemy)
	_check(ally.current_hp==0 and ally.is_alive() and ally.is_targetable(),"Immortal zero-HP unit remains able to fight and receive healing")
	ally.receive_healing(100,priest,&"ability.priest_heal",&"effect.test")
	ally._update_runtime(10)
	_check(not ally.is_alive() and not bool(session.statistics.unit_stats.ally.alive),"Reaching zero guarantees death at expiry even after healing")
	session.free()
	session = _session([_unit("priest","priest",false,[seal]),_unit("ally")])
	priest = session.get_combatant_by_runtime_id("priest")
	ally = session.get_combatant_by_runtime_id("ally")
	enemy = session.get_combatant_by_runtime_id("enemy")
	ally.current_hp = 200
	priest._try_use_ability()
	ally.take_damage(500,enemy)
	ally.receive_healing(100,priest,&"ability.priest_heal",&"effect.test")
	session._finish_battle(&"player",false)
	_check(not bool(session.statistics.unit_stats.ally.alive),"Stopping combat cannot rescue a healed unit whose delayed death was armed")
	var run := DemoRunFactory.create_starting_run(98989)
	run.soldiers[0].unique_id = "ally"
	var data: Dictionary = session.statistics.unit_stats.ally
	data.unit_kind = CombatUnitSnapshot.UnitKind.SOLDIER
	data.definition_id = "job.militia"
	data.job_id = "job.militia"
	var encounter := registry.get_definition(run.selected_encounter_id) as EncounterDefinition
	var result := CombatResult.from_statistics("job-item-deferred-death",session.statistics,encounter,false,registry.get_definition(&"progression.demo"))
	run.run_phase = &"combat"
	_check(CombatResultApplicator.apply(result,run,registry) and run.soldiers.all(func(s: SoldierState) -> bool: return s.unique_id!="ally"),"Delayed death is a real permanent Soldier loss when results are applied")
	_check(not run.last_battle_rewards.units.has("ally"),"A delayed-death Soldier is not eligible for paid XP rewards")
	session.free()


func _test_active_buffs() -> void:
	var fury := _ability("warrior","penitents_harness")
	var session := _session([_unit("a","warrior",false,[fury]),_unit("b","warrior",false,[fury])])
	var a := session.get_combatant_by_runtime_id("a")
	var b := session.get_combatant_by_runtime_id("b")
	a.current_hp = 390
	b.current_hp = 390
	_check(a._try_use_ability() and a.get_effective_stat(&"attack_speed")==1.25 and a.get_effective_stat(&"crit_chance")==25,"Fury grants both authored attack speed and critical chance")
	_check(float(a.ability_cooldowns.get(fury.id,0))==24 and float(b.ability_cooldowns.get(fury.id,0))==0 and b._try_use_ability(),"Item cooldowns are individual, never shared by a Job")
	session.free()
	var horn := _ability("militia","village_elders_horn")
	session = _session([_unit("a","militia",false,[horn]),_unit("b","militia")])
	a = session.get_combatant_by_runtime_id("a")
	a._try_use_ability()
	_check(a.shields[0].amount==100 and a.shields[0].remaining<0 and float(a.ability_cooldowns[horn.id])==12,"Horn counts other Militia, gives 10% HP each and uses the clarified 12-second cooldown")
	session.free()
	var rush := _ability("militia","field_kettle")
	session = _session([_unit("a","militia",false,[rush]),_unit("b","militia")])
	a = session.get_combatant_by_runtime_id("a")
	a.current_hp = 300
	session.statistics.unit_stats.b.deaths = 1
	a._try_use_ability()
	_check(is_equal_approx(a.get_effective_stat(&"damage"),119),"Rush adds 12% plus 7% per fallen Hero/Soldier")
	a.job_items.activate(rush.effects[0],rush)
	_check(is_equal_approx(a.get_effective_stat(&"damage"),119),"Rush refreshes rather than multiplying itself")
	session.free()
	var blessing := _ability("shieldbearer","funeral_watch_lantern")
	session = _session([_unit("a","shieldbearer",false,[blessing]),_unit("b","shieldbearer")])
	a = session.get_combatant_by_runtime_id("a")
	b = session.get_combatant_by_runtime_id("b")
	for cast in 20: a.job_items.activate(blessing.effects[0],blessing)
	_check(b.get_effective_stat(&"armor")==200 and b.statuses[0].stacks==20,"Armor blessing has unlimited independent 15-second stacks")
	b._update_runtime(15)
	_check(b.get_effective_stat(&"armor")==0,"Armor stacks expire rather than refreshing each other forever")
	session.free()
	var conversion := _ability("warrior","grave_regiment_axe")
	session = _session([_unit("a","warrior",false,[conversion])])
	a = session.get_combatant_by_runtime_id("a")
	_check(a.get_effective_stat(&"armor")==50,"Axe converts 50% current damage to armor")
	a.snapshot.stats.damage = 200
	_check(a.get_effective_stat(&"armor")==100,"Damage-to-armor conversion follows current damage")
	session.free()
	var burst := _ability("shieldbearer","city_gate_shield")
	session = _session([_unit("a","shieldbearer",false,[burst])])
	a = session.get_combatant_by_runtime_id("a")
	var enemy := session.get_combatant_by_runtime_id("enemy")
	a.take_damage(100,enemy,&"ability.test",&"effect.test")
	session.elapsed_time = 8
	a._update_runtime(8)
	_check(enemy.current_hp==970,"Periodic burst deals 30% actual damage taken in the previous eight seconds")
	session.free()


func _test_summons() -> void:
	var native := registry.get_definition(&"ability.summoner_job_summon") as AbilityDefinition
	var whistle := _ability("summoner","marrow_whistle")
	var chalk := _ability("summoner","closed_circle_chalk")
	var siphon := _ability("summoner","otherworldly_beast_bridle")
	var session := _session([_unit("owner","summoner",false,[native,whistle,chalk,siphon])])
	var owner := session.get_combatant_by_runtime_id("owner")
	_check(owner._try_use_priority_summon() and owner.job_items.double_summon,"Whistle arms before the innate summon despite ability array order")
	_check(owner._try_use_priority_summon(),"Innate summon follows the preparation")
	var summons := session._owned_living_summons("owner")
	_check(summons.size()==2,"One innate summon creates two boosted creatures")
	if summons.size()==2:
		var effect := native.effects[0] as SummonEffect
		var base := CombatSnapshotBuilder.build_enemy(effect.summoned_unit,"baseline","baseline",registry)
		for unit in summons:
			_check(is_equal_approx(unit.get_effective_stat(&"max_hp"),base.stats.max_hp*1.3*1.2) and is_equal_approx(unit.get_effective_stat(&"damage"),base.stats.damage*1.3),"Whistle grants 130% HP/damage and Chalk adds 20% HP exactly once")
		_check(is_equal_approx(owner.get_effective_stat(&"max_hp"),1000+(summons[0].get_effective_stat(&"max_hp")+summons[1].get_effective_stat(&"max_hp"))*0.15),"Siphon adds 15% of each living owned summon's HP")
		_check(is_equal_approx(owner.get_effective_stat(&"damage"),100+(summons[0].get_effective_stat(&"damage")+summons[1].get_effective_stat(&"damage"))*0.15),"Siphon adds 15% of each living owned summon's damage")
		var total_hp := summons[0].get_effective_stat(&"max_hp")+summons[1].get_effective_stat(&"max_hp")
		var job := registry.get_definition(&"job.summoner") as JobDefinition
		var merge := registry.get_definition(job.available_ability_ids[0]) as AbilityDefinition
		var merge_effect := merge.effects[0] as SummonMergeEffect
		merge_effect.apply(owner,owner,merge)
		var living := session._owned_living_summons("owner")
		_check(living.size()==1 and is_equal_approx(living[0].get_effective_stat(&"max_hp"),total_hp*merge_effect.stat_multiplier),"Merging uses actual boosted summon stats without applying Chalk again")
		_check(is_equal_approx(owner.get_effective_stat(&"max_hp"),1000+living[0].get_effective_stat(&"max_hp")*0.15),"Siphon counts the merged creature, not its temporarily removed components")
	session.free()
	var ring := _ability("summoner","hungry_pact_ring")
	session = _session([_unit("owner","summoner",false,[native,ring])])
	owner = session.get_combatant_by_runtime_id("owner")
	owner.current_hp = 100
	owner._try_use_priority_summon()
	summons = session._owned_living_summons("owner")
	if not summons.is_empty():
		summons[0].force_die(session.get_combatant_by_runtime_id("enemy"),&"effect.test")
		_check(owner.current_hp==260 and float(owner.ability_cooldowns[ring.id])==3,"Actual summon death heals 16% of its owner's maximum HP on a personal three-second cooldown")
	session.free()


func _test_specialized_effects() -> void:
	var coat := _ability("militia","village_watch_gambeson")
	var session := _session([_unit("a","militia",false,[coat]),_unit("b","militia"),_unit("c","militia")])
	var a := session.get_combatant_by_runtime_id("a")
	var enemy := session.get_combatant_by_runtime_id("enemy")
	_check(is_equal_approx(a.take_damage(100,enemy),84),"Gambeson gains 8% basic damage reduction per other nearby Militia")
	_check(a.take_damage(100,enemy,&"ability.test",&"effect.test")==100,"Gambeson does not reduce ability damage")
	session.free()
	var greaves := _ability("shieldbearer","rooted_greaves")
	session = _session([_unit("a","shieldbearer",false,[greaves]),_unit("b")])
	a = session.get_combatant_by_runtime_id("a")
	var b := session.get_combatant_by_runtime_id("b")
	a.damage_knockback_distance = 24
	b.damage_knockback_distance = 24
	_check(is_equal_approx(a.damage_knockback_for(100),b.damage_knockback_for(100)*0.2),"Greaves reduce knockback by the authored 80%")
	session.free()
	var arrows := _ability("archer","raven_bone_arrows")
	session = _session([_unit("a","archer",false,[arrows])])
	a = session.get_combatant_by_runtime_id("a")
	enemy = session.get_combatant_by_runtime_id("enemy")
	enemy.current_hp = 290
	_check(enemy.take_damage(100,a)==130,"Finisher gives the authored 30% bonus below 30% HP")
	session.free()
	var chain := _ability("shieldbearer","last_redoubt_chain")
	session = _session([_unit("a","shieldbearer",false,[chain]),_unit("b")])
	a = session.get_combatant_by_runtime_id("a")
	b = session.get_combatant_by_runtime_id("b")
	enemy = session.get_combatant_by_runtime_id("enemy")
	enemy.target = b
	enemy._start_attack()
	a._try_use_ability()
	_check(a.get_effective_stat(&"armor")==50 and enemy.forced_basic_target==a and enemy.committed_attack_target==b,"Taunt grants 50 armor without redirecting an already committed enemy swing")
	a._update_runtime(3.01)
	_check(a.get_effective_stat(&"armor")==0,"Taunt's armor expires with its clarified three-second duration")
	session.free()
	var bandolier := _ability("archer","marsh_tracker_bandolier")
	session = _session([_unit("a","archer",false,[bandolier])])
	a = session.get_combatant_by_runtime_id("a")
	enemy = session.get_combatant_by_runtime_id("enemy")
	var start := a.position
	_check(a._try_use_ability() and enemy.is_rooted() and is_equal_approx(a.position.distance_to(start),50),"Bandolier roots a nearby enemy and makes a geometry-safe 50px retreat")
	session.free()


func _test_ui() -> void:
	var run := DemoRunFactory.create_starting_run(81818)
	run.gold = 1000
	var item := _item("militia","harvest_hook_spear")
	var offer := _offer(item)
	run.market.offers.assign([offer])
	var screen := MANAGEMENT.instantiate()
	root.add_child(screen)
	screen.setup(run)
	await process_frame
	screen._buy_market_offer(offer.offer_id)
	screen._select_unit("soldier",0)
	await process_frame
	var slots := screen.get_node("%EquipmentRows")
	_check(slots.get_child_count()==2 and slots.get_child(0).content_id==item.id and slots.get_child(0) is ManagementDropSlot,"Soldier inspector displays actual shared gear in two usable slots")
	_check(slots.get_child(0).target_payload.target==&"job_equipment" and slots.get_child(0).drag_payload.source==&"job_item","Shared slots use Job payloads, not personal Soldier/Hero inventory")
	screen.free()
	await process_frame


func _check(condition: bool, message: String) -> void:
	if not condition:
		failures += 1
		push_error(message)
