extends SceneTree
## Read-only export through Godot so Resource defaults, references and ability
## description templates are resolved by the actual game, not a .tres parser.

var status_resources: Dictionary = {}


func _initialize() -> void:
	call_deferred("_export")


func _export() -> void:
	var output := "user://content_catalog.json"
	var args := OS.get_cmdline_user_args()
	for index in args.size():
		if args[index] == "--out" and index + 1 < args.size():
			output = args[index + 1]
	var registry := root.get_node("ContentRegistry")
	var definitions: Array = registry.definitions.values()
	definitions.sort_custom(func(a: ContentDefinition, b: ContentDefinition) -> bool: return String(a.id) < String(b.id))
	var data := {"generated_at": Time.get_datetime_string_from_system(), "engine": Engine.get_version_info().string,
		"game_version": ProjectSettings.get_setting("application/config/version", ""),
		"items": [], "abilities": [], "actors": [], "statuses": [], "validation_errors": Array(registry.validation_errors)}
	for definition in definitions:
		if definition is ItemDefinition:
			var item := definition as ItemDefinition
			var modifiers: Array = []
			for modifier in item.passive_effects:
				modifiers.append({"stat": modifier.stat, "operation": modifier.operation, "value": modifier.value, "text": modifier.display_text()})
			data.items.append({"id": String(item.id), "name": item.display_name, "description": item.description,
				"category": ItemDefinition.category_name(item.category), "price": item.price, "sell_price": item.sell_price,
				"allowed_hero_ids": _names(item.allowed_hero_ids), "eligibility": item.eligibility_text(),
				"allowed_job_ids": _names(item.allowed_job_ids), "job_item": item.is_job_item(),
				"ability_ids": _names(item.ability_ids), "modifiers": modifiers, "tags": _names(item.tags),
				"icon": item.icon.resource_path if item.icon != null else "", "source": item.resource_path,
				"raw": _serialize(item, {}, 0)})
		elif definition is AbilityDefinition:
			var ability := definition as AbilityDefinition
			var levels: Array = []
			for index in AbilityText.level_count(ability):
				var runtime := ability.for_hero_level(index + 1)
				levels.append({"level": index + 1, "description": AbilityText.plain(ability, index + 1),
					"cooldown": runtime.cooldown_seconds, "initial_cooldown": runtime.initial_cooldown_seconds,
					"area": runtime.area_radius, "search": runtime.target_search_radius, "cast": runtime.cast_range,
					"recent": runtime.required_recent_damage_seconds, "raw": _serialize(runtime, {}, 0)})
			data.abilities.append({"id": String(ability.id), "name": ability.display_name,
				"description": AbilityText.plain(ability), "template": ability.description,
				"kind": AbilityDefinition.AbilityKind.keys()[ability.kind],
				"activation": AbilityDefinition.ActivationMode.keys()[ability.activation_mode],
				"targeting": AbilityDefinition.TargetingPolicy.keys()[ability.targeting_policy],
				"delivery": AbilityDefinition.DeliveryMethod.keys()[ability.delivery_method],
				"price": ability.price, "prerequisite": String(ability.upgrades_ability_id),
				"available_to_heroes": ability.available_to_heroes, "allowed_hero_ids": _names(ability.allowed_hero_ids),
				"priority": ability.priority, "tags": _names(ability.tags), "levels": levels,
				"icon": ability.presentation_icon.resource_path if ability.presentation_icon != null else "",
				"source": ability.resource_path})
		elif definition is HeroDefinition:
			data.actors.append({"kind": "Hero", "id": String(definition.id), "name": definition.display_name,
				"description": definition.description, "ability_ids": [], "innate_ids": [], "market_ids": [],
				"available": definition.available_in_new_game, "source": definition.resource_path,
				"raw": _serialize(definition, {}, 0)})
		elif definition is JobDefinition:
			data.actors.append({"kind": "Job", "id": String(definition.id), "name": definition.display_name,
				"description": definition.description, "innate_ids": _names(definition.innate_ability_ids),
				"market_ids": _names(definition.available_ability_ids),
				"ability_ids": _names(definition.innate_ability_ids + definition.available_ability_ids),
				"available": true, "source": definition.resource_path, "raw": _serialize(definition, {}, 0)})
		elif definition is EnemyDefinition:
			data.actors.append({"kind": "Summon" if definition.resource_path.begins_with("res://content/demo/summons/") else "Enemy",
				"id": String(definition.id), "name": definition.display_name, "description": definition.description,
				"ability_ids": _names(definition.ability_ids), "innate_ids": [], "market_ids": [],
				"available": true, "source": definition.resource_path, "raw": _serialize(definition, {}, 0)})
		elif definition is StatusDefinition:
			_serialize(definition, {}, 0)
	for key: String in status_resources:
		var status: StatusDefinition = status_resources[key]
		data.statuses.append({"id": String(status.id), "name": status.display_name, "description": status.description,
			"duration": status.default_duration, "max_stacks": status.max_stacks,
			"stack_policy": StatusDefinition.StackPolicy.keys()[status.stack_policy],
			"polarity": StatusDefinition.Polarity.keys()[status.polarity], "periodic_interval": status.periodic_interval,
			"source": status.resource_path, "raw": _serialize(status, {}, 0)})
	var file := FileAccess.open(output, FileAccess.WRITE)
	if file == null:
		push_error("Could not write catalog: " + error_string(FileAccess.get_open_error()))
		quit(1)
		return
	file.store_string(JSON.stringify(data, "\t"))
	file.close()
	print("Content catalog exported: %d items, %d abilities, %d actors, %d statuses. %s" % [data.items.size(), data.abilities.size(), data.actors.size(), data.statuses.size(), ProjectSettings.globalize_path(output)])
	quit()


func _names(values: Array) -> Array[String]:
	var result: Array[String] = []
	for value in values:
		result.append(String(value))
	return result


func _serialize(value: Variant, ancestors: Dictionary, depth: int) -> Variant:
	if value == null or value is bool or value is int or value is float or value is String:
		return value
	if value is StringName:
		return String(value)
	if value is Resource:
		var resource := value as Resource
		var script: Script = resource.get_script()
		var result := {"resource": resource.resource_path, "script": script.resource_path if script != null else resource.get_class()}
		if resource is ContentDefinition:
			result["id"] = String(resource.id)
			result["name"] = resource.display_name
		if resource is StatusDefinition:
			status_resources[str(resource.get_instance_id())] = resource
		if resource is Texture2D or resource is Material or resource is Font or ancestors.has(resource.get_instance_id()) or depth >= 16:
			return result
		ancestors[resource.get_instance_id()] = true
		var fields := {}
		for property in resource.get_property_list():
			var name := String(property.name)
			if (int(property.usage) & PROPERTY_USAGE_STORAGE) == 0 or name == "script" or name.begins_with("resource_"):
				continue
			fields[name] = _serialize(resource.get(name), ancestors, depth + 1)
		result["fields"] = fields
		ancestors.erase(resource.get_instance_id())
		return result
	if value is Dictionary:
		var result := {}
		for key in value:
			result[str(key)] = _serialize(value[key], ancestors, depth + 1)
		return result
	if value is Array or value is PackedStringArray or value is PackedInt32Array or value is PackedInt64Array or value is PackedFloat32Array or value is PackedFloat64Array:
		var result: Array = []
		for entry in value:
			result.append(_serialize(entry, ancestors, depth + 1))
		return result
	return var_to_str(value)
