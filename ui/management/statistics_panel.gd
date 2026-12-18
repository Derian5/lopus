extends VBoxContainer

const STORE := preload("res://data/runtime/career_statistics_store.gd")
const ANALYTICS := preload("res://data/runtime/run_analytics.gd")
const QUERY := preload("res://ui/management/statistics_query.gd")
const CHART := preload("res://ui/management/statistics_chart.gd")
const GOLD := Color("e2b468")
const MUTED := Color("c0b19a")
const GREEN := Color("8bc6a0")
const RED := Color("d78776")
const SECTIONS := ["Overview", "Heroes", "Jobs", "Items", "Abilities", "Encounters", "Economy", "Run History"]
const MECHANICS := {"hero_items": "Hero equipment", "job_items": "Job equipment", "job_unlock": "Job unlocks", "job_capacity": "Job capacity", "job_ability": "Job skills", "unit_rewards": "Soldier XP rewards", "reroll": "Market rerolls", "resurrection": "Resurrection", "events": "Event choices"}

var run: RunState
var directory := "user://save/statistics"
var records: Array[Dictionary] = []
var filtered: Array[Dictionary] = []
var summary: Dictionary = {}
var section := 0
var scope: OptionButton
var hero_filter: OptionButton
var job_filter: OptionButton
var level_filter: OptionButton
var search: LineEdit
var content: VBoxContainer
var status_label: Label
var table: Tree
var detail: VBoxContainer
var sort_column := 0
var sort_descending := false
var columns: Array = []
var table_rows: Array[Dictionary] = []
var history_error := ""
var preview_toggle: CheckButton
var preview_records: Array[Dictionary] = []
var preview_current: Dictionary = {}
var preview_initialized := false


func _ready() -> void:
	add_theme_constant_override("separation", 12)
	_build_toolbar()
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	add_child(scroll)
	content = VBoxContainer.new()
	content.size_flags_horizontal = SIZE_EXPAND_FILL
	content.add_theme_constant_override("separation", 16)
	scroll.add_child(content)
	if run != null:
		refresh(run, directory)


func _registry() -> Node:
	return get_node("/root/ContentRegistry")


func _build_toolbar() -> void:
	var heading := HBoxContainer.new()
	heading.add_theme_constant_override("separation", 16)
	add_child(heading)
	var title := _label("COMPANY CHRONICLE", 25, GOLD)
	title.size_flags_horizontal = SIZE_EXPAND_FILL
	heading.add_child(title)
	preview_toggle = CheckButton.new()
	preview_toggle.text = "PREVIEW DATA"
	preview_toggle.visible = false
	preview_toggle.add_theme_font_size_override("font_size", 14)
	preview_toggle.tooltip_text = "Generated editor-only statistics. Turn off to view your real company history."
	preview_toggle.toggled.connect(func(enabled: bool) -> void:
		if enabled:
			scope.select(1)
		_rebuild())
	heading.add_child(preview_toggle)
	scope = _option(heading, ["THIS RUN", "ALL RUNS"])
	scope.custom_minimum_size.x = 190
	scope.item_selected.connect(func(_i: int) -> void: _rebuild())
	var sections := HFlowContainer.new()
	sections.add_theme_constant_override("h_separation", 6)
	add_child(sections)
	var group := ButtonGroup.new()
	for i in SECTIONS.size():
		var button := Button.new()
		button.text = SECTIONS[i].to_upper()
		button.theme_type_variation = &"TabButton"
		button.add_theme_font_size_override("font_size", 15)
		button.custom_minimum_size = Vector2(120, 36)
		button.toggle_mode = true
		button.button_group = group
		button.button_pressed = i == 0
		button.pressed.connect(_set_section.bind(i))
		sections.add_child(button)
	var filters := HBoxContainer.new()
	filters.add_theme_constant_override("separation", 10)
	add_child(filters)
	hero_filter = _option(filters, ["All Heroes"])
	job_filter = _option(filters, ["All Jobs"])
	for option in [hero_filter, job_filter]:
		option.custom_minimum_size.x = 180
		option.item_selected.connect(func(_i: int) -> void: _rebuild())
	level_filter = _option(filters, ["All ability levels", "Level I", "Level II", "Level III", "Level IV"])
	level_filter.item_selected.connect(func(_i: int) -> void: _rebuild())
	level_filter.visible = false
	search = LineEdit.new()
	search.placeholder_text = "Search the ledger…"
	search.size_flags_horizontal = SIZE_EXPAND_FILL
	search.text_changed.connect(func(_text: String) -> void: _rebuild())
	filters.add_child(search)
	status_label = _label("", 14, MUTED)
	status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	add_child(status_label)


