extends RefCounted
## Per-combatant state. JobBuildState is shared; timers and counters never are.

var owner
var passives: Dictionary = {}
var seen_targets: Dictionary = {}
var hit_count := 0
var rush_percent := 0.0
var rush_ability: StringName
var double_summon := false
var double_power := 1.0
var double_ability: StringName
var immortal_remaining := 0.0
var immortal_zero_seen := false
var immortal_source
var immortal_ability: StringName
var damage_history: Array[Dictionary] = []
var summon_hp_bonus := 0.0
var summon_damage_bonus := 0.0


func setup(unit) -> void:
	owner = unit


func register(effect: JobItemEffect, ability: AbilityDefinition) -> void:
	passives[effect.mechanic] = {"effect": effect, "ability": ability, "p": effect.parameters}
	if effect.mechanic == &"recent_damage_burst":
		owner.start_ability_cooldown(ability)


func _entry(key: StringName) -> Dictionary:
	return passives.get(key, {})


func _friends(radius := INF, same_job := false, center := Vector2.INF, include_self := false) -> Array:
	var result: Array = []
	var origin: Vector2 = owner.position if center == Vector2.INF else center
	for other in owner.session.combatants:
		if (other == owner and not include_self) or not other.is_targetable() or other.snapshot.team != owner.snapshot.team:
			continue
		if same_job and other.snapshot.job_id != owner.snapshot.job_id:
			continue
		if other.position.distance_squared_to(origin) <= radius * radius:
			result.append(other)
	return result


func _nearest_enemy(center: Vector2, radius := INF):
	var best = null
	var distance := radius * radius
	for other in owner.session.combatants:
		if not other.is_targetable() or other.snapshot.team == owner.snapshot.team:
			continue
		var squared: float = other.position.distance_squared_to(center)
		if squared < distance or (is_equal_approx(squared, distance) and (best == null or other.snapshot.runtime_id < best.snapshot.runtime_id)):
			best = other
			distance = squared
	return best


func _critical_ally(p: Dictionary):
	var best = null
	for other in _friends(float(p.radius), false, Vector2.INF, true):
		if other.job_items.immortal_remaining > 0:
			continue
		var ratio: float = other.current_hp / maxf(other.get_effective_stat(&"max_hp"), 1)
		if ratio >= float(p.threshold):
			continue
		if best == null or ratio < best.current_hp / maxf(best.get_effective_stat(&"max_hp"), 1) or (is_equal_approx(ratio, best.current_hp / maxf(best.get_effective_stat(&"max_hp"), 1)) and other.snapshot.runtime_id < best.snapshot.runtime_id):
			best = other
	return best


func _armor_target():
	var candidates := _friends(INF, true)
	if candidates.is_empty():
		return owner
	candidates.sort_custom(func(a,b) -> bool:
		var da: float = a.position.distance_squared_to(owner.position)
		var db: float = b.position.distance_squared_to(owner.position)
		return da < db or (is_equal_approx(da, db) and a.snapshot.runtime_id < b.snapshot.runtime_id))
	return candidates[0]


func _taunt_target(p: Dictionary):
	var best = null
	for other in owner.session.combatants:
		if not other.is_targetable() or other.snapshot.team == owner.snapshot.team or other.target == owner or not is_instance_valid(other.target):
			continue
		if other.target.snapshot.team != owner.snapshot.team or other.position.distance_to(owner.position) > float(p.radius):
			continue
		if best == null or other.position.distance_squared_to(owner.position) < best.position.distance_squared_to(owner.position) or (is_equal_approx(other.position.distance_squared_to(owner.position), best.position.distance_squared_to(owner.position)) and other.snapshot.runtime_id < best.snapshot.runtime_id):
			best = other
	return best


