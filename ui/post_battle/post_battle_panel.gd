extends PanelContainer


signal continue_requested
signal unit_reward_requested(runtime_id: String)

const UNIT_REWARDS := preload("res://data/runtime/unit_reward_service.gd")
const REWARD_BUTTON_WIDTH := RewardSealButton.WIDTH

const TAB_EXPERIENCE := 0
## Experience sources in bar order, matching the colors of the statistics tabs.
const XP_SOURCES := [
	{"key": "damage_xp", "label": "DAMAGE", "color": Color(0.92, 0.36, 0.3)},
	{"key": "tanking_xp", "label": "TANKING", "color": Color(0.42, 0.68, 0.96)},
	{"key": "healing_xp", "label": "HEALING", "color": Color(0.38, 0.84, 0.58)},
]
const TAB_DAMAGE := 1
const TAB_TANKING := 2
const TAB_HEALING := 3
const TAB_LOSSES := 4

var selected_tab := TAB_EXPERIENCE
var current_result: CombatResult
var mvp_row: HBoxContainer
## The unit whose reward was just requested (its seal shines once when granted).
var _just_rewarded := ""
var run_state: RunState
var _animate_rows := true

@onready var tab_buttons: Array[Button] = [
	%ExperienceTab,
	%DamageTab,
	%TankingTab,
	%HealingTab,
	%LossesTab,
]


func _ready() -> void:
	for index in tab_buttons.size():
		tab_buttons[index].pressed.connect(_select_tab.bind(index))


func show_result(result: CombatResult, new_run_state: RunState = null) -> void:
	current_result = result
	run_state = new_run_state
	_sync_reward_summary()
	%RewardHint.text = _reward_hint()
	%RewardHint.add_theme_color_override("font_color", UiStyle.TEXT_MUTED)
	var timeout_text := " / TIME LIMIT" if result.timed_out else ""
	%ResultTitle.text = ("VICTORY" if result.winner == &"player" else "DEFEAT") + timeout_text
	var victory := result.winner == &"player"
	%ResultTitle.add_theme_color_override("font_color", UiStyle.GOLD if victory else Color(0.95, 0.38, 0.32))
	var ornament := get_node_or_null("Ornament") as OrnateFrame
	if ornament != null:
		ornament.accent_color = UiStyle.GOLD if victory else UiStyle.RED
		ornament.corner_gem = &"gold" if victory else &"red"
		ornament.play_flash(0.7)
	%XpLabel.text = "TOTAL XP EARNED  %d" % _total_earned_xp(result)
	%RewardLabel.text = "GOLD  +%d" % int(result.application_summary.get("gold", 0))
	var seconds := int(roundf(result.duration))
	var meta := "DURATION  %d:%02d" % [seconds / 60, seconds % 60]
	var best := {}
	for data: Dictionary in _player_statistics():
		if best.is_empty() or float(data.get("damage_dealt", 0.0)) > float(best.get("damage_dealt", 0.0)):
			best = data
	%MetaLabel.text = meta
	_show_mvp(best if not best.is_empty() and float(best.get("damage_dealt", 0.0)) > 0.0 else {})
	_select_tab(TAB_EXPERIENCE)
	visible = true


func refresh_rewards(new_run_state: RunState, message := "") -> void:
	run_state = new_run_state
	_sync_reward_summary()
	_animate_rows = false
	_select_tab(selected_tab)
	_animate_rows = true
	set_reward_feedback(message, false)


func set_reward_feedback(message: String, is_error := true) -> void:
	%RewardHint.text = message
	%RewardHint.add_theme_color_override("font_color", UiStyle.RED.lightened(0.25) if is_error else UiStyle.GREEN.lightened(0.15))


func _reward_hint() -> String:
	var registry := get_node_or_null("/root/ContentRegistry")
	var progression := registry.get_definition(UNIT_REWARDS.PROGRESSION_ID, false) as ProgressionDefinition if registry != null else null
	var cost := progression.unit_reward_cost if progression != null else 0
	return "Soldiers only: pay %d Gold to double battle XP. Once per Soldier." % cost


func _has_reward_context() -> bool:
	return run_state != null and current_result != null and String(run_state.last_battle_rewards.get("result_id", "")) == current_result.result_id and run_state.applied_combat_result_ids.has(current_result.result_id)


