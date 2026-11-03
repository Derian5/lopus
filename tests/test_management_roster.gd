extends SceneTree

const MANAGEMENT := preload("res://ui/management/management.tscn")
var failures := 0
var registry: Node


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	root.size = Vector2i(1920, 1080)
	root.content_scale_size = Vector2i(1920, 1080)
	registry = root.get_node("ContentRegistry")
	var run := DemoRunFactory.create_starting_run(69310)
	var screen = MANAGEMENT.instantiate()
	root.add_child(screen)
	screen.setup(run)
	await _layout()
	_check_jobs(screen, run)
	_check_fit(screen, "Starting company")
	var before := run.to_dictionary()
	var selected_kind: String = screen.selected_kind
	var selected_index: int = screen.selected_index
	var title: String = screen.get_node("%SelectedTitle").text
	for row in screen.get_node("%Roster").get_children():
		if row is ManagementDropSlot and row.target_payload.get("target", &"") == &"job":
			row.pressed.emit()
	await _layout()
	_check(screen.selected_kind == selected_kind and screen.selected_index == selected_index and screen.get_node("%SelectedTitle").text == title, "Clicking any Job heading leaves the selected unit and inspector unchanged")
	_check(run.to_dictionary() == before and run.job_builds.is_empty(), "Job heading clicks do not create a saved build or unlock a Job")
	screen._on_management_drop({"source": &"soldier", "soldier_index": 0}, {"target": &"job", "job_id": &"job.warrior"})
	_check(run.to_dictionary() == before, "A visible locked Job cannot accept Soldiers before purchase")
	_check(SaveManager.new()._validate_run(run, registry).is_empty(), "Browsing locked Jobs leaves the run saveable")
	for hero in run.heroes:
		for slot in HeroState.MAX_ITEM_SLOTS:
			hero.item_ids.append(run.inventory.create_item(&"item.bone_bell"))
	# Exercise the densest normal roster: three Heroes, six Job headers, ten
	# Soldiers, full gear and a spare item. No combat or screenshots are needed.
	var extra := SoldierState.new()
	extra.unique_id = "roster-extra"
	extra.generated_name = "A Very Long Named Veteran of the Wasteland"
	run.soldiers.append(extra)
	run.inventory.create_item(&"item.wrath_axe")
	screen.setup(run)
	screen._select_unit("hero", 0)
	await _layout()
	_check_fit(screen, "Full gear, ten Militia and spare gear")
	var ids: Array[StringName] = screen.roster_job_ids.duplicate()
	for id in ids:
		if not run.unlocked_job_ids.has(id):
			run.unlocked_job_ids.append(id)
			run.job_capacities[String(id)] = 10
	for index in run.soldiers.size():
		run.soldiers[index].current_job_id = ids[index % ids.size()]
	screen._refresh_all()
	await _layout()
	_check_jobs(screen, run)
	_check_fit(screen, "Soldiers distributed across every Job")
	screen.set_field_view(true)
	await _layout()
	_check_fit(screen, "Battlefield sidebar")
	screen.free()
	await process_frame
	if failures == 0:
		print("Management roster passed: all Jobs visible, locked 0/0, inert Job heading clicks, Militia last, drag restrictions and complete 1080p roster/gear visibility without scrolling.")
	quit(1 if failures else 0)


func _layout() -> void:
	for frame in 4:
		await process_frame


func _check_jobs(screen: Control, run: RunState) -> void:
	var count := 0
	for definition in registry.definitions.values():
		if definition is JobDefinition:
			count += 1
	var headers: Array[ManagementDropSlot] = []
	var draggable_count := 0
	for row in screen.get_node("%Roster").get_children():
		if row is ManagementDropSlot and row.target_payload.get("target", &"") == &"job":
			headers.append(row)
			var id := StringName(row.target_payload.job_id)
			if not run.unlocked_job_ids.has(id):
				_check(row.text.contains("0 / 0"), "Locked %s displays zero capacity" % id)
		elif row is HBoxContainer:
			for child in row.get_children():
				if child is ManagementDragButton:
					draggable_count += 1
	_check(headers.size() == count and screen.roster_job_ids.size() == count, "Every defined Job has one visible header")
	_check(not headers.is_empty() and headers[-1].target_payload.job_id == &"job.militia", "Militia follows every specialist Job")
	_check(draggable_count == run.soldiers.size(), "Every Soldier remains individually selectable and draggable")


func _check_fit(screen: Control, context: String) -> void:
	var roster := screen.get_node("%Roster") as VBoxContainer
	var scroll := screen.get_node("%RosterScroll") as ScrollContainer
	_check(roster.get_combined_minimum_size().y <= scroll.size.y + 1, "%s fits vertically (roster %.1f, available %.1f)" % [context, roster.get_combined_minimum_size().y, scroll.size.y])
	_check(not scroll.get_v_scroll_bar().visible, context + " does not need a vertical scrollbar")
	var bounds := scroll.get_global_rect()
	for row: Control in roster.get_children():
		_check(row.get_global_rect().end.y <= bounds.end.y + 1, "%s: %s is fully visible vertically" % [context, row.name])
		if String(row.name).begins_with("HeroCard"):
			var slots := row.find_child("ItemSlots", true, false)
			_check(slots != null and slots.get_child_count() == HeroState.MAX_ITEM_SLOTS, "Hero retains six equipment slots")
			if slots != null:
				_check((slots.get_child(5) as Control).get_global_rect().end.x <= bounds.end.x + 1, context + ": final Hero equipment slot fits inside the sidebar")
	var columns := screen.get_node("Page/Layout/ColumnsScroll/Columns") as Control
	var column_scroll := screen.get_node("Page/Layout/ColumnsScroll") as ScrollContainer
	_check(columns.size.x <= column_scroll.size.x + 1, "%s keeps all management columns on screen (%.1f / %.1f)" % [context, columns.size.x, column_scroll.size.x])


func _check(condition: bool, message: String) -> void:
	if not condition:
		failures += 1
		push_error(message)