func can_activate(effect: JobItemEffect, _ability: AbilityDefinition) -> bool:
	var p := effect.parameters
	match effect.mechanic:
		&"last_rush", &"low_hp_fury":
			return owner.current_hp / maxf(owner.get_effective_stat(&"max_hp"), 1) < float(p.threshold)
		&"ally_shield":
			return not _friends(float(p.radius), true).is_empty()
		&"deferred_death":
			return _critical_ally(p) != null
		&"armor_blessing":
			return owner.is_targetable()
		&"taunt_armor":
			return _taunt_target(p) != null
		&"root_retreat":
			return _nearest_enemy(owner.position, float(p.radius)) != null
		&"double_summon":
			return not double_summon and owner.session.has_two_summon_slots(owner)
	return true


func activate(effect: JobItemEffect, ability: AbilityDefinition) -> void:
	var p := effect.parameters
	match effect.mechanic:
		&"last_rush":
			var fallen := 0
			for data: Dictionary in owner.session.statistics.unit_stats.values():
				if int(data.team) == owner.items.home_team() and int(data.unit_kind) in [CombatUnitSnapshot.UnitKind.HERO, CombatUnitSnapshot.UnitKind.SOLDIER] and int(data.deaths) > 0:
					fallen += 1
			rush_percent = float(p.base_percent) + fallen * float(p.per_death_percent)
			rush_ability = ability.id
		&"ally_shield":
			var amount: float = owner.get_effective_stat(&"max_hp") * float(p.per_ally_percent) / 100.0 * _friends(float(p.radius), true).size()
			_grant_shield(owner, amount, ability.id, false)
		&"deferred_death":
			var ally = _critical_ally(p)
			if ally != null:
				ally.job_items.immortal_remaining = float(p.duration)
				ally.job_items.immortal_zero_seen = false
				ally.job_items.immortal_source = owner
				ally.job_items.immortal_ability = ability.id
				ally.add_runtime_status(ability.display_name, "Continues fighting at 0 HP; delayed death cannot be healed away.", "BUFF", float(p.duration), ability.id)
		&"armor_blessing":
			_armor_target().apply_status(p.status, owner, ability.id)
		&"taunt_armor":
			var enemy = _taunt_target(p)
			if enemy != null:
				enemy.set_forced_basic_target(owner, float(p.duration), ability.id)
				_add_modifier(owner, &"armor", float(p.armor), float(p.duration), ability.id, false)
		&"low_hp_fury":
			_add_modifier(owner, &"attack_speed", float(p.speed_percent), float(p.duration), ability.id, true)
			_add_modifier(owner, &"crit_chance", float(p.crit_percent), float(p.duration), ability.id, false)
		&"root_retreat":
			var enemy = _nearest_enemy(owner.position, float(p.radius))
			if enemy != null:
				enemy.apply_status(p.status, owner, ability.id)
				var direction: Vector2 = (owner.position - enemy.position).normalized()
				if direction.is_zero_approx(): direction = Vector2.LEFT if owner.snapshot.team == CombatUnitSnapshot.Team.PLAYER else Vector2.RIGHT
				if not owner.is_rooted():
					owner.position = owner.session.project_displacement(owner, owner.position + direction * float(p.retreat_distance))
		&"double_summon":
			double_summon = true
			double_power = float(p.power_percent) / 100.0
			double_ability = ability.id


func _add_modifier(target, stat: StringName, amount: float, duration: float, id: StringName, percent: bool) -> void:
	var modifier := StatModifier.new()
	modifier.stat = String(stat)
	modifier.operation = StatModifier.Operation.ADD_PERCENT if percent else StatModifier.Operation.ADD
	modifier.value = amount
	target.add_temporary_modifier(modifier, duration, owner, id, id)


func _grant_shield(target, amount: float, id: StringName, additive: bool) -> void:
	for shield in target.shields:
		if StringName(shield.ability_id) == id:
			shield.amount = float(shield.amount) + amount if additive else maxf(float(shield.amount), amount)
			shield.remaining = -1.0
			target.queue_redraw()
			return
	target.add_shield(amount, 0, owner, id, id)