func _sync_reward_summary() -> void:
	var available := _has_reward_context()
	%RewardToolbar.visible = available
	%RewardHeader.visible = available
	if available:
		%CompanyGold.text = "%d" % run_state.gold
		var units: Dictionary = run_state.last_battle_rewards.get("units", {})
		for change: Dictionary in current_result.application_summary.get("contribution_changes", []):
			var entry: Dictionary = units.get(String(change.get("runtime_id", "")), {})
			if bool(entry.get("rewarded", false)):
				change["reward_xp"] = int(entry.xp)
				change["xp"] = int(entry.xp) * 2
				change["new_level"] = int(entry.get("new_level", change.get("new_level", 0)))
	%XpLabel.text = "TOTAL XP EARNED  %d" % _total_earned_xp(current_result)


func hide_summary() -> void:
	visible = false


func _on_continue_pressed() -> void:
	continue_requested.emit()


func _select_tab(tab_index: int) -> void:
	selected_tab = clampi(tab_index, TAB_EXPERIENCE, TAB_LOSSES)
	for index in tab_buttons.size():
		tab_buttons[index].set_pressed_no_signal(index == selected_tab)
	_clear_rows()
	_xp_legend().visible = selected_tab == TAB_EXPERIENCE
	if current_result == null:
		return
	match selected_tab:
		TAB_EXPERIENCE:
			_show_experience()
		TAB_DAMAGE:
			_show_metric(&"damage_dealt", "DAMAGE DEALT", "TOTAL DAMAGE", Color(0.92, 0.36, 0.3))
		TAB_TANKING:
			_show_metric(&"damage_tanked", "DAMAGE TANKED", "TOTAL TANKED", Color(0.42, 0.68, 0.96))
		TAB_HEALING:
			_show_metric(&"effective_healing", "EFFECTIVE HEALING", "TOTAL HEALING", Color(0.38, 0.84, 0.58))
		TAB_LOSSES:
			_show_losses()


func _show_losses() -> void:
	var deaths := current_result.get_player_deaths()
	%TabEyebrow.text = "BATTLE CONSEQUENCES"
	%TabTitle.text = "PLAYER LOSSES"
	%TabSummary.text = "%d UNIT%s LOST" % [deaths.size(), "" if deaths.size() == 1 else "S"]
	_set_headers("UNIT", "KILLED BY", "FINAL BLOW")
	if deaths.is_empty():
		_add_empty_row("No Heroes or Soldiers were lost.")
	else:
		for death in deaths:
			_add_row(
				String(death.get("display_name", "Unknown unit")),
				_unit_name(String(death.get("killer_id", ""))),
				_effect_name(String(death.get("last_effect_id", ""))),
				Color(0.88, 0.4, 0.36),
				death,
				0.0,
				true
			)
func _show_experience() -> void:
	var changes: Array = current_result.application_summary.get("contribution_changes", [])
	%TabEyebrow.text = "POST-BATTLE PROGRESSION"
	%TabTitle.text = "EXPERIENCE ACQUIRED"
	%TabSummary.text = ""
	_set_headers("UNIT", "XP", "PROGRESSION")
	if changes.is_empty():
		_add_empty_row("No experience was acquired.")
		return
	var max_xp := 0
	for change: Dictionary in changes:
		max_xp = maxi(max_xp, int(change.get("xp", 0)))
	# The living first, the fallen grouped under their own heading.
	var living: Array = []
	var fallen: Array = []
	for change: Dictionary in changes:
		(fallen if bool(change.get("lost", false)) or bool(change.get("died", false)) else living).append(change)
	var ordered: Array = living.duplicate()
	if not fallen.is_empty():
		ordered.append({"fallen_heading": fallen.size()})
		ordered.append_array(fallen)
	var row_index := 0
	for change: Dictionary in ordered:
		if change.has("fallen_heading"):
			%Rows.add_child(_fallen_heading(int(change.fallen_heading)))
			continue
		var lost := bool(change.get("lost", false))
		var xp := int(change.get("xp", 0))
		var detail := "HERO XP" if int(change.get("unit_kind", -1)) == CombatUnitSnapshot.UnitKind.HERO else "VETERANCY XP"
		if lost:
			detail = "%d XP LOST WITH UNIT" % int(change.get("potential_xp", 0))
		elif change.has("old_level") and int(change.get("new_level", 0)) > int(change.get("old_level", 0)):
			detail += " / LEVEL %d" % int(change.get("new_level", 0))
		if int(change.get("bonus_xp", 0)) > 0:
			detail += " / ENVY +%d" % int(change.get("bonus_xp", 0))
		var unit_data := current_result.get_unit_statistics(String(change.get("runtime_id", "")))
		var leveled := change.has("old_level") and int(change.get("new_level", 0)) > int(change.get("old_level", 0))
		_add_row(
			String(change.get("display_name", "Unknown unit")),
			"+%d" % xp if not lost else "+0",
			detail,
			Color(0.9, 0.72, 0.32) if not lost else Color(0.78, 0.38, 0.36),
			unit_data,
			float(xp) / float(max_xp) if max_xp > 0 else 0.0,
			lost or bool(change.get("died", false)),
			leveled
		)
		if not lost:
			var row := %Rows.get_child(-1) as PostBattleRow
			var contribution: Dictionary = change.get("contribution", {})
			row.segments = _xp_segments(contribution)
			row.tooltip_text = _xp_tooltip(contribution, int(change.get("bonus_xp", 0)))
			_add_progress_bar(row, change, detail)
			if int(change.get("reward_xp", 0)) > 0:
				row.tooltip_text += "\nReward +%d XP (battle XP doubled)" % int(change.reward_xp)
			_animate_row(row, row_index, leveled)
		row_index += 1