func refresh(value: RunState, path := "user://save/statistics") -> void:
	run = value
	if directory != path:
		preview_initialized = false
	directory = path
	if not is_node_ready():
		return
	var store := STORE.new(directory)
	records = store.records()
	history_error = store.error_message
	var current := ANALYTICS.snapshot(run)
	var replaced := false
	for i in records.size():
		if records[i].id == current.id:
			records[i] = current
			replaced = true
	if not replaced:
		records.append(current)
	preview_records.clear()
	preview_current = {}
	if OS.has_feature("editor"):
		var preview_store := STORE.new(directory.get_base_dir().path_join("statistics_preview"))
		preview_records = preview_store.records()
		for record in preview_records:
			if record.get("status", "") == "active":
				preview_current = record
		if preview_current.is_empty() and not preview_records.is_empty():
			preview_current = preview_records[-1]
	preview_toggle.visible = not preview_records.is_empty()
	if not preview_initialized:
		preview_initialized = true
		preview_toggle.set_pressed_no_signal(preview_toggle.visible)
		if preview_toggle.visible:
			scope.select(1)
	if hero_filter.item_count == 1:
		_fill_filter(hero_filter, HeroDefinition)
		_fill_filter(job_filter, JobDefinition)
	_rebuild()


func _fill_filter(option: OptionButton, type: Variant) -> void:
	var definitions: Array[ContentDefinition] = []
	for definition in _registry().definitions.values():
		if is_instance_of(definition, type):
			definitions.append(definition)
	definitions.sort_custom(func(a: ContentDefinition, b: ContentDefinition) -> bool: return a.display_name < b.display_name)
	for definition in definitions:
		option.add_item(definition.display_name)
		option.set_item_metadata(option.item_count - 1, String(definition.id))


func _set_section(index: int) -> void:
	section = index
	sort_column = 0
	sort_descending = false
	level_filter.visible = section == 4
	_rebuild()


func _rebuild() -> void:
	if run == null or content == null:
		return
	for child in content.get_children():
		content.remove_child(child)
		child.queue_free()
	filtered.clear()
	var hero := String(hero_filter.get_selected_metadata()) if hero_filter.selected > 0 else ""
	var job := String(job_filter.get_selected_metadata()) if job_filter.selected > 0 else ""
	var preview := preview_toggle.visible and preview_toggle.button_pressed
	var current := preview_current if preview else ANALYTICS.snapshot(run)
	var source: Array[Dictionary] = []
	if scope.selected == 0:
		source.append(current)
	else:
		source = preview_records if preview else records
	for record in source:
		if QUERY.matches(record, hero, job):
			filtered.append(record)
	summary = QUERY.summarize(filtered)
	status_label.text = "%d runs · %d finished · %d active · %d abandoned. Filters select runs containing the chosen Hero / Job." % [summary.runs, summary.ended, summary.active, summary.abandoned]
	if preview:
		status_label.text = "PREVIEW DATA · synthetic records. " + status_label.text
	if not history_error.is_empty():
		status_label.text += "  " + history_error
	if section == 0:
		_overview()
	elif section == 6:
		_economy()
	elif section == 7:
		_history()
	else:
		_entities(["", "heroes", "jobs", "items", "abilities", "encounters"][section])
	var note := _label("Battle win % = wins / battles with that content. Run clear % = demo clears / finished attempts (including abandoned runs); active runs are excluded. Detailed history begins with this update; earlier battles may have totals only.", 13, MUTED)
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	content.add_child(note)