func basic_damage(target, value: float) -> float:
	var entry := _entry(&"first_target_strike")
	if not entry.is_empty() and not seen_targets.has(target.snapshot.runtime_id):
		seen_targets[target.snapshot.runtime_id] = true
		value *= float(entry.p.percent) / 100.0
	entry = _entry(&"execute_bonus")
	if not entry.is_empty() and target.current_hp / maxf(target.get_effective_stat(&"max_hp"), 1) < float(entry.p.threshold):
		value *= 1.0 + float(entry.p.percent) / 100.0
	return value


func basic_penetration() -> float:
	var entry := _entry(&"basic_penetration")
	return float(entry.p.percent) if not entry.is_empty() else 0.0


func basic_damage_taken_multiplier() -> float:
	var entry := _entry(&"nearby_basic_reduction")
	if entry.is_empty(): return 1.0
	return maxf(0.0, 1.0 - float(entry.p.per_ally_percent) / 100.0 * _friends(float(entry.p.radius), true).size())


func knockback_multiplier() -> float:
	var entry := _entry(&"knockback_resistance")
	return maxf(0, 1.0 - float(entry.p.percent) / 100.0) if not entry.is_empty() else 1.0


func on_basic_hit(target, _amount: float) -> void:
	var entry := _entry(&"nth_hit_stun")
	if not entry.is_empty():
		hit_count += 1
		if hit_count >= int(entry.p.hits):
			hit_count = 0
			if target.is_targetable(): target.apply_status(entry.p.status, owner, entry.ability.id)
	entry = _entry(&"bleed_on_hit")
	if not entry.is_empty() and target.is_targetable(): target.apply_status(entry.p.status, owner, entry.ability.id)
	on_basic_impact(target)


func on_basic_impact(target) -> void:
	var entry := _entry(&"basic_splash")
	if not entry.is_empty():
		var impact: Vector2 = target.position
		var damage: float = owner.get_effective_stat(&"damage") * float(entry.p.percent) / 100.0
		for other in owner.session.combatants:
			if other != target and other.snapshot.team != owner.snapshot.team and other.is_targetable() and other.position.distance_to(impact) <= float(entry.p.radius):
				other.take_damage(damage, owner, entry.ability.id, entry.ability.id, false, false)


func on_heal(target, requested: float, healed: float, secondary: bool) -> void:
	var entry := _entry(&"overheal_shield")
	if not entry.is_empty() and requested > healed:
		_grant_shield(target, (requested - healed) * float(entry.p.percent) / 100.0, entry.ability.id, true)
	entry = _entry(&"healing_damage")
	if not entry.is_empty() and healed > 0:
		var enemy = _nearest_enemy(target.position)
		if enemy != null: enemy.take_damage(healed * float(entry.p.percent) / 100.0, owner, entry.ability.id, entry.ability.id, false, false)
	entry = _entry(&"heal_echo")
	if not entry.is_empty() and healed > 0 and not secondary:
		var best = null
		for ally in _friends(float(entry.p.radius), false, target.position, true):
			if ally == target or ally.current_hp >= ally.get_effective_stat(&"max_hp"): continue
			if best == null or ally.current_hp / ally.get_effective_stat(&"max_hp") < best.current_hp / best.get_effective_stat(&"max_hp") or (is_equal_approx(ally.current_hp / ally.get_effective_stat(&"max_hp"), best.current_hp / best.get_effective_stat(&"max_hp")) and ally.snapshot.runtime_id < best.snapshot.runtime_id): best = ally
		if best != null: best.receive_healing(healed * float(entry.p.percent) / 100.0, owner, entry.ability.id, entry.ability.id, true)


func on_damage(amount: float) -> void:
	if passives.has(&"recent_damage_burst") and amount > 0:
		damage_history.append({"time": owner.session.elapsed_time, "amount": amount})


func defer_death() -> bool:
	if immortal_remaining <= 0: return false
	immortal_zero_seen = true
	return true


func settle_deferred_death() -> void:
	if immortal_zero_seen and owner.state != Combatant.State.DEAD:
		immortal_zero_seen = false
		immortal_remaining = 0
		owner.force_die(null, immortal_ability)