## The XP bars fill in one after another; a level-up flashes when its bar is full.
func _animate_row(row: PostBattleRow, index: int, leveled: bool) -> void:
	if not _animate_rows or not is_inside_tree() or DisplayServer.get_name() == "headless":
		return
	row.reveal = 0.0
	var bar := row.get_meta("progress_bar") as XpProgressBar if row.has_meta("progress_bar") else null
	if bar != null:
		bar.reveal = 0.0
	var tween := row.create_tween()
	tween.set_ignore_time_scale(true)
	tween.tween_interval(0.12 + index * 0.06)
	tween.tween_property(row, "reveal", 1.0, 0.7).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	if bar != null:
		tween.parallel().tween_property(bar, "reveal", 1.0, 0.7).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	if leveled:
		tween.tween_callback(GameSfx.play.bind(&"level_up"))
		tween.tween_property(row, "flash", 1.0, 0.06)
		tween.tween_property(row, "flash", 0.0, 0.9).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)


## The level bar of an XP row: replaces the plain progression text, and the row's own
## contribution bar goes (XP is not compared between units here). Hovering the row's
## reward tag previews the bonus XP on the bar.
func _add_progress_bar(row: PostBattleRow, change: Dictionary, caption: String) -> void:
	var runtime_id := String(change.get("runtime_id", ""))
	var unit = _run_unit(runtime_id)
	var registry := get_node_or_null("/root/ContentRegistry")
	var progression := registry.get_definition(UNIT_REWARDS.PROGRESSION_ID, false) as ProgressionDefinition if registry != null else null
	if unit == null or progression == null:
		return
	var is_hero: bool = unit is HeroState
	var xp_now: int = unit.xp if is_hero else unit.veterancy_xp
	var columns := row.get_child(0) as HBoxContainer
	var label := columns.get_node_or_null("Detail") as Label if columns != null else null
	if label == null:
		return
	var bar := XpProgressBar.new()
	bar.name = "ProgressBar"
	bar.setup(is_hero, xp_now, int(change.get("xp", 0)), progression.hero_level_xp_thresholds if is_hero else progression.veterancy_xp_thresholds,
		caption.get_slice(" / ", 0))
	columns.add_child(bar)
	columns.move_child(bar, label.get_index())
	label.queue_free()
	columns.remove_child(label)
	row.fraction = 0.0
	row.set_meta("progress_bar", bar)
	var tag := columns.get_node_or_null("RewardButton") as RewardSealButton
	if tag != null and tag.affordable:
		var bonus := tag.bonus_xp
		tag.mouse_entered.connect(bar.show_preview.bind(bonus))
		tag.mouse_exited.connect(bar.show_preview.bind(0))


func _run_unit(runtime_id: String):
	if run_state == null:
		return null
	for hero in run_state.heroes:
		if hero.unique_id == runtime_id:
			return hero
	for soldier in run_state.soldiers:
		if soldier.unique_id == runtime_id:
			return soldier
	return null