func _overview() -> void:
	var cards := GridContainer.new()
	cards.columns = 4
	cards.add_theme_constant_override("h_separation", 12)
	cards.add_theme_constant_override("v_separation", 12)
	content.add_child(cards)
	_kpi(cards, "RUN CLEAR RATE", _rate(summary.clears, summary.ended), "%d clears / %d finished attempts" % [summary.clears, summary.ended])
	_kpi(cards, "BATTLE WIN RATE", _rate(summary.wins, summary.battles), "%d victories / %d battles" % [summary.wins, summary.battles])
	_kpi(cards, "FARTHEST ADVANCE", str(summary.best), "battles won in a single run")
	_kpi(cards, "AVERAGE ADVANCE", _number(float(summary.depth) / maxf(summary.runs, 1), 1), "battles won / run")
	_kpi(cards, "BATTLE GOLD", _number(summary.gold), "battle rewards; event / sale income in Economy")
	_kpi(cards, "ENEMIES SLAIN", _number(summary.kills), "%s kills per battle" % _number(float(summary.kills) / maxf(summary.battles, 1), 1))
	_kpi(cards, "SOLDIERS LOST", _number(summary.lost), "%s permanent deaths / battle" % _number(float(summary.lost) / maxf(summary.battles, 1), 2))
	_kpi(cards, "COMPANY GROWTH", "Lv %s / Rank %s" % [_number(float(summary.hero_level) / maxf(summary.runs, 1), 1), _number(float(summary.veterancy) / maxf(summary.runs, 1), 1)], "average latest Hero level / Soldier Veterancy")
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 14)
	grid.add_theme_constant_override("v_separation", 14)
	content.add_child(grid)
	var labels: Array = []
	var values: Array = []
	var hero_colors: Array[Color] = []
	var hero_rows: Array = summary.entities.heroes.values()
	hero_rows.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return String(a.id) < String(b.id))
	for row: Dictionary in hero_rows:
		labels.append(_name(String(row.id)))
		var hero := _registry().get_definition(StringName(row.id), false) as HeroDefinition
		hero_colors.append(hero.placeholder_color.lightened(0.3) if hero else GOLD)
		values.append(100.0 * float(row.get("battle_wins", 0)) / maxf(float(row.get("battles", 0)), 1))
	_chart_card(grid, "HERO BATTLE WIN RATE", "Participation-weighted · hover a bar for its value", labels, values, "bars", true, [], hero_colors)
	_spending_chart(grid)
	var depths: Array = summary.depths.keys()
	depths.sort_custom(func(a, b) -> bool: return int(a) < int(b))
	labels = []
	values = []
	for depth in depths:
		labels.append(str(depth))
		values.append(summary.depths[depth])
	_chart_card(grid, "HOW FAR THE COMPANY REACHED", "X: battles won in a run · Y: number of runs", labels, values, "line")
	var series := _battle_series("hero_damage", "army_damage")
	_chart_card(grid, "HEROES & ARMY", "Average damage by battle · gold: Heroes · blue: Soldiers + credited summons", series.labels, series.values, "line", false, series.other)
	if summary.battles == 0:
		_message("THE LEDGER IS OPEN", "Fight your first battle to reveal combat trends. Purchases and choices are already being recorded.")