func update(delta: float) -> void:
	if immortal_remaining > 0:
		immortal_remaining = maxf(0, immortal_remaining - delta)
		if immortal_remaining <= 0: settle_deferred_death()
	if not owner.is_alive(): return
	refresh_summon_stats()
	var entry := _entry(&"recent_damage_burst")
	if not entry.is_empty():
		while not damage_history.is_empty() and float(damage_history[0].time) < owner.session.elapsed_time - float(entry.p.window) - 0.000001:
			damage_history.pop_front()
		if float(owner.ability_cooldowns.get(entry.ability.id, 0)) <= 0:
			var amount := 0.0
			for hit in damage_history: amount += float(hit.amount)
			owner.start_ability_cooldown(entry.ability)
			if amount > 0:
				owner.session.record_ability_used(owner, owner, entry.ability.id)
				owner.session.damage_enemies_in_radius(owner, float(entry.p.radius), amount * float(entry.p.percent) / 100.0, entry.ability.id, entry.ability.id, false)


func modify_stat(stat: StringName, value: float, entries) -> float:
	var before := value
	var label := ""
	if stat == &"damage":
		value = (value + summon_damage_bonus) * (1.0 + rush_percent / 100.0)
		if entries != null: label = owner._ability_source_name(passives[&"summon_siphon"].ability.id, "Shared summons") if passives.has(&"summon_siphon") else owner._ability_source_name(rush_ability, "Shared Job buff")
	elif stat == &"max_hp":
		value += summon_hp_bonus
		if entries != null and passives.has(&"summon_siphon"): label = owner._ability_source_name(passives[&"summon_siphon"].ability.id, "Shared summons")
	elif stat == &"armor" and passives.has(&"damage_to_armor"):
		value += owner.get_effective_stat(&"damage") * float(passives[&"damage_to_armor"].p.percent) / 100.0
		if entries != null: label = owner._ability_source_name(passives[&"damage_to_armor"].ability.id, "Damage to armor")
	if entries != null and not is_equal_approx(before, value): owner._record_stat_step(entries, label, &"add", value - before, before, value)
	return value


func enhance_summon_snapshot(snapshot, power := 1.0, apply_vitality := true) -> void:
	var entry := _entry(&"summon_vitality")
	if apply_vitality and not entry.is_empty():
		var multiplier := 1.0 + float(entry.p.percent) / 100.0
		var before: float = snapshot.stats.max_hp
		snapshot.stats.max_hp *= multiplier
		snapshot.stats.record_change(&"max_hp", "Item: "+entry.ability.display_name, &"multiply", multiplier, before, snapshot.stats.max_hp)
	if not is_equal_approx(power, 1):
		for stat in [&"max_hp", &"damage"]:
			var before := float(snapshot.stats.get(stat))
			snapshot.stats.set(stat, before * power)
			snapshot.stats.record_change(stat, owner._ability_source_name(double_ability, "Double summon"), &"multiply", power, before, before * power)


func refresh_summon_stats() -> void:
	var entry := _entry(&"summon_siphon")
	if entry.is_empty(): return
	var hp := 0.0
	var damage := 0.0
	for other in owner.session._owned_living_summons(owner.snapshot.runtime_id):
		hp += other.get_effective_stat(&"max_hp")
		damage += other.get_effective_stat(&"damage")
	var old := summon_hp_bonus
	summon_hp_bonus = hp * float(entry.p.percent) / 100.0
	summon_damage_bonus = damage * float(entry.p.percent) / 100.0
	if owner.current_hp > 0:
		owner.current_hp = minf(owner.current_hp + maxf(0, summon_hp_bonus - old), owner.get_effective_stat(&"max_hp"))


func on_summon_died(victim) -> void:
	refresh_summon_stats()
	var entry := _entry(&"summon_death_heal")
	if entry.is_empty() or not owner.is_targetable() or String(victim.last_effect_id).begins_with("summon.") or float(owner.ability_cooldowns.get(entry.ability.id, 0)) > 0: return
	owner.start_ability_cooldown(entry.ability)
	owner.receive_healing(owner.get_effective_stat(&"max_hp") * float(entry.p.percent) / 100.0, owner, entry.ability.id, entry.ability.id)