func _fallen_heading(count: int) -> Control:
	var label := Label.new()
	label.text = "FALLEN  /  %d" % count
	label.theme_type_variation = &"EyebrowLabel"
	label.custom_minimum_size.y = 30.0
	label.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
	label.add_theme_font_size_override("font_size", 14)
	label.add_theme_color_override("font_color", Color(0.82, 0.4, 0.34))
	return label


## Most valuable unit of the battle: its figure on a gold disc, name and numbers.
func _show_mvp(data: Dictionary) -> void:
	var holder := mvp_row
	if holder == null:
		holder = HBoxContainer.new()
		holder.name = "MvpRow"
		holder.alignment = BoxContainer.ALIGNMENT_CENTER
		holder.add_theme_constant_override("separation", 14)
		$Margin/VBox/BattleMeta.add_sibling(holder)
		mvp_row = holder
	for child in holder.get_children():
		child.free()
	holder.visible = not data.is_empty()
	if data.is_empty():
		return
	var art := MvpFigure.new()
	art.custom_minimum_size = Vector2(84.0, 92.0)
	holder.add_child(art)
	art.setup(UnitPortrait.animation_id_for(StringName(data.get("definition_id", "")), StringName(data.get("job_id", ""))))
	var text := VBoxContainer.new()
	text.add_theme_constant_override("separation", -2)
	text.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	holder.add_child(text)
	var eyebrow := Label.new()
	eyebrow.text = "MOST VALUABLE"
	eyebrow.theme_type_variation = &"EyebrowLabel"
	eyebrow.add_theme_font_size_override("font_size", 13)
	eyebrow.add_theme_color_override("font_color", UiStyle.GOLD_DIM)
	text.add_child(eyebrow)
	var name_label := Label.new()
	name_label.text = String(data.get("display_name", ""))
	name_label.theme_type_variation = &"HeaderLabel"
	name_label.add_theme_font_size_override("font_size", 24)
	name_label.add_theme_color_override("font_color", UiStyle.GOLD)
	text.add_child(name_label)
	var numbers := Label.new()
	var parts: Array[String] = ["%d damage" % roundi(float(data.get("damage_dealt", 0.0)))]
	if int(data.get("kills", 0)) > 0:
		parts.append("%d kill%s" % [int(data.kills), "" if int(data.kills) == 1 else "s"])
	if float(data.get("effective_healing", 0.0)) >= 1.0:
		parts.append("%d healing" % roundi(float(data.effective_healing)))
	numbers.text = "  /  ".join(parts)
	numbers.add_theme_font_size_override("font_size", 15)
	numbers.add_theme_color_override("font_color", UiStyle.TEXT_MUTED)
	text.add_child(numbers)


class MvpFigure:
	extends Control

	var portrait: UnitPortrait
	var time := 0.0

	func setup(animation_id: StringName) -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		portrait = UnitPortrait.new()
		add_child(portrait)
		portrait.setup(animation_id)
		resized.connect(_layout)
		_layout()

	func _layout() -> void:
		portrait.size = Vector2(size.x, size.y - 4.0)
		portrait.position = Vector2.ZERO

	func _process(delta: float) -> void:
		time += delta
		queue_redraw()

	func _draw() -> void:
		var center := Vector2(size.x * 0.5, size.y * 0.55)
		var pulse := 0.5 + 0.5 * sin(time * 2.2)
		for ring in 6:
			draw_circle(center, 44.0 - ring * 6.0, Color(UiStyle.GOLD, 0.04 + 0.02 * pulse))
		draw_arc(center, 40.0, 0.0, TAU, 48, Color(UiStyle.GOLD, 0.7), 1.5, true)
		draw_set_transform(Vector2(size.x * 0.5, size.y - 4.0), 0.0, Vector2(1.0, 0.25))
		draw_circle(Vector2.ZERO, 30.0, Color(0, 0, 0, 0.45))
		draw_set_transform(Vector2.ZERO)


## Splits the XP bar by source, proportional to the XP each source granted.
static func _xp_segments(contribution: Dictionary) -> Array:
	var total := 0.0
	for source: Dictionary in XP_SOURCES:
		total += maxf(0.0, float(contribution.get(source.key, 0)))
	if total <= 0.0:
		return []
	var segments := []
	for source: Dictionary in XP_SOURCES:
		var amount := maxf(0.0, float(contribution.get(source.key, 0)))
		if amount > 0.0:
			segments.append({"share": amount / total, "color": source.color})
	return segments