func _entities(group: String) -> void:
	var ability := group == "abilities"
	if group in ["heroes", "jobs"]:
		columns = [["Name", "name", "text"], ["Runs", "runs", "n"], ["Run clear %", "clear_rate", "%"], ["Battles", "battles", "n"], ["Battle win %", "battle_rate", "%"], ["Damage / B", "damage_avg", "n"], ["Tanked / B", "tanked_avg", "n"], ["Heal / B", "healing_avg", "n"], ["Kills", "kills", "n"], ["Deaths / B", "deaths_avg", "f"], ["Avg Lv / rank", "avg_level", "f"], ["Best advance", "best", "n"]]
	elif group == "items":
		columns = [["Item", "name", "text"], ["Runs", "runs", "n"], ["Run clear %", "clear_rate", "%"], ["Battles", "battles", "n"], ["Battle win %", "battle_rate", "%"], ["Equipped %", "exposure", "%"], ["Bought", "purchases", "n"], ["Gold spent", "spent", "n"], ["Effect damage", "damage", "n"], ["Effect healing", "healing", "n"]]
	elif ability:
		columns = [["Ability", "name", "text"], ["Runs", "runs", "n"], ["Run clear %", "clear_rate", "%"], ["Battles", "battles", "n"], ["Battle win %", "battle_rate", "%"], ["Reward pick %", "pick_rate", "%"], ["Upgrade %", "upgrade_rate", "%"], ["Mastery %", "mastery", "%"], ["Avg level", "avg_level", "f"], ["Casts", "uses", "n"], ["Damage", "damage", "n"], ["Healing", "healing", "n"], ["Gold spent", "spent", "n"]]
	else:
		columns = [["Encounter", "name", "text"], ["Runs", "runs", "n"], ["Battles", "battles", "n"], ["Win %", "battle_rate", "%"], ["Avg duration", "duration_avg", "seconds"], ["Soldiers lost / B", "deaths_avg", "f"], ["Heroes died / B", "hero_deaths_avg", "f"], ["Enraged %", "enrage_rate", "%"], ["Avg stages", "enrage_stacks_avg", "f"], ["Best advance", "best", "n"]]
	table_rows = []
	var entries: Dictionary = summary.entities[group].duplicate(true)
	var allied_abilities := {}
	if ability:
		for definition in _registry().definitions.values():
			if definition is JobDefinition:
				for id in definition.innate_ability_ids + definition.available_ability_ids:
					allied_abilities[String(id)] = true
			elif definition is ItemDefinition:
				for id in definition.ability_ids:
					allied_abilities[String(id)] = true
	# Keep unseen content visible so the ledger doubles as a collection index.
	for definition in _registry().definitions.values():
		var include: bool = (group == "heroes" and definition is HeroDefinition) or (group == "jobs" and definition is JobDefinition) or (group == "items" and definition is ItemDefinition) or (ability and definition is AbilityDefinition and (definition.available_to_heroes or allied_abilities.has(String(definition.id)))) or (group == "encounters" and definition is EncounterDefinition)
		if include and not entries.has(String(definition.id)):
			entries[String(definition.id)] = {"id": String(definition.id)}
	for id: String in entries:
		var row: Dictionary = entries[id]
		if ability and level_filter.selected > 0:
			var level: Dictionary = row.get("levels", {}).get(str(level_filter.selected), {})
			row = level.duplicate(true)
			row["id"] = id
		row["name"] = _name(id)
		if not search.text.is_empty() and not row.name.to_lower().contains(search.text.to_lower()):
			continue
		var battles := float(row.get("battles", 0))
		row["clear_rate"] = _ratio(row.get("clears", 0), row.get("ended", 0))
		row["battle_rate"] = _ratio(row.get("battle_wins", 0), battles)
		row["pick_rate"] = _ratio(row.get("chosen", 0), row.get("offered", 0))
		row["upgrade_rate"] = _ratio(row.get("upgrades", 0), row.get("chosen", 0))
		row["enrage_rate"] = _ratio(row.get("enrage_battles", 0), battles)
		row["mastery"] = -1.0
		if ability:
			var definition := _registry().get_definition(StringName(id), false) as AbilityDefinition
			var cap := AbilityDefinition.MAX_HERO_ABILITY_LEVEL if definition != null and definition.available_to_heroes else 2
			# Only upgradeable abilities have a meaningful progression percentage.
			var upgradeable := definition != null and (definition.available_to_heroes or not definition.upgrades_ability_id.is_empty())
			if not upgradeable:
				for candidate in _registry().definitions.values():
					if candidate is AbilityDefinition and candidate.upgrades_ability_id == StringName(id):
						upgradeable = true
						break
			if upgradeable and level_filter.selected == 0:
				row.mastery = _ratio(float(row.get("peak_level_sum", 0)), float(row.get("runs", 0)) * cap)
		row["avg_level"] = float(row.get("level_sum", 0)) / maxf(float(row.get("level_samples", 0)), 1)
		if ability and level_filter.selected > 0:
			row.avg_level = level_filter.selected if battles > 0 else 0
		row["exposure"] = _ratio(battles, summary.battles)
		for metric in ["damage", "tanked", "healing", "deaths", "duration", "hero_deaths", "enrage_stacks"]:
			row[metric + "_avg"] = float(row.get(metric, 0)) / maxf(battles, 1)
		table_rows.append(row)
	_make_table()
	detail = VBoxContainer.new()
	detail.add_theme_constant_override("separation", 10)
	content.add_child(detail)
	var explanation := "Select a row for its battle-by-battle trend. Click any column heading to sort."
	if group == "items":
		explanation += " Equipment effects include attributed ability damage / healing; passive stat bonuses remain part of their Hero's performance."
	if ability:
		explanation += " Reward pick %: selections / resolved reward offers. Upgrade %: upgrades / selections (Job purchases included). Mastery %: average highest acquired level / level cap. Passives need not cast to have an effect. Level filters select battles and runs where that level was used; choice rates are available under All ability levels."
	_message("READING THE LEDGER", explanation)
	table.item_selected.connect(_show_entity.bind(group))


func _economy() -> void:
	columns = [["Mechanic", "name", "text"], ["Total Gold", "spent", "n"], ["Gold / run", "average", "f"], ["Gold / battle", "per_battle", "f"], ["Share %", "share", "%"], ["Purchases", "count", "n"], ["Avg cost", "cost", "f"]]
	table_rows = []
	var total := 0.0
	for value in summary.spent.values():
		total += float(value)
	for key: String in MECHANICS:
		if not search.text.is_empty() and not String(MECHANICS[key]).to_lower().contains(search.text.to_lower()):
			continue
		var amount := float(summary.spent.get(key, 0))
		var count := float(summary.transactions.get(key, 0))
		table_rows.append({"id": key, "name": MECHANICS[key], "spent": amount, "average": amount / maxf(summary.runs, 1), "per_battle": amount / maxf(summary.battles, 1), "share": _ratio(amount, total), "count": count, "cost": amount / maxf(count, 1)})
	_make_table(310)
	_spending_chart(content)
	_message("TREASURY & INVESTMENT", "Battle rewards: %s G · Event income: %s G · Item sales: %s G\nSoldier rewards: %s purchases · %s bonus XP · Average tracked battle: %s s" % [_number(summary.gold), _number(summary.income.get("events", 0)), _number(summary.income.get("sales", 0)), _number(summary.reward_count), _number(summary.reward_xp), _number(float(summary.duration) / maxf(_tracked_battles(), 1), 1)])