static func _xp_tooltip(contribution: Dictionary, bonus_xp: int) -> String:
	var parts: Array[String] = []
	for source: Dictionary in XP_SOURCES:
		parts.append("%s +%d" % [String(source.label).capitalize(), int(contribution.get(source.key, 0))])
	var text := "  ·  ".join(parts)
	if bool(contribution.get("was_capped", false)):
		text += "\nCapped at %d XP" % int(contribution.get("total_xp", 0))
	if bonus_xp > 0:
		text += "\nBonus +%d" % bonus_xp
	return text


## Color key of the level bars, shown next to the title on the Experience tab.
func _xp_legend() -> HBoxContainer:
	var existing := %TabSummary.get_parent().get_node_or_null("XpLegend") as HBoxContainer
	if existing != null:
		return existing
	var legend := HBoxContainer.new()
	legend.name = "XpLegend"
	legend.alignment = BoxContainer.ALIGNMENT_END
	legend.add_theme_constant_override("separation", 14)
	var keys := [
		{"label": "BEFORE", "color": Color(0.5, 0.4, 0.24)},
		{"label": "EARNED", "color": UiStyle.GOLD.darkened(0.1)},
		{"label": "WITH REWARD", "color": Color(0.55, 0.95, 0.6, 0.7)},
	]
	for source: Dictionary in keys:
		var item := HBoxContainer.new()
		item.add_theme_constant_override("separation", 6)
		var swatch := ColorRect.new()
		swatch.color = source.color
		swatch.custom_minimum_size = Vector2(12, 12)
		swatch.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		item.add_child(swatch)
		var label := Label.new()
		label.text = String(source.label)
		label.add_theme_font_size_override("font_size", 14)
		label.add_theme_color_override("font_color", UiStyle.TEXT_MUTED)
		item.add_child(label)
		legend.add_child(item)
	%TabSummary.get_parent().add_child(legend)
	return legend


func _total_earned_xp(result: CombatResult) -> int:
	var total := 0
	for change: Dictionary in result.application_summary.get("contribution_changes", []):
		if not bool(change.get("lost", false)):
			total += int(change.get("xp", 0))
	return total


func _show_metric(metric: StringName, title: String, total_label: String, color: Color) -> void:
	var statistics := _player_statistics()
	statistics.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var a_value := float(a.get(metric, 0.0))
		var b_value := float(b.get(metric, 0.0))
		if not is_equal_approx(a_value, b_value):
			return a_value > b_value
		return String(a.get("display_name", "")) < String(b.get("display_name", ""))
	)
	var total := 0.0
	for data: Dictionary in statistics:
		total += float(data.get(metric, 0.0))
	%TabEyebrow.text = "COMPANY PERFORMANCE"
	%TabTitle.text = title
	%TabSummary.text = "%s  %.1f" % [total_label, total]
	_set_headers("UNIT", "AMOUNT", "SHARE")
	if statistics.is_empty():
		_add_empty_row("No company statistics were recorded.")
		return
	var max_value := 0.0
	for data: Dictionary in statistics:
		max_value = maxf(max_value, float(data.get(metric, 0.0)))
	for index in statistics.size():
		var data: Dictionary = statistics[index]
		var value := float(data.get(metric, 0.0))
		var share := value / total * 100.0 if total > 0.0 else 0.0
		var kills := int(data.get("kills", 0))
		var detail := "%.1f%% OF COMPANY" % share
		if kills > 0:
			detail += "   ·   %d KILL%s" % [kills, "" if kills == 1 else "S"]
		_add_row(
			String(data.get("display_name", "Unknown unit")),
			"%.1f" % value,
			detail,
			color,
			data,
			value / max_value if max_value > 0.0 else 0.0,
			int(data.get("deaths", 0)) > 0,
			index == 0 and value > 0.0,
			index
		)
		_attach_sources(%Rows.get_child(-1) as PostBattleRow, data, metric, title, color)


## Hovering a unit on the damage / tanking / healing tabs lists where the number came
## from: basic attacks, each ability, summons.
const SOURCE_METRICS := {&"damage_dealt": "damage_sources", &"damage_tanked": "tanked_sources", &"effective_healing": "healing_sources"}