func _history() -> void:
	columns = [["Started / seed", "name", "text"], ["Result", "result", "text"], ["Heroes", "roster", "text"], ["Won", "battles_won", "n"], ["Battles", "battles_fought", "n"], ["Gold left", "gold", "n"], ["Lost", "soldiers_lost", "n"], ["Hero level", "hero_level", "f"], ["Veterancy", "veterancy", "f"]]
	table_rows = []
	for record in filtered:
		var row := record.duplicate(true)
		var timestamp := int(record.get("started_at", 0))
		row["name"] = Time.get_datetime_string_from_unix_time(timestamp).replace("T", " ") if timestamp > 0 else "Legacy · " + String(record.seed)
		row["result"] = {"active": "IN PROGRESS", "demo_complete": "DEMO CLEARED", "defeat": "DEFEAT", "abandoned": "ABANDONED"}.get(String(record.status), "UNKNOWN")
		var names := PackedStringArray()
		for hero_id: String in record.get("heroes", []):
			names.append(_name(hero_id))
		row["roster"] = " / ".join(names)
		if search.text.is_empty() or (row.name + row.roster + row.result + String(record.seed)).to_lower().contains(search.text.to_lower()):
			table_rows.append(row)
	_make_table()
	detail = VBoxContainer.new()
	content.add_child(detail)
	table.item_selected.connect(_show_history)
	_message("A PERSISTENT RECORD", "History survives New Game. Returning to an autosave updates the same run. Starting a new run marks an unfinished previous attempt as abandoned; simply returning to the menu does not.")


func _make_table(height := 390) -> void:
	table = Tree.new()
	table.name = "StatisticsTable"
	table.columns = columns.size()
	table.hide_root = true
	table.column_titles_visible = true
	table.select_mode = Tree.SELECT_ROW
	table.custom_minimum_size.y = height
	table.size_flags_horizontal = SIZE_EXPAND_FILL
	table.add_theme_font_size_override("font_size", 15)
	table.add_theme_font_size_override("title_button_font_size", 14)
	table.add_theme_constant_override("v_separation", 12)
	table.add_theme_constant_override("icon_max_width", 26)
	table.add_theme_stylebox_override("panel", _style())
	for i in columns.size():
		table.set_column_title(i, String(columns[i][0]))
		table.set_column_expand(i, i == 0)
		table.set_column_custom_minimum_width(i, 230 if i == 0 else (270 if columns[i][1] == "roster" else 110))
		table.set_column_clip_content(i, true)
	table.column_title_clicked.connect(_sort_table)
	content.add_child(table)
	_fill_table()


func _sort_table(index: int, _mouse_button: int) -> void:
	sort_descending = not sort_descending if sort_column == index else columns[index][2] != "text"
	sort_column = index
	_fill_table()


func _fill_table() -> void:
	var key := String(columns[sort_column][1])
	table_rows.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var av: Variant = a.get(key, "" if columns[sort_column][2] == "text" else 0)
		var bv: Variant = b.get(key, "" if columns[sort_column][2] == "text" else 0)
		if av == bv:
			return String(a.id) < String(b.id)
		return av > bv if sort_descending else av < bv)
	table.clear()
	var root := table.create_item()
	for i in columns.size():
		table.set_column_title(i, String(columns[i][0]) + ((" ↓" if sort_descending else " ↑") if i == sort_column else ""))
	for row in table_rows:
		var item := table.create_item(root)
		item.set_metadata(0, row)
		for i in columns.size():
			var kind := String(columns[i][2])
			var value: Variant = row.get(columns[i][1], "" if kind == "text" else 0)
			var text := String(value) if kind == "text" else (_number(float(value), 1 if kind in ["f", "%", "seconds"] else 0) + ("%" if kind == "%" and float(value) >= 0 else " s" if kind == "seconds" else ""))
			item.set_text(i, text)
			item.set_text_alignment(i, HORIZONTAL_ALIGNMENT_LEFT if kind == "text" else HORIZONTAL_ALIGNMENT_RIGHT)
			item.set_tooltip_text(i, "%s: %s\n%s" % [columns[i][0], text, String(row.id)])
			if kind == "%" and float(value) >= 0:
				item.set_custom_color(i, GREEN if float(value) >= 50 else GOLD)
		var definition := _registry().get_definition(StringName(row.id), false) as ContentDefinition
		if definition != null and definition.icon != null:
			item.set_icon(0, definition.icon)
			item.set_icon_max_width(0, 26)
	if table_rows.is_empty():
		var empty := table.create_item(root)
		empty.set_text(0, "No matching records yet")
		empty.set_selectable(0, false)


func _show_entity(group: String) -> void:
	var selected := table.get_selected()
	if selected == null or not selected.get_metadata(0) is Dictionary:
		return
	_clear_detail()
	var row: Dictionary = selected.get_metadata(0)
	var series := _battle_series("duration" if group == "encounters" else "damage", "" if group == "encounters" else "healing", group, String(row.id))
	var hint := "Average duration in seconds by battle number" if group == "encounters" else "Average by battle number · gold: damage · blue: healing · only battles with this content"
	_chart_card(detail, String(row.name).to_upper(), hint, series.labels, series.values, "line", false, [] if group == "encounters" else series.other)
	var text := "%s battles · %s wins · %s ended runs · %s clears · average advance %s victories" % [_number(row.get("battles", 0)), _number(row.get("battle_wins", 0)), _number(row.get("ended", 0)), _number(row.get("clears", 0)), _number(float(row.get("depth", 0)) / maxf(float(row.get("runs", 0)), 1), 1)]
	if group == "abilities":
		text += "\nReward offers: %s · Selections / purchases: %s · Upgrades: %s · Highest observed level: %s" % [_number(row.get("offered", 0)), _number(row.get("chosen", 0)), _number(row.get("upgrades", 0)), _number(row.get("max_level", 0))]
		var full: Dictionary = summary.entities.abilities.get(String(row.id), {})
		var levels: Array = full.get("levels", {}).keys()
		levels.sort_custom(func(a, b) -> bool: return int(a) < int(b))
		for level in levels:
			var l: Dictionary = full.levels[level]
			text += "\nLevel %s: %s battles · %s wins · %s win rate · %s damage · %s healing" % [level, _number(l.get("battles", 0)), _number(l.get("battle_wins", 0)), _rate(l.get("battle_wins", 0), l.get("battles", 0)), _number(l.get("damage", 0)), _number(l.get("healing", 0))]
	var label := _label(text, 15, MUTED)
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	detail.add_child(label)


func _show_history() -> void:
	var selected := table.get_selected()
	if selected == null or not selected.get_metadata(0) is Dictionary:
		return
	_clear_detail()
	var record: Dictionary = selected.get_metadata(0)
	var labels: Array = []
	var values: Array = []
	var timeline := PackedStringArray()
	for battle in record.get("battles", []):
		labels.append("%d.%d" % [battle.act, battle.index])
		values.append(battle.gold)
		timeline.append("%d.%d %s · %s · %.1fs" % [battle.act, battle.index, _name(String(battle.encounter)), "WIN" if battle.win else "LOSS", battle.duration])
	_chart_card(detail, "GOLD AFTER BATTLE", "Before post-battle purchases · seed " + String(record.seed), labels, values, "line")
	var text := _label("\n".join(timeline), 14, MUTED)
	text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	detail.add_child(text)


func _clear_detail() -> void:
	for child in detail.get_children():
		detail.remove_child(child)
		child.queue_free()


func _battle_series(metric: String, other := "", group := "", id := "") -> Dictionary:
	var buckets := {}
	for record in filtered:
		var number := int(record.get("legacy_battles", 0))
		for battle in record.get("battles", []):
			number += 1
			var data: Dictionary = battle
			if not group.is_empty():
				data = battle.get("entities", {}).get(group, {}).get(id, {})
				if data.is_empty():
					continue
				if group == "abilities" and level_filter.selected > 0:
					data = data.get("levels", {}).get(str(level_filter.selected), {})
					if data.is_empty():
						continue
			var bucket: Dictionary = buckets.get(number, {"n": 0, "value": 0.0, "other": 0.0})
			bucket.n += 1
			bucket.value += float(data.get(metric, 0))
			bucket.other += float(data.get(other, 0))
			buckets[number] = bucket
	var numbers: Array = buckets.keys()
	numbers.sort()
	var result := {"labels": [], "values": [], "other": []}
	for number in numbers:
		result.labels.append(str(number))
		result.values.append(buckets[number].value / buckets[number].n)
		result.other.append(buckets[number].other / buckets[number].n)
	return result