func _attach_sources(row: PostBattleRow, data: Dictionary, metric: StringName, title: String, color: Color) -> void:
	if row == null:
		return
	var sources: Dictionary = data.get(SOURCE_METRICS.get(metric, ""), {})
	if sources.is_empty():
		return
	var entries: Array = []
	for key in sources:
		if float(sources[key]) >= 0.05:
			entries.append({"label": _source_label(String(key), metric == &"damage_tanked"), "value": float(sources[key])})
	entries.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return float(a.value) > float(b.value))
	row.source_breakdown = entries
	row.source_title = "%s  ·  %s" % [String(data.get("display_name", "")).to_upper(), title]
	row.source_color = color
	var lines: Array[String] = []
	for entry: Dictionary in entries:
		lines.append("%s: %.0f" % [entry.label, entry.value])
	row.tooltip_text = "\n".join(lines)


func _source_label(key: String, taken := false) -> String:
	if key == "attack.basic":
		return "Enemy basic attacks" if taken else "Basic attacks"
	if key == "other" or key.is_empty():
		return "Other effects"
	if key.begins_with("summon:"):
		return "Summoned %s" % key.trim_prefix("summon:")
	var registry := get_node_or_null("/root/ContentRegistry")
	var definition = registry.get_definition(StringName(key), false) if registry != null else null
	if definition != null and "display_name" in definition and not String(definition.display_name).is_empty():
		return String(definition.display_name)
	return key.get_slice(".", key.get_slice_count(".") - 1).capitalize()


func _player_statistics() -> Array[Dictionary]:
	var statistics: Array[Dictionary] = []
	for data: Dictionary in current_result.unit_statistics:
		if (
			int(data.get("team", -1)) == CombatUnitSnapshot.Team.PLAYER
			and int(data.get("unit_kind", -1)) in [CombatUnitSnapshot.UnitKind.HERO, CombatUnitSnapshot.UnitKind.SOLDIER]
		):
			statistics.append(data)
	return statistics


func _unit_name(runtime_id: String) -> String:
	if runtime_id.is_empty():
		return "UNKNOWN"
	var data := current_result.get_unit_statistics(runtime_id)
	return String(data.get("display_name", runtime_id))


func _effect_name(effect_id: String) -> String:
	if effect_id.is_empty():
		return "Unknown"
	if effect_id in ["basic", "basic_attack", "attack"]:
		return "Basic attack"
	var definition = get_node("/root/ContentRegistry").get_definition(StringName(effect_id), false)
	if definition is ContentDefinition:
		return (definition as ContentDefinition).display_name
	return effect_id.get_slice(".", effect_id.get_slice_count(".") - 1).replace("_", " ").capitalize()


func _set_headers(primary: String, value: String, detail: String) -> void:
	%PrimaryHeader.text = primary
	%ValueHeader.text = value
	%DetailHeader.text = detail


func _clear_rows() -> void:
	for child in %Rows.get_children():
		child.free()


func _add_empty_row(message: String) -> void:
	var label := Label.new()
	label.custom_minimum_size.y = 76.0
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	label.text = message
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.add_theme_color_override("font_color", Color(0.62, 0.66, 0.73))
	label.add_theme_font_size_override("font_size", 18)
	%Rows.add_child(label)


func _add_row(
	primary: String,
	value: String,
	detail: String,
	accent: Color,
	data: Dictionary = {},
	fraction := 0.0,
	dead := false,
	mvp := false,
	rank := -1
) -> void:
	var panel := PostBattleRow.new()
	panel.fraction = fraction
	panel.accent = accent
	panel.highlighted = mvp
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.045, 0.032, 0.022, 0.92) if not dead else Color(0.035, 0.026, 0.02, 0.85)
	style.set_corner_radius_all(6)
	style.corner_detail = 1
	style.border_width_left = 3
	style.border_color = Color(accent.r, accent.g, accent.b, 0.82) if not dead else Color(0.5, 0.2, 0.18, 0.8)
	if mvp:
		style.set_border_width_all(1)
		style.border_width_left = 3
		style.border_color = UiStyle.GOLD
		style.shadow_color = Color(UiStyle.GOLD.r, UiStyle.GOLD.g, UiStyle.GOLD.b, 0.18)
		style.shadow_size = 6
	style.content_margin_left = 10.0
	style.content_margin_top = 5.0
	style.content_margin_right = 12.0
	style.content_margin_bottom = 5.0
	panel.add_theme_stylebox_override("panel", style)
	var columns := HBoxContainer.new()
	columns.add_theme_constant_override("separation", 14)
	panel.add_child(columns)

	var name_cell := HBoxContainer.new()
	name_cell.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_cell.size_flags_stretch_ratio = 3
	name_cell.add_theme_constant_override("separation", 8)
	columns.add_child(name_cell)
	if rank >= 0:
		var rank_label := Label.new()
		rank_label.text = "%d" % (rank + 1)
		rank_label.custom_minimum_size.x = 20.0
		rank_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		rank_label.theme_type_variation = &"NumberLabel"
		rank_label.add_theme_font_size_override("font_size", 15)
		rank_label.add_theme_color_override("font_color", UiStyle.GOLD if mvp else UiStyle.TEXT_MUTED)
		name_cell.add_child(rank_label)
	var badge := UnitBadgeView.new()
	badge.custom_minimum_size = Vector2(30, 30)
	badge.setup(UnitBadge.describe(data, get_node_or_null("/root/ContentRegistry")) if not data.is_empty() else {}, dead, mvp)
	name_cell.add_child(badge)
	var name_label := StrikeLabel.new()
	name_label.text = primary
	name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	name_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	name_label.add_theme_font_size_override("font_size", 17)
	name_label.add_theme_color_override("font_color", Color(0.62, 0.57, 0.5) if dead else Color(0.92, 0.88, 0.8))
	name_label.struck = dead
	name_cell.add_child(name_label)

	var value_label := _row_label(value, 1, HORIZONTAL_ALIGNMENT_RIGHT, accent if not dead else Color(0.78, 0.4, 0.36))
	value_label.theme_type_variation = &"NumberLabel"
	value_label.add_theme_font_size_override("font_size", 17)
	columns.add_child(value_label)
	var detail_label := _row_label(detail, 2, HORIZONTAL_ALIGNMENT_LEFT, Color(0.66, 0.6, 0.52))
	detail_label.name = "Detail"
	detail_label.add_theme_font_size_override("font_size", 15)
	columns.add_child(detail_label)
	if _has_reward_context() and not String(data.get("runtime_id", "")).is_empty():
		if int(data.get("unit_kind", -1)) == CombatUnitSnapshot.UnitKind.SOLDIER:
			_add_reward_button(columns, String(data.runtime_id))
		else:
			var spacer := Control.new()
			spacer.name = "RewardSpacer"
			spacer.custom_minimum_size.x = RewardSealButton.WIDTH
			spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
			columns.add_child(spacer)
		# Keep every row's columns and contribution bar aligned, including Heroes.
		panel.reserved_right = RewardSealButton.WIDTH + 22.0
	panel.set_meta("runtime_id", String(data.get("runtime_id", "")))
	%Rows.add_child(panel)


func _add_reward_button(columns: HBoxContainer, runtime_id: String) -> void:
	var state := UNIT_REWARDS.status(run_state, current_result.result_id, runtime_id, get_node("/root/ContentRegistry"))
	var button := RewardSealButton.new()
	button.name = "RewardButton"
	button.set_meta("runtime_id", runtime_id)
	button.setup(state)
	button.tooltip_text = "Reward this Soldier: spend %d Gold to grant +%d XP, doubling their battle XP. Once per battle." % [state.cost, state.bonus_xp] if state.ok else String(state.error)
	button.pressed.connect(func() -> void:
		button.disabled = true
		# Rebuilding rows must happen outside the originating button's GUI event.
		call_deferred("_request_unit_reward", runtime_id)
	)
	columns.add_child(button)
	if bool(state.rewarded) and runtime_id == _just_rewarded:
		button.play_shine()


func _request_unit_reward(runtime_id: String) -> void:
	_just_rewarded = runtime_id
	unit_reward_requested.emit(runtime_id)


func _row_label(text: String, stretch_ratio: float, alignment: HorizontalAlignment, color: Color) -> Label:
	var label := Label.new()
	label.text = text
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	label.size_flags_stretch_ratio = stretch_ratio
	label.horizontal_alignment = alignment
	label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	label.add_theme_color_override("font_color", color)
	label.add_theme_font_size_override("font_size", 18)
	return label