func _spending_chart(parent: Node) -> void:
	var labels: Array = []
	var values: Array = []
	for key: String in MECHANICS:
		labels.append(MECHANICS[key])
		values.append(float(summary.spent.get(key, 0)) / maxf(summary.runs, 1))
	_chart_card(parent, "WHERE THE GOLD GOES", "Average Gold spent per run · all tracked spending", labels, values)


func _tracked_battles() -> int:
	var count := 0
	for record in filtered:
		count += (record.get("battles", []) as Array).size()
	return count


func _chart_card(parent: Node, title: String, hint: String, labels: Array, values: Array, mode := "bars", percent := false, secondary: Array = [], colors: Array[Color] = []) -> void:
	var body := _card(parent)
	body.add_child(_label(title, 18, GOLD))
	var caption := _label(hint, 15, MUTED)
	caption.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	body.add_child(caption)
	var chart := CHART.new()
	chart.bar_colors = colors
	chart.labels = labels
	chart.values = values
	chart.secondary = secondary
	chart.mode = mode
	chart.percent = percent
	body.add_child(chart)


func _kpi(parent: Node, title: String, value: String, caption: String) -> void:
	var body := _card(parent)
	body.add_child(_label(title, 16, MUTED))
	body.add_child(_label(value, 28, GOLD))
	var hint := _label(caption, 15, MUTED)
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	body.add_child(hint)


func _message(title: String, text: String) -> void:
	var body := _card(content)
	body.add_child(_label(title, 15, GOLD))
	var label := _label(text, 14, MUTED)
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	body.add_child(label)


func _card(parent: Node) -> VBoxContainer:
	var panel := PanelContainer.new()
	panel.size_flags_horizontal = SIZE_EXPAND_FILL
	panel.add_theme_stylebox_override("panel", _style())
	parent.add_child(panel)
	var body := VBoxContainer.new()
	body.add_theme_constant_override("separation", 7)
	panel.add_child(body)
	return body


func _style() -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.055, 0.047, 0.038, 0.97)
	style.border_color = Color(0.51, 0.40, 0.24, 0.55)
	style.set_border_width_all(1)
	style.set_corner_radius_all(5)
	style.content_margin_left = 16
	style.content_margin_right = 16
	style.content_margin_top = 13
	style.content_margin_bottom = 13
	return style


func _label(text: String, font_size: int, color: Color) -> Label:
	var label := Label.new()
	label.text = text
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", color)
	return label


func _option(parent: Node, items: Array) -> OptionButton:
	var option := OptionButton.new()
	option.add_theme_font_size_override("font_size", 15)
	for item in items:
		option.add_item(String(item))
	parent.add_child(option)
	return option


func _name(id: String) -> String:
	var definition := _registry().get_definition(StringName(id), false) as ContentDefinition
	return definition.display_name if definition != null else id.get_slice(".", 1).replace("_", " ").capitalize()


func _ratio(value: Variant, count: Variant) -> float:
	return 100.0 * float(value) / float(count) if float(count) > 0 else -1.0


func _rate(value: Variant, count: Variant) -> String:
	return _number(_ratio(value, count), 1) + ("%" if float(count) > 0 else "")


func _number(value: float, decimals := 0) -> String:
	if value < 0:
		return "—"
	return (("%." + str(decimals) + "f") % value) if decimals > 0 else str(roundi(value))
